/* ============================================================================
   Step 5: SQL Server Database Setup, Schema & Bulk Import (SSMS / T-SQL)
   Project: Credit Risk & Loan Default Prediction System
   Source CSV: data/processed/lending_club_analysis_ready.csv (39,978 rows)
   ============================================================================ */

-- 1. Create Database
IF DB_ID('CreditRiskDB') IS NULL
BEGIN
    CREATE DATABASE CreditRiskDB;
END
GO

USE CreditRiskDB;
GO

-- 2. Create Dimension Table: Risk Grade Policy Benchmarks (enables SQL JOIN analysis)
IF OBJECT_ID('dbo.dim_grade_policy', 'U') IS NOT NULL
    DROP TABLE dbo.dim_grade_policy;
GO

CREATE TABLE dbo.dim_grade_policy (
    grade                   CHAR(1)         NOT NULL PRIMARY KEY,
    risk_tier_label         VARCHAR(30)     NOT NULL,
    target_max_pd_pct       DECIMAL(5,2)    NOT NULL,
    recommended_action      VARCHAR(80)     NOT NULL
);
GO

INSERT INTO dbo.dim_grade_policy (grade, risk_tier_label, target_max_pd_pct, recommended_action)
VALUES
    ('A', 'Prime',              8.00,  'Auto-approve at standard prime pricing'),
    ('B', 'Near-Prime',        14.00,  'Auto-approve with standard verification'),
    ('C', 'Standard',          22.00,  'Approve with income & DTI verification'),
    ('D', 'Subprime-Low',      30.00,  'Manual underwriting & loan amount cap'),
    ('E', 'Subprime-Mid',      38.00,  'Strict underwriting, higher collateral/pricing'),
    ('F', 'High Risk',         45.00,  'Senior credit committee review required'),
    ('G', 'Very High Risk',    50.00,  'Decline unless secured / strong co-borrower');
GO

-- 3. Create Fact Table: fact_loans (matches lending_club_analysis_ready.csv)
IF OBJECT_ID('dbo.fact_loans', 'U') IS NOT NULL
    DROP TABLE dbo.fact_loans;
GO

CREATE TABLE dbo.fact_loans (
    id                          BIGINT          NOT NULL PRIMARY KEY,
    loan_amnt                   DECIMAL(12,2)   NOT NULL,
    funded_amnt                 DECIMAL(12,2)   NOT NULL,
    int_rate                    DECIMAL(6,2)    NOT NULL,
    installment                 DECIMAL(10,2)   NOT NULL,
    grade                       CHAR(1)         NOT NULL,
    purpose                     VARCHAR(50)     NOT NULL,
    home_ownership              VARCHAR(20)     NOT NULL,
    annual_inc                  DECIMAL(12,2)   NOT NULL,
    verification_status         VARCHAR(30)     NOT NULL,
    addr_state                  CHAR(2)         NOT NULL,
    dti                         DECIMAL(6,2)    NOT NULL,
    delinq_2yrs                 INT             NOT NULL,
    fico_range_low              INT             NOT NULL,
    fico_range_high             INT             NOT NULL,
    inq_last_6mths              INT             NOT NULL,
    open_acc                    INT             NOT NULL,
    revol_util                  DECIMAL(6,2)    NOT NULL,
    pub_rec_bankruptcies        INT             NOT NULL,
    loan_status                 VARCHAR(50)     NOT NULL,
    total_rec_prncp             DECIMAL(12,2)   NOT NULL,
    recoveries                  DECIMAL(12,2)   NOT NULL,
    term_months                 INT             NOT NULL,
    issue_date                  DATE            NOT NULL,
    issue_year                  INT             NOT NULL,
    issue_month                 INT             NOT NULL,
    emp_length_missing          BIT             NOT NULL,
    emp_length_years            INT             NOT NULL,
    monthly_income              DECIMAL(12,2)   NOT NULL,
    income_group                VARCHAR(30)     NOT NULL,
    loan_amount_category        VARCHAR(30)     NOT NULL,
    interest_rate_group         VARCHAR(30)     NOT NULL,
    fico_score                  DECIMAL(5,1)    NOT NULL,
    fico_band                   VARCHAR(30)     NOT NULL,
    loan_to_income_ratio        DECIMAL(8,4)    NOT NULL,
    payment_to_income_ratio     DECIMAL(8,4)    NOT NULL,
    has_delinquency             BIT             NOT NULL,
    has_bankruptcy              BIT             NOT NULL,
    is_finalized                BIT             NOT NULL,
    default_flag                DECIMAL(3,1)    NULL,
    loan_outcome_group          VARCHAR(20)     NOT NULL,
    ead_amount                  DECIMAL(12,2)   NOT NULL,
    loss_amount                 DECIMAL(12,2)   NOT NULL,
    lgd_rate                    DECIMAL(6,4)    NULL,
    CONSTRAINT FK_fact_loans_grade FOREIGN KEY (grade) REFERENCES dbo.dim_grade_policy(grade)
);
GO

