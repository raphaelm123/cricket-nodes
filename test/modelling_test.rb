# frozen_string_literal: true

require_relative 'solid_helper'

# Sweep along two rails, surface from a curve network, Voronoi in space.
class ModellingTest < Minitest::Test
  include SolidHelper

  PI = Math::PI

  # ---- two rails -----------------------------------------------------------------

  # A gable, 100 wide and 60 high: 4500 mm2.
  def gable = poly([0, 0], [100, 0], [100, 30], [50, 60], [0, 30])
  def sweep(profiles, a, b, **) = node('sweep_two', profiles: [profiles].flatten, rail_a: a, rail_b: b, **)
  def ring(r, n, turn = 0, z = 0) = poly(*Array.new(n) { |i| t = 2 * PI * (i + turn) / n; [r * Math.cos(t), r * Math.sin(t), z] }, smooth: true)

  def test_straight_rails_give_the_plain_extrusion
    plain = node('extrude', curve: gable, height: 1000)
    a = line([0, 0, 0], [0, 1000, 0])
    b = line([100, 0, 0], [100, 1000, 0])
    many = line(*[0, 1, 7, 300, 301, 650, 1000].map { |y| [100, y, 0] })
    [[a, b], [a, b.reverse], [a.reverse, b], [b, a], [a, many], [many.reverse, a]].each do |rails|
      %w[keep scale].each do |h|
        [gable, gable.reverse].each do |p|
          m = sweep(p, *rails, height: h)[:mesh]
          assert_solid m
          assert_in_delta plain.volume, m.volume, 1e-3
          assert_in_delta plain.area, m.area, 1e-3
          assert_in_delta 60, m.bounds[1].z, 1e-6
          assert_empty @warnings
        end
      end
    end
  end

  def test_rails_that_spread_apart
    a = line([0, 0, 0], [-100, 1000, 0])
    b = line([100, 0, 0], [200, 1000, 0])
    assert_in_delta 45 * 200 * 1000, assert_solid(sweep(gable, a, b)[:mesh]).volume, 1e-2 # the width grows, the height does not
    assert_in_delta 0.45 * (1e4 + 3e4 + 9e4) / 3 * 1000, assert_solid(sweep(gable, a, b, height: 'scale')[:mesh]).volume, 1e-2 # a cut-off pyramid
    # Meeting in a point.
    tip = sweep(gable, line([0, 0, 0], [50, 900, 0]), line([100, 0, 0], [50, 900, 0]), height: 'scale')[:mesh]
    assert_in_delta 4500 * 900 / 3, assert_solid(tip).volume, 1e-2
    both = sweep(gable, line([0, 0, 0], [-50, 300, 0], [0, 600, 0]), line([0, 0, 0], [50, 300, 0], [0, 600, 0]), height: 'scale')[:mesh]
    assert_in_delta 4500 * 300 / 3 * 2, assert_solid(both).volume, 1e-2
  end

  def test_circular_rails_give_the_turned_solid
    turned = node('revolve', profile: poly(*gable.points.map { |p| [400 + p.x, 0, p.y] }), sides: 96)
    [[0, false], [17, false], [40.37, false], [71, true]].each do |turn, back|
      b = ring(500, 96, turn)
      m = assert_solid(sweep(gable, ring(400, 96), back ? b.reverse : b)[:mesh])
      assert_in_delta turned.volume, m.volume, turned.volume * 1e-5
      assert_equal 96 * 5, m.verts.size
    end
    # Pappus: area times the way of its middle.
    m = sweep(gable, ring(400, 300), ring(500, 200, 5))[:mesh]
    assert_in_delta 4500 * 2 * PI * 450, m.volume, 4500 * 2 * PI * 450 * 2e-4
    arcs = [400, 500].map { |r| Curve.arc(Frame.new, r, 0, 90, 60) }
    assert_in_delta turned.volume / 4, assert_solid(sweep(gable, arcs[0], arcs[1].reverse)[:mesh]).volume, turned.volume * 1e-3
  end

  def test_corners
    inner = line([100, 0, 0], [100, 900, 0], [1000, 900, 0])
    %w[keep scale].each do |h|
      m = assert_solid(sweep(gable, line([0, 0, 0], [0, 1000, 0], [1000, 1000, 0]), inner, height: h)[:mesh])
      assert_in_delta 45 * (100_000 + 90_000), m.volume, 1e-2
      assert_equal 15, m.verts.size
    end
    # Upwards: the ridge is 60 inside the bend. Minus twice the first moment of the profile.
    m = sweep(gable, line([0, 0, 0], [1000, 0, 0], [1000, 0, 1000]), line([0, 100, 0], [1000, 100, 0], [1000, 100, 1000]))[:mesh]
    assert_in_delta (4500 * 2000) - (2 * ((3000 * 15) + (1500 * 40))), assert_solid(m).volume, 1e-2
    # A picture frame, with rails that start at different corners and run opposite ways.
    frame = sweep(gable, rect(1000, 600), poly([900, 500, 0], [900, 100, 0], [100, 100, 0], [100, 500, 0]))[:mesh]
    assert_in_delta 45 * (600_000 - 320_000), assert_solid(frame).volume, 1e-2
    # One rail with a corner, the other without.
    assert_solid sweep(gable, line([0, 0, 0], [-300, 500, 0], [0, 1000, 0]), line([400, 0, 0], [400, 1000, 0]))[:mesh]
  end

  def test_open_profiles
    arch = line([0, 0], [30, 40], [70, 40], [100, 0])
    a = line([0, 0, 0], [0, 1000, 100])
    b = line([300, 0, 0], [500, 1000, 100])
    [arch, arch.reverse, arch.transform(Xform.rotate(V3::O, V3::Z, 20))].each do |p|
      o = sweep(p, b, a)
      o[:surface].rows.each { |r| assert_in_delta 0, [a.closest(r[0])[2] + b.closest(r[-1])[2], b.closest(r[0])[2] + a.closest(r[-1])[2]].min, 1e-6 }
      assert_operator o[:surface].normal(0.5, 0.5).z, :>, 0.9
      refute o[:mesh].closed?
      assert_solid node('thicken', geometry: o[:surface], thickness: 10)
    end
    # The ends of a boat: both rails meet, the height stays.
    side = ->(k) { Curve.new(Array.new(25) { |i| V3[k * 400 * Math.sin(PI * i / 24), i * 100, 0] }, smooth: true) }
    o = sweep(line([0, 0], [50, -60], [100, 0]), side.(-1), side.(1))
    assert_in_delta(-60, o[:surface].rows.flatten.map(&:z).min, 1e-6)
    assert_raises(CricketError) { sweep(gable, side.(-1), side.(1)) }
    assert_solid sweep(gable, side.(-1), side.(1), height: 'scale')[:mesh]
  end

  def test_several_profiles
    low = poly([0, 0], [100, 0], [100, 10], [0, 10])
    high = poly([0, 0], [100, 0], [100, 40], [0, 40])
    a = line([0, 0, 0], [0, 1000, 0])
    b = line([100, 0, 0], [100, 1000, 0])
    assert_in_delta 100 * 25 * 1000, assert_solid(sweep([low, high], a, b)[:mesh]).volume, 1e-2
    m = assert_solid(sweep([low, high, circle(50)], a, b, height: 'scale')[:mesh])
    assert_operator m.volume, :>, 100_000
    loop_ = sweep([low, high, low, high], ring(400, 96), ring(500, 96))[:mesh]
    assert_in_delta 100 * 25 * 2 * PI * 450, assert_solid(loop_).volume, 100 * 25 * 2 * PI * 450 * 0.01
  end

  # Whatever stands between the rails comes back exactly.
  def test_profiles_in_place
    a = Curve.interpolate([V3[0, 0, 0], V3[80, 500, 60], V3[-50, 1000, 0], V3[0, 1500, 200]])
    b = Curve.interpolate([V3[400, 0, 0], V3[600, 700, 0], V3[500, 1600, 100]])
    arch = lambda do |s, t, h|
      p = a.at(s)
      q = b.at(t)
      Curve.new(Array.new(9) { |i| p.lerp(q, i / 8.0) + V3[0, h * 0.2 * i * (8 - i) / 16.0, h * i * (8 - i) / 16.0] }, smooth: true)
    end
    profiles = [arch.(0, 0, 100), arch.(0.4, 0.45, 300), arch.(0.75, 0.7, 50), arch.(1, 1, 200)]
    fine = [a, b].map { |c| c.resample(1500) }
    %w[keep scale].each do |h|
      o = sweep(profiles.values_at(2, 0, 3, 1), a, b, position: 'in place', height: h)
      assert_empty @warnings
      pts = o[:surface].rows
      profiles.each { |c| assert_operator pts.map { |r| [r, r.reverse].map { |l| l.zip(c.points).map { |p, q| p.distance(q) }.max }.min }.min, :<, 1e-3 }
      pts.each { |r| assert_operator [r[0], r[-1]].permutation.map { |p, q| fine[0].closest(p)[2] + fine[1].closest(q)[2] }.min, :<, 0.02 }
    end
    m = sweep(gable.transform(Xform.new([V3::X, V3::Z, -V3::Y, V3[0, 400, 0]])), line([0, 0, 0], [0, 1000, 0]), line([100, 0, 0], [100, 1000, 0]), position: 'in place')[:mesh]
    assert_in_delta 4_500_000, assert_solid(m).volume, 1e-2
    assert_raises(CricketError) { sweep(gable, a, b, position: 'in place').then { sweep(gable.transform(Xform.translate(V3[0, 0, 9e4])), a, b, position: 'in place') } }
  end

  def test_rails_in_space
    left = helix(300, 900, 1.5, 90)
    right = helix(500, 900, 1.5, 70)
    ramp = assert_solid(sweep(rect(100, 20), left, right)[:mesh])
    area = (300...500).sum { |r| Math.hypot(1.5 * 2 * PI * (r + 0.5), 900) } # of a true spiral ramp
    assert_in_delta area * 20, ramp.volume, area * 20 * 0.005
    # A plank that tips over by a right angle.
    twisted = assert_solid(sweep(rect(100, 20), line([0, 0, 0], [0, 1000, 0]), line([100, 0, 0], [0, 1000, 100]))[:mesh])
    assert_operator twisted.faces.size, :>, 40
  end

  def test_awkward_rails
    a = line([0, 0, 0], [0, 1000, 0])
    [[line([-100, 0, 0], [100, 1000, 0]), 'cross'], [line([0, 1000, 0], [0, 2000, 0]), 'in line'], [a, 'touch'], [rect, 'one of each']].each do |b, word|
      e = assert_raises(CricketError) { sweep(gable, a, b) }
      assert_match word, e.message
    end
    assert_raises(CricketError) { sweep([gable, line([0, 0], [1, 1])], a, line([100, 0, 0], [100, 9, 0])) }
    assert_raises(CricketError) { sweep(poly([0, 0, 0], [100, 0, 0], [100, 0, 50]), a, line([100, 0, 0], [100, 1000, 0])) }
    # A high profile in a tight upward bend folds, and says so.
    bend = ->(x) { Curve.new(Array.new(25) { |i| t = PI * i / 24; V3[x, 200 * Math.sin(t), 200 - (200 * Math.cos(t))] }, smooth: true) }
    sweep(rect(100, 500), bend.(0), bend.(100))
    assert_match 'folds', @warnings.first
    sweep(rect(100, 50), bend.(0), bend.(100))
    assert_empty @warnings
  end

  def test_random_sweeps_are_solid
    r = Random.new(5)
    25.times do |k|
      n = 3 + r.rand(5)
      path = Array.new(n) { |i| V3[(r.rand - 0.5) * 300, i * 400, (r.rand - 0.5) * 300] }
      a = k.even? ? Curve.interpolate(path) : Curve.new(path)
      other = path.map { |p| p + V3[300 + (r.rand * 300), (r.rand - 0.5) * 100, (r.rand - 0.5) * 100] }
      b = (k % 3).zero? ? Curve.new(other) : Curve.interpolate(other)
      shapes = [gable, star(50, 25), circle(50, 20), ell(20)].sample(1 + r.rand(3), random: r)
      assert_solid sweep(shapes, a, r.rand < 0.5 ? b : b.reverse, height: r.rand < 0.5 ? 'keep' : 'scale')[:mesh], "sweep #{k}"
    end
  end

  # ---- curve network ---------------------------------------------------------------

  def strand(n = 40, closed: false) = Curve.new(Array.new(closed ? n : n + 1) { |i| yield(i / n.to_f) }, closed: closed, smooth: true)
  def net(along, across, **) = node('network_surface', along: along, across: across, **)

  # Every curve is one row or column of the points of the surface, and all of it lies close to the surface in between.
  def assert_through(surface, curves, tol, name = '', from: 0.0, to: 1.0)
    lines = surface.rows + surface.rows.transpose
    curves.each do |c|
      close = c.resample(400)
      best = lines.map { |l| l.first.distance(close.closest(l.first)[1]) < 0.1 ? l.map { |p| close.closest(p)[2] }.max : 9e9 }.min
      assert_operator best, :<, 0.05, "#{name}: a curve is not in the surface"
    end
    fine = surface.resample(surface.spans_u * 2, surface.spans_v * 2)
    hash = {}
    tris = fine.to_mesh.then { |m| m.triangles.map { |t| t.map { |i| m.verts[i] } } }
    size = tris.map { |a, b, c| [a.distance(b), b.distance(c), c.distance(a)].max }.max
    key = ->(p) { [(p.x / size).floor, (p.y / size).floor, (p.z / size).floor] }
    tris.each { |t| (hash[key.(t[0])] ||= []) << t }
    curves.each do |c|
      10.times do |i|
        p = c.at(from + ((to - from) * (i + 0.31) / 10))
        k = key.(p)
        d = [-1, 0, 1].product([-1, 0, 1], [-1, 0, 1]).flat_map { |o| hash[k.zip(o).map(&:sum)] || [] }.map { |t| off(p, *t) }.min
        assert d && d < tol, "#{name}: a curve lies #{d} from the surface"
      end
    end
  end

  # Distance from a point to a triangle.
  def off(p, a, b, c)
    n = (b - a).cross(c - a)
    return [a, b, c].map { |q| q.distance(p) }.min if n.length < 1e-9

    n = n.normalize
    q = p - (n * (p - a).dot(n))
    return (p - q).length if [[a, b], [b, c], [c, a]].all? { |s, t| (t - s).cross(q - s).dot(n) >= -1e-9 }

    [[a, b], [b, c], [c, a]].map { |s, t| d = t - s; f = ((p - s).dot(d) / d.length2).clamp(0.0, 1.0); p.distance(s + (d * f)) }.min
  end

  def test_network_gives_known_shapes_back
    r = Random.new(2)
    mix = ->(list) { list.shuffle(random: r).map { |c| r.rand < 0.5 ? c.reverse : c } }
    saddle = ->(x, y) { V3[x, y, x * y / 1000.0] }
    slope = ->(x, y) { V3[x, y, (0.3 * x) - (0.7 * y) + 5] }
    tube = ->(t, h) { V3[500 * Math.cos(2 * PI * t), 500 * Math.sin(2 * PI * t), h] }
    ball = ->(t, e) { V3[500 * Math.cos(t) * Math.cos(e), 500 * Math.sin(t) * Math.cos(e), 500 * Math.sin(e)] }
    donut = ->(t, e) { k = 500 + (150 * Math.cos(e)); V3[k * Math.cos(t), k * Math.sin(t), 150 * Math.sin(e)] }
    cases = {
      plane: [[0, 210, 700, 1000].map { |y| strand { |t| slope.(t * 1000, y + (90 * Math.sin(t * 5))) } }, [0, 480, 1000].map { |x| strand { |t| slope.(x, (t * 1300) - 100) } },
              ->(p) { p.z - (0.3 * p.x) + (0.7 * p.y) - 5 }, 1e-6],
      saddle: [[0, 300, 700, 1000].map { |y| line(saddle.(0, y).to_a, saddle.(1000, y).to_a) }, [0, 1000].map { |x| line(saddle.(x, 0).to_a, saddle.(x, 1000).to_a) },
               ->(p) { p.z - (p.x * p.y / 1000) }, 1e-6],
      cylinder: [[0, 400, 1000].map { |h| strand(64, closed: true) { |t| tube.(t + (h * 0.0003), h) } }, [0, 0.2, 0.4, 0.7].map { |t| line(tube.(t, 0).to_a, tube.(t, 1000).to_a) },
                 ->(p) { Math.hypot(p.x, p.y) - 500 }, 1e-3],
      sphere: [Array.new(4) { |i| strand { |t| ball.(1.5 * t, -0.6 + (1.4 * i / 3)) } }, Array.new(4) { |i| strand { |t| ball.(0.5 * i, -0.6 + (1.4 * t)) } },
               ->(p) { p.length - 500 }, 0.01],
      belt: [Array.new(4) { |i| strand(48, closed: true) { |t| ball.(2 * PI * t, -0.6 + (1.4 * i / 3)) } }, Array.new(6) { |i| strand { |t| ball.(PI * i / 3, -0.6 + (1.4 * t)) } },
             ->(p) { p.length - 500 }, 0.02],
      torus: [Array.new(6) { |i| strand(48, closed: true) { |t| donut.(2 * PI * t, PI * i / 3) } }, Array.new(8) { |i| strand(48, closed: true) { |t| donut.(PI * i / 4, 2 * PI * t) } },
              ->(p) { Math.hypot(Math.hypot(p.x, p.y) - 500, p.z) - 150 }, 0.01]
    }
    cases.each do |name, (along, across, error, tol)|
      o = net(mix.(along), mix.(across))
      s = o[:surface]
      assert_operator s.rows.flatten.map { |p| error.(p).abs }.max, :<, tol, name.to_s
      assert_operator o[:gap], :<, 0.01, name.to_s
      assert_equal [along[0].closed, across[0].closed], [s.closed_u, s.closed_v], name.to_s
      assert_through s, along.first(2), 1.5, name
      swapped = net(mix.(across), mix.(along))[:surface]
      assert_operator swapped.rows.flatten.map { |p| error.(p).abs }.max, :<, tol, name.to_s
    end
    assert_solid net(mix.(cases[:torus][0]), mix.(cases[:torus][1]))[:surface].to_mesh
  end

  # A free shape with crossings at uneven places.
  def test_network_passes_through_free_curves
    f = ->(x, y) { V3[x, y, (120 * Math.sin(x / 260.0) * Math.cos(y / 210.0)) + (x * y / 4000.0)] }
    along = [0, 160, 500, 640, 1000].map { |y| strand(60) { |t| f.(t * 1200, y + (50 * Math.sin((4 * t) + y))) } }
    across = [0, 350, 600, 1200].map { |x| strand(60) { |t| f.(x.clamp(5, 1195) + (40 * Math.sin(t * 3) * (x % 1200 <=> 0)), (t * 1200) - 100) } }
    o = net(along.values_at(3, 0, 4, 1, 2), across.map(&:reverse))
    assert_match 'stick out', @warnings.last
    assert_operator o[:gap], :<, 0.3
    s = o[:surface]
    assert_through s, along, 1.5
    assert_through s, across, 1.5, from: 0.15, to: 0.85
    assert_equal [5, 4], [o[:points].size, o[:points][0].size]
    fixed = net(along, across, u: 30, v: 12)[:surface]
    assert_in_delta 30, fixed.spans_u, 2
    assert_in_delta 12, fixed.spans_v, 2
  end

  def test_network_with_gaps_and_corners
    along = [0, 1000].map { |y| line([0, y, 0], [500, y, 300], [1000, y, 0]) }
    across = [0, 400, 1000].map { |x| z = [x, 1000 - x].min * 0.6; line([x, 0, z + 4], [x, 1000, z + 4]) }
    o = net(along, across)
    assert_in_delta 4, o[:gap], 0.6
    assert_match 'miss each other', @warnings.first
    assert(o[:surface].rows.all? { |r| r.any? { |p| p.near?(V3[500, p.y, p.z], 1) && p.z > 295 } }, 'the ridge is a row of points')
    refute o[:surface].smooth
    e = assert_raises(CricketError) { net(along, across + [line([1500, 0, 0], [1500, 1000, 0])]) }
    assert_match 'curve 4 across', e.message
    assert_raises(CricketError) { net(along, across[0, 1]) }
    assert_raises(CricketError) { net(along, [across[0], across[0]]) }
    assert_raises(CricketError) { net(along, along) }
    assert_raises(CricketError) { net([along[0], rect], across) }
  end

  # ---- Voronoi in space --------------------------------------------------------------

  def cloud(n, seed = 3, size = 1000) = Random.new(seed).then { |r| Array.new(n) { V3[r.rand * size, r.rand * size, r.rand * size] } }
  def block(s = 1000) = node('box_between', from: [0, 0, 0], to: [s, s, s])
  def foam(points, solid = block, **) = node('voronoi_3d', points: points, solid: solid, **)

  # Does a convex cell hold the point? Positive = how deep.
  def depth(cell, p) = cell.faces.each_index.map { |f| cell.face_normal(f).dot(cell.verts[cell.faces[f][0]] - p) }.min

  def test_cells_fill_a_box
    pts = cloud(120)
    o = foam(pts)
    cells = o[:cells]
    cells.each { |c| assert_solid c }
    assert_in_delta 1e9, cells.sum(&:volume), 1
    # An independent look: any place belongs to the cell of its nearest point.
    cloud(200, 8).each do |q|
      i = pts.each_index.min_by { |k| pts[k].distance(q) }
      assert_operator depth(cells[i], q), :>, -1e-3
    end
    # Every face is on the outside or shared by exactly two cells, which look at it from opposite sides.
    outside = ->(p) { p.to_a.any? { |v| v.abs < 1e-3 || (v - 1000).abs < 1e-3 } }
    walls = Hash.new { |h, k| h[k] = [] }
    cells.each_with_index do |c, i|
      c.faces.each_index do |f|
        next if c.face_area(f) < 1

        mid = Poly.average(c.points_of(c.faces[f]))
        next if outside.(mid)

        walls[walls.keys.find { |k| k.near?(mid, 0.02) } || mid] << [i, f]
      end
    end
    walls.each_value do |list|
      assert_equal 2, list.size
      (a, f), (b, g) = list
      assert_in_delta cells[a].face_area(f), cells[b].face_area(g), 0.5
      assert_operator cells[a].face_normal(f).dot(cells[b].face_normal(g)), :<, -0.9999
    end
    assert_in_delta walls.size, o[:walls].size, o[:walls].size * 0.03 # the smallest walls were left out above
    assert_equal o[:edges].size, o[:edges].map { |c| c.points.map { |p| p.to_a.map { |v| v.round(1) } }.sort }.uniq.size
  end

  def test_a_grid_of_points_gives_cubes
    mids = [125, 375, 625, 875]
    o = foam(mids.product(mids, mids).map { |p| V3[*p] })
    o[:cells].each do |c|
      assert_solid c
      assert_equal [6, 8], [c.faces.size, c.verts.size]
      assert_in_delta 250**3, c.volume, 1e-3
    end
    assert_equal 3 * 5 * 5 * 4, o[:edges].size
    assert_equal 3 * 3 * 4 * 4, o[:walls].size
    # Points of a crystal with a point in the middle of every cube: truncated octahedra.
    line_ = (0..4).map { |i| i * 250 }
    o = foam(line_.product(line_, line_).map { |p| V3[*p] } + mids.product(mids, mids).map { |p| V3[*p] })
    inner = o[:cells].last(64).select { |c| c.bounds.flat_map(&:to_a).all? { |v| v.between?(1, 999) } }
    assert_equal 8, inner.size
    inner.each { |c| assert_equal [14, 24], [c.faces.size, assert_solid(c).verts.size] }
    assert_in_delta 1e9, o[:cells].compact.sum(&:volume), 1
  end

  def test_other_solids
    tall = node('extrude', curve: ell(500), height: 700)
    solids = { ball: node('sphere', centre: [500, 500, 500], radius: 480, sides: 16), hollow: tall,
               ring: node('torus', plane: [500, 500, 500], radius: 350, tube_radius: 120, segments: 24, sides: 10),
               plate: node('perforate', boundary: rect(1000, 1000), holes: [circle(300, 20, [500, 500, 0])], thickness: 250)[:mesh],
               two: node('join_meshes', meshes: [node('box', plane: [150, 150, 0], width: 200), node('box', plane: [700, 700, 0], width: 500, depth: 300)]) }
    solids.each do |name, solid|
      [cloud(40), [125, 375, 625, 875].then { |m| m.product(m, m).map { |p| V3[*p] } }].each do |pts|
        o = foam(pts, solid)
        all = o[:cells].compact + o[:extras]
        all.each { |c| assert_solid c, name.to_s, apart: false }
        assert_in_delta solid.volume, all.sum(&:volume), solid.volume * 1e-4, name.to_s
        assert(@warnings.none? { |w| w.include?('lost') }, name.to_s)
        o[:walls].each { |w| assert w.closed && w.points.size > 2 }
        small = foam(pts, solid, gap: 20)
        parts = small[:cells].compact + small[:extras]
        parts.each { |c| assert_solid c, "#{name} with a gap", apart: false }
        assert_operator parts.sum(&:volume), :<, solid.volume
        assert_equal o[:edges].size, small[:edges].size
      end
    end
  end

  # The slow way for ties finds the same cells as the direct way.
  def test_both_ways_to_cut_a_solid_agree
    pts = cloud(25, 6)
    [node('torus', plane: [500, 500, 500], radius: 350, tube_radius: 120, segments: 16, sides: 8),
     node('extrude', curve: poly([0, 0], [1000, 0], [1000, 400], [400, 400], [400, 1000], [0, 1000]), height: 1000)].each do |solid|
      raw = Voronoi3.open_cells(pts, V3[-10, -10, -10], V3[1010, 1010, 1010])
      quick = Voronoi3.share_out(solid, raw, pts)
      slow = Array.new(pts.size)
      Voronoi3.halve(Voronoi3::Body.new(solid), raw.each_index.to_a, raw, pts, slow)
      quick.zip(slow) { |a, b| assert_in_delta a ? a.volume : 0, b ? b.volume : 0, 200 }
      slow.compact.each { |p| assert p.to_mesh.closed? }
    end
    # Corners and edges of the solid right on the walls of the cells.
    steps = node('extrude', curve: poly([0, 0], [1000, 0], [1000, 500], [500, 500], [500, 1000], [0, 1000]), height: 1000)
    cells = foam([250, 750].product([250, 750], [250, 750]).map { |p| V3[*p] }, steps)[:cells]
    assert_equal [125_000_000] * 6, cells.compact.each { |c| assert_solid c }.map { |c| c.volume.round }
    assert_empty @warnings.grep(/lost/)
  end

  def test_gap_between_cells
    pts = [V3[250, 500, 500], V3[750, 500, 500], V3[500, 5000, 500]]
    o = foam(pts, gap: 30)
    assert_equal [485_000_000, 485_000_000, nil], o[:cells].map { |c| c&.volume&.round }
    assert_match '1 point got no cell', @warnings.first
    o = foam(cloud(60), gap: 25)
    cells = o[:cells].compact
    assert_in_delta 0, cells.map { |c| c.bounds[0].x }.min, 1e-6 # the outside stays
    list = cloud(60)
    apart = o[:cells].each_index.select { |i| o[:cells][i] }.combination(2).map do |i, j|
      n = (list[j] - list[i]).normalize
      o[:cells][j].verts.map { |p| p.dot(n) }.min - o[:cells][i].verts.map { |p| p.dot(n) }.max
    end
    assert_in_delta 25, apart.min, 2e-3
    assert_raises(CricketError) { foam(cloud(60), gap: 900) }
  end

  def test_awkward_points
    pts = [V3[200, 200, 200], V3[200, 200, 200], V3[800, 300, 700], V3[200.0001, 200, 200]]
    o = foam(pts)
    assert_equal [true, false, true, false], o[:cells].map { |c| !c.nil? }
    assert_in_delta 1e9, o[:cells].compact.sum(&:volume), 100
    assert_equal 1, o[:walls].size
    # All in a line, in a plane, far away, or only one.
    [Array.new(20) { |i| V3[i * 50, 500, 500] }, cloud(40).map { |p| V3[p.x, p.y, 0] }, cloud(20) + [V3[1e7, 0, 0], V3[-3e5, 2e6, 9e5]],
     [V3[5e4, 5e4, 5e4]], cloud(30).map { |p| p * 1e-4 }].each do |list|
      cells = foam(list)[:cells].compact
      cells.each { |c| assert_solid c }
      assert_in_delta 1e9, cells.sum(&:volume), 100
    end
    far = V3[2e6, -3e6, 1e5] # a model far from the origin
    cells = foam(cloud(30).map { |p| p + far }, block.transform(Xform.translate(far)))[:cells]
    assert_in_delta 1e9, cells.each { |c| assert_solid c }.sum(&:volume), 100
    free = node('voronoi_3d', points: cloud(30))
    assert_equal 30, free[:cells].compact.size
    assert_equal [], node('voronoi_3d', points: [])[:cells]
    assert_raises(CricketError) { node('voronoi_3d', points: [[0, 0, 0]]) }
    assert_match 'Thicken', assert_raises(CricketError) { foam(pts, wavy) }.message
  end

  def test_five_hundred_cells
    pts = cloud(500)
    t = Process.times.then { |c| c.utime + c.stime }
    cells = foam(pts)[:cells]
    assert_operator Process.times.then { |c| c.utime + c.stime } - t, :<, 5 # about 2 s on a quiet computer
    assert_equal 500, cells.compact.size
    assert_in_delta 1e9, cells.sum(&:volume), 1
  end
end
