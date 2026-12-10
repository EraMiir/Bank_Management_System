from django.db import InterfaceError, OperationalError
from django.http import HttpResponse
from django.template.loader import render_to_string


class DatabaseUnavailableMiddleware:
    """If PostgreSQL cannot be reached, show a friendly 503 page instead of a crash."""

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        return self.get_response(request)

    def process_exception(self, request, exception):
        if isinstance(exception, (OperationalError, InterfaceError)):
            # Rendered without the request on purpose: the normal page layout
            # reads the logged-in user from the database, which is down.
            html = render_to_string("db_error.html", {"error": str(exception).strip()})
            return HttpResponse(html, status=503)
        return None
