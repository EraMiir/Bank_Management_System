"""Passwords of the demo users: one rule for everybody.

    admin (the project team)   surname!2026          admin_miir        -> miir!2026
    client                     surname_firstname     adil.nurpeisov19  -> nurpeisov_adil

`python manage.py sync_users` sets these passwords. This file has no Django imports,
so benchmark.py uses the same rule to log in during its checks.
"""


def demo_password(role, first_name, last_name):
    """Password of a demo user, from the role and the name of the employee or customer behind the login."""
    if role == "admin":
        return f"{last_name.lower()}!2026"
    return f"{last_name.lower()}_{first_name.lower()}"
