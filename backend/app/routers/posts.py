import time
import uuid
from datetime import datetime, timezone
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException, Response

from app.core.auth import CurrentUser, get_current_seller, get_current_user
from app.core.storage import delete_own_images
from app.core.personalize import area_score, interest_score, load_taste, sellers_have_district
from app.core.notify import notify, notify_many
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


# How many of the newest posts the For you order ranks; older ones follow
# newest first.
_RANK_WINDOW = 500


def _post_categories(window: list[dict]) -> dict[str, list[str]]:
    """post id -> categories of its tagged products."""
    product_ids = list({pid for r in window for pid in (r.get("product_ids") or [])})
    category_of: dict[str, str] = {}
    for i in range(0, len(product_ids), 200):
        rows = (
            supabase.table("products").select("id, category").in_("id", product_ids[i:i + 200]).execute().data
        )
        category_of.update({r["id"]: r.get("category") for r in rows if r.get("category")})
    return {
        r["id"]: [category_of[pid] for pid in (r.get("product_ids") or []) if pid in category_of]
        for r in window
    }


def _for_you(user_id: str, limit: int, offset: int) -> list[dict]:
    """The newest posts, ranked for this buyer: sellers they marked
    Interested in or ordered from (+3), posts about their interest
    categories (+2 per interest strength), sellers in their district (+2) or
    division (+1). Equal scores stay newest first."""
    known = set(_known_sellers(user_id))
    taste = load_taste(user_id)
    try:
        window = (
            supabase.table("posts")
            .select(
                "id, seller_id, product_ids, seller:sellers("
                + ("district, main_categories" if sellers_have_district() else "main_categories")
                + ")"
            )
            .order("created_at", desc=True)
            .order("id")
            .range(0, _RANK_WINDOW - 1)
            .execute()
            .data
        )
        categories = _post_categories(window) if taste.interests else {}
    except Exception as e:
        raise _db_error(e)

    def score(r: dict) -> int:
        seller = r.get("seller") or {}
        cats = categories.get(r["id"], []) + list(seller.get("main_categories") or [])
        return (
            (3 if r.get("seller_id") in known else 0)
            + 2 * interest_score(cats, taste)
            + area_score(seller.get("district"), taste)
        )

    ranked = [r["id"] for r in sorted(window, key=lambda r: -score(r))]
    page_ids = ranked[offset:offset + limit]
    try:
        rows = supabase.table("posts").select(POST_COLUMNS).in_("id", page_ids).execute().data if page_ids else []
        order = {pid: i for i, pid in enumerate(page_ids)}
        rows.sort(key=lambda r: order.get(r["id"], 0))
        if len(window) == _RANK_WINDOW and offset + limit > len(ranked):
            # Past the ranked window: older posts, newest first.
            start = max(offset, len(ranked))
            rows += (
                supabase.table("posts")
                .select(POST_COLUMNS)
                .order("created_at", desc=True)
                .order("id")
                .range(start, start + (limit - len(rows)) - 1)
                .execute()
                .data
            )
    except Exception as e:
        raise _db_error(e)
    for r in rows:
        r["from_known_seller"] = r.get("seller_id") in known
    return rows


@router.get("")
def list_posts(
    limit: int = 20,
    offset: int = 0,
    seller_id: uuid.UUID | None = None,
    feed: Literal["latest", "for_you", "following"] = "latest",
    user: CurrentUser = Depends(get_current_user),
):
    """Discover feed, or one store's posts with seller_id.

    feed=latest (default): newest first.
    feed=following: posts from stores the viewer follows.
    feed=for_you: ranked for the viewer (sellers they marked Interested or
    ordered from, their interest categories, their district), newest first
    within the same rank. Each post
    then has "from_known_seller". Ignored when seller_id is given."""
    limit = max(1, min(limit, 50))
    offset = max(0, offset)
    if feed == "for_you" and seller_id is None:
        return _enrich(_for_you(user.id, limit, offset), user.id)
    query = supabase.table("posts").select(POST_COLUMNS)
    if feed == "following" and seller_id is None:
        # Posts from stores the viewer follows.
        from app.routers.social import following_ids

        try:
            followed = following_ids(user.id)
        except Exception as e:
            raise _db_error(e)
        if not followed:
            return []
        query = query.in_("seller_id", followed)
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
    post = _enrich([_get_post_row(uuid.UUID(res.data[0]["id"]))], seller["id"])[0]
    _notify_followers(seller, post)
    return post


