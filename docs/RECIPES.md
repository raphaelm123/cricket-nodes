# Writing Cricket recipes

A recipe is a graph of nodes, saved as JSON inside a SketchUp component. When somebody moves a slider the
recipe runs again and the component is rebuilt. This guide is for people and for AI assistants.
Every node with its inputs and outputs is listed in [NODES.md](NODES.md).

Lengths are millimetres, angles are degrees, Z is up.

## The smallest useful recipe

```json
{"name": "Post", "nodes": [
  {"id": "height", "type": "slider", "label": "Height", "publish": true,
   "inputs": {"value": 900, "min": 300, "max": 2400, "unit": "mm"}},
  {"id": "post", "type": "box", "inputs": {"width": 90, "depth": 90, "height": "@height"}},
  {"id": "out", "type": "output", "inputs": {"geometry": "@post", "name": "Post", "material": "#c8a26a"}}
]}
```

| Field | Meaning |
|---|---|
| `id` | Your own short name for the node: letters, digits and `_`, starting with a letter. |
| `type` | Which node it is, from NODES.md. |
| `label` | What people read on the canvas and in Entity Info. Optional. |
| `publish` | `true` shows this control in SketchUp's Entity Info. Only for nodes of the Controls category. |
| `show_when` | Shows it there only while it matters: `{"node": "roof", "is": true}`. See below. Optional. |
| `number_box` | `true` shows a slider there as a box to type in. See below. Optional. |
| `handle` | `true` gives a slider a handle to drag in the model. See below. Optional. |
| `inputs` | Values and wires. Anything you leave out keeps its default. |
| `note` | A remark for whoever reads the recipe. Optional. |
| `pos` | Place on the canvas. Leave it out and Cricket arranges the nodes. |

A recipe may also have `doc` (one sentence about it) and `groups`: `[{"title": "Treads", "nodes": ["a", "b"]}]`.
A group with `"collapsed": true` shows as one small box on the canvas. That changes nothing in the result.

### Controls that come and go

`show_when` hides a control in Entity Info until another one makes it useful. `node` is a toggle, choice or slider, followed by one of these:

| | |
|---|---|
| `{"node": "roof", "is": true}` | the switch is on (`false`: off) |
| `{"node": "facade", "is": ["Glass", "Fins"]}` | the choice is one of these |
| `{"node": "facade", "is_not": "None"}` | it is anything else |
| `{"node": "floors", "above": 3}` or `"below"` | the number is larger, or smaller, than this |

It works for controls with `publish` and for the nodes that have a button in Entity Info (Export, Drawing sheet, Cutting file, Picture, Table
from a file). It never changes the shape: a hidden control keeps its value. What depends on a hidden control is hidden with it. If the condition
cannot be right, for example because the node is gone, the control is simply shown and the node says what is wrong.

### A box to type in

A slider with `"number_box": true` is a box for typing in Entity Info, for sizes that must be exact. SketchUp cannot show both for one value. On the
canvas it stays a slider, whose number can be typed too. A length (`"unit": "mm"`) can be typed past `max`, which goes along.
Any other number stops at `max`: SketchUp does not take a digit that goes past it, so with a `max` of 300 typing 500 gives 50. Below `min` the
old value comes back.
`step` is what one press on the arrows adds; the box itself takes any value. With a `unit` it takes two decimals. Without one it takes whole numbers,
as long as `min`, `max` and `step` are whole. When these are finer than 0.01 it stays a slider, because SketchUp's box would round the value.

### Handles in the model

A slider with `"handle": true` can be dragged on the shape itself, after pressing *Handles in the model* in Entity Info. Without it a slider has no
handle. It need not be in Entity Info. Cricket finds the place by changing the slider a little and looking at what moves: an outer side, or else a
corner, edge or hole inside. The handle of an angle goes along its bend. A length can be dragged up to `max` and typed past it.

A person can also choose the point by clicking it in the model, with *Choose the point yourself* on the canvas. `handle` then holds that point.
Don't write that by hand. Some sliders move nothing that can be followed, such as a number of shelves that keeps the height. Then SketchUp says
so in the line at the bottom. A recipe that takes longer than 5 seconds to work out has no handles, so SketchUp is not held up.

## Values and wires