-- 4. Bulk Import from Analysis-Ready CSV
-- Update the file path below if your project folder is in a different location.
BULK INSERT dbo.fact_loans
FROM 'C:\Users\LENOVO\OneDrive\Desktop\credit risk and financial risk analysis system\data\processed\lending_club_analysis_ready.csv'
WITH (
    FIRSTROW        = 2,
    FIELDTERMINATOR = ',',
    ROWTERMINATOR   = '0x0a',
    TABLOCK,
    KEEPNULLS
);
GO

-- 5. Create Analytical Indexes for Fast Reporting & Power BI Queries
CREATE INDEX IX_fact_loans_grade_status   ON dbo.fact_loans (grade, is_finalized, default_flag);
CREATE INDEX IX_fact_loans_issue_year     ON dbo.fact_loans (issue_year, is_finalized);
CREATE INDEX IX_fact_loans_state          ON dbo.fact_loans (addr_state, is_finalized);
CREATE INDEX IX_fact_loans_fico_dti       ON dbo.fact_loans (fico_score, dti);
GO

-- 6. Quick Import Verification
SELECT
    COUNT(*)                                                AS total_rows_loaded,
    SUM(CASE WHEN is_finalized = 1 THEN 1 ELSE 0 END)       AS finalized_loans,
    SUM(CASE WHEN default_flag = 1 THEN 1 ELSE 0 END)       AS defaulted_loans
FROM dbo.fact_loans;
GO


/* ============================================================================
   Step 6: SQL-Based Credit Risk Analysis (24 Queries Across All 8 Sections)
   Database: CreditRiskDB (SQL Server / SSMS â€” T-SQL)
   Covers: SELECT, WHERE, GROUP BY, JOIN, CASE WHEN, CTEs, Subqueries & Windows
   ============================================================================ */

USE CreditRiskDB;
GO

/* ============================================================================
   SECTION 1: DATASET OVERVIEW (Q1â€“Q2)
   ============================================================================ */

-- Q1: Executive Portfolio Snapshot (Total loans, volume, averages)
SELECT
    COUNT(*)                            AS total_loans,
    ROUND(SUM(loan_amnt), 2)            AS total_loan_amount,
    ROUND(AVG(loan_amnt), 2)            AS avg_loan_amount,
    ROUND(AVG(int_rate), 2)             AS avg_interest_rate_pct,
    ROUND(AVG(annual_inc), 2)           AS avg_annual_income,
    ROUND(AVG(fico_score), 1)           AS avg_fico_score,
    ROUND(AVG(dti), 2)                  AS avg_dti
FROM dbo.fact_loans;
GO

-- Q2: Loan Status Distribution with Portfolio Share % (Window Function)
SELECT
    loan_status,
    COUNT(*)                                                                AS loan_count,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2)                      AS loan_share_pct,
    ROUND(SUM(loan_amnt), 2)                                                AS total_loan_amount,
    ROUND(100.0 * SUM(loan_amnt) / SUM(SUM(loan_amnt)) OVER (), 2)          AS volume_share_pct
FROM dbo.fact_loans
GROUP BY loan_status
ORDER BY loan_count DESC;
GO

