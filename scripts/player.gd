extends CharacterBody3D

@export var walk_speed := 5.2
@export var sprint_speed := 8.8
@export var jump_velocity := 4.8
@export var mouse_sensitivity := 0.0025

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var step_time := 0.0
var pivot: Node3D
var left_leg: Node3D
var right_leg: Node3D
var left_arm: Node3D
var right_arm: Node3D
var body_visual: Node3D
var health := 100.0
var ammo := 30
var reserve_ammo := 120
var fire_cooldown := 0.0
var hud_health: Label
var hud_ammo: Label
var hud_status: Label
var is_third_person := true
var kills := 0
var match_result_shown := false
var hud_match: Label
var weapon_view: Node3D
var driving_vehicle: Node3D
var vehicle_speed := 0.0

func _ready() -> void:
    # Web browsers require a user gesture before pointer-lock can be requested.
    # Keep the cursor usable on startup; the first click captures it.
    Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    pivot = $CameraPivot
    var spring: SpringArm3D = $CameraPivot/SpringArm3D
    # Keep the camera at a predictable over-the-shoulder distance. The old
    # spring collision could retract the camera into the player on Web builds.
    spring.collision_mask = 0
    spring.spring_length = 6.5
    spring.add_excluded_object(get_rid())
    var gameplay_camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D
    gameplay_camera.near = 0.05
    gameplay_camera.far = 500.0
    gameplay_camera.fov = 72.0
    # All current world geometry uses visual layer 1; keep the mask small and explicit for WebGL.
    gameplay_camera.cull_mask = 1
    gameplay_camera.make_current()
    if OS.has_feature("web"):
        # WebGL camera rendering is more reliable when Camera3D is a top-level
        # viewport node rather than a transformed SpringArm3D descendant.
        gameplay_camera.top_level = true
    pivot.rotation.x = deg_to_rad(-4.0)
    _build_human()
    _build_first_person_weapon()
    _build_hud()
    _build_web_render_probe(gameplay_camera)
    print("WEB_PROBE_DIAGNOSTIC | feature_web=", OS.has_feature("web"),
        " | probe_found=", gameplay_camera.get_node_or_null("WebGL_Render_Probe") != null,
        " | camera_enabled=", gameplay_camera.is_current())

func _build_web_render_probe(camera: Camera3D) -> void:
    # Temporary Web-only diagnostic geometry. It is fixed in camera space so
    # the Chromium test can distinguish a camera/rendering failure from a
    # world-placement/culling failure. Removed after WebGL rendering is fixed.
    if not OS.has_feature("web"):
        return
    var probe := MeshInstance3D.new()
    probe.name = "WebGL_Render_Probe"
    var probe_mesh := BoxMesh.new()
    probe_mesh.size = Vector3(5.0, 5.0, 0.8)
    probe.mesh = probe_mesh
    var probe_material := StandardMaterial3D.new()
    probe_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    probe_material.albedo_color = Color(1.0, 0.02, 0.75)
    probe_material.emission_enabled = true
    probe_material.emission = Color(0.65, 0.0, 0.42)
    probe.material_override = probe_material
    probe.position = Vector3(-3.0, -0.5, -18.0)
    camera.add_child(probe)

func _material(color: Color, roughness := 0.8) -> StandardMaterial3D:
    var m := StandardMaterial3D.new()
    m.albedo_color = color
    m.roughness = roughness
    return m

func _capsule(parent: Node3D, radius: float, height: float, pos: Vector3, material: Material) -> MeshInstance3D:
    var mesh_node := MeshInstance3D.new()
    var mesh := CapsuleMesh.new()
    mesh.radius = radius
    mesh.height = height
    mesh_node.mesh = mesh
    mesh_node.material_override = material
    mesh_node.position = pos
    parent.add_child(mesh_node)
    return mesh_node

