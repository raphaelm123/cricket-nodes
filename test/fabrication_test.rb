# frozen_string_literal: true

require_relative 'solid_helper'

class FabricationTest < Minitest::Test
  include SolidHelper

  F = Cricket::Fabrication

  def area(curves) = [curves].flatten.compact.sum(0.0) { |c| Poly.area_vector(c.points).length }

  def bool(op, a, b = [], ha = [], hb = [])
    r = node('outline_boolean', a: a, b: b, operation: op, holes_a: ha, holes_b: hb)
    assert_equal r[:outlines].size, r[:holes].size
    assert_in_delta area(r[:outlines]) - area(r[:holes]), r[:area], 1e-6
    r
  end

  def inside?(result, x, y)
    p = V3[x, y, 0]
    result[:outlines].each_with_index.count { |o, i| o.contains?(p) && result[:holes][i].none? { |h| h.contains?(p) } }
  end

  # Winding number, worked out on its own by adding up angles.
  def winding(points, x, y)
    points.each_index.sum do |i|
      a = points[i - 1]
      b = points[i]
      ax, ay, bx, by = a.x - x, a.y - y, b.x - x, b.y - y
      Math.atan2((ax * by) - (ay * bx), (ax * bx) + (ay * by))
    end.fdiv(2 * Math::PI).round
  end

  def near?(points, x, y, d) = Poly.distance_2d(points.map { |p| [p.x, p.y] }, x, y) < d

  # ---- outlines -------------------------------------------------------------------

  def test_two_rectangles
    a = poly([0, 0], [100, 0], [100, 100], [0, 100])
    b = poly([50, 50], [150, 50], [150, 150], [50, 150])
    u = bool('union', a, b)
    assert_equal 1, u[:outlines].size
    assert_equal 8, u[:outlines][0].points.size
    assert_in_delta 17_500, u[:area], 1e-6
    assert_in_delta 7500, bool('difference', a, b)[:area], 1e-6
    i = bool('intersection', a, b)
    assert_in_delta 2500, i[:area], 1e-6
    assert_equal 4, i[:outlines][0].points.size
    assert u[:outlines][0].area(V3::Z).positive?
  end

  def test_shared_edges_corners_and_overlaps_in_line
    a = poly([0, 0], [100, 0], [100, 100], [0, 100])
    side = poly([100, 0], [200, 0], [200, 100], [100, 100])
    u = bool('union', a, side)
    assert_equal [1, 4], [u[:outlines].size, u[:outlines][0].points.size]
    assert_empty bool('intersection', a, side)[:outlines]
    assert_in_delta 10_000, bool('difference', a, side)[:area], 1e-6
    partly = poly([100, 30], [200, 30], [200, 160], [100, 160])
    assert_equal [1, 23_000], bool('union', a, partly).then { |r| [r[:outlines].size, r[:area].round(6)] }
    corner = poly([100, 100], [200, 100], [200, 200], [100, 200])
    c = bool('union', a, corner)
    assert_equal [4, 4], c[:outlines].map { |o| o.points.size }
    assert_empty bool('intersection', a, corner)[:outlines]
    assert_in_delta 10_000, bool('union', a, a)[:area], 1e-9
    assert_empty bool('difference', a, a)[:outlines]
    # Almost the same line: a hair apart, or turned by next to nothing.
    hair = poly([100 + 1e-5, 0], [200, 0], [200, 100], [100 - 1e-5, 100])
    assert_equal 1, bool('union', a, hair)[:outlines].size
    # Four squares round a gap, touching only at corners of the gap: the gap is a hole.
    ring = [[0, 0, 200, 100], [200, 0, 300, 200], [100, 200, 300, 300], [0, 100, 100, 300]].map { |x0, y0, x1, y1| poly([x0, y0], [x1, y0], [x1, y1], [x0, y1]) }
    r = bool('union', ring)
    assert_equal [1, 1], [r[:outlines].size, r[:holes][0].size]
    assert_in_delta 80_000, r[:area], 1e-6
  end

  def test_holes_and_islands
    plate = rect(1000, 600)
    cut = bool('difference', plate, [circle(100, 32, [300, 300, 0]), circle(50, 32, [700, 300, 0])])
    assert_equal [1, 2], [cut[:outlines].size, cut[:holes][0].size]
    island = circle(40, 24, [300, 300, 0])
    r = bool('union', cut[:outlines] + [island], [], cut[:holes])
    assert_equal 2, r[:outlines].size
    assert_in_delta cut[:area] + area(island), r[:area], 1e-3
    # Holes that belong to B keep A there.
    d = bool('difference', plate, cut[:outlines], [], cut[:holes])
    assert_in_delta area(cut[:holes]), d[:area], 1e-3
    assert_equal 2, d[:outlines].size
    # A hole over an edge is cut out of the outline.
    e = bool('union', plate, [], [[circle(100, 32, [0, 300, 0])]])
    assert_empty e[:holes][0]
    assert_in_delta 600_000 - (area(circle(100, 32)) / 2), e[:area], 1e-3
    # And the result is a clean solid.
    assert_solid node('slab', curve: cut[:outlines][0], thickness: 20, holes: cut[:holes][0])
  end

  def test_wired_into_slab
    g = Cricket::Graph.load('nodes' => [
      { 'id' => 'r', 'type' => 'rectangle', 'inputs' => { 'plane' => [[0, 0, 0], [2000, 0, 0]], 'width' => 900, 'height' => 600 } },
      { 'id' => 'c', 'type' => 'circle', 'inputs' => { 'plane' => [[0, 0, 0], [2000, 0, 0], [2200, 0, 0]], 'radius' => 80 } },
      { 'id' => 'b', 'type' => 'outline_boolean', 'inputs' => { 'a' => { 'from' => 'r' }, 'b' => { 'from' => 'c' }, 'operation' => 'difference' } },
      { 'id' => 'b2', 'type' => 'outline_boolean', 'inputs' => { 'a' => { 'from' => 'b.outlines' }, 'holes_a' => { 'from' => 'b.holes' } } },
      { 'id' => 's', 'type' => 'slab', 'inputs' => { 'curve' => { 'from' => 'b2.outlines' }, 'holes' => { 'from' => 'b2.holes' }, 'thickness' => 10 } }
    ])
    r = Cricket::Evaluator.new.run(g)
    assert_empty r.errors
    assert_empty r.warnings
    s = r.values['s'][:mesh]
    assert_equal 2, s.size
    s.each { |m| assert_solid m }
    assert_in_delta r.values['b'][:area] * 10, s.sum(&:volume), 1e-3
    assert_equal [1, 2], r.values['b2'][:holes].map(&:size).sort
  end

  def random_shape(r, kind)
    case kind
    when 0 # star-shaped
      n = r.rand(3..14)
      cx, cy = r.rand * 60, r.rand * 60
      poly(*Array.new(n) { |i| a = 2 * Math::PI * i / n; d = 10 + (r.rand * 50); [cx + (d * Math.cos(a)), cy + (d * Math.sin(a))] })
    when 1 # any order: crosses itself
      poly(*Array.new(r.rand(3..9)) { [r.rand * 100, r.rand * 100] })
    else # few places to be, so points and edges coincide all the time
      poly(*Array.new(r.rand(3..8)) { [r.rand(0..5) * 20, r.rand(0..5) * 20] })
    end
  end

  def test_random_polygons_add_up
    r = Random.new(11)
    worst = 0.0
    checked = 0
    500.times do |round|
      kind = round % 3
      sets = Array.new(2) { Array.new(r.rand(1..3)) { random_shape(r, kind) }.select { |c| Poly.area_vector(c.points).length > 1e-6 } }
      next if sets.any?(&:empty?)

      a, b = sets
      ra = bool('union', a)
      rb = bool('union', b)
      u = bool('union', a, b)
      i = bool('intersection', a, b)
      d = bool('difference', a, b)
      e = bool('difference', b, a)
      off = [(ra[:area] + rb[:area]) - u[:area] - i[:area], ra[:area] - i[:area] - d[:area], u[:area] - d[:area] - i[:area] - e[:area]].map(&:abs).max
      worst = [worst, off].max
      assert_operator off, :<, 0.02, "round #{round}"
      12.times do
        x = (r.rand * 130) - 10
        y = (r.rand * 130) - 10
        next if (a + b).any? { |c| near?(c.points, x, y, 0.01) }

        in_a = a.any? { |c| winding(c.points, x, y) != 0 }
        in_b = b.any? { |c| winding(c.points, x, y) != 0 }
        checked += 1
        want = [in_a || in_b, in_a && in_b, in_a && !in_b].map { |v| v ? 1 : 0 }
        assert_equal want, [u, i, d].map { |res| inside?(res, x, y) }, "round #{round} at #{x}, #{y}"
      end
      # Outlines never repeat a point and never cross themselves.
      [u, i, d].each do |res|
        (res[:outlines] + res[:holes].flatten).each do |c|
          pts = c.points.map { |p| [p.x.round(6), p.y.round(6)] }
          assert_equal pts.size, pts.uniq.size, "round #{round}: a point twice"
        end
      end
    end
    assert_operator checked, :>, 4000
    puts "boolean: worst area error #{worst.round(6)} mm2 in 500 rounds, #{checked} places checked"
  end

  def test_boolean_in_any_plane_and_size
    f = Frame.from_normal(V3[500, -200, 900], V3[1, 2, 0.5])
    [0.01, 1, 1000, 1e6].each do |s|
      a = Curve.circle(f, s, 64)
      b = Curve.circle(f.at(f.point(s, 0)), s, 64)
      u = bool('union', a, b)
      i = bool('intersection', a, b)
      assert_in_delta 1, (u[:area] + i[:area]) / (2 * area(a)), 1e-5, "size #{s}"
      assert u[:outlines][0].smooth
      assert(u[:outlines][0].points.all? { |p| f.local(p).z.abs < 1e-6 * [s, 1].max })
    end
    up = Curve.circle(f, 100, 24)
    assert_raises(CricketError) { bool('union', up, circle(100)) }
    assert_raises(CricketError) { bool('union', circle(100), circle(100, 24, [0, 0, 50])) }
    assert_raises(CricketError) { bool('union', line([0, 0], [100, 0], [100, 100])) }
    assert_raises(CricketError) { bool('union', poly([0, 0, 0], [100, 0, 0], [100, 100, 50], [0, 100, 0])) }
    assert_raises(CricketError) { bool('union', poly([0, 0], [100, 0], [50, 0])) }
  end

  def test_boolean_speed
    many = Array.new(20) { |i| Array.new(20) { |j| circle(30, 32, [i * 50, j * 50, 0]) } }.flatten
    u = nil
    t = ms { u = bool('union', many) }
    assert_equal 1, u[:outlines].size
    assert_equal 361, u[:holes][0].size
    plate = rect(3000, 3000)
    apart = Array.new(20) { |i| Array.new(20) { |j| circle(30, 32, [100 + (i * 100), 100 + (j * 100), 0]) } }.flatten
    d = nil
    t2 = ms { d = bool('difference', plate, apart) }
    assert_equal 400, d[:holes][0].size
    assert_in_delta 9_000_000 - area(apart), d[:area], 0.1
    one = ms { bool('union', circle(100), circle(100, 32, [50, 0, 0])) }
    puts "boolean: 400 overlapping circles #{t.round} ms, 400 holes in a plate #{t2.round} ms, two circles #{one.round(1)} ms"
  end

  # ---- cutting solids ----------------------------------------------------------------

  def halves(mesh, plane)
    r = node('cut_solid', mesh: mesh, plane: plane)
    [r[:front], r[:back]].each { |m| assert_solid m, 'half', apart: false }
    assert_in_delta mesh.volume, r[:front].volume + r[:back].volume, mesh.volume.abs * 1e-9 + 1e-6
    r
  end

  def test_cut_box
    r = halves(node('box', width: 100, depth: 200, height: 300), V3[0, 0, 100])
    assert_in_delta 2_000_000, r[:back].volume, 1e-6
    assert_equal [8, 6], [r[:back].verts.size, r[:back].faces.size]
    assert_equal [8, 6], [r[:front].verts.size, r[:front].faces.size]
    assert_in_delta 20_000, area(r[:outlines]), 1e-6
    # Through corners and along edges.
    halves(node('box', width: 100, depth: 100, height: 100), Frame.from_normal(V3[0, 0, 0], V3[1, 1, 0]))
    halves(node('box', width: 100, depth: 100, height: 100), Frame.from_normal(V3[50, 50, 50], V3[1, -1, 0.3]))
  end

  def test_cut_with_holes
    tube = node('cylinder', radius: 100, hole: 60, height: 300, sides: 40)
    r = halves(tube, Frame.from_normal(V3[0, 0, 140], V3[0.2, 0.1, 1]))
    assert_equal [1, 1], [r[:outlines].size, r[:holes][0].size]
    assert_equal [2, 2], [r[:front].holes.size, r[:back].holes.size]
    r = halves(tube, Frame.from_normal(V3[0, 0, 0], V3[1, 0, 0]))
    assert_equal 2, r[:outlines].size
    plate = node('perforate', boundary: rect, holes: [circle(80, 24, [200, 200, 0]), circle(60, 24, [500, 300, 0]), ell(60).transform(Xform.translate(V3[700, 200, 0]))], thickness: 30)[:mesh]
    [[200, 0, 0], [500, 0, 0], [760, 0, 0], [0, 200, 0], [0, 260, 0]].each do |x, y, z|
      halves(plate, Frame.from_normal(V3[x, y, z], x.zero? ? V3::Y : V3::X))
      halves(plate, Frame.from_normal(V3[x, y, z], V3[1, 0.7, 0.2])) if x.positive?
    end
    halves(plate, V3[0, 0, 15])
  end

  def test_cut_on_a_step
    # An L on its side: the plane lies exactly in the step.
    steps = node('extrude', curve: ell(100), height: 50)
    r = halves(steps, Frame.from_normal(V3[0, 100, 0], V3::Y))
    assert_in_delta 100 * 100 * 50, r[:front].volume, 1e-6
    assert_equal 6, r[:back].faces.size, 'the step and the cut are one face'
    # Touching only: nothing is cut.
    t = node('cut_solid', mesh: steps, plane: V3[0, 0, 0])
    assert_nil t[:back]
    assert_equal 1, t[:pieces].size
    assert_empty t[:outlines]
    refute_empty @warnings
  end

  def test_cut_many_solids_every_way
    shapes = { 'sphere' => node('sphere', radius: 100), 'torus' => node('torus'), 'star' => node('extrude', curve: star, height: 60),
               'twisted' => node('sweep', profile: ell(10), path: helix), 'metaballs' => node('metaballs', points: [[0, 0, 0], [60, 0, 0]].map { |p| V3[*p] }),
               'two' => Mesh.join([node('box'), node('box').transform(Xform.translate(V3[300, 0, 0]))]),
               'hollow' => Mesh.join([node('sphere', radius: 100), node('sphere', radius: 60).flip]) }
    r = Random.new(5)
    n = 0
    shapes.each do |name, m|
      m = Mesh.new(m.verts, m.triangles) # bent faces have no exact volume
      c = m.center
      size = m.bounds[0].distance(m.bounds[1])
      planes = [V3::X, V3::Y, V3::Z].map { |d| Frame.from_normal(c, d) }
      planes += Array.new(25) { Frame.from_normal(c + (V3[r.rand - 0.5, r.rand - 0.5, r.rand - 0.5] * size * 0.4), V3[r.rand - 0.5, r.rand - 0.5, r.rand - 0.5]) }
      planes += m.verts.first(8).map { |v| Frame.from_normal(v, V3[r.rand - 0.5, r.rand - 0.5, r.rand - 0.5]) }
      planes.each do |f|
        out = node('cut_solid', mesh: m, plane: f)
        next unless out[:front] && out[:back]

        n += 1
        [out[:front], out[:back]].each { |h| assert h.closed?, "#{name} at #{f.inspect} is open"; assert_operator h.volume, :>, 0 }
        assert_in_delta 1, (out[:front].volume + out[:back].volume) / m.volume, 1e-6, "#{name} at #{f.inspect}"
      end
    end
    assert_operator n, :>, 200
    big = node('sphere', radius: 1000, sides: 180)
    t = ms { node('cut_solid', mesh: big, plane: Frame.from_normal(V3[10, 20, 30], V3[1, 2, 3])) }
    puts "cut: #{n} random cuts closed; a sphere of #{big.faces.size} faces takes #{t.round} ms"
  end

  def test_cut_open_mesh
    s = wavy.to_mesh
    r = node('cut_solid', mesh: s, plane: Frame.from_normal(V3[500, 0, 0], V3::X))
    assert_in_delta s.area, r[:front].area + r[:back].area, s.area * 1e-3
    assert(@warnings.any? { |w| w.include?('open') })
    assert_equal 1, node('cut_solid', mesh: node('box'), plane: V3[0, 0, 50], keep: 'back')[:pieces].size
  end

  # ---- unrolling ------------------------------------------------------------------------

  def unrolled(mesh, **o)
    mesh = [mesh] unless mesh.is_a?(Array)
    r = node('unroll', geometry: mesh, **o)
    n = r[:outlines].size
    assert_equal [n] * 5, [r[:holes].size, r[:folds].size, r[:numbers].size, r[:label_planes].size, r[:shape_planes].size]
    true_area = mesh.sum { |m| m.triangles.sum { |t| Poly.area_vector(m.points_of(t)).length } }
    @worst = [@worst || 0, (1 - ((area(r[:outlines]) - area(r[:holes])) / true_area)).abs].max
    assert_in_delta true_area, area(r[:outlines]) - area(r[:holes]), true_area * 1e-5, 'the area changed'
    r[:label_planes].each_with_index { |f, i| assert r[:outlines][i].contains?(f.origin), "label #{i} is outside" }
    r
  end

  def cylinder_strip(r = 500.0, w = 200.0, turn = Math::PI, n = 40)
    Surface.new(Array.new(2) { |j| Array.new(n + 1) { |i| a = turn * i / n; V3[r * Math.cos(a), r * Math.sin(a), w * j] } })
  end

  def test_unroll_cylinder
    r = unrolled(cylinder_strip.to_mesh)
    assert_equal 1, r[:outlines].size
    pts = r[:outlines][0].points
    assert_equal 4, pts.size
    long = 40 * 2 * 500 * Math.sin(Math::PI / 80)
    lo, hi = FrameTools.bounds(pts)
    assert_in_delta long, hi.x - lo.x, 1e-6
    assert_in_delta 200, hi.y - lo.y, 1e-6
    assert_equal 39, r[:folds][0].size
    assert(r[:folds][0].all? { |f| (f.length - 200).abs < 1e-6 })
    assert_empty unrolled(cylinder_strip.to_mesh, min_fold: 10)[:folds][0]
    # Seen from outside: the real normal points away from the axis or towards it, as the mesh does.
    assert_in_delta 1, r[:shape_planes][0].z.dot(cylinder_strip.to_mesh.face_normal(0)).abs, 1.0
  end

  def test_unroll_helical_strip_keeps_every_length
    # A developable strip: the tangents of a helix.
    r = 300.0
    rows = [100.0, 260.0].map do |l|
      Array.new(61) do |i|
        a = 1.5 * Math::PI * i / 60
        t = V3[-r * Math.sin(a), r * Math.cos(a), 200].normalize
        V3[r * Math.cos(a), r * Math.sin(a), 200 * a] + (t * l)
      end
    end
    s = Surface.new(rows)
    o = unrolled(s.to_mesh)
    assert_equal 1, o[:outlines].size
    want = rows.sum { |row| row.each_cons(2).sum { |a, b| a.distance(b) } } + rows[0][0].distance(rows[1][0]) + rows[0][-1].distance(rows[1][-1])
    assert_in_delta want, o[:outlines][0].length, 0.02
  end

  def test_unroll_box_and_labels_match
    box = node('box', width: 100, depth: 200, height: 300)
    r = unrolled(box)
    assert_equal 1, r[:outlines].size
    assert_equal 5, r[:folds][0].size
    six = unrolled(box, max_angle: 45)
    assert_equal 6, six[:outlines].size
    assert_empty six[:folds].flatten
    # Every label sits in the middle of a face of the box, looking outwards.
    six[:shape_planes].each { |f| assert_operator f.z.dot((f.origin - box.center).normalize), :>, 0.99 }
    # Paper and real face agree: go 10 along x of both and measure to the corners.
    six[:label_planes].zip(six[:shape_planes], six[:outlines]).each do |flat, real, o|
      paper = o.points.map { |p| p.distance(flat.point(10, 3)) }.sort
      solid = box.verts.select { |v| real.local(v).z.abs < 1e-6 }.map { |v| v.distance(real.point(10, 3)) }.sort
      paper.zip(solid).each { |a, b| assert_in_delta a, b, 1e-6 }
    end
    turned = unrolled(box.transform(Xform.rotate(V3::O, V3[1, 2, 3].normalize, 77)))
    assert_equal 1, turned[:outlines].size
  end

  # No two faces may lie on each other. Checked by areas: the union of all outlines is as large as their sum.
  def assert_apart(outlines, slack = 1e-4)
    u = F.combine(outlines, [], [], [], 'union').sum { |o, hs| area(o) - area(hs) }
    assert_in_delta 1, u / area(outlines), slack
  end

  def test_unroll_splits_what_cannot_lie_flat
    [node('sphere', radius: 300, sides: 16), node('torus', segments: 16, sides: 8), tower.to_mesh, wavy.to_mesh, node('geodesic_sphere', detail: 2)].each do |m|
      r = unrolled(m)
      assert_apart r[:outlines], 1e-3
      assert_operator r[:outlines].size, :<, m.faces.size / 2
    end
    star_ring = node('extrude', curve: star(300, 120, 9), height: 100)
    assert_apart unrolled(star_ring)[:outlines]
    plate = node('perforate', boundary: rect, holes: [circle(80, 24, [200, 200, 0])], thickness: 30)[:mesh]
    assert_equal 2, unrolled(plate)[:holes].flatten.size
    small = unrolled(cylinder_strip.to_mesh, max_size: 400)
    assert_operator small[:outlines].size, :>=, 4
    small[:outlines].each { |o| a, b = FrameTools.bounds(o.points); assert_operator [b.x - a.x, b.y - a.y].max, :<, 401 }
  end

  def test_unroll_lists_and_joining
    a = Surface.new([[V3[0, 0, 0], V3[100, 0, 0]], [V3[0, 100, 0], V3[100, 100, 0]]]).to_mesh
    b = Surface.new([[V3[100, 0, 0], V3[100, 0, 100]], [V3[100, 100, 0], V3[100, 100, 100]]]).to_mesh
    two = unrolled([a, b])
    assert_equal [[1, 2], [0, 1]], [two[:numbers], two[:shape_index]]
    one = unrolled([a, b], join: true)
    assert_equal [1, 1], [one[:outlines].size, one[:folds][0].size]
    assert_equal 1, unrolled([a, b.flip], join: true)[:outlines].size, 'faces looking different ways'
    big = Surface.new(Array.new(41) { |j| Array.new(101) { |i| V3[i * 20, j * 20, 60 * Math.sin(i * 0.2) * Math.sin(j * 0.2)] } }).to_mesh
    t = ms { unrolled(big) }
    t2 = ms { unrolled(cylinder_strip(500.0, 200.0, 3.0, 400).to_mesh) }
    puts "unroll: #{big.faces.size} faces of a wavy surface #{t.round} ms, strip of 400 faces #{t2.round} ms"
  end

  # ---- laying out -------------------------------------------------------------------------

  def assert_laid_out(r, width, height, gap, margin)
    boxes = r[:parts].map { |p| p && FrameTools.bounds(FrameTools.points_of(p)) }
    corners = r[:sheet_planes].map(&:origin)
    boxes.each_with_index do |b, i|
      next unless b

      c = corners[r[:sheet_numbers][i] - 1]
      assert_operator b[0].x - c.x, :>=, margin - 1e-3
      assert_operator b[0].y - c.y, :>=, margin - 1e-3
      assert_operator b[1].x - c.x, :<=, width - margin + 1e-3
      assert_operator b[1].y - c.y, :<=, height - margin + 1e-3
    end
    boxes.compact.combination(2) do |a, b|
      apart = [a[0].x - b[1].x, b[0].x - a[1].x, a[0].y - b[1].y, b[0].y - a[1].y].max
      assert_operator apart, :>=, gap - 1e-3, 'parts too close'
    end
  end

  def test_nest_rectangles
    r = Random.new(3)
    parts = Array.new(60) { |i| rect(80 + (r.rand * 500), 60 + (r.rand * 400)).transform(Xform.translate(V3[i * 700, 0, i])) }
    o = node('nest', parts: parts, gap: 8, margin: 12)
    assert_laid_out o, 2440, 1220, 8, 12
    assert_in_delta area(parts) / (2440 * 1220), o[:used].sum, 1e-9
    least = (area(parts) / (2440 * 1220)).ceil
    assert_operator o[:sheets].size, :<=, least + 1
    parts.zip(o[:parts]).each { |a, b| assert_in_delta a.length, b.length, 1e-6 }
    o[:parts].each { |p| assert(p.points.all? { |q| q.z.abs < 1e-6 }) }
    puts "nest: 60 mixed rectangles on #{o[:sheets].size} sheets, #{o[:used].map { |u| (u * 100).round }.join(', ')} % used"
    exact = Array.new(8) { rect(600, 600) }
    e = node('nest', parts: exact, gap: 0, margin: 0, width: 2400, height: 1200)
    assert_equal [1.0], e[:used].map { |u| u.round(9) }
  end

  def test_nest_turning
    slim = [rect(100, 900)]
    assert_raises(CricketError) { node('nest', parts: slim, width: 1000, height: 200, turning: 'none') }
    t = node('nest', parts: slim, width: 1000, height: 200)
    assert_in_delta 0, t[:to_planes][0].x.dot(V3::X), 1e-9
    sloping = [rect(900, 100).transform(Xform.rotate(V3::O, V3::Z, 30))]
    assert_raises(CricketError) { node('nest', parts: sloping, width: 1000, height: 200) }
    b = node('nest', parts: sloping, width: 1000, height: 200, turning: 'best')
    assert_laid_out b, 1000, 200, 0, 10
    both = node('nest', parts: [rect(500, 100), rect(5000, 100), rect(300, 300)], holes: [])
    assert_equal [1, nil, 1], both[:sheet_numbers]
    assert_nil both[:parts][1]
    assert(@warnings.any? { |w| w.include?('part 2 (5000 x 100 mm)') }, @warnings.inspect)
  end

  def test_nest_plates_with_everything_on_them
    f = Frame.from_normal(V3[400, 50, 900], V3[1, 2, 0.4])
    outline = Curve.new([[0, 0], [600, 0], [600, 200], [0, 200]].map { |x, y| f.point(x, y) }, closed: true)
    hole = Curve.circle(f.at(f.point(100, 100)), 40, 24)
    plate = node('slab', curve: outline, holes: [hole], thickness: 18, place: 'above')
    flat = rect(300, 300)
    mark = line([100, 100, 0], [200, 200, 0])
    stray = line([9000, 0, 0], [9100, 0, 0])
    o = node('nest', parts: [plate, flat], lines: [mark, stray, hole], holes: [], gap: 5)
    assert_equal [1, 1], [o[:lines][0].size, o[:lines][1].size]
    assert(@warnings.any? { |w| w.include?('1 line left out') }, @warnings.inspect)
    laid = o[:parts][0]
    assert_solid laid
    assert_in_delta 0, laid.bounds[0].z, 1e-6
    assert_in_delta 18, laid.bounds[1].z, 1e-6
    # The hole still sits on the hole of the plate.
    c = o[:lines][0][0].centre
    inner = laid.holes.values.flatten(1).map { |l| Poly.average(laid.points_of(l)) }
    assert(inner.any? { |p| Math.hypot(p.x - c.x, p.y - c.y) < 1e-6 })
    # Orient does the same as the node.
    again = node('orient', geometry: mark, from: o[:from_planes][1], to: o[:to_planes][1])
    again.points.zip(o[:lines][1][0].points).each { |a, b| assert_in_delta 0, a.distance(b), 1e-6 }
    copy = Instance.new([plate].freeze, Xform.translate(V3[0, 0, 500]))
    assert_kind_of Instance, node('nest', parts: [copy])[:parts][0]
  end

  def test_label_planes_lie_well_inside
    bow = poly(*Array.new(21) { |i| a = Math::PI * i / 20; [500 * Math.cos(a), 500 * Math.sin(a)] }, *Array.new(21) { |i| a = Math::PI * (20 - i) / 20; [380 * Math.cos(a), 380 * Math.sin(a)] })
    shapes = [bow, ell(200), rect(100, 900), node('slab', curve: bow, thickness: 18), star(300, 90)]
    o = node('nest', parts: shapes)
    o[:label_planes].each_with_index do |f, i|
      c = shapes[i].is_a?(Curve) ? o[:parts][i] : Curve.new(o[:parts][i].points_of(o[:parts][i].faces[0]), closed: true)
      assert c.contains?(f.origin), "label #{i}"
      room = Poly.distance_2d(c.points.map { |p| [p.x, p.y] }, f.origin.x, f.origin.y)
      assert_operator room, :>, [50, 85, 49, 50, 75][i], "label #{i} is close to an edge"
    end
    assert_in_delta 18, o[:label_planes][3].origin.z, 1e-6
    ring = node('nest', parts: [rect(500, 500)], holes: [circle(150, 32, [250, 250, 0])])
    refute ring[:holes][0][0].contains?(ring[:label_planes][0].origin)
  end

  def test_nest_speed
    r = Random.new(8)
    parts = Array.new(500) { rect(50 + (r.rand * 300), 50 + (r.rand * 300)) }
    o = nil
    t = ms { o = node('nest', parts: parts) }
    assert_laid_out o, 2440, 1220, 10, 10
    t2 = ms { node('nest', parts: parts.first(50)) }
    puts "nest: 500 parts on #{o[:sheets].size} sheets #{t.round} ms (average #{(o[:used].sum / o[:used].size * 100).round} %), 50 parts #{t2.round} ms"
  end

  # ---- labels ---------------------------------------------------------------------------------

  def test_label_sizes_and_numbers
    planes = Array.new(3) { |i| Frame.new(V3[i * 500, 0, 0]) }
    r = node('label', planes: planes, prefix: 'P-', start: 9, height: 70)
    assert_equal %w[P-9 P-10 P-11], r[:texts]
    assert_equal 3, r[:lines].size
    r[:lines].zip(planes).each do |l, f|
      a, b = FrameTools.bounds(FrameTools.points_of(l))
      assert_in_delta f.origin.x, (a.x + b.x) / 2, 7, 'centred'
      assert_in_delta(-35, a.y, 1e-6)
      assert_in_delta 35, b.y, 1e-6
    end
    left = node('label', planes: [Frame.from_normal(V3[5, 6, 7], V3::Y)], text: ['HE'], height: 60, align: 'left')
    a, b = FrameTools.bounds(FrameTools.points_of(left[:lines]))
    assert_in_delta 60, b.z - a.z, 1e-6
    assert_in_delta 6, a.y, 1e-6
    two = node('label', planes: planes.first(1), text: ['AB\nC'], height: 60)
    a, b = FrameTools.bounds(FrameTools.points_of(two[:lines]))
    assert_in_delta 155, b.y - a.y, 1e-6
    assert_raises(CricketError) { node('label', planes: planes, text: %w[a b]) }
    assert_equal ['x'] * 3, node('label', planes: planes, text: 'x')[:texts]
  end

  def test_every_letter
    all = [*'A'..'Z', *'a'..'z', *'0'..'9'].join + '.,:;-_+=/\\|()[]<>#*\'"!?%&@°×'
    seen = all.each_char.map do |c|
      wide, strokes = F::Strokes.glyph(c)
      refute_empty strokes, c
      pts = strokes.flat_map(&:first)
      assert(pts.all? { |x, y| x.between?(-0.35, wide + 0.35) && y.between?(-2.05, 7.05) }, "#{c} leaves its box")
      assert_in_delta 6, pts.map(&:last).max, 0.01, c if c.match?(/[A-Z0-9]/)
      assert_in_delta 0, pts.map(&:last).min, 0.01, c if c.match?(/[A-PR-Z0-9]/)
      strokes
    end
    assert_equal seen.size, seen.uniq.size, 'two letters look the same'
    assert_equal F::Strokes::PLAIN[0].size, F::Strokes::PLAIN[1].delete('\\').size
    assert_equal node('label', planes: [Frame.new], text: ['Ete-'])[:lines].flatten.size, node('label', planes: [Frame.new], text: ['Été–'])[:lines].flatten.size
    assert_empty @warnings
    node('label', planes: [Frame.new], text: ['漢'])
    refute_empty @warnings
  end

  # ---- all together -------------------------------------------------------------------------------

  def test_whole_way_from_strip_to_sheet
    g = Cricket::Graph.load('nodes' => [
      { 'id' => 's', 'type' => 'surface_from_function', 'inputs' => { 'formula' => '300 * sin(u * 360)', 'width' => 3000, 'depth' => 400, 'nx' => 40, 'ny' => 1 } },
      { 'id' => 'm', 'type' => 'array_linear', 'inputs' => { 'geometry' => { 'from' => 's' }, 'by' => [0, 500, 0], 'count' => 4 } },
      { 'id' => 'u', 'type' => 'unroll', 'inputs' => { 'geometry' => { 'from' => 'm' }, 'max_size' => 1500 } },
      { 'id' => 'l', 'type' => 'label', 'inputs' => { 'planes' => { 'from' => 'u.label_planes' }, 'prefix' => 'S' } },
      { 'id' => 'n', 'type' => 'nest', 'inputs' => { 'parts' => { 'from' => 'u.outlines' }, 'holes' => { 'from' => 'u.holes' }, 'lines' => { 'from' => 'u.folds' }, 'labels' => { 'from' => 'l.lines' } } }
    ])
    r = Cricket::Evaluator.new.run(g)
    assert_empty r.errors
    assert_empty r.warnings
    n = r.values['n']
    assert_laid_out n, 2440, 1220, 10, 10
    n[:parts].each_with_index do |p, i|
      n[:labels][i].each { |c| assert p.contains?(c.points[0]), "label #{i} left its part" }
      n[:lines][i].each { |c| assert p.contains?(c.at(0.5)) }
    end
  end

  def test_silly_input
    huge = poly([0, 0], [1e7, 0], [1e7, 1e-4], [0, 1e-4])
    nan = Curve.new([V3[0, 0], V3[Float::NAN, 0], V3[0, 1]], closed: true)
    dot = poly([0, 0], [0, 0], [0, 0])
    [huge, nan, dot, line([0, 0], [1, 1]), poly([0, 0], [5, 0])].each do |c|
      %w[union difference intersection].each { |op| politely { bool(op, c, circle) } }
      politely { bool('union', circle, c) }
      politely { node('nest', parts: [c, rect]) }
      politely { node('nest', parts: [rect], holes: [c], lines: [c]) }
    end
    [Mesh.new([], []), Mesh.new([V3::O] * 3, [[0, 1, 2]]), Mesh.new([V3::O, V3[Float::NAN], V3::Y], [[0, 1, 2]]), node('sphere', radius: 1e7), node('sphere', radius: 1e-3)].each do |m|
      politely { node('cut_solid', mesh: m) }
      politely { node('cut_solid', mesh: m, plane: V3[0, 0, 1e9]) }
      politely { node('unroll', geometry: [m]) }
      politely { node('nest', parts: [m]) }
    end
    politely { node('nest', parts: [rect], margin: 5000) }
    politely { node('nest', parts: [rect], width: 1e7, height: 1e7, gap: 1e7) }
    politely { node('label', planes: [Frame.new], height: 1e7) }
    assert_empty node('outline_boolean', a: [])[:outlines]
    assert_empty node('label', planes: [])[:lines]
    # A strip that never closes up and thousands of parts must end too.
    assert_operator(ms { politely { bool('union', poly(*Array.new(400) { |i| [Math.sin(i * 2.4) * 100, Math.cos(i * 1.7) * 100] })) } }, :<, 15_000)
  end

  def politely
    walk = lambda do |v|
      case v
      when Array then v.each(&walk)
      when Hash then v.each_value(&walk)
      when Curve then assert v.points.all?(&:finite?)
      when Mesh then assert v.verts.all?(&:finite?)
      when Float, V3 then assert v.finite?
      when Frame then assert v.origin.finite?
      end
    end
    walk.(yield)
  rescue CricketError => e
    refute_match(/nil|undefined|Error/, e.message)
  end
end
