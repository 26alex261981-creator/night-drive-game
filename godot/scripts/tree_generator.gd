extends RefCounted
class_name NakhodkaTreeGenerator

const VARIANTS_PER_SPECIES := 4
const TEXTURE_SIZE := 256
const TREE_SEED := 20261223

static func build_roadside_trees(
	route_points: PackedVector3Array,
	terrain: TerrainBuilder,
	parent: Node,
	building_clearance: Dictionary
) -> int:
	if route_points.size() < 2:
		return 0

	var route_distance_lookup := _build_route_distance_lookup(route_points)
	var total := route_distance_lookup[route_distance_lookup.size() - 1]
	if total < 100.0:
		return 0

	var rng := RandomNumberGenerator.new()
	rng.seed = TREE_SEED
	var tree_entries: Array[Dictionary] = []
	var road_overlap_tree_candidates := 0
	var distance := 13.0
	var vegetation_yield_distance := distance

	while distance < total - 12.0:
		if distance - vegetation_yield_distance >= 120.0:
			vegetation_yield_distance = distance
			await parent.get_tree().process_frame

		var point := _sample_route_distance(route_points, route_distance_lookup, distance)
		var tangent := _route_tangent_at(route_points, route_distance_lookup, distance, total)
		if tangent.length_squared() > 0.001:
			var side := Vector3(-tangent.z, 0.0, tangent.x)
			var cluster_phase := fposmod(distance + 37.0, 170.0)
			var forest_density := 0.96 if cluster_phase < 46.0 else (0.72 if cluster_phase < 91.0 else (0.44 if cluster_phase < 116.0 else (0.14 if cluster_phase < 139.0 else 0.68)))

			for sign_value in [-1.0, 1.0]:
				if rng.randf() >= forest_density:
					continue

				var offset := rng.randf_range(20.0, 46.0) if cluster_phase < 46.0 else rng.randf_range(25.0, 62.0)
				var position: Vector3 = point + side * float(sign_value) * offset
				var nearest_road_distance := _distance_to_route_centerline_xz(position, route_points)
				if nearest_road_distance < 7.5:
					road_overlap_tree_candidates += 1
					continue
				if _is_near_building_footprint(position, building_clearance, 5.0):
					continue
				if terrain.slope_for_local_position(position) > 0.62:
					continue

				position.y = terrain.height_for_local_position(position)
				var age_roll := rng.randf()
				var growth_scale := rng.randf_range(0.78, 0.90) if age_roll < 0.18 else (rng.randf_range(1.10, 1.25) if age_roll > 0.82 else rng.randf_range(0.91, 1.09))
				var species_roll := rng.randf()
				var species := "pine" if species_roll < 0.43 else ("birch" if species_roll < 0.73 else "oak")
				var variant := rng.randi_range(0, VARIANTS_PER_SPECIES - 1)
				var yaw := rng.randf_range(0.0, TAU)
				var scale_xz := rng.randf_range(0.88, 1.14) * growth_scale
				var scale_y := rng.randf_range(0.90, 1.13) * growth_scale
				var basis := Basis(Vector3.UP, yaw).scaled(Vector3(scale_xz, scale_y, scale_xz))
				var species_height := _base_tree_height(species, variant)
				var species_radius := _base_trunk_radius(species)
				tree_entries.append({
					"species": species,
					"variant": variant,
					"transform": Transform3D(basis, position),
					"height": species_height,
					"trunk_radius": species_radius,
					"scale_xz": scale_xz,
					"scale_y": scale_y
				})

		distance += rng.randf_range(15.0, 23.0)

	if tree_entries.is_empty():
		print("TREE GENERATOR: no suitable roadside tree locations.")
		return 0

	var model_cache: Dictionary = {}
	for species in ["pine", "birch", "oak"]:
		var variants: Array[Dictionary] = []
		for variant in range(VARIANTS_PER_SPECIES):
			var seed_offset := 1000 if species == "pine" else (2000 if species == "birch" else 3000)
			variants.append(_build_tree_variant(species, variant, TREE_SEED + seed_offset + variant * 97))
		model_cache[species] = variants

	var trunk_surfaces: Dictionary = {}
	var foliage_surfaces: Dictionary = {}
	for species in ["pine", "birch", "oak"]:
		var trunk_surface := SurfaceTool.new()
		trunk_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		trunk_surfaces[species] = trunk_surface
	for species in ["pine", "birch", "oak"]:
		for tint_index in range(3):
			var foliage_surface := SurfaceTool.new()
			foliage_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			foliage_surfaces["%s_%d" % [species, tint_index]] = foliage_surface

	var collision_root := StaticBody3D.new()
	collision_root.name = "RoadsideTreeTrunk_Collision"
	collision_root.collision_layer = 1
	collision_root.collision_mask = 3
	collision_root.add_to_group("Obstacle")
	var ground_positions := PackedVector3Array()

	for tree_index in range(tree_entries.size()):
		var entry: Dictionary = tree_entries[tree_index]
		var species := str(entry["species"])
		var variant := int(entry["variant"])
		var tree_transform: Transform3D = entry["transform"]
		var models: Array = model_cache[species]
		var model: Dictionary = models[variant]
		var trunk_surface: SurfaceTool = trunk_surfaces[species]
		trunk_surface.append_from(model["trunk"], 0, tree_transform)
		var tint_index := variant % 3
		var foliage_surface: SurfaceTool = foliage_surfaces["%s_%d" % [species, tint_index]]
		foliage_surface.append_from(model["foliage"], 0, tree_transform)

		var tree_height := float(model["height"]) * float(entry["scale_y"])
		var tree_radius := float(model["trunk_radius"]) * float(entry["scale_xz"])
		var collision := CollisionShape3D.new()
		var trunk_shape := CylinderShape3D.new()
		trunk_shape.radius = maxf(0.16, tree_radius * 0.92)
		trunk_shape.height = tree_height * 0.76
		collision.shape = trunk_shape
		collision.position = tree_transform.origin + Vector3.UP * (tree_height * 0.38)
		collision_root.add_child(collision)
		ground_positions.append(tree_transform.origin)

		if tree_index > 0 and tree_index % 100 == 0:
			await parent.get_tree().process_frame

	parent.add_child(collision_root)

	var combined_trunk_mesh := ArrayMesh.new()
	var species_counts: Dictionary = {}
	for species in ["pine", "birch", "oak"]:
		var species_trunk_mesh := trunk_surfaces[species].commit() as ArrayMesh
		species_counts[species] = _count_species(tree_entries, species)
		if species_trunk_mesh != null:
			for surface_index in range(species_trunk_mesh.get_surface_count()):
				var surface_arrays := species_trunk_mesh.surface_get_arrays(surface_index)
				combined_trunk_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface_arrays)
				combined_trunk_mesh.surface_set_material(combined_trunk_mesh.get_surface_count() - 1, _make_bark_material(species))

	var trunks := MeshInstance3D.new()
	trunks.name = "RoadsideTreeTrunks"
	trunks.mesh = combined_trunk_mesh
	trunks.set_meta("tree_count", tree_entries.size())
	trunks.set_meta("tree_species_counts", species_counts)
	trunks.set_meta("tree_variant_count", VARIANTS_PER_SPECIES)
	trunks.set_meta("tree_ground_positions", ground_positions)
	parent.add_child(trunks)

		for tint_index in range(3):
			var foliage_key := "%s_%d" % [species, tint_index]
			var foliage_mesh := foliage_surfaces[foliage_key].commit() as ArrayMesh
			if foliage_mesh == null or foliage_mesh.get_surface_count() == 0:
				continue
			var foliage_instance := MeshInstance3D.new()
			foliage_instance.name = "Roadside%sCanopy_%d" % [species.capitalize(), tint_index]
			foliage_instance.mesh = foliage_mesh
			foliage_instance.material_override = _make_foliage_material(species, tint_index)
			parent.add_child(foliage_instance)

	print("TREE GENERATOR: built %d trees (pine=%d, birch=%d, oak=%d), 4 procedural variants per species; skipped %d road-overlap candidates." % [
		tree_entries.size(),
		_count_species(tree_entries, "pine"),
		_count_species(tree_entries, "birch"),
		_count_species(tree_entries, "oak"),
		road_overlap_tree_candidates
	])
	return tree_entries.size()


