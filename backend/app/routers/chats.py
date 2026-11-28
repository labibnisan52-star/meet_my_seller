"""Buyer ↔ seller chat: one conversation per buyer and store.

Buyers use /chats (any signed-in user); sellers use /seller/chats (their
store). Messages can carry text, a photo, and a product or order card.
The apps receive new messages instantly through Supabase Realtime (read-only
policies on these tables); everything they send goes through here."""

import uuid
from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.core.auth import CurrentUser, get_current_seller, get_current_user
from app.core.storage import check_own_chat_image
from app.core.notify import notify
from app.core.supabase_client import supabase
from app.routers.posts import _buyer_names

buyer_router = APIRouter(prefix="/chats", tags=["chat"])
seller_router = APIRouter(prefix="/seller/chats", tags=["chat"])

_CONV_COLUMNS = (
    "id, buyer_user_id, seller_id, created_at, last_message_at, last_message_preview, "
    "buyer_unread, seller_unread"
)
_MSG_COLUMNS = "id, conversation_id, sender_id, sender_role, body, image_url, product_id, order_id, created_at"


def _db_error(e: Exception) -> HTTPException:
    return HTTPException(status_code=502, detail=f"Database error: {e}")


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


class MessageCreate(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")

    body: str | None = Field(default=None, max_length=2000)
    image_url: str | None = None
    product_id: uuid.UUID | None = None
    order_id: uuid.UUID | None = None

    @field_validator("body")
    @classmethod
    def empty_to_null(cls, v: str | None) -> str | None:
        return v or None


# ── Helpers ─────────────────────────────────────────────────────────────────

def _conversation(conversation_id: uuid.UUID, user_id: str) -> tuple[dict, str]:
    """The conversation and the caller's role in it, or 404 for strangers."""
    try:
        rows = supabase.table("conversations").select(_CONV_COLUMNS).eq("id", str(conversation_id)).limit(1).execute().data
    except Exception as e:
        raise _db_error(e)
    if rows:
        conv = rows[0]
        if conv["buyer_user_id"] == user_id:
            return conv, "buyer"
        if conv["seller_id"] == user_id:
            return conv, "seller"
    raise HTTPException(status_code=404, detail="Conversation not found")


def _get_or_create(buyer_user_id: str, seller_id: str) -> dict:
    if buyer_user_id == seller_id:
        raise HTTPException(status_code=422, detail="You can't message your own store")
    try:
        found = (
            supabase.table("conversations").select(_CONV_COLUMNS)
            .eq("buyer_user_id", buyer_user_id).eq("seller_id", seller_id).limit(1).execute().data
        )
        if found:
            return found[0]
        supabase.table("conversations").upsert(
            {"buyer_user_id": buyer_user_id, "seller_id": seller_id},
            on_conflict="buyer_user_id,seller_id",
            ignore_duplicates=True,
        ).execute()
        return (
            supabase.table("conversations").select(_CONV_COLUMNS)
            .eq("buyer_user_id", buyer_user_id).eq("seller_id", seller_id).limit(1).execute().data[0]
        )
    except HTTPException:
        raise
    except Exception as e:
        raise _db_error(e)


def _with_parties(convs: list[dict], role: str) -> list[dict]:
    """Adds the other side: the store (for buyers) or the buyer (for sellers),
    and the caller's unread count."""
    if not convs:
        return []
    try:
        if role == "buyer":
            ids = list({c["seller_id"] for c in convs})
            stores = {
                s["id"]: s
                for s in supabase.table("sellers").select("id, company_name, logo_url, is_verified").in_("id", ids).execute().data
            }
        else:
            names = _buyer_names(list({c["buyer_user_id"] for c in convs}))
    except Exception as e:
        raise _db_error(e)
    out = []
    for c in convs:
        if role == "buyer":
            s = stores.get(c["seller_id"], {})
            other = {
                "id": c["seller_id"],
                "name": s.get("company_name") or "Seller",
                "logo_url": s.get("logo_url"),
                "is_verified": bool(s.get("is_verified")),
            }
        else:
            other = {"id": c["buyer_user_id"], "name": names.get(c["buyer_user_id"]) or "Buyer", "logo_url": None, "is_verified": False}
        out.append({
            "id": c["id"],
            "other": other,
            "last_message_at": c.get("last_message_at"),
            "last_message_preview": c.get("last_message_preview"),
            "unread": c["buyer_unread"] if role == "buyer" else c["seller_unread"],
            "created_at": c.get("created_at"),
        })
    return out


def _with_cards(messages: list[dict]) -> list[dict]:
    """Adds product and order card details to messages that carry them."""
    product_ids = list({m["product_id"] for m in messages if m.get("product_id")})
    order_ids = list({m["order_id"] for m in messages if m.get("order_id")})
    try:
        products = {
            p["id"]: p
            for p in (
                supabase.table("products")
                .select("id, name, image_urls, currency, moq, unit, status, price_tiers:product_price_tiers(price)")
                .in_("id", product_ids).execute().data
                if product_ids else []
            )
        }
        orders = {
            o["id"]: o
            for o in (
                supabase.table("orders").select("id, order_number, status, currency, total")
                .in_("id", order_ids).execute().data
                if order_ids else []
            )
        }
    except Exception as e:
        raise _db_error(e)
    for m in messages:
        p = products.get(m.get("product_id") or "")
        if p:
            prices = [t["price"] for t in p.pop("price_tiers", None) or []]
            images = p.pop("image_urls", None) or []
            m["product"] = {
                **p,
                "image_url": images[0] if images else None,
                "price_min": min(prices) if prices else None,
                "price_max": max(prices) if prices else None,
            }
        else:
            m["product"] = None
        m["order"] = orders.get(m.get("order_id") or "")
    return messages


def _list_messages(conversation_id: str, limit: int, before: str | None) -> list[dict]:
    limit = max(1, min(limit, 100))
    try:
        q = supabase.table("messages").select(_MSG_COLUMNS).eq("conversation_id", conversation_id)
        if before:
            q = q.lt("created_at", before)
        rows = q.order("created_at", desc=True).limit(limit).execute().data
    except Exception as e:
        raise _db_error(e)
    rows.reverse()  # oldest first, for display
    return _with_cards(rows)


def _preview(msg: dict) -> str:
    if msg.get("body"):
        return msg["body"][:120]
    if msg.get("image_url"):
        return "Photo"
    if msg.get("order_id"):
        return "Order"
    return "Product"


def _send(conv: dict, role: str, user: CurrentUser, payload: MessageCreate) -> dict:
    data = payload.model_dump()
    if not any(data.values()):
        raise HTTPException(status_code=422, detail="Write a message or attach something")
    if payload.image_url:
        try:
            check_own_chat_image(payload.image_url, user.id)
        except ValueError as e:
            raise HTTPException(status_code=422, detail=str(e))
    try:
        if payload.product_id:
            ok = supabase.table("products").select("id").eq("id", str(payload.product_id)).eq(
                "seller_id", conv["seller_id"]).limit(1).execute().data
            if not ok:
                raise HTTPException(status_code=422, detail="That product isn't from this store")
        if payload.order_id:
            ok = supabase.table("orders").select("id").eq("id", str(payload.order_id)).eq(
                "seller_id", conv["seller_id"]).eq("buyer_user_id", conv["buyer_user_id"]).limit(1).execute().data
            if not ok:
                raise HTTPException(status_code=422, detail="That order isn't between you two")
        row = {
            "conversation_id": conv["id"],
            "sender_id": user.id,
            "sender_role": role,
            "body": payload.body,
            "image_url": payload.image_url,
            "product_id": str(payload.product_id) if payload.product_id else None,
            "order_id": str(payload.order_id) if payload.order_id else None,
        }
        msg = supabase.table("messages").insert(row).execute().data[0]
        # Bump the other side's unread count. A rare race only miscounts the
        # badge, never loses a message.
        other_col = "seller_unread" if role == "buyer" else "buyer_unread"
        current = supabase.table("conversations").select(other_col).eq("id", conv["id"]).limit(1).execute().data
        supabase.table("conversations").update({
            "last_message_at": msg["created_at"],
            "last_message_preview": _preview(msg),
            other_col: (current[0][other_col] if current else 0) + 1,
        }).eq("id", conv["id"]).execute()
    except HTTPException:
        raise
    except Exception as e:
        raise _db_error(e)
    _notify_message(conv, role, user.id, msg)
    return _with_cards([msg])[0]


def _notify_message(conv: dict, role: str, sender_id: str, msg: dict) -> None:
    """Message notification for the other side, grouped per conversation."""
    try:
        if role == "buyer":
            sender = _buyer_names([sender_id]).get(sender_id) or "A buyer"
            recipient, audience = conv["seller_id"], "seller"
        else:
            store = supabase.table("sellers").select("company_name").eq("id", conv["seller_id"]).limit(1).execute().data
            sender = (store[0].get("company_name") if store else None) or "The seller"
            recipient, audience = conv["buyer_user_id"], "buyer"
    except Exception:
        return
    notify(
        recipient, audience, "message", f"New message from {sender}", _preview(msg),
        {"conversation_id": conv["id"]}, group_key=f"chat:{conv['id']}", actor_id=sender_id,
    )


def _mark_read(conv: dict, role: str) -> None:
    col = "buyer_unread" if role == "buyer" else "seller_unread"
    if conv.get(col):
        try:
            supabase.table("conversations").update({col: 0}).eq("id", conv["id"]).execute()
        except Exception as e:
            raise _db_error(e)


def _list_conversations(column: str, user_id: str, role: str, limit: int, offset: int) -> list[dict]:
    limit = max(1, min(limit, 50))
    try:
        rows = (
            supabase.table("conversations").select(_CONV_COLUMNS).eq(column, user_id)
            .not_.is_("last_message_at", "null")
            .order("last_message_at", desc=True)
            .range(max(0, offset), max(0, offset) + limit - 1)
            .execute().data
        )
    except Exception as e:
        raise _db_error(e)
    return _with_parties(rows, role)


def _unread_total(column: str, user_id: str, role: str) -> int:
    col = "buyer_unread" if role == "buyer" else "seller_unread"
    try:
        rows = supabase.table("conversations").select(col).eq(column, user_id).gt(col, 0).execute().data
    except Exception as e:
        raise _db_error(e)
    return sum(r[col] for r in rows)


# ── Buyer ───────────────────────────────────────────────────────────────────

class StartChat(BaseModel):
    model_config = ConfigDict(extra="forbid")
    seller_id: uuid.UUID


@buyer_router.post("")
def start_chat(payload: StartChat, user: CurrentUser = Depends(get_current_user)):
    """Opens (or creates) the buyer's conversation with a store."""
    seller_id = str(payload.seller_id)
    try:
        exists = supabase.table("sellers").select("id").eq("id", seller_id).limit(1).execute().data
    except Exception as e:
        raise _db_error(e)
    if not exists:
        raise HTTPException(status_code=404, detail="Store not found")
    return _with_parties([_get_or_create(user.id, seller_id)], "buyer")[0]


@buyer_router.get("")
def my_chats(limit: int = 30, offset: int = 0, user: CurrentUser = Depends(get_current_user)):
    """The buyer's conversations that have messages, most recent first."""
    return _list_conversations("buyer_user_id", user.id, "buyer", limit, offset)


@buyer_router.get("/unread")
def my_unread(user: CurrentUser = Depends(get_current_user)):
    return {"count": _unread_total("buyer_user_id", user.id, "buyer")}


# ── Seller ──────────────────────────────────────────────────────────────────

@seller_router.post("/from-order/{order_id}")
def chat_about_order(order_id: uuid.UUID, seller: dict = Depends(get_current_seller)):
    """Opens (or creates) the conversation with this order's buyer."""
    try:
        rows = (
            supabase.table("orders").select("buyer_user_id").eq("id", str(order_id))
            .eq("seller_id", seller["id"]).limit(1).execute().data
        )
    except Exception as e:
        raise _db_error(e)
    if not rows:
        raise HTTPException(status_code=404, detail="Order not found")
    if not rows[0].get("buyer_user_id"):
        raise HTTPException(status_code=422, detail="This order was entered by hand, so there is no buyer account to message")
    return _with_parties([_get_or_create(rows[0]["buyer_user_id"], seller["id"])], "seller")[0]


@seller_router.get("")
def store_chats(limit: int = 30, offset: int = 0, seller: dict = Depends(get_current_seller)):
    return _list_conversations("seller_id", seller["id"], "seller", limit, offset)


@seller_router.get("/unread")
def store_unread(seller: dict = Depends(get_current_seller)):
    return {"count": _unread_total("seller_id", seller["id"], "seller")}


# ── Either side (the caller's role comes from the conversation) ─────────────

def _register_shared(router: APIRouter, auth_dependency) -> None:
    @router.get("/{conversation_id}")
    def get_chat(conversation_id: uuid.UUID, user=Depends(auth_dependency)):
        uid = user["id"] if isinstance(user, dict) else user.id
        conv, role = _conversation(conversation_id, uid)
        return _with_parties([conv], role)[0]

    @router.get("/{conversation_id}/messages")
    def get_messages(conversation_id: uuid.UUID, limit: int = 50, before: str | None = None, user=Depends(auth_dependency)):
        """Oldest first; pass before=<created_at of the oldest shown> for earlier ones."""
        uid = user["id"] if isinstance(user, dict) else user.id
        conv, _ = _conversation(conversation_id, uid)
        return _list_messages(conv["id"], limit, before)

    @router.post("/{conversation_id}/messages", status_code=201)
    def send_message(conversation_id: uuid.UUID, payload: MessageCreate, user=Depends(auth_dependency)):
        uid = user["id"] if isinstance(user, dict) else user.id
        conv, role = _conversation(conversation_id, uid)
        current = user if isinstance(user, CurrentUser) else CurrentUser(id=uid, email=user.get("email") or "")
        return _send(conv, role, current, payload)

    @router.post("/{conversation_id}/read", status_code=204)
    def mark_read(conversation_id: uuid.UUID, user=Depends(auth_dependency)):
        uid = user["id"] if isinstance(user, dict) else user.id
        conv, role = _conversation(conversation_id, uid)
        _mark_read(conv, role)
        return Response(status_code=204)


_register_shared(buyer_router, get_current_user)
_register_shared(seller_router, get_current_seller)
