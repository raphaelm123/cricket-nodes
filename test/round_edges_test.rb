# frozen_string_literal: true

require_relative 'solid_helper'

class RoundEdgesTest < Minitest::Test
  include SolidHelper

  def box(a = 300, b = 200, c = 100) = Solids.box(Frame.new, 0, a, 0, b, 0, c)
  def prism(curve, height = 80) = node('extrude', curve: curve, height: height)
  def round(mesh, radius, **more) = node('round_edges', mesh: mesh, radius: radius, **more)

  # Rounds, and checks the result as strictly as can be.
  def solid(mesh, radius, name = 'solid', apart: true, **more)
    out = round(mesh, radius, **more)
    assert_solid out[:mesh], name, apart: apart
    assert_equal 0, crossings(out[:mesh]), "#{name}: runs through itself"
    out[:mesh]
  end

  def u_shape = poly([0, 0], [300, 0], [300, 200], [240, 200], [240, 60], [60, 60], [60, 200], [0, 200])
  def steps = poly([0, 0], [300, 0], [300, 50], [200, 50], [200, 100], [100, 100], [100, 150], [0, 150])

  def pointed(sides, r = 100, h = 150) = node('hull', points: circle(r, sides).points + [V3[0, 0, h]])

  def wedge(h = 100)
    Mesh.new([[0, 0, 0], [300, 0, 0], [300, 200, 0], [0, 200, 0], [0, 0, h], [0, 200, h]].map { |p| V3.new(*p) },
             [[0, 3, 2, 1], [0, 1, 4], [3, 5, 2], [0, 4, 5, 3], [1, 2, 5, 4]])
  end

  def plate(hole = 25, thickness = 20)
    holes = Array.new(20) { |i| circle(hole, 24, [60 + ((i % 5) * 95), 60 + ((i / 5) * 90), 0]) }
    node('perforate', boundary: rect(500, 400), holes: holes, thickness: thickness)[:mesh]
  end

  # Turned part with a wide foot, a thin neck and a head.
  def turned = node('revolve', profile: line([0, 0, 0], [80, 0, 0], [80, 0, 30], [30, 0, 30], [30, 0, 100], [60, 0, 100], [60, 0, 120], [0, 0, 120]))

  # Sides of triangles that go through the inside of another triangle.
  def crossings(m)
    v = m.verts
    lo, hi = m.bounds
    eps = lo.distance(hi) * 1e-7
    list = m.triangles.map { |t| [t, *Mesh.bounds_of(m.points_of(t))] }.sort_by { |_, a, _| a.x }
    open = []
    list.count do |t, a, b|
      open.reject! { |_, _, d| d.x < a.x }
      hit = open.any? do |s, c, d|
        c.y <= b.y && a.y <= d.y && c.z <= b.z && a.z <= d.z && !s.intersect?(t) && (pierce?(v, s, t, eps) || pierce?(v, t, s, eps))
      end
      open << [t, a, b]
      hit
    end
  end

  def pierce?(v, s, t, eps)
    a, b, c = t.map { |i| v[i] }
    n = (b - a).cross(c - a).normalize
    d = s.map { |i| (v[i] - a).dot(n) }
    3.times.any? do |k|
      next unless (d[k - 1] > eps && d[k] < -eps) || (d[k - 1] < -eps && d[k] > eps)

      x = v[s[k - 1]].lerp(v[s[k]], d[k - 1] / (d[k - 1] - d[k]))
      [[a, b], [b, c], [c, a]].all? { |p, q| (q - p).normalize.cross(x - p).dot(n) > eps }
    end
  end

  # What a right-angled edge loses for radius 1: with n flat pieces, and with a true arc.
  def loss(n) = n == 1 ? 0.5 : 1 - (n / 2.0 * Math.sin(Math::PI / 2 / n))
  ARC = 1 - (Math::PI / 4)

  def rounded_box(a, b, c, r)
    x, y, z = [a, b, c].map { |v| v - (2 * r) }
    (x * y * z) + (2 * r * ((x * y) + (y * z) + (z * x))) + (Math::PI * r * r * (x + y + z)) + (4 / 3.0 * Math::PI * (r**3))
  end

  def test_box_against_the_formula
    exact = rounded_box(300, 200, 100, 20)
    off = [4, 8, 16, 32].map do |n|
      v = solid(box, 20, "box #{n}", segments: n).volume
      assert_operator v, :<, exact # all points lie on the true shape, so it is a little smaller
      (exact - v) / (6e6 - exact)
    end
    assert_operator off[0], :<, 0.1
    off.each_cons(2) { |a, b| assert_in_delta 4, a / b, 0.3, 'twice the segments, a quarter of the error' }
    assert_equal box.bounds.map(&:to_a), solid(box, 20).bounds.map { |p| p.to_a.map { |v| v.round(6) } }
  end

  def test_box_chamfer
    m = solid(box, 20, segments: 1)
    assert_equal 6 + 12 + 8, m.faces.size
    # An edge loses r * r / 2 along its length without the corners; a corner keeps a sixth of its cube.
    lost = (0.5 * 400 * 4 * (260 + 160 + 60)) + (8 * (8000 - (8000 / 6.0)))
    assert_in_delta 6e6 - lost, m.volume, 1
    assert_equal 0, m.soften
  end

  def test_one_edge
    [1, 4].each do |n|
      out = round(box, 20, segments: n, near: [V3[150, 0, 100]])
      assert_solid out[:mesh]
      assert_equal 1, out[:edges].size
      assert_in_delta 300, out[:edges][0].length, 1e-6
      assert_in_delta 6e6 - (400 * loss(n) * 300), out[:mesh].volume, 1
    end
    top = line([0, 0, 100], [300, 0, 100], [300, 200, 100])
    assert_in_delta 500, round(box, 20, near: [top])[:edges].sum(&:length), 1e-6
    assert_equal 3, round(box, 20, near: [V3::O])[:edges].size
    assert_same_mesh box, round(box, 20, near: [V3[0, 0, 500]])
    assert_match(/within 10 mm/, @warnings.join)
  end

  def assert_same_mesh(mesh, out)
    assert_equal [mesh.verts, mesh.faces], [out[:mesh].verts, out[:mesh].faces]
    assert_empty out[:edges]
  end

  def test_cylinder_rim_against_a_ring
    # Of a square ring (inner side r inside the rim) the outer quarter of a torus stays.
    big = 100.0
    r = 20.0
    lost = 2 * Math::PI * r * r * ((big - (r / 2)) - (Math::PI / 4 * (big - r + (4 * r / (3 * Math::PI)))))
    v = prism(circle(100, 96)).volume - solid(prism(circle(100, 96)), 20, 'cylinder', segments: 12, near: [V3[100, 0, 80]]).volume
    assert_in_delta lost, v, lost * 0.012
    both = round(prism(circle(100, 96)), 20, segments: 12)
    assert_equal 2, both[:edges].size
    assert both[:edges].all?(&:closed)
    assert_in_delta 2 * v, prism(circle(100, 96)).volume - both[:mesh].volume, 1
    # Chamfer: a triangle turned round.
    cut = prism(circle(100, 96)).volume - solid(prism(circle(100, 96)), 20, segments: 1, near: [V3[100, 0, 80]]).volume
    assert_in_delta 2 * Math::PI * 200 * (big - (r / 3)), cut, cut * 0.002
  end

  def test_cone_rim
    cone = node('cone')
    out = round(cone, 5)
    assert_solid out[:mesh]
    assert_equal 1, out[:edges].size
    assert_operator out[:mesh].volume, :<, cone.volume
    assert_in_delta cone.bounds[1].z, out[:mesh].bounds[1].z, 1e-6 # the tip stays
  end

  def test_inner_and_outer_edges
    l = prism(ell(100), 50)
    [1, 4].each do |n|
      assert_in_delta l.volume + (400 * loss(n) * 50), solid(l, 20, 'inner', segments: n, which: 'inner').volume, 1
      all = solid(l, 20, 'all', segments: n)
      outer = solid(l, 20, 'outer', segments: n, which: 'outer')
      assert_operator outer.volume, :<, all.volume
      assert_operator all.volume, :<, l.volume
    end
    assert_same_mesh box, round(box, 5, which: 'inner')
    assert_match(/No inner edge/, @warnings.join)
  end

  def test_many_shapes
    hexagon = circle(100, 6)
    square = poly([-50, -50], [50, -50], [50, 50], [-50, 50])
    plus = poly([0, 0], [60, 0], [60, 60], [120, 60], [120, 120], [60, 120], [60, 180], [0, 180], [0, 120], [-60, 120], [-60, 60], [0, 60])
    shapes = {
      l: prism(ell(100), 50), u: prism(u_shape), steps: prism(steps, 120), hexagon: prism(hexagon), star: prism(star(100, 45), 40), plus: prism(plus),
      wedge: wedge, needle: prism(poly([0, 0], [300, 0], [0, 30]), 40), pyramid: pointed(4), pyramid5: pointed(5), pyramid8: pointed(8),
      window: node('perforate', boundary: circle(200, 48), holes: [square], thickness: 40)[:mesh], turned: turned
    }
    shapes.each do |name, m|
      [1, 3].each do |n|
        %w[all outer].each do |which|
          v = solid(m, 8, "#{name} #{n} #{which}", segments: n, which: which).volume
          assert_in_delta m.volume, v, m.volume * 0.45, name
          refute_in_delta m.volume, v, m.volume * 0.001, name
          assert_empty @warnings, name
        end
      end
    end
  end

  def test_place_size_and_triangles_do_not_matter
    turn = Xform.rotate(V3::O, V3[1, 2, 3].normalize, 37)
    [prism(u_shape), wedge, pointed(6)].each do |m|
      a = solid(m, 8)
      b = solid(m.transform(turn).transform(Xform.translate(V3[50_000, -20_000, 900])), 8)
      assert_in_delta 1, b.volume / a.volume, 1e-9
      assert_equal a.faces.size, b.faces.size
      assert_in_delta 1, solid(Mesh.new(m.verts, m.triangles), 8).volume / a.volume, 1e-9
      assert_in_delta 125_000, solid(m.transform(Xform.scale(V3::O, 50)), 400).volume / a.volume, 0.01
      assert_in_delta 1, solid(m.flip, 8).volume / a.volume, 1e-9
    end
  end

  def test_too_large_a_radius
    { box => 50, prism(circle(100, 48)) => 40, prism(ell(100), 50) => 25, plate => 10, turned => 10 }.each do |m, most|
      [60, 1e6].each do |r|
        solid(m, r)
        assert_match(/does not fit.*#{most}/, @warnings.join, most)
      end
    end
    solid(prism(poly([0, 0], [300, 0], [0, 30]), 40), 50)
    assert_match(/The largest that fits is 14.3/, @warnings.join)
    # Only the narrow neck and head get a smaller radius.
    solid(turned, 18)
    assert_match(/does not fit everywhere/, @warnings.join)
    solid(plate(40, 60), 15) # the holes come close to each other
    assert_match(/The largest that fits is 4.9/, @warnings.join)
  end

  def test_nothing_to_do
    out = round(box, 0)
    assert_equal box.verts, out[:mesh].verts
    assert_empty @warnings
    assert_same_mesh box, round(box, 0.001)
    assert_match(/too small to see/, @warnings.join)
    assert_same_mesh node('sphere'), round(node('sphere'), 5)
    assert_match(/turns more than 30 degrees/, @warnings.join)
  end

  def test_refused
    open = Mesh.new(box.verts, box.faces.drop(1))
    { open => /closed solid/, Mesh.new([], []) => /empty/, Mesh.new([V3::O, V3::X, V3::Y], [[0, 1, 2], [2, 1, 0]]) => /no volume/,
      Mesh.new([V3[0, 0, Float::NAN], V3::X, V3::Y], [[0, 1, 2]]) => /not real numbers/ }.each do |m, text|
      assert_match text, assert_raises(CricketError) { RoundEdges.run(m, 5.0) }.message
    end
    assert_raises(CricketError) { RoundEdges.run(box, -1.0) }
    assert_raises(CricketError) { RoundEdges.run(box, Float::NAN) }
  end

  def test_lists
    out = round([box, box(100, 100, 100), prism(circle(60, 32))], 10)
    assert_equal 3, out[:mesh].size
    out[:mesh].each { |m| assert_solid m }
    # Shells that touch, in one mesh, are rounded each on their own.
    pair = Mesh.join([box, box.transform(Xform.translate(V3[300, 0, 0]))])
    assert_in_delta 2 * round(box, 10)[:mesh].volume, solid(pair, 10, apart: false).volume, 1
  end

  # Solids made of blocks have every kind of corner; edges are chosen at random.
  def test_random_blocks_and_choices
    made = 0
    60.times do |seed|
      r = Random.new(seed)
      m = blocks(r)
      next unless m.closed?

      made += 1
      es = m.edges
      near = Array.new(r.rand(4)) { m.points_of(es[r.rand(es.size)]).then { |a, b| a.lerp(b, 0.5) } }
      solid(m, [4, 12, 35][seed % 3], "blocks #{seed}", segments: 1 + (seed % 4), which: %w[all all outer inner][r.rand(4)], near: near, distance: 1)
    end
    assert_operator made, :>, 20
  end

  def blocks(r)
    high = Array.new(3) { Array.new(3) { r.rand(4) } }
    high[1][1] = 2
    full = ->(i, j, k) { i.between?(0, 2) && j.between?(0, 2) && k >= 0 && high[i][j] > k }
    ids = {}
    faces = []
    sides = { [0, 0, -1] => [[0, 0, 0], [0, 1, 0], [1, 1, 0], [1, 0, 0]], [0, 0, 1] => [[0, 0, 1], [1, 0, 1], [1, 1, 1], [0, 1, 1]],
              [0, -1, 0] => [[0, 0, 0], [1, 0, 0], [1, 0, 1], [0, 0, 1]], [0, 1, 0] => [[0, 1, 0], [0, 1, 1], [1, 1, 1], [1, 1, 0]],
              [-1, 0, 0] => [[0, 0, 0], [0, 0, 1], [0, 1, 1], [0, 1, 0]], [1, 0, 0] => [[1, 0, 0], [1, 1, 0], [1, 1, 1], [1, 0, 1]] }
    [0, 1, 2].product([0, 1, 2], [0, 1, 2]).each do |i, j, k|
      next unless full.(i, j, k)

      sides.each do |(a, b, c), square|
        faces << square.map { |x, y, z| ids[[i + x, j + y, k + z]] ||= ids.size } unless full.(i + a, j + b, k + c)
      end
    end
    Mesh.new(ids.keys.map { |x, y, z| V3[x * 60, y * 60, z * 40] }, faces)
  end

  # Only what was already broken comes out broken, and that is said.
  def test_solid_through_itself
    bar = node('sweep', profile: poly([-40, -40], [40, -40], [40, 40], [-40, 40]),
                        path: line([0, 0, 0], [600, 0, 0], [600, 400, 0], [300, 400, 20], [300, -300, 20]))
    assert_operator crossings(bar), :>, 0
    round(bar, 4)
    assert_match(/runs through itself/, @warnings.join)
  end

  def test_twisted_sides
    ring = ->(a, z, s) { poly(*Array.new(4) { |i| t = (a + (90 * i)) * Math::PI / 180; [s * Math.cos(t), s * Math.sin(t), z] }) }
    m = node('loft', curves: [ring[0, 0, 100], ring[20, 150, 80]])
    assert_in_delta 0.98, solid(m, 12).volume / m.volume, 0.01
  end

  def test_speed
    b = box
    p = plate
    fast = ->(&work) { Array.new(3) { ms(&work) }.min }
    round(b, 10)
    t = [fast.call { round(b, 10) }, fast.call { round(p, 5) }]
    puts format("\nbox %.1f ms, plate with 20 holes %.0f ms", *t)
    assert_operator t[0], :<, 20
    assert_operator t[1], :<, 1000
  end
end
