const hre = require("hardhat");
const fs = require("fs");
const { parse } = require('csv-parse/sync');

// Load deployment info
const deploymentInfo = JSON.parse(fs.readFileSync("./deployment-info.json", "utf8"));

async function getRegisteredVoters(contract) {
    const [addresses, weights] = await contract.getAllVoters();
    const voters = {};
    
    for (let i = 0; i < addresses.length; i++) {
        const voterInfo = await contract.voters(addresses[i]);
        const weight = Number(voterInfo.weight.toString()) / 100;
        
        // Get voter name
        let name = "Unknown";
        const signers = await hre.ethers.getSigners();
        if (addresses[i].toLowerCase() === signers[0].address.toLowerCase()) {
            name = "Owner";
        } else {
            // Find which signer this is
            for (let j = 1; j < signers.length; j++) {
                if (addresses[i].toLowerCase() === signers[j].address.toLowerCase()) {
                    name = `Node-${j}`;
                    break;
                }
            }
        }
        
        voters[addresses[i].toLowerCase()] = {
            address: addresses[i],
            name: name,
            weight: weight,
            isAuthorized: voterInfo.isAuthorized
        };
    }
    
    return voters;
}

async function readCSVFile(filePath) {
    const fileContent = fs.readFileSync(filePath, 'utf8');
    const records = parse(fileContent, {
        columns: true,
        skip_empty_lines: true
    });
    return records;
}

