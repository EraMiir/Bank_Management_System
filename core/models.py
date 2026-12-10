"""Django models for the existing bank tables.

The tables, constraints, triggers and procedures are created by the SQL
scripts 01-07. That is why every model has managed = False: Django reads
and writes these tables but never creates, changes or drops them.
"""
from datetime import date

from django.db import models
from django.utils import timezone


class Branch(models.Model):
    branch_id = models.AutoField(primary_key=True)
    branch_name = models.CharField(max_length=100, unique=True)
    city = models.CharField(max_length=50)
    address = models.CharField(max_length=200)
    phone = models.CharField(max_length=20, blank=True, null=True)
    opened_date = models.DateField(default=date.today)

    class Meta:
        managed = False
        db_table = "branches"
        ordering = ["branch_name"]

    def __str__(self):
        return self.branch_name


class Employee(models.Model):
    employee_id = models.AutoField(primary_key=True)
    branch = models.ForeignKey(Branch, models.PROTECT, db_column="branch_id")
    first_name = models.CharField(max_length=50)
    last_name = models.CharField(max_length=50)
    position = models.CharField(max_length=50)
    email = models.CharField(max_length=100, unique=True)
    phone = models.CharField(max_length=20, blank=True, null=True)
    hire_date = models.DateField(default=date.today)
    salary = models.DecimalField(max_digits=12, decimal_places=2, blank=True, null=True)

    class Meta:
        managed = False
        db_table = "employees"

    def __str__(self):
        return f"{self.first_name} {self.last_name}"


class Customer(models.Model):
    customer_id = models.AutoField(primary_key=True)
    branch = models.ForeignKey(Branch, models.PROTECT, db_column="branch_id")
    iin = models.CharField("IIN", max_length=12, unique=True)
    first_name = models.CharField(max_length=50)
    last_name = models.CharField(max_length=50)
    birth_date = models.DateField()
    phone = models.CharField(max_length=20, unique=True)
    email = models.CharField(max_length=100, unique=True, blank=True, null=True)
    address = models.CharField(max_length=200, blank=True, null=True)
    registered_at = models.DateTimeField(default=timezone.now)

    class Meta:
        managed = False
        db_table = "customers"
        ordering = ["last_name", "first_name"]

    def __str__(self):
        return f"{self.first_name} {self.last_name}"

    @property
    def full_name(self):
        return f"{self.first_name} {self.last_name}"


class BankUser(models.Model):
    """Row of the `users` table: login name, role and link to a customer or employee.

    Passwords are checked by Django's own auth system (auth_user table);
    password_hash here keeps a copy of the same Django hash.
    """
    ROLE_ADMIN = "admin"
    ROLE_CLIENT = "client"

    user_id = models.AutoField(primary_key=True)
    username = models.CharField(max_length=50, unique=True)
    password_hash = models.CharField(max_length=255)
    role = models.CharField(max_length=10, choices=[(ROLE_ADMIN, "Admin"), (ROLE_CLIENT, "Client")])
    customer = models.OneToOneField(Customer, models.PROTECT, db_column="customer_id",
                                    blank=True, null=True, related_name="login")
    employee = models.OneToOneField(Employee, models.PROTECT, db_column="employee_id",
                                    blank=True, null=True, related_name="login")
    is_active = models.BooleanField(default=True)
    created_at = models.DateTimeField(default=timezone.now)

    class Meta:
        managed = False
        db_table = "users"

    def __str__(self):
        return f"{self.username} ({self.role})"

    @property
    def is_admin(self):
        return self.role == self.ROLE_ADMIN

    @property
    def is_client(self):
        return self.role == self.ROLE_CLIENT


class AccountType(models.Model):
    account_type_id = models.AutoField(primary_key=True)
    type_name = models.CharField(max_length=50, unique=True)
    interest_rate = models.DecimalField(max_digits=5, decimal_places=2, default=0)
    min_balance = models.DecimalField(max_digits=14, decimal_places=2, default=0)

    class Meta:
        managed = False
        db_table = "account_types"
        ordering = ["type_name"]

    def __str__(self):
        return self.type_name


