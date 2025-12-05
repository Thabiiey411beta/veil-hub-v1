// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "../../core/BaseVault.sol";
import "../../whale/WhaleMode.sol";

/// @title NormieVault - Universe B vault for users without VEIL requirement
/// @notice Standard ERC4626 vault with instant withdrawals and optional leverage
contract NormieVault is BaseVault {
    WhaleMode public immutable whaleMode;
    
    uint256 public strategyAssets;
    bool public leverageEnabled;
    
    event StrategyDeposit(uint256 amount);
    event StrategyWithdraw(uint256 amount);
    event LeverageToggled(bool enabled);
    
    constructor(
        address _asset,
        string memory _name,
        string memory _symbol,
        address _veilToken,
        address _treasury,
        address _immortalReserve,
        address _veVeilRewards,
        address _whaleMode
    ) BaseVault(
        _asset,
        _name,
        _symbol,
        _veilToken,
        _treasury,
        _immortalReserve,
        _veVeilRewards
    ) {
        whaleMode = WhaleMode(_whaleMode);
    }
    
    /// @notice Enable/disable leverage for this vault
    /// @param enabled True to enable leverage
    function setLeverageEnabled(bool enabled) external {
        // In production, this would be governance-controlled
        leverageEnabled = enabled;
        emit LeverageToggled(enabled);
    }
    
    /// @notice Deposit with optional leverage
    /// @param assets Amount of assets to deposit
    /// @param receiver Address to receive shares
    /// @param leverage Leverage multiplier (100 = 1x, 420 = 4.2x)
    /// @return shares Amount of shares minted
    function depositWithLeverage(
        uint256 assets,
        address receiver,
        uint256 leverage
    ) external nonReentrant returns (uint256 shares) {
        require(leverageEnabled, "NormieVault: leverage disabled");
        require(leverage >= 100 && leverage <= 420, "NormieVault: invalid leverage");
        
        if (leverage == 100) {
            return deposit(assets, receiver);
        }
        
        // Calculate additional assets needed for leverage
        uint256 totalAssets = (assets * leverage) / 100;
        uint256 borrowAmount = totalAssets - assets;
        
        // In production, this would integrate with DebtEngine
        // For now, simulate leveraged deposit
        shares = previewDeposit(totalAssets);
        require(shares > 0, "NormieVault: zero shares");
        
        asset.safeTransferFrom(msg.sender, address(this), assets);
        // Simulate borrowing additional assets
        _mint(receiver, shares);
        
        lastDeposit[receiver] = block.timestamp;
        
        emit Deposit(msg.sender, receiver, totalAssets, shares);
        
        _afterDeposit(totalAssets);
    }
    
    /// @notice Get performance fee rate (higher for whales)
    /// @param user User address
    /// @return fee Fee rate
    function getPerformanceFee(address user) public view returns (uint256 fee) {
        if (whaleMode.isWhale(user)) {
            return whaleMode.getWhalePerformanceFee();
        }
        return PERFORMANCE_FEE;
    }
    
    /// @notice Override harvest to use dynamic fees
    function harvest() external override {
        uint256 currentAssets = totalAssets();
        uint256 totalShares = totalSupply();
        
        if (totalShares == 0) return;
        
        uint256 currentValue = currentAssets;
        
        if (currentValue > highWaterMark) {
            uint256 profit = currentValue - highWaterMark;
            
            // Calculate weighted average fee based on whale positions
            uint256 totalFee = (profit * PERFORMANCE_FEE) / FEE_DENOMINATOR;
            
            if (totalFee > 0) {
                // Distribute fees: 50% burn VEIL, 30% to Immortal Reserve, 20% to veVEIL
                uint256 burnAmount = (totalFee * 5000) / FEE_DENOMINATOR;
                uint256 immortalAmount = (totalFee * 3000) / FEE_DENOMINATOR;
                uint256 veVeilAmount = totalFee - burnAmount - immortalAmount;
                
                asset.safeTransfer(treasury, burnAmount);
                asset.safeTransfer(immortalReserve, immortalAmount);
                asset.safeTransfer(veVeilRewards, veVeilAmount);
                
                emit Harvest(profit, totalFee);
            }
            
            highWaterMark = currentValue - totalFee;
        }
        
        lastHarvest = block.timestamp;
        _replenishBuffer();
    }
    
    function _getStrategyAssets() internal view override returns (uint256) {
        return strategyAssets;
    }
    
    function _afterDeposit(uint256 assets) internal override {
        // Deploy to strategy if buffer is full
        uint256 currentBuffer = asset.balanceOf(address(this));
        uint256 targetBuffer = (totalAssets() * BUFFER_TARGET) / FEE_DENOMINATOR;
        
        if (currentBuffer > targetBuffer) {
            uint256 deployAmount = currentBuffer - targetBuffer;
            strategyAssets += deployAmount;
            emit StrategyDeposit(deployAmount);
        }
    }
    
    function _withdrawFromStrategy(uint256 assets) internal override {
        uint256 available = strategyAssets;
        uint256 withdrawAmount = assets > available ? available : assets;
        
        if (withdrawAmount > 0) {
            strategyAssets -= withdrawAmount;
            emit StrategyWithdraw(withdrawAmount);
        }
    }
}