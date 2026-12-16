extends RefCounted
class_name RoadBuilder

static func build_road(points: PackedVector3Array, road_width: float, surface_y: float, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	if points.size() < 2:
		return instance

	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_width := road_width * 0.5

	for i in range(points.size() - 1):
		var previous := points[maxi(i - 1, 0)]
		var following := points[mini(i + 2, points.size() - 1)]
		var tangent := (following - previous)
		tangent.y = 0.0
		if tangent.length_squared() < 0.0001:
			continue
		tangent = tangent.normalized()
		var side := Vector3(-tangent.z, 0.0, tangent.x)
		var a := points[i] + Vector3(0.0, surface_y, 0.0)
		var b := points[i + 1] + Vector3(0.0, surface_y, 0.0)
		var left_a := a - side * half_width
		var right_a := a + side * half_width
		var left_b := b - side * half_width
		var right_b := b + side * half_width

		surface.add_vertex(left_a)
		surface.add_vertex(right_a)
		surface.add_vertex(left_b)
		surface.add_vertex(right_a)
		surface.add_vertex(right_b)
		surface.add_vertex(left_b)

	surface.generate_normals()
	var mesh := surface.commit()
	instance.mesh = mesh
	instance.material_override = material
	return instance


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
