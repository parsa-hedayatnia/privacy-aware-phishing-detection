import pandas as pd

# Load both CSVs
different_votes = pd.read_csv("different.csv")
original = pd.read_csv("crawling2024.csv")

# Merge on the URL column
# In your different_votes file it's called "url_url", in crawling2024 it's "url"
merged = different_votes.merge(original, left_on="url_url", right_on="url", how="left")

# Drop duplicate 'url' column from original if you only want one
merged = merged.drop(columns=["url"])

# Save the updated different_votes with labels
merged.to_csv("different_votes_with_labels.csv", index=False)

print(merged.head())
