// نسخه یکشنبه 23 شهریور
// SPDX-License-Identifier: MIT
pragma solidity ^0.6.12;
pragma experimental ABIEncoderV2;

contract WeightedPhishingDetection {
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

    // Voting round information
    struct VotingRound {
        string url;
        string domain;
        uint256 phishingWeightedVotes;
        uint256 legitimateWeightedVotes;
        uint256 totalVoters;
        bool isActive;
        bool isResolved;
        bool isPhishing;
        uint256 startTime;
        address initiator;
        mapping(address => bool) hasVoted;
        mapping(address => bool) voteChoice;
    }

    // Mappings
    mapping(address => Voter) public voters;
    mapping(uint256 => VotingRound) public votingRounds;
    mapping(string => uint256) public domainToActiveRound; // Changed from urlToActiveRound
    mapping(string => uint256[]) public domainRoundHistory;
    mapping(string => address) public voterNameToAddress; // For name-based voting
    mapping(address => string) public voterAddressToName; // Reverse mapping

    // Arrays for iteration
    address[] public votersList;

    // State variables
    uint256 public currentRoundId;
    uint256 public constant VOTING_DURATION = 20 minutes;
    uint256 public constant MIN_TOTAL_WEIGHT = 6000; // 60.00% minimum weight (60 * 100)
    uint256 public constant MAJORITY_PERCENTAGE = 55; // 55% for majority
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
    event VotingRoundResolved(uint256 indexed roundId, bool isPhishing, uint256 phishingWeight, uint256 legitimateWeight);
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

    constructor() public {
        owner = msg.sender;
        // Owner is NOT added to votersList
        // Owner does NOT get any weight
        // totalSystemWeight starts at 0
    }

    // Add a new voter with weight (multiplied by 100)
    // Example: For 94.52% accuracy, pass 9452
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
        require(voterNameToAddress[_name] == address(0) || voterNameToAddress[_name] == msg.sender, "Name already taken by another voter");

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
        for (uint i = 0; i < votersList.length; i++) {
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

    // Extract domain from URL - Updated to handle ports
    function extractDomain(string memory _url) internal pure returns (string memory) {
        bytes memory urlBytes = bytes(_url);
        uint256 start = 0;
        uint256 end = urlBytes.length;

        // Find "://" and start after it
        for (uint256 i = 0; i < urlBytes.length - 2; i++) {
            if (urlBytes[i] == ':' && urlBytes[i+1] == '/' && urlBytes[i+2] == '/') {
                start = i + 3;
                break;
            }
        }

        // Find the end of domain (stop at /, ?, or :)
        for (uint256 i = start; i < urlBytes.length; i++) {
            if (urlBytes[i] == '/' || urlBytes[i] == '?' || urlBytes[i] == ':') {
                end = i;
                break;
            }
        }

        // Extract domain
        bytes memory domain = new bytes(end - start);
        for (uint256 i = 0; i < end - start; i++) {
            domain[i] = urlBytes[start + i];
        }

        return string(domain);
    }

    // Start a new voting round for a URL - Updated for domain-based uniqueness
    function startVotingRound(string memory _url) external onlyAuthorizedVoter returns (uint256) {
        require(bytes(_url).length > 0, "URL cannot be empty");

        string memory domain = extractDomain(_url);
        require(domainToActiveRound[domain] == 0, "Active voting round already exists for this domain");

        currentRoundId = currentRoundId + 1;

        VotingRound storage newRound = votingRounds[currentRoundId];
        newRound.url = _url;  // Store the full URL for reference
        newRound.domain = domain;
        newRound.isActive = true;
        newRound.startTime = now;
        newRound.initiator = msg.sender;

        domainToActiveRound[domain] = currentRoundId;  // Map domain to round
        domainRoundHistory[domain].push(currentRoundId);

        emit VotingRoundStarted(currentRoundId, _url, msg.sender);
        return currentRoundId;
    }

    // Vote on a URL (weighted voting) - Updated for domain-based logic
    function vote(string memory _url, bool _isPhishing) external onlyAuthorizedVoter {
        string memory domain = extractDomain(_url);
        uint256 roundId = domainToActiveRound[domain];  // Use domain to find round
        require(roundId > 0, "No active voting round for this domain");

        VotingRound storage round = votingRounds[roundId];
        require(round.isActive, "Voting round is not active");
        require(!round.hasVoted[msg.sender], "Already voted in this round");
        require(now <= round.startTime + VOTING_DURATION, "Voting period has ended");

        uint256 voterWeight = voters[msg.sender].weight;

        round.hasVoted[msg.sender] = true;
        round.voteChoice[msg.sender] = _isPhishing;
        round.totalVoters = round.totalVoters + 1;

        if (_isPhishing) {
            round.phishingWeightedVotes = round.phishingWeightedVotes + voterWeight;
        } else {
            round.legitimateWeightedVotes = round.legitimateWeightedVotes + voterWeight;
        }

        emit VoteCast(roundId, msg.sender, _isPhishing, voterWeight);

        // Check if round can be resolved
        _checkAndResolveRound(roundId);
    }

    // Vote by voter name
    function voteByName(string memory _voterName, string memory _url, bool _isPhishing) external {
        address voterAddress = voterNameToAddress[_voterName];
        require(voterAddress != address(0), "Voter name not found");
        require(msg.sender == voterAddress, "Sender does not match voter name");
        require(voters[voterAddress].isAuthorized, "Not an authorized voter");

        string memory domain = extractDomain(_url);
        uint256 roundId = domainToActiveRound[domain];
        require(roundId > 0, "No active voting round for this domain");

        VotingRound storage round = votingRounds[roundId];
        require(round.isActive, "Voting round is not active");
        require(!round.hasVoted[voterAddress], "Already voted in this round");
        require(now <= round.startTime + VOTING_DURATION, "Voting period has ended");

        uint256 voterWeight = voters[voterAddress].weight;

        round.hasVoted[voterAddress] = true;
        round.voteChoice[voterAddress] = _isPhishing;
        round.totalVoters = round.totalVoters + 1;

        if (_isPhishing) {
            round.phishingWeightedVotes = round.phishingWeightedVotes + voterWeight;
        } else {
            round.legitimateWeightedVotes = round.legitimateWeightedVotes + voterWeight;
        }

        emit VoteCast(roundId, voterAddress, _isPhishing, voterWeight);

        // Check if round can be resolved
        _checkAndResolveRound(roundId);
    }

    // Vote by address (allows owner to vote on behalf of a voter)
    function voteByAddress(address _voterAddress, string memory _url, bool _isPhishing) external onlyOwner {
        require(voters[_voterAddress].isAuthorized, "Not an authorized voter");

        string memory domain = extractDomain(_url);
        uint256 roundId = domainToActiveRound[domain];
        require(roundId > 0, "No active voting round for this domain");

        VotingRound storage round = votingRounds[roundId];
        require(round.isActive, "Voting round is not active");
        require(!round.hasVoted[_voterAddress], "Already voted in this round");
        require(now <= round.startTime + VOTING_DURATION, "Voting period has ended");

        uint256 voterWeight = voters[_voterAddress].weight;

        round.hasVoted[_voterAddress] = true;
        round.voteChoice[_voterAddress] = _isPhishing;
        round.totalVoters = round.totalVoters + 1;

        if (_isPhishing) {
            round.phishingWeightedVotes = round.phishingWeightedVotes + voterWeight;
        } else {
            round.legitimateWeightedVotes = round.legitimateWeightedVotes + voterWeight;
        }

        emit VoteCast(roundId, _voterAddress, _isPhishing, voterWeight);

        // Check if round can be resolved
        _checkAndResolveRound(roundId);
    }

    // Internal function to check and resolve round - FIXED to prevent premature resolution
    function _checkAndResolveRound(uint256 _roundId) internal {
        VotingRound storage round = votingRounds[_roundId];

        if (!round.isActive || round.isResolved) {
            return;
        }

        uint256 totalWeightVoted = round.phishingWeightedVotes + round.legitimateWeightedVotes;

        // First check: Have all voters voted?
        if (round.totalVoters == votersList.length) {
            // All voters have voted, resolve based on which side has more weight
            _resolveRound(_roundId, round.phishingWeightedVotes > round.legitimateWeightedVotes);
            return;
        }

        // Second check: Do we have enough total weight AND a clear majority of SYSTEM weight?
        if (totalWeightVoted >= MIN_TOTAL_WEIGHT) {
            // Check if either side has reached majority of TOTAL SYSTEM WEIGHT
            uint256 phishingPercentageOfSystem = (round.phishingWeightedVotes * 100) / totalSystemWeight;
            uint256 legitimatePercentageOfSystem = (round.legitimateWeightedVotes * 100) / totalSystemWeight;

            if (phishingPercentageOfSystem >= MAJORITY_PERCENTAGE) {
                // Phishing votes have reached 55% of total system weight
                _resolveRound(_roundId, true);
            } else if (legitimatePercentageOfSystem >= MAJORITY_PERCENTAGE) {
                // Legitimate votes have reached 55% of total system weight
                _resolveRound(_roundId, false);
            }
            // Otherwise, continue voting until time expires
        }
    }


    // Internal function to resolve a round - Updated for domain mapping
    function _resolveRound(uint256 _roundId, bool _isPhishing) internal {
        VotingRound storage round = votingRounds[_roundId];

        round.isActive = false;
        round.isResolved = true;
        round.isPhishing = _isPhishing;

        // Clear the active round mapping for the domain
        domainToActiveRound[round.domain] = 0;

        // Update voter statistics
        for (uint i = 0; i < votersList.length; i++) {
            address voter = votersList[i];
            if (round.hasVoted[voter]) {
                voters[voter].totalPredictions = voters[voter].totalPredictions + 1;
                if (round.voteChoice[voter] == _isPhishing) {
                    voters[voter].correctPredictions = voters[voter].correctPredictions + 1;
                }
            }
        }

        emit VotingRoundResolved(_roundId, _isPhishing, round.phishingWeightedVotes, round.legitimateWeightedVotes);
    }

    // Manually resolve expired round - Updated for domain-based logic
    function resolveExpiredRound(string memory _url) external {
        string memory domain = extractDomain(_url);
        uint256 roundId = domainToActiveRound[domain];
        require(roundId > 0, "No active voting round for this domain");

        VotingRound storage round = votingRounds[roundId];
        require(round.isActive && !round.isResolved, "Round already resolved or not active");
        require(now > round.startTime + VOTING_DURATION, "Voting period not ended");

        uint256 totalWeight = round.phishingWeightedVotes + round.legitimateWeightedVotes;
        require(totalWeight >= MIN_TOTAL_WEIGHT, "Not enough weighted votes to resolve");

        bool isPhishing = round.phishingWeightedVotes > round.legitimateWeightedVotes;
        _resolveRound(roundId, isPhishing);
    }

    // Check if a URL/domain is phishing
    function isDomainPhishing(string memory _url) external view returns (bool isPhishing, uint256 roundId) {
        string memory domain = extractDomain(_url);
        uint256[] memory rounds = domainRoundHistory[domain];

        // Check rounds in reverse order (most recent first)
        for (uint i = rounds.length; i > 0; i--) {
            VotingRound storage round = votingRounds[rounds[i-1]];
            if (round.isResolved) {
                return (round.isPhishing, rounds[i-1]);
            }
        }

        return (false, 0);
    }

    // New function: Check if a specific domain has been marked as phishing
    function isPhishingDomain(string memory _url) external view returns (bool) {
        string memory domain = extractDomain(_url);
        uint256[] memory rounds = domainRoundHistory[domain];

        // Check the most recent resolved round
        for (uint i = rounds.length; i > 0; i--) {
            VotingRound storage round = votingRounds[rounds[i-1]];
            if (round.isResolved) {
                return round.isPhishing;
            }
        }

        return false;
    }

    // Get voting status with decimal weights - Updated for domain-based logic
    function getVotingStatus(string memory _url) external view returns (
        uint256 roundId,
        bool isActive,
        uint256 phishingWeight,
        uint256 legitimateWeight,
        uint256 totalVoters,
        uint256 timeRemaining,
        bool isResolved,
        bool isPhishing
    ) {
        string memory domain = extractDomain(_url);
        roundId = domainToActiveRound[domain];

        if (roundId == 0) {
            // Check if there's a resolved round for this domain
            uint256[] memory rounds = domainRoundHistory[domain];
            if (rounds.length > 0) {
                roundId = rounds[rounds.length - 1];
            } else {
                return (0, false, 0, 0, 0, 0, false, false);
            }
        }

        VotingRound storage round = votingRounds[roundId];
        isActive = round.isActive;
        phishingWeight = round.phishingWeightedVotes;
        legitimateWeight = round.legitimateWeightedVotes;
        totalVoters = round.totalVoters;
        isResolved = round.isResolved;
        isPhishing = round.isPhishing;

        if (isActive && now < round.startTime + VOTING_DURATION) {
            timeRemaining = (round.startTime + VOTING_DURATION) - now;
        } else {
            timeRemaining = 0;
        }
    }

    // Get voter info with decimal weight display
    function getVoterInfo(address _voter) external view returns (
        bool isAuthorized,
        uint256 weight,
        uint256 weightWhole,    // Whole number part (e.g., 94)
        uint256 weightDecimal,  // Decimal part (e.g., 52)
        string memory modelVersion,
        uint256 accuracy
    ) {
        Voter memory voter = voters[_voter];
        isAuthorized = voter.isAuthorized;
        weight = voter.weight;
        weightWhole = voter.weight / WEIGHT_PRECISION;
        weightDecimal = voter.weight % WEIGHT_PRECISION;
        modelVersion = voter.modelVersion;

        if (voter.totalPredictions > 0) {
            accuracy = (voter.correctPredictions * 100) / voter.totalPredictions;
        } else {
            accuracy = 0;
        }
    }

    // Get all voters with their weights
    function getAllVoters() external view returns (address[] memory, uint256[] memory) {
        uint256[] memory weights = new uint256[](votersList.length);

        for (uint i = 0; i < votersList.length; i++) {
            weights[i] = voters[votersList[i]].weight;
        }

        return (votersList, weights);
    }

    // Helper function to convert decimal weight for display
    function getWeightAsString(uint256 _weight) external pure returns (uint256 whole, uint256 decimal) {
        whole = _weight / WEIGHT_PRECISION;
        decimal = _weight % WEIGHT_PRECISION;
    }

    // Get remaining time for a voting round - CORRECTED VERSION
    function getRemainingTime(string memory _url) external view returns (uint256) {
        string memory domain = extractDomain(_url);
        uint256 roundId = domainToActiveRound[domain];
        
        if (roundId == 0) {
            return 0; // No active round
        }
        
        VotingRound storage round = votingRounds[roundId];
        
        if (!round.isActive || round.isResolved) {
            return 0; // Round is not active or already resolved
        }
        
        if (now >= round.startTime + VOTING_DURATION) {
            return 0; // Voting period has ended
        }
        
        return (round.startTime + VOTING_DURATION) - now;
    }
}
