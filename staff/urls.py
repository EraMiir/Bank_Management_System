from django.urls import path

from . import views

app_name = "staff"

urlpatterns = [
    path("customers/", views.customers, name="customers"),
    path("customers/new/", views.customer_form, name="customer_new"),
    path("customers/<int:pk>/", views.customer_detail, name="customer_detail"),
    path("customers/<int:pk>/edit/", views.customer_form, name="customer_edit"),
    path("customers/<int:pk>/delete/", views.customer_delete, name="customer_delete"),

    path("accounts/", views.accounts, name="accounts"),
    path("accounts/new/", views.account_open, name="account_open"),
    path("accounts/<int:pk>/", views.account_detail, name="account_detail"),
    path("accounts/<int:pk>/status/", views.account_status, name="account_status"),

    path("transactions/", views.transactions, name="transactions"),

    path("loans/", views.loans, name="loans"),
    path("loans/<int:pk>/decision/", views.loan_decision, name="loan_decision"),

    path("ref/<slug:slug>/", views.crud_list, name="crud_list"),
    path("ref/<slug:slug>/new/", views.crud_form, name="crud_new"),
    path("ref/<slug:slug>/<int:pk>/edit/", views.crud_form, name="crud_edit"),
    path("ref/<slug:slug>/<int:pk>/delete/", views.crud_delete, name="crud_delete"),
]
