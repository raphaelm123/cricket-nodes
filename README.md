# Cricket

A visual node editor that works in SketchUp 2027, in the spirit of Grasshopper. You connect nodes into a *recipe*. The recipe lives inside a
normal SketchUp component and rebuilds it whenever a value changes. AI assistants such as Claude can build and edit the same
recipes through the MCP server. That is optional: everything can be done by hand, and nothing in the plugin needs an AI or the internet.

[![Shapes made with Cricket: a sweep, a spiral stair, an unfolded paper animal, a Voronoi bridge, hills with houses and a wavy fence](docs/cricket_film.webp)](https://github.com/raphaelm123/cricket-nodes/releases/download/v0.10.0/cricket_film.mp4)

*A short part of the film about Cricket. [Download the whole film](https://github.com/raphaelm123/cricket-nodes/releases/download/v0.10.0/cricket_film.mp4): 87 seconds with sound, 10 MB.
All shapes were calculated by Cricket and rendered in Blender.*

![The floating garden](docs/floating_garden.jpg)

*Floating garden: 54 kinds of nodes in one recipe. A rock from a formula, a bloom in golden angles, a star floor, grown trees,
a flock of paper birds and a ribbon of light. Its three saved settings open and close it. (Set the background dark for this look.)*

![A city district made by one recipe](docs/city.jpg)

*One recipe: 49 blocks with furnished towers, 13.6 million faces on screen, 29,500 stored. The file is 2.8 MB.*

![A timber canopy with real joints](docs/timber_canopy.jpg)

*Timber canopy: half laps and pegged tenons that follow the sliders, with drawings of every part ([the pack](docs/timber_canopy_pack)).
Not checked for strength, wind or snow. The joints have different angles, so cut them with templates or on a CNC joinery machine.*

Needs SketchUp 2027, because it uses the Procedures API that is new in that version. An older SketchUp shows a message and leaves Cricket off.
Tested on Windows only.

## Install
1. Download the `.rbz` file from [Releases](https://github.com/raphaelm123/cricket-nodes/releases), or build it: `python tools/package.py` puts it in `dist/`.
2. SketchUp > Extensions > Extension Manager > **Install Extension**, and pick that file.
3. **Extensions > Cricket** (or the toolbar) opens the canvas. **Examples** holds finished models to take apart.

**No Cricket in the Extensions menu?** The file is not signed, and SketchUp can be set to leave such extensions out. In the Extension
Manager open the settings (the gear) and change *Identified Extensions Only* to *Approve Unidentified Extensions*. Start SketchUp
again and choose Cricket in the list it shows. That way you still decide about every other extension yourself.

**New here?** [First steps](docs/FIRST_STEPS.md) builds a fence in ten minutes, with a picture for every step. You also find it in
SketchUp under **Extensions > Cricket**, beside **Report a problem**.

A file with Cricket components opens anywhere. Without the plugin the shapes stay, but cannot be adjusted.

## Use it
- **Sliders without the canvas:** select the component and open **Controls** in Entity Info.
- **Curves without the canvas:** a *Curve editor* node that is shown in Entity Info gets a button there. It opens a small
  window where you drag, add and remove the points. Try it on the tower, the Voronoi screen and the stadium.
- **Any input as a control:** right-click an input on the canvas (or use the pin in the details) > **Show in Entity Info**.
  Cricket adds a fitting slider, checkbox, choice or colour with the present value.
- **Only the controls that matter:** right-click a control > **Show only when…**, and *Roof cover* is in Entity Info only while *Roof* is
  on. It works for the save buttons too. A hidden control keeps its value.
- **Exact sizes:** in the details of a slider, switch on **As a number box**, and Entity Info has a box to type in instead. Try it on
  *Shelf with drawings*. A length can be larger than the slider's *Max*; a number of things stops there. On the canvas you can always
  click the number of a slider and type.
- **Handles in the model:** drag a size on the shape itself. They are off until you want one: in the details of a slider, switch on
  **Handle in the model**. Then press **Handles in the model** in Entity Info and drag, or click a handle and type. Cricket finds the place,
  also for sizes inside the shape such as a board, a corner radius or a hole, and an angle goes along its bend. Or choose the point yourself.
  Try it on *Shelf with drawings* and *Laser cut plate*.
- **Saved settings:** *Save settings* under Controls (or **Saved** on the canvas) keeps all present values under a name. Each one
  becomes a button. Try *Pleated vase*: one recipe, three shapes.
- **Rounded edges:** *Round edges* rounds or chamfers any solid, all edges or only those near a point or curve. Where the radius
  does not fit, it uses the largest that does and says so. See *Rounded step stool*.
- **Formulas without typing:** *Ready-made formula* does sums such as slopes, arches, stairs, gaps and weights. *Numbers in a pattern*,
  *Ready-made curve*, *Ready-made surface* and *Reshape* do the same for number rows, curves, surfaces and bending. Choose one by its
  picture; its inputs then get plain names such as *Width* or *Slope*.
- **Measuring:** the **Measure** nodes give sizes, heights, gaps, slopes, bend radius, the point at so many mm along a line, the nearest
  point and where a line meets a shape. *How much of it* adds up areas, volumes and weights, and *Text with numbers* writes them down.
  See *Tower that measures itself*.
- **Tables from Excel or CSV:** drop the file on the canvas, then take out columns with *Column of a table*. A copy stays in the recipe.
- **Lists of different lengths:** the node that complains has a button **Match the lists**.
- **Changing a list on the spot:** right-click an input or output and choose *Flatten*, *Graft*, *Simplify* or *Reverse*. A letter beside
  the port shows that it is on.
- **Seeing what a node makes:** **Show** highlights the selected nodes, or every node, in SketchUp, with the position in the list beside
  each item if you want.
- **Playing a slider:** the small triangle under a slider runs it up and down. Right-click > **Save pictures of it playing** makes a row of
  pictures for a film. *2D slider* changes two numbers at once and *Push button* gives the next variant.
- **Turned shapes:** *Profile editor* draws an outline you can wire straight into *Revolve*. A *Curve editor* gives numbers instead.
- **Patterns from an image:** *Picture* takes a PNG or JPG (button, or drop it on the canvas). Use it for hole sizes, a relief
  or outlines. It keeps a small copy inside the model, so the file may move.
- **Laser cutting:** *Cutting file* saves a DXF or SVG with true circles and arcs. SketchUp stores a circle as short edges, but their
  corners lie on the real circle, so it can be found again. That also works for parts drawn with SketchUp's own tools:
  *From the model* > *Lay out on sheets* > *Cutting file*. See *Laser cut plate*. *Box with finger joints*, *Waffle* and *Ribs*
  make parts that slot together, and *Cut width* on *Cutting file* makes up for what the laser or cutter takes away.
- **Which node fits here?** Click an input, or its name, for a list of what can be connected: nodes already in the recipe first.
- **Structure (beta):** *Analyse frame* shows how hard each bar of a frame works and how far it moves. For comparing ideas, not for
  structural design: joints, shear, vibration and most rules of the building codes are not checked. See *Canopy that shows its forces*.
- **Attractor curve:** *Drawn curves* > *Curve attractor* > *Curve editor* > any size. See the example of that name.
- **Things already in your model:** add *From the model*, select groups, faces, lines or guide points in SketchUp and press
  **Use selection**. The recipe follows them when they move, change or are deleted. Take things out one by one in the details,
  or switch *Follow* off to keep the shapes without the originals. With *Wrap* this gives a tight skin around anything.
- **Everything on a tag:** choose a tag and *Everything on a tag* uses all that is on it, at the top level of the model. Draw something new on that tag and
  it joins in by itself. A name such as *Post\** narrows it down.
- **Your own furniture and modules:** wire **Components** of *From the model* into *Place copies*. Cricket then places the real
  component, with its materials. Edit it once and every copy follows.
- **Fields**, in the manner of nTop: blend, cut, hollow, morph and fill shapes with a lattice. Wire in any solid, curve or
  point, and end with *Field to solid*. The lattice bracket shows it.
- **Form finding:** *Hang, stretch or inflate* lets a net find its own shape, for shells, sails and cushions. *Smallest surface*
  gives soap films and *Make panels flat* makes panels you can cut from sheet. See the hanging pavilion.
- **Cutting:** *Unroll flat*, *Label as lines* and *Lay out on sheets* turn a shape into numbered parts. See the numbered strips.
- **Modules on a surface:** *Fit module to surface* bends one tile into every cell of a surface.
- **Cleaner meshes:** *Merge flat faces*, *Even out mesh* and *Simplify mesh*. **See through** on an output makes glass.
- **Canvas:** double-click the background to search for a node, drag from port to port to connect. Right-click > **Add a note** to write on it.
- **Your own lines:** double-click a component that uses *Drawn curves* and draw inside it. The duct and
  the timber passage then follow your line, and the Voronoi screen changes its cells along it.
- **Copies** share their settings. Right-click > **Make Unique** gives one its own settings, or ask Claude for a variant.
- A mistake in a recipe turns the node red and keeps the last good shape.

## From model to workshop
![The wave lounge, a plywood bench that grows into a canopy](docs/wave_lounge.jpg)

*One drawn curve shapes this bench. `docs/wave_lounge_pack` holds what one press on Export saved: 17 cutting files for the plywood, the saw
list, 3D print files, a parts list and ten pages of drawings.*

![The sun shelter, made in six ways](docs/sun_shelter.jpg)

*Sun shelter: arches from a tube bender, sawn battens, laser-cut screens, folded planters, ribs from a CNC router, and 3D printed
grips and lamps. One press on Export saves the files for every machine; `docs/sun_shelter_pack` holds them, without the large STEP and LayOut files.
Not checked for strength, wind or snow.*

Four nodes at the end of a recipe, or **Fabrication pack** in the right-click menu, which can place them for you:
1. *How it's made*: cut from sheet, milled on a CNC router, sawn from bars, 3D printed, or made by others. One node per way. It warns when a part does not fit
   on the sheet or bar you buy.
2. *Dimension*: press **Pick points** and click two corners, middles or centres of holes. The size follows when the model changes.
3. *Part drawings* and *Drawing sheet*: every different part laid flat with its sizes, and views of the whole. The page is shown on the
   node; enlarge it and drag the views where you want them.
4. *Export*: one button, also in Entity Info, saves one new folder: DXF or SVG, saw list, STL and 3MF, STEP, BTLx, parts list, stickers with
   QR codes, and the drawings in LayOut and PDF. LayOut can turn them into DWG.

Making things in other ways:
- **CNC router:** a layer for each depth, such as `POCKET_9MM` and `DRILL_8MM`, and room for the bit in inside corners.
- **Sheet metal:** flat patterns that allow for the stretch in the bends, with bend lines and a bending table.
- **Tube and wire:** *Bent tube or wire* gives the bending table. *Tube joints* cuts tube ends to fit, with paper templates to wrap round
  the tube. See *Tube table*.
- **Timber:** *Timber joints* saves a BTLx file for joinery machines.
- **Moulds, foam and fabric:** *Mould in two halves* finds the best split and shows where a shape gets stuck. *Hot wire cut* gives the
  path for both ends of the wire. *Sewing pattern* adds seam allowance and notches.
- **Putting it together:** *Assembly steps* shows the order, and *Drilling template* makes a small jig to print.

Cricket makes no G-code: that depends on the machine and its tools. Check every file in the program of the machine before you cut.

These nodes wait while you move a slider and catch up when you stop. See *Wave lounge* and *Shelf with drawings*.

## Write your own node
*Ruby script* (Maths > Write your own) is a node with your own code, inputs and outputs. It can call every other node. A script can do
anything you can do on your computer, so scripts in a recipe from somebody else, or written by Claude, do not run until you have opened
them, read them and pressed **Allow**. Only allow what you understand or whose maker you trust. Python does not work inside SketchUp.

**Start from a script** in the window has nine examples, from a spiral stair to a maze. **Save in My scripts** keeps as many of your own
as you like, for every recipe. A script that runs too long or fills the memory is stopped.

Ideas for things to make, with the example to start from: [docs/PROJECTS.md](docs/PROJECTS.md).
All nodes on ten pages, with an icon and one line each: [docs/Cricket nodes.pdf](docs/Cricket%20nodes.pdf), or as [images](docs/cricket_nodes).

## New in 0.9
- **Finer than the model:** *Export* works the recipe out once more in smaller steps, so 3D prints and STEP files are smoother than what
  you see in SketchUp, and details too small for SketchUp come out right. The model itself stays light.
- **Flowing curves in cutting files:** free curves become arcs that run into each other, instead of hundreds of short lines.
- **Round is round in STEP:** cylinders, cones, balls, rings and turned shapes are real round surfaces for a CAD program.
- **An icon for every node**, on the canvas, in the node list and in the search.
- Plates with hundreds of holes are worked out many times faster. New example: *Sun shelter*.

Earlier versions, and what 0.9.1 and 0.9.2 repair: [CHANGELOG.md](CHANGELOG.md).

## Connect Claude (optional)
Keep `cricket/`, `mcp/` and `tools/` side by side in a permanent folder, then:

    claude mcp add --scope user cricket -- python "C:\path\to\cricket\mcp\cricket_mcp.py"

Needs Python with `mcp` 2.x (`pip install "mcp>=2"`). SketchUp must be open with the plugin installed. Without it Claude
can still check recipes and draw pictures, if Ruby, numpy and Pillow are installed.
The bridge listens on this computer only, needs a token that changes at every start, and cannot run code.

## Folders
| | |
|---|---|
| `cricket.rb`, `cricket/` | the plugin: `core` engine, `geom` geometry, `nodes` library, `su` SketchUp side, `ui` canvas, `examples` |
| `mcp/` | MCP server |
| `docs/NODES.md` | every node with its inputs and outputs |
| `docs/RECIPES.md` | how to write recipes |
| `tools/package.py` | builds the `.rbz` |
| `tools/find_names.py` | looks for Windows user names in the models in `docs` |
| `test/` | `ruby test/<name>_test.rb`, `python test/mcp_test.py`, `node test/ui_check.mjs`, `python test/cutting_check.py file.dxf` |

## Known limits
- *Cut shapes* cuts one solid with another through fields: good for soft shapes, but details smaller than about two steps get
  lost. *Subtract solids* and *Drill holes* are exact. Drill last, after *Field to solid*.
- Timber joints and other exact cuts take time: about 9 s for the 78 joints and cuts of *Timber canopy*. Draft leaves them away.
- SketchUp needs about 0.1 ms to write a face, so 10 000 different faces take one to three seconds per change. Copies are nearly
  free to store, but SketchUp still has to draw them. Measured with the city on a computer with 16 GB:

  | Blocks | Faces on screen | Objects | One slider step | One picture |
  |---|---|---|---|---|
  | 9 | 5 million | 0.2 million | not measured | 0.6 s |
  | 49 | 13 million | 0.6 million | 13 s | 2 s |
  | 121 | 32 million | 1.3 million | 21 s | 5 s |
  | 289 | 74 million | 3.0 million | 55 s | 8 s |

  With 9 blocks (5 million faces) a picture takes half a second. Use Draft while you work on anything heavier.
- SketchUp keeps memory for every change so that you can undo it, with or without Cricket: about 5 MB each time 700 faces are written
  again. **Extensions > Cricket > Save, Close & Reopen** can free part of it, and clears the undo history of that model. Starting SketchUp
  again frees all of it.
- **One undo for heavy changes** in the same menu is an experiment that makes this growth much smaller. Changes one after another to the same heavy
  component then share one undo step, so Ctrl+Z goes back to the start of the series. It is off until you switch it on, and each time SketchUp
  starts. Try it on a saved copy first.
- *Soften edges* at 180 keeps small or far away parts from turning black.

## Helping
See [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence
Cricket is free to use, change and share, also in paid work, under the [MIT licence](LICENSE). Keep the copyright notice with copies
of Cricket. What you make with it is yours.

## Names
SketchUp and LayOut are trademarks of Trimble Inc. Grasshopper and Rhino are trademarks of Robert McNeel & Associates. Cricket is an
independent project: it is not made, checked or supported by either company.
