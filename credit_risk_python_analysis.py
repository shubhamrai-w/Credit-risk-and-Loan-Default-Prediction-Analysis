"""
Credit Risk & Loan Default Prediction System — End-to-End Python Analysis
=========================================================================
Complete workflow covering:
  1. Data Overview & Quality Audit (shape, duplicates, missing values, anomalies)
  2. Data Cleaning (deduplication, text standardization, type parsing,
     invalid-row removal, missing-value imputation, outlier capping)
  3. Feature Engineering (income/FICO/rate tiers, affordability ratios,
     default indicator, and Basel exposure/loss fields)
  4. Default Prediction Modeling (Logistic Regression & Random Forest)
  5. Basel Credit Risk Metrics (PD, LGD, EAD, CCF, and Expected Loss)
"""

from pathlib import Path
import re
import numpy as np
import pandas as pd
from sklearn.compose import ColumnTransformer
from sklearn.ensemble import RandomForestClassifier
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import (
    accuracy_score,
    confusion_matrix,
    f1_score,
    precision_score,
    recall_score,
    roc_auc_score,
)
from sklearn.model_selection import train_test_split
from sklearn.pipeline import Pipeline
from sklearn.preprocessing import OneHotEncoder, StandardScaler

DATA_PATH = Path("credit_risk_dataset.csv")

NUMERIC_FEATURES = [
    "loan_amnt",
    "term_months",
    "int_rate",
    "installment",
    "annual_inc",
    "dti",
    "fico_score",
    "delinq_2yrs",
    "inq_last_6mths",
    "open_acc",
    "revol_util",
    "pub_rec_bankruptcies",
    "emp_length_years",
    "emp_length_missing",
    "loan_to_income_ratio",
    "payment_to_income_ratio",
]

CATEGORICAL_FEATURES = [
    "grade",
    "home_ownership",
    "verification_status",
    "purpose",
]


# =============================================================================
# HELPER FUNCTIONS
# =============================================================================

def parse_emp_length(val: object) -> float:
    """Convert raw employment tenure strings ('< 1 year' .. '10+ years') to numeric years."""
    if pd.isna(val):
        return np.nan
    s = str(val).strip()
    if s == "< 1 year":
        return 0.0
    if "10+" in s:
        return 10.0
    match = re.search(r"(\d+)", s)
    return float(match.group(1)) if match else np.nan


# =============================================================================
# STEP 1: DATA OVERVIEW & QUALITY AUDIT
# =============================================================================

def audit_dataset(df: pd.DataFrame) -> None:
    """Inspect dataset dimensions, duplicates, missing values, and data-quality anomalies."""
    rows, cols = df.shape
    exact_dupes = int(df.duplicated().sum())
    id_dupes = int(df["id"].duplicated().sum()) if "id" in df.columns else 0
    total_nulls = int(df.isna().sum().sum())

    print("=" * 72)
    print("STEP 1: DATASET OVERVIEW & QUALITY AUDIT")
    print("=" * 72)
    print(f"Shape          : {rows:,} rows x {cols} columns")
    print(f"Exact dupes    : {exact_dupes}")
    print(f"Duplicate IDs  : {id_dupes}")
    print(f"Total NaN cells: {total_nulls:,}")

    # Missing value breakdown by column
    missing_counts = df.isna().sum()
    missing_cols = missing_counts[missing_counts > 0].sort_values(ascending=False)
    print("\nMissing Values by Column:")
    if missing_cols.empty:
        print("  None (0 missing values)")
    else:
        for col, cnt in missing_cols.items():
            print(f"  {col:<25} {cnt:>6,} ({cnt / rows * 100:5.2f}%)")

    # Anomaly checks (negative/extreme DTI, revolving utilization, income)
    print("\nAnomaly Checks:")
    if "dti" in df.columns:
        print(f"  dti < 0 / dti > 60        : {(df['dti'] < 0).sum()} / {(df['dti'] > 60).sum()}")
    if "revol_util" in df.columns:
        print(f"  revol_util > 120%         : {(df['revol_util'] > 120).sum()}")
    if "annual_inc" in df.columns:
        print(f"  annual_inc <= 0 / > $500k : {(df['annual_inc'] <= 0).sum()} / {(df['annual_inc'] > 500_000).sum()}")

    if "loan_status" in df.columns:
        print("\nLoan Status Breakdown:")
        for status, cnt in df["loan_status"].value_counts(dropna=False).items():
            print(f"  {str(status):<45} {cnt:>6,} ({cnt / rows * 100:5.2f}%)")


