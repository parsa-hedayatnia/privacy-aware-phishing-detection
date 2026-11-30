require("@nomicfoundation/hardhat-toolbox");
require("dotenv").config();

// Comma-separated private keys: the contract owner first, then the organizations (Node-1, Node-2, ...).
const accounts = (process.env.PRIVATE_KEYS || "")
  .split(",")
  .map((k) => k.trim())
  .filter(Boolean);

module.exports = {
  solidity: {
    version: "0.8.20",
    settings: {
      optimizer: { enabled: true, runs: 200 },
      // Matches a Besu genesis that activates the Berlin fork (see besu/*ConfigFile.json).
      evmVersion: "berlin",
    },
  },
  networks: {
    besu: {
      url: process.env.BESU_RPC_URL || "http://127.0.0.1:8545",
      accounts,
    },
  },
};
