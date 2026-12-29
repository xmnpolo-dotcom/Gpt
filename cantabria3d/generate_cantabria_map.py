#!/usr/bin/env python3
"""Build a compact, real Cantabria road/terrain dataset for VitaVehicle.

Sources:
- OpenStreetMap contributors (ODbL): roads and building footprints.
- SRTM 1-arc-second HGT tiles via the public Tilezen/AWS Terrain Tiles dataset: terrain heights.
- OSRM demo routing service: drivable route based on OpenStreetMap.
"""
from __future__ import annotations

import json
import math
import random
import gzip
from array import array
import sys
import time
from io import BytesIO
from PIL import Image, ImageDraw, ImageFont
import urllib.error
import socket
import urllib.parse
import urllib.request
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor, as_completed

MIN_LAT, MAX_LAT = 42.75, 43.56
MIN_LON, MAX_LON = -4.85, -3.15
ORIGIN_LAT, ORIGIN_LON = 43.37, -3.92
GRID_W, GRID_H = 2048, 1280
USER_AGENT = "VitaVehicle-Cantabria/0.2 (OpenStreetMap/Copernicus map build)"

# El recorrido comienza en Santander; el resto de paradas queda conectado en orden.
STOPS = [
    ("Santander", 43.4620, -3.8100),
    ("Solares", 43.3880, -3.7130),
    ("Peña Cabarga", 43.3660, -3.7650),
    ("Cabárceno", 43.3530, -3.8200),
    ("Torrelavega", 43.3500, -4.0470),
    ("Polanco", 43.3840, -4.0160),
    ("Los Corrales de Buelna", 43.2632, -4.0674),
]

def request_json(url: str, data: bytes | None = None, timeout: int = 120):
    headers = {"User-Agent": USER_AGENT, "Accept": "application/json"}
    if data is not None:
        headers["Content-Type"] = "application/x-www-form-urlencoded"
    last_error = None
    for attempt in range(6):
        try:
            req = urllib.request.Request(url, data=data, headers=headers)
            with urllib.request.urlopen(req, timeout=timeout) as response:
                return json.loads(response.read().decode("utf-8"))
        except urllib.error.HTTPError as exc:
            last_error = exc
            if exc.code not in (429, 500, 502, 503, 504) or attempt == 5:
                raise
            retry_after = exc.headers.get("Retry-After")
            try:
                wait = float(retry_after) if retry_after else 10.0 * (2 ** attempt)
            except ValueError:
                wait = 10.0 * (2 ** attempt)
            print(f"Servicio limitado ({exc.code}); reintento en {wait:.0f} s.")
            time.sleep(wait)
        except (urllib.error.URLError, TimeoutError, socket.timeout) as exc:
            last_error = exc
            if attempt == 5:
                raise
            wait = min(90.0, 10.0 * (2 ** attempt))
            print(f"Corte/tiempo de espera de red; reintento {attempt + 2}/6 en {wait:.0f} s: {exc}")
            time.sleep(wait)
    raise RuntimeError(f"No se pudo descargar {url}: {last_error}")

def to_local(lat: float, lon: float) -> tuple[float, float]:
    x = (lon - ORIGIN_LON) * 111320.0 * math.cos(math.radians(ORIGIN_LAT))
    z = (lat - ORIGIN_LAT) * 111132.0
    return round(x, 2), round(z, 2)

