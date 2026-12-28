DROP TABLE IF EXISTS ARIMAResults CASCADE;

CREATE TABLE ARIMAResults (
    arima_id SERIAL PRIMARY KEY,
    ticker VARCHAR(10) NOT NULL,
    timestamp TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    close NUMERIC(15, 6),
    predicted_close NUMERIC(15, 6),
    forecast_7d_ahead NUMERIC(15, 6),
    forecast_confidence_low NUMERIC(15, 6),
    forecast_confidence_high NUMERIC(15, 6),
    CONSTRAINT idx_arima_unique UNIQUE (ticker, timestamp)
);


WITH RECURSIVE 
all_tickers AS (
    SELECT ticker FROM (SELECT DISTINCT ticker FROM Prices UNION SELECT DISTINCT pair AS ticker FROM ForexData) AS combined_tickers
),

last_known_price AS (
    SELECT DISTINCT ON (ticker)
        ticker, timestamp, close
    FROM (
        SELECT ticker, timestamp, close FROM Prices
        UNION ALL
        SELECT pair AS ticker, timestamp, rate AS close FROM ForexData
    ) AS combined
    WHERE ticker IN (SELECT ticker FROM all_tickers)
    ORDER BY ticker, timestamp DESC
),

max_timestamp AS (
    SELECT MAX(timestamp) AS max_ts
    FROM (
        SELECT timestamp FROM Prices
        UNION ALL
        SELECT timestamp FROM ForexData
    ) AS all_timestamps
),
recent_data AS (
    SELECT 
        ticker,
        timestamp,
        close
    FROM (
        SELECT ticker, timestamp, close FROM Prices WHERE close IS NOT NULL
        UNION ALL
        SELECT pair AS ticker, timestamp, rate AS close FROM ForexData WHERE rate IS NOT NULL
    ) AS unified
    WHERE timestamp >= (SELECT max_ts FROM max_timestamp) - INTERVAL '30 days'
    ORDER BY ticker, timestamp
),

