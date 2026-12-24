# frozen_string_literal: true

require_relative 'solid_helper'

# The plates of a finger box must fill its walls exactly: nothing twice, nothing left open.
class JointsTest < Minitest::Test
  include SolidHelper

  def make(**o) = node('finger_box', **{ width: 200, depth: 150, height: 80, thickness: 6, finger: 20 }.merge(o))
  def total(r) = r[:plates].sum(&:volume)
  def plate(r, name) = r[:plates][r[:names].index(name)]
  def shell(w, d, h, t, full) = (w * d * h) - ((w - (2 * t)) * (d - (2 * t)) * (h - (full ? 2 * t : t)))

  # How many plates hold a point: counts the walls of each plate along a slanted ray.
  def owners(r, x, y, z)
    @tris ||= {}.compare_by_identity
    ray = [0.5377, 0.2718, 0.7981]
    r[:plates].each_index.select do |k|
      m = r[:plates][k]
      t = @tris[m] ||= m.triangles.map { |l| l.map { |i| m.verts[i].to_a } }
      t.count { |a, b, c| hits?(a, b, c, [x, y, z], ray) }.odd?
    end.map { |k| r[:names][k] }
  end

  def hits?(a, b, c, o, d)
    sub = ->(p, q) { [p[0] - q[0], p[1] - q[1], p[2] - q[2]] }
    cross = ->(p, q) { [(p[1] * q[2]) - (p[2] * q[1]), (p[2] * q[0]) - (p[0] * q[2]), (p[0] * q[1]) - (p[1] * q[0])] }
    dot = ->(p, q) { (p[0] * q[0]) + (p[1] * q[1]) + (p[2] * q[2]) }
    e = sub.(b, a)
    f = sub.(c, a)
    p = cross.(d, f)
    det = dot.(e, p)
    return false if det.abs < 1e-12

    s = sub.(o, a)
    u = dot.(s, p) / det
    q = cross.(s, e)
    v = dot.(d, q) / det
    u >= 0 && v >= 0 && u + v <= 1 && dot.(f, q) / det > 0
  end

  def test_plates_fill_the_walls_exactly
    [[200, 150, 80, 6, 20], [317, 91, 143, 3.2, 11], [60, 60, 60, 5, 0], [1200, 400, 300, 18, 70], [40, 300, 25, 4, 9]].each do |w, d, h, t, f|
      %w[none full].each do |lid|
        r = make(width: w, depth: d, height: h, thickness: t, finger: f, lid: lid)
        assert_empty @warnings
        assert_equal(lid == 'full' ? 6 : 5, r[:plates].size)
        r[:plates].each_with_index { |m, i| assert_solid m, r[:names][i] }
        assert_in_delta shell(w, d, h, t, lid == 'full'), total(r), 1e-6 * w * d * h, "#{[w, d, h, t, f, lid]}"
        lo, hi = Mesh.bounds_of(r[:plates].flat_map(&:verts))
        assert_equal [-w / 2.0, -d / 2.0, 0, w / 2.0, d / 2.0, h].map { |v| v.round(6) }, [*lo.to_a, *hi.to_a].map { |v| v.round(6) }
      end
    end
  end

  # With the right total, one owner everywhere means that nothing overlaps and nothing is missing.
  def test_every_spot_has_one_owner
    rng = Random.new(4)
    r = make(lid: 'full', across: 2, along: 1)
    w, d, h, t = 200, 150, 80, 6
    [-1, 1].product([-1, 1], [0, 1]).each do |x, y, z|
      p = [x * ((w - t) / 2.0), y * ((d - t) / 2.0), (t / 2.0) + (z * (h - t))]
      assert_equal [y.negative? ? 'Front' : 'Back'], owners(r, *p), 'corner'
    end
    seen = Hash.new(0)
    700.times do
      p = [(rng.rand - 0.5) * w, (rng.rand - 0.5) * d, rng.rand * h]
      wall = p[0].abs > (w / 2) - t || p[1].abs > (d / 2) - t || p[2] < t || p[2] > h - t
      n = owners(r, *p)
      assert_equal 1, n.size, "#{p} #{n}" if wall
      assert_operator n.size, :<=, 1, "#{p} #{n}"
      n.each { |k| seen[k] += 1 }
    end
    assert_equal r[:names].sort, seen.keys.sort
    # Where dividers cross, the lower half belongs to one and the upper half to the other.
    cx = (r[:plates][6].bounds[0].x + r[:plates][6].bounds[1].x) / 2
    assert_equal [['Across 1'], ['Along 1']], [30, 55].map { |z| owners(r, cx, 0.0, z) }
  end

  def test_dividers_fill_their_slots
    [[3, 0], [0, 2], [3, 2], [6, 5]].each do |a, b|
      r = make(across: a, along: b)
      r[:plates].each_with_index { |m, i| assert_solid m, r[:names][i] }
      room = [200 - 12.0, 150 - 12.0, 80 - 6.0]
      want = shell(200, 150, 80, 6, false) + ((a * room[1]) + (b * room[0]) - (a * b * 6)) * 6 * room[2]
      assert_in_delta want, total(r), 1e-3, "#{a} x #{b}"
      assert_equal [a, a, b, b, 0], r[:holes].first(5).map(&:size)
      # Equal compartments.
      edges = r[:plates].zip(r[:names]).select { |_, n| n.start_with?('Across') }.map { |m, _| m.bounds.map(&:x) }
      gaps = [-94.0, *edges.flatten, 94.0].each_slice(2).map { |p, q| (q - p).round(6) }.uniq
      assert_equal 1, gaps.size
    end
    low = make(across: 2, divider_height: 30)
    assert_in_delta 36, plate(low, 'Across 1').bounds[1].z, 1e-9
    assert_match(/leave no room/, assert_raises(CricketError) { make(across: 40) }.message)
  end

  # Every place where two fingers meet opens by half the clearance: half on each side of a finger.
  def test_clearance
    c = 0.3
    r = make(clearance: c, lid: 'full')
    n = r[:report][/plates, ([\d, ]+) fingers/, 1].split(', ').map(&:to_i)
    meet = 4 * n.sum { |k| k - 1 }
    assert_in_delta shell(200, 150, 80, 6, true) - (meet * c / 2 * 36), total(r), 1e-6
    # Slot minus finger is the clearance, on the outline of the plates.
    widths = lambda do |name, axis, at|
      pts = r[:outlines][r[:names].index(name)].points.map { |p| [p.x, p.y] }
      base = pts.map { |p| p[1 - axis] }.min
      on = pts.each_index.filter_map { |i| [pts[i - 1][axis], pts[i][axis]].minmax if [pts[i - 1], pts[i]].all? { |p| (p[1 - axis] - base - at).abs < 1e-6 } }
      on.sort.map { |a, b| b - a }
    end
    finger = widths.('Bottom', 0, 0)[0]
    slot = widths.('Front', 0, 6)[0]
    assert_in_delta c, slot - finger, 1e-6
    d = make(clearance: c, across: 1, along: 1)
    slit = d[:holes][0][0].points
    tab = d[:outlines][d[:names].index('Across 1')].points
    assert_in_delta 6 + c, slit.map(&:x).minmax.then { |a, b| b - a }, 1e-9
    x0 = tab.map(&:x).min
    assert_in_delta c, slit.map(&:y).minmax.then { |a, b| b - a } - tab.select { |p| (p.x - x0).abs < 1e-9 }.map(&:y).minmax.then { |a, b| b - a }, 1e-9
    assert_match(/clearance/, assert_raises(CricketError) { make(clearance: 30) }.message)
  end

  def test_loose_lid_and_inner_sizes
    r = make(lid: 'loose', across: 1, along: 1, sizes: 'inner', clearance: 0.2)
    assert_match(/Outside 212 x 162 x 86 mm, inside 200 x 150 x 80 mm/, r[:report])
    r[:plates].each_with_index { |m, i| assert_solid m, r[:names][i] }
    assert_equal [86.0, 92.0], plate(r, 'Lid').bounds.map { |p| p.z.round(6) }
    rim = plate(r, 'Lid rim').bounds
    assert_in_delta 200 - 1.2, rim[1].x - rim[0].x, 1e-9
    assert_operator plate(r, 'Along 1').bounds[1].z, :<, rim[0].z
    full = make(lid: 'full', sizes: 'inner')
    assert_match(/inside 200 x 150 x 80 mm/, full[:report])
  end

  def test_flat_parts_match_and_go_on_a_sheet
    r = make(lid: 'full', across: 3, along: 2, apart: 40)
    r[:plates].each_with_index do |m, i|
      flat = r[:outlines][i].area.abs - r[:holes][i].sum { |h| h.area.abs }
      assert_in_delta m.volume, flat * 6, 1e-3, r[:names][i]
    end
    r[:outlines].map { |c| FrameTools.bounds(c.points) }.combination(2) do |a, b|
      assert_operator [a[0].x - b[1].x, b[0].x - a[1].x, a[0].y - b[1].y, b[0].y - a[1].y].max, :>=, 9.999
    end
    s = node('nest', parts: r[:outlines], holes: r[:holes], width: 600, height: 400, gap: 5)
    assert_equal r[:holes].map(&:size), s[:holes].map(&:size)
    f = node('cut_file', cut: s[:parts], holes: s[:holes].flatten, kerf: 0.2)
    assert_match(/11 outlines moved 0.1 mm outwards, 10 holes 0.1 mm inwards/, f[:report])
    # A larger outline and smaller holes by half the cut width all round: every corner stays square.
    want = r[:outlines].sum { |c| c.length + 0.8 } + r[:holes].flatten.sum { |c| c.length - 0.8 }
    assert_in_delta want, f[:length], 1e-3
  end

  def test_anywhere
    p = Frame.from_normal(V3[500, 80, 900], V3[1, 2, 0.4])
    r = make(plane: p, lid: 'full')
    assert_in_delta shell(200, 150, 80, 6, true), total(r), 1e-3
    r[:plates].each { |m| assert_solid m }
    local = r[:plates].flat_map(&:verts).map { |v| p.local(v) }
    assert_in_delta 0, local.map(&:z).min, 1e-6
    assert_in_delta 100, local.map(&:x).max, 1e-6
  end

  def test_odd_sizes
    r = make(width: 20, depth: 16, height: 10, thickness: 6)
    assert(@warnings.any? { |w| w.include?('too short for fingers') })
    assert_in_delta shell(20, 16, 10, 6, false), total(r), 1e-6
    r[:plates].each { |m| assert_solid m }
    assert_match(/too small for a sheet/, assert_raises(CricketError) { make(width: 10) }.message)
    assert_match(/larger finger/, assert_raises(CricketError) { make(width: 1e6, finger: 1) }.message)
    t = ms { make(width: 3000, depth: 2000, finger: 20, across: 40, along: 30) }
    assert_operator t, :<, 3000
  end
end
