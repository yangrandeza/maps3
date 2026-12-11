"""Search and POI normalization. Author: yangrandeza. MIT License."""

from tests.conftest import running


async def test_search_normalizes_and_caches(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, app):
        response = await client.get("/api/v1/search", params={"q": "Paulista", "lat": -23.5, "lon": -46.6, "limit": 5})
        assert response.status_code == 200
        place = response.json()["results"][0]
        assert place["id"] == "99"
        assert place["name"] == "Paulista"
        assert place["category"] == "highway"
        assert place["address"] == "Avenida Paulista, Sao Paulo, Brazil"
        assert place["lat"] == -23.561
        assert place["lon"] == -46.656
        assert isinstance(place["lat"], float)
        await client.get("/api/v1/search", params={"q": "Paulista", "lat": -23.5, "lon": -46.6, "limit": 5})
        searches = [item for item in app.state.upstream_log if item.url.path.endswith("/search")]
        assert len(searches) == 1
        assert "viewbox=" in str(searches[0].url)


async def test_poi_normalizes_distance_and_category(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, app):
        response = await client.get(
            "/api/v1/pois",
            params={"lat": -23.55, "lon": -46.63, "radius": 2000, "category": "fuel"},
        )
        assert response.status_code == 200
        results = response.json()["results"]
        assert len(results) == 1
        place = results[0]
        assert place["id"] == "way/99"
        assert place["name"] == "Posto Central"
        assert place["category"] == "fuel"
        assert place["address"] == "Rua da Consolacao, Sao Paulo"
        assert place["lat"] == -23.56
        assert place["lon"] == -46.64
        assert place["distance_m"] > 0

        food = await client.get(
            "/api/v1/pois",
            params={"lat": -23.55, "lon": -46.63, "radius": 2000, "category": "food"},
        )
        assert food.json()["results"][0]["name"] == "Central Cafe"
        assert food.json()["results"][0]["category"] == "food"
        await client.get(
            "/api/v1/pois",
            params={"lat": -23.55, "lon": -46.63, "radius": 2000, "category": "fuel"},
        )
        posts = [item for item in app.state.upstream_log if item.method == "POST"]
        assert len(posts) == 2
        assert (await client.get("/api/v1/pois", params={"lat": 0, "lon": 0, "category": "bank"})).status_code == 400
