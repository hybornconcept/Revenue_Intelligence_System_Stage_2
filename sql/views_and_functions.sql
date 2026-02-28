-- ============================================================
-- REVENUE INTELLIGENCE SYSTEM STAGE 2
-- Views, Materialized Views & Analytical Functions
-- ============================================================

-- ============================================================
-- 1. PIPELINE HEALTH VIEW
--    Real-time deal health with days stagnant, risk flags
-- ============================================================
CREATE OR REPLACE VIEW vw_pipeline_health AS
SELECT
  d.id                                                          AS deal_id,
  d.name                                                        AS deal_name,
  a.name                                                        AS account_name,
  a.tier                                                        AS account_tier,
  r.name                                                        AS rep_name,
  d.stage,
  d.amount_usd,
  d.probability,
  ROUND(d.amount_usd * d.probability / 100, 2)                 AS weighted_value,
  d.expected_close,
  DATE_PART('day', NOW() - d.updated_at)::INT                  AS days_since_last_update,
  (d.expected_close - CURRENT_DATE)::INT                       AS days_to_close,
  CASE
    WHEN d.expected_close < CURRENT_DATE                        THEN 'overdue'
    WHEN DATE_PART('day', NOW() - d.updated_at) > 30
         AND d.stage NOT IN ('closed_won','closed_lost')        THEN 'stagnant'
    WHEN (d.expected_close - CURRENT_DATE) <= 14
         AND d.stage NOT IN ('negotiation','closed_won','closed_lost') THEN 'at_risk_close'
    ELSE 'healthy'
  END                                                           AS health_flag,
  (SELECT MAX(ac.occurred_at)
   FROM activities ac
   WHERE ac.deal_id = d.id)                                     AS last_activity_date,
  DATE_PART('day', NOW() - (
    SELECT MAX(ac.occurred_at)
    FROM activities ac
    WHERE ac.deal_id = d.id
  ))::INT                                                        AS days_since_last_activity,
  d.created_at
FROM deals d
JOIN accounts a  ON a.id = d.account_id
JOIN sales_reps r ON r.id = d.owner_id
WHERE d.stage NOT IN ('closed_won', 'closed_lost');


-- ============================================================
-- 2. MATERIALIZED VIEW — MONTHLY REVENUE SUMMARY
--    Aggregated MRR movements per month (refresh periodically)
-- ============================================================
CREATE MATERIALIZED VIEW mv_monthly_revenue AS
SELECT
  event_month,
  SUM(CASE WHEN event_type = 'new_mrr'       THEN amount_usd ELSE 0 END)  AS new_mrr,
  SUM(CASE WHEN event_type = 'expansion'     THEN amount_usd ELSE 0 END)  AS expansion_mrr,
  SUM(CASE WHEN event_type = 'contraction'   THEN amount_usd ELSE 0 END)  AS contraction_mrr,
  SUM(CASE WHEN event_type = 'churn'         THEN amount_usd ELSE 0 END)  AS churned_mrr,
  SUM(CASE WHEN event_type = 'reactivation'  THEN amount_usd ELSE 0 END)  AS reactivation_mrr,
  SUM(amount_usd)                                                           AS net_new_mrr,
  COUNT(DISTINCT account_id)                                                AS accounts_active
FROM revenue_events
GROUP BY event_month
ORDER BY event_month;

CREATE UNIQUE INDEX idx_mv_monthly_revenue_month ON mv_monthly_revenue(event_month);


-- ============================================================
-- 3. MATERIALIZED VIEW — CUMULATIVE ARR + MoM GROWTH
-- ============================================================
CREATE MATERIALIZED VIEW mv_arr_trend AS
WITH monthly AS (
  SELECT
    event_month,
    SUM(amount_usd) AS net_new_mrr
  FROM revenue_events
  GROUP BY event_month
),
running AS (
  SELECT
    event_month,
    net_new_mrr,
    SUM(net_new_mrr) OVER (ORDER BY event_month)            AS cumulative_mrr,
    SUM(net_new_mrr) OVER (ORDER BY event_month) * 12       AS arr
  FROM monthly
),
running_with_lag AS (
  SELECT
    *,
    LAG(cumulative_mrr) OVER (ORDER BY event_month) AS prev_cumulative_mrr
  FROM running
)
SELECT
  event_month,
  net_new_mrr,
  cumulative_mrr,
  arr,
  CASE
    WHEN prev_cumulative_mrr IS NULL OR prev_cumulative_mrr = 0 THEN NULL
    ELSE ROUND((cumulative_mrr - prev_cumulative_mrr) / ABS(prev_cumulative_mrr) * 100, 2)
  END AS mom_growth_pct
