from django.db import DatabaseError

from .roles import get_bank_user


def bank_user(request):
    """Makes `bank_user` (row of the users table) available in every template."""
    try:
        return {"bank_user": get_bank_user(request.user)}
    except DatabaseError:
        return {"bank_user": None}
