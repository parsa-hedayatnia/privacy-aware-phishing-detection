import argparse
import time
import json
import pandas as pd
import psutil
from sklearn.preprocessing import StandardScaler
from sklearn.compose import ColumnTransformer
from sklearn.pipeline import Pipeline
from sklearn.metrics import accuracy_score, recall_score, f1_score, confusion_matrix
from sklearn.model_selection import RandomizedSearchCV
import scipy.stats as stats

# ML algorithms
from sklearn.ensemble import RandomForestClassifier, ExtraTreesClassifier
from xgboost import XGBClassifier
import lightgbm as lgb
from catboost import CatBoostClassifier


def load_data(base_path='../crawling2024'):
    train = pd.read_csv(f"{base_path}/train.csv")
    val = pd.read_csv(f"{base_path}/val.csv")
    test = pd.read_csv(f"{base_path}/test.csv")
    num_cols = train.select_dtypes(include='number').columns.drop('label')
    X_train, y_train = train[num_cols], train['label']
    X_val, y_val = val[num_cols], val['label']
    X_test, y_test = test[num_cols], test['label']
    preproc = ColumnTransformer([('scale', StandardScaler(), num_cols)], remainder='drop')
    return X_train, y_train, X_val, y_val, X_test, y_test, preproc


def metrics_for(y_true, y_pred):
    tn, fp, fn, tp = confusion_matrix(y_true, y_pred).ravel()
    return {
        'Accuracy': accuracy_score(y_true, y_pred),
        'Recall': recall_score(y_true, y_pred),
        'F1': f1_score(y_true, y_pred),
        'TP': tp, 'FP': fp, 'TN': tn, 'FN': fn
    }


def tune_model(name, base_clf, X, y, preproc, n_iter=20, cv=3):
    pipe = Pipeline([('prep', preproc), ('clf', base_clf)])
    search = RandomizedSearchCV(
        pipe,
        grid[name],
        n_iter=n_iter,
        cv=cv,
        scoring='recall',
        n_jobs=-1,
        verbose=1,
        random_state=42
    )
    search.fit(X, y)
    return search.best_params_, search.best_estimator_


def run_model(name, pipeline, X_train, y_train, X_test, y_test):
    proc = psutil.Process()
    mem0 = proc.memory_info().rss
    cpu0 = proc.cpu_percent(interval=None)
    t0 = time.time()
    pipeline.fit(X_train, y_train)
    t1 = time.time() - t0
    mem1 = proc.memory_info().rss
    cpu1 = proc.cpu_percent(interval=None)

    y_pred = pipeline.predict(X_test)
    m = metrics_for(y_test, y_pred)
    return {
        'Model': name,
        'Accuracy': round(m['Accuracy'], 4),
        'Recall': round(m['Recall'], 4),
        'F1': round(m['F1'], 4),
        'Train_Time_s': round(t1, 4),
        'Mem_MB': round((mem1 - mem0) / 1024**2, 4),
        'CPU_pct': round(cpu1 - cpu0, 4)
    }

# Hyperparameter grids
grid = {
    'RandomForest': {
        'clf__n_estimators': stats.randint(100, 600),
        'clf__max_depth': stats.randint(5, 50),
        'clf__max_features': ['sqrt', 'log2']
    },
    'XGBoost': {
        'clf__n_estimators': stats.randint(100, 600),
        'clf__max_depth': stats.randint(3, 20),
        'clf__learning_rate': stats.uniform(0.01, 0.3)
    },
    'LightGBM': {
        'clf__n_estimators': stats.randint(100, 600),
        'clf__num_leaves': stats.randint(20, 150),
        'clf__learning_rate': stats.uniform(0.01, 0.3)
    },
    'CatBoost': {
        'clf__iterations': stats.randint(100, 600),
        'clf__depth': stats.randint(3, 10),
        'clf__learning_rate': stats.uniform(0.01, 0.3)
    },
    'ExtraTrees': {
        'clf__n_estimators': stats.randint(100, 600),
        'clf__max_depth': stats.randint(5, 50),
        'clf__max_features': ['sqrt', 'log2']
    }
}

# File to store best parameters
PARAM_FILE = 'best_params.json'

def main():
    parser = argparse.ArgumentParser(description='Phishing detection pipeline')
    parser.add_argument('--mode', choices=['tune', 'eval', 'all'], default='all',
                        help='tune: hyperparameter search; eval: evaluate with fixed params; all: both')
    parser.add_argument('--model', choices=list(grid.keys()), default=None,
                        help='Model name (required for tune/eval modes)')
    parser.add_argument('--data', default='../crawling2024', help='Path to dataset')
    args = parser.parse_args()

    X_train, y_train, X_val, y_val, X_test, y_test, preproc = load_data(args.data)
    X_full = pd.concat([X_train, X_val])
    y_full = pd.concat([y_train, y_val])

    base_clfs = {
        'RandomForest': RandomForestClassifier(n_jobs=-1),
        'XGBoost': XGBClassifier(use_label_encoder=False, eval_metric='logloss'),
        'LightGBM': lgb.LGBMClassifier(),
        'CatBoost': CatBoostClassifier(verbose=False),
        'ExtraTrees': ExtraTreesClassifier(n_jobs=-1)
    }

    # Load existing best params if available
    try:
        with open(PARAM_FILE, 'r') as f:
            fixed_params = json.load(f)
    except FileNotFoundError:
        fixed_params = {}

    results = []

    # Hyperparameter Tuning
    if args.mode in ('tune', 'all'):
        models_to_tune = [args.model] if args.mode == 'tune' else list(grid.keys())
        if args.mode == 'tune':
            # If a specific model was given, tune only it; otherwise tune all
            models_to_tune = [args.model] if args.model else list(grid.keys())
        else:
            models_to_tune = list(grid.keys())
        print("=== Hyperparameter Tuning ===")
        best_params = {}
        for name in models_to_tune:
            print(f"Tuning {name}...")
            params, _ = tune_model(name, base_clfs[name], X_full, y_full, preproc)
            print(f"Best params for {name}: {params}\n")
            best_params[name] = params
        # Save tuned parameters
        with open(PARAM_FILE, 'w') as f:
            json.dump(best_params, f, indent=2)
        if args.mode == 'tune':
            return  # exit after tuning

    # Evaluation with fixed hyperparameters
    if args.mode in ('eval', 'all'):
        print("=== Evaluation with Fixed Hyperparameters ===")
        for name, clf in base_clfs.items():
            # apply tuned params if available
            if name in fixed_params:
                tuned = fixed_params[name]
                param_dict = {k.replace('clf__', ''): v for k, v in tuned.items()}
                clf.set_params(**param_dict)
                print(f"Using fixed params for {name}: {param_dict}")
            pipeline = Pipeline([('prep', preproc), ('clf', clf)])
            res = run_model(name, pipeline, X_full, y_full, X_test, y_test)
            results.append(res)
        df = pd.DataFrame(results).sort_values(by='Recall', ascending=False)
        print(df)

if __name__ == '__main__':
    main()



# python tuneHyperParams.py --mode tune