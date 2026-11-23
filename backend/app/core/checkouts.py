"""Shared rules for incomplete orders (started checkouts)."""

from datetime import timedelta

# A checkout only counts as incomplete after this long without an order,
# so buyers still filling in the form don't show up.
INCOMPLETE_AFTER = timedelta(minutes=30)
# Older ones are no longer worth following up.
INCOMPLETE_MAX_AGE = timedelta(days=30)