class Account(models.Model):
    STATUS_CHOICES = [("active", "Active"), ("frozen", "Frozen"), ("closed", "Closed")]
    CURRENCY_CHOICES = [("KZT", "KZT"), ("USD", "USD")]

    account_id = models.AutoField(primary_key=True)
    account_number = models.CharField(max_length=20, unique=True)
    customer = models.ForeignKey(Customer, models.PROTECT, db_column="customer_id", related_name="accounts")
    account_type = models.ForeignKey(AccountType, models.PROTECT, db_column="account_type_id")
    branch = models.ForeignKey(Branch, models.PROTECT, db_column="branch_id")
    balance = models.DecimalField(max_digits=14, decimal_places=2, default=0)
    currency = models.CharField(max_length=3, choices=CURRENCY_CHOICES, default="KZT")
    status = models.CharField(max_length=10, choices=STATUS_CHOICES, default="active")
    opened_at = models.DateTimeField(default=timezone.now)
    closed_at = models.DateTimeField(blank=True, null=True)

    class Meta:
        managed = False
        db_table = "accounts"
        ordering = ["account_id"]

    def __str__(self):
        return f"{self.account_number} ({self.currency})"


class Card(models.Model):
    card_id = models.AutoField(primary_key=True)
    account = models.ForeignKey(Account, models.PROTECT, db_column="account_id", related_name="cards")
    card_number = models.CharField(max_length=16, unique=True)
    card_type = models.CharField(max_length=10)
    expiry_date = models.DateField()
    status = models.CharField(max_length=10, default="active")

    class Meta:
        managed = False
        db_table = "cards"

    @property
    def masked_number(self):
        n = self.card_number
        return f"{n[:4]} **** **** {n[-4:]}"


class Transaction(models.Model):
    TYPE_CHOICES = [("deposit", "Deposit"), ("withdrawal", "Withdrawal"), ("transfer", "Transfer")]
    STATUS_CHOICES = [("completed", "Completed"), ("pending", "Pending"), ("failed", "Failed")]

    transaction_id = models.AutoField(primary_key=True)
    from_account = models.ForeignKey(Account, models.PROTECT, db_column="from_account_id",
                                     blank=True, null=True, related_name="outgoing")
    to_account = models.ForeignKey(Account, models.PROTECT, db_column="to_account_id",
                                   blank=True, null=True, related_name="incoming")
    employee = models.ForeignKey(Employee, models.PROTECT, db_column="employee_id", blank=True, null=True)
    transaction_type = models.CharField(max_length=10, choices=TYPE_CHOICES)
    amount = models.DecimalField(max_digits=14, decimal_places=2)
    status = models.CharField(max_length=10, choices=STATUS_CHOICES, default="completed")
    description = models.CharField(max_length=200, blank=True, null=True)
    created_at = models.DateTimeField(default=timezone.now)

    class Meta:
        managed = False
        db_table = "transactions"
        ordering = ["-created_at"]


class LoanType(models.Model):
    loan_type_id = models.AutoField(primary_key=True)
    type_name = models.CharField(max_length=50, unique=True)
    interest_rate = models.DecimalField(max_digits=5, decimal_places=2)
    max_amount = models.DecimalField(max_digits=14, decimal_places=2)
    max_term_months = models.IntegerField()

    class Meta:
        managed = False
        db_table = "loan_types"
        ordering = ["type_name"]

    def __str__(self):
        return f"{self.type_name} ({self.interest_rate}%)"


class Loan(models.Model):
    STATUS_CHOICES = [("pending", "Pending"), ("approved", "Approved"),
                      ("rejected", "Rejected"), ("closed", "Closed")]

    loan_id = models.AutoField(primary_key=True)
    customer = models.ForeignKey(Customer, models.PROTECT, db_column="customer_id", related_name="loans")
    loan_type = models.ForeignKey(LoanType, models.PROTECT, db_column="loan_type_id")
    account = models.ForeignKey(Account, models.PROTECT, db_column="account_id", related_name="loans")
    approved_by = models.ForeignKey(Employee, models.PROTECT, db_column="approved_by", blank=True, null=True)
    amount = models.DecimalField(max_digits=14, decimal_places=2)
    interest_rate = models.DecimalField(max_digits=5, decimal_places=2)
    term_months = models.IntegerField()
    status = models.CharField(max_length=10, choices=STATUS_CHOICES, default="pending")
    start_date = models.DateField(blank=True, null=True)
    created_at = models.DateTimeField(default=timezone.now)

    class Meta:
        managed = False
        db_table = "loans"
        ordering = ["-created_at"]


class LoanPayment(models.Model):
    payment_id = models.AutoField(primary_key=True)
    loan = models.ForeignKey(Loan, models.PROTECT, db_column="loan_id", related_name="payments")
    due_date = models.DateField()
    payment_date = models.DateField(blank=True, null=True)
    amount = models.DecimalField(max_digits=14, decimal_places=2)
    status = models.CharField(max_length=10, default="scheduled")

    class Meta:
        managed = False
        db_table = "loan_payments"
        ordering = ["due_date"]
