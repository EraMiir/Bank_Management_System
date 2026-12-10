"""Starts the Bank Management System with one command and checks every step of the start.

    python benchmark.py              start everything, check it, keep the site running
    python benchmark.py --check      the same checks, then stop (exit code 0 = all passed)
    python benchmark.py --reset      delete bank_db and restore it again from backup/bank_db.sql
    python benchmark.py --runs 10    run every SQL query 10 times when measuring speed
    python benchmark.py --port 8001  use another port if 8000 is busy

What happens, in order:
  1. Python and packages  creates .venv and installs requirements.txt (first run only)
  2. Settings             creates .env from .env.example, asks for the PostgreSQL password if needed
  3. Database             creates bank_db and restores it from backup/bank_db.sql (first run only),
                          then checks tables, views, functions, procedures, triggers and data
  4. Query speed          times the 30 queries of database/06_queries.sql and the 3 views
  5. Django               manage.py check, migrate and sync_users (logins for the demo users)
  6. Website              starts the site and opens its pages as a guest, an admin and a client,
                          including the pages a role must NOT open (403)
A summary shows what passed. Then the site keeps running until you press Ctrl+C.
"""
import argparse
import getpass
import http.cookiejar
import io
import os
import re
import shutil
import socket
import statistics
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import webbrowser
from pathlib import Path

ROOT = Path(__file__).resolve().parent
BACKUP = ROOT / "backup" / "bank_db.sql"
QUERIES = ROOT / "database" / "06_queries.sql"
REQUIREMENTS = ROOT / "requirements.txt"
ENV_FILE = ROOT / ".env"
ENV_EXAMPLE = ROOT / ".env.example"
VENV = ROOT / ".venv"

TABLES = ["branches", "employees", "customers", "users", "account_types", "accounts",
          "cards", "transactions", "loan_types", "loans", "loan_payments"]
VIEWS = ["v_branch_performance", "v_loan_portfolio", "v_customer_activity"]
ROUTINES = {"get_customer_total_balance": "f", "calc_monthly_payment": "f",
            "transfer_money": "p", "approve_loan": "p"}
TRIGGERS = ["apply_transaction", "check_loan"]

START_POSTGRES_HINT = ("Start PostgreSQL. Windows: Win+R -> services.msc -> postgresql-x64-(version) -> Start. "
                       "macOS: brew services start postgresql@16. Linux: sudo systemctl start postgresql. "
                       "If it uses another port, change DB_PORT in .env.")


# --------------------------------------------------------------------------- output
COLOR = sys.stdout.isatty() and "NO_COLOR" not in os.environ
if COLOR and os.name == "nt":
    os.system("")  # turns on colored text in the Windows console

MARKS = {"ok": ("[ OK ]", "32"), "fail": ("[FAIL]", "31"), "warn": ("[WARN]", "33"), "info": ("[INFO]", "36")}


def paint(text, code):
    return f"\033[{code}m{text}\033[0m" if COLOR else text


class Stop(Exception):
    """A step failed and the next steps cannot work without it."""

    def __init__(self, text, hint=""):
        super().__init__(text)
        self.text, self.hint = text, hint


class Report:
    def __init__(self):
        self.sections = []  # [title, passed, failed]
        self.started = time.perf_counter()

    def section(self, title):
        self.sections.append([title, 0, 0])
        print("\n" + paint(f"{len(self.sections)}. {title}", "1"))

    def _line(self, kind, text, detail="", hint=""):
        mark, code = MARKS[kind]
        print(f"  {paint(mark, code)} {text}" + (f"  ({detail})" if detail else ""))
        if hint:
            print(f"         -> {hint}")

    def ok(self, text, detail=""):
        self.sections[-1][1] += 1
        self._line("ok", text, detail)

    def fail(self, text, detail="", hint=""):
        self.sections[-1][2] += 1
        self._line("fail", text, detail, hint)

    def check(self, condition, text, detail="", hint=""):
        if condition:
            self.ok(text)
        else:
            self.fail(text, detail, hint)
        return condition

    def warn(self, text, hint=""):
        self._line("warn", text, hint=hint)

    def info(self, text):
        self._line("info", text)

    @property
    def failed(self):
        return sum(failed for _, _, failed in self.sections)

    def summary(self):
        print("\n" + paint("Summary", "1"))
        for number, (title, passed, failed) in enumerate(self.sections, 1):
            state = paint("FAIL", "31") if failed else paint(" OK ", "32")
            print(f"  [{state}] {number}. {title:<22} {passed:>3} passed" + (f", {failed} failed" if failed else ""))
        seconds = time.perf_counter() - self.started
        verdict = (paint("all checks passed", "32") if not self.failed
                   else paint(f"{self.failed} check(s) failed: see the [FAIL] lines above", "31"))
        print(f"  Result: {verdict}  ({seconds:.1f} s)")


