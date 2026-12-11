<p align="center">
  <img src="assets/icon.png" width="120" alt="Maps3" />
</p>

<h1 align="center">Maps3</h1>

<p align="center">
  Self-hosted automotive navigation for legacy 32-bit iOS 9.
</p>

<p align="center">
  <a href="https://github.com/yangrandeza/Maps3/releases"><img src="https://img.shields.io/badge/version-1.2.3-0A84FF" alt="Version 1.2.3" /></a>
  <a href="ios/control"><img src="https://img.shields.io/badge/platform-iOS%209.0%2B%20(armv7)-0F141B" alt="Platform iOS 9.0+ (armv7)" /></a>
  <a href="docker-compose.yml"><img src="https://img.shields.io/badge/server-Docker%20%2F%20FastAPI-0F141B" alt="Server Docker / FastAPI" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-22C55E" alt="License MIT" /></a>
</p>

Maps3 is an open-source map and turn-by-turn guide for jailbroken 32-bit iOS 9 iPads and iPhones. A small Docker server on a 1-CPU / 1 GB VPS proxies tiles, search, places, and driving routes. The iPad can also navigate from a single `.maps3pack` SQLite file, including an on-device C++11 bidirectional A* router when the server is out of reach.

The package is laid out for the iPad 3: `armv7`, iOS 9.0–9.3.5, 1024×768, 1 GB of RAM. Maintainer: **yangrandeza**.

## Features and highlights

- Seven languages in the app, in spoken prompts, and in turn instructions: Portuguese (`pt-BR`), English (`en`), Spanish (`es`), French (`fr`), German (`de`), Simplified Chinese (`zh-Hans`), and Japanese (`ja`).
- OpenStreetMap standard tiles, a server-side automotive dark style rendered with Pillow, and OpenTopoMap. No tile API key.
- Route preview before navigation starts, then a 3D heading-up camera (45° pitch) with a navigation arrow puck.
- Online routing through OSRM. If the network or the server fails, and a pack covers both ends, the iPad computes the route itself.
- Offline packs: tiles, FTS4 place search, and a compact road graph in one SQLite file.
- Route packs of any length (1.2.3): a 15 km city hop, Jataí → Brasília (~530 km), or Oiapoque → Chuí (~5,500 km) all download with one tap. The server mixes an overview layer, a continuous highway corridor, and street-level (z14–z15) zones around the origin, the destination, and every maneuver (turns, roundabouts, ramps, exits).
- Patchy coverage on the road (1.2.3): exact tiles come from packs and the cache first; when a pack only has a lower zoom, the app tries the server for 3.5 s and otherwise overzooms the parent tile, so dead zones never show blank squares. Off-route recalculation tries the server briefly, then an offline pack graph, and never drops the active route.
- Lucide template icons, a CarPlay-style sidebar, and a trip bar that sits below the map so Apple’s Legal label stays visible.
- Optional password on the server (`Bearer` or `X-Maps3-Password`). `GET /health` stays open.

## Quick start

Any machine with Docker can host the server.

```bash
docker compose up -d
curl -s http://127.0.0.1:8080/health
# {"status":"ok","version":"1.2.3"}
```

Copy `.env.example` to `.env` when you want to change a default. Compose reads that file. Leave `MAPS3_PASSWORD` empty for an open server on a private network. Set it before the port is reachable from the internet.

| Variable | Default | Role |
| --- | --- | --- |
| `PORT` | `8080` | Host port published by Compose |
| `MAPS3_PASSWORD` | empty | Optional shared password |
| `TILE_CACHE_MAX_MB` | `512` | Disk cache under `/data/cache` |
| `MAX_PACK_TILES` | `12000` | Largest offline pack the VPS will build (all themes). Area packs above it are refused |
| `ROUTE_PACK_MAX_TILES` | `5000` | Per-theme budget for adaptive route packs (never above `MAX_PACK_TILES`) |
| `PACK_RETRY_DELAY_MS` | `800` | Base back-off before retrying a failed tile while building a pack |
| `GRAPH_MAX_SPAN_DEG` | `0.5` | Largest pack span that gets a full offline road graph; longer routes keep a graph around the destination |
| `PACK_TILE_DELAY_MS` | `250` | Pause between upstream tile downloads |
| `LIGHT_TILE_URL` | OpenStreetMap | `{z}` `{x}` `{y}` `{s}` template for light tiles |
| `TOPO_TILE_URL` | OpenTopoMap | Topo tile template |
| `NOMINATIM_URL` | public Nominatim | Place search |
| `OVERPASS_URL` | public Overpass | Category search |
| `OSRM_URL` | public OSRM demo | Driving routes |
| `TILE_USER_AGENT` | `Maps3/1.2.3 (+https://github.com/yangrandeza/Maps3)` | Sent with tile requests |
| `DATA_DIR` | `/data` | Cache and packs inside the container |

The process listens on port 8080 inside the container. Compose maps `${PORT:-8080}` on the host to that port. Data lives in the `maps3-data` volume.

Behind a reverse proxy, forward the public host to `127.0.0.1:8080` and type that public URL into the iPad. HTTP on a LAN works: the app allows arbitrary loads for iOS 9. Example:

```nginx
server {
    listen 80;
    server_name maps.example.com;
    location / {
        proxy_pass http://127.0.0.1:8080;
        proxy_set_header Host $host;
    }
}
```

Dark tiles are produced on this server from the light OpenStreetMap tile and cached under the `v4:` namespace. If a public Overpass endpoint rate-limits the VPS, set `OVERPASS_URL` to a mirror such as `https://overpass.kumi.systems/api/interpreter`.

## Installing on iOS 9

