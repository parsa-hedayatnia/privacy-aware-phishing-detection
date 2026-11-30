# Step-by-step guide

This guide walks through the full pipeline: data, features, local models, the off-chain detection layer (workers and leader), and the on-chain layer (Besu network, smart contract and vote submission). Unless stated otherwise, each command is run from the folder named in the step.

---

## 0. Prerequisites

| Tool | Used for |
|---|---|
| Python 3.10+ | feature extraction, model training, detection layer |
| Node.js 18+ and npm | Hardhat, contract deployment, vote automation |
| Docker (and Docker Compose) | Hyperledger Besu validators, Chainlens block explorer |

```bash
pip install -r requirements.txt          # from the repository root
```

---

## 1. Data

The repository already contains the splits of the four public benchmarks and the five organizational partitions in [`../data/`](../data/README.md), so steps 3–5 can be run directly. Step 2 is only needed for new URLs. Each split file (`train.csv`, `val.csv`, `test.csv`) contains:
- the raw URL in column `url_url`;
- the numeric feature columns;
- the class label in column `label` (1 = phishing, 0 = legitimate).

## 2. Feature extraction (`feature_extraction/`)

| Script | Output |
|---|---|
| `URL_feature_extra.py` | URL features (`url_*`): lengths of the URL and of its parts, entropy of the prefix and suffix, `http`/`https` occurrences, counts of special characters, digits in the domain |
| `PAGE_feature_extra.py`, `RES_feature_extra.py`, `DYN_feature_extra.py` | optional page-content (`page_*`), HTTP-response (`res_*`) and rendered-page (`dyn_*`) features; they require crawled pages |
| `get_graph_info.py`, `auto_select.py` | helper statistics used by the URL extractor (prefix/suffix split) |
| `main.py` | concatenates the per-type feature files into one feature table |
| `get_dataset.py` | builds the final dataset table from the extracted features |

The input and output paths are set at the bottom of each script (`if __name__ == "__main__":`); adapt them to your folders before running.

> **URL-only configuration.** The training scripts in step 3 use *every numeric column* of the input CSV (except `label`). To train URL-only models, keep only the URL-derived feature columns in the CSV files.

## 3. Local models (`detection/`)

Run the following from the `detection/` folder. The scripts read `<data>/train.csv`, `<data>/val.csv` and `<data>/test.csv`:
- the numeric columns are standardized;
- the final models are fitted on train + validation;
- the models are evaluated on the test split.

```bash
# 3.1 randomized hyperparameter search for RandomForest, XGBoost, LightGBM, CatBoost and ExtraTrees
#     (20 sampled configurations, 3-fold cross-validation, recall as the selection score, seed 42)
python tune_hyperparameters.py --mode tune --data ../data/crawling2024      # writes best_params.json

# 3.2 evaluate the five learners with the tuned hyperparameters
python eval_models.py --data ../data/crawling2024

# 3.3 train, evaluate and save the five learners (models/<Name>.pkl)
python train_eval_ensemble.py --mode eval --data ../data/crawling2024

# 3.4 optional: stacking ensemble used as a centralized reference (models/stacking_ensemble.pkl)
#     meta-learner: lr | lgb | rf | xgb | gb ; --select_k N keeps the N best features (ANOVA F-test)
python train_eval_ensemble.py --mode stack --data ../data/crawling2024 --meta lgb
```

Each run prints accuracy, precision, recall, F1, FPR, FNR, training time, memory and CPU use. The tuned hyperparameters used in the prototype are stored in `best_params.json`.

## 4. Detection layer (`detection/detection_layer/`)

### 4.1 Workers
Every organization runs a worker with its own model. A worker reads a feature CSV without labels (default `test_urls.csv`) and writes, per URL, the predicted label and the phishing probability. The repository includes these two inputs, both derived from the Crawling2024 test split:
- `test_urls.csv`: the test URLs without labels;
- `CSVs/test.csv`: the same rows with labels, used as ground truth by the leader.

```bash
mkdir -p results_csv
python worker.py --model ../models/RandomForest.pkl --name rf  --output results_csv/results_rf.csv
python worker.py --model ../models/XGBoost.pkl      --name xgb --output results_csv/results_xgb.csv
python worker.py --model ../models/LightGBM.pkl     --name lgb --output results_csv/results_lgb.csv
python worker.py --model ../models/ExtraTrees.pkl   --name et  --output results_csv/results_et.csv
python worker.py --model ../models/CatBoost.pkl     --name cb  --output results_csv/results_cb.csv
python worker_stack.py                               # writes stack_pred.csv and results_stack.csv
mv results_stack.csv results_csv/
```

Output columns: `url_url`, `<name>_pred`, `<name>_prob`.

### 4.2 Leader
The leader scripts (in `leader/`) read the worker outputs from `../results_csv/` and the ground truth from `../CSVs/test.csv`. They then compute the aggregation rules:

| Rule | Definition |
|---|---|
| `hard_vote` | majority of the binary votes |
| `weighted_hard_vote` | Σ wᵢ·vᵢ ≥ ½ Σ wᵢ (hard-weighted rule) |
| `soft_vote` | mean phishing probability ≥ 0.5 |
| `weighted_soft_vote` | Σ wᵢ·pᵢ / Σ wᵢ ≥ 0.5 (soft-weighted rule) |
| `stack_vote` | output of the stacking ensemble (reference) |

```bash
cd leader
python leader.py                 # 5 learners vote; stacking reported separately
python leader_row_aligned.py     # 6 voters (5 learners + stacking), row-aligned
python leader_merge_by_url.py    # same rules, worker outputs merged by URL
python check_duplicates.py       # sanity check: duplicated URLs in the test set
```

The weights `wᵢ` are set in each leader script (`weights = np.array([...])`, order: rf, xgb, lgb, et, cb). Set them to the accuracies of the organizations' models on the shared validation set. The scripts write the merged decisions and a metrics table (accuracy, precision, recall, F1). They also print each model's agreement with the final decision, which is the input of the reputation update.

### 4.3 Vote file for the contract (`contract_input/`)

```bash
cd ..                                       # detection/detection_layer/
python detect_batch.py                      # all saved models on detect_urls.csv -> detect_results.csv
cp detect_results.csv contract_input/ && cd contract_input
python check_unique.py                      # URLs on which the models disagree -> different_votes.csv
cp different_votes.csv different.csv        # input name expected by merge_labels.py
python merge_labels.py                      # adds ground-truth labels from crawling2024.csv (analysis only)
python hard_vote.py                         # majority vs. weighted majority on the contested URLs (analysis only)
```

The contract automation script expects a CSV whose first column is `url`, followed by one column per organization. Each organization column is named with that organization's account address and holds that organization's 0/1 vote. Rename the `*_pred` columns to the corresponding addresses; [`../blockchain/examples/votes_template.csv`](../blockchain/examples/votes_template.csv) shows the format.

---

## 5. Blockchain layer (`blockchain/`)

### 5.1 Besu network
1. Choose a template:
   - [`besu/ibftConfigFile.json`](../blockchain/besu/ibftConfigFile.json): IBFT 2.0, 3 s block period;
   - [`besu/qbftConfigFile.json`](../blockchain/besu/qbftConfigFile.json): QBFT, 2 s block period.

   In the template, set `"count"` to the number of validators (at least 4 for Byzantine fault tolerance) and pre-fund the organizations' accounts in `alloc`.
2. Generate the genesis file and the validator keys (see [`besu/README.md`](../blockchain/besu/README.md)):
   ```bash
   docker run --rm -v "$PWD/network:/data" hyperledger/besu:latest operator generate-blockchain-config \
     --config-file=/data/ibftConfigFile.json --to=/data/networkFiles --private-key-file-name=key
   ```
3. Start one container per validator on a shared Docker network. The first node's enode is the boot node; the commands are in `besu/README.md` and `besu/chainlens/start-network.sh`. Enable the JSON-RPC APIs `ETH,NET,IBFT` (use `QBFT` for a QBFT network).
4. Optional: start the Chainlens explorer (`besu/chainlens/docker-compose.yml`, helper scripts in the same folder) and open `http://localhost`. Screenshots of the prototype network are in [`images/`](images/).

### 5.2 Contracts and scripts
```bash
cd blockchain
npm install
cp .env.example .env          # BESU_RPC_URL and PRIVATE_KEYS (owner first, then the organizations)
npx hardhat compile
npx hardhat run scripts/deploy.js --network besu                 # writes deployment-info.json
npx hardhat run scripts/votingAutomationSingle.js --network besu # registers the voters and runs one demo round
npx hardhat run scripts/votingAutomation.js --network besu       # batch voting from a CSV file
```

- **Weights.** Weights are stored as the validation accuracy in percent times 100 (e.g., 95.60 % → 9560). Edit the `VOTERS` list in `votingAutomationSingle.js` with the organizations' addresses and weights before registering them.
- **Vote file.** `votingAutomation.js` reads `./different-new2.csv`. Copy your vote file there, or change `csvFilePath` in `main()`. For each URL, the script:
  1. checks the round status;
  2. starts a round if needed;
  3. submits the organizations' votes;
  4. resolves expired rounds;
  5. queries the decision registry (`isDomainPhishing`).
- **Hard-weighted variant.** `contracts/HardVoteWeighted.sol` contains the count-based variant (`WeightedHardVotingPhishingDetection`). To use it, change the contract name in `deploy.js` and in the automation scripts.
- **Prototypes.** The contracts in `prototypes/` are earlier versions written for Solidity 0.6.12. They are not compiled by the default Hardhat configuration.

---

## 6. Notes
- Several scripts use paths relative to the folder they are run from (for example `../models`, `../results_csv`, `../CSVs/test.csv`). Keep the folder layout or adjust the paths.
- Trained models, datasets, extracted features and run outputs are excluded from version control (see `../.gitignore`).