# --------------------------------------------------------------------------- helpers
def load_env_file(path):
    """Read KEY=VALUE lines. Variables already set (for example by Docker) win."""
    if not path.exists():
        return
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#") and "=" in line:
            key, value = line.split("=", 1)
            os.environ.setdefault(key.strip(), value.strip().strip('"').strip("'"))


def save_env_value(key, value):
    """Write KEY=value into .env, replacing the old line."""
    lines = ENV_FILE.read_text(encoding="utf-8").splitlines() if ENV_FILE.exists() else []
    lines = [line for line in lines if not line.strip().startswith(f"{key}=")]
    lines.append(f"{key}={value}")
    ENV_FILE.write_text("\n".join(lines) + "\n", encoding="utf-8")


def db_settings():
    return {"dbname": os.environ.get("DB_NAME", "bank_db"), "user": os.environ.get("DB_USER", "postgres"),
            "password": os.environ.get("DB_PASSWORD", "postgres"), "host": os.environ.get("DB_HOST", "localhost"),
            "port": os.environ.get("DB_PORT", "5432")}


def connect(dbname=None):
    import psycopg2
    s = db_settings()
    return psycopg2.connect(dbname=dbname or s["dbname"], user=s["user"], password=s["password"],
                            host=s["host"], port=s["port"], connect_timeout=5, client_encoding="UTF8")


def short_error(exc):
    if isinstance(exc, UnicodeDecodeError):  # PostgreSQL on Windows may answer in a local encoding
        return "the server refused the connection (wrong password?)"
    text = str(exc).strip() or exc.__class__.__name__
    if "FATAL:" in text:  # connection errors: keep only the reason
        text = text.split("FATAL:", 1)[1]
    return text.strip().splitlines()[0].replace("ERROR:  ", "")


def password_rule():
    """The demo password rule from core/demo_logins.py, the same one sync_users uses."""
    try:
        from core.demo_logins import demo_password
    except ImportError:
        raise Stop("core/demo_logins.py is missing", "Get the whole project from GitHub again")
    return demo_password


def port_open(host, port, timeout=2.0):
    try:
        with socket.create_connection((host, int(port)), timeout=timeout):
            return True
    except OSError:
        return False


def tail(text, lines=12):
    return "\n".join("         " + line for line in text.strip().splitlines()[-lines:])


def manage(*args):
    """Run python manage.py ... with the same Python and settings."""
    return subprocess.run([sys.executable, str(ROOT / "manage.py"), *args], cwd=ROOT,
                          env=dict(os.environ, PYTHONIOENCODING="utf-8"),
                          capture_output=True, text=True, encoding="utf-8", errors="replace")


def run_child(command, env=None):
    """Run another Python process in this console; Ctrl+C reaches both."""
    process = subprocess.Popen(command, cwd=ROOT, env=env)
    try:
        return process.wait()
    except KeyboardInterrupt:
        try:
            return process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            process.terminate()
            return 130


def read_dump(path):
    """Split a plain pg_dump file into SQL parts and COPY parts.

    psql understands COPY ... FROM stdin and backslash commands, psycopg2 does not,
    so the data blocks are sent with copy_expert and backslash lines are skipped.
    Parts made only of comments are skipped too: psycopg2 refuses to run an empty query."""
    def has_code(lines):
        return any(line.strip() and not line.strip().startswith("--") for line in lines)

    sql, copy, data = [], None, []
    with path.open(encoding="utf-8") as dump:
        for line in dump:
            if copy is not None:
                if line.rstrip("\r\n") == "\\.":
                    yield "copy", copy, "".join(data)
                    copy, data = None, []
                else:
                    data.append(line)
                continue
            text = line.strip()
            if text.startswith("\\"):  # psql commands such as \restrict
                continue
            if text.startswith("COPY ") and text.endswith("FROM stdin;"):
                if has_code(sql):
                    yield "sql", "".join(sql), None
                sql, copy = [], text
                continue
            sql.append(line)
    if has_code(sql):
        yield "sql", "".join(sql), None


