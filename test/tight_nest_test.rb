# frozen_string_literal: true

require_relative 'solid_helper'

# Packing by true outlines. Distances are measured here on their own, edge against edge.
class TightNestTest < Minitest::Test
  include SolidHelper

  def tight(parts, **o) = node('nest', **{ parts: parts, packing: 'tight' }.merge(o))

  def mixed(n, seed)
    r = Random.new(seed)
    Array.new(n) do |i|
      s = 0.5 + r.rand
      c = case i % 6
          when 0 then ell(110 * s)
          when 1 then star(130 * s, 50 * s, 5)
          when 2 then circle(80 * s, 36)
          when 3 then poly([0, 0], [300 * s, 0], [0, 200 * s])
          when 4 then rect(220 * s, 120 * s)
          else poly([0, 0], [320 * s, 0], [320 * s, 180 * s], [260 * s, 180 * s], [260 * s, 60 * s], [60 * s, 60 * s], [60 * s, 180 * s], [0, 180 * s])
          end
      c.transform(Xform.translate(V3[i * 1000, r.rand(500.0), 0]))
    end
  end

  # The outline and holes of a part on its sheet, as flat loops. A plate gives the rims of its top.
  def loops(part, holes)
    return [part, *holes].map { |c| c.points.map { |p| [p.x, p.y] } } if part.is_a?(Curve)

    Cutting.rims(part)
  end

  def covers?(loops, x, y) = loops.count { |l| Poly.inside_2d?(l, x, y) }.odd?

  def point_to_edge(px, py, a, b)
    dx = b[0] - a[0]
    dy = b[1] - a[1]
    l = (dx * dx) + (dy * dy)
    t = l.zero? ? 0 : ((((px - a[0]) * dx) + ((py - a[1]) * dy)) / l).clamp(0, 1)
    Math.hypot(a[0] + (t * dx) - px, a[1] + (t * dy) - py)
  end

  def distance(p, q)
    return 0 if covers?(p, *q[0][0]) || covers?(q, *p[0][0])

    edges = [p, q].map { |k| k.flat_map { |l| l.each_index.map { |i| [l[i - 1], l[i]] } } }
    edges[0].map do |a, b|
      edges[1].map do |c, d|
        next 0 if Poly.segments_cross?(a, b, c, d)

        [point_to_edge(*a, c, d), point_to_edge(*b, c, d), point_to_edge(*c, a, b), point_to_edge(*d, a, b)].min
      end.min
    end.min
  end

  def assert_apart(r, gap, margin, width, height)
    laid = r[:parts].each_with_index.map { |p, i| p && loops(p, r[:holes][i]) }
    boxes = laid.map { |l| l && [l[0].map(&:first).minmax, l[0].map(&:last).minmax] }
    boxes.each_with_index do |b, i|
      next unless b

      o = r[:sheet_planes][r[:sheet_numbers][i] - 1].origin
      assert_operator b[0][0] - o.x, :>=, margin - 1e-6, "part #{i + 1}"
      assert_operator b[1][0] - o.y, :>=, margin - 1e-6, "part #{i + 1}"
      assert_operator b[0][1] - o.x, :<=, width - margin + 1e-6, "part #{i + 1}"
      assert_operator b[1][1] - o.y, :<=, height - margin + 1e-6, "part #{i + 1}"
    end
    closest = Float::INFINITY
    laid.each_index.select { |i| laid[i] }.combination(2) do |i, j|
      a = boxes[i]
      b = boxes[j]
      next if [0, 1].any? { |k| a[k][0] > b[k][1] + gap || b[k][0] > a[k][1] + gap }

      d = distance(laid[i], laid[j])
      closest = d if d < closest
      assert_operator d, :>=, gap - 1e-6, "parts #{i + 1} and #{j + 1}"
      assert_operator d, :>, 0, "parts #{i + 1} and #{j + 1} overlap" if gap.positive?
    end
    closest
  end

  def reach(r)
    last = r[:sheets].size
    r[:parts].zip(r[:sheet_numbers]).select { |_, s| s == last }.map { |p, _| p.points.map(&:x).max }.max - r[:sheet_planes][-1].origin.x
  end

  def test_mixed_parts_keep_their_distance
    [[10, 10, 'quarter'], [3, 5, 'best'], [0.5, 0, 'none']].each_with_index do |(gap, margin, turning), k|
      parts = mixed(24, k)
      r = tight(parts, gap: gap, margin: margin, turning: turning, width: 1000, height: 700)
      closest = assert_apart(r, gap, margin, 1000, 700)
      assert_operator closest, :<, gap + 6, 'parts lie close together'
      parts.zip(r[:parts], r[:transforms]).each do |a, b, m|
        assert_in_delta a.length, b.length, 1e-6
        assert_in_delta 0, a.points[1].transform(m).distance(b.points[1]), 1e-9
      end
      boxes = node('nest', parts: parts, gap: gap, margin: margin, turning: turning, width: 1000, height: 700)
      assert_operator [r[:sheets].size, reach(r)] <=> [boxes[:sheets].size, reach(boxes) + 1e-6], :<=, 0
      share = parts.sum { |c| c.area.abs } / 700_000
      assert_in_delta share, r[:used].sum, 1e-9
    end
  end

  def test_tall_sheet_and_no_gap
    r = tight(mixed(18, 5), gap: 0, margin: 0, width: 500, height: 1300)
    assert_apart(r, 0, 0, 500, 1300)
    r = tight(mixed(18, 6), gap: 8, margin: 3, width: 500, height: 1300, turning: 'best')
    assert_apart(r, 8, 3, 500, 1300)
  end

  # Discs only fit in the middle of the rings.
  def test_small_parts_go_into_holes
    ring = circle(200, 64)
    hole = circle(150, 64)
    disc = circle(100, 48, [900, 0, 0])
    r = tight([disc, ring, disc, ring], holes: [[], [hole], [], [hole]], width: 850, height: 420, margin: 5, gap: 5)
    assert_equal [1] * 4, r[:sheet_numbers]
    assert_apart(r, 5, 5, 850, 420)
    assert_equal [0, 1, 0, 1], r[:holes].map(&:size)
    [1, 3].each { |i| assert_in_delta 0, r[:holes][i][0].centre.distance(r[:parts][i].centre), 1e-6 }
    assert_operator node('nest', parts: [disc, ring, disc, ring], holes: [[], [hole], [], [hole]], width: 850, height: 420, margin: 5, gap: 5)[:sheets].size, :>, 1
    # The same with plates in any plane, whose hole is part of the mesh.
    up = Xform.between(Frame.new, Frame.from_normal(V3[500, 80, 900], V3[1, 2, 0.4]))
    plates = [node('slab', curve: disc, thickness: 6), node('slab', curve: ring, holes: [hole], thickness: 6)].map { |m| m.transform(up) }
    p = tight(plates, width: 430, height: 420, margin: 5, gap: 5)
    assert_equal [1, 1], p[:sheet_numbers]
    assert_apart(p, 5, 5, 430, 420)
    p[:parts].each { |m| assert_solid m }
    assert(p[:parts].all? { |m| m.bounds.map { |b| b.z.round(6) } == [0, 6] })
  end

  def test_parts_hook_into_each_other
    triangles = Array.new(2) { poly([0, 0], [300, 0], [0, 200]) }
    assert_equal [2, 1], [node('nest', parts: triangles, width: 340, height: 230, margin: 2, gap: 5), tight(triangles, width: 340, height: 230, margin: 2, gap: 5)].map { |r| r[:sheets].size }
    u = poly([0, 0], [300, 0], [300, 200], [220, 200], [220, 80], [80, 80], [80, 200], [0, 200])
    r = tight([u, rect(100, 110)], width: 310, height: 210, margin: 2, gap: 5)
    assert_equal [1, 1], r[:sheet_numbers]
    assert_apart(r, 5, 2, 310, 210)
  end

  def test_turning
    parts = mixed(12, 9)
    angles = ->(r) { r[:from_planes].zip(r[:to_planes]).map { |a, b| V3.new(b.x.x, b.x.y, 0).then { |x| (Math.atan2(x.y, x.x) - Math.atan2(a.x.y, a.x.x)) * 180 / Math::PI % 360 } } }
    assert(angles.(tight(parts, turning: 'none')).all? { |a| [a, 360 - a].min < 1e-6 })
    assert(angles.(tight(parts)).all? { |a| ((a + 1) % 90) < 1.000001 })
    # Only at an angle does a long part fit.
    long = rect(620, 20)
    assert_raises(CricketError) { node('nest', parts: [long], width: 500, height: 480) }
    b = tight([long], width: 500, height: 480, turning: 'best')
    assert_apart(b, 10, 10, 500, 480)
  end

  def test_everything_follows_and_big_parts_are_left_out
    shape = ell(150)
    mark = line([20, 20, 0], [120, 20, 0])
    r = tight([shape, rect(5000, 5000), rect(100, 80, 0).transform(Xform.translate(V3[600, 0, 0]))], lines: [mark], labels: [line([620, 20, 0], [640, 20, 0])])
    assert_equal [1, nil, 1], r[:sheet_numbers]
    assert_equal [1, 0, 0], r[:lines].map(&:size)
    assert_equal [0, 0, 1], r[:labels].map(&:size)
    assert_nil r[:parts][1]
    assert(@warnings.any? { |w| w.include?('part 2 (5000 x 5000 mm)') })
    r[:lines][0][0].points.each { |p| assert r[:parts][0].contains?(p) }
    [0, 2].each { |i| assert r[:parts][i].contains?(r[:label_planes][i].origin) }
    again = node('orient', geometry: mark, from: r[:from_planes][0], to: r[:to_planes][0])
    again.points.zip(r[:lines][0][0].points).each { |a, b| assert_in_delta 0, a.distance(b), 1e-6 }
    assert_match(/Too big/, assert_raises(CricketError) { tight([rect(5000, 5000)]) }.message)
  end

  # A mesh is judged by all of its faces: one triangle of many is not its outline.
  def test_meshes_of_many_faces
    plate = node('slab', curve: star(200, 80, 6), thickness: 5)
    split = Mesh.new(plate.verts, plate.triangles)
    ball = node('sphere', radius: 90)
    sheet = Surface.new(Array.new(5) { |j| Array.new(5) { |i| V3[i * 60, j * 40, 0] } }).to_mesh
    r = tight([split, ball, sheet, sheet.flip, split], width: 900, height: 500, gap: 6)
    boxes = r[:parts].map(&:bounds)
    outlines = r[:parts].map do |m|
      [Fabrication.hull_2d(m.verts.map { |v| [v.x, v.y] })]
    end
    stars = [0, 4].map { |i| (m = r[:parts][i]) && Cutting.rims(Mesh.new(plate.verts.map { |v| v.transform(r[:transforms][i]) }, plate.faces, holes: plate.holes)) }
    outlines[0] = stars[0]
    outlines[4] = stars[1]
    outlines.each_index.to_a.combination(2) do |i, j|
      next unless r[:sheet_numbers][i] == r[:sheet_numbers][j]

      assert_operator distance(outlines[i], outlines[j]), :>=, 6 - 1e-6, "#{i} #{j} #{boxes[i]}"
    end
  end

  def test_same_input_same_result
    a, b = Array.new(2) { tight(mixed(14, 3), width: 900, height: 600) }
    a[:to_planes].zip(b[:to_planes]).each { |p, q| assert_equal p, q }
  end

  def test_silly_sizes
    [{ width: 1e7, height: 1e7 }, { width: 1e7, height: 130 }, { gap: 0, margin: 0 }, { gap: 3000 }, { width: 130, height: 1e7, gap: 0.0001 }].each do |o|
      r = tight([rect(100, 100), circle(50, 12), ell(30)], **o)
      assert_equal 3, r[:parts].compact.size
      assert_apart(r, o[:gap] || 10, o[:margin] || 10, o[:width] || 2440, o[:height] || 1220) unless o[:gap] == 3000
    end
    thin = poly([0, 0], [900, 0], [900, 1e-4], [0, 1e-4])
    assert_equal 2, tight([thin, rect(50, 50)])[:parts].compact.size
    same = tight(Array.new(30) { rect(300, 200) }, gap: 0, margin: 0, width: 3000, height: 1200)
    assert_equal 1, same[:sheets].size, 'never worse than boxes'
  end

  def test_speed
    [[100, 5], [300, 15]].each do |n, most|
      parts = mixed(n, 2)
      a = node('nest', parts: parts)
      r = nil
      t = Process.times.then { |c| c.utime + c.stime }
      r = tight(parts)
      t = Process.times.then { |c| c.utime + c.stime } - t
      assert_operator t, :<, most * 1.5
      assert_operator r[:sheets].size - 1 + (reach(r) / 2440), :<, (a[:sheets].size - 1 + (reach(a) / 2440)) * 0.85
      closest = assert_apart(r, 10, 10, 2440, 1220)
      puts "tight: #{n} parts on #{r[:sheets].size} sheets instead of #{a[:sheets].size}, #{t.round(1)} s, closest #{closest.round(2)} mm"
    end
  end
end
