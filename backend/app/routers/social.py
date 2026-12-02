"""Follow and Connect, for everyone (buyers and sellers).

Follow: one-way, no approval; the target is a store.
Connect: a request the other person accepts ("Add friend"); between any two
accounts. Endpoints use the caller's login, so both apps share them."""

import uuid
from datetime import datetime, timezone
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel, ConfigDict

from app.core.auth import CurrentUser, get_current_user
from app.core.notify import notify
from app.core.supabase_client import supabase
from app.routers.posts import _buyer_names

router = APIRouter(prefix="/social", tags=["social"])


def _db_error(e: Exception) -> HTTPException:
    return HTTPException(status_code=502, detail=f"Database error: {e}")


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _stores(ids: list[str]) -> dict[str, dict]:
    if not ids:
        return {}
    rows = (
        supabase.table("sellers").select("id, company_name, logo_url, is_verified, business_type")
        .in_("id", ids).execute().data
    )
    return {r["id"]: r for r in rows}


def _people(ids: list[str]) -> dict[str, dict]:
    """Display info for accounts: their store if they have one, else the
    name they used on orders."""
    ids = list(dict.fromkeys(ids))
    stores = _stores(ids)
    names = _buyer_names([i for i in ids if i not in stores])
    out = {}
    for uid in ids:
        s = stores.get(uid)
        if s:
            out[uid] = {
                "id": uid,
                "name": s.get("company_name") or "Seller",
                "logo_url": s.get("logo_url"),
                "is_verified": bool(s.get("is_verified")),
                "business_type": s.get("business_type"),
                "is_seller": True,
            }
        else:
            out[uid] = {
                "id": uid,
                "name": names.get(uid) or "Buyer",
                "logo_url": None,
                "is_verified": False,
                "business_type": None,
                "is_seller": False,
            }
    return out


def _name_of(uid: str) -> str:
    return _people([uid])[uid]["name"]


def _is_seller(uid: str) -> bool:
    return bool(_stores([uid]))


def _audience(uid: str) -> str:
    """Which app shows this person's notifications."""
    return "seller" if _is_seller(uid) else "buyer"


def _pair(a: str, b: str) -> dict | None:
    rows = (
        supabase.table("connections").select("*")
        .or_(f"and(requester_id.eq.{a},addressee_id.eq.{b}),and(requester_id.eq.{b},addressee_id.eq.{a})")
        .limit(1).execute().data
    )
    return rows[0] if rows else None


def _connection_state(me: str, other: str) -> dict | None:
    """None, or {"id", "status": "connected" | "requested" | "incoming"}."""
    c = _pair(me, other)
    if not c:
        return None
    if c["status"] == "accepted":
        state = "connected"
    else:
        state = "requested" if c["requester_id"] == me else "incoming"
    return {"id": c["id"], "status": state}


def _count(table: str, **eq) -> int:
    q = supabase.table(table).select("*", count="exact", head=True)
    for k, v in eq.items():
        q = q.eq(k, v)
    return q.execute().count or 0


def _connections_count(uid: str) -> int:
    return (
        _count("connections", requester_id=uid, status="accepted")
        + _count("connections", addressee_id=uid, status="accepted")
    )


# ── Store social summary ────────────────────────────────────────────────────

@router.get("/stores/{seller_id}")
def store_social(seller_id: uuid.UUID, user: CurrentUser = Depends(get_current_user)):
    """Counts for a store page and the caller's relation to it."""
    sid = str(seller_id)
    try:
        if not _stores([sid]):
            raise HTTPException(status_code=404, detail="Store not found")
        following = bool(
            supabase.table("follows").select("seller_id")
            .eq("follower_id", user.id).eq("seller_id", sid).limit(1).execute().data
        ) if sid != user.id else False
        return {
            "followers": _count("follows", seller_id=sid),
            "connections": _connections_count(sid),
            "is_following": following,
            "connection": None if sid == user.id else _connection_state(user.id, sid),
            "is_me": sid == user.id,
        }
    except HTTPException:
        raise
    except Exception as e:
        raise _db_error(e)