def backup_logins():
    """username -> role of every login in backup/bank_db.sql."""
    for kind, text, data in read_dump(BACKUP):
        if kind == "copy" and text.startswith("COPY public.users "):
            columns = [c.strip() for c in text[text.index("(") + 1:text.index(")")].split(",")]
            user, role = columns.index("username"), columns.index("role")
            rows = [line.split("\t") for line in data.splitlines() if line]
            return {row[user]: row[role] for row in rows}
    return {}


def outdated_reasons():
    """Why bank_db looks older than this version of the project; an empty list means it is up to date."""
    import psycopg2
    expected = backup_logins()
    if not expected:
        return []
    try:
        conn = connect()
        cur = conn.cursor()
        cur.execute("SELECT username, role FROM users")
        current = dict(cur.fetchall())
        conn.close()
    except psycopg2.Error:
        return []  # no users table yet: the restore fills it
    missing = sorted(u for u in expected if u not in current)
    old_admins = sorted(u for u, role in current.items() if role == "admin" and u not in expected)
    short = lambda names: ", ".join(names[:3]) + (f" and {len(names) - 3} more" if len(names) > 3 else "")
    reasons = []
    if missing:
        reasons.append("missing logins: " + short(missing))
    if old_admins:
        reasons.append("old admin logins: " + short(old_admins))
    return reasons


def read_queries(path):
    """Split 06_queries.sql into (id, title, sql) using the '-- B1. Title' headers."""
    queries, current, title, lines = [], None, None, []
    for line in path.read_text(encoding="utf-8").splitlines():
        header = re.match(r"--\s*([BJAG]\d+)\.\s*(.+)", line)
        if header:
            current, title, lines = header.group(1), header.group(2).strip(), []
            continue
        if current is None or line.startswith("--"):
            continue
        lines.append(line)
        if line.rstrip().endswith(";"):
            queries.append((current, title, "\n".join(lines).strip().rstrip(";")))
            current = None
    return queries


# --------------------------------------------------------------------------- 1. Python and packages
def packages_ready(python):
    """True if another Python (the one in .venv) can already import both packages."""
    return subprocess.run([str(python), "-c", "import django, psycopg2"], capture_output=True).returncode == 0


def missing_packages():
    missing = []
    for module, package in (("django", "Django"), ("psycopg2", "psycopg2-binary")):
        try:
            __import__(module)
        except ImportError:
            missing.append(package)
    return missing


def step_python(report, args):
    report.section("Python and packages")
    version = ".".join(map(str, sys.version_info[:3]))
    if sys.version_info < (3, 10):
        raise Stop(f"Python {version} is too old: Django 5 needs 3.10 or newer",
                   "Install Python 3.12 from https://www.python.org/downloads/")
    report.ok(f"Python {version}")

    missing = missing_packages()
    if not missing:
        import django
        import psycopg2
        report.ok(f"Django {django.get_version()}, psycopg2 {psycopg2.__version__.split()[0]}")
        return

    if args.no_install or os.environ.get("BENCHMARK_CHILD"):
        raise Stop("not installed: " + ", ".join(missing), "Run: python -m pip install -r requirements.txt")

    # Install into .venv, so the system Python stays clean, then run this script again from .venv
    python = Path(sys.executable)
    if sys.prefix == sys.base_prefix:
        python = VENV / ("Scripts/python.exe" if os.name == "nt" else "bin/python")
        if not python.exists():
            report.info("creating a virtual environment in .venv (first run only)")
            result = subprocess.run([sys.executable, "-m", "venv", str(VENV)], capture_output=True, text=True)
            if result.returncode != 0:
                print(tail(result.stderr or result.stdout, 3))
                raise Stop("could not create .venv", "Linux: sudo apt install python3-venv. "
                           "Or install the packages yourself: python -m pip install -r requirements.txt")
            report.ok(".venv created")
    if python == Path(sys.executable) or not packages_ready(python):
        report.info("installing Django and psycopg2 from requirements.txt (first run only, about a minute)")
        result = subprocess.run([str(python), "-m", "pip", "install", "--disable-pip-version-check", "-q",
                                 "-r", str(REQUIREMENTS)])
        if result.returncode != 0:
            raise Stop("pip could not install requirements.txt",
                       "Check the internet connection and run the command again")
        report.ok("packages installed")
    print("\n  Starting again with the installed packages ...")
    raise SystemExit(run_child([str(python), str(Path(__file__).resolve()), *sys.argv[1:]],
                               env=dict(os.environ, BENCHMARK_CHILD="1")))


