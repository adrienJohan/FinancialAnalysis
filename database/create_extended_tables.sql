
DROP TABLE IF EXISTS PriceVolatility, EconomicImpact, SectorData, PriceTrends, CorrelationMatrix CASCADE;


CREATE TABLE PriceVolatility (
    volatility_id SERIAL PRIMARY KEY,
    ticker VARCHAR(10) NOT NULL,
    timestamp TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    daily_volatility NUMERIC(20, 6),
    CONSTRAINT idx_ticker_timestamp_vol UNIQUE (ticker, timestamp),
    FOREIGN KEY (ticker, timestamp) REFERENCES Prices (ticker, timestamp)
);


CREATE TABLE EconomicImpact (
    impact_id SERIAL PRIMARY KEY,
    economic_timestamp TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    ticker VARCHAR(10),
    pair VARCHAR(20),
    price_change_next_day NUMERIC(20, 6),
    rate_change_next_day NUMERIC(20, 6),
    interest_rate_change NUMERIC(20, 6),
    inflation_rate_change NUMERIC(20, 6),
    FOREIGN KEY (economic_timestamp) REFERENCES EconomicData (timestamp)

);


CREATE TABLE SectorData (
    ticker VARCHAR(10) PRIMARY KEY,
    sector VARCHAR(50) NOT NULL,
    industry VARCHAR(50) NOT NULL
);


CREATE TABLE PriceTrends (
    trend_id SERIAL PRIMARY KEY,
    ticker VARCHAR(10) NOT NULL,
    timestamp TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    trend NUMERIC(20, 6),
    seasonal NUMERIC(20, 6),
    residual NUMERIC(20, 6),
    CONSTRAINT idx_ticker_timestamp_trend UNIQUE (ticker, timestamp),
    FOREIGN KEY (ticker, timestamp) REFERENCES Prices (ticker, timestamp)
);


CREATE TABLE CorrelationMatrix (
    correlation_id SERIAL PRIMARY KEY,
    asset_type VARCHAR(10) NOT NULL,
    asset_name VARCHAR(20) NOT NULL,
    metric VARCHAR(50) NOT NULL,
    correlation NUMERIC(15, 6),
    window_start TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    window_end TIMESTAMP WITHOUT TIME ZONE NOT NULL
);