# frozen_string_literal: true

require_relative 'solid_helper'

# True circles and arcs for laser cutting. test/cutting_check.py reads the files with another program.
class CuttingTest < Minitest::Test
  include SolidHelper

  C = Cricket::Cutting

  def ring(n, r, x = 0.0, y = 0.0) = Array.new(n) { |i| a = 2 * Math::PI * i / n; [x + (r * Math.cos(a)), y + (r * Math.sin(a))] }

  def bow(x, y, r, from, to, n) = Array.new(n + 1) { |i| a = (from + ((to - from) * i / n.to_f)) * Math::PI / 180; [x + (r * Math.cos(a)), y + (r * Math.sin(a))] }

  # A rectangle with round corners of 6 edges each.
  def rounded(w, h, r, n = 6)
    bow(w - r, r, r, -90, 0, n) + bow(w - r, h - r, r, 0, 90, n) + bow(r, h - r, r, 90, 180, n) + bow(r, r, r, 180, 270, n)
  end

  def test_a_circle_is_found_whatever_its_edges
    [16, 24, 48, 96, 360].each do |n|
      [1, -1].each do |way|
        c = C.trace(ring(n, 12.5, 100, 40).rotate(5).then { |l| way == 1 ? l : l.reverse }, true)
        assert_kind_of C::Circle, c, "#{n} edges"
        assert_in_delta 12.5, c.r, 1e-9
        assert_in_delta 100, c.x, 1e-9
        assert_in_delta 40, c.y, 1e-9
      end
    end
  end

  def test_real_corners_stay
    [3, 4, 6, 8, 12].each do |n|
      p = C.trace(ring(n, 50), true)
      assert_equal [n, 0], [p.points.size, p.arcs], "polygon of #{n}"
    end
    assert_kind_of C::Circle, C.trace(ring(12, 50), true, turn: 31)
  end

  def test_rounded_rectangle
    want = (2 * (200 - 30)) + (2 * (100 - 30)) + (2 * Math::PI * 15)
    30.times do |k|
      p = C.trace(rounded(200, 100, 15).rotate(k), true)
      assert_equal [8, 4], [p.points.size, p.arcs], "starting at #{k}"
      assert_in_delta want, p.length, 1e-6
      assert_equal [0, 0, 200, 100], p.box.map { |v| v.round(6) }
      p.edges.reject { |a, _| a[2].zero? }.each { |a, b| assert_in_delta 15, C.arc(a, b)[1], 1e-6 }
    end
  end

  def test_open_and_large_arcs
    p = C.trace(bow(0, 0, 80, 10, 300, 40), false)
    assert_equal 2, p.arcs, 'more than half a circle is written as two arcs'
    assert_in_delta 80 * 290 * Math::PI / 180, p.length, 1e-6
    p = C.trace([[0, 0], [100, 0]] + bow(100, 30, 30, -90, 90, 12) + [[0, 60]], false)
    assert_equal [4, 1, false], [p.points.size, p.arcs, p.closed]
  end

  # Slot, keyhole and a disc with a flat side: arcs of every size joined to lines.
  def test_common_outlines
    slot = bow(50, 0, 8, -90, 90, 12) + bow(0, 0, 8, 90, 270, 12)
    assert_equal [4, 2], C.trace(slot, true).then { |p| [p.points.size, p.arcs] }
    assert_in_delta 100 + (2 * Math::PI * 8), C.trace(slot, true).length, 1e-6
    flat = bow(0, 0, 40, -60, 240, 48)
    assert_in_delta (40 * 300 * Math::PI / 180) + 40, C.trace(flat, true).length, 1e-6
  end

  # Free curves become arcs that stay within the tolerance.
  def test_free_curves_stay_close
    rng = Random.new(3)
    12.times do |k|
      c = Cricket::Curve.interpolate(Array.new(7) { |i| Cricket::V3.new((i * 60) + rng.rand(30.0), rng.rand(120.0), 0) }, samples: 20)
      pts = c.points.map { |p| [p.x, p.y] }
      p = C.trace(pts, false, tolerance: 0.05)
      assert_operator p.points.size, :<, pts.size * 0.7
      assert_operator (p.length - c.length).abs, :<, 0.5, "curve #{k}"
      pts.each { |q| assert_operator gap(p, q), :<=, 0.0501 }
    end
  end

  def gap(path, q)
    path.edges.map do |a, b|
      if a[2].zero?
        l = Math.hypot(b[0] - a[0], b[1] - a[1])
        t = ((((q[0] - a[0]) * (b[0] - a[0])) + ((q[1] - a[1]) * (b[1] - a[1]))) / (l * l)).clamp(0, 1)
        Math.hypot(a[0] + (t * (b[0] - a[0])) - q[0], a[1] + (t * (b[1] - a[1])) - q[1])
      else
        c, r, from, sweep = C.arc(a, b)
        at = Math.atan2(q[1] - c[1], q[0] - c[0]) * 180 / Math::PI
        on = ((at - from) % 360) <= sweep
        on ? (Math.hypot(q[0] - c[0], q[1] - c[1]) - r).abs : [a, b].map { |e| Math.hypot(q[0] - e[0], q[1] - e[1]) }.min
      end
    end.min
  end

  # A plate from a drawing, with 40 holes, standing anywhere: through the sheet and into the file.
  def test_plate_with_holes_from_sheet_to_file
    outline = Cricket::Curve.new(rounded(400, 200, 25).map { |x, y| Cricket::V3.new(x, y, 0) }, closed: true)
    holes = Array.new(40) { |i| Cricket::Curve.circle(Cricket::Frame.new(Cricket::V3.new(40 + ((i % 10) * 35), 40 + ((i / 10) * 40), 0)), 5 + (i % 3), 24) }
    plate = node('slab', curve: outline, holes: holes, thickness: 6)
    plate = plate[:mesh] if plate.is_a?(Hash)
    up = Cricket::Xform.between(Cricket::Frame.new, Cricket::Frame.from_normal(Cricket::V3.new(500, 80, 900), Cricket::V3.new(1, 2, 0.4)))
    refused = assert_raises(Cricket::CricketError) { node('cut_file', cut: [plate.transform(up)]) }
    assert_match(/does not lie flat/, refused.message)
    sheet = node('nest', parts: [plate.transform(up)], width: 1000, height: 600)
    r = node('cut_file', cut: sheet[:parts], sheets: sheet[:sheets])
    assert_equal 40, r[:circles]
    assert_equal 4, r[:file].arcs
    want = (2 * 350) + (2 * 150) + (50 * Math::PI) + holes.each_index.sum { |i| 2 * Math::PI * (5 + (i % 3)) }
    assert_in_delta want, r[:length], 1e-3
    assert_kind_of C::Path, r[:file].cut.last, 'the outline is cut after its holes'
    assert_equal 41, r[:lines].size
    assert_equal 41, r[:file].dxf.scan(/\r\n(CIRCLE|POLYLINE)\r\n(?=  8\r\nCUT)/).size
  end

  def test_doubles_open_lines_and_layers
    c = Cricket::Curve.circle(Cricket::Frame.new, 20, 48)
    l = line([0, 0, 0], [50, 0, 0])
    r = node('cut_file', cut: [c, c, l], engrave: [line([0, 5, 0], [50, 5, 0])])
    assert_equal 1, r[:circles]
    assert_match(/1 double line left out/, r[:report])
    assert_match(/1 cutting line not closed/, r[:report])
    svg = r[:file].svg
    assert_includes svg, '<circle cx="20" cy="20" r="20"/>'
    assert_includes svg, '<g id="ENGRAVE" stroke="#0000ff">'
    assert_match(/width="70mm" height="40mm"/, svg)
    assert_raises(Cricket::CricketError) { node('cut_file', cut: []) }
    assert_raises(Cricket::CricketError) { node('cut_file', cut: [Cricket::V3.new(0, 0, 0)]) }
  end

  def test_many_holes_quickly
    many = Array.new(1500) { |i| Cricket::Curve.circle(Cricket::Frame.new(Cricket::V3.new((i % 50) * 20, (i / 50) * 20, 0)), 6, 48) }
    t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    assert_equal 1500, node('cut_file', cut: many)[:circles]
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - t, :<, 4
  end

  # ---- cut width -----------------------------------------------------------------

  def curve(pts) = Cricket::Curve.new(pts.map { |x, y| Cricket::V3.new(x, y, 0) }, closed: true)
  def cut(list, kerf, **more) = node('cut_file', cut: list, kerf: kerf, **more)
  def paths(r) = r[:file].cut
  def corners(path) = path.points.map { |x, y,| [x.round(6) + 0.0, y.round(6) + 0.0] }.sort

  def test_no_cut_width_changes_nothing
    list = [curve(rounded(200, 100, 15)), circle(20, 48, [60, 50, 0]), line([0, -5, 0], [9, -5, 0])]
    a = node('cut_file', cut: list)
    b = cut(list, 0)
    assert_equal [a[:file].dxf, a[:file].svg, a[:report]], [b[:file].dxf, b[:file].svg, b[:report]]
    assert_equal list.map { |c| c.points.map { |p| [p.x, p.y] } }, b[:lines].map { |c| c.points.map { |p| [p.x, p.y] } }
    refute_match(/Cut width/, b[:report])
  end

  def test_cut_width_on_plain_shapes
    r = cut([curve(rounded(200, 100, 15)), circle(20, 48, [60, 50, 0]), poly([120, 30], [160, 30], [160, 70], [120, 70])], 0.4)
    ring, hole, outer = paths(r).sort_by(&:area)
    assert_equal [[60, 50, 19.8]], [ring, hole].grep(C::Circle).map { |c| [c.x, c.y, c.r].map { |v| v.round(9) } }
    square = [ring, hole].grep(C::Path)[0]
    assert_equal [[120.2, 30.2], [120.2, 69.8], [159.8, 30.2], [159.8, 69.8]], corners(square)
    assert_equal [8, 4], [outer.points.size, outer.arcs]
    outer.edges.reject { |a, _| a[2].zero? }.each { |a, b| assert_in_delta 15.2, C.arc(a, b)[1], 1e-9 }
    assert_equal [-0.2, -0.2, 200.2, 100.2], outer.box.map { |v| v.round(9) }
    assert_match(/Cut width 0.4 mm: 1 outline moved 0.2 mm outwards, 2 holes 0.2 mm inwards/, r[:report])
    assert_in_delta (2 * 170) + (2 * 70) + (2 * Math::PI * 15.2) + (4 * 39.6) + (2 * Math::PI * 19.8), r[:length], 1e-6
    r[:lines].each { |c| assert c.closed }
    # Seen from any side and drawn either way round.
    back = cut([rect(100, 50).reverse], 2)
    assert_equal [[-1, -1], [-1, 51], [101, -1], [101, 51]], corners(paths(back)[0])
  end

  # A part in the hole of another part, with a hole of its own.
  def test_cut_width_goes_by_nesting
    r = cut([rect(300, 300), circle(100, 64, [150, 150, 0]), circle(60, 64, [150, 150, 0]), circle(10, 32, [150, 150, 0]), circle(5, 32, [20, 20, 0])], 1)
    assert_equal [4.5, 9.5, 60.5, 99.5], paths(r).grep(C::Circle).map { |c| c.r.round(6) }.sort
    assert_equal [-0.5, -0.5, 300.5, 300.5], paths(r).grep(C::Path)[0].box
    # The same line twice, a hair apart, must not turn a part into a hole.
    twice = cut([rect(300, 300), rect(300, 300).transform(Cricket::Xform.translate(Cricket::V3.new(0.006, 0.006, 0)))], 1)
    assert_equal 1, paths(twice).size
    assert_in_delta 301, paths(twice)[0].box.then { |b| b[2] - b[0] }, 1e-6
    assert_match(/double line/, twice[:report])
  end

  def test_open_lines_and_engraving_stay
    l = line([500, 0, 0], [600, 0, 0])
    r = cut([rect(100, 100), l], 3, engrave: [circle(10, 32, [50, 50, 0])], sheets: [rect(1000, 500)])
    assert_equal [[500, 0], [600, 0]], corners(paths(r).find { |s| !s.closed? })
    assert_equal [500, 600], r[:lines].find { |c| !c.closed }.points.map { |p| p.x.round }
    assert_in_delta 10, r[:file].layers['ENGRAVE'][0].r, 1e-9
    assert_equal [0, 0, 1000, 500], r[:file].layers['SHEET'][0].box
  end

  def test_places_too_narrow_for_the_cut
    r = cut([rect(100, 100), circle(2, 32, [50, 50, 0]), circle(20, 32, [20, 20, 0])], 5)
    assert_equal [17.5], paths(r).grep(C::Circle).map { |c| c.r.round(9) }
    assert_match(/1 hole narrower than the cut width/, r[:report])
    slot = ->(w) { poly([0, 0], [100, 0], [100, 50], [50 + w, 50], [50 + w, 20], [50, 20], [50, 50], [0, 50]) }
    assert_equal 8, paths(cut([slot.(5)], 4))[0].points.size
    exact = cut([slot.(4)], 4)
    assert_equal 8, paths(exact)[0].points.size, 'a slot as wide as the router bit is still cut'
    refute_match(/narrower/, exact[:report])
    gone = cut([slot.(3)], 4)
    assert_in_delta 104 * 54, paths(gone)[0].area, 0.5
    assert_match(/1 outline with a place narrower/, gone[:report])
    # A hole with a narrow neck falls apart into two holes.
    neck = poly([10, 10], [50, 10], [50, 29], [70, 29], [70, 10], [110, 10], [110, 50], [70, 50], [70, 31], [50, 31], [50, 50], [10, 50])
    two = cut([rect(120, 60), neck], 4)
    assert_equal 3, paths(two).size
    assert_equal [36 * 36] * 2, paths(two).map { |s| s.area.round }.min(2)
    close = cut([rect(100, 100), rect(100, 100).transform(Cricket::Xform.translate(Cricket::V3.new(101, 0, 0)))], 2)
    assert_match(/2 outlines run into each other/, close[:report])
    assert_raises(Cricket::CricketError) { cut([rect(10, 10)], -1) }
  end

  # Thin points get a round end instead of a long spike; blunt ones stay sharp.
  def test_no_spikes
    thin = paths(cut([poly([0, 0], [100, 0], [0, 4])], 6))[0]
    assert_operator thin.box[2], :<=, 103.001
    assert_equal 1, thin.arcs
    blunt = paths(cut([poly([0, 0], [100, 0], [0, 70])], 6))[0]
    assert_equal [3, 0], [blunt.points.size, blunt.arcs]
    # Every side of the larger triangle is 3 mm away: its sides grow with the radius of the circle inside it.
    round = (100 + 70 - Math.hypot(100, 70)) / 2
    assert_in_delta 3500 * (((round + 3) / round)**2), blunt.area, 1e-6
  end

  # Odd shapes, checked by distance: the cut keeps exactly half its width from the part, everywhere.
  def test_cut_width_on_odd_shapes
    rng = Random.new(11)
    40.times do |k|
      n = 5 + rng.rand(20)
      bump = 20 + rng.rand(50.0)
      pts = Array.new(n) { |i| a = 2 * Math::PI * i / n; q = 40 + rng.rand(bump); Cricket::V3.new(q * Math.cos(a), q * Math.sin(a), 0) }
      shape = k.even? ? pts : Cricket::Curve.interpolate(pts, closed: true, samples: 6).points
      s = C.trace(shape.map { |p| [p.x, p.y] }, true)
      flat = C::Kerf.outline(s)
      next if flat.each_index.any? { |i| (i + 2...flat.size).any? { |j| (i.positive? || j < flat.size - 1) && Cricket::Poly.segments_cross?(flat[i], flat[(i + 1) % flat.size], flat[j], flat[(j + 1) % flat.size]) } }

      [0.1, 2.0, -0.1, -4.0].each do |d|
        got, note = C::Kerf.path(s, d)
        refute_equal :stuck, note
        got.each do |g|
          near = C::Kerf.outline(g).map { |q| gap(s, q) }
          assert_operator near.min, :>, d.abs - 0.002, "shape #{k} by #{d}"
          assert_operator near.max, :<, d.abs * 4.1
        end
        assert_equal 1, got.size if d.positive?
      end
    end
  end

  def test_cut_width_speed
    many = Array.new(1500) { |i| Cricket::Curve.circle(Cricket::Frame.new(Cricket::V3.new((i % 50) * 20, (i / 50) * 20, 0)), 6, 24) } + [rect(1100, 700).transform(Cricket::Xform.translate(Cricket::V3.new(-50, -50, 0)))]
    file = node('cut_file', cut: many)[:file]
    t = Process.times.then { |c| c.utime + c.stime }
    file.widen!(0.2)
    assert_operator Process.times.then { |c| c.utime + c.stime } - t, :<, 2
    assert_equal [5.9], file.cut.grep(C::Circle).map { |c| c.r.round(6) }.uniq
  end

  # The worst kink of a path, leaving out what is more than a bend in a curve.
  def kink(path)
    ways = path.edges.map { |a, b| c = Math.atan2(b[1] - a[1], b[0] - a[0]); h = 2 * Math.atan(a[2]); [c - h, c + h] }
    ways.each_index.filter_map { |i| (((ways[i][0] - ways[i - 1][1]) * 180 / Math::PI + 180) % 360 - 180).abs unless i.zero? && !path.closed }.select { |x| x < 18 }.max.to_f
  end

  def test_area_counts_the_arcs
    slab = Cutting.trace(round_box(150, 150, 30), true)
    assert_operator slab.arcs, :>=, 4
    assert_in_delta (150 * 150) - ((4 - Math::PI) * 30 * 30), slab.area, 1
  end

  def round_box(w, h, r)
    [[w - r, h - r, 0], [r, h - r, 90], [r, r, 180], [w - r, r, 270]].flat_map do |x, y, from|
      (0..16).map { |k| a = (from + (k * 90.0 / 16)) * Math::PI / 180; [x + (r * Math.cos(a)), y + (r * Math.sin(a))] }
    end
  end

  def test_free_curves_flow
    [24, 60, 200, 1000].each do |n|
      pts = Array.new(n) { |i| t = 2 * Math::PI * i / n; [300 * Math.cos(t), 120 * Math.sin(t)] }
      s = C.trace(pts, true, smooth: true)
      assert_operator kink(s), :<, 0.3, n
      assert_in_delta Math::PI * 300 * 120, C::Kerf.area(s), 113_097 * 0.003, n
      pts.each { |q| assert_operator gap(s, q), :<, 0.021, n }
      wide = C::Kerf.path(s, 3.0)[0]
      assert_operator kink(wide[0]), :<, 0.3, "#{n}, with the cut width"
    end
    wave = Array.new(41) { |i| [i * 10.0, 40 * Math.sin(i / 6.0)] }
    assert_operator kink(C.trace(wave, false, smooth: true)), :<, 0.3
    board = C.trace(wave + [[400, -200], [0, -200]], true, smooth: true)
    assert_operator kink(board), :<, 0.3
    [[400, -200], [0, -200], wave[0], wave[-1]].each { |x, y| assert board.points.any? { |a, b| Math.hypot(a - x, b - y) < 1e-9 }, 'corners stay' }
  end

  def test_smooth_leaves_lines_arcs_and_corners_alone
    six = Array.new(6) { |i| t = i * Math::PI / 3; [Math.cos(t) * 50, Math.sin(t) * 50] }
    round = [[280, 180, 0], [20, 180, 90], [20, 20, 180], [280, 20, 270]].flat_map { |x, y, a| (0..12).map { |i| t = (a + (7.5 * i)) * Math::PI / 180; [x + (20 * Math.cos(t)), y + (20 * Math.sin(t))] } }
    [six, round].each { |l| assert_equal C.trace(l, true).key, C.trace(l, true, smooth: true).key }
    assert_kind_of C::Circle, C.trace(Array.new(40) { |i| t = i * Math::PI / 20; [Math.cos(t) * 50, Math.sin(t) * 50] }, true, smooth: true)
    egg = Cricket::Curve.new(Array.new(30) { |i| t = i * Math::PI / 15; Cricket::V3.new(60 * Math.cos(t), 30 * Math.sin(t)) }, closed: true)
    arcs = ->(on) { node('cut_file', cut: [egg], smooth: on)[:file].cut[0].arcs }
    assert_operator arcs.(true), :>, arcs.(false)
  end
end