# ── Follow ──────────────────────────────────────────────────────────────────

@router.post("/stores/{seller_id}/follow", status_code=204)
def follow(seller_id: uuid.UUID, user: CurrentUser = Depends(get_current_user)):
    sid = str(seller_id)
    if sid == user.id:
        raise HTTPException(status_code=422, detail="You can't follow your own store")
    try:
        if not _stores([sid]):
            raise HTTPException(status_code=404, detail="Store not found")
        existed = (
            supabase.table("follows").select("seller_id")
            .eq("follower_id", user.id).eq("seller_id", sid).limit(1).execute().data
        )
        if not existed:
            supabase.table("follows").upsert(
                {"follower_id": user.id, "seller_id": sid},
                on_conflict="follower_id,seller_id", ignore_duplicates=True,
            ).execute()
    except HTTPException:
        raise
    except Exception as e:
        raise _db_error(e)
    if not existed:
        notify(
            sid, "seller", "new_follower", f"{_name_of(user.id)} started following your store", None,
            {"user_id": user.id}, group_key=f"followers:{sid}", actor_id=user.id,
        )
    return Response(status_code=204)


@router.delete("/stores/{seller_id}/follow", status_code=204)
def unfollow(seller_id: uuid.UUID, user: CurrentUser = Depends(get_current_user)):
    try:
        supabase.table("follows").delete().eq("follower_id", user.id).eq("seller_id", str(seller_id)).execute()
    except Exception as e:
        raise _db_error(e)
    return Response(status_code=204)


@router.get("/followers")
def my_followers(limit: int = 50, offset: int = 0, user: CurrentUser = Depends(get_current_user)):
    """People following the caller's store, newest first."""
    limit = max(1, min(limit, 100))
    try:
        rows = (
            supabase.table("follows").select("follower_id, created_at").eq("seller_id", user.id)
            .order("created_at", desc=True).range(max(0, offset), max(0, offset) + limit - 1).execute().data
        )
        people = _people([r["follower_id"] for r in rows])
    except Exception as e:
        raise _db_error(e)
    return [{**people[r["follower_id"]], "since": r["created_at"]} for r in rows]


@router.get("/following")
def my_following(limit: int = 50, offset: int = 0, user: CurrentUser = Depends(get_current_user)):
    """Stores the caller follows, newest first."""
    limit = max(1, min(limit, 100))
    try:
        rows = (
            supabase.table("follows").select("seller_id, created_at").eq("follower_id", user.id)
            .order("created_at", desc=True).range(max(0, offset), max(0, offset) + limit - 1).execute().data
        )
        people = _people([r["seller_id"] for r in rows])
    except Exception as e:
        raise _db_error(e)
    return [{**people[r["seller_id"]], "since": r["created_at"]} for r in rows]


def following_ids(user_id: str) -> list[str]:
    """Stores this person follows (for the Following feed)."""
    rows = supabase.table("follows").select("seller_id").eq("follower_id", user_id).limit(1000).execute().data
    return [r["seller_id"] for r in rows]


# ── Connect ─────────────────────────────────────────────────────────────────

class ConnectRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    user_id: uuid.UUID


@router.post("/connections")
def request_connection(payload: ConnectRequest, user: CurrentUser = Depends(get_current_user)):
    """Sends a connection request. If the other person already asked you,
    this accepts theirs instead."""
    other = str(payload.user_id)
    if other == user.id:
        raise HTTPException(status_code=422, detail="You can't connect with yourself")
    try:
        existing = _pair(user.id, other)
        if existing:
            if existing["status"] == "pending" and existing["addressee_id"] == user.id:
                return accept_connection(uuid.UUID(existing["id"]), user)
            return {"id": existing["id"], "status": _connection_state(user.id, other)["status"]}
        row = supabase.table("connections").insert({"requester_id": user.id, "addressee_id": other}).execute().data[0]
    except HTTPException:
        raise
    except Exception as e:
        if "23503" in str(e):  # no such account (foreign key)
            raise HTTPException(status_code=404, detail="Account not found")
        # Two requests at once: the unique pair index wins; report the state.
        c = _connection_state(user.id, other)
        if c:
            return c
        raise _db_error(e)
    notify(
        other, _audience(other), "connection_request", f"{_name_of(user.id)} wants to connect",
        None, {"connection_id": row["id"], "user_id": user.id}, actor_id=user.id,
    )
    return {"id": row["id"], "status": "requested"}


