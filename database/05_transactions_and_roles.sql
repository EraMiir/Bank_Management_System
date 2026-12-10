-- Bank Management System: transactions (BEGIN / COMMIT / ROLLBACK / SAVEPOINT)
-- and access control (roles, GRANT, REVOKE).
-- Run after 04_functions_procedures_triggers.sql.

-------------------------------------------------------------------------------
-- 1. Successful transaction: BEGIN ... COMMIT
--    Transfer 50 000 KZT from account 24 to account 36.
-------------------------------------------------------------------------------
SELECT account_id, balance FROM accounts WHERE account_id IN (24, 36);

BEGIN;
    CALL transfer_money(24, 36, 50000, 'Rent for December');
COMMIT;

SELECT account_id, balance FROM accounts WHERE account_id IN (24, 36);
-- Account 24 has 50 000 less, account 36 has 50 000 more.

-------------------------------------------------------------------------------
-- 2. Manual ROLLBACK: the operator changes their mind
-------------------------------------------------------------------------------
BEGIN;
    CALL transfer_money(24, 36, 100000, 'Wrong amount');
    SELECT account_id, balance FROM accounts WHERE account_id IN (24, 36);  -- changed inside the transaction
ROLLBACK;

SELECT account_id, balance FROM accounts WHERE account_id IN (24, 36);   -- back to the values after step 1

-------------------------------------------------------------------------------
-- 3. Automatic rollback: not enough money.
--    The trigger raises an error, so nothing is saved: no balance change
--    and no row in transactions.
-------------------------------------------------------------------------------
BEGIN;
    CALL transfer_money(24, 36, 99999999, 'Too much');   -- ERROR: Insufficient funds
COMMIT;                                                   -- PostgreSQL turns this COMMIT into ROLLBACK

SELECT account_id, balance FROM accounts WHERE account_id IN (24, 36);

-------------------------------------------------------------------------------
-- 4. SAVEPOINT: keep the first transfer, cancel only the second one
-------------------------------------------------------------------------------
BEGIN;
    CALL transfer_money(24, 36, 10000, 'Utilities');
    SAVEPOINT after_first_transfer;

    CALL transfer_money(24, 36, 20000, 'Duplicate payment');
    ROLLBACK TO SAVEPOINT after_first_transfer;            -- undo only the duplicate
COMMIT;

SELECT transaction_id, from_account_id, to_account_id, amount, description, created_at
FROM transactions
WHERE from_account_id = 24
ORDER BY transaction_id DESC
LIMIT 3;
-- 'Utilities' is saved, 'Duplicate payment' is not.

-------------------------------------------------------------------------------
-- 5. Trigger protects a frozen account
-------------------------------------------------------------------------------
BEGIN;
    CALL transfer_money(3, 36, 1000, 'From frozen account');   -- ERROR: Account 3 is frozen
ROLLBACK;

-------------------------------------------------------------------------------
-- 6. Loan approval in one transaction (procedure 2 + both triggers)
-------------------------------------------------------------------------------
BEGIN;
    CALL approve_loan(11, 2);    -- loan 11 is pending, employee 2 approves it
COMMIT;

SELECT loan_id, status, approved_by, start_date FROM loans WHERE loan_id = 11;
SELECT COUNT(*) AS payments, MIN(due_date), MAX(due_date), MAX(amount) AS monthly_payment
FROM loan_payments WHERE loan_id = 11;

-------------------------------------------------------------------------------
-- 7. Roles and access rights
--    bank_admin  - bank staff: full access to all tables
--    bank_client - customer: can read reference data and their own data,
--                  can make transfers only through the procedure
-------------------------------------------------------------------------------
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'bank_admin') THEN
        CREATE ROLE bank_admin LOGIN PASSWORD 'admin_demo_2026';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'bank_client') THEN
        CREATE ROLE bank_client LOGIN PASSWORD 'client_demo_2026';
    END IF;
END;
$$;

-- Both roles need to see the schema itself
GRANT USAGE ON SCHEMA public TO bank_admin, bank_client;

-- Admin: everything
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO bank_admin;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO bank_admin;

-- Client: read-only access to the data a customer sees
GRANT SELECT ON branches, account_types, loan_types, accounts, cards, transactions, loans, loan_payments
    TO bank_client;
GRANT EXECUTE ON FUNCTION get_customer_total_balance(INT), calc_monthly_payment(NUMERIC, NUMERIC, INT)
    TO bank_client;
GRANT EXECUTE ON PROCEDURE transfer_money(INT, INT, NUMERIC, VARCHAR) TO bank_client;

-- Taking rights away: a client must never see staff data or change balances directly
REVOKE ALL ON employees, users FROM bank_client;
REVOKE INSERT, UPDATE, DELETE ON accounts, transactions FROM bank_client;
REVOKE EXECUTE ON PROCEDURE approve_loan(INT, INT) FROM PUBLIC;
GRANT  EXECUTE ON PROCEDURE approve_loan(INT, INT) TO bank_admin;

-- Check what each role may do
SELECT grantee, table_name, string_agg(privilege_type, ', ' ORDER BY privilege_type) AS privileges
FROM information_schema.role_table_grants
WHERE grantee IN ('bank_admin', 'bank_client')
GROUP BY grantee, table_name
ORDER BY grantee, table_name;

-- Try it as a client
SET ROLE bank_client;
CALL transfer_money(24, 36, 1000, 'Client transfer');   -- works: goes through the procedure
SELECT * FROM employees LIMIT 1;                          -- ERROR: permission denied
UPDATE accounts SET balance = 0 WHERE account_id = 24;    -- ERROR: permission denied
CALL approve_loan(12, 2);                                 -- ERROR: permission denied
RESET ROLE;
