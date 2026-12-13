from decimal import Decimal

from django import forms

from core.forms import (BootstrapMixin, check_iin_matches_birth_date, validate_birth_date, validate_iin, validate_name,
                        validate_phone)
from core.models import Account, AccountType, Branch, Customer, LoanType, Transaction


class CustomerForm(BootstrapMixin, forms.ModelForm):
    class Meta:
        model = Customer
        fields = ["branch", "iin", "first_name", "last_name", "birth_date", "phone", "email", "address"]
        widgets = {"birth_date": forms.DateInput(attrs={"type": "date"}, format="%Y-%m-%d")}

    def clean_iin(self):
        iin = self.cleaned_data["iin"]
        validate_iin(iin)
        return iin

    def clean_phone(self):
        phone = self.cleaned_data["phone"]
        validate_phone(phone)
        return phone

    def clean_first_name(self):
        validate_name(self.cleaned_data["first_name"])
        return self.cleaned_data["first_name"].strip()

    def clean_last_name(self):
        validate_name(self.cleaned_data["last_name"])
        return self.cleaned_data["last_name"].strip()

    def clean_birth_date(self):
        validate_birth_date(self.cleaned_data["birth_date"])
        return self.cleaned_data["birth_date"]

    def clean(self):
        data = super().clean()
        check_iin_matches_birth_date(self, data.get("iin"), data.get("birth_date"))
        return data


class CustomerSearchForm(BootstrapMixin, forms.Form):
    q = forms.CharField(required=False, label="Search",
                        widget=forms.TextInput(attrs={"placeholder": "Name, IIN or phone"}))
    branch = forms.ModelChoiceField(queryset=Branch.objects.all(), required=False, empty_label="All branches")


class AccountOpenForm(BootstrapMixin, forms.ModelForm):
    class Meta:
        model = Account
        fields = ["customer", "account_type", "branch", "currency"]


class AccountFilterForm(BootstrapMixin, forms.Form):
    q = forms.CharField(required=False, label="Account number")
    status = forms.ChoiceField(choices=[("", "All statuses")] + Account.STATUS_CHOICES, required=False)
    account_type = forms.ModelChoiceField(queryset=AccountType.objects.all(), required=False, empty_label="All types")
    branch = forms.ModelChoiceField(queryset=Branch.objects.all(), required=False, empty_label="All branches")


class CashOperationForm(BootstrapMixin, forms.Form):
    operation = forms.ChoiceField(choices=[("deposit", "Cash deposit"), ("withdrawal", "Cash withdrawal")])
    amount = forms.DecimalField(max_digits=14, decimal_places=2, min_value=Decimal("1.00"))
    description = forms.CharField(max_length=200, required=False)


class TransactionFilterForm(BootstrapMixin, forms.Form):
    account = forms.CharField(required=False, label="Account number")
    type = forms.ChoiceField(choices=[("", "All types")] + Transaction.TYPE_CHOICES, required=False)
    status = forms.ChoiceField(choices=[("", "All statuses")] + Transaction.STATUS_CHOICES, required=False)
    date_from = forms.DateField(required=False, widget=forms.DateInput(attrs={"type": "date"}))
    date_to = forms.DateField(required=False, widget=forms.DateInput(attrs={"type": "date"}))


# Reference data (the "categories" of the bank): simple create / edit forms
class BranchForm(BootstrapMixin, forms.ModelForm):
    class Meta:
        model = Branch
        fields = ["branch_name", "city", "address", "phone", "opened_date"]
        widgets = {"opened_date": forms.DateInput(attrs={"type": "date"}, format="%Y-%m-%d")}

    def clean_phone(self):
        phone = self.cleaned_data["phone"]
        validate_phone(phone)
        return phone


class AccountTypeForm(BootstrapMixin, forms.ModelForm):
    class Meta:
        model = AccountType
        fields = ["type_name", "interest_rate", "min_balance"]

    def clean_interest_rate(self):
        rate = self.cleaned_data["interest_rate"]
        if rate < 0:
            raise forms.ValidationError("The rate cannot be negative.")
        return rate


class LoanTypeForm(BootstrapMixin, forms.ModelForm):
    class Meta:
        model = LoanType
        fields = ["type_name", "interest_rate", "max_amount", "max_term_months"]

    def clean(self):
        data = super().clean()
        for name in ("interest_rate", "max_amount", "max_term_months"):
            if data.get(name) is not None and data[name] <= 0:
                self.add_error(name, "Must be greater than zero.")
        return data
