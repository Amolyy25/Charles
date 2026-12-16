import hashlib
import json
from pathlib import Path

import pytest

from app.normalize import InvalidInput, hash8, normalize_domain, normalize_url

VECTORS = json.loads((Path(__file__).parent / "vectors.json").read_text(encoding="utf-8"))["vectors"]
NORMALIZERS = {"domain": normalize_domain, "url": normalize_url}


def test_vectors_file_is_big_enough():
    assert len(VECTORS) >= 30


@pytest.mark.parametrize("v", VECTORS, ids=lambda v: f"{v['kind']}:{v['input']}")
def test_vector(v):
    normalized = NORMALIZERS[v["kind"]](v["input"])
    assert normalized == v["normalized"]
    assert hash8(normalized).hex() == v["hash8"]
    assert v["hash8"] == hashlib.sha256(v["normalized"].encode("utf-8")).hexdigest()[:16]


@pytest.mark.parametrize(
    "v", [v for v in VECTORS if v["input"] != "www.www.example.com"],  # un seul "www." retiré, par spec
    ids=lambda v: f"{v['kind']}:{v['input']}",
)
def test_idempotent(v):
    assert NORMALIZERS[v["kind"]](v["normalized"]) == v["normalized"]


def test_hash8_is_8_bytes():
    assert len(hash8("example.com")) == 8


@pytest.mark.parametrize("bad", ["", "   ", ":80", "[2001:db8::1", "ex ample\u0000.comé"])
def test_invalid_url_or_domain(bad):
    with pytest.raises(InvalidInput):
        normalize_url(bad)
    with pytest.raises(InvalidInput):
        normalize_domain(bad)


def test_invalid_url_without_host():
    with pytest.raises(InvalidInput):
        normalize_url("https://")