/* ============================================================================
   SECTION 2: LOAN DEFAULT ANALYSIS (Q3â€“Q4)
   ============================================================================ */

-- Q3: Overall Default Rate (Finalized Loans: Fully Paid vs. Default/Charged Off)
SELECT
    COUNT(*)                                                    AS finalized_loans,
    SUM(CASE WHEN default_flag = 0 THEN 1 ELSE 0 END)           AS fully_paid_loans,
    SUM(CASE WHEN default_flag = 1 THEN 1 ELSE 0 END)           AS defaulted_loans,
    ROUND(100.0 * SUM(CASE WHEN default_flag = 1 THEN 1 ELSE 0 END) / COUNT(*), 2) AS overall_default_rate_pct
FROM dbo.fact_loans
WHERE is_finalized = 1;
GO

-- Q4: Fully Paid vs. Defaulted Borrower Profile & Term Comparison
SELECT
    loan_outcome_group,
    term_months,
    COUNT(*)                        AS loan_count,
    ROUND(AVG(loan_amnt), 2)        AS avg_loan_amount,
    ROUND(AVG(int_rate), 2)         AS avg_int_rate_pct,
    ROUND(AVG(annual_inc), 2)       AS avg_annual_income,
    ROUND(AVG(dti), 2)              AS avg_dti,
    ROUND(AVG(fico_score), 1)       AS avg_fico_score
FROM dbo.fact_loans
WHERE is_finalized = 1
GROUP BY loan_outcome_group, term_months
ORDER BY term_months, loan_outcome_group;
GO

/* ============================================================================
   SECTION 3: CUSTOMER SEGMENT ANALYSIS (Q5â€“Q9)
   ============================================================================ */

-- Q5: Default Rate by Loan Grade with Policy Benchmark Comparison (INNER JOIN)
SELECT
    l.grade,
    p.risk_tier_label,
    COUNT(*)                                                        AS finalized_loans,
    SUM(CASE WHEN l.default_flag = 1 THEN 1 ELSE 0 END)             AS defaulted_loans,
    ROUND(100.0 * AVG(CAST(l.default_flag AS FLOAT)), 2)            AS actual_default_rate_pct,
    p.target_max_pd_pct,
    CASE
        WHEN 100.0 * AVG(CAST(l.default_flag AS FLOAT)) > p.target_max_pd_pct THEN 'Above Policy Cap'
        ELSE 'Within Policy Cap'
    END                                                             AS policy_status,
    ROUND(AVG(l.int_rate), 2)                                       AS avg_int_rate_pct
FROM dbo.fact_loans l
INNER JOIN dbo.dim_grade_policy p
    ON l.grade = p.grade
WHERE l.is_finalized = 1
GROUP BY l.grade, p.risk_tier_label, p.target_max_pd_pct
ORDER BY l.grade;
GO

-- Q6: Default Rate by Annual Income Group
SELECT
    income_group,
    COUNT(*)                                                        AS finalized_loans,
    SUM(CASE WHEN default_flag = 1 THEN 1 ELSE 0 END)               AS defaulted_loans,
    ROUND(100.0 * AVG(CAST(default_flag AS FLOAT)), 2)              AS default_rate_pct,
    ROUND(AVG(loan_amnt), 2)                                        AS avg_loan_amount,
    ROUND(AVG(int_rate), 2)                                         AS avg_int_rate_pct
FROM dbo.fact_loans
WHERE is_finalized = 1
GROUP BY income_group
ORDER BY default_rate_pct DESC;
GO

-- Q7: Default Rate by Loan Purpose
SELECT
    purpose,
    COUNT(*)                                                        AS finalized_loans,
    SUM(CASE WHEN default_flag = 1 THEN 1 ELSE 0 END)               AS defaulted_loans,
    ROUND(100.0 * AVG(CAST(default_flag AS FLOAT)), 2)              AS default_rate_pct,
    ROUND(AVG(loan_amnt), 2)                                        AS avg_loan_amount,
    ROUND(AVG(int_rate), 2)                                         AS avg_int_rate_pct
