# Third-party licenses

Maps3 is Copyright (c) 2026 yangrandeza and is released under the [MIT License](LICENSE).

The projects below are not part of the Maps3 copyright. Maps3 calls the network services over HTTP. The Lucide icons are the one third-party work shipped inside the iOS app.

## OpenStreetMap

Map data is © OpenStreetMap contributors and is available under the [Open Database License (ODbL)](https://opendatacommons.org/licenses/odbl/).

https://www.openstreetmap.org/copyright

Standard tiles are fetched from `https://tile.openstreetmap.org`. Please keep the © OpenStreetMap contributors credit on the map.

## OpenTopoMap

The OpenTopoMap style is © OpenTopoMap and is licensed [CC-BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/). The underlying map data remains © OpenStreetMap contributors.

https://opentopomap.org/about

## Nominatim

Search uses the [Nominatim](https://nominatim.org/) API, which geocodes OpenStreetMap data. Maps3 does not distribute the Nominatim server. Nominatim’s own software license is GPL-2.0.

## Overpass API

Place search uses the [Overpass API](https://wiki.openstreetmap.org/wiki/Overpass_API). Maps3 does not distribute the Overpass server. That server software is licensed under the GNU AGPL.

## OSRM

Online driving routes are requested from the [Open Source Routing Machine](https://project-osrm.org/), licensed under the [BSD-2-Clause License](https://github.com/Project-OSRM/osrm-backend/blob/master/LICENSE.TXT). Maps3 does not distribute OSRM.

When the server cannot be reached, the iPad uses Maps3’s own on-device bidirectional A* engine. That engine is part of Maps3 and is covered by the MIT License.

## Lucide Icons

Sidebar and HUD icons are rasterized from [Lucide](https://lucide.dev/) and are included under the ISC License:

```text
ISC License

Copyright (c) Lucide Contributors

Permission to use, copy, modify, and/or distribute this software for any
purpose with or without fee is hereby granted, provided that the above
copyright notice and this permission notice appear in all copies.

THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
```

https://github.com/lucide-icons/lucide/blob/main/LICENSE

## FastAPI

The Docker server is a [FastAPI](https://fastapi.tiangolo.com/) application, licensed under the MIT License.

https://github.com/fastapi/fastapi/blob/master/LICENSE

## Pillow

Dark map tiles are rendered with [Pillow](https://python-pillow.org/), licensed under the MIT-CMU license (the Historical Permission Notice and Disclaimer).

https://github.com/python-pillow/Pillow/blob/main/LICENSE

## SQLite

Packs, the on-device tile cache, and the server cache use [SQLite](https://www.sqlite.org/), which is in the public domain.

https://www.sqlite.org/copyright.html
