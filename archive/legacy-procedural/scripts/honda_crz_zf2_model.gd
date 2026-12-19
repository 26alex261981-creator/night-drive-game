extends Node3D
## Procedural visual block-out of a 2013 Honda CR-Z ZF2 facelift.\n## Factory paint target: Honda B584P Deep Sapphire Blue II Metallic.\n## Registration: Т717СЕ 125.
## Approximate meter-scale dimensions; physics is supplied by VehicleController.

const PAINT := Color("#001E40")
const GLASS := Color(0.012, 0.032, 0.052)
const DARK := Color(0.018, 0.022, 0.029)
const RUBBER := Color(0.012, 0.014, 0.017)
const ALLOY := Color(0.55, 0.60, 0.66)
const FRONT_Z := -1.16
const REAR_Z := 1.16
const WHEEL_X := 0.755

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
	# Compact 2+2 fastback coupe: short rear, low nose and tapered roof.
	_add_curved_shell(body, "MainShell", [
		Vector4(-1.98, 0.72, 0.73, 0.84), Vector4(-1.55, 0.82, 0.80, 0.88),
		Vector4(-0.92, 0.88, 0.83, 0.91), Vector4(0.0, 0.89, 0.83, 0.91),
		Vector4(0.92, 0.86, 0.81, 0.89), Vector4(1.58, 0.80, 0.77, 0.86),
		Vector4(1.98, 0.70, 0.70, 0.82)
	], PAINT)
	_add_box(body, "FrontHood", Vector3(0, 0.86, -1.25), Vector3(1.66, 0.14, 1.10), PAINT, 0.15, 0.58)
	_add_box(body, "FrontFascia", Vector3(0, 0.58, -1.98), Vector3(1.70, 0.26, 0.16), DARK, 0.07, 0.60)
	_add_box(body, "RearBumper", Vector3(0, 0.48, 1.98), Vector3(1.72, 0.24, 0.16), DARK, 0.07, 0.62)
	_add_box(body, "Roof", Vector3(0, 1.40, 0.10), Vector3(1.48, 0.14, 1.38), PAINT, 0.18, 0.55)
	_add_box(body, "Windshield", Vector3(0, 1.12, -0.70), Vector3(1.43, 0.045, 0.72), GLASS, 0.03, 0.12, Vector3(-31, 0, 0))
	_add_box(body, "RearHatchGlass", Vector3(0, 1.12, 1.08), Vector3(1.40, 0.045, 0.82), GLASS, 0.03, 0.12, Vector3(31, 0, 0))
	_add_box(body, "RearDeck", Vector3(0, 0.91, 1.60), Vector3(1.60, 0.12, 0.56), PAINT, 0.12, 0.58)
	for side in [-1.0, 1.0]:
		_add_box(body, "SideWindow_%s" % side, Vector3(side * 0.748, 1.22, 0.12), Vector3(0.035, 0.34, 1.40), GLASS, 0.02, 0.12)
		_add_box(body, "A_Pillar_%s" % side, Vector3(side * 0.73, 1.16, -0.70), Vector3(0.075, 0.48, 0.10), PAINT, 0.03, 0.48, Vector3(-29, 0, 0))
		_add_box(body, "C_Pillar_%s" % side, Vector3(side * 0.73, 1.17, 0.92), Vector3(0.08, 0.46, 0.12), PAINT, 0.03, 0.48, Vector3(28, 0, 0))
		_add_box(body, "Door_%s" % side, Vector3(side * 0.888, 0.73, 0.12), Vector3(0.025, 0.30, 1.18), PAINT, 0.01, 0.58)
		_add_box(body, "DoorHandle_%s" % side, Vector3(side * 0.91, 0.86, 0.42), Vector3(0.025, 0.035, 0.14), ALLOY, 0.01, 0.26)
		_add_box(body, "Mirror_%s" % side, Vector3(side * 0.89, 1.08, -0.70), Vector3(0.18, 0.12, 0.20), PAINT, 0.05, 0.32)
		_add_box(body, "SideSkirt_%s" % side, Vector3(side * 0.86, 0.39, 0.0), Vector3(0.10, 0.12, 2.38), DARK, 0.03, 0.68)
	# Facelift nose: wide central intake and slim swept lamp blocks.
	_add_box(body, "UpperGrille", Vector3(0, 0.78, -2.075), Vector3(0.74, 0.12, 0.035), DARK, 0.02, 0.28)
	_add_box(body, "LowerIntake", Vector3(0, 0.56, -2.075), Vector3(0.92, 0.14, 0.04), DARK, 0.025, 0.32)
	_add_box(body, "GrilleAccent", Vector3(0, 0.80, -2.10), Vector3(0.46, 0.025, 0.02), ALLOY, 0.01, 0.22)
	var head := _emissive_material(Color(0.76, 0.88, 1.0), 1.4)
	var tail := _emissive_material(Color(0.82, 0.025, 0.035), 1.0)
	for side in [-1.0, 1.0]:
		_add_box(body, "Headlamp_%s" % side, Vector3(side * 0.59, 0.84, -2.08), Vector3(0.48, 0.11, 0.055), head, 0.035, 0.08, Vector3(0, 0, side * -7.0))
		_add_box(body, "TailLamp_%s" % side, Vector3(side * 0.61, 0.88, 2.01), Vector3(0.36, 0.15, 0.06), tail, 0.03, 0.08)
		_add_box(body, "FogLamp_%s" % side, Vector3(side * 0.67, 0.52, -2.08), Vector3(0.13, 0.07, 0.035), head, 0.02, 0.08)
	# Split rear hatch detail, roof spoiler and central high stop lamp.
	_add_box(body, "RearGlassDivider", Vector3(0, 1.12, 1.47), Vector3(1.38, 0.035, 0.045), DARK, 0.01, 0.42)
	_add_box(body, "RoofSpoiler", Vector3(0, 1.36, 1.78), Vector3(1.34, 0.075, 0.22), PAINT, 0.035, 0.32)
	_add_box(body, "HighStopLamp", Vector3(0, 1.39, 1.90), Vector3(0.42, 0.025, 0.025), tail, 0.01, 0.08)
	_add_box(body, "FrontPlate", Vector3(0, 0.48, -2.09), Vector3(0.45, 0.12, 0.025), Color(0.88, 0.89, 0.86), 0.01, 0.52)
	_add_box(body, "RearPlate", Vector3(0, 0.56, 2.075), Vector3(0.45, 0.12, 0.025), Color(0.88, 0.89, 0.86), 0.01, 0.52)
	_add_plate_text(body, "FrontPlateText", Vector3(0, 0.48, -2.108), Vector3(0, PI, 0))
	_add_plate_text(body, "RearPlateText", Vector3(0, 0.56, 2.093), Vector3.ZERO)
	_add_box(body, "Exhaust", Vector3(0.55, 0.34, 2.04), Vector3(0.16, 0.08, 0.12), ALLOY, 0.035, 0.25)


	# Coupe-specific bonnet creases, beltline trim and rear diffuser details.
	for side in [-1.0, 1.0]:
		_add_box(body, "HoodCrease_%s" % side, Vector3(side * 0.50, 0.944, -1.24), Vector3(0.018, 0.012, 0.91), _material(Color(0.015, 0.045, 0.085), 0.78, 0.24), 0.008, 0.24)
		_add_box(body, "DoorCharacterLine_%s" % side, Vector3(side * 0.904, 0.72, 0.12), Vector3(0.012, 0.018, 1.12), _material(Color(0.025, 0.055, 0.095), 0.72, 0.28), 0.008, 0.28)
		_add_box(body, "WindowBeltTrim_%s" % side, Vector3(side * 0.766, 1.055, 0.10), Vector3(0.024, 0.022, 1.35), ALLOY, 0.006, 0.28)
	for index in range(4):
		_add_box(body, "LowerGrilleSlat_%d" % index, Vector3(0, 0.515 + float(index) * 0.026, -2.105), Vector3(0.72, 0.009, 0.018), ALLOY, 0.003, 0.30)
	_add_box(body, "RearDiffuser", Vector3(0, 0.34, 1.96), Vector3(1.22, 0.075, 0.10), DARK, 0.02, 0.72)

	_build_interior(body)

