-- Bank Management System: 3 analytical reports (views)
-- Run after files 01-05. The Django dashboard can read these views directly.

DROP VIEW IF EXISTS v_branch_performance, v_loan_portfolio, v_customer_activity;

-------------------------------------------------------------------------------
-- REPORT 1. Branch performance
-- Question: which branches hold the most money and bring the most activity?
-------------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_branch_performance AS
WITH acc AS (
    SELECT branch_id,
           COUNT(*)                                           AS accounts,
           COUNT(DISTINCT customer_id)                        AS customers,
           SUM(balance) FILTER (WHERE currency = 'KZT')       AS kzt_balance
    FROM accounts
    GROUP BY branch_id
),
flow AS (
    SELECT a.branch_id,
           SUM(t.amount) FILTER (WHERE t.transaction_type = 'deposit'    AND t.to_account_id   = a.account_id) AS deposits,
           SUM(t.amount) FILTER (WHERE t.transaction_type = 'withdrawal' AND t.from_account_id = a.account_id) AS withdrawals,
           SUM(t.amount) FILTER (WHERE t.transaction_type = 'transfer'   AND t.to_account_id   = a.account_id) AS transfers_in,
           SUM(t.amount) FILTER (WHERE t.transaction_type = 'transfer'   AND t.from_account_id = a.account_id) AS transfers_out,
           COUNT(*)                                                                                            AS operations
    FROM transactions t
    JOIN accounts a ON a.account_id IN (t.from_account_id, t.to_account_id)
    WHERE t.status = 'completed'
      AND a.currency = 'KZT'
    GROUP BY a.branch_id
),
lend AS (
    SELECT a.branch_id,
           COUNT(*)      FILTER (WHERE l.status IN ('approved', 'closed')) AS loans_issued,
           SUM(l.amount) FILTER (WHERE l.status IN ('approved', 'closed')) AS loans_amount
    FROM loans l
    JOIN accounts a ON a.account_id = l.account_id
    GROUP BY a.branch_id
)
SELECT b.branch_id,
       b.branch_name,
       b.city,
       acc.customers,
       acc.accounts,
       COALESCE(acc.kzt_balance, 0)                                                AS kzt_balance,
       ROUND(100.0 * acc.kzt_balance / SUM(acc.kzt_balance) OVER (), 1)            AS share_of_bank_pct,
       ROUND(acc.kzt_balance / NULLIF(acc.customers, 0), 0)                        AS balance_per_customer,
       COALESCE(flow.operations, 0)                                                AS operations,
       COALESCE(flow.deposits, 0)                                                  AS deposits,
       COALESCE(flow.withdrawals, 0)                                               AS withdrawals,
       COALESCE(flow.transfers_in, 0) - COALESCE(flow.transfers_out, 0)            AS net_transfers,
       COALESCE(lend.loans_issued, 0)                                              AS loans_issued,
       COALESCE(lend.loans_amount, 0)                                              AS loans_amount,
       ROUND(COALESCE(lend.loans_amount, 0) / NULLIF(acc.kzt_balance, 0), 2)       AS loans_to_balance
FROM branches b
LEFT JOIN acc  ON acc.branch_id  = b.branch_id
LEFT JOIN flow ON flow.branch_id = b.branch_id
LEFT JOIN lend ON lend.branch_id = b.branch_id;

-------------------------------------------------------------------------------
-- REPORT 2. Loan portfolio and overdue payments
-- Question: which loan products are in demand and which carry the most risk?
-------------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_loan_portfolio AS
WITH pay AS (
    SELECT l.loan_type_id,
           COUNT(*) FILTER (WHERE p.status = 'paid')            AS paid_payments,
           COUNT(*) FILTER (WHERE p.status = 'late')            AS late_payments,
           SUM(p.amount) FILTER (WHERE p.status IN ('paid', 'late')) AS amount_repaid,
           SUM(p.amount) FILTER (WHERE p.status = 'scheduled')  AS amount_outstanding,
           ROUND(AVG(p.payment_date - p.due_date) FILTER (WHERE p.status = 'late'), 1) AS avg_days_late
    FROM loan_payments p
    JOIN loans l ON l.loan_id = p.loan_id
    GROUP BY l.loan_type_id
)
SELECT lt.loan_type_id,
       lt.type_name                                                        AS product,
       lt.interest_rate                                                    AS base_rate,
       COUNT(l.loan_id)                                                    AS applications,
       COUNT(l.loan_id) FILTER (WHERE l.status = 'approved')               AS active_loans,
       COUNT(l.loan_id) FILTER (WHERE l.status = 'closed')                 AS closed_loans,
       COUNT(l.loan_id) FILTER (WHERE l.status = 'pending')                AS pending,
       COUNT(l.loan_id) FILTER (WHERE l.status = 'rejected')               AS rejected,
       ROUND(100.0 * COUNT(l.loan_id) FILTER (WHERE l.status IN ('approved', 'closed'))
             / NULLIF(COUNT(l.loan_id) FILTER (WHERE l.status <> 'pending'), 0), 0) AS approval_rate_pct,
       COALESCE(SUM(l.amount) FILTER (WHERE l.status IN ('approved', 'closed')), 0) AS amount_issued,
       COALESCE(pay.amount_repaid, 0)                                      AS amount_repaid,
       COALESCE(pay.amount_outstanding, 0)                                 AS amount_outstanding,
       COALESCE(pay.late_payments, 0)                                      AS late_payments,
       ROUND(100.0 * pay.late_payments
             / NULLIF(pay.paid_payments + pay.late_payments, 0), 1)       AS late_rate_pct,
       pay.avg_days_late