# --------------------------------------------------------------------------- 2. Settings
def step_settings(report):
    report.section("Settings")
    if ENV_FILE.exists():
        report.ok(".env found")
    elif ENV_EXAMPLE.exists():
        shutil.copyfile(ENV_EXAMPLE, ENV_FILE)
        report.ok(".env created from .env.example")
    else:
        report.warn(".env not found, using the default values")
    load_env_file(ENV_FILE)
    s = db_settings()
    report.info(f"database {s['dbname']} at {s['host']}:{s['port']}, user {s['user']}")
    if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", s["dbname"]):
        raise Stop(f"DB_NAME '{s['dbname']}' is not a simple name", "Use letters, digits and _ only, e.g. bank_db")


# --------------------------------------------------------------------------- 3. Database
def open_server(report):
    """Connect to the PostgreSQL server itself; ask for the password if .env has a wrong one."""
    import psycopg2
    s = db_settings()
    if not port_open(s["host"], s["port"]):
        raise Stop(f"PostgreSQL does not answer at {s['host']}:{s['port']}", START_POSTGRES_HINT)
    typed = False
    for _ in range(3):
        try:
            conn = connect("postgres")
        except (psycopg2.Error, UnicodeDecodeError) as exc:
            error = short_error(exc)
            if not sys.stdin.isatty():
                break
            report.warn(f"cannot log in as {s['user']}: {error}")
            try:
                os.environ["DB_PASSWORD"] = getpass.getpass(f"         PostgreSQL password for user {s['user']}: ")
            except EOFError:
                print()
                break
            typed = True
            continue
        conn.autocommit = True
        if typed:
            save_env_value("DB_PASSWORD", os.environ["DB_PASSWORD"])
            report.ok("password saved to .env (this file never goes to GitHub)")
        return conn
    raise Stop(f"cannot log in to PostgreSQL as {s['user']}: {error}",
               "Put the right password in .env:  DB_PASSWORD=your_password")


def restore_backup(report):
    import psycopg2
    started = time.perf_counter()
    conn = connect()
    cur = conn.cursor()
    tables = 0
    try:
        for kind, text, data in read_dump(BACKUP):
            if kind == "sql":
                cur.execute(text)
            else:
                cur.copy_expert(text, io.StringIO(data))
                tables += 1
        conn.commit()
    except psycopg2.Error as exc:
        conn.rollback()
        raise Stop(f"restore from {BACKUP.name} failed: {short_error(exc)}",
                   "Run again with --reset to start from an empty database")
    finally:
        conn.close()
    report.ok(f"restored from backup/{BACKUP.name}", f"{tables} tables, {time.perf_counter() - started:.1f} s")


def create_database(cur, name):
    import psycopg2
    try:
        cur.execute(f'CREATE DATABASE "{name}" ENCODING \'UTF8\' TEMPLATE template0')
    except psycopg2.Error:
        cur.execute(f'CREATE DATABASE "{name}"')  # the server's default encoding


