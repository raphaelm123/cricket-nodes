# Cricket: how the parts fit together

Cricket is a Grasshopper-class visual programming plugin for SketchUp 2027. A recipe (graph of
nodes) lives inside a SketchUp procedural component and rebuilds when a control changes.

```
cricket/                 repository root
  cricket.rb             SketchUp loader                       (lead)
  cricket/engine.rb      loads core, geom, nodes               (lead)
  cricket/core/          types, graph, evaluator, formulas     (lead)   READ THESE FIRST, do not edit
  cricket/geom/          geometry algorithms                   (geometry agents)
  cricket/nodes/         node definitions                      (geometry agents)
  cricket/su/            procedure, writer, bridge, dialog     (lead)
  cricket/ui/            canvas: editor.html / .css / .js      (canvas agent)
  cricket/examples/      recipes as JSON
  mcp/                   MCP server                            (MCP agent)
  tools/                 dev server, offline renderer
  test/                  minitest files, one per area
```

## Ground rules
- core/, geom/ and nodes/ are pure Ruby with NO SketchUp API and no gems. They must run on Ruby
  3.4 (SketchUp) and 4.0 (here), start with `# frozen_string_literal: true`, and be quick: a
  typical graph must evaluate in well under 100 ms because people drag sliders.
- Millimetres and degrees everywhere. Z is up.
- Only edit files you own. If core needs a change, say so in your final report (or work around it).
- Never start, stop or talk to SketchUp. Only the lead does that.
- User-facing text: short, plain, British spelling, no jargon where a simple word exists.
- For a problem the user can fix, `raise Cricket::CricketError, 'plain sentence'`.
- No stubs, no TODOs: everything listed must work and be tested.
- Don't use git. Don't install packages. Keep any single command under about a minute.

## Data types (core/types.rb)
`V3` points and vectors, `Frame` planes, `Xform` transforms, `Curve` (points + closed + smooth),
`Surface` (rows[v][u] of points), `Mesh` (verts, faces as index lists CCW from outside, holes,
soften angle, color), `Instance` (shape Array + Xform; becomes copies of ONE component),
`Part` (from Output). Closed curves and closed surfaces do not repeat the seam point.
Objects are immutable; methods return new objects.

- Mesh faces may have more than 4 corners if they are flat. The writer splits non-flat faces.
- Solids should be closed (watertight), outward-facing, with no duplicate vertices.
- `soften: 30` hides edges flatter than 30 degrees. Use it for round things; 0 for boxes.
- Repeated identical things must be `Instance`s sharing the same `shape` Array object.

## Nodes (core/registry.rb)
```ruby
Cricket.node 'divide_curve', 'Divide curve', category: 'Curves', keywords: %w[points split],
             doc: 'Places points evenly along a curve.' do
  input :curve, :curve
  input :count, :int, default: 10, min: 1, doc: 'Number of gaps, so an open curve gives count + 1 points'
  output :points, :point, access: :list
  output :tangents, :vector, access: :list
  compute { |i| ... { points: [...], tangents: [...] } }   # or just the value if there is one output
end
```
Lists are handled by the evaluator (read the comment in core/evaluator.rb): declare how much one
step needs (`:item`, `:list`, `:grid`) and the engine loops over anything deeper. So write the
simple case only. A block may use `next value` for early return. ids are snake_case. `doc` is what
both people and an AI read to choose a node, so say what it does, and what comes out in what order.
Inputs with `default: nil` are required unless `required: false`.
Categories: Controls, Maths, Lists, Vectors, Curves, Surfaces, Solids, Patterns, Transform, Finish.

