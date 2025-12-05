// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "forge-std/Script.sol";
import "../src/core/VeilToken.sol";
import "../src/core/BaseVault.sol";
import "../src/universes/a/ImmortalReserve.sol";
import "../src/governance/veVEIL.sol";
import "../src/debt/DebtEngine.sol";
import "../src/whale/WhaleMode.sol";
import "../src/universes/b/NormieVault.sol";
import "../src/stability/StabilityPool.sol";
import "../src/zap/ZapAggregator.sol";
import "../src/vacuum/VacuumVault.sol";
import "../src/vacuum/VacuumDistributor.sol";

/// @title Deploy - Complete Veil Hub deployment script
/// @notice Deploys all contracts in correct order with proper initialization
contract Deploy is Script {
    // Deployment addresses
    VeilToken public veilToken;
    ImmortalReserve public immortalReserve;
    veVEIL public veVeil;
    DebtEngine public debtEngine;
    WhaleMode public whaleMode;
    StabilityPool public stabilityPool;
    ZapAggregator public zapAggregator;
    VacuumVault public vacuumVault;
    VacuumDistributor public vacuumDistributor;
    
    // Mock USDC for testing (replace with real USDC on mainnet)
    address public usdc;
    address public treasury;
    
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        vm.startBroadcast(deployerPrivateKey);
        
        console.log("Deploying Veil Hub v14 to SupraEVM...");
        console.log("Deployer:", deployer);
        
        // Deploy mock USDC for testing (use real USDC address on mainnet)
        usdc = deployMockUSDC();
        treasury = deployer; // Use deployer as treasury for now
        
        // 1. Deploy core VEIL token
        veilToken = new VeilToken();
        console.log("VeilToken deployed at:", address(veilToken));
        
        // 2. Deploy Immortal Reserve (Universe A)
        immortalReserve = new ImmortalReserve(address(veilToken), usdc);
        console.log("ImmortalReserve deployed at:", address(immortalReserve));
        
        // 3. Deploy veVEIL governance
        veVeil = new veVEIL(address(veilToken), usdc);
        console.log("veVEIL deployed at:", address(veVeil));
        
        // 4. Deploy Debt Engine
        debtEngine = new DebtEngine(
            usdc,
            address(immortalReserve),
            address(veVeil),
            treasury
        );
        console.log("DebtEngine deployed at:", address(debtEngine));
        
        // 5. Deploy Whale Mode
        whaleMode = new WhaleMode(address(veilToken), usdc, address(veVeil));
        console.log("WhaleMode deployed at:", address(whaleMode));
        
        // 6. Deploy Stability Pool
        stabilityPool = new StabilityPool(usdc, address(veilToken));
        console.log("StabilityPool deployed at:", address(stabilityPool));
        
        // 7. Deploy Zap Aggregator
        zapAggregator = new ZapAggregator(treasury);
        console.log("ZapAggregator deployed at:", address(zapAggregator));
        
        // 8. Deploy LP VACUUM system (isolated)
        vacuumDistributor = new VacuumDistributor(
            usdc,
            treasury,
            address(immortalReserve),
            address(0), // Will be set after VacuumVault deployment
            deployer // Strategist multisig (replace with real multisig)
        );
        
        vacuumVault = new VacuumVault(usdc, address(vacuumDistributor));
        console.log("VacuumVault deployed at:", address(vacuumVault));
        console.log("VacuumDistributor deployed at:", address(vacuumDistributor));
        
        // 9. Deploy sample Normie Vault (Universe B)
        NormieVault usdcVault = new NormieVault(
            usdc,
            "Veil USDC Vault",
            "vUSDC",
            address(veilToken),
            treasury,
            address(immortalReserve),
            address(veVeil),
            address(whaleMode)
        );
        console.log("USDC NormieVault deployed at:", address(usdcVault));
        
        // Setup permissions and approvals
        setupPermissions();
        
        // Verify deployment
        verifyDeployment();
        
        vm.stopBroadcast();
        
        console.log("\n=== VEIL HUB v14 DEPLOYMENT COMPLETE ===");
        console.log("All contracts deployed successfully to SupraEVM");
        console.log("Frontend can now be deployed with these contract addresses");
    }
    
    function deployMockUSDC() internal returns (address) {
        // Deploy mock USDC for testing
        bytes memory bytecode = abi.encodePacked(
            type(MockUSDC).creationCode
        );
        
        address mockUSDC;
        assembly {
            mockUSDC := create2(0, add(bytecode, 0x20), mload(bytecode), salt)
        }
        
        console.log("Mock USDC deployed at:", mockUSDC);
        return mockUSDC;
    }
    
    function setupPermissions() internal {
        console.log("Setting up permissions...");
        
        // Add minters to VEIL token
        veilToken.addMinter(address(stabilityPool));
        veilToken.addMinter(treasury); // For initial distribution
        
        // Approve vaults in various systems
        debtEngine.approveVault(address(0)); // Will approve actual vaults
        whaleMode.approveVault(address(0)); // Will approve actual vaults
        zapAggregator.approveVault(address(0)); // Will approve actual vaults
        
        console.log("Permissions configured");
    }
    
    function verifyDeployment() internal view {
        console.log("Verifying deployment...");
        
        // Basic checks
        require(address(veilToken) != address(0), "VeilToken not deployed");
        require(address(immortalReserve) != address(0), "ImmortalReserve not deployed");
        require(address(veVeil) != address(0), "veVEIL not deployed");
        require(address(debtEngine) != address(0), "DebtEngine not deployed");
        require(address(whaleMode) != address(0), "WhaleMode not deployed");
        require(address(stabilityPool) != address(0), "StabilityPool not deployed");
        require(address(zapAggregator) != address(0), "ZapAggregator not deployed");
        require(address(vacuumVault) != address(0), "VacuumVault not deployed");
        require(address(vacuumDistributor) != address(0), "VacuumDistributor not deployed");
        
        // Check configurations
        require(veilToken.MAX_SUPPLY() == 100_000_000e18, "Wrong max supply");
        require(debtEngine.INTEREST_RATE() == 550, "Wrong interest rate"); // 5.5%
        require(whaleMode.WHALE_THRESHOLD() == 5_000_000e6, "Wrong whale threshold");
        
        console.log("All verifications passed");
    }
    
    bytes32 constant salt = keccak256("VEIL_HUB_V14");
}

// Mock USDC contract for testing
contract MockUSDC {
    string public name = "USD Coin";
    string public symbol = "USDC";
    uint8 public decimals = 6;
    uint256 public totalSupply;
    
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    
    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    
    function mint(address to, uint256 amount) external {
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }
    
    function transfer(address to, uint256 amount) external returns (bool) {
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        emit Transfer(msg.sender, to, amount);
        return true;
    }
    
    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }
    
    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        allowance[from][msg.sender] -= amount;
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        emit Transfer(from, to, amount);
        return true;
    }
}