func _build_human() -> void:
    var old_visual := get_node_or_null("Visual")
    if old_visual:
        old_visual.queue_free()
    body_visual = Node3D.new()
    body_visual.name = "HumanCharacter"
    add_child(body_visual)
    var skin := _material(Color(0.66,0.43,0.29))
    var shirt := _material(Color(0.12,0.18,0.24))
    var pants := _material(Color(0.055,0.075,0.10))
    var shoes := _material(Color(0.025,0.025,0.028))
    var hair := _material(Color(0.035,0.025,0.02))
    _capsule(body_visual,0.25,0.78,Vector3(0,1.20,0),shirt)
    _capsule(body_visual,0.17,0.35,Vector3(0,0.76,0),pants)
    _capsule(body_visual,0.13,0.28,Vector3(0,1.73,0),skin)
    var head := MeshInstance3D.new()
    var head_mesh := SphereMesh.new()
    head_mesh.radius = 0.19
    head_mesh.height = 0.39
    head.mesh = head_mesh
    head.material_override = skin
    head.position = Vector3(0,1.98,0)
    body_visual.add_child(head)
    var hair_cap := MeshInstance3D.new()
    var hair_mesh := SphereMesh.new()
    hair_mesh.radius = 0.195
    hair_mesh.height = 0.22
    hair_cap.mesh = hair_mesh
    hair_cap.material_override = hair
    hair_cap.position = Vector3(0,2.12,0)
    body_visual.add_child(hair_cap)
    left_leg = _limb(body_visual,Vector3(-0.13,0.72,0),0.105,0.76,pants,shoes)
    right_leg = _limb(body_visual,Vector3(0.13,0.72,0),0.105,0.76,pants,shoes)
    left_arm = _limb(body_visual,Vector3(-0.31,1.35,0),0.085,0.65,shirt,skin)
    right_arm = _limb(body_visual,Vector3(0.31,1.35,0),0.085,0.65,shirt,skin)


func _build_first_person_weapon() -> void:
    # Original low-poly 3D rifle model attached to the camera for first-person play.
    weapon_view = Node3D.new()
    weapon_view.name = "FirstPersonRifle"
    var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D
    camera.add_child(weapon_view)
    weapon_view.position = Vector3(0.34,-0.30,-0.62)
    weapon_view.rotation_degrees = Vector3(-2.0,-5.0,0.0)
    var dark := _material(Color(0.055,0.065,0.075),0.38)
    var metal := _material(Color(0.20,0.23,0.25),0.30)
    var grip := _material(Color(0.12,0.095,0.07),0.82)
    _weapon_box(weapon_view,Vector3(0.16,0.15,0.62),Vector3(0,0,0),dark)
    _weapon_box(weapon_view,Vector3(0.075,0.075,0.48),Vector3(0,0.015,-0.52),metal)
    _weapon_box(weapon_view,Vector3(0.12,0.24,0.16),Vector3(0,-0.17,0.14),grip)
    _weapon_box(weapon_view,Vector3(0.13,0.28,0.13),Vector3(0,-0.19,-0.13),dark)
    _weapon_box(weapon_view,Vector3(0.12,0.10,0.22),Vector3(0,0.12,0.04),metal)
    _weapon_box(weapon_view,Vector3(0.045,0.07,0.09),Vector3(0,0.20,0.04),dark)
    weapon_view.visible = not is_third_person

