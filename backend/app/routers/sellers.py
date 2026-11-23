import uuid

from fastapi import APIRouter, Depends, HTTPException

from app.core.auth import CurrentUser, get_current_user
from app.core.supabase_client import supabase

router = APIRouter(prefix="/sellers", tags=["sellers"])

# What anyone signed in may see about a store. Email and internal fields
# (profile completeness etc.) stay private to the owner via /me.
PUBLIC_SELLER_COLUMNS = (
    "id, company_name, contact_name, phone, business_type, address, logo_url, "
    "cover_url, about, year_established, main_categories, is_verified, created_at"
)


@router.get("/{seller_id}")
def get_seller(seller_id: uuid.UUID, _: CurrentUser = Depends(get_current_user)):
    try:
        res = (
            supabase.table("sellers")
            .select(PUBLIC_SELLER_COLUMNS)
            .eq("id", str(seller_id))
            .limit(1)
            .execute()
        )
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Database error: {e}")
    if not res.data:
        raise HTTPException(status_code=404, detail="Store not found")
    return res.data[0]
