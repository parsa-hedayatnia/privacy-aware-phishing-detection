import pandas as pd

# Load the merged dataset (with labels) 
df = pd.read_csv("different_votes_with_labels.csv")

# Columns representing model predictions
pred_cols = ["rf_pred", "xgb_pred", "lgb_pred", "et_pred", "cb_pred"]

# Step 1: Calculate accuracy for each model
accuracies = {}
for model in pred_cols:
    accuracies[model] = (df[model] == df["label"]).mean()

# Step 2: Normalize accuracies to use as weights
max_accuracy = max(accuracies.values())  # To scale weights based on maximum accuracy
weights = {model: accuracies[model] / max_accuracy for model in pred_cols}

# Print the calculated weights based on accuracy
print("Model Weights (based on accuracy):")
for model, weight in weights.items():
    print(f"{model}: {weight:.4f}")

# Step 3: Hard Voting - Calculate majority vote for each row (standard mode)
df['hard_majority'] = df[pred_cols].mode(axis=1)[0]

# Step 4: Weighted Hard Voting - Calculate weighted sum for each row
def weighted_vote(row):
    vote_sum = {0: 0, 1: 0}  # Initialize vote sums for 0 and 1
    for model in pred_cols:
        vote = row[model]  # Model prediction (either 0 or 1)
        weight = weights[model]  # Model's weight based on accuracy
        vote_sum[vote] += weight  # Add weight to the corresponding vote sum
    return 1 if vote_sum[1] >= vote_sum[0] else 0

df['weighted_majority'] = df.apply(weighted_vote, axis=1)

# Step 5: Calculate Majority Accuracy for Hard Voting and Weighted Hard Voting
hard_majority_accuracy = (df['hard_majority'] == df["label"]).mean()
weighted_majority_accuracy = (df['weighted_majority'] == df["label"]).mean()

# Print the model accuracies and majority vote accuracies
print("\nModel Accuracies:")
for model, acc in accuracies.items():
    print(f"{model}: {acc:.4f}")

print(f"\nHard Majority Vote Accuracy: {hard_majority_accuracy:.4f}")
print(f"Weighted Majority Vote Accuracy: {weighted_majority_accuracy:.4f}")

# Optionally, save the updated dataset with both majority columns to a new CSV
df.to_csv("different_votes_with_majority_and_weighted.csv", index=False)



# output:
# Model Weights (based on accuracy):
# rf_pred: 1.0000
# xgb_pred: 0.4909
# lgb_pred: 0.5636
# et_pred: 0.9818
# cb_pred: 0.1091

# Model Accuracies:
# rf_pred: 0.9483
# xgb_pred: 0.4655
# lgb_pred: 0.5345
# et_pred: 0.9310
# cb_pred: 0.1034

# Hard Majority Vote Accuracy: 0.6207
# Weighted Majority Vote Accuracy: 0.9310