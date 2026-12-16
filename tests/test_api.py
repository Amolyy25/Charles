import base64
import gzip
import hashlib
from datetime import timedelta

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select
from sqlalchemy.orm import sessionmaker

from app import snapshot
from app.config import Settings
from app.db import make_engine, utcnow
from app.main import create_app
from app.models import Entry, Report, VisualReport
from app.normalize import hash8


def _entry(kind, value, score, verdict="malicious", expires=None):
    now = utcnow()
    return Entry(kind=kind, value_normalized=value, hash8=hash8(value), verdict=verdict, score=score,
                 sources=["x"], first_seen=now, last_seen=now, expires_at=expires or now + timedelta(days=5))


class Env:
    def __init__(self, tmp_path, **overrides):
        self.settings = Settings(_env_file=None, data_dir=tmp_path, **overrides)
        self.factory = sessionmaker(make_engine(self.settings.db_path))
        self.app = create_app(self.settings, self.factory)
        self.client = TestClient(self.app)

    def seed(self, *entries):
        with self.factory() as s:
            s.add_all(entries)
            s.commit()

    def build_snapshot(self):
        with self.factory() as s:
            return snapshot.generate(s, self.settings.snapshot_path, utcnow())


@pytest.fixture
def env(tmp_path):
    e = Env(tmp_path)
    e.seed(
        _entry("domain", "evil.example", 70),
        _entry("url", "shady.example/login", 50, "suspicious"),
        _entry("domain", "both.example", 60, "suspicious"),
        _entry("url", "both.example/x", 90),
        _entry("domain", "old.example", 99, expires=utcnow() - timedelta(seconds=1)),
    )
    return e


def h(s):
    return hash8(s).hex()


NONE = h("nothing.example")


# --- health / hardening --------------------------------------------------------


def test_healthz(env):
    assert env.client.get("/healthz").json() == {"status": "ok", "ingest": "never"}


def test_no_docs_and_closed_cors(env):
    assert env.client.get("/docs").status_code == 404
    assert env.client.get("/openapi.json").status_code == 404
    r = env.client.get("/healthz", headers={"Origin": "https://evil.example"})
    assert not any(k.lower().startswith("access-control-") for k in r.headers)
    r = env.client.options("/v1/check", headers={"Origin": "https://evil.example",
                                                 "Access-Control-Request-Method": "POST"})
    assert r.status_code == 405 and "access-control-allow-origin" not in r.headers


def test_body_too_large_declared_and_chunked(env):
    r = env.client.post("/v1/report", content=b"x" * 5000, headers={"content-type": "application/json"})
    assert r.status_code == 413

    def chunks():
        for _ in range(10):
            yield b"x" * 1000

    r = env.client.post("/v1/report", content=chunks(), headers={"content-type": "application/json"})
    assert r.status_code == 413


# --- snapshot ------------------------------------------------------------------


def test_snapshot_unavailable_before_first_ingestion(env):
    assert env.client.get("/v1/snapshot/meta").status_code == 503
    assert env.client.get("/v1/snapshot").status_code == 503


def test_meta(env):
    meta = env.build_snapshot()
    data = env.settings.snapshot_path.read_bytes()
    assert env.client.get("/v1/snapshot/meta").json() == {
        "version": meta.version, "nDomains": 2, "nUrls": 2,
        "sizeBytes": len(data), "sha256": hashlib.sha256(data).hexdigest(),
    }


def test_snapshot_gzip_and_identity(env):
    env.build_snapshot()
    raw = env.settings.snapshot_path.read_bytes()

    r = env.client.get("/v1/snapshot", headers={"Accept-Encoding": "gzip"})
    assert r.status_code == 200 and r.headers["content-encoding"] == "gzip"
    assert r.headers["vary"] == "Accept-Encoding" and r.content == raw  # httpx décompresse

    r = env.client.get("/v1/snapshot", headers={"Accept-Encoding": "identity"})
    assert "content-encoding" not in r.headers and r.content == raw
    assert gzip.decompress(gzip.compress(r.content)) == raw


