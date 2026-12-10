"""Creates Django logins for every row of the `users` table.

Run once after loading the SQL scripts:
    python manage.py sync_users

Passwords follow one rule (core/demo_logins.py): admins use surname!2026,
clients use surname_firstname. The same Django password hash is written back
to users.password_hash.
"""
from django.contrib.auth.models import User
from django.core.management.base import BaseCommand
from django.db import transaction

from core.demo_logins import demo_password
from core.models import BankUser


class Command(BaseCommand):
    help = "Create or update Django logins for all rows of the users table"

    @transaction.atomic
    def handle(self, *args, **options):
        created = updated = 0
        admins = []
        for bank_user in BankUser.objects.select_related("customer", "employee").order_by("user_id"):
            person = bank_user.customer or bank_user.employee
            if person is None:
                self.stdout.write(self.style.WARNING(f"Skipped {bank_user.username}: no customer or employee"))
                continue
            password = demo_password(bank_user.role, person.first_name, person.last_name)
            user, is_new = User.objects.get_or_create(username=bank_user.username)
            user.first_name = person.first_name
            user.last_name = person.last_name
            user.is_active = bank_user.is_active
            user.set_password(password)
            user.save()
            BankUser.objects.filter(pk=bank_user.pk).update(password_hash=user.password)
            created += is_new
            updated += not is_new
            if bank_user.role == BankUser.ROLE_ADMIN:
                admins.append((bank_user.username, password))

        self.stdout.write(self.style.SUCCESS(f"Logins ready: {created} created, {updated} updated."))
        self.stdout.write("Admins (surname!2026):")
        for username, password in admins:
            self.stdout.write(f"  {username:<20} {password}")
        self.stdout.write("Clients: surname_firstname, for example adil.nurpeisov19 / nurpeisov_adil")
