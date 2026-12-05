## The addon's helpers hold the plugin as `plugin: EditorPlugin`, so a call on
## it is only resolved when it runs: a method renamed or removed in the plugin
## (or its tool overlay) leaves callers that fail at runtime, and only on the
## path that reaches them. The placers did exactly that after the overlay split
## (sketchy.3): `plugin.tool_overlay.set_creation_extents()` errored on every
## mouse move, and their tests never set `plugin`. This test reads every addon
## script and checks each `plugin.<method>(` and `plugin.tool_overlay.<method>(`
## call against the scripts they land on.
extends GutTest

const ADDON_DIR := "res://addons/poibuilder"
const PLUGIN_SCRIPT := "res://addons/poibuilder/poibuilder_plugin.gd"
const OVERLAY_SCRIPT := "res://addons/poibuilder/gui/overlays/pb_tool_overlay.gd"

func _script_methods(path: String) -> Dictionary:
	var names := {}
	var script: Script = load(path)
	while script != null:
		for m in script.get_script_method_list():
			names[m["name"]] = true
		script = script.get_base_script()
	return names

func _collect_scripts(dir_path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for sub in dir.get_directories():
		_collect_scripts(dir_path.path_join(sub), out)
	for f in dir.get_files():
		if f.ends_with(".gd"):
			out.append(dir_path.path_join(f))

## Calls whose method `methods` (and `native`'s ClassDB methods) don't have,
## as "file:line method".
func _unresolved(pattern: String, methods: Dictionary, native: StringName) -> Array[String]:
	var re := RegEx.create_from_string(pattern)
	var scripts: Array[String] = []
	_collect_scripts(ADDON_DIR, scripts)
	var missing: Array[String] = []
	for path in scripts:
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for i in lines.size():
			if lines[i].strip_edges().begins_with("#"):
				continue
			for m in re.search_all(lines[i]):
				var name := m.get_string(1)
				if not methods.has(name) and not ClassDB.class_has_method(native, name):
					missing.append("%s:%d %s" % [path.get_file(), i + 1, name])
	return missing

func test_plugin_calls_resolve() -> void:
	var missing := _unresolved("\\bplugin\\.([a-z_][a-z0-9_]*)\\(",
		_script_methods(PLUGIN_SCRIPT), &"EditorPlugin")
	assert_eq(missing, [] as Array[String], "every plugin.<method>( call has a method to land on")

func test_tool_overlay_calls_resolve() -> void:
	var missing := _unresolved("\\btool_overlay\\.([a-z_][a-z0-9_]*)\\(",
		_script_methods(OVERLAY_SCRIPT), &"PanelContainer")
	assert_eq(missing, [] as Array[String], "every tool_overlay.<method>( call has a method to land on")
