// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

// import {Test} from "forge-std/Test.sol";
import "forge-std/Test.sol";
import {YieldFarming} from "../src/YieldFarming.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

contract MockToken is ERC20 {
    constructor(
        string memory name_,
        string memory symbol_
    ) ERC20(name_, symbol_) {}

    function mint(uint amount_) external {
        _mint(msg.sender, amount_);
    }

    function burn(uint amount_) external {
        _burn(msg.sender, amount_);
    }
}

contract YieldFarmingTest is Test {
    using SafeERC20 for IERC20;

    YieldFarming yieldFarming;

    //Tokens
    MockToken rewardToken;
    MockToken poolTokenOne;
    MockToken poolTokenTwo;

    //Users
    address owner = vm.addr(1);
    address user = vm.addr(2);
    address user2 = vm.addr(3);
    address user3 = vm.addr(4);

    //
    uint tokensSupply = 10_000_000 * 1e18;

    function setUp() public {
        _createRewardToken();
        _createYieldFarming();
        _transferRewardsToYield();
        _createPoolTokens();
    }

    function testCreatePool() public {
        vm.startPrank(owner);

        bytes32 expectedPoolId = keccak256(
            abi.encodePacked(address(poolTokenOne), block.timestamp)
        );

        uint rewardRate = 100;
        bool isActive = true;

        bytes32 poolId = yieldFarming.createPool(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        (
            address token,
            uint totalStaked,
            uint rewardRatePool,
            uint lastUpdatedTime,
            uint rewardPerTokenStaked,
            bool isActivePool
        ) = yieldFarming.farmingPools(poolId);

        assertEq(poolId, expectedPoolId, "Pool id mismatch");
        assertEq(token, address(poolTokenOne), "Pool token mismatch");
        assertEq(totalStaked, 0, "Invalid total staked");
        assertEq(rewardRatePool, rewardRate, "Reward rate mismatch");
        assertEq(lastUpdatedTime, block.timestamp, "Updated time mismatch");
        assertEq(rewardPerTokenStaked, 0, "Reward per token staked mismatch");
        assertEq(isActivePool, isActive, "Is active pool mismatch");

        (address activePoolToken, , , , , ) = yieldFarming.activePools(poolId);
        assertEq(activePoolToken, address(poolTokenOne), "Pool token mismatch");

        vm.stopPrank();
    }

    function testCreatePoolOnlyOwner() public {
        vm.startPrank(user);

        uint rewardRate = 100;
        bool isActive = true;

        vm.expectRevert();
        yieldFarming.createPool(address(poolTokenOne), rewardRate, isActive);

        vm.stopPrank();
    }

    function testCreatePoolInvalidToken() public {
        vm.startPrank(owner);

        uint rewardRate = 100;
        bool isActive = true;

        vm.expectRevert("INVALID_TOKEN_ADDRESS");
        yieldFarming.createPool(address(0), rewardRate, isActive);

        vm.stopPrank();
    }

    function testCreatePoolInvalidRewardRate() public {
        vm.startPrank(owner);

        uint rewardRate = 0;
        bool isActive = true;

        vm.expectRevert("INVALID_REWARD_RATE");
        yieldFarming.createPool(address(poolTokenOne), rewardRate, isActive);

        vm.stopPrank();
    }

    function testCreatePoolAlreadyExists() public {
        uint rewardRate = 100;
        bool isActive = true;
        _createPoolHelper(address(poolTokenOne), rewardRate, isActive);

        vm.startPrank(owner);

        vm.expectRevert("POOL_ALREADY_EXISTS");
        yieldFarming.createPool(address(poolTokenOne), 200, true);

        vm.stopPrank();
    }

    function testUserInfoInPool() public {
        uint rewardRate = 100;
        bool isActive = true;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        vm.startPrank(user);

        //User verifications
        YieldFarming.User memory userData = yieldFarming.userInfoInPool(poolId);
        assertEq(userData.amountStakedInPool, 0, "Amount staked mismatch");
        assertEq(userData.rewardDebt, 0, "Reward debt mismatch");
        assertEq(userData.lastClaimTimestamp, 0, "Last claim mismatch");

        uint amountToStake = 1_000 * 1e18;
        IERC20(address(poolTokenOne)).approve(
            address(yieldFarming),
            amountToStake
        );
        yieldFarming.stake(poolId, amountToStake);

        userData = yieldFarming.userInfoInPool(poolId);
        assertEq(
            userData.amountStakedInPool,
            amountToStake,
            "Amount staked mismatch"
        );
        assertEq(userData.rewardDebt, 0, "Reward debt mismatch");
        assertEq(userData.lastClaimTimestamp, 0, "Last claim mismatch");

        vm.stopPrank();
    }

    function testActivatePool() public {
        uint rewardRate = 100;
        bool isActive = false;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        (, , , , , bool isActivePool) = yieldFarming.farmingPools(poolId);
        assertEq(isActivePool, false, "Pool should be inactive");

        vm.startPrank(owner);

        yieldFarming.activatePool(poolId);

        (, , , , , isActivePool) = yieldFarming.farmingPools(poolId);
        assertEq(isActivePool, true, "Pool should be active");

        (address poolToken, , , , , ) = yieldFarming.activePools(poolId);
        assertEq(
            poolToken,
            address(poolTokenOne),
            "Pool should be in active pools"
        );

        vm.stopPrank();
    }

    function testActivatePoolNotOwner() public {
        uint rewardRate = 100;
        bool isActive = false;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        (, , , , , bool isActivePool) = yieldFarming.farmingPools(poolId);
        assertEq(isActivePool, false, "Pool should be inactive");

        vm.startPrank(user);

        vm.expectRevert();
        yieldFarming.activatePool(poolId);

        (, , , , , isActivePool) = yieldFarming.farmingPools(poolId);
        assertEq(isActivePool, false, "Pool should be inactive");

        vm.stopPrank();
    }

    function testActivatePoolAlreadyActive() public {
        uint rewardRate = 100;
        bool isActive = true;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        (, , , , , bool isActivePool) = yieldFarming.farmingPools(poolId);
        assertEq(isActivePool, true, "Pool should be active");

        vm.startPrank(owner);

        vm.expectRevert("POOL_ALREADY_ACTIVE");
        yieldFarming.activatePool(poolId);

        (, , , , , isActivePool) = yieldFarming.farmingPools(poolId);
        assertEq(isActivePool, true, "Pool should be active");

        vm.stopPrank();
    }

    function testInactivatePool() public {
        uint rewardRate = 100;
        bool isActive = true;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        (, , , , , bool isActivePool) = yieldFarming.farmingPools(poolId);
        assertEq(isActivePool, true, "Pool should be active");

        vm.startPrank(owner);

        yieldFarming.inactivatePool(poolId);

        (, , , , , isActivePool) = yieldFarming.farmingPools(poolId);
        assertEq(isActivePool, false, "Pool should be inactive");

        (address poolToken, , , , , ) = yieldFarming.activePools(poolId);
        assertEq(
            poolToken,
            address(0),
            "Pool should be removed from active pools"
        );

        vm.stopPrank();
    }

    function testInactivatePoolNotOwner() public {
        uint rewardRate = 100;
        bool isActive = true;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        (, , , , , bool isActivePool) = yieldFarming.farmingPools(poolId);
        assertEq(isActivePool, true, "Pool should be active");

        vm.startPrank(user);

        vm.expectRevert();
        yieldFarming.inactivatePool(poolId);

        (, , , , , isActivePool) = yieldFarming.farmingPools(poolId);
        assertEq(isActivePool, true, "Pool should be active");

        vm.stopPrank();
    }

    function testInactivatePoolAlreadyInactivate() public {
        uint rewardRate = 100;
        bool isActive = false;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        (, , , , , bool isActivePool) = yieldFarming.farmingPools(poolId);
        assertEq(isActivePool, false, "Pool should be inactive");

        vm.startPrank(owner);

        vm.expectRevert("POOL_ALREADY_INACTIVED");
        yieldFarming.inactivatePool(poolId);

        (, , , , , isActivePool) = yieldFarming.farmingPools(poolId);
        assertEq(isActivePool, false, "Pool should be inactive");

        vm.stopPrank();
    }

    function testStake() public {
        uint rewardRate = 100;
        bool isActive = true;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        uint yieldT1Balance = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );
        assertTrue(yieldT1Balance == 0);

        vm.startPrank(user);

        uint userT1Balance = IERC20(address(poolTokenOne)).balanceOf(user);
        uint amountToStake = 1_000 * 1e18;
        assertTrue(userT1Balance >= amountToStake);

        IERC20(address(poolTokenOne)).approve(
            address(yieldFarming),
            amountToStake
        );
        //Executes STAKE function of yield farming
        yieldFarming.stake(poolId, amountToStake);

        uint userT1NewBalance = IERC20(address(poolTokenOne)).balanceOf(user);
        assertEq(userT1NewBalance, userT1Balance - amountToStake);

        //User verifications
        YieldFarming.User memory userData = yieldFarming.userInfoInPool(poolId);
        assertEq(
            userData.amountStakedInPool,
            amountToStake,
            "Amount staked mismatch"
        );
        assertEq(userData.rewardDebt, 0, "Reward debt mismatch");
        assertEq(userData.lastClaimTimestamp, 0, "Last claim mismatch");

        vm.stopPrank();

        uint yieldT1NewBalance = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );
        assertEq(
            yieldT1NewBalance,
            amountToStake,
            "Pool token transfer failed"
        );

        //Pool verifications
        (
            ,
            uint totalStaked,
            ,
            uint lastUpdatedTime,
            uint rewardPerTokenStaked,

        ) = yieldFarming.farmingPools(poolId);

        assertEq(totalStaked, amountToStake);
        assertEq(lastUpdatedTime, block.timestamp);
        assertEq(rewardPerTokenStaked, 0);
    }

    function testStakePoolInactive() public {
        bytes32 poolId = _createPoolHelper(address(poolTokenOne), 100, false);

        uint yieldT1Balance = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );
        assertTrue(yieldT1Balance == 0);

        vm.startPrank(user);

        uint userT1Balance = IERC20(address(poolTokenOne)).balanceOf(user);
        uint amountToStake = 1_000 * 1e18;
        assertTrue(userT1Balance >= amountToStake);

        IERC20(address(poolTokenOne)).approve(
            address(yieldFarming),
            amountToStake
        );
        vm.expectRevert("POOL_IS_INACTIVE");
        yieldFarming.stake(poolId, amountToStake);

        uint userT1NewBalance = IERC20(address(poolTokenOne)).balanceOf(user);
        assertEq(userT1NewBalance, userT1Balance, "User T1 balance mismatch");

        //User verifications
        YieldFarming.User memory userData = yieldFarming.userInfoInPool(poolId);
        assertEq(userData.amountStakedInPool, 0, "Amount staked mismatch");
        assertEq(userData.rewardDebt, 0, "Reward debt mismatch");
        assertEq(userData.lastClaimTimestamp, 0, "Last claim mismatch");

        vm.stopPrank();

        uint yieldT1NewBalance = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );
        assertEq(
            yieldT1NewBalance,
            yieldT1Balance,
            "Yield T1 balance mismatch"
        );

        //Pool verifications
        (, uint totalStaked, , , uint rewardPerTokenStaked, ) = yieldFarming
            .farmingPools(poolId);

        assertEq(totalStaked, 0);
        assertEq(rewardPerTokenStaked, 0);
    }

    function testStakePoolDoesntExist() public {
        bytes32 poolIdDoesntExist = keccak256(
            abi.encodePacked(address(poolTokenTwo), block.timestamp)
        );

        uint yieldT2Balance = IERC20(address(poolTokenTwo)).balanceOf(
            address(yieldFarming)
        );
        assertTrue(yieldT2Balance == 0);

        vm.startPrank(user);

        uint userT2Balance = IERC20(address(poolTokenTwo)).balanceOf(user);
        assertTrue(userT2Balance > 0);

        uint amountToStake = 1_000 * 1e18;
        IERC20(address(poolTokenTwo)).approve(
            address(yieldFarming),
            amountToStake
        );
        vm.expectRevert("POOL_DOESNT_EXIST");
        yieldFarming.stake(poolIdDoesntExist, amountToStake);

        uint userT2NewBalance = IERC20(address(poolTokenTwo)).balanceOf(user);
        assertEq(userT2NewBalance, userT2Balance, "User T2 balance mismatch");

        //User verifications
        YieldFarming.User memory userData = yieldFarming.userInfoInPool(
            poolIdDoesntExist
        );
        assertEq(userData.amountStakedInPool, 0, "Amount staked mismatch");
        assertEq(userData.rewardDebt, 0, "Reward debt mismatch");
        assertEq(userData.lastClaimTimestamp, 0, "Last claim mismatch");

        vm.stopPrank();

        uint yieldT2NewBalance = IERC20(address(poolTokenTwo)).balanceOf(
            address(yieldFarming)
        );
        assertEq(
            yieldT2NewBalance,
            yieldT2Balance,
            "Yield T2 balance mismatch"
        );

        //Pool verifications
        (, uint totalStaked, , , uint rewardPerTokenStaked, ) = yieldFarming
            .farmingPools(poolIdDoesntExist);

        assertEq(totalStaked, 0);
        assertEq(rewardPerTokenStaked, 0);
    }

    function testStakeInvalidAmount() public {
        bytes32 poolId = _createPoolHelper(address(poolTokenOne), 100, true);

        uint yieldT1Balance = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );
        assertTrue(yieldT1Balance == 0);

        vm.startPrank(user);

        uint userT1Balance = IERC20(address(poolTokenOne)).balanceOf(user);
        uint amountToStake = 0;
        assertTrue(userT1Balance >= amountToStake);

        IERC20(address(poolTokenOne)).approve(
            address(yieldFarming),
            amountToStake
        );
        vm.expectRevert("INVALID_AMOUNT");
        yieldFarming.stake(poolId, amountToStake);

        uint userT1NewBalance = IERC20(address(poolTokenOne)).balanceOf(user);
        assertEq(userT1NewBalance, userT1Balance, "User T1 balance mismatch");

        //User verifications
        YieldFarming.User memory userData = yieldFarming.userInfoInPool(poolId);
        assertEq(userData.amountStakedInPool, 0, "Amount staked mismatch");
        assertEq(userData.rewardDebt, 0, "Reward debt mismatch");
        assertEq(userData.lastClaimTimestamp, 0, "Last claim mismatch");

        vm.stopPrank();

        uint yieldT1NewBalance = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );
        assertEq(
            yieldT1NewBalance,
            yieldT1Balance,
            "Yield T1 balance mismatch"
        );

        //Pool verifications
        (, uint totalStaked, , , uint rewardPerTokenStaked, ) = yieldFarming
            .farmingPools(poolId);

        assertEq(totalStaked, 0);
        assertEq(rewardPerTokenStaked, 0);
    }

    function testStakeUserNotEnoughBalance() public {
        bytes32 poolId = _createPoolHelper(address(poolTokenOne), 100, true);

        uint yieldT1Balance = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );
        assertTrue(yieldT1Balance == 0);

        vm.startPrank(user3);

        uint user3T1Balance = IERC20(address(poolTokenOne)).balanceOf(user3);
        assertEq(user3T1Balance, 0, "User3 T1 balance mismatch");

        uint amountToStake = 1_000 * 1e18;
        IERC20(address(poolTokenOne)).approve(
            address(yieldFarming),
            amountToStake
        );
        vm.expectRevert("NOT_ENOUGH_BALANCE");
        yieldFarming.stake(poolId, amountToStake);

        uint user3T1NewBalance = IERC20(address(poolTokenOne)).balanceOf(user3);
        assertEq(
            user3T1NewBalance,
            user3T1Balance,
            "User3 T1 balance mismatch"
        );

        //User verifications
        YieldFarming.User memory userData = yieldFarming.userInfoInPool(poolId);
        assertEq(userData.amountStakedInPool, 0, "Amount staked mismatch");
        assertEq(userData.rewardDebt, 0, "Reward debt mismatch");
        assertEq(userData.lastClaimTimestamp, 0, "Last claim mismatch");

        vm.stopPrank();

        uint yieldT1NewBalance = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );
        assertEq(
            yieldT1NewBalance,
            yieldT1Balance,
            "Yield T1 balance mismatch"
        );

        //Pool verifications
        (, uint totalStaked, , , uint rewardPerTokenStaked, ) = yieldFarming
            .farmingPools(poolId);

        assertEq(totalStaked, 0);
        assertEq(rewardPerTokenStaked, 0);
    }

    function testStakeMultiUser() public {
        uint rewardRate = 100;
        bool isActive = true;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        uint yieldT1Balance = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );
        assertTrue(yieldT1Balance == 0);

        //PROCEED WITH THE USER ONE
        vm.startPrank(user);

        uint userT1Balance = IERC20(address(poolTokenOne)).balanceOf(user);
        uint amountToStake = 1_000 * 1e18;
        assertTrue(userT1Balance >= amountToStake);

        uint initialTimestamp = 100;
        vm.warp(initialTimestamp);
        assertEq(block.timestamp, initialTimestamp, "Timestamp mismatch");

        IERC20(address(poolTokenOne)).approve(
            address(yieldFarming),
            amountToStake
        );
        //Executes STAKE function of yield farming
        yieldFarming.stake(poolId, amountToStake);

        //User verifications
        YieldFarming.User memory userData = yieldFarming.userInfoInPool(poolId);
        assertEq(
            userData.amountStakedInPool,
            amountToStake,
            "Amount staked mismatch"
        );
        assertEq(userData.rewardDebt, 0, "Reward debt mismatch");
        assertEq(userData.lastClaimTimestamp, 0, "Last claim mismatch");

        vm.stopPrank();

        uint yieldT1NewBalance = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );
        assertEq(
            yieldT1NewBalance,
            amountToStake,
            "Pool token transfer failed"
        );

        //Pool verifications
        (
            ,
            uint totalStakedFirstTime,
            ,
            uint lastUpdatedTime,
            uint rewardPerTokenStaked,

        ) = yieldFarming.farmingPools(poolId);

        assertEq(totalStakedFirstTime, amountToStake);
        assertEq(lastUpdatedTime, initialTimestamp);
        assertEq(rewardPerTokenStaked, 0);

        //MOVE TIMESTAMP 1H
        vm.warp(initialTimestamp + 1 hours);

        //PROCEED WITH THE USER TWO
        vm.startPrank(user2);

        uint user2T1Balance = IERC20(address(poolTokenOne)).balanceOf(user2);
        assertTrue(user2T1Balance > 0);

        uint amountToStakeUser2 = 2_000 * 1e18;
        IERC20(address(poolTokenOne)).approve(
            address(yieldFarming),
            amountToStakeUser2
        );
        //Executes STAKE function of yield farming
        yieldFarming.stake(poolId, amountToStakeUser2);

        uint userT2NewBalance = IERC20(address(poolTokenOne)).balanceOf(user2);
        assertEq(userT2NewBalance, user2T1Balance - amountToStakeUser2);

        //User2 verifications
        userData = yieldFarming.userInfoInPool(poolId);
        assertEq(
            userData.amountStakedInPool,
            amountToStakeUser2,
            "Amount user2 staked mismatch"
        );
        assertEq(userData.rewardDebt, 0, "Reward user2 debt mismatch");
        assertEq(userData.lastClaimTimestamp, 0, "Last claim user2 mismatch");

        vm.stopPrank();

        yieldT1NewBalance = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );
        assertEq(
            yieldT1NewBalance,
            amountToStake + amountToStakeUser2,
            "Pool token transfer failed"
        );

        //Pool verifications
        (
            ,
            uint totalStakedSecondTime,
            ,
            uint secondUpdatedTime,
            uint secondRewardPerTokenStaked,

        ) = yieldFarming.farmingPools(poolId);

        assertEq(
            totalStakedSecondTime,
            amountToStake + amountToStakeUser2,
            "Total staked mismatch"
        );
        assertTrue(secondUpdatedTime != initialTimestamp);
        assertEq(
            secondUpdatedTime,
            block.timestamp,
            "Last updated time mismatch"
        );

        uint timelapse = block.timestamp - initialTimestamp;
        uint rewards = timelapse * rewardRate;
        uint expectedRewardPerTokenStaked = (rewards * 1e18) /
            totalStakedFirstTime;

        assertEq(
            secondRewardPerTokenStaked,
            expectedRewardPerTokenStaked,
            "Reward per token staked mismatch"
        );
    }

    function testUnstake() public {
        uint rewardRate = 100;
        bool isActive = true;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        vm.startPrank(user);

        uint initialTimestamp = 100;
        vm.warp(initialTimestamp);
        assertEq(block.timestamp, initialTimestamp, "Timestamp mismatch");

        uint userT1Balance = IERC20(address(poolTokenOne)).balanceOf(user);
        uint amountToStake = 1_000 * 1e18;
        assertTrue(userT1Balance >= amountToStake);

        IERC20(address(poolTokenOne)).approve(
            address(yieldFarming),
            amountToStake
        );
        //Executes STAKE function of yield farming
        yieldFarming.stake(poolId, amountToStake);

        uint userT1NewBalance = IERC20(address(poolTokenOne)).balanceOf(user);
        assertEq(userT1NewBalance, userT1Balance - amountToStake);

        //User verifications after stake
        YieldFarming.User memory userData = yieldFarming.userInfoInPool(poolId);
        assertEq(
            userData.amountStakedInPool,
            amountToStake,
            "Amount staked mismatch"
        );

        //Pool verifications after stake
        (, uint totalStakedFirstTime, , , , ) = yieldFarming.farmingPools(
            poolId
        );
        assertEq(totalStakedFirstTime, amountToStake, "Total staked mismatch");

        //Move timestamp 1H
        vm.warp(initialTimestamp + 1 hours);
        assertEq(
            block.timestamp,
            initialTimestamp + 1 hours,
            "Timestamp mismatch"
        );

        uint amountToUnstake = amountToStake / 2;
        yieldFarming.unStake(poolId, amountToUnstake);

        userT1NewBalance = IERC20(address(poolTokenOne)).balanceOf(user);
        assertEq(
            userT1NewBalance,
            userT1Balance - amountToStake + amountToUnstake
        );

        //User verifications after unstake
        userData = yieldFarming.userInfoInPool(poolId);
        assertEq(
            userData.amountStakedInPool,
            amountToStake - amountToUnstake,
            "Amount staked mismatch"
        );

        vm.stopPrank();

        //Pool verifications after unstake
        (
            ,
            uint totalStakedUpdated,
            ,
            uint lastUpdatedTime,
            uint rewardPerTokenStaked,

        ) = yieldFarming.farmingPools(poolId);

        assertEq(totalStakedUpdated, totalStakedFirstTime - amountToUnstake);
        assertEq(lastUpdatedTime, block.timestamp);

        uint timelapse = block.timestamp - initialTimestamp;
        console.log(block.timestamp);
        console.log(initialTimestamp);
        uint rewards = timelapse * rewardRate;
        uint expectedRewardPerTokenStaked = (rewards * 1e18) /
            totalStakedFirstTime;

        assertEq(
            rewardPerTokenStaked,
            expectedRewardPerTokenStaked,
            "Reward per token staked mismatch"
        );
    }

    function testUnstakePoolDoesntExists() public {
        bytes32 poolIdDoesntExist = keccak256(
            abi.encodePacked(address(poolTokenOne), block.timestamp)
        );

        vm.startPrank(user);

        uint amountToUnstake = 1_000 * 1e18;
        vm.expectRevert("POOL_DOESNT_EXIST");
        yieldFarming.unStake(poolIdDoesntExist, amountToUnstake);

        vm.stopPrank();
    }

    function testUnstakeInvalidAmount() public {
        uint rewardRate = 100;
        bool isActive = true;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        vm.startPrank(user);

        //Pool verifications before unstake
        (
            ,
            uint totalStaked,
            ,
            uint lastUpdatedTime,
            uint rewardPerTokenStaked,

        ) = yieldFarming.farmingPools(poolId);

        uint amountToUnstake = 0;
        vm.expectRevert("INVALID_AMOUNT");
        yieldFarming.unStake(poolId, amountToUnstake);

        //Pool verifications after try unstake
        (
            ,
            uint totalStakedAfter,
            ,
            uint lastUpdatedTimeAfter,
            uint rewardPerTokenStakedAfter,

        ) = yieldFarming.farmingPools(poolId);

        assertEq(totalStakedAfter, totalStaked, "Total staked mismatch");
        assertEq(
            lastUpdatedTimeAfter,
            lastUpdatedTime,
            "Last updated time mismatch"
        );
        assertEq(
            rewardPerTokenStakedAfter,
            rewardPerTokenStaked,
            "Reward per token staked mismatch"
        );

        vm.stopPrank();
    }

    function testUnstakeDontEnoughBalance() public {
        uint rewardRate = 100;
        bool isActive = true;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        vm.startPrank(user);

        //Pool verifications before unstake
        (
            ,
            uint totalStaked,
            ,
            uint lastUpdatedTime,
            uint rewardPerTokenStaked,

        ) = yieldFarming.farmingPools(poolId);

        uint amountToUnstake = 1_000 * 1e18;
        vm.expectRevert("DONT_ENOUGH_BALANCE");
        yieldFarming.unStake(poolId, amountToUnstake);

        //Pool verifications after try unstake
        (
            ,
            uint totalStakedAfter,
            ,
            uint lastUpdatedTimeAfter,
            uint rewardPerTokenStakedAfter,

        ) = yieldFarming.farmingPools(poolId);

        assertEq(totalStakedAfter, totalStaked, "Total staked mismatch");
        assertEq(
            lastUpdatedTimeAfter,
            lastUpdatedTime,
            "Last updated time mismatch"
        );
        assertEq(
            rewardPerTokenStakedAfter,
            rewardPerTokenStaked,
            "Reward per token staked mismatch"
        );

        vm.stopPrank();
    }

    function testUnstakeDontEnoughBalanceWithPreviousStake() public {
        uint rewardRate = 100;
        bool isActive = true;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        vm.startPrank(user);

        uint userT1Balance = IERC20(address(poolTokenOne)).balanceOf(user);
        uint amountToStake = 1_000 * 1e18;
        assertTrue(userT1Balance >= amountToStake);

        IERC20(address(poolTokenOne)).approve(
            address(yieldFarming),
            amountToStake
        );
        //Executes STAKE function of yield farming
        yieldFarming.stake(poolId, amountToStake);

        //Pool verifications before unstake
        (
            ,
            uint totalStaked,
            ,
            uint lastUpdatedTime,
            uint rewardPerTokenStaked,

        ) = yieldFarming.farmingPools(poolId);

        assertEq(totalStaked, amountToStake, "Total staked mismatch");

        uint amountToUnstake = 2_000 * 1e18;
        vm.expectRevert("DONT_ENOUGH_BALANCE");
        yieldFarming.unStake(poolId, amountToUnstake);

        //Pool verifications after try unstake
        (
            ,
            uint totalStakedAfter,
            ,
            uint lastUpdatedTimeAfter,
            uint rewardPerTokenStakedAfter,

        ) = yieldFarming.farmingPools(poolId);

        assertEq(totalStakedAfter, totalStaked, "Total staked mismatch");
        assertEq(
            lastUpdatedTimeAfter,
            lastUpdatedTime,
            "Last updated time mismatch"
        );
        assertEq(
            rewardPerTokenStakedAfter,
            rewardPerTokenStaked,
            "Reward per token staked mismatch"
        );

        vm.stopPrank();
    }

    function testClaimRewards() public {
        uint rewardRate = 100;
        bool isActive = true;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        vm.startPrank(user);

        uint initialTimestamp = 100;
        vm.warp(initialTimestamp);
        assertEq(
            block.timestamp,
            initialTimestamp,
            "Initial timestamp mismatch"
        );

        uint userT1Balance = IERC20(address(poolTokenOne)).balanceOf(user);
        uint amountToStake = 1_000 * 1e18;
        assertTrue(userT1Balance >= amountToStake);

        IERC20(address(poolTokenOne)).approve(
            address(yieldFarming),
            amountToStake
        );
        //Executes STAKE function of yield farming
        yieldFarming.stake(poolId, amountToStake);

        //Pool verifications
        (, uint totalStakedFirstTime, , , , ) = yieldFarming.farmingPools(
            poolId
        );
        assertEq(totalStakedFirstTime, amountToStake, "Total staked mismatch");

        //Move timestamp one day
        uint timestampOneDay = initialTimestamp + 1 days;
        vm.warp(timestampOneDay);
        assertEq(block.timestamp, timestampOneDay, "Diff timestamp");

        yieldFarming.claimRewards(poolId);

        //User verifications after claim rewards
        YieldFarming.User memory userData = yieldFarming.userInfoInPool(poolId);
        assertEq(
            userData.lastClaimTimestamp,
            timestampOneDay,
            "Last claim timestamp mismatch"
        );

        (, , , uint updatedTime, uint rewardPerTokenStaked, ) = yieldFarming
            .farmingPools(poolId);

        uint timelapse = timestampOneDay - initialTimestamp;
        uint rewards = timelapse * rewardRate;
        uint expectedRewardPerTokenStaked = (rewards * 1e18) /
            totalStakedFirstTime;

        assertEq(updatedTime, timestampOneDay, "Last updated time mismatch");
        assertEq(
            rewardPerTokenStaked,
            expectedRewardPerTokenStaked,
            "Reward per token staked mismatch"
        );

        uint rewardUserBalance = IERC20(address(rewardToken)).balanceOf(user);
        uint rewardsExpected = (userData.amountStakedInPool *
            expectedRewardPerTokenStaked) / 1e18;

        assertEq(
            rewardUserBalance,
            rewardsExpected,
            "User doesnt received enough reward tokens"
        );
        assertEq(
            userData.totalClaimed,
            rewardsExpected,
            "Total claimed mismatch"
        );

        vm.stopPrank();
    }

    function testClaimRewardsPoolDoesntExist() public {
        bytes32 poolIdDoesntExist = keccak256(
            abi.encodePacked(address(poolTokenOne), block.timestamp)
        );

        vm.startPrank(user);

        vm.expectRevert("POOL_DOESNT_EXIST");
        yieldFarming.claimRewards(poolIdDoesntExist);

        vm.stopPrank();
    }

    function testClaimRewardsUserWithoutFoundsInPool() public {
        uint rewardRate = 100;
        bool isActive = true;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        vm.startPrank(user);

        vm.expectRevert("USER_WITHOUT_FOUNDS_IN_POOL");
        yieldFarming.claimRewards(poolId);

        vm.stopPrank();
    }

    function testClaimRewardsInvalidTimestamp() public {
        uint rewardRate = 100;
        bool isActive = true;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        vm.startPrank(user);

        uint userT1Balance = IERC20(address(poolTokenOne)).balanceOf(user);
        uint amountToStake = 1_000 * 1e18;
        assertTrue(userT1Balance >= amountToStake);

        IERC20(address(poolTokenOne)).approve(
            address(yieldFarming),
            amountToStake
        );
        //Executes STAKE function of yield farming
        yieldFarming.stake(poolId, amountToStake);

        //Executes CLAIM function of yield farming without wait one day
        vm.expectRevert("MUST_WAIT_ONE_DAY");
        yieldFarming.claimRewards(poolId);

        uint rewardUserBalance = IERC20(address(rewardToken)).balanceOf(user);
        assertEq(rewardUserBalance, 0, "User must not receive rewards yet");

        vm.stopPrank();
    }

    function testClaimTokenWithRewardDebt() public {
        uint rewardRate = 100;
        bool isActive = true;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        vm.startPrank(user);

        uint initialTimestamp = 100;
        vm.warp(initialTimestamp);
        assertEq(
            block.timestamp,
            initialTimestamp,
            "Initial timestamp mismatch"
        );

        uint userT1Balance = IERC20(address(poolTokenOne)).balanceOf(user);
        uint amountToStake = 1_000 * 1e18;
        assertTrue(userT1Balance >= amountToStake);

        IERC20(address(poolTokenOne)).approve(
            address(yieldFarming),
            amountToStake
        );
        //Executes STAKE function of yield farming
        yieldFarming.stake(poolId, amountToStake);

        //Pool verifications
        (, uint totalStakedFirstTime, , , , ) = yieldFarming.farmingPools(
            poolId
        );
        assertEq(totalStakedFirstTime, amountToStake, "Total staked mismatch");

        //Move timestamp one day
        uint timestampOneDay = initialTimestamp + 1 days;
        console.log(timestampOneDay);
        vm.warp(timestampOneDay);
        assertEq(block.timestamp, timestampOneDay, "Diff timestamp");

        uint timelapse = timestampOneDay - initialTimestamp;
        uint rewards = timelapse * rewardRate;
        uint expectedRewardPerTokenStaked = (rewards * 1e18) /
            totalStakedFirstTime;
        uint rewardsExpected = (amountToStake * expectedRewardPerTokenStaked) /
            1e18;

        vm.stopPrank();

        vm.startPrank(address(yieldFarming));
        //burn reward tokens to create reward debt scenario
        uint rewardTotalBalance = IERC20(address(rewardToken)).balanceOf(
            address(yieldFarming)
        );
        rewardToken.burn(rewardTotalBalance - rewardsExpected / 2);
        uint newRewardTotalBalance = IERC20(address(rewardToken)).balanceOf(
            address(yieldFarming)
        );
        assertEq(newRewardTotalBalance, rewardsExpected / 2, "Burn failed");

        vm.stopPrank();

        vm.startPrank(user);

        yieldFarming.claimRewards(poolId);

        //User verifications after claim rewards
        YieldFarming.User memory userData = yieldFarming.userInfoInPool(poolId);
        assertEq(
            userData.lastClaimTimestamp,
            timestampOneDay,
            "Last claim timestamp mismatch"
        );

        assertEq(
            userData.rewardDebt,
            rewardsExpected / 2,
            "Reward debt mismatch"
        );

        (, , , uint updatedTime, uint rewardPerTokenStaked, ) = yieldFarming
            .farmingPools(poolId);

        assertEq(updatedTime, timestampOneDay, "Last updated time mismatch");
        assertEq(
            rewardPerTokenStaked,
            expectedRewardPerTokenStaked,
            "Reward per token staked mismatch"
        );

        uint rewardUserBalance = IERC20(address(rewardToken)).balanceOf(user);

        assertEq(
            rewardUserBalance,
            rewardsExpected / 2,
            "User doesnt received enough reward tokens"
        );
        assertEq(
            userData.totalClaimed,
            rewardsExpected / 2,
            "Total claimed mismatch"
        );

        vm.stopPrank();
    }

    function testClaimTokenWithRewardDebtAndClaimAgain() public {
        uint rewardRate = 100;
        bool isActive = true;
        bytes32 poolId = _createPoolHelper(
            address(poolTokenOne),
            rewardRate,
            isActive
        );

        vm.startPrank(user);

        uint initialTimestamp = 100;
        vm.warp(initialTimestamp);
        assertEq(
            block.timestamp,
            initialTimestamp,
            "Initial timestamp mismatch"
        );

        uint userT1Balance = IERC20(address(poolTokenOne)).balanceOf(user);
        uint amountToStake = 1_000 * 1e18;
        assertTrue(userT1Balance >= amountToStake);

        IERC20(address(poolTokenOne)).approve(
            address(yieldFarming),
            amountToStake
        );
        //Executes STAKE function of yield farming
        yieldFarming.stake(poolId, amountToStake);

        //Pool verifications
        (, uint totalStakedFirstTime, , , , ) = yieldFarming.farmingPools(
            poolId
        );
        assertEq(totalStakedFirstTime, amountToStake, "Total staked mismatch");

        //Move timestamp one day
        uint timestampOneDay = initialTimestamp + 1 days;
        vm.warp(timestampOneDay);
        assertEq(block.timestamp, timestampOneDay, "Diff timestamp");

        uint timelapse = timestampOneDay - initialTimestamp;
        uint rewards = timelapse * rewardRate;
        uint expectedRewardPerTokenStaked = (rewards * 1e18) /
            totalStakedFirstTime;
        uint rewardsExpected = (amountToStake * expectedRewardPerTokenStaked) /
            1e18;

        vm.stopPrank();

        vm.startPrank(address(yieldFarming));
        //burn reward tokens to create reward debt scenario
        uint rewardTotalBalance = IERC20(address(rewardToken)).balanceOf(
            address(yieldFarming)
        );
        rewardToken.burn(rewardTotalBalance - rewardsExpected / 2);
        uint newRewardTotalBalance = IERC20(address(rewardToken)).balanceOf(
            address(yieldFarming)
        );
        assertEq(newRewardTotalBalance, rewardsExpected / 2, "Burn failed");

        vm.stopPrank();

        vm.startPrank(user);

        yieldFarming.claimRewards(poolId);

        //User verifications after claim rewards
        YieldFarming.User memory userData = yieldFarming.userInfoInPool(poolId);
        uint userDebt = userData.rewardDebt;
        assertEq(
            userData.lastClaimTimestamp,
            timestampOneDay,
            "Last claim timestamp mismatch"
        );
        assertEq(userDebt, rewardsExpected / 2, "Reward debt mismatch");

        (, , , uint updatedTime, uint rewardPerTokenStaked, ) = yieldFarming
            .farmingPools(poolId);

        assertEq(updatedTime, timestampOneDay, "Last updated time mismatch");
        assertEq(
            rewardPerTokenStaked,
            expectedRewardPerTokenStaked,
            "Reward per token staked mismatch"
        );

        uint rewardUserBalance = IERC20(address(rewardToken)).balanceOf(user);

        assertEq(
            rewardUserBalance,
            rewardsExpected / 2,
            "User doesnt received enough reward tokens"
        );
        assertEq(
            userData.totalClaimed,
            rewardsExpected / 2,
            "Total claimed mismatch"
        );

        vm.stopPrank();

        //Move timestamp 2 days
        uint timestampTwoDays = initialTimestamp + 2 days;
        vm.warp(timestampTwoDays);
        assertEq(block.timestamp, timestampTwoDays, "Diff timestamp");

        vm.startPrank(address(yieldFarming));

        rewardToken.mint(tokensSupply);
        newRewardTotalBalance = IERC20(address(rewardToken)).balanceOf(
            address(yieldFarming)
        );
        assertEq(newRewardTotalBalance, tokensSupply, "Mint failed");

        vm.stopPrank();

        vm.startPrank(user);

        yieldFarming.claimRewards(poolId);

        //User verifications after second claim rewards
        userData = yieldFarming.userInfoInPool(poolId);
        assertEq(
            userData.lastClaimTimestamp,
            timestampTwoDays,
            "Last claim timestamp mismatch"
        );
        assertEq(userData.rewardDebt, 0, "Reward debt mismatch");

        timelapse = timestampTwoDays - timestampOneDay;
        rewards = timelapse * rewardRate;
        expectedRewardPerTokenStaked += (rewards * 1e18) / totalStakedFirstTime;
        rewardsExpected = (amountToStake * expectedRewardPerTokenStaked) / 1e18;

        uint newRewardUserBalance = IERC20(address(rewardToken)).balanceOf(
            user
        );

        assertEq(
            newRewardUserBalance,
            rewardUserBalance + userDebt + rewardsExpected,
            "Reward tokens mismatch"
        );
        assertEq(
            userData.totalClaimed,
            rewardUserBalance + userDebt + rewardsExpected,
            "Total claimed mismatch"
        );

        vm.stopPrank();
    }

    function testWithdrawTokens() public {
        vm.startPrank(address(yieldFarming));

        uint amountToWithdraw = 1_000 * 1e18;
        poolTokenOne.mint(amountToWithdraw);

        uint yieldBalanceToken = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );
        assertEq(yieldBalanceToken, amountToWithdraw, "Mint failed");

        vm.stopPrank();

        vm.startPrank(owner);

        uint ownerTokenBalance = IERC20(address(poolTokenOne)).balanceOf(owner);

        yieldFarming.withdrawTokens(address(poolTokenOne), amountToWithdraw);

        uint newOwnerTokenBalance = IERC20(address(poolTokenOne)).balanceOf(
            owner
        );

        assertEq(
            newOwnerTokenBalance,
            ownerTokenBalance + amountToWithdraw,
            "Withdraw failed"
        );

        uint newYieldBalanceToken = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );

        assertEq(
            newYieldBalanceToken,
            yieldBalanceToken - amountToWithdraw,
            "Yield balance mismatch"
        );

        vm.stopPrank();
    }

    function testWithdrawTokensInvalidAddress() public {
        vm.startPrank(owner);

        uint amountToWithdraw = 1_000 * 1e18;

        vm.expectRevert("INVALID_TOKEN_ADDRESS");
        yieldFarming.withdrawTokens(address(0), amountToWithdraw);

        vm.stopPrank();
    }

    function testWithdrawTokensOnlyOwner() public {
        vm.startPrank(address(yieldFarming));

        uint amountToWithdraw = 1_000 * 1e18;
        poolTokenOne.mint(amountToWithdraw);

        uint yieldBalanceToken = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );
        assertEq(yieldBalanceToken, amountToWithdraw, "Mint failed");

        vm.stopPrank();

        vm.startPrank(user);

        uint userTokenBalance = IERC20(address(poolTokenOne)).balanceOf(user);

        vm.expectRevert();
        yieldFarming.withdrawTokens(address(poolTokenOne), amountToWithdraw);

        uint newUserTokenBalance = IERC20(address(poolTokenOne)).balanceOf(
            user
        );

        assertEq(
            newUserTokenBalance,
            userTokenBalance,
            "Token balance mismatch"
        );

        vm.stopPrank();

        uint newYieldBalanceToken = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );

        assertEq(
            newYieldBalanceToken,
            yieldBalanceToken,
            "Yield balance mismatch"
        );
    }

    function testWithdrawTokensInvalidAmount() public {
        vm.startPrank(address(yieldFarming));

        uint amountToWithdraw = 1_000 * 1e18;
        poolTokenOne.mint(amountToWithdraw);

        uint yieldBalanceToken = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );
        assertEq(yieldBalanceToken, amountToWithdraw, "Mint failed");

        vm.stopPrank();

        vm.startPrank(owner);

        uint ownerTokenBalance = IERC20(address(poolTokenOne)).balanceOf(owner);

        vm.expectRevert("INVALID_AMOUNT");
        yieldFarming.withdrawTokens(address(poolTokenOne), 0);

        uint newOwnerTokenBalance = IERC20(address(poolTokenOne)).balanceOf(
            owner
        );

        assertEq(
            newOwnerTokenBalance,
            ownerTokenBalance,
            "Token balance mismatch"
        );

        vm.stopPrank();

        uint newYieldBalanceToken = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );

        assertEq(
            newYieldBalanceToken,
            yieldBalanceToken,
            "Yield balance mismatch"
        );
    }

    function testWithdrawTokensNoEnoughBalance() public {
        vm.startPrank(address(yieldFarming));

        uint amountToMint = 1_000 * 1e18;
        poolTokenOne.mint(amountToMint);

        uint yieldBalanceToken = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );
        assertEq(yieldBalanceToken, amountToMint, "Mint failed");

        vm.stopPrank();

        vm.startPrank(owner);

        uint ownerTokenBalance = IERC20(address(poolTokenOne)).balanceOf(owner);

        uint amountToWithdraw = amountToMint + 1_000 * 1e18;
        vm.expectRevert("NO_ENOUGH_TOKEN_BALANCE");
        yieldFarming.withdrawTokens(address(poolTokenOne), amountToWithdraw);

        uint newOwnerTokenBalance = IERC20(address(poolTokenOne)).balanceOf(
            owner
        );

        assertEq(
            newOwnerTokenBalance,
            ownerTokenBalance,
            "Token balance mismatch"
        );

        vm.stopPrank();

        uint newYieldBalanceToken = IERC20(address(poolTokenOne)).balanceOf(
            address(yieldFarming)
        );

        assertEq(
            newYieldBalanceToken,
            yieldBalanceToken,
            "Yield balance mismatch"
        );
    }

    function testWithdrawEther() public {
        uint toDeal = 1 ether;
        vm.deal(address(yieldFarming), toDeal);

        uint ownerBalance = owner.balance;
        uint yieldBalance = address(yieldFarming).balance;

        vm.startPrank(owner);

        uint toWithdraw = toDeal / 2;
        yieldFarming.withdrawEther(toWithdraw);

        vm.stopPrank();

        uint newOwnerBalance = owner.balance;
        uint newYieldBalance = address(yieldFarming).balance;

        assertEq(
            newOwnerBalance,
            ownerBalance + toWithdraw,
            "Owner balance mismatch"
        );

        assertEq(
            newYieldBalance,
            yieldBalance - toWithdraw,
            "Yield balance mismatch"
        );
    }

    function testWithdrawEtherNoOwner() public {
        uint toDeal = 1 ether;
        vm.deal(address(yieldFarming), toDeal);

        uint userBalance = user.balance;
        uint yieldBalance = address(yieldFarming).balance;

        vm.startPrank(user);

        uint toWithdraw = toDeal / 2;
        vm.expectRevert();
        yieldFarming.withdrawEther(toWithdraw);

        vm.stopPrank();

        uint newUserBalance = user.balance;
        uint newYieldBalance = address(yieldFarming).balance;

        assertEq(newUserBalance, userBalance, "Owner balance mismatch");

        assertEq(newYieldBalance, yieldBalance, "Yield balance mismatch");
    }

    function testWithdrawEtherInvalidAmount() public {
        uint toDeal = 1 ether;
        vm.deal(address(yieldFarming), toDeal);

        uint ownerBalance = owner.balance;
        uint yieldBalance = address(yieldFarming).balance;

        vm.startPrank(owner);

        uint toWithdraw = 0;
        vm.expectRevert("INVALID_AMOUNT");
        yieldFarming.withdrawEther(toWithdraw);

        vm.stopPrank();

        uint newOwnerBalance = owner.balance;
        uint newYieldBalance = address(yieldFarming).balance;

        assertEq(newOwnerBalance, ownerBalance, "Owner balance mismatch");
        assertEq(newYieldBalance, yieldBalance, "Yield balance mismatch");
    }

    function testWithdrawEtherNoEtherBalance() public {
        uint ownerBalance = owner.balance;
        uint yieldBalance = address(yieldFarming).balance;

        vm.startPrank(owner);

        uint toWithdraw = 10 ether;
        vm.expectRevert("NO_ENOUGH_ETHER_BALANCE");
        yieldFarming.withdrawEther(toWithdraw);

        vm.stopPrank();

        uint newOwnerBalance = owner.balance;
        uint newYieldBalance = address(yieldFarming).balance;

        assertEq(newOwnerBalance, ownerBalance, "Owner balance mismatch");
        assertEq(newYieldBalance, yieldBalance, "Yield balance mismatch");
    }

    function _createPoolHelper(
        address poolToken_,
        uint rewardRate_,
        bool isActive_
    ) internal returns (bytes32 poolId) {
        vm.startPrank(owner);

        bytes32 expectedPoolId = keccak256(
            abi.encodePacked(address(poolTokenOne), block.timestamp)
        );

        poolId = yieldFarming.createPool(poolToken_, rewardRate_, isActive_);

        (address token, , , , , ) = yieldFarming.farmingPools(poolId);

        assertEq(poolId, expectedPoolId, "Pool id mismatch");
        assertEq(token, address(poolTokenOne), "Pool token mismatch");

        vm.stopPrank();
    }

    function _createRewardToken() internal {
        vm.startPrank(owner);

        string memory name = "Reward";
        string memory symbol = "RW";
        rewardToken = new MockToken(name, symbol);

        rewardToken.mint(tokensSupply);

        uint ownerBalance = IERC20(address(rewardToken)).balanceOf(owner);
        assertEq(ownerBalance, tokensSupply, "RW token balance mismatch");

        vm.stopPrank();
    }

    function _createYieldFarming() internal {
        vm.startPrank(owner);
        yieldFarming = new YieldFarming(address(rewardToken));
        vm.stopPrank();
    }

    function _transferRewardsToYield() internal {
        vm.startPrank(owner);

        IERC20(address(rewardToken)).safeTransfer(
            address(yieldFarming),
            tokensSupply
        );

        uint farmingBalance = IERC20(address(rewardToken)).balanceOf(
            address(yieldFarming)
        );
        assertEq(
            farmingBalance,
            tokensSupply,
            "RW token balance of farming mismatch"
        );

        vm.stopPrank();
    }

    function _createPoolTokens() internal {
        string memory tokenOneName = "Token 1";
        string memory tokenOneSymbol = "T1";
        string memory tokenTwoName = "Token 2";
        string memory tokenTwoSymbol = "T2";

        poolTokenOne = new MockToken(tokenOneName, tokenOneSymbol);
        poolTokenTwo = new MockToken(tokenTwoName, tokenTwoSymbol);

        vm.startPrank(user);

        poolTokenOne.mint(tokensSupply);
        poolTokenTwo.mint(tokensSupply);

        uint t1Balance = IERC20(address(poolTokenOne)).balanceOf(user);
        uint t2Balance = IERC20(address(poolTokenTwo)).balanceOf(user);

        assertEq(t1Balance, tokensSupply, "Mint 1 failed");
        assertEq(t2Balance, tokensSupply, "Mint 2 failed");

        vm.stopPrank();

        vm.startPrank(user2);

        poolTokenOne.mint(tokensSupply);
        poolTokenTwo.mint(tokensSupply);

        t1Balance = IERC20(address(poolTokenOne)).balanceOf(user2);
        t2Balance = IERC20(address(poolTokenTwo)).balanceOf(user2);

        assertEq(t1Balance, tokensSupply, "Mint 1 failed");
        assertEq(t2Balance, tokensSupply, "Mint 2 failed");

        vm.stopPrank();
    }
}
