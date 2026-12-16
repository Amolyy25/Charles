import io
import logging
import os
import zipfile
from datetime import timedelta
from pathlib import Path

import httpx
import pytest
from sqlalchemy import select
from sqlalchemy.orm import sessionmaker

from app import snapshot
from app.db import make_engine, utcnow
from app.ingest import allowlist, base, openphish, phishing_database, urlhaus
from app.ingest.policy import classify
from app.ingest.runner import run_once as _run_once
from app.ingest.runner import purge_visual_reports, score_for
from app.models import AllowlistDomain, Entry, SourceRun, VisualReport
from app.normalize import hash8, normalize_domain

FIX = Path(__file__).parent / "fixtures"
KEY = "test-key-123"
URLHAUS = urlhaus.SOURCE.feeds[0][0].format(key=KEY)
OPENPHISH = openphish.SOURCE.feeds[0][0]
PDB_DOMAINS, PDB_LINKS = (f[0] for f in phishing_database.SOURCE.feeds)


def run_once(*args, **kw):
    return _run_once(*args, auth_key=kw.pop("auth_key", KEY), **kw)


def fixture(name: str) -> str:
    return (FIX / name).read_text(encoding="utf-8")


def default_routes() -> dict:
    return {
        URLHAUS: fixture("urlhaus.txt"),
        OPENPHISH: fixture("openphish.txt"),
        PDB_DOMAINS: fixture("phishing_domains.txt"),
        PDB_LINKS: fixture("phishing_links.txt"),
        # Tranco absent -> 404 -> repli sur la liste intégrée
    }


def make_client(routes: dict) -> httpx.Client:
    def handler(req: httpx.Request) -> httpx.Response:
        r = routes.get(str(req.url), 404)
        if callable(r):
            return r(req)
        if isinstance(r, int):
            return httpx.Response(r)
        return httpx.Response(200, content=r.encode() if isinstance(r, str) else r)

    return httpx.Client(transport=httpx.MockTransport(handler))


@pytest.fixture(autouse=True)
def no_sleep(monkeypatch):
    monkeypatch.setattr(base, "_sleep", lambda s: None)


@pytest.fixture
def factory(tmp_path):
    return sessionmaker(make_engine(tmp_path / "t.db"))


@pytest.fixture
def snap_path(tmp_path):
    return tmp_path / "snapshot.bin"


def entries(factory) -> dict[tuple[str, str], Entry]:
    with factory() as s:
        return {(e.kind, e.value_normalized): e for e in s.scalars(select(Entry))}


def test_end_to_end(factory, snap_path):
    now = utcnow()
    meta = run_once(factory, make_client(default_routes()), now, snap_path)
    e = entries(factory)

    idn = ("domain", normalize_domain("bücher-phish.example"))
    assert set(e) == {
        ("url", "198.51.100.7/bins/mal.sh"),
        ("url", "malware-host.example/dl/payload.exe"),
        ("url", "both.example/login/index.php"),
        ("url", "victim.github.io/dropper.zip"),
        ("url", "phish-one.example/account/verify"),
        ("url", "secure.paypal.com.attack.example/signin"),
        ("url", "phish-two.example/a/b"),
        ("url", "phish-three.example/wp-login.php"),
        ("url", "sites.google.com/view/fake"),  # hébergeur partagé : URL exacte admise malgré google.com
        ("url", "bad.blogspot.com"),  # domaine d'hébergement partagé -> URL exacte
        ("url", "bad.blogspot.com/2024/post.html"),
        ("domain", "phish-one.example"),
        ("domain", "phish-three.example"),
        ("domain", "both.example"),
        idn,
    }
    # rejetés : allowlist (google.com + sous-domaines non partagés) et blogspot.com lui-même
    assert not any("google.com" in v and "sites." not in v for _, v in e) and ("domain", "blogspot.com") not in e

    multi = e[("url", "both.example/login/index.php")]
    assert multi.sources == ["openphish", "phishing_database", "urlhaus"]
    assert (multi.score, multi.verdict) == (100, "malicious")  # 70 + 15 + 15, plafonné
    single = e[("url", "phish-two.example/a/b")]
    assert (single.score, single.verdict, single.sources) == (70, "malicious", ["openphish"])
    weak = e[("domain", "phish-one.example")]
    assert (weak.score, weak.verdict) == (50, "suspicious")
    assert multi.expires_at == now + timedelta(days=30)

    assert (meta.n_domains, meta.n_urls) == (4, 11)
    snap = snapshot.Snapshot(snap_path.read_bytes())
    assert snap.has_url(hash8("both.example/login/index.php"))
    assert snap.has_domain(hash8("both.example"))
    assert not snap.has_domain(hash8("google.com"))