def _mine(connection_id: uuid.UUID, user_id: str) -> dict:
    rows = supabase.table("connections").select("*").eq("id", str(connection_id)).limit(1).execute().data
    if not rows or user_id not in (rows[0]["requester_id"], rows[0]["addressee_id"]):
        raise HTTPException(status_code=404, detail="Connection not found")
    return rows[0]


@router.post("/connections/{connection_id}/accept")
def accept_connection(connection_id: uuid.UUID, user: CurrentUser = Depends(get_current_user)):
    try:
        c = _mine(connection_id, user.id)
        if c["addressee_id"] != user.id:
            raise HTTPException(status_code=403, detail="Only the person asked can accept")
        if c["status"] != "accepted":
            supabase.table("connections").update({"status": "accepted", "accepted_at": _now()}).eq("id", c["id"]).execute()
            notify(
                c["requester_id"], _audience(c["requester_id"]), "connection_accepted",
                f"{_name_of(user.id)} accepted your connection request", None,
                {"connection_id": c["id"], "user_id": user.id}, actor_id=user.id,
            )
    except HTTPException:
        raise
    except Exception as e:
        raise _db_error(e)
    return {"id": c["id"], "status": "connected"}


@router.delete("/connections/{connection_id}", status_code=204)
def remove_connection(connection_id: uuid.UUID, user: CurrentUser = Depends(get_current_user)):
    """Declines a request, cancels your own request, or removes a connection."""
    try:
        c = _mine(connection_id, user.id)
        supabase.table("connections").delete().eq("id", c["id"]).execute()
    except HTTPException:
        raise
    except Exception as e:
        raise _db_error(e)
    return Response(status_code=204)


@router.get("/connections")
def list_connections(
    kind: Literal["connected", "incoming", "outgoing"] = "connected",
    limit: int = 50,
    offset: int = 0,
    user: CurrentUser = Depends(get_current_user),
):
    """The caller's connections, requests to them (incoming), or requests
    they sent (outgoing). Each item: {"id", "status", "since", "person"}."""
    limit = max(1, min(limit, 100))
    me = user.id
    try:
        q = supabase.table("connections").select("*")
        if kind == "connected":
            q = q.eq("status", "accepted").or_(f"requester_id.eq.{me},addressee_id.eq.{me}")
        elif kind == "incoming":
            q = q.eq("status", "pending").eq("addressee_id", me)
        else:
            q = q.eq("status", "pending").eq("requester_id", me)
        rows = q.order("created_at", desc=True).range(max(0, offset), max(0, offset) + limit - 1).execute().data
        others = [r["addressee_id"] if r["requester_id"] == me else r["requester_id"] for r in rows]
        people = _people(others)
    except Exception as e:
        raise _db_error(e)
    status = {"connected": "connected", "incoming": "incoming", "outgoing": "requested"}[kind]
    return [
        {"id": r["id"], "status": status, "since": r.get("accepted_at") or r["created_at"], "person": people[o]}
        for r, o in zip(rows, others)
    ]


@router.get("/summary")
def my_summary(user: CurrentUser = Depends(get_current_user)):
    """Counts for the caller's own profile."""
    try:
        return {
            "followers": _count("follows", seller_id=user.id),
            "following": _count("follows", follower_id=user.id),
            "connections": _connections_count(user.id),
            "incoming_requests": _count("connections", addressee_id=user.id, status="pending"),
        }
    except Exception as e:
        raise _db_error(e)
