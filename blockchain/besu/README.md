Steps to start network:

### 2. Create a configuration file
Copy the following configuration file definition to a file called ibftConfigFile.json and save it in the IBFT-Network directory:


### 3. Generate node keys and a genesis file
In the IBFT-Network directory, generate the node key and genesis file:

In system:
```shell
docker run --rm   -v /mnt/d/Besu/IBFT-Network:/mnt/private-network/hyperledger/ibft-network   hyperledger/besu:latest   operator generate-blockchain-config   --config-file=/mnt/private-network/hyperledger/ibft-network/ibftConfigFile.json   --to=/mnt/private-network/hyperledger/ibft-network/networkFiles   --private-key-file-name=key
```

In container:
- /mnt/private-network/hyperledger/ibft-network (network path)
- /mnt/private-network/ibft-network/networkFiles (config file)
- /mnt/private-network/ibft-network/Node-1/data (data-path)
- /mnt/private-network/hyperledger/ibft-network/genesis.json (genesis-file)

**Node1**  
8545   
30303  
Enode URL:
```
enode://e3c262e5dd43ee34d4b0a25e613c5905bd04dfe5e17e0da1d7cef8bb892586d4c454c240b535897aea6cbfa4e177751e99d6ba5996375906a1c2408cf4b11e27@172.18.0.2:30303
```

**Node2**  
8546  
30304  
172.18.0.3  

همین 4 تا کامند برای ساخت شبکه با توجه به فایل های موجود در سیستم کافیه:


### 4. Run each node:

#### 1. node1
```
docker run --network besu-network --rm --name node1 -p 8545:8545 -p 30303:30303 -v /mnt/d/Besu/IBFT-Network:/mnt/private-network/hyperledger/ibft-network hyperledger/besu:latest --rpc-http-enabled --rpc-http-api=ETH,NET,IBFT --host-allowlist="*" --data-path=/mnt/private-network/hyperledger/ibft-network/Node-1/data --genesis-file=/mnt/private-network/hyperledger/ibft-network/genesis.json  --rpc-http-cors-origins="all" --profile=ENTERPRISE --miner-enabled   --miner-coinbase=fe3b557e8fb62b89f4916b721be55ceb828dbd73
```
#### 2. node2
```
docker run --network besu-network --rm --name node2 -p 8546:8545 -p 30304:30304 -v /mnt/d/Besu/IBFT-Network:/mnt/private-network/hyperledger/ibft-network hyperledger/besu:latest  --data-path=/mnt/private-network/hyperledger/ibft-network/Node-2/data --genesis-file=/mnt/private-network/hyperledger/ibft-network/genesis.json   --rpc-http-enabled   --rpc-http-api=ETH,NET,IBFT   --host-allowlist="*" --rpc-http-cors-origins="all"   --rpc-http-port=8545 --p2p-port=30304  --profile=ENTERPRISE  --bootnodes=$ENODE
```
#### 3. node3
```
docker run --network besu-network --rm --name node3 -p 8547:8545 -p 30305:30305 -v /mnt/d/Besu/IBFT-Network:/mnt/private-network/hyperledger/ibft-network hyperledger/besu:latest  --data-path=/mnt/private-network/hyperledger/ibft-network/Node-3/data --genesis-file=/mnt/private-network/hyperledger/ibft-network/genesis.json   --rpc-http-enabled   --rpc-http-api=ETH,NET,IBFT   --host-allowlist="*" --rpc-http-cors-origins="all"   --rpc-http-port=8545 --p2p-port=30305  --profile=ENTERPRISE  --bootnodes=$ENODE
```
#### 4. node4
```
docker run --network besu-network --rm --name node4 -p 8548:8545 -p 30306:30306 -v /mnt/d/Besu/IBFT-Network:/mnt/private-network/hyperledger/ibft-network hyperledger/besu:latest  --data-path=/mnt/private-network/hyperledger/ibft-network/Node-4/data --genesis-file=/mnt/private-network/hyperledger/ibft-network/genesis.json   --rpc-http-enabled   --rpc-http-api=ETH,NET,IBFT   --host-allowlist="*" --rpc-http-cors-origins="all"   --rpc-http-port=8545 --p2p-port=30303  --profile=ENTERPRISE  --bootnodes=$ENODE
```

