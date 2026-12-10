-- Bank Management System: ALTER TABLE, UPDATE, DELETE examples
-- Run after 01_schema.sql and 02_data.sql.

-- ALTER TABLE 1: add a column for the customer's risk level
ALTER TABLE customers
    ADD COLUMN risk_level VARCHAR(10) NOT NULL DEFAULT 'low'
    CHECK (risk_level IN ('low', 'medium', 'high'));

-- ALTER TABLE 2: add a column to mark transfers between currencies
ALTER TABLE transactions ADD COLUMN is_foreign BOOLEAN NOT NULL DEFAULT FALSE;

-- ALTER TABLE 3: rename a column and give it back its old name
ALTER TABLE branches RENAME COLUMN phone TO contact_phone;
ALTER TABLE branches RENAME COLUMN contact_phone TO phone;

-- UPDATE 1: customers with a late loan payment get a higher risk level
UPDATE customers
SET risk_level = 'high'
WHERE customer_id IN (
    SELECT l.customer_id
    FROM loans l
    JOIN loan_payments p ON p.loan_id = l.loan_id
    WHERE p.status = 'late'
);

-- UPDATE 2: the bank raises the base rate of consumer loans by 0.5
UPDATE loan_types
SET interest_rate = interest_rate + 0.5
WHERE type_name = 'Consumer';

-- UPDATE 3: block every expired card that is still marked active
UPDATE cards
SET status = 'expired'
WHERE expiry_date < CURRENT_DATE AND status = 'active';

-- DELETE 1: remove expired cards (no other table references cards)
DELETE FROM cards
WHERE status = 'expired';

-- DELETE 2: remove failed transactions older than 6 months
DELETE FROM transactions
WHERE status = 'failed'
  AND created_at < CURRENT_DATE - INTERVAL '6 months';

-- Check the result
SELECT risk_level, COUNT(*) FROM customers GROUP BY risk_level;
SELECT status, COUNT(*) FROM cards GROUP BY status;
