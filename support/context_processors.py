from django.db import DatabaseError

from core.models import Loan
from core.roles import get_bank_user

from .models import SupportMessage


def unread(request):
    """Number of client messages no admin has read yet: the red badge next to Support in the admin menu."""
    user = getattr(request, "user", None)
    if user is None or not user.is_authenticated:
        return {}
    try:
        bank_user = get_bank_user(user)
        if bank_user is None or not bank_user.is_admin:
            return {}
        return {
            "support_unread": SupportMessage.objects.filter(from_staff=False, is_read=False).count(),
            # Loan applications waiting for a decision: the amber badge next to Loans in the sidebar
            "loans_pending": Loan.objects.filter(status="pending").count(),
        }
    except DatabaseError:
        return {}
