"""Support chat: JSON endpoints for the client chat window and pages for admins."""
from django.contrib.auth.models import User
from django.db.models import Count, Max, Q
from django.http import Http404, JsonResponse
from django.shortcuts import get_object_or_404, redirect, render
from django.views.decorators.http import require_GET, require_POST

from core.models import BankUser
from core.roles import admin_required, client_required

from .models import SupportMessage

MAX_LENGTH = 1000
AUTO_REPLY = ("Hi! This is Pi-bank support. Thank you for your message: an operator will answer "
              "right here in this chat. We work every day from 9:00 to 21:00.")


def _clean(text):
    return (text or "").strip()[:MAX_LENGTH]


def _after(request):
    try:
        return int(request.GET.get("after") or 0)
    except ValueError:
        return 0


def _payload(qs, unread):
    return JsonResponse({"messages": [m.as_dict() for m in qs], "unread": unread})


# --------------------------------------------------------------------------- client side (chat window)
@client_required
@require_GET
def client_messages(request):
    """New messages of my conversation. ?read=1 when the chat window is open."""
    mine = SupportMessage.objects.filter(client=request.user)
    if request.GET.get("read") == "1":
        mine.filter(from_staff=True, is_read=False).update(is_read=True)
    new = mine.filter(id__gt=_after(request)).select_related("client", "author")
    return _payload(new, mine.filter(from_staff=True, is_read=False).count())


@client_required
@require_POST
def client_send(request):
    text = _clean(request.POST.get("text"))
    if not text:
        return JsonResponse({"error": "Write a message first."}, status=400)
    first = not SupportMessage.objects.filter(client=request.user).exists()
    SupportMessage.objects.create(client=request.user, author=request.user, text=text)
    if first:  # automatic answer to the very first message
        SupportMessage.objects.create(client=request.user, author=None, from_staff=True, text=AUTO_REPLY)
    return JsonResponse({"ok": True})


# --------------------------------------------------------------------------- admin side
@admin_required
def inbox(request):
    """All conversations, newest first, with the number of unread client messages."""
    rows = (SupportMessage.objects.values("client")
            .annotate(last_id=Max("id"), unread=Count("id", filter=Q(from_staff=False, is_read=False)))
            .order_by("-last_id"))
    last = SupportMessage.objects.select_related("client", "author").in_bulk([r["last_id"] for r in rows])
    threads = [{"client": last[r["last_id"]].client, "last": last[r["last_id"]], "unread": r["unread"]} for r in rows]
    return render(request, "support/inbox.html", {"threads": threads})


def _client_or_404(user_id):
    client = get_object_or_404(User, pk=user_id)
    bank_user = BankUser.objects.select_related("customer").filter(username=client.username).first()
    if bank_user is None or bank_user.role != BankUser.ROLE_CLIENT:
        raise Http404
    return client, bank_user


@admin_required
def thread(request, user_id):
    client, bank_user = _client_or_404(user_id)
    if request.method == "POST":
        text = _clean(request.POST.get("text"))
        if text:
            SupportMessage.objects.create(client=client, author=request.user, from_staff=True, text=text)
        return redirect("support:thread", user_id=user_id)
    SupportMessage.objects.filter(client=client, from_staff=False, is_read=False).update(is_read=True)
    messages_qs = SupportMessage.objects.filter(client=client).select_related("client", "author")
    return render(request, "support/thread.html", {
        "client": client, "customer": bank_user.customer, "chat": messages_qs,
        "last_id": max([m.id for m in messages_qs], default=0),
    })


@admin_required
@require_GET
def thread_messages(request, user_id):
    """New messages of one conversation for the open admin page (it asks every few seconds)."""
    client, _ = _client_or_404(user_id)
    SupportMessage.objects.filter(client=client, from_staff=False, is_read=False).update(is_read=True)
    new = SupportMessage.objects.filter(client=client, id__gt=_after(request)).select_related("client", "author")
    return _payload(new, 0)
