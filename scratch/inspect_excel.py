import pandas as pd
import numpy as np

file_path = r"C:\Users\loris\Downloads\Giugno.xlsx"
df = pd.read_excel(file_path)

print("Columns:")
print(df.columns.tolist())
print("\nFirst 5 rows:")
print(df.head(5))

# Identify mapping keys:
# 'Testo16' or 'ID Task' -> ID_Task
# 'Testo43' or 'Ore WJ' -> W_j

id_col = None
for col in ['Testo16', 'ID Task', 'ID_Task']:
    if col in df.columns:
        id_col = col
        break

wj_col = None
for col in ['Testo43', 'Ore WJ', 'W_j']:
    if col in df.columns:
        wj_col = col
        break

print(f"\nID column detected: {id_col}")
print(f"W_j column detected: {wj_col}")

if id_col and wj_col:
    # Remove empty/NaN rows
    df_clean = df.dropna(subset=[id_col])
    print(f"Number of clean tasks: {len(df_clean)}")
    
    # Convert W_j to numeric, divide by 60 for hours if it matches the conversion logic
    df_clean = df_clean.copy()
    df_clean[wj_col] = pd.to_numeric(df_clean[wj_col], errors='coerce').fillna(0.0)
    
    max_row = df_clean.loc[df_clean[wj_col].idxmax()]
    print(f"Max W_j raw value: {max_row[wj_col]} for task {max_row[id_col]}")
    print(f"Max W_j in hours: {max_row[wj_col] / 60.0} hours")
