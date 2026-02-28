-- ============================================================
-- REVENUE INTELLIGENCE SYSTEM STAGE 2
-- Schema DDL - PostgreSQL / Supabase
-- ============================================================

-- Enable required extensions
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";  -- for fuzzy text search

-- ============================================================
-- ENUMS
-- ============================================================
CREATE TYPE deal_stage AS ENUM (
  'prospect', 'qualified', 'demo', 'proposal', 'negotiation', 'closed_won', 'closed_lost'
);

CREATE TYPE activity_type AS ENUM (
  'call', 'email', 'meeting', 'demo', 'proposal_sent', 'contract_sent', 'follow_up', 'note'
);

CREATE TYPE customer_tier AS ENUM ('enterprise', 'mid_market', 'smb', 'startup');

CREATE TYPE subscription_status AS ENUM ('active', 'churned', 'at_risk', 'expanded', 'new');

CREATE TYPE source_system AS ENUM ('crm', 'usage_log', 'billing', 'support', 'marketing');

-- ============================================================
-- CORE ENTITIES
-- ============================================================

-- 1. ACCOUNTS (from CRM)
CREATE TABLE accounts (
  id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  name          TEXT NOT NULL,
  industry      TEXT,
  country       TEXT DEFAULT 'Nigeria',
  tier          customer_tier NOT NULL DEFAULT 'smb',
  employee_count INT,
  annual_revenue NUMERIC(15,2),
  crm_account_id TEXT UNIQUE,           -- from CRM export
  created_at    TIMESTAMPTZ DEFAULT NOW(),
  updated_at    TIMESTAMPTZ DEFAULT NOW()
);

-- 2. CONTACTS
CREATE TABLE contacts (
  id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  account_id    UUID NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  first_name    TEXT NOT NULL,
  last_name     TEXT NOT NULL,
  email         TEXT UNIQUE,
  phone         TEXT,
  job_title     TEXT,
  is_decision_maker BOOLEAN DEFAULT FALSE,
  created_at    TIMESTAMPTZ DEFAULT NOW()
);

-- 3. SALES REPS
CREATE TABLE sales_reps (
  id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  name          TEXT NOT NULL,
  email         TEXT UNIQUE NOT NULL,
  region        TEXT,
  quota_usd     NUMERIC(15,2),
  hire_date     DATE,
  is_active     BOOLEAN DEFAULT TRUE,
  created_at    TIMESTAMPTZ DEFAULT NOW()
);

-- 4. DEALS / OPPORTUNITIES (core pipeline table — from CRM)
CREATE TABLE deals (
  id               UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  account_id       UUID NOT NULL REFERENCES accounts(id),
  contact_id       UUID REFERENCES contacts(id),
  owner_id         UUID REFERENCES sales_reps(id),
  name             TEXT NOT NULL,
  stage            deal_stage NOT NULL DEFAULT 'prospect',
  amount_usd       NUMERIC(15,2) NOT NULL DEFAULT 0,
  probability      NUMERIC(5,2) CHECK (probability BETWEEN 0 AND 100),
  expected_close   DATE,
  actual_close     DATE,
  lost_reason      TEXT,
  source_system    source_system DEFAULT 'crm',
  crm_deal_id      TEXT UNIQUE,
  created_at       TIMESTAMPTZ DEFAULT NOW(),
  updated_at       TIMESTAMPTZ DEFAULT NOW()
);

-- 5. DEAL STAGE HISTORY (tracks pipeline movement)
CREATE TABLE deal_stage_history (
  id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  deal_id       UUID NOT NULL REFERENCES deals(id) ON DELETE CASCADE,
  from_stage    deal_stage,
  to_stage      deal_stage NOT NULL,
  changed_at    TIMESTAMPTZ DEFAULT NOW(),
  changed_by    UUID REFERENCES sales_reps(id),
  days_in_stage INT  -- computed/denormalized for speed
);