FROM dbo.fact_loans
WHERE is_finalized = 1
GROUP BY purpose
HAVING COUNT(*) >= 50
ORDER BY default_rate_pct DESC;
GO

-- Q8: Default Rate by Interest Rate Group
SELECT
    interest_rate_group,
    COUNT(*)                                                        AS finalized_loans,
    SUM(CASE WHEN default_flag = 1 THEN 1 ELSE 0 END)               AS defaulted_loans,
    ROUND(100.0 * AVG(CAST(default_flag AS FLOAT)), 2)              AS default_rate_pct,
    ROUND(AVG(int_rate), 2)                                         AS avg_int_rate_pct
FROM dbo.fact_loans
WHERE is_finalized = 1
GROUP BY interest_rate_group
ORDER BY avg_int_rate_pct ASC;
GO

-- Q9: Default Rate by Credit Score (FICO Band)
SELECT
    fico_band,
    COUNT(*)                                                        AS finalized_loans,
    SUM(CASE WHEN default_flag = 1 THEN 1 ELSE 0 END)               AS defaulted_loans,
    ROUND(100.0 * AVG(CAST(default_flag AS FLOAT)), 2)              AS default_rate_pct,
    ROUND(AVG(fico_score), 1)                                       AS avg_fico_score,
    ROUND(AVG(int_rate), 2)                                         AS avg_int_rate_pct
FROM dbo.fact_loans
WHERE is_finalized = 1
GROUP BY fico_band
ORDER BY avg_fico_score ASC;
GO

/* ============================================================================
   SECTION 4: LOAN PORTFOLIO ANALYSIS (Q10â€“Q12)
   ============================================================================ */

-- Q10: Total Loan Portfolio Exposure & Share % by Grade (Window Function)
SELECT
    grade,
    COUNT(*)                                                                AS total_loans,
    ROUND(SUM(loan_amnt), 2)                                                AS total_loan_amount,
    ROUND(100.0 * SUM(loan_amnt) / SUM(SUM(loan_amnt)) OVER (), 2)          AS portfolio_share_pct,
    ROUND(AVG(loan_amnt), 2)                                                AS avg_loan_amount,
    ROUND(AVG(int_rate), 2)                                                 AS avg_int_rate_pct
FROM dbo.fact_loans
GROUP BY grade
ORDER BY grade;
GO

-- Q11: Defaulted Loan Volume, EAD, Recoveries & Realized LGD by Grade
SELECT
    grade,
    COUNT(*)                                                                AS defaulted_loans,
    ROUND(SUM(funded_amnt), 2)                                              AS defaulted_funded_amnt,
    ROUND(SUM(ead_amount), 2)                                               AS total_ead,
    ROUND(SUM(recoveries), 2)                                               AS total_recoveries,
    ROUND(SUM(loss_amount), 2)                                              AS total_net_loss,
    ROUND(100.0 * SUM(loss_amount) / NULLIF(SUM(ead_amount), 0), 2)         AS realized_lgd_pct
FROM dbo.fact_loans
WHERE default_flag = 1
GROUP BY grade
ORDER BY grade;
GO

-- Q12: Default Rate & Dollar Exposure by Loan Size Category
SELECT
    loan_amount_category,
    COUNT(*)                                                        AS finalized_loans,
    ROUND(SUM(loan_amnt), 2)                                        AS total_loan_amount,
    SUM(CASE WHEN default_flag = 1 THEN 1 ELSE 0 END)               AS defaulted_loans,
    ROUND(SUM(CASE WHEN default_flag = 1 THEN loan_amnt ELSE 0 END), 2) AS defaulted_loan_amount,
    ROUND(100.0 * AVG(CAST(default_flag AS FLOAT)), 2)              AS default_rate_pct
FROM dbo.fact_loans
WHERE is_finalized = 1
GROUP BY loan_amount_category
ORDER BY AVG(loan_amnt) ASC;
GO

/* ============================================================================
   SECTION 5: BORROWER FINANCIAL HEALTH (Q13â€“Q16)
   ============================================================================ */