# =============================================================================
# STEP 2: DATA CLEANING (6 CLEANING STAGES)
# =============================================================================

def clean_dataset(df: pd.DataFrame) -> pd.DataFrame:
    """
    Execute all data cleaning steps on the raw LendingClub dataset:
      2.1 Deduplication: remove exact duplicate rows and duplicate loan IDs
      2.2 Text Standardization: strip whitespace, merge rare home_ownership values,
          and normalize legacy loan_status text labels
      2.3 Data Type Conversion: parse `term`, `issue_d`, and `emp_length` from
          strings into clean integer/date columns
      2.4 Invalid Row Removal: drop rows with missing or non-positive annual income (22 rows)
      2.5 Missing Value Imputation: median imputation for continuous/count fields,
          zero imputation for credit-event counts (2,676 cells resolved)
      2.6 Outlier Capping (Winsorization) & Type Casting: cap extreme `dti`,
          `revol_util`, and `annual_inc`; cast integer columns & round floats
    """
    df = df.copy()
    initial_rows, initial_cols = df.shape

    # --- 2.1 Deduplication (remove duplicate rows and duplicate loan IDs) ---
    before_dedup = len(df)
    df = df.drop_duplicates()
    if "id" in df.columns:
        df = df.drop_duplicates(subset=["id"])
    dupes_removed = before_dedup - len(df)

    # --- 2.2 Text Standardization & Category Normalization ---
    # Strip leading/trailing whitespace across all categorical text fields
    text_cols = [
        "term", "grade", "purpose", "issue_d", "emp_length",
        "home_ownership", "verification_status", "addr_state", "loan_status",
    ]
    for col in text_cols:
        if col in df.columns:
            df[col] = df[col].astype("string").str.strip()

    # Consolidate rare home_ownership labels ('ANY', 'NONE' -> 'OTHER')
    if "home_ownership" in df.columns:
        df["home_ownership"] = df["home_ownership"].replace({"ANY": "OTHER", "NONE": "OTHER"})

    # Normalize legacy LendingClub credit-policy status labels
    legacy_status_map = {
        "Does not meet the credit policy. Status:Fully Paid": "Fully Paid",
        "Does not meet the credit policy. Status:Charged Off": "Charged Off",
    }
    legacy_normalized = int(df["loan_status"].isin(legacy_status_map).sum())
    df["loan_status"] = df["loan_status"].replace(legacy_status_map)

    # --- 2.3 Data Type Conversions (string -> numeric / ISO date) ---
    # Convert `term` ("36 months" / "60 months") -> integer `term_months`
    if "term" in df.columns:
        df["term_months"] = df["term"].str.extract(r"(\d+)").astype("int64")
        df = df.drop(columns=["term"])

    # Convert `issue_d` ("Jun-2015") -> ISO `issue_date`, `issue_year`, `issue_month`
    if "issue_d" in df.columns:
        parsed_date = pd.to_datetime(df["issue_d"], format="%b-%Y", errors="coerce")
        df["issue_date"] = parsed_date.dt.strftime("%Y-%m-%d")
        df["issue_year"] = parsed_date.dt.year.astype("int64")
        df["issue_month"] = parsed_date.dt.month.astype("int64")
        df = df.drop(columns=["issue_d"])

    # Convert `emp_length` ("< 1 year" .. "10+ years") -> numeric years + missingness flag
    if "emp_length" in df.columns:
        df["emp_length_missing"] = df["emp_length"].isna().astype("int64")
        df["emp_length_years"] = df["emp_length"].apply(parse_emp_length)
        df = df.drop(columns=["emp_length"])

    # --- 2.4 Invalid Row Removal (drop blank or non-positive annual income) ---
    invalid_inc_mask = df["annual_inc"].isna() | (df["annual_inc"] <= 0)
    invalid_inc_removed = int(invalid_inc_mask.sum())
    df = df.loc[~invalid_inc_mask].copy()

    # --- 2.5 Missing Value Imputation ---
    # Median imputation for skewed numeric/employment-tenure features
    median_impute_cols = ["emp_length_years", "revol_util", "dti", "open_acc"]
    imputation_log = {}
    for col in median_impute_cols:
        if col in df.columns:
            n_miss = int(df[col].isna().sum())
            med = float(df[col].median())
            if n_miss > 0:
                df[col] = df[col].fillna(med)
            imputation_log[col] = (n_miss, f"median ({med:.2f})")

    # Zero imputation for credit-event counts (domain mode/median = 0)
    zero_impute_cols = ["pub_rec_bankruptcies", "delinq_2yrs", "inq_last_6mths"]
    for col in zero_impute_cols:
        if col in df.columns:
            n_miss = int(df[col].isna().sum())
            if n_miss > 0:
                df[col] = df[col].fillna(0.0)
            imputation_log[col] = (n_miss, "0 (domain mode)")

    # --- 2.6 Outlier Capping (Winsorization) & Final Type Casting ---
    # Cap DTI at [0, 60] to eliminate 999.0 data-entry artifacts
    dti_capped = int((df["dti"] > 60.0).sum())
    df["dti"] = df["dti"].clip(lower=0.0, upper=60.0)

    # Cap revolving credit utilization at [0%, 120%]
    util_capped = int((df["revol_util"] > 120.0).sum())
    df["revol_util"] = df["revol_util"].clip(lower=0.0, upper=120.0)

    # Cap extreme annual incomes at $500,000 so averages/linear models aren't skewed
    inc_capped = int((df["annual_inc"] > 500_000.0).sum())
    df["annual_inc"] = df["annual_inc"].clip(upper=500_000.0)

    # Cast discrete count columns to int64
    int_cols = [
        "id", "delinq_2yrs", "inq_last_6mths", "open_acc",
        "pub_rec_bankruptcies", "fico_range_low", "fico_range_high", "emp_length_years",
    ]
    for col in int_cols:
        if col in df.columns:
            df[col] = df[col].round().astype("int64")

    # Round continuous monetary/rate columns to 2 decimal places
    float_cols = [
        "loan_amnt", "funded_amnt", "int_rate", "installment",
        "annual_inc", "dti", "revol_util", "total_rec_prncp", "recoveries",
    ]
    for col in float_cols:
        if col in df.columns:
            df[col] = df[col].round(2)

    print("\n" + "=" * 72)
    print("STEP 2: DATA CLEANING SUMMARY")
    print("=" * 72)
    print(f"Input shape          : {initial_rows:,} rows x {initial_cols} cols")
    print(f"Output shape         : {df.shape[0]:,} rows x {df.shape[1]} cols")
    print(f"Duplicates removed   : {dupes_removed}")
    print(f"Invalid income rows  : {invalid_inc_removed} removed")
    print(f"Legacy status fixed  : {legacy_normalized} rows normalized")
    print(f"Outliers capped      : dti>60 ({dti_capped}), revol_util>120% ({util_capped}), annual_inc>$500k ({inc_capped})")
    for col, (cnt, rule) in imputation_log.items():
        if cnt > 0:
            print(f"  Imputed {col:<22}: {cnt:>5,} cells using {rule}")

    return df