def test_snapshot_etag_304(env):
    env.build_snapshot()
    sha = env.client.get("/v1/snapshot/meta").json()["sha256"]
    for accept, etag in (("identity", f'"{sha}"'), ("gzip", f'"{sha}-gzip"')):
        r = env.client.get("/v1/snapshot", headers={"Accept-Encoding": accept})
        assert r.headers["etag"] == etag
        for inm in (etag, f"W/{etag}", f'"zzz", {etag}', "*"):
            r304 = env.client.get("/v1/snapshot", headers={"Accept-Encoding": accept, "If-None-Match": inm})
            assert r304.status_code == 304 and r304.content == b"" and r304.headers["etag"] == etag
        assert env.client.get("/v1/snapshot", headers={"If-None-Match": '"other"'}).status_code == 200


def test_snapshot_reloaded_after_new_ingestion(env):
    env.build_snapshot()
    old = env.client.get("/v1/snapshot/meta").json()
    env.seed(_entry("domain", "new.example", 80))
    env.build_snapshot()
    new = env.client.get("/v1/snapshot/meta").json()
    assert new["nDomains"] == old["nDomains"] + 1 and new["sha256"] != old["sha256"]
    r = env.client.get("/v1/snapshot", headers={"If-None-Match": f'"{old["sha256"]}"'})
    assert r.status_code == 200


# --- check ---------------------------------------------------------------------


def post_check(env, d, u, **kw):
    return env.client.post("/v1/check", json={"domainHash": d, "urlHash": u}, **kw)


def test_check_verdicts(env):
    r = post_check(env, h("evil.example"), NONE)
    assert r.json() == {"verdict": "malicious", "score": 70}
    assert r.headers["cache-control"] == "no-store"
    assert post_check(env, NONE, h("shady.example/login")).json() == {"verdict": "suspicious", "score": 50}
    assert post_check(env, h("both.example"), h("both.example/x")).json() == {"verdict": "malicious", "score": 90}
    assert post_check(env, NONE, NONE).json() == {"verdict": "unknown", "score": 0}


def test_check_ignores_expired_and_crosses_no_kind(env):
    assert post_check(env, h("old.example"), NONE).json()["verdict"] == "unknown"
    # un hash de domaine placé dans urlHash ne doit pas matcher (kinds séparés)
    assert post_check(env, NONE, h("evil.example")).json()["verdict"] == "unknown"


def test_check_accepts_uppercase_hex(env):
    assert post_check(env, h("evil.example").upper(), NONE).json()["verdict"] == "malicious"


@pytest.mark.parametrize(
    "payload",
    [
        {}, {"domainHash": NONE}, {"urlHash": NONE},
        {"domainHash": "abc", "urlHash": NONE},
        {"domainHash": "g" * 16, "urlHash": NONE},
        {"domainHash": NONE + "00", "urlHash": NONE},
        {"domainHash": 123, "urlHash": NONE},
        {"domainHash": NONE, "urlHash": NONE, "extra": 1},
        {"domainHash": None, "urlHash": NONE},
    ],
)
def test_check_validation(env, payload):
    assert env.client.post("/v1/check", json=payload).status_code == 422


def test_check_rejects_non_json(env):
    assert env.client.post("/v1/check", content=b"nope", headers={"content-type": "application/json"}).status_code == 422


# --- report --------------------------------------------------------------------


def post_report(env, **body):
    return env.client.post("/v1/report", json=body)


def test_report_accepted_and_stored(env):
    r = post_report(env, urlHash=h("phish.example/x").upper(), comment="  ressemble à une fausse page  ")
    assert r.status_code == 202 and r.json() == {"status": "accepted"}
    with env.factory() as s:
        rep = s.scalars(select(Report)).one()
        assert (rep.url_hash, rep.status, rep.comment) == (hash8("phish.example/x"), "pending", "ressemble à une fausse page")
    assert post_report(env, urlHash=NONE).status_code == 202
    with env.factory() as s:
        assert s.scalars(select(Report).order_by(Report.id.desc())).first().comment is None


def test_report_stores_no_network_identity(env):
    assert {c.name for c in Report.__table__.columns} == {"id", "url_hash", "created_at", "status", "comment"}
    post_report(env, urlHash=NONE)
    for limiter in env.app.state.limits.values():
        assert all(len(k) == 64 and "." not in k for k in limiter._hits)  # HMAC hex, pas d'IP


