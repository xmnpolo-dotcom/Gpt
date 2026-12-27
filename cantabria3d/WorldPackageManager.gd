extends Node

signal package_progress(package_id: String, downloaded_bytes: int, total_bytes: int)
signal package_installed(package_id: String)
signal package_failed(package_id: String, message: String)
signal packages_ready

const MANIFEST_PATH := "res://world/manifest.json"
const REMOTE_MANIFEST_URL := "https://raw.githubusercontent.com/xmnpolo-dotcom/Gpt/vitavehicle-7gb-world/cantabria3d/world/manifest.json"
const LOCAL_DIRECTORY := "user://world_packages"

var _manifest: Dictionary = {}
var _packages: Dictionary = {}
var _installed: Dictionary = {}
var _tile_index: Dictionary = {}
var _tile_metadata: Array = []
var _zip_readers: Array = []
var _active_request: HTTPRequest
var _manifest_request: HTTPRequest
var _active_package: Dictionary = {}
var _active_package_id := ""
var _last_progress_msec := 0

func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LOCAL_DIRECTORY))
    _load_manifest()
    _scan_installed_packages()
    # El autoload se prepara antes que la escena principal; diferimos la señal
    # para que main.gd pueda conectarse antes del primer aviso.
    call_deferred("_emit_packages_ready")
    _fetch_remote_manifest()

func _emit_packages_ready() -> void:
    packages_ready.emit()

func _process(_delta: float) -> void:
    if _active_request == null or not is_instance_valid(_active_request):
        return
    var now := Time.get_ticks_msec()
    if now - _last_progress_msec < 250:
        return
    _last_progress_msec = now
    package_progress.emit(
        _active_package_id,
        _active_request.get_downloaded_bytes(),
        _active_request.get_body_size()
    )

func _load_manifest() -> void:
    var user_manifest := LOCAL_DIRECTORY.path_join("manifest.json")
    if FileAccess.file_exists(user_manifest):
        var saved := FileAccess.open(user_manifest, FileAccess.READ)
        if saved != null:
            _set_manifest_from_text(saved.get_as_text())
            saved.close()
    if _packages.is_empty() and FileAccess.file_exists(MANIFEST_PATH):
        var bundled := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
        if bundled != null:
            _set_manifest_from_text(bundled.get_as_text())
            bundled.close()

func _set_manifest_from_text(contents: String) -> bool:
    var parsed = JSON.parse_string(contents)
    if typeof(parsed) != TYPE_DICTIONARY:
        return false
    _manifest = parsed
    _packages.clear()
    var items: Array = _manifest.get("packages", [])
    for item in items:
        if typeof(item) != TYPE_DICTIONARY:
            continue
        var package_id := str(item.get("id", ""))
        if package_id.is_empty():
            continue
        _packages[package_id] = item
    return true

func _fetch_remote_manifest() -> void:
    _manifest_request = HTTPRequest.new()
    _manifest_request.name = "WorldManifestRequest"
    _manifest_request.use_threads = true
    _manifest_request.timeout = 35.0
    _manifest_request.body_size_limit = 1048576
    _manifest_request.max_redirects = 8
    add_child(_manifest_request)
    _manifest_request.request_completed.connect(_on_manifest_completed)
    var error := _manifest_request.request(REMOTE_MANIFEST_URL)
    if error != OK:
        _manifest_request.queue_free()
        _manifest_request = null

func _on_manifest_completed(
    result: int,
    response_code: int,
    _headers: PackedStringArray,
    body: PackedByteArray
) -> void:
    if _manifest_request != null and is_instance_valid(_manifest_request):
        _manifest_request.queue_free()
    _manifest_request = null
    if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
        return
    var text := body.get_string_from_utf8()
    if not _set_manifest_from_text(text):
        push_warning("El manifiesto remoto de VitaVehicle no tiene un formato válido.")
        return
    var saved := FileAccess.open(LOCAL_DIRECTORY.path_join("manifest.json"), FileAccess.WRITE)
    if saved != null:
        saved.store_string(text)
        saved.close()
    _scan_installed_packages()
    packages_ready.emit()

