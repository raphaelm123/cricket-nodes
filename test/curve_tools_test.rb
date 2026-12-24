# frozen_string_literal: true

require_relative 'solid_helper'

class CurveToolsTest < Minitest::Test
  include SolidHelper

  TILT = Xform.translate(V3[300, -200, 900]) * Xform.rotate(V3::O, V3[1, 2, 0.5], 57)
  PLACES = [Xform.identity, TILT].freeze

  def near(a, b, tol = 1e-6, msg = nil) = assert_operator(a.distance(b), :<=, tol, "#{msg} #{a.inspect} is not #{b.inspect}")
  def total(curves) = curves.sum(0.0, &:length)

  # End to end, the pieces must run along the whole curve again.
  def assert_chain(curve, pieces)
    pieces.each { |q| refute q.closed }
    pieces.each_cons(2) { |p, q| near(p.points[-1], q.points[0]) }
    if curve.closed then near(pieces[-1].points[-1], pieces[0].points[0])
    else
      near(pieces[0].points[0], curve.points[0])
      near(pieces[-1].points[-1], curve.points[-1])
    end
    curve.points.each { |p| assert(pieces.any? { |q| q.points.any? { |r| r.near?(p, 2e-3) } }, 'a point got lost') }
  end

  # Inside a mesh, by the solid angle of all its triangles. Shares nothing with the code that is tested.
  def around?(mesh, p)
    sum = mesh.triangles.sum do |t|
      a, b, c = t.map { |i| mesh.verts[i] - p }
      x, y, z = [a, b, c].map(&:length)
      2 * Math.atan2(a.dot(b.cross(c)), (x * y * z) + (a.dot(b) * z) + (b.dot(c) * x) + (c.dot(a) * y))
    end
    sum.abs > 2 * Math::PI
  end

  # ---- cut corners ------------------------------------------------------

  def test_chamfer_exact
    PLACES.each do |x|
      sq = rect(100, 100).transform(x)
      o = node('chamfer_curve', curve: sq, distance: 10)
      assert o[:curve].closed
      assert_equal 8, o[:curve].points.size
      assert_in_delta 10_000 - (4 * 50), o[:curve].area.abs, 1e-6
      assert_operator o[:curve].normal.dot(sq.normal), :>, 0.999
      assert_equal 4, o[:cuts].size
      o[:cuts].each { |c| assert_in_delta Math.sqrt(200), c.length, 1e-9 }
      # Too large: down to half the sides.
      big = node('chamfer_curve', curve: sq, distance: 1e7)[:curve]
      assert_equal 4, big.points.size
      assert_in_delta 5000, big.area.abs, 1e-6
      open = node('chamfer_curve', curve: line([0, 0, 0], [100, 0, 0], [100, 30, 0], [200, 30, 0]).transform(x), distance: 20)[:curve]
      want = [[0, 0], [85, 0], [100, 15], [115, 30], [200, 30]]
      assert_equal 5, open.points.size
      open.points.zip(want) { |p, w| near(p, x.point(V3[*w])) }
      one = node('chamfer_curve', curve: line([0, 0, 0], [100, 0, 0], [100, 30, 0]).transform(x), distance: 50)[:curve]
      one.points.zip([[0, 0], [70, 0], [100, 30]]) { |p, w| near(p, x.point(V3[*w])) }
    end
  end

  def test_chamfer_leaves_rounds_alone
    [circle(100, 48), circle(100, 12), circle(100, 6)].each { |c| assert_same c, node('chamfer_curve', curve: c)[:curve] }
    half = Curve.arc(Frame.new, 100, 0, 180)
    d = Curve.new(half.points, closed: true) # half a disc
    o = node('chamfer_curve', curve: d, distance: 20)
    assert_equal 2, o[:cuts].size
    kept = half.points.select { |p| p.y > 30 }
    kept.each { |p| assert_includes o[:curve].points, p }
    # 20 mm along the straight side, and 20 mm along the arc.
    o[:cuts].flat_map(&:points).each { |p| assert(p.y.abs < 1e-9 ? (p.x.abs - 80).abs < 1e-9 : (Math.asin(p.y / 100) - 0.2).abs < 1e-3, p.inspect) }
    gentle = line([0, 0, 0], [100, 0, 0], [200, 20, 0])
    assert_equal 3, node('chamfer_curve', curve: gentle)[:curve].points.size
    assert_equal 4, node('chamfer_curve', curve: gentle, angle: 5)[:curve].points.size
    # Only the sharp corner of a rounded outline is left to cut.
    mixed = Curve.new([V3[0, 0, 0], V3[200, 0, 0], *Curve.arc(Frame.new(V3[150, 50, 0]), 50, 0, 90).points, V3[0, 100, 0]], closed: true)
    assert_equal 3, node('chamfer_curve', curve: mixed)[:cuts].size
  end

  def test_chamfer_area_of_any_polygon
    r = Random.new(5)
    40.times do |k|
      n = 3 + (k % 9)
      pts = Array.new(n) { |i| a = 2 * Math::PI * (i + (0.6 * r.rand)) / n; q = 200 + (r.rand * 300); V3[q * Math.cos(a), q * Math.sin(a), 0] }
      c = Curve.new(pts, closed: true).transform(TILT)
      d = 5 + (r.rand * 200)
      area = pts.each_index.sum(0.0) { |i| (pts[i - 1].x * pts[i].y) - (pts[i].x * pts[i - 1].y) } / 2
      pts.each_index do |i|
        u = pts[i] - pts[i - 1]
        v = pts[(i + 1) % n] - pts[i]
        cut = [d, u.length / 2, v.length / 2].min
        area -= u.normalize.cross(v.normalize).z * cut * cut / 2
      end
      assert_in_delta area, node('chamfer_curve', curve: c, distance: d, angle: 0)[:curve].area.abs, 1e-3
    end
  end

  def test_chamfer_odd_shapes
    lens = Curve.new(Curve.arc(Frame.new(V3[0, -60, 0]), 100, 40, 140).points + Curve.arc(Frame.new(V3[0, 68.5575, 0]), 100, 220, 320).points[1..-2], closed: true)
    o = node('chamfer_curve', curve: lens, distance: 1000)
    assert_equal 2, o[:cuts].size
    assert_operator o[:curve].area.abs, :>, lens.area.abs * 0.2
    drop = Curve.new([V3[0, 200, 0], *Curve.arc(Frame.new, 50, 160, 380).points], closed: true)
    one = node('chamfer_curve', curve: drop, distance: 1000)[:curve]
    assert_operator one.points.size, :>, 5
    spike = line([0, 0, 0], [100, 0, 0], [50, 0, 0])
    assert_equal 3, node('chamfer_curve', curve: spike)[:curve].points.size
    zig = line([0, 0, 0], [100, 0, 50], [100, 80, 100], [0, 80, 200]) # not flat
    assert_equal 6, node('chamfer_curve', curve: zig, distance: 10)[:curve].points.size
  end

  # ---- split ------------------------------------------------------------

  def test_split_at_positions
    [line([0, 0, 0], [100, 0, 0], [100, 50, 20], [0, 90, 0]), helix, rect.transform(TILT), circle(120, 48, [10, 20, 30], [1, 1, 1]), star].each do |c|
      ts = [0.2, 0.75, 0.5, 0.2, 0.91]
      o = node('split_curve', curve: c, at: ts)
      assert_equal c.closed ? 4 : 5, o[:pieces].size
      assert_equal [0.2, 0.5, 0.75, 0.91], o[:t].map { |t| t.round(9) }
      assert_chain(c, o[:pieces])
      o[:points].zip([0.2, 0.5, 0.75, 0.91]) { |p, t| near(p, c.at(t)) }
      near(o[:pieces][0].points[-1], c.at(c.closed ? 0.5 : 0.2))
      assert_in_delta c.length, total(o[:pieces]), c.length * 1e-3
      next if c.closed

      assert_equal 1, node('split_curve', curve: c, at: [0, 1])[:pieces].size
    end
    one = node('split_curve', curve: rect, at: [0.5])[:pieces]
    assert_equal 1, one.size
    refute one[0].closed
    assert_in_delta 3200, one[0].length, 1e-9
    assert_equal [0, 0, 0], node('split_curve', curve: rect, at: [0])[:pieces][0].points[-1].to_a
    assert_equal 1, node('split_curve', curve: rect, at: [0, 1])[:pieces].size
    assert_same(c = rect, node('split_curve', curve: c)[:pieces][0])
    assert_raises(CricketError) { node('split_curve', curve: line([0, 0, 0], [1, 0, 0]), at: [1.5]) }
    many = node('split_curve', curve: circle(1000, 720), at: Array.new(300) { |i| i / 300.0 })[:pieces]
    assert_equal 300, many.size
    assert_in_delta 2000 * Math::PI, total(many), 0.1
  end

  def test_split_at_points
    PLACES.each do |x|
      o = node('split_curve', curve: rect.transform(x), points: [[500, -80, 0], [1200, 300, 40], [-5, -5, 0]].map { |p| x.point(V3[*p]) })
      assert_equal 3, o[:pieces].size
      o[:points].zip([[0, 0], [500, 0], [1000, 300]]) { |p, w| near(p, x.point(V3[*w])) }
      # On a circle the true nearest place, not that on the straight piece.
      c = circle(200, 24).transform(x)
      [0.3, 1.7, 4.1].each do |a|
        [30, 190, 260, 5000].each do |far|
          p = node('split_curve', curve: c, points: [x.point(V3[far * Math.cos(a), far * Math.sin(a), 0])])[:points][0]
          near(p, x.point(V3[200 * Math.cos(a), 200 * Math.sin(a), 0]), 0.002)
        end
      end
    end
  end

  def test_split_by_curves
    PLACES.each do |x|
      c = circle(100, 48).transform(x)
      l = line([-300, 40, 0], [300, 40, 0]).transform(x)
      o = node('split_curve', curve: c, curves: [l])
      assert_equal 2, o[:pieces].size
      w = Math.sqrt(10_000 - 1600)
      o[:points].zip([[w, 40], [-w, 40]]) { |p, q| near(p, x.point(V3[*q]), 0.002) }
      back = node('split_curve', curve: l, curves: [c])
      assert_equal 3, back[:pieces].size
      assert_in_delta 2 * w, back[:pieces][1].length, 0.004
      two = node('split_curve', curve: c, curves: [circle(80, 36, [90, 0, 0]).transform(x)])
      a = ((90**2) + 10_000 - 6400) / 180.0
      two[:points].each { |p| q = x.inverse.point(p); near(q, V3[a, q.y.positive? ? Math.sqrt(10_000 - (a * a)) : -Math.sqrt(10_000 - (a * a)), 0], 0.004) }
      assert_equal 2, two[:points].size
      # A line that only touches, or ends on the curve.
      t = 0.4
      touching = line([(100 * Math.cos(t)) - (200 * Math.sin(t)), (100 * Math.sin(t)) + (200 * Math.cos(t)), 0], [(100 * Math.cos(t)) + (200 * Math.sin(t)), (100 * Math.sin(t)) - (200 * Math.cos(t)), 0])
      assert_equal 1, node('split_curve', curve: c, curves: [touching.transform(x)])[:points].size
      assert_equal 2, node('split_curve', curve: line([0, 0, 0], [100, 0, 0]).transform(x), curves: [line([30, 50, 0], [30, 0, 0]).transform(x)])[:pieces].size
      # Through a corner, and lying on a side.
      assert_equal 2, node('split_curve', curve: rect.transform(x), curves: [line([-100, -60, 0], [1100, 660, 0]).transform(x)])[:pieces].size
    end
  end

  def test_split_in_space
    # Really meeting in space, in different planes.
    a = circle(100, 40)
    b = circle(100, 40, [0, 0, 0], [1, 0.3, 0])
    o = node('split_curve', curve: a, curves: [b])
    assert_equal 2, o[:pieces].size
    way = V3[1, 0.3, 0].cross(V3::Z).normalize * 100
    o[:points].each { |p| assert_operator [p.distance(way), p.distance(-way)].min, :<, 0.003 }
    # Past each other at another height: only with a plane.
    c = line([0, 0, 0], [100, 0, 0])
    high = line([50, -50, 80], [50, 50, 80])
    assert_equal 1, node('split_curve', curve: c, curves: [high])[:pieces].size
    assert_equal 1, @warnings.size
    assert_equal 2, node('split_curve', curve: c, curves: [high], plane: [0, 0, 0])[:pieces].size
    assert_empty @warnings
  end

  def test_split_like_the_other_node
    r = Random.new(11)
    20.times do
      a, b = Array.new(2) { Curve.new(Array.new(14) { V3[r.rand * 500, r.rand * 500, 0] }, closed: r.rand < 0.5) }
      want = node('curve_intersections', a: a, b: b)
      got = node('split_curve', curve: a.transform(TILT), curves: [b.transform(TILT)])
      assert_equal want[:points].size, got[:points].size
      got[:points].zip(want[:points]) { |p, q| near(p, TILT.point(q), 1e-5) }
    end
  end

  # ---- cut with shape ---------------------------------------------------

  def cut(curve, *shapes) = node('cut_curve', curve: curve, shapes: shapes)
  def cube(s = 100) = Solids.box(Frame.new, 0, s, 0, s, 0, s)

  def test_cut_exact
    PLACES.each do |x|
      box = cube.transform(x)
      ln = ->(*pts) { line(*pts).transform(x) }
      go = lambda do |curve, inside, outside, pieces, *shapes|
        o = cut(curve, *(shapes.empty? ? [box] : shapes))
        assert_in_delta inside, total(o[:inside]), 1e-5
        assert_in_delta outside, total(o[:outside]), 1e-5
        assert_equal pieces, [o[:inside].size, o[:outside].size]
        o
      end
      go.(ln.([-50, 50, 50], [150, 50, 50]), 100, 100, [1, 2])
      go.(ln.([20, 50, 50], [80, 50, 50]), 60, 0, [1, 0])
      go.(ln.([-50, 150, 50], [150, 150, 50]), 0, 200, [0, 1])
      go.(ln.([0, 50, 50], [150, 50, 50]), 100, 50, [1, 1]) # starts on the surface
      go.(ln.([0, 50, 50], [-150, 50, 50]), 0, 150, [0, 1])
      go.(ln.([0, 50, 50], [100, 50, 50]), 100, 0, [1, 0])
      go.(ln.([-50, -50, -50], [150, 150, 150]), 100 * Math.sqrt(3), 100 * Math.sqrt(3), [1, 2]) # corner to corner
      go.(ln.([-50, 50, -50], [150, 50, 150]), 100 * Math.sqrt(2), 100 * Math.sqrt(2), [1, 2]) # edge to edge
      go.(ln.([-50, 0, 0], [150, 0, 0]), 100, 100, [1, 2]) # along an edge
      go.(ln.([-50, 50, 100], [150, 50, 100]), 100, 100, [1, 2]) # along the top
      go.(ln.([-50, -50, 100], [150, 150, 100]), 100 * Math.sqrt(2), 100 * Math.sqrt(2), [1, 2]) # along the diagonal of the top
      go.(ln.([-50, 50, 50], [50, -50, 50]), 0, 100 * Math.sqrt(2), [0, 1]) # touches an upright edge
      go.(ln.([-50, 50, 200], [50, 50, 100], [150, 50, 200]), 0, 200 * Math.sqrt(2), [0, 1]) # touches with a corner
      go.(ln.([50, 50, 200], [50, 50, 100], [80, 50, 100], [80, 50, 200]), 30, 200, [1, 2]) # lies on it for a while
      go.(ln.([50, 50, 200], [50, 50, 100], [50, 50, 50], [120, 50, 50]), 100, 120, [1, 2]) # a point exactly on the surface
      # The part outside touches the solid exactly halfway.
      go.(ln.([50, 50, 50], [150, 50, 50], [150, 20, 50], [100, 20, 50], [150, 20, 50], [150, -10, 50], [100, -10, 50]), 50, 260, [1, 1])
      # Two solids side by side are one shape.
      go.(ln.([-50, 50, 50], [250, 50, 50]), 200, 100, [1, 2], box, Solids.box(Frame.new, 100, 200, 0, 100, 0, 100).transform(x))
      go.(ln.([100, -50, 50], [100, 150, 50]), 100, 100, [1, 2], box, Solids.box(Frame.new, 100, 200, 0, 100, 0, 100).transform(x))
      # A closed curve: the piece over the seam is one.
      loop_ = poly([50, 50, 50], [150, 50, 50], [150, 80, 50], [50, 80, 50]).transform(x)
      o = go.(loop_, 130, 130, [1, 1])
      refute o[:inside][0].closed
      near(o[:points][0], x.point(V3[100, 50, 50]))
      whole = go.(poly([20, 20, 50], [80, 20, 50], [80, 80, 50], [20, 80, 50]).transform(x), 240, 0, [1, 0])
      assert whole[:inside][0].closed
    end
  end

  def test_cut_with_outlines
    PLACES.each do |x|
      ring = circle(100, 48).transform(x)
      l = line([-300, 40, 500], [300, 40, -200]).transform(x) # slanting: seen square to the outline
      o = cut(l, ring)
      w = Math.sqrt(8400)
      assert_equal [1, 2], [o[:inside].size, o[:outside].size]
      o[:points].each_with_index { |p, i| q = x.inverse.point(p); assert_in_delta i.zero? ? -w : w, q.x, 0.003 }
      sq = rect(100, 100).transform(x)
      up = line([50, 50, -10], [50, 50, 300]).transform(x)
      assert_equal 1, cut(up, sq)[:inside].size
      assert_equal 1, cut(line([500, 50, -10], [500, 50, 300]).transform(x), sq)[:outside].size
      side = cut(line([-50, 0, 0], [150, 0, 0]).transform(x), sq) # along a side
      assert_in_delta 100, total(side[:inside]), 1e-6
      two = cut(line([-50, 50, 0], [250, 50, 0]).transform(x), sq, rect(100, 100).transform(x * Xform.translate(V3[100, 0, 0])))
      assert_equal [1, 2], [two[:inside].size, two[:outside].size]
      assert_in_delta 200, total(two[:inside]), 1e-6
      # Both kinds together.
      mix = cut(line([-50, 50, 50], [350, 50, 50]).transform(x), sq, Solids.box(Frame.new, 200, 300, 0, 100, 0, 100).transform(x))
      assert_equal [2, 3], [mix[:inside].size, mix[:outside].size]
    end
  end

  def test_cut_against_brute_force
    r = Random.new(3)
    shapes = [node('sphere', radius: 200), node('torus', segments: 16, sides: 8), node('thicken', geometry: wavy(12, 9, 600)), node('cylinder', radius: 150, height: 300),
              node('extrude', curve: star(250, 90), direction: 200)].map { |m| [m].flatten[0] }
    shapes.each do |m|
      lo, hi = m.bounds
      4.times do |k|
        x = k.odd? ? TILT : Xform.identity
        pts = Array.new(9) { V3[*%i[x y z].map { |a| lo.send(a) - 30 + (r.rand * (hi.send(a) - lo.send(a) + 60)) }] }
        c = k < 2 ? Curve.new(pts, closed: k.zero?) : Curve.interpolate(pts, closed: k == 2)
        o = cut(c.transform(x), m.transform(x))
        assert_in_delta c.length, total(o[:inside] + o[:outside]), c.length * 2e-3
        bad = [[:inside, true], [:outside, false]].sum do |port, want|
          o[port].sum { |q| Array.new(4) { |i| q.at((i + 0.5) / 4) }.count { |p| around?(m, x.inverse.point(p)) != want } }
        end
        assert_equal 0, bad, "#{m.inspect} #{k}"
      end
    end
  end

  def test_cut_smooth_ends_on_the_true_bend
    c = circle(100, 24)
    o = cut(c, Solids.box(Frame.new, 30, 300, -200, 200, -50, 50))
    y = Math.sqrt(10_000 - 900)
    o[:points].each { |p| assert_in_delta 30, p.x, 1e-6; assert_in_delta y, p.y.abs, 0.01 }
    assert_equal [1, 1], [o[:inside].size, o[:outside].size]
  end

  def test_cut_refuses
    assert_raises(CricketError) { cut(rect, wavy) }
    assert_raises(CricketError) { cut(rect, line([0, 0, 0], [1, 1, 1])) }
    assert_raises(CricketError) { cut(rect, helix.with(closed: true)) }
    assert_raises(CricketError) { cut(rect) }
  end

  # ---- start ------------------------------------------------------------

  def test_start
    PLACES.each do |x|
      sq = rect(100, 100).transform(x)
      o = node('start_point', curves: [sq], to: 'position', position: 0.375)
      near(o[:points][0], x.point(V3[100, 50, 0]))
      assert_in_delta 10_000, o[:curves][0].area(sq.normal), 1e-6
      assert_equal 5, o[:curves][0].points.size
      again = node('start_point', curves: o[:curves], to: 'corner', points: [x.point(V3[-9, 120, 0])])[:curves][0]
      near(again.points[0], x.point(V3[0, 100, 0]))
      moved = node('start_point', curves: o[:curves], to: 'position', position: 0.125)[:curves][0]
      assert_equal 5, moved.points.size # the old start is gone
      p = node('start_point', curves: [sq], to: 'point', points: [x.point(V3[70, 130, 9])])[:points][0]
      near(p, x.point(V3[70, 100, 0]))
      c = circle(100, 24).transform(x)
      turned = node('start_point', curves: [c], to: 'point', points: [x.point(V3[30, 40, 0])])[:curves][0]
      near(turned.points[0], x.point(V3[60, 80, 0]), 1e-4)
      assert_equal 24, turned.points.size
      turned.points.each { |q| assert_in_delta 100, q.distance(x.point(V3::O)), 1e-9 }
      assert_in_delta c.area(c.normal), turned.area(c.normal), 1e-6
    end
    assert_raises(CricketError) { node('start_point', curves: [line([0, 0, 0], [1, 0, 0])]) }
    assert_raises(CricketError) { node('start_point', curves: [rect], to: 'point') }
  end

  def test_starts_alike
    r = Random.new(8)
    squares = Array.new(8) do |k|
      c = rect(200, 200).transform(Xform.rotate(V3[100, 100, 0], V3::Z, 8 * k)).transform(Xform.translate(V3[0, 0, 100 * k]))
      c = c.with(points: c.points.rotate(r.rand(4)))
      k == 3 || k == 6 ? c.reverse : c
    end
    o = node('start_point', curves: squares)
    o[:curves].each { |c| assert_operator c.normal.dot(o[:curves][0].normal), :>, 0.999 }
    # Start to start the short way: 8 degrees on a circle of 141 mm, and 100 mm up.
    want = Math.hypot(100, 2 * Math.sqrt(20_000) * Math.sin(4 * Math::PI / 180))
    o[:points].each_cons(2) { |a, b| assert_in_delta want, a.distance(b), 1e-6 }
    assert_solid node('loft', curves: o[:curves]) if o[:curves].all? { |c| c.points.size == 4 }
    kept = node('start_point', curves: squares, same_way: false)[:curves]
    assert_operator kept[3].normal.dot(kept[0].normal), :<, 0
    # Rings round a bent path.
    path = Curve.arc(Frame.new, 1000, 0, 150)
    rings = path.frames([0, 0.2, 0.4, 0.6, 0.8, 1]).map { |f| Curve.circle(f.spin(r.rand * 360), 100, 24) }
    starts = node('start_point', curves: rings)[:points]
    side = starts.zip(path.frames([0, 0.2, 0.4, 0.6, 0.8, 1])).map { |p, f| q = f.local(p); Math.atan2(q.y, q.x) }
    side.each { |a| assert_in_delta side[0], a, 1e-3 }
  end

  # ---- touching ---------------------------------------------------------

  # The distance from a point to a line or arc drawn as short pieces, by looking at many places.
  def closest_way(curve, p) = Array.new(2001) { |i| curve.at(i / 2000.0).distance(p) }.min

  def test_lines_from_a_point
    PLACES.each do |x|
      o = node('tangent_lines', circle: circle(60, 48).transform(x), point: x.point(V3[100, 0, 0]))
      assert_empty @warnings
      assert_equal 2, o[:from_point].size
      o[:from_point].each { |l| assert_in_delta 80, l.length, 1e-9; near(l.points[0], x.point(V3[100, 0, 0])); assert_in_delta 60, closest_way(l, x.point(V3::O)), 1e-6 }
      near(o[:from_point][0].points[1], x.point(V3[36, -48, 0]), 1e-6) if x.equal?(PLACES[0]) # on the left on the way there
      assert_empty o[:outer] + o[:inner]
    end
    inside = node('tangent_lines', circle: circle(60), point: [10, 0, 0])
    assert_empty inside[:from_point]
    assert_match(/inside/, @warnings[0])
    node('tangent_lines', circle: circle(60, 48), point: [60, 0, 0])
    assert_match(/on the circle/, @warnings[0])
    # From above the plane it still touches.
    l = node('tangent_lines', circle: circle(60, 48), point: [100, 0, 500])[:from_point][0]
    assert_in_delta 0, (l.points[1] - l.points[0]).dot(l.points[1]), 1e-6
    assert_raises(CricketError) { node('tangent_lines', circle: rect, point: [0, 0, 0]) }
    assert_raises(CricketError) { node('tangent_lines', circle: circle) }
  end

  def test_lines_between_circles
    r = Random.new(2)
    30.times do |k|
      x = PLACES[k % 2]
      r1, r2 = 20 + (r.rand * 100), 20 + (r.rand * 100)
      a = r.rand * 6.28
      d = r1 + r2 + 1 + (r.rand * 300)
      c2 = V3[d * Math.cos(a), d * Math.sin(a), 0]
      one = circle(r1, 40).transform(x)
      two = circle(r2, 32, c2.to_a, k.even? ? [0, 0, 1] : [0, 0, -1]).transform(x)
      o = node('tangent_lines', circle: one, other: two)
      assert_equal [2, 2], [o[:outer].size, o[:inner].size]
      o[:outer].each { |l| assert_in_delta Math.sqrt((d * d) - ((r1 - r2)**2)), l.length, 1e-6 }
      o[:inner].each { |l| assert_in_delta Math.sqrt((d * d) - ((r1 + r2)**2)), l.length, 1e-6 }
      (o[:outer] + o[:inner]).each do |l|
        [[l.points[0], V3::O, r1], [l.points[1], c2, r2]].each do |p, c, q|
          c = x.point(c)
          assert_in_delta q, p.distance(c), 1e-6
          assert_in_delta 0, (p - c).normalize.dot((l.points[1] - l.points[0]).normalize), 1e-6
        end
      end
      meet = ->(ls) { u, v = ls.map { |l| [l.points[0], l.points[1]].map { |p| q = x.inverse.point(p); [q.x, q.y] } }; Intersect.segments(*u, *v) }
      assert meet.(o[:inner]), 'inner lines cross'
      assert_nil meet.(o[:outer])
    end
    left = node('tangent_lines', circle: circle(10), other: circle(10, 32, [100, 0, 0]))
    assert_in_delta 10, left[:outer][0].points[0].y, 1e-9
    over = node('tangent_lines', circle: circle(100), other: circle(80, 32, [90, 0, 0]))
    assert_equal [2, 0, 1], [over[:outer].size, over[:inner].size, @warnings.size]
    within = node('tangent_lines', circle: circle(100), other: circle(20, 32, [10, 0, 0]))
    assert_empty within[:outer] + within[:inner]
    assert_match(/inside/, @warnings[0])
    node('tangent_lines', circle: circle(100), other: circle(100))
    assert_match(/same/, @warnings[0])
    assert_raises(CricketError) { node('tangent_lines', circle: circle, other: circle(50, 32, [300, 0, 40])) }
    assert_raises(CricketError) { node('tangent_lines', circle: circle, other: circle(50, 32, [300, 0, 0], [1, 0, 1])) }
  end

  # At its ends an arc goes the same way as the circle it touches.
  def assert_touches(arc, radius, centre, ends)
    got = Touching.circle(arc)
    assert got, 'not known again as an arc'
    assert_in_delta radius, got.radius, radius * 1e-6
    near(got.centre, centre, radius * 1e-6)
    arc.points.each { |p| assert_in_delta radius, p.distance(centre), radius * 1e-9 }
    [arc.points[0], arc.points[-1]].zip(ends) do |p, (c, r)|
      assert_in_delta r, p.distance(c), 1e-6
      assert_in_delta 0, (p - c).normalize.cross((centre - p).normalize).length, 1e-6
    end
  end

  def test_arcs
    r = Random.new(4)
    30.times do |k|
      x = PLACES[k % 2]
      r1, r2 = 20 + (r.rand * 100), 20 + (r.rand * 100)
      a = r.rand * 6.28
      d = r1 + r2 + (r.rand * 300)
      c2 = V3[d * Math.cos(a), d * Math.sin(a), 0]
      radius = ((d + r1 + r2) / 2) + 1 + (r.rand * 400)
      o = node('tangent_arcs', a: circle(r1, 40).transform(x), b: circle(r2, 40, c2.to_a).transform(x), radius: radius)
      assert_empty @warnings
      assert_equal [2, 2, 4], [o[:bridging].size, o[:hugging].size, o[:mixed].size]
      all = o[:bridging] + o[:hugging] + o[:mixed]
      ends = [[x.point(V3::O), r1], [x.point(c2), r2]]
      all.zip(o[:centres]) { |arc, m| assert_touches(arc, radius, m, ends) }
      # From outside the arc keeps clear of the circles; round them it has them inside.
      o[:bridging].zip(o[:centres][0, 2]) { |_, m| ends.each { |c, q| assert_in_delta radius + q, m.distance(c), 1e-6 } }
      o[:hugging].zip(o[:centres][2, 2]) { |_, m| ends.each { |c, q| assert_in_delta radius - q, m.distance(c), 1e-6 } }
      # The first one lies on the left.
      [:bridging, :hugging].each { |p| [1, -1].zip(o[p]) { |s, arc| q = x.inverse.point(arc.at(0.5)); assert_operator s * ((c2.x * q.y) - (c2.y * q.x)), :>, 0, p } }
    end
    short = node('tangent_arcs', a: circle(50), b: circle(50, 32, [300, 0, 0]), radius: 60)
    assert_empty short.values.flatten
    assert_match(/at least 100/, @warnings[0])
    half = node('tangent_arcs', a: circle(50), b: circle(50, 32, [300, 0, 0]), radius: 100)
    assert_equal 2, half[:bridging].size
    assert_operator half[:bridging][0].at(0.5).y * half[:bridging][1].at(0.5).y, :<, 0
    node('tangent_arcs', a: circle(100), b: circle(20, 32, [10, 0, 0]), radius: 60)
    assert_match(/inside/, @warnings[0])
  end

  def test_arcs_with_lines
    PLACES.each do |x|
      base = line([-500, 0, 0], [500, 0, 0]).transform(x)
      o = node('tangent_arcs', a: base, b: circle(80, 48, [0, 60, 0]).transform(x), radius: 50)
      # Seen from the line: 50 up, and 130 from the middle.
      w = Math.sqrt((130**2) - (10**2))
      high = o[:bridging].zip(o[:centres]).select { |_, m| x.inverse.point(m).y.positive? }
      assert_equal 2, high.size
      high.each do |arc, m|
        q = x.inverse.point(m)
        assert_in_delta w, q.x.abs, 1e-6
        near(arc.points[0], x.point(V3[q.x, 0, 0]), 1e-6)
        assert_in_delta 80, arc.points[-1].distance(x.point(V3[0, 60, 0])), 1e-6
      end
      corner = node('tangent_arcs', a: line([0, 0, 0], [100, 0, 0]).transform(x), b: line([0, 0, 0], [0, 100, 0]).transform(x), radius: 30)
      assert_equal 1, corner[:bridging].size
      near(corner[:centres][0], x.point(V3[30, 30, 0]))
      assert_in_delta 15 * Math::PI, corner[:bridging][0].length, 0.1
    end
    node('tangent_arcs', a: line([0, 0, 0], [10, 0, 0]), b: line([0, 0, 0], [0, 10, 0]), radius: 30)
    assert_match(/longer/, @warnings[0])
    assert_raises(CricketError) { node('tangent_arcs', a: line([0, 0, 0], [10, 0, 0]), b: line([0, 5, 0], [10, 5, 0])) }
    assert_raises(CricketError) { node('tangent_arcs', a: rect, b: circle) }
  end

  def test_quick
    ball = node('geodesic_sphere', radius: 500, detail: 5)
    long = Curve.interpolate(Array.new(200) { |i| V3[600 * Math.sin(i), 600 * Math.cos(i * 1.3), 600 * Math.sin(i * 0.7)] })
    assert_operator ms { cut(long, [ball].flatten[0]) }, :<, 3000
    assert_operator ms { node('split_curve', curve: long, curves: [circle(400, 720)]) }, :<, 2000
    assert_operator ms { node('chamfer_curve', curve: circle(500, 5000).with(smooth: false)) }, :<, 1000
  end
end