async function processVotingData(csvFilePath) {
    const signers = await hre.ethers.getSigners();
    
    // Get contract instance
    const contract = await hre.ethers.getContractAt(
        "WeightedPhishingDetection",
        deploymentInfo.address
    );

    // Print contract address
    console.log("\n📍 Contract Address:", deploymentInfo.address);
    console.log("=" .repeat(60));

    // Get registered voters from contract
    console.log("\n📋 Fetching registered voters from contract...");
    const registeredVoters = await getRegisteredVoters(contract);
    
    console.log("\nRegistered Voters:");
    for (const [address, info] of Object.entries(registeredVoters)) {
        console.log(`  ${info.name}: ${address} (${info.weight}% weight)`);
    }

    // Map signers to voter addresses
    const addressToSigner = {};
    
    // Match signers with registered voters
    for (let i = 0; i < signers.length; i++) {
        const signerAddress = signers[i].address.toLowerCase();
        if (registeredVoters[signerAddress]) {
            addressToSigner[signerAddress] = signers[i];
        }
    }

    // Read CSV data
    const votingData = await readCSVFile(csvFilePath);
    
    console.log(`\n📊 Processing ${votingData.length} URLs from CSV...\n`);

    // Process each URL
    for (let rowIndex = 0; rowIndex < votingData.length; rowIndex++) {
        const row = votingData[rowIndex];
        const url = row.url;
        
        console.log(`\n${'='.repeat(60)}`);
        console.log(`📍 Processing URL ${rowIndex + 1}/${votingData.length}: ${url}`);
        console.log(`${'='.repeat(60)}`);

        let existingStatus;
        let needNewRound = false;
        
        try {
            // Check current status of URL
            existingStatus = await contract.getVotingStatus(url);
            
            // Check if already resolved
            if (existingStatus.isResolved) {
                console.log("✅ This URL has already been voted on and resolved:");
                console.log(`   Round ID: ${existingStatus.roundId.toString()}`);
                console.log(`   Result: ${existingStatus.isPhishing_ ? "⚠️  PHISHING" : "✅ LEGITIMATE"}`);
                console.log(`   Phishing votes: ${(Number(existingStatus.phishingWeight) / 100).toFixed(2)}%`);
                console.log(`   Legitimate votes: ${(Number(existingStatus.legitimateWeight) / 100).toFixed(2)}%`);
                continue;
            }
            
            // Check if active but not resolved
            if (existingStatus.isActive && !existingStatus.isResolved && existingStatus.roundId.toString() !== '0') {
                console.log("⏳ Active round exists:");
                console.log(`   Round ID: ${existingStatus.roundId.toString()}`);
                console.log(`   Current phishing votes: ${(Number(existingStatus.phishingWeight) / 100).toFixed(2)}%`);
                console.log(`   Current legitimate votes: ${(Number(existingStatus.legitimateWeight) / 100).toFixed(2)}%`);
                
                // Check time remaining
                const timeRemaining = Number(existingStatus.timeRemaining);
                if (timeRemaining > 0) {
                    const minutes = Math.floor(timeRemaining / 60);
                    const seconds = timeRemaining % 60;
                    console.log(`   Time remaining: ${minutes}m ${seconds}s`);
                    
                    console.log("\n✅ Continuing with existing active round...");
                    // Will continue to vote below
                } else {
                    console.log("   ⏰ Voting period has ended!");
                    
                    // Check if we have enough votes to resolve
                    const totalWeight = Number(existingStatus.phishingWeight) + Number(existingStatus.legitimateWeight);
                    const minWeight = 6000; // 60% minimum weight required (from contract MIN_TOTAL_WEIGHT)
                    
                    if (totalWeight >= minWeight) {
                        console.log(`   Total weight: ${(totalWeight / 100).toFixed(2)}% - attempting to resolve...`);
                        
                        try {
                            const resolveTx = await contract.resolveExpiredRound(url);
                            await resolveTx.wait();
                            console.log("   ✅ Successfully resolved expired round!");
                            
                            // Get and display final result
                            const finalStatus = await contract.getVotingStatus(url);
                            console.log(`   Final Result: ${finalStatus.isPhishing_ ? "⚠️  PHISHING" : "✅ LEGITIMATE"}`);
                            continue;
                        } catch (resolveError) {
                            console.log(`   ❌ Failed to resolve: ${resolveError.message}`);
                            needNewRound = true;
                        }
                    } else {
                        console.log(`   ⚠️ Not enough weight to resolve (${(totalWeight / 100).toFixed(2)}% < 60%)`);
                        needNewRound = true;
                    }
                }
            } else if (existingStatus.roundId.toString() === '0') {
                // No round exists
                needNewRound = true;
            }
        } catch (e) {
            // No existing round
            needNewRound = true;
        }

        // If we need a new round
        if (needNewRound) {
            console.log("\n📝 Starting new voting round...");
            
            // Find first voter to start the round
            let roundStarter = null;
            let starterAddress = null;
            
            for (const columnName of Object.keys(row)) {
                if (columnName === 'url') continue;
                
                const voterAddress = columnName.toLowerCase();
                if (row[columnName] !== '' && row[columnName] !== undefined && addressToSigner[voterAddress]) {
                    roundStarter = addressToSigner[voterAddress];
                    starterAddress = voterAddress;
                    break;
                }
            }

            if (!roundStarter) {
                console.log("❌ No valid voter found to start round, skipping...");
                continue;
            }

            // Start voting round
            const starterInfo = registeredVoters[starterAddress];
            console.log(`\n${"=".repeat(50)}`);
            console.log(`🚀 ${starterInfo.name} STARTING NEW VOTING ROUND`);
            
            try {
                const tx = await contract.connect(roundStarter).startVotingRound(url);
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
                console.log(`✓ Round started with ID: ${roundId}`);
                console.log(`✓ URL: ${url}`);
                console.log(`✓ Initiator: ${starterInfo.name} (${starterInfo.weight}% weight)`);
                
            } catch (error) {
                console.log(`❌ Failed to start voting round: ${error.message}`);
                continue;
            }
        }

        // Process all votes for this URL
        let voteCount = 0;
        let votingActive = true;
        
        for (const columnName of Object.keys(row)) {
            if (columnName === 'url') continue;
            if (!votingActive) break;
            
            const voterAddress = columnName.toLowerCase();
            const vote = row[columnName];
            
            // Skip if vote is empty
            if (vote === '' || vote === undefined) {
                console.log(`\n⏭️  ${columnName} is not voting (empty value)`);
                continue;
            }

            // Skip if voter not found in signers
            if (!addressToSigner[voterAddress]) {
                console.log(`\n⚠️  No signer found for ${columnName}, skipping...`);
                continue;
            }

            const signer = addressToSigner[voterAddress];
            const voterInfo = registeredVoters[voterAddress];
            const isPhishing = vote === '1';  // 1 = phishing, 0 = legitimate

            console.log(`\n${"=".repeat(50)}`);
            console.log(`🗳️  ${voterInfo.name} VOTING`);
            console.log("\n");
            console.log(`Vote: ${isPhishing ? "⚠️  PHISHING" : "✅ LEGITIMATE"}`);
            console.log(`Weight: ${voterInfo.weight}%`);

            try {
                const tx = await contract.connect(signer).vote(url, isPhishing);
                await tx.wait();
                console.log(`✓ Vote successfully submitted`);
                voteCount++;

                // Display status after each vote
                const status = await displayVotingStatus(contract, url, voteCount);
                
                // Check if round is resolved
                if (status && status.isResolved) {
                    console.log("\n🏁 Round resolved early!");
                    votingActive = false;
                }
                
            } catch (error) {
                if (error.message.includes("Already voted")) {
                    console.log(`❌ ${voterInfo.name} has already voted`);
                } else if (error.message.includes("Voting period has ended")) {
                    console.log(`❌ Voting period has ended`);
                    votingActive = false;
                } else {
                    console.log(`❌ Vote failed: ${error.message}`);
                }
            }

            // Small delay between votes
            await new Promise(resolve => setTimeout(resolve, 1000));
        }

        // Try to resolve if voting period ended
        try {
            const currentStatus = await contract.getVotingStatus(url);
            if (currentStatus.isActive && !currentStatus.isResolved && Number(currentStatus.timeRemaining) === 0) {
                const totalWeight = Number(currentStatus.phishingWeight) + Number(currentStatus.legitimateWeight);
                if (totalWeight >= 6000) {
                    console.log("\n🔄 Attempting to resolve completed round...");
                    try {
                        const resolveTx = await contract.resolveExpiredRound(url);
                        await resolveTx.wait();
                        console.log("✅ Successfully resolved the round!");
                    } catch (resolveError) {
                        console.log(`❌ Failed to resolve: ${resolveError.message}`);
                    }
                }
            }
        } catch (e) {
            // Continue
        }

        // Final status check with detailed voting info
        console.log("\n" + "=".repeat(60));
        console.log("🔍 FINAL DOMAIN CHECK");
        console.log("=".repeat(60));
        try {
            const domain = extractDomain(url);
            console.log(`Full URL: ${url}`);
            console.log(`Extracted Domain: ${domain}`);
            
            // Get final voting status
            const finalStatus = await contract.getVotingStatus(url);

            // function getVotingStatus(string memory _url)
            //     returns (
            //         uint256 roundId,
            //         bool isActive,
            //         uint256 phishingWeight,
            //         uint256 legitimateWeight,
            //         uint256 totalVoters_,
            //         uint256 timeRemaining,
            //         bool isResolved,
            //         bool isPhishing_
            //     )
            
            if (finalStatus.roundId.toString() !== '0') {
                const phishingPercent = Number(finalStatus.phishingWeight) / 100;
                const legitimatePercent = Number(finalStatus.legitimateWeight) / 100;
                const totalWeight = phishingPercent + legitimatePercent;
                
                console.log(`\nVoting Details:`);
                console.log(`  Round ID: ${finalStatus.roundId.toString()}`);
                console.log(`  ⚠️  Phishing votes:   ${phishingPercent.toFixed(2)}% weight`);
                console.log(`  ✅ Legitimate votes: ${legitimatePercent.toFixed(2)}% weight`);
                console.log(`  📊 Total weight:     ${totalWeight.toFixed(2)}%`);
                
                // Safely access totalVoters if it exists
                try {
                    if (finalStatus.totalVoters_ !== undefined) {
                        console.log(`  👥 Total voters:     ${finalStatus.totalVoters_.toString()}`);
                    }
                } catch (e) {
                    console.log("can't access totalVoters field!")
                }
                
                console.log(`  Status: ${finalStatus.isActive ? "🟢 ACTIVE" : "🔴 CLOSED"}`);
                console.log(`  Resolved: ${finalStatus.isResolved ? "YES" : "NO"}`);
                
                if (finalStatus.isResolved) {
                    console.log(`\n🎯 FINAL RESULT: ${finalStatus.isPhishing_ ? "⚠️  PHISHING DOMAIN" : "✅ LEGITIMATE DOMAIN"}`);
                } else {
                    // Calculate expected result based on current votes
                    if (phishingPercent > legitimatePercent) {
                        console.log(`\n📊 CURRENT LEADING: ⚠️  PHISHING (${phishingPercent.toFixed(2)}% > ${legitimatePercent.toFixed(2)}%)`);
                    } else if (legitimatePercent > phishingPercent) {
                        console.log(`\n📊 CURRENT LEADING: ✅ LEGITIMATE (${legitimatePercent.toFixed(2)}% > ${phishingPercent.toFixed(2)}%)`);
                    } else {
                        console.log(`\n📊 CURRENT STATUS: TIE (${phishingPercent.toFixed(2)}% = ${legitimatePercent.toFixed(2)}%)`);
                    }
                }
            } else {
                console.log("\n❌ No voting round found for this URL");
            }
            
            // Check isDomainPhishing (will only work for resolved rounds)
            try {
                const domainResult = await contract.isDomainPhishing(url);
                if (domainResult[1].toString() !== '0') {
                    console.log(`\n📌 Domain Registry Check:`);
                    console.log(`   Registered as: ${domainResult[0] ? "⚠️  PHISHING" : "✅ LEGITIMATE"}`);
                    console.log(`   Registry Round ID: ${domainResult[1].toString()}`);
                }
            } catch (e) {
                // Domain not in registry
            }
            
        } catch (error) {
            console.log("Error in final check:", error.message);
        }
        console.log("=".repeat(60));

        // Delay before processing next URL
        if (rowIndex < votingData.length - 1) {
            console.log("\n⏳ Waiting 3 seconds before next URL...");
            await new Promise(resolve => setTimeout(resolve, 3000));
        }
    }

    console.log(`\n✅ Completed processing all ${votingData.length} URLs!`);
}