base_returns AS (
    SELECT 
        ticker,
        timestamp,
        close,
        LN(close / NULLIF(LAG(close, 1) OVER (PARTITION BY ticker ORDER BY timestamp), 0)) AS raw_log_return,
        LAG(close, 1) OVER (PARTITION BY ticker ORDER BY timestamp) AS lag_close_1,
        LAG(close, 2) OVER (PARTITION BY ticker ORDER BY timestamp) AS lag_close_2,
        LAG(close, 3) OVER (PARTITION BY ticker ORDER BY timestamp) AS lag_close_3
    FROM recent_data
    WHERE close IS NOT NULL
),
log_returns AS (
    SELECT
        ticker,
        timestamp,
        close,
        -- on lisse sur une moyenne de 3jourspour eviter des pics ou deserreurs dans les donnees
        AVG(raw_log_return) OVER (PARTITION BY ticker ORDER BY timestamp ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS log_return,
        lag_close_1,
        lag_close_2,
        lag_close_3
    FROM base_returns
    WHERE raw_log_return IS NOT NULL
),

trends_with_lags AS (
    SELECT 
        ticker,
        timestamp,
        close,
        -- on fait la winsorizing ici pour limiter les rendements extrêmes
        CASE
            WHEN log_return > 0.05 THEN 0.05
            WHEN log_return < -0.05 THEN -0.05
            ELSE log_return
        END AS log_return,
        lag_close_1,
        lag_close_2,
        lag_close_3,
        LAG(log_return, 1) OVER (PARTITION BY ticker ORDER BY timestamp) AS lag_log_return_1,
        LAG(log_return, 2) OVER (PARTITION BY ticker ORDER BY timestamp) AS lag_log_return_2
    FROM log_returns
    WHERE log_return IS NOT NULL
      AND lag_close_1 IS NOT NULL
      AND lag_close_2 IS NOT NULL
),

-- on devait prendre le log return des jours d'avant pour construire le modele AR(2) 

-- Calcul des coefficients de régression
regression AS (
    SELECT 
        ticker,

        NULLIF(REGR_SLOPE(log_return, lag_log_return_1), 0) AS ar1_coeff,
        NULLIF(REGR_SLOPE(log_return, lag_log_return_2), 0) AS ar2_coeff,

        REGR_SLOPE(log_return, EXTRACT(EPOCH FROM timestamp))/86400 AS trend_slope,
        -- Moyenne à long terme des rendements: cela nous permettra de ramener le prix vers une tendancenormale quand il s’écarte
        AVG(log_return) AS mean_return,
        -- on a multiplie par 0.7 réduire un peu l'impact des extremes surtout pour les intervalles de confiance
        STDDEV(log_return) * 0.7 AS stddev_return,
        -- on a utlise ce facteur pour reduire l'influence des previsions anciennes 
        0.95 AS damping_factor
    FROM trends_with_lags
    GROUP BY ticker
),
-- Dernières valeurs observées pour initialiser les prévisions
last_values AS (
    SELECT DISTINCT ON (ticker)
        t.ticker,
        t.timestamp,
        t.close,
        t.log_return,
        t.lag_close_1,
        t.lag_log_return_1,
        t.lag_log_return_2
    FROM trends_with_lags t
    ORDER BY ticker, timestamp DESC
),
-- Base de prévision initiale
forecast_base AS (
    SELECT 
        t.ticker,
        lv.timestamp + INTERVAL '1 hour' AS timestamp,
        lv.close AS close,
        -- Première prévision
        CAST(
        -- il faut savoir que ici on calcule close * exp(r) pour avoir le prix
            EXP(

                r.ar1_coeff * lv.log_return +
                r.ar2_coeff * lv.lag_log_return_1 +

                (1 - ABS(r.ar1_coeff) - ABS(r.ar2_coeff)) * r.mean_return +

                r.stddev_return * 0.3 * (RANDOM() - 0.5)
            ) * lv.close
        AS NUMERIC(15,6)) AS predicted_close,
        NULL::NUMERIC(15,6) AS forecast_7d_ahead,
        NULL::NUMERIC(15,6) AS forecast_confidence_low,
        NULL::NUMERIC(15,6) AS forecast_confidence_high,
        1 AS step,
        lv.log_return AS prev_log_return_1,
        lv.lag_log_return_1 AS prev_log_return_2,
        lv.close AS prev_close
    FROM all_tickers t
    JOIN last_values lv ON lv.ticker = t.ticker
    JOIN regression r ON r.ticker = t.ticker

    UNION ALL

    SELECT 
        f.ticker,
        f.timestamp + INTERVAL '1 hour',
        NULL::NUMERIC(15,6) AS close,

        CAST(
            EXP(

                LN(f.predicted_close / f.prev_close) * r.damping_factor * (0.98 + (0.04 * RANDOM())) +
                -- Mean reversion vers la moyenne à long terme
                (1 - r.damping_factor) * r.mean_return +
                -- Composante tendancielle très faible
                r.trend_slope * f.step / 100 +
                -- Bruit aléatoire réduit selon l'horizon
                r.stddev_return * 0.2 * (RANDOM() - 0.5) * (1 - (f.step/200))
            ) * f.predicted_close
        AS NUMERIC(15,6)) AS predicted_close,
        NULL::NUMERIC(15,6) AS forecast_7d_ahead,
        NULL::NUMERIC(15,6) AS forecast_confidence_low,
        NULL::NUMERIC(15,6) AS forecast_confidence_high,
        f.step + 1,
        LN(f.predicted_close / f.prev_close) AS prev_log_return_1,
        f.prev_log_return_1 AS prev_log_return_2,
        f.predicted_close AS prev_close
    FROM forecast_base f
    JOIN regression r ON f.ticker = r.ticker
    WHERE f.step < 168
),

forecast_final AS (
    SELECT
        f.ticker,
        f.timestamp,
        COALESCE(f.close, (SELECT close FROM last_known_price lp WHERE lp.ticker = f.ticker)) AS close,
        f.predicted_close AS predicted_close,
        CASE WHEN f.step = 168 THEN f.predicted_close ELSE NULL END AS forecast_7d_ahead,
        -- Intervalles de confiance
        CASE WHEN f.step = 168 THEN 
            (f.predicted_close * (1 - 1.96 * (SELECT stddev_return FROM regression r WHERE r.ticker = f.ticker) * SQRT(f.step/24)))
        ELSE NULL END AS forecast_confidence_low,
        CASE WHEN f.step = 168 THEN 
            (f.predicted_close * (1 + 1.96 * (SELECT stddev_return FROM regression r WHERE r.ticker = f.ticker) * SQRT(f.step/24)))
        ELSE NULL END AS forecast_confidence_high
    FROM forecast_base f
)


INSERT INTO ARIMAResults (ticker, timestamp, close, predicted_close, forecast_7d_ahead, forecast_confidence_low, forecast_confidence_high)
SELECT
    ticker, 
    timestamp, 
    close, 
    predicted_close, 
    forecast_7d_ahead, 
    forecast_confidence_low, 
    forecast_confidence_high
FROM forecast_final
ORDER BY ticker, timestamp;