FROM running_with_lag;

CREATE UNIQUE INDEX idx_mv_arr_trend_month ON mv_arr_trend(event_month);


-- ============================================================
-- 4. VIEW — REP PERFORMANCE SCORECARD
-- ============================================================
CREATE OR REPLACE VIEW vw_rep_scorecard AS
SELECT
  r.id                                                              AS rep_id,
  r.name                                                            AS rep_name,
  r.region,
  r.quota_usd,
  COUNT(d.id) FILTER (WHERE d.stage NOT IN ('closed_won','closed_lost')) AS open_deals,
  COUNT(d.id) FILTER (WHERE d.stage = 'closed_won')                AS deals_won,
  COUNT(d.id) FILTER (WHERE d.stage = 'closed_lost')               AS deals_lost,
  COALESCE(SUM(d.amount_usd) FILTER (WHERE d.stage = 'closed_won'), 0) AS revenue_closed,
  COALESCE(SUM(d.amount_usd * d.probability / 100)
    FILTER (WHERE d.stage NOT IN ('closed_won','closed_lost')), 0) AS weighted_pipeline,
  ROUND(
    COUNT(d.id) FILTER (WHERE d.stage = 'closed_won')::NUMERIC /
    NULLIF(COUNT(d.id) FILTER (WHERE d.stage IN ('closed_won','closed_lost')), 0) * 100, 1
  )                                                                 AS win_rate_pct,
  ROUND(
    COALESCE(SUM(d.amount_usd) FILTER (WHERE d.stage = 'closed_won'), 0) /
    NULLIF(r.quota_usd, 0) * 100, 1
  )                                                                 AS quota_attainment_pct
FROM sales_reps r
LEFT JOIN deals d ON d.owner_id = r.id
WHERE r.is_active = TRUE
GROUP BY r.id, r.name, r.region, r.quota_usd;


-- ============================================================
-- 5. VIEW — CHURN RISK DASHBOARD
--    Combines subscription health + usage decline + churn scores
-- ============================================================
CREATE OR REPLACE VIEW vw_churn_risk_dashboard AS
SELECT
  a.id                                                               AS account_id,
  a.name                                                             AS account_name,
  a.tier,
  s.plan_name,
  s.mrr_usd,
  s.status                                                           AS subscription_status,
  s.start_date                                                       AS subscription_start,
  crs.score                                                          AS risk_score,
  crs.risk_level,
  crs.factors                                                        AS risk_factors,
  -- Latest 30-day usage vs prior 30-day usage (from usage_logs)
  COALESCE((
    SELECT SUM(ul.usage_count)
    FROM usage_logs ul
    WHERE ul.account_id = a.id
      AND ul.log_date >= DATE_TRUNC('month', NOW()) - INTERVAL '1 month'
      AND ul.log_date <  DATE_TRUNC('month', NOW())
  ), 0)                                                              AS usage_last_30d,
  COALESCE((
    SELECT SUM(ul.usage_count)
    FROM usage_logs ul
    WHERE ul.account_id = a.id
      AND ul.log_date >= DATE_TRUNC('month', NOW()) - INTERVAL '2 months'
      AND ul.log_date <  DATE_TRUNC('month', NOW()) - INTERVAL '1 month'
  ), 0)                                                              AS usage_prev_30d,
  -- Last revenue event
  (SELECT re.event_type FROM revenue_events re
   WHERE re.account_id = a.id ORDER BY re.event_month DESC LIMIT 1) AS last_rev_event,
  crs.scored_at
