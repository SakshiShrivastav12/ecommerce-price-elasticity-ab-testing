# E-Commerce Pricing: Elasticity, Price Regimes, and Experiment Planning
### An exploratory statistical and econometric analysis of UCI Online Retail II

How do purchased quantities vary with recorded unit prices across products, and
what fails when observational retail logs are analysed as if they were a
randomized pricing experiment?

Using `993,972` cleaned transaction line items from the UCI Online Retail II
dataset (`1,067,371` raw rows), this project builds a SQLite and Python pipeline
covering data hygiene, price-regime comparisons, sample-size planning for a
future experiment, log-log price elasticity modelling, regression diagnostics,
and an exploratory price-threshold check at £2.00.

Because prices were not randomly assigned, all estimates represent
**observational associations**, not established causal effects.

**Status:** Core SQL queries and notebooks (01–04) are implemented. Schema
alignment, median price-regime checks, invoice-cluster bootstrapping,
SKU-clustered inference, and £2.00 threshold validity checks are currently under
revision.

---

## Problem Statement

Store-wide averages obscure key features of transaction logs: quantities are
heavily right-skewed, multiple line items share the same invoice, unit prices
vary by product and buyer tier, and huge sample sizes produce small p-values
even when confounding is severe.

This project investigates four questions:

1. How do line-item quantities differ between lower-priced and regular-priced
   records, and how sensitive is that gap to how the baseline price is defined?
2. What sample size would be needed to run a properly powered randomized pricing
   experiment in the future?
3. How strongly is weekly unit volume associated with unit price overall and
   across individual SKUs?
4. Does an apparent quantity drop at the £2.00 mark satisfy basic
   regression-discontinuity (RD) identification assumptions?

---

## Data and Scope

| Item | Details |
|---|---|
| Dataset | Online Retail II (UCI Machine Learning Repository) |
| Raw records | 1,067,371 rows (8 columns) |
| Cleaning applied | Removed cancellations (`C%`), `Quantity <= 0` or `Price <= 0`, selected fee codes (`POST`, `DOT`, `M`, `BANK CHARGES`, `AMAZONFEE`, `CRUK`), exact duplicates, and the **top 1% of line-item quantities** (`q99 = [add value]`) |
| Cleaned records | 993,972 line items (9 columns) |
| Panel eligibility | SKUs with ≥ 150 transactions and ≥ 15% min–max price spread |
| Panel frequency | Weekly SKU aggregates (`strftime('%Y-%W')`, active selling weeks only) |
| Panel size | `[add SKU-week row count]` rows across `[add unique SKU count]` SKUs |

### Data source

- **UCI Online Retail II:** Chen, D. (2019). *Online Retail II* [Dataset]. UCI
  Machine Learning Repository. — [add exact download URL and access date].

### Important dataset context

Online Retail II comes from a UK-based retailer serving both individual shoppers
and wholesale buyers. Two characteristics directly affect interpretation:

- **Extreme upper unit prices:** Several high-volume SKUs contain high upper
  price points relative to their typical price (for example, `84879` spans
  £1.35 to £26.04; `21212` spans £0.42 to £5.00; `20725` spans £1.44 to £8.33).
- **Bulk quantity tiers:** Lower unit prices often reflect larger wholesale
  orders rather than store-wide promotional markdowns, introducing reverse
  causality between quantity and price.

---

## What I Did

### 1. Data cleaning, SQL modelling, and distribution checks (`sql/` + Notebook 01)

- Cleaned the raw CSV (`1,067,371` → `993,972` rows), dropping cancellations,
  non-positive entries, selected fee codes, exact duplicates, and the top 1% of
  `Quantity` (excluded rather than winsorized).
- Drafted a normalized 3-table SQLite 3.31+ schema (`products`, `customers`,
  `retail_transactions`) alongside 12 analytical queries covering hygiene audits,
  market summaries, `LAG()` price-change tracking, `NTILE(10)` relative-price
  deciles, buyer-tier segmentation, and weekly panel construction.
- Inspected quantity skewness and ran Shapiro–Wilk (on a random subsample of
  `4,500` rows) and Anderson–Darling tests.
- Built `clean_retail_transactions.csv` and `weekly_product_panel.csv`.

*Note: Queries in `sql/02_pricing_and_ab_queries.sql` currently reference the
raw flat staging-table column names (`TitleCase`) rather than the `snake_case`
columns in `sql/01_ecommerce_schema.sql`.*

### 2. Future experiment planning and price-regime comparison (Notebook 02)

- Computed required sample sizes per group (`TTestIndPower`, two-sided,
  α = 0.05, power = 0.80 and 0.90) to plan a **future** randomized pricing test.
- Compared line-item quantities for rows priced at `≤ 90%` of each SKU's mean
  price against higher-priced rows using Mann–Whitney U (with rank-biserial
  effect size), Welch's t-test (as a parametric reference), and bootstrap
  resampling.

### 3. Log-log price elasticity modelling (Notebook 03)

- Fitted a pooled fixed-effects log-log regression (`ln_qty ~ ln_price +
  ln_orders + C(month) + C(StockCode)`) with `HC3` robust standard errors.
- Fitted separate weekly log-log regressions (`ln_qty ~ ln_price + C(month)`,
  `HC3` SEs) for 15 SKUs with 104 active weeks each and plotted 95% confidence
  intervals as a forest plot.

### 4. Diagnostics and exploratory £2.00 price-threshold check (Notebook 04)

- Checked heteroskedasticity (Breusch–Pagan), variance inflation factors (VIF),
  residual Q-Q shape, and Cook's distance on an unadjusted specification
  (`ln_qty ~ ln_price + ln_orders + month`).
- Examined quantity differences across the £2.00 unit-price mark inside the
  `£1.50–£2.50` transaction window.

---

## Main Results (Documented Run)

### 1. Quantity distribution diagnostics (Notebook 01)

| Diagnostic | Scope | Statistic | Note |
|---|---|---:|---|
| Skewness (`Quantity`) | Full cleaned (`n = 993,972`) | 4.06 | Strongly right-skewed even after excluding top 1% |
| Shapiro–Wilk | Random subsample (`n = 4,500`) | `W = 0.5647` (`p < 0.001`) | Rejects normality |
| Anderson–Darling | Full cleaned (`n = 993,972`) | `A² = 122,812.52` | 5% critical value = `0.752` |

With >400,000 rows per group, normality rejections alone do not prevent comparing
means; medians and rank statistics are reported alongside means because heavy
skewness makes the mean sensitive to large orders, while within-invoice
clustering requires clustered inference.

### 2. Observational price-regime comparison (Notebook 02)

| Regime (mean benchmark) | Line items (`n`) | Share | Mean qty | Median qty |
|---|---:|---:|---:|---:|
| Below-mean (`≤ 90%` of SKU mean) | 574,857 | 57.8% | 10.55 | 6.0 |
| Regular (`> 90%` of SKU mean) | 419,115 | 42.2% | 4.60 | 2.0 |
| **Difference (Below − Regular)** | — | — | **+5.95 (+129.5%)** | **+4.0** |

- **Mann–Whitney U (line-level):** `U = 169,375,332,963`, `p < 0.001`,
  rank-biserial `r = 0.406` (reflects stochastic ordering, not mean equality).
- **Welch's t-test (unclustered reference):** `t = 260.01`, `p < 0.001`.
- **Bootstrap 95% CI (initial run):** `[+5.75, +6.20]` units. **Important
  caveat:** the initial code ran 5,000 resamples on a **20,000-row-per-group
  subsample** rather than the full table, and treated line items as independent.
  *Invoice-cluster full-sample CI: `[update after rerun]`.*
- **Baseline caveat:** Flagging **57.8%** of all rows as "discounted" shows that
  extreme high prices inflate SKU means and push ordinary transactions below
  `0.90 × mean`. *Median-benchmark comparison: `[update after rerun]`.*

### 3. Pre-experiment power analysis (for a future test)

Two-sided independent-samples comparison (`α = 0.05`, `power = 0.80`):

- Small standardized effect (`d = 0.15`): **699 independent units per group**
- Modest standardized effect (`d = 0.20`): **394 independent units per group**

*An actual test should randomize at the customer or invoice level and account
for heavy-tailed variance.*

### 4. Log-log elasticity estimates (Notebook 03)

| Specification | `ln_price` coef | 95% CI | SE type | R² | Note |
|---|---:|---|---|---:|---|
| Pooled FE (with `ln_orders`, `C(month)`) | −1.164 | `[−1.183, −1.145]` | HC3 | 0.820 | Controls for `ln_orders` (blocks order-count margin); ignores within-SKU serial correlation |
| Pooled FE (total qty, no `ln_orders`) | `[update]` | `[update]` | SKU-clustered | `[update]` | Planned primary specification |

Across the **initial 15 SKUs** (104 active weeks each, `HC3` SEs):

- **3 SKUs** had 95% CIs strictly below `−1.0`: `20914` (−4.218), `15056BL`
  (−2.690), and `20675` (−2.497).
- **7 SKUs** had negative slopes whose 95% CIs crossed `−1.0`.
- **5 SKUs** had 95% CIs crossing `0.0` (`20726`, `20970`, `20728`, `20724`,
  `20723`; `p > 0.05`).

*Caveat: `value_counts().head(15)` broke 104-week ties alphabetically rather
than ranking by revenue. Revenue-ranked estimates using Newey–West HAC SEs and
FDR adjustment are part of the pending update.*

### 5. Diagnostics and £2.00 price-threshold check (Notebook 04)

- **Unadjusted model diagnostics (`ln_qty ~ ln_price + ln_orders + month`):**
  Breusch–Pagan `LM = 13,712.53` (`p < 0.001`), rejecting constant variance;
  VIFs between `1.00` and `1.03` (low collinearity among continuous predictors).
  Diagnostics directly on the fixed-effects residuals (including within-SKU
  lag-1 autocorrelation) are pending update.
- **Unadjusted £2.00 threshold (`£1.50–£2.50` window, `HC3`, no SKU FE):**
  Mean line-item quantity is **−2.10 units** lower at/above £2.00 (`p < 0.001`).
  **Not interpreted as a causal RD effect:** prices are discrete and chosen by
  the retailer, different SKUs appear on each side of £2.00, and customer types
  may differ across the cutoff. *Within-SKU check: `[update after rerun]`.*

---

## Visuals

| Figure | Description |
|---|---|
| `visuals/figures/01_distribution_and_regime_eda.png` | Right-skewed line-item quantity distribution and boxplot by price regime |
| `visuals/figures/02_ab_power_analysis_curve.png` | Required sample size vs. minimum detectable effect (`d`) |
| `visuals/figures/03_bootstrap_lift_distribution.png` | Bootstrap distribution of mean quantity difference |
| `visuals/figures/04_product_price_elasticity_forest.png` | SKU-level elasticity estimates with 95% confidence intervals |
| `visuals/figures/05_gauss_markov_diagnostics.png` | Residual vs. fitted, normal Q-Q, and influence diagnostics |
| `visuals/figures/06_regression_discontinuity_cutoff.png` | Exploratory quantity jump around the £2.00 price threshold |

---

## Conclusions

Recorded unit prices and purchased quantities are strongly negatively associated
in Online Retail II, and individual products differ substantially once
confidence intervals are examined alongside point estimates.

Equally important, auditing the pipeline highlights why observational retail
data produces misleadingly confident pricing claims: mean-based discount rules
over-flag regular sales when upper price outliers exist, controlling for
`ln_orders` changes what elasticity measures, `HC3` SEs ignore within-SKU time
dependence, and naive threshold regressions across different products do not
identify causal charm-pricing effects.

Because unit costs (`COGS`) are not present in this dataset, the results describe
**volume and revenue associations** and inform hypotheses for future controlled
experiments—they do not identify profit-maximising discounts.

---

## Limitations

- **Endogenous pricing & bulk tiers:** Quantity discounts create reverse
  causality (larger orders receive lower unit prices), making observational
  elasticity estimates appear steeper.
- **No unit cost (`COGS`) data:** Elasticity steeper than `−1` increases
  revenue, not necessarily profit margin.
- **Outcome-based truncation:** Excluding the top 1% of `Quantity` truncates the
  dependent variable and can attenuate slopes; untruncated sensitivity checks
  are required.
- **Mean-price sensitivity:** Using full-sample `AVG(Price)` introduces
  look-ahead bias and is distorted by extreme unit-price entries.
- **Dependence across rows:** Multiple line items share one invoice, customer,
  and SKU; unclustered tests and line-level resampling understate uncertainty.
