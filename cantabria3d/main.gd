extends Node3D

# VitaVehicle Cantabria: escena 3D basada en cartografía y elevación de datos abiertos.
const WORLD_LIMIT := 285.0
const ROAD_STEP := 8.0
const MAX_SPEED := 72.0
const MAX_REVERSE_SPEED := 10.0
const WHEELBASE := 2.68

var car: Node3D
var follow_camera: Camera3D
var speed := 0.0 # velocidad longitudinal firmada, en m/s
var steering := 0.0
var lateral_speed := 0.0
var yaw_rate := 0.0
var handbrake_pressed := false
var last_safe_position := Vector3.ZERO
var last_safe_yaw := 0.0
var car_visual: Node3D
var wheel_nodes: Array[Node3D] = []
var accelerate_pressed := false
var brake_pressed := false
var left_pressed := false
var right_pressed := false
var tilt_enabled := false
var tilt_center := 0.0
var status_label: Label
var speed_label: Label
var rpm_label: Label
var gear_label: Label
var speed_needle: TextureRect
var minimap_root: TextureRect
var minimap_marker: Label
var sensor_button: Button
var current_place := "Los Corrales de Buelna"
var rng := RandomNumberGenerator.new()
var geo_data: Dictionary = {}
var use_geo_map := false
var route_points: Array = []
var route_distances: Array = []
var route_length := 0.0
var route_progress := 0.0
var route_cursor := 0
var collision_cells: Dictionary = {}
var road_cells: Dictionary = {}
var game_started := false
var game_paused := false
var crash_timer := 0.0
var hud_root: Control
var menu_overlay: Control
var menu_title: Label
var menu_info: Label
var menu_buttons: VBoxContainer
var pause_button: Button
var respawn_button: Button
var car_body: MeshInstance3D
var car_paint_index := 0
var car_paints: Array[Color] = [
    Color(0.06, 0.31, 0.82), Color(0.78, 0.08, 0.06),
    Color(0.86, 0.82, 0.15), Color(0.12, 0.12, 0.14),
    Color(0.82, 0.83, 0.83), Color(0.05, 0.48, 0.28)
]
var vehicle_catalog: Array = []
var current_vehicle: Dictionary = {}
var current_vehicle_index := 0
var current_gear := 1
var shift_cooldown := 0.0
var graphics_ultra := true
var sun_light: DirectionalLight3D
var geo_ortho_patches: Array = []
var geo_ortho_patch_nodes: Dictionary = {}
var geo_ortho_last_update_msec := 0
var loading_layer: CanvasLayer
var loading_bar: ProgressBar
var loading_percent: Label
var loading_status: Label
var loading_started_msec := 0
var world_package_page := 0

func _ready() -> void:
    rng.seed = 4172026
    WorldPackages.package_progress.connect(_on_map_package_progress)
    WorldPackages.package_installed.connect(_on_map_package_installed)
    WorldPackages.package_failed.connect(_on_map_package_failed)
    WorldPackages.packages_ready.connect(_on_map_packages_ready)
    get_viewport().msaa_3d = Viewport.MSAA_4X
    get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
    _create_loading_screen()
    _load_vehicle_catalog()
    await get_tree().process_frame
    _set_loading_progress(4.0, "Leyendo cartografía de Cantabria...")
    _load_geo_map()
    await get_tree().process_frame
    _set_loading_progress(12.0, "Preparando iluminación y cielo...")
    _build_environment()
    await get_tree().process_frame
    _set_loading_progress(24.0, "Construyendo relieve y terreno...")
    await _build_terrain()
    await get_tree().process_frame
    _set_loading_progress(43.0, "Aplicando ortofotografía aérea PNOA...")
    _build_geo_orthophoto_patches()
    await get_tree().process_frame
    _set_loading_progress(52.0, "Preparando cobertura del terreno...")
    await get_tree().process_frame
    await _build_geo_landcover()
    _set_loading_progress(62.0, "Trazando carreteras, calles y aceras...")
    await get_tree().process_frame
    await _build_road()
    _set_loading_progress(76.0, "Construyendo edificios y localidades...")
    await get_tree().process_frame
    await _build_villages()
    _set_loading_progress(88.0, "Colocando vegetación...")
    await get_tree().process_frame
    await _build_trees()
    await get_tree().process_frame
    _set_loading_progress(94.0, "Preparando vehículo y físicas...")
    _build_car()
    _build_camera()
    _update_geo_orthophoto_streaming(true)
    await get_tree().process_frame
    _set_loading_progress(98.0, "Preparando controles e interfaz...")
    _build_ui()
    await get_tree().process_frame
    _set_loading_progress(100.0, "Cantabria está lista. ¡A conducir!")
    await get_tree().create_timer(0.45).timeout
    if is_instance_valid(loading_layer):
        loading_layer.queue_free()

func _create_loading_screen() -> void:
    loading_started_msec = Time.get_ticks_msec()
    loading_layer = CanvasLayer.new()
    loading_layer.layer = 100
    add_child(loading_layer)

    var backdrop := ColorRect.new()
    backdrop.color = Color(0.012, 0.020, 0.031, 1.0)
    backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    loading_layer.add_child(backdrop)

    var panel := PanelContainer.new()
    panel.anchor_left = 0.5
    panel.anchor_right = 0.5
    panel.anchor_top = 0.5
    panel.anchor_bottom = 0.5
    panel.offset_left = -300.0
    panel.offset_right = 300.0
    panel.offset_top = -145.0
    panel.offset_bottom = 145.0
    var panel_style := StyleBoxFlat.new()
    panel_style.bg_color = Color(0.025, 0.045, 0.065, 0.98)
    panel_style.border_color = Color(0.08, 0.60, 0.78, 0.95)
    panel_style.set_border_width_all(2)
    panel_style.set_corner_radius_all(18)
    panel_style.set_content_margin_all(26)
    panel.add_theme_stylebox_override("panel", panel_style)
    loading_layer.add_child(panel)

    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 14)
    panel.add_child(column)

    var title := Label.new()
    title.text = "VITAVEHICLE"
    title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    title.add_theme_font_size_override("font_size", 34)
    title.add_theme_color_override("font_color", Color(0.94, 0.97, 1.0))
    column.add_child(title)

    var subtitle := Label.new()
    subtitle.text = "CANTABRIA OPEN WORLD  ·  ULTRA"
    subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    subtitle.add_theme_font_size_override("font_size", 13)
    subtitle.add_theme_color_override("font_color", Color(0.21, 0.78, 0.91))
    column.add_child(subtitle)

    loading_status = Label.new()
    loading_status.text = "Iniciando motor gráfico..."
    loading_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    loading_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    loading_status.custom_minimum_size = Vector2(0.0, 42.0)
    loading_status.add_theme_font_size_override("font_size", 15)
    loading_status.add_theme_color_override("font_color", Color(0.78, 0.85, 0.90))
    column.add_child(loading_status)

    loading_bar = ProgressBar.new()
    loading_bar.min_value = 0.0
    loading_bar.max_value = 100.0
    loading_bar.value = 0.0
    loading_bar.show_percentage = false
    loading_bar.custom_minimum_size = Vector2(0.0, 18.0)
    var bar_bg := StyleBoxFlat.new()
    bar_bg.bg_color = Color(0.08, 0.12, 0.16)
    bar_bg.set_corner_radius_all(9)
    loading_bar.add_theme_stylebox_override("background", bar_bg)
    var bar_fill := StyleBoxFlat.new()
    bar_fill.bg_color = Color(0.06, 0.68, 0.83)
    bar_fill.set_corner_radius_all(9)
    loading_bar.add_theme_stylebox_override("fill", bar_fill)
    column.add_child(loading_bar)

    loading_percent = Label.new()
    loading_percent.text = "0%"
    loading_percent.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    loading_percent.add_theme_font_size_override("font_size", 22)
    loading_percent.add_theme_color_override("font_color", Color(1.0, 0.78, 0.27))
    column.add_child(loading_percent)

func _set_loading_progress(value: float, message: String) -> void:
    if not is_instance_valid(loading_layer):
        return
    var progress := clampf(value, 0.0, 100.0)
    loading_bar.value = progress
    loading_percent.text = "%.1f%%" % progress
    var elapsed := maxf(0.0, float(Time.get_ticks_msec() - loading_started_msec) / 1000.0)
    var remaining := 0.0
    if progress > 0.5 and progress < 100.0:
        remaining = elapsed * (100.0 - progress) / progress
    loading_status.text = "%s\nTranscurrido: %s  ·  Restante aprox.: %s" % [message, _format_loading_time(elapsed), _format_loading_time(remaining)]

func _format_loading_time(seconds: float) -> String:
    var total := maxi(0, int(ceil(seconds)))
    return "%02d:%02d" % [int(total / 60), total % 60]

func _load_geo_map() -> void:
    var map_path := "res://map_data.json"
    if not FileAccess.file_exists(map_path):
        push_warning("No se encontró map_data.json; se usará el escenario de prueba.")
        return
    var parsed = JSON.parse_string(FileAccess.get_file_as_string(map_path))
    if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("grid") or not parsed.has("roads") or not parsed.has("route"):
        push_warning("map_data.json no tiene la estructura esperada.")
        return
    geo_data = parsed
    route_points = geo_data.get("route", [])
    route_distances.clear()
    route_length = 0.0
    for i in range(route_points.size()):
        if i > 0:
            route_length += _route_point(i - 1).distance_to(_route_point(i))
        route_distances.append(route_length)
    use_geo_map = route_points.size() >= 2 and route_length > 100.0
    print("Mapa real de Cantabria cargado. Carreteras: ", geo_data.get("roads", []).size(), " Ruta: ", int(route_length), " m")

func _route_point(index: int) -> Vector2:
    var p: Array = route_points[index]
    return Vector2(float(p[0]), float(p[1]))

func _height_from_grid(x: float, z: float) -> float:
    var bounds: Array = geo_data["bounds"]
    var grid: Dictionary = geo_data["grid"]
    var width := int(grid["width"])
    var height := int(grid["height"])
    var values: Array = grid["elevations"]
    var min_x := float(bounds[0])
    var min_z := float(bounds[1])
    var max_x := float(bounds[2])
    var max_z := float(bounds[3])
    var gx := clampf((x - min_x) / maxf(max_x - min_x, 0.001) * float(width - 1), 0.0, float(width - 1))
    var gz := clampf((z - min_z) / maxf(max_z - min_z, 0.001) * float(height - 1), 0.0, float(height - 1))
    var x0 := int(floor(gx))
    var z0 := int(floor(gz))
    var x1 := mini(x0 + 1, width - 1)
    var z1 := mini(z0 + 1, height - 1)
    var fx := gx - float(x0)
    var fz := gz - float(z0)
    var h00 := float(values[z0 * width + x0])
    var h10 := float(values[z0 * width + x1])
    var h01 := float(values[z1 * width + x0])
    var h11 := float(values[z1 * width + x1])
    return lerpf(lerpf(h00, h10, fx), lerpf(h01, h11, fx), fz)

func _terrain_color(elevation: float) -> Color:
    if elevation < 2.0:
        return Color(0.13, 0.34, 0.48)
    if elevation < 100.0:
        return Color(0.17, 0.34, 0.16)
    if elevation < 300.0:
        return Color(0.22, 0.39, 0.18)
    if elevation < 600.0:
        return Color(0.31, 0.43, 0.21)
    return Color(0.43, 0.46, 0.34)

func _build_geo_terrain() -> void:
    var bounds: Array = geo_data["bounds"]
    var grid: Dictionary = geo_data["grid"]
    var width := int(grid["width"])
    var height := int(grid["height"])
    var values: Array = grid["elevations"]
    var min_x := float(bounds[0])
    var min_z := float(bounds[1])
    var max_x := float(bounds[2])
    var max_z := float(bounds[3])
    var pnoa_texture: Texture2D = null
    if ResourceLoader.exists("res://pnoa_cantabria.jpg"):
        pnoa_texture = load("res://pnoa_cantabria.jpg") as Texture2D
    var chunk_cells := 96
    var terrain_sample_step := 2
    var chunk_columns := int(ceil(float(width - 1) / float(chunk_cells)))
    var chunk_rows := int(ceil(float(height - 1) / float(chunk_cells)))
    var total_chunks := maxi(1, chunk_columns * chunk_rows)
    var completed_chunks := 0
    for z_start in range(0, height - 1, chunk_cells):
        var z_end := mini(z_start + chunk_cells, height - 1)
        for x_start in range(0, width - 1, chunk_cells):
            var x_end := mini(x_start + chunk_cells, width - 1)
            var surface := SurfaceTool.new()
            surface.begin(Mesh.PRIMITIVE_TRIANGLES)
            for z in range(z_start, z_end, terrain_sample_step):
                for x in range(x_start, x_end, terrain_sample_step):
                    var next_x := mini(x + terrain_sample_step, width - 1)
                    var next_z := mini(z + terrain_sample_step, height - 1)
                    var x0 := lerpf(min_x, max_x, float(x) / float(width - 1))
                    var x1 := lerpf(min_x, max_x, float(next_x) / float(width - 1))
                    var z0 := lerpf(min_z, max_z, float(z) / float(height - 1))
                    var z1 := lerpf(min_z, max_z, float(next_z) / float(height - 1))
                    var h00 := float(values[z * width + x])
                    var h10 := float(values[z * width + next_x])
                    var h01 := float(values[next_z * width + x])
                    var h11 := float(values[next_z * width + next_x])
                    var p00 := Vector3(x0, h00, z0)
                    var p01 := Vector3(x0, h01, z1)
                    var p10 := Vector3(x1, h10, z0)
                    var p11 := Vector3(x1, h11, z1)
                    surface.set_uv(Vector2(float(x) / float(width - 1), 1.0 - float(z) / float(height - 1)))
                    surface.set_color(_terrain_color(h00)); surface.add_vertex(p00)
                    surface.set_uv(Vector2(float(x) / float(width - 1), 1.0 - float(next_z) / float(height - 1)))
                    surface.set_color(_terrain_color(h01)); surface.add_vertex(p01)
                    surface.set_uv(Vector2(float(next_x) / float(width - 1), 1.0 - float(z) / float(height - 1)))
                    surface.set_color(_terrain_color(h10)); surface.add_vertex(p10)
                    surface.set_uv(Vector2(float(next_x) / float(width - 1), 1.0 - float(z) / float(height - 1)))
                    surface.set_color(_terrain_color(h10)); surface.add_vertex(p10)
                    surface.set_uv(Vector2(float(x) / float(width - 1), 1.0 - float(next_z) / float(height - 1)))
                    surface.set_color(_terrain_color(h01)); surface.add_vertex(p01)
                    surface.set_uv(Vector2(float(next_x) / float(width - 1), 1.0 - float(next_z) / float(height - 1)))
                    surface.set_color(_terrain_color(h11)); surface.add_vertex(p11)
            surface.generate_normals()
            var terrain_chunk := MeshInstance3D.new()
            terrain_chunk.mesh = surface.commit()
            var material := StandardMaterial3D.new()
            if pnoa_texture != null:
                material.albedo_texture = pnoa_texture
                material.vertex_color_use_as_albedo = false
                material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
            else:
                material.vertex_color_use_as_albedo = true
            material.cull_mode = BaseMaterial3D.CULL_DISABLED
            material.roughness = 1.0
            terrain_chunk.material_override = material
            terrain_chunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            add_child(terrain_chunk)
            completed_chunks += 1
            var terrain_progress := 24.0 + 18.0 * float(completed_chunks) / float(total_chunks)
            _set_loading_progress(terrain_progress, "Relieve de Cantabria: %d / %d sectores" % [completed_chunks, total_chunks])
            await get_tree().process_frame
func _terrain_height(x: float, z: float) -> float:
    if use_geo_map:
        return _height_from_grid(x, z)
    return sin(x * 0.018) * 4.0 + sin(z * 0.013) * 7.0 + sin((x + z) * 0.009) * 9.0

func _road_x(z: float) -> float:
    return sin(z * 0.012) * 24.0 + sin(z * 0.035) * 6.0