def overpass_roads_and_buildings():
    bbox = f"{MIN_LAT},{MIN_LON},{MAX_LAT},{MAX_LON}"
    query = (
        '[out:json][timeout:150];('
        f'way["highway"~"^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link|footway|pedestrian|cycleway|steps|path|track)$"]({bbox});'
        f'way["building"]({bbox});'
        f'way["landuse"~"^(forest|residential|industrial|farmland|meadow|grass|orchard|cemetery|recreation_ground|commercial|retail)$"]({bbox});'
        f'way["natural"~"^(wood|water|wetland|scrub|grassland)$"]({bbox});'
        ');out body geom;'
    )
    endpoints = [
        "https://overpass-api.de/api/interpreter",
        "https://overpass.kumi.systems/api/interpreter",
        "https://overpass.private.coffee/api/interpreter",
    ]
    body = urllib.parse.urlencode({"data": query}).encode("ascii")
    last_error = None
    for endpoint in endpoints:
        for attempt in range(2):
            try:
                payload = request_json(endpoint, body, timeout=180)
                elements = payload.get("elements", [])
                roads, buildings, landcover = [], [], []
                for item in elements:
                    geometry = item.get("geometry", [])
                    if len(geometry) < 2:
                        continue
                    tags = item.get("tags", {})
                    points = [to_local(p["lat"], p["lon"]) for p in geometry]
                    if "highway" in tags:
                        roads.append({
                            "type": tags.get("highway", "residential"),
                            "name": tags.get("name", tags.get("ref", "")),
                            "points": points,
                        })
                    elif "building" in tags and len(points) >= 4 and points[0] == points[-1]:
                        xs = [p[0] for p in points[:-1]]
                        zs = [p[1] for p in points[:-1]]
                        width, depth = max(xs) - min(xs), max(zs) - min(zs)
                        area = width * depth
                        if 3.0 <= width <= 70.0 and 3.0 <= depth <= 70.0 and 12.0 <= area <= 2500.0:
                            try:
                                levels = float(tags.get("building:levels", 0))
                            except (TypeError, ValueError):
                                levels = 0.0
                            try:
                                height = float(str(tags.get("height", "")).replace(" m", "").replace("m", ""))
                            except (TypeError, ValueError):
                                height = 0.0
                            if height <= 0:
                                height = max(4.0, levels * 3.0) if levels > 0 else (7.0 if tags.get("building") in ("house", "detached", "residential") else 10.0)
                            buildings.append({
                                "center": [round((min(xs) + max(xs)) / 2, 2), round((min(zs) + max(zs)) / 2, 2)],
                                "size": [round(width, 2), round(depth, 2)],
                                "footprint": [[round(px, 2), round(pz, 2)] for px, pz in points[:-1]],
                                "height": round(min(height, 45.0), 1),
                                "levels": tags.get("building:levels", ""),
                                "min_height": tags.get("min_height", "0"),
                                "kind": tags.get("building", "yes"),
                                "roof_shape": tags.get("roof:shape", "gabled" if tags.get("building") in ("house", "detached", "residential") else "flat"),
                                "roof_height": tags.get("roof:height", ""),
                                "roof_colour": tags.get("roof:colour", tags.get("roof:color", "")),
                                "facade_colour": tags.get("building:colour", tags.get("building:color", "")),
                                "facade_material": tags.get("building:material", ""),
                            })
                    elif ("landuse" in tags or "natural" in tags) and len(points) >= 4 and points[0] == points[-1]:
                        xs = [p[0] for p in points[:-1]]
                        zs = [p[1] for p in points[:-1]]
                        width, depth = max(xs) - min(xs), max(zs) - min(zs)
                        if width >= 15.0 and depth >= 15.0:
                            landcover.append({
                                "kind": tags.get("landuse", tags.get("natural", "grass")),
                                "points": [[round(px, 2), round(pz, 2)] for px, pz in points[:-1]],
                            })
                print(f"OSM: {len(roads)} carreteras, {len(buildings)} edificios y {len(landcover)} zonas de terreno.")
                return roads, buildings, landcover
            except Exception as exc:
                last_error = exc
                print(f"Overpass {endpoint} intento {attempt + 1}: {exc}")
                time.sleep(2 + attempt * 3)
    print(f"AVISO: Overpass no disponible ({last_error}); se conservará la ruta real de OSRM.")
    return [], [], []

def fetch_osrm_route():
    coordinates = ";".join(f"{lon},{lat}" for _, lat, lon in STOPS)
    url = (
        "https://router.project-osrm.org/route/v1/driving/" + coordinates
        + "?overview=full&geometries=geojson&steps=false"
    )
    payload = request_json(url, timeout=90)
    routes = payload.get("routes", [])
    if not routes:
        raise RuntimeError(f"OSRM no devolvió ruta: {payload}")
    raw = routes[0]["geometry"]["coordinates"]
    route = [to_local(lat, lon) for lon, lat in raw]
    print(f"OSRM: ruta real de {len(route)} puntos, {routes[0]['distance'] / 1000:.1f} km.")
    return route, routes[0]["distance"]

