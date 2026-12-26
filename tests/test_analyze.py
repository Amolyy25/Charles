"""Analyse approfondie : signaux, score, moteur (réseau simulé) et route /v1/analyze. Aucun accès réseau."""

import asyncio
import base64
import socket
import time
from datetime import UTC, datetime, timedelta

import pytest

from app.analyze import engine as engine_mod
from app.analyze import guard_proxy, lexical, net
from app.analyze.engine import Engine, Page
from app.analyze.signals import SAFE_FROM, Analysis, Signal, score
from app.api.v1 import lookup_lists
from app.models import AllowlistDomain
from tests.test_api import Env, _entry


def ids(url):
    return {s.id for s in lexical.signals(lexical.parse(url))}


# --- lexical -----------------------------------------------------------------


@pytest.mark.parametrize("url, expected", [
    ("http://example.com", {"http"}),
    ("https://example.com", set()),
    ("example.com", set()),  # sans schéma : on suppose https, pas de pénalité
    ("http://192.168.1.10/admin", {"http", "ip_host"}),
    ("https://user@evil.example", {"userinfo"}),
    ("https://ameli-remboursement.info/mon-compte", {"brand_in_host", "bait_words"}),
    ("https://paypa1.com", {"typosquat"}),
    ("https://arnazon.fr", {"typosquat"}),
    ("https://xn--pypal-4ve.com", {"idn", "brand_in_host"}),  # « pаypal » avec un « а » cyrillique
    ("https://bit.ly/abc", {"shortener"}),
    ("https://colis-suivi.top/livraison", {"risky_tld", "bait_words"}),
])
def test_lexical_signals(url, expected):
    assert ids(url) == expected


@pytest.mark.parametrize("url", [
    "https://www.ameli.fr/assure", "https://impots.gouv.fr", "https://mabanque.bnpparibas",
    "https://www.paypal.com/signin", "https://compte.laposte.fr", "https://lemonde.fr",
])
def test_official_sites_have_no_impersonation_signal(url):
    assert not ids(url) & {"brand_in_host", "typosquat"}


@pytest.mark.parametrize("raw", ["ftp://example.com", "javascript:alert(1)", "https://", "https://example.com:22"])
def test_parse_rejects(raw):
    with pytest.raises(lexical.BadURL):
        lexical.parse(raw)


@pytest.mark.parametrize("url", [
    "https://amelie-boutique.fr", "https://outlookindia.com", "https://amazonia.fr",
    "https://stream.fr", "https://angie.com", "https://www.sncf-connect.com",
])
def test_no_brand_false_positives(url):
    assert not ids(url) & {"brand_in_host", "typosquat"}


@pytest.mark.parametrize("url", [
    "https://paypal-secure.com", "https://ameliremboursement.info", "https://amazon24.shop",
    "https://credit-agricole-alerte.com", "https://secure-paypal-login.xyz",
])
def test_brand_glued_to_bait_word_is_caught(url):
    assert "brand_in_host" in ids(url)


def test_ipv6_literal_and_port():
    p = lexical.parse("https://[2606:4700::1111]:8443/x")
    assert p.host == "[2606:4700::1111]" and p.is_ip and p.port == 8443
    assert "ip_host" in ids("https://[2606:4700::1111]/")
    assert lexical.parse("https://example.com/").port is None


def test_parse_host_safe():
    assert lexical.parse_host_safe("https://www.Example.com/x") == "example.com"
    assert lexical.parse_host_safe("/relative") is None
    assert lexical.parse_host_safe("javascript:void(0)") is None


# --- score -------------------------------------------------------------------


def S(weight, id="x"):
    return Signal(id, weight, "t", "d")


def test_score_thresholds():
    assert score([], blocklisted=None, allowlisted=False) == (60, "suspicious")
    assert score([S(15)], blocklisted=None, allowlisted=False) == (75, "safe")
    assert score([S(-25)], blocklisted=None, allowlisted=False) == (35, "suspicious")  # http seul : prudence


def test_small_flaws_never_make_malicious_alone():
    total, verdict = score([S(-10)] * 4, blocklisted=None, allowlisted=False)
    assert total == 20 and verdict == "suspicious"
    assert score([S(-40)], blocklisted=None, allowlisted=False)[1] == "malicious"


