"""Client Panel: a customer sees and changes only their own data."""
import secrets

from django.contrib import messages
from django.core.cache import cache
from django.core.exceptions import PermissionDenied
from django.core.paginator import Paginator
from django.db import DatabaseError, connection, transaction as db_tx
from django.db.models import Count, Q
from django.db.models.expressions import RawSQL
from django.shortcuts import get_object_or_404, redirect, render
from django.utils import timezone

from core.models import Account, Card, Loan, Transaction
from core.roles import client_required, db_error_text

from .forms import LoanApplicationForm, ProfileForm, TransactionFilterForm, TransferForm


def own_account_or_403(request, account_id):
    """The account must exist (404) and belong to the logged-in customer (403)."""
    account = get_object_or_404(Account.objects.select_related("account_type", "branch"), pk=account_id)
    if account.customer_id != request.bank_user.customer_id:
        raise PermissionDenied
    return account


@client_required
def home(request):
    customer = request.bank_user.customer
    accounts = Account.objects.filter(customer=customer).select_related("account_type", "branch")
    # PostgreSQL function from 04_functions_procedures_triggers.sql
    with connection.cursor() as cur:
        cur.execute("SELECT get_customer_total_balance(%s)", [customer.customer_id])
        total_kzt = cur.fetchone()[0]
    cards = Card.objects.filter(account__customer=customer).select_related("account").order_by("expiry_date")
    recent = (Transaction.objects
              .filter(Q(from_account__customer=customer) | Q(to_account__customer=customer))
              .select_related("from_account", "to_account")[:5])
    return render(request, "client/home.html", {
        "customer": customer, "accounts": accounts, "total_kzt": total_kzt,
        "cards": cards, "recent": recent, "own_ids": {a.account_id for a in accounts},
    })


@client_required
def account_detail(request, account_id):
    account = own_account_or_403(request, account_id)
    form = TransactionFilterForm(request.GET or None)
    history = (Transaction.objects
               .filter(Q(from_account=account) | Q(to_account=account))
               .select_related("from_account", "to_account"))
    if form.is_valid():
        data = form.cleaned_data
        if data["type"]:
            history = history.filter(transaction_type=data["type"])
        if data["status"]:
            history = history.filter(status=data["status"])
        if data["date_from"]:
            history = history.filter(created_at__date__gte=data["date_from"])
        if data["date_to"]:
            history = history.filter(created_at__date__lte=data["date_to"])
    page = Paginator(history.order_by("-created_at"), 15).get_page(request.GET.get("page"))
    query = request.GET.copy()
    query.pop("page", None)
    return render(request, "client/account_detail.html", {
        "account": account, "form": form, "page": page, "query": query.urlencode(),
    })


@client_required
def transfer(request):
    """Step 1 of 2: fill in the form. The checked transfer waits in the session for confirmation."""
    customer = request.bank_user.customer
    pending = request.session.get("pending_transfer")
    initial = {"from_account": request.GET.get("from")}
    if pending and request.GET.get("edit"):
        initial = {k: pending[k] for k in ("from_account", "to_account_number", "amount", "description")}
    form = TransferForm(customer, request.POST or None, initial=initial)
    if request.method == "POST" and form.is_valid():
        data = form.cleaned_data
        request.session["pending_transfer"] = {
            "from_account": data["from_account"].pk, "to_account_number": data["to_account_number"],
            "amount": str(data["amount"]), "description": data["description"],
            "token": secrets.token_urlsafe(16),  # one-time code of this transfer
        }
        # Post/Redirect/Get: the confirm page is a normal page, so Back or Refresh never sends the form again
        return redirect("client:transfer_confirm")
    return render(request, "client/transfer.html", {"form": form})


