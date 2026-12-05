extends GutTest

## Tests for PBShapeTrim: architectural moulding profiles and path sweep generation.

func test_profile_points_generation() -> void:
	for p_type in [PBShapeTrim.ProfileType.FLAT, PBShapeTrim.ProfileType.CHAMFER,
			PBShapeTrim.ProfileType.ROUND, PBShapeTrim.ProfileType.COVE,
			PBShapeTrim.ProfileType.OGEE, PBShapeTrim.ProfileType.STEPPED]:
		var pts := PBShapeTrim.get_profile_points(p_type, 0.1, 0.2)
		assert_gte(pts.size(), 4, "Profile %d should have at least 4 points" % p_type)
		# Verify bounding box
		for p in pts:
			assert_gte(p.x, 0.0, "Profile x depth should be >= 0")
			assert_lte(p.x, 0.1001, "Profile x depth should be <= width")
			assert_gte(p.y, 0.0, "Profile y height should be >= 0")
			assert_lte(p.y, 0.2001, "Profile y height should be <= height")

func test_extrude_profile_straight_wall() -> void:
	var path := PackedVector3Array([
		Vector3(0.0, 0.0, 0.0),
		Vector3(4.0, 0.0, 0.0)
	])
	var md := PBShapeTrim.create_wall_trim(path, PBShapeTrim.ProfileType.CHAMFER, 0.1, 0.2, false)
	assert_not_null(md, "Wall trim mesh data should not be null")
	assert_gt(md.faces.size(), 0, "Wall trim should have faces")
	assert_gt(md.positions.size(), 0, "Wall trim should have vertices")

	# Open path with 5 profile segments has 5 side quads + 2 caps = 7 faces
	assert_eq(md.faces.size(), 7, "Chamfer trim with 5 profile quads + 2 caps = 7 faces")

func test_extrude_profile_closed_room_perimeter() -> void:
	var path := PackedVector3Array([
		Vector3(0.0, 0.0, 0.0),
		Vector3(5.0, 0.0, 0.0),
		Vector3(5.0, 0.0, 5.0),
		Vector3(0.0, 0.0, 5.0)
	])
	var md := PBShapeTrim.create_wall_trim(path, PBShapeTrim.ProfileType.ROUND, 0.1, 0.2, true)
	assert_not_null(md, "Closed room perimeter trim should not be null")
	assert_gt(md.faces.size(), 0, "Closed room perimeter trim should have faces")

	# Closed room perimeter should be a continuous tube / loop with 0 open boundary edges
	var boundaries := PBSelectionOps.select_boundary_edges(md)
	assert_eq(boundaries.size(), 0, "Closed wall trim loop should be watertight/manifold with no boundary edges")

func test_sweep_uvs_tile_by_world_length() -> void:
	# UVs must tile in world metres (the plugin's 1x1 m convention), NOT
	# normalize one 0..1 span across the run — a long run stretched the
	# texture instead of repeating it.
	for run_len in [1.0, 10.0]:
		var path := PackedVector3Array([Vector3.ZERO, Vector3(run_len, 0.0, 0.0)])
		var md := PBShapeTrim.create_wall_trim(path, PBShapeTrim.ProfileType.FLAT, 0.1, 0.2, false)
		assert_not_null(md, "straight trim should build")
		var max_u := 0.0
		for uv in md.textures0:
			max_u = maxf(max_u, uv.x)
		assert_almost_eq(max_u, run_len, 0.001,
			"%.0f m run should span %.0f m of U (tiles by length)" % [run_len, run_len])

## sketchy.12: no profile repeats a point. Ogee's upper arc ended on (0, h)
## and the closing point added it again, so every Ogee trim carried a strip of
## zero-area triangles (4 at the default settings).
func test_profiles_have_no_repeated_points_or_zero_area_triangles():
	for profile in [PBShapeTrim.ProfileType.FLAT, PBShapeTrim.ProfileType.CHAMFER,
			PBShapeTrim.ProfileType.ROUND, PBShapeTrim.ProfileType.COVE,
			PBShapeTrim.ProfileType.OGEE, PBShapeTrim.ProfileType.STEPPED]:
		var pts := PBShapeTrim.get_profile_points(profile, 0.05, 0.15, 4)
		for i in range(1, pts.size()):
			assert_gt(pts[i].distance_to(pts[i - 1]), 0.0001, "profile %d point %d differs from the one before" % [profile, i])
		var values := PBShapeParams.get_default_values(&"trim")
		values["profile"] = float(profile)
		var md := PBShapeParams.build(&"trim", values)
		var degenerate := 0
		for f in md.faces:
			var ix: PackedInt32Array = f.get_indexes()
			for t in range(0, ix.size(), 3):
				if (md.positions[ix[t + 1]] - md.positions[ix[t]]).cross(md.positions[ix[t + 2]] - md.positions[ix[t]]).length() < 1e-9:
					degenerate += 1
		assert_eq(degenerate, 0, "profile %d trim has no zero-area triangles" % profile)

## sketchy.13: a fine trim (millimetres deep, many arc segments) has a normal
## at every corner; triangles that small were skipped as zero-area.
func test_fine_trims_have_normals_everywhere():
	var values := PBShapeParams.get_default_values(&"trim")
	values["profile"] = float(PBShapeTrim.ProfileType.ROUND)
	values["length"] = 48.18
	values["depth"] = 0.00511
	values["height"] = 0.561
	values["arc_segments"] = 14.0
	values["upside_down"] = 1.0
	for flip in [0.0, 1.0]:
		values["flip_side"] = flip
		var md := PBShapeParams.build(&"trim", values)
		var zero := 0
		for n in md.calculate_normals():
			if n.length() < 0.5:
				zero += 1
		assert_eq(zero, 0, "no zero normals (flip_side %s)" % flip)
