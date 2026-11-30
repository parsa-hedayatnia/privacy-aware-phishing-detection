import pandas as pd
import numpy as np
from sklearn.metrics import accuracy_score, precision_score, recall_score, f1_score

# 1. Define the model files and model names (update the paths if needed)
model_names = ['rf', 'xgb', 'lgb', 'et', 'cb', 'stack']
worker_files = {name: f'../results_csv/results_{name}.csv' for name in model_names}

# 2. Load all worker outputs as DataFrames
dfs = {name: pd.read_csv(path) for name, path in worker_files.items()}

# 3. Merge on url_url
merge = dfs['rf'][['url_url']].copy()
for name, df in dfs.items():
    merge[f'{name}_pred'] = df[f'{name}_pred']
    merge[f'{name}_prob'] = df[f'{name}_prob']

# 4. Load ground truth labels (assume same order as your test set or align by url_url if available)
test = pd.read_csv('../CSVs/test.csv')
if 'url_url' in test.columns:
    # align labels by url_url
    gt = test[['url_url', 'label']]
    merge = merge.merge(gt, on='url_url', how='inner')
else:
    merge['label'] = test['label']

# 5. Prepare model columns
base_model_names = [m for m in model_names if m != 'stack']  # use only base models for voting
model_pred_cols = [f'{m}_pred' for m in base_model_names]
model_prob_cols = [f'{m}_prob' for m in base_model_names]

# 6. Weights for each model (update with your actual validated accuracies)
weights = np.array([0.9346, 0.9368, 0.9410, 0.9368, 0.9424])  # order: rf, xgb, lgb, et, cb

# 7. Voting methods
# -- Hard (majority) voting
merge['hard_vote'] = (merge[model_pred_cols].sum(axis=1) >= (len(model_pred_cols) // 2 + 1)).astype(int)

# -- Weighted hard voting
merge['weighted_hard_vote'] = ((merge[model_pred_cols].values * weights).sum(axis=1) >= (weights.sum() / 2)).astype(int)

# -- Soft voting (average of probabilities)
merge['soft_vote'] = (merge[model_prob_cols].mean(axis=1) >= 0.5).astype(int)

# -- Weighted soft voting (weighted average of probabilities)
merge['weighted_soft_vote'] = ((merge[model_prob_cols].values * weights).sum(axis=1) / weights.sum() >= 0.5).astype(int)

# -- Stack as direct method (already included as stack_pred)
merge['stack_vote'] = merge['stack_pred']


# 8. Compute metrics for each method
def compute_metrics(y_true, y_pred):
    return {
        'Accuracy':  accuracy_score(y_true, y_pred),
        'Precision': precision_score(y_true, y_pred),
        'Recall':    recall_score(y_true, y_pred),
        'F1':        f1_score(y_true, y_pred)
    }

results = []
for method in ['hard_vote', 'weighted_hard_vote', 'soft_vote', 'weighted_soft_vote', 'stack_vote']:
    metrics = compute_metrics(merge['label'], merge[method])
    metrics['Method'] = method
    results.append(metrics)

# 9. Display results sorted by accuracy
df_results = pd.DataFrame(results)
df_results = df_results.sort_values(by='Accuracy', ascending=False)
print(df_results.to_string(index=False, float_format="%.4f"))

# 10. Optionally, save the merged dataframe and results
merge.to_csv('merged_leader_results.csv', index=False)
df_results.to_csv('leader_voting_metrics.csv', index=False)

