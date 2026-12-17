extends Node3D
## Procedural visual stand-in for a 2014 Subaru Levorg VM4.
## All dimensions are approximate meters; project-owned physics remains separate.

const BODY_BLUE := Color(0.018, 0.055, 0.20)
const GLASS := Color(0.018, 0.045, 0.065, 0.88)
const RUBBER := Color(0.012, 0.014, 0.018)
const METAL := Color(0.42, 0.46, 0.50)
const CHROME := Color(0.62, 0.67, 0.72)
const FRONT_Z := -1.38
const REAR_Z := 1.38
const WHEEL_X := 0.79

func _ready() -> void:
	_build_body()
	_build_wheel("wheel-front-left", -WHEEL_X, FRONT_Z)
	_build_wheel("wheel-front-right", WHEEL_X, FRONT_Z)
	_build_wheel("wheel-back-left", -WHEEL_X, REAR_Z)
	_build_wheel("wheel-back-right", WHEEL_X, REAR_Z)

func _build_body() -> void:
	var body := Node3D.new()
	body.name = "body"
	add_child(body)
	# Lower shell, raised shoulder line and long wagon rear overhang.
	_add_box(body, "LowerBody", Vector3(0, 0.66, 0.02), Vector3(1.82, 0.48, 4.38), BODY_BLUE, 0.24, 0.68)
	_add_box(body, "Hood", Vector3(0, 0.91, -1.43), Vector3(1.72, 0.16, 1.20), BODY_BLUE, 0.20, 0.70)
	_add_box(body, "RearDeck", Vector3(0, 0.91, 1.48), Vector3(1.72, 0.17, 1.18), BODY_BLUE, 0.18, 0.68)
	_add_box(body, "Roof", Vector3(0, 1.48, 0.28), Vector3(1.54, 0.16, 1.84), BODY_BLUE, 0.22, 0.66)
	_add_box(body, "Windshield", Vector3(0, 1.20, -0.78), Vector3(1.48, 0.045, 0.78), GLASS, 0.04, 0.14, Vector3(-25, 0, 0))
	_add_box(body, "RearGlass", Vector3(0, 1.19, 1.30), Vector3(1.46, 0.045, 0.68), GLASS, 0.04, 0.14, Vector3(24, 0, 0))
	_add_box(body, "SideGlassLeft", Vector3(-0.775, 1.29, 0.26), Vector3(0.035, 0.40, 1.70), GLASS, 0.03, 0.12)
	_add_box(body, "SideGlassRight", Vector3(0.775, 1.29, 0.26), Vector3(0.035, 0.40, 1.70), GLASS, 0.03, 0.12)
	# Window pillars, side skirts, bumpers and grille.
	for side in [-1.0, 1.0]:
		_add_box(body, "A_Pillar_%s" % side, Vector3(side * 0.77, 1.27, -0.73), Vector3(0.075, 0.53, 0.10), BODY_BLUE, 0.04, 0.50, Vector3(-24, 0, 0))
		_add_box(body, "B_Pillar_%s" % side, Vector3(side * 0.78, 1.28, 0.23), Vector3(0.075, 0.49, 0.10), BODY_BLUE, 0.04, 0.50)
		_add_box(body, "C_Pillar_%s" % side, Vector3(side * 0.77, 1.25, 1.17), Vector3(0.075, 0.49, 0.12), BODY_BLUE, 0.04, 0.50, Vector3(18, 0, 0))
		_add_box(body, "SideSkirt_%s" % side, Vector3(side * 0.88, 0.39, 0.02), Vector3(0.10, 0.13, 2.70), Color(0.018, 0.022, 0.03), 0.04, 0.75)
		_add_box(body, "Mirror_%s" % side, Vector3(side * 0.91, 1.14, -0.73), Vector3(0.20, 0.13, 0.22), BODY_BLUE, 0.06, 0.35)
		_add_box(body, "DoorHandle_%s" % side, Vector3(side * 0.923, 0.88, 0.47), Vector3(0.025, 0.035, 0.16), CHROME, 0.01, 0.30)
	_add_box(body, "FrontBumper", Vector3(0, 0.48, -2.18), Vector3(1.78, 0.24, 0.20), Color(0.025, 0.03, 0.04), 0.08, 0.62)
	_add_box(body, "RearBumper", Vector3(0, 0.48, 2.18), Vector3(1.78, 0.24, 0.20), Color(0.025, 0.03, 0.04), 0.08, 0.62)
	_add_box(body, "Grille", Vector3(0, 0.76, -2.205), Vector3(0.68, 0.22, 0.035), Color(0.012, 0.016, 0.022), 0.025, 0.25)
	_add_box(body, "GrilleBar", Vector3(0, 0.80, -2.23), Vector3(0.66, 0.025, 0.025), CHROME, 0.01, 0.22)
	_add_box(body, "FrontPlate", Vector3(0, 0.53, -2.305), Vector3(0.48, 0.13, 0.025), Color(0.88, 0.89, 0.86), 0.015, 0.55)
	_add_box(body, "RearPlate", Vector3(0, 0.58, 2.245), Vector3(0.48, 0.13, 0.025), Color(0.88, 0.89, 0.86), 0.015, 0.55)
	_add_plate_text(body, "FrontPlateText", Vector3(0, 0.53, -2.322), Vector3(0, PI, 0))
	_add_plate_text(body, "RearPlateText", Vector3(0, 0.58, 2.262), Vector3.ZERO)
	_add_box(body, "FrontBadge", Vector3(0, 0.79, -2.255), Vector3(0.18, 0.095, 0.028), Color(0.035, 0.10, 0.24), 0.025, 0.22)
	# Headlights and tail lamps, emissive but modest for mobile rendering.
	var head := _emissive_material(Color(0.78, 0.88, 1.0), 1.5)
	var tail := _emissive_material(Color(0.8, 0.018, 0.025), 0.9)
	for side in [-1.0, 1.0]:
		_add_box(body, "Headlamp_%s" % side, Vector3(side * 0.61, 0.88, -2.205), Vector3(0.46, 0.16, 0.055), head, 0.045, 0.08)
		_add_box(body, "TailLamp_%s" % side, Vector3(side * 0.64, 0.91, 2.205), Vector3(0.34, 0.22, 0.06), tail, 0.04, 0.08)
		_add_box(body, "FogLamp_%s" % side, Vector3(side * 0.66, 0.49, -2.22), Vector3(0.16, 0.075, 0.035), head, 0.025, 0.08)
	# Roof rails and rear spoiler.
	for side in [-1.0, 1.0]:
		_add_box(body, "RoofRail_%s" % side, Vector3(side * 0.60, 1.59, 0.35), Vector3(0.045, 0.06, 1.48), METAL, 0.02, 0.36)
	_add_box(body, "RearSpoiler", Vector3(0, 1.40, 2.00), Vector3(1.48, 0.07, 0.24), BODY_BLUE, 0.04, 0.32)
	_add_box(body, "ExhaustLeft", Vector3(-0.57, 0.34, 2.20), Vector3(0.18, 0.09, 0.12), CHROME, 0.04, 0.28)
	_add_box(body, "ExhaustRight", Vector3(0.57, 0.34, 2.20), Vector3(0.18, 0.09, 0.12), CHROME, 0.04, 0.28)