def test_blocklist_caps_and_allowlist_floors():
    assert score([S(40)], blocklisted="malicious", allowlisted=True) == (5, "malicious")
    assert score([S(40)], blocklisted="suspicious", allowlisted=False)[0] == 30
    assert score([S(-20)], blocklisted=None, allowlisted=True) == (85, "safe")
    # Site connu mais signal grave (ex. page d'hameçonnage hébergée) : pas de plancher.
    assert score([S(-45)], blocklisted=None, allowlisted=True)[1] == "malicious"


# --- moteur (réseau simulé) --------------------------------------------------


class FakeRDAP:
    def __init__(self, ages):
        self.ages = ages

    async def created(self, domain):
        days = self.ages.get(domain)
        return None if days is None else datetime.now(UTC) - timedelta(days=days)


def make_engine(monkeypatch, *, pages=None, ages=None, tls=True, dns=None, lists=(None, False)):
    async def resolve(host):
        if dns and host in dns:
            raise dns[host]
        return ["93.184.216.34"]

    async def tls_info(host, ip, port=443):
        tls_info.ports.append(port)
        return net.TLSInfo(valid=tls, error=None if tls else "certificate has expired", issuer="Test CA")
    tls_info.ports = []

    async def fake_lists(hosts, urls, final_host):
        fake_lists.calls.append((hosts, urls, final_host))
        return lists
    fake_lists.calls = []

    monkeypatch.setattr(net, "resolve", resolve)
    monkeypatch.setattr(net, "tls_info", tls_info)
    e = Engine(client=None, renderer_url="http://renderer", lists=fake_lists)
    e.rdap = FakeRDAP(ages or {})

    async def render(url, on_landing=None, known=False):
        return (pages or {}).get(url, Page(ok=True, final_url=url))
    e.render = render
    e.lists_calls = fake_lists.calls
    e.tls_ports = tls_info.ports
    return e


def run(e, url):
    return asyncio.run(e.analyze(url))


def test_engine_http_site_is_flagged(monkeypatch):
    a = run(make_engine(monkeypatch, ages={"example.com": 4000}), "http://example.com")
    assert a.verdict == "suspicious"
    assert {s.id for s in a.signals} >= {"http", "old_domain"}


def test_engine_fresh_phishing_page(monkeypatch):
    page = Page(ok=True, final_url="https://secure-verif.top/login", title="PayPal - Connexion",
                has_password=True, form_actions=("https://collect.example/steal",))
    e = make_engine(monkeypatch, pages={"https://secure-verif.top/login": page}, ages={"secure-verif.top": 3})
    a = run(e, "https://secure-verif.top/login")
    got = {s.id for s in a.signals}
    assert {"young_domain", "asks_password", "impersonation", "form_elsewhere", "risky_tld"} <= got
    assert a.verdict == "malicious" and a.score == 0


def test_engine_follows_redirect_to_other_site(monkeypatch):
    page = Page(ok=True, final_url="https://arnazon.fr/compte", redirects=("https://arnazon.fr/compte",))
    e = make_engine(monkeypatch, pages={"https://bit.ly/x": page}, ages={"bit.ly": 6000, "arnazon.fr": 10})
    a = run(e, "https://bit.ly/x")
    got = {s.id for s in a.signals}
    assert {"shortener", "redirect_other_site", "typosquat", "young_domain"} <= got
    assert "old_domain" not in got  # l'âge de bit.ly ne doit pas rassurer sur la destination
    assert a.final_url == "https://arnazon.fr/compte" and a.verdict == "malicious"
    hosts, urls, final_host = e.lists_calls[-1]
    assert "arnazon.fr" in hosts and final_host == "arnazon.fr"


def test_engine_http_upgraded_to_https(monkeypatch):
    page = Page(ok=True, final_url="https://example.com/")
    a = run(make_engine(monkeypatch, pages={"http://example.com": page}), "http://example.com")
    got = {s.id for s in a.signals}
    assert "http_upgraded" in got and "http" not in got and "tls_ok" in got


def test_engine_invalid_certificate(monkeypatch):
    a = run(make_engine(monkeypatch, tls=False), "https://example.com")
    assert any(s.id == "tls_invalid" and s.severity == "danger" for s in a.signals)


def test_engine_nonexistent_domain(monkeypatch):
    a = run(make_engine(monkeypatch, dns={"nope.example": net.NoSuchDomain("x")}), "https://nope.example")
    assert [s.id for s in a.signals] == ["no_dns"] and a.verdict == "malicious"


