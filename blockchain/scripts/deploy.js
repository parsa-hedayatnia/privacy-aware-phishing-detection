// scripts/deploy.js
const hre = require("hardhat");

async function main() {
  const [owner] = await hre.ethers.getSigners();
  console.log("Deploying with account:", owner.address);

  // Get the ContractFactory
  const WeightedPhishingDetection = await hre.ethers.getContractFactory("WeightedPhishingDetection");

  // Deploy the contract
  const contract = await WeightedPhishingDetection.deploy();

  // Wait for deployment to finish
  await contract.waitForDeployment();

  // Get the deployed contract address
  const contractAddress = await contract.getAddress();
  
  console.log("Contract deployed to:", contractAddress);

  // Save deployment info
  const fs = require("fs");
  const deploymentInfo = {
    address: contractAddress,
    deployer: owner.address,
    timestamp: new Date().toISOString(),
    network: "besu"
  };

  fs.writeFileSync(
    "./deployment-info.json",
    JSON.stringify(deploymentInfo, null, 2)
  );

  console.log("Deployment info saved to deployment-info.json");
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });

