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
| Cleaning applied | Removed cancellations (`C%`), `Quantity <= 0` or `Price <= 0`, selected fee codes (`POST`, `DOT`, `M`, `BANK CHARGES`, `AMAZONFEE`, `CRUK`), exact duplicates, and the **top 1% of line-item quantities** (`q99 = [108]`) |
| Cleaned records | 993,972 line items (9 columns) |
| Panel eligibility | SKUs with ≥ 150 transactions and ≥ 15% min–max price spread |
| Panel frequency | Weekly SKU aggregates (`strftime('%Y-%W')`, active selling weeks only) |
| Panel size | `[121,063]` rows across `[1768]` SKUs |

### Data source

- **UCI Online Retail II:** Chen, D. (2019). *Online Retail II* [Dataset]. UCI
  Machine Learning Repository. — [Source for UCI Online Retail II](https://www.kaggle.com/datasets/mashlyn/online-retail-ii-uci).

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
  *Invoice-cluster full-sample CI: `[+17.36, +18.68]`.*
- **Baseline caveat:** Flagging **57.8%** of all rows as "discounted" shows that
  extreme high prices inflate SKU means and push ordinary transactions below
  `0.90 × mean`. *Median-benchmark comparison: `[0.90 x median]`* Across 3,094 SKUs in both regimes, discounted lines still show a +17.25 median within-SKU lift in mean quantity (IQR *+6.84 to +38.58; +15.00* in median qty), with overall quantity rising *6.69 → 24.75* (median *3.0 → 12.0*), price dropping *3.42 → 2.65* (median *2.10 → 1.45*), and line revenue rising *13.52 → 49.39* (median *9.90 → 17.90*).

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
| Pooled FE (total qty, no `ln_orders`) | -1.511 | `[-1.590, -1.432]` | 0.040 | < 0.001 | Planned primary specification (SKU & week FE, $n = 121,063$ SKU-weeks across $1,768$ SKUs) |

Across the **initial 15 SKUs** (104 active weeks each, `HC3` SEs):

- **3 SKUs** had 95% CIs strictly below `−1.0`: `20914` (−4.218), `15056BL`
  (−2.690), and `20675` (−2.497).
- **7 SKUs** had negative slopes whose 95% CIs crossed `−1.0`.
- **5 SKUs** had 95% CIs crossing `0.0` (`20726`, `20970`, `20728`, `20724`,
  `20723`; `p > 0.05`).

*Caveat: Across the top 15 SKUs ranked by total panel revenue (Newey–West HAC SEs, `maxlags=4`, Benjamini–Hochberg FDR-adjusted `q`-values):
- **6 SKUs** had 95% CIs strictly below `−1.0` (**Elastic**): `85123A` (`−3.629`), `20685` (`−3.288`), `22423` (`−3.279`), `48138` (`−2.807`), `47566` (`−2.771`), and `21843` (`−2.386`; `q < 0.002` vs. `0`; `85123A`, `20685`, `22423`, and `47566` also maintain `q < 0.05` vs. `−1.0`).
- **3 SKUs** had negative slopes whose 95% CIs crossed `−1.0`: `22086` (`−1.300`), `20725` (`−1.106`), and `22386` (`−0.852`; `q < 0.05` vs. `0`).
- **1 SKU** had a 95% CI strictly between `−1.0` and `0.0` (**Inelastic**): `84879` (`−0.272`, `q = 0.0594` vs. `0`, `q < 0.001` vs. `−1.0`).
- **5 SKUs** had 95% CIs crossing `0.0` (indistinguishable from `0`): `22112` (`−0.264`), `22502` (`−0.188`), `21931` (`−0.102`), `85099B` (`−0.042`), and `79321` (`+0.445`; all `q > 0.60` vs. `0`).
*

### 5. Diagnostics and £2.00 price-threshold check (Notebook 04)

- **Unadjusted model diagnostics (`ln_qty ~ ln_price + ln_orders + month`):**
  Breusch–Pagan `LM = 13,712.53` (`p < 0.001`), rejecting constant variance;
  VIFs between `1.00` and `1.03` (low collinearity among continuous predictors).
  Diagnostics directly on the fixed-effects residuals (including within-SKU
  lag-1 autocorrelation) are pending update.
- **Unadjusted £2.00 threshold (`£1.50–£2.50` window, `HC3`, no SKU FE):**
  Mean line-item quantity is **−2.10 units** lower at/above £2.00 (`p < 0.001`).
  **Not interpreted as a causal RD effect:** prices are discrete and chosen by
  the retailer, only *317* SKUs appear on each side of £2.00, (`1,368` below vs. `1,066` at/above), and missing `Customer ID` jumps by **−14.1 pp** (`p < 0.001`) across the cutoff. *Within-SKU check (317 overlapping SKUs, `n = 91,017`, SKU-clustered):* Raw quantity shift becomes statistically insignificant (`−4.89 units`, 95% CI `[−9.86, +0.08]`, `p = 0.0536`), while `ln(Quantity)` estimates (`−0.353` log-pts at `±£0.50`, `p = 0.0120`) reverse sign to **`+1.594` log-pts** at `±£0.15` (`p < 0.001`) and **`+0.854` log-pts** at `±£0.25` (`p < 0.001`), confirming severe bandwidth and composition instability.

---

## Visuals

| Preview | Description |
| :--- | :--- |
| ![Distribution and Regime EDA](visuals/figures/01_distribution_and_regime_eda.png) | Right-skewed line-item quantity distribution and boxplot by price regime |
| ![A/B Power Analysis Curve](visuals/figures/02_ab_power_analysis_curve.png) | Required sample size vs. minimum detectable effect (`d`) |
| ![Bootstrap Lift Distribution](visuals/figures/03_bootstrap_lift_distribution.png) | Bootstrap distribution of mean quantity difference |
| ![Product Price Elasticity Forest](visuals/figures/04_product_price_elasticity_forest.png) | SKU-level elasticity estimates with 95% confidence intervals |
| ![Gauss-Markov Diagnostics](visuals/figures/05_gauss_markov_diagnostics.png) | Residual vs. fitted, normal Q-Q, and influence diagnostics |
| ![Regression Discontinuity Cutoff](visuals/figures/06_regression_discontinuity_cutoff.png) | Exploratory quantity jump around the £2.00 price threshold |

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