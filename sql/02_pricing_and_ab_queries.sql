-- ============================================================================
-- E-COMMERCE PRICE ELASTICITY & A/B TESTING ANALYTICAL QUERIES
-- Source Table: `retail_transactions` (loaded from cleaned Online Retail II)
-- ============================================================================

-- ============================================================================
-- SECTION 1: BASIC SQL QUERIES (Audits, Filtering, Joins & Aggregations)
-- ============================================================================

-- QUERY 1 (Basic): Data Hygiene & Anomaly Audit
-- Counts valid retail rows vs. cancelled invoices ('C%'), non-positive prices, and fee codes
SELECT 
    COUNT(*) AS total_raw_rows,
    SUM(CASE WHEN Invoice LIKE 'C%' THEN 1 ELSE 0 END) AS cancelled_invoices,
    SUM(CASE WHEN Quantity <= 0 OR Price <= 0 THEN 1 ELSE 0 END) AS invalid_qty_or_price,
    SUM(CASE WHEN StockCode IN ('POST', 'DOT', 'M', 'BANK CHARGES', 'AMAZONFEE', 'CRUK') THEN 1 ELSE 0 END) AS non_product_fees
FROM raw_retail;

-- QUERY 2 (Basic): Top Revenue-Generating Geographic Markets
SELECT 
    Country,
    COUNT(DISTINCT Invoice) AS total_orders,
    COUNT(DISTINCT "Customer ID") AS unique_customers,
    ROUND(SUM(Quantity * Price), 2) AS total_revenue,
    ROUND(AVG(Quantity * Price), 2) AS avg_line_revenue
FROM retail_transactions
GROUP BY Country
HAVING COUNT(DISTINCT Invoice) >= 50
ORDER BY total_revenue DESC;

-- QUERY 3 (Basic): Candidate SKU Selection for Elasticity Modeling
-- Filters products with >= 150 transactions and >= 15% dynamic price spread
SELECT 
    StockCode,
    MAX(Description) AS product_description,
    COUNT(*) AS txn_count,
    ROUND(MIN(Price), 2) AS min_price,
    ROUND(AVG(Price), 2) AS mean_price,
    ROUND(MAX(Price), 2) AS max_price,
    ROUND(((MAX(Price) - MIN(Price)) / NULLIF(MIN(Price), 0)) * 100, 1) AS price_spread_pct
FROM retail_transactions
GROUP BY StockCode
HAVING COUNT(*) >= 150 
   AND ((MAX(Price) - MIN(Price)) / MIN(Price)) >= 0.15
ORDER BY txn_count DESC
LIMIT 25;


-- ============================================================================
-- SECTION 2: INTERMEDIATE SQL QUERIES (CTEs, Cohort Tagging & Basket Metrics)
-- ============================================================================

-- QUERY 4 (Intermediate): A/B Promotional Regime Classification (>=10% Discount vs. Regular)
-- Compares each transaction's unit price against the product's historical average price
WITH product_price_benchmark AS (
    SELECT 
        StockCode,
        AVG(Price) AS baseline_price
    FROM retail_transactions
    GROUP BY StockCode
)
SELECT 
    CASE 
        WHEN t.Price <= 0.90 * b.baseline_price THEN 'Treatment: Discounted (>=10% Off)'
        ELSE 'Control: Regular Price'
    END AS ab_group,
    COUNT(*) AS sample_size_n,
    ROUND(AVG(t.Quantity), 2) AS mean_order_qty,
    ROUND(AVG(t.Price), 2) AS mean_unit_price,
    ROUND(AVG(t.Quantity * t.Price), 2) AS mean_line_revenue
FROM retail_transactions t
INNER JOIN product_price_benchmark b ON t.StockCode = b.StockCode
GROUP BY ab_group;

-- QUERY 5 (Intermediate): Order-Level Basket Size & Discount Penetration
WITH tagged_lines AS (
    SELECT 
        t.Invoice,
        t.Quantity,
        t.Price,
        t.Quantity * t.Price AS line_rev,
        CASE WHEN t.Price <= 0.90 * AVG(t.Price) OVER (PARTITION BY t.StockCode) THEN 1 ELSE 0 END AS is_discounted
    FROM retail_transactions t
)
SELECT 
    CASE WHEN MAX(is_discounted) = 1 THEN 'Basket With Discounted Item' ELSE 'Full-Price Basket' END AS basket_type,
    COUNT(DISTINCT Invoice) AS total_baskets,
    ROUND(AVG(basket_units), 2) AS avg_units_per_order,
    ROUND(AVG(basket_revenue), 2) AS avg_order_value
