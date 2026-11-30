// نسخه سه‌شنبه 25 شهریور
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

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
    mapping(string => uint256) public domainToActiveRound; // domain -> active roundId (0 if none)
    mapping(string => uint256[]) public domainRoundHistory;
    mapping(string => address) public voterNameToAddress; // For name-based voting
    mapping(address => string) public voterAddressToName; // Reverse mapping

    // Arrays for iteration
    address[] public votersList;

    // State variables
    uint256 public currentRoundId;
    uint256 public constant VOTING_DURATION = 1 minutes;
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

    constructor() {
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

    // Start a new voting round for a URL - domain-based uniqueness
    function startVotingRound(string memory _url) external onlyAuthorizedVoter returns (uint256) {
        require(bytes(_url).length > 0, "URL cannot be empty");

        string memory domain = extractDomain(_url);
        require(domainToActiveRound[domain] == 0, "Active voting round already exists for this domain");

        currentRoundId = currentRoundId + 1;

        VotingRound storage newRound = votingRounds[currentRoundId];
        newRound.url = _url; // Store full URL
        newRound.domain = domain;
        newRound.isActive = true;
        newRound.startTime = block.timestamp;
        newRound.initiator = msg.sender;

        domainToActiveRound[domain] = currentRoundId;
        domainRoundHistory[domain].push(currentRoundId);

        emit VotingRoundStarted(currentRoundId, _url, msg.sender);
        return currentRoundId;
    }

    // Vote on a URL (weighted voting) - domain-based logic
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

        if (_isPhishing) {
            round.phishingWeightedVotes = round.phishingWeightedVotes + voterWeight;
        } else {
            round.legitimateWeightedVotes = round.legitimateWeightedVotes + voterWeight;
        }

        emit VoteCast(roundId, msg.sender, _isPhishing, voterWeight);

        _checkAndResolveRound(roundId);
    }

    // Vote by voter name
    // function voteByName(string memory _voterName, string memory _url, bool _isPhishing) external {
    //     address voterAddress = voterNameToAddress[_voterName];
    //     require(voterAddress != address(0), "Voter name not found");
    //     require(msg.sender == voterAddress, "Sender does not match voter name");
    //     require(voters[voterAddress].isAuthorized, "Not an authorized voter");

    //     string memory domain = extractDomain(_url);
    //     uint256 roundId = domainToActiveRound[domain];
    //     require(roundId > 0, "No active voting round for this domain");

    //     VotingRound storage round = votingRounds[roundId];
    //     require(round.isActive, "Voting round is not active");
    //     require(!round.hasVoted[voterAddress], "Already voted in this round");
    //     require(block.timestamp <= round.startTime + VOTING_DURATION, "Voting period has ended");

    //     uint256 voterWeight = voters[voterAddress].weight;

    //     round.hasVoted[voterAddress] = true;
    //     round.voteChoice[voterAddress] = _isPhishing;
    //     round.totalVoters = round.totalVoters + 1;

    //     if (_isPhishing) {
    //         round.phishingWeightedVotes = round.phishingWeightedVotes + voterWeight;
    //     } else {
    //         round.legitimateWeightedVotes = round.legitimateWeightedVotes + voterWeight;
    //     }

    //     emit VoteCast(roundId, voterAddress, _isPhishing, voterWeight);

    //     _checkAndResolveRound(roundId);
    // }

    // Vote by address (allows owner to vote on behalf of a voter)
    // function voteByAddress(address _voterAddress, string memory _url, bool _isPhishing) external onlyOwner {
    //     require(voters[_voterAddress].isAuthorized, "Not an authorized voter");

    //     string memory domain = extractDomain(_url);
    //     uint256 roundId = domainToActiveRound[domain];
    //     require(roundId > 0, "No active voting round for this domain");

    //     VotingRound storage round = votingRounds[roundId];
    //     require(round.isActive, "Voting round is not active");
    //     require(!round.hasVoted[_voterAddress], "Already voted in this round");
    //     require(block.timestamp <= round.startTime + VOTING_DURATION, "Voting period has ended");

    //     uint256 voterWeight = voters[_voterAddress].weight;

    //     round.hasVoted[_voterAddress] = true;
    //     round.voteChoice[_voterAddress] = _isPhishing;
    //     round.totalVoters = round.totalVoters + 1;

    //     if (_isPhishing) {
    //         round.phishingWeightedVotes = round.phishingWeightedVotes + voterWeight;
    //     } else {
    //         round.legitimateWeightedVotes = round.legitimateWeightedVotes + voterWeight;
    //     }

    //     emit VoteCast(roundId, _voterAddress, _isPhishing, voterWeight);

    //     _checkAndResolveRound(roundId);
    // }

    // Internal: check and resolve round - prevents premature resolution
    function _checkAndResolveRound(uint256 _roundId) internal {        
        VotingRound storage round = votingRounds[_roundId];
        if (!round.isActive || round.isResolved) {
            return;
        }

        uint256 totalWeightVoted = round.phishingWeightedVotes + round.legitimateWeightedVotes;
        uint256 remainingWeight = totalSystemWeight - totalWeightVoted;

        // Case 1: All voters have voted
        if (round.totalVoters == votersList.length) {
            _resolveRound(_roundId, round.phishingWeightedVotes > round.legitimateWeightedVotes);
            return;
        }

        // Case 2: Check if one side has mathematically won
        // If phishing votes plus all remaining votes cannot beat legitimate votes
        // if (round.legitimateWeightedVotes > round.phishingWeightedVotes + remainingWeight) {
        //     _resolveRound(_roundId, false); // Legitimate wins
        //     return;
        // }
        
        // // If legitimate votes plus all remaining votes cannot beat phishing votes
        // if (round.phishingWeightedVotes > round.legitimateWeightedVotes + remainingWeight) {
        //     _resolveRound(_roundId, true); // Phishing wins
        //     return;
        // }

        // Case 3: Check if we have enough participation AND a clear majority
        // Only resolve early if we have significant participation
        // uint256 participationRate = (totalWeightVoted * 100) / totalSystemWeight;
        
        // if (participationRate >= 60) { // At least 60% participation
        //     // Check for super-majority (e.g., 60% of votes cast)
        //     uint256 phishingPercentageOfVotes = (round.phishingWeightedVotes * 100) / totalWeightVoted;
        //     uint256 legitimatePercentageOfVotes = (round.legitimateWeightedVotes * 100) / totalWeightVoted;
            
        //     if (phishingPercentageOfVotes >= 60) {
        //         _resolveRound(_roundId, true);
        //     } else if (legitimatePercentageOfVotes >= 60) {
        //         _resolveRound(_roundId, false);
        //     }
        // }
    }

    // Internal: resolve a round - clears domain mapping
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

        emit VotingRoundResolved(_roundId, _isPhishing, round.phishingWeightedVotes, round.legitimateWeightedVotes);
    }

    // Manually resolve expired round - domain-based logic
    function resolveExpiredRound(string memory _url) external {
        string memory domain = extractDomain(_url);
        uint256 roundId = domainToActiveRound[domain];
        require(roundId > 0, "No active voting round for this domain");

        VotingRound storage round = votingRounds[roundId];
        require(round.isActive && !round.isResolved, "Round already resolved or not active");
        require(block.timestamp > round.startTime + VOTING_DURATION, "Voting period not ended");

        uint256 totalWeight = round.phishingWeightedVotes + round.legitimateWeightedVotes;
        require(totalWeight >= MIN_TOTAL_WEIGHT, "Not enough weighted votes to resolve");

        bool isPhishing = round.phishingWeightedVotes > round.legitimateWeightedVotes;
        _resolveRound(roundId, isPhishing);
    }

    // Check if a URL/domain is phishing (returns most recent resolved result)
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

    // Check if a specific domain has been marked as phishing
    function isPhishingDomain(string memory _url) external view returns (bool) {
        string memory domain = extractDomain(_url);
        uint256[] memory rounds = domainRoundHistory[domain];

        for (uint256 i = rounds.length; i > 0; i--) {
            VotingRound storage round = votingRounds[rounds[i - 1]];
            if (round.isResolved) {
                return round.isPhishing;
            }
        }

        return false;
    }

    // Get voting status with decimal weights - domain-based logic
    function getVotingStatus(string memory _url)
        external
        view
        returns (
            uint256 roundId,
            bool isActive,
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
                round.phishingWeightedVotes,
                round.legitimateWeightedVotes,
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
                        pastRound.phishingWeightedVotes,
                        pastRound.legitimateWeightedVotes,
                        pastRound.totalVoters,
                        0,
                        true,
                        pastRound.isPhishing
                    );
                }
            }
        }

        // No record at all
        return (0, false, 0, 0, 0, 0, false, false);
    }


    // Get voter info and accuracy
    // Returns:
    // - isAuthorized
    // - weightWhole (e.g., 94 from 9452)
    // - weightDecimal (e.g., 52 from 9452)
    // - modelVersion
    // - accuracyWhole (integer part of percentage)
    // - accuracyDecimal (two decimals of percentage)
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
            // accuracy with two decimals: (correct / total) * 100.00
            uint256 accTimes100 = (v.correctPredictions * 10000) / v.totalPredictions; // e.g., 9452 => 94.52%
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

    // Helper: split a weight value into whole and decimal parts
    // function getWeightAsString(uint256 _weight) external pure returns (uint256 whole, uint256 decimal_) {
    //     require(_weight <= MAX_WEIGHT, "Invalid weight");
    //     whole = _weight / WEIGHT_PRECISION;
    //     decimal_ = _weight % WEIGHT_PRECISION;
    // }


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

        if (block.timestamp >= round.startTime + VOTING_DURATION) {
            return 0; // Voting period has ended
        }

        return (round.startTime + VOTING_DURATION) - block.timestamp;
    }


    // Get voting history for a domain
    // function getDomainHistory(string memory _domain) external view returns (uint256[] memory) {
    //     return domainRoundHistory[_domain];
    // }

}
