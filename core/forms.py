import re
from datetime import date

from django import forms
from django.contrib.auth.models import User
from django.contrib.auth.password_validation import validate_password

from .models import BankUser, Branch, Customer


class BootstrapMixin:
    """Adds Bootstrap CSS classes to every widget of the form."""

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        for field in self.fields.values():
            widget = field.widget
            if isinstance(widget, (forms.CheckboxInput,)):
                widget.attrs.setdefault("class", "form-check-input")
            elif isinstance(widget, forms.Select):
                widget.attrs.setdefault("class", "form-select")
            else:
                widget.attrs.setdefault("class", "form-control")


def validate_iin(value):
    if not re.fullmatch(r"\d{12}", value or ""):
        raise forms.ValidationError("IIN must be exactly 12 digits.")


def validate_phone(value):
    if not re.fullmatch(r"\+?\d{10,15}", value or ""):
        raise forms.ValidationError("Enter the phone as digits, for example +77011234567.")


MIN_AGE = 18  # the bank serves adults only


def validate_name(value):
    """Letters of any alphabet, with single spaces, hyphens or apostrophes between parts."""
    if not re.fullmatch(r"[^\W\d_]+(?:[ '\-][^\W\d_]+)*", (value or "").strip()):
        raise forms.ValidationError("Use letters only (a space, hyphen or apostrophe between parts is fine).")


def validate_birth_date(value):
    today = date.today()
    if value > today:
        raise forms.ValidationError("The birth date cannot be in the future.")
    age = today.year - value.year - ((today.month, today.day) < (value.month, value.day))
    if age < MIN_AGE:
        raise forms.ValidationError(f"The customer must be at least {MIN_AGE} years old.")
    if value.year < 1900:
        raise forms.ValidationError("Check the year of birth.")


def check_iin_matches_birth_date(form, iin, birth_date):
    """A Kazakh IIN starts with the birth date (YYMMDD); the 7th digit gives the century (3-4: 1900s, 5-6: 2000s)."""
    if not iin or not birth_date or not re.fullmatch(r"\d{12}", iin):
        return
    century_ok = {"3": 1900, "4": 1900, "5": 2000, "6": 2000}.get(iin[6]) == birth_date.year // 100 * 100
    if iin[:6] != birth_date.strftime("%y%m%d") or not century_ok:
        form.add_error("iin", "The IIN does not match the birth date: its first 6 digits are the birth date (YYMMDD) "
                              "and the 7th digit is 3 or 4 for the 1900s, 5 or 6 for the 2000s.")


class RegistrationForm(BootstrapMixin, forms.Form):
    first_name = forms.CharField(max_length=50, validators=[validate_name])
    last_name = forms.CharField(max_length=50, validators=[validate_name])
    iin = forms.CharField(label="IIN", max_length=12, validators=[validate_iin])
    birth_date = forms.DateField(widget=forms.DateInput(attrs={"type": "date"}), validators=[validate_birth_date])
    phone = forms.CharField(max_length=20, validators=[validate_phone])
    email = forms.EmailField(required=False)
    branch = forms.ModelChoiceField(queryset=Branch.objects.all(), label="Your branch")
    username = forms.CharField(max_length=50)
    password1 = forms.CharField(label="Password", widget=forms.PasswordInput)
    password2 = forms.CharField(label="Repeat password", widget=forms.PasswordInput)

    def clean_iin(self):
        iin = self.cleaned_data["iin"]
        if Customer.objects.filter(iin=iin).exists():
            raise forms.ValidationError("A customer with this IIN is already registered.")
        return iin

    def clean_phone(self):
        phone = self.cleaned_data["phone"]
        if Customer.objects.filter(phone=phone).exists():
            raise forms.ValidationError("This phone number is already used.")
        return phone

    def clean_email(self):
        email = self.cleaned_data.get("email") or None
        if email and Customer.objects.filter(email=email).exists():
            raise forms.ValidationError("This email is already used.")
        return email

    def clean_username(self):
        username = self.cleaned_data["username"].strip()
        if User.objects.filter(username=username).exists() or BankUser.objects.filter(username=username).exists():
            raise forms.ValidationError("This username is taken.")
        return username

    def clean(self):
        data = super().clean()
        check_iin_matches_birth_date(self, data.get("iin"), data.get("birth_date"))
        p1, p2 = data.get("password1"), data.get("password2")
        if p1 and p2 and p1 != p2:
            self.add_error("password2", "Passwords do not match.")
        elif p1:
            try:
                validate_password(p1)
            except forms.ValidationError as err:
                self.add_error("password1", err)
        return data
