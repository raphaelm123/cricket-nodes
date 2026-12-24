# frozen_string_literal: true

require_relative 'solid_helper'
require_relative '../cricket/geom/drawings'

class DrawingsTest < Minitest::Test
  include SolidHelper
  D = Cricket::Drawings

  def ring(x, y, r, n = 48) = Curve.new((0...n).map { |k| a = 2 * Math::PI * k / n; V3[x + (r * Math.cos(a)), y + (r * Math.sin(a)), 0] }, closed: true)
  def outline(*pts) = Curve.new(pts.map { |x, y| V3[x, y, 0] }, closed: true)

  def plate = node('slab', curve: outline([0, 0], [300, 0], [300, 120], [0, 120]), thickness: 10, holes: [ring(30, 30, 5), ring(270, 30, 5), ring(150, 80, 20)])
  def ball = node('geodesic_sphere', radius: 50)

  # However a part stands in the model, the drawing is the same.
  def test_a_part_is_turned_to_lie_flat
    a = D.part(plate, nil, number: 1)
    assert_equal [300, 120, 10], a.size.map { |v| v.round(3) }
    b = D.part(plate, Xform.rotate(V3[5, 6, 7], V3[1, 2, 3].normalize, 77), number: 1)
    [a, b].each do |p|
      assert p.flat
      assert_equal [300, 120, 10], p.size.map { |v| v.round(2) }
      assert_equal [20.0, 5.0, 5.0], p.holes.map { |h| h[2].round(2) }
      assert_equal [120.0, 120.0], p.holes.last(2).map { |h| h[0].abs.round(2) }
    end
  end

  def test_dimensions_have_the_true_length
    p = D.part(plate, nil, number: 1)
    marks = D.part_marks(p, 0, 0, 195, 125)
    sizes = marks.grep(D::Dim).map { |d| (Math.hypot(d.a[0] - d.b[0], d.a[1] - d.b[1]) / d.scale).round(2) }
    [300, 120, 10].each { |v| assert_includes sizes, v }
    assert_equal 300, sizes.first(4).sum.round(2), 'the row over the holes adds up to the length'
    texts = marks.grep(D::Text).map(&:text)
    assert_includes texts, 'Ø40'
    assert_includes texts, '2 x Ø10'
  end

  def test_everything_stays_on_the_paper
    ps = [plate, ball].each_with_index.map { |m, k| D.part(m, nil, number: k + 1) }
    D::PAPERS.each_key do |paper|
      set = D::Set.new(paper: paper, title: 'T', box: [9000, 5000, 3000], views: %w[3D plan front side section], parts: ps * 3, per_page: 4, controls: [%w[Height 3000]] * 80)
      w, h = D::PAPERS[paper]
      pages = set.pages
      assert_equal ['Overview', 'Views', 'Parts 1', 'Parts 2'], pages.map(&:name).first(4)
      assert_equal 4, pages.size unless paper == 'A4' # too small for four parts on a page
      pages.each do |page|
        page.marks.each do |m|
          pts = case m
                when D::View then [[m.x - (m.w / 2), m.y - (m.h / 2)], [m.x + (m.w / 2), m.y + (m.h / 2)]]
                when D::Dim then [m.a, m.b]
                when D::Rows then [[m.x, m.y], [m.x + m.widths.sum, m.y + (m.height * m.cells.size)]]
                when D::Text then [[m.x, m.y]]
                when D::Line then m.points
                else [] end
          pts.each { |x, y| assert x.between?(5, w - 5) && y.between?(5, h - 5), "#{paper} #{page.name}: #{m.class} at #{x.round} #{y.round}" }
        end
      end
    end
  end

  def test_a_shape_without_flat_sides_gets_overall_sizes
    p = D.part(ball, nil, number: 2)
    assert_empty p.holes
    assert(p.size.all? { |v| (v - 100).abs < 3 })
  end

  def test_scales
    assert_equal '1:20', D.scale_text(1 / 20r)
    assert_equal '2:1', D.scale_text(2)
    assert_equal 1 / 10r, D.fit(1000, 500, 150, 100)
  end
end

