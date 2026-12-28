import pandas as pd

df = pd.read_csv("../../data/raw/events/events_oct2024_apr2025.csv")
print("Tickers présents dans le CSV :", df["ticker"].unique())
print("\nNombre de lignes par ticker :")
print(df["ticker"].value_counts())
print("\nNombre de lignes par source :")
print(df["source"].value_counts())