// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/math/Math.sol";
import "../interfaces/IVeilToken.sol";

/// @title veVEIL - Vote-escrowed VEIL for governance and vault boosts
/// @notice Lock VEIL to get veVEIL for voting power and up to 150% vault boost
contract veVEIL is ReentrancyGuard {
    using SafeERC20 for IVeilToken;
    using Math for uint256;
    
    struct LockedBalance {
        uint256 amount;
        uint256 unlockTime;
        uint256 multiplier; // Boost multiplier (100 = 1x, 250 = 2.5x)
    }
    
    IVeilToken public immutable veilToken;
    IERC20 public immutable usdc;
    
    uint256 public constant MIN_LOCK_TIME = 7 days;
    uint256 public constant MAX_LOCK_TIME = 4 * 365 days; // 4 years
    uint256 public constant MAX_MULTIPLIER = 250; // 2.5x max boost
    uint256 public constant BASE_MULTIPLIER = 100; // 1x base
    
    mapping(address => LockedBalance) public locked;
    mapping(address => uint256) public lastRewardPerToken;
    mapping(address => uint256) public pendingRewards;
    
    uint256 public totalLocked;
    uint256 public totalVotingPower;
    uint256 public rewardPerToken;
    uint256 public totalRewards;
    
    event Locked(address indexed user, uint256 amount, uint256 unlockTime, uint256 multiplier);
    event Withdrawn(address indexed user, uint256 amount);
    event RewardsDistributed(uint256 amount);
    event RewardsClaimed(address indexed user, uint256 amount);
    
    constructor(address _veilToken, address _usdc) {
        veilToken = IVeilToken(_veilToken);
        usdc = IERC20(_usdc);
    }
    
    /// @notice Lock VEIL tokens for veVEIL voting power and vault boost
    /// @param amount Amount of VEIL to lock
    /// @param lockTime Duration to lock (in seconds)
    function lock(uint256 amount, uint256 lockTime) external nonReentrant {
        require(amount > 0, "veVEIL: zero amount");
        require(lockTime >= MIN_LOCK_TIME && lockTime <= MAX_LOCK_TIME, "veVEIL: invalid lock time");
        
        LockedBalance storage userLock = locked[msg.sender];
        require(userLock.amount == 0 || block.timestamp >= userLock.unlockTime, "veVEIL: already locked");
        
        _updateRewards(msg.sender);
        
        uint256 unlockTime = block.timestamp + lockTime;
        uint256 multiplier = _calculateMultiplier(lockTime);
        
        veilToken.safeTransferFrom(msg.sender, address(this), amount);
        
        if (userLock.amount > 0) {
            totalLocked -= userLock.amount;
            totalVotingPower -= userLock.amount * userLock.multiplier / BASE_MULTIPLIER;
        }
        
        userLock.amount = amount;
        userLock.unlockTime = unlockTime;
        userLock.multiplier = multiplier;
        
        totalLocked += amount;
        totalVotingPower += amount * multiplier / BASE_MULTIPLIER;
        
        lastRewardPerToken[msg.sender] = rewardPerToken;
        
        emit Locked(msg.sender, amount, unlockTime, multiplier);
    }
    
    /// @notice Withdraw unlocked VEIL tokens
    function withdraw() external nonReentrant {
        LockedBalance storage userLock = locked[msg.sender];
        require(userLock.amount > 0, "veVEIL: no locked tokens");
        require(block.timestamp >= userLock.unlockTime, "veVEIL: still locked");
        
        _updateRewards(msg.sender);
        
        uint256 amount = userLock.amount;
        
        totalLocked -= amount;
        totalVotingPower -= amount * userLock.multiplier / BASE_MULTIPLIER;
        
        delete locked[msg.sender];
        
        veilToken.safeTransfer(msg.sender, amount);
        
        emit Withdrawn(msg.sender, amount);
    }
    
    /// @notice Distribute USDC rewards to veVEIL holders
    /// @param amount Amount of USDC to distribute
    function distributeRewards(uint256 amount) external {
        require(amount > 0, "veVEIL: zero amount");
        require(totalVotingPower > 0, "veVEIL: no voting power");
        
        usdc.safeTransferFrom(msg.sender, address(this), amount);
        
        totalRewards += amount;
        rewardPerToken += (amount * 1e18) / totalVotingPower;
        
        emit RewardsDistributed(amount);
    }
    
    /// @notice Claim pending USDC rewards
    /// @return claimed Amount of USDC claimed
    function claimRewards() external nonReentrant returns (uint256 claimed) {
        _updateRewards(msg.sender);
        
        claimed = pendingRewards[msg.sender];
        if (claimed > 0) {
            pendingRewards[msg.sender] = 0;
            usdc.safeTransfer(msg.sender, claimed);
            emit RewardsClaimed(msg.sender, claimed);
        }
    }
    
    /// @notice Get voting power for a user
    /// @param user Address to check
    /// @return votingPower Current voting power
    function getVotingPower(address user) external view returns (uint256 votingPower) {
        LockedBalance memory userLock = locked[user];
        if (userLock.amount == 0 || block.timestamp >= userLock.unlockTime) {
            return 0;
        }
        return userLock.amount * userLock.multiplier / BASE_MULTIPLIER;
    }
    
    /// @notice Get vault boost multiplier for a user
    /// @param user Address to check
    /// @return multiplier Boost multiplier (100 = 1x, 250 = 2.5x)
    function getBoostMultiplier(address user) external view returns (uint256 multiplier) {
        LockedBalance memory userLock = locked[user];
        if (userLock.amount == 0 || block.timestamp >= userLock.unlockTime) {
            return BASE_MULTIPLIER;
        }
        return userLock.multiplier;
    }
    
    /// @notice Get pending rewards for a user
    /// @param user Address to check
    /// @return pending Amount of pending USDC rewards
    function getPendingRewards(address user) external view returns (uint256 pending) {
        LockedBalance memory userLock = locked[user];
        if (userLock.amount == 0 || block.timestamp >= userLock.unlockTime) {
            return pendingRewards[user];
        }
        
        uint256 userVotingPower = userLock.amount * userLock.multiplier / BASE_MULTIPLIER;
        uint256 newRewards = ((rewardPerToken - lastRewardPerToken[user]) * userVotingPower) / 1e18;
        
        return pendingRewards[user] + newRewards;
    }
    
    function _calculateMultiplier(uint256 lockTime) internal pure returns (uint256) {
        // Linear scaling: MIN_LOCK_TIME = 100 (1x), MAX_LOCK_TIME = 250 (2.5x)
        uint256 timeRatio = (lockTime - MIN_LOCK_TIME) * 1e18 / (MAX_LOCK_TIME - MIN_LOCK_TIME);
        return BASE_MULTIPLIER + (MAX_MULTIPLIER - BASE_MULTIPLIER) * timeRatio / 1e18;
    }
    
    function _updateRewards(address user) internal {
        LockedBalance memory userLock = locked[user];
        if (userLock.amount == 0 || block.timestamp >= userLock.unlockTime) {
            return;
        }
        
        uint256 userVotingPower = userLock.amount * userLock.multiplier / BASE_MULTIPLIER;
        uint256 newRewards = ((rewardPerToken - lastRewardPerToken[user]) * userVotingPower) / 1e18;
        
        if (newRewards > 0) {
            pendingRewards[user] += newRewards;
        }
        
        lastRewardPerToken[user] = rewardPerToken;
    }
}