# =============================================================================
# STEP 3: FEATURE ENGINEERING (DOMAIN CREDIT RISK FEATURES)
# =============================================================================

def engineer_features(df: pd.DataFrame) -> pd.DataFrame:
    """Create income tiers, FICO bands, affordability ratios, default flags, and EAD/LGD fields."""
    df = df.copy()

    # Income features (monthly affordability + 5 income tiers)
    df["monthly_income"] = (df["annual_inc"] / 12.0).round(2)
    df["income_group"] = pd.cut(
        df["annual_inc"],
        bins=[0, 40_000, 65_000, 100_000, 150_000, np.inf],
        labels=["Low (<$40k)", "Lower-Mid ($40k-$65k)", "Mid ($65k-$100k)", "Upper-Mid ($100k-$150k)", "High ($150k+)"],
        include_lowest=True,
    ).astype(str)

    # Loan size categories
    df["loan_amount_category"] = pd.cut(
        df["loan_amnt"],
        bins=[0, 10_000, 20_000, 30_000, np.inf],
        labels=["Small (<=$10k)", "Medium ($10k-$20k)", "Large ($20k-$30k)", "Very Large (>$30k)"],
        include_lowest=True,
    ).astype(str)

    # Interest rate risk tiers
    df["interest_rate_group"] = pd.cut(
        df["int_rate"],
        bins=[0, 10.0, 14.0, 18.0, np.inf],
        labels=["Low (<10%)", "Moderate (10%-14%)", "High (14%-18%)", "Very High (18%+)"],
        include_lowest=True,
    ).astype(str)

    # Credit score midpoint & FICO risk bands
    df["fico_score"] = ((df["fico_range_low"] + df["fico_range_high"]) / 2.0).round(1)
    df["fico_band"] = pd.cut(
        df["fico_score"],
        bins=[0, 669.9, 699.9, 749.9, np.inf],
        labels=["Fair (<670)", "Good (670-699)", "Very Good (700-749)", "Exceptional (750+)"],
        include_lowest=True,
    ).astype(str)

    # Affordability & credit-behavior indicators
    df["loan_to_income_ratio"] = (df["loan_amnt"] / df["annual_inc"]).clip(upper=5.0).round(4)
    df["payment_to_income_ratio"] = (df["installment"] / df["monthly_income"]).clip(upper=1.0).round(4)
    df["has_delinquency"] = (df["delinq_2yrs"] > 0).astype("int64")
    df["has_bankruptcy"] = (df["pub_rec_bankruptcies"] > 0).astype("int64")

    # Binary target variable & finalized loan scope (excludes active/transitional loans)
    default_statuses = {"Charged Off", "Default"}
    finalized_statuses = {"Fully Paid", "Charged Off", "Default"}

    df["is_finalized"] = df["loan_status"].isin(finalized_statuses).astype("int64")
    df["default_flag"] = np.where(
        df["loan_status"].isin(default_statuses),
        1,
        np.where(df["loan_status"] == "Fully Paid", 0, np.nan),
    )
    df["loan_outcome_group"] = np.where(
        df["loan_status"].isin(default_statuses),
        "Default",
        np.where(df["loan_status"] == "Fully Paid", "Fully Paid", "Active / Late"),
    )

    # Basel exposure & realized loss fields (for PD / EAD / LGD calculations)
    unpaid_prncp = (df["funded_amnt"] - df["total_rec_prncp"]).clip(lower=0.0)
    df["ead_amount"] = np.where(df["default_flag"] == 1, unpaid_prncp, 0.0).round(2)
    df["loss_amount"] = np.where(
        df["default_flag"] == 1,
        (unpaid_prncp - df["recoveries"]).clip(lower=0.0),
        0.0,
    ).round(2)
    df["lgd_rate"] = np.where(
        (df["default_flag"] == 1) & (df["ead_amount"] > 0),
        (df["loss_amount"] / df["ead_amount"]).clip(0.0, 1.0),
        np.nan,
    ).round(4)

    return df


