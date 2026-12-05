## PBIcons — the addon's own SVG icons (icons/), sized for the editor scale.
##
## The icons are 16 px SVGs imported at 1x, so at an editor display scale of
## 175 % the toolbar drew them at about half the size of the engine's own
## icons beside them. The SVG importer can scale with the editor
## (editor/scale_with_editor_scale), but .import files are not shipped (they
## are gitignored), so the source SVG is rasterized here at
## EditorInterface.get_editor_scale() instead. Outside the editor (headless
## tests) and at 100 % the imported texture is returned as is.
@tool
class_name PBIcons
extends RefCounted

const ICON_DIR := "res://addons/poibuilder/icons/"

## Icon file name -> Texture2D at the editor scale. The editor scale only
## changes on an editor restart, so the cache never goes stale.
static var _cache: Dictionary = {}

## The icon `icon_name` (e.g. "icon_move.svg") at the editor scale, or null
## when the file does not exist (callers fall back to text).
static func load_icon(icon_name: String) -> Texture2D:
	var path := ICON_DIR + icon_name
	if not ResourceLoader.exists(path):
		return null
	var scale := editor_scale()
	if is_equal_approx(scale, 1.0):
		return load(path)
	if _cache.has(icon_name):
		return _cache[icon_name]
	var tex: Texture2D = load(path)
	var svg := FileAccess.get_file_as_string(path)
	var img := Image.new()
	if not svg.is_empty() and img.load_svg_from_string(svg, scale) == OK:
		tex = ImageTexture.create_from_image(img)
	_cache[icon_name] = tex
	return tex

## The editor's display scale (1.0 outside the editor). Fixed pixel sizes
## next to the icons (button minimums, the logo) multiply by it.
static func editor_scale() -> float:
	if not Engine.is_editor_hint():
		return 1.0
	return EditorInterface.get_editor_scale()