-- 6. ACTIVITIES (from CRM + engagement logs)
CREATE TABLE activities (
  id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  deal_id       UUID REFERENCES deals(id),
  account_id    UUID REFERENCES accounts(id),
  contact_id    UUID REFERENCES contacts(id),
  rep_id        UUID REFERENCES sales_reps(id),
  type          activity_type NOT NULL,
  subject       TEXT,
  notes         TEXT,
  occurred_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  duration_min  INT,
  source_system source_system DEFAULT 'crm',
  created_at    TIMESTAMPTZ DEFAULT NOW()
);

-- 7. SUBSCRIPTIONS (from Billing system)
CREATE TABLE subscriptions (
  id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  account_id      UUID NOT NULL REFERENCES accounts(id),
  plan_name       TEXT NOT NULL,
  mrr_usd         NUMERIC(12,2) NOT NULL DEFAULT 0,
  arr_usd         NUMERIC(12,2) GENERATED ALWAYS AS (mrr_usd * 12) STORED,
  status          subscription_status NOT NULL DEFAULT 'new',
  seats           INT DEFAULT 1,
  start_date      DATE NOT NULL,
  end_date        DATE,
  billing_system_id TEXT UNIQUE,
  created_at      TIMESTAMPTZ DEFAULT NOW(),
  updated_at      TIMESTAMPTZ DEFAULT NOW()
);

-- 8. REVENUE EVENTS (from Billing — monthly snapshots)
CREATE TABLE revenue_events (
  id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  account_id    UUID NOT NULL REFERENCES accounts(id),
  subscription_id UUID REFERENCES subscriptions(id),
  event_type    TEXT NOT NULL CHECK (event_type IN ('new_mrr','expansion','contraction','churn','reactivation')),
  amount_usd    NUMERIC(12,2) NOT NULL,
  event_month   DATE NOT NULL,   -- first day of month
  source_system source_system DEFAULT 'billing',
  created_at    TIMESTAMPTZ DEFAULT NOW()
);

-- 9. PRODUCT USAGE LOGS (from Usage/Product system)
CREATE TABLE usage_logs (
  id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  account_id    UUID NOT NULL REFERENCES accounts(id),
  feature_name  TEXT NOT NULL,
  usage_count   INT NOT NULL DEFAULT 0,
  log_date      DATE NOT NULL,
  source_system source_system DEFAULT 'usage_log',
  created_at    TIMESTAMPTZ DEFAULT NOW()
);

-- 10. FORECASTS (analytical — stores computed forecast snapshots)
CREATE TABLE forecast_snapshots (
  id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  snap_date       DATE NOT NULL,
  rep_id          UUID REFERENCES sales_reps(id),
  forecast_period TEXT NOT NULL,   -- e.g. '2024-Q1'
  commit_amount   NUMERIC(15,2) DEFAULT 0,
  best_case       NUMERIC(15,2) DEFAULT 0,
  weighted_pipe   NUMERIC(15,2) DEFAULT 0,
  actual_closed   NUMERIC(15,2) DEFAULT 0,
  quota           NUMERIC(15,2) DEFAULT 0,
  created_at      TIMESTAMPTZ DEFAULT NOW()
);

-- 11. CHURN RISK SCORES (analytical — computed and stored)
CREATE TABLE churn_risk_scores (
  id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  account_id      UUID NOT NULL REFERENCES accounts(id),
  score           NUMERIC(5,2) CHECK (score BETWEEN 0 AND 100),
  risk_level      TEXT CHECK (risk_level IN ('low','medium','high','critical')),
  factors         JSONB,            -- breakdown of contributing factors
  scored_at       TIMESTAMPTZ DEFAULT NOW(),
  valid_until     TIMESTAMPTZ DEFAULT NOW() + INTERVAL '30 days'
);

-- 12. AUDIT LOG (data integrity trail)
CREATE TABLE audit_log (
  id          BIGSERIAL PRIMARY KEY,
  table_name  TEXT NOT NULL,
  record_id   UUID NOT NULL,
  action      TEXT NOT NULL CHECK (action IN ('INSERT','UPDATE','DELETE')),
  old_data    JSONB,
  new_data    JSONB,
  changed_by  TEXT DEFAULT current_user,
  changed_at  TIMESTAMPTZ DEFAULT NOW()
);

