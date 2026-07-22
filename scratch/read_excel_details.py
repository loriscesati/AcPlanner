import pandas as pd

file_path = r"C:\Users\loris\Downloads\Giugno.xlsx"
df = pd.read_excel(file_path)

# Let's inspect unique non-null values of Testo37 (due date) and other columns to see what date format they have.
print("Unique due dates (Testo37):")
print(df['Testo37'].dropna().unique()[:10])

# Let's inspect some sample rows for the tasks.
print("\nSample rows of Testo16, Testo43 (W_j), Testo37 (Due_Date):")
for idx, row in df.dropna(subset=['Testo16']).iterrows():
    print(f"ID_Task: {row['Testo16']} | W_j: {row['Testo43']} | Due_Date: {row['Testo37']}")
