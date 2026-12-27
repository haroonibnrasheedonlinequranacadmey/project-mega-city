extends Node3D

const PLAYER_SCENE = preload("res://scenes/player.tscn")
const BOT_SCRIPT = preload("res://scripts/bot.gd")
const STATIC_LANDMARK_SCENE = preload("res://scenes/downtown_landmark.tscn")
var traffic: Array[Dictionary] = []
var police_car: Node3D
var player: CharacterBody3D
var web_camera: Camera3D
var clock := 0.0
var safe_radius := 78.0
var safe_zone_clock := 0.0
var zone_damage_clock := 0.0
var safe_zone_ring: MeshInstance3D
var match_finished := false
var match_started := false
var startup_landmark_mesh: MeshInstance3D
var static_render_landmark: MeshInstance3D
var server_probe_mesh: BoxMesh
var server_probe_material: StandardMaterial3D
var server_probe_instance: RID

func _create_web_root_camera() -> void:
    if not OS.has_feature("web") or not is_instance_valid(player):
        return
    var player_camera := player.get_node_or_null("CameraPivot/Camera3D") as Camera3D
    if player_camera == null:
        return
    player_camera.current = false
    web_camera = Camera3D.new()
    web_camera.name = "WebRootGameplayCamera"
    web_camera.fov = player_camera.fov
    web_camera.near = 0.05
    web_camera.far = 500.0
    web_camera.cull_mask = 1
    add_child(web_camera)
    web_camera.global_transform = player_camera.global_transform
    web_camera.make_current()

func _sync_web_root_camera() -> void:
    if not OS.has_feature("web") or not is_instance_valid(web_camera) or not is_instance_valid(player):
        return
    var player_camera := player.get_node_or_null("CameraPivot/Camera3D") as Camera3D
    if player_camera:
        web_camera.global_transform = player_camera.global_transform
    if not web_camera.current:
        web_camera.make_current()

