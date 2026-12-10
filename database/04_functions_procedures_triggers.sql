-- Bank Management System: functions, procedures, triggers
-- Run after 01_schema.sql and 02_data.sql.
-- The test data already contains balances that match its transactions,
-- so these triggers are created after the data load and act only on new rows.

-------------------------------------------------------------------------------
-- FUNCTION 1: total balance of a customer across all active KZT accounts
-------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION get_customer_total_balance(p_customer_id INT)
RETURNS NUMERIC
LANGUAGE plpgsql
AS $$
DECLARE
    v_total NUMERIC;
BEGIN
    SELECT COALESCE(SUM(balance), 0)
    INTO v_total
    FROM accounts
    WHERE customer_id = p_customer_id
      AND currency = 'KZT'
      AND status = 'active';
    RETURN v_total;
END;
$$;

-------------------------------------------------------------------------------
-- FUNCTION 2: monthly annuity payment for a loan
--   payment = amount * r / (1 - (1 + r)^(-months)),  r = annual_rate / 12 / 100
-------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION calc_monthly_payment(p_amount NUMERIC, p_annual_rate NUMERIC, p_months INT)
RETURNS NUMERIC
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    r NUMERIC := p_annual_rate / 12 / 100;
BEGIN
    IF p_amount <= 0 OR p_months <= 0 THEN
        RAISE EXCEPTION 'Amount and term must be positive';
    END IF;
    IF r = 0 THEN
        RETURN ROUND(p_amount / p_months, 2);
    END IF;
    RETURN ROUND(p_amount * r / (1 - POWER(1 + r, -p_months)), 2);
END;
$$;

-------------------------------------------------------------------------------
-- TRIGGER 1: every new completed transaction changes account balances.
-- Rules:
--   * the source account must be active and have enough money;
--   * the target account must be active;
--   * if a rule fails, the whole INSERT is cancelled.
-------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION trg_apply_transaction()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_balance NUMERIC;
    v_status  VARCHAR;
BEGIN
    IF NEW.status <> 'completed' THEN
        RETURN NEW;                       -- pending and failed rows do not move money
    END IF;

    IF NEW.from_account_id IS NOT NULL THEN
        SELECT balance, status INTO v_balance, v_status
        FROM accounts WHERE account_id = NEW.from_account_id
        FOR UPDATE;                       -- lock the row so two transfers cannot overspend
        IF v_status <> 'active' THEN
            RAISE EXCEPTION 'Account % is %', NEW.from_account_id, v_status;
        END IF;
        IF v_balance < NEW.amount THEN
            RAISE EXCEPTION 'Insufficient funds on account %: balance %, requested %',
                NEW.from_account_id, v_balance, NEW.amount;
        END IF;
        UPDATE accounts SET balance = balance - NEW.amount
        WHERE account_id = NEW.from_account_id;
    END IF;

    IF NEW.to_account_id IS NOT NULL THEN
        SELECT status INTO v_status FROM accounts WHERE account_id = NEW.to_account_id;
        IF v_status <> 'active' THEN
            RAISE EXCEPTION 'Account % is %', NEW.to_account_id, v_status;
        END IF;
        UPDATE accounts SET balance = balance + NEW.amount
        WHERE account_id = NEW.to_account_id;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER apply_transaction
BEFORE INSERT ON transactions
FOR EACH ROW
EXECUTE FUNCTION trg_apply_transaction();

-------------------------------------------------------------------------------
-- TRIGGER 2: a loan cannot be larger or longer than its product allows,
-- and an approved loan must have an approving employee and a start date.
-------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION trg_check_loan()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_max_amount NUMERIC;
    v_max_term   INT;
