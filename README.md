# 🧠 Revenue Intelligence System Stage 2
### Remote Hustle Database Challenge — Stage 2
![Project Introduction](images/INTRO.png)


**Author:** Achara Franklyn
**Email:** acharafranklyn@gmail.com

> A production-ready PostgreSQL database backend that unifies multi-source revenue data,
> scores deal health, forecasts pipeline, detects churn, and surfaces expansion opportunities.

---

## 📁 Repository Structure

```
rhdc-stage2/
├── sql/
│   ├── schema.sql              # Full DDL: tables, indexes, triggers, enums
│   ├── views_and_functions.sql # Views, materialized views, stored functions
│   ├── seed_data.sql           # Realistic seed (≤50 rows/table, 14 months)
│   └── analytical_queries.sql  # 12 insight queries (forecasting, churn, cohorts…)
├── docs/
│   └── project_description.md    # 1-2 page write-up
├── diagrams/
│   └── er_diagram.md             # ER diagram (text + Mermaid notation)
└── README.md
```

---

## 🏗️ Architecture Overview

```
┌─────────────────────────────────────────────────────────────────┐
│                   DATA SOURCES (Simulated)                      │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────────────┐  │
│  │  CRM Export  │  │ Billing Sys  │  │  Product Usage Logs  │  │
│  │ (deals,acts) │  │(subscriptions│  │  (usage_logs table)  │  │
│  │              │  │ rev_events)  │  │                      │  │
│  └──────┬───────┘  └──────┬───────┘  └──────────┬───────────┘  │
└─────────┼─────────────────┼───────────────────── ┼─────────────┘
          │                 │                       │
          ▼                 ▼                       ▼
┌─────────────────────────────────────────────────────────────────┐
│               SUPABASE POSTGRESQL DATABASE                      │
│                                                                 │
│  CORE TABLES          ANALYTICAL LAYER        AUDIT LAYER       │
│  ─────────────        ─────────────────       ──────────────    │
│  accounts             mv_monthly_revenue      audit_log         │
│  contacts             mv_arr_trend            deal_stage_history│
│  sales_reps           vw_pipeline_health      churn_risk_scores │
│  deals                vw_rep_scorecard        forecast_snapshots│
│  deal_stage_history   vw_churn_risk_dashboard                   │
│  activities           vw_funnel_conversion                      │
│  subscriptions        vw_customer_segments                      │
│  revenue_events       vw_expansion_signals                      │
│  usage_logs                                                     │
│  churn_risk_scores    FUNCTIONS                                 │
│  forecast_snapshots   fn_forecast_summary()                     │
│                       fn_compute_churn_risk()                   │
│                       fn_deal_health_score()                    │
│                       fn_win_rate_by_source()                   │
└─────────────────────────────────────────────────────────────────┘
          │
          ▼
┌─────────────────────┐
│  SUPABASE STUDIO /  │
│  pgAdmin / API      │  ← Judges explore insights here
└─────────────────────┘
```

![System Architecture & Analysis](images/ANALYSIS.png)

---

## 🚀 Quick Setup (Supabase)

