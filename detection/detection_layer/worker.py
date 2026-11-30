# worker_{model}.py
import pandas as pd
import joblib
import argparse

parser = argparse.ArgumentParser()
parser.add_argument('--input', default='test_urls.csv')
parser.add_argument('--model', required=True)  # E.g., models/RandomForest.pkl
parser.add_argument('--output', required=True) # E.g., results_rf.csv
parser.add_argument('--url_col', default='url_url')
parser.add_argument('--name', default=None,
                    help='column prefix, e.g. lgb, xgb, rf, et, cb (default: model file name)')
args = parser.parse_args()

df = pd.read_csv(args.input)
clf = joblib.load(args.model)
df['pred_label'] = clf.predict(df)
if hasattr(clf, 'predict_proba'):
    df['pred_prob'] = clf.predict_proba(df)[:,1]
else:
    df['pred_prob'] = df['pred_label']

prefix = args.name or args.model.split("/")[-1].replace(".pkl","").lower()
df_out = pd.DataFrame({
    args.url_col: df[args.url_col],
    f'{prefix}_pred': df['pred_label'],
    f'{prefix}_prob': df['pred_prob']
})

df_out.to_csv(args.output, index=False)
print(f"{args.model} inference saved to {args.output}")
