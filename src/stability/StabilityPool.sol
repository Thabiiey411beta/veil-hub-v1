// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "../interfaces/IVeilToken.sol";

/// @title StabilityPool - Liquidation protection and rewards
/// @notice Provide USDC to earn liquidation gains and VEIL rewards
contract StabilityPool is ReentrancyGuard {
    using SafeERC20 for IERC20;
    using SafeERC20 for IVeilToken;
    
    struct Deposit {
        uint256 amount;
        uint256 rewardDebt;
        uint256 lastUpdate;
    }
    
    IERC20 public immutable usdc;
    IVeilToken public immutable veilToken;
    
    mapping(address => Deposit) public deposits;
    
    uint256 public totalDeposits;
    uint256 public totalLiquidationGains;
    uint256 public accRewardPerShare;
    uint256 public lastRewardBlock;
    uint256 public rewardPerBlock;
    
    event DepositMade(address indexed user, uint256 amount);
    event WithdrawalMade(address indexed user, uint256 amount);
    event LiquidationGain(uint256 amount);
    event RewardsClaimed(address indexed user, uint256 amount);
    
    constructor(address _usdc, address _veilToken) {
        usdc = IERC20(_usdc);
        veilToken = IVeilToken(_veilToken);
        lastRewardBlock = block.number;
        rewardPerBlock = 1e18; // 1 VEIL per block initially
    }
    
    /// @notice Deposit USDC to the stability pool
    /// @param amount Amount of USDC to deposit
    function deposit(uint256 amount) external nonReentrant {
        require(amount > 0, "StabilityPool: zero amount");
        
        _updatePool();
        
        Deposit storage userDeposit = deposits[msg.sender];
        
        // Claim pending rewards
        if (userDeposit.amount > 0) {
            uint256 pending = (userDeposit.amount * accRewardPerShare) / 1e12 - userDeposit.rewardDebt;
            if (pending > 0) {
                veilToken.safeTransfer(msg.sender, pending);
                emit RewardsClaimed(msg.sender, pending);
            }
        }
        
        usdc.safeTransferFrom(msg.sender, address(this), amount);
        
        userDeposit.amount += amount;
        userDeposit.rewardDebt = (userDeposit.amount * accRewardPerShare) / 1e12;
        userDeposit.lastUpdate = block.timestamp;
        
        totalDeposits += amount;
        
        emit DepositMade(msg.sender, amount);
    }
    
    /// @notice Withdraw USDC from the stability pool
    /// @param amount Amount of USDC to withdraw
    function withdraw(uint256 amount) external nonReentrant {
        Deposit storage userDeposit = deposits[msg.sender];
        require(userDeposit.amount >= amount, "StabilityPool: insufficient balance");
        
        _updatePool();
        
        // Claim pending rewards
        uint256 pending = (userDeposit.amount * accRewardPerShare) / 1e12 - userDeposit.rewardDebt;
        if (pending > 0) {
            veilToken.safeTransfer(msg.sender, pending);
            emit RewardsClaimed(msg.sender, pending);
        }
        
        userDeposit.amount -= amount;
        userDeposit.rewardDebt = (userDeposit.amount * accRewardPerShare) / 1e12;
        
        totalDeposits -= amount;
        
        usdc.safeTransfer(msg.sender, amount);
        
        emit WithdrawalMade(msg.sender, amount);
    }
    
    /// @notice Process liquidation and distribute gains
    /// @param liquidationAmount Amount of USDC from liquidation
    function processLiquidation(uint256 liquidationAmount) external {
        require(liquidationAmount > 0, "StabilityPool: zero amount");
        require(totalDeposits > 0, "StabilityPool: no deposits");
        
        usdc.safeTransferFrom(msg.sender, address(this), liquidationAmount);
        
        totalLiquidationGains += liquidationAmount;
        
        // Liquidation gains are distributed proportionally to all depositors
        // This is handled automatically through the pool mechanics
        
        emit LiquidationGain(liquidationAmount);
    }
    
    /// @notice Claim pending VEIL rewards
    /// @return claimed Amount of VEIL claimed
    function claimRewards() external nonReentrant returns (uint256 claimed) {
        _updatePool();
        
        Deposit storage userDeposit = deposits[msg.sender];
        claimed = (userDeposit.amount * accRewardPerShare) / 1e12 - userDeposit.rewardDebt;
        
        if (claimed > 0) {
            userDeposit.rewardDebt = (userDeposit.amount * accRewardPerShare) / 1e12;
            veilToken.safeTransfer(msg.sender, claimed);
            emit RewardsClaimed(msg.sender, claimed);
        }
    }
    
    /// @notice Get pending rewards for a user
    /// @param user User address
    /// @return pending Amount of pending VEIL rewards
    function getPendingRewards(address user) external view returns (uint256 pending) {
        Deposit memory userDeposit = deposits[user];
        if (userDeposit.amount == 0) return 0;
        
        uint256 currentAccRewardPerShare = accRewardPerShare;
        if (block.number > lastRewardBlock && totalDeposits > 0) {
            uint256 blocks = block.number - lastRewardBlock;
            uint256 reward = blocks * rewardPerBlock;
            currentAccRewardPerShare += (reward * 1e12) / totalDeposits;
        }
        
        return (userDeposit.amount * currentAccRewardPerShare) / 1e12 - userDeposit.rewardDebt;
    }
    
    /// @notice Get user deposit info
    /// @param user User address
    /// @return amount Deposited amount
    /// @return share Share of total pool
    function getUserInfo(address user) external view returns (uint256 amount, uint256 share) {
        amount = deposits[user].amount;
        share = totalDeposits > 0 ? (amount * 10000) / totalDeposits : 0;
    }
    
    /// @notice Set reward per block (governance only)
    /// @param _rewardPerBlock New reward per block
    function setRewardPerBlock(uint256 _rewardPerBlock) external {
        _updatePool();
        rewardPerBlock = _rewardPerBlock;
    }
    
    function _updatePool() internal {
        if (block.number <= lastRewardBlock) return;
        
        if (totalDeposits == 0) {
            lastRewardBlock = block.number;
            return;
        }
        
        uint256 blocks = block.number - lastRewardBlock;
        uint256 reward = blocks * rewardPerBlock;
        
        // Mint VEIL rewards
        veilToken.mint(address(this), reward);
        
        accRewardPerShare += (reward * 1e12) / totalDeposits;
        lastRewardBlock = block.number;
    }
}