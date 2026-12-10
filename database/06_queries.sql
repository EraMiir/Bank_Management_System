-- Bank Management System: 30 SQL queries
-- Run after files 01-05. Each query has its task as a comment.

-- ===========================================================================
-- BASIC QUERIES
-- ===========================================================================

-- B1. Customers without an email
-- Task: The bank wants to send e-statements. Find customers who have no email on file so staff can call them.
SELECT customer_id,
       CONCAT(first_name, ' ', last_name) AS full_name,
       phone
FROM customers
WHERE email IS NULL
ORDER BY last_name;

-- B2. Mid-range active accounts
-- Task: Show active KZT accounts with a balance between 100 000 and 500 000, largest first.
SELECT account_number, balance, status
FROM accounts
WHERE currency = 'KZT'
  AND status = 'active'
  AND balance BETWEEN 100000 AND 500000
ORDER BY balance DESC
LIMIT 10;

-- B3. Search customers by name
-- Task: An operator types part of a name. Find customers whose last name starts with 'sadyk' or whose first name contains 'ar', ignoring letter case.
SELECT customer_id, first_name, last_name, phone
FROM customers
WHERE last_name ILIKE 'sadyk%'
   OR first_name ILIKE '%ar%'
ORDER BY last_name, first_name;

-- B4. Failed and pending money movements
-- Task: Find withdrawals and transfers that did not complete, to check them with customers.
SELECT transaction_id, transaction_type, amount, status, description,
       TO_CHAR(created_at, 'DD.MM.YYYY HH24:MI') AS created
FROM transactions
WHERE transaction_type IN ('withdrawal', 'transfer')
  AND status IN ('failed', 'pending')
ORDER BY created_at DESC;

-- B5. Account balance category
-- Task: Label every active KZT account as VIP, Standard or Basic by its balance.
SELECT account_number,
       balance,
       CASE
           WHEN balance >= 1000000 THEN 'VIP'
           WHEN balance >= 200000  THEN 'Standard'
           ELSE 'Basic'
       END AS category
FROM accounts
WHERE currency = 'KZT' AND status = 'active'
ORDER BY balance DESC
LIMIT 10;

-- B6. Older customers of the Almaty branches
-- Task: List customers older than 40 who are served by the two Almaty branches (branch_id 1 and 2).
SELECT CONCAT(first_name, ' ', last_name) AS full_name,
       birth_date,
       EXTRACT(YEAR FROM AGE(CURRENT_DATE, birth_date)) AS age
FROM customers
WHERE branch_id IN (1, 2)
  AND AGE(CURRENT_DATE, birth_date) > INTERVAL '40 years'
ORDER BY birth_date;

-- B7. Masked card numbers
-- Task: Show active cards expiring in 2027 with the number masked, the way it appears in the mobile app.
SELECT card_id,
       REGEXP_REPLACE(card_number, '^(\d{4})\d{8}(\d{4})$', '\1 **** **** \2') AS masked_number,
       UPPER(card_type) AS card_type,
       expiry_date
FROM cards
WHERE status = 'active'
  AND EXTRACT(YEAR FROM expiry_date) = 2027
ORDER BY expiry_date;

-- B8. Second page of the transaction history
-- Task: The app shows the transaction history 10 rows per page. Get page 2 (rows 11 to 20), newest first.
SELECT transaction_id, transaction_type, amount,
       TO_CHAR(created_at, 'DD Mon YYYY') AS date
FROM transactions
WHERE status = 'completed'
ORDER BY created_at DESC
LIMIT 10 OFFSET 10;

-- B9. Large or auto loans with yearly interest
-- Task: For approved loans that are over 1 000 000 KZT or are auto loans (loan_type_id = 3), show the term in years and the approximate interest for one year.
SELECT loan_id, amount, interest_rate, term_months,
       ROUND(term_months / 12.0, 1)              AS term_years,
       ROUND(amount * interest_rate / 100, 0)    AS yearly_interest
FROM loans
WHERE status = 'approved'
  AND (amount > 1000000 OR loan_type_id = 3)
ORDER BY yearly_interest DESC;