# =============================================================================
# STEP 4: DEFAULT PREDICTION MODELS (LEAKAGE-FREE PRE-ORIGINATION FEATURES)
# =============================================================================

def train_and_evaluate_models(df: pd.DataFrame) -> tuple[Pipeline, pd.DataFrame]:
    """Train & evaluate Logistic Regression and Random Forest on finalized loans."""
    model_df = df[df["is_finalized"] == 1].copy()
    X = model_df[NUMERIC_FEATURES + CATEGORICAL_FEATURES]
    y = model_df["default_flag"].astype(int)

    X_train, X_test, y_train, y_test = train_test_split(
        X, y, test_size=0.20, stratify=y, random_state=42
    )

    preprocessor = ColumnTransformer(
        transformers=[
            ("num", StandardScaler(), NUMERIC_FEATURES),
            ("cat", OneHotEncoder(handle_unknown="ignore", sparse_output=False), CATEGORICAL_FEATURES),
        ]
    )

    models = {
        "Logistic Regression (Balanced)": Pipeline(
            [
                ("prep", preprocessor),
                ("clf", LogisticRegression(max_iter=1000, class_weight="balanced", C=0.5, random_state=42)),
            ]
        ),
        "Random Forest (Balanced)": Pipeline(
            [
                ("prep", preprocessor),
                (
                    "clf",
                    RandomForestClassifier(
                        n_estimators=250,
                        max_depth=10,
                        min_samples_leaf=20,
                        class_weight="balanced",
                        random_state=42,
                        n_jobs=-1,
                    ),
                ),
            ]
        ),
        "Logistic Regression (Calibrated PD)": Pipeline(
            [
                ("prep", preprocessor),
                ("clf", LogisticRegression(max_iter=1000, C=0.5, random_state=42)),
            ]
        ),
    }

    print("\n" + "=" * 72)
    print("STEP 4: DEFAULT PREDICTION MODEL EVALUATION (STRATIFIED 80/20 SPLIT)")
    print("=" * 72)
    fitted = {}
    for name, pipe in models.items():
        pipe.fit(X_train, y_train)
        fitted[name] = pipe
        probs = pipe.predict_proba(X_test)[:, 1]
        preds = pipe.predict(X_test)
        cm = confusion_matrix(y_test, preds)
        print(
            f"  {name:<36} | ROC-AUC={roc_auc_score(y_test, probs):.4f} | "
            f"Prec={precision_score(y_test, preds):.2%} | Rec={recall_score(y_test, preds):.2%} | "
            f"F1={f1_score(y_test, preds):.4f} | Acc={accuracy_score(y_test, preds):.2%}"
        )
        print(f"    Confusion Matrix: TN={cm[0,0]:,}, FP={cm[0,1]:,}, FN={cm[1,0]:,}, TP={cm[1,1]:,}")

    pd_model = fitted["Logistic Regression (Calibrated PD)"]
    df = df.copy()
    df["predicted_pd"] = pd_model.predict_proba(df[NUMERIC_FEATURES + CATEGORICAL_FEATURES])[:, 1]
    return pd_model, df


