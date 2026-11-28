"""The buyer's personalisation: district, interests and search history.

Any signed-in user may use these; nothing here creates a seller account.
Only the district is stored, never exact coordinates (the buyer app turns
GPS into a district on the phone)."""

from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.core.auth import CurrentUser, get_current_user
from app.core.bd_districts import canonical_district, division_of
from app.core.supabase_client import supabase

router = APIRouter(prefix="/buyer", tags=["buyer profile"])

_MAX_INTERESTS = 30
_MAX_SEARCH_SCORE = 20
# Categories one search may add (the most common matches first).
_CATEGORIES_PER_SEARCH = 3


def _db_error(e: Exception) -> HTTPException:
    return HTTPException(status_code=502, detail=f"Database error: {e}")


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _clean_category(v: str) -> str:
    v = " ".join(v.split())
    if not v or len(v) > 50:
        raise ValueError("Category names must be 1 to 50 characters")
    return v


class ProfileUpdate(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")

    # One of the 64 districts, or "" / null to clear it.
    district: str | None = None
    # True once the buyer finished or skipped the first-login questions.
    onboarded: bool | None = None

    @field_validator("district")
    @classmethod
    def valid_district(cls, v: str | None) -> str | None:
        return canonical_district(v)


class InterestsReplace(BaseModel):
    model_config = ConfigDict(extra="forbid")

    categories: list[str] = Field(default_factory=list, max_length=_MAX_INTERESTS)

    @field_validator("categories")
    @classmethod
    def clean(cls, v: list[str]) -> list[str]:
        out: list[str] = []
        for c in v:
            c = _clean_category(c)
            if c.lower() not in (x.lower() for x in out):
                out.append(c)
        return out


class SearchRecord(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True, extra="forbid")

    query: str = Field(min_length=2, max_length=100)


def _profile(user_id: str) -> dict:
    try:
        rows = supabase.table("buyer_profiles").select("district, onboarded_at").eq("user_id", user_id).limit(1).execute().data
        interests = (
            supabase.table("buyer_interests")
            .select("category, source, score")
            .eq("user_id", user_id)
            .order("score", desc=True)
            .order("updated_at", desc=True)
            .execute()
            .data
        )
    except Exception as e:
        raise _db_error(e)
    row = rows[0] if rows else {}
    district = row.get("district")
    return {
        "district": district,
        "division": division_of(district),
        "onboarded": row.get("onboarded_at") is not None,
        "interests": interests,
    }


@router.get("/profile")
def get_profile(user: CurrentUser = Depends(get_current_user)):
    return _profile(user.id)


@router.patch("/profile")
def update_profile(payload: ProfileUpdate, user: CurrentUser = Depends(get_current_user)):
    changes = payload.model_dump(exclude_unset=True)
    row: dict = {"user_id": user.id, "updated_at": _now()}
    if "district" in changes:
        row["district"] = changes["district"]
    if changes.get("onboarded"):
        row["onboarded_at"] = _now()
    try:
        supabase.table("buyer_profiles").upsert(row, on_conflict="user_id").execute()
    except Exception as e:
        raise _db_error(e)
    return _profile(user.id)


@router.put("/interests")
def replace_picked_interests(payload: InterestsReplace, user: CurrentUser = Depends(get_current_user)):
    """Sets the categories the buyer picked. Interests learned from searches
    stay, unless the buyer removes them one by one."""
    wanted = {c.lower(): c for c in payload.categories}
    try:
        current = (
            supabase.table("buyer_interests").select("category, source").eq("user_id", user.id).execute().data
        )
        for row in current:
            if row["source"] == "picked" and row["category"].lower() not in wanted:
                supabase.table("buyer_interests").delete().eq("user_id", user.id).eq("category", row["category"]).execute()
        existing = {row["category"].lower(): row["category"] for row in current}
        upserts = [
            {
                "user_id": user.id,
                # Keep the stored spelling if the buyer already had it.
                "category": existing.get(key, name),
                "source": "picked",
                "score": 1,
                "updated_at": _now(),
            }
            for key, name in wanted.items()
        ]
        if upserts:
            supabase.table("buyer_interests").upsert(upserts, on_conflict="user_id,category").execute()
    except Exception as e:
        raise _db_error(e)
    return _profile(user.id)


@router.delete("/interests/{category}")
def remove_interest(category: str, user: CurrentUser = Depends(get_current_user)):
    wanted = category.strip().lower()
    try:
        rows = supabase.table("buyer_interests").select("category").eq("user_id", user.id).execute().data
        for row in rows:
            if row["category"].lower() == wanted:
                supabase.table("buyer_interests").delete().eq("user_id", user.id).eq("category", row["category"]).execute()
    except Exception as e:
        raise _db_error(e)
    return _profile(user.id)


def _categories_for(query: str) -> list[str]:
    """Categories of active products whose name or category matches the
    search, most common first."""
    cleaned = " ".join(query.translate(str.maketrans("", "", "%_*\\,()")).split())
    if len(cleaned) < 2:
        return []
    pattern = f"%{cleaned}%"
    counts: dict[str, int] = {}
    for column in ("name", "category"):
        rows = (
            supabase.table("products")
            .select("category")
            .eq("status", "active")
            .not_.is_("category", "null")
            .ilike(column, pattern)
            .limit(200)
            .execute()
            .data
        )
        for r in rows:
            c = (r.get("category") or "").strip()
            if c:
                counts[c] = counts.get(c, 0) + 1
    ranked = sorted(counts, key=lambda c: -counts[c])
    return ranked[:_CATEGORIES_PER_SEARCH]


@router.post("/searches", status_code=201)
def record_search(payload: SearchRecord, user: CurrentUser = Depends(get_current_user)):
    """Saves a search and adds the matching categories to the buyer's
    interests (or strengthens them). Returns the categories it matched."""
    try:
        supabase.table("buyer_searches").insert({"user_id": user.id, "query": payload.query}).execute()
        matched = _categories_for(payload.query)
        if matched:
            current = (
                supabase.table("buyer_interests")
                .select("category, source, score")
                .eq("user_id", user.id)
                .execute()
                .data
            )
            by_key = {r["category"].lower(): r for r in current}
            upserts = []
            for c in matched:
                row = by_key.get(c.lower())
                if row is None:
                    if len(by_key) >= _MAX_INTERESTS * 2:
                        continue
                    upserts.append({"user_id": user.id, "category": c, "source": "search", "score": 1, "updated_at": _now()})
                else:
                    upserts.append({
                        "user_id": user.id,
                        "category": row["category"],
                        "source": row["source"],
                        "score": min((row.get("score") or 1) + 1, _MAX_SEARCH_SCORE),
                        "updated_at": _now(),
                    })
            if upserts:
                supabase.table("buyer_interests").upsert(upserts, on_conflict="user_id,category").execute()
    except Exception as e:
        raise _db_error(e)
    return {"matched_categories": matched}


@router.delete("/searches", status_code=204)
def clear_search_history(user: CurrentUser = Depends(get_current_user)):
    """Deletes the search history and the interests learned from it."""
    try:
        supabase.table("buyer_searches").delete().eq("user_id", user.id).execute()
        supabase.table("buyer_interests").delete().eq("user_id", user.id).eq("source", "search").execute()
    except Exception as e:
        raise _db_error(e)
    return Response(status_code=204)
