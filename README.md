# Privacy-Aware Decentralized Phishing Detection with Blockchain and Machine Learning

Companion code for the paper **"A Privacy-Aware Decentralized Architecture for Phishing Detection Using Blockchain and Machine Learning"**.

Independent organizations train their own URL classifiers on private data, a per-round committee classifies submitted URLs, and the votes are aggregated with accuracy weights. A smart contract on a permissioned **Hyperledger Besu** network records every vote, its weight and the final decision.

```
customers -> URLs pool -> committee (workers + leader) -> weighted voting -> smart contract -> BFT ledger (IBFT 2.0 / QBFT)
```

## Repository structure

```
privacy-aware-phishing-detection/
├── README.md                      this file
├── requirements.txt               Python dependencies
├── docs/
│   ├── GUIDE.md                   step-by-step guide (data -> models -> detection layer -> blockchain)
│   └── images/                    block-explorer screenshots of the prototype network
├── data/                          datasets used in the paper (see data/README.md)
│   ├── crawling2024/ ebbu2017/ guchiopara/ urls-26k/    train / val / test splits
│   └── partitions/                local datasets of the five organizations (fold_1 ... fold_5)
├── feature_extraction/            feature extractors (URL; optional page / response / dynamic)
├── detection/                     off-chain detection layer
│   ├── tune_hyperparameters.py    randomized hyperparameter search (5 learners)
│   ├── eval_models.py             evaluation with the tuned hyperparameters
│   ├── train_eval_ensemble.py     train/save the 5 learners and an optional stacking ensemble
│   ├── best_params.json           tuned hyperparameters
│   └── detection_layer/
│       ├── worker.py              worker: one model -> label + phishing probability per URL
│       ├── worker_stack.py        worker for the stacking ensemble
│       ├── detect_batch.py        run all saved models on a batch of URLs
│       ├── leader/                leader: aggregation rules and agreement analysis
│       └── contract_input/        build the vote CSV that is submitted to the contract
└── blockchain/                    on-chain layer (Hardhat project)
    ├── contracts/                 SoftVoteWeighted.sol (WeightedPhishingDetection), HardVoteWeighted.sol
    ├── prototypes/                earlier contracts (Solidity 0.6.12, not compiled by default)
    ├── scripts/                   deploy.js, votingAutomation.js, votingAutomationSingle.js
    ├── examples/                  vote CSV template
    ├── besu/                      Besu network templates, node commands and Chainlens explorer
    ├── hardhat.config.js
    ├── package.json
    └── .env.example
```

## Components

| Paper element | Code |
|---|---|
| Local feature extraction (off-chain) | `feature_extraction/` |
| Local model training and selection (off-chain) | `detection/tune_hyperparameters.py`, `detection/eval_models.py`, `detection/train_eval_ensemble.py` |
| Workers and leader of the detection layer (off-chain) | `detection/detection_layer/` |
| Soft-weighted rule (weighted mean of phishing probabilities) | `detection/detection_layer/leader/` |
| Hard-weighted rule (weighted binary votes) | leader scripts (off-chain) and `blockchain/contracts/SoftVoteWeighted.sol` (on-chain) |
| Count-based on-chain variant | `blockchain/contracts/HardVoteWeighted.sol` |
| Permissioned BFT network (IBFT 2.0 / QBFT) | `blockchain/besu/` |
| Deployment and vote submission | `blockchain/scripts/` |

## Quick start

```bash
# 1) Python environment
python -m venv .venv && source .venv/bin/activate        # Windows: .venv\Scripts\activate
pip install -r requirements.txt

# 2) Train the learners (data layout: see data/README.md)
cd detection
python tune_hyperparameters.py --mode tune --data ../data/crawling2024
python train_eval_ensemble.py --mode eval  --data ../data/crawling2024
python train_eval_ensemble.py --mode stack --data ../data/crawling2024 --meta lgb

# 3) Detection layer: workers, then leader
cd detection_layer
mkdir -p results_csv
python worker.py --model ../models/LightGBM.pkl --name lgb --output results_csv/results_lgb.csv   # repeat for rf, xgb, et, cb
cd leader && python leader.py

# 4) On-chain layer (Besu network running; see docs/GUIDE.md)
cd ../../../blockchain
npm install
cp .env.example .env                                       # set RPC URL and account keys
npx hardhat compile
npx hardhat run scripts/deploy.js --network besu
npx hardhat run scripts/votingAutomation.js --network besu
```

The full procedure, including the Besu network set-up, is described in [`docs/GUIDE.md`](docs/GUIDE.md).

## Data

The `data/` folder contains:
- the train / validation / test splits of the four public benchmarks (Ebbu2017, URLs-26k, Guchiopara, Crawling2024), with their extracted features;
- the five organizational partitions used in the paper.

Sources, sizes and column descriptions are in [`data/README.md`](data/README.md); please also cite the original dataset publications. Trained models (`*.pkl`) are not included because some exceed GitHub's file-size limit; they are regenerated by the scripts in `detection/` (step 3 of the guide). Run outputs are excluded as well (see `.gitignore`).

## Citation

If you use this code, please cite the paper:

```bibtex
@article{privacyaware_phishing_blockchain,
  title   = {A Privacy-Aware Decentralized Architecture for Phishing Detection Using Blockchain and Machine Learning},
  author  = {},
  journal = {},
  year    = {}
}
```