def test_idempotent_second_run_keeps_snapshot_file(factory, snap_path):
    run_once(factory, make_client(default_routes()), utcnow(), snap_path)
    first = snap_path.read_bytes()
    run_once(factory, make_client(default_routes()), utcnow() + timedelta(hours=1), snap_path)
    assert snap_path.read_bytes() == first  # contenu identique -> fichier (et version) inchangés


def test_reseen_entry_gets_new_source_and_score(factory, snap_path):
    now = utcnow()
    routes = default_routes()
    routes[OPENPHISH] = "https://solo.example/x\n"
    routes[URLHAUS] = "https://other.example/y\nhttps://other2.example/z\n"
    routes[PDB_DOMAINS] = "d1.example\nd2.example\n"
    run_once(factory, make_client(routes), now, snap_path)
    assert entries(factory)[("url", "solo.example/x")].score == 70

    routes[OPENPHISH] = "https://other.example/y\nhttps://solo.example/x\n"
    run_once(factory, make_client(routes), now + timedelta(hours=1), snap_path)
    e = entries(factory)[("url", "other.example/y")]
    assert e.sources == ["openphish", "urlhaus"] and e.score == 85


def test_failing_source_does_not_block_others(factory, snap_path):
    routes = default_routes()
    routes[URLHAUS] = 500
    run_once(factory, make_client(routes), utcnow(), snap_path)
    e = entries(factory)
    assert ("url", "phish-two.example/a/b") in e
    assert ("url", "malware-host.example/dl/payload.exe") not in e
    with factory() as s:
        run = s.scalars(select(SourceRun).where(SourceRun.source == "urlhaus")).one()
        assert (run.status, run.count) == ("skipped", 0)


def test_retry_then_success(factory, snap_path):
    calls = {"n": 0}

    def flaky(req):
        calls["n"] += 1
        if calls["n"] < 3:
            raise httpx.ConnectError("boom")
        return httpx.Response(200, content=b"https://ok.example/p\n")

    routes = default_routes()
    routes[OPENPHISH] = flaky
    run_once(factory, make_client(routes), utcnow(), snap_path)
    assert calls["n"] == 3 and ("url", "ok.example/p") in entries(factory)


def test_empty_feed_leaves_database_untouched_and_alerts(factory, snap_path, caplog):
    now = utcnow()
    run_once(factory, make_client(default_routes()), now, snap_path)
    before = {k: (v.last_seen, v.sources) for k, v in entries(factory).items()}

    routes = default_routes()
    routes[OPENPHISH] = "# vide\n"
    with caplog.at_level(logging.WARNING, logger="charles.ingest"):
        run_once(factory, make_client(routes), now + timedelta(hours=1), snap_path)
    assert any("ALERT source=openphish" in r.message for r in caplog.records)
    after = entries(factory)
    # entrées exclusivement openphish : intactes (pas re-vues, pas supprimées)
    k = ("url", "phish-two.example/a/b")
    assert after[k].last_seen == before[k][0]
    with factory() as s:
        last = s.scalars(select(SourceRun).where(SourceRun.source == "openphish").order_by(SourceRun.id.desc())).first()
        assert (last.status, last.count) == ("skipped", 0)


def test_drop_of_80_percent_is_ignored(factory, snap_path, caplog):
    now = utcnow()
    run_once(factory, make_client(default_routes()), now, snap_path)  # openphish : 5 lignes
    routes = default_routes()
    routes[OPENPHISH] = "https://only.example/x\n"  # -80 %
    with caplog.at_level(logging.WARNING, logger="charles.ingest"):
        run_once(factory, make_client(routes), now + timedelta(hours=1), snap_path)
    assert ("url", "only.example/x") not in entries(factory)
    assert any("ALERT" in r.message for r in caplog.records)

    routes[OPENPHISH] = "https://a.example/1\nhttps://b.example/2\n"  # -60 % : accepté
    run_once(factory, make_client(routes), now + timedelta(hours=2), snap_path)
    assert ("url", "a.example/1") in entries(factory)


