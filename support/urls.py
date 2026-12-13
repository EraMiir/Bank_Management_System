from django.urls import path

from . import views

app_name = "support"

urlpatterns = [
    path("messages/", views.client_messages, name="messages"),
    path("send/", views.client_send, name="send"),
    path("inbox/", views.inbox, name="inbox"),
    path("inbox/<int:user_id>/", views.thread, name="thread"),
    path("inbox/<int:user_id>/messages/", views.thread_messages, name="thread_messages"),
]
