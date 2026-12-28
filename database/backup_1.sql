-- Création de CommoditiesData pour gérer les données comme GC=F
CREATE TABLE CommoditiesData (
    commodity_id SERIAL PRIMARY KEY,
    symbol VARCHAR(20) NOT NULL,
    timestamp TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    open NUMERIC(15, 6),
    high NUMERIC(15, 6),
    low NUMERIC(15, 6),
    rate NUMERIC(15, 6),
    CONSTRAINT idx_symbol_timestamp UNIQUE (symbol, timestamp)
);

-- Transférer les données de GC=F de ForexData vers CommoditiesData
INSERT INTO CommoditiesData (symbol, timestamp, open, high, low, rate)
SELECT pair, timestamp, open, high, low, rate
FROM ForexData
WHERE pair = 'GC=F';

-- Supprimer GC=F de ForexData
DELETE FROM ForexData WHERE pair = 'GC=F';


commodity_returns AS (
    SELECT 
        symbol,
        timestamp,
        (rate - LAG(rate) OVER (PARTITION BY symbol ORDER BY timestamp)) / LAG(rate) OVER (PARTITION BY symbol ORDER BY timestamp) * 100 AS rate_change
    FROM CommoditiesData
),
commodity_changes AS (
    SELECT 
        symbol,
        DATE_TRUNC('day', timestamp) AS day,
        AVG(rate_change) AS daily_rate_change
    FROM commodity_returns
    WHERE rate_change IS NOT NULL
    GROUP BY symbol, DATE_TRUNC('day', timestamp)
),

commodity_correlations AS (
    SELECT 
        'Commodity' AS asset_type,
        c.symbol AS asset_name,
        'interest_rate' AS metric,
        CORR(c.daily_rate_change, e.interest_rate) AS correlation,
        MIN(c.day) AS window_start,
        MAX(c.day) AS window_end
    FROM commodity_changes c
    JOIN EconomicData e ON e.timestamp = c.day
    WHERE c.daily_rate_change IS NOT NULL
    GROUP BY c.symbol
)

UNION
SELECT asset_type, asset_name, metric, correlation, window_start, window_end
FROM commodity_correlations
