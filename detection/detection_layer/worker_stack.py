import pandas as pd
import joblib
import argparse
import os

def main():
    parser = argparse.ArgumentParser(description="Worker: Stack Ensemble Model")
    parser.add_argument('--input', type=str, default='test_urls.csv', help='Input CSV file with features')
    parser.add_argument('--model', type=str, default='../models/stacking_ensemble.pkl', help='Path to stack ensemble pipeline')
    parser.add_argument('--output', type=str, default='stack_pred.csv', help='Output CSV file for stack predictions')
    args = parser.parse_args()

    # Check if input exists
    if not os.path.exists(args.input):
        print(f"[ERROR] Input file {args.input} not found.")
        return
    if not os.path.exists(args.model):
        print(f"[ERROR] Model file {args.model} not found.")
        return

    # Load input features (must match training columns, except label)
    df = pd.read_csv(args.input)
    # Optionally: remove label column if present
    if 'label' in df.columns:
        df = df.drop('label', axis=1)

    # Load trained stacking ensemble pipeline
    pipe_stack = joblib.load(args.model)

    # Make predictions (this will internally preprocess and use base models)
    preds = pipe_stack.predict(df)
    probs = None
    try:
        probs = pipe_stack.predict_proba(df)
    except AttributeError:
        pass  # Some meta-learners may not support proba

    # Save predictions to output CSV
    df_out = df.copy()
    df_out['stack_pred'] = preds
    if probs is not None:
        # If binary classification, probs is Nx2: [prob_0, prob_1]
        df_out['stack_prob'] = probs[:, 1]  # Adjust column name if needed

    # Save
    df_out.to_csv(args.output, index=False)
    print(f"[INFO] Stacking ensemble predictions saved to {args.output}")


    df = pd.read_csv('stack_pred.csv')
    df_out = df[['url_url', 'stack_pred', 'stack_prob']]
    df_out.to_csv('results_stack.csv', index=False)


if __name__ == "__main__":
    main()