# =============================================================================
# STEP 5: BASEL CREDIT RISK METRICS (PD / LGD / EAD / EXPECTED LOSS)
# =============================================================================

def compute_basel_risk_metrics(df: pd.DataFrame) -> None:
    """Compute portfolio PD, EAD, LGD, CCF, and forward-looking Expected Loss (EL = PD x LGD x EAD)."""
    fin = df[df["is_finalized"] == 1]
    defs = fin[fin["default_flag"] == 1]
    active = df[df["is_finalized"] == 0].copy()

    obs_pd = fin["default_flag"].mean()
    pred_pd = fin["predicted_pd"].mean()
    total_ead = defs["ead_amount"].sum()
    total_loss = defs["loss_amount"].sum()
    portfolio_lgd = total_loss / total_ead
    avg_ccf = total_ead / defs["funded_amnt"].sum()

    grade_lgd = (
        defs.groupby("grade")
        .apply(lambda g: g["loss_amount"].sum() / g["ead_amount"].sum(), include_groups=False)
        .to_dict()
    )
    active["current_unpaid_ead"] = (active["funded_amnt"] - active["total_rec_prncp"]).clip(lower=0.0)
    active["expected_loss"] = (
        active["predicted_pd"] * active["grade"].map(grade_lgd).fillna(portfolio_lgd) * active["current_unpaid_ead"]
    )

    print("\n" + "=" * 72)
    print("STEP 5: BASEL CREDIT RISK METRICS (PD / LGD / EAD / EXPECTED LOSS)")
    print("=" * 72)
    print(f"  Observed Portfolio PD (Finalized)  : {obs_pd:.2%} (Model Predicted PD: {pred_pd:.2%})")
    print(f"  Average EAD on Defaulted Loans     : ${defs['ead_amount'].mean():,.2f} (CCF = {avg_ccf:.2%})")
    print(f"  Dollar-Weighted Realized LGD       : {portfolio_lgd:.2%} (Recovery Rate = {1 - portfolio_lgd:.2%})")
    print(f"  Historical Realized Net Loss       : ${total_loss:,.2f}")
    print(f"  Active Portfolio Unpaid EAD        : ${active['current_unpaid_ead'].sum():,.2f} ({len(active):,} loans)")
    print(f"  Active Portfolio Expected Loss (EL): ${active['expected_loss'].sum():,.2f}")


def main() -> None:
    df = pd.read_csv(DATA_PATH)
    audit_dataset(df)
    # Run cleaning & feature engineering when starting from raw data
    if "term_months" not in df.columns:
        df = clean_dataset(df)
    if "default_flag" not in df.columns:
        df = engineer_features(df)
    _, scored_df = train_and_evaluate_models(df)
    compute_basel_risk_metrics(scored_df)


if __name__ == "__main__":
    main()
