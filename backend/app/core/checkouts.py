"""Shared rules for incomplete orders (started checkouts)."""

from datetime import datetime, timedelta, timezone

# A checkout counts as incomplete as soon as the buyer leaves it without
# ordering (the buyer app reports that: left_at). If the app is closed
# suddenly it can't report, so an open checkout also counts after this long.
INCOMPLETE_AFTER = timedelta(minutes=30)
# Older ones are no longer worth following up.
INCOMPLETE_MAX_AGE = timedelta(days=30)


def iso(dt: datetime) -> str:
    return dt.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def incomplete_filter(query):
    """Narrows a checkouts query to incomplete ones: still open, and either
    left by the buyer or untouched for INCOMPLETE_AFTER; not too old."""
    now = datetime.now(timezone.utc)
    return (
        query.eq("status", "open")
        .or_(f"left_at.not.is.null,updated_at.lte.{iso(now - INCOMPLETE_AFTER)}")
        .gte("updated_at", iso(now - INCOMPLETE_MAX_AGE))
    )
