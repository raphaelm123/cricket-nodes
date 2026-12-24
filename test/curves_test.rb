# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../cricket/engine'

class CurvesTest < Minitest::Test
  include Cricket

  def pl(*pts, closed: false, smooth: false) = Curve.new(pts.map { |p| V3.new(*p) }, closed: closed, smooth: smooth)
  def square(s = 100) = pl([0, 0], [s, 0], [s, s], [0, s], closed: true)
  def helix(n = 200, turns = 3) = Curve.new((0..n).map { |i| a = i * turns * 2 * Math::PI / n; V3[100 * Math.cos(a), 100 * Math.sin(a), 80.0 * turns * i / n] }, smooth: true)

  def assert_near(a, b, tol = 1e-4) = assert(a.near?(b, tol), "expected #{a.inspect}, got #{b.inspect}")

  def assert_orthonormal(f)
    assert_in_delta 1, f.x.length, 1e-9
    assert_in_delta 1, f.y.length, 1e-9
    assert_in_delta 0, f.x.dot(f.y), 1e-9
    assert_near f.z, f.x.cross(f.y), 1e-9
  end

  def turn(a, b) = Math.acos(a.dot(b).clamp(-1, 1)) * 180 / Math::PI

  # ---- measuring -------------------------------------------------------

  def test_lengths_and_positions
    s = square
    assert_in_delta 400, s.length
    assert_near V3[50, 0], s.at(0.125)
    assert_near V3[0, 50], s.at(0.875)
    assert_near s.at(0), s.at(1)
    assert_equal 8, s.divide(8).size
    assert_equal 9, pl([0, 0], [100, 0]).divide(8).size
    assert_near V3[100, 0], pl([0, 0], [100, 0]).at(5)
    assert_near V3[1, 1, 0].normalize, s.tangent(0.25)
    assert_near V3::X, s.tangent(0.1)
  end

  def test_smooth_curves_do_not_cut_corners
    c = Curve.circle(Frame.new, 100, 24)
    c.divide(77).each { |p| assert_in_delta 100, p.length, 2e-3 }
    c.params(77).each { |t| assert_in_delta 0, c.at(t).normalize.dot(c.tangent(t)), 1e-3 }
    gaps = c.divide(77).each_cons(2).map { |a, b| a.distance(b) }
    assert_operator gaps.max / gaps.min, :<, 1.01
    arc = Curve.arc(Frame.new, 50, 20, 170)
    arc.divide(31).each { |p| assert_in_delta 50, p.length, 1e-3 }
  end

  def test_straight_sides_of_a_rounded_rectangle_stay_straight
    r = pl([0, 0], [1000, 0], [1000, 500], [0, 500], closed: true).fillet(50)
    assert_in_delta 3000 - (400 - (100 * Math::PI)), r.length, 0.5
    assert_in_delta (1000 * 500) - ((4 - Math::PI) * 2500), r.area, 45
    r.divide(500).each { |p| assert p.x > -0.01 && p.x < 1000.01 && p.y > -0.01 && p.y < 500.01, p.inspect }
  end

  def test_area_normal_centre
    s = square
    assert_in_delta 10_000, s.area
    assert_near V3::Z, s.normal
    assert_near V3[50, 50], s.centre
    assert_near(-V3::Z, s.reverse.normal)
    assert_in_delta(-10_000, s.reverse.area(V3::Z))
    assert_in_delta Math::PI * 10_000, Curve.circle(Frame.new, 100, 360).area, 5
    l = pl([0, 0], [100, 0], [100, 20], [20, 20], [20, 100], [0, 100], closed: true)
    assert_near V3[((2000 * 50) + (1600 * 10)) / 3600.0, ((2000 * 10) + (1600 * 60)) / 3600.0], l.centre
    tilted = Frame.from_normal(V3[5, 6, 7], V3[1, 2, 3])
    c = Curve.circle(tilted, 30)
    assert_near tilted.z, c.normal
    assert_near tilted.origin, c.centre
    assert c.planar?
    refute helix.planar?
    wave = Curve.new((0..40).map { |i| V3[i * 10, 20 * Math.sin(i * Math::PI / 10)] })
    assert_near V3::Z, wave.normal
    assert_near V3::Z, pl([0, 0], [10, 5]).normal
    assert_near V3::X, pl([0, 0, 0], [0, 0, 9]).normal
  end

  def test_closest_and_contains
    s = square
    t, p, d = s.closest(V3[50, -10])
    assert_in_delta 0.125, t
    assert_near V3[50, 0], p
    assert_in_delta 10, d
    h = helix
    rng = ::Random.new(1)
    30.times do
      q = V3[rng.rand(-150..150), rng.rand(-150..150), rng.rand(0..240)]
      brute = h.points.each_cons(2).map { |a, b| ab = b - a; a.lerp(b, ((q - a).dot(ab) / ab.length2).clamp(0, 1)).distance(q) }.min
      assert_in_delta brute, h.closest(q)[2], 1e-9
    end
    assert s.contains?(V3[1, 99])
    refute s.contains?(V3[101, 50])
    refute pl([0, 0], [1, 0]).contains?(V3[0, 0])
  end

  # ---- frames ----------------------------------------------------------

  def test_frames_do_not_twist
    h = helix(400)
    fs = h.frames(h.params(400))
    fs.each { |f| assert_orthonormal(f) }
    fs.each_cons(2) do |a, b|
      # Rotation minimising: x changes only along the tangent.
      dx = b.x - a.x
      assert_operator dx.dot(a.y).abs, :<, 2e-3
    end
    coarse = helix(90)
    assert_operator turn(coarse.frames([1.0]).first.x, fs.last.x), :<, 1.0
    # The same place gives the same plane whatever else is asked for.
    assert_near h.frames([0.0, 0.123, 0.5]).last.x, h.frames([0.5]).first.x, 1e-9
  end

  def test_frames_stand_up_on_flat_curves
    c = Curve.circle(Frame.new, 100, 32)
    c.frames(c.params(50)).each { |f| assert_near V3::Z, f.y, 1e-6 }
    arch = Curve.new((0..20).map { |i| a = Math::PI * i / 20; V3[-100 * Math.cos(a), 0, 100 * Math.sin(a)] }, smooth: true)
    arch.frames(arch.params(33)).each { |f| assert_in_delta 1, f.x.y.abs, 1e-6 }
    square.frames(square.params(40)).each { |f| assert_near V3::Z, f.y, 1e-6 }
    s = pl([0, 0, 0], [0, 0, 100])
    s.frames([0, 0.5, 1]).each { |f| assert_near V3::Z, f.z; assert_near V3::X, f.x }
  end

  def test_closed_frames_meet_at_the_seam
    knot = Curve.new((0...240).map { |i| a = i * 2 * Math::PI / 240; V3[(200 + (60 * Math.cos(3 * a))) * Math.cos(2 * a), (200 + (60 * Math.cos(3 * a))) * Math.sin(2 * a), 60 * Math.sin(3 * a)] }, closed: true, smooth: true)
    fs = knot.frames(knot.params(300))
    steps = (fs + [fs.first]).each_cons(2).map { |a, b| turn(a.x, b.x) }
    assert_operator steps.max, :<, 8
    assert_operator steps.last, :<, 8
    a = knot.frames([0.0]).first
    b = knot.frames([1 - 1e-7]).first
    assert_operator turn(a.x, b.x), :<, 0.1
  end

  # ---- making ----------------------------------------------------------

  def test_interpolate
    pts = [[0, 0, 0], [100, 80, 10], [200, -30, 40], [420, 60, 0]].map { |p| V3.new(*p) }
    c = Curve.interpolate(pts, samples: 10)
    assert_equal 31, c.points.size
    pts.each_with_index { |p, i| assert_near p, c.points[i * 10], 1e-9 }
    c.points.each_cons(3) { |a, b, d| assert_operator turn((b - a).normalize, (d - b).normalize), :<, 25 }
    ring = Curve.interpolate(Array.new(8) { |i| V3[100, 0].rotate(V3::Z, i * 45) }, closed: true, samples: 6)
    assert ring.closed
    ring.points.each { |p| assert_in_delta 100, p.length, 0.3 }
    # No kink at the seam.
    n = ring.points
    assert_operator turn((n[0] - n[-1]).normalize, (n[1] - n[0]).normalize), :<, 8.5
    assert_equal 2, Curve.interpolate([V3[0, 0], V3[0, 0], V3[5, 0]]).points.size
    assert_equal 0, Curve.interpolate([]).points.size
  end

  def test_control_curve
    pts = [[0, 0], [0, 100], [100, 100], [100, 0], [200, 0]].map { |p| V3.new(*p) }
    c = Curve.control(pts, samples: 12)
    assert_near pts.first, c.points.first
    assert_near pts.last, c.points.last
    assert_near V3::Y, c.tangent(0), 0.05
    ring = Curve.control(square.points, closed: true, samples: 10)
    assert_equal 40, ring.points.size
    assert_near V3[50, 50], ring.centre, 1e-6
    assert_operator ring.area, :<, 10_000
    q = Curve.control(pts.first(3), degree: 2, samples: 10).points[5]
    assert_near V3[25, 75], q
  end

  def test_join
    a = pl([0, 0], [10, 0])
    b = pl([10, 10], [10, 0])
    c = pl([10, 10], [0, 10], [0, 0])
    j = Curve.join([b, a, c])
    assert_equal 1, j.size
    assert j.first.closed
    assert_equal 4, j.first.points.size
    assert_in_delta 100, j.first.area
    two = Curve.join([a, pl([50, 50], [60, 60]), b])
    assert_equal [2, 3], two.map { |k| k.points.size }.sort
    assert_equal [], Curve.join([])
  end

  def test_clean_reverse_trim_extend
    c = pl([0, 0], [0, 0], [50, 0], [100, 0], [100, 100], [0, 100], [0, 0], closed: true).clean
    assert_equal 4, c.points.size
    assert_equal square.points.first, square.reverse.points.first
    t = square.trim(0.9, 0.1)
    assert_in_delta 80, t.length
    refute t.closed
    assert_in_delta 200, square.trim(0.25, 0.75).length
    l = pl([0, 0], [100, 0])
    assert_near V3[-10, 0], l.extend_ends(10, 0).points.first
    assert_in_delta 70, l.extend_ends(-10, -20).length
    assert_raises(CricketError) { l.trim(0.5, 0.5) }
  end

  # ---- offset ----------------------------------------------------------

  def test_offset_convex
    assert_in_delta 14_400, square.offset(10).area
    assert_in_delta 6400, square.offset(-10).area
    assert_in_delta 14_400, square.reverse.offset(10).area
    assert_in_delta 110, Curve.circle(Frame.new, 100, 72).offset(10).points.map(&:length).max, 0.1
    assert_raises(CricketError) { square.offset(-60) }
    assert_raises(CricketError) { square.offset(-90) }
    assert_raises(CricketError) { Curve.circle(Frame.new, 100, 72).offset(-130) }
    assert_raises(CricketError) { helix.offset(5) }
  end

  def test_offset_concave
    l = pl([0, 0], [100, 0], [100, 40], [40, 40], [40, 100], [0, 100], closed: true)
    assert_in_delta 6400 - (400 * 10) + 400, l.offset(-10).area
    assert_in_delta 6400 + (400 * 10) + 400, l.offset(10).area
    # A dumbbell splits into two rooms when the corridor closes.
    d = pl([0, 0], [100, 0], [100, 40], [200, 40], [200, 0], [300, 0], [300, 100], [200, 100], [200, 60], [100, 60], [100, 100], [0, 100], closed: true)
    parts = d.offsets(-15)
    assert_equal 2, parts.size
    parts.each { |p| assert_in_delta 4900, p.area, 1 }
    # Small teeth vanish instead of turning inside out.
    comb = pl([0, 0], [200, 0], [200, 100], [110, 100], [110, 110], [100, 110], [100, 100], [0, 100], closed: true)
    assert_in_delta 160 * 60, comb.offset(-20).area, 1
    tilted = l.transform(Frame.from_normal(V3[1, 2, 3], V3[1, 1, 1]).to_xform)
    assert_in_delta 2800, tilted.offset(-10).area, 1e-3
  end

  def test_offset_smooth_and_open
    wavy = Curve.new((0...180).map { |i| a = i * Math::PI / 90; V3[(100 + (25 * Math.sin(5 * a))), 0].rotate(V3::Z, i * 2) }, closed: true, smooth: true)
    [-40, -25, -8, 12, 40].each do |d|
      o = wavy.offset(d)
      assert o.smooth
      o.points.each { |p| assert_in_delta d.abs, wavy.closest(p)[2], 1.2 }
      assert_empty Intersect.crossings(Intersect.segments_of(o.flat, true), closed: true)
    end
    a = Curve.arc(Frame.new, 100, 0, 90)
    a.offset(10).points.each { |p| assert_in_delta 110, p.length, 0.1 }
    a.offset(-10).points.each { |p| assert_in_delta 90, p.length, 0.1 }
    v = pl([0, 0], [100, 0], [100, 100]).offset(-10)
    assert_near V3[90, 10], v.points[1]
  end

  def test_fillet_shape
    c = pl([0, 0], [100, 0], [100, 100]).fillet(20)
    assert_in_delta 200 - 40 + (Math::PI * 10), c.length, 0.1
    c.points.each { |p| assert p.y >= -1e-6 && p.x <= 100 + 1e-6 }
    assert c.smooth
    big = square.fillet(500)
    assert_in_delta 50, big.points.map { |p| p.distance(V3[50, 50]) }.max, 0.01
  end

  def test_degenerate_curves
    e = Curve.new([])
    one = pl([1, 2, 3])
    assert_equal 0, e.length
    assert_near V3[1, 2, 3], one.at(0.7)
    assert_equal 1, one.frames([0.5]).size
    assert_raises(CricketError) { e.at(0) }
    same = pl([5, 5], [5, 5], [5, 5])
    assert_near V3[5, 5], same.at(0.3)
    assert_equal 3, same.frames([0, 0.5, 1]).size
    rep = pl([0, 0], [10, 0], [10, 0], [10, 10])
    rep.divide(20).each { |p| assert p.finite? }
    rep.frames(rep.params(20)).each { |f| assert_orthonormal(f) }
    assert_near V3::Z, e.normal
  end

  # ---- nodes -----------------------------------------------------------

  def node(type, **inputs)
    r = Evaluator.new.run(Graph.load('nodes' => [{ id: 'n', type: type, inputs: inputs }]))
    raise CricketError, r.errors.values.first if r.errors.any?

    @warnings = r.warnings
    r.values['n']
  end

  def test_basic_shapes
    assert_in_delta 200, node('line', to: [200, 0, 0])[:line].length
    assert_near V3[0, 0, -40], node('line_direction', direction: [0, 0, -3], length: 40)[:line].points.last
    assert_equal 3, node('polyline', points: [[0, 0, 0], [1, 0, 0], [1, 1, 0], [0, 0, 0]], closed: true)[:curve].points.size
    assert_raises(CricketError) { node('polyline', points: [[0, 0, 0]]) }
    assert_raises(CricketError) { node('curve_through', points: []) }
    r = node('rectangle', width: 300, height: 100)[:curve]
    assert_in_delta 30_000, r.area
    assert_near V3::O, r.centre
    refute r.smooth
    assert node('rectangle', corner_radius: 20)[:curve].smooth
    assert_near V3[0, 0], node('rectangle', centred: false)[:curve].points.first
    assert_in_delta 6 * Math.sqrt(3) / 4 * 10_000, node('polygon', sides: 6)[:curve].area
    assert_in_delta 40_000, node('polygon', sides: 4, measure: 'sides')[:curve].area, 1e-6
    assert_equal 10, node('star')[:curve].points.size
    assert_in_delta Math::PI * 20_000, node('ellipse', segments: 720)[:curve].area, 2
    e = node('superellipse', power: 2)[:curve]
    e.points.each { |p| assert_in_delta 100, p.length, 1e-6 }
    assert_operator node('superellipse', power: 8)[:curve].area, :>, 37_000
    a = node('arc', start_angle: 0, end_angle: 180)[:curve]
    assert_near V3[-100, 0], a.points.last
    three = node('arc_3_points', start: [0, 0, 0], through: [50, 0, 50], end: [100, 0, 0])
    assert_in_delta 50, three[:radius]
    assert_near V3[50, 0, 0], three[:centre]
    assert_near V3[100, 0, 0], three[:curve].points.last
    assert_in_delta 50, three[:curve].at(0.5).z, 0.01
    far = node('arc_3_points', start: [100, 0, 0], through: [-100, 0, 0], end: [0, -100, 0])[:curve]
    assert_near V3[0, -100, 0], far.points.last
    assert_in_delta 1.5 * Math::PI * 100, far.length, 1
    assert_raises(CricketError) { node('arc_3_points', start: [0, 0, 0], through: [1, 0, 0], end: [2, 0, 0]) }
  end

  def test_spirals_waves_knots
    h = node('spiral', turns: 2, height: 400, start_radius: 100, end_radius: 100)[:curve]
    assert_in_delta Math.hypot(400, 400 * Math::PI), h.length, 3
    assert_near V3[100, 0, 400], h.points.last
    w = node('wave', waves: 3, amplitude: 20)[:curve]
    assert_in_delta 20, w.points.map(&:z).max, 0.1
    tri = node('wave', waves: 2, shape: 'triangle')[:curve].points
    assert_equal [0, 50, -50, 50, -50, 0], tri.map { |p| p.z.round(6) }
    assert_equal [125, 375, 625, 875], tri[1..4].map { |p| p.x.round(6) }
    sq = node('wave', waves: 2, shape: 'square')[:curve].points
    assert_equal [50, 50, -50, -50, 50, 50, -50, -50], sq.map { |p| p.z.round }
    assert_equal [0, 250, 250, 500, 500, 750, 750, 1000], sq.map { |p| p.x.round }
    k = node('torus_knot')[:curve]
    assert k.closed
    gaps = (k.points + [k.points.first]).each_cons(2).map { |a, b| a.distance(b) }
    assert_operator gaps.max / gaps.min, :<, 4
    f = node('formula_curve', x: '100*cos(t)', y: '100*sin(t)', z: 'a*2', a: 5, closed: true)[:curve]
    assert_near V3[0, 0, 10], f.centre
  end

  def test_catenary
    r = node('catenary', from: [0, 0, 0], to: [1000, 0, 0], sag: 300)[:curve]
    assert_in_delta(-300, r.points.map(&:z).min, 1e-3)
    assert_near V3[1000, 0, 0], r.points.last
    a = node('catenary', to: [600, 0, 250], sag: 200, arch: true, segments: 400)[:curve]
    assert_in_delta 200, a.points.map { |p| p.z - (p.x * 250 / 600.0) }.max, 0.05
    assert_near V3[600, 0, 250], a.points.last
    l = node('catenary', to: [600, 300, -250], length: 1500, segments: 400)
    assert_in_delta 1500, l[:length], 0.1
    assert_near V3[600, 300, -250], l[:curve].points.last
    before = l[:curve].points[-2]
    assert_operator before.distance(l[:curve].points.last), :<, 10
    assert_raises(CricketError) { node('catenary', length: 900) }
  end

  def test_dividing_nodes
    sq = { points: [[0, 0, 0], [100, 0, 0], [100, 100, 0], [0, 100, 0]], closed: true }
    d = node('divide_curve', curve: sq, count: 8)
    assert_equal [8, 8, 8], d.values.map(&:size)
    line = { points: [[0, 0, 0], [105, 0, 0]] }
    assert_equal [0, 25, 50, 75, 100], node('divide_by_length', curve: line, length: 25)[:points].map { |p| p.x.round(6) }
    assert_equal [2.5, 27.5, 52.5, 77.5, 102.5], node('divide_by_length', curve: line, length: 25, mode: 'centred')[:points].map { |p| p.x.round(6) }
    assert_equal [0, 26.25, 52.5, 78.75, 105], node('divide_by_length', curve: line, length: 25, mode: 'fit')[:points].map { |p| p.x.round(6) }
    assert_equal 4, node('divide_by_length', curve: sq, length: 100)[:points].size
    e = node('evaluate_curve', curve: line, t: [0, 1])
    assert_near V3::X, e[:plane][1].z
    st = node('frames_along', curve: line, count: 4, kind: 'standing')[:planes]
    st.each { |f| assert_near V3::Z, f.z; assert_near V3::X, f.x }
    up = node('frames_along', curve: { points: [[0, 0, 0], [50, 50, 50], [100, 0, 100]] }, count: 6, kind: 'upright')[:planes]
    up.each { |f| assert_orthonormal(f); assert_in_delta 0, f.x.z, 1e-9; assert_operator f.y.z, :>, 0 }
    spun = node('frames_along', curve: line, count: 2, spin: 90)[:planes]
    assert_near V3::Z, spun[0].y
    assert_near V3::Z, spun[2].x
    info = node('curve_info', curve: sq)
    assert_in_delta 10_000, info[:area]
    assert_equal true, info[:closed]
  end

  def test_changing_nodes
    sq = { points: [[0, 0, 0], [100, 0, 0], [100, 100, 0], [0, 100, 0]], closed: true }
    big = { points: [[-50, -50, 50], [150, -50, 50], [150, 150, 50], [-50, 150, 50]], closed: true }
    t = node('tween_curves', a: sq, b: big, count: 3)[:curves]
    assert_in_delta 22_500, t[1].area, 1e-3
    assert_in_delta 25, t[1].centre.z
    turned = { points: big[:points].rotate(2).reverse, closed: true }
    assert_in_delta 22_500, node('tween_curves', a: sq, b: turned, count: 3)[:curves][1].area, 1
    disc = Curve.circle(Frame.new(V3[50, 50, 0]), 50)
    pa, pb = CurveTools.matched(Curve.new(sq[:points].map { |p| V3.new(*p) }, closed: true), disc)
    assert_equal pa.size, pb.size
    assert_in_delta 10_000, Curve.new(pa, closed: true).area, 1e-6
    pa.zip(pb) { |p, q| assert_operator p.distance(q), :<, 22 }
    assert_equal 1, node('tween_curves', a: sq, b: { points: [[0, 0, 0], [9, 0, 0]] }, count: 1)[:curves].size
    assert_near V3[100, 100, 0], node('project_curve', curve: big, direction: [1, 1, 1])[:curve].points[2]
    assert_raises(CricketError) { node('project_curve', curve: big, direction: [1, 0, 0]) }
    x = node('curve_intersections', a: sq, b: { points: [[-10, 50, 0], [200, 50, 0]] })
    assert_equal 2, x[:points].size
    assert_near V3[100, 50, 0], x[:points][0]
    assert_in_delta 0.375, x[:t_a][0]
    assert_in_delta 60 / 210.0, x[:t_b].min + (50 / 210.0) - (0 / 210.0), 0.05
    corner = node('curve_intersections', a: sq, b: { points: [[-50, -50, 0], [150, 150, 0]] })
    assert_equal 2, corner[:points].size
    ex = node('explode_curve', curve: sq)
    assert_equal [4, 4], [ex[:lines].size, ex[:points].size]
    assert_equal 1, node('join_curves', curves: [{ points: [[0, 0, 0], [1, 0, 0]] }, { points: [[2, 0, 0], [1, 0, 0]] }])[:curves].size
    assert_equal 12, node('resample', curve: sq, count: 12)[:curve].points.size
    assert_equal true, node('resample', curve: sq, count: 12, smooth: true)[:curve].smooth
    assert_in_delta 130, node('extend', curve: { points: [[0, 0, 0], [100, 0, 0]] }, start: 10, end: 20)[:curve].length
    assert_equal 3, node('close_curve', curve: { points: [[0, 0, 0], [9, 0, 0], [9, 9, 0], [0, 0, 0]] })[:curve].points.size
    o = node('offset_curve', curve: sq, distance: [-10, 10])
    assert_equal [6400, 14_400], o[:curve].map { |c| c.area.round }
  end

  def test_phyllotaxis
    r = node('phyllotaxis', count: 400, spacing: 20, dome: 100)
    pts = r[:points]
    near = pts.map { |p| pts.map { |q| p.distance(q) }.min(2).last }
    assert_in_delta 19, near.sum / near.size, 3
    assert_in_delta(-100, pts.last.z, 1)
    r[:planes].each { |f| assert_orthonormal(f); assert_operator f.z.z, :>, 0 }
    assert_operator r[:planes].last.z.dot(pts.last), :>, 0
    assert_equal [], node('phyllotaxis', count: 0)[:points]
  end

  def test_flow_lines
    starts = (0...12).flat_map { |i| (0...12).map { |j| [i * 80, j * 80, 0] } }
    box = { points: [[-50, -50, 0], [950, -50, 0], [950, 950, 0], [-50, 950, 0]], closed: true }
    a = node('flow_line', starts: starts, spacing: 30, boundary: box, scale: 600)[:curves]
    b = node('flow_line', starts: starts, spacing: 30, boundary: box, scale: 600)[:curves]
    assert_equal a.map(&:points), b.map(&:points)
    assert_operator a.size, :>, 10
    a.combination(2) { |p, q| p.points.each { |v| assert_operator q.points.map { |w| v.distance(w) }.min, :>=, 29.99 } }
    a.each { |c| c.points.each { |p| assert p.x.between?(-50, 950) && p.y.between?(-50, 950) && p.z.zero? } }
    assert_equal [], node('flow_line', starts: [])[:curves]
  end

  def test_curve_speed
    c = helix(2000, 20)
    t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    c.divide(10_000)
    a = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    c.frames(c.params(2000))
    b = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    pts = Array.new(10_000) { |i| V3[(i % 100) * 3 - 150, (i / 100) * 3 - 150, i % 7] }
    k = Curve.circle(Frame.new, 100, 64)
    pts.each { |p| k.closest(p) }
    d = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    puts format("\ndivide 10k %.0f ms, 2000 frames %.0f ms, closest 10k %.0f ms", (a - t) * 1e3, (b - a) * 1e3, (d - b) * 1e3)
    assert_operator d - t, :<, 2.0
  end
end