func _ready() -> void:
    # Keep 3D enabled on the root viewport. Some web startup configurations
    # may otherwise show only the 2D HUD and the viewport clear color.
    get_viewport().disable_3d = false
    # Stage startup across rendered frames so the browser does not stall on
    # one large scene-construction burst (especially integrated GPUs).
    player = PLAYER_SCENE.instantiate()
    player.position = Vector3(0, 0.15, 8)
    add_child(player)
    await get_tree().process_frame
    _create_web_root_camera()

    _make_environment()
    _make_city()
    _make_startup_landmark()
    _make_web_render_proof()
    _make_server_render_probe()
    await get_tree().process_frame

    _make_city_detail()
    _make_enterable_building()
    await get_tree().process_frame

    _make_traffic()
    _make_police()
    _make_drivable_vehicles()
    _spawn_bots()
    _spawn_loot()
    _create_safe_zone()
    # Do not evaluate victory until the first set of enemies has spawned.
    match_started = true

    # Reassert the gameplay camera after the world is fully assembled.
    var gameplay_camera := player.get_node_or_null("CameraPivot/Camera3D") as Camera3D
    if OS.has_feature("web") and is_instance_valid(web_camera):
        _sync_web_root_camera()
        web_camera.make_current()
    elif gameplay_camera:
        gameplay_camera.make_current()
    await get_tree().process_frame
    var active_camera := get_viewport().get_camera_3d()
    var viewport_world := get_viewport().world_3d
    var node_world := get_world_3d()
    var camera_world := gameplay_camera.get_world_3d() if gameplay_camera else null
    var landmark_instance_rid := startup_landmark_mesh.get_instance() if is_instance_valid(startup_landmark_mesh) else RID()
    var landmark_mesh_rid := startup_landmark_mesh.mesh.get_rid() if is_instance_valid(startup_landmark_mesh) and startup_landmark_mesh.mesh else RID()
    await get_tree().process_frame
    await get_tree().process_frame
    var viewport_rid := get_viewport().get_viewport_rid()
    var visible_objects := RenderingServer.viewport_get_render_info(
        viewport_rid,
        RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,
        RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME
    )
    var visible_primitives := RenderingServer.viewport_get_render_info(
        viewport_rid,
        RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,
        RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME
    )
    var visible_draw_calls := RenderingServer.viewport_get_render_info(
        viewport_rid,
        RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,
        RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME
    )
    var scene_cull_ids := RenderingServer.instances_cull_aabb(
        AABB(Vector3(-100, -5, -100), Vector3(200, 60, 200)),
        get_world_3d().scenario
    )
    var frustum_cull_ids := RenderingServer.instances_cull_convex(
        gameplay_camera.get_frustum(),
        get_world_3d().scenario
    ) if gameplay_camera else PackedInt64Array()
    var server_probe_position_in_frustum := gameplay_camera.is_position_in_frustum(Vector3(0, 4, -8)) if gameplay_camera else false
    var mesh_nodes := get_tree().get_nodes_in_group("visible_city_mesh")
    print("MEGA_CITY_WORLD_READY | player_valid=", is_instance_valid(player),
        " | enemies=", get_tree().get_nodes_in_group("enemies").size(),
        " | camera_found=", gameplay_camera != null,
        " | camera_current=", active_camera == gameplay_camera,
        " | web_root_camera_exists=", is_instance_valid(web_camera),
        " | web_root_camera_current=", web_camera.current if is_instance_valid(web_camera) else false,
        " | active_is_web_root_camera=", active_camera == web_camera,
        " | web_root_camera_position=", web_camera.global_position if is_instance_valid(web_camera) else Vector3.ZERO,
        " | web_root_camera_forward=", (-web_camera.global_transform.basis.z).normalized() if is_instance_valid(web_camera) else Vector3.ZERO,
        " | web_root_camera_frustum_landmark=", web_camera.is_position_in_frustum(static_render_landmark.global_position) if is_instance_valid(web_camera) and is_instance_valid(static_render_landmark) else false,
        " | camera_position=", gameplay_camera.global_position if gameplay_camera else Vector3.ZERO,
        " | camera_local_position=", gameplay_camera.position if gameplay_camera else Vector3.ZERO,
        " | camera_forward=", (-gameplay_camera.global_transform.basis.z).normalized() if gameplay_camera else Vector3.ZERO,
        " | camera_cull_mask=", gameplay_camera.cull_mask if gameplay_camera else 0,
        " | landmark_position=", startup_landmark_mesh.global_position if is_instance_valid(startup_landmark_mesh) else Vector3.ZERO,
        " | landmark_visible=", startup_landmark_mesh.is_visible_in_tree() if is_instance_valid(startup_landmark_mesh) else false,
        " | landmark_in_frustum=", gameplay_camera.is_position_in_frustum(startup_landmark_mesh.global_position) if gameplay_camera and is_instance_valid(startup_landmark_mesh) else false,
        " | landmark_mesh_valid=", startup_landmark_mesh.mesh != null if is_instance_valid(startup_landmark_mesh) else false,
        " | dynamic_surface_count=", startup_landmark_mesh.mesh.get_surface_count() if is_instance_valid(startup_landmark_mesh) and startup_landmark_mesh.mesh else -1,
        " | dynamic_mesh_aabb=", startup_landmark_mesh.get_aabb() if is_instance_valid(startup_landmark_mesh) else AABB(),
        " | dynamic_layers=", startup_landmark_mesh.layers if is_instance_valid(startup_landmark_mesh) else 0,
        " | static_landmark_visible=", static_render_landmark.is_visible_in_tree() if is_instance_valid(static_render_landmark) else false,
        " | static_landmark_in_frustum=", gameplay_camera.is_position_in_frustum(static_render_landmark.global_position) if gameplay_camera and is_instance_valid(static_render_landmark) else false,
        " | static_surface_count=", static_render_landmark.mesh.get_surface_count() if is_instance_valid(static_render_landmark) and static_render_landmark.mesh else -1,
        " | static_mesh_aabb=", static_render_landmark.get_aabb() if is_instance_valid(static_render_landmark) else AABB(),
        " | static_layers=", static_render_landmark.layers if is_instance_valid(static_render_landmark) else 0,
        " | renderer=", ProjectSettings.get_setting("rendering/renderer/rendering_method.web", "gl_compatibility"),
        " | rendered_objects=", visible_objects,
        " | rendered_primitives=", visible_primitives,
        " | rendered_draw_calls=", visible_draw_calls,
        " | scenario_cull_instances=", scene_cull_ids.size(),
        " | camera_frustum_cull_instances=", frustum_cull_ids.size(),
        " | server_probe_in_frustum=", server_probe_position_in_frustum,
        " | viewport_world_valid=", viewport_world != null,
        " | viewport_world_matches_root=", viewport_world == node_world,
        " | camera_world_matches_root=", camera_world == node_world,
        " | scenario_valid=", node_world.scenario.is_valid() if node_world else false,
        " | landmark_instance_valid=", landmark_instance_rid.is_valid(),
        " | landmark_mesh_rid_valid=", landmark_mesh_rid.is_valid(),
        " | server_probe_instance_valid=", server_probe_instance.is_valid(),
        " | server_probe_mesh_valid=", server_probe_mesh != null and server_probe_mesh.get_rid().is_valid(),
        " | server_probe_material_valid=", server_probe_material != null and server_probe_material.get_rid().is_valid(),
        " | city_meshes=", mesh_nodes.size(),
        " | player_position=", player.global_position if is_instance_valid(player) else Vector3.ZERO)

func _process(delta: float) -> void:
    _sync_web_root_camera()
    clock += delta
    _update_safe_zone(delta)
    _collect_loot()
    if is_instance_valid(player) and player.has_method("set_match_info"):
        player.set_match_info(get_tree().get_nodes_in_group("enemies").size())
    if match_started and not match_finished and is_instance_valid(player) and get_tree().get_nodes_in_group("enemies").is_empty():
        match_finished = true
        if player.has_method("show_match_result"):
            player.show_match_result("VICTORY  •  ALL 8 HOSTILES ELIMINATED")
    for item in traffic:
        var vehicle: Node3D = item.node
        vehicle.position.x += float(item.speed) * delta
        if vehicle.position.x > 82.0:
            vehicle.position.x = -82.0
        if vehicle.position.x < -82.0:
            vehicle.position.x = 82.0
        vehicle.rotation.y = float(item.heading)
        _spin_wheels(vehicle, delta, abs(float(item.speed)))
    if is_instance_valid(police_car) and is_instance_valid(player):
        var distance := police_car.global_position.distance_to(player.global_position)
        if distance < 32.0:
            var target := player.global_position
            target.y = police_car.global_position.y
            var direction := (target - police_car.global_position).normalized()
            police_car.look_at(target, Vector3.UP)
            police_car.global_position += direction * min(10.0, 3.0 + (32.0-distance)*0.28) * delta
        else:
            police_car.position.x = 52.0 + sin(clock * 0.25) * 7.0
            police_car.position.z = -43.0
            police_car.rotation.y = PI / 2.0

