
DROP TABLE IF EXISTS PriceAnomalies CASCADE;

CREATE TABLE PriceAnomalies (
    anomaly_id SERIAL PRIMARY KEY,
    ticker VARCHAR(10) NOT NULL,
    timestamp TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    price_change NUMERIC(15, 6),
    norm_volume NUMERIC(15, 6),
    norm_interest_rate NUMERIC(15, 6),
    status VARCHAR(10) CHECK (status IN ('Normal', 'Anomaly')),
    CONSTRAINT idx_anomaly_ticker_timestamp UNIQUE (ticker, timestamp)
);

DROP MATERIALIZED VIEW IF EXISTS econ_filled_view;
CREATE MATERIALIZED VIEW econ_filled_view AS
WITH RECURSIVE econ_fill AS (
  SELECT d::DATE AS day
  FROM generate_series(
    (SELECT MIN(timestamp) FROM Prices),
    (SELECT MAX(timestamp) FROM Prices),
    INTERVAL '1 day'
  ) d
),
raw_econ AS (
  SELECT timestamp::DATE AS day, interest_rate
  FROM EconomicData
),
econ_rec(day, interest_rate) AS (

  SELECT f.day, r.interest_rate
  FROM econ_fill f
  LEFT JOIN raw_econ r ON f.day = r.day
  WHERE f.day = (SELECT MIN(day) FROM econ_fill)
  
  UNION ALL

  SELECT f.day,
         COALESCE(r.interest_rate, er.interest_rate)
  FROM econ_fill f
  JOIN econ_rec er ON f.day = er.day + INTERVAL '1 day'
  LEFT JOIN raw_econ r ON f.day = r.day
)
SELECT * FROM econ_rec
ORDER BY day;



-- Détection d'anomalies
WITH price_returns AS (
    SELECT
        ticker,
        timestamp,
        (close - LAG(close) OVER (PARTITION BY ticker ORDER BY timestamp)) 
            / NULLIF(LAG(close) OVER (PARTITION BY ticker ORDER BY timestamp), 0) * 100 AS price_change,
        volume
    FROM Prices
    WHERE volume IS NOT NULL AND volume > 0 
),

volume_stats AS (
    SELECT
        ticker,
        MIN(volume) AS min_vol,
        MAX(volume) AS max_vol,
        AVG(volume) AS avg_vol,
        STDDEV(volume) AS stddev_vol
    FROM Prices
    WHERE volume IS NOT NULL AND volume > 0 
    GROUP BY ticker
),
normalized_volume AS (
    SELECT
        r.ticker,
        r.timestamp,
        r.price_change,
        r.volume,
        (r.volume - vs.avg_vol) / NULLIF(vs.stddev_vol, 0) AS norm_volume
    FROM price_returns r
    JOIN volume_stats vs ON r.ticker = vs.ticker
    WHERE r.price_change IS NOT NULL
),
interest_stats AS (
    SELECT 
        AVG(interest_rate) AS avg_interest,
        STDDEV(interest_rate) AS stddev_interest
    FROM econ_filled_view
),
norm_interest_rate AS (
    SELECT
        t.ticker,
        t.timestamp,
        t.price_change,
        t.norm_volume,
        (e.interest_rate - s.avg_interest) / NULLIF(s.stddev_interest, 0) AS norm_interest_rate
    FROM normalized_volume t
    JOIN econ_filled_view e ON DATE_TRUNC('day', t.timestamp) = e.day
    CROSS JOIN interest_stats s
),

distance_scores AS (
    SELECT
        *,
        SQRT(POWER(price_change, 2) + POWER(norm_volume, 2) + POWER(norm_interest_rate, 2)) AS distance
    FROM norm_interest_rate
),
threshold_calc AS (
    -- Détection des anomalies : top 1 % des distances
    SELECT
        PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY distance) AS anomaly_threshold
    FROM distance_scores
),
scored_anomalies AS (
    SELECT
        d.ticker,
        d.timestamp,
        d.price_change,
        d.norm_volume,
        d.norm_interest_rate,
        CASE
            WHEN d.distance >= t.anomaly_threshold THEN 'Anomaly'
            ELSE 'Normal'
        END AS status
    FROM distance_scores d
    CROSS JOIN threshold_calc t
)


INSERT INTO PriceAnomalies (ticker, timestamp, price_change, norm_volume, norm_interest_rate, status)
SELECT ticker, timestamp, price_change, norm_volume, norm_interest_rate, status
FROM scored_anomalies
ORDER BY ticker, timestamp;