1. Build the package (see below) or copy a ready `com.yangrandeza.maps3` `.deb` to the iPad.
2. Install it with Filza (open the `.deb`) or with Cydia / Zebra from your repo. The package id is `com.yangrandeza.maps3`, architecture `iphoneos-arm`, firmware 9.0 or newer.
3. Open Maps3. In Settings, enter the server URL, for example `http://192.168.1.10:8080`, and the password if you set one.
4. Tap **Test connection**. A successful check reads `/health` and confirms the version.
5. Choose a language if you do not want the system language. Voice prompts follow that choice and stay off until you enable them.

The first launch of 1.2.2 or newer clears an older on-device tile cache so watermarked tiles from earlier builds are not reused. Offline `.maps3pack` files are kept. Settings also has **Clear Map Cache** and **About & Licenses**.

On the map, a small **© OpenStreetMap contributors** credit stays in the corner.

## Architecture

```text
                    online
  iPad 3 / iOS 9  <-------->  Maps3 (FastAPI, Docker)
  Objective-C + C++11              |
       |                           +--> OpenStreetMap tiles
       |                           +--> OpenTopoMap
       | offline                   +--> Nominatim
       v                           +--> Overpass API
  .maps3pack SQLite                +--> OSRM
  tiles, FTS4, CSR graph
  bidirectional A*
```

```mermaid
flowchart LR
  device["iPad 3 · iOS 9 client"]
  server["FastAPI · Docker"]
  upstream["OSM tiles · Nominatim · Overpass · OSRM"]
  pack[".maps3pack SQLite / CSR"]
  device <-->|"Wi-Fi or cellular"| server
  server <--> upstream
  device <-->|"offline fallback"| pack
```

While the server answers, routing always uses OSRM. The on-device router runs only after a network or server failure, and only when an installed pack contains a road graph that covers the origin and the destination. The route preview then shows an **Offline route** badge.

A `.maps3pack` file holds `metadata`, `tiles`, `pois`, an FTS4 `pois_fts` index, `saved_routes`, and an optional `routing_graph` blob.

### Adaptive route packs

Route packs are never refused for size. The app sends `route_points` (up to 2,000 points of the route) and `maneuver_points` (origin, every OSRM step, destination); older clients that send only `route_points` (or `route_geometry`) get maneuvers inferred from sharp heading changes. The planner then picks, per theme and within `ROUTE_PACK_MAX_TILES`:

| Layer | Zooms | Area |
| --- | --- | --- |
| Overview | z6 up to the corridor | 3 km around the whole route |
| Highway corridor | best tier that fits: z11–z15 (trips ≤ 100 km), z11–z14, z11–z13, z10–z12, z10–z11 | 1.5 km each side, continuous |
| Origin and destination | corridor low zoom to z15 | 4 km radius (city grids, ring roads) |
| Each maneuver | z14–z15 (plus z13 on long trips) | 1.2 km radius, shrinking to 0.8 / 0.5 / 0.35 km on huge trips |

If even the leanest tier is over budget, the planner keeps both endpoints at full detail and spreads as many maneuvers as fit evenly along the route. Long trips skip the full-bbox Overpass graph query (it would time out); they store a road graph around the destination, fuel stations along the route, and places at both ends. The pack keeps the route geometry and maneuver points in `saved_routes`, and `metadata.route_plan` describes the chosen layers.

Measured with real OSRM routes (light + dark themes): Jataí → Brasília 529 km = 2,594 tiles (~44.5 MB estimate), Oiapoque → Chuí 5,541 km = 9,990 tiles (~171 MB estimate).

## Building from source

The server image is Python 3.12, FastAPI, and uvicorn. Nothing in the image compiles GEOS, GDAL, or PostGIS.

```bash
docker compose up -d --build
```

Backend tests:

```bash
cd backend
python3 -m venv .venv
. .venv/bin/activate
pip install -r requirements-dev.txt
pytest
```

The iOS app is Objective-C and C++11, built with Theos against the iPhoneOS 9.3 SDK (`$THEOS/sdks/iPhoneOS9.3.sdk`). This repository does not include that SDK.

```bash
cd ios
make package
```

`ios/Makefile` uses the recipe that links on Linux clang:

- `ARCHS = armv7`
- `TARGET = iphone:clang:9.3:9.0`
- `Maps3_CFLAGS` includes `-fobjc-arc -fno-modules -miphoneos-version-min=9.0`
- `Maps3_LDFLAGS = -stdlib=libc++ -lc++ -lc++abi`
- `Maps3_CODESIGN_FLAGS = -S`
- `MODULESFLAGS` is empty **after** the Theos application makefile, because the 9.3 SDK otherwise injects `-fmodules`

The `.deb` is written under `ios/packages/`.

Regenerate the app icon and launch images with `python3 ios/tools/make_assets.py`. Regenerate the seven string tables with `python3 ios/tools/build_strings.py`.

## Credits, third-party attributions, and license

Maps3 is Copyright (c) 2026 **yangrandeza** and is licensed under the [MIT License](LICENSE).

Third-party work is credited in [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md):

| Work | Use in Maps3 | License |
| --- | --- | --- |
| OpenStreetMap | Map data and standard tiles | ODbL, © OpenStreetMap contributors |
| OpenTopoMap | Topo tiles | CC-BY-SA 3.0 |
| Nominatim | Place search | API; server software is GPL-2.0 |
| Overpass API | Category search | API; server software is AGPL |
| OSRM | Online driving routes | BSD-2-Clause |
| Lucide | Sidebar and HUD icons | ISC |
| FastAPI | HTTP server | MIT |
| Pillow | Automotive dark tiles | MIT-CMU |
| SQLite | Packs and caches | Public domain |

The on-device bidirectional A* router is Maps3 code and is covered by the MIT License.
