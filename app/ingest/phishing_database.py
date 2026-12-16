from app.ingest.base import Source

_RAW = "https://raw.githubusercontent.com/Phishing-Database/Phishing.Database/master"

# Liste agrégée : moins fiable à elle seule (score de base plus bas).
SOURCE = Source(
    name="phishing_database",
    base_score=50,
    feeds=(
        (f"{_RAW}/phishing-domains-ACTIVE.txt", "domain"),
        (f"{_RAW}/phishing-links-ACTIVE.txt", "url"),
    ),
)
