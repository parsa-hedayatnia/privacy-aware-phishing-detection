## Daily Development Workflow

### Morning Start (resume where you left off)

Chainlens resumes from last block

`./manage-chainlens.sh start`

Start Besu nodes

`./start-network.sh`

### Monitor Development

Watch everything

`./monitor-dev.sh`

### Quick Chainlens Check
`./manage-chainlens.sh status`

### View Chainlens Logs
`./manage-chainlens.sh logs ingestion`

### Stop for Lunch (preserves all data)

docker stop node1 node2

`./manage-chainlens.sh stop`

### Resume After Break
`./start-network.sh`

`./manage-chainlens.sh start`

### Fresh Blockchain Test
Prompts for Chainlens reset

`./start-fresh-network.sh`

### End of Day
docker stop node1 node2

`./manage-chainlens.sh stop`      

Or leave running

### Access Chainlens
http://localhost:80