# What the drawings say about openings, angles and the points somebody plugs in.
class PartSidesTest < Minitest::Test
  include SolidHelper
  D = Cricket::Drawings

  def block = node('box', width: 300, depth: 100, height: 40, centred: false)
  def side(m, k = :front) = D.part(m, nil, number: 1).sides[k]
  def texts(p, **o) = D.part_marks(p, 0, 0, 390, 240, **o).grep(D::Text).map(&:text)
  def down(x, y, z = 40) = Cricket::Frame.from_normal(V3[x, y, z], V3::Z)

  def test_openings
    { 'Ø10' => { diameter: 10 }, 'Ø10, 12 deep' => { diameter: 10, depth: 12 }, 'Ø5, countersunk to Ø10' => { diameter: 5, sink: 10 },
      'Ø5, 30 deep, countersunk to Ø10' => { diameter: 5, sink: 10, depth: 30 }, 'Ø5, and Ø12, 6 deep' => { diameter: 5, sink: 12, sink_shape: 'flat', sink_depth: 6 } }.each do |says, how|
      m = node('drill', geometry: block, planes: [down(60, 30)], sides: 48, **how)
      all = %i[front back].flat_map { |k| side(m, k).pockets.map { |q| D.pocket_text(q) } }
      assert_includes all, says
    end
  end

  def test_the_inside_of_a_tube_is_not_a_drilled_hole
    hole = Cricket::Drawings::Pocket.new(x: 0, y: 0, w: 42.3, h: 42.3, size: [42.3, 42.3], r: 21.15, depth: 1275.8)
    assert_equal 'Ø42.3 inside', D.pocket_text(hole)
    hole.depth = 200
    assert_equal 'Ø42.3, 200 deep', D.pocket_text(hole)
  end

  def test_a_mortise_at_an_angle
    n = V3[1, 0, 1].normalize
    tool = node('box', plane: Cricket::Frame.new(V3[150, 50, 40] - (n * 25), V3[1, 0, -1], V3::Y), width: 30, depth: 20, height: 100)
    q = %i[front back].flat_map { |k| side(node('solid_subtract', geometry: block, cutters: [tool]), k).pockets }
    assert_equal 1, q.size
    assert_in_delta 45, q[0].lean, 0.01
    assert_in_delta 25, q[0].depth, 0.01
    assert_equal [42.4, 20], q[0].size.map { |v| v.round(1) }
    assert_equal '42.4 x 20, 25 deep, at 45°', D.pocket_text(q[0])
  end

  def test_all_four_long_sides_and_the_ends
    planes = [Cricket::Frame.from_normal(V3[40, 50, 40], V3::Z), Cricket::Frame.from_normal(V3[80, 50, 0], V3[0, 0, -1]), Cricket::Frame.from_normal(V3[120, 0, 20], V3[0, -1, 0]),
              Cricket::Frame.from_normal(V3[160, 100, 20], V3::Y), Cricket::Frame.from_normal(V3[0, 50, 20], V3[-1, 0, 0]), Cricket::Frame.from_normal(V3[300, 50, 20], V3::X)]
    m = node('drill', geometry: block, planes: planes, diameter: 8, depth: 15, sides: 32)
    p = D.part(m, nil, number: 1)
    assert(p.sides.values.all? { |s| s.pockets.size == 1 && (s.pockets[0].depth - 15).abs < 1e-3 })
    assert_equal %i[front top back bottom], D.shown_sides(p).map(&:name)
    said = texts(p)
    ['Top side', 'Back', 'Bottom side'].each { |s| assert_includes said, s }
    assert(said.join(' ').include?('Left end: Ø8, 15 deep') && said.join(' ').include?('Right end: Ø8, 15 deep'), said.join('|'))
    # Every side is a real view, not a mirror image.
    p.sides.each_key { |k| x = D::Sides::ROLL[k]; assert_in_delta 1, x.vector(V3::X).cross(x.vector(V3::Y)).dot(x.vector(V3::Z)), 1e-9 }
  end

  def test_slanting_edges_get_an_angle
    m = node('slab', curve: Curve.new([[0, 0], [300, 0], [240, 100], [30, 100]].map { |x, y| V3[x, y, 0] }, closed: true), thickness: 10)
    s = side(m)
    assert_equal [59.0, 73.3], s.corners.map { |c| c.angle.round(1) }.select { |v| v < 90 }.sort
    said = texts(D.part(m, nil, number: 1))
    assert_includes said, '59°'
    assert_includes said, '73.3°'
    assert_empty side(block).corners
    round = node('slab', curve: node('ellipse', radius_x: 200, radius_y: 90), thickness: 10)
    assert_operator texts(D.part(round, nil, number: 1)).grep(/°/).size, :<=, 2, 'a curve is not a row of corners'
  end

  # The same sizes, wherever the part stands in the model.
  def test_points_and_angles_somebody_asks_for
    [nil, Xform.rotate(V3[5, 6, 7], V3[1, 2, 3].normalize, 77)].each do |x|
      at = ->(*v) { x ? x.point(V3[*v]) : V3[*v] }
      m = x ? block.transform(x) : block
      spot = node('dimension_points', points: [at.(70, 20, 40)], text: ['screw'])
      turn = node('dimension_angle', corner: [at.(0, 0, 40)], from: [at.(300, 0, 40)], to: [at.(300, 100, 40)])
      assert_in_delta Math.atan2(1, 3) * 180 / Math::PI, turn[:angle][0], 1e-6
      out = node('part_drawings', parts: m, dimensions: [spot, turn[:dimension]].flatten)
      p = out[:drawings][0]
      assert_equal 1, p.sides.values.sum { |s| s.spots.size }
      assert_equal 1, p.sides.values.sum { |s| s.angles.size }
      marks = D.part_marks(p, 0, 0, 390, 240)
      assert_includes marks.grep(D::Text).map(&:text), 'screw'
      assert_includes marks.grep(D::Text).map(&:text), '18.4°'
      long = marks.grep(D::Dim).map { |d| (Math.hypot(d.a[0] - d.b[0], d.a[1] - d.b[1]) / d.scale).round(1) }
      assert(long.include?(70.0) || long.include?(230.0), long.inspect)
      assert(long.include?(20.0) || long.include?(80.0), long.inspect)
    end
    assert_raises(CricketError) { node('dimension_angle', corner: [[0, 0, 0]], from: [[0, 0, 0]], to: [[1, 0, 0]]) }
  end

  # Notches cut one side in pieces; those are not openings.
  def test_notches_are_not_openings
    m = node('solid_subtract', geometry: block, cutters: [60, 180].map { |x| node('box', plane: [x, -5, -5], width: 30, depth: 110, height: 25, centred: false) })
    p = D.part(m, nil, number: 1)
    assert_equal 0, p.sides.values.sum { |s| s.pockets.size }
  end

  # No line that leads to an opening runs through the text of another one.
  def test_labels_do_not_cross
    luck = Random.new(3)
    8.times do
      m = node('drill', geometry: node('box', width: 900, depth: 120, height: 40, centred: false), planes: Array.new(6) { |k| down(40 + (k * 150) + luck.rand(80), 30 + luck.rand(60)) }, diameter: 6, sides: 24)
      m = Cricket::SolidCut.cut(m, [node('cylinder', plane: [450, 60, -5], radius: 20, height: 60, sides: 32)])
      marks = D.part_marks(D.part(m, nil, number: 1), 0, 0, 390, 200)
      lines = marks.grep(D::Line).select { |l| l.layer == :leader }
      marks.grep(D::Text).select { |t| t.text.start_with?('Ø', '2 x') }.each do |t|
        lines.each do |l|
          (xa, ya), (xb, yb) = l.points
          y = t.y + 1.3
          next unless y > ya + 1.5 && y < yb

          x = xa + ((xb - xa) * (y - ya) / (yb - ya))
          refute x > t.x && x < t.x + (t.text.size * 1.1), "#{t.text} is crossed"
        end
      end
    end
  end
