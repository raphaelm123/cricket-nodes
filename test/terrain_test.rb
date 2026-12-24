# frozen_string_literal: true

require_relative 'solid_helper'

class TerrainTest < Minitest::Test
  include SolidHelper

  Net = Terrain::Net

  # Ground from a formula, on a grid.
  def land(w = 40_000.0, d = 40_000.0, n = 40)
    rows = Array.new(n + 1) { |j| Array.new(n + 1) { |i| yield(w * i / n, d * j / n).to_f } }
    Terrain.grid_net(0.0, 0.0, w / n, d / n, rows).mesh
  end

  def bumps(size = 40_000.0, n = 40, high = 3000) = land(size, size, n) { |x, y| high * Math.sin(x / 7000) * Math.cos(y / 9000) }
  def plan_area(mesh) = Net.of(mesh).then { |n| n.tris.each_index.sum { |t| n.plan_area(t) } }
  def pad(x0, y0, x1, y1) = poly([x0, y0, 0], [x1, y0, 0], [x1, y1, 0], [x0, y1, 0])
  def flat(c) = c.points.map { |p| [p.x, p.y] }

  # No cracks: the open edges form one ring.
  def assert_whole(mesh, area, name = 'ground')
    assert mesh.half_edges, "#{name}: an edge is used twice"
    assert_equal 1, mesh.boundary_loops.size, "#{name}: has cracks"
    assert_in_delta area, plan_area(mesh), area * 1e-9, "#{name}: area"
    assert mesh.faces.each_index.all? { |f| mesh.face_normal(f).z.positive? }, "#{name}: a face looks down"
  end

  # ---- making ground --------------------------------------------------------------

  def test_hills
    a = node('hills', width: 60_000, depth: 40_000, height: 9000, cells: 40, seed: 4)
    assert_whole a, 60_000.0 * 40_000
    lo, hi = a.bounds
    assert_in_delta 0, lo.z, 1e-6
    assert_in_delta 9000, hi.z, 1e-6
    assert_equal a.verts, node('hills', width: 60_000, depth: 40_000, height: 9000, cells: 40, seed: 4).verts
    refute_equal a.verts, node('hills', width: 60_000, depth: 40_000, height: 9000, cells: 40, seed: 5).verts
    steep = ->(m) { node('terrain_analysis', ground: m)[:average] }
    calm = node('hills', cells: 40, roughness: 0, valleys: 0)
    assert_operator steep.(node('hills', cells: 40, roughness: 1, valleys: 0)), :>, steep.(calm) * 1.2
    plain = node('hills', cells: 40, plain: 0.5)
    assert_operator node('terrain_analysis', ground: plain)[:slope].count { |s| s < 3 }, :>, plain.faces.size * 0.35
    assert_equal [0.0], node('hills', height: 0, cells: 10).verts.map(&:z).uniq
  end

  def test_with_valleys_all_water_leaves_the_land
    pools = lambda do |v|
      m = node('hills', cells: 50, valleys: v, plain: 0.3, seed: 3)
      pts = Array.new(100) { |k| [5000 + (k % 10 * 10_000), 5000 + (k / 10 * 10_000), 0] }
      node('water_path', ground: m, points: pts)[:hollow].count(true)
    end
    assert_operator pools.(0), :>, 10
    assert_equal 0, pools.(0.1)
    assert_equal 0, pools.(1)
  end

  def outlines
    { 'l' => ell(9000), 'star' => star(20_000, 8000, 7), 'round' => circle(15_000, 60), 'thin' => pad(0, 0, 30_000, 300),
      'u' => poly([0, 0], [20_000, 0], [20_000, 20_000], [14_000, 20_000], [14_000, 5000], [6000, 5000], [6000, 20_000], [0, 20_000]) }
  end

  def test_outlines_are_cut_exactly
    outlines.each do |name, o|
      area = o.area.abs
      m = node('hills', outline: o, cells: 30, height: 3000)
      assert_whole m, area, "hills #{name}"
      assert_in_delta 3000, m.bounds[1].z, 1500
      pts = Array.new(60) { |i| [-20_000 + (i * 7919 % 41_000), -20_000 + (i * 6841 % 40_000), i * 37 % 2000] }
      %w[smooth straight].each { |way| assert_whole node('terrain_from_points', points: pts, outline: o, method: way), area, "points #{name} #{way}" }
    end
  end

  def test_ground_goes_through_the_points
    r = Random.new(5)
    pts = Array.new(80) { [r.rand(50_000.0), r.rand(30_000.0), r.rand(4000.0)] }
    %w[smooth straight].each do |way|
      net = Net.of(node('terrain_from_points', points: pts, method: way))
      # Points right on the edge may fall just beside it.
      pts.each { |x, y, z| h = net.height(x, y) and assert_in_delta z, h, 0.01, way }
      assert_operator pts.count { |x, y, _| net.height(x, y) }, :>=, pts.size - 3
    end
    assert_equal 80, node('terrain_from_points', points: pts, method: 'straight').verts.size
  end

  def test_a_slope_stays_a_slope
    r = Random.new(2)
    pts = Array.new(40) { x = r.rand(50_000.0); y = r.rand(30_000.0); [x, y, 500 + (0.2 * x) - (0.1 * y)] }
    %w[smooth straight].each do |way|
      m = node('terrain_from_points', points: pts, method: way, outline: pad(-5000, -5000, 55_000, 35_000))
      off = m.verts.map { |p| (p.z - 500 - (0.2 * p.x) + (0.1 * p.y)).abs }.max
      assert_operator off, :<, 2, "#{way}: #{off} mm off"
    end
  end

  def test_contour_lines_make_round_tops
    rings = [[20_000, 0], [15_000, 2000], [10_000, 4000], [5000, 6000]].map { |r, z| circle(r, 48, [0, 0, z]) }
    round = node('terrain_from_points', contours: rings)
    flat = node('terrain_from_points', contours: rings, method: 'straight')
    assert_in_delta 6000, flat.bounds[1].z, 1e-6
    top = Net.of(round).height(0, 0)
    assert_operator top, :>, 6400 # a cone would reach 8000, a flat top 6000
    assert_operator top, :<, 8000
    net = Net.of(round)
    rings.each { |c| c.points.each { |p| h = net.height(p.x, p.y) and assert_in_delta p.z, h, 0.1 } }
    [7500, 12_500, 17_500].each { |d| assert_in_delta 8000 - (d * 0.4), net.height(d, 0), 150 }
  end

  # ---- block and layers ----------------------------------------------------------------

  def test_block
    m = land(10_000.0, 6000.0, 8) { |x, y| 1000 + (0.1 * x) + (0.05 * y) }
    o = node('terrain_block', ground: m, thickness: 500)
    assert_solid o[:mesh]
    assert_in_delta 60e6 * (500 + 500 + 150), o[:mesh].volume, 1
    assert_in_delta 60 * 1.15, o[:volume], 1e-6
    assert_in_delta(60 * (1000 + 500 + 150 + 200) / 1000.0, node('terrain_block', ground: m, bottom: -200)[:volume], 1e-6)
    assert_raises(CricketError) { node('terrain_block', ground: m, bottom: 1200) }
    outlines.each { |name, c| assert_solid node('terrain_block', ground: node('hills', outline: c, cells: 24))[:mesh], name }
    # Ground with a hole in it, and in two pieces.
    m = bumps(40_000.0, 12)
    ring = Mesh.new(m.verts, m.faces.each_index.reject { |i| c = m.face_center(i); c.x.between?(14_000, 26_000) && c.y.between?(14_000, 26_000) }.map { |i| m.faces[i] }).compact
    b = assert_solid(node('terrain_block', ground: ring, bottom: -9000)[:mesh])
    assert_equal 1, b.holes.size
    two = Mesh.join([m, m.transform(Xform.translate(V3[50_000, 0, 500]))])
    assert_solid node('terrain_block', ground: two, bottom: -9000)[:mesh]
    # A block can be used as ground again, and so can ground that lies upside down.
    assert_in_delta plan_area(m), plan_area(node('terrain_block', ground: m)[:mesh]), 1
    assert_in_delta plan_area(m), plan_area(m.flip), 1
  end

  def test_layers
    cone = land(40_000.0, 40_000.0, 80) { |x, y| [10_000 - Math.hypot(x - 20_000, y - 20_000), 0].max }
    o = node('terrain_layers', ground: cone, interval: 1000)
    assert_equal (1..9).map { |k| k * 1000.0 }, o[:heights]
    assert_equal o[:heights].size, o[:lines].size
    o[:lines].each_with_index do |row, k|
      assert_equal 1, row.size
      row[0].points.each { |p| assert_in_delta o[:heights][k], p.z, 1e-6 }
      r = 10_000 - o[:heights][k]
      assert_in_delta Math::PI * r * r, row[0].area.abs, 0.06 * Math::PI * r * r if r > 1500
    end
    assert_equal [5000.0], o[:main_lines].map { |c| c.points[0].z.round(3) }
    assert_equal 10, o[:plates].size
    o[:plates].each_with_index do |p, k|
      assert_solid p, "plate #{k}"
      assert_in_delta 1000 * (k.zero? ? 16e8 : o[:lines][k - 1][0].area.abs), p.volume, 2e6
      lo, hi = p.bounds
      assert_equal [(k - 1) * 1000, k * 1000], [lo.z.round, hi.z.round]
    end
    assert_empty node('terrain_layers', ground: cone, make_plates: false)[:plates]
  end

  def test_layers_cover_what_lies_above
    m = bumps(40_000.0, 36)
    net = Net.of(m)
    o = node('terrain_layers', ground: m, interval: 700, zero: 150)
    assert_equal 150, o[:heights].map { |h| h % 700 }.map(&:round).uniq[0]
    spots = Array.new(900) { |i| [(i % 30 * 1331) + 203.7, (i / 30 * 1331) + 311.3] }
    ([nil] + o[:heights]).each_with_index do |h, k|
      plates = o[:plates].each_index.select { |i| o[:plate_layers][i] == k }.map { |i| o[:plates][i] }
      plates.each { |p| assert_solid p, "layer #{k}" }
      next unless h

      tops = plates.map { |p| Net.of(p) }
      wrong = spots.count { |x, y| (net.height(x, y) >= h) != tops.any? { |t| t.height(x, y) } }
      assert_equal 0, wrong, "layer #{k}"
    end
    refute_empty node('terrain_layers', ground: land { 500 })[:plates]
    # Heights exactly at corners of the ground, where hills and hollows touch in a point.
    [[1, 1], [2, 3], [5, 7]].each do |a, b|
      chequers = land(20_000.0, 20_000.0, 20) { |x, y| 1000 * ((((x / 1000).round * a) + ((y / 1000).round * b)) % 3) }
      node('terrain_layers', ground: chequers, interval: 500)[:plates].each { |p| assert_solid p, "chequers #{a} #{b}" }
    end
    assert_raises(CricketError) { node('terrain_layers', ground: m, interval: 0.01) }
  end

  # ---- pads and roads --------------------------------------------------------------------

  # Volume between two grounds over the same land, by taking many heights.
  def sampled(before, after, size, n = 160)
    a = Net.of(before)
    b = Net.of(after)
    step = size / n.to_f
    up = down = 0.0
    n.times { |j| n.times { |i| d = b.height((i + 0.5) * step, (j + 0.5) * step) - a.height((i + 0.5) * step, (j + 0.5) * step); d.positive? ? up += d : down -= d } }
    [down * step * step / 1e9, up * step * step / 1e9]
  end

  def test_pad_on_flat_land
    m = land { 0 }
    tan = Math.tan(Math::PI / 4)
    [2000, -2000].each do |h|
      o = node('shape_ground', ground: m, pads: [pad(12_000, 14_000, 28_000, 24_000)], pad_heights: [h], side_slope: 45)
      assert_whole o[:terrain], 16e8
      # A block, half blocks along the sides and quarter cones at the corners.
      want = ((160e6 * 2000) + (52_000 * 2000 * 2000 / (2 * tan)) + (Math::PI * (2000**3) / (3 * tan * tan))) / 1e9
      dug, brought = h.positive? ? [0, want] : [want, 0]
      assert_in_delta brought, o[:fill], want * 0.01
      assert_in_delta dug, o[:cut], want * 0.01
      p = o[:pads][0]
      assert_in_delta 160e6, plan_area(p), 1
      assert p.verts.all? { |v| (v.z - h).abs < 1e-6 }
      # Flat triangles round the corners are a little steeper than the cone they stand for.
      slopes = node('terrain_analysis', ground: o[:terrain])[:slope].select { |s| s > 1 }
      assert_in_delta 45, slopes.min, 2
      assert_in_delta 45, slopes.sum / slopes.size, 3
    end
  end

  def test_volumes_are_exact
    m = bumps
    line = line([2000, 30_000, 0], [15_000, 26_000, 0], [28_000, 33_000, 0], [38_000, 28_000, 0])
    o = node('shape_ground', ground: m, pads: [pad(8000, 6000, 18_000, 15_000), star(5000, 3000, 6).transform(Xform.translate(V3[29_000, 12_000, 0]))], roads: [line], road_width: 3000)
    assert_whole o[:terrain], 16e8
    low = -20_000
    more = node('terrain_block', ground: o[:terrain], bottom: low)[:volume] - node('terrain_block', ground: m, bottom: low)[:volume]
    assert_in_delta more, o[:fill] - o[:cut], 1e-5
    cut, fill = sampled(m, o[:terrain], 40_000)
    assert_in_delta cut, o[:cut], cut * 0.02
    assert_in_delta fill, o[:fill], fill * 0.02
    net = Net.of(o[:terrain])
    assert_equal o[:terrain].faces.size, o[:change].size
    sum = o[:change].each_with_index.sum { |c, t| c * net.plan_area(t) } / 1e9
    assert_in_delta o[:fill] - o[:cut], sum, 1e-5
    parts = [o[:land], *o[:pads], o[:roads]].sum { |p| plan_area(p) }
    assert_in_delta 16e8, parts, 10
    o[:pads].zip(o[:pad_heights]).each { |p, h| assert p.verts.all? { |v| (v.z - h).abs < 1e-6 } }
  end

  def test_land_out_of_reach_stays
    m = bumps
    o = node('shape_ground', ground: m, pads: [pad(16_000, 16_000, 22_000, 22_000)], side_slope: 40)
    net = Net.of(m)
    slope = Math.tan(40 * Math::PI / 180)
    h = o[:pad_heights][0]
    outline = [[16_000, 16_000], [22_000, 16_000], [22_000, 22_000], [16_000, 22_000]].map { |l| l.map(&:to_f) }
    o[:terrain].verts.each do |p|
      was = net.height(p.x, p.y)
      d = Poly.inside_2d?(outline, p.x, p.y) ? 0 : Poly.distance_2d(outline, p.x, p.y)
      assert_in_delta was.clamp(h - (d * slope), h + (d * slope)), p.z, 130, "at #{p}" # corners are faceted
      assert_in_delta was, p.z, 1e-6 if d * slope > (was - h).abs + 100
    end
  end

  def test_balanced_pad_needs_no_earth
    tilted = land { |x, _| 0.2 * x }
    o = node('shape_ground', ground: tilted, pads: [pad(12_000, 14_000, 28_000, 24_000)])
    assert_in_delta 4000, o[:pad_heights][0], 1 # the middle of the pad, because both sides are alike
    assert_in_delta o[:cut], o[:fill], o[:cut] * 1e-6
    assert_operator o[:cut], :>, 0
    [bumps, node('hills', width: 40_000, depth: 40_000, cells: 50, size: 20_000, height: 6000)].each do |m|
      o = node('shape_ground', ground: m, pads: [ell(5000).transform(Xform.translate(V3[14_000, 13_000, 0]))])
      assert_in_delta o[:cut], o[:fill], [o[:cut] * 1e-3, 1e-3].max
    end
  end

  def test_roads
    o = node('shape_ground', ground: land { 0 }, roads: [line([5000, 20_000, 0], [35_000, 20_000, 0])], road_width: 4000)
    assert_in_delta 0, o[:cut] + o[:fill], 1e-9
    # A strip with a round end at both sides.
    assert_in_delta (30_000 * 4000) + (Math::PI * 2000 * 2000), plan_area(o[:roads]), 2e6
    m = land { |x, y| (0.3 * x) + (500 * Math.sin(y / 4000)) }
    o = node('shape_ground', ground: m, roads: [line([1000, 20_000, 0], [39_000, 22_000, 0])], road_width: 3000, steepest: 10)
    assert_in_delta 10, o[:road_climb], 0.01
    assert_whole o[:terrain], 16e8
    p = o[:road_lines][0].points
    assert(p.each_cons(2).all? { |a, b| (b.z - a.z).abs <= (0.1 * Math.hypot(b.x - a.x, b.y - a.y)) + 1e-6 })
    # The road is level from side to side.
    net = Net.of(o[:terrain])
    p[5..-6].each { |q| [-1300, 1300].each { |d| assert_in_delta q.z, net.height(q.x, q.y + d), 60 } }
    # Its own heights, and one that runs off the land.
    o = node('shape_ground', ground: land { 0 }, roads: [line([-9000, 20_000, 1000], [60_000, 20_000, 1000])], road_heights: 'drawn', road_width: 4000)
    assert_in_delta 40_000 * 4000, plan_area(o[:roads]), 1000
    assert o[:roads].verts.all? { |v| (v.z - 1000).abs < 1e-6 }
    assert_whole o[:terrain], 16e8
  end

  def test_roads_meet_pads_and_each_other
    m = land { |x, y| (0.05 * x) + (0.04 * y) }
    o = node('shape_ground', ground: m, pads: [pad(15_000, 15_000, 25_000, 25_000)], pad_heights: [2600],
                             roads: [line([20_000, 20_000, 0], [38_000, 20_000, 0]), line([32_000, 20_000, 0], [32_000, 38_000, 0])], road_width: 2000, steepest: 12)
    assert_empty @warnings
    a, b = o[:road_lines]
    assert_in_delta 2600, a.points.select { |p| p.x < 25_500 }.map(&:z).max, 1e-6
    assert_in_delta a.points.min_by { |p| (p.x - 32_000).abs }.z, b.points[0].z, 80
    assert_operator o[:road_climb], :<, 12.01
  end

  def test_pads_that_do_not_fit
    m = land { 0 }
    o = node('shape_ground', ground: m, pads: [pad(35_000, 0, 45_000, 9000), pad(5000, 5000, 9000, 9000)], pad_heights: [500, 700])
    assert_match(/Pad 1 reaches past/, @warnings.join)
    assert_nil o[:pads][0]
    assert_equal [nil, 700.0], o[:pad_heights]
    assert_raises(CricketError) { node('shape_ground', ground: m) }
    assert_raises(CricketError) { node('shape_ground', ground: m, pads: [pad(0, 0, 9, 9)] * 3, pad_heights: [1, 2]) }
    o = node('shape_ground', ground: m, pads: [pad(10_000, 10_000, 15_000, 15_000), pad(15_400, 10_000, 20_000, 15_000)], pad_heights: [0, 4000])
    assert_match(/steeper than asked/, @warnings.join)
    assert_whole o[:terrain], 16e8
    # Right up to the edge of the land, over existing points, and overlapping.
    o = node('shape_ground', ground: m, pads: [pad(0, 0, 10_000, 10_000), pad(5000, 5000, 20_000, 15_000)], pad_heights: [1000, 1000])
    assert_whole o[:terrain], 16e8
  end

  # ---- analysis and water ------------------------------------------------------------------

  def test_slope_and_direction
    { [0.1, 0] => 270, [-0.1, 0] => 90, [0, 0.1] => 180, [0, -0.1] => 0, [0.1, 0.1] => 225 }.each do |(a, b), way|
      o = node('terrain_analysis', ground: land(9000.0, 6000.0, 3) { |x, y| (a * x) + (b * y) })
      steep = Math.atan(Math.hypot(a, b)) * 180 / Math::PI
      o[:slope].each { |s| assert_in_delta steep, s, 1e-9 }
      o[:direction].each { |d| assert_in_delta 0, ((d - way + 180) % 360) - 180, 1e-6 }
      assert_in_delta steep, o[:average], 1e-9
      assert_in_delta 54, o[:plan_area], 1e-9
      assert_in_delta 54 / Math.cos(steep * Math::PI / 180), o[:area], 1e-9
    end
    m = bumps
    o = node('terrain_analysis', ground: m)
    assert_equal m.faces.size, o[:height].size
    refute_empty node('colour_faces', mesh: m, values: o[:slope])[:meshes]
    turned = node('terrain_analysis', ground: m, north: 30)[:direction]
    o[:direction].zip(turned).first(50).each { |a, b| assert_in_delta 0, ((b - a - 30 + 180) % 360) - 180, 1e-6 }
  end

  def test_water_runs_down
    o = node('water_path', ground: land { |x, _| 0.1 * x }, points: [[30_300, 12_345, 0], [99_000, 0, 0]])
    p = o[:paths][0].points
    assert(p.all? { |q| (q.y - 12_345).abs < 1e-3 })
    assert_in_delta 0, o[:ends][0].x, 1e-3
    assert_equal [false, nil], o[:hollow]
    assert_nil o[:paths][1]
    # Into the valley and along it.
    o = node('water_path', ground: land { |x, y| (0.3 * (x - 20_000).abs) + (0.05 * y) }, points: [[3300, 30_100, 0]])
    assert_in_delta 20_000, o[:ends][0].x, 1
    assert_in_delta 0, o[:ends][0].y, 1
    o = node('water_path', ground: land { |x, y| 0.1 * Math.hypot(x - 20_000, y - 20_000) }, points: [[3300, 30_100, 0], [20_000, 20_000, 0]])
    assert_equal [true, true], o[:hollow]
    assert_operator Math.hypot(o[:ends][0].x - 20_000, o[:ends][0].y - 20_000), :<, 1500
    m = node('hills', cells: 50, seed: 8, width: 40_000, depth: 40_000)
    net = Net.of(m)
    o = node('water_path', ground: m, points: Array.new(200) { |i| [(i * 7919) % 39_000 + 500, (i * 5557) % 39_000 + 500, 0] })
    o[:paths].compact.each do |c|
      assert(c.points.each_cons(2).all? { |a, b| b.z <= a.z + 1e-6 }, 'water runs up')
      c.points.each { |q| h = net.height(q.x, q.y) and assert_in_delta h, q.z, 0.01 }
    end
  end

  # ---- town --------------------------------------------------------------------------------

  def town_sites
    k = 1000
    { 'square' => pad(0, 0, 300 * k, 200 * k), 'l' => ell(120 * k), 'star' => star(200 * k, 90 * k, 5),
      'thin' => pad(0, 0, 400 * k, 24 * k), 'spike' => poly([0, 0], [400 * k, 0], [0, 60 * k]), 'round' => circle(130 * k, 40),
      'u' => poly([0, 0], [250 * k, 0], [250 * k, 200 * k], [190 * k, 200 * k], [190 * k, 60 * k], [70 * k, 70 * k], [60 * k, 210 * k], [0, 200 * k]) }
  end

  def total(curves) = curves.sum { |c| c.area.abs }
  def joined(curves) = node('outline_boolean', a: curves)[:area]

  def test_a_town_fills_its_site
    town_sites.each do |name, site|
      %w[organic grid].product([[0, 1], [1, 2], [0.5, 3]]).each do |pattern, (irregular, seed)|
        what = "#{name} #{pattern} #{seed}"
        o = node('streets_and_plots', site: site, pattern: pattern, irregular: irregular, seed: seed, parks: 0.1, kerb: 0, angle: seed * 10)
        area = site.area.abs
        filled = total(o[:plots]) + total(o[:greens]) + (o[:streets]&.area || 0) + o[:pavements].sum(&:area)
        assert_in_delta area, filled, area * 1e-6, "#{what}: the parts do not add up"
        assert_in_delta area, total(o[:blocks]) + (o[:streets]&.area || 0), area * 1e-6, what
        used = o[:plots] + o[:greens]
        assert_in_delta total(used), joined(used), area * 1e-6, "#{what}: plots overlap"
        assert_in_delta total(o[:blocks]), joined(o[:blocks]), area * 1e-6, "#{what}: blocks overlap"
        over = node('outline_boolean', a: used, b: o[:blocks], operation: 'difference')[:area]
        assert_operator over, :<, area * 1e-6, "#{what}: a plot leaves its block"
        assert_operator node('outline_boolean', a: o[:blocks], b: [site], operation: 'difference')[:area], :<, area * 1e-6, "#{what}: outside the site"
        assert_equal o[:plots].size, o[:fronts].size
        assert_equal o[:plots].size, o[:plot_blocks].size
        o[:plots].zip(o[:fronts], o[:plot_blocks]).each do |p, f, b|
          assert_operator Poly.distance_2d(flat(p), f.x, f.y), :<, 0.1, what
          assert Poly.inside_2d?(flat(o[:blocks][b]), *Poly.centroid_2d(flat(p))) || name != 'square', what
        end
        assert_in_delta 1 - (total(used) / area), o[:street_share], 1e-6
      end
    end
  end

  def test_grid_of_equal_blocks
    # 3 x 2 blocks of 100 x 60 m with 10 m streets, a pavement of 2 m and two rows of plots.
    o = node('streets_and_plots', site: pad(0, 0, 320_000, 130_000), pattern: 'grid', block_length: 100_000, block_depth: 60_000, street: 10_000, main_street: 10_000,
                                  pavement: 2000, corner: 0, plot_width: 24_000, irregular: 0)
    assert_equal 6, o[:blocks].size
    o[:blocks].each { |b| assert_in_delta 6e9, b.area.abs, 1 }
    assert_equal 6 * 2 * 4, o[:plots].size
    o[:plots].each { |p| assert_in_delta 24_000 * 28_000, p.area.abs, 1e5 }
    assert_equal 3, o[:street_lines].size
    assert_in_delta 130_000 + 130_000 + 320_000, o[:street_lines].sum(&:length), 1
    o[:pavements].each { |p| assert_solid p; assert_in_delta (6e9 - (96_000 * 56_000)) * 150, p.volume, 1e6 }
  end

  def test_town_streets_join_and_corners_are_round
    o = node('streets_and_plots', site: pad(0, 0, 300_000, 200_000), seed: 5)
    lines = o[:street_lines]
    lines.each_with_index do |l, i|
      [l.points[0], l.points[-1]].each do |p|
        at_edge = Poly.distance_2d([[0, 0], [300_000, 0], [300_000, 200_000], [0, 200_000]], p.x, p.y) < 1
        assert at_edge || lines.each_with_index.any? { |m, k| k != i && m.closest(p)[2] < 1 }, "street #{i} ends nowhere at #{p}"
      end
    end
    assert_operator o[:blocks].map { |b| b.points.size }.max, :>, 8
    assert_equal o[:plots].map(&:points), node('streets_and_plots', site: pad(0, 0, 300_000, 200_000), seed: 5)[:plots].map(&:points)
    assert_empty node('streets_and_plots', site: pad(0, 0, 300_000, 200_000), parks: 1)[:plots]
    tiny = node('streets_and_plots', site: rect(900, 600))
    assert_empty tiny[:plots]
    refute_empty tiny[:greens]
    assert_raises(CricketError) { node('streets_and_plots', site: poly([0, 0], [9000, 9000], [9000, 0], [0, 9000])) }
    assert_raises(CricketError) { node('streets_and_plots', site: pad(0, 0, 1e7, 1e7), block_length: 3000, block_depth: 3000) }
  end

  def shapes
    { 'plain' => pad(0, 0, 40_000, 35_000), 'slanted' => poly([0, 0], [38_000, 6000], [30_000, 40_000], [3000, 33_000]), 'l' => ell(24_000),
      'wedge' => poly([0, 0], [50_000, 0], [0, 40_000]), 'narrow' => pad(0, 0, 18_000, 45_000) }
  end

  def test_buildings_stay_on_their_plot
    shapes.each do |name, plot|
      room = Curve.new(plot.offset(-2000).points, closed: true)
      Town::KINDS.product([0, 0.5, 1]).each do |kind, tall|
        what = "#{kind} on #{name}, #{tall}"
        o = node('buildings_on_plots', plot: plot, kind: kind, tallness: tall, fewest: 1, most: 12, setback: 2000, floor_height: 3000, bay: 3000)
        refute_empty o[:masses], what
        o[:masses].each do |m|
          assert_solid m, what
          assert m.verts.all? { |v| Poly.inside_2d?(flat(plot), v.x, v.y) }, "#{what}: over the plot line"
        end
        assert o[:windows].verts.all? { |v| Poly.inside_2d?(flat(plot), v.x, v.y) }, "#{what}: a window over the plot line"
        body = o[:masses][0]
        assert body.verts.all? { |v| Poly.inside_2d?(flat(room), v.x, v.y) || Poly.distance_2d(flat(room), v.x, v.y) < 1 }, "#{what}: in the setback"
        assert_in_delta o[:floor_area] * 3, body.volume / 1e9, 1e-3, "#{what}: floor area"
        assert_in_delta o[:floor_area] / (plot.area.abs / 1e6), o[:area_ratio], 1e-6
        assert_equal o[:storeys], o[:floors].map { |c| c.points[0].z.round }.uniq.size, what
        assert_in_delta o[:storeys] * 3000, body.bounds[1].z, 1e-6
        ground = o[:floors].select { |c| c.points[0].z.abs < 1 }.map { |c| c.area.abs }.sort
        assert_in_delta o[:footprint], (ground[-1] - (ground.size > 1 ? ground[0] : 0)) / 1e6, 1e-3, what
        own = { bars: 'bar', courtyards: 'courtyard', towers: 'tower', stepped: 'stepped', houses: 'house' }.select { |port, _| o[port] }
        assert_equal [o[:types]], own.values
        assert_equal kind == 'house' && o[:types] == 'house', !o[:roofs].nil?
      end
    end
  end

  def test_building_kinds
    big = pad(0, 0, 60_000, 50_000)
    kinds = Town::KINDS.map { |k| node('buildings_on_plots', plot: big, kind: k, tallness: 1, most: 8)[:types] }
    assert_equal Town::KINDS, kinds
    # 55 x 45 m with wings of 12 m.
    yard = node('buildings_on_plots', plot: big, kind: 'courtyard', depth: 12_000)
    assert_in_delta (55 * 45) - (31 * 21), yard[:footprint], 1e-6
    bar = node('buildings_on_plots', plot: big, kind: 'bar', front: [30_000, 50_000, 0], tallness: 0, fewest: 3, floor_height: 3000)
    assert_in_delta 55 * 12, bar[:footprint], 1e-6
    assert_in_delta 47_500, bar[:bars].bounds[1].y, 1e-6 # along the street
    many = node('buildings_on_plots', plot: [big, shapes['narrow']] * 3, tallness: [0, 0.2, 0.4, 0.6, 0.8, 1], kind: 'bar', fewest: 2, most: 12)
    assert_equal [2, 4, 6, 8, 10, 12], many[:storeys]
    # Dropped on a slope: the base goes down to the lowest corner.
    slope = poly([0, 0, 0], [40_000, 0, 0], [40_000, 35_000, 3000], [0, 35_000, 3000])
    o = node('buildings_on_plots', plot: slope, kind: 'bar', tallness: 0, fewest: 2, floor_height: 3000)
    assert_equal [0, 9000], o[:bars].bounds.map { |p| p.z.round }
    o = node('buildings_on_plots', plot: pad(0, 0, 5000, 5000))
    assert_empty o[:masses]
    assert_match(/too small/, @warnings.join)
  end

  def test_speed
    m = Terrain.grid_net(0.0, 0.0, 1000.0, 1000.0, Terrain.hill_rows(100, 100, 40.0, 0.4, 0.5, 0.0, 3).map { |r| r.map { |z| z * 15_000 } }).mesh
    road = line(*Array.new(20) { |i| [1000 + (i * 5100), 70_000 + (9000 * Math.sin(i * 0.5)), 0] })
    a = ms { node('shape_ground', ground: m, pads: [pad(30_000, 25_000, 50_000, 40_000)], roads: [road]) }
    o = nil
    b = ms { o = node('streets_and_plots', site: pad(0, 0, 640_000, 480_000)) }
    b += ms { node('buildings_on_plots', plot: o[:plots], front: o[:fronts]) }
    puts "pads and road #{a.round} ms, town of #{o[:plots].size} plots #{b.round} ms"
    assert_operator o[:plots].size, :>, 380
    assert_operator a, :<, 8000 # 1.5 s on a quiet computer
    assert_operator b, :<, 8000 # 2 s
  end
end
