"""Marques souvent imitées (France en priorité) → domaines officiels (domaine enregistrable).

Clé = jeton cherché dans l'hôte ou la page. Un hôte qui contient la marque sans appartenir à un domaine
officiel est un signal fort d'usurpation (ex. `ameli-remboursement.info`)."""

BRANDS: dict[str, tuple[str, ...]] = {
    # Administrations et services publics
    "ameli": ("ameli.fr",),
    "impots": ("impots.gouv.fr", "gouv.fr"),
    "antai": ("antai.gouv.fr", "gouv.fr"),
    "franceconnect": ("franceconnect.gouv.fr", "gouv.fr"),
    "ants": ("ants.gouv.fr", "gouv.fr"),
    "caf": ("caf.fr",),
    "urssaf": ("urssaf.fr",),
    "francetravail": ("francetravail.fr",),
    "laposte": ("laposte.fr", "laposte.net", "labanquepostale.fr"),
    "colissimo": ("colissimo.fr", "laposte.fr"),
    "chronopost": ("chronopost.fr",),
    "mondialrelay": ("mondialrelay.fr", "mondialrelay.com"),
    "vinted": ("vinted.fr", "vinted.com"),
    "leboncoin": ("leboncoin.fr",),
    "doctolib": ("doctolib.fr",),
    "edf": ("edf.fr",),
    "engie": ("engie.fr", "engie.com"),
    "totalenergies": ("totalenergies.fr", "totalenergies.com"),
    "sncf": ("sncf.com", "sncf-connect.com", "sncf.fr"),
    "orange": ("orange.fr", "orange.com"),
    "sfr": ("sfr.fr",),
    "bouyguestelecom": ("bouyguestelecom.fr",),
    "freebox": ("free.fr", "freebox.fr"),
    # Banques
    "labanquepostale": ("labanquepostale.fr",),
    "creditagricole": ("credit-agricole.fr", "credit-agricole.com", "ca-paris.fr"),
    "credit-agricole": ("credit-agricole.fr", "credit-agricole.com"),
    "societegenerale": ("societegenerale.fr", "societegenerale.com"),
    "bnpparibas": ("mabanque.bnpparibas", "bnpparibas.com", "bnpparibas.fr"),
    "boursorama": ("boursorama.com", "boursobank.com"),
    "boursobank": ("boursobank.com", "boursorama.com"),
    "creditmutuel": ("creditmutuel.fr",),
    "caisse-epargne": ("caisse-epargne.fr",),
    "lcl": ("lcl.fr",),
    "revolut": ("revolut.com",),
    "paypal": ("paypal.com", "paypal.fr", "paypal.me"),
    "mastercard": ("mastercard.com", "mastercard.fr"),
    # Tech et commerce
    "apple": ("apple.com", "icloud.com", "apple.fr"),
    "icloud": ("icloud.com", "apple.com"),
    "microsoft": ("microsoft.com", "live.com", "office.com", "microsoftonline.com", "outlook.com"),
    "office365": ("office.com", "microsoft.com", "microsoftonline.com"),
    "outlook": ("outlook.com", "live.com", "microsoft.com"),
    "google": ("google.com", "google.fr", "gmail.com", "youtube.com"),
    "gmail": ("gmail.com", "google.com"),
    "amazon": ("amazon.fr", "amazon.com", "amazon.de", "amazon.co.uk", "amazon.es", "amazon.it"),
    "netflix": ("netflix.com",),
    "facebook": ("facebook.com", "fb.com", "meta.com"),
    "instagram": ("instagram.com",),
    "whatsapp": ("whatsapp.com", "whatsapp.net"),
    "dhl": ("dhl.com", "dhl.fr", "dhl.de"),
    "fedex": ("fedex.com",),
    "ups": ("ups.com",),
    "steam": ("steampowered.com", "steamcommunity.com"),
    "binance": ("binance.com",),
    "coinbase": ("coinbase.com",),
}

# Jetons trop courts ou trop communs pour être cherchés en sous-chaîne (seulement en libellé entier).
WHOLE_LABEL_ONLY = frozenset({"caf", "ants", "edf", "ups", "lcl", "sfr", "dhl", "orange", "apple", "steam"})
