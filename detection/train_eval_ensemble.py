import argparse
import time
import json
import os
import joblib
import threading
import psutil
import pandas as pd
from sklearn.metrics import accuracy_score, precision_score, recall_score, f1_score, confusion_matrix
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import StandardScaler
from sklearn.compose import ColumnTransformer
from sklearn.feature_selection import SelectKBest, f_classif
from sklearn.ensemble import RandomForestClassifier, ExtraTreesClassifier, GradientBoostingClassifier, StackingClassifier
from xgboost import XGBClassifier
import lightgbm as lgb
from catboost import CatBoostClassifier
from sklearn.linear_model import LogisticRegression
import numpy as np

# ----- Utilities -----
def strip_pipeline_prefix(params, prefix="clf__"):
    if not params:
        return {}
    return {k[len(prefix):] if k.startswith(prefix) else k: v for k, v in params.items()}

def cpu_usage_during(func, *args, **kwargs):
    proc = psutil.Process()
    cpu_samples = []
    stop_flag = {"stop": False}
    def sample_cpu():
        while not stop_flag["stop"]:
            cpu_samples.append(proc.cpu_percent(interval=0.05))
    t = threading.Thread(target=sample_cpu, daemon=True)
    t.start()
    start_time = time.time()
    result = func(*args, **kwargs)
    elapsed = time.time() - start_time
    stop_flag["stop"] = True
    t.join()
    avg_cpu = sum(cpu_samples) / len(cpu_samples) if cpu_samples else 0
    mem_usage = proc.memory_info().rss / 1024**2  # MB
    return result, elapsed, mem_usage, avg_cpu

def load_data(base_path):
    print(f"\n[INFO] Loading data from {base_path}...")
    train = pd.read_csv(f"{base_path}/train.csv")
    val = pd.read_csv(f"{base_path}/val.csv")
    test = pd.read_csv(f"{base_path}/test.csv")
    num_cols = train.select_dtypes(include='number').columns.drop('label')
    X_train, y_train = train[num_cols], train['label']
    X_val, y_val = val[num_cols], val['label']
    X_test, y_test = test[num_cols], test['label']
    preproc = ColumnTransformer([('scale', StandardScaler(), num_cols)], remainder='drop')
    return X_train, y_train, X_val, y_val, X_test, y_test, preproc

def compute_metrics(y_true, y_pred):
    tn, fp, fn, tp = confusion_matrix(y_true, y_pred).ravel()
    return {
        'Accuracy': accuracy_score(y_true, y_pred),
        'Precision': precision_score(y_true, y_pred),
        'Recall': recall_score(y_true, y_pred),
        'F1': f1_score(y_true, y_pred),
        'FPR': fp / (fp + tn) if (fp + tn) else 0,
        'FNR': fn / (fn + tp) if (fn + tp) else 0
    }

def run_model(name, clf, X_train, y_train, X_test, y_test, preproc, select_k=None):
    steps = []
    if select_k:
        steps.append(('select', SelectKBest(f_classif, k=select_k)))
    steps.append(('prep', preproc))
    steps.append(('clf', clf))
    pipeline = Pipeline(steps)
    print(f"\n[INFO] Training {name}...")
    (_, train_time, mem_usage, avg_cpu) = cpu_usage_during(pipeline.fit, X_train, y_train)
    y_pred = pipeline.predict(X_test)
    metrics = compute_metrics(y_test, y_pred)
    metrics.update({
        'Model': name,
        'Train_Time_s': round(train_time, 4),
        'Mem_MB': round(mem_usage, 4),
        'CPU_pct': round(avg_cpu, 1)
    })
    joblib.dump(pipeline, f"models/{name}.pkl")
    return metrics

