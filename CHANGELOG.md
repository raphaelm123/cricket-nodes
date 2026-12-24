# What changed in Cricket

Newest first. The node names are the ones you see on the canvas; [docs/NODES.md](docs/NODES.md) describes them all.

## 0.9.3
- Placing an *Output* with nothing connected no longer makes the rest of the model disappear.
- `6000, 0, 0` typed in one of the three boxes of a point or direction fills them all. Before, it was ignored without a word.
- A decimal comma works: `1,5` is one and a half. A box flashes red when it cannot use what you typed.

## 0.9.2
- A guide for the first ten minutes, with a picture for every step: [docs/FIRST_STEPS.md](docs/FIRST_STEPS.md).
- Exact cuts in rounded shapes are many times faster, and no longer leave a gap where a hole has many narrow sides. The smoother
  files of *Branching canopy* take about half a minute; before, they could not be finished in time.
- A new *Surface from formula* starts with hills instead of a flat sheet.
- In drawings, the inside of a tube is no longer called a hole of more than a metre deep.
- Forms on GitHub to report a problem or an idea.

## 0.9.1
- Cricket now has a licence: MIT.
- A SketchUp older than 2027 now says that Cricket needs 2027 or newer, instead of showing an error at the start.
- The window where you allow a Ruby script says next to the button what an allowed script can do on your computer.
- A component whose parts have a tag can be saved as a file of its own and used in another model. SketchUp refused that before.
- *Pipe* and *Bend along curve* no longer run through themselves in tight bends and sharp corners. Where there is no room, the
  node says where, and *Pipe* also says which radius does fit.
- Drawings no longer show the shadows of the model, which were cut off at the edge of each view.
- *Field to solid* follows thin round bars without ridges, and warns with the step size that would do.
- Parts are packed as tightly on a busy computer as on a quiet one. Before, that could cost a sheet more.
- Cricket lets go of a model once you open another one.
- Every example says in a sentence or two what it shows.
- This list of changes, and tests that run by themselves on GitHub, on Windows and Linux.

## 0.9.0
- **Finer than the model:** *Export* works the recipe out once more in smaller steps, for smoother 3D prints and STEP files.
- Free curves in cutting files become arcs that run into each other, and round faces are truly round in STEP.
- An icon for every node, and all nodes on a few pages, as a PDF and as images.
- Plates with hundreds of holes are worked out many times faster. LayOut no longer stops on tiny arcs.
- New example: *Sun shelter*. [docs/PROJECTS.md](docs/PROJECTS.md) lists ideas for things to make.

## 0.8.0
- **More ways of making:** layers for a CNC router, *Sheet metal*, *Bent tube or wire*, *Tube joints*, *Mould in two halves*, *Hot wire cut*,
  *Sewing pattern*, *Assembly steps* and *Drilling template*.
- *Export* also saves STEP, BTLx and stickers with QR codes.
- *Follow Me* and *Copy Along* use the procedural tools of SketchUp 2027.
- Flatten, graft, simplify and reverse on any input or output.
- Example scripts, and **My scripts** for your own. A script that runs too long is stopped with everything it started.
- New example: *Tube table*.

## 0.7.0
- **Match the lists:** a button on the node that complains about lists of different lengths.
- Tables from Excel or CSV: *Table from a file* and *Column of a table*.
- More tools for curves, shapes, lists and text, such as *Cut corners*, *Split curve*, *Skew* and *Split text*.
- *2D slider*, *Push button*, notes on the canvas, and *Everything on a tag*.
- Play a slider, and save pictures of it for a film.
- New example: *Trees from a table*.

## 0.6.1
- Formulas, number rows, curves, surfaces and bending that you choose by picture, with *Ready-made formula* and its family.
- **Measure:** nodes for sizes, heights, gaps, slopes, nearest points and quantities.
- Parts with many round holes export about three times faster.
- *Twist*, *Bend* and the like divide plain shapes first, so a box no longer breaks.
- New example: *Tower that measures itself*.

## 0.6.0
- **From model to workshop:** *How it's made*, *Dimension*, *Part drawings*, *Drawing sheet* and *Export*, with parts lists and bolts.
- **Ruby script:** a node with your own code. Select nodes and press Ctrl + M to use them as one node; *Repeat a node* runs one again and again.
- Exact cutting with *Subtract solids*, *Join solids*, *Overlap of solids* and *Drill holes*, and *Timber joints*.
- Folding, growth, terrain and towns, sun and shadows, star patterns, mazes and things that fall into place.
- *Goal* searches for the best slider values. Draft (Ctrl + Shift + D) shows a light version of a heavy recipe. Bake makes ordinary geometry.
- *Material*: metal, gloss, glass, and lamps that give light in Enscape.
- Switch nodes off with Ctrl + E and hide wires with Ctrl + H.
- Smoother meshes from *Field to solid*, and *Smooth shape* melts away bumps.
- 24 new examples, from an organiser box to a city district.

## 0.5.0
- *Round edges* rounds or chamfers any solid.
- *Cutting file* saves DXF or SVG with true circles and arcs.
- *Picture* uses an image for hole sizes, a relief or outlines.
- *Profile editor*, saved settings, and a list of fitting nodes when you click an input.
- *Analyse frame* (beta) shows how hard each bar of a frame works.
- Six new examples, such as *Pleated vase* and *Laser cut plate*.

## 0.4.0
- *From the model* uses things you already drew in SketchUp, and *Wrap* puts a tight skin around them.
- Form finding: *Hang, stretch or inflate*, *Smallest surface* and *Make panels flat*.
- *Unroll flat*, *Label as lines* and *Lay out on sheets* for cutting.
- *Fit module to surface*, and *Merge flat faces*, *Even out mesh* and *Simplify mesh* for cleaner meshes.
- See-through materials on an output, and five new examples, such as *Hanging pavilion*.

## 0.3.1
- The *Lattice bracket* example is ten times larger, the size of a table.

## 0.3.0
- **Fields:** blend, cut, hollow, morph and fill shapes with a lattice. New example: *Lattice bracket*.
- Any input can be shown in Entity Info as a control.
- Curves can be edited in a small window, without the canvas.
