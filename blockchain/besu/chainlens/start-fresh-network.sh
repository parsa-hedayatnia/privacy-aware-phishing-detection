#!/bin/bash

# Start a fresh Besu network with optional Chainlens reset

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${YELLOW}=== Fresh Network Start ===${NC}"

# Stop existing nodes
echo -e "${YELLOW}Stopping existing nodes...${NC}"
docker stop node1 node2 2>/dev/null || true
docker rm node1 node2 2>/dev/null || true

# Clean Besu data
echo -e "${RED}Removing Besu blockchain data...${NC}"
sudo rm -rf /mnt/d/Besu/IBFT-Network/Node-1/data/database
sudo rm -rf /mnt/d/Besu/IBFT-Network/Node-2/data/database

# Ask about Chainlens
echo ""
read -p "Also reset Chainlens data? (y/N): " -n 1 -r
echo ""
if [[ $REPLY =~ ^[Yy]$ ]]; then
    ./manage-chainlens.sh reset
else
    echo -e "${YELLOW}Keeping existing Chainlens data${NC}"
fi

# Start fresh network
echo -e "${GREEN}Starting fresh Besu network...${NC}"
./start-network.sh

# If Chainlens wasn't reset but needs to be running
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    read -p "Start Chainlens? (Y/n): " -n 1 -r
    echo ""
    if [[ ! $REPLY =~ ^[Nn]$ ]]; then
        ./manage-chainlens.sh start
    fi
fi

echo -e "${GREEN}=== Fresh network ready! ===${NC}"
