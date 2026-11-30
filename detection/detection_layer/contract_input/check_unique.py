import pandas as pd



# Load the CSV file
df = pd.read_csv("detect_results.csv", sep=",")  # change sep="," if it's comma-separated

# Print the column names
print(df.columns)


# Select only the prediction columns (skip the url column)
pred_cols = ["rf_pred", "xgb_pred", "lgb_pred", "et_pred", "cb_pred", "stack_pred"]

# Filter rows where not all values are the same
different_votes = df[df[pred_cols].nunique(axis=1) > 1]

# Show the result
print(different_votes)

# Optionally, save to a new CSV
different_votes.to_csv("different_votes.csv", index=False)
