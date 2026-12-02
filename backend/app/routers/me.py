import uuid
from datetime import datetime, timezone
from pathlib import Path

from fastapi import APIRouter, Depends, File, Form, HTTPException, Response, UploadFile
from pydantic import BaseModel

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


# ── Get verified ────────────────────────────────────────────────────────────

_DOC_BUCKET = "verification-docs"  # private
_DOC_EXT = {".jpg", ".jpeg", ".png", ".webp", ".pdf"}
_DOC_MAX = 8 * 1024 * 1024


@router.get("/verification")
def my_verification(seller: dict = Depends(get_current_seller)):
    """The latest verification request: {"status": none | pending |
    approved | rejected, "admin_note", "created_at"}."""
    if seller.get("is_verified"):
        return {"status": "approved", "admin_note": None, "created_at": None}
    try:
        rows = (
            supabase.table("verification_requests").select("status, admin_note, created_at")
            .eq("seller_id", seller["id"]).order("created_at", desc=True).limit(1).execute().data
        )
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Database error: {e}")
    return rows[0] if rows else {"status": "none", "admin_note": None, "created_at": None}


@router.post("/verification", status_code=201)
def request_verification(
    files: list[UploadFile] = File(...),
    note: str | None = Form(default=None),
    seller: dict = Depends(get_current_seller),
):
    """Uploads 1–3 documents (trade licence, NID…) privately and asks an
    admin to verify the store."""
    if seller.get("is_verified"):
        raise HTTPException(status_code=409, detail="Your store is already verified")
    if not 1 <= len(files) <= 3:
        raise HTTPException(status_code=422, detail="Add 1 to 3 documents")
    if note and len(note) > 500:
        raise HTTPException(status_code=422, detail="Note must be 500 characters or less")
    try:
        pending = (
            supabase.table("verification_requests").select("id")
            .eq("seller_id", seller["id"]).eq("status", "pending").limit(1).execute().data
        )
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Database error: {e}")
    if pending:
        raise HTTPException(status_code=409, detail="Your request is already being reviewed")

    bucket = supabase.storage.from_(_DOC_BUCKET)
    paths: list[str] = []
    for f in files:
        ext = Path(f.filename or "").suffix.lower()
        if ext not in _DOC_EXT:
            raise HTTPException(status_code=415, detail="Documents must be JPG, PNG, WEBP or PDF")
        data = f.file.read()
        if len(data) > _DOC_MAX:
            raise HTTPException(status_code=413, detail="Each document must be under 8 MB")
        path = f"{seller['id']}/{uuid.uuid4().hex}{ext}"
        try:
            bucket.upload(path=path, file=data, file_options={"content-type": f.content_type or "application/octet-stream"})
        except Exception as e:
            raise HTTPException(status_code=502, detail=f"Storage error: {e}")
        paths.append(path)
    try:
        row = supabase.table("verification_requests").insert({
            "seller_id": seller["id"],
            "document_paths": paths,
            "note": (note or "").strip() or None,
        }).execute().data[0]
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Database error: {e}")
    return {"status": row["status"], "admin_note": None, "created_at": row["created_at"]}


# ── Delete account ──────────────────────────────────────────────────────────

class DeleteAccount(BaseModel):
    confirm: str


@router.post("/delete", status_code=204)
def delete_account(payload: DeleteAccount, seller: dict = Depends(get_current_seller)):
    """Permanently deletes the login and everything tied to it (store,
    products, posts, orders, chats). Required by the app stores."""
    if payload.confirm.strip().upper() != "DELETE":
        raise HTTPException(status_code=422, detail='Type DELETE to confirm')
    uid = seller["id"]
    # Best effort: remove uploaded files first (they aren't linked by keys).
    for bucket_name, prefixes in ((None, (f"products/{uid}", f"chat/{uid}")), (_DOC_BUCKET, (uid,))):
        try:
            from app.core.config import settings

            bucket = supabase.storage.from_(bucket_name or settings.supabase_bucket)
            for prefix in prefixes:
                names = [f["name"] for f in (bucket.list(prefix) or []) if f.get("name")]
                if names:
                    bucket.remove([f"{prefix}/{n}" for n in names])
        except Exception:
            pass
    try:
        supabase.auth.admin.delete_user(uid)  # cascades to sellers and their data
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Could not delete the account: {e}")
    return Response(status_code=204)
