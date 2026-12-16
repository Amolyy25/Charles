from functools import lru_cache
from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    domain: str = "localhost"
    data_dir: Path = Path("data")
    ingest_interval_seconds: int = 3600
    abusech_auth_key: str = ""  # optionnel : clé abuse.ch si URLhaus l'exige

    # API : limites par client (HMAC de l'IP, en mémoire uniquement).
    rate_limit_per_minute: int = 120
    report_limit_per_hour: int = 10
    snapshot_limit_per_hour: int = 30
    analyze_limit_per_hour: int = 60
    # Service interne de rendu des pages (Playwright). Vide = analyse sans ouvrir la page (résultat partiel).
    renderer_url: str = ""
    # À activer UNIQUEMENT derrière Caddy (le port de l'API ne doit pas être exposé).
    trust_proxy_headers: bool = False

    @property
    def db_path(self) -> Path:
        return self.data_dir / "charles.db"

    @property
    def snapshot_path(self) -> Path:
        return self.data_dir / "snapshot.bin"

    @property
    def reports_dir(self) -> Path:
        """Captures d'écran des signalements (supprimées avec leur signalement)."""
        return self.data_dir / "reports"


@lru_cache
def get_settings() -> Settings:
    return Settings()
