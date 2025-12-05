// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/math/Math.sol";
import "../interfaces/IERC4626.sol";
import "../interfaces/IVeilToken.sol";

/// @title BaseVault - Core ERC4626 vault implementation
/// @notice Base vault with performance fees and instant withdrawal buffer
abstract contract BaseVault is ERC20, IERC4626, ReentrancyGuard {
    using SafeERC20 for IERC20;
    using Math for uint256;
    
    IERC20 public immutable asset;
    IVeilToken public immutable veilToken;
    
    uint256 public constant PERFORMANCE_FEE = 1000; // 10%
    uint256 public constant FEE_DENOMINATOR = 10000;
    uint256 public constant BUFFER_TARGET = 1500; // 15%
    
    address public immutable treasury;
    address public immutable immortalReserve;
    address public immutable veVeilRewards;
    
    uint256 public highWaterMark;
    uint256 public lastHarvest;
    uint256 public totalBuffer;
    
    mapping(address => uint256) public lastDeposit;
    
    event Harvest(uint256 profit, uint256 fee);
    event BufferReplenished(uint256 amount);
    
    constructor(
        address _asset,
        string memory _name,
        string memory _symbol,
        address _veilToken,
        address _treasury,
        address _immortalReserve,
        address _veVeilRewards
    ) ERC20(_name, _symbol) {
        asset = IERC20(_asset);
        veilToken = IVeilToken(_veilToken);
        treasury = _treasury;
        immortalReserve = _immortalReserve;
        veVeilRewards = _veVeilRewards;
        lastHarvest = block.timestamp;
    }
    
    /// @notice Get total assets under management
    /// @return Total assets in the vault
    function totalAssets() public view virtual returns (uint256) {
        return asset.balanceOf(address(this)) + _getStrategyAssets();
    }
    
    /// @notice Convert assets to shares
    /// @param assets Amount of assets
    /// @return shares Amount of shares
    function convertToShares(uint256 assets) public view returns (uint256 shares) {
        return _convertToShares(assets, Math.Rounding.Floor);
    }
    
    /// @notice Convert shares to assets
    /// @param shares Amount of shares
    /// @return assets Amount of assets
    function convertToAssets(uint256 shares) public view returns (uint256 assets) {
        return _convertToAssets(shares, Math.Rounding.Floor);
    }
    
    /// @notice Maximum deposit for receiver
    /// @param receiver Address receiving shares
    /// @return Maximum deposit amount
    function maxDeposit(address receiver) public view returns (uint256) {
        return type(uint256).max;
    }
    
    /// @notice Preview deposit
    /// @param assets Amount of assets to deposit
    /// @return shares Amount of shares to receive
    function previewDeposit(uint256 assets) public view returns (uint256 shares) {
        return _convertToShares(assets, Math.Rounding.Floor);
    }
    
    /// @notice Deposit assets
    /// @param assets Amount of assets to deposit
    /// @param receiver Address to receive shares
    /// @return shares Amount of shares minted
    function deposit(uint256 assets, address receiver) public nonReentrant returns (uint256 shares) {
        require(assets > 0, "BaseVault: zero assets");
        
        shares = previewDeposit(assets);
        require(shares > 0, "BaseVault: zero shares");
        
        asset.safeTransferFrom(msg.sender, address(this), assets);
        _mint(receiver, shares);
        
        lastDeposit[receiver] = block.timestamp;
        
        emit Deposit(msg.sender, receiver, assets, shares);
        
        _afterDeposit(assets);
    }
    
    /// @notice Maximum mint for receiver
    /// @param receiver Address receiving shares
    /// @return Maximum mint amount
    function maxMint(address receiver) public view returns (uint256) {
        return type(uint256).max;
    }
    
    /// @notice Preview mint
    /// @param shares Amount of shares to mint
    /// @return assets Amount of assets needed
    function previewMint(uint256 shares) public view returns (uint256 assets) {
        return _convertToAssets(shares, Math.Rounding.Ceil);
    }
    
    /// @notice Mint shares
    /// @param shares Amount of shares to mint
    /// @param receiver Address to receive shares
    /// @return assets Amount of assets deposited
    function mint(uint256 shares, address receiver) public nonReentrant returns (uint256 assets) {
        require(shares > 0, "BaseVault: zero shares");
        
        assets = previewMint(shares);
        
        asset.safeTransferFrom(msg.sender, address(this), assets);
        _mint(receiver, shares);
        
        lastDeposit[receiver] = block.timestamp;
        
        emit Deposit(msg.sender, receiver, assets, shares);
        
        _afterDeposit(assets);
    }
    
    /// @notice Maximum withdraw for owner
    /// @param owner Address of share owner
    /// @return Maximum withdraw amount
    function maxWithdraw(address owner) public view returns (uint256) {
        uint256 shares = balanceOf(owner);
        uint256 assets = _convertToAssets(shares, Math.Rounding.Floor);
        uint256 available = asset.balanceOf(address(this));
        return assets > available ? available : assets;
    }
    
    /// @notice Preview withdraw
    /// @param assets Amount of assets to withdraw
    /// @return shares Amount of shares to burn
    function previewWithdraw(uint256 assets) public view returns (uint256 shares) {
        return _convertToShares(assets, Math.Rounding.Ceil);
    }
    
    /// @notice Withdraw assets
    /// @param assets Amount of assets to withdraw
    /// @param receiver Address to receive assets
    /// @param owner Address of share owner
    /// @return shares Amount of shares burned
    function withdraw(uint256 assets, address receiver, address owner) public nonReentrant returns (uint256 shares) {
        require(assets > 0, "BaseVault: zero assets");
        
        shares = previewWithdraw(assets);
        
        if (msg.sender != owner) {
            _spendAllowance(owner, msg.sender, shares);
        }
        
        _burn(owner, shares);
        
        uint256 available = asset.balanceOf(address(this));
        if (assets > available) {
            _withdrawFromStrategy(assets - available);
        }
        
        asset.safeTransfer(receiver, assets);
        
        emit Withdraw(msg.sender, receiver, owner, assets, shares);
    }
    
    /// @notice Maximum redeem for owner
    /// @param owner Address of share owner
    /// @return Maximum redeem amount
    function maxRedeem(address owner) public view returns (uint256) {
        return balanceOf(owner);
    }
    
    /// @notice Preview redeem
    /// @param shares Amount of shares to redeem
    /// @return assets Amount of assets to receive
    function previewRedeem(uint256 shares) public view returns (uint256 assets) {
        return _convertToAssets(shares, Math.Rounding.Floor);
    }
    
    /// @notice Redeem shares
    /// @param shares Amount of shares to redeem
    /// @param receiver Address to receive assets
    /// @param owner Address of share owner
    /// @return assets Amount of assets withdrawn
    function redeem(uint256 shares, address receiver, address owner) public nonReentrant returns (uint256 assets) {
        require(shares > 0, "BaseVault: zero shares");
        
        if (msg.sender != owner) {
            _spendAllowance(owner, msg.sender, shares);
        }
        
        assets = previewRedeem(shares);
        _burn(owner, shares);
        
        uint256 available = asset.balanceOf(address(this));
        if (assets > available) {
            _withdrawFromStrategy(assets - available);
        }
        
        asset.safeTransfer(receiver, assets);
        
        emit Withdraw(msg.sender, receiver, owner, assets, shares);
    }
    
    /// @notice Harvest strategy profits and distribute fees
    function harvest() external {
        uint256 currentAssets = totalAssets();
        uint256 totalShares = totalSupply();
        
        if (totalShares == 0) return;
        
        uint256 currentValue = currentAssets;
        
        if (currentValue > highWaterMark) {
            uint256 profit = currentValue - highWaterMark;
            uint256 fee = (profit * PERFORMANCE_FEE) / FEE_DENOMINATOR;
            
            if (fee > 0) {
                // Distribute fees: 50% burn VEIL, 30% to Immortal Reserve, 20% to veVEIL
                uint256 burnAmount = (fee * 5000) / FEE_DENOMINATOR;
                uint256 immortalAmount = (fee * 3000) / FEE_DENOMINATOR;
                uint256 veVeilAmount = fee - burnAmount - immortalAmount;
                
                asset.safeTransfer(treasury, burnAmount);
                asset.safeTransfer(immortalReserve, immortalAmount);
                asset.safeTransfer(veVeilRewards, veVeilAmount);
                
                emit Harvest(profit, fee);
            }
            
            highWaterMark = currentValue - fee;
        }
        
        lastHarvest = block.timestamp;
        _replenishBuffer();
    }
    
    /// @notice Replenish withdrawal buffer
    function _replenishBuffer() internal {
        uint256 targetBuffer = (totalAssets() * BUFFER_TARGET) / FEE_DENOMINATOR;
        uint256 currentBuffer = asset.balanceOf(address(this));
        
        if (currentBuffer < targetBuffer) {
            uint256 needed = targetBuffer - currentBuffer;
            _withdrawFromStrategy(needed);
            emit BufferReplenished(needed);
        }
    }
    
    function _convertToShares(uint256 assets, Math.Rounding rounding) internal view returns (uint256) {
        return assets.mulDiv(totalSupply() + 10 ** _decimalsOffset(), totalAssets() + 1, rounding);
    }
    
    function _convertToAssets(uint256 shares, Math.Rounding rounding) internal view returns (uint256) {
        return shares.mulDiv(totalAssets() + 1, totalSupply() + 10 ** _decimalsOffset(), rounding);
    }
    
    function _decimalsOffset() internal view returns (uint8) {
        return 0;
    }
    
    // Abstract functions to be implemented by specific vault types
    function _getStrategyAssets() internal view virtual returns (uint256);
    function _afterDeposit(uint256 assets) internal virtual;
    function _withdrawFromStrategy(uint256 assets) internal virtual;
}