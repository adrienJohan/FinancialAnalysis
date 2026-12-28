-- 1. Supprimer les anciennes stats si elles existent
DROP TABLE IF EXISTS VolatilityStats CASCADE;

-- 2. Créer une table d’analyse complète de la volatilité
CREATE TABLE VolatilityStats (
    ticker VARCHAR(10) PRIMARY KEY,
    avg_volatility NUMERIC(15, 6),
    max_volatility NUMERIC(15, 6),
    volatility_stddev NUMERIC(15, 6),
    volatility_spikes_count INTEGER
);

-- 3. Insérer les stats globales par actif
INSERT INTO VolatilityStats (
    ticker,
    avg_volatility,
    max_volatility,
    volatility_stddev,
    volatility_spikes_count
)
WITH base AS (
    SELECT ticker, daily_volatility
    FROM PriceVolatility
    WHERE daily_volatility IS NOT NULL
),
agg AS (
    SELECT
        ticker,
        AVG(daily_volatility) AS avg_vol,
        MAX(daily_volatility) AS max_vol,
        STDDEV(daily_volatility) AS stddev_vol
    FROM base
    GROUP BY ticker
)
SELECT
    b.ticker,
    a.avg_vol,
    a.max_vol,
    a.stddev_vol,
    COUNT(*) FILTER (
        WHERE b.daily_volatility > a.avg_vol + 2 * a.stddev_vol
    ) AS volatility_spikes_count
FROM base b
JOIN agg a ON b.ticker = a.ticker
GROUP BY b.ticker, a.avg_vol, a.max_vol, a.stddev_vol;

-- 4. Index pour accélérer les visualisations temporelles
CREATE INDEX IF NOT EXISTS idx_pricevolatility_ticker_time ON PriceVolatility (ticker, timestamp);
