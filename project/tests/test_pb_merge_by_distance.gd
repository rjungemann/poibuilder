## Tests for merge_by_distance (sketchy.16): Blender's Merge by Distance.
## Vertices closer than the distance merge onto the first of them; vertex ids
## are shared-vertex group indexes, and none means the whole mesh.
extends GutTest

## A cube with one corner split in two: the first position of the group at
## `corner` moved by `offset`, so it no longer welds with the others.
func _split_cube(corner: Vector3, offset: Vector3) -> PBMeshData:
	var data := PBMeshData.create_cube(1.0)
	for sv in data.shared_vertices:
		if data.positions[sv.indices[0]].distance_to(corner) < 0.001:
			data.positions[sv.indices[0]] += offset
			break
	data.shared_vertices = PBMeshData.build_welds_from_positions(data.positions, PBMeshOps.WELD_TOLERANCE)
	data.invalidate_caches()
	return data

func test_merges_a_split_corner_back():
	var data := _split_cube(Vector3(0.5, 0.5, 0.5), Vector3(0.0005, 0, 0))
	assert_eq(data.shared_vertices.size(), 9, "the split corner is two vertices")
	var result := PBMeshOps.merge_by_distance(data, PackedInt32Array(), 0.001)
	assert_true(result["ok"], str(result.get("error", "")))
	assert_eq(result["removed"], 1)
	assert_eq(data.shared_vertices.size(), 8)
	assert_eq(data.faces.size(), 6, "no face lost")
	assert_eq(data.validate(), "")

func test_a_shorter_distance_leaves_it():
	var data := _split_cube(Vector3(0.5, 0.5, 0.5), Vector3(0.0005, 0, 0))
	var before := PBCommand.copy_mesh_data(data)
	var result := PBMeshOps.merge_by_distance(data, PackedInt32Array(), 0.0004)
	assert_true(result["ok"])
	assert_eq(result["removed"], 0)
	assert_true(PBCommand.mesh_data_matches(before, data), "nothing changed")

func test_only_the_given_vertices_merge():
	var data := _split_cube(Vector3(0.5, 0.5, 0.5), Vector3(0.0005, 0, 0))
	# Split a second corner too.
	for sv in data.shared_vertices:
		if data.positions[sv.indices[0]].distance_to(Vector3(-0.5, -0.5, -0.5)) < 0.001:
			data.positions[sv.indices[0]] += Vector3(0, 0.0005, 0)
			break
	data.shared_vertices = PBMeshData.build_welds_from_positions(data.positions, PBMeshOps.WELD_TOLERANCE)
	data.invalidate_caches()
	assert_eq(data.shared_vertices.size(), 10)
	var ids := PackedInt32Array()
	for i in data.shared_vertices.size():
		if data.positions[data.shared_vertices[i].indices[0]].distance_to(Vector3(0.5, 0.5, 0.5)) < 0.01:
			ids.append(i)
	assert_eq(ids.size(), 2, "the first corner's two vertices")
	var result := PBMeshOps.merge_by_distance(data, ids, 0.001)
	assert_eq(result["removed"], 1, "only the first corner merged")
	assert_eq(data.shared_vertices.size(), 9)

func test_merged_vertices_move_onto_the_first():
	var data := _split_cube(Vector3(0.5, 0.5, 0.5), Vector3(0.0005, 0, 0))
	var first := -1
	for i in data.shared_vertices.size():
		if data.positions[data.shared_vertices[i].indices[0]].distance_to(Vector3(0.5, 0.5, 0.5)) < 0.01:
			first = i
			break
	var target := data.positions[data.shared_vertices[first].indices[0]]
	PBMeshOps.merge_by_distance(data, PackedInt32Array(), 0.001)
	var at_target := 0
	for p in data.positions:
		if p.distance_to(target) < 1e-6:
			at_target += 1
	assert_eq(at_target, 3, "the corner's three positions sit on the first vertex")

func test_refuses_to_flatten_the_whole_mesh():
	var data := PBShapeFactory.create_shape(&"plane")
	var before := PBCommand.copy_mesh_data(data)
	var result := PBMeshOps.merge_by_distance(data, PackedInt32Array(), 100.0)
	assert_false(result["ok"])
	assert_true(PBCommand.mesh_data_matches(before, data), "untouched")

func test_collapsed_faces_are_dropped():
	# A cube squashed flat in Y by a large distance: the side faces collapse,
	# the top and bottom become one sheet. Whatever is left has no zero-area
	# triangles.
	var data := PBMeshData.create_cube(1.0)
	for i in data.positions.size():
		data.positions[i].y *= 0.0004
	data.shared_vertices = PBMeshData.build_welds_from_positions(data.positions, PBMeshOps.WELD_TOLERANCE)
	data.invalidate_caches()
	var result := PBMeshOps.merge_by_distance(data, PackedInt32Array(), 0.001)
	assert_true(result["ok"], str(result.get("error", "")))
	assert_eq(result["removed"], 4)
	for f in data.faces:
		var ix: PackedInt32Array = f.get_indexes()
		for t in range(0, ix.size(), 3):
			assert_gt((data.positions[ix[t + 1]] - data.positions[ix[t]]).cross(
				data.positions[ix[t + 2]] - data.positions[ix[t]]).length(), 1e-9, "no zero-area triangles")
