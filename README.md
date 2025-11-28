# 🌾 Yield Farming Smart Contract — Solidity

A decentralized **Yield Farming** system where users can stake tokens in different pools and **earn rewards** over time.  

Each pool has its own configuration, reward rate, and active status. The contract keeps track of all users, their stakes, and accumulated rewards, with strict timing rules to ensure fairness.

---

## ✨ Key Features

- Multiple **farming pools**, each identified by a unique `bytes32` pool ID.
- Users can **stake**, **unstake**, and **claim** rewards.
- Rewards are distributed proportionally to how long tokens stay staked.
- Rewards can only be claimed **once every 24 hours**.
- Automated pool updates on every interaction using `rewardPerTokenStaked`.
- Owner-controlled pool creation and reward token configuration.
- Non-reentrant protection on all sensitive functions.

---

## 🔧 Core Storage Variables

| Variable | Description |
|----------|-------------|
| `rewardTokenAddress` | ERC20 token used to pay rewards. |
| `farmingPools` | Mapping containing all pools (active or inactive). |
| `activePools` | Mapping containing only active pools. |
| `userInfo` | Nested mapping tracking user data for each pool. |

---

## 👥 Data Models

### **Pool**
- Staking token address  
- Total staked  
- Reward rate  
- last Updated Time  
- RewardPerTokenStaked value  
- Active/inactive status  

### **User**
- Amount staked in pool
- Rewards debt (if the contract doesnt have enough token reward balance)
- Last claim timestamp  
- Total claimed in pool

---

## 🔐 Functions Overview

### 📊 View Functions

| Function | Description |
|----------|-------------|
| `userInfoInPool(poolId)` | Returns full user staking details for a given pool. |

---

### 🏗️ Admin Functions (Owner Only)

| Function | Description |
|----------|-------------|
| `createPool(token, rewardRate, isActive)` | Creates a new farming pool and returns its unique ID. |
| `activatePool(poolId)` | Activates a pool. |
| `inactivatePool(poolId)` | Inactivates a pool. |
| `withdrawTokens(token, amount)` | Allows withdraw tokens due an emergency. |
| `withdrawEther(amount)` | Allows withdraw ether (if exists) due an emergency. |

---

### 🌱 User Actions

| Function | Description |
|----------|-------------|
| `stake(poolId, amount)` | Stake tokens in a selected pool; updates rewards first. |
| `unStake(poolId, amount)` | Withdraw staked tokens; also updates user rewards. |
| `claimRewards(poolId)` | Claims accumulated rewards — **allowed once every 24h**. |

---

## ⏱️ Reward Distribution Logic

Rewards increase based on time elapsed:

---

## ✨ Author

Project created by **Julio** 