def _notify_followers(seller: dict, post: dict) -> None:
    """Tells buyers who ordered from this store, or marked one of its posts
    Interested, about its new post."""
    try:
        buyers = {
            r["buyer_user_id"]
            for r in supabase.table("orders").select("buyer_user_id").eq("seller_id", seller["id"])
            .not_.is_("buyer_user_id", "null").limit(1000).execute().data
        }
        post_ids = [r["id"] for r in supabase.table("posts").select("id").eq("seller_id", seller["id"]).limit(500).execute().data]
        for i in range(0, len(post_ids), 100):
            buyers |= {
                r["user_id"]
                for r in supabase.table("post_interests").select("user_id").in_("post_id", post_ids[i:i + 100]).execute().data
            }
    except Exception:
        return
    buyers.discard(seller["id"])
    store = seller.get("company_name") or "A seller you know"
    notify_many(
        list(buyers), "buyer", "new_post", f"New post from {store}",
        (post.get("body") or "")[:140] or "New photos", {"post_id": post["id"]},
    )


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
    try:
        supabase.table("post_interests").upsert(
            {"post_id": str(post_id), "user_id": user.id},
            on_conflict="post_id,user_id",
            ignore_duplicates=True,
        ).execute()
    except Exception as e:
        raise _db_error(e)
    state = _interest_state(post_id, user.id)
    if post["seller_id"] == user.id:
        return state  # marking your own post: no notification to yourself
    others = state["interested_count"] - 1
    notify(
        post["seller_id"], "seller", "post_interest",
        f"{_display_name(user.id)}{f' and {others} others' if others > 0 else ''} marked your post Interested",
        (post.get("body") or "")[:140] or None,
        {"post_id": str(post_id)},
        group_key=f"post-interest:{post_id}", actor_id=user.id,
    )
    return state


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


# Whether comment replies/likes exist yet (20261128 migration); re-checked
# every 5 minutes so the feature turns on right after the migration.
_threads_check: tuple[float, bool] | None = None


def _threads_supported() -> bool:
    global _threads_check
    if _threads_check is not None and time.monotonic() - _threads_check[0] < 300:
        return _threads_check[1]
    try:
        supabase.table("post_comments").select("parent_id").limit(1).execute()
        supabase.table("post_comment_likes").select("comment_id").limit(1).execute()
        ok = True
    except Exception:
        ok = False
    _threads_check = (time.monotonic(), ok)
    return ok


def _comment_stats(comment_ids: list[str], viewer_id: str) -> tuple[dict, set, dict]:
    """(like counts, ids the viewer liked, reply counts) for these comments."""
    if not comment_ids or not _threads_supported():
        return {}, set(), {}
    likes = supabase.table("post_comment_likes").select("comment_id, user_id").in_("comment_id", comment_ids).execute().data
    replies = supabase.table("post_comments").select("parent_id").in_("parent_id", comment_ids).execute().data
    like_count: dict[str, int] = {}
    mine: set[str] = set()
    for row in likes:
        like_count[row["comment_id"]] = like_count.get(row["comment_id"], 0) + 1
        if row["user_id"] == viewer_id:
            mine.add(row["comment_id"])
    reply_count: dict[str, int] = {}
    for row in replies:
        reply_count[row["parent_id"]] = reply_count.get(row["parent_id"], 0) + 1
    return like_count, mine, reply_count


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
    try:
        like_count, liked, reply_count = _comment_stats([c["id"] for c in comments], viewer_id)
    except Exception as e:
        raise _db_error(e)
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
                "parent_id": c.get("parent_id"),
                "like_count": like_count.get(c["id"], 0),
                "is_liked": c["id"] in liked,
                "reply_count": reply_count.get(c["id"], 0),
            }
        )
    return out


def _comment_columns() -> str:
    return "id, post_id, user_id, body, created_at" + (", parent_id" if _threads_supported() else "")


@router.get("/{post_id}/comments")
def list_comments(
    post_id: uuid.UUID,
    limit: int = 50,
    offset: int = 0,
    threaded: bool = False,
    user: CurrentUser = Depends(get_current_user),
):
    """Oldest first. threaded=true returns only top-level comments, each with
    reply_count (fetch replies from .../comments/{id}/replies); otherwise
    every comment in one list. Each has like_count and is_liked."""
    post = _get_post_row(post_id)
    limit = max(1, min(limit, 100))
    try:
        q = supabase.table("post_comments").select(_comment_columns()).eq("post_id", str(post_id))
        if threaded and _threads_supported():
            q = q.is_("parent_id", "null")
        rows = q.order("created_at").range(max(0, offset), max(0, offset) + limit - 1).execute().data
    except Exception as e:
        raise _db_error(e)
    return _with_authors(rows, user.id, post["seller_id"])