- **Active weeks only & stub weeks:** Dropping zero-sale weeks omits periods of
  zero demand, and `strftime('%Y-%W')` creates partial year-boundary weeks.
- **Non-causal threshold comparison:** Discrete, retailer-chosen prices and
  cross-SKU composition changes break regression-discontinuity assumptions.
- **SQL schema vs. query mismatch:** `02_pricing_and_ab_queries.sql` queries
  flat raw column names rather than the normalized `01_ecommerce_schema.sql`
  schema (and Query 5 needs the outer `MAX()` grouping fixed).

---

## Future Work

### Immediate validation updates
- [ ] Log full row-by-row cleaning attrition, inspect extreme upper unit prices,
      and audit extra non-product `StockCode` values.
- [ ] Re-run price-regime comparisons using **SKU medians** and an exact
      full-sample **invoice-cluster bootstrap**.
- [ ] Replace `strftime('%Y-%W')` with exact Monday week-starts to eliminate
      partial year-boundary stub weeks.
- [ ] Decompose pooled elasticity into `ln(orders)` and `ln(qty/order)` with
      SKU-clustered SEs, plus an untruncated sensitivity check.
- [ ] Rank the top 15 SKUs by **total revenue**, use Newey–West HAC SEs, apply
      FDR multiple-testing adjustment, and classify using 95% CIs.
- [ ] Run residual diagnostics on the actual fixed-effects model (including
      within-SKU lag-1 autocorrelation).
- [ ] Add price-heaping, SKU-overlap, covariate-continuity, bandwidth, and
      within-SKU fixed-effects checks at £2.00.
- [ ] Align `02_pricing_and_ab_queries.sql` column names with
      `01_ecommerce_schema.sql` and fix Query 5's aggregation syntax.

### Longer-term extensions
- [ ] Include zero-sale weeks using Poisson pseudo-maximum likelihood (PPML).
- [ ] Model cross-price relationships among frequently co-purchased SKUs.
- [ ] Estimate causal pricing effects using a randomized experiment or an
      exogenous cost/tax change.

---

## Repository Structure

```text
ecommerce-price-elasticity-ab-testing/
├── data/
│   ├── raw/                  # online_retail_II.csv (not tracked in Git)
│   └── processed/            # Cleaned transactions & weekly product panel
├── notebooks/
│   ├── 01_...ipynb           # SQL hygiene, regime tagging & distribution checks
│   ├── 02_...ipynb           # Power analysis & observational regime comparison
│   ├── 03_...ipynb           # Log-log elasticity modelling
│   └── 04_...ipynb           # Diagnostics & £2.00 threshold analysis
├── sql/
│   ├── 01_ecommerce_schema.sql
│   └── 02_pricing_and_ab_queries.sql
├── visuals/
│   └── figures/
│       ├── 01_distribution_and_regime_eda.png
│       ├── 02_ab_power_analysis_curve.png
│       ├── 03_bootstrap_lift_distribution.png
│       ├── 04_product_price_elasticity_forest.png
│       ├── 05_gauss_markov_diagnostics.png
│       └── 06_regression_discontinuity_cutoff.png
├── .gitignore
├── LICENSE
├── requirements.txt
└── README.md
```

---

## Reproduce the Analysis

```bash
git clone https://github.com/SakshiShrivastav12/ecommerce-price-elasticity-ab-testing.git
cd ecommerce-price-elasticity-ab-testing
python -m venv .venv

# Windows PowerShell
.\.venv\Scripts\Activate.ps1

# macOS / Linux
source .venv/bin/activate

python -m pip install -r requirements.txt
python -m pip install jupyterlab
```

Download `online_retail_II.csv` from the UCI Machine Learning Repository into
`data/raw/`, then launch `jupyter lab` and run notebooks **01 → 04** in order
with a clean kernel (`Restart & Run All`). Figures export to `visuals/figures/`.

---

## Tools

Python · SQLite (3.31+) · pandas · NumPy · SciPy · statsmodels · Matplotlib ·
Seaborn

## Author

**Sakshi Shrivastav** — [GitHub](https://github.com/SakshiShrivastav12)

## License

See [LICENSE](LICENSE) for repository licensing. Source data remains subject to
the UCI Machine Learning Repository terms.