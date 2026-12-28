import pandas as pd
import pandas_datareader.data as web
from datetime import datetime
import os

# Chemin des données
base_dir = "../../data/raw/"
economic_dir = os.path.join(base_dir, "economic")
os.makedirs(economic_dir, exist_ok=True)


start_date = "2024-10-08"
end_date = "2025-04-01"


fred_api_key = "b9218e19bcff7d0f141da9f66b1a11d"


series = {
    "inflation_rate": "CPIAUCNS",  # Indice des prix à la consommation
    "interest_rate": "FEDFUNDS",   # Taux des fonds fédéraux
    "unemployment_rate": "UNRATE", # Taux de chômage
    "treasury_10y": "DGS10",       # Rendement Treasury 10 ans
    "treasury_2y": "DGS2",         # Rendement Treasury 2 ans
    "usd_aud_rate": "DEXUSAL"      # Taux de change USD/AUD
}


economic_data = pd.DataFrame()
for indicator, series_id in series.items():
    print(f"Collecte des données pour {indicator} ({series_id})...")
    try:
        data = web.DataReader(series_id, "fred", start=start_date, end=end_date)
        if data.empty:
            print(f"Aucune donnée pour {series_id}")
            continue

        data = data.rename(columns={series_id: indicator})
        if economic_data.empty:
            economic_data = data
        else:
            economic_data = economic_data.join(data, how="outer")
    except Exception as e:
        print(f"Erreur pour {series_id} : {e}")

# Ajouter yield_spread_10y_2y
if "treasury_10y" in economic_data.columns and "treasury_2y" in economic_data.columns:
    economic_data["yield_spread_10y_2y"] = economic_data["treasury_10y"] - economic_data["treasury_2y"]
else:
    economic_data["yield_spread_10y_2y"] = None

# Réindexer et remplir les valeurs manquantes
economic_data = economic_data.reset_index()
economic_data = economic_data.rename(columns={"DATE": "timestamp"})
economic_data["timestamp"] = pd.to_datetime(economic_data["timestamp"]).dt.strftime('%Y-%m-%d %H:%M:%S')


economic_data.to_csv(os.path.join(economic_dir, "economic_data_oct2024_apr2025.csv"), index=False)
print(f"Sauvegardé {len(economic_data)} lignes pour EconomicData")