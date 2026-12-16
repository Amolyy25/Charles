from app.ingest.base import Source

# Flux communautaire (une URL par ligne).
SOURCE = Source(
    name="openphish",
    base_score=70,
    feeds=(("https://openphish.com/feed.txt", "url"),),
)
