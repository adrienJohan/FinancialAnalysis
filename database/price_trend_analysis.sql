
DROP TABLE IF EXISTS ReconstructedSTL CASCADE;

CREATE TABLE ReconstructedSTL (
    id SERIAL PRIMARY KEY,
    ticker VARCHAR(10) NOT NULL,
    timestamp TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    trend NUMERIC(15,6),
    seasonal NUMERIC(15,6),
    residual NUMERIC(15,6),
    CONSTRAINT unique_stl_entry UNIQUE (ticker, timestamp)
);

--Préparation des prix journaliers
WITH daily_avg AS (
    SELECT
        ticker,
        DATE_TRUNC('day', timestamp) AS day,
        AVG(close) AS avg_close
    FROM Prices
    GROUP BY ticker, DATE_TRUNC('day', timestamp)
),

--Reconstruction des jours manquants
calendar AS (
    SELECT generate_series(
        (SELECT MIN(day) FROM daily_avg),
        (SELECT MAX(day) FROM daily_avg),
        INTERVAL '1 day'
    )::DATE AS day
),
calendar_expanded AS (
    SELECT DISTINCT d.ticker, c.day
    FROM daily_avg d
    CROSS JOIN calendar c
),

--Jointure avec les prix
filled_data AS (
    SELECT 
        ce.ticker,
        ce.day,
        da.avg_close
    FROM calendar_expanded ce
    LEFT JOIN daily_avg da ON da.ticker = ce.ticker AND da.day = ce.day
),

--Calcul de la tendance lissée
smoothed_trend AS (
    SELECT
        ticker,
        day,
        avg_close,
        AVG(avg_close) OVER (
            PARTITION BY ticker
            ORDER BY day
            ROWS BETWEEN 7 PRECEDING AND 7 FOLLOWING
        ) AS trend
    FROM filled_data
),

--Détourage de la tendance
detrended_series AS (
    SELECT *,
        avg_close - trend AS detrended
    FROM smoothed_trend
    WHERE trend IS NOT NULL AND avg_close IS NOT NULL
),

--Saisonnalité combinée 
weekly_seasonality AS (
    SELECT
        ticker,
        EXTRACT(DOW FROM day) AS dow,
        AVG(detrended) AS weekly_component
    FROM detrended_series
    GROUP BY ticker, EXTRACT(DOW FROM day)
),
monthly_seasonality AS (
    SELECT
        ticker,
        EXTRACT(DAY FROM day) AS dom,
        AVG(detrended) AS monthly_component
    FROM detrended_series
    GROUP BY ticker, EXTRACT(DAY FROM day)
),
combined_seasonality AS (
    SELECT 
        d.day,
        d.ticker,
        d.trend,
        d.avg_close,
        d.detrended,
        COALESCE(w.weekly_component, 0) + COALESCE(m.monthly_component, 0) AS seasonal
    FROM detrended_series d
    LEFT JOIN weekly_seasonality w
        ON w.ticker = d.ticker AND EXTRACT(DOW FROM d.day) = w.dow
    LEFT JOIN monthly_seasonality m
        ON m.ticker = d.ticker AND EXTRACT(DAY FROM d.day) = m.dom
),

--Calcul du résidu
final_components AS (
    SELECT
        ticker,
        day AS timestamp,
        ROUND(trend, 6) AS trend,
        ROUND(seasonal, 6) AS seasonal,
        ROUND(avg_close - trend - seasonal, 6) AS residual
    FROM combined_seasonality
)


INSERT INTO ReconstructedSTL (ticker, timestamp, trend, seasonal, residual)
SELECT ticker, timestamp, trend, seasonal, residual
FROM final_components
ORDER BY ticker, timestamp;
