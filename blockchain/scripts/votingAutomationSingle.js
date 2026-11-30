const hre = require("hardhat");
const fs = require("fs");

// Load deployment info
const deploymentInfo = JSON.parse(fs.readFileSync("./deployment-info.json", "utf8"));

// Configuration - 4 nodes
const VOTERS = [
  { address: "0x49d1C91C52AEC9A6F56816d536dfb8F7B1bE2e00", name: "Node-1", weight: 9452 }, // 94.52%
  { address: "0xB0F3CD345A8c09229Bf34f57Eb8868FdDE553763", name: "Node-2", weight: 9156 }, // 91.56%
  { address: "0xB3A8BC1cA55D4786dcB8436838867710E629637E", name: "Node-3", weight: 9200 }, // 92.00%
  { address: "0xFE3B557E8Fb62b89F4916B721be55cEb828dBd73", name: "Node-4", weight: 9367 }  // 93.67%
];

// Extract domain from URL (same logic as contract)
function extractDomain(url) {
  let start = 0;
  let end = url.length;

  // Find "://"
  const protocolIndex = url.indexOf("://");
  if (protocolIndex !== -1) {
    start = protocolIndex + 3;
  }

  // Find end of domain (stop at /, ?, or :)
  for (let i = start; i < url.length; i++) {
    if (url[i] === "/" || url[i] === "?" || url[i] === ":") {
      end = i;
      break;
    }
  }

  return url.substring(start, end);
}

async function displayAllVoters(contract) {
  console.log("\n📋 === REGISTERED VOTERS ===");
  const [addresses, weights] = await contract.getAllVoters();

  console.log("Total voters:", addresses.length);
  console.log("------------------------");

  for (let i = 0; i < addresses.length; i++) {
    const voterInfo = await contract.getVoterInfo(addresses[i]);
    const weightPercent = weights[i] / 100;

    // Get voter name from config
    const configVoter = VOTERS.find(v => v.address.toLowerCase() === addresses[i].toLowerCase());
    const name = configVoter ? configVoter.name : "Unknown";

    console.log(`${i + 1}. ${name} (${addresses[i].slice(0, 10)}...)`);
    console.log(`   Weight: ${weightPercent}%`);
    console.log(`   Model: ${voterInfo.modelVersion}`);
    console.log(`   Accuracy: ${voterInfo.accuracyWhole}.${String(voterInfo.accuracyDecimal).padStart(2, '0')}%`);
    console.log("------------------------");
  }

  const totalWeight = await contract.totalSystemWeight();
  console.log(`Total System Weight: ${totalWeight / 100}%\n`);
}

async function setupVoters(contract, owner) {
  console.log("\n🔧 === SETTING UP VOTERS ===");
  console.log("\nAvailable signer addresses:");
  const signers = await hre.ethers.getSigners();
  signers.forEach((signer, index) => {
    console.log(`Signer ${index}: ${signer.address}`);
  });

  for (const voter of VOTERS) {
    try {
      const voterInfo = await contract.getVoterInfo(voter.address);
      if (voterInfo.isAuthorized) {
        console.log(`✓ ${voter.name} already registered at ${voter.address} (weight: ${voterInfo.weightWhole}.${String(voterInfo.weightDecimal).padStart(2, '0')}%)`);
        continue;
      }
    } catch (e) {
      // Voter doesn't exist, proceed to add
    }

    try {
      const tx = await contract.connect(owner).addVoterWithName(
        voter.address,
        voter.weight,
        voter.name
      );
      await tx.wait();
      console.log(`✓ Added ${voter.name} with weight ${voter.weight/100}%`);
    } catch (error) {
      console.log(`❌ Failed to add ${voter.name}: ${error.message}`);
    }
  }
}

