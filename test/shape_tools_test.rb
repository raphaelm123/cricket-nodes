# frozen_string_literal: true

require_relative 'solid_helper'

# Flat faces, slanting, parts that run into each other and lines where shapes meet.
class ShapeToolsTest < Minitest::Test
  include SolidHelper

  def box(x, y, z, w = 100, d = 100, h = 100) = Solids.box(Frame.new(V3[x, y, z]), 0, w, 0, d, 0, h)
  def rod(r, h, n = 32, at = [0, 0, 0]) = Solids.prism(circle(r, n, at).points, [], V3[0, 0, h])
  def refused(match = nil, &) = assert_raises(CricketError, &).then { |e| assert_match(match, e.message) if match }
  def tilt = Xform.translate(V3[300, -200, 90]) * Xform.rotate(V3::O, V3[1, 2, 0.5], 63)

  # ---- flat face ---------------------------------------------------------------------------------

  def test_islands
    rings = [rect(1000, 600), circle(200, 48, [300, 300, 0]), circle(150, 48, [300, 300, 0]).reverse, circle(50, 48, [300, 300, 0]), ell(100).transform(Xform.translate(V3[600, 100, 0]))]
    want = [600_000 - rings[1].area - rings[4].area, rings[2].area - rings[3].area]
    [Xform.identity, tilt, Xform.rotate(V3::O, V3::X, 90)].each do |x|
      [rings, rings.reverse, rings.rotate(2)].each do |list|
        o = node('flat_face', curves: list.map { |c| c.transform(x) })
        assert_equal 2, o[:faces].size
        o[:areas].sort.reverse.zip(want).each { |a, b| assert_in_delta b, a, 1e-3 }
        assert_equal([2, 1], o[:faces].sort_by { |m| -m.area }.map { |m| m.holes[0].size })
        o[:faces].each { |m| assert_operator m.triangles.sum { |t| Poly.area_vector(m.points_of(t)).dot(m.face_normal(0)) }, :>, m.area * 0.999999 }
        assert_equal o[:faces].map { |m| m.face_normal(0).to_a.map { |v| v.round(6) } }.uniq.size, 1
      end
    end
  end

  def test_which_way_a_face_looks
    look = ->(c, **o) { node('flat_face', curves: [c], **o)[:faces][0].face_normal(0) }
    [rect, rect.reverse].each do |c|
      assert look.(c).near?(V3::Z)
      assert look.(c, flip: true).near?(V3::Z * -1)
      assert look.(c.transform(Xform.rotate(V3::O, V3::X, 90))).near?(V3::Y)
      assert look.(c.transform(Xform.rotate(V3::O, V3::Y, 90))).near?(V3::X)
      assert_operator look.(c.transform(tilt)).z, :>, 0
    end
  end

  def test_given_holes_and_planes
    o = node('flat_face', curves: [rect, rect(1000, 600, 500)], holes: [circle(50, 24, [200, 200, 500]), circle(50, 24, [9000, 0, 0])])
    assert_equal [0, 1], o[:faces].map { |m| m.holes.size }
    assert_match(/Hole 2 lies in no face/, @warnings.join)
    # The same hole on both inputs is one hole; a curve twice is one face.
    h = circle(50, 24, [200, 200, 0])
    assert_in_delta 600_000 - h.area, node('flat_face', curves: [rect, h], holes: [h])[:areas].sum, 1e-3
    assert_equal 1, node('flat_face', curves: [rect, rect.reverse])[:faces].size
    assert_match(/same as/, @warnings.join)
    refused { node('flat_face', curves: [rect], holes: [rect]) }
    # A closed outline that is only drawn open.
    assert_in_delta 5000, node('flat_face', curves: [line([0, 0, 0], [100, 0, 0], [0, 100, 0], [0, 0, 0])])[:areas][0], 1e-6
  end

  def test_touching_outlines
    side = node('flat_face', curves: [rect(100, 100), rect(100, 100).transform(Xform.translate(V3[100, 30, 0]))])
    assert_equal [10_000, 10_000], side[:areas].map(&:round)
    # Holes along the edge, sharing a side with each other, and touching in a corner.
    sq = ->(x, y, s = 100) { rect(s, s).transform(Xform.translate(V3[x, y, 0])) }
    [[[0, 100]], [[200, 200], [300, 250]], [[200, 200], [300, 300]], [[0, 0]], [[400, 0], [400, 100], [400, 200], [400, 300], [400, 400], [400, 500]]].each do |at|
      o = node('flat_face', curves: [rect, *at.map { |x, y| sq.(x, y) }])
      assert_in_delta 600_000 - (10_000 * at.size), o[:areas].sum, 1, at.inspect
      assert_equal at.size == 6 ? 2 : 1, o[:faces].size
      o[:faces].each { |m| assert_solid node('thicken', geometry: m, thickness: 10), at.inspect, apart: false }
    end
  end

  def test_bad_curves
    refused(/Curve 2 is open/) { node('flat_face', curves: [rect, line([0, 0, 0], [100, 0, 0], [0, 100, 0])]) }
    refused(/Curve 1 is not flat/) { node('flat_face', curves: [poly([0, 0, 0], [100, 0, 0], [100, 100, 30], [0, 100, 0])]) }
    refused(/Curve 1 and Curve 2 cross/) { node('flat_face', curves: [rect, rect.transform(Xform.translate(V3[500, 100, 0]))]) }
    refused(/Curve 1 and Hole 1 cross/) { node('flat_face', curves: [rect], holes: [circle(100)]) }
    refused(/crosses/) { node('flat_face', curves: [poly([0, 0, 0], [100, 0, 0], [0, 80, 0], [100, 100, 0])]) }
    refused { node('flat_face', curves: [poly([0, 0, 0], [100, 0, 0], [200, 0, 0])]) }
    refused { node('flat_face', curves: []) }
  end

  def test_random_outlines_against_combine
    r = Random.new(5)
    12.times do
      x = Xform.translate(V3[r.rand * 900, r.rand * 900, r.rand * 900]) * Xform.rotate(V3::O, V3[r.rand - 0.5, r.rand - 0.5, r.rand], r.rand * 360)
      holes = Array.new(30) { |i| star(60, 20 + (r.rand * 30), 3 + r.rand(6)).transform(Xform.translate(V3[100 + (150 * (i % 6)), 90 + (125 * (i / 6)), 0])) }
      holes = holes.select { r.rand < 0.7 } + [circle(12, 12, [100, 90, 0])]
      o = node('flat_face', curves: [rect(960, 700), *holes].shuffle(random: r).map { |c| c.transform(x) })
      solid = holes.select { |h| h.points.size == 12 && h.length < 80 }
      made = Fabrication.combine([rect(960, 700)], [], holes - solid, [], 'difference').sum { |a, hs| a.area - hs.sum(&:area) }
      extra = o[:faces].size == 2 ? solid[0].area : -solid[0].area
      assert_in_delta made + extra, o[:areas].sum, 2
    end
  end

  def test_other_nodes_take_a_flat_face
    f = node('flat_face', curves: [ell(100), circle(20, 32, [50, 50, 0])])[:faces][0]
    a = 30_000 - circle(20, 32).area
    assert_in_delta a, node('mesh_info', mesh: f)[:area], 1e-3
    assert_in_delta a, node('quantity', geometry: f, unit: 'mm')[:total], 1e-3
    { 'outside' => [0, 25], 'both' => [-12.5, 12.5], 'inside' => [-25, 0] }.each do |side, (lo, hi)|
      s = assert_solid node('thicken', geometry: f, thickness: 25, side: side)
      assert_in_delta a * 25, s.volume, 1e-2
      assert_in_delta lo, s.bounds[0].z, 1e-9
      assert_in_delta hi, s.bounds[1].z, 1e-9
    end
    pts = node('scatter_on', geometry: f, count: 300)[:points]
    assert_equal 300, pts.size
    assert(pts.all? { |p| ell(100).contains?(p) && p.distance(V3[50, 50, 0]) > 19.8 })
    assert_equal 1, node('line_hits', line: line([150, 50, -10], [150, 50, 10]), shape: f)[:points].size
    assert_empty node('line_hits', line: line([50, 50, -10], [50, 50, 10]), shape: f)[:points]
    assert_operator node('subdivide', mesh: f).faces.size, :>, 1
  end

  # ---- skew --------------------------------------------------------------------------------------

  def test_skew_moves_every_point_as_it_should
    k = Math.tan(20 * Math::PI / 180)
    assert node('skew', geometry: V3[10, 20, 100]).near?(V3[10 + (100 * k), 20, 100], 1e-9)
    assert node('skew', geometry: V3[10, 20, 0]).near?(V3[10, 20, 0], 1e-12)
    assert node('skew', geometry: V3[0, 0, 500], distance: 80, height: 1000, direction: [0, -3, 9]).near?(V3[0, -40, 500], 1e-9)
    # Any plane: measured in the plane itself.
    f = Frame.from_normal(V3[100, 50, -30], V3[1, 2, 3])
    m = node('box').transform(tilt)
    s = node('skew', geometry: m, plane: f, angle: -35, direction: f.y)
    m.verts.zip(s.verts) do |p, q|
      a = f.local(p)
      b = f.local(q)
      assert b.near?(V3[a.x, a.y - (a.z * Math.tan(35 * Math::PI / 180)), a.z], 1e-9)
    end
    assert_solid s
    assert_in_delta m.volume, s.volume, m.volume * 1e-9
  end

  def test_skew_takes_all_geometry
    all = [V3[1, 2, 3], helix, wavy, node('sphere'), node('place', shape: [node('box'), helix], planes: [[0, 0, 300]])].flatten
    copy = all.last
    nest = Instance.new([copy, node('cone')], Xform.rotate(V3::O, V3::Y, 30))
    mirror = node('mirror', geometry: copy, plane: { 'origin' => [0, 0, 0], 'normal' => [1, 1, 0] })[:geometry]
    x = ShapeTools.slant(Frame.new, V3[1, 1, 0], 0.7)
    (all + [nest, mirror]).each do |g|
      s = node('skew', geometry: g, distance: 700, direction: [1, 1, 0])
      assert_instance_of g.class, s
      FrameTools.points_of(g).zip(FrameTools.points_of(s)) { |p, q| assert q.near?(x.point(p), 1e-9) }
    end
    # Copies keep sharing one shape, and made unique they are sound solids.
    a, b = node('skew', geometry: node('array_linear', geometry: node('box'), count: 2), angle: 40)
    assert_same a.shape, b.shape
    assert_solid node('bake', geometry: [mirror].map { |g| node('skew', geometry: g) })[0]
  end

  def test_skewed_round_shapes_stay_smooth
    t = node('skew', geometry: node('torus', radius: 250, tube_radius: 70), angle: 45)
    e = t.half_edges
    n = t.verts.size
    worst = e.map { |k, f| ShapeTools.turn(t, f, e[((k % n) * n) + (k / n)]) }.max
    assert_operator worst, :<, t.soften
    c = node('skew', geometry: node('cylinder'), angle: 45)
    assert_operator c.soften, :<, 45
  end

  def test_skew_refuses
    refused(/straight out/) { node('skew', geometry: V3::O, direction: [0, 0, 5]) }
    refused { node('skew', geometry: V3::O, direction: [0, 0, 0]) }
    refused { node('skew', geometry: V3::O, distance: 5, height: 0) }
  end

  # ---- clash -------------------------------------------------------------------------------------

  def kind(a, b, **) = node('clash', a: [a, b], touching: true, **)[:kinds][0]

  def test_boxes
    b = box(0, 0, 0)
    { box(100, 0, 0) => 'touch', box(100, 30, 40) => 'touch', box(100, 100, 0) => 'touch', box(100, 100, 100) => 'touch', box(50, 0, 0) => 'overlap', b => 'overlap',
      box(10, 10, 10, 5, 5, 5) => 'overlap', box(0, 0, 0, 5, 5, 5) => 'overlap', box(99.995, 0, 0) => 'touch', box(99.95, 0, 0) => 'overlap', box(100.005, 0, 0) => 'touch',
      box(0.001, 0, 0) => 'overlap', box(20, 20, 0, 9, 9, 100) => 'overlap', box(-50, 40, 40, 300, 9, 9) => 'overlap', box(102, 0, 0) => nil }.each do |o, want|
      [Xform.identity, tilt].each do |x|
        pair = [b.transform(x), o.transform(x)]
        [pair, pair.reverse].each { |p, q| want ? assert_equal(want, kind(p, q), o.bounds.inspect) : assert_nil(kind(p, q)) }
      end
    end
  end

  def test_shapes_with_hollows
    plate = node('slab', curve: rect(100, 100), holes: [circle(30, 32, [50, 50, 0])], thickness: 50)
    peg = ->(r) { rod(r, 140, 32, [50, 50, -100]) }
    assert_equal 'touch', kind(plate, peg.(30))
    assert_nil kind(plate, peg.(28))
    assert_equal 'overlap', kind(plate, peg.(30.5))
    assert_equal 'close', kind(plate, peg.(28), gap: 2.1)
    assert_nil kind(plate, peg.(28), gap: 1.9)
    # In the hollow of a shell nothing touches; in its wall it does.
    shell = node('thicken', geometry: node('sphere', radius: 100), thickness: 20, side: 'inside')
    assert_nil kind(shell, box(-10, -10, -10, 20, 20, 20))
    assert_equal 'overlap', kind(shell, box(88, -2, -2, 4, 4, 4))
    # An L around a box.
    l = Solids.prism(ell(100).points, [], V3[0, 0, 100])
    assert_equal 'touch', kind(l, box(100, 100, 0))
    assert_equal 'overlap', kind(l, box(99, 99, 0))
  end

  def test_sheets
    f = node('flat_face', curves: [rect(100, 100)])[:faces][0]
    up = Xform.rotate(V3[0, 50, 0], V3::X, 90)
    assert_equal 'overlap', kind(f, box(20, 20, -50))
    assert_equal 'touch', kind(f, box(20, 20, 0))
    assert_equal 'overlap', kind(f, box(-50, -50, -50, 300, 300, 300))
    assert_equal 'overlap', kind(f, f.transform(up).transform(Xform.translate(V3[0, 0, -20])))
    assert_equal 'touch', kind(f, f.transform(up).transform(Xform.translate(V3[0, 0, 50]))) # standing on it
    assert_equal 'touch', kind(f, f.transform(Xform.rotate(V3::O, V3::X, 90)))
    assert_equal 'overlap', kind(wavy, wavy.transform(Xform.rotate(V3[500, 500, 0], V3::Z, 90)))
    grid = Surface.new(Array.new(5) { |j| Array.new(5) { |i| V3[i * 25, j * 25, 0] } })
    assert_equal 'overlap', kind(grid, grid.transform(up)) # crossing along an edge of both
  end

  def test_what_the_outputs_say
    list = [box(0, 0, 0), box(300, 0, 0), box(50, 0, 0), box(150, 0, 0), box(600, 0, 0)]
    o = node('clash', a: list)
    assert_equal [[0, 2]], o[:pairs]
    assert_equal [true, false, true, false, false], o[:found]
    assert_equal [list[0], list[2]], o[:parts]
    assert_equal [list[1], list[3], list[4]], o[:free]
    assert_equal 1, o[:count]
    assert_equal [[0, 2], [2, 3]], node('clash', a: list, touching: true)[:pairs]
    assert_equal [[0, 2], [0, 3], [1, 3], [2, 3]], node('clash', a: list, gap: 51)[:pairs]
    two = node('clash', a: list, b: [box(620, 0, 0), list[1]])
    # Separate inputs compare every pair, even when the evaluator reuses a mesh.
    assert_equal [[1, 1], [4, 0]], two[:pairs]
    assert_equal [true, true], two[:found_other]
    refused(/Part 1 is a curve/) { node('clash', a: [list[0], rect]) }
    refused { node('clash', a: []) }
    assert_empty node('clash', a: [list[0]])[:pairs]
  end

  SHAPES = lambda do |t|
    [t.box(-50, -30, -20, 100, 60, 40), Solids.prism(t.ell(50).points, [], V3[0, 0, 40]), t.node('torus', radius: 50, tube_radius: 15, segments: 16, sides: 8),
     Solids.prism(t.circle(40, 16).points, [t.circle(25, 12).points], V3[0, 0, 60]), Solids.prism(t.star(60, 20).points, [], V3[0, 0, 30]),
     Solids.prism([V3[0, 0, 0], V3[100, 0, 0], V3[0, 4, 0]], [], V3[0, 0, 60])]
  end

  # Against the volume that Overlap of solids leaves, and lines against every triangle tried with every other.
  def test_against_independent_methods
    r = Random.new(11)
    shapes = SHAPES.(self)
    seen = Hash.new(0)
    70.times do |k|
      a, b = Array.new(2) do
        x = Xform.translate(V3[*Array.new(3) { (r.rand - 0.5) * 120 }]) * Xform.rotate(V3::O, V3[r.rand - 0.5, r.rand - 0.5, r.rand], r.rand * 360)
        x *= Xform.scale(V3::O, r.rand < 0.3 ? -1 : 1, 0.7 + r.rand, 1) if r.rand < 0.5
        Instance.new([shapes.sample(random: r)], x)
      end
      p, q = [a, b].map { |i| FrameTools.bake(i)[0] }
      hit = ShapeTools::Clash.new([a], [b]).run[0]
      common = SolidCut.combine(p, q, :overlap)
      assert_equal (common&.volume || 0) > 0.01, !hit.nil?, "case #{k}"
      seen[!hit.nil?] += 1
      assert Measuring.inside?(p, hit.point) && Measuring.inside?(q, hit.point), "case #{k}: the place" if hit
      curves, = ShapeTools::Meet.lines(p, q)
      long = all_lines(p, q)
      assert_in_delta long, curves.sum(0.0, &:length), 0.05 + (long * 1e-4), "case #{k}"
      assert curves.all?(&:closed), "case #{k}: open lines"
    end
    assert(seen.values.min > 15)
  end

  # Where the sides of a triangle go through the other one.
  def all_lines(a, b)
    through = lambda do |p, q, t|
      e = t[1] - t[0]
      f = t[2] - t[0]
      h = (q - p).cross(f)
      d = e.dot(h)
      next if d.abs < 1e-9

      u = (p - t[0]).dot(h) / d
      k = (p - t[0]).cross(e)
      v = (q - p).dot(k) / d
      l = f.dot(k) / d
      p.lerp(q, l) if u >= 0 && v >= 0 && u + v <= 1 && l.between?(0, 1)
    end
    ta, tb = [a, b].map { |m| m.triangles.map { |t| m.points_of(t).then { |p| [p, Mesh.bounds_of(p)] } } }
    ta.product(tb).sum(0.0) do |(t, x), (u, y)|
      next 0.0 if SolidCut.apart?(x, y)

      pts = [[0, 1], [1, 2], [2, 0]].flat_map { |i, j| [through.(t[i], t[j], u), through.(u[i], u[j], t)] }.compact
      pts.size < 2 ? 0.0 : pts.combination(2).map { |p, q| p.distance(q) }.max
    end
  end

  def test_gap_between_balls_and_rods
    a = rod(40, 200, 64)
    b = rod(40, 200, 64).transform(Xform.rotate(V3[0, 0, 100], V3::X, 90)).transform(Xform.translate(V3[90, 0, 0]))
    assert_nil kind(a, b, gap: 9.95) # 90 apart, two radii of 40
    assert_equal 'close', kind(a, b, gap: 10.1)
    assert_equal 'touch', kind(a, b.transform(Xform.translate(V3[-10, 0, 0])), gap: 5)
  end

  def test_hundreds_of_copies_are_quick
    r = Random.new(3)
    grid = node('array_grid', geometry: node('box', width: 100, depth: 100, height: 100), nx: 10, ny: 10, nz: 5)
    assert_operator ms { assert_equal 0, node('clash', a: grid)[:count] }, :<, 1500
    m = node('cylinder', radius: 40, height: 200)
    l = Array.new(300) { Instance.new([m], Xform.translate(V3[r.rand * 1500, r.rand * 1500, r.rand * 600]) * Xform.rotate(V3::O, V3[r.rand, r.rand, r.rand], r.rand * 360)) }
    o = nil
    assert_operator ms { o = node('clash', a: l) }, :<, 5000
    # The middle lines of two rods that keep clear are far enough apart, and the other way round.
    axis = l.map { |i| Curve.new([i.xform.point(V3::O), i.xform.point(V3[0, 0, 200])]) }
    hit = o[:pairs].to_h { |p| [p, true] }
    (0...300).to_a.combination(2) do |i, j|
      d = axis[i].points[0].distance(axis[j].points[0]) > 500 ? 500 : Measuring.gap(axis[i], axis[j])[2]
      refute hit[[i, j]], "#{i}, #{j} are #{d} apart" if d > 91
      assert hit[[i, j]], "#{i}, #{j} are #{d} apart" if d < 1
    end
  end

  # ---- meeting lines -----------------------------------------------------------------------------

  def meet(a, b) = node('meeting_lines', a: a, b: b)[:curves]

  def test_exact_lines
    x = tilt
    { [box(0, 0, 0), box(50, 50, 50)] => [300], [box(0, 0, 0), box(-50, -50, -10, 300, 300, 10)] => [400], [box(0, 0, 0), box(100, 0, 0)] => [400],
      [box(0, 0, 0), box(100, 30, 40)] => [260], [box(0, 0, 0), box(50, 0, 0)] => [400, 400], [box(0, 0, 0), box(10, 10, 10, 5, 5, 5)] => [],
      [box(0, 0, 0), box(20, 20, 0, 30, 30, 100)] => [120, 120] }.each do |(a, b), want|
      [[a, b], [b, a]].each do |p, q|
        [Xform.identity, x].each do |t|
          c = meet(p.transform(t), q.transform(t))
          assert_equal want, c.map { |k| k.length.round(4) }, "#{p.bounds} #{q.bounds}"
          assert c.all?(&:closed)
        end
      end
    end
    # Only an edge lies on the other: one open line.
    c = meet(box(0, 0, 0), box(100, 50, 100))
    assert_equal [[false, 2, 50]], c.map { |k| [k.closed, k.points.size, k.length.round(4)] }
  end

  def test_rounds
    c = meet(box(0, 0, 0), rod(30, 140, 64, [50, 50, -20]))
    assert_equal [[true, 64]] * 2, c.map { |k| [k.closed, k.points.size] }
    c.each { |k| assert_in_delta 128 * 30 * Math.sin(Math::PI / 64), k.length, 1e-6; assert k.smooth || k.points.size == 64 }
    # A rod through a ball: two circles at a known height.
    ball = node('sphere', radius: 100, sides: 96)
    c = meet(ball, rod(40, 400, 96, [0, 0, -200]))
    assert_equal [true, true], c.map(&:closed)
    c.each { |k| k.points.each { |p| assert_in_delta Math.sqrt(10_000 - 1600), p.z.abs, 0.4; assert_in_delta 40, Math.hypot(p.x, p.y), 0.1 } }
    # Two equal rods square to each other: two whole ellipses that cross.
    a = rod(40, 400, 64, [0, 0, -200])
    c = meet(a, a.transform(Xform.rotate(V3::O, V3::X, 90)))
    assert_equal [true, true], c.map(&:closed)
    c.each { |k| assert k.planar?(0.01) }
  end

  def test_the_same_as_a_cut_with_a_plane
    m = node('torus', radius: 100, tube_radius: 30)
    [V3[0, 0, 1], V3[1, 0, 0.2], V3[1, 1, 1]].each do |n|
      f = Frame.from_normal(V3[3, 2, 5], n)
      sheet = Curve.new([[-500, -500], [500, -500], [500, 500], [-500, 500]].map { |x, y| f.point(x, y) }, closed: true).to_mesh
      want = Section.cut(m, f.origin, f.z).map(&:length).sort
      meet(m, sheet).map(&:length).sort.zip(want) { |a, b| assert_in_delta b, a, 0.05 }
    end
  end

  def test_faces_in_one_plane
    f = node('flat_face', curves: [rect(100, 100)])[:faces][0]
    c = meet(f, f.transform(Xform.translate(V3[50, 50, 0])))
    assert_equal [[true, 200]], c.map { |k| [k.closed, k.length.round(4)] }
    assert_empty meet(f, f)
    assert_match(/exactly on each other/, @warnings.join)
    # A sleeve that lies on a longer rod: only its two rims, not every strip.
    c = meet(rod(30, 100, 24), rod(30, 40, 24, [0, 0, 20]))
    assert_equal 2, c.size
    c.each { |k| assert_in_delta 48 * 30 * Math.sin(Math::PI / 24), k.length, 1e-4 }
  end

  def test_meeting_lines_of_copies_and_nothing
    m = node('box', width: 100, depth: 100, height: 100)
    copy = node('place', shape: m, planes: [[50, 50, 50]])
    assert_in_delta 300, node('meeting_lines', a: m, b: copy[0])[:length], 1e-4
    o = node('meeting_lines', a: m, b: box(900, 0, 0))
    refute o[:meets]
    refused { node('meeting_lines', a: m, b: rect) }
    big = node('sphere', radius: 500, sides: 96)
    assert_operator ms { assert_equal 1, meet(big, big.transform(Xform.translate(V3[300, 77, 31]))).size }, :<, 3000
  end
end
