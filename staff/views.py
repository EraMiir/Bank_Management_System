"""Admin Panel: bank staff manage customers, accounts, reference data and loans."""
from django.contrib import messages
from django.core.paginator import Paginator
from django.db import DatabaseError, connection, transaction as db_tx
from django.db.models import Count, ProtectedError, Q, Sum
from django.http import Http404
from django.shortcuts import get_object_or_404, redirect, render
from django.urls import reverse
from django.utils import timezone
from django.views.decorators.http import require_POST

from core.models import Account, AccountType, Branch, Customer, Loan, LoanType, Transaction
from core.roles import admin_required, db_error_text
from core.views import new_account_number

from .forms import (AccountFilterForm, AccountOpenForm, AccountTypeForm, BranchForm,
                    CashOperationForm, CustomerForm, CustomerSearchForm, LoanTypeForm,
                    TransactionFilterForm)


def paginate(request, queryset, per_page=15):
    page = Paginator(queryset, per_page).get_page(request.GET.get("page"))
    query = request.GET.copy()
    query.pop("page", None)
    return page, query.urlencode()


# --------------------------------------------------------------------------- customers
@admin_required
def customers(request):
    form = CustomerSearchForm(request.GET or None)
    qs = (Customer.objects.select_related("branch")
          .annotate(n_accounts=Count("accounts", distinct=True),
                    kzt_balance=Sum("accounts__balance", filter=Q(accounts__currency="KZT"))))
    if form.is_valid():
        q, branch = form.cleaned_data["q"], form.cleaned_data["branch"]
        if q:
            qs = qs.filter(Q(first_name__icontains=q) | Q(last_name__icontains=q) |
                           Q(iin__icontains=q) | Q(phone__icontains=q))
        if branch:
            qs = qs.filter(branch=branch)
    page, query = paginate(request, qs.order_by("last_name", "first_name"))
    return render(request, "staff/customers.html", {"form": form, "page": page, "query": query})


@admin_required
def customer_detail(request, pk):
    customer = get_object_or_404(Customer.objects.select_related("branch"), pk=pk)
    return render(request, "staff/customer_detail.html", {
        "customer": customer,
        "accounts": customer.accounts.select_related("account_type", "branch"),
        "loans": customer.loans.select_related("loan_type"),
        "login": getattr(customer, "login", None),
    })


@admin_required
def customer_form(request, pk=None):
    customer = get_object_or_404(Customer, pk=pk) if pk else None
    form = CustomerForm(request.POST or None, instance=customer)
    if request.method == "POST" and form.is_valid():
        try:
            saved = form.save()
        except DatabaseError as exc:
            messages.error(request, f"Not saved: {db_error_text(exc)}")
        else:
            messages.success(request, f"Customer {saved.full_name} saved.")
            return redirect("staff:customer_detail", pk=saved.pk)
    return render(request, "staff/form.html", {
        "form": form, "title": f"Edit {customer.full_name}" if customer else "New customer",
        "back_url": "staff:customers",
    })


@admin_required
@require_POST
def customer_delete(request, pk):
    customer = get_object_or_404(Customer, pk=pk)
    try:
        customer.delete()
    except (ProtectedError, DatabaseError):
        messages.error(request, f"{customer.full_name} has accounts, loans or a login, so the record "
                                "cannot be deleted. Close the accounts first.")
        return redirect("staff:customer_detail", pk=pk)
    messages.success(request, f"Customer {customer.full_name} deleted.")
    return redirect("staff:customers")


# --------------------------------------------------------------------------- accounts
@admin_required
def accounts(request):
    form = AccountFilterForm(request.GET or None)
    qs = Account.objects.select_related("customer", "account_type", "branch")
    if form.is_valid():
        d = form.cleaned_data
        if d["q"]:
            qs = qs.filter(account_number__icontains=d["q"].strip())
        if d["status"]:
            qs = qs.filter(status=d["status"])
        if d["account_type"]:
            qs = qs.filter(account_type=d["account_type"])
        if d["branch"]:
            qs = qs.filter(branch=d["branch"])
    page, query = paginate(request, qs.order_by("-balance"))
    return render(request, "staff/accounts.html", {"form": form, "page": page, "query": query})