-- B10. Customers with an address, registered in 2024
-- Task: Find customers who registered in 2024 and have an address, with the length of their name for a card printing check.
SELECT INITCAP(LOWER(first_name || ' ' || last_name)) AS full_name,
       LENGTH(first_name || ' ' || last_name)       AS name_length,
       address,
       DATE_TRUNC('month', registered_at)::DATE      AS registration_month
FROM customers
WHERE address IS NOT NULL
  AND EXTRACT(YEAR FROM registered_at) = 2024
ORDER BY registered_at
LIMIT 10;

-- ===========================================================================
-- JOIN QUERIES
-- ===========================================================================

-- J1. Customers with two or more accounts
-- Task: Which customers hold at least two accounts, and how much KZT do they keep in total?
SELECT c.customer_id,
       CONCAT(c.first_name, ' ', c.last_name)                  AS full_name,
       COUNT(a.account_id)                                     AS accounts,
       SUM(CASE WHEN a.currency = 'KZT' THEN a.balance ELSE 0 END) AS total_kzt
FROM customers c
INNER JOIN accounts a ON a.customer_id = c.customer_id
GROUP BY c.customer_id, c.first_name, c.last_name
HAVING COUNT(a.account_id) >= 2
ORDER BY total_kzt DESC
LIMIT 10;

-- J2. Customers without any loan
-- Task: Find customers who have never applied for a loan. They are a target group for a loan offer.
SELECT c.customer_id,
       CONCAT(c.first_name, ' ', c.last_name) AS full_name,
       b.city
FROM customers c
JOIN branches b    ON b.branch_id = c.branch_id
LEFT JOIN loans l  ON l.customer_id = c.customer_id
WHERE l.loan_id IS NULL
ORDER BY b.city, full_name;

-- J3. Demand for every loan product
-- Task: How many applications and how much money does each loan product have, including products nobody has taken?
SELECT lt.type_name,
       COUNT(l.loan_id)              AS applications,
       COALESCE(SUM(l.amount), 0)    AS total_amount,
       ROUND(AVG(l.amount), 0)       AS avg_amount
FROM loans l
RIGHT JOIN loan_types lt ON lt.loan_type_id = l.loan_type_id
GROUP BY lt.type_name
ORDER BY applications DESC;

-- J4. Customers and staff per branch
-- Task: Compare the number of customers and employees in each branch to see the workload per employee.
SELECT COALESCE(c.branch_id, e.branch_id)                  AS branch_id,
       COALESCE(c.customers, 0)                            AS customers,
       COALESCE(e.employees, 0)                            AS employees,
       ROUND(COALESCE(c.customers, 0)::NUMERIC / NULLIF(e.employees, 0), 1) AS customers_per_employee
FROM (SELECT branch_id, COUNT(*) AS customers FROM customers GROUP BY branch_id) c
FULL OUTER JOIN
     (SELECT branch_id, COUNT(*) AS employees FROM employees GROUP BY branch_id) e
     ON c.branch_id = e.branch_id
ORDER BY branch_id;

-- J5. Branch x account type matrix
-- Task: Show every combination of branch and account type with the number of accounts, including combinations with zero accounts.
SELECT b.branch_name,
       t.type_name,
       COUNT(a.account_id) AS accounts
FROM branches b
CROSS JOIN account_types t
LEFT JOIN accounts a
       ON a.branch_id = b.branch_id
      AND a.account_type_id = t.account_type_id
GROUP BY b.branch_name, t.type_name
ORDER BY b.branch_name, t.type_name
LIMIT 15;

-- J6. Branch money flow in 2026
-- Task: For each branch, show deposits, withdrawals and the number of different active customers in 2026. Keep branches with more than 50 operations.
SELECT b.branch_name,
       COUNT(*)                                                          AS operations,
       COUNT(DISTINCT a.customer_id)                                     AS active_customers,
       SUM(CASE WHEN t.transaction_type = 'deposit'    THEN t.amount ELSE 0 END) AS deposits,
       SUM(CASE WHEN t.transaction_type = 'withdrawal' THEN t.amount ELSE 0 END) AS withdrawals
