# Credit Risk & Loan Default Prediction System

[![Credit Risk & Loan Default Executive Dashboard](dashboard_preview.png)](interactive_credit_risk_dashboard.html)

An interactive Power BI dashboard and end-to-end credit risk analytics system designed to analyze loan default risk, borrower financial health, portfolio exposure, and annual lending trends across **40,000 LendingClub loans** (**25 raw columns** expanded into **44 analysis-ready features**). The project transforms raw credit data into actionable underwriting and portfolio insights using **Python, SQL Server, Machine Learning, and Power BI**.

---

## Project Overview

### Business Problem
Banks and digital lending platforms face significant financial losses when borrowers default on unsecured personal loans. Because post-default recoveries on unsecured loans are typically low (~10%–11%), even a small increase in default rates can erode interest income and threaten portfolio profitability. Credit teams need a reliable way to identify high-risk borrower profiles before loan approval, monitor portfolio exposure across grades and tenors, and estimate forward-looking credit loss reserves.

### What This Project Focuses On
This project builds a complete credit risk and loan default prediction workflow on a reproducible **40,000-row × 25-column** LendingClub loan dataset (cleaned to **39,978 loans** totaling **$597.93M**, with **23,823 finalized loans** used for default modeling and **44 engineered columns**). Using **Python, SQL Server, Scikit-learn, and Power BI**, the system focuses on:

- Data quality auditing, missing value imputation (`2,676` missing cells resolved), invalid record removal (`22` zero/blank-income rows dropped), and outlier capping
- SQL-based portfolio and borrower risk segmentation across loan grades, terms, income tiers, FICO bands, DTI, home ownership, and origination years
- Predictive default modeling using **Logistic Regression** and **Random Forest** without post-origination data leakage
- Basel credit risk quantification: **Probability of Default (PD)**, **Exposure at Default (EAD)**, **Loss Given Default (LGD)**, and **Expected Loss (EL)**
- Executive Power BI reporting with interactive slicers and DAX KPI measures

---

## Objectives

The main objectives of this project were to:

- Inspect and audit **40,000 raw loan records across 25 core credit variables** to identify missing values, duplicates, data-type mismatches, and extreme outliers.
- Clean and standardize the dataset to **0 missing values** and engineer **15+ financial risk features** (income groups, loan size categories, interest-rate groups, FICO bands, loan-to-income ratio, payment-to-income ratio, and binary default indicator).
- Build a relational SQL Server schema and execute business-focused SQL queries covering portfolio overview, default drivers, borrower financial health, and yearly lending trends.
- Train and evaluate **Logistic Regression** and **Random Forest** models to predict loan default probability using ROC-AUC, Precision, Recall, F1-Score, and Confusion Matrices.
- Quantify portfolio-level and grade-level **PD, LGD, EAD, and Expected Loss** to support risk-based pricing and capital reserve sizing.
- Present the core credit risk findings in a clean, interactive **Power BI Executive Dashboard** and exportable **Executive PDF Report**.

---

## Tech Stack (Step-by-Step)

| Workflow Stage | Tool / Technology | Purpose |
| :--- | :--- | :--- |
| **1. Data Collection** | **Kaggle (LendingClub)** | Sourced historical loan dataset and extracted a reproducible 40,000 × 25 sample (`seed=42`) |
| **2. Inspection & Cleaning** | **Python, Pandas, NumPy** | Audited nulls (`df.isnull().sum()`), dropped 22 invalid income rows, imputed 2,676 missing cells, parsed dates/terms, and capped outliers |
| **3. Feature Engineering** | **Python, Pandas** | Created income groups, FICO bands, interest-rate tiers, affordability ratios, `default_flag`, EAD, and LGD fields (44 columns total) |
| **4. Database & SQL Analysis** | **SQL Server (T-SQL / SSMS)** | Designed `fact_loans` + `dim_grade_policy` schema, bulk-imported data, and ran 24 queries (`JOIN`, `CASE WHEN`, CTEs, window functions) |
| **5. Default Prediction ML** | **Python, Scikit-learn** | Built leakage-free `Pipeline` models using Logistic Regression and Random Forest; evaluated ROC-AUC, Precision, Recall, F1 & Confusion Matrix |
| **6. Risk Quantification** | **Python, SQL** | Calculated Basel credit risk metrics: PD, EAD, CCF, LGD, realized net loss, and active portfolio Expected Loss (`EL = PD × LGD × EAD`) |
| **7. Dashboard & Reporting** | **Power BI Desktop, DAX** | Built interactive Executive Overview (`.pbip`), custom DAX measures, dynamic slicers, and exported `Credit_Risk_Report.pdf` |
| **8. Version Control** | **Git & GitHub** | Managed project code, SQL scripts, datasets, reports, and documentation |

