# frozen_string_literal: true

require_relative 'solid_helper'

# Beta structure nodes against textbook answers. Everything within 0.1 percent.
class StructureTest < Minitest::Test
  include SolidHelper

  E = 210_000.0
  G = 81_000.0

  def v(x, y = 0, z = 0) = Cricket::V3.new(x, y, z)
  def sec(shape = 'round tube', width = 100, **o) = node('section', shape: shape, width: width, **o)
  def run_frame(lines, **o) = node('analyse_frame', lines: lines, own_weight: false, **o)
  def near(want, got, what = nil, part = 1e-3) = assert_in_delta(want, got, [want.abs * part, 1e-9].max, what)
  def z_of(list) = list.map(&:z)

  def refused(match, lines, **o)
    e = assert_raises(Cricket::CricketError) { run_frame(lines, **o) }
    assert_match match, e.message
    e.message
  end

  # ---- sections --------------------------------------------------------

  def test_sections
    s = sec('round tube', 114.3, thickness: 5)
    near 1717, s[:area], 'EN 10210 table'
    near 256.92e4, s[:inertia]
    near 13.48, s[:weight]
    s = sec('square tube', 100, height: 200, thickness: 8)
    near 2 * 8 * (100 + 200 - 16), s[:area]
    near ((100 * 200**3) - (84 * 184**3)) / 12.0, s[:inertia]
    s = sec('rectangle', 100, height: 300, material: 'timber C24')
    near 225e6, s[:inertia]
    near 25e6, s[:inertia_sideways]
    near 12.6, s[:weight]
    near 0.263 * 300 * (100**3), s[:section].j, 'torsion of 3:1', 2e-3
    near 0.1406 * (100**4), sec('rectangle', 100)[:section].j, 'torsion of a square', 2e-3
    s = sec('I-beam', 100, height: 200, thickness: 5.6, flange: 8.5) # IPE 200 without its round corners
    near 1846e4, s[:inertia], nil, 1e-2
    near 142e4, s[:inertia_sideways], nil, 1e-2
    near Math::PI * 2500, sec('solid round', 100)[:area]
    Cricket::Structure::Section::KINDS.each do |k|
      o = sec(k, 80, height: 120, thickness: 6)
      assert_solid node('extrude', curve: o[:outline], direction: v(0, 0, 100)), k
    end
  end

  def test_sections_refuse_nonsense
    [{ width: 0 }, { width: -5 }, { thickness: 60 }, { thickness: 0 }, { material: 'custom' }, { stiffness: -1 }, { width: 1e9 }, { height: 0, shape: 'rectangle' },
     { shape: 'I-beam', flange: 50 }, { shape: 'I-beam', width: 3 }, { width: 1e-90, shape: 'solid round' }, { strength: 1e300 }].each do |o|
      e = assert_raises(Cricket::CricketError, o.inspect) { node('section', **o) }
      assert_operator e.message.size, :>, 20
    end
    s = node('section', material: 'custom', stiffness: 1000, strength: 10, density: 500)[:section]
    assert_equal 'round tube 100 x 5 mm, custom', s.inspect
  end

  # ---- beams -----------------------------------------------------------

  def test_cantilever_with_end_load
    s = sec
    r = run_frame([line([0, 0, 0], [3000, 0, 0])], sections: [s[:section]], supports: [v(0)], support_type: ['fixed'], load_points: [v(3000)], forces: [v(0, 0, -2)])
    near 2000 * (3000.0**3) / (3 * E * s[:inertia]), r[:largest_movement]
    near(-r[:largest_movement], r[:movements][1].z)
    near 6, r[:moment][0]
    near 6e6 / (s[:inertia] / 50), r[:stress][0]
    near 6e6 / (s[:inertia] / 50) / 235 * 100, r[:use][0]
    near 2, r[:reactions][0].z
    assert_in_delta 0, r[:axial][0], 1e-9
  end

  def test_cantilever_with_own_weight
    s = sec('rectangle', 80, height: 240, material: 'glulam GL24h')
    r = node('analyse_frame', lines: [line([0, 0, 0], [0, 4000, 0])], sections: [s[:section]], supports: [v(0)], support_type: ['fixed'])
    w = 0.08 * 0.24 * 420 * 9.81 / 1000 # kN/m
    near w * (4000.0**4) / (8 * 11_500 * s[:inertia]), r[:largest_movement]
    near w * 16 / 2, r[:moment][0]
    near w * 4, r[:reactions][0].z
    near 0.08 * 0.24 * 420 * 4, r[:weight]
  end

  def test_simply_supported_beam
    s = sec('I-beam', 100, height: 200, thickness: 6, flange: 9)
    [['pinned'], %w[pinned sliding]].each do |kinds|
      r = run_frame([line([0, 0, 500], [6000, 0, 500])], sections: [s[:section]], supports: [v(0, 0, 500), v(6000, 0, 500)], support_type: kinds, line_load: [5])
      near 5 * 5 * (6000.0**4) / (384 * E * s[:inertia]), r[:largest_movement], kinds.inspect
      near 5 * 36 / 8.0, r[:moment][0]
      z_of(r[:reactions]).each { |z| near 15, z }
      assert_match(/held sideways/, r[:summary])
    end
  end

  def test_a_load_halfway_cuts_the_beam
    s = sec
    r = run_frame([line([0, 0, 0], [4000, 3000, 0])], sections: [s[:section]], supports: [v(0), v(4000, 3000)], load_points: [v(2000, 1500)], forces: [v(0, 0, -3)])
    near 3000 * (5000.0**3) / (48 * E * s[:inertia]), r[:largest_movement]
    near 3 * 5 / 4.0, r[:moment].max
    assert_equal [0, 0], r[:line_index]
  end

  def test_clamped_and_propped_beams
    s = sec
    beam = [line([0, 0, 0], [6000, 0, 0])]
    r = run_frame(beam, sections: [s[:section]], supports: [v(0), v(6000)], support_type: ['fixed'], line_load: [4])
    near 4 * (6000.0**4) / (384 * E * s[:inertia]), r[:largest_movement]
    near 4 * 36 / 12.0, r[:moment][0]
    r = run_frame(beam, sections: [s[:section]], supports: [v(0), v(6000)], support_type: %w[fixed sliding], line_load: [4])
    near 5 * 4 * 6 / 8.0, r[:reactions][0].z
    near 3 * 4 * 6 / 8.0, r[:reactions][1].z
    near 4 * 36 / 8.0, r[:moment][0]
    near 4 * (6000.0**4) / (184.6 * E * s[:inertia]), r[:largest_movement], 'propped'
  end

  def test_pull_and_sideways_bending
    s = sec('rectangle', 50, height: 150, material: 'steel S355')
    r = run_frame([line([0, 0, 0], [2000, 0, 0])], sections: [s[:section]], supports: [v(0)], support_type: ['fixed'], load_points: [v(2000)], forces: [v(30, 1, 0)])
    near 30, r[:axial][0]
    near 30_000 * 2000 / (E * 7500), r[:movements][1].x
    near 1000 * (2000.0**3) / (3 * E * s[:inertia_sideways]), r[:movements][1].y
    near (30_000 / 7500.0) + (2e6 / (s[:inertia_sideways] / 25)), r[:stress][0]
  end

  # A crank: bending of both arms and twist of the first.
  def test_torsion
    s = sec
    i = s[:inertia]
    r = run_frame([line([0, 0, 0], [3000, 0, 0], [3000, 800, 0])], sections: [s[:section]], supports: [v(0)], support_type: ['fixed'], load_points: [v(3000, 800)], forces: [v(0, 0, -1)])
    want = (1000 * (3000.0**3) / (3 * E * i)) + (1000 * (800.0**3) / (3 * E * i)) + (1000 * 800.0 * 800 * 3000 / (G * 2 * i))
    near(-want, r[:movements][2].z)
  end

  # Two equal spans: the middle support takes 1.25 w l and the beam bends most above it.
  def test_beam_over_three_supports
    s = sec
    r = run_frame([line([0, 0, 0], [8000, 0, 0])], sections: [s[:section]], supports: [v(0), v(4000), v(8000)], line_load: [3])
    [0.375, 1.25, 0.375].zip(r[:held].zip(r[:reactions]).sort_by { |p, _| p.x }) { |k, (_, f)| near k * 3 * 4, f.z }
    r[:moment].each { |m| near 3 * 16 / 8.0, m }
    near 3 * (4000.0**4) / (184.6 * E * s[:inertia]), r[:largest_movement]
  end

  # A rafter on hinges with a loose foot: it bends as its level shadow, and the load along it pushes.
  def test_sloping_beam
    s = sec
    r = run_frame([line([0, 0, 0], [4000, 0, 3000])], sections: [s[:section]], supports: [v(0), v(4000, 0, 3000)], support_type: %w[pinned sliding], line_load: [2])
    near 2 * 5 * 4 / 8.0, r[:moment][0]
    z_of(r[:reactions]).each { |z| near 5, z }
    near(-5 * 0.6, r[:axial].min)
  end

  # An even load downwards and a push sideways at a quarter: the most stress is neither in the middle nor at the push.
  def test_bending_two_ways_at_once
    ['rectangle', 'round tube'].each do |kind|
      s = sec(kind, 60, height: 120, thickness: 4)
      wy = s[:section].wy
      wz = s[:section].wz
      l = 4000.0
      r = run_frame([line([0, 0, 0], [l, 0, 0])], sections: [s[:section]], supports: [v(0), v(l)], line_load: [4], load_points: [v(1000)], forces: [v(0, 3, 0)])
      m = ->(x) { [4 * x * (l - x) / 2, x < 1000 ? 3000 * 0.75 * x : 3000 * 0.25 * (l - x)] }
      want = (0..4000).map { |x| a, b = m.(x.to_f); kind == 'rectangle' ? (a / wy) + (b / wz) : Math.sqrt((a * a) + (b * b)) / wy }.max
      near want, r[:stress].max, kind
    end
  end

  def test_bars_between_hinges_still_bend
    s = sec
    r = run_frame([line([0, 0, 0], [5000, 0, 0])], sections: [s[:section]], joints: 'pinned', supports: [v(0), v(5000)], line_load: [2])
    near 2 * 25 / 8.0, r[:moment][0]
    near 5 * 2 * (5000.0**4) / (384 * E * s[:inertia]), r[:largest_movement]
  end

  # Forces and turning of loads and supports cancel, added up from the outputs only.
  def test_everything_is_in_balance
    lines = [line([0, 0, 0], [0, 0, 3000], [4000, 500, 3500], [4000, 500, 0]), line([4000, 500, 3500], [4500, 4000, 3000], [4500, 4000, 0]), line([0, 0, 3000], [4500, 4000, 3000])]
    push = { v(4000, 500, 3500) => v(4, -3, -10), v(4500, 4000, 3000) => v(0, 2, -6) }
    r = run_frame(lines, load_points: push.keys, forces: push.values, line_load: [1, 2, 0.5])
    w = [1, 2, 0.5]
    loads = push.to_a + r[:lines].zip(r[:line_index]).map { |c, i| [c.points[0].lerp(c.points[1], 0.5), v(0, 0, -w[i] * c.length / 1000)] }
    all = loads + r[:held].zip(r[:reactions])
    assert_operator loads.sum(v(0)) { |_, f| f }.length, :>, 20
    assert_operator all.sum(v(0)) { |_, f| f }.length, :<, 1e-6
    assert_operator all.sum(v(0)) { |p, f| p.cross(f) }.length, :<, 1e-3
  end

  # ---- frames ----------------------------------------------------------

  # Kleinlogel, fixed feet, push at the top corner; and hinged feet with an even load on the beam.
  def test_portal_frame
    h = 6000.0
    l = 9000.0
    col = sec('square tube', 80, height: 100, thickness: 5)
    beam = sec('square tube', 80, height: 120, thickness: 5)
    legs = [line([0, 0, 0], [0, 0, h]), line([l, 0, 0], [l, 0, h]), line([0, 0, h], [l, 0, h])]
    set = [col, col, beam].map { |s| s[:section] }
    k = beam[:inertia] / col[:inertia] * h / l
    r = run_frame(legs, sections: set, support_type: ['fixed'], load_points: [v(0, 0, h)], forces: [v(2, 0, 0)])
    foot = 2 * h / 2 * ((3 * k) + 1) / ((6 * k) + 1) / 1000
    near foot, r[:moment][0], 'foot moment'
    near 1, r[:reactions][0].x.abs, 'half the push each', 2e-3
    near(-(2 * h * 3 * k / ((6 * k) + 1) / l), r[:reactions][0].z, 'uplift')
    r = run_frame(legs, sections: set, line_load: [0, 0, 3])
    thrust = 3 * l * l / (4 * h * ((2 * k) + 3)) / 1000
    near thrust, r[:reactions][0].x, 'thrust'
    near thrust * h / 1000, r[:moment][0], 'corner moment'
    near 13.5, r[:reactions][0].z
  end

  def test_portal_frame_turned_stands_the_same
    lines = [line([0, 0, 0], [0, 0, 3000]), line([5000, 0, 0], [5000, 0, 3000]), line([0, 0, 3000], [5000, 0, 3000]), line([5000, 0, 3000], [5000, 4000, 3000], [5000, 4000, 0])]
    set = [sec('I-beam', 100, height: 200)[:section]]
    a = node('analyse_frame', lines: lines, sections: set, line_load: [2], load_points: [v(0, 0, 3000)], forces: [v(3, 1, 0)])
    turn = Cricket::Xform.translate(v(5e4, -2e4, 700)) * Cricket::Xform.rotate(v(0), Cricket::V3::Z, 37)
    b = node('analyse_frame', lines: lines.map { |c| c.transform(turn) }, sections: set, line_load: [2], load_points: [turn.point(v(0, 0, 3000))], forces: [turn.vector(v(3, 1, 0))])
    %i[use axial moment stress].each { |k| a[k].zip(b[k]) { |p, q| assert_in_delta p, q, (p.abs * 1e-6) + 1e-7, k.to_s } }
    near a[:largest_movement], b[:largest_movement], nil, 1e-6
  end

  # Any turn at all, for round bars without weight.
  def test_free_turn
    lines = [line([0, 0, 0], [0, 0, 2000], [1500, 0, 2500], [1500, 1000, 0]), line([0, 0, 2000], [1500, 1000, 0])]
    pins = [v(0), v(1500, 1000)]
    a = run_frame(lines, supports: pins, support_type: ['fixed'], load_points: [v(1500, 0, 2500)], forces: [v(1, 2, -5)])
    turn = Cricket::Xform.rotate(v(100, 200, 300), v(1, 2, 3), 71)
    b = run_frame(lines.map { |c| c.transform(turn) }, supports: pins.map { |p| turn.point(p) }, support_type: ['fixed'], load_points: [turn.point(v(1500, 0, 2500))], forces: [turn.vector(v(1, 2, -5))])
    %i[use axial moment].each { |k| a[k].zip(b[k]) { |p, q| assert_in_delta p, q, (p.abs * 1e-6) + 1e-7, k.to_s } }
  end

  # Warren truss of equal triangles, load in the middle: all seven forces by hand.
  def test_truss
    a = 2000.0
    h = a * Math.sqrt(3) / 2
    p = 12.0
    lines = [line([0, 0, 0], [a, 0, 0]), line([a, 0, 0], [2 * a, 0, 0]), line([a / 2, 0, h], [1.5 * a, 0, h]), line([0, 0, 0], [a / 2, 0, h]),
             line([a / 2, 0, h], [a, 0, 0]), line([a, 0, 0], [1.5 * a, 0, h]), line([1.5 * a, 0, h], [2 * a, 0, 0])]
    r = run_frame(lines, joints: 'pinned', supports: [v(0), v(2 * a)], support_type: %w[pinned sliding], load_points: [v(a)], forces: [v(0, 0, -p)])
    c = p / Math.sqrt(3)
    [c / 2, c / 2, -c, -c, c, c, -c].each_with_index { |want, i| near want, r[:axial][i], "bar #{i}" }
    assert_operator r[:moment].max, :<, 1e-9
    n = r[:use].zip(r[:axial]).map { |u, f| u / f.abs }
    near n[0], n[4]
  end

  def test_space_frames
    # A pyramid of four bars.
    feet = [[-1000, -1000, 0], [1000, -1000, 0], [1000, 1000, 0], [-1000, 1000, 0]]
    r = run_frame(feet.map { |f| line(f, [0, 0, 1500]) }, joints: 'pinned', load_points: [v(0, 0, 1500)], forces: [v(0, 0, -20)])
    r[:axial].each { |n| near(-20 / 4.0 * Math.sqrt(2e6 + (1500**2)) / 1500, n) }
    # A flat roof on four corners.
    roof = node('surface_from_function', formula: '3000', width: 9000, depth: 9000, nx: 7, ny: 7)
    f = node('space_frame', surface: roof[:surface], u: 6, v: 6, depth: 900)
    lines = f[:top] + f[:bottom] + f[:webs]
    low = f[:bottom].flat_map(&:points)
    x0, x1 = low.map(&:x).minmax
    y0, y1 = low.map(&:y).minmax
    z = low[0].z
    %w[rigid pinned].each do |j|
      r = node('analyse_frame', lines: lines, supports: [v(x0, y0, z), v(x1, y0, z), v(x1, y1, z), v(x0, y1, z)], joints: j, load_points: f[:points], forces: [v(0, 0, -2)])
      total = (f[:points].size * 2) + (r[:weight] * 9.81 / 1000)
      z_of(r[:reactions]).each { |q| near total / 4, q, j, 1e-6 }
      assert_in_delta 0, r[:reactions].sum(v(0)).x, 1e-6
      near r[:movements].map(&:length).max, r[:largest_movement], nil, 0.05
    end
  end

  # ---- buckling --------------------------------------------------------

  def euler(s, length) = Math::PI**2 * E * [s[:inertia], s[:inertia_sideways]].min / (length**2) / 1000

  # The curve of EN 1993-1-1 6.3.1, written out here once more.
  def curve(slender, bow, stocky = 0.2)
    k = 0.5 * (1 + (bow * (slender - stocky)) + (slender**2))
    [1, 1 / (k + Math.sqrt((k**2) - (slender**2)))].min
  end

  def test_push_on_one_bar
    s = sec('rectangle', 40, height: 60)
    top = euler(s, 4000)
    full = 2400 * 0.235
    crooked = curve(Math.sqrt(full / top), 0.49) * full
    assert_operator crooked, :<, top
    foot = [v(0), v(0, 0, 4000)]
    post = [line([0, 0, 0], [0, 0, 4000])]
    r = run_frame(post, sections: [s[:section]], supports: foot, support_type: %w[pinned pinned], load_points: [v(0, 0, 2000)], forces: [v(0, 0, -2 * crooked)])
    near 100, r[:use].max, 'half the load goes up, half down; pushed over the lower half, but it may buckle over its whole length'
    assert_match(/by buckling/, r[:summary])
    free = curve(Math.sqrt(4 * full / top), 0.49) * full
    want = 100 * top / free
    r = run_frame(post, sections: [s[:section]], supports: [v(0)], support_type: ['fixed'], load_points: [v(0, 0, 4000)], forces: [v(0, 0, -top)])
    near want, r[:use][0], 'free top: twice the length'
    assert_equal ['buckling'], r[:governs]
    cut = [line(*(0..8).map { |i| [0, 0, 500 * i] })]
    r = run_frame(cut, sections: [s[:section]], supports: [v(0)], support_type: ['fixed'], load_points: [v(0, 0, 4000)], forces: [v(0, 0, -top)])
    r[:use].each { |u| near want, u, 'points along a line do not make it stronger' }
  end

  # ---- bending and buckling together -------------------------------------

  def test_buckling_curves
    st = Cricket::Structure
    reach = lambda do |s, slender| # part of the full push at this slenderness (counted with the 5% stiffness for timber)
      m = s.material
      l = slender * Math::PI * Math.sqrt([s.iy, s.iz].min / s.area * m.e / (m.push * m.soft))
      st.resistance(s, l)[0] / (s.area * m.push)
    end
    tube = sec[:section]
    # Table values of the curves b, c (steel), EN 1999 class A, and EN 1995 solid and glued timber
    { 0.2 => 1.0, 0.5 => 0.884, 1.0 => 0.597, 2.0 => 0.209, 3.0 => 0.099 }.each { |k, x| assert_in_delta x, reach.(tube, k), 6e-4, "b at #{k}" }
    { 0.5 => 0.843, 1.0 => 0.540, 2.0 => 0.196 }.each { |k, x| assert_in_delta x, reach.(sec('solid round')[:section], k), 6e-4, "c at #{k}" }
    [['aluminium 6082-T6', 0.2, 0.1], ['timber C24', 0.2, 0.3], ['glulam GL24h', 0.1, 0.3]].each do |name, bow, stocky|
      s = sec('rectangle', 100, material: name)[:section]
      [0.05, 0.6, 1.0, 1.7, 3].each { |k| near curve(k, bow, stocky), reach.(s, k), name }
    end
    wood = sec('rectangle', 100, height: 100, material: 'timber C24')[:section]
    ncr = 7400 * Math::PI**2 * 1e8 / 12 / (3000**2)
    near curve(Math.sqrt(21 * 1e4 / ncr), 0.2, 0.3) * 1e4 * 12.9, st.resistance(wood, 3000)[0], 'EN 1995 by hand, 7400 MPa and 21 MPa'
    near 0.49, node('section', material: 'custom', stiffness: 210_000, strength: 235, density: 7850)[:section].bow, 'custom: curve c'
  end

  # The amplified formula reaches 1 at the load that the use foretells.
  def test_together_is_the_formula
    st = Cricket::Structure
    rng = Random.new(5)
    200.times do
      a = rng.rand(0.001..2)
      c = a * rng.rand(0.001..0.999)
      m = rng.rand(0.0..2)
      u = st.together(a, m, c)
      assert_in_delta 1, (a / u) + (m / u / (1 - (c / u))), 1e-6
      assert_operator u, :>=, a + m - 1e-12, 'never better than stress alone'
      assert_operator u, :>=, a - 1e-12
      assert_in_delta 3 * u, st.together(3 * a, 3 * m, 3 * c), 1e-9, 'three times the load, three times the use'
      near a, st.together(a, 0.0, c), 'no bending'
      near m, st.together(0.0, m, 0.0), 'no push'
    end
  end

  def beam_column(s, l, push, even)
    run_frame([line([0, 0, 0], [l, 0, 0])], sections: [s[:section]], supports: [v(0), v(l)], support_type: %w[pinned sliding], line_load: [even], load_points: [v(l)], forces: [v(-push, 0, 0)])
  end

  # A beam that is pushed as well, against the exact answer for a perfectly straight one: 2 (1 / cos u - 1) / u2 times
  # the bending, with u = half the length times the square root of push / EI.
  def test_beam_that_is_pushed
    s = sec('square tube', 80, thickness: 5)
    l = 4000.0
    top = euler(s, l)
    [0.05, 0.3, 0.6].each do |part|
      push = part * top
      r = beam_column(s, l, push, 1)
      near(-push, r[:axial][0])
      m = l * l / 8
      hand = (push * 1000 / (s[:section].area * 235 * curve(Math.sqrt(s[:section].area * 235 / (top * 1000)), 0.34)))
      bend = m / s[:section].wy / 235
      f = 100 / r[:use][0]
      near 1, (f * hand) + (f * bend / (1 - (f * part))), 'the formula at the load where it is used up'
      near 100 * hand, r[:use_buckling][0]
      near 100 * ((push * 1000 / s[:section].area / 235) + bend), r[:use_stress][0]
      assert_operator r[:use][0], :>=, r[:use_buckling][0] + (100 * bend)
      assert_equal 'bending and buckling together', r[:governs][0]
      u = Math.sqrt(f * push * 1000 / (E * s[:inertia])) * l / 2 # at 100% use
      exact = (f * push * 1000 / s[:section].area) + (f * m * 2 * ((1 / Math.cos(u)) - 1) / (u * u) / s[:section].wy)
      assert_operator exact, :<, 235, 'on the safe side of a straight bar'
      assert_operator exact, :>, 235 * 0.6, 'but not absurdly'
    end
  end

  def test_limits_of_the_combined_check
    s = sec('square tube', 80, thickness: 5)
    r = beam_column(s, 4000, -50, 1) # pulled
    assert_equal ['stress'], r[:governs]
    near r[:use_stress][0], r[:use][0], nil, 1e-9
    assert_equal 0, r[:use_buckling][0]
    r = beam_column(s, 200, 100, 50) # so short that nothing buckles
    near r[:use_stress][0], r[:use][0], nil, 1e-2
    assert_equal ['stress'], r[:governs]
    r = beam_column(s, 4000, 50, 0)
    near r[:use_buckling][0], r[:use][0], nil, 1e-9
    assert_equal ['buckling'], r[:governs]
    a, b = [1, 2].map { |k| beam_column(s, 4000, 30 * k, k)[:use][0] }
    near 2 * a, b, 'twice the load, twice the use', 1e-9
  end

  # ---- buckling of the frame as a whole ----------------------------------

  def factor(lines, **o) = run_frame(lines, **o)[:buckling_factor]

  # How a post is held at its top: struts hold it sideways, stiff long arms stop it from turning as well.
  def test_euler_cases
    l = 3000.0
    s = sec('round tube', 60, thickness: 4)
    strut = sec('solid round', 6)[:section]
    arm = sec('solid round', 700)[:section]
    post = line([0, 0, 0], [0, 0, l])
    out = [[1, 0], [0, 1], [-1, 0], [0, -1]]
    push = { load_points: [v(0, 0, l)], forces: [v(0, 0, -10)] }
    held = lambda do |foot, side, far|
      lines = [post, *out.map { |x, y| line([0, 0, l], [x * far, y * far, l]) }]
      r = run_frame(lines, sections: [s[:section]] + ([side] * 4), supports: [v(0), *out.map { |x, y| v(x * far, y * far, l) }], support_type: [foot] + (['pinned'] * 4), **push)
      r[:buckling_factor] * r[:axial][0].abs / euler(s, l)
    end
    near 0.25, factor([post], sections: [s[:section]], supports: [v(0)], support_type: ['fixed'], **push) * 10 / euler(s, l), 'free top', 1e-4
    near 1, held.('pinned', strut, 2000), 'hinges', 2e-3
    near 2.0457, held.('fixed', strut, 2000), 'fixed and hinged', 2e-3
    near 4, held.('fixed', arm, 30_000), 'fixed twice', 2e-3
    near 2.0457, held.('pinned', arm, 30_000), 'hinged and fixed', 2e-3
    # Under its own even load: 7.8373 EI / l3
    r = run_frame([post], sections: [s[:section]], supports: [v(0)], support_type: ['fixed'], line_load: [1])
    near 7.8373 * E * s[:inertia] / (l**3), r[:buckling_factor], 'weight along the post', 1e-4
    assert_match(/gives way sideways, most at \(0, 0, 3000\)/, r[:summary])
  end

  def bisect(lo, hi)
    up = yield(lo).positive?
    60.times { m = (lo + hi) / 2; yield(m).positive? == up ? lo = m : hi = m }
    lo
  end

  # Slope-deflection for a portal frame with a push P on both columns; x = h sqrt(P / EI). Stiff out of its plane.
  def test_portal_frames_sway
    h = 4000.0
    l = 6000.0
    col = sec('rectangle', 300, height: 50)
    [40, 60, 90].each do |deep|
      beam = sec('rectangle', 300, height: deep)
      k = beam[:inertia] / col[:inertia] * h / l
      legs = [line([0, 0, 0], [0, 0, h]), line([l, 0, 0], [l, 0, h]), line([0, 0, h], [l, 0, h])]
      stay = [line([l, 0, h], [l + 500, 0, h]), line([0, 0, h], [0, 500, h]), line([l, 0, h], [l, 500, h])]
      load = { load_points: [v(0, 0, h), v(l, 0, h)], forces: [v(0, 0, -1)] }
      set = [col, col, beam].map { |s| s[:section] }
      got = lambda do |foot, braced|
        o = { supports: [v(0), v(l)], support_type: [foot], sections: set }
        o = { supports: [v(0), v(l), *stay.map { |c| c.points[1] }], support_type: [foot, foot] + (['pinned'] * 3), sections: set + ([sec('solid round', 8)[:section]] * 3) } if braced
        h * Math.sqrt(factor(braced ? legs + stay : legs, **load, **o) * 1000 / (E * col[:inertia]))
      end
      near bisect(0.01, 1.57) { |x| (x * Math.tan(x)) - (6 * k) }, got.('pinned', false), "sway on hinges, beam #{deep}", 1e-3
      near bisect(1.58, 3.14) { |x| (x / Math.tan(x)) + (6 * k) }, got.('fixed', false), "sway on fixed feet, beam #{deep}", 1e-3
      # Both columns bend out and turn the ends of the beam against each other: 2 EI / l each.
      near bisect(3.15, 4.49) { |x| (x * x * Math.sin(x) / (Math.sin(x) - (x * Math.cos(x)))) + (2 * k) }, got.('pinned', true), "braced on hinges, beam #{deep}", 2e-3
      assert_operator got.('fixed', true), :>, got.('fixed', false) * 1.4
    end
  end

  # Frames of all kinds against themselves with every bar cut in six: other unknowns, same answer.
  def test_cutting_the_bars_changes_nothing
    rng = Random.new(8)
    24.times do |k|
      feet = Array.new(4 + (k % 3)) { v(rng.rand * 5000, rng.rand * 5000) }
      tops = feet.map { |p| p + v(rng.rand * 800, rng.rand * 800, 2500 + (rng.rand * 2000)) }
      bars = feet.zip(tops) + tops.each_index.map { |i| [tops[i - 1], tops[i]] } + Array.new(k % 4) { [feet.sample(random: rng), tops.sample(random: rng)] }
      bars.uniq!
      o = { sections: [sec(%w[round\ tube rectangle][k % 2], 60, height: 40)[:section]], supports: feet, support_type: [%w[fixed pinned][k / 2 % 2]], line_load: [0.5], load_points: tops,
            forces: tops.map { v(rng.rand * 3, 0, -10 * rng.rand) } }
      a = factor(bars.map { |p, q| line(p.to_a, q.to_a) }, **o)
      b = factor(bars.map { |p, q| line(*(0..6).map { |i| p.lerp(q, i / 6.0).to_a }) }, **o)
      near b, a, "frame #{k}", 5e-4
    end
  end

  def test_buckling_turned_stands_the_same
    lines = [line([0, 0, 0], [0, 0, 2000], [1500, 0, 2500], [1500, 1000, 0]), line([0, 0, 2000], [1500, 1000, 0])]
    pins = [v(0), v(1500, 1000)]
    s = [sec('round tube', 40, thickness: 3)[:section]]
    a = run_frame(lines, sections: s, supports: pins, support_type: ['fixed'], load_points: [v(1500, 0, 2500)], forces: [v(1, 2, -5)])
    turn = Cricket::Xform.rotate(v(100, 200, 300), v(1, 2, 3), 71)
    b = run_frame(lines.map { |c| c.transform(turn) }, sections: s, supports: pins.map { |p| turn.point(p) }, support_type: ['fixed'], load_points: [turn.point(v(1500, 0, 2500))], forces: [turn.vector(v(1, 2, -5))])
    near a[:buckling_factor], b[:buckling_factor], nil, 1e-6
    form = lambda do |r| # movements along every bar, the largest 1
      m = r[:buckled].zip(r[:lines]).flat_map { |c, l| c.points.each_with_index.map { |p, i| p - l.points[0].lerp(l.points[1], i / 8.0) } }
      m.map { |w| w / m.map(&:length).max }
    end
    off = [1, -1].map { |k| form.(a).zip(form.(b)).map { |p, q| (turn.vector(p) - (q * k)).length }.max }
    assert_operator off.min, :<, 1e-3, 'the same shape, or its mirror image'
  end

  def test_trusses_buckle
    # Four bars that meet above their feet: each buckles alone, between hinges.
    feet = [[-1000, -1000, 0], [1000, -1000, 0], [1000, 1000, 0], [-1000, 1000, 0]]
    s = sec('round tube', 40, thickness: 3)
    l = Math.sqrt(2e6 + (1500**2))
    o = { sections: [s[:section]], joints: 'pinned', forces: [v(0, 0, -20)] }
    r = run_frame(feet.map { |f| line(f, [0, 0, 1500]) }, load_points: [v(0, 0, 1500)], **o)
    near euler(s, l) / (5 * l / 1500), r[:buckling_factor]
    assert_match(/bar \d bends out between its joints/, r[:summary])
    # Very flat and stocky: the top snaps through. Stiffness 4 EA h2 / l3 against 4 N (l2 - h2) / l3.
    s = sec
    o[:sections] = [s[:section]]
    r = run_frame(feet.map { |f| line(f, [0, 0, 60]) }, load_points: [v(0, 0, 60)], **o)
    l = Math.sqrt(2e6 + 3600)
    n = 20_000 / 4.0 * l / 60
    near E * s[:area] * 3600 / (n * 2e6), r[:buckling_factor]
    assert_match(/gives way up and down/, r[:summary])
  end

  # Many bars that are nearly equally close to buckling, where it stops early: 256 thin bars between hinges.
  def test_large_truss
    roof = node('surface_from_function', formula: '3000', width: 9000, depth: 9000, nx: 7, ny: 7)
    f = node('space_frame', surface: roof[:surface], u: 6, v: 6, depth: 900)
    low = f[:bottom].flat_map(&:points)
    corner = [low.min_by { |p| p.x + p.y }, low.max_by { |p| p.x + p.y }, low.min_by { |p| p.x - p.y }, low.max_by { |p| p.x - p.y }]
    s = sec('round tube', 30, thickness: 3)
    r = run_frame(f[:top] + f[:bottom] + f[:webs], sections: [s[:section]], joints: 'pinned', supports: corner, load_points: f[:points], forces: [v(0, 0, -0.1)])
    want = r[:lines].zip(r[:axial]).select { |_, n| n < -1e-9 }.map { |c, n| euler(s, c.length) / -n }.min
    assert_operator r[:buckling_factor], :>=, want * 0.9999
    assert_operator r[:buckling_factor], :<=, want * 1.03
    puts "  #{r[:lines].size} bars: #{r[:buckling_factor].round(4)}, exact #{want.round(4)}"
  end

  def test_a_brace_helps
    lines = [line([0, 0, 0], [0, 0, 3000]), line([5000, 0, 0], [5000, 0, 3000]), line([0, 0, 3000], [5000, 0, 3000])]
    o = { sections: [sec('square tube', 60, thickness: 4)[:section]], supports: [v(0), v(5000)], line_load: [3] }
    open = run_frame(lines, **o)
    braced = run_frame(lines + [line([0, 0, 0], [5000, 0, 3000])], **o)
    assert_operator braced[:buckling_factor], :>, 2 * open[:buckling_factor]
    assert_match(/held sideways by something not drawn/, open[:summary])
  end

  def test_only_pull_never_buckles
    hang = [line([0, 0, 3000], [0, 0, 0])]
    o = { supports: [v(0, 0, 3000)], support_type: ['fixed'], load_points: [v(0)] }
    r = run_frame(hang, forces: [v(0, 0, -50)], **o)
    assert_nil r[:buckling_factor]
    assert_empty r[:buckled]
    assert_match(/Nothing in this frame is pushed/, r[:summary])
    r = run_frame(hang, forces: [v(0, 0, 50)], **o)
    near 0.25 * euler(sec, 3000) / 50, r[:buckling_factor], 'the other way round it does'
    # Pull in one bar, push in the other: only the push counts.
    r = run_frame([line([0, 0, 0], [0, 0, 1000]), line([0, 0, 1000], [0, 0, 5000])], sections: [sec[:section]], supports: [v(0), v(0, 0, 5000)], load_points: [v(0, 0, 1000)], forces: [v(0, 0, 50)])
    assert_operator r[:buckling_factor], :>, 0
    r = run_frame(hang, forces: [v(0)], **o)
    assert_nil r[:buckling_factor]
  end

  # Equal and nearly equal posts on their own, in one frame and in many.
  def test_equal_and_close_factors
    s = sec('round tube', 60, thickness: 4)
    tall = [3000, 3000, 3001, 2999.5, 3000]
    lines = tall.each_with_index.map { |h, i| line([900 * i, 0, 0], [900 * i, 0, h]) }
    r = run_frame(lines, sections: [s[:section]], support_type: ['fixed'], supports: lines.map { |c| c.points[0] }, load_points: lines.map { |c| c.points[1] }, forces: [v(0, 0, -5)])
    near 0.25 * euler(s, 3001) / 5, r[:buckling_factor], nil, 1e-5
    moved = r[:buckled].zip(r[:lines]).map { |b, c| b.points.last.distance(c.points.last) }
    assert_equal 2, moved.index(moved.max)
    assert_operator moved.values_at(0, 1, 3, 4).max, :<, 1e-6
    # A square table with legs all alike sways both ways at the same load.
    at = [[0, 0], [2000, 0], [2000, 2000], [0, 2000]]
    legs = at.map { |x, y| line([x, y, 0], [x, y, 3000]) }
    top = at.each_index.map { |i| line([*at[i - 1], 3000], [*at[i], 3000]) }
    f = lambda do |extra|
      factor(legs + top, sections: [s[:section]], support_type: ['fixed'], supports: legs.map { |c| c.points[0] }, load_points: legs.map { |c| c.points[1] } + extra.keys, forces: ([v(0, 0, -5)] * 4) + extra.values)
    end
    x = bisect(1.58, 3.14) { |q| (q / Math.tan(q)) + (6 * 1.5) }
    near x * x * E * s[:inertia] / 9e6 / 5000, f.({}), 'like a portal frame', 2e-3
    near f.({}), f.({ v(1000, 0, 3000) => v(0, 0, -1e-4) }), nil, 1e-3
  end

  def test_what_the_summary_says_about_buckling
    s = sec('round tube', 60, thickness: 4)
    post = [line([0, 0, 0], [0, 0, 3000])]
    top = 0.25 * euler(s, 3000)
    say = lambda do |k, **o|
      run_frame(post, sections: [s[:section]], supports: [v(0)], support_type: ['fixed'], load_points: [v(0, 0, 3000)], forces: [v(0, 0, -top / k)], **o)
    end
    r = say.(0.5)
    assert_match(/TOO WEAK: at 0.5 times this load/, r[:summary])
    assert(@warnings.any? { |w| w.include?('buckles at 0.5 times its load') })
    r = say.(5)
    assert_match(/at 5 times this load.*\n.*by up to about 25%/, r[:summary])
    assert_empty @warnings
    refute_match(/worse than shown/, say.(20)[:summary])
    r = say.(0.5, frame_buckling: false)
    assert_match(/switched off/, r[:summary])
    assert_nil r[:buckling_factor]
    assert_empty r[:buckled]
    assert_empty @warnings
    a = say.(5, draw_buckled: true)
    assert_solid a[:bars][0]
    x0, x1 = a[:bars][0].verts.map(&:x).minmax
    y0, y1 = a[:bars][0].verts.map(&:y).minmax
    assert_operator [x1 - x0, y1 - y0].max, :>, 150
    assert_equal 9, a[:buckled][0].points.size
  end

  # ---- choosing --------------------------------------------------------

  def test_choosing_sections
    list = [168.3, 60.3, 88.9, 114.3, 48.3].map { |d| sec('round tube', d, thickness: 4)[:section] }
    beams = [line([0, 0, 0], [2000, 0, 0]), line([0, 900, 0], [6000, 900, 0])]
    ends = [v(0), v(2000), v(0, 900), v(6000, 900)]
    r = node('analyse_frame', lines: beams, sections: list, choose: 'one per line', target: 70, supports: ends, line_load: [2])
    assert_operator r[:use].max, :<=, 70
    small, large = r[:sections].map(&:width)
    assert_operator small, :<, large
    lighter = list.select { |s| s.width < large }.max_by(&:width)
    u = node('analyse_frame', lines: beams, sections: [lighter], supports: ends, line_load: [2])[:use]
    assert_operator u[1], :>, 70, 'the next lighter one would not do'
    one = node('analyse_frame', lines: beams, sections: list, choose: 'one for all', target: 70, supports: ends, line_load: [2])
    assert_equal [large, large], one[:sections].map(&:width)
    r = node('analyse_frame', lines: beams, sections: list, choose: 'one per line', supports: ends, line_load: [50])
    assert_match(/heaviest section is still not enough/, r[:summary])
  end

  # ---- loads on areas --------------------------------------------------

  def test_area_load
    roof = Cricket::Mesh.new([v(0), v(3000), v(3000, 4000, 3000), v(0, 4000, 3000)], [[0, 1, 2, 3]])
    r = node('area_load', meshes: [roof], load: 2)
    near 30, r[:total]
    near 15, r[:area]
    r[:forces].each { |f| near(-7.5, f.z) }
    near 24, node('area_load', meshes: [roof], load: 2, kind: 'snow')[:total]
    r = node('area_load', meshes: [roof], load: 2, kind: 'wind')
    near(-24, r[:forces].sum(&:z))
    near 18, r[:forces].sum(&:y)
    # An odd panel: the forces keep the middle of the area.
    odd = Cricket::Mesh.new([v(0), v(4000), v(4000, 1000), v(0, 3000)], [[0, 1, 2, 3]])
    r = node('area_load', meshes: [odd], load: 1)
    near 8, r[:total]
    near(-((2 * 1 * 4) + ((4 / 3.0) * 4)), r[:points].zip(r[:forces]).sum { |p, f| p.x * f.z } / 1000)
  end

  # ---- joining ---------------------------------------------------------

  def test_joining_and_order
    lines = [line([0, 0, 0], [4000, 0, 0]), line([2000, 0.4, 0], [2000, 3000, 0]), line([4000, 0, 0], [0, 0, 0]), line([5, 5, 5], [5, 5, 5])]
    r = run_frame(lines, supports: [v(0), v(4000), v(2000, 3000)], support_type: ['fixed'], line_load: [1])
    assert_equal [0, 0, 1], r[:line_index]
    assert_match(/2 bars lying double left out/, r[:summary])
    assert_match(/1 line without length/, r[:summary])
    x = [line([0, 0, 0], [2000, 2000, 0]), line([2000, 0, 0], [0, 2000, 0])]
    ends = [v(0), v(2000, 2000), v(2000), v(0, 2000)]
    assert_equal 2, run_frame(x, supports: ends)[:lines].size
    r = run_frame(x, supports: ends, join_crossings: true, line_load: [1])
    assert_equal 4, r[:lines].size
    near r[:movements].map(&:length).max, r[:largest_movement], nil, 0.01
  end

  def test_result_lists_fit_together
    r = node('analyse_frame', lines: [line([0, 0, 0], [0, 0, 3000], [4000, 0, 3000], [4000, 0, 0])], line_load: [3], draw_bent: true)
    n = r[:lines].size
    assert_equal 3, n
    %i[bars bent use axial moment stress sections line_index buckled use_stress use_buckling governs].each { |k| assert_equal n, r[k].size, k.to_s }
    assert_equal r[:joints].size, r[:movements].size
    assert_equal r[:held].size, r[:reactions].size
    r[:bars].each { |m| assert_solid m }
    Cricket::Structure::Section::KINDS.each do |k|
      s = sec(k, 80, height: 120)[:section]
      node('analyse_frame', lines: [line([0, 0, 0], [900, 500, 3000])], sections: [s], support_type: ['fixed'])[:bars].each { |m| assert_solid m, k }
    end
    r[:bent].zip(r[:lines]) { |b, l| assert_operator b.points.first.distance(l.points.first), :<, 500 }
    # joined ends stay joined in the bent shape
    assert_operator r[:bent][0].points.last.distance(r[:bent][1].points.first), :<, 1e-6
    assert r[:summary].start_with?(Cricket::Structure::NOTE)
    assert_match(/without safety factors/, r[:summary])
  end

  def test_docs_warn
    %w[section area_load analyse_frame].each do |id|
      n = Cricket::Registry[id]
      assert_match(/\ABeta/, n.name)
      assert_match(/not for structural design/i, n.doc)
    end
  end

  # ---- refusals --------------------------------------------------------

  def test_mechanisms_are_named
    square = [line([0, 0, 0], [0, 0, 2000]), line([0, 0, 2000], [2000, 0, 2000]), line([2000, 0, 2000], [2000, 0, 0])]
    m = refused(/not stable: 2 joints can move freely together.*sideways.*diagonal/, square, joints: 'pinned', load_points: [v(0, 0, 2000)])
    assert_match(/000, 0, 2000\)|\(0, 0, 2000\)/, m)
    refused(/not stable/, [line([0, 0, 0], [3000, 0, 0])], supports: [v(0)], load_points: [v(3000)])
    refused(/one support holds/, [line([0, 0, 0], [3000, 0, 0])], supports: [v(0)], line_load: [1])
    refused(/slide or swing freely sideways/, [line([0, 0, 0], [3000, 0, 0], [3000, 3000, 0])], supports: [v(0), v(3000), v(3000, 3000)], support_type: ['sliding'], line_load: [1])
    refused(/1 loose part does not touch.*\(0, 9000, 0\)/, [line([0, 0, 0], [3000, 0, 0]), line([0, 9000, 0], [3000, 9000, 0])], supports: [v(0), v(3000)])
    # Pushed sideways, a flat frame on hinges topples.
    refused(/not stable/, square, load_points: [v(0, 0, 2000)], forces: [v(0, 1, 0)])
    # A straight chain of hinges.
    refused(/not stable: the joint at \(1500, 0, 0\) can move freely/, [line([0, 0, 0], [1500, 0, 0], [3000, 0, 0])], joints: 'pinned', supports: [v(0), v(3000)], line_load: [1])
    assert_operator run_frame(square, load_points: [v(0, 0, 2000)], forces: [v(1, 0, 0)])[:largest_movement], :>, 0
  end

  def test_silly_input
    beam = [line([0, 0, 0], [3000, 0, 0])]
    refused(/no lines/, [])
    refused(/no length/, [line([1, 1, 1], [1, 1, 1])])
    refused(/not a real number/, [line([0, 0, 0], [Float::NAN, 0, 0])])
    refused(/1000 km/, [line([0, 0, 0], [1e12, 0, 0])])
    refused(/There are no supports/, beam)
    refused(/Support 0 at \(0, 0, 80\) is 80 mm away/, beam, supports: [v(0, 0, 80)])
    refused(/Load point 0 .* away/, beam, supports: [v(0)], load_points: [v(0, 500)])
    refused(/come from the Cross section node/, beam, sections: [3], supports: [v(0)])
    refused(/Sections has 2 values for 1 line/, beam, sections: [sec[:section]] * 2, supports: [v(0)])
    refused(/must be pinned, fixed or sliding/, beam, supports: [v(0)], support_type: ['x'])
    refused(/too large/, beam, supports: [v(0)], support_type: ['fixed'], load_points: [v(3000)], forces: [v(0, 0, 1e200)])
    r = run_frame(beam, supports: [v(0)], support_type: ['fixed'])
    assert_equal 0, r[:largest_movement]
    assert_match(/nothing presses/, r[:summary])
    big = node('space_frame', surface: node('surface_from_function', formula: '0', width: 1e5, depth: 1e5, nx: 9, ny: 9)[:surface], u: 60, v: 60)
    refused(/at most 6000/, big[:top] + big[:bottom] + big[:webs], supports: [v(0)])
    refused(/too thin|not in balance|too large/, [line([0, 0, 0], [1e8, 0, 0])], supports: [v(0)], support_type: ['fixed'], line_load: [1e9])
  end

  def test_random_frames_never_give_nonsense
    40.times do |seed|
      rng = Random.new(seed)
      pts = Array.new(9) { [rng.rand(-3..3) * 700, rng.rand(-3..3) * 700, rng.rand(0..3) * 800] }
      lines = Array.new(12) { line(*pts.sample(rng.rand(2..4), random: rng)) }
      begin
        r = node('analyse_frame', lines: lines, joints: %w[rigid pinned][seed % 2], join_crossings: rng.rand < 0.5, line_load: [rng.rand], support_type: [%w[pinned fixed sliding][seed % 3]],
                                  sections: [sec(Cricket::Structure::Section::KINDS[seed % 5], 60, height: 90)[:section]])
      rescue Cricket::CricketError => e
        assert_match(/stable|loose|supports|lie level/, e.message)
        next
      end
      assert(%i[use axial moment stress].all? { |k| r[k].all?(&:finite?) })
      assert(r[:bent].all? { |c| c.points.all?(&:finite?) })
      assert(r[:buckled].all? { |c| c.points.all?(&:finite?) })
      assert r[:buckling_factor].nil? || (r[:buckling_factor].finite? && r[:buckling_factor].positive?)
      down = (r[:weight] * 9.81 / 1000)
      assert_operator z_of(r[:reactions]).sum, :>=, down * 0.999
    end
  end

  def test_speed
    s = node('surface_from_function', formula: 'a * sin(180*u) * sin(180*v)', width: 20_000, depth: 16_000, nx: 24, ny: 24, a: 4000)[:surface]
    d = node('diagrid', surface: s, u: 11, v: 22)
    lines = d[:lines] + d[:rings]
    r = nil
    t = ms { r = node('analyse_frame', lines: lines, supports: d[:borders].flat_map(&:points), line_load: [1]) }
    puts "  #{r[:lines].size} bars: #{t.round} ms"
    assert_operator t, :<, 8000
  end
end
