"""API dependencies.

Authentication:
- Primary (recommended): Supabase JWT verified via JWKS (ES256/EC P-256) using SUPABASE_JWKS_URL
  or derived from SUPABASE_URL ({SUPABASE_URL}/auth/v1/.well-known/jwks.json).
- Legacy (migration only): if AUTH_ALLOW_LEGACY_HS256=true and SUPABASE_JWT_SECRET is set,
  HS256 tokens are accepted (alg must be HS256). Do not rely on this long-term.
- Dev fallback (TEMP): if AUTH_DEV_MODE=true, X-Dev-User-Id may be used (disabled by default).
"""

import time
from uuid import UUID

import httpx
import jwt
from fastapi import Depends, Header, HTTPException, status
from jwt.algorithms import ECAlgorithm
from sqlalchemy.orm import Session

from app.core.config import settings
from app.db.database import get_db
from app.models.profile import Profile

_JWKS_CACHE: dict = {"fetched_at": 0.0, "keys": {}}  # kid -> jwk dict
_JWKS_TTL_SECONDS = 600.0


def _get_jwks_url() -> str:
    if settings.supabase_jwks_url:
        return settings.supabase_jwks_url
    if settings.supabase_url:
        base = settings.supabase_url.rstrip("/")
        return f"{base}/auth/v1/.well-known/jwks.json"
    raise HTTPException(
        status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
        detail="Server auth misconfigured: set SUPABASE_JWKS_URL or SUPABASE_URL.",
    )


def _fetch_jwks(force: bool = False) -> dict:
    now = time.time()
    if not force and _JWKS_CACHE["keys"] and (now - _JWKS_CACHE["fetched_at"]) < _JWKS_TTL_SECONDS:
        return _JWKS_CACHE["keys"]
    url = _get_jwks_url()
    try:
        resp = httpx.get(url, timeout=10.0)
        resp.raise_for_status()
        data = resp.json()
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Failed to fetch JWKS: {str(e)[:120]}",
        )
    keys = {}
    for jwk in data.get("keys", []):
        kid = jwk.get("kid")
        if kid:
            keys[kid] = jwk
    _JWKS_CACHE["keys"] = keys
    _JWKS_CACHE["fetched_at"] = now
    if not keys:
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail="JWKS contained no keys.")
    return keys


def _decode_with_es256(token: str) -> dict:
    try:
        header = jwt.get_unverified_header(token)
    except Exception:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid token header.")
    alg = header.get("alg")
    if alg != "ES256":
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Unexpected token algorithm.")
    kid = header.get("kid")
    if not kid:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Token missing kid.")
    keys = _fetch_jwks(force=False)
    jwk = keys.get(kid)
    if not jwk:
        # refresh once on unknown kid (key rotation)
        keys = _fetch_jwks(force=True)
        jwk = keys.get(kid)
    if not jwk:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Unknown signing key (kid).")
    try:
        public_key = ECAlgorithm.from_jwk(jwk)
    except Exception:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid JWK for ES256.")
    try:
        payload = jwt.decode(
            token,
            public_key,
            algorithms=["ES256"],
            audience=settings.supabase_jwt_audience if settings.supabase_jwt_audience else None,
            issuer=settings.supabase_jwt_issuer,
            options={"verify_aud": bool(settings.supabase_jwt_audience)},
        )
        return payload
    except jwt.ExpiredSignatureError:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Token expired.")
    except jwt.InvalidAudienceError:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid token audience.")
    except jwt.InvalidIssuerError:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid token issuer.")
    except jwt.PyJWTError:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid token.")


def _decode_with_hs256_legacy(token: str) -> dict:
    if not settings.auth_allow_legacy_hs256:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Legacy HS256 tokens are not accepted.")
    if not settings.supabase_jwt_secret:
        raise HTTPException(status_code=status.HTTP_500_INTERNAL_SERVER_ERROR, detail="SUPABASE_JWT_SECRET not set.")
    try:
        header = jwt.get_unverified_header(token)
    except Exception:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid token header.")
    if header.get("alg") != "HS256":
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Unexpected token algorithm.")
    try:
        payload = jwt.decode(
            token,
            settings.supabase_jwt_secret,
            algorithms=["HS256"],
            audience=settings.supabase_jwt_audience if settings.supabase_jwt_audience else None,
            issuer=settings.supabase_jwt_issuer,
            options={"verify_aud": bool(settings.supabase_jwt_audience)},
        )
        return payload
    except jwt.ExpiredSignatureError:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Token expired.")
    except jwt.InvalidAudienceError:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid token audience.")
    except jwt.InvalidIssuerError:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid token issuer.")
    except jwt.PyJWTError:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid token.")


def _decode_supabase_jwt(token: str) -> dict:
    try:
        header = jwt.get_unverified_header(token)
    except Exception:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid token header.")
    alg = header.get("alg")
    if alg == "ES256":
        return _decode_with_es256(token)
    if alg == "HS256":
        return _decode_with_hs256_legacy(token)
    raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Unsupported token algorithm.")


def get_current_user_id(
    authorization: str | None = Header(default=None, alias="Authorization"),
    x_dev_user_id: str | None = Header(default=None, alias="X-Dev-User-Id"),
) -> UUID:
    """Return verified user UUID from JWT `sub`, or from dev header if enabled."""
    if settings.auth_dev_mode and x_dev_user_id:
        try:
            return UUID(x_dev_user_id)
        except ValueError:
            raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid X-Dev-User-Id.")

    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing or invalid Authorization header. Use Bearer <Supabase JWT>.",
        )
    token = authorization.split(" ", 1)[1].strip()
    payload = _decode_supabase_jwt(token)
    sub = payload.get("sub")
    if not sub:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Token missing subject (sub).")
    try:
        return UUID(str(sub))
    except ValueError:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Token subject is not a valid UUID.")


def get_current_profile(
    db: Session = Depends(get_db),
    user_id: UUID = Depends(get_current_user_id),
) -> Profile:
    """Load Profile row for the authenticated user. Requires profile to exist."""
    profile = db.get(Profile, user_id)
    if not profile:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Authenticated user has no profile. Create a profile first via POST /api/profiles.",
        )
    return profile


def require_roles(*roles: str):
    """Dependency factory: require profile.role to be in roles (values like 'shipper')."""

    def _dep(profile: Profile = Depends(get_current_profile)) -> Profile:
        if profile.role.value not in roles:
            raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Insufficient role.")
        return profile

    return _dep