def step_database(report, args):
    import psycopg2
    report.section("Database")
    name = db_settings()["dbname"]
    server = open_server(report)
    cur = server.cursor()
    cur.execute("SHOW server_version")
    report.ok(f"connected to PostgreSQL {cur.fetchone()[0].split()[0]}")

    cur.execute("SELECT count(*) FROM pg_database WHERE datname = %s", [name])
    exists = cur.fetchone()[0] > 0
    if exists and not args.reset:
        reasons = outdated_reasons()
        if reasons:
            report.warn(f"database {name} was made by an older version of the project ({'; '.join(reasons)})")
            answer = "n"
            if sys.stdin.isatty():
                try:
                    answer = input("         Rebuild it from backup/bank_db.sql now? Changes made on the site "
                                   "will be lost. [Y/n] ").strip().lower()
                except EOFError:
                    answer = "n"
                answer = answer or "y"
            if answer not in ("y", "yes", "\u0434", "\u0434\u0430"):  # also Russian "d", "da"
                server.close()
                raise Stop(f"database {name} is from an older version, so the new logins do not work",
                           "Run: python benchmark.py --reset   (Docker: docker compose down -v, then up --build)")
            args.reset = True
    if exists and args.reset:
        report.warn(f"deleting database {name} to rebuild it")
        try:
            cur.execute(f'DROP DATABASE "{name}" WITH (FORCE)')
        except psycopg2.Error:
            cur.execute(f'DROP DATABASE "{name}"')  # PostgreSQL 12 and older
        exists = False
    if not exists:
        create_database(cur, name)
        report.ok(f"database {name} created")
    server.close()

    conn = connect()
    cur = conn.cursor()
    cur.execute("SELECT tablename FROM pg_tables WHERE schemaname = 'public'")
    present = {row[0] for row in cur.fetchall()} & set(TABLES)
    conn.close()
    if not present:
        restore_backup(report)
    elif len(present) < len(TABLES):
        raise Stop(f"database {name} has only {len(present)} of {len(TABLES)} bank tables",
                   "Run: python benchmark.py --reset   (it rebuilds the database from the backup)")
    else:
        report.ok(f"database {name} found")

    conn = connect()
    conn.set_session(readonly=True)
    cur = conn.cursor()

    def scalar(sql, params=None):
        cur.execute(sql, params)
        return cur.fetchone()[0]

    missing = []
    for table in TABLES + VIEWS:
        if not scalar("SELECT to_regclass(%s) IS NOT NULL", [f"public.{table}"]):
            missing.append(table)
    for routine, kind in ROUTINES.items():
        if not scalar("SELECT count(*) FROM pg_proc WHERE proname = %s AND prokind = %s", [routine, kind]):
            missing.append(routine)
    for trigger in TRIGGERS:
        if not scalar("SELECT count(*) FROM pg_trigger WHERE tgname = %s AND NOT tgisinternal", [trigger]):
            missing.append(trigger)
    if missing:
        conn.close()
        raise Stop("the database is not complete, missing: " + ", ".join(missing),
                   "Run: python benchmark.py --reset   (it rebuilds the database from the backup)")
    report.ok("11 tables, 3 views, 2 functions, 2 procedures, 2 triggers")

    counts = {table: scalar(f"SELECT count(*) FROM {table}") for table in TABLES}
    empty = [table for table, n in counts.items() if n == 0]
    report.check(not empty, f"test data: {sum(counts.values())} rows in 11 tables", "empty: " + ", ".join(empty))
    differ = scalar("""
        SELECT count(*) FROM accounts a
        WHERE balance <> COALESCE((SELECT SUM(amount) FROM transactions
                                   WHERE to_account_id = a.account_id AND status = 'completed'), 0)
                       - COALESCE((SELECT SUM(amount) FROM transactions
                                   WHERE from_account_id = a.account_id AND status = 'completed'), 0)""")
    report.check(differ == 0, "every balance = money in - money out", f"{differ} accounts differ")
    payment = scalar("SELECT calc_monthly_payment(2000000, 19, 24)")
    report.check(str(payment) == "100817.23", "calc_monthly_payment(2000000, 19, 24) = 100817.23", f"got {payment}")
    conn.close()


# --------------------------------------------------------------------------- 4. Query speed
def step_speed(report, args):
    import psycopg2
    report.section("Query speed")
    work = read_queries(QUERIES)
    report.check(len(work) == 30, f"{len(work)} queries found in database/{QUERIES.name}", "expected 30")
    work += [(f"V{i}", f"SELECT * FROM {view}", f"SELECT * FROM {view}") for i, view in enumerate(VIEWS, 1)]

    conn = connect()
    conn.set_session(readonly=True)
    cur = conn.cursor()
    timings = []
    print(f"         median of {args.runs} runs, milliseconds")
    for qid, title, sql in work:
        runs = []
        try:
            for _ in range(args.runs):
                started = time.perf_counter()
                cur.execute(sql)
                rows = cur.fetchall()
                runs.append((time.perf_counter() - started) * 1000)
        except psycopg2.Error as exc:
            conn.rollback()
            report.fail(f"{qid:<4} {title[:50]}", short_error(exc))
            continue
        timings.append(statistics.median(runs))
        short = title if len(title) <= 50 else title[:47] + "..."
        report.ok(f"{qid:<4} {timings[-1]:7.2f} ms {len(rows):>5} rows  {short}")
    conn.close()
    if timings:
        report.info(f"{len(timings)} queries: median {statistics.median(timings):.2f} ms, "
                    f"slowest {max(timings):.2f} ms, all together {sum(timings):.1f} ms")


# --------------------------------------------------------------------------- 5. Django
def step_django(report):
    report.section("Django")
    result = manage("check")
    if result.returncode != 0:
        print(tail(result.stderr or result.stdout))
        raise Stop("manage.py check found an error in the code", "Fix the error above or send it to the team")
    report.ok("manage.py check: no problems in the code")

    result = manage("migrate", "--noinput")
    if result.returncode != 0:
        print(tail(result.stderr or result.stdout))
        raise Stop("manage.py migrate failed: Django login tables were not created")
    applied = result.stdout.count("Applying ")
    report.ok("manage.py migrate", f"{applied} new migrations" if applied else "nothing new")

    conn = connect()
    cur = conn.cursor()
    cur.execute("""SELECT count(*), count(*) FILTER (WHERE NOT EXISTS
                       (SELECT 1 FROM auth_user a WHERE a.username = u.username)) FROM users u""")
    total, without_login = cur.fetchone()
    conn.close()
    if without_login == 0:
        report.ok(f"logins ready for all {total} demo users")
        return
    report.info(f"creating logins for {without_login} demo users (first run only, up to a minute)")
    result = manage("sync_users")
    if result.returncode != 0:
        print(tail(result.stderr or result.stdout))
        raise Stop("manage.py sync_users failed: demo users have no logins")
    report.ok("manage.py sync_users: admins surname!2026, clients surname_firstname")


