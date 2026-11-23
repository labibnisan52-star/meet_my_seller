from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException

from app.core.auth import get_current_seller
from app.core.storage import delete_own_images
from app.core.supabase_client import supabase
from app.schemas.seller import SellerUpdate

router = APIRouter(prefix="/me", tags=["me"])

# Needed before the store counts as set up (drives the "Complete your
# profile" prompt).
REQUIRED_PROFILE_FIELDS = ("company_name", "contact_name", "phone", "business_type", "address")

# Everything that counts toward the completeness percentage.
COMPLETENESS_FIELDS = REQUIRED_PROFILE_FIELDS + (
    "logo_url",
    "cover_url",
    "about",
    "year_established",
    "main_categories",
)


def _with_status(seller: dict) -> dict:
    missing = [f for f in REQUIRED_PROFILE_FIELDS if not seller.get(f)]
    filled = sum(1 for f in COMPLETENESS_FIELDS if seller.get(f))
    return {
        **seller,
        "profile_complete": not missing,
        "missing_fields": missing,
        "profile_completeness": round(100 * filled / len(COMPLETENESS_FIELDS)),
    }


@router.get("")
def get_me(seller: dict = Depends(get_current_seller)):
    return _with_status(seller)


@router.patch("")
def update_me(payload: SellerUpdate, seller: dict = Depends(get_current_seller)):
    changes = payload.model_dump(exclude_unset=True)
    if not changes:
        return _with_status(seller)

    changes["updated_at"] = datetime.now(timezone.utc).isoformat()
    try:
        res = supabase.table("sellers").update(changes).eq("id", seller["id"]).execute()
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Database error: {e}")

    # Remove a replaced or cleared logo/cover from storage.
    replaced = {
        seller.get(f)
        for f in ("logo_url", "cover_url")
        if f in changes and seller.get(f) and seller.get(f) != changes[f]
    }
    delete_own_images(replaced, seller["id"])
    return _with_status(res.data[0])