func get_packages() -> Array:
    var result: Array = []
    for package_id in _packages.keys():
        result.append((_packages[package_id] as Dictionary).duplicate(true))
    return result

func get_manifest_version() -> String:
    return str(_manifest.get("version", "sin versión"))

func is_package_installed(package_id: String) -> bool:
    return _installed.has(package_id)

func get_installed_package_count() -> int:
    return _installed.size()

func get_total_package_bytes() -> int:
    var total := 0
    for package_id in _installed.keys():
        var path := LOCAL_DIRECTORY.path_join(str(package_id) + ".zip")
        var file := FileAccess.open(path, FileAccess.READ)
        if file != null:
            total += file.get_length()
            file.close()
    return total

func get_tile_metadata() -> Array:
    return _tile_metadata.duplicate(true)

func has_tile(filename: String) -> bool:
    return _tile_index.has(filename)

func read_tile_bytes(filename: String) -> PackedByteArray:
    var entry: Dictionary = _tile_index.get(filename, {})
    if entry.is_empty():
        return PackedByteArray()
    var reader: ZIPReader = entry.get("reader") as ZIPReader
    if reader == null:
        return PackedByteArray()
    return reader.read_file(str(entry.get("archive_path", filename)))

func download_package(package_id: String) -> Error:
    if _active_request != null:
        return ERR_BUSY
    if is_package_installed(package_id):
        return OK
    if not _packages.has(package_id):
        return ERR_DOES_NOT_EXIST

    var package: Dictionary = _packages[package_id]
    var url := str(package.get("download_url", ""))
    if url.is_empty():
        return ERR_INVALID_DATA

    var destination := LOCAL_DIRECTORY.path_join(package_id + ".zip")
    var partial := destination + ".part"
    var absolute_partial := ProjectSettings.globalize_path(partial)
    DirAccess.remove_absolute(absolute_partial)

    _active_request = HTTPRequest.new()
    _active_request.name = "WorldPackageDownload"
    _active_request.use_threads = true
    _active_request.timeout = 1800.0
    _active_request.body_size_limit = 0
    _active_request.download_file = absolute_partial
    _active_request.max_redirects = 12
    add_child(_active_request)

    _active_package = package.duplicate(true)
    _active_package_id = package_id
    _last_progress_msec = 0
    _active_request.request_completed.connect(_on_download_completed.bind(package_id, partial, destination))

    var request_error := _active_request.request(url)
    if request_error != OK:
        _finish_request()
        DirAccess.remove_absolute(absolute_partial)
        return request_error
    return OK

func cancel_download() -> void:
    if _active_request == null:
        return
    var partial := LOCAL_DIRECTORY.path_join(_active_package_id + ".zip.part")
    _active_request.cancel_request()
    _finish_request()
    DirAccess.remove_absolute(ProjectSettings.globalize_path(partial))

