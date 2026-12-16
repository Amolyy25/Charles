from datetime import datetime

from sqlalchemy import (
    JSON,
    CheckConstraint,
    DateTime,
    Index,
    Integer,
    LargeBinary,
    String,
    UniqueConstraint,
)
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column


class Base(DeclarativeBase):
    pass


class Entry(Base):
    __tablename__ = "entries"
    __table_args__ = (
        UniqueConstraint("kind", "value_normalized"),
        Index("ix_entries_hash8", "hash8"),
        CheckConstraint("kind IN ('domain','url')"),
        CheckConstraint("verdict IN ('malicious','suspicious')"),
        CheckConstraint("score BETWEEN 0 AND 100"),
        CheckConstraint("length(hash8) = 8"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    kind: Mapped[str] = mapped_column(String(6))
    value_normalized: Mapped[str] = mapped_column(String)
    hash8: Mapped[bytes] = mapped_column(LargeBinary(8))
    verdict: Mapped[str] = mapped_column(String(10))
    score: Mapped[int] = mapped_column(Integer)
    sources: Mapped[list[str]] = mapped_column(JSON)
    first_seen: Mapped[datetime] = mapped_column(DateTime)
    last_seen: Mapped[datetime] = mapped_column(DateTime)
    expires_at: Mapped[datetime] = mapped_column(DateTime, index=True)


class Report(Base):
    """Signalement utilisateur. Aucune IP stockée, ni en clair ni hachée."""

    __tablename__ = "reports"
    __table_args__ = (CheckConstraint("status IN ('pending','reviewed')"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    url_hash: Mapped[bytes] = mapped_column(LargeBinary(8), index=True)
    created_at: Mapped[datetime] = mapped_column(DateTime)
    status: Mapped[str] = mapped_column(String(8), default="pending")
    comment: Mapped[str | None] = mapped_column(String(280), nullable=True)


class VisualReport(Base):
    """Signalement à revoir par un humain, envoyé depuis Safari quand Charle accompagne la personne.

    Adresse normalisée uniquement (sans paramètres ni fragment), capture d'écran facultative (fichier JPEG
    dans data/reports/), aucune IP. Supprimé au bout de VISUAL_REPORT_TTL par l'ingestion.
    """

    __tablename__ = "visual_reports"
    __table_args__ = (
        CheckConstraint("status IN ('pending','reviewed')"),
        CheckConstraint("claim IN ('dangerous','safe')"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    url: Mapped[str] = mapped_column(String(2048), index=True)
    # Ce que dit la personne : « dangereux » (Signaler ce site) ou « sûr » (fausse alerte à revoir).
    claim: Mapped[str] = mapped_column(String(9), default="dangerous")
    created_at: Mapped[datetime] = mapped_column(DateTime, index=True)
    status: Mapped[str] = mapped_column(String(8), default="pending")
    screenshot: Mapped[str | None] = mapped_column(String(64), nullable=True)
    comment: Mapped[str | None] = mapped_column(String(280), nullable=True)


class AllowlistDomain(Base):
    """Domaines (normalisés) à ne JAMAIS bloquer."""

    __tablename__ = "allowlist"

    domain: Mapped[str] = mapped_column(String, primary_key=True)


class SourceRun(Base):
    """Historique d'ingestion par source, pour le garde-fou « -80 % »."""

    __tablename__ = "source_runs"
    __table_args__ = (CheckConstraint("status IN ('ok','skipped')"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    source: Mapped[str] = mapped_column(String(32), index=True)
    run_at: Mapped[datetime] = mapped_column(DateTime)
    count: Mapped[int] = mapped_column(Integer)
    status: Mapped[str] = mapped_column(String(8))