BEGIN
    SELECT max_amount, max_term_months INTO v_max_amount, v_max_term
    FROM loan_types WHERE loan_type_id = NEW.loan_type_id;

    IF NEW.amount > v_max_amount THEN
        RAISE EXCEPTION 'Loan amount % is above the product limit %', NEW.amount, v_max_amount;
    END IF;
    IF NEW.term_months > v_max_term THEN
        RAISE EXCEPTION 'Loan term % months is above the product limit % months', NEW.term_months, v_max_term;
    END IF;

    IF NEW.status = 'approved' THEN
        IF NEW.approved_by IS NULL THEN
            RAISE EXCEPTION 'An approved loan needs approved_by';
        END IF;
        NEW.start_date := COALESCE(NEW.start_date, CURRENT_DATE);
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER check_loan
BEFORE INSERT OR UPDATE ON loans
FOR EACH ROW
EXECUTE FUNCTION trg_check_loan();

-------------------------------------------------------------------------------
-- PROCEDURE 1: transfer money between two accounts.
-- The balance change itself is done by TRIGGER 1.
-------------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE transfer_money(
    p_from_account INT,
    p_to_account   INT,
    p_amount       NUMERIC,
    p_description  VARCHAR DEFAULT 'Transfer'
)
LANGUAGE plpgsql
SECURITY DEFINER   -- runs with the owner's rights, so clients can transfer
                   -- without having INSERT on transactions themselves
SET search_path = public
AS $$
BEGIN
    IF p_from_account = p_to_account THEN
        RAISE EXCEPTION 'Cannot transfer to the same account';
    END IF;
    IF p_amount <= 0 THEN
        RAISE EXCEPTION 'Amount must be positive';
    END IF;
    IF (SELECT currency FROM accounts WHERE account_id = p_from_account)
       <> (SELECT currency FROM accounts WHERE account_id = p_to_account) THEN
        RAISE EXCEPTION 'Accounts have different currencies';
    END IF;

    INSERT INTO transactions (from_account_id, to_account_id, transaction_type, amount, status, description)
    VALUES (p_from_account, p_to_account, 'transfer', p_amount, 'completed', p_description);

    RAISE NOTICE 'Transferred % from account % to account %', p_amount, p_from_account, p_to_account;
END;
$$;

-------------------------------------------------------------------------------
-- PROCEDURE 2: approve a pending loan.
-- Sets the status, pays the money into the customer's account
-- and builds the monthly payment schedule.
-------------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE approve_loan(p_loan_id INT, p_employee_id INT)
LANGUAGE plpgsql
AS $$
DECLARE
    v_loan    loans%ROWTYPE;
    v_payment NUMERIC;
    i         INT;
BEGIN
    SELECT * INTO v_loan FROM loans WHERE loan_id = p_loan_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Loan % not found', p_loan_id;
    END IF;
    IF v_loan.status <> 'pending' THEN
        RAISE EXCEPTION 'Loan % is already %', p_loan_id, v_loan.status;
    END IF;

    UPDATE loans
    SET status = 'approved', approved_by = p_employee_id, start_date = CURRENT_DATE
    WHERE loan_id = p_loan_id;

    INSERT INTO transactions (to_account_id, employee_id, transaction_type, amount, status, description)
    VALUES (v_loan.account_id, p_employee_id, 'deposit', v_loan.amount, 'completed',
            'Loan #' || p_loan_id || ' disbursement');

    v_payment := calc_monthly_payment(v_loan.amount, v_loan.interest_rate, v_loan.term_months);
    FOR i IN 1..v_loan.term_months LOOP
        INSERT INTO loan_payments (loan_id, due_date, amount, status)
        VALUES (p_loan_id, (CURRENT_DATE + make_interval(months => i))::DATE, v_payment, 'scheduled');
    END LOOP;

    RAISE NOTICE 'Loan % approved: % months x %', p_loan_id, v_loan.term_months, v_payment;
END;
$$;

-------------------------------------------------------------------------------
-- DEMO: calling the functions and procedures
-------------------------------------------------------------------------------
-- Total balance of customer 1
SELECT customer_id, first_name, last_name, get_customer_total_balance(customer_id) AS total_balance
FROM customers
ORDER BY total_balance DESC
LIMIT 5;

-- Monthly payment for 2 000 000 KZT at 19% for 24 months
SELECT calc_monthly_payment(2000000, 19, 24) AS monthly_payment;
