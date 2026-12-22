extends Node3D
## The green hall: a dim bar room wrapped around the lit table. Parquet floor,
## near-black walls, a back bar with lit shelves, vintage script banners, and a
## row of turquoise pendant lamps burning over the cloth.
##
## Built procedurally so the vibe numbers stay in one readable place. This is
## pure set dressing — nothing here touches the physics table or the match
## logic, and every mesh is decoration the cameras can walk their eyes past.

# --- room shell -----------------------------------------------------------------
const FLOOR_Y := -0.80                     # cloth sits at y=0; a 9ft table stands ~0.8 m
const CEIL_Y := 3.10
const ROOM_X0 := -3.6
const ROOM_X1 := 6.1
const ROOM_Z0 := -4.6
const ROOM_Z1 := 3.3

# --- pendant lamps ---------------------------------------------------------------
const LAMP_XS := [0.50, 1.27, 2.04]        # a row along the table's long axis
const LAMP_Z := -0.635                     # the table centreline
const SHADE_Y := 1.05                      # shade centre, ~1 m over the cloth
const LAMP_GLOW := Color(1.0, 0.96, 0.82)      # warm ivory lamp light; the felt supplies the green
const SHADE_GLOW := Color(0.05, 0.42, 0.33)    # emissive shade body
const BULB_GLOW := Color(1.0, 3.0, 2.2)         # HDR core; just over the bloom threshold
const SPOT_ENERGY := 1.4
const SPOT_ANGLE := 68.0

# --- surfaces --------------------------------------------------------------------
const WALL := Color(0.030, 0.042, 0.036)
const CEILING := Color(0.016, 0.020, 0.018)
const MAT := Color(0.012, 0.014, 0.013)
const DARK_WOOD := Color(0.070, 0.045, 0.028)
const COUNTER_TOP := Color(0.050, 0.036, 0.026)
const BAR_GLOW := Color(1.00, 0.72, 0.44)

const PARQUET := preload("res://assets/textures/hall/parquet.png")
const BANNER_TEX := preload("res://assets/textures/hall/banner_zold_terem.png")
const BARFRONT_TEX := preload("res://assets/textures/hall/barfront_zold_terem.png")
const SIGN_TEX := preload("res://assets/textures/hall/sign_citrom.png")
const FLOOR_SHADER := preload("res://scenes/hall/hall_floor.gdshader")


func _ready() -> void:
	_build_shell()
	_build_mat()
	_build_bar()
	_build_signage()
	_build_lamps()


# --- helpers ---------------------------------------------------------------------

