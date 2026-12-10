# Bank Management System

A PostgreSQL database and a Django web application for **Pi-bank**, a fictional retail bank named after π ≈ 3.14,
built as the final project of the database management course at Narxoz University.

**Team:** Imatai Sultangali, Miir Yerassyl, Assyl Bakdaulet, Iliyas Anuarbekov

**Course:** [Course code and name] · **Instructor:** [Instructor name] · **Group:** [Group] · December 2026

| Part | Folders and files | Author |
|---|---|---|
| Project setup, Docker, benchmark, report | `config/`, `docs/`, `README.md`, `benchmark.py`, `Dockerfile`, `docker-compose.yml`, `requirements.txt` | Miir Yerassyl |
| Database: schema, data, business logic, queries, views, backup | `database/`, `backup/` | Imatai Sultangali |
| Core and Client Panel: models, login, registration, roles, client pages | `core/`, `client/`, `templates/` (base, core, client) | Assyl Bakdaulet |
| Admin Panel, Dashboard and support chat | `staff/`, `dashboard/`, `support/`, `templates/staff/`, `templates/dashboard/`, `templates/support/` | Iliyas Anuarbekov |

## Contents

- [Quick Start](#quick-start)
- [Project Structure](#project-structure)
- [Project Report](#project-report)
- [Introduction](#introduction)
- [Subject Area and Functional Requirements](#subject-area-and-functional-requirements)
  - [The Bank and Its Users](#the-bank-and-its-users)
  - [Main Entities and Business Rules](#main-entities-and-business-rules)
  - [Examples of Operations](#examples-of-operations)
- [Database Design](#database-design)
  - [Entities and Relationships](#entities-and-relationships)
  - [Normalization](#normalization)
- [Database Implementation](#database-implementation)
  - [Tables, Data Types and Constraints](#tables-data-types-and-constraints)
  - [Test Data](#test-data)
  - [Changing the Structure and the Data](#changing-the-structure-and-the-data)
- [SQL Queries](#sql-queries)
  - [Basic Queries](#basic-queries)
  - [JOIN Queries](#join-queries)
  - [Analytical Queries](#analytical-queries)
  - [Advanced Grouping](#advanced-grouping)
- [Functions, Procedures, Triggers and Transactions](#functions-procedures-triggers-and-transactions)
  - [Functions](#functions)
  - [Triggers](#triggers)
  - [Procedures](#procedures)
  - [Transactions](#transactions)
  - [Roles and Access Rights](#roles-and-access-rights)
- [Web Application](#web-application)
  - [Architecture](#architecture)
  - [Login and Access Control](#login-and-access-control)
  - [Client Panel](#client-panel)
  - [Admin Panel](#admin-panel)
  - [Support Chat and Light or Dark Theme](#support-chat-and-light-or-dark-theme)
- [Dashboard](#dashboard)
- [Analytical Reports](#analytical-reports)
  - [Report 1: Branch Performance](#report-1-branch-performance)
  - [Report 2: Loan Portfolio and Overdue Payments](#report-2-loan-portfolio-and-overdue-payments)
  - [Report 3: Customer Activity and Risk Segments](#report-3-customer-activity-and-risk-segments)
- [Conclusion](#conclusion)
- [References](#references)
- [Appendix: Project Files](#appendix-project-files)

## Quick Start

You need Python 3.10 or newer and a running PostgreSQL 13 or newer. One command starts the project:

```bash
python benchmark.py
```

On macOS and Linux the command is `python3 benchmark.py`. The two PowerShell commands and the list of all
47 demo logins are in [HOW_TO_RUN.md](HOW_TO_RUN.md). The script starts the project step by step and checks
each step before going on:

| Step | What the script does | What it checks |
|---|---|---|
| 1. Python and packages | Creates `.venv` and installs `requirements.txt` (first run only) | Python version, Django and psycopg2 |
| 2. Settings | Creates `.env` from `.env.example`; if the PostgreSQL password is wrong, asks for it and saves it in `.env` | The connection values |
| 3. Database | Creates `bank_db` and restores it from `backup/bank_db.sql` (first run only). If `bank_db` was made by an older version of the project, offers to rebuild it | 11 tables, 3 views, functions, procedures, triggers, row counts, every balance against its transactions |
| 4. Query speed | Runs the 30 queries of `database/06_queries.sql` and the 3 views | Every query works; time in milliseconds |
| 5. Django | Runs `manage.py check`, `migrate` and `sync_users` | No errors in the code; every demo user has a login |
| 6. Website | Starts the site and opens its pages as a guest, an admin and a client | Every page gives the right answer, including 403 where a role has no access |

At the end a summary shows what passed. The site then keeps running at http://127.0.0.1:8000 and opens in the
browser; press Ctrl+C to stop it. If a step fails, the script says what to do, for example how to start
PostgreSQL or which command repairs the database.

```bash
python benchmark.py --check      # only check, then stop; exit code 0 means everything works
python benchmark.py --reset      # delete bank_db and restore it again from the backup
python benchmark.py --port 8001  # if port 8000 is busy
python benchmark.py --help       # all options
```

### With Docker

```bash
docker compose up --build
```

PostgreSQL loads the database from `backup/bank_db.sql` on the first start. The web container runs
`benchmark.py`, so the same check report appears in the log, and then the site opens at http://localhost:8000.
To run the checks again while the site is running:

```bash
docker compose exec web python benchmark.py --check --port 8001
```

### Step by Step by Hand

The same start without the script, for example to show each step at the defense:

```bash
python -m pip install -r requirements.txt
createdb -U postgres bank_db
psql -U postgres -d bank_db -f backup/bank_db.sql
copy .env.example .env            # macOS/Linux: cp .env.example .env; then put your PostgreSQL password in .env
python manage.py migrate          # creates Django's own login tables
python manage.py sync_users       # gives every demo user a login
python manage.py runserver
```

### Demo Logins

Every password follows one rule: an admin uses `surname!2026`, a client uses `surname_firstname`. Only the four
members of the project team are admins. All 47 logins are listed in [HOW_TO_RUN.md](HOW_TO_RUN.md).

| Username | Password | Role | Who |
|---|---|---|---|
| `admin_miir` | `miir!2026` | admin | Miir Yerassyl, project team |
| `admin_imatai` | `imatai!2026` | admin | Imatai Sultangali, project team |
| `admin_assyl` | `assyl!2026` | admin | Assyl Bakdaulet, project team |
| `admin_anuarbekov` | `anuarbekov!2026` | admin | Iliyas Anuarbekov, project team |
| `adil.nurpeisov19` | `nurpeisov_adil` | client | two accounts and a loan application waiting for approval |
| `malika.abdrakhmanova18` | `abdrakhmanova_malika` | client | has an open loan and late payments |
| `arailym.satybaldy41` | `satybaldy_arailym` | client | new client, joined on 9 December |

### Demo Scenario

1. Log in as `adil.nurpeisov19`, make a transfer and apply for a loan.
2. Try to open `/staff/customers/`: a client gets **403**.
3. Log in as `admin_miir`, find the transfer in **Transactions**, approve the loan in **Loans**.
4. Open **Dashboard** and press **Refresh**: the volume, the loan portfolio and the charts change.
5. As a client, press the chat button in the bottom right corner and write to support. As an admin, open
   **Support**: the conversation has a red badge; answer it, and the reply appears in the client's window.
6. Press the moon button in the top bar to switch to the dark theme; the choice is remembered.

### Database Scripts

`backup/` already holds the whole database. To build it step by step instead, run the files in `database/` in this
order: `01_schema.sql`, `02_data.sql`, `03_alter_update_delete.sql`, `04_functions_procedures_triggers.sql`,
`07_views.sql`. `05_transactions_and_roles.sql` and `06_queries.sql` are for the live demonstration; file 05
contains errors on purpose (rollback examples), so run it block by block.

## Project Structure

```
Bank_Management_System/
├── backup/        pg_dump backup of the full database
├── client/        Client Panel (Django app)
├── config/        Django settings and main URLs
├── core/          models, login, registration, role checks, sync_users command
├── dashboard/     analytics dashboard; all SQL in dashboard/queries.py
├── database/      SQL scripts 01–07
├── docs/          ER diagram
├── staff/         Admin Panel (Django app)
├── support/       support chat between clients and admins (Django app)
├── static/        static files
├── templates/     HTML pages (Bootstrap 5, Chart.js)
├── benchmark.py   one-command start that checks every step
├── HOW_TO_RUN.md  start commands and all demo logins
├── manage.py
├── requirements.txt
├── Dockerfile
├── docker-compose.yml
└── .env.example
```

## Project Report

The sections below are the written report of the project.

## Introduction

A bank keeps a large amount of connected data: customers, their accounts and cards, every deposit, withdrawal and transfer, and loans with long payment schedules. If this data is stored badly, balances drift away from the operations that produced them, the same customer appears with two phone numbers, and nobody can say how much money a branch really holds. A relational database solves these problems when its structure follows the rules of normalization and when the most important business rules are enforced by the database itself.

The goal of this project is to design and build a PostgreSQL database for a fictional retail bank, Pi-bank, and a web application that lets bank staff and customers work with it through separate, protected interfaces. The project was completed by a team of four students: Imatai Sultangali, Miir Yerassyl, Assyl Bakdaulet, and Iliyas Anuarbekov. The name of the bank comes from the number π ≈ 3.14.

The objectives of the project were to:

1. describe the subject area, the users of the system and their roles;
2. design a database of at least seven related tables and bring it to third normal form (3NF);
3. create the tables with keys and constraints and fill them with realistic test data;
4. write 30 SQL queries that answer practical questions about the bank;
5. move key business rules into the database with functions, procedures, triggers, transactions and access roles;
6. build a web application with an Admin Panel, a Client Panel and an analytical dashboard;
7. prepare three analytical reports and draw conclusions from them.

The rest of the report follows these objectives in order. All SQL results shown in the report are the real output of the project database after the scripts `01_schema.sql` to `05_transactions_and_roles.sql` were run.

## Subject Area and Functional Requirements

### The Bank and Its Users

Pi-bank has five branches: two in Almaty and one each in Astana, Shymkent and Karaganda. Each customer belongs to a home branch and can hold several accounts of different types (current, savings, term deposit, student, and a US dollar account). Debit and credit cards are linked to accounts. Customers move money between accounts, and they can apply for loans from five loan products. Bank employees review the applications, approve or reject them and handle cash at the counter.

**Table 1.** *Users of the System and Their Roles*

| Role | Who | What the role can do |
|---|---|---|
| Admin | Bank employee with a login (system administrator) | Manage customers, accounts, branches, account types and loan products; see all transactions; approve or reject loans; run cash operations; open the analytical dashboard; answer the support chat |
| Client | Bank customer | Register and log in; see own accounts, cards and history; transfer money; apply for a loan and see its schedule; edit contact details; write to the support chat |

### Main Entities and Business Rules

The system works with eleven entities: branches, employees, customers, user logins, account types, accounts, cards, transactions, loan products, loans and loan payments. The following business rules come from the subject area and are enforced in the database:

- an account balance can never be negative, and every operation amount must be positive;
- a customer's IIN (national identification number) has exactly 12 digits and is unique;
- a frozen or closed account can neither send nor receive money;
- a loan cannot be larger or longer than its loan product allows;
- an approved loan must record the employee who approved it;
- a client may see and change only their own data, and never the staff functions.

### Examples of Operations

**Table 2.** *Operations Performed in the System*

| # | Operation | Who | Database objects used |
|---|---|---|---|
| 1 | Register and open a current account | Client | customers, accounts, users |
| 2 | Transfer money to another account | Client | transfer_money procedure, apply_transaction trigger |
| 3 | Apply for a loan | Client | loans, check_loan trigger |
| 4 | Approve a loan and pay out the money | Admin | approve_loan procedure, loan_payments |
| 5 | Deposit or withdraw cash at the counter | Admin | transactions, apply_transaction trigger |
| 6 | Freeze or close an account | Admin | accounts (status) |
| 7 | Review branch, loan and customer analytics | Admin | three report views, dashboard queries |

## Database Design

### Entities and Relationships

The final schema contains 11 tables connected by 16 foreign keys. Table 3 lists the relationships. Most of them are one-to-many; the link between a login and a customer or employee is one-to-one, which a UNIQUE constraint on the foreign key enforces. A transaction refers to two accounts: a deposit has no source account and a withdrawal has no target account, so both foreign keys allow NULL.

**Table 3.** *Relationships Between Tables*

| Parent table | Child table (foreign key) | Cardinality |
|---|---|---|
| branches | employees (branch_id) | 1 : many |
| branches | customers (branch_id) | 1 : many |
| branches | accounts (branch_id) | 1 : many |
| customers | accounts (customer_id) | 1 : many |
| customers | loans (customer_id) | 1 : many |
| customers | users (customer_id) | 1 : 0..1 |
| employees | users (employee_id) | 1 : 0..1 |
| employees | transactions (employee_id) | 0..1 : many |
| employees | loans (approved_by) | 0..1 : many |
| account_types | accounts (account_type_id) | 1 : many |
| accounts | cards (account_id) | 1 : many |
| accounts | transactions (from_account_id) | 0..1 : many |
| accounts | transactions (to_account_id) | 0..1 : many |
| accounts | loans (account_id) | 1 : many |
| loan_types | loans (loan_type_id) | 1 : many |
| loans | loan_payments (loan_id) | 1 : many |

Figure 1 shows the entity-relationship (ER) diagram of the final structure, drawn in Lucidchart in crow's foot notation. Two bars mean "exactly one", a circle with a crow's foot means "zero or many", and a circle with a bar means "zero or one".

**Figure 1.** *ER Diagram of the Bank Management System (3NF)*

![ER Diagram of the Bank Management System (3NF)](docs/er_diagram.png)

*Note.* PK = primary key, FK = foreign key. The editable diagram is in the Lucidchart document "Bank Management System — ER Diagram (3NF)".

### Normalization

Normalization splits data into tables so that every fact is stored once (Codd, 1970). It relies on functional dependencies: A → B means that the value of A determines the value of B. For example, a customer's IIN determines their name. We started from one unnormalized table and moved through first, second and third normal form, as described by Elmasri and Navathe (2016).

#### Unnormalized Form (UNF)

Imagine that the bank keeps everything in one spreadsheet, one row per customer, with lists of accounts, balances and cards inside cells (Table 4).

**Table 4.** *Starting Table BANK_DATA in Unnormalized Form*

| customer_iin | customer_name | branch_name | branch_address | accounts | balances | cards | loans |
|---|---|---|---|---|---|---|---|
| 990101300123 | Aigerim Sadykova | Almaty Central | Zhandosov St 55 | KZ001, KZ002 | 450000, 1200000 | 4400 1111 2222 3333 (debit) | Mortgage 15 000 000 / 240 months / 14.5% |
| 850512400456 | Erlan Akhmetov | Almaty Central | Zhandosov St 55 | KZ003 | 80000 | two cards | — |
| 010920500789 | Daniyar Zhumabayev | Astana | Mangilik El Ave 20 | KZ004, KZ005, KZ006 | 120000, 300000, 2500 | — | Consumer 1 000 000 / 24 months / 19% |

*Note.* Columns customer_phone, branch_city and account_types are left out to fit the page; they repeat in the same way.

This table has repeating groups (lists of accounts, balances and cards), non-atomic values (a full name in one cell, four loan facts in one cell), duplicated branch data, and no key that another table could use to point to one account.

#### First Normal Form (1NF)

To reach 1NF we made every value atomic: the name was split into first_name and last_name, the account lists were turned into one row per account, and the loan text was split into separate columns. Cards and loan payments form their own repeating groups, so they became separate tables. The result is three relations:

- *ACCOUNTS_1NF* (**account_number**, customer_iin, first_name, last_name, phone, branch_name, branch_city, branch_address, account_type, type_interest_rate, min_balance, balance)
- *CARDS_1NF* (**card_number**, account_number, card_type, expiry_date)
- *LOAN_PAYMENTS_1NF* (**loan_no, payment_no**, customer_iin, loan_type, type_rate, max_amount, max_term_months, amount, term_months, interest_rate, due_date, payment_amount, payment_status)

Keys are shown in bold. The data can now be searched with a plain WHERE clause, but the repetition grew: Daniyar's name and phone, and the Astana branch address, are now written three times, once per account.

#### Second Normal Form (2NF)

A relation is in 2NF when it is in 1NF and no non-key attribute depends on only part of a composite key. ACCOUNTS_1NF and CARDS_1NF have simple keys, so a partial dependency is impossible and they are already in 2NF. LOAN_PAYMENTS_1NF has the composite key (loan_no, payment_no), and Table 5 shows its dependencies.

**Table 5.** *Functional Dependencies in LOAN_PAYMENTS_1NF*

| Dependency | Type |
|---|---|
| (loan_no, payment_no) → due_date, payment_amount, payment_status | Full: the values belong to one payment of one loan |
| loan_no → customer_iin, loan_type, type_rate, max_amount, max_term_months, amount, term_months, interest_rate | Partial: these depend on the loan only |

Because of the partial dependency, the amount and rate of a 240-month mortgage would be stored 240 times. We split the relation into LOANS_2NF (**loan_no**, customer_iin, loan_type, type_rate, max_amount, max_term_months, amount, term_months, interest_rate) and LOAN_PAYMENTS_2NF (**loan_no, payment_no**, due_date, payment_amount, payment_status), where loan_no is a foreign key to LOANS_2NF.

#### Third Normal Form (3NF)

A relation is in 3NF when it is in 2NF and no non-key attribute depends on another non-key attribute. Table 6 lists the transitive dependencies we found and the tables created to remove them.

**Table 6.** *Transitive Dependencies Removed in 3NF*

| Relation | Transitive chain | New table |
|---|---|---|
| ACCOUNTS_1NF | account_number → customer_iin → first_name, last_name, phone | customers |
| ACCOUNTS_1NF | account_number → branch_name → branch_city, branch_address | branches |
| ACCOUNTS_1NF | account_number → account_type → type_interest_rate, min_balance | account_types |
| LOANS_2NF | loan_no → loan_type → type_rate, max_amount, max_term_months | loan_types |

The column interest_rate stays in the loans table on purpose. It is the contract rate, fixed on the day the loan is issued; if the bank later changes the base rate of the product, old loans keep their rate. It therefore depends on the loan itself, not on the loan product. After the split, text keys were replaced with surrogate SERIAL keys (customer_id, branch_id, account_id and so on), which are shorter, join faster and never change. IIN, account number and card number remain in their tables as UNIQUE columns. Three more entities that the system needs were added: employees, transactions and users.

**Table 7.** *Final Structure in Third Normal Form*

| Table | Primary key | Foreign keys |
|---|---|---|
| branches | branch_id | — |
| employees | employee_id | branch_id → branches |
| customers | customer_id | branch_id → branches |
| users | user_id | customer_id → customers; employee_id → employees |
| account_types | account_type_id | — |
| accounts | account_id | customer_id → customers; account_type_id → account_types; branch_id → branches |
| cards | card_id | account_id → accounts |
| transactions | transaction_id | from_account_id, to_account_id → accounts; employee_id → employees |
| loan_types | loan_type_id | — |
| loans | loan_id | customer_id → customers; loan_type_id → loan_types; account_id → accounts; approved_by → employees |
| loan_payments | payment_id | loan_id → loans |

#### Anomalies Removed by Normalization

**Table 8.** *Anomalies in the Starting Table and How 3NF Removes Them*

| Anomaly | Example in UNF / 1NF | Solution in 3NF |
|---|---|---|
| Insertion | A new branch in Shymkent cannot be recorded until it has a customer with an account, because a row without an account has no key. The same is true for a new loan product nobody has taken yet. | The branch is inserted into branches and the product into loan_types; no customer or loan is needed. |
| Update | When the Almaty Central branch moves, its address must be changed in every row of every account of that branch. Missing one row leaves the branch with two addresses. | The address is stored once in branches; one UPDATE changes it everywhere. |
| Deletion | When Erlan closes his only account KZ003, deleting the row also deletes his IIN and phone, and the bank loses the customer. | The account row is removed (in practice its status becomes 'closed'); the customer stays in customers. |

Redundancy dropped as well: in 1NF the data of one customer with three accounts was written three times, and in 3NF it is written once. PostgreSQL now protects integrity by itself: a foreign key does not allow an account for a customer who does not exist, and a UNIQUE constraint does not allow two customers with the same IIN.

## Database Implementation

### Tables, Data Types and Constraints

The tables are created by the script `01_schema.sql`. Money is stored as NUMERIC(14,2), which keeps exact kopeck-level values, unlike floating-point types. Dates and times use DATE and TIMESTAMP. Text uses VARCHAR with a length limit, and fixed-length codes such as the IIN, the currency and the card number use CHAR. Table 9 summarizes the constraints.

**Table 9.** *Constraints Used in the Schema*

| Constraint | Where it is used |
|---|---|
| PRIMARY KEY | All 11 tables, SERIAL surrogate keys |
| FOREIGN KEY | 16 references (see Table 3) |
| NOT NULL | Names, IIN, amounts, dates, statuses, all required foreign keys |
| UNIQUE | customers.iin, customers.phone, customers.email, accounts.account_number, cards.card_number, users.username, employees.email, names of branches, account types and loan products |
| CHECK | balance >= 0; amount > 0; salary > 0; IIN matches ^[0-9]{12}$; role IN ('admin', 'client'); every status IN (...); loan term and limits > 0 |
| DEFAULT | status 'active' / 'pending' / 'completed' / 'scheduled'; currency 'KZT'; created_at now(); opened_date CURRENT_DATE; balance 0 |

The definition of the accounts table shows how these constraints look in code:

```sql
CREATE TABLE accounts (
    account_id      SERIAL PRIMARY KEY,
    account_number  VARCHAR(20) NOT NULL UNIQUE,
    customer_id     INT NOT NULL REFERENCES customers(customer_id),
    account_type_id INT NOT NULL REFERENCES account_types(account_type_id),
    branch_id       INT NOT NULL REFERENCES branches(branch_id),
    balance         NUMERIC(14,2) NOT NULL DEFAULT 0 CHECK (balance >= 0),
    currency        CHAR(3) NOT NULL DEFAULT 'KZT',
    status VARCHAR(10) NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'frozen', 'closed')),
    opened_at       TIMESTAMP NOT NULL DEFAULT now(),
    closed_at       TIMESTAMP
);
```

### Test Data

The script `02_data.sql` fills the database with 1,188 rows (Table 10). The data was generated so that it stays consistent: every account balance equals the sum of its completed incoming operations minus its outgoing operations, which query A5 confirms. Transactions cover November 2025 to December 2026, so monthly charts and ROLLUP results have data in every month. Some values are left empty on purpose (6 customers without an email, 4 without an address) and some operations failed or are pending, so that queries with IS NULL and CASE have something to find. Among the 19 employees are the four members of the project team, who work as system administrators; they are the only employees with a login, so they are the admins of the site. Every customer has a client login, and three customers joined on 9 December and have new accounts.

**Table 10.** *Number of Test Rows per Table*

| Table | Rows | Table | Rows |
|---|---:|---|---:|
| branches | 5 | accounts | 83 |
| employees | 19 | cards | 66 |
| customers | 43 | transactions | 738 |
| users | 47 | loan_types | 5 |
| account_types | 5 | loans | 26 |
|   |   | loan_payments | 151 |
| Total |   |   | 1,188 |

### Changing the Structure and the Data

The script `03_alter_update_delete.sql` shows how the structure and the data change after creation. Table 11 lists the statements and what PostgreSQL reported.

**Table 11.** *ALTER TABLE, UPDATE and DELETE Statements*

| Statement | Purpose | Result |
|---|---|---|
| ALTER TABLE customers ADD COLUMN risk_level | New column with DEFAULT 'low' and a CHECK | ALTER TABLE |
| ALTER TABLE transactions ADD COLUMN is_foreign | Flag for currency operations | ALTER TABLE |
| ALTER TABLE branches RENAME COLUMN (twice) | Rename a column and rename it back | ALTER TABLE |
| UPDATE customers SET risk_level = 'high' | Customers with a late loan payment | UPDATE 9 |
| UPDATE loan_types SET interest_rate + 0.5 | Raise the consumer loan base rate | UPDATE 1 |
| UPDATE cards SET status = 'expired' | Expired cards still marked active | UPDATE 0 |
| DELETE FROM cards WHERE status = 'expired' | Remove expired cards | DELETE 6 |
| DELETE FROM transactions (failed, older than 6 months) | Clean up old failed operations | DELETE 8 |

*Note.* UPDATE 0 is expected: the test data already marks every past-due card as expired.

## SQL Queries

Thirty queries answer practical questions about the bank. They are grouped into the four categories required by the assignment (Table 12). Each query below has its task, the SQL code, a short explanation and the result. Long results show the first rows and, for grouping queries, the last rows with the totals. The code is in `06_queries.sql`.

**Table 12.** *Query Categories*

| Category | Queries | Techniques |
|---|---|---|
| Basic | B1–B10 (10) | WHERE, AND, OR, BETWEEN, IN, ILIKE, IS NULL, IS NOT NULL, ORDER BY, LIMIT, OFFSET, calculated fields, CASE WHEN, date and string functions |
| JOIN and aggregation | J1–J8 (8) | INNER, LEFT, RIGHT, FULL OUTER and CROSS JOIN; COUNT, SUM, AVG, COUNT(DISTINCT), conditional aggregation, GROUP BY, HAVING, INTERSECT |
| Analytical | A1–A5 (5) | CTE (WITH), subqueries, comparison with the average, deviations, repeated actions, UNION ALL |
| Advanced grouping | G1–G7 (7) | ROLLUP, CUBE, GROUPING SETS, GROUPING() |

Date functions used: EXTRACT, AGE, DATE_TRUNC, TO_CHAR, CURRENT_DATE and MAKE_DATE. String functions used: CONCAT, UPPER, LOWER, INITCAP, LENGTH and REGEXP_REPLACE.

### Basic Queries

#### B1. Customers Without an Email

**Task.** The bank wants to send e-statements. Find customers who have no email on file so staff can call them.

```sql
SELECT customer_id,
       CONCAT(first_name, ' ', last_name) AS full_name,
       phone
FROM customers
WHERE email IS NULL
ORDER BY last_name;
```

**Explanation.** IS NULL finds the missing emails. CONCAT joins first and last name into one column.

**Table 13.** *Result of Query B1*

| customer_id | full_name | phone |
|---:|---|---|
| 11 | Nursultan Abdrakhmanov | +77070789987 |
| 18 | Malika Abdrakhmanova | +77021332433 |
| 39 | Marat Akhmetov | +77011861671 |
| 4 | Kamila Akhmetova | +77040726097 |
| 32 | Kamshat Kassenova | +77010658449 |
| 25 | Bekzat Mukanov | +77014583896 |

*Note.* 6 rows.

#### B2. Mid-range Active Accounts

**Task.** Show active KZT accounts with a balance between 100 000 and 500 000, largest first.

```sql
SELECT account_number, balance, status
FROM accounts
WHERE currency = 'KZT'
  AND status = 'active'
  AND balance BETWEEN 100000 AND 500000
ORDER BY balance DESC
LIMIT 10;
```

**Explanation.** BETWEEN includes both limits. AND combines three conditions; ORDER BY ... DESC with LIMIT gives the top 10.

**Table 14.** *Result of Query B2*

| account_number | balance | status |
|---|---:|---|
| KZ92PIB000000000037 | 500000.00 | active |
| KZ89PIB000000000044 | 500000.00 | active |
| KZ90PIB000000000065 | 500000.00 | active |
| KZ92PIB000000000067 | 500000.00 | active |
| KZ91PIB000000000006 | 500000.00 | active |
| KZ89PIB000000000054 | 487000.00 | active |
| KZ95PIB000000000030 | 455000.00 | active |
| KZ93PIB000000000058 | 452000.00 | active |
| KZ87PIB000000000072 | 438000.00 | active |
| KZ87PIB000000000042 | 429000.00 | active |

*Note.* 10 rows.

#### B3. Search Customers by Name

**Task.** An operator types part of a name. Find customers whose last name starts with 'sadyk' or whose first name contains 'ar', ignoring letter case.

```sql
SELECT customer_id, first_name, last_name, phone
FROM customers
WHERE last_name ILIKE 'sadyk%'
   OR first_name ILIKE '%ar%'
ORDER BY last_name, first_name;
```

**Explanation.** ILIKE is a case-insensitive LIKE. % stands for any characters. OR returns rows that match either pattern.

**Table 15.** *Result of Query B3*

| customer_id | first_name | last_name | phone |
|---:|---|---|---|
| 39 | Marat | Akhmetov | +77011861671 |
| 15 | Sanzhar | Ismailov | +77083343091 |
| 3 | Daniyar | Kassenov | +77080224935 |
| 6 | Aruzhan | Kassenova | +77096820486 |
| 24 | Inkar | Kassenova | +77071581409 |
| 22 | Ayala | Sadykova | +77053760716 |
| 8 | Dinara | Sadykova | +77080180947 |
| 14 | Togzhan | Sadykova | +77091890761 |
| 41 | Arailym | Satybaldy | +77015550141 |
| 29 | Askar | Tokayev | +77050924228 |
| 37 | Yernar | Tokayev | +77057815518 |
| 12 | Zarina | Zhumabayeva | +77076896901 |

*Note.* 12 rows.

#### B4. Failed and Pending Money Movements

**Task.** Find withdrawals and transfers that did not complete, to check them with customers.

```sql
SELECT transaction_id, transaction_type, amount, status, description,
       TO_CHAR(created_at, 'DD.MM.YYYY HH24:MI') AS created
FROM transactions
WHERE transaction_type IN ('withdrawal', 'transfer')
  AND status IN ('failed', 'pending')
ORDER BY created_at DESC;
```

**Explanation.** IN replaces several OR conditions. TO_CHAR formats the timestamp into a readable date.

**Table 16.** *Result of Query B4*

| transaction_id | transaction_type | amount | status | description | created |
|---:|---|---:|---|---|---|
| 730 | transfer | 15000.00 | pending | Awaiting confirmation | 09.12.2026 17:18 |
| 729 | transfer | 15000.00 | pending | Awaiting confirmation | 09.12.2026 16:32 |
| 728 | transfer | 15000.00 | pending | Awaiting confirmation | 09.12.2026 16:27 |
| 727 | transfer | 15000.00 | pending | Awaiting confirmation | 09.12.2026 16:12 |
| 632 | transfer | 80000.00 | failed | Insufficient funds | 16.11.2026 20:27 |
| 618 | withdrawal | 20000.00 | failed | Insufficient funds | 10.11.2026 09:50 |
| 603 | transfer | 5000.00 | failed | Insufficient funds | 04.11.2026 14:19 |
| 553 | withdrawal | 60000.00 | failed | Insufficient funds | 05.10.2026 09:00 |
| 514 | withdrawal | 15000.00 | failed | Insufficient funds | 07.09.2026 08:52 |
| 451 | transfer | 80000.00 | failed | Insufficient funds | 06.08.2026 17:51 |
| 414 | transfer | 80000.00 | failed | Insufficient funds | 13.07.2026 18:06 |
| 372 | transfer | 80000.00 | failed | Insufficient funds | 27.06.2026 16:09 |

*Note.* 12 rows.

#### B5. Account Balance Category

**Task.** Label every active KZT account as VIP, Standard or Basic by its balance.

```sql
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
```

**Explanation.** CASE WHEN checks conditions from top to bottom and returns the first match, so the order of the WHEN lines matters.

**Table 17.** *Result of Query B5*

| account_number | balance | category |
|---|---:|---|
| KZ91PIB000000000036 | 2346000.00 | VIP |
| KZ91PIB000000000026 | 1389000.00 | VIP |
| KZ89PIB000000000024 | 1221000.00 | VIP |
| KZ92PIB000000000027 | 1180000.00 | VIP |
| KZ91PIB000000000046 | 1152000.00 | VIP |
| KZ86PIB000000000021 | 1126000.00 | VIP |
| KZ86PIB000000000031 | 1125000.00 | VIP |
| KZ89PIB000000000034 | 1070000.00 | VIP |
| KZ95PIB000000000060 | 1069000.00 | VIP |
| KZ87PIB000000000022 | 1000000.00 | VIP |

*Note.* 10 rows.

#### B6. Older Customers of the Almaty Branches

**Task.** List customers older than 40 who are served by the two Almaty branches (branch_id 1 and 2).

```sql
SELECT CONCAT(first_name, ' ', last_name) AS full_name,
       birth_date,
       EXTRACT(YEAR FROM AGE(CURRENT_DATE, birth_date)) AS age
FROM customers
WHERE branch_id IN (1, 2)
  AND AGE(CURRENT_DATE, birth_date) > INTERVAL '40 years'
ORDER BY birth_date;
```

**Explanation.** AGE returns the time between two dates; EXTRACT(YEAR ...) takes the full years from it. CURRENT_DATE is today.

**Table 18.** *Result of Query B6*

| full_name | birth_date | age |
|---|---|---:|
| Aisha Zhumabayeva | 1966-03-22 | 60 |
| Togzhan Sadykova | 1969-02-19 | 57 |
| Miras Serikov | 1969-05-03 | 57 |
| Galym Ismailov | 1969-12-03 | 57 |
| Zhandos Abdrakhmanov | 1972-12-09 | 54 |
| Inkar Kassenova | 1974-04-15 | 52 |
| Bekzat Mukanov | 1975-06-20 | 51 |
| Sanzhar Ismailov | 1976-02-13 | 50 |
| Rauan Akhmetov | 1982-06-20 | 44 |
| Aigerim Akhmetova | 1982-11-21 | 44 |
| Zarina Zhumabayeva | 1984-02-06 | 42 |
| Nurbol Akhmetov | 1985-05-16 | 41 |

*Note.* 12 rows.

#### B7. Masked Card Numbers

**Task.** Show active cards expiring in 2027 with the number masked, the way it appears in the mobile app.

```sql
SELECT card_id,
       REGEXP_REPLACE(card_number, '^(\d{4})\d{8}(\d{4})$', '\1 **** **** \2') AS masked_number,
       UPPER(card_type) AS card_type,
       expiry_date
FROM cards
WHERE status = 'active'
  AND EXTRACT(YEAR FROM expiry_date) = 2027
ORDER BY expiry_date;
```

**Explanation.** REGEXP_REPLACE keeps the first 4 and last 4 digits and hides the middle 8. UPPER changes the card type to capital letters.

**Table 19.** *Result of Query B7*

| card_id | masked_number | card_type | expiry_date |
|---:|---|---|---|
| 7 | 4400 \*\*\*\* \*\*\*\* 5236 | DEBIT | 2027-02-28 |
| 51 | 5500 \*\*\*\* \*\*\*\* 1401 | CREDIT | 2027-02-28 |
| 49 | 4400 \*\*\*\* \*\*\*\* 5877 | DEBIT | 2027-05-28 |
| 14 | 5500 \*\*\*\* \*\*\*\* 9929 | CREDIT | 2027-05-28 |
| 59 | 4400 \*\*\*\* \*\*\*\* 6590 | DEBIT | 2027-06-28 |
| 53 | 4400 \*\*\*\* \*\*\*\* 5276 | DEBIT | 2027-07-28 |
| 57 | 5500 \*\*\*\* \*\*\*\* 5611 | CREDIT | 2027-07-28 |
| 32 | 5500 \*\*\*\* \*\*\*\* 7431 | CREDIT | 2027-09-28 |
| 29 | 4400 \*\*\*\* \*\*\*\* 5962 | DEBIT | 2027-09-28 |
| 27 | 5500 \*\*\*\* \*\*\*\* 2468 | CREDIT | 2027-12-28 |
| 9 | 4400 \*\*\*\* \*\*\*\* 2658 | DEBIT | 2027-12-28 |

*Note.* 11 rows.

#### B8. Second Page of the Transaction History

**Task.** The app shows the transaction history 10 rows per page. Get page 2 (rows 11 to 20), newest first.

```sql
SELECT transaction_id, transaction_type, amount,
       TO_CHAR(created_at, 'DD Mon YYYY') AS date
FROM transactions
WHERE status = 'completed'
ORDER BY created_at DESC
LIMIT 10 OFFSET 10;
```

**Explanation.** OFFSET 10 skips the first page and LIMIT 10 takes the next ten rows. This is how pagination works in the GUI.

**Table 20.** *Result of Query B8*

| transaction_id | transaction_type | amount | date |
|---:|---|---:|---|
| 732 | deposit | 20000.00 | 09 Dec 2026 |
| 731 | deposit | 150000.00 | 09 Dec 2026 |
| 726 | withdrawal | 3000.00 | 08 Dec 2026 |
| 725 | withdrawal | 5000.00 | 08 Dec 2026 |
| 724 | deposit | 50000.00 | 08 Dec 2026 |
| 723 | withdrawal | 40000.00 | 08 Dec 2026 |
| 722 | transfer | 30000.00 | 08 Dec 2026 |
| 721 | deposit | 20000.00 | 08 Dec 2026 |
| 720 | deposit | 50000.00 | 08 Dec 2026 |
| 719 | transfer | 12000.00 | 08 Dec 2026 |

*Note.* 10 rows.

#### B9. Large or Auto Loans with Yearly Interest

**Task.** For approved loans that are over 1 000 000 KZT or are auto loans (loan_type_id = 3), show the term in years and the approximate interest for one year.

```sql
SELECT loan_id, amount, interest_rate, term_months,
       ROUND(term_months / 12.0, 1)              AS term_years,
       ROUND(amount * interest_rate / 100, 0)    AS yearly_interest
FROM loans
WHERE status = 'approved'
  AND (amount > 1000000 OR loan_type_id = 3)
ORDER BY yearly_interest DESC;
```

**Explanation.** Two calculated fields are built from existing columns. Brackets around the OR make it run before AND.

**Table 21.** *Result of Query B9*

| loan_id | amount | interest_rate | term_months | term_years | yearly_interest |
|---:|---:|---:|---:|---:|---:|
| 22 | 20000000.00 | 15.00 | 36 | 3.0 | 3000000 |
| 3 | 12000000.00 | 18.00 | 36 | 3.0 | 2160000 |
| 8 | 8000000.00 | 16.50 | 60 | 5.0 | 1320000 |
| 15 | 5000000.00 | 18.50 | 48 | 4.0 | 925000 |
| 16 | 3000000.00 | 19.50 | 12 | 1.0 | 585000 |
| 18 | 3000000.00 | 19.00 | 36 | 3.0 | 570000 |
| 26 | 3000000.00 | 19.00 | 36 | 3.0 | 570000 |
| 23 | 2000000.00 | 19.00 | 60 | 5.0 | 380000 |
| 14 | 3000000.00 | 9.00 | 36 | 3.0 | 270000 |

*Note.* 9 rows.

#### B10. Customers with an Address, Registered in 2024

**Task.** Find customers who registered in 2024 and have an address, with the length of their name for a card printing check.

```sql
SELECT INITCAP(LOWER(first_name || ' ' || last_name)) AS full_name,
       LENGTH(first_name || ' ' || last_name)       AS name_length,
       address,
       DATE_TRUNC('month', registered_at)::DATE      AS registration_month
FROM customers
WHERE address IS NOT NULL
  AND EXTRACT(YEAR FROM registered_at) = 2024
ORDER BY registered_at
LIMIT 10;
```

**Explanation.** IS NOT NULL keeps rows that have an address. DATE_TRUNC cuts the date to the first day of the month; LENGTH counts characters.

**Table 22.** *Result of Query B10*

| full_name | name_length | address | registration_month |
|---|---:|---|---|
| Diana Nurpeisova | 16 | Karaganda, Raiymbek St 248 | 2024-01-01 |
| Alisher Ismailov | 16 | Astana, Al-Farabi St 225 | 2024-01-01 |
| Akbota Abdrakhmanova | 20 | Karaganda, Kabanbay Batyr St 170 | 2024-02-01 |
| Zarina Zhumabayeva | 18 | Almaty, Raiymbek St 241 | 2024-03-01 |
| Askar Tokayev | 13 | Shymkent, Raiymbek St 223 | 2024-03-01 |
| Aigerim Akhmetova | 17 | Almaty, Kabanbay Batyr St 128 | 2024-04-01 |
| Daniyar Kassenov | 16 | Almaty, Kabanbay Batyr St 58 | 2024-05-01 |
| Dias Mukanov | 12 | Astana, Al-Farabi St 185 | 2024-05-01 |
| Kamila Akhmetova | 16 | Almaty, Raiymbek St 121 | 2024-05-01 |
| Ainur Tokayeva | 14 | Astana, Al-Farabi St 92 | 2024-06-01 |

*Note.* 10 rows.

### JOIN Queries

#### J1. Customers with Two or More Accounts

**Task.** Which customers hold at least two accounts, and how much KZT do they keep in total?

```sql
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
```

**Explanation.** INNER JOIN keeps only customers with accounts. HAVING filters groups after GROUP BY; SUM(CASE ...) adds only the KZT balances.

**Table 23.** *Result of Query J1*

| customer_id | full_name | accounts | total_kzt |
|---:|---|---:|---:|
| 19 | Adil Nurpeisov | 2 | 2846000.00 |
| 14 | Togzhan Sadykova | 2 | 2569000.00 |
| 12 | Zarina Zhumabayeva | 3 | 2343000.00 |
| 13 | Miras Serikov | 2 | 2221000.00 |
| 16 | Ainur Tokayeva | 3 | 2017000.00 |
| 15 | Sanzhar Ismailov | 3 | 1641000.00 |
| 22 | Ayala Sadykova | 3 | 1635000.00 |
| 4 | Kamila Akhmetova | 2 | 1444000.00 |
| 31 | Zhandos Abdrakhmanov | 2 | 1219000.00 |
| 3 | Daniyar Kassenov | 2 | 1201000.00 |

*Note.* 10 rows.

#### J2. Customers Without Any Loan

**Task.** Find customers who have never applied for a loan. They are a target group for a loan offer.

```sql
SELECT c.customer_id,
       CONCAT(c.first_name, ' ', c.last_name) AS full_name,
       b.city
FROM customers c
JOIN branches b    ON b.branch_id = c.branch_id
LEFT JOIN loans l  ON l.customer_id = c.customer_id
WHERE l.loan_id IS NULL
ORDER BY b.city, full_name;
```

**Explanation.** LEFT JOIN keeps every customer; when there is no matching loan the loan columns are NULL, and WHERE l.loan_id IS NULL keeps exactly those customers.

**Table 24.** *Result of Query J2*

| customer_id | full_name | city |
|---:|---|---|
| 1 | Aigerim Akhmetova | Almaty |
| 5 | Alikhan Akhmetov | Almaty |
| 41 | Arailym Satybaldy | Almaty |
| 3 | Daniyar Kassenov | Almaty |
| 35 | Galym Ismailov | Almaty |
| 13 | Miras Serikov | Almaty |
| 11 | Nursultan Abdrakhmanov | Almaty |
| 21 | Rauan Akhmetov | Almaty |
| 43 | Saltanat Rakhimova | Almaty |
| ... | ... | ... |
| 20 | Tomiris Nurpeisova | Karaganda |
| 39 | Marat Akhmetov | Shymkent |
| 9 | Yerassyl Abdrakhmanov | Shymkent |

*Note.* 17 rows; the first 9 and the last 3 are shown.

#### J3. Demand for Every Loan Product

**Task.** How many applications and how much money does each loan product have, including products nobody has taken?

```sql
SELECT lt.type_name,
       COUNT(l.loan_id)              AS applications,
       COALESCE(SUM(l.amount), 0)    AS total_amount,
       ROUND(AVG(l.amount), 0)       AS avg_amount
FROM loans l
RIGHT JOIN loan_types lt ON lt.loan_type_id = l.loan_type_id
GROUP BY lt.type_name
ORDER BY applications DESC;
```

**Explanation.** RIGHT JOIN keeps every row of loan_types, the table on the right, so Mortgage appears even with no loans. COALESCE shows 0 instead of NULL; AVG of no rows stays NULL.

**Table 25.** *Result of Query J3*

| type_name | applications | total_amount | avg_amount |
|---|---:|---:|---:|
| Consumer | 15 | 26800000.00 | 1786667 |
| Auto | 6 | 45800000.00 | 7633333 |
| Education | 3 | 4500000.00 | 1500000 |
| Business | 2 | 13000000.00 | 6500000 |
| Mortgage | 0 | 0 | NULL |

*Note.* 5 rows.

#### J4. Customers and Staff Per Branch

**Task.** Compare the number of customers and employees in each branch to see the workload per employee.

```sql
SELECT COALESCE(c.branch_id, e.branch_id)                  AS branch_id,
       COALESCE(c.customers, 0)                            AS customers,
       COALESCE(e.employees, 0)                            AS employees,
       ROUND(COALESCE(c.customers, 0)::NUMERIC / NULLIF(e.employees, 0), 1) AS customers_per_employee
FROM (SELECT branch_id, COUNT(*) AS customers FROM customers GROUP BY branch_id) c
FULL OUTER JOIN
     (SELECT branch_id, COUNT(*) AS employees FROM employees GROUP BY branch_id) e
     ON c.branch_id = e.branch_id
ORDER BY branch_id;
```

**Explanation.** FULL OUTER JOIN keeps branches that appear in either list, even if a branch had customers but no staff or the reverse. NULLIF avoids division by zero.

**Table 26.** *Result of Query J4*

| branch_id | customers | employees | customers_per_employee |
|---:|---:|---:|---:|
| 1 | 13 | 7 | 1.9 |
| 2 | 9 | 3 | 3.0 |
| 3 | 13 | 3 | 4.3 |
| 4 | 4 | 3 | 1.3 |
| 5 | 4 | 3 | 1.3 |

*Note.* 5 rows.

#### J5. Branch x Account Type Matrix

**Task.** Show every combination of branch and account type with the number of accounts, including combinations with zero accounts.

```sql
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
```

**Explanation.** CROSS JOIN builds all 5 x 5 = 25 pairs. LEFT JOIN then counts the accounts for each pair, so empty pairs show 0.

**Table 27.** *Result of Query J5*

| branch_name | type_name | accounts |
|---|---|---:|
| Pi-bank Almaty Central | Currency USD | 1 |
| Pi-bank Almaty Central | Current | 13 |
| Pi-bank Almaty Central | Savings | 4 |
| Pi-bank Almaty Central | Student | 3 |
| Pi-bank Almaty Central | Term Deposit | 6 |
| Pi-bank Almaty Medeu | Currency USD | 3 |
| Pi-bank Almaty Medeu | Current | 9 |
| Pi-bank Almaty Medeu | Savings | 2 |
| Pi-bank Almaty Medeu | Student | 3 |
| ... | ... | ... |
| Pi-bank Astana | Savings | 4 |
| Pi-bank Astana | Student | 1 |
| Pi-bank Astana | Term Deposit | 0 |

*Note.* 15 rows; the first 9 and the last 3 are shown.

#### J6. Branch Money Flow in 2026

**Task.** For each branch, show deposits, withdrawals and the number of different active customers in 2026. Keep branches with more than 50 operations.

```sql
SELECT b.branch_name,
       COUNT(*) AS operations,
       COUNT(DISTINCT a.customer_id) AS active_customers,
       SUM(CASE WHEN t.transaction_type = 'deposit' THEN t.amount ELSE 0 END) AS deposits,
       SUM(CASE WHEN t.transaction_type = 'withdrawal' THEN t.amount ELSE 0 END) AS withdrawals
FROM transactions t
JOIN accounts a ON a.account_id = COALESCE(t.to_account_id, t.from_account_id)
JOIN branches b ON b.branch_id = a.branch_id
WHERE t.status = 'completed'
  AND t.created_at >= '2026-01-01'
GROUP BY b.branch_name
HAVING COUNT(*) > 50
ORDER BY deposits DESC;
```

**Explanation.** COUNT(DISTINCT ...) counts each customer once. Conditional aggregation SUM(CASE ...) splits one amount column into deposits and withdrawals.

**Table 28.** *Result of Query J6*

| branch_name | operations | active_customers | deposits | withdrawals |
|---|---:|---:|---:|---:|
| Pi-bank Almaty Central | 205 | 13 | 6905000.00 | 1062000.00 |
| Pi-bank Almaty Medeu | 137 | 9 | 5300000.00 | 824000.00 |
| Pi-bank Astana | 179 | 13 | 4795500.00 | 1088000.00 |
| Pi-bank Shymkent | 79 | 4 | 2140000.00 | 384000.00 |
| Pi-bank Karaganda | 59 | 4 | 1577500.00 | 206000.00 |

*Note.* 5 rows.

#### J7. Loan Decisions by Employee

**Task.** How many loan applications did each employee decide, and what share did they approve?

```sql
SELECT CONCAT(e.first_name, ' ', e.last_name) AS employee,
       e.position,
       COUNT(l.loan_id) AS decisions,
       SUM(CASE WHEN l.status IN ('approved', 'closed') THEN 1 ELSE 0 END) AS approved,
       ROUND(100.0 * SUM(CASE WHEN l.status IN ('approved', 'closed') THEN 1 ELSE 0 END)
             / COUNT(l.loan_id), 0) AS approval_rate_pct
FROM employees e
JOIN loans l ON l.approved_by = e.employee_id
GROUP BY e.employee_id, e.first_name, e.last_name, e.position
HAVING COUNT(l.loan_id) >= 1
ORDER BY decisions DESC;
```

**Explanation.** The join goes through approved_by, the foreign key to the employee who decided. The approval rate is a calculated share in percent.

**Table 29.** *Result of Query J7*

| employee | position | decisions | approved | approval_rate_pct |
|---|---|---:|---:|---:|
| Timur Bekov | Branch Manager | 5 | 3 | 60 |
| Arman Seitkali | Branch Manager | 5 | 4 | 80 |
| Saule Kassymova | Branch Manager | 3 | 2 | 67 |
| Aibek Nurlanov | Branch Manager | 3 | 2 | 67 |
| Gulnara Mukhanova | Credit Officer | 2 | 2 | 100 |
| Aliya Tulegenova | Credit Officer | 1 | 1 | 100 |
| Madina Zhakupova | Credit Officer | 1 | 1 | 100 |
| Nurlan Abenov | Credit Officer | 1 | 1 | 100 |
| Ruslan Iskakov | Credit Officer | 1 | 0 | 0 |
| Dana Omarova | Branch Manager | 1 | 1 | 100 |

*Note.* 10 rows.

#### J8. Borrowers Who Also Hold a Credit Card

**Task.** Find customers who have a loan and also have a credit card. They carry two kinds of debt, so the risk team checks them first.

```sql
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
```

**Explanation.** INTERSECT returns only the customer ids that appear in both result sets: borrowers and credit card holders.

**Table 30.** *Result of Query J8*

| customer_id | full_name |
|---:|---|
| 18 | Malika Abdrakhmanova |
| 19 | Adil Nurpeisov |
| 40 | Diana Nurpeisova |

*Note.* 3 rows.

### Analytical Queries

#### A1. Customers Above the Average Balance

**Task.** Which customers keep more money than the average customer?

```sql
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
```

**Explanation.** The CTE (WITH) totals each customer once; a subquery in WHERE compares each total with the bank average.

**Table 31.** *Result of Query A1*

| customer_id | full_name | total_balance | bank_average | above_average_by |
|---:|---|---:|---:|---:|
| 19 | Adil Nurpeisov | 2846000.00 | 847698 | 1998302 |
| 14 | Togzhan Sadykova | 2569000.00 | 847698 | 1721302 |
| 12 | Zarina Zhumabayeva | 2343000.00 | 847698 | 1495302 |
| 13 | Miras Serikov | 2221000.00 | 847698 | 1373302 |
| 16 | Ainur Tokayeva | 2017000.00 | 847698 | 1169302 |
| 15 | Sanzhar Ismailov | 1641000.00 | 847698 | 793302 |
| 22 | Ayala Sadykova | 1635000.00 | 847698 | 787302 |
| 4 | Kamila Akhmetova | 1444000.00 | 847698 | 596302 |
| 31 | Zhandos Abdrakhmanov | 1219000.00 | 847698 | 371302 |
| 3 | Daniyar Kassenov | 1201000.00 | 847698 | 353302 |

*Note.* 10 rows.

#### A2. Customers with Late Loan Payments

**Task.** Find customers who paid at least one loan instalment late, how many times, and the worst delay in days.

```sql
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
```

**Explanation.** Subtracting two DATE values in PostgreSQL gives the number of days. The CTE collects late payments first, then the main query groups them per customer.

**Table 32.** *Result of Query A2*

| customer_id | full_name | phone | late_payments | max_days_late |
|---:|---|---|---:|---:|
| 29 | Askar Tokayev | +77050924228 | 3 | 19 |
| 27 | Alisher Ismailov | +77096657987 | 3 | 19 |
| 18 | Malika Abdrakhmanova | +77021332433 | 2 | 16 |
| 38 | Asem Zhumabayeva | +77088934594 | 1 | 19 |
| 33 | Nurbol Akhmetov | +77083156735 | 1 | 14 |
| 10 | Akbota Abdrakhmanova | +77052500997 | 1 | 12 |
| 31 | Zhandos Abdrakhmanov | +77080766545 | 1 | 12 |
| 8 | Dinara Sadykova | +77080180947 | 1 | 10 |
| 2 | Erlan Mukanov | +77074315788 | 1 | 9 |

*Note.* 9 rows.

#### A3. Repeated Transfers Between the Same Accounts

**Task.** Find pairs of accounts with two or more transfers of 20 000 KZT or more between them. Repeated transfers can mean a regular payment, or something the bank should check.

```sql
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
```

**Explanation.** Grouping by the pair (from, to) and keeping groups with HAVING COUNT(*) >= 2 finds repeated actions.

**Table 33.** *Result of Query A3*

| from_account_id | to_account_id | transfers | total_amount | first_transfer | last_transfer |
|---:|---:|---:|---:|---|---|
| 75 | 16 | 2 | 110000.00 | 2026-08-17 | 2026-10-25 |
| 3 | 73 | 2 | 70000.00 | 2026-08-15 | 2026-08-21 |
| 24 | 16 | 2 | 70000.00 | 2026-01-02 | 2026-06-02 |
| 40 | 75 | 2 | 50000.00 | 2026-05-20 | 2026-11-06 |

*Note.* 4 rows.

#### A4. Months That Differ From the Usual

**Task.** Compare the completed transaction volume of each month in 2026 with the monthly average and flag months that are more than 20% above or below it.

```sql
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
```

**Explanation.** Two CTEs: the first sums each month, the second finds the average month. The deviation is shown in percent and labelled with CASE.

**Table 34.** *Result of Query A4*

| month | volume | avg_volume | deviation_pct | flag |
|---|---:|---:|---:|---|
| 2026-01 | 5970000.00 | 2573917 | 131.9 | above normal |
| 2026-02 | 1521000.00 | 2573917 | -40.9 | below normal |
| 2026-03 | 1727000.00 | 2573917 | -32.9 | below normal |
| 2026-04 | 1809000.00 | 2573917 | -29.7 | below normal |
| 2026-05 | 1460000.00 | 2573917 | -43.3 | below normal |
| 2026-06 | 2094000.00 | 2573917 | -18.6 | normal |
| 2026-07 | 2330000.00 | 2573917 | -9.5 | normal |
| 2026-08 | 2320000.00 | 2573917 | -9.9 | normal |
| 2026-09 | 1564000.00 | 2573917 | -39.2 | below normal |
| 2026-10 | 3111000.00 | 2573917 | 20.9 | above normal |
| 2026-11 | 2678000.00 | 2573917 | 4.0 | normal |
| 2026-12 | 4303000.00 | 2573917 | 67.2 | above normal |

*Note.* 12 rows.

#### A5. Money in and Money Out Per Account

**Task.** For each account, compare all money received with all money sent and check that the balance equals the difference.

```sql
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
```

**Explanation.** UNION ALL stacks incoming and outgoing rows into one list (UNION would drop equal rows, so ALL is needed). The last column proves the trigger keeps balances correct.

**Table 35.** *Result of Query A5*

| account_number | total_in | total_out | net_flow | balance | balance_matches |
|---|---:|---:|---:|---:|---|
| KZ90PIB000000000075 | 674000.00 | 435000.00 | 239000.00 | 239000.00 | true |
| KZ88PIB000000000003 | 1613000.00 | 412000.00 | 1201000.00 | 1201000.00 | true |
| KZ88PIB000000000073 | 618000.00 | 353000.00 | 265000.00 | 265000.00 | true |
| KZ95PIB000000000020 | 440000.00 | 303000.00 | 137000.00 | 137000.00 | true |
| KZ87PIB000000000012 | 527000.00 | 301000.00 | 226000.00 | 226000.00 | true |
| KZ88PIB000000000033 | 1190000.00 | 298000.00 | 892000.00 | 892000.00 | true |
| KZ91PIB000000000026 | 1685000.00 | 296000.00 | 1389000.00 | 1389000.00 | true |
| KZ93PIB000000000028 | 562000.00 | 262000.00 | 300000.00 | 300000.00 | true |
| KZ94PIB000000000029 | 1132000.00 | 246000.00 | 886000.00 | 886000.00 | true |
| KZ86PIB000000000011 | 358000.00 | 243000.00 | 115000.00 | 115000.00 | true |

*Note.* 10 rows.

### Advanced Grouping

#### G1. Balances by City and Account Type (ROLLUP)

**Task.** Show the KZT balance for each city and account type, a subtotal for each city and a grand total.

```sql
SELECT CASE WHEN GROUPING(b.city) = 1 THEN 'ALL CITIES' ELSE b.city END AS city,
       CASE WHEN GROUPING(t.type_name) = 1 THEN 'City total' ELSE t.type_name END AS account_type,
       COUNT(*)       AS accounts,
       SUM(a.balance) AS total_balance
FROM accounts a
JOIN branches b      ON b.branch_id = a.branch_id
JOIN account_types t ON t.account_type_id = a.account_type_id
WHERE a.currency = 'KZT'
GROUP BY ROLLUP (b.city, t.type_name)
ORDER BY GROUPING(b.city), b.city, GROUPING(t.type_name), t.type_name;
```

**Explanation.** ROLLUP(city, type) produces detail rows, a subtotal per city (type rolled up) and one grand total. GROUPING() returns 1 on the subtotal rows so CASE can label them.

**Table 36.** *Result of Query G1*

| city | account_type | accounts | total_balance |
|---|---|---:|---:|
| Almaty | Current | 22 | 12379000.00 |
| Almaty | Savings | 6 | 2442000.00 |
| Almaty | Student | 6 | 1926000.00 |
| Almaty | Term Deposit | 7 | 5000000.00 |
| Almaty | City total | 41 | 21747000.00 |
| Astana | Current | 13 | 5502000.00 |
| Astana | Savings | 4 | 1962000.00 |
| Astana | Student | 1 | 34000.00 |
| Astana | City total | 18 | 7498000.00 |
| ... | ... | ... | ... |
| Shymkent | Term Deposit | 1 | 500000.00 |
| Shymkent | City total | 7 | 4580000.00 |
| ALL CITIES | City total | 71 | 36451000.00 |

*Note.* 17 rows; the first 9 and the last 3 are shown.

#### G2. Monthly Volume by Operation Type (ROLLUP)

**Task.** Show completed transaction volume for each month of 2026 by operation type, with a monthly total and a yearly total.

```sql
SELECT CASE WHEN GROUPING(DATE_TRUNC('month', created_at)) = 1 THEN 'Year 2026'
            ELSE TO_CHAR(DATE_TRUNC('month', created_at), 'YYYY-MM') END  AS month,
       CASE WHEN GROUPING(transaction_type) = 1 THEN 'Month total'
            ELSE transaction_type END AS operation,
       COUNT(*)    AS operations,
       SUM(amount) AS volume
FROM transactions
WHERE status = 'completed'
  AND created_at >= '2026-01-01'
GROUP BY ROLLUP (DATE_TRUNC('month', created_at), transaction_type)
ORDER BY GROUPING(DATE_TRUNC('month', created_at)), DATE_TRUNC('month', created_at),
         GROUPING(transaction_type), transaction_type;
```

**Explanation.** The same ROLLUP idea on a date: DATE_TRUNC groups by month, the month total row appears after each month and the year total at the end.

**Table 37.** *Result of Query G2*

| month | operation | operations | volume |
|---|---|---:|---:|
| 2026-01 | deposit | 34 | 5253000.00 |
| 2026-01 | transfer | 18 | 498000.00 |
| 2026-01 | withdrawal | 10 | 219000.00 |
| 2026-01 | Month total | 62 | 5970000.00 |
| 2026-02 | deposit | 13 | 645000.00 |
| 2026-02 | transfer | 21 | 602000.00 |
| 2026-02 | withdrawal | 13 | 274000.00 |
| 2026-02 | Month total | 47 | 1521000.00 |
| 2026-03 | deposit | 16 | 1075000.00 |
| ... | ... | ... | ... |
| 2026-12 | withdrawal | 20 | 366000.00 |
| 2026-12 | Month total | 75 | 4303000.00 |
| Year 2026 | Month total | 659 | 30887000.00 |

*Note.* 49 rows; the first 9 and the last 3 are shown.

#### G3. Loan Portfolio by Product and Status (CUBE)

**Task.** Show the number and amount of loans for every product and status, totals per product, totals per status and the grand total.

```sql
SELECT CASE WHEN GROUPING(lt.type_name) = 1 THEN 'ALL PRODUCTS' ELSE lt.type_name END AS product,
       CASE WHEN GROUPING(l.status) = 1 THEN 'ALL STATUSES' ELSE l.status END AS status,
       COUNT(*)      AS loans,
       SUM(l.amount) AS total_amount
FROM loans l
JOIN loan_types lt ON lt.loan_type_id = l.loan_type_id
GROUP BY CUBE (lt.type_name, l.status)
ORDER BY GROUPING(lt.type_name), lt.type_name, GROUPING(l.status), l.status;
```

**Explanation.** CUBE makes every combination of subtotals: by product, by status, and both together. ROLLUP would give totals in one direction only.

**Table 38.** *Result of Query G3*

| product | status | loans | total_amount |
|---|---|---:|---:|
| Auto | approved | 2 | 28000000.00 |
| Auto | closed | 1 | 1000000.00 |
| Auto | pending | 2 | 8800000.00 |
| Auto | rejected | 1 | 8000000.00 |
| Auto | ALL STATUSES | 6 | 45800000.00 |
| Business | approved | 1 | 12000000.00 |
| Business | closed | 1 | 1000000.00 |
| Business | ALL STATUSES | 2 | 13000000.00 |
| Consumer | approved | 7 | 18000000.00 |
| ... | ... | ... | ... |
| ALL PRODUCTS | pending | 3 | 9300000.00 |
| ALL PRODUCTS | rejected | 6 | 13800000.00 |
| ALL PRODUCTS | ALL STATUSES | 26 | 90100000.00 |

*Note.* 21 rows; the first 9 and the last 3 are shown.

#### G4. Balances by Branch and by Account Type (GROUPING SETS)

**Task.** In one result, show the total KZT balance per branch, per account type, and overall, without the detailed branch x type rows.

```sql
SELECT CASE WHEN GROUPING(b.branch_name) = 1 THEN '-' ELSE b.branch_name END AS branch,
       CASE WHEN GROUPING(t.type_name) = 1 THEN '-' ELSE t.type_name END AS account_type,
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
```

**Explanation.** GROUPING SETS lists exactly which groupings to compute. () is the empty set, which gives the grand total.

**Table 39.** *Result of Query G4*

| branch | account_type | level | total_balance |
|---|---|---|---:|
| Pi-bank Almaty Central | - | by branch | 13852000.00 |
| Pi-bank Almaty Medeu | - | by branch | 7895000.00 |
| Pi-bank Astana | - | by branch | 7498000.00 |
| Pi-bank Shymkent | - | by branch | 4580000.00 |
| Pi-bank Karaganda | - | by branch | 2626000.00 |
| - | Current | by type | 23022000.00 |
| - | Savings | by type | 5640000.00 |
| - | Term Deposit | by type | 5500000.00 |
| - | Student | by type | 2289000.00 |
| - | - | grand total | 36451000.00 |

*Note.* 10 rows.

#### G5. Transactions by Quarter and Month (ROLLUP on Dates)

**Task.** Show the number and volume of completed operations in 2026 by quarter and month, with quarter subtotals and the year total.

```sql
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
```

**Explanation.** EXTRACT(QUARTER ...) and EXTRACT(MONTH ...) build a date hierarchy. ROLLUP adds a subtotal for each quarter and one for the year.

**Table 40.** *Result of Query G5*

| quarter | month | operations | volume |
|---|---|---:|---:|
| Q1 | Jan | 62 | 5970000.00 |
| Q1 | Feb | 47 | 1521000.00 |
| Q1 | Mar | 40 | 1727000.00 |
| Q1 | Total | 149 | 9218000.00 |
| Q2 | Apr | 51 | 1809000.00 |
| Q2 | May | 45 | 1460000.00 |
| Q2 | Jun | 55 | 2094000.00 |
| Q2 | Total | 151 | 5363000.00 |
| Q3 | Jul | 67 | 2330000.00 |
| ... | ... | ... | ... |
| Q4 | Dec | 75 | 4303000.00 |
| Q4 | Total | 189 | 10092000.00 |
| Year | Total | 659 | 30887000.00 |

*Note.* 17 rows; the first 9 and the last 3 are shown.

#### G6. Cards by Type and Status (CUBE)

**Task.** Count cards by type (debit / credit) and status (active / blocked) with every subtotal.

```sql
SELECT COALESCE(card_type, 'ALL TYPES')   AS card_type,
       COALESCE(status, 'ALL STATUSES')   AS status,
       COUNT(*)                           AS cards
FROM cards
GROUP BY CUBE (card_type, status)
ORDER BY GROUPING(card_type), card_type, GROUPING(status), status;
```

**Explanation.** Here COALESCE labels the subtotal rows. It works because card_type and status are NOT NULL, so a NULL can only mean a subtotal row.

**Table 41.** *Result of Query G6*

| card_type | status | cards |
|---|---|---:|
| credit | active | 9 |
| credit | blocked | 1 |
| credit | ALL STATUSES | 10 |
| debit | active | 42 |
| debit | blocked | 8 |
| debit | ALL STATUSES | 50 |
| ALL TYPES | active | 51 |
| ALL TYPES | blocked | 9 |
| ALL TYPES | ALL STATUSES | 60 |

*Note.* 9 rows.

#### G7. Loan Payments by Product and Payment Status (GROUPING SETS)

**Task.** Show paid, late and scheduled instalment amounts by loan product and status, plus a total per status and a grand total.

```sql
SELECT CASE WHEN GROUPING(lt.type_name) = 1 THEN 'ALL PRODUCTS' ELSE lt.type_name END AS product,
       CASE WHEN GROUPING(p.status) = 1 THEN 'ALL' ELSE p.status END AS payment_status,
       COUNT(*)       AS payments,
       SUM(p.amount)  AS amount
FROM loan_payments p
JOIN loans l       ON l.loan_id = p.loan_id
JOIN loan_types lt ON lt.loan_type_id = l.loan_type_id
GROUP BY GROUPING SETS ((lt.type_name, p.status), (p.status), ())
ORDER BY GROUPING(lt.type_name), lt.type_name, GROUPING(p.status), p.status;
```

**Explanation.** Three grouping sets in one query: product + status, status only, and the grand total. This replaces three separate queries joined with UNION ALL.

**Table 42.** *Result of Query G7*

| product | payment_status | payments | amount |
|---|---|---:|---:|
| Auto | late | 5 | 664835.60 |
| Auto | paid | 20 | 5461039.65 |
| Auto | scheduled | 7 | 3363254.79 |
| Business | late | 1 | 91679.99 |
| Business | paid | 16 | 3177623.64 |
| Business | scheduled | 3 | 1301486.25 |
| Consumer | late | 7 | 774163.28 |
| Consumer | paid | 49 | 4959519.29 |
| Consumer | scheduled | 59 | 4155156.02 |
| ... | ... | ... | ... |
| ALL PRODUCTS | paid | 101 | 15042253.37 |
| ALL PRODUCTS | scheduled | 72 | 9106094.66 |
| ALL PRODUCTS | ALL | 187 | 25766942.79 |

*Note.* 16 rows; the first 9 and the last 3 are shown.

## Functions, Procedures, Triggers and Transactions

The most important rules of the bank live in the database, in `04_functions_procedures_triggers.sql`. This way they work for every program that connects to it: the web application, pgAdmin or a future mobile app. Table 43 gives an overview.

**Table 43.** *Database Objects That Implement Business Rules*

| Object | Type | Task it solves |
|---|---|---|
| get_customer_total_balance(customer_id) | Function | Total KZT money of a customer on active accounts; shown on the client's home page |
| calc_monthly_payment(amount, rate, months) | Function | Monthly annuity payment of a loan |
| transfer_money(from, to, amount, description) | Procedure | Checks a transfer and records it; used by the Transfer page |
| approve_loan(loan_id, employee_id) | Procedure | Approves a loan, pays out the money and builds the payment schedule |
| apply_transaction | Trigger (BEFORE INSERT on transactions) | Changes balances and blocks overdrafts and operations on frozen accounts |
| check_loan | Trigger (BEFORE INSERT OR UPDATE on loans) | Keeps loans within product limits and requires an approving employee |

### Functions

`get_customer_total_balance` adds up the balances of all active KZT accounts of one customer. The Client Panel calls it to show the customer's total money on the home page.

```sql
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
```

`calc_monthly_payment` uses the annuity formula: payment = amount × r / (1 − (1 + r)^(−months)), where r is the annual rate divided by 12 and by 100. The function is IMMUTABLE because the result depends only on its arguments. For 2,000,000 KZT at 19% for 24 months it returns 100,817.23 KZT.

```sql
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
```

### Triggers

The trigger `apply_transaction` runs before every new row in transactions. For a completed operation it locks the source account row (SELECT ... FOR UPDATE, so two parallel transfers cannot spend the same money), checks the status and the balance, and then moves the money. If a rule fails it raises an exception, and the whole INSERT is cancelled.

```sql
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
        FOR UPDATE; -- lock the row so two transfers cannot overspend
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
```

The trigger `check_loan` compares a loan with the limits of its product and, for an approved loan, requires the approving employee and sets the start date. When we tried to insert an education loan of 99,000,000 KZT, the trigger stopped it with the message "Loan amount 99000000.00 is above the product limit 3000000.00".

### Procedures

The procedure `transfer_money` checks that the accounts differ, that the amount is positive and that both accounts use the same currency, and then inserts the transfer. The balance change itself is done by the trigger. It is declared SECURITY DEFINER, so it runs with the rights of its owner: a client can transfer money through the procedure without having the right to change the accounts table directly.

```sql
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
```

The procedure `approve_loan` locks the loan, checks that it is still pending, marks it approved, pays the money into the customer's account and builds the monthly schedule with `calc_monthly_payment`. All three steps happen in one transaction, so a loan can never be approved without its payout or its schedule. Approving loan 11 (1,000,000 KZT, 36 months) created 36 scheduled payments of 36,909.31 KZT, from January 9, 2027 to December 9, 2029.

### Transactions

The script `05_transactions_and_roles.sql` demonstrates transaction control on transfers between accounts 24 and 36 (Table 44).

**Table 44.** *Transaction Control Demonstration*

| Step | Statements | Balance of 24 / 36 after the step | What it shows |
|---|---|---|---|
| Start | SELECT | 1,282,000 / 1,285,000 | Starting balances |
| 1 | BEGIN; CALL transfer_money(24, 36, 50000); COMMIT; | 1,232,000 / 1,335,000 | A committed transaction is saved |
| 2 | BEGIN; CALL transfer_money(24, 36, 100000); ROLLBACK; | 1,232,000 / 1,335,000 | Inside the transaction the balances changed; ROLLBACK returned them |
| 3 | BEGIN; CALL transfer_money(24, 36, 99999999); COMMIT; | 1,232,000 / 1,335,000 | The trigger raised "Insufficient funds"; PostgreSQL rolled the whole transaction back |
| 4 | BEGIN; transfer 10000; SAVEPOINT; transfer 20000; ROLLBACK TO SAVEPOINT; COMMIT; | 1,222,000 / 1,345,000 | Only the first transfer was kept |
| 5 | CALL transfer_money(3, 36, 1000) | no change | The trigger blocked a transfer from frozen account 3 |

### Roles and Access Rights

Two PostgreSQL roles model the two kinds of users. The role bank_admin receives all privileges on all tables. The role bank_client receives only SELECT on the tables a customer may read and EXECUTE on the two functions and on transfer_money. REVOKE takes away the rights a customer must never have:

```sql
GRANT USAGE ON SCHEMA public TO bank_admin, bank_client;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO bank_admin;
GRANT SELECT ON branches, account_types, loan_types, accounts, cards,
                transactions, loans, loan_payments TO bank_client;
GRANT EXECUTE ON PROCEDURE transfer_money(INT, INT, NUMERIC, VARCHAR) TO bank_client;

REVOKE ALL ON employees, users FROM bank_client;
REVOKE INSERT, UPDATE, DELETE ON accounts, transactions FROM bank_client;
REVOKE EXECUTE ON PROCEDURE approve_loan(INT, INT) FROM PUBLIC;
```

After SET ROLE bank_client, the transfer through the procedure worked, while SELECT on employees, a direct UPDATE of a balance and CALL approve_loan all failed with "permission denied". The web application adds a second layer of the same rules in its own code, described in the next section.

## Web Application

### Architecture

The application is one web site built with Django 5 (Django Software Foundation, 2024) and connected to the same PostgreSQL database (PostgreSQL Global Development Group, 2024). Pages are rendered on the server with Django templates and styled with Bootstrap 5; the dashboard charts use Chart.js. Table 45 shows the layers.

**Table 45.** *Layers of the Application*

| Layer | Technology | Role |
|---|---|---|
| Database | PostgreSQL | Tables, constraints, functions, procedures, triggers, views |
| Data access | Django models with managed = False, psycopg2 | Django reads and writes the existing tables and never changes their structure |
| Business logic | Django views + CALL to stored procedures | Transfers and loan approval go through transfer_money and approve_loan |
| Authentication | Django auth + users table | Password hashing and sessions from Django; the role and the link to a customer or employee from users |
| Interface | Django templates, Bootstrap 5, Chart.js | Pages, forms, tables, messages and charts |

The project has five Django apps: `core` (models, login, registration and role checks), `client` (Client Panel), `staff` (Admin Panel), `dashboard` and `support` (the support chat). The command `python manage.py sync_users` gives every row of the users table a Django login, so the test users can sign in right after the database is loaded. Every demo password follows one rule: an admin uses the surname followed by !2026 (admin_miir / miir!2026), and a client uses surname_firstname (adil.nurpeisov19 / nurpeisov_adil).

### Login and Access Control

Every page of the two panels is wrapped in a decorator, @client_required or @admin_required, which checks the role on the server for every request. A client who types a staff address such as /staff/customers/ into the browser gets the page "403: access denied". A client who changes the account number in the address of an account page also gets 403, because the view checks that the account belongs to the logged-in customer. If PostgreSQL is not reachable, a middleware shows a clear "database is not available" page instead of an error trace.

### Client Panel

**Table 46.** *Pages of the Client Panel*

| Page | What the customer can do |
|---|---|
| Registration | Create a profile; a current KZT account is opened in the same database transaction |
| My accounts | See accounts, cards with masked numbers, total balance (from get_customer_total_balance) and the last five operations |
| Account history | Filter operations by type, status and dates; 15 rows per page |
| Transfer | Fill in the form, check the confirmation page, confirm; the money moves through CALL transfer_money |
| Loans | Apply for a loan; see the monthly payment from calc_monthly_payment and the payment schedule |
| Profile | Change phone, email and address, with uniqueness checks |
| Support chat | Write to the bank from a chat button on every page and read the answers in the same window |

### Admin Panel

**Table 47.** *CRUD Operations in the Admin Panel*

| Entity | Create | Read | Update | Delete |
|---|---|---|---|---|
| Customers | yes | list with search, branch filter and pages; detail page | yes | yes, with confirmation; blocked if the customer has accounts |
| Accounts | open | list with filters; detail page | freeze, activate, close (zero balance only) | no: accounts are closed, not deleted |
| Transactions | cash deposit and withdrawal | list with filters, totals and pages | no | no |
| Loans | — | list by status | approve (approve_loan) or reject | no |
| Branches, account types, loan products | yes | yes | yes | yes, blocked if the record is in use |

Important actions ask for confirmation before they run: deleting a record, approving or rejecting a loan, changing an account status and making a cash operation. Every form validates its input, and every result is reported with a success or error message. A name may contain only letters, the birth date cannot be in the future, a new customer must be at least 18, and the IIN must have 12 digits that start with the birth date (YYMMDD). The amount of an operation must be positive. Errors raised by triggers, such as "Insufficient funds", are shown to the user as messages. Tables without rows show a short empty-state message.

A transfer waits on its own confirmation page and carries a one-time code. After it is sent, pressing Back, refreshing the page or clicking Confirm twice cannot send the money again. Logging out works only through the Log out button, so a link on another site cannot sign a user out.

### Support Chat and Light or Dark Theme

A client can write to the bank at any time: a chat button in the corner of every Client Panel page opens a conversation window. The first message gets an automatic answer, and the window asks the server for new answers every few seconds, so a reply appears without reloading the page. Admins see all conversations on the Support page of the Admin Panel; a red badge in the menu shows how many client messages are still unread. Each message is shown as plain text, so a message that contains HTML or a script cannot run in the browser.

The messages are stored in the table support_messages. It is the only table that Django creates itself with python manage.py migrate, in the same way as its own login tables; the eleven bank tables still come only from the SQL scripts. Every page also has a button that switches between a light and a dark theme. The choice is kept in the browser, and the dashboard charts switch to colours prepared for the dark background.

## Dashboard

The page Dashboard / Analytics is part of the Admin Panel; a client who opens its address gets 403. Every number on the page comes from an SQL query to PostgreSQL. The queries are kept in `dashboard/queries.py`, and a section at the bottom of the page shows them during a demonstration.

**Table 48.** *Elements of the Dashboard*

| Element | Content | Source |
|---|---|---|
| KPI 1 | Number of customers | COUNT(\*) FROM customers |
| KPI 2 | Money on open KZT accounts | SUM(balance) FROM accounts |
| KPI 3 | Transaction volume and number of operations in the period | SUM(amount), COUNT(\*) FROM transactions |
| KPI 4 | Active loan portfolio and applications waiting for a decision | SUM(amount) FROM loans |
| Chart 1 | Completed operations by month, stacked by type | DATE_TRUNC('month', created_at), GROUP BY |
| Chart 2 | Money on accounts by branch | view v_branch_performance |
| Chart 3 | Number of loans by status | GROUP BY loans.status |
| Data table 1 | Top 10 customers by balance, with activity segment and risk level | view v_customer_activity |
| Data table 2 | Loan products | view v_loan_portfolio |
| Filters | Branch and period (30 days, 90 days, this year, all time) | Query parameters |
| Refresh | Queries the database again and shows the load time | All of the above |

The filters change the KPIs, the monthly chart, the loan chart and the top-customer table; the branch chart keeps all branches and highlights the selected one. With no data for a filter, a chart is replaced by a message, and a database error is shown as an alert without stopping the application. The query behind KPI 3 is:

```sql
SELECT COALESCE(SUM(t.amount), 0) AS volume,
       COUNT(*)                   AS operations
FROM transactions t
JOIN accounts a ON a.account_id = COALESCE(t.to_account_id, t.from_account_id)
WHERE t.status = 'completed'
  AND a.currency = 'KZT'
  AND (%(date_from)s::date IS NULL OR t.created_at >= %(date_from)s::date)
  AND (%(branch)s::int IS NULL OR a.branch_id = %(branch)s::int)
```

The demonstration follows the full cycle required by the assignment: a client makes a transfer and applies for a loan, the admin sees the new transfer and approves the loan, and after Refresh the transaction volume, the loan portfolio and the loan chart include the new data. With all branches and all time selected, the test database shows 43 customers, 36,451,000 KZT on open accounts, 710 completed operations worth 50,184,000 KZT and an active loan portfolio of 61,000,000 KZT across 11 loans, with 3 applications waiting.

The dashboard leads to the same conclusions as the analytical reports in the next section: most of the money sits in Almaty Central, consumer loans are the most requested product, and auto loans carry the most late payments.

## Analytical Reports

Three reports answer three separate questions. Each is a view in `07_views.sql`, so the dashboard and any query can read it like a table. The views use CTEs, joins, GROUP BY, aggregate functions with FILTER, a window function and CASE segments.

### Report 1: Branch Performance

**Question.** Which branches hold the most money and bring the most activity?

The view `v_branch_performance` combines three CTEs: money on accounts, money movements and loans per branch. The window function SUM(kzt_balance) OVER () adds up all branches without collapsing the rows, so each branch shows its share of the bank. The column loans_to_balance shows how many tenge of loans a branch has issued for each tenge its customers keep.

**Table 49.** *Report 1: Branch Performance (Amounts in KZT)*

| Branch | Customers | KZT balance | Share | Balance per customer | Operations | Loans issued | Loans amount | Loans to balance |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Almaty Central | 13 | 13,852,000 | 38.0% | 1,065,538 | 306 | 6 | 33,000,000 | 2.38 |
| Almaty Medeu | 9 | 7,895,000 | 21.7% | 877,222 | 208 | 2 | 5,000,000 | 0.63 |
| Astana | 13 | 7,498,000 | 20.6% | 576,769 | 250 | 5 | 14,000,000 | 1.87 |
| Shymkent | 4 | 4,580,000 | 12.6% | 1,145,000 | 120 | 2 | 2,000,000 | 0.44 |
| Karaganda | 4 | 2,626,000 | 7.2% | 656,500 | 82 | 2 | 13,000,000 | 4.95 |

**Conclusions.** The two Almaty branches hold 59.7% of all KZT balances, and Almaty Central alone leads on money, operations and loans. Astana has as many customers as Almaty Central but half the balance per customer, so its customers are many but small. Shymkent has only four customers, yet the highest balance per customer and the lowest lending (0.44), which makes it the best place to offer loans to existing customers. Karaganda is the smallest branch by money but has lent 4.95 tenge for every tenge on deposit, mostly because of one 12,000,000 KZT business loan; it carries the highest lending risk compared with its own funds.

### Report 2: Loan Portfolio and Overdue Payments

**Question.** Which loan products are in demand and which carry the most risk?

The view `v_loan_portfolio` uses COUNT(...) FILTER (WHERE ...) to count active, closed, pending and rejected loans in one pass. Starting from loan_types with a LEFT JOIN keeps products that nobody has taken. The late rate is the number of late instalments divided by all instalments already due.

**Table 50.** *Report 2: Loan Portfolio (Amounts in KZT)*

| Product | Applic. | Active | Pending | Rejected | Approval rate | Issued | Repaid | Late payments | Late rate |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Auto | 6 | 2 | 2 | 1 | 75% | 29,000,000 | 6,125,875 | 5 | 20.0% |
| Consumer | 15 | 7 | 0 | 5 | 67% | 21,000,000 | 5,733,683 | 7 | 12.5% |
| Business | 2 | 1 | 0 | 0 | 100% | 13,000,000 | 3,269,304 | 1 | 5.9% |
| Education | 3 | 1 | 1 | 0 | 100% | 4,000,000 | 1,531,987 | 1 | 5.9% |
| Mortgage | 0 | 0 | 0 | 0 | — | 0 | 0 | 0 | — |

**Conclusions.** Consumer loans are the most popular product (15 of 26 applications) and are also rejected most often, which gives them the lowest approval rate, 67%. Auto loans are few but large: 29,000,000 KZT, or 43% of all issued money, and they have the worst payment record, with one instalment in five paid late. Business and education loans are repaid most reliably. Nobody has applied for a mortgage at 14.5%, so the bank should check whether the product is visible to customers and whether its terms are competitive.

### Report 3: Customer Activity and Risk Segments

**Question.** Which customers are active, which have gone quiet, and who needs attention because of late payments?

The view `v_customer_activity` returns one row per customer. Two CASE expressions assign an activity segment (Inactive: no operation in the last 30 days; Active: 6 or more operations in 90 days; Occasional: the rest) and a risk level (High: 2 or more late payments; Medium: 1; Low: none). Because the segments count days back from today, they move a little every day; the figures below are for 10 December 2026.

**Table 51.** *Report 3: Customers by Activity Segment and Risk Level*

| Segment | Risk | Customers | Average balance, KZT | Late payments |
|---|---|---:|---:|---:|
| Active | High | 1 | 644,000 | 3 |
| Active | Low | 20 | 1,182,100 | 0 |
| Active | Medium | 2 | 742,000 | 2 |
| Inactive | Low | 1 | 1,152,000 | 0 |
| Occasional | High | 2 | 405,500 | 5 |
| Occasional | Low | 13 | 545,692 | 0 |
| Occasional | Medium | 4 | 406,000 | 4 |

**Conclusions.** Twenty-three customers (53%) are active, and their average balance (1,120,435 KZT) is more than twice that of occasional customers (501,526 KZT). The three customers who joined on 9 December are still occasional; they become active after six operations. Customers with late payments keep less money: 485,000 KZT on average for high risk against 937,882 KZT for low risk. Ten customers go on a call list. Malika Abdrakhmanova should be called first: she has an open loan, two late payments and only one operation in 90 days. Temirlan Akhmetov is the only inactive customer; he keeps 1,152,000 KZT and has an open loan but no operations for 44 days, so he needs a retention call.

## Conclusion

The team built a complete banking system on PostgreSQL. The database has 11 tables in third normal form, 16 foreign keys and constraints that keep the data valid, and 1,188 rows of consistent test data. Thirty SQL queries cover filtering, joins, aggregation, subqueries, CTEs and advanced grouping, and three views turn the data into reports about branches, loans and customers.

The most useful design decision was to keep the money rules inside the database. The trigger apply_transaction changes balances and blocks overdrafts, the procedures transfer_money and approve_loan run several steps as one transaction, and the roles bank_admin and bank_client separate staff rights from customer rights. Query A5 confirms that every balance equals the sum of its operations. The Django application uses these objects instead of repeating the rules, and adds its own role checks, confirmation steps and clear error messages, a support chat between clients and staff, and a light or dark theme.

The analysis gave practical results for the bank: money is concentrated in Almaty, auto loans need closer control, the mortgage product attracts no demand, and a short list of customers needs a call. Possible next steps are row-level security in PostgreSQL, so that the client role sees only its own rows, interest accrual on savings and deposit accounts, and automatic marking of overdue payments by a scheduled job.

## References

Bootstrap Team. (2024). *Bootstrap documentation* (Version 5.3). https://getbootstrap.com/docs/5.3/

Chart.js Contributors. (2024). *Chart.js documentation* (Version 4). https://www.chartjs.org/docs/latest/

Codd, E. F. (1970). A relational model of data for large shared data banks. *Communications of the ACM, 13*(6), 377–387. https://doi.org/10.1145/362384.362685

Django Software Foundation. (2024). *Django documentation* (Version 5.0). https://docs.djangoproject.com/en/5.0/

Elmasri, R., & Navathe, S. B. (2016). *Fundamentals of database systems* (7th ed.). Pearson.

PostgreSQL Global Development Group. (2024). *PostgreSQL 16 documentation*. https://www.postgresql.org/docs/16/

## Appendix: Project Files

The source code is in the GitHub repository EraMiir/Bank_Management_System. Table 52 lists its folders and main files.

**Table 52.** *Structure of the Repository*

| Path | Content |
|---|---|
| database/01_schema.sql | CREATE TABLE statements with all constraints |
| database/02_data.sql | Test data, 1,188 rows |
| database/03_alter_update_delete.sql | ALTER TABLE, UPDATE and DELETE examples |
| database/04_functions_procedures_triggers.sql | Two functions, two procedures, two triggers |
| database/05_transactions_and_roles.sql | BEGIN / COMMIT / ROLLBACK / SAVEPOINT, roles, GRANT and REVOKE |
| database/06_queries.sql | The 30 queries of the SQL Queries section |
| database/07_views.sql | The three report views of the Analytical Reports section |
| backup/ | pg_dump backup of the database (bank_db.backup and bank_db.sql) |
| config/ | Django settings and main URLs |
| core/ | Models over the existing tables, login, registration, role checks, sync_users command, demo passwords |
| client/, staff/, dashboard/ | Client Panel, Admin Panel and the analytics dashboard |
| support/ | Support chat between clients and admins (the support_messages table) |
| templates/, static/ | HTML pages (Bootstrap 5, Chart.js) |
| benchmark.py | Starts the project with one command and checks every step: packages, database, query speed, Django and the pages of both panels |
| HOW_TO_RUN.md | The start commands for PowerShell and the list of all 47 demo logins |
| Dockerfile, docker-compose.yml | Start the database and the site with one command |
| requirements.txt, .env.example | Python packages and local connection settings |
