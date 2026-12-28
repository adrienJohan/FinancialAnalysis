
DROP TABLE IF EXISTS CausalityMetrics CASCADE;

CREATE TABLE CausalityMetrics (
    id SERIAL PRIMARY KEY,
    asset_name VARCHAR(20) NOT NULL,
    asset_type VARCHAR(10) CHECK (asset_type IN ('Price', 'Forex')),
    economic_metric VARCHAR(50) NOT NULL,
    var_without_econ NUMERIC(15, 6),
    var_with_econ NUMERIC(15, 6),
    granger_causality_metric NUMERIC(6, 4),
    CONSTRAINT unique_metric_per_asset UNIQUE (asset_name, asset_type, economic_metric)
);

DROP MATERIALIZED VIEW IF EXISTS econ_filled_view;
CREATE MATERIALIZED VIEW econ_filled_view AS
WITH RECURSIVE 
econ_fill AS (
    --Récupération de toutes les dates nécessaires
    SELECT 
        d::DATE AS day
    FROM generate_series(
        (SELECT MIN(timestamp) FROM Prices),
        (SELECT MAX(timestamp) FROM Prices),
        INTERVAL '1 day'
    ) d
),
raw_econ AS (
    --Données économiques brutes par jour
    SELECT 
        timestamp::DATE AS day,
        interest_rate,
        inflation_rate,
        unemployment_rate,
        treasury_10y,
        treasury_2y,
        yield_spread_10y_2y
    FROM EconomicData
),

econ_rec(day, interest_rate, inflation_rate, unemployment_rate, treasury_10y, treasury_2y, yield_spread_10y_2y) AS (
    --Cas de base
    SELECT 
        f.day,
        r.interest_rate,
        r.inflation_rate,
        r.unemployment_rate,
        r.treasury_10y,
        r.treasury_2y,
        r.yield_spread_10y_2y
    FROM econ_fill f
    LEFT JOIN raw_econ r ON f.day = r.day
    WHERE f.day = (SELECT MIN(day) FROM econ_fill)

    UNION ALL

    --Cas récursif
    SELECT 
        f.day,
        COALESCE(r.interest_rate, er.interest_rate),
        COALESCE(r.inflation_rate, er.inflation_rate),
        COALESCE(r.unemployment_rate, er.unemployment_rate),
        COALESCE(r.treasury_10y, er.treasury_10y),
        COALESCE(r.treasury_2y, er.treasury_2y),
        COALESCE(r.yield_spread_10y_2y, er.yield_spread_10y_2y)
    FROM econ_fill f
    JOIN econ_rec er ON f.day = er.day + INTERVAL '1 day'
    LEFT JOIN raw_econ r ON f.day = r.day
)
SELECT * FROM econ_rec
ORDER BY day;


--générer les insertions
DO $$
DECLARE
    econ_var TEXT;
    asset_type TEXT;
    source_table TEXT;
    asset_column TEXT;
    value_column TEXT;
    query TEXT;
BEGIN
    FOR econ_var IN 
        SELECT unnest(ARRAY[
            'interest_rate',
            'inflation_rate',
            'unemployment_rate',
            'treasury_10y',
            'treasury_2y',
            'yield_spread_10y_2y'
        ])
    LOOP
        FOR asset_type, source_table, asset_column, value_column IN
            SELECT * FROM (VALUES
                ('Price', 'Prices', 'ticker', 'close'),
                ('Forex', 'ForexData', 'pair', 'rate')
            ) AS t(asset_type, source_table, asset_column, value_column)
        LOOP
            query := format($f$
                WITH lagged AS (
                    SELECT %1$I AS asset_name, timestamp, %2$I,
                           LAG(%2$I) OVER (PARTITION BY %1$I ORDER BY timestamp) AS lag_val
                    FROM %3$s
                ),
                returns AS (
                    SELECT asset_name,
                           DATE_TRUNC('day', timestamp) AS day,
                           (%2$I - lag_val) / NULLIF(lag_val, 0) AS daily_return
                    FROM lagged
                    WHERE lag_val IS NOT NULL
                ),
                joined AS (
                    SELECT r.asset_name, r.day, r.daily_return, e.%4$I AS econ_value
                    FROM returns r
                    JOIN econ_filled_view e ON r.day = e.day
                    WHERE e.%4$I IS NOT NULL
                ),
                regression AS (
                    SELECT asset_name,
                           REGR_SLOPE(daily_return, econ_value) AS slope,
                           REGR_INTERCEPT(daily_return, econ_value) AS intercept
                    FROM joined
                    GROUP BY asset_name
                ),
                residuals AS (
                    SELECT j.asset_name, j.daily_return,
                           (j.daily_return - (r.slope * j.econ_value + r.intercept)) AS residual
                    FROM joined j
                    JOIN regression r ON r.asset_name = j.asset_name
                ),
                variances AS (
                    SELECT asset_name,
                           VAR_SAMP(daily_return) AS var_without,
                           VAR_SAMP(residual) AS var_with
                    FROM residuals
                    GROUP BY asset_name
                    HAVING COUNT(*) >= 10
                )
                INSERT INTO CausalityMetrics (
                    asset_name, asset_type, economic_metric,
                    var_without_econ, var_with_econ, granger_causality_metric
                )
                SELECT asset_name, '%5$s', '%4$s',
                       var_without, var_with,
                       LEAST(GREATEST(ROUND((1 - (var_with / NULLIF(var_without, 0)))::NUMERIC, 4), 0), 1)
                FROM variances;
            $f$,
            asset_column, value_column, source_table, econ_var, asset_type);

            EXECUTE query;
        END LOOP;
    END LOOP;
END
$$;
