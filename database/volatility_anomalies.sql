-- Création de la table pour stocker les anomalies détectées
CREATE TABLE IF NOT EXISTS VolatilityAnomalies (
    anomaly_id SERIAL PRIMARY KEY,
    ticker VARCHAR(10) NOT NULL,
    timestamp TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    daily_volatility NUMERIC(15, 6) NOT NULL,
    volatility_threshold NUMERIC(15, 6) NOT NULL,
    severity_score NUMERIC(15, 6) NOT NULL,
    economic_context TEXT
);

-- Détection d'anomalies complexes
INSERT INTO VolatilityAnomalies (ticker, timestamp, daily_volatility, volatility_threshold, severity_score, economic_context)
WITH volatility_stats AS (
    -- Calcul des statistiques de volatilité sur une fenêtre mobile de 168 heures (1 semaine)
    SELECT 
        ticker,
        timestamp,
        daily_volatility,
        AVG(daily_volatility) OVER (
            PARTITION BY ticker 
            ORDER BY timestamp 
            ROWS BETWEEN 168 PRECEDING AND CURRENT ROW
        ) AS moving_avg_volatility,
        STDDEV(daily_volatility) OVER (
            PARTITION BY ticker 
            ORDER BY timestamp 
            ROWS BETWEEN 168 PRECEDING AND CURRENT ROW
        ) AS moving_stddev_volatility
    FROM PriceVolatility
    WHERE daily_volatility IS NOT NULL
),
-- Calcul du seuil dynamique (moyenne mobile + 3 écarts-types)
volatility_thresholds AS (
    SELECT 
        ticker,
        timestamp,
        daily_volatility,
        moving_avg_volatility,
        moving_stddev_volatility,
        (moving_avg_volatility + 3 * moving_stddev_volatility) AS volatility_threshold
    FROM volatility_stats
    WHERE moving_stddev_volatility IS NOT NULL
),
-- Identification des anomalies (volatilité > seuil dynamique)
anomalies AS (
    SELECT 
        ticker,
        timestamp,
        daily_volatility,
        volatility_threshold
    FROM volatility_thresholds
    WHERE daily_volatility > volatility_threshold
),
-- Calcul des variations de prix associées pour évaluer la sévérité
price_changes AS (
    SELECT 
        p.ticker,
        p.timestamp,
        (p.close - LAG(p.close, 1) OVER (PARTITION BY p.ticker ORDER BY p.timestamp)) / 
        NULLIF(LAG(p.close, 1) OVER (PARTITION BY p.ticker ORDER BY p.timestamp), 0) * 100 AS price_change
    FROM Prices p
),
-- Jointure avec EconomicImpact pour contextualisation macroéconomique
economic_context AS (
    SELECT 
        a.ticker,
        a.timestamp,
        a.daily_volatility,
        a.volatility_threshold,
        pc.price_change,
        ei.interest_rate_change,
        ei.inflation_rate_change
    FROM anomalies a
    LEFT JOIN price_changes pc 
        ON a.ticker = pc.ticker 
        AND a.timestamp = pc.timestamp
    LEFT JOIN EconomicImpact ei 
        ON a.ticker = ei.ticker 
        AND DATE_TRUNC('day', a.timestamp) = ei.economic_timestamp
),
-- Calcul de la sévérité et formatage du contexte économique
final_anomalies AS (
    SELECT 
        ticker,
        timestamp,
        daily_volatility,
        volatility_threshold,
        -- Score de sévérité : basé sur la magnitude de la volatilité et la variation de prix
        (daily_volatility / volatility_threshold) * COALESCE(ABS(price_change), 0) AS severity_score,
        -- Contexte économique sous forme de texte
        CASE 
            WHEN interest_rate_change IS NOT NULL OR inflation_rate_change IS NOT NULL THEN
                'Interest Rate Change: ' || COALESCE(ROUND(interest_rate_change, 4)::TEXT, 'N/A') || 
                ', Inflation Rate Change: ' || COALESCE(ROUND(inflation_rate_change, 4)::TEXT, 'N/A')
            ELSE 'No significant economic event'
        END AS economic_context
    FROM economic_context
)
SELECT 
    ticker,
    timestamp,
    daily_volatility,
    volatility_threshold,
    severity_score,
    economic_context
FROM final_anomalies
WHERE severity_score IS NOT NULL
ORDER BY severity_score DESC;