def test_entries_expire_after_30_days_unseen(factory, snap_path):
    now = utcnow()
    run_once(factory, make_client(default_routes()), now, snap_path)
    gone = ("url", "malware-host.example/dl/payload.exe")
    assert gone in entries(factory)

    routes = default_routes()
    routes[URLHAUS] = fixture("urlhaus.txt").replace("malware-host.example/dl/payload.exe", "other.example/x.exe")
    run_once(factory, make_client(routes), now + timedelta(days=31), snap_path)
    e = entries(factory)
    assert gone not in e and ("url", "other.example/x.exe") in e
    assert ("url", "both.example/login/index.php") in e  # revue -> prolongée
    assert not snapshot.Snapshot(snap_path.read_bytes()).has_url(hash8(gone[1]))


# --- policy -----------------------------------------------------------------

ALLOW = {"google.com", "github.io"}


@pytest.mark.parametrize(
    "kind,raw,expected",
    [
        ("domain", "WWW.Evil.com", ("domain", "evil.com")),
        ("url", "https://evil.com/a?b=1", ("url", "evil.com/a")),
        ("domain", "google.com", None),
        ("domain", "mail.google.com", None),
        ("url", "https://google.com/x", None),
        ("domain", "github.io", None),  # allowlisté ET hébergeur partagé
        ("url", "https://evil.github.io/p", ("url", "evil.github.io/p")),
        ("domain", "evil.github.io", ("url", "evil.github.io")),
        ("domain", "vercel.app", None),
        ("domain", "x.vercel.app", ("url", "x.vercel.app")),
        ("url", "https://x.vercel.app/a/b", ("url", "x.vercel.app/a/b")),
        ("url", "https://github.io/", None),  # accueil d'un hébergeur partagé : jamais
        ("url", "https://github.io/p", ("url", "github.io/p")),
        ("url", "https://raw.githubusercontent.com/u/r/main/x.sh", ("url", "raw.githubusercontent.com/u/r/main/x.sh")),
        ("url", "https://github.com/", None),
        ("url", "https://github.com/u/r/releases/x.exe", ("url", "github.com/u/r/releases/x.exe")),
        ("domain", "github.com", None),
        ("domain", "localhost", None),
        ("domain", "bad host.com", None),
        ("domain", "", None),
        ("url", "http://", None),
        ("url", "https://evil.com/" + "a" * 3000, None),
        ("domain", "198.51.100.7", ("domain", "198.51.100.7")),
    ],
)
def test_classify(kind, raw, expected):
    assert classify(kind, raw, ALLOW) == expected


def test_score_for():
    base_scores = {"a": 70, "b": 50}
    assert score_for({"a"}, base_scores) == 70
    assert score_for({"b"}, base_scores) == 50
    assert score_for({"a", "b"}, base_scores) == 85
    assert score_for({"a", "b", "c"}, base_scores) == 100


# --- allowlist --------------------------------------------------------------

def _tranco_zip(n=3) -> bytes:
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        z.writestr("top-1m.csv", "".join(f"{i},site{i}.example\n" for i in range(1, n + 1)) + "4,MÜNCHEN.de\n")
    return buf.getvalue()


def test_allowlist_builtin_when_tranco_unavailable(factory):
    with factory() as s, s.begin():
        allowlist.refresh(s, make_client({}), utcnow())
    with factory() as s:
        assert {"google.com", "apple.com", "microsoft.com"} <= allowlist.load(s)


def test_allowlist_tranco_loaded_then_not_refetched_for_a_week(factory):
    calls = {"n": 0}

    def tranco(req):
        calls["n"] += 1
        return httpx.Response(200, content=_tranco_zip())

    client = make_client({allowlist.TRANCO_URL: tranco})
    now = utcnow()
    with factory() as s, s.begin():
        allowlist.refresh(s, client, now)
    with factory() as s:
        a = allowlist.load(s)
        assert {"site1.example", "xn--mnchen-3ya.de", "google.com"} <= a
    with factory() as s, s.begin():
        allowlist.refresh(s, client, now + timedelta(days=1))
        allowlist.refresh(s, client, now + timedelta(days=8))
    assert calls["n"] == 2


