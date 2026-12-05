## PBAlphaDetect — Decides, from a texture's PIXELS, how its material should
## draw, and applies that to materials that declare no transparency.
##
## Why this exists: the retro exporters pick a texture's alpha handling from
## its PIXELS, not from the material (PBMapExporter._narrow_alpha_mode — an
## asset's declared mode is only ever narrowed). A water texture over a plane
## therefore bakes transparent on the PSP while the Godot preview — whose
## palette wrapper leaves transparency DISABLED — shows an opaque quad. The
## detection below mirrors the exporter's exact decision so the editor
## preview and the bake agree WITHOUT the author enabling anything:
##   no alpha channel                -> opaque (leave DISABLED)
##   alpha, every texel 1-bit        -> cutout (ALPHA_SCISSOR — also shadows)
##   alpha with in-between values    -> soft blend (TRANSPARENCY_ALPHA)
##
## The image decode runs once per texture (static cache); thresholds are the
## exporter's own (a < 250 counts as transparent, 4 < a < 250 is "soft").
@tool
class_name PBAlphaDetect
extends RefCounted

enum Mode { OPAQUE, CUTOUT, BLEND }

## Texture RID -> Mode. Editor-session cache; textures are immutable in
## practice (an edited image reimports as a new resource/RID).
static var _cache: Dictionary = {}

## Image file path -> [stamp, Mode], kept on disk across editor sessions: the
## Materials tab classifies every project texture when the editor starts, and
## reading back and decoding ~50 images cost ~200 ms of each startup. The
## stamp is the image's and its .import's modification times, so editing the
## image or reimporting it classifies it again.
const DISK_CACHE_FILE := "poibuilder_alpha_cache.cfg"
static var _disk_cache: Dictionary = {}
static var _disk_cache_loaded: bool = false
static var _disk_cache_dirty: bool = false
## While > 0, new classifications are held in memory (end_batch writes them).
static var _batch_depth: int = 0
## Test hook: a cache file to use outside the editor.
static var disk_cache_file_override: String = ""

## Classifies a texture's alpha in the exporter's terms.
static func classify_texture(tex: Texture2D) -> Mode:
	if tex == null:
		return Mode.OPAQUE
	var key := tex.get_rid()
	if _cache.has(key):
		return _cache[key]
	var path := _image_path(tex)
	var stamp := _file_stamp(path)
	if not stamp.is_empty():
		var hit: Variant = _disk_cache_entries().get(path)
		if hit is Array and hit.size() == 2 and hit[0] == stamp:
			_cache[key] = int(hit[1]) as Mode
			return _cache[key]
	var mode := _decode_mode(tex)
	_cache[key] = mode
	if not stamp.is_empty():
		_disk_cache[path] = [stamp, int(mode)]
		_disk_cache_dirty = true
		if _batch_depth == 0:
			_save_disk_cache()
	return mode

## Reads the texture's pixels back and decides its mode.
static func _decode_mode(tex: Texture2D) -> Mode:
	var mode := Mode.OPAQUE
	var img := tex.get_image()
	if img != null and not img.is_empty():
		if img.is_compressed():
			img = img.duplicate()
			img.decompress()
		match img.detect_alpha():
			Image.ALPHA_NONE:
				mode = Mode.OPAQUE
			Image.ALPHA_BLEND:
				# In-between alpha values exist: a genuine soft ramp.
				mode = Mode.BLEND
			_:
				# 1-bit channel: alpha exists but every texel is 0/255.
				mode = Mode.CUTOUT
	return mode

## Holds new classifications in memory until the matching end_batch (a scan
## of many textures then writes the cache file once).
static func begin_batch() -> void:
	_batch_depth += 1

static func end_batch() -> void:
	_batch_depth = maxi(_batch_depth - 1, 0)
	if _batch_depth == 0 and _disk_cache_dirty:
		_save_disk_cache()

## The image file a texture was imported from ("" for generated textures and
## sub-resources, which are not cached on disk).
static func _image_path(tex: Texture2D) -> String:
	var path := tex.resource_path
	if path.is_empty() or path.contains("::") or not FileAccess.file_exists(path + ".import"):
		return ""
	return path

static func _file_stamp(path: String) -> String:
	if path.is_empty() or _disk_cache_path().is_empty():
		return ""
	return "%d:%d" % [FileAccess.get_modified_time(path), FileAccess.get_modified_time(path + ".import")]

## The project's editor data folder (.godot/editor), or "" outside the editor
## (the game classifies the few textures it needs per session).
static func _disk_cache_path() -> String:
	if not disk_cache_file_override.is_empty():
		return disk_cache_file_override
	if not Engine.is_editor_hint() or not Engine.has_singleton(&"EditorInterface"):
		return ""
	var paths: Object = Engine.get_singleton(&"EditorInterface").get_editor_paths()
	if paths == null:
		return ""
	return paths.get_project_settings_dir().path_join(DISK_CACHE_FILE)

static func _disk_cache_entries() -> Dictionary:
	if not _disk_cache_loaded:
		_disk_cache_loaded = true
		var cfg := ConfigFile.new()
		if cfg.load(_disk_cache_path()) == OK and cfg.has_section("textures"):
			for path in cfg.get_section_keys("textures"):
				_disk_cache[path] = cfg.get_value("textures", path)
	return _disk_cache

static func _save_disk_cache() -> void:
	_disk_cache_dirty = false
	var file := _disk_cache_path()
	if file.is_empty():
		return
	var cfg := ConfigFile.new()
	for path in _disk_cache:
		if FileAccess.file_exists(path):
			cfg.set_value("textures", path, _disk_cache[path])
	cfg.save(file)

## Ensures a material DRAWS the transparency its texture carries. Materials
## that already declare a mode are untouched (never downgraded); opaque-art
## materials are untouched. When the material lives on disk (a saved .tres)
## the change is applied to a detached duplicate so the shared resource is
## never rewritten — the duplicate is returned; otherwise the same material
## is returned after in-place mutation.
static func ensure_transparency(mat: Material) -> Material:
	if mat == null or not (mat is StandardMaterial3D):
		return mat
	var sm := mat as StandardMaterial3D
	if sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return mat
	if sm.albedo_texture == null:
		return mat
	var mode := classify_texture(sm.albedo_texture)
	if mode == Mode.OPAQUE:
		return mat
	var target := BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR if mode == Mode.CUTOUT \
			else BaseMaterial3D.TRANSPARENCY_ALPHA
	if not sm.resource_path.is_empty():
		var dup := sm.duplicate() as StandardMaterial3D
		dup.resource_path = ""
		dup.transparency = target
		return dup
	sm.transparency = target
	return sm

## Test hook: clears the per-session texture cache, and forgets the disk
## cache's contents (the next lookup reads the file again).
static func clear_cache() -> void:
	_cache.clear()
	_disk_cache.clear()
	_disk_cache_loaded = false
	_disk_cache_dirty = false
