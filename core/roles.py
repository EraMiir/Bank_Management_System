"""Role checks for the two panels.

Every client and admin view is wrapped in @client_required or @admin_required.
The check runs on the server for every request, so typing an admin URL
or someone else's account id in the address bar does not give access.
"""
from functools import wraps

from django.contrib.auth.decorators import login_required
from django.core.exceptions import PermissionDenied

from .models import BankUser


def get_bank_user(user):
    """Return the row of the `users` table for a logged-in Django user, or None."""
    if not user.is_authenticated:
        return None
    return (BankUser.objects.select_related("customer", "employee")
            .filter(username=user.username, is_active=True).first())


def role_required(role):
    def decorator(view):
        @wraps(view)
        @login_required
        def wrapped(request, *args, **kwargs):
            bank_user = get_bank_user(request.user)
            if bank_user is None or bank_user.role != role:
                raise PermissionDenied
            if role == BankUser.ROLE_CLIENT and bank_user.customer_id is None:
                raise PermissionDenied
            request.bank_user = bank_user
            return view(request, *args, **kwargs)
        return wrapped
    return decorator


client_required = role_required(BankUser.ROLE_CLIENT)
admin_required = role_required(BankUser.ROLE_ADMIN)


def db_error_text(exc):
    """First line of a PostgreSQL error, e.g. the message raised by a trigger."""
    text = str(exc).strip().splitlines()[0] if str(exc).strip() else "Database error"
    return text.replace("ERROR:  ", "")