FROM transactions t
JOIN accounts a ON a.account_id = COALESCE(t.to_account_id, t.from_account_id)
JOIN branches b ON b.branch_id = a.branch_id
WHERE t.status = 'completed'
  AND t.created_at >= '2026-01-01'
GROUP BY b.branch_name
HAVING COUNT(*) > 50
ORDER BY deposits DESC;

-- J7. Loan decisions by employee
-- Task: How many loan applications did each employee decide, and what share did they approve?
SELECT CONCAT(e.first_name, ' ', e.last_name)                              AS employee,
       e.position,
       COUNT(l.loan_id)                                                    AS decisions,
       SUM(CASE WHEN l.status IN ('approved', 'closed') THEN 1 ELSE 0 END) AS approved,
       ROUND(100.0 * SUM(CASE WHEN l.status IN ('approved', 'closed') THEN 1 ELSE 0 END)
             / COUNT(l.loan_id), 0)                                         AS approval_rate_pct
FROM employees e
JOIN loans l ON l.approved_by = e.employee_id
GROUP BY e.employee_id, e.first_name, e.last_name, e.position
HAVING COUNT(l.loan_id) >= 1
ORDER BY decisions DESC;

-- J8. Borrowers who also hold a credit card
-- Task: Find customers who have a loan and also have a credit card. They carry two kinds of debt, so the risk team checks them first.
SELECT c.customer_id, CONCAT(c.first_name, ' ', c.last_name) AS full_name
FROM customers c
WHERE c.customer_id IN (
    SELECT customer_id FROM loans WHERE status IN ('approved', 'pending')
    INTERSECT
    SELECT a.customer_id
    FROM cards k JOIN accounts a ON a.account_id = k.account_id
    WHERE k.card_type = 'credit'
)
ORDER BY c.customer_id;

-- ===========================================================================
-- ANALYTICAL QUERIES
-- ===========================================================================

-- A1. Customers above the average balance
-- Task: Which customers keep more money than the average customer?
WITH customer_totals AS (
    SELECT customer_id, SUM(balance) AS total_balance
    FROM accounts
    WHERE currency = 'KZT'
    GROUP BY customer_id
)
SELECT ct.customer_id,
       CONCAT(c.first_name, ' ', c.last_name)                          AS full_name,
       ct.total_balance,
       ROUND((SELECT AVG(total_balance) FROM customer_totals), 0)     AS bank_average,
       ROUND(ct.total_balance - (SELECT AVG(total_balance) FROM customer_totals), 0) AS above_average_by
FROM customer_totals ct
JOIN customers c ON c.customer_id = ct.customer_id
WHERE ct.total_balance > (SELECT AVG(total_balance) FROM customer_totals)
ORDER BY ct.total_balance DESC
LIMIT 10;

-- A2. Customers with late loan payments
-- Task: Find customers who paid at least one loan instalment late, how many times, and the worst delay in days.
WITH late AS (
    SELECT l.customer_id,
           p.payment_date - p.due_date AS days_late
    FROM loan_payments p
    JOIN loans l ON l.loan_id = p.loan_id
    WHERE p.status = 'late'
)
SELECT c.customer_id,
       CONCAT(c.first_name, ' ', c.last_name) AS full_name,
       c.phone,
       COUNT(*)        AS late_payments,
       MAX(days_late)  AS max_days_late
FROM late
JOIN customers c ON c.customer_id = late.customer_id
GROUP BY c.customer_id, c.first_name, c.last_name, c.phone
ORDER BY late_payments DESC, max_days_late DESC;

-- A3. Repeated transfers between the same accounts
-- Task: Find pairs of accounts with two or more transfers of 20 000 KZT or more between them. Repeated transfers can mean a regular payment, or something the bank should check.
SELECT from_account_id,
       to_account_id,
       COUNT(*)      AS transfers,
       SUM(amount)   AS total_amount,
       MIN(created_at)::DATE AS first_transfer,
       MAX(created_at)::DATE AS last_transfer
FROM transactions
WHERE transaction_type = 'transfer'
  AND status = 'completed'
  AND amount >= 20000
GROUP BY from_account_id, to_account_id
HAVING COUNT(*) >= 2
ORDER BY transfers DESC, total_amount DESC;

