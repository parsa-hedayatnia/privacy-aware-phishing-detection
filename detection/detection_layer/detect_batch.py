import pandas as pd
import joblib
import os

# --- Step 1: Load input features ---
df = pd.read_csv('detect_urls.csv')
# You may add a print below to inspect columns:
# print(df.columns.tolist())

# --- Step 2: Load saved model pipelines ---
model_dir = '../models'

model_rf  = joblib.load(os.path.join(model_dir, 'RandomForest.pkl'))
model_xgb = joblib.load(os.path.join(model_dir, 'XGBoost.pkl'))
model_lgb = joblib.load(os.path.join(model_dir, 'LightGBM.pkl'))
model_et  = joblib.load(os.path.join(model_dir, 'ExtraTrees.pkl'))
model_cb  = joblib.load(os.path.join(model_dir, 'CatBoost.pkl'))

# Stacking ensemble
model_stack = joblib.load(os.path.join(model_dir, 'stacking_ensemble.pkl'))

# --- Step 3: Predict using each model ---
df['rf_pred']  = model_rf.predict(df)
df['xgb_pred'] = model_xgb.predict(df)
df['lgb_pred'] = model_lgb.predict(df)
df['et_pred']  = model_et.predict(df)
df['cb_pred']  = model_cb.predict(df)

# --- Step 4: Predict using stacking ensemble ---
df['stack_pred'] = model_stack.predict(df)

# --- Step 5: Save results ---
# Assuming the column containing URLs is named 'url_url'
output_cols = ['url_url', 'rf_pred', 'xgb_pred', 'lgb_pred', 'et_pred', 'cb_pred', 'stack_pred']
# If your URLs are in a different column, change 'url_url' accordingly.

df_out = df[output_cols]
df_out.to_csv('detect_results.csv', index=False)
print('Detection finished. Results saved in detect_results.csv')