func _build_environment() -> void:
    var env := Environment.new()
    env.background_mode = Environment.BG_SKY
    var sky := Sky.new()
    var sky_material := ProceduralSkyMaterial.new()
    sky_material.sky_top_color = Color(0.10, 0.28, 0.48)
    sky_material.sky_horizon_color = Color(0.55, 0.72, 0.82)
    sky_material.ground_bottom_color = Color(0.12, 0.16, 0.12)
    sky_material.ground_horizon_color = Color(0.47, 0.59, 0.48)
    sky_material.sun_angle_max = 18.0
    sky.sky_material = sky_material
    env.sky = sky
    env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    env.ambient_light_energy = 0.78
    env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    env.glow_enabled = true
    env.glow_intensity = 0.28
    env.glow_bloom = 0.035
    env.adjustment_enabled = true
    env.adjustment_saturation = 1.08
    env.fog_enabled = true
    env.fog_light_color = Color(0.62, 0.72, 0.73)
    env.fog_density = 0.00035
    var world_env := WorldEnvironment.new()
    world_env.environment = env
    add_child(world_env)
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-52.0, -32.0, 0.0)
    sun.light_energy = 1.35
    sun.shadow_enabled = true
    sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
    sun.directional_shadow_max_distance = 520.0
    sun.light_angular_distance = 0.45
    sun_light = sun
    add_child(sun)

func _build_terrain() -> void:
    if use_geo_map:
        await _build_geo_terrain()
        return
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var steps := 60
    var span := 600.0
    var cell := span / float(steps)
    for z in range(steps):
        for x in range(steps):
            var x0 := -span * 0.5 + float(x) * cell
            var z0 := -span * 0.5 + float(z) * cell
            var p00 := Vector3(x0, _terrain_height(x0, z0), z0)
            var p01 := Vector3(x0, _terrain_height(x0, z0 + cell), z0 + cell)
            var p10 := Vector3(x0 + cell, _terrain_height(x0 + cell, z0), z0)
            var p11 := Vector3(x0 + cell, _terrain_height(x0 + cell, z0 + cell), z0 + cell)
            var shade := 0.86 + 0.12 * sin((x0 + z0) * 0.035)
            surface.set_color(Color(0.20 * shade, 0.39 * shade, 0.18 * shade))
            surface.add_vertex(p00)
            surface.add_vertex(p01)
            surface.add_vertex(p10)
            surface.add_vertex(p10)
            surface.add_vertex(p01)
            surface.add_vertex(p11)
    surface.generate_normals()
    var terrain := MeshInstance3D.new()
    terrain.mesh = surface.commit()
    var material := StandardMaterial3D.new()
    material.vertex_color_use_as_albedo = true
    material.cull_mode = BaseMaterial3D.CULL_DISABLED
    material.roughness = 1.0
    terrain.material_override = material
    add_child(terrain)

func _build_geo_orthophoto_patches() -> void:
    geo_ortho_patches = geo_data.get("pnoa_patches", []).duplicate(true)
    geo_ortho_patch_nodes.clear()
    geo_ortho_last_update_msec = 0
    _append_external_geo_orthophoto_tiles()

func _append_external_geo_orthophoto_tiles() -> void:
    var known_files: Dictionary = {}
    for patch in geo_ortho_patches:
        known_files[str(patch.get("file", ""))] = true
    for patch in WorldPackages.get_tile_metadata():
        if typeof(patch) != TYPE_DICTIONARY:
            continue
        var filename := str(patch.get("file", ""))
        if filename.is_empty() or known_files.has(filename):
            continue
        geo_ortho_patches.append(patch.duplicate(true))
        known_files[filename] = true

func _create_geo_orthophoto_patch(index: int) -> void:
    if index < 0 or index >= geo_ortho_patches.size() or geo_ortho_patch_nodes.has(index):
        return
    var patch: Dictionary = geo_ortho_patches[index]
    var filename := str(patch.get("file", ""))
    if filename.is_empty():
        return
    # Las teselas grandes se leen desde ZIP regionales en user://; el APK mantiene solo el índice.
    var texture: Texture2D = null
    var tile_bytes: PackedByteArray = WorldPackages.read_tile_bytes(filename)
    if not tile_bytes.is_empty():
        var tile_image := Image.new()
        if tile_image.load_jpg_from_buffer(tile_bytes) == OK:
            texture = ImageTexture.create_from_image(tile_image)
    # Compatibilidad temporal con la beta que todavía incluya alguna tesela dentro del PCK.
    if texture == null:
        var path := "res://" + filename
        if ResourceLoader.exists(path):
            texture = ResourceLoader.load(path, "Texture2D", ResourceLoader.CACHE_MODE_IGNORE) as Texture2D
    if texture == null:
        return
    var center: Array = patch.get("center", [])
    var size: Array = patch.get("size", [])
    if center.size() < 2 or size.size() < 2:
        return
    var cx := float(center[0])
    var cz := float(center[1])
    var patch_width := float(size[0])
    var patch_depth := float(size[1])
    var steps := 48
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    for z in range(steps):
        for x in range(steps):
            var u0 := float(x) / float(steps)
            var u1 := float(x + 1) / float(steps)
            var v0 := float(z) / float(steps)
            var v1 := float(z + 1) / float(steps)
            var p00 := Vector2(cx - patch_width * 0.5 + u0 * patch_width, cz - patch_depth * 0.5 + v0 * patch_depth)
            var p10 := Vector2(cx - patch_width * 0.5 + u1 * patch_width, cz - patch_depth * 0.5 + v0 * patch_depth)
            var p01 := Vector2(cx - patch_width * 0.5 + u0 * patch_width, cz - patch_depth * 0.5 + v1 * patch_depth)
            var p11 := Vector2(cx - patch_width * 0.5 + u1 * patch_width, cz - patch_depth * 0.5 + v1 * patch_depth)
            surface.set_uv(Vector2(u0, 1.0 - v0)); surface.add_vertex(Vector3(p00.x, _terrain_height(p00.x, p00.y) + 0.16, p00.y))
            surface.set_uv(Vector2(u0, 1.0 - v1)); surface.add_vertex(Vector3(p01.x, _terrain_height(p01.x, p01.y) + 0.16, p01.y))
            surface.set_uv(Vector2(u1, 1.0 - v0)); surface.add_vertex(Vector3(p10.x, _terrain_height(p10.x, p10.y) + 0.16, p10.y))
            surface.set_uv(Vector2(u1, 1.0 - v0)); surface.add_vertex(Vector3(p10.x, _terrain_height(p10.x, p10.y) + 0.16, p10.y))
            surface.set_uv(Vector2(u0, 1.0 - v1)); surface.add_vertex(Vector3(p01.x, _terrain_height(p01.x, p01.y) + 0.16, p01.y))
            surface.set_uv(Vector2(u1, 1.0 - v1)); surface.add_vertex(Vector3(p11.x, _terrain_height(p11.x, p11.y) + 0.16, p11.y))
    surface.generate_normals()
    var patch_mesh := MeshInstance3D.new()
    patch_mesh.mesh = surface.commit()
    var material := StandardMaterial3D.new()
    material.albedo_texture = texture
    material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
    material.roughness = 1.0
    material.cull_mode = BaseMaterial3D.CULL_DISABLED
    patch_mesh.material_override = material
    patch_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(patch_mesh)
    geo_ortho_patch_nodes[index] = patch_mesh

func _update_geo_orthophoto_streaming(force: bool = false) -> void:
    if not use_geo_map or car == null or geo_ortho_patches.is_empty():
        return
    var now := Time.get_ticks_msec()
    if not force and now - geo_ortho_last_update_msec < 900:
        return
    geo_ortho_last_update_msec = now
    var player := Vector2(car.position.x, car.position.z)
    const LOAD_RADIUS := 2600.0
    const UNLOAD_RADIUS := 3900.0
    for index in range(geo_ortho_patches.size()):
        var patch: Dictionary = geo_ortho_patches[index]
        var center: Array = patch.get("center", [])
        if center.size() < 2:
            continue
        var distance := player.distance_to(Vector2(float(center[0]), float(center[1])))
        if distance <= LOAD_RADIUS and not geo_ortho_patch_nodes.has(index):
            _create_geo_orthophoto_patch(index)
        elif distance >= UNLOAD_RADIUS and geo_ortho_patch_nodes.has(index):
            var old_node: Node = geo_ortho_patch_nodes[index]
            if is_instance_valid(old_node):
                old_node.queue_free()
            geo_ortho_patch_nodes.erase(index)

func _build_geo_landcover() -> void:
    if not use_geo_map:
        return
    # Si hay una ortofoto base, sus texturas ya representan el uso del suelo.
    if FileAccess.file_exists("res://pnoa_cantabria.jpg") or ResourceLoader.exists("res://pnoa_cantabria.jpg"):
        return

    var items: Array = geo_data.get("landcover", [])
    if items.is_empty():
        return

    var land_material := StandardMaterial3D.new()
    land_material.vertex_color_use_as_albedo = true
    land_material.cull_mode = BaseMaterial3D.CULL_DISABLED
    land_material.roughness = 1.0

    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var polygons_in_batch := 0
    var total := items.size()
    const MAX_POLYGON_POINTS := 72
    const MESH_BATCH_SIZE := 36
    const YIELD_EVERY := 6

    _set_loading_progress(52.0, "Preparando zonas verdes y agua...")
    await get_tree().process_frame

    for item_index in range(total):
        var raw_item = items[item_index]
        if typeof(raw_item) == TYPE_DICTIONARY:
            var item: Dictionary = raw_item
            var raw_points: Array = item.get("points", [])
            if raw_points.size() >= 3:
                # Los contornos de cobertura son visuales; limitar sus vértices
                # evita una triangulación enorme sin tocar las ortofotos 4K.
                var stride := maxi(1, int(ceil(float(raw_points.size()) / float(MAX_POLYGON_POINTS))))
                var polygon := PackedVector2Array()
                for point_index in range(0, raw_points.size(), stride):
                    var point = raw_points[point_index]
                    polygon.append(Vector2(float(point[0]), float(point[1])))

                if polygon.size() >= 3:
                    var triangles := Geometry2D.triangulate_polygon(polygon)
                    if not triangles.is_empty():
                        var kind := str(item.get("kind", "grass"))
                        var color := Color(0.24, 0.38, 0.20)
                        if kind in ["forest", "wood"]:
                            color = Color(0.13, 0.28, 0.13)
                        elif kind in ["wetland", "scrub"]:
                            color = Color(0.22, 0.34, 0.20)
                        elif kind in ["farmland", "orchard", "vineyard"]:
                            color = Color(0.39, 0.43, 0.23)
                        elif kind in ["industrial", "commercial", "retail"]:
                            color = Color(0.38, 0.39, 0.36)
                        elif kind == "water":
                            color = Color(0.12, 0.31, 0.43)
                        elif kind in ["residential", "recreation_ground", "meadow", "grass", "grassland"]:
                            color = Color(0.28, 0.43, 0.23)

                        for tri_index in range(0, triangles.size(), 3):
                            var p0: Vector2 = polygon[triangles[tri_index]]
                            var p1: Vector2 = polygon[triangles[tri_index + 1]]
                            var p2: Vector2 = polygon[triangles[tri_index + 2]]
                            surface.set_color(color)
                            surface.add_vertex(Vector3(p0.x, _terrain_height(p0.x, p0.y) + 0.19, p0.y))
                            surface.set_color(color)
                            surface.add_vertex(Vector3(p1.x, _terrain_height(p1.x, p1.y) + 0.19, p1.y))
                            surface.set_color(color)
                            surface.add_vertex(Vector3(p2.x, _terrain_height(p2.x, p2.y) + 0.19, p2.y))
                        polygons_in_batch += 1

        # Publicar mallas pequeñas y ceder el hilo con frecuencia: el porcentaje
        # y el contador siguen avanzando mientras se construyen las 10k+ zonas.
        if polygons_in_batch >= MESH_BATCH_SIZE or item_index == total - 1:
            if polygons_in_batch > 0:
                _commit_geo_landcover_batch(surface, land_material)
                surface = SurfaceTool.new()
                surface.begin(Mesh.PRIMITIVE_TRIANGLES)
                polygons_in_batch = 0

        if (item_index + 1) % YIELD_EVERY == 0 or item_index == total - 1:
            var stage_progress := 52.0 + 9.0 * float(item_index + 1) / float(total)
            _set_loading_progress(
                stage_progress,
                "Zonas verdes y agua: %d / %d" % [item_index + 1, total]
            )
            await get_tree().process_frame

func _commit_geo_landcover_batch(surface: SurfaceTool, material: StandardMaterial3D) -> void:
    surface.generate_normals()
    var mesh_data: ArrayMesh = surface.commit()
    if mesh_data == null:
        return
    var land_mesh := MeshInstance3D.new()
    land_mesh.mesh = mesh_data
    land_mesh.material_override = material
    land_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(land_mesh)

func _build_road() -> void:
    if use_geo_map:
        await _build_geo_roads()
        return
    var asphalt := _material(Color(0.105, 0.115, 0.12))
    var white := _material(Color(0.92, 0.92, 0.84))
    for i in range(int(560.0 / ROAD_STEP)):
        var z0 := -280.0 + float(i) * ROAD_STEP
        var z1 := z0 + ROAD_STEP
        var x0 := _road_x(z0)
        var x1 := _road_x(z1)
        var a := Vector3(x0, _terrain_height(x0, z0), z0)
        var b := Vector3(x1, _terrain_height(x1, z1), z1)
        var direction := b - a
        var angle := atan2(direction.x, direction.z)
        var road := MeshInstance3D.new()
        var road_mesh := BoxMesh.new()
        road_mesh.size = Vector3(9.5, 0.28, direction.length() + 0.5)
        road.mesh = road_mesh
        road.material_override = asphalt
        road.position = (a + b) * 0.5 + Vector3(0.0, 0.25, 0.0)
        road.rotation.y = angle
        add_child(road)
        if i % 2 == 0:
            var marking := MeshInstance3D.new()
            var marking_mesh := BoxMesh.new()
            marking_mesh.size = Vector3(0.14, 0.035, 3.2)
            marking.mesh = marking_mesh
            marking.material_override = white
            marking.position = (a + b) * 0.5 + Vector3(0.0, 0.41, 0.0)
            marking.rotation.y = angle
            add_child(marking)

func _road_width(kind: String) -> float:
    match kind:
        "motorway", "motorway_link":
            return 11.5
        "trunk", "trunk_link":
            return 9.0
        "primary", "primary_link":
            return 7.5
        "secondary", "secondary_link":
            return 6.5
        "tertiary", "tertiary_link":
            return 5.8
        "unclassified", "residential":
            return 4.8
        "living_street", "service":
            return 4.0
        "cycleway":
            return 2.2
        "pedestrian":
            return 3.0
        "footway", "path":
            return 1.6
        "steps":
            return 1.2
        "track":
            return 3.2
        _:
            return 4.5

