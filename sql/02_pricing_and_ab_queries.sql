-- ============================================================================
-- E-COMMERCE PRICE ELASTICITY & EXPERIMENTATION ANALYTICAL QUERIES
-- Target dialect: SQLite 3.31+
-- Schema Alignment: Runs directly against `retail_transactions`, `products`,
-- and `customers` defined in `01_ecommerce_schema.sql` (except Query 1, which
-- audits the raw staging table `raw_retail` prior to warehouse loading).
-- ============================================================================


-- ============================================================================
-- SECTION 1: SQL QUERIES (Audits, Filtering, Joins & Aggregations)
-- ============================================================================

-- QUERY 1: Data Hygiene & Anomaly Audit
-- Note: Runs on the raw staging table `raw_retail` before loading into `01_ecommerce_schema.sql`
SELECT 
    COUNT(*) AS total_raw_rows,
    SUM(CASE WHEN Invoice LIKE 'C%' THEN 1 ELSE 0 END) AS cancelled_invoices,
    SUM(CASE WHEN Quantity <= 0 OR Price <= 0 THEN 1 ELSE 0 END) AS invalid_qty_or_price,
    SUM(CASE WHEN StockCode IN ('POST', 'DOT', 'M', 'BANK CHARGES', 'AMAZONFEE', 'CRUK') THEN 1 ELSE 0 END) AS non_product_fees
FROM raw_retail;

-- QUERY 2: Top Revenue-Generating Geographic Markets
SELECT 
    COALESCE(c.country, 'Unknown') AS country,
    COUNT(DISTINCT t.invoice_no) AS total_orders,
    COUNT(DISTINCT t.customer_id) AS unique_customers,
    ROUND(SUM(t.line_revenue), 2) AS total_revenue,
    ROUND(AVG(t.line_revenue), 2) AS avg_line_revenue
FROM retail_transactions t
LEFT JOIN customers c ON t.customer_id = c.customer_id
GROUP BY COALESCE(c.country, 'Unknown')
HAVING COUNT(DISTINCT t.invoice_no) >= 50
ORDER BY total_revenue DESC;

-- QUERY 3: Candidate SKU Selection for Elasticity Modeling
-- Filters products with >= 150 transactions and >= 15% dynamic price spread.
-- Note: Min/max price spread can be sensitive to single outlier prices or quantity-tier discounts.
SELECT 
    t.stock_code,
    MAX(p.description) AS product_description,
    COUNT(*) AS txn_count,
    ROUND(MIN(t.unit_price), 2) AS min_price,
    ROUND(AVG(t.unit_price), 2) AS mean_price,
    ROUND(MAX(t.unit_price), 2) AS max_price,
    ROUND(((MAX(t.unit_price) - MIN(t.unit_price)) / NULLIF(MIN(t.unit_price), 0)) * 100, 1) AS price_spread_pct
FROM retail_transactions t
INNER JOIN products p ON t.stock_code = p.stock_code
GROUP BY t.stock_code
HAVING COUNT(*) >= 150 
   AND ((MAX(t.unit_price) - MIN(t.unit_price)) / NULLIF(MIN(t.unit_price), 0)) >= 0.15
ORDER BY txn_count DESC
LIMIT 25;


-- ============================================================================
-- SECTION 2: SQL QUERIES (CTEs, Regime Tagging & Basket Metrics)
-- ============================================================================

-- QUERY 4: Observational Price-Regime Comparison (<=90% of Mean vs. Regular)
-- Note: These are observational price regimes, not randomized A/B test groups; full-sample
-- AVG(unit_price) uses future observations (look-ahead) and can be pulled by right-skewed prices.
WITH product_price_benchmark AS (
    SELECT 
        stock_code,
        AVG(unit_price) AS baseline_price
    FROM retail_transactions
    GROUP BY stock_code
)
SELECT 
    CASE 
        WHEN t.unit_price <= 0.90 * b.baseline_price THEN 'Below-Mean Price (<=90%)'
        ELSE 'At/Above 90% of Mean'
    END AS price_regime,
    COUNT(*) AS sample_size_n,
    ROUND(AVG(t.quantity), 2) AS mean_order_qty,
    ROUND(AVG(t.unit_price), 2) AS mean_unit_price,
    ROUND(AVG(t.line_revenue), 2) AS mean_line_revenue
