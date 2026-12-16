"""FastAPI dependencies shared by the API routes."""

from fastapi import HTTPException

from .config import settings
from .models_loader import get_bundles


def get_repository():
    """Return a read-only Supabase repository or a clear 503 error."""
    if not settings.has_credentials:
        raise HTTPException(
            status_code=503,
            detail=(
                "Supabase credentials are not configured. Set SUPABASE_URL and "
                "SUPABASE_KEY (or SUPABASE_SERVICE_ROLE_KEY / "
                "SUPABASE_PUBLISHABLE_KEY) in the backend .env."
            ),
        )
    from .repositories.supabase import SupabaseRepository, RepositoryError

    try:
        return SupabaseRepository(
            url=settings.supabase_url,
            key=settings.database_key,
            active_dataset_version_id=settings.active_version_id or None,
            allow_validated_fallback=settings.allow_validated_dataset_fallback,
        )
    except RepositoryError as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc


def get_model_bundles():
    try:
        return get_bundles()
    except Exception as exc:
        raise HTTPException(
            status_code=503,
            detail=f"Authoritative model bundles are unavailable: {exc}",
        ) from exc
