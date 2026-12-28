# First steps: a fence in ten minutes

You make a fence whose posts follow a wave and turn along the way. Two sliders change it afterwards.

![The finished fence](first_steps/model_7.jpg)

A few words first:
- A **node** does one thing: draw a box, divide a curve, move something.
- A **wire** carries the result of one node to the next. You drag it from a dot on the right side of a node to a dot on the
  left side of another.
- All nodes together are the **recipe**. It is kept inside a component in your model.

Lengths are in millimetres. Ctrl + Z undoes anything.

### Finding a node

Press **Tab** on the canvas to open search. Try **push/pull** for Extrude or **bbox** for Bounding box.
Use the arrow keys to preview a node's inputs and outputs. Page Up and Page Down scroll the help.
Press Enter to add the selected node or Escape to cancel.

Drag a wire from Rectangle's curve output onto empty canvas. The list shows compatible nodes and
the preview shows which ports will connect. Choose Extrude and set Height to 18 mm to make a panel.

### Guided project and examples

Choose **Guided project** on the start screen or in the More menu. Step through the panel,
adjust the slider, then choose **Create recipe** to open a separate component. Closing the guide
before that leaves the model alone. In **Examples**, search for a node or project and filter by
node count. The diagrams show the wiring. Blue marks controls and orange marks outputs.

### Recovering a recipe

Open **Recipe recovery** from the start screen or More menu and choose **Enable local recovery**.
It is off by default. This saves recipe data, including any scripts and file references, in local
browser storage. Anyone using the profile may have access. Up to three recent editing sessions
are kept. Choose **Open a copy** to create a separate component. Recheck any references to model
geometry. Use **Turn off and delete copies** to remove the stored recipes.

Changes within the last 1.5 seconds may be missing. Storage limits and clearing browser data can
also affect recovery. Continue saving the SketchUp model and exporting important recipes.

### Canvas views

Choose **View** beside the zoom controls. The three settings are optional and saved locally.

- **Performance heatmap** marks the last calculation time across the top of each node. Teal means under 40 ms, amber means 40 to under 200 ms and orange means 200 ms or more. Cached zero times, errors and waiting nodes stay unmarked. Use **Inspect** for exact timings.
- **Elbow wires** draws rounded right angles. Returning wires turn above, below or between their end nodes. They may still cross other nodes.
- **Geometry preview** shows a sampled wireframe under a single selected node, using its first available geometric result. It can omit details and does not calculate unused outputs. Zoom in if you only see node titles.

## 1. One post
1. In SketchUp choose **Extensions > Cricket > Cricket canvas**, then **New recipe**. No Cricket in the menu? See *Install* in the
   [README](../README.md).
2. Double-click the empty canvas. A search box opens. Type `box` and press Enter.

![The search box on an empty canvas](first_steps/search.png)

3. In the *Box* node, set **Width** to 120 and **Depth** to 30.
4. Double-click an empty spot to the right, type `output` and press Enter. Set its **Name** to `Posts`.
5. Drag from the dot at **Mesh** to the dot at **Geometry**.

![Box and Output, joined by a wire](first_steps/canvas_1.png)

There is now a small block in your model. Only what goes into an *Output* node becomes a real part of the model.

## 2. A slider for the height
1. Double-click to the left of the box and type `Height = 1200`. Press Enter: you get a slider with that name and value.
2. Drag from the slider's dot to **Height** on the *Box*.

![A slider joined to the height](first_steps/canvas_2.png)

Drag the slider and watch the post grow.

![One post](first_steps/model_2.jpg)

## 3. A path with points on it
1. Add a `wave line`. Set the first box of **To** to 6000: the wave is now 6 metres long. Set **Amplitude** to 500, so it swings
   half a metre to each side, and **Waves** to 1.5.
2. Click **4 more** at the bottom of the node to see the other inputs. The three boxes of **Direction** are x, y and z. Make them
   0, 1 and 0, so the wave swings sideways instead of up and down.
3. Add a slider: `Posts = 40`.
4. Add `divide curve`. Join the wave's **Curve** to **Curve**, and the slider to **Count**.

![A wave, divided into points](first_steps/canvas_3.png)

The number 41 next to **Points** says that a list of 41 points comes out: 40 gaps have 41 ends.

## 4. A post on every point
1. Add `place copies` between *Box* and *Output*.
2. Join the box's **Mesh** to **Shape**, and **Points** of *Divide curve* to **Planes**.
3. Join **Copies** to **Geometry** of the *Output*. The new wire takes the place of the old one.

![Place copies puts a post on every point](first_steps/canvas_4.png)

You did not have to repeat anything 41 times. **Give a node a list, and it does its work for everything in the list.**

![A row of posts along the wave](first_steps/model_4.jpg)

## 5. Turn the posts
1. Double-click and type `x * 180`. That makes a *Formula* node.
2. Join **T** of *Divide curve* to **X**, and **Result** to **Turn** of *Place copies*.

![A formula turns the posts](first_steps/canvas_5.png)

**T** says how far along the curve each point lies: 0 at the start, 1 at the end. So the first post is not turned, the one in the
middle is turned 90 degrees, and the last one 180.

![The posts turn along the way](first_steps/model_5.jpg)

## 6. A rail on top
1. Add `move`. Join the wave's **Curve** to **Geometry**, and the *Height* slider to **By**. A number there means: that far up.
2. Add `pipe`. Join the result of *Move* to **Curve** and set **Radius** to 40.
3. Add a second `output`, name it `Rail`, and join the pipe's **Mesh** to it.

![The whole recipe](first_steps/canvas_6.png)

The rail follows by itself when you change the height, because both use the same slider.

![The fence with its rail](first_steps/model_6.jpg)

## 7. Colours, and sliders outside the canvas
1. Click the box next to **Material** on each *Output* and pick a colour. You can also type the name of a material in your model.

![Picking a colour](first_steps/colour.png)

2. Click the *Height* slider. In the panel on the right, switch on **Show in SketchUp's Entity Info**. Set **Min** to 500 and
   **Max** to 2500 while you are there.
3. Do the same for *Posts*, with **Min** 5 and **Max** 120. A fence with 0 posts cannot be made, so the slider should not go there.

![The settings of a slider](first_steps/side_panel.png)

Close the canvas and select the fence. Open **Controls** in SketchUp's **Entity Info**: both sliders are there. Copy the fence as you would copy any
component; use **Make Unique** on the copy if it should get its own settings.

## If something is wrong
- **A node is red:** read the line at its bottom. *curve needs a value or a wire* means that nothing is joined to **Curve** yet.
- **The fence is short and wild, or goes up and down:** look at the *Wave line*. **To** must be 6000, 0, 0 and **Direction** 0, 1, 0.
- **Nothing in the model:** check that the last node is joined to an *Output*.
- **You wonder what comes out of a node:** hold the mouse over a dot, or click the node and look under **Results** on the right.
- **You do not know which node fits:** click a dot. Cricket shows the nodes that can go there.

The finished recipe is [first_steps/fence.json](first_steps/fence.json). Open it with **Open a file** to compare.

## What next?
- Change *Wave line* into something you draw yourself: use *Drawn curves* in its place, double-click the component and draw a line.
- Take an example apart: **Examples** in the bar at the top. *Timber passage* works much like this fence.
- [PROJECTS.md](PROJECTS.md) has ideas for things to make, and [NODES.md](NODES.md) describes every node.
