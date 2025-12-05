// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @title VacuumDistributor - Immutable profit distribution for LP VACUUM
/// @notice Distributes VACUUM profits: 40% Treasury, 40% Immortal Reserve, 15% Reinvest, 5% Strategist
contract VacuumDistributor {
    using SafeERC20 for IERC20;
    
    IERC20 public immutable usdc;
    address public immutable treasury;
    address public immutable immortalReserve;
    address public immutable vacuumVault;
    address public immutable strategistMultisig;
    
    uint256 public constant TREASURY_SHARE = 4000; // 40%
    uint256 public constant IMMORTAL_SHARE = 4000; // 40%
    uint256 public constant REINVEST_SHARE = 1500; // 15%
    uint256 public constant STRATEGIST_SHARE = 500; // 5%
    uint256 public constant TOTAL_SHARES = 10000; // 100%
    
    uint256 public totalDistributed;
    
    event ProfitsDistributed(
        uint256 total,
        uint256 treasury,
        uint256 immortal,
        uint256 reinvest,
        uint256 strategist
    );
    
    constructor(
        address _usdc,
        address _treasury,
        address _immortalReserve,
        address _vacuumVault,
        address _strategistMultisig
    ) {
        usdc = IERC20(_usdc);
        treasury = _treasury;
        immortalReserve = _immortalReserve;
        vacuumVault = _vacuumVault;
        strategistMultisig = _strategistMultisig;
    }
    
    /// @notice Distribute VACUUM profits according to fixed percentages
    /// @param amount Total profit amount to distribute
    function distributeProfits(uint256 amount) external {
        require(amount > 0, "VacuumDistributor: zero amount");
        
        usdc.safeTransferFrom(msg.sender, address(this), amount);
        
        uint256 treasuryAmount = (amount * TREASURY_SHARE) / TOTAL_SHARES;
        uint256 immortalAmount = (amount * IMMORTAL_SHARE) / TOTAL_SHARES;
        uint256 reinvestAmount = (amount * REINVEST_SHARE) / TOTAL_SHARES;
        uint256 strategistAmount = amount - treasuryAmount - immortalAmount - reinvestAmount;
        
        // Distribute to each recipient
        usdc.safeTransfer(treasury, treasuryAmount);
        usdc.safeTransfer(immortalReserve, immortalAmount);
        usdc.safeTransfer(vacuumVault, reinvestAmount);
        usdc.safeTransfer(strategistMultisig, strategistAmount);
        
        totalDistributed += amount;
        
        emit ProfitsDistributed(
            amount,
            treasuryAmount,
            immortalAmount,
            reinvestAmount,
            strategistAmount
        );
    }
    
    /// @notice Get distribution breakdown for an amount
    /// @param amount Amount to check
    /// @return treasury Treasury share
    /// @return immortal Immortal Reserve share
    /// @return reinvest Reinvestment share
    /// @return strategist Strategist share
    function getDistributionBreakdown(uint256 amount) external pure returns (
        uint256 treasury,
        uint256 immortal,
        uint256 reinvest,
        uint256 strategist
    ) {
        treasury = (amount * TREASURY_SHARE) / TOTAL_SHARES;
        immortal = (amount * IMMORTAL_SHARE) / TOTAL_SHARES;
        reinvest = (amount * REINVEST_SHARE) / TOTAL_SHARES;
        strategist = amount - treasury - immortal - reinvest;
    }
}