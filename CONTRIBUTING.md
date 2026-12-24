# Helping with Cricket

Bug reports, example recipes and new nodes are all welcome.

## Report a problem
Say which Cricket and SketchUp version you use, what you expected and what you got. Add the recipe: on the canvas press
Ctrl + A, then Ctrl + C, and paste it into the report. A recipe holds shapes and settings only, but it also holds any picture you put in it.

## How it is built
| Folder | What it does |
|---|---|
| `cricket/core` | Reads recipes, runs the nodes, converts values. Knows nothing about SketchUp |
| `cricket/geom` | Geometry in plain Ruby, no gems. Millimetres, degrees, Z up |
| `cricket/nodes` | The node library. Thin: names, inputs, outputs and one call into `geom` |
| `cricket/su` | Everything that touches SketchUp: writing geometry, Entity Info, the bridge |
| `cricket/ui` | The canvas: plain JavaScript, no build step |
| `mcp` | The server that lets Claude and other assistants build recipes |

You can work on nearly everything without SketchUp:

    ruby tools/dev_server.rb                                        # the canvas in a browser
    ruby tools/render_recipe.rb cricket/examples/01_twisting_tower.json a.png    # a picture of a recipe

## Add a node
1. Look in [docs/NODES.md](docs/NODES.md) first. A strong node with an option is better than two that do nearly the same.
2. Write it in a file in `cricket/nodes`. It handles **one** item; Cricket repeats it over lists.

   ```ruby
   node 'double', 'Double', category: 'Maths', keywords: %w[twice times],
        doc: 'Two times a number.' do
     input :x, :number, default: 1
     output :result, :number
     compute { |i| i[:x] * 2 }
   end
   ```
3. Give it a place in `cricket/core/menu.rb`. A test fails if you forget.
4. If its defaults alone give no result, add inputs to `test/fixtures/node_samples.json`.
5. Test it against a formula or a second method, and with silly input.
6. Run `ruby tools/node_docs.rb`.

What we ask of a node:
- Plain words in names and descriptions. Terms from other programs go into `keywords`, so search finds them.
- Defaults that give something to look at.
- A problem a person can fix raises `CricketError` and says what to do. Never return a broken shape in silence.
- Many equal shapes are returned as copies of one shape. That is what keeps SketchUp fast.
- Your own code. Do not copy from other plugins.

## Tests
    ruby test/core_test.rb          # one engine test; the others work the same way
    python test/mcp_test.py         # needs: pip install "mcp>=2"
    node test/ui_check.mjs          # the canvas, in Chrome or Edge

`test/every_node_test.rb` feeds awkward values to every node and takes a few minutes. Please run it before sending a new node.
What the tests cannot see is SketchUp itself, so say whether you tried your change there.

## Licence
Cricket has the [MIT licence](LICENSE). By contributing you agree that your work is shared under it too, and that it is yours to share.