- `"@post.mesh"` wires in the output called mesh of the node post. `"@post"` means its first output.
- `["@a", "@b.mesh"]` joins several wires into one list.
- A point or vector is `[x, y, z]`. A list of points is `[[0, 0, 0], [100, 0, 0]]`.
- A plane is a point (then it lies flat), or `{"origin": [0, 0, 500], "normal": [1, 0, 0]}`, or a wire.
- A curve can be typed in: `{"points": [[0, 0, 0], [500, 0, 0], [500, 300, 0]], "closed": true}`.
- A colour is `"#rrggbb"` or the name of a material in the model.

Wires convert what they carry when the meaning is clear: a plane used as a point gives its origin, a point used
as a plane lies flat, a number used as a vector points that far up, a curve used as a number gives its length,
a surface used as a mesh is turned into one.

## Lists

You rarely need a loop. A wire can carry one value, a list, or a list of lists (a grid), and each node repeats itself
as often as needed. NODES.md says what every input takes for one step.

**One at a time.** An input that takes one value is given a list: the node runs once per item, and its result is a list.

| Input gets | Node | Result |
|---|---|---|
| radius `[10, 20, 30]` | `circle` | 3 circles |
| a grid of 4 x 6 points | `circle` (as its plane) | 4 lists of 6 circles |

**The same value for all.** A single value next to a list is used for every item. `circle` with 3 planes and radius
50 gives 3 circles of radius 50.

**Side by side.** Two lists are read together: first with first, second with second. They must be the same length,
otherwise the node stops and says so. Take both counts from the same slider and this never happens.

**A grid with a list.** Each row goes with one item. A grid of 4 x 6 points with a list of 4 radii gives every row
its own radius.

**Whole lists.** An input marked "list of" takes the complete list: `polyline` turns 6 points into one
polyline. Give it a grid of 4 x 6 points and it makes 4 polylines, one per row.

**Useful list nodes**

| To do this | Use |
|---|---|
| every combination of two lists | `cross` |
| one flat list from a grid | `flatten` |
| rows into columns | `transpose` |
| rows of a fixed size | `split_every` |
| each item with the next one | `pairs` |
| keep some, drop the rest | `filter`, `cull_pattern`, `every_nth` |
| add lists end to end | `merge`, or a list of wires |
| the row and column of each item | `grid_index` |

`divide_curve` counts gaps: 10 gives 11 points on an open curve, and 10 on a closed one. When something else must
match that number, take it from the result (`divide_curve.t` is a list of the right length) instead of the slider.

## Your own nodes and loops

A recipe can hold nodes made of other nodes, under `blocks`. On the canvas select some nodes and press Ctrl + M. Inside such a
node, `{"from": "in:width"}` reads its input `width`:

```json
{"name": "Growing", "nodes": [
  {"id": "grow", "type": "loop", "inputs": {"node": "Grow", "times": 10, "a": 1}}],
 "blocks": {"my:grow": {"name": "Grow",
  "inputs": [{"name": "x", "label": "X", "type": "number"}],
  "outputs": [{"name": "y", "label": "Y", "type": "number", "from": "f.result"}],
  "nodes": [{"id": "f", "type": "formula", "inputs": {"formula": "x * 2", "x": {"from": "in:x"}}}]}}}
```

`loop` runs such a node again and again: what comes out goes back in for the next round, the first output into the first input
or into the input of the same name. An input called `round` gets the number of the round. Use it when a step needs the result
of the step before, for growth, subdivision or a walk. For everything else a list is simpler and faster.

## Copies or separate shapes?

If the pieces are **the same**, draw one at the origin, lying on the ground, and use `place`. It puts a copy on every
plane, and all copies share one SketchUp component, so a thousand of them cost little. `scale`, `turn` and
`colours` can still differ for every copy. For a few variants use `place_choice`.

If the pieces **really differ** in shape (panels with different openings, voronoi cells), feed the list straight into
the solid node and it makes one solid per item. Keep that to some hundreds.

## Outputs

`output` hands geometry to SketchUp. Use one per kind of part, so that each gets its own name, material and tag:
"Posts", "Rail", "Glass". With no output node at all, Cricket shows the loose ends of the graph, which is handy
while you are still trying things. An output can be switched off with a `toggle` wired into `output.enabled`.

## Controls

Publish the three to eight values somebody would want to change, and work the rest out from them with `formula`.
Give each a label, sensible limits, a step, and unit `"mm"` when it is a length.

| Control | For |
|---|---|
| `slider` | numbers |
| `toggle` | on or off |
| `choice` | one of a few options; `choice.index` drives `pick` |
| `colour` | a colour or material |
| `curve_map` | shaping a number along a curve you draw; published, it is a button in Entity Info that opens the curve in its own window |
| `drawn_curves`, `drawn_points`, `drawn_faces` | things sketched inside the component; always give a fallback |

