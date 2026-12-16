"""Signal = un constat expliqué + son poids dans le score de confiance (négatif = risque)."""

from dataclasses import dataclass
from typing import Literal

Severity = Literal["good", "info", "warning", "danger"]
Verdict = Literal["safe", "suspicious", "malicious"]

BASE_SCORE = 60          # point de départ d'un lien dont on ne sait rien
SAFE_FROM = 70           # ≥ 70 % : fiable
MALICIOUS_BELOW = 35     # < 35 % : dangereux ; entre les deux : prudence


@dataclass(frozen=True)
class Signal:
    id: str
    weight: int
    title: str
    detail: str

    @property
    def severity(self) -> Severity:
        if self.weight <= -30:
            return "danger"
        if self.weight < 0:
            return "warning"
        return "good" if self.weight > 0 else "info"


@dataclass(frozen=True)
class Analysis:
    score: int
    verdict: Verdict
    host: str
    final_url: str | None
    signals: list[Signal]
    partial: bool  # une vérification n'a pas pu aboutir (site injoignable, registre muet…)


# Un lien qui cache ou change sa destination n'est jamais « fiable » : les vrais services utilisent leur propre adresse.
NEVER_SAFE = {"shortener", "redirect_other_site"}


def score(signals: list[Signal], *, blocklisted: str | None, allowlisted: bool) -> tuple[int, Verdict]:
    """Score de confiance borné 0-100, puis garde-fous :
    - « dangereux » seulement avec un signal grave ou une liste de menaces ;
    - lien présent dans une liste de menaces → plafonné (5 % si malveillant, 30 % si suspect) ;
    - site très connu sans aucun signal grave → au moins 85 % ;
    - lien raccourci ou redirigé vers un autre site → au mieux « suspect »."""
    total = max(0, min(100, BASE_SCORE + sum(s.weight for s in signals)))
    if blocklisted == "malicious":
        return min(total, 5), "malicious"
    if blocklisted == "suspicious":
        total = min(total, 30)
    elif allowlisted and not any(s.severity == "danger" for s in signals):
        total = max(total, 85)
    if any(s.id in NEVER_SAFE for s in signals):
        total = min(total, SAFE_FROM - 1)
    # « Dangereux » exige une preuve forte (liste ou signal grave) : une accumulation de petits défauts reste « prudence ».
    if total < MALICIOUS_BELOW and (blocklisted or any(s.severity == "danger" for s in signals)):
        return total, "malicious"
    if total < MALICIOUS_BELOW:
        return total, "suspicious"
    return total, "safe" if total >= SAFE_FROM else "suspicious"
