"""Dashboard / Analytics inside the Admin Panel.

Refresh = the filter form is sent again, so every KPI, chart and table is
queried from PostgreSQL once more. Nothing is cached and nothing is hard-coded.
"""
from datetime import date, timedelta

from django.db import DatabaseError, connection
from django.shortcuts import render
from django.utils import timezone

from core.models import Branch
from core.roles import admin_required, db_error_text

from . import queries as Q

PERIODS = [
    ("30", "Last 30 days"),
    ("90", "Last 90 days"),
    ("ytd", "This year"),
    ("all", "All time"),
]

TYPE_ORDER = ["deposit", "withdrawal", "transfer"]


def period_start(code):
    today = date.today()
    if code == "30":
        return today - timedelta(days=30)
    if code == "90":
        return today - timedelta(days=90)
    if code == "ytd":
        return date(today.year, 1, 1)
    return None


def fetch_all(sql, params):
    with connection.cursor() as cur:
        cur.execute(sql, params)
        columns = [c[0] for c in cur.description]
        return [dict(zip(columns, row)) for row in cur.fetchall()]


def fetch_one(sql, params):
    rows = fetch_all(sql, params)
    return rows[0] if rows else {}


def as_float(value):
    return float(value) if value is not None else 0.0


def percent_change(now, before):
    """Change in % against the previous period, or None when there is nothing to compare with."""
    if not before:
        return None
    return round((now - before) / before * 100, 1)


@admin_required
def index(request):
    branch_id = request.GET.get("branch") or None
    if branch_id and not branch_id.isdigit():
        branch_id = None
    period = request.GET.get("period", "ytd")
    if period not in dict(PERIODS):
        period = "ytd"
    date_from = period_start(period)
    # The previous period has the same length and ends where this one starts (no previous period for "All time")
    prev_from = date_from - (date.today() - date_from) if date_from else None
    params = {"branch": int(branch_id) if branch_id else None, "date_from": date_from, "prev_from": prev_from}

    context = {
        "branches": Branch.objects.all(), "periods": PERIODS,
        "branch_id": params["branch"], "period": period, "period_label": dict(PERIODS)[period],
        "loaded_at": timezone.now(), "error": None,
        "sql": {
            "Customers": Q.KPI_CUSTOMERS, "KZT balance": Q.KPI_BALANCE,
            "Transaction volume": Q.KPI_VOLUME, "Active loan portfolio": Q.KPI_LOANS,
            "Trend: new customers": Q.TREND_NEW_CUSTOMERS, "Trend: net money in": Q.TREND_NET_FLOW,
            "Trend: volume in the previous period": Q.TREND_VOLUME_PREV,
            "Monthly volume chart": Q.CHART_MONTHLY, "Balance by branch chart": Q.CHART_BRANCHES,
            "Loans by status chart": Q.CHART_LOAN_STATUS, "Top customers table": Q.TABLE_TOP_CUSTOMERS,
            "Loan products table": Q.TABLE_LOAN_PRODUCTS,
        },
    }
    try:
        with connection.cursor() as cur:
            cur.execute(Q.KPI_CUSTOMERS, params)
            customers = cur.fetchone()[0]
            cur.execute(Q.KPI_BALANCE, params)
            balance = cur.fetchone()[0]
        volume = fetch_one(Q.KPI_VOLUME, params)
        loans = fetch_one(Q.KPI_LOANS, params)

        trend = {"has_prev": date_from is not None}
        trend["net_flow"] = as_float(fetch_one(Q.TREND_NET_FLOW, params).get("net_flow"))
        if date_from is not None:
            new_customers = fetch_one(Q.TREND_NEW_CUSTOMERS, params)
            trend["new_customers"] = new_customers.get("this_period", 0)
            trend["new_customers_prev"] = new_customers.get("prev_period", 0)
            prev_volume = as_float(fetch_one(Q.TREND_VOLUME_PREV, params).get("volume"))
            trend["volume_pct"] = percent_change(as_float(volume.get("volume")), prev_volume)

        monthly = fetch_all(Q.CHART_MONTHLY, params)
        months = sorted({r["month"] for r in monthly})
        by_key = {(r["month"], r["transaction_type"]): as_float(r["volume"]) for r in monthly}
        monthly_chart = {
            "labels": months,
            "series": [{"name": t.capitalize(), "data": [by_key.get((m, t), 0) for m in months]}
                       for t in TYPE_ORDER],
        }

        branch_rows = fetch_all(Q.CHART_BRANCHES, params)
        branch_chart = {
            "labels": [r["branch_name"].replace("Pi-bank ", "") for r in branch_rows],
            "data": [as_float(r["kzt_balance"]) for r in branch_rows],
            "selected": [r["branch_id"] == params["branch"] for r in branch_rows],
        }

        status_rows = fetch_all(Q.CHART_LOAN_STATUS, params)
        status_chart = {
            "labels": [r["status"].capitalize() for r in status_rows],
            "data": [r["loans"] for r in status_rows],
            "amounts": [as_float(r["amount"]) for r in status_rows],
        }

        context.update({
            "kpi": {
                "customers": customers, "balance": balance,
                "volume": volume.get("volume", 0), "operations": volume.get("operations", 0),
                "portfolio": loans.get("portfolio", 0), "active_loans": loans.get("active_loans", 0),
                "pending": loans.get("pending", 0),
            },
            "trend": trend,
            "monthly_chart": monthly_chart, "branch_chart": branch_chart, "status_chart": status_chart,
            "top_customers": fetch_all(Q.TABLE_TOP_CUSTOMERS, params),
            "loan_products": fetch_all(Q.TABLE_LOAN_PRODUCTS, params),
        })
    except DatabaseError as exc:
        # The page still opens and says what went wrong instead of crashing
        context["error"] = db_error_text(exc)
    return render(request, "dashboard/index.html", context)