FROM retail_transactions t
INNER JOIN product_price_benchmark b ON t.stock_code = b.stock_code
GROUP BY price_regime;

-- QUERY 5: Order-Level Basket Size & Below-Mean Price Penetration
WITH tagged_lines AS (
    SELECT 
        t.invoice_no,
        t.quantity,
        t.unit_price,
        t.line_revenue AS line_rev,
        CASE 
            WHEN t.unit_price <= 0.90 * AVG(t.unit_price) OVER (PARTITION BY t.stock_code) 
            THEN 1 ELSE 0 
        END AS is_lower_price
    FROM retail_transactions t
),
invoice_level AS (
    SELECT 
        invoice_no,
        MAX(is_lower_price) AS has_lower_price,
        SUM(quantity) AS basket_units,
        SUM(line_rev) AS basket_revenue
    FROM tagged_lines
    GROUP BY invoice_no
)
SELECT 
    CASE 
        WHEN has_lower_price = 1 THEN 'Basket With Below-Mean Price Item' 
        ELSE 'Regular-Price Basket' 
    END AS basket_type,
    COUNT(*) AS total_baskets,
    ROUND(AVG(basket_units), 2) AS avg_units_per_order,
    ROUND(AVG(basket_revenue), 2) AS avg_order_value
FROM invoice_level
GROUP BY has_lower_price;


-- ============================================================================
-- SECTION 3: SQL QUERIES (Window Functions, LAG, Deciles & Panel Prep)
-- ============================================================================

-- QUERY 6: Price-Change Event Detection via LAG() Window Function
-- Note: Online Retail II timestamps are truncated to the minute, so invoice_no and line_id
-- serve as deterministic tie-breakers. Consecutive jumps often reflect wholesale vs. retail buyers
-- rather than a store-wide price reset.
WITH ordered_prices AS (
    SELECT 
        stock_code,
        invoice_no,
        invoice_date,
        unit_price AS current_price,
        quantity AS current_qty,
        LAG(unit_price) OVER (
            PARTITION BY stock_code 
            ORDER BY invoice_date, invoice_no, line_id
        ) AS prev_price,
        LAG(quantity) OVER (
            PARTITION BY stock_code 
            ORDER BY invoice_date, invoice_no, line_id
        ) AS prev_qty
    FROM retail_transactions
    WHERE stock_code = '85123A' -- Top flagship SKU
)
SELECT 
    stock_code,
    invoice_date,
    prev_price,
    current_price,
    ROUND(((current_price - prev_price) / NULLIF(prev_price, 0)) * 100, 1) AS price_change_pct,
    prev_qty,
    current_qty
FROM ordered_prices
WHERE prev_price IS NOT NULL 
  AND ABS(current_price - prev_price) >= 0.25
ORDER BY invoice_date, invoice_no
LIMIT 30;

-- QUERY 7: Price-Tier Decile Elasticity Curve via NTILE(10)
-- Buckets transactions into 10 relative price deciles to inspect non-linear demand curvature.
-- Note: NTILE(10) splits tied relative prices arbitrarily across adjacent decile boundaries.
WITH price_ratios AS (
    SELECT 
        stock_code,
        quantity,
        line_revenue,
        unit_price / NULLIF(AVG(unit_price) OVER (PARTITION BY stock_code), 0) AS relative_price_index
    FROM retail_transactions
),
deciles AS (
    SELECT 
        NTILE(10) OVER (ORDER BY relative_price_index) AS price_decile,
        relative_price_index,
        quantity,
        line_revenue
    FROM price_ratios
)
SELECT 
    price_decile,
    COUNT(*) AS observations,
    ROUND(AVG(relative_price_index), 3) AS avg_relative_price,
    ROUND(AVG(quantity), 2) AS avg_quantity_demanded,
    ROUND(AVG(line_revenue), 2) AS avg_line_revenue
