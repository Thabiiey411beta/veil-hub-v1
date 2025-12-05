// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "forge-std/Test.sol";
import "../src/universes/a/ImmortalReserve.sol";
import "../src/core/VeilToken.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MockUSDC is ERC20 {
    constructor() ERC20("USDC", "USDC") {}
    
    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
    
    function decimals() public pure override returns (uint8) {
        return 6;
    }
}

contract ImmortalReserveTest is Test {
    ImmortalReserve public immortalReserve;
    VeilToken public veilToken;
    MockUSDC public usdc;
    
    address public owner = address(0x1);
    address public user1 = address(0x2);
    address public user2 = address(0x3);
    
    function setUp() public {
        vm.prank(owner);
        veilToken = new VeilToken();
        usdc = new MockUSDC();
        
        immortalReserve = new ImmortalReserve(address(veilToken), address(usdc));
        
        // Setup minter
        vm.prank(owner);
        veilToken.addMinter(owner);
        
        // Mint tokens
        vm.prank(owner);
        veilToken.mint(user1, 10000e18);
        vm.prank(owner);
        veilToken.mint(user2, 5000e18);
        
        usdc.mint(owner, 100000e6);
        usdc.mint(user1, 50000e6);
    }
    
    function testBurnVeilForImmortalShares() public {
        uint256 burnAmount = 1000e18;
        
        vm.prank(user1);
        veilToken.approve(address(immortalReserve), burnAmount);
        
        vm.prank(user1);
        uint256 shares = immortalReserve.burnVeilForImmortalShares(burnAmount);
        
        assertEq(shares, burnAmount);
        assertEq(immortalReserve.balanceOf(user1), burnAmount);
        assertEq(veilToken.balanceOf(user1), 9000e18);
    }
    
    function testDistributeDividends() public {
        // First, create some immortal shares
        vm.prank(user1);
        veilToken.approve(address(immortalReserve), 1000e18);
        vm.prank(user1);
        immortalReserve.burnVeilForImmortalShares(1000e18);
        
        vm.prank(user2);
        veilToken.approve(address(immortalReserve), 500e18);
        vm.prank(user2);
        immortalReserve.burnVeilForImmortalShares(500e18);
        
        // Distribute dividends
        uint256 dividendAmount = 1500e6; // $1500 USDC
        vm.prank(user1);
        usdc.approve(address(immortalReserve), dividendAmount);
        vm.prank(user1);
        immortalReserve.distributeDividends(dividendAmount);
        
        assertEq(immortalReserve.totalDividends(), dividendAmount);
        assertTrue(immortalReserve.dividendsPerShare() > 0);
    }
    
    function testClaimDividends() public {
        // Setup shares
        vm.prank(user1);
        veilToken.approve(address(immortalReserve), 1000e18);
        vm.prank(user1);
        immortalReserve.burnVeilForImmortalShares(1000e18);
        
        // Distribute dividends
        uint256 dividendAmount = 1000e6;
        vm.prank(user1);
        usdc.approve(address(immortalReserve), dividendAmount);
        vm.prank(user1);
        immortalReserve.distributeDividends(dividendAmount);
        
        // Claim dividends
        uint256 balanceBefore = usdc.balanceOf(user1);
        vm.prank(user1);
        uint256 claimed = immortalReserve.claimDividends();
        
        assertEq(claimed, dividendAmount);
        assertEq(usdc.balanceOf(user1), balanceBefore + claimed);
    }
    
    function testGetPendingDividends() public {
        // Setup shares
        vm.prank(user1);
        veilToken.approve(address(immortalReserve), 1000e18);
        vm.prank(user1);
        immortalReserve.burnVeilForImmortalShares(1000e18);
        
        // Distribute dividends
        uint256 dividendAmount = 1000e6;
        vm.prank(user1);
        usdc.approve(address(immortalReserve), dividendAmount);
        vm.prank(user1);
        immortalReserve.distributeDividends(dividendAmount);
        
        uint256 pending = immortalReserve.getPendingDividends(user1);
        assertEq(pending, dividendAmount);
    }
    
    function testProportionalDividends() public {
        // User1 gets 2/3 of shares, User2 gets 1/3
        vm.prank(user1);
        veilToken.approve(address(immortalReserve), 2000e18);
        vm.prank(user1);
        immortalReserve.burnVeilForImmortalShares(2000e18);
        
        vm.prank(user2);
        veilToken.approve(address(immortalReserve), 1000e18);
        vm.prank(user2);
        immortalReserve.burnVeilForImmortalShares(1000e18);
        
        // Distribute 3000 USDC
        uint256 dividendAmount = 3000e6;
        vm.prank(owner);
        usdc.approve(address(immortalReserve), dividendAmount);
        vm.prank(owner);
        immortalReserve.distributeDividends(dividendAmount);
        
        uint256 pending1 = immortalReserve.getPendingDividends(user1);
        uint256 pending2 = immortalReserve.getPendingDividends(user2);
        
        assertEq(pending1, 2000e6); // 2/3 of 3000
        assertEq(pending2, 1000e6); // 1/3 of 3000
    }
}