end

class RasterTest < Minitest::Test
  include SolidHelper

  # The nearer thing hides the other one, also where they pass through each other.
  def test_what_is_in_front_is_seen
    low = node('box', width: 100, depth: 100, height: 10)
    bar = node('box', plane: [0, 0, -20], width: 20, depth: 20, height: 60)
    [[low, bar], [bar, low]].each do |list|
      r = Cricket::Raster.new(120, 120, 1, V3::X, V3::Y)
      list.each { |m| r.add(Cricket::Raster.ready(m, m.equal?(bar) ? '#ff0000' : '#00ff00')) }
      c = r.instance_variable_get(:@c)
      red = c.count { |v| (v >> 24) > 100 }
      assert_in_delta 400, red, 45
      assert_in_delta 9600, c.count { |v| v != 0 } - red, 250
    end
    assert_equal "\x89PNG".b, Cricket::Raster.new(5, 5, 1, V3::X, V3::Y).png[0, 4]
  end
end

class RoundBarTest < Minitest::Test
  include SolidHelper

  # Also when small errors in the corners make its side look like a row of many points.
  # The arc of a rounded corner bends outwards, whichever way round its outline runs.
  def test_arcs_on_the_page_bend_the_right_way
    paper = Paper.allocate
    k = Math.tan(Math::PI / 8)
    one = paper.send(:line, Drawings::Line.new(points: [[0, 0, k], [10, 10, 0]], closed: false, layer: :shape))
    two = paper.send(:line, Drawings::Line.new(points: [[0, 0, -k], [10, 10, 0]], closed: false, layer: :shape))
    assert_includes one, 'A10 10 0 0 1 10 10'
    assert_includes two, 'A10 10 0 0 0 10 10'
  end

  def test_a_round_bar_in_any_direction
    luck = Random.new(5)
    30.times do |k|
      way = V3[luck.rand - 0.5, luck.rand - 0.5, luck.rand - 0.5].normalize
      sides = [12, 24, 32, 34][k % 4]
      m = node('cylinder', radius: 20, height: 700, sides: sides).transform(Xform.rotate(V3[3, 4, 5], way, luck.rand(180.0)))
      m = Cricket::Mesh.new(m.verts.map { |v| v + V3[*Array.new(3) { (luck.rand - 0.5) * 2e-6 }] }, m.faces)
      p = Cricket::Drawings.part(m, nil, number: 1)
      assert p.round, "#{sides} sides"
      p.size.zip([700, 40, 40]).each { |a, b| assert_in_delta b, a, 0.3 }
    end
    disc = node('cylinder', radius: 100, height: 20, sides: 48)
    refute Cricket::Drawings.part(disc, nil, number: 1).round
    refute Cricket::Drawings.part(node('box', width: 300, depth: 40, height: 40), nil, number: 1).round
  end
end
