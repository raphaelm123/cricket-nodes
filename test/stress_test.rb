# frozen_string_literal: true

# Throws wrong input at the whole library: several wrong inputs at once, wrong kinds of things through wires, broken
# geometry, counts that multiply into millions, damaged recipes and nodes wired at random. Nothing may crash, hang
# or show a person an error from the inside of the program.
#   SLICE=0/3 runs a third.   SEED=7 tries other cases.   CASES=20 tries more for every node.   LIMIT=20 for a busy computer.
require 'minitest/autorun'
require 'timeout'
require_relative '../cricket/engine'

class StressTest < Minitest::Test
  include Cricket

  SEED = (ENV['SEED'] || 1).to_i
  CASES = (ENV['CASES'] || 5).to_i
  LIMIT = (ENV['LIMIT'] || 15).to_i # seconds
  SLICE, OF = (ENV['SLICE'] || '0/1').split('/').map(&:to_i)
  Hang = Class.new(Exception) # not a StandardError, so that nothing in between catches it
  INSIDE = /\A\w*(Error|Exception): |cannot work with this input|undefined (method|local)|\bnil\b|NilClass|NoMethod|wrong number|can't be coerced|cannot be coerced|comparison of|no implicit|Cricket::|internal/i

  SOURCES = [
    { id: 'mesh', type: 'box', inputs: { width: 300, depth: 200, height: 400 } },
    { id: 'curve', type: 'polyline', inputs: { points: [[0, 0, 0], [600, 0, 0], [600, 400, 0], [900, 500, 0]] } },
    { id: 'ring', type: 'rectangle', inputs: { width: 900, height: 600 } },
    { id: 'rings', type: 'polyline', inputs: { points: [[[0, 0, 0], [400, 0, 0], [400, 300, 0]], [[0, 0, 500], [500, 0, 500], [400, 400, 500]]], closed: true } },
    { id: 'open2', type: 'line', inputs: { from: [[0, 0, 0], [0, 500, 100]], to: [[1000, 0, 0], [1000, 500, 300]] } },
    { id: 'surface', type: 'surface_from_function', inputs: { formula: 'a * sin(180*u) * sin(180*v)', width: 2000, depth: 1500, nx: 8, ny: 8, a: 400 } },
    { id: 'photo', type: 'picture', inputs: {} },
    { id: 'snap', type: 'assembly_part', inputs: { geometry: '@mesh' } },
    { id: 'sheet', type: 'fold_pattern', inputs: { columns: 3, rows: 3 } },
    { id: 'pts', type: 'random_points', inputs: { count: 14, size_x: 1500, size_y: 1200, seed: 3 } }
  ].freeze
  GOOD = { number: 2, int: 2, bool: true, text: 'x', point: [100, 200, 300], vector: [0, 0, 250], plane: [50, 50, 0], curve: '@curve',
           surface: '@surface', mesh: '@mesh', field: '@mesh', geometry: '@mesh', color: '#336699', any: 3 }.freeze
  GOOD_LISTS = { number: [1, 2, 3, 4], int: [0, 1, 2, 1], bool: [true, false, true, true], text: %w[a b], point: '@pts', vector: [[0, 0, 100], [0, 50, 100]],
                 plane: '@pts', curve: ['@rings'], surface: ['@surface'], mesh: ['@mesh'], field: ['@mesh'], geometry: ['@mesh'], color: ['#336699', '#ffcc00'], any: [5, 6, 7, 8] }.freeze
  BLOCKS = { 'my:step' => { name: 'Step', inputs: [{ name: 'shape', label: 'Shape', type: 'any' }], outputs: [{ name: 'out', label: 'Out', type: 'any', from: 'm.geometry' }],
                            nodes: [{ id: 'm', type: 'move', inputs: { geometry: { from: 'in:shape' }, by: [10, 0, 5] } }] } }.freeze
  BOX = Solids.box(Frame.new, 0, 300, 0, 200, 0, 400)
  PICKED = Struct.new(:meshes, :curves, :points, :places, :key, :note, :components).new([BOX], [Curve.new([V3::O, V3.new(500, 0, 0)])], [V3::O], [Frame.new], 1, nil, [])
  SAMPLES = JSON.parse(File.read(File.join(__dir__, 'fixtures', 'node_samples.json'), encoding: 'UTF-8')).freeze

  # ---- things that go wrong --------------------------------------------------------------------

  def self.line(*pts, closed: false) = Curve.new(pts.map { |p| V3.new(*p) }, closed: closed)

  # Values as they come through a wire.
  WIRED = begin
    o = V3::O
    x = ->(a, b = 0, c = 0) { V3.new(a, b, c) }
    {
      mesh_empty: Mesh.new([], []), mesh_no_faces: Mesh.new([o, x.(1), x.(0, 1)], []), mesh_flat_box: Mesh.new(BOX.verts.map { |p| x.(p.x, p.y) }, BOX.faces),
      mesh_point: Mesh.new([o, o, o], [[0, 1, 2]]), mesh_line: Mesh.new([o, x.(1), x.(2)], [[0, 1, 2]]), mesh_open: Mesh.new(BOX.verts, BOX.faces.drop(1)),
      mesh_inside_out: Mesh.new(BOX.verts, BOX.faces.map(&:reverse)), mesh_twice: Mesh.new(BOX.verts, BOX.faces + BOX.faces), mesh_tiny: Mesh.new(BOX.verts.map { |p| p * 1e-9 }, BOX.faces),
      mesh_huge: Mesh.new(BOX.verts.map { |p| p * 1e9 }, BOX.faces), mesh_bow: Mesh.new([o, x.(100, 100), x.(100), x.(0, 100)], [[0, 1, 2, 3]]),
      mesh_warped: Mesh.new([o, x.(100, 0, 50), x.(100, 100), x.(0, 100, 50)], [[0, 1, 2, 3]]),
      curve_none: Curve.new([]), curve_one: line([1, 2, 3]), curve_one_closed: line([1, 2, 3], closed: true), curve_same: line([5, 5, 5], [5, 5, 5]),
      curve_same_closed: line([5, 5, 5], [5, 5, 5], [5, 5, 5], closed: true), curve_two_closed: line([0, 0, 0], [100, 0, 0], closed: true), curve_up: line([0, 0, 0], [0, 0, 1000]),
      curve_straight_closed: line([0, 0, 0], [500, 0, 0], [1000, 0, 0], closed: true), curve_back: line([0, 0, 0], [500, 0, 0], [0, 0, 0], [500, 0, 0]),
      curve_repeats: line([0, 0, 0], [0, 0, 0], [900, 0, 0], [900, 600, 0], [900, 600, 0], [0, 600, 0], [0, 0, 0], closed: true), curve_eight: line([0, 0, 0], [500, 500, 0], [500, 0, 0], [0, 500, 0], closed: true),
      curve_skew: line([0, 0, 0], [500, 0, 100], [500, 500, -200], [0, 500, 300], closed: true), curve_huge: line([0, 0, 0], [1e9, 0, 0], [1e9, 1e9, 0], closed: true),
      surface_none: Surface.new([]), surface_empty: Surface.new([[], []]), surface_one: Surface.new([[o]]), surface_row: Surface.new([[o, x.(100), x.(200)]]),
      surface_same: Surface.new([[o, o], [o, o]]), surface_line: Surface.new([[o, x.(100)], [x.(200), x.(300)]]), surface_upright: Surface.new([[o, x.(500)], [x.(0, 0, 500), x.(500, 0, 500)]]),
      field: Field.ball(o, 200.0), field_zero: Field.ball(o, 0.0), point: o, point_far: x.(1e12, -1e12, 1e12), plane: Frame.from_normal(x.(10, 20, 30), x.(1, 1, 1)),
      copy: Instance.new([BOX]), copy_none: Instance.new([]), copy_flat: Instance.new([BOX], Xform.scale(o, 0)), transform_zero: Xform.scale(o, 0)
    }.freeze
  end

  # Values as a person could type them, or a recipe could hold them.
  TYPED = [
    0, -5, 1, 3, 0.5, 1e-9, 1e12, -1e12, 1000, 90, true, false, '', 'nonsense', '5', '1,2,3', '--,..', 'x/0', '#ff0000', 'word ' * 100,
    [0, 0, 0], [1e12, 1e12, 0], [100, 50, 20], [], [nil], [[]], [1, 2], [1, 2, 3, 4], [1, nil, 3], [5, 3, 1, -2], [2, 2, 2], [1, 'a', [0, 0, 0], true], [[[[[[1]]]]]], [[1, 2], [3, 4]], [[1, 2, 3], [4]],
    %w[a b c], [true, false], [[0, 0, 0], nil, [100, 100, 0]], [[7, 7, 7], [7, 7, 7], [7, 7, 7]], [[0, 0, 0], [100, 0, 0], [200, 0, 0]], [[[0, 0, 0], [100, 0, 0], [5, 5, 5]], [[0, 100, 0]]],
    {}, { 'a' => 1 }, { 'origin' => [0, 0, 0], 'normal' => [0, 0, 0] }, { 'origin' => [0, 0, 0], 'x' => [0, 0, 0], 'y' => [0, 0, 0] }, { 'origin' => [1, 2, 3, 4] }, { 'origin' => 'here' }, { 'origin' => [nil, 1, 'a'] },
    { 'normal' => 5 }, { 'origin' => [0, 0, 0], 'x' => 1, 'y' => 'b' }, { 'points' => 5 }, { 'points' => [1, 2] }, { 'points' => [] }, { 'points' => ['a', nil] }, { 'points' => [[0, 0, 0]] }, { 'points' => [[1, 2, 3, 4]] },
    { 'points' => [[0, 0, 0], [0, 0, 0]], 'closed' => true }
  ].freeze

  # ---- running --------------------------------------------------------------------------------

  def good_inputs(n)
    given = SAMPLES[n.id] || {}
    n.inputs.each_value.with_object({}) do |p, h|
      if given.key?(p.name.to_s) then h[p.name.to_s] = given[p.name.to_s]
      elsif p.required then h[p.name.to_s] = p.access == :item || p.access == :tree ? GOOD[p.type] : GOOD_LISTS[p.type]
      end
    end
  end

  def wrapped(value, how)
    case how
    when 0, 1 then value
    when 2 then [value]
    when 3 then [value, nil, value]
    when 4 then [[value, value], [value]]
    else [value, *WIRED.values.values_at(how * 5)]
    end
  end

  def held(value)
    NodeType.new('held:any', 'Value', category: 'Lists', doc: '').tap do |t|
      t.output :value, :any
      t.compute { { value: value } }
    end
  end

  # wired: { input => [name in WIRED, way of wrapping it] }
  def run_node(type, inputs, wired = {})
    g = Graph.load(JSON.generate(nodes: SOURCES + [{ id: 'it', type: type, inputs: inputs }], blocks: BLOCKS))
    wired.each do |name, (key, how)|
      id = "wired_#{name}"
      g.nodes[id] = Graph::Node.new(id: id, type: "held:#{key}#{how}", inputs: {}).tap { |n| n.spec = held(wrapped(WIRED.fetch(key), how)) }
      g['it'].inputs[name] = { 'from' => "#{id}.value" }
    end
    evaluate(g, 'it')
  end

  # The things every case starts from are only made once.
  def evaluate(graph, only = nil, budget: 20)
    @start ||= Evaluator.new.tap { |e| e.run(Graph.load(JSON.generate(nodes: SOURCES)), Context.new(picks: { 'picked' => PICKED })) }.cache
    ev = Evaluator.new(budget: budget)
    ev.cache.merge!(@start)
    ev.run(graph, Context.new(picks: { 'picked' => PICKED }), only: only)
  end

  # => what is wrong with a case, or nil
  def fault
    r = Timeout.timeout(LIMIT, Hang) { yield }
    return unless r.is_a?(Result)

    e = r.errors.values.find { |m| m.match?(INSIDE) }
    e || broken(r.values.values)
  rescue CricketError => e
    e.message.match?(INSIDE) ? e.message : nil
  rescue Hang
    "still busy after #{LIMIT} seconds"
  rescue StandardError, SystemStackError, NoMemoryError => e
    "CRASH #{e.class}: #{e.message[0, 160]} at #{e.backtrace&.first}"
  end

  def broken(v)
    case v
    when Array then v.each { |x| b = broken(x) and return b } && nil
    when Hash then broken(v.values)
    when Float, V3 then 'a result is not a number' unless v.finite?
    when Curve then 'a point of a curve is not a number' unless v.points.all?(&:finite?)
    when Surface then 'a point of a surface is not a number' unless v.rows.flatten.all?(&:finite?)
    when Frame then broken([v.origin, v.x, v.y, v.z])
    when Mesh
      return 'a point of a mesh is not a number' unless v.verts.all?(&:finite?)

      'a face uses a missing point' unless v.faces.all? { |f| f.all? { |i| i.is_a?(Integer) && i >= 0 && i < v.verts.size } }
    end
  end

  def mine(list) = list.each_with_index.select { |_, i| i % OF == SLICE }.map(&:first)
  def report(bad) = assert_empty(bad, "#{bad.size} problems (SEED=#{SEED})\n#{bad.join("\n")}")

  # A wrong value for an input: { typed } or [name in WIRED, way of wrapping]
  def wrong(port, rng)
    return [WIRED.keys.sample(random: rng), rng.rand(7)] if port.wire && rng.rand < 0.4
    return "@#{SOURCES.sample(random: rng)[:id]}" if port.wire && rng.rand < 0.15
    return [port.max, port.max && (port.max + 1), port.min, port.min && (port.min - 1)].compact.sample(random: rng) if rng.rand < 0.2 && port.min && port.type == :number

    TYPED.sample(random: rng)
  end

  # ---- the tests ------------------------------------------------------------------------------

  def test_several_wrong_inputs_at_once
    bad = mine(Registry.nodes.values.reject { |n| n.id == 'script' || n.inputs.empty? }).flat_map do |n|
      ports = n.inputs.values
      Array.new(CASES) do |k|
        rng = Random.new((SEED * 1_000_003) + (n.id.sum * 1009) + k)
        chosen = ports.sample(1 + rng.rand(3), random: rng).to_h { |p| [p.name.to_s, wrong(p, rng)] }
        wired, typed = chosen.partition { |_, v| v.is_a?(Array) && WIRED.key?(v[0]) }.map(&:to_h)
        f = fault { run_node(n.id, good_inputs(n).except(*wired.keys).merge(typed), wired) }
        f && "#{n.id} #{chosen.inspect[0, 300]}: #{f}"
      end.compact
    end
    report(bad)
  end

  # Counts that are fine alone, and together make millions. Each must be refused before the work starts.
  TOO_MUCH = {
    'surface_to_mesh' => { u: 1000, v: 1000 }, 'divide_surface' => { u: 1000, v: 1000 }, 'iso_curves' => { count: 2000, detail: 1000 }, 'weave_surface' => { u: 200, v: 200, detail: 24 },
    'network_surface' => { u: 1000, v: 1000 }, 'hex_grid' => { columns: 500, rows: 500 }, 'waffle' => { count_x: 200, count_y: 200 }, 'fold_thick' => { holes: 0.05, spacing: 1 }, 'maze' => { size: 1 },
    'array_grid' => { nx: 10_000, ny: 10_000 }, 'grid_points' => { nx: 500_000, ny: 500_000 }, 'hex_points' => { nx: 500_000, ny: 500_000 }, 'polar_points' => { rings: 500_000, per_ring: 500_000 },
    'morph_to_surface' => { u: 1000, v: 1000 }, 'fold_onto' => { columns: 60, rows: 60 }
  }.freeze

  def test_counts_that_multiply_are_refused_at_once
    mine(TOO_MUCH.to_a).each do |type, inputs|
      t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      r = Timeout.timeout(LIMIT, Hang) { run_node(type, good_inputs(Registry[type]).merge(inputs.transform_keys(&:to_s))) }
      assert r.errors['it'], "#{type} #{inputs} was not refused"
      refute_match INSIDE, r.errors['it'], type
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - t, :<, 5, "#{type} #{inputs} took too long to refuse"
    end
  end

  # Each of these once showed an error from the inside of the program, or ran for minutes.
  def test_what_went_wrong_before
    { ['contour', 'geometry', :mesh_empty] => /empty/, ['field_mesh', 'field', :point] => /no size/, ['reverse_curve', 'curve', :curve_none] => /no points/,
      ['divide_surface', 'surface', :surface_row] => /not complete/ }.each do |(type, input, key), says|
      assert_match says, run_node(type, good_inputs(Registry[type]).except(input), { input => [key, 0] }).errors['it'].to_s, type
    end
    { 'formula_curve' => [{ x: 't > 3' }, /number/], 'flatten' => [{ list: [1, 2], levels: 1e12 }, /at most/], 'soap_film' => [{ detail: 5 }, /Detail/],
      'reverse_curve' => [{ curve: { origin: [0, 0, 0] } }, /Expected curve/] }.each do |type, (inputs, says)|
      assert_match says, run_node(type, good_inputs(Registry[type]).merge(inputs.transform_keys(&:to_s))).errors['it'].to_s, type
    end
  end

  def test_typed_in_planes_and_curves
    flat = Coerce.literal({ 'origin' => [1, 2, 3], 'normal' => [0, 0, 1] }, :plane)
    assert_equal V3.new(1, 2, 3), flat.origin
    assert_equal V3.new(1, 2, 3), Coerce.literal({ 'origin' => [1, 2, 3], 'normal' => [0, 0, 1] }, :point)
    assert_equal 2, Coerce.literal({ 'points' => [[0, 0], [5, 5]] }, :curve).points.size
    assert_equal V3.new(5, 6, 0), Coerce.literal('5, 6', :point)
    [[{ 'origin' => [1, 2, 3, 4] }, :plane], [{ 'origin' => 'here' }, :plane], [{ 'points' => 5 }, :curve], [{ 'points' => [1] }, :curve], [{ 'origin' => [0, 0, 0] }, :number], [{ 'origin' => [0, 0, 0] }, :curve],
     [{}, :number], [[1e400, 0, 0], :point], ['1e999', :number], ['-,.', :point], [10**400, :number]].each do |value, type|
      e = assert_raises(CricketError, "#{value.inspect[0, 60]} as #{type}") { Coerce.literal(value, type) }
      refute_match INSIDE, e.message
    end
  end

  # ---- recipes --------------------------------------------------------------------------------

  RECIPE = {
    'cricket' => 1, 'name' => 'Test', 'doc' => 'x', 'draft' => { 'on' => true, 'skip' => ['out'] },
    'nodes' => [{ 'id' => 'h', 'type' => 'slider', 'label' => 'Height', 'publish' => true, 'inputs' => { 'value' => 30, 'min' => 1, 'max' => 60 }, 'pos' => [0, 0] },
                { 'id' => 'kind', 'type' => 'choice', 'publish' => true, 'inputs' => { 'options' => %w[A B], 'value' => 'A' } },
                { 'id' => 'b', 'type' => 'box', 'inputs' => { 'width' => 20, 'height' => { 'from' => 'h' } }, 'pos' => [200, 0], 'note' => 'n' },
                { 'id' => 's', 'type' => 'my:step', 'inputs' => { 'shape' => { 'from' => 'b.mesh' } }, 'pos' => [300, 0] },
                { 'id' => 'l', 'type' => 'loop', 'inputs' => { 'node' => 'Step', 'times' => 3, 'a' => { 'from' => 's.out' } } },
                { 'id' => 'j', 'type' => 'merge', 'inputs' => { 'a' => { 'from' => ['b.mesh', 'l.every_a'] } } },
                { 'id' => 'out', 'type' => 'output', 'inputs' => { 'geometry' => { 'from' => 'j' }, 'name' => 'Part' } }],
    'groups' => [{ 'title' => 'All', 'nodes' => %w[h b], 'color' => '#fff' }], 'states' => [{ 'name' => 'Tall', 'values' => { 'h' => { 'value' => 50 }, 'kind' => { 'value' => 'B' } } }],
    'blocks' => JSON.parse(JSON.generate(BLOCKS))
  }.freeze
  ODD = [nil, 0, -1, 1.5, true, '', 'nonsense', 'b.nowhere', '@s.out', 'my:step', [], [false], [[]], {}, { 'from' => 'nowhere' }, { 'from' => false }, { 'from' => [] }, { 'from' => 5 }, { 'from' => 'out' }, { 'x' => 5 }].freeze

  def places(v, at = [])
    here = at.empty? ? [] : [at]
    case v
    when Hash then here + v.flat_map { |k, x| places(x, at + [k]) }
    when Array then here + v.each_with_index.flat_map { |x, i| places(x, at + [i]) }
    else here
    end
  end

  def damaged(at, value)
    h = JSON.parse(JSON.generate(RECIPE))
    inside = at[0..-2].inject(h) { |x, k| x[k] }
    if value != :gone then inside[at[-1]] = value
    elsif inside.is_a?(Array) then inside.delete_at(at[-1])
    else inside.delete(at[-1])
    end
    h
  end

  # Every value of a saved recipe removed, or replaced by something odd.
  def test_damaged_recipes

    bad = mine(places(RECIPE).product([:gone, *ODD])).filter_map do |at, value|
      f = fault do
        g = Graph.load(JSON.generate(damaged(at, value)))
        g.to_json
        evaluate(g)
      end
      f && "#{at.join('.')} = #{value.inspect}: #{f}"
    end
    report(bad)
  end

  def test_wires_that_lead_nowhere_or_round
    box = ->(id, from) { { id: id, type: 'move', inputs: { geometry: { from: from }, by: [1, 0, 0] } } }
    { 'loop' => [box.('a', 'b'), box.('b', 'a')], 'graph' => [box.('a', 'a')], 'a' => [box.('a', 'nowhere')], 'it' => [{ id: 'b', type: 'box' }, box.('it', 'b.nothing')] }.each_value do |nodes|
      r = evaluate(Graph.load(nodes: nodes))
      refute_empty r.errors
      r.errors.each_value { |m| refute_match INSIDE, m }
    end
    ['', '{', '[]', '5', 'null', '{"nodes": 5}', '{"nodes": [{"id": "a", "type": "nothing"}]}', '{"nodes": [{"id": "a b", "type": "box"}]}', "#{'[' * 300}#{']' * 300}"].each do |text|
      assert_raises(CricketError, text[0, 40]) { Graph.load(text) }
    end
  end

  # 5 to 15 nodes, each input either left alone, typed or wired to any node before it.
  def test_nodes_wired_at_random
    types = Registry.nodes.values.reject { |n| %w[script loop output].include?(n.id) || n.inputs.empty? }
    bad = mine((0...(CASES * 24)).to_a).filter_map do |k|
      rng = Random.new((SEED * 7_000_003) + k)
      nodes = SOURCES.dup
      rng.rand(5..15).times do |i|
        n = types.sample(random: rng)
        inputs = good_inputs(n)
        n.inputs.values.select(&:wire).sample(rng.rand(1..3), random: rng).each do |p|
          from = nodes.sample(random: rng)
          inputs[p.name.to_s] = { from: "#{from[:id]}.#{Registry[from[:type]].outputs.keys.sample(random: rng)}" }
        end
        nodes += [{ id: "n#{i}", type: n.id, inputs: inputs }]
      end
      f = fault { evaluate(Graph.load(JSON.generate(nodes: nodes)), budget: 3) } # long lists stop politely after 3 seconds
      f && "recipe #{k} (#{nodes.drop(SOURCES.size).map { |n| n[:type] }.join(', ')}): #{f}"
    end
    report(bad)
  end
end