def download_srtm_tile(tile_lat: int, tile_lon: int):
    ns = "N" if tile_lat >= 0 else "S"
    ew = "E" if tile_lon >= 0 else "W"
    folder = f"{ns}{abs(tile_lat):02d}"
    filename = f"{ns}{abs(tile_lat):02d}{ew}{abs(tile_lon):03d}"
    url = f"https://elevation-tiles-prod.s3.amazonaws.com/skadi/{folder}/{filename}.hgt.gz"
    last_error = None
    for attempt in range(5):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            with urllib.request.urlopen(req, timeout=180) as response:
                compressed = response.read()
            raw = gzip.decompress(compressed)
            values = array("h")
            values.frombytes(raw)
            if sys.byteorder == "little":
                values.byteswap()
            side = math.isqrt(len(values))
            if side * side != len(values) or side < 1201:
                raise RuntimeError(f"Tamaño HGT inesperado para {filename}: {len(values)} muestras")
            print(f"SRTM {filename}: {side} x {side} muestras descargadas.")
            return values, side
        except Exception as exc:
            last_error = exc
            if attempt == 4:
                raise
            wait = 5 * (attempt + 1)
            print(f"No se pudo descargar {filename}; reintento en {wait}s: {exc}")
            time.sleep(wait)
    raise RuntimeError(f"No se pudo descargar la tesela {filename}: {last_error}")

def srtm_height(lat: float, lon: float, tiles: dict) -> float:
    tile_lat = math.floor(lat)
    tile_lon = math.floor(lon)
    values, side = tiles[(tile_lat, tile_lon)]
    intervals = side - 1
    row = min(max((tile_lat + 1.0 - lat) * intervals, 0.0), float(intervals))
    col = min(max((lon - tile_lon) * intervals, 0.0), float(intervals))
    r0 = int(math.floor(row))
    c0 = int(math.floor(col))
    r1 = min(r0 + 1, intervals)
    c1 = min(c0 + 1, intervals)
    fr = row - r0
    fc = col - c0
    raw_samples = [
        values[r0 * side + c0],
        values[r0 * side + c1],
        values[r1 * side + c0],
        values[r1 * side + c1],
    ]
    samples = [0.0 if value == -32768 else float(value) for value in raw_samples]
    top = samples[0] * (1.0 - fc) + samples[1] * fc
    bottom = samples[2] * (1.0 - fc) + samples[3] * fc
    return max(0.0, top * (1.0 - fr) + bottom * fr)

def fetch_elevation_grid():
    lats = [MIN_LAT + (MAX_LAT - MIN_LAT) * row / (GRID_H - 1) for row in range(GRID_H)]
    lons = [MIN_LON + (MAX_LON - MIN_LON) * col / (GRID_W - 1) for col in range(GRID_W)]
    tile_keys = sorted({(math.floor(lat), math.floor(lon)) for lat in lats for lon in lons})
    tiles = {}
    for tile_lat, tile_lon in tile_keys:
        tiles[(tile_lat, tile_lon)] = download_srtm_tile(tile_lat, tile_lon)
    elevations = []
    for row, lat in enumerate(lats):
        for lon in lons:
            elevations.append(round(srtm_height(lat, lon, tiles), 1))
        if row % 16 == 0 or row == GRID_H - 1:
            print(f"Malla SRTM: {row + 1}/{GRID_H} filas procesadas.")
    return elevations

def _web_mercator(lat: float, lon: float) -> tuple[float, float]:
    radius = 6378137.0
    x = radius * math.radians(lon)
    lat_rad = math.radians(max(min(lat, 85.0), -85.0))
    y = radius * math.log(math.tan(math.pi / 4.0 + lat_rad / 2.0))
    return x, y