def test_engine_transient_dns_failure_is_not_a_verdict(monkeypatch):
    a = run(make_engine(monkeypatch, dns={"example.com": net.DNSUnavailable("x")}), "https://example.com")
    assert [s.id for s in a.signals] == ["dns_unavailable"] and a.partial
    assert a.verdict == "suspicious" and a.score == 60  # aucune pénalité : on ne sait pas


def test_engine_failed_destination_check_drops_start_host_signals(monkeypatch):
    page = Page(ok=True, final_url="https://dest.example/", redirects=("https://dest.example/",))
    e = make_engine(monkeypatch, pages={"https://bit.ly/x": page}, ages={"bit.ly": 6000},
                    dns={"dest.example": net.DNSUnavailable("x")})
    real = net.resolve
    calls = []

    async def resolve(host):
        calls.append(host)
        return await real(host) if host == "dest.example" else ["93.184.216.34"]
    monkeypatch.setattr(net, "resolve", resolve)
    a = run(e, "https://bit.ly/x")
    got = {s.id for s in a.signals}
    assert "destination_unchecked" in got and "old_domain" not in got and "tls_ok" not in got and a.partial


def test_redirect_reminds_that_official_sites_use_their_own_domain(monkeypatch):
    page = Page(ok=True, final_url="https://colis-suivi.example/", redirects=("https://colis-suivi.example/",))
    a = run(make_engine(monkeypatch, pages={"https://bit.ly/x": page}), "https://bit.ly/x")
    by_id = {s.id: s for s in a.signals}
    assert lexical.OWN_DOMAIN_TIP in by_id["redirect_other_site"].detail
    assert lexical.OWN_DOMAIN_TIP in by_id["shortener"].detail


def test_redirect_to_official_site_says_so(monkeypatch):
    page = Page(ok=True, final_url="https://www.laposte.fr/", redirects=("https://www.laposte.fr/",))
    a = run(make_engine(monkeypatch, pages={"https://bit.ly/x": page}), "https://bit.ly/x")
    detail = next(s.detail for s in a.signals if s.id == "redirect_official")
    assert "vrai site de « laposte »" in detail and lexical.OWN_DOMAIN_TIP not in detail
    assert a.verdict == "suspicious"  # reste un lien raccourci


def test_short_link_or_redirect_is_never_safe():
    tip = [Signal("shortener", -10, "t", "d"), Signal("old_domain", 15, "t", "d"), Signal("tls_ok", 5, "t", "d")]
    assert score(tip, blocklisted=None, allowlisted=True) == (SAFE_FROM - 1, "suspicious")
    moved = [Signal("redirect_other_site", -10, "t", "d"), Signal("old_domain", 40, "t", "d")]
    assert score(moved, blocklisted=None, allowlisted=False) == (SAFE_FROM - 1, "suspicious")
    assert score([Signal("redirect_official", 0, "t", "d"), Signal("old_domain", 15, "t", "d")],
                 blocklisted=None, allowlisted=False)[1] == "safe"


def test_engine_tls_uses_url_port(monkeypatch):
    e = make_engine(monkeypatch)
    run(e, "https://example.com:8443/login")
    assert e.tls_ports == [8443]


def test_old_lookalike_without_other_clue_is_only_a_warning(monkeypatch):
    a = run(make_engine(monkeypatch, ages={"finance.fr": 6000}), "https://finance.fr")
    sig = next(s for s in a.signals if s.id == "typosquat")
    assert sig.severity == "warning" and a.verdict == "safe"


def test_young_lookalike_stays_dangerous(monkeypatch):
    a = run(make_engine(monkeypatch, ages={"arnazon.fr": 5}), "https://arnazon.fr")
    assert any(s.id == "typosquat" and s.severity == "danger" for s in a.signals) and a.verdict == "malicious"


def test_engine_private_address_refused(monkeypatch):
    e = make_engine(monkeypatch, dns={"intranet.example": net.UnsafeTarget("x")})
    with pytest.raises(net.UnsafeTarget):
        run(e, "https://intranet.example")


def test_engine_unreachable_page_is_partial_not_penalised(monkeypatch):
    e = make_engine(monkeypatch, pages={"https://example.com": Page(ok=False, error="timeout")})
    a = run(e, "https://example.com")
    assert a.partial and any(s.id == "unreachable" and s.weight == 0 for s in a.signals)