func _weapon_box(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> void:
    var part := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = size
    part.mesh = mesh
    part.material_override = material
    part.position = pos
    parent.add_child(part)

func _limb(parent: Node3D, pos: Vector3, radius: float, length: float, material: Material, hand_material: Material) -> Node3D:
    var pivot_node := Node3D.new()
    pivot_node.position = pos
    parent.add_child(pivot_node)
    _capsule(pivot_node,radius,length,Vector3(0,-length*0.42,0),material)
    var hand := MeshInstance3D.new()
    var sphere := SphereMesh.new()
    sphere.radius = radius*1.12
    hand.mesh = sphere
    hand.material_override = hand_material
    hand.position = Vector3(0,-length*0.86,0)
    pivot_node.add_child(hand)
    return pivot_node

func _sync_web_camera() -> void:
    if not OS.has_feature("web"):
        return
    var camera := get_node_or_null("CameraPivot/SpringArm3D/Camera3D") as Camera3D
    if camera == null or not camera.top_level:
        return
    var spring := $CameraPivot/SpringArm3D as SpringArm3D
    var pivot_transform := pivot.global_transform
    var camera_position := pivot_transform.origin + pivot_transform.basis * Vector3(0, 0, spring.spring_length)
    camera.global_transform = Transform3D(pivot_transform.basis, camera_position)

func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        _shoot()
    if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
        rotate_y(-event.relative.x * mouse_sensitivity)
        pivot.rotate_x(-event.relative.y * mouse_sensitivity)
        pivot.rotation.x = clamp(pivot.rotation.x, deg_to_rad(-42), deg_to_rad(32))
    if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V:
        _toggle_camera()
    if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E:
        _toggle_vehicle()
    if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ENTER and (health <= 0.0 or match_result_shown):
        get_tree().reload_current_scene()
    if event.is_action_pressed("ui_cancel"):
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    if event is InputEventMouseButton and event.pressed:
        Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _toggle_camera() -> void:
    is_third_person = not is_third_person
    var spring: SpringArm3D = $CameraPivot/SpringArm3D
    if is_third_person:
        $CameraPivot.position.y = 1.55
        spring.spring_length = 5.0
        body_visual.visible = true
        weapon_view.visible = false
    else:
        $CameraPivot.position.y = 1.62
        spring.spring_length = 0.12
        body_visual.visible = false
        weapon_view.visible = true
    _update_hud()

func _physics_process(delta: float) -> void:
    _sync_web_camera()
    fire_cooldown = maxf(0.0, fire_cooldown - delta)
    if Input.is_key_pressed(KEY_R) and ammo < 30 and reserve_ammo > 0:
        var needed := 30 - ammo
        var loaded := mini(needed, reserve_ammo)
        ammo += loaded
        reserve_ammo -= loaded
        _update_hud()
    if not is_on_floor():
        velocity.y -= gravity * delta
    if Input.is_action_just_pressed("jump") and is_on_floor():
        velocity.y = jump_velocity
    if is_instance_valid(driving_vehicle):
        _drive_vehicle(delta)
        return
    var input_dir := Input.get_vector("move_left","move_right","move_forward","move_back")
    var direction := (transform.basis * Vector3(input_dir.x,0,input_dir.y)).normalized()
    var moving := direction.length() > 0.1
    var speed := sprint_speed if Input.is_action_pressed("sprint") else walk_speed
    if moving:
        velocity.x = direction.x*speed
        velocity.z = direction.z*speed
        var target_angle := atan2(direction.x,direction.z)
        body_visual.rotation.y = lerp_angle(body_visual.rotation.y,target_angle,delta*10.0)
        step_time += delta*(12.0 if speed==sprint_speed else 8.0)
    else:
        velocity.x = move_toward(velocity.x,0,speed*3.0)
        velocity.z = move_toward(velocity.z,0,speed*3.0)
        step_time = lerp(step_time,0.0,delta*5.0)
    left_leg.rotation.x = sin(step_time)*0.55 if moving else 0.0
    right_leg.rotation.x = -sin(step_time)*0.55 if moving else 0.0
    left_arm.rotation.x = -sin(step_time)*0.38 if moving else 0.0
    right_arm.rotation.x = sin(step_time)*0.38 if moving else 0.0
    move_and_slide()


func _toggle_vehicle() -> void:
    if is_instance_valid(driving_vehicle):
        var exit_offset := global_transform.basis.x * 2.2
        global_position = driving_vehicle.global_position + exit_offset
        driving_vehicle.set_meta("occupied",false)
        driving_vehicle = null
        vehicle_speed = 0.0
        body_visual.visible = is_third_person
        hud_status.text = "EXITED VEHICLE"
        _update_hud()
        return
    var nearest: Node3D
    var best := 5.0
    for candidate in get_tree().get_nodes_in_group("drivable_vehicles"):
        if not is_instance_valid(candidate) or candidate.get_meta("occupied",false):
            continue
        var distance := global_position.distance_to(candidate.global_position)
        if distance < best:
            best = distance
            nearest = candidate
    if nearest:
        driving_vehicle = nearest
        driving_vehicle.set_meta("occupied",true)
        body_visual.visible = false
        hud_status.text = "DRIVING  •  WASD STEER  •  E EXIT"
        _update_hud()
    else:
        hud_status.text = "NO VEHICLE NEARBY  •  GET WITHIN 5M"

func _drive_vehicle(delta: float) -> void:
    if not is_instance_valid(driving_vehicle):
        return
    var throttle := Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
    var steer := Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
    vehicle_speed = move_toward(vehicle_speed, throttle * 19.0, (24.0 if throttle != 0.0 else 12.0) * delta)
    driving_vehicle.rotate_y(-steer * delta * clampf(absf(vehicle_speed) / 8.0,0.25,1.0))
    var forward := -driving_vehicle.global_transform.basis.z
    driving_vehicle.global_position += forward * vehicle_speed * delta
    global_position = driving_vehicle.global_position + Vector3(0,0.15,0)
    global_rotation.y = driving_vehicle.global_rotation.y
    velocity = Vector3.ZERO

func _build_hud() -> void:
    var layer := CanvasLayer.new()
    layer.name = "BattleHUD"
    add_child(layer)
    hud_health = Label.new()
    hud_health.position = Vector2(24, 24)
    hud_health.add_theme_font_size_override("font_size", 25)
    hud_health.add_theme_color_override("font_color", Color(0.35, 1.0, 0.48))
    layer.add_child(hud_health)
    hud_ammo = Label.new()
    hud_ammo.position = Vector2(24, 58)
    hud_ammo.add_theme_font_size_override("font_size", 22)
    hud_ammo.add_theme_color_override("font_color", Color.WHITE)
    layer.add_child(hud_ammo)
    hud_match = Label.new()
    hud_match.position = Vector2(24, 128)
    hud_match.add_theme_font_size_override("font_size", 18)
    hud_match.add_theme_color_override("font_color", Color(0.55,0.82,1.0))
    layer.add_child(hud_match)
    hud_status = Label.new()
    hud_status.position = Vector2(24, 94)
    hud_status.add_theme_font_size_override("font_size", 18)
    hud_status.add_theme_color_override("font_color", Color(1.0,0.83,0.35))
    layer.add_child(hud_status)
    var crosshair := Label.new()
    crosshair.text = "+"
    crosshair.set_anchors_preset(Control.PRESET_CENTER)
    crosshair.position = Vector2(-10,-20)
    crosshair.add_theme_font_size_override("font_size", 30)
    crosshair.add_theme_color_override("font_color", Color(1,1,1,0.9))
    layer.add_child(crosshair)
    _update_hud()

func _update_hud() -> void:
    if is_instance_valid(hud_health):
        hud_health.text = "HEALTH  %d" % int(health)
        hud_ammo.text = "RIFLE  %02d / %03d   [R] RELOAD" % [ammo,reserve_ammo]
        hud_status.text = "WASD MOVE  SHIFT RUN  SPACE JUMP  CLICK FIRE  V CAMERA  E VEHICLE"
        hud_match.text = "HOSTILES  8   •   KILLS  %d   •   [E] PICK UP" % kills

func apply_pickup(kind: String) -> void:
    if health <= 0.0 or match_result_shown:
        return
    if kind == "medkit":
        if health >= 100.0:
            return
        health = minf(100.0, health + 35.0)
        hud_status.text = "MEDKIT COLLECTED  +35 HEALTH"
    elif kind == "ammo":
        reserve_ammo += 45
        hud_status.text = "AMMO COLLECTED  +45 ROUNDS"
    _update_hud()

func set_match_info(alive_count: int) -> void:
    if is_instance_valid(hud_match):
        hud_match.text = "HOSTILES  %d   •   KILLS  %d" % [alive_count, kills]

func register_kill() -> void:
    kills += 1
    _update_hud()

func take_damage(amount: float) -> void:
    health = maxf(0.0, health - amount)
    _update_hud()
    if health <= 0.0:
        hud_status.text = "YOU ARE DOWN  •  PRESS ENTER TO RESTART"
        set_physics_process(false)
        set_process_unhandled_input(false)

func _shoot() -> void:
    if fire_cooldown > 0.0 or health <= 0.0 or is_instance_valid(driving_vehicle):
        return
    if ammo <= 0:
        hud_status.text = "NO AMMO  •  Press R to reload"
        return
    ammo -= 1
    fire_cooldown = 0.16
    _update_hud()
    var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D
    var origin := camera.global_position
    var direction := -camera.global_transform.basis.z
    var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 110.0)
    query.exclude = [get_rid()]
    var hit := get_world_3d().direct_space_state.intersect_ray(query)
    if not hit.is_empty():
        var target = hit.collider
        if target.has_method("take_damage"):
            target.take_damage(34.0)

func show_match_result(message: String) -> void:
    match_result_shown = true
    if is_instance_valid(hud_status):
        hud_status.text = message + "  •  PRESS ENTER TO RESTART"
    set_physics_process(false)