-- Q13: Default Rate by Debt-to-Income (DTI) Tier (CASE WHEN Bucketing)
SELECT
    CASE
        WHEN dti < 10 THEN '1. Low (<10%)'
        WHEN dti < 20 THEN '2. Moderate (10%-20%)'
        WHEN dti < 30 THEN '3. Elevated (20%-30%)'
        ELSE               '4. High (30%+)'
    END                                                             AS dti_tier,
    COUNT(*)                                                        AS finalized_loans,
    SUM(CASE WHEN default_flag = 1 THEN 1 ELSE 0 END)               AS defaulted_loans,
    ROUND(100.0 * AVG(CAST(default_flag AS FLOAT)), 2)              AS default_rate_pct,
    ROUND(AVG(int_rate), 2)                                         AS avg_int_rate_pct
FROM dbo.fact_loans
WHERE is_finalized = 1
GROUP BY
    CASE
        WHEN dti < 10 THEN '1. Low (<10%)'
        WHEN dti < 20 THEN '2. Moderate (10%-20%)'
        WHEN dti < 30 THEN '3. Elevated (20%-30%)'
        ELSE               '4. High (30%+)'
    END
ORDER BY dti_tier;
GO

-- Q14: Default Rate by Employment Length Bucket
SELECT
    CASE
        WHEN emp_length_missing = 1 THEN '0. Missing / Unemployed'
        WHEN emp_length_years < 1   THEN '1. < 1 Year'
        WHEN emp_length_years <= 3  THEN '2. 1-3 Years'
        WHEN emp_length_years <= 6  THEN '3. 4-6 Years'
        WHEN emp_length_years <= 9  THEN '4. 7-9 Years'
        ELSE                             '5. 10+ Years'
    END                                                             AS employment_bucket,
    COUNT(*)                                                        AS finalized_loans,
    SUM(CASE WHEN default_flag = 1 THEN 1 ELSE 0 END)               AS defaulted_loans,
    ROUND(100.0 * AVG(CAST(default_flag AS FLOAT)), 2)              AS default_rate_pct,
    ROUND(AVG(annual_inc), 2)                                       AS avg_annual_income
FROM dbo.fact_loans
WHERE is_finalized = 1
GROUP BY
    CASE
        WHEN emp_length_missing = 1 THEN '0. Missing / Unemployed'
        WHEN emp_length_years < 1   THEN '1. < 1 Year'
        WHEN emp_length_years <= 3  THEN '2. 1-3 Years'
        WHEN emp_length_years <= 6  THEN '3. 4-6 Years'
        WHEN emp_length_years <= 9  THEN '4. 7-9 Years'
        ELSE                             '5. 10+ Years'
    END
ORDER BY employment_bucket;
GO

-- Q15: Default Rate by Home Ownership Status
SELECT
    home_ownership,
    COUNT(*)                                                        AS finalized_loans,
    SUM(CASE WHEN default_flag = 1 THEN 1 ELSE 0 END)               AS defaulted_loans,
    ROUND(100.0 * AVG(CAST(default_flag AS FLOAT)), 2)              AS default_rate_pct,
    ROUND(AVG(loan_amnt), 2)                                        AS avg_loan_amount,
    ROUND(AVG(annual_inc), 2)                                       AS avg_annual_income
FROM dbo.fact_loans
WHERE is_finalized = 1
GROUP BY home_ownership
ORDER BY default_rate_pct DESC;
GO

-- Q16: Default Rate by Previous Delinquencies & Bankruptcies
SELECT
    has_delinquency,
    has_bankruptcy,
    COUNT(*)                                                        AS finalized_loans,
    SUM(CASE WHEN default_flag = 1 THEN 1 ELSE 0 END)               AS defaulted_loans,
    ROUND(100.0 * AVG(CAST(default_flag AS FLOAT)), 2)              AS default_rate_pct,
    ROUND(AVG(fico_score), 1)                                       AS avg_fico_score
FROM dbo.fact_loans
WHERE is_finalized = 1
GROUP BY has_delinquency, has_bankruptcy
ORDER BY has_delinquency, has_bankruptcy;
GO

