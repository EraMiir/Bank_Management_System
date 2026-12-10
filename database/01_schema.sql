-- Bank Management System: database schema (PostgreSQL, 3NF)

CREATE TABLE branches (
    branch_id     SERIAL PRIMARY KEY,
    branch_name   VARCHAR(100) NOT NULL UNIQUE,
    city          VARCHAR(50)  NOT NULL,
    address       VARCHAR(200) NOT NULL,
    phone         VARCHAR(20),
    opened_date   DATE NOT NULL DEFAULT CURRENT_DATE
);

CREATE TABLE employees (
    employee_id   SERIAL PRIMARY KEY,
    branch_id     INT NOT NULL REFERENCES branches(branch_id),
    first_name    VARCHAR(50) NOT NULL,
    last_name     VARCHAR(50) NOT NULL,
    position      VARCHAR(50) NOT NULL,
    email         VARCHAR(100) NOT NULL UNIQUE,
    phone         VARCHAR(20),
    hire_date     DATE NOT NULL DEFAULT CURRENT_DATE,
    salary        NUMERIC(12,2) CHECK (salary > 0)
);

CREATE TABLE customers (
    customer_id   SERIAL PRIMARY KEY,
    branch_id     INT NOT NULL REFERENCES branches(branch_id),
    iin           CHAR(12) NOT NULL UNIQUE CHECK (iin ~ '^[0-9]{12}$'),
    first_name    VARCHAR(50) NOT NULL,
    last_name     VARCHAR(50) NOT NULL,
    birth_date    DATE NOT NULL,
    phone         VARCHAR(20) NOT NULL UNIQUE,
    email         VARCHAR(100) UNIQUE,
    address       VARCHAR(200),
    registered_at TIMESTAMP NOT NULL DEFAULT now()
);

CREATE TABLE users (
    user_id       SERIAL PRIMARY KEY,
    username      VARCHAR(50) NOT NULL UNIQUE,
    password_hash VARCHAR(255) NOT NULL,
    role          VARCHAR(10) NOT NULL CHECK (role IN ('admin', 'client')),
    customer_id   INT UNIQUE REFERENCES customers(customer_id),
    employee_id   INT UNIQUE REFERENCES employees(employee_id),
    is_active     BOOLEAN NOT NULL DEFAULT TRUE,
    created_at    TIMESTAMP NOT NULL DEFAULT now()
);

CREATE TABLE account_types (
    account_type_id SERIAL PRIMARY KEY,
    type_name       VARCHAR(50) NOT NULL UNIQUE,
    interest_rate   NUMERIC(5,2) NOT NULL DEFAULT 0 CHECK (interest_rate >= 0),
    min_balance     NUMERIC(14,2) NOT NULL DEFAULT 0 CHECK (min_balance >= 0)
);

CREATE TABLE accounts (
    account_id      SERIAL PRIMARY KEY,
    account_number  VARCHAR(20) NOT NULL UNIQUE,
    customer_id     INT NOT NULL REFERENCES customers(customer_id),
    account_type_id INT NOT NULL REFERENCES account_types(account_type_id),
    branch_id       INT NOT NULL REFERENCES branches(branch_id),
    balance         NUMERIC(14,2) NOT NULL DEFAULT 0 CHECK (balance >= 0),
    currency        CHAR(3) NOT NULL DEFAULT 'KZT',
    status          VARCHAR(10) NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'frozen', 'closed')),
    opened_at       TIMESTAMP NOT NULL DEFAULT now(),
    closed_at       TIMESTAMP
);

CREATE TABLE cards (
    card_id       SERIAL PRIMARY KEY,
    account_id    INT NOT NULL REFERENCES accounts(account_id),
    card_number   CHAR(16) NOT NULL UNIQUE,
    card_type     VARCHAR(10) NOT NULL CHECK (card_type IN ('debit', 'credit')),
    expiry_date   DATE NOT NULL,
    status        VARCHAR(10) NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'blocked', 'expired'))
);

CREATE TABLE transactions (
    transaction_id   SERIAL PRIMARY KEY,
    from_account_id  INT REFERENCES accounts(account_id),
    to_account_id    INT REFERENCES accounts(account_id),
    employee_id      INT REFERENCES employees(employee_id),
    transaction_type VARCHAR(10) NOT NULL CHECK (transaction_type IN ('deposit', 'withdrawal', 'transfer')),
    amount           NUMERIC(14,2) NOT NULL CHECK (amount > 0),
    status           VARCHAR(10) NOT NULL DEFAULT 'completed' CHECK (status IN ('completed', 'failed', 'pending')),
    description      VARCHAR(200),
    created_at       TIMESTAMP NOT NULL DEFAULT now()
);

CREATE TABLE loan_types (
    loan_type_id    SERIAL PRIMARY KEY,
    type_name       VARCHAR(50) NOT NULL UNIQUE,
    interest_rate   NUMERIC(5,2) NOT NULL CHECK (interest_rate > 0),
    max_amount      NUMERIC(14,2) NOT NULL CHECK (max_amount > 0),
    max_term_months INT NOT NULL CHECK (max_term_months > 0)
);

CREATE TABLE loans (
    loan_id       SERIAL PRIMARY KEY,
    customer_id   INT NOT NULL REFERENCES customers(customer_id),
    loan_type_id  INT NOT NULL REFERENCES loan_types(loan_type_id),
    account_id    INT NOT NULL REFERENCES accounts(account_id),
    approved_by   INT REFERENCES employees(employee_id),
    amount        NUMERIC(14,2) NOT NULL CHECK (amount > 0),
    interest_rate NUMERIC(5,2) NOT NULL CHECK (interest_rate > 0),
    term_months   INT NOT NULL CHECK (term_months > 0),
    status        VARCHAR(10) NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected', 'closed')),
    start_date    DATE,
    created_at    TIMESTAMP NOT NULL DEFAULT now()
);

CREATE TABLE loan_payments (
    payment_id    SERIAL PRIMARY KEY,
    loan_id       INT NOT NULL REFERENCES loans(loan_id),
    due_date      DATE NOT NULL,
    payment_date  DATE,
    amount        NUMERIC(14,2) NOT NULL CHECK (amount > 0),
    status        VARCHAR(10) NOT NULL DEFAULT 'scheduled' CHECK (status IN ('scheduled', 'paid', 'late'))
);
