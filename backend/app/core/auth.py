"""Request authentication.

The Flutter app signs in with Supabase Auth and sends the access token as
`Authorization: Bearer <token>`. We verify it locally against the project's
public signing keys (JWKS), so no network call is needed per request.
"""

import logging
import ssl
from dataclasses import dataclass, field

import certifi
import jwt
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from app.core.config import settings
from app.core.supabase_client import supabase

_bearer = HTTPBearer(auto_error=False)
_issuer = f"{settings.supabase_url}/auth/v1"
# Use certifi's CA bundle: python.org builds on macOS don't trust system
# certificates by default, which makes HTTPS to Supabase fail.
_jwks = jwt.PyJWKClient(
    f"{_issuer}/.well-known/jwks.json",
    cache_keys=True,
    lifespan=3600,
    timeout=10,
    ssl_context=ssl.create_default_context(cafile=certifi.where()),
)
_log = logging.getLogger(__name__)


@dataclass(frozen=True)
class CurrentUser:
    id: str
    email: str
    metadata: dict = field(default_factory=dict)


def _unauthorized(detail: str) -> HTTPException:
    return HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail=detail,
        headers={"WWW-Authenticate": "Bearer"},
    )


def get_current_user(
    creds: HTTPAuthorizationCredentials | None = Depends(_bearer),
) -> CurrentUser:
    if creds is None:
        raise _unauthorized("Not authenticated")

    token = creds.credentials
    try:
        signing_key = _jwks.get_signing_key_from_jwt(token)
        claims = jwt.decode(
            token,
            signing_key.key,
            algorithms=["ES256", "RS256"],
            audience="authenticated",
            issuer=_issuer,
        )
    except jwt.ExpiredSignatureError:
        raise _unauthorized("Session expired. Please log in again.")
    except jwt.PyJWKClientConnectionError as e:
        _log.error("Could not fetch Supabase JWKS: %s", e)
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Auth service unreachable",
        )
    except jwt.PyJWTError:
        raise _unauthorized("Invalid session")

    return CurrentUser(
        id=claims["sub"],
        email=claims.get("email") or "",
        metadata=claims.get("user_metadata") or {},
    )


def _clean(value, max_len: int) -> str | None:
    if not isinstance(value, str):
        return None
    value = value.strip()[:max_len]
    return value or None


def get_current_seller(user: CurrentUser = Depends(get_current_user)) -> dict:
    """Returns the caller's seller row, creating an empty one on first use.
    Business details are filled in later via `PATCH /me`."""
    try:
        res = supabase.table("sellers").select("*").eq("id", user.id).limit(1).execute()
        if res.data:
            return res.data[0]

        meta = user.metadata
        row = {
            "id": user.id,
            "email": user.email,
            "company_name": _clean(meta.get("company_name"), 120),
            "contact_name": _clean(meta.get("contact_name"), 120),
            "phone": _clean(meta.get("phone"), 30),
        }
        # ignore_duplicates: two first requests racing must not fail.
        supabase.table("sellers").upsert(row, on_conflict="id", ignore_duplicates=True).execute()
        res = supabase.table("sellers").select("*").eq("id", user.id).limit(1).execute()
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"Database error: {e}")

    if not res.data:
        raise HTTPException(status_code=502, detail="Could not create seller profile")
    return res.data[0]


def get_optional_user(
    creds: HTTPAuthorizationCredentials | None = Depends(_bearer),
) -> CurrentUser | None:
    """For public endpoints that personalise when the caller is logged in:
    the user for a valid token, otherwise None (never a 401)."""
    if creds is None:
        return None
    try:
        return get_current_user(creds)
    except HTTPException:
        return None
