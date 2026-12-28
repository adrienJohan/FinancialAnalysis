# Financial Analysis

Financial Analysis is a data platform for exploring relationships between market prices, exchange rates, economic indicators, and financial news. It combines raw historical datasets, a relational database, SQL-based analytical models, a Python/FastAPI service, and a React dashboard.

The project is primarily an **analysis project**: the `database/` directory contains the data model, derived analytical tables, materialized views, and SQL routines used to calculate market behavior. The data pipeline is designed to answer questions such as:

- How volatile is each stock or cryptocurrency?
- How do asset returns change around economic releases?
- Which assets show unusual price or volume movements?
- Is there evidence of a relationship between economic variables and market returns?
- How do market prices, forex rates, and news evolve over time?

## Project Scope

The repository covers financial data from stocks, cryptocurrencies, and forex instruments over the January-April 2025 period, along with economic indicators and financial news.

### Market assets

- **Stocks:** AAPL, MSFT, NVDA, TSLA, GME
- **Cryptocurrencies:** BTC, ETH, ADA, DOGE, XRP
- **Forex and commodities:** EUR/USD, USD/JPY, USD/CHF, and gold futures (GC=F)

The economic dataset includes inflation, interest rates, unemployment, 10-year and 2-year Treasury yields, USD/AUD, and the 10Y-2Y yield spread.

## Data architecture

```text
Collection scripts
       |
       v
CSV datasets in data/raw/
       |
       v
scripts/import_data.py
       |
       v
Relational database
       |
       +--> Analytical SQL in database/
       |
       +--> FastAPI backend
                   |
                   v
            React frontend
```

The database is the central part of the project. Raw observations are stored in normalized tables, while SQL analyses generate derived tables and views that can be queried repeatedly by dashboards and API endpoints.

## Database

The SQL files in `database/` form the analytical layer of the project.

### Core tables

`database/schema.sql` defines the base relational model:

- **`Prices`** stores OHLCV observations for stocks and cryptocurrencies. It is indexed by ticker and timestamp and prevents duplicate ticker/timestamp pairs.
- **`ForexData`** stores OHLC and rate observations for currency pairs and forex-related instruments.
- **`EconomicData`** stores time-series economic indicators, including inflation, interest rates, unemployment, Treasury yields, and yield spreads.
- **`News` and `PriceNews`** link news headlines to market observations for the same ticker and date. The import process also supports a wider one-day fallback when exact-date matching is unavailable.

The main analytical tables extend these raw sources:

- **`PriceVolatility`** records rolling daily volatility for each ticker.
- **`EconomicImpact`** compares economic changes with next-day price or forex movements.
- **`SectorData`** maps stock and crypto tickers to sectors and industries.
- **`PriceTrends`** separates observed prices into trend, seasonal, and residual components.
- **`CorrelationMatrix`** stores correlation measurements between market returns and economic metrics over defined windows.
- **`ConditionalVolatility`** ranks asset-specific rolling conditional volatility.
- **`VolatilityStats`** summarizes average, maximum, standard deviation, and volatility spikes per ticker.
- **`PriceAnomalies`** flags unusual combinations of return, trading volume, and interest-rate conditions.
- **`ARIMAResults`** stores fitted and forecast prices, including seven-day forecasts and confidence bounds.
- **`CausalityMetrics`** compares residual variance with and without economic variables.
- **`ReconstructedSTL`** stores reconstructed trend, seasonal, and residual components.

## SQL analysis modules

The files in `database/` are designed as individual analytical operations rather than one monolithic report.

