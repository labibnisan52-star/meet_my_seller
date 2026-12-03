import uuid
from pathlib import Path

from fastapi import APIRouter, Depends, File, HTTPException, UploadFile

from app.core.auth import CurrentUser, get_current_user
from app.core.config import settings
from app.core.supabase_client import supabase

router = APIRouter(prefix="/uploads", tags=["uploads"])

ALLOWED_EXT = {".jpg", ".jpeg", ".png", ".webp"}
MAX_BYTES = 5 * 1024 * 1024  # 5 MB


@router.post("/image")
def upload_image(
    file: UploadFile = File(...), user: CurrentUser = Depends(get_current_user)
):
    return _upload(file, f"products/{user.id}")


@router.post("/chat-image")
def upload_chat_image(
    file: UploadFile = File(...), user: CurrentUser = Depends(get_current_user)
):
    """A photo to send in a chat (buyers and sellers)."""
    return _upload(file, f"chat/{user.id}")


@router.post("/rfq-image")
def upload_rfq_image(
    file: UploadFile = File(...), user: CurrentUser = Depends(get_current_user)
):
    """The product photo on a buyer's RFQ."""
    return _upload(file, f"rfq/{user.id}")


def _upload(file: UploadFile, folder: str) -> dict:
    ext = Path(file.filename or "").suffix.lower()
    if ext not in ALLOWED_EXT:
        raise HTTPException(status_code=415, detail="Only JPG, PNG, WEBP allowed")

    data = file.file.read()
    if len(data) > MAX_BYTES:
        raise HTTPException(status_code=413, detail="Image must be under 5 MB")

    path = f"{folder}/{uuid.uuid4().hex}{ext}"
    bucket = supabase.storage.from_(settings.supabase_bucket)

    try:
        bucket.upload(
            path=path,
            file=data,
            file_options={"content-type": file.content_type or "image/jpeg"},
        )
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Storage error: {e}")

    return {"url": bucket.get_public_url(path), "filename": path}