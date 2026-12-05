extends GutTest

## Tests for PBObjectOps: merge, mirror, pivot, freeze transform, and probuilderize.

var cube_a: PBMesh
var cube_b: PBMesh

func before_each() -> void:
	cube_a = autofree(PBMesh.new())
	cube_a.pb_mesh_data = PBMeshData.create_cube(1.0)
	cube_a.rebuild()

	cube_b = autofree(PBMesh.new())
	cube_b.pb_mesh_data = PBMeshData.create_cube(1.0)
	cube_b.position = Vector3(3.0, 0.0, 0.0)
	cube_b.rebuild()

# ==============================================================================
# Merge Objects
# ==============================================================================

func test_merge_meshes() -> void:
	var success := PBObjectOps.merge_meshes(cube_a, [cube_b])
	assert_true(success, "Merge meshes should succeed")
	assert_eq(cube_a.pb_mesh_data.faces.size(), 12, "Merged cube should have 12 faces (6 + 6)")
	assert_eq(cube_a.pb_mesh_data.positions.size(), 48, "Merged cube should have 48 vertices (24 + 24)")

	# Check that donor positions were shifted by (3, 0, 0)
	var found_shifted := false
	for p in cube_a.pb_mesh_data.positions:
		if p.x > 2.0:
			found_shifted = true
			break
	assert_true(found_shifted, "Donor vertices should be offset by donor's relative transform")

## v0.9.192+sketchy.8: donor faces keep their own materials (appended to the
## target's slots); they took the target's material at whatever slot index
## they had. A target without materials keeps the default on its own faces.
func test_merge_keeps_each_mesh_material() -> void:
	var red := StandardMaterial3D.new()
	cube_b.pb_mesh_data.materials = [red]
	assert_true(PBObjectOps.merge_meshes(cube_a, [cube_b]))
	var md := cube_a.pb_mesh_data
	for fi in range(6):
		assert_eq(md.get_face_material(md.faces[fi]), PBMeshData.get_default_material(),
			"target face %d keeps the default material" % fi)
	for fi in range(6, 12):
		assert_eq(md.get_face_material(md.faces[fi]), red, "donor face %d keeps its material" % fi)

## v0.9.192+sketchy.8: every per-vertex array stays as long as the positions.
func test_merge_keeps_per_vertex_arrays_whole() -> void:
	var c := PackedColorArray()
	c.resize(cube_b.pb_mesh_data.positions.size())
	c.fill(Color.RED)
	cube_b.pb_mesh_data.colors = c
	cube_a.pb_mesh_data.textures1 = cube_a.pb_mesh_data.textures0.duplicate()
	assert_true(PBObjectOps.merge_meshes(cube_a, [cube_b]))
	var md := cube_a.pb_mesh_data
	assert_eq(md.validate(), "", "merged data is consistent")
	assert_eq(md.colors.size(), md.positions.size(), "colors cover the target too")
	assert_eq(md.colors[0], Color.WHITE, "the target's vertices get white")
	assert_eq(md.colors[md.positions.size() - 1], Color.RED, "the donor keeps its colors")
	assert_eq(md.textures1.size(), md.positions.size(), "UV2 covers the donor too")

## v0.9.192+sketchy.8: a donor mirrored relative to the target is reversed,
## so its faces still point outward.
func test_merge_mirrored_donor_points_outward() -> void:
	cube_b.scale = Vector3(-1, 1, 1)
	assert_true(PBObjectOps.merge_meshes(cube_a, [cube_b]))
	var md := cube_a.pb_mesh_data
	var center := Vector3(3, 0, 0)
	for fi in range(6, 12):
		var f: PBFace = md.faces[fi]
		var norm: Vector3 = PBMath.normal_from_positions(md.positions, f.get_indexes())
		var centroid: Vector3 = PBMath.average(md.positions, f.get_distinct_indexes())
		assert_gt(norm.dot(centroid - center), 0.0, "mirrored donor face %d points outward" % fi)

## v0.9.192+sketchy.8: donor smoothing groups move past the target's, so the
## two meshes don't smooth into each other.
func test_merge_shifts_donor_smoothing_groups() -> void:
	cube_a.pb_mesh_data.faces[0].smoothing_group = 1
	cube_b.pb_mesh_data.faces[0].smoothing_group = 1
	assert_true(PBObjectOps.merge_meshes(cube_a, [cube_b]))
	assert_eq(cube_a.pb_mesh_data.faces[0].smoothing_group, 1)
	assert_eq(cube_a.pb_mesh_data.faces[6].smoothing_group, 2)

# ==============================================================================
# Mirror Object
# ==============================================================================

func test_mirror_mesh_data() -> void:
	var md: PBMeshData = cube_a.pb_mesh_data
	var success := PBObjectOps.mirror_mesh_data(md, Vector3.AXIS_X)
	assert_true(success, "Mirror should succeed")

	# Check that every face still has an outward-facing normal
	for fi in range(md.faces.size()):
		var f: PBFace = md.faces[fi]
		var norm: Vector3 = PBMath.normal_from_positions(md.positions, f.get_indexes())
		var centroid: Vector3 = PBMath.average(md.positions, f.get_distinct_indexes())
		assert_gt(norm.dot(centroid), 0.0, "Face %d normal should point outward after mirror" % fi)