async function startVotingRound(contract, signer, signerName, url) {
  console.log(`\n🚀 === STARTING NEW VOTING ROUND ===`);
  console.log(`Initiator: ${signerName} (${signer.address})`);
  console.log(`URL: ${url}`);

  const tx = await contract.connect(signer).startVotingRound(url);
  const receipt = await tx.wait();

  const event = receipt.logs.find(log => {
    try {
      const parsed = contract.interface.parseLog(log);
      return parsed.name === 'VotingRoundStarted';
    } catch (e) {
      return false;
    }
  });

  const roundId = event ? contract.interface.parseLog(event).args[0].toString() : null;
  console.log(`✓ Round ID: ${roundId}`);
  console.log(`✓ Voting Duration: 1 minute`);

  return roundId;
}

async function castVote(contract, signer, signerName, signerAddress, url, isPhishing) {
  console.log(`   Voter address: ${signerAddress}`);
  console.log(`   Vote: ${isPhishing ? "⚠️  PHISHING" : "✅ LEGITIMATE"}`);

  const tx = await contract.connect(signer).vote(url, isPhishing);
  await tx.wait();

  console.log(`   ✓ Vote submitted`);
}

// FAST SIMULTANEOUS VOTING
async function castVotesSimultaneously(contract, signers, votes, url) {
  console.log(`\n🗳️  === SIMULTANEOUS VOTING ===`);
  
  const votePromises = votes.map(async (vote, index) => {
    const signer = signers[vote.signerIndex];
    const voter = VOTERS[index];
    
    console.log(`${voter.name} is preparing vote...`);
    const tx = await contract.connect(signer).vote(url, vote.isPhishing);
    return { tx, voter: voter.name, vote: vote.isPhishing };
  });

  // Wait for all transactions to be sent
  const txs = await Promise.all(votePromises);
  
  console.log("\n⏳ Waiting for confirmations...");
  
  // Wait for all transactions to be mined
  const receipts = await Promise.all(txs.map(async ({ tx, voter, vote }) => {
    const receipt = await tx.wait();
    console.log(`✓ ${voter} voted ${vote ? "PHISHING" : "LEGITIMATE"}`);
    return receipt;
  }));

  return receipts;
}

async function displayVotingStatus(contract, url, message = "") {
  const result = await contract.getVotingStatus(url);
  
  // Destructure the result tuple
  const [
    roundId,
    isActive,
    phishingWeight,
    legitimateWeight,
    totalVoters,
    timeRemaining,
    isResolved,
    isPhishing
  ] = result;

  console.log(`\n📊 === VOTING STATUS${message ? ` (${message})` : ""} ===`);
  console.log(`Status: ${isActive ? "🟢 ACTIVE" : "🔴 CLOSED"}`);
  console.log(`Resolved: ${isResolved ? "YES" : "NO"}`);

  const phishingPercent = Number(phishingWeight) / 100;
  const legitimatePercent = Number(legitimateWeight) / 100;
  const totalWeight = phishingPercent + legitimatePercent;

  console.log(`\nVotes Summary:`);
  console.log(`  ⚠️  Phishing:    ${phishingPercent}% weight`);
  console.log(`  ✅ Legitimate:  ${legitimatePercent}% weight`);
  console.log(`  📊 Total Weight: ${totalWeight}%`);
  console.log(`  👥 Voters:       ${Number(totalVoters)}`);

  if (isActive) {
    const minutes = Math.floor(Number(timeRemaining) / 60);
    const seconds = Number(timeRemaining) % 60;
    console.log(`  ⏱️  Time Left:    ${minutes}m ${seconds}s`);
  }

  if (isResolved) {
    console.log(`\n🎯 FINAL RESULT: ${isPhishing ? "⚠️  PHISHING" : "✅ LEGITIMATE"}`);
  }

  console.log("=====================================");

  return {
    roundId,
    isActive,
    phishingWeight,
    legitimateWeight,
    totalVoters,
    timeRemaining,
    isResolved,
    isPhishing
  };
}

