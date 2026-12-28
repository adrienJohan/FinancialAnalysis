
CREATE TABLE Prices (
    price_id SERIAL PRIMARY KEY,
    ticker VARCHAR(10) NOT NULL,
    timestamp TIMESTAMP NOT NULL,
    open NUMERIC(20,6),
    high NUMERIC(20,6),
    low NUMERIC(20,6),
    close NUMERIC(20,6),
    volume NUMERIC(20,2),
    CONSTRAINT idx_ticker_timestamp UNIQUE (ticker, timestamp)
);


CREATE TABLE ForexData (
    forex_id SERIAL PRIMARY KEY,
    pair VARCHAR(20) NOT NULL,
    timestamp TIMESTAMP NOT NULL,
    open NUMERIC(15,6),
    high NUMERIC(15,6),
    low NUMERIC(15,6),
    rate NUMERIC(15,6),
    CONSTRAINT idx_pair_timestamp UNIQUE (pair, timestamp)
);


CREATE TABLE EconomicData (
    timestamp TIMESTAMP PRIMARY KEY,
    inflation_rate NUMERIC(5,2),
    interest_rate NUMERIC(5,2),
    unemployment_rate NUMERIC(5,2),
    treasury_10y NUMERIC(5,2),
    treasury_2y NUMERIC(5,2),
    usd_aud_rate NUMERIC(5,2),
    yield_spread_10y_2y NUMERIC(5,2)
);


CREATE INDEX idx_prices_ticker ON Prices (ticker);
CREATE INDEX idx_prices_timestamp ON Prices (timestamp);
CREATE INDEX idx_forex_pair ON ForexData (pair);
CREATE INDEX idx_forex_timestamp ON ForexData (timestamp);
CREATE INDEX idx_economic_timestamp ON EconomicData (timestamp);






