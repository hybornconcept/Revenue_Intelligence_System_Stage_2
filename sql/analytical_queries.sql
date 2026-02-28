-- ============================================================
-- REVENUE INTELLIGENCE SYSTEM STAGE 2
-- Analytical Insight Queries (12 required)
-- Run these after seeding — each query is self-contained
-- ============================================================

-- ============================================================
-- QUERY 1: PIPELINE RISK REPORT
-- Finds stagnant & at-risk deals with health scoring
-- ============================================================
SELECT
  deal_name,
  account_name,
  account_tier,
  rep_name,
  stage,
  amount_usd,
  weighted_value,
  days_since_last_update,
  days_to_close,
  days_since_last_activity,
  health_flag,
  fn_deal_health_score(deal_id) AS health_score
FROM vw_pipeline_health
WHERE health_flag != 'healthy'
ORDER BY health_score ASC, amount_usd DESC;


-- ============================================================
-- QUERY 2: REVENUE FORECAST — Current Quarter
-- Weighted pipeline simulation by rep
-- ============================================================
WITH current_q AS (
  SELECT
    r.name                                                            AS rep,
    r.quota_usd / 4                                                   AS quarterly_quota,
    COALESCE(SUM(d.amount_usd) FILTER (
      WHERE d.stage = 'closed_won'
        AND DATE_TRUNC('quarter', d.actual_close) = DATE_TRUNC('quarter', NOW())
    ), 0)                                                             AS already_closed,
    COALESCE(SUM(d.amount_usd * d.probability / 100) FILTER (
      WHERE d.stage IN ('negotiation','proposal')
        AND DATE_TRUNC('quarter', d.expected_close) = DATE_TRUNC('quarter', NOW())
    ), 0)                                                             AS weighted_pipeline,
    COALESCE(SUM(d.amount_usd) FILTER (
      WHERE d.stage = 'negotiation'
        AND DATE_TRUNC('quarter', d.expected_close) = DATE_TRUNC('quarter', NOW())
    ), 0)                                                             AS commit
  FROM sales_reps r
  LEFT JOIN deals d ON d.owner_id = r.id
  WHERE r.is_active = TRUE
  GROUP BY r.name, r.quota_usd
)
SELECT
  rep,
  quarterly_quota,
  already_closed,
  commit,
  weighted_pipeline,
  already_closed + weighted_pipeline                                  AS forecast_total,
  ROUND((already_closed + weighted_pipeline) / NULLIF(quarterly_quota, 0) * 100, 1) AS attainment_pct,
  quarterly_quota - already_closed - weighted_pipeline               AS gap_to_quota
FROM current_q
ORDER BY attainment_pct DESC;


-- ============================================================
-- QUERY 3: MRR / ARR TREND — Month-over-Month with Growth %
-- ============================================================
SELECT
  TO_CHAR(event_month, 'Mon YYYY')  AS month,
  new_mrr,
  expansion_mrr,
  contraction_mrr,
  churned_mrr,
  net_new_mrr,
  cumulative_mrr,
  arr,
  mom_growth_pct                    AS mom_growth_pct
FROM mv_arr_trend
ORDER BY event_month;


-- ============================================================
-- QUERY 4: CHURN RISK LEADERBOARD
-- Top at-risk accounts with MRR exposure
-- ============================================================
SELECT
  account_name,
  tier,
  plan_name,
  mrr_usd                            AS monthly_revenue_at_risk,
  mrr_usd * 12                       AS annual_revenue_at_risk,
  risk_score,
  risk_level,
  subscription_status,
  usage_last_30d,
  usage_prev_30d,
  CASE
    WHEN usage_prev_30d > 0
    THEN ROUND((usage_prev_30d - usage_last_30d)::NUMERIC / usage_prev_30d * 100, 1)
    ELSE NULL
  END                                AS usage_decline_pct,
  risk_factors
FROM vw_churn_risk_dashboard
WHERE risk_level IN ('high','critical')
   OR subscription_status IN ('at_risk','churned')
ORDER BY risk_score DESC, mrr_usd DESC;


-- ============================================================
-- QUERY 5: COHORT ANALYSIS — Revenue Cohorts by Join Month
-- ============================================================
WITH cohorts AS (
  SELECT
    a.id                                             AS account_id,
    DATE_TRUNC('month', s.start_date)                AS cohort_month,
    s.mrr_usd                                        AS initial_mrr
  FROM accounts a
  JOIN subscriptions s ON s.account_id = a.id
),
monthly_status AS (
  SELECT
    c.cohort_month,
    DATE_TRUNC('month', re.event_month)              AS activity_month,
    DATE_PART('month', AGE(re.event_month, c.cohort_month))::INT AS month_number,
    COUNT(DISTINCT re.account_id)                    AS active_accounts,
    SUM(re.amount_usd) FILTER (WHERE re.amount_usd > 0) AS revenue
  FROM cohorts c
  JOIN revenue_events re ON re.account_id = c.account_id
  GROUP BY c.cohort_month, DATE_TRUNC('month', re.event_month),
           DATE_PART('month', AGE(re.event_month, c.cohort_month))
)
SELECT
  TO_CHAR(cohort_month, 'Mon YYYY')  AS cohort,
  month_number,
  active_accounts,
  revenue,
  ROUND(revenue / NULLIF(
    SUM(revenue) FILTER (WHERE month_number = 0) OVER (PARTITION BY cohort_month), 0
  ) * 100, 1)                        AS revenue_retention_pct
FROM monthly_status
ORDER BY cohort_month, month_number;


