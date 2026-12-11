# Maps3

Mapas e navegação curva a curva auto-hospedados para o iPad 3 com jailbreak. Um servidor Docker pequeno faz proxy de tiles, busca, lugares e rotas. O iPad continua funcionando a partir de um único arquivo SQLite quando a rede cai.

Mantenedor: **yangrandeza**. Licença: MIT.

O Maps3 está traduzido por completo em sete idiomas:

| Código | Idioma | Voz |
| --- | --- | --- |
| `pt-BR` | Português (Brasil) | `pt-BR` |
| `en` | English | `en-US` |
| `es` | Español | `es-ES` |
| `fr` | Français | `fr-FR` |
| `de` | Deutsch | `de-DE` |
| `zh-Hans` | 中文（简体） | `zh-CN` |
| `ja` | 日本語 | `ja-JP` |

O iPad segue o idioma do sistema até você escolher outro em Ajustes. As instruções da rota usam o mesmo idioma pelo campo `lang` em `POST /api/v1/route`.

## Subir o servidor

Qualquer máquina com Docker serve, inclusive uma VPS de 1 CPU e 1 GB de RAM. Nesta pasta:

```bash
docker compose up -d
```

A API escuta na porta 8080. Confira:

```bash
curl -s http://127.0.0.1:8080/health
# {"status":"ok","version":"1.2.3"}
```

Os ajustes opcionais ficam no `.env` (veja `.env.example`). O Compose lê esse arquivo. Deixe `MAPS3_PASSWORD` vazio para um servidor aberto. Quando houver senha, o cliente envia `Authorization: Bearer <senha>` ou `X-Maps3-Password`. O `GET /health` continua aberto para o healthcheck do contêiner. Os dados ficam no volume `maps3-data` (`/data` dentro do contêiner).

Os tiles claros e `osm` vêm do OpenStreetMap (`https://tile.openstreetmap.org/{z}/{x}/{y}.png`). O tema escuro é o mesmo tile, redesenhado neste servidor para um mapa noturno e guardado em cache à parte: não há segundo fornecedor nem chave de API. `topo` usa o OpenTopoMap. Nominatim, Overpass e o OSRM público de demonstração são os padrões de busca, lugares e rota. Esses serviços têm as próprias regras de uso. Numa instalação movimentada, aponte `LIGHT_TILE_URL`, `TOPO_TILE_URL`, `NOMINATIM_URL`, `OVERPASS_URL` e `OSRM_URL` para instâncias suas. Se o Overpass público limitar a VPS, use um espelho, por exemplo `OVERPASS_URL=https://overpass.kumi.systems/api/interpreter`. As URLs de tile podem conter `{z}`, `{x}`, `{y}` e `{s}`.

| Variável | Padrão | Função |
| --- | --- | --- |
| `MAPS3_PASSWORD` | vazio | Senha compartilhada opcional |
| `TILE_CACHE_MAX_MB` | `512` | Cache em disco em `/data/cache` |
| `MAX_PACK_TILES` | `12000` | Maior pacote offline que a VPS constrói (todos os temas). Pacotes de área acima disso são recusados |
| `ROUTE_PACK_MAX_TILES` | `5000` | Orçamento por tema dos pacotes de rota adaptativos (nunca acima de `MAX_PACK_TILES`) |
| `PACK_RETRY_DELAY_MS` | `800` | Espera base antes de tentar de novo um tile que falhou |
| `GRAPH_MAX_SPAN_DEG` | `0.5` | Maior extensão com grafo viário completo; rotas longas guardam um grafo em volta do destino |
| `PACK_TILE_DELAY_MS` | `250` | Pausa entre downloads de tiles |
| `DATA_DIR` | `/data` | Pasta de cache e pacotes |

### Gerar a imagem

```bash
docker compose up -d --build
```

A imagem é Python 3.12, FastAPI e uvicorn, com um worker. Não há compilação de biblioteca de GIS.

## O que o servidor faz

