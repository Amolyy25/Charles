# Sources de données : licences et conditions

> **À vérifier par toi avant toute distribution publique.** Ce tableau est écrit de mémoire : je n'ai pas
> pu relire les conditions en ligne. Les conditions peuvent avoir changé. Lis les pages officielles listées.

Charles est une app **gratuite, sans rémunération**. Cela aide pour les licences « non commerciales »,
mais vérifie quand même les clauses de redistribution : le snapshot binaire est une forme de
redistribution dérivée des listes (hashs tronqués, mais issus de leurs données).

| Source | Ce qu'on récupère | Licence / conditions (à confirmer) | Page à lire |
|---|---|---|---|
| **URLhaus** (abuse.ch) | Export `recent.csv` (30 derniers jours), URLs encore en ligne uniquement | Données publiées par abuse.ch sous CC0 (domaine public), à ma connaissance. **Depuis le 21/10/2026, une clé gratuite est obligatoire** (`ABUSECH_AUTH_KEY`, https://auth.abuse.ch/) ; les anciens exports sans clé répondent 410. Vérifie aussi leurs conditions d'usage de la clé. | https://urlhaus.abuse.ch/api/ et https://abuse.ch/ |
| **OpenPhish** (flux communautaire) | `feed.txt` : URLs de phishing | Flux communautaire gratuit pour usage **non commercial** ; la redistribution du flux est restreinte. C'est la source la plus sensible : vérifie qu'un snapshot de hashs distribué dans une app respecte ses conditions, sinon contacte-les ou retire cette source. | https://openphish.com/ (section Community / Terms) |
| **Phishing.Database** (GitHub) | `phishing-domains-ACTIVE.txt` et `phishing-links-ACTIVE.txt` | Dépôt open source, licence MIT à ma connaissance (vérifie le fichier LICENSE du dépôt). | https://github.com/Phishing-Database/Phishing.Database |
| **Tranco** (allowlist) | Top 10 000 domaines (`top-1m.csv.zip`) | Liste libre pour la recherche ; citation de l'article Tranco demandée. Sert uniquement à **exclure** des domaines, rien n'est redistribué. | https://tranco-list.eu/ |

## Points d'attention
- **Attribution :** prévois une mention des sources dans l'app (écran « À propos »).
- **Retirer une source :** supprime son module de `SOURCES` dans `app/ingest/runner.py`. Ses entrées expirent seules au bout de 30 jours. Pour un retrait immédiat, supprime les lignes de `entries` dont `sources` ne contient plus qu'elle puis régénère le snapshot (`docker compose exec ingest python -m app.ingest.runner`).
- **Faux positifs / responsabilité :** ces listes contiennent des erreurs. Garde le canal de signalement (`/v1/report`) et l'allowlist.