FROM deciles
GROUP BY price_decile
ORDER BY price_decile;

-- QUERY 8: Weekly Product-Level Econometric Panel Extraction
-- Notes on panel construction:
--   1. Aggregates by ISO Monday week-start date (`date(invoice_date, 'weekday 1', '-7 days')`)
--      and filters out boundary partial weeks with < 7 days of store activity.
--   2. Zero-sale weeks are excluded (`HAVING weekly_qty > 0`), so `ROWS BETWEEN 3 PRECEDING`
--      averages the last 4 active sales weeks rather than 4 strict calendar weeks.
--   3. `avg_price` is unweighted across orders (quantity-weighted `weekly_rev / weekly_qty`
--      introduces ratio-correlation bias when regressed directly against `weekly_qty`).
WITH date_bounds AS (
    SELECT 
        date(MIN(invoice_date), 'weekday 1', '-7 days') AS min_week_start,
        date(MAX(invoice_date), 'weekday 1', '-7 days') AS max_week_start
    FROM retail_transactions
),
eligible_skus AS (
    SELECT stock_code
    FROM retail_transactions
    GROUP BY stock_code
    HAVING COUNT(*) >= 150 
       AND ((MAX(unit_price) - MIN(unit_price)) / NULLIF(MIN(unit_price), 0)) >= 0.15
)
SELECT 
    t.stock_code,
    date(t.invoice_date, 'weekday 1', '-7 days') AS week_start,
    strftime('%Y-%W', t.invoice_date) AS year_week,
    MIN(CAST(strftime('%m', t.invoice_date) AS INTEGER)) AS month,
    SUM(t.quantity) AS weekly_qty,
    ROUND(AVG(t.unit_price), 4) AS avg_price,
    ROUND(SUM(t.line_revenue) / NULLIF(SUM(t.quantity), 0), 4) AS qty_weighted_price,
    ROUND(SUM(t.line_revenue), 2) AS weekly_rev,
    COUNT(DISTINCT t.invoice_no) AS order_count,
    ROUND(AVG(SUM(t.quantity)) OVER (
        PARTITION BY t.stock_code 
        ORDER BY date(t.invoice_date, 'weekday 1', '-7 days')
        ROWS BETWEEN 3 PRECEDING AND CURRENT ROW
    ), 2) AS rolling_4_active_w_avg_qty
FROM retail_transactions t
INNER JOIN eligible_skus e ON t.stock_code = e.stock_code
CROSS JOIN date_bounds b
WHERE date(t.invoice_date, 'weekday 1', '-7 days') > b.min_week_start
  AND date(t.invoice_date, 'weekday 1', '-7 days') < b.max_week_start
GROUP BY t.stock_code, week_start, year_week
HAVING weekly_qty > 0 AND avg_price > 0
ORDER BY t.stock_code, week_start;


-- ============================================================================
-- SECTION 4: CAUSAL INFERENCE, CROSS-PRICE & PRE-EXPERIMENT SQL QUERIES
-- ============================================================================

-- QUERY 9 (Causal / RD Prep): Psychological Price Cutoff Window (£1.50 to £2.50)
-- Extracts transactions around the £2.00 threshold to test discontinuous demand drops
SELECT 
    invoice_no,
    stock_code,
    invoice_date,
    unit_price,
    quantity AS order_quantity,
    ROUND(unit_price - 2.00, 4) AS centered_price,
    CASE 
        WHEN unit_price >= 2.00 THEN 'Above Cutoff (>= £2.00)'
        ELSE 'Below Cutoff (< £2.00)'
    END AS rd_treatment_band
FROM retail_transactions
WHERE unit_price BETWEEN 1.50 AND 2.50
ORDER BY unit_price;


