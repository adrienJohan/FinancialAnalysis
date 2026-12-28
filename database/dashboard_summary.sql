DROP TABLE IF EXISTS DashboardSummaryDay;

CREATE TABLE DashboardSummaryDay (
    id SERIAL PRIMARY KEY,
    asset_name VARCHAR(20) NOT NULL,
    asset_type VARCHAR(10) CHECK (asset_type IN ('Price', 'Forex')),
    latest_day DATE,
    latest_close NUMERIC(15, 6),
    previous_day DATE,
    previous_close NUMERIC(15, 6),
    variation_percent NUMERIC(6, 2)
);

-- TICKERS
WITH latest_day_per_ticker AS (
    SELECT ticker AS asset_name, MAX(DATE(timestamp)) AS latest_day
    FROM Prices
    GROUP BY ticker
),
previous_day_per_ticker AS (
    SELECT p.ticker AS asset_name,
           MAX(DATE(p.timestamp)) AS previous_day
    FROM Prices p
    JOIN latest_day_per_ticker l ON p.ticker = l.asset_name
    WHERE DATE(p.timestamp) < l.latest_day
    GROUP BY p.ticker
),
last_price_per_day_ticker AS (
    SELECT
        p.ticker AS asset_name,
        DATE(p.timestamp) AS day,
        p.close,
        ROW_NUMBER() OVER (PARTITION BY p.ticker, DATE(p.timestamp) ORDER BY p.timestamp DESC) AS rk
    FROM Prices p
    WHERE DATE(p.timestamp) IN (
        SELECT latest_day FROM latest_day_per_ticker
        UNION
        SELECT previous_day FROM previous_day_per_ticker
    )
),
joined_tickers AS (
    SELECT
        'Price' AS asset_type,
        l.asset_name,
        l.latest_day,
        MAX(CASE WHEN d.day = l.latest_day THEN d.close END) AS latest_close,
        p.previous_day,
        MAX(CASE WHEN d.day = p.previous_day THEN d.close END) AS previous_close
    FROM latest_day_per_ticker l
    JOIN previous_day_per_ticker p ON l.asset_name = p.asset_name
    JOIN last_price_per_day_ticker d ON d.asset_name = l.asset_name AND d.rk = 1
    GROUP BY l.asset_name, l.latest_day, p.previous_day
),

-- FOREX
latest_day_per_pair AS (
    SELECT pair AS asset_name, MAX(DATE(timestamp)) AS latest_day
    FROM ForexData
    GROUP BY pair
),
previous_day_per_pair AS (
    SELECT f.pair AS asset_name,
           MAX(DATE(f.timestamp)) AS previous_day
    FROM ForexData f
    JOIN latest_day_per_pair l ON f.pair = l.asset_name
    WHERE DATE(f.timestamp) < l.latest_day
    GROUP BY f.pair
),
last_price_per_day_forex AS (
    SELECT
        f.pair AS asset_name,
        DATE(f.timestamp) AS day,
        f.rate AS close,
        ROW_NUMBER() OVER (PARTITION BY f.pair, DATE(f.timestamp) ORDER BY f.timestamp DESC) AS rk
    FROM ForexData f
    WHERE DATE(f.timestamp) IN (
        SELECT latest_day FROM latest_day_per_pair
        UNION
        SELECT previous_day FROM previous_day_per_pair
    )
),
joined_forex AS (
    SELECT
        'Forex' AS asset_type,
        l.asset_name,
        l.latest_day,
        MAX(CASE WHEN d.day = l.latest_day THEN d.close END) AS latest_close,
        p.previous_day,
        MAX(CASE WHEN d.day = p.previous_day THEN d.close END) AS previous_close
    FROM latest_day_per_pair l
    JOIN previous_day_per_pair p ON l.asset_name = p.asset_name
    JOIN last_price_per_day_forex d ON d.asset_name = l.asset_name AND d.rk = 1
    GROUP BY l.asset_name, l.latest_day, p.previous_day
)


INSERT INTO DashboardSummaryDay (
    asset_name, asset_type, latest_day, latest_close,
    previous_day, previous_close, variation_percent
)
SELECT
    asset_name, asset_type, latest_day, latest_close,
    previous_day, previous_close,
    ROUND(100.0 * (latest_close - previous_close) / NULLIF(previous_close, 0), 2)
FROM joined_tickers

UNION ALL

SELECT
    asset_name, asset_type, latest_day, latest_close,
    previous_day, previous_close,
    ROUND(100.0 * (latest_close - previous_close) / NULLIF(previous_close, 0), 2)
FROM joined_forex

ORDER BY asset_type, asset_name;