def test_engine_blocklisted(monkeypatch):
    a = run(make_engine(monkeypatch, lists=("malicious", False), ages={"example.com": 9000}), "https://example.com")
    assert a.verdict == "malicious" and a.score <= 5 and a.signals[0].id == "blocklist"


TARGET = base64.b64encode(b"jean.dupont@example.com").decode()  # email fictif
STORED = "https://objectstorage.us-ashburn-1.oraclecloud.com/n/abc123/b/bucket-20261130-1539/o/Eindex.html"


@pytest.mark.parametrize("url, expected", [
    (STORED + "#" + TARGET, {"storage_page", "hidden_email"}),
    ("https://example.org/connexion#jean.dupont@example.com", {"hidden_email"}),
    ("https://news.example.org/u?e=" + TARGET, {"hidden_email"}),
    ("https://example.org/desinscription?email=jean.dupont@example.com", set()),  # en clair, non caché
    ("https://storage.googleapis.com/mon-seau/rapport.pdf", {"storage_file"}),
    ("https://storage.googleapis.com/", set()),
    ("https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PLx0sYbCqOb8TBPRdmBHs5Iftvv9TPboYG", set()),
])
def test_storage_and_hidden_email(url, expected):
    assert ids(url) == expected


def test_hidden_email_weights():
    sig = {s.id: s.weight for s in lexical.signals(lexical.parse(STORED + "#" + TARGET))}
    assert sig["hidden_email"] <= -30 and sig["storage_page"] <= -30  # signaux graves : « dangereux » possible
    assert next(s for s in lexical.signals(lexical.parse("https://x.example/u?e=" + TARGET))).weight > -30


def test_engine_storage_page_ignores_host_reputation(monkeypatch):
    """Le faux webmail chez Oracle : âge, cadenas et « site très connu » sont ceux d'Oracle, pas de l'arnaqueur."""
    url = STORED + "#" + TARGET
    page = Page(ok=True, final_url=url, title="Connexion", has_password=True)
    e = make_engine(monkeypatch, pages={url: page}, ages={"oraclecloud.com": 5000}, lists=(None, True))
    a = run(e, url)
    got = {s.id for s in a.signals}
    assert not got & {"old_domain", "tls_ok", "allowlist"}
    assert {"storage_page", "hidden_email", "asks_password"} <= got
    assert a.verdict == "malicious"


def test_engine_allowlisted(monkeypatch):
    a = run(make_engine(monkeypatch, lists=(None, True)), "https://accounts.example.com/signin?verify=1")
    assert a.verdict == "safe" and a.score >= 85 and a.signals[0].id == "allowlist"


# --- vitesse : réponse immédiate, partage, mémoire récente --------------------


def counting_render(e, page=None):
    calls = []

    async def render(url, on_landing=None, known=False):
        calls.append(url)
        await asyncio.sleep(0.01)
        return page or Page(ok=True, final_url=url)
    e.render = render
    return calls


def test_known_malicious_link_is_answered_without_network(monkeypatch):
    e = make_engine(monkeypatch, lists=("malicious", False), dns={"evil.example": AssertionError("network used")})
    calls = counting_render(e)
    a = run(e, "https://evil.example/login")
    assert a.verdict == "malicious" and not a.partial and calls == []


def test_destination_is_checked_before_the_render_ends(monkeypatch):
    e = make_engine(monkeypatch, ages={"dest.example": 10})
    order = []
    real = e.host_checks

    async def host_checks(p, ips):
        order.append(p.host)
        return await real(p, ips)
    e.host_checks = host_checks

    async def render(url, on_landing, known):
        on_landing("https://dest.example/")
        await asyncio.sleep(0.02)
        order.append("rendered")
        return Page(ok=True, final_url="https://dest.example/", redirects=("https://dest.example/",))
    e.render = render
    a = run(e, "https://bit.ly/x")
    assert order == ["bit.ly", "dest.example", "rendered"]
    assert "young_domain" in {s.id for s in a.signals}


def test_late_redirect_wins_over_the_landing_page(monkeypatch):
    """La page d'arrivée n'est qu'une avance : si elle redirige ensuite, c'est le site final qui est jugé."""
    e = make_engine(monkeypatch, ages={"decoy.example": 9000, "trap.example": 2})

    async def render(url, on_landing, known):
        on_landing("https://decoy.example/")
        return Page(ok=True, final_url="https://trap.example/", redirects=("https://trap.example/",))
    e.render = render
    got = {s.id for s in run(e, "https://bit.ly/x").signals}
    assert "young_domain" in got and "old_domain" not in got