# ----- Main -----
def main():
    import numpy as np
    np.random.seed(42)  # For reproducibility

    parser = argparse.ArgumentParser()
    parser.add_argument('--mode', choices=['eval', 'stack'], required=True)
    parser.add_argument('--data', default='../crawling2024')
    parser.add_argument('--select_k', type=int, default=None)
    parser.add_argument('--meta', choices=['lr', 'lgb', 'rf', 'xgb', 'gb'], default='gb')
    args = parser.parse_args()

    # Ensure model directories exist
    os.makedirs("models", exist_ok=True)

    # Load data
    X_train, y_train, X_val, y_val, X_test, y_test, preproc = load_data(args.data)
    X_full = pd.concat([X_train, X_val])
    y_full = pd.concat([y_train, y_val])

    # Load best hyperparameters if available
    if os.path.exists('best_params.json'):
        with open('best_params.json', 'r') as f:
            raw_best_params = json.load(f)
    else:
        raw_best_params = {}

    def get_model(name, model_cls, extra_params=None):
        extra_params = extra_params or {}
        model_params = strip_pipeline_prefix(raw_best_params.get(name, {}))
        model_params.update(extra_params)
        return model_cls(**model_params)

    # Define base models with best parameters
    base_models = {
        'LightGBM': get_model('LightGBM', lgb.LGBMClassifier, {'verbose': -1, 'n_jobs': -1, 'random_state': 42}),
        'CatBoost': get_model('CatBoost', CatBoostClassifier, {'verbose': False, 'random_state': 42}),
        'ExtraTrees': get_model('ExtraTrees', ExtraTreesClassifier, {'n_jobs': -1, 'random_state': 42}),
        'RandomForest': get_model('RandomForest', RandomForestClassifier, {'n_jobs': -1, 'random_state': 42}),
        'XGBoost': get_model('XGBoost', XGBClassifier, {'use_label_encoder': False, 'eval_metric': 'logloss', 'verbosity': 0, 'n_jobs': -1, 'random_state': 42})
    }

    # ----------- Individual Model Evaluation and Saving -----------
    if args.mode == 'eval':
        print("\n=== Individual Model Evaluation ===")
        results = []
        for name, model in base_models.items():
            print(f"\n[INFO] Training and saving: {name}")

            eval_steps = []
            if args.select_k:
                print(f"[INFO] Selecting top {args.select_k} features for {name}")
                eval_steps.append(('select', SelectKBest(f_classif, k=args.select_k)))
            eval_steps.append(('prep', preproc))
            eval_steps.append(('clf', model))
            pipeline = Pipeline(eval_steps)

            # Train and time/cpu/mem usage
            (_, train_time, mem_usage, avg_cpu) = cpu_usage_during(pipeline.fit, X_full, y_full)
            y_pred = pipeline.predict(X_test)
            metrics = compute_metrics(y_test, y_pred)
            metrics.update({
                'Model': name,
                'Train_Time_s': round(train_time, 4),
                'Mem_MB': round(mem_usage, 4),
                'CPU_pct': round(avg_cpu, 1)
            })

            joblib.dump(pipeline, f"models/{name}.pkl")
            print(f"[MODEL SAVED] models/{name}.pkl")
            results.append(metrics)

        df = pd.DataFrame(results)
        df = df[['Model', 'Accuracy', 'Precision', 'Recall', 'F1', 'FPR', 'FNR', 'Train_Time_s', 'Mem_MB', 'CPU_pct']]
        df = df.sort_values(by='Accuracy', ascending=False)
        print("\n[RESULT] Models sorted by Accuracy:\n", df.to_string(index=False, float_format="%.4f"))
        df.to_csv("eval_results.csv", index=False)

    # ----------- Stacked Ensemble Training and Saving -----------
    elif args.mode == 'stack':
        print("\n=== Stacked Ensemble Training ===")
        meta_models = {
            'lr': LogisticRegression(max_iter=1000, n_jobs=-1, random_state=42),
            'lgb': lgb.LGBMClassifier(verbose=-1, n_jobs=-1, random_state=42),
            'rf': RandomForestClassifier(n_estimators=200, max_depth=8, n_jobs=-1, random_state=42),
            'xgb': XGBClassifier(n_estimators=200, learning_rate=0.05, max_depth=6, n_jobs=-1, verbosity=0, eval_metric='logloss', random_state=42),
            'gb': GradientBoostingClassifier(n_estimators=100, random_state=42)
        }
        meta_model = meta_models[args.meta]
        print(f"[INFO] Using meta-learner: {args.meta.upper()}")

        estimators = [(name, clf) for name, clf in base_models.items()]
        stack = StackingClassifier(
            estimators=estimators,
            final_estimator=meta_model,
            passthrough=True,
            n_jobs=-1,
            cv=5
        )

        stack_steps = []
        if args.select_k:
            print(f"[INFO] Selecting top {args.select_k} features for stacking ensemble")
            stack_steps.append(('select', SelectKBest(f_classif, k=args.select_k)))
        stack_steps.append(('prep', preproc))
        stack_steps.append(('clf', stack))
        pipe_stack = Pipeline(stack_steps)

        # Train and save ensemble
        (_, train_time, mem_usage, avg_cpu) = cpu_usage_during(pipe_stack.fit, X_full, y_full)
        y_pred = pipe_stack.predict(X_test)
        metrics = compute_metrics(y_test, y_pred)
        metrics.update({
            'Model': 'StackingEnsemble',
            'Train_Time_s': round(train_time, 4),
            'Mem_MB': round(mem_usage, 4),
            'CPU_pct': round(avg_cpu, 1)
        })
        df = pd.DataFrame([metrics])
        print("\n[RESULT] Ensemble performance:\n", df.to_string(index=False, float_format="%.4f"))

        # Save stacking ensemble pipeline
        joblib.dump(pipe_stack, "models/stacking_ensemble.pkl")
        print("[MODEL SAVED] models/stacking_ensemble.pkl")


if __name__ == '__main__':
    main()