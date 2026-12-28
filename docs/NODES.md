# Cricket nodes

400 nodes. Made by `ruby tools/node_docs.rb`; do not edit by hand.
How recipes and lists work is in [RECIPES.md](RECIPES.md).

- [Controls](#controls): `button` `choice` `colour` `curve_map` `drawn_curves` `drawn_faces` `drawn_points` `model_geometry` `note` `profile` `slider` `slider_2d` `table_file` `tagged_geometry` `text` `toggle`
- [Maths](#maths): `add` `blend_numbers` `compare` `divide` `ease` `fibonacci` `formula` `function` `logic` `mass_addition` `min_max` `multiply` `noise` `normalise` `number_wave` `power` `random` `range` `ready_formula` `ready_numbers` `remainder` `remap` `ripples` `round_to` `script` `series` `spread` `subtract` `sum` `switch` `trig`
- [Lists](#lists): `clean_list` `compare_lists` `cross` `cull_pattern` `data_gate` `dictionary` `dispatch` `every_nth` `filter` `first_last` `flatten` `freeze` `grid_index` `group_by_key` `insert_item` `item` `join_text` `length` `list_index` `loop` `match_lists` `merge` `pairs` `panel` `pick` `random_pick` `remove_item` `repeat` `replace_item` `replace_text` `reverse` `row` `shift` `shuffle` `sort_by` `split_every` `split_text` `stack_lists` `sublist` `table_column` `table_lookup` `text_to_number` `transpose` `unique` `weave` `weighted_random` `wrap`
- [Vectors](#vectors): `adjust_plane` `amplitude` `attractor` `between` `closest_point` `cross_product` `curve_attractor` `dot_product` `field_vortex` `fit_plane` `grid_points` `hex_points` `inside_curve` `midpoint` `noise_vector` `plane` `plane_parts` `plane_through` `plane_xyz` `point` `point_clusters` `point_parts` `polar_points` `random_points` `sphere_points` `unit_vector` `vector`
- [Measure](#measure): `angle` `bend_radius` `bounding_box` `clash` `clearance` `closest_on_curve` `closest_on_shape` `component_info` `curve_gap` `curve_info` `curve_pieces` `distance` `height_of` `line_hits` `meeting_lines` `mesh_info` `oriented_box` `point_at_length` `quantity` `silhouette` `size_of` `slope_of` `text_with_numbers`
- [Curves](#curves): `arc` `arc_3_points` `catenary` `chamfer_curve` `circle` `close_curve` `control_curve` `curve_intersections` `curve_through` `cut_curve` `divide_by_length` `divide_curve` `ellipse` `evaluate_curve` `explode_curve` `extend` `fillet_curve` `flow_line` `formula_curve` `frames_along` `join_curves` `line` `line_direction` `multi_offset` `offset_curve` `outline_boolean` `phyllotaxis` `planar_regions` `polygon` `polyline` `project_curve` `ready_curve` `rectangle` `resample` `reverse_curve` `spiral` `split_curve` `star` `start_point` `superellipse` `tangent_arcs` `tangent_lines` `torus_knot` `trim_curve` `tween_curves` `wave`
- [Surfaces](#surfaces): `contour` `divide_surface` `edge_surface` `evaluate_surface` `flat_face` `flatten_panels` `form_find` `frame_panels` `iso_curves` `loft_surface` `map_to_surface` `morph_to_surface` `network_surface` `offset_surface` `panels` `ready_surface` `scatter_on` `soap_film` `surface_from_function` `surface_from_points` `surface_patch` `surface_to_mesh`
- [Solids](#solids): `beam` `beam_on_curve` `box` `box_between` `cone` `cut_solid` `cylinder` `drill` `extrude` `follow_me` `geodesic_sphere` `hull` `infill` `isosurface` `loft` `metaballs` `pipe` `polyhedron` `reshape_solid` `revolve` `round_edges` `shell_solid` `slab` `solid_common` `solid_join` `solid_subtract` `sphere` `strut_network` `sweep` `sweep_two` `text_3d` `thicken` `torus`
- [Meshes](#meshes): `build_mesh` `delaunay` `dual_mesh` `join_meshes` `merge_flat_faces` `mesh_distance` `mesh_edges` `mesh_faces` `mesh_frame` `mesh_topology` `remesh` `repair_mesh` `simplify_mesh` `smooth_mesh` `split_mesh` `subdivide`
- [Fields](#fields): `field_ball` `field_bar` `field_blend` `field_box` `field_common` `field_cut` `field_cylinder` `field_fill` `field_formula` `field_lattice` `field_mesh` `field_morph` `field_offset` `field_shell` `field_smooth` `field_wrap`
- [Transform](#transform): `align` `apply_transform` `array_along_curve` `array_grid` `array_linear` `array_polar` `bake` `bend` `bend_along_curve` `copy_along` `displace` `distribute` `drop_onto` `fit_to_size` `jitter` `mirror` `move` `orient` `place` `place_choice` `ready_reshape` `rotate` `scale` `skew` `snap_geometry` `taper` `twist`
- [Patterns](#patterns): `brick_pattern` `diagrid` `hex_grid` `line_rules` `maze` `offset_cells` `perforate` `picture` `picture_at` `picture_relief` `recursive_subdivision` `space_frame` `star_pattern` `tiling` `trace_picture` `truchet` `voronoi` `voronoi_3d` `voronoi_relax` `weave_surface`
- [Growth](#growth): `assemble` `assembly_part` `flock` `repeat_transform` `settle` `substrate` `tree`
- [Folding](#folding): `fold` `fold_check` `fold_from_lines` `fold_lines` `fold_onto` `fold_pattern` `fold_thick`
- [Terrain](#terrain): `buildings_on_plots` `hills` `shape_ground` `streets_and_plots` `terrain_analysis` `terrain_block` `terrain_from_points` `terrain_layers` `water_path`
- [Making](#making): `assembly_steps` `bent_tube` `cut_file` `cut_list` `dimension` `dimension_angle` `dimension_points` `drawing_set` `drill_jig` `edge_banding` `export` `fabric_pattern` `fastener` `finger_box` `hardware_schedule` `hot_wire` `how_made` `label` `material_library` `module_solver` `mould` `nest` `part_drawings` `parts_list` `ribs` `sheet_metal` `stock_panels` `timber_joints` `tube_joints` `unfold_mesh` `unroll` `waffle`
- [Structure](#structure): `analyse_frame` `area_load` `section`
- [Analysis](#analysis): `assembly_centre` `goal` `keep_out` `shadow` `sun_hours` `sun_path` `sun_position` `validate`
- [Finish](#finish): `colour_by` `colour_faces` `colour_from_numbers` `colour_to_numbers` `gradient` `material` `output` `set_colour` `soften` `texture_mapping`

## Controls

### `button` Push button

Counts one further at every press. Wire it into a Seed to see another version, or into List item to go through a list.

| Input | Type | Default | Notes |
|---|---|---|---|
| `value` | int | `0` | At least 0. Typed in, not wired. |
| `start_over` | int | `0` | Back to 0 after this many presses. 0 keeps counting. At least 0. Typed in, not wired. |

Gives: `count` int; `even` bool (Changes at every press: true, false, true)

### `choice` Choice

A dropdown. Gives the chosen text and its position (0 for the first), ready for the Pick node.

| Input | Type | Default | Notes |
|---|---|---|---|
| `options` | list of text | `["A","B"]` | Typed in, not wired. |
| `value` | text | `"A"` | Typed in, not wired. |

Gives: `value` text; `index` int

### `colour` Colour

A colour as #rrggbb, or the name of a material in the model.

| Input | Type | Default | Notes |
|---|---|---|---|
| `value` | text | `"#c8a26a"` | Typed in, not wired. |

Gives: `value` color

### `curve_map` Curve editor

Shapes numbers through a curve you draw. Input 0..1 across, output 0..1 up, scaled to low..high. Great for profiles, fades and swells. Published, it gets a button in Entity Info that opens the curve.

| Input | Type | Default | Notes |
|---|---|---|---|
| `x` | number | **required** | Position along the curve, 0 to 1. |
| `points` | grid of number | `[[0,0],[0.5,1],[1,0]]` | Control points as [x, y], both 0 to 1. Typed in, not wired. |
| `low` | number | `0` |  |
| `high` | number | `1` |  |
| `smooth` | bool | `true` | Typed in, not wired. |

Gives: `y` number

### `drawn_curves` Drawn curves

The lines and curves you drew inside the component (double-click it to edit them). Uses the fallback when nothing is drawn.

| Input | Type | Default | Notes |
|---|---|---|---|
| `fallback` | list of curve | `[]` | Used when nothing is drawn. |

Gives: `curves` list of curve

### `drawn_faces` Drawn faces

The outlines of flat faces you drew inside the component, as closed curves.

| Input | Type | Default | Notes |
|---|---|---|---|
| `fallback` | list of curve | `[]` |  |

Gives: `outlines` list of curve

### `drawn_points` Drawn points

Guide points you placed inside the component. Move one to steer an attractor.

| Input | Type | Default | Notes |
|---|---|---|---|
| `fallback` | list of point | `[]` |  |

Gives: `points` list of point

### `model_geometry` From the model

Uses groups, components, faces, lines or guide points that are already in your model. Select them in SketchUp, then press "Use selection". It follows them when they move or change. Its last output places your own components as furniture or modules.

| Input | Type | Default | Notes |
|---|---|---|---|
| `link` | any nesting of any |  | Pick again to use something else. Typed in, not wired. |
| `follow` | bool | `true` | On: follows the originals, also when you delete them. Off: keeps the shapes as they were. Typed in, not wired. |

Gives: `meshes` list of mesh (One for each group or component, and one for all loose faces); `curves` list of curve (Lines that do not border a face); `points` list of point (Guide points); `places` list of plane (Where each group or component stands); `components` list of geometry (The groups and components themselves, with their own materials, at the origin. Wire them into Place copies)

### `note` Note

Text on the canvas, to explain a recipe. It does nothing else. Double-click it to write.

| Input | Type | Default | Notes |
|---|---|---|---|
| `text` | text |  | Typed in, not wired. |
| `size` | text | `"normal"` | One of normal, heading. Typed in, not wired. |
| `colour` | text | `"yellow"` | One of yellow, green, blue, pink, plain. Typed in, not wired. |

Gives: 

### `profile` Profile editor

A curve you shape by dragging points, ready for Revolve, Sweep or Extrude. Left is the bottom and right is the top; the higher a point, the further it stands out. Published, it gets a button in Entity Info that opens it.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | grid of number | `[[0,0.5],[0.35,0.95],[0.75,0.3],[1,0.5]]` | Control points as [x, y], both 0 to 1. Typed in, not wired. |
| `smooth` | bool | `true` | Typed in, not wired. |
| `height` | number | `1000` | From the first end to the other. |
| `reach` | number | `400` | How far out the top of the graph is. |
| `inner` | number | `0` | How far out the bottom of the graph is. |
| `plane` | plane | `[0,0,0]` | Where the foot of the axis stands. |
| `lie` | text | `"upright"` | Upright suits Revolve; flat draws it on the ground, along x. One of upright, flat. |
| `steps` | int | `40` | 1 to 500. |

Gives: `curve` curve; `outline` curve (Closed back along the axis, for Extrude and Slab)

### `slider` Number slider

A number you can drag. Lengths are in millimetres. Set unit to "mm" or "deg" to show it in the label.

| Input | Type | Default | Notes |
|---|---|---|---|
| `value` | number | `10` | Typed in, not wired. |
| `min` | number | `0` | Typed in, not wired. |
| `max` | number | `100` | Typed in, not wired. |
| `step` | number | `1` | Size of one step. 1 gives whole numbers. Typed in, not wired. |
| `unit` | text |  | One of mm, deg, %. Typed in, not wired. |

Gives: `value` number

### `slider_2d` 2D slider

A square with a knob: drag it to change two numbers at once, such as the place of an attractor.

| Input | Type | Default | Notes |
|---|---|---|---|
| `value` | list of number | `[50,50]` | The two numbers: across and up. Typed in, not wired. |
| `x_min` | number | `0` | Typed in, not wired. |
| `x_max` | number | `100` | Typed in, not wired. |
| `y_min` | number | `0` | Typed in, not wired. |
| `y_max` | number | `100` | Typed in, not wired. |
| `step` | number | `1` | Size of one step. 0 for any value. At least 0. Typed in, not wired. |

Gives: `point` point (The two numbers as a point on the ground); `x` number; `y` number

### `table_file` Table from a file

A table from Excel (.xlsx) or a CSV file; of a workbook, the first sheet. A copy is kept in the recipe, so the file itself is not needed later. Choose the file again after changing it. Take out one column with Column of a table.

| Input | Type | Default | Notes |
|---|---|---|---|
| `data` | any nesting of any |  | A copy, kept in this recipe: {"rows": [["Name", "Width"], ["A", 400]]}. Typed in, not wired. |
| `name` | text |  | Name of the file it came from. Typed in, not wired. |
| `heading` | bool | `true` | The first row holds the names of the columns. |
| `skip` | int | `0` | Rows to leave out at the top, such as a title. Empty rows do not count. At least 0. |

Gives: `headings` list of text (Without headings: A, B, C and so on); `rows` grid of text (One list of texts for each row, without the headings); `columns` grid of text (The same, column by column); `row_count` int; `column_count` int

### `tagged_geometry` Everything on a tag

Uses everything in the model that has a certain tag, and keeps itself up to date: draw something new on that tag and it joins in. Looks at the top level of the model, not inside groups.

| Input | Type | Default | Notes |
|---|---|---|---|
| `tag` | text |  | Name of a tag in this model. Typed in, not wired. |
| `named` | text |  | Only groups and components with this name. * stands for any letters: Post*. Typed in, not wired. |
| `link` | any nesting of any |  | Filled in by itself. Typed in, not wired. |

Gives: `meshes` list of mesh (One for each group or component, and one for all loose faces); `curves` list of curve (Lines that do not border a face); `points` list of point (Guide points); `places` list of plane (Where each group or component stands); `components` list of geometry (The groups and components themselves, with their own materials, at the origin. Wire them into Place copies)

### `text` Text

A piece of text.

| Input | Type | Default | Notes |
|---|---|---|---|
| `value` | text |  | Typed in, not wired. |

Gives: `value` text

### `toggle` On / off

A checkbox.

| Input | Type | Default | Notes |
|---|---|---|---|
| `value` | bool | `true` | Typed in, not wired. |

Gives: `value` bool


## Maths

### `add` Add

a + b, for numbers, or for points and vectors.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | any | **required** |  |
| `b` | any | **required** |  |

Gives: `result` any

### `blend_numbers` Blend between numbers

Reads a list of numbers as one smooth run: 0 gives the first, 1 the last, 0.5 halfway. Turns five sizes into fifty.

| Input | Type | Default | Notes |
|---|---|---|---|
| `values` | list of number | **required** |  |
| `t` | number | `0.5` |  |
| `smooth` | bool | `true` | Off = straight between the values. |

Gives: `result` number

### `compare` Compare

Compares two values and gives true or false.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | any | **required** |  |
| `b` | any | **required** |  |
| `op` | text | `">"` | One of >, <, >=, <=, =, !=. |

Gives: `result` bool

### `divide` Divide

a / b. The first may also be a vector.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | any | **required** |  |
| `b` | number | **required** |  |

Gives: `result` any

### `ease` Shape a value

Bends an even 0..1 into a well-known shape: slow start, bell, bounce and more. Use Curve editor to draw your own.

| Input | Type | Default | Notes |
|---|---|---|---|
| `t` | number | **required** | Outside 0..1 the nearest end is used. |
| `shape` | text | `"smooth"` | One of the list below. Typed in, not wired. |
| `strength` | number | `2` | 2 is normal. Higher is stronger, or more swings for a spring. 0.1 to 20. |
| `low` | number | `0` |  |
| `high` | number | `1` |  |

| Shape | What it does |
|---|---|
| straight | No change |
| smooth | Soft start and end |
| slow start | Then faster |
| slow end | Fast first |
| overshoot | Goes a little too far and comes back |
| spring | Swings to rest |
| bounce | Like a ball that drops |
| hill | Up and down again |
| parabola | The path of a ball |
| bell | Soft hill in the middle |
| peak | Sharp point in the middle |

Gives: `result` number

### `fibonacci` Fibonacci numbers

Each number is the sum of the two before it: 1, 1, 2, 3, 5, 8.

| Input | Type | Default | Notes |
|---|---|---|---|
| `count` | int | `10` | 1 to 70. |
| `first` | number | `1` |  |
| `second` | number | `1` |  |

Gives: `numbers` list of number

### `formula` Formula

Works out a formula such as "x * 2 + sin(a * 30)". Connect numbers to x, y, z, a, b, c, d; lists are worked through value by value. Angles are in degrees. Knows + - * / % ^, < > <= >= == !=, and, or, not, if(test, yes, no), sin cos tan asin acos atan atan2 sinh cosh tanh sqrt abs exp ln log round floor ceil sign min max hypot clamp lerp mod pow fract smoothstep(from, to, x), pi and e.

| Input | Type | Default | Notes |
|---|---|---|---|
| `formula` | text | `"x"` | Typed in, not wired. |
| `x` | number |  |  |
| `y` | number |  |  |
| `z` | number |  |  |
| `a` | number |  |  |
| `b` | number |  |  |
| `c` | number |  |  |
| `d` | number |  |  |

Gives: `result` number

### `function` Function of a number

One of the usual functions of a calculator: roots, logarithms, absolute value and so on.

| Input | Type | Default | Notes |
|---|---|---|---|
| `x` | number | **required** |  |
| `function` | text | `"square root"` | One of the list below. Typed in, not wired. |

| Function | What it does |
|---|---|
| square root | 9 becomes 3 |
| square | 3 becomes 9 |
| cube | 3 becomes 27 |
| cube root | 27 becomes 3 |
| absolute | -3 becomes 3 |
| negative | 3 becomes -3 |
| one divided by | 4 becomes 0.25 |
| exponential | 1 becomes 2.718 |
| natural log | 2.718 becomes 1 |
| log 10 | 1000 becomes 3 |
| sign | -5 becomes -1, 5 becomes 1 |
| fraction | 3.7 becomes 0.7 |
| degrees to radians | 180 becomes 3.142 |
| radians to degrees | 3.142 becomes 180 |

Gives: `result` number

### `logic` Logic

Combines true and false values. "not" only looks at a.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | bool | **required** |  |
| `b` | bool | `false` |  |
| `op` | text | `"and"` | One of and, or, xor, not. |

Gives: `result` bool

### `mass_addition` Running total

Adds up a list step by step. Totals has the sum after each value; Starts has the sum before it, which is where each piece begins when pieces of these sizes are laid end to end.

| Input | Type | Default | Notes |
|---|---|---|---|
| `values` | list of number | **required** |  |

Gives: `totals` list of number; `starts` list of number

### `min_max` Smallest and largest

The smallest and largest number of a list, and the difference.

| Input | Type | Default | Notes |
|---|---|---|---|
| `values` | list of number | **required** |  |

Gives: `low` number; `high` number; `range` number

### `multiply` Multiply

a x b, for two numbers, or a vector and a number.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | any | **required** |  |
| `b` | any | **required** |  |

Gives: `result` any

### `noise` Noise

Smooth random value between -1 and 1 for a point. Nearby points get similar values, so it suits terrain and organic variation. Most values fall between -0.6 and 0.6.

| Input | Type | Default | Notes |
|---|---|---|---|
| `point` | point | **required** |  |
| `scale` | number | `1000` | Size of the blobs in mm. Larger is calmer. |
| `seed` | int | `1` |  |
| `octaves` | int | `2` | Layers of finer detail. 1 to 8. |

Gives: `value` number

### `normalise` Normalise

Stretches a whole list so its smallest value becomes Low and its largest High.

| Input | Type | Default | Notes |
|---|---|---|---|
| `values` | list of number | **required** |  |
| `low` | number | `0` |  |
| `high` | number | `1` |  |

Gives: `values` list of number

### `number_wave` Wave of numbers

Turns steadily rising numbers into a wave: heights, sizes, angles. One full wave every "wavelength". Connect Range, Series or a distance.

| Input | Type | Default | Notes |
|---|---|---|---|
| `x` | number | **required** |  |
| `shape` | text | `"sine"` | One of the list below. Typed in, not wired. |
| `wavelength` | number | `10` | How far the value goes for one full wave. |
| `height` | number | `1` | How far it goes up and down from the middle. |
| `middle` | number | `0` |  |
| `shift` | number | `0` | Moves the wave along: 0.25 = a quarter of a wave. |

| Shape | What it does |
|---|---|
| sine | Starts in the middle |
| cosine | Starts at the top |
| triangle | Straight up and down |
| square | High, then low |
| sawtooth | Rises, then drops |
| bumps | Bounces off the bottom |

Gives: `result` number

### `power` Power

a to the power b. 2 squares it, 0.5 takes the square root.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | number | **required** |  |
| `b` | number | `2` |  |

Gives: `result` number

### `random` Random numbers

A list of random numbers between Low and High. The same seed always gives the same numbers, and a longer list starts with the same ones.

| Input | Type | Default | Notes |
|---|---|---|---|
| `count` | int | `10` | 0 to 500000. |
| `low` | number | `0` |  |
| `high` | number | `1` |  |
| `seed` | int | `1` |  |
| `whole` | bool | `false` | Whole numbers only, Low and High included. |

Gives: `values` list of number

### `range` Range

A list of Count numbers spread evenly from Start to End, including both.

| Input | Type | Default | Notes |
|---|---|---|---|
| `start` | number | `0` |  |
| `end` | number | `1` |  |
| `count` | int | `11` | How many numbers, not how many gaps. 0 to 500000. |

Gives: `values` list of number

### `ready_formula` Ready-made formula

Choose a sum by its picture and name, and fill in what it asks for: slopes, circles, arches, areas, weights, stairs, spacing, percent and units. Nothing to type or remember. The names of the inputs change with the formula.

| Input | Type | Default | Notes |
|---|---|---|---|
| `formula` | text | `"diagonal of a rectangle"` | One of the list below. Typed in, not wired. |
| `a` | number |  |  |
| `b` | number |  |  |
| `c` | number |  |  |
| `d` | number |  |  |

| Formula | What it does | Inputs |
|---|---|---|
| diagonal of a rectangle | Corner to corner, by Pythagoras | `a` Width (mm) = 400, `b` Height (mm) = 300 |
| height of a slope | How far a slope rises over a distance | `a` Distance (mm) = 3000, `b` Slope (°) = 30 |
| length of a slope | The length along a slope, such as a rafter | `a` Distance (mm) = 3000, `b` Slope (°) = 30 |
| angle of a slope | From the height and the distance, in degrees | `a` Distance (mm) = 3000, `b` Height (mm) = 1000 |
| slope in percent | 45° is 100 %. Rules for wheelchair ramps mostly allow 5 to 8 % | `a` Slope (°) = 5 |
| third side of a triangle | From two sides and the angle between them | `a` Side (mm) = 300, `b` Other side (mm) = 400, `c` Angle between (°) = 60 |
| angle in a triangle | From three sides: the angle opposite the first | `a` Side opposite (mm) = 500, `b` Second side (mm) = 400, `c` Third side (mm) = 300 |
| length round a circle | The circumference | `a` Diameter (mm) = 100 |
| diameter from the length round | Measure round a pipe or a tree with a tape | `a` Length round (mm) = 314.16 |
| length of an arc | Along the curve | `a` Radius (mm) = 500, `b` Angle (°) = 90 |
| chord of an arc | Straight from one end to the other | `a` Radius (mm) = 500, `b` Angle (°) = 90 |
| radius of an arch | From how wide and how high it is | `a` Width (mm) = 3000, `b` Height (mm) = 500 |
| height of an arch | From how wide it is and its radius | `a` Width (mm) = 3000, `b` Radius (mm) = 2500 |
| side of a polygon | In a circle through its corners | `a` Radius (mm) = 500, `b` Number of sides = 6 |
| radius of a polygon | Of the circle through its corners, for sides of a given length | `a` Side (mm) = 500, `b` Number of sides = 6 |
| how many fit round a circle | Things of a given width side by side, rounded down | `a` Diameter (mm) = 1000, `b` Width of one (mm) = 100 |
| area of a circle | In the square of your unit | `a` Diameter (mm) = 100 |
| area of a triangle | From its three sides | `a` First side (mm) = 300, `b` Second side (mm) = 400, `c` Third side (mm) = 500 |
| volume of a cylinder | A round bar, a tank, a column | `a` Diameter (mm) = 100, `b` Height (mm) = 1000 |
| volume of a cone | With a flat round base | `a` Diameter (mm) = 100, `b` Height (mm) = 1000 |
| volume of a ball | A full sphere | `a` Diameter (mm) = 100 |
| litres in a box | Sizes in mm give litres | `a` Length (mm) = 1000, `b` Width (mm) = 500, `c` Height (mm) = 400 |
| weight | Steel 7850, aluminium 2700, concrete 2400, oak 700, plywood 600 | `a` Volume (mm³) = 1000000, `b` Density (kg/m³) = 7850 |
| weight of a tube | Round tube, in kg | `a` Outside diameter (mm) = 48.3, `b` Wall (mm) = 3, `c` Length (mm) = 1000, `d` Density (kg/m³) = 7850 |
| number of steps | So that no step is higher than you allow | `a` Height to climb (mm) = 2800, `b` Highest step (mm) = 180 |
| comfortable tread | Two steps up plus one tread make 630 mm | `a` Height of a step (mm) = 175 |
| number of gaps | So that no gap is wider than you allow, as between balusters | `a` Length (mm) = 3000, `b` Widest gap (mm) = 100, `c` Thickness of a post (mm) = 0 |
| gap between equal things | The clear space left between them, with one at each end | `a` Length (mm) = 3000, `b` How many = 10, `c` Thickness of one (mm) = 40 |
| golden ratio | The shorter side that goes with a longer one | `a` Longer side (mm) = 1000 |
| percent of | 20 percent of 150 is 30 | `a` Percent (%) = 20, `b` Of = 150 |
| how many percent | 30 is 20 percent of 150 | `a` Part = 30, `b` Whole = 150 |
| add percent | Waste, tax or a margin on top | `a` Value = 100, `b` Percent (%) = 10 |
| inches to mm | 1 inch is 25.4 mm | `a` Inches (") = 1 |
| mm to inches | 25.4 mm is 1 inch | `a` Millimetres (mm) = 25.4 |
| feet and inches to mm | 1 foot is 304.8 mm | `a` Feet (') = 1, `b` Inches (") = 0 |
| metres to mm | 1 m is 1000 mm | `a` Metres (m) = 1 |
| mm² to m² | For areas that Cricket measures | `a` Area (mm²) = 1000000 |
| mm³ to m³ | For volumes that Cricket measures | `a` Volume (mm³) = 1000000000 |

Gives: `result` number; `words` text (The result in words, for Panel or Label)

### `ready_numbers` Numbers in a pattern

A whole list of numbers between Low and High that follows a pattern you choose by its picture: arch, waves, stairs, bell, random and more. Use it for heights, sizes, angles or gaps.

| Input | Type | Default | Notes |
|---|---|---|---|
| `pattern` | text | `"arch"` | One of the list below. Typed in, not wired. |
| `count` | int | `20` | 1 to 500000. |
| `low` | number | `0` |  |
| `high` | number | `100` |  |
| `a` | number |  |  |
| `b` | number |  |  |

| Pattern | What it does | Inputs |
|---|---|---|
| even steps | A straight line from Low to High |  |
| slow start | Hardly changes at first, then faster | `a` Strength = 2 |
| slow end | Fast at first, then flattens out | `a` Strength = 2 |
| soft start and end | An S shape | `a` Strength = 2 |
| stairs | A few equal levels | `a` Levels = 4 |
| each times as large | Grows by the same factor each time, like 1, 2, 4, 8 | `a` Last is so many times the first = 16 |
| arch | Highest in the middle |  |
| half round | A half circle: steep at the ends |  |
| bell | A soft hill in the middle | `a` How narrow = 3 |
| valley | Lowest in the middle |  |
| tent | Straight up, then straight down |  |
| waves | Smooth up and down | `a` How often = 3 |
| zigzag | Straight up and down | `a` How often = 3 |
| saw | Rises, then drops | `a` How often = 3 |
| on and off | Low, high, low, high | `a` How often = 3 |
| bouncing | Bumps that never go below Low | `a` How often = 3 |
| waves that grow | Small at first | `a` How often = 3 |
| waves that fade | Like a plucked string | `a` How often = 3 |
| heartbeat | Flat with sharp beats | `a` How often = 3 |
| every other one | Low, high, low, high, one by one |  |
| random | Any value. Another seed gives other numbers | `a` Seed = 1 |
| rolling hills | Random but smooth | `a` How many hills = 4, `b` Seed = 1 |

Gives: `values` list of number

### `remainder` Remainder

What is left after dividing, for patterns that repeat: every third item has remainder 0 when divided by 3.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | number | **required** |  |
| `b` | number | `2` |  |

Gives: `remainder` number; `times` int (How many whole times it fits)

### `remap` Remap

Moves a number from one range to another: 0.5 in 0..1 becomes 75 in 50..100. The target range may run backwards. See Normalise to use the smallest and largest value of a list as the first range.

| Input | Type | Default | Notes |
|---|---|---|---|
| `value` | number | **required** |  |
| `from_low` | number | `0` |  |
| `from_high` | number | `1` |  |
| `to_low` | number | `0` |  |
| `to_high` | number | `100` |  |
| `clamp` | bool | `false` | Keep the result inside the target range. |

Gives: `result` number

### `ripples` Ripples

The height at each point of rings that spread from one or more centres, like drops in water. Move a grid up by it, or size things with it.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | point | **required** |  |
| `centres` | list of point | `[[0,0,0]]` |  |
| `wavelength` | number | `1000` | Distance between two rings. At least 0.001. |
| `height` | number | `100` |  |
| `fade` | number | `0` | Distance at which a ring has lost half its height. 0 = never. At least 0. |
| `shift` | number | `0` | Moves the rings outwards: 1 = one whole ring. |

Gives: `height` number

### `round_to` Round

Rounds to a multiple of Step.

| Input | Type | Default | Notes |
|---|---|---|---|
| `value` | number | **required** |  |
| `step` | number | `1` |  |
| `direction` | text | `"nearest"` | One of nearest, up, down. |

Gives: `result` number

### `script` Ruby script

A node you write yourself in Ruby, with your own inputs and outputs. Press Write the script. It then becomes one of your own nodes, which you can use again in this recipe and keep in My nodes. Python does not work inside SketchUp.

Gives: `result` any

### `series` Series

A list of Count numbers: Start, Start + Step, Start + 2 x Step and so on.

| Input | Type | Default | Notes |
|---|---|---|---|
| `start` | number | `0` |  |
| `step` | number | `1` |  |
| `count` | int | `10` | 0 to 500000. |

Gives: `values` list of number

### `spread` Statistics

The middle value of a list and how far the values spread round their average.

| Input | Type | Default | Notes |
|---|---|---|---|
| `values` | list of number | **required** |  |

Gives: `median` number; `average` number; `deviation` number

### `subtract` Subtract

a - b, for numbers, or for points and vectors.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | any | **required** |  |
| `b` | any | **required** |  |

Gives: `result` any

### `sum` Sum and average

Adds up a list, and gives its average.

| Input | Type | Default | Notes |
|---|---|---|---|
| `values` | list of number | **required** |  |

Gives: `total` number; `average` number

### `switch` Switch

Gives Yes when the condition is true, otherwise No. A single condition passes on the whole list untouched, so the two may be quite different. A list of conditions chooses value by value.

| Input | Type | Default | Notes |
|---|---|---|---|
| `condition` | any nesting of bool | **required** |  |
| `yes` | any nesting of any |  |  |
| `no` | any nesting of any |  |  |

Gives: `result` any

### `trig` Sine, cosine, tangent

The sine, cosine or tangent of an angle in degrees, and their opposites, which give an angle back.

| Input | Type | Default | Notes |
|---|---|---|---|
| `x` | number | **required** | Degrees. For the arc functions a number from -1 to 1. |
| `function` | text | `"sine"` | One of the list below. Typed in, not wired. |

| Function | What it does |
|---|---|
| sine | Angle in, -1 to 1 out: opposite side divided by the longest |
| cosine | Angle in, -1 to 1 out: side beside the angle divided by the longest |
| tangent | Angle in, steepness out: rise divided by run |
| arc sine | Number in, angle out |
| arc cosine | Number in, angle out |
| arc tangent | Steepness in, angle out |

Gives: `result` number


## Lists

### `clean_list` Clean list

Takes gaps and broken values out of a list, and empty texts, zeros or repeats if you like. Use Positions with List item to thin out a matching list in the same way. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | any nesting of any | **required** |  |
| `empty_text` | bool | `true` | Also those with only spaces. |
| `zeros` | bool | `false` |  |
| `repeats` | bool | `false` | Keeps the first of equal values. For values that are only close together use the node Remove repeats. |

Gives: `list` list of any; `index` list of int (Where the kept items were in the list); `removed` int (How many were taken out)

### `compare_lists` Compare lists

What two lists of numbers, texts or points have in common and what not; everything is given once. Also finds each item of A in B. The text "12" and the number 12 are different. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | list of any | **required** |  |
| `b` | list of any | **required** |  |
| `tolerance` | number | `0.01` | Numbers and points this close together count as equal. At least 0. |

Gives: `both` list of any (In A and also in B); `only_a` list of any (In A, not in B); `only_b` list of any (In B, not in A); `either` list of any (All of A, then what only B has); `position` list of int (For each item of A its position in B, or a gap); `found` list of bool (For each item of A whether it is in B. Ready for Filter)

### `cross` All pairs

Pairs every item of a with every item of b. Both results are grids of the same shape: one row for each a, one column for each b.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | list of any | **required** |  |
| `b` | list of any | **required** |  |

Gives: `a` grid of any; `b` grid of any

### `cull_pattern` Thin out by pattern

Keeps or drops items following a pattern of true and false that repeats along the list. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `pattern` | list of bool | `[true,false]` |  |

Gives: `kept` list of any; `removed` list of any

### `data_gate` Data gate

Passes on its input untouched. While On is off, what only leads here is not worked out and what comes after it waits, so a slow part costs nothing until you want it. Drawings and files always include it.

| Input | Type | Default | Notes |
|---|---|---|---|
| `value` | any nesting of any | **required** |  |
| `on` | any nesting of bool | `true` |  |

Gives: `value` any

### `dictionary` Dictionary

Find a value by its text key. Keys must be unique. A missing key returns the fallback and false.

| Input | Type | Default | Notes |
|---|---|---|---|
| `keys` | list of text | **required** |  |
| `values` | list of any | **required** |  |
| `key` | text | **required** |  |
| `fallback` | any |  |  |

Gives: `value` any; `found` bool

### `dispatch` Sort into bins

Sends each item to the output with its number: index 0 goes to a, 1 to b, up to 5 to f. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `index` | list of int | **required** | One number from 0 to 5 for each item. |

Gives: `a` list of any; `b` list of any; `c` list of any; `d` list of any; `e` list of any; `f` list of any

### `every_nth` Every nth item

Takes every nth item, beginning at Start. The others come out as Rest. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `n` | int | `2` | At least 1. |
| `start` | int | `0` | At least 0. |

Gives: `picked` list of any; `rest` list of any

### `filter` Filter

Splits a list in two using one true or false for each item. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `keep` | list of bool | **required** |  |

Gives: `kept` list of any; `removed` list of any

### `first_last` First and last

The first item, the last item, and everything between them. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |

Gives: `first` any; `last` any; `middle` list of any

### `flatten` Flatten

Turns nested lists into one plain list, row after row.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | any nesting of any | **required** |  |
| `levels` | int | `0` | How many levels to remove. 0 removes them all. 0 to 100. |

Gives: `list` list of any

### `freeze` Freeze

Passes on its input untouched. While On is on, it keeps the result it had and nothing before it is worked out again. It says so when that result is older than the settings. Drawings and files always use up-to-date results.

| Input | Type | Default | Notes |
|---|---|---|---|
| `value` | any nesting of any | **required** |  |
| `on` | any nesting of bool | `false` |  |

Gives: `value` any

### `grid_index` Position in grid

The row and column number of every item in a grid, and the same as fractions from 0 to 1 (u across, v up). All results have the shape of the grid. (row + column) % 2 makes a chequerboard.

| Input | Type | Default | Notes |
|---|---|---|---|
| `grid` | grid of any | **required** |  |

Gives: `row` grid of int; `column` grid of int; `u` grid of number; `v` grid of number

### `group_by_key` Group by key

Puts items with the same key together, as a list of lists: parts by material, holes by size. The text "12" and the number 12 are different keys. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | any nesting of any | **required** | Anything, also shapes. They come out unchanged. |
| `keys` | any nesting of any | **required** | One text, number, colour or yes or no for each item. An item without a key is left out. |
| `sorted` | bool | `false` | On: keys from low to high or A to Z. Off: in the order in which they first appear. |

Gives: `groups` grid of any (One list for each key); `keys` list of any (The key of each group); `counts` list of int (How many items each group has); `index` grid of int (Where the items were in the list, grouped in the same way)

### `insert_item` Insert item

Puts values into a list, each before the item that is at its position now. Give several values for one position, one value for several positions, or as many of both. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `values` | list of any | **required** |  |
| `index` | list of int | `[0]` | 0 puts it at the start and -1 before the last item. A position past the end, such as 9999, puts it at the end. |

Gives: `list` list of any

### `item` List item

Takes one item by position; 0 is the first and -1 the last. A list of positions gives a list of items. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `index` | int | `0` |  |
| `wrap` | bool | `true` | Positions past the end start again from the beginning. |

Gives: `item` any

### `join_text` Join text

Makes one text of a list, with a separator between the items. Numbers can go in too. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of text | **required** |  |
| `separator` | text | `", "` | Goes between the items. \n is a line break and \t a tab. |

Gives: `text` text

### `length` List length

How many items a list has. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |

Gives: `count` int

### `list_index` Position in list

The position of every item, as 0, 1, 2... and as a fraction from 0 (first) to 1 (last). Handy for gradual changes along a list. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |

Gives: `index` list of int; `fraction` list of number

### `loop` Repeat a node

Runs one of your own nodes many times, each time on its own results. The first output goes back into the first input, the second into the second, or by name when the names are the same. An input called Round gets 1, 2, 3 ...

| Input | Type | Default | Notes |
|---|---|---|---|
| `node` | text |  | The name of a node of your own in this recipe. Typed in, not wired. |
| `times` | int | `10` | 1 to 5000. |
| `a` | any nesting of any |  | What the first input begins with. |
| `b` | any nesting of any |  |  |
| `c` | any nesting of any |  |  |
| `d` | any nesting of any |  |  |

Gives: `a` any nesting of any (The first output after the last round); `b` any nesting of any; `c` any nesting of any; `d` any nesting of any; `every_a` any nesting of any (The first output of each round, as a list)

### `match_lists` Match lists

Makes lists of different lengths equally long, so that other nodes can use them together. Given lists of lists, it matches the number of rows.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | any nesting of any |  |  |
| `b` | any nesting of any |  |  |
| `c` | any nesting of any |  |  |
| `d` | any nesting of any |  |  |
| `e` | any nesting of any |  |  |
| `f` | any nesting of any |  |  |
| `way` | text | `"repeat the last"` | repeat the last: 1 2 3 3 3. start again: 1 2 3 1 2. shortest: every list as long as the shortest one. One of repeat the last, start again, shortest. |

Gives: `a` list of any; `b` list of any; `c` list of any; `d` list of any; `e` list of any; `f` list of any

### `merge` Merge

Puts lists one after the other: first everything from a, then b and so on. Lists of lists keep their rows.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | any nesting of any |  |  |
| `b` | any nesting of any |  |  |
| `c` | any nesting of any |  |  |
| `d` | any nesting of any |  |  |
| `e` | any nesting of any |  |  |
| `f` | any nesting of any |  |  |

Gives: `list` list of any

### `pairs` Neighbouring pairs

Gives each item (a) with the one after it (b). Closed also pairs the last with the first. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `closed` | bool | `false` |  |

Gives: `a` list of any; `b` list of any

### `panel` Panel

Shows on the canvas what comes through a wire, value by value, and passes it on unchanged. Put it anywhere to see what a recipe does.

| Input | Type | Default | Notes |
|---|---|---|---|
| `value` | any nesting of any | **required** |  |

Gives: `value` any nesting of any

### `pick` Pick

Passes on one of its inputs whole, untouched: Index 0 gives a, 1 gives b, and so on. Connect the Index of a Choice node to switch between designs.

| Input | Type | Default | Notes |
|---|---|---|---|
| `index` | int | `0` |  |
| `a` | any nesting of any |  |  |
| `b` | any nesting of any |  |  |
| `c` | any nesting of any |  |  |
| `d` | any nesting of any |  |  |
| `e` | any nesting of any |  |  |
| `f` | any nesting of any |  |  |

Gives: `result` any

### `random_pick` Random pick

Picks Count random items, none of them twice, keeping the order of the list. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `count` | int | `1` | 0 to 500000. |
| `seed` | int | `1` |  |

Gives: `picked` list of any; `rest` list of any

### `remove_item` Remove item

Takes the items at one or several positions out of a list. All positions count in the list as it comes in. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `index` | list of int | `[0]` | 0 is the first and -1 the last. |
| `wrap` | bool | `true` | Positions past the end start again from the beginning. |

Gives: `list` list of any (What is left); `removed` list of any (In the order of the list)

### `repeat` Repeat

Repeats a value or a whole list Count times, as one list. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `count` | int | `2` | 0 to 500000. |
| `order` | text | `"whole list"` | a b a b, or a a b b. One of whole list, each item. |

Gives: `list` list of any

### `replace_item` Replace item

Swaps the item at Index for another value. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `index` | int | `0` |  |
| `value` | any | **required** |  |

Gives: `list` list of any

### `replace_text` Replace text

Finds a piece of text and puts another in its place, everywhere. It can also change the capitals of the result.

| Input | Type | Default | Notes |
|---|---|---|---|
| `text` | text | **required** |  |
| `find` | text |  | Exactly these signs. Leave it empty to change only the capitals. |
| `replace` | text |  | Leave it empty to remove what was found. |
| `ignore_capitals` | bool | `false` | Also finds "Oak" when you look for "oak". |
| `capitals` | text | `"as they are"` | One of as they are, ALL CAPITALS, small letters, First letter, Every Word. |

Gives: `text` text; `found` int (How many times it was found)

### `reverse` Reverse list

Turns the order of a list round. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |

Gives: `list` list of any

### `row` Row of a grid

Takes one whole inner list out of a list of lists. 0 is the first and -1 the last.

| Input | Type | Default | Notes |
|---|---|---|---|
| `grid` | any nesting of any | **required** |  |
| `index` | int | `0` |  |
| `wrap` | bool | `true` |  |

Gives: `row` list of any

### `shift` Shift list

Moves a list along by Offset, so item 1 comes first when Offset is 1. With Wrap the items that fall off come back at the other end. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `offset` | int | `1` |  |
| `wrap` | bool | `true` |  |

Gives: `list` list of any

### `shuffle` Shuffle

Puts a list in random order. The same seed gives the same order. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `seed` | int | `1` |  |

Gives: `list` list of any

### `sort_by` Sort

Sorts a list from low to high by a matching list of numbers or texts. Without keys the values themselves are sorted. Texts are sorted from A to Z, with 2 before 10. Order has the old position of each item. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `keys` | list of any | `[]` | One number or text for each item. |
| `descending` | bool | `false` | High to low, or Z to A. |

Gives: `list` list of any; `order` list of int

### `split_every` Split into groups

Cuts a list into groups of Size, giving a list of lists. The last group may be shorter. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `size` | int | `2` | At least 1. |
| `drop_rest` | bool | `false` | Leave out a last group that is too short. |

Gives: `groups` grid of any

### `split_text` Split text

Cuts a text into a list of pieces: at a separator, line by line, or into single letters.

| Input | Type | Default | Notes |
|---|---|---|---|
| `text` | text | **required** |  |
| `by` | text | `"separator"` | One of separator, lines, letters. |
| `separator` | text | `","` | One or more signs to cut at. \n is a line break and \t a tab. |
| `trim` | bool | `true` | Takes away the spaces round each piece. |
| `skip_empty` | bool | `false` | Leaves out pieces with nothing in them. |

Gives: `pieces` list of text

### `stack_lists` Stack lists

Makes a grid in which each connected input is one row.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | any nesting of any |  |  |
| `b` | any nesting of any |  |  |
| `c` | any nesting of any |  |  |
| `d` | any nesting of any |  |  |
| `e` | any nesting of any |  |  |
| `f` | any nesting of any |  |  |

Gives: `grid` grid of any

### `sublist` Part of a list

Takes Count items from position Start. A negative Start counts from the end; Count 0 takes all the rest. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `start` | int | `0` |  |
| `count` | int | `0` | 0 to 500000. |

Gives: `list` list of any; `rest` list of any

### `table_column` Column of a table

Takes one column out of the rows of a table, as text and as numbers. Wire in Rows and Headings of Table from a file.

| Input | Type | Default | Notes |
|---|---|---|---|
| `rows` | grid of any | **required** |  |
| `headings` | list of text | `[]` |  |
| `column` | text | `"0"` | The heading, capitals do not matter; or the number of the column: 0 is the first and -1 the last. |
| `decimal` | text | `"point"` | Only matters where both are possible: with point "1,250" is 1250, with comma it is 1.25. One of point, comma. |
| `otherwise` | number |  | Used where the cell is not a number. Leave it out to get a gap. |

Gives: `text` list of text; `numbers` list of number

### `table_lookup` Look up in a table

Finds a key in one column of a table and gives what another column has in that row, such as the price of a material. Wire in Rows and Headings of Table from a file.

| Input | Type | Default | Notes |
|---|---|---|---|
| `rows` | grid of any | **required** |  |
| `headings` | list of text | `[]` |  |
| `find` | any nesting of any | **required** | One text or number, or many in any grouping. |
| `key_column` | text | `"0"` | The heading, capitals do not matter; or the number of the column: 0 is the first and -1 the last. |
| `value_column` | text | `"1"` | The heading or number of the column with the answer. |
| `match` | text | `"exact"` | nearest below: the row with the highest number that is not above it, for prices that change from 10, 50 or 100 pieces. One of exact, ignoring capitals and spaces, nearest below. |
| `decimal` | text | `"point"` | Only matters where both are possible: with point "1,250" is 1250, with comma it is 1.25. One of point, comma. |
| `otherwise` | any |  | Used where nothing is found. Without it a missing key is an error. |

Gives: `text` text; `number` number (The same as a number, or a gap); `row` int (The number of the row, counted from 0, or a gap); `found` bool (Ready for Filter)

### `text_to_number` Text to numbers

Reads the number in each text: "1,250.5", "1.250,5", "12 mm" or "3/4". The unit is not converted: "2 m" gives 2.

| Input | Type | Default | Notes |
|---|---|---|---|
| `text` | any nesting of any | **required** | One text or many, in any grouping. |
| `decimal` | text | `"point"` | Only matters where both are possible: with point "1,250" is 1250, with comma it is 1.25. One of point, comma. |
| `otherwise` | number |  | Used for a text that is not a number. Leave it out to get a gap. |

Gives: `number` number; `unit` text (What follows the number, such as mm); `is_number` bool (Ready for Filter)

### `transpose` Swap rows and columns

Turns a grid on its side: the first items of all rows become the first row. Rows may differ in length.

| Input | Type | Default | Notes |
|---|---|---|---|
| `grid` | grid of any | **required** |  |

Gives: `grid` grid of any

### `unique` Remove repeats

Keeps the first of any values that are the same, or closer together than Tolerance. Given a list of lists, it works on each inner list separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | list of any | **required** |  |
| `tolerance` | number | `0.01` | At least 0. |

Gives: `list` list of any; `index` list of int (Where the kept items were in the list)

### `weave` Weave

Mixes lists by taking one item from each in turn: a, b, c, d, a, b... Shorter lists simply run out.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | list of any | **required** |  |
| `b` | list of any | **required** |  |
| `c` | list of any | `[]` |  |
| `d` | list of any | `[]` |  |

Gives: `list` list of any

### `weighted_random` Weighted random

Pick items with replacement. A weight of zero excludes an item. The same seed repeats the selection.

| Input | Type | Default | Notes |
|---|---|---|---|
| `items` | list of any | **required** |  |
| `weights` | list of number | **required** |  |
| `count` | int | `1` | 1 to 500000. |
| `seed` | int | `1` |  |

Gives: `items` list of any; `indices` list of int

### `wrap` Wrap items

Puts every item into a list of its own, so the next node handles each one separately (also known as graft).

| Input | Type | Default | Notes |
|---|---|---|---|
| `list` | any nesting of any | **required** |  |

Gives: `list` grid of any

## Vectors

### `adjust_plane` Adjust plane

Moves a plane along its own x, y and z, then turns it in place: Tilt about its x, then Spin about its normal.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | **required** |  |
| `x` | number | `0` |  |
| `y` | number | `0` |  |
| `z` | number | `0` |  |
| `spin` | number | `0` | Degrees, anticlockwise about the normal. |
| `tilt` | number | `0` | Degrees about its x axis. |
| `flip` | bool | `false` | Face the other way. |

Gives: `plane` plane

### `amplitude` Set length

Keeps the direction of a vector and gives it a new length.

| Input | Type | Default | Notes |
|---|---|---|---|
| `vector` | vector | **required** |  |
| `length` | number | `1` |  |

Gives: `vector` vector

### `attractor` Attractor

How strongly points are affected by the nearest attractor: 1 on top of it, fading to 0 at Radius (gaussian and inverse keep a faint tail). Use Remap to turn the strength into a size or a height.

| Input | Type | Default | Notes |
|---|---|---|---|
| `point` | point | **required** |  |
| `attractors` | list of point | **required** |  |
| `radius` | number | `1000` | At least 0. |
| `falloff` | text | `"smooth"` | One of smooth, linear, gaussian, inverse. |

Gives: `strength` number; `distance` number (Distance to the nearest attractor)

### `between` Vector between points

The vector that leads from a to b, its length, and its direction as a vector of length 1.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | point | **required** |  |
| `b` | point | **required** |  |

Gives: `vector` vector; `length` number; `direction` vector

### `closest_point` Closest point

Finds which point of a list is nearest to the given point. A point does not count as its own neighbour when Skip same is on.

| Input | Type | Default | Notes |
|---|---|---|---|
| `point` | point | **required** |  |
| `points` | list of point | **required** |  |
| `skip_same` | bool | `false` |  |

Gives: `closest` point; `index` int; `distance` number

### `cross_product` Cross product

A vector square to both a and b.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | vector | **required** |  |
| `b` | vector | **required** |  |
| `unit` | bool | `true` | Give it length 1. |

Gives: `vector` vector

### `curve_attractor` Curve attractor

Like Attractor, but measured to the nearest place on one or more curves.

| Input | Type | Default | Notes |
|---|---|---|---|
| `point` | point | **required** |  |
| `curves` | list of curve | **required** |  |
| `radius` | number | `1000` | At least 0. |
| `falloff` | text | `"smooth"` | One of smooth, linear, gaussian, inverse. |

Gives: `strength` number; `distance` number; `closest` point

### `dot_product` Dot product

How far two vectors point the same way. With Unit on: 1 is the same direction, 0 square, -1 opposite.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | vector | **required** |  |
| `b` | vector | **required** |  |
| `unit` | bool | `false` | Ignore the lengths. |

Gives: `result` number

### `field_vortex` Whirl field

A vector at each point that circles round one or more centres. Strength is its length at a centre, fading with distance. Pull draws points in, a negative Pull pushes them out. Move the points by the result.

| Input | Type | Default | Notes |
|---|---|---|---|
| `point` | point | **required** |  |
| `centres` | list of point | `[[0,0,0]]` |  |
| `axis` | vector | `[0,0,1]` |  |
| `strength` | number | `100` |  |
| `pull` | number | `0` |  |
| `radius` | number | `1000` | At least 0. |
| `falloff` | text | `"smooth"` | One of smooth, linear, gaussian, inverse. |

Gives: `vector` vector

### `fit_plane` Best-fit plane

Fit a plane through the average point. Returns projected points and signed distances in input order.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | list of point | **required** |  |

Gives: `plane` plane; `points` list of point; `distances` list of number; `maximum` number

### `grid_points` Grid of points

Points in rows and columns on a plane, as a list of rows. nx and ny count points; sx and sy are the gaps.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `nx` | int | `5` | Points in each row. 1 to 500000. |
| `ny` | int | `5` | Number of rows. 1 to 500000. |
| `sx` | number | `100` |  |
| `sy` | number | `100` |  |
| `centred` | bool | `false` |  |

Gives: `points` grid of point

### `hex_points` Staggered points

Points in rows with every other row shifted half a gap, so all neighbours are equally far apart. These are the centres of a honeycomb. Gives a list of rows.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `nx` | int | `5` | 1 to 500000. |
| `ny` | int | `5` | 1 to 500000. |
| `spacing` | number | `100` |  |
| `centred` | bool | `false` |  |

Gives: `points` grid of point

### `inside_curve` Points inside curve

Tests points against closed curves, seen square to each curve. Inside has true or false for each point; Kept and Removed are the points themselves.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | list of point | **required** |  |
| `curves` | list of curve | **required** | A point inside any of these counts as inside. |

Gives: `kept` list of point; `removed` list of point; `inside` list of bool

### `midpoint` Point between

The point halfway between a and b, or elsewhere on that line: t 0 is a, 1 is b.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | point | **required** |  |
| `b` | point | **required** |  |
| `t` | number | `0.5` |  |

Gives: `point` point

### `noise_vector` Noise field

A smoothly changing random vector at each point. "drift" varies in length up to Amount; "flow" always has length Amount and swirls like water.

| Input | Type | Default | Notes |
|---|---|---|---|
| `point` | point | **required** |  |
| `amount` | number | `100` |  |
| `scale` | number | `1000` | Size of the swirls in mm. |
| `seed` | int | `1` |  |
| `kind` | text | `"drift"` | One of drift, flow. |
| `flat` | bool | `false` | Keep it level, without any z. |

Gives: `vector` vector

### `plane` Plane

A plane through a point, facing along its normal. Set x_axis to choose which way its x runs; otherwise it is level.

| Input | Type | Default | Notes |
|---|---|---|---|
| `origin` | point | `[0,0,0]` |  |
| `normal` | vector | `[0,0,1]` |  |
| `x_axis` | vector |  |  |

Gives: `plane` plane

### `plane_parts` Plane to vectors

The origin of a plane and its x, y and z directions. z is the normal.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | **required** |  |

Gives: `origin` point; `x` vector; `y` vector; `z` vector

### `plane_through` Plane through points

A plane with its origin at a, its x axis towards b, and c lying on it on the y side.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | point | **required** |  |
| `b` | point | **required** |  |
| `c` | point | **required** |  |

Gives: `plane` plane

### `plane_xyz` Standard plane

A plane lying flat (XY), standing with x to the right and y up (XZ), or standing sideways (YZ). Curves drawn on XZ stand upright.

| Input | Type | Default | Notes |
|---|---|---|---|
| `origin` | point | `[0,0,0]` |  |
| `facing` | text | `"XY"` | One of XY, XZ, YZ. |

Gives: `plane` plane

### `point` Point

A point from its x, y and z in millimetres.

| Input | Type | Default | Notes |
|---|---|---|---|
| `x` | number | `0` |  |
| `y` | number | `0` |  |
| `z` | number | `0` |  |

Gives: `point` point

### `point_clusters` Point clusters

Connect points within the given radius. Each connected group gets a number from zero, in first appearance order.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | list of point | **required** |  |
| `radius` | number | `100` | At least 0.0001. |

Gives: `groups` grid of point; `ids` list of int; `centres` list of point

### `point_parts` Point to numbers

The x, y and z of a point or vector.

| Input | Type | Default | Notes |
|---|---|---|---|
| `point` | point | **required** |  |

Gives: `x` number; `y` number; `z` number

### `polar_points` Points in rings

Points on rings about the centre of a plane, as a list of rings from the inside out.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `rings` | int | `4` | 1 to 500000. |
| `per_ring` | int | `12` | 1 to 500000. |
| `inner` | number | `100` | Radius of the first ring. |
| `outer` | number | `400` | Radius of the last ring. |
| `stagger` | bool | `false` | Turn every other ring by half a step. |

Gives: `points` grid of point

### `random_points` Random points

Points scattered in a box on a plane. With a spacing no two are closer than that, which looks far more natural; if they do not all fit you get fewer. A boundary curve keeps them inside an outline.

| Input | Type | Default | Notes |
|---|---|---|---|
| `count` | int | `100` | 0 to 500000. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | The box starts at its origin. |
| `size_x` | number | `1000` |  |
| `size_y` | number | `1000` |  |
| `size_z` | number | `0` |  |
| `spacing` | number | `0` | Smallest distance between points. At least 0. |
| `boundary` | curve |  | A closed curve. The box is then fitted round it. |
| `seed` | int | `1` |  |
| `centred` | bool | `false` | Put the middle of the box on the plane origin. |

Gives: `points` list of point

### `sphere_points` Points on a sphere

Points spread evenly over a sphere, from the bottom to the top, with planes facing outwards. Cut off the bottom with From: 0.5 gives a dome.

| Input | Type | Default | Notes |
|---|---|---|---|
| `centre` | point | `[0,0,0]` |  |
| `radius` | number | `500` |  |
| `count` | int | `200` | 1 to 500000. |
| `from` | number | `0` | Where to start in height: 0 = bottom, 0.5 = middle. 0 to 1. |

Gives: `points` list of point; `planes` list of plane

### `unit_vector` Along an axis

A vector along X, Y or Z with the given length.

| Input | Type | Default | Notes |
|---|---|---|---|
| `axis` | text | `"Z"` | One of X, Y, Z, -X, -Y, -Z. |
| `length` | number | `1` |  |

Gives: `vector` vector

### `vector` Vector

A direction and distance from its x, y and z in millimetres.

| Input | Type | Default | Notes |
|---|---|---|---|
| `x` | number | `0` |  |
| `y` | number | `0` |  |
| `z` | number | `0` |  |

Gives: `vector` vector

## Measure

### `angle` Angle between

The angle between two vectors, 0 to 180 degrees. With an axis it becomes the turn from a to b about that axis, -180 to 180, anticlockwise positive.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | vector | **required** |  |
| `b` | vector | **required** |  |
| `axis` | vector |  |  |

Gives: `angle` number

### `bend_radius` Radius of a bend

How tightly a curve bends at a place, and where its tightest bend is: useful for pipes, handrails and wood that has to be bent.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `t` | number | `0.5` | The place, from 0 at the start to 1 at the end. 0 to 1. |

Gives: `radius` number (Radius at that place. Nothing where the curve is straight); `centre` point (The middle of the circle that fits there); `tightest` number (The smallest radius of the whole curve. 0 = a sharp corner); `tightest_place` point

### `bounding_box` Bounding box

The box around a whole list of geometry, square to the axes.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | any nesting of geometry | **required** |  |
| `margin` | number | `0` | Extra space on every side. |

Gives: `box` mesh (Nothing when the geometry is flat); `centre` point; `size` vector; `low` point; `high` point; `base` curve (Rectangle round the geometry at its lowest level)

### `clash` Do parts touch?

Finds parts that run into each other, or that lie inside one another. Parts that only touch, or overlap by less than about 0.02 mm, do not count unless you ask for them. Open meshes and surfaces count where they go through something.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | list of geometry | **required** | Solids, meshes, surfaces or copies. Round ones are made of flat strips, so a peg overlaps a hole of its own size a little unless their strips line up. |
| `b` | list of geometry | `[]` | Leave empty to compare each pair once within Parts. With two lists, matching entries across lists also count. |
| `touching` | bool | `false` | Also find parts that only touch. |
| `gap` | number | `0` | Also find parts closer together than this, in mm. 0 = off. At least 0. |

Gives: `pairs` grid of int (The numbers of each two parts found, counted from 0); `kinds` list of text (For each pair: overlap, touch or close); `points` list of point (A place where it happens, for each pair); `found` list of bool (For each part: is it in any pair?); `found_other` list of bool (The same for the other parts); `parts` list of geometry (The other parts come last); `free` list of geometry (Parts that are in no pair); `count` int (Number of pairs)

### `clearance` Minimum clearance

The true shortest distance between two solids, meshes or surfaces, from face to face and edge to edge, and the place on each where they come closest. 0 when they touch, overlap or one lies inside the other. To check many parts at once, use Do parts touch.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | geometry | **required** | A solid, mesh, surface or copy. Round ones are made of flat strips and measured as such. |
| `b` | geometry | **required** | Another one. |

Gives: `distance` number (In mm); `on_a` point; `on_b` point; `line` curve (From a to b, ready for Dimension. Nothing when they touch); `touch` bool (They touch, overlap or one lies inside the other)

### `closest_on_curve` Closest point on a curve

The place on a line or curve that is nearest to a point, how far away it is, and where along the curve it lies.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `point` | point | **required** |  |

Gives: `closest` point; `distance` number; `t` number (The place as a share, 0 to 1); `along` number (The place in mm from the start of the curve); `line` curve (The shortest line from the point to the curve)

### `closest_on_shape` Closest point on a shape

The place on a solid, mesh or surface that is nearest to a point, how far away it is, and whether the point is inside a solid.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shape` | geometry | **required** |  |
| `point` | list of point | **required** |  |

Gives: `closest` list of point; `distance` list of number; `inside` list of bool (Only for a closed solid); `normals` list of vector (Square to the shape there); `lines` list of curve (The shortest line from each point to the shape)

### `component_info` Component information

Connect Components from From the model. Reads the instance name, definition, tag and material. Key reads an attribute from the CricketPublic dictionary of a live instance only.

| Input | Type | Default | Notes |
|---|---|---|---|
| `component` | geometry | **required** |  |
| `key` | text |  |  |

Gives: `name` text; `definition` text; `tag` text; `material` text; `value` text

### `curve_gap` Distance between curves

The shortest distance between two lines or curves, and the place on each where they come closest.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | curve | **required** |  |
| `b` | curve | **required** |  |

Gives: `distance` number; `on_a` point; `on_b` point; `line` curve (From a to b. Nothing when they touch)

### `curve_info` Curve measurements

Length, area and key points of a curve. The centre is the middle of the area for a closed curve. The plane is the flattest fit through the curve.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |

Gives: `length` number; `closed` bool; `area` number (0 for an open curve); `centre` point; `start` point; `end` point; `plane` plane

### `curve_pieces` Sides and corners

The length of every straight piece of an outline or polyline, and the angle at every corner, for cutting and mitres.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |

Gives: `lengths` list of number; `middles` list of point (The middle of each piece); `directions` list of vector; `corners` list of point; `angles` list of number (Between the two pieces at each corner. 180 = straight on)

### `distance` Distance

The distance between two points.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | point | **required** |  |
| `b` | point | `[0,0,0]` |  |

Gives: `distance` number

### `height_of` Height of a point

How high a point lies above a plane, negative when it is below, and the place straight under it on the plane.

| Input | Type | Default | Notes |
|---|---|---|---|
| `point` | point | **required** |  |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | The ground when left out. A sloping plane measures square to itself. |

Gives: `height` number; `foot` point (Straight under the point, on the plane); `line` curve (From the foot to the point)

### `line_hits` Where a line meets a shape

The points where lines or curves go through a solid, surface or plane, in order along the line, with their distance from its start.

| Input | Type | Default | Notes |
|---|---|---|---|
| `line` | curve | **required** |  |
| `shape` | geometry |  |  |
| `plane` | plane |  | Instead of a shape, or as well. |
| `longer` | bool | `false` | Also look past both ends of a straight line. |

Gives: `points` list of point; `distances` list of number (From the start of the line, in mm along it); `meets` bool (Is there at least one?)

### `meeting_lines` Lines where shapes meet

The lines where the surfaces of two shapes go through or touch each other, joined into long curves. Where they lie flat against each other you get the outline of the area they share: a box on a table gives the outline of its foot.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | geometry | **required** | A solid, mesh or surface. |
| `b` | geometry | **required** | Another one. |

Gives: `curves` list of curve (Closed where they can be, longest first); `meets` bool (Is there at least one line?); `length` number (Of all lines together, in mm. For a weld, for example)

### `mesh_info` Area and volume

Measures a solid, mesh or surface: its area, volume, middle and size.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |

Gives: `area` number (Square millimetres); `volume` number (Cubic millimetres. Only right for a closed solid); `closed` bool (Is it a solid without gaps?); `centre` point (Centre of mass); `size` vector (Overall size along x, y and z); `low` point (Lowest corner); `high` point (Highest corner)

### `oriented_box` Best-fit bounding box

Fit an oriented box around a mesh using the stock directions of Parts list. This is an approximate fit. Margin grows each side.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |
| `margin` | number | `0` | At least 0. |

Gives: `box` mesh; `plane` plane; `size` vector

### `point_at_length` Point at a distance

Points on a line or curve, so many millimetres from its start or its end. Give it a list of distances for several points. Point on curve does the same with a share from 0 to 1.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `distance` | number | `100` | In mm, measured along the curve. |
| `from` | text | `"start"` | middle: forwards from halfway, or backwards when negative. One of start, end, middle. |

Gives: `point` point; `tangent` vector (The way the curve goes there); `plane` plane (Square to the curve); `t` number (The place as a share, 0 to 1); `left_over` number (What is left of the curve after this point)

### `quantity` How much of it

Adds up the length, area, volume or weight of everything connected, in the unit you want, and says it in words.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | any nesting of geometry | **required** |  |
| `what` | text | `"area"` | One of length, area, volume, weight, count. |
| `unit` | text | `"m"` | m gives metres, square metres or cubic metres. One of mm, cm, m, inch, foot. |
| `density` | number | `7850` | For the weight, in kg per m3. Steel 7850, aluminium 2700, concrete 2400, glass 2500, oak 700, plywood 600. At least 0. |

Gives: `total` number (Weight is in kg); `each` list of number (For every shape); `words` text

### `silhouette` Silhouette

Project a mesh square onto a plane and merge triangle outlines. Holes stay open where nothing covers them.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |

Gives: `outlines` list of curve; `holes` grid of curve

### `size_of` Size and height

How wide, deep and high each thing is, and at which height it begins and ends. Bounding box measures a whole list together.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** |  |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | Width is measured along its x, depth along y, height along its normal. |

Gives: `width` number; `depth` number; `height` number; `bottom` number (Height of the lowest point above the plane); `top` number (Height of the highest point above the plane); `centre` point

### `slope_of` Slope

How steep a line, vector, plane or face is, in degrees, in percent, and as 1 in so many. Lines that go down are negative.

| Input | Type | Default | Notes |
|---|---|---|---|
| `of` | any | **required** | A line, vector, plane or flat shape. For a curve: from its start to its end. |

Gives: `degrees` number (0 = level, 90 = upright); `percent` number (45 degrees is 100 %. Nothing when it stands upright); `one_in` number (20 means 1 up for every 20 along. Nothing when it is level); `direction` vector (The way it goes; for a plane or face the steepest way up)

### `text_with_numbers` Text with numbers

Puts numbers and other values into a sentence: "Height: {a} mm" becomes "Height: 1250 mm". For labels, names and panels.

| Input | Type | Default | Notes |
|---|---|---|---|
| `text` | text | `"{a} mm"` | Write {a}, {b}, {c} or {d} where a value belongs. |
| `a` | any |  |  |
| `b` | any |  |  |
| `c` | any |  |  |
| `d` | any |  |  |
| `decimals` | int | `1` | 0 to 9. |

Gives: `text` text

## Curves

### `arc` Arc

Part of a circle, from one angle to another. 0 degrees is the plane's x axis; angles run anticlockwise.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `radius` | number | `100` |  |
| `start_angle` | number | `0` |  |
| `end_angle` | number | `90` |  |
| `segments` | int | `0` | 0 chooses a sensible number. 0 to 720. |

Gives: `curve` curve

### `arc_3_points` Arc through 3 points

An arc that starts at one point, passes through another and ends at the third.

| Input | Type | Default | Notes |
|---|---|---|---|
| `start` | point | **required** |  |
| `through` | point | **required** |  |
| `end` | point | **required** |  |
| `segments` | int | `0` | 0 chooses a sensible number. 0 to 720. |

Gives: `curve` curve; `centre` point; `radius` number

### `catenary` Hanging chain

The shape of a chain hanging between two points, or a pure compression arch when turned upwards. Set the sag (greatest distance from the straight line, measured upright) or, if not 0, the length.

| Input | Type | Default | Notes |
|---|---|---|---|
| `from` | point | `[0,0,0]` |  |
| `to` | point | `[1000,0,0]` |  |
| `sag` | number | `300` | At least 0. |
| `length` | number | `0` | Length of the chain. 0 uses the sag instead. At least 0. |
| `arch` | bool | `false` | Turn it upwards. |
| `segments` | int | `24` | 2 to 720. |

Gives: `curve` curve; `length` number

### `chamfer_curve` Cut corners

Cuts every corner of a polyline off with a straight line. Where a side is too short the cut shrinks to fit. Bends flatter than Angle, such as the rounded part of an outline, stay as they are. Round corners makes arcs instead.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `distance` | number | `10` | In mm, from the corner along both sides. At least 0. |
| `angle` | number | `20` | Only corners where the curve turns more than this many degrees. A right angle turns 90. 0 to 179. |

Gives: `curve` curve; `cuts` list of curve (The new short sides, as lines)

### `circle` Circle

A circle on a plane. It starts at the plane's x axis and runs anticlockwise.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `radius` | number | `100` |  |
| `segments` | int | `48` | 3 to 720. |

Gives: `curve` curve

### `close_curve` Close curve

Connects the end of a curve to its start.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |

Gives: `curve` curve

### `control_curve` Control point curve

A soft curve pulled towards its control points without touching them, except at the two ends. A higher degree is softer; degree 1 is a polyline.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | list of point | **required** |  |
| `degree` | int | `3` | 1 to 7. |
| `closed` | bool | `false` |  |
| `samples` | int | `8` | Pieces for each control point. 1 to 64. |

Gives: `curve` curve

### `curve_intersections` Where curves cross

The points where two flat curves cross, in order along a. Positions along both curves are given as t, 0 to 1. Curves at different heights are compared as seen square to the plane.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | curve | **required** |  |
| `b` | curve | **required** |  |
| `plane` | plane |  | Leave empty to use the plane of the curves. |

Gives: `points` list of point; `t_a` list of number; `t_b` list of number

### `curve_through` Curve through points

A smooth curve that passes through every point.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | list of point | **required** |  |
| `closed` | bool | `false` |  |
| `samples` | int | `0` | Pieces between two points. 0 chooses enough to look smooth. 0 to 64. |

Gives: `curve` curve

### `cut_curve` Cut curve with shape

Divides a curve into the parts inside and the parts outside a closed solid or a flat closed outline. An outline cuts as seen square to it, however far away the curve is. Several shapes count together as one. What runs along the surface counts as inside.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `shapes` | list of geometry | **required** | Closed solids, flat closed curves, or both. |

Gives: `inside` list of curve (In order along the curve); `outside` list of curve (In order along the curve); `points` list of point (Where the curve goes in or out)

### `divide_by_length` Divide by length

Places points along a curve at a set distance. "exact" keeps the distance and leaves the rest at the end; "centred" shares the rest over both ends; "fit" changes the distance slightly so it comes out even.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `length` | number | `100` |  |
| `mode` | text | `"exact"` | One of exact, centred, fit. |

Gives: `points` list of point; `tangents` list of vector; `t` list of number

### `divide_curve` Divide curve

Places points evenly along a curve, from start to end.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `count` | int | `10` | Number of gaps: an open curve gives count + 1 points, a closed one count. 1 to 500000. |

Gives: `points` list of point; `tangents` list of vector (Direction of travel at each point); `t` list of number (Position along the curve, 0 to 1)

### `ellipse` Ellipse

An ellipse on a plane, with a radius along x and one along y.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `radius_x` | number | `200` |  |
| `radius_y` | number | `100` |  |
| `segments` | int | `48` | 3 to 720. |

Gives: `curve` curve

### `evaluate_curve` Point on curve

The point at a position along a curve, with the direction there and a plane square to the curve. t runs from 0 (start) to 1 (end) by length.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `t` | number | `0.5` |  |

Gives: `point` point; `tangent` vector; `plane` plane

### `explode_curve` Curve to pieces

The straight pieces of a curve as separate lines, and the points it is stored with.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |

Gives: `lines` list of curve; `points` list of point

### `extend` Extend curve

Makes an open curve longer at its ends, carrying straight on. Negative lengths shorten it.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `start` | number | `0` | Extra length at the start. |
| `end` | number | `100` | Extra length at the end. |

Gives: `curve` curve

### `fillet_curve` Round corners

Rounds every corner of a polyline with an arc. Where a side is too short the radius shrinks to fit.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `radius` | number | `10` | At least 0. |
| `step` | number | `10` | Degrees for each piece of the arcs. 1 to 90. |

Gives: `curve` curve

### `flow_line` Flow lines

Lines that drift along an invisible swirling current, one from each start point. With a spacing they never touch: a line stops when it comes too near an earlier one, and starts that are too close are skipped.

| Input | Type | Default | Notes |
|---|---|---|---|
| `starts` | list of point | **required** |  |
| `steps` | int | `60` | 2 to 5000. |
| `step` | number | `20` | Length of each step in mm. |
| `scale` | number | `1000` | Size of the swirls in mm. |
| `seed` | int | `1` |  |
| `spacing` | number | `0` | Smallest distance between lines. At least 0. |
| `both_ways` | bool | `true` | Grow from the start in both directions. |
| `flat` | bool | `true` | Stay level. |
| `boundary` | curve |  | Lines stop at this closed curve. |

Gives: `curves` list of curve

### `formula_curve` Formula curve

Draws x(t), y(t), z(t) on a plane while t runs from Start to End. Angles in formulas are in degrees, so t from 0 to 360 is one full turn. a, b and c are numbers you can connect.

| Input | Type | Default | Notes |
|---|---|---|---|
| `x` | text | `"300 * cos(t)"` | Typed in, not wired. |
| `y` | text | `"300 * sin(t)"` | Typed in, not wired. |
| `z` | text | `"50 * sin(6 * t)"` | Typed in, not wired. |
| `start` | number | `0` |  |
| `end` | number | `360` |  |
| `count` | int | `120` | Number of pieces. 2 to 20000. |
| `closed` | bool | `false` | Join the end to the start. The point at End is then left out. |
| `smooth` | bool | `true` | Typed in, not wired. |
| `a` | number | `1` |  |
| `b` | number | `1` |  |
| `c` | number | `1` |  |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |

Gives: `curve` curve

### `frames_along` Planes along curve

Evenly spaced planes on a curve. "least twist" and "upright" are square to it (z along the curve), for profiles and rings: the first never flips or spins, the second keeps y pointing up as far as possible. "standing" has z straight up and x along the curve, for posts and people.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `count` | int | `10` | Number of gaps: an open curve gives count + 1 planes, a closed one count. 1 to 500000. |
| `kind` | text | `"least twist"` | One of least twist, upright, standing. |
| `spin` | number | `0` | Total extra turn from start to end, in degrees. |

Gives: `planes` list of plane; `t` list of number

### `join_curves` Join curves

Joins curves whose ends touch into longer ones, turning them round where needed. Runs whose ends meet become closed.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curves` | list of curve | **required** |  |
| `tolerance` | number | `0.1` | Largest gap to bridge, in mm. At least 0.0001. |

Gives: `curves` list of curve

### `line` Line

A straight line between two points.

| Input | Type | Default | Notes |
|---|---|---|---|
| `from` | point | `[0,0,0]` |  |
| `to` | point | **required** |  |

Gives: `line` curve

### `line_direction` Line from point

A straight line that starts at a point and runs in a direction for a given length.

| Input | Type | Default | Notes |
|---|---|---|---|
| `start` | point | `[0,0,0]` |  |
| `direction` | vector | `[0,0,1]` |  |
| `length` | number | `100` |  |

Gives: `line` curve

### `multi_offset` Multi-offset

Offset a planar curve at several signed distances from the original. Each row keeps all the pieces at one distance.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `distances` | list of number | `[10,20,30]` |  |

Gives: `pieces` grid of curve; `counts` list of int

### `offset_curve` Offset curve

A parallel copy of a flat curve with sharp corners. Closed curves: positive is outwards, negative inwards. Open curves: positive is to the right of the direction of travel, seen from above. If an inset falls apart, Curve is the largest part and Pieces has them all.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `distance` | number | `10` |  |

Gives: `curve` curve; `pieces` list of curve

### `outline_boolean` Combine outlines

Joins, subtracts or overlaps flat closed curves lying in one plane. Union needs only A: it merges everything that touches. Gives the outlines, largest first, and for each of them a row with its holes. Wire Outlines and Holes straight into Slab.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | list of curve | **required** | Flat closed curves. |
| `b` | list of curve | `[]` | Flat closed curves in the same plane. A grid gives one result for each row, so use Flatten to work with all at once. |
| `operation` | text | `"union"` | union: A and B together. difference: A without B. intersection: where A and B overlap. One of union, difference, intersection. |
| `holes_a` | grid of curve | `[]` | For example the holes of another Combine outlines. |
| `holes_b` | grid of curve | `[]` |  |

Gives: `outlines` list of curve; `holes` grid of curve (One row for each outline. A row may be empty); `area` number (Total area without the holes, in square mm)

### `phyllotaxis` Sunflower points

Points arranged like the seeds of a sunflower, from the middle outwards, with planes turned to match. Dome makes them drop towards the edge.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `count` | int | `200` | 0 to 100000. |
| `spacing` | number | `20` | Roughly the distance between neighbours. |
| `angle` | number | `137.50776` | Turn between one seed and the next. |
| `dome` | number | `0` | How far the outermost point drops, in mm. Negative makes a bowl. |

Gives: `points` list of point; `planes` list of plane (z follows the dome, x points outwards); `radius` list of number (Distance of each point from the middle)

### `planar_regions` Planar regions

Find bounded faces between coplanar lines or polylines, splitting crossings. Nested loops bound both the island and the surrounding region.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curves` | list of curve | **required** |  |
| `plane` | plane |  |  |

Gives: `outlines` list of curve; `holes` grid of curve; `areas` list of number

### `polygon` Polygon

A shape with equal sides on a plane. The first corner is on the x axis unless you turn it.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `radius` | number | `100` |  |
| `sides` | int | `6` | 3 to 360. |
| `measure` | text | `"corners"` | Radius measured to the corners, or to the middle of the sides. One of corners, sides. |
| `rotation` | number | `0` |  |
| `corner_radius` | number | `0` | At least 0. |

Gives: `curve` curve

### `polyline` Polyline

Connects points with straight lines.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | list of point | **required** |  |
| `closed` | bool | `false` |  |

Gives: `curve` curve

### `project_curve` Flatten curve

Drops a curve onto a plane, square to it or along a direction.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `direction` | vector |  |  |

Gives: `curve` curve

### `ready_curve` Ready-made curve

Choose a curve by its picture: heart, egg, drop, flower, spirograph, spirals, springs and more. It comes in the size you ask for, round the middle of the plane.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shape` | text | `"heart"` | One of the list below. Typed in, not wired. |
| `size` | number | `1000` | Its largest measure in the plane. At least 0.001. |
| `a` | number |  |  |
| `b` | number |  |  |
| `c` | number |  |  |
| `count` | int | `120` | How finely it is drawn. More for many petals or turns. 4 to 20000. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |

| Shape | What it does | Inputs |
|---|---|---|
| heart | For valentines and jewellery |  |
| egg | Round at one end, narrower at the other | `a` Pointed = 0.2 |
| drop | A water drop with a point | `a` Slender = 2 |
| flower | A ring with waves | `a` Petals = 6, `b` Depth = 0.25 |
| rose | Loops that all meet in the middle. Even numbers give twice as many | `a` Petals = 5 |
| gear waves | Soft teeth, as on a cookie cutter | `a` Teeth = 12, `b` Depth = 0.12 |
| figure eight | The sign for infinity |  |
| four-pointed star | Hollow sides, sharp points |  |
| three-pointed star | A rounded triangle with hollow sides |  |
| rounded triangle | As wide in every direction |  |
| kidney | A round shape with a dent |  |
| butterfly | Four wings |  |
| spirograph | A pen in a small wheel that rolls in a large one | `a` Teeth of the ring = 8, `b` Teeth of the wheel = 3, `c` Pen = 0.8 |
| woven loops | Two waves at right angles (Lissajous) | `a` Waves across = 3, `b` Waves up = 4 |
| parabola | The path of a ball, and a strong arch |  |
| wave | Even hills and valleys | `a` Waves = 3, `b` Height = 0.2 |
| S curve | From one level to another without a kink |  |
| rolling wheel | The path of a point on a wheel | `a` Turns = 3 |
| meander | A river that swings from side to side | `a` Bends = 3, `b` Swing (°) = 100 |
| even spiral | The same space between the turns | `a` Turns = 4 |
| shell spiral | Each turn is wider than the last | `a` Turns = 3, `b` Growth in a turn = 2.5 |
| road spiral | Bends more and more, as roads and rails do | `a` Turn at the end (°) = 270 |
| spring | Rises evenly while it turns | `a` Turns = 5, `b` Height = 1.5 |
| cone spring | A spring that gets narrower | `a` Turns = 6, `b` Height = 1.2 |
| ball spring | Wound round a ball | `a` Turns = 8 |
| crown | A ring that goes up and down | `a` Points = 6, `b` Height = 0.3 |
| saddle ring | The seam of a tennis ball | `a` Height = 0.4 |
| coil round a ring | A spring bent into a circle | `a` Turns = 16, `b` Thickness = 0.25 |

Gives: `curve` curve

### `rectangle` Rectangle

A rectangle on a plane, with rounded corners if you like.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `width` | number | `200` | Along the plane's x axis. |
| `height` | number | `100` | Along the plane's y axis. |
| `corner_radius` | number | `0` | At least 0. |
| `centred` | bool | `true` | Off: the plane origin is the bottom left corner. |

Gives: `curve` curve

### `resample` Redraw evenly

Redraws a curve with evenly spaced points. Corners of a polyline are cut unless a point lands on them.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `count` | int | `24` | Number of pieces. 1 to 500000. |
| `smooth` | bool |  | Leave empty to keep it as it is. |

Gives: `curve` curve

### `reverse_curve` Reverse curve

Makes a curve run the other way. A closed curve keeps its starting point.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |

Gives: `curve` curve

### `spiral` Spiral or helix

Winds round the centre of a plane while the radius goes from Start to End and it climbs by Height. Equal radii make a helix; Height 0 makes a flat spiral. Negative turns wind clockwise.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `start_radius` | number | `200` |  |
| `end_radius` | number | `200` |  |
| `height` | number | `500` |  |
| `turns` | number | `3` |  |
| `segments` | int | `36` | Pieces for each turn. 6 to 360. |

Gives: `curve` curve

### `split_curve` Split curve

Splits a curve into pieces: at positions, at the places nearest to points, and where other curves cross it. The pieces come in order along the curve. A closed curve split at one place becomes one open curve.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `at` | list of number | `[]` | Positions along the curve, 0 to 1. For 5 equal pieces: Divide curve, output T. |
| `points` | list of point | `[]` | Splits at the place nearest to each. |
| `curves` | list of curve | `[]` | Splits where these cross or touch it. |
| `plane` | plane |  | For curves at different heights: they cross as seen square to this plane. Without it they must really meet. |

Gives: `pieces` list of curve; `points` list of point (Where it was split, in order); `t` list of number (The same places as positions, 0 to 1)

### `star` Star

A star on a plane. The first tip is on the x axis unless you turn it.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `outer` | number | `100` |  |
| `inner` | number | `50` |  |
| `points` | int | `5` | 2 to 360. |
| `rotation` | number | `0` |  |
| `corner_radius` | number | `0` | At least 0. |

Gives: `curve` curve

### `start_point` Move start

Moves the place where closed curves start and end; the shape stays the same. alike makes a list of curves start on the same side. Then points, planes and lines made from them match up, and none run crosswise.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curves` | list of curve | **required** | Closed curves. |
| `to` | text | `"alike"` | alike: the first stays, every next one starts where the one before it does. position: use Position. point: the place nearest to Point. corner: the corner nearest to Point, or to the start it has now. One of alike, position, point, corner. |
| `position` | number | `0.5` | Along the curve as it is now, 0 to 1. For position. |
| `points` | list of point | `[]` | One for all curves, or one for each. For point and corner. |
| `same_way` | bool | `true` | Turn curves round that run the other way than the first. |

Gives: `curves` list of curve; `points` list of point (The new starts)

### `superellipse` Superellipse

Between an ellipse and a rectangle: power 2 is an ellipse, 4 a soft square, 1 a diamond, below 1 a star.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `radius_x` | number | `100` |  |
| `radius_y` | number | `100` |  |
| `power` | number | `4` | 0.2 to 50. |
| `segments` | int | `64` | 8 to 720. |

Gives: `curve` curve

### `tangent_arcs` Arcs touching circles

Arcs of one radius that run smoothly from one circle into another. Bridging arcs curve in between the circles, like a waist; hugging arcs go round the outside of both, like an egg. Instead of a circle, a or b may be a straight line.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | curve | **required** | A circle, an arc (counts as its whole circle) or a straight line. |
| `b` | curve | **required** | In the same plane as a. |
| `radius` | number | `100` | Of the arcs, in mm. At least 0. |
| `segments` | int | `0` | Pieces for each arc. 0 chooses a sensible number. 0 to 720. |

Gives: `bridging` list of curve (From a to b, the left one first. Between two lines: the rounded corner); `hugging` list of curve (From a to b, the left one first. Needs a large radius); `mixed` list of curve (Arcs that go round one circle and touch the other from outside: first round a, then round b); `centres` list of point (The middle of every arc: bridging, then hugging, then mixed)

### `tangent_lines` Lines touching circles

The straight lines that just touch a circle: two from a point, or four between two circles. Outer lines run along the outside, like a belt; inner lines cross in between. An arc counts as its whole circle.

| Input | Type | Default | Notes |
|---|---|---|---|
| `circle` | curve | **required** |  |
| `point` | point |  | Draws the lines from here to the circle. |
| `other` | curve |  | Draws the lines between the two circles. In the same plane. |

Gives: `from_point` list of curve (From the point to where they touch, the left one first); `outer` list of curve (From touching point to touching point, the left one first); `inner` list of curve (Nothing when the circles overlap)

### `torus_knot` Knot

A closed curve that winds P times round the middle and Q times round the ring. 2 and 3 give the classic trefoil. P and Q should have no common divisor.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `radius` | number | `300` |  |
| `ring_radius` | number | `120` |  |
| `p` | int | `2` | 1 to 60. |
| `q` | int | `3` | 0 to 60. |
| `segments` | int | `200` | 12 to 5000. |

Gives: `curve` curve

### `trim_curve` Part of a curve

The part of a curve between two positions, 0 being the start and 1 the end. On a closed curve it may run past the seam, for example from 0.8 to 0.2.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `from` | number | `0` |  |
| `to` | number | `0.5` |  |

Gives: `curve` curve

### `tween_curves` Curves in between

Gradually changes one curve into another, giving Count curves in order from a to b.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | curve | **required** |  |
| `b` | curve | **required** |  |
| `count` | int | `5` | 1 to 500000. |
| `include_ends` | bool | `true` | Count includes a and b themselves. |

Gives: `curves` list of curve

### `wave` Wave line

A wave that runs from one point to another, swinging in the given direction.

| Input | Type | Default | Notes |
|---|---|---|---|
| `from` | point | `[0,0,0]` |  |
| `to` | point | `[1000,0,0]` |  |
| `amplitude` | number | `50` |  |
| `waves` | number | `4` | Number of full waves. |
| `phase` | number | `0` | Shifts the wave along, in degrees. |
| `direction` | vector | `[0,0,1]` |  |
| `shape` | text | `"sine"` | One of sine, triangle, square. |
| `segments` | int | `16` | Pieces for each wave of a sine. 4 to 128. |

Gives: `curve` curve

## Surfaces

### `contour` Contours

Cuts a mesh, surface or solid with parallel planes and gives the cut lines, grouped by level: one list of curves per plane, starting from the low end.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | mesh | **required** | Mesh, surface or solid. |
| `direction` | vector | `[0,0,1]` | The planes are square to this. |
| `spacing` | number | `100` | At least 0.001. |
| `count` | int | `0` | Number of planes, spread evenly. 0 uses the spacing. 0 to 2000. |

Gives: `curves` grid of curve; `planes` list of plane

### `divide_surface` Divide surface

A grid of points over a surface, as a list of rows. Each row runs along u; rows go up in v.

| Input | Type | Default | Notes |
|---|---|---|---|
| `surface` | surface | **required** |  |
| `u` | int | `10` | Gaps along u: u + 1 points per row (u if the surface closes on itself). 1 to 1000. |
| `v` | int | `10` | Gaps along v. 1 to 1000. |

Gives: `points` grid of point; `normals` grid of vector; `planes` grid of plane (x runs along u, z is the normal); `uv` grid of point (Position of each point as (u, v, 0))

### `edge_surface` Surface from edges

A surface filling 4 curves that meet at their ends, given in any order. With 2 curves it spans straight between them.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curves` | list of curve | **required** | 2 or 4 open curves. |
| `u` | int | `24` | Gaps along the first curve. 1 to 400. |
| `v` | int | `24` | Gaps across. 1 to 400. |

Gives: `surface` surface

### `evaluate_surface` Point on surface

The point, normal and plane at a position on a surface. u and v run from 0 to 1.

| Input | Type | Default | Notes |
|---|---|---|---|
| `surface` | surface | **required** |  |
| `u` | number | `0.5` |  |
| `v` | number | `0.5` |  |

Gives: `point` point; `normal` vector; `plane` plane (x runs along u, z is the normal)

### `flat_face` Flat face

Fills closed flat curves with flat faces that have no thickness. A curve inside another becomes a hole, and a curve inside that hole a face again. Faces look up. Upright ones look to the back (y), or else to the right (x), whichever way the curve was drawn.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curves` | list of curve | **required** | Closed flat curves. They may lie in different planes, but must not cross each other. |
| `holes` | list of curve | `[]` | Closed curves that are always holes. |
| `flip` | bool | `false` |  |

Gives: `faces` list of mesh (One for each face, in the order of the curves. Thicken makes them solid); `areas` list of number (Without the holes, in square mm)

### `flatten_panels` Make panels flat

Moves the points of a mesh a little until every panel is flat, so it can be cut from glass or sheet. Warp is how far the corners of a panel lie from its middle plane.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** | Mesh of panels with four or more corners. Join panels into one mesh first. |
| `tolerance` | number | `0.01` | Largest warp allowed, in mm. At least 0.0001. |
| `keep_border` | bool | `false` | Open edges stay where they are. Often there is then no flat answer for every panel. |
| `fixed` | list of point | `[]` | Points to keep in place. The nearest corner of the mesh is held. |
| `rounds` | int | `30` | 0 to 500. |

Gives: `mesh` mesh; `panels` list of curve (Outline of each panel); `before` list of number (Warp of each panel before, in mm); `after` list of number (Warp of each panel after, in mm); `moved` number (Farthest any point moved, in mm)

### `form_find` Hang, stretch or inflate

Lets a mesh or surface settle until every point is in balance. shell hangs it like a chain net and turns it over, so it stands in pure compression; sail pulls it tight; cushion blows it up. The lines of the mesh are the threads, so its pattern shapes the result.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** | Mesh or surface. About 20 to 40 faces each way works well. |
| `anchors` | list of point | `[]` | Points that hold it. The nearest corner of the mesh moves to each one. Left empty: see Hold. |
| `hold` | text | `"automatic"` | What to hold without anchors. automatic = the corners, and for a cushion the whole border. One of automatic, corners, border. |
| `kind` | text | `"shell"` | One of shell, sail, cushion. |
| `stretch` | number |  | Length of the lines compared with now. More than 1 rises higher, less than 1 pulls tighter. Left out: 1.15 for a shell, 0.6 for a sail, 1.1 for a cushion. 0.05 to 10. |
| `load` | number |  | Weight. Lines give way about 1% at 1. It lifts a shell and pulls the others down; negative turns it round. Left out: 1 for a shell, otherwise 0. -1000 to 1000. |
| `pressure` | number |  | Air pressure towards the side the faces look at. Above 20 it swells like rubber. Left out: 1 for a cushion, otherwise 0. -200 to 200. |
| `edge` | number | `4` | Strength of the open edges compared with the lines inside. High keeps the edge of a sail straighter. 0.01 to 1000. |
| `rounds` | int | `100` | At most this many. It stops when nothing moves any more. 1 to 1000. |

Gives: `mesh` mesh; `lines` list of curve (Every line of the net, for Struts or Pipe); `forces` list of number (Pull (or push, in a shell) in each line; the strongest is 1); `held` list of point (Where it is held); `moves` number (How far points still moved in the last round, in mm)

### `frame_panels` Framed panels

Turns each panel outline into a solid frame with an opening, and a pane that fills the opening. Drive the opening with one number per panel for a changing facade.

| Input | Type | Default | Notes |
|---|---|---|---|
| `panel` | curve | **required** | Closed outline, for example from Panels or Voronoi. |
| `opening` | number | `0.7` | Size of the opening: 0 = solid panel, 1 = almost fully open. |
| `thickness` | number | `40` | Depth of the frame, along the panel normal. At least 0.1. |
| `glass_thickness` | number | `8` | 0 makes each pane one flat face, which is much quicker for big facades. Leave the Glass output unused for open frames. At least 0. |
| `style` | text | `"even"` | even = same frame width all round; scaled = opening is a smaller copy of the panel. One of even, scaled. |
| `gap` | number | `0` | Joint between neighbouring panels. At least 0. |
| `place` | text | `"outside"` | Where the frame sits relative to the outline. One of outside, centred, inside. |

Gives: `frames` mesh (One solid per panel); `glass` mesh (One pane per panel, in the middle of the frame. Nothing where the panel is solid); `openings` curve (Outline of each opening)

### `iso_curves` Curves on surface

Evenly spaced curves running along a surface in one direction.

| Input | Type | Default | Notes |
|---|---|---|---|
| `surface` | surface | **required** |  |
| `direction` | text | `"u"` | Which way the curves run. One of u, v. |
| `count` | int | `10` | Number of curves, the two edges included. 1 to 2000. |
| `detail` | int | `0` | Points per curve. 0 uses the surface's own points. 0 to 1000. |

Gives: `curves` list of curve

### `loft_surface` Loft surface

A surface through a list of curves, in order. The curves may have different shapes and point counts. u runs along the curves, v from the first curve to the last. For a solid, use Loft.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curves` | list of curve | **required** |  |
| `style` | text | `"smooth"` | One of smooth, straight. |
| `loop` | bool | `false` | Join the last curve back to the first. |

Gives: `surface` surface

### `map_to_surface` Map onto surface

Lays a flat drawing on a surface: curves, points, meshes or solids drawn on the ground. x becomes u, y becomes v, and z becomes the height above the surface. The rectangle round the whole drawing covers the surface, unless you give its size. Long lines and faces are divided so that they follow the curve.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | any nesting of geometry | **required** | Everything here counts as one drawing. |
| `surface` | surface | **required** |  |
| `width` | number | `0` | Width of the drawing area, along x. 0 uses the drawing itself. At least 0. |
| `depth` | number | `0` | Depth of the drawing area, along y. 0 uses the drawing itself. At least 0. |
| `corner` | point |  | Lowest corner of the drawing area. Left empty, the corner of the drawing itself. |
| `repeat_u` | int | `1` | How many times the drawing is repeated along u. 1 to 500. |
| `repeat_v` | int | `1` | 1 to 500. |

Gives: `geometry` geometry (In the same order as the drawing. Repeats follow one after another in one list); `planes` list of plane (For drawn points: a plane at each, x along u, z away from the surface. For Place copies)

### `morph_to_surface` Fit module to surface

Repeats a module over a surface and bends it into every cell, so that neighbours meet exactly and closed surfaces join up. Draw the module lying on the ground: its x goes along u, its y along v and its height away from the surface. For many equal copies that need not bend, Place copies is lighter.

| Input | Type | Default | Notes |
|---|---|---|---|
| `module` | list of mesh | **required** | One module, or several to use in turn. Join the parts of one module with Join meshes first. |
| `surface` | surface | **required** |  |
| `u` | int | `10` | Modules along u. 1 to 1000. |
| `v` | int | `10` | Rows of modules. 1 to 1000. |
| `height` | list of number | `[0]` | 0 keeps the height as drawn; below 0 goes to the other side. Also takes one number for each cell, or one for each corner of the cells, row by row, for a height that changes smoothly. |
| `alternate` | text | `"none"` | Turns or mirrors every second module. "mirror to match" mirrors them so that any pattern meets its own image at every joint. One of none, mirror to match, mirror x, mirror y, turn 90, turn 180. |
| `detail` | int | `0` | Cuts long faces so they follow the curve: 4 cuts a cell in 4 each way, 1 cuts nothing, 0 chooses from how much the surface bends. 0 to 40. |
| `index` | list of int | `[]` | With several modules: which one goes in each cell (0 is the first). |
| `join` | bool | `false` | Also make the Joined output. |

Gives: `meshes` list of mesh (One mesh per cell, row by row); `joined` mesh (All modules as one mesh, without the walls between neighbours. Only when Join is on); `uv` list of point (Middle of each cell on the surface as (u, v, 0), both 0 to 1)

### `network_surface` Surface from a curve network

A smooth surface that passes through two sets of crossing curves, like cloth over a wire frame. Every curve of one set must cross every curve of the other. Order and direction do not matter. Closed curves in one set give a tube. Ends that stick out are left off.

| Input | Type | Default | Notes |
|---|---|---|---|
| `along` | list of curve | **required** | At least 2 curves. u runs along them. |
| `across` | list of curve | **required** | At least 2 curves that cross the others. v runs along them. |
| `u` | int | `0` | Gaps along u. 0 = enough to look smooth. 0 to 1000. |
| `v` | int | `0` | Gaps along v. 0 = enough to look smooth. 0 to 1000. |

Gives: `surface` surface; `points` grid of point (Where the curves cross: one row for each curve along); `gap` number (The largest distance between two curves where they should cross. Best is 0)

### `offset_surface` Offset surface

A surface at an even distance from another. Positive goes the way the normals point.

| Input | Type | Default | Notes |
|---|---|---|---|
| `surface` | surface | **required** |  |
| `distance` | number | `50` |  |

Gives: `surface` surface

### `panels` Panels

Divides a surface into panels. Every output has one entry per panel, row by row from the bottom, left to right.

| Input | Type | Default | Notes |
|---|---|---|---|
| `surface` | surface | **required** |  |
| `u` | int | `10` | Panels along u. 1 to 500. |
| `v` | int | `10` | Rows of panels. 1 to 500. |
| `kind` | text | `"quads"` | One of quads, diamonds, triangles, hexagons, bricks. |

Gives: `panels` list of curve (Closed outlines, anticlockwise seen from the normal side); `centres` list of point; `normals` list of vector; `planes` list of plane (At the centre, x along u, z = normal); `uv` list of point (Centre of each panel on the surface as (u, v, 0), both 0 to 1); `rows` list of int (Row number of each panel, from 0); `columns` list of int (Place of each panel in its row, from 0)

### `ready_surface` Ready-made surface

Choose a surface by its picture: roofs, vaults, domes, vases, ramps, twisted rings and more. It comes in the size you ask for, standing on the middle of the plane. Give it a thickness with Thicken, or panels with Panels.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shape` | text | `"saddle"` | One of the list below. Typed in, not wired. |
| `size` | number | `5000` | Its largest measure in the plane. At least 0.001. |
| `a` | number |  | Heights and distances are compared with the shape: 1 is half its width. |
| `b` | number |  | Heights and distances are compared with the shape: 1 is half its width. |
| `c` | number |  | Heights and distances are compared with the shape: 1 is half its width. |
| `nx` | int | `32` | How finely it is divided the one way. 1 to 400. |
| `ny` | int | `24` | And the other way. 1 to 400. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |

| Shape | What it does | Inputs |
|---|---|---|
| saddle | Two corners up, two down. Built from straight lines (hypar) | `a` Height = 0.5 |
| horse saddle | Up at the front and back, down at the sides | `a` Height = 0.5 |
| barrel vault | A tunnel roof | `a` Height = 0.6 |
| pillow | Highest in the middle, flat along the edges | `a` Height = 0.5 |
| egg box | Hills and valleys in both directions | `a` Hills = 2, `b` Height = 0.2 |
| rolling waves | Waves in one direction | `a` Waves = 3, `b` Height = 0.2 |
| ripples | Rings round the middle, as in water | `a` Rings = 3, `b` Height = 0.25 |
| circus tent | A sharp top with hollow sides | `a` Height = 0.8 |
| wavy shed roof | Straight along one side, a wave along the other (conoid) | `a` Waves = 2, `b` Height = 0.4 |
| three-way saddle | Three valleys and three hills | `a` Height = 0.4 |
| dome | Half a ball, or part of one | `a` Part of a ball = 0.5 |
| cooling tower | Narrow in the middle. Built from straight lines (hyperboloid) | `a` Height = 2.4, `b` Waist = 0.6 |
| soap film between rings | The smallest surface between two rings (catenoid) | `a` Height = 1.2 |
| vase | A belly and a neck | `a` Height = 2.4, `b` Belly = 0.35 |
| pumpkin | A ball with ribs | `a` Ribs = 10, `b` Depth = 0.12 |
| trumpet | Opens wider and wider | `a` Length = 2.2 |
| ring | A doughnut (torus) | `a` Thickness = 0.35 |
| spiral ramp | A ramp round a post (helicoid) | `a` Turns = 2, `b` Height = 1.6, `c` Hole = 0.2 |
| strip with one side | A band with half a turn in it (Moebius) | `a` Width = 0.7, `b` Half turns = 1 |
| twisted tower | A square that turns as it rises | `a` Turn (°) = 90, `b` Height = 3 |
| twisted ring | A ring with a square section that turns | `a` Quarter turns = 2, `b` Thickness = 0.3 |
| sea shell | Winds round and grows | `a` Turns = 3, `b` Growth in a turn = 2 |
| bottle without an inside | Passes through itself (Klein) |  |
| folded flower | Curls back through itself (Enneper) | `a` How far = 1.4 |

Gives: `surface` surface

### `scatter_on` Scatter on

Random points spread evenly by area over a surface, mesh or solid, with a smallest distance between them. Wire the planes into Place copies to put something on each.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** | Surface, mesh or solid. Points on a surface lie on the true curved shape. |
| `count` | int | `200` | 0 to 20000. |
| `spacing` | number | `0` | Smallest straight distance between two points. There may be fewer points when they no longer fit. At least 0. |
| `seed` | int | `1` |  |
| `align` | text | `"surface"` | Way the planes stand: square to the surface, or straight up. One of surface, upright. |
| `random_turn` | bool | `false` | Turns every plane by chance about its own normal. |

Gives: `points` list of point; `normals` list of vector; `planes` list of plane; `uv` list of point (Position of each point as (u, v, 0). Only for a surface)

### `soap_film` Smallest surface

The surface with the smallest area between fixed borders, like a soap film in a wire. Start from any mesh with the right borders, for example Loft surface between two rings. A closed curve works too: set Detail to 3 or more.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** | Mesh, surface or closed curve. Its open edges stay where they are. |
| `fixed` | list of point | `[]` | More points to hold. The nearest corner of the mesh moves to each one. |
| `detail` | int | `0` | Splits the faces first, each level in 4. 0 to 5. |
| `rounds` | int | `60` | At most this many. It stops when nothing moves any more. 1 to 1000. |

Gives: `mesh` mesh; `area` number (Square mm); `moves` number (How far points still moved in the last round, in mm)

### `surface_from_function` Surface from formula

A rectangular surface whose height comes from a formula, a grid of heights, or both added together. The formula may use x and y (mm from the corner), u and v (0 to 1), and the numbers a, b, c. Angles are in degrees.

| Input | Type | Default | Notes |
|---|---|---|---|
| `formula` | text | `"0"` | For example: a * sin(u * 360) * cos(v * 180). |
| `width` | number | `1000` | Size along x. At least 0.001. |
| `depth` | number | `1000` | Size along y. At least 0.001. |
| `nx` | int | `24` | Gaps along x. Not used when heights are given. 1 to 400. |
| `ny` | int | `24` | Gaps along y. Not used when heights are given. 1 to 400. |
| `a` | number | `100` |  |
| `b` | number | `0` |  |
| `c` | number | `0` |  |
| `heights` | grid of number | `[]` | Rows of heights, each row running along x. |
| `plane` | plane | `[0,0,0]` | Corner and direction of the rectangle. |

Gives: `surface` surface; `points` grid of point (Rows of points)

### `surface_from_points` Surface through points

A smooth surface through a grid of points: a list of rows, each with the same number of points. u runs along a row, v from row to row.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | grid of point | **required** | Rows of points. |
| `smooth` | bool | `true` | Off gives straight facets between the points. |
| `closed_u` | bool | `false` | Join the end of every row to its start. |
| `closed_v` | bool | `false` | Join the last row to the first. |

Gives: `surface` surface

### `surface_patch` Part of a surface

The piece of a surface between two u and two v values, still a surface. Give lists of values for several pieces.

| Input | Type | Default | Notes |
|---|---|---|---|
| `surface` | surface | **required** |  |
| `u_from` | number | `0` | 0 is the start of the surface, 1 the end. |
| `u_to` | number | `0.5` | Where the surface closes on itself, a value below From goes on through the seam. |
| `v_from` | number | `0` |  |
| `v_to` | number | `1` |  |

Gives: `surface` surface

### `surface_to_mesh` Surface to mesh

Turns a surface into a mesh of four-cornered faces. 0 keeps the surface's own points.

| Input | Type | Default | Notes |
|---|---|---|---|
| `surface` | surface | **required** |  |
| `u` | int | `0` | 0 to 1000. |
| `v` | int | `0` | 0 to 1000. |

Gives: `mesh` mesh


## Solids

### `beam` Beam

A straight rectangular bar between two points, centred on the line.

| Input | Type | Default | Notes |
|---|---|---|---|
| `from` | point | `[0,0,0]` |  |
| `to` | point | `[1000,0,0]` |  |
| `width` | number | `50` | Sideways size. |
| `height` | number | `100` | Size in the up direction. |
| `up` | vector | `[0,0,1]` | Which way the height points. |
| `extend` | number | `0` | Added at both ends. |

Gives: `mesh` mesh

### `beam_on_curve` Beam along curve

A rectangular bar that follows a curve and stays upright.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `width` | number | `50` | Sideways size. |
| `height` | number | `100` | Size in the up direction. |
| `align` | text | `"centre"` | Where the bar sits relative to the curve. One of centre, above, below. |
| `up` | vector | `[0,0,1]` | Which way the height points. |

Gives: `mesh` mesh

### `box` Box

A box standing on a plane. Give a list of planes or sizes for many boxes.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `[0,0,0]` | Where it stands. A point works too. |
| `width` | number | `100` | Size along the plane's x. |
| `depth` | number | `100` | Size along the plane's y. |
| `height` | number | `100` | Size along the plane's normal. Negative goes down. |
| `centred` | bool | `true` | On: the plane's origin is the middle of the base. Off: it is a corner. |

Gives: `mesh` mesh

### `box_between` Box between points

A box with two opposite corners at the given points, square to the axes.

| Input | Type | Default | Notes |
|---|---|---|---|
| `from` | point | `[0,0,0]` |  |
| `to` | point | `[100,100,100]` |  |

Gives: `mesh` mesh

### `cone` Cone

A cone, or a cut-off cone when the top radius is more than 0. 4 sides give a pyramid.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `[0,0,0]` | Where it stands. A point works too. |
| `radius` | number | `50` | At least 0. |
| `top_radius` | number | `0` | At least 0. |
| `height` | number | `100` |  |
| `sides` | int | `32` | 3 to 360. |

Gives: `mesh` mesh

### `cut_solid` Cut solid with plane

Cuts a solid in two with a plane and closes the cut with a flat face. Front is the side the plane's normal points to. A solid gives two solids. An open mesh is cut too, and stays open.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | A point cuts level through that point. |
| `keep` | text | `"both"` | What Pieces holds. One of both, front, back. |

Gives: `pieces` list of mesh (The sides that are kept, front first); `front` mesh (Nothing when there is no mesh in front of the plane); `back` mesh (Nothing when there is no mesh behind the plane); `outlines` list of curve (Outlines of the new face); `holes` grid of curve (A row of holes for each outline)

### `cylinder` Cylinder

A cylinder standing on a plane. Use few sides for a prism: 6 gives a hexagonal bar.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `[0,0,0]` | Where it stands. A point works too. |
| `radius` | number | `50` |  |
| `height` | number | `100` | Negative goes down. |
| `sides` | int | `32` | 3 to 360. |
| `hole` | number | `0` | Radius of a hole through the middle. 0 = solid. At least 0. |

Gives: `mesh` mesh

### `drill` Drill holes

Drills truly round holes into a finished solid. Best done last, also in shapes from Field to solid: holes made in the field itself look jagged.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** | What is drilled. |
| `planes` | list of plane | `[{"origin":[0,0,0],"normal":[0,0,1]}]` | Where the drill goes in, against the direction of the plane. Points will do for holes that go straight down. |
| `diameter` | number | `8` | At least 0.1. |
| `depth` | number | `0` | 0 goes all the way through. At least 0. |
| `both_ways` | bool | `false` | On: the hole also goes on upwards from the plane. |
| `sink` | number | `0` | Diameter of a countersink for a screw head. 0 for none. At least 0. |
| `sink_shape` | text | `"cone"` | One of cone, flat. |
| `sink_depth` | number | `5` | For a flat one. At least 0. |
| `sides` | int | `32` | More sides look rounder. 6 to 128. |

Gives: `mesh` mesh

### `extrude` Extrude

Pushes a closed curve into a solid. An open curve becomes an upright sheet. Goes up from a flat curve unless a direction is given.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `height` | number | `100` | Negative goes the other way. 0 uses the length of the direction. |
| `direction` | vector |  | Leave out to go square to the curve. |
| `holes` | list of curve | `[]` | Closed curves cut through the solid. Holes that cross an edge are left out. |
| `taper` | number | `0` | Lean of the sides in degrees. Positive gets narrower. -80 to 80. |

Gives: `mesh` mesh

### `follow_me` Follow Me

SketchUp's own Follow Me: runs a profile along a path, with sharp mitred corners. A curve inside the profile makes it hollow, so a tube needs two circles. Draw the profile on the XY plane around the origin: the origin follows the path, x points right and y up. For twisting, tapering or hundreds of bars, use Sweep or Pipe: those are quicker.

| Input | Type | Default | Notes |
|---|---|---|---|
| `profile` | list of curve | **required** | One closed curve, and closed curves inside it for the hollows. |
| `path` | curve | **required** | Straight or bent, open or closed. |
| `round` | number | `0` | Radius for the corners of the path. 0 keeps them sharp. At least 0. |

Gives: `mesh` mesh; `length` number (Of the path, in mm)

### `geodesic_sphere` Geodesic sphere

A ball made of nearly equal triangles. Use Mesh faces or Mesh edges to turn it into panels or struts.

| Input | Type | Default | Notes |
|---|---|---|---|
| `centre` | point | `[0,0,0]` |  |
| `radius` | number | `500` |  |
| `detail` | int | `3` | Each side of an icosahedron is split into this many. 1 to 40. |
| `dome` | bool | `false` | Keep only the upper half (open at the bottom). |

Gives: `mesh` mesh

### `hull` Convex hull

The tightest solid without hollows that wraps a list of points.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | list of point | **required** |  |

Gives: `mesh` mesh

### `infill` Gyroid infill

A block filled with a flowing minimal surface, as one solid with flat cut sides.

| Input | Type | Default | Notes |
|---|---|---|---|
| `kind` | text | `"gyroid"` | One of gyroid, diamond, primitive. |
| `size` | vector | `[300,300,300]` | Size of the block. |
| `corner` | point | `[0,0,0]` | Lowest corner of the block. |
| `cell` | number | `200` | Size of one repeat of the pattern. At least 0.01. |
| `thickness` | number | `20` | Wall thickness. At least 0.01. |
| `resolution` | int | `24` | Steps along the longest side. More is smoother, with many more faces. 4 to 60. |

Gives: `mesh` mesh

### `isosurface` Solid from formula

The solid where a formula in x, y and z is below 0, cut to a box. x, y and z are millimetres from the middle of the box; angles are in degrees.

| Input | Type | Default | Notes |
|---|---|---|---|
| `formula` | text | `"sqrt(x^2 + y^2 + z^2) - a"` | May use x, y, z, a, b and c. |
| `a` | number | `90` |  |
| `b` | number | `0` |  |
| `c` | number | `0` |  |
| `size` | vector | `[200,200,200]` | Size of the box. |
| `centre` | point | `[0,0,0]` |  |
| `resolution` | int | `24` | Steps along the longest side. 4 to 60. |

Gives: `mesh` mesh

### `loft` Loft

A solid through a list of closed curves, in order. The curves may have different shapes and point counts. Open curves give a sheet.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curves` | list of curve | **required** |  |
| `style` | text | `"smooth"` | smooth flows through the curves, straight runs directly from one to the next. One of smooth, straight. |
| `caps` | bool | `true` | Close the two ends. |
| `loop` | bool | `false` | Join the last curve back to the first. |
| `detail` | int | `6` | Steps between curves in the smooth style. 1 to 60. |

Gives: `mesh` mesh

### `metaballs` Metaballs

Balls and thick lines that melt into each other as one smooth solid.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | list of point | `[]` | Centres of the balls. |
| `radii` | list of number | `[100]` | One radius, or one per point. |
| `lines` | list of curve | `[]` | Curves that become smooth, melted bars. |
| `line_radii` | list of number | `[30]` | One radius, or one per curve. |
| `threshold` | number | `1` | Lower melts more and gets fatter. 1 gives a single ball its true radius. 0.05 to 3. |
| `resolution` | int | `32` | Steps along the longest side. More is smoother and slower. 6 to 120. |

Gives: `mesh` mesh

### `pipe` Pipe

A round bar along a curve. Works on closed curves too.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `radius` | number | `20` |  |
| `radii` | list of number | `[]` | Radii spread evenly from start to end. Replaces the single radius. |
| `sides` | int | `12` | 4 gives a square bar. 3 to 120. |
| `ends` | text | `"flat"` | One of flat, round, open. |
| `corners` | text | `"square"` | What happens at sharp bends of a polyline. Corners sharper than 60 degrees always go round on the outside. One of square, round. |

Gives: `mesh` mesh

### `polyhedron` Polyhedron

A solid with regular faces: the 5 Platonic and 13 Archimedean solids, prisms and antiprisms. All its edges are equally long. Partner gives the solid with a corner for every face: a cube becomes an octahedron, a cuboctahedron a rhombic dodecahedron (the Catalan solids), a prism a double pyramid.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shape` | text | `"icosahedron"` | One of tetrahedron, cube, octahedron, dodecahedron, icosahedron, truncated tetrahedron, cuboctahedron, truncated cube, truncated octahedron, rhombicuboctahedron, truncated cuboctahedron, snub cube, icosidodecahedron, truncated dodecahedron, truncated icosahedron, rhombicosidodecahedron, truncated icosidodecahedron, snub dodecahedron, prism, antiprism. |
| `partner` | bool | `false` | The dual solid instead. |
| `size` | number | `500` | In mm. |
| `size_by` | text | `"radius"` | radius: from the middle to the furthest corner. edge: length of the longest edge. One of radius, edge. |
| `sides` | int | `5` | Only for a prism and an antiprism. 3 to 120. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `stand` | bool | `true` | On: it stands on the plane. Off: the plane goes through its middle. |

Gives: `mesh` mesh; `name` text; `sides` list of int (Number of sides of each face, for Colour faces); `edge` number (Length of the longest edge); `radius` number (From the middle to the furthest corner)

### `reshape_solid` Reshape solid

Makes a new solid from the faces, edges and corners of a closed one. dual: a corner for every face. ambo: cuts the corners off up to the middles of the edges. truncate: cuts them off less far. kis: a pyramid on every face. expand: moves the faces apart and fills the gaps. snub: the same with a twist. Use several after each other for endless patterns.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** | A closed solid with few faces, such as a Polyhedron or a Box. |
| `operation` | text | `"truncate"` | One of dual, ambo, truncate, kis, expand, snub. |
| `amount` | number |  | Leave out for the most even look. truncate: how much of each edge goes, 0 to 0.5. kis: height of the pyramids compared to the edges, negative goes inwards. expand, snub: how much the faces shrink, 0 to 1. |
| `times` | int | `1` | 0 to 6. |
| `round` | bool | `false` | Moves the corners until all faces are flat and every edge touches the same ball. Not for shapes with a hole or a dent. |

Gives: `mesh` mesh; `sides` list of int (Number of sides of each face, for Colour faces)

### `revolve` Revolve

Turns a profile round an axis. Draw the profile to one side of the axis, for example on the XZ plane for a vase. The ends of an open profile are joined to the axis to make it solid.

| Input | Type | Default | Notes |
|---|---|---|---|
| `profile` | curve | **required** |  |
| `angle` | number | `360` | -360 to 360. |
| `axis` | vector | `[0,0,1]` |  |
| `origin` | point | `[0,0,0]` | A point on the axis. |
| `sides` | int | `48` | Steps in a full turn. 3 to 360. |
| `solid` | bool | `true` | Off leaves an open profile as a thin sheet, ready for Thicken. |

Gives: `mesh` mesh

### `round_edges` Round edges

Rounds the edges of a solid, or chamfers them with 1 segment. Edges flatter than Angle are left alone, so a cylinder keeps its sides and only its rims are rounded. Flat sides stay flat. When the radius does not fit, the largest that does is used.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** | A closed solid. |
| `radius` | number | `10` | In mm. For a chamfer of a square edge: how far it cuts back on both sides. At least 0. |
| `segments` | int | `4` | 1 = chamfer. More is rounder and heavier. 1 to 32. |
| `angle` | number | `30` | Only edges where the surface turns more than this many degrees. 1 to 175. |
| `which` | text | `"all"` | Outer edges stick out, inner edges lie in a corner. One of all, outer, inner. |
| `near` | list of geometry | `[]` | Points or curves that choose edges. A point takes the edges close to it, a curve those that run along it. Edges that go on smoothly come along. Leave out for all edges. |
| `distance` | number | `10` | How close to Near an edge has to be, in mm. At least 0. |

Gives: `mesh` mesh; `edges` list of curve (The edges that were rounded, where they were before)

### `shell_solid` Shell solid

Remove listed faces by zero-based index and thicken the remaining skin inward. Use a simple solid and a small thickness. Check for self-intersections at tight corners.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |
| `openings` | list of int | `[]` |  |
| `thickness` | number | `2` | At least 0.01. |

Gives: `mesh` mesh

### `slab` Slab

A flat plate from a closed curve, with optional openings. By default the curve is the top face.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `thickness` | number | `200` | At least 0.001. |
| `holes` | list of curve | `[]` | Holes that cross an edge are left out. |
| `place` | text | `"below"` | Where the thickness goes. One of below, centred, above. |

Gives: `mesh` mesh

### `solid_common` Overlap of solids

Keeps only what lies in both the shape and every one of the others.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** |  |
| `others` | list of geometry | **required** |  |

Gives: `mesh` mesh (Nothing when they do not overlap)

### `solid_join` Join solids

Makes one solid of several that overlap or touch, without walls inside.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | list of geometry | **required** |  |

Gives: `mesh` mesh

### `solid_subtract` Subtract solids

Cuts solids out of other solids, exactly: flat faces stay flat and round holes stay round. Every shape is cut with all the cutters.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** | What is cut. |
| `cutters` | list of geometry | **required** | What is taken away. |

Gives: `mesh` mesh (Nothing when it is cut away completely)

### `sphere` Sphere

A ball around a point.

| Input | Type | Default | Notes |
|---|---|---|---|
| `centre` | point | `[0,0,0]` |  |
| `radius` | number | `50` |  |
| `sides` | int | `24` | Faces round the middle. 4 to 180. |

Gives: `mesh` mesh

### `strut_network` Struts

Turns many lines into round bars, as one mesh. Good for space frames, diagrids and trees. Curves with bends become pipes.

| Input | Type | Default | Notes |
|---|---|---|---|
| `lines` | list of curve | **required** |  |
| `radii` | list of number | `[10]` | One radius, or one per line. |
| `end_radii` | list of number | `[]` | Radius at the end of each line, for tapered branches. |
| `sides` | int | `8` | 3 to 60. |
| `joints` | number | `0` | Size of a ball at every joint, as a multiple of the bar radius. 0 = none. At least 0. |

Gives: `mesh` mesh

### `sweep` Sweep

Runs a profile along a path. Draw the profile on the XY plane around the origin: the origin follows the path, x points right (looking along the path) and y points up. A closed profile gives a solid, an open one a sheet.

| Input | Type | Default | Notes |
|---|---|---|---|
| `profile` | curve | **required** | Drawn on the XY plane. |
| `path` | curve | **required** |  |
| `upright` | text | `"level"` | level keeps the profile upright, for handrails and beams. smooth lets it roll freely, for loops and spirals in space. One of level, smooth. |
| `twist` | number | `0` | Total turn from start to end, in degrees. |
| `end_scale` | number | `1` | Size of the profile at the end. 0 gives a point. At least 0. |
| `scales` | list of number | `[]` | Sizes spread evenly from start to end. Replaces the end scale. |
| `caps` | bool | `true` |  |
| `corners` | text | `"square"` | One of square, round. |
| `corner_radius` | number | `50` | Bend radius for round corners. At least 0. |

Gives: `mesh` mesh

### `sweep_two` Sweep along two rails

Carries a profile along two rails and stretches it to reach from one to the other. The left end of the profile follows rail A, the right end rail B, and y stands up from the rails. A closed profile gives a solid, an open one a sheet. Several profiles blend into each other. The rails may differ in length; one that runs the other way is turned round.

| Input | Type | Default | Notes |
|---|---|---|---|
| `profiles` | list of curve | **required** | One or more, all open or all closed. |
| `rail_a` | curve | **required** |  |
| `rail_b` | curve | **required** | Open like rail A, or closed like it. |
| `position` | text | `"flat"` | flat: drawn on the XY plane, spread evenly from start to end. in place: standing between the rails already, each where it belongs. One of flat, in place. |
| `height` | text | `"keep"` | keep: the same height all along. scale: the height grows and shrinks with the width. One of keep, scale. |
| `caps` | bool | `true` | Close the two ends of a solid. |

Gives: `mesh` mesh; `surface` surface (The same without caps, for Panels, Thicken or Points on a surface. u runs across, v along the rails)

### `text_3d` 3D text

Solid letters in a font that is on this computer. Equal letters are copies of one shape, so long texts stay light. Bake turns them into solids for cutting. On a computer without the font you get plain built-in letters and a warning. For thin lines to engrave, use Label as lines.

| Input | Type | Default | Notes |
|---|---|---|---|
| `text` | text | `"Cricket"` | \n starts a new line. |
| `font` | text | `"Arial"` | Its name, such as Times New Roman. "built-in" gives plain round letters that look the same on every computer. |
| `style` | text | `"regular"` | One of regular, bold, italic, bold italic. |
| `height` | number | `200` | Height of the capitals, in mm. 1 to 100000. |
| `thickness` | number | `20` | In mm, along the normal of the plane. 0.01 to 100000. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | The text runs along its x and stands along its y. For a wall that you look at towards y, use the normal 0, -1, 0. |
| `align` | text | `"left"` | Where the plane is along each line. One of left, centred, right. |
| `level` | text | `"baseline"` | Where the plane is in height. baseline: under the first line. bottom: under the last. One of baseline, middle, top, bottom. |
| `letter_gap` | number | `0` | Extra space between letters, in mm. May be negative. -100000 to 100000. |
| `line_gap` | number | `1` | 1 is normal, 2 is twice as far. 0.1 to 100. |
| `detail` | int | `4` | Straight pieces for each bend of a letter. 1 to 16. |

Gives: `letters` list of geometry (One for each letter, without the spaces); `outlines` list of curve (All outlines and holes on the plane, for a cut file); `width` number (Of the longest line, in mm); `used` text

### `thicken` Thicken

Gives a surface or an open mesh a thickness, making it a closed solid. A closed mesh becomes hollow.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | mesh | **required** | Surface or mesh. |
| `thickness` | number | `20` |  |
| `side` | text | `"outside"` | outside goes the way the normals point. One of outside, both, inside. |

Gives: `mesh` mesh

### `torus` Torus

A ring lying on a plane.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `[0,0,0]` |  |
| `radius` | number | `100` | From the middle to the centre of the tube. |
| `tube_radius` | number | `25` |  |
| `segments` | int | `48` | Steps round the ring. 3 to 360. |
| `sides` | int | `16` | Steps round the tube. 3 to 180. |

Gives: `mesh` mesh

## Meshes

### `build_mesh` Build mesh

Build from vertices and one row of zero-based indices per face. List each corner once, counterclockwise as seen from outside.

| Input | Type | Default | Notes |
|---|---|---|---|
| `vertices` | list of point | **required** |  |
| `faces` | grid of int | **required** |  |

Gives: `mesh` mesh

### `delaunay` Delaunay mesh

Joins points into a net of well-shaped triangles, seen from above. Points keep their heights, so survey points become a terrain.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | list of point | **required** |  |
| `max_edge` | number | `0` | Leave out triangles with a longer side than this. 0 = keep all. At least 0. |

Gives: `mesh` mesh; `edges` list of curve (Every edge once)

### `dual_mesh` Swap faces and points

Puts a face round every point of a mesh, with its corners in the middle of the old faces: triangles become hexagons, and a geodesic sphere a football. Four-cornered faces stay four-cornered. The new faces are often a little bent: wire them into Make panels flat to cut them from sheet.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |

Gives: `mesh` mesh; `panels` list of curve (Outline of each new face)

### `join_meshes` Join meshes

Puts many meshes into one. Weld also joins the points that touch, so neighbouring panels become one skin. It does not cut or unite overlapping solids.

| Input | Type | Default | Notes |
|---|---|---|---|
| `meshes` | list of mesh | **required** |  |
| `weld` | bool | `false` |  |

Gives: `mesh` mesh

### `merge_flat_faces` Merge flat faces

Joins neighbouring faces that lie in one plane into single large faces, with holes where needed. Clears the triangles off the flat sides of a solid. Uneven sides need a larger tolerance; they come out truly flat.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |
| `tolerance` | number | `0.01` | How far points may lie from the common plane, in mm. Try 0.5 for scans and field solids. At least 0. |
| `angle` | number | `1` | How much the direction of the faces may differ, in degrees. 0 to 45. |

Gives: `mesh` mesh

### `mesh_distance` Distance over a mesh

How far every spot of a mesh is from the nearest of some points, measured along the surface as an ant would walk, and the shortest ways over the surface as curves. Exact on a flat mesh; over edges and bends the distances are usually within one percent, at most some five. The ways are straightened afterwards, so their lengths are better still. Wire At faces into Colour faces, or Rings into Pipe.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |
| `from` | list of point | **required** | The nearest spot on the mesh counts. |
| `to` | list of point | `[]` | One way for each of these points, to the nearest point of From. |
| `spacing` | number | `0` | Distance between the rings, in mm. 0 = no rings. At least 0. |

Gives: `at_faces` list of number (Distance at the middle of each face, in face order); `at_points` list of number (Distance at each point of the mesh, in the order of Points of Mesh edges); `rings` grid of curve (Lines at the same distance, a row for each distance); `ways` list of curve (The shortest way for each point of To, starting at From. Round a bump it may take the side that is a little longer); `lengths` list of number (Length of each way); `nearest` list of int (Which point of From each way starts at. 0 is the first); `largest` number (The largest distance on the mesh)

### `mesh_edges` Mesh edges

Every edge of a mesh once, as a line, and the outlines of its open borders.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |
| `min_angle` | number | `0` | Leave out edges flatter than this. 0 to 180. |

Gives: `lines` list of curve; `points` list of point (The corners of the mesh); `borders` list of curve

### `mesh_faces` Mesh faces

The outline, centre and normal of every face of a mesh, in face order.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |

Gives: `outlines` list of curve; `centres` list of point; `normals` list of vector; `areas` list of number

### `mesh_frame` Mesh to frame

Cuts an opening in every face and keeps the rims joined, as one frame. Give it a thickness for a closed solid, then use Subdivide mesh to melt it into a smooth organic lattice.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** | Any mesh, open or closed. |
| `amount` | list of number | `[0.3]` | Width of the rim. One value, or one for each face. At least 0. |
| `measure` | text | `"share"` | share = part of the way to the middle of the face, 0 to 1. distance = mm, the same all round. One of share, distance. |
| `thickness` | number | `0` | 0 gives a sheet with openings, more gives a closed solid. At least 0. |

Gives: `mesh` mesh; `openings` list of curve (Outline of each opening, for glass)

### `mesh_topology` Mesh topology

Zero-based indices. Returns outer face loops, edge endpoints, faces per edge, neighbours per face and boundary edge indices. Hole edges count too.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |

Gives: `vertices` list of point; `faces` grid of int; `edges` grid of int; `edge_faces` grid of int; `neighbours` grid of int; `boundary` list of int

### `remesh` Even out mesh

Covers the same shape with nearly equal triangles of the size you choose. Use it before Smooth mesh or panel patterns, or to repair long thin triangles.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |
| `edge` | number | `50` | Length of the triangle sides in mm. Half the length makes four times as many triangles. At least 0.0001. |
| `rounds` | int | `4` | More rounds give more even triangles and take longer. 0 to 20. |
| `keep_edges` | number | `40` | Edges sharper than this angle stay sharp. 180 = round everything but open borders. 0 to 180. |

Gives: `mesh` mesh

### `repair_mesh` Repair mesh

Makes a sound solid of a damaged mesh, such as an import: joins points, removes double faces and faces without area, closes cracks and holes, and turns all faces the right way. Report says what was done. A sound mesh stays as it is. Shapes that run through themselves are not taken apart.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |
| `tolerance` | number | `0.01` | Points closer together than this become one, in mm. Keep it well below the smallest detail. 0 to 1000. |
| `largest_hole` | number | `100` | Holes up to this size are filled, in mm from corner to corner. 0 fills none. The outer edge of a sheet is not a hole. At least 0. |

Gives: `mesh` mesh; `closed` bool (Is it a closed solid now?); `report` text (What was done, in words); `open_edges` list of curve (The outlines of what is still open)

### `simplify_mesh` Simplify mesh

The same shape with far fewer triangles. Flat areas go first, details last. Good for scans, field solids and downloaded models. A closed solid stays closed.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |
| `keep` | number | `0.3` | Share of the triangles to keep. 0.3 keeps 30 percent, 0 keeps as few as possible. 0 to 1. |
| `max_error` | number | `0` | Stop before the surface moves further than about this many mm. 0 = no limit. At least 0. |
| `keep_edges` | bool | `true` | Open borders and edges sharper than 40 degrees stay sharp and in place. |

Gives: `mesh` mesh

### `smooth_mesh` Smooth mesh

Evens out bumps by moving every point towards its neighbours.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |
| `rounds` | int | `5` | 0 to 200. |
| `strength` | number | `0.5` | 0 to 1. |
| `keep_size` | bool | `true` | Stops the shape from shrinking. |
| `keep_edges` | bool | `true` | Open edges stay where they are. |

Gives: `mesh` mesh

### `split_mesh` Split mesh into pieces

Divides the faces of a mesh over pieces that can each be made: at its sharp edges, into a number of patches of about equal size, by the way the faces look, or into pieces that are nearly flat. The faces stay as they are. Wire Pieces into Unfold with tabs, or Colour numbers into Colour by value.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |
| `by` | text | `"patches"` | patches: a number of compact pieces. crease: cut at edges sharper than Angle. direction: faces that look the same way. flatness: no face leans more than Angle from the direction of its piece. numbers: touching faces with the same number. One of patches, crease, direction, flatness, numbers. |
| `count` | int | `8` | For patches: how many. 1 to 1000. |
| `angle` | number | `30` | Degrees, for crease and flatness. 0 to 180. |
| `points` | list of point | `[]` | For patches: one starts near each of these points, instead of Patches. |
| `directions` | list of vector | `[[1,0,0],[-1,0,0],[0,1,0],[0,-1,0],[0,0,1],[0,0,-1]]` | For direction. Left out: the six sides of a box. |
| `numbers` | list of number | `[]` | For numbers: one for each face, in face order. For example distances from Distance over a mesh, rounded. |
| `smallest` | number | `0` | Pieces smaller than this share of an average piece join a neighbour. 0.2 clears away crumbs. 0 to 1. |
| `seed` | int | `1` | For patches: another division. |

Gives: `pieces` list of mesh (From the bottom up); `numbers` list of int (The piece of each face, from 1. For Colour faces); `borders` list of curve (Lines between the pieces); `planes` list of plane (On the middle of each piece, looking outwards. For Label as lines); `tints` list of int (A small number for each piece, from 0. Pieces that touch never have the same one)

### `subdivide` Subdivide mesh

Splits every face into smaller ones. catmull-clark and loop also round the shape; flat keeps it as it is.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |
| `levels` | int | `2` | Each level makes 4 times as many faces. 0 to 6. |
| `scheme` | text | `"catmull-clark"` | catmull-clark gives four-cornered faces, loop gives triangles. One of catmull-clark, loop, flat. |
| `crease` | number | `180` | Edges sharper than this angle stay sharp. 180 = round everything. 0 to 180. |

Gives: `mesh` mesh

## Fields

### `field_ball` Field ball

A ball to blend or cut with. Give several centres for several balls.

| Input | Type | Default | Notes |
|---|---|---|---|
| `centre` | point | `[0,0,0]` |  |
| `radius` | number | `100` |  |

Gives: `field` field

### `field_bar` Field bar

A round bar along a curve, with round ends. Cut with it to drill a hole or a channel.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** |  |
| `radius` | number | `30` |  |

Gives: `field` field

### `field_blend` Blend shapes

Joins shapes into one, with a smooth fillet where they meet. Takes solids, fields, curves and points.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shapes` | list of field | **required** |  |
| `blend` | number | `30` | Size of the fillet. 0 joins them with a sharp corner. At least 0. |

Gives: `field` field

### `field_box` Field box

A box to blend or cut with, centred on its plane. Its edges can be rounded.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `[0,0,0]` | The middle of the box, and which way it faces. |
| `size` | vector | `[200,200,200]` |  |
| `rounding` | number | `0` | Radius of the edges. At least 0. |

Gives: `field` field

### `field_common` Shared part

Keeps only what lies inside all the shapes.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shapes` | list of field | **required** |  |
| `blend` | number | `0` | Rounds the edges in between. At least 0. |

Gives: `field` field

### `field_cut` Cut shapes

Takes shapes away from another shape, with a smooth edge if wanted. This is how to cut one solid with another.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shape` | field | **required** | What is cut. |
| `tools` | list of field | **required** | What is taken away. |
| `blend` | number | `0` | Rounds the edge of the cut. At least 0. |

Gives: `field` field

### `field_cylinder` Field cylinder

A cylinder standing on a plane, to blend or to drill with. Give several planes or points for several holes.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `[0,0,0]` | The middle of its foot, and which way it stands. |
| `radius` | number | `50` |  |
| `height` | number | `100` |  |
| `rounding` | number | `0` | Radius of the two edges. At least 0. |

Gives: `field` field

### `field_fill` Fill with lattice

Fills a shape with a lattice, open or behind a closed skin. The walls can get thicker near something: a point, a curve or another shape.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shape` | field | **required** |  |
| `kind` | text | `"gyroid"` | One of gyroid, diamond, primitive, bars, crossed bars. |
| `cell` | number | `100` | Size of one repeat of the pattern. At least 0.01. |
| `wall` | number | `12` | Thickness of the walls or bars. At least 0.01. |
| `skin` | number | `0` | Thickness of a closed skin. 0 leaves the lattice open. At least 0. |
| `near` | list of field |  | Where the walls get their other thickness. |
| `wall_near` | number | `30` | Thickness there. At least 0.01. |
| `reach` | number | `300` | Distance over which the thickness changes. At least 0.01. |

Gives: `field` field

### `field_formula` Field from formula

The shape where a formula in x, y and z is below 0, kept to a box. x, y and z are millimetres from the middle of the box; angles are in degrees. Offsets and walls are only true to size if the formula gives a distance in millimetres.

| Input | Type | Default | Notes |
|---|---|---|---|
| `formula` | text | `"sqrt(x^2 + y^2 + z^2) - a + b * sin(x * 4) * sin(y * 4) * sin(z * 4)"` | May use x, y, z, a, b and c. |
| `a` | number | `90` |  |
| `b` | number | `8` |  |
| `c` | number | `0` |  |
| `centre` | point | `[0,0,0]` |  |
| `size` | vector | `[240,240,240]` | Size of the box. |

Gives: `field` field

### `field_lattice` Field lattice

A lattice without end. Join it to a shape with "Shared part", or use "Fill with lattice" to do both at once.

| Input | Type | Default | Notes |
|---|---|---|---|
| `kind` | text | `"gyroid"` | One of gyroid, diamond, primitive, bars, crossed bars. |
| `cell` | number | `100` | Size of one repeat of the pattern. At least 0.01. |
| `wall` | number | `12` | Thickness of the walls or bars. At least 0.01. |

Gives: `field` field

### `field_mesh` Field to solid

Turns a field into a real solid. Put this at the end, before the output. Edges and corners stay crisp. A higher resolution shows finer detail.

| Input | Type | Default | Notes |
|---|---|---|---|
| `field` | field | **required** |  |
| `resolution` | int | `40` | Steps along the longest side. Twice as many is eight times the work. 6 to 120. |
| `drop_crumbs` | bool | `false` | Leaves out tiny loose pieces, such as the cut ends of a lattice. |
| `merge_flat` | bool | `false` | Turns each flat side into one face instead of many small ones. Leave it off when more mesh nodes follow. |
| `edges` | number | `60` | Draws lines on edges that turn more than this many degrees. 180 draws none, good for wraps and blends. 0 to 180. |

Gives: `mesh` mesh; `step` number (Size of one step in mm)

### `field_morph` Morph

A shape part of the way from one shape to another.

| Input | Type | Default | Notes |
|---|---|---|---|
| `a` | field | **required** | The shape at 0. |
| `b` | field | **required** | The shape at 1. |
| `amount` | number | `0.5` | 0 to 1. |

Gives: `field` field

### `field_offset` Grow or shrink

Moves the skin of a shape outwards, or inwards when negative. Growing rounds the corners. An open sheet, a curve or a point gets a body this way.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shape` | field | **required** |  |
| `by` | number | `20` |  |

Gives: `field` field

### `field_shell` Hollow out

Leaves only a wall of even thickness along the skin of a shape.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shape` | field | **required** |  |
| `thickness` | number | `10` | At least 0.01. |
| `side` | text | `"inside"` | Which side of the skin the wall is on. One of inside, both, outside. |

Gives: `field` field

### `field_smooth` Smooth shape

Melts away bumps, dents and sharp edges smaller than the given size, and leaves the big shape as it is. Good after wrapping rough meshes. Thin parts get thinner.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shape` | field | **required** |  |
| `size` | number | `20` | About the size of what disappears, in mm. At least 0. |

Gives: `field` field

### `field_wrap` Wrap

A tight skin around one or many shapes. It bridges gaps, holes and hollows up to the given width, and rounds inner corners.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shapes` | list of field | **required** | Solids, curves, points or fields. For things in your model use From the model. |
| `gap` | number | `100` | Gaps up to this wide are closed. At least 0.01. |
| `distance` | number | `0` | Keeps the skin this far off the shapes. At least 0. |

Gives: `field` field


## Transform

### `align` Align

Lines objects up by the sides or the middle of the box round each of them: with each other, with another shape or with a point. Every object only moves, and copies stay light copies. A list of lists is lined up row by row.

| Input | Type | Default | Notes |
|---|---|---|---|
| `objects` | list of geometry | **required** |  |
| `x` | text | `"left"` | keep: do not move in this direction. One of keep, left, centre, right. |
| `y` | text | `"keep"` | One of keep, front, centre, back. |
| `z` | text | `"keep"` | One of keep, bottom, centre, top. |
| `to` | list of geometry | `[]` | A point, or shapes that count together: left goes to their left side, top to their top. Leave out to use the box round all the objects. |

Gives: `objects` list of geometry (In the order they came); `transforms` list of transform (The move of each object, for Apply transform)

### `apply_transform` Apply transform

Does to other geometry what was done elsewhere. Wire in the transforms of Lay out on sheets, Align, Distribute or Fit to size, and the geometry follows. One transform works on many shapes, two lists go item by item, and one solid with many transforms becomes light copies.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | any nesting of geometry | **required** |  |
| `transform` | any nesting of transform | **required** | A plane counts as the move from the ground to that plane, a light copy as the move from its shape to where it stands, and a vector as a plain move. |
| `inverse` | bool | `false` | The other way: takes things back to where they were. |

Gives: `geometry` geometry

### `array_along_curve` Copies along a curve

Repeats geometry at even distances along a curve. Draw it at the origin. "standing" keeps it upright with its x along the curve (posts, people); "along" turns its z along the curve without twisting (rings, beads); "none" only moves it.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** |  |
| `curve` | curve | **required** |  |
| `count` | int | `10` | Number of gaps: an open curve gives count + 1 copies, a closed one count. 1 to 100000. |
| `align` | text | `"standing"` | One of standing, along, none. |

Gives: `geometry` list of geometry

### `array_grid` Copies in a grid

Repeats geometry in rows, columns and layers: along x first, then y, then z.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** |  |
| `nx` | int | `3` | 0 to 10000. |
| `ny` | int | `3` | 0 to 10000. |
| `nz` | int | `1` | 0 to 10000. |
| `sx` | number | `100` | Distance between copies along x. |
| `sy` | number | `100` |  |
| `sz` | number | `100` |  |

Gives: `geometry` list of geometry

### `array_linear` Copies in a line

Repeats geometry, each copy moved on by the same vector. The original counts as the first. Solids become light copies; curves and points stay curves and points.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** |  |
| `by` | vector | `[100,0,0]` | From one copy to the next. |
| `count` | int | `5` | 0 to 100000. |

Gives: `geometry` list of geometry

### `array_polar` Copies in a circle

Repeats geometry around an axis. A full 360 spreads the copies evenly; for a smaller angle the last copy sits at the end of it. Rise lifts each copy, for spiral stairs.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** |  |
| `count` | int | `6` | 0 to 100000. |
| `angle` | number | `360` | Total angle in degrees. |
| `axis` | vector | `[0,0,1]` |  |
| `centre` | point | `[0,0,0]` |  |
| `rise` | number | `0` | Height from one copy to the next, along the axis. |

Gives: `geometry` list of geometry

### `bake` Make unique

Turns light copies into separate real meshes and curves, so each can be cut or changed on its own. Heavy for large numbers.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | list of geometry | **required** |  |

Gives: `geometry` list of geometry

### `bend` Bend

Bends geometry that stands on a plane over towards the plane's x axis, into part of a circle. Its length along the middle stays the same. Long shapes are divided first, so a plain box works too.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | any nesting of geometry | **required** |  |
| `angle` | number | `45` | How far the top leans over, in degrees. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `height` | number | `0` | 0 uses the height of the geometry. At least 0. |
| `divide` | int | `24` | Pieces that long shapes without enough points are divided into, over the height. 0 only moves the points they have. 0 to 200. |

Gives: `geometry` geometry

### `bend_along_curve` Bend along curve

Makes geometry that stands on a plane follow a curve instead of going straight up. Sharp corners become clean mitres. Long shapes are divided first, so a plain box works too.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | any nesting of geometry | **required** |  |
| `curve` | curve | **required** |  |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `stretch` | bool | `true` | Fit the height of the geometry to the whole curve. Off keeps its size. |
| `divide` | int | `24` | Pieces that long shapes without enough points are divided into, over the height. 0 only moves the points they have. 0 to 200. |

Gives: `geometry` geometry

### `copy_along` Copy Along

SketchUp's own Copy Along: copies along a path by number, by distance or with a gap between them, over the whole path, on every side or only at the corners. Draw the shape at the origin with its x along the path.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | any nesting of geometry | **required** |  |
| `path` | curve | **required** |  |
| `where` | text | `"whole path"` | every side starts again at each corner. One of whole path, every side, corners. |
| `by` | text | `"number"` | distance: from one copy to the next. gap: the space left between two copies. One of number, distance, gap. |
| `count` | int | `5` | 1 to 10000. |
| `distance` | number | `500` | mm. The distance or the gap. At least 0. |
| `exact` | bool | `false` | Off: the distance is stretched a little, so that the last copy ends up at the end. |
| `turn` | text | `"road"` | road: turns and climbs with the path. turn: stays upright, as on stairs. keep: does not turn. One of road, turn, keep. |
| `start` | number | `0` | mm of the path without copies. At least 0. |
| `end` | number | `0` | At least 0. |

Gives: `copies` list of geometry; `planes` list of plane (Where each copy is); `count` int

### `displace` Displace

Pushes every point of the geometry about with smooth noise, for rock, water and hand-made looks. With a direction the points only move along it. Long shapes are divided first, so a plain box works too.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | any nesting of geometry | **required** |  |
| `amount` | number | `50` | Largest movement in mm. |
| `scale` | number | `500` | Size of the bumps in mm. |
| `direction` | vector |  |  |
| `octaves` | int | `2` | Layers of finer detail. 1 to 8. |
| `seed` | int | `1` |  |
| `divide` | int | `24` | Pieces that shapes with few points, such as a box, are divided into over their longest side, but not finer than the bumps need. 0 only moves the points they have. 0 to 200. |

Gives: `geometry` geometry

### `distribute` Distribute

Puts objects of different sizes one after the other with equal gaps between them. The gap is fixed, or made to fill a length with the first and last object touching the ends. Objects only move along the direction; Align lines up the rest.

| Input | Type | Default | Notes |
|---|---|---|---|
| `objects` | list of geometry | **required** |  |
| `direction` | vector | `[1,0,0]` | Sizes are measured along it. [0, 0, 1] stacks upwards. |
| `spacing` | text | `"fixed gap"` | One of fixed gap, fill length. |
| `gap` | number | `100` | mm between one object and the next, for fixed gap. Negative lets them overlap. |
| `length` | number | `0` | mm from the start of the first to the end of the last, for fill length. 0 keeps the length they take now. At least 0. |
| `order` | text | `"as in the list"` | by position: in the order in which they stand along the direction. One of as in the list, by position. |
| `start` | point |  | The first object begins level with this point. Leave out to begin where the objects begin now. |

Gives: `objects` list of geometry (In the order of the list); `gap` number (Space between two objects); `length` number (Of the whole row); `transforms` list of transform (The move of each object, for Apply transform)

### `drop_onto` Drop onto

Moves points and curves along a direction until they land on a mesh, solid or surface. Curves are divided finely so that they follow it. Other shapes move as a whole until the middle of their underside lands. What misses leaves a gap.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | any nesting of geometry | **required** | Points, curves, or whole shapes. |
| `onto` | geometry | **required** | Mesh, solid or surface to land on. |
| `direction` | vector | `[0,0,-1]` |  |
| `way` | text | `"direction"` | either way also looks backwards; nearest ignores the direction and goes to the closest place. One of direction, either way, nearest. |
| `step` | number | `0` | Distance between the points of a dropped curve. 0 chooses from the target. At least 0. |

Gives: `geometry` geometry (In the same order. A curve that lands only in parts gives a list of its pieces); `hit` bool (Whether it landed. For a curve: whether all of it landed); `planes` plane (Plane where each point or shape landed, z looking back. For a curve, one at each of its points)

### `fit_to_size` Fit to size

Makes a shape exactly so wide, deep and high, measured by the box round it. It can stretch, or keep its proportions. Every shape in a list is fitted by itself. Copies stay light copies.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** |  |
| `width` | number | `1000` | Along x, in mm. 0 does not ask for a width. At least 0. |
| `depth` | number | `0` | Along y. 0 does not ask for a depth. At least 0. |
| `height` | number | `0` | Along z. 0 does not ask for a height. At least 0. |
| `proportions` | text | `"stretch"` | stretch: each size by itself. fit inside: keep the proportions, as large as fits in the sizes. fill: keep them, as small as covers the sizes. One of stretch, fit inside, fill. |
| `x` | text | `"centre"` | The side that stays in place. One of left, centre, right. |
| `y` | text | `"centre"` | One of front, centre, back. |
| `z` | text | `"bottom"` | One of bottom, centre, top. |

Gives: `geometry` geometry; `transform` transform (The change of size, for Apply transform)

### `jitter` Jitter

Moves every item a random distance up to Amount, and can turn and resize it at random about its own middle. Whole items move, their shape stays. The same seed gives the same result.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | any nesting of geometry | **required** |  |
| `amount` | number | `10` | Largest movement in mm. At least 0. |
| `direction` | text | `"any"` | flat stays level, up only changes the height. One of any, flat, up. |
| `turn` | number | `0` | Largest turn about the vertical, either way, in degrees. At least 0. |
| `resize` | number | `0` | 0.2 gives sizes from 80% to 120%. 0 to 0.95. |
| `seed` | int | `1` |  |

Gives: `geometry` geometry

### `mirror` Mirror

Mirrors geometry in a plane. The default plane stands upright and swaps left and right (x). Both has the original and its mirror image.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** |  |
| `plane` | plane | `{"origin":[0,0,0],"normal":[1,0,0]}` |  |

Gives: `geometry` geometry; `both` list of geometry

### `move` Move

Moves geometry by a vector.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** |  |
| `by` | vector | `[0,0,0]` |  |

Gives: `geometry` geometry

### `orient` Orient

Moves and turns geometry from one plane to another. For many copies of one thing use Place copies, which is far lighter.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** |  |
| `from` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `to` | plane | **required** |  |

Gives: `geometry` geometry

### `place` Place copies

Puts a light copy of a shape on every plane. This is the way to make hundreds or thousands of the same thing: they all share one component. Draw the shape at the origin, lying on the ground: its z will point along the normal of each plane. Everything connected to Shape is kept together as one shape. Points may be used instead of planes. Scale, Turn and Colours take one value, or one for each plane. Gives one copy for each plane, in order.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shape` | any nesting of geometry | **required** |  |
| `planes` | list of plane | **required** |  |
| `scale` | list of any | `[1]` | A number, or a vector to scale x, y and z differently. |
| `turn` | list of number | `[0]` | Degrees about the normal of the plane. |
| `colours` | list of color | `[]` |  |
| `from` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | The plane the shape was drawn on. |

Gives: `copies` list of geometry

### `place_choice` Place a choice of shapes

Like Place copies, with several shapes to choose from: Index says for each plane which of the Shapes goes there (0 is the first, and it starts again after the last). A few variants placed a thousand times stay light.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shapes` | any nesting of geometry | **required** | A list of shapes. An inner list counts as one shape. |
| `index` | list of int | `[0]` |  |
| `planes` | list of plane | **required** |  |
| `scale` | list of any | `[1]` | A number, or a vector to scale x, y and z differently. |
| `turn` | list of number | `[0]` | Degrees about the normal of the plane. |
| `colours` | list of color | `[]` |  |
| `from` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | The plane the shapes were drawn on. |

Gives: `copies` list of geometry

### `ready_reshape` Reshape

Bends geometry in a way you choose by its picture: twist, lean, belly, waist, arch, waves, swirl, towards a ball, roll up and more. Everything connected is bent together. Flat faces are divided first, so a plain box works too.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | any nesting of geometry | **required** |  |
| `how` | text | `"twist"` | One of the list below. Typed in, not wired. |
| `a` | number |  | Heights and distances are compared with the shape: 1 is half its width. |
| `b` | number |  | Heights and distances are compared with the shape: 1 is half its width. |
| `c` | number |  | Heights and distances are compared with the shape: 1 is half its width. |
| `divide` | int | `16` | Pieces over the length of the shape, so that it can bend. 0 leaves the points as they are. 0 to 200. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | Its normal is the way up. |

| How | What it does | Inputs |
|---|---|---|
| twist | Turns more and more towards the top | `a` Turn at the top (°) = 90 |
| lean | The top slides sideways, the bottom stays | `a` How far = 0.6 |
| bow | The middle bends out sideways | `a` How far = 0.5 |
| snake | Swings from side to side | `a` Swings = 1, `b` How far = 0.3 |
| corkscrew | Winds round an upright line | `a` Turns = 1, `b` How far = 0.4 |
| swirl | Turns most in the middle, like stirred coffee | `a` Turn in the middle (°) = 120 |
| taper | Narrower or wider at the top | `a` Size at the top = 0.4 |
| belly | Swells in the middle | `a` How much = 0.5 |
| waist | Narrow in the middle | `a` How much = 0.5 |
| flared top | Opens like a flower | `a` How much = 1 |
| ribs | Wider and narrower again and again | `a` Ribs = 4, `b` Depth = 0.15 |
| steps | Narrower floor by floor | `a` Steps = 4, `b` Size at the top = 0.4 |
| arch | The middle rises in one direction | `a` Height = 0.5 |
| hill | The middle rises all round | `a` Height = 0.6 |
| bowl | The edges rise | `a` Height = 0.4 |
| saddle | Two corners rise, two sink | `a` Height = 0.5 |
| waves | Waves in one direction | `a` Waves = 2, `b` Height = 0.2 |
| egg box | Waves in both directions | `a` Waves = 2, `b` Height = 0.2 |
| ripples | Rings from the middle | `a` Rings = 3, `b` Height = 0.2 |
| towards a ball | At 1 it is a ball | `a` How much = 0.6 |
| roll up | Rolls a flat shape into a tube | `a` Angle (°) = 270 |
| fan | Bends the shape into part of a ring | `a` Angle (°) = 120 |
| rough | Uneven, like stone | `a` How much = 0.2, `b` Size of the bumps = 0.6, `c` Seed = 1 |

Gives: `geometry` geometry

### `rotate` Rotate

Turns geometry about an axis through a centre. Positive angles are anticlockwise when the axis points at you.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** |  |
| `angle` | number | `90` | Degrees. |
| `axis` | vector | `[0,0,1]` |  |
| `centre` | point | `[0,0,0]` |  |

Gives: `geometry` geometry

### `scale` Scale

Makes geometry larger or smaller about a centre. Factor works in all directions; x, y and z stretch it further in one direction.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** |  |
| `factor` | number | `1` |  |
| `x` | number | `1` |  |
| `y` | number | `1` |  |
| `z` | number | `1` |  |
| `centre` | point | `[0,0,0]` |  |

Gives: `geometry` geometry

### `skew` Skew

Slants geometry, like pushing a pile of paper over: everything slides sideways, further the higher it is above the plane. What lies on the plane stays where it is, and heights stay the same. Copies stay light copies.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** |  |
| `angle` | number | `20` | How far upright lines lean over, in degrees. -89 to 89. |
| `direction` | vector |  | Which way it leans. Leave out for the x direction of the plane. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | What lies on it stays put. |
| `distance` | number |  | Instead of the angle: how many mm it slides at Height. |
| `height` | number | `1000` | Height above the plane where Distance is reached. |

Gives: `geometry` geometry

### `snap_geometry` Snap geometry

Move a whole object by its anchor to the nearest target point, or to a grid if no targets are given. Defaults to the centre of its bounds.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** |  |
| `anchor` | point |  |  |
| `targets` | list of point | `[]` |  |
| `step` | number | `100` | At least 0.0001. |
| `limit` | number | `0` | 0 for no limit. At least 0. |

Gives: `geometry` geometry; `move` vector; `snapped` bool

### `taper` Taper

Makes geometry narrower or wider with height, from Bottom to Top. Bulge swells the middle, or pinches it when negative. Long shapes are divided first, so a plain box works too.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | any nesting of geometry | **required** |  |
| `bottom` | number | `1` |  |
| `top` | number | `0.5` |  |
| `bulge` | number | `0` |  |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | Its normal is the axis. |
| `height` | number | `0` | 0 uses the height of the geometry. At least 0. |
| `divide` | int | `24` | Pieces that long shapes without enough points are divided into, over the height. 0 only moves the points they have. 0 to 200. |

Gives: `geometry` geometry

### `twist` Twist

Turns geometry more and more with height. Everything connected is twisted together about the plane's normal. Long shapes are divided first, so a plain box works too.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | any nesting of geometry | **required** |  |
| `angle` | number | `90` | Turn at the top, in degrees. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | Its normal is the axis. |
| `height` | number | `0` | Height for the full angle, from the plane. 0 uses the height of the geometry. At least 0. |
| `divide` | int | `24` | Pieces that long shapes without enough points are divided into, over the height. 0 only moves the points they have. 0 to 200. |

Gives: `geometry` geometry

## Patterns

### `brick_pattern` Brick pattern

Rows of bricks on a plane, each row shifted along. Gives outlines, and planes for placing a brick at each spot. Row by row, left to right.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `[0,0,0]` | x runs along the rows, y from row to row. Stand it up for a wall. |
| `width` | number | `2000` | Overall size along the rows. At least 0.001. |
| `rows` | int | `10` | 1 to 2000. |
| `length` | number | `215` | Brick length. At least 0.001. |
| `height` | number | `65` | Brick height. At least 0.001. |
| `joint` | number | `10` | At least 0. |
| `shift` | number | `0.5` | How far every other row moves, as a part of a brick. 0 to 1. |
| `ends` | text | `"cut"` | cut = trimmed to the width; whole = full bricks only, stepping in at the ends. One of cut, whole. |

Gives: `cells` list of curve; `planes` list of plane (At the middle of each brick); `lengths` list of number (Length of each brick, as cut); `rows` list of int (Row number of each brick, from 0)

### `diagrid` Diagrid

Crossing diagonal lines over a surface, meeting at shared points. Feed the lines to Struts.

| Input | Type | Default | Notes |
|---|---|---|---|
| `surface` | surface | **required** |  |
| `u` | int | `10` | Diamonds along u. 1 to 300. |
| `v` | int | `10` | Rows of points, less one. 1 to 600. |

Gives: `lines` list of curve (The diagonals, row by row); `rings` list of curve (Straight lines along u joining the points of every row); `borders` list of curve (Lines along the open side edges); `points` list of point

### `hex_grid` Hexagon grid

A honeycomb of hexagons on a plane, row by row, starting at the corner.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `[0,0,0]` |  |
| `columns` | int | `8` | 1 to 500. |
| `rows` | int | `8` | 1 to 500. |
| `size` | number | `100` | Width across the flat sides. At least 0.001. |
| `gap` | number | `0` | Joint between hexagons. At least 0. |

Gives: `cells` list of curve; `centres` list of point

### `line_rules` Line from rules

One long line that fills an area by repeating a simple rule: Hilbert, Gosper, dragon, snowflake and others, or a rule of your own. Round its corners with Fillet curve, give it body with Pipe, or cut it out with Offset.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | Lower left corner of the drawing. |
| `kind` | text | `"hilbert"` | One of hilbert, hilbert loop, peano, gosper, dragon, triangle, snowflake, island, plant, own rules. |
| `steps` | int | `4` | How often the rule is repeated. Every step makes the line several times longer. 0 to 20. |
| `size` | number | `1000` | Largest side of the whole drawing. At least 0.001. |
| `start` | text | `"F+F+F+F"` | For own rules: the text to begin with. F and G draw a line, f moves without drawing, + and - turn, \| turns round, [ ] make a branch. |
| `rules` | text | `"F=F+F-F-FF+F+F-F"` | For own rules: what each letter is replaced with. Several rules go with commas between them: X=F+Y, Y=F-X. |
| `angle` | number | `90` | For own rules: degrees for each + or -. 0.01 to 180. |

Gives: `curves` list of curve (One line, or one for each branch); `step` number (Length of one letter F. A third of it is a good radius for Fillet curve); `length` number (Length of all lines together)

### `maze` Maze

A maze in which every place can be reached. Made of squares, or of any cells that touch: from Tiling, Voronoi, Hexagon grid without a gap or Random subdivision. Wire Outlines and Holes into Slab for walls, or for a plate with the way cut out.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | Lower left corner, for a maze of squares. |
| `columns` | int | `12` | 1 to 100. |
| `rows` | int | `8` | 1 to 100. |
| `size` | number | `1000` | Side of a square. At least 0.001. |
| `cells` | list of curve | `[]` | Flat closed curves that touch, instead of the squares. |
| `width` | number | `100` | At least 0.001. |
| `winding` | number | `0.9` | 1: long winding ways. 0: many short dead ends. 0 to 1. |
| `extra` | number | `0` | Share of the other walls that is opened too, so that there are several ways round. 0: exactly one way. 0 to 1. |
| `gates` | bool | `true` | An entrance and an exit, as far apart as they can be. |
| `seed` | int | `1` |  |

Gives: `outlines` list of curve (Outside of the walls); `holes` grid of curve (A row for each outline. A row may be empty); `walls` list of curve (Middle lines of the walls); `way` curve (The way from the entrance to the exit. Nothing without gates)

### `offset_cells` Inset cells

Shrinks closed curves and rounds their corners. Turns Voronoi cells or panels into soft openings for a screen.

| Input | Type | Default | Notes |
|---|---|---|---|
| `cell` | curve | **required** | Closed curve. |
| `inset` | number | `10` | How far every side moves inwards. |
| `roundness` | number | `0.6` | 0 = sharp corners, 1 = as soft as possible. 0 to 1. |
| `scale` | number | `1` | Also shrink towards the middle. 0.01 to 1. |
| `detail` | int | `5` | Points per rounded corner. 1 to 24. |

Gives: `cell` curve (Nothing when a cell is too small to survive)

### `perforate` Plate with holes

One flat solid plate with every hole cut through it. Holes that touch the edge or each other are left out.

| Input | Type | Default | Notes |
|---|---|---|---|
| `boundary` | curve | **required** | Flat closed curve. |
| `holes` | list of curve | `[]` |  |
| `thickness` | number | `20` | At least 0.001. |
| `centred` | bool | `false` | On: half the thickness on each side of the outline. |

Gives: `mesh` mesh; `kept` int (Number of holes that were cut)

### `picture` Picture

A photo, drawing or logo from your computer. Press "Choose picture", or drop a file on the canvas. A small copy is kept in the recipe, so the file itself is not needed later. Read it with Picture at points, Picture relief or Trace picture.

| Input | Type | Default | Notes |
|---|---|---|---|
| `image` | text |  | A small copy, kept in this recipe. Typed in, not wired. |
| `full` | bool | `true` | Stretches the picture so it runs from black to white. |
| `invert` | bool | `false` | Turns dark into light. |
| `soften` | number | `0` | Blur, in percent of the size. A little gives calmer patterns. 0 to 20. |

Gives: `picture` any; `ratio` number (Width divided by height)

### `picture_at` Picture at points

How light the picture is at every point, and its colour there. Use the darkness to size holes, dots or bricks. The picture is laid over all points together; on a curved wall, connect u and v instead.

| Input | Type | Default | Notes |
|---|---|---|---|
| `picture` | any | **required** |  |
| `points` | any nesting of point | `[]` | For example the centres of a grid. |
| `fit` | text | `"fill"` | Fill crops the picture, whole shows all of it, stretch bends it to fit. One of fill, whole, stretch. |
| `facing` | text | `"auto"` | The side you look at it from. One of auto, top, front, side. |
| `u` | any nesting of number | `[]` | Instead of points: 0 left to 1 right. |
| `v` | any nesting of number | `[]` | Instead of points: 0 bottom to 1 top. |
| `colours` | int | `12` | At most this many different colours. 0 for no limit. 0 to 200. |

Gives: `darkness` any nesting of number (0 where the picture is white, 1 where it is black); `brightness` any nesting of number (1 where the picture is white, 0 where it is black); `colour` any nesting of color; `inside` any nesting of bool (Whether the picture reaches this point)

### `picture_relief` Picture relief

A solid panel whose front rises with the picture, for carving, 3D printing or ground from a height map. It lies flat with the picture on top.

| Input | Type | Default | Notes |
|---|---|---|---|
| `picture` | any | **required** |  |
| `width` | number | `600` | At least 0.001. |
| `height` | number | `20` | From the lowest to the highest spot. |
| `base` | number | `5` | Thickness of the panel below the lowest spot. At least 0.001. |
| `high` | text | `"light"` | Which parts stand out. One of light, dark. |
| `detail` | int | `120` | Steps across the width. More gives a finer surface, but takes longer. 2 to 400. |

Gives: `mesh` mesh; `size` vector (Width, depth and total height)

### `recursive_subdivision` Random subdivision

Splits an outline in two again and again, at slightly random places, like a Mondrian painting or a stone floor.

| Input | Type | Default | Notes |
|---|---|---|---|
| `boundary` | curve | **required** | Flat closed curve. |
| `levels` | int | `5` | Rounds of splitting: 5 gives up to 32 cells. 0 to 12. |
| `randomness` | number | `0.4` | 0 = always in the middle. 0 to 1. |
| `stop` | number | `0.1` | Chance that a cell stops early, leaving some large ones. 0 to 1. |
| `min_size` | number | `0` | Do not split sides shorter than twice this. At least 0. |
| `gap` | number | `0` | Joint between cells. At least 0. |
| `angle` | number | `0` | How far the cuts may lean, in degrees. 0 to 45. |
| `seed` | int | `1` |  |

Gives: `cells` list of curve; `levels` list of int (How often each cell was split)

### `space_frame` Space frame

A two-layer truss over a surface: a grid on it, a second grid between and below, and webs joining them. Feed the lines to Struts.

| Input | Type | Default | Notes |
|---|---|---|---|
| `surface` | surface | **required** |  |
| `u` | int | `8` | 1 to 200. |
| `v` | int | `8` | 1 to 200. |
| `depth` | number | `300` | Distance between the layers. Positive goes against the normals. |

Gives: `top` list of curve; `bottom` list of curve; `webs` list of curve; `points` list of point (Every joint, top layer first)

### `star_pattern` Star pattern

Islamic star patterns: from the middle of every side of a tile two lines run inwards at an angle and meet the lines of the sides beside it. Works on any tiles that meet side to side: from Tiling, Hexagon grid without a gap, or Voronoi. Wire Openings into Plate with holes for a screen, or Lines into Pipe.

| Input | Type | Default | Notes |
|---|---|---|---|
| `tiles` | list of curve | **required** | Flat closed curves. In Tiling set Edges to over, and give the edge of the screen as Border here. |
| `angle` | number | `60` | Degrees between the lines and the side of the tile. Small gives blunt stars, large gives sharp ones. 1 to 89. |
| `reach` | int | `1` | 1: a line stops at the line of the next side. 2 or more: it goes on to later ones, for richer stars in tiles with many sides. 1 to 4. |
| `width` | number | `0` | Width of the material left between the openings. At least 0. |
| `border` | curve |  | Openings and lines are cut off at this flat closed curve. |

Gives: `openings` list of curve (The areas between the lines, made smaller by half the strip width on every side); `stars` list of int (For each opening the number of sides of the tile it is the star of, or 0 for the shapes between the stars); `lines` list of curve (The middle lines, joined where they run on into the next tile)

### `tiling` Tiling

Covers an area with tiles that meet side to side: regular tiles in eleven arrangements, or a Penrose pattern, which never repeats and has a five-pointed star in the middle. Wire Tiles into Star pattern, Inset cells (for joints) or Maze.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | The lower left corner of the area. |
| `kind` | text | `"octagons and squares"` | One of squares, triangles, hexagons, octagons and squares, dodecagons and triangles, dodecagons, hexagons and squares, hexagons, squares and triangles, hexagons and triangles, squares and triangles, rows of squares and triangles, hexagons in triangles, penrose rhombs, penrose kites and darts. |
| `size` | number | `200` | Length of every side. Of kites and darts: the long sides. At least 0.001. |
| `width` | number | `2000` | At least 0.001. |
| `depth` | number | `1500` | At least 0.001. |
| `area` | curve |  | A flat closed curve to fill, instead of Width, Depth and Plane. |
| `edges` | text | `"cut"` | cut: tiles are cut off at the edge. whole: only tiles that fit. over: every tile that touches the area. repeat: tiles whose middle lies in the area, so that with Fit the left side fits on to the right side. One of cut, whole, over, repeat. |
| `fit` | bool | `false` | Changes the side length a little, so that the pattern repeats a whole number of times over the width. For a pattern that goes round. Penrose patterns do not repeat. |

Gives: `tiles` list of curve; `kinds` list of int (Sort of each tile: 0 for the smallest, then 1, 2. For Sort into bins or colours); `planes` list of plane (In the middle of each whole tile, x towards a corner. Tiles of one kind are equal, so one shape can be placed on them); `side` number (Side length after Fit); `repeat_x` number (Distance after which the pattern repeats along x. Nothing for Penrose patterns); `repeat_y` number

### `trace_picture` Trace picture

Closed outlines round the dark parts of a picture, such as a logo or a silhouette, and a flat plate of the same shape. It lies on the ground.

| Input | Type | Default | Notes |
|---|---|---|---|
| `picture` | any | **required** |  |
| `width` | number | `1000` | Width of the whole picture. At least 0.001. |
| `level` | number | `0.5` | How dark counts as dark. Higher takes in lighter parts too. 0.01 to 0.99. |
| `parts` | text | `"dark"` | Which parts to follow. One of dark, light. |
| `smallest` | number | `0.05` | Leaves out specks smaller than this, in percent of the picture. 0 to 50. |
| `accuracy` | number | `0.3` | How far an outline may stray, in pixels. More gives fewer points. 0 to 10. |
| `thickness` | number | `10` | At least 0.001. |

Gives: `outlines` list of curve (Outer edges); `holes` list of curve; `plates` list of mesh (One solid for each outer edge, with its holes cut out)

### `truchet` Truchet tiles

Square tiles turned at random, so their lines link up into flowing loops, a maze, or scattered triangles.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `[0,0,0]` |  |
| `columns` | int | `10` | 1 to 150. |
| `rows` | int | `10` | 1 to 150. |
| `size` | number | `100` | Tile size. At least 0.001. |
| `kind` | text | `"arcs"` | One of arcs, diagonals, triangles. |
| `seed` | int | `1` |  |
| `bias` | number | `0.5` | Chance of one direction over the other. 0 to 1. |
| `join` | bool | `true` | Join lines that meet into long curves. |
| `detail` | int | `6` | Steps per arc. 1 to 32. |

Gives: `curves` list of curve (Triangles come out closed, one per tile)

### `voronoi` Voronoi

Divides a flat outline into one cell per point: the area closer to that point than to any other. Cells come out in the same order as the points. The outline may be hollow or curved.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | list of point | **required** |  |
| `boundary` | curve | **required** | Flat closed curve. Points are dropped square onto its plane. |

Gives: `cells` list of curve (One closed curve per point. Nothing for a repeated point, or one too far outside); `extras` list of curve (Pieces that a hollow outline cuts off from their point)

### `voronoi_3d` Voronoi in space

Divides a solid into one cell per point: the space closer to that point than to any other. Cells come out as closed solids, in the same order as the points. The solid may be hollow or curved. Wire Edges into Struts for an open foam.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | list of point | **required** |  |
| `solid` | mesh |  | One closed solid that does not cross itself. Leave out for a box round the points. |
| `gap` | number | `0` | Room between neighbouring cells. The outside stays where it is. At least 0. |

Gives: `cells` list of mesh (One solid per point. Nothing for a repeated point, one too far outside, or a cell the gap swallows); `extras` list of mesh (Pieces that a hollow solid cuts off from their point); `edges` list of curve (The lines where walls meet each other or the outside, and the sharp edges of the solid. Each once, without the gap); `walls` list of curve (Outline of each wall between two cells, once, without the gap)

### `voronoi_relax` Even out points

Moves points apart so their Voronoi cells become even in size and shape. Same number and order of points.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | list of point | **required** |  |
| `boundary` | curve | **required** | Flat closed curve. |
| `steps` | int | `5` | More steps give a more even spread. 0 to 100. |
| `strength` | number | `1` | 0 to 1.8. |

Gives: `points` list of point

### `weave_surface` Woven strips

Strips running both ways over a surface, passing over and under each other. Every strip is a solid.

| Input | Type | Default | Notes |
|---|---|---|---|
| `surface` | surface | **required** |  |
| `u` | int | `12` | Crossings along u (strips running along v). 2 to 200. |
| `v` | int | `12` | Crossings along v (strips running along u). 2 to 200. |
| `width` | number | `0.7` | Strip width, as a part of the spacing. 0.02 to 1. |
| `thickness` | number | `6` | At least 0.001. |
| `lift` | number | `0` | How far strips swing out from the surface. 0 = just enough to clear each other. At least 0. |
| `detail` | int | `6` | Steps per crossing. 2 to 24. |

Gives: `strips_u` list of mesh (Strips running along u, in v order); `strips_v` list of mesh (Strips running along v, in u order)


## Growth

### `assemble` Assemble

Snaps many copies of a few parts together at their connections, without letting them run into each other. The first part goes on the start plane, and each new one is joined to a free connection. Make the parts with Part to assemble. The same seed gives the same result.

| Input | Type | Default | Notes |
|---|---|---|---|
| `parts` | list of any | **required** | From Part to assemble. The first one is where it starts. |
| `count` | int | `200` | 1 to 5000. |
| `rules` | text |  | Which kinds go together, such as "A_B, B_A": A_B joins the B of a new part to a free A. With the name of the part: beam.A_node.B. Leave empty to allow everything. |
| `grow` | text | `"random"` | random: anywhere. compact: close to the start. direction: as far that way as it can. guide: close to the guide. One of random, compact, direction, guide. |
| `direction` | vector | `[0,0,1]` | For grow = direction. |
| `guide` | list of geometry | `[]` | For grow = guide: points, curves, surfaces or solids. |
| `wander` | number | `0.2` | How freely it strays from the best place. 0 is strict. Not used with random. 0 to 5. |
| `turns` | list of number | `[0]` | Angles a new part may be turned at its connection, in degrees, such as 0, 90, 180, 270. Anticlockwise as you look at the connection. |
| `shares` | list of number | `[]` | How often each part is used: 3 and 1 gives three times as many of the first. Used with random. |
| `start` | list of plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | Several planes start several clusters that grow at the same time. |
| `boundary` | mesh |  | A closed solid. Every part stays inside. |
| `obstacles` | list of geometry | `[]` | Solids or surfaces that nothing may touch. |
| `overlap` | number | `1` | Parts may run into each other this far, in mm. Touching is always fine. At least 0.001. |
| `seed` | int | `1` |  |

Gives: `copies` list of geometry (The parts, in the order they were added); `planes` list of plane (Where each part stands: the ground plane it was drawn on, moved along); `which` list of int (Which of the parts each copy is, from 0); `parents` list of int (The number of the copy that each was joined to. -1 for a first one); `links` list of curve (A line from the middle of each part to the middle of the one it was joined to); `steps` list of int (How many joints each lies away from the start, for colours); `free` list of plane (Connections that nothing is joined to)

### `assembly_part` Part to assemble

A part with the places where others can be joined to it, for Assemble. A connection is a plane whose normal points out of the part. Two parts meet normal against normal, with their y the same way. Leave the planes out to connect at the middles of flat faces.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | any nesting of geometry | **required** | Everything connected here is one part. |
| `planes` | list of plane | `[]` | Where others connect. |
| `faces` | text | `"every face"` | Only without planes. ends: both ends of a long part. rim: all but the two broad sides, for tiles. One of every face, ends, rim, broad sides. |
| `kinds` | list of text | `[]` | A name for each connection, such as A or plug, or one for all. Leave out to number them from 0. |
| `name` | text | `"Part"` |  |
| `collision` | mesh |  | A simpler or smaller solid to test for collisions with. Leave out to use the shape itself. |

Gives: `part` any; `planes` list of plane (The connections, in the order of Kinds); `kinds` list of text

### `flock` Flock

Things that move together like birds or fish, and the trails they leave. Each looks at the others within Sight: it keeps its distance, goes the same way and stays with them. They can circle round points and curves, follow the trails of others, stay in a box, or move over a surface. Wire the trails into Pipe or Beam along curve.

| Input | Type | Default | Notes |
|---|---|---|---|
| `starts` | list of point | `[]` | One mover for each point. Leave out to spread Count of them by chance, in the box or on the surface. |
| `count` | int | `60` | Only without starts. 1 to 5000. |
| `steps` | int | `150` | 1 to 5000. |
| `step` | number | `40` | Length of each step in mm. |
| `direction` | list of vector | `[]` | Way they set off: one for all, or one each. Leave out for any way. |
| `sight` | number | `600` | How far each one sees, in mm. |
| `space` | number | `150` | Distance they keep from each other, in mm. At least 0. |
| `separation` | number | `1` | How strongly they keep that distance. 0 to 10. |
| `alignment` | number | `1` | How strongly they go the same way. 0 to 10. |
| `cohesion` | number | `1` | How strongly they stay together. 0 to 10. |
| `attractors` | list of geometry | `[]` | Points and curves. Each mover goes for the nearest. |
| `attraction` | number | `1` | Negative pushes them away. -10 to 10. |
| `orbit` | number | `0` | Makes them circle round the attractors, along the way in or out. -10 to 10. |
| `follow` | number | `0` | How strongly they follow the trails of others. The trails gather into strands. 0 to 10. |
| `wander` | number | `0.5` | Strength of the winds that blow them about. 0 to 10. |
| `wind_size` | number | `1500` | Size of those winds in mm. Larger is calmer. |
| `turn` | number | `15` | Sharpest turn in one step, in degrees. Low gives long, smooth trails. 0.1 to 180. |
| `box` | list of geometry | `[]` | They stay inside the box around this shape. |
| `surface` | geometry |  | A surface or mesh to move on. |
| `seed` | int | `1` |  |

Gives: `trails` list of curve; `ends` list of plane (Where each one ended. The normal is the way it was going, to place a shape on); `directions` list of vector

### `repeat_transform` Repeat and grow

Moves, turns and scales geometry again and again, each time starting from the last copy: shrinking spirals, shells, stacked twisting towers. The move shrinks and turns along. The original counts as the first. Solids become light copies.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** |  |
| `count` | int | `12` | 0 to 20000. |
| `move` | vector | `[0,0,100]` | From the first copy to the second. |
| `turn` | number | `0` | Degrees, for each step. |
| `axis` | vector | `[0,0,1]` |  |
| `scale` | number | `1` | Size of each copy compared with the last. 0.9 shrinks. 0.001 to 1000. |
| `centre` | point | `[0,0,0]` | Turning and scaling happen about this point. |

Gives: `geometry` list of geometry; `planes` list of plane (The ground plane at the centre, carried along with every copy)

### `settle` Drop and settle

Lets solids fall until they lie still: on the ground, in a bowl or box, against a wall or on a terrain. They bump, slide, roll and pile up. Boxes, balls and other shapes without hollows fall as they are; hollow shapes fall as if wrapped tightly. Gives light copies. With Count 0 every shape falls from where it stands, which also puts floating things down.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shapes` | list of geometry | **required** | Closed solids of about one size. Several take turns. |
| `count` | int | `30` | How many are poured. 0 = each shape once, from where it is now. Not used with several start planes. 150 take several seconds. 0 to 300. |
| `start` | list of plane | `[]` | One: the middle of the spot where they are poured. Several: one shape starts on each, placed as Place copies does. Leave out to pour over the middle of the container. |
| `container` | list of geometry | `[]` | What stands still: a bowl, walls, a table or a terrain. May be a solid or an open mesh. |
| `ground` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | A flat floor. It may slope. When the container reaches lower, the floor is moved down to its lowest point. |
| `spread` | number | `0` | Radius of the spot they are poured over, in mm. 0 = fitted to the container or the number of shapes. At least 0. |
| `friction` | number | `0.5` | 0 = ice, 0.3 = smooth, 0.5 = wood, 0.8 = rough stone. A block slides on a slope steeper than this (rise per run). 0 to 2. |
| `bounce` | number | `0` | 0 = none, 0.5 = wooden ball, 0.8 = rubber ball. 0 to 0.9. |
| `tumble` | bool | `true` | On: poured shapes start turned in all directions. Off: they start upright. |
| `seed` | int | `1` | Another number gives another pile. |

Gives: `copies` list of geometry; `planes` list of plane (Where the ground plane of each shape went, for Place copies or Orient); `at_rest` bool (Off when something was still moving at the end)

### `substrate` Crack lines

Lines that grow at right angles from earlier lines until they hit another one, like a city plan or drying mud.

| Input | Type | Default | Notes |
|---|---|---|---|
| `boundary` | curve | **required** | Flat closed curve. |
| `count` | int | `80` | Number of lines to try. 1 to 3000. |
| `min_length` | number | `10` | Shorter lines are left out. At least 0. |
| `wobble` | number | `0` | How far lines may lean from square, in degrees. 0 to 45. |
| `seed` | int | `1` |  |

Gives: `lines` list of curve (In the order they grew)

### `tree` Branching tree

A trunk that splits into branches again and again. Feed lines, radii and end radii to Struts. Lines come out level by level, starting with the trunk.

| Input | Type | Default | Notes |
|---|---|---|---|
| `root` | point | `[0,0,0]` |  |
| `direction` | vector | `[0,0,1]` |  |
| `length` | number | `1000` | Trunk length. At least 0.001. |
| `radius` | number | `60` | Trunk radius. At least 0.001. |
| `levels` | int | `5` | 1 to 12. |
| `branches` | int | `2` | New branches at every fork. 1 to 6. |
| `spread` | number | `28` | Angle between a branch and its parent, in degrees. 0 to 120. |
| `shrink` | number | `0.78` | Length of each branch compared to its parent. 0.1 to 1.2. |
| `turn` | number | `90` | How far each fork is turned round its parent, in degrees. |
| `lift` | number | `0` | Positive bends branches upwards, negative lets them droop. -1 to 1. |
| `randomness` | number | `0.2` | 0 to 1. |
| `seed` | int | `1` |  |

Gives: `lines` list of curve; `radii` list of number (Radius at the start of each line); `end_radii` list of number; `tips` list of point (Ends of the last branches, for leaves or supports); `levels` list of int (Level of each line, 0 for the trunk)


## Folding

### `fold` Fold

Folds a pattern by an amount from 0 (flat) to 100 % (every fold closed). The panels stay stiff and flat, so it can be built from boards. Wire a slider into Amount to see it move. Give a list of amounts for several stages. When the folds of a pattern do not work together it stops where it gets stuck and says so.

| Input | Type | Default | Notes |
|---|---|---|---|
| `pattern` | mesh | **required** | From Fold pattern, Fold pattern from lines or Fold onto surface. Another flat mesh needs Mountain and Valley. |
| `amount` | number | `50` | Percent. How far the folds close, on average. 0 to 100. |
| `mountain` | list of curve | `[]` | Only for a plain mesh, or to replace the folds of the pattern. |
| `valley` | list of curve | `[]` |  |
| `turn_over` | bool | `false` | Swaps mountain and valley folds, so an arch becomes a bowl. |
| `fixed` | int | `-1` | Number of a panel that stays where it is; 0 is the first. -1 stands the shape level on the plane of the pattern. At least -1. |

Gives: `mesh` mesh (The folded sheet); `mountain` list of curve (The folds where they are now); `valley` list of curve; `folds` list of curve (All folds, in the order of Angles); `angles` list of number (Degrees each fold is turned from flat. Valley is above 0, mountain below); `reached` number (Percent. Lower than Amount when the pattern got stuck); `stretch` number (Largest change of any length in a panel, in percent. 0 = the panels kept their shape); `warp` number (How far any panel is from flat, in mm); `collisions` int (Pairs of panels that pass through each other)

### `fold_check` Check pattern

Looks at every inner point of a pattern or folded mesh. It unfolds flat when the angles around the point add up to 360 degrees. It can be pressed flat when every second angle adds up to 180 and there are two more folds of one kind than of the other. Each point is judged by itself: whether the layers of the whole sheet get in each other's way is not checked.

| Input | Type | Default | Notes |
|---|---|---|---|
| `pattern` | mesh | **required** |  |
| `mountain` | list of curve | `[]` | Only for a plain mesh, or to replace the folds of the pattern. |
| `valley` | list of curve | `[]` |  |
| `tolerance` | number | `0.1` | Degrees. 0.0001 to 30. |

Gives: `unfolds` bool (On when every point can be laid flat); `folds_flat` bool (On when every point can also be pressed flat); `problems` list of point (Points where one of the two fails); `notes` list of text (What is wrong, for each of the Problems); `worst` number (Largest angle missing or left over at a point, in degrees); `report` text

### `fold_from_lines` Fold pattern from lines

Turns drawn lines into a pattern of panels that Fold can fold. Lines may cross, meet in the middle of another line or have small gaps. Without a border the outermost lines are the edge of the sheet. Check pattern tells which points cannot fold.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mountain` | list of curve | `[]` | Folds that will stick up. |
| `valley` | list of curve | `[]` | Folds that will go down. |
| `border` | list of curve | `[]` | Edges of the sheet, and of holes in it. |
| `other` | list of curve | `[]` | Joints between panels that may turn either way. |
| `gap` | number | `2` | mm. Ends closer than this are joined. 0 to 100000.0. |

Gives: `pattern` mesh; `mountain` list of curve (The folds cut to length, as they lie between panels); `valley` list of curve; `border` list of curve; `panels` int (Number of panels)

### `fold_lines` Fold lines for cutting

The flat outline of a pattern with its mountain and valley lines, ready to cut from one sheet. Folds that run on in a line are joined. With a Dash they become rows of short cuts. In Cutting file wire Outline and Point holes into Cut, and the folds into Holes to cut them or into Engrave to score them. Lay out on sheets takes the folds under Lines.

| Input | Type | Default | Notes |
|---|---|---|---|
| `pattern` | mesh | **required** | A pattern, or a folded sheet: that is unfolded first. |
| `mountain` | list of curve | `[]` | Only for a plain mesh, or to replace the folds of the pattern. |
| `valley` | list of curve | `[]` |  |
| `dash` | number | `0` | Length of the cuts in mm. 0 = one line. 0 to 100000.0. |
| `gap` | number | `5` | Length left uncut between them. 0.01 to 100000.0. |
| `relief` | number | `0` | Diameter of a hole where folds meet, so that the sheet does not tear. 0 = none. 0 to 100000.0. |

Gives: `outline` curve (Edge of the flat sheet); `holes` list of curve (Holes in the sheet); `mountain` list of curve; `valley` list of curve; `point_holes` list of curve

### `fold_onto` Fold onto surface

Covers a surface, also one that curves both ways, with a folded sheet that can be made from one flat piece. The panels are shaped until the sheet unfolds without gaps; how far that moves it from the surface is given in Distance. Gives the folded shape and the flat pattern.

| Input | Type | Default | Notes |
|---|---|---|---|
| `surface` | surface | **required** |  |
| `kind` | text | `"miura"` | miura: four-cornered panels. waterbomb: triangles, follows strong curves better. One of miura, waterbomb. |
| `columns` | int | `8` | More columns follow a strong curve better. 2 to 60. |
| `rows` | int | `6` | 2 to 60. |
| `depth` | number | `50` | Height of the folds, in percent of a panel. 5 to 120. |
| `zigzag` | number | `60` | How far the folds swing to and fro, in percent of a panel. More helps on strong curves. 10 to 120. |
| `folds_flat` | bool | `true` | On: a miura can be folded up from flat with stiff panels, and packed. Off: closer to the surface and faster, but the panels have to bend on the way there. |
| `direction` | text | `"auto"` | Which way the zigzag lines run. They like the direction that curves least. One of auto, u, v. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | Where the flat pattern lies. |

Gives: `mesh` mesh (The folded sheet on the surface); `pattern` mesh (The same sheet, flat. Wire it into Fold or Fold lines); `mountain` list of curve (Folds on the surface); `valley` list of curve; `amount` number (Percent this sheet is folded. For a miura with Folds flat on, Fold with Pattern and this amount gives the shape back); `distance` number (Largest distance of a corner from where it was wanted, in mm); `average` number; `open` number (mm. 0 = it unfolds exactly); `report` text

### `fold_pattern` Fold pattern

A flat sheet of panels with its mountain and valley folds. Wire Pattern into Fold. The pattern remembers its folds, so the lines are only needed for drawing and cutting. All patterns fold without bending a panel: miura packs small and stays flat, arched miura and yoshimura make vaults, waterbomb a tube, resch triangles a dome that closes to a smooth skin.

| Input | Type | Default | Notes |
|---|---|---|---|
| `kind` | text | `"miura"` | One of miura, arched miura, waterbomb, yoshimura, pleats, resch triangles, square twist. |
| `columns` | int | `8` | Panels across. Triangle pairs for yoshimura, squares for waterbomb and twist, stars for resch. 1 to 400. |
| `rows` | int | `8` | Not used for pleats. 1 to 400. |
| `width` | number | `500` | Of one panel or square, in mm. Resch: side of the flat triangles. Square twist: side of the still squares. 0.1 to 1000000.0. |
| `height` | number | `500` | Of one panel, square or row. Square twist: side of the turning squares. Not used for resch. 0.1 to 1000000.0. |
| `angle` | number | `60` | Miura: the sharp corner of the panels; smaller gives deeper zigzags. Square twist: 50 to 80. 10 to 89. |
| `bend` | number | `150` | Arched miura: degrees the arc turns in all, from about half folded on. 180 is a half circle, 360 closes a ring. 0 to 720. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | Its origin is the lower left corner of the sheet. |

Gives: `pattern` mesh; `mountain` list of curve (Folds that stick up when folded); `valley` list of curve; `border` list of curve (Edges of the sheet)

### `fold_thick` Thick panels

Makes every panel of a folded or flat sheet a solid board. The folds stay as hinge lines and the boards are cut back beside them: on top at valley folds, underneath at mountain folds, so that they have room to turn from flat up to the angle they have now. Holes for rivets, straps or tape can be drilled along the folds.

| Input | Type | Default | Notes |
|---|---|---|---|
| `pattern` | mesh | **required** | The Mesh of Fold or Fold onto surface, a pattern, or any mesh with flat panels. |
| `thickness` | number | `18` | 0.01 to 100000.0. |
| `position` | text | `"middle"` | Where the board lies: middle puts the hinge lines in the middle of the boards. One of middle, above, below. |
| `gap` | number | `2` | Space left between two boards at the hinge line. 0 to 100000.0. |
| `edges` | text | `"bevel"` | bevel: sloping edges that touch when folded. square: straight edges, cut back further, for a saw or laser that cuts upright. One of bevel, square. |
| `up_to` | number | `0` | Degrees every fold must be able to close. 0 = as far as it is folded now, or 90 for a flat pattern. 0 to 150. |
| `holes` | number | `0` | 0 = no holes. 0 to 10000.0. |
| `spacing` | number | `250` | About one hole for this length of fold. 1 to 1000000.0. |
| `edge` | number | `25` | From the edge of the board to the middle of the hole. 0 to 100000.0. |

Gives: `panels` list of mesh (One solid for each panel, in the order of the pattern); `hinges` list of curve (Hinge lines, for example for Pipe); `hole_points` list of point (Middle of every hole, on the level of the folds); `clashes` int (Pairs of boards that push into each other as they stand. Boards with a corner that points inwards are not checked)


## Terrain

### `buildings_on_plots` Buildings on plots

Puts a simple building on each plot, inside its boundary by the setback. Tallness, one number from 0 to 1 for each plot, steers the height: an attractor makes a skyline. Where a type does not fit a plot, a bar is built. A plot that was dropped on a slope gets a base down to its lowest corner.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plot` | curve | **required** | Closed curve, for example Plots of Streets and plots. |
| `front` | point |  | A point on the street side. Left out: the longest side. |
| `kind` | text | `"mixed"` | One for all, or one for each plot. tower: stands on a low base. stepped: storeys step back. house: with a pitched roof. mixed: what suits the plot and height. One of mixed, bar, courtyard, tower, stepped, house. |
| `tallness` | number |  | 0 = fewest storeys, 1 = most. Left out: by chance. |
| `fewest` | int | `2` | 1 to 150. |
| `most` | int | `7` | 1 to 150. |
| `floor_height` | number | `3200` | At least 1. |
| `setback` | number | `2500` | Space kept free along the plot boundary. At least 0. |
| `depth` | number | `12000` | From front to back. Towers are a bit wider, houses a bit narrower. At least 10. |
| `podium` | int | `2` | Storeys of the base under a tower. 0 to 20. |
| `bay` | number | `0` | From one window to the next, for example 3000. 0 = no windows. At least 0. |
| `seed` | int | `1` |  |

Gives: `masses` list of mesh (All solids of the plot, roofs too); `bars` mesh; `courtyards` mesh; `towers` mesh; `stepped` mesh; `houses` mesh (Without the roof); `roofs` mesh (Pitched roofs of the houses); `windows` mesh (Panes just in front of the walls); `floors` list of curve (The outline of every storey, courtyards too); `types` text (What was built); `storeys` int; `footprint` number (In square metres); `floor_area` number (Of all storeys together, in square metres); `area_ratio` number (Floor area divided by the area of the plot)

### `hills` Hills

Makes up a landscape. The lowest spot lies at height 0 and the highest at Height. Valleys lets rain run off to the edges and carve streams on its way.

| Input | Type | Default | Notes |
|---|---|---|---|
| `width` | number | `100000` | Size along x, in mm. Not used with an outline. At least 1. |
| `depth` | number | `100000` | Size along y. Not used with an outline. At least 1. |
| `outline` | curve |  | Closed curve that the land is cut to, seen from above. |
| `height` | number | `12000` | From the lowest to the highest spot. At least 0. |
| `size` | number | `45000` | From one hilltop to the next, about. At least 1. |
| `roughness` | number | `0.35` | 0 = soft meadows, 1 = rocky. 0 to 1. |
| `valleys` | number | `0.5` | How deep water has cut into the land. 0 = not at all. 0 to 1. |
| `plain` | number | `0` | Share of the land that is a nearly flat plain at the foot of the hills. 0 to 0.95. |
| `cells` | int | `80` | Squares along the longest side. More is finer and slower. 4 to 200. |
| `seed` | int | `1` | Another number gives another landscape. |

Gives: `mesh` mesh (Open mesh. Wire it into Terrain block for a solid)

### `shape_ground` Pads and roads

Presses flat building pads and roads into the ground, with even slopes back to the land around them. Says how much earth is dug away and brought in, exactly for this mesh. A pad without a height settles where it needs no earth from elsewhere. Roads follow the ground gently and meet the pads they touch at the same height.

| Input | Type | Default | Notes |
|---|---|---|---|
| `ground` | mesh | **required** | From Hills, Terrain from points, or any mesh seen from above. |
| `pads` | list of curve | `[]` | Closed curves. Only their place counts, not their height. |
| `pad_heights` | list of number | `[]` | One for each pad, or one for all, in mm. Left out: earth dug away fills the rest of the same pad. |
| `roads` | list of curve | `[]` | Middle lines of the roads. |
| `road_width` | number | `5000` | At least 1. |
| `road_heights` | text | `"ground"` | ground: follow the land. drawn: use the heights of the curves themselves. One of ground, drawn. |
| `steepest` | number | `12` | In percent: 12 climbs 12 m in 100 m. Counts for roads that follow the ground. 0.1 to 100. |
| `side_slope` | number | `33` | Angle of the banks in degrees. 33 suits most soil, less is safer and takes more room. 3 to 80. |

Gives: `terrain` mesh (The new ground, all in one mesh); `land` mesh (The new ground without the pads and roads); `pads` list of mesh (Flat pads, in the order they came. Nothing for one that reaches past the edge of the ground); `roads` mesh (The surface of all roads); `cut` number (Earth dug away, in cubic metres); `fill` number (Earth brought in, in cubic metres); `pad_heights` list of number; `road_lines` list of curve (Middle lines of the roads on the new ground); `road_climb` number (Steepest stretch of road, in percent); `change` list of number (How far each face of Terrain went up or down, in mm, for Colour faces)

### `streets_and_plots` Streets and plots

Lays out a town on a site: streets, blocks with a pavement round them, and building plots. Streets, pavements, plots and greens together fill the site exactly and never overlap. Wire Plots and Fronts into Buildings on plots.

| Input | Type | Default | Notes |
|---|---|---|---|
| `site` | curve | **required** | Closed curve, seen from above. |
| `pattern` | text | `"organic"` | organic: the land is split again and again, as towns grow. grid: straight streets both ways. One of organic, grid. |
| `block_length` | number | `90000` | About, in mm. At least 100. |
| `block_depth` | number | `55000` | At least 100. |
| `street` | number | `8000` | From kerb to kerb. At least 1. |
| `main_street` | number | `13000` | The first streets of the organic pattern, the middle ones of the grid. At least 1. |
| `pavement` | number | `2500` | Width of the pavement inside every block. At least 0. |
| `kerb` | number | `150` | Thickness of the pavements. 0 = flat faces. At least 0. |
| `corner` | number | `5000` | Of the kerb. Smaller where the pavement leaves no room. At least 0. |
| `plot_width` | number | `20000` | Along the street, about. At least 100. |
| `parks` | number | `0` | Share of the blocks that stays green. 0 to 1. |
| `irregular` | number | `0.5` | 0 = all even, 1 = streets lean and plots differ much. 0 to 1. |
| `angle` | number | `0` | Turns the streets, in degrees. 0 follows the longest side of the site. -360 to 360. |
| `seed` | int | `1` |  |

Gives: `plots` list of curve; `fronts` list of point (The middle of the street side of each plot); `blocks` list of curve (Kerb lines); `street_lines` list of curve (Middle lines of the streets, for Pads and roads, trees or road markings); `streets` mesh (The street surface, flat); `pavements` list of mesh (One for each block, standing on the street); `greens` list of curve (Parks, and corners too small to build on); `plot_blocks` list of int (The number of the block that each plot belongs to. 0 is the first); `street_share` number (Streets and pavements as a share of the site, 0 to 1)

### `terrain_analysis` Slope and direction

For every face of the ground: how steep it is, which way it falls and how high it lies. Wire one of them into Colour faces, together with the same mesh.

| Input | Type | Default | Notes |
|---|---|---|---|
| `ground` | mesh | **required** |  |
| `north` | number | `0` | Degrees that north is turned from the green axis (+Y), anticlockwise seen from above. -360 to 360. |

Gives: `slope` list of number (Degrees from level: 0 is flat, 90 upright); `direction` list of number (Compass direction in which it falls: 0 north, 90 east, 180 south, 270 west. Flat faces give 0); `height` list of number (Height of the middle of the face, in mm); `steepest` number; `average` number (Average slope. Large faces count for more); `area` number (True area along the slopes, in square metres); `plan_area` number (Area seen from above, in square metres)

### `terrain_block` Terrain block

Makes ground into a solid block with straight sides and a flat bottom, for 3D printing, milling, or a clean edge in a picture.

| Input | Type | Default | Notes |
|---|---|---|---|
| `ground` | mesh | **required** |  |
| `thickness` | number | `2000` | Below the lowest spot, in mm. At least 0.01. |
| `bottom` | number |  | Height of the bottom instead, to give several blocks the same one. |

Gives: `mesh` mesh; `volume` number (In cubic metres)

### `terrain_from_points` Terrain from points or contours

Ground through survey points, along contour lines, or both, each at its own height. The ground goes exactly through what you give. Smooth rounds the hilltops and valleys in between; straight only joins the points with flat triangles.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | list of point | `[]` | Points at their real heights. |
| `contours` | list of curve | `[]` | Lines at their real heights, open or closed. |
| `outline` | curve |  | Closed curve that the ground is cut to, seen from above. Left out: the area within the points. |
| `method` | text | `"smooth"` | One of smooth, straight. |
| `step` | number | `0` | Size of the triangles in between, in mm. 0 = a 60th of the length. A 100th is the finest. At least 0. |

Gives: `mesh` mesh (Open mesh. Wire it into Terrain block for a solid)

### `terrain_layers` Contour lines and layers

Contour lines at round heights, as on a map, and the ground as a stack of flat plates for a model of card or wood. The top of each plate lies at a contour height, so the plates follow the contour lines. For cuts in another direction use Contours or Ribs.

| Input | Type | Default | Notes |
|---|---|---|---|
| `ground` | mesh | **required** |  |
| `interval` | number | `1000` | Height from one line to the next, and thickness of the plates. At least 0.001. |
| `zero` | number | `0` | Lines are counted up and down from this height. |
| `main_every` | int | `5` | Every so many lines is a main line. At least 1. |
| `make_plates` | bool | `true` |  |

Gives: `lines` grid of curve (A row for each height, from low to high); `main_lines` list of curve (The main lines, to draw thicker); `heights` list of number (The height of each row of lines); `plates` list of mesh (Solid plates from low to high. Several at one height where the ground has several hills); `plate_layers` list of int (The layer of each plate. 0 is the base)

### `water_path` Path of water

The way a drop of water runs over the ground from each point: straight down the slope, and along the valleys, until it reaches a hollow or the edge.

| Input | Type | Default | Notes |
|---|---|---|---|
| `ground` | mesh | **required** |  |
| `points` | list of point | **required** | Where the water starts. Only the place counts, not the height. |

Gives: `paths` list of curve (One for each point. Nothing for a point beside the ground, or one that lies in a hollow already); `ends` list of point (Where the water ends up); `hollow` list of bool (True where it ends in a hollow, false where it leaves the ground)


## Making

### `assembly_steps` Assembly steps

Shows how to put parts together, one step at a time, like the booklet with flat-pack furniture. Wire a slider into Step, or use In a row to see every step at once.

| Input | Type | Default | Notes |
|---|---|---|---|
| `parts` | list of geometry | **required** | In the order in which they are put in place. |
| `step` | int | `1` | 0 shows nothing yet. 0 to 5000. |
| `at_once` | int | `1` | 1 to 1000. |
| `order` | text | `"as given"` | bottom up: the lowest part first. One of as given, bottom up. |
| `from` | list of vector | `["(0, 0, 200)"]` | How far away a new part is shown. One for all, or one for each part. |
| `apart` | number | `1.3` | Distance between two steps in the row, as a share of the width of the whole. 0.5 to 20. |

Gives: `done` list of geometry (What stands there already); `now` list of geometry (The parts of this step, on their way); `arrows` list of curve; `row` grid of geometry (Every step beside the one before it); `steps` int; `text` text (Which step this is)

### `bent_tube` Bent tube or wire

Makes a round tube, bar or wire along a line with sharp corners, with real bends, and the table a bender needs: how far to feed, turn and bend. Wire Tube into How it's made and on to Export: the saw list then has the straight length, and the table is in the folder Bending.

| Input | Type | Default | Notes |
|---|---|---|---|
| `curve` | curve | **required** | Open, with sharp corners. The middle of the tube. |
| `diameter` | number | `25` | 0.5 to 1000. |
| `wall` | number | `2` | mm. 0 is a solid bar or wire. 0 to 200. |
| `radius` | number | `60` | To the middle of the tube. The bender has a fixed one for each size. 0.5 to 100000. |
| `sides` | int | `24` | 6 to 96. |

Gives: `tube` mesh; `length` number (Straight length to saw off, in mm); `table` list of text (Feed, turn and bend for each step); `middle` curve

### `cut_file` Cutting file

Makes a DXF or SVG file for a laser cutter or router, with true circles and arcs instead of short straight lines. Save it with the button on this node or in Entity Info. Works on plates, curves and things picked with From the model.

| Input | Type | Default | Notes |
|---|---|---|---|
| `cut` | any nesting of geometry | **required** | Outlines and flat plates to cut, lying flat. Plates bring their own holes. |
| `holes` | any nesting of curve | `[]` | More lines to cut, such as the Holes of Lay out on sheets. |
| `engrave` | any nesting of curve | `[]` | Lines on a layer of their own, such as labels and folds. |
| `sheets` | any nesting of curve | `[]` | Edges of the sheets, on the layer SHEET. Do not cut this layer. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | The plane of the sheet. Its origin becomes 0, 0 in the file. |
| `corner` | number | `25` | Degrees. Edges that turn less than this at every corner are read as a circle or arc. A circle of 24 edges turns 15, one of 12 edges turns 30. 1 to 60. |
| `tolerance` | number | `0.02` | mm. How far an arc may be from the drawn corners. 0.0001 to 1. |
| `smooth` | bool | `true` | Free curves become arcs that flow into each other, so the machine runs on without small stops. Off = the short lines as drawn. |
| `kerf` | number | `0` | mm the laser or cutter burns or mills away, also called kerf: about 0.2 for a laser, the diameter for a router bit. Outlines move out and holes move in by half of it, so that the parts get their true size. 0 = cut on the line. 0 to 100. |

Gives: `lines` list of curve (What will be cut, moved by the cut width); `engraving` list of curve; `report` text (Number of circles, arcs and the length of the cut); `circles` int (True circles in the file); `length` number (Length of the cut in mm); `file` any (The drawing itself, for the save button)

### `cut_list` Cut list for bars

Says how to cut bars of different lengths from stock with the least waste, as text and as a drawing. Up to 40 bars it looks for the very best answer; beyond that a good one. Lengths can come from Curve info, or from the sizes of a Parts list.

| Input | Type | Default | Notes |
|---|---|---|---|
| `lengths` | list of number | **required** | In mm. At least 0. |
| `counts` | list of int | `[1]` | How many of each length. One value, or one for each. At least 0. |
| `names` | list of text | `[]` | Written on the bars, one for each length, such as the numbers of a parts list. |
| `stock` | number | `6000` | At least 0.001. |
| `saw` | number | `3` | mm that every cut takes away. 0 to 100. |
| `trim` | number | `0` | mm cut off both ends of the stock first. At least 0. |
| `separator` | text | `","` | Excel in many European countries expects ;. One of ,, ;, tab. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | Where the bars are drawn: the upper left corner. |
| `bar_height` | number | `150` | Height of a drawn bar. At least 0.001. |
| `scale` | number | `1` | Of the drawing along the bars: 1 is full size, 0.1 a tenth. At least 0.001. |

Gives: `text` text (For Panel); `csv` text (A row for each different way of cutting a bar); `bars_needed` int (Bars of stock to buy); `waste` number (Share of the stock that is lost, in percent, with the saw cuts); `patterns` grid of number (A row for each bar of stock: the lengths to cut from it); `pieces` list of curve (The pieces, drawn as rectangles); `offcuts` list of curve (What is left of each bar); `lines` list of curve (Lengths and names written on the pieces)

### `dimension` Dimension

A size between two points, for Drawing sheet and Part drawings. Press Pick points and click two corners, middles of edges or centres of holes in the model: the size then follows when a slider changes the shape. Or wire points into From and To: lists of the same length make several sizes.

| Input | Type | Default | Notes |
|---|---|---|---|
| `link` | any nesting of any |  | Filled by Pick points. Typed in, not wired. |
| `of` | any nesting of geometry | `[]` | The shapes the picked points are on. Pick points connects this for you. |
| `from` | list of point | `[]` |  |
| `to` | list of point | `[]` |  |
| `direction` | text | `"automatic"` | automatic: width, depth or height, whichever is largest between the two points. straight: the true distance. One of automatic, straight, width (x), depth (y), height (z). |
| `view` | text | `"automatic"` | The view of Drawing sheet that shows it. automatic: the first in which it has its true length. One of automatic, front, plan, side, section. |
| `text` | text |  | Written instead of the number. <> stands for the number, as in <> clear. |
| `away` | number | `0` | Distance in mm on paper from the points to the line, to one side or, when negative, the other. 0 puts it outside the view. -300 to 300. |

Gives: `dimension` list of any (For Drawing sheet or Part drawings); `length` list of number; `lines` list of curve (The size as lines and digits, to show it in the model with an Output); `points` list of point (Both ends, one after the other)

### `dimension_angle` Angle dimension

The angle at a corner between the directions to two points, for Drawing sheet and Part drawings. Press Pick points and click the corner first, then a point on each side of it. Or wire points in: lists of the same length make several angles. Part drawings shows slanting edges by itself.

| Input | Type | Default | Notes |
|---|---|---|---|
| `link` | any nesting of any |  | Filled by Pick points. Typed in, not wired. |
| `of` | any nesting of geometry | `[]` | The shapes the picked points are on. Pick points connects this for you. |
| `corner` | list of point | `[]` | Where the two sides meet. |
| `from` | list of point | `[]` |  |
| `to` | list of point | `[]` |  |
| `view` | text | `"automatic"` | The view of Drawing sheet that shows it. automatic: the first that looks at it squarely. One of automatic, front, plan, side, section. |
| `text` | text |  | Written instead of the number. <> stands for the number. |
| `away` | number | `0` | Of the arc, in mm on paper. 0 chooses one that fits. 0 to 300. |

Gives: `dimension` list of any (For Drawing sheet or Part drawings); `angle` list of number (In degrees, from 0 to 180); `lines` list of curve (Both sides and the arc, to show it in the model with an Output)

### `dimension_points` Point positions

Shows on Part drawings where points lie on a part, measured along it and across it, each with a small cross. For screws, brackets or anything else that has no hole of its own. A point belongs to every part it touches.

| Input | Type | Default | Notes |
|---|---|---|---|
| `points` | list of point | **required** |  |
| `text` | list of text | `[""]` | Written beside the cross. One for all, or one for each point. |

Gives: `dimension` list of any (For the Dimensions input of Part drawings or Export)

### `drawing_set` Drawing sheet

Makes a set of drawings to scale, as a LayOut file you can go on editing or as a PDF. The page is shown on this node, and views can be dragged to another place. It can hold a 3D view, plan, front, side and section with dimensions, a page of drawings for the parts, the parts list as a table, the cutting sheets, and a page for each of the saved settings. Wire it into Export, or save it with the button on this node or in Entity Info. The views show everything this recipe makes.

| Input | Type | Default | Notes |
|---|---|---|---|
| `title` | text | `"Drawings"` |  |
| `project` | text |  |  |
| `author` | text |  |  |
| `code` | text |  |  |
| `paper` | text | `"A3"` | Always lying on its long side. One of A4, A3, A2, A1, A0. |
| `scale` | number | `0` | Of the plan and side views: 50 means 1:50. 0 = the largest usual scale that fits. 0 to 100000. |
| `view_3d` | bool | `true` |  |
| `plan` | bool | `true` | Seen from above. |
| `front` | bool | `true` |  |
| `side` | bool | `true` | Seen from the left. |
| `section` | bool | `false` | Cut from left to right, seen from the front. |
| `section_at` | number | `0.5` | Where it is cut: 0 is the front, 1 the back. 0.01 to 0.99. |
| `settings` | bool | `true` | A table with the controls and their values beside the 3D view. |
| `dimensions` | list of any | `[]` | Your own sizes, from Dimension and Angle dimension. Each goes to the view that shows it best. |
| `parts` | list of any | `[]` | Drawings from Part drawings. |
| `per_page` | text | `"4"` | With 3 they stand below each other: good for long parts. One of 1, 2, 3, 4, 6. |
| `table` | text |  | CSV from Parts list, or any other table as CSV. |
| `cutting` | any |  | The File output of Cutting file. Each sheet gets a page. |
| `saved` | bool | `false` | A page with a picture and the values for each of the saved settings. Each one is worked out anew, which takes time. |
| `moves` | any nesting of any |  | Filled by dragging on the page: [right, down] in mm on paper for each view. Typed in, not wired. |

Gives: `drawing` any (For Export); `report` text (What will be in it)

### `drill_jig` Drilling template

A small tool to 3D print: lay it on a corner of the part and drill through it, and every hole is in the right place. Two lips hold it against the edges. The holes must be near a square corner of the part.

| Input | Type | Default | Notes |
|---|---|---|---|
| `part` | mesh | **required** | With straight sides, square to the plane. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | On the side to drill in, z pointing out of the part. The corner is on the side of low x and low y. |
| `holes` | list of point | **required** | Middles of the holes. |
| `diameter` | list of number | `[5]` | One for all, or one for each hole. 0.5 to 200. |
| `slack` | number | `0.2` | mm added to the holes and between the lips and the part. 0 to 5. |
| `thickness` | number | `10` | Thicker keeps the drill straighter. 1 to 200. |
| `lip` | number | `10` | How far the lips reach down. 1 to 500. |
| `margin` | number | `12` | mm of material around the holes and in the lips. 1 to 1000. |

Gives: `jig` mesh (Where it lies on the part); `size` vector

### `edge_banding` Edge banding

Measure selected edges in outline order. An empty index list takes every edge. Allowance is extra length per strip.

| Input | Type | Default | Notes |
|---|---|---|---|
| `outline` | curve | **required** |  |
| `indices` | list of int | `[]` |  |
| `extra` | number | `0` | At least 0. |

Gives: `edges` list of curve; `lengths` list of number; `total` number

### `export` Export

Saves everything a workshop needs in one new folder, with the button on this node or in Entity Info. Connect How it's made, and Drawing sheet for your own drawings. Without a Drawing sheet it makes standard drawings.

| Input | Type | Default | Notes |
|---|---|---|---|
| `made` | list of any | **required** | From How it's made. Connect as many as you like. Shapes work too: their method is guessed. |
| `drawings` | any |  | The Drawing output of Drawing sheet. |
| `name` | text |  | Of the folder. Leave empty for the name of the recipe. |
| `pdf` | bool | `true` | The drawings to print or send. |
| `layout` | bool | `true` | The same drawings, to go on editing. |
| `dxf` | bool | `true` | Cutting files for laser, router or plasma. |
| `svg` | bool | `false` | The same cutting files for programs that want SVG. |
| `stl` | bool | `true` | One file for each printed part. |
| `mf` | bool | `true` | All printed parts in one file. |
| `step` | bool | `false` | Every part as a solid for CAD programs. Holes, balls, bends in tubes and turned shapes are truly round. |
| `btlx` | bool | `true` | Timbers from Timber joints, for a joinery machine. |
| `finer` | bool | `true` | Works out round and curved shapes once more in smaller steps, for STL, 3MF and STEP. The model stays light. Off saves what you see. |
| `csv` | bool | `true` | The parts list and the saw lists, for Excel. |
| `stickers` | bool | `false` | A sheet of labels with a QR code for every piece. |
| `numbers` | bool | `true` | Marks every cut part with its number. |
| `separator` | text | `";"` | Between the columns of a CSV. Excel wants ; in most of Europe and , elsewhere. One of ;, ,. |

Gives: `report` text (What will be saved, and what to look at first); `file` any (For the button)

### `fabric_pattern` Sewing pattern

Adds a seam allowance around flat pieces of fabric, and notches to match them when sewing. Sides of the same length get the same notches. Make the flat pieces with Unroll flat or Unfold with tabs, and wire Cut, Sew and Notches into Cutting file.

| Input | Type | Default | Notes |
|---|---|---|---|
| `pieces` | list of curve | **required** | Flat closed outlines: the line to sew on. |
| `seam` | number | `15` | 0.1 to 1000. |
| `spacing` | number | `150` | mm, about. They are spread evenly over each side. 1 to 100000. |
| `notch` | number | `6` | 0 for none. 0 to 1000. |
| `angle` | number | `30` | Degrees. A sharper turn starts a new side. 5 to 170. |

Gives: `cut` list of curve (The outer line); `sew` list of curve; `notches` grid of curve (Short lines from the edge inwards, for each piece); `area` number (Fabric in m2, with the allowance and without what is lost between the pieces)

### `fastener` Bolts and nuts

Metric bolts, nuts, washers and threaded rods, M3 to M36, on every plane as light copies. A plane lies on the plate where the head sits, and the bolt goes in against its normal. Holes gives the matching circles for Plate with holes and Cutting file.

| Input | Type | Default | Notes |
|---|---|---|---|
| `planes` | list of plane | `[{"origin":[0,0,0],"normal":[0,0,1]}]` | Where the heads sit. Points will do for bolts that go straight down. |
| `size` | text | `"M8"` | One of M3, M4, M5, M6, M8, M10, M12, M14, M16, M20, M24, M27, M30, M36. |
| `head` | text | `"hex"` | none: a threaded rod, with a nut on both ends. One of hex, socket, countersunk, button, none. |
| `grip` | number | `20` | Thickness of everything the bolt holds together, in mm. The nut sits below it. At least 0. |
| `length` | number | `0` | Of the bolt, without its head. 0: the shortest standard length that is enough. At least 0. |
| `nut` | bool | `true` | Off: the bolt goes on into what lies below, as deep as it is thick. |
| `washers` | text | `"both"` | One of none, head, nut, both. |
| `fit` | text | `"medium"` | How wide the holes are. One of fine, medium, coarse. |
| `real_thread` | bool | `false` | Draws the thread itself. Pretty from nearby, but heavy. |
| `detail` | int | `24` | Sides of a round shaft. 6 to 96. |

Gives: `all` list of geometry (Everything together); `bolts` list of geometry; `nuts` list of geometry; `washers` list of geometry; `holes` list of curve (Clearance holes, one on every plane); `bolt_length` number; `name` text (What to order)

### `finger_box` Box with finger joints

A box from flat sheet whose plates hook into each other with fingers. Can have a lid and dividers that slide into each other. Plates shows it standing. Wire Outlines and Holes into Lay out on sheets, and its results into Cutting file. For parts at their true size set Cut width there.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | Where it stands: the middle of its base. |
| `width` | number | `200` | At least 0.001. |
| `depth` | number | `150` | At least 0.001. |
| `height` | number | `80` | A loose lid comes on top of this. At least 0.001. |
| `sizes` | text | `"outer"` | outer: the sizes are measured outside. inner: they are the room inside. One of outer, inner. |
| `thickness` | number | `4` | Measure it: sheet sold as 4 mm is often thinner. At least 0.001. |
| `finger` | number | `15` | About how wide the fingers are. They are fitted to each edge. 0 = three times the thickness. At least 0. |
| `clearance` | number | `0` | mm that every slot is wider than its finger. 0 is a tight fit, 0.1 to 0.2 goes together by hand, more for thick wood. At least 0. |
| `lid` | text | `"none"` | none: open box. loose: a lid to lift off, with a rim to glue under it. full: closed on all sides. One of none, loose, full. |
| `across` | int | `0` | Plates from front to back, evenly spaced along the width. 0 to 60. |
| `along` | int | `0` | Plates from left to right, evenly spaced along the depth. 0 to 60. |
| `divider_height` | number | `0` | 0 = as high as fits. At least 0. |
| `apart` | number | `0` | mm between the plates, to show how the box goes together. Does not change the parts. At least 0. |
| `gap` | number | `10` | Space between the flat outlines. At least 0. |

Gives: `plates` list of mesh (The plates in place, in the order of Names); `outlines` list of curve (The same plates lying flat beside the box); `holes` grid of curve (A row for each plate. A row may be empty); `names` list of text (Front, Back, Left and so on, for Label as lines); `report` text (Sizes outside and inside, and the fingers)

### `hardware_schedule` Hardware schedule

Total matching hardware codes in first-use order. Adds spare pieces per code and rounds purchases up to whole packs.

| Input | Type | Default | Notes |
|---|---|---|---|
| `codes` | list of text | **required** |  |
| `counts` | list of int | `[]` |  |
| `spare` | number | `0` | Percent. 0 to 100. |
| `pack` | int | `1` | At least 1. |

Gives: `codes` list of text; `needed` list of int; `packs` list of int; `buy` list of int

### `hot_wire` Hot wire cut

Cuts foam with a straight hot wire that follows one outline on each side, as for a wing or a tapered block. Gives the shape and the path for both ends of the wire. Wire Shape into How it's made and on to Export: the path is saved as a table in the folder Hot wire.

| Input | Type | Default | Notes |
|---|---|---|---|
| `left` | curve | **required** | Closed and flat, on one side of the foam. |
| `right` | curve | **required** | Closed, on the other side, in a parallel plane. |
| `kerf` | number | `1` | mm the wire takes away in all. The path runs half of it outside the outline. 0 to 50. |
| `room` | number | `50` | mm from each side of the foam to where the machine holds the wire. 0 to 10000. |
| `lead` | number | `30` | mm outside the shape where the wire starts and ends. 0 to 5000. |

Gives: `shape` mesh; `left_path` curve; `right_path` curve; `wires` list of curve (The wire at every step); `table` text (x and y of both ends for each step, in mm from the lowest corner)

### `how_made` How it's made

Says how parts are made: cut from a sheet, milled by a CNC router, sawn from bars, 3D printed, or another way. Automatic looks at the shape only: thin plates are cut from sheet, plates with hollows go to the router, long straight bars are sawn, other closed shapes up to 500 mm are printed. Wire Made into Export. Use one of these nodes for each kind of part.

| Input | Type | Default | Notes |
|---|---|---|---|
| `parts` | any nesting of geometry | **required** | Solids, plates or copies. |
| `way` | text | `"automatic"` | One of automatic, cut from sheet, CNC router, saw to length, 3D print, made another way. |
| `name` | text |  | What the parts are called in lists and drawings. Leave empty for the names they have. |
| `material` | text |  | For lists and file names, for example Birch plywood. Plates of the same material and thickness share their sheets. |
| `width` | number | `2440` | 50 to 20000. |
| `height` | number | `1220` | 50 to 20000. |
| `gap` | number | `10` | Between parts on a sheet, and along its edges. 0 to 500. |
| `kerf` | number | `0` | Of the laser or router. 0 when the machine corrects for it. 0 to 50. |
| `bit` | number | `6` | Its diameter in mm. Inside corners get room for it. 0.1 to 100. |
| `bones` | bool | `true` | Little bites in inside corners (dogbones), so that a square part fits where a round bit has been. |
| `drill` | number | `12` | Round holes up to this diameter get a drill layer of their own. 0 mills them all. 0 to 100. |
| `stock` | number | `6000` | Of the bars you buy. 100 to 30000. |
| `saw` | number | `3` | What the saw takes away. 0 to 50. |
| `each` | list of text | `[]` | Another way for each different part, in the order of the report. Use the words of Made by. Leave out to make them all the same way. |

Gives: `made` any (For Export); `report` text (The different parts, with their size and how they are made); `ways` list of text (How each different part is made); `counts` list of int

### `label` Label as lines

Writes text as single lines that a laser, plotter or router can follow. Without a text it numbers the planes: 1, 2, 3. Gives one row of curves for each plane.

| Input | Type | Default | Notes |
|---|---|---|---|
| `planes` | list of plane | **required** | One label on each. Points work too. |
| `text` | list of text | `[]` | One text for all, or one for each plane. Leave out to number them. \n starts a new line. |
| `prefix` | text |  | Put in front of every text or number, for example P-. |
| `start` | int | `1` | The first number. |
| `height` | number | `50` | Height of the capitals. At least 0.001. |
| `align` | text | `"centred"` | centred: the plane is in the middle of the text. left: the text starts there. One of centred, left. |

Gives: `lines` grid of curve (A row of curves for each label); `texts` list of text (What was written)

### `material_library` Material library

Select a stock record by name. Connect columns from a local spreadsheet. Dimensions in mm, density in kg per cubic metre and cost per sheet.

| Input | Type | Default | Notes |
|---|---|---|---|
| `name` | text | **required** |  |
| `names` | list of text | **required** |  |
| `width` | list of number | **required** |  |
| `height` | list of number | **required** |  |
| `thickness` | list of number | **required** |  |
| `density` | list of number | **required** |  |
| `price` | list of number | **required** |  |

Gives: `width` number; `height` number; `thickness` number; `density` number; `price` number; `per_area` number (Price per square metre); `weight` number (Kilograms per sheet)

### `module_solver` Module solver

Fill a length with standard widths in whole mm. Minimises the unused length first, then the number of modules. Planes mark left ends for Place a choice of shapes.

| Input | Type | Default | Notes |
|---|---|---|---|
| `length` | int | `5750` | At least 1. |
| `sizes` | list of int | `[1000,750,500,250]` |  |
| `gap` | int | `0` | At least 0. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |

Gives: `widths` list of int; `indices` list of int; `planes` list of plane; `counts` list of int; `remaining` int

### `mould` Mould in two halves

Makes a block in two halves with the shape cut out of it, to cast the shape in. It looks for the height where both halves come off, and shows the places where the shape would get stuck. Pins make the halves fit together. Connect both halves to How it's made for printing or milling.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shape` | mesh | **required** | A closed solid. |
| `pull` | vector | `"(0, 0, 1)"` | The way the upper half is lifted off. |
| `wall` | number | `20` | mm around the shape. 1 to 5000. |
| `auto` | bool | `true` |  |
| `split` | number | `0.5` | 0 is the bottom of the shape and 1 the top. Only used when Find the best split is off. 0 to 1. |
| `pins` | bool | `true` | Four pins on the lower half and holes in the upper one. One pin sits elsewhere, so they only fit one way. |
| `slack` | number | `0.2` | mm all round. 0 to 10. |
| `pour` | number | `0` | Diameter in mm, above the highest point of the shape. 0 for none. 0 to 2000. |
| `shrink` | number | `0` | Percent that the material shrinks. The hollow becomes that much larger. 0 to 20. |
| `open` | number | `0` | mm between the halves in the model. At least 0. |

Gives: `lower` mesh; `upper` mesh; `stuck` list of mesh (The faces that hold the shape back. Give them a bright colour); `plane` plane (Where the halves meet); `volume` number (Contents of the hollow, without the pouring hole)

### `nest` Lay out on sheets

Lays flat parts side by side on as few sheets as it can, each as a rectangle or closely by its true outline. Parts are closed curves, or plates and other meshes lying in any plane: these are laid on their largest side. Holes, lines and labels move along with their part. All outputs keep the order of the parts. A part that does not fit is left out with a warning.

| Input | Type | Default | Notes |
|---|---|---|---|
| `parts` | list of geometry | **required** | Flat closed curves, or thin plates in any position. |
| `holes` | grid of curve | `[]` | A row for each part, or one list: each then goes with the part it lies on. |
| `lines` | grid of curve | `[]` | Fold or engraving lines, given like Holes. |
| `labels` | grid of curve | `[]` | Lines of the labels, given like Holes. |
| `width` | number | `2440` | At least 0.001. |
| `height` | number | `1220` | At least 0.001. |
| `gap` | number | `10` | Smallest space between parts. At least 0. |
| `margin` | number | `10` | Space kept free along the edges of the sheet. At least 0. |
| `turning` | text | `"quarter"` | none: keep the direction, for grain. quarter: may turn by 90 degrees. best: first turn each part so that it takes the least room. One of none, quarter, best. |
| `packing` | text | `"boxes"` | boxes: each part takes a rectangle, quick. tight: by the true outlines, also into holes and hollows. Takes seconds for many parts, and with best turning tries more angles. One of boxes, tight. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | Lower left corner of the first sheet. |
| `sheet_gap` | number | `200` | Space between the sheets. At least 0. |

Gives: `parts` list of geometry (The parts on their sheets, in the order they came. Nothing for a part that did not fit); `holes` grid of curve (A row for each part); `lines` grid of curve (A row for each part); `labels` grid of curve (A row for each part); `sheets` list of curve (Outlines of the sheets); `sheet_numbers` list of int (The sheet of each part. 1 is the first); `used` list of number (Share of each sheet covered by parts, 0 to 1); `label_planes` list of plane (A plane on top of each part, well inside it, for Label as lines); `from_planes` list of plane (With To planes and the Orient node anything else can follow the parts); `to_planes` list of plane (The middle of each part on its sheet); `transforms` list of transform (The move of each part); `sheet_planes` list of plane (Lower left corner of each sheet)

### `part_drawings` Part drawings

Makes a workshop drawing of every different part. Each part is turned to lie on its largest side with its length from left to right, however it stands in the model, and gets views of every side with work on it, a small 3D view and dimensions: overall sizes, steps and angles in the outline, and the places, sizes and depths of holes, mortises and notches. Equal parts get one drawing with their number of pieces. Wire Drawings into Drawing sheet.

| Input | Type | Default | Notes |
|---|---|---|---|
| `parts` | any nesting of geometry | `[]` | Solids, plates or copies. A copy that holds several solids counts as several pieces. |
| `made` | list of any | `[]` | From How it's made, in place of Parts: the drawings then have the names, materials and numbers that Export uses. |
| `names` | list of text | `[]` | One for all, one for each connected shape, or one for each different part. An empty text keeps the name a copy has already. |
| `materials` | list of text | `[]` | Given like Names. Use the same as for Parts list, so that the numbers agree. |
| `prefix` | text |  | Put in front of every number, for example P. |
| `mirrored` | text | `"own number"` | own number: a mirror image is another part with its own drawing. Set it the same in Parts list. One of same number, own number. |
| `facing` | list of vector | `[]` | The side that is drawn as the front, as a direction in the model. One for all, or one for each different part. Leave out for the largest side. |
| `dimensions` | list of any | `[]` | From Dimension, Angle dimension or Point positions. What lies on one part is added to the drawing of that part. |
| `tolerance` | number | `0.1` | Parts that differ less than this many mm are equal. 0.001 to 100. |

Gives: `drawings` list of any (For Drawing sheet); `table` text (The parts as a table, for the Parts list input of Drawing sheet); `numbers` list of text (The numbers of the different parts); `counts` list of int; `sizes` list of vector (Length, width and thickness of each part as x, y and z); `flat_parts` list of mesh (One of each part, turned as in its drawing, with its middle at 0, 0, 0)

### `parts_list` Parts list

Counts the parts of a design and measures each one: length, width, thickness, area, volume, weight, cost. Parts that are equal get the same number, however they are moved, turned or mirrored. Copies inside copies count too. Curves count as bars. Wire Text into Panel to read it, Lines into an Output to put the table beside the model, and Label planes and Numbers into Label as lines. It is worked out when you press its button or save the drawings, so that changing the model stays quick. A list that an Output shows is always up to date.

| Input | Type | Default | Notes |
|---|---|---|---|
| `parts` | any nesting of geometry | **required** | Solids, plates, copies, or curves for bars. A copy that holds several solids counts as several pieces. |
| `names` | list of text | `[]` | One for all, one for each connected shape, or one for each different part in the order of the list. An empty text keeps the name a copy has already, as bolts do. |
| `materials` | list of text | `[]` | Given like Names. |
| `density` | list of number | `[]` | In kg per m3, for the weight. Given like Names. Steel 7850, aluminium 2700, oak 700, plywood 600, concrete 2400, glass 2500. At least 0. |
| `price` | list of number | `[]` | Price of one unit. Given like Names. At least 0. |
| `price_per` | text | `"piece"` | The unit of Price. m: by length. m2: length times width. One of piece, kg, m, m2, m3. |
| `profile` | list of curve | `[]` | For curves: the outline of the bar, and the outline of its hollow if it is a tube. |
| `mirrored` | text | `"same number"` | same number: mirror images are one part, and the list says how many are mirrored. One of same number, own number. |
| `prefix` | text |  | Put in front of every number, for example P. |
| `tolerance` | number | `0.1` | Parts that differ less than this many mm are equal. 0.001 to 100. |
| `decimals` | int | `1` | For the sizes in mm. 0 to 4. |
| `separator` | text | `","` | Excel in many European countries expects ;. One of ,, ;, tab. |
| `title` | text | `"Parts list"` |  |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | Where the table is drawn: its upper left corner. |
| `text_height` | number | `40` | Height of the capitals in the drawn table. At least 0.001. |

Gives: `text` text (The table, for Panel. Areas, volume, weight and cost are for all pieces of a part together); `csv` text (The same table for a spreadsheet, without the totals); `table` grid of text (The same table cell by cell: a row of headings, a row for each part, a row of totals); `part_numbers` list of text (The numbers of the different parts, in the order of the list); `part_names` list of text; `counts` list of int; `sizes` list of vector (Length, width and thickness of each part as x, y and z); `one_of_each` list of geometry (The first piece of each part, where it stands); `numbers` list of text (The part number of every single piece); `label_planes` list of plane (A plane on every single piece, for Label as lines); `lines` list of curve (The table drawn as lines: the letters); `rules` list of curve (The lines between the rows and columns); `weight` number (Total in kg); `cost` number (Total)

### `ribs` Ribs

Slices a solid into flat plates, or hangs ribs below an open surface. Gives solid plates and their flat outlines, in order along the direction.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | mesh | **required** | Mesh, surface or solid. |
| `direction` | vector | `[1,0,0]` | The ribs are spaced along this. |
| `spacing` | number | `100` | At least 0.001. |
| `count` | int | `0` | Number of ribs, spread evenly. 0 uses the spacing. 0 to 2000. |
| `thickness` | number | `18` | At least 0.01. |
| `depth` | number | `100` | Height of the ribs below an open surface. Not used for solids. At least 0.01. |

Gives: `plates` list of mesh; `outlines` list of curve (Middle outline of each plate, in the same order)

### `sheet_metal` Sheet metal

Makes a bent metal part from flat faces that meet at edges: draw one side of the sheet as a thin surface, such as an open box. Gives the part with real bends, and the flat sheet it is cut from, with the stretch of the bends worked out. Wire Flat sheet into How it's made and on to Export: the cutting file then has the bend lines on their own layers, with a table for the press brake.

| Input | Type | Default | Notes |
|---|---|---|---|
| `faces` | list of mesh | **required** | Flat faces, connected at their edges, with holes if you like. The metal goes to the back of the drawn side. |
| `thickness` | number | `2` | mm. 0.1 to 30. |
| `radius` | number | `2` | Of the bends, in mm. Often about the thickness. 0 to 500. |
| `k` | number | `0.44` | How deep in the sheet the layer lies that does not stretch. Ask the workshop: 0.33 to 0.5 for steel and aluminium. 0.2 to 0.6. |
| `gap` | number | `0.5` | mm between two sides that meet but are not bent from each other. 0 to 100. |
| `flip` | bool | `false` | Puts the thickness on the other side of the faces. |

Gives: `part` mesh (The bent part); `flat` mesh (For How it's made, or Lay out on sheets); `lines` list of curve (On the flat sheet); `table` list of text (The bends in the order to make them, with angle, direction and place); `size` vector (Of the flat sheet)

### `stock_panels` Panel by sheet size

Tile a rectangle with stock sheets. The last row and column are cut to size. Gaps are clear space between panels.

| Input | Type | Default | Notes |
|---|---|---|---|
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `width` | number | `5750` | At least 0.01. |
| `height` | number | `2500` | At least 0.01. |
| `sheet_width` | number | `1220` | At least 0.01. |
| `sheet_height` | number | `2440` | At least 0.01. |
| `gap` | number | `0` | At least 0. |

Gives: `panels` list of curve; `widths` list of number; `heights` list of number; `count` int

### `timber_joints` Timber joints

Turns the middle lines of a frame into timbers with real joints. Where two cross, both are halved. Where an end meets a side, it gets a tenon that fits in a mortise, held by round pegs. Two ends in one line are spliced. Lines have to meet or cross; those that stay clear of each other are left alone.

| Input | Type | Default | Notes |
|---|---|---|---|
| `lines` | list of curve | **required** | One straight line for each timber. |
| `width` | list of number | `[80]` | One for all, or one for each line. At least 1. |
| `height` | list of number | `[160]` | Size in the Up direction. At least 1. |
| `up` | list of vector | `[[0,0,1]]` | Which way the height points. |
| `tenon` | number | `0.34` | Share of the timber. 0.1 to 0.9. |
| `depth` | number | `0.65` | Share of the timber it goes into. 1 goes right through, more sticks out, 0 leaves tenons away. 0 to 1.5. |
| `square` | text | `"along the timber"` | In braces. Square to the shoulder is how timber machines cut them, and what BTLx files need. One of along the timber, square to the shoulder. |
| `shoulder` | number | `10` | How much narrower the tenon is on both edges. At least 0. |
| `pegs` | int | `1` | In each tenon and splice. 0 to 4. |
| `peg_size` | number | `16` | At least 1. |
| `proud` | number | `4` | -50 to 200. |
| `gap` | number | `0.3` | Play around every joint, in mm. 0 to 5. |
| `splice` | number | `2.5` | In timber heights. 0 leaves the ends straight. 0 to 8. |
| `cut` | bool | `true` | Off: plain timbers, much quicker while you try things. Draft mode does this by itself. |

Gives: `timbers` list of mesh (One solid for each line, in the same order); `pegs` list of mesh; `points` list of point (Where the joints are); `kinds` list of text (The kind of each joint); `count` int (Number of joints)

### `tube_joints` Tube joints

Gives every line a round tube whose ends fit the tubes they meet. A tube that ends on another gets a saddle cut, two that end together get a mitre, and where more come together each fits round the ones before it. With How it's made and Export you also get paper templates to wrap round the tube and cut along.

| Input | Type | Default | Notes |
|---|---|---|---|
| `lines` | list of curve | **required** | Straight lines that meet. A tube is cut where its line ends on another one. |
| `diameter` | list of number | `[48.3]` | One for all, or one for each line. 1 to 2000. |
| `wall` | list of number | `[3]` | mm. 0 is a solid bar. 0 to 500. |
| `mitre` | bool | `true` | Where two equal tubes end together. Off: one runs through and the other is cut round it. |
| `sides` | int | `32` | 8 to 120. |

Gives: `tubes` list of mesh; `lengths` list of number (To saw off, up to the longest point of each cut); `templates` grid of curve (Flat papers to wrap round each tube, for its first and last end. Nothing for a flat end)

### `unfold_mesh` Unfold with tabs

Unfolds any mesh into flat pieces for paper, card or sheet metal, seen from outside, in as few pieces as it can find. Every cut has the same number on both sides, and a tab to glue on one of them. Meshes of a list are cut apart, but numbered together where they touch, so the pieces of Split mesh into pieces can go straight in. Wire Outlines, Holes, Folds and Labels into Lay out on sheets. For strips without tabs and numbers use Unroll flat.

| Input | Type | Default | Notes |
|---|---|---|---|
| `meshes` | list of mesh | **required** | Thin shapes: the outside of the model. At most 4000 faces; a few hundred is pleasant to glue. |
| `tab` | number | `10` | In mm. Tabs get smaller where there is little room. 0 = no tabs. At least 0. |
| `room` | bool | `true` | On: rather makes another piece than a slit too narrow for a tab. Slits so narrow that they close by themselves get none. Off: fewer pieces, more cuts without a tab. |
| `text` | number | `6` | In mm. Numbers get smaller in small faces. 0 = no numbers. At least 0. |
| `max_angle` | number | `180` | Edges that fold sharper than this many degrees are cut. 0 to 180. |
| `max_size` | number | `0` | Pieces get no longer or wider than this, without the tabs. 0 = no limit. At least 0. |
| `min_fold` | number | `1` | Folds flatter than this many degrees are not drawn. 0 to 180. |
| `dash` | number | `0` | Draws the valley folds in Folds as dashes of this length, to tell them apart. 0 = whole lines. At least 0. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | Where the pieces are laid out. Its origin is the lower left corner. |
| `gap` | number | `20` | Space between the pieces. At least 0. |

Gives: `outlines` list of curve (One for each piece, with its tabs); `holes` grid of curve (A row for each piece); `folds` grid of curve (All fold lines, also of the tabs, a row for each piece); `labels` grid of curve (The numbers of the cuts as lines, a row for each piece); `mountain` grid of curve (Fold these away from you); `valley` grid of curve (Fold these towards you); `flat` list of mesh (Each piece as a flat mesh, in the colour of its shape); `label_planes` list of plane (A plane inside each flat piece, for Label as lines); `shape_planes` list of plane (The same spot on the real shape, to write the same number there); `shape_index` list of int (Which mesh of the list each piece came from. 0 is the first); `faces` grid of int (The faces of the mesh in each piece, in the order of the faces of Flat. A list of meshes is counted through); `cut_numbers` grid of int (The numbers beside the cuts, a row for each piece); `cut_planes` grid of plane (Where each of those numbers stands); `report` text

### `unroll` Unroll flat

Lays strips, bent surfaces and folded shapes out flat at true size, seen from outside. Every face keeps its shape and folds along its edges. Where a face would land on another, a new piece starts, so shapes that curve both ways fall apart into several. All shapes of a list are numbered through and laid side by side. Wire Label planes into Label as lines for the numbers, and Outlines, Holes, Folds into Lay out on sheets.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | list of mesh | **required** | Surfaces or meshes. Use the thin surface, not a solid with a thickness. |
| `join` | bool | `false` | On: shapes whose edges touch unroll as one. |
| `max_angle` | number | `180` | Edges that fold sharper than this many degrees are cut. 0 to 180. |
| `max_size` | number | `0` | Pieces get no longer or wider than about this. 0 = no limit. At least 0. |
| `min_fold` | number | `1` | Folds flatter than this many degrees are not drawn. 0 to 180. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` | Where the pieces are laid out. Its origin is the lower left corner. |
| `gap` | number | `50` | Space between the pieces. At least 0. |

Gives: `outlines` list of curve (One for each piece); `holes` grid of curve (A row for each piece); `folds` grid of curve (Fold lines, a row for each piece); `numbers` list of int (1, 2, 3 and so on); `label_planes` list of plane (A plane inside each flat piece); `shape_planes` list of plane (The same spot on the real shape, to write the same number there); `shape_index` list of int (Which shape of the list each piece came from. 0 is the first)

### `waffle` Waffle

Two sets of upright ribs that slot into each other. Works on solids and on open surfaces (the ribs then hang below). Ribs along x are slotted from above, ribs along y from below.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | mesh | **required** | Mesh, surface or solid. |
| `count_x` | int | `8` | Ribs spaced along x. 1 to 200. |
| `count_y` | int | `8` | Ribs spaced along y. 1 to 200. |
| `thickness` | number | `18` | At least 0.01. |
| `depth` | number | `120` | Height of the ribs below an open surface. Not used for solids. At least 0.01. |
| `clearance` | number | `0.5` | Extra slot width. At least 0. |
| `inset` | number | `0` | Distance from the edge to the outer ribs. Shapes with straight sides need some, or there is no room for a slot at the edge. At least 0. |

Gives: `plates_x` list of mesh (Solid ribs spaced along x); `plates_y` list of mesh (Solid ribs spaced along y); `outlines_x` list of curve; `outlines_y` list of curve

## Structure

### `analyse_frame` Beta: Analyse frame

BETA: FOR COMPARING IDEAS ONLY, NOT FOR STRUCTURAL DESIGN. How far a frame of straight bars moves under its loads, and how hard each bar works. Lines join where an end or corner of one lies on another; pieces without a support are refused. It assumes small movements and elastic material. Use is stress from push, pull and bending against the strength of the material; for a pushed bar it also counts buckling together with bending: N / Nb + M / (Mel (1 - N / Ncr)). At 100% this sum is 1, and the use grows evenly with the load. Nb is what a slightly crooked bar carries, by the curves of EN 1993-1-1 (0.34 for steel tubes, 0.49 for other steel and custom), EN 1995-1-1 for timber and EN 1999-1-1 for aluminium. The buckling length runs from joint to joint, twice that for a free end. Buckling of the frame as a whole, swaying included, is a separate result: the buckling factor. Above 10 is comfortable, below 1 it falls down. Real frames reach less than this factor, flat domes much less. Loads count as given, without safety factors, so stay well below 100%, about 65%. About 1000 bars take a second or two; 6000 is the most.

| Input | Type | Default | Notes |
|---|---|---|---|
| `lines` | list of curve | **required** | Middle lines of the bars. A polyline becomes one bar for each piece. |
| `sections` | list of any | `[]` | From Cross section: one, or one for each line. Left empty: a steel tube of 100 x 5 mm. |
| `choose` | text | `"as given"` | one for all, or one per line: Sections is then a list to choose from, and the lightest that keeps the use below Target is taken. One of as given, one for all, one per line. |
| `target` | number | `65` | Highest use in %, when it chooses the sections. 1 to 100. |
| `supports` | list of point | `[]` | Points that are held, on the lines. Left empty: the lowest joints stand on the ground. |
| `support_type` | list of text | `["pinned"]` | pinned: cannot move, can turn. fixed: cannot turn either. sliding: held only up and down. One for all, or one for each support. |
| `joints` | text | `"rigid"` | rigid: welded, bars bend along. pinned: every joint is a hinge, as in a truss, which needs triangles everywhere. One of rigid, pinned. |
| `own_weight` | bool | `true` | Counts the weight of the bars as a load. |
| `line_load` | list of number | `[0]` | Even load on the lines, downwards, in kN per metre of line. One for all, or one for each line. |
| `load_points` | list of point | `[]` | Where forces act, on the lines. |
| `forces` | list of vector | `[[0,0,-1]]` | kN. One for all load points, or one for each. [0, 0, -1] is 1 kN (100 kg) down. |
| `scale` | number | `0` | How much larger the movement is drawn. 0 = automatic, 1 = real. 0 to 1000000.0. |
| `draw_bent` | bool | `false` | Draws the coloured bars in their bent shape. |
| `frame_buckling` | bool | `true` | Finds the load at which the frame as a whole buckles. Off saves up to half of the time. |
| `draw_buckled` | bool | `false` | Draws the coloured bars in the shape in which the frame buckles. Its size means nothing, only its form. |
| `join_crossings` | bool | `false` | Also joins lines that cross halfway. Off: they pass each other like loose braces. |
| `tolerance` | number | `1` | mm. Ends, supports and loads this close to a line are joined to it. 0.001 to 1000. |

Gives: `bars` list of mesh (Every bar with its section, coloured by use: pale = hardly used, yellow = half, red = full, purple = over 100%. Tubes are drawn solid); `summary` text (The result in words, with its limits. Read this first); `lines` list of curve (The bars as lines, cut at every joint. All lists per bar have this order); `bent` list of curve (The bent shape of each bar, drawn larger by the scale); `use` list of number (Use of strength of each bar in %, for Colour by value. 100 is full. The worst of stress, and bending and buckling together); `axial` list of number (Largest force along each bar, kN. Positive pulls, negative pushes); `moment` list of number (Largest bending moment in each bar, kNm); `stress` list of number (Largest stress in each bar, MPa); `sections` list of any (Section of each bar); `line_index` list of int (Which input line each bar comes from, counted from 0); `largest_movement` number (mm); `joints` list of point; `movements` list of vector (Movement of each joint, mm. Wired into a number it gives the distance); `held` list of point (The supports); `reactions` list of vector (What each support gives to the frame, kN); `weight` number (All bars together, kg); `buckling_factor` number (How many times this load the frame as a whole carries before it buckles. Below 1 it fails, above 10 is comfortable. Empty when nothing is pushed); `buckled` list of curve (The shape in which the frame buckles first, one curve for each bar. Only its form counts, not its size); `use_stress` list of number (Use of each bar by push, pull and bending alone, %); `use_buckling` list of number (Use of each bar by its push against its own buckling alone, %. 0 for bars that are pulled); `governs` list of text (What decides the use of each bar: stress, buckling, or bending and buckling together)

### `area_load` Beta: Load on area

Beta. Spreads a load per square metre over the corners of a mesh, for the Load points and Forces of Analyse frame. For comparing ideas only, not for structural design. The corners must lie on the lines of the frame, for example the panels between them.

| Input | Type | Default | Notes |
|---|---|---|---|
| `meshes` | list of mesh | **required** | Meshes or surfaces, such as the panes of a roof. |
| `load` | number | `1` | kN per square metre. Snow is about 1, a floor with people 2 to 5, glass 0.5. -1000000.0 to 1000000.0. |
| `kind` | text | `"weight"` | weight: down, per square metre of the surface itself. snow: down, per square metre seen from above. wind: square to the faces, against their outside. One of weight, snow, wind. |

Gives: `points` list of point; `forces` list of vector (kN at each point); `total` number (All forces together, kN); `area` number (Square metres)

### `section` Beta: Cross section

Beta. The shape and material of a bar, for Analyse frame. For comparing ideas only, not for structural design. Sizes in mm. Material values are typical textbook design strengths: S235 235 MPa, S355 355, C24 14.8 in bending, GL24h 15.4, aluminium 227.

| Input | Type | Default | Notes |
|---|---|---|---|
| `shape` | text | `"round tube"` | One of round tube, square tube, solid round, rectangle, I-beam. |
| `width` | number | `100` | mm. For round shapes the diameter. |
| `height` | number |  | mm, upwards. Left out: the same as the width. |
| `thickness` | number | `5` | mm. Wall of a tube, or web of an I-beam. |
| `flange` | number |  | mm. Thickness of the flanges of an I-beam. Left out: 1.5 times the web. |
| `material` | text | `"steel S235"` | One of steel S235, steel S355, timber C24, glulam GL24h, aluminium 6082-T6, custom. |
| `stiffness` | number |  | MPa. For custom, or to replace the value of the material. Steel 210000, timber 11000. |
| `strength` | number |  | MPa, design value. For custom, or to replace the value of the material. |
| `density` | number |  | kg per cubic metre. For custom, or to replace the value of the material. Steel 7850, timber 420. |

Gives: `section` any (For the Sections input of Analyse frame); `area` number (mm2); `inertia` number (Second moment of area for bending up and down, mm4); `inertia_sideways` number (Second moment of area for bending sideways, mm4); `weight` number (kg per metre); `outline` curve (The outside of the shape, on the ground plane, for Extrude or Sweep. Height runs along y)


## Analysis

### `assembly_centre` Assembly centre of gravity

Mass-weighted centre for closed solids. One uniform density or one per solid in kg per cubic metre. Overlapping volumes count separately.

| Input | Type | Default | Notes |
|---|---|---|---|
| `parts` | list of mesh | **required** |  |
| `density` | list of number | `[700]` |  |

Gives: `centre` point; `weight` number; `weights` list of number

### `goal` Goal

Says what the search for the best settings must improve, for example the least material or the most volume. Connect one number and choose the aim. Limits hold what a design must not break, as true or false values from Compare or Formula. Until you start a search it only reports how good the present design is.

| Input | Type | Default | Notes |
|---|---|---|---|
| `value` | any nesting of number | **required** | What to improve. Several values become one, see Combine. |
| `aim` | text | `"smallest"` | Make it as small or as large as possible, or bring it close to Target. One of smallest, largest, target. |
| `target` | number | `0` | The number to come close to, when Aim is target. |
| `must` | any nesting of bool | `[]` | Conditions that must all be true, such as volume >= 1000. Designs that break one are not allowed. |
| `combine` | text | `"sum"` | How several values become one. One of sum, average, largest, smallest. |

Gives: `score` number (Lower is better); `allowed` bool (Are all limits kept?); `value` number (The one number being improved); `broken` int (How many limits are broken)

### `keep_out` Keep-out zone

Separate objects touching or entering a forbidden volume. Clearance adds a minimum separation in mm.

| Input | Type | Default | Notes |
|---|---|---|---|
| `objects` | list of geometry | **required** |  |
| `zones` | list of geometry | **required** |  |
| `clearance` | number | `0` | At least 0. |

Gives: `allowed` list of geometry; `blocked` list of geometry; `indices` list of int

### `shadow` Shadow on the ground

The shadow that shapes throw on a flat plane, as one flat mesh and as joined outlines. Wire Direction of Sun position into Light; a list of hours gives a list of shadows. The ground under a shape counts as shadow. What lies below the plane is left out. Shadows on other shapes are not drawn.

| Input | Type | Default | Notes |
|---|---|---|---|
| `meshes` | list of mesh | **required** | What throws the shadow. |
| `light` | vector | `[1,1,-1]` | The way the light travels. Direction of Sun position. |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `lift` | number | `10` | Raises the shadow this many mm, so that it shows on top of a ground face. At least 0. |

Gives: `mesh` mesh (The shadow as flat faces); `outlines` list of curve (Largest first); `holes` grid of curve (Places in the sun inside each outline. A row may be empty); `area` number (Square metres)

### `sun_hours` Sun hours

How many hours of direct sun each face of a mesh gets on a day, with the shade of the mesh itself and of obstacles. Colour the mesh with Colour faces. It counts a clear sky and direct sun only: no clouds, no light from the sky or reflected by walls, and it says nothing about heat or energy. Each face is judged at its middle, so use small faces. 2000 faces, 60 moments and 5000 triangles take a few seconds; it stops after 15.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh |  | What the sun shines on, for example the ground divided into small faces. Sun counts on the outside of the faces. |
| `points` | list of point | `[]` | Instead of a mesh: places to look at. |
| `normals` | list of vector | `[]` | Which way each point looks. One for all, or one each. Left out: up. |
| `obstacles` | list of mesh | `[]` | Everything else that gives shade: buildings, trees, canopies. |
| `latitude` | number | `52.4` | Degrees. North is positive, south negative. -90 to 90. |
| `longitude` | number | `4.9` | Degrees. East is positive, west negative. -180 to 180. |
| `time_zone` | number | `1` | Hours that the clock is ahead of UTC in winter: 0 London, 1 Paris, -5 New York. -12 to 14. |
| `daylight_saving` | bool | `false` | Turn on when the hours are in summer time, one hour later. |
| `north` | number | `0` | Degrees that north is turned from the green axis (+Y), anticlockwise seen from above. -360 to 360. |
| `months` | list of int | `[3]` | One or more months. With several dates, the result is the average for one day. |
| `days` | list of int | `[21]` | One or more days of each month. |
| `from` | number | `0` | Hour on the clock, 13.5 is half past one. 0 to 24. |
| `to` | number | `24` | 0 to 24. |
| `step` | number | `30` | Minutes between two looks at the sun. Smaller is more exact and slower. 1 to 240. |
| `lowest` | number | `0` | Leaves out the sun below this many degrees, for hills or a town on the horizon. 0 to 89. |
| `both_sides` | bool | `false` | For open sheets: also counts sun on the back of the faces. |

Gives: `hours` list of number (Hours of direct sun a day, for each face or point); `share` list of number (The same from 0 to 1, where 1 is all the time that the sun is up between the hours given); `points` list of point (Where it was measured); `normals` list of vector; `average` number (Average hours. For a mesh, large faces count for more); `smallest` number; `largest` number; `possible` number (Hours that the sun is up); `to_sun` list of vector (Every position of the sun that was used, as a direction of length 1)

### `sun_path` Sun path

The paths of the sun as lines on a dome over your design: across the day at the solstices, the equinox and the months between, and the loop that each hour makes through the year. With a compass on the ground. Wire Label planes and Labels into Label as lines.

| Input | Type | Default | Notes |
|---|---|---|---|
| `latitude` | number | `52.4` | Degrees. North is positive, south negative. -90 to 90. |
| `longitude` | number | `4.9` | Degrees. East is positive, west negative. -180 to 180. |
| `time_zone` | number | `1` | Hours that the clock is ahead of UTC in winter: 0 London, 1 Paris, -5 New York. -12 to 14. |
| `daylight_saving` | bool | `false` | Turn on when the hours are in summer time, one hour later. |
| `north` | number | `0` | Degrees that north is turned from the green axis (+Y), anticlockwise seen from above. -360 to 360. |
| `centre` | point | `[0,0,0]` |  |
| `radius` | number | `10000` | In mm. At least 0.001. |
| `projection` | text | `"dome"` | flat draws it on the ground as a round chart, with the middle straight up (stereographic). One of dome, flat. |

Gives: `seasons` list of curve (Path on 21 December, 21 March and 21 June. The path in September is nearly that of March); `months` list of curve (Path on the 21st of January, February, April and May. The other months nearly repeat these); `hours` list of curve (Where the sun stands at every whole hour of the clock, through the year); `compass` list of curve (The horizon, with a mark every 10 degrees); `label_planes` list of plane; `labels` list of text (N, E, S, W and the hours)

### `sun_position` Sun position

Where the sun stands at a place, date and hour. Give a list of hours for a whole day. Worked out for the year 2026, to about 0.02 degrees; the same date in another year differs by up to 0.3 degrees. Close to the horizon the air can bend the light more or less than counted on. The horizon is flat: no hills.

| Input | Type | Default | Notes |
|---|---|---|---|
| `latitude` | number | `52.4` | Degrees. North is positive, south negative. -90 to 90. |
| `longitude` | number | `4.9` | Degrees. East is positive, west negative. -180 to 180. |
| `time_zone` | number | `1` | Hours that the clock is ahead of UTC in winter: 0 London, 1 Paris, -5 New York. -12 to 14. |
| `daylight_saving` | bool | `false` | Turn on when the hours are in summer time, one hour later. |
| `north` | number | `0` | Degrees that north is turned from the green axis (+Y), anticlockwise seen from above. -360 to 360. |
| `month` | int | `6` | 1 to 12. |
| `day` | int | `21` | 1 to 31. |
| `hour` | number | `12` | Hour on the clock, 13.5 is half past one. 0 to 24. |

Gives: `direction` vector (The way the light travels, length 1. For Shadow on the ground); `to_sun` vector (Towards the sun, length 1); `altitude` number (Degrees above the horizon. Negative at night); `azimuth` number (Compass direction of the sun in degrees: 0 north, 90 east, 180 south, 270 west); `up` bool (Whether the middle of the sun is above the horizon); `sunrise` number (Hour when the upper edge appears that day. Nothing when the sun stays up or down); `sunset` number (Hour when the upper edge disappears)

### `validate` Validate

Test a condition and pass the value through. A failed check can warn or stop this branch.

| Input | Type | Default | Notes |
|---|---|---|---|
| `value` | any nesting of any | **required** |  |
| `valid` | bool | **required** |  |
| `message` | text | `"Check the design"` |  |
| `stop` | bool | `false` |  |

Gives: `value` any nesting of any; `valid` bool

## Finish

### `colour_by` Colour by value

Gives each item a colour from a gradient, according to its number. Meshes and copies keep their shape; closed curves and surfaces become coloured faces. One value per item, in the same order.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | any nesting of geometry | **required** |  |
| `values` | any nesting of number | **required** |  |
| `low` | number |  | Value for the first colour. Left out: the lowest value. |
| `high` | number |  | Value for the last colour. Left out: the highest value. |
| `palette` | text | `"viridis"` | One of viridis, magma, sunset, ocean, forest, terracotta, timber, heat, spectrum, greys, custom. |
| `colours` | list of color | `["#1f4e79","#f2efe6","#c0392b"]` | Two or more colours for the custom palette. |
| `steps` | int | `16` | Number of different colours, so only this many materials are made. 1 to 64. |
| `reverse` | bool | `false` |  |

Gives: `geometry` geometry (Same order and grouping as the input); `colours` color (The colour of each item)

### `colour_faces` Colour faces

Colours the faces of one mesh by a number for each face, such as hours of sun, and draws a key that says what the colours mean. Faces of one colour stay together as one mesh, so SketchUp stays quick. For separate shapes use Colour by value.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |
| `values` | list of number | **required** | One number for each face, in face order. |
| `low` | number |  | Number at the start of the colours. Left out: the lowest value. |
| `high` | number |  | Number at the end of the colours. Left out: the highest value. |
| `steps` | int | `10` | How many colours. Each one becomes a material. 1 to 32. |
| `palette` | text | `"sunset"` | One of viridis, magma, sunset, ocean, forest, terracotta, timber, heat, spectrum, greys, custom. |
| `colours` | list of color | `["#1f4e79","#f2efe6","#c0392b"]` | Two or more colours for the custom palette. |
| `reverse` | bool | `false` |  |
| `key_plane` | plane |  | Where the key starts; it runs along x. Left out: in front of the mesh. |
| `key_width` | number | `0` | In mm. 0: as wide as the mesh. At least 0. |
| `unit` | text |  | Written behind the last number of the key, for example hours. |

Gives: `meshes` list of mesh (One for each colour that occurs); `key` list of mesh (A row of coloured tiles); `key_text` list of curve (The numbers below the tiles, as lines); `colours` list of color (Colour of each face)

### `colour_from_numbers` Colour from numbers

Makes a colour from red, green and blue, or from hue, strength and lightness. Every different colour becomes a material in SketchUp.

| Input | Type | Default | Notes |
|---|---|---|---|
| `from` | text | `"red, green, blue"` | One of red, green, blue, hue, strength, lightness. |
| `red` | number | `200` | 0 to 255. |
| `green` | number | `120` | 0 to 255. |
| `blue` | number | `60` | 0 to 255. |
| `hue` | number | `25` | Place on the colour wheel in degrees: 0 red, 120 green, 240 blue, 360 red again. |
| `strength` | number | `60` | 0 is grey, 100 is the pure colour. 0 to 100. |
| `lightness` | number | `50` | 0 is black, 50 the colour itself, 100 white. 0 to 100. |

Gives: `colour` color

### `colour_to_numbers` Colour to numbers

Takes a colour apart: red, green and blue, and also hue, strength and lightness. Of a material it reads the colour.

| Input | Type | Default | Notes |
|---|---|---|---|
| `colour` | color | **required** |  |

Gives: `red` int (0 to 255); `green` int (0 to 255); `blue` int (0 to 255); `hue` number (0 to 360 degrees. A grey has 0); `strength` number (0 to 100); `lightness` number (0 to 100)

### `gradient` Gradient colour

A colour for each number between 0 and 1.

| Input | Type | Default | Notes |
|---|---|---|---|
| `t` | number | `0.5` |  |
| `palette` | text | `"viridis"` | One of viridis, magma, sunset, ocean, forest, terracotta, timber, heat, spectrum, greys, custom. |
| `colours` | list of color | `["#1f4e79","#f2efe6","#c0392b"]` | Two or more colours for the custom palette. |
| `steps` | int | `16` | Number of different colours. 1 to 64. |

Gives: `colour` color

### `material` Material

A material that reflects or gives light: metal, glass, gloss, matt or a lamp. Wire it into the material of an Output or into Set colour. SketchUp shows reflections when an environment is on. Light shows in Enscape, not in SketchUp itself.

| Input | Type | Default | Notes |
|---|---|---|---|
| `name` | text |  | Its name in SketchUp. Empty uses the colour. |
| `colour` | color | `"#b8bcc0"` |  |
| `kind` | text | `"brushed metal"` | Own values uses the three numbers below. One of polished metal, brushed metal, glass, water, light, glossy, satin, matt, own values. |
| `metal` | number | `0` | 0 is not metal, 1 is metal. 0 to 1. |
| `rough` | number | `0.5` | 0 is a mirror, 1 is chalk. 0 to 1. |
| `see_through` | number | `0` | 0 is solid, 100 is invisible. 0 to 100. |
| `glow` | number | `0` | How bright it is in Enscape, in cd/m2. 5000 is a bright lamp cover, 50000 a strong LED. 0 gives no light, or 5000 for the kind light. 0 to 1000000. |
| `light` | color |  | Leave out to use the colour. #fff8dc is warm white. |

Gives: `material` color

### `output` Output

Sends geometry to SketchUp. Use one Output per kind of part, so each gets its own name, material and tag.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | any nesting of geometry | **required** |  |
| `name` | text | `"Part"` |  |
| `material` | color |  | A colour (#rrggbb) or the name of a material in the model. |
| `tag` | text |  |  |
| `see_through` | number | `0` | For glass: 0 is solid, 100 is invisible. Needs a colour. 0 to 100. |
| `enabled` | bool | `true` |  |

Gives: `part` any

### `set_colour` Set colour

Gives geometry one colour or material. Closed curves and surfaces become coloured faces.

| Input | Type | Default | Notes |
|---|---|---|---|
| `geometry` | geometry | **required** |  |
| `colour` | color | `"#c8a26a"` | A colour (#rrggbb) or the name of a material in the model. |

Gives: `geometry` geometry

### `soften` Soften edges

Hides the edges between faces that meet at less than the given angle, so curved shapes look smooth. 0 shows every edge, 180 hides them all, which keeps small or far away things from turning black.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |
| `angle` | number | `30` | Degrees. 0 to 180. |

Gives: `mesh` mesh

### `texture_mapping` Texture mapping

Apply an existing textured SketchUp material by name. Set the origin, tile size in mm and angle. Faces edge-on to the mapping plane keep default mapping. Connect directly to Output.

| Input | Type | Default | Notes |
|---|---|---|---|
| `mesh` | mesh | **required** |  |
| `material` | text | **required** |  |
| `plane` | plane | `{"origin":[0,0,0],"normal":[0,0,1]}` |  |
| `width` | number | `1000` | At least 0.1. |
| `height` | number | `1000` | At least 0.1. |
| `angle` | number | `0` |  |

Gives: `mesh` mesh