FROM accounts a
JOIN subscriptions s       ON s.account_id = a.id
LEFT JOIN churn_risk_scores crs ON crs.account_id = a.id
WHERE s.status IN ('active','at_risk','churned')
ORDER BY crs.score DESC NULLS LAST;


-- ============================================================
-- 6. VIEW — DEAL FUNNEL CONVERSION & VELOCITY
-- ============================================================
CREATE OR REPLACE VIEW vw_funnel_conversion AS
WITH stage_order AS (
  SELECT unnest(ARRAY['prospect','qualified','demo','proposal','negotiation','closed_won']) AS stage,
         generate_series(1,6) AS stage_seq
),
deal_counts AS (
  SELECT d.stage, COUNT(*) AS deal_count, AVG(d.amount_usd) AS avg_deal_size
  FROM deals d
  GROUP BY d.stage
),
avg_velocity AS (
  SELECT
    dsh.from_stage,
    ROUND(AVG(dsh.days_in_stage), 1) AS avg_days_in_stage
  FROM deal_stage_history dsh
  WHERE dsh.days_in_stage IS NOT NULL
  GROUP BY dsh.from_stage
)
SELECT
  so.stage,
  so.stage_seq,
  COALESCE(dc.deal_count, 0)    AS deal_count,
  COALESCE(dc.avg_deal_size, 0) AS avg_deal_size,
  av.avg_days_in_stage,
  ROUND(
    COALESCE(dc.deal_count, 0)::NUMERIC /
    NULLIF(LAG(COALESCE(dc.deal_count,0)) OVER (ORDER BY so.stage_seq), 0) * 100, 1
  )                              AS conversion_rate_pct
FROM stage_order so
LEFT JOIN deal_counts dc ON dc.stage::TEXT = so.stage
LEFT JOIN avg_velocity av ON av.from_stage::TEXT = so.stage
ORDER BY so.stage_seq;


-- ============================================================
-- 7. VIEW — CUSTOMER REVENUE SEGMENTATION (RFM-style)
-- ============================================================
CREATE OR REPLACE VIEW vw_customer_segments AS
WITH account_revenue AS (
  SELECT
    a.id,
    a.name,
    a.tier,
    COALESCE(SUM(re.amount_usd) FILTER (WHERE re.event_type IN ('new_mrr','expansion')), 0) AS total_revenue,
    COALESCE(SUM(re.amount_usd) FILTER (WHERE re.event_month >= NOW() - INTERVAL '3 months'), 0) AS recent_revenue,
    COUNT(DISTINCT re.event_month) AS active_months,
    MAX(re.event_month) AS last_rev_month
  FROM accounts a
  LEFT JOIN revenue_events re ON re.account_id = a.id
  GROUP BY a.id, a.name, a.tier
),
ranked AS (
  SELECT *,
    NTILE(4) OVER (ORDER BY total_revenue DESC) AS revenue_quartile
  FROM account_revenue
)
SELECT
  id          AS account_id,
  name        AS account_name,
  tier,
  total_revenue,
  recent_revenue,
  active_months,
  last_rev_month,
  revenue_quartile,
  CASE revenue_quartile
    WHEN 1 THEN 'Champions'
    WHEN 2 THEN 'Growth Accounts'
    WHEN 3 THEN 'Developing'
    WHEN 4 THEN 'At-Risk / Low Value'
  END AS segment_label
FROM ranked
ORDER BY total_revenue DESC;


