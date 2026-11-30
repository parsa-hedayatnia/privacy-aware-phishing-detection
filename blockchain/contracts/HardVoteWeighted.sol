// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

contract WeightedHardVotingPhishingDetection {
    // Owner of the contract
    address public owner;

    // Voter information
    struct Voter {
        bool isAuthorized;
        uint256 weight; // Stored as weight * 100 (e.g., 94.52% = 9452)
        string modelVersion;
        uint256 correctPredictions;
        uint256 totalPredictions;
    }

    // Voting round information - Modified for HARD voting
    struct VotingRound {
        string url;                             // Full URL submitted
        string domain;                          // Extracted domain from URL
        uint256 phishingVoteCount;              // Number of votes for phishing
        uint256 legitimateVoteCount;            // Number of votes for legitimate
        uint256 phishingVotersWeight;           // Total weight of voters who voted phishing
        uint256 legitimateVotersWeight;         // Total weight of voters who voted legitimate
        uint256 totalVoters;                    // Number of voters who participated
        bool isActive;                          // Whether round is currently active
        bool isResolved;                        // Whether round has been resolved
        bool isPhishing;                        // Final result: true=phishing, false=legitimate
        uint256 startTime;                      // Timestamp when voting started
        address initiator;                      // Address that started the round
        mapping(address => bool) hasVoted;      // Track who voted
        mapping(address => bool) voteChoice;    // Track each voter's choice
    }

    // Mappings
    mapping(address => Voter) public voters;
    mapping(uint256 => VotingRound) public votingRounds;
    mapping(string => uint256) public domainToActiveRound; // domain -> active roundId (0 if none)
    mapping(string => uint256[]) public domainRoundHistory;
    mapping(string => address) public voterNameToAddress; // For name-based voting
    mapping(address => string) public voterAddressToName; // Reverse mapping
    mapping(string => bool) public domainHasBeenVoted;

    // Arrays for iteration
    address[] public votersList;

    // State variables
    uint256 public currentRoundId;
    uint256 public constant VOTING_DURATION = 1 minutes;
    uint256 public constant MIN_VOTER_PARTICIPATION = 3; // Minimum number of voters
    uint256 public constant MIN_WEIGHT_THRESHOLD = 5000; // 50% minimum weight for winning side
    uint256 public constant WEIGHT_ADVANTAGE_THRESHOLD = 7000; // 70% weight advantage to override vote count
    uint256 public totalSystemWeight;

    // Constants for decimal handling
    uint256 public constant WEIGHT_PRECISION = 100; // Two decimal places
    uint256 public constant MAX_WEIGHT = 10000; // 100.00%

    // Events
    event VoterAdded(address indexed voter, uint256 weight);
    event VoterRemoved(address indexed voter);
    event VoterWeightUpdated(address indexed voter, uint256 oldWeight, uint256 newWeight);
    event VotingRoundStarted(uint256 indexed roundId, string url, address initiator);
    event VoteCast(uint256 indexed roundId, address indexed voter, bool isPhishing, uint256 weight);
    event VotingRoundResolved(
        uint256 indexed roundId, 
        bool isPhishing, 
        uint256 phishingVotes, 
        uint256 legitimateVotes,
        uint256 phishingWeight,
        uint256 legitimateWeight
    );
    event ModelVersionUpdated(address indexed voter, string version);
    event VoterNameRegistered(address indexed voter, string name);

    // Modifiers
    modifier onlyOwner() {
        require(msg.sender == owner, "Only owner can perform this action");
        _;
    }

    modifier onlyAuthorizedVoter() {
        require(voters[msg.sender].isAuthorized, "Not an authorized voter");
        _;
    }

    constructor() {
        owner = msg.sender;
    }

    // Add a new voter with weight (multiplied by 100)
    function addVoter(address _voter, uint256 _weight) external onlyOwner {
        require(!voters[_voter].isAuthorized, "Voter already exists");
        require(_weight > 0 && _weight <= MAX_WEIGHT, "Weight must be between 0.01 and 100.00");

        voters[_voter] = Voter({
            isAuthorized: true,
            weight: _weight,
            modelVersion: "v1.0",
            correctPredictions: 0,
            totalPredictions: 0
        });
        votersList.push(_voter);
        totalSystemWeight = totalSystemWeight + _weight;

        emit VoterAdded(_voter, _weight);
    }

    // Add voter with name
    function addVoterWithName(address _voter, uint256 _weight, string memory _name) external onlyOwner {
        require(!voters[_voter].isAuthorized, "Voter already exists");
        require(_weight > 0 && _weight <= MAX_WEIGHT, "Weight must be between 0.01 and 100.00");
        require(bytes(_name).length > 0, "Name cannot be empty");
        require(voterNameToAddress[_name] == address(0), "Name already taken");

        voters[_voter] = Voter({
            isAuthorized: true,
            weight: _weight,
            modelVersion: "v1.0",
            correctPredictions: 0,
            totalPredictions: 0
        });
        votersList.push(_voter);
        totalSystemWeight = totalSystemWeight + _weight;

        // Register name
        voterNameToAddress[_name] = _voter;
        voterAddressToName[_voter] = _name;

        emit VoterAdded(_voter, _weight);
        emit VoterNameRegistered(_voter, _name);
    }

    // Register or update voter name
    function registerVoterName(string memory _name) external onlyAuthorizedVoter {
        require(bytes(_name).length > 0, "Name cannot be empty");
        require(
            voterNameToAddress[_name] == address(0) || voterNameToAddress[_name] == msg.sender,
            "Name already taken by another voter"
        );

        // Remove old name mapping if exists
        string memory oldName = voterAddressToName[msg.sender];
        if (bytes(oldName).length > 0) {
            voterNameToAddress[oldName] = address(0);
        }

        // Set new name mapping
        voterNameToAddress[_name] = msg.sender;
        voterAddressToName[msg.sender] = _name;

        emit VoterNameRegistered(msg.sender, _name);
    }

    // Update voter weight
    function updateVoterWeight(address _voter, uint256 _newWeight) external onlyOwner {
        require(voters[_voter].isAuthorized, "Voter does not exist");
        require(_newWeight > 0 && _newWeight <= MAX_WEIGHT, "Weight must be between 0.01 and 100.00");

        uint256 oldWeight = voters[_voter].weight;
        totalSystemWeight = totalSystemWeight - oldWeight + _newWeight;
        voters[_voter].weight = _newWeight;

        emit VoterWeightUpdated(_voter, oldWeight, _newWeight);
    }

    // Update model version for a node
    function updateModelVersion(string memory _version) external onlyAuthorizedVoter {
        voters[msg.sender].modelVersion = _version;
        emit ModelVersionUpdated(msg.sender, _version);
    }

    // Remove a voter
    function removeVoter(address _voter) external onlyOwner {
        require(voters[_voter].isAuthorized, "Voter does not exist");
        require(_voter != owner, "Cannot remove owner");

        totalSystemWeight = totalSystemWeight - voters[_voter].weight;
        voters[_voter].isAuthorized = false;
        voters[_voter].weight = 0;

        // Remove from voters list
        for (uint256 i = 0; i < votersList.length; i++) {
            if (votersList[i] == _voter) {
                votersList[i] = votersList[votersList.length - 1];
                votersList.pop();
                break;
            }
        }

        // Remove name mappings if exists
        string memory voterName = voterAddressToName[_voter];
        if (bytes(voterName).length > 0) {
            voterNameToAddress[voterName] = address(0);
            voterAddressToName[_voter] = "";
        }

        emit VoterRemoved(_voter);
    }

    // Extract domain from URL - handles ports
    function extractDomain(string memory _url) internal pure returns (string memory) {
        bytes memory urlBytes = bytes(_url);
        uint256 start = 0;
        uint256 end = urlBytes.length;

        // Find "://"
        if (urlBytes.length >= 3) {
            for (uint256 i = 0; i + 2 < urlBytes.length; i++) {
                if (urlBytes[i] == ":" && urlBytes[i + 1] == "/" && urlBytes[i + 2] == "/") {
                    start = i + 3;
                    break;
                }
            }
        }

        // Find end of domain (stop at /, ?, or :)
        for (uint256 i = start; i < urlBytes.length; i++) {
            if (urlBytes[i] == "/" || urlBytes[i] == "?" || urlBytes[i] == ":") {
                end = i;
                break;
            }
        }

        bytes memory domain = new bytes(end - start);
        for (uint256 j = 0; j < end - start; j++) {
            domain[j] = urlBytes[start + j];
        }

        return string(domain);
    }

    // Start a new voting round for a URL
    function startVotingRound(string memory _url) external onlyAuthorizedVoter returns (uint256) {
        require(bytes(_url).length > 0, "URL cannot be empty");

        string memory domain = extractDomain(_url);
        require(!domainHasBeenVoted[domain], "Domain has already been voted on");

        currentRoundId = currentRoundId + 1;

        VotingRound storage newRound = votingRounds[currentRoundId];
        newRound.url = _url;
        newRound.domain = domain;
        newRound.isActive = true;
        newRound.startTime = block.timestamp;
        newRound.initiator = msg.sender;

        domainToActiveRound[domain] = currentRoundId;
        domainRoundHistory[domain].push(currentRoundId);
        domainHasBeenVoted[domain] = true;

        emit VotingRoundStarted(currentRoundId, _url, msg.sender);
        return currentRoundId;
    }

    // Vote on a URL - HARD voting logic
    function vote(string memory _url, bool _isPhishing) external onlyAuthorizedVoter {
        string memory domain = extractDomain(_url);
        uint256 roundId = domainToActiveRound[domain];
        require(roundId > 0, "No active voting round for this domain");

        VotingRound storage round = votingRounds[roundId];
        require(round.isActive, "Voting round is not active");
        require(!round.hasVoted[msg.sender], "Already voted in this round");
        require(block.timestamp <= round.startTime + VOTING_DURATION, "Voting period has ended");

        uint256 voterWeight = voters[msg.sender].weight;

        round.hasVoted[msg.sender] = true;
        round.voteChoice[msg.sender] = _isPhishing;
        round.totalVoters = round.totalVoters + 1;

        // HARD voting: increment vote count and accumulate weight
        if (_isPhishing) {
            round.phishingVoteCount = round.phishingVoteCount + 1;
            round.phishingVotersWeight = round.phishingVotersWeight + voterWeight;
        } else {
            round.legitimateVoteCount = round.legitimateVoteCount + 1;
            round.legitimateVotersWeight = round.legitimateVotersWeight + voterWeight;
        }

        emit VoteCast(roundId, msg.sender, _isPhishing, voterWeight);

        _checkAndResolveRound(roundId);
    }

    // Check and resolve round - HARD voting logic
    function _checkAndResolveRound(uint256 _roundId) internal {
        VotingRound storage round = votingRounds[_roundId];
        if (!round.isActive || round.isResolved) {
            return;
        }

        // Case 1: All voters have voted
        if (round.totalVoters == votersList.length) {
            _resolveWithHardVoting(_roundId);
            return;
        }

        // Case 2: Check if we have enough participation
        if (round.totalVoters >= MIN_VOTER_PARTICIPATION) {
            // Check if one side has overwhelming weight advantage
            uint256 totalVotedWeight = round.phishingVotersWeight + round.legitimateVotersWeight;
            
            if (totalVotedWeight > 0) {
                uint256 phishingWeightPercent = (round.phishingVotersWeight * 10000) / totalVotedWeight;
                uint256 legitimateWeightPercent = (round.legitimateVotersWeight * 10000) / totalVotedWeight;
                
                // If one side has 70%+ of the weight, they can win even with fewer votes
                if (phishingWeightPercent >= WEIGHT_ADVANTAGE_THRESHOLD || 
                    legitimateWeightPercent >= WEIGHT_ADVANTAGE_THRESHOLD) {
                    _resolveWithHardVoting(_roundId);
                }
            }
        }
    }

    // Resolve using HARD voting logic
    function _resolveWithHardVoting(uint256 _roundId) internal {
        VotingRound storage round = votingRounds[_roundId];
        
        bool result;
        
        // Primary criterion: Vote count
        if (round.phishingVoteCount > round.legitimateVoteCount) {
            // Phishing has more votes, but check if they meet weight threshold
            uint256 phishingWeightPercent = (round.phishingVotersWeight * 10000) / totalSystemWeight;
            if (phishingWeightPercent >= MIN_WEIGHT_THRESHOLD) {
                result = true; // Phishing wins
            } else {
                // Not enough weight, check if legitimate has enough
                uint256 legitimateWeightPercent = (round.legitimateVotersWeight * 10000) / totalSystemWeight;
                result = legitimateWeightPercent < MIN_WEIGHT_THRESHOLD; // Phishing wins by default
            }
        } else if (round.legitimateVoteCount > round.phishingVoteCount) {
            // Legitimate has more votes, but check if they meet weight threshold
            uint256 legitimateWeightPercent = (round.legitimateVotersWeight * 10000) / totalSystemWeight;
            if (legitimateWeightPercent >= MIN_WEIGHT_THRESHOLD) {
                result = false; // Legitimate wins
            } else {
                // Not enough weight, check if phishing has enough
                uint256 phishingWeightPercent = (round.phishingVotersWeight * 10000) / totalSystemWeight;
                result = phishingWeightPercent >= MIN_WEIGHT_THRESHOLD; // Phishing wins if has weight
            }
        } else {
            // Equal votes - use weight as tiebreaker
            result = round.phishingVotersWeight > round.legitimateVotersWeight;
        }
        
        // Check for weight override
        uint256 totalVotedWeight = round.phishingVotersWeight + round.legitimateVotersWeight;
        if (totalVotedWeight > 0) {
            uint256 phishingWeightPercent = (round.phishingVotersWeight * 10000) / totalVotedWeight;
            uint256 legitimateWeightPercent = (round.legitimateVotersWeight * 10000) / totalVotedWeight;
            
            // Override vote count if one side has overwhelming weight advantage
            if (phishingWeightPercent >= WEIGHT_ADVANTAGE_THRESHOLD) {
                result = true;
            } else if (legitimateWeightPercent >= WEIGHT_ADVANTAGE_THRESHOLD) {
                result = false;
            }
        }
        
        _resolveRound(_roundId, result);
    }

    // Internal: resolve a round
    function _resolveRound(uint256 _roundId, bool _isPhishing) internal {
        VotingRound storage round = votingRounds[_roundId];

        round.isActive = false;
        round.isResolved = true;
        round.isPhishing = _isPhishing;

        // Clear the active round mapping for the domain
        domainToActiveRound[round.domain] = 0;

        // Update voter statistics
        for (uint256 i = 0; i < votersList.length; i++) {
            address voter = votersList[i];
            if (round.hasVoted[voter]) {
                voters[voter].totalPredictions = voters[voter].totalPredictions + 1;
                if (round.voteChoice[voter] == _isPhishing) {
                    voters[voter].correctPredictions = voters[voter].correctPredictions + 1;
                }
            }
        }

        emit VotingRoundResolved(
            _roundId, 
            _isPhishing, 
            round.phishingVoteCount, 
            round.legitimateVoteCount,
            round.phishingVotersWeight,
            round.legitimateVotersWeight
        );
    }

    // Manually resolve expired round
    function resolveExpiredRound(string memory _url) external {
        string memory domain = extractDomain(_url);
        uint256 roundId = domainToActiveRound[domain];
        require(roundId > 0, "No active voting round for this domain");

        VotingRound storage round = votingRounds[roundId];
        require(round.isActive && !round.isResolved, "Round already resolved or not active");
        require(block.timestamp > round.startTime + VOTING_DURATION, "Voting period not ended");
        require(round.totalVoters >= MIN_VOTER_PARTICIPATION, "Not enough voters participated");

        _resolveWithHardVoting(roundId);
    }

    // Get voting status - Updated for HARD voting
    function getVotingStatus(string memory _url)
        external
        view
        returns (
            uint256 roundId,
            bool isActive,
            uint256 phishingVotes,
            uint256 legitimateVotes,
            uint256 phishingWeight,
            uint256 legitimateWeight,
            uint256 totalVoters_,
            uint256 timeRemaining,
            bool isResolved,
            bool isPhishing_
        )
    {
        string memory domain = extractDomain(_url);

        // Check active round by domain
        roundId = domainToActiveRound[domain];
        if (roundId > 0) {
            VotingRound storage round = votingRounds[roundId];
            return (
                roundId,
                round.isActive,
                round.phishingVoteCount,
                round.legitimateVoteCount,
                round.phishingVotersWeight,
                round.legitimateVotersWeight,
                round.totalVoters,
                round.isActive && block.timestamp < round.startTime + VOTING_DURATION
                    ? (round.startTime + VOTING_DURATION) - block.timestamp
                    : 0,
                round.isResolved,
                round.isPhishing
            );
        }

        // No active round – check the most recent resolved round
        uint256[] memory history = domainRoundHistory[domain];
        if (history.length > 0) {
            for (uint256 i = history.length; i > 0; i--) {
                VotingRound storage pastRound = votingRounds[history[i - 1]];
                if (pastRound.isResolved) {
                    return (
                        history[i - 1],
                        false,
                        pastRound.phishingVoteCount,
                        pastRound.legitimateVoteCount,
                        pastRound.phishingVotersWeight,
                        pastRound.legitimateVotersWeight,
                        pastRound.totalVoters,
                        0,
                        true,
                        pastRound.isPhishing
                    );
                }
            }
        }

        // No record at all
        return (0, false, 0, 0, 0, 0, 0, 0, false, false);
    }

    // Check if a URL/domain is phishing
    function isDomainPhishing(string memory _url) external view returns (bool isPhishing, uint256 roundId) {
        string memory domain = extractDomain(_url);
        uint256[] memory rounds = domainRoundHistory[domain];

        for (uint256 i = rounds.length; i > 0; i--) {
            VotingRound storage round = votingRounds[rounds[i - 1]];
            if (round.isResolved) {
                return (round.isPhishing, rounds[i - 1]);
            }
        }

        return (false, 0);
    }

    // Get voter info and accuracy
    function getVoterInfo(address _voter)
        external
        view
        returns (
            bool isAuthorized,
            uint256 weightWhole,
            uint256 weightDecimal,
            string memory modelVersion,
            uint256 accuracyWhole,
            uint256 accuracyDecimal
        )
    {
        Voter storage v = voters[_voter];
        isAuthorized = v.isAuthorized;
        weightWhole = v.weight / WEIGHT_PRECISION;
        weightDecimal = v.weight % WEIGHT_PRECISION;
        modelVersion = v.modelVersion;

        if (v.totalPredictions == 0) {
            accuracyWhole = 0;
            accuracyDecimal = 0;
        } else {
            uint256 accTimes100 = (v.correctPredictions * 10000) / v.totalPredictions;
            accuracyWhole = accTimes100 / WEIGHT_PRECISION;
            accuracyDecimal = accTimes100 % WEIGHT_PRECISION;
        }
    }

    // Get all voters and their weights
    function getAllVoters() external view returns (address[] memory addrs, uint256[] memory weights) {
        addrs = new address[](votersList.length);
        weights = new uint256[](votersList.length);
        for (uint256 i = 0; i < votersList.length; i++) {
            address a = votersList[i];
            addrs[i] = a;
            weights[i] = voters[a].weight;
        }
    }

    // Get remaining time for a voting round
    function getRemainingTime(string memory _url) external view returns (uint256) {
        string memory domain = extractDomain(_url);
        uint256 roundId = domainToActiveRound[domain];

        if (roundId == 0) {
            return 0;
        }

        VotingRound storage round = votingRounds[roundId];

        if (!round.isActive || round.isResolved) {
            return 0;
        }

        if (block.timestamp >= round.startTime + VOTING_DURATION) {
            return 0;
        }

        return (round.startTime + VOTING_DURATION) - block.timestamp;
    }
}
