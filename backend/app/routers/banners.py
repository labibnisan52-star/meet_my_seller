from datetime import datetime, timezone

from fastapi import APIRouter, HTTPException

from app.core.supabase_client import supabase

router = APIRouter(prefix="/banners", tags=["banners"])

_COLUMNS = "id, image_url, title, link_type, link_id, starts_at, ends_at"


@router.get("")
def list_banners():
    """Home promo slider (public): active banners inside their schedule,
    in position order. Managed in the Supabase dashboard."""
    now = datetime.now(timezone.utc)
    try:
        rows = (
            supabase.table("banners")
            .select(_COLUMNS)
            .eq("is_active", True)
            .order("position")
            .order("created_at")
            .limit(20)
            .execute()
            .data
        )
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Database error: {e}")

    def live(row: dict) -> bool:
        starts, ends = row.get("starts_at"), row.get("ends_at")
        if starts and datetime.fromisoformat(starts) > now:
            return False
        if ends and datetime.fromisoformat(ends) <= now:
            return False
        return True

    return [
        {k: row[k] for k in ("id", "image_url", "title", "link_type", "link_id")}
        for row in rows
        if live(row)
    ]
