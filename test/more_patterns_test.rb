# frozen_string_literal: true

require_relative 'solid_helper'

class MorePatternsTest < Minitest::Test
  include SolidHelper

  REGULAR = Tilings::REGULAR.keys
  PENROSE = ['penrose rhombs', 'penrose kites and darts'].freeze

  def xy(curve) = curve.points.map { |p| [p.x, p.y] }

  # The sides of all outlines, with each corner as a number: { [from, to] => how often }
  def sides_of(curves)
    near = PointHash.new(1e-3)
    spots = []
    h = Hash.new(0)
    curves.each do |c|
      l = c.points.map { |p| near.near(p) || (near.add(p, spots.size) && (spots << p).size - 1) }
      l.each_with_index { |b, i| h[[l[i - 1], b]] += 1 }
    end
    [h, spots]
  end

  # No side twice in the same direction, and every side well inside the area has a partner the other way.
  def assert_side_to_side(tiles, w, d, name)
    h, spots = sides_of(tiles)
    assert_equal 1, h.values.max, "#{name}: two tiles on top of each other"
    loose = h.keys.reject { |a, b| h.key?([b, a]) }.select { |a, b| m = spots[a].lerp(spots[b], 0.5); m.x.between?(1, w - 1) && m.y.between?(1, d - 1) }
    assert_empty loose, "#{name}: sides without a partner"
  end

  def test_tilings_cover_the_area
    (REGULAR + PENROSE).each do |kind|
      w, d = 1430, 970
      cut = node('tiling', kind: kind, size: 130, width: w, depth: d)
      assert_in_delta w * d, cut[:tiles].sum(&:area), 0.01, kind
      assert_equal cut[:tiles].size, cut[:kinds].size
      over = node('tiling', kind: kind, size: 130, width: w, depth: d, edges: 'over')
      assert_side_to_side(over[:tiles], w, d, kind)
      whole = node('tiling', kind: kind, size: 130, width: w, depth: d, edges: 'whole')
      whole[:tiles].each { |t| t.points.each { |p| assert p.x.between?(-0.01, w + 0.01) && p.y.between?(-0.01, d + 0.01) } }
      # Tiles of one kind are equal, and lie the same way on their planes.
      shapes = Hash.new { |h, k| h[k] = [] }
      whole[:tiles].zip(whole[:kinds], whole[:planes]) { |t, k, f| shapes[k] << t.points.map { |p| f.local(p) }.map { |p| [p.x.round(3) + 0.0, p.y.round(3) + 0.0] }.sort }
      shapes.each { |k, l| l.each { |s| s.flatten.zip(l[0].flatten) { |a, b| assert_in_delta a, b, 0.0021, "#{kind} #{k}" } } }
      next if PENROSE.include?(kind)

      over[:tiles].each { |t| t.points.each_with_index { |b, i| assert_in_delta 130, t.points[i - 1].distance(b), 1e-6, kind } }
    end
  end

  def test_tiling_that_goes_round
    REGULAR.each do |kind|
      o = node('tiling', kind: kind, size: 100, width: 2000, depth: 1200, fit: true, edges: 'repeat')
      n = 2000 / o[:repeat_x]
      assert_in_delta n.round, n, 1e-9, kind
      # Moved one width to the side it fits on to itself.
      twice = o[:tiles] + o[:tiles].map { |t| t.transform(Xform.translate(V3[2000, 0, 0])) }
      h, spots = sides_of(twice)
      assert_equal 1, h.values.max, kind
      reach = o[:repeat_y] + 100
      loose = h.keys.reject { |a, b| h.key?([b, a]) }.map { |a, b| spots[a].lerp(spots[b], 0.5) }.select { |m| m.x.between?(400, 3600) && m.y.between?(reach, 1200 - reach) }
      assert_empty loose, kind
    end
  end

  # Cutting every half tile up again gives Fibonacci numbers, and the area never changes.
  def test_penrose_counts
    { 'penrose rhombs' => [[10, 0], [10, 10], [20, 30], [50, 80], [130, 210]], 'penrose kites and darts' => [[10, 0], [20, 10], [50, 30], [130, 80], [340, 210]] }.each do |kind, counts|
      halves = Tilings.wheel(kind, 1.0)
      area = halves.sum { |_, a, b, c| Poly.area_2d([a, b, c]).abs }
      counts.each do |count|
        assert_equal count, [0, 1].map { |k| halves.count { |h| h[0] == k } }, kind
        assert_in_delta area, halves.sum { |_, a, b, c| Poly.area_2d([a, b, c]).abs }, 1e-9
        halves = Tilings.halves(kind, halves)
      end
    end
    o = node('tiling', kind: 'penrose rhombs', size: 60, width: 3000, depth: 3000)
    many, few = o[:kinds].tally.values.sort.reverse
    assert_in_delta 1.618, many / few.to_f, 0.06
  end

  def test_tiling_in_an_outline
    [circle(600, 48, [300, 200, 0]), star(700, 350, 5), circle(500, 30, [0, 0, 400], [1, 1, 1])].each do |c|
      assert_in_delta c.area.abs, node('tiling', area: c, size: 90)[:tiles].sum { |t| t.area.abs }, 1, 'cut'
    end
    assert_raises(CricketError) { node('tiling', size: 0.5, width: 1e5, depth: 1e5) }
  end

  # ---- stars ----------------------------------------------------------------------------------

  def test_stars_cover_the_border
    border = rect(1200, 800)
    ['octagons and squares', 'dodecagons and triangles', 'hexagons', 'dodecagons, hexagons and squares', 'penrose rhombs'].each do |kind|
      tiles = node('tiling', kind: kind, size: 140, width: 1200, depth: 800, edges: 'over')[:tiles]
      [25, 55, 72].each do |angle|
        o = node('star_pattern', tiles: tiles, angle: angle, border: border)
        assert_in_delta 960_000, o[:openings].sum(&:area), 1, "#{kind} at #{angle}"
        assert_equal o[:openings].size, o[:stars].size
      end
    end
  end

  # Every line crosses the middle of a side at the contact angle, and runs straight on in the next tile.
  def test_lines_run_on
    [['octagons and squares', 1], ['dodecagons, hexagons and squares', 2], ['hexagons, squares and triangles', 1]].each do |kind, reach|
      tiles = node('tiling', kind: kind, size: 200, width: 1500, depth: 1200, edges: 'over')[:tiles]
      h, spots = sides_of(tiles)
      o = node('star_pattern', tiles: tiles, angle: 64, reach: reach)
      parts = o[:lines].flat_map { |c| pts = c.closed ? c.points + [c.points[0]] : c.points; pts.each_cons(2).to_a }
      inner = h.keys.select { |a, b| a < b && h.key?([b, a]) }
      refute_empty inner
      inner.each do |a, b|
        m = spots[a].lerp(spots[b], 0.5)
        along = (spots[b] - spots[a]).normalize
        through = parts.select { |p, q| Poly.distance_2d([[p.x, p.y], [q.x, q.y]], m.x, m.y) < 1e-6 && p.distance(m) > 1 && q.distance(m) > 1 }
        assert_equal 2, through.size, "#{kind}: two lines run straight through the middle of a side"
        through.each { |p, q| assert_in_delta Math.cos(64 * Math::PI / 180), (q - p).normalize.dot(along).abs, 1e-9 }
      end
      assert_empty @warnings
    end
  end

  def test_stars_are_counted_and_strips_keep_their_width
    o = node('tiling', kind: 'dodecagons and triangles', size: 200, width: 2000, depth: 1500, edges: 'over')
    s = node('star_pattern', tiles: o[:tiles], angle: 65)
    assert_equal o[:tiles].count { |t| t.points.size == 12 }, s[:stars].count(12)
    s[:openings].zip(s[:stars]) { |c, n| assert_equal 24, c.points.size if n == 12 }
    thin = node('star_pattern', tiles: o[:tiles], angle: 65, width: 16)
    lines = s[:lines].flat_map { |c| (c.closed ? c.points + [c.points[0]] : c.points).map { |p| [p.x, p.y] }.each_cons(2).to_a }
    thin[:openings].first(60).each do |c|
      c.points.each { |p| assert_operator lines.map { |l| Poly.distance_2d(l, p.x, p.y) }.min, :>=, 8 - 1e-6 }
    end
  end

  def test_star_screen_chain
    border = rect(1200, 800)
    tiles = node('tiling', kind: 'octagons and squares', size: 130, width: 1200, depth: 800, edges: 'over')[:tiles]
    s = node('star_pattern', tiles: tiles, width: 14, border: rect(1180, 780).transform(Xform.translate(V3[10, 10, 0])))
    plate = node('perforate', boundary: border, holes: s[:openings], thickness: 12)
    assert_solid plate[:mesh]
    assert_equal s[:openings].size, plate[:kept]
    assert_in_delta (960_000 - s[:openings].sum { |c| c.area.abs }) * 12, plate[:mesh].volume, 1
    s[:lines].first(12).each { |c| assert_solid node('pipe', curve: c, radius: 5) }
    around = node('map_to_surface', geometry: s[:openings].first(20), surface: tower, width: 1200, depth: 800)
    assert_equal 20, around[:geometry].flatten.size
    assert around[:geometry].flatten.all?(&:closed)
    all = node('outline_boolean', a: tiles)
    assert_equal 1, all[:outlines].size
    assert_in_delta tiles.sum(&:area), all[:outlines][0].area.abs - all[:holes].flatten.sum { |h| h.area.abs }, 10
  end

  def test_stars_on_other_tiles
    hexes = node('tiling', kind: 'hexagons', size: 100, width: 900, depth: 900)[:tiles]
    refute_empty node('star_pattern', tiles: hexes)[:openings]
    cells = node('voronoi', points: scatter, boundary: rect)[:cells]
    o = node('star_pattern', tiles: cells, width: 6)
    refute_empty o[:openings]
    assert_match(/unequal sides/, @warnings.join)
    assert_raises(CricketError) { node('star_pattern', tiles: [rect, rect.transform(Xform.translate(V3[0, 0, 90]))]) }
  end

  def scatter(n = 30, seed = 2)
    r = Random.new(seed)
    Array.new(n) { V3[r.rand * 1000, r.rand * 600, 0] }
  end

  # ---- lines from rules -------------------------------------------------------------------------

  def test_line_lengths
    { 'hilbert' => ->(n) { 4**n - 1 }, 'hilbert loop' => ->(n) { 4**(n + 1) }, 'peano' => ->(n) { 9**n - 1 }, 'gosper' => ->(n) { 7**n }, 'dragon' => ->(n) { 2**n },
      'triangle' => ->(n) { 3**n }, 'snowflake' => ->(n) { 3 * 4**n }, 'island' => ->(n) { 4 * 8**n } }.each do |kind, count|
      (1..3).each do |n|
        o = node('line_rules', kind: kind, steps: n, size: 900)
        assert_equal 1, o[:curves].size
        assert_in_delta count.(n), o[:length] / o[:step], 1e-6, "#{kind} #{n}"
        lo, hi = o[:curves][0].bounds
        assert_in_delta 900, [hi.x - lo.x, hi.y - lo.y].max, 1e-6
        assert_in_delta 0, [lo.x, lo.y].map(&:abs).max, 1e-6
      end
    end
  end

  def test_space_filling_lines_visit_every_spot_once
    { 'hilbert' => 16 * 16, 'hilbert loop' => 32 * 32, 'peano' => nil }.each do |kind, spots|
      o = node('line_rules', kind: kind, steps: 4, size: 1000) unless kind == 'peano'
      o ||= node('line_rules', kind: kind, steps: 2, size: 1000)
      c = o[:curves][0]
      seen = (c.closed ? c.points + [c.points[0]] : c.points).each_cons(2).flat_map { |a, b| n = (a.distance(b) / o[:step]).round; (0...n).map { |k| a.lerp(b, k / n.to_f) } }
      seen << c.points[-1] unless c.closed
      seen.map! { |p| [(p.x / o[:step]).round, (p.y / o[:step]).round] }
      assert_equal seen.size, seen.uniq.size, kind
      assert_equal spots || 81, seen.size, kind
    end
  end

  def test_closed_lines_have_exact_areas
    (0..4).each do |n|
      o = node('line_rules', kind: 'snowflake', steps: n)
      first = Math.sqrt(3) / 4 * (o[:step] * 3**n)**2
      assert_in_delta first * (8 - (3 * (4 / 9.0)**n)) / 5, o[:curves][0].area.abs, 1e-3
    end
    o = node('line_rules', kind: 'island', steps: 3)
    assert_in_delta (o[:step] * 4**3)**2, o[:curves][0].area.abs, 1e-3
    assert_solid node('slab', curve: o[:curves][0], thickness: 20)
  end

  def test_own_rules_and_chains
    koch = node('line_rules', kind: 'own rules', start: 'F--F--F', rules: 'F=F+F--F+F', angle: 60, steps: 3)
    same = node('line_rules', kind: 'snowflake', steps: 3)
    koch[:curves][0].points.zip(same[:curves][0].points) { |a, b| assert_in_delta 0, a.distance(b), 1e-9 }
    tree = node('line_rules', kind: 'own rules', start: 'F', rules: 'F=F[+F][-F]', angle: 30, steps: 2)
    assert_operator tree[:curves].size, :>, 3
    line = node('line_rules', kind: 'hilbert', steps: 3)
    round = node('fillet_curve', curve: line[:curves][0], radius: line[:step] / 3)
    assert_solid node('pipe', curve: round, radius: 12)
    ['nonsense', '', '=F', 'F'].each { |t| assert_raises(CricketError) { node('line_rules', kind: 'own rules', rules: t) } }
    assert_raises(CricketError) { node('line_rules', kind: 'own rules', start: 'X', rules: 'X=XX', steps: 2) }
    assert_raises(CricketError) { node('line_rules', kind: 'gosper', steps: 20) }
  end

  # ---- mazes -------------------------------------------------------------------------------------

  # The openings of a maze, from the walls alone: which cells can be reached from the first?
  def reached(centres, walls, size)
    blocked = ->(a, b) { walls.any? { |p, q| Poly.segments_cross?(a, b, p, q) } }
    seen = { 0 => true }
    doors = 0
    queue = [0]
    queue.each do |i|
      centres.each_index do |j|
        next if j == i || Math.hypot(centres[i][0] - centres[j][0], centres[i][1] - centres[j][1]) > size * 1.01 || blocked.(centres[i], centres[j])

        doors += 1
        next if seen[j]

        seen[j] = true
        queue << j
      end
    end
    [seen.size, doors / 2]
  end

  def test_maze_reaches_every_cell_in_one_way
    [[0.9, 1], [0, 2], [1, 3]].each do |winding, seed|
      o = node('maze', columns: 9, rows: 7, size: 100, width: 10, winding: winding, seed: seed)
      walls = o[:walls].flat_map { |c| (c.closed ? c.points + [c.points[0]] : c.points).map { |p| [p.x, p.y] }.each_cons(2).to_a }
      centres = Array.new(63) { |k| [50 + (100 * (k % 9)), 50 + (100 * (k / 9))] }
      cells, doors = reached(centres, walls, 100)
      assert_equal 63, cells, 'every place can be reached'
      assert_equal 62, doors, 'by one way only'
      # Nothing stands in the way from gate to gate, which starts and ends outside the middle.
      xy(o[:way]).each_cons(2) { |a, b| refute(walls.any? { |p, q| Poly.segments_cross?(a, b, p, q) }, 'a wall across the way') }
      o[:outlines].zip(o[:holes]) { |c, hs| assert_solid node('slab', curve: c, holes: hs, thickness: 300) }
      # Walls: rim and inner sides that stay, each half a thickness longer at its free ends.
      assert_in_delta 100 * ((2 * 16) - 2 + (9 * 6) + (8 * 7) - 62), o[:walls].sum(&:length), 1e-6
    end
    some = node('maze', columns: 9, rows: 7, size: 100, width: 10, extra: 0.3)
    assert_operator some[:walls].sum(&:length), :<, node('maze', columns: 9, rows: 7, size: 100, width: 10)[:walls].sum(&:length)
  end

  def test_maze_on_other_cells
    { 'penrose rhombs' => 'whole', 'hexagons' => 'whole', 'octagons and squares' => 'cut' }.each do |kind, edges|
      tiles = node('tiling', kind: kind, size: 140, width: 1500, depth: 1100, edges: edges)[:tiles]
      o = node('maze', cells: tiles, width: 14)
      assert_equal 2, o[:outlines].size, "#{kind}: two gates cut the walls of a maze in two"
      closed = node('maze', cells: tiles, width: 14, gates: false)
      assert_equal 1, closed[:outlines].size
      assert_solid node('slab', curve: closed[:outlines][0], holes: closed[:holes][0], thickness: 200)
      assert_nil closed[:way]
    end
    apart = [rect(100, 100), rect(100, 100).transform(Xform.translate(V3[300, 0, 0]))]
    assert_raises(CricketError) { node('maze', cells: apart) }
  end

  def test_speed
    assert_operator ms { node('tiling', size: 60, width: 3000, depth: 2000, kind: 'penrose rhombs') }, :<, 2500
    assert_operator ms { node('maze', columns: 25, rows: 25) }, :<, 3000
    tiles = node('tiling', size: 120, width: 2000, depth: 1500, edges: 'over')[:tiles]
    assert_operator ms { node('star_pattern', tiles: tiles, width: 10, border: rect(2000, 1500)) }, :<, 3000
  end
end
