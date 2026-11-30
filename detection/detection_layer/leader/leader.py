import pandas as pd
import numpy as np
from sklearn.metrics import accuracy_score, precision_score, recall_score, f1_score

# 1. Only base model names (no stack)
base_model_names = ['rf', 'xgb', 'lgb', 'et', 'cb']
worker_files = {name: f'../results_csv/results_{name}.csv' for name in base_model_names + ['stack']}

# 2. Load test/ground truth
test = pd.read_csv('../CSVs/test.csv')
label = test['label'].values
urls  = test['url_url'].values

# 3. Load ONLY base models' predictions and probs (not stack)
preds = {}
probs = {}

for name in base_model_names:
    df = pd.read_csv(worker_files[name])
    preds[name] = df[f"{name}_pred"].values
    probs[name] = df[f"{name}_prob"].values

# OPTIONAL: load stack for reference/reporting (not for voting)
df_stack = pd.read_csv(worker_files["stack"])
stack_pred = df_stack["stack_pred"].values

# 4. Build row-aligned DataFrame
merge = pd.DataFrame({'url_url': urls, 'label': label})
for name in base_model_names:
    merge[f"{name}_pred"] = preds[name]
    merge[f"{name}_prob"] = probs[name]
merge["stack_pred"] = stack_pred  # not included in voting, only for report

# 5. Voting columns (based on 5 models)
model_pred_cols = [f"{n}_pred" for n in base_model_names]
model_prob_cols = [f"{n}_prob" for n in base_model_names]
weights = np.array([0.9346, 0.9368, 0.9410, 0.9368, 0.9424])  # Match order!

merge['hard_vote'] = (merge[model_pred_cols].sum(axis=1) >= 3).astype(int)
merge['weighted_hard_vote'] = ((merge[model_pred_cols].values * weights).sum(axis=1) >= (weights.sum()/2)).astype(int)
merge['soft_vote'] = (merge[model_prob_cols].mean(axis=1) >= 0.5).astype(int)
merge['weighted_soft_vote'] = ((merge[model_prob_cols].values * weights).sum(axis=1)/weights.sum() >= 0.5).astype(int)

# Stack only for reporting
merge['stack_vote'] = merge['stack_pred']

# 6. Metrics (for ensemble and stack separately)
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
print('\n=== Voting Method Metrics (excluding stack model from aggregation) ===')
print(df_results[['Method','Accuracy','Precision','Recall','F1']]
      .sort_values("Accuracy",ascending=False)
      .to_string(index=False,float_format="%.4f"))

merge.to_csv('row_aligned_merged_results_no_stack.csv', index=False)
df_results.to_csv('row_aligned_leader_voting_metrics_no_stack.csv',index=False)

# 7. Bias/agreement for base models (to, e.g., weighted_soft_vote)
final_vote_col = 'weighted_hard_vote'  # Pick your desired final vote

print(f"\n=== Agreement (Bias) of Each Base Model with Final Voting Result: {final_vote_col} ===")
total = len(merge)
for name in base_model_names:
    n_agree = (merge[f"{name}_pred"] == merge[final_vote_col]).sum()
    pct = n_agree * 100.0 / total
    print(f"{name:7s} vs {final_vote_col:20s}: {pct:6.2f}%   ({n_agree}/{total})")

# (Optional) Bias for stack (for info)
n_agree_stack = (merge["stack_pred"] == merge[final_vote_col]).sum()
pct_stack = n_agree_stack * 100.0 / total
print(f"\n[Ref] stack_pred vs {final_vote_col}: {pct_stack:6.2f}%   ({n_agree_stack}/{total})")
