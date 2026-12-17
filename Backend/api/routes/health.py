"""API and dependency health reporting."""

from fastapi import APIRouter

from ..config import settings
from ..models_loader import model_status
from ..schemas import HealthResponse

router = APIRouter(tags=["health"])


@router.get("/health", response_model=HealthResponse)
def health() -> HealthResponse:
    database: dict[str, object] = {
        "configured": settings.has_credentials,
        "select_only": True,
        "connected": False,
        "detail": "Supabase credentials are not configured on the backend",
    }
    if settings.has_credentials:
        from ..repositories.supabase import RepositoryError, SupabaseRepository

        try:
            repository = SupabaseRepository(
                url=settings.supabase_url, key=settings.database_key
            )
            database.update(repository.check_connectivity())
        except Exception as exc:
            if isinstance(exc, RepositoryError):
                detail = str(exc)
            else:
                detail = f"{type(exc).__name__}: {exc}"
            database.update({"connected": False, "detail": detail})

    models = model_status()
    return HealthResponse(
        status="ok",
        version="0.1.0",
        api="available",
        database=database,
        models=models,
    )
