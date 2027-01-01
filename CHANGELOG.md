# What changed in Cricket

Newest first. The node names are the ones you see on the canvas; [docs/NODES.md](docs/NODES.md) describes them all.

## 0.10.0

- **Heavy changes.** Ordinary editing remains the default. On a saved test copy, choose Extensions > Cricket > One undo for heavy changes (experimental). Consecutive changes to the same heavy component can share a single undo, with any control in Entity Info and with sliders, lists and switches on the canvas. Ctrl+Z goes back to the start of that series. The individual steps are lost. A value that gives an error ends the series: Cricket accepts it and shows the error, and Ctrl+Z goes back to the setting before. A change that is quick by itself can take longer in such a series, because everything that differs from its start is drawn again. Saving does not end the series, and neither does SketchUp's autosave. Handles in the model keep their existing behavior.
- **Returning to a setting.** Cricket counts the geometry inside output parts, keeps the current calculation and favors the previous setting. After undo or redo, also of a change in Entity Info, it can reuse matching parts from a recent build.
- **Animation.** Cricket rolls back each temporary picture after writing it. A value that gives an error in a node does not stop the export. If drawing or saving a picture fails, the export stops and keeps the pictures already written.
- **Large models.** Normal edits that replace large amounts of geometry can still grow SketchUp memory use. Save, Close & Reopen asks before overwriting the current file and clearing all undo and redo history. You may still need to restart SketchUp.

## 0.9.9

- **Right-click shows one menu.** In a window that was not maximised, the browser's own menu could open on top of the canvas menu.
- **Large models and memory.** Repeated changes to complex geometry can increase SketchUp memory use even when the file stays small. Cricket warns once per session when it detects high memory use. Save your work and restart SketchUp to free memory.
- **Clean up a model.** Extensions > Cricket > Purge unused components asks before removing unused definitions across the entire model, including unplaced recipes. This can reduce file size.
- **Find and inspect nodes.** Search recognises more names and typos. Inspect recipe shows drawing times and the slowest parts. The canvas has optional timing colours, elbow wires and geometry previews.
- **Start a recipe.** Browse example graphs, follow a first project or opt into local recovery copies.
- **Edit large recipes.** The canvas skips layout for offscreen nodes and batches pan updates. Slider previews reuse box corners.
- **New nodes and stability.** See [the 22 new nodes](docs/NEXT_NODES.md). Removing a node keeps unrelated wires, incomplete script shapes no longer break later runs, and the evaluator limits older cached results.
- **Five large examples are easier to read.** Football stadium (471 nodes, now 298), Branching canopy (289, now 188), Sun shelter (252, now 200),
  Platform stair (161, now 143) and Timber canopy (126, now 92). Steps that were written out several times are now nodes of their own, and the nodes sit
  in collapsed groups with a name. The models, parts lists and drawings are exactly the same as before.

## 0.9.8
- **Sliders keep moving.** SketchUp stands still while it works, and the slider with it. A recipe that takes longer than 0.1 s now waits until you let
  go, on the canvas and in Entity Info, and is then worked out once. Before, Entity Info worked out every step in between. In Entity Info the whole
  drag is one undo step. Quicker recipes still change while you drag. In Entity Info this is for Windows.
- **Parts list on click.** A Parts list no longer works itself out after every change. Press **Work out the list** on the node. After a change it is empty
  until you press again, so you never read an old list. Drawings and exports still work out a fresh one, and a list that an Output shows
  in the model is always up to date.
- **Quicker holes.** Drill holes, and cutting with simple shapes, use a compiled file that comes inside the .rbz (Windows). Nobody installs
  anything. The result is the same to the last digit. On a Mac, or when the file is blocked, Cricket does it in Ruby as before.
- **Quicker joining, cutting and overlapping of solids**, in the same compiled file and with the same result. SketchUp's own solid tools are only
  asked when the result has a gap.
- **Quicker lists and files.** The Parts list, Part drawings and How it's made work out each part once instead of three times.
- **Large recipes open on the canvas.** A recipe of thousands of nodes left the start screen in view; now it opens in seconds.
- **Collapse a group.** The arrow on a group makes it one small box with its name and its number of nodes; the arrow, or a double-click, opens it again.
  Ctrl+K does the same for the selection, or for every group when nothing is selected. The box shows errors inside. The recipe, the result and the
  places of the nodes stay the same, and it is saved with the recipe. With every node in a collapsed group you get an overview of the whole recipe.
- **Moving around a large recipe is quicker.** The canvas no longer paints what is outside the window.
- **Files always have full detail.** With Draft on, drawings, exports, cutting files and the Fabrication pack were made of the light version. Now
  they are made of the whole recipe, and the model stays a draft.
