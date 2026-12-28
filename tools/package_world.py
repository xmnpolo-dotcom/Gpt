#!/usr/bin/env python3
"""Package full-resolution Cantabria PNOA tiles into downloadable world-data ZIPs."""
from __future__ import annotations

import argparse
import hashlib
import json
import zipfile
from pathlib import Path

TWO_GIB = 2 * 1024 * 1024 * 1024


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def read_archive_tiles(path: Path) -> list[dict]:
    with zipfile.ZipFile(path, "r") as archive:
        names = set(archive.namelist())
        if "tiles.json" not in names:
            raise RuntimeError(f"El paquete no contiene tiles.json: {path.name}")
        metadata = json.loads(archive.read("tiles.json").decode("utf-8"))
        tiles = metadata.get("tiles", [])
        if not isinstance(tiles, list) or not tiles:
            raise RuntimeError(f"El paquete no describe teselas: {path.name}")
        missing = [str(tile.get("file", "")) for tile in tiles if str(tile.get("file", "")) not in names]
        if missing:
            raise RuntimeError(f"Faltan archivos en {path.name}: {missing[:3]}")
        return tiles


def package_files(
    map_data_path: Path,
    tile_dir: Path,
    output_dir: Path,
    manifest_path: Path,
    repository: str,
    release_tag: str,
    max_bytes: int,
    min_total_bytes: int,
) -> None:
    data = json.loads(map_data_path.read_text(encoding="utf-8"))
    patches = data.get("pnoa_patches", [])
    if not isinstance(patches, list) or len(patches) < 5:
        raise RuntimeError(f"Cobertura PNOA insuficiente: solo {len(patches)} teselas.")
    output_dir.mkdir(parents=True, exist_ok=True)

    archives = sorted(output_dir.glob("cantabria-ortho-*.zip"))
    cached_tiles: list[dict] = []
    cache_valid = bool(archives)
    if cache_valid:
        try:
            for archive in archives:
                cached_tiles.extend(read_archive_tiles(archive))
            cached_names = {str(tile.get("file", "")) for tile in cached_tiles}
            expected_names = {str(tile.get("file", "")) for tile in patches}
            cache_valid = cached_names == expected_names
        except (OSError, RuntimeError, zipfile.BadZipFile, json.JSONDecodeError):
            cache_valid = False

    if archives and not cache_valid:
        for archive in archives:
            archive.unlink(missing_ok=True)
        archives = []

    if not archives:
        groups: list[list[dict]] = []
        current: list[dict] = []
        current_size = 0
        for patch in sorted(patches, key=lambda item: str(item.get("file", ""))):
            filename = str(patch.get("file", ""))
            source = tile_dir / filename
            if not filename or not source.is_file():
                raise RuntimeError(f"Falta la ortofoto generada: {source}")
            size = source.stat().st_size
            if size > max_bytes:
                raise RuntimeError(f"Una tesela supera el límite por paquete: {filename}")
            if current and current_size + size > max_bytes:
                groups.append(current)
                current = []
                current_size = 0
            current.append(patch)
            current_size += size
        if current:
            groups.append(current)

        for index, group in enumerate(groups, start=1):
            archive_path = output_dir / f"cantabria-ortho-{index:03d}.zip"
            temporary_path = archive_path.with_suffix(".zip.tmp")
            metadata = {
                "schema_version": 1,
                "coordinate_system": "WGS84",
                "tiles": group,
            }
            with zipfile.ZipFile(
                temporary_path,
                mode="w",
                compression=zipfile.ZIP_STORED,
                allowZip64=True,
            ) as archive:
                for patch in group:
                    filename = str(patch["file"])
                    archive.write(tile_dir / filename, arcname=Path(filename).name)
                archive.writestr(
                    "tiles.json",
                    json.dumps(metadata, ensure_ascii=False, separators=(",", ":")),
                )
            temporary_path.replace(archive_path)
            read_archive_tiles(archive_path)

    package_paths = sorted(output_dir.glob("cantabria-ortho-*.zip"))
    packages = []
    total_bytes = 0
    total_tiles = 0
    for index, archive_path in enumerate(package_paths, start=1):
        tiles = read_archive_tiles(archive_path)
        size_bytes = archive_path.stat().st_size
        if size_bytes >= TWO_GIB:
            raise RuntimeError(f"El paquete supera 2 GiB: {archive_path.name}")
        packages.append({
            "id": f"cantabria-ortho-{index:03d}",
            "name": f"Cantabria · sector {index:02d}",
            "region": "Cantabria",
            "description": f"Ortofotografía PNOA 4K · {len(tiles)} teselas",
            "tile_count": len(tiles),
            "size_bytes": size_bytes,
            "sha256": sha256_file(archive_path),
            "download_url": f"https://github.com/{repository}/releases/download/{release_tag}/{archive_path.name}",
        })
        total_bytes += size_bytes
        total_tiles += len(tiles)

    if total_bytes < min_total_bytes:
        raise RuntimeError(
            f"El mundo PNOA real solo suma {total_bytes / (1024 ** 3):.2f} GiB; "
            f"se requieren al menos {min_total_bytes / (1024 ** 3):.2f} GiB. "
            "No se publicará un mapa incompleto ni se rellenará con archivos artificiales."
        )

    manifest = {
        "schema_version": 1,
        "version": f"cantabria-world-{release_tag}",
        "release_tag": release_tag,
        "description": "Ortofotos PNOA de alta resolución de Cantabria, descargables por sectores sin recomprimir ni reducir calidad.",
        "coordinate_system": "WGS84",
        "tile_format": "JPEG",
        "tile_projection": "local metric coordinates from ORIGIN_LAT/ORIGIN_LON in map_data.json",
        "total_tiles": total_tiles,
        "total_bytes": total_bytes,
        "packages": packages,
    }
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(
        f"Paquetes PNOA listos: {len(packages)} ZIP, {total_tiles} teselas, "
        f"{total_bytes / (1024 ** 3):.2f} GiB originales."
    )
    for package in packages:
        print(f"  {package['id']}: {package['size_bytes'] / (1024 ** 2):.1f} MiB · {package['tile_count']} teselas")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--map-data", type=Path, required=True)
    parser.add_argument("--tile-dir", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--repository", required=True)
    parser.add_argument("--release-tag", required=True)
    parser.add_argument("--max-package-mib", type=int, default=450)
    parser.add_argument("--min-total-gib", type=float, default=7.0)
    args = parser.parse_args()
    package_files(
        args.map_data,
        args.tile_dir,
        args.output_dir,
        args.manifest,
        args.repository,
        args.release_tag,
        args.max_package_mib * 1024 * 1024,
        int(args.min_total_gib * 1024 * 1024 * 1024),
    )


if __name__ == "__main__":
    main()