## Geometry API shared between the two geometry agents
Agent CURVES owns and writes FIRST (geom/curve.rb, geom/frame_tools.rb), adding to the core classes:
```ruby
Curve#length  Curve#at(t) Curve#tangent(t)      # t = 0..1 by true arc length
Curve#divide(count) -> [V3]                      # open: count+1 points; closed: count points
Curve#params(count) -> [t]   Curve#resample(count) -> Curve   # count segments, keeps closed/smooth
Curve#frames(ts) -> [Frame]                      # origin on the curve, z = tangent, no twisting (rotation minimising)
Curve#reverse  Curve#plane -> Frame (best fit)  Curve#normal  Curve#area (signed about its normal)
Curve#planar?(tol)  Curve#closest(point) -> [t, V3, distance]  Curve#contains?(point)
Curve#offset(distance) -> Curve                  # flat curves; positive = outwards for closed curves
Curve#clean -> Curve                             # no duplicate or (for polylines) collinear points
Curve.join([Curve]) Curve.circle(frame, radius, segments) Curve.interpolate(points, closed:, samples:)
```
Agent MESHES owns geom/mesh.rb, geom/surface.rb, geom/triangulate.rb, geom/voronoi.rb ...:
```ruby
Mesh.join([Mesh]) -> Mesh   Mesh#weld(tol)  Mesh#closed?  Mesh#volume  Mesh#area  Mesh#bounds
Mesh#face_center(i)  Mesh#face_normal(i)  Mesh#edges -> [[a, b]]  Mesh#flip
Surface#at(u, v) Surface#normal(u, v) Surface#frame(u, v)  # u, v = 0..1, smooth interpolation if smooth
Surface#to_mesh  Curve#to_mesh (flat closed curve -> one n-gon face)
```

## Canvas protocol
The canvas is one HTML page in SketchUp's HtmlDialog (Chromium). Page to host:
`window.sketchup.cricket(JSON.stringify(msg))`. Host to page: `window.CricketUI.receive(msg)` with an object.
Outside SketchUp the page talks to tools/dev_server.rb with `POST /rpc` (body msg, reply = array of msgs).

Page -> host (`t` is the kind):
| t | fields |
|---|---|
| ready | |
| graph | graph, rev: the user changed the recipe (send the whole recipe) |
| set | node, input, value, final (false while dragging), rev: one value changed |
| new / open / example | - / ref / id |
| create_copy | graph (open as a separate recipe) |
| thumbnail | node, ref, ticket. Returns a thumbnail message with node, ticket and up to 240 projected line segments from the existing result. |
| preview | nodes: [ids], numbers: highlight these results in the SketchUp view, with the position in the list if numbers is true |
| tags | node: ask for the tags of the model |
| table | graph, node, name, data (base64): read a CSV or Excel file into a table_file node |
| press | node: count a push button one further |
| film | node, frames: save pictures of a slider running from low to high |
| inspect | node, port, limit: ask for more values |
| zoom | frame the component in SketchUp |
| export / import | graph as file; host shows the file dialog |
| help `{page}` | host opens a page of `core/help.rb` in the browser: `first_steps` or `problem` |
| pick / picked | node, mode, index: use the SketchUp selection, or select what was picked |
| page | node, page: one page of a Drawing sheet as a picture |
| sheets / cut / save_pack | node: save LayOut or PDF, a cutting file, or everything; the host asks where |
| dimension | node: click two points in the model |
| handles / place_handle | - / node: show the handles in the model, or click the point for the handle of one slider |
| script | graph, node, script {name, inputs, outputs, code}: write a Ruby node. Only this message gives a script leave to run |
| bake | replace: turn the component, or a copy, into ordinary geometry |

core/canvas_commands.rb and su/editor.rb hold the smaller ones.

Host -> page:
| t | fields |
|---|---|
| init | nodes: [node specs], categories: [names], examples: [{id, name, doc, preview: [[type, upstream indices]]}], version, host: "sketchup" or "dev" |
| graph | graph, ref, rev, origin: "open", "mcp", "undo" - replace what is shown |
| values | values: {node: value}, origin: controls moved in Entity Info |
| result | rev + core/report.rb output: ok, ms, error, nodes{id: {ms, error, warning, later (true: a workshop node that waits until nothing changes, 'click': until somebody asks, 'gate': a Data gate is off), idle (nothing needs it now), outputs{port: {type, depth, count, shape, sample}}}}, parts, stats |
| tags | node, items: [names] |
| dragged | node, inputs: {value, min, max}: a handle was dragged in the model |
| values_of | node, port, items: [text], total |
| components | items: [{ref, name, recipe, active}] |
| page | node, names, page, svg, text |
| script_ok / script_bad | node / text |
| closed | the component was deleted or deselected: show the start screen |
| toast | level: "info" / "error", text |

