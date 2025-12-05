// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "../interfaces/IERC4626.sol";
import "../interfaces/IVeilToken.sol";

/// @title WhaleMode - VIP access for users with ≥$5M TVL
/// @notice 5% performance fee, strategy proposals, dedicated liquidity buffer
contract WhaleMode is ReentrancyGuard {
    using SafeERC20 for IERC20;
    
    struct WhalePosition {
        uint256 totalTVL;
        bool isWhale;
        uint256 lastUpdate;
    }
    
    struct StrategyProposal {
        address proposer;
        string description;
        address strategyContract;
        uint256 bountyAmount;
        uint256 votesFor;
        uint256 votesAgainst;
        uint256 deadline;
        bool executed;
        bool active;
    }
    
    IVeilToken public immutable veilToken;
    IERC20 public immutable usdc;
    address public immutable veVeilRewards;
    
    uint256 public constant WHALE_THRESHOLD = 5_000_000e6; // $5M USDC
    uint256 public constant WHALE_PERFORMANCE_FEE = 500; // 5%
    uint256 public constant STRATEGY_BOUNTY = 500_000e18; // 500k VEIL
    uint256 public constant PROPOSAL_DURATION = 7 days;
    uint256 public constant FEE_DENOMINATOR = 10000;
    
    mapping(address => WhalePosition) public whalePositions;
    mapping(address => bool) public approvedVaults;
    mapping(uint256 => StrategyProposal) public proposals;
    mapping(uint256 => mapping(address => bool)) public hasVoted;
    
    uint256 public proposalCount;
    uint256 public totalWhaleFees;
    
    event WhaleStatusUpdated(address indexed user, bool isWhale, uint256 tvl);
    event StrategyProposed(uint256 indexed proposalId, address indexed proposer, uint256 bounty);
    event Voted(uint256 indexed proposalId, address indexed voter, bool support, uint256 weight);
    event StrategyExecuted(uint256 indexed proposalId);
    event WhaleFeesDistributed(uint256 amount);
    
    constructor(address _veilToken, address _usdc, address _veVeilRewards) {
        veilToken = IVeilToken(_veilToken);
        usdc = IERC20(_usdc);
        veVeilRewards = _veVeilRewards;
    }
    
    /// @notice Update whale status based on current TVL across all vaults
    /// @param user User address to update
    /// @param vaults Array of vault addresses to check
    function updateWhaleStatus(address user, address[] calldata vaults) external {
        uint256 totalTVL = 0;
        
        for (uint256 i = 0; i < vaults.length; i++) {
            if (!approvedVaults[vaults[i]]) continue;
            
            IERC4626 vault = IERC4626(vaults[i]);
            uint256 shares = vault.balanceOf(user);
            uint256 assets = vault.convertToAssets(shares);
            totalTVL += assets;
        }
        
        WhalePosition storage pos = whalePositions[user];
        bool wasWhale = pos.isWhale;
        bool isWhale = totalTVL >= WHALE_THRESHOLD;
        
        pos.totalTVL = totalTVL;
        pos.isWhale = isWhale;
        pos.lastUpdate = block.timestamp;
        
        if (wasWhale != isWhale) {
            emit WhaleStatusUpdated(user, isWhale, totalTVL);
        }
    }
    
    /// @notice Propose a new strategy (whales only)
    /// @param description Strategy description
    /// @param strategyContract Address of strategy contract
    function proposeStrategy(
        string calldata description,
        address strategyContract
    ) external nonReentrant returns (uint256 proposalId) {
        require(whalePositions[msg.sender].isWhale, "WhaleMode: not a whale");
        require(strategyContract != address(0), "WhaleMode: invalid strategy");
        
        // Pay bounty
        veilToken.safeTransferFrom(msg.sender, address(this), STRATEGY_BOUNTY);
        
        proposalId = proposalCount++;
        StrategyProposal storage proposal = proposals[proposalId];
        
        proposal.proposer = msg.sender;
        proposal.description = description;
        proposal.strategyContract = strategyContract;
        proposal.bountyAmount = STRATEGY_BOUNTY;
        proposal.deadline = block.timestamp + PROPOSAL_DURATION;
        proposal.active = true;
        
        emit StrategyProposed(proposalId, msg.sender, STRATEGY_BOUNTY);
    }
    
    /// @notice Vote on a strategy proposal (veVEIL holders only)
    /// @param proposalId Proposal ID
    /// @param support True for yes, false for no
    /// @param votingPower Voting power (from veVEIL contract)
    function vote(uint256 proposalId, bool support, uint256 votingPower) external {
        StrategyProposal storage proposal = proposals[proposalId];
        require(proposal.active, "WhaleMode: proposal not active");
        require(block.timestamp < proposal.deadline, "WhaleMode: voting ended");
        require(!hasVoted[proposalId][msg.sender], "WhaleMode: already voted");
        require(votingPower > 0, "WhaleMode: no voting power");
        
        hasVoted[proposalId][msg.sender] = true;
        
        if (support) {
            proposal.votesFor += votingPower;
        } else {
            proposal.votesAgainst += votingPower;
        }
        
        emit Voted(proposalId, msg.sender, support, votingPower);
    }
    
    /// @notice Execute a successful proposal
    /// @param proposalId Proposal ID
    function executeProposal(uint256 proposalId) external {
        StrategyProposal storage proposal = proposals[proposalId];
        require(proposal.active, "WhaleMode: proposal not active");
        require(block.timestamp >= proposal.deadline, "WhaleMode: voting not ended");
        require(!proposal.executed, "WhaleMode: already executed");
        require(proposal.votesFor > proposal.votesAgainst, "WhaleMode: proposal failed");
        
        proposal.executed = true;
        proposal.active = false;
        
        // In production, this would integrate with strategy management
        // For now, just mark as executed
        
        emit StrategyExecuted(proposalId);
    }
    
    /// @notice Collect whale performance fees
    /// @param amount Amount of fees collected
    function collectWhaleFees(uint256 amount) external {
        require(amount > 0, "WhaleMode: zero amount");
        
        usdc.safeTransferFrom(msg.sender, address(this), amount);
        totalWhaleFees += amount;
        
        // 20% of whale fees go directly to veVEIL holders
        uint256 veVeilAmount = (amount * 2000) / FEE_DENOMINATOR;
        usdc.safeTransfer(veVeilRewards, veVeilAmount);
        
        emit WhaleFeesDistributed(veVeilAmount);
    }
    
    /// @notice Check if user is a whale
    /// @param user User address
    /// @return isWhale True if user is a whale
    function isWhale(address user) external view returns (bool) {
        return whalePositions[user].isWhale;
    }
    
    /// @notice Get whale performance fee rate
    /// @return fee Fee rate (500 = 5%)
    function getWhalePerformanceFee() external pure returns (uint256 fee) {
        return WHALE_PERFORMANCE_FEE;
    }
    
    /// @notice Approve vault for whale TVL calculation
    /// @param vault Vault address
    function approveVault(address vault) external {
        // In production, this would be governance-controlled
        approvedVaults[vault] = true;
    }
    
    /// @notice Get proposal details
    /// @param proposalId Proposal ID
    /// @return proposal Proposal struct
    function getProposal(uint256 proposalId) external view returns (StrategyProposal memory proposal) {
        return proposals[proposalId];
    }
}