-- A4. Months that differ from the usual
-- Task: Compare the completed transaction volume of each month in 2026 with the monthly average and flag months that are more than 20% above or below it.
WITH monthly AS (
    SELECT DATE_TRUNC('month', created_at)::DATE AS month,
           SUM(amount) AS volume
    FROM transactions
    WHERE status = 'completed'
      AND created_at >= '2026-01-01'
    GROUP BY 1
),
stats AS (
    SELECT AVG(volume) AS avg_volume FROM monthly
)
SELECT TO_CHAR(m.month, 'YYYY-MM')                           AS month,
       m.volume,
       ROUND(s.avg_volume, 0)                                AS avg_volume,
       ROUND(100 * (m.volume - s.avg_volume) / s.avg_volume, 1) AS deviation_pct,
       CASE
           WHEN m.volume > s.avg_volume * 1.2 THEN 'above normal'
           WHEN m.volume < s.avg_volume * 0.8 THEN 'below normal'
           ELSE 'normal'
       END AS flag
FROM monthly m CROSS JOIN stats s
ORDER BY m.month;

-- A5. Money in and money out per account
-- Task: For each account, compare all money received with all money sent and check that the balance equals the difference.
WITH flows AS (
    SELECT to_account_id AS account_id, amount AS money_in, 0 AS money_out
    FROM transactions
    WHERE status = 'completed' AND to_account_id IS NOT NULL
    UNION ALL
    SELECT from_account_id, 0, amount
    FROM transactions
    WHERE status = 'completed' AND from_account_id IS NOT NULL
)
SELECT a.account_number,
       SUM(f.money_in)                     AS total_in,
       SUM(f.money_out)                    AS total_out,
       SUM(f.money_in) - SUM(f.money_out)  AS net_flow,
       a.balance,
       a.balance = SUM(f.money_in) - SUM(f.money_out) AS balance_matches
FROM flows f
JOIN accounts a ON a.account_id = f.account_id
GROUP BY a.account_id, a.account_number, a.balance
ORDER BY total_out DESC
LIMIT 10;

-- ===========================================================================
-- ADVANCED GROUPING
-- ===========================================================================

-- G1. Balances by city and account type (ROLLUP)
-- Task: Show the KZT balance for each city and account type, a subtotal for each city and a grand total.
SELECT CASE WHEN GROUPING(b.city) = 1 THEN 'ALL CITIES' ELSE b.city END            AS city,
       CASE WHEN GROUPING(t.type_name) = 1 THEN 'City total' ELSE t.type_name END AS account_type,
       COUNT(*)       AS accounts,
       SUM(a.balance) AS total_balance
FROM accounts a
JOIN branches b      ON b.branch_id = a.branch_id
JOIN account_types t ON t.account_type_id = a.account_type_id
WHERE a.currency = 'KZT'
GROUP BY ROLLUP (b.city, t.type_name)
ORDER BY GROUPING(b.city), b.city, GROUPING(t.type_name), t.type_name;

-- G2. Monthly volume by operation type (ROLLUP)
-- Task: Show completed transaction volume for each month of 2026 by operation type, with a monthly total and a yearly total.
SELECT CASE WHEN GROUPING(DATE_TRUNC('month', created_at)) = 1 THEN 'Year 2026'
            ELSE TO_CHAR(DATE_TRUNC('month', created_at), 'YYYY-MM') END  AS month,
       CASE WHEN GROUPING(transaction_type) = 1 THEN 'Month total'
            ELSE transaction_type END                                     AS operation,
       COUNT(*)    AS operations,
       SUM(amount) AS volume
FROM transactions
WHERE status = 'completed'
  AND created_at >= '2026-01-01'
GROUP BY ROLLUP (DATE_TRUNC('month', created_at), transaction_type)
ORDER BY GROUPING(DATE_TRUNC('month', created_at)), DATE_TRUNC('month', created_at),
         GROUPING(transaction_type), transaction_type;

