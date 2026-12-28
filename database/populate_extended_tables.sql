
INSERT INTO PriceVolatility (ticker, timestamp, daily_volatility)
WITH returns AS (
    SELECT 
        ticker,
        timestamp,
        (close - LAG(close) OVER (PARTITION BY ticker ORDER BY timestamp)) / LAG(close) OVER (PARTITION BY ticker ORDER BY timestamp) * 100 AS hourly_return
    FROM Prices
)
SELECT 
    ticker,
    timestamp,
    STDDEV(hourly_return) OVER (PARTITION BY ticker ORDER BY timestamp ROWS BETWEEN 167 PRECEDING AND CURRENT ROW) AS daily_volatility
FROM returns
WHERE hourly_return IS NOT NULL
ORDER BY ticker, timestamp;


INSERT INTO EconomicImpact (
    economic_timestamp,
    ticker,
    pair,
    price_change_next_day,
    rate_change_next_day,
    interest_rate_change,
    inflation_rate_change
)
WITH economic_changes AS (
    SELECT 
        timestamp,
        (interest_rate - LAG(interest_rate) OVER (ORDER BY timestamp)) / LAG(interest_rate) OVER (ORDER BY timestamp) * 100 AS interest_rate_change,
        (inflation_rate - LAG(inflation_rate) OVER (ORDER BY timestamp)) / LAG(inflation_rate) OVER (ORDER BY timestamp) * 100 AS inflation_rate_change
    FROM EconomicData
),
price_returns AS (
    SELECT 
        ticker,
        timestamp,
        (close - LAG(close) OVER (PARTITION BY ticker ORDER BY timestamp)) / LAG(close) OVER (PARTITION BY ticker ORDER BY timestamp) * 100 AS price_change
    FROM Prices
),
price_impacts AS (
    SELECT 
        e.timestamp AS economic_timestamp,
        p.ticker,
        NULL AS pair,
        AVG(p.price_change) AS price_change_next_day,
        NULL::NUMERIC AS rate_change_next_day,
        e.interest_rate_change,
        e.inflation_rate_change
    FROM economic_changes e
    JOIN price_returns p ON DATE_TRUNC('day', p.timestamp) = e.timestamp + INTERVAL '1 day'

    GROUP BY e.timestamp, p.ticker, e.interest_rate_change, e.inflation_rate_change
),
forex_returns AS (
    SELECT 
        pair,
        timestamp,
        (rate - LAG(rate) OVER (PARTITION BY pair ORDER BY timestamp)) / LAG(rate) OVER (PARTITION BY pair ORDER BY timestamp) * 100 AS rate_change
    FROM ForexData
),
forex_impacts AS (
    SELECT 
        e.timestamp AS economic_timestamp,
        NULL AS ticker,
        f.pair,
        NULL::NUMERIC AS price_change_next_day,
        AVG(f.rate_change) AS rate_change_next_day,
        e.interest_rate_change,
        e.inflation_rate_change
    FROM economic_changes e
    JOIN forex_returns f ON DATE_TRUNC('day', f.timestamp) = e.timestamp + INTERVAL '1 day'

    GROUP BY e.timestamp, f.pair, e.interest_rate_change, e.inflation_rate_change
)
SELECT 
    economic_timestamp,
    ticker,
    pair,
    price_change_next_day,
    rate_change_next_day,
    interest_rate_change,
    inflation_rate_change
FROM price_impacts
WHERE ticker IS NOT NULL
UNION
SELECT 
    economic_timestamp,
    ticker,
    pair,
    price_change_next_day,
    rate_change_next_day,
    interest_rate_change,
    inflation_rate_change
FROM forex_impacts
WHERE pair IS NOT NULL
ORDER BY economic_timestamp;