func _build_geo_roads() -> void:
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var markings := SurfaceTool.new()
    markings.begin(Mesh.PRIMITIVE_TRIANGLES)
    var sidewalks := SurfaceTool.new()
    sidewalks.begin(Mesh.PRIMITIVE_TRIANGLES)
    var curbs := SurfaceTool.new()
    curbs.begin(Mesh.PRIMITIVE_TRIANGLES)
    var paving_joints := SurfaceTool.new()
    paving_joints.begin(Mesh.PRIMITIVE_TRIANGLES)
    var guardrails := SurfaceTool.new()
    guardrails.begin(Mesh.PRIMITIVE_TRIANGLES)
    var guardrail_posts: Array[Vector3] = []
    var road_data: Array = geo_data.get("roads", [])
    var road_count := road_data.size()
    var road_material := StandardMaterial3D.new()
    road_material.vertex_color_use_as_albedo = false
    if ResourceLoader.exists("res://cantabria_asphalt.png"):
        road_material.albedo_texture = load("res://cantabria_asphalt.png")
    road_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
    road_material.cull_mode = BaseMaterial3D.CULL_DISABLED
    road_material.roughness = 0.93

    const ROAD_MESH_BATCH := 2500
    const ROAD_PROGRESS_BATCH := 125
    for road_index in range(road_count):
        if road_index > 0 and road_index % ROAD_MESH_BATCH == 0:
            _flush_geo_road_batch(surface, markings, sidewalks, curbs, paving_joints, guardrails, road_material)
            surface = SurfaceTool.new(); surface.begin(Mesh.PRIMITIVE_TRIANGLES)
            markings = SurfaceTool.new(); markings.begin(Mesh.PRIMITIVE_TRIANGLES)
            sidewalks = SurfaceTool.new(); sidewalks.begin(Mesh.PRIMITIVE_TRIANGLES)
            curbs = SurfaceTool.new(); curbs.begin(Mesh.PRIMITIVE_TRIANGLES)
            paving_joints = SurfaceTool.new(); paving_joints.begin(Mesh.PRIMITIVE_TRIANGLES)
            guardrails = SurfaceTool.new(); guardrails.begin(Mesh.PRIMITIVE_TRIANGLES)
            await get_tree().process_frame
        if road_index % ROAD_PROGRESS_BATCH == 0:
            var road_progress := 62.0 + 13.0 * float(road_index) / float(maxi(road_count, 1))
            _set_loading_progress(road_progress, "Carreteras y aceras: %d / %d" % [road_index, road_count])
            await get_tree().process_frame
        var road: Dictionary = road_data[road_index]
        var points: Array = road.get("points", [])
        if points.size() < 2:
            continue
        var kind := str(road.get("type", "residential"))
        var width := _road_width(kind)
        var is_walkway := kind in ["footway", "path", "pedestrian", "steps"]
        var color := Color(0.13, 0.14, 0.15)
        if kind in ["motorway", "motorway_link", "trunk", "trunk_link"]:
            color = Color(0.19, 0.19, 0.20)
        elif kind in ["residential", "living_street", "service", "unclassified"]:
            color = Color(0.16, 0.17, 0.17)
        elif is_walkway or kind == "cycleway":
            color = Color(0.34, 0.34, 0.32)
        for i in range(points.size() - 1):
            var a := Vector2(float(points[i][0]), float(points[i][1]))
            var b := Vector2(float(points[i + 1][0]), float(points[i + 1][1]))
            var direction := b - a
            var segment_length := direction.length()
            if segment_length < 0.5:
                continue
            direction = direction.normalized()
            var side := Vector2(-direction.y, direction.x)
            if not is_walkway and kind not in ["cycleway", "track"]:
                var cell_size := 500.0
                var min_cell_x := int(floor(minf(a.x, b.x) / cell_size))
                var max_cell_x := int(floor(maxf(a.x, b.x) / cell_size))
                var min_cell_z := int(floor(minf(a.y, b.y) / cell_size))
                var max_cell_z := int(floor(maxf(a.y, b.y) / cell_size))
                for cell_x in range(min_cell_x, max_cell_x + 1):
                    for cell_z in range(min_cell_z, max_cell_z + 1):
                        var cell_key := Vector2i(cell_x, cell_z)
                        if not road_cells.has(cell_key):
                            road_cells[cell_key] = []
                        road_cells[cell_key].append({"a": a, "b": b, "width": width})
            var half_width := width * 0.5
            var al := a + side * half_width
            var ar := a - side * half_width
            var bl := b + side * half_width
            var br := b - side * half_width
            var v1 := Vector3(al.x, _terrain_height(al.x, al.y) + 0.36, al.y)
            var v2 := Vector3(ar.x, _terrain_height(ar.x, ar.y) + 0.36, ar.y)
            var v3 := Vector3(bl.x, _terrain_height(bl.x, bl.y) + 0.36, bl.y)
            var v4 := Vector3(br.x, _terrain_height(br.x, br.y) + 0.36, br.y)
            var road_u := segment_length / 3.2
            surface.set_uv(Vector2(0.0, 0.0)); surface.set_color(color); surface.add_vertex(v1)
            surface.set_uv(Vector2(road_u, 0.0)); surface.set_color(color); surface.add_vertex(v3)
            surface.set_uv(Vector2(0.0, 1.0)); surface.set_color(color); surface.add_vertex(v2)
            surface.set_uv(Vector2(0.0, 1.0)); surface.set_color(color); surface.add_vertex(v2)
            surface.set_uv(Vector2(road_u, 0.0)); surface.set_color(color); surface.add_vertex(v3)
            surface.set_uv(Vector2(road_u, 1.0)); surface.set_color(color); surface.add_vertex(v4)
            if kind in ["motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link", "secondary"] and segment_length >= 7.0:
                var dash_len := minf(4.2, segment_length * 0.55)
                var mid := (a + b) * 0.5
                var half := direction * (dash_len * 0.5)
                var line_side := side * 0.085
                var p0 := mid - half - line_side
                var p1 := mid + half - line_side
                var p2 := mid + half + line_side
                var p3 := mid - half + line_side
                _add_surface_quad(markings, Vector3(p0.x, _terrain_height(p0.x, p0.y) + 0.49, p0.y), Vector3(p1.x, _terrain_height(p1.x, p1.y) + 0.49, p1.y), Vector3(p2.x, _terrain_height(p2.x, p2.y) + 0.49, p2.y), Vector3(p3.x, _terrain_height(p3.x, p3.y) + 0.49, p3.y), Color(0.88, 0.88, 0.82))
            # Bordillos y aceras de bloques en vías urbanas.
            if kind in ["residential", "living_street", "service", "unclassified", "tertiary"] and segment_length >= 3.5:
                for side_sign in [-1.0, 1.0]:
                    var outward: Vector2 = side * float(side_sign)
                    var inner_a: Vector2 = a + outward * (half_width + 0.08)
                    var inner_b: Vector2 = b + outward * (half_width + 0.08)
                    var curb_a: Vector2 = a + outward * (half_width + 0.34)
                    var curb_b: Vector2 = b + outward * (half_width + 0.34)
                    var outer_a: Vector2 = a + outward * (half_width + 2.35)
                    var outer_b: Vector2 = b + outward * (half_width + 2.35)
                    _add_surface_quad(curbs, Vector3(inner_a.x, _terrain_height(inner_a.x, inner_a.y) + 0.44, inner_a.y), Vector3(inner_b.x, _terrain_height(inner_b.x, inner_b.y) + 0.44, inner_b.y), Vector3(curb_b.x, _terrain_height(curb_b.x, curb_b.y) + 0.46, curb_b.y), Vector3(curb_a.x, _terrain_height(curb_a.x, curb_a.y) + 0.46, curb_a.y), Color(0.56, 0.57, 0.55))
                    _add_surface_quad(sidewalks, Vector3(curb_a.x, _terrain_height(curb_a.x, curb_a.y) + 0.45, curb_a.y), Vector3(curb_b.x, _terrain_height(curb_b.x, curb_b.y) + 0.45, curb_b.y), Vector3(outer_b.x, _terrain_height(outer_b.x, outer_b.y) + 0.45, outer_b.y), Vector3(outer_a.x, _terrain_height(outer_a.x, outer_a.y) + 0.45, outer_a.y), Color(0.42, 0.43, 0.42))
                    var joint_step := 2.8
                    var joint_distance := joint_step
                    while joint_distance < segment_length - 0.7:
                        var t := joint_distance / segment_length
                        var center := a.lerp(b, t)
                        var j0: Vector2 = center + outward * (half_width + 0.34)
                        var j1: Vector2 = center + outward * (half_width + 2.35)
                        var j2: Vector2 = j1 + direction * 0.055
                        var j3: Vector2 = j0 + direction * 0.055
                        _add_surface_quad(paving_joints, Vector3(j0.x, _terrain_height(j0.x, j0.y) + 0.47, j0.y), Vector3(j1.x, _terrain_height(j1.x, j1.y) + 0.47, j1.y), Vector3(j2.x, _terrain_height(j2.x, j2.y) + 0.47, j2.y), Vector3(j3.x, _terrain_height(j3.x, j3.y) + 0.47, j3.y), Color(0.29, 0.30, 0.29))
                        joint_distance += joint_step
            # Quitamiedos metálicos en carreteras principales y secundarias.
            if kind in ["trunk", "primary", "secondary"] and segment_length >= 18.0:
                for side_sign in [-1.0, 1.0]:
                    var rail_side: Vector2 = side * float(side_sign)
                    var rail_a: Vector2 = a + rail_side * (half_width + 1.05)
                    var rail_b: Vector2 = b + rail_side * (half_width + 1.05)
                    _add_surface_quad(guardrails, Vector3(rail_a.x, _terrain_height(rail_a.x, rail_a.y) + 0.91, rail_a.y), Vector3(rail_b.x, _terrain_height(rail_b.x, rail_b.y) + 0.91, rail_b.y), Vector3(rail_b.x, _terrain_height(rail_b.x, rail_b.y) + 1.03, rail_b.y), Vector3(rail_a.x, _terrain_height(rail_a.x, rail_a.y) + 1.03, rail_a.y), Color(0.55, 0.59, 0.61))
                    var post_count := int(segment_length / 14.0)
                    for post_index in range(1, post_count):
                        var post_t := float(post_index) / float(post_count)
                        var post_point: Vector2 = a.lerp(b, post_t) + rail_side * (half_width + 1.05)
                        guardrail_posts.append(Vector3(post_point.x, _terrain_height(post_point.x, post_point.y) + 0.42, post_point.y))
    _flush_geo_road_batch(surface, markings, sidewalks, curbs, paving_joints, guardrails, road_material)
    _set_loading_progress(75.0, "Red viaria lista · %d trazados" % road_count)
    await get_tree().process_frame
    if not guardrail_posts.is_empty():
        var post_multimesh := MultiMesh.new()
        post_multimesh.transform_format = MultiMesh.TRANSFORM_3D
        var post_mesh := CylinderMesh.new()
        post_mesh.top_radius = 0.045
        post_mesh.bottom_radius = 0.07
        post_mesh.height = 0.86
        post_mesh.radial_segments = 8
        post_multimesh.mesh = post_mesh
        post_multimesh.instance_count = guardrail_posts.size()
        for i in range(guardrail_posts.size()):
            post_multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, guardrail_posts[i]))
            if i > 0 and i % 1000 == 0:
                var post_progress := 75.0 + 0.8 * float(i) / float(maxi(guardrail_posts.size(), 1))
                _set_loading_progress(post_progress, "Montando quitamiedos: %d / %d" % [i, guardrail_posts.size()])
                await get_tree().process_frame
        var post_instance := MultiMeshInstance3D.new()
        post_instance.multimesh = post_multimesh
        var post_material := StandardMaterial3D.new()
        post_material.albedo_color = Color(0.43, 0.47, 0.49)
        post_material.metallic = 0.78
        post_material.roughness = 0.28
        post_instance.material_override = post_material
        var map_bounds: Array = geo_data.get("bounds", [-30000.0, -20000.0, 30000.0, 20000.0])
        post_instance.custom_aabb = AABB(Vector3(float(map_bounds[0]) - 200.0, -30.0, float(map_bounds[1]) - 200.0), Vector3(float(map_bounds[2]) - float(map_bounds[0]) + 400.0, 500.0, float(map_bounds[3]) - float(map_bounds[1]) + 400.0))
        add_child(post_instance)


func _flush_geo_road_batch(
    surface: SurfaceTool,
    markings: SurfaceTool,
    sidewalks: SurfaceTool,
    curbs: SurfaceTool,
    paving_joints: SurfaceTool,
    guardrails: SurfaceTool,
    road_material: StandardMaterial3D
) -> void:
    surface.generate_normals()
    var mesh_data: Mesh = surface.commit()
    if mesh_data != null and mesh_data.get_surface_count() > 0:
        var road_mesh := MeshInstance3D.new()
        road_mesh.mesh = mesh_data
        road_mesh.material_override = road_material
        road_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        add_child(road_mesh)
    _commit_colored_surface(markings, 0.83)
    _commit_colored_surface(sidewalks, 0.95, "res://cantabria_paving.png")
    _commit_colored_surface(curbs, 0.84)
    _commit_colored_surface(paving_joints, 0.92)
    _commit_colored_surface(guardrails, 0.28)

func _commit_colored_surface(surface: SurfaceTool, roughness_value: float, texture_path: String = "") -> void:
    surface.generate_normals()
    var mesh_data: Mesh = surface.commit()
    if mesh_data == null or mesh_data.get_surface_count() == 0:
        return
    var instance := MeshInstance3D.new()
    instance.mesh = mesh_data
    var material := StandardMaterial3D.new()
    if not texture_path.is_empty() and ResourceLoader.exists(texture_path):
        material.albedo_texture = load(texture_path)
        material.vertex_color_use_as_albedo = false
        material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
    else:
        material.vertex_color_use_as_albedo = true
    material.cull_mode = BaseMaterial3D.CULL_DISABLED
    material.roughness = roughness_value
    instance.material_override = material
    instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(instance)
func _add_surface_quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
    var u_scale := maxf(a.distance_to(b) / 2.8, 0.02)
    var v_scale := maxf(a.distance_to(d) / 2.8, 0.02)
    surface.set_uv(Vector2(0.0, 0.0)); surface.set_color(color); surface.add_vertex(a)
    surface.set_uv(Vector2(u_scale, 0.0)); surface.set_color(color); surface.add_vertex(b)
    surface.set_uv(Vector2(u_scale, v_scale)); surface.set_color(color); surface.add_vertex(c)
    surface.set_uv(Vector2(0.0, 0.0)); surface.set_color(color); surface.add_vertex(a)
    surface.set_uv(Vector2(u_scale, v_scale)); surface.set_color(color); surface.add_vertex(c)
    surface.set_uv(Vector2(0.0, v_scale)); surface.set_color(color); surface.add_vertex(d)

func _osm_color(raw_value: String, fallback: Color) -> Color:
    var value := raw_value.strip_edges().to_lower()
    if value.is_empty():
        return fallback
    match value:
        "red", "terracotta", "brick":
            return Color(0.47, 0.21, 0.16)
        "brown":
            return Color(0.35, 0.20, 0.14)
        "black", "charcoal", "slate":
            return Color(0.19, 0.20, 0.21)
        "grey", "gray":
            return Color(0.43, 0.44, 0.43)
        "white", "cream":
            return Color(0.79, 0.75, 0.65)
        "green":
            return Color(0.24, 0.33, 0.20)
    return Color.from_string(value, fallback)