func _make_environment() -> void:
    var env := WorldEnvironment.new()
    var e := Environment.new()
    e.background_mode = Environment.BG_SKY
    e.sky = Sky.new()
    var sky_mat := ProceduralSkyMaterial.new()
    sky_mat.sky_top_color = Color(0.10, 0.22, 0.38)
    sky_mat.sky_horizon_color = Color(0.70, 0.78, 0.83)
    sky_mat.ground_bottom_color = Color(0.12, 0.15, 0.13)
    sky_mat.ground_horizon_color = Color(0.48, 0.52, 0.48)
    e.sky.sky_material = sky_mat
    e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    e.ambient_light_energy = 0.8
    e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    e.tonemap_exposure = 1.05
    e.ssr_enabled = false
    # SSAO is expensive on Intel UHD and unnecessary for the playable prototype.
    e.ssao_enabled = false
    e.ssr_enabled = false
    env.environment = e
    add_child(env)
    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-48, -32, 0)
    sun.light_energy = 1.25
    # Disable real-time shadows for stable WebGL performance on low-end laptops.
    sun.shadow_enabled = false
    sun.directional_shadow_max_distance = 90.0
    add_child(sun)

func _mat(color: Color, roughness := 0.85, metallic := 0.0) -> StandardMaterial3D:
    var m := StandardMaterial3D.new()
    m.albedo_color = color
    m.roughness = roughness
    m.metallic = metallic
    return m