# --------------------------------------------------------------------------- 6. Website
class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None  # we want to see the 302 itself


class Browser:
    """A tiny browser: keeps cookies, sends the CSRF token, does not follow redirects."""

    def __init__(self, base):
        self.base = base
        self.jar = http.cookiejar.CookieJar()
        self.opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(self.jar), NoRedirect())

    def open(self, path, data=None):
        """Returns (status, redirect address, html, milliseconds). Status 0 = no answer."""
        body = urllib.parse.urlencode(data).encode() if data is not None else None
        request = urllib.request.Request(self.base + path, data=body, headers={"User-Agent": "benchmark.py"})
        started = time.perf_counter()
        try:
            response = self.opener.open(request, timeout=60)
            status = response.status
        except urllib.error.HTTPError as error:  # 3xx, 4xx and 5xx answers arrive here
            response, status = error, error.code
        except (urllib.error.URLError, OSError) as error:
            return 0, "", str(error), (time.perf_counter() - started) * 1000
        html = response.read().decode("utf-8", "replace")
        return status, response.headers.get("Location", ""), html, (time.perf_counter() - started) * 1000

    def logout(self):
        """Press the Log out button: a POST with the CSRF token from the cookie."""
        token = next((c.value for c in self.jar if c.name == "csrftoken"), "")
        return self.open("/logout/", {"csrfmiddlewaretoken": token})

    def login(self, username, password):
        _, _, html, _ = self.open("/login/")
        token = re.search(r'name="csrfmiddlewaretoken" value="([^"]+)"', html)
        data = {"csrfmiddlewaretoken": token.group(1) if token else "", "username": username, "password": password}
        return self.open("/login/", data)


def demo_users():
    """Pick an admin and a client from the database, plus ids for the page checks."""
    conn = connect()
    cur = conn.cursor()
    cur.execute("""SELECT u.username, e.first_name, e.last_name FROM users u JOIN employees e USING (employee_id)
                   WHERE u.role = 'admin' AND u.is_active
                   ORDER BY (u.username = 'admin_miir') DESC, u.user_id LIMIT 1""")
    admin = cur.fetchone()
    cur.execute("""SELECT u.username, c.first_name, c.last_name, u.customer_id FROM users u JOIN customers c USING (customer_id)
                   WHERE u.role = 'client' AND u.is_active
                     AND EXISTS (SELECT 1 FROM accounts a WHERE a.customer_id = u.customer_id)
                   ORDER BY (u.username = 'adil.nurpeisov19') DESC, u.user_id LIMIT 1""")
    client = cur.fetchone()
    if admin is None or client is None:
        conn.close()
        raise Stop("the users table has no active admin or client with an account",
                   "Run: python benchmark.py --reset")
    rule = password_rule()
    customer = client[3]
    admin = (admin[0], rule("admin", admin[1], admin[2]))     # (username, password)
    client = (client[0], rule("client", client[1], client[2]))
    ids = {"customer": customer}
    for key, sql in (("own_account", "SELECT min(account_id) FROM accounts WHERE customer_id = %s"),
                     ("other_account", "SELECT min(account_id) FROM accounts WHERE customer_id <> %s"),
                     ("own_loan", "SELECT min(loan_id) FROM loans WHERE customer_id = %s")):
        cur.execute(sql, [customer])
        ids[key] = cur.fetchone()[0]
    conn.close()
    return admin, client, ids