@pytest.mark.parametrize(
    "body",
    [
        {}, {"urlHash": "xyz"}, {"urlHash": NONE, "comment": "a" * 281},
        {"urlHash": NONE, "comment": "bad\x00char"}, {"urlHash": NONE, "comment": 5},
        {"urlHash": NONE, "extra": True},
    ],
)
def test_report_validation(env, body):
    assert env.client.post("/v1/report", json=body).status_code == 422
    with env.factory() as s:
        assert s.scalar(select(func.count()).select_from(Report)) == 0


def test_report_rate_limit_per_client_and_window(env):
    clock = {"t": 1000.0}
    env.app.state.limits["report"].clock = lambda: clock["t"]
    for _ in range(10):
        assert post_report(env, urlHash=NONE).status_code == 202
    r = post_report(env, urlHash=NONE)
    assert r.status_code == 429 and int(r.headers["retry-after"]) >= 1
    clock["t"] += 3601
    assert post_report(env, urlHash=NONE).status_code == 202


def test_report_cap_per_hash(tmp_path):
    e = Env(tmp_path, report_limit_per_hour=1000, rate_limit_per_minute=1000)
    for _ in range(25):
        assert post_report(e, urlHash=NONE).status_code == 202
    with e.factory() as s:
        assert s.scalar(select(func.count()).select_from(Report)) == 20


# --- signalement avec capture (revue humaine) ------------------------------------

JPEG = b"\xff\xd8\xff\xe0" + b"\x00" * 2000


def post_visual(env, **body):
    return env.client.post("/v1/report/visual", json=body)


def test_visual_report_stores_normalized_url_and_screenshot(env):
    big = b"\xff\xd8\xff\xe0" + b"\x01" * 200_000  # > 4 Ko : la route a sa propre limite
    r = post_visual(env, url="https://Jean:pw@Shop.example/pay?email=jean@example.com#x",
                    screenshot=base64.b64encode(big).decode(), comment=" bizarre ")
    assert r.status_code == 202
    with env.factory() as s:
        rep = s.scalars(select(VisualReport)).one()
    # Ni paramètres, ni fragment, ni identifiants : seule l'adresse du site est gardée.
    assert (rep.url, rep.status, rep.comment) == ("shop.example/pay", "pending", "bizarre")
    path = env.settings.reports_dir / rep.screenshot
    assert path.read_bytes() == big and (path.stat().st_mode & 0o777) == 0o600


def test_visual_report_without_screenshot(env):
    assert post_visual(env, url="https://shop.example/").status_code == 202
    with env.factory() as s:
        rep = s.scalars(select(VisualReport)).one()
    assert (rep.screenshot, rep.claim) == (None, "dangerous")


def test_visual_report_site_claimed_safe(env):
    assert post_visual(env, url="https://ma-banque.example/compte?id=42", claim="safe").status_code == 202
    with env.factory() as s:
        rep = s.scalars(select(VisualReport)).one()
    assert (rep.url, rep.claim) == ("ma-banque.example/compte", "safe")


def test_visual_report_safe_and_dangerous_have_separate_caps(tmp_path):
    e = Env(tmp_path, report_limit_per_hour=1000, rate_limit_per_minute=1000)
    for _ in range(6):
        post_visual(e, url="https://shop.example/", claim="safe")
    assert post_visual(e, url="https://shop.example/").status_code == 202
    with e.factory() as s:
        claims = sorted(s.scalars(select(VisualReport.claim)))
    assert claims == ["dangerous"] + ["safe"] * 5


@pytest.mark.parametrize("screenshot", [
    "pas du base64 !", base64.b64encode(b"\x89PNG....").decode(),
    base64.b64encode(b"\xff\xd8\xff" + b"\x00" * 300 * 1024).decode(),
])
def test_visual_report_rejects_bad_screenshots(env, screenshot):
    assert post_visual(env, url="https://shop.example/", screenshot=screenshot).status_code in (413, 422)
    with env.factory() as s:
        assert s.scalar(select(func.count()).select_from(VisualReport)) == 0
    assert not env.settings.reports_dir.exists() or not any(env.settings.reports_dir.iterdir())


@pytest.mark.parametrize("body", [{}, {"url": ""}, {"url": "https://x.example", "extra": 1}, {"url": "javascript:"},
                                  {"url": "https://x.example", "claim": "maybe"}])