func _plain(albedo: Color, roughness := 0.85, metallic := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = roughness
	m.metallic = metallic
	return m


func _box(size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = material
	mi.position = at
	add_child(mi)
	return mi


func _plane(size: Vector2, at: Vector3, material: Material) -> MeshInstance3D:
	## A PlaneMesh rotated to stand upright and face -Z (toward the table),
	## texture kept vertical. Used for wall banners and the bar front.
	var mi := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = material
	mi.position = at
	# Empirically (plane test + debug renders): from a camera on the -Z side this
	# is the only upright, un-mirrored, visible option. (-90,0,0) renders mirrored,
	# (-90,0,180) faces away and gets culled.
	mi.rotation_degrees = Vector3(90.0, 0.0, 180.0)
	add_child(mi)
	return mi


func _cylinder(top_r: float, bottom_r: float, height: float, at: Vector3, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_r
	mesh.bottom_radius = bottom_r
	mesh.height = height
	mesh.radial_segments = 12
	mi.mesh = mesh
	mi.material_override = material
	mi.position = at
	add_child(mi)
	return mi


func _disc(radius: float, at: Vector3, squash: float, material: Material) -> MeshInstance3D:
	## A flattened sphere — one tier of the pendant shade's stacked-saucer shape.
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 24
	mesh.rings = 12
	mi.mesh = mesh
	mi.material_override = material
	mi.position = at
	mi.scale = Vector3(1.0, squash, 1.0)
	add_child(mi)
	return mi


# --- room shell ------------------------------------------------------------------

func _build_shell() -> void:
	var cx := (ROOM_X0 + ROOM_X1) * 0.5
	var cz := (ROOM_Z0 + ROOM_Z1) * 0.5
	var width := ROOM_X1 - ROOM_X0
	var depth := ROOM_Z1 - ROOM_Z0
	var wall_h := CEIL_Y - FLOOR_Y
	var wall_mid := (FLOOR_Y + CEIL_Y) * 0.5

	# floor: parquet, tiled through the shader
	var floor_mi := MeshInstance3D.new()
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(width, depth)
	floor_mi.mesh = floor_mesh
	var floor_mat := ShaderMaterial.new()
	floor_mat.shader = FLOOR_SHADER
	floor_mat.set_shader_parameter("albedo_tex", PARQUET)
	floor_mat.set_shader_parameter("tiling", Vector2(width * 0.74, depth * 0.74))
	floor_mi.material_override = floor_mat
	floor_mi.position = Vector3(cx, FLOOR_Y, cz)
	add_child(floor_mi)

	# ceiling, facing down
	var ceil_mi := MeshInstance3D.new()
	var ceil_mesh := PlaneMesh.new()
	ceil_mesh.size = Vector2(width, depth)
	ceil_mi.mesh = ceil_mesh
	ceil_mi.material_override = _plain(CEILING, 0.95)
	ceil_mi.position = Vector3(cx, CEIL_Y, cz)
	ceil_mi.rotation_degrees = Vector3(180.0, 0.0, 0.0)
	add_child(ceil_mi)

	var wall_mat := _plain(WALL, 0.92)
	_box(Vector3(width, wall_h, 0.2), Vector3(cx, wall_mid, ROOM_Z1 + 0.1), wall_mat)  # back
	_box(Vector3(width, wall_h, 0.2), Vector3(cx, wall_mid, ROOM_Z0 - 0.1), wall_mat)  # front
	_box(Vector3(0.2, wall_h, depth), Vector3(ROOM_X0 - 0.1, wall_mid, cz), wall_mat)  # left
	_box(Vector3(0.2, wall_h, depth), Vector3(ROOM_X1 + 0.1, wall_mid, cz), wall_mat)  # right


func _build_mat() -> void:
	# the dark mat the table stands on
	_box(Vector3(4.1, 0.024, 2.9), Vector3(1.27, FLOOR_Y + 0.012, -0.635), _plain(MAT, 0.9))


# --- the bar ---------------------------------------------------------------------

func _build_bar() -> void:
	var wood := _plain(DARK_WOOD, 0.7)
	# back-bar panel against the back wall
	_box(Vector3(5.4, 2.5, 0.12), Vector3(1.27, 0.45, ROOM_Z1 - 0.08), wood)
	# two shelves
	_box(Vector3(5.0, 0.04, 0.30), Vector3(1.27, 0.15, ROOM_Z1 - 0.30), wood)
	_box(Vector3(5.0, 0.04, 0.30), Vector3(1.27, 0.85, ROOM_Z1 - 0.30), wood)
	# bottles on the shelves — dark glass, varied tones
	var glass := [
		_plain(Color(0.07, 0.16, 0.08), 0.15),
		_plain(Color(0.30, 0.15, 0.05), 0.15),
		_plain(Color(0.08, 0.13, 0.16), 0.15),
	]
	var xs := [0.10, 0.45, 0.80, 1.70, 2.05, 2.40]
	for i in range(xs.size()):
		_cylinder(0.030, 0.036, 0.28, Vector3(xs[i], 1.01, ROOM_Z1 - 0.30), glass[i % glass.size()])
	for i in range(3):
		_cylinder(0.030, 0.036, 0.28, Vector3(0.30 + i * 0.97, 0.31, ROOM_Z1 - 0.30), glass[(i + 1) % glass.size()])

	# warm glow strip behind the shelves — a subdued backlight, not a panel
	var strip := StandardMaterial3D.new()
	strip.albedo_color = Color(0.02, 0.012, 0.008)
	strip.emission_enabled = true
	strip.emission = Color(1.0, 0.50, 0.26)
	strip.emission_energy_multiplier = 0.18
	_box(Vector3(4.6, 1.15, 0.02), Vector3(1.27, 0.50, ROOM_Z1 - 0.16), strip)

	# the counter itself
	_box(Vector3(5.4, 1.05, 0.7), Vector3(1.27, -0.275, 2.55), _plain(Color(0.085, 0.055, 0.034), 0.7))
	_box(Vector3(5.6, 0.05, 0.85), Vector3(1.27, 0.275, 2.55), _plain(COUNTER_TOP, 0.35))

	# lit script wordmark on the counter front, facing the table
	var front := StandardMaterial3D.new()
	front.albedo_texture = BARFRONT_TEX
	front.albedo_color = Color(0.55, 0.50, 0.42)
	front.emission_enabled = true
	front.emission = Color(0.035, 0.035, 0.032)
	front.emission_texture = BARFRONT_TEX
	_plane(Vector2(5.4, 1.05), Vector3(1.27, -0.275, 2.199), front)

	# warm washes so the bar reads lit against the dark: one in front of the
	# counter washing the floor and wordmark, one raking down the shelf bottles.
	var bar_spot := SpotLight3D.new()
	bar_spot.position = Vector3(1.27, 2.40, 1.85)
	bar_spot.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	bar_spot.light_color = BAR_GLOW
	bar_spot.light_energy = 2.5
	bar_spot.spot_angle = 74.0
	bar_spot.spot_range = 7.0
	add_child(bar_spot)

	var shelf_spot := SpotLight3D.new()
	shelf_spot.position = Vector3(1.27, 2.55, 2.95)
	shelf_spot.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	shelf_spot.light_color = BAR_GLOW
	shelf_spot.light_energy = 2.0
	shelf_spot.spot_angle = 50.0
	shelf_spot.spot_range = 4.5
	add_child(shelf_spot)


# --- signage ---------------------------------------------------------------------

func _build_signage() -> void:
	# two script banners above the back bar, plus the soda sign off to one side
	for x in [0.30, 2.75]:
		var m := StandardMaterial3D.new()
		m.albedo_texture = BANNER_TEX
		m.albedo_color = Color(0.55, 0.50, 0.42)
		m.emission_enabled = true
		m.emission = Color(0.02, 0.022, 0.02)
		m.emission_texture = BANNER_TEX
		_plane(Vector2(2.0, 0.62), Vector3(x, 2.05, ROOM_Z1 - 0.06), m)

	var sign_mat := StandardMaterial3D.new()
	sign_mat.albedo_texture = SIGN_TEX
	sign_mat.albedo_color = Color(0.60, 0.55, 0.48)
	sign_mat.emission_enabled = true
	sign_mat.emission = Color(0.03, 0.028, 0.026)
	sign_mat.emission_texture = SIGN_TEX
	_plane(Vector2(1.4, 0.5), Vector3(4.9, 1.9, ROOM_Z1 - 0.06), sign_mat)


# --- pendant lamps ----------------------------------------------------------------

func _build_lamps() -> void:
	var cord_mat := _plain(Color(0.02, 0.025, 0.022), 0.6)
	var shade_mat := StandardMaterial3D.new()
	shade_mat.albedo_color = Color(0.03, 0.09, 0.075)
	shade_mat.metallic = 0.55
	shade_mat.roughness = 0.4
	shade_mat.emission_enabled = true
	shade_mat.emission = SHADE_GLOW
	shade_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bulb_mat.albedo_color = BULB_GLOW

	var cord_h := CEIL_Y - (SHADE_Y + 0.12)
	for x in LAMP_XS:
		# cord from the ceiling down to the shade
		_cylinder(0.006, 0.006, cord_h, Vector3(x, (CEIL_Y + SHADE_Y + 0.12) * 0.5, LAMP_Z), cord_mat)
		# the tiered mushroom shade: two open flares with hard rims
		var up := MeshInstance3D.new()
		var up_mesh := CylinderMesh.new()
		up_mesh.top_radius = 0.05
		up_mesh.bottom_radius = 0.13
		up_mesh.height = 0.09
		up_mesh.cap_bottom = false
		up.mesh = up_mesh
		up.material_override = shade_mat
		up.position = Vector3(x, SHADE_Y + 0.045, LAMP_Z)
		add_child(up)
		var low := MeshInstance3D.new()
		var low_mesh := CylinderMesh.new()
		low_mesh.top_radius = 0.13
		low_mesh.bottom_radius = 0.20
		low_mesh.height = 0.075
		low_mesh.cap_top = false
		low_mesh.cap_bottom = false
		low.mesh = low_mesh
		low.material_override = shade_mat
		low.position = Vector3(x, SHADE_Y - 0.0375, LAMP_Z)
		add_child(low)
		# the hot core the bloom turns into a glow
		var bulb := MeshInstance3D.new()
		var bulb_mesh := SphereMesh.new()
		bulb_mesh.radius = 0.05
		bulb_mesh.height = 0.10
		bulb.mesh = bulb_mesh
		bulb.material_override = bulb_mat
		bulb.position = Vector3(x, SHADE_Y - 0.10, LAMP_Z)
		add_child(bulb)
		# and the light itself, straight down over the cloth
		var spot := SpotLight3D.new()
		spot.position = Vector3(x, SHADE_Y - 0.12, LAMP_Z)
		spot.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		spot.light_color = LAMP_GLOW
		spot.light_energy = SPOT_ENERGY
		spot.spot_angle = SPOT_ANGLE
		spot.spot_range = 6.0
		spot.shadow_enabled = true
		add_child(spot)