def download_pnoa_orthophoto(output_path: Path) -> bool:
    """Download a real PNOA aerial-image mosaic for the Cantabria play area."""
    x_min, y_min = _web_mercator(MIN_LAT, MIN_LON)
    x_max, y_max = _web_mercator(MAX_LAT, MAX_LON)
    x_mid = (x_min + x_max) * 0.5
    y_mid = (y_min + y_max) * 0.5
    quadrants = [
        (x_min, y_mid, x_mid, y_max, 0, 0),
        (x_mid, y_mid, x_max, y_max, 4096, 0),
        (x_min, y_min, x_mid, y_mid, 0, 3072),
        (x_mid, y_min, x_max, y_mid, 4096, 3072),
    ]
    mosaic = Image.new("RGB", (8192, 6144), (105, 125, 100))
    endpoint = "https://www.ign.es/wms-inspire/pnoa-ma"
    for index, (left, bottom, right, top, dest_x, dest_y) in enumerate(quadrants, start=1):
        params = urllib.parse.urlencode({
            "SERVICE": "WMS", "REQUEST": "GetMap", "VERSION": "1.3.0",
            "LAYERS": "OI.OrthoimageCoverage", "STYLES": "default",
            "CRS": "EPSG:3857", "BBOX": f"{left:.3f},{bottom:.3f},{right:.3f},{top:.3f}",
            "WIDTH": "4096", "HEIGHT": "3072", "FORMAT": "image/jpeg",
        })
        url = endpoint + "?" + params
        last_error = None
        image = None
        for attempt in range(4):
            try:
                req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "image/jpeg"})
                with urllib.request.urlopen(req, timeout=180) as response:
                    raw = response.read()
                image = Image.open(BytesIO(raw)).convert("RGB")
                if image.size != (4096, 3072):
                    image = image.resize((4096, 3072), Image.Resampling.LANCZOS)
                break
            except Exception as exc:
                last_error = exc
                wait = 5 * (attempt + 1)
                print(f"PNOA cuadrante {index}/4 falló; reintento en {wait}s: {exc}")
                time.sleep(wait)
        if image is None:
            print(f"AVISO: PNOA no disponible ({last_error}); se usará la malla de terreno sin ortofoto.")
            return False
        mosaic.paste(image, (dest_x, dest_y))
        print(f"Ortofoto PNOA: cuadrante {index}/4 descargado.")
    output_path.parent.mkdir(parents=True, exist_ok=True)
    mosaic.save(output_path, format="JPEG", quality=88, optimize=True, progressive=True)
    print(f"Mosaico aéreo PNOA guardado: {output_path} ({output_path.stat().st_size / 1024 / 1024:.1f} MB)")
    return True
def fill_pnoa_nodata_with_landcover(image_path: Path, elevations, landcover, bounds):
    """Fill only white/no-data PNOA pixels with SRTM + OSM land-cover colours."""
    from PIL import ImageChops, ImageFilter

    if not image_path.is_file():
        return
    min_x, min_z, max_x, max_z = [float(v) for v in bounds]
    span_x = max(max_x - min_x, 1.0)
    span_z = max(max_z - min_z, 1.0)

    fallback = Image.new("RGB", (GRID_W, GRID_H))
    pixels = fallback.load()
    for row in range(GRID_H):
        for col in range(GRID_W):
            elevation = float(elevations[row * GRID_W + col])
            if elevation < 2.0:
                base = (48, 101, 126)
            elif elevation < 100.0:
                base = (80, 119, 61)
            elif elevation < 300.0:
                base = (86, 132, 67)
            elif elevation < 600.0:
                base = (111, 139, 77)
            else:
                base = (139, 145, 111)
            variation = ((col * 37 + row * 19) % 9) - 4
            pixels[col, row] = tuple(max(0, min(255, channel + variation)) for channel in base)

    cover = Image.new("RGBA", (GRID_W, GRID_H), (0, 0, 0, 0))
    draw = ImageDraw.Draw(cover)
    cover_colours = {
        "forest": (37, 83, 39, 210), "wood": (37, 83, 39, 210),
        "wetland": (60, 104, 85, 205), "scrub": (70, 111, 53, 185),
        "farmland": (145, 151, 77, 190), "orchard": (111, 137, 65, 195),
        "meadow": (119, 151, 82, 190), "grass": (103, 143, 72, 185),
        "grassland": (103, 143, 72, 185), "residential": (142, 135, 116, 145),
        "industrial": (112, 115, 113, 185), "commercial": (128, 128, 119, 175),
        "retail": (128, 128, 119, 175), "water": (45, 105, 139, 225),
        "cemetery": (58, 103, 62, 200), "recreation_ground": (67, 128, 65, 190),
    }
    for item in landcover:
        points = item.get("points", [])
        if len(points) < 3:
            continue
        polygon = []
        for point in points:
            x = int(round((float(point[0]) - min_x) / span_x * (GRID_W - 1)))
            y = int(round((max_z - float(point[1])) / span_z * (GRID_H - 1)))
            polygon.append((x, y))
        kind = str(item.get("kind", "grass"))
        draw.polygon(polygon, fill=cover_colours.get(kind, (99, 135, 71, 165)))

    fallback = Image.alpha_composite(fallback.convert("RGBA"), cover).convert("RGB")
    fallback = fallback.resize((8192, 6144), Image.Resampling.LANCZOS)
    original = Image.open(image_path).convert("RGB")
    if original.size != fallback.size:
        fallback = fallback.resize(original.size, Image.Resampling.LANCZOS)

    red, green, blue = original.split()
    minimum = ImageChops.darker(ImageChops.darker(red, green), blue)
    maximum = ImageChops.lighter(ImageChops.lighter(red, green), blue)
    chroma = ImageChops.subtract(maximum, minimum)
    bright_mask = minimum.point(lambda value: 255 if value >= 248 else 0)
    neutral_mask = chroma.point(lambda value: 255 if value <= 12 else 0)
    mask = ImageChops.multiply(bright_mask, neutral_mask)
    missing_pixels = sum(1 for value in mask.resize((512, 384)).getdata() if value > 128)
    mask = mask.filter(ImageFilter.GaussianBlur(radius=9))
    original.paste(fallback, (0, 0), mask)
    original.save(image_path, format="JPEG", quality=91, optimize=True, progressive=True)
    print(f"PNOA: huecos blancos rellenados con relieve SRTM y usos del suelo OSM (muestra de {missing_pixels} celdas).")


