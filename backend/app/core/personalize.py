"""What a buyer likes (interests) and where they are (district), and the
scores used to put matching products, stores and posts first.

Scores are small integers, so ranking stays predictable: within the same
score the usual order (newest first) is kept."""

import time
from dataclasses import dataclass, field
from typing import Iterable

from app.core.bd_districts import division_of
from app.core.supabase_client import supabase


@dataclass(frozen=True)
class Taste:
    # lower-cased category -> weight 1..3
    interests: dict[str, int] = field(default_factory=dict)
    district: str | None = None
    division: str | None = None

    @property
    def empty(self) -> bool:
        return not self.interests and not self.district


NO_TASTE = Taste()


def interest_weight(source: str, score: int) -> int:
    """Picked interests count most; searched ones grow with repeat searches."""
    if source == "picked":
        return 3
    return 1 if score < 3 else 2


def load_taste(user_id: str | None) -> Taste:
    """The buyer's interests and district. Never fails a request: on any
    error (e.g. tables not created yet) the buyer simply gets no boost."""
    if not user_id:
        return NO_TASTE
    try:
        interests = (
            supabase.table("buyer_interests").select("category, source, score").eq("user_id", user_id).execute().data
        )
        profile = (
            supabase.table("buyer_profiles").select("district").eq("user_id", user_id).limit(1).execute().data
        )
    except Exception:
        return NO_TASTE
    weights: dict[str, int] = {}
    for row in interests:
        key = (row.get("category") or "").strip().lower()
        if key:
            weights[key] = max(weights.get(key, 0), interest_weight(row.get("source", ""), row.get("score") or 1))
    district = profile[0].get("district") if profile else None
    return Taste(interests=weights, district=district, division=division_of(district))


def interest_score(categories: Iterable[str | None], taste: Taste) -> int:
    """The strongest interest among these categories (0 if none match)."""
    best = 0
    for c in categories:
        if c:
            best = max(best, taste.interests.get(c.strip().lower(), 0))
    return best


def area_score(seller_district: str | None, taste: Taste) -> int:
    """2 for the buyer's own district, 1 for the same division, else 0."""
    if not seller_district or not taste.district:
        return 0
    if seller_district == taste.district:
        return 2
    if taste.division and division_of(seller_district) == taste.division:
        return 1
    return 0


# Whether the sellers.district column exists yet (it arrives with the
# 20261126 migration). Checked at most every 5 minutes, so the backend keeps
# working before the migration and picks districts up right after it.
_district_check: tuple[float, bool] | None = None


def sellers_have_district() -> bool:
    global _district_check
    if _district_check is not None and time.monotonic() - _district_check[0] < 300:
        return _district_check[1]
    try:
        supabase.table("sellers").select("district").limit(1).execute()
        ok = True
    except Exception:
        ok = False
    _district_check = (time.monotonic(), ok)
    return ok


def with_district(columns: str) -> str:
    """Adds ", district" to a sellers column list when the column exists."""
    return f"{columns}, district" if sellers_have_district() else columns
