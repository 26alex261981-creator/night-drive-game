extends RefCounted
class_name RoadBuilder

const SHOULDER_WIDTH := 1.25
const MARKING_Y := 0.020
const SHOULDER_Y := 0.0055
const ROUTE_CORNER_FRAME_FULL_RADIUS_M := 12.0
const ROUTE_CORNER_FRAME_FADE_RADIUS_M := 8.0

static func build_road(points: PackedVector3Array, road_width: float, surface_y: float, material: Material, terrain: TerrainBuilder = null, terrain_clearance: float = 0.035, longitudinal_sample_spacing: float = 0.5, cross_section_segments: int = 24, refined_range_start_m: float = -1.0, refined_range_end_m: float = -1.0, refined_longitudinal_spacing: float = 0.1, parent: Node = null, refined_range_2_start_m: float = -1.0, refined_range_2_end_m: float = -1.0, refined_longitudinal_spacing_2: float = 0.1, refined_ranges: Array[Vector2] = [], refined_ranges_spacing: float = 0.1) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = "RoadSurface"
	if points.size() < 2:
		return instance

	# Build a continuous route strip with narrow cross-road sections. Sampling
	# the DEM at each section prevents the asphalt from bridging across a
	# transverse terrain ridge between its two outer edges.
	var stage_started_msec := Time.get_ticks_msec()
	var total_length := _total_length(points)
	if total_length < 0.05:
		return instance
	print("STARTUP: ASPHALT ROUTE LENGTH: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))
	# Refine the diagnosed DEM-triangle transition locally instead of lifting asphalt.
	stage_started_msec = Time.get_ticks_msec()
	var sample_distances := PackedFloat32Array()
	var distance := 0.0
	sample_distances.append(0.0)
	while distance < total_length - 0.0001:
		var step := maxf(longitudinal_sample_spacing, 0.1)
		if distance < refined_range_start_m and distance + step > refined_range_start_m:
			step = refined_range_start_m - distance
		elif distance >= refined_range_start_m and distance < refined_range_end_m:
			step = minf(maxf(refined_longitudinal_spacing, 0.05), refined_range_end_m - distance)
		if distance < refined_range_2_start_m and distance + step > refined_range_2_start_m:
			step = minf(step, refined_range_2_start_m - distance)
		elif distance >= refined_range_2_start_m and distance < refined_range_2_end_m:
			step = minf(step, maxf(refined_longitudinal_spacing_2, 0.05))
			step = minf(step, refined_range_2_end_m - distance)
		# Every engineered crossfall section and its tie-ins need dense road
		# samples. Otherwise a 0.5 m asphalt triangle can bridge a DEM facet
		# transition and either intersect the terrain or float above it.
		for refined_range in refined_ranges:
			var range_start := refined_range.x
			var range_end := refined_range.y
			if range_end <= range_start:
				continue
			if distance < range_start and distance + step > range_start:
				step = minf(step, range_start - distance)
			elif distance >= range_start and distance < range_end:
				step = minf(step, maxf(refined_ranges_spacing, 0.05))
				step = minf(step, range_end - distance)
		distance = minf(distance + step, total_length)
		if parent != null and sample_distances.size() % 1024 == 0:
			await parent.get_tree().process_frame
		if distance > sample_distances[sample_distances.size() - 1] + 0.0001:
			sample_distances.append(distance)
	print("STARTUP: ASPHALT DISTANCE SAMPLES: %.2f s (%d sections)" % [float(Time.get_ticks_msec() - stage_started_msec) / 1000.0, sample_distances.size()])
	stage_started_msec = Time.get_ticks_msec()
	var sample_count := sample_distances.size() - 1
	var centers := PackedVector3Array()
	centers.resize(sample_count + 1)

	# Resample in a single forward pass (linear time even for the full 5.5 km route).
	var source_segment := 0
	var source_start_distance := 0.0
	var source_segment_length := Vector2(
		points[1].x - points[0].x,
		points[1].z - points[0].z
	).length()
	for sample_index in range(sample_count + 1):
		var route_distance := sample_distances[sample_index]
		while source_segment < points.size() - 2 and route_distance > source_start_distance + source_segment_length:
			source_start_distance += source_segment_length
			source_segment += 1
			source_segment_length = Vector2(
				points[source_segment + 1].x - points[source_segment].x,
				points[source_segment + 1].z - points[source_segment].z
			).length()
		var t := clampf((route_distance - source_start_distance) / maxf(source_segment_length, 0.0001), 0.0, 1.0)
		centers[sample_index] = points[source_segment].lerp(points[source_segment + 1], t)
		if parent != null and sample_index > 0 and sample_index % 512 == 0:
			await parent.get_tree().process_frame

	print("STARTUP: ASPHALT CENTER RESAMPLING: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))
	stage_started_msec = Time.get_ticks_msec()
	var lateral_segments := maxi(cross_section_segments, 1)
	var cross_sections: Array[PackedVector3Array] = []
	cross_sections.resize(sample_count + 1)
	var half_width := road_width * 0.5
	var route_corner_frames := _build_route_corner_frames(points)
	for i in range(sample_count + 1):
		# Use a symmetric 1 m tangent window instead of the immediately
		# adjacent 0.1 m samples. This prevents cross-sections from snapping
		# sideways at source-route vertices and twisting long road triangles.
		var tangent_before := _sample_center_at_distance(
			centers, sample_distances, maxf(0.0, sample_distances[i] - 1.0)
		)
		var tangent_after := _sample_center_at_distance(
			centers, sample_distances, minf(total_length, sample_distances[i] + 1.0)
		)
		var tangent := tangent_after - tangent_before
		tangent.y = 0.0
		if tangent.length_squared() < 0.0001:
			tangent = Vector3.FORWARD
		tangent = tangent.normalized()
		tangent = _apply_corner_frame(tangent, sample_distances[i], route_corner_frames)
		var side := Vector3(-tangent.z, 0.0, tangent.x)
		var section := PackedVector3Array()
		section.resize(lateral_segments + 1)
		for lateral_index in range(lateral_segments + 1):
			var fraction := float(lateral_index) / float(lateral_segments)
			var point := centers[i] + side * lerpf(-half_width, half_width, fraction)
			if terrain != null:
				point.y = terrain.mesh_height_for_local_position(point) + terrain_clearance + surface_y
			else:
				point.y += surface_y
			section[lateral_index] = point
		cross_sections[i] = section
		if parent != null and i > 0 and i % 128 == 0:
			await parent.get_tree().process_frame

	print("STARTUP: ASPHALT DEM CROSS-SECTIONS: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))
	stage_started_msec = Time.get_ticks_msec()

	# Road triangles can cross a crease between adjacent DEM mesh facets even
	# when all four sampled road corners have the requested clearance. Measure
	# each emitted triangle at its centroid and share the smallest corrective
	# lift across its four corner vertices. This keeps the asphalt continuously
	# above the actual piecewise-triangle terrain without globally floating it.
	const MIN_TRIANGLE_CLEARANCE := 0.028
	var cross_section_lifts: Array[PackedFloat32Array] = []
	cross_section_lifts.resize(sample_count + 1)
	for i in range(sample_count + 1):
		var lifts := PackedFloat32Array()
		lifts.resize(lateral_segments + 1)
		cross_section_lifts[i] = lifts
	var maximum_facet_lift := 0.0
	if terrain != null:
		for i in range(sample_count):
			for lateral_index in range(lateral_segments):
				var a := cross_sections[i][lateral_index]
				var b := cross_sections[i][lateral_index + 1]
				var c := cross_sections[i + 1][lateral_index]
				var d := cross_sections[i + 1][lateral_index + 1]
				var centre_one := (a + c + b) / 3.0
				var clearance_one := centre_one.y - terrain.mesh_height_for_local_position(centre_one)
				var lift_one := maxf(0.0, MIN_TRIANGLE_CLEARANCE - clearance_one)
				if lift_one > 0.0:
					cross_section_lifts[i][lateral_index] = maxf(cross_section_lifts[i][lateral_index], lift_one)
					cross_section_lifts[i + 1][lateral_index] = maxf(cross_section_lifts[i + 1][lateral_index], lift_one)
					cross_section_lifts[i][lateral_index + 1] = maxf(cross_section_lifts[i][lateral_index + 1], lift_one)
					maximum_facet_lift = maxf(maximum_facet_lift, lift_one)
				var centre_two := (b + c + d) / 3.0
				var clearance_two := centre_two.y - terrain.mesh_height_for_local_position(centre_two)
				var lift_two := maxf(0.0, MIN_TRIANGLE_CLEARANCE - clearance_two)
				if lift_two > 0.0:
					cross_section_lifts[i][lateral_index + 1] = maxf(cross_section_lifts[i][lateral_index + 1], lift_two)
					cross_section_lifts[i + 1][lateral_index] = maxf(cross_section_lifts[i + 1][lateral_index], lift_two)
					cross_section_lifts[i + 1][lateral_index + 1] = maxf(cross_section_lifts[i + 1][lateral_index + 1], lift_two)
					maximum_facet_lift = maxf(maximum_facet_lift, lift_two)
		for i in range(sample_count + 1):
			for lateral_index in range(lateral_segments + 1):
				cross_sections[i][lateral_index].y += cross_section_lifts[i][lateral_index]
	print("ASPHALT DEM FACET CLEARANCE: target=%.3f m; maximum shared vertex lift=%.3f m." % [MIN_TRIANGLE_CLEARANCE, maximum_facet_lift])

	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(sample_count):
		var u0 := sample_distances[i] / 4.0
		var u1 := sample_distances[i + 1] / 4.0
		for lateral_index in range(lateral_segments):
			var a := cross_sections[i][lateral_index]
			var b := cross_sections[i][lateral_index + 1]
			var c := cross_sections[i + 1][lateral_index]
			var d := cross_sections[i + 1][lateral_index + 1]
			var v0 := float(lateral_index) * road_width / float(lateral_segments) / 4.0
			var v1 := float(lateral_index + 1) * road_width / float(lateral_segments) / 4.0
			_append_upward_triangle(surface, a, c, b, Vector2(u0, v0), Vector2(u1, v0), Vector2(u0, v1))
			_append_upward_triangle(surface, b, c, d, Vector2(u0, v1), Vector2(u1, v0), Vector2(u1, v1))
		if parent != null and i > 0 and i % 128 == 0:
			await parent.get_tree().process_frame
	print("STARTUP: ASPHALT TRIANGLE BUILD: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))
	stage_started_msec = Time.get_ticks_msec()
	instance.mesh = surface.commit()
	print("STARTUP: ASPHALT MESH COMMIT: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))
	instance.material_override = material
	return instance

## Adds collidable compacted shoulders and gravel verges, a broken centre
## line and roadside delineators along the canonical route.
static func _build_route_corner_frames(points: PackedVector3Array) -> Array[Dictionary]:
	var frames: Array[Dictionary] = []
	var station := 0.0
	for vertex_index in range(1, points.size() - 1):
		var previous := points[vertex_index - 1]
		var current := points[vertex_index]
		var following := points[vertex_index + 1]
		station += Vector2(current.x - previous.x, current.z - previous.z).length()
		var incoming := Vector2(current.x - previous.x, current.z - previous.z)
		var outgoing := Vector2(following.x - current.x, following.z - current.z)
		if incoming.length_squared() > 0.0001 and outgoing.length_squared() > 0.0001:
			incoming = incoming.normalized()
			outgoing = outgoing.normalized()
			var turn_deg := rad_to_deg(acos(clampf(incoming.dot(outgoing), -1.0, 1.0)))
			if turn_deg >= 35.0 and turn_deg <= 155.0:
				var bisector := incoming + outgoing
				if bisector.length_squared() > 0.0001:
					bisector = bisector.normalized()
					frames.append({
						"station": station,
						"tangent": Vector3(bisector.x, 0.0, bisector.y)
					})
	return frames


static func _apply_corner_frame(tangent: Vector3, station: float, frames: Array[Dictionary]) -> Vector3:
	var result := tangent
	var best_weight := 0.0
	for frame in frames:
		var distance := absf(station - float(frame.station))
		var weight := 0.0
		if distance <= ROUTE_CORNER_FRAME_FULL_RADIUS_M:
			weight = 1.0
		elif distance < ROUTE_CORNER_FRAME_FULL_RADIUS_M + ROUTE_CORNER_FRAME_FADE_RADIUS_M:
			var t := clampf(
				(distance - ROUTE_CORNER_FRAME_FULL_RADIUS_M) / ROUTE_CORNER_FRAME_FADE_RADIUS_M,
				0.0, 1.0
			)
			var eased := t * t * t * (t * (t * 6.0 - 15.0) + 10.0)
			weight = 1.0 - eased
		if weight > best_weight:
			best_weight = weight
			result = tangent.lerp(frame.tangent, weight)
			if result.length_squared() > 0.0001:
				result = result.normalized()
	return result


static func _sample_center_at_distance(centers: PackedVector3Array, distances: PackedFloat32Array, target_distance: float) -> Vector3:
	if centers.is_empty():
		return Vector3.ZERO
	if target_distance <= distances[0]:
		return centers[0]
	var last_index := distances.size() - 1
	if target_distance >= distances[last_index]:
		return centers[last_index]
	var low := 0
	var high := last_index
	while low < high:
		var middle := (low + high) / 2
		if distances[middle] < target_distance:
			low = middle + 1
		else:
			high = middle
	var upper := low
	var lower := maxi(upper - 1, 0)
	var span := maxf(distances[upper] - distances[lower], 0.0001)
	var weight := clampf((target_distance - distances[lower]) / span, 0.0, 1.0)
	return centers[lower].lerp(centers[upper], weight)


static func _resample_route(points: PackedVector3Array, spacing: float, parent: Node) -> PackedVector3Array:
	var result := PackedVector3Array()
	if points.size() < 2:
		return points
	var total_length := _total_length(points)
	if total_length < 0.05:
		return points
	var step := maxf(spacing, 0.1)
	var source_segment := 0
	var source_start_distance := 0.0
	var source_segment_length := Vector2(
		points[1].x - points[0].x,
		points[1].z - points[0].z
	).length()
	var distance := 0.0
	while distance < total_length - 0.0001:
		while source_segment < points.size() - 2 and distance > source_start_distance + source_segment_length:
			source_start_distance += source_segment_length
			source_segment += 1
			source_segment_length = Vector2(
				points[source_segment + 1].x - points[source_segment].x,
				points[source_segment + 1].z - points[source_segment].z
			).length()
		var t := clampf((distance - source_start_distance) / maxf(source_segment_length, 0.0001), 0.0, 1.0)
		result.append(points[source_segment].lerp(points[source_segment + 1], t))
		if result.size() % 1024 == 0:
			await parent.get_tree().process_frame
		distance = minf(distance + step, total_length)
	while source_segment < points.size() - 2 and total_length > source_start_distance + source_segment_length:
		source_start_distance += source_segment_length
		source_segment += 1
		source_segment_length = Vector2(
			points[source_segment + 1].x - points[source_segment].x,
			points[source_segment + 1].z - points[source_segment].z
		).length()
	var final_t := clampf((total_length - source_start_distance) / maxf(source_segment_length, 0.0001), 0.0, 1.0)
	var final_point := points[source_segment].lerp(points[source_segment + 1], final_t)
	if result.is_empty() or result[result.size() - 1].distance_to(final_point) > 0.0001:
		result.append(final_point)
	return result


static func add_road_details(points: PackedVector3Array, road_width: float, parent: Node, terrain: TerrainBuilder = null, road_clearance: float = 0.035) -> Node3D:
	var root := Node3D.new()
	root.name = "RoadDetails"
	parent.add_child(root)
	if points.size() < 2:
		return root
	# Use the same half-metre longitudinal sampling as the asphalt builder.
	# This keeps shoulder cross-sections aligned on sharp bends even when the
	# canonical source route has long or unevenly spaced segments.
	var stage_started_msec := Time.get_ticks_msec()
	var detail_points := await _resample_route(points, 0.5, parent)
	print("STARTUP: ROAD DETAILS resample: %.2f s (%d points)" % [float(Time.get_ticks_msec() - stage_started_msec) / 1000.0, detail_points.size()])

	var half_width := road_width * 0.5
	# Keep both shoulder materials slightly below the asphalt crown while staying within the validator's clearance band.
	var shoulder_clearance: float = maxf(road_clearance - 0.030, 0.015)
	var shoulder_material := StandardMaterial3D.new()
	shoulder_material.albedo_color = Color(0.19, 0.19, 0.17)
	shoulder_material.roughness = 1.0

	var gravel_material := StandardMaterial3D.new()
	gravel_material.albedo_color = Color(0.31, 0.30, 0.26)
	gravel_material.roughness = 1.0

	var marking_material := StandardMaterial3D.new()
	# A muted warm beige, shaded by the scene lighting so the centre stripe
	# reads like aged road paint rather than a bright, flat graphic.
	marking_material.albedo_color = Color(0.72, 0.68, 0.57)
	marking_material.roughness = 0.98
	marking_material.cull_mode = BaseMaterial3D.CULL_DISABLED

	# The inner shoulder is compacted dark material; the outer 0.4 m blends into gravel.
	stage_started_msec = Time.get_ticks_msec()
	await _add_offset_strip(detail_points, half_width, half_width + 0.85, SHOULDER_Y, shoulder_material, root, false, terrain, half_width, shoulder_clearance, true, true, "RightCompactedShoulder")
	print("STARTUP: ROAD DETAILS right compacted shoulder: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))
	stage_started_msec = Time.get_ticks_msec()
	await _add_offset_strip(detail_points, -half_width, -half_width - 0.85, SHOULDER_Y, shoulder_material, root, true, terrain, half_width, shoulder_clearance, true, true, "LeftCompactedShoulder")
	print("STARTUP: ROAD DETAILS left compacted shoulder: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))
	stage_started_msec = Time.get_ticks_msec()
	await _add_offset_strip(detail_points, half_width + 0.85, half_width + SHOULDER_WIDTH, SHOULDER_Y, gravel_material, root, false, terrain, half_width, shoulder_clearance, true, true, "RightGravelVerge")
	print("STARTUP: ROAD DETAILS right gravel verge: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))
	stage_started_msec = Time.get_ticks_msec()
	await _add_offset_strip(detail_points, -half_width - 0.85, -half_width - SHOULDER_WIDTH, SHOULDER_Y, gravel_material, root, true, terrain, half_width, shoulder_clearance, true, true, "LeftGravelVerge")
	print("STARTUP: ROAD DETAILS left gravel verge: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))

	# Side edge markings are intentionally omitted: keep only the centre
	# stripe to reduce mesh generation and give the road a more natural look.
	stage_started_msec = Time.get_ticks_msec()
	await _add_broken_center_line(detail_points, MARKING_Y, marking_material, root, terrain, road_clearance)
	print("STARTUP: ROAD DETAILS broken centre line: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))
	stage_started_msec = Time.get_ticks_msec()
	await _add_delineators(detail_points, half_width + 0.82, root, terrain)
	print("STARTUP: ROAD DETAILS delineators: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))
	stage_started_msec = Time.get_ticks_msec()
	await _add_curve_guardrails(detail_points, half_width + 2.0, root, terrain)
	print("STARTUP: ROAD DETAILS guardrails: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))
	return root


static func _segment_tangent(points: PackedVector3Array, index: int) -> Vector3:
	# Shoulder details use 0.5 m samples; a symmetric +/-1 m window keeps
	# their frame aligned with the smoothed asphalt cross-sections.
	var previous := points[maxi(index - 2, 0)]
	var following := points[mini(index + 2, points.size() - 1)]
	var tangent := following - previous
	tangent.y = 0.0
	if tangent.length_squared() < 0.0001:
		tangent = points[index + 1] - points[index]
		tangent.y = 0.0
	return tangent.normalized()


static func _append_upward_triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, uv_a: Vector2, uv_b: Vector2, uv_c: Vector2) -> void:
	# Explicit upward-facing normals avoid dark/inverted lighting on isolated
	# twisted triangles along sharp DEM-following bends. Asphalt is double-sided
	# and its collision shape also accepts back-face contacts.
	var normal := (b - a).cross(c - a)
	if normal.y < 0.0:
		normal = -normal
	if normal.length_squared() < 0.000001:
		normal = Vector3.UP
	else:
		normal = normal.normalized()
	surface.set_normal(normal)
	surface.set_uv(uv_a)
	surface.add_vertex(a)
	surface.set_normal(normal)
	surface.set_uv(uv_b)
	surface.add_vertex(b)
	surface.set_normal(normal)
	surface.set_uv(uv_c)
	surface.add_vertex(c)


static func _tileable_noise(noise: FastNoiseLite, x: float, y: float, tile_size: float) -> float:
	# Cross-fade translated noise samples so opposite tile edges meet continuously.
	var blend_x := x / tile_size
	var blend_y := y / tile_size
	var top := lerpf(noise.get_noise_2d(x, y), noise.get_noise_2d(x - tile_size, y), blend_x)
	var bottom := lerpf(noise.get_noise_2d(x, y - tile_size), noise.get_noise_2d(x - tile_size, y - tile_size), blend_x)
	return lerpf(top, bottom, blend_y)


static func create_asphalt_material() -> StandardMaterial3D:
	# A compact seamless procedural asphalt tile: fine mineral aggregate,
	# subtle binder variation and restrained worn speckles. No external assets.
	const texture_size := 512
	var texture_stage_started_msec := Time.get_ticks_msec()
	var image := Image.create(texture_size, texture_size, false, Image.FORMAT_RGBA8)
	var broad := FastNoiseLite.new()
	broad.seed = 48127
	broad.frequency = 0.018
	broad.fractal_octaves = 3
	var aggregate := FastNoiseLite.new()
	aggregate.seed = 48128
	aggregate.frequency = 0.105
	aggregate.fractal_octaves = 2
	var grain := FastNoiseLite.new()
	grain.seed = 48129
	grain.frequency = 0.43
	grain.fractal_octaves = 1
	var cracks := FastNoiseLite.new()
	cracks.seed = 48130
	cracks.frequency = 0.055
	cracks.fractal_octaves = 2
	for y in range(texture_size):
		for x in range(texture_size):
			var broad_value := _tileable_noise(broad, float(x), float(y), texture_size)
			var aggregate_value := _tileable_noise(aggregate, float(x), float(y), texture_size)
			var grain_value := _tileable_noise(grain, float(x), float(y), texture_size)
			var crack_value := absf(_tileable_noise(cracks, float(x), float(y), texture_size))
			# Fine, branching hairline cracks: sparse and low-contrast, not potholes.
			var crack_strength := 1.0 - smoothstep(0.012, 0.042, crack_value)
			var speckle := 1.0 if grain_value > 0.67 else (-0.65 if grain_value < -0.72 else 0.0)
			var luminance := clampf(0.115 + broad_value * 0.012 + aggregate_value * 0.022 + grain_value * 0.012 + speckle * 0.018 - crack_strength * 0.042, 0.035, 0.19)
			image.set_pixel(x, y, Color(luminance * 0.97, luminance, luminance * 1.025, 1.0))
	print("STARTUP: ASPHALT PIXEL/NOISE GENERATION: %.2f s" % (float(Time.get_ticks_msec() - texture_stage_started_msec) / 1000.0))
	texture_stage_started_msec = Time.get_ticks_msec()
	image.generate_mipmaps()
	var asphalt_texture := ImageTexture.create_from_image(image)
	var asphalt_normal_image := image.duplicate()
	asphalt_normal_image.bump_map_to_normal_map(1.35)
	asphalt_normal_image.generate_mipmaps()
	var asphalt_normal := ImageTexture.create_from_image(asphalt_normal_image)
	print("STARTUP: ASPHALT MIPMAP/NORMAL MAP: %.2f s" % (float(Time.get_ticks_msec() - texture_stage_started_msec) / 1000.0))
	texture_stage_started_msec = Time.get_ticks_msec()
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.WHITE
	material.albedo_texture = asphalt_texture
	material.roughness = 0.91
	material.metallic = 0.0
	material.normal_enabled = true
	material.normal_texture = asphalt_normal
	material.normal_scale = 0.32
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	print("STARTUP: ASPHALT MATERIAL FINALIZATION: %.2f s" % (float(Time.get_ticks_msec() - texture_stage_started_msec) / 1000.0))
	return material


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


static func _sample_offset_strip_vertex(point: Vector3, offset: float, y_offset: float, terrain: TerrainBuilder, road_edge_offset: float, road_clearance: float, follow_road_surface: bool) -> Vector3:
	var result := point
	if terrain == null:
		result.y += y_offset
	elif follow_road_surface:
		result.y = terrain.mesh_height_for_local_position(result) + road_clearance + y_offset
	else:
		var edge_offset := maxf(road_edge_offset, 0.0)
		var fraction := clampf((absf(offset) - edge_offset) / SHOULDER_WIDTH, 0.0, 1.0)
		var drop := lerpf(maxf(road_clearance - 0.08, 0.04), 0.025, fraction)
		result.y = terrain.mesh_height_for_local_position(result) + drop
	return result


static func _sample_offset_strip_section(center: Vector3, side: Vector3, offsets: Array[float], y_offset: float, terrain: TerrainBuilder, road_edge_offset: float, road_clearance: float, follow_road_surface: bool) -> PackedVector3Array:
	var samples := PackedVector3Array()
	samples.resize(offsets.size())
	for sample_index in range(offsets.size()):
		var offset := offsets[sample_index]
		var point := center + side * offset
		samples[sample_index] = _sample_offset_strip_vertex(point, offset, y_offset, terrain, road_edge_offset, road_clearance, follow_road_surface)
	return samples


static func _build_offset_strip_mesh(points: PackedVector3Array, inner_offset: float, outer_offset: float, y_offset: float, reverse: bool, terrain: TerrainBuilder, road_edge_offset: float, road_clearance: float, follow_road_surface: bool, longitudinal_step: float, cross_section_subdivisions: int, parent: Node) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Increase shoulder tessellation only in DEM-sensitive corridors identified
	# by collision/clearance surveys (1290-1350 m, 1380-1470 m, 1550-1630 m).
	# This keeps the rest of the full-route shoulder mesh at its normal density.
	var base_cross_count := maxi(cross_section_subdivisions, 1)
	# Shoulder collision must use the exact same distance-based, corner-stabilized
	# frame as the asphalt. An index-window tangent can rotate at unevenly sampled
	# bends and push the inner shoulder collider over the outer 0.3 m of asphalt.
	var cumulative_distances := _build_distance_lookup(points)
	var route_corner_frames := _build_route_corner_frames(points)
	var accumulated_distance := 0.0
	for i in range(points.size() - 1):
		var segment_start := points[i]
		var segment_end := points[i + 1]
		var segment_length := Vector2(segment_end.x - segment_start.x, segment_end.z - segment_start.z).length()
		var segment_mid_distance := accumulated_distance + segment_length * 0.5
		var refine_dem_facets := terrain != null and (
			(segment_mid_distance >= 1290.0 and segment_mid_distance <= 1350.0)
			or (segment_mid_distance >= 1380.0 and segment_mid_distance <= 1470.0)
			or (segment_mid_distance >= 1550.0 and segment_mid_distance <= 1630.0)
		)
		var refinement_factor := 4 if refine_dem_facets else 1
		var cross_count := base_cross_count * refinement_factor
		var segment_step := longitudinal_step / float(refinement_factor)
		var tangent_before := _sample_center_at_distance(
			points, cumulative_distances, maxf(0.0, segment_mid_distance - 1.0)
		)
		var tangent_after := _sample_center_at_distance(
			points, cumulative_distances, minf(cumulative_distances[cumulative_distances.size() - 1], segment_mid_distance + 1.0)
		)
		var tangent := tangent_after - tangent_before
		tangent.y = 0.0
		if tangent.length_squared() < 0.0001:
			tangent = _segment_tangent(points, i)
		else:
			tangent = tangent.normalized()
		tangent = _apply_corner_frame(tangent, segment_mid_distance, route_corner_frames)
		if tangent.length_squared() < 0.0001:
			accumulated_distance += segment_length
			continue
		var side := Vector3(-tangent.z, 0.0, tangent.x)
		var offsets: Array[float] = []
		for cross_index in range(cross_count):
			var cross_t0 := float(cross_index) / float(cross_count)
			var cross_t1 := float(cross_index + 1) / float(cross_count)
			var offset_inner := lerpf(inner_offset, outer_offset, cross_t0)
			var offset_outer := lerpf(inner_offset, outer_offset, cross_t1)
			offsets.append(offset_inner)
			offsets.append((offset_inner + offset_outer) * 0.5)
			if cross_index == cross_count - 1:
				offsets.append(offset_outer)
		var subdivisions := maxi(1, int(ceil(segment_length / maxf(segment_step, 0.025))))
		# Adjacent subsegments share their boundary cross-section. Build each
		# longitudinal sample once, then reuse it as the previous end and next
		# start. This preserves every original vertex position while avoiding
		# duplicate DEM height queries and temporary arrays.
		var section_samples: Array[PackedVector3Array] = []
		section_samples.resize(subdivisions * 2 + 1)
		for section_index in range(section_samples.size()):
			var section_t := float(section_index) / float(subdivisions * 2)
			var section_center := segment_start.lerp(segment_end, section_t)
			section_samples[section_index] = _sample_offset_strip_section(
				section_center, side, offsets, y_offset, terrain, road_edge_offset,
				road_clearance, follow_road_surface
			)
		for subdivision in range(subdivisions):
			var start_samples: PackedVector3Array = section_samples[subdivision * 2]
			var mid_samples: PackedVector3Array = section_samples[subdivision * 2 + 1]
			var end_samples: PackedVector3Array = section_samples[subdivision * 2 + 2]
			for cross_index in range(cross_count):
				var sample_base := cross_index * 2
				var inner_start := start_samples[sample_base]
				var mid_start := start_samples[sample_base + 1]
				var outer_start := start_samples[sample_base + 2]
				var inner_end := end_samples[sample_base]
				var mid_end := end_samples[sample_base + 1]
				var outer_end := end_samples[sample_base + 2]
				var inner_mid := mid_samples[sample_base]
				var center := mid_samples[sample_base + 1]
				var outer_mid := mid_samples[sample_base + 2]
				_append_quad(surface, inner_start, mid_start, inner_mid, center, reverse)
				_append_quad(surface, mid_start, outer_start, center, outer_mid, reverse)
				_append_quad(surface, inner_mid, center, inner_end, mid_end, reverse)
				_append_quad(surface, center, outer_mid, mid_end, outer_end, reverse)
		accumulated_distance += segment_length
		if i > 0 and i % 96 == 0:
			await parent.get_tree().process_frame
	surface.generate_normals()
	return surface.commit()


static func _add_offset_strip(points: PackedVector3Array, inner_offset: float, outer_offset: float, y_offset: float, material: Material, parent: Node, reverse: bool, terrain: TerrainBuilder = null, road_edge_offset: float = -1.0, road_clearance: float = 0.35, create_collision: bool = false, follow_road_surface: bool = false, strip_name: String = "") -> MeshInstance3D:
	var visual_step := 0.25 if create_collision else 0.5
	var visual_cross_subdivisions := 2 if create_collision else 1
	var visual_mesh := await _build_offset_strip_mesh(points, inner_offset, outer_offset, y_offset, reverse, terrain, road_edge_offset, road_clearance, follow_road_surface, visual_step, visual_cross_subdivisions, parent)
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = strip_name if not strip_name.is_empty() else "RoadDetailStrip"
	mesh_instance.mesh = visual_mesh
	mesh_instance.material_override = material
	parent.add_child(mesh_instance)
	if create_collision and visual_mesh != null and visual_mesh.get_surface_count() > 0:
		# Build collision from the exact rendered shoulder surface. A separately
		# coarsened mesh can leave narrow gaps on bends where the DEM facets change;
		# reusing the visual mesh guarantees the visible verge and its collider agree.
		add_mesh_collision(mesh_instance, parent)
	return mesh_instance

static func _total_length(points: PackedVector3Array) -> float:
	var total := 0.0
	for i in range(points.size() - 1):
		total += Vector2(points[i + 1].x - points[i].x, points[i + 1].z - points[i].z).length()
	return total


static func _build_distance_lookup(points: PackedVector3Array) -> PackedFloat32Array:
	var cumulative := PackedFloat32Array()
	cumulative.resize(points.size())
	if points.is_empty():
		return cumulative
	cumulative[0] = 0.0
	for i in range(1, points.size()):
		var segment_length := Vector2(points[i].x - points[i - 1].x, points[i].z - points[i - 1].z).length()
		cumulative[i] = cumulative[i - 1] + segment_length
	return cumulative


static func _sample_at_distance(points: PackedVector3Array, cumulative: PackedFloat32Array, distance: float) -> Vector3:
	if points.is_empty():
		return Vector3.ZERO
	if distance <= 0.0:
		return points[0]
	if distance >= cumulative[cumulative.size() - 1]:
		return points[points.size() - 1]
	# The old implementation rescanned the route from vertex zero for every
	# centre-line dash and guardrail sample. On the 5.5 km route that made these
	# loops quadratic. Binary search keeps the same interpolation in O(log N).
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


static func _tangent_at_distance(points: PackedVector3Array, cumulative: PackedFloat32Array, distance: float, total_length: float) -> Vector3:
	var before := _sample_at_distance(points, cumulative, maxf(0.0, distance - 0.5))
	var after := _sample_at_distance(points, cumulative, minf(total_length, distance + 0.5))
	var tangent := after - before
	tangent.y = 0.0
	return tangent.normalized()


static func _add_broken_center_line(points: PackedVector3Array, y_offset: float, material: Material, parent: Node, terrain: TerrainBuilder = null, road_clearance: float = 0.35) -> void:
	var cumulative := _build_distance_lookup(points)
	var total := cumulative[cumulative.size() - 1] if not cumulative.is_empty() else 0.0
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dash_length := 3.0
	var cycle_length := 9.0
	var half_line := 0.070
	var mesh_sample_step := 0.5
	var dash_count := int(ceil(total / cycle_length))
	for dash_index in range(dash_count):
		var dash_start := float(dash_index) * cycle_length
		var dash_end := minf(dash_start + dash_length, total)
		var segment_start := dash_start
		while segment_start < dash_end - 0.0001:
			var segment_end := minf(segment_start + mesh_sample_step, dash_end)
			var midpoint := (segment_start + segment_end) * 0.5
			var tangent := _tangent_at_distance(points, cumulative, midpoint, total)
			if tangent.length_squared() > 0.0001:
				var side := Vector3(-tangent.z, 0.0, tangent.x)
				var a := _sample_at_distance(points, cumulative, segment_start)
				var b := _sample_at_distance(points, cumulative, segment_end)
				var a_left := a - side * half_line
				var a_right := a + side * half_line
				var b_left := b - side * half_line
				var b_right := b + side * half_line
				if terrain != null:
					# Sample every generated marking vertex against the same DEM
					# triangle interpolation used by the rendered terrain mesh.
					var marking_clearance := road_clearance + 0.010
					a_left.y = terrain.mesh_height_for_local_position(a_left) + marking_clearance
					a_right.y = terrain.mesh_height_for_local_position(a_right) + marking_clearance
					b_left.y = terrain.mesh_height_for_local_position(b_left) + marking_clearance
					b_right.y = terrain.mesh_height_for_local_position(b_right) + marking_clearance
				else:
					a_left.y += y_offset
					a_right.y += y_offset
					b_left.y += y_offset
					b_right.y += y_offset
				_append_quad(surface, a_left, a_right, b_left, b_right, false)
			segment_start = segment_end
		if dash_index > 0 and dash_index % 128 == 0:
			await parent.get_tree().process_frame
	surface.generate_normals()
	var line := MeshInstance3D.new()
	line.name = "BrokenCentreLine"
	line.mesh = surface.commit()
	line.material_override = material
	parent.add_child(line)

static func _add_delineators(points: PackedVector3Array, lateral_offset: float, parent: Node, terrain: TerrainBuilder = null) -> void:
	var cumulative := _build_distance_lookup(points)
	var total := cumulative[cumulative.size() - 1] if not cumulative.is_empty() else 0.0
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
		var position := _sample_at_distance(points, cumulative, distance)
		var tangent := _tangent_at_distance(points, cumulative, distance, total)
		if tangent.length_squared() > 0.0001:
			var side := Vector3(-tangent.z, 0.0, tangent.x)
			for sign_value in [-1.0, 1.0]:
				var post_position: Vector3 = position + side * lateral_offset * sign_value
				post_position.y = terrain.mesh_height_for_local_position(post_position) + 0.36 if terrain != null else position.y + 0.36
				post_transforms.append(Transform3D(Basis.IDENTITY, post_position))
				reflector_transforms.append(Transform3D(Basis.IDENTITY, post_position + Vector3(0.0, 0.15, -0.055)))
		if post_index > 0 and post_index % 64 == 0:
			await parent.get_tree().process_frame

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

static func add_mesh_collision(mesh_instance: MeshInstance3D, parent: Node, collision_mesh: ArrayMesh = null) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = mesh_instance.name + "_Collision"
	var shape := CollisionShape3D.new()
	shape.name = "CollisionShape3D"
	var trimesh: ConcavePolygonShape3D = null
	var source_mesh: Mesh = collision_mesh if collision_mesh != null else mesh_instance.mesh
	if source_mesh != null:
		trimesh = source_mesh.create_trimesh_shape() as ConcavePolygonShape3D
		# Godot can return null for procedurally generated surfaces when its
		# automatic trimesh conversion rejects the surface. Rebuild the face
		# list directly from the triangle arrays as a deterministic fallback.
		if trimesh == null:
			var faces := PackedVector3Array()
			for surface_index in range(source_mesh.get_surface_count()):
				if source_mesh.surface_get_primitive_type(surface_index) != Mesh.PRIMITIVE_TRIANGLES:
					continue
				var arrays := source_mesh.surface_get_arrays(surface_index)
				var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				if indices.is_empty():
					for vertex_index in range(0, vertices.size() - 2, 3):
						var a: Vector3 = vertices[vertex_index]
						var b: Vector3 = vertices[vertex_index + 1]
						var c: Vector3 = vertices[vertex_index + 2]
						if (b - a).cross(c - a).length_squared() > 0.00000001:
							faces.append(a)
							faces.append(b)
							faces.append(c)
				else:
					for index_offset in range(0, indices.size() - 2, 3):
						var a: Vector3 = vertices[indices[index_offset]]
						var b: Vector3 = vertices[indices[index_offset + 1]]
						var c: Vector3 = vertices[indices[index_offset + 2]]
						if (b - a).cross(c - a).length_squared() > 0.00000001:
							faces.append(a)
							faces.append(b)
							faces.append(c)
			if faces.size() >= 3:
				trimesh = ConcavePolygonShape3D.new()
				trimesh.set_faces(faces)
		if trimesh != null:
			trimesh.backface_collision = true
		else:
			push_error("ROAD COLLISION: failed to build trimesh for %s (surfaces=%d)." % [mesh_instance.name, mesh_instance.mesh.get_surface_count()])
	shape.shape = trimesh
	var result_shape: Shape3D = shape.shape
	var result_faces := -1
	if result_shape is ConcavePolygonShape3D:
		result_faces = (result_shape as ConcavePolygonShape3D).get_faces().size()
	print("ROAD COLLISION RESULT: mesh=%s surfaces=%d shape_node=%s shape_type=%s faces=%d" % [
		mesh_instance.name,
		mesh_instance.mesh.get_surface_count() if mesh_instance.mesh != null else 0,
		shape.get_class(),
		result_shape.get_class() if result_shape != null else "null",
		result_faces
	])
	body.collision_layer = 1
	body.collision_mask = 3
	body.add_to_group("Road")
	body.add_child(shape)
	parent.add_child(body)
	return body


static func add_flat_ground_collision(parent: Node, ground_size: Vector2, surface_height: float = 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "FallbackGround_Collision"
	body.add_to_group("Road")
	body.position.y = surface_height - 0.1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(ground_size.x, 0.2, ground_size.y)
	shape.shape = box
	body.add_child(shape)
	parent.add_child(body)
	return body


## Guardrails are restricted to sustained sharper bends. Straight sections stay open;
## the outer side is selected from the signed change in route heading.
static func _add_curve_guardrails(points: PackedVector3Array, lateral_offset: float, parent: Node, terrain: TerrainBuilder = null) -> void:
	if points.size() < 3:
		return
	var cumulative := _build_distance_lookup(points)
	var total := cumulative[cumulative.size() - 1] if not cumulative.is_empty() else 0.0
	var sample_step := 4.0
	var sample_count := int(floor(total / sample_step)) + 1
	var positions: Array[Vector3] = []
	var sides: Array[int] = []
	var active: Array[bool] = []
	for sample_index in range(sample_count):
		var distance := minf(float(sample_index) * sample_step, total)
		var before := _tangent_at_distance(points, cumulative, maxf(0.0, distance - 9.0), total)
		var after := _tangent_at_distance(points, cumulative, minf(total, distance + 9.0), total)
		var signed_turn := before.x * after.z - before.z * after.x
		var turn_angle := absf(atan2(signed_turn, clampf(before.dot(after), -1.0, 1.0)))
		var rail_position := _sample_at_distance(points, cumulative, distance)
		if terrain != null:
			rail_position.y = terrain.mesh_height_for_local_position(rail_position)
		positions.append(rail_position)
		# 11 degrees over an 18 m window: avoid fitting rails to gentle bends.
		active.append(turn_angle >= deg_to_rad(11.0))
		sides.append(-1 if signed_turn > 0.0 else 1)
		if sample_index > 0 and sample_index % 128 == 0:
			await parent.get_tree().process_frame
	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.12, 0.76, 0.12)
	var post_transforms: Array[Transform3D] = []
	var rail_surface := SurfaceTool.new()
	rail_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rail_half_height := 0.10
	var rail_height := 0.68
	var rail_count := 0
	var guardrail_body := StaticBody3D.new()
	guardrail_body.name = "CurveGuardrail_Collision"
	for i in range(sample_count - 1):
		if not active[i] or not active[i + 1] or sides[i] != sides[i + 1]:
			continue
		var rail_tangent := _tangent_at_distance(points, cumulative, float(i) * sample_step, total)
		var side := Vector3(-rail_tangent.z, 0.0, rail_tangent.x) * float(sides[i])
		var a := positions[i] + side * lateral_offset + Vector3.UP * rail_height
		var b := positions[i + 1] + side * lateral_offset + Vector3.UP * rail_height
		var vertical := Vector3.UP * rail_half_height
		_append_quad(rail_surface, a - vertical, a + vertical, b - vertical, b + vertical, false)
		var segment := b - a
		var segment_length := segment.length()
		if segment_length > 0.05:
			var collision_shape := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(0.16, rail_half_height * 2.0, segment_length + 0.08)
			collision_shape.shape = box
			collision_shape.transform = Transform3D(Basis.looking_at(segment.normalized(), Vector3.UP), (a + b) * 0.5)
			guardrail_body.add_child(collision_shape)
		if i == 0 or not active[i - 1] or sides[i - 1] != sides[i]:
			post_transforms.append(Transform3D(Basis.IDENTITY, positions[i] + side * lateral_offset + Vector3.UP * 0.38))
		post_transforms.append(Transform3D(Basis.IDENTITY, positions[i + 1] + side * lateral_offset + Vector3.UP * 0.38))
		rail_count += 1
		if i > 0 and i % 128 == 0:
			await parent.get_tree().process_frame
	if rail_count == 0:
		# The collision body is allocated before segment generation because its
		# shapes are populated in the loop. A straight/gentle section has no
		# guardrail, so release that unused physics object instead of leaking its RID.
		guardrail_body.free()
		return
	var rail_mesh := MeshInstance3D.new()
	rail_mesh.name = "CurveGuardrailBeams"
	rail_surface.generate_normals()
	rail_mesh.mesh = rail_surface.commit()
	var rail_material := StandardMaterial3D.new()
	rail_material.albedo_color = Color(0.48, 0.51, 0.53)
	rail_material.metallic = 0.62
	rail_material.roughness = 0.48
	rail_mesh.material_override = rail_material
	parent.add_child(rail_mesh)
	parent.add_child(guardrail_body)
	var posts_multi := MultiMesh.new()
	posts_multi.transform_format = MultiMesh.TRANSFORM_3D
	posts_multi.mesh = post_mesh
	posts_multi.instance_count = post_transforms.size()
	for i in range(post_transforms.size()):
		posts_multi.set_instance_transform(i, post_transforms[i])
	var posts := MultiMeshInstance3D.new()
	posts.name = "CurveGuardrailPosts"
	posts.multimesh = posts_multi
	var post_material := StandardMaterial3D.new()
	post_material.albedo_color = Color(0.35, 0.37, 0.38)
	post_material.metallic = 0.45
	post_material.roughness = 0.62
	posts.material_override = post_material
	parent.add_child(posts)
