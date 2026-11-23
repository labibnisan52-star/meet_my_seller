import uuid
from datetime import datetime, timezone
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException, Response

from app.core.auth import CurrentUser, get_current_seller, get_current_user
from app.core.storage import delete_own_images
from app.core.supabase_client import supabase
from app.schemas.post import CommentCreate, PostWrite

router = APIRouter(prefix="/posts", tags=["posts"])

POST_COLUMNS = (
    "id, seller_id, body, image_urls, product_ids, created_at, updated_at, "
    "seller:sellers(id, company_name, logo_url, is_verified, business_type), "
    "interests:post_interests(count), comments:post_comments(count)"
)

TAGGED_PRODUCT_COLUMNS = (
    "id, seller_id, name, image_urls, currency, moq, unit, status, "
    "price_tiers:product_price_tiers(price)"
)


def _db_error(e: Exception) -> HTTPException:
    return HTTPException(status_code=502, detail=f"Database error: {e}")


def _count(embedded) -> int:
    """PostgREST returns an embedded count as [{"count": n}]."""
    if isinstance(embedded, list) and embedded:
        return int(embedded[0].get("count") or 0)
    return 0


def _get_post_row(post_id: uuid.UUID) -> dict:
    try:
        res = supabase.table("posts").select(POST_COLUMNS).eq("id", str(post_id)).limit(1).execute()
    except Exception as e:
        raise _db_error(e)
    if not res.data:
        raise HTTPException(status_code=404, detail="Post not found")
    return res.data[0]


def _enrich(rows: list[dict], viewer_id: str) -> list[dict]:
    """Adds tagged products, counts and the viewer's own interest flag."""
    if not rows:
        return []
    post_ids = [r["id"] for r in rows]
    product_ids = list({pid for r in rows for pid in (r.get("product_ids") or [])})

    try:
        mine = (
            supabase.table("post_interests")
            .select("post_id")
            .eq("user_id", viewer_id)
            .in_("post_id", post_ids)
            .execute()
            .data
        )
        products = (
            supabase.table("products").select(TAGGED_PRODUCT_COLUMNS).in_("id", product_ids).execute().data
            if product_ids
            else []
        )
    except Exception as e:
        raise _db_error(e)

    interested = {m["post_id"] for m in mine}
    by_id = {}
    for p in products:
        prices = [t["price"] for t in p.pop("price_tiers", None) or []]
        p["price_min"] = min(prices) if prices else None
        p["price_max"] = max(prices) if prices else None
        by_id[p["id"]] = p

    out = []
    for r in rows:
        is_mine = r["seller_id"] == viewer_id
        tagged = []
        for pid in r.pop("product_ids", None) or []:
            p = by_id.get(pid)
            # Buyers never see inactive products; the author still does.
            if p and (is_mine or p["status"] == "active"):
                tagged.append(p)
        out.append(
            {
                **r,
                "products": tagged,
                "interested_count": _count(r.pop("interests", None)),
                "comment_count": _count(r.pop("comments", None)),
                "is_interested": r["id"] in interested,
                "is_mine": is_mine,
            }
        )
    return out


def _check_own_products(product_ids: list[uuid.UUID], seller_id: str) -> None:
    if not product_ids:
        return
    ids = [str(p) for p in product_ids]
    try:
        found = (
            supabase.table("products").select("id").in_("id", ids).eq("seller_id", seller_id).execute().data
        )
    except Exception as e:
        raise _db_error(e)
    if len(found) != len(ids):
        raise HTTPException(status_code=422, detail="You can only tag your own products")


def _post_fields(payload: PostWrite) -> dict:
    return {
        "body": payload.body,
        "image_urls": payload.image_urls,
        "product_ids": [str(p) for p in payload.product_ids],
    }


# ── Read ─────────────────────────────────────────────────────────────────────

# How many "known" sellers the For you feed boosts (most recent first).
_MAX_KNOWN_SELLERS = 100


def _known_sellers(user_id: str) -> list[str]:
    """Sellers the viewer has shown interest in: authors of posts they marked
    Interested and sellers they ordered from, most recent first."""
    seen: dict[str, str] = {}

    def add(seller_id: str | None, at: str | None) -> None:
        """Keeps each seller's most recent interaction time."""
        if seller_id and seller_id != user_id:
            seen[seller_id] = max(seen.get(seller_id, ""), at or "")

    try:
        interests = (
            supabase.table("post_interests")
            .select("created_at, post:posts(seller_id)")
            .eq("user_id", user_id)
            .order("created_at", desc=True)
            .limit(300)
            .execute()
            .data
        )
        orders = (
            supabase.table("orders")
            .select("seller_id, created_at")
            .eq("buyer_user_id", user_id)
            .order("created_at", desc=True)
            .limit(300)
            .execute()
            .data
        )
    except Exception as e:
        raise _db_error(e)
    for row in interests:
        add((row.get("post") or {}).get("seller_id"), row.get("created_at"))
    for row in orders:
        add(row.get("seller_id"), row.get("created_at"))
    ranked = sorted(seen, key=lambda sid: seen[sid], reverse=True)
    return ranked[:_MAX_KNOWN_SELLERS]


