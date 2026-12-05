## The toolbar's operations row (PBToolbar._refresh_mode_ops): the mode's
## operations while a PBMesh is being edited, Object mode's otherwise.
extends GutTest

func _setup() -> Array:
	var tb := PBToolbar.new()
	add_child_autofree(tb)
	var ed := PBEditor.new()
	tb.editor = ed
	tb.set_editor(ed)
	var mesh := PBMesh.new()
	mesh.pb_mesh_data = PBMeshData.create_cube(1.0)
	add_child_autofree(mesh)
	return [tb, ed, mesh]

func _shown(tb: PBToolbar, key: String) -> bool:
	return tb._op_node(key).visible

## v0.9.192+sketchy.8: after editing a PBMesh in an element mode, selecting a
## plain MeshInstance3D or CSG node keeps that mode (the editor remembers it),
## and the row showed its operations, so Poibuilderize, CSG and Shading (Object
## mode's) were out of reach with the mode buttons disabled.
func test_no_active_mesh_shows_object_ops() -> void:
	var parts := _setup()
	var tb: PBToolbar = parts[0]
	var ed: PBEditor = parts[1]
	ed.active_mesh = parts[2]
	ed.select_mode = PBEditor.SelectMode.FACE
	assert_true(_shown(tb, "extrude_faces"), "Face mode's ops while editing a mesh")
	assert_false(_shown(tb, "poibuilderize"))
	ed.active_mesh = null
	assert_eq(ed.select_mode, PBEditor.SelectMode.FACE, "the editor keeps the element mode")
	for key in ["poibuilderize", "csg", "shading"]:
		assert_true(_shown(tb, key), "%s shows with no PBMesh active" % key)
	assert_false(_shown(tb, "extrude_faces"))
	ed.active_mesh = parts[2]
	assert_true(_shown(tb, "extrude_faces"), "back to Face mode's ops on the mesh")
