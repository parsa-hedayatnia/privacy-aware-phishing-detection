#!/bin/bash

# Chainlens Management Script
CHAINLENS_DIR="/path/to/your/chainlens"  # Update this path
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"

# Colors for output
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Ensure we're in the correct directory
cd "$CHAINLENS_DIR" || { echo -e "${RED}Error: Chainlens directory not found${NC}"; exit 1; }

case "$1" in
    start)
        echo -e "${GREEN}Starting Chainlens...${NC}"
        # Ensure networks exist
        docker network create besu-network 2>/dev/null || true
        docker network create --driver bridge --subnet 172.16.239.0/24 epirus-net 2>/dev/null || true
        
        docker-compose up -d
        sleep 5
        docker-compose ps
        echo -e "${GREEN}Chainlens started!${NC}"
        echo "Access at: http://localhost:80"
        ;;
        
    stop)
        echo -e "${YELLOW}Stopping Chainlens...${NC}"
        docker-compose stop
        echo -e "${GREEN}Chainlens stopped (data preserved)${NC}"
        ;;
        
    restart)
        echo -e "${YELLOW}Restarting Chainlens...${NC}"
        docker-compose restart
        echo -e "${GREEN}Chainlens restarted!${NC}"
        ;;
        
    clean)
        echo -e "${RED}WARNING: This will delete all Chainlens data!${NC}"
        read -p "Are you sure? (yes/no): " confirmation
        if [ "$confirmation" = "yes" ]; then
            docker-compose down -v
            echo -e "${RED}All Chainlens data removed${NC}"
        else
            echo "Cancelled"
        fi
        ;;
        
    reset)
        echo -e "${RED}Resetting Chainlens with fresh data...${NC}"
        docker-compose down -v
        sleep 2
        docker-compose up -d
        echo -e "${GREEN}Chainlens reset complete!${NC}"
        ;;
        
    status)
        echo -e "${GREEN}=== Chainlens Status ===${NC}"
        docker-compose ps
        
        echo -e "\n${GREEN}=== Sync Status ===${NC}"
        LAST_BLOCK=$(docker logs ingestion 2>&1 | grep "Import reached block" | tail -1 | awk '{print $4}')
        if [ -n "$LAST_BLOCK" ]; then
            echo "Last synced block: $LAST_BLOCK"
        else
            echo "Sync status not available yet"
        fi
        
        echo -e "\n${GREEN}=== Data Volumes ===${NC}"
        docker volume ls | grep chainlens || echo "No Chainlens volumes found"
        ;;
        
    logs)
        service=${2:-all}
        if [ "$service" = "all" ]; then
            docker-compose logs -f
        else
            docker-compose logs -f $service
        fi
        ;;
        
    *)
        echo "Usage: $0 {start|stop|restart|clean|reset|status|logs [service]}"
        echo ""
        echo "Commands:"
        echo "  start    - Start Chainlens (preserves existing data)"
        echo "  stop     - Stop Chainlens (preserves data)"
        echo "  restart  - Restart all Chainlens services"
        echo "  clean    - Remove all Chainlens data (requires confirmation)"
        echo "  reset    - Clean and start fresh"
        echo "  status   - Show current status and sync progress"
        echo "  logs     - Follow logs (optionally specify service: api, web, ingestion, mongodb, redis)"
        echo ""
        echo "Examples:"
        echo "  $0 start"
        echo "  $0 logs ingestion"
        exit 1
        ;;
esac