### Browser only: tabs, edits and runs
A browser can have the canvas open twice, lose an answer, or get one late. So that a result is never taken for another, the page
adds `tab`, `ref` and `edit` to what it sends to tools/dev_server.rb. SketchUp neither sends nor gets any of this, and messages
without `tab` are always answered.

| Field | Says | Made by |
|---|---|---|
| tab | which browser page is asking: random text, new each time it loads | page |
| ref | which recipe | host |
| edit | which state of the recipe: goes up with every change that can change the model | page |
| run | which calculation: goes up with every result, also one that failed | host |
| server | 8 letters, new each time the server starts. Part of every `ref` | host |

One tab at a time works here: the one that sent `ready` or `take_over` last. Every `result` carries `run`, `server`, `ref`, and
`edit` when it was given.

| Page -> host | |
|---|---|
| ready | this tab is at work now, and `edit` may start afresh |
| take_over | the same, for a tab that was open already. Answer: init, graph, result, components; without graph and result when no recipe is open |
| open_file | graph: a recipe from a file. It is stored as it is, unknown nodes included, and gets a new `ref`. Answer: graph, result, components, or an error toast |
| graph | works on the recipe `ref` and makes it the open one. An unknown `ref`, as after a restart, is added under that name |

What puts another recipe on the screen (`new`, `open`, `example`, `create_copy`, `open_file`, `take_over`) also carries `keep: {ref, graph, changed}`, the
recipe that is there now. `changed`: it has a change that got no result. The server stores it when it does not know it, and takes the change. With
`take_over`, where another tab may have changed the same recipe, its own stays and this one becomes a copy, `<name> (kept)`. An `info` toast tells of it.

| Host -> page | Instead of the answer, when nothing was changed |
|---|---|
| elsewhere | another tab is at work |
| refused | `edit`: the newest edit this tab has sent. The one in the message was older |
| resend | `set` or `work_out` for a recipe that is not open here: send the whole `graph` |

The page uses an answer with a whole recipe (graph, exposed) only while the recipe it was asked for is open and unchanged.

## Bridge protocol (MCP server <-> SketchUp)
Each SketchUp writes `%LOCALAPPDATA%\cricket\bridges\<port>.json` = {port, pid, token, started, version}.
TCP on 127.0.0.1, one JSON per line. Request `{id, token, method, params}`; reply `{id, ok, result}` or `{id, ok:false, error}`.
`ref` is a component reference (string); leave it out for the selected or most recently used one.
`report` below is core/report.rb output.