-- ============================================================
-- 8. VIEW — UPSELL / EXPANSION OPPORTUNITY SIGNALS
-- ============================================================
CREATE OR REPLACE VIEW vw_expansion_signals AS
SELECT
  a.id           AS account_id,
  a.name         AS account_name,
  a.tier,
  s.plan_name,
  s.mrr_usd      AS current_mrr,
  s.seats        AS current_seats,
  -- Usage-to-seat ratio: high ratio = needs more seats
  COALESCE((
    SELECT SUM(ul.usage_count)
    FROM usage_logs ul
    WHERE ul.account_id = a.id
      AND ul.log_date >= CURRENT_DATE - INTERVAL '30 days'
  ), 0)                                        AS usage_last_30d,
  ROUND(
    COALESCE((
      SELECT SUM(ul.usage_count)
      FROM usage_logs ul
      WHERE ul.account_id = a.id
        AND ul.log_date >= CURRENT_DATE - INTERVAL '30 days'
    ), 0)::NUMERIC / NULLIF(s.seats, 0), 1
  )                                             AS usage_per_seat,
  CASE
    WHEN COALESCE((
      SELECT SUM(ul.usage_count)
      FROM usage_logs ul
      WHERE ul.account_id = a.id
        AND ul.log_date >= CURRENT_DATE - INTERVAL '30 days'
    ), 0) / NULLIF(s.seats, 0) > 50            THEN 'High — Immediate Upsell'
    WHEN COALESCE((
      SELECT SUM(ul.usage_count)
      FROM usage_logs ul
      WHERE ul.account_id = a.id
        AND ul.log_date >= CURRENT_DATE - INTERVAL '30 days'
    ), 0) / NULLIF(s.seats, 0) BETWEEN 20 AND 50 THEN 'Medium — Monitor'
    ELSE 'Low'
  END                                           AS expansion_signal
FROM accounts a
JOIN subscriptions s ON s.account_id = a.id
WHERE s.status IN ('active','expanded')
ORDER BY usage_per_seat DESC NULLS LAST;


-- ============================================================
-- FUNCTIONS
-- ============================================================

-- FUNCTION 1: Weighted Pipeline Forecast for a given period
-- Usage: SELECT * FROM fn_forecast_summary('2025-Q2');
-- ============================================================
CREATE OR REPLACE FUNCTION fn_forecast_summary(p_period TEXT)
RETURNS TABLE (
  rep_name          TEXT,
  quota_usd         NUMERIC,
  commit_amount     NUMERIC,
  best_case         NUMERIC,
  weighted_pipe     NUMERIC,
  actual_closed     NUMERIC,
  forecast_gap      NUMERIC,
  coverage_ratio    NUMERIC
) AS $$
DECLARE
  v_start DATE;
  v_end   DATE;
BEGIN
  -- Parse period like '2025-Q2'
  v_start := DATE_TRUNC('quarter',
    TO_DATE(
      SPLIT_PART(p_period,'-',1) || '-' ||
      replace(
        replace(
          replace(
            replace(SPLIT_PART(p_period,'-',2), 'Q1', '01'),
            'Q2', '04'),
          'Q3', '07'),
        'Q4', '10') || '-01', 'YYYY-MM-DD'
    )
  );
  v_end := v_start + INTERVAL '3 months' - INTERVAL '1 day';

  RETURN QUERY
  SELECT
    r.name,
    r.quota_usd / 4,   -- quarterly quota
    -- Commit: negotiation stage deals
    COALESCE(SUM(d.amount_usd) FILTER (
      WHERE d.stage = 'negotiation'
        AND d.expected_close BETWEEN v_start AND v_end
    ), 0),
    -- Best case: proposal + negotiation
    COALESCE(SUM(d.amount_usd) FILTER (
      WHERE d.stage IN ('proposal','negotiation')
        AND d.expected_close BETWEEN v_start AND v_end
    ), 0),
    -- Weighted pipeline
    COALESCE(SUM(d.amount_usd * d.probability / 100) FILTER (
      WHERE d.stage NOT IN ('closed_won','closed_lost')
        AND d.expected_close BETWEEN v_start AND v_end
    ), 0),
    -- Actual closed
    COALESCE(SUM(d.amount_usd) FILTER (
      WHERE d.stage = 'closed_won'
        AND d.actual_close BETWEEN v_start AND v_end
    ), 0),
    -- Forecast gap (quota - actual - weighted)
    (r.quota_usd / 4) - COALESCE(SUM(d.amount_usd) FILTER (
      WHERE d.stage = 'closed_won'
        AND d.actual_close BETWEEN v_start AND v_end
    ), 0) - COALESCE(SUM(d.amount_usd * d.probability / 100) FILTER (
      WHERE d.stage NOT IN ('closed_won','closed_lost')
        AND d.expected_close BETWEEN v_start AND v_end
    ), 0),
    -- Coverage ratio (pipeline / gap)
    ROUND(
      COALESCE(SUM(d.amount_usd * d.probability / 100) FILTER (
        WHERE d.stage NOT IN ('closed_won','closed_lost')
          AND d.expected_close BETWEEN v_start AND v_end
      ), 0) / NULLIF(r.quota_usd / 4, 0) * 100, 1
    )
  FROM sales_reps r
  LEFT JOIN deals d ON d.owner_id = r.id
  WHERE r.is_active = TRUE
  GROUP BY r.name, r.quota_usd;
