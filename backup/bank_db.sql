--
-- PostgreSQL database dump
--

\restrict kGXMGdrBs738Gy58xg7DimYJcSyuDhfberc4bQVjtjPUWvfz74GyaTDlBTljOfT

-- Dumped from database version 16.15 (Ubuntu 16.15-0ubuntu0.24.04.1)
-- Dumped by pg_dump version 16.15 (Ubuntu 16.15-0ubuntu0.24.04.1)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: approve_loan(integer, integer); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.approve_loan(IN p_loan_id integer, IN p_employee_id integer)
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


--
-- Name: calc_monthly_payment(numeric, numeric, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.calc_monthly_payment(p_amount numeric, p_annual_rate numeric, p_months integer) RETURNS numeric
    LANGUAGE plpgsql IMMUTABLE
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


--
-- Name: get_customer_total_balance(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_customer_total_balance(p_customer_id integer) RETURNS numeric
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


--
-- Name: transfer_money(integer, integer, numeric, character varying); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.transfer_money(IN p_from_account integer, IN p_to_account integer, IN p_amount numeric, IN p_description character varying DEFAULT 'Transfer'::character varying)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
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


--
-- Name: trg_apply_transaction(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.trg_apply_transaction() RETURNS trigger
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


--
-- Name: trg_check_loan(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.trg_check_loan() RETURNS trigger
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


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: account_types; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.account_types (
    account_type_id integer NOT NULL,
    type_name character varying(50) NOT NULL,
    interest_rate numeric(5,2) DEFAULT 0 NOT NULL,
    min_balance numeric(14,2) DEFAULT 0 NOT NULL,
    CONSTRAINT account_types_interest_rate_check CHECK ((interest_rate >= (0)::numeric)),
    CONSTRAINT account_types_min_balance_check CHECK ((min_balance >= (0)::numeric))
);


--
-- Name: account_types_account_type_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.account_types_account_type_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: account_types_account_type_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.account_types_account_type_id_seq OWNED BY public.account_types.account_type_id;


--
-- Name: accounts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.accounts (
    account_id integer NOT NULL,
    account_number character varying(20) NOT NULL,
    customer_id integer NOT NULL,
    account_type_id integer NOT NULL,
    branch_id integer NOT NULL,
    balance numeric(14,2) DEFAULT 0 NOT NULL,
    currency character(3) DEFAULT 'KZT'::bpchar NOT NULL,
    status character varying(10) DEFAULT 'active'::character varying NOT NULL,
    opened_at timestamp without time zone DEFAULT now() NOT NULL,
    closed_at timestamp without time zone,
    CONSTRAINT accounts_balance_check CHECK ((balance >= (0)::numeric)),
    CONSTRAINT accounts_status_check CHECK (((status)::text = ANY ((ARRAY['active'::character varying, 'frozen'::character varying, 'closed'::character varying])::text[])))
);


--
-- Name: accounts_account_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.accounts_account_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: accounts_account_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.accounts_account_id_seq OWNED BY public.accounts.account_id;


--
-- Name: branches; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.branches (
    branch_id integer NOT NULL,
    branch_name character varying(100) NOT NULL,
    city character varying(50) NOT NULL,
    address character varying(200) NOT NULL,
    phone character varying(20),
    opened_date date DEFAULT CURRENT_DATE NOT NULL
);


--
-- Name: branches_branch_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.branches_branch_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: branches_branch_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.branches_branch_id_seq OWNED BY public.branches.branch_id;


--
-- Name: cards; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cards (
    card_id integer NOT NULL,
    account_id integer NOT NULL,
    card_number character(16) NOT NULL,
    card_type character varying(10) NOT NULL,
    expiry_date date NOT NULL,
    status character varying(10) DEFAULT 'active'::character varying NOT NULL,
    CONSTRAINT cards_card_type_check CHECK (((card_type)::text = ANY ((ARRAY['debit'::character varying, 'credit'::character varying])::text[]))),
    CONSTRAINT cards_status_check CHECK (((status)::text = ANY ((ARRAY['active'::character varying, 'blocked'::character varying, 'expired'::character varying])::text[])))
);


--
-- Name: cards_card_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.cards_card_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: cards_card_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.cards_card_id_seq OWNED BY public.cards.card_id;


--
-- Name: customers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.customers (
    customer_id integer NOT NULL,
    branch_id integer NOT NULL,
    iin character(12) NOT NULL,
    first_name character varying(50) NOT NULL,
    last_name character varying(50) NOT NULL,
    birth_date date NOT NULL,
    phone character varying(20) NOT NULL,
    email character varying(100),
    address character varying(200),
    registered_at timestamp without time zone DEFAULT now() NOT NULL,
    risk_level character varying(10) DEFAULT 'low'::character varying NOT NULL,
    CONSTRAINT customers_iin_check CHECK ((iin ~ '^[0-9]{12}$'::text)),
    CONSTRAINT customers_risk_level_check CHECK (((risk_level)::text = ANY ((ARRAY['low'::character varying, 'medium'::character varying, 'high'::character varying])::text[])))
);


--
-- Name: customers_customer_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.customers_customer_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: customers_customer_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.customers_customer_id_seq OWNED BY public.customers.customer_id;


--
-- Name: employees; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.employees (
    employee_id integer NOT NULL,
    branch_id integer NOT NULL,
    first_name character varying(50) NOT NULL,
    last_name character varying(50) NOT NULL,
    "position" character varying(50) NOT NULL,
    email character varying(100) NOT NULL,
    phone character varying(20),
    hire_date date DEFAULT CURRENT_DATE NOT NULL,
    salary numeric(12,2),
    CONSTRAINT employees_salary_check CHECK ((salary > (0)::numeric))
);


--
-- Name: employees_employee_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.employees_employee_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: employees_employee_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.employees_employee_id_seq OWNED BY public.employees.employee_id;


--
-- Name: loan_payments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.loan_payments (
    payment_id integer NOT NULL,
    loan_id integer NOT NULL,
    due_date date NOT NULL,
    payment_date date,
    amount numeric(14,2) NOT NULL,
    status character varying(10) DEFAULT 'scheduled'::character varying NOT NULL,
    CONSTRAINT loan_payments_amount_check CHECK ((amount > (0)::numeric)),
    CONSTRAINT loan_payments_status_check CHECK (((status)::text = ANY ((ARRAY['scheduled'::character varying, 'paid'::character varying, 'late'::character varying])::text[])))
);


--
-- Name: loan_payments_payment_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.loan_payments_payment_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: loan_payments_payment_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.loan_payments_payment_id_seq OWNED BY public.loan_payments.payment_id;


--
-- Name: loan_types; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.loan_types (
    loan_type_id integer NOT NULL,
    type_name character varying(50) NOT NULL,
    interest_rate numeric(5,2) NOT NULL,
    max_amount numeric(14,2) NOT NULL,
    max_term_months integer NOT NULL,
    CONSTRAINT loan_types_interest_rate_check CHECK ((interest_rate > (0)::numeric)),
    CONSTRAINT loan_types_max_amount_check CHECK ((max_amount > (0)::numeric)),
    CONSTRAINT loan_types_max_term_months_check CHECK ((max_term_months > 0))
);


--
-- Name: loan_types_loan_type_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.loan_types_loan_type_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: loan_types_loan_type_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.loan_types_loan_type_id_seq OWNED BY public.loan_types.loan_type_id;


--
-- Name: loans; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.loans (
    loan_id integer NOT NULL,
    customer_id integer NOT NULL,
    loan_type_id integer NOT NULL,
    account_id integer NOT NULL,
    approved_by integer,
    amount numeric(14,2) NOT NULL,
    interest_rate numeric(5,2) NOT NULL,
    term_months integer NOT NULL,
    status character varying(10) DEFAULT 'pending'::character varying NOT NULL,
    start_date date,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    CONSTRAINT loans_amount_check CHECK ((amount > (0)::numeric)),
    CONSTRAINT loans_interest_rate_check CHECK ((interest_rate > (0)::numeric)),
    CONSTRAINT loans_status_check CHECK (((status)::text = ANY ((ARRAY['pending'::character varying, 'approved'::character varying, 'rejected'::character varying, 'closed'::character varying])::text[]))),
    CONSTRAINT loans_term_months_check CHECK ((term_months > 0))
);


--
-- Name: loans_loan_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.loans_loan_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: loans_loan_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.loans_loan_id_seq OWNED BY public.loans.loan_id;


--
-- Name: transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.transactions (
    transaction_id integer NOT NULL,
    from_account_id integer,
    to_account_id integer,
    employee_id integer,
    transaction_type character varying(10) NOT NULL,
    amount numeric(14,2) NOT NULL,
    status character varying(10) DEFAULT 'completed'::character varying NOT NULL,
    description character varying(200),
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    is_foreign boolean DEFAULT false NOT NULL,
    CONSTRAINT transactions_amount_check CHECK ((amount > (0)::numeric)),
    CONSTRAINT transactions_status_check CHECK (((status)::text = ANY ((ARRAY['completed'::character varying, 'failed'::character varying, 'pending'::character varying])::text[]))),
    CONSTRAINT transactions_transaction_type_check CHECK (((transaction_type)::text = ANY ((ARRAY['deposit'::character varying, 'withdrawal'::character varying, 'transfer'::character varying])::text[])))
);


--
-- Name: transactions_transaction_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.transactions_transaction_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: transactions_transaction_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.transactions_transaction_id_seq OWNED BY public.transactions.transaction_id;


--
-- Name: users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users (
    user_id integer NOT NULL,
    username character varying(50) NOT NULL,
    password_hash character varying(255) NOT NULL,
    role character varying(10) NOT NULL,
    customer_id integer,
    employee_id integer,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    CONSTRAINT users_role_check CHECK (((role)::text = ANY ((ARRAY['admin'::character varying, 'client'::character varying])::text[])))
);


--
-- Name: users_user_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.users_user_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: users_user_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.users_user_id_seq OWNED BY public.users.user_id;


--
-- Name: v_branch_performance; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_branch_performance AS
 WITH acc AS (
         SELECT accounts.branch_id,
            count(*) AS accounts,
            count(DISTINCT accounts.customer_id) AS customers,
            sum(accounts.balance) FILTER (WHERE (accounts.currency = 'KZT'::bpchar)) AS kzt_balance
           FROM public.accounts
          GROUP BY accounts.branch_id
        ), flow AS (
         SELECT a.branch_id,
            sum(t.amount) FILTER (WHERE (((t.transaction_type)::text = 'deposit'::text) AND (t.to_account_id = a.account_id))) AS deposits,
            sum(t.amount) FILTER (WHERE (((t.transaction_type)::text = 'withdrawal'::text) AND (t.from_account_id = a.account_id))) AS withdrawals,
            sum(t.amount) FILTER (WHERE (((t.transaction_type)::text = 'transfer'::text) AND (t.to_account_id = a.account_id))) AS transfers_in,
            sum(t.amount) FILTER (WHERE (((t.transaction_type)::text = 'transfer'::text) AND (t.from_account_id = a.account_id))) AS transfers_out,
            count(*) AS operations
           FROM (public.transactions t
             JOIN public.accounts a ON (((a.account_id = t.from_account_id) OR (a.account_id = t.to_account_id))))
          WHERE (((t.status)::text = 'completed'::text) AND (a.currency = 'KZT'::bpchar))
          GROUP BY a.branch_id
        ), lend AS (
         SELECT a.branch_id,
            count(*) FILTER (WHERE ((l.status)::text = ANY ((ARRAY['approved'::character varying, 'closed'::character varying])::text[]))) AS loans_issued,
            sum(l.amount) FILTER (WHERE ((l.status)::text = ANY ((ARRAY['approved'::character varying, 'closed'::character varying])::text[]))) AS loans_amount
           FROM (public.loans l
             JOIN public.accounts a ON ((a.account_id = l.account_id)))
          GROUP BY a.branch_id
        )
 SELECT b.branch_id,
    b.branch_name,
    b.city,
    acc.customers,
    acc.accounts,
    COALESCE(acc.kzt_balance, (0)::numeric) AS kzt_balance,
    round(((100.0 * acc.kzt_balance) / sum(acc.kzt_balance) OVER ()), 1) AS share_of_bank_pct,
    round((acc.kzt_balance / (NULLIF(acc.customers, 0))::numeric), 0) AS balance_per_customer,
    COALESCE(flow.operations, (0)::bigint) AS operations,
    COALESCE(flow.deposits, (0)::numeric) AS deposits,
    COALESCE(flow.withdrawals, (0)::numeric) AS withdrawals,
    (COALESCE(flow.transfers_in, (0)::numeric) - COALESCE(flow.transfers_out, (0)::numeric)) AS net_transfers,
    COALESCE(lend.loans_issued, (0)::bigint) AS loans_issued,
    COALESCE(lend.loans_amount, (0)::numeric) AS loans_amount,
    round((COALESCE(lend.loans_amount, (0)::numeric) / NULLIF(acc.kzt_balance, (0)::numeric)), 2) AS loans_to_balance
   FROM (((public.branches b
     LEFT JOIN acc ON ((acc.branch_id = b.branch_id)))
     LEFT JOIN flow ON ((flow.branch_id = b.branch_id)))
     LEFT JOIN lend ON ((lend.branch_id = b.branch_id)));


--
-- Name: v_customer_activity; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_customer_activity AS
 WITH ops AS (
         SELECT a.customer_id,
            count(*) FILTER (WHERE (t.created_at >= (CURRENT_DATE - '90 days'::interval))) AS ops_90d,
            count(*) AS ops_total,
            max(t.created_at) AS last_operation
           FROM (public.transactions t
             JOIN public.accounts a ON (((a.account_id = t.from_account_id) OR (a.account_id = t.to_account_id))))
          WHERE ((t.status)::text = 'completed'::text)
          GROUP BY a.customer_id
        ), money AS (
         SELECT accounts.customer_id,
            count(*) AS accounts,
            sum(accounts.balance) FILTER (WHERE (accounts.currency = 'KZT'::bpchar)) AS kzt_balance
           FROM public.accounts
          GROUP BY accounts.customer_id
        ), credit AS (
         SELECT l.customer_id,
            count(DISTINCT l.loan_id) FILTER (WHERE ((l.status)::text = 'approved'::text)) AS active_loans,
            count(p.payment_id) FILTER (WHERE ((p.status)::text = 'late'::text)) AS late_payments
           FROM (public.loans l
             LEFT JOIN public.loan_payments p ON ((p.loan_id = l.loan_id)))
          GROUP BY l.customer_id
        )
 SELECT c.customer_id,
    concat(c.first_name, ' ', c.last_name) AS full_name,
    b.city,
    COALESCE(money.accounts, (0)::bigint) AS accounts,
    COALESCE(money.kzt_balance, (0)::numeric) AS kzt_balance,
    COALESCE(ops.ops_90d, (0)::bigint) AS operations_90d,
    COALESCE(ops.ops_total, (0)::bigint) AS operations_total,
    (ops.last_operation)::date AS last_operation,
    (CURRENT_DATE - (ops.last_operation)::date) AS days_since_last_op,
    COALESCE(credit.active_loans, (0)::bigint) AS active_loans,
    COALESCE(credit.late_payments, (0)::bigint) AS late_payments,
        CASE
            WHEN ((ops.last_operation IS NULL) OR (ops.last_operation < (CURRENT_DATE - '30 days'::interval))) THEN 'Inactive'::text
            WHEN (ops.ops_90d >= 6) THEN 'Active'::text
            ELSE 'Occasional'::text
        END AS activity_segment,
        CASE
            WHEN (COALESCE(credit.late_payments, (0)::bigint) >= 2) THEN 'High'::text
            WHEN (COALESCE(credit.late_payments, (0)::bigint) = 1) THEN 'Medium'::text
            ELSE 'Low'::text
        END AS risk_level
   FROM ((((public.customers c
     JOIN public.branches b ON ((b.branch_id = c.branch_id)))
     LEFT JOIN ops ON ((ops.customer_id = c.customer_id)))
     LEFT JOIN money ON ((money.customer_id = c.customer_id)))
     LEFT JOIN credit ON ((credit.customer_id = c.customer_id)));


--
-- Name: v_loan_portfolio; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_loan_portfolio AS
 WITH pay AS (
         SELECT l_1.loan_type_id,
            count(*) FILTER (WHERE ((p.status)::text = 'paid'::text)) AS paid_payments,
            count(*) FILTER (WHERE ((p.status)::text = 'late'::text)) AS late_payments,
            sum(p.amount) FILTER (WHERE ((p.status)::text = ANY ((ARRAY['paid'::character varying, 'late'::character varying])::text[]))) AS amount_repaid,
            sum(p.amount) FILTER (WHERE ((p.status)::text = 'scheduled'::text)) AS amount_outstanding,
            round(avg((p.payment_date - p.due_date)) FILTER (WHERE ((p.status)::text = 'late'::text)), 1) AS avg_days_late
           FROM (public.loan_payments p
             JOIN public.loans l_1 ON ((l_1.loan_id = p.loan_id)))
          GROUP BY l_1.loan_type_id
        )
 SELECT lt.loan_type_id,
    lt.type_name AS product,
    lt.interest_rate AS base_rate,
    count(l.loan_id) AS applications,
    count(l.loan_id) FILTER (WHERE ((l.status)::text = 'approved'::text)) AS active_loans,
    count(l.loan_id) FILTER (WHERE ((l.status)::text = 'closed'::text)) AS closed_loans,
    count(l.loan_id) FILTER (WHERE ((l.status)::text = 'pending'::text)) AS pending,
    count(l.loan_id) FILTER (WHERE ((l.status)::text = 'rejected'::text)) AS rejected,
    round(((100.0 * (count(l.loan_id) FILTER (WHERE ((l.status)::text = ANY ((ARRAY['approved'::character varying, 'closed'::character varying])::text[]))))::numeric) / (NULLIF(count(l.loan_id) FILTER (WHERE ((l.status)::text <> 'pending'::text)), 0))::numeric), 0) AS approval_rate_pct,
    COALESCE(sum(l.amount) FILTER (WHERE ((l.status)::text = ANY ((ARRAY['approved'::character varying, 'closed'::character varying])::text[]))), (0)::numeric) AS amount_issued,
    COALESCE(pay.amount_repaid, (0)::numeric) AS amount_repaid,
    COALESCE(pay.amount_outstanding, (0)::numeric) AS amount_outstanding,
    COALESCE(pay.late_payments, (0)::bigint) AS late_payments,
    round(((100.0 * (pay.late_payments)::numeric) / (NULLIF((pay.paid_payments + pay.late_payments), 0))::numeric), 1) AS late_rate_pct,
    pay.avg_days_late
   FROM ((public.loan_types lt
     LEFT JOIN public.loans l ON ((l.loan_type_id = lt.loan_type_id)))
     LEFT JOIN pay ON ((pay.loan_type_id = lt.loan_type_id)))
  GROUP BY lt.loan_type_id, lt.type_name, lt.interest_rate, pay.paid_payments, pay.late_payments, pay.amount_repaid, pay.amount_outstanding, pay.avg_days_late;


--
-- Name: account_types account_type_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.account_types ALTER COLUMN account_type_id SET DEFAULT nextval('public.account_types_account_type_id_seq'::regclass);


--
-- Name: accounts account_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.accounts ALTER COLUMN account_id SET DEFAULT nextval('public.accounts_account_id_seq'::regclass);


--
-- Name: branches branch_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.branches ALTER COLUMN branch_id SET DEFAULT nextval('public.branches_branch_id_seq'::regclass);


--
-- Name: cards card_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cards ALTER COLUMN card_id SET DEFAULT nextval('public.cards_card_id_seq'::regclass);


--
-- Name: customers customer_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.customers ALTER COLUMN customer_id SET DEFAULT nextval('public.customers_customer_id_seq'::regclass);


--
-- Name: employees employee_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.employees ALTER COLUMN employee_id SET DEFAULT nextval('public.employees_employee_id_seq'::regclass);


--
-- Name: loan_payments payment_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_payments ALTER COLUMN payment_id SET DEFAULT nextval('public.loan_payments_payment_id_seq'::regclass);


--
-- Name: loan_types loan_type_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_types ALTER COLUMN loan_type_id SET DEFAULT nextval('public.loan_types_loan_type_id_seq'::regclass);


--
-- Name: loans loan_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans ALTER COLUMN loan_id SET DEFAULT nextval('public.loans_loan_id_seq'::regclass);


--
-- Name: transactions transaction_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transactions ALTER COLUMN transaction_id SET DEFAULT nextval('public.transactions_transaction_id_seq'::regclass);


--
-- Name: users user_id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users ALTER COLUMN user_id SET DEFAULT nextval('public.users_user_id_seq'::regclass);


--
-- Data for Name: account_types; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.account_types (account_type_id, type_name, interest_rate, min_balance) FROM stdin;
1	Current	0.00	0.00
2	Savings	10.50	10000.00
3	Term Deposit	14.00	50000.00
4	Currency USD	1.00	0.00
5	Student	2.00	0.00
\.


--
-- Data for Name: accounts; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.accounts (account_id, account_number, customer_id, account_type_id, branch_id, balance, currency, status, opened_at, closed_at) FROM stdin;
1	KZ86PIB000000000001	1	1	1	325000.00	KZT	active	2025-11-03 13:00:00	\N
2	KZ87PIB000000000002	2	1	1	299000.00	KZT	active	2025-11-13 17:00:00	\N
3	KZ88PIB000000000003	3	1	1	1201000.00	KZT	frozen	2025-12-11 16:00:00	\N
4	KZ89PIB000000000004	3	4	1	1000.00	USD	active	2025-11-05 15:00:00	\N
5	KZ90PIB000000000005	4	1	2	944000.00	KZT	active	2025-12-30 15:00:00	\N
6	KZ91PIB000000000006	4	3	2	500000.00	KZT	active	2025-11-16 14:00:00	\N
7	KZ92PIB000000000007	5	1	2	375000.00	KZT	active	2025-12-20 13:00:00	\N
8	KZ93PIB000000000008	5	4	2	500.00	USD	active	2025-12-16 09:00:00	\N
9	KZ94PIB000000000009	6	1	3	125000.00	KZT	active	2025-12-07 14:00:00	\N
10	KZ95PIB000000000010	6	5	3	34000.00	KZT	active	2025-12-08 10:00:00	\N
11	KZ86PIB000000000011	6	2	3	115000.00	KZT	active	2025-12-09 15:00:00	\N
12	KZ87PIB000000000012	7	1	3	226000.00	KZT	active	2026-01-09 14:00:00	\N
13	KZ88PIB000000000013	7	2	3	705000.00	KZT	active	2025-11-26 17:00:00	\N
14	KZ89PIB000000000014	8	1	3	158000.00	KZT	active	2025-11-15 11:00:00	\N
15	KZ90PIB000000000015	9	1	4	67000.00	KZT	active	2025-11-16 09:00:00	\N
16	KZ91PIB000000000016	9	2	4	784000.00	KZT	active	2025-11-17 17:00:00	\N
17	KZ92PIB000000000017	10	1	5	385000.00	KZT	active	2025-11-04 15:00:00	\N
18	KZ93PIB000000000018	10	4	5	2500.00	USD	active	2026-01-14 11:00:00	\N
19	KZ94PIB000000000019	11	1	1	770000.00	KZT	active	2025-12-20 15:00:00	\N
20	KZ95PIB000000000020	11	5	1	137000.00	KZT	frozen	2025-12-01 15:00:00	\N
21	KZ86PIB000000000021	12	1	1	1126000.00	KZT	active	2025-11-24 17:00:00	\N
22	KZ87PIB000000000022	12	3	1	1000000.00	KZT	active	2025-11-04 17:00:00	\N
23	KZ88PIB000000000023	12	2	1	217000.00	KZT	active	2026-01-11 15:00:00	\N
24	KZ89PIB000000000024	13	1	1	1282000.00	KZT	active	2025-11-30 09:00:00	\N
25	KZ90PIB000000000025	13	3	1	1000000.00	KZT	active	2025-11-03 13:00:00	\N
26	KZ91PIB000000000026	14	1	2	1389000.00	KZT	active	2025-12-24 13:00:00	\N
27	KZ92PIB000000000027	14	5	2	1180000.00	KZT	active	2025-12-11 11:00:00	\N
28	KZ93PIB000000000028	15	1	2	300000.00	KZT	active	2026-01-10 09:00:00	\N
29	KZ94PIB000000000029	15	2	2	886000.00	KZT	active	2026-01-05 13:00:00	\N
30	KZ95PIB000000000030	15	5	2	455000.00	KZT	active	2025-12-14 17:00:00	\N
31	KZ86PIB000000000031	16	1	3	1125000.00	KZT	active	2025-11-02 12:00:00	\N
32	KZ87PIB000000000032	16	4	3	200.00	USD	active	2025-12-31 09:00:00	\N
33	KZ88PIB000000000033	16	2	3	892000.00	KZT	active	2025-11-29 17:00:00	\N
34	KZ89PIB000000000034	17	1	3	1070000.00	KZT	active	2025-12-22 14:00:00	\N
35	KZ90PIB000000000035	18	1	3	324000.00	KZT	active	2026-01-11 13:00:00	\N
36	KZ91PIB000000000036	19	1	4	1285000.00	KZT	active	2025-12-18 14:00:00	\N
37	KZ92PIB000000000037	19	3	4	500000.00	KZT	active	2025-12-29 16:00:00	\N
38	KZ93PIB000000000038	20	1	5	598000.00	KZT	active	2026-01-14 13:00:00	\N
39	KZ94PIB000000000039	20	5	5	329000.00	KZT	active	2025-11-25 11:00:00	\N
40	KZ95PIB000000000040	21	1	1	91000.00	KZT	active	2026-01-02 09:00:00	\N
41	KZ86PIB000000000041	21	5	1	60000.00	KZT	active	2025-12-16 17:00:00	\N
42	KZ87PIB000000000042	21	2	1	429000.00	KZT	active	2025-12-23 09:00:00	\N
43	KZ88PIB000000000043	22	1	1	728000.00	KZT	active	2025-12-09 14:00:00	\N
44	KZ89PIB000000000044	22	3	1	500000.00	KZT	active	2026-01-09 13:00:00	\N
45	KZ90PIB000000000045	22	2	1	407000.00	KZT	active	2025-11-18 10:00:00	\N
46	KZ91PIB000000000046	23	1	1	1152000.00	KZT	active	2026-01-08 12:00:00	\N
47	KZ92PIB000000000047	24	1	2	370000.00	KZT	active	2025-11-06 15:00:00	\N
48	KZ93PIB000000000048	24	4	2	500.00	USD	active	2025-12-19 17:00:00	\N
49	KZ94PIB000000000049	24	5	2	74000.00	KZT	active	2026-01-06 11:00:00	\N
50	KZ95PIB000000000050	25	1	2	169000.00	KZT	active	2025-11-11 11:00:00	\N
51	KZ86PIB000000000051	25	2	2	221000.00	KZT	active	2025-12-20 14:00:00	\N
52	KZ87PIB000000000052	26	1	3	62000.00	KZT	active	2025-12-10 09:00:00	\N
53	KZ88PIB000000000053	26	4	3	500.00	USD	active	2026-01-15 12:00:00	\N
54	KZ89PIB000000000054	27	1	3	487000.00	KZT	active	2025-12-08 13:00:00	\N
55	KZ90PIB000000000055	28	1	3	464000.00	KZT	frozen	2025-12-16 11:00:00	\N
56	KZ91PIB000000000056	28	4	3	500.00	USD	active	2025-12-20 12:00:00	\N
57	KZ92PIB000000000057	29	1	4	192000.00	KZT	active	2026-01-01 15:00:00	\N
58	KZ93PIB000000000058	29	2	4	452000.00	KZT	active	2025-12-16 17:00:00	\N
59	KZ94PIB000000000059	29	4	4	500.00	USD	active	2025-11-22 17:00:00	\N
60	KZ95PIB000000000060	30	1	5	1069000.00	KZT	active	2025-11-23 14:00:00	\N
61	KZ86PIB000000000061	31	1	1	219000.00	KZT	active	2025-11-21 09:00:00	\N
62	KZ87PIB000000000062	31	3	1	1000000.00	KZT	active	2025-11-15 17:00:00	\N
63	KZ88PIB000000000063	32	1	1	211000.00	KZT	active	2025-11-09 14:00:00	\N
64	KZ89PIB000000000064	32	2	1	282000.00	KZT	active	2025-12-09 12:00:00	\N
65	KZ90PIB000000000065	32	3	1	500000.00	KZT	active	2026-01-08 11:00:00	\N
66	KZ91PIB000000000066	33	1	1	282000.00	KZT	active	2025-11-17 10:00:00	\N
67	KZ92PIB000000000067	33	3	1	500000.00	KZT	active	2025-12-12 16:00:00	\N
68	KZ93PIB000000000068	34	1	2	410000.00	KZT	frozen	2025-11-10 15:00:00	\N
69	KZ94PIB000000000069	35	1	2	342000.00	KZT	active	2025-11-16 14:00:00	\N
70	KZ95PIB000000000070	35	4	2	200.00	USD	active	2025-12-31 16:00:00	\N
71	KZ86PIB000000000071	36	1	3	388000.00	KZT	active	2026-01-11 17:00:00	\N
72	KZ87PIB000000000072	37	1	3	438000.00	KZT	active	2025-12-16 16:00:00	\N
73	KZ88PIB000000000073	38	1	3	265000.00	KZT	active	2025-11-11 10:00:00	\N
74	KZ89PIB000000000074	38	4	3	2500.00	USD	active	2025-11-12 16:00:00	\N
75	KZ90PIB000000000075	39	1	4	239000.00	KZT	active	2025-11-29 11:00:00	\N
76	KZ91PIB000000000076	39	4	4	200.00	USD	active	2025-12-12 15:00:00	\N
77	KZ92PIB000000000077	40	1	5	245000.00	KZT	active	2025-12-12 16:00:00	\N
78	KZ93PIB000000000078	40	4	5	1000.00	USD	active	2025-12-22 14:00:00	\N
79	KZ94PIB000000000079	41	1	1	175000.00	KZT	active	2026-12-09 17:40:00	\N
80	KZ95PIB000000000080	41	5	1	20000.00	KZT	active	2026-12-09 17:41:00	\N
81	KZ86PIB000000000081	42	1	3	370000.00	KZT	active	2026-12-09 17:45:00	\N
82	KZ87PIB000000000082	42	2	3	250000.00	KZT	active	2026-12-09 17:46:00	\N
83	KZ88PIB000000000083	43	1	2	280000.00	KZT	active	2026-12-09 17:50:00	\N
\.


--
-- Data for Name: branches; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.branches (branch_id, branch_name, city, address, phone, opened_date) FROM stdin;
1	Pi-bank Almaty Central	Almaty	Zhandosov St 55	+77272001001	2015-03-01
2	Pi-bank Almaty Medeu	Almaty	Dostyk Ave 210	+77272001002	2018-06-15
3	Pi-bank Astana	Astana	Mangilik El Ave 20	+77172001003	2016-09-01
4	Pi-bank Shymkent	Shymkent	Tauke Khan Ave 35	+77252001004	2019-04-10
5	Pi-bank Karaganda	Karaganda	Bukhar Zhyrau Ave 47	+77212001005	2021-02-20
\.


--
-- Data for Name: cards; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.cards (card_id, account_id, card_number, card_type, expiry_date, status) FROM stdin;
1	1	4400846775098313	debit	2028-04-28	active
2	2	4400052486568420	debit	2028-07-28	active
3	3	4400375586989492	debit	2027-03-28	blocked
5	7	4400382092577511	debit	2028-02-28	active
6	7	5500846011030248	credit	2028-10-28	active
7	9	4400248576675236	debit	2027-02-28	active
8	10	4400237219211220	debit	2029-01-28	active
9	12	4400758596662658	debit	2027-12-28	active
10	13	4400406350303659	debit	2028-12-28	active
11	14	4400613776246231	debit	2030-04-28	active
12	14	5500895549650507	credit	2030-07-28	active
13	15	4400931489732195	debit	2030-08-28	active
14	15	5500138818099929	credit	2027-05-28	active
15	16	4400007271843936	debit	2029-01-28	blocked
17	17	4400952762535760	debit	2028-08-28	active
18	19	4400133742003434	debit	2031-06-28	active
19	20	4400990041921610	debit	2031-07-28	active
20	21	4400724144482623	debit	2028-06-28	active
21	21	5500703268437627	credit	2030-01-28	active
22	24	4400270837839805	debit	2028-03-28	active
23	26	4400510638157771	debit	2030-01-28	active
25	28	4400481475398609	debit	2031-11-28	active
26	29	4400691092001160	debit	2028-06-28	active
27	29	5500516291432468	credit	2027-12-28	active
28	30	4400786989800102	debit	2027-05-28	blocked
29	31	4400662650985962	debit	2027-09-28	active
30	34	4400921795251240	debit	2029-07-28	active
31	35	4400893595843511	debit	2029-01-28	active
32	35	5500241497467431	credit	2027-09-28	active
33	36	4400445860172655	debit	2030-04-28	active
34	36	5500815370128911	credit	2029-09-28	active
35	38	4400989133851006	debit	2028-01-28	active
36	39	4400720950564642	debit	2031-06-28	active
38	41	4400529549796304	debit	2030-02-28	active
39	42	4400485447386774	debit	2031-01-28	active
40	43	4400635845792936	debit	2030-12-28	blocked
41	46	4400020927610088	debit	2031-07-28	blocked
42	47	4400961113278077	debit	2030-04-28	active
43	49	4400750721846416	debit	2028-07-28	blocked
44	50	4400272591910923	debit	2028-02-28	active
45	51	4400491135476132	debit	2031-09-28	active
46	52	4400557459578566	debit	2031-01-28	blocked
48	55	4400122715102077	debit	2027-06-28	blocked
49	57	4400379313505877	debit	2027-05-28	active
50	60	4400199733028341	debit	2031-06-28	active
51	60	5500326185631401	credit	2027-02-28	active
52	61	4400876094737896	debit	2029-05-28	active
53	63	4400552932495276	debit	2027-07-28	active
54	66	4400174728968679	debit	2028-06-28	active
55	68	4400528261674470	debit	2029-02-28	active
56	69	4400804634151863	debit	2031-04-28	active
57	69	5500198566615611	credit	2027-07-28	active
58	71	4400692303499865	debit	2030-07-28	active
59	72	4400816597176590	debit	2027-06-28	active
61	75	4400230896986766	debit	2031-05-28	active
62	77	4400390996271016	debit	2028-12-28	active
63	77	5500848558454803	credit	2031-09-28	blocked
64	79	4400000000000041	debit	2031-12-28	active
65	81	4400000000000042	debit	2031-12-28	active
66	83	4400000000000043	debit	2031-12-28	active
\.


--
-- Data for Name: customers; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.customers (customer_id, branch_id, iin, first_name, last_name, birth_date, phone, email, address, registered_at, risk_level) FROM stdin;
1	1	821121476771	Aigerim	Akhmetova	1982-11-21	+77077962320	aigerim.akhmetova0@mail.kz	Almaty, Kabanbay Batyr St 128	2024-04-29 15:00:00	low
3	1	880327303326	Daniyar	Kassenov	1988-03-27	+77080224935	daniyar.kassenov2@mail.kz	Almaty, Kabanbay Batyr St 58	2024-05-12 09:00:00	low
4	2	970306481567	Kamila	Akhmetova	1997-03-06	+77040726097	\N	Almaty, Raiymbek St 121	2024-05-25 16:00:00	low
5	2	930210391843	Alikhan	Akhmetov	1993-02-10	+77043689519	alikhan.akhmetov4@mail.kz	Almaty, Raiymbek St 173	2025-04-25 17:00:00	low
6	3	830114487785	Aruzhan	Kassenova	1983-01-14	+77096820486	aruzhan.kassenova5@mail.kz	\N	2024-11-11 17:00:00	low
7	3	960429362769	Bauyrzhan	Kassenov	1996-04-29	+77046109392	bauyrzhan.kassenov6@mail.kz	Astana, Raiymbek St 111	2024-07-26 13:00:00	low
9	4	810223326193	Yerassyl	Abdrakhmanov	1981-02-23	+77078621065	yerassyl.abdrakhmanov8@mail.kz	Shymkent, Tole Bi St 178	2025-05-12 16:00:00	low
11	1	010603512894	Nursultan	Abdrakhmanov	2001-06-03	+77070789987	\N	Almaty, Raiymbek St 177	2025-06-11 13:00:00	low
12	1	840206495417	Zarina	Zhumabayeva	1984-02-06	+77076896901	zarina.zhumabayeva11@mail.kz	Almaty, Raiymbek St 241	2024-03-06 13:00:00	low
13	1	690503325504	Miras	Serikov	1969-05-03	+77070316750	miras.serikov12@mail.kz	Almaty, Al-Farabi St 220	2025-02-25 11:00:00	low
14	2	690219400028	Togzhan	Sadykova	1969-02-19	+77091890761	togzhan.sadykova13@mail.kz	Almaty, Raiymbek St 149	2025-07-13 10:00:00	low
15	2	760213315835	Sanzhar	Ismailov	1976-02-13	+77083343091	sanzhar.ismailov14@mail.kz	\N	2025-09-27 09:00:00	low
16	3	941227499308	Ainur	Tokayeva	1994-12-27	+77052069571	ainur.tokayeva15@mail.kz	Astana, Al-Farabi St 92	2024-06-07 09:00:00	low
17	3	901006364485	Dias	Mukanov	1990-10-06	+77039920845	dias.mukanov16@mail.kz	Astana, Al-Farabi St 185	2024-05-18 17:00:00	low
19	4	941228320987	Adil	Nurpeisov	1994-12-28	+77078142594	adil.nurpeisov18@mail.kz	Shymkent, Satpayev St 201	2025-08-23 13:00:00	low
20	5	820707419468	Tomiris	Nurpeisova	1982-07-07	+77011896747	tomiris.nurpeisova19@mail.kz	Karaganda, Kabanbay Batyr St 207	2024-07-20 15:00:00	low
21	1	820620309625	Rauan	Akhmetov	1982-06-20	+77013461507	rauan.akhmetov20@mail.kz	Almaty, Abay St 214	2024-12-21 14:00:00	low
22	1	871124462393	Ayala	Sadykova	1987-11-24	+77053760716	ayala.sadykova21@mail.kz	Almaty, Tole Bi St 175	2024-11-06 16:00:00	low
23	1	870428361155	Temirlan	Akhmetov	1987-04-28	+77089357819	temirlan.akhmetov22@mail.kz	Almaty, Kabanbay Batyr St 159	2024-06-23 11:00:00	low
24	2	740415456833	Inkar	Kassenova	1974-04-15	+77071581409	inkar.kassenova23@mail.kz	\N	2025-09-30 14:00:00	low
25	2	750620388932	Bekzat	Mukanov	1975-06-20	+77014583896	\N	Almaty, Al-Farabi St 18	2025-07-14 15:00:00	low
26	3	940113422723	Sabina	Ismailova	1994-01-13	+77070642368	sabina.ismailova25@mail.kz	Astana, Abay St 166	2025-07-11 09:00:00	low
28	3	741024467744	Moldir	Kassenova	1974-10-24	+77062341080	moldir.kassenova27@mail.kz	Astana, Satpayev St 42	2025-11-08 11:00:00	low
30	5	800608422897	Dilnaz	Zhumabayeva	1980-06-08	+77048610449	dilnaz.zhumabayeva29@mail.kz	Karaganda, Tole Bi St 119	2025-05-24 15:00:00	low
32	1	000927635891	Kamshat	Kassenova	2000-09-27	+77010658449	\N	Almaty, Abay St 218	2024-08-07 12:00:00	low
34	2	660322446130	Aisha	Zhumabayeva	1966-03-22	+77082259971	aisha.zhumabayeva33@mail.kz	Almaty, Satpayev St 91	2025-07-29 18:00:00	low
35	2	691203381367	Galym	Ismailov	1969-12-03	+77038780985	galym.ismailov34@mail.kz	Almaty, Al-Farabi St 72	2025-07-23 18:00:00	low
36	3	780322473771	Laura	Mukanova	1978-03-22	+77023617158	laura.mukanova35@mail.kz	Astana, Tole Bi St 172	2025-07-23 11:00:00	low
37	3	690429357154	Yernar	Tokayev	1969-04-29	+77057815518	yernar.tokayev36@mail.kz	Astana, Satpayev St 28	2025-12-01 09:00:00	low
39	4	780121341235	Marat	Akhmetov	1978-01-21	+77011861671	\N	Shymkent, Satpayev St 67	2024-09-19 10:00:00	low
40	5	991105433691	Diana	Nurpeisova	1999-11-05	+77022945288	diana.nurpeisova39@mail.kz	Karaganda, Raiymbek St 248	2024-01-16 09:00:00	low
41	1	030415610041	Arailym	Satybaldy	2003-04-15	+77015550141	arailym.satybaldy@mail.kz	Almaty, Abay St 41	2026-12-09 17:20:00	low
42	3	950902310042	Nurlybek	Zhaksylyk	1995-09-02	+77015550142	nurlybek.zhaksylyk@mail.kz	Astana, Kabanbay Batyr St 42	2026-12-09 17:25:00	low
43	2	881220410043	Saltanat	Rakhimova	1988-12-20	+77015550143	saltanat.rakhimova@mail.kz	Almaty, Dostyk Ave 43	2026-12-09 17:30:00	low
8	3	660627419640	Dinara	Sadykova	1966-06-27	+77080180947	dinara.sadykova7@mail.kz	Astana, Al-Farabi St 226	2025-09-03 16:00:00	high
33	1	850516384630	Nurbol	Akhmetov	1985-05-16	+77083156735	nurbol.akhmetov32@mail.kz	\N	2024-12-04 15:00:00	high
10	5	010330656915	Akbota	Abdrakhmanova	2001-03-30	+77052500997	akbota.abdrakhmanova9@mail.kz	Karaganda, Kabanbay Batyr St 170	2024-02-04 13:00:00	high
29	4	840131369862	Askar	Tokayev	1984-01-31	+77050924228	askar.tokayev28@mail.kz	Shymkent, Raiymbek St 223	2024-03-21 15:00:00	high
31	1	721209342701	Zhandos	Abdrakhmanov	1972-12-09	+77080766545	zhandos.abdrakhmanov30@mail.kz	Almaty, Kabanbay Batyr St 124	2025-03-31 10:00:00	high
18	3	910517417198	Malika	Abdrakhmanova	1991-05-17	+77021332433	\N	Astana, Kabanbay Batyr St 225	2025-05-31 13:00:00	high
2	1	870111352186	Erlan	Mukanov	1987-01-11	+77074315788	erlan.mukanov1@mail.kz	Almaty, Kabanbay Batyr St 67	2025-03-06 18:00:00	high
38	3	931223482586	Asem	Zhumabayeva	1993-12-23	+77088934594	asem.zhumabayeva37@mail.kz	Astana, Abay St 130	2024-11-17 13:00:00	high
27	3	860915393185	Alisher	Ismailov	1986-09-15	+77096657987	alisher.ismailov26@mail.kz	Astana, Al-Farabi St 225	2024-01-21 11:00:00	high
\.


--
-- Data for Name: employees; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.employees (employee_id, branch_id, first_name, last_name, "position", email, phone, hire_date, salary) FROM stdin;
1	1	Aibek	Nurlanov	Branch Manager	aibek.nurlanov@pibank.kz	+77019430815	2019-08-01	960000.00
2	2	Saule	Kassymova	Branch Manager	saule.kassymova@pibank.kz	+77012721960	2023-04-04	1030000.00
3	3	Timur	Bekov	Branch Manager	timur.bekov@pibank.kz	+77018056747	2022-09-27	980000.00
4	4	Dana	Omarova	Branch Manager	dana.omarova@pibank.kz	+77019236009	2024-03-11	1030000.00
5	5	Arman	Seitkali	Branch Manager	arman.seitkali@pibank.kz	+77011042527	2018-09-09	1020000.00
6	1	Madina	Zhakupova	Credit Officer	madina.zhakupova@pibank.kz	+77015819091	2017-03-29	630000.00
7	2	Ruslan	Iskakov	Credit Officer	ruslan.iskakov@pibank.kz	+77011192750	2021-01-15	630000.00
8	3	Aliya	Tulegenova	Credit Officer	aliya.tulegenova@pibank.kz	+77016271957	2023-08-14	690000.00
9	4	Nurlan	Abenov	Credit Officer	nurlan.abenov@pibank.kz	+77015219689	2020-06-15	650000.00
10	5	Gulnara	Mukhanova	Credit Officer	gulnara.mukhanova@pibank.kz	+77017314012	2019-12-31	670000.00
11	1	Yerlan	Sarsenov	Teller	yerlan.sarsenov@pibank.kz	+77012280435	2023-02-25	460000.00
12	2	Asel	Baimukhanova	Teller	asel.baimukhanova@pibank.kz	+77015900991	2017-01-02	430000.00
13	3	Daulet	Kenzhebayev	Teller	daulet.kenzhebayev@pibank.kz	+77013363714	2021-02-16	420000.00
14	4	Zhanar	Ibraeva	Teller	zhanar.ibraeva@pibank.kz	+77017188185	2016-04-11	420000.00
15	5	Olzhas	Dzhaksybekov	Teller	olzhas.dzhaksybekov@pibank.kz	+77018083634	2021-03-03	430000.00
16	1	Yerassyl	Miir	System Administrator	yerassyl.miir@pibank.kz	+77010002601	2026-09-01	700000.00
17	1	Sultangali	Imatai	System Administrator	sultangali.imatai@pibank.kz	+77010002602	2026-09-01	700000.00
18	1	Bakdaulet	Assyl	System Administrator	bakdaulet.assyl@pibank.kz	+77010002603	2026-09-01	700000.00
19	1	Iliyas	Anuarbekov	System Administrator	iliyas.anuarbekov@pibank.kz	+77010002604	2026-09-01	700000.00
\.


--
-- Data for Name: loan_payments; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.loan_payments (payment_id, loan_id, due_date, payment_date, amount, status) FROM stdin;
1	3	2026-08-01	2026-08-01	433828.75	paid
2	3	2026-09-01	2026-08-30	433828.75	paid
3	3	2026-10-01	2026-09-29	433828.75	paid
4	3	2026-11-01	2026-10-30	433828.75	paid
5	3	2026-12-01	2026-11-30	433828.75	paid
6	3	2027-01-01	\N	433828.75	scheduled
7	3	2027-02-01	\N	433828.75	scheduled
8	3	2027-03-01	\N	433828.75	scheduled
9	4	2025-02-13	2025-02-13	91918.12	paid
10	4	2025-03-13	2025-03-11	91918.12	paid
11	4	2025-04-13	2025-04-12	91918.12	paid
12	4	2025-05-13	2025-05-12	91918.12	paid
13	4	2025-06-13	2025-06-27	91918.12	late
14	4	2025-07-13	2025-07-11	91918.12	paid
15	4	2025-08-13	2025-08-10	91918.12	paid
16	4	2025-09-13	2025-09-12	91918.12	paid
17	4	2025-10-13	2025-10-27	91918.12	late
18	4	2025-11-13	2025-11-12	91918.12	paid
19	4	2025-12-13	2025-12-12	91918.12	paid
20	4	2026-01-13	2026-02-01	91918.12	late
21	8	2026-05-05	2026-05-03	196676.17	paid
22	8	2026-06-05	2026-06-03	196676.17	paid
23	8	2026-07-05	2026-07-21	196676.17	late
24	8	2026-08-05	2026-08-13	196676.17	late
25	8	2026-09-05	2026-09-04	196676.17	paid
26	8	2026-10-05	2026-10-04	196676.17	paid
27	8	2026-11-05	2026-11-05	196676.17	paid
28	8	2026-12-05	2026-12-05	196676.17	paid
29	8	2027-01-05	\N	196676.17	scheduled
30	8	2027-02-05	\N	196676.17	scheduled
31	8	2027-03-05	\N	196676.17	scheduled
32	9	2025-03-13	2025-03-12	87915.89	paid
33	9	2025-04-13	2025-04-12	87915.89	paid
34	9	2025-05-13	2025-05-13	87915.89	paid
35	9	2025-06-13	2025-06-10	87915.89	paid
36	9	2025-07-13	2025-07-10	87915.89	paid
37	9	2025-08-13	2025-08-12	87915.89	paid
38	9	2025-09-13	2025-10-02	87915.89	late
39	9	2025-10-13	2025-10-11	87915.89	paid
40	9	2025-11-13	2025-11-13	87915.89	paid
41	9	2025-12-13	2025-12-11	87915.89	paid
42	9	2026-01-13	2026-01-11	87915.89	paid
43	9	2026-02-13	2026-02-10	87915.89	paid
44	13	2026-05-15	2026-05-14	36909.31	paid
45	13	2026-06-15	2026-06-14	36909.31	paid
46	13	2026-07-15	2026-07-12	36909.31	paid
47	13	2026-08-15	2026-08-13	36909.31	paid
48	13	2026-09-15	2026-09-27	36909.31	late
49	13	2026-10-15	2026-10-15	36909.31	paid
50	13	2026-11-15	2026-11-12	36909.31	paid
51	13	2026-12-15	\N	36909.31	scheduled
52	13	2027-01-15	\N	36909.31	scheduled
53	13	2027-02-15	\N	36909.31	scheduled
54	13	2027-03-15	\N	36909.31	scheduled
55	14	2026-08-08	2026-08-08	95399.20	paid
56	14	2026-09-08	2026-09-05	95399.20	paid
57	14	2026-10-08	2026-10-08	95399.20	paid
58	14	2026-11-08	2026-11-06	95399.20	paid
59	14	2026-12-08	2026-12-08	95399.20	paid
60	14	2027-01-08	\N	95399.20	scheduled
61	14	2027-02-08	\N	95399.20	scheduled
62	14	2027-03-08	\N	95399.20	scheduled
63	15	2026-06-28	2026-06-26	148184.58	paid
64	15	2026-07-28	2026-07-26	148184.58	paid
65	15	2026-08-28	2026-08-26	148184.58	paid
66	15	2026-09-28	2026-09-25	148184.58	paid
67	15	2026-10-28	2026-10-28	148184.58	paid
68	15	2026-11-28	2026-11-27	148184.58	paid
69	15	2026-12-28	\N	148184.58	scheduled
70	15	2027-01-28	\N	148184.58	scheduled
71	15	2027-02-28	\N	148184.58	scheduled
72	15	2027-03-28	\N	148184.58	scheduled
73	16	2026-09-15	2026-09-24	277186.12	late
74	16	2026-10-15	2026-10-13	277186.12	paid
75	16	2026-11-15	2026-11-14	277186.12	paid
76	16	2026-12-15	\N	277186.12	scheduled
77	16	2027-01-15	\N	277186.12	scheduled
78	16	2027-02-15	\N	277186.12	scheduled
79	16	2027-03-15	\N	277186.12	scheduled
80	18	2026-10-11	2026-10-10	109968.06	paid
81	18	2026-11-11	2026-11-09	109968.06	paid
82	18	2026-12-11	\N	109968.06	scheduled
83	18	2027-01-11	\N	109968.06	scheduled
84	18	2027-02-11	\N	109968.06	scheduled
85	18	2027-03-11	\N	109968.06	scheduled
86	19	2025-06-13	2025-06-12	91679.99	paid
87	19	2025-07-13	2025-07-25	91679.99	late
88	19	2025-08-13	2025-08-12	91679.99	paid
89	19	2025-09-13	2025-09-12	91679.99	paid
90	19	2025-10-13	2025-10-12	91679.99	paid
91	19	2025-11-13	2025-11-13	91679.99	paid
92	19	2025-12-13	2025-12-13	91679.99	paid
93	19	2026-01-13	2026-01-13	91679.99	paid
94	19	2026-02-13	2026-02-12	91679.99	paid
95	19	2026-03-13	2026-03-12	91679.99	paid
96	19	2026-04-13	2026-04-12	91679.99	paid
97	19	2026-05-13	2026-05-10	91679.99	paid
98	20	2025-04-13	2025-04-12	91918.12	paid
99	20	2025-05-13	2025-05-11	91918.12	paid
100	20	2025-06-13	2025-06-10	91918.12	paid
101	20	2025-07-13	2025-07-11	91918.12	paid
102	20	2025-08-13	2025-08-27	91918.12	late
103	20	2025-09-13	2025-09-12	91918.12	paid
104	20	2025-10-13	2025-10-10	91918.12	paid
105	20	2025-11-13	2025-11-13	91918.12	paid
106	20	2025-12-13	2025-12-10	91918.12	paid
107	20	2026-01-13	2026-01-13	91918.12	paid
108	20	2026-02-13	2026-02-11	91918.12	paid
109	20	2026-03-13	2026-03-10	91918.12	paid
110	21	2025-07-13	2025-07-13	90494.42	paid
111	21	2025-08-13	2025-08-10	90494.42	paid
112	21	2025-09-13	2025-09-13	90494.42	paid
113	21	2025-10-13	2025-10-13	90494.42	paid
114	21	2025-11-13	2025-11-30	90494.42	late
115	21	2025-12-13	2025-12-10	90494.42	paid
116	21	2026-01-13	2026-01-11	90494.42	paid
117	21	2026-02-13	2026-02-20	90494.42	late
118	21	2026-03-13	2026-03-11	90494.42	paid
119	21	2026-04-13	2026-05-02	90494.42	late
120	21	2026-05-13	2026-05-10	90494.42	paid
121	21	2026-06-13	2026-06-10	90494.42	paid
122	22	2026-07-25	2026-07-23	693306.57	paid
123	22	2026-08-25	2026-08-23	693306.57	paid
124	22	2026-09-25	2026-09-24	693306.57	paid
125	22	2026-10-25	2026-10-23	693306.57	paid
126	22	2026-11-25	2026-11-23	693306.57	paid
127	22	2026-12-25	\N	693306.57	scheduled
128	22	2027-01-25	\N	693306.57	scheduled
129	22	2027-02-25	\N	693306.57	scheduled
130	22	2027-03-25	\N	693306.57	scheduled
131	23	2026-12-28	\N	51881.10	scheduled
132	23	2027-01-28	\N	51881.10	scheduled
133	23	2027-02-28	\N	51881.10	scheduled
134	23	2027-03-28	\N	51881.10	scheduled
135	25	2025-05-13	2025-05-23	92395.37	late
136	25	2025-06-13	2025-06-11	92395.37	paid
137	25	2025-07-13	2025-07-10	92395.37	paid
138	25	2025-08-13	2025-08-12	92395.37	paid
139	25	2025-09-13	2025-09-12	92395.37	paid
140	25	2025-10-13	2025-10-11	92395.37	paid
141	25	2025-11-13	2025-11-13	92395.37	paid
142	25	2025-12-13	2025-12-12	92395.37	paid
143	25	2026-01-13	2026-01-11	92395.37	paid
144	25	2026-02-13	2026-02-10	92395.37	paid
145	25	2026-03-13	2026-03-11	92395.37	paid
146	25	2026-04-13	2026-04-13	92395.37	paid
147	26	2026-11-08	2026-11-05	109968.06	paid
148	26	2026-12-08	2026-12-06	109968.06	paid
149	26	2027-01-08	\N	109968.06	scheduled
150	26	2027-02-08	\N	109968.06	scheduled
151	26	2027-03-08	\N	109968.06	scheduled
\.


--
-- Data for Name: loan_types; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.loan_types (loan_type_id, type_name, interest_rate, max_amount, max_term_months) FROM stdin;
2	Mortgage	14.50	60000000.00	300
3	Auto	16.00	20000000.00	84
4	Education	9.00	3000000.00	48
5	Business	18.00	30000000.00	60
1	Consumer	19.50	5000000.00	60
\.


--
-- Data for Name: loans; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.loans (loan_id, customer_id, loan_type_id, account_id, approved_by, amount, interest_rate, term_months, status, start_date, created_at) FROM stdin;
1	25	1	50	3	500000.00	19.00	60	rejected	\N	2026-11-16 09:00:00
2	37	3	72	\N	8000000.00	15.00	24	pending	\N	2026-08-28 13:00:00
3	40	5	77	5	12000000.00	18.00	36	approved	2026-07-01	2026-06-28 14:00:00
4	27	1	54	3	1000000.00	18.50	12	closed	2025-01-13	2025-01-10 11:00:00
5	26	1	52	7	1000000.00	19.00	48	rejected	\N	2026-08-27 10:00:00
6	15	1	28	1	3000000.00	20.00	60	rejected	\N	2026-07-27 12:00:00
7	28	1	55	2	500000.00	18.00	60	rejected	\N	2026-08-21 13:00:00
8	18	3	35	5	8000000.00	16.50	60	approved	2026-04-05	2026-04-04 15:00:00
9	38	4	73	3	1000000.00	10.00	12	closed	2025-02-13	2025-02-10 11:00:00
10	36	1	71	3	800000.00	19.00	24	rejected	\N	2026-02-03 16:00:00
11	19	1	36	\N	1000000.00	19.50	36	pending	\N	2026-09-12 12:00:00
12	24	4	47	\N	500000.00	9.00	48	pending	\N	2026-02-17 09:00:00
13	31	1	61	5	1000000.00	19.50	36	approved	2026-04-15	2026-04-09 17:00:00
14	34	4	68	10	3000000.00	9.00	36	approved	2026-07-08	2026-07-07 12:00:00
15	23	1	46	10	5000000.00	18.50	48	approved	2026-05-29	2026-05-25 16:00:00
16	2	1	2	2	3000000.00	19.50	12	approved	2026-08-15	2026-08-09 10:00:00
17	16	3	31	\N	800000.00	16.00	48	pending	\N	2026-11-04 10:00:00
18	32	1	63	4	3000000.00	19.00	36	approved	2026-09-11	2026-09-06 16:00:00
19	10	5	17	1	1000000.00	18.00	12	closed	2025-05-13	2025-05-10 11:00:00
20	33	1	66	3	1000000.00	18.50	12	closed	2025-03-13	2025-03-10 11:00:00
21	29	3	57	9	1000000.00	15.50	12	closed	2025-06-13	2025-06-10 11:00:00
22	22	3	43	1	20000000.00	15.00	36	approved	2026-06-25	2026-06-22 09:00:00
23	4	1	5	6	2000000.00	19.00	60	approved	2026-11-28	2026-11-24 13:00:00
24	17	3	34	5	8000000.00	15.50	24	rejected	\N	2026-06-24 16:00:00
25	8	1	14	8	1000000.00	19.50	12	closed	2025-04-13	2025-04-10 11:00:00
26	6	1	9	5	3000000.00	19.00	36	approved	2026-10-08	2026-10-04 14:00:00
\.


--
-- Data for Name: transactions; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.transactions (transaction_id, from_account_id, to_account_id, employee_id, transaction_type, amount, status, description, created_at, is_foreign) FROM stdin;
1	\N	31	3	deposit	1000000.00	completed	Initial deposit	2025-11-02 12:00:00	f
2	\N	1	1	deposit	100000.00	completed	Initial deposit	2025-11-03 13:00:00	f
3	\N	25	11	deposit	1000000.00	completed	Initial deposit	2025-11-03 13:00:00	f
4	\N	17	10	deposit	150000.00	completed	Initial deposit	2025-11-04 15:00:00	f
5	\N	22	6	deposit	1000000.00	completed	Initial deposit	2025-11-04 17:00:00	f
6	\N	4	6	deposit	1000.00	completed	Initial deposit	2025-11-05 15:00:00	f
7	\N	47	12	deposit	50000.00	completed	Initial deposit	2025-11-06 15:00:00	f
8	\N	63	6	deposit	150000.00	completed	Initial deposit	2025-11-09 14:00:00	f
9	\N	68	12	deposit	50000.00	completed	Initial deposit	2025-11-10 15:00:00	f
10	\N	73	8	deposit	150000.00	completed	Initial deposit	2025-11-11 10:00:00	f
11	\N	50	7	deposit	100000.00	completed	Initial deposit	2025-11-11 11:00:00	f
12	\N	74	8	deposit	2500.00	completed	Initial deposit	2025-11-12 16:00:00	f
13	\N	2	1	deposit	300000.00	completed	Initial deposit	2025-11-13 17:00:00	f
14	\N	14	3	deposit	150000.00	completed	Initial deposit	2025-11-15 11:00:00	f
15	\N	62	11	deposit	1000000.00	completed	Initial deposit	2025-11-15 17:00:00	f
16	\N	15	4	deposit	150000.00	completed	Initial deposit	2025-11-16 09:00:00	f
17	\N	6	2	deposit	500000.00	completed	Initial deposit	2025-11-16 14:00:00	f
18	\N	69	2	deposit	300000.00	completed	Initial deposit	2025-11-16 14:00:00	f
19	\N	66	6	deposit	150000.00	completed	Initial deposit	2025-11-17 10:00:00	f
20	\N	16	4	deposit	500000.00	completed	Initial deposit	2025-11-17 17:00:00	f
21	\N	45	11	deposit	150000.00	completed	Initial deposit	2025-11-18 10:00:00	f
22	\N	61	6	deposit	100000.00	completed	Initial deposit	2025-11-21 09:00:00	f
23	\N	59	14	deposit	500.00	completed	Initial deposit	2025-11-22 17:00:00	f
24	\N	60	15	deposit	1000000.00	completed	Initial deposit	2025-11-23 14:00:00	f
25	\N	21	6	deposit	1000000.00	completed	Initial deposit	2025-11-24 17:00:00	f
26	\N	39	5	deposit	50000.00	completed	Initial deposit	2025-11-25 11:00:00	f
27	\N	13	13	deposit	500000.00	completed	Initial deposit	2025-11-26 17:00:00	f
28	\N	75	14	deposit	100000.00	completed	Initial deposit	2025-11-29 11:00:00	f
29	\N	33	13	deposit	500000.00	completed	Initial deposit	2025-11-29 17:00:00	f
30	\N	24	6	deposit	1000000.00	completed	Initial deposit	2025-11-30 09:00:00	f
31	\N	20	11	deposit	50000.00	completed	Initial deposit	2025-12-01 15:00:00	f
32	\N	9	8	deposit	150000.00	completed	Initial deposit	2025-12-07 14:00:00	f
33	\N	10	8	deposit	50000.00	completed	Initial deposit	2025-12-08 10:00:00	f
34	\N	54	3	deposit	150000.00	completed	Initial deposit	2025-12-08 13:00:00	f
35	\N	64	6	deposit	150000.00	completed	Initial deposit	2025-12-09 12:00:00	f
36	\N	43	1	deposit	50000.00	completed	Initial deposit	2025-12-09 14:00:00	f
37	\N	11	8	deposit	150000.00	completed	Initial deposit	2025-12-09 15:00:00	f
38	\N	52	13	deposit	100000.00	completed	Initial deposit	2025-12-10 09:00:00	f
39	\N	27	2	deposit	500000.00	completed	Initial deposit	2025-12-11 11:00:00	f
40	\N	3	6	deposit	1000000.00	completed	Initial deposit	2025-12-11 16:00:00	f
41	\N	76	9	deposit	200.00	completed	Initial deposit	2025-12-12 15:00:00	f
42	\N	67	6	deposit	500000.00	completed	Initial deposit	2025-12-12 16:00:00	f
43	\N	77	15	deposit	50000.00	completed	Initial deposit	2025-12-12 16:00:00	f
44	\N	30	7	deposit	50000.00	completed	Initial deposit	2025-12-14 17:00:00	f
45	\N	8	7	deposit	500.00	completed	Initial deposit	2025-12-16 09:00:00	f
46	\N	55	8	deposit	500000.00	completed	Initial deposit	2025-12-16 11:00:00	f
47	\N	72	3	deposit	300000.00	completed	Initial deposit	2025-12-16 16:00:00	f
48	\N	41	11	deposit	50000.00	completed	Initial deposit	2025-12-16 17:00:00	f
49	\N	58	4	deposit	300000.00	completed	Initial deposit	2025-12-16 17:00:00	f
50	\N	36	14	deposit	1000000.00	completed	Initial deposit	2025-12-18 14:00:00	f
51	\N	48	12	deposit	500.00	completed	Initial deposit	2025-12-19 17:00:00	f
52	\N	56	3	deposit	500.00	completed	Initial deposit	2025-12-20 12:00:00	f
53	\N	7	12	deposit	300000.00	completed	Initial deposit	2025-12-20 13:00:00	f
54	\N	51	7	deposit	100000.00	completed	Initial deposit	2025-12-20 14:00:00	f
55	\N	19	6	deposit	300000.00	completed	Initial deposit	2025-12-20 15:00:00	f
56	\N	34	3	deposit	150000.00	completed	Initial deposit	2025-12-22 14:00:00	f
57	\N	78	10	deposit	1000.00	completed	Initial deposit	2025-12-22 14:00:00	f
58	\N	42	6	deposit	150000.00	completed	Initial deposit	2025-12-23 09:00:00	f
59	\N	26	12	deposit	1000000.00	completed	Initial deposit	2025-12-24 13:00:00	f
60	\N	37	9	deposit	500000.00	completed	Initial deposit	2025-12-29 16:00:00	f
61	\N	5	7	deposit	500000.00	completed	Initial deposit	2025-12-30 15:00:00	f
62	\N	32	8	deposit	200.00	completed	Initial deposit	2025-12-31 09:00:00	f
63	\N	70	7	deposit	200.00	completed	Initial deposit	2025-12-31 16:00:00	f
64	73	\N	\N	withdrawal	60000.00	completed	ATM withdrawal	2026-01-01 08:52:00	f
65	66	26	\N	transfer	5000.00	completed	Payment for goods	2026-01-01 12:47:00	f
66	\N	57	9	deposit	50000.00	completed	Initial deposit	2026-01-01 15:00:00	f
67	3	66	\N	transfer	8000.00	completed	Transfer to friend	2026-01-02 08:45:00	f
68	\N	40	11	deposit	100000.00	completed	Initial deposit	2026-01-02 09:00:00	f
69	24	16	\N	transfer	20000.00	completed	Utilities	2026-01-02 10:36:00	f
71	47	43	\N	transfer	2000.00	completed	Rent	2026-01-02 20:01:00	f
72	\N	10	\N	deposit	25000.00	completed	Cash deposit	2026-01-03 08:32:00	f
73	\N	14	3	deposit	10000.00	completed	Cash deposit	2026-01-04 13:53:00	f
74	52	41	\N	transfer	80000.00	completed	Family support	2026-01-04 14:50:00	f
75	\N	77	\N	deposit	20000.00	completed	Salary	2026-01-04 16:02:00	f
76	\N	29	7	deposit	1000000.00	completed	Initial deposit	2026-01-05 13:00:00	f
78	66	\N	\N	withdrawal	60000.00	completed	Cash desk	2026-01-05 17:38:00	f
79	\N	49	2	deposit	50000.00	completed	Initial deposit	2026-01-06 11:00:00	f
80	\N	75	\N	deposit	100000.00	completed	Cash deposit	2026-01-06 11:31:00	f
81	57	36	\N	transfer	5000.00	completed	Payment for goods	2026-01-07 20:02:00	f
82	\N	30	\N	deposit	5000.00	completed	Scholarship	2026-01-07 21:47:00	f
83	\N	65	6	deposit	500000.00	completed	Initial deposit	2026-01-08 11:00:00	f
84	\N	46	6	deposit	1000000.00	completed	Initial deposit	2026-01-08 12:00:00	f
85	14	3	\N	transfer	80000.00	completed	Family support	2026-01-08 17:27:00	f
86	\N	44	11	deposit	500000.00	completed	Initial deposit	2026-01-09 13:00:00	f
87	\N	12	3	deposit	150000.00	completed	Initial deposit	2026-01-09 14:00:00	f
88	\N	17	\N	deposit	5000.00	completed	Scholarship	2026-01-10 08:40:00	f
89	\N	28	7	deposit	300000.00	completed	Initial deposit	2026-01-10 09:00:00	f
90	\N	35	13	deposit	150000.00	completed	Initial deposit	2026-01-11 13:00:00	f
91	\N	23	1	deposit	150000.00	completed	Initial deposit	2026-01-11 15:00:00	f
92	\N	71	8	deposit	150000.00	completed	Initial deposit	2026-01-11 17:00:00	f
93	49	50	\N	transfer	8000.00	completed	Rent	2026-01-11 20:31:00	f
95	51	\N	\N	withdrawal	3000.00	completed	ATM withdrawal	2026-01-12 09:52:00	f
96	40	42	\N	transfer	5000.00	completed	Rent	2026-01-12 20:17:00	f
97	\N	18	15	deposit	2500.00	completed	Initial deposit	2026-01-14 11:00:00	f
98	\N	38	10	deposit	300000.00	completed	Initial deposit	2026-01-14 13:00:00	f
99	12	\N	\N	withdrawal	3000.00	completed	Card payment	2026-01-14 13:17:00	f
100	9	\N	\N	withdrawal	20000.00	completed	ATM withdrawal	2026-01-14 14:35:00	f
101	7	10	\N	transfer	5000.00	completed	Transfer to friend	2026-01-14 18:17:00	f
102	\N	53	13	deposit	500.00	completed	Initial deposit	2026-01-15 12:00:00	f
103	\N	43	\N	deposit	25000.00	completed	Salary	2026-01-16 12:46:00	f
104	\N	20	11	deposit	75000.00	completed	Cash deposit	2026-01-18 10:35:00	f
105	41	\N	\N	withdrawal	3000.00	completed	Cash desk	2026-01-18 19:31:00	f
106	\N	38	5	deposit	100000.00	completed	Scholarship	2026-01-19 14:23:00	f
107	71	24	\N	transfer	30000.00	completed	Transfer to friend	2026-01-19 14:23:00	f
108	66	\N	\N	withdrawal	40000.00	completed	ATM withdrawal	2026-01-19 16:38:00	f
109	71	\N	\N	withdrawal	10000.00	completed	Cash desk	2026-01-19 19:58:00	f
110	\N	33	13	deposit	150000.00	completed	Salary	2026-01-20 08:44:00	f
111	\N	38	5	deposit	50000.00	completed	Cash deposit	2026-01-20 12:33:00	f
112	72	15	\N	transfer	12000.00	completed	Payment for goods	2026-01-20 12:59:00	f
113	\N	26	\N	deposit	100000.00	completed	Scholarship	2026-01-20 21:12:00	f
114	\N	42	1	deposit	5000.00	completed	Salary	2026-01-21 12:25:00	f
115	42	\N	\N	withdrawal	10000.00	completed	Card payment	2026-01-21 12:45:00	f
116	\N	35	\N	deposit	50000.00	completed	Scholarship	2026-01-21 19:09:00	f
117	66	1	\N	transfer	8000.00	completed	Utilities	2026-01-22 21:39:00	f
118	49	73	\N	transfer	80000.00	completed	Utilities	2026-01-23 08:18:00	f
119	\N	69	2	deposit	5000.00	completed	Top-up via ATM	2026-01-23 10:57:00	f
120	20	\N	\N	withdrawal	10000.00	completed	ATM withdrawal	2026-01-23 16:33:00	f
121	63	68	\N	transfer	50000.00	completed	Payment for goods	2026-01-23 20:19:00	f
122	\N	27	7	deposit	75000.00	completed	Top-up via ATM	2026-01-24 09:08:00	f
123	55	45	\N	transfer	12000.00	completed	Family support	2026-01-24 20:07:00	f
124	27	11	\N	transfer	80000.00	completed	Transfer to friend	2026-01-25 08:40:00	f
125	\N	12	\N	deposit	5000.00	completed	Salary	2026-01-25 16:51:00	f
126	38	60	\N	transfer	8000.00	completed	Transfer to friend	2026-01-26 09:26:00	f
127	\N	43	1	deposit	20000.00	completed	Salary	2026-01-27 12:30:00	f
128	\N	20	6	deposit	25000.00	completed	Top-up via ATM	2026-01-27 20:35:00	f
129	\N	68	\N	deposit	75000.00	completed	Top-up via ATM	2026-02-01 09:13:00	f
130	58	17	\N	transfer	12000.00	completed	Rent	2026-02-01 16:02:00	f
131	12	42	\N	transfer	50000.00	completed	Transfer to friend	2026-02-01 21:33:00	f
132	41	20	\N	transfer	12000.00	completed	Transfer to friend	2026-02-03 09:53:00	f
133	\N	2	1	deposit	50000.00	completed	Top-up via ATM	2026-02-03 17:25:00	f
134	72	\N	\N	withdrawal	5000.00	completed	ATM withdrawal	2026-02-04 08:35:00	f
135	21	39	\N	transfer	8000.00	completed	Family support	2026-02-04 14:25:00	f
136	29	\N	\N	withdrawal	40000.00	completed	Cash desk	2026-02-05 10:25:00	f
137	54	13	\N	transfer	30000.00	completed	Family support	2026-02-05 17:45:00	f
138	58	69	\N	transfer	5000.00	completed	Family support	2026-02-06 08:13:00	f
139	2	20	\N	transfer	30000.00	completed	Transfer to friend	2026-02-06 18:21:00	f
140	11	30	\N	transfer	8000.00	completed	Transfer to friend	2026-02-07 19:12:00	f
141	\N	15	\N	deposit	20000.00	completed	Top-up via ATM	2026-02-07 19:17:00	f
142	\N	60	\N	deposit	75000.00	completed	Cash deposit	2026-02-07 19:17:00	f
143	46	\N	\N	withdrawal	20000.00	completed	Cash desk	2026-02-08 18:22:00	f
144	\N	27	2	deposit	50000.00	completed	Salary	2026-02-09 21:17:00	f
145	\N	64	6	deposit	5000.00	completed	Salary	2026-02-11 11:06:00	f
146	31	\N	\N	withdrawal	60000.00	completed	Card payment	2026-02-11 14:16:00	f
147	3	\N	\N	withdrawal	20000.00	completed	Card payment	2026-02-11 16:23:00	f
148	2	57	\N	transfer	30000.00	completed	Family support	2026-02-11 21:35:00	f
149	20	61	\N	transfer	30000.00	completed	Rent	2026-02-12 10:25:00	f
150	33	36	\N	transfer	80000.00	completed	Family support	2026-02-12 12:30:00	f
151	26	73	\N	transfer	80000.00	completed	Transfer to friend	2026-02-13 19:19:00	f
152	23	61	\N	transfer	50000.00	completed	Transfer to friend	2026-02-14 10:05:00	f
153	73	\N	\N	withdrawal	3000.00	completed	ATM withdrawal	2026-02-15 16:41:00	f
154	5	\N	\N	withdrawal	3000.00	completed	ATM withdrawal	2026-02-17 13:25:00	f
155	5	\N	\N	withdrawal	60000.00	completed	Cash desk	2026-02-18 08:19:00	f
156	64	75	\N	transfer	12000.00	completed	Rent	2026-02-18 09:16:00	f
157	\N	40	\N	deposit	5000.00	completed	Top-up via ATM	2026-02-18 13:40:00	f
158	57	\N	\N	withdrawal	20000.00	completed	Cash desk	2026-02-18 14:48:00	f
159	\N	34	8	deposit	75000.00	completed	Scholarship	2026-02-18 18:59:00	f
160	68	\N	\N	withdrawal	10000.00	completed	ATM withdrawal	2026-02-20 10:09:00	f
161	13	\N	\N	withdrawal	10000.00	completed	ATM withdrawal	2026-02-20 16:19:00	f
162	51	24	\N	transfer	8000.00	completed	Transfer to friend	2026-02-20 16:33:00	f
163	73	3	\N	transfer	8000.00	completed	Family support	2026-02-21 08:16:00	f
164	\N	31	8	deposit	20000.00	completed	Scholarship	2026-02-21 19:35:00	f
165	\N	11	\N	deposit	25000.00	completed	Cash deposit	2026-02-21 21:22:00	f
166	\N	54	\N	deposit	75000.00	completed	Salary	2026-02-22 08:57:00	f
167	\N	42	1	deposit	150000.00	completed	Top-up via ATM	2026-02-22 12:13:00	f
168	75	36	\N	transfer	80000.00	completed	Transfer to friend	2026-02-22 15:27:00	f
169	26	12	\N	transfer	12000.00	completed	Family support	2026-02-22 18:02:00	f
170	14	\N	\N	withdrawal	3000.00	completed	Cash desk	2026-02-22 18:08:00	f
171	5	\N	\N	withdrawal	20000.00	completed	ATM withdrawal	2026-02-24 12:34:00	f
172	47	24	\N	transfer	2000.00	completed	Utilities	2026-02-24 13:53:00	f
173	40	26	\N	transfer	50000.00	completed	Rent	2026-02-25 10:40:00	f
174	\N	16	14	deposit	20000.00	completed	Salary	2026-02-26 19:52:00	f
175	55	5	\N	transfer	5000.00	completed	Utilities	2026-02-27 08:31:00	f
176	\N	51	2	deposit	100000.00	completed	Scholarship	2026-03-03 11:40:00	f
177	28	\N	\N	withdrawal	15000.00	completed	Card payment	2026-03-03 14:41:00	f
178	\N	43	\N	deposit	75000.00	completed	Scholarship	2026-03-03 14:57:00	f
179	3	50	\N	transfer	2000.00	completed	Utilities	2026-03-03 15:53:00	f
180	\N	77	10	deposit	250000.00	completed	Salary	2026-03-04 08:10:00	f
182	47	\N	\N	withdrawal	20000.00	completed	ATM withdrawal	2026-03-04 17:30:00	f
184	\N	24	\N	deposit	20000.00	completed	Scholarship	2026-03-05 08:47:00	f
185	60	\N	\N	withdrawal	15000.00	completed	Card payment	2026-03-06 09:08:00	f
186	41	33	\N	transfer	20000.00	completed	Rent	2026-03-06 16:12:00	f
187	\N	55	13	deposit	50000.00	completed	Top-up via ATM	2026-03-07 16:16:00	f
188	19	\N	\N	withdrawal	40000.00	completed	Card payment	2026-03-07 17:50:00	f
189	24	75	\N	transfer	30000.00	completed	Utilities	2026-03-08 10:31:00	f
190	\N	7	7	deposit	50000.00	completed	Top-up via ATM	2026-03-08 11:06:00	f
191	3	\N	\N	withdrawal	10000.00	completed	ATM withdrawal	2026-03-10 17:41:00	f
192	20	12	\N	transfer	50000.00	completed	Family support	2026-03-11 14:34:00	f
193	41	20	\N	transfer	8000.00	completed	Family support	2026-03-11 20:41:00	f
194	26	11	\N	transfer	30000.00	completed	Rent	2026-03-11 21:47:00	f
195	35	\N	\N	withdrawal	10000.00	completed	Cash desk	2026-03-15 09:56:00	f
196	66	58	\N	transfer	5000.00	completed	Rent	2026-03-15 14:56:00	f
197	5	61	\N	transfer	8000.00	completed	Utilities	2026-03-16 16:09:00	f
198	17	54	\N	transfer	80000.00	completed	Payment for goods	2026-03-16 18:14:00	f
199	21	71	\N	transfer	50000.00	completed	Rent	2026-03-17 11:11:00	f
200	\N	45	1	deposit	25000.00	completed	Scholarship	2026-03-17 12:37:00	f
201	\N	27	2	deposit	75000.00	completed	Scholarship	2026-03-18 08:01:00	f
202	\N	12	\N	deposit	150000.00	completed	Scholarship	2026-03-18 19:05:00	f
203	66	\N	\N	withdrawal	60000.00	completed	ATM withdrawal	2026-03-19 09:56:00	f
204	\N	3	6	deposit	20000.00	completed	Salary	2026-03-19 11:58:00	f
205	14	40	\N	transfer	30000.00	completed	Utilities	2026-03-19 12:16:00	f
206	\N	24	\N	deposit	100000.00	completed	Scholarship	2026-03-19 19:32:00	f
207	77	35	\N	transfer	2000.00	completed	Payment for goods	2026-03-21 14:12:00	f
208	\N	57	4	deposit	20000.00	completed	Salary	2026-03-22 10:24:00	f
209	\N	17	\N	deposit	100000.00	completed	Salary	2026-03-24 11:44:00	f
210	\N	17	5	deposit	10000.00	completed	Scholarship	2026-03-24 12:26:00	f
211	75	\N	\N	withdrawal	40000.00	completed	Card payment	2026-03-24 14:38:00	f
212	16	14	\N	transfer	12000.00	completed	Rent	2026-03-24 20:40:00	f
213	\N	39	15	deposit	20000.00	completed	Salary	2026-03-25 10:23:00	f
214	\N	46	6	deposit	10000.00	completed	Top-up via ATM	2026-03-25 19:23:00	f
215	17	16	\N	transfer	80000.00	completed	Utilities	2026-03-25 20:29:00	f
216	55	66	\N	transfer	30000.00	completed	Rent	2026-03-25 20:47:00	f
217	11	46	\N	transfer	5000.00	completed	Rent	2026-03-27 19:33:00	f
218	\N	43	6	deposit	250000.00	completed	Cash deposit	2026-04-01 16:08:00	f
219	42	\N	\N	withdrawal	15000.00	completed	ATM withdrawal	2026-04-02 12:33:00	f
220	52	\N	\N	withdrawal	3000.00	completed	Cash desk	2026-04-03 11:42:00	f
221	57	40	\N	transfer	8000.00	completed	Family support	2026-04-04 08:18:00	f
222	41	\N	\N	withdrawal	15000.00	completed	Card payment	2026-04-04 14:42:00	f
223	20	72	\N	transfer	8000.00	completed	Family support	2026-04-04 17:02:00	f
224	77	\N	\N	withdrawal	5000.00	completed	ATM withdrawal	2026-04-04 19:20:00	f
225	26	63	\N	transfer	2000.00	completed	Family support	2026-04-04 20:35:00	f
226	2	\N	\N	withdrawal	5000.00	completed	Cash desk	2026-04-05 09:38:00	f
227	28	31	\N	transfer	50000.00	completed	Transfer to friend	2026-04-05 21:31:00	f
228	11	\N	\N	withdrawal	15000.00	completed	Cash desk	2026-04-06 18:13:00	f
229	\N	7	12	deposit	5000.00	completed	Scholarship	2026-04-07 11:03:00	f
230	63	19	\N	transfer	50000.00	completed	Family support	2026-04-07 15:18:00	f
231	\N	1	6	deposit	250000.00	completed	Cash deposit	2026-04-07 15:43:00	f
233	\N	33	8	deposit	100000.00	completed	Top-up via ATM	2026-04-09 10:02:00	f
234	28	71	\N	transfer	5000.00	completed	Payment for goods	2026-04-09 17:04:00	f
235	60	\N	\N	withdrawal	40000.00	completed	ATM withdrawal	2026-04-09 19:57:00	f
236	38	21	\N	transfer	12000.00	completed	Rent	2026-04-11 12:02:00	f
237	77	\N	\N	withdrawal	3000.00	completed	Card payment	2026-04-11 15:32:00	f
238	7	24	\N	transfer	80000.00	completed	Family support	2026-04-11 15:51:00	f
239	11	\N	\N	withdrawal	5000.00	completed	Cash desk	2026-04-11 21:07:00	f
240	49	5	\N	transfer	30000.00	completed	Utilities	2026-04-12 15:24:00	f
241	75	58	\N	transfer	12000.00	completed	Utilities	2026-04-12 16:35:00	f
242	49	57	\N	transfer	8000.00	completed	Utilities	2026-04-13 11:19:00	f
243	71	\N	\N	withdrawal	15000.00	completed	ATM withdrawal	2026-04-13 11:29:00	f
244	13	64	\N	transfer	2000.00	completed	Transfer to friend	2026-04-13 13:24:00	f
245	43	\N	\N	withdrawal	10000.00	completed	ATM withdrawal	2026-04-13 18:39:00	f
246	\N	42	6	deposit	25000.00	completed	Cash deposit	2026-04-14 16:54:00	f
247	28	41	\N	transfer	80000.00	completed	Rent	2026-04-15 12:06:00	f
248	16	68	\N	transfer	50000.00	completed	Payment for goods	2026-04-15 15:24:00	f
249	9	20	\N	transfer	2000.00	completed	Family support	2026-04-15 17:58:00	f
250	14	\N	\N	withdrawal	60000.00	completed	Cash desk	2026-04-16 11:23:00	f
251	\N	29	2	deposit	25000.00	completed	Salary	2026-04-16 13:46:00	f
252	49	\N	\N	withdrawal	3000.00	completed	Card payment	2026-04-18 18:15:00	f
253	28	\N	\N	withdrawal	40000.00	completed	Card payment	2026-04-19 12:10:00	f
254	\N	50	\N	deposit	10000.00	completed	Scholarship	2026-04-19 12:59:00	f
255	77	\N	\N	withdrawal	5000.00	completed	Card payment	2026-04-21 15:38:00	f
256	34	\N	\N	withdrawal	20000.00	completed	Card payment	2026-04-22 08:17:00	f
257	36	47	\N	transfer	50000.00	completed	Transfer to friend	2026-04-23 20:21:00	f
258	\N	24	11	deposit	75000.00	completed	Scholarship	2026-04-24 21:39:00	f
259	66	63	\N	transfer	12000.00	completed	Payment for goods	2026-04-25 18:03:00	f
260	68	55	\N	transfer	30000.00	completed	Payment for goods	2026-04-27 11:44:00	f
261	60	31	\N	transfer	30000.00	completed	Family support	2026-04-27 12:38:00	f
262	40	55	\N	transfer	8000.00	completed	Transfer to friend	2026-04-27 13:59:00	f
263	\N	35	8	deposit	100000.00	completed	Cash deposit	2026-04-27 14:35:00	f
264	33	43	\N	transfer	8000.00	completed	Payment for goods	2026-04-27 19:26:00	f
265	30	39	\N	transfer	20000.00	completed	Rent	2026-04-27 20:04:00	f
266	15	\N	\N	withdrawal	40000.00	completed	ATM withdrawal	2026-04-28 11:12:00	f
267	51	63	\N	transfer	80000.00	completed	Payment for goods	2026-04-28 18:40:00	f
268	24	19	\N	transfer	8000.00	completed	Family support	2026-04-28 20:09:00	f
269	\N	34	\N	deposit	25000.00	completed	Scholarship	2026-04-28 21:20:00	f
270	\N	26	\N	deposit	20000.00	completed	Scholarship	2026-05-01 10:21:00	f
271	57	\N	\N	withdrawal	5000.00	completed	Cash desk	2026-05-01 21:39:00	f
272	73	\N	\N	withdrawal	10000.00	completed	Card payment	2026-05-02 10:51:00	f
273	29	30	\N	transfer	12000.00	completed	Payment for goods	2026-05-03 13:06:00	f
274	27	24	\N	transfer	8000.00	completed	Utilities	2026-05-04 14:33:00	f
275	33	\N	\N	withdrawal	3000.00	completed	Card payment	2026-05-04 16:33:00	f
276	28	\N	\N	withdrawal	20000.00	completed	Cash desk	2026-05-05 13:27:00	f
277	15	33	\N	transfer	30000.00	completed	Rent	2026-05-05 20:23:00	f
279	73	63	\N	transfer	20000.00	completed	Payment for goods	2026-05-06 09:35:00	f
280	13	\N	\N	withdrawal	10000.00	completed	Cash desk	2026-05-06 11:41:00	f
281	68	\N	\N	withdrawal	20000.00	completed	Cash desk	2026-05-07 11:00:00	f
282	26	24	\N	transfer	5000.00	completed	Rent	2026-05-07 15:07:00	f
283	\N	9	\N	deposit	5000.00	completed	Salary	2026-05-08 13:05:00	f
284	58	\N	\N	withdrawal	5000.00	completed	Card payment	2026-05-09 08:26:00	f
285	3	27	\N	transfer	30000.00	completed	Utilities	2026-05-09 15:37:00	f
286	36	20	\N	transfer	80000.00	completed	Family support	2026-05-09 15:38:00	f
287	\N	34	8	deposit	75000.00	completed	Cash deposit	2026-05-09 18:52:00	f
288	39	38	\N	transfer	30000.00	completed	Utilities	2026-05-11 16:02:00	f
289	35	\N	\N	withdrawal	15000.00	completed	Cash desk	2026-05-11 19:43:00	f
291	\N	41	\N	deposit	20000.00	completed	Salary	2026-05-12 13:24:00	f
292	3	\N	\N	withdrawal	5000.00	completed	Cash desk	2026-05-12 19:26:00	f
293	43	39	\N	transfer	2000.00	completed	Rent	2026-05-12 21:31:00	f
294	26	33	\N	transfer	30000.00	completed	Payment for goods	2026-05-14 17:48:00	f
295	72	36	\N	transfer	20000.00	completed	Transfer to friend	2026-05-16 08:33:00	f
296	\N	26	\N	deposit	25000.00	completed	Top-up via ATM	2026-05-17 12:16:00	f
297	\N	57	\N	deposit	10000.00	completed	Scholarship	2026-05-17 13:03:00	f
298	\N	43	1	deposit	100000.00	completed	Cash deposit	2026-05-17 13:56:00	f
299	\N	16	\N	deposit	150000.00	completed	Salary	2026-05-17 20:05:00	f
300	\N	57	\N	deposit	150000.00	completed	Top-up via ATM	2026-05-18 16:24:00	f
301	17	\N	\N	withdrawal	10000.00	completed	Cash desk	2026-05-18 17:49:00	f
302	11	75	\N	transfer	50000.00	completed	Payment for goods	2026-05-19 09:01:00	f
303	39	40	\N	transfer	8000.00	completed	Family support	2026-05-19 18:43:00	f
304	29	43	\N	transfer	50000.00	completed	Transfer to friend	2026-05-19 19:43:00	f
305	\N	35	3	deposit	25000.00	completed	Cash deposit	2026-05-20 10:59:00	f
306	40	75	\N	transfer	20000.00	completed	Utilities	2026-05-20 20:56:00	f
307	54	\N	\N	withdrawal	5000.00	completed	Card payment	2026-05-21 20:38:00	f
308	2	\N	\N	withdrawal	3000.00	completed	Card payment	2026-05-22 16:24:00	f
309	\N	46	\N	deposit	100000.00	completed	Salary	2026-05-24 08:04:00	f
310	\N	66	\N	deposit	250000.00	completed	Scholarship	2026-05-24 12:36:00	f
311	28	55	\N	transfer	2000.00	completed	Transfer to friend	2026-05-24 15:26:00	f
312	33	\N	\N	withdrawal	10000.00	completed	Card payment	2026-05-24 18:28:00	f
313	10	\N	\N	withdrawal	3000.00	completed	Cash desk	2026-05-25 16:26:00	f
314	69	2	\N	transfer	2000.00	completed	Transfer to friend	2026-05-27 14:21:00	f
315	58	\N	\N	withdrawal	5000.00	completed	ATM withdrawal	2026-05-27 18:12:00	f
316	23	75	\N	transfer	2000.00	completed	Utilities	2026-05-28 16:20:00	f
317	\N	5	12	deposit	20000.00	completed	Top-up via ATM	2026-06-01 11:12:00	f
318	73	54	\N	transfer	80000.00	completed	Rent	2026-06-01 11:36:00	f
319	38	\N	\N	withdrawal	10000.00	completed	ATM withdrawal	2026-06-01 19:08:00	f
320	51	13	\N	transfer	8000.00	completed	Utilities	2026-06-02 11:58:00	f
321	24	16	\N	transfer	50000.00	completed	Utilities	2026-06-02 11:58:00	f
322	\N	12	\N	deposit	100000.00	completed	Cash deposit	2026-06-02 18:32:00	f
323	33	58	\N	transfer	2000.00	completed	Payment for goods	2026-06-03 17:23:00	f
324	30	\N	\N	withdrawal	3000.00	completed	Cash desk	2026-06-03 21:00:00	f
325	52	21	\N	transfer	2000.00	completed	Family support	2026-06-03 21:14:00	f
326	13	17	\N	transfer	50000.00	completed	Family support	2026-06-04 14:51:00	f
327	\N	57	9	deposit	100000.00	completed	Salary	2026-06-04 15:09:00	f
328	47	69	\N	transfer	8000.00	completed	Utilities	2026-06-05 13:15:00	f
329	\N	13	\N	deposit	150000.00	completed	Salary	2026-06-05 19:23:00	f
330	9	72	\N	transfer	12000.00	completed	Utilities	2026-06-06 09:18:00	f
331	\N	38	15	deposit	150000.00	completed	Scholarship	2026-06-06 15:38:00	f
332	17	43	\N	transfer	12000.00	completed	Transfer to friend	2026-06-06 19:10:00	f
333	12	58	\N	transfer	80000.00	completed	Utilities	2026-06-06 19:50:00	f
334	\N	39	\N	deposit	20000.00	completed	Salary	2026-06-06 21:41:00	f
335	\N	61	\N	deposit	5000.00	completed	Top-up via ATM	2026-06-07 17:18:00	f
336	51	\N	\N	withdrawal	40000.00	completed	Card payment	2026-06-08 11:41:00	f
337	21	\N	\N	withdrawal	3000.00	completed	ATM withdrawal	2026-06-08 12:58:00	f
338	42	17	\N	transfer	30000.00	completed	Rent	2026-06-09 19:29:00	f
339	\N	34	8	deposit	5000.00	completed	Top-up via ATM	2026-06-09 20:41:00	f
340	51	36	\N	transfer	5000.00	completed	Transfer to friend	2026-06-10 10:24:00	f
341	\N	57	9	deposit	20000.00	completed	Salary	2026-06-12 09:10:00	f
342	5	\N	\N	withdrawal	15000.00	completed	Card payment	2026-06-12 19:06:00	f
343	\N	5	\N	deposit	150000.00	completed	Top-up via ATM	2026-06-12 19:16:00	f
344	12	\N	\N	withdrawal	3000.00	completed	ATM withdrawal	2026-06-13 08:22:00	f
345	64	\N	\N	withdrawal	5000.00	completed	ATM withdrawal	2026-06-13 15:52:00	f
346	43	54	\N	transfer	20000.00	completed	Rent	2026-06-13 18:39:00	f
347	12	36	\N	transfer	30000.00	completed	Rent	2026-06-15 14:04:00	f
348	23	50	\N	transfer	50000.00	completed	Utilities	2026-06-16 14:03:00	f
349	\N	51	\N	deposit	5000.00	completed	Cash deposit	2026-06-16 15:40:00	f
350	23	\N	\N	withdrawal	3000.00	completed	Card payment	2026-06-16 21:58:00	f
351	\N	51	\N	deposit	25000.00	completed	Salary	2026-06-17 11:26:00	f
352	75	\N	\N	withdrawal	3000.00	completed	Cash desk	2026-06-17 18:48:00	f
353	26	\N	\N	withdrawal	10000.00	completed	Card payment	2026-06-17 19:31:00	f
354	10	\N	\N	withdrawal	5000.00	completed	ATM withdrawal	2026-06-18 08:49:00	f
355	10	\N	\N	withdrawal	40000.00	completed	Cash desk	2026-06-18 17:50:00	f
356	14	\N	\N	withdrawal	3000.00	completed	ATM withdrawal	2026-06-19 10:56:00	f
357	40	46	\N	transfer	5000.00	completed	Family support	2026-06-19 14:05:00	f
358	\N	52	\N	deposit	25000.00	completed	Salary	2026-06-19 19:15:00	f
359	\N	29	2	deposit	75000.00	completed	Top-up via ATM	2026-06-20 09:58:00	f
360	27	\N	\N	withdrawal	60000.00	completed	ATM withdrawal	2026-06-20 12:05:00	f
361	43	\N	\N	withdrawal	20000.00	completed	Card payment	2026-06-20 13:41:00	f
362	\N	26	2	deposit	250000.00	completed	Top-up via ATM	2026-06-20 21:37:00	f
363	42	\N	\N	withdrawal	20000.00	completed	Cash desk	2026-06-21 09:34:00	f
364	38	45	\N	transfer	2000.00	completed	Rent	2026-06-21 20:36:00	f
365	\N	51	12	deposit	75000.00	completed	Cash deposit	2026-06-22 09:07:00	f
366	50	\N	\N	withdrawal	10000.00	completed	Cash desk	2026-06-22 14:44:00	f
367	\N	19	\N	deposit	150000.00	completed	Scholarship	2026-06-24 19:01:00	f
368	40	\N	\N	withdrawal	5000.00	completed	ATM withdrawal	2026-06-25 16:56:00	f
369	34	\N	\N	withdrawal	10000.00	completed	ATM withdrawal	2026-06-26 13:01:00	f
370	\N	69	2	deposit	50000.00	completed	Scholarship	2026-06-26 18:08:00	f
371	3	15	\N	transfer	5000.00	completed	Rent	2026-06-26 21:01:00	f
372	77	47	\N	transfer	80000.00	failed	Insufficient funds	2026-06-27 16:09:00	f
373	61	46	\N	transfer	12000.00	completed	Family support	2026-07-01 13:04:00	f
374	58	15	\N	transfer	8000.00	completed	Payment for goods	2026-07-01 15:35:00	f
375	\N	66	\N	deposit	10000.00	completed	Scholarship	2026-07-01 20:44:00	f
376	61	15	\N	transfer	2000.00	completed	Family support	2026-07-02 10:15:00	f
377	57	\N	\N	withdrawal	20000.00	completed	Card payment	2026-07-02 13:56:00	f
378	69	16	\N	transfer	12000.00	completed	Payment for goods	2026-07-02 20:57:00	f
379	\N	30	7	deposit	100000.00	completed	Scholarship	2026-07-03 08:45:00	f
380	64	69	\N	transfer	80000.00	completed	Family support	2026-07-03 20:09:00	f
381	51	29	\N	transfer	2000.00	completed	Payment for goods	2026-07-04 12:37:00	f
382	\N	14	8	deposit	25000.00	completed	Top-up via ATM	2026-07-05 08:25:00	f
383	\N	26	\N	deposit	50000.00	completed	Top-up via ATM	2026-07-06 08:20:00	f
384	\N	24	\N	deposit	25000.00	completed	Scholarship	2026-07-06 13:22:00	f
385	27	\N	\N	withdrawal	20000.00	completed	ATM withdrawal	2026-07-06 13:24:00	f
386	\N	63	6	deposit	20000.00	completed	Salary	2026-07-06 19:03:00	f
387	1	34	\N	transfer	8000.00	completed	Family support	2026-07-06 21:11:00	f
388	3	\N	\N	withdrawal	60000.00	completed	ATM withdrawal	2026-07-07 14:46:00	f
389	23	31	\N	transfer	5000.00	completed	Utilities	2026-07-07 17:17:00	f
390	31	50	\N	transfer	5000.00	completed	Transfer to friend	2026-07-07 17:30:00	f
391	\N	35	8	deposit	10000.00	completed	Scholarship	2026-07-08 12:03:00	f
392	42	\N	\N	withdrawal	60000.00	completed	ATM withdrawal	2026-07-08 13:01:00	f
393	35	\N	\N	withdrawal	10000.00	completed	ATM withdrawal	2026-07-08 16:58:00	f
394	33	55	\N	transfer	30000.00	completed	Utilities	2026-07-08 17:14:00	f
395	61	57	\N	transfer	5000.00	completed	Utilities	2026-07-09 13:15:00	f
396	15	77	\N	transfer	12000.00	completed	Utilities	2026-07-09 19:15:00	f
397	1	\N	\N	withdrawal	10000.00	completed	Card payment	2026-07-09 19:32:00	f
398	\N	66	11	deposit	10000.00	completed	Top-up via ATM	2026-07-09 21:16:00	f
399	40	10	\N	transfer	8000.00	completed	Payment for goods	2026-07-09 21:22:00	f
400	40	47	\N	transfer	50000.00	completed	Family support	2026-07-09 21:41:00	f
401	45	58	\N	transfer	20000.00	completed	Transfer to friend	2026-07-10 13:22:00	f
402	\N	54	\N	deposit	75000.00	completed	Top-up via ATM	2026-07-11 09:43:00	f
403	72	\N	\N	withdrawal	10000.00	completed	Card payment	2026-07-11 09:56:00	f
404	3	36	\N	transfer	80000.00	completed	Rent	2026-07-11 11:30:00	f
405	11	51	\N	transfer	50000.00	completed	Rent	2026-07-11 11:35:00	f
406	\N	13	8	deposit	150000.00	completed	Salary	2026-07-11 12:43:00	f
407	55	\N	\N	withdrawal	40000.00	completed	Cash desk	2026-07-12 09:47:00	f
408	66	\N	\N	withdrawal	3000.00	completed	Cash desk	2026-07-12 11:06:00	f
409	41	23	\N	transfer	80000.00	completed	Transfer to friend	2026-07-12 14:33:00	f
410	\N	39	15	deposit	20000.00	completed	Salary	2026-07-12 17:54:00	f
411	69	\N	\N	withdrawal	5000.00	completed	ATM withdrawal	2026-07-12 18:51:00	f
412	\N	14	3	deposit	10000.00	completed	Scholarship	2026-07-12 21:48:00	f
413	\N	58	4	deposit	50000.00	completed	Scholarship	2026-07-13 08:18:00	f
414	49	2	\N	transfer	80000.00	failed	Insufficient funds	2026-07-13 18:06:00	f
415	3	\N	\N	withdrawal	5000.00	completed	Card payment	2026-07-13 21:58:00	f
416	60	11	\N	transfer	2000.00	completed	Transfer to friend	2026-07-14 13:41:00	f
417	61	\N	\N	withdrawal	60000.00	completed	Cash desk	2026-07-14 14:00:00	f
418	69	\N	\N	withdrawal	60000.00	completed	ATM withdrawal	2026-07-14 16:21:00	f
419	\N	31	\N	deposit	250000.00	completed	Top-up via ATM	2026-07-15 11:53:00	f
420	\N	3	1	deposit	5000.00	completed	Scholarship	2026-07-15 13:12:00	f
421	\N	17	\N	deposit	20000.00	completed	Scholarship	2026-07-16 19:25:00	f
422	20	\N	\N	withdrawal	10000.00	completed	ATM withdrawal	2026-07-17 10:14:00	f
423	66	9	\N	transfer	20000.00	completed	Family support	2026-07-18 12:02:00	f
424	\N	34	13	deposit	250000.00	completed	Top-up via ATM	2026-07-18 12:53:00	f
425	31	38	\N	transfer	80000.00	completed	Rent	2026-07-19 08:34:00	f
426	\N	63	\N	deposit	50000.00	completed	Scholarship	2026-07-19 18:17:00	f
427	\N	42	\N	deposit	20000.00	completed	Scholarship	2026-07-19 20:12:00	f
428	9	\N	\N	withdrawal	15000.00	completed	ATM withdrawal	2026-07-20 09:14:00	f
429	20	\N	\N	withdrawal	3000.00	completed	ATM withdrawal	2026-07-21 09:26:00	f
430	23	17	\N	transfer	8000.00	completed	Utilities	2026-07-21 18:09:00	f
431	\N	49	12	deposit	20000.00	completed	Scholarship	2026-07-22 08:41:00	f
432	11	\N	\N	withdrawal	15000.00	completed	Card payment	2026-07-22 20:59:00	f
433	3	40	\N	transfer	12000.00	completed	Transfer to friend	2026-07-23 11:29:00	f
434	30	\N	\N	withdrawal	10000.00	completed	Cash desk	2026-07-24 14:23:00	f
435	75	\N	\N	withdrawal	40000.00	completed	Cash desk	2026-07-25 09:11:00	f
436	34	33	\N	transfer	5000.00	completed	Transfer to friend	2026-07-25 09:57:00	f
437	15	40	\N	transfer	5000.00	completed	Payment for goods	2026-07-25 12:03:00	f
438	20	\N	\N	withdrawal	15000.00	completed	Cash desk	2026-07-25 19:34:00	f
439	26	52	\N	transfer	80000.00	completed	Payment for goods	2026-07-27 21:53:00	f
440	35	16	\N	transfer	8000.00	completed	Rent	2026-07-28 21:05:00	f
441	57	68	\N	transfer	20000.00	completed	Transfer to friend	2026-08-01 10:53:00	f
442	14	\N	\N	withdrawal	15000.00	completed	Cash desk	2026-08-02 12:31:00	f
443	60	\N	\N	withdrawal	15000.00	completed	Cash desk	2026-08-03 08:01:00	f
444	\N	54	3	deposit	5000.00	completed	Top-up via ATM	2026-08-03 19:59:00	f
445	\N	36	4	deposit	150000.00	completed	Cash deposit	2026-08-04 08:06:00	f
446	\N	20	1	deposit	150000.00	completed	Cash deposit	2026-08-04 09:22:00	f
447	47	50	\N	transfer	5000.00	completed	Utilities	2026-08-04 10:52:00	f
448	69	27	\N	transfer	20000.00	completed	Transfer to friend	2026-08-05 13:25:00	f
449	5	30	\N	transfer	20000.00	completed	Payment for goods	2026-08-05 20:04:00	f
450	29	51	\N	transfer	2000.00	completed	Transfer to friend	2026-08-06 10:19:00	f
451	77	75	\N	transfer	80000.00	failed	Insufficient funds	2026-08-06 17:51:00	f
452	50	\N	\N	withdrawal	40000.00	completed	ATM withdrawal	2026-08-07 09:03:00	f
453	9	24	\N	transfer	30000.00	completed	Family support	2026-08-07 10:44:00	f
454	9	\N	\N	withdrawal	20000.00	completed	ATM withdrawal	2026-08-07 13:16:00	f
455	58	9	\N	transfer	5000.00	completed	Transfer to friend	2026-08-08 19:58:00	f
456	23	\N	\N	withdrawal	20000.00	completed	Card payment	2026-08-09 20:30:00	f
457	68	\N	\N	withdrawal	5000.00	completed	Cash desk	2026-08-09 21:07:00	f
458	64	\N	\N	withdrawal	40000.00	completed	ATM withdrawal	2026-08-09 21:56:00	f
459	\N	27	\N	deposit	250000.00	completed	Salary	2026-08-10 08:23:00	f
460	\N	5	7	deposit	10000.00	completed	Cash deposit	2026-08-10 08:23:00	f
461	77	28	\N	transfer	2000.00	completed	Family support	2026-08-11 10:39:00	f
462	10	17	\N	transfer	30000.00	completed	Utilities	2026-08-11 14:14:00	f
463	16	\N	\N	withdrawal	10000.00	completed	Card payment	2026-08-11 21:23:00	f
464	41	\N	\N	withdrawal	40000.00	completed	ATM withdrawal	2026-08-11 21:48:00	f
465	43	9	\N	transfer	2000.00	completed	Family support	2026-08-12 20:25:00	f
466	20	\N	\N	withdrawal	15000.00	completed	Cash desk	2026-08-12 21:51:00	f
467	49	14	\N	transfer	5000.00	completed	Payment for goods	2026-08-13 20:10:00	f
468	\N	5	7	deposit	150000.00	completed	Top-up via ATM	2026-08-14 10:30:00	f
469	42	\N	\N	withdrawal	15000.00	completed	ATM withdrawal	2026-08-14 12:02:00	f
470	\N	42	1	deposit	25000.00	completed	Cash deposit	2026-08-14 12:11:00	f
471	\N	12	8	deposit	5000.00	completed	Cash deposit	2026-08-14 12:15:00	f
472	12	19	\N	transfer	30000.00	completed	Family support	2026-08-15 10:53:00	f
473	33	\N	\N	withdrawal	60000.00	completed	Card payment	2026-08-15 11:25:00	f
474	3	73	\N	transfer	20000.00	completed	Transfer to friend	2026-08-15 21:29:00	f
475	\N	64	\N	deposit	5000.00	completed	Top-up via ATM	2026-08-16 08:33:00	f
476	21	\N	\N	withdrawal	5000.00	completed	ATM withdrawal	2026-08-16 11:51:00	f
477	2	\N	\N	withdrawal	15000.00	completed	Card payment	2026-08-16 15:32:00	f
478	\N	36	\N	deposit	75000.00	completed	Salary	2026-08-17 08:22:00	f
479	75	16	\N	transfer	80000.00	completed	Transfer to friend	2026-08-17 09:47:00	f
480	11	\N	\N	withdrawal	60000.00	completed	ATM withdrawal	2026-08-17 10:33:00	f
481	33	69	\N	transfer	5000.00	completed	Family support	2026-08-18 10:29:00	f
482	40	\N	\N	withdrawal	10000.00	completed	Card payment	2026-08-18 16:17:00	f
483	28	26	\N	transfer	50000.00	completed	Transfer to friend	2026-08-18 20:25:00	f
484	1	33	\N	transfer	30000.00	completed	Utilities	2026-08-19 14:22:00	f
485	\N	54	13	deposit	150000.00	completed	Top-up via ATM	2026-08-19 14:49:00	f
486	16	15	\N	transfer	8000.00	completed	Family support	2026-08-19 16:39:00	f
487	\N	21	\N	deposit	50000.00	completed	Scholarship	2026-08-20 14:18:00	f
488	10	75	\N	transfer	50000.00	completed	Family support	2026-08-20 14:43:00	f
489	15	\N	\N	withdrawal	20000.00	completed	ATM withdrawal	2026-08-21 09:44:00	f
490	3	73	\N	transfer	50000.00	completed	Transfer to friend	2026-08-21 11:25:00	f
491	49	11	\N	transfer	8000.00	completed	Rent	2026-08-21 11:29:00	f
492	\N	13	\N	deposit	5000.00	completed	Top-up via ATM	2026-08-23 10:46:00	f
493	\N	17	10	deposit	25000.00	completed	Cash deposit	2026-08-23 16:28:00	f
494	\N	19	\N	deposit	10000.00	completed	Salary	2026-08-24 09:16:00	f
495	77	40	\N	transfer	80000.00	completed	Utilities	2026-08-24 10:32:00	f
496	9	20	\N	transfer	8000.00	completed	Transfer to friend	2026-08-24 14:15:00	f
497	16	40	\N	transfer	8000.00	completed	Family support	2026-08-24 14:46:00	f
498	64	40	\N	transfer	20000.00	completed	Utilities	2026-08-24 17:36:00	f
499	5	\N	\N	withdrawal	40000.00	completed	Card payment	2026-08-25 08:12:00	f
500	13	43	\N	transfer	20000.00	completed	Utilities	2026-08-26 14:39:00	f
501	75	43	\N	transfer	30000.00	completed	Family support	2026-08-27 19:34:00	f
502	30	34	\N	transfer	12000.00	completed	Rent	2026-08-27 21:20:00	f
503	\N	34	\N	deposit	150000.00	completed	Salary	2026-08-28 14:12:00	f
504	49	\N	\N	withdrawal	10000.00	completed	Card payment	2026-08-28 16:33:00	f
505	55	51	\N	transfer	30000.00	completed	Transfer to friend	2026-09-01 20:56:00	f
506	5	\N	\N	withdrawal	15000.00	completed	Cash desk	2026-09-02 12:30:00	f
507	\N	5	\N	deposit	50000.00	completed	Cash deposit	2026-09-02 15:00:00	f
508	61	35	\N	transfer	30000.00	completed	Rent	2026-09-02 19:08:00	f
509	\N	19	1	deposit	250000.00	completed	Top-up via ATM	2026-09-03 18:36:00	f
510	55	54	\N	transfer	12000.00	completed	Family support	2026-09-03 19:15:00	f
511	30	\N	\N	withdrawal	3000.00	completed	ATM withdrawal	2026-09-04 09:50:00	f
512	61	77	\N	transfer	20000.00	completed	Utilities	2026-09-05 16:42:00	f
513	35	\N	\N	withdrawal	5000.00	completed	Cash desk	2026-09-06 08:28:00	f
514	66	\N	\N	withdrawal	15000.00	failed	Insufficient funds	2026-09-07 08:52:00	f
515	75	55	\N	transfer	50000.00	completed	Family support	2026-09-07 21:46:00	f
516	5	\N	\N	withdrawal	5000.00	completed	ATM withdrawal	2026-09-09 09:45:00	f
517	\N	54	\N	deposit	10000.00	completed	Scholarship	2026-09-10 12:44:00	f
518	\N	14	8	deposit	75000.00	completed	Cash deposit	2026-09-10 15:44:00	f
519	57	\N	\N	withdrawal	60000.00	completed	ATM withdrawal	2026-09-11 12:29:00	f
520	64	58	\N	transfer	8000.00	completed	Payment for goods	2026-09-11 17:40:00	f
521	27	57	\N	transfer	2000.00	completed	Payment for goods	2026-09-11 21:31:00	f
522	21	17	\N	transfer	2000.00	completed	Rent	2026-09-12 08:21:00	f
523	33	\N	\N	withdrawal	5000.00	completed	ATM withdrawal	2026-09-12 11:33:00	f
524	\N	30	\N	deposit	150000.00	completed	Salary	2026-09-14 20:47:00	f
525	31	\N	\N	withdrawal	60000.00	completed	Cash desk	2026-09-15 17:28:00	f
526	54	12	\N	transfer	5000.00	completed	Rent	2026-09-17 13:46:00	f
527	55	\N	\N	withdrawal	60000.00	completed	ATM withdrawal	2026-09-17 14:17:00	f
528	33	7	\N	transfer	80000.00	completed	Payment for goods	2026-09-18 10:38:00	f
529	\N	72	\N	deposit	50000.00	completed	Top-up via ATM	2026-09-19 13:38:00	f
530	57	68	\N	transfer	5000.00	completed	Rent	2026-09-19 16:49:00	f
531	\N	61	\N	deposit	75000.00	completed	Top-up via ATM	2026-09-20 21:57:00	f
532	\N	77	15	deposit	50000.00	completed	Cash deposit	2026-09-22 19:25:00	f
533	\N	21	\N	deposit	75000.00	completed	Top-up via ATM	2026-09-22 19:52:00	f
534	77	\N	\N	withdrawal	3000.00	completed	ATM withdrawal	2026-09-23 10:33:00	f
535	47	\N	\N	withdrawal	3000.00	completed	Cash desk	2026-09-23 15:36:00	f
536	54	\N	\N	withdrawal	40000.00	completed	Cash desk	2026-09-24 18:07:00	f
537	41	39	\N	transfer	5000.00	completed	Transfer to friend	2026-09-25 10:38:00	f
538	5	\N	\N	withdrawal	5000.00	completed	Cash desk	2026-09-26 15:12:00	f
539	54	17	\N	transfer	80000.00	completed	Payment for goods	2026-09-26 16:56:00	f
540	60	61	\N	transfer	2000.00	completed	Rent	2026-09-26 19:44:00	f
541	73	75	\N	transfer	80000.00	completed	Utilities	2026-09-27 21:12:00	f
542	\N	27	7	deposit	10000.00	completed	Top-up via ATM	2026-09-27 21:49:00	f
543	61	39	\N	transfer	12000.00	completed	Rent	2026-09-28 08:04:00	f
544	1	9	\N	transfer	80000.00	completed	Rent	2026-09-28 08:19:00	f
545	55	10	\N	transfer	2000.00	completed	Payment for goods	2026-09-28 14:42:00	f
546	\N	61	\N	deposit	150000.00	completed	Cash deposit	2026-10-01 08:21:00	f
547	\N	38	15	deposit	5000.00	completed	Salary	2026-10-01 13:26:00	f
548	\N	71	\N	deposit	150000.00	completed	Top-up via ATM	2026-10-01 16:45:00	f
549	39	\N	\N	withdrawal	15000.00	completed	ATM withdrawal	2026-10-03 20:20:00	f
550	\N	42	\N	deposit	75000.00	completed	Top-up via ATM	2026-10-03 20:38:00	f
551	21	\N	\N	withdrawal	60000.00	completed	Card payment	2026-10-03 20:49:00	f
552	\N	5	\N	deposit	150000.00	completed	Top-up via ATM	2026-10-04 16:02:00	f
553	66	\N	\N	withdrawal	60000.00	failed	Insufficient funds	2026-10-05 09:00:00	f
554	3	71	\N	transfer	50000.00	completed	Utilities	2026-10-05 09:31:00	f
555	\N	71	\N	deposit	10000.00	completed	Cash deposit	2026-10-05 19:26:00	f
556	57	\N	\N	withdrawal	3000.00	completed	ATM withdrawal	2026-10-06 08:07:00	f
557	21	\N	\N	withdrawal	60000.00	completed	Card payment	2026-10-07 20:54:00	f
558	47	26	\N	transfer	5000.00	completed	Family support	2026-10-08 08:16:00	f
559	\N	45	\N	deposit	250000.00	completed	Scholarship	2026-10-08 09:49:00	f
560	\N	39	10	deposit	150000.00	completed	Top-up via ATM	2026-10-09 10:46:00	f
561	73	24	\N	transfer	12000.00	completed	Transfer to friend	2026-10-09 12:55:00	f
562	13	2	\N	transfer	8000.00	completed	Utilities	2026-10-09 19:57:00	f
563	\N	47	2	deposit	250000.00	completed	Cash deposit	2026-10-10 19:45:00	f
564	\N	47	\N	deposit	25000.00	completed	Top-up via ATM	2026-10-11 10:14:00	f
565	31	\N	\N	withdrawal	10000.00	completed	Cash desk	2026-10-11 13:23:00	f
566	15	41	\N	transfer	8000.00	completed	Utilities	2026-10-12 09:51:00	f
567	16	73	\N	transfer	8000.00	completed	Payment for goods	2026-10-12 17:40:00	f
568	\N	30	\N	deposit	150000.00	completed	Top-up via ATM	2026-10-13 12:06:00	f
569	11	\N	\N	withdrawal	20000.00	completed	ATM withdrawal	2026-10-14 13:07:00	f
570	9	77	\N	transfer	30000.00	completed	Payment for goods	2026-10-14 16:16:00	f
571	43	5	\N	transfer	50000.00	completed	Utilities	2026-10-15 19:57:00	f
572	\N	58	14	deposit	50000.00	completed	Scholarship	2026-10-15 21:23:00	f
573	46	\N	\N	withdrawal	40000.00	completed	Card payment	2026-10-17 09:21:00	f
574	\N	71	\N	deposit	20000.00	completed	Cash deposit	2026-10-17 13:03:00	f
575	61	\N	\N	withdrawal	3000.00	completed	ATM withdrawal	2026-10-17 16:27:00	f
576	\N	3	\N	deposit	20000.00	completed	Top-up via ATM	2026-10-20 08:45:00	f
577	16	3	\N	transfer	30000.00	completed	Family support	2026-10-20 10:31:00	f
578	61	\N	\N	withdrawal	60000.00	completed	Cash desk	2026-10-20 17:32:00	f
579	11	\N	\N	withdrawal	5000.00	completed	Card payment	2026-10-20 20:16:00	f
580	\N	34	\N	deposit	250000.00	completed	Top-up via ATM	2026-10-22 20:09:00	f
581	\N	63	11	deposit	10000.00	completed	Top-up via ATM	2026-10-23 11:23:00	f
582	\N	75	\N	deposit	150000.00	completed	Top-up via ATM	2026-10-23 12:01:00	f
583	77	15	\N	transfer	2000.00	completed	Rent	2026-10-23 14:42:00	f
584	49	10	\N	transfer	5000.00	completed	Family support	2026-10-24 17:48:00	f
585	20	14	\N	transfer	2000.00	completed	Family support	2026-10-24 19:04:00	f
586	5	64	\N	transfer	30000.00	completed	Family support	2026-10-25 09:32:00	f
587	\N	27	7	deposit	50000.00	completed	Salary	2026-10-25 10:48:00	f
588	75	16	\N	transfer	30000.00	completed	Utilities	2026-10-25 14:50:00	f
589	24	\N	\N	withdrawal	10000.00	completed	Card payment	2026-10-25 20:55:00	f
590	\N	43	6	deposit	150000.00	completed	Top-up via ATM	2026-10-26 18:28:00	f
591	\N	14	8	deposit	50000.00	completed	Top-up via ATM	2026-10-26 19:41:00	f
592	\N	68	\N	deposit	250000.00	completed	Cash deposit	2026-10-27 09:52:00	f
593	23	58	\N	transfer	30000.00	completed	Rent	2026-10-27 10:08:00	f
594	36	34	\N	transfer	80000.00	completed	Utilities	2026-10-27 12:16:00	f
595	73	46	\N	transfer	80000.00	completed	Payment for goods	2026-10-27 18:03:00	f
596	13	\N	\N	withdrawal	3000.00	completed	Card payment	2026-11-01 13:45:00	f
597	16	30	\N	transfer	20000.00	completed	Rent	2026-11-01 15:44:00	f
598	30	11	\N	transfer	5000.00	completed	Transfer to friend	2026-11-02 15:08:00	f
599	50	14	\N	transfer	5000.00	completed	Payment for goods	2026-11-02 21:40:00	f
600	52	23	\N	transfer	50000.00	completed	Rent	2026-11-03 17:31:00	f
601	38	\N	\N	withdrawal	60000.00	completed	ATM withdrawal	2026-11-03 19:14:00	f
602	51	\N	\N	withdrawal	20000.00	completed	Cash desk	2026-11-03 19:31:00	f
603	77	26	\N	transfer	5000.00	failed	Insufficient funds	2026-11-04 14:19:00	f
604	\N	64	\N	deposit	250000.00	completed	Top-up via ATM	2026-11-04 20:05:00	f
605	\N	24	1	deposit	5000.00	completed	Salary	2026-11-04 21:17:00	f
606	\N	33	\N	deposit	250000.00	completed	Salary	2026-11-05 08:06:00	f
607	\N	27	\N	deposit	250000.00	completed	Salary	2026-11-05 18:51:00	f
608	49	\N	\N	withdrawal	10000.00	completed	ATM withdrawal	2026-11-06 14:50:00	f
609	61	42	\N	transfer	12000.00	completed	Rent	2026-11-06 17:13:00	f
610	40	75	\N	transfer	30000.00	completed	Transfer to friend	2026-11-06 20:43:00	f
611	38	23	\N	transfer	50000.00	completed	Family support	2026-11-07 09:54:00	f
612	47	64	\N	transfer	8000.00	completed	Family support	2026-11-07 12:32:00	f
613	7	68	\N	transfer	5000.00	completed	Payment for goods	2026-11-08 09:44:00	f
614	\N	73	8	deposit	75000.00	completed	Cash deposit	2026-11-08 21:24:00	f
615	\N	72	8	deposit	50000.00	completed	Scholarship	2026-11-09 13:00:00	f
616	75	\N	\N	withdrawal	3000.00	completed	Cash desk	2026-11-09 20:19:00	f
617	36	19	\N	transfer	30000.00	completed	Payment for goods	2026-11-10 09:33:00	f
618	66	\N	\N	withdrawal	20000.00	failed	Insufficient funds	2026-11-10 09:50:00	f
619	12	30	\N	transfer	30000.00	completed	Payment for goods	2026-11-10 11:07:00	f
620	75	\N	\N	withdrawal	15000.00	completed	ATM withdrawal	2026-11-10 11:40:00	f
621	20	26	\N	transfer	80000.00	completed	Utilities	2026-11-10 16:53:00	f
622	69	42	\N	transfer	12000.00	completed	Utilities	2026-11-10 18:55:00	f
623	57	2	\N	transfer	2000.00	completed	Rent	2026-11-11 12:32:00	f
624	\N	60	\N	deposit	20000.00	completed	Cash deposit	2026-11-12 20:08:00	f
625	\N	42	11	deposit	100000.00	completed	Scholarship	2026-11-12 20:24:00	f
626	60	34	\N	transfer	30000.00	completed	Rent	2026-11-13 10:58:00	f
627	\N	50	\N	deposit	75000.00	completed	Top-up via ATM	2026-11-13 17:23:00	f
628	27	\N	\N	withdrawal	60000.00	completed	Cash desk	2026-11-14 16:00:00	f
629	75	19	\N	transfer	12000.00	completed	Family support	2026-11-15 14:52:00	f
630	61	\N	\N	withdrawal	5000.00	completed	Card payment	2026-11-16 15:30:00	f
631	10	\N	\N	withdrawal	3000.00	completed	Cash desk	2026-11-16 18:55:00	f
632	14	45	\N	transfer	80000.00	failed	Insufficient funds	2026-11-16 20:27:00	f
633	3	17	\N	transfer	50000.00	completed	Transfer to friend	2026-11-18 09:29:00	f
634	\N	35	\N	deposit	5000.00	completed	Cash deposit	2026-11-18 11:27:00	f
635	43	\N	\N	withdrawal	3000.00	completed	ATM withdrawal	2026-11-18 13:14:00	f
636	42	75	\N	transfer	50000.00	completed	Payment for goods	2026-11-18 18:01:00	f
637	63	5	\N	transfer	50000.00	completed	Transfer to friend	2026-11-19 09:07:00	f
638	55	\N	\N	withdrawal	15000.00	completed	ATM withdrawal	2026-11-19 19:31:00	f
639	43	38	\N	transfer	5000.00	completed	Transfer to friend	2026-11-20 10:24:00	f
640	30	29	\N	transfer	30000.00	completed	Family support	2026-11-20 11:12:00	f
641	15	49	\N	transfer	5000.00	completed	Rent	2026-11-21 09:52:00	f
642	26	66	\N	transfer	2000.00	completed	Family support	2026-11-21 14:47:00	f
643	34	\N	\N	withdrawal	5000.00	completed	Card payment	2026-11-21 18:33:00	f
644	29	27	\N	transfer	80000.00	completed	Utilities	2026-11-21 20:02:00	f
645	26	\N	\N	withdrawal	15000.00	completed	Card payment	2026-11-22 13:50:00	f
646	\N	14	\N	deposit	5000.00	completed	Cash deposit	2026-11-22 15:49:00	f
647	\N	21	6	deposit	100000.00	completed	Scholarship	2026-11-22 20:36:00	f
648	58	\N	\N	withdrawal	15000.00	completed	Card payment	2026-11-22 20:56:00	f
649	13	\N	\N	withdrawal	3000.00	completed	ATM withdrawal	2026-11-23 12:40:00	f
650	\N	23	11	deposit	25000.00	completed	Top-up via ATM	2026-11-23 18:31:00	f
651	\N	3	1	deposit	150000.00	completed	Cash deposit	2026-11-23 18:37:00	f
652	\N	28	\N	deposit	150000.00	completed	Scholarship	2026-11-24 11:30:00	f
653	\N	73	3	deposit	75000.00	completed	Salary	2026-11-24 12:06:00	f
654	12	\N	\N	withdrawal	60000.00	completed	Card payment	2026-11-24 14:02:00	f
655	45	49	\N	transfer	12000.00	completed	Family support	2026-11-24 16:10:00	f
656	13	\N	\N	withdrawal	15000.00	completed	ATM withdrawal	2026-11-25 13:42:00	f
657	50	\N	\N	withdrawal	3000.00	completed	ATM withdrawal	2026-11-25 19:59:00	f
658	\N	57	\N	deposit	25000.00	completed	Scholarship	2026-11-26 10:02:00	f
659	\N	54	3	deposit	50000.00	completed	Top-up via ATM	2026-11-26 12:01:00	f
660	50	\N	\N	withdrawal	5000.00	completed	ATM withdrawal	2026-11-27 10:06:00	f
661	\N	72	\N	deposit	10000.00	completed	Scholarship	2026-11-28 09:04:00	f
662	17	\N	\N	withdrawal	5000.00	completed	ATM withdrawal	2026-11-28 15:09:00	f
663	\N	10	8	deposit	20000.00	completed	Scholarship	2026-11-28 21:01:00	f
664	13	40	\N	transfer	5000.00	completed	Utilities	2026-12-01 08:43:00	f
665	63	\N	\N	withdrawal	5000.00	completed	Card payment	2026-12-01 09:18:00	f
666	\N	43	\N	deposit	50000.00	completed	Cash deposit	2026-12-01 12:18:00	f
667	19	10	\N	transfer	50000.00	completed	Family support	2026-12-01 14:25:00	f
668	26	28	\N	transfer	30000.00	completed	Utilities	2026-12-01 15:04:00	f
669	31	\N	\N	withdrawal	15000.00	completed	Cash desk	2026-12-01 15:21:00	f
670	\N	49	12	deposit	150000.00	completed	Top-up via ATM	2026-12-01 17:53:00	f
671	54	\N	\N	withdrawal	60000.00	completed	Cash desk	2026-12-01 18:07:00	f
672	39	27	\N	transfer	20000.00	completed	Payment for goods	2026-12-01 18:25:00	f
673	31	11	\N	transfer	8000.00	completed	Transfer to friend	2026-12-01 19:24:00	f
674	\N	19	\N	deposit	20000.00	completed	Scholarship	2026-12-01 21:06:00	f
675	52	31	\N	transfer	8000.00	completed	Family support	2026-12-02 08:04:00	f
676	\N	41	\N	deposit	25000.00	completed	Top-up via ATM	2026-12-02 08:16:00	f
677	11	\N	\N	withdrawal	10000.00	completed	Card payment	2026-12-02 11:25:00	f
678	29	\N	\N	withdrawal	60000.00	completed	Card payment	2026-12-02 15:29:00	f
679	57	28	\N	transfer	80000.00	completed	Utilities	2026-12-02 18:18:00	f
680	\N	12	\N	deposit	50000.00	completed	Cash deposit	2026-12-02 20:35:00	f
681	58	\N	\N	withdrawal	20000.00	completed	ATM withdrawal	2026-12-03 10:25:00	f
682	16	\N	\N	withdrawal	20000.00	completed	ATM withdrawal	2026-12-03 14:32:00	f
683	\N	72	\N	deposit	25000.00	completed	Scholarship	2026-12-03 15:10:00	f
684	12	\N	\N	withdrawal	15000.00	completed	Cash desk	2026-12-03 20:08:00	f
685	64	\N	\N	withdrawal	15000.00	completed	ATM withdrawal	2026-12-04 09:39:00	f
686	15	2	\N	transfer	20000.00	completed	Transfer to friend	2026-12-04 12:43:00	f
687	77	\N	\N	withdrawal	5000.00	completed	Cash desk	2026-12-04 13:45:00	f
688	\N	71	\N	deposit	10000.00	completed	Cash deposit	2026-12-04 17:47:00	f
689	\N	39	\N	deposit	10000.00	completed	Top-up via ATM	2026-12-04 18:41:00	f
690	68	66	\N	transfer	30000.00	completed	Payment for goods	2026-12-04 19:56:00	f
691	77	73	\N	transfer	80000.00	completed	Rent	2026-12-05 10:37:00	f
692	\N	47	7	deposit	10000.00	completed	Salary	2026-12-05 12:40:00	f
693	30	\N	\N	withdrawal	15000.00	completed	Card payment	2026-12-05 12:47:00	f
694	\N	33	\N	deposit	75000.00	completed	Cash deposit	2026-12-05 19:48:00	f
695	\N	26	\N	deposit	50000.00	completed	Scholarship	2026-12-05 20:08:00	f
696	\N	7	\N	deposit	10000.00	completed	Scholarship	2026-12-06 08:24:00	f
697	39	\N	\N	withdrawal	15000.00	completed	Cash desk	2026-12-06 09:28:00	f
698	49	30	\N	transfer	8000.00	completed	Transfer to friend	2026-12-06 11:03:00	f
699	50	1	\N	transfer	20000.00	completed	Rent	2026-12-06 11:16:00	f
700	\N	61	\N	deposit	20000.00	completed	Salary	2026-12-06 12:14:00	f
701	\N	1	\N	deposit	75000.00	completed	Top-up via ATM	2026-12-06 12:55:00	f
702	41	\N	\N	withdrawal	20000.00	completed	ATM withdrawal	2026-12-06 15:19:00	f
703	29	63	\N	transfer	2000.00	completed	Rent	2026-12-06 16:15:00	f
704	71	40	\N	transfer	2000.00	completed	Rent	2026-12-06 16:18:00	f
705	40	\N	\N	withdrawal	3000.00	completed	ATM withdrawal	2026-12-06 18:32:00	f
706	38	66	\N	transfer	5000.00	completed	Rent	2026-12-06 20:00:00	f
707	13	49	\N	transfer	12000.00	completed	Rent	2026-12-06 20:03:00	f
708	\N	7	\N	deposit	20000.00	completed	Salary	2026-12-06 21:53:00	f
709	19	40	\N	transfer	2000.00	completed	Utilities	2026-12-06 21:59:00	f
710	33	\N	\N	withdrawal	15000.00	completed	Cash desk	2026-12-07 08:07:00	f
711	\N	60	10	deposit	50000.00	completed	Salary	2026-12-07 10:58:00	f
712	20	23	\N	transfer	30000.00	completed	Transfer to friend	2026-12-07 13:19:00	f
713	43	19	\N	transfer	2000.00	completed	Utilities	2026-12-07 18:21:00	f
714	20	60	\N	transfer	50000.00	completed	Payment for goods	2026-12-07 18:46:00	f
715	\N	21	\N	deposit	75000.00	completed	Cash deposit	2026-12-07 19:13:00	f
716	\N	3	1	deposit	250000.00	completed	Top-up via ATM	2026-12-07 19:24:00	f
717	\N	39	\N	deposit	100000.00	completed	Scholarship	2026-12-07 21:07:00	f
718	\N	38	\N	deposit	25000.00	completed	Top-up via ATM	2026-12-08 09:19:00	f
719	47	64	\N	transfer	12000.00	completed	Transfer to friend	2026-12-08 09:24:00	f
720	\N	11	\N	deposit	50000.00	completed	Top-up via ATM	2026-12-08 09:41:00	f
721	\N	63	\N	deposit	20000.00	completed	Salary	2026-12-08 11:39:00	f
722	58	72	\N	transfer	30000.00	completed	Utilities	2026-12-08 11:42:00	f
723	75	\N	\N	withdrawal	40000.00	completed	ATM withdrawal	2026-12-08 12:04:00	f
724	\N	3	\N	deposit	50000.00	completed	Scholarship	2026-12-08 14:52:00	f
725	3	\N	\N	withdrawal	5000.00	completed	ATM withdrawal	2026-12-08 15:09:00	f
726	50	\N	\N	withdrawal	3000.00	completed	Card payment	2026-12-08 18:03:00	f
727	45	2	\N	transfer	15000.00	pending	Awaiting confirmation	2026-12-09 16:12:00	f
728	14	2	\N	transfer	15000.00	pending	Awaiting confirmation	2026-12-09 16:27:00	f
729	23	26	\N	transfer	15000.00	pending	Awaiting confirmation	2026-12-09 16:32:00	f
730	61	54	\N	transfer	15000.00	pending	Awaiting confirmation	2026-12-09 17:18:00	f
731	\N	79	11	deposit	150000.00	completed	Initial deposit	2026-12-09 18:05:00	f
732	\N	80	11	deposit	20000.00	completed	Initial deposit	2026-12-09 18:06:00	f
733	\N	81	13	deposit	400000.00	completed	Initial deposit	2026-12-09 18:10:00	f
734	\N	82	13	deposit	250000.00	completed	Initial deposit	2026-12-09 18:11:00	f
735	\N	83	12	deposit	300000.00	completed	Initial deposit	2026-12-09 18:15:00	f
736	81	79	\N	transfer	30000.00	completed	Transfer to friend	2026-12-09 18:25:00	f
737	79	\N	\N	withdrawal	5000.00	completed	ATM withdrawal	2026-12-09 18:30:00	f
738	83	\N	\N	withdrawal	20000.00	completed	Card payment	2026-12-09 18:35:00	f
\.


--
-- Data for Name: users; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.users (user_id, username, password_hash, role, customer_id, employee_id, is_active, created_at) FROM stdin;
1	admin_miir	pbkdf2_sha256$demo$change_me	admin	\N	16	t	2026-12-10 13:10:17.520244
2	admin_imatai	pbkdf2_sha256$demo$change_me	admin	\N	17	t	2026-12-10 13:10:17.520244
3	admin_assyl	pbkdf2_sha256$demo$change_me	admin	\N	18	t	2026-12-10 13:10:17.520244
4	admin_anuarbekov	pbkdf2_sha256$demo$change_me	admin	\N	19	t	2026-12-10 13:10:17.520244
5	aigerim.akhmetova1	pbkdf2_sha256$demo$change_me	client	1	\N	t	2026-12-10 13:10:17.520244
6	erlan.mukanov2	pbkdf2_sha256$demo$change_me	client	2	\N	t	2026-12-10 13:10:17.520244
7	daniyar.kassenov3	pbkdf2_sha256$demo$change_me	client	3	\N	t	2026-12-10 13:10:17.520244
8	kamila.akhmetova4	pbkdf2_sha256$demo$change_me	client	4	\N	t	2026-12-10 13:10:17.520244
9	alikhan.akhmetov5	pbkdf2_sha256$demo$change_me	client	5	\N	t	2026-12-10 13:10:17.520244
10	aruzhan.kassenova6	pbkdf2_sha256$demo$change_me	client	6	\N	t	2026-12-10 13:10:17.520244
11	bauyrzhan.kassenov7	pbkdf2_sha256$demo$change_me	client	7	\N	t	2026-12-10 13:10:17.520244
12	dinara.sadykova8	pbkdf2_sha256$demo$change_me	client	8	\N	f	2026-12-10 13:10:17.520244
13	yerassyl.abdrakhmanov9	pbkdf2_sha256$demo$change_me	client	9	\N	t	2026-12-10 13:10:17.520244
14	akbota.abdrakhmanova10	pbkdf2_sha256$demo$change_me	client	10	\N	t	2026-12-10 13:10:17.520244
15	nursultan.abdrakhmanov11	pbkdf2_sha256$demo$change_me	client	11	\N	t	2026-12-10 13:10:17.520244
16	zarina.zhumabayeva12	pbkdf2_sha256$demo$change_me	client	12	\N	t	2026-12-10 13:10:17.520244
17	miras.serikov13	pbkdf2_sha256$demo$change_me	client	13	\N	t	2026-12-10 13:10:17.520244
18	togzhan.sadykova14	pbkdf2_sha256$demo$change_me	client	14	\N	t	2026-12-10 13:10:17.520244
19	sanzhar.ismailov15	pbkdf2_sha256$demo$change_me	client	15	\N	t	2026-12-10 13:10:17.520244
20	ainur.tokayeva16	pbkdf2_sha256$demo$change_me	client	16	\N	t	2026-12-10 13:10:17.520244
21	dias.mukanov17	pbkdf2_sha256$demo$change_me	client	17	\N	t	2026-12-10 13:10:17.520244
22	malika.abdrakhmanova18	pbkdf2_sha256$demo$change_me	client	18	\N	t	2026-12-10 13:10:17.520244
23	adil.nurpeisov19	pbkdf2_sha256$demo$change_me	client	19	\N	t	2026-12-10 13:10:17.520244
24	tomiris.nurpeisova20	pbkdf2_sha256$demo$change_me	client	20	\N	t	2026-12-10 13:10:17.520244
25	rauan.akhmetov21	pbkdf2_sha256$demo$change_me	client	21	\N	f	2026-12-10 13:10:17.520244
26	ayala.sadykova22	pbkdf2_sha256$demo$change_me	client	22	\N	t	2026-12-10 13:10:17.520244
27	temirlan.akhmetov23	pbkdf2_sha256$demo$change_me	client	23	\N	t	2026-12-10 13:10:17.520244
28	inkar.kassenova24	pbkdf2_sha256$demo$change_me	client	24	\N	t	2026-12-10 13:10:17.520244
29	bekzat.mukanov25	pbkdf2_sha256$demo$change_me	client	25	\N	t	2026-12-10 13:10:17.520244
30	sabina.ismailova26	pbkdf2_sha256$demo$change_me	client	26	\N	t	2026-12-10 13:10:17.520244
31	alisher.ismailov27	pbkdf2_sha256$demo$change_me	client	27	\N	t	2026-12-10 13:10:17.520244
32	moldir.kassenova28	pbkdf2_sha256$demo$change_me	client	28	\N	t	2026-12-10 13:10:17.520244
33	askar.tokayev29	pbkdf2_sha256$demo$change_me	client	29	\N	t	2026-12-10 13:10:17.520244
34	dilnaz.zhumabayeva30	pbkdf2_sha256$demo$change_me	client	30	\N	t	2026-12-10 13:10:17.520244
35	zhandos.abdrakhmanov31	pbkdf2_sha256$demo$change_me	client	31	\N	t	2026-12-10 13:10:17.520244
36	kamshat.kassenova32	pbkdf2_sha256$demo$change_me	client	32	\N	t	2026-12-10 13:10:17.520244
37	nurbol.akhmetov33	pbkdf2_sha256$demo$change_me	client	33	\N	t	2026-12-10 13:10:17.520244
38	aisha.zhumabayeva34	pbkdf2_sha256$demo$change_me	client	34	\N	f	2026-12-10 13:10:17.520244
39	galym.ismailov35	pbkdf2_sha256$demo$change_me	client	35	\N	t	2026-12-10 13:10:17.520244
40	laura.mukanova36	pbkdf2_sha256$demo$change_me	client	36	\N	t	2026-12-10 13:10:17.520244
41	yernar.tokayev37	pbkdf2_sha256$demo$change_me	client	37	\N	t	2026-12-10 13:10:17.520244
42	asem.zhumabayeva38	pbkdf2_sha256$demo$change_me	client	38	\N	t	2026-12-10 13:10:17.520244
43	marat.akhmetov39	pbkdf2_sha256$demo$change_me	client	39	\N	t	2026-12-10 13:10:17.520244
44	diana.nurpeisova40	pbkdf2_sha256$demo$change_me	client	40	\N	t	2026-12-10 13:10:17.520244
45	arailym.satybaldy41	pbkdf2_sha256$demo$change_me	client	41	\N	t	2026-12-10 13:10:17.520244
46	nurlybek.zhaksylyk42	pbkdf2_sha256$demo$change_me	client	42	\N	t	2026-12-10 13:10:17.520244
47	saltanat.rakhimova43	pbkdf2_sha256$demo$change_me	client	43	\N	t	2026-12-10 13:10:17.520244
\.


--
-- Name: account_types_account_type_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.account_types_account_type_id_seq', 5, true);


--
-- Name: accounts_account_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.accounts_account_id_seq', 83, true);


--
-- Name: branches_branch_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.branches_branch_id_seq', 5, true);


--
-- Name: cards_card_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.cards_card_id_seq', 66, true);


--
-- Name: customers_customer_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.customers_customer_id_seq', 43, true);


--
-- Name: employees_employee_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.employees_employee_id_seq', 19, true);


--
-- Name: loan_payments_payment_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.loan_payments_payment_id_seq', 151, true);


--
-- Name: loan_types_loan_type_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.loan_types_loan_type_id_seq', 5, true);


--
-- Name: loans_loan_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.loans_loan_id_seq', 26, true);


--
-- Name: transactions_transaction_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.transactions_transaction_id_seq', 738, true);


--
-- Name: users_user_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.users_user_id_seq', 47, true);


--
-- Name: account_types account_types_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.account_types
    ADD CONSTRAINT account_types_pkey PRIMARY KEY (account_type_id);


--
-- Name: account_types account_types_type_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.account_types
    ADD CONSTRAINT account_types_type_name_key UNIQUE (type_name);


--
-- Name: accounts accounts_account_number_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT accounts_account_number_key UNIQUE (account_number);


--
-- Name: accounts accounts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT accounts_pkey PRIMARY KEY (account_id);


--
-- Name: branches branches_branch_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.branches
    ADD CONSTRAINT branches_branch_name_key UNIQUE (branch_name);


--
-- Name: branches branches_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.branches
    ADD CONSTRAINT branches_pkey PRIMARY KEY (branch_id);


--
-- Name: cards cards_card_number_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cards
    ADD CONSTRAINT cards_card_number_key UNIQUE (card_number);


--
-- Name: cards cards_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cards
    ADD CONSTRAINT cards_pkey PRIMARY KEY (card_id);


--
-- Name: customers customers_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.customers
    ADD CONSTRAINT customers_email_key UNIQUE (email);


--
-- Name: customers customers_iin_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.customers
    ADD CONSTRAINT customers_iin_key UNIQUE (iin);


--
-- Name: customers customers_phone_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.customers
    ADD CONSTRAINT customers_phone_key UNIQUE (phone);


--
-- Name: customers customers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.customers
    ADD CONSTRAINT customers_pkey PRIMARY KEY (customer_id);


--
-- Name: employees employees_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.employees
    ADD CONSTRAINT employees_email_key UNIQUE (email);


--
-- Name: employees employees_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.employees
    ADD CONSTRAINT employees_pkey PRIMARY KEY (employee_id);


--
-- Name: loan_payments loan_payments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_payments
    ADD CONSTRAINT loan_payments_pkey PRIMARY KEY (payment_id);


--
-- Name: loan_types loan_types_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_types
    ADD CONSTRAINT loan_types_pkey PRIMARY KEY (loan_type_id);


--
-- Name: loan_types loan_types_type_name_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_types
    ADD CONSTRAINT loan_types_type_name_key UNIQUE (type_name);


--
-- Name: loans loans_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT loans_pkey PRIMARY KEY (loan_id);


--
-- Name: transactions transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transactions
    ADD CONSTRAINT transactions_pkey PRIMARY KEY (transaction_id);


--
-- Name: users users_customer_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_customer_id_key UNIQUE (customer_id);


--
-- Name: users users_employee_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_employee_id_key UNIQUE (employee_id);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (user_id);


--
-- Name: users users_username_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_username_key UNIQUE (username);


--
-- Name: transactions apply_transaction; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER apply_transaction BEFORE INSERT ON public.transactions FOR EACH ROW EXECUTE FUNCTION public.trg_apply_transaction();


--
-- Name: loans check_loan; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER check_loan BEFORE INSERT OR UPDATE ON public.loans FOR EACH ROW EXECUTE FUNCTION public.trg_check_loan();


--
-- Name: accounts accounts_account_type_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT accounts_account_type_id_fkey FOREIGN KEY (account_type_id) REFERENCES public.account_types(account_type_id);


--
-- Name: accounts accounts_branch_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT accounts_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES public.branches(branch_id);


--
-- Name: accounts accounts_customer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.accounts
    ADD CONSTRAINT accounts_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES public.customers(customer_id);


--
-- Name: cards cards_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cards
    ADD CONSTRAINT cards_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.accounts(account_id);


--
-- Name: customers customers_branch_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.customers
    ADD CONSTRAINT customers_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES public.branches(branch_id);


--
-- Name: employees employees_branch_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.employees
    ADD CONSTRAINT employees_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES public.branches(branch_id);


--
-- Name: loan_payments loan_payments_loan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loan_payments
    ADD CONSTRAINT loan_payments_loan_id_fkey FOREIGN KEY (loan_id) REFERENCES public.loans(loan_id);


--
-- Name: loans loans_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT loans_account_id_fkey FOREIGN KEY (account_id) REFERENCES public.accounts(account_id);


--
-- Name: loans loans_approved_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT loans_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES public.employees(employee_id);


--
-- Name: loans loans_customer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT loans_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES public.customers(customer_id);


--
-- Name: loans loans_loan_type_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.loans
    ADD CONSTRAINT loans_loan_type_id_fkey FOREIGN KEY (loan_type_id) REFERENCES public.loan_types(loan_type_id);


--
-- Name: transactions transactions_employee_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transactions
    ADD CONSTRAINT transactions_employee_id_fkey FOREIGN KEY (employee_id) REFERENCES public.employees(employee_id);


--
-- Name: transactions transactions_from_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transactions
    ADD CONSTRAINT transactions_from_account_id_fkey FOREIGN KEY (from_account_id) REFERENCES public.accounts(account_id);


--
-- Name: transactions transactions_to_account_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.transactions
    ADD CONSTRAINT transactions_to_account_id_fkey FOREIGN KEY (to_account_id) REFERENCES public.accounts(account_id);


--
-- Name: users users_customer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES public.customers(customer_id);


--
-- Name: users users_employee_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_employee_id_fkey FOREIGN KEY (employee_id) REFERENCES public.employees(employee_id);


--
-- PostgreSQL database dump complete
--

\unrestrict kGXMGdrBs738Gy58xg7DimYJcSyuDhfberc4bQVjtjPUWvfz74GyaTDlBTljOfT

