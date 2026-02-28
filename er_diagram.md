# ER Diagram — Revenue Intelligence System (RIS)

## Entity Relationship Diagram (Mermaid)

```mermaid
erDiagram
    accounts {
        UUID id PK
        TEXT name
        TEXT industry
        TEXT country
        customer_tier tier
        INT employee_count
        NUMERIC annual_revenue
        TEXT crm_account_id
    }

    contacts {
        UUID id PK
        UUID account_id FK
        TEXT first_name
        TEXT last_name
        TEXT email
        TEXT job_title
        BOOLEAN is_decision_maker
    }

    sales_reps {
        UUID id PK
        TEXT name
        TEXT email
        TEXT region
        NUMERIC quota_usd
        DATE hire_date
        BOOLEAN is_active
    }

    deals {
        UUID id PK
        UUID account_id FK
        UUID contact_id FK
        UUID owner_id FK
        TEXT name
        deal_stage stage
        NUMERIC amount_usd
        NUMERIC probability
        DATE expected_close
        DATE actual_close
        TEXT lost_reason
        source_system source_system
    }

    deal_stage_history {
        UUID id PK
        UUID deal_id FK
        deal_stage from_stage
        deal_stage to_stage
        TIMESTAMPTZ changed_at
        INT days_in_stage
    }

    activities {
        UUID id PK
        UUID deal_id FK
        UUID account_id FK
        UUID contact_id FK
        UUID rep_id FK
        activity_type type
        TEXT subject
        TIMESTAMPTZ occurred_at
        INT duration_min
        source_system source_system
    }

    subscriptions {
        UUID id PK
        UUID account_id FK
        TEXT plan_name
        NUMERIC mrr_usd
        NUMERIC arr_usd
        subscription_status status
        INT seats
        DATE start_date
        DATE end_date
    }

    revenue_events {
        UUID id PK
        UUID account_id FK
        UUID subscription_id FK
        TEXT event_type
        NUMERIC amount_usd
        DATE event_month
        source_system source_system
    }

    usage_logs {
        UUID id PK
        UUID account_id FK
        TEXT feature_name
        INT usage_count
        DATE log_date
        source_system source_system
    }

    churn_risk_scores {
        UUID id PK
        UUID account_id FK
        NUMERIC score
        TEXT risk_level
        JSONB factors
        TIMESTAMPTZ scored_at
    }

    forecast_snapshots {
        UUID id PK
        UUID rep_id FK
        DATE snap_date
        TEXT forecast_period
        NUMERIC commit_amount
        NUMERIC best_case
        NUMERIC weighted_pipe
        NUMERIC actual_closed
        NUMERIC quota
    }

    audit_log {
        BIGINT id PK
        TEXT table_name
        UUID record_id
        TEXT action
        JSONB old_data
        JSONB new_data
        TIMESTAMPTZ changed_at
    }

    accounts ||--o{ contacts : "has"
    accounts ||--o{ deals : "owns"
    accounts ||--o{ subscriptions : "has"
    accounts ||--o{ revenue_events : "generates"
    accounts ||--o{ usage_logs : "produces"
    accounts ||--o{ churn_risk_scores : "receives"
    accounts ||--o{ activities : "involved in"

    sales_reps ||--o{ deals : "owns"
    sales_reps ||--o{ activities : "performs"
    sales_reps ||--o{ forecast_snapshots : "has"

    contacts ||--o{ deals : "associated with"
    contacts ||--o{ activities : "participates in"

    deals ||--o{ deal_stage_history : "tracks"
    deals ||--o{ activities : "has"

    subscriptions ||--o{ revenue_events : "generates"
```

## Data Flow Diagram

```
CRM EXPORT              BILLING SYSTEM          PRODUCT USAGE
─────────────           ───────────────         ─────────────
accounts      ──────►   subscriptions  ──────►  usage_logs
contacts               revenue_events
deals
activities
deal_stage_history
                                │
                                ▼
                    ┌───────────────────────┐
                    │   ANALYTICAL LAYER    │
                    ├───────────────────────┤
                    │ mv_monthly_revenue    │
                    │ mv_arr_trend          │
                    │ vw_pipeline_health    │
                    │ vw_rep_scorecard      │
                    │ vw_churn_risk_dash    │
                    │ vw_funnel_conversion  │
                    │ vw_customer_segments  │
                    │ vw_expansion_signals  │
                    ├───────────────────────┤
                    │ fn_forecast_summary() │
                    │ fn_compute_churn()    │
                    │ fn_deal_health_score()│
                    │ fn_win_rate_by_src()  │
                    └───────────┬───────────┘
                                │
                    ┌───────────▼───────────┐
                    │   INSIGHT QUERIES     │
                    │   (12 analytical)     │
                    └───────────────────────┘
```

## Key Relationships Summary

| Relationship | Type | Description |
|---|---|---|
| accounts → deals | 1:many | Each account can have multiple deals |
| accounts → subscriptions | 1:many | Each account can have multiple plans |
| accounts → revenue_events | 1:many | MRR movements tracked per account |
| accounts → usage_logs | 1:many | Feature usage tracked per account |
| deals → deal_stage_history | 1:many | Every stage change is recorded |
| deals → activities | 1:many | Calls, emails, meetings per deal |
| sales_reps → deals | 1:many | Each rep owns multiple deals |
| subscriptions → revenue_events | 1:many | Billing events linked to subscriptions |