- **Twelve new nodes.** Align, Distribute, Fit to size and Apply transform; Group by key, Clean list and Look up in a table; Minimum clearance and
  Repair mesh; 3D text, solid letters in a TrueType font of your computer; Data gate, which leaves a slow part out until you switch it on, and Freeze,
  which keeps an earlier result. Drawings, files and exports always calculate everything, also behind a gate or a freeze. Bake asks you to switch them first.
- **Switch and Pick work out only the branch that is chosen.** With a list of conditions everything is worked out, as before.
- **Quicker after every change.** What the canvas says about results that did not change is remembered, and a large recipe is read once instead of five times.
- **Where the time goes.** Point at the status line of the canvas: calculating, drawing in SketchUp, the rest, and whether the C++ part is on.
- Parts made of many separate lines, such as the views of a drawing in the model, are placed about twenty times faster.
- Undo on the canvas keeps only the nodes that changed, so moving a node in a very large recipe is quicker.
- **Updating.** The compiled file has its version in its name, so an update also arrives while SketchUp still uses the old one.
- *Bend*, *Twist* and *Taper* refuse an impossibly small height at once instead of after many seconds.
- **Drawings are complete or not made.** When an Output has an error, a Drawing sheet says which part would be missing.
- **Part numbers.** Nearly round parts with many corners could get the same number although they differ, and so could an open and a closed curve with the
  same corners. Now they are different parts.
- Pages of a Drawing sheet for saved settings also have full detail in Draft, and are not made when those settings give an error. **Bake** asks you to
  switch Draft off first, because it would lose what the draft leaves out.
- Saving, exporting and baking wait for your last change. When the model changed while the Fabrication pack window was open, it lists the parts again first.
- **Canvas.** Delete after a click on a line of a collapsed group no longer removes a node. The button for more inputs works again. New and pasted nodes leave
  the overview as it is. Renaming a hidden node opens its group. Very long chains of nodes no longer stop the layout or the recipe.
- **Private.** A copied node takes along only the nodes of your own that it needs. The assistant sees no tables, pictures or file names, unless you ask it to
  read them. The name of a project and who drew it are no longer filled in for the next
  model, and a picture no longer gets the name of its file as its label.
- The **Section** view of a Drawing sheet is really cut. When section cuts were switched off in the model, it showed the uncut front.

## 0.9.7
- **Handles in the model.** Drag a size on the shape itself instead of moving its slider. They are off until you switch one on: in the details of a
  slider, or right-click it > **Handle in the model**. Then press **Handles in the model** in Entity Info. You can also click a handle and type.
- Cricket finds the place, not only for the outer sizes: also for the thickness of a board, the radius of a corner or the size of a hole. An angle
  goes along its bend. **Choose the point yourself** shows every point that moves with the slider, and you click one.
- One drag is one undo step. Slow recipes show an outline while you drag. When a recipe is too slow for handles, SketchUp says so.
- *Shelf with drawings*, *Laser cut plate* and *Rounded step stool* have handles for their sizes.

## 0.9.6
- **As a number box.** A slider can be a box to type in, in SketchUp's Entity Info: switch it on in the details of the slider, or right-click
  it. Good for sizes that must be exact, such as a board of 17.5 mm. The arrows in the box go one step up or down.
  A length may be larger than the maximum of the slider.
- The width, height, depth and board thickness of *Shelf with drawings* are boxes now, and so is the board thickness of *Rounded step stool*.
- SketchUp's box has two decimals. A slider with finer steps stays a slider and says why.
- A change on the canvas is no longer lost. While the component stayed selected, Entity Info kept showing the old values, and moving anything
  there put them back. The same happened after a change by Claude.

## 0.9.5
- **Show only when…** Right-click a control and choose when it is in Entity Info: while a switch is on, a choice has a certain value, or a
  number is above or below another. It works for the save buttons too. A hidden control keeps its value, and the canvas always shows it.
- *Football stadium* uses it most. Of its 16 controls it shows 15 at first, and 11 with fins as facade and without roof and seats. *Platform
  stair*, *Gridshell canopy* and *Star lantern* use it too. What is hidden does nothing at that moment.
- In these examples the switch comes first and what depends on it after it, so it stays under the mouse.

## 0.9.4
- *First steps* and *Report a problem* are in the Cricket menu, on the start screen and under Help. They open in your browser, and the
  form already knows your versions of Cricket and SketchUp.
- *Rounded step stool* comes with workshop files: flat boards for a CNC router with holes for the screws, drawings and a parts list.
  You round the edges by hand afterwards.
- A Ruby script that fills the memory is now also stopped on a Mac. Before, only one that takes too long was.
- Groups in four examples, such as *Wave lounge*, show their names again instead of *Group*.
- What to do when SketchUp leaves Cricket out because it is not signed: see *Install* in the README.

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