```text
iPad  ----  Maps3 (FastAPI)  ----  tiles OpenStreetMap
                              ----  Nominatim
                              ----  Overpass
                              ----  OSRM
                              ----  /data/packs/*.maps3pack
```

| Método | Caminho | Função |
| --- | --- | --- |
| `GET` | `/health` | `{"status":"ok","version":"1.0.0"}` |
| `GET` | `/api/v1/tiles/{theme}/{z}/{x}/{y}.png` | `light`, `osm`, `dark` ou `topo`. O escuro é gerado aqui a partir do tile claro. |
| `GET` | `/api/v1/search?q=&lat=&lon=&limit=&lang=` | Lugares: `id`, `name`, `category`, `address`, `lat`, `lon` |
| `GET` | `/api/v1/pois?lat=&lon=&radius=&category=` | `fuel`, `food`, `tourism`, `health`, `parking` |
| `POST` | `/api/v1/route` | Rota de carro, geometria e passos traduzidos |
| `POST` | `/api/v1/packs/estimate` | Contagem de tiles e megabytes (pacotes de área: 400 acima do limite; rotas nunca são recusadas) |
| `POST` | `/api/v1/packs` | Começa a gerar um `.maps3pack` em segundo plano |
| `GET` | `/api/v1/packs` | Estado, progresso, tamanho, bbox |
| `GET` | `/api/v1/packs/{id}/download` | Arquivo com `Content-Length` e `Accept-Ranges` |
| `DELETE` | `/api/v1/packs/{id}` | Apaga um pacote |

Um corpo de rota:

```json
{
  "origin": {"lat": -23.55, "lon": -46.63},
  "destination": {"lat": -23.56, "lon": -46.64},
  "waypoints": [],
  "profile": "driving",
  "avoid": ["tolls"],
  "lang": "pt-BR"
}
```

`lang` aceita os sete códigos da tabela e aliases como `pt`, `zh-CN`, `ja-JP` e `en-US`. A resposta traz `distance_m`, `duration_s`, `geometry` em pares `[lat, lon]` e `steps` com manobra, modificador, rua, distância, duração, instrução e posição.

Uma estimativa ou um pacote usa `bbox` como `[oeste, sul, leste, norte]` ou `route_points` com `corridor_km`, além de `min_zoom`, `max_zoom` e `themes`. Pacotes de área acima de `MAX_PACK_TILES` são recusados antes de qualquer download, para uma VPS pequena não ficar sem memória.

Pacotes de rota (1.2.3) nunca são recusados, seja qual for a distância (15 km, Jataí → Brasília ~530 km ou Oiapoque → Chuí ~5.500 km). O app manda `route_points` e `maneuver_points` (origem, cada passo do OSRM, destino); sem `maneuver_points`, o servidor deduz as curvas da geometria. O planejador monta: visão geral z6+ ao longo da viagem, corredor contínuo da rodovia no maior nível que cabe (z11–z15 até 100 km, depois z11–z14, z11–z13, z10–z12...), zonas z14–z15 de 4 km na origem e no destino e de 1,2 km em cada manobra (trevo, rotatória, alça, saída). Se nem assim couber, as duas pontas ficam com detalhe total e o máximo de manobras possível é distribuído pela rota. Rotas longas não fazem a consulta Overpass do bbox inteiro: guardam grafo viário em volta do destino, postos ao longo da rota e lugares nas duas pontas.

Medido com rotas reais do OSRM (temas claro + escuro): Jataí → Brasília 529 km = 2.594 tiles (~44,5 MB), Oiapoque → Chuí 5.541 km = 9.990 tiles (~171 MB).

Cada `.maps3pack` é um banco SQLite:

- `metadata(name, value)` — id, título, bbox, zooms, temas, created_at
- `tiles(theme, z, x, y, data)` — PNGs
- `pois(id, osm_id, name, category, address, lat, lon)`
- `pois_fts` — índice FTS4 de conteúdo externo (`tokenize=unicode61`) para busca offline
- `saved_routes(id, name, json, created_at)`