FROM loan_types lt
LEFT JOIN loans l ON l.loan_type_id = lt.loan_type_id
LEFT JOIN pay     ON pay.loan_type_id = lt.loan_type_id
GROUP BY lt.loan_type_id, lt.type_name, lt.interest_rate,
         pay.paid_payments, pay.late_payments, pay.amount_repaid,
         pay.amount_outstanding, pay.avg_days_late;

-------------------------------------------------------------------------------
-- REPORT 3. Customer activity and risk segments
-- Question: which customers are active, which have gone quiet,
-- and which need attention because of late payments?
-------------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_customer_activity AS
WITH ops AS (
    SELECT a.customer_id,
           COUNT(*) FILTER (WHERE t.created_at >= CURRENT_DATE - INTERVAL '90 days') AS ops_90d,
           COUNT(*)                                                                  AS ops_total,
           MAX(t.created_at)                                                         AS last_operation
    FROM transactions t
    JOIN accounts a ON a.account_id IN (t.from_account_id, t.to_account_id)
    WHERE t.status = 'completed'
    GROUP BY a.customer_id
),
money AS (
    SELECT customer_id,
           COUNT(*)                                       AS accounts,
           SUM(balance) FILTER (WHERE currency = 'KZT')   AS kzt_balance
    FROM accounts
    GROUP BY customer_id
),
credit AS (
    SELECT l.customer_id,
           COUNT(DISTINCT l.loan_id) FILTER (WHERE l.status = 'approved') AS active_loans,
           COUNT(p.payment_id)      FILTER (WHERE p.status = 'late')      AS late_payments
    FROM loans l
    LEFT JOIN loan_payments p ON p.loan_id = l.loan_id
    GROUP BY l.customer_id
)
SELECT c.customer_id,
       CONCAT(c.first_name, ' ', c.last_name)                       AS full_name,
       b.city,
       COALESCE(money.accounts, 0)                                  AS accounts,
       COALESCE(money.kzt_balance, 0)                               AS kzt_balance,
       COALESCE(ops.ops_90d, 0)                                     AS operations_90d,
       COALESCE(ops.ops_total, 0)                                   AS operations_total,
       ops.last_operation::DATE                                     AS last_operation,
       CURRENT_DATE - ops.last_operation::DATE                      AS days_since_last_op,
       COALESCE(credit.active_loans, 0)                             AS active_loans,
       COALESCE(credit.late_payments, 0)                            AS late_payments,
       CASE
           WHEN ops.last_operation IS NULL
             OR ops.last_operation < CURRENT_DATE - INTERVAL '30 days' THEN 'Inactive'
           WHEN ops.ops_90d >= 6                                       THEN 'Active'
           ELSE 'Occasional'
       END                                                          AS activity_segment,
       CASE
           WHEN COALESCE(credit.late_payments, 0) >= 2 THEN 'High'
           WHEN COALESCE(credit.late_payments, 0) = 1  THEN 'Medium'
           ELSE 'Low'
       END                                                          AS risk_level
FROM customers c
JOIN branches b   ON b.branch_id = c.branch_id
LEFT JOIN ops     ON ops.customer_id    = c.customer_id
LEFT JOIN money   ON money.customer_id  = c.customer_id
LEFT JOIN credit  ON credit.customer_id = c.customer_id;

-------------------------------------------------------------------------------
-- Using the reports
-------------------------------------------------------------------------------
-- Report 1: branches ranked by the money they hold
SELECT branch_name, customers, kzt_balance, share_of_bank_pct, balance_per_customer,
       operations, deposits, withdrawals, loans_issued, loans_amount, loans_to_balance
FROM v_branch_performance
ORDER BY kzt_balance DESC;

-- Report 2: loan products ranked by money issued
SELECT product, base_rate, applications, active_loans, pending, rejected, approval_rate_pct,
       amount_issued, amount_outstanding, late_payments, late_rate_pct, avg_days_late
FROM v_loan_portfolio
ORDER BY amount_issued DESC;

-- Report 3a: customers grouped by activity and risk
SELECT activity_segment, risk_level,
       COUNT(*)                   AS customers,
       ROUND(AVG(kzt_balance), 0) AS avg_balance,
       SUM(late_payments)         AS late_payments
FROM v_customer_activity
GROUP BY activity_segment, risk_level
ORDER BY activity_segment, risk_level;

-- Report 3b: customers who need a call from the bank
SELECT full_name, city, kzt_balance, operations_90d, days_since_last_op,
       active_loans, late_payments, activity_segment, risk_level
FROM v_customer_activity
WHERE risk_level <> 'Low' OR activity_segment = 'Inactive'
ORDER BY late_payments DESC, days_since_last_op DESC;
