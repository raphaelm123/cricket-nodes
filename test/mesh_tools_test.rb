# frozen_string_literal: true

require_relative 'solid_helper'

# Simplify mesh, Merge flat faces and Even out mesh. Volumes are compared with the shape that went in.
class MeshToolsTest < Minitest::Test
  include SolidHelper

  def cut_up(mesh, levels = 3) = Cricket::Subdivide.run(mesh, 'flat', levels)
  def box = node('box', width: 300, depth: 200, height: 400)
  def drilled = node('extrude', curve: rect(300, 200), height: 100, holes: [circle(40, 24, [80, 100, 0]), rect(60, 60).transform(Cricket::Xform.translate(V3[200, 70, 0]))])
  def sphere = node('sphere', radius: 100, sides: 60)
  def in_triangles(m) = m.rebuild(m.verts, m.triangles)

  # Every straight edge of the box is still there, and nothing sticks out or folds over.
  def assert_box(m, name)
    assert_solid m, name
    assert_in_epsilon 24e6, m.volume, 1e-9, name
    assert_in_epsilon 52e4, m.area, 1e-9, "#{name}: a fold would add area"
    corners = box.verts
    assert corners.all? { |c| m.verts.any? { |v| v.near?(c, 1e-6) } }, "#{name}: a corner is gone"
    m.faces.each_index { |f| assert_in_delta 1, m.face_normal(f).to_a.map(&:abs).max, 1e-6, "#{name}: a slanted face" }
  end

  def assert_round(m, name, within)
    assert_solid m, name
    m.faces.each_index { |f| assert_operator m.face_normal(f).dot(m.face_center(f).normalize), :>, 0.7, "#{name}: face #{f} is turned over" }
    assert_in_epsilon sphere.volume, m.volume, within, name
  end

  # ---- simplify --------------------------------------------------------------------------------

  def test_flat_areas_go_first
    b = cut_up(box, 4)
    assert_equal 3072, b.triangles.size
    m = node('simplify_mesh', mesh: b, keep: 0)
    assert_equal 12, m.faces.size
    assert_box m, 'keep 0'
    m = node('simplify_mesh', mesh: b, keep: 12 / 3072.0, keep_edges: false)
    assert_equal 12, m.faces.size
    assert_box m, 'edges free'
    assert_box node('simplify_mesh', mesh: b, keep: 0.4), 'keep 0.4'
  end

  def test_the_share_is_kept
    s = sphere
    n = s.triangles.size
    [0.5, 0.3, 0.1].zip([0.004, 0.005, 0.02]) do |k, within|
      m = node('simplify_mesh', mesh: s, keep: k)
      assert_in_delta n * k, m.faces.size, 2
      assert_round m, "keep #{k}", within
      assert_empty @warnings
    end
    assert_equal n, node('simplify_mesh', mesh: s, keep: 1).triangles.size
  end

  def test_drilled_box_keeps_its_holes
    x = cut_up(drilled, 1)
    m = node('simplify_mesh', mesh: x, keep: 0.4)
    assert_solid m
    assert_in_epsilon drilled.volume, m.volume, 0.005
    m = node('simplify_mesh', mesh: x, keep: 0, max_error: 0.5)
    assert_solid m
    assert_operator m.faces.size, :<, x.triangles.size / 3
    assert_in_epsilon drilled.volume, m.volume, 0.005
    assert_equal drilled.bounds.map(&:to_a).flatten.map { |v| v.round(6) }, m.bounds.map(&:to_a).flatten.map { |v| v.round(6) }
  end

  # Every processor rounds the last digit in its own way, and that changes which edges go first. So the sphere is also tried
  # with its points moved by next to nothing.
  def nudged(mesh, seed)
    r = Random.new(seed)
    mesh.rebuild(mesh.verts.map { |p| p + Cricket::V3[*Array.new(3) { r.rand(-1e-11..1e-11) }] }, mesh.faces)
  end

  # How close triangle f comes to the origin. Its plane would not do: that of a long thin triangle can pass far from the triangle.
  def closest(mesh, f)
    a, b, c = mesh.faces[f].map { |i| mesh.verts[i] }
    n = (b - a).cross(c - a)
    foot = n * (a.dot(n) / n.dot(n))
    sides = [[a, b], [b, c], [c, a]]
    return foot.length if sides.all? { |u, v| (v - u).cross(foot - u).dot(n) >= 0 }

    sides.map { |u, v| (u + ((v - u) * (-u.dot(v - u) / (v - u).dot(v - u)).clamp(0.0, 1.0))).length }.min
  end

  def test_max_error
    [sphere, nudged(sphere, 1), nudged(sphere, 2)].each_with_index do |s, k|
      sizes = [0.2, 1, 5].map do |e|
        m = node('simplify_mesh', mesh: s, keep: 0, max_error: e)
        name = "sphere #{k}, max error #{e}"
        assert_solid m, name
        assert_operator 100 - m.faces.each_index.map { |f| closest(m, f) }.min, :<, e + 0.2, "#{name}: too deep" # 0.14 is how deep the sphere itself is
        assert_operator m.verts.map(&:length).max - 100, :<, e, "#{name}: sticks out"
        m.faces.size
      end
      assert_equal sizes.sort.reverse, sizes
      assert_operator sizes[0], :<, s.triangles.size
    end
  end

  def test_open_sheet_keeps_its_border
    sheet = cut_up(rect.to_mesh, 4)
    m = node('simplify_mesh', mesh: sheet, keep: 0)
    assert_equal 2, m.faces.size
    assert_in_delta 600_000, m.area, 1e-3
    hilly = wavy(40, 30).to_mesh
    m = node('simplify_mesh', mesh: hilly, keep: 0.2)
    assert_equal 1, m.boundary_loops.size
    assert_in_epsilon hilly.area, m.area, 0.05
    m = node('simplify_mesh', mesh: hilly, keep: 0.2, keep_edges: false)
    assert_equal 1, m.boundary_loops.size
    assert_in_epsilon hilly.area, m.area, 0.05
  end

  def test_says_when_it_cannot_go_further
    node('simplify_mesh', mesh: cut_up(box, 1), keep: 0.01)
    assert_match(/Stopped at 12 triangles/, @warnings.first)
  end

  def test_simplify_is_quick
    n = 100
    big = Cricket::Surface.new(Array.new(n) { |j| b = 2 * Math::PI * j / n; Array.new(n) { |i| a = 2 * Math::PI * i / n; r = 500 + (150 * Math.cos(b)) + (9 * Math.sin(7 * a)); V3[r * Math.cos(a), r * Math.sin(a), 150 * Math.sin(b)] } }, closed_u: true, closed_v: true).to_mesh
    m = nil
    t = ms { m = node('simplify_mesh', mesh: big) }
    puts "simplify #{big.triangles.size} triangles: #{t.round} ms"
    assert_solid m
    assert_operator t, :<, 10_000
  end

  # ---- merge flat faces ----------------------------------------------------------------------

  def test_box_gets_its_six_faces_back
    m = node('merge_flat_faces', mesh: in_triangles(cut_up(box)))
    assert_equal [6, 8], [m.faces.size, m.verts.size]
    assert_box m, 'merged'
  end

  def test_holes_come_back
    d = drilled
    [in_triangles(d), cut_up(d, 1)].each do |x|
      m = assert_solid node('merge_flat_faces', mesh: x)
      assert_equal d.faces.size, m.faces.size
      assert_equal [2, 2], m.holes.values.map(&:size)
      assert_in_epsilon d.volume, m.volume, 1e-9
      assert_in_epsilon d.area, m.area, 1e-9
    end
  end

  def test_uneven_sides_become_flat
    r = Random.new(3)
    b = in_triangles(cut_up(box))
    rough = b.rebuild(b.verts.map { |v| v + V3[r.rand - 0.5, r.rand - 0.5, r.rand - 0.5] * 0.2 }, b.faces)
    m = assert_solid node('merge_flat_faces', mesh: rough, tolerance: 0.5, angle: 5)
    assert_equal 6, m.faces.size
    assert_in_epsilon 24e6, m.volume, 0.002
  end

  def test_curved_parts_are_left_alone
    m = node('merge_flat_faces', mesh: sphere)
    assert_round m, 'sphere', 1e-6
    c = node('cylinder', radius: 100, height: 200, sides: 48, hole: 40)
    m = assert_solid node('merge_flat_faces', mesh: cut_up(c, 1))
    assert_equal 98, m.faces.size
    assert_equal [1, 1], m.holes.values.map(&:size)
    assert_in_epsilon c.volume, m.volume, 1e-9
  end

  # Openings that touch each other or the outside in one point would confuse SketchUp.
  def test_touching_openings_stay_apart
    cells = (0..5).to_a.product((0..5).to_a) - [[2, 2], [3, 3], [1, 4], [0, 5]]
    ids = {}
    at = ->(x, y) { ids[[x, y]] ||= ids.size }
    faces = cells.map { |x, y| [at.(x, y), at.(x + 1, y), at.(x + 1, y + 1), at.(x, y + 1)] }
    m = node('merge_flat_faces', mesh: Cricket::Mesh.new(ids.keys.map { |x, y| V3[x * 10, y * 10, 0] }, faces))
    assert_in_delta cells.size * 100, m.area, 1e-6
    assert_operator m.faces.size, :<, 8
    m.faces.each_index { |f| l = m.loops(f).flatten; assert_equal l.uniq.size, l.size, 'an outline touches itself' }
  end

  # ---- even triangles --------------------------------------------------------------------------

  def test_remesh_box
    [60, 25].each do |e|
      m = node('remesh', mesh: box, edge: e)
      assert_box m, "edge #{e}"
      l = m.edges.map { |a, b| m.verts[a].distance(m.verts[b]) }.sort
      assert_in_epsilon e, l.sum / l.size, 0.15
      assert_operator l[l.size / 20], :>, e * 0.6
      assert_operator l[-1], :<, e * 2.5
      assert_in_epsilon 520_000 / (0.433 * e * e), m.faces.size, 0.35
    end
  end

  def test_remesh_round_and_drilled
    assert_round node('remesh', mesh: sphere, edge: 12), 'sphere', 0.01
    d = drilled
    m = assert_solid node('remesh', mesh: d, edge: 12)
    assert_in_epsilon d.volume, m.volume, 0.003
    assert_in_epsilon d.area, m.area, 0.003
    assert_solid node('remesh', mesh: node('cylinder', sides: 48, hole: 20), edge: 15)
  end

  def test_remesh_long_triangles_and_sheets
    m = node('remesh', mesh: node('box', width: 2000, depth: 20, height: 4), edge: 15)
    assert_solid m
    assert_in_epsilon 160_000, m.volume, 1e-9
    m = node('remesh', mesh: rect.to_mesh, edge: 50)
    assert_in_epsilon 600_000, m.area, 1e-9
    assert_equal 1, m.boundary_loops.size
  end

  def test_too_small_an_edge_is_explained
    e = assert_raises(CricketError) { node('remesh', mesh: box, edge: 0.5) }
    assert_match(/Use at least [\d.]+ mm/, e.message)
    least = e.message[/least ([\d.]+)/, 1].to_f
    assert_operator least, :>, 4
    assert_operator least, :<, 5
    assert_match(/larger than the whole mesh/, assert_raises(CricketError) { node('remesh', mesh: box, edge: 1e6) }.message)
  end

  # ---- anything ----------------------------------------------------------------------------------

  def silly
    r = Random.new(5)
    soup = Array.new(30) { V3[r.rand * 100, r.rand * 100, r.rand * 100] }
    b = box
    two = Cricket::Mesh.join([b, b.transform(Cricket::Xform.translate(V3[300, 200, 0]))])
    {
      empty: Cricket::Mesh.new([], []),
      points_only: Cricket::Mesh.new([V3[1, 2, 3]], []),
      one: Cricket::Mesh.new([V3[0, 0, 0], V3[9, 0, 0], V3[0, 9, 0]], [[0, 1, 2]]),
      no_area: Cricket::Mesh.new([V3[0, 0, 0], V3[5, 0, 0], V3[9, 0, 0]], [[0, 1, 2]]),
      one_place: Cricket::Mesh.new([V3[1, 1, 1], V3[1, 1, 1], V3[1, 1, 1]], [[0, 1, 2]]),
      both_sides: Cricket::Mesh.new([V3[0, 0, 0], V3[9, 0, 0], V3[0, 9, 0]], [[0, 1, 2], [2, 1, 0]]),
      soup: Cricket::Mesh.new(soup, Array.new(80) { (0...30).to_a.sample(3, random: r) }),
      three_on_an_edge: Cricket::Mesh.new([V3[0, 0, 0], V3[0, 0, 50], V3[50, 0, 0], V3[-50, 9, 0], V3[0, 50, 0]], [[0, 1, 2], [0, 1, 3], [1, 0, 4]]),
      needles: Cricket::Mesh.new(Array.new(20) { |i| V3[i * 50, i.odd? ? 0.002 : 0, 0] }, Array.new(18) { |i| i.even? ? [i, i + 1, i + 2] : [i + 1, i, i + 2] }),
      corner_to_corner: two.weld,
      tiny: b.transform(Cricket::Xform.scale(V3::O, 1e-6)),
      huge: b.transform(Cricket::Xform.scale(V3::O, 1e6)),
      far_away: b.transform(Cricket::Xform.translate(V3[1e8, -1e8, 1e8]))
    }
  end

  def test_silly_meshes
    silly.each do |name, m|
      size = m.bounds[0].distance(m.bounds[1])
      tries = [0, 0.5, 1].flat_map { |k| [true, false].map { |e| ['simplify_mesh', { keep: k, keep_edges: e }] } }
      tries += [0, 0.01, 1e7].flat_map { |t| [0, 45].map { |a| ['merge_flat_faces', { tolerance: t, angle: a }] } }
      tries += [0, 40, 180].flat_map { |a| [0.05, 0.5].map { |k| ['remesh', { edge: [size * k, 0.0001].max, keep_edges: a }] } }
      tries.each do |type, inputs|
        out = begin
          node(type, mesh: m, **inputs)
        rescue CricketError => e
          assert_operator e.message.size, :>, 20
          next
        end
        what = "#{type} #{name} #{inputs}"
        assert out.verts.all?(&:finite?), what
        assert out.faces.flatten.all? { |i| i.between?(0, out.verts.size - 1) }, what
        assert out.closed?, "#{what} is no longer closed" if m.closed?
        assert_empty out.faces, what if m.faces.empty?
      end
    end
  end

  def test_numbers_that_are_not_numbers
    m = Cricket::Mesh.new([V3[0, 0, 0], V3[Float::NAN, 0, 0], V3[0, 9, 0]], [[0, 1, 2]])
    %w[simplify_mesh merge_flat_faces remesh].each { |t| assert_raises(CricketError) { node(t, mesh: m) } }
  end

  def test_colour_and_input_are_kept
    b = cut_up(box, 2).with(color: '#336699')
    before = [b.verts.dup, b.faces.map(&:dup)]
    %w[simplify_mesh merge_flat_faces remesh].each { |t| assert_equal '#336699', node(t, mesh: b).color }
    assert_equal before, [b.verts, b.faces]
  end
end
