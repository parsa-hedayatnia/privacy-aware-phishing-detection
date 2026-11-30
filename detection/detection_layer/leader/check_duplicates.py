import pandas as pd

test = pd.read_csv('../CSVs/test.csv')
dups = test[test['url_url'].duplicated(keep=False)]
print("Duplicated URLs in test.csv:")
print(dups[['url_url']])
print("Count of duplicated URLs:", dups['url_url'].nunique())