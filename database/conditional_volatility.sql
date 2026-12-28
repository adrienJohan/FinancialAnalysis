DROP TABLE IF EXISTS ConditionalVolatility CASCADE;

CREATE TABLE ConditionalVolatility (
    id SERIAL PRIMARY KEY,
    asset_name VARCHAR(20) NOT NULL,
    asset_type VARCHAR(10) CHECK (asset_type IN ('Price', 'Forex')),
    timestamp DATE NOT NULL,
    return NUMERIC(15, 6),
    conditional_volatility NUMERIC(15, 6),
    volatility_rank INTEGER,
    CONSTRAINT unique_condvol UNIQUE (asset_name, asset_type, timestamp)
);

--Volatilité conditionnelle pour Prices
WITH daily_prices AS (
    SELECT
        ticker AS asset_name,
        DATE_TRUNC('day', timestamp) AS day,
        AVG(close) AS avg_close
    FROM Prices
    GROUP BY ticker, DATE_TRUNC('day', timestamp)
),
returns_prices AS (
    SELECT
        asset_name,
        day AS timestamp,
        LN(avg_close / NULLIF(LAG(avg_close) OVER (PARTITION BY asset_name ORDER BY day), 0)) AS daily_return
    FROM daily_prices
),
volatility_prices AS (
    SELECT
        asset_name,
        'Price' AS asset_type,
        timestamp,
        daily_return,
        STDDEV(daily_return) OVER (
            PARTITION BY asset_name
            ORDER BY timestamp
            ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
        ) AS conditional_volatility
    FROM returns_prices
    WHERE daily_return IS NOT NULL
),
ranked_prices AS (
    SELECT *,
        RANK() OVER (PARTITION BY asset_name ORDER BY conditional_volatility DESC) AS volatility_rank
    FROM volatility_prices
    WHERE conditional_volatility IS NOT NULL
),

--Volatilité conditionnelle pour Forex
daily_forex AS (
    SELECT
        pair AS asset_name,
        DATE_TRUNC('day', timestamp) AS day,
        AVG(rate) AS avg_rate
    FROM ForexData
    GROUP BY pair, DATE_TRUNC('day', timestamp)
),
returns_forex AS (
    SELECT
        asset_name,
        day AS timestamp,
        LN(avg_rate / NULLIF(LAG(avg_rate) OVER (PARTITION BY asset_name ORDER BY day), 0)) AS daily_return
    FROM daily_forex
),
volatility_forex AS (
    SELECT
        asset_name,
        'Forex' AS asset_type,
        timestamp,
        daily_return,
        STDDEV(daily_return) OVER (
            PARTITION BY asset_name
            ORDER BY timestamp
            ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
        ) AS conditional_volatility
    FROM returns_forex
    WHERE daily_return IS NOT NULL
),
ranked_forex AS (
    SELECT *,
        RANK() OVER (PARTITION BY asset_name ORDER BY conditional_volatility DESC) AS volatility_rank
    FROM volatility_forex
    WHERE conditional_volatility IS NOT NULL
)


INSERT INTO ConditionalVolatility (
    asset_name, asset_type, timestamp, return,
    conditional_volatility, volatility_rank
)
SELECT
    asset_name, asset_type, timestamp,
    ROUND(daily_return, 6),
    ROUND(conditional_volatility, 6),
    volatility_rank
FROM ranked_prices

UNION ALL

SELECT
    asset_name, asset_type, timestamp,
    ROUND(daily_return, 6),
    ROUND(conditional_volatility, 6),
    volatility_rank
FROM ranked_forex

ORDER BY asset_type, asset_name, timestamp;
