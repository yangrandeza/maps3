"""Routing normalization and the seven instruction languages. Author: yangrandeza. MIT License."""

import pytest

from app.instructions import SUPPORTED_LANGS, build_instruction, normalize_lang
from tests.conftest import running

LEFT = {
    "en": "Turn left",
    "pt-BR": "Vire à esquerda",
    "es": "Gire a la izquierda",
    "fr": "Tournez à gauche",
    "de": "Biegen Sie links ab",
    "zh-Hans": "左转",
    "ja": "左折してください",
}

ARRIVE = {
    "en": "arrived",
    "pt-BR": "chegou",
    "es": "llegado",
    "fr": "arrivé",
    "de": "Ziel",
    "zh-Hans": "到达",
    "ja": "到着",
}

SLIGHT = {
    "en": "slightly left",
    "pt-BR": "ligeiramente à esquerda",
    "es": "ligeramente a la izquierda",
    "fr": "légèrement à gauche",
    "de": "leicht links",
    "zh-Hans": "稍向左转",
    "ja": "やや左",
}


def _route_body(lang: str) -> dict:
    return {
        "origin": {"lat": -23.55, "lon": -46.63},
        "destination": {"lat": -23.56, "lon": -46.64},
        "waypoints": [{"lat": -23.555, "lon": -46.635}],
        "profile": "driving",
        "avoid": ["tolls", "ferries"],
        "lang": lang,
    }


@pytest.mark.parametrize("lang", SUPPORTED_LANGS)
async def test_route_languages(tmp_path, monkeypatch, lang):
    async with running(tmp_path, monkeypatch) as (client, app):
        response = await client.post("/api/v1/route", json=_route_body(lang))
        assert response.status_code == 200
        body = response.json()
        assert body["distance_m"] == 1500.2
        assert body["duration_s"] == 180.5
        assert body["geometry"] == [[-23.55, -46.63], [-23.56, -46.64]]
        turn = next(step for step in body["steps"] if step["maneuver"] == "turn")
        assert turn["modifier"] == "left"
        assert turn["name"] == "Rua Augusta"
        assert turn["distance_m"] == 1460.2
        assert turn["duration_s"] == 172.5
        assert turn["location"] == [-23.552, -46.635]
        assert LEFT[lang] in turn["instruction"]
        assert "Rua Augusta" in turn["instruction"]
        arrive = body["steps"][-1]
        assert arrive["maneuver"] == "arrive"
        assert ARRIVE[lang] in arrive["instruction"]
        depart = body["steps"][0]
        assert depart["maneuver"] == "depart"
        assert depart["instruction"]
        url = str(app.state.upstream_log[-1].url)
        assert "exclude=toll" in url and "ferry" in url
        assert "-46.63,-23.55;" in url
        assert "-46.635,-23.555;" in url
        assert "-46.64,-23.56" in url


@pytest.mark.parametrize(
    ("alias", "phrase"),
    [("pt", "esquerda"), ("pt_BR", "esquerda"), ("zh-CN", "左转"), ("ja-JP", "左折"), ("en-US", "Turn left")],
)
async def test_language_aliases(tmp_path, monkeypatch, alias, phrase):
    async with running(tmp_path, monkeypatch) as (client, _app):
        body = _route_body(alias)
        body["avoid"] = []
        response = await client.post("/api/v1/route", json=body)
        turn = next(step for step in response.json()["steps"] if step["maneuver"] == "turn")
        assert phrase in turn["instruction"]


async def test_unknown_language_falls_back_to_english(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, _app):
        body = _route_body("zz")
        body["avoid"] = []
        response = await client.post("/api/v1/route", json=body)
        turn = next(step for step in response.json()["steps"] if step["maneuver"] == "turn")
        assert turn["instruction"].startswith("Turn left")


async def test_only_driving_profile(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, _app):
        body = _route_body("en")
        body["profile"] = "walking"
        response = await client.post("/api/v1/route", json=body)
        assert response.status_code == 400


@pytest.mark.parametrize("lang", SUPPORTED_LANGS)
def test_instruction_phrases_are_distinct(lang):
    left = build_instruction("turn", "left", "Rua Augusta", lang)
    slight = build_instruction("turn", "slight left", "", lang)
    arrived = build_instruction("arrive", "right", "Mercado", lang)
    circle = build_instruction("roundabout", "straight", "", lang, exit_number=2)
    assert LEFT[lang] in left
    assert SLIGHT[lang] in slight
    assert ARRIVE[lang] in arrived
    assert "2" in circle
    others = [build_instruction("turn", "left", "Rua Augusta", other) for other in SUPPORTED_LANGS if other != lang]
    assert left not in others


def test_normalize_lang():
    assert normalize_lang(None) == "en"
    assert normalize_lang("pt-br") == "pt-BR"
    assert normalize_lang("zh_Hans") == "zh-Hans"
    assert normalize_lang("jp") == "ja"
    assert normalize_lang("nope") == "en"
