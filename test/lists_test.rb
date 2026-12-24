# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require_relative '../cricket/engine'

# Maths, Lists, Vectors and Transform nodes, run through real graphs.
class ListsTest < Minitest::Test
  include Cricket

  def run_nodes(*nodes) = Evaluator.new.run(Graph.load('nodes' => nodes))

  def node(type, **inputs)
    r = run_nodes({ id: 'n', type: type, inputs: inputs })
    raise CricketError, r.errors.values.first if r.errors.any?

    @warnings = r.warnings
    r.values['n']
  end

  def one(type, **inputs) = node(type, **inputs).values.first
  def assert_near(a, b, tol = 1e-6) = assert(a.near?(b, tol), "expected #{a.inspect}, got #{b.inspect}")

  def box(w = 10, d = 10, h = 10)
    v = [[0, 0, 0], [w, 0, 0], [w, d, 0], [0, d, 0], [0, 0, h], [w, 0, h], [w, d, h], [0, d, h]].map { |p| V3.new(*p) }
    Mesh.new(v, [[3, 2, 1, 0], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]])
  end

  # Calls a node on engine values that JSON cannot hold, such as meshes.
  def direct(type, **inputs)
    spec = Registry[type]
    args = spec.inputs.transform_values { |p| inputs.key?(p.name) ? inputs[p.name] : Coerce.literal(p.default, p.type) }
    ev = Evaluator.new
    ev.instance_variable_set(:@items, 0)
    ev.instance_variable_set(:@deadline, Float::INFINITY)
    ev.send(:loop_over, spec, args, Context.new, spec.outputs.size == 1 ? spec.outputs.keys.first : nil)
  end

  def test_specs_are_plain_data
    text = JSON.generate(Registry.specs)
    assert_operator text.size, :>, 1000
    Registry.nodes.each_value { |n| assert n.id.start_with?('t_') || (n.doc && n.doc.size > 5), "#{n.id} has no description" }
  end

  # ---- maths -----------------------------------------------------------

  def test_formula
    assert_equal 7, one('formula', formula: 'x*2+1', x: 3)
    assert_equal [11, 22, 33], one('formula', formula: 'x+y', x: [1, 2, 3], y: [10, 20, 30])
    assert_equal [[2, 3], [3, 4]], one('formula', formula: 'x+a', x: [[1, 2], [2, 3]], a: 1)
    assert_equal true, one('formula', formula: 'x > 2', x: 3)
    assert_match(/uses 'y'/, assert_raises(CricketError) { one('formula', formula: 'x+y', x: 3) }.message)
  end

  def test_arithmetic
    assert_equal 5, one('add', a: 2, b: 3)
    assert_equal 6, one('multiply', a: 2, b: 3)
    assert_equal 0.5, one('divide', a: 1, b: 2)
    assert_raises(CricketError) { one('divide', a: 1, b: 0) }
    r = run_nodes({ id: 'v', type: 'vector', inputs: { x: 1, y: 2 } }, { id: 'm', type: 'multiply', inputs: { a: 3, b: '@v' } },
                  { id: 's', type: 'subtract', inputs: { a: '@m', b: '@v' } }, { id: 'bad', type: 'add', inputs: { a: '@v', b: 2 } })
    assert_near V3[2, 4], r.values['s'][:result]
    assert_match(/Cannot add/, r.errors['bad'])
  end

  def test_number_lists
    assert_equal [0, 0.25, 0.5, 0.75, 1], one('range', count: 5)
    assert_equal [5], one('range', start: 5, end: 9, count: 1)
    assert_equal [], one('range', count: 0)
    assert_equal [2, 5, 8], one('series', start: 2, step: 3, count: 3)
    assert_equal [0, 50, 100], one('normalise', values: [5, 10, 15], high: 100)
    assert_equal [0, 0], one('normalise', values: [5, 5])
    assert_equal [], one('normalise', values: [])
    m = node('mass_addition', values: [3, 4, 5])
    assert_equal [[3, 7, 12], [0, 3, 7]], [m[:totals], m[:starts]]
    assert_equal({ low: 2, high: 9, range: 7 }, node('min_max', values: [4, 9, 2]))
    assert_equal({ total: 6, average: 2.0 }, node('sum', values: [1, 2, 3]))
    assert_equal 75, one('remap', value: 0.5, to_low: 50, to_high: 100)
    assert_equal 100, one('remap', value: 2, clamp: true)
    assert_equal [10, 15, 0.3], [one('round_to', value: 12, step: 5), one('round_to', value: 12, step: 5, direction: 'up'), one('round_to', value: 0.31, step: 0.1)]
  end

  def test_random_is_repeatable_and_fixed
    a = one('random', count: 1000, low: 5, high: 10, seed: 3)
    assert_equal a, one('random', count: 1000, low: 5, high: 10, seed: 3)
    assert_equal a.first(10), one('random', count: 10, low: 5, high: 10, seed: 3)
    refute_equal a, one('random', count: 1000, low: 5, high: 10, seed: 4)
    assert a.all? { |v| v >= 5 && v < 10 }
    assert_in_delta 7.5, a.sum / 1000, 0.1
    assert_equal [1, 2, 3, 4, 5, 6], one('random', count: 400, low: 1, high: 6, whole: true).uniq.sort
    # Pinned: designs must not change between versions of Ruby or of Cricket.
    assert_equal [1_565_770_650, 746_686_154, 2_022_612_625], Rng.new(1).then { |r| [r.int, r.int, r.int] }
    firsts = (0...50).map { |s| Rng.new(s).float }
    assert_operator firsts.minmax.then { |lo, hi| hi - lo }, :>, 0.8
  end

  def test_choices
    assert_equal true, one('compare', a: 3, b: 2)
    assert_equal true, one('compare', a: 0.1 + 0.2, b: 0.3, op: '=')
    assert_equal [true, false], one('logic', a: [true, false], b: true)
    assert_equal [1, 2, 3], one('switch', condition: true, yes: [1, 2, 3], no: [9])
    assert_equal [1, 9, 3], one('switch', condition: [true, false, true], yes: [1, 2, 3], no: 9)
    assert_equal [[1, 0], [0, 4]], one('switch', condition: [[true, false], [false, true]], yes: [[1, 2], [3, 4]], no: 0)
    assert_equal [4, 5], one('pick', index: 1, a: 1, b: [4, 5])
    assert_raises(CricketError) { one('pick', index: 3, a: 1) }
  end

  def test_noise
    pts = (0...400).map { |i| [i * 37, i * 11, 0] }
    n = one('noise', point: pts, scale: 500, octaves: 3)
    assert_equal n, one('noise', point: pts, scale: 500, octaves: 3)
    assert n.all? { |v| v.between?(-1, 1) }
    assert_operator n.max, :>, 0.25
    assert_operator n.min, :<, -0.25
    fine = (0..1000).map { |i| Noise.at(V3[i, i * 0.3, 5], scale: 200, seed: 1) }
    assert_operator fine.each_cons(2).map { |a, b| (a - b).abs }.max, :<, 0.02
    grid = one('noise', point: (0...20).map { |i| [i * 500, 0, 0] }, scale: 500)
    assert_operator grid.uniq.size, :>, 10
    refute_equal n, one('noise', point: pts, scale: 500, octaves: 3, seed: 2)
  end

  # ---- lists -----------------------------------------------------------

  def test_choosing_items
    assert_equal 'b', one('item', list: %w[a b c], index: 1)
    assert_equal %w[c a], one('item', list: %w[a b c], index: [-1, 3])
    assert_raises(CricketError) { one('item', list: %w[a b c], index: 3, wrap: false) }
    assert_raises(CricketError) { one('item', list: [], index: 0) }
    assert_equal [2, 4], one('item', list: [[1, 2], [3, 4]], index: 1)
    assert_equal [3, 4], one('row', grid: [[1, 2], [3, 4]], index: 1)
    assert_equal({ first: 1, last: 4, middle: [2, 3] }, node('first_last', list: [1, 2, 3, 4]))
    assert_equal [3, 4], one('sublist', list: [1, 2, 3, 4], start: -2)
    assert_equal({ list: [2, 3], rest: [1, 4] }, node('sublist', list: [1, 2, 3, 4], start: 1, count: 2))
    assert_equal({ picked: [2, 4], rest: [1, 3] }, node('every_nth', list: [1, 2, 3, 4], n: 2, start: 1))
    assert_equal({ kept: [1, 3, 5], removed: [2, 4] }, node('cull_pattern', list: [1, 2, 3, 4, 5]))
    assert_equal({ kept: [1], removed: [2] }, node('filter', list: [1, 2], keep: [true, false]))
    assert_raises(CricketError) { node('filter', list: [1, 2, 3], keep: [true, false]) }
    assert_equal [[3], [1, 2], []], node('dispatch', list: [1, 2, 3], index: [1, 1, 0]).values.first(3)
    assert_equal [1, 9, 3], one('replace_item', list: [1, 2, 3], index: 1, value: 9)
  end

  def test_ordering
    assert_equal [3, 2, 1], one('reverse', list: [1, 2, 3])
    assert_equal({ list: [1, 2, 3], order: [1, 2, 0] }, node('sort_by', list: [3, 1, 2]))
    assert_equal %w[c a b], one('sort_by', list: %w[a b c], keys: [2, 3, 1])
    assert_equal [3, 2, 1], one('sort_by', list: [3, 1, 2], descending: true)
    assert_equal [2, 3, 1], one('shift', list: [1, 2, 3])
    assert_equal [1, 2], one('shift', list: [1, 2, 3], offset: -1, wrap: false)
    s = one('shuffle', list: (1..20).to_a)
    assert_equal (1..20).to_a, s.sort
    refute_equal (1..20).to_a, s
    r = node('random_pick', list: (1..20).to_a, count: 5)
    assert_equal 5, r[:picked].uniq.size
    assert_equal r[:picked].sort, r[:picked]
    assert_equal 15, r[:rest].size
  end

  def test_regrouping
    assert_equal [[1, 2], [3, 4], [5]], one('split_every', list: [1, 2, 3, 4, 5])
    assert_equal [[1, 2], [3, 4]], one('split_every', list: [1, 2, 3, 4, 5], drop_rest: true)
    assert_equal [1, 2, 3, 4], one('flatten', list: [[1, [2]], [3, 4]])
    assert_equal [[1], [2]], one('wrap', list: [1, 2])
    assert_equal [1, 2, 3], one('merge', a: [1, 2], b: 3)
    assert_equal [[1, 2], [3]], one('stack_lists', a: [1, 2], c: 3)
    assert_equal [1, 2, 1, 2], one('repeat', list: [1, 2])
    assert_equal [1, 1, 2, 2], one('repeat', list: [1, 2], order: 'each item')
    assert_equal [7, 7, 7], one('repeat', list: 7, count: 3)
    assert_equal [[1, 3], [2, 4]], one('transpose', grid: [[1, 2], [3, 4]])
    assert_equal [[1, 3], [2]], one('transpose', grid: [[1, 2], [3]])
    assert_equal({ a: [[1, 1], [2, 2]], b: [[8, 9], [8, 9]] }, node('cross', a: [1, 2], b: [8, 9]))
    assert_equal({ a: [1, 2, 3], b: [2, 3, 1] }, node('pairs', list: [1, 2, 3], closed: true))
    assert_equal({ a: [1, 2], b: [2, 3] }, node('pairs', list: [1, 2, 3]))
    assert_equal [1, 8, 2, 9, 3], one('weave', a: [1, 2, 3], b: [8, 9])
    assert_equal [1, 2.5], one('unique', list: [1, 1.001, 2.5, 1])
    assert_equal [0, 0.5, 1], node('list_index', list: %w[a b c])[:fraction]
    g = node('grid_index', grid: [[5, 5, 5], [5, 5, 5]])
    assert_equal [[0, 1, 2], [0, 1, 2]], g[:column]
    assert_equal [[0, 0, 0], [1, 1, 1]], g[:v]
  end

  def test_empty_lists_pass_through
    { reverse: :list, shift: :list, split_every: :list, unique: :list, shuffle: :list, weave: nil, cull_pattern: :list, sublist: :list, pairs: :list, list_index: :list,
      mass_addition: :values }.each do |t, port|
      out = port ? node(t.to_s, port => []) : node(t.to_s, a: [], b: [])
      assert out.values.all?(&:empty?), t
    end
    assert_equal 0, one('length', list: [])
    assert_equal [], one('formula', x: [])
  end

  # ---- vectors ---------------------------------------------------------

  def test_vectors
    assert_near V3[0, 0, -5], one('unit_vector', axis: '-Z', length: 5)
    b = node('between', a: [0, 0, 0], b: [3, 4, 0])
    assert_equal 5, b[:length]
    assert_near V3[6, 8, 0], one('amplitude', vector: [3, 4, 0], length: 10)
    assert_near V3::Z, one('cross_product', a: [5, 0, 0], b: [0, 2, 0])
    assert_equal 90, one('angle', a: [1, 0, 0], b: [0, 1, 0]).round(9)
    assert_equal(-90, one('angle', a: [0, 1, 0], b: [1, 0, 3], axis: [0, 0, 1]).round(9))
    assert_near V3[5, 0, 0], one('midpoint', a: [0, 0, 0], b: [10, 0, 0])
  end

  def test_planes
    assert_near V3::X, one('plane', normal: [1, 0, 0]).z
    f = one('plane', normal: [0, 0, 1], x_axis: [1, 1, 5])
    assert_near V3[1, 1, 0].normalize, f.x
    assert_near V3::X, one('plane', x_axis: [0, 0, 1]).x
    assert_near V3[1, 0, 3], one('plane_xyz', facing: 'XZ').point(1, 3)
    p = one('plane_through', a: [1, 1, 1], b: [2, 1, 1], c: [1, 1, 5])
    assert_near V3::Z, p.y
    a = one('adjust_plane', plane: { origin: [1, 0, 0], normal: [0, 0, 1] }, z: 5, spin: 90)
    assert_near V3[1, 0, 5], a.origin
    assert_near V3::Y, a.x
    assert_near(-V3::Z, one('adjust_plane', plane: [0, 0, 0], flip: true).z)
    assert_near(-V3::Y, one('adjust_plane', plane: [0, 0, 0], tilt: 90).z)
  end

  def test_point_sets
    g = one('grid_points', nx: 3, ny: 2, centred: true)
    assert_equal [2, 3], [g.size, g[0].size]
    assert_near V3[-100, -50], g[0][0]
    h = one('hex_points', nx: 4, ny: 4, spacing: 50).flatten
    h.each { |p| assert_in_delta 50, h.map { |q| p.distance(q) }.min(2).last, 1e-6 }
    r = one('polar_points', rings: 3, per_ring: 8)
    assert_equal [100, 250, 400], r.map { |k| k[0].length.round }
    s = node('sphere_points', count: 50, from: 0.5)
    s[:points].each { |p| assert_in_delta 500, p.length, 1e-6; assert_operator p.z, :>, 0 }
    s[:planes].zip(s[:points]) { |f, p| assert_near p.normalize, f.z }
  end

  def test_random_points
    a = one('random_points', count: 200, spacing: 40)
    assert_equal 200, a.size
    assert_operator a.combination(2).map { |p, q| p.distance(q) }.min, :>=, 40
    assert_equal a, one('random_points', count: 200, spacing: 40)
    few = one('random_points', count: 200, spacing: 300)
    assert_operator few.size, :<, 30
    assert_match(/Only/, @warnings['n'].first)
    ring = { points: [[0, 0, 5], [100, 0, 5], [0, 100, 5]], closed: true }
    one('random_points', count: 50, boundary: ring).each { |p| assert p.x + p.y <= 100 && p.x >= 0 && p.y >= 0 && (p.z - 5).abs < 1e-9 }
  end

  def test_fields
    a = node('attractor', point: [[0, 0, 0], [50, 0, 0], [500, 0, 0]], attractors: [[0, 0, 0]], radius: 100, falloff: 'linear')
    assert_equal [1, 0.5, 0], a[:strength]
    assert_equal [0, 50, 500], a[:distance]
    c = node('curve_attractor', point: [5, 30, 0], curves: [{ points: [[0, 0, 0], [10, 0, 0]] }], radius: 100, falloff: 'linear')
    assert_in_delta 0.7, c[:strength]
    v = one('field_vortex', point: [100, 0, 0], falloff: 'linear')
    assert_near V3[0, 90, 0], v
    assert_in_delta 100, one('noise_vector', point: [5, 6, 7], kind: 'flow').length, 1e-9
    n = node('closest_point', point: [0, 0, 0], points: [[0, 0, 0], [5, 0, 0], [3, 0, 0]], skip_same: true)
    assert_equal [2, 3], [n[:index], n[:distance]]
    i = node('inside_curve', points: [[5, 5, 0], [50, 5, 0]], curves: [{ points: [[0, 0, 0], [10, 0, 0], [10, 10, 0], [0, 10, 0]], closed: true }])
    assert_equal [true, false], i[:inside]
  end

  # ---- transform -------------------------------------------------------

  def test_moves_keep_the_type
    items = { mesh: box, curve: Curve.circle, surface: Surface.new([[V3[0, 0], V3[1, 0]], [V3[0, 1], V3[1, 1]]]), copy: Instance.new([box]), point: V3[1, 2, 3] }
    items.each_value do |g|
      { 'move' => { by: V3[1, 2, 3] }, 'rotate' => {}, 'scale' => { factor: 2 }, 'mirror' => {}, 'orient' => { to: Frame.new(V3[9, 0, 0], V3::Y, V3::Z) } }.each do |t, o|
        assert_instance_of g.class, direct(t, geometry: g, **o)[:geometry], t
      end
    end
    assert_near V3[0, 1, 0], direct('rotate', geometry: V3::X)[:geometry]
    assert_near V3[2, 3, 4], direct('scale', geometry: V3[1, 1, 1], x: 2, y: 3, z: 4)[:geometry]
    assert_near V3[9, 0, 0], direct('mirror', geometry: V3[1, 0, 0], plane: Frame.from_normal(V3[5, 0, 0], V3::X))[:geometry]
    assert_near V3[9, 1, 2], direct('orient', geometry: V3[1, 2, 0], to: Frame.new(V3[9, 0, 0], V3::Y, V3::Z))[:geometry]
    m = direct('mirror', geometry: box)[:geometry]
    assert_in_delta 1000, m.volume, 1e-6
  end

  def test_arrays
    b = box
    l = direct('array_linear', geometry: b, by: V3[20, 0, 0], count: 4)[:geometry]
    assert_equal [0, 20, 40, 60], l.map { |k| k.xform.o.x }
    assert(l.all? { |k| k.shape.equal?(l[0].shape) })
    assert_instance_of Curve, direct('array_linear', geometry: Curve.circle)[:geometry][0]
    p = direct('array_polar', geometry: V3[100, 0, 0], count: 4, rise: 5)[:geometry]
    assert_near V3[0, 100, 5], p[1]
    half = direct('array_polar', geometry: V3[100, 0, 0], count: 3, angle: 180)[:geometry]
    assert_near V3[-100, 0, 0], half.last
    assert_equal 24, direct('array_grid', geometry: b, nx: 2, ny: 3, nz: 4)[:geometry].size
    c = direct('array_along_curve', geometry: b, curve: Curve.circle, count: 12)[:geometry]
    assert_equal 12, c.size
    c.each { |k| assert_near V3::Z, k.xform.z }
    assert_equal [], direct('array_linear', geometry: b, count: 0)[:geometry]
  end

  def test_place_shares_one_shape
    b = box
    planes = Array.new(3) { |i| Array.new(4) { |j| Frame.new(V3[i * 50, j * 50, 0]) } }
    out = direct('place', shape: [b], planes: planes)[:copies]
    assert_equal [3, 4], [out.size, out[0].size]
    shapes = out.flatten.map(&:shape)
    assert(shapes.all? { |s| s.equal?(shapes[0]) })
    again = direct('place', shape: b, planes: planes[0])[:copies]
    assert_same shapes[0], again[0].shape, 'a second run reuses the shape, so SketchUp can keep its component'
    s = direct('place', shape: b, planes: planes[0], scale: [1, 2, V3[1, 1, 3], 1], turn: [90], colours: ['#ff0000'])[:copies]
    assert_near V3[0, 0, 3], s[2].xform.z
    assert_near V3[0, 2, 0], s[1].xform.x
    assert_equal '#ff0000', s[3].color
    nested = direct('place', shape: [b, *again.first(2)], planes: planes[0])[:copies]
    a1 = direct('place', shape: [b, again[0]], planes: planes[0])[:copies][0].shape
    a2 = direct('place', shape: [b, again[1]], planes: planes[0])[:copies][0].shape
    refute_same a1, a2
    assert_same a1, direct('place', shape: [b, again[0]], planes: planes[1])[:copies][0].shape, 'groups that begin alike are both remembered'
    assert_same a2, direct('place', shape: [b, again[1]], planes: planes[1])[:copies][0].shape
    assert_equal 4, nested.size, 'a group of copies stays together: one copy for each plane'
    assert_equal 1, nested.map { |k| k.shape.object_id }.uniq.size
    assert_equal 12, nested.flat_map { |k| FrameTools.bake(k) }.size
    assert_near FrameTools.bounds(FrameTools.points_of(again[1])).last + planes[0][3].origin, FrameTools.bounds(FrameTools.points_of(nested[3])).last
    red = direct('place', shape: [b, *again.first(2)], planes: planes[0], colours: ['#ff0000'])[:copies]
    assert_equal 12, red.size, 'a colour goes to every copy inside'
    assert(red.all? { |k| k.color == '#ff0000' })
    assert_equal [], direct('place', shape: b, planes: [])[:copies]
    assert_raises(CricketError) { direct('place', shape: b, planes: planes[0], scale: [1, 2]) }
    assert_raises(CricketError) { direct('place', shape: V3::O, planes: planes[0]) }
    from = direct('place', shape: b, planes: [Frame.new], from: Frame.new(V3[0, 0, 10]))[:copies][0]
    assert_near V3[0, 0, -10], from.xform.point(V3::O)
  end

  def test_place_choice
    a = box
    b = box(5)
    planes = Array.new(5) { |i| Frame.new(V3[i, 0, 0]) }
    c = direct('place_choice', shapes: [a, [b]], index: [0, 1, 0, 1, 2], planes: planes)[:copies]
    assert_equal 2, c.map { |k| k.shape.object_id }.uniq.size
    assert_same a, c[4].shape[0]
    assert_same b, c[3].shape[0]
  end

  def test_deformers
    tower = Array.new(5) { |i| box.transform(Xform.translate(V3[-5, -5, i * 10])) }
    t = direct('twist', geometry: tower, angle: 90, divide: 0)[:geometry]
    assert_near V3[5, -5, 50], t[4].verts[4]
    assert_near V3[-5, -5, 0], t[0].verts[0]
    assert_near t[0].verts[4], t[1].verts[0]
    p = direct('taper', geometry: tower, top: 0)[:geometry]
    assert_near V3[0, 0, 50], p[4].verts[6]
    line = Curve.new(Array.new(51) { |i| V3[0, 0, i] })
    b = direct('bend', geometry: line, angle: 90)[:geometry]
    assert_in_delta 50, b.length, 0.02
    r = 50 / (Math::PI / 2)
    assert_near V3[r, 0, r], b.points.last
    assert_near V3::X, b.tangent(1), 0.02
    short = direct('bend', geometry: line, angle: 90, height: 25)[:geometry]
    assert_in_delta 50, short.length, 0.02
    f = direct('bend_along_curve', geometry: line, curve: Curve.arc(Frame.new, 100, 0, 180))[:geometry]
    assert_near V3[-100, 0, 0], f.points.last, 1e-3
    copy = Instance.new([box], Xform.translate(V3[0, 0, 40]), color: '#123456')
    k = direct('twist', geometry: copy, height: 50, angle: 10)[:geometry]
    assert_instance_of Mesh, k
    assert_equal '#123456', k.color
    d = direct('displace', geometry: box, amount: 5, direction: V3::Z, divide: 0)[:geometry]
    d.verts.zip(box.verts) { |u, v| assert_equal [u.x, u.y], [v.x, v.y]; assert_operator (u.z - v.z).abs, :<=, 5 }
    assert_raises(CricketError) { direct('twist', geometry: Curve.circle) }
  end

  def test_jitter
    pts = Array.new(300) { V3::O }
    j = direct('jitter', geometry: pts, amount: 10)[:geometry]
    assert j.all? { |p| p.length <= 10 + 1e-9 }
    assert_equal 300, j.uniq.size
    assert_equal j, direct('jitter', geometry: pts, amount: 10)[:geometry]
    assert(direct('jitter', geometry: pts, direction: 'flat')[:geometry].all? { |p| p.z.zero? })
    m = direct('jitter', geometry: [box], amount: 0, turn: 45)[:geometry][0]
    assert_near V3[5, 5, 5], m.verts.sum(V3::O) / 8
  end

  def test_bake
    c = direct('array_linear', geometry: box, count: 3)[:geometry]
    m = direct('bake', geometry: c)[:geometry]
    assert_equal [Mesh] * 3, m.map(&:class)
    assert_near V3[200, 0, 0], m[2].verts[0]
  end

  def test_speed
    t = ->(label, limit = 2000, &b) { a = Process.clock_gettime(Process::CLOCK_MONOTONIC); b.call; ms = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - a) * 1000; puts format('%-28s %6.0f ms', label, ms); assert_operator ms, :<, limit, label }
    puts
    pts = Array.new(100) { |i| Array.new(100) { |j| V3[i * 20, j * 20, 0] } }
    planes = pts.flatten.map { |p| Frame.new(p) }
    xs = Array.new(10_000) { |i| i * 0.1 }
    t.('formula x 10k') { direct('formula', formula: 'x*2 + sin(x*10)*a', x: xs, a: 3) }
    t.('remap x 10k') { direct('remap', value: xs) }
    t.('noise x 10k, 2 layers') { direct('noise', point: pts) }
    t.('attractor x 10k, 3 centres') { direct('attractor', point: pts, attractors: [V3[0, 0], V3[500, 90], V3[900, 900]]) }
    t.('curve attractor x 10k') { direct('curve_attractor', point: pts, curves: [Curve.circle(Frame.new(V3[1000, 1000, 0]), 600)]) }
    t.('move x 10k points') { direct('move', geometry: pts, by: V3[1, 2, 3]) }
    t.('place x 10k') { direct('place', shape: box, planes: planes, turn: [30], scale: [2]) }
    t.('grid of 10k points') { direct('grid_points', nx: 100, ny: 100) }
    t.('sort 10k') { direct('sort_by', list: xs, keys: xs.reverse) }
    t.('curve through 2k points') { direct('curve_through', points: Array.new(2000) { |i| V3[i * 10, i % 7, i % 3] }) }
    t.('phyllotaxis 10k') { direct('phyllotaxis', count: 10_000) }
    t.('random points 2k spaced') { direct('random_points', count: 2000, spacing: 10) }
  end
end