static func _build_tree_variant(species: String, variant: int, seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var height := _base_tree_height(species, variant) * rng.randf_range(0.94, 1.06)
	var trunk_radius := _base_trunk_radius(species) * rng.randf_range(0.92, 1.10)
	var trunk := SurfaceTool.new()
	trunk.begin(Mesh.PRIMITIVE_TRIANGLES)
	var foliage := SurfaceTool.new()
	foliage.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 7
	sphere.rings = 4

	var bend := Vector2(rng.randf_range(-0.35, 0.35), rng.randf_range(-0.35, 0.35))
	var trunk_top := height if species == "pine" else height * 0.92
	var trunk_segments := 7
	var previous := Vector3.ZERO
	for segment_index in range(1, trunk_segments + 1):
		var weight := float(segment_index) / float(trunk_segments)
		var current := Vector3(bend.x * weight * weight, trunk_top * weight, bend.y * weight * weight)
		var lower_radius := trunk_radius * (1.0 - float(segment_index - 1) / float(trunk_segments) * 0.72)
		var upper_radius := trunk_radius * (1.0 - weight * 0.72)
		_add_tapered_tube(trunk, previous, current, lower_radius, upper_radius, 7)
		previous = current

	if species == "pine":
		_build_pine_branches(trunk, foliage, sphere, height, trunk_radius, rng)
	elif species == "oak":
		_build_oak_branches(trunk, foliage, sphere, height, trunk_radius, rng)
	else:
		_build_birch_branches(trunk, foliage, sphere, height, trunk_radius, rng)

	trunk.generate_normals()
	foliage.generate_normals()
	return {
		"trunk": trunk.commit(),
		"foliage": foliage.commit(),
		"height": height,
		"trunk_radius": trunk_radius
	}


static func _build_pine_branches(trunk: SurfaceTool, foliage: SurfaceTool, sphere: SphereMesh, height: float, trunk_radius: float, rng: RandomNumberGenerator) -> void:
	var tiers := rng.randi_range(6, 8)
	for tier in range(tiers):
		var vertical := 0.25 + float(tier) / float(tiers) * 0.63
		var branch_count := rng.randi_range(4, 6)
		var branch_length := height * (0.25 - vertical * 0.105) * rng.randf_range(0.86, 1.14)
		for branch_index in range(branch_count):
			var angle := TAU * float(branch_index) / float(branch_count) + float(tier) * 0.57 + rng.randf_range(-0.16, 0.16)
			var direction := Vector3(cos(angle), -0.12 + vertical * 0.12, sin(angle)).normalized()
			var start := Vector3(cos(angle) * trunk_radius * 0.42, height * vertical, sin(angle) * trunk_radius * 0.42)
			var finish := start + direction * branch_length + Vector3.UP * (branch_length * 0.10)
			_add_tapered_tube(trunk, start, finish, trunk_radius * 0.16, trunk_radius * 0.035, 5)
			for cluster_index in range(3):
				var along := 0.36 + float(cluster_index) * 0.25
				var center := start.lerp(finish, along)
				var cluster_scale := branch_length * (0.17 - float(cluster_index) * 0.025)
				var cluster_center := center + Vector3.UP * (0.08 + float(cluster_index) * 0.025)
				_append_ellipsoid(foliage, sphere, cluster_center, Vector3(cluster_scale * 0.78, cluster_scale * 0.62, cluster_scale * 0.78), angle)
		# A small, irregular leader tuft breaks the perfectly conical top.
		if tier == tiers - 1:
			_append_ellipsoid(foliage, sphere, Vector3(0.0, height * 0.94, 0.0), Vector3(height * 0.055, height * 0.09, height * 0.055), rng.randf_range(0.0, TAU))


static func _build_oak_branches(trunk: SurfaceTool, foliage: SurfaceTool, sphere: SphereMesh, height: float, trunk_radius: float, rng: RandomNumberGenerator) -> void:
	var crown_center := Vector3(rng.randf_range(-0.25, 0.25), height * 0.70, rng.randf_range(-0.25, 0.25))
	var branch_count := rng.randi_range(7, 9)
	for branch_index in range(branch_count):
		var angle := TAU * float(branch_index) / float(branch_count) + rng.randf_range(-0.24, 0.24)
		var start := Vector3(cos(angle) * trunk_radius * 0.35, height * rng.randf_range(0.43, 0.62), sin(angle) * trunk_radius * 0.35)
		var length := height * rng.randf_range(0.20, 0.32)
		var finish := start + Vector3(cos(angle) * length, height * rng.randf_range(0.08, 0.20), sin(angle) * length)
		_add_tapered_tube(trunk, start, finish, trunk_radius * 0.34, trunk_radius * 0.075, 6)
		var twig_finish := finish + Vector3(cos(angle + 0.4) * length * 0.28, height * 0.055, sin(angle + 0.4) * length * 0.28)
		_add_tapered_tube(trunk, finish, twig_finish, trunk_radius * 0.10, trunk_radius * 0.025, 5)

	var lobe_count := rng.randi_range(10, 13)
	for lobe_index in range(lobe_count):
		var angle := rng.randf_range(0.0, TAU)
		var radial := rng.randf_range(0.0, height * 0.19)
		var center := crown_center + Vector3(cos(angle) * radial, rng.randf_range(-height * 0.13, height * 0.14), sin(angle) * radial)
		var width := height * rng.randf_range(0.105, 0.155)
		var depth := width * rng.randf_range(0.78, 1.18)
		var vertical := width * rng.randf_range(0.72, 1.12)
		_append_ellipsoid(foliage, sphere, center, Vector3(width, vertical, depth), angle)


static func _build_birch_branches(trunk: SurfaceTool, foliage: SurfaceTool, sphere: SphereMesh, height: float, trunk_radius: float, rng: RandomNumberGenerator) -> void:
	var branch_count := rng.randi_range(8, 11)
	for branch_index in range(branch_count):
		var vertical := rng.randf_range(0.48, 0.88)
		var angle := TAU * float(branch_index) / float(branch_count) + rng.randf_range(-0.32, 0.32)
		var length := height * rng.randf_range(0.13, 0.23)
		var start := Vector3(cos(angle) * trunk_radius * 0.30, height * vertical, sin(angle) * trunk_radius * 0.30)
		var droop := rng.randf_range(-0.045, 0.025) * height
		var finish := start + Vector3(cos(angle) * length, droop + length * 0.16, sin(angle) * length)
		_add_tapered_tube(trunk, start, finish, trunk_radius * 0.18, trunk_radius * 0.035, 5)
		for cluster_index in range(2):
			var center := start.lerp(finish, 0.48 + float(cluster_index) * 0.42)
			var leaf_size := height * rng.randf_range(0.045, 0.075)
			_append_ellipsoid(foliage, sphere, center, Vector3(leaf_size * 0.78, leaf_size * 1.20, leaf_size * 0.72), angle)
	# Birch crowns are lighter and taller, with a loose tuft around the leader.
	for crown_index in range(5):
		var angle := TAU * float(crown_index) / 5.0
		var center := Vector3(cos(angle) * height * 0.075, height * rng.randf_range(0.78, 0.91), sin(angle) * height * 0.075)
		var leaf_size := height * rng.randf_range(0.055, 0.075)
		_append_ellipsoid(foliage, sphere, center, Vector3(leaf_size, leaf_size * 1.25, leaf_size), angle)


static func _add_tapered_tube(surface: SurfaceTool, start: Vector3, finish: Vector3, start_radius: float, end_radius: float, sides: int) -> void:
	var axis := (finish - start).normalized()
	if axis.length_squared() < 0.0001:
		return
	var side := axis.cross(Vector3.UP).normalized()
	if side.length_squared() < 0.001:
		side = axis.cross(Vector3.RIGHT).normalized()
	var other := axis.cross(side).normalized()
	for side_index in range(sides):
		var angle_a := TAU * float(side_index) / float(sides)
		var angle_b := TAU * float(side_index + 1) / float(sides)
		var radial_a := side * cos(angle_a) + other * sin(angle_a)
		var radial_b := side * cos(angle_b) + other * sin(angle_b)
		var a := start + radial_a * start_radius
		var b := start + radial_b * start_radius
		var c := finish + radial_a * end_radius
		var d := finish + radial_b * end_radius
		surface.add_vertex(a)
		surface.add_vertex(c)
		surface.add_vertex(b)
		surface.add_vertex(b)
		surface.add_vertex(c)
		surface.add_vertex(d)


static func _append_ellipsoid(surface: SurfaceTool, sphere: SphereMesh, center: Vector3, dimensions: Vector3, yaw: float) -> void:
	var basis := Basis(Vector3.UP, yaw).scaled(dimensions)
	surface.append_from(sphere, 0, Transform3D(basis, center))


static func _make_bark_material(species: String) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_texture = _create_bark_texture(species)
	material.albedo_color = Color.WHITE
	material.roughness = 0.96
	material.uv1_triplanar = true
	material.uv1_scale = Vector3(0.72, 0.72, 0.72)
	return material


static func _make_foliage_material(species: String, tint_index: int) -> StandardMaterial3D:
	var palettes := {
		"pine": [Color(0.055, 0.16, 0.095), Color(0.075, 0.205, 0.12), Color(0.105, 0.245, 0.145)],
		"birch": [Color(0.16, 0.29, 0.105), Color(0.205, 0.345, 0.135), Color(0.255, 0.39, 0.17)],
		"oak": [Color(0.105, 0.225, 0.065), Color(0.145, 0.285, 0.085), Color(0.19, 0.335, 0.115)]
	}
	var material := StandardMaterial3D.new()
	material.albedo_color = palettes[species][tint_index]
	material.roughness = 0.98
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


static func _create_bark_texture(species: String) -> Texture2D:
	var image := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	var broad := FastNoiseLite.new()
	broad.seed = TREE_SEED + (11 if species == "pine" else (22 if species == "birch" else 33))
	broad.frequency = 0.045
	broad.fractal_octaves = 3
	var fine := FastNoiseLite.new()
	fine.seed = TREE_SEED + 71
	fine.frequency = 0.16

	var dark := Color(0.10, 0.065, 0.042)
	var light := Color(0.39, 0.285, 0.18)
	if species == "pine":
		dark = Color(0.075, 0.045, 0.028)
		light = Color(0.34, 0.225, 0.13)
	elif species == "birch":
		dark = Color(0.12, 0.12, 0.105)
		light = Color(0.88, 0.86, 0.77)
	else:
		dark = Color(0.105, 0.085, 0.065)
		light = Color(0.43, 0.34, 0.23)

	for y in range(TEXTURE_SIZE):
		for x in range(TEXTURE_SIZE):
			var noise_value := broad.get_noise_2d(float(x), float(y) * 0.32)
			var fine_value := fine.get_noise_2d(float(x) * 1.4, float(y) * 1.4)
			var amount := clampf(0.52 + noise_value * 0.30 + fine_value * 0.12, 0.0, 1.0)
			var color := dark.lerp(light, amount)
			if species == "birch":
				var band := fposmod(float(y) + noise_value * 10.0, 39.0)
				var mark := absf(fine_value + broad.get_noise_2d(float(x) * 0.35, float(y) * 0.7))
				if band < 1.5 + mark * 2.0 and mark > 0.28:
					color = color.lerp(Color(0.10, 0.105, 0.095), 0.88)
				elif band < 4.0 and mark > 0.72:
					color = color.lerp(Color(0.35, 0.34, 0.30), 0.52)
			image.set_pixel(x, y, color)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func _base_tree_height(species: String, variant: int) -> float:
	if species == "pine":
		return [11.0, 13.4, 12.1, 14.6][variant]
	if species == "birch":
		return [12.0, 14.2, 11.4, 15.0][variant]
	return [9.2, 11.6, 10.4, 12.8][variant]


static func _base_trunk_radius(species: String) -> float:
	if species == "pine":
		return 0.25
	if species == "birch":
		return 0.18
	return 0.34


static func _count_species(entries: Array[Dictionary], species: String) -> int:
	var count := 0
	for entry in entries:
		if str(entry["species"]) == species:
			count += 1
	return count


static func _distance_to_route_centerline_xz(position: Vector3, route_points: PackedVector3Array) -> float:
	var nearest_distance_squared := INF
	var point := Vector2(position.x, position.z)
	for segment_index in range(route_points.size() - 1):
		var a := Vector2(route_points[segment_index].x, route_points[segment_index].z)
		var b := Vector2(route_points[segment_index + 1].x, route_points[segment_index + 1].z)
		var segment := b - a
		var segment_length_squared := segment.length_squared()
		var weight := 0.0
		if segment_length_squared > 0.0001:
			weight = clampf((point - a).dot(segment) / segment_length_squared, 0.0, 1.0)
		nearest_distance_squared = minf(nearest_distance_squared, point.distance_squared_to(a + segment * weight))
	return sqrt(nearest_distance_squared)


static func _is_near_building_footprint(position: Vector3, footprint_index: Dictionary, clearance: float) -> bool:
	var point := Vector2(position.x, position.z)
	var cell_size := float(footprint_index.get("cell_size", 32.0))
	var cell := Vector2i(floori(point.x / cell_size), floori(point.y / cell_size))
	var cells: Dictionary = footprint_index.get("cells", {})
	var candidates: Array = cells.get(cell, [])
	var footprints: Array = footprint_index.get("polygons", [])
	for candidate_index in candidates:
		var footprint: Dictionary = footprints[int(candidate_index)]
		var bounds: Rect2 = footprint["bounds"]
		if not bounds.grow(clearance).has_point(point):
			continue
		var polygon: PackedVector2Array = footprint["polygon"]
		if Geometry2D.is_point_in_polygon(point, polygon):
			return true
		for i in range(polygon.size() - 1):
			if Geometry2D.get_closest_point_to_segment(point, polygon[i], polygon[i + 1]).distance_to(point) < clearance:
				return true
	return false


static func _build_route_distance_lookup(points: PackedVector3Array) -> PackedFloat32Array:
	var cumulative := PackedFloat32Array()
	cumulative.resize(points.size())
	if points.is_empty():
		return cumulative
	cumulative[0] = 0.0
	for i in range(1, points.size()):
		cumulative[i] = cumulative[i - 1] + Vector2(points[i].x - points[i - 1].x, points[i].z - points[i - 1].z).length()
	return cumulative


static func _sample_route_distance(points: PackedVector3Array, cumulative: PackedFloat32Array, distance: float) -> Vector3:
	if points.is_empty():
		return Vector3.ZERO
	if distance <= 0.0:
		return points[0]
	if distance >= cumulative[cumulative.size() - 1]:
		return points[points.size() - 1]
	var low := 1
	var high := cumulative.size() - 1
	while low < high:
		var middle := int((low + high) / 2)
		if cumulative[middle] < distance:
			low = middle + 1
		else:
			high = middle
	var segment_index := low
	var segment_length := cumulative[segment_index] - cumulative[segment_index - 1]
	if segment_length <= 0.0001:
		return points[segment_index]
	var weight := (distance - cumulative[segment_index - 1]) / segment_length
	return points[segment_index - 1].lerp(points[segment_index], weight)


static func _route_tangent_at(points: PackedVector3Array, cumulative: PackedFloat32Array, distance: float, total: float) -> Vector3:
	var before := _sample_route_distance(points, cumulative, maxf(0.0, distance - 1.0))
	var after := _sample_route_distance(points, cumulative, minf(total, distance + 1.0))
	var tangent := after - before
	tangent.y = 0.0
	return tangent.normalized()
