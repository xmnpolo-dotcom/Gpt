extends Node3D

# VitaVehicle Cantabria: escena 3D basada en cartografía y elevación de datos abiertos.
const WORLD_LIMIT := 285.0
const ROAD_STEP := 8.0
const MAX_SPEED := 34.0

var car: Node3D
var follow_camera: Camera3D
var speed := 0.0
var steering := 0.0
var accelerate_pressed := false
var brake_pressed := false
var left_pressed := false
var right_pressed := false
var tilt_enabled := false
var tilt_center := 0.0
var status_label: Label
var speed_label: Label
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
var lane_offset := 0.0

func _ready() -> void:
    rng.seed = 4172026
    _load_geo_map()
    _build_environment()
    _build_terrain()
    _build_road()
    _build_villages()
    _build_trees()
    _build_car()
    _build_camera()
    _build_ui()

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
    var min_x := float(bounds[0])
    var min_z := float(bounds[1])
    var max_x := float(bounds[2])
    var max_z := float(bounds[3])
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    for z in range(height - 1):
        for x in range(width - 1):
            var x0 := lerpf(min_x, max_x, float(x) / float(width - 1))
            var x1 := lerpf(min_x, max_x, float(x + 1) / float(width - 1))
            var z0 := lerpf(min_z, max_z, float(z) / float(height - 1))
            var z1 := lerpf(min_z, max_z, float(z + 1) / float(height - 1))
            var p00 := Vector3(x0, _terrain_height(x0, z0), z0)
            var p01 := Vector3(x0, _terrain_height(x0, z1), z1)
            var p10 := Vector3(x1, _terrain_height(x1, z0), z0)
            var p11 := Vector3(x1, _terrain_height(x1, z1), z1)
            surface.set_color(_terrain_color(p00.y)); surface.add_vertex(p00)
            surface.set_color(_terrain_color(p01.y)); surface.add_vertex(p01)
            surface.set_color(_terrain_color(p10.y)); surface.add_vertex(p10)
            surface.set_color(_terrain_color(p10.y)); surface.add_vertex(p10)
            surface.set_color(_terrain_color(p01.y)); surface.add_vertex(p01)
            surface.set_color(_terrain_color(p11.y)); surface.add_vertex(p11)
    surface.generate_normals()
    var terrain := MeshInstance3D.new()
    terrain.mesh = surface.commit()
    var material := StandardMaterial3D.new()
    material.vertex_color_use_as_albedo = true
    material.cull_mode = BaseMaterial3D.CULL_DISABLED
    material.roughness = 1.0
    terrain.material_override = material
    add_child(terrain)

func _terrain_height(x: float, z: float) -> float:
    if use_geo_map:
        return _height_from_grid(x, z)
    return sin(x * 0.018) * 4.0 + sin(z * 0.013) * 7.0 + sin((x + z) * 0.009) * 9.0

func _road_x(z: float) -> float:
    return sin(z * 0.012) * 24.0 + sin(z * 0.035) * 6.0

func _build_environment() -> void:
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color(0.52, 0.72, 0.86)
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color(0.78, 0.82, 0.86)
    env.ambient_light_energy = 0.75
    var world_env := WorldEnvironment.new()
    world_env.environment = env
    add_child(world_env)
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-52.0, -32.0, 0.0)
    sun.light_energy = 1.15
    sun.shadow_enabled = true
    add_child(sun)

func _build_terrain() -> void:
    if use_geo_map:
        _build_geo_terrain()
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

func _build_road() -> void:
    if use_geo_map:
        _build_geo_roads()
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
            return 12.0
        "trunk", "trunk_link":
            return 10.0
        "primary", "primary_link":
            return 9.0
        "secondary", "secondary_link":
            return 7.5
        "tertiary", "tertiary_link":
            return 6.5
        "unclassified", "residential", "living_street":
            return 5.5
        _:
            return 4.5