-- G3. Loan portfolio by product and status (CUBE)
-- Task: Show the number and amount of loans for every product and status, totals per product, totals per status and the grand total.
SELECT CASE WHEN GROUPING(lt.type_name) = 1 THEN 'ALL PRODUCTS' ELSE lt.type_name END AS product,
       CASE WHEN GROUPING(l.status) = 1 THEN 'ALL STATUSES' ELSE l.status END        AS status,
       COUNT(*)      AS loans,
       SUM(l.amount) AS total_amount
FROM loans l
JOIN loan_types lt ON lt.loan_type_id = l.loan_type_id
GROUP BY CUBE (lt.type_name, l.status)
ORDER BY GROUPING(lt.type_name), lt.type_name, GROUPING(l.status), l.status;

-- G4. Balances by branch and by account type (GROUPING SETS)
-- Task: In one result, show the total KZT balance per branch, per account type, and overall, without the detailed branch x type rows.
SELECT CASE WHEN GROUPING(b.branch_name) = 1 THEN '-' ELSE b.branch_name END AS branch,
       CASE WHEN GROUPING(t.type_name) = 1 THEN '-' ELSE t.type_name END     AS account_type,
       CASE
           WHEN GROUPING(b.branch_name) = 0 THEN 'by branch'
           WHEN GROUPING(t.type_name) = 0 THEN 'by type'
           ELSE 'grand total'
       END AS level,
       SUM(a.balance) AS total_balance
FROM accounts a
JOIN branches b      ON b.branch_id = a.branch_id
JOIN account_types t ON t.account_type_id = a.account_type_id
WHERE a.currency = 'KZT'
GROUP BY GROUPING SETS ((b.branch_name), (t.type_name), ())
ORDER BY level, total_balance DESC;

-- G5. Transactions by quarter and month (ROLLUP on dates)
-- Task: Show the number and volume of completed operations in 2026 by quarter and month, with quarter subtotals and the year total.
SELECT CASE WHEN GROUPING(EXTRACT(QUARTER FROM created_at)) = 1 THEN 'Year'
            ELSE 'Q' || EXTRACT(QUARTER FROM created_at) END            AS quarter,
       CASE WHEN GROUPING(EXTRACT(MONTH FROM created_at)) = 1 THEN 'Total'
            ELSE TO_CHAR(MAKE_DATE(2026, EXTRACT(MONTH FROM created_at)::INT, 1), 'Mon') END AS month,
       COUNT(*)    AS operations,
       SUM(amount) AS volume
FROM transactions
WHERE status = 'completed'
  AND EXTRACT(YEAR FROM created_at) = 2026
GROUP BY ROLLUP (EXTRACT(QUARTER FROM created_at), EXTRACT(MONTH FROM created_at))
ORDER BY GROUPING(EXTRACT(QUARTER FROM created_at)), EXTRACT(QUARTER FROM created_at),
         GROUPING(EXTRACT(MONTH FROM created_at)), EXTRACT(MONTH FROM created_at);

-- G6. Cards by type and status (CUBE)
-- Task: Count cards by type (debit / credit) and status (active / blocked) with every subtotal.
SELECT COALESCE(card_type, 'ALL TYPES')   AS card_type,
       COALESCE(status, 'ALL STATUSES')   AS status,
       COUNT(*)                           AS cards
FROM cards
GROUP BY CUBE (card_type, status)
ORDER BY GROUPING(card_type), card_type, GROUPING(status), status;

-- G7. Loan payments by product and payment status (GROUPING SETS)
-- Task: Show paid, late and scheduled instalment amounts by loan product and status, plus a total per status and a grand total.
SELECT CASE WHEN GROUPING(lt.type_name) = 1 THEN 'ALL PRODUCTS' ELSE lt.type_name END AS product,
       CASE WHEN GROUPING(p.status) = 1 THEN 'ALL' ELSE p.status END              AS payment_status,
       COUNT(*)       AS payments,
       SUM(p.amount)  AS amount
FROM loan_payments p
JOIN loans l       ON l.loan_id = p.loan_id
JOIN loan_types lt ON lt.loan_type_id = l.loan_type_id
GROUP BY GROUPING SETS ((lt.type_name, p.status), (p.status), ())
ORDER BY GROUPING(lt.type_name), lt.type_name, GROUPING(p.status), p.status;