def _for_you(user_id: str, limit: int, offset: int) -> list[dict]:
    """Posts from known sellers first (newest first), then everyone else
    (newest first). Pages stay stable because both parts are ordered."""
    known = _known_sellers(user_id)

    def newest(query, start: int, end: int) -> list[dict]:
        return query.order("created_at", desc=True).order("id").range(start, end).execute().data

    try:
        if not known:
            rows = newest(supabase.table("posts").select(POST_COLUMNS), offset, offset + limit - 1)
            for r in rows:
                r["from_known_seller"] = False
            return rows
        known_count = (
            supabase.table("posts").select("id", count="exact").in_("seller_id", known).limit(1).execute().count
            or 0
        )
        rows: list[dict] = []
        if offset < known_count:
            end = min(offset + limit, known_count) - 1
            rows = newest(supabase.table("posts").select(POST_COLUMNS).in_("seller_id", known), offset, end)
        remaining = limit - len(rows)
        if remaining > 0:
            start = max(0, offset - known_count)
            rows += newest(
                supabase.table("posts").select(POST_COLUMNS).not_.in_("seller_id", known),
                start,
                start + remaining - 1,
            )
    except Exception as e:
        raise _db_error(e)
    known_set = set(known)
    for r in rows:
        r["from_known_seller"] = r.get("seller_id") in known_set
    return rows


@router.get("")
def list_posts(
    limit: int = 20,
    offset: int = 0,
    seller_id: uuid.UUID | None = None,
    feed: Literal["latest", "for_you"] = "latest",
    user: CurrentUser = Depends(get_current_user),
):
    """Discover feed, or one store's posts with seller_id.

    feed=latest (default): newest first.
    feed=for_you: posts from sellers the viewer marked Interested or ordered
    from come first, then all other posts; each part newest first. Each post
    then has "from_known_seller". Ignored when seller_id is given."""
    limit = max(1, min(limit, 50))
    offset = max(0, offset)
    if feed == "for_you" and seller_id is None:
        return _enrich(_for_you(user.id, limit, offset), user.id)
    query = supabase.table("posts").select(POST_COLUMNS)
    if seller_id is not None:
        query = query.eq("seller_id", str(seller_id))
    try:
        rows = query.order("created_at", desc=True).range(offset, offset + limit - 1).execute().data
    except Exception as e:
        raise _db_error(e)
    return _enrich(rows, user.id)


@router.get("/{post_id}")
def get_post(post_id: uuid.UUID, user: CurrentUser = Depends(get_current_user)):
    return _enrich([_get_post_row(post_id)], user.id)[0]


# ── Write (author only) ──────────────────────────────────────────────────────

@router.post("", status_code=201)
def create_post(payload: PostWrite, seller: dict = Depends(get_current_seller)):
    _check_own_products(payload.product_ids, seller["id"])
    try:
        res = (
            supabase.table("posts")
            .insert({**_post_fields(payload), "seller_id": seller["id"]})
            .execute()
        )
    except Exception as e:
        raise _db_error(e)
    return _enrich([_get_post_row(uuid.UUID(res.data[0]["id"]))], seller["id"])[0]


@router.put("/{post_id}")
def update_post(post_id: uuid.UUID, payload: PostWrite, seller: dict = Depends(get_current_seller)):
    before = _get_post_row(post_id)
    if before["seller_id"] != seller["id"]:
        raise HTTPException(status_code=404, detail="Post not found")
    _check_own_products(payload.product_ids, seller["id"])
    try:
        supabase.table("posts").update(
            {**_post_fields(payload), "updated_at": datetime.now(timezone.utc).isoformat()}
        ).eq("id", str(post_id)).eq("seller_id", seller["id"]).execute()
    except Exception as e:
        raise _db_error(e)
    delete_own_images(set(before["image_urls"] or []) - set(payload.image_urls), seller["id"])
    return _enrich([_get_post_row(post_id)], seller["id"])[0]


@router.delete("/{post_id}", status_code=204)
def delete_post(post_id: uuid.UUID, seller: dict = Depends(get_current_seller)):
    post = _get_post_row(post_id)
    if post["seller_id"] != seller["id"]:
        raise HTTPException(status_code=404, detail="Post not found")
    try:
        # Interests and comments go with it (ON DELETE CASCADE).
        supabase.table("posts").delete().eq("id", str(post_id)).eq("seller_id", seller["id"]).execute()
    except Exception as e:
        raise _db_error(e)
    delete_own_images(set(post["image_urls"] or []), seller["id"])
    return Response(status_code=204)


# ── Interested ───────────────────────────────────────────────────────────────

def _interest_state(post_id: uuid.UUID, user_id: str) -> dict:
    post = _enrich([_get_post_row(post_id)], user_id)[0]
    return {"interested_count": post["interested_count"], "is_interested": post["is_interested"]}


