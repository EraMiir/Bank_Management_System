import random

from django.contrib import messages
from django.contrib.auth import login, logout
from django.contrib.auth.models import User
from django.contrib.auth.views import LoginView
from django.db import DatabaseError, transaction as db_tx
from django.shortcuts import redirect, render
from django.utils import timezone

from .forms import RegistrationForm
from .models import Account, AccountType, BankUser, Customer
from .roles import db_error_text, get_bank_user


class BankLoginView(LoginView):
    template_name = "core/login.html"
    redirect_authenticated_user = True

    def form_valid(self, form):
        bank_user = BankUser.objects.filter(username=form.get_user().username).first()
        if bank_user is None or not bank_user.is_active:
            messages.error(self.request, "This login is not linked to an active bank user.")
            return redirect("login")
        return super().form_valid(form)


def logout_view(request):
    """Logs out only with the Log out button (POST), so a link on another site cannot log a user out."""
    if request.method != "POST":
        return redirect("home")
    logout(request)
    messages.info(request, "You have logged out.")
    return redirect("login")


def home(request):
    """Sends each role to its own panel."""
    if not request.user.is_authenticated:
        return redirect("login")
    bank_user = get_bank_user(request.user)
    if bank_user is None:
        logout(request)
        messages.error(request, "Your account is not active. Contact the bank.")
        return redirect("login")
    if bank_user.is_admin:
        return redirect("dashboard:index")
    return redirect("client:home")


def new_account_number():
    while True:
        number = f"KZ{random.randint(10, 99)}PIB{random.randint(0, 10**12 - 1):012d}"
        if not Account.objects.filter(account_number=number).exists():
            return number


def register(request):
    """New customer: creates the customer, a current account and the login in one transaction."""
    if request.user.is_authenticated:
        return redirect("home")
    form = RegistrationForm(request.POST or None)
    if request.method == "POST" and form.is_valid():
        data = form.cleaned_data
        try:
            with db_tx.atomic():
                customer = Customer.objects.create(
                    branch=data["branch"], iin=data["iin"],
                    first_name=data["first_name"].strip(), last_name=data["last_name"].strip(),
                    birth_date=data["birth_date"], phone=data["phone"], email=data["email"],
                    registered_at=timezone.now(),
                )
                current = AccountType.objects.filter(type_name="Current").first() or AccountType.objects.first()
                Account.objects.create(
                    account_number=new_account_number(), customer=customer,
                    account_type=current, branch=data["branch"], balance=0,
                    currency="KZT", status="active", opened_at=timezone.now(),
                )
                user = User.objects.create_user(username=data["username"], password=data["password1"],
                                                first_name=customer.first_name, last_name=customer.last_name)
                BankUser.objects.create(username=user.username, password_hash=user.password,
                                        role=BankUser.ROLE_CLIENT, customer=customer)
        except DatabaseError as exc:
            messages.error(request, f"Registration failed: {db_error_text(exc)}")
        else:
            login(request, user)
            messages.success(request, "Welcome! Your current account in KZT is open.")
            return redirect("client:home")
    return render(request, "core/register.html", {"form": form})
