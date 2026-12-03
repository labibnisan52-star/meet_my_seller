"""Creating notifications and sending them as phone push.

notify() never fails the request that triggered it: notifications are a
side effect, so any error is logged and ignored. Push goes out on a
background thread through Firebase Cloud Messaging, and only once
FCM_SERVICE_ACCOUNT_FILE is set (see .env); until then notifications are
in-app only."""

import json
import logging
import threading
import time
from datetime import datetime, timezone

import httpx
import jwt

from app.core.config import settings
from app.core.supabase_client import supabase

_log = logging.getLogger(__name__)


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


def notify(
    user_id: str | None,
    audience: str,
    type: str,
    title: str,
    body: str | None = None,
    data: dict | None = None,
    group_key: str | None = None,
    *,
    actor_id: str | None = None,
) -> None:
    """Adds a notification for one person in one app ('buyer' or 'seller').

    group_key: if an unread notification with the same key exists, it is
    updated (new text, moved to the top) instead of adding another.
    actor_id: whoever caused it; nobody is notified about their own actions."""
    if not user_id or user_id == actor_id:
        return
    if audience == "seller" and not _seller_wants(user_id, type):
        return
    title = title[:120]
    body = body[:300] if body else None
    row = {
        "user_id": user_id,
        "audience": audience,
        "type": type,
        "title": title,
        "body": body,
        "data": data or {},
        "group_key": group_key,
        "is_read": False,
        "created_at": _now(),
    }
    try:
        existing = None
        if group_key:
            existing = (
                supabase.table("notifications").select("id")
                .eq("user_id", user_id).eq("audience", audience).eq("group_key", group_key).eq("is_read", False)
                .limit(1).execute().data
            )
        if existing:
            supabase.table("notifications").update(row).eq("id", existing[0]["id"]).execute()
        else:
            supabase.table("notifications").insert(row).execute()
    except Exception as e:  # tables missing (before the migration), network...
        _log.warning("notify(%s, %s) skipped: %s", type, user_id, e)
        return
    _push_async(user_id, audience, title, body, {"type": type, **{k: str(v) for k, v in (data or {}).items()}})


# Settings → Notifications groups.
_GROUPS = {
    "new_order": "orders", "order_cancelled": "orders", "incomplete_checkout": "orders",
    "message": "messages",
    "post_comment": "posts", "comment_reply": "posts", "comment_like": "posts", "post_interest": "posts",
    "new_follower": "network", "connection_request": "network", "connection_accepted": "network",
    "new_rfq": "rfqs",
}


def _seller_wants(user_id: str, type: str) -> bool:
    """False when the seller turned this kind of notification off."""
    group = _GROUPS.get(type)
    if not group:
        return True
    try:
        rows = supabase.table("sellers").select("notification_prefs").eq("id", user_id).limit(1).execute().data
    except Exception:
        return True  # before the settings migration
    prefs = (rows[0].get("notification_prefs") if rows else None) or {}
    return prefs.get(group, True) is not False


def sellers_wanting(user_ids: list[str], type: str) -> list[str]:
    """The sellers among [user_ids] who haven't turned this kind off (one query)."""
    group = _GROUPS.get(type)
    ids = [u for u in dict.fromkeys(user_ids) if u]
    if not group or not ids:
        return ids
    try:
        rows = []
        for i in range(0, len(ids), 200):
            rows += supabase.table("sellers").select("id, notification_prefs").in_("id", ids[i:i + 200]).execute().data
    except Exception:
        return ids
    off = {r["id"] for r in rows if ((r.get("notification_prefs") or {}).get(group, True) is False)}
    return [u for u in ids if u not in off]


def notify_many(user_ids: list[str], audience: str, type: str, title: str, body: str | None, data: dict) -> None:
    """Same notification for many people (e.g. a new post), in one insert."""
    ids = [u for u in dict.fromkeys(user_ids) if u]
    if not ids:
        return
    rows = [
        {"user_id": u, "audience": audience, "type": type, "title": title[:120], "body": (body or "")[:300] or None,
         "data": data, "is_read": False, "created_at": _now()}
        for u in ids
    ]
    try:
        for i in range(0, len(rows), 500):
            supabase.table("notifications").insert(rows[i:i + 500]).execute()
    except Exception as e:
        _log.warning("notify_many(%s) skipped: %s", type, e)
        return
    for u in ids:
        _push_async(u, audience, title, body, {"type": type, **{k: str(v) for k, v in data.items()}})


# ── Firebase Cloud Messaging (HTTP v1) ──────────────────────────────────────

_token_lock = threading.Lock()
_access_token: tuple[str, float] | None = None  # (token, expires at)
_service_account: dict | None = None


def _account() -> dict | None:
    global _service_account
    path = settings.fcm_service_account_file
    if not path:
        return None
    if _service_account is None:
        with open(path, encoding="utf-8") as f:
            _service_account = json.load(f)
    return _service_account


def _google_access_token(account: dict) -> str:
    """OAuth token for FCM from the service account (cached ~55 minutes)."""
    global _access_token
    with _token_lock:
        if _access_token and _access_token[1] > time.time() + 60:
            return _access_token[0]
        now = int(time.time())
        assertion = jwt.encode(
            {
                "iss": account["client_email"],
                "scope": "https://www.googleapis.com/auth/firebase.messaging",
                "aud": "https://oauth2.googleapis.com/token",
                "iat": now,
                "exp": now + 3600,
            },
            account["private_key"],
            algorithm="RS256",
        )
        res = httpx.post(
            "https://oauth2.googleapis.com/token",
            data={"grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer", "assertion": assertion},
            timeout=10,
        )
        res.raise_for_status()
        token = res.json()["access_token"]
        _access_token = (token, now + 3300)
        return token


def _push(user_id: str, audience: str, title: str, body: str | None, data: dict) -> None:
    account = _account()
    if account is None:
        return
    try:
        tokens = [
            r["token"]
            for r in supabase.table("device_tokens").select("token").eq("user_id", user_id).eq("audience", audience).execute().data
        ]
        if not tokens:
            return
        access = _google_access_token(account)
        url = f"https://fcm.googleapis.com/v1/projects/{account['project_id']}/messages:send"
        for token in tokens:
            res = httpx.post(
                url,
                headers={"Authorization": f"Bearer {access}"},
                json={"message": {
                    "token": token,
                    "notification": {"title": title, "body": body or ""},
                    "data": {**data, "audience": audience},
                }},
                timeout=10,
            )
            dead = (res.status_code == 404 and "UNREGISTERED" in res.text) or (
                res.status_code == 400 and "registration token" in res.text.lower()
            )
            if dead:
                # The app was uninstalled or the token expired: forget it.
                supabase.table("device_tokens").delete().eq("token", token).execute()
            elif res.status_code >= 400:
                _log.warning("FCM send failed (%s): %s", res.status_code, res.text[:300])
    except Exception as e:
        _log.warning("push to %s failed: %s", user_id, e)


def _push_async(user_id: str, audience: str, title: str, body: str | None, data: dict) -> None:
    if not settings.fcm_service_account_file:
        return
    threading.Thread(target=_push, args=(user_id, audience, title, body, data), daemon=True).start()
