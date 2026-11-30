# Data

This folder contains the data used in the paper: the train/validation/test splits of the four public benchmarks and the five organizational partitions. All files are CSV with one URL per row.

## Source datasets

| Folder | Dataset | URLs | Phishing | Legitimate | Original publication |
|---|---|---:|---:|---:|---|
| `ebbu2017/` | Ebbu2017 | 73,575 | 37,175 | 36,400 | Sahingoz et al., *Expert Systems with Applications*, 117, 2019 |
| `urls-26k/` | URLs-26k | 52,000 | 26,000 | 26,000 | Bustio-Martínez et al., *Information Sciences*, 603, 2022 |
| `guchiopara/` | Guchiopara | 45,373 | 22,687 | 22,686 | Opara et al., *Expert Systems with Applications*, 236, 2024 |
| `crawling2024/` | Crawling2024 | 50,000 | 25,000 | 25,000 | Xie et al., *Computer Networks*, 263, 2025 |
| | **Combined** | **220,948** | **110,862** | **110,086** | |

Each dataset is split 80 % / 10 % / 10 % into `train.csv`, `val.csv` and `test.csv`. Please cite the original publications when using these datasets.

## Organizational partitions (`partitions/`)

`fold_1.csv` ... `fold_5.csv` are the local datasets N1-N5 of the five organizations. They are disjoint subsets of the combined corpus:
- each contains 44,189 URLs (`fold_1.csv` has one extra row), of which 22,172 are phishing;
- each has approximately the same source composition as the corpus.

## Columns

| Column | Meaning |
|---|---|
| `url_url` | raw URL |
| `url_*` | URL features from `feature_extraction/URL_feature_extra.py` (lengths, entropy, protocol tokens, special characters, digits in the domain) |
| `page_*`, `res_*`, `dyn_*` | page-content, HTTP-response and rendered-page features, where available |
| `label` | 1 = phishing, 0 = legitimate |
| `source`, `orig_split`, `row_id`, `_row_num0`, `_row_hash` | (partitions only) source dataset, original split of the URL and row identifiers |

The training scripts use every numeric column except `label`. To train URL-only models, keep only the `url_*` feature columns.