func _build_geo_villages() -> void:
    for place in geo_data.get("places", []):
        var pos: Array = place.get("position", [0.0, 0.0])
        var px := float(pos[0])
        var pz := float(pos[1])
        _add_direction_sign(str(place.get("name", "Localidad")), Vector3(px, _terrain_height(px, pz) + 3.0, pz))
    var buildings: Array = geo_data.get("buildings", [])
    var batch_size := 5000.0
    var batches: Dictionary = {}
    collision_cells.clear()
    var building_count := buildings.size()
    for i in range(building_count):
        if i % 40 == 0:
            var building_progress := 76.0 + 10.0 * float(i) / float(maxi(building_count, 1))
            _set_loading_progress(building_progress, "Edificios 3D: %d / %d" % [i, building_count])
            await get_tree().process_frame
        var building: Dictionary = buildings[i]
        var center: Array = building.get("center", [])
        var size: Array = building.get("size", [])
        if center.size() < 2 or size.size() < 2:
            continue
        var cx := float(center[0])
        var cz := float(center[1])
        var sx := clampf(float(size[0]), 3.0, 100.0)
        var sz := clampf(float(size[1]), 3.0, 100.0)
        var cell_key := Vector2i(int(floor(cx / batch_size)), int(floor(cz / batch_size)))
        if not collision_cells.has(cell_key):
            collision_cells[cell_key] = []
        collision_cells[cell_key].append({"center": Vector2(cx, cz), "half": Vector2(sx * 0.5, sz * 0.5)})
        if not batches.has(cell_key):
            var walls := SurfaceTool.new()
            walls.begin(Mesh.PRIMITIVE_TRIANGLES)
            var roofs := SurfaceTool.new()
            roofs.begin(Mesh.PRIMITIVE_TRIANGLES)
            var windows := SurfaceTool.new()
            windows.begin(Mesh.PRIMITIVE_TRIANGLES)
            var details := SurfaceTool.new()
            details.begin(Mesh.PRIMITIVE_TRIANGLES)
            batches[cell_key] = {"walls": walls, "roofs": roofs, "windows": windows, "details": details}
        var batch: Dictionary = batches[cell_key]
        var wall_surface: SurfaceTool = batch["walls"]
        var roof_surface: SurfaceTool = batch["roofs"]
        var window_surface: SurfaceTool = batch["windows"]
        var detail_surface: SurfaceTool = batch["details"]
        var footprint_data: Array = building.get("footprint", [])
        var polygon := PackedVector2Array()
        if footprint_data.size() >= 3:
            for point in footprint_data:
                polygon.append(Vector2(float(point[0]), float(point[1])))
        else:
            polygon = PackedVector2Array([
                Vector2(cx - sx * 0.5, cz - sz * 0.5),
                Vector2(cx + sx * 0.5, cz - sz * 0.5),
                Vector2(cx + sx * 0.5, cz + sz * 0.5),
                Vector2(cx - sx * 0.5, cz + sz * 0.5)
            ])
        if polygon.size() > 2 and polygon[0].is_equal_approx(polygon[polygon.size() - 1]):
            polygon.remove_at(polygon.size() - 1)
        if polygon.size() < 3:
            continue
        var building_height := clampf(float(building.get("height", 7.0)), 3.0, 55.0)
        var ground := _terrain_height(cx, cz)
        var kind := str(building.get("kind", "house"))
        var wall_color := Color(0.72, 0.68, 0.59)
        var default_roof := Color(0.43, 0.23, 0.17)
        if kind in ["industrial", "warehouse", "commercial", "factory"]:
            wall_color = Color(0.57, 0.59, 0.58)
            default_roof = Color(0.32, 0.34, 0.34)
        elif kind in ["apartments", "hotel", "civic"]:
            wall_color = Color(0.76, 0.73, 0.65)
            default_roof = Color(0.38, 0.31, 0.26)
        wall_color = _osm_color(str(building.get("facade_colour", "")), wall_color)
        var roof_color := _osm_color(str(building.get("roof_colour", "")), default_roof)
        for edge_index in range(polygon.size()):
            var a2: Vector2 = polygon[edge_index]
            var b2: Vector2 = polygon[(edge_index + 1) % polygon.size()]
            var edge := b2 - a2
            var edge_length := edge.length()
            if edge_length < 0.4:
                continue
            var bottom_a := Vector3(a2.x, ground, a2.y)
            var bottom_b := Vector3(b2.x, ground, b2.y)
            var top_a := Vector3(a2.x, ground + building_height, a2.y)
            var top_b := Vector3(b2.x, ground + building_height, b2.y)
            _add_surface_quad(wall_surface, bottom_a, bottom_b, top_b, top_a, wall_color)
            if edge_length >= 5.5 and building_height >= 4.0:
                var direction := edge / edge_length
                var normal := Vector2(-direction.y, direction.x)
                var window_count := mini(2, int(floor(edge_length / 5.0)))
                var levels := 1
                var levels_raw := str(building.get("levels", ""))
                if not levels_raw.is_empty():
                    levels = clampi(int(round(float(levels_raw))), 1, 4)
                else:
                    levels = clampi(int(round(building_height / 3.0)), 1, 4)
                for floor_index in range(levels):
                    var wy := ground + 1.7 + float(floor_index) * 2.8
                    if wy + 0.6 > ground + building_height - 0.25:
                        continue
                    for window_index in range(window_count):
                        var t := float(window_index + 1) / float(window_count + 1)
                        var window_center := a2.lerp(b2, t) + normal * 0.045
                        var half_width := minf(0.52, edge_length / float(window_count + 1) * 0.22)
                        var left_2d := window_center - direction * half_width
                        var right_2d := window_center + direction * half_width
                        var wl := Vector3(left_2d.x, wy - 0.52, left_2d.y)
                        var wr := Vector3(right_2d.x, wy - 0.52, right_2d.y)
                        var wt_r := Vector3(right_2d.x, wy + 0.52, right_2d.y)
                        var wt_l := Vector3(left_2d.x, wy + 0.52, left_2d.y)
                        _add_surface_quad(window_surface, wl, wr, wt_r, wt_l, Color(0.055, 0.13, 0.20))
                        # Marcos, vierteaguas y parteluz: el hueco deja de parecer un pegote plano.
                        var frame_color := Color(0.80, 0.77, 0.68) if kind in ["house", "detached", "residential"] else Color(0.25, 0.27, 0.28)
                        var frame_offset := normal * 0.105
                        var frame_left := left_2d + frame_offset
                        var frame_right := right_2d + frame_offset
                        var frame_half := 0.075
                        var frame_bl := Vector3(frame_left.x, wy - 0.60, frame_left.y)
                        var frame_br := Vector3(frame_right.x, wy - 0.60, frame_right.y)
                        var frame_tr := Vector3(frame_right.x, wy + 0.60, frame_right.y)
                        var frame_tl := Vector3(frame_left.x, wy + 0.60, frame_left.y)
                        _add_surface_quad(detail_surface, frame_bl, frame_br, Vector3(frame_br.x, wy - 0.52, frame_br.z), Vector3(frame_bl.x, wy - 0.52, frame_bl.z), frame_color)
                        _add_surface_quad(detail_surface, Vector3(frame_tl.x, wy + 0.52, frame_tl.z), Vector3(frame_tr.x, wy + 0.52, frame_tr.z), frame_tr, frame_tl, frame_color)
                        var left_inner := frame_left + direction * frame_half
                        var right_inner := frame_right - direction * frame_half
                        _add_surface_quad(detail_surface, frame_bl, Vector3(left_inner.x, wy - 0.52, left_inner.y), Vector3(left_inner.x, wy + 0.52, left_inner.y), frame_tl, frame_color)
                        _add_surface_quad(detail_surface, Vector3(right_inner.x, wy - 0.52, right_inner.y), frame_br, frame_tr, Vector3(right_inner.x, wy + 0.52, right_inner.y), frame_color)
                        var mullion_left := window_center - direction * 0.035 + normal * 0.12
                        var mullion_right := window_center + direction * 0.035 + normal * 0.12
                        _add_surface_quad(detail_surface, Vector3(mullion_left.x, wy - 0.5, mullion_left.y), Vector3(mullion_right.x, wy - 0.5, mullion_right.y), Vector3(mullion_right.x, wy + 0.5, mullion_right.y), Vector3(mullion_left.x, wy + 0.5, mullion_left.y), frame_color.darkened(0.16))
        # Zócalo de piedra y cornisa superior en cada fachada.
        var trim_color := wall_color.darkened(0.17)
        for edge_index in range(polygon.size()):
            var trim_a: Vector2 = polygon[edge_index]
            var trim_b: Vector2 = polygon[(edge_index + 1) % polygon.size()]
            if trim_a.distance_to(trim_b) < 1.0:
                continue
            _add_surface_quad(detail_surface, Vector3(trim_a.x, ground + 0.34, trim_a.y), Vector3(trim_b.x, ground + 0.34, trim_b.y), Vector3(trim_b.x, ground + 0.50, trim_b.y), Vector3(trim_a.x, ground + 0.50, trim_a.y), trim_color)
            _add_surface_quad(detail_surface, Vector3(trim_a.x, ground + building_height - 0.24, trim_a.y), Vector3(trim_b.x, ground + building_height - 0.24, trim_b.y), Vector3(trim_b.x, ground + building_height - 0.08, trim_b.y), Vector3(trim_a.x, ground + building_height - 0.08, trim_a.y), wall_color.lightened(0.10))
        var roof_shape := str(building.get("roof_shape", "flat")).to_lower()
        var roof_height_raw := str(building.get("roof_height", ""))
        var roof_height := 0.0
        if not roof_height_raw.is_empty():
            roof_height = clampf(float(roof_height_raw.replace("m", "").strip_edges()), 0.0, 12.0)
        if roof_height <= 0.0 and roof_shape in ["gabled", "pitched", "hipped"]:
            roof_height = clampf(minf(sx, sz) * 0.20, 0.8, 3.0)
        var min_x := INF
        var max_x := -INF
        var min_z := INF
        var max_z := -INF
        for point in polygon:
            min_x = minf(min_x, point.x)
            max_x = maxf(max_x, point.x)
            min_z = minf(min_z, point.y)
            max_z = maxf(max_z, point.y)
        if roof_height > 0.0 and polygon.size() == 4:
            var ridge_y := ground + building_height + roof_height
            if (max_x - min_x) >= (max_z - min_z):
                var mid_z := (min_z + max_z) * 0.5
                _add_surface_quad(roof_surface, Vector3(min_x, ground + building_height, min_z), Vector3(max_x, ground + building_height, min_z), Vector3(max_x, ridge_y, mid_z), Vector3(min_x, ridge_y, mid_z), roof_color)
                _add_surface_quad(roof_surface, Vector3(min_x, ridge_y, mid_z), Vector3(max_x, ridge_y, mid_z), Vector3(max_x, ground + building_height, max_z), Vector3(min_x, ground + building_height, max_z), roof_color)
            else:
                var mid_x := (min_x + max_x) * 0.5
                _add_surface_quad(roof_surface, Vector3(min_x, ground + building_height, min_z), Vector3(mid_x, ridge_y, min_z), Vector3(mid_x, ridge_y, max_z), Vector3(min_x, ground + building_height, max_z), roof_color)
                _add_surface_quad(roof_surface, Vector3(mid_x, ridge_y, min_z), Vector3(max_x, ground + building_height, min_z), Vector3(max_x, ground + building_height, max_z), Vector3(mid_x, ridge_y, max_z), roof_color)
        else:
            var triangles := Geometry2D.triangulate_polygon(polygon)
            for tri_index in range(0, triangles.size(), 3):
                var p0: Vector2 = polygon[triangles[tri_index]]
                var p1: Vector2 = polygon[triangles[tri_index + 1]]
                var p2: Vector2 = polygon[triangles[tri_index + 2]]
                roof_surface.set_uv(Vector2(p0.x / 3.0, p0.y / 3.0)); roof_surface.set_color(roof_color); roof_surface.add_vertex(Vector3(p0.x, ground + building_height + 0.12, p0.y))
                roof_surface.set_uv(Vector2(p1.x / 3.0, p1.y / 3.0)); roof_surface.set_color(roof_color); roof_surface.add_vertex(Vector3(p1.x, ground + building_height + 0.12, p1.y))
                roof_surface.set_uv(Vector2(p2.x / 3.0, p2.y / 3.0)); roof_surface.set_color(roof_color); roof_surface.add_vertex(Vector3(p2.x, ground + building_height + 0.12, p2.y))
    var committed_batches := 0
    for key in batches.keys():
        var batch: Dictionary = batches[key]
        var wall_surface: SurfaceTool = batch["walls"]
        var roof_surface: SurfaceTool = batch["roofs"]
        var window_surface: SurfaceTool = batch["windows"]
        var detail_surface: SurfaceTool = batch["details"]

        var wall_data: Mesh = wall_surface.commit()
        if wall_data != null and wall_data.get_surface_count() > 0:
            var wall_mesh := MeshInstance3D.new()
            wall_mesh.mesh = wall_data
            var wall_material := StandardMaterial3D.new()
            wall_material.vertex_color_use_as_albedo = true
            if ResourceLoader.exists("res://cantabria_plaster.png"):
                wall_material.albedo_texture = load("res://cantabria_plaster.png")
                wall_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
            wall_material.roughness = 0.88
            wall_material.cull_mode = BaseMaterial3D.CULL_DISABLED
            wall_mesh.material_override = wall_material
            add_child(wall_mesh)

        var roof_data: Mesh = roof_surface.commit()
        if roof_data != null and roof_data.get_surface_count() > 0:
            var roof_mesh_instance := MeshInstance3D.new()
            roof_mesh_instance.mesh = roof_data
            var roof_material := StandardMaterial3D.new()
            roof_material.vertex_color_use_as_albedo = true
            if ResourceLoader.exists("res://cantabria_roof_tiles.png"):
                roof_material.albedo_texture = load("res://cantabria_roof_tiles.png")
                roof_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
            roof_material.roughness = 0.84
            roof_material.cull_mode = BaseMaterial3D.CULL_DISABLED
            roof_mesh_instance.material_override = roof_material
            add_child(roof_mesh_instance)

        var window_data: Mesh = window_surface.commit()
        if window_data != null and window_data.get_surface_count() > 0:
            var window_mesh_instance := MeshInstance3D.new()
            window_mesh_instance.mesh = window_data
            var window_material := StandardMaterial3D.new()
            window_material.vertex_color_use_as_albedo = true
            window_material.roughness = 0.24
            window_material.metallic = 0.08
            window_material.cull_mode = BaseMaterial3D.CULL_DISABLED
            window_mesh_instance.material_override = window_material
            add_child(window_mesh_instance)

        var detail_data: Mesh = detail_surface.commit()
        if detail_data != null and detail_data.get_surface_count() > 0:
            var detail_mesh_instance := MeshInstance3D.new()
            detail_mesh_instance.mesh = detail_data
            var detail_material := StandardMaterial3D.new()
            detail_material.vertex_color_use_as_albedo = true
            detail_material.roughness = 0.68
            detail_material.metallic = 0.12
            detail_material.cull_mode = BaseMaterial3D.CULL_DISABLED
            detail_mesh_instance.material_override = detail_material
            add_child(detail_mesh_instance)
        committed_batches += 1
        if committed_batches % 2 == 0:
            await get_tree().process_frame
    _set_loading_progress(87.0, "Edificios construidos · %d" % building_count)
    await get_tree().process_frame
