"""Every number on the dashboard comes from one of these SQL queries.

They are kept here as plain SQL so they can be shown during the defense.
Parameters:
    %(branch)s     branch_id, or NULL for all branches
    %(date_from)s  start of the period, or NULL for all time
    %(prev_from)s  start of the previous period of the same length, or NULL
                   (the previous period runs from prev_from up to date_from)
"""

KPI_CUSTOMERS = """
SELECT COUNT(*)
FROM customers
WHERE (%(branch)s::int IS NULL OR branch_id = %(branch)s::int)
"""

KPI_BALANCE = """
SELECT COALESCE(SUM(balance), 0)
FROM accounts
WHERE currency = 'KZT'
  AND status <> 'closed'
  AND (%(branch)s::int IS NULL OR branch_id = %(branch)s::int)
"""

KPI_VOLUME = """
SELECT COALESCE(SUM(t.amount), 0) AS volume,
       COUNT(*)                   AS operations
FROM transactions t
JOIN accounts a ON a.account_id = COALESCE(t.to_account_id, t.from_account_id)
WHERE t.status = 'completed'
  AND a.currency = 'KZT'
  AND (%(date_from)s::date IS NULL OR t.created_at >= %(date_from)s::date)
  AND (%(branch)s::int IS NULL OR a.branch_id = %(branch)s::int)
"""

KPI_LOANS = """
SELECT COALESCE(SUM(l.amount), 0) AS portfolio,
       COUNT(*)                   AS active_loans,
       (SELECT COUNT(*) FROM loans p
        JOIN accounts pa ON pa.account_id = p.account_id
        WHERE p.status = 'pending'
          AND (%(branch)s::int IS NULL OR pa.branch_id = %(branch)s::int)) AS pending
FROM loans l
JOIN accounts a ON a.account_id = l.account_id
WHERE l.status = 'approved'
  AND (%(branch)s::int IS NULL OR a.branch_id = %(branch)s::int)
"""

# ---- Trends: the small coloured change under each KPI ----

TREND_NEW_CUSTOMERS = """
SELECT COUNT(*) FILTER (WHERE registered_at >= %(date_from)s::date)                AS this_period,
       COUNT(*) FILTER (WHERE registered_at >= %(prev_from)s::date
                          AND registered_at <  %(date_from)s::date)               AS prev_period
FROM customers
WHERE (%(branch)s::int IS NULL OR branch_id = %(branch)s::int)
"""

TREND_NET_FLOW = """
SELECT COALESCE(SUM(CASE WHEN t.transaction_type = 'deposit'    THEN t.amount
                         WHEN t.transaction_type = 'withdrawal' THEN -t.amount
                         ELSE 0 END), 0) AS net_flow
FROM transactions t
JOIN accounts a ON a.account_id = COALESCE(t.to_account_id, t.from_account_id)
WHERE t.status = 'completed'
  AND a.currency = 'KZT'
  AND (%(date_from)s::date IS NULL OR t.created_at >= %(date_from)s::date)
  AND (%(branch)s::int IS NULL OR a.branch_id = %(branch)s::int)
"""

TREND_VOLUME_PREV = """
SELECT COALESCE(SUM(t.amount), 0) AS volume
FROM transactions t
JOIN accounts a ON a.account_id = COALESCE(t.to_account_id, t.from_account_id)
WHERE t.status = 'completed'
  AND a.currency = 'KZT'
  AND t.created_at >= %(prev_from)s::date
  AND t.created_at <  %(date_from)s::date
  AND (%(branch)s::int IS NULL OR a.branch_id = %(branch)s::int)
"""

CHART_MONTHLY = """
SELECT TO_CHAR(DATE_TRUNC('month', t.created_at), 'YYYY-MM') AS month,
       t.transaction_type,
       SUM(t.amount) AS volume
FROM transactions t
JOIN accounts a ON a.account_id = COALESCE(t.to_account_id, t.from_account_id)
WHERE t.status = 'completed'
  AND a.currency = 'KZT'
  AND (%(date_from)s::date IS NULL OR t.created_at >= %(date_from)s::date)
  AND (%(branch)s::int IS NULL OR a.branch_id = %(branch)s::int)
GROUP BY 1, 2
ORDER BY 1, 2
"""

CHART_BRANCHES = """
SELECT branch_id, branch_name, kzt_balance, share_of_bank_pct
FROM v_branch_performance
ORDER BY kzt_balance DESC
"""

CHART_LOAN_STATUS = """
SELECT l.status, COUNT(*) AS loans, SUM(l.amount) AS amount
FROM loans l
JOIN accounts a ON a.account_id = l.account_id
WHERE (%(branch)s::int IS NULL OR a.branch_id = %(branch)s::int)
GROUP BY l.status
ORDER BY loans DESC
"""

TABLE_TOP_CUSTOMERS = """
SELECT v.customer_id, v.full_name, v.city, v.kzt_balance, v.operations_90d,
       v.activity_segment, v.risk_level
FROM v_customer_activity v
JOIN customers c ON c.customer_id = v.customer_id
WHERE (%(branch)s::int IS NULL OR c.branch_id = %(branch)s::int)
ORDER BY v.kzt_balance DESC
LIMIT 10
"""

TABLE_LOAN_PRODUCTS = """
SELECT product, applications, active_loans, pending, approval_rate_pct,
       amount_issued, late_payments, late_rate_pct
FROM v_loan_portfolio
ORDER BY amount_issued DESC
"""