def download_pnoa_detail_patches(output_dir: Path, route):
    """Download a 4K PNOA grid over the complete current Cantabria play rectangle."""
    output_dir.mkdir(parents=True, exist_ok=True)
    patches = []
    patch_size_m = 2500.0
    spacing_m = 2300.0
    half = patch_size_m * 0.5
    endpoint = "https://www.ign.es/wms-inspire/pnoa-ma"

    min_x, min_z = to_local(MIN_LAT, MIN_LON)
    max_x, max_z = to_local(MAX_LAT, MAX_LON)
    columns = max(2, math.ceil((max_x - min_x - patch_size_m) / spacing_m) + 1)
    rows = max(2, math.ceil((max_z - min_z - patch_size_m) / spacing_m) + 1)
    centers = []
    for row in range(rows):
        for col in range(columns):
            cx = min_x + half + col * spacing_m
            cz = min_z + half + row * spacing_m
            lat = ORIGIN_LAT + cz / 111132.0
            lon = ORIGIN_LON + cx / (111320.0 * math.cos(math.radians(ORIGIN_LAT)))
            centers.append((f"Sector {col + 1}-{row + 1}", lat, lon, cx, cz))
    print(f"PNOA Cantabria ampliada: cuadrícula de {columns} x {rows} = {len(centers)} teselas 4K.")

    def fetch_one(index: int, name: str, lat: float, lon: float, cx: float, cz: float):
        filename = f"pnoa_ultra_{index:04d}.jpg"
        image_path = output_dir / filename
        if image_path.is_file() and image_path.stat().st_size > 100_000:
            try:
                with Image.open(image_path) as cached_image:
                    if cached_image.format == "JPEG" and cached_image.size == (4096, 4096):
                        cached_image.verify()
                        return {
                            "name": name, "center": [round(cx, 2), round(cz, 2)],
                            "size": [patch_size_m, patch_size_m], "file": filename,
                            "resolution_m_per_pixel": round(patch_size_m / 4096.0, 3),
                        }
            except Exception:
                pass
            image_path.unlink(missing_ok=True)

        center_x, center_y = _web_mercator(lat, lon)
        params = urllib.parse.urlencode({
            "SERVICE": "WMS", "REQUEST": "GetMap", "VERSION": "1.3.0",
            "LAYERS": "OI.OrthoimageCoverage", "STYLES": "default",
            "CRS": "EPSG:3857",
            "BBOX": f"{center_x - half:.3f},{center_y - half:.3f},{center_x + half:.3f},{center_y + half:.3f}",
            "WIDTH": "4096", "HEIGHT": "4096", "FORMAT": "image/jpeg",
        })
        url = endpoint + "?" + params
        last_error = None
        for attempt in range(6):
            try:
                req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "image/jpeg"})
                with urllib.request.urlopen(req, timeout=110) as response:
                    raw = response.read()
                image = Image.open(BytesIO(raw))
                if image.format != "JPEG" or image.size != (4096, 4096):
                    raise RuntimeError(f"El IGN no devolvió un JPEG 4K exacto para {name}: {image.format} {image.size}")
                image.verify()
                # Conservar exactamente los bytes JPEG recibidos del servicio PNOA:
                # no redimensionar ni volver a comprimir las teselas de detalle.
                image_path.write_bytes(raw)
                return {
                    "name": name, "center": [round(cx, 2), round(cz, 2)],
                    "size": [patch_size_m, patch_size_m], "file": filename,
                    "resolution_m_per_pixel": round(patch_size_m / 4096.0, 3),
                }
            except Exception as exc:
                last_error = exc
                if attempt < 5:
                    wait = min(120, 15 * (2 ** attempt))
                    print(f"PNOA tesela {name}: reintento {attempt + 2}/6 en {wait}s ({exc})")
                    time.sleep(wait)
        print(f"AVISO: no se pudo descargar la tesela PNOA {name}: {last_error}")
        return None

    # El WMS del IGN responde con HTTP 500 si recibe demasiadas peticiones simultáneas.\n    # Dos conexiones y reintentos largos permiten completar las teselas que fallaron sin saltárselas.\n    with ThreadPoolExecutor(max_workers=2) as executor:
        futures = {
            executor.submit(fetch_one, index, name, lat, lon, cx, cz): (index, name)
            for index, (name, lat, lon, cx, cz) in enumerate(centers)
        }
        for future in as_completed(futures):
            patch = future.result()
            if patch is not None:
                patches.append(patch)
                if len(patches) % 12 == 0:
                    print(f"PNOA: {len(patches)}/{len(centers)} teselas de 4K listas.")
    patches.sort(key=lambda patch: int(Path(patch["file"]).stem.rsplit("_", 1)[1]))
    print(f"Ortofotos PNOA del mapa completo: {len(patches)}/{len(centers)}.")
    return patches


