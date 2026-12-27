# frozen_string_literal: true

require_relative 'solid_helper'

# Align, Distribute, Fit to size and Apply transform, against boxes measured from the corners themselves.
class ArrangingTest < Minitest::Test
  include SolidHelper

  AX = %i[x y z].freeze

  def setup = @r = Random.new(41)
  def num(a, b) = @r.rand(a.to_f..b)
  def spot(far = 900) = V3[num(-far, far), num(-far, far), num(-far, far)]
  def turn = Xform.translate(spot) * Xform.rotate(spot, V3[num(-1, 1), num(-1, 1), num(0.1, 1)], num(0, 360))
  def box(w = num(10, 400), d = num(10, 400), h = num(10, 400), at = spot) = Solids.box(Frame.new(at), 0, w, 0, d, 0, h)
  def refused(match, &) = assert_match(match, assert_raises(CricketError, &).message)

  # Every corner by hand, without the engine's own measuring: matrix times point, copies inside copies too.
  def corners(g, moves = [])
    case g
    when Instance then g.shape.flat_map { |s| corners(s, [g.xform, *moves]) }
    when Array then g.flat_map { |s| corners(s, moves) }
    else
      pts = g.is_a?(V3) ? [g] : g.is_a?(Curve) ? g.points : g.verts
      pts.map { |p| moves.reduce(p.to_a) { |q, m| Array.new(3) { |k| (m.x.to_a[k] * q[0]) + (m.y.to_a[k] * q[1]) + (m.z.to_a[k] * q[2]) + m.o.to_a[k] } } }
    end
  end

  def ends(g) = corners(g).transpose.map(&:minmax)
  def along(g, dir) = corners(g).map { |p| p.zip(dir.to_a).sum { |a, b| a * b } }.minmax
  def pick(minmax, word) = { 'l' => minmax[0], 'c' => minmax.sum / 2, 'h' => minmax[1] }[word]

  # Boxes, turned copies of one shape, a copy of copies, a curve and a point.
  def crowd
    shape = [box, box]
    group = [Instance.new([box], turn), box]
    [box, *Array.new(4) { Instance.new(shape, turn, name: 'Chair') }, Instance.new(group, turn), circle(80, 30, [5, 6, 7]).transform(turn), spot, box.transform(turn)].shuffle(random: @r)
  end

  WORDS = [{ 'l' => 'left', 'c' => 'centre', 'h' => 'right' }, { 'l' => 'front', 'c' => 'centre', 'h' => 'back' }, { 'l' => 'bottom', 'c' => 'centre', 'h' => 'top' }].freeze

  def assert_only_moved(before, after)
    assert_equal before.size, after.size
    before.zip(after).each do |a, b|
      assert_equal a.class, b.class
      next unless a.is_a?(Instance)

      assert_same a.shape, b.shape
      assert_equal [a.name, a.xform.x, a.xform.y, a.xform.z], [b.name, b.xform.x, b.xform.y, b.xform.z]
    end
  end

  # ---- align -------------------------------------------------------------------------------------

  def test_align_against_measured_boxes
    25.times do |t|
      list = crowd
      to = [[], [spot], [box, Instance.new([box], turn)]][t % 3]
      goal = ends(to.empty? ? list : to)
      ways = Array.new(3) { [nil, 'l', 'c', 'h'].sample(random: @r) }
      o = node('align', objects: list, to: to, **AX.each_with_index.to_h { |a, k| [a, ways[k] ? WORDS[k][ways[k]] : 'keep'] })
      assert_only_moved list, o[:objects]
      list.zip(o[:objects], o[:transforms]).each do |a, b, m|
        was = ends(a)
        now = ends(b)
        3.times do |k|
          assert_in_delta(ways[k] ? pick(goal[k], ways[k]) : pick(was[k], 'l'), pick(now[k], ways[k] || 'l'), 1e-7)
          assert_in_delta was[k][1] - was[k][0], now[k][1] - now[k][0], 1e-7
        end
        ends(a.transform(m)).flatten.zip(now.flatten).each { |p, q| assert_in_delta p, q, 1e-9 }
      end
    end
  end

  def test_align_lists_of_lists_row_by_row
    rows = [[box, box], [box, box, box]]
    o = node('align', objects: rows, x: 'right')[:objects]
    assert_equal [2, 3], o.map(&:size)
    rows.zip(o).each { |a, b| b.each { |g| assert_in_delta ends(a)[0][1], ends(g)[0][1], 1e-9 } }
    refute_in_delta ends(o[0])[0][1], ends(o[1])[0][1], 1e-6
  end

  def test_align_what_makes_no_sense
    assert_equal({ objects: [], transforms: [] }, node('align', objects: []))
    refused(/Object 2 is empty/) { node('align', objects: [box, Mesh.new([], [])]) }
    refused(/must be one of/) { node('align', objects: [box], x: 'top') }
  end

  # ---- distribute --------------------------------------------------------------------------------

  def test_distribute_against_measured_spans
    40.times do |t|
      list = crowd
      dir = [V3::X, V3::Y, V3::Z, V3::X * -3, spot][t % 5]
      n = dir / dir.length
      before = list.map { |g| along(g, n) }
      sum = before.sum { |a, b| b - a }
      start = t.odd? ? spot : nil
      sorted = (t / 2).odd?
      fill = (t / 4).odd?
      gap = num(-30, 200)
      length = sum + num(0, 900)
      o = node('distribute', objects: list, direction: dir, spacing: fill ? 'fill length' : 'fixed gap', gap: gap, length: length, start: start,
                             order: sorted ? 'by position' : 'as in the list')
      assert_only_moved list, o[:objects]
      gap = (length - sum) / (list.size - 1) if fill
      assert_in_delta gap, o[:gap], 1e-7
      assert_in_delta sum + (gap * (list.size - 1)), o[:length], 1e-6
      order = list.each_index.to_a
      order = order.sort_by { |i| before[i].sum } if sorted
      place = start ? start.to_a.zip(n.to_a).sum { |a, b| a * b } : before.map(&:first).min
      order.each do |i|
        a, b = along(o[:objects][i], n)
        assert_in_delta place, a, 1e-6
        place = b + gap
        away = o[:transforms][i].o
        assert_operator away.cross(n).length, :<, 1e-6, 'moved sideways'
      end
      assert_in_delta along(o[:objects][order[0]], n)[0] + length, along(o[:objects][order[-1]], n)[1], 1e-6 if fill
    end
  end

  def test_distribute_keeps_the_outer_ones_without_a_length
    list = [box(100, 50, 50, V3[1000, 0, 0]), box(200, 50, 50, V3::O), box(50, 50, 50, V3[250, 0, 0])]
    o = node('distribute', objects: list, spacing: 'fill length', order: 'by position')
    assert_in_delta 375, o[:gap]
    assert_equal([[1000, 1100], [0, 200], [575, 625]], o[:objects].map { |g| ends(g)[0].map(&:round) })
  end

  def test_distribute_what_makes_no_sense
    refused(/no length/) { node('distribute', objects: [box], direction: [0, 0, 0]) }
    refused(/300 mm long together and do not fit in 200 mm. Use a larger length/) { node('distribute', objects: [box(100), box(200)], spacing: 'fill length', length: 200) }
    refused(/use a fixed gap/) { node('distribute', objects: [box(100, 1, 1, V3::O), box(200, 1, 1, V3::O)], spacing: 'fill length') }
    o = node('distribute', objects: [box(100)], spacing: 'fill length', length: 500, start: V3::O)
    assert_in_delta 0, ends(o[:objects])[0][0]
    assert_match(/One object/, @warnings.join)
    assert_equal [], node('distribute', objects: [])[:objects]
  end

  # ---- fit to size -------------------------------------------------------------------------------

  def test_fit_against_measured_boxes
    60.times do |t|
      g = crowd.reject { |s| s.is_a?(V3) }.sample(random: @r)
      was = ends(g)
      size = was.map { |a, b| b - a }
      want = Array.new(3) { @r.rand < 0.3 ? 0 : num(5, 2000) }
      stay = Array.new(3) { %w[l c h].sample(random: @r) }
      way = ['stretch', 'fit inside', 'fill'][t % 3]
      o = node('fit_to_size', geometry: g, width: want[0], depth: want[1], height: want[2], proportions: way, **AX.each_with_index.to_h { |a, k| [a, WORDS[k][stay[k]]] })
      assert_same g.shape, o[:geometry].shape if g.is_a?(Instance)
      now = ends(o[:geometry])
      ratios = now.each_with_index.map { |(a, b), k| (b - a) / size[k] }
      set = [0, 1, 2].select { |k| want[k].positive? }
      3.times { |k| assert_in_delta pick(was[k], stay[k]), pick(now[k], stay[k]), 1e-6 }
      if way == 'stretch' || set.empty?
        3.times { |k| assert_in_delta set.include?(k) ? want[k] : size[k], now[k][1] - now[k][0], 1e-6 }
      else
        ratios.each { |r| assert_in_delta ratios[0], r, 1e-6 }
        over = set.map { |k| now[k][1] - now[k][0] - want[k] }
        assert_in_delta 0, way == 'fill' ? over.min : over.max, 1e-6
      end
    end
  end

  def test_fit_flat_shapes
    ring = rect(200, 100)
    refused(/no height, so it cannot be made 50 mm high. Set Height to 0/) { node('fit_to_size', geometry: ring, height: 50) }
    refused(/no height/) { node('fit_to_size', geometry: ring, height: 50, proportions: 'fill') }
    refused(/no width/) { node('fit_to_size', geometry: V3::O, proportions: 'fit inside') }
    refused(/at least 0/) { node('fit_to_size', geometry: ring, width: -5) }
    a = ends(node('fit_to_size', geometry: ring, width: 400, height: 50, proportions: 'fit inside')[:geometry])
    assert_equal([400, 200, 0], a.map { |l, h| (h - l).round(6) })
    [0, 1e-9].each { |z| refused(/no height/) { node('fit_to_size', geometry: Mesh.new([V3::O, V3::X * 90, V3[90, 90, z]], [[0, 1, 2]]), height: 10) } }
  end

  def test_fit_keeps_a_solid_a_solid
    assert_solid node('fit_to_size', geometry: box.transform(turn), width: 77, depth: 310, height: 5)[:geometry]
  end

  # ---- apply transform ---------------------------------------------------------------------------

  def same(a, b) = corners(a).flatten.zip(corners(b).flatten).each { |p, q| assert_in_delta p, q, 1e-6 }

  def test_apply_one_to_many_and_item_by_item
    list = crowd
    x = turn * Xform.scale(spot, 2, 0.5, 3)
    out = node('apply_transform', geometry: list, transform: x)
    out.zip(list).each { |a, b| assert_equal b.class, a.class; same a, Instance.new([b], x) }
    same node('apply_transform', geometry: out, transform: x, inverse: true), list
    xs = Array.new(list.size) { turn }
    node('apply_transform', geometry: list, transform: xs).each_with_index { |a, i| same a, Instance.new([list[i]], xs[i]) }
    same node('apply_transform', geometry: list[0], transform: x), Instance.new([list[0]], x)
  end

  def test_one_shape_under_many_transforms_stays_one_shape
    b = box
    xs = [turn, nil, turn, turn]
    out = node('apply_transform', geometry: b, transform: xs)
    assert_nil out[1]
    assert_equal 1, out.compact.map { |c| c.shape.object_id }.uniq.size
    xs.zip(out).each { |x, o| same o, Instance.new([b], x) if x }
    chair = Instance.new([b], turn)
    node('apply_transform', geometry: [chair], transform: xs).compact.each { |o| assert_same chair.shape, o.shape }
  end

  # Move goes through the lists the way every node does, so the nesting must come out the same.
  def test_apply_goes_through_nested_lists_like_every_node
    a, b, c = Array.new(3) { box }
    x, y, z = Array.new(3) { spot }
    [[[[a, b]], [x, y]], [[[a, b], [c]], [x, y]], [[a, b], [[x, y], [y, x, z]]], [[a, b], [[x, y]]], [[a], [x, y, z]], [a, [[x, y], [z]]],
     [[[a, b, c]], [x]], [[[a, b], [c]], [[x, y], [z]]], [[[a, b], [c]], x], [[a], [x]], [[], [x]], [a, []]].each do |g, v|
      want = node('move', geometry: g, by: v)
      out = node('apply_transform', geometry: g, transform: v)
      assert_equal sizes(want), sizes(out)
      want.flatten.zip(out.flatten).each { |p, q| same p, q }
    end
    refused(/different lengths: Geometry has 3, Transform has 2/) { node('apply_transform', geometry: [a, b, c], transform: [x, y]) }
  end

  def sizes(v) = v.is_a?(Array) ? v.map { |i| sizes(i) } : 0

  def test_what_counts_as_a_transform
    f = Frame.new(V3::O).transform(turn)
    b = box
    same node('apply_transform', geometry: b, transform: f), node('orient', geometry: b, to: f)
    same node('apply_transform', geometry: b, transform: V3[5, 6, 7]), node('move', geometry: b, by: [5, 6, 7])
    same node('apply_transform', geometry: b, transform: Coerce.literal([5, 6, 7], :transform)), node('move', geometry: b, by: [5, 6, 7])
    copies = node('place', shape: b, planes: [f, Frame.new(spot)], scale: [2])
    same node('apply_transform', geometry: b, transform: copies), copies
    refused(/Expected transform, got a mesh/) { node('apply_transform', geometry: b, transform: b) }
    refused(/flattens/) { node('apply_transform', geometry: b, transform: Xform.scale(V3::O, 1, 1, 0), inverse: true) }
  end

  def run_recipe(nodes)
    r = Evaluator.new.run(Graph.load(JSON.parse(JSON.generate(nodes: nodes))))
    assert_empty r.errors
    r
  end

  def test_the_moves_of_lay_out_on_sheets
    r = run_recipe([
      { id: 'ring', type: 'rectangle', inputs: { plane: [[0, 0, 0], [0, 0, 900], [70, 0, 0]], width: [300, 5000, 200], height: [200, 5000, 100] } },
      { id: 'nest', type: 'nest', inputs: { parts: '@ring' } },
      { id: 'go', type: 'apply_transform', inputs: { geometry: '@ring', transform: '@nest.transforms' } },
      { id: 'back', type: 'apply_transform', inputs: { geometry: '@go', transform: '@nest.transforms', inverse: true } }
    ]).values
    assert_nil r['go'][:geometry][1], 'too big for the sheet'
    [0, 2].each do |k|
      same r['go'][:geometry][k], r['nest'][:parts][k]
      same r['back'][:geometry][k], r['ring'].values[0][k]
    end
  end

  def test_align_then_distribute_in_a_recipe
    r = run_recipe([
      { id: 'b', type: 'box', inputs: { width: [100, 300, 50], depth: [40, 80, 20], height: 10 } },
      { id: 'd', type: 'distribute', inputs: { objects: '@b', gap: 20 } },
      { id: 'a', type: 'align', inputs: { objects: '@d', x: 'keep', y: 'front', to: [0, 500, 0] } },
      { id: 'f', type: 'fit_to_size', inputs: { geometry: '@a', width: 0, height: 25 } }
    ]).values
    out = r['f'][:geometry].map { |g| ends(g) }
    assert_equal([[0, 100], [120, 420], [440, 490]], out.map { |e| e[0].map { |v| (v - out[0][0][0]).round(6) } })
    out.each { |e| assert_in_delta 500, e[1][0]; assert_in_delta 25, e[2][1] - e[2][0] }
  end

  def test_thousands_of_copies_are_quick
    shape = [node('sphere', radius: 50)].flatten.grep(Mesh)
    xs = Array.new(6) { turn }
    list = Array.new(4000) { |i| Instance.new(shape, Xform.translate(spot) * xs[i % 6]) }
    t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    o = node('align', objects: list, z: 'top')
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - t, :<, 2
    assert(o[:objects].all? { |g| g.shape.equal?(shape) })
  end
end