def test_visual_report_validation(env, body):
    assert post_visual(env, **body).status_code == 422


def test_visual_report_cap_per_url(tmp_path):
    e = Env(tmp_path, report_limit_per_hour=1000, rate_limit_per_minute=1000)
    jpeg = base64.b64encode(JPEG).decode()
    for _ in range(8):
        assert post_visual(e, url="https://shop.example/a?x=1", screenshot=jpeg).status_code == 202
    with e.factory() as s:
        assert s.scalar(select(func.count()).select_from(VisualReport)) == 5
    assert len(list(e.settings.reports_dir.iterdir())) == 5


def test_visual_report_removes_screenshot_if_commit_fails(env, monkeypatch):
    from sqlalchemy.orm import Session
    def fail(self):
        raise RuntimeError("disk full")
    monkeypatch.setattr(Session, "commit", fail)
    client = TestClient(env.app, raise_server_exceptions=False)
    jpeg = base64.b64encode(JPEG).decode()
    assert client.post("/v1/report/visual", json={"url": "https://shop.example/", "screenshot": jpeg}).status_code == 500
    assert not any(env.settings.reports_dir.iterdir())


def test_other_routes_keep_small_body_limit(env):
    r = env.client.post("/v1/report", content=b"x" * 5000, headers={"content-type": "application/json"})
    assert r.status_code == 413


# --- rate limit global + identité client ------------------------------------------


def test_global_rate_limit_not_applied_to_healthz(tmp_path):
    e = Env(tmp_path, rate_limit_per_minute=5)
    codes = [post_check(e, NONE, NONE).status_code for _ in range(7)]
    assert codes == [200] * 5 + [429] * 2
    assert e.client.get("/healthz").status_code == 200


def test_snapshot_download_limit(tmp_path):
    e = Env(tmp_path, snapshot_limit_per_hour=2)
    e.build_snapshot()
    assert [e.client.get("/v1/snapshot").status_code for _ in range(3)] == [200, 200, 429]
    assert e.client.get("/v1/snapshot/meta").status_code == 200  # meta non concerné


def test_forwarded_for_ignored_unless_trusted(tmp_path):
    e = Env(tmp_path, rate_limit_per_minute=2, trust_proxy_headers=False)
    codes = [post_check(e, NONE, NONE, headers={"X-Forwarded-For": f"203.0.113.{i}"}).status_code for i in range(3)]
    assert codes == [200, 200, 429]  # l'en-tête falsifiable ne contourne pas la limite

    t = Env(tmp_path / "t", rate_limit_per_minute=2, trust_proxy_headers=True)
    for ip in ("203.0.113.1", "203.0.113.2", "2001:db8::1"):
        for _ in range(2):
            assert post_check(t, NONE, NONE, headers={"X-Forwarded-For": f"198.51.100.9, {ip}"}).status_code == 200
        assert post_check(t, NONE, NONE, headers={"X-Forwarded-For": f"198.51.100.9, {ip}"}).status_code == 429
    # même /64 IPv6 = même client
    assert post_check(t, NONE, NONE, headers={"X-Forwarded-For": "2001:db8::2"}).status_code == 429


def test_invalid_snapshot_keeps_serving_previous(env):
    env.build_snapshot()
    good = env.client.get("/v1/snapshot/meta").json()
    path = env.settings.snapshot_path
    path.write_bytes(path.read_bytes()[:-3])  # tronqué
    for _ in range(2):
        assert env.client.get("/v1/snapshot/meta").json() == good


def test_healthz_ingestion_freshness(tmp_path):
    from app.models import SourceRun

    e = Env(tmp_path)
    assert e.client.get("/healthz").json() == {"status": "ok", "ingest": "never"}
    with e.factory() as s:
        s.add(SourceRun(source="x", run_at=utcnow(), count=1, status="ok"))
        s.commit()
    assert e.client.get("/healthz").json()["ingest"] == "recent"
    with e.factory() as s:
        s.add(SourceRun(source="x", run_at=utcnow() - timedelta(hours=4), count=1, status="ok"))
        s.query(SourceRun).filter(SourceRun.run_at > utcnow() - timedelta(hours=1)).delete()
        s.commit()
    assert e.client.get("/healthz").status_code == 503