-- ============================================================
-- INDEXES FOR PERFORMANCE
-- ============================================================
CREATE INDEX idx_deals_account      ON deals(account_id);
CREATE INDEX idx_deals_owner        ON deals(owner_id);
CREATE INDEX idx_deals_stage        ON deals(stage);
CREATE INDEX idx_deals_close_date   ON deals(expected_close);
CREATE INDEX idx_deals_created      ON deals(created_at);

CREATE INDEX idx_activities_deal    ON activities(deal_id);
CREATE INDEX idx_activities_account ON activities(account_id);
CREATE INDEX idx_activities_date    ON activities(occurred_at);

CREATE INDEX idx_rev_events_account ON revenue_events(account_id);
CREATE INDEX idx_rev_events_month   ON revenue_events(event_month);

CREATE INDEX idx_usage_account_date ON usage_logs(account_id, log_date);
CREATE INDEX idx_subscriptions_acct ON subscriptions(account_id);
CREATE INDEX idx_subscriptions_stat ON subscriptions(status);

CREATE INDEX idx_stage_history_deal ON deal_stage_history(deal_id);
CREATE INDEX idx_churn_account      ON churn_risk_scores(account_id);

-- ============================================================
-- UPDATED_AT TRIGGER FUNCTION
-- ============================================================
CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_deals_updated
  BEFORE UPDATE ON deals
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_accounts_updated
  BEFORE UPDATE ON accounts
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TRIGGER trg_subscriptions_updated
  BEFORE UPDATE ON subscriptions
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ============================================================
-- AUDIT TRIGGER
-- ============================================================
CREATE OR REPLACE FUNCTION audit_trigger_fn()
RETURNS TRIGGER AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO audit_log(table_name, record_id, action, new_data)
    VALUES (TG_TABLE_NAME, NEW.id, 'INSERT', row_to_json(NEW)::JSONB);
  ELSIF TG_OP = 'UPDATE' THEN
    INSERT INTO audit_log(table_name, record_id, action, old_data, new_data)
    VALUES (TG_TABLE_NAME, NEW.id, 'UPDATE', row_to_json(OLD)::JSONB, row_to_json(NEW)::JSONB);
  ELSIF TG_OP = 'DELETE' THEN
    INSERT INTO audit_log(table_name, record_id, action, old_data)
    VALUES (TG_TABLE_NAME, OLD.id, 'DELETE', row_to_json(OLD)::JSONB);
  END IF;
  RETURN COALESCE(NEW, OLD);
END;
$$ LANGUAGE plpgsql;

-- Attach audit triggers to key tables
CREATE TRIGGER audit_deals
  AFTER INSERT OR UPDATE OR DELETE ON deals
  FOR EACH ROW EXECUTE FUNCTION audit_trigger_fn();

CREATE TRIGGER audit_subscriptions
  AFTER INSERT OR UPDATE OR DELETE ON subscriptions
  FOR EACH ROW EXECUTE FUNCTION audit_trigger_fn();

-- ============================================================
-- DEAL STAGE HISTORY AUTO-CAPTURE TRIGGER
-- ============================================================
CREATE OR REPLACE FUNCTION capture_stage_change()
RETURNS TRIGGER AS $$
BEGIN
  IF OLD.stage IS DISTINCT FROM NEW.stage THEN
    INSERT INTO deal_stage_history(deal_id, from_stage, to_stage, changed_by,
      days_in_stage)
    VALUES (
      NEW.id, OLD.stage, NEW.stage, NEW.owner_id,
      EXTRACT(DAY FROM NOW() - OLD.updated_at)::INT
    );
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_capture_stage
  AFTER UPDATE ON deals
  FOR EACH ROW EXECUTE FUNCTION capture_stage_change();
