// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "../../interfaces/IVeilToken.sol";

/// @title ImmortalReserve - Perpetual USDC dividend system for burned VEIL
/// @notice Burn VEIL to get Immortal Shares that earn perpetual USDC dividends
contract ImmortalReserve is ERC20, ReentrancyGuard {
    using SafeERC20 for IERC20;
    
    IVeilToken public immutable veilToken;
    IERC20 public immutable usdc;
    
    uint256 public totalDividends;
    uint256 public dividendsPerShare;
    uint256 public constant PRECISION = 1e18;
    
    mapping(address => uint256) public lastDividendPerShare;
    mapping(address => uint256) public pendingDividends;
    
    event VeilBurned(address indexed user, uint256 veilAmount, uint256 immortalShares);
    event DividendsDistributed(uint256 amount);
    event DividendsClaimed(address indexed user, uint256 amount);
    
    constructor(address _veilToken, address _usdc) ERC20("Immortal Shares", "iVEIL") {
        veilToken = IVeilToken(_veilToken);
        usdc = IERC20(_usdc);
    }
    
    /// @notice Burn VEIL tokens to receive Immortal Shares
    /// @param veilAmount Amount of VEIL to burn
    /// @return immortalShares Amount of Immortal Shares received
    function burnVeilForImmortalShares(uint256 veilAmount) external nonReentrant returns (uint256 immortalShares) {
        require(veilAmount > 0, "ImmortalReserve: zero amount");
        
        _updateDividends(msg.sender);
        
        // 1:1 ratio for simplicity - could be adjusted based on tokenomics
        immortalShares = veilAmount;
        
        veilToken.burnFrom(msg.sender, veilAmount);
        _mint(msg.sender, immortalShares);
        
        lastDividendPerShare[msg.sender] = dividendsPerShare;
        
        emit VeilBurned(msg.sender, veilAmount, immortalShares);
    }
    
    /// @notice Distribute USDC dividends to all Immortal Share holders
    /// @param amount Amount of USDC to distribute
    function distributeDividends(uint256 amount) external {
        require(amount > 0, "ImmortalReserve: zero amount");
        require(totalSupply() > 0, "ImmortalReserve: no shares");
        
        usdc.safeTransferFrom(msg.sender, address(this), amount);
        
        totalDividends += amount;
        dividendsPerShare += (amount * PRECISION) / totalSupply();
        
        emit DividendsDistributed(amount);
    }
    
    /// @notice Claim pending USDC dividends
    /// @return claimed Amount of USDC claimed
    function claimDividends() external nonReentrant returns (uint256 claimed) {
        _updateDividends(msg.sender);
        
        claimed = pendingDividends[msg.sender];
        if (claimed > 0) {
            pendingDividends[msg.sender] = 0;
            usdc.safeTransfer(msg.sender, claimed);
            emit DividendsClaimed(msg.sender, claimed);
        }
    }
    
    /// @notice Get pending dividends for a user
    /// @param user Address to check
    /// @return pending Amount of pending USDC dividends
    function getPendingDividends(address user) external view returns (uint256 pending) {
        uint256 userShares = balanceOf(user);
        if (userShares == 0) return 0;
        
        uint256 userLastDividendPerShare = lastDividendPerShare[user];
        uint256 newDividends = ((dividendsPerShare - userLastDividendPerShare) * userShares) / PRECISION;
        
        return pendingDividends[user] + newDividends;
    }
    
    /// @notice Get current dividend yield (annual %)
    /// @return yield Current annual yield percentage (scaled by 100)
    function getCurrentYield() external view returns (uint256 yield) {
        if (totalSupply() == 0) return 0;
        
        // Estimate based on last 30 days of dividends
        // This is a simplified calculation - in production would track historical data
        uint256 totalValue = totalSupply(); // Assuming 1:1 with original VEIL value
        if (totalValue == 0) return 0;
        
        // Return yield as percentage * 100 (e.g., 650 = 6.5%)
        return (totalDividends * 10000) / totalValue;
    }
    
    function _updateDividends(address user) internal {
        uint256 userShares = balanceOf(user);
        if (userShares == 0) return;
        
        uint256 userLastDividendPerShare = lastDividendPerShare[user];
        uint256 newDividends = ((dividendsPerShare - userLastDividendPerShare) * userShares) / PRECISION;
        
        if (newDividends > 0) {
            pendingDividends[user] += newDividends;
        }
        
        lastDividendPerShare[user] = dividendsPerShare;
    }
    
    function _update(address from, address to, uint256 value) internal override {
        if (from != address(0)) {
            _updateDividends(from);
        }
        if (to != address(0)) {
            _updateDividends(to);
        }
        
        super._update(from, to, value);
        
        if (to != address(0)) {
            lastDividendPerShare[to] = dividendsPerShare;
        }
    }
}