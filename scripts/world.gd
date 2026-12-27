extends Node3D

const PLAYER_SCENE = preload("res://scenes/player.tscn")

func _ready() -> void:
    _make_environment()
    _make_city()
    var player = PLAYER_SCENE.instantiate()
    player.position = Vector3(0, 1.2, 8)
    add_child(player)

func _make_environment() -> void:
    var env = WorldEnvironment.new()
    var e = Environment.new()
    e.background_mode = Environment.BG_SKY
    e.sky = Sky.new()
    e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    e.ambient_light_color = Color(0.72, 0.78, 0.88)
    e.ambient_light_energy = 0.7
    e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    env.environment = e
    add_child(env)
    var sun = DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-48, -32, 0)
    sun.light_energy = 1.15
    sun.shadow_enabled = true
    add_child(sun)

func _mat(color: Color) -> StandardMaterial3D:
    var m = StandardMaterial3D.new()
    m.albedo_color = color
    return m

func _box(parent: Node3D, size: Vector3, pos: Vector3, material: Material, collision := true) -> void:
    var body: Node3D
    if collision:
        body = StaticBody3D.new()
    else:
        body = MeshInstance3D.new()
    var mesh = BoxMesh.new()
    mesh.size = size
    if body is MeshInstance3D:
        (body as MeshInstance3D).mesh = mesh
        (body as MeshInstance3D).material_override = material
    else:
        var mi = MeshInstance3D.new()
        mi.mesh = mesh
        mi.material_override = material
        body.add_child(mi)
        var shape = CollisionShape3D.new()
        var box_shape = BoxShape3D.new()
        box_shape.size = size
        shape.shape = box_shape
        body.add_child(shape)
    body.position = pos
    parent.add_child(body)

func _make_city() -> void:
    var ground_mat = _mat(Color(0.20, 0.34, 0.23))
    var road_mat = _mat(Color(0.12, 0.13, 0.15))
    var sidewalk_mat = _mat(Color(0.48, 0.49, 0.46))
    var building_mats = [
        _mat(Color(0.72, 0.67, 0.57)),
        _mat(Color(0.57, 0.65, 0.69)),
        _mat(Color(0.68, 0.58, 0.52)),
        _mat(Color(0.76, 0.74, 0.66))
    ]
    _box(self, Vector3(180, 1, 180), Vector3(0, -0.55, 0), ground_mat)
    _box(self, Vector3(16, 0.12, 150), Vector3(0, 0.02, 0), road_mat, false)
    _box(self, Vector3(150, 0.12, 16), Vector3(0, 0.025, 0), road_mat, false)
    _box(self, Vector3(2.5, 0.18, 150), Vector3(-9.2, 0.08, 0), sidewalk_mat, false)
    _box(self, Vector3(2.5, 0.18, 150), Vector3(9.2, 0.08, 0), sidewalk_mat, false)
    _box(self, Vector3(150, 0.18, 2.5), Vector3(0, 0.08, -9.2), sidewalk_mat, false)
    _box(self, Vector3(150, 0.18, 2.5), Vector3(0, 0.08, 9.2), sidewalk_mat, false)

    var line_mat = _mat(Color(0.92, 0.83, 0.48))
    for z in range(-70, 71, 12):
        _box(self, Vector3(0.22, 0.025, 5), Vector3(0, 0.10, z), line_mat, false)
    for x in range(-70, 71, 12):
        _box(self, Vector3(5, 0.025, 0.22), Vector3(x, 0.10, 0), line_mat, false)

    var rng = RandomNumberGenerator.new()
    rng.seed = 20261227
    for x in [-1, 1]:
        for z in [-1, 1]:
            for i in range(3):
                for j in range(3):
                    var bx = x * (20.0 + i * 15.0)
                    var bz = z * (20.0 + j * 15.0)
                    var h = rng.randf_range(7.0, 18.0)
                    var w = rng.randf_range(8.0, 12.0)
                    var d = rng.randf_range(8.0, 12.0)
                    var mat = building_mats[rng.randi_range(0, building_mats.size()-1)]
                    _box(self, Vector3(w, h, d), Vector3(bx, h/2.0, bz), mat)
                    _box(self, Vector3(1.8, 2.8, 0.12), Vector3(bx, 1.4, bz + d/2.0 + 0.07), _mat(Color(0.16,0.20,0.23)), false)

    for i in range(12):
        var tx = -65.0 + i * 11.5
        _box(self, Vector3(0.7, 3.2, 0.7), Vector3(tx, 1.6, -68), _mat(Color(0.30,0.20,0.12)))
        var crown = MeshInstance3D.new()
        var mesh = SphereMesh.new()
        mesh.radius = 2.1
        mesh.height = 4.2
        crown.mesh = mesh
        crown.material_override = _mat(Color(0.12,0.38,0.18))
        crown.position = Vector3(tx, 4.2, -68)
        add_child(crown)
