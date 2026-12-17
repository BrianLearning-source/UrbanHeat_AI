"""Configuration for the UrbanHeat AI backend."""

from pathlib import Path

from pydantic import Field, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

BACKEND_DIR = Path(__file__).resolve().parent.parent
PACKAGE_DIR = (
    BACKEND_DIR / "UrbanHeat_AI_Fixed_Package" / "UrbanHeat_AI_Fixed_Package"
)


class Settings(BaseSettings):
    supabase_url: str = Field(default="")
    supabase_key: str = Field(default="")
    supabase_publishable_key: str = Field(default="")
    supabase_service_role_key: str = Field(default="")
    aqua_share_fallback: float | None = Field(default=None, ge=0.0, le=1.0)
    cors_allow_origins: str = Field(default="")
    notification_dispatch_secret: str = Field(default="")
    fcm_service_account_json: str = Field(default="")
    fcm_expected_project_id: str = Field(default="")
    active_dataset_version_id: str = Field(default="")
    allow_validated_dataset_fallback: bool = Field(default=False)
    notification_dispatch_lease_seconds: int = Field(default=120, ge=1)
    notification_dispatch_max_attempts: int = Field(default=5, ge=1)
    notification_dispatch_retry_delay_seconds: int = Field(default=60, ge=0)
    model_dir: Path = PACKAGE_DIR / "models"

    model_config = SettingsConfigDict(
        env_file=str(BACKEND_DIR / ".env"),
        env_file_encoding="utf-8",
        case_sensitive=False,
        extra="ignore",
    )

    @field_validator("model_dir")
    @classmethod
    def resolve_model_dir(cls, value: Path) -> Path:
        resolved = Path(value).resolve()
        if not resolved.is_dir():
            raise ValueError(f"Model directory does not exist: {resolved}")
        return resolved

    @property
    def database_key(self) -> str:
        return (
            self.supabase_service_role_key
            or self.supabase_key
            or self.supabase_publishable_key
        )

    @property
    def has_credentials(self) -> bool:
        return bool(self.supabase_url and self.database_key)

    @property
    def active_version_id(self) -> str:
        return self.active_dataset_version_id.strip()

    @property
    def allowed_origins(self) -> list[str]:
        return [
            origin.strip()
            for origin in self.cors_allow_origins.split(",")
            if origin.strip()
        ]


settings = Settings()