def page_checks(report, base, admin, client, ids):
    """Open pages like a person would. Each line: who, address, expected answer, time, meaning."""
    timings = []
    reset_hint = "Run: python benchmark.py --reset  (rebuilds the database and sets every demo password again)"

    def verify(answer, who, path, status, note, location=None, hint=""):
        code, where, html, ms = answer
        timings.append(ms)
        good = code == status and (location is None or where.split("?")[0] == location)
        detail = "no answer" if code == 0 else f"got {code}" + (f" -> {where}" if where else "")
        if code >= 500 and "Traceback" in html:
            detail += ", Django error page: open the address in a browser to see it"
        return report.check(good, f"{who:<7}{path:<30}{status} {ms:6.0f} ms  {note}", detail, hint)

    def expect(browser, who, path, status, note, location=None):
        return verify(browser.open(path), who, path, status, note, location)

    guest = Browser(base)
    expect(guest, "guest", "/", 302, "sent to the login page", "/login/")
    expect(guest, "guest", "/login/", 200, "login page")
    expect(guest, "guest", "/register/", 200, "registration page")
    expect(guest, "guest", "/staff/customers/", 302, "admin page asks to log in", "/login/")
    expect(guest, "guest", "/no-such-page/", 404, "unknown address")
    expect(guest, "guest", "/support/inbox/", 302, "support chat asks to log in", "/login/")

    user = Browser(base)
    verify(user.login(admin[0], "wrong-password"), "admin", "/login/", 200, "wrong password is rejected")
    if not verify(user.login(*admin), "admin", "/login/", 302, f"{admin[0]} logs in", "/",
                  reset_hint):
        return timings
    expect(user, "admin", "/", 302, "sent to the Dashboard", "/staff/dashboard/")
    for path, note in (("/staff/dashboard/", "Dashboard"), ("/staff/customers/", "customers"),
                       (f"/staff/customers/{ids['customer']}/", "one customer"),
                       ("/staff/customers/new/", "new customer form"), ("/staff/accounts/", "accounts"),
                       (f"/staff/accounts/{ids['own_account']}/", "one account"),
                       ("/staff/accounts/new/", "open account form"), ("/staff/transactions/", "transactions"),
                       ("/staff/loans/", "loans"), ("/staff/ref/branches/", "branches"),
                       ("/staff/ref/account-types/", "account types"), ("/staff/ref/loan-types/", "loan products")):
        expect(user, "admin", path, 200, note)
    expect(user, "admin", "/support/inbox/", 200, "support chat inbox")
    expect(user, "admin", "/client/", 403, "Client Panel is closed to admins")
    expect(user, "admin", "/logout/", 302, "a plain link does not log out", "/")
    verify(user.logout(), "admin", "/logout/", 302, "Log out button", "/login/")

    user = Browser(base)
    if not verify(user.login(*client), "client", "/login/", 302, f"{client[0]} logs in", "/",
                  reset_hint):
        return timings
    expect(user, "client", "/", 302, "sent to the Client Panel", "/client/")
    pages = [("/client/", "my accounts"), (f"/client/accounts/{ids['own_account']}/", "my account history"),
             ("/client/transfer/", "transfer form"), ("/client/loans/", "my loans"), ("/client/profile/", "profile")]
    if ids["own_loan"]:
        pages.append((f"/client/loans/{ids['own_loan']}/", "my loan schedule"))
    for path, note in pages:
        expect(user, "client", path, 200, note)
    if ids["other_account"]:
        expect(user, "client", f"/client/accounts/{ids['other_account']}/", 403, "someone else's account")
    expect(user, "client", "/staff/customers/", 403, "Admin Panel is closed to clients")
    expect(user, "client", "/staff/dashboard/", 403, "Dashboard is closed to clients")
    expect(user, "client", "/support/messages/", 200, "support chat window")
    expect(user, "client", "/support/inbox/", 403, "support inbox is closed to clients")
    verify(user.logout(), "client", "/logout/", 302, "Log out button", "/login/")

    # More logins with the password rule: every admin, the three newest clients, one switched-off client
    for username, password, active in extra_logins():
        if active:
            verify(Browser(base).login(username, password), "login", "/login/", 302, f"{username} / {password}", "/",
                   reset_hint)
        else:
            verify(Browser(base).login(username, password), "login", "/login/", 200,
                   f"{username}: switched-off login is refused")
    return timings


def extra_logins():
    """(username, password, is_active) for every admin, the three newest clients and one switched-off client."""
    rule = password_rule()
    conn = connect()
    cur = conn.cursor()
    cur.execute("""SELECT u.username, u.role, u.is_active,
                          COALESCE(e.first_name, c.first_name), COALESCE(e.last_name, c.last_name)
                   FROM users u
                   LEFT JOIN employees e USING (employee_id)
                   LEFT JOIN customers c ON c.customer_id = u.customer_id
                   WHERE (u.role = 'admin' AND u.is_active)
                      OR u.user_id IN (SELECT user_id FROM users WHERE role = 'client' AND is_active
                                       ORDER BY user_id DESC LIMIT 3)
                      OR u.user_id = (SELECT min(user_id) FROM users WHERE role = 'client' AND NOT is_active)
                   ORDER BY u.role, u.user_id""")
    rows = cur.fetchall()
    conn.close()
    return [(username, rule(role, first, last), active) for username, role, active, first, last in rows]


