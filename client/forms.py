from decimal import Decimal

from django import forms

from core.forms import BootstrapMixin, validate_phone
from core.models import Account, Customer, LoanType, Transaction


class TransactionFilterForm(BootstrapMixin, forms.Form):
    """Filter for the history page. All fields are optional."""
    type = forms.ChoiceField(choices=[("", "All types")] + Transaction.TYPE_CHOICES, required=False)
    status = forms.ChoiceField(choices=[("", "All statuses")] + Transaction.STATUS_CHOICES, required=False)
    date_from = forms.DateField(required=False, widget=forms.DateInput(attrs={"type": "date"}))
    date_to = forms.DateField(required=False, widget=forms.DateInput(attrs={"type": "date"}))

    def clean(self):
        data = super().clean()
        if data.get("date_from") and data.get("date_to") and data["date_from"] > data["date_to"]:
            raise forms.ValidationError("'From' date must be before 'To' date.")
        return data


class TransferForm(BootstrapMixin, forms.Form):
    from_account = forms.ModelChoiceField(queryset=Account.objects.none(), label="From my account")
    to_account_number = forms.CharField(max_length=20, label="To account number",
                                        help_text="For example KZ91PIB000000000036")
    amount = forms.DecimalField(max_digits=14, decimal_places=2, min_value=Decimal("1.00"))
    description = forms.CharField(max_length=200, required=False)

    def __init__(self, customer, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.fields["from_account"].queryset = Account.objects.filter(customer=customer, status="active")
        self.fields["from_account"].label_from_instance = (
            lambda a: f"{a.account_number} · {a.account_type} · {a.balance:,.2f} {a.currency}")

    def clean_to_account_number(self):
        number = self.cleaned_data["to_account_number"].strip().upper()
        account = Account.objects.filter(account_number=number).first()
        if account is None:
            raise forms.ValidationError("No account with this number.")
        if account.status != "active":
            raise forms.ValidationError("This account cannot receive money now.")
        self.to_account = account
        return number

    def clean(self):
        data = super().clean()
        source, target = data.get("from_account"), getattr(self, "to_account", None)
        if source and target:
            if source.pk == target.pk:
                raise forms.ValidationError("Choose two different accounts.")
            if source.currency != target.currency:
                raise forms.ValidationError("Both accounts must have the same currency.")
            if data.get("amount") and data["amount"] > source.balance:
                self.add_error("amount", f"Not enough money: the balance is {source.balance:,.2f} {source.currency}.")
        return data


class LoanApplicationForm(BootstrapMixin, forms.Form):
    loan_type = forms.ModelChoiceField(queryset=LoanType.objects.all(), label="Loan product")
    amount = forms.DecimalField(max_digits=14, decimal_places=2, min_value=Decimal("10000"))
    term_months = forms.IntegerField(min_value=1, label="Term, months")
    account = forms.ModelChoiceField(queryset=Account.objects.none(), label="Pay the money to")

    def __init__(self, customer, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.fields["account"].queryset = Account.objects.filter(customer=customer, status="active", currency="KZT")

    def clean(self):
        data = super().clean()
        product = data.get("loan_type")
        if product:
            if data.get("amount") and data["amount"] > product.max_amount:
                self.add_error("amount", f"The maximum for {product.type_name} is {product.max_amount:,.0f} KZT.")
            if data.get("term_months") and data["term_months"] > product.max_term_months:
                self.add_error("term_months", f"The maximum term is {product.max_term_months} months.")
        return data


class ProfileForm(BootstrapMixin, forms.ModelForm):
    class Meta:
        model = Customer
        fields = ["phone", "email", "address"]

    def clean_phone(self):
        phone = self.cleaned_data["phone"]
        validate_phone(phone)
        return phone