func _on_download_completed(
    result: int,
    response_code: int,
    _headers: PackedStringArray,
    _body: PackedByteArray,
    package_id: String,
    partial_path: String,
    destination_path: String
) -> void:
    var package: Dictionary = _active_package.duplicate(true)
    _finish_request()

    var absolute_partial := ProjectSettings.globalize_path(partial_path)
    if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
        DirAccess.remove_absolute(absolute_partial)
        package_failed.emit(package_id, "La descarga HTTP no terminó correctamente (código %d)." % response_code)
        return

    if not FileAccess.file_exists(partial_path):
        package_failed.emit(package_id, "La descarga terminó, pero no se creó el archivo ZIP.")
        return

    var expected_hash := str(package.get("sha256", "")).to_lower()
    if not expected_hash.is_empty():
        var actual_hash := _sha256_file(absolute_partial)
        if actual_hash.is_empty() or actual_hash != expected_hash:
            DirAccess.remove_absolute(absolute_partial)
            package_failed.emit(package_id, "El checksum SHA-256 no coincide; se ha descartado el paquete.")
            return

    var test_reader := ZIPReader.new()
    var zip_error := test_reader.open(absolute_partial)
    if zip_error != OK:
        DirAccess.remove_absolute(absolute_partial)
        package_failed.emit(package_id, "El archivo descargado no es un ZIP válido.")
        return
    var zip_files := test_reader.get_files()
    test_reader.close()

    if zip_files.is_empty():
        DirAccess.remove_absolute(absolute_partial)
        package_failed.emit(package_id, "El paquete ZIP está vacío.")
        return

    var rename_error := DirAccess.rename_absolute(
        absolute_partial,
        ProjectSettings.globalize_path(destination_path)
    )
    if rename_error != OK:
        DirAccess.remove_absolute(absolute_partial)
        package_failed.emit(package_id, "No se pudo guardar el paquete en el almacenamiento privado.")
        return

    if not _open_local_package(package_id, destination_path):
        DirAccess.remove_absolute(ProjectSettings.globalize_path(destination_path))
        package_failed.emit(package_id, "El ZIP no contiene teselas JPEG registrables.")
        return

    package_installed.emit(package_id)

func _finish_request() -> void:
    var finished := _active_request
    _active_request = null
    _active_package.clear()
    _active_package_id = ""
    if finished != null and is_instance_valid(finished):
        finished.queue_free()

func _sha256_file(absolute_path: String) -> String:
    var file := FileAccess.open(absolute_path, FileAccess.READ)
    if file == null:
        return ""
    var context := HashingContext.new()
    if context.start(HashingContext.HASH_SHA256) != OK:
        file.close()
        return ""
    while file.get_position() < file.get_length():
        var chunk := file.get_buffer(1024 * 1024)
        if chunk.is_empty():
            break
        context.update(chunk)
    file.close()
    return context.finish().hex_encode()

func _scan_installed_packages() -> void:
    for reader in _zip_readers:
        if reader != null:
            reader.close()
    _zip_readers.clear()
    _tile_index.clear()
    _tile_metadata.clear()
    _installed.clear()

    for package_id in _packages.keys():
        var local_path := LOCAL_DIRECTORY.path_join(str(package_id) + ".zip")
        if FileAccess.file_exists(local_path):
            _open_local_package(str(package_id), local_path)

func _open_local_package(package_id: String, local_path: String) -> bool:
    var reader := ZIPReader.new()
    var absolute_path := ProjectSettings.globalize_path(local_path)
    if reader.open(absolute_path) != OK:
        return false

    var registered_tiles := 0
    for archive_path in reader.get_files():
        var lower_path := str(archive_path).to_lower()
        if lower_path.ends_with(".jpg") or lower_path.ends_with(".jpeg"):
            var filename := str(archive_path).get_file()
            _tile_index[filename] = {
                "reader": reader,
                "archive_path": str(archive_path),
                "package_id": package_id
            }
            registered_tiles += 1

    if reader.get_files().has("tiles.json"):
        var metadata_bytes := reader.read_file("tiles.json")
        var parsed_metadata = JSON.parse_string(metadata_bytes.get_string_from_utf8())
        if typeof(parsed_metadata) == TYPE_DICTIONARY:
            var tiles: Array = parsed_metadata.get("tiles", [])
            for tile in tiles:
                if typeof(tile) != TYPE_DICTIONARY:
                    continue
                var item: Dictionary = tile.duplicate(true)
                item["package_id"] = package_id
                _tile_metadata.append(item)

    if registered_tiles == 0:
        reader.close()
        return false

    _zip_readers.append(reader)
    _installed[package_id] = {
        "path": local_path,
        "tile_count": registered_tiles
    }
    return true

func _exit_tree() -> void:
    cancel_download()
    if _manifest_request != null and is_instance_valid(_manifest_request):
        _manifest_request.cancel_request()
        _manifest_request.queue_free()
    for reader in _zip_readers:
        if reader != null:
            reader.close()
    _zip_readers.clear()