func _build_geo_trees() -> void:
    if route_points.size() < 2:
        return
    var positions: Array[Vector3] = []
    var pines: Array[Vector3] = []
    for i in range(0, route_points.size(), 2):
        if i % 256 == 0:
            _set_loading_progress(88.0 + 1.0 * float(i) / float(maxi(route_points.size(), 1)), "Distribuyendo árboles: %d / %d" % [i, route_points.size()])
            await get_tree().process_frame
        var center := _route_point(i)
        for side in [-1.0, 1.0]:
            for j in range(3):
                if positions.size() + pines.size() >= 12000:
                    break
                var x := center.x + rng.randf_range(36.0, 185.0) * float(side)
                var z := center.y + rng.randf_range(-95.0, 95.0)
                var ground := _terrain_height(x, z)
                if ground < 8.0:
                    continue
                var point := Vector3(x, ground, z)
                if rng.randf() < 0.23:
                    pines.append(point)
                else:
                    positions.append(point)
    if positions.is_empty() and pines.is_empty():
        return
    var all_positions: Array[Vector3] = []
    all_positions.append_array(positions)
    all_positions.append_array(pines)
    var trunks_mm := MultiMesh.new()
    trunks_mm.transform_format = MultiMesh.TRANSFORM_3D
    trunks_mm.use_colors = true
    var trunk_mesh := CylinderMesh.new()
    trunk_mesh.top_radius = 0.14
    trunk_mesh.bottom_radius = 0.29
    trunk_mesh.height = 5.2
    trunk_mesh.radial_segments = 9
    trunks_mm.mesh = trunk_mesh
    trunks_mm.instance_count = all_positions.size()
    for i in range(all_positions.size()):
        var at := all_positions[i]
        var scale := Vector3(rng.randf_range(0.78, 1.18), rng.randf_range(0.8, 1.25), rng.randf_range(0.78, 1.18))
        trunks_mm.set_instance_transform(i, Transform3D(Basis.from_scale(scale), at + Vector3(0.0, 2.55 * scale.y, 0.0)))
        trunks_mm.set_instance_color(i, Color(0.34, 0.22, 0.14).lerp(Color(0.48, 0.32, 0.20), rng.randf() * 0.35))
        if i > 0 and i % 1024 == 0:
            await get_tree().process_frame
    var trunk_instance := MultiMeshInstance3D.new()
    trunk_instance.multimesh = trunks_mm
    var trunk_material := StandardMaterial3D.new()
    trunk_material.vertex_color_use_as_albedo = true
    trunk_material.roughness = 1.0
    trunk_instance.material_override = trunk_material
    var vegetation_bounds: Array = geo_data.get("bounds", [-30000.0, -20000.0, 30000.0, 20000.0])
    trunk_instance.custom_aabb = AABB(Vector3(float(vegetation_bounds[0]) - 250.0, -20.0, float(vegetation_bounds[1]) - 250.0), Vector3(float(vegetation_bounds[2]) - float(vegetation_bounds[0]) + 500.0, 500.0, float(vegetation_bounds[3]) - float(vegetation_bounds[1]) + 500.0))
    add_child(trunk_instance)
    if not positions.is_empty():
        var leaves_mm := MultiMesh.new()
        leaves_mm.transform_format = MultiMesh.TRANSFORM_3D
        leaves_mm.use_colors = true
        var leaf_cluster := SphereMesh.new()
        leaf_cluster.radius = 1.0
        leaf_cluster.height = 2.0
        leaf_cluster.radial_segments = 9
        leaf_cluster.rings = 5
        leaves_mm.mesh = leaf_cluster
        var cluster_offsets := [Vector3(0.0, 5.5, 0.0), Vector3(1.0, 4.8, 0.1), Vector3(-0.95, 4.7, -0.1), Vector3(0.0, 4.6, 1.0), Vector3(0.0, 4.7, -0.95)]
        var cluster_scales := [Vector3(1.35, 1.32, 1.3), Vector3(0.96, 1.05, 0.95), Vector3(1.03, 1.12, 0.98), Vector3(0.94, 1.02, 0.98), Vector3(0.98, 1.03, 0.92)]
        leaves_mm.instance_count = positions.size() * cluster_offsets.size()
        var greens := [Color(0.12, 0.29, 0.12), Color(0.17, 0.36, 0.16), Color(0.22, 0.39, 0.17), Color(0.26, 0.38, 0.14), Color(0.13, 0.32, 0.20)]
        for i in range(positions.size()):
            var at := positions[i]
            var tint: Color = greens[rng.randi_range(0, greens.size() - 1)]
            for j in range(cluster_offsets.size()):
                var index := i * cluster_offsets.size() + j
                var offset: Vector3 = cluster_offsets[j]
                var size: Vector3 = cluster_scales[j] * rng.randf_range(0.84, 1.16)
                var basis := Basis.from_scale(size)
                basis = basis.rotated(Vector3.UP, rng.randf_range(-0.45, 0.45))
                leaves_mm.set_instance_transform(index, Transform3D(basis, at + offset + Vector3(rng.randf_range(-0.18, 0.18), 0.0, rng.randf_range(-0.18, 0.18))))
                leaves_mm.set_instance_color(index, tint.lerp(Color(0.34, 0.42, 0.17), rng.randf_range(0.0, 0.22)))
            if i > 0 and i % 512 == 0:
                await get_tree().process_frame
        var leaves_instance := MultiMeshInstance3D.new()
        leaves_instance.multimesh = leaves_mm
        var leaves_material := StandardMaterial3D.new()
        leaves_material.vertex_color_use_as_albedo = true
        if ResourceLoader.exists("res://cantabria_leaves.png"):
            leaves_material.albedo_texture = load("res://cantabria_leaves.png")
            leaves_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
            leaves_material.alpha_scissor_threshold = 0.32
            leaves_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
        leaves_material.roughness = 1.0
        leaves_material.cull_mode = BaseMaterial3D.CULL_DISABLED
        leaves_instance.material_override = leaves_material
        leaves_instance.custom_aabb = AABB(Vector3(float(vegetation_bounds[0]) - 250.0, -20.0, float(vegetation_bounds[1]) - 250.0), Vector3(float(vegetation_bounds[2]) - float(vegetation_bounds[0]) + 500.0, 500.0, float(vegetation_bounds[3]) - float(vegetation_bounds[1]) + 500.0))
        add_child(leaves_instance)
    if not pines.is_empty():
        var pine_mm := MultiMesh.new()
        pine_mm.transform_format = MultiMesh.TRANSFORM_3D
        pine_mm.use_colors = true
        var pine_mesh := CylinderMesh.new()
        pine_mesh.bottom_radius = 1.35
        pine_mesh.top_radius = 0.015
        pine_mesh.height = 3.4
        pine_mesh.radial_segments = 9
        pine_mm.mesh = pine_mesh
        pine_mm.instance_count = pines.size() * 3
        for i in range(pines.size()):
            var at := pines[i]
            for level in range(3):
                var index := i * 3 + level
                var scale := 1.0 - float(level) * 0.21
                var basis := Basis.from_scale(Vector3(scale, 0.85, scale))
                pine_mm.set_instance_transform(index, Transform3D(basis, at + Vector3(0.0, 3.1 + float(level) * 1.1, 0.0)))
                pine_mm.set_instance_color(index, Color(0.075, 0.22, 0.105).lerp(Color(0.20, 0.34, 0.16), rng.randf() * 0.35))
            if i > 0 and i % 512 == 0:
                await get_tree().process_frame
        var pine_instance := MultiMeshInstance3D.new()
        pine_instance.multimesh = pine_mm
        var pine_material := StandardMaterial3D.new()
        pine_material.vertex_color_use_as_albedo = true
        pine_material.roughness = 1.0
        pine_instance.material_override = pine_material
        pine_instance.custom_aabb = AABB(Vector3(float(vegetation_bounds[0]) - 250.0, -20.0, float(vegetation_bounds[1]) - 250.0), Vector3(float(vegetation_bounds[2]) - float(vegetation_bounds[0]) + 500.0, 500.0, float(vegetation_bounds[3]) - float(vegetation_bounds[1]) + 500.0))
        add_child(pine_instance)
func _nearest_geo_place(position: Vector3) -> String:
    var best_name := "Cantabria"
    var best_distance := INF
    for place in geo_data.get("places", []):
        var pos: Array = place.get("position", [0.0, 0.0])
        var dx := position.x - float(pos[0])
        var dz := position.z - float(pos[1])
        var dist := dx * dx + dz * dz
        if dist < best_distance:
            best_distance = dist
            best_name = str(place.get("name", "Cantabria"))
    return best_name

func _build_villages() -> void:
    if use_geo_map:
        await _build_geo_villages()
        return
    var places := [
        {"name": "Los Corrales de Buelna", "z": -220.0},
        {"name": "Torrelavega", "z": -145.0},
        {"name": "Polanco", "z": -75.0},
        {"name": "Santander", "z": 5.0},
        {"name": "Solares", "z": 92.0},
        {"name": "Peña Cabarga", "z": 165.0},
        {"name": "Cabárceno", "z": 238.0}
    ]
    for place in places:
        var z := float(place["z"])
        var center_x := _road_x(z)
        _add_direction_sign(str(place["name"]), Vector3(center_x + 8.0, _terrain_height(center_x + 8.0, z) + 3.0, z))
        for j in range(3):
            var side := -1.0 if j % 2 == 0 else 1.0
            var x := center_x + side * (19.0 + float(j) * 10.0)
            var hz := z + float(j - 1) * 8.0
            _add_house(Vector3(x, _terrain_height(x, hz), hz), j)

func _add_direction_sign(label_text: String, at: Vector3) -> void:
    var post := MeshInstance3D.new()
    var post_mesh := BoxMesh.new()
    post_mesh.size = Vector3(0.16, 2.8, 0.16)
    post.mesh = post_mesh
    post.material_override = _material(Color(0.62, 0.64, 0.65))
    post.position = at + Vector3(0.0, -1.15, 0.0)
    add_child(post)
    var board := MeshInstance3D.new()
    var board_mesh := BoxMesh.new()
    board_mesh.size = Vector3(5.8, 1.0, 0.18)
    board.mesh = board_mesh
    board.material_override = _material(Color(0.08, 0.29, 0.17))
    board.position = at + Vector3(0.0, 0.5, 0.0)
    add_child(board)
    var text_3d := Label3D.new()
    text_3d.text = label_text
    text_3d.font_size = 48
    text_3d.pixel_size = 0.012
    text_3d.modulate = Color.WHITE
    text_3d.position = at + Vector3(0.0, 0.5, 0.12)
    text_3d.billboard = BaseMaterial3D.BILLBOARD_ENABLED
    add_child(text_3d)

func _add_house(at: Vector3, variant: int) -> void:
    var house := MeshInstance3D.new()
    var body := BoxMesh.new()
    body.size = Vector3(7.0, 4.4, 6.0)
    house.mesh = body
    var colors := [Color(0.78, 0.72, 0.58), Color(0.72, 0.76, 0.72), Color(0.82, 0.78, 0.68)]
    house.material_override = _material(colors[variant % colors.size()])
    house.position = at + Vector3(0.0, 2.3, 0.0)
    add_child(house)
    var roof := MeshInstance3D.new()
    var roof_mesh := BoxMesh.new()
    roof_mesh.size = Vector3(7.7, 0.55, 6.7)
    roof.mesh = roof_mesh
    roof.material_override = _material(Color(0.34, 0.16, 0.12))
    roof.position = at + Vector3(0.0, 4.75, 0.0)
    add_child(roof)

func _build_trees() -> void:
    if use_geo_map:
        await _build_geo_trees()
        return
    for i in range(125):
        var z := rng.randf_range(-270.0, 270.0)
        var side := -1.0 if i % 2 == 0 else 1.0
        var x := _road_x(z) + side * rng.randf_range(15.0, 100.0)
        _add_tree(Vector3(x, _terrain_height(x, z), z), i)

func _add_tree(at: Vector3, variant: int) -> void:
    var trunk := MeshInstance3D.new()
    var trunk_mesh := CylinderMesh.new()
    trunk_mesh.top_radius = 0.22
    trunk_mesh.bottom_radius = 0.34
    trunk_mesh.height = 3.6
    trunk.mesh = trunk_mesh
    trunk.material_override = _material(Color(0.29, 0.18, 0.10))
    trunk.position = at + Vector3(0.0, 1.8, 0.0)
    add_child(trunk)
    var crown := MeshInstance3D.new()
    var crown_mesh := SphereMesh.new()
    crown_mesh.radius = 2.2
    crown_mesh.height = 4.4
    crown.mesh = crown_mesh
    var greens := [Color(0.12, 0.30, 0.13), Color(0.16, 0.37, 0.17), Color(0.20, 0.34, 0.14)]
    crown.material_override = _material(greens[variant % greens.size()])
    crown.position = at + Vector3(0.0, 4.0, 0.0)
    add_child(crown)

func _paint_material(color: Color) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.metallic = 0.58
    material.roughness = 0.23
    material.clearcoat_enabled = true
    material.clearcoat = 0.72
    material.clearcoat_roughness = 0.18
    return material

func _make_car_panel(parent: Node3D, size: Vector3, color: Color, at: Vector3, roughness: float = 0.35, metallic: float = 0.0) -> MeshInstance3D:
    var part := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = size
    part.mesh = mesh
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = roughness
    material.metallic = metallic
    part.material_override = material
    part.position = at
    parent.add_child(part)
    return part

func _make_car_lens(parent: Node3D, at: Vector3, color: Color, size: Vector3, luminous: bool = false) -> void:
    var lens := MeshInstance3D.new()
    var mesh := SphereMesh.new()
    mesh.radius = 1.0
    mesh.height = 1.0
    mesh.radial_segments = 12
    mesh.rings = 6
    lens.mesh = mesh
    lens.scale = size
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = 0.16
    material.metallic = 0.18
    if luminous:
        material.emission_enabled = true
        material.emission = color
        material.emission_energy_multiplier = 1.35
    lens.material_override = material
    lens.position = at
    parent.add_child(lens)

func _load_vehicle_catalog() -> void:
    vehicle_catalog.clear()
    var catalog_path := "res://vehicles/catalog.json"
    if FileAccess.file_exists(catalog_path):
        var parsed = JSON.parse_string(FileAccess.get_file_as_string(catalog_path))
        if typeof(parsed) == TYPE_ARRAY:
            for entry in parsed:
                if typeof(entry) == TYPE_DICTIONARY and bool(entry.get("free", false)):
                    vehicle_catalog.append(entry)
    if vehicle_catalog.is_empty():
        vehicle_catalog.append({
            "id": "fallback_sedan",
            "name": "Berlina básica",
            "category": "Berlina · respaldo",
            "description": "Vehículo de emergencia del proyecto.",
            "model": "res://vehicles/realistic-modern-car.glb",
            "model_scale": 2.2,
            "horsepower": 150,
            "torque_nm": 240,
            "mass_kg": 1400,
            "max_speed_kmh": 215,
            "accel_0_100_s": 8.5,
            "drive": "FWD",
            "wheelbase_m": 2.65,
            "grip": 0.92,
            "brake_g": 0.88,
            "cd": 0.31,
            "frontal_area_m2": 2.12,
            "wheel_radius_m": 0.32,
            "final_drive": 4.0,
            "rpm_redline": 6500,
            "rpm_peak_torque": 3800,
            "driven_axle_fraction": 0.62,
            "steer_low_speed_rad": 0.55,
            "steer_high_speed_rad": 0.13,
            "gear_ratios": [3.50, 2.10, 1.42, 1.03, 0.82, 0.68],
            "free": true,
            "unlock": "Disponible desde el inicio"
        })
    current_vehicle_index = 0
    current_vehicle = vehicle_catalog[0]
    current_gear = 1
    shift_cooldown = 0.0

func _load_current_vehicle_model() -> bool:
    if car_visual == null:
        return false
    for old_child in car_visual.get_children():
        car_visual.remove_child(old_child)
        old_child.queue_free()
    car_body = null
    wheel_nodes.clear()

    var requested_path := str(current_vehicle.get("model", "res://vehicles/realistic-modern-car.glb"))
    var candidates: Array[String] = [requested_path, "res://vehicles/realistic-modern-car.glb"]
    for model_path in candidates:
        if not ResourceLoader.exists(model_path):
            continue
        var model_scene := load(model_path) as PackedScene
        if model_scene == null:
            continue
        var model_root := model_scene.instantiate() as Node3D
        if model_root == null:
            continue
        var scale_factor := float(current_vehicle.get("model_scale", 2.2))
        model_root.scale = Vector3.ONE * scale_factor
        model_root.position = Vector3(0.0, float(current_vehicle.get("model_vertical_offset", 0.68)), 0.0)
        car_visual.add_child(model_root)
        return true
    return false

func _set_active_vehicle(index: int) -> void:
    if vehicle_catalog.is_empty():
        return
    current_vehicle_index = posmod(index, vehicle_catalog.size())
    current_vehicle = vehicle_catalog[current_vehicle_index]
    current_gear = 1
    shift_cooldown = 0.0
    speed = 0.0
    lateral_speed = 0.0
    steering = 0.0
    yaw_rate = 0.0
    if car_visual != null:
        _load_current_vehicle_model()
    if car != null:
        car.position.y = _terrain_height(car.position.x, car.position.z) + 0.32
    if speed_label != null:
        speed_label.text = "0"
    if rpm_label != null:
        rpm_label.text = "RPM 0850"
    if gear_label != null:
        gear_label.text = "N"

func _vehicle_max_speed_mps() -> float:
    return maxf(25.0, float(current_vehicle.get("max_speed_kmh", 205.0))) / 3.6

func _vehicle_reverse_speed_mps() -> float:
    return maxf(8.0, float(current_vehicle.get("reverse_speed_kmh", 32.0))) / 3.6

func _vehicle_current_rpm() -> float:
    var ratios: Array = current_vehicle.get("gear_ratios", [3.5, 2.1, 1.4, 1.0, 0.82, 0.68])
    if ratios.is_empty():
        return 850.0
    var gear_index := clampi(current_gear - 1, 0, ratios.size() - 1)
    var wheel_radius := maxf(0.20, float(current_vehicle.get("wheel_radius_m", 0.32)))
    var wheel_rpm := absf(speed) / (2.0 * PI * wheel_radius) * 60.0
    var rpm := wheel_rpm * float(ratios[gear_index]) * float(current_vehicle.get("final_drive", 4.0))
    if absf(speed) < 0.5:
        return 850.0
    return clampf(rpm, 850.0, float(current_vehicle.get("rpm_redline", 6500.0)) + 500.0)

