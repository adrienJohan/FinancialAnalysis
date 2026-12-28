DROP FUNCTION IF EXISTS get_prices_by_period(TEXT);

CREATE OR REPLACE FUNCTION get_prices_by_period(period TEXT)
RETURNS TABLE (
    source TEXT,
    ticker_or_pair TEXT,
    ts TIMESTAMP WITHOUT TIME ZONE,
    close_or_rate NUMERIC
) AS $$
BEGIN
    RETURN QUERY

    -- Bloc Prices
    SELECT
        'Price'::TEXT AS source,
        p.ticker::TEXT AS ticker_or_pair,
        p.timestamp AS ts,
        p.close AS close_or_rate
    FROM Prices p
    JOIN (
        SELECT ticker, MAX(timestamp) AS max_ts
        FROM Prices
        GROUP BY ticker
    ) last_dates ON p.ticker = last_dates.ticker
    WHERE p.timestamp >= last_dates.max_ts -
        CASE 
            WHEN lower(period) = 'day' THEN INTERVAL '1 day'
            WHEN lower(period) = 'week' THEN INTERVAL '7 days'
            WHEN lower(period) = 'month' THEN INTERVAL '30 days'
            ELSE INTERVAL '1 day'
        END

    UNION ALL

    -- Bloc Forex
    SELECT
        'Forex'::TEXT AS source,
        f.pair::TEXT AS ticker_or_pair,
        f.timestamp AS ts,
        f.rate AS close_or_rate
    FROM ForexData f
    JOIN (
        SELECT pair, MAX(timestamp) AS max_ts
        FROM ForexData
        GROUP BY pair
    ) last_dates_fx ON f.pair = last_dates_fx.pair
    WHERE f.timestamp >= last_dates_fx.max_ts -
        CASE 
            WHEN lower(period) = 'day' THEN INTERVAL '1 day'
            WHEN lower(period) = 'week' THEN INTERVAL '7 days'
            WHEN lower(period) = 'month' THEN INTERVAL '30 days'
            ELSE INTERVAL '1 day'
        END;
END;
$$ LANGUAGE plpgsql;