-- QUERY 10 (Econometric Control Variable): Weekly Store-Wide Price Index
-- Computes a weekly relative price index across all active SKUs to control for macro/seasonal pricing shifts
WITH sku_baselines AS (
    SELECT 
        stock_code,
        AVG(unit_price) AS sku_mean_price
    FROM retail_transactions
    GROUP BY stock_code
)
SELECT 
    date(t.invoice_date, 'weekday 1', '-7 days') AS week_start,
    strftime('%Y-%W', t.invoice_date) AS year_week,
    COUNT(DISTINCT t.stock_code) AS active_skus,
    ROUND(AVG(t.unit_price / NULLIF(b.sku_mean_price, 0)), 4) AS store_price_index,
    ROUND(SUM(t.line_revenue), 2) AS total_weekly_revenue
FROM retail_transactions t
INNER JOIN sku_baselines b ON t.stock_code = b.stock_code
GROUP BY week_start, year_week
ORDER BY week_start;


-- QUERY 11 (Customer Segmentation): Discount Sensitivity by Buyer Tier (B2C vs. B2B)
-- Separates occasional retail buyers from repeat bulk buyers to prevent wholesale distortion in A/B tests
WITH customer_stats AS (
    SELECT 
        customer_id,
        COUNT(DISTINCT invoice_no) AS total_orders,
        SUM(quantity) AS total_units,
        AVG(quantity) AS avg_line_qty
    FROM retail_transactions
    WHERE customer_id IS NOT NULL
    GROUP BY customer_id
),
tagged_txns AS (
    SELECT 
        t.customer_id,
        t.quantity,
        t.unit_price,
        CASE 
            WHEN t.unit_price <= 0.90 * AVG(t.unit_price) OVER (PARTITION BY t.stock_code) 
            THEN 1 ELSE 0 
        END AS is_lower_price
    FROM retail_transactions t
    WHERE t.customer_id IS NOT NULL
)
SELECT 
    CASE 
        WHEN c.avg_line_qty >= 25 OR c.total_orders >= 20 THEN 'Wholesale / High-Frequency Buyer'
        ELSE 'Standard Retail Buyer'
    END AS buyer_segment,
    COUNT(DISTINCT t.customer_id) AS unique_customers,
    ROUND(AVG(t.is_lower_price) * 100, 2) AS below_mean_price_rate_pct,
    ROUND(AVG(CASE WHEN t.is_lower_price = 1 THEN t.quantity END), 2) AS avg_qty_below_mean_price,
    ROUND(AVG(CASE WHEN t.is_lower_price = 0 THEN t.quantity END), 2) AS avg_qty_regular_price
FROM tagged_txns t
INNER JOIN customer_stats c ON t.customer_id = c.customer_id
GROUP BY buyer_segment;


-- QUERY 12 (Pre-Experiment Power Analysis Input): Baseline Group Means & Population Variance
-- Extracts sample counts, means, and population variance (divide by N) for statsmodels TTestIndPower.
-- Note: Compute unbiased sample variance (ddof=1) directly in pandas to avoid floating-point rounding drift.
WITH regime_tagged AS (
    SELECT 
        quantity,
        CASE 
            WHEN unit_price <= 0.90 * AVG(unit_price) OVER (PARTITION BY stock_code) 
            THEN 'Below-Mean Price (<=90%)'
            ELSE 'At/Above 90% of Mean'
        END AS pricing_regime
    FROM retail_transactions
)
SELECT 
    pricing_regime,
    COUNT(*) AS n_observations,
    ROUND(AVG(quantity), 4) AS sample_mean,
    ROUND(AVG(quantity * quantity) - AVG(quantity) * AVG(quantity), 4) AS pop_variance,
    ROUND(SQRT(AVG(quantity * quantity) - AVG(quantity) * AVG(quantity)), 4) AS pop_std_dev
FROM regime_tagged
GROUP BY pricing_regime;