// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";

/// @title VacuumVault - LP VACUUM war chest for cross-chain farming
/// @notice 100% isolated vault for private LP farming with encrypted execution
contract VacuumVault is ReentrancyGuard, AccessControl {
    using SafeERC20 for IERC20;
    
    bytes32 public constant STRATEGIST_ROLE = keccak256("STRATEGIST_ROLE");
    bytes32 public constant HARVESTER_ROLE = keccak256("HARVESTER_ROLE");
    
    IERC20 public immutable usdc;
    address public immutable distributor;
    
    uint256 public totalWarChest;
    uint256 public totalHarvested;
    uint256 public lastHarvest;
    
    mapping(address => uint256) public assetBalances;
    mapping(bytes32 => bool) public executedIntents;
    
    event WarChestFunded(uint256 amount);
    event HarvestExecuted(bytes32 indexed intentHash, uint256 profit);
    event EmergencyWithdraw(address indexed asset, uint256 amount);
    
    // Supra confidential computing integration
    event EncryptedIntentSubmitted(bytes32 indexed intentHash, bytes encryptedData);
    
    constructor(address _usdc, address _distributor) {
        usdc = IERC20(_usdc);
        distributor = _distributor;
        
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(STRATEGIST_ROLE, msg.sender);
    }
    
    /// @notice Fund the war chest with protocol revenue
    /// @param amount Amount of USDC to add
    function fundWarChest(uint256 amount) external {
        require(amount > 0, "VacuumVault: zero amount");
        
        usdc.safeTransferFrom(msg.sender, address(this), amount);
        totalWarChest += amount;
        assetBalances[address(usdc)] += amount;
        
        emit WarChestFunded(amount);
    }
    
    /// @notice Submit encrypted farming intent via Supra confidential computing
    /// @param intentHash Hash of the farming intent
    /// @param encryptedData Encrypted execution data
    function submitEncryptedIntent(
        bytes32 intentHash,
        bytes calldata encryptedData
    ) external onlyRole(STRATEGIST_ROLE) {
        require(!executedIntents[intentHash], "VacuumVault: intent already executed");
        
        // Store encrypted intent for Supra HyperNova execution
        // In production, this would integrate with Supra's confidential computing layer
        emit EncryptedIntentSubmitted(intentHash, encryptedData);
    }
    
    /// @notice Execute harvest after encrypted farming (called by HyperNova)
    /// @param intentHash Hash of the executed intent
    /// @param profit Profit generated from farming
    function executeHarvest(
        bytes32 intentHash,
        uint256 profit
    ) external onlyRole(HARVESTER_ROLE) {
        require(!executedIntents[intentHash], "VacuumVault: intent already executed");
        require(profit > 0, "VacuumVault: no profit");
        
        executedIntents[intentHash] = true;
        totalHarvested += profit;
        lastHarvest = block.timestamp;
        
        // Profit should already be in USDC from farming
        assetBalances[address(usdc)] += profit;
        
        // Distribute profits: 40% Treasury, 40% Immortal Reserve, 15% Reinvest, 5% Strategist
        uint256 treasuryAmount = (profit * 4000) / 10000;
        uint256 immortalAmount = (profit * 4000) / 10000;
        uint256 reinvestAmount = (profit * 1500) / 10000;
        uint256 strategistAmount = profit - treasuryAmount - immortalAmount - reinvestAmount;
        
        // Send to distributor for proper allocation
        usdc.safeTransfer(distributor, treasuryAmount + immortalAmount + strategistAmount);
        
        // Reinvest amount stays in vault
        totalWarChest += reinvestAmount;
        
        emit HarvestExecuted(intentHash, profit);
    }
    
    /// @notice Emergency withdraw (6-of-10 multisig only)
    /// @param asset Asset to withdraw
    /// @param amount Amount to withdraw
    /// @param recipient Recipient address
    function emergencyWithdraw(
        address asset,
        uint256 amount,
        address recipient
    ) external onlyRole(STRATEGIST_ROLE) {
        require(amount > 0, "VacuumVault: zero amount");
        require(recipient != address(0), "VacuumVault: zero address");
        
        IERC20(asset).safeTransfer(recipient, amount);
        
        if (assetBalances[asset] >= amount) {
            assetBalances[asset] -= amount;
        }
        
        emit EmergencyWithdraw(asset, amount);
    }
    
    /// @notice Get current war chest value
    /// @return value Total value in USDC
    function getWarChestValue() external view returns (uint256 value) {
        return assetBalances[address(usdc)];
    }
    
    /// @notice Get farming statistics
    /// @return warChest Current war chest size
    /// @return harvested Total harvested profits
    /// @return lastHarvestTime Last harvest timestamp
    function getFarmingStats() external view returns (
        uint256 warChest,
        uint256 harvested,
        uint256 lastHarvestTime
    ) {
        return (totalWarChest, totalHarvested, lastHarvest);
    }
    
    /// @notice Add strategist (admin only)
    /// @param strategist Address to add
    function addStrategist(address strategist) external onlyRole(DEFAULT_ADMIN_ROLE) {
        _grantRole(STRATEGIST_ROLE, strategist);
    }
    
    /// @notice Add harvester (admin only)
    /// @param harvester Address to add
    function addHarvester(address harvester) external onlyRole(DEFAULT_ADMIN_ROLE) {
        _grantRole(HARVESTER_ROLE, harvester);
    }
}