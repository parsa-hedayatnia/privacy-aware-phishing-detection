// SPDX-License-Identifier: MIT
pragma solidity ^0.6.12;
pragma experimental ABIEncoderV2;

contract PhishingDetection {
    
    // Owner and voter management
    address public owner;
    mapping(address => bool) public authorizedVoters;
    address[] public votersList;
    
    // Voting round management
    uint256 public currentRoundId;
    
    struct VotingRound {
        uint256 roundId;
        string domain;
        bytes32 domainHash;
        uint256 phishingVotes;    // Votes for phishing (1)
        uint256 legitimateVotes;   // Votes for legitimate (0)
        uint256 totalVotes;
        bool isResolved;
        bool isPhishing;
        uint256 startTime;
        address initiator;
        mapping(address => bool) hasVoted;
        mapping(address => bool) voteChoice; // true = phishing(1), false = legitimate(0)
    }
    
    // Mapping from round ID to voting round
    mapping(uint256 => VotingRound) public votingRounds;
    
    // Mapping from domain hash to latest round ID
    mapping(bytes32 => uint256) public domainToLatestRound;
    
    // Voting parameters
    uint256 public constant VOTING_DURATION = 5 minutes;
    uint256 public constant MIN_VOTES = 4;
    uint256 public constant MAX_VOTES = 6;
    uint256 public constant MAJORITY_THRESHOLD = 3; // Need 3 votes to win
    
    // Events
    event VoterAdded(address voter);
    event VoterRemoved(address voter);
    event VotingRoundStarted(uint256 indexed roundId, bytes32 indexed domainHash, string domain, address initiator);
    event VoteCast(uint256 indexed roundId, address voter, bool isPhishing);
    event VotingRoundResolved(uint256 indexed roundId, bytes32 indexed domainHash, bool isPhishing, uint256 phishingVotes, uint256 legitimateVotes);
    
    // Modifiers
    modifier onlyOwner() {
        require(msg.sender == owner, "Only owner can call this");
        _;
    }
    
    modifier onlyAuthorizedVoter() {
        require(authorizedVoters[msg.sender], "Not authorized to vote");
        _;
    }
    
    modifier onlyOwnerOrVoter() {
        require(msg.sender == owner || authorizedVoters[msg.sender], "Not authorized");
        _;
    }
    
    constructor() public {
        owner = msg.sender;
        authorizedVoters[owner] = true;
        votersList.push(owner);
        currentRoundId = 0;
    }
    
    // Extract domain from URL (simple implementation)
    function extractDomain(string memory _url) internal pure returns (string memory) {
        bytes memory urlBytes = bytes(_url);
        uint start = 0;
        uint end = urlBytes.length;
        
        // Find "://" and start after it
        for (uint i = 0; i < urlBytes.length - 2; i++) {
            if (urlBytes[i] == ':' && urlBytes[i+1] == '/' && urlBytes[i+2] == '/') {
                start = i + 3;
                break;
            }
        }
        
        // Find end of domain (first '/' after protocol)
        for (uint i = start; i < urlBytes.length; i++) {
            if (urlBytes[i] == '/' || urlBytes[i] == '?' || urlBytes[i] == '#') {
                end = i;
                break;
            }
        }
        
        // Extract domain
        bytes memory domain = new bytes(end - start);
        for (uint i = 0; i < end - start; i++) {
            domain[i] = urlBytes[start + i];
        }
        
        return string(domain);
    }
    
    // Add authorized voter
    function addVoter(address _voter) public onlyOwner {
        require(!authorizedVoters[_voter], "Already authorized");
        authorizedVoters[_voter] = true;
        votersList.push(_voter);
        emit VoterAdded(_voter);
    }
    
    // Remove voter
    function removeVoter(address _voter) public onlyOwner {
        require(authorizedVoters[_voter], "Not a voter");
        require(_voter != owner, "Cannot remove owner");
        
        authorizedVoters[_voter] = false;
        
        for (uint i = 0; i < votersList.length; i++) {
            if (votersList[i] == _voter) {
                votersList[i] = votersList[votersList.length - 1];
                votersList.pop();
                break;
            }
        }
        
        emit VoterRemoved(_voter);
    }
    
    // Start a new voting round for a URL
    function startVotingRound(string memory _url) public onlyOwnerOrVoter returns (uint256) {
        require(bytes(_url).length > 0, "URL cannot be empty");
        
        // Extract domain and hash it
        string memory domain = extractDomain(_url);
        bytes32 domainHash = keccak256(abi.encodePacked(domain));
        
        // Check if there's an active voting round for this domain
        uint256 latestRound = domainToLatestRound[domainHash];
        if (latestRound > 0) {
            VotingRound storage existingRound = votingRounds[latestRound];
            require(
                existingRound.isResolved || 
                block.timestamp > existingRound.startTime + VOTING_DURATION,
                "Active voting round exists for this domain"
            );
        }
        
        // Increment round ID
        currentRoundId++;
        
        // Initialize new voting round
        VotingRound storage newRound = votingRounds[currentRoundId];
        newRound.roundId = currentRoundId;
        newRound.domain = domain;
        newRound.domainHash = domainHash;
        newRound.phishingVotes = 0;
        newRound.legitimateVotes = 0;
        newRound.totalVotes = 0;
        newRound.isResolved = false;
        newRound.isPhishing = false;
        newRound.startTime = block.timestamp;
        newRound.initiator = msg.sender;
        
        // Update domain to latest round mapping
        domainToLatestRound[domainHash] = currentRoundId;
        
        emit VotingRoundStarted(currentRoundId, domainHash, domain, msg.sender);
        
        return currentRoundId;
    }
    
    // Vote in a specific round
    function vote(uint256 _roundId, bool _isPhishing) public onlyAuthorizedVoter {
        VotingRound storage round = votingRounds[_roundId];
        
        require(round.roundId > 0, "Invalid round ID");
        require(!round.isResolved, "Voting round already resolved");
        require(block.timestamp <= round.startTime + VOTING_DURATION, "Voting period expired");
        require(!round.hasVoted[msg.sender], "Already voted in this round");
        require(round.totalVotes < MAX_VOTES, "Maximum votes reached");
        
        // Record the vote
        round.hasVoted[msg.sender] = true;
        round.voteChoice[msg.sender] = _isPhishing;
        round.totalVotes++;
        
        if (_isPhishing) {
            round.phishingVotes++;
        } else {
            round.legitimateVotes++;
        }
        
        emit VoteCast(_roundId, msg.sender, _isPhishing);
        
        // Check if we can resolve
        _tryResolveVoting(_roundId);
    }
    
    // Internal resolution logic
    function _tryResolveVoting(uint256 _roundId) internal {
        VotingRound storage round = votingRounds[_roundId];
        
        // Check if we have a majority
        if (round.phishingVotes >= MAJORITY_THRESHOLD) {
            round.isResolved = true;
            round.isPhishing = true;
            emit VotingRoundResolved(_roundId, round.domainHash, true, round.phishingVotes, round.legitimateVotes);
        } else if (round.legitimateVotes >= MAJORITY_THRESHOLD) {
            round.isResolved = true;
            round.isPhishing = false;
            emit VotingRoundResolved(_roundId, round.domainHash, false, round.phishingVotes, round.legitimateVotes);
        } else if (round.totalVotes >= MAX_VOTES) {
            // Max votes reached without majority - resolve based on which has more
            round.isResolved = true;
            round.isPhishing = round.phishingVotes > round.legitimateVotes;
            emit VotingRoundResolved(_roundId, round.domainHash, round.isPhishing, round.phishingVotes, round.legitimateVotes);
        }
    }
    
    // Manually resolve expired voting round
    function resolveExpiredRound(uint256 _roundId) public {
        VotingRound storage round = votingRounds[_roundId];
        
        require(round.roundId > 0, "Invalid round ID");
        require(!round.isResolved, "Already resolved");
        require(block.timestamp > round.startTime + VOTING_DURATION, "Voting period not expired");
        require(round.totalVotes >= MIN_VOTES, "Not enough votes to resolve");
        
        // Resolve based on which has more votes
        round.isResolved = true;
        round.isPhishing = round.phishingVotes > round.legitimateVotes;
        
        emit VotingRoundResolved(_roundId, round.domainHash, round.isPhishing, round.phishingVotes, round.legitimateVotes);
    }
    
    // Get voting round status
    function getVotingRoundStatus(uint256 _roundId) public view returns (
        string memory domain,
        bool isActive,
        uint256 timeRemaining,
        uint256 phishingVotes,
        uint256 legitimateVotes,
        uint256 totalVotes,
        bool isResolved,
        bool isPhishing
    ) {
        VotingRound storage round = votingRounds[_roundId];
        
        require(round.roundId > 0, "Invalid round ID");
        
        uint256 endTime = round.startTime + VOTING_DURATION;
        bool active = !round.isResolved && block.timestamp <= endTime;
        uint256 remaining = active ? endTime - block.timestamp : 0;
        
        return (
            round.domain,
            active,
            remaining,
            round.phishingVotes,
            round.legitimateVotes,
            round.totalVotes,
            round.isResolved,
            round.isPhishing
        );
    }
    
    // Check if domain is phishing based on latest resolved round
    function isDomainPhishing(string memory _url) public view returns (bool isPhishing, uint256 roundId) {
        string memory domain = extractDomain(_url);
        bytes32 domainHash = keccak256(abi.encodePacked(domain));
        
        uint256 latestRound = domainToLatestRound[domainHash];
        if (latestRound == 0) {
            return (false, 0);
        }
        
        VotingRound storage round = votingRounds[latestRound];
        if (!round.isResolved) {
            return (false, 0);
        }
        
        return (round.isPhishing, latestRound);
    }
    
    // Get voter count
    function getVoterCount() public view returns (uint256) {
        return votersList.length;
    }
    
    // Check if address has voted in a round
    function hasVoted(uint256 _roundId, address _voter) public view returns (bool) {
        return votingRounds[_roundId].hasVoted[_voter];
    }
}
