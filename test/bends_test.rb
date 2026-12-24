# frozen_string_literal: true

require_relative 'solid_helper'

# Corners that are tighter than the pipe or the geometry that goes round them.
class BendsTest < Minitest::Test
  include SolidHelper

  R = 20.0

  def arc_path(radius, turn, legs = 300, smooth: true)
    a = turn * Math::PI / 180
    n = 12
    bend = (0..n).map { |k| [radius * Math.sin(a * k / n), radius * (1 - Math.cos(a * k / n)), 0] }
    x, y, = bend[-1]
    poly([-legs, 0, 0], *bend, [x + (legs * Math.cos(a)), y + (legs * Math.sin(a)), 0], closed: false, smooth: smooth)
  end

  HAIRPIN = [[0, 0, 0], [300, 0, 0], [40, 150, 0]].freeze

  # Pairs of triangles that go through each other.
  def crossings(mesh)
    v = mesh.verts
    tris = mesh.triangles.map { |t| t.map { |i| v[i] } }
    box = tris.map { |t| [t.map(&:x).minmax, t.map(&:y).minmax, t.map(&:z).minmax] }
    order = tris.each_index.sort_by { |i| box[i][0][0] }
    order.each_with_index.sum do |i, k|
      order[(k + 1)..].take_while { |j| box[j][0][0] <= box[i][0][1] }.count do |j|
        [1, 2].all? { |a| box[i][a][1] >= box[j][a][0] && box[j][a][1] >= box[i][a][0] } && (through?(tris[i], tris[j]) || through?(tris[j], tris[i]))
      end
    end
  end

  def through?(a, b)
    n = (b[1] - b[0]).cross(b[2] - b[0]).normalize
    [[0, 1], [1, 2], [2, 0]].any? do |i, j|
      p = (a[i] - b[0]).dot(n)
      q = (a[j] - b[0]).dot(n)
      next false unless (p > 1e-4 && q < -1e-4) || (p < -1e-4 && q > 1e-4)

      x = a[i].lerp(a[j], p / (p - q))
      3.times.all? { |k| (b[(k + 1) % 3] - b[k]).normalize.cross(x - b[k]).dot(n) > 1e-4 }
    end
  end

  # Volume of everything within r of a path that lies flat, less the round ends: the thickness over every square of a fine grid.
  def true_volume(curve, r, step = 1.5)
    pts = curve.points
    sides = (curve.closed ? pts + [pts[0]] : pts).each_cons(2).map { |a, b| d = b - a; [a.x, a.y, d.x, d.y, d.length2] }
    xs = pts.map(&:x).minmax
    ys = pts.map(&:y).minmax
    sum = 0.0
    (xs[0] - r).step(xs[1] + r, step) do |x|
      (ys[0] - r).step(ys[1] + r, step) do |y|
        best = r * r
        sides.each_with_index do |(ax, ay, dx, dy, l), i|
          f = (((x - ax) * dx) + ((y - ay) * dy)) / l
          next if !curve.closed && ((i.zero? && f.negative?) || (i == sides.size - 1 && f > 1))

          f = f.clamp(0.0, 1.0)
          e = ((x - ax - (dx * f))**2) + ((y - ay - (dy * f))**2)
          best = e if e < best
        end
        sum += 2 * Math.sqrt((r * r) - best)
      end
    end
    sum * step * step
  end

  def nearest(mesh, curve) = mesh.verts.map { |p| curve.with(smooth: false).closest(p)[2] }.min

  def test_pipe_round_tight_corners
    square = poly([0, 0, 0], [300, 0, 0], [300, 300, 0], [0, 300, 0])
    { 'hairpin' => line(*HAIRPIN), 'sharper hairpin' => line([0, 0, 0], [600, 0, 0], [10, 104, 0]),
      'small bend' => arc_path(5, 90), 'small bend, polyline' => arc_path(5, 90, smooth: false), 'small bend far round' => arc_path(10, 150),
      'small round corners' => square.fillet(5), 'sharp triangle' => poly([0, 0, 0], [600, 0, 0], [600, 200, 0]),
      'zigzag' => line([0, 0, 0], [300, 0, 0], [60, 90, 0], [360, 130, 0], [100, 240, 0]) }.each do |name, c|
      m = assert_solid node('pipe', curve: c, radius: R, sides: 48), name
      assert_empty @warnings, name
      assert_equal 0, crossings(m), name
      assert_operator nearest(m, c), :>, R - 0.05, "#{name}: a point lies inside the pipe"
      assert_operator m.verts.map { |p| c.closest(p)[2] }.max, :<, R * 2.01, "#{name}: sticks out"
      assert_in_epsilon true_volume(c, R), m.volume, 0.01, name
    end
  end

  def test_pipe_in_space_and_with_changing_radius
    short = line([0, 0, 0], [200, 0, 0], [205, 8, 3], [206, 14, 12], [200, 20, 220])
    hairpin = line([0, 0, 0], [300, 0, 0], [60, 80, 90], [350, 160, 100])
    [short, hairpin].each do |c|
      [{ radius: R }, { radii: [20, 8, 15] }, { radii: [20, 0] }].each do |r|
        %w[flat round].each do |ends|
          m = assert_solid node('pipe', curve: c, ends: ends, **r)
          assert_equal 0, crossings(m)
          assert_empty @warnings
        end
      end
    end
    refute node('pipe', curve: line(*HAIRPIN), radius: R, ends: 'open').closed?
  end

  def test_repeated_points_change_nothing
    twice = HAIRPIN.flat_map { |p| [p, p] }
    assert_in_delta node('pipe', curve: line(*HAIRPIN)).volume, node('pipe', curve: line(*twice)).volume, 1e-3
  end

  # What came out right before is still made by the very same steps.
  def test_gentle_pipes_stay_as_they_were
    [line([0, 0, 0], [300, 0, 0], [300, 300, 0]), line([0, 0, 0], [300, 0, 0], [150, 260, 0]), rect, helix, circle(400, 48), star(500, 300)].each do |c|
      pts, ts = Solids.path_points(c)
      mitred = Solids.skin(Solids.rings(pts, c.closed, ts, Solids.unit_circle(12), scales: [R] * pts.size), closed: c.closed)
      m = node('pipe', curve: c, radius: R)
      assert_equal mitred.faces, m.faces
      assert_equal mitred.verts, m.verts
      assert_empty @warnings
    end
  end

  def test_a_pipe_without_room_says_so
    m = node('pipe', curve: line([0, 0, 0], [300, 0, 0], [100, 0, 0]), radius: R)
    assert m.closed?
    assert_match(/straight back on itself at \(300, 0, 0\)/, @warnings.join)
    { 'legs too short' => line([0, 0, 0], [300, 0, 0], [0, 26, 0]), 'legs too close' => arc_path(10, 180),
      'no hole left' => poly([0, 0, 0], [30, 0, 0], [30, 30, 0], [0, 30, 0]) }.each do |name, c|
      assert node('pipe', curve: c, radius: R).closed?, name
      assert_match(/too thick for the curve near .* make the radius [\d.]+ or less/, @warnings.join, name)
      good = @warnings.join[/radius ([\d.]+)/, 1].to_f
      m = assert_solid node('pipe', curve: c, radius: good), name
      assert_empty @warnings, "#{name}: the radius it advises does not fit"
      assert_equal 0, crossings(m), name
    end
  end

  def bar(w = 60, d = 40, h = 1000) = Solids.box(Frame.new, -w / 2.0, w / 2.0, -d / 2.0, d / 2.0, 0, h)

  # On a mitred path a section with its middle on the path keeps its volume: area x length.
  def test_bend_along_a_curve_with_corners
    { 'right angle' => line([0, 0, 0], [300, 0, 0], [300, 300, 0]), 'corner' => line([0, 0, 0], [300, 0, 0], [150, 260, 0]),
      'hairpin' => line(*HAIRPIN), 'closed square' => poly([0, 0, 0], [300, 0, 0], [300, 300, 0], [0, 300, 0]),
      'in space' => line([0, 0, 0], [200, 0, 0], [200, 200, 0], [200, 200, 200], [0, 200, 200], [0, 0, 240]),
      'repeated points' => line([0, 0, 0], [300, 0, 0], [300, 0, 0], [300, 300, 0]) }.each do |name, c|
      [7, 24, 100].each do |divide|
        m = node('bend_along_curve', geometry: bar, curve: c, divide: divide)
        assert m.closed?, name
        assert_equal 0, crossings(m), "#{name} #{divide}"
        assert_in_epsilon 2400 * c.length, m.volume, 1e-6, "#{name} #{divide}"
        assert_equal name == 'hairpin', @warnings.any?, name
      end
    end
  end

  def test_the_corner_itself_gets_points
    m = node('bend_along_curve', geometry: bar(60, 40), curve: line([0, 0, 0], [300, 0, 0], [300, 300, 0]), divide: 7)
    [[270, 30], [330, -30]].each { |x, y| assert m.verts.any? { |p| (p.x - x).abs < 1e-6 && (p.y - y).abs < 1e-6 }, "#{x}, #{y}" }
    few = node('bend_along_curve', geometry: bar, curve: line([0, 0, 0], [300, 0, 0], [300, 300, 0]), divide: 0)
    assert_equal 8, few.verts.size
  end

  # A bend that is tighter than half the bar becomes one corner.
  def test_bend_along_a_curve_with_a_tight_bend
    [arc_path(5, 90), arc_path(5, 90, smooth: false)].each do |c|
      m = node('bend_along_curve', geometry: bar, curve: c)
      assert m.closed?
      assert_empty @warnings
      assert_equal 0, crossings(m)
      assert_in_epsilon 2400 * 610, m.volume, 1e-3 # to the corner and back: 2 x (300 + 5)
    end
  end

  def test_bend_along_a_gentle_curve_stays_as_it_was
    [arc_path(200, 90), helix(300, 600, 1), circle(300, 48)].each do |c|
      m = node('bend_along_curve', geometry: bar, curve: c)
      fine = Bending.sliced(bar, Frame.new, *Bending.pieces(0.0, 1000.0, 24))
      old = FrameTools.deform(fine) { |p| c.frames([p.z / 1000]).first.point(p.x, p.y, 0) }
      assert_equal old.faces, m.faces
      old.verts.zip(m.verts) { |a, b| assert_operator a.distance(b), :<, 1e-5 }
      assert_empty @warnings
    end
  end

  def test_bend_along_other_geometry
    corner = line([0, 0, 0], [300, 0, 0], [300, 300, 0])
    middle = node('bend_along_curve', geometry: line([0, 0, 0], [0, 0, 500]), curve: corner)
    assert_operator middle.points.map { |p| corner.closest(p)[2] }.max, :<, 1e-6
    beside = node('bend_along_curve', geometry: line([0, 0, 0], [30, 0, 0], [30, 0, 500]), curve: corner)
    side = beside.points.last(5).map { |p| corner.closest(p)[2] }
    side.each { |d| assert_in_delta 30, d, 1e-6 }
    copy = Instance.new([bar(60, 40, 500)], Xform.translate(V3.new(0, 0, 500)), color: '#123456')
    m = node('bend_along_curve', geometry: [bar(60, 40, 500), copy], curve: corner)
    assert_equal '#123456', m[1].color
    assert_in_epsilon 2400 * 600, m.sum(&:volume), 1e-6
    long = node('bend_along_curve', geometry: bar(60, 40, 800), curve: corner, stretch: false)
    assert_in_epsilon 2400 * 800, long.volume, 1e-6
    hollow = Solids.prism([V3.new(-30, -30), V3.new(30, -30), V3.new(30, 30), V3.new(-30, 30)], [[V3.new(-10, -10), V3.new(-10, 10), V3.new(10, 10), V3.new(10, -10)]], V3.new(0, 0, 500))
    m = node('bend_along_curve', geometry: hollow, curve: corner)
    assert m.closed?
    assert_in_epsilon 3200 * 600, m.volume, 1e-6
  end

  def test_no_room_to_bend_along_says_so
    assert node('bend_along_curve', geometry: bar, curve: arc_path(10, 180)).closed?
    assert_match(/too wide for the curve near/, @warnings.join)
    node('bend_along_curve', geometry: bar, curve: line([0, 0, 0], [300, 0, 0], [0, 26, 0]))
    assert_match(/too wide for the curve near \(300, 0, 0\)/, @warnings.join)
    node('bend_along_curve', geometry: bar, curve: line([0, 0, 0], [300, 0, 0], [100, 0, 0]))
    assert_match(/straight back on itself/, @warnings.join)
  end

  def test_wild_curves_stay_quick
    r = Random.new(3)
    c = line(*Array.new(3000) { [r.rand * 1000, r.rand * 1000, r.rand * 1000] })
    assert_operator ms { assert node('pipe', curve: c, radius: 60).closed? }, :<, 8000
    assert_operator ms { assert node('bend_along_curve', geometry: bar, curve: c).closed? }, :<, 8000
  end
end
