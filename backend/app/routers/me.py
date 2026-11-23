from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException

from app.core.auth import get_current_seller
from app.core.supabase_client import supabase
from app.schemas.seller import SellerUpdate

router = APIRouter(prefix="/me", tags=["me"])

# Fields a seller must fill in before their store profile counts as complete.
REQUIRED_PROFILE_FIELDS = ("company_name", "contact_name", "phone", "business_type", "address")


def _with_status(seller: dict) -> dict:
    missing = [f for f in REQUIRED_PROFILE_FIELDS if not seller.get(f)]
    return {**seller, "profile_complete": not missing, "missing_fields": missing}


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
    return _with_status(res.data[0])