@router.get("/{post_id}/comments/{comment_id}/replies")
def list_replies(post_id: uuid.UUID, comment_id: uuid.UUID, user: CurrentUser = Depends(get_current_user)):
    """Replies to a top-level comment, oldest first."""
    post = _get_post_row(post_id)
    if not _threads_supported():
        return []
    try:
        rows = (
            supabase.table("post_comments").select(_comment_columns())
            .eq("post_id", str(post_id)).eq("parent_id", str(comment_id))
            .order("created_at").limit(200).execute().data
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
    row = {"post_id": str(post_id), "user_id": user.id, "body": payload.body}
    try:
        if payload.parent_id:
            if not _threads_supported():
                raise HTTPException(status_code=422, detail="Replies aren't available yet")
            parent = (
                supabase.table("post_comments").select("id, parent_id")
                .eq("id", str(payload.parent_id)).eq("post_id", str(post_id)).limit(1).execute().data
            )
            if not parent:
                raise HTTPException(status_code=404, detail="Comment not found")
            # Facebook style: a reply to a reply joins the same thread.
            row["parent_id"] = parent[0].get("parent_id") or parent[0]["id"]
        res = supabase.table("post_comments").insert(row).execute()
    except HTTPException:
        raise
    except Exception as e:
        raise _db_error(e)
    comment = _with_authors(res.data, user.id, post["seller_id"])[0]
    _notify_comment(post, comment, user.id, payload.parent_id)
    return comment


def _display_name(user_id: str) -> str:
    """A store's name, or a buyer's name from their orders, for notifications."""
    try:
        store = supabase.table("sellers").select("company_name").eq("id", user_id).limit(1).execute().data
    except Exception:
        store = []
    if store and store[0].get("company_name"):
        return store[0]["company_name"]
    return _buyer_names([user_id]).get(user_id) or "Someone"


def _audience_of(user_id: str) -> str:
    """Which app to notify someone in: stores get it in the seller app."""
    try:
        found = supabase.table("sellers").select("id").eq("id", user_id).limit(1).execute().data
    except Exception:
        found = []
    return "seller" if found else "buyer"


def _notify_comment(post: dict, comment: dict, author_id: str, replied_to: uuid.UUID | None) -> None:
    name = comment["author"]["name"]
    data = {"post_id": post["id"], "comment_id": comment["id"]}
    snippet = comment["body"][:140]
    notified: set[str] = set()
    if replied_to:
        try:
            target = (
                supabase.table("post_comments").select("user_id")
                .eq("id", str(replied_to)).limit(1).execute().data
            )
        except Exception:
            target = []
        if target:
            to = target[0]["user_id"]
            notify(to, _audience_of(to), "comment_reply", f"{name} replied to your comment", snippet, data, actor_id=author_id)
            notified.add(to)
    if post["seller_id"] not in notified:
        notify(
            post["seller_id"], "seller", "post_comment", f"{name} commented on your post", snippet, data,
            group_key=f"post-comments:{post['id']}", actor_id=author_id,
        )


def _like_state(comment_id: uuid.UUID, user_id: str) -> dict:
    like_count, liked, _ = _comment_stats([str(comment_id)], user_id)
    return {"like_count": like_count.get(str(comment_id), 0), "is_liked": str(comment_id) in liked}


def _check_comment(post_id: uuid.UUID, comment_id: uuid.UUID) -> None:
    if not _threads_supported():
        raise HTTPException(status_code=422, detail="Likes aren't available yet")
    found = (
        supabase.table("post_comments").select("id")
        .eq("id", str(comment_id)).eq("post_id", str(post_id)).limit(1).execute().data
    )
    if not found:
        raise HTTPException(status_code=404, detail="Comment not found")


@router.put("/{post_id}/comments/{comment_id}/like")
def like_comment(post_id: uuid.UUID, comment_id: uuid.UUID, user: CurrentUser = Depends(get_current_user)):
    try:
        _check_comment(post_id, comment_id)
        supabase.table("post_comment_likes").upsert(
            {"comment_id": str(comment_id), "user_id": user.id},
            on_conflict="comment_id,user_id",
            ignore_duplicates=True,
        ).execute()
        state = _like_state(comment_id, user.id)
        author = supabase.table("post_comments").select("user_id, body").eq("id", str(comment_id)).limit(1).execute().data
        if author:
            liker = _display_name(user.id)
            others = state["like_count"] - 1
            notify(
                author[0]["user_id"], _audience_of(author[0]["user_id"]), "comment_like",
                f"{liker}{f' and {others} others' if others > 0 else ''} liked your comment",
                author[0]["body"][:140],
                {"post_id": str(post_id), "comment_id": str(comment_id)},
                group_key=f"comment-likes:{comment_id}", actor_id=user.id,
            )
        return state
    except HTTPException:
        raise
    except Exception as e:
        raise _db_error(e)


@router.delete("/{post_id}/comments/{comment_id}/like")
def unlike_comment(post_id: uuid.UUID, comment_id: uuid.UUID, user: CurrentUser = Depends(get_current_user)):
    try:
        _check_comment(post_id, comment_id)
        supabase.table("post_comment_likes").delete().eq("comment_id", str(comment_id)).eq("user_id", user.id).execute()
        return _like_state(comment_id, user.id)
    except HTTPException:
        raise
    except Exception as e:
        raise _db_error(e)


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
