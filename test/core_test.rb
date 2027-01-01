# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../cricket/engine'

Cricket.node('t_add', 'Add', category: 'Maths', doc: 'x') { input :a, :number; input :b, :number, default: 1; output :sum, :number; compute { |i| i[:a] + i[:b] } }
Cricket.node('t_sum', 'Sum', category: 'Maths', doc: 'x') { input :xs, :number, access: :list; output :total, :number; compute { |i| i[:xs].sum } }
Cricket.node('t_range', 'Range', category: 'Maths', doc: 'x') { input :n, :int; output :xs, :number, access: :list; compute { |i| (0...i[:n]).to_a } }

class CoreTest < Minitest::Test
  include Cricket

  def run_graph(nodes) = Evaluator.new.run(Graph.load('nodes' => nodes))

  def test_broadcast_and_nesting
    r = run_graph([{ id: 'r', type: 't_range', inputs: { n: [2, 3] } }, { id: 'a', type: 't_add', inputs: { a: '@r.xs', b: [10, 20] } }, { id: 's', type: 't_sum', inputs: { xs: '@a' } }])
    assert_equal({}, r.errors)
    assert_equal [[10, 11], [20, 21, 22]], r.values['a'][:sum]
    assert_equal [21, 63], r.values['s'][:total]
  end

  def test_length_mismatch_and_blocking
    r = run_graph([{ id: 'a', type: 't_add', inputs: { a: [1, 2, 3], b: [1, 2] } }, { id: 'b', type: 't_add', inputs: { a: '@a' } }])
    assert_match(/different lengths/, r.errors['a'])
    assert_match(/Waiting/, r.errors['b'])
  end

  def test_loop_and_bad_wire
    r = run_graph([{ id: 'a', type: 't_add', inputs: { a: '@b' } }, { id: 'b', type: 't_add', inputs: { a: '@a' } }])
    assert_match(/loop/, r.errors[:graph])
    assert_match(/Did you mean 'aaa'/, Graph.load('nodes' => [{ id: 'aaa', type: 't_add', inputs: { a: 1 } }, { id: 'b', type: 't_add', inputs: { a: '@aab' } }]).problems.first[:message])
  end

  def test_cache
    ev = Evaluator.new
    g = Graph.load('nodes' => [{ id: 'a', type: 't_add', inputs: { a: 1 } }, { id: 'b', type: 't_add', inputs: { a: '@a' } }, { id: 'c', type: 't_add', inputs: { a: 5 } }])
    assert_equal 3, ev.run(g).computed
    assert_equal 0, ev.run(g).computed
    assert_equal 2, ev.run(g.edit([{ 'op' => 'set', 'id' => 'a', 'inputs' => { 'a' => 2 } }])).computed
  end

  def test_edit_is_atomic
    g = Graph.load('nodes' => [{ id: 'a', type: 't_add', inputs: { a: 1 } }])
    assert_raises(CricketError) { g.edit([{ 'op' => 'remove', 'id' => 'a' }, { 'op' => 'set', 'id' => 'zzz' }]) }
    assert g['a']
    g2 = g.edit([{ 'op' => 'add', 'node' => { 'id' => 'b', 'type' => 't_add', 'inputs' => { 'a' => '@a.sum' } } }, { 'op' => 'rename', 'id' => 'a', 'new_id' => 'z' }])
    assert_equal 'z.sum', g2['b'].inputs['a']['from']
    assert_empty g2.edit([{ 'op' => 'remove', 'id' => 'z' }])['b'].inputs
  end

  def test_remove_keeps_the_other_wires
    g = Graph.load('nodes' => [{ id: 'a', type: 't_add', inputs: { a: 1 } },
                               { id: 'b', type: 't_add', inputs: { a: '@a', b: '@a.sum' } },
                               { id: 'c', type: 't_add', inputs: { a: 5 } }])
    g2 = g.edit([{ 'op' => 'remove', 'id' => 'c' }])
    assert_equal({ 'a' => { 'from' => 'a' }, 'b' => { 'from' => 'a.sum' } }, g2['b'].inputs)
  end

  def test_broken_wires_do_not_request_a_hint_for_every_node
    nodes = Array.new(80) { |i| { id: "n#{i}", type: 't_add', inputs: { a: "@x#{i}" } } }
    problems = Graph.load('nodes' => nodes).problems
    assert_equal 80, problems.size
    assert_equal 5, problems.count { |p| p[:message].include?('Did you mean') }
  end

  def test_empty_wire_sources_do_not_stop_unrelated_nodes
    [nil, '', [nil], ['']].each do |source|
      graph = Graph.load('nodes' => [
        { id: 'bad', type: 't_add', inputs: { a: { 'from' => source } } },
        { id: 'ok', type: 't_add', inputs: { a: 2 } }
      ])
      result = Evaluator.new.run(graph)
      assert_match(/does not exist/, result.errors.fetch('bad'))
      refute_match(/Did you mean/, result.errors.fetch('bad'))
      assert_equal 3, result.values['ok'][:sum]
    end
  end

  def test_cache_evicts_old_outputs_without_losing_current_results
    ev = Evaluator.new(cache_weight: 10)
    g = Graph.load('nodes' => [{ id: 'list', type: 't_range', inputs: { n: 10 } }])
    larger = g.edit([{ 'op' => 'set', 'id' => 'list', 'inputs' => { 'n' => 11 } }])
    assert_equal 10, ev.run(g).values['list'][:xs].size
    assert_equal 11, ev.run(larger).values['list'][:xs].size
    assert_equal 1, ev.cache.size
    assert_equal 0, ev.run(larger).computed
    assert_equal 1, ev.run(g).computed
  end

  def test_cache_counts_shared_shapes_once_and_releases_heavy_meshes
    mesh = Solids.box(Frame.new, 0, 100, 0, 100, 0, 100)
    shape = [mesh]
    ev = Evaluator.new(cache_weight: 10)
    once = ev.send(:retained_weight, [Instance.new(shape)])
    twice = ev.send(:retained_weight, [Instance.new(shape), Instance.new(shape)])
    assert_equal once + 2, twice
    graph = Graph.load('nodes' => [{ id: 'm', type: 'box' }])
    result = ev.run(graph)
    assert_empty result.errors
    assert_instance_of Mesh, result.values['m'][:mesh]
    assert_equal 0, ev.run(graph).computed
    ev.run(Graph.load('nodes' => []))
    assert_empty ev.cache
  end

  def test_history_budget_is_independent_of_active_outputs
    ev = Evaluator.new(cache_weight: 15)
    g = Graph.load('nodes' => [
      { id: 'big', type: 't_range', inputs: { n: 200 } },
      { id: 'small', type: 't_range', inputs: { n: 10 } }
    ])
    changed = g.edit([{ 'op' => 'set', 'id' => 'small', 'inputs' => { 'n' => 11 } }])
    assert_equal 2, ev.run(g).computed
    assert_equal 0, ev.run(g).computed
    assert_equal 1, ev.run(changed).computed
    assert_equal 0, ev.run(g).computed
    assert_equal 3, ev.cache.size
  end

  def test_output_parts_pay_for_their_geometry
    ev = Evaluator.new(cache_weight: 10)
    geo = [Solids.box(Frame.new, 0, 100, 0, 100, 0, 100)]
    part = Part.new(name: 'Output', geometry: geo)
    assert_equal 1 + ev.send(:retained_weight, geo), ev.send(:retained_weight, part)
    ev.cache[:old] = [{ part: part }, nil]
    ev.run(Graph.load('nodes' => []))
    assert_empty ev.cache
  end

  def test_adaptive_history_keeps_the_previous_distinct_setting_through_previews
    ev = Evaluator.new(cache_weight: 100)
    list = ->(n) { Graph.load('nodes' => [{ id: 'list', type: 't_range', inputs: { n: n } }]) }
    heavy = list.call(300_000)
    first, second = [50, 55].map { |n| list.call(n) }
    ev.run(first)
    ev.run(second)
    ev.run(heavy)
    assert_equal 0, ev.run(heavy).computed
    ev.run(list.call(66), hold: :look)
    ev.run(list.call(65), only: 'list')
    assert_equal 0, ev.run(heavy).computed
    assert_equal 0, ev.run(second).computed
    assert_equal 1, ev.run(first).computed
  end

  def test_adaptive_history_reduces_older_entries_only_for_large_working_sets
    [10, 300_000].each do |size|
      ev = Evaluator.new(cache_weight: 100)
      lists = [50, 11, size].map { |n| Graph.load('nodes' => [{ id: 'list', type: 't_range', inputs: { n: n } }]) }
      lists.each { |g| assert_empty ev.run(g).errors }
      assert_equal(size == 10 ? 3 : 2, ev.cache.size)
      assert_equal 0, ev.run(lists.last).computed
      assert_equal 0, ev.run(lists[1]).computed
    end
  end

  def test_incomplete_cached_shapes_are_discarded
    ev = Evaluator.new
    [Mesh.allocate, Mesh.new(nil, nil), Curve.allocate, Surface.allocate].each_with_index do |shape, i|
      ev.cache[i] = [{ mesh: shape }, nil]
    end
    graph = Graph.load('nodes' => [{ id: 'good', type: 't_add', inputs: { a: 4 } }])
    assert_equal 5, ev.run(graph).values['good'][:sum]
    assert_equal 1, ev.cache.size
    assert_equal 0, ev.run(graph).computed
  end

  def test_expression
    e = ->(s, v = {}) { Expression.parse(s).call(v) }
    assert_equal 7, e.('1 + 2 * 3')
    assert_equal 512, e.('2^3^2')
    assert_equal 6, e.('1+2+3')
    assert_equal 5, e.('10-3-2')
    assert_equal 24, e.('2*3*4')
    assert_in_delta 2.0, e.('24/4/3')
    assert_equal 19_200, e.('x*(a-1)*3200', 'x' => 2, 'a' => 4)
    assert e.('1 and 2 and 3')
    refute e.('1 and 0 and 3')
    assert e.('0 or 0 or 1')
    assert_equal(-4, e.('-2^2'))
    assert_in_delta 0.5, e.('sin(30)')
    assert_equal 3, e.('if(x > 2 and x < 9, 3, 4)', 'x' => 5)
    assert_in_delta 0.5, e.('1/2')
    assert_raises(CricketError) { e.('1/0') }
    assert_raises(CricketError) { e.('system(1)') }
    assert_raises(CricketError) { e.('1 +') }
    assert_raises(CricketError) { e.('sqrt(0-1)') }
  end

  def test_transforms
    f = Frame.from_normal(V3[10, 5, 2], V3[1, 1, 0])
    x = Xform.between(Frame.new, f)
    assert x.point(V3[0, 0, 1]).near?(f.point(0, 0, 1))
    assert (x.inverse * x).point(V3[3, 4, 5]).near?(V3[3, 4, 5])
    assert Xform.rotate(V3[1, 0, 0], V3::Z, 90).point(V3[2, 0, 0]).near?(V3[1, 1, 0])
  end

  def test_controls_and_literals
    r = run_graph([{ id: 's', type: 'slider', inputs: { value: 5 } }, { id: 'm', type: 'curve_map', inputs: { x: [0, 0.5, 1] } }, { id: 'c', type: 'choice', inputs: { options: %w[x y], value: 'y' } }])
    assert_equal({}, r.errors)
    assert_equal 5, r.values['s'][:value]
    assert_equal [0.0, 1.0, 0.0], r.values['m'][:y]
    assert_equal 1, r.values['c'][:index]
    assert_equal V3[1, 2, 3], Coerce.literal([1, 2, 3], :point)
    assert_equal 2, Coerce.literal([[1, 2, 3], [4, 5, 6]], :point).size
  end

  # Some nodes leave a gap where there is no answer. It has to travel on, not break the next node.
  def test_a_gap_in_a_list_travels_on
    ev = Cricket::Evaluator.new
    ev.instance_variable_set(:@items, 0)
    ev.instance_variable_set(:@deadline, Float::INFINITY)
    run = ->(id, args) { s = Cricket::Registry[id]; ev.send(:loop_over, s, s.inputs.transform_values(&:default).merge(args), Cricket::Context.new, s.outputs.size == 1 ? s.outputs.keys[0] : nil) }
    assert_equal [2.0, nil, 6.0], run.('formula', { formula: 'x * 2', x: [1.0, nil, 3.0] })[:result]
    assert_equal [50.0, nil, 70.0], run.('remap', { value: [0.5, nil, 0.7] })[:result].map { |v| v&.round(6) }
  end

  def test_any_input_can_be_exposed
    g = Cricket::Graph.load('nodes' => [{ 'id' => 'c', 'type' => 'circle', 'inputs' => { 'radius' => 250 } }, { 'id' => 's', 'type' => 'slab', 'label' => 'Shelf', 'inputs' => { 'curve' => '@c', 'thickness' => 40 } },
                                        { 'id' => 'p', 'type' => 'polyline', 'inputs' => { 'points' => [[0, 0, 0], [9, 0, 0]] } }, { 'id' => 'h', 'type' => 'slider' }, { 'id' => 'b', 'type' => 'box', 'inputs' => { 'height' => '@h' } }])
    x = g.edit([{ op: 'expose', id: 'c', input: 'radius' }, { op: 'expose', id: 's', input: 'thickness', label: 'Shelf height', min: 5, max: 60 }, { op: 'expose', id: 's', input: 'place' },
                { op: 'expose', id: 'c', input: 'plane' }, { op: 'expose', id: 's', input: 'curve' }, { op: 'expose', id: 'p', input: 'points' }, { op: 'expose', id: 'b', input: 'height' }])
    assert_equal({ 'value' => 250, 'min' => 0, 'max' => 1000, 'step' => 10, 'unit' => 'mm' }, x['c_radius'].inputs)
    assert_equal ['Shelf height', 5, 60], [x['s_thickness'].label, *x['s_thickness'].inputs.values_at('min', 'max')]
    assert_equal [90, 250], g.edit([{ op: 'expose', id: 'c', input: 'radius', min: 90, max: 100 }])['c_radius'].inputs.values_at('min', 'max')
    assert_equal %w[choice slider], [x['s_place'].type, x['c_plane_x'].type]
    assert_equal({ 'from' => 'c' }, x['s_curve'].inputs['fallback'])
    assert_equal [[0, 0, 0], [9, 0, 0]], x['p_points'].inputs['fallback']
    assert x['h'].publish, 'a control that is already wired in is published itself'
    before, after = [g, x].map { |r| Cricket::Evaluator.new.run(r) }
    assert_equal({}, after.errors)
    assert_equal before.values['s'][:mesh].verts, [after.values['s'][:mesh]].flatten[0].verts
    [['s', 'nope'], ['h', 'min'], ['b', 'height', '@p']].each { |id, k, w| assert_raises(Cricket::CricketError) { g.edit([({ op: 'set', id: id, inputs: { k => w } } if w), { op: 'expose', id: id, input: k }].compact) } }
  end

  # Every input either gets a control that leaves the result as it was, or a reason why not.
  def test_a_profile_goes_straight_into_revolve
    r = run_graph([{ id: 'p', type: 'profile', inputs: { points: [[0, 0.5], [1, 0.5]], height: 200, reach: 100 } }, { id: 'r', type: 'revolve', inputs: { profile: '@p.curve', sides: 360 } },
                   { id: 's', type: 'slab', inputs: { curve: '@f.outline', thickness: 10 } }, { id: 'f', type: 'profile', inputs: { points: [[0, 0.5], [1, 0.5]], height: 200, reach: 100, lie: 'flat', smooth: false } }])
    assert_empty r.errors
    assert_in_delta Math::PI * 2500 * 200, r.values['r'][:mesh].volume, 400
    assert_in_delta 200 * 50 * 10, r.values['s'][:mesh].volume, 1
    pts = r.values['p'][:curve].points
    assert_equal [50, 0, 0, 200], [pts[0].x, pts[0].y, pts[0].z, pts[-1].z].map(&:round)
    assert_match(/height/, run_graph([{ id: 'p', type: 'profile', inputs: { height: 0 } }]).errors['p'])
  end

  def test_settings_are_saved_and_come_back
    g = Cricket::Graph.load('nodes' => [{ id: 'h', type: 'slider', publish: true, inputs: { value: 20 } }, { id: 'c', type: 'curve_map', publish: true, inputs: { points: [[0, 0], [1, 1]] } },
                                        { id: 'o', type: 'choice', publish: true, inputs: { options: %w[A B], value: 'B' } }, { id: 'free', type: 'slider', inputs: { value: 3 } }])
    a = g.edit([{ op: 'save_state', name: ' Low ' }, { op: 'set', id: 'h', inputs: { value: 70 } }, { op: 'set', id: 'c', inputs: { points: [[0, 1], [1, 0]], smooth: false } },
                { op: 'set', id: 'o', inputs: { value: 'A' } }, { op: 'set', id: 'free', inputs: { value: 9 } }])
    assert_nil Cricket::States.active(a)
    a = Cricket::Graph.load(a.edit([{ op: 'save_state', name: 'Tall' }]).to_json)
    assert_equal ['Low', 'Tall'], Cricket::States.names(a)
    assert_equal 'Tall', Cricket::States.active(a)
    b = a.edit([{ op: 'load_state', name: 'low' }])
    assert_equal [20, [[0, 0], [1, 1]], true, 'B', 9], [b['h'].inputs['value'], b['c'].inputs['points'], b['c'].inputs['smooth'], b['o'].inputs['value'], b['free'].inputs['value']]
    assert_equal 'Low', Cricket::States.active(b)
    # The original is not touched, a removed or renamed node and a lost option do no harm.
    assert_equal 70, a['h'].inputs['value']
    c = a.edit([{ op: 'rename', id: 'h', new_id: 'height' }, { op: 'remove', id: 'c' }, { op: 'set', id: 'o', inputs: { options: %w[A C] } }, { op: 'load_state', name: 'Low' }, { op: 'remove_state', name: 'Tall' }])
    assert_equal [20, 'A', ['Low']], [c['height'].inputs['value'], c['o'].inputs['value'], Cricket::States.names(c)]
    assert_raises(Cricket::CricketError) { a.edit([{ op: 'load_state', name: 'Nope' }]) }
    assert_raises(Cricket::CricketError) { a.edit([{ op: 'save_state', name: ' ' }]) }
    assert_raises(Cricket::CricketError) { Cricket::Graph.load('nodes' => []).edit([{ op: 'save_state', name: 'x' }]) }
    assert_equal [], Cricket::Graph.load('nodes' => [], 'states' => [nil, { 'name' => 'x' }, 4]).states
  end

  def test_every_input_can_be_exposed_or_says_why
    done = 0
    Cricket::Registry.nodes.each_value do |s|
      s.inputs.each_key do |k|
        g = Cricket::Graph.load('nodes' => [{ 'id' => 'n', 'type' => s.id }])
        begin
          g.expose('id' => 'n', 'input' => k)
        rescue Cricket::CricketError
          next
        end
        done += 1
        Cricket::Graph.load(g.to_h).published.each do |n|
          next if n.id == 'n' || n.type != 'slider'

          i = n.inputs
          assert i['min'] < i['max'] && i['value'].between?(i['min'], i['max']) && i['step'].positive?, "#{s.id}.#{k}: #{i}"
        end
      end
    end
    assert_operator done, :>, 600
  end

  def test_a_curve_can_be_published
    g = Cricket::Graph.load('nodes' => [{ 'id' => 'body', 'type' => 'curve_map', 'publish' => true, 'inputs' => { 'x' => 0.5 } }])
    n = g.published.first
    assert_equal %w[points Body], [n.spec.setting, n.title]
    assert_equal 'value', Cricket::Registry['slider'].setting
    g.set_inputs(n, 'points' => [[0, 0.25], [1, 0.75]])
    assert_in_delta 0.5, Cricket::Evaluator.new.run(Cricket::Graph.load(g.to_h)).values['body'][:y]
  end

  def test_a_slip_of_the_finger_is_refused
    r = Cricket::Evaluator.new.run(Cricket::Graph.load('nodes' => [{ 'id' => 'a', 'type' => 'grid_points', 'inputs' => { 'nx' => 400_000, 'ny' => 400_000 } },
                                                                    { 'id' => 'b', 'type' => 'series', 'inputs' => { 'count' => 10_000_000 } }]))
    assert_match(/too many/, r.errors['a'])
    assert_match(/at most/, r.errors['b'])
  end
end