def test_allowlist_failed_refresh_keeps_previous(factory):
    now = utcnow()
    with factory() as s, s.begin():
        allowlist.refresh(s, make_client({allowlist.TRANCO_URL: _tranco_zip()}), now)
    with factory() as s, s.begin():
        allowlist.refresh(s, make_client({allowlist.TRANCO_URL: 500}), now + timedelta(days=8))
    with factory() as s:
        assert "site1.example" in allowlist.load(s)
        assert s.scalar(select(AllowlistDomain.domain).where(AllowlistDomain.domain == "google.com"))


# --- URLhaus : clé API obligatoire, CSV --------------------------------------------


def test_urlhaus_csv_parser_keeps_online_only():
    raw = (
        b'# id,dateadded,url,url_status\n'
        b'"1","2026-12-01","http://a.example/x","online","t"\n'
        b'"2","2026-12-01","http://b.example/y","offline","t"\n'
        b'"3","2026-12-01","https://c.example/z,with,comma","online","t"\n'
        b'\n"4","2026-12-01","not-a-url","online"\n'
    )
    assert urlhaus.parse_csv(raw) == ["http://a.example/x", "https://c.example/z,with,comma"]


def test_urlhaus_skipped_without_key_other_sources_run(factory, snap_path, caplog):
    with caplog.at_level(logging.INFO, logger="charles.ingest"):
        run_once(factory, make_client(default_routes()), utcnow(), snap_path, auth_key="")
    assert any("urlhaus disabled" in r.message for r in caplog.records)
    e = entries(factory)
    assert ("url", "malware-host.example/dl/payload.exe") not in e
    assert ("url", "phish-two.example/a/b") in e
    with factory() as s:
        assert not s.scalars(select(SourceRun).where(SourceRun.source == "urlhaus")).all()


def test_api_key_never_logged(factory, snap_path, caplog):
    routes = default_routes()
    routes[URLHAUS] = 500  # l'erreur ne doit pas non plus divulguer l'URL (clé incluse)
    with caplog.at_level(logging.DEBUG):
        run_once(factory, make_client(routes), utcnow(), snap_path)
        run_once(factory, make_client(default_routes()), utcnow() + timedelta(hours=1), snap_path)
    assert KEY not in caplog.text


# --- revue : expiration, baseline, sources, règles rétroactives -------------------


def test_no_expiry_when_every_source_fails(factory, snap_path, caplog):
    now = utcnow()
    run_once(factory, make_client(default_routes()), now, snap_path)
    n = len(entries(factory))
    down = {url: 500 for url in default_routes()}
    with caplog.at_level(logging.WARNING, logger="charles.ingest"):
        run_once(factory, make_client(down), now + timedelta(days=31), snap_path)
    assert len(entries(factory)) == n
    assert any("expiry skipped" in r.message for r in caplog.records)


def test_accept_drop_resets_baseline(factory, snap_path):
    now = utcnow()
    run_once(factory, make_client(default_routes()), now, snap_path)  # openphish : 5 lignes
    routes = default_routes()
    routes[OPENPHISH] = "https://only.example/x\n"
    run_once(factory, make_client(routes), now + timedelta(hours=1), snap_path)
    assert ("url", "only.example/x") not in entries(factory)
    run_once(factory, make_client(routes), now + timedelta(hours=2), snap_path, accept_drop=frozenset({"openphish"}))
    assert ("url", "only.example/x") in entries(factory)
    run_once(factory, make_client(routes), now + timedelta(hours=3), snap_path)  # nouvelle référence : plus d'alerte
    with factory() as s:
        last = s.scalars(select(SourceRun).where(SourceRun.source == "openphish").order_by(SourceRun.id.desc())).first()
        assert last.status == "ok"


def test_score_does_not_keep_dropped_sources(factory, snap_path):
    now = utcnow()
    routes = default_routes()
    routes[URLHAUS] = fixture("urlhaus.txt")  # inchangé
    routes[OPENPHISH] = "https://both.example/login/index.php\nhttps://a.example/1\nhttps://b.example/2\n"
    run_once(factory, make_client(routes), now, snap_path)
    assert entries(factory)[("url", "both.example/login/index.php")].score == 100
    routes[OPENPHISH] = "https://c.example/3\nhttps://a.example/1\nhttps://b.example/2\n"  # both.example lâché
    routes[URLHAUS] = fixture("urlhaus.txt").replace("both.example", "zzz.example")
    routes[PDB_LINKS] = fixture("phishing_links.txt").replace("both.example", "zzz.example")
    run_once(factory, make_client(routes), now + timedelta(hours=1), snap_path)
    e = entries(factory)[("url", "both.example/login/index.php")]
    assert e.score == 100  # non revue ce run-ci : inchangée, expirera seule
    routes[PDB_LINKS] = fixture("phishing_links.txt")  # revue par une seule source
    routes[OPENPHISH] = "https://both.example/login/index.php\nhttps://a.example/1\nhttps://b.example/2\n"
    routes[URLHAUS] = fixture("urlhaus.txt").replace("both.example", "zzz.example")
    run_once(factory, make_client(routes), now + timedelta(hours=2), snap_path)
    e = entries(factory)[("url", "both.example/login/index.php")]
    assert e.sources == ["openphish", "phishing_database"] and e.score == 85  # plus urlhaus