func _update_vehicle_transmission(throttle: bool, delta: float) -> void:
    shift_cooldown = maxf(0.0, shift_cooldown - delta)
    var ratios: Array = current_vehicle.get("gear_ratios", [3.5, 2.1, 1.4, 1.0, 0.82, 0.68])
    if ratios.is_empty():
        current_gear = 1
        return
    current_gear = clampi(current_gear, 1, ratios.size())
    if shift_cooldown > 0.0:
        return
    var rpm := _vehicle_current_rpm()
    var redline := float(current_vehicle.get("rpm_redline", 6500.0))
    if throttle and rpm >= redline * 0.91 and current_gear < ratios.size():
        current_gear += 1
        shift_cooldown = 0.28
    elif rpm <= redline * 0.37 and current_gear > 1 and absf(speed) > 3.0:
        current_gear -= 1
        shift_cooldown = 0.22

func _vehicle_drive_acceleration(speed_mps: float) -> float:
    var mass := maxf(650.0, float(current_vehicle.get("mass_kg", 1400.0)))
    var horsepower := maxf(40.0, float(current_vehicle.get("horsepower", 150.0)))
    var target_time := maxf(2.0, float(current_vehicle.get("accel_0_100_s", 8.5)))
    var target_acceleration := 27.7778 / target_time
    var power_limit := horsepower * 735.5 * 0.90 / (mass * maxf(speed_mps, 3.0))

    var ratios: Array = current_vehicle.get("gear_ratios", [3.5, 2.1, 1.4, 1.0, 0.82, 0.68])
    var gear_index := clampi(current_gear - 1, 0, maxi(0, ratios.size() - 1))
    var gear_ratio := float(ratios[gear_index]) if not ratios.is_empty() else 1.0
    var torque := maxf(80.0, float(current_vehicle.get("torque_nm", 240.0)))
    var final_drive := maxf(2.0, float(current_vehicle.get("final_drive", 4.0)))
    var wheel_radius := maxf(0.20, float(current_vehicle.get("wheel_radius_m", 0.32)))
    var rpm_redline := float(current_vehicle.get("rpm_redline", 6500.0))
    var peak_rpm := float(current_vehicle.get("rpm_peak_torque", 3800.0))
    var rpm_factor := clampf(1.0 - absf(_vehicle_current_rpm() - peak_rpm) / maxf(rpm_redline - peak_rpm, 1.0) * 0.38, 0.62, 1.0)
    var torque_limited := torque * rpm_factor * gear_ratio * final_drive * 0.88 / (wheel_radius * mass)

    var grip := maxf(0.55, float(current_vehicle.get("grip", 0.92)))
    var driven_fraction := clampf(float(current_vehicle.get("driven_axle_fraction", 0.62)), 0.45, 1.0)
    var traction_limit := grip * 9.81 * driven_fraction
    var speed_ratio := clampf(speed_mps / _vehicle_max_speed_mps(), 0.0, 1.0)
    var target_curve := target_acceleration * lerpf(1.0, 0.88, speed_ratio)
    return maxf(0.1, minf(minf(target_curve, power_limit), minf(torque_limited, traction_limit)))

func _vehicle_road_drag_acceleration(speed_mps: float) -> float:
    var mass := maxf(650.0, float(current_vehicle.get("mass_kg", 1400.0)))
    var cd := maxf(0.20, float(current_vehicle.get("cd", 0.31)))
    var frontal_area := maxf(1.4, float(current_vehicle.get("frontal_area_m2", 2.12)))
    var aerodynamic := 0.5 * 1.225 * cd * frontal_area * speed_mps * speed_mps / mass
    var rolling := 0.014 * 9.81
    return aerodynamic + rolling

func _vehicle_brake_deceleration() -> float:
    return maxf(5.5, float(current_vehicle.get("brake_g", 0.88)) * 9.81)

func _build_car() -> void:
    car = Node3D.new()
    if use_geo_map:
        var start: Array = geo_data.get("start", [0.0, 0.0])
        var sx := float(start[0])
        var sz := float(start[1])
        car.position = Vector3(sx, _terrain_height(sx, sz) + 0.32, sz)
        var initial_sample := _route_sample(0.0)
        var direction: Vector2 = initial_sample["direction"]
        car.rotation.y = atan2(direction.x, direction.y)
    else:
        var start_x := _road_x(-250.0)
        car.position = Vector3(start_x, _terrain_height(start_x, -250.0) + 0.32, -250.0)
    add_child(car)
    car_visual = Node3D.new()
    car.add_child(car_visual)
    # Usa el modelo 3D del vehículo seleccionado; si falta, conserva el respaldo procedural.
    if _load_current_vehicle_model():
        last_safe_position = car.position
        last_safe_yaw = car.rotation.y
        return
    # Fallback procedural body if the external GLB is unavailable.
    var hull := SurfaceTool.new()
    hull.begin(Mesh.PRIMITIVE_TRIANGLES)
    var zs := [-2.24, -1.72, -0.72, 0.42, 1.42, 2.18]
    var widths := [0.72, 0.91, 0.94, 0.90, 0.83, 0.68]
    var lower_y := [0.48, 0.37, 0.34, 0.34, 0.38, 0.47]
    var upper_y := [0.88, 1.02, 0.94, 0.90, 0.84, 0.72]
    var lb: Array[Vector3] = []
    var rb: Array[Vector3] = []
    var lt: Array[Vector3] = []
    var rt: Array[Vector3] = []
    for i in range(zs.size()):
        lb.append(Vector3(-widths[i], lower_y[i], zs[i]))
        rb.append(Vector3(widths[i], lower_y[i], zs[i]))
        lt.append(Vector3(-widths[i] * 0.96, upper_y[i], zs[i]))
        rt.append(Vector3(widths[i] * 0.96, upper_y[i], zs[i]))
    var paint_color: Color = car_paints[car_paint_index]
    for i in range(zs.size() - 1):
        _add_surface_quad(hull, lb[i], lb[i + 1], lt[i + 1], lt[i], paint_color)
        _add_surface_quad(hull, rt[i], rt[i + 1], rb[i + 1], rb[i], paint_color)
        _add_surface_quad(hull, lt[i], lt[i + 1], rt[i + 1], rt[i], paint_color)
        _add_surface_quad(hull, lb[i], rb[i], rb[i + 1], lb[i + 1], Color(0.035, 0.04, 0.05))
    _add_surface_quad(hull, lb[0], lt[0], rt[0], rb[0], paint_color.darkened(0.12))
    _add_surface_quad(hull, lb[lb.size()-1], rb[rb.size()-1], rt[rt.size()-1], lt[lt.size()-1], paint_color)
    hull.generate_normals()
    car_body = MeshInstance3D.new()
    car_body.mesh = hull.commit()
    car_body.material_override = _paint_material(paint_color)
    car_visual.add_child(car_body)
    # Cabina trapezoidal con lunas inclinadas, pilares y techo integrado.
    var glass := SurfaceTool.new()
    glass.begin(Mesh.PRIMITIVE_TRIANGLES)
    var frame := SurfaceTool.new()
    frame.begin(Mesh.PRIMITIVE_TRIANGLES)
    var rear_low_l := Vector3(-0.74, 1.03, -1.48)
    var rear_low_r := Vector3(0.74, 1.03, -1.48)
    var front_low_l := Vector3(-0.76, 1.04, 1.16)
    var front_low_r := Vector3(0.76, 1.04, 1.16)
    var rear_high_l := Vector3(-0.59, 1.78, -0.70)
    var rear_high_r := Vector3(0.59, 1.78, -0.70)
    var front_high_l := Vector3(-0.60, 1.78, 0.48)
    var front_high_r := Vector3(0.60, 1.78, 0.48)
    _add_surface_quad(glass, rear_low_l, front_low_l, front_high_l, rear_high_l, Color(0.035, 0.07, 0.11))
    _add_surface_quad(glass, front_low_r, rear_low_r, rear_high_r, front_high_r, Color(0.035, 0.07, 0.11))
    _add_surface_quad(glass, front_low_l, front_low_r, front_high_r, front_high_l, Color(0.055, 0.105, 0.16))
    _add_surface_quad(glass, rear_low_r, rear_low_l, rear_high_l, rear_high_r, Color(0.04, 0.075, 0.12))
    _add_surface_quad(glass, rear_high_l, front_high_l, front_high_r, rear_high_r, paint_color.darkened(0.08))
    # Pilares de ventanilla y marcos discretos en vez de una caja sólida.
    _add_surface_quad(frame, rear_low_l, rear_high_l, rear_high_l + Vector3(0.08, 0.0, 0.0), rear_low_l + Vector3(0.08, 0.0, 0.0), Color(0.09, 0.105, 0.12))
    _add_surface_quad(frame, front_high_l, front_low_l, front_low_l + Vector3(0.07, 0.0, 0.0), front_high_l + Vector3(0.07, 0.0, 0.0), Color(0.09, 0.105, 0.12))
    _add_surface_quad(frame, rear_low_r, rear_low_r + Vector3(-0.08, 0.0, 0.0), rear_high_r + Vector3(-0.08, 0.0, 0.0), rear_high_r, Color(0.09, 0.105, 0.12))
    _add_surface_quad(frame, front_low_r, front_low_r + Vector3(-0.07, 0.0, 0.0), front_high_r + Vector3(-0.07, 0.0, 0.0), front_high_r, Color(0.09, 0.105, 0.12))
    glass.generate_normals()
    var glass_instance := MeshInstance3D.new()
    glass_instance.mesh = glass.commit()
    var glass_material := StandardMaterial3D.new()
    glass_material.vertex_color_use_as_albedo = true
    glass_material.roughness = 0.16
    glass_material.metallic = 0.35
    glass_instance.material_override = glass_material
    car_visual.add_child(glass_instance)
    frame.generate_normals()
    var frame_instance := MeshInstance3D.new()
    frame_instance.mesh = frame.commit()
    var frame_material := StandardMaterial3D.new()
    frame_material.vertex_color_use_as_albedo = true
    frame_material.metallic = 0.48
    frame_material.roughness = 0.28
    frame_instance.material_override = frame_material
    car_visual.add_child(frame_instance)
    # Alerón trasero, parachoques, difusor y detalles inferiores.
    _make_car_panel(car_visual, Vector3(1.48, 0.08, 0.20), Color(0.07, 0.075, 0.085), Vector3(0.0, 1.27, -2.02), 0.26, 0.42)
    _make_car_panel(car_visual, Vector3(1.62, 0.15, 0.18), Color(0.075, 0.085, 0.10), Vector3(0.0, 0.48, -2.13), 0.34, 0.55)
    _make_car_panel(car_visual, Vector3(1.58, 0.13, 0.17), Color(0.08, 0.085, 0.09), Vector3(0.0, 0.49, 2.08), 0.32, 0.55)
    _make_car_panel(car_visual, Vector3(1.26, 0.09, 0.28), Color(0.025, 0.028, 0.032), Vector3(0.0, 0.39, -1.78), 0.42, 0.2)
    for x_sign in [-1.0, 1.0]:
        _make_car_lens(car_visual, Vector3(x_sign * 0.57, 0.77, 2.12), Color(0.82, 0.92, 1.0), Vector3(0.34, 0.11, 0.12), true)
        _make_car_lens(car_visual, Vector3(x_sign * 0.63, 0.80, -2.08), Color(0.92, 0.045, 0.035), Vector3(0.30, 0.12, 0.09), true)
        _make_car_lens(car_visual, Vector3(x_sign * 0.96, 1.20, 0.48), paint_color.lightened(0.08), Vector3(0.17, 0.10, 0.28))
        _make_car_panel(car_visual, Vector3(0.10, 0.045, 0.25), Color(0.045, 0.05, 0.06), Vector3(x_sign * 0.93, 1.07, -0.22), 0.32, 0.38)
        _make_car_panel(car_visual, Vector3(0.045, 0.12, 0.26), Color(0.17, 0.17, 0.18), Vector3(x_sign * 0.90, 0.91, -0.12), 0.5, 0.65)
    # Matrícula y tubos de escape.
    _make_car_panel(car_visual, Vector3(0.52, 0.19, 0.025), Color(0.83, 0.84, 0.80), Vector3(0.0, 0.69, -2.245), 0.62, 0.04)
    for x_sign in [-1.0, 1.0]:
        var exhaust := MeshInstance3D.new()
        var exhaust_mesh := CylinderMesh.new()
        exhaust_mesh.top_radius = 0.105
        exhaust_mesh.bottom_radius = 0.12
        exhaust_mesh.height = 0.30
        exhaust_mesh.radial_segments = 16
        exhaust.mesh = exhaust_mesh
        exhaust.rotation.x = PI * 0.5
        exhaust.position = Vector3(x_sign * 0.48, 0.40, -2.18)
        var exhaust_material := StandardMaterial3D.new()
        exhaust_material.albedo_color = Color(0.18, 0.19, 0.20)
        exhaust_material.metallic = 0.85
        exhaust_material.roughness = 0.24
        exhaust.material_override = exhaust_material
        car_visual.add_child(exhaust)
    wheel_nodes.clear()
    for x_sign in [-1.0, 1.0]:
        for z_sign in [-1.0, 1.0]:
            var wheel_node := Node3D.new()
            wheel_node.position = Vector3(x_sign * 0.98, 0.46, z_sign * 1.42)
            wheel_node.rotation.z = PI * 0.5
            car_visual.add_child(wheel_node)
            var tyre := MeshInstance3D.new()
            var tyre_mesh := CylinderMesh.new()
            tyre_mesh.top_radius = 0.43
            tyre_mesh.bottom_radius = 0.43
            tyre_mesh.height = 0.34
            tyre_mesh.radial_segments = 32
            tyre.mesh = tyre_mesh
            var tyre_material := StandardMaterial3D.new()
            tyre_material.albedo_color = Color(0.018, 0.021, 0.025)
            tyre_material.roughness = 0.96
            tyre.material_override = tyre_material
            wheel_node.add_child(tyre)
            var rim := MeshInstance3D.new()
            var rim_mesh := CylinderMesh.new()
            rim_mesh.top_radius = 0.255
            rim_mesh.bottom_radius = 0.255
            rim_mesh.height = 0.355
            rim_mesh.radial_segments = 32
            rim.mesh = rim_mesh
            var rim_material := StandardMaterial3D.new()
            rim_material.albedo_color = Color(0.43, 0.47, 0.51)
            rim_material.metallic = 0.86
            rim_material.roughness = 0.22
            rim.material_override = rim_material
            wheel_node.add_child(rim)
            var hub := MeshInstance3D.new()
            var hub_mesh := CylinderMesh.new()
            hub_mesh.top_radius = 0.085
            hub_mesh.bottom_radius = 0.085
            hub_mesh.height = 0.37
            hub_mesh.radial_segments = 16
            hub.mesh = hub_mesh
            hub.material_override = rim_material
            wheel_node.add_child(hub)
            wheel_nodes.append(wheel_node)
    last_safe_position = car.position
    last_safe_yaw = car.rotation.y
func _build_camera() -> void:
    follow_camera = Camera3D.new()
    follow_camera.current = true
    follow_camera.fov = 63.0
    follow_camera.far = 12000.0
    follow_camera.position = car.position + Vector3(0.0, 5.0, -10.0)
    add_child(follow_camera)
    follow_camera.look_at(car.position + Vector3(0.0, 1.1, 8.0), Vector3.UP)