async function simulateVoting(useSimultaneous = false) {
  const signers = await hre.ethers.getSigners();
  const [owner, signer1, signer2, signer3, signer4] = signers;

  const contract = await hre.ethers.getContractAt(
    "WeightedPhishingDetection",
    deploymentInfo.address
  );

  // Test URL
  const testUrl = "https://example-phishing.com/login";

  try {
    const existingStatus = await contract.getVotingStatus(testUrl);
    if (existingStatus[1] && !existingStatus[6]) { // isActive && !isResolved
      console.log("\n⚠️  Active round already exists for this URL");
      await displayVotingStatus(contract, testUrl, "existing");
      return;
    }
  } catch (e) {
    // No existing round
  }

  // Start voting round with the correct signer for Node-1
  await startVotingRound(contract, signer1, "Node-1", testUrl);

  if (useSimultaneous) {
    // FAST: All nodes vote at once
    const votes = [
      { signerIndex: 1, isPhishing: true },  // Node-1 votes PHISHING
      { signerIndex: 2, isPhishing: true },  // Node-2 votes PHISHING  
      { signerIndex: 3, isPhishing: false }, // Node-3 votes LEGITIMATE
      { signerIndex: 4, isPhishing: false }  // Node-4 votes LEGITIMATE
    ];

    await castVotesSimultaneously(contract, signers, votes, testUrl);
    await displayVotingStatus(contract, testUrl, "After simultaneous voting");

  } else {
    // SEQUENTIAL: One by one (original method)
    console.log("\n🗳️  Node-1 is voting...");
    await castVote(contract, signer1, "Node-1", VOTERS[0].address, testUrl, true);
    await displayVotingStatus(contract, testUrl, "After vote 1");

    console.log("\n🗳️  Node-2 is voting...");
    await castVote(contract, signer2, "Node-2", VOTERS[1].address, testUrl, true);
    let status = await displayVotingStatus(contract, testUrl, "After vote 2");

    if (!status.isResolved) {
      console.log("\n🗳️  Node-3 is voting...");
      await castVote(contract, signer3, "Node-3", VOTERS[2].address, testUrl, false);
      status = await displayVotingStatus(contract, testUrl, "After vote 3");
    }

    if (!status.isResolved) {
      console.log("\n🗳️  Node-4 is voting...");
      await castVote(contract, signer4, "Node-4", VOTERS[3].address, testUrl, false);
      await displayVotingStatus(contract, testUrl, "After vote 4");
    }
  }

  // Final domain check with domain extraction
  console.log("\n🔍 === FINAL DOMAIN CHECK ===");
  const domain = extractDomain(testUrl); // Dynamic domain extraction
  console.log(`Full URL: ${testUrl}`);
  console.log(`Extracted Domain: ${domain}`);
  
  const domainResult = await contract.isDomainPhishing(testUrl);
  console.log(`Status: ${domainResult.isPhishing ? "⚠️  PHISHING DOMAIN" : "✅ LEGITIMATE DOMAIN"}`);
  console.log(`Round ID: ${domainResult.roundId}`);

  // Check domain history
  // const history = await contract.getDomainHistory(domain);
  // console.log(`\n📜 Domain Voting History: ${history.length} round(s)`);
  // for (let i = 0; i < history.length; i++) {
  //   console.log(`  Round ${history[i]}`);
  // }
}

async function main() {
  console.log("🌐 Weighted Phishing Detection System");
  console.log("=====================================");

  const [owner] = await hre.ethers.getSigners();

  const contract = await hre.ethers.getContractAt(
    "WeightedPhishingDetection",
    deploymentInfo.address
  );

  // Setup voters
  await setupVoters(contract, owner);

  // Choose voting method
  const useSimultaneous = process.argv.includes("--fast") || process.argv.includes("-f");
  
  if (useSimultaneous) {
    console.log("\n⚡ Using FAST simultaneous voting mode");
  } else {
    console.log("\n🐢 Using sequential voting mode (use --fast for simultaneous)");
  }

  // Run voting simulation
  await simulateVoting(useSimultaneous);
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });
