// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "../interfaces/IVeilToken.sol";

/// @title VeilToken - The governance and utility token of Veil Hub
/// @notice ERC20 token with minting/burning capabilities for protocol operations
contract VeilToken is ERC20, Ownable, IVeilToken {
    uint256 public constant MAX_SUPPLY = 100_000_000e18; // 100M max supply
    
    mapping(address => bool) public minters;
    
    event MinterAdded(address indexed minter);
    event MinterRemoved(address indexed minter);
    
    modifier onlyMinter() {
        require(minters[msg.sender], "VeilToken: not a minter");
        _;
    }
    
    constructor() ERC20("Veil", "VEIL") Ownable(msg.sender) {}
    
    /// @notice Add a minter address
    /// @param minter Address to add as minter
    function addMinter(address minter) external onlyOwner {
        minters[minter] = true;
        emit MinterAdded(minter);
    }
    
    /// @notice Remove a minter address
    /// @param minter Address to remove as minter
    function removeMinter(address minter) external onlyOwner {
        minters[minter] = false;
        emit MinterRemoved(minter);
    }
    
    /// @notice Mint tokens to an address
    /// @param to Address to mint to
    /// @param amount Amount to mint
    function mint(address to, uint256 amount) external onlyMinter {
        require(totalSupply() + amount <= MAX_SUPPLY, "VeilToken: exceeds max supply");
        _mint(to, amount);
    }
    
    /// @notice Burn tokens from caller
    /// @param amount Amount to burn
    function burn(uint256 amount) external {
        _burn(msg.sender, amount);
    }
    
    /// @notice Burn tokens from an address (requires allowance)
    /// @param account Address to burn from
    /// @param amount Amount to burn
    function burnFrom(address account, uint256 amount) external {
        _spendAllowance(account, msg.sender, amount);
        _burn(account, amount);
    }
}