def test_same_link_at_the_same_time_is_analysed_once(monkeypatch):
    e = make_engine(monkeypatch)
    calls = counting_render(e)

    async def scenario():
        first = asyncio.create_task(e.analyze("https://example.com/?id=1"))
        others = [asyncio.create_task(e.analyze("https://example.com/?id=1")) for _ in range(4)]
        await asyncio.sleep(0.002)
        first.cancel()  # celui qui a lancé le travail abandonne : les autres ont quand même leur réponse
        return await asyncio.gather(*others)
    assert len(asyncio.run(scenario())) == 4 and len(calls) == 1


def test_recent_result_is_reused_then_forgotten(monkeypatch):
    now = [0.0]
    e = make_engine(monkeypatch, ages={"example.com": 900})
    e._recent.clock = lambda: now[0]
    calls = counting_render(e)
    run(e, "https://example.com/a")
    run(e, "https://example.com/a")
    assert len(calls) == 1
    now[0] = engine_mod.RECENT_TTL_S
    run(e, "https://example.com/a")
    assert len(calls) == 2


@pytest.mark.parametrize("url, final", [
    ("https://example.com/?token=x", None), ("https://example.com/#x", None), ("https://u@example.com/", None),
    ("https://example.com/jean.dupont@example.com", None), ("https://example.com/reset/9f8e7d6c5b4a", None),
    ("https://example.com/u/amVhbi5kdXBvbnRAZXhhbXBsZS5jb20=", None), ("https://example.com/dossier/123456", None),
    ("https://example.com/i/3f2b8c1e-5d4a-4f6b-9c7d-1a2b3c4d5e6f", None),
    ("https://example.com/a", "https://example.com/?session=x"),
])
def test_links_that_may_hold_personal_data_are_never_kept(monkeypatch, url, final):
    e = make_engine(monkeypatch, ages={"example.com": 900})
    counting_render(e, Page(ok=True, final_url=final or url))
    run(e, url)
    assert not e._recent._items


def test_recent_result_is_erased_without_any_new_request(monkeypatch):
    monkeypatch.setattr(engine_mod, "RECENT_TTL_S", 0.05)
    e = make_engine(monkeypatch, ages={"example.com": 900})

    async def scenario():
        await e.analyze("https://example.com/a")
        kept = len(e._recent._items)
        await asyncio.sleep(0.1)
        return kept, len(e._recent._items)
    assert asyncio.run(scenario()) == (1, 0)


def test_newly_listed_destination_beats_the_recent_result(monkeypatch):
    e = make_engine(monkeypatch, ages={"trap.example": 900})
    calls = counting_render(e, Page(ok=True, final_url="https://trap.example/", redirects=("https://trap.example/",)))
    assert run(e, "https://bit.ly/x").verdict != "malicious"

    async def lists(hosts, urls, final_host):
        return ("malicious" if "trap.example" in hosts else None), False
    e.lists = lists
    assert run(e, "https://bit.ly/x").verdict == "malicious" and len(calls) == 2


def test_certificate_is_checked_on_the_final_host(monkeypatch):
    e = make_engine(monkeypatch)

    async def tls_info(host, ip, port=443):
        return net.TLSInfo(valid=host != "b.evil.example", error="expired")
    monkeypatch.setattr(net, "tls_info", tls_info)

    async def render(url, on_landing, known):
        on_landing("https://a.evil.example/")
        return Page(ok=True, final_url="https://b.evil.example/", redirects=("https://b.evil.example/",))
    e.render = render
    got = {s.id for s in run(e, "https://bit.ly/x").signals}
    assert "tls_invalid" in got and "tls_ok" not in got


@pytest.mark.parametrize("url, expected", [("https://www.google.com/", True), ("https://sites.google.com/view/x", False)])
def test_only_the_known_host_itself_is_rendered_faster(monkeypatch, url, expected):
    e = make_engine(monkeypatch, lists=(None, True))
    seen = []

    async def render(url, on_landing, known):
        seen.append(known)
        return Page(ok=True, final_url=url)
    e.render = render
    run(e, url)
    assert seen == [expected]


