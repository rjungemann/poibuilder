---
title: Interface
lead: A toolbar that never hides, a floating overlay, a material dock, a UV bottom panel.
---

:::shot toolbar.png
Every operation for the current mode is one click on the persistent row under the 3D toolbar.
:::

## Toolbar

The bar is one row *below* Godot's 3D toolbar. It stays visible with nothing selected; context buttons disable instead of vanishing, and it wraps onto a second line only when the viewport is narrow. Left to right:

| Group | Controls | Notes |
|---|---|---|
| PoiBuilder menu | the logo | [[btn:materials::PoiBuilder Dock]], [[btn:uv::UV Editor]], [[btn:panel::Overlay Panel]] (pins the overlay so it does not auto-hide), [[btn:recover::Reset Panel Position]], [[btn:settings::Display Settings]] (grid, wireframe, selection and hover opacity, Time of Day), [[btn:env::Time of Day]] (Dawn / Day / Dusk / Night relights the edited scene), [[btn:export::Export…]] (PBM default, or GLB: modern bake, then retro baked map), [[btn:docs::Documentation]]. Its first line is the version. |
| Selection modes | [[btn:object]] / [[btn:vertex]] / [[btn:edge]] / [[btn:face]] / [[btn:texture]] | Vertex [[kbd:H]], Edge [[kbd:J]], Face [[kbd:K]], Texture [[kbd:6]]. Object is the toolbar button (unbound by default). |
| Space | [[btn:space]] | Cycles Element / Object / World ([[kbd:X]]); the tooltip names the current one. |
| Shapes | [[btn:new_shape]], [[btn:edit_params]] | New Shape lists every primitive (including [[btn:ngon::Ngon]]), then [[btn:trim_walls]]. Edit Params shows only while the selected mesh is a pristine, unedited factory shape. |
| Operations | the current mode's | Face: [[btn:extrude]], [[btn:inset]], [[btn:bevel]], [[btn:merge]], [[btn:subdivide]], [[btn:detach]], [[btn:delete]], and under ⋮ [[btn:connect]], [[btn:collapse]], [[btn:fill_hole]], [[btn:knife]]. Edge: [[btn:extrude]] (fins), [[btn:bevel]], [[btn:bridge]], [[btn:loopcut]], [[btn:connect]], [[btn:collapse]], [[btn:fill_hole]], [[btn:knife]]. Vertex: [[btn:weld]], [[btn:merge_distance::Merge by Distance]], [[btn:connect]], [[btn:collapse]], [[btn:fill_hole]], [[btn:knife]]. Object: [[btn:merge_objects]], [[btn:mirror]], [[btn:center_pivot]], [[btn:freeze_transform::Freeze Xform]], [[btn:smooth_auto::Auto Smooth]], the CSG menu ([[btn:csg_union]], [[btn:csg_subtract]], [[btn:csg_intersect]]), [[btn:poibuilderize]], and the Shading menu ([[btn:obj_lit::Lit]], [[btn:obj_shadow::Cast Shadows]]). Texture: [[btn:uv::UV]]. Grey = wrong selection; the tooltip says what it needs. |
| Select | the Select menu | [[btn:select_all::All]], [[btn:invert_selection::Invert]], [[btn:grow_selection::Grow]], [[btn:shrink_selection::Shrink]], [[btn:select_coplanar::Coplanar]], [[btn:select_similar::Similar]], [[btn:select_boundary::Boundary]], [[btn:face_loop::Loop]], [[btn:face_ring::Ring]]. Invert [[kbd:Ctrl]]+[[kbd:I]], Grow [[kbd:Alt]]+[[kbd:G]], Shrink [[kbd:Shift]]+[[kbd:Alt]]+[[kbd:G]], Coplanar [[kbd:Alt]]+[[kbd:C]], Loop [[kbd:Alt]]+[[kbd:L]], Ring [[kbd:Alt]]+[[kbd:R]]. |
| Snap | [[btn:grid]] and the step readout | Opens **Grid Settings** under it: snap, draw on grid, show grid, unit, subdivisions, rotate step, elevation, and element snapping ([[btn:vertex_snap::Vertex Snap]], [[btn:proportional::Soft Selection]] and its radius). See [Grid](grid.html). |

Move, Rotate and Scale are Godot's own buttons in the row above ([[kbd:W]] [[kbd:E]] [[kbd:R]]): PoiBuilder follows them while editing, and disables Godot's Q/V buttons then.

Scale tooltip, verbatim: axis handles scale freely; the **center square** scales all axes together (Shift + center on faces insets).

Shading for every selected object (PBMesh, MeshInstance3D, CSG) uses mixed-checkbox semantics: all on = checked, all off / mixed = unchecked, and checking synchronizes the whole selection. Rebindable as *Object: Toggle Lit / Cast Shadows*.

## Overlay

A compact floating panel in the viewport.

- Selection readout while something is selected.
- Drag readout while dragging.
- Params modal for shape create and bevel.
- **⚙ Edit Emitter Properties** while a placed particle emitter is in the
  selection — the fine-tuning surface for
  [emitters](materials.html#particle-emitters)
  (count, size, speed, spread, blending, flipbook). It works from object
  mode too; the emitter session stays open even while no mesh is selected.
- Drag it by the header. Pin it with the PoiBuilder menu's [[btn:panel::Overlay Panel]]; recover it with [[btn:recover::Reset Panel Position]].

Grid Settings and Display Settings are not in the overlay: each opens under its toolbar button and closes when you click away. Grid Settings can float in a panel of their own instead, and Merge by Distance and Auto Smooth show their setting in one. The creation hint is in the banner at the top of the viewport. So the overlay only ever shows what belongs to the selected mesh.

Params modal rules (do not mix these up):

- **Shape create / Edit Params:** Apply commits, Cancel restores. Clicking elsewhere **cancels**.
- **Bevel:** clicking elsewhere **applies**.
- Any mode or tool change applies the open modal first.
- [[kbd:Esc]] before the confirming create-click creates nothing.

## Docks

- **PoiBuilder** — six modes on one dock: **Material** (palette,
  per-face assignment, UV tiling, tint, scroll), **Shapes** (always-armed
  primitive placement, with its own shape cards instead of the material
  palette), **Paint** (the splat brush), **Stamp** (decals), **Sprite**
  (billboard placement), and **Particles** (click-to-place emitters). The modes are a row of icon buttons at the top of the dock;
  hover one for its name and how the mode works. The line at the bottom says
  what the mode is using (the brush, the stamp, the armed shape, the emitter
  and the map's particle budget) and what is selected.
  See [Materials](materials.html) and [Paint & stamps](paint.html).

  It is a regular Godot dock. A fresh editor layout puts it **below the
  Inspector**. Drag its tab to any other dock slot, float it as a window, or
  move it to the **bottom panel**, where the palette and the tools sit side by
  side. Below the mode row, the palette and the tools scroll together. Godot
  remembers where you put it. It fits a narrow column (about
  200 px), and the plugin never moves your other docks.
- **UV Editor** — bottom panel, can pop out to a window. See [UV editor](uv.html).

## Status

During creation the banner at the top of the viewport shows a hint (base drag, then height), with the extents in metres under it. Directional shapes (doors, stairs) display an orange facing arrow on the base plane; holding [[kbd:Ctrl]] locks the arrow direction so lateral sizing won't flip the facing. Environment presets write a scene meta the export reads. While a placement mode is armed (paint, stamp, sprite, shapes, particles) the same banner says how to leave it. It is a pure readout and never eats clicks.

> [gotcha] The toolbar never hides. If a button is grey, read its tooltip — it is waiting for faces, or edges, or two objects.