func _build_geo_roads() -> void:
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    for road in geo_data.get("roads", []):
        var points: Array = road.get("points", [])
        if points.size() < 2:
            continue
        var kind := str(road.get("type", "residential"))
        var width := _road_width(kind)
        var color := Color(0.13, 0.14, 0.15)
        if kind in ["motorway", "motorway_link", "trunk", "trunk_link"]:
            color = Color(0.20, 0.19, 0.18)
        for i in range(points.size() - 1):
            var a := Vector2(float(points[i][0]), float(points[i][1]))
            var b := Vector2(float(points[i + 1][0]), float(points[i + 1][1]))
            var direction := b - a
            if direction.length() < 0.5:
                continue
            direction = direction.normalized()
            var side := Vector2(-direction.y, direction.x) * (width * 0.5)
            var al := a + side
            var ar := a - side
            var bl := b + side
            var br := b - side
            var v1 := Vector3(al.x, _terrain_height(al.x, al.y) + 0.35, al.y)
            var v2 := Vector3(ar.x, _terrain_height(ar.x, ar.y) + 0.35, ar.y)
            var v3 := Vector3(bl.x, _terrain_height(bl.x, bl.y) + 0.35, bl.y)
            var v4 := Vector3(br.x, _terrain_height(br.x, br.y) + 0.35, br.y)
            surface.set_color(color); surface.add_vertex(v1)
            surface.set_color(color); surface.add_vertex(v3)
            surface.set_color(color); surface.add_vertex(v2)
            surface.set_color(color); surface.add_vertex(v2)
            surface.set_color(color); surface.add_vertex(v3)
            surface.set_color(color); surface.add_vertex(v4)
    surface.generate_normals()
    var road_mesh := MeshInstance3D.new()
    road_mesh.mesh = surface.commit()
    var road_material := StandardMaterial3D.new()
    road_material.vertex_color_use_as_albedo = true
    road_material.cull_mode = BaseMaterial3D.CULL_DISABLED
    road_material.roughness = 0.96
    road_mesh.material_override = road_material
    add_child(road_mesh)

func _build_geo_villages() -> void:
    for place in geo_data.get("places", []):
        var pos: Array = place.get("position", [0.0, 0.0])
        var x := float(pos[0])
        var z := float(pos[1])
        _add_direction_sign(str(place.get("name", "Localidad")), Vector3(x, _terrain_height(x, z) + 3.0, z))
    var buildings: Array = geo_data.get("buildings", [])
    var count := mini(buildings.size(), 10000)
    if count <= 0:
        return
    var body_mm := MultiMesh.new()
    body_mm.transform_format = MultiMesh.TRANSFORM_3D
    body_mm.use_colors = true
    var cube := BoxMesh.new()
    cube.size = Vector3.ONE
    body_mm.mesh = cube
    body_mm.instance_count = count
    var roof_mm := MultiMesh.new()
    roof_mm.transform_format = MultiMesh.TRANSFORM_3D
    var roof_cube := BoxMesh.new()
    roof_cube.size = Vector3.ONE
    roof_mm.mesh = roof_cube
    roof_mm.instance_count = count
    for i in range(count):
        var building: Dictionary = buildings[i]
        var center: Array = building.get("center", [])
        var size: Array = building.get("size", [])
        if center.size() < 2 or size.size() < 2:
            body_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
            roof_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
            continue
        var x := float(center[0])
        var z := float(center[1])
        var sx := clampf(float(size[0]), 3.0, 80.0)
        var sz := clampf(float(size[1]), 3.0, 80.0)
        var building_height := clampf(float(building.get("height", 7.0)), 3.0, 45.0)
        var ground := _terrain_height(x, z)
        var transform := Transform3D(Basis.IDENTITY.scaled(Vector3(sx, building_height, sz)), Vector3(x, ground + building_height * 0.5, z))
        body_mm.set_instance_transform(i, transform)
        var kind := str(building.get("kind", "house"))
        var tint := Color(0.69, 0.64, 0.55)
        if kind in ["industrial", "warehouse", "commercial"]:
            tint = Color(0.68, 0.69, 0.67)
        elif kind in ["apartments", "hotel"]:
            tint = Color(0.73, 0.70, 0.62)
        body_mm.set_instance_color(i, tint)
        roof_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(sx + 0.15, 0.18, sz + 0.15)), Vector3(x, ground + building_height + 0.08, z)))
    var body_instance := MultiMeshInstance3D.new()
    body_instance.multimesh = body_mm
    var body_material := StandardMaterial3D.new()
    body_material.vertex_color_use_as_albedo = true
    body_material.roughness = 0.92
    body_instance.material_override = body_material
    add_child(body_instance)
    var roof_instance := MultiMeshInstance3D.new()
    roof_instance.multimesh = roof_mm
    roof_instance.material_override = _material(Color(0.34, 0.21, 0.16))
    add_child(roof_instance)