| method | params | result |
|---|---|---|
| status | | {version, sketchup, model, components, active} |
| nodes | | [node specs] |
| components | | [{ref, name, recipe, nodes, copies, controls: [{id, label, type, value, min, max, options}], active}] |
| create | graph, position [x,y,z]?, name? | {ref, name, report} |
| get | ref? | {ref, name, graph} |
| edit | ref?, ops | {ref, graph, report} (ops: see Graph#edit in core/graph.rb) |
| replace | ref?, graph | {ref, report} |
| check | graph | {problems, report} without building anything |
| set | ref?, values {node: value} | {ref, report} |
| inspect | ref?, node, port?, limit? | {node, outputs: {port: {type, depth, count, shape, values: [text]}}} |
| variant | ref?, values?, position?, name? | {ref, name, report}: a separate copy with its own values |
| screenshot | view? (iso/top/front/back/left/right/current), width?, height?, ref? (zoom to it) | {png: base64} |
| examples | | [{id, name, doc}] |
| example | id, position? | {ref, name, report} |
| cut_file | ref?, node?, kind (dxf, svg) | {node, text, report}: the caller writes the file |
| save_pack | ref?, node?, folder | saves everything Export makes |
| bake | ref?, replace? | ordinary geometry |
| search | ref?, goal, controls, seconds; then do: "more" | finds better slider values |
| remove | ref | {removed} |
| open_editor | ref? | {opened} |

## Lists on ports (0.8)
A node may have `"lists": { "in.points": ["flatten"], "out.mesh": ["reverse", "graft"] }`. Ways: reverse, simplify, flatten, graft; they work
in that order, and flatten beats graft. See `core/port_lists.rb`. The op `set` takes the whole object, or null. A port that no longer exists is
left out when a recipe is opened. An own node made of nodes keeps its switches as long as it is packed; unpacking asks to take them off first.

## Controls that come and go (0.9.5)
A node may have `"show_when": { "node": "roof", "is": true }`; the ways are is, is_not, above and below. `core/conditions.rb` decides for SketchUp
(`get_widget_states` in `su/procedure.rb`) and `M.rule` and `M.hidden` in `ui/model.js` for the canvas; `test/fixtures/conditions.json` holds the
cases for both. The op `set` takes the whole object, or null, and refuses a wrong one; opening a recipe never does. SketchUp asks again after a
change in Entity Info but not after one from code, so `Host.replace` and `Host.restyle` select the component again when something appears or goes.

## A slider as a box to type in (0.9.6)
A slider may have `"number_box": true`. `core/slider_info.rb` makes the control for SketchUp, both the slider and the box, and `M.tooFine` in
`ui/model.js` knows when a box is impossible. A length typed past `max` takes `max` along (`SliderInfo.widen`, `M.widen`). The op `set` takes true or false and refuses it for other nodes; opening a recipe leaves it out there.
Seen in SketchUp 27.0.300: the box always shows two decimals and rounds what is typed, passes nothing on that is outside its range, and rebuilds
after every digit that gives a valid number. Without a `maxValue` it stops at 99.99 and shows, and hands back, wrong values. A box for whole numbers ignores a decimal point, so `17.5` becomes `175` or `17`; that is why a value
with a unit always gets the box with decimals.

## Handles in the model (0.9.7)
A slider may have `"handle": true`, or a hash with the point that somebody clicked (`Finder#link`). Nothing means no handle. The op `set` takes true,
null or that hash and refuses it for other nodes; opening a recipe leaves a wrong one out.
`core/handles.rb` finds the places without SketchUp: it works the recipe out with a slightly different value, and once more with a larger change to see
whether what moves goes on evenly. `Handle#kind` is `:side` (an outer side), `:point` (goes along a line) or `:bend` (has a `path` of value and place).
After a change `Finder#renew` moves them along without a new search. `PATIENCE` is the longest it may take to work the recipe out once.
`su/handle_tool.rb` draws and drags them. SketchUp gives clicks only to the active tool, so this is one, and it looks for one handle per timer tick. A drag
is one undo step (`Host.replace(join: true)`). When the last rebuild took longer than `LIVE`, an outline moves and the shape follows when the mouse rests.
`HandleSpotTool` is `DimensionTool` with one click and the points that move.

## Scripts (0.8)
`init` and `library` carry `scripts: { examples, mine }`. `save_script` with `script` and perhaps `replace` answers `script_kept`,
`script_ask` or `script_bad`. `core/guard.rb` stops a script after its time or 4 GB; one single huge sum inside Ruby itself cannot be stopped.

## What a shape says about its making (0.8)
`Mesh#making` goes along with a solid to Export: sheet metal folds, timber work, bent or fitted tubes, the path of a hot wire. It needs `mark`
(two parts are only equal when it is equal) and `transform`. With `bar` it goes in the saw list; with `extras` it adds files of its own.

## Finer files (0.9)
`Finer.run(...)` works a recipe out once more in smaller steps for Export; `Finer.count` and `Finer.turn` are the normal value outside such a run.
A node with an input for the number of sides goes in `Finer::ROUND`. `FabricationPack#refine` takes a finer part only where it is clearly the same part as
in the model, and says in the notes which were kept as they are. Free curves go through `Flow` (arcs that flow into each other), round faces in STEP
through `StepRound`. Files never come from SketchUp's own geometry.

## Icons (0.9)
Every node needs a picture in `ui/icons.js` (test/menu_test.rb checks it). `ruby tools/node_sheet.rb` makes docs/Cricket nodes.pdf from the menu, the
texts of the nodes and these pictures: run it after adding a node.