def start_server(host, port, output):
    return subprocess.Popen([sys.executable, str(ROOT / "manage.py"), "runserver", f"{host}:{port}", "--noreload"],
                            cwd=ROOT, env=os.environ.copy(), stdout=output, stderr=subprocess.STDOUT)


def step_website(report, args, address):
    report.section("Website")
    if port_open(address, args.port, timeout=1):
        raise Stop(f"port {args.port} is busy: another program (maybe an old site) uses it",
                   f"Close that program or run: python benchmark.py --port {args.port + 1}")
    admin, client, ids = demo_users()

    log = tempfile.NamedTemporaryFile(prefix="bank_site_", suffix=".log", delete=False)
    server = start_server(args.host, args.port, log)
    base = f"http://{address}:{args.port}"
    try:
        started = time.perf_counter()
        while not port_open(address, args.port, timeout=0.5):
            if server.poll() is not None or time.perf_counter() - started > 60:
                log.flush()
                print(tail(Path(log.name).read_text(encoding="utf-8", errors="replace"), 15))
                raise Stop("the site did not start", "Read the error above or send it to the team")
            time.sleep(0.3)
        report.ok(f"site started at {base}", f"{time.perf_counter() - started:.1f} s")
        timings = page_checks(report, base, admin, client, ids)
        if timings:
            report.info(f"{len(timings)} pages: median {statistics.median(timings):.0f} ms, "
                        f"slowest {max(timings):.0f} ms")
    finally:
        server.terminate()
        try:
            server.wait(timeout=10)
        except subprocess.TimeoutExpired:
            server.kill()
        log.close()
        try:
            os.unlink(log.name)
        except OSError:
            pass
    return admin, client


def can_open_browser():
    if os.name == "nt" or sys.platform == "darwin":
        return True
    return bool(os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY"))


def serve(args, address, admin, client, failed):
    url = f"http://{address}:{args.port}/"
    line = "=" * 64
    print("\n" + line)
    if failed:
        print(paint(f" {failed} check(s) failed, but the site still starts so you can look.", "33"))
    print(f" The site is running:  {paint(url, '1')}")
    print(f" Admin:   {admin[0]:<24} password {admin[1]}")
    print(f" Client:  {client[0]:<24} password {client[1]}")
    print(" Every admin: surname!2026. Every client: surname_firstname.")
    print(" All logins with their passwords: HOW_TO_RUN.md")
    print(" Press Ctrl+C to stop.")
    print(line + "\n")
    if not args.no_browser and can_open_browser():
        threading.Timer(2.0, webbrowser.open, [url]).start()
    run_child([sys.executable, str(ROOT / "manage.py"), "runserver", f"{args.host}:{args.port}"],
              env=os.environ.copy())
    print("\nThe site is stopped.")


# --------------------------------------------------------------------------- main
def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true", help="only check, then stop the site and exit")
    parser.add_argument("--reset", action="store_true", help="delete bank_db and restore it from the backup")
    parser.add_argument("--runs", type=int, default=3, help="runs per SQL query when timing (default 3)")
    parser.add_argument("--host", default="127.0.0.1", help="address for the site (Docker uses 0.0.0.0)")
    parser.add_argument("--port", type=int, default=8000, help="port for the site (default 8000)")
    parser.add_argument("--no-install", action="store_true", help="never install packages")
    parser.add_argument("--no-browser", action="store_true", help="do not open the browser")
    args = parser.parse_args()
    args.runs = max(1, args.runs)
    address = "127.0.0.1" if args.host in ("0.0.0.0", "::", "") else args.host

    os.chdir(ROOT)
    print(paint("Bank Management System: start and check", "1"))
    print(f"Project folder: {ROOT}")
    report = Report()
    users = None
    try:
        step_python(report, args)
        step_settings(report)
        step_database(report, args)
        step_speed(report, args)
        step_django(report)
        users = step_website(report, args, address)
    except Stop as stop:
        report.fail(stop.text, hint=stop.hint)
    except KeyboardInterrupt:
        print("\nStopped by Ctrl+C.")
        return 130
    report.summary()
    if users is None or args.check:
        return 1 if report.failed else 0
    serve(args, address, *users, report.failed)
    return 0


if __name__ == "__main__":
    sys.exit(main())
