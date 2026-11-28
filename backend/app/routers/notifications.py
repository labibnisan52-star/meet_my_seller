"""Notification lists for both apps, and device registration for push.

Buyers use /notifications (any signed-in user); sellers use
/seller/notifications. Each app only sees its own audience's notifications,
so one account that is both buyer and seller keeps them apart."""

import logging
import threading
import time
import uuid
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel, ConfigDict, Field

from app.core.auth import CurrentUser, get_current_seller, get_current_user
from app.core.checkouts import INCOMPLETE_AFTER, INCOMPLETE_MAX_AGE
from app.core.notify import notify
from app.core.supabase_client import supabase

buyer_router = APIRouter(prefix="/notifications", tags=["notifications"])
seller_router = APIRouter(prefix="/seller/notifications", tags=["notifications"])

_COLUMNS = "id, type, title, body, data, is_read, created_at"
_log = logging.getLogger(__name__)


def _db_error(e: Exception) -> HTTPException:
    return HTTPException(status_code=502, detail=f"Database error: {e}")


class DeviceIn(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")

    token: str = Field(min_length=10, max_length=4096)
    platform: str | None = Field(default=None, max_length=20)


def _register(router: APIRouter, auth_dependency, audience: str) -> None:
    def uid(user) -> str:
        return user["id"] if isinstance(user, dict) else user.id

    @router.get("")
    def list_notifications(limit: int = 30, offset: int = 0, user=Depends(auth_dependency)):
        """Newest first."""
        limit = max(1, min(limit, 100))
        try:
            return (
                supabase.table("notifications").select(_COLUMNS)
                .eq("user_id", uid(user)).eq("audience", audience)
                .order("created_at", desc=True)
                .range(max(0, offset), max(0, offset) + limit - 1)
                .execute().data
            )
        except Exception as e:
            raise _db_error(e)

    @router.get("/unread")
    def unread(user=Depends(auth_dependency)):
        try:
            res = (
                supabase.table("notifications").select("id", count="exact")
                .eq("user_id", uid(user)).eq("audience", audience).eq("is_read", False)
                .limit(1).execute()
            )
        except Exception as e:
            raise _db_error(e)
        return {"count": res.count or 0}

    @router.post("/read", status_code=204)
    def mark_all_read(user=Depends(auth_dependency)):
        try:
            supabase.table("notifications").update({"is_read": True}).eq("user_id", uid(user)).eq(
                "audience", audience).eq("is_read", False).execute()
        except Exception as e:
            raise _db_error(e)
        return Response(status_code=204)

    @router.post("/{notification_id}/read", status_code=204)
    def mark_read(notification_id: uuid.UUID, user=Depends(auth_dependency)):
        try:
            supabase.table("notifications").update({"is_read": True}).eq("id", str(notification_id)).eq(
                "user_id", uid(user)).execute()
        except Exception as e:
            raise _db_error(e)
        return Response(status_code=204)

    @router.post("/devices", status_code=204)
    def register_device(payload: DeviceIn, user=Depends(auth_dependency)):
        """Saves this phone/browser's push token (moves it if another account had it)."""
        try:
            supabase.table("device_tokens").upsert(
                {
                    "token": payload.token,
                    "user_id": uid(user),
                    "audience": audience,
                    "platform": payload.platform,
                    "updated_at": datetime.now(timezone.utc).isoformat(),
                },
                on_conflict="token",
            ).execute()
        except Exception as e:
            raise _db_error(e)
        return Response(status_code=204)

    @router.post("/devices/remove", status_code=204)
    def unregister_device(payload: DeviceIn, user=Depends(auth_dependency)):
        """Stops push to this device (call on log out)."""
        try:
            supabase.table("device_tokens").delete().eq("token", payload.token).eq("user_id", uid(user)).execute()
        except Exception as e:
            raise _db_error(e)
        return Response(status_code=204)


_register(buyer_router, get_current_user, "buyer")
_register(seller_router, get_current_seller, "seller")


# ── Incomplete checkouts: tell the seller once, after the waiting time ──────

def notify_incomplete_checkouts() -> int:
    """Notifies sellers about checkouts that just became "incomplete" and
    marks them so each is only announced once. Returns how many."""
    now = datetime.now(timezone.utc)

    def iso(dt: datetime) -> str:
        return dt.strftime("%Y-%m-%dT%H:%M:%SZ")

    rows = (
        supabase.table("checkouts").select("id, seller_id, buyer_name, buyer_email, subtotal, currency")
        .eq("status", "open").is_("notified_at", "null")
        .lte("updated_at", iso(now - INCOMPLETE_AFTER))
        .gte("updated_at", iso(now - INCOMPLETE_MAX_AGE))
        .limit(200).execute().data
    )
    for r in rows:
        who = r.get("buyer_name") or r.get("buyer_email") or "A buyer"
        notify(
            r["seller_id"], "seller", "incomplete_checkout",
            "Incomplete order",
            f"{who} started a checkout but didn't place the order.",
            {"checkout_id": r["id"]},
        )
        supabase.table("checkouts").update({"notified_at": iso(now)}).eq("id", r["id"]).execute()
    return len(rows)


def start_incomplete_checkout_watcher(every_seconds: int = 300) -> None:
    """Checks for new incomplete checkouts every few minutes, in the background."""

    def loop() -> None:
        while True:
            try:
                notify_incomplete_checkouts()
            except Exception as e:  # e.g. before the migration
                _log.debug("incomplete checkout check skipped: %s", e)
            time.sleep(every_seconds)

    threading.Thread(target=loop, name="incomplete-checkouts", daemon=True).start()