### Step 1 — Create a Supabase Project
1. Go to [https://supabase.com](https://supabase.com) → New Project
2. Choose a strong database password and save it

### Step 2 — Run Scripts in Order
Navigate to **SQL Editor** in Supabase Studio and run each file in sequence:

```
1. sql/schema.sql              ← Creates all tables, indexes, triggers
2. sql/views_and_functions.sql ← Creates views, materialized views, functions
3. sql/seed_data.sql           ← Loads realistic test data```

> ⚠️ Run each file separately. Wait for confirmation before running the next.

### Step 3 — Refresh Materialized Views
After seeding, run this once:
```sql
REFRESH MATERIALIZED VIEW mv_monthly_revenue;
REFRESH MATERIALIZED VIEW mv_arr_trend;
```

### Step 4 — Explore Insights
Run queries from `sql/analytical_queries.sql` in the SQL Editor, or connect via:

```
Host:     db.hgbuidcmtwmkdyqqjfiq.supabase.co
Port:     5432
Database: postgres
User:     postgres
Password: Legacy@RIS2026
SSL:      require
Full URI: postgresql://postgres:Legacy@RIS2026@db.hgbuidcmtwmkdyqqjfiq.supabase.co:5432/postgres
```

---

## 🔑 Access for Judges

**Option A — Supabase Studio (no setup needed):**
Share your project URL + invite judges as **Viewers** via:
Settings → Team → Invite Member

**Option B — Read-Only Database User:**
```sql
-- Create demo user (run in SQL Editor as project owner)
CREATE USER demo_judge WITH PASSWORD 'RIS_Demo2025!';
GRANT CONNECT ON DATABASE postgres TO demo_judge;
GRANT USAGE ON SCHEMA public TO demo_judge;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO demo_judge;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO demo_judge;
```

---

## 📊 Intelligence Capabilities (8 of 8 implemented)

| # | Capability | Implementation |
|---|-----------|---------------|
| 1 | **Pipeline Scoring & Risk Detection** | `vw_pipeline_health` + `fn_deal_health_score()` |
| 2 | **Revenue Forecasting** | `fn_forecast_summary()` + Query 2 |
| 3 | **Cohort Analysis & MRR/ARR Trends** | `mv_arr_trend` + `mv_monthly_revenue` + Query 5 |
| 4 | **Opportunity / Expansion Scoring** | `vw_expansion_signals` + Query 8 |
| 5 | **Churn Risk from Activity Patterns** | `fn_compute_churn_risk()` + `vw_churn_risk_dashboard` |
| 6 | **Funnel Conversion & Velocity** | `vw_funnel_conversion` + Query 6 |
| 7 | **Anomaly Detection in Revenue** | Z-score analysis in Query 10 |
| 8 | **Customer Segmentation by Revenue** | `vw_customer_segments` (RFM-style) + Query 11 |

---

![Pipeline & Performance Analytics](images/PIPELINE.png)

---


## 🔍 Sample Insight Queries

### 1. Stagnant Deals (Pipeline Risk)
```sql
SELECT deal_name, account_name, stage, amount_usd,
       days_since_last_update, health_flag,
       fn_deal_health_score(deal_id) AS score
FROM vw_pipeline_health
WHERE health_flag != 'healthy'
ORDER BY score ASC;
```

### 2. Current Quarter Forecast
```sql
SELECT * FROM fn_forecast_summary('2025-Q2');
```

### 3. ARR Trend + Month-over-Month Growth
```sql
SELECT TO_CHAR(event_month,'Mon YYYY'), arr, mom_growth_pct
FROM mv_arr_trend ORDER BY event_month;
```

### 4. Churn Risk Leaderboard
```sql
SELECT account_name, mrr_usd, risk_score, risk_level, usage_last_30d
FROM vw_churn_risk_dashboard
WHERE risk_level IN ('high','critical')
ORDER BY risk_score DESC;
```

### 5. Expansion Signals (Upsell Candidates)
```sql
SELECT account_name, plan_name, usage_per_seat, expansion_signal, estimated_upsell_mrr
FROM vw_expansion_signals
WHERE expansion_signal LIKE 'High%';
```

### 6. Revenue Anomaly Detection
```sql
-- From Query 10 in analytical_queries.sql
-- Flags months with z-score > 2 (abnormal spikes) or < -2 (drops)
```

---

## 📐 Schema Highlights

![Entity Relationship Diagram](images/ERD.png)


### 12 Core Entities
`accounts` · `contacts` · `sales_reps` · `deals` · `deal_stage_history`
· `activities` · `subscriptions` · `revenue_events` · `usage_logs`
· `churn_risk_scores` · `forecast_snapshots` · `audit_log`

### Data Integrity
- **CHECK constraints** on probabilities, event types, risk levels
- **Foreign keys** with cascade rules
- **Audit triggers** on `deals` and `subscriptions` (full INSERT/UPDATE/DELETE log)
- **Stage-change trigger** auto-populates `deal_stage_history` with days-in-stage

### Performance
- **15 indexes** on high-query columns (stage, dates, account/deal FKs)
- **2 materialized views** (`mv_monthly_revenue`, `mv_arr_trend`) for instant MRR queries
- **Unique indexes** on materialized views enabling `REFRESH CONCURRENTLY`
- **GIN index** via `pg_trgm` available for text search

### Data Sources (3 simulated)
| Source | Tables |
|--------|--------|
| CRM Export | `deals`, `activities`, `contacts`, `accounts` |
| Billing System | `subscriptions`, `revenue_events` |
| Product Usage | `usage_logs` |

---

## 🏆 Architecture Decisions

**Why PostgreSQL / Supabase?**
Window functions, CTEs, materialized views, JSONB, and stored functions make PostgreSQL uniquely suited for in-database analytics — no external ETL needed.

**Normalization vs Denormalization**
Core OLTP tables are fully normalized (3NF). The analytical layer (`mv_*`, `vw_*`) introduces controlled denormalization for query speed without duplicating source-of-truth data.

**JSONB for Churn Factors**
The `churn_risk_scores.factors` column uses JSONB to store flexible, evolving risk factor breakdowns without requiring schema migrations each time a new factor is added.

**Triggers for Data Lineage**
Audit and stage-history triggers ensure every deal movement and data change is automatically captured — enabling forensic analysis of pipeline changes without application-layer tracking.
