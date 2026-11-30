#!/bin/bash

# One-time setup for development environment

GREEN='\033[0;32m'
NC='\033[0m'

echo -e "${GREEN}Setting up development environment...${NC}"

# Make all scripts executable
chmod +x manage-chainlens.sh
chmod +x start-network.sh
chmod +x start-fresh-network.sh
chmod +x monitor-dev.sh

# Create required networks
docker network create besu-network 2>/dev/null || true
docker network create --driver bridge --subnet 172.16.239.0/24 epirus-net 2>/dev/null || true

# Update Chainlens docker-compose.yml path
read -p "Enter full path to Chainlens directory: " CHAINLENS_PATH
sed -i "s|/path/to/your/chainlens|$CHAINLENS_PATH|g" manage-chainlens.sh
sed -i "s|/path/to/chainlens|$CHAINLENS_PATH|g" monitor-dev.sh

echo -e "${GREEN}Setup complete!${NC}"
echo ""
echo "Available commands:"
echo "  ./start-network.sh          - Start Besu nodes"
echo "  ./manage-chainlens.sh start - Start Chainlens"
echo "  ./monitor-dev.sh           - Monitor everything"
echo "  ./start-fresh-network.sh   - Start fresh (with options)"
