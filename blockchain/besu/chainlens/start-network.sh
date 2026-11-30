#!/bin/bash

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

# Ensure network exists
if ! docker network ls | grep -q "besu-network"; then
    echo -e "${YELLOW}Creating besu-network...${NC}"
    docker network create besu-network
fi

# Get bootnode enode
echo -e "${GREEN}Getting bootnode information...${NC}"
ENODE=$(docker run --rm -v /mnt/d/Besu/IBFT-Network/Node-1/data:/opt/besu/data hyperledger/besu:latest --data-path=/opt/besu/data public-key export-address | grep -oE "enode://[a-zA-Z0-9]+")
BOOTNODE="${ENODE}@172.18.0.2:30303"
echo "Bootnode: $BOOTNODE"

# Start Node 1
echo -e "${GREEN}Starting Node 1...${NC}"
docker run -d --network besu-network --name node1 -p 8545:8545 -p 30303:30303 \
  -v /mnt/d/Besu/IBFT-Network:/mnt/private-network/hyperledger/ibft-network \
  hyperledger/besu:latest \
  --data-path=/mnt/private-network/hyperledger/ibft-network/Node-1/data \
  --genesis-file=/mnt/private-network/hyperledger/ibft-network/genesis.json \
  --rpc-http-enabled \
  --rpc-http-api=ETH,NET,IBFT \
  --host-allowlist="*" \
  --rpc-http-cors-origins="all" \
  --rpc-http-port=8545 \
  --p2p-port=30303 \
  --profile=ENTERPRISE

sleep 5

# Start Node 2
echo -e "${GREEN}Starting Node 2...${NC}"
docker run -d --network besu-network --name node2 -p 8546:8545 -p 30304:30304 \
  -v /mnt/d/Besu/IBFT-Network:/mnt/private-network/hyperledger/ibft-network \
  hyperledger/besu:latest \
  --data-path=/mnt/private-network/hyperledger/ibft-network/Node-2/data \
  --genesis-file=/mnt/private-network/hyperledger/ibft-network/genesis.json \
  --rpc-http-enabled \
  --rpc-http-api=ETH,NET,IBFT \
  --host-allowlist="*" \
  --rpc-http-cors-origins="all" \
  --rpc-http-port=8545 \
  --p2p-port=30304 \
  --profile=ENTERPRISE \
  --bootnodes=$BOOTNODE

echo -e "${GREEN}Besu network started!${NC}"
docker ps | grep node