func _build_interior(parent: Node3D) -> void:
	# Right-hand-drive cabin: dashboard, front seats, rear bench and steering wheel.
	var interior := _material(Color(0.025, 0.030, 0.038), 0.08, 0.78)
	var seat_material := _material(Color(0.055, 0.062, 0.072), 0.02, 0.88)
	_add_box(parent, "Dashboard", Vector3(0, 1.00, -0.79), Vector3(1.38, 0.22, 0.34), interior, 0.06, 0.78)
	_add_box(parent, "CenterConsole", Vector3(0, 0.91, -0.12), Vector3(0.30, 0.22, 0.82), interior, 0.05, 0.78)
	for side in [-0.37, 0.37]:
		_add_box(parent, "FrontSeatCushion_%s" % side, Vector3(side, 0.78, 0.18), Vector3(0.50, 0.16, 0.58), seat_material, 0.07, 0.88)
		_add_box(parent, "FrontSeatBack_%s" % side, Vector3(side, 1.03, 0.43), Vector3(0.48, 0.56, 0.16), seat_material, 0.07, 0.88, Vector3(-8, 0, 0))
		_add_box(parent, "FrontHeadrest_%s" % side, Vector3(side, 1.37, 0.47), Vector3(0.24, 0.19, 0.13), seat_material, 0.06, 0.88)
	_add_box(parent, "RearBench", Vector3(0, 0.79, 1.22), Vector3(1.22, 0.18, 0.48), seat_material, 0.08, 0.88)
	_add_box(parent, "RearSeatBack", Vector3(0, 1.02, 1.43), Vector3(1.20, 0.43, 0.15), seat_material, 0.07, 0.88)
	var steering_ring := MeshInstance3D.new()
	steering_ring.name = "SteeringWheel"
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.125
	ring_mesh.outer_radius = 0.155
	steering_ring.mesh = ring_mesh
	steering_ring.position = Vector3(0.37, 1.15, -0.47)
	steering_ring.rotation_degrees.x = 90
	steering_ring.material_override = _material(Color(0.07, 0.075, 0.085), 0.28, 0.48)
	parent.add_child(steering_ring)
	_add_box(parent, "SteeringColumn", Vector3(0.37, 1.08, -0.40), Vector3(0.07, 0.07, 0.20), interior, 0.02, 0.7)
	_add_box(parent, "InstrumentCluster", Vector3(0.37, 1.12, -0.78), Vector3(0.40, 0.11, 0.08), _material(Color(0.012, 0.018, 0.025), 0.18, 0.3), 0.025, 0.3)

