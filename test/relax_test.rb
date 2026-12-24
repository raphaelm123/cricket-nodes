# frozen_string_literal: true

require_relative 'solid_helper'

class RelaxTest < Minitest::Test
  include SolidHelper

  def net(n = 12, m = n, w = 4000.0, d = 4000.0)
    Cricket::Surface.new(Array.new(m + 1) { |j| Array.new(n + 1) { |i| V3[w * i / n, d * j / m, 0] } }).to_mesh
  end

  def assert_finite(mesh)
    assert mesh.verts.all?(&:finite?)
    mesh
  end

  # ---- hang, stretch, inflate ----

  def test_a_strip_hangs_like_a_chain
    strip = net(40, 1, 4000.0, 100.0)
    ends = [[0, 0, 0], [0, 100, 0], [4000, 0, 0], [4000, 100, 0]]
    r = node('form_find', mesh: strip, anchors: ends, stretch: 1.2, load: -0.001)
    chain = Cricket::CurveTools.catenary(V3[0, 0, 0], V3[4000, 0, 0], 0, 4800, 400, false)
    r[:mesh].verts.each do |p|
      off = chain.points.each_cons(2).map { |a, b| ab = b - a; t = ((p - a).dot(ab) / ab.length2).clamp(0, 1); q = a + (ab * t); Math.hypot(p.x - q.x, p.z - q.z) }.min
      assert_operator off, :<, 3 # of 1170 mm sag
    end
    long = r[:mesh].edges.sum { |a, b| p, q = r[:mesh].verts.values_at(a, b); (p.y - q.y).abs < 1 && p.y < 50 ? p.distance(q) : 0 }
    assert_in_delta 4800, long, 1
    assert_equal 4, r[:held].size
    assert_operator r[:moves], :<, 0.05
  end

  def test_shell
    r = node('form_find', mesh: net)
    assert_empty @warnings
    z = r[:mesh].verts.map(&:z)
    assert_in_delta 0, z.min, 1e-6
    assert_operator z.max, :>, 1500
    # The same four ways round.
    middle = r[:mesh].verts.map { |p| [((p.x - 2000).abs + (p.y - 2000).abs).round(-1), p.z.round(-1)] }.uniq.size
    assert_operator middle, :<, 13 * 13 / 3
    assert_equal r[:lines].size, r[:forces].size
    assert_in_delta 1, r[:forces].max
    down = node('form_find', mesh: net, load: -1)[:mesh]
    assert_in_delta(-z.max, down.verts.map(&:z).min, 1)
    # A finer net gives nearly the same shape.
    assert_in_delta z.max, node('form_find', mesh: net(24))[:mesh].verts.map(&:z).max, 100
  end

  # Every free point must really be in balance: the forces add up to its weight.
  def test_balance
    m = net(10)
    held = [0, 10, 110, 120].to_h { |i| [i, m.verts[i]] }
    r = Cricket::Relax.form(m, held, stretch: 1.2, load: 1.0, rounds: 400)
    pull = Array.new(m.verts.size, V3::O)
    r[:edges].each_with_index do |(a, b), e|
      d = (r[:verts][b] - r[:verts][a]).normalize * r[:forces][e]
      pull[a] += d
      pull[b] -= d
    end
    inside = m.verts.each_index.select { |i| m.verts[i].x.between?(1, 3999) && m.verts[i].y.between?(1, 3999) }
    lift = inside.map { |i| pull[i].z }
    assert_in_delta lift.min, lift.max, lift.min.abs * 0.01 # the same weight everywhere
    inside.each { |i| assert_operator Math.hypot(pull[i].x, pull[i].y), :<, lift.min.abs * 0.01 }
  end

  def test_sail
    up = [[0, 0, 0], [4000, 0, 1500], [4000, 4000, 0], [0, 4000, 1500]]
    r = node('form_find', mesh: net(16), anchors: up, kind: 'sail')
    up.each { |p| assert(r[:mesh].verts.any? { |q| q.near?(V3[*p], 0.01) }) }
    assert_in_delta 750, r[:mesh].verts.min_by { |p| Math.hypot(p.x - 2000, p.y - 2000) }.z, 5
    slack = node('form_find', mesh: net(16), anchors: up, kind: 'sail', edge: 1)[:mesh].area
    assert_operator r[:mesh].area, :>, slack # strong edges keep it wider
  end

  def test_cushion
    flat = net(16)
    heights = [0.1, 1, 10, 100, 200].map do |k|
      m = assert_finite(node('form_find', mesh: flat, kind: 'cushion', pressure: k)[:mesh])
      assert_in_delta 0, m.verts.map(&:z).min, 1
      m.verts.map(&:z).max
    end
    assert_equal heights.sort, heights
    assert_operator heights.last, :<, 12_000
    assert_operator node('form_find', mesh: flat, kind: 'cushion', pressure: -1)[:mesh].verts.map(&:z).min, :<, -500
    # A closed box needs nothing to hold it, and swells into a pillow in the same place.
    box = node('subdivide', mesh: node('box', width: 1000, depth: 1000, height: 200), levels: 3, scheme: 'flat')
    pillow = node('form_find', mesh: box, kind: 'cushion')[:mesh]
    assert_solid pillow
    assert_operator pillow.volume, :>, box.volume * 1.4
    assert_in_delta 0, pillow.center.distance(box.center), 5
  end

  def test_form_find_takes_anything
    m = net(6)
    r = node('form_find', mesh: m, anchors: m.verts)
    assert_match(/Every point is held/, @warnings.join)
    assert_equal 0, r[:moves]
    two = Cricket::Mesh.join([m, m.transform(Xform.translate(V3[9000, 0, 0]))])
    r = node('form_find', mesh: two, anchors: [[0, 0, 0], [4000, 4000, 0]])
    assert_match(/loose piece/, @warnings.join)
    assert_in_delta 0, r[:mesh].verts.select { |p| p.x > 8000 }.map(&:z).max, 1e-6
    [[[0, 0, 0]], [[1e7, 0, 0], [0, 0, 1e7]], [[0, 0, 0], [0, 0, 0]]].each { |a| assert_finite node('form_find', mesh: m, anchors: a)[:mesh] }
    %w[shell sail cushion].each do |k|
      [[0.05, 1000, 0], [10, -1000, -200], [1, 0, 0], [10, 0, 200]].each do |s, l, p|
        assert_finite node('form_find', mesh: m, kind: k, stretch: s, load: l, pressure: p)[:mesh]
      end
    end
    assert_raises(CricketError) { node('form_find', mesh: Cricket::Mesh.new([], [])) }
    assert_raises(CricketError) { node('form_find', mesh: Cricket::Mesh.new([V3::O] * 3, [[0, 1, 2]])) }
    assert_raises(CricketError) { node('form_find', mesh: Cricket::Mesh.new([V3::O, V3::X, V3[Float::NAN, 0, 0]], [[0, 1, 2]])) }
    assert_match(/open border/, assert_raises(CricketError) { node('form_find', mesh: node('box')) }.message)
    # A round edge has no corners.
    disc = Cricket::Surface.new(Array.new(6) { |j| Array.new(24) { |i| a = Math::PI * i / 12; V3[(100 + (j * 100)) * Math.cos(a), (100 + (j * 100)) * Math.sin(a), 0] } }, closed_u: true)
    node('form_find', mesh: disc)
    assert_match(/no corners/, @warnings.join)
  end

  def test_form_find_is_quick
    m = net(40)
    t = ms { node('form_find', mesh: m) }
    puts "form_find 40 x 40: #{t.round} ms"
    assert_operator t, :<, 12_000 # about 2000 on a quiet computer
  end

  # ---- smallest surface ----

  def rings(half, radius = 1000.0, n = 64, m = 24)
    Cricket::Surface.new(Array.new(m + 1) { |j| Array.new(n) { |i| a = 2 * Math::PI * i / n; V3[radius * Math.cos(a), radius * Math.sin(a), half * ((2.0 * j / m) - 1)] } }, closed_u: true)
  end

  def test_catenoid
    r = node('soap_film', mesh: rings(500.0))
    a = 850.0
    100.times { a = 1000 / Math.cosh(500 / a) }
    r[:mesh].verts.each { |p| assert_in_delta a * Math.cosh(p.z / a), Math.hypot(p.x, p.y), 1 }
    exact = Math::PI * a * a * (Math.sinh(1000 / a) + (1000 / a))
    assert_in_delta exact, r[:area], exact * 1e-3
    node('soap_film', mesh: rings(900.0), rounds: 200)
    refute_empty @warnings # no such film exists
  end

  def test_soap_film_in_a_bent_wire
    wire = poly([0, 0, 0], [1000, 0, 500], [1000, 1000, 0], [0, 1000, 500])
    r = node('soap_film', mesh: wire, detail: 4)
    twisted = node('subdivide', mesh: wire, levels: 4, scheme: 'flat') # straight lines between the sides
    assert_operator r[:area], :<, twisted.triangles.sum { |t| Cricket::Poly.area_vector(twisted.points_of(t)).length }
    assert_in_delta 250, r[:mesh].verts.min_by { |p| Math.hypot(p.x - 500, p.y - 500) }.z, 10
    wire.points.each { |p| assert(r[:mesh].verts.any? { |q| q.near?(p, 0.01) }) }
    flat = node('soap_film', mesh: net(8), fixed: [[2000, 2000, 700]])[:mesh]
    assert_in_delta 700, flat.verts.map(&:z).max, 1e-6
    assert_raises(CricketError) { node('soap_film', mesh: node('box')) }
  end

  # ---- flat panels ----

  def dome(n = 16, high = 900)
    Cricket::Surface.new(Array.new(n + 1) { |j| Array.new(n + 1) { |i| V3[3000.0 * i / n, 3000.0 * j / n, high * Math.sin(Math::PI * i / n) * Math.sin(Math::PI * j / n)] } })
  end

  def test_flatten_panels
    r = node('flatten_panels', mesh: dome)
    assert_empty @warnings
    assert_operator r[:before].max, :>, 3
    assert_operator r[:after].max, :<=, 0.01
    assert_equal 256, r[:panels].size
    assert(r[:panels].all? { |c| Cricket::Poly.flat?(c.points, 0.011) })
    assert_operator r[:moved], :<, 400
    # Allowing some warp moves it less.
    some = node('flatten_panels', mesh: dome, tolerance: 2)
    assert_operator some[:after].max, :<=, 2
    assert_operator some[:moved], :<, r[:moved]
    # What is flat already stays as it is.
    assert_equal 0, node('flatten_panels', mesh: net)[:moved]
    fixed = node('flatten_panels', mesh: dome, fixed: [[0, 0, 0], [3000, 3000, 0]])[:mesh]
    [V3::O, V3[3000, 3000, 0]].each { |p| assert(fixed.verts.any? { |q| q.near?(p, 1e-6) }) }
    kept = node('flatten_panels', mesh: wavy, keep_border: true)[:mesh]
    assert_operator wavy.rows.first.map { |p| kept.verts.map { |q| q.distance(p) }.min }.max, :<, 1e-6
  end

  def test_flatten_polygons
    cells = node('panels', surface: dome, u: 9, v: 9, kind: 'hexagons')[:panels]
    m = node('join_meshes', meshes: cells.map { |c| Cricket::Mesh.new(c.points, [c.points.each_index.to_a]) }, weld: true)
    r = node('flatten_panels', mesh: m)
    assert_operator r[:before].max, :>, 1
    assert_operator r[:after].max, :<=, 0.01
    # A triangle is always flat; nothing to do.
    assert_equal 0, node('flatten_panels', mesh: node('geodesic_sphere'))[:moved]
  end

  # ---- frames ----

  def test_mesh_frame
    box = node('box', width: 300, depth: 300, height: 300)
    r = node('mesh_frame', mesh: box, amount: 60, measure: 'distance')
    assert_equal [24, 32], [r[:mesh].faces.size, r[:mesh].verts.size]
    assert_in_delta 6 * ((300 * 300) - (180 * 180)), r[:mesh].area, 1
    assert(r[:openings].all? { |c| (c.length - 720).abs < 1e-6 })
    [box, node('geodesic_sphere', detail: 2), wavy, tower, ring_surface].each do |g|
      [['share', 0.3], ['share', 5], ['distance', 12], ['distance', 1e6]].each do |k, v|
        m = assert_solid node('mesh_frame', mesh: g, amount: v, measure: k, thickness: 10)[:mesh]
        assert_solid node('subdivide', mesh: m, levels: 1) if v == 0.3
      end
    end
    assert_equal 6, node('mesh_frame', mesh: box, amount: [0.1, 0.2, 0.3, 0.4, 0.5, 0.6])[:openings].size
    assert_raises(CricketError) { node('mesh_frame', mesh: box, amount: [0.1, 0.2]) }
    assert_raises(CricketError) { node('mesh_frame', mesh: box, amount: 0) }
  end

  # ---- growth ----

  def test_repeat_transform
    box = node('box', width: 100, depth: 100, height: 100)
    out = node('repeat_transform', geometry: box, count: 5, move: [0, 0, 100], turn: 10, scale: 0.9)
    assert(out[:geometry].all?(Cricket::Instance))
    assert_equal 1, out[:geometry].map { |g| g.shape.object_id }.uniq.size
    # Each block stands exactly on the one before.
    ends = out[:geometry].map { |g| Cricket::FrameTools.points_of(g).map(&:z).minmax }
    ends.each_cons(2) { |a, b| assert_in_delta a[1], b[0], 1e-9 }
    assert_in_delta 100 * (1 - (0.9**5)) / 0.1, ends.last[1], 1e-9
    p = node('repeat_transform', geometry: V3[100, 0, 0], count: 9, move: [0, 0, 0], turn: 45)[:geometry]
    assert_in_delta 0, p.first.distance(p.last), 1e-9
    assert_equal 5, out[:planes].size
    assert(node('repeat_transform', geometry: circle)[:geometry].all?(Cricket::Curve))
    few = node('repeat_transform', geometry: box, count: 5000, scale: 0.5)[:geometry]
    assert_operator few.size, :<, 20
    assert_match(/too small/, @warnings.join)
    assert_operator node('repeat_transform', geometry: box, count: 5000, scale: 1000)[:geometry].size, :<, 10
    assert_empty node('repeat_transform', geometry: box, count: 0)[:geometry]
  end
end