def test_preview_of_a_short_link_never_reassures(monkeypatch):
    e = make_engine(monkeypatch, ages={"bit.ly": 6000}, lists=(None, True))
    _, signals = asyncio.run(e.preview("https://bit.ly/x"))
    assert [s.id for s in signals] == ["shortener"] and "Je suis allé voir" not in signals[0].detail


def test_partial_result_is_not_kept(monkeypatch):
    e = make_engine(monkeypatch, ages={"example.com": 900})
    counting_render(e, Page(ok=False, error="timeout"))
    run(e, "https://example.com/")
    assert not e._recent._items


def test_newly_listed_link_beats_the_recent_result(monkeypatch):
    e = make_engine(monkeypatch, ages={"example.com": 9000})
    assert run(e, "https://example.com/").verdict == "safe"

    async def listed(*a):
        return "malicious", False
    e.lists = listed
    assert run(e, "https://example.com/").verdict == "malicious"


def test_preview_gives_first_clues_without_opening_the_page(monkeypatch):
    e = make_engine(monkeypatch, ages={"arnazon.fr": 5})
    calls = counting_render(e)
    host, signals = asyncio.run(e.preview("https://arnazon.fr/compte"))
    assert host == "arnazon.fr" and {"typosquat", "young_domain", "tls_ok"} <= {s.id for s in signals}
    assert calls == []


def render_with(monkeypatch, body):
    import httpx
    seen, landed = [], []

    def handler(request):
        seen.append(request.content)
        return httpx.Response(200, content=body)

    async def scenario():
        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as c:
            return await Engine(c, "http://renderer", None).render("https://a.example", landed.append, True)
    return asyncio.run(scenario()), landed, seen


def test_render_reads_landing_then_result(monkeypatch):
    page, landed, seen = render_with(
        monkeypatch, b'{"landed": "https://b.example/"}\n{"ok": true, "finalUrl": "https://c.example/"}\n')
    assert page.final_url == "https://c.example/" and landed == ["https://b.example/"] and b'"known":true' in seen[0]


@pytest.mark.parametrize("separator", ["\u2028", "\u2029", "\x85"])
def test_page_text_cannot_break_the_answer(monkeypatch, separator):
    body = '{"ok": true, "text": "a%sb", "hasPassword": true}\n' % separator
    page, _, _ = render_with(monkeypatch, body.encode())
    assert page.has_password and page.text == f"a{separator}b"


@pytest.mark.parametrize("body", [b"", b'{"landed": "https://b.example/"}\n', b"oops"])
def test_interrupted_render_is_unavailable(monkeypatch, body):
    assert render_with(monkeypatch, body)[0] is None


# --- marque citée ou imitée ---------------------------------------------------


@pytest.mark.parametrize("title, text, expected", [
    ("Sign in to GitHub", "Username Password or Continue with Google Continue with Apple", None),
    ("Connexion", "S’identifier avec Apple, Google ou Facebook", None),
    ("Connexion", "Page protégée par Google reCAPTCHA pour vérifier. Disponible sur Google Play", None),
    ("Connexion", "protected by reCAPTCHA and the Google Privacy Policy", None),
    ("PayPal", "Continue with Google", "paypal"),
    ("Paiement", "Payer avec PayPal", "paypal"),
    ("Connexion", "Connectez-vous avec votre compte Microsoft", "microsoft"),
    ("Sign in - Google Accounts", "Sign in with Google", "google"),
])
def test_brand_mentioned_or_impersonated(title, text, expected):
    assert engine_mod._brand_on_page(Page(ok=True, title=title, text=text)) == expected


def test_other_account_login_is_a_weak_clue_outside_known_sites():
    page = Page(ok=True, title="Connexion", text="Continuer avec Google", has_password=True)
    site = lexical.parse("https://petit-site.example/")
    assert {s.id: s.weight for s in engine_mod.page_signals(page, site, False)}["other_account"] == -10
    assert {s.id for s in engine_mod.page_signals(page, site, True)} == {"asks_password"}


# --- DNS ---------------------------------------------------------------------


def test_resolve_distinguishes_missing_from_transient(monkeypatch):
    def fail(code):
        def getaddrinfo(*a, **k):
            raise socket.gaierror(code, "x")
        return getaddrinfo
    monkeypatch.setattr(socket, "getaddrinfo", fail(socket.EAI_NONAME))
    with pytest.raises(net.NoSuchDomain):
        asyncio.run(net.resolve("nope.example"))
    monkeypatch.setattr(socket, "getaddrinfo", fail(socket.EAI_AGAIN))
    with pytest.raises(net.DNSUnavailable):
        asyncio.run(net.resolve("busy.example"))


