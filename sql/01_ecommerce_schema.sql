-- ============================================================================
-- E-COMMERCE PRICING & EXPERIMENTATION RELATIONAL WAREHOUSE SCHEMA
-- Target dialect: SQLite 3.31+ (requires PRAGMA foreign_keys = ON and STORED generated columns)
-- ============================================================================

PRAGMA foreign_keys = ON;

-- 1. Dimension Table: Product Catalog (SKUs)
CREATE TABLE IF NOT EXISTS products (
    stock_code VARCHAR(20) PRIMARY KEY,
    description VARCHAR(255) NOT NULL,
    baseline_unit_price DECIMAL(10, 4) NOT NULL CHECK (baseline_unit_price > 0),
    elasticity_segment VARCHAR(30) DEFAULT 'Unclassified'
);

-- 2. Dimension Table: Customers & Geographic Markets
CREATE TABLE IF NOT EXISTS customers (
    customer_id VARCHAR(20) PRIMARY KEY,
    country VARCHAR(60) NOT NULL DEFAULT 'United Kingdom',
    first_purchase_date TIMESTAMP
);

-- 3. Fact Table: Retail Line-Item Transactions (Linked via Foreign Keys)
CREATE TABLE IF NOT EXISTS retail_transactions (
    line_id INTEGER PRIMARY KEY AUTOINCREMENT,
    invoice_no VARCHAR(20) NOT NULL,
    stock_code VARCHAR(20) NOT NULL,
    customer_id VARCHAR(20),
    invoice_date TIMESTAMP NOT NULL,
    quantity INT NOT NULL CHECK (quantity > 0),
    unit_price DECIMAL(10, 4) NOT NULL CHECK (unit_price > 0),
    line_revenue DECIMAL(12, 4) GENERATED ALWAYS AS (quantity * unit_price) STORED,
    FOREIGN KEY (stock_code) REFERENCES products(stock_code) ON DELETE RESTRICT,
    FOREIGN KEY (customer_id) REFERENCES customers(customer_id) ON DELETE SET NULL
);

-- Performance Indexes for Fast Time-Series & Price-Regime Filtering
CREATE INDEX IF NOT EXISTS idx_tx_stock_date ON retail_transactions(stock_code, invoice_date);
CREATE INDEX IF NOT EXISTS idx_tx_invoice ON retail_transactions(invoice_no);