/* ============================================================================
   SECTION 6: TIME-BASED ANALYSIS (Q17â€“Q18)
   ============================================================================ */

-- Q17: Yearly Loan Issuance Volume & YoY Growth % (CTE + LAG Window Function)
WITH yearly_origination AS (
    SELECT
        issue_year,
        COUNT(*)                    AS loans_issued,
        ROUND(SUM(loan_amnt), 2)    AS total_volume,
        ROUND(AVG(int_rate), 2)     AS avg_int_rate_pct
    FROM dbo.fact_loans
    GROUP BY issue_year
)
SELECT
    issue_year,
    loans_issued,
    total_volume,
    avg_int_rate_pct,
    ROUND(
        100.0 * (loans_issued - LAG(loans_issued) OVER (ORDER BY issue_year))
        / NULLIF(LAG(loans_issued) OVER (ORDER BY issue_year), 0),
        2
    ) AS yoy_loan_growth_pct
FROM yearly_origination
ORDER BY issue_year;
GO

-- Q18: Yearly Historical Default Rate & Cumulative Net Loss (Window Function)
WITH yearly_defaults AS (
    SELECT
        issue_year,
        COUNT(*)                                                    AS finalized_loans,
        SUM(CASE WHEN default_flag = 1 THEN 1 ELSE 0 END)           AS defaulted_loans,
        ROUND(100.0 * AVG(CAST(default_flag AS FLOAT)), 2)          AS default_rate_pct,
        ROUND(SUM(loss_amount), 2)                                  AS annual_net_loss
    FROM dbo.fact_loans
    WHERE is_finalized = 1
    GROUP BY issue_year
)
SELECT
    issue_year,
    finalized_loans,
    defaulted_loans,
    default_rate_pct,
    annual_net_loss,
    ROUND(SUM(annual_net_loss) OVER (ORDER BY issue_year), 2)       AS cumulative_net_loss
FROM yearly_defaults
ORDER BY issue_year;
GO

/* ============================================================================
   SECTION 7: ADVANCED RISK ANALYSIS â€” CTEs, SUBQUERIES, RANKING (Q19â€“Q21)
   ============================================================================ */

-- Q19: Combined DTI + FICO + Interest Rate Composite Risk Segmentation (CTE)
WITH scored_borrowers AS (
    SELECT
        id,
        loan_amnt,
        default_flag,
        loss_amount,
        CASE
            WHEN fico_score < 680 AND dti >= 25 AND int_rate >= 15 THEN '1. Critical Risk (FICO<680, DTI>=25, Rate>=15%)'
            WHEN (fico_score < 680 AND dti >= 25) OR int_rate >= 18 THEN '2. High Risk'
            WHEN fico_score < 700 OR dti >= 20                      THEN '3. Moderate Risk'
            ELSE                                                         '4. Low Risk (Prime)'
        END AS composite_risk_tier
    FROM dbo.fact_loans
    WHERE is_finalized = 1
)
SELECT
    composite_risk_tier,
    COUNT(*)                                                        AS finalized_loans,
    SUM(CASE WHEN default_flag = 1 THEN 1 ELSE 0 END)               AS defaulted_loans,
    ROUND(100.0 * AVG(CAST(default_flag AS FLOAT)), 2)              AS default_rate_pct,
    ROUND(SUM(loss_amount), 2)                                      AS total_net_loss
FROM scored_borrowers
GROUP BY composite_risk_tier
ORDER BY composite_risk_tier;
GO

-- Q20: Top 10 Highest-Risk US States Ranked by Default Rate (CTE + DENSE_RANK)
WITH state_risk AS (
    SELECT
        addr_state,
        COUNT(*)                                                    AS finalized_loans,
        SUM(CASE WHEN default_flag = 1 THEN 1 ELSE 0 END)           AS defaulted_loans,
        ROUND(100.0 * AVG(CAST(default_flag AS FLOAT)), 2)          AS default_rate_pct,
        ROUND(SUM(loss_amount), 2)                                  AS total_net_loss
    FROM dbo.fact_loans
    WHERE is_finalized = 1
    GROUP BY addr_state
    HAVING COUNT(*) >= 200
),
ranked_states AS (
    SELECT
        DENSE_RANK() OVER (ORDER BY default_rate_pct DESC)          AS risk_rank,
        addr_state,
        finalized_loans,
        defaulted_loans,
        default_rate_pct,
        total_net_loss
    FROM state_risk
)
SELECT TOP 10 *
FROM ranked_states
ORDER BY risk_rank, total_net_loss DESC;
GO