func _build_geo_trees() -> void:
    if route_points.size() < 2:
        return
    var positions: Array = []
    var variants: Array = []
    for i in range(0, route_points.size(), 18):
        if positions.size() >= 900:
            break
        var center := _route_point(i)
        for side in [-1.0, 1.0]:
            for j in range(3):
                if positions.size() >= 900:
                    break
                var x: float = center.x + rng.randf_range(24.0, 120.0) * float(side)
                var z: float = center.y + rng.randf_range(-100.0, 100.0)
                var ground := _terrain_height(x, z)
                if ground < 15.0:
                    continue
                positions.append(Vector3(x, ground, z))
                variants.append(j % 3)
    if positions.is_empty():
        return
    var trunk_mm := MultiMesh.new()
    trunk_mm.transform_format = MultiMesh.TRANSFORM_3D
    var trunk_mesh := CylinderMesh.new()
    trunk_mesh.top_radius = 0.22
    trunk_mesh.bottom_radius = 0.34
    trunk_mesh.height = 3.6
    trunk_mm.mesh = trunk_mesh
    trunk_mm.instance_count = positions.size()
    var crown_mm := MultiMesh.new()
    crown_mm.transform_format = MultiMesh.TRANSFORM_3D
    crown_mm.use_colors = true
    var crown_mesh := SphereMesh.new()
    crown_mesh.radius = 2.2
    crown_mesh.height = 4.4
    crown_mm.mesh = crown_mesh
    crown_mm.instance_count = positions.size()
    var greens := [Color(0.12, 0.30, 0.13), Color(0.16, 0.37, 0.17), Color(0.20, 0.34, 0.14)]
    for i in range(positions.size()):
        var at: Vector3 = positions[i]
        trunk_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, at + Vector3(0.0, 1.8, 0.0)))
        crown_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, at + Vector3(0.0, 4.0, 0.0)))
        crown_mm.set_instance_color(i, greens[int(variants[i])])
    var trunks := MultiMeshInstance3D.new()
    trunks.multimesh = trunk_mm
    trunks.material_override = _material(Color(0.29, 0.18, 0.10))
    add_child(trunks)
    var crowns := MultiMeshInstance3D.new()
    crowns.multimesh = crown_mm
    var crown_material := StandardMaterial3D.new()
    crown_material.vertex_color_use_as_albedo = true
    crown_material.roughness = 1.0
    crowns.material_override = crown_material
    add_child(crowns)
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
        _build_geo_villages()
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
        _build_geo_trees()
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

func _build_car() -> void:
    car = Node3D.new()
    if use_geo_map:
        var start: Array = geo_data.get("start", [0.0, 0.0])
        var sx := float(start[0])
        var sz := float(start[1])
        car.position = Vector3(sx, _terrain_height(sx, sz) + 0.65, sz)
    else:
        car.position = Vector3(_road_x(-250.0), _terrain_height(_road_x(-250.0), -250.0) + 0.65, -250.0)
    add_child(car)
    _make_box(car, Vector3(2.0, 0.65, 4.0), Color(0.08, 0.34, 0.72), Vector3(0.0, 0.85, 0.0))
    _make_box(car, Vector3(1.55, 0.85, 1.9), Color(0.10, 0.15, 0.20), Vector3(0.0, 1.55, -0.15))
    _make_box(car, Vector3(1.62, 0.12, 1.0), Color(0.12, 0.42, 0.78), Vector3(0.0, 1.22, 1.15))
    for x_sign in [-1.0, 1.0]:
        for z_sign in [-1.0, 1.0]:
            var wheel := MeshInstance3D.new()
            var wheel_mesh := CylinderMesh.new()
            wheel_mesh.top_radius = 0.42
            wheel_mesh.bottom_radius = 0.42
            wheel_mesh.height = 0.34
            wheel_mesh.radial_segments = 16
            wheel.mesh = wheel_mesh
            wheel.material_override = _material(Color(0.035, 0.035, 0.04))
            wheel.position = Vector3(x_sign * 1.0, 0.45, z_sign * 1.25)
            wheel.rotation.z = PI * 0.5
            car.add_child(wheel)

func _build_camera() -> void:
    follow_camera = Camera3D.new()
    follow_camera.current = true
    follow_camera.fov = 70.0
    follow_camera.far = 75000.0
    follow_camera.far = 75000.0
    follow_camera.position = car.position + Vector3(0.0, 7.5, -13.0)
    add_child(follow_camera)
    follow_camera.look_at(car.position + Vector3(0.0, 1.2, 5.0), Vector3.UP)