def test_resolve_timeout_is_transient(monkeypatch):
    monkeypatch.setattr(net, "DNS_TIMEOUT", 0.05)
    monkeypatch.setattr(socket, "getaddrinfo", lambda *a, **k: time.sleep(0.3) or [])
    with pytest.raises(net.DNSUnavailable):
        asyncio.run(net.resolve("slow.example"))


# --- mandataire anti-SSRF du navigateur ----------------------------------------


async def _through_proxy(request: bytes) -> bytes:
    proxy = guard_proxy.GuardProxy()
    await proxy.start()
    try:
        reader, writer = await asyncio.open_connection("127.0.0.1", proxy.port)
        writer.write(request)
        await writer.drain()
        data = await asyncio.wait_for(reader.read(65536), 5)
        writer.close()
        return data
    finally:
        await proxy.close()


@pytest.mark.parametrize("request_bytes", [
    b"CONNECT 127.0.0.1:443 HTTP/1.1\r\nHost: 127.0.0.1:443\r\n\r\n",
    b"CONNECT [::1]:443 HTTP/1.1\r\n\r\n",
    b"GET http://169.254.169.254/latest/meta-data/ HTTP/1.1\r\nHost: 169.254.169.254\r\n\r\n",
    b"GET http://10.0.0.1/ HTTP/1.1\r\n\r\n",
    b"CONNECT 93.184.216.34:22 HTTP/1.1\r\n\r\n",   # IP publique mais port non web
])
def test_proxy_refuses_private_targets_and_odd_ports(request_bytes):
    assert asyncio.run(_through_proxy(request_bytes)).startswith(b"HTTP/1.1 403")


def test_proxy_pins_the_checked_ip(monkeypatch):
    """La connexion part vers l'IP renvoyée par la vérification, pas vers une nouvelle résolution."""
    async def scenario():
        async def origin(reader, writer):
            head = await reader.readuntil(b"\r\n\r\n")
            body = b"ok:" + head.split(b"\r\n")[0]
            writer.write(b"HTTP/1.1 200 OK\r\nContent-Length: %d\r\n\r\n%s" % (len(body), body))
            await writer.drain()
            writer.close()
        server = await asyncio.start_server(origin, "127.0.0.1", 0)
        port = server.sockets[0].getsockname()[1]
        monkeypatch.setattr(guard_proxy, "PROXY_PORTS", {port})
        seen = []

        async def resolve(host):
            seen.append(host)
            return ["127.0.0.1"]  # la garde a « validé » cette IP
        monkeypatch.setattr(net, "resolve", resolve)
        try:
            return await _through_proxy(f"GET http://site.example:{port}/a?b=1 HTTP/1.1\r\nHost: site.example\r\n"
                                        f"Proxy-Connection: keep-alive\r\n\r\n".encode()), seen
        finally:
            server.close()
    data, seen = asyncio.run(scenario())
    assert seen == ["site.example"]
    assert data.startswith(b"HTTP/1.1 200") and b"ok:GET /a?b=1 HTTP/1.1" in data


def test_age_signals():
    now = datetime.now(UTC)
    assert engine_mod.age_signals("d", now - timedelta(days=2))[0].id == "young_domain"
    assert engine_mod.age_signals("d", now - timedelta(days=90))[0].id == "recent_domain"
    assert engine_mod.age_signals("d", now - timedelta(days=400)) == []
    assert engine_mod.age_signals("d", now - timedelta(days=3000))[0].weight == 15
    assert engine_mod.age_signals("d", None) == []


# --- listes (base réelle) ----------------------------------------------------


def test_lookup_lists(tmp_path):
    env = Env(tmp_path)
    env.seed(_entry("domain", "evil.example", 70), _entry("url", "shady.example/login", 50, "suspicious"))
    with env.factory() as s:
        s.add_all([AllowlistDomain(domain="lemonde.fr"), AllowlistDomain(domain="github.io")])
        s.commit()
    f = env.factory
    assert lookup_lists(f, ["evil.example"], [], "x.example") == ("malicious", False)
    assert lookup_lists(f, ["ok.example"], ["https://www.shady.example/login/?a=1"], "x.example") == ("suspicious", False)
    assert lookup_lists(f, ["ok.example"], ["not a url ::"], "www.lemonde.fr") == (None, True)
    assert lookup_lists(f, [], [], "evil.github.io") == (None, False)  # hébergeur partagé : pas d'héritage


