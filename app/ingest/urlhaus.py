import csv
import io

from app.ingest.base import Source


def parse_csv(raw: bytes) -> list[str]:
    """Export CSV URLhaus : on garde les URLs encore en ligne.
    Tolérant à l'ordre des colonnes : l'URL est le premier champ http(s)://, le statut le champ online/offline."""
    text = raw.decode("utf-8", errors="replace")
    rows = csv.reader(ln for ln in text.splitlines() if ln.strip() and not ln.startswith("#"))
    urls = []
    for row in rows:
        fields = [f.strip() for f in row]
        url = next((f for f in fields if f.lower().startswith(("http://", "https://"))), None)
        if url and "offline" not in fields:
            urls.append(url)
    return urls


# URLs de malware ajoutées ces 30 derniers jours. Clé abuse.ch GRATUITE obligatoire (ABUSECH_AUTH_KEY),
# à créer sur https://auth.abuse.ch/ . URL d'export : voir https://urlhaus.abuse.ch/api/ (section Database dumps).
SOURCE = Source(
    name="urlhaus",
    base_score=70,
    feeds=(("https://urlhaus-api.abuse.ch/v2/files/exports/{key}/recent.csv", "url"),),
    needs_key=True,
    parse=parse_csv,
)