Any other input can get a control too: right-click it on the canvas > **Show in Entity Info**, or use the edit
`{"op": "expose", "id": "shelf", "input": "thickness"}`.

## Patterns that work

### Blend, cut and fill (fields)

Inputs of the *Fields* nodes take solids, curves and points as they are. Chain them and end with one `field_mesh`:
`field_blend` (join with a fillet) > `field_cut` (holes; use `field_cylinder` and `field_box` as tools, they are quicker than
solids) > `field_fill` (lattice and skin; `near` makes the walls thicker somewhere) > `field_mesh` (resolution) > `output`.
Only `field_mesh` takes time. Keep a step (longest side / resolution) smaller than the thinnest wall.

### Points on a curve, then place

Posts that turn as they go, with a rail on top. `divide_curve.t` runs from 0 to 1 and is the usual way to make
something change along a curve.

```json
{"name": "Twisting fence", "nodes": [
  {"id": "count", "type": "slider", "label": "Posts", "publish": true, "inputs": {"value": 40, "min": 5, "max": 120}},
  {"id": "height", "type": "slider", "label": "Height", "publish": true, "inputs": {"value": 1200, "min": 500, "max": 2500, "unit": "mm"}},
  {"id": "path", "type": "wave", "inputs": {"from": [0, 0, 0], "to": [6000, 0, 0], "amplitude": 500, "waves": 1.5, "direction": [0, 1, 0]}},
  {"id": "spots", "type": "divide_curve", "inputs": {"curve": "@path", "count": "@count"}},
  {"id": "turn", "type": "formula", "inputs": {"formula": "x * 180", "x": "@spots.t"}},
  {"id": "post", "type": "box", "inputs": {"width": 120, "depth": 30, "height": "@height"}},
  {"id": "posts", "type": "place", "inputs": {"shape": "@post", "planes": "@spots.points", "turn": "@turn"}},
  {"id": "top", "type": "move", "inputs": {"geometry": "@path", "by": "@height"}},
  {"id": "rail", "type": "pipe", "inputs": {"curve": "@top", "radius": 40}},
  {"id": "out_posts", "type": "output", "inputs": {"geometry": "@posts", "name": "Posts", "material": "#c8a26a"}},
  {"id": "out_rail", "type": "output", "inputs": {"geometry": "@rail", "name": "Rail", "material": "#3b4652"}}
]}
```

If the pieces must follow the direction of the curve, use the planes of `frames_along` instead of points.

### Surface to panels, sized by an attractor

Two curves make a surface, the surface is divided into panels, and the openings grow near two points.
`attractor.strength` is 1 at an attractor and fades to 0 at the radius; `remap` turns it into any range.

```json
{"name": "Attractor facade", "nodes": [
  {"id": "base", "type": "wave", "inputs": {"from": [0, 0, 0], "to": [12000, 0, 0], "amplitude": 900, "waves": 1, "direction": [0, 1, 0]}},
  {"id": "top", "type": "line", "inputs": {"from": [0, 600, 6000], "to": [12000, 600, 6000]}},
  {"id": "skin", "type": "loft_surface", "inputs": {"curves": ["@base", "@top"]}},
  {"id": "cells", "type": "panels", "inputs": {"surface": "@skin", "u": 24, "v": 12, "kind": "hexagons"}},
  {"id": "sun", "type": "attractor", "inputs": {"point": "@cells.centres", "attractors": [[4000, 0, 3500], [9500, 0, 1500]], "radius": 4500}},
  {"id": "opening", "type": "remap", "inputs": {"value": "@sun.strength", "from_low": 0, "from_high": 1, "to_low": 0.15, "to_high": 0.8}},
  {"id": "frames", "type": "frame_panels", "inputs": {"panel": "@cells.panels", "opening": "@opening", "thickness": 120}},
  {"id": "out", "type": "output", "inputs": {"geometry": "@frames.frames", "name": "Frames", "material": "#d9d4c8"}},
  {"id": "glass", "type": "output", "inputs": {"geometry": "@frames.glass", "name": "Glass", "material": "Glass"}}
]}
```

### A grid that reacts

`grid_points` gives rows of points. Anything worked out from them keeps the same rows, so sizes and positions stay
matched without extra effort. Here `flatten` is used on both lists just before `place`, which wants one long list.

