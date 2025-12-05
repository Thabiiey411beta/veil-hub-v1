// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "forge-std/Test.sol";
import "../src/core/VeilToken.sol";

contract VeilTokenTest is Test {
    VeilToken public veilToken;
    address public owner = address(0x1);
    address public minter = address(0x2);
    address public user = address(0x3);
    
    function setUp() public {
        vm.prank(owner);
        veilToken = new VeilToken();
    }
    
    function testInitialState() public {
        assertEq(veilToken.name(), "Veil");
        assertEq(veilToken.symbol(), "VEIL");
        assertEq(veilToken.totalSupply(), 0);
        assertEq(veilToken.MAX_SUPPLY(), 100_000_000e18);
        assertEq(veilToken.owner(), owner);
    }
    
    function testAddMinter() public {
        vm.prank(owner);
        veilToken.addMinter(minter);
        assertTrue(veilToken.minters(minter));
    }
    
    function testRemoveMinter() public {
        vm.prank(owner);
        veilToken.addMinter(minter);
        
        vm.prank(owner);
        veilToken.removeMinter(minter);
        assertFalse(veilToken.minters(minter));
    }
    
    function testMint() public {
        vm.prank(owner);
        veilToken.addMinter(minter);
        
        vm.prank(minter);
        veilToken.mint(user, 1000e18);
        
        assertEq(veilToken.balanceOf(user), 1000e18);
        assertEq(veilToken.totalSupply(), 1000e18);
    }
    
    function testMintExceedsMaxSupply() public {
        vm.prank(owner);
        veilToken.addMinter(minter);
        
        vm.prank(minter);
        vm.expectRevert("VeilToken: exceeds max supply");
        veilToken.mint(user, 100_000_001e18);
    }
    
    function testMintNotMinter() public {
        vm.prank(user);
        vm.expectRevert("VeilToken: not a minter");
        veilToken.mint(user, 1000e18);
    }
    
    function testBurn() public {
        vm.prank(owner);
        veilToken.addMinter(minter);
        
        vm.prank(minter);
        veilToken.mint(user, 1000e18);
        
        vm.prank(user);
        veilToken.burn(500e18);
        
        assertEq(veilToken.balanceOf(user), 500e18);
        assertEq(veilToken.totalSupply(), 500e18);
    }
    
    function testBurnFrom() public {
        vm.prank(owner);
        veilToken.addMinter(minter);
        
        vm.prank(minter);
        veilToken.mint(user, 1000e18);
        
        vm.prank(user);
        veilToken.approve(minter, 500e18);
        
        vm.prank(minter);
        veilToken.burnFrom(user, 500e18);
        
        assertEq(veilToken.balanceOf(user), 500e18);
        assertEq(veilToken.totalSupply(), 500e18);
    }
}