@router.put("/{post_id}/interest")
def mark_interested(post_id: uuid.UUID, user: CurrentUser = Depends(get_current_user)):
    post = _get_post_row(post_id)
    if post["seller_id"] == user.id:
        raise HTTPException(status_code=400, detail="You can't mark your own post")
    try:
        supabase.table("post_interests").upsert(
            {"post_id": str(post_id), "user_id": user.id},
            on_conflict="post_id,user_id",
            ignore_duplicates=True,
        ).execute()
    except Exception as e:
        raise _db_error(e)
    return _interest_state(post_id, user.id)


@router.delete("/{post_id}/interest")
def unmark_interested(post_id: uuid.UUID, user: CurrentUser = Depends(get_current_user)):
    _get_post_row(post_id)
    try:
        supabase.table("post_interests").delete().eq("post_id", str(post_id)).eq(
            "user_id", user.id
        ).execute()
    except Exception as e:
        raise _db_error(e)
    return _interest_state(post_id, user.id)


# ── Comments ─────────────────────────────────────────────────────────────────

def _buyer_names(user_ids: list[str]) -> dict[str, str]:
    """Display names for commenters without a store: the name they gave on
    their latest order, else on their latest started checkout."""
    if not user_ids:
        return {}
    found: dict[str, str] = {}
    try:
        for table in ("orders", "checkouts"):
            missing = [uid for uid in user_ids if uid not in found]
            if not missing:
                break
            rows = (
                supabase.table(table)
                .select("buyer_user_id, buyer_name")
                .in_("buyer_user_id", missing)
                .not_.is_("buyer_name", "null")
                .order("created_at", desc=True)
                .limit(500)
                .execute()
                .data
            )
            for r in rows:
                name = (r.get("buyer_name") or "").strip()
                if name:
                    found.setdefault(r["buyer_user_id"], name)
    except Exception:
        # Names are cosmetic; never fail the comments request over them.
        return found
    return found


def _with_authors(comments: list[dict], viewer_id: str, post_owner_id: str) -> list[dict]:
    user_ids = list({c["user_id"] for c in comments})
    try:
        sellers = (
            supabase.table("sellers").select("id, company_name, logo_url").in_("id", user_ids).execute().data
            if user_ids
            else []
        )
    except Exception as e:
        raise _db_error(e)
    names = {s["id"]: s for s in sellers}
    buyer_names = _buyer_names([uid for uid in user_ids if uid not in names])
    out = []
    for c in comments:
        author = names.get(c["user_id"], {})
        out.append(
            {
                **c,
                "author": {
                    "id": c["user_id"],
                    "name": author.get("company_name")
                    or buyer_names.get(c["user_id"])
                    or ("Seller" if author else "Buyer"),
                    "logo_url": author.get("logo_url"),
                    "is_seller": bool(author),
                },
                "is_mine": c["user_id"] == viewer_id,
                # The commenter, or the post's author (moderating their own post).
                "can_delete": viewer_id in (c["user_id"], post_owner_id),
            }
        )
    return out


@router.get("/{post_id}/comments")
def list_comments(
    post_id: uuid.UUID,
    limit: int = 50,
    offset: int = 0,
    user: CurrentUser = Depends(get_current_user),
):
    post = _get_post_row(post_id)
    limit = max(1, min(limit, 100))
    try:
        rows = (
            supabase.table("post_comments")
            .select("id, post_id, user_id, body, created_at")
            .eq("post_id", str(post_id))
            .order("created_at")
            .range(max(0, offset), max(0, offset) + limit - 1)
            .execute()
            .data
        )
    except Exception as e:
        raise _db_error(e)
    return _with_authors(rows, user.id, post["seller_id"])


@router.post("/{post_id}/comments", status_code=201)
def add_comment(
    post_id: uuid.UUID,
    payload: CommentCreate,
    user: CurrentUser = Depends(get_current_user),
):
    post = _get_post_row(post_id)
    try:
        res = (
            supabase.table("post_comments")
            .insert({"post_id": str(post_id), "user_id": user.id, "body": payload.body})
            .execute()
        )
    except Exception as e:
        raise _db_error(e)
    return _with_authors(res.data, user.id, post["seller_id"])[0]


@router.delete("/{post_id}/comments/{comment_id}", status_code=204)
def delete_comment(
    post_id: uuid.UUID,
    comment_id: uuid.UUID,
    user: CurrentUser = Depends(get_current_user),
):
    post = _get_post_row(post_id)
    try:
        res = (
            supabase.table("post_comments")
            .select("user_id")
            .eq("id", str(comment_id))
            .eq("post_id", str(post_id))
            .limit(1)
            .execute()
        )
    except Exception as e:
        raise _db_error(e)
    if not res.data:
        raise HTTPException(status_code=404, detail="Comment not found")
    if user.id not in (res.data[0]["user_id"], post["seller_id"]):
        raise HTTPException(status_code=403, detail="You can't delete this comment")
    try:
        supabase.table("post_comments").delete().eq("id", str(comment_id)).execute()
    except Exception as e:
        raise _db_error(e)
    return Response(status_code=204)