@admin_required
def account_open(request):
    initial = {}
    if request.GET.get("customer"):
        customer = Customer.objects.filter(pk=request.GET["customer"]).first()
        if customer:
            initial = {"customer": customer, "branch": customer.branch_id}
    form = AccountOpenForm(request.POST or None, initial=initial)
    if request.method == "POST" and form.is_valid():
        account = form.save(commit=False)
        account.account_number = new_account_number()
        account.balance = 0
        account.status = "active"
        account.opened_at = timezone.now()
        try:
            account.save()
        except DatabaseError as exc:
            messages.error(request, f"Account was not opened: {db_error_text(exc)}")
        else:
            messages.success(request, f"Account {account.account_number} opened.")
            return redirect("staff:account_detail", pk=account.pk)
    return render(request, "staff/form.html",
                  {"form": form, "title": "Open an account", "back_url": "staff:accounts"})


@admin_required
def account_detail(request, pk):
    account = get_object_or_404(Account.objects.select_related("customer", "account_type", "branch"), pk=pk)
    cash_form = CashOperationForm(request.POST or None)
    if request.method == "POST" and cash_form.is_valid():
        d = cash_form.cleaned_data
        is_deposit = d["operation"] == "deposit"
        try:
            with db_tx.atomic():
                # The apply_transaction trigger changes the balance and blocks overdrafts
                Transaction.objects.create(
                    from_account=None if is_deposit else account,
                    to_account=account if is_deposit else None,
                    employee=request.bank_user.employee,
                    transaction_type=d["operation"], amount=d["amount"], status="completed",
                    description=d["description"] or ("Cash deposit" if is_deposit else "Cash withdrawal"),
                    created_at=timezone.now(),
                )
        except DatabaseError as exc:
            messages.error(request, f"Operation refused: {db_error_text(exc)}")
        else:
            messages.success(request, f"{d['operation'].capitalize()} of {d['amount']:,.2f} {account.currency} done.")
            return redirect("staff:account_detail", pk=pk)
    history = (Transaction.objects.filter(Q(from_account=account) | Q(to_account=account))
               .select_related("from_account", "to_account")[:20])
    return render(request, "staff/account_detail.html",
                  {"account": account, "cash_form": cash_form, "history": history})


@admin_required
@require_POST
def account_status(request, pk):
    account = get_object_or_404(Account, pk=pk)
    new_status = request.POST.get("status")
    if new_status not in dict(Account.STATUS_CHOICES):
        raise Http404
    if new_status == "closed" and account.balance != 0:
        messages.error(request, "Only an account with a zero balance can be closed.")
        return redirect("staff:account_detail", pk=pk)
    account.status = new_status
    account.closed_at = timezone.now() if new_status == "closed" else None
    account.save(update_fields=["status", "closed_at"])
    messages.success(request, f"Account {account.account_number} is now {new_status}.")
    return redirect("staff:account_detail", pk=pk)


# --------------------------------------------------------------------------- transactions
@admin_required
def transactions(request):
    form = TransactionFilterForm(request.GET or None)
    qs = Transaction.objects.select_related("from_account", "to_account", "employee")
    if form.is_valid():
        d = form.cleaned_data
        if d["account"]:
            number = d["account"].strip()
            qs = qs.filter(Q(from_account__account_number__icontains=number) |
                           Q(to_account__account_number__icontains=number))
        if d["type"]:
            qs = qs.filter(transaction_type=d["type"])
        if d["status"]:
            qs = qs.filter(status=d["status"])
        if d["date_from"]:
            qs = qs.filter(created_at__date__gte=d["date_from"])
        if d["date_to"]:
            qs = qs.filter(created_at__date__lte=d["date_to"])
    totals = qs.aggregate(n=Count("transaction_id"), volume=Sum("amount"))
    page, query = paginate(request, qs.order_by("-created_at"), per_page=25)
    return render(request, "staff/transactions.html",
                  {"form": form, "page": page, "query": query, "totals": totals})


# --------------------------------------------------------------------------- loans
@admin_required
def loans(request):
    status = request.GET.get("status", "pending")
    qs = Loan.objects.select_related("customer", "loan_type", "account", "approved_by")
    if status in dict(Loan.STATUS_CHOICES):
        qs = qs.filter(status=status)
    counts = dict(Loan.objects.order_by().values_list("status").annotate(n=Count("loan_id")))
    page, query = paginate(request, qs.order_by("-created_at"))
    return render(request, "staff/loans.html", {
        "page": page, "query": query, "status": status, "counts": counts,
        "statuses": Loan.STATUS_CHOICES,
    })