FROM (
    SELECT Invoice, MAX(is_discounted) AS is_discounted, SUM(Quantity) AS basket_units, SUM(line_rev) AS basket_revenue
    FROM tagged_lines
    GROUP BY Invoice
) sub
GROUP BY basket_type;


-- ============================================================================
-- SECTION 3: ADVANCED SQL QUERIES (Window Functions, LAG, Deciles & Panel Prep)
-- ============================================================================

-- QUERY 6 (Advanced): Price-Change Event Detection via LAG() Window Function
-- Tracks exact timestamps when a SKU's price dropped or increased between consecutive orders
WITH ordered_prices AS (
    SELECT 
        StockCode,
        InvoiceDate,
        Price AS current_price,
        Quantity AS current_qty,
        LAG(Price) OVER (PARTITION BY StockCode ORDER BY InvoiceDate) AS prev_price,
        LAG(Quantity) OVER (PARTITION BY StockCode ORDER BY InvoiceDate) AS prev_qty
    FROM retail_transactions
    WHERE StockCode = '85123A' -- Top flagship SKU
)
SELECT 
    StockCode,
    InvoiceDate,
    prev_price,
    current_price,
    ROUND(((current_price - prev_price) / NULLIF(prev_price, 0)) * 100, 1) AS price_change_pct,
    prev_qty,
    current_qty
FROM ordered_prices
WHERE prev_price IS NOT NULL 
  AND ABS(current_price - prev_price) >= 0.25
ORDER BY InvoiceDate
LIMIT 30;

-- QUERY 7 (Advanced): Price-Tier Decile Elasticity Curve via NTILE(10)
-- Buckets transactions into 10 relative price deciles to inspect non-linear demand curvature
WITH price_ratios AS (
    SELECT 
        StockCode,
        Quantity,
        Price,
        Price / NULLIF(AVG(Price) OVER (PARTITION BY StockCode), 0) AS relative_price_index
    FROM retail_transactions
),
deciles AS (
    SELECT 
        NTILE(10) OVER (ORDER BY relative_price_index) AS price_decile,
        relative_price_index,
        Quantity,
        Quantity * Price AS revenue
    FROM price_ratios
)
SELECT 
    price_decile,
    COUNT(*) AS observations,
    ROUND(AVG(relative_price_index), 3) AS avg_relative_price,
    ROUND(AVG(Quantity), 2) AS avg_quantity_demanded,
    ROUND(AVG(revenue), 2) AS avg_line_revenue
FROM deciles
GROUP BY price_decile
ORDER BY price_decile;

-- QUERY 8 (Advanced): Weekly Product-Level Econometric Panel Extraction
-- Builds the exact longitudinal panel dataset exported to Notebook 3 for Log-Log OLS
WITH eligible_skus AS (
    SELECT StockCode
    FROM retail_transactions
    GROUP BY StockCode
    HAVING COUNT(*) >= 150 
       AND ((MAX(Price) - MIN(Price)) / MIN(Price)) >= 0.15
)
SELECT 
    t.StockCode,
    strftime('%Y-%W', t.InvoiceDate) AS year_week,
    CAST(strftime('%m', t.InvoiceDate) AS INTEGER) AS month,
    SUM(t.Quantity) AS weekly_qty,
    ROUND(AVG(t.Price), 4) AS avg_price,
    ROUND(SUM(t.Quantity * t.Price), 2) AS weekly_rev,
    COUNT(DISTINCT t.Invoice) AS order_count,
    ROUND(AVG(SUM(t.Quantity)) OVER (
        PARTITION BY t.StockCode 
        ORDER BY strftime('%Y-%W', t.InvoiceDate) 
        ROWS BETWEEN 3 PRECEDING AND CURRENT ROW
    ), 2) AS rolling_4w_avg_qty
FROM retail_transactions t
INNER JOIN eligible_skus e ON t.StockCode = e.StockCode
GROUP BY t.StockCode, year_week
HAVING weekly_qty > 0 AND avg_price > 0
ORDER BY t.StockCode, year_week;


-- ============================================================================
-- SECTION 4: CAUSAL INFERENCE, CROSS-PRICE & PRE-EXPERIMENT SQL QUERIES
-- ============================================================================