func _build_wheel(node_name: String, x: float, z: float) -> void:
	var pivot := Node3D.new()
	pivot.name = node_name
	pivot.position = Vector3(x, 0.34, z)
	add_child(pivot)
	var tire := MeshInstance3D.new()
	tire.name = "Tire"
	var tire_mesh := CylinderMesh.new()
	tire_mesh.top_radius = 0.335
	tire_mesh.bottom_radius = 0.335
	tire_mesh.height = 0.225
	tire.mesh = tire_mesh
	tire.rotation_degrees.z = 90
	tire.material_override = _material(RUBBER, 0.0, 0.94)
	pivot.add_child(tire)
	var rim := MeshInstance3D.new()
	rim.name = "AlloyRim"
	var rim_mesh := CylinderMesh.new()
	rim_mesh.top_radius = 0.235
	rim_mesh.bottom_radius = 0.235
	rim_mesh.height = 0.235
	rim.mesh = rim_mesh
	rim.rotation_degrees.z = 90
	rim.material_override = _material(Color(0.34, 0.38, 0.43), 0.78, 0.28)
	pivot.add_child(rim)
	var hub := MeshInstance3D.new()
	hub.name = "Hub"
	var hub_mesh := CylinderMesh.new()
	hub_mesh.top_radius = 0.075
	hub_mesh.bottom_radius = 0.075
	hub_mesh.height = 0.245
	hub.mesh = hub_mesh
	hub.rotation_degrees.z = 90
	hub.material_override = _material(CHROME, 0.82, 0.22)
	pivot.add_child(hub)
	for spoke in range(5):
		var bar := MeshInstance3D.new()
		bar.name = "Spoke_%d" % spoke
		var bar_mesh := BoxMesh.new()
		bar_mesh.size = Vector3(0.035, 0.30, 0.045)
		bar.mesh = bar_mesh
		bar.position = Vector3(0, 0, 0)
		bar.rotation_degrees = Vector3(0, 0, float(spoke) * 72.0)
		bar.material_override = _material(Color(0.68, 0.72, 0.77), 0.85, 0.23)
		pivot.add_child(bar)

func _add_box(parent: Node3D, node_name: String, pos: Vector3, size: Vector3, color: Variant, bevel: float, roughness: float, rotation_deg: Vector3 = Vector3.ZERO) -> void:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	var box := BoxMesh.new()
	box.size = size
	if color is StandardMaterial3D:
		box.material = color
	else:
		box.material = _material(color as Color, 0.62 if color == BODY_BLUE else 0.12, roughness)
	mesh_instance.mesh = box
	mesh_instance.position = pos
	mesh_instance.rotation_degrees = rotation_deg
	parent.add_child(mesh_instance)

func _material(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = metallic
	mat.roughness = roughness
	return mat

func _emissive_material(color: Color, energy: float) -> StandardMaterial3D:
	var mat := _material(color, 0.05, 0.22)
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	return mat


func _add_plate_text(parent: Node3D, node_name: String, pos: Vector3, rotation: Vector3) -> void:
	var label := MeshInstance3D.new()
	label.name = node_name
	var text_mesh := TextMesh.new()
	text_mesh.text = "Р490ОК 125"
	text_mesh.font_size = 32
	text_mesh.pixel_size = 0.0018
	text_mesh.depth = 0.002
	text_mesh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text_mesh.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	text_mesh.material = _material(Color(0.025, 0.03, 0.035), 0.0, 0.6)
	label.mesh = text_mesh
	label.position = pos
	label.rotation = rotation
	parent.add_child(label)
