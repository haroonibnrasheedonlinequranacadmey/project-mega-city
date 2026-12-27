extends CharacterBody3D

signal defeated

var target: Node3D
var health := 100.0
var speed := 2.8
var attack_timer := 0.0
var alive := true
var body_mesh: MeshInstance3D

func _ready() -> void:
    var collision := CollisionShape3D.new()
    var capsule := CapsuleShape3D.new()
    capsule.radius = 0.42
    capsule.height = 1.9
    collision.shape = capsule
    collision.position.y = 0.95
    add_child(collision)
    var suit := StandardMaterial3D.new()
    suit.albedo_color = Color(0.48,0.12,0.10)
    var torso := MeshInstance3D.new()
    var mesh := CapsuleMesh.new()
    mesh.radius = 0.32
    mesh.height = 1.0
    torso.mesh = mesh
    torso.material_override = suit
    torso.position.y = 1.15
    add_child(torso)
    var head := MeshInstance3D.new()
    var sphere := SphereMesh.new()
    sphere.radius = 0.19
    sphere.height = 0.38
    head.mesh = sphere
    var skin := StandardMaterial3D.new()
    skin.albedo_color = Color(0.62,0.42,0.29)
    head.material_override = skin
    head.position.y = 1.9
    add_child(head)
    body_mesh = torso
    add_to_group("enemies")

func _physics_process(delta: float) -> void:
    if not alive or not is_instance_valid(target):
        return
    attack_timer = maxf(0.0, attack_timer-delta)
    var offset := target.global_position - global_position
    offset.y = 0.0
    var distance := offset.length()
    if distance > 8.0:
        var dir := offset.normalized()
        velocity.x = dir.x * speed
        velocity.z = dir.z * speed
        look_at(Vector3(target.global_position.x,global_position.y,target.global_position.z),Vector3.UP)
    else:
        velocity.x = move_toward(velocity.x,0,8.0*delta)
        velocity.z = move_toward(velocity.z,0,8.0*delta)
        if attack_timer <= 0.0 and target.has_method("take_damage"):
            target.take_damage(7.0)
            attack_timer = 1.35
    if not is_on_floor():
        velocity.y -= 18.0*delta
    move_and_slide()

func take_damage(amount: float) -> void:
    if not alive:
        return
    health -= amount
    if health <= 0.0:
        alive = false
        defeated.emit()
        queue_free()
