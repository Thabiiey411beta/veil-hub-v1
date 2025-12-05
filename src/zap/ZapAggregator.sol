// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "../interfaces/IERC4626.sol";

/// @title ZapAggregator - Cross-chain zap using Supra HyperNova
/// @notice One-click deposits from any chain using bridgeless swaps
contract ZapAggregator is ReentrancyGuard {
    using SafeERC20 for IERC20;
    
    struct ZapOrder {
        address fromToken;
        address toVault;
        uint256 fromAmount;
        uint256 minShares;
        address recipient;
        bytes hyperNovaData; // Encrypted routing data for Supra HyperNova
    }
    
    mapping(address => bool) public approvedVaults;
    mapping(bytes32 => bool) public executedOrders;
    
    uint256 public zapFee = 30; // 0.3%
    uint256 public constant FEE_DENOMINATOR = 10000;
    address public feeRecipient;
    
    event ZapInitiated(bytes32 indexed orderId, address indexed user, address fromToken, address toVault, uint256 amount);
    event ZapCompleted(bytes32 indexed orderId, uint256 sharesReceived);
    event HyperNovaSwap(bytes32 indexed orderId, bytes encryptedData);
    
    constructor(address _feeRecipient) {
        feeRecipient = _feeRecipient;
    }
    
    /// @notice Initiate cross-chain zap using Supra HyperNova
    /// @param order Zap order details
    /// @return orderId Unique order identifier
    function zapIn(ZapOrder calldata order) external nonReentrant returns (bytes32 orderId) {
        require(approvedVaults[order.toVault], "ZapAggregator: vault not approved");
        require(order.fromAmount > 0, "ZapAggregator: zero amount");
        require(order.recipient != address(0), "ZapAggregator: zero recipient");
        
        orderId = keccak256(abi.encodePacked(
            msg.sender,
            order.fromToken,
            order.toVault,
            order.fromAmount,
            block.timestamp,
            block.number
        ));
        
        require(!executedOrders[orderId], "ZapAggregator: order exists");
        
        // Transfer tokens from user
        IERC20(order.fromToken).safeTransferFrom(msg.sender, address(this), order.fromAmount);
        
        // Calculate fee
        uint256 fee = (order.fromAmount * zapFee) / FEE_DENOMINATOR;
        uint256 swapAmount = order.fromAmount - fee;
        
        if (fee > 0) {
            IERC20(order.fromToken).safeTransfer(feeRecipient, fee);
        }
        
        // Emit HyperNova swap event with encrypted routing data
        emit HyperNovaSwap(orderId, order.hyperNovaData);
        
        emit ZapInitiated(orderId, msg.sender, order.fromToken, order.toVault, swapAmount);
    }
    
    /// @notice Complete zap after HyperNova execution (called by HyperNova relayer)
    /// @param orderId Order identifier
    /// @param vaultAsset Vault's underlying asset
    /// @param assetAmount Amount of vault asset received
    /// @param vault Target vault address
    /// @param recipient Share recipient
    /// @param minShares Minimum shares expected
    function completeZap(
        bytes32 orderId,
        address vaultAsset,
        uint256 assetAmount,
        address vault,
        address recipient,
        uint256 minShares
    ) external {
        require(!executedOrders[orderId], "ZapAggregator: already executed");
        require(approvedVaults[vault], "ZapAggregator: vault not approved");
        
        executedOrders[orderId] = true;
        
        // Deposit to vault
        IERC20(vaultAsset).safeApprove(vault, assetAmount);
        uint256 shares = IERC4626(vault).deposit(assetAmount, recipient);
        
        require(shares >= minShares, "ZapAggregator: insufficient shares");
        
        emit ZapCompleted(orderId, shares);
    }
    
    /// @notice Zap out from vault to any token (reverse operation)
    /// @param vault Vault to withdraw from
    /// @param shares Amount of shares to redeem
    /// @param toToken Target token
    /// @param minAmount Minimum amount expected
    /// @param hyperNovaData Encrypted routing data
    /// @return orderId Order identifier
    function zapOut(
        address vault,
        uint256 shares,
        address toToken,
        uint256 minAmount,
        bytes calldata hyperNovaData
    ) external nonReentrant returns (bytes32 orderId) {
        require(approvedVaults[vault], "ZapAggregator: vault not approved");
        require(shares > 0, "ZapAggregator: zero shares");
        
        orderId = keccak256(abi.encodePacked(
            msg.sender,
            vault,
            toToken,
            shares,
            block.timestamp,
            block.number
        ));
        
        // Redeem from vault
        IERC20(vault).safeTransferFrom(msg.sender, address(this), shares);
        uint256 assets = IERC4626(vault).redeem(shares, address(this), address(this));
        
        // Emit HyperNova swap event
        emit HyperNovaSwap(orderId, hyperNovaData);
        
        emit ZapInitiated(orderId, msg.sender, vault, toToken, assets);
    }
    
    /// @notice Complete zap out (called by HyperNova relayer)
    /// @param orderId Order identifier
    /// @param toToken Target token
    /// @param amount Amount received
    /// @param recipient Token recipient
    function completeZapOut(
        bytes32 orderId,
        address toToken,
        uint256 amount,
        address recipient
    ) external {
        require(!executedOrders[orderId], "ZapAggregator: already executed");
        
        executedOrders[orderId] = true;
        
        // Calculate fee
        uint256 fee = (amount * zapFee) / FEE_DENOMINATOR;
        uint256 userAmount = amount - fee;
        
        if (fee > 0) {
            IERC20(toToken).safeTransfer(feeRecipient, fee);
        }
        
        IERC20(toToken).safeTransfer(recipient, userAmount);
        
        emit ZapCompleted(orderId, userAmount);
    }
    
    /// @notice Approve vault for zapping
    /// @param vault Vault address
    function approveVault(address vault) external {
        // In production, this would be governance-controlled
        approvedVaults[vault] = true;
    }
    
    /// @notice Set zap fee
    /// @param _zapFee New fee (basis points)
    function setZapFee(uint256 _zapFee) external {
        require(_zapFee <= 100, "ZapAggregator: fee too high"); // Max 1%
        zapFee = _zapFee;
    }
    
    /// @notice Emergency token recovery
    /// @param token Token to recover
    /// @param amount Amount to recover
    function emergencyRecover(address token, uint256 amount) external {
        IERC20(token).safeTransfer(feeRecipient, amount);
    }
}