func _build_ui() -> void:
    var layer := CanvasLayer.new()
    layer.layer = 10
    add_child(layer)
    hud_root = Control.new()
    hud_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    layer.add_child(hud_root)
    status_label = Label.new()
    status_label.position = Vector2(26.0, 18.0)
    status_label.size = Vector2(540.0, 38.0)
    status_label.add_theme_font_size_override("font_size", 26)
    status_label.add_theme_color_override("font_color", Color.WHITE)
    hud_root.add_child(status_label)
    speed_label = Label.new()
    speed_label.anchor_left = 1.0
    speed_label.anchor_right = 1.0
    speed_label.anchor_top = 1.0
    speed_label.anchor_bottom = 1.0
    speed_label.offset_left = -192.0
    speed_label.offset_top = -111.0
    speed_label.offset_right = -48.0
    speed_label.offset_bottom = -71.0
    speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    speed_label.add_theme_font_size_override("font_size", 30)
    speed_label.add_theme_color_override("font_color", Color(0.97, 0.98, 1.0))
    speed_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
    speed_label.add_theme_constant_override("shadow_offset_x", 2)
    speed_label.add_theme_constant_override("shadow_offset_y", 2)
    hud_root.add_child(speed_label)
    var gauge := TextureRect.new()
    if ResourceLoader.exists("res://cantabria_gauge.png"):
        gauge.texture = load("res://cantabria_gauge.png")
    gauge.anchor_left = 1.0
    gauge.anchor_right = 1.0
    gauge.anchor_top = 1.0
    gauge.anchor_bottom = 1.0
    gauge.offset_left = -266.0
    gauge.offset_top = -266.0
    gauge.offset_right = -10.0
    gauge.offset_bottom = -10.0
    gauge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
    hud_root.add_child(gauge)
    speed_needle = TextureRect.new()
    if ResourceLoader.exists("res://cantabria_needle.png"):
        speed_needle.texture = load("res://cantabria_needle.png")
    speed_needle.anchor_left = 1.0
    speed_needle.anchor_right = 1.0
    speed_needle.anchor_top = 1.0
    speed_needle.anchor_bottom = 1.0
    speed_needle.offset_left = -266.0
    speed_needle.offset_top = -266.0
    speed_needle.offset_right = -10.0
    speed_needle.offset_bottom = -10.0
    speed_needle.pivot_offset = Vector2(128.0, 187.0)
    speed_needle.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    speed_needle.mouse_filter = Control.MOUSE_FILTER_IGNORE
    hud_root.add_child(speed_needle)
    rpm_label = Label.new()
    rpm_label.anchor_left = 1.0
    rpm_label.anchor_right = 1.0
    rpm_label.anchor_top = 1.0
    rpm_label.anchor_bottom = 1.0
    rpm_label.offset_left = -190.0
    rpm_label.offset_top = -77.0
    rpm_label.offset_right = -48.0
    rpm_label.offset_bottom = -55.0
    rpm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    rpm_label.add_theme_font_size_override("font_size", 12)
    rpm_label.add_theme_color_override("font_color", Color(0.68, 0.85, 0.91))
    hud_root.add_child(rpm_label)
    gear_label = Label.new()
    gear_label.anchor_left = 1.0
    gear_label.anchor_right = 1.0
    gear_label.anchor_top = 1.0
    gear_label.anchor_bottom = 1.0
    gear_label.offset_left = -145.0
    gear_label.offset_top = -45.0
    gear_label.offset_right = -94.0
    gear_label.offset_bottom = -24.0
    gear_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    gear_label.add_theme_font_size_override("font_size", 16)
    gear_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.22))
    hud_root.add_child(gear_label)
    hud_root.move_child(speed_label, hud_root.get_child_count() - 1)
    respawn_button = _make_button(hud_root, "REAPARECER", false, 26.0, 112.0, 210.0, 168.0)
    respawn_button.pressed.connect(_respawn_vehicle)
    minimap_root = TextureRect.new()
    if ResourceLoader.exists("res://cantabria_minimap.png"):
        minimap_root.texture = load("res://cantabria_minimap.png")
    minimap_root.position = Vector2(26.0, 184.0)
    minimap_root.size = Vector2(180.0, 180.0)
    minimap_root.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    minimap_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
    hud_root.add_child(minimap_root)
    minimap_marker = Label.new()
    minimap_marker.text = "▲"
    minimap_marker.add_theme_font_size_override("font_size", 25)
    minimap_marker.add_theme_color_override("font_color", Color(1.0, 0.90, 0.25))
    minimap_marker.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.06, 1.0))
    minimap_marker.add_theme_constant_override("outline_size", 4)
    minimap_marker.size = Vector2(28.0, 30.0)
    minimap_marker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    minimap_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
    hud_root.add_child(minimap_marker)
    sensor_button = _make_button(hud_root, "GIRO OFF", true, -206.0, 18.0, -94.0, 74.0)
    sensor_button.pressed.connect(_toggle_sensor)
    var calibrate := _make_button(hud_root, "CALIBRAR", true, -206.0, 82.0, -94.0, 136.0)
    calibrate.pressed.connect(_calibrate_sensor)
    pause_button = _make_button(hud_root, "Ⅱ", true, -82.0, 18.0, -18.0, 74.0)
    pause_button.pressed.connect(_pause_game)
    var left_button := _make_button(hud_root, "◀", false, 24.0, -126.0, 144.0, -22.0)
    left_button.button_down.connect(func(): left_pressed = true)
    left_button.button_up.connect(func(): left_pressed = false)
    var handbrake_button := _make_button(hud_root, "DRIFT", false, 24.0, -204.0, 144.0, -140.0)
    handbrake_button.button_down.connect(func(): handbrake_pressed = true)
    handbrake_button.button_up.connect(func(): handbrake_pressed = false)
    var right_button := _make_button(hud_root, "▶", false, 154.0, -126.0, 274.0, -22.0)
    right_button.button_down.connect(func(): right_pressed = true)
    right_button.button_up.connect(func(): right_pressed = false)
    var brake_button := _make_button(hud_root, "FRENO", true, -272.0, -126.0, -150.0, -22.0)
    brake_button.button_down.connect(func(): brake_pressed = true)
    brake_button.button_up.connect(func(): brake_pressed = false)
    var gas_button := _make_button(hud_root, "GAS", true, -142.0, -126.0, -20.0, -22.0)
    gas_button.button_down.connect(func(): accelerate_pressed = true)
    gas_button.button_up.connect(func(): accelerate_pressed = false)
    var credit := Label.new()
    credit.text = "© IGN-CNIG · Ortofoto PNOA · © OpenStreetMap contributors · SRTM"
    credit.position = Vector2(26.0, -20.0)
    credit.anchor_top = 1.0
    credit.anchor_bottom = 1.0
    credit.size = Vector2(700.0, 18.0)
    credit.add_theme_font_size_override("font_size", 10)
    credit.add_theme_color_override("font_color", Color(0.92, 0.94, 0.90, 0.85))
    hud_root.add_child(credit)
    _build_menu_overlay(layer)
    _show_main_menu()

func _build_menu_overlay(layer: CanvasLayer) -> void:
    menu_overlay = Control.new()
    menu_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    menu_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
    layer.add_child(menu_overlay)
    var shade := ColorRect.new()
    shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    shade.color = Color(0.015, 0.025, 0.04, 0.88)
    menu_overlay.add_child(shade)
    var panel := PanelContainer.new()
    panel.anchor_left = 0.5
    panel.anchor_right = 0.5
    panel.anchor_top = 0.5
    panel.anchor_bottom = 0.5
    panel.offset_left = -290.0
    panel.offset_right = 290.0
    panel.offset_top = -245.0
    panel.offset_bottom = 245.0
    var style := StyleBoxFlat.new()
    style.bg_color = Color(0.035, 0.075, 0.11, 0.97)
    style.border_color = Color(0.17, 0.68, 0.84, 0.9)
    style.set_border_width_all(2)
    style.set_corner_radius_all(18)
    style.set_content_margin_all(24)
    panel.add_theme_stylebox_override("panel", style)
    menu_overlay.add_child(panel)
    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 14)
    panel.add_child(column)
    menu_title = Label.new()
    menu_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    menu_title.add_theme_font_size_override("font_size", 32)
    menu_title.add_theme_color_override("font_color", Color(0.93, 0.97, 1.0))
    column.add_child(menu_title)
    menu_info = Label.new()
    menu_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    menu_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    menu_info.custom_minimum_size = Vector2(500.0, 54.0)
    menu_info.add_theme_font_size_override("font_size", 15)
    menu_info.add_theme_color_override("font_color", Color(0.73, 0.82, 0.88))
    column.add_child(menu_info)
    var separator := HSeparator.new()
    column.add_child(separator)
    var button_scroll := ScrollContainer.new()
    button_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    button_scroll.custom_minimum_size = Vector2(0.0, 245.0)
    button_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
    column.add_child(button_scroll)
    menu_buttons = VBoxContainer.new()
    menu_buttons.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    menu_buttons.add_theme_constant_override("separation", 10)
    button_scroll.add_child(menu_buttons)

func _clear_menu_buttons() -> void:
    for child in menu_buttons.get_children():
        child.queue_free()

func _add_menu_button(caption: String, callback: Callable) -> void:
    var button := Button.new()
    button.text = caption
    button.custom_minimum_size = Vector2(0.0, 58.0)
    button.add_theme_font_size_override("font_size", 21)
    button.focus_mode = Control.FOCUS_NONE
    var normal := StyleBoxFlat.new()
    normal.bg_color = Color(0.08, 0.26, 0.36)
    normal.border_color = Color(0.2, 0.64, 0.77)
    normal.set_border_width_all(1)
    normal.set_corner_radius_all(9)
    normal.content_margin_left = 12.0
    normal.content_margin_right = 12.0
    button.add_theme_stylebox_override("normal", normal)
    var hover := normal.duplicate() as StyleBoxFlat
    hover.bg_color = Color(0.11, 0.39, 0.50)
    button.add_theme_stylebox_override("hover", hover)
    button.pressed.connect(callback)
    menu_buttons.add_child(button)

func _show_main_menu() -> void:
    if menu_overlay == null:
        return
    game_paused = true
    menu_overlay.visible = true
    menu_title.text = "VITAVEHICLE · CANTABRIA"
    menu_info.text = "Conduce por Cantabria. " + str(current_vehicle.get("name", "Vehículo")) + " · Todos los coches disponibles gratis. Controles táctiles y sensor opcional."
    _clear_menu_buttons()
    _add_menu_button("JUGAR", Callable(self, "_start_game"))
    _add_menu_button("GARAJE", Callable(self, "_show_garage"))
    _add_menu_button("MUNDO / DESCARGAS", Callable(self, "_show_world_downloads"))
    _add_menu_button("AJUSTES", Callable(self, "_show_settings"))

func _show_world_downloads() -> void:
    menu_overlay.visible = true
    menu_title.text = "MUNDO · PAQUETES"
    var packages: Array = WorldPackages.get_packages()
    _clear_menu_buttons()
    if packages.is_empty():
        menu_info.text = "El catálogo de regiones todavía no está publicado. La beta usa el mapa base; aquí aparecerán los paquetes PNOA de Cantabria para descargar y conservar sin conexión."
        _add_menu_button("VOLVER", Callable(self, "_show_main_menu"))
        return

    var page_size := 4
    var first := world_package_page * page_size
    var last := mini(first + page_size, packages.size())
    var installed_count := WorldPackages.get_installed_package_count()
    var total_count := packages.size()
    menu_info.text = "Regiones instaladas: %d / %d · Ocupación: %s" % [
        installed_count,
        total_count,
        _format_world_bytes(WorldPackages.get_total_package_bytes())
    ]
    for i in range(first, last):
        var package: Dictionary = packages[i]
        var package_id := str(package.get("id", ""))
        var package_name := str(package.get("name", package_id))
        var size_text := _format_world_bytes(int(package.get("size_bytes", 0)))
        if WorldPackages.is_package_installed(package_id):
            _add_menu_button("✓ %s · INSTALADO" % package_name, Callable(self, "_show_world_downloads"))
        else:
            _add_menu_button("DESCARGAR %s · %s" % [package_name, size_text], Callable(self, "_download_world_package").bind(package_id))
    if first > 0:
        _add_menu_button("◀ REGIONES ANTERIORES", Callable(self, "_previous_world_page"))
    if last < packages.size():
        _add_menu_button("MÁS REGIONES ▶", Callable(self, "_next_world_page"))
    _add_menu_button("VOLVER", Callable(self, "_show_main_menu"))

func _next_world_page() -> void:
    world_package_page += 1
    _show_world_downloads()

func _previous_world_page() -> void:
    world_package_page = maxi(0, world_package_page - 1)
    _show_world_downloads()

func _download_world_package(package_id: String) -> void:
    var result := WorldPackages.download_package(package_id)
    if result == OK:
        menu_info.text = "Preparando descarga de %s..." % package_id
    else:
        menu_info.text = "No se pudo iniciar la descarga (código %d)." % result

func _on_map_package_progress(package_id: String, downloaded_bytes: int, total_bytes: int) -> void:
    if menu_title == null or menu_title.text != "MUNDO · PAQUETES":
        return
    var downloaded_text := _format_world_bytes(downloaded_bytes)
    if total_bytes > 0:
        menu_info.text = "Descargando %s · %s / %s" % [package_id, downloaded_text, _format_world_bytes(total_bytes)]
    else:
        menu_info.text = "Descargando %s · %s" % [package_id, downloaded_text]

func _on_map_packages_ready() -> void:
    if not use_geo_map:
        return
    _append_external_geo_orthophoto_tiles()
    _update_geo_orthophoto_streaming(true)

func _on_map_package_installed(package_id: String) -> void:
    if use_geo_map:
        _append_external_geo_orthophoto_tiles()
        _update_geo_orthophoto_streaming(true)
    if menu_title != null and menu_title.text == "MUNDO · PAQUETES":
        _show_world_downloads()
    else:
        print("Paquete de mundo instalado: ", package_id)

func _on_map_package_failed(package_id: String, message: String) -> void:
    if menu_info != null:
        menu_info.text = "Error al instalar %s: %s" % [package_id, message]
    push_warning(message)

func _format_world_bytes(byte_count: int) -> String:
    if byte_count >= 1073741824:
        return "%.2f GB" % (float(byte_count) / 1073741824.0)
    if byte_count >= 1048576:
        return "%.0f MB" % (float(byte_count) / 1048576.0)
    return "%.0f KB" % (float(byte_count) / 1024.0)

func _start_game() -> void:
    game_started = true
    game_paused = false
    menu_overlay.visible = false
    speed = 0.0
    steering = 0.0
    left_pressed = false
    right_pressed = false
    accelerate_pressed = false
    brake_pressed = false

func _respawn_vehicle() -> void:
    if car == null:
        return
    car.position = last_safe_position
    car.position.y = _terrain_height(car.position.x, car.position.z) + 0.32
    car.rotation.y = last_safe_yaw
    speed = 0.0
    lateral_speed = 0.0
    steering = 0.0
    yaw_rate = 0.0
    crash_timer = 0.0
    handbrake_pressed = false
    status_label.text = current_place + " · REAPARECIDO"
    speed_label.text = "0"
    if rpm_label != null:
        rpm_label.text = "RPM 0850"
    if gear_label != null:
        gear_label.text = "N"
    if speed_needle != null:
        speed_needle.rotation = deg_to_rad(-135.0)
    if follow_camera != null:
        var yaw := car.rotation.y
        follow_camera.position = car.position + Vector3(-sin(yaw) * 10.0, 5.0, -cos(yaw) * 10.0)
        follow_camera.look_at(car.position + Vector3(sin(yaw) * 8.0, 1.0, cos(yaw) * 8.0), Vector3.UP)
func _pause_game() -> void:
    if not game_started:
        return
    game_paused = true
    menu_overlay.visible = true
    menu_title.text = "PAUSA"
    menu_info.text = "Partida pausada · velocidad %d km/h" % int(speed * 3.6)
    _clear_menu_buttons()
    _add_menu_button("CONTINUAR", Callable(self, "_resume_game"))
    _add_menu_button("VOLVER AL MENÚ", Callable(self, "_back_to_menu"))
    _add_menu_button("AJUSTES", Callable(self, "_show_settings"))

func _resume_game() -> void:
    game_paused = false
    menu_overlay.visible = false

func _back_to_menu() -> void:
    game_started = false
    game_paused = true
    speed = 0.0
    steering = 0.0
    _show_main_menu()

func _show_garage() -> void:
    menu_overlay.visible = true
    menu_title.text = "GARAJE · TODOS GRATIS"
    _refresh_vehicle_garage()

