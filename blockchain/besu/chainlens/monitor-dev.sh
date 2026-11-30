#!/bin/bash

# Monitor both Besu and Chainlens during development

GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

clear

while true; do
    clear
    echo -e "${BLUE}=== Development Monitor - $(date) ===${NC}"
    
    # Besu Status
    echo -e "\n${GREEN}BESU NODES:${NC}"
    docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}" | grep -E "node|NAMES"
    
    # Besu Block Height
    echo -e "\n${GREEN}BLOCK HEIGHTS:${NC}"
    for node in node1 node2; do
        if docker ps | grep -q $node; then
            HEIGHT=$(docker exec $node sh -c 'printf "eth_blockNumber\n" | nc -w 1 localhost 8545' 2>/dev/null | grep -oP '0x[0-9a-fA-F]+' | xargs printf "%d\n" 2>/dev/null || echo "N/A")
            echo "$node: Block #$HEIGHT"
        fi
    done
    
    # Chainlens Status
    echo -e "\n${GREEN}CHAINLENS STATUS:${NC}"
    cd /path/to/chainlens  # Update this path
    docker-compose ps --format "table {{.Service}}\t{{.Status}}" 2>/dev/null || echo "Chainlens not running"
    
    # Chainlens Sync Status
    LAST_BLOCK=$(docker logs ingestion 2>&1 | grep "Import reached block" | tail -1 | awk '{print $4}')
    if [ -n "$LAST_BLOCK" ]; then
        echo -e "\n${GREEN}CHAINLENS SYNC:${NC} Block #$LAST_BLOCK"
    fi
    
    # Memory/CPU Usage
    echo -e "\n${GREEN}RESOURCE USAGE:${NC}"
    docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}" | grep -E "node|ingestion|mongodb|NAMES" | head -10
    
    echo -e "\n${YELLOW}Press Ctrl+C to exit${NC}"
    sleep 5
done