func _add_curved_shell(parent: Node3D, node_name: String, sections: Array, paint: Color) -> void:
	# Smooth cross-section loft: rounded shoulders and a narrower upper body instead of a single box.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(sections.size() - 1):
		var first: Vector4 = sections[i]
		var second: Vector4 = sections[i + 1]
		var profile_a := _shell_profile(first)
		var profile_b := _shell_profile(second)
		for j in range(profile_a.size()):
			var next_j := (j + 1) % profile_a.size()
			var a := Vector3(profile_a[j].x, profile_a[j].y, first.x)
			var b := Vector3(profile_a[next_j].x, profile_a[next_j].y, first.x)
			var c := Vector3(profile_b[next_j].x, profile_b[next_j].y, second.x)
			var d := Vector3(profile_b[j].x, profile_b[j].y, second.x)
			surface.add_vertex(a)
			surface.add_vertex(b)
			surface.add_vertex(c)
			surface.add_vertex(a)
			surface.add_vertex(c)
			surface.add_vertex(d)
	surface.generate_normals()
	var mesh := surface.commit()
	mesh.surface_set_material(0, _material(paint, 0.72, 0.27))
	var shell := MeshInstance3D.new()
	shell.name = node_name
	shell.mesh = mesh
	parent.add_child(shell)