- `create_extended_tables.sql` creates the derived analytical schema used for volatility, economic impact, sector mapping, trend decomposition, and correlations.
- `populate_extended_tables.sql` populates the first generation of derived data: rolling volatility, next-day economic impact, sectors, trend components, and interest-rate correlations.
- `dashboard_summary.sql` calculates the latest close/rate and the previous close/rate for each asset, then produces a one-day percentage variation table.
- `volatility_analysis.sql` computes per-asset average and maximum volatility, standard deviation, and volatility spike counts.
- `conditional_volatility.sql` calculates log returns and rolling 7-observation volatility for stocks/cryptocurrencies and forex instruments.
- `anomaly_detection.sql` normalizes price returns, volume, and interest rates, calculates a multidimensional distance score, and identifies the top 1% of observations as anomalies.
- `price_trend_analysis.sql` performs time decomposition into trend, seasonal, and residual components.
- `volatility_anomalies.sql` identifies anomalous volatility observations by applying an upper volatility threshold.
- `arima_analysis.sql` builds autoregressive-style price forecasts from recent log returns, with smoothing, winsorizing, mean reversion, and confidence bounds.
- `granger_causality.sql` builds a daily economic dataset, joins it to asset returns, and calculates a variance-based measure of whether an economic variable improves the return model.
- `backup_1.sql`, `financial_analysis_backup.sql`, and `backup_fletdb.sql` preserve database state for restore and reproducibility purposes.
- `clear_data.sql` clears the primary raw market and economic tables.
- `get_prices.sql` provides focused price-selection queries.

### Analysis methods

The SQL implementation uses a combination of:

- window functions and rolling observations;
- lagged and log-return calculations;
- grouped averages and standard deviations;
- percentile-based anomaly thresholds;
- recursive calendar filling for missing economic observations;
- rolling seasonal and trend decomposition;
- correlation and variance-based regression measures;
- autoregressive forecasting with damping and confidence intervals;
- materialized views for repeatable derived datasets.

Several scripts use PostgreSQL-style SQL features such as `SERIAL`, `generate_series`, recursive CTEs, `FILTER`, and `DISTINCT ON`. The target database should therefore be checked for syntax compatibility when running the analytical modules.

## Raw data

The `data/raw/` directory is grouped by source type:

- `data/raw/financial/`: OHLCV price histories for stocks and cryptocurrencies.
- `data/raw/forex/`: exchange rates and gold futures observations.
- `data/raw/economic/`: macroeconomic time series.
- `data/raw/news/`: headline data with ticker, timestamp, title, description, and source fields.

These files are the input layer for the database. Keeping the raw snapshots in the repository makes the imports and analyses easier to reproduce and audit.

## Data collection

The `scripts/collection/` directory contains collectors for each source:

- `collect_stocks.py` collects stock observations.
- `collect_crypto.py` collects cryptocurrency observations.
- `collect_forex.py` collects forex and commodity observations.
- `collect_economic.py` collects macroeconomic indicators.
- `collect_news.py` collects financial news.
- `analyse_tickers.py` supports ticker-oriented analysis workflows.

`scripts/import_data.py` reads the CSV snapshots and loads stock, crypto, forex, economic, and news records into the database. It also maps news labels such as Bitcoin or Tesla to canonical ticker symbols and creates the `PriceNews` links between headlines and observations.

## Application layer

### Backend

The Python backend uses FastAPI and `mysql.connector`. `backend/database.py` centralizes database connections and query execution, while `backend/routes/Newsroute.py` exposes news endpoints for listing news, creating records, and filtering them by ticker.

### Frontend

The React and TypeScript frontend uses Vite, Recharts, React Router, Tailwind CSS, and the components in `frontend/src/components/ui/`. It is intended to present the database outputs through a financial dashboard and supporting pages.

## Repository structure

```text
backend/       FastAPI application and MySQL access layer
frontend/      React dashboard and user interface
database/      Core schema and SQL analytical modules
scripts/       Collection and import scripts
data/raw/      Historical data snapshots used by the analysis
docs/          Project documentation
docker-compose.yml
              MySQL service configuration
```

## Key analytical workflow

1. Collect or refresh the raw financial, forex, economic, and news datasets.
2. Import CSV observations into the relational tables.
3. Execute the base schema and create the extended analytical tables.
4. Populate volatility, impact, trend, correlation, forecast, anomaly, and causality outputs.
5. Refresh dashboard summaries for the latest asset movements.
6. Expose selected analytical results through the backend and frontend.

## Intended use

Financial Analysis is intended for financial data exploration and educational SQL/analytics practice. It demonstrates how a relational database can organize heterogeneous market data and how SQL can be used for forecasting, risk measurement, event analysis, anomaly detection, and trend decomposition.

The forecasts and signals in this project are analytical experiments, not investment advice.