# ==============================================================================
# Pivot Tools
# ==============================================================================

func test_center_pivot() -> void:
	# Offset all positions by (5, 5, 5)
	var md: PBMeshData = cube_a.pb_mesh_data
	for i in range(md.positions.size()):
		md.positions[i] += Vector3(5.0, 5.0, 5.0)

	var success := PBObjectOps.center_pivot(cube_a)
	assert_true(success, "Center pivot should succeed")
	assert_almost_eq(cube_a.position.x, 5.0, 0.001, "Node position should be compensated by +5 on X")
	assert_almost_eq(cube_a.position.y, 5.0, 0.001, "Node position should be compensated by +5 on Y")
	assert_almost_eq(cube_a.position.z, 5.0, 0.001, "Node position should be compensated by +5 on Z")

	# Bounding box of vertices should now be centered at origin
	var avg := PBMath.average(md.positions)
	assert_almost_eq(avg.length(), 0.0, 0.001, "Vertex positions should now be centered at origin")

func test_freeze_transform() -> void:
	cube_a.transform.origin = Vector3(2.0, 3.0, 4.0)
	cube_a.transform.basis = Basis.from_scale(Vector3(2.0, 2.0, 2.0))

	var success := PBObjectOps.freeze_transform(cube_a)
	assert_true(success, "Freeze transform should succeed")
	assert_true(cube_a.transform.is_equal_approx(Transform3D.IDENTITY), "Transform should reset to identity")

	# Vertices of a unit cube scaled by 2 and translated by (2, 3, 4) should span [1, 3] on X
	var min_x := INF
	var max_x := -INF
	for p in cube_a.pb_mesh_data.positions:
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
	assert_almost_eq(min_x, 1.0, 0.001)
	assert_almost_eq(max_x, 3.0, 0.001)

# ==============================================================================
# Probuilderize
# ==============================================================================

func test_probuilderize_box_mesh() -> void:
	var mi: MeshInstance3D = autofree(MeshInstance3D.new())
	var box := BoxMesh.new()
	box.size = Vector3(1.0, 1.0, 1.0)
	mi.mesh = box

	var result: PBMesh = autofree(PBObjectOps.probuilderize(mi))
	assert_not_null(result, "Probuilderize should return PBMesh")
	assert_not_null(result.pb_mesh_data, "PBMesh should have valid pb_mesh_data")
	# BoxMesh has 12 triangles (2 per cube side)
	assert_eq(result.pb_mesh_data.faces.size(), 12, "BoxMesh should convert to 12 triangular faces")
	assert_eq(result.pb_mesh_data.positions.size(), 36, "12 triangles * 3 corners = 36 vertices (Position-Privacy)")

	# Verify winding: all faces must have outward normals
	var md: PBMeshData = result.pb_mesh_data
	for fi in range(md.faces.size()):
		var f: PBFace = md.faces[fi]
		var norm: Vector3 = PBMath.normal_from_positions(md.positions, f.get_indexes())
		var centroid: Vector3 = PBMath.average(md.positions, f.get_distinct_indexes())
		assert_gt(norm.dot(centroid), 0.0, "Face %d normal must point outward" % fi)

func test_poibuilderize_csg_box() -> void:
	var csg_box := CSGBox3D.new()
	csg_box.size = Vector3(2.0, 2.0, 2.0)
	get_tree().root.add_child(csg_box)
	var result: PBMesh = autofree(PBObjectOps.poibuilderize_csg(csg_box))
	get_tree().root.remove_child(csg_box)
	csg_box.free()

	assert_not_null(result, "Poibuilderize CSG should return PBMesh")
	assert_not_null(result.pb_mesh_data)
	assert_gt(result.pb_mesh_data.faces.size(), 0)
	assert_gt(result.pb_mesh_data.positions.size(), 0)

func test_poibuilderize_preserves_tangents() -> void:
	# Hand-built triangle with explicit tangents — the modern-asset case:
	# normal-mapped GLTF imports carry tangents that must survive conversion,
	# or the material's normal map breaks on the converted PBMesh.
	var verts := PackedVector3Array([Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0)])
	var indices := PackedInt32Array([0, 1, 2])
	var uvs := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(0, 1)])
	var normals := PackedVector3Array([Vector3(0, 0, 1), Vector3(0, 0, 1), Vector3(0, 0, 1)])
	var tangents := PackedFloat32Array([1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var mi := MeshInstance3D.new()
	mi.mesh = am
	var result: PBMesh = autofree(PBObjectOps.poibuilderize(mi))
	mi.free()

	assert_not_null(result, "Poibuilderize should return PBMesh")
	var md: PBMeshData = result.pb_mesh_data
	assert_eq(md.tangents.size(), md.positions.size() * 4,
			"Poibuilderize must preserve per-vertex tangents (4 floats per corner)")
	assert_almost_eq(float(md.tangents[3]), 1.0, 0.001, "Tangent values (incl. W handedness) must survive")
