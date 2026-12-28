# The 22 new Cricket nodes

These are development additions to 0.9.8. Lengths are in millimetres. Indices start at zero. Use a copy of a model for initial checks.

## Try a modular booth wall

1. Set **Module solver** to 5750 and widths of 1000, 750, 500 and 250. At zero gap, expect five 1000 modules and one 750. The solver maximises coverage before minimising the number of pieces. Supply widths in whole millimetres.
2. Connect Planes and Indices to **Place a choice of shapes**. Supply the shapes in the same order as the widths, with origins at their left ends.
3. Connect Remaining to **Compare** and test for zero. Feed the result to Valid on **Validate** and pass the copies through Value. Enable Stop if any leftover should block the branch.
4. To make cladding, connect Width and Height from **Material library** to the stock dimensions of **Panel by sheet size**. This tiles a rectangle. Use the existing nesting node separately to combine cut pieces on sheets.
5. Connect the panel outlines to **Edge banding** for strip lengths. Supply hardware codes and quantities to **Hardware schedule** for purchase quantities rounded up to whole packs.

## Find the nodes

| Menu | New nodes | What to check |
|---|---|---|
| Lists | Dictionary, Weighted random | Unique keys, stable seeded choices, zero weights excluded |
| Vectors | Best-fit plane, Point clusters | Signed deviations and connected groups within a radius |
| Measure | Component information, Best-fit bounding box, Silhouette | Live component names, approximate stock orientation, projected outlines and holes |
| Curves | Multi-offset, Planar regions | Separate results per distance and bounded cells between coplanar lines |
| Meshes | Build mesh, Mesh topology | Face indices, neighbouring faces and boundary edges |
| Solids | Shell solid | Remove faces by index and offset the other faces inward |
| Transform | Snap geometry | Move an anchor to a point or grid within a specified limit |
| Making | Module solver, Panel by sheet size, Material library, Edge banding, Hardware schedule | Sizes, unfilled length, quantities and pack rounding |
| Analysis | Validate, Keep-out zone, Assembly centre of gravity | Warnings, blocked objects and density-weighted centres of closed solids |
| Finish | Texture mapping | Use an existing textured SketchUp material, then connect directly to Output |

## Limits and checks

- Component information reads instance name, definition, tag and material. Only custom attributes in the CricketPublic dictionary are exposed. A stored geometry snapshot does not contain live attributes. Review values before sharing a recipe or report.
- Material library uses matching columns from a local table. Give prices per sheet and densities in kg per cubic metre. No online lookup is required.
- Shell solid checks collapsed edges and closedness. Inspect concave shapes for self-intersections before fabrication. The oriented box uses candidate stock directions and can be approximate.
- Texture mapping is planar. Faces viewed edge-on retain standard mapping. Check the texture after rotations, undo and reopening a model.
- Run the focused Ruby tests with `ruby test/next_nodes_test.rb`, then `ruby test/menu_test.rb` and `ruby test/every_node_test.rb`. Check the live component and texture features in SketchUp before distributing a build.