@admin_required
@require_POST
def loan_decision(request, pk):
    loan = get_object_or_404(Loan, pk=pk)
    employee = request.bank_user.employee
    if employee is None:
        messages.error(request, "Your login is not linked to an employee, so you cannot decide on loans.")
        return redirect("staff:loans")
    decision = request.POST.get("decision")
    try:
        with db_tx.atomic():
            if decision == "approve":
                # Procedure from file 04: approves, pays out the money and builds the schedule
                with connection.cursor() as cur:
                    cur.execute("CALL approve_loan(%s, %s)", [loan.loan_id, employee.employee_id])
            elif decision == "reject":
                if loan.status != "pending":
                    raise DatabaseError(f"Loan {loan.loan_id} is already {loan.status}")
                loan.status = "rejected"
                loan.approved_by = employee
                loan.save(update_fields=["status", "approved_by"])
            else:
                raise Http404
    except DatabaseError as exc:
        messages.error(request, f"Decision not saved: {db_error_text(exc)}")
    else:
        verb = "approved, money paid out" if decision == "approve" else "rejected"
        messages.success(request, f"Loan #{loan.loan_id} {verb}.")
    back_status = request.POST.get("back_status", "pending")
    return redirect(f"{reverse('staff:loans')}?status={back_status if back_status in dict(Loan.STATUS_CHOICES) else 'all'}")


# --------------------------------------------------------------------------- reference data CRUD
CRUD = {
    "branches": {
        "model": Branch, "form": BranchForm, "title": "Branches", "one": "branch",
        "columns": [("branch_name", "Name"), ("city", "City"), ("address", "Address"),
                    ("phone", "Phone"), ("opened_date", "Opened")],
    },
    "account-types": {
        "model": AccountType, "form": AccountTypeForm, "title": "Account types", "one": "account type",
        "columns": [("type_name", "Name"), ("interest_rate", "Rate, %"), ("min_balance", "Minimum balance")],
    },
    "loan-types": {
        "model": LoanType, "form": LoanTypeForm, "title": "Loan products", "one": "loan product",
        "columns": [("type_name", "Name"), ("interest_rate", "Base rate, %"),
                    ("max_amount", "Max amount"), ("max_term_months", "Max term, months")],
    },
}


def crud_config(slug):
    if slug not in CRUD:
        raise Http404
    return CRUD[slug]


@admin_required
def crud_list(request, slug):
    cfg = crud_config(slug)
    objects = cfg["model"].objects.all()
    rows = [(obj.pk, [getattr(obj, name) for name, _ in cfg["columns"]]) for obj in objects]
    return render(request, "staff/crud_list.html", {
        "slug": slug, "cfg": cfg, "rows": rows, "headers": [label for _, label in cfg["columns"]],
    })


@admin_required
def crud_form(request, slug, pk=None):
    cfg = crud_config(slug)
    obj = get_object_or_404(cfg["model"], pk=pk) if pk else None
    form = cfg["form"](request.POST or None, instance=obj)
    if request.method == "POST" and form.is_valid():
        try:
            form.save()
        except DatabaseError as exc:
            messages.error(request, f"Not saved: {db_error_text(exc)}")
        else:
            messages.success(request, f"{cfg['one'].capitalize()} saved.")
            return redirect("staff:crud_list", slug=slug)
    return render(request, "staff/form.html", {
        "form": form, "title": f"{'Edit' if obj else 'New'} {cfg['one']}",
        "back_url": "staff:crud_list", "back_arg": slug,
    })


@admin_required
@require_POST
def crud_delete(request, slug, pk):
    cfg = crud_config(slug)
    obj = get_object_or_404(cfg["model"], pk=pk)
    try:
        with db_tx.atomic():
            obj.delete()
    except (ProtectedError, DatabaseError):
        messages.error(request, f"This {cfg['one']} is used by other records and cannot be deleted.")
    else:
        messages.success(request, f"{cfg['one'].capitalize()} deleted.")
    return redirect("staff:crud_list", slug=slug)