def generate_surface_textures(output_dir: Path):
    """Create small seamless PBR-style textures for road, paving, plaster and roof surfaces."""
    output_dir.mkdir(parents=True, exist_ok=True)
    rng = random.Random(4172026)
    size = 256

    asphalt = Image.new("RGB", (size, size))
    ap = asphalt.load()
    for y in range(size):
        for x in range(size):
            noise = rng.gauss(0.0, 7.0)
            grain = rng.choice((-12, -7, -3, 0, 2, 4, 7, 11))
            base = int(max(18, min(88, 48 + noise + grain)))
            ap[x, y] = (base, base + rng.randint(0, 3), base + rng.randint(1, 5))
    asphalt.save(output_dir / "cantabria_asphalt.png", optimize=True)

    paving = Image.new("RGB", (size, size), (88, 91, 91))
    pp = paving.load()
    tile = 64
    for y in range(size):
        for x in range(size):
            row = y // tile
            col = (x // tile + (row % 2)) % (size // tile)
            local_x = x % tile
            local_y = y % tile
            if local_x < 3 or local_y < 3:
                pp[x, y] = (65, 68, 68)
            else:
                variation = rng.randint(-13, 13)
                base = 125 + variation + ((col * 5 + row * 3) % 9)
                pp[x, y] = (max(0, min(255, base)), max(0, min(255, base + 1)), max(0, min(255, base + 2)))
    paving.save(output_dir / "cantabria_paving.png", optimize=True)

    plaster = Image.new("RGB", (size, size))
    fp = plaster.load()
    for y in range(size):
        for x in range(size):
            noise = rng.randint(-8, 8)
            vertical_weather = int(3.0 * math.sin(x * 0.055) + 2.0 * math.sin(y * 0.025))
            base = 188 + noise + vertical_weather
            fp[x, y] = (max(0, min(255, base)), max(0, min(255, base - 4)), max(0, min(255, base - 12)))
    plaster.save(output_dir / "cantabria_plaster.png", optimize=True)

    leaves = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ld = ImageDraw.Draw(leaves)
    leaf_palette = [(43, 91, 35, 245), (55, 112, 42, 245), (79, 126, 48, 245), (31, 78, 40, 245), (104, 139, 55, 235)]
    for _ in range(900):
        x = rng.randint(-10, size - 5)
        y = rng.randint(-10, size - 5)
        leaf_w = rng.randint(4, 10)
        leaf_h = rng.randint(8, 17)
        color = rng.choice(leaf_palette)
        ld.ellipse((x, y, x + leaf_w, y + leaf_h), fill=color, outline=(23, 58, 28, 180), width=1)
        if leaf_h >= 11:
            vein_x = x + leaf_w // 2
            ld.line((vein_x, y + 2, vein_x, y + leaf_h - 2), fill=(158, 177, 94, 180), width=1)
    leaves.save(output_dir / "cantabria_leaves.png", optimize=True)

    roof = Image.new("RGB", (size, size))
    rp = roof.load()
    for y in range(size):
        for x in range(size):
            row = y // 18
            stagger = 9 if row % 2 else 0
            tile_x = (x + stagger) % 36
            if y % 18 < 2 or tile_x < 2:
                rp[x, y] = (74, 39, 31)
            else:
                noise = rng.randint(-11, 11)
                rp[x, y] = (max(0, min(255, 151 + noise)), max(0, min(255, 66 + noise // 2)), max(0, min(255, 48 + noise // 3)))
    roof.save(output_dir / "cantabria_roof_tiles.png", optimize=True)

    dial = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
    draw = ImageDraw.Draw(dial)
    draw.ellipse((6, 6, 250, 250), fill=(8, 15, 23, 224), outline=(190, 208, 219, 255), width=5)
    draw.ellipse((17, 17, 239, 239), outline=(72, 96, 111, 240), width=3)
    draw.arc((27, 27, 229, 229), start=135, end=405, fill=(230, 238, 241, 255), width=7)
    font = ImageFont.load_default()
    for tick in range(27):
        ratio = tick / 26.0
        angle = math.radians(135.0 + ratio * 270.0)
        outer = 112.0
        inner = 91.0 if tick % 2 == 0 else 99.0
        x1 = 128 + math.cos(angle) * outer
        y1 = 128 + math.sin(angle) * outer
        x2 = 128 + math.cos(angle) * inner
        y2 = 128 + math.sin(angle) * inner
        tick_color = (242, 82, 67, 255) if ratio > 0.78 else (234, 241, 242, 255)
        draw.line((x1, y1, x2, y2), fill=tick_color, width=3 if tick % 2 == 0 else 2)
        if tick % 2 == 0:
            label = str(tick * 10)
            tx = 128 + math.cos(angle) * 73
            ty = 128 + math.sin(angle) * 73
            box = draw.textbbox((0, 0), label, font=font)
            draw.text((tx - (box[2] - box[0]) / 2, ty - (box[3] - box[1]) / 2), label, font=font, fill=(223, 233, 239, 255))
    draw.text((104, 151), "km/h", font=font, fill=(190, 210, 220, 255))
    dial.save(output_dir / "cantabria_gauge.png", optimize=True)

    needle = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
    nd = ImageDraw.Draw(needle)
    nd.line((128, 187, 128, 47), fill=(244, 62, 53, 255), width=5)
    nd.polygon([(128, 36), (119, 62), (137, 62)], fill=(248, 77, 62, 255))
    nd.ellipse((116, 175, 140, 199), fill=(195, 207, 215, 255), outline=(25, 34, 41, 255), width=4)
    needle.save(output_dir / "cantabria_needle.png", optimize=True)
    print("Texturas PBR y velocímetro generados: asfalto, adoquín, enfoscado, teja y HUD.")

def generate_route_minimap(output_dir: Path, route):
    """Draw a compact route overview with the seven requested Cantabria stops."""
    output_dir.mkdir(parents=True, exist_ok=True)
    image = Image.new("RGBA", (256, 256), (7, 16, 25, 238))
    from PIL import ImageDraw, ImageFont
    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle((3, 3, 252, 252), radius=25, fill=(8, 20, 31, 235), outline=(91, 131, 150, 255), width=4)
    min_x, min_z = to_local(MIN_LAT, MIN_LON)
    max_x, max_z = to_local(MAX_LAT, MAX_LON)
    def pixel(point):
        x, z = point
        px = 18 + (x - min_x) / max(max_x - min_x, 1.0) * 220
        py = 238 - (z - min_z) / max(max_z - min_z, 1.0) * 220
        return int(px), int(py)
    # Cartographic coordinate grid, softly visible behind the route.
    for step in range(1, 5):
        x = 18 + step * 44
        y = 18 + step * 44
        draw.line((x, 18, x, 238), fill=(42, 66, 79, 120), width=1)
        draw.line((18, y, 238, y), fill=(42, 66, 79, 120), width=1)
    route_pixels = [pixel(p) for p in route]
    if len(route_pixels) >= 2:
        draw.line(route_pixels, fill=(24, 195, 220, 255), width=5, joint="curve")
        draw.line(route_pixels, fill=(160, 247, 249, 220), width=1, joint="curve")
    font = ImageFont.load_default()
    for index, (name, lat, lon) in enumerate(STOPS):
        px, py = pixel(to_local(lat, lon))
        color = (245, 180, 61, 255) if index == 0 else (238, 246, 245, 255)
        draw.ellipse((px - 5, py - 5, px + 5, py + 5), fill=color, outline=(8, 22, 30, 255), width=2)
        short = name if len(name) <= 11 else name[:10] + "."
        label_y = py + 7 if py < 196 else py - 17
        draw.text((max(10, min(px + 7, 176)), label_y), short, font=font, fill=(213, 230, 238, 255))
    draw.text((19, 12), "N", font=font, fill=(238, 245, 247, 255))
    draw.polygon([(24, 30), (19, 43), (29, 43)], fill=(248, 83, 66, 255))
    image.save(output_dir / "cantabria_minimap.png", optimize=True)

def main():
    out = Path(__file__).resolve().parent / "map_data.json"
    roads, buildings, landcover = overpass_roads_and_buildings()
    route, route_distance = fetch_osrm_route()
    # Keep real OSM buildings around the actual driving corridor, not an arbitrary
    # first-N slice of Overpass IDs (which can leave the starting town empty).
    route_samples = route[::max(1, len(route) // 500)]
    if route and (not route_samples or route_samples[-1] != route[-1]):
        route_samples.append(route[-1])
    def distance_to_route(building):
        cx, cz = building["center"]
        return min((cx - rx) ** 2 + (cz - rz) ** 2 for rx, rz in route_samples)
    buildings = [
        b for b in buildings
        if distance_to_route(b) <= 2200.0 ** 2
    ]
    buildings.sort(key=distance_to_route)
    buildings = buildings[:10000]
    print(f"Edificios OSM dentro del corredor de conducción: {len(buildings)}.")
    if not roads:
        roads = [{"type": "primary", "name": "Ruta principal Cantabria", "points": route}]
    elevations = fetch_elevation_grid()
    output_dir = Path(__file__).resolve().parent
    generate_surface_textures(output_dir)
    pnoa_path = output_dir / "pnoa_cantabria.jpg"
    has_pnoa = download_pnoa_orthophoto(pnoa_path)
    bounds = [*to_local(MIN_LAT, MIN_LON), *to_local(MAX_LAT, MAX_LON)]
    if has_pnoa:
        fill_pnoa_nodata_with_landcover(pnoa_path, elevations, landcover, bounds)
    pnoa_patches = download_pnoa_detail_patches(output_dir, route)
    generate_route_minimap(output_dir, route)
    min_x, min_z = to_local(MIN_LAT, MIN_LON)
    max_x, max_z = to_local(MAX_LAT, MAX_LON)
    data = {
        "source": "OpenStreetMap contributors (ODbL); SRTM 1-arc-second via Tilezen/AWS Terrain Tiles; OSRM",
        "origin": [ORIGIN_LAT, ORIGIN_LON],
        "bounds": [min_x, min_z, max_x, max_z],
        "grid": {"width": GRID_W, "height": GRID_H, "elevations": elevations},
        "roads": roads,
        "buildings": buildings,
        "landcover": landcover,
        "has_pnoa_orthophoto": has_pnoa,
        "pnoa_patches": pnoa_patches,
        "route": route,
        "route_distance_m": round(route_distance, 1),
        "places": [{"name": name, "position": list(to_local(lat, lon))} for name, lat, lon in STOPS],
        "start": list(to_local(STOPS[0][1], STOPS[0][2])),
    }
    out.write_text(json.dumps(data, separators=(",", ":"), ensure_ascii=False), encoding="utf-8")
    print(f"Mapa guardado: {out} ({out.stat().st_size / 1024:.0f} KB)")

if __name__ == "__main__":
    main()