END;
$$ LANGUAGE plpgsql;


-- FUNCTION 2: Compute and upsert churn risk scores
-- Usage: SELECT fn_compute_churn_risk('account-uuid-here');
-- ============================================================
CREATE OR REPLACE FUNCTION fn_compute_churn_risk(p_account_id UUID)
RETURNS NUMERIC AS $$
DECLARE
  v_score           NUMERIC := 0;
  v_usage_now       NUMERIC;
  v_usage_prev      NUMERIC;
  v_decline_pct     NUMERIC;
  v_contraction_cnt INT;
  v_days_inactive   INT;
  v_risk_level      TEXT;
BEGIN
  -- Usage last 30 days vs prior 30 days
  SELECT COALESCE(SUM(usage_count), 0) INTO v_usage_now
  FROM usage_logs
  WHERE account_id = p_account_id
    AND log_date >= CURRENT_DATE - INTERVAL '30 days';

  SELECT COALESCE(SUM(usage_count), 0) INTO v_usage_prev
  FROM usage_logs
  WHERE account_id = p_account_id
    AND log_date >= CURRENT_DATE - INTERVAL '60 days'
    AND log_date <  CURRENT_DATE - INTERVAL '30 days';

  -- Usage decline score (max 40 pts)
  IF v_usage_prev > 0 THEN
    v_decline_pct := (v_usage_prev - v_usage_now) / v_usage_prev * 100;
    v_score := v_score + LEAST(v_decline_pct * 0.4, 40);
  ELSIF v_usage_now = 0 THEN
    v_score := v_score + 40;  -- no usage at all
  END IF;

  -- Contraction events last 3 months (max 25 pts)
  SELECT COUNT(*) INTO v_contraction_cnt
  FROM revenue_events
  WHERE account_id = p_account_id
    AND event_type = 'contraction'
    AND event_month >= DATE_TRUNC('month', NOW()) - INTERVAL '3 months';
  v_score := v_score + LEAST(v_contraction_cnt * 12, 25);

  -- Days since last activity (max 20 pts)
  SELECT COALESCE(DATE_PART('day', NOW() - MAX(occurred_at))::INT, 999)
  INTO v_days_inactive
  FROM activities
  WHERE account_id = p_account_id;

  IF v_days_inactive > 60 THEN v_score := v_score + 20;
  ELSIF v_days_inactive > 30 THEN v_score := v_score + 10;
  ELSIF v_days_inactive > 14 THEN v_score := v_score + 5;
  END IF;

  -- Support ticket proxy via JSONB factors already set: skip here
  -- Subscription status penalty (max 15 pts)
  IF EXISTS (
    SELECT 1 FROM subscriptions
    WHERE account_id = p_account_id AND status = 'at_risk'
  ) THEN
    v_score := v_score + 15;
  END IF;

  v_score := LEAST(GREATEST(ROUND(v_score, 2), 0), 100);

  v_risk_level := CASE
    WHEN v_score >= 75 THEN 'critical'
    WHEN v_score >= 55 THEN 'high'
    WHEN v_score >= 30 THEN 'medium'
    ELSE 'low'
  END;

  -- Upsert result
  INSERT INTO churn_risk_scores (account_id, score, risk_level, factors)
  VALUES (p_account_id, v_score, v_risk_level,
    jsonb_build_object(
      'usage_now', v_usage_now,
      'usage_prev', v_usage_prev,
      'decline_pct', COALESCE(v_decline_pct, 0),
      'contraction_events', v_contraction_cnt,
      'days_inactive', v_days_inactive
    )
  )
  ON CONFLICT DO NOTHING;

  RETURN v_score;