-- ============================================================
-- QUERY 6: FUNNEL CONVERSION & VELOCITY ANALYSIS
-- ============================================================
SELECT
  stage,
  stage_seq,
  deal_count,
  ROUND(avg_deal_size, 0)            AS avg_deal_size_usd,
  avg_days_in_stage                  AS avg_days_at_stage,
  COALESCE(conversion_rate_pct, 100) AS stage_conversion_pct,
  -- Identify bottleneck stages
  CASE
    WHEN avg_days_in_stage > 30  THEN '⚠ Bottleneck'
    WHEN conversion_rate_pct < 40 THEN '⚠ Low Conversion'
    ELSE '✓ Healthy'
  END                                AS stage_health
FROM vw_funnel_conversion
ORDER BY stage_seq;


-- ============================================================
-- QUERY 7: LOST DEAL ANALYSIS — Loss Reason Breakdown
-- ============================================================
SELECT
  lost_reason,
  COUNT(*)                           AS deals_lost,
  ROUND(COUNT(*)::NUMERIC / SUM(COUNT(*)) OVER () * 100, 1) AS loss_share_pct,
  ROUND(AVG(amount_usd), 0)          AS avg_deal_size,
  SUM(amount_usd)                    AS total_revenue_lost,
  -- Which stages do we mostly lose from?
  MODE() WITHIN GROUP (ORDER BY stage) AS typical_loss_stage
FROM deals
WHERE stage = 'closed_lost'
  AND lost_reason IS NOT NULL
GROUP BY lost_reason
ORDER BY deals_lost DESC;


-- ============================================================
-- QUERY 8: EXPANSION / UPSELL OPPORTUNITY SIGNALS
-- ============================================================
SELECT
  account_name,
  tier,
  plan_name,
  current_mrr,
  current_seats,
  usage_last_30d,
  usage_per_seat,
  expansion_signal,
  -- Estimated upsell revenue if they upgrade to next tier
  CASE
    WHEN plan_name = 'Business Starter' THEN current_mrr * 0.75
    WHEN plan_name = 'Business Plus'    THEN current_mrr * 0.50
    WHEN plan_name = 'Enterprise Pro'   THEN current_mrr * 0.30
    ELSE 0
  END                                AS estimated_upsell_mrr
FROM vw_expansion_signals
WHERE expansion_signal LIKE 'High%' OR expansion_signal LIKE 'Medium%'
ORDER BY usage_per_seat DESC;


-- ============================================================
-- QUERY 9: REP PERFORMANCE + QUOTA ATTAINMENT SCORECARD
-- ============================================================
SELECT
  rep_name,
  region,
  quota_usd,
  open_deals,
  deals_won,
  deals_lost,
  revenue_closed,
  weighted_pipeline,
  win_rate_pct,
  quota_attainment_pct,
  CASE
    WHEN quota_attainment_pct >= 100 THEN '🏆 Quota Hit'
    WHEN quota_attainment_pct >= 75  THEN '📈 On Track'
    WHEN quota_attainment_pct >= 50  THEN '⚠ Needs Attention'
    ELSE '🚨 At Risk'
  END                                AS performance_status,
  revenue_closed + weighted_pipeline AS projected_total
FROM vw_rep_scorecard
ORDER BY quota_attainment_pct DESC;


-- ============================================================
-- QUERY 10: ANOMALY DETECTION — Revenue Stream Irregularities
-- Flags months with unusual MRR spikes or drops (> 2 std dev)
-- ============================================================
WITH monthly_stats AS (
  SELECT
    event_month,
    net_new_mrr,
    AVG(net_new_mrr) OVER ()         AS avg_mrr,
    STDDEV(net_new_mrr) OVER ()      AS stddev_mrr
  FROM mv_monthly_revenue
),
zscore AS (
  SELECT
    event_month,
    net_new_mrr,
    ROUND((net_new_mrr - avg_mrr) / NULLIF(stddev_mrr, 0), 2) AS z_score
  FROM monthly_stats
)
SELECT
  TO_CHAR(event_month, 'Mon YYYY')   AS month,
  net_new_mrr,
  z_score,
  CASE
    WHEN z_score >  2  THEN '🚀 Abnormal Spike'
    WHEN z_score < -2  THEN '🔴 Abnormal Drop'
    WHEN z_score >  1  THEN '📈 Above Average'
    WHEN z_score < -1  THEN '📉 Below Average'
    ELSE '✓ Normal'
  END                                AS anomaly_flag
FROM zscore
ORDER BY event_month;


-- ============================================================
-- QUERY 11: CUSTOMER REVENUE SEGMENTATION (RFM)
-- ============================================================
SELECT
  account_name,
  tier,
  segment_label,
  total_revenue,
  recent_revenue,
  active_months,
  TO_CHAR(last_rev_month, 'Mon YYYY') AS last_active_month,
  ROUND(recent_revenue / NULLIF(total_revenue, 0) * 100, 1) AS recent_revenue_share_pct
FROM vw_customer_segments
ORDER BY revenue_quartile, total_revenue DESC;


-- ============================================================
-- QUERY 12: DEAL SOURCE PERFORMANCE + HISTORICAL WIN RATES
-- ============================================================
SELECT
  source_system,
  total_deals,
  won_deals,
  lost_deals,
  win_rate_pct,
  avg_deal_size,
  avg_sales_cycle                    AS avg_sales_cycle_days,
  -- What percent of total revenue each source represents
  ROUND(
    won_deals * avg_deal_size /
    NULLIF(SUM(won_deals * avg_deal_size) OVER (), 0) * 100, 1
  )                                  AS revenue_share_pct
FROM fn_win_rate_by_source()
ORDER BY win_rate_pct DESC;
