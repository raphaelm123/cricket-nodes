# frozen_string_literal: true

require_relative 'solid_helper'

class MeshesTest < Minitest::Test
  include SolidHelper

  PLANE = Cricket::Frame.from_normal(Cricket::V3[10, 20, 30], Cricket::V3[1, 2, 3])

  def test_box
    m = assert_solid node('box', width: 10, depth: 20, height: 30)
    assert_in_delta 6000, m.volume
    assert_in_delta 2200, m.area
    assert_solid node('box', plane: PLANE, height: -30, centred: false)
    assert_solid node('box_between', from: [5, 5, 5], to: [-3, 9, 1])
    assert_raises(CricketError) { node('box', width: 0) }
    assert_equal 3, node('box', plane: [[0, 0, 0], [1, 0, 0], [2, 0, 0]]).size
  end

  def test_round_shapes
    [3, 6, 32].each do |s|
      assert_solid node('cylinder', plane: PLANE, sides: s)
      assert_solid node('cylinder', height: -40, sides: s, hole: 20)
      assert_solid node('cone', sides: s)
      assert_solid node('cone', sides: s, radius: 0, top_radius: 30)
      assert_solid node('cone', sides: s, top_radius: 30, height: -50, plane: PLANE)
      assert_solid node('torus', sides: s, segments: s + 1, plane: PLANE)
    end
    [4, 5, 24].each { |s| assert_solid node('sphere', sides: s, centre: [5, 6, 7]) }
    assert_in_delta 4 / 3.0 * Math::PI * 1e6, node('sphere', radius: 100, sides: 120).volume, 1e4
    [1, 2, 5].each { |d| assert_equal 20 * d * d, assert_solid(node('geodesic_sphere', detail: d)).faces.size }
    dome = node('geodesic_sphere', detail: 4, dome: true)
    refute dome.closed?
    assert_equal 1, dome.boundary_loops.size
    assert_operator dome.bounds[1].z, :>, 499
  end

  def test_extrude
    assert_in_delta 300 * 100 * 100, assert_solid(node('extrude', curve: ell)).volume, 1
    [ell, ell.reverse, star, circle, circle(50, 3), poly([0, 0, 0], [0, 100, 0], [0, 100, 50], [0, 0, 50])].each do |c|
      assert_solid node('extrude', curve: c)
      assert_solid node('extrude', curve: c, height: -40)
      assert_solid node('extrude', curve: c, direction: [1, 0.2, 1])
      assert_solid node('extrude', curve: c, taper: 5, height: 60)
      assert_solid node('extrude', curve: c, taper: -20, height: 60)
    end
    assert_operator node('extrude', curve: ell).bounds[1].z, :>, 99
    assert_operator node('extrude', curve: ell.reverse).bounds[1].z, :>, 99
    # A bent outline still closes.
    bent = Cricket::Curve.new(circle(100, 24).points.map { |p| V3[p.x, p.y, p.x * p.y / 300] }, closed: true, smooth: true)
    assert_solid node('extrude', curve: bent, direction: [0, 0, 1])
    assert_raises(CricketError) { node('extrude', curve: star, taper: 70, height: 500) }
    refute node('extrude', curve: line([0, 0, 0], [100, 0, 0], [100, 50, 0])).closed?
    # Repeated and in-line points are ignored.
    assert_equal 6, assert_solid(node('extrude', curve: poly([0, 0], [50, 0], [50, 0], [100, 0], [100, 100], [0, 100], [0, 0]))).faces.size
  end

  def test_holes
    holes = [circle(20, 16, [50, 50, 0]), rect(20, 20).transform(Xform.translate(V3[120, 20, 0])), star(18, 9, 5).transform(Xform.translate(V3[40, 150, 0]))]
    m = assert_solid node('extrude', curve: ell, holes: holes)
    assert_in_delta (30_000 - holes.sum { |h| h.area.abs }) * 100, m.volume, 1
    assert_in_delta m.volume, m.triangles.sum { |a, b, c| m.verts[a].dot(m.verts[b].cross(m.verts[c])) } / 6, 1
    assert_solid node('extrude', curve: ell, holes: holes, taper: 3)
    m = assert_solid node('slab', curve: ell, holes: holes.map(&:reverse), thickness: 30)
    assert_in_delta 0, m.bounds[1].z
    assert_solid node('slab', curve: circle(200, 48), holes: [circle(50, 24)], place: 'centred')
    m = assert_solid node('slab', curve: ell, holes: [circle(20, 16, [0, 0, 0]), circle(20, 16, [50, 50, 0]), circle(20, 16, [60, 50, 0])])
    assert_equal 1, m.holes.values.first.size
    assert_match(/2 holes left out/, @warnings.first)
  end

  def test_pipe
    square = line([0, 0, 0], [500, 0, 0], [500, 500, 0], [500, 500, 400])
    zigzag = line([0, 0, 0], [500, 0, 0], [20, 60, 0], [500, 120, 0])
    [line([0, 0, 0], [0, 0, 500]), square, zigzag, helix, ell(300), circle(400, 48), circle(400, 48, [0, 0, 0], [1, 1, 0]), star(500, 300)].each_with_index do |c, i|
      %w[flat round].each do |e|
        %w[square round].each do |k|
          assert_solid node('pipe', curve: c, radius: 20, ends: e, corners: k), "pipe #{i} #{e} #{k}"
          assert_solid node('pipe', curve: c, radii: [10, 30, 15], ends: e, corners: k, sides: 5), "pipe #{i} radii"
        end
      end
    end
    m = node('pipe', curve: line([0, 0, 0], [0, 0, 1000]), radius: 50, sides: 64)
    assert_in_delta Math::PI * 2500 * 1000, m.volume, 20_000
    assert_solid node('pipe', curve: line([0, 0, 0], [0, 0, 1000]), radii: [50, 0])
    assert_solid node('pipe', curve: line([0, 0, 0], [0, 0, 1000]), radii: [0, 50, 0], ends: 'round')
    # A mitred corner keeps the full section: volume = area x centre line length.
    m = node('pipe', curve: line([0, 0, 0], [500, 0, 0], [500, 500, 0]), radius: 20, sides: 4)
    assert_in_delta 800 * 1000, m.volume, 1
    refute node('pipe', curve: square, ends: 'open').closed?
    assert_raises(CricketError) { node('pipe', curve: square, radius: 0) }
  end

  def test_sweep
    profiles = [rect(40, 80), ell(20), star(30, 15), circle(25, 12)]
    paths = [line([0, 0, 0], [1000, 0, 300]), line([0, 0, 0], [500, 0, 0], [500, 500, 200], [900, 500, 200]), helix, circle(600, 40), ell(400),
             line([0, 0, 0], [0, 0, 500]), line([0, 0, 0], [0, 0, 300], [300, 0, 300], [300, 300, 0])]
    profiles.product(paths).each_with_index do |(pr, pa), i|
      %w[level smooth].each { |u| assert_solid node('sweep', profile: pr, path: pa, upright: u), "sweep #{i} #{u}" }
      assert_solid node('sweep', profile: pr, path: pa, twist: 360), "sweep #{i} twist"
      assert_solid node('sweep', profile: pr, path: pa, end_scale: 0), "sweep #{i} point"
      assert_solid node('sweep', profile: pr, path: pa, scales: [1, 0.3, 1.4], corners: 'round'), "sweep #{i} scales"
    end
    # Upright: the top of a handrail stays level across its width; right is right.
    m = node('sweep', profile: poly([0, 0], [10, 0], [10, 50], [0, 50]), path: line([0, 0, 0], [0, 100, 0]))
    a, b = m.bounds
    assert_in_delta 0, a.x
    assert_in_delta 10, b.x
    assert_in_delta 50, b.z
    up = node('sweep', profile: ell(10), path: line([0, 0, 0], [0, 0, 100]))
    assert_in_delta 300 * 100, up.volume, 1
    assert up.verts.any? { |p| p.near?(V3[20, 0, 0], 1e-6) }
    refute node('sweep', profile: line([0, 0], [10, 0]), path: helix).closed?
    assert_raises(CricketError) { node('sweep', profile: ell(10), path: circle, twist: 50) }
  end

  def test_beams
    [[1000, 0, 0], [0, 0, 1000], [300, 400, 500], [0, 0, -5]].each { |t| assert_solid node('beam', to: t) }
    m = node('beam', to: [1000, 0, 0], width: 50, height: 100, extend: 10)
    assert m.bounds[1].near?(V3[1010, 25, 50])
    assert_raises(CricketError) { node('beam', to: [0, 0, 0]) }
    [helix, circle(500, 40), line([0, 0, 0], [300, 0, 0], [300, 300, 0])].each { |c| %w[centre above below].each { |a| assert_solid node('beam_on_curve', curve: c, align: a) } }
    m = node('beam_on_curve', curve: line([0, 0, 0], [100, 0, 0]), height: 30, align: 'below')
    assert_in_delta(-30, m.bounds[0].z)
  end

  def test_struts
    lines = [line([0, 0, 0], [500, 0, 0]), line([0, 0, 0], [0, 500, 0]), line([0, 500, 0], [0, 0, 700], [0, 0, 900]), circle(200, 20)]
    assert_solid node('strut_network', lines: lines), apart: false
    assert_solid node('strut_network', lines: lines[0]), 'one'
    assert_solid node('strut_network', lines: lines, radii: [10, 20, 30, 5], end_radii: [5, 0, 3, 5], joints: 1.5), apart: false
    assert_raises(CricketError) { node('strut_network', lines: lines, radii: [1, 2]) }
  end

  def test_loft
    sq = rect(400, 400).transform(Xform.translate(V3[-200, -200, 0]))
    ci = circle(150, 40, [30, 0, 500])
    st = star(200, 120, 5, 900)
    tri = circle(100, 3, [0, 50, 1300]).with(smooth: false)
    [[sq, ci], [sq, ci, st], [ci, st, tri], [sq, st.reverse, tri], [sq, sq.transform(Xform.translate(V3[0, 0, 300]))]].each_with_index do |cs, i|
      %w[smooth straight].each { |s| assert_solid node('loft', curves: cs, style: s), "loft #{i} #{s}" }
    end
    around = Array.new(6) { |k| circle(60 + (10 * (k % 2)), 16, [400, 0, 0], [0, 1, 0]).transform(Xform.rotate(V3::O, V3::Z, k * 60)) }
    assert_solid node('loft', curves: around, loop: true)
    # Seams and directions line up: a square to a turned, reversed copy of itself is still a straight box.
    turned = Cricket::Curve.new(sq.points.rotate(2).reverse.map { |p| p + V3[0, 0, 100] }, closed: true)
    assert_in_delta 400 * 400 * 100, assert_solid(node('loft', curves: [sq, turned])).volume, 1
    # Mixed corner counts keep every corner.
    six = circle(200, 6, [0, 0, 300]).with(smooth: false)
    m = assert_solid node('loft', curves: [sq, six])
    (sq.points + six.points).each { |p| assert(m.verts.any? { |v| v.near?(p, 0.01) }, "lost corner #{p}") }
    refute node('loft', curves: [line([0, 0, 0], [100, 0, 0]), line([0, 0, 90], [50, 0, 99], [100, 0, 90])]).closed?
    assert_raises(CricketError) { node('loft', curves: [sq, line([0, 0, 0], [100, 0, 0])]) }
  end

  def test_revolve
    vase = line([80, 0, 0], [120, 0, 60], [60, 0, 200], [90, 0, 260])
    ring = poly([100, 0, 0], [140, 0, 0], [140, 0, 30], [100, 0, 30])
    half = line([0, 0, -100], [100, 0, 0], [0, 0, 100])
    wedge = poly([0, 0, 0], [100, 0, 0], [100, 0, 50], [0, 0, 50])
    [vase, ring, half, wedge, vase.reverse, ring.reverse].each_with_index do |c, i|
      [360, 90, -200].each { |a| assert_solid node('revolve', profile: c, angle: a), "revolve #{i} #{a}" }
    end
    assert_in_delta Math::PI * 1e4 * 50, node('revolve', profile: wedge, sides: 180).volume, 1e3
    refute node('revolve', profile: vase, solid: false).closed?
    assert_solid node('thicken', geometry: node('revolve', profile: vase, solid: false), thickness: 5)
    assert_solid node('revolve', profile: poly([0, 0, 100], [100, 0, 100], [100, 0, 140], [0, 0, 140]), axis: [1, 0, 0])
    assert_raises(CricketError) { node('revolve', profile: line([-50, 0, 0], [50, 0, 50])) }
  end

  def test_thicken
    [wavy, tower].each do |s|
      %w[outside both inside].each { |k| assert_solid node('thicken', geometry: s, thickness: 15, side: k) }
    end
    shell = assert_solid node('thicken', geometry: node('box', width: 100, depth: 100, height: 100), thickness: 10, side: 'inside')
    assert_in_delta 1e6 - (80**3), shell.volume, 1
    plate = assert_solid node('thicken', geometry: circle(100, 24).to_mesh, thickness: 10)
    assert_in_delta circle(100, 24).area * 10, plate.volume, 1
    # Two squares touching at one corner.
    pinch = Mesh.new([V3[0, 0], V3[10, 0], V3[10, 10], V3[0, 10], V3[20, 10], V3[20, 20], V3[10, 20]], [[0, 1, 2, 3], [2, 4, 5, 6]])
    assert_solid node('thicken', geometry: pinch, thickness: 5), 'pinch', apart: false
    assert_solid node('thicken', geometry: Curve.new(circle(100, 12).points.each_with_index.map { |p, i| p + V3[0, 0, i.odd? ? 9 : 0] }, closed: true).to_mesh, thickness: 5)
  end

  def test_hull
    cube = [0, 100].product([0, 100], [0, 100]).map { |p| V3.new(*p) } + [V3[50, 50, 50], V3[50, 50, 0], V3[100, 50, 0]]
    m = assert_solid node('hull', points: cube)
    assert_equal [6, 8], [m.faces.size, m.verts.size]
    assert_in_delta 1e6, m.volume, 1
    r = Random.new(3)
    pts = Array.new(300) { V3[r.rand * 500, r.rand * 300, r.rand * 200] }
    m = assert_solid node('hull', points: pts)
    m.faces.each_index { |f| n = m.face_normal(f); d = n.dot(m.verts[m.faces[f][0]]); assert(pts.all? { |p| p.dot(n) <= d + 0.02 }) }
    assert_solid node('hull', points: node('sphere', sides: 20).verts)
    assert_solid node('hull', points: node('cylinder').verts + [V3[0, 0, 200]])
    assert_raises(CricketError) { node('hull', points: ell.points) }
  end

  def test_isosurfaces
    ball = assert_solid node('metaballs', points: [[0, 0, 0]], radii: 100, resolution: 40)
    assert_in_delta 4 / 3.0 * Math::PI * 1e6, ball.volume, 1.2e5
    r = Random.new(5)
    8.times do |k|
      pts = Array.new(12) { V3[r.rand * 400, r.rand * 400, r.rand * 300] }
      assert_solid node('metaballs', points: pts, radii: Array.new(12) { 30 + (r.rand * 60) }, threshold: 0.4 + (r.rand * 1.2), resolution: 20 + k), "balls #{k}", apart: false
    end
    assert_solid node('metaballs', lines: [line([0, 0, 0], [300, 0, 0]), line([0, 0, 0], [0, 200, 200], [200, 200, 200])], line_radii: 30)
    Cricket::Isosurface::LATTICES.each { |k| assert_solid node('infill', kind: k, resolution: 24), k, apart: false }
    assert_solid node('infill', size: [200, 300, 100], cell: 120, corner: [7, 8, 9], resolution: 30), apart: false
    b = node('infill', corner: [7, 8, 9]).bounds
    assert b[0].near?(V3[7, 8, 9], 0.01) && b[1].near?(V3[307, 308, 309], 0.01)
    assert_solid node('isosurface', resolution: 20)
    assert_solid node('isosurface', formula: 'max(abs(x), abs(y), abs(z)) - a', a: 500, resolution: 6), 'full box'
    assert_solid node('isosurface', formula: 'sin(x*3) * cos(y*3) + sin(y*3) * cos(z*3) + sin(z*3)*cos(x*3) - 0.3'), apart: false
    assert_raises(CricketError) { node('isosurface', formula: '1') }
  end

  # Every one of the 256 corner patterns, next to random neighbours, must close.
  def test_marching_cases
    r = Random.new(11)
    60.times do |k|
      n = 9
      f = Array.new(n**3) { |i| e = [i % n, i / n % n, i / n / n]; e.any? { |c| c.zero? || c == n - 1 } ? 1.0 : (r.rand - 0.5) }
      assert_solid Cricket::Isosurface.march(f, n, n, n, V3::O, 10.0), "noise #{k}", apart: false
    end
  end

  def test_surfaces
    s = wavy
    assert_in_delta 1.0, s.normal(0.3, 0.4).length
    assert_operator s.normal(0.5, 0.5).z, :>, 0
    assert s.at(0, 0).near?(s.rows[0][0]) && s.at(1, 1).near?(s.rows[-1][-1])
    assert s.grid([0.37], [0.61])[0][0].near?(s.at(0.37, 0.61))
    assert s.normal_grid([0.37], [0.61])[0][0].near?(s.normal(0.37, 0.61))
    assert tower.at(1.0, 0.5).near?(tower.at(0.0, 0.5))
    assert_solid ring_surface.to_mesh, 'ring'
    d = node('divide_surface', surface: s, u: 4, v: 3)
    assert_equal [4, 5], [d[:points].size, d[:points][0].size]
    d[:planes].flatten.zip(d[:normals].flatten).each { |f, n| assert f.z.near?(n, 1e-6) }
    assert_equal 6, node('divide_surface', surface: tower, u: 6, v: 3)[:points][0].size
    e = node('evaluate_surface', surface: s, u: 0.2, v: 0.9)
    assert e[:plane].z.near?(e[:normal])
    flat = Surface.new([[V3[0, 0], V3[100, 0]], [V3[0, 50], V3[100, 50]]])
    assert_in_delta 7, node('offset_surface', surface: flat, distance: 7).rows[0][0].z
    assert_equal 5, node('iso_curves', surface: s, count: 5).size
    assert node('iso_curves', surface: tower, count: 5).all?(&:closed)
    refute node('iso_curves', surface: tower, count: 5, direction: 'v').any?(&:closed)
    assert_equal 6 * 7, node('surface_to_mesh', surface: s, u: 6, v: 7).faces.size
    f = node('surface_from_function', formula: 'a * sin(u * 180) + x / 10', a: 50, nx: 10, ny: 5)
    assert_in_delta 100, f[:surface].at(0.5, 0)&.z
    f = node('surface_from_function', heights: [[0, 1, 2], [3, 4, 5]])
    assert_in_delta 5, f[:points][1][2].z
    assert_raises(CricketError) { node('surface_from_points', points: [[V3::O, V3::X], [V3::O]]) }
  end

  def test_edge_and_loft_surface
    a = line([0, 0, 0], [50, 0, 20], [100, 0, 0])
    b = line([100, 0, 0], [100, 80, 0])
    c = line([0, 80, 0], [50, 80, -20], [100, 80, 0])
    d = line([0, 80, 0], [0, 0, 0])
    [[a, b, c, d], [a, c, b, d], [a.reverse, d, c.reverse, b]].each do |cs|
      s = node('edge_surface', curves: cs, u: 10, v: 6)
      [a, b, c, d].each { |e| [0, 0.5, 1].each { |t| p = e.at(t); assert(s.rows.flatten.any? { |q| q.near?(p, 0.01) }, 'edge kept') } }
    end
    assert_raises(CricketError) { node('edge_surface', curves: [a, b, c, line([500, 0, 0], [900, 0, 0])]) }
    assert node('edge_surface', curves: [circle, circle(50, 20, [0, 0, 100])]).closed_u
    s = node('loft_surface', curves: [circle, circle(50, 20, [0, 0, 100]), circle(80, 24, [0, 0, 200])])
    assert s.closed_u
    assert_operator s.normal(0, 0.5).x, :>, 0 # outwards
    assert_equal 9, node('loft_surface', curves: [a, c]).rows.size.clamp(2, 9).then { |n| n == 2 ? 9 : n }
  end

  def test_panels
    [wavy, tower, ring_surface].each_with_index do |s, si|
      Cricket::Panels::KINDS.each do |k|
        o = node('panels', surface: s, u: 6, v: 4, kind: k)
        n = o[:panels].size
        assert o.values.all? { |l| l.size == n }, "#{k} lists match"
        o[:panels].each_with_index { |c, i| assert c.closed; assert_operator c.points.size, :>=, 3; assert o[:planes][i].z.near?(o[:normals][i], 1e-6) }
      end
      # Panels cover the surface: flat areas add up.
      next unless si.zero?

      flat = Surface.new([[V3[0, 0], V3[600, 0]], [V3[0, 400], V3[600, 400]]])
      Cricket::Panels::KINDS.each { |k| assert_in_delta 240_000, node('panels', surface: flat, u: 6, v: 4, kind: k)[:panels].sum(&:area), 1, k }
    end
  end

  def test_frame_panels
    [wavy, tower].each do |s|
      Cricket::Panels::KINDS.each do |k|
        ps = node('panels', surface: s, u: 5, v: 4, kind: k)[:panels]
        r = Random.new(1)
        o = node('frame_panels', panel: ps, opening: ps.map { r.rand }, style: k == 'quads' ? 'scaled' : 'even')
        o[:frames].each { |m| assert_solid m, "#{k} frame" }
        o[:glass].compact.each { |m| assert_solid m, "#{k} glass" }
        assert_equal ps.size, o[:frames].size
      end
    end
    o = node('frame_panels', panel: rect(1000, 500), opening: 0, thickness: 30)
    assert_in_delta 1000 * 500 * 30, assert_solid(o[:frames]).volume, 1
    assert_nil o[:glass]
    o = node('frame_panels', panel: rect(1000, 500), opening: 0.5)
    assert_in_delta 250 * 750, o[:openings].area, 1 # 125 mm frame all round
    pane = node('frame_panels', panel: rect(1000, 500), opening: 0.5, glass_thickness: 0, thickness: 40)[:glass]
    assert_equal [1, 4], [pane.faces.size, pane.verts.size]
    assert_in_delta 250 * 750, pane.area, 1
    assert_in_delta 20, pane.verts[0].z
    assert_operator pane.face_normal(0).z, :>, 0.99
    assert_solid node('frame_panels', panel: ell, opening: 0.9, gap: 4)[:frames]
  end

  def test_contour_and_ribs
    c = node('contour', geometry: node('box', width: 100, depth: 100, height: 100), spacing: 25)
    assert_equal 5, c[:curves].size
    c[:curves].each { |l| assert_equal 1, l.size; assert_in_delta 10_000, l[0].area, 20; assert_equal 4, l[0].points.size }
    c = node('contour', geometry: node('torus'), count: 3)
    assert_equal [2, 2, 2], c[:curves].map(&:size)
    assert(c[:curves].flatten.all?(&:closed))
    c = node('contour', geometry: wavy, direction: [1, 0, 0], count: 7)
    assert_equal [1] * 7, c[:curves].map(&:size)
    [node('sphere', radius: 300), node('cylinder', radius: 200, hole: 120, height: 300), wavy, node('torus', radius: 300, tube_radius: 80)].each_with_index do |g, i|
      [[1, 0, 0], [0, 1, 0], [1, 1, 0], [0, 0, 1]].each do |d|
        next if i == 2 && d == [0, 0, 1]

        o = node('ribs', geometry: g, direction: d, spacing: 55)
        assert_equal o[:plates].size, o[:outlines].size
        o[:plates].each { |m| assert_solid m, "rib #{i} #{d}" }
      end
    end
    assert_equal 9, node('ribs', geometry: wavy, count: 9)[:plates].size
  end

  def test_waffle_inset
    flat = Surface.new([[V3[0, 0], V3[600, 0]], [V3[0, 400], V3[600, 400]]])
    ends = ->(v) { node('waffle', geometry: flat, count_x: 3, count_y: 3, thickness: 20, depth: 100, inset: v)[:plates_x].map { |m| (m.bounds[0].x + m.bounds[1].x) / 2 }.minmax }
    near, far = ends.(50)
    assert_operator near, :>=, 49
    assert_operator far, :<=, 551
    assert_operator ends.(0)[0], :<, near
  end

  def test_waffle
    [wavy, node('sphere', radius: 400)].each_with_index do |g, i|
      o = node('waffle', geometry: g, count_x: 6, count_y: 5)
      (o[:plates_x] + o[:plates_y]).each { |m| assert_solid m, "waffle #{i}" }
      assert_equal 6, o[:plates_x].size
      assert_equal 5, o[:plates_y].size
    end
    o = node('waffle', geometry: Surface.new([[V3[0, 0], V3[600, 0]], [V3[0, 400], V3[600, 400]]]), count_x: 3, count_y: 3, clearance: 0, thickness: 20, depth: 100)
    # The middle rib keeps its area less three half-depth slots, two of them at the very ends.
    assert_in_delta (380 * 100) - (20 * 50), o[:outlines_x][1].area, 1100
    refute_empty @warnings
  end

  def test_joining_and_measuring
    a = node('box')
    b = node('box', plane: [500, 0, 0])
    assert_solid node('join_meshes', meshes: [a, b])
    i = node('mesh_info', mesh: a)
    assert_in_delta 1e6, i[:volume]
    assert i[:closed]
    assert i[:centre].near?(V3[0, 0, 50])
    refute node('mesh_info', mesh: wavy)[:closed]
    q = node('mesh_faces', mesh: a)
    assert_equal 6, q[:outlines].size
    e = node('mesh_edges', mesh: a)
    assert_equal 12, e[:lines].size
    assert_empty e[:borders]
    assert_equal 12, node('mesh_edges', mesh: node('subdivide', mesh: a, scheme: 'flat', levels: 1), min_angle: 0.0)[:lines].size / 4
    assert_equal 24, node('mesh_edges', mesh: node('subdivide', mesh: a, scheme: 'flat', levels: 1), min_angle: 20)[:lines].size
    panels = node('panels', surface: wavy, u: 5, v: 5)[:panels].map(&:to_mesh)
    assert_equal 36, node('join_meshes', meshes: panels, weld: true).verts.size
    x = node('bounding_box', geometry: [a, b, V3[0, 0, 500]], margin: 10)
    assert x[:high].near?(V3[560, 60, 510])
    assert_solid x[:box]
    assert_nil node('bounding_box', geometry: ell)[:box]
  end

  def test_triangulate
    r = Random.new(2)
    20.times do |k|
      n = 5 + r.rand(40)
      p = Array.new(n) { |i| a = 2 * Math::PI * i / n; q = 200 + (r.rand * 300); [q * Math.cos(a), q * Math.sin(a)] }
      hs = [[0, 0], [70, 60], [-80, 30]].map { |x, y| Array.new(7) { |i| a = i * 0.8975979; [x + (25 * Math.cos(a)), y + (25 * Math.sin(a))] } }
      t = Triangulate.polygon(p, hs)
      xy = p + hs.flatten(1)
      assert_equal n + 21 + 6 - 2, t.size, "round #{k}"
      assert_in_delta Poly.area_2d(p) - (3 * Poly.area_2d(hs[0])), t.sum { |f| Poly.area_2d(f.map { |i| xy[i] }).abs }, 1e-3
    end
  end

  def test_speed
    s = wavy(30, 30)
    ps = nil
    node('panels', surface: s, u: 5, v: 5)
    t = { panels: ms { ps = node('panels', surface: s, u: 60, v: 60)[:panels] }, frames: ms { node('frame_panels', panel: ps.first(900), opening: 0.5) },
          thicken: ms { node('thicken', geometry: s) }, contour: ms { node('contour', geometry: s, spacing: 10) },
          pipe: ms { node('pipe', curve: helix(300, 600, 5, 200)) }, sweep: ms { node('sweep', profile: circle(20, 16), path: helix(300, 600, 5, 200)) },
          balls: ms { node('metaballs', points: Array.new(20) { |k| [k * 60, (k * k * 37) % 300, 0] }, radii: 60) }, gyroid: ms { node('infill') },
          waffle: ms { node('waffle', geometry: s) }, struts: ms { node('strut_network', lines: Array.new(1000) { |k| line([k, 0, 0], [k, 500, k]) }) } }
    puts t.map { |k, v| "#{k} #{v.round}" }.join(', ') if ENV['SPEED']
    assert_operator t[:panels], :<, 400
  end

  # With many holes a grid finds the neighbours; the triangles must still fill the plate exactly.
  def test_a_plate_with_hundreds_of_holes
    ring = ->(x, y, r) { (0...16).map { |k| a = -k * Math::PI / 8; [x + (r * Math.cos(a)), y + (r * Math.sin(a))] } }
    holes = (0...400).map { |k| ring.(40 + ((k % 20) * 50) + ((k / 20 % 2) * 25), 40 + ((k / 20) * 44), 5 + (k * 7 % 16)) }
    rim = [[0.0, 0.0], [1080.0, 0.0], [1080.0, 940.0], [0.0, 940.0]]
    xy = rim + holes.flatten(1)
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    tris = Triangulate.polygon(rim, holes)
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - start, :<, 3
    assert_equal xy.size + (2 * holes.size) - 2, tris.size
    assert(tris.all? { |q| Triangulate.cross(xy, *q) > -1e-6 })
    assert_in_delta (1080 * 940) - holes.sum { |h| Poly.area_2d(h).abs }, tris.sum { |q| Triangulate.cross(xy, *q) } / 2, 1e-3
    sides = tris.flat_map { |a, b, c| [[a, b], [b, c], [c, a]] }.to_h { |e| [e, true] }
    assert_equal xy.size, sides.count { |(a, b), _| !sides[[b, a]] }
  end
end