func _build_ui() -> void:
    var layer := CanvasLayer.new()
    add_child(layer)
    var root := Control.new()
    root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    layer.add_child(root)
    status_label = Label.new()
    status_label.position = Vector2(22.0, 18.0)
    status_label.size = Vector2(560.0, 44.0)
    status_label.add_theme_font_size_override("font_size", 25)
    status_label.add_theme_color_override("font_color", Color.WHITE)
    root.add_child(status_label)
    speed_label = Label.new()
    speed_label.position = Vector2(22.0, 54.0)
    speed_label.size = Vector2(320.0, 38.0)
    speed_label.add_theme_font_size_override("font_size", 21)
    speed_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.62))
    root.add_child(speed_label)
    sensor_button = _make_button(root, "Giro: OFF", true, -180.0, 20.0, -20.0, 78.0)
    sensor_button.pressed.connect(_toggle_sensor)
    var calibrate := _make_button(root, "Calibrar", true, -180.0, 88.0, -20.0, 146.0)
    calibrate.pressed.connect(_calibrate_sensor)
    var left_button := _make_button(root, "◀", false, 18.0, -112.0, 112.0, -18.0)
    left_button.button_down.connect(func(): left_pressed = true)
    left_button.button_up.connect(func(): left_pressed = false)
    var right_button := _make_button(root, "▶", false, 124.0, -112.0, 218.0, -18.0)
    right_button.button_down.connect(func(): right_pressed = true)
    right_button.button_up.connect(func(): right_pressed = false)
    var brake_button := _make_button(root, "FRENO", true, -222.0, -112.0, -124.0, -18.0)
    brake_button.button_down.connect(func(): brake_pressed = true)
    brake_button.button_up.connect(func(): brake_pressed = false)
    var gas_button := _make_button(root, "GAS", true, -116.0, -112.0, -18.0, -18.0)
    gas_button.button_down.connect(func(): accelerate_pressed = true)
    gas_button.button_up.connect(func(): accelerate_pressed = false)
    var hint := Label.new()
    hint.text = "Giro desactivado al iniciar · calibra el móvil o usa ◀ ▶"
    hint.position = Vector2(22.0, 94.0)
    hint.size = Vector2(520.0, 30.0)
    hint.add_theme_font_size_override("font_size", 15)
    hint.add_theme_color_override("font_color", Color(0.92, 0.95, 0.98))
    root.add_child(hint)
    var credit := Label.new()
    credit.text = "Mapa: © OpenStreetMap contributors · Relieve: SRTM 1-arc-second / Tilezen AWS"
    credit.position = Vector2(22.0, 122.0)
    credit.size = Vector2(760.0, 22.0)
    credit.add_theme_font_size_override("font_size", 11)
    credit.add_theme_color_override("font_color", Color(0.9, 0.94, 0.9))
    root.add_child(credit)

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
    button.add_theme_font_size_override("font_size", 20)
    button.modulate = Color(1.0, 1.0, 1.0, 0.93)
    button.focus_mode = Control.FOCUS_NONE
    root.add_child(button)
    return button

func _toggle_sensor() -> void:
    tilt_enabled = not tilt_enabled
    if tilt_enabled:
        tilt_center = Input.get_accelerometer().x
    sensor_button.text = "Giro: ON" if tilt_enabled else "Giro: OFF"

func _calibrate_sensor() -> void:
    tilt_center = Input.get_accelerometer().x
    tilt_enabled = true
    if sensor_button != null:
        sensor_button.text = "Giro: ON"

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

func _physics_process_geo(delta: float) -> void:
    if car == null or route_points.size() < 2:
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
        speed = minf(speed + 10.0 * delta, MAX_SPEED)
    else:
        speed = maxf(speed - 2.8 * delta, 0.0)
    if brake:
        speed = maxf(speed - 22.0 * delta, 0.0)
    route_progress += speed * delta
    if route_progress >= route_length:
        route_progress = 0.0
        route_cursor = 0
    var sample := _route_sample(route_progress)
    var center: Vector2 = sample["position"]
    var direction: Vector2 = sample["direction"]
    var lateral := Vector2(-direction.y, direction.x)
    lane_offset = move_toward(lane_offset, -steering * 2.5, delta * 3.0)
    var x := center.x + lateral.x * lane_offset
    var z := center.y + lateral.y * lane_offset
    car.position = Vector3(x, _terrain_height(x, z) + 0.65, z)
    car.rotation.y = atan2(direction.x, direction.y) + steering * 0.04
    current_place = _nearest_geo_place(car.position)
    status_label.text = current_place
    speed_label.text = "%d km/h" % int(speed * 3.6)

func _physics_process(delta: float) -> void:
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
    if follow_camera != null and car != null:
        var yaw := car.rotation.y
        var desired := car.position + Vector3(-sin(yaw) * 13.0, 7.5, -cos(yaw) * 13.0)
        follow_camera.position = follow_camera.position.lerp(desired, clampf(delta * 4.0, 0.0, 1.0))
        follow_camera.look_at(car.position + Vector3(sin(yaw) * 18.0, 1.2, cos(yaw) * 18.0), Vector3.UP)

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
