# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require 'tmpdir'
ENV['CRICKET_NODES'] = File.join(Dir.mktmpdir('cricket'), 'nodes')
Minitest.after_run { FileUtils.rm_rf(File.dirname(ENV['CRICKET_NODES'])) }
require_relative '../cricket/engine'

# Nodes made of other nodes, the collection "My nodes", switching nodes off, panels and draft mode.
class BlocksTest < Minitest::Test
  include Cricket

  def graph(*nodes) = Graph.load('nodes' => nodes.map { |n| JSON.parse(JSON.generate(n)) })
  def run_graph(g, **o) = Evaluator.new.run(g, **o)

  # A plate with a hole pattern: sliders, a list, a shape.
  def posts
    graph({ id: 'n', type: 'slider', label: 'How many', inputs: { value: 5, min: 1, max: 50 } },
          { id: 'h', type: 'slider', label: 'Height', inputs: { value: 300, min: 10, max: 900, unit: 'mm' } },
          { id: 'line', type: 'series', inputs: { start: 0, step: 200, count: '@n' } },
          { id: 'pts', type: 'point', inputs: { x: '@line' } },
          { id: 'body', type: 'box', inputs: { width: 50, depth: 50, height: '@h' } },
          { id: 'all', type: 'place', label: 'Posts', inputs: { shape: '@body', planes: '@pts' } },
          { id: 'out', type: 'output', inputs: { geometry: '@all', name: 'Posts' } })
  end

  def shapes(result) = result.parts.map { |p| [p.name, p.geometry.map { |g| g.is_a?(Instance) ? [g.xform.point(V3.new(0, 0, 0)).to_a, [g.shape].flatten.map { |s| s.verts.map(&:to_a) }] : g.verts.map(&:to_a) }] }

  def pack(g, ids, name) = g.edit([{ 'op' => 'make_node', 'ids' => ids, 'name' => name }])

  def test_packing_changes_nothing_in_the_result
    g = posts
    before = run_graph(g)
    assert before.ok?, before.errors.inspect
    p = pack(g, %w[n h line pts body all], 'Row of posts')
    assert_equal %w[out row_of_posts], p.nodes.keys.sort
    r = run_graph(p)
    assert r.ok?, r.errors.inspect
    assert_equal shapes(before), shapes(r)
    spec = p['row_of_posts'].spec
    assert_equal({ how_many: 5, height: 300 }, spec.inputs.transform_values(&:default))
    assert_equal [:posts], spec.outputs.keys
    assert r.values.keys.none? { |k| k.include?('/') }
    assert_equal shapes(r), shapes(run_graph(Graph.load(p.to_json))) # saved and opened again
  end

  def test_an_input_of_the_new_node_does_what_the_slider_did
    p = pack(posts, %w[n h line pts body all], 'Row').edit([{ 'op' => 'set', 'id' => 'row', 'inputs' => { 'how_many' => 9, 'height' => 40 } }])
    want = posts.edit([{ 'op' => 'set', 'id' => 'n', 'inputs' => { 'value' => 9 } }, { 'op' => 'set', 'id' => 'h', 'inputs' => { 'value' => 40 } }])
    assert_equal shapes(run_graph(want)), shapes(run_graph(p))
  end

  def test_a_list_runs_through_a_packed_node
    g = graph({ id: 'x', type: 'series', inputs: { start: 1, step: 1, count: 4 } }, { id: 'a', type: 'multiply', inputs: { a: '@x', b: 2 } }, { id: 'b', type: 'add', inputs: { a: '@a', b: 1 } },
              { id: 's', type: 'sum', inputs: { values: '@b' } })
    p = pack(g, %w[a b], 'Double plus one')
    assert_equal %w[s x double_plus_one].sort, p.nodes.keys.sort
    assert_equal [3, 5, 7, 9], run_graph(p).values['double_plus_one'].values.first
    assert_equal run_graph(g).values['s'], run_graph(p).values['s']
  end

  def test_unpacking_gives_the_recipe_back
    p = pack(posts, %w[n h line pts body all], 'Row').edit([{ 'op' => 'set', 'id' => 'row', 'inputs' => { 'how_many' => 3 } }, { 'op' => 'unpack', 'id' => 'row' }])
    assert_equal %w[all body height how_many line out pts], p.nodes.keys.sort
    assert_equal 'slider', p['how_many'].type
    assert_equal 50, p['how_many'].inputs['max']
    assert_equal 3, run_graph(p).parts[0].geometry.size
    refute p.to_h.key?('blocks')
    again = pack(p, %w[how_many height line pts body all], 'Row')
    assert_equal %i[how_many height], again['row'].spec.inputs.keys
  end

  def test_nodes_can_hold_nodes_and_be_used_many_times
    p = pack(posts, %w[n h line pts body all], 'Row')
    p = p.edit([{ 'op' => 'add', 'node' => { 'id' => 'up', 'type' => 'move', 'inputs' => { 'geometry' => '@row', 'by' => [0, 1000, 0] } } },
                { 'op' => 'connect', 'from' => 'up', 'to' => 'out.geometry' }, { 'op' => 'make_node', 'ids' => %w[row up], 'name' => 'Moved row' }])
    p = p.edit([{ 'op' => 'add', 'node' => { 'id' => 'second', 'type' => 'my:moved_row' } }, { 'op' => 'connect', 'from' => 'second', 'to' => 'out.geometry', 'append' => true }])
    r = run_graph(p)
    assert r.ok?, r.errors.inspect
    assert_equal 10, r.parts[0].geometry.size
    assert_equal %w[my:moved_row my:row], p.to_h['blocks'].keys.sort
    opened = p.edit([{ 'op' => 'unpack', 'id' => 'second' }])
    assert_equal shapes(r), shapes(run_graph(opened))
  end

  def test_changing_a_definition_changes_every_copy
    p = pack(posts, %w[n h line pts body all], 'Row').edit([{ 'op' => 'add', 'node' => { 'id' => 'two', 'type' => 'my:row', 'inputs' => { 'how_many' => 2 } } },
                                                             { 'op' => 'connect', 'from' => 'two', 'to' => 'out.geometry', 'append' => true }])
    p = p.edit([{ 'op' => 'unpack', 'id' => 'row' }, { 'op' => 'set', 'id' => 'body', 'inputs' => { 'width' => 10 } }])
    p = pack(p, %w[how_many height line pts body all], 'Row')
    r = run_graph(p)
    assert r.ok?, r.errors.inspect
    assert_equal 7, r.parts[0].geometry.size
    r.parts[0].geometry.each { |i| assert_in_delta 10, [i.shape].flatten[0].verts.map(&:x).minmax.then { |a, b| b - a } }
  end

  def test_problems_are_shown_on_the_packed_node
    g = graph({ id: 'x', type: 'number_wave', inputs: { x: 5, wavelength: 0 } }, { id: 'y', type: 'add', inputs: { a: '@x', b: 1 } }, { id: 'z', type: 'add', inputs: { a: '@y', b: 1 } })
    r = run_graph(pack(g, %w[x y], 'Broken'))
    assert_match(/Wave of numbers: The wavelength cannot be 0/, r.errors['broken'])
    assert_equal "Waiting for 'broken'", r.errors['z']
  end

  def test_a_required_input_is_asked_for
    g = graph({ id: 'x', type: 'trig', inputs: {} }, { id: 'y', type: 'add', inputs: { a: '@x', b: 1 } })
    p = pack(g, %w[x y], 'Needs')
    assert_match(/needs a value or a wire/, run_graph(p).errors['needs'])
    p = p.edit([{ 'op' => 'set', 'id' => 'needs', 'inputs' => { 'x' => 90 } }])
    assert_in_delta 2, run_graph(p).values['needs'].values.first
  end

  def test_what_cannot_be_packed_is_refused
    assert_raises(CricketError) { pack(posts, %w[out], 'Nothing') }
    assert_raises(CricketError) { pack(posts, %w[all], ' ! ') }
    p = pack(posts, %w[n h line pts body all], 'Row')
    e = assert_raises(CricketError) { pack(p, %w[row], 'Row') }
    assert_match(/cannot contain another/, e.message)
    # A gap in the middle would make a loop.
    g = graph({ id: 'a', type: 'add', inputs: { a: 1, b: 1 } }, { id: 'b', type: 'add', inputs: { a: '@a', b: 1 } }, { id: 'c', type: 'add', inputs: { a: '@b', b: 1 } })
    assert_match(/loop/, assert_raises(CricketError) { pack(g, %w[a c], 'Loop') }.message)
  end

  def test_a_definition_that_holds_itself_is_stopped
    b = { 'name' => 'Me', 'inputs' => [], 'outputs' => [{ 'name' => 'v', 'type' => 'number', 'from' => 'a.v' }], 'nodes' => [{ 'id' => 'a', 'type' => 'my:me' }] }
    g = Graph.load('nodes' => [{ 'id' => 'm', 'type' => 'my:me' }], 'blocks' => { 'my:me' => b })
    r = run_graph(g)
    assert_match(/contains itself/, r.errors[:graph])
    assert_raises(CricketError) { Graph.load('nodes' => [], 'blocks' => { 'my:../../evil' => b }) }
  end

  def test_a_shown_input_gets_its_slider_back
    p = pack(posts, %w[n h line pts body all], 'Row').edit([{ 'op' => 'expose', 'id' => 'row', 'input' => 'height' }])
    s = p.published[0]
    assert_equal ['slider', 900, 'mm', 300], [s.type, s.inputs['max'], s.inputs['unit'], s.inputs['value']]
    assert run_graph(p).ok?
  end

  def test_my_nodes_are_there_for_every_recipe
    p = pack(posts, %w[n h line pts body all], 'Row')
    refute Library.save(p, 'my:row')
    assert Library.save(p, 'my:row')
    assert Library.same?(p, 'my:row')
    assert_equal ['Row'], Library.specs.map { |s| s[:name] }
    g = graph({ id: 'r', type: 'my:row', inputs: { how_many: 4 } }, { id: 'o', type: 'output', inputs: { geometry: '@r' } })
    assert_equal 4, run_graph(g).parts[0].geometry.size
    Library.remove('my:row')
    assert_equal 4, run_graph(Graph.load(g.to_json)).parts[0].geometry.size # the recipe keeps its own
    assert_match(/My nodes/, assert_raises(CricketError) { graph({ id: 'r', type: 'my:row' }) }.message)
    File.write(File.join(Library.folder, 'bad.json'), '{"id": 3')
    assert_empty Library.all
  end

  def test_a_node_that_is_off_passes_on_what_it_gets
    g = graph({ id: 'b', type: 'box', inputs: { width: 10, depth: 10, height: 10 } }, { id: 'm', type: 'move', off: true, inputs: { geometry: '@b', by: [100, 0, 0] } },
              { id: 'o', type: 'output', inputs: { geometry: '@m', name: 'A' } })
    assert_in_delta 5, run_graph(g).parts[0].geometry[0].verts.map(&:x).max.abs, 5
    on = g.edit([{ 'op' => 'set', 'id' => 'm', 'off' => false }])
    assert run_graph(on).parts[0].geometry[0].verts.map(&:x).min > 90
    refute on.to_h['nodes'][1].key?('off')
    assert_empty run_graph(g.edit([{ 'op' => 'set', 'id' => 'o', 'off' => true }])).parts
    none = run_graph(g.edit([{ 'op' => 'set', 'id' => 'b', 'off' => true }]))
    assert none.ok?, none.errors.inspect
    assert_empty none.parts.flat_map(&:geometry)
    e = Evaluator.new
    e.run(g)
    assert e.run(on).parts[0].geometry[0].verts.map(&:x).min > 90, 'the cache must know the difference'
    assert_raises(CricketError) { posts.edit([{ 'op' => 'set', 'id' => 'n', 'off' => true }]) }
  end

  def test_an_off_node_may_have_an_empty_input_and_a_packed_one_can_be_off
    assert run_graph(graph({ id: 't', type: 'trig', off: true })).ok?
    g = graph({ id: 'b', type: 'box' }, { id: 'm', type: 'move', inputs: { geometry: '@b', by: [100, 0, 0] } }, { id: 'n', type: 'move', inputs: { geometry: '@m', by: [100, 0, 0] } },
              { id: 'o', type: 'output', inputs: { geometry: '@n' } })
    p = pack(g, %w[m n], 'Shift')
    a = run_graph(p.edit([{ 'op' => 'set', 'id' => 'shift', 'off' => true }]))
    assert a.ok?, a.errors.inspect
    assert_equal run_graph(p).parts[0].geometry[0].verts[0].x - 200, a.parts[0].geometry[0].verts[0].x
  end

  def test_a_panel_shows_values_and_passes_them_on
    g = graph({ id: 'x', type: 'series', inputs: { start: 0, step: 1, count: 300 } }, { id: 'p', type: 'panel', inputs: { value: '@x' } }, { id: 's', type: 'sum', inputs: { values: '@p' } },
              { id: 'q', type: 'panel', inputs: { value: [[1, 2], [3]] } })
    r = run_graph(g)
    assert_equal 300 * 299 / 2, r.values['s'].values.first
    n = Report.build(g, r)[:nodes]
    assert_equal [201, { n: 0, text: '0' }, { more: 100 }], [n['p'][:lines].size, n['p'][:lines][0], n['p'][:lines][-1]]
    assert_equal [{ head: 'List 1', count: 2 }, { n: 0, text: '1' }, { n: 1, text: '2' }, { head: 'List 2', count: 1 }, { n: 0, text: '3' }], n['q'][:lines]
    assert_empty r.parts
  end

  def heavy
    graph({ id: 'pts', type: 'grid_points', inputs: { nx: 100, ny: 100, sx: 100, sy: 100 } }, { id: 'b', type: 'box', inputs: { width: 50, depth: 50, height: 50 } },
          { id: 'many', type: 'place', inputs: { shape: '@b', planes: '@pts' } }, { id: 'ball', type: 'sphere', inputs: { radius: 500 } },
          { id: 'seats', type: 'output', inputs: { geometry: '@many', name: 'Seats' } }, { id: 'main', type: 'output', inputs: { geometry: '@ball', name: 'Bowl' } })
  end

  def test_a_draft_leaves_out_what_costs_most
    g = heavy
    full = run_graph(g)
    Draft.switch(g, true, full)
    assert_equal ['seats'], g.draft['skip']
    r = run_graph(Graph.load(g.to_json))
    assert_equal ['Bowl'], r.parts.map(&:name)
    refute r.values.key?('many'), 'what only feeds a left-out part is not worked out'
    assert_equal ['Seats'], Report.build(g, r)[:draft][:left_out]
    assert r.parts[0].geometry.sum { |m| m.faces.size } < full.parts[1].geometry.sum { |m| m.faces.size }
    Draft.switch(g, false)
    refute g.to_h.key?('draft')
    refute Report.build(g, run_graph(g)).key?(:draft)
  end

  def test_a_person_decides_what_stays_in_a_draft
    g = heavy.edit([{ 'op' => 'set', 'id' => 'seats', 'draft' => 'keep' }, { 'op' => 'set', 'id' => 'main', 'draft' => 'skip' }])
    Draft.switch(g, true, run_graph(g))
    r = run_graph(g)
    assert_equal ['Seats'], r.parts.map(&:name)
    assert_equal({ 'Seats' => 4 }, r.thinned)
    assert_equal 2500, r.parts[0].geometry.size
    assert_raises(CricketError) { heavy.edit([{ 'op' => 'set', 'id' => 'seats', 'draft' => 'sometimes' }]) }
    # Never nothing at all.
    all = g.edit([{ 'op' => 'set', 'id' => 'seats', 'draft' => 'skip' }])
    assert_equal 2, run_graph(all).parts.size
  end

  def test_light_recipes_stay_whole_in_a_draft
    g = posts
    Draft.switch(g, true, run_graph(g))
    assert_empty g.draft['skip']
    assert_equal shapes(run_graph(posts)), shapes(run_graph(g))
  end
end