func _shell_profile(section: Vector4) -> PackedVector2Array:
	var width := section.y
	var shoulder := section.z
	var top := section.w
	return PackedVector2Array([
		Vector2(-width, 0.40), Vector2(-width, 0.63),
		Vector2(-width * 0.96, shoulder), Vector2(-width * 0.78, top),
		Vector2(-width * 0.50, top + 0.025), Vector2(width * 0.50, top + 0.025),
		Vector2(width * 0.78, top), Vector2(width * 0.96, shoulder),
		Vector2(width, 0.63), Vector2(width, 0.40),
		Vector2(width * 0.74, 0.36), Vector2(-width * 0.74, 0.36)
	])

func _build_wheel(node_name: String, x: float, z: float) -> void:
	var pivot := Node3D.new()
	pivot.name = node_name
	pivot.position = Vector3(x, 0.34, z)
	add_child(pivot)
	var tire := MeshInstance3D.new()
	tire.name = "Tire"
	var tire_mesh := CylinderMesh.new()
	tire_mesh.top_radius = 0.315
	tire_mesh.bottom_radius = 0.315
	tire_mesh.height = 0.21
	tire.mesh = tire_mesh
	tire.rotation_degrees.z = 90
	tire.material_override = _material(RUBBER, 0.0, 0.94)
	pivot.add_child(tire)
	var rim := MeshInstance3D.new()
	rim.name = "AlloyRim"
	var rim_mesh := CylinderMesh.new()
	rim_mesh.top_radius = 0.225
	rim_mesh.bottom_radius = 0.225
	rim_mesh.height = 0.22
	rim.mesh = rim_mesh
	rim.rotation_degrees.z = 90
	rim.material_override = _material(ALLOY, 0.82, 0.24)
	pivot.add_child(rim)
	var brake_disc := MeshInstance3D.new()
	brake_disc.name = "BrakeDisc"
	var disc_mesh := CylinderMesh.new()
	disc_mesh.top_radius = 0.175
	disc_mesh.bottom_radius = 0.175
	disc_mesh.height = 0.025
	brake_disc.mesh = disc_mesh
	brake_disc.rotation_degrees.z = 90
	brake_disc.material_override = _material(Color(0.24, 0.26, 0.29), 0.82, 0.34)
	pivot.add_child(brake_disc)
	var caliper := MeshInstance3D.new()
	caliper.name = "BrakeCaliper"
	var caliper_mesh := BoxMesh.new()
	caliper_mesh.size = Vector3(0.075, 0.17, 0.095)
	caliper.mesh = caliper_mesh
	caliper.position = Vector3(0.035, 0.075, 0.16)
	caliper.material_override = _material(Color(0.48, 0.055, 0.035), 0.42, 0.38)
	pivot.add_child(caliper)
	var hub := MeshInstance3D.new()
	hub.name = "Hub"
	var hub_mesh := CylinderMesh.new()
	hub_mesh.top_radius = 0.065
	hub_mesh.bottom_radius = 0.065
	hub_mesh.height = 0.23
	hub.mesh = hub_mesh
	hub.rotation_degrees.z = 90
	hub.material_override = _material(ALLOY, 0.82, 0.22)
	pivot.add_child(hub)
	for spoke in range(5):
		var bar := MeshInstance3D.new()
		bar.name = "Spoke_%d" % spoke
		var bar_mesh := BoxMesh.new()
		bar_mesh.size = Vector3(0.032, 0.27, 0.04)
		bar.mesh = bar_mesh
		bar.rotation_degrees.x = float(spoke) * 72.0
		bar.material_override = _material(Color(0.72, 0.76, 0.80), 0.86, 0.22)
		pivot.add_child(bar)

func _add_box(parent: Node3D, node_name: String, pos: Vector3, size: Vector3, color: Variant, bevel: float, roughness: float, rotation_deg: Vector3 = Vector3.ZERO) -> void:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = node_name
	var box := BoxMesh.new()
	box.size = size
	if color is StandardMaterial3D:
		box.material = color
	else:
		box.material = _material(color as Color, 0.76 if color == PAINT else 0.12, 0.24 if color == PAINT else roughness)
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
	text_mesh.text = "Т717СЕ 125"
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
