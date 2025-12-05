// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/math/Math.sol";
import "../interfaces/IERC4626.sol";

/// @title DebtEngine - Zero-liquidation borrowing with 5.5% fixed APR
/// @notice Borrow against vault positions with auto-repay and 180% min collateral
contract DebtEngine is ReentrancyGuard {
    using SafeERC20 for IERC20;
    using Math for uint256;
    
    struct Position {
        uint256 collateral; // Vault shares as collateral
        uint256 debt; // USDC debt amount
        uint256 lastUpdate; // Last interest accrual
        address vault; // Vault address
    }
    
    IERC20 public immutable usdc;
    address public immutable immortalReserve;
    address public immutable veVeilRewards;
    address public immutable treasury;
    
    uint256 public constant INTEREST_RATE = 550; // 5.5% APR
    uint256 public constant RATE_DENOMINATOR = 10000;
    uint256 public constant MIN_COLLATERAL_RATIO = 18000; // 180%
    uint256 public constant SECONDS_PER_YEAR = 365 days;
    
    mapping(address => Position) public positions;
    mapping(address => bool) public approvedVaults;
    
    uint256 public totalDebt;
    uint256 public totalInterestAccrued;
    
    event Borrowed(address indexed user, uint256 amount, uint256 collateral);
    event Repaid(address indexed user, uint256 amount);
    event InterestAccrued(address indexed user, uint256 interest);
    event AutoRepay(address indexed user, uint256 amount);
    
    modifier onlyApprovedVault(address vault) {
        require(approvedVaults[vault], "DebtEngine: vault not approved");
        _;
    }
    
    constructor(
        address _usdc,
        address _immortalReserve,
        address _veVeilRewards,
        address _treasury
    ) {
        usdc = IERC20(_usdc);
        immortalReserve = _immortalReserve;
        veVeilRewards = _veVeilRewards;
        treasury = _treasury;
    }
    
    /// @notice Approve a vault for collateral
    /// @param vault Vault address to approve
    function approveVault(address vault) external {
        // In production, this would be governance-controlled
        approvedVaults[vault] = true;
    }
    
    /// @notice Borrow USDC against vault shares
    /// @param vault Vault to use as collateral
    /// @param collateralShares Amount of vault shares to deposit
    /// @param borrowAmount Amount of USDC to borrow
    function borrow(
        address vault,
        uint256 collateralShares,
        uint256 borrowAmount
    ) external nonReentrant onlyApprovedVault(vault) {
        require(collateralShares > 0 && borrowAmount > 0, "DebtEngine: zero amount");
        
        _accrueInterest(msg.sender);
        
        Position storage pos = positions[msg.sender];
        
        // Transfer collateral
        IERC20(vault).safeTransferFrom(msg.sender, address(this), collateralShares);
        
        pos.collateral += collateralShares;
        pos.debt += borrowAmount;
        pos.vault = vault;
        pos.lastUpdate = block.timestamp;
        
        // Check collateral ratio
        uint256 collateralValue = IERC4626(vault).convertToAssets(pos.collateral);
        require(
            collateralValue * RATE_DENOMINATOR >= pos.debt * MIN_COLLATERAL_RATIO,
            "DebtEngine: insufficient collateral"
        );
        
        totalDebt += borrowAmount;
        
        usdc.safeTransfer(msg.sender, borrowAmount);
        
        emit Borrowed(msg.sender, borrowAmount, collateralShares);
    }
    
    /// @notice Repay USDC debt
    /// @param amount Amount of USDC to repay
    function repay(uint256 amount) external nonReentrant {
        require(amount > 0, "DebtEngine: zero amount");
        
        _accrueInterest(msg.sender);
        
        Position storage pos = positions[msg.sender];
        require(pos.debt > 0, "DebtEngine: no debt");
        
        if (amount > pos.debt) {
            amount = pos.debt;
        }
        
        usdc.safeTransferFrom(msg.sender, address(this), amount);
        
        pos.debt -= amount;
        totalDebt -= amount;
        
        // Distribute interest: 70% to Immortal Reserve, 20% to veVEIL, 10% to Treasury
        uint256 immortalAmount = (amount * 7000) / RATE_DENOMINATOR;
        uint256 veVeilAmount = (amount * 2000) / RATE_DENOMINATOR;
        uint256 treasuryAmount = amount - immortalAmount - veVeilAmount;
        
        usdc.safeTransfer(immortalReserve, immortalAmount);
        usdc.safeTransfer(veVeilRewards, veVeilAmount);
        usdc.safeTransfer(treasury, treasuryAmount);
        
        emit Repaid(msg.sender, amount);
    }
    
    /// @notice Auto-repay debt using vault yields
    /// @param user User to auto-repay for
    function autoRepay(address user) external {
        _accrueInterest(user);
        
        Position storage pos = positions[user];
        if (pos.debt == 0) return;
        
        // Check if vault has enough yield to cover some debt
        IERC4626 vault = IERC4626(pos.vault);
        uint256 currentValue = vault.convertToAssets(pos.collateral);
        uint256 minCollateralValue = (pos.debt * MIN_COLLATERAL_RATIO) / RATE_DENOMINATOR;
        
        if (currentValue > minCollateralValue) {
            uint256 excessValue = currentValue - minCollateralValue;
            uint256 repayAmount = Math.min(excessValue / 2, pos.debt); // Repay up to half of excess
            
            if (repayAmount > 0) {
                uint256 sharesToRedeem = vault.convertToShares(repayAmount);
                pos.collateral -= sharesToRedeem;
                pos.debt -= repayAmount;
                totalDebt -= repayAmount;
                
                // Redeem shares and use proceeds to repay
                vault.redeem(sharesToRedeem, address(this), address(this));
                
                // Distribute as per interest split
                uint256 immortalAmount = (repayAmount * 7000) / RATE_DENOMINATOR;
                uint256 veVeilAmount = (repayAmount * 2000) / RATE_DENOMINATOR;
                uint256 treasuryAmount = repayAmount - immortalAmount - veVeilAmount;
                
                usdc.safeTransfer(immortalReserve, immortalAmount);
                usdc.safeTransfer(veVeilRewards, veVeilAmount);
                usdc.safeTransfer(treasury, treasuryAmount);
                
                emit AutoRepay(user, repayAmount);
            }
        }
    }
    
    /// @notice Get current debt including accrued interest
    /// @param user User address
    /// @return debt Current debt amount
    function getCurrentDebt(address user) external view returns (uint256 debt) {
        Position memory pos = positions[user];
        if (pos.debt == 0) return 0;
        
        uint256 timeElapsed = block.timestamp - pos.lastUpdate;
        uint256 interest = (pos.debt * INTEREST_RATE * timeElapsed) / (RATE_DENOMINATOR * SECONDS_PER_YEAR);
        
        return pos.debt + interest;
    }
    
    /// @notice Get collateral ratio for a position
    /// @param user User address
    /// @return ratio Collateral ratio (scaled by RATE_DENOMINATOR)
    function getCollateralRatio(address user) external view returns (uint256 ratio) {
        Position memory pos = positions[user];
        if (pos.debt == 0) return type(uint256).max;
        
        uint256 collateralValue = IERC4626(pos.vault).convertToAssets(pos.collateral);
        return (collateralValue * RATE_DENOMINATOR) / pos.debt;
    }
    
    function _accrueInterest(address user) internal {
        Position storage pos = positions[user];
        if (pos.debt == 0) return;
        
        uint256 timeElapsed = block.timestamp - pos.lastUpdate;
        if (timeElapsed == 0) return;
        
        uint256 interest = (pos.debt * INTEREST_RATE * timeElapsed) / (RATE_DENOMINATOR * SECONDS_PER_YEAR);
        
        pos.debt += interest;
        pos.lastUpdate = block.timestamp;
        totalDebt += interest;
        totalInterestAccrued += interest;
        
        emit InterestAccrued(user, interest);
    }
}