-- Q21: High-Risk Grade x Purpose Combinations Above Portfolio Average (Subquery)
SELECT
    grade,
    purpose,
    COUNT(*)                                                        AS finalized_loans,
    SUM(CASE WHEN default_flag = 1 THEN 1 ELSE 0 END)               AS defaulted_loans,
    ROUND(100.0 * AVG(CAST(default_flag AS FLOAT)), 2)              AS segment_default_rate_pct,
    ROUND(
        100.0 * AVG(CAST(default_flag AS FLOAT))
        - (SELECT 100.0 * AVG(CAST(default_flag AS FLOAT)) FROM dbo.fact_loans WHERE is_finalized = 1),
        2
    )                                                               AS excess_risk_pp
FROM dbo.fact_loans
WHERE is_finalized = 1
GROUP BY grade, purpose
HAVING COUNT(*) >= 100
   AND AVG(CAST(default_flag AS FLOAT)) > (
        SELECT AVG(CAST(default_flag AS FLOAT))
        FROM dbo.fact_loans
        WHERE is_finalized = 1
   )
ORDER BY segment_default_rate_pct DESC;
GO

/* ============================================================================
   SECTION 8: DATA QUALITY CHECKS IN SQL (Q22â€“Q24)
   ============================================================================ */

-- Q22: Duplicate Loan ID Validation (Expected: 0 rows)
SELECT
    id,
    COUNT(*) AS occurrence_count
FROM dbo.fact_loans
GROUP BY id
HAVING COUNT(*) > 1;
GO

-- Q23: Missing / NULL Value Audit Across Core Analytical Fields (Expected: 0)
SELECT
    SUM(CASE WHEN id IS NULL THEN 1 ELSE 0 END)                 AS null_id,
    SUM(CASE WHEN loan_amnt IS NULL THEN 1 ELSE 0 END)          AS null_loan_amnt,
    SUM(CASE WHEN int_rate IS NULL THEN 1 ELSE 0 END)           AS null_int_rate,
    SUM(CASE WHEN annual_inc IS NULL THEN 1 ELSE 0 END)         AS null_annual_inc,
    SUM(CASE WHEN dti IS NULL THEN 1 ELSE 0 END)                AS null_dti,
    SUM(CASE WHEN fico_score IS NULL THEN 1 ELSE 0 END)         AS null_fico_score,
    SUM(CASE WHEN grade IS NULL THEN 1 ELSE 0 END)              AS null_grade,
    SUM(CASE WHEN loan_status IS NULL THEN 1 ELSE 0 END)        AS null_loan_status
FROM dbo.fact_loans;
GO

-- Q24: Invalid Record & Business Rule Validation (Expected: 0 violations)
SELECT
    SUM(CASE WHEN loan_amnt <= 0 THEN 1 ELSE 0 END)                     AS invalid_loan_amnt,
    SUM(CASE WHEN annual_inc <= 0 THEN 1 ELSE 0 END)                    AS invalid_annual_inc,
    SUM(CASE WHEN int_rate <= 0 OR int_rate > 40 THEN 1 ELSE 0 END)     AS invalid_int_rate,
    SUM(CASE WHEN dti < 0 OR dti > 60 THEN 1 ELSE 0 END)                AS invalid_dti,
    SUM(CASE WHEN fico_score < 300 OR fico_score > 850 THEN 1 ELSE 0 END) AS invalid_fico,
    SUM(CASE WHEN term_months NOT IN (36, 60) THEN 1 ELSE 0 END)        AS invalid_term
FROM dbo.fact_loans;
GO

