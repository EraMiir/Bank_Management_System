from django.urls import path

from . import views

app_name = "client"

urlpatterns = [
    path("", views.home, name="home"),
    path("accounts/<int:account_id>/", views.account_detail, name="account_detail"),
    path("transfer/", views.transfer, name="transfer"),
    path("transfer/confirm/", views.transfer_confirm, name="transfer_confirm"),
    path("loans/", views.loans, name="loans"),
    path("loans/<int:loan_id>/", views.loan_detail, name="loan_detail"),
    path("profile/", views.profile, name="profile"),
]