def test_existing_entries_violating_new_rules_are_purged(factory, snap_path):
    now = utcnow()
    with factory() as s:
        for kind, value in (("domain", "mail.google.com"), ("domain", "evil.github.io"), ("domain", "keep.example")):
            s.add(Entry(kind=kind, value_normalized=value, hash8=hash8(value), verdict="malicious", score=70,
                        sources=["x"], first_seen=now, last_seen=now, expires_at=now + timedelta(days=20)))
        s.commit()
    run_once(factory, make_client(default_routes()), now, snap_path)
    e = entries(factory)
    assert ("domain", "mail.google.com") not in e  # allowlisté
    assert ("domain", "evil.github.io") not in e  # un domaine d'hébergement partagé ne reste pas en kind=domain
    assert ("domain", "keep.example") in e


def test_no_write_lock_held_during_downloads(factory, snap_path):
    """Régression : l'API doit pouvoir écrire un signalement pendant que l'ingestion télécharge les flux."""
    from app.models import Report

    outcomes = []

    def during_download(req):
        with factory() as s:
            s.connection().exec_driver_sql("PRAGMA busy_timeout=0")
            try:
                s.add(Report(url_hash=b"\x00" * 8, created_at=utcnow(), status="pending"))
                s.commit()
                outcomes.append("written")
            except Exception as exc:  # database is locked
                outcomes.append(type(exc).__name__)
        return httpx.Response(200, content=b"https://evil.example/x\n")

    routes = {**default_routes(), OPENPHISH: during_download, PDB_DOMAINS: during_download}
    run_once(factory, make_client(routes), utcnow(), snap_path)
    assert outcomes and set(outcomes) == {"written"}


def test_old_visual_reports_and_screenshots_are_deleted(factory, tmp_path):
    now = utcnow()
    reports = tmp_path / "reports"
    reports.mkdir()
    for name in ("old.jpg", "new.jpg", "orphan.jpg", "orphan-fresh.jpg"):
        (reports / name).write_bytes(b"x")
    two_hours_ago = (now - timedelta(hours=2)).timestamp()
    os.utime(reports / "orphan.jpg", (two_hours_ago, two_hours_ago))
    with factory() as s:
        s.add_all([
            VisualReport(url="a.example", created_at=now - timedelta(days=31), screenshot="old.jpg"),
            VisualReport(url="b.example", created_at=now - timedelta(days=31), screenshot=None),
            VisualReport(url="c.example", created_at=now - timedelta(days=2), screenshot="new.jpg"),
        ])
        s.commit()
    assert purge_visual_reports(factory, reports, now) == 2
    with factory() as s:
        assert [r.url for r in s.scalars(select(VisualReport))] == ["c.example"]
    # Orphelin récent gardé (envoi peut-être en cours de commit), orphelin ancien effacé.
    assert sorted(p.name for p in reports.iterdir()) == ["new.jpg", "orphan-fresh.jpg"]


def test_visual_report_purge_runs_even_if_ingestion_fails(monkeypatch, factory, tmp_path):
    from app.ingest import runner
    calls = []
    monkeypatch.setattr(runner, "get_settings", lambda: type("S", (), {
        "data_dir": tmp_path, "reports_dir": tmp_path / "reports", "snapshot_path": tmp_path / "s.bin",
        "abusech_auth_key": ""})())
    monkeypatch.setattr(runner, "get_session_factory", lambda: factory)
    monkeypatch.setattr(runner, "purge_visual_reports", lambda *a: calls.append(a) or 0)
    def boom(*a, **k):
        raise RuntimeError("feed down")
    monkeypatch.setattr(runner, "run_once", boom)
    with pytest.raises(RuntimeError):
        runner._once()
    assert len(calls) == 1