func _mesh_box(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
    var mi := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = size
    mi.mesh = mesh
    mi.material_override = material
    mi.position = pos
    mi.add_to_group("visible_city_mesh")
    parent.add_child(mi)
    return mi

func _box(parent: Node3D, size: Vector3, pos: Vector3, material: Material, collision := true) -> void:
    if collision:
        var body := StaticBody3D.new()
        _mesh_box(body, size, Vector3.ZERO, material)
        var shape := CollisionShape3D.new()
        var box_shape := BoxShape3D.new()
        box_shape.size = size
        shape.shape = box_shape
        body.add_child(shape)
        body.position = pos
        parent.add_child(body)
    else:
        _mesh_box(parent, size, pos, material)

func _make_city() -> void:
    var ground := _mat(Color(0.19, 0.25, 0.19))
    var asphalt := _mat(Color(0.075, 0.085, 0.095), 0.98)
    var curb := _mat(Color(0.42, 0.43, 0.40))
    var concrete := _mat(Color(0.56, 0.55, 0.50))
    var lane := _mat(Color(0.92, 0.82, 0.50), 0.65)
    var white := _mat(Color(0.86, 0.87, 0.82), 0.65)
    _box(self, Vector3(190, 1, 190), Vector3(0, -0.58, 0), ground)
    _box(self, Vector3(18, 0.14, 180), Vector3(0, 0.02, 0), asphalt, false)
    _box(self, Vector3(180, 0.14, 18), Vector3(0, 0.025, 0), asphalt, false)
    for side in [-1, 1]:
        _box(self, Vector3(2.4, 0.22, 180), Vector3(side*10.2, 0.08, 0), curb, false)
        _box(self, Vector3(180, 0.22, 2.4), Vector3(0, 0.08, side*10.2), curb, false)
        _box(self, Vector3(1.0, 0.08, 180), Vector3(side*11.9, 0.02, 0), concrete, false)
        _box(self, Vector3(180, 0.08, 1.0), Vector3(0, 0.02, side*11.9), concrete, false)
    for z in range(-82, 83, 12):
        _box(self, Vector3(0.18, 0.025, 5.2), Vector3(0, 0.105, z), lane, false)
    for x in range(-82, 83, 12):
        _box(self, Vector3(5.2, 0.025, 0.18), Vector3(x, 0.11, 0), lane, false)
    for side in [-1, 1]:
        for i in range(5):
            _box(self, Vector3(0.13, 0.025, 1.0), Vector3(side*4.5, 0.12, -2.4+i*1.2), white, false)
            _box(self, Vector3(1.0, 0.025, 0.13), Vector3(-2.4+i*1.2, 0.12, side*4.5), white, false)
    var rng := RandomNumberGenerator.new()
    rng.seed = 20261227
    var facades = [
        _mat(Color(0.62,0.53,0.43)), _mat(Color(0.48,0.55,0.57)),
        _mat(Color(0.69,0.65,0.55)), _mat(Color(0.48,0.43,0.39)),
        _mat(Color(0.72,0.69,0.60)), _mat(Color(0.40,0.48,0.48))
    ]
    var glass := _mat(Color(0.055,0.13,0.19), 0.18, 0.45)
    var trim := _mat(Color(0.20,0.22,0.22), 0.6, 0.15)
    for sx in [-1, 1]:
        for sz in [-1, 1]:
            for i in range(3):
                for j in range(3):
                    var bx: float = float(sx) * (22.0 + float(i) * 18.0)
                    var bz: float = float(sz) * (22.0 + float(j) * 18.0)
                    var h := rng.randf_range(9.0, 23.0)
                    var w := rng.randf_range(10.0, 14.0)
                    var d := rng.randf_range(10.0, 14.0)
                    var building := StaticBody3D.new()
                    _mesh_box(building, Vector3(w,h,d), Vector3(0,h/2.0,0), facades[rng.randi_range(0,facades.size()-1)])
                    var collision := CollisionShape3D.new()
                    var shape := BoxShape3D.new()
                    shape.size = Vector3(w,h,d)
                    collision.shape = shape
                    collision.position.y = h/2.0
                    building.add_child(collision)
                    building.position = Vector3(bx,0,bz)
                    add_child(building)
                    # One grouped glass facade and two structural bands replace dozens
                    # of per-window MeshInstances. This keeps the WebGL scene under
                    # the practical instance budget while preserving a city skyline.
                    _mesh_box(building, Vector3(w*0.70,h*0.72,0.10),
                        Vector3(0,h*0.53,d/2.0+0.055), glass)
                    _mesh_box(building, Vector3(w*0.76,0.16,0.14),
                        Vector3(0,h*0.19,d/2.0+0.08), trim)
                    _mesh_box(building, Vector3(w+0.35,0.22,d+0.35),
                        Vector3(0,h+0.11,0), trim)
                    _mesh_box(building, Vector3(2.8,2.5,0.14),
                        Vector3(0,1.35,d/2.0+0.08), glass)
                    _mesh_box(building, Vector3(3.1,0.18,0.25),
                        Vector3(0,2.7,d/2.0+0.1), lane)
    _make_street_furniture()
    _make_trees()


func _make_startup_landmark() -> void:
    # This scene-backed mesh independently checks whether the Web renderer
    # draws pre-imported mesh resources as well as runtime-created city meshes.
    static_render_landmark = STATIC_LANDMARK_SCENE.instantiate() as MeshInstance3D
    add_child(static_render_landmark)
    # Visible downtown landmark beside the central avenue. It gives the
    # player a clear near-field reference from the initial spawn camera.
    var concrete := _mat(Color(0.43, 0.48, 0.51), 0.82)
    var glass := _mat(Color(0.045, 0.20, 0.29), 0.22, 0.38)
    var trim := _mat(Color(0.12, 0.17, 0.20), 0.62, 0.25)
    var sign_material := StandardMaterial3D.new()
    sign_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    sign_material.albedo_color = Color(1.0, 0.30, 0.055)
    sign_material.emission_enabled = true
    sign_material.emission = Color(0.7, 0.12, 0.015)

    var landmark := StaticBody3D.new()
    landmark.name = "Downtown_Transit_Tower"
    landmark.position = Vector3(-7.5, 0.0, -30.0)
    add_child(landmark)

    _mesh_box(landmark, Vector3(13.0, 18.0, 9.0), Vector3(0, 9.0, 0), concrete)
    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = Vector3(13.0, 18.0, 9.0)
    collision.shape = shape
    collision.position.y = 9.0
    landmark.add_child(collision)

    # A single broad glass facade plus a few simple structural bands.
    # Avoid per-window mesh nodes in the Web build.
    _mesh_box(landmark, Vector3(9.0, 13.0, 0.10),
        Vector3(0, 9.6, 4.56), glass)
    _mesh_box(landmark, Vector3(13.8, 0.55, 9.8),
        Vector3(0, 18.25, 0), trim)
    _mesh_box(landmark, Vector3(13.4, 0.16, 9.3),
        Vector3(0, 3.5, 0), trim)
    startup_landmark_mesh = _mesh_box(landmark, Vector3(3.2, 2.0, 0.18),
        Vector3(0, 15.8, 4.63), sign_material)

    # A lower annex frames the sidewalk without closing the avenue.
    _box(self, Vector3(7.0, 7.0, 8.0),
        Vector3(10.5, 3.5, -25.0), _mat(Color(0.55, 0.42, 0.30)), true)

func _make_web_render_proof() -> void:
    if not OS.has_feature("web"):
        return
    # Large, unshaded, root-level box placed close to the spawn camera.
    # This isolates scene visibility from the distant downtown placement.
    var proof := MeshInstance3D.new()
    proof.name = "Web_NearField_Render_Proof"
    var box := BoxMesh.new()
    box.size = Vector3(6.0, 5.0, 2.0)
    proof.mesh = box
    var material := StandardMaterial3D.new()
    material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    material.albedo_color = Color(1.0, 0.12, 0.015, 1.0)
    material.emission_enabled = true
    material.emission = Color(0.8, 0.035, 0.0, 1.0)
    proof.material_override = material
    proof.position = Vector3(-4.0, 1.8, -1.0)
    proof.layers = 1
    add_child(proof)

func _make_server_render_probe() -> void:
    # Diagnostic: bypass MeshInstance3D's scene-tree registration and attach
    # one very visible mesh directly to the RenderingServer's active scenario.
    # If this renders while ordinary nodes do not, the problem is node/scenario
    # registration; if it does not, the problem is in viewport rendering.
    server_probe_mesh = BoxMesh.new()
    server_probe_mesh.size = Vector3(7.0, 7.0, 1.6)

    server_probe_material = StandardMaterial3D.new()
    server_probe_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    server_probe_material.albedo_color = Color(0.0, 1.0, 0.2, 1.0)
    server_probe_material.emission_enabled = true
    server_probe_material.emission = Color(0.0, 0.75, 0.12, 1.0)

    server_probe_instance = RenderingServer.instance_create()
    RenderingServer.instance_set_base(server_probe_instance, server_probe_mesh.get_rid())
    RenderingServer.instance_set_scenario(server_probe_instance, get_world_3d().scenario)
    RenderingServer.instance_set_transform(
        server_probe_instance,
        Transform3D(Basis.IDENTITY, Vector3(0.0, 4.0, -8.0))
    )
    RenderingServer.instance_set_layer_mask(server_probe_instance, 1)
    RenderingServer.instance_set_surface_override_material(
        server_probe_instance,
        0,
        server_probe_material.get_rid()
    )
    RenderingServer.instance_set_visible(server_probe_instance, true)

func _make_city_detail() -> void:
    # Three-dimensional combat cover, rooftop machinery and street-level props.
    var concrete := _mat(Color(0.34,0.37,0.38),0.92)
    var crate_mat := _mat(Color(0.36,0.23,0.12),0.88)
    var metal := _mat(Color(0.18,0.21,0.23),0.48,0.42)
    var hazard := _mat(Color(0.82,0.58,0.12),0.72)
    var rng := RandomNumberGenerator.new()
    rng.seed = 884201
    # Low concrete barricades provide real collision-backed combat cover.
    for p in [Vector3(-7,0,12),Vector3(7,0,12),Vector3(-14,0,-7),Vector3(14,0,7),Vector3(-29,0,13),Vector3(31,0,-15),Vector3(-47,0,-27),Vector3(48,0,29)]:
        _box(self,Vector3(3.8,1.25,0.72),p+Vector3(0,0.63,0),concrete,true)
        _box(self,Vector3(3.9,0.12,0.78),p+Vector3(0,1.31,0),hazard,false)
    # Stacked supply crates and industrial containers in alleys.
    for p in [Vector3(-18,0,25),Vector3(-20,0,25),Vector3(25,0,24),Vector3(27,0,24),Vector3(-42,0,10),Vector3(43,0,-32),Vector3(8,0,-42),Vector3(-9,0,-45)]:
        _box(self,Vector3(1.45,1.35,1.35),p+Vector3(0,0.68,0),crate_mat,true)
        _box(self,Vector3(1.48,0.10,1.38),p+Vector3(0,1.37,0),metal,false)
        _box(self,Vector3(0.10,1.28,1.38),p+Vector3(0.68,0.68,0),metal,false)
    # Rooftop ventilation units make the skyline read as a lived-in city.
    # A small number of combined rooftop units keep the skyline detailed
    # without creating hundreds of separate vent meshes.
    for p in [Vector3(-24,14, -24), Vector3(24,18,-42),
        Vector3(-42,16,24), Vector3(42,20,42),
        Vector3(-60,13,-42), Vector3(60,15,24)]:
        var unit := Node3D.new()
        unit.position = p
        add_child(unit)
        _mesh_box(unit,Vector3(2.8,0.9,2.0),Vector3.ZERO,metal)
        _mesh_box(unit,Vector3(2.4,0.16,1.6),Vector3(0,0.52,0),concrete)
    # Alleys receive dumpsters, bins and bollards.
    var bin_mat := _mat(Color(0.12,0.24,0.20),0.78)
    for p in [Vector3(-15,0,35),Vector3(15,0,35),Vector3(-35,0,-15),Vector3(35,0,15),Vector3(-55,0,4),Vector3(55,0,-4)]:
        _box(self,Vector3(1.2,1.35,0.95),p+Vector3(0,0.68,0),bin_mat,true)
        _box(self,Vector3(1.28,0.12,1.0),p+Vector3(0,1.38,0),metal,false)
        for side in [-1,1]:
            var bollard := MeshInstance3D.new()
            var cyl := CylinderMesh.new()
            cyl.top_radius = 0.12
            cyl.bottom_radius = 0.16
            cyl.height = 0.9
            bollard.mesh = cyl
            bollard.material_override = hazard
            bollard.position = p+Vector3(side*1.15,0.45,0)
            add_child(bollard)


func _make_enterable_building() -> void:
    # A fully collision-backed, enterable two-storey police outpost.
    var base := Vector3(0, 0, 70)
    var concrete := _mat(Color(0.48,0.49,0.47),0.9)
    var interior := _mat(Color(0.67,0.65,0.58),0.92)
    var dark_metal := _mat(Color(0.12,0.15,0.17),0.48,0.35)
    var glass := _mat(Color(0.035,0.16,0.22),0.18,0.38)
    var floor_mat := _mat(Color(0.27,0.29,0.28),0.82)
    var warning := _mat(Color(0.88,0.65,0.12),0.7)
    var building := Node3D.new()
    building.name = "Enterable_Police_Outpost"
    building.position = base
    add_child(building)

    # Ground floor and perimeter. The south wall is split to leave a real doorway.
    _box(building,Vector3(14,0.35,12),Vector3(0,0.0,0),floor_mat,true)
    _box(building,Vector3(14,0.35,12),Vector3(0,6.35,0),concrete,true)
    _box(building,Vector3(0.35,6.5,12),Vector3(-7,3.25,0),concrete,true)
    _box(building,Vector3(0.35,6.5,12),Vector3(7,3.25,0),concrete,true)
    _box(building,Vector3(14,6.5,0.35),Vector3(0,3.25,-6),concrete,true)
    _box(building,Vector3(5.2,6.5,0.35),Vector3(-4.4,3.25,6),concrete,true)
    _box(building,Vector3(5.2,6.5,0.35),Vector3(4.4,3.25,6),concrete,true)
    _box(building,Vector3(3.6,0.22,0.35),Vector3(0,5.0,6),warning,false)

    # Interior partitions create a reception and a side equipment room.
    _box(building,Vector3(0.22,3.0,5.0),Vector3(-2.2,1.65,-3.0),interior,true)
    _box(building,Vector3(4.2,3.0,0.22),Vector3(4.8,1.65,1.0),interior,true)
    _box(building,Vector3(3.8,0.12,0.12),Vector3(0,1.2,5.78),dark_metal,false)
    _box(building,Vector3(2.2,1.15,0.12),Vector3(0,2.5,5.78),glass,false)

    # Upper floor is split to reserve an open stairwell.
    _box(building,Vector3(5.0,0.28,11.5),Vector3(-4.35,3.25,0),floor_mat,true)
    _box(building,Vector3(5.0,0.28,11.5),Vector3(4.35,3.25,0),floor_mat,true)
    _box(building,Vector3(3.6,0.28,1.3),Vector3(0,3.25,-5.15),floor_mat,true)
    _box(building,Vector3(0.22,2.8,4.5),Vector3(4.8,4.75,-2.5),interior,true)
    _box(building,Vector3(4.0,2.8,0.22),Vector3(-4.8,4.75,-2.5),interior,true)

    # Walkable staircase: individually collision-backed steps.
    for i in range(10):
        var step_height := 0.34 + float(i)*0.29
        var step_z := 4.0 - float(i)*0.88
        _box(building,Vector3(2.2,step_height,0.95),Vector3(0.0,step_height*0.5,step_z),concrete,true)
    _box(building,Vector3(0.12,2.9,9.0),Vector3(-1.18,1.45,0.0),dark_metal,false)
    _box(building,Vector3(0.12,2.9,9.0),Vector3(1.18,1.45,0.0),dark_metal,false)

    # Interior desks, lockers, crates and ceiling lights.
    _box(building,Vector3(2.6,0.16,0.9),Vector3(-4.6,1.05,3.2),dark_metal,true)
    _box(building,Vector3(0.85,1.8,0.65),Vector3(5.7,1.0,-3.8),dark_metal,true)
    _box(building,Vector3(0.85,1.8,0.65),Vector3(5.7,1.0,-1.7),dark_metal,true)
    _box(building,Vector3(1.5,0.85,1.1),Vector3(-4.8,0.6,-4.4),warning,true)
    for p in [Vector3(-4.5,5.75,0),Vector3(4.5,5.75,0),Vector3(0,5.75,-4.4)]:
        var lamp := OmniLight3D.new()
        lamp.position = p
        lamp.light_color = Color(1.0,0.82,0.58)
        lamp.light_energy = 1.1
        lamp.omni_range = 9.0
        building.add_child(lamp)
        _mesh_box(building,Vector3(1.1,0.10,0.35),p,dark_metal)

    # External sign and entrance marker.
    _box(building,Vector3(5.8,1.0,0.18),Vector3(0,6.95,6.15),dark_metal,false)
    _box(building,Vector3(0.18,1.25,0.22),Vector3(-2.5,6.95,6.2),warning,false)
    _box(building,Vector3(0.18,1.25,0.22),Vector3(2.5,6.95,6.2),warning,false)
    var sign_label := Label3D.new()
    sign_label.text = "MEGA CITY  •  POLICE OUTPOST"
    sign_label.position = Vector3(0,7.0,6.28)
    sign_label.font_size = 32
    building.add_child(sign_label)

func _make_street_furniture() -> void:
    var pole_mat := _mat(Color(0.16,0.18,0.19),0.55,0.35)
    var lamp_mat := _mat(Color(1.0,0.82,0.48),0.3)
    for i in range(6):
        var z := -65.0 + i*26.0
        for side in [-1,1]:
            var pole := Node3D.new()
            pole.position = Vector3(side*13.2,0,z)
            add_child(pole)
            _mesh_box(pole,Vector3(0.16,6.0,0.16),Vector3(0,3,0),pole_mat)
            _mesh_box(pole,Vector3(1.7,0.13,0.16),Vector3(-side*0.75,5.9,0),pole_mat)
            _mesh_box(pole,Vector3(0.55,0.12,0.35),Vector3(-side*1.45,5.82,0),lamp_mat)
    var sign_mat := _mat(Color(0.04,0.28,0.34),0.45)
    for p in [Vector3(14,0,-14),Vector3(-14,0,14),Vector3(14,0,14),Vector3(-14,0,-14)]:
        _box(self,Vector3(0.12,3.4,0.12),p+Vector3(0,1.7,0),pole_mat,false)
        _box(self,Vector3(2.2,0.85,0.12),p+Vector3(0,3.0,0),sign_mat,false)

func _make_trees() -> void:
    var trunk := _mat(Color(0.24,0.14,0.08))
    var leaves := _mat(Color(0.10,0.28,0.13))
    for i in range(8):
        var x := -62.0+i*17.7
        for z in [-15.0,15.0]:
            var tree := Node3D.new()
            tree.position = Vector3(x,0,z)
            add_child(tree)
            var t := MeshInstance3D.new()
            var tm := CylinderMesh.new()
            tm.top_radius = 0.22
            tm.bottom_radius = 0.34
            tm.height = 3.0
            t.mesh = tm
            t.material_override = trunk
            t.position.y = 1.5
            tree.add_child(t)
            var crown := MeshInstance3D.new()
            var sm := SphereMesh.new()
            sm.radius = 2.1
            sm.height = 4.0
            crown.mesh = sm
            crown.material_override = leaves
            crown.position.y = 4.0
            tree.add_child(crown)

func _make_vehicle(color: Color, is_bike := false, police := false) -> Node3D:
    var vehicle := Node3D.new()
    var paint := _mat(color,0.28,0.5)
    var rubber := _mat(Color(0.025,0.027,0.03),0.95)
    var window := _mat(Color(0.035,0.10,0.15),0.12,0.35)
    var metal := _mat(Color(0.52,0.55,0.56),0.25,0.75)
    if is_bike:
        _mesh_box(vehicle,Vector3(0.48,0.42,1.65),Vector3(0,0.92,0),paint)
        _mesh_box(vehicle,Vector3(0.40,0.32,0.52),Vector3(0,1.25,-0.18),metal)
        for z in [-0.72,0.72]:
            var wheel := MeshInstance3D.new()
            var wm := CylinderMesh.new()
            wm.top_radius=0.43
            wm.bottom_radius=0.43
            wm.height=0.16
            wheel.mesh=wm
            wheel.material_override=rubber
            wheel.rotation_degrees.z=90
            wheel.position=Vector3(0,0.48,z)
            wheel.name="Wheel"
            vehicle.add_child(wheel)
        _mesh_box(vehicle,Vector3(0.08,0.85,0.08),Vector3(0,1.45,0.58),metal)
        _mesh_box(vehicle,Vector3(0.75,0.08,0.10),Vector3(0,1.75,0.58),metal)
    else:
        _mesh_box(vehicle,Vector3(2.05,0.72,4.0),Vector3(0,0.72,0),paint)
        _mesh_box(vehicle,Vector3(1.72,0.72,2.0),Vector3(0,1.40,-0.18),paint)
        _mesh_box(vehicle,Vector3(1.60,0.52,0.08),Vector3(0,1.43,-1.20),window)
        _mesh_box(vehicle,Vector3(1.60,0.52,0.08),Vector3(0,1.43,0.84),window)
        for side in [-1,1]:
            _mesh_box(vehicle,Vector3(0.08,0.48,1.72),Vector3(side*0.88,1.42,-0.18),window)
            for z in [-1.28,1.28]:
                var wheel := MeshInstance3D.new()
                var wm := CylinderMesh.new()
                wm.top_radius=0.43
                wm.bottom_radius=0.43
                wm.height=0.24
                wheel.mesh=wm
                wheel.material_override=rubber
                wheel.rotation_degrees.z=90
                wheel.position=Vector3(side*1.0,0.43,z)
                wheel.name="Wheel"
                vehicle.add_child(wheel)
        _mesh_box(vehicle,Vector3(0.35,0.18,0.08),Vector3(-0.68,0.78,-2.02),metal)
        _mesh_box(vehicle,Vector3(0.35,0.18,0.08),Vector3(0.68,0.78,-2.02),metal)
        if police:
            var bar := _mesh_box(vehicle,Vector3(0.95,0.16,0.28),Vector3(0,1.82,-0.15),metal)
            var red := _mat(Color(0.95,0.025,0.02),0.25)
            var blue := _mat(Color(0.02,0.12,0.95),0.25)
            _mesh_box(vehicle,Vector3(0.42,0.16,0.30),Vector3(-0.25,1.84,-0.15),red)
            _mesh_box(vehicle,Vector3(0.42,0.16,0.30),Vector3(0.25,1.84,-0.15),blue)
            _mesh_box(vehicle,Vector3(0.9,0.72,0.06),Vector3(0,1.4,1.02),metal)
    return vehicle

func _make_traffic() -> void:
    var colors = [Color(0.72,0.12,0.08),Color(0.08,0.25,0.65),Color(0.76,0.70,0.52),Color(0.12,0.14,0.16),Color(0.12,0.48,0.28)]
    for i in range(3):
        var car := _make_vehicle(colors[i])
        car.position = Vector3(-55.0+i*25.0,0.0,2.2)
        add_child(car)
        traffic.append({"node":car,"speed":7.0+i*0.8,"heading":0.0})
    for i in range(2):
        var bike := _make_vehicle(Color(0.10,0.10,0.12) if i%2==0 else Color(0.65,0.10,0.06),true)
        bike.position = Vector3(65.0-i*30.0,0.0,-2.0)
        add_child(bike)
        traffic.append({"node":bike,"speed":-10.0-i,"heading":PI})


func _make_drivable_vehicles() -> void:
    var colors := [Color(0.08,0.28,0.62),Color(0.58,0.12,0.08),Color(0.16,0.18,0.19)]
    var positions := [Vector3(16,0,18),Vector3(-18,0,-18),Vector3(34,0,5)]
    for i in range(positions.size()):
        var car := _make_vehicle(colors[i])
        car.name = "DrivableVehicle_%d" % (i+1)
        car.position = positions[i]
        car.add_to_group("drivable_vehicles")
        car.set_meta("occupied",false)
        add_child(car)

func _make_police() -> void:
    police_car = _make_vehicle(Color(0.88,0.89,0.91),false,true)
    police_car.position = Vector3(52,0,-43)
    police_car.rotation.y = PI/2.0
    add_child(police_car)

func _spin_wheels(vehicle: Node3D, delta: float, speed: float) -> void:
    for wheel in vehicle.find_children("Wheel","MeshInstance3D",true,false):
        wheel.rotate_object_local(Vector3(0,0,1),delta*speed*1.8)

func _spawn_bots() -> void:
    var rng := RandomNumberGenerator.new()
    rng.seed = 731942
    for i in range(8):
        var bot := CharacterBody3D.new()
        bot.set_script(BOT_SCRIPT)
        bot.set("target", player)
        if bot.has_signal("defeated"):
            bot.connect("defeated", Callable(player, "register_kill"))
        var angle := TAU * float(i) / 8.0
        var radius := rng.randf_range(25.0,48.0)
        bot.position = Vector3(cos(angle)*radius,0.1,sin(angle)*radius)
        add_child(bot)

func _create_safe_zone() -> void:
    safe_zone_ring = MeshInstance3D.new()
    safe_zone_ring.name = "SafeZoneBoundary"
    var ring := TorusMesh.new()
    ring.inner_radius = safe_radius - 0.22
    ring.outer_radius = safe_radius + 0.22
    ring.rings = 96
    ring.ring_segments = 8
    safe_zone_ring.mesh = ring
    safe_zone_ring.position.y = 0.18
    var material := StandardMaterial3D.new()
    material.albedo_color = Color(0.10, 0.58, 1.0, 0.78)
    material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    material.emission_enabled = true
    material.emission = Color(0.04, 0.24, 0.65)
    safe_zone_ring.material_override = material
    add_child(safe_zone_ring)

func _update_safe_zone(delta: float) -> void:
    safe_zone_clock += delta
    if safe_zone_clock > 25.0 and safe_radius > 16.0:
        safe_radius = maxf(16.0, safe_radius - 0.12 * delta)
        var ring_mesh := safe_zone_ring.mesh as TorusMesh
        ring_mesh.inner_radius = safe_radius - 0.22
        ring_mesh.outer_radius = safe_radius + 0.22
    zone_damage_clock += delta
    if zone_damage_clock < 1.0:
        return
    zone_damage_clock = 0.0
    if is_instance_valid(player):
        var player_distance := Vector2(player.global_position.x, player.global_position.z).length()
        if player_distance > safe_radius and player.has_method("take_damage"):
            player.take_damage(5.0)
    for enemy in get_tree().get_nodes_in_group("enemies"):
        if not is_instance_valid(enemy):
            continue
        var enemy_distance := Vector2(enemy.global_position.x, enemy.global_position.z).length()
        if enemy_distance > safe_radius and enemy.has_method("take_damage"):
            enemy.take_damage(5.0)

func _spawn_loot() -> void:
    var spots := [
        {"kind":"medkit","pos":Vector3(5,0.25,17)},
        {"kind":"ammo","pos":Vector3(-7,0.25,20)},
        {"kind":"ammo","pos":Vector3(17,0.25,-7)},
        {"kind":"medkit","pos":Vector3(-18,0.25,5)},
        {"kind":"ammo","pos":Vector3(28,0.25,12)},
        {"kind":"medkit","pos":Vector3(-30,0.25,-12)},
        {"kind":"ammo","pos":Vector3(12,0.25,-30)},
        {"kind":"medkit","pos":Vector3(-12,0.25,32)}
    ]
    for item in spots:
        var pickup := Node3D.new()
        pickup.name = "Pickup_" + str(item.kind)
        pickup.position = item.pos
        pickup.set_meta("kind", item.kind)
        pickup.add_to_group("loot")
        var mesh_node := MeshInstance3D.new()
        var mesh := BoxMesh.new()
        mesh.size = Vector3(0.8,0.65,0.8) if item.kind == "medkit" else Vector3(0.7,0.45,0.7)
        mesh_node.mesh = mesh
        var material := StandardMaterial3D.new()
        material.albedo_color = Color(0.12,0.82,0.28) if item.kind == "medkit" else Color(0.88,0.62,0.12)
        material.metallic = 0.12
        material.roughness = 0.38
        material.emission_enabled = true
        material.emission = material.albedo_color * 0.22
        mesh_node.material_override = material
        pickup.add_child(mesh_node)
        var marker := MeshInstance3D.new()
        var marker_mesh := BoxMesh.new()
        marker_mesh.size = Vector3(0.12,0.72,0.12) if item.kind == "medkit" else Vector3(0.12,0.12,0.12)
        marker.mesh = marker_mesh
        var marker_mat := StandardMaterial3D.new()
        marker_mat.albedo_color = Color.WHITE
        marker.material_override = marker_mat
        pickup.add_child(marker)
        add_child(pickup)

func _collect_loot() -> void:
    if not is_instance_valid(player) or not player.has_method("apply_pickup"):
        return
    for pickup in get_tree().get_nodes_in_group("loot"):
        if not is_instance_valid(pickup):
            continue
        if player.global_position.distance_to(pickup.global_position) <= 2.4:
            var kind := str(pickup.get_meta("kind", ""))
            if kind == "medkit" and player.health >= 100.0:
                continue
            player.apply_pickup(kind)
            pickup.queue_free()
