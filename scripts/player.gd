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

func _ready() -> void:
    Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
    pivot = $CameraPivot
    _build_human()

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

func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
        rotate_y(-event.relative.x * mouse_sensitivity)
        pivot.rotate_x(-event.relative.y * mouse_sensitivity)
        pivot.rotation.x = clamp(pivot.rotation.x, deg_to_rad(-42), deg_to_rad(32))
    if event.is_action_pressed("ui_cancel"):
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    if event is InputEventMouseButton and event.pressed:
        Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
    if not is_on_floor():
        velocity.y -= gravity * delta
    if Input.is_action_just_pressed("jump") and is_on_floor():
        velocity.y = jump_velocity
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
