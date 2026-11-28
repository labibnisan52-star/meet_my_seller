"""Helpers for images in our Supabase Storage bucket."""

import logging

from app.core.config import settings
from app.core.supabase_client import supabase

_log = logging.getLogger(__name__)


def own_image_prefix() -> str:
    return f"{settings.supabase_url}/storage/v1/object/public/{settings.supabase_bucket}/"


def check_own_image(url: str) -> str:
    """Rejects image URLs that don't point at our own storage bucket."""
    if not url.startswith(own_image_prefix()):
        raise ValueError("Image URL must come from our own storage")
    return url


def check_own_chat_image(url: str, user_id: str) -> str:
    """Chat photos must be ones this user uploaded (chat/<user_id>/...)."""
    if not url.startswith(f"{own_image_prefix()}chat/{user_id}/"):
        raise ValueError("Photo must be one you uploaded")
    return url


def delete_own_images(urls: set[str], user_id: str) -> None:
    """Best-effort removal of images this user uploaded. Only touches files
    under products/<user_id>/ (where uploads go), never anyone else's."""
    prefix = own_image_prefix()
    own_dir = f"products/{user_id}/"
    paths = [
        u[len(prefix):]
        for u in urls
        if u and u.startswith(prefix) and u[len(prefix):].startswith(own_dir)
    ]
    if not paths:
        return
    try:
        supabase.storage.from_(settings.supabase_bucket).remove(paths)
    except Exception as e:
        _log.warning("Could not delete images %s: %s", paths, e)
