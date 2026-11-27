# E-Commerce Price Elasticity Modeling, A/B Power Analysis & Causal Inference

![Python](https://shields.io)
![Statsmodels](https://shields.io)
![SciPy](https://shields.io)
![SQL](https://shields.io)
![License: MIT](https://shields.io)

## 📌 Project Overview & Problem Statement
E-commerce pricing teams frequently rely on uniform discounting rules or naive parametric t-tests—ignoring severe right-skewness in order quantities, underpowered sample sizes, heteroskedastic price-demand variance, and psychological price cliffs. 

Using **`N = 993,972` cleaned retail transactions** (from `1,067,371` raw records) in the **Online Retail II UCI** dataset, this project builds an end-to-end statistical and econometric framework covering **SQL warehouse modeling**, **pre-experiment A/B power analysis**, **non-parametric promotional lift testing**, **Log-Log Price Elasticity modeling**, and **causal Regression Discontinuity (RD)**.

---

## 🔍 Key Statistical & Econometric Findings

### 1. Non-Parametric Promotional Lift (`+129.5%` Order Quantity Surge)
* **Normality Rejection:** Shapiro-Wilk and Anderson-Darling tests confirm extreme right-skewness in order quantities (\(p < 0.0001\)), validating non-parametric inference over naive t-tests.
* **Promotional Lift:** Orders placed during discounted windows (\(\ge 10\%\) off baseline price) average **10.55 units** (Median: **6.0**, \(n = 574,857\)) compared to **4.60 units** (Median: **2.0**, \(n = 419,115\)) at regular price—a **+5.95 unit (+129.5%) lift** (5,000-resample Bootstrap 95% CI: **[+5.75, +6.20] units**, Mann-Whitney \(p < 0.0001\), Rank-Biserial **\(r = 0.406\)**).
* **Pre-Experiment Power Analysis:** At \(\alpha = 0.05\) and \(\text{Power} = 0.80\), detecting a small effect size (\(d = 0.15\)) requires **\(n = 699\) orders/group** (\(n = 394\)/group for \(d = 0.20\)).

### 2. Econometric Price Elasticity of Demand (\(\beta_1 = -1.164\))
* **Pooled Fixed-Effects Log-Log Model (\(R^2 = 0.820\)):** Controlling for SKU fixed effects, seasonal month dummies, and order traffic with `HC3` robust standard errors yields an overall **Price Elasticity of Demand of \(\beta_1 = -1.164\)** (95% CI: **[-1.183, -1.145]**, \(p < 0.0001\))—meaning a **1% price decrease drives a 1.164% increase in unit volume**.
* **SKU Elasticity Segmentation:** **13 of the top 15 SKUs** exhibit elastic demand (\(\vert{}\beta_1\vert{} > 1\)), led by `20914` (\(\beta_1 = -4.218\)) and `15056BL` (\(\beta_1 = -2.690\)), whereas `20724` (\(\beta_1 = -0.398\)) and `20723` (\(\beta_1 = 0.049\)) are price-inelastic.

### 3. Gauss-Markov Diagnostics & Causal £2.00 Price Cutoff
* **Heteroskedasticity & Multicollinearity:** The **Breusch-Pagan test** (\(LM = 13,712.53, p < 0.0001\)) confirms strong heteroskedasticity (necessitating `HC3` robust standard errors), while **VIF scores (`1.00–1.03`)** confirm zero multicollinearity.
* **Causal Regression Discontinuity (RD):** Crossing the **£2.00 psychological price threshold** (pricing at \(\ge £2.00\) vs. below £2.00) causes an immediate discontinuous demand drop of **-2.10 units per order** (\(p = 1.63 \times 10^{-117}\)).

---

## 📊 Visual Highlights

| Product-Level Price Elasticity (Forest Plot) | Causal Regression Discontinuity (£2.00 Cutoff) |
| :---: | :---: |
| ![Price Elasticity Forest](visuals/figures/04_product_price_elasticity_forest.png) | ![Regression Discontinuity](visuals/figures/06_regression_discontinuity_cutoff.png) |

| Bootstrap Distribution of Promotional Lift | Pre-Experiment A/B Power Curve |
| :---: | :---: |
| ![Bootstrap Lift](visuals/figures/03_bootstrap_lift_distribution.png) | ![Power Analysis](visuals/figures/02_ab_power_analysis_curve.png) |

| Order Quantity Skewness & Regime Shift | Gauss-Markov & Cook's Distance Diagnostics |
| :---: | :---: |
| ![Distribution EDA](vaisuals/figures/01_distribution_and_regime_eda.png) | ![Gauss-Markov Diagnostics](visuals/figures/05_gauss_markov_diagnostics.png) |

---

## ✅ Conclusions & Pricing Strategy Recommendations
1. **Replace Blanket Discounts with Elasticity-Segmented Pricing:** Target promotional markdowns on high-elasticity SKUs (`20914`, `15056BL`, `20675`) where volume gains outweigh margin compression, while preserving full retail margins on inelastic items (`20723`, `20724`).
2. **Enforce Charm Pricing Below Psychological Thresholds:** Keep unit prices just below round-pound cliffs (e.g., **£1.95** instead of **£2.00**) to prevent the **-2.10 unit/order** discontinuity penalty.

## 🚀 Future Scope
* **Double Machine Learning (DML / EconML):** Estimate heterogeneous Conditional Average Treatment Effects (CATE) across customer segments and geographic regions.
* **Cross-Price Elasticity Matrix:** Model substitute and complementary product cannibalization effects within shared shopping baskets.

---

## 📂 Repository Structure

```text
ecommerce-price-elasticity-ab-testing/
├── data/
│   ├── raw/                  # online_retail_II.csv (ignored in Git)
│   └── processed/            # Cleaned transactions & weekly product panel
├── notebooks/
│   ├── 01_sql_cleaning_and_eda.ipynb
│   ├── 02_ab_testing_and_power_analysis.ipynb
│   ├── 03_log_log_price_elasticity.ipynb
│   └── 04_gauss_markov_and_causal_rd.ipynb
├── reports/
│   └── figures/              # Saved diagnostic, elasticity & RD figures
├── sql/
│   ├── 01_ecommerce_schema.sql
│   └── 02_pricing_and_ab_queries.sql
├── .gitignore
├── LICENSE
├── README.md
└── requirements.txt
```
