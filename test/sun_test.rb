# frozen_string_literal: true

require_relative 'solid_helper'

# Sun studies: positions against published values, sun hours against a plain ray test, shadows against
# exact areas and against counting points.
class SunTest < Minitest::Test
  include SolidHelper

  AMSTERDAM = { latitude: 52.4, longitude: 4.9, time_zone: 1 }.freeze
  # On the middle line of its time zone, so that the clock is only off by the equation of time.
  ZERO = { longitude: 0, time_zone: 0 }.freeze

  def ground(cells = 10, side = 10_000.0, height = nil)
    n = cells + 1
    verts = Array.new(n * n) { |k| x = side * (k % n) / cells; y = side * (k / n) / cells; V3.new(x, y, height ? height.(x, y) : 0) }
    Mesh.new(verts, Array.new(cells * cells) { |k| a = (k / cells * n) + (k % cells); [a, a + 1, a + n + 1, a + n] })
  end

  def block(x, y, w, d, h, z = 0) = Solids.box(Frame.new, x, x + w, y, y + d, z, z + h)

  # Highest the sun gets on a day, by looking every minute round noon.
  def noon(lat, month, day)
    place = Sun::Place.new(lat, 0.0, 0.0, 0.0)
    (690..750).map { |m| Sun.geometric(place, Sun.julian(2026, month, day), m / 60.0)[0] }.max
  end

  def test_nrel_example
    # Solar Position Algorithm (Reda, Andreas 2004), table A5.1: zenith 50.11162, azimuth 194.34024, declination -9.31434,
    # equation of time 14.641503 minutes, sunrise 6:12:43; sunset 17:20:19 belongs to the evening before.
    place = Sun::Place.new(39.742476, -105.1786, -7.0, 0.0)
    day = Sun.julian(2003, 10, 17)
    assert_in_delta 2_452_930.312847, day + ((12 + (30.5 / 60) + 7) / 24), 1e-5
    altitude, azimuth = Sun.position(place, day, 12 + (30.5 / 60))
    assert_in_delta 50.11162, 90 - altitude, 0.01
    assert_in_delta 194.34024, azimuth, 0.01
    dec, time = Sun.orbit(day + (19.508 / 24))
    assert_in_delta(-9.31434, dec, 0.01)
    assert_in_delta 14.6415, time, 0.02
    assert_in_delta 6 + (12.72 / 60), Sun.rise_and_set(place, day)[0], 1 / 60.0
    assert_in_delta 17 + (20.32 / 60), Sun.rise_and_set(place, day - 1)[1], 1 / 60.0
  end

  def test_known_days
    [-60, -23.4, 0, 30, 52.4].each do |lat|
      assert_in_delta 90 - (lat - 23.436).abs, noon(lat, 6, 21), 0.02, "June, latitude #{lat}"
      assert_in_delta 90 - (lat + 23.436).abs, noon(lat, 12, 21), 0.02, "December, latitude #{lat}"
      assert_in_delta 90 - lat.abs, noon(lat, 3, 20), 0.2, "equinox, latitude #{lat}"
    end
    times = (0...365).map { |d| Sun.orbit(Sun.julian(2026, 1, 1) + d + 0.5)[1] }
    assert_in_delta(-14.24, times.min, 0.05)
    assert_includes 40..42, times.index(times.min) # 11 February
    assert_in_delta 16.45, times.max, 0.06
    assert_includes 305..307, times.index(times.max) # 3 November
    # Greenwich, longest day of 2024: 4:43 to 21:21 summer time.
    rise, set = Sun.rise_and_set(Sun::Place.new(51.4779, 0.0, 1.0, 0.0), Sun.julian(2024, 6, 21))
    assert_in_delta 4 + (43 / 60.0), rise, 1.1 / 60
    assert_in_delta 21 + (21 / 60.0), set, 1.1 / 60
  end

  def test_sunrise_equation
    [[10, 2, 3], [45, 5, 1], [-35, 8, 12], [60, 10, 30]].each do |lat, month, day|
      place = Sun::Place.new(lat, 0.0, 0.0, 0.0)
      jd = Sun.julian(2026, month, day)
      dec = Sun.orbit(jd + 0.5)[0]
      # cos(half a day) = (sin(-0.833) - sin(lat) sin(dec)) / (cos(lat) cos(dec))
      half = Math.acos((Math.sin(-0.833 * Sun::D) - (Math.sin(lat * Sun::D) * Math.sin(dec * Sun::D))) / (Math.cos(lat * Sun::D) * Math.cos(dec * Sun::D))) / Sun::D / 15
      rise, set = Sun.rise_and_set(place, jd)
      assert_in_delta 2 * half, set - rise, 0.02
    end
    assert_equal [nil, nil], Sun.rise_and_set(Sun::Place.new(80.0, 0.0, 0.0, 0.0), Sun.julian(2026, 6, 21))
    assert_equal [nil, nil], Sun.rise_and_set(Sun::Place.new(80.0, 0.0, 0.0, 0.0), Sun.julian(2026, 12, 21))
  end

  def test_position_node
    o = node('sun_position', latitude: 45, **ZERO, month: 3, day: 20, hour: [6, 9, 12, 15, 18, 0])
    assert_equal [true, true, true, false], o[:up].values_at(1, 2, 3, 5)
    assert_in_delta 180, o[:azimuth][2], 4
    assert_in_delta 90, o[:azimuth][0], 3
    o[:to_sun].zip(o[:direction], o[:altitude], o[:azimuth]).each do |to, along, altitude, azimuth|
      assert_in_delta 1, to.length, 1e-9
      assert_in_delta 0, (to + along).length, 1e-12
      assert_in_delta altitude, Math.asin(to.z) * 180 / Math::PI, 1e-6
      assert_in_delta azimuth, (Math.atan2(to.x, to.y) * 180 / Math::PI) % 360, 1e-6
    end
    # Summer time: 13:00 is 12:00 in winter time.
    assert_in_delta 0, node('sun_position', **AMSTERDAM, hour: 13, daylight_saving: true)[:to_sun].distance(node('sun_position', **AMSTERDAM, hour: 12)[:to_sun]), 1e-9
    # North turned a quarter anticlockwise points along -X.
    a = node('sun_position', **AMSTERDAM, hour: 9)[:to_sun]
    b = node('sun_position', **AMSTERDAM, hour: 9, north: 90)[:to_sun]
    assert_in_delta 0, b.distance(V3.new(-a.y, a.x, a.z)), 1e-9
    node('sun_position', month: 2, day: 31)
    assert_match(/February has 28 days/, @warnings.join)
    node('sun_position', longitude: -74, time_zone: 1)
    assert_match(/does not fit/, @warnings.join)
    node('sun_position', longitude: 179, time_zone: -12)
    assert_empty @warnings
    assert_nil node('sun_position', latitude: 80, **ZERO)[:sunrise]
    [-90, 90].each { |lat| assert_in_delta 23.44, node('sun_position', latitude: lat, **ZERO, month: lat.positive? ? 6 : 12)[:altitude], 0.1 }
  end

  def test_path
    o = node('sun_path', **AMSTERDAM, radius: 5000, centre: [100, 200, 300])
    assert_equal [3, 4, 37], [o[:seasons].size, o[:months].size, o[:compass].size]
    assert_equal o[:labels].size, o[:label_planes].size
    at = V3.new(100, 200, 300)
    [*o[:seasons], *o[:months], *o[:hours]].each do |c|
      assert c.points.all? { |p| (p.distance(at) - 5000).abs < 1e-6 && p.z > 299.9 }
      next if c.closed

      assert_in_delta 300, c.points[0].z, 1
      assert_in_delta 300, c.points[-1].z, 1
    end
    # Points of the diagram agree with the position node.
    sun = at + (node('sun_position', **AMSTERDAM, month: 6, day: 21, hour: 15)[:to_sun] * 5000)
    assert_operator o[:seasons][2].points.map { |p| p.distance(sun) }.min, :<, 5000 * Math::PI / 96
    flat = node('sun_path', **AMSTERDAM, radius: 5000, projection: 'flat')
    assert flat[:seasons].flat_map(&:points).all? { |p| p.z.abs < 1e-6 && p.length < 5000.001 }
  end

  def test_path_near_the_poles
    june = node('sun_path', latitude: 75, **ZERO)[:seasons]
    assert_equal [true], june.map(&:closed).select(&:itself), 'the sun stays up in June'
    assert_equal 2, june.size, 'and down in December'
    [-90, -66.6, 0, 66.6, 90].each do |lat|
      o = node('sun_path', latitude: lat, **ZERO)
      assert o.values_at(:seasons, :months, :hours).flatten.all? { |c| c.points.all?(&:finite?) && c.points.size > 1 }, "latitude #{lat}"
    end
  end

  def test_open_ground_gets_all_sun
    o = node('sun_hours', mesh: ground(4), **AMSTERDAM, step: 10)
    assert_equal 16, o[:hours].size
    assert_in_delta 12.1, o[:possible], 0.2
    assert(o[:hours].all? { |h| (h - o[:possible]).abs < 1e-9 })
    assert(o[:share].all? { |s| (s - 1).abs < 1e-9 })
    assert_in_delta o[:possible], o[:average], 1e-9
    assert_equal [o[:hours].min, o[:hours].max], [o[:smallest], o[:largest]]
    june = node('sun_hours', mesh: ground(1), **AMSTERDAM, months: [6], step: 5)[:possible]
    december = node('sun_hours', mesh: ground(1), **AMSTERDAM, months: [12], step: 5)[:possible]
    assert_in_delta 16.7, june, 0.2
    assert_in_delta 7.7, december, 0.2
    both = node('sun_hours', mesh: ground(1), **AMSTERDAM, months: [6, 12], step: 5)
    assert_in_delta (june + december) / 2, both[:average], 1e-9, 'average for one day'
    assert_in_delta 2, node('sun_hours', mesh: ground(1), **AMSTERDAM, from: 11, to: 13, step: 7)[:average], 1e-9
  end

  def test_sides_of_a_box
    box = block(0, 0, 1000, 1000, 1000)
    o = node('sun_hours', mesh: box, latitude: 50, **ZERO, days: [20], step: 5)
    by = o[:normals].zip(o[:hours]).to_h { |n, h| [[n.x.round, n.y.round, n.z.round], h] }
    assert_equal 0, by[[0, 0, -1]]
    assert_in_delta o[:possible], by[[0, 0, 1]], 0.2
    assert_in_delta o[:possible], by[[0, -1, 0]], 0.3
    assert_in_delta 0, by[[0, 1, 0]], 0.3
    assert_in_delta 6, by[[1, 0, 0]], 0.3
    assert_in_delta 6, by[[-1, 0, 0]], 0.3
    # Below the equator the north side is the sunny one.
    south = node('sun_hours', mesh: box, latitude: -40, **ZERO, months: [6], step: 15)
    assert_equal 0, south[:normals].zip(south[:hours]).find { |n, _| n.y < -0.9 }[1]
  end

  def test_wall_by_hand
    # A long wall 3 m high, 3 m south of the point: the sun reaches it when its height in the north-south plane is over 45 degrees.
    wall = block(-1e6, -3010, 2e6, 10, 3000)
    [35, 45, 52].each do |lat|
      o = node('sun_hours', points: [[0, 0, 0]], obstacles: [wall], latitude: lat, **ZERO, months: [5], step: 4)
      sky = node('sun_hours', points: [[0, 0, 0]], latitude: lat, **ZERO, months: [5], step: 4)[:to_sun]
      expect = sky.count { |s| s.y >= 0 || s.z > -s.y }
      assert_in_delta expect * 4 / 60.0, o[:hours][0], 0.08
    end
  end

  # Moeller-Trumbore, one ray against one triangle.
  def struck?(p, d, a, b, c)
    e = b - a
    f = c - a
    h = d.cross(f)
    det = e.dot(h)
    return false if det.abs < 1e-12

    s = p - a
    u = s.dot(h) / det
    q = s.cross(e)
    v = d.dot(q) / det
    u >= 0 && v >= 0 && u + v <= 1 && f.dot(q) / det > 1e-6
  end

  def test_against_plain_rays
    r = Random.new(7)
    hills = ground(12, 12_000.0, ->(x, y) { 1500 * Math.sin(x / 1900.0) * Math.cos(y / 2300.0) })
    blocks = Array.new(5) { block(r.rand(10_000), r.rand(10_000), 500 + r.rand(2000), 500 + r.rand(2000), 1000 + r.rand(4000), -1500) }
    ball = Mesh.join([node('geodesic_sphere', radius: 1200, detail: 2)].flatten).transform(Xform.translate(V3.new(6000, 6000, 5000)))
    sheet = Curve.new([[1000, 1000], [4000, 1500], [2500, 4000]].map { |x, y| V3.new(x, y, 3500) }, closed: true).to_mesh
    [[hills, [*blocks, ball, sheet]], [ball, [*blocks, sheet]], [node('torus', radius: 10_000, tube_radius: 2500, segments: 20, sides: 10), []]].each do |mesh, others|
      o = node('sun_hours', mesh: mesh, obstacles: others, **AMSTERDAM, months: [5], step: 120)
      each = o[:possible] / o[:to_sun].size
      tris = [mesh, *others].flat_map { |m| m.triangles.map { |t| m.points_of(t) } }
      wrong = 0
      o[:points].each_with_index do |p, i|
        n = o[:normals][i]
        from = p + n
        plain = o[:to_sun].count { |s| n.dot(s) > 1e-3 && tris.none? { |a, b, c| struck?(from, s, a, b, c) } }
        wrong += (plain - (o[:hours][i] / each)).abs.round
      end
      assert_operator wrong, :<=, o[:points].size * o[:to_sun].size / 1000, 'differs from the plain ray test'
      assert_operator o[:smallest], :<, o[:largest]
    end
  end

  def test_sun_hours_choices
    under = Curve.new([[-1000, -1000], [1000, -1000], [1000, 1000], [-1000, 1000]].map { |x, y| V3.new(x, y, 100) }, closed: true).to_mesh
    assert_equal [0.0], node('sun_hours', points: [[0, 0, 0]], obstacles: [under], **AMSTERDAM, from: 11, to: 14)[:hours]
    down = Mesh.new(ground(2).verts, ground(2).faces.map(&:reverse))
    assert_equal 0, node('sun_hours', mesh: down, **AMSTERDAM)[:largest]
    assert_match(/Both sides/, @warnings.join)
    assert_operator node('sun_hours', mesh: down, **AMSTERDAM, both_sides: true)[:smallest], :>, 11
    o = node('sun_hours', points: [[0, 0, 0], [0, 0, 0]], normals: [[0, -5, 0], [0, 1, 0]], **AMSTERDAM, months: [12])
    assert_operator o[:hours][0], :>, 7
    assert_equal 0, o[:hours][1]
    assert_operator node('sun_hours', points: [[0, 0, 0]], **AMSTERDAM, lowest: 20)[:possible], :<, 9
    night = node('sun_hours', points: [[0, 0, 0]], **AMSTERDAM, from: 0, to: 3)
    assert_equal [0.0, 0.0], [night[:hours][0], night[:share][0]]
    assert_match(/not up/, @warnings.join)
    [{ mesh: under, points: [[0, 0, 0]] }, {}, { mesh: under, from: 12, to: 12 }, { mesh: under, months: [13] }, { mesh: under, days: [0] }, { mesh: under, months: [] },
     { points: [[0, 0, 0]] * 3, normals: [[0, 0, 1]] * 2 }, { points: [[0, 0, 0]], normals: [[0, 0, 0]] }, { mesh: under, months: (1..12).to_a, days: (1..28).to_a, step: 5 }].each do |bad|
      assert_raises(CricketError, bad.keys.inspect) { node('sun_hours', **bad) }
    end
  end

  def test_middle_lies_on_the_face
    o = node('sun_hours', mesh: ell.to_mesh, **AMSTERDAM)
    assert ell.contains?(o[:points][0])
  end

  def test_too_much_work_stops
    old = Sun::LIMIT
    Sun.send(:remove_const, :LIMIT)
    Sun.const_set(:LIMIT, 0.0)
    e = assert_raises(CricketError) { node('sun_hours', mesh: ground(8), obstacles: [block(0, 0, 9, 9, 9)], step: 5) }
    assert_match(/too much work: 64 places/, e.message)
    assert_raises(CricketError) { node('shadow', meshes: [block(0, 0, 9, 9, 9)]) }
  ensure
    Sun.send(:remove_const, :LIMIT)
    Sun.const_set(:LIMIT, old)
  end

  def test_shadow_of_a_box
    [[1, 1, -1], [0.3, -2, -1.5], [0, 0, -1], [-5, 0.2, -0.4]].each do |l|
      o = node('shadow', meshes: [block(200, 100, 1000, 600, 2000)], light: l, lift: 0)
      sx = (l[0] / -l[2].to_f).abs * 2000
      sy = (l[1] / -l[2].to_f).abs * 2000
      # What a block sweeps: its foot, and one strip for each pair of sides.
      assert_in_delta ((1000 * 600) + (sx * 600) + (sy * 1000)) / 1e6, o[:area], 1e-4
      assert_equal 1, o[:outlines].size
      assert_in_delta o[:area] * 1e6, o[:mesh].area, 50
      assert(o[:mesh].faces.each_index.all? { |f| o[:mesh].face_normal(f).z > 0.999 })
      assert o[:mesh].verts.all? { |p| p.z.abs < 1e-6 }
    end
  end

  def test_shadow_shapes
    s = Math.sin(40 * Sun::D)
    ball = node('geodesic_sphere', radius: 1000, detail: 8).transform(Xform.translate(V3.new(0, 0, 3000)))
    light = V3.new(Math.cos(40 * Sun::D), 0, -s)
    assert_in_delta Math::PI / s, node('shadow', meshes: [ball], light: light)[:area], 0.03
    ring = node('shadow', meshes: [node('torus')], light: [0, 0, -1])
    assert_equal [1, 1], [ring[:outlines].size, ring[:holes][0].size]
    assert_equal 1, ring[:mesh].holes.size
    # Two far apart, and one that hides inside the shadow of another.
    two = node('shadow', meshes: [block(0, 0, 100, 100, 100), block(900, 0, 100, 100, 100)], light: [0, 1, -1], lift: 0)
    assert_equal 2, two[:outlines].size
    assert_in_delta 0.04, two[:area], 1e-6
    one = node('shadow', meshes: [block(0, 0, 100, 100, 100), block(0, 0, 100, 100, 50)], light: [0, 1, -1], lift: 0)
    assert_in_delta 0.02, one[:area], 1e-6
    # A single sheet, whichever way it faces.
    sheet = rect(1000, 600, 500).to_mesh
    [sheet, Mesh.new(sheet.verts, sheet.faces.map(&:reverse))].each { |m| assert_in_delta 0.6, node('shadow', meshes: [m], light: [2, 1, -1])[:area], 1e-6 }
    # Only what stands above the plane counts.
    half = node('shadow', meshes: [block(0, 0, 100, 100, 200, -100)], light: [0, 1, -1], lift: 0)
    assert_in_delta 0.02, half[:area], 1e-6
    assert_nil node('shadow', meshes: [block(0, 0, 100, 100, 50, -100)])[:mesh]
    assert_match(/above the plane/, @warnings.join)
  end

  def test_shadow_against_counting
    r = Random.new(11)
    shapes = Array.new(14) { block(r.rand(6000), r.rand(6000), 300 + r.rand(1500), 300 + r.rand(1500), 300 + r.rand(2500), r.rand(3) * 700) }
    shapes << node('torus').transform(Xform.translate(V3.new(3000, 3000, 4000)))
    light = V3.new(0.8, -0.5, -0.7).normalize
    o = node('shadow', meshes: shapes, light: light, lift: 0)
    joined = node('shadow', meshes: [Mesh.join(shapes)], light: light, lift: 0)
    assert_in_delta o[:area], joined[:area], 1e-4, 'one mesh or many'
    tris = shapes.flat_map { |m| m.triangles.map { |t| m.points_of(t) } }
    lo, hi = Mesh.bounds_of(o[:mesh].verts)
    wrong = 200.times.count do
      p = V3.new(lo.x + (r.rand * (hi.x - lo.x)), lo.y + (r.rand * (hi.y - lo.y)), 0)
      drawn = o[:outlines].zip(o[:holes]).any? { |c, hs| c.contains?(p) && hs.none? { |h| h.contains?(p) } }
      drawn != tris.any? { |a, b, c| struck?(p, -light, a, b, c) }
    end
    assert_equal 0, wrong
  end

  def test_shadows_of_a_day
    suns = node('sun_position', **AMSTERDAM, hour: [2, 10, 12, 16])
    o = node('shadow', meshes: [[block(0, 0, 1000, 1000, 3000)]], light: suns[:direction])
    assert_nil o[:mesh][0]
    assert_match(/sun is down/, @warnings.join)
    assert_operator o[:area][1], :>, o[:area][2]
    tilted = node('shadow', meshes: [ground(1)], light: [0, 0, -1], plane: { 'origin' => [0, 0, -500], 'normal' => [0, 1, 1] })
    assert_in_delta 0.0, tilted[:outlines][0].points.map { |p| p.y + p.z + 500 - (10 * Math.sqrt(2)) }.map(&:abs).max, 1e-6
    [{ meshes: [] }, { meshes: [Mesh.new([], [])] }, { meshes: [ground(1)], light: [0, 0, 0] }].each { |bad| assert_raises(CricketError) { node('shadow', **bad) } }
  end

  def test_colour_faces
    mesh = ground(10)
    o = node('colour_faces', mesh: mesh, values: (0...100).to_a, unit: 'hours')
    assert_equal 10, o[:meshes].size
    assert_equal 100, o[:meshes].sum { |m| m.faces.size }
    assert_in_delta mesh.area, o[:meshes].sum(&:area), 1
    assert_equal 10, o[:meshes].map(&:color).uniq.size
    assert_equal o[:meshes].map(&:color), o[:key].map(&:color)
    assert_equal 100, o[:colours].size
    assert_operator o[:key_text].size, :>, 6
    assert o[:key].flat_map(&:verts).all? { |p| p.y.negative? && p.x.between?(0, 10_000) }
    # Outside the limits goes to the ends; one value for all gets the middle colour.
    assert_equal 2, node('colour_faces', mesh: mesh, values: [-50] * 50 + [500] * 50, low: 0, high: 10)[:meshes].size
    assert_equal 1, node('colour_faces', mesh: mesh, values: [3] * 100)[:meshes].size
    plate = node('perforate', boundary: rect, holes: [circle(50, 24, [200, 200, 0])])[:mesh]
    parts = node('colour_faces', mesh: plate, values: (0...plate.faces.size).to_a)[:meshes]
    assert_in_delta plate.area, parts.sum(&:area), 1
    [{ values: [1, 2] }, { values: [1] * 100, low: 5, high: 2 }, { values: [1] * 100, palette: 'custom', colours: [] }].each do |bad|
      assert_raises(CricketError) { node('colour_faces', mesh: mesh, **bad) }
    end
    assert_equal %w[0 5 10], SunNodes.numbers([0.0, 5.0, 10.0])
    assert_equal %w[0.0 2.5 5.0], SunNodes.numbers([0.0, 2.5, 5.0])
  end
end