func _refresh_vehicle_garage() -> void:
    if vehicle_catalog.is_empty():
        menu_info.text = "No se ha encontrado el catálogo de vehículos."
        _clear_menu_buttons()
        _add_menu_button("VOLVER", Callable(self, "_show_main_menu"))
        return
    var vehicle_name := str(current_vehicle.get("name", "Vehículo"))
    var category := str(current_vehicle.get("category", ""))
    var drive := str(current_vehicle.get("drive", "FWD"))
    menu_info.text = "%s\n%s · %s\n%d CV · %d Nm · %d kg\n0–100 km/h: %.1f s · Máxima: %d km/h\nGRATIS · Sin requisitos · Disponible desde el inicio" % [
        vehicle_name,
        category,
        drive,
        int(current_vehicle.get("horsepower", 150)),
        int(current_vehicle.get("torque_nm", 240)),
        int(current_vehicle.get("mass_kg", 1400)),
        float(current_vehicle.get("accel_0_100_s", 8.5)),
        int(current_vehicle.get("max_speed_kmh", 205))
    ]
    _clear_menu_buttons()
    _add_menu_button("◀ VEHÍCULO ANTERIOR", Callable(self, "_previous_vehicle"))
    _add_menu_button("SIGUIENTE VEHÍCULO ▶", Callable(self, "_next_vehicle"))
    _add_menu_button("VOLVER AL MENÚ", Callable(self, "_show_main_menu"))

func _next_vehicle() -> void:
    _set_active_vehicle(current_vehicle_index + 1)
    _refresh_vehicle_garage()

func _previous_vehicle() -> void:
    _set_active_vehicle(current_vehicle_index - 1)
    _refresh_vehicle_garage()

func _next_car_paint() -> void:
    car_paint_index = (car_paint_index + 1) % car_paints.size()
    if car_body != null:
        car_body.material_override = _paint_material(car_paints[car_paint_index])
    menu_info.text = "Color actualizado · %d/%d" % [car_paint_index + 1, car_paints.size()]

func _show_settings() -> void:
    menu_overlay.visible = true
    menu_title.text = "AJUSTES"
    menu_info.text = "Controles, sensor y calidad gráfica. En calidad ultra se activan sombras y antialiasing 4x."
    _clear_menu_buttons()
    _add_menu_button("GIRO DEL MÓVIL: " + ("ON" if tilt_enabled else "OFF"), Callable(self, "_toggle_sensor"))
    _add_menu_button("CALIBRAR SENSOR", Callable(self, "_calibrate_sensor"))
    _add_menu_button("GRÁFICOS: " + ("ULTRA" if graphics_ultra else "ALTO"), Callable(self, "_toggle_graphics"))
    _add_menu_button("VOLVER", Callable(self, "_show_main_menu"))

func _toggle_graphics() -> void:
    graphics_ultra = not graphics_ultra
    if sun_light != null:
        sun_light.shadow_enabled = true
        sun_light.light_energy = 1.35 if graphics_ultra else 1.0
    get_viewport().msaa_3d = Viewport.MSAA_4X if graphics_ultra else Viewport.MSAA_2X
    menu_info.text = "Calidad gráfica: " + ("ULTRA" if graphics_ultra else "ALTO")
    _show_settings()
func _make_button(root: Control, label_text: String, right_side: bool, left: float, top: float, right: float, bottom: float) -> Button:
    var button := Button.new()
    button.text = label_text
    button.anchor_left = 1.0 if right_side else 0.0
    button.anchor_right = 1.0 if right_side else 0.0
    button.anchor_top = 1.0 if top < 0.0 else 0.0
    button.anchor_bottom = 1.0 if top < 0.0 else 0.0
    button.offset_left = left
    button.offset_top = top
    button.offset_right = right
    button.offset_bottom = bottom
    button.add_theme_font_size_override("font_size", 27)
    button.modulate = Color(1.0, 1.0, 1.0, 0.97)
    button.focus_mode = Control.FOCUS_NONE
    button.custom_minimum_size = Vector2(0.0, 68.0)
    root.add_child(button)
    return button

func _toggle_sensor() -> void:
    tilt_enabled = not tilt_enabled
    if tilt_enabled:
        tilt_center = Input.get_accelerometer().x
    sensor_button.text = "GIRO ON" if tilt_enabled else "GIRO OFF"
    if menu_overlay != null and menu_overlay.visible and menu_title != null and menu_title.text == "AJUSTES":
        _show_settings()

func _calibrate_sensor() -> void:
    tilt_center = Input.get_accelerometer().x
    tilt_enabled = true
    if sensor_button != null:
        sensor_button.text = "GIRO ON"
    if menu_overlay != null and menu_overlay.visible and menu_title != null and menu_title.text == "AJUSTES":
        _show_settings()

func _read_tilt_steering() -> float:
    var raw_tilt := Input.get_accelerometer().x - tilt_center
    var dead_zone := 1.0
    var effective := maxf(absf(raw_tilt) - dead_zone, 0.0) / 4.5
    return -signf(raw_tilt) * clampf(effective, 0.0, 1.0)

func _current_area(z: float) -> String:
    if z < -182.0:
        return "Los Corrales de Buelna"
    if z < -108.0:
        return "Torrelavega"
    if z < -35.0:
        return "Polanco"
    if z < 48.0:
        return "Santander"
    if z < 128.0:
        return "Solares"
    if z < 202.0:
        return "Peña Cabarga"
    return "Cabárceno"

func _route_sample(distance: float) -> Dictionary:
    if route_points.size() < 2:
        return {"position": Vector2.ZERO, "direction": Vector2(0.0, 1.0)}
    while route_cursor < route_points.size() - 2 and float(route_distances[route_cursor + 1]) < distance:
        route_cursor += 1
    var d0 := float(route_distances[route_cursor])
    var d1 := float(route_distances[route_cursor + 1])
    var t := 0.0
    if d1 > d0:
        t = clampf((distance - d0) / (d1 - d0), 0.0, 1.0)
    var a := _route_point(route_cursor)
    var b := _route_point(route_cursor + 1)
    return {"position": a.lerp(b, t), "direction": (b - a).normalized()}

func _nearest_road_distance(position: Vector2) -> Dictionary:
    var best_distance := INF
    var best_width := 0.0
    var cell_size := 500.0
    var cell_x := int(floor(position.x / cell_size))
    var cell_z := int(floor(position.y / cell_size))
    for dx in range(-1, 2):
        for dz in range(-1, 2):
            var entries: Array = road_cells.get(Vector2i(cell_x + dx, cell_z + dz), [])
            for segment in entries:
                var a: Vector2 = segment["a"]
                var b: Vector2 = segment["b"]
                var ab := b - a
                var denominator := maxf(ab.length_squared(), 0.001)
                var t := clampf((position - a).dot(ab) / denominator, 0.0, 1.0)
                var nearest := a + ab * t
                var distance := position.distance_to(nearest)
                if distance < best_distance:
                    best_distance = distance
                    best_width = float(segment["width"])
    return {"distance": best_distance, "width": best_width}

func _collides_with_building(position: Vector3) -> bool:
    var cell_size := 5000.0
    var cell_x := int(floor(position.x / cell_size))
    var cell_z := int(floor(position.z / cell_size))
    for dx in range(-1, 2):
        for dz in range(-1, 2):
            var key := Vector2i(cell_x + dx, cell_z + dz)
            var entries: Array = collision_cells.get(key, [])
            for entry in entries:
                var center: Vector2 = entry["center"]
                var half: Vector2 = entry["half"]
                if absf(position.x - center.x) <= half.x + 0.95 and absf(position.z - center.y) <= half.y + 2.1:
                    return true
    return false

func _physics_process_geo(delta: float) -> void:
    if car == null or not game_started or game_paused:
        return
    crash_timer = maxf(crash_timer - delta, 0.0)
    var target_steer := 0.0
    if tilt_enabled:
        target_steer = _read_tilt_steering()
    if left_pressed or Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
        target_steer = -1.0
    if right_pressed or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
        target_steer = 1.0
    var steering_response := 3.8 if handbrake_pressed else 3.0
    steering = move_toward(steering, target_steer, delta * steering_response)
    var throttle := accelerate_pressed or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
    var brake := brake_pressed or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
    # Potencia, par, peso, relaciones de cambio, tracción y aerodinámica propios del coche.
    _update_vehicle_transmission(throttle, delta)
    if throttle:
        if speed < -0.4:
            speed = move_toward(speed, 0.0, _vehicle_brake_deceleration() * 1.25 * delta)
        else:
            speed = minf(speed + _vehicle_drive_acceleration(absf(speed)) * delta, _vehicle_max_speed_mps())
    else:
        speed = move_toward(speed, 0.0, _vehicle_road_drag_acceleration(absf(speed)) * delta)
    if brake:
        if speed > 0.0:
            speed = move_toward(speed, 0.0, _vehicle_brake_deceleration() * delta)
        else:
            speed = maxf(speed - 4.5 * delta, -_vehicle_reverse_speed_mps())
    if handbrake_pressed:
        speed = move_toward(speed, 0.0, 1.6 * delta)
    # Dirección y agarre dependen de la batalla, neumáticos y velocidad del vehículo.
    var speed_ratio := clampf(absf(speed) / _vehicle_max_speed_mps(), 0.0, 1.0)
    var max_steer_angle := lerpf(
        float(current_vehicle.get("steer_low_speed_rad", 0.55)),
        float(current_vehicle.get("steer_high_speed_rad", 0.13)),
        speed_ratio
    )
    var steering_angle := steering * max_steer_angle
    yaw_rate = (speed / maxf(2.1, float(current_vehicle.get("wheelbase_m", 2.65)))) * tan(steering_angle)
    car.rotation.y += yaw_rate * delta
    var forward := Vector3(sin(car.rotation.y), 0.0, cos(car.rotation.y))
    var right := Vector3(cos(car.rotation.y), 0.0, -sin(car.rotation.y))
    var tyre_grip := maxf(0.55, float(current_vehicle.get("grip", 0.92)))
    var lateral_grip := tyre_grip * 9.81 * (0.28 if handbrake_pressed else 1.0)
    lateral_speed = move_toward(lateral_speed, 0.0, lateral_grip * delta)
    if handbrake_pressed and absf(speed) > 5.0:
        lateral_speed += steering * absf(speed) * (0.16 + (1.18 - tyre_grip) * 0.05) * delta
    elif throttle and str(current_vehicle.get("drive", "FWD")) == "RWD" and absf(speed) > 12.0:
        lateral_speed += steering * absf(speed) * speed_ratio * 0.035 * delta
    var velocity := forward * speed + right * lateral_speed
    var next_position := car.position + velocity * delta
    next_position.y = _terrain_height(next_position.x, next_position.z) + 0.32
    if _collides_with_building(next_position):
        speed = -speed * 0.16
        lateral_speed *= -0.18
        crash_timer = 2.0
        status_label.text = "¡CHOQUE! · Pulsa REAPARECER"
        speed_label.text = "%d" % int(absf(speed) * 3.6)
        return
    car.position = next_position
    var road_info := _nearest_road_distance(Vector2(car.position.x, car.position.z))
    var road_distance := float(road_info["distance"])
    var road_width := float(road_info["width"])
    var road_limit := maxf(road_width * 0.5 + 5.0, 8.0)
    if road_distance > road_limit:
        speed = move_toward(speed, 0.0, delta * 10.0)
        lateral_speed = move_toward(lateral_speed, 0.0, delta * 8.0)
    elif road_distance > road_width * 0.5 + 1.3:
        speed = move_toward(speed, signf(speed) * minf(absf(speed), 13.0), delta * 2.4)
    else:
        last_safe_position = car.position
        last_safe_yaw = car.rotation.y
    current_place = _nearest_geo_place(car.position)
    if crash_timer > 0.0:
        status_label.text = "¡CHOQUE! · Pulsa REAPARECER"
    elif road_distance > road_limit:
        status_label.text = current_place + " · Fuera de carretera"
    elif handbrake_pressed and absf(lateral_speed) > 1.4:
        status_label.text = current_place + " · DERRAPE"
    else:
        status_label.text = current_place
    var speed_kmh := absf(speed) * 3.6
    speed_label.text = "%d" % int(speed_kmh)
    var rpm := int(_vehicle_current_rpm())
    if throttle:
        rpm = mini(int(current_vehicle.get("rpm_redline", 6500)) + 300, rpm + 120)
    if rpm_label != null:
        rpm_label.text = "RPM %04d" % rpm
    if gear_label != null:
        gear_label.text = "R" if speed < -0.4 else ("N" if absf(speed) < 0.5 else str(current_gear))
    if speed_needle != null:
        speed_needle.rotation = deg_to_rad(-135.0 + clampf(speed_kmh / maxf(100.0, float(current_vehicle.get("max_speed_kmh", 205.0))), 0.0, 1.0) * 270.0)
    if car_visual != null:
        car_visual.rotation.z = lerpf(car_visual.rotation.z, -steering * 0.045 * speed_ratio, delta * 4.0)
        car_visual.rotation.x = lerpf(car_visual.rotation.x, -clampf(speed / _vehicle_max_speed_mps(), -1.0, 1.0) * 0.018, delta * 2.5)
    for i in range(wheel_nodes.size()):
        var wheel_node := wheel_nodes[i]
        wheel_node.rotation.y = steering_angle if i % 2 == 1 else 0.0
        wheel_node.rotate_object_local(Vector3.RIGHT, speed * delta / 0.43)
func _physics_process(delta: float) -> void:
    if not game_started or game_paused:
        return
    if use_geo_map:
        _physics_process_geo(delta)
        return
    if car == null:
        return
    var target_steer := 0.0
    if tilt_enabled:
        target_steer = _read_tilt_steering()
    if left_pressed or Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
        target_steer = -1.0
    if right_pressed or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
        target_steer = 1.0
    steering = move_toward(steering, target_steer, delta * 4.5)
    var gas := accelerate_pressed or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
    var brake := brake_pressed or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
    if gas:
        speed = minf(speed + 13.0 * delta, MAX_SPEED)
    else:
        speed = maxf(speed - 2.8 * delta, 0.0)
    if brake:
        speed = maxf(speed - 22.0 * delta, 0.0)
    car.position.z += speed * delta
    car.position.x += steering * (2.5 + speed * 0.48) * delta
    car.position.x = clampf(car.position.x, -WORLD_LIMIT, WORLD_LIMIT)
    car.position.y = _terrain_height(car.position.x, car.position.z) + 0.65
    car.rotation.y = steering * 0.24
    if car.position.z > WORLD_LIMIT - 5.0:
        car.position.z = -250.0
        car.position.x = _road_x(-250.0)
        speed = 0.0
    current_place = _current_area(car.position.z)
    status_label.text = current_place
    speed_label.text = "%d km/h" % int(speed * 3.6)

func _process(delta: float) -> void:
    _update_geo_orthophoto_streaming(false)
    if minimap_marker != null and car != null and use_geo_map:
        var map_bounds: Array = geo_data.get("bounds", [])
        if map_bounds.size() >= 4:
            var u := clampf((car.position.x - float(map_bounds[0])) / maxf(float(map_bounds[2]) - float(map_bounds[0]), 1.0), 0.0, 1.0)
            var v := clampf((car.position.z - float(map_bounds[1])) / maxf(float(map_bounds[3]) - float(map_bounds[1]), 1.0), 0.0, 1.0)
            minimap_marker.position = Vector2(26.0 + 13.0 + u * 152.0 - 14.0, 184.0 + 13.0 + (1.0 - v) * 152.0 - 15.0)
            minimap_marker.rotation = car.rotation.y
    if follow_camera != null and car != null:
        var yaw := car.rotation.y
        var speed_factor := clampf(absf(speed) / _vehicle_max_speed_mps(), 0.0, 1.0) if use_geo_map else clampf(absf(speed) / MAX_SPEED, 0.0, 1.0)
        var camera_back := lerpf(9.5, 13.5, speed_factor)
        var camera_height := lerpf(4.9, 6.1, speed_factor)
        var desired := car.position + Vector3(-sin(yaw) * camera_back, camera_height, -cos(yaw) * camera_back)
        follow_camera.position = follow_camera.position.lerp(desired, clampf(delta * 3.6, 0.0, 1.0))
        follow_camera.fov = lerpf(follow_camera.fov, lerpf(63.0, 73.0, speed_factor), clampf(delta * 2.2, 0.0, 1.0))
        follow_camera.look_at(car.position + Vector3(sin(yaw) * 11.0, 1.0, cos(yaw) * 11.0), Vector3.UP)
func _material(color: Color) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = 0.92
    return material

func _make_box(parent: Node3D, size: Vector3, color: Color, at: Vector3) -> MeshInstance3D:
    var box := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = size
    box.mesh = mesh
    box.material_override = _material(color)
    box.position = at
    parent.add_child(box)
    return box
