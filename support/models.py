"""Support chat between clients and bank staff.

This is the only table that Django creates itself (python manage.py migrate),
like its own login tables. The 11 bank tables come from the SQL scripts.
"""
from django.conf import settings
from django.db import models


class SupportMessage(models.Model):
    """One chat message. All messages of one client login form one conversation."""
    client = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE,
                               related_name="support_messages")
    # Who wrote it: the client, an admin, or nobody (automatic answer)
    author = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.SET_NULL,
                               null=True, blank=True, related_name="+")
    from_staff = models.BooleanField(default=False)
    text = models.TextField(max_length=1000)
    created_at = models.DateTimeField(auto_now_add=True)
    is_read = models.BooleanField(default=False)  # read by the other side

    class Meta:
        db_table = "support_messages"
        ordering = ["created_at", "id"]
        indexes = [models.Index(fields=["client", "id"])]

    @property
    def author_name(self):
        if not self.from_staff:
            return self.client.get_full_name() or self.client.username
        if self.author is None:
            return "Pi-bank bot"
        return f"{self.author.first_name or self.author.username} · support"

    def as_dict(self):
        return {"id": self.id, "text": self.text, "from_staff": self.from_staff,
                "author": self.author_name, "time": self.created_at.strftime("%d.%m %H:%M")}
