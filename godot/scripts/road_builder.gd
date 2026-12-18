extends RefCounted
class_name RoadBuilder

const SHOULDER_WIDTH := 1.25
const MARKING_Y := 0.035
const SHOULDER_Y := 0.012

static func build_road(points: PackedVector3Array, road_width: float, surface_y: float, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = "RoadSurface"
	if points.size() < 2:
		return instance

	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_width := road_width * 0.5

	for i in range(points.size() - 1):
		var tangent := _segment_tangent(points, i)
		if tangent.length_squared() < 0.0001:
			continue
		var side := Vector3(-tangent.z, 0.0, tangent.x)
		var a := points[i] + Vector3.UP * surface_y
		var b := points[i + 1] + Vector3.UP * surface_y
		_append_quad(surface,
			a - side * half_width,
			a + side * half_width,
			b - side * half_width,
			b + side * half_width,
			false)

	surface.generate_normals()
	instance.mesh = surface.commit()
	instance.material_override = material
	return instance


## Adds shoulders, continuous edge lines, a broken centre line and simple roadside
## delineator posts. The details share the canonical route points and remain visual-only;
## the main road and DEM continue to provide collision.
static func add_road_details(points: PackedVector3Array, road_width: float, parent: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "RoadDetails"
	parent.add_child(root)
	if points.size() < 2:
		return root

	var half_width := road_width * 0.5
	var shoulder_material := StandardMaterial3D.new()
	shoulder_material.albedo_color = Color(0.19, 0.19, 0.17)
	shoulder_material.roughness = 1.0

	var marking_material := StandardMaterial3D.new()
	marking_material.albedo_color = Color(0.82, 0.83, 0.79)
	marking_material.roughness = 0.88

	_add_offset_strip(points, half_width, half_width + SHOULDER_WIDTH, SHOULDER_Y, shoulder_material, root, false)
	_add_offset_strip(points, -half_width, -half_width - SHOULDER_WIDTH, SHOULDER_Y, shoulder_material, root, true)

	# Narrow solid edge lines, set slightly in from the asphalt edge.
	_add_offset_strip(points, half_width - 0.34, half_width - 0.22, MARKING_Y, marking_material, root, false)
	_add_offset_strip(points, -half_width + 0.34, -half_width + 0.22, MARKING_Y, marking_material, root, true)
	_add_broken_center_line(points, MARKING_Y, marking_material, root)
	_add_delineators(points, half_width + 0.82, root)
	return root


static func _segment_tangent(points: PackedVector3Array, index: int) -> Vector3:
	var previous := points[maxi(index - 1, 0)]
	var following := points[mini(index + 2, points.size() - 1)]
	var tangent := following - previous
	tangent.y = 0.0
	if tangent.length_squared() < 0.0001:
		tangent = points[index + 1] - points[index]
		tangent.y = 0.0
	return tangent.normalized()


static func _append_quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, reverse: bool) -> void:
	if reverse:
		surface.add_vertex(a)
		surface.add_vertex(c)
		surface.add_vertex(b)
		surface.add_vertex(b)
		surface.add_vertex(c)
		surface.add_vertex(d)
	else:
		surface.add_vertex(a)
		surface.add_vertex(b)
		surface.add_vertex(c)
		surface.add_vertex(b)
		surface.add_vertex(d)
		surface.add_vertex(c)


static func _add_offset_strip(points: PackedVector3Array, inner_offset: float, outer_offset: float, y_offset: float, material: Material, parent: Node, reverse: bool) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(points.size() - 1):
		var tangent := _segment_tangent(points, i)
		if tangent.length_squared() < 0.0001:
			continue
		var side := Vector3(-tangent.z, 0.0, tangent.x)
		var a := points[i] + Vector3.UP * y_offset
		var b := points[i + 1] + Vector3.UP * y_offset
		_append_quad(surface,
			a + side * inner_offset,
			a + side * outer_offset,
			b + side * inner_offset,
			b + side * outer_offset,
			reverse)
	surface.generate_normals()
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.mesh = surface.commit()
	mesh_instance.material_override = material
	parent.add_child(mesh_instance)


static func _total_length(points: PackedVector3Array) -> float:
	var total := 0.0
	for i in range(points.size() - 1):
		total += points[i].distance_to(points[i + 1])
	return total


static func _sample_at_distance(points: PackedVector3Array, distance: float) -> Vector3:
	var remaining := maxf(distance, 0.0)
	for i in range(points.size() - 1):
		var segment_length := points[i].distance_to(points[i + 1])
		if segment_length < 0.0001:
			continue
		if remaining <= segment_length:
			return points[i].lerp(points[i + 1], remaining / segment_length)
		remaining -= segment_length
	return points[points.size() - 1]


static func _tangent_at_distance(points: PackedVector3Array, distance: float, total_length: float = -1.0) -> Vector3:
	var route_length := total_length if total_length >= 0.0 else _total_length(points)
	var before := _sample_at_distance(points, maxf(0.0, distance - 0.5))
	var after := _sample_at_distance(points, minf(route_length, distance + 0.5))
	var tangent := after - before
	tangent.y = 0.0
	return tangent.normalized()


static func _add_broken_center_line(points: PackedVector3Array, y_offset: float, material: Material, parent: Node) -> void:
	var total := _total_length(points)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dash_length := 3.0
	var cycle_length := 9.0
	var half_line := 0.055
	var dash_count := int(ceil(total / cycle_length))
	for dash_index in range(dash_count):
		var distance := float(dash_index) * cycle_length
		var dash_end := minf(distance + dash_length, total)
		var a := _sample_at_distance(points, distance) + Vector3.UP * y_offset
		var b := _sample_at_distance(points, dash_end) + Vector3.UP * y_offset
		var tangent := _tangent_at_distance(points, (distance + dash_end) * 0.5, total)
		if tangent.length_squared() > 0.0001:
			var side := Vector3(-tangent.z, 0.0, tangent.x)
			_append_quad(surface, a - side * half_line, a + side * half_line,
				b - side * half_line, b + side * half_line, false)
	surface.generate_normals()
	var line := MeshInstance3D.new()
	line.name = "BrokenCentreLine"
	line.mesh = surface.commit()
	line.material_override = material
	parent.add_child(line)


static func _add_delineators(points: PackedVector3Array, lateral_offset: float, parent: Node) -> void:
	var total := _total_length(points)
	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.10, 0.72, 0.10)
	var post_multi := MultiMesh.new()
	post_multi.transform_format = MultiMesh.TRANSFORM_3D
	post_multi.mesh = post_mesh

	var reflector_mesh := BoxMesh.new()
	reflector_mesh.size = Vector3(0.105, 0.12, 0.025)
	var reflector_multi := MultiMesh.new()
	reflector_multi.transform_format = MultiMesh.TRANSFORM_3D
	reflector_multi.mesh = reflector_mesh

	var post_transforms: Array[Transform3D] = []
	var reflector_transforms: Array[Transform3D] = []
	var post_count := maxi(0, int(floor((total - 18.0) / 36.0)) + 1)
	for post_index in range(post_count):
		var distance := 18.0 + float(post_index) * 36.0
		var position := _sample_at_distance(points, distance)
		var tangent := _tangent_at_distance(points, distance, total)
		if tangent.length_squared() > 0.0001:
			var side := Vector3(-tangent.z, 0.0, tangent.x)
			for sign_value in [-1.0, 1.0]:
				var post_position: Vector3 = position + side * lateral_offset * sign_value + Vector3.UP * 0.36
				post_transforms.append(Transform3D(Basis.IDENTITY, post_position))
				reflector_transforms.append(Transform3D(Basis.IDENTITY, post_position + Vector3(0.0, 0.15, -0.055)))

	post_multi.instance_count = post_transforms.size()
	for i in range(post_transforms.size()):
		post_multi.set_instance_transform(i, post_transforms[i])
	var posts := MultiMeshInstance3D.new()
	posts.name = "RoadDelineatorPosts"
	posts.multimesh = post_multi
	var post_material := StandardMaterial3D.new()
	post_material.albedo_color = Color(0.78, 0.80, 0.76)
	post_material.roughness = 0.72
	posts.material_override = post_material
	parent.add_child(posts)

	reflector_multi.instance_count = reflector_transforms.size()
	for i in range(reflector_transforms.size()):
		reflector_multi.set_instance_transform(i, reflector_transforms[i])
	var reflectors := MultiMeshInstance3D.new()
	reflectors.name = "RoadDelineatorReflectors"
	reflectors.multimesh = reflector_multi
	var reflector_material := StandardMaterial3D.new()
	reflector_material.albedo_color = Color(0.72, 0.12, 0.08)
	reflector_material.emission_enabled = true
	reflector_material.emission = Color(0.35, 0.035, 0.02)
	reflectors.material_override = reflector_material
	parent.add_child(reflectors)

static func add_mesh_collision(mesh_instance: MeshInstance3D, parent: Node) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = mesh_instance.name + "_Collision"
	var shape := CollisionShape3D.new()
	shape.shape = mesh_instance.mesh.create_trimesh_shape()
	body.add_child(shape)
	parent.add_child(body)
	return body


static func add_flat_ground_collision(parent: Node, ground_size: Vector2, surface_height: float = 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "FallbackGround_Collision"
	body.position.y = surface_height - 0.1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(ground_size.x, 0.2, ground_size.y)
	shape.shape = box
	body.add_child(shape)
	parent.add_child(body)
	return body