-- QUERY 9 (Causal / RD Prep): Psychological Price Cutoff Window (£1.50 to £2.50)
-- Extracts transactions around the £2.00 threshold to test discontinuous demand drops
SELECT 
    Invoice,
    StockCode,
    InvoiceDate,
    Price AS unit_price,
    Quantity AS order_quantity,
    ROUND(Price - 2.00, 4) AS centered_price,
    CASE 
        WHEN Price >= 2.00 THEN 'Above Cutoff (>= £2.00)'
        ELSE 'Below Cutoff (< £2.00)'
    END AS rd_treatment_band
FROM retail_transactions
WHERE Price BETWEEN 1.50 AND 2.50
ORDER BY Price;


-- QUERY 10 (Econometric Control Variable): Weekly Store-Wide Price Index
-- Computes a weekly relative price index across all active SKUs to control for macro/seasonal pricing shifts
WITH sku_baselines AS (
    SELECT 
        StockCode,
        AVG(Price) AS sku_mean_price
    FROM retail_transactions
    GROUP BY StockCode
)
SELECT 
    strftime('%Y-%W', t.InvoiceDate) AS year_week,
    COUNT(DISTINCT t.StockCode) AS active_skus,
    ROUND(AVG(t.Price / NULLIF(b.sku_mean_price, 0)), 4) AS store_price_index,
    ROUND(SUM(t.Quantity * t.Price), 2) AS total_weekly_revenue
FROM retail_transactions t
INNER JOIN sku_baselines b ON t.StockCode = b.StockCode
GROUP BY year_week
ORDER BY year_week;


-- QUERY 11 (Customer Segmentation): Discount Sensitivity by Buyer Tier (B2C vs. B2B)
-- Separates occasional retail buyers from repeat bulk buyers to prevent wholesale distortion in A/B tests
WITH customer_stats AS (
    SELECT 
        "Customer ID" AS customer_id,
        COUNT(DISTINCT Invoice) AS total_orders,
        SUM(Quantity) AS total_units,
        AVG(Quantity) AS avg_line_qty
    FROM retail_transactions
    WHERE "Customer ID" IS NOT NULL
    GROUP BY "Customer ID"
),
tagged_txns AS (
    SELECT 
        t."Customer ID" AS customer_id,
        t.Quantity,
        t.Price,
        CASE WHEN t.Price <= 0.90 * AVG(t.Price) OVER (PARTITION BY t.StockCode) THEN 1 ELSE 0 END AS is_discounted
    FROM retail_transactions t
    WHERE t."Customer ID" IS NOT NULL
)
SELECT 
    CASE 
        WHEN c.avg_line_qty >= 25 OR c.total_orders >= 20 THEN 'Wholesale / High-Frequency Buyer'
        ELSE 'Standard Retail Buyer'
    END AS buyer_segment,
    COUNT(DISTINCT t.customer_id) AS unique_customers,
    ROUND(AVG(t.is_discounted) * 100, 2) AS discount_adoption_rate_pct,
    ROUND(AVG(CASE WHEN t.is_discounted = 1 THEN t.Quantity END), 2) AS avg_qty_discounted,
    ROUND(AVG(CASE WHEN t.is_discounted = 0 THEN t.Quantity END), 2) AS avg_qty_regular
FROM tagged_txns t
INNER JOIN customer_stats c ON t.customer_id = c.customer_id
GROUP BY buyer_segment;


-- QUERY 12 (Pre-Experiment Power Analysis Input): Baseline Group Means & Pooled Variance
-- Extracts exact sample counts, means, and variances required for statsmodels TTestIndPower
WITH regime_tagged AS (
    SELECT 
        Quantity,
        CASE 
            WHEN Price <= 0.90 * AVG(Price) OVER (PARTITION BY StockCode) THEN 'Discounted'
            ELSE 'Regular'
        END AS pricing_regime
    FROM retail_transactions
)
SELECT 
    pricing_regime,
    COUNT(*) AS n_observations,
    ROUND(AVG(Quantity), 4) AS sample_mean,
    ROUND(AVG(Quantity * Quantity) - AVG(Quantity) * AVG(Quantity), 4) AS sample_variance,
    ROUND(SQRT(AVG(Quantity * Quantity) - AVG(Quantity) * AVG(Quantity)), 4) AS sample_std_dev
FROM regime_tagged
GROUP BY pricing_regime;
