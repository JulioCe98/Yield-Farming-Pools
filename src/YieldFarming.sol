// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {AbiEncoder} from "../lib/ABI-Encoder-Utils/src/AbiEncoder.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

contract YieldFarming is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    struct Pool {
        address token;
        uint totalStaked;
        uint rewardRate;
        uint lastUpdatedTime;
        uint rewardPerTokenStaked;
        bool isActive;
    }

    struct User {
        uint amountStakedInPool;
        uint rewardDebt;
        uint lastClaimTimestamp;
        uint totalClaimed;
    }

    IERC20 rewardTokenAddress;
    //Hash => Pool
    mapping(bytes32 => Pool) public farmingPools;
    mapping(bytes32 => Pool) public activePools;
    //Hash => (Address => User)
    mapping(bytes32 => mapping(address => User)) userInfo;

    modifier isValidAddress(address token_) {
        _isValidAddress(token_);
        _;
    }

    modifier isValidAmount(uint amount_) {
        _isValidAmount(amount_);
        _;
    }

    event onCreatePool(
        bytes32 indexed poolId,
        address indexed token,
        uint timestamp
    );
    event onRewardClaimed(
        bytes32 indexed poolId,
        uint amount,
        uint timestamp,
        address indexed to
    );
    event onStake(
        bytes32 indexed poolId,
        uint amount,
        uint indexed timestamp,
        address indexed from
    );
    event onUnstake(
        bytes32 indexed poolId,
        uint amount,
        uint indexed timestamp,
        address indexed to
    );
    event onClaimTokens(
        bytes32 indexed poolId,
        uint amount,
        uint indexed timestamp,
        address indexed to
    );
    event onPoolActivated(bytes32 indexed poolId, uint indexed timestamp);
    event onPoolInactivated(bytes32 indexed poolId, uint indexed timestamp);

    constructor(address rewardTokenAddress_) Ownable(msg.sender) {
        rewardTokenAddress = IERC20(rewardTokenAddress_);
    }

    /**
     * Returns the user info of a pool
     * @param poolId_ Pool id
     * @return user User data
     */
    function userInfoInPool(
        bytes32 poolId_
    ) external view returns (User memory user) {
        user = userInfo[poolId_][msg.sender];
    }

    /**
     * Created a yield farming pool
     * @param token_  Token of the pool
     * @param rewardRate_  Reward rate of the pool
     * @param isActive_ if the pool is active or not
     */
    function createPool(
        address token_,
        uint rewardRate_,
        bool isActive_
    ) external onlyOwner returns (bytes32 poolId) {
        require(token_ != address(0), "INVALID_TOKEN_ADDRESS");
        require(rewardRate_ > 0, "INVALID_REWARD_RATE");

        poolId = keccak256(abi.encodePacked(token_, block.timestamp));

        require(
            farmingPools[poolId].token == address(0),
            "POOL_ALREADY_EXISTS"
        );

        Pool memory newPool = Pool({
            token: token_,
            totalStaked: 0,
            rewardRate: rewardRate_,
            lastUpdatedTime: block.timestamp,
            rewardPerTokenStaked: 0,
            isActive: isActive_
        });

        farmingPools[poolId] = newPool;

        if (isActive_) {
            activePools[poolId] = newPool;
        }

        emit onCreatePool(poolId, token_, block.timestamp);
    }

    /**
     * Activates a pool
     * @param poolId_  Pool id
     */
    function activatePool(bytes32 poolId_) external onlyOwner {
        Pool storage pool = farmingPools[poolId_];
        require(!pool.isActive, "POOL_ALREADY_ACTIVE");
        pool.isActive = true;

        activePools[poolId_] = pool;

        emit onPoolActivated(poolId_, block.timestamp);
    }

    /**
     * Inactivates a pool
     * @param poolId_  Pool id
     */
    function inactivatePool(bytes32 poolId_) external onlyOwner {
        Pool storage pool = farmingPools[poolId_];
        require(pool.isActive, "POOL_ALREADY_INACTIVED");
        pool.isActive = false;

        delete activePools[poolId_];

        emit onPoolInactivated(poolId_, block.timestamp);
    }

    /**
     * Allows the user stake into the yield farming pool
     * @param poolId_ Pool id
     * @param amount_ Amount of tokens to stake
     */
    function stake(bytes32 poolId_, uint amount_) external nonReentrant {
        _checkStakeConditions(poolId_, amount_);

        Pool storage pool = farmingPools[poolId_];
        User storage user = userInfo[poolId_][msg.sender];

        _updatePool(poolId_);

        IERC20(pool.token).safeTransferFrom(msg.sender, address(this), amount_);

        pool.totalStaked += amount_;
        user.amountStakedInPool += amount_;

        emit onStake(poolId_, amount_, block.timestamp, msg.sender);
    }

    /**
     * Unstake tokens from a pool
     * @param poolId_  Pool id
     * @param amount_  Amount of tokens
     */
    function unStake(bytes32 poolId_, uint amount_) external nonReentrant {
        _checkUnstakeConditions(poolId_, amount_);

        Pool storage pool = farmingPools[poolId_];
        User storage user = userInfo[poolId_][msg.sender];

        _updatePool(poolId_);

        user.amountStakedInPool -= amount_;
        pool.totalStaked -= amount_;

        IERC20(pool.token).safeTransfer(msg.sender, amount_);

        emit onUnstake(poolId_, amount_, block.timestamp, msg.sender);
    }

    function claimRewards(bytes32 poolId_) external nonReentrant {
        _checkClaimConditions(poolId_);

        _updatePool(poolId_);

        User storage user = userInfo[poolId_][msg.sender];
        user.lastClaimTimestamp = block.timestamp;

        uint pendingRewards = _calculatePendingRewards(poolId_) +
            user.rewardDebt;

        if (pendingRewards > 0) {
            _transferRewards(poolId_, pendingRewards);

            emit onClaimTokens(
                poolId_,
                pendingRewards,
                block.timestamp,
                msg.sender
            );
        }
    }

    function withdrawTokens(
        address token_,
        uint amount_
    ) external onlyOwner isValidAddress(token_) isValidAmount(amount_) {
        uint tokenBalance = IERC20(token_).balanceOf(address(this));
        require(tokenBalance >= amount_, "NO_ENOUGH_TOKEN_BALANCE");
        IERC20(token_).safeTransfer(msg.sender, amount_);
    }

    function withdrawEther(
        uint amount_
    ) external onlyOwner isValidAmount(amount_) {
        uint etherBalance = address(this).balance;
        require(etherBalance >= amount_, "NO_ENOUGH_ETHER_BALANCE");
        (bool result, ) = msg.sender.call{value: amount_}("");
        require(result, "Transfer failed");
    }

    /**
     * Calculates the pending rewards of the user
     * 1. Calculates the timelapse
     * 2. Calculates the rewards over the timelapse
     * 3. Calculates the reward per token dividing the rewards between all the staked tokens
     * @param poolId_ Pool id
     * @return userRewards Amount of token rewards of the user
     */
    function _calculatePendingRewards(
        bytes32 poolId_
    ) internal view returns (uint userRewards) {
        Pool storage pool = farmingPools[poolId_];
        User memory user = userInfo[poolId_][msg.sender];

        uint rewardPerTokenStaked = pool.rewardPerTokenStaked;

        if (pool.totalStaked > 0) {
            rewardPerTokenStaked += _calculateRewardPerTimelapse(poolId_);
        }

        userRewards =
            (user.amountStakedInPool * rewardPerTokenStaked) /
            10 ** (_getRewardTokenDecimals());
    }

    function _updatePool(bytes32 poolId_) internal {
        Pool storage pool = farmingPools[poolId_];
        pool.rewardPerTokenStaked += _calculateRewardPerTimelapse(poolId_);
        pool.lastUpdatedTime = block.timestamp;
    }

    /**
     * Calculates the rewards per timelapse
     * @param poolId_  Pool id
     */
    function _calculateRewardPerTimelapse(
        bytes32 poolId_
    ) internal view returns (uint rewardPerTokenStaked) {
        Pool memory pool = farmingPools[poolId_];

        if (pool.totalStaked > 0) {
            uint timelapse = block.timestamp - pool.lastUpdatedTime;
            uint rewards = timelapse * pool.rewardRate;
            rewardPerTokenStaked =
                (rewards * 10 ** (_getRewardTokenDecimals())) /
                pool.totalStaked;
        }
    }

    /**
     * Get the reward token decimals
     * @return decimals Decimals of the token
     */
    function _getRewardTokenDecimals() internal view returns (uint decimals) {
        decimals = ERC20(address(rewardTokenAddress)).decimals();
    }

    /**
     * Transfer the rewards to the user
     * @param poolId_  Pool id
     * @param amount_  Amount reward tokens to transfer
     */
    function _transferRewards(bytes32 poolId_, uint amount_) internal {
        uint contractRewardTokenBalance = ERC20(address(rewardTokenAddress))
            .balanceOf(address(this));

        User storage user = userInfo[poolId_][msg.sender];

        if (amount_ > contractRewardTokenBalance) {
            user.rewardDebt = amount_ - contractRewardTokenBalance;
            amount_ = contractRewardTokenBalance;
        } else user.rewardDebt = 0;

        rewardTokenAddress.safeTransfer(msg.sender, amount_);
        user.totalClaimed += amount_;
        emit onRewardClaimed(poolId_, amount_, block.timestamp, msg.sender);
    }

    /**
     * Checks the previous conditions to stake tokens
     * @param poolId_ Pool id
     * @param amount_ Amount of tokens
     */
    function _checkStakeConditions(
        bytes32 poolId_,
        uint amount_
    ) internal view {
        Pool memory pool = farmingPools[poolId_];

        require(pool.token != address(0), "POOL_DOESNT_EXIST");
        require(pool.isActive, "POOL_IS_INACTIVE");
        require(amount_ > 0, "INVALID_AMOUNT");

        uint userBalance = IERC20(pool.token).balanceOf(msg.sender);
        require(userBalance >= amount_, "NOT_ENOUGH_BALANCE");
    }

    /**
     * Check unstake conditions like if the pool exists, valid amount and if the user has enough balance to unstake
     * @param poolId_ Pool id
     * @param amount_ Amount to unstake
     */
    function _checkUnstakeConditions(
        bytes32 poolId_,
        uint amount_
    ) internal view {
        Pool memory pool = farmingPools[poolId_];
        require(pool.token != address(0), "POOL_DOESNT_EXIST");
        require(amount_ > 0, "INVALID_AMOUNT");

        User memory user = userInfo[poolId_][msg.sender];
        require(user.amountStakedInPool >= amount_, "DONT_ENOUGH_BALANCE");
    }

    function _checkClaimConditions(bytes32 poolId_) internal view {
        Pool memory pool = farmingPools[poolId_];
        require(pool.token != address(0), "POOL_DOESNT_EXIST");

        User memory user = userInfo[poolId_][msg.sender];
        require(user.amountStakedInPool > 0, "USER_WITHOUT_FOUNDS_IN_POOL");
        require(
            block.timestamp - user.lastClaimTimestamp >= 1 days,
            "MUST_WAIT_ONE_DAY"
        );
    }

    function _isValidAddress(address tokenAddress) internal pure {
        require(tokenAddress != address(0), "INVALID_TOKEN_ADDRESS");
    }

    function _isValidAmount(uint amount_) internal pure {
        require(amount_ > 0, "INVALID_AMOUNT");
    }
}
