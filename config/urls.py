from django.urls import include, path

urlpatterns = [
    path("", include("core.urls")),
    path("client/", include("client.urls")),
    path("staff/", include("staff.urls")),
    path("staff/dashboard/", include("dashboard.urls")),
    path("support/", include("support.urls")),
]