---

## Key Business Insights

### 1. Loan Grade & Term Risk
- Default rates rise monotonically from **6.01% in Grade A** to **55.48% in Grade G**, with Grades C through G exceeding internal policy caps.
- **60-month loans default at 32.86%** versus **16.19% for 36-month loans**, making longer tenors in lower grades the primary driver of credit losses.
- **Grades C and D** account for more than half of all historical net losses (**$25.77M** out of **$47.72M** total).

### 2. Borrower Financial Health & Credit Profile
- **Mortgage holders** have the highest average annual income (**$87.6K**) and lowest default rate (**17.16%**), whereas **renters** earn less (**$66.3K**) and default significantly more (**23.93%**).
- Default rates nearly double as debt burden rises—from **15.04% (`DTI < 10%`)** to **29.74% (`DTI 30%+`)**.
- Borrowers with **missing employment length** default at **27.91%** (highest of any tenure group), and **`small_business`** loans carry the highest purpose risk (**26.32%** vs. **17.12%** for `credit_card`).
- Credit score strongly separates risk: default rates fall nearly **3×** from **26.42% (`FICO < 670`)** to **9.36% (`FICO 750+`)**.

### 3. Origination Trends & High-Risk Segments
- Lending scaled rapidly from 2012 onward, reaching **8,773 loans** and **$140.34M** in 2018, while vintage default rates peaked in **2016–2017** (**24.05%** and **23.45%**).
- Combining three red flags (`FICO < 680`, `DTI >= 25%`, and `Interest Rate >= 15%`) isolates a **Critical Risk** segment defaulting at **41.03%**—nearly **4×** the **10.63%** Prime Low-Risk tier.

### 4. Machine Learning & Basel Credit Risk Metrics
- **Random Forest (ROC-AUC 0.7238)** and **Logistic Regression (ROC-AUC 0.7219, 68.8% default recall)** effectively identify high-risk applicants using strictly pre-origination features.
- Across finalized defaults, **Observed PD is 20.14%** (closely matched by **20.15% Model-Predicted PD**), average **EAD is $11,169** (`72.40%` CCF), and dollar-weighted **LGD is 89.04%** (`10.96%` recovery rate).
- Applying `EL = PD × LGD × EAD` to the **16,155 currently active loans ($168.00M unpaid exposure)** estimates **$33.23M in forward-looking Expected Loss**, providing a clear benchmark for loan-loss reserves.

---

## Data Analysis Workflow

```text
1. Raw Dataset Collection (Kaggle LendingClub — 40,000 rows × 25 columns)
        ↓
2. Dataset Inspection & Missing Value Audit (Python / Pandas: df.info(), df.isnull().sum())
        ↓
3. Data Cleaning & Processing (Drop 22 invalid income rows, impute 2,676 nulls, parse types, cap outliers → 39,978 rows, 0 nulls)
        ↓
4. Feature Engineering (Income groups, FICO bands, rate tiers, affordability ratios, default_flag, EAD & LGD → 44 columns)
        ↓
5. SQL Server Database & Business Analysis (Schema, BULK INSERT, 24 SQL queries with JOINs, CTEs & window functions)
        ↓
6. Default Prediction Modeling & Evaluation (Logistic Regression & Random Forest — ROC-AUC, Precision, Recall, F1, Confusion Matrix)
        ↓
7. Basel Credit Risk Quantification (PD, LGD, EAD, CCF & Active Portfolio Expected Loss)
        ↓
8. Interactive Power BI Dashboard & Executive Report (DAX measures, slicers, 4 core visuals & Credit_Risk_Report.pdf)
        ↓
9. Business Recommendations & Portfolio Delivery (GitHub Repository)
```