INSERT INTO SectorData (ticker, sector, industry) VALUES
('AAPL', 'Technology', 'Consumer Electronics'),
('ADA', 'Cryptocurrency', 'Digital Asset'),
('BTC', 'Cryptocurrency', 'Digital Asset'),
('DOGE', 'Cryptocurrency', 'Digital Asset'),
('ETH', 'Cryptocurrency', 'Digital Asset'),
('GME', 'Consumer Discretionary', 'Specialty Retail'),
('MSFT', 'Technology', 'Software Infrastructure'),
('NVDA', 'Technology', 'Semiconductors'),
('TSLA', 'Consumer Discretionary', 'Automobiles'),
('XRP', 'Cryptocurrency', 'Digital Asset');


INSERT INTO PriceTrends (ticker, timestamp, trend, seasonal, residual)
WITH smoothed_trend AS (
    SELECT 
        ticker,
        timestamp,
        close,
        AVG(close) OVER (PARTITION BY ticker ORDER BY timestamp ROWS BETWEEN 647 PRECEDING AND 647 FOLLOWING) AS trend
    FROM Prices
),
detrended AS (
    SELECT 
        ticker,
        timestamp,
        close,
        trend,
        close - trend AS detrended
    FROM smoothed_trend
),
seasonal AS (
    SELECT 
        ticker,
        timestamp,
        close,
        trend,
        detrended,
        AVG(detrended) OVER (PARTITION BY ticker, EXTRACT(DOW FROM timestamp) * 24 + EXTRACT(HOUR FROM timestamp) ORDER BY timestamp ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING) AS seasonal
    FROM detrended
)
SELECT 
    ticker,
    timestamp,
    trend,
    seasonal,
    (close - trend - seasonal) AS residual
FROM seasonal
WHERE trend IS NOT NULL AND seasonal IS NOT NULL
ORDER BY ticker, timestamp;


INSERT INTO CorrelationMatrix (asset_type, asset_name, metric, correlation, window_start, window_end)
WITH price_returns AS (
    SELECT 
        ticker,
        timestamp,
        (close - LAG(close) OVER (PARTITION BY ticker ORDER BY timestamp)) / LAG(close) OVER (PARTITION BY ticker ORDER BY timestamp) * 100 AS price_change
    FROM Prices
),
price_changes AS (
    SELECT 
        ticker,
        DATE_TRUNC('day', timestamp) AS day,
        AVG(price_change) AS daily_price_change
    FROM price_returns
    WHERE price_change IS NOT NULL
    GROUP BY ticker, DATE_TRUNC('day', timestamp)
),
forex_returns AS (
    SELECT 
        pair,
        timestamp,
        (rate - LAG(rate) OVER (PARTITION BY pair ORDER BY timestamp)) / LAG(rate) OVER (PARTITION BY pair ORDER BY timestamp) * 100 AS rate_change
    FROM ForexData
),
forex_changes AS (
    SELECT 
        pair,
        DATE_TRUNC('day', timestamp) AS day,
        AVG(rate_change) AS daily_rate_change
    FROM forex_returns
    WHERE rate_change IS NOT NULL
    GROUP BY pair, DATE_TRUNC('day', timestamp)
),
price_correlations AS (
    SELECT 
        'Price' AS asset_type,
        p.ticker AS asset_name,
        'interest_rate' AS metric,
        CORR(p.daily_price_change, e.interest_rate) AS correlation,
        MIN(p.day) AS window_start,
        MAX(p.day) AS window_end
    FROM price_changes p
    JOIN EconomicData e ON e.timestamp = p.day
    WHERE p.daily_price_change IS NOT NULL
    GROUP BY p.ticker
),
forex_correlations AS (
    SELECT 
        'Forex' AS asset_type,
        f.pair AS asset_name,
        'interest_rate' AS metric,
        CORR(f.daily_rate_change, e.interest_rate) AS correlation,
        MIN(f.day) AS window_start,
        MAX(f.day) AS window_end
    FROM forex_changes f
    JOIN EconomicData e ON e.timestamp = f.day
    WHERE f.daily_rate_change IS NOT NULL
    GROUP BY f.pair
)

SELECT asset_type, asset_name, metric, correlation, window_start, window_end
FROM price_correlations
UNION
SELECT asset_type, asset_name, metric, correlation, window_start, window_end
FROM forex_correlations
ORDER BY asset_type, asset_name;