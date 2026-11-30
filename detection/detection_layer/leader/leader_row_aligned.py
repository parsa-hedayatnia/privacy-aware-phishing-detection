import pandas as pd
import numpy as np
from sklearn.metrics import accuracy_score, precision_score, recall_score, f1_score

# Paths
test_file      = '../CSVs/test.csv'
worker_files   = {
    'rf'   : '../results_csv/results_rf.csv',
    'xgb'  : '../results_csv/results_xgb.csv',
    'lgb'  : '../results_csv/results_lgb.csv',
    'et'   : '../results_csv/results_et.csv',
    'cb'   : '../results_csv/results_cb.csv',
    'stack': '../results_csv/results_stack.csv'
}

# Step 1: Load the reference order and ground truth
test = pd.read_csv(test_file)
print(f'[INFO] Loaded test set with {len(test)} rows')
urls  = test['url_url'].values
label = test['label'].values

# Step 2: Load worker predictions (by ROW ORDER—not URL)
preds = {}
probs = {}

for name, path in worker_files.items():
    df = pd.read_csv(path)
    assert len(df) == len(test), f"{name}: row count mismatch!"
    # Find prediction and prob columns
    pred_col = f'{name}_pred'
    prob_col = [c for c in df.columns if c.startswith(f'{name}_prob') or c == f'{name}_prob']
    if not prob_col:
        prob_col = [c for c in df.columns if 'prob' in c and df[c].max() <= 1.0]  # fallback: first probabilistic column
    prob_col = prob_col[0]
    preds[name] = df[pred_col].values
    probs[name] = df[prob_col].values

print("[INFO] All worker predictions loaded in row order.")

# Step 3: Create final table
merge = pd.DataFrame({'url_url': urls, 'label': label})
for name in worker_files.keys():
    merge[f'{name}_pred'] = preds[name]
    merge[f'{name}_prob'] = probs[name]

model_names = list(worker_files.keys())
model_pred_cols = [f"{n}_pred" for n in model_names]
model_prob_cols = [f"{n}_prob" for n in model_names]
weights = np.array([0.9346, 0.9368, 0.9410, 0.9368, 0.9424, 0.9452])  # update with your values

# Step 4: Vote
merge['hard_vote']           = (merge[model_pred_cols].sum(axis=1) >= 4).astype(int)
merge['weighted_hard_vote']  = ((merge[model_pred_cols].values * weights).sum(axis=1) >= (weights.sum()/2)).astype(int)
merge['soft_vote']           = (merge[model_prob_cols].mean(axis=1) >= 0.5).astype(int)
merge['weighted_soft_vote']  = ((merge[model_prob_cols].values * weights).sum(axis=1)/weights.sum() >= 0.5).astype(int)
merge['stack_vote']          = merge['stack_pred']


# You can choose which voting result is "final"
# For example:
final_vote_col = 'weighted_hard_vote'  # or 'hard_vote', 'stack_vote', etc

def compute_metrics(y_true, y_pred):
    return {
        'Accuracy':  accuracy_score(y_true, y_pred),
        'Precision': precision_score(y_true, y_pred),
        'Recall':    recall_score(y_true, y_pred),
        'F1':        f1_score(y_true, y_pred)
    }

methods = ['hard_vote','weighted_hard_vote','soft_vote','weighted_soft_vote','stack_vote']
results = []
for method in methods:
    metrics = compute_metrics(merge['label'], merge[method])
    metrics['Method'] = method
    results.append(metrics)

df_results = pd.DataFrame(results)
print('\n=== Voting Method Metrics (row-aligned, no merge) ===')
print(df_results[['Method','Accuracy','Precision','Recall','F1']]
      .sort_values("Accuracy",ascending=False)
      .to_string(index=False,float_format="%.4f"))

merge.to_csv('row_aligned_merged_results.csv', index=False)
df_results.to_csv('row_aligned_leader_voting_metrics.csv',index=False)


# ----- AGREEMENT (BIAS) ANALYSIS -----

print(f"\n=== Agreement (Bias) of Each Model with Final Voting Result: {final_vote_col} ===")

total = len(merge)
for name in model_names:
    n_agree = (merge[f"{name}_pred"] == merge[final_vote_col]).sum()
    pct = n_agree * 100.0 / total
    print(f"{name:7s} vs {final_vote_col:20s}: {pct:6.2f}%   ({n_agree}/{total})")