@client_required
def transfer_confirm(request):
    """Step 2 of 2: check and confirm. The money moves through CALL transfer_money(...)."""
    customer = request.bank_user.customer
    pending = request.session.get("pending_transfer")
    if not pending:
        messages.info(request, "There is no transfer waiting for confirmation. "
                               "If you just sent one, it is already in your history.")
        return redirect("client:transfer")
    # Check everything again: the balance or the other account may have changed since step 1
    form = TransferForm(customer, {k: pending[k] for k in ("from_account", "to_account_number", "amount", "description")})
    if not form.is_valid():
        request.session.pop("pending_transfer", None)
        return render(request, "client/transfer.html", {"form": form})
    data = form.cleaned_data
    if request.method != "POST":
        return render(request, "client/transfer_confirm.html", {
            "data": data, "to_account": form.to_account, "token": pending["token"],
            "balance_after": data["from_account"].balance - data["amount"],
        })
    request.session.pop("pending_transfer", None)
    token = request.POST.get("token", "")
    # cache.add is atomic: of two clicks that arrive together, only the first one gets through
    if token != pending["token"] or not cache.add(f"transfer-sent:{token}", True, 24 * 3600):
        messages.error(request, "This transfer was already sent. Check your history before you try again.")
        return redirect("client:account_detail", account_id=data["from_account"].account_id)
    try:
        with db_tx.atomic():
            with connection.cursor() as cur:
                cur.execute("CALL transfer_money(%s, %s, %s, %s)", [
                    data["from_account"].account_id, form.to_account.account_id,
                    data["amount"], data["description"] or "Transfer",
                ])
    except DatabaseError as exc:
        # Errors raised by the trigger (not enough money, frozen account) end up here
        messages.error(request, f"Transfer was not made: {db_error_text(exc)}")
        return redirect("client:transfer")
    messages.success(request, f"Sent {data['amount']:,.2f} {data['from_account'].currency} "
                              f"to {form.to_account.account_number}.")
    return redirect("client:account_detail", account_id=data["from_account"].account_id)


@client_required
def loans(request):
    customer = request.bank_user.customer
    my_loans = (Loan.objects.filter(customer=customer)
                .select_related("loan_type", "account")
                # PostgreSQL function calc_monthly_payment from file 04
                .annotate(monthly_payment=RawSQL(
                    "calc_monthly_payment(loans.amount, loans.interest_rate, loans.term_months)", []))
                # Repayment progress bar: payments made (on time or late) out of term_months
                .annotate(paid_count=Count("payments", filter=Q(payments__payment_date__isnull=False)))
                .prefetch_related("payments"))
    form = LoanApplicationForm(customer, request.POST or None)
    if request.method == "POST" and form.is_valid():
        data = form.cleaned_data
        try:
            with db_tx.atomic():
                Loan.objects.create(
                    customer=customer, loan_type=data["loan_type"], account=data["account"],
                    amount=data["amount"], interest_rate=data["loan_type"].interest_rate,
                    term_months=data["term_months"], status="pending", created_at=timezone.now(),
                )
        except DatabaseError as exc:
            # The check_loan trigger also guards the product limits
            messages.error(request, f"Application was not saved: {db_error_text(exc)}")
        else:
            messages.success(request, "Your application is sent. A bank employee will review it.")
            return redirect("client:loans")
    return render(request, "client/loans.html", {"loans": my_loans, "form": form})


@client_required
def loan_detail(request, loan_id):
    loan = get_object_or_404(Loan.objects.select_related("loan_type", "account"), pk=loan_id)
    if loan.customer_id != request.bank_user.customer_id:
        raise PermissionDenied
    return render(request, "client/loan_detail.html",
                  {"loan": loan, "payments": loan.payments.all()})


@client_required
def profile(request):
    customer = request.bank_user.customer
    form = ProfileForm(request.POST or None, instance=customer)
    if request.method == "POST" and form.is_valid():
        try:
            form.save()
        except DatabaseError as exc:
            messages.error(request, f"Profile was not saved: {db_error_text(exc)}")
        else:
            messages.success(request, "Profile updated.")
            return redirect("client:profile")
    return render(request, "client/profile.html", {"customer": customer, "form": form})