# --- route /v1/analyze --------------------------------------------------------


class StubEngine:
    def __init__(self, result=None, exc=None):
        self.result, self.exc, self.seen = result, exc, []

    async def analyze(self, url):
        self.seen.append(url)
        if self.exc:
            raise self.exc
        return self.result

    async def preview(self, url):
        if self.exc:
            raise self.exc
        return "example.com", self.result.signals


def client_with(tmp_path, engine, **overrides):
    from fastapi.testclient import TestClient
    from app.config import Settings
    from app.main import create_app
    settings = Settings(_env_file=None, data_dir=tmp_path, **overrides)
    return TestClient(create_app(settings, engine=engine))


def test_analyze_route(tmp_path):
    result = Analysis(42, "suspicious", "example.com", None,
                      [Signal("tls_ok", 5, "ok", "d"), Signal("http", -25, "http", "d")], partial=False)
    eng = StubEngine(result)
    r = client_with(tmp_path, eng).post("/v1/analyze", json={"url": "  http://example.com  "})
    assert r.status_code == 200 and r.headers["cache-control"] == "no-store"
    body = r.json()
    assert body["score"] == 42 and body["verdict"] == "suspicious" and body["finalUrl"] is None
    assert [s["id"] for s in body["signals"]] == ["http", "tls_ok"]  # le plus grave d'abord
    assert body["signals"][0] == {"id": "http", "severity": "warning", "impact": -25, "title": "http", "detail": "d"}
    assert eng.seen == ["http://example.com"]


@pytest.mark.parametrize("exc, detail", [(lexical.BadURL("x"), "invalid url"), (net.UnsafeTarget("x"), "private address")])
def test_analyze_route_errors(tmp_path, exc, detail):
    r = client_with(tmp_path, StubEngine(exc=exc)).post("/v1/analyze", json={"url": "x"})
    assert r.status_code == 422 and r.json()["detail"] == detail


@pytest.mark.parametrize("payload", [{}, {"url": ""}, {"url": "a" * 2049}, {"url": 3}, {"url": "x", "extra": 1}])
def test_analyze_route_validation(tmp_path, payload):
    assert client_with(tmp_path, StubEngine()).post("/v1/analyze", json=payload).status_code == 422


def test_preview_route(tmp_path):
    result = Analysis(42, "suspicious", "example.com", None,
                      [Signal("tls_ok", 5, "ok", "d"), Signal("http", -25, "http", "d")], partial=False)
    c = client_with(tmp_path, StubEngine(result), analyze_limit_per_hour=1)
    r = c.post("/v1/analyze/preview", json={"url": "http://example.com"})
    assert r.status_code == 200 and r.headers["cache-control"] == "no-store"
    assert set(r.json()) == {"host", "signals"} and [s["id"] for s in r.json()["signals"]] == ["http", "tls_ok"]
    assert c.post("/v1/analyze", json={"url": "http://example.com"}).status_code == 200  # quota séparé
    assert c.post("/v1/analyze/preview", json={"url": "http://example.com"}).status_code == 429


@pytest.mark.parametrize("exc", [lexical.BadURL("x"), net.UnsafeTarget("x")])
def test_preview_route_errors(tmp_path, exc):
    c = client_with(tmp_path, StubEngine(exc=exc))
    assert c.post("/v1/analyze/preview", json={"url": "x"}).status_code == 422


def test_analyze_route_times_out(tmp_path, monkeypatch):
    from app.api import v1
    monkeypatch.setattr(v1, "ANALYZE_BUDGET_S", 0.05)

    class Slow:
        async def analyze(self, url):
            await asyncio.sleep(1)
    r = client_with(tmp_path, Slow()).post("/v1/analyze", json={"url": "example.com"})
    assert r.status_code == 504


def test_analyze_rate_limited(tmp_path):
    result = Analysis(80, "safe", "example.com", None, [], partial=False)
    c = client_with(tmp_path, StubEngine(result), analyze_limit_per_hour=2)
    assert [c.post("/v1/analyze", json={"url": "example.com"}).status_code for _ in range(3)] == [200, 200, 429]