END;
$$ LANGUAGE plpgsql;


-- FUNCTION 3: Deal health score (0–100, higher = healthier)
-- Usage: SELECT fn_deal_health_score('deal-uuid');
-- ============================================================
CREATE OR REPLACE FUNCTION fn_deal_health_score(p_deal_id UUID)
RETURNS NUMERIC AS $$
DECLARE
  v_score          NUMERIC := 100;
  v_days_stagnant  INT;
  v_days_overdue   INT;
  v_activity_count INT;
BEGIN
  -- Days without stage update
  SELECT DATE_PART('day', NOW() - updated_at)::INT
  INTO v_days_stagnant
  FROM deals WHERE id = p_deal_id;

  IF v_days_stagnant > 45 THEN v_score := v_score - 40;
  ELSIF v_days_stagnant > 30 THEN v_score := v_score - 25;
  ELSIF v_days_stagnant > 14 THEN v_score := v_score - 10;
  END IF;

  -- Overdue close date
  SELECT GREATEST((CURRENT_DATE - expected_close)::INT, 0)
  INTO v_days_overdue
  FROM deals WHERE id = p_deal_id;

  IF v_days_overdue > 30 THEN v_score := v_score - 30;
  ELSIF v_days_overdue > 0 THEN v_score := v_score - 15;
  END IF;

  -- Activity richness (recent touches)
  SELECT COUNT(*) INTO v_activity_count
  FROM activities
  WHERE deal_id = p_deal_id
    AND occurred_at >= NOW() - INTERVAL '30 days';

  IF v_activity_count = 0 THEN v_score := v_score - 20;
  ELSIF v_activity_count >= 3 THEN v_score := v_score + 10;
  END IF;

  RETURN LEAST(GREATEST(ROUND(v_score, 2), 0), 100);
END;
$$ LANGUAGE plpgsql;


-- FUNCTION 4: Win rate by stage transition (historical)
-- Usage: SELECT * FROM fn_win_rate_by_source();
-- ============================================================
CREATE OR REPLACE FUNCTION fn_win_rate_by_source()
RETURNS TABLE (
  source_system    TEXT,
  total_deals      BIGINT,
  won_deals        BIGINT,
  lost_deals       BIGINT,
  win_rate_pct     NUMERIC,
  avg_deal_size    NUMERIC,
  avg_sales_cycle  NUMERIC
) AS $$
BEGIN
  RETURN QUERY
  SELECT
    d.source_system::TEXT,
    COUNT(*)                                              AS total_deals,
    COUNT(*) FILTER (WHERE d.stage = 'closed_won')        AS won_deals,
    COUNT(*) FILTER (WHERE d.stage = 'closed_lost')       AS lost_deals,
    ROUND(
      COUNT(*) FILTER (WHERE d.stage = 'closed_won')::NUMERIC /
      NULLIF(COUNT(*) FILTER (WHERE d.stage IN ('closed_won','closed_lost')), 0) * 100, 1
    )                                                     AS win_rate_pct,
    ROUND(AVG(d.amount_usd) FILTER (WHERE d.stage = 'closed_won'), 2) AS avg_deal_size,
    ROUND(AVG(
      (d.actual_close - d.created_at::DATE)::INT
    ) FILTER (WHERE d.stage = 'closed_won'), 0)           AS avg_sales_cycle
  FROM deals d
  GROUP BY d.source_system;
END;
$$ LANGUAGE plpgsql;


-- ============================================================
-- REFRESH HELPER — call this on a schedule in Supabase
-- ============================================================
CREATE OR REPLACE FUNCTION fn_refresh_materialized_views()
RETURNS VOID AS $$
BEGIN
  REFRESH MATERIALIZED VIEW CONCURRENTLY mv_monthly_revenue;
  REFRESH MATERIALIZED VIEW CONCURRENTLY mv_arr_trend;
END;
$$ LANGUAGE plpgsql;