## Aplicativo do iPad

O cliente é Objective-C para iOS 9.0–9.3.5, `armv7`, compilado com Theos. O alvo é o iPad 3 (Wi-Fi + Cellular): tela 1024×768 e 1 GB de RAM.

No mapa, os tiles vêm dos pacotes instalados, depois de `Documents/tile-cache.sqlite` (LRU de 64 MB) e, por último, do servidor. Na estrada, com sinal intermitente: se o pacote só tem um zoom menor naquele trecho, o app tenta o servidor por 3,5 s e, sem resposta, amplia o tile pai do pacote (overzoom), então zonas sem sinal nunca mostram quadrados brancos. Fora da rota, o recálculo tenta o servidor rapidamente, depois o grafo offline de um pacote, e nunca apaga a rota ativa. O tema pode seguir o nascer e o pôr do sol na posição do GPS, ou ficar em Claro ou Escuro. Uma barra fixa tem Busca, Postos, Comida, Turismo, Saúde, Estacionar, Favoritos, Mapas offline e Ajustes. Os botões têm pelo menos 60 pontos.

A navegação desenha a rota, mantém a tela acesa e mostra velocidade, altitude, distância, chegada e a próxima manobra. A mais de 35 metros da linha, o app recalcula quando o servidor responde e, sem rede, mantém a rota salva com um aviso. A voz usa `AVSpeechSynthesizer`, começa desligada e escolhe a etiqueta da tabela acima.

Em Ajustes, informe a URL do servidor (por exemplo `http://192.168.0.10:8080`), a senha opcional e toque em Testar conexão. A lista de idiomas tem Automático e os sete idiomas.

Os mapas offline podem ser gerados da área visível ou do corredor da rota ativa. O iPad mostra a estimativa e baixa com `NSURLSessionDownloadTask`.

### Compilar com Theos

É preciso o Theos e o SDK iPhoneOS 9.3 (`$THEOS/sdks/iPhoneOS9.3.sdk`).

```bash
cd ios
make package
```

O `ios/Makefile` está preso à receita que compila no Linux com esse SDK:

- `ARCHS = armv7`
- `TARGET = iphone:clang:9.3:9.0`
- `Maps3_CFLAGS` inclui `-fobjc-arc -fno-modules -miphoneos-version-min=9.0`
- `Maps3_CODESIGN_FLAGS = -S`
- `MODULESFLAGS` fica vazio **depois** do makefile de aplicação do Theos, porque o SDK 9.3 injeta `-fmodules` e esses module maps quebram no clang do Linux

O id do pacote é `com.yangrandeza.maps3`. Instale o `.deb` de `ios/packages/` no iPad. A compilação Theos acontece numa máquina que tenha o SDK 9.3; este repositório não inclui esse SDK.

Ícones e imagens de abertura já estão em `ios/Resources/`. Gere de novo com `python3 ios/tools/make_assets.py`. Gere as tabelas de texto com `python3 ios/tools/build_strings.py`.

## Testes

```bash
cd backend
python3 -m venv .venv
. .venv/bin/activate
pip install -r requirements-dev.txt
pytest
```

A suíte cobre saúde, autenticação, cache de tiles, normalização de busca e POI, rotas nos sete idiomas, limites de pacote e o esquema `.maps3pack` com FTS4.

## Pastas

```text
backend/app     serviço FastAPI
ios/            aplicativo Theos
docker-compose.yml
```

Os dados dos tiles padrão são © colaboradores do OpenStreetMap. O OpenTopoMap usa dados © colaboradores do OpenStreetMap e estilo © OpenTopoMap. Mantenha esse crédito no mapa.

O guia completo, com créditos e licenças, está em `README.md`. Maps3 é Copyright (c) 2026 yangrandeza, licença MIT (`LICENSE`). As atribuições de terceiros estão em `THIRD_PARTY_LICENSES.md`.
