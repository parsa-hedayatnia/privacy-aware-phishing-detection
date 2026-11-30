import argparse
import time
import json
import pandas as pd
import psutil
from sklearn.preprocessing import StandardScaler
from sklearn.compose import ColumnTransformer
from sklearn.pipeline import Pipeline
from sklearn.metrics import (
    accuracy_score, precision_score, recall_score, f1_score, confusion_matrix
)
from sklearn.ensemble import RandomForestClassifier, ExtraTreesClassifier
from xgboost import XGBClassifier
import lightgbm as lgb
from catboost import CatBoostClassifier

# Where we persist your hyperparameters from tuning
PARAM_FILE = 'best_params.json'

def load_data(base_path='../crawling2024'):
    train = pd.read_csv(f"{base_path}/train.csv")
    val   = pd.read_csv(f"{base_path}/val.csv")
    test  = pd.read_csv(f"{base_path}/test.csv")
    num_cols = train.select_dtypes(include='number').columns.drop('label')
    X_train, y_train = train[num_cols], train['label']
    X_val,   y_val   = val[num_cols],   val['label']
    X_test,  y_test  = test[num_cols],  test['label']
    preproc = ColumnTransformer(
        [('scale', StandardScaler(), num_cols)],
        remainder='drop'
    )
    return X_train, y_train, X_val, y_val, X_test, y_test, preproc

def compute_metrics(y_true, y_pred):
    tn, fp, fn, tp = confusion_matrix(y_true, y_pred).ravel()
    accuracy  = accuracy_score(y_true, y_pred)
    precision = precision_score(y_true, y_pred)
    recall    = recall_score(y_true, y_pred)
    f1        = f1_score(y_true, y_pred)
    fpr       = fp / (fp + tn) if (fp + tn) else 0.0
    fnr       = fn / (fn + tp) if (fn + tp) else 0.0
    return {
        'Accuracy':  accuracy,
        'Precision': precision,
        'Recall':    recall,
        'F1':        f1,
        'FPR':       fpr,
        'FNR':       fnr
    }

def run_evaluation(name, pipeline, X_train, y_train, X_test, y_test):
    proc = psutil.Process()
    mem0 = proc.memory_info().rss
    cpu0 = proc.cpu_percent(interval=None)
    t0   = time.time()

    pipeline.fit(X_train, y_train)
    y_pred = pipeline.predict(X_test)

    t1   = time.time() - t0
    mem1 = proc.memory_info().rss
    cpu1 = proc.cpu_percent(interval=None)

    m = compute_metrics(y_test, y_pred)
    return {
        'Model':        name,
        'Accuracy':     round(m['Accuracy'], 4),
        'Precision':    round(m['Precision'], 4),
        'Recall':       round(m['Recall'], 4),
        'F1':           round(m['F1'], 4),
        'FPR':          round(m['FPR'], 4),
        'FNR':          round(m['FNR'], 4),
        'Train_Time_s': round(t1, 4),
        'Mem_MB':       round((mem1 - mem0) / 1024**2, 4),
        'CPU_pct':      round(cpu1 - cpu0, 4)
    }

def main():
    parser = argparse.ArgumentParser(description='Evaluate phishing models with fixed hyperparameters')
    parser.add_argument('--data', default='../crawling2024', help='Path to dataset')
    args = parser.parse_args()

    # Load and combine train+val for a final fit
    X_train, y_train, X_val, y_val, X_test, y_test, preproc = load_data(args.data)
    X_full = pd.concat([X_train, X_val], ignore_index=True)
    y_full = pd.concat([y_train, y_val], ignore_index=True)

    # Define your models
    models = {
        'RandomForest': RandomForestClassifier(n_jobs=-1),
        'XGBoost':      XGBClassifier(use_label_encoder=False, eval_metric='logloss'),
        'LightGBM':     lgb.LGBMClassifier(),
        'CatBoost':     CatBoostClassifier(verbose=False),
        'ExtraTrees':   ExtraTreesClassifier(n_jobs=-1)
    }

    # Load tuned parameters
    try:
        with open(PARAM_FILE, 'r') as f:
            fixed_params = json.load(f)
    except FileNotFoundError:
        raise RuntimeError(f"No parameter file '{PARAM_FILE}' found. Run tuning first.")

    results = []
    for name, clf in models.items():
        if name in fixed_params:
            # strip 'clf__' prefix and set them
            param_dict = {k.replace('clf__',''): v
                          for k, v in fixed_params[name].items()}
            clf.set_params(**param_dict)
            print(f"{name} ← fixed params: {param_dict}")
        else:
            print(f"{name} → no saved params; using defaults.")

        pipe = Pipeline([('prep', preproc), ('clf', clf)])
        res  = run_evaluation(name, pipe, X_full, y_full, X_test, y_test)
        results.append(res)

    # Summarize & sort by Accuracy
    df = pd.DataFrame(results).sort_values('Accuracy', ascending=False).reset_index(drop=True)
    print(df)

if __name__ == '__main__':
    main()