function extractDomain(url) {
    try {
        const urlObj = new URL(url);
        return urlObj.hostname;
    } catch (error) {
        console.log("Error extracting domain:", error.message);
        return url;
    }
}

async function displayVotingStatus(contract, url, voteCount) {
    try {
        const status = await contract.getVotingStatus(url);

        console.log(`\n📊 VOTING STATUS (After vote ${voteCount})`);
        console.log("-".repeat(40));
        console.log(`Round ID: ${status.roundId.toString()}`);
        console.log(`Status: ${status.isActive ? "🟢 ACTIVE" : "🔴 CLOSED"}`);
        console.log(`Resolved: ${status.isResolved ? "YES" : "NO"}`);

        const phishingWeight = Number(status.phishingWeight.toString());
        const legitimateWeight = Number(status.legitimateWeight.toString());
        const phishingPercent = phishingWeight / 100;
        const legitimatePercent = legitimateWeight / 100;
        const totalWeight = phishingPercent + legitimatePercent;

        console.log(`\nVotes Summary:`);
        console.log(`  ⚠️  Phishing:    ${phishingPercent.toFixed(2)}% weight`);
        console.log(`  ✅ Legitimate:  ${legitimatePercent.toFixed(2)}% weight`);
        console.log(`  📊 Total Weight: ${totalWeight.toFixed(2)}%`);
        
        // Safely try to access totalVoters
        try {
            if (status.totalVoters_ !== undefined) {
                console.log(`  👥 Voters:       ${Number(status.totalVoters.toString())}`);
            }
        } catch (e) {
            // totalVoters not available in this version
        }

        if (status.isResolved) {
            console.log(`\n🎯 FINAL RESULT: ${status.isPhishing_ ? "⚠️  PHISHING" : "✅ LEGITIMATE"}`);
        }

        console.log("-".repeat(40));

        return status;
    } catch (error) {
        console.log("Error displaying status:", error.message);
        return null;
    }
}

async function main() {
    console.log("🌐 Weighted Phishing Detection System - CSV Batch Processing");
    console.log("=" .repeat(60));

    // Specify your CSV file path
    const csvFilePath = "./different-new2.csv"; // Change this to your CSV file path
    
    try {
        await processVotingData(csvFilePath);
    } catch (error) {
        console.error("Error in main:", error);
    }
}

main()
    .then(() => process.exit(0))
    .catch((error) => {
        console.error(error);
        process.exit(1);
    });