```json
{"name": "Rippling field", "nodes": [
  {"id": "n", "type": "slider", "label": "Per side", "publish": true, "inputs": {"value": 24, "min": 4, "max": 60}},
  {"id": "high", "type": "slider", "label": "Highest", "publish": true, "inputs": {"value": 900, "min": 100, "max": 3000, "unit": "mm"}},
  {"id": "pts", "type": "grid_points", "inputs": {"nx": "@n", "ny": "@n", "sx": 200, "sy": 200}},
  {"id": "xyz", "type": "point_parts", "inputs": {"point": "@pts"}},
  {"id": "h", "type": "formula", "inputs": {
    "formula": "a * (0.55 + 0.45 * cos(hypot(x - 1800, y - 1500) / 6))", "x": "@xyz.x", "y": "@xyz.y", "a": "@high"}},
  {"id": "size", "type": "vector", "inputs": {"x": 1, "y": 1, "z": "@h"}},
  {"id": "one", "type": "box", "inputs": {"width": 150, "depth": 150, "height": 1}},
  {"id": "spots", "type": "flatten", "inputs": {"list": "@pts"}},
  {"id": "sizes", "type": "flatten", "inputs": {"list": "@size"}},
  {"id": "field", "type": "place", "inputs": {"shape": "@one", "planes": "@spots", "scale": "@sizes"}},
  {"id": "out", "type": "output", "inputs": {"geometry": "@field", "name": "Blocks", "material": "#b9c7c2"}}
]}
```

The block is 1 mm high and gets its height from `scale`, so all 576 are copies of one component.

### Stacked and twisted sections

Copies of one outline, each turned a little more, joined by `loft`. `series` and `range` are where most stacks begin.

```json
{"name": "Twisted tower", "nodes": [
  {"id": "floors", "type": "slider", "label": "Floors", "publish": true, "inputs": {"value": 24, "min": 3, "max": 60}},
  {"id": "twist", "type": "slider", "label": "Twist", "publish": true, "inputs": {"value": 90, "min": 0, "max": 270, "unit": "deg"}},
  {"id": "t", "type": "range", "inputs": {"start": 0, "end": 1, "count": "@floors"}},
  {"id": "z", "type": "formula", "inputs": {"formula": "x * (a - 1) * 3200", "x": "@t", "a": "@floors"}},
  {"id": "width", "type": "curve_map", "inputs": {"x": "@t", "points": [[0, 1], [0.6, 0.45], [1, 0.7]], "low": 6000, "high": 16000}},
  {"id": "turn", "type": "formula", "inputs": {"formula": "x * a", "x": "@t", "a": "@twist"}},
  {"id": "plan", "type": "rectangle", "inputs": {"width": "@width", "height": "@width", "corner_radius": 1800}},
  {"id": "turned", "type": "rotate", "inputs": {"geometry": "@plan", "angle": "@turn"}},
  {"id": "stacked", "type": "move", "inputs": {"geometry": "@turned", "by": "@z"}},
  {"id": "slabs", "type": "extrude", "inputs": {"curve": "@stacked", "height": 350}},
  {"id": "inner", "type": "offset_curve", "inputs": {"curve": "@stacked", "distance": -700}},
  {"id": "core", "type": "loft", "inputs": {"curves": "@inner"}},
  {"id": "out_slabs", "type": "output", "inputs": {"geometry": "@slabs", "name": "Floors", "material": "#ece8df"}},
  {"id": "out_glass", "type": "output", "inputs": {"geometry": "@core", "name": "Glass", "material": "Glass"}}
]}
```

## When something is wrong

| Message | What to do |
|---|---|
| The lists have different lengths | Use one slider for both counts, or take the count from the list itself with `length`. |
| Waiting for ... | Nothing is wrong here. Repair the node it names. |
| Expected curve, got a point | You wired the wrong output. Check the name after the dot. |
| ... needs a value or a wire | A required input is empty. |
| Nothing appears | Is there an `output`? Is it enabled? Are the sizes in millimetres? |
| It is slow | Look at the time on each node. Use `place` for equal pieces, and lower counts and resolutions. |

## Trying recipes without SketchUp

```
ruby tools/render_recipe.rb my.json my.png              # report and picture
ruby tools/render_recipe.rb my.json my.png --sheet      # iso, front, right and top in one picture
ruby tools/render_recipe.rb my.json my.png --view 60,15 --set height=1500 --size 1600x1000
ruby tools/render_recipe.rb my.json                     # report only
```

The report lists errors, slow nodes, and for every part the number of faces and copies, its size, and whether the
solids are closed. Uncoloured faces drawn in blue-grey are seen from the back: that solid is inside out.
