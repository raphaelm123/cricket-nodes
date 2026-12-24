# frozen_string_literal: true

require_relative 'solid_helper'

class MeshSplitTest < Minitest::Test
  include SolidHelper

  def edges_of(mesh)
    mesh.faces.each_index.with_object(Hash.new { |h, k| h[k] = [] }) { |f, h| mesh.loops(f).each { |l| l.each_with_index { |b, i| h[[l[i - 1], b].minmax] << f } } }
  end

  # Neighbouring faces: { face => [faces] }
  def neighbours(mesh)
    edges_of(mesh).each_value.with_object(Hash.new { |h, k| h[k] = [] }) { |l, h| l.combination(2) { |a, b| h[a] << b; h[b] << a } }
  end

  def groups(numbers) = numbers.each_index.group_by { |f| numbers[f] }

  def assert_connected(mesh, faces, near)
    seen = { faces[0] => true }
    queue = [faces[0]]
    inside = faces.to_h { |f| [f, true] }
    queue.each { |f| near[f].each { |g| (seen[g] = true) && queue << g if inside[g] && !seen[g] } }
    assert_equal faces.size, seen.size, 'a piece falls apart'
  end

  # Everything that must hold for any way of splitting.
  def assert_split(mesh, out)
    assert_equal mesh.faces.size, out[:numbers].size
    assert_equal (1..out[:pieces].size).to_a, out[:numbers].uniq.sort
    assert_equal mesh.faces.size, out[:pieces].sum { |p| p.faces.size }
    assert_in_delta mesh.area, out[:pieces].sum(&:area), mesh.area * 1e-9
    near = neighbours(mesh)
    groups(out[:numbers]).each { |k, fs| assert_connected(mesh, fs, near); assert_in_delta fs.sum { |f| mesh.face_area(f) }, out[:pieces][k - 1].area, 1e-6 * mesh.area }
    cuts = edges_of(mesh).select { |_, l| l.size == 2 && out[:numbers][l[0]] != out[:numbers][l[1]] }
    length = cuts.keys.sum { |a, b| mesh.verts[a].distance(mesh.verts[b]) }
    assert_in_delta length, out[:borders].sum(&:length), 1e-6 * (1 + length), 'borders'
    cuts.each_value { |a, b| refute_equal(*[a, b].map { |f| out[:tints][out[:numbers][f] - 1] }, 'neighbours in one colour') }
    assert_equal out[:pieces].size, out[:planes].size
    out
  end

  def test_split_at_sharp_edges
    box = node('box', width: 300, depth: 200, height: 100)
    o = assert_split(box, node('split_mesh', mesh: box, by: 'crease', angle: 30))
    assert_equal 6, o[:pieces].size
    assert_in_delta 4 * 600, o[:borders].sum(&:length), 1e-6
    assert_equal 1, node('split_mesh', mesh: box, by: 'crease', angle: 100)[:pieces].size
    can = node('cylinder', radius: 100, height: 200, sides: 48)
    assert_equal 3, assert_split(can, node('split_mesh', mesh: can, by: 'crease', angle: 30))[:pieces].size
  end

  def test_split_in_patches
    ball = node('geodesic_sphere', radius: 500, detail: 8)
    [2, 7, 20].each do |n|
      o = assert_split(ball, node('split_mesh', mesh: ball, count: n))
      assert_equal n, o[:pieces].size
      areas = o[:pieces].map(&:area)
      assert_operator areas.max / areas.min, :<, 2.2, "#{n} patches of a ball differ too much in size"
    end
    a, b = [1, 2].map { |s| node('split_mesh', mesh: ball, count: 9, seed: s)[:numbers] }
    refute_equal a, b
    assert_equal a, node('split_mesh', mesh: ball, count: 9, seed: 1)[:numbers]
    near = node('split_mesh', mesh: ball, points: [[0, 0, 500], [0, 0, -500]])
    assert_equal 2, near[:pieces].size
    assert_in_delta near[:pieces][0].area, near[:pieces][1].area, ball.area * 0.1
    assert_equal box_faces = 6, node('split_mesh', mesh: node('box'), count: 40)[:pieces].size, box_faces
  end

  def test_split_by_direction_and_flatness
    ball = node('geodesic_sphere', radius: 500, detail: 6)
    o = assert_split(ball, node('split_mesh', mesh: ball, by: 'direction'))
    assert_equal 6, o[:pieces].size
    sides = [[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]].map { |v| V3[*v] }
    o[:pieces].each do |p|
      ways = p.faces.map { |f| n = Poly.area_vector(p.points_of(f)).normalize; sides.max_by { |s| s.dot(n) } }
      assert_operator ways.tally.values.max, :>, p.faces.size * 0.9
    end
    [10, 25, 60].map do |angle|
      o = assert_split(ball, node('split_mesh', mesh: ball, by: 'flatness', angle: angle))
      o[:pieces].each do |p|
        # Two faces that are each within the angle of one direction differ by at most twice as much.
        ns = p.faces.map { |f| Poly.area_vector(p.points_of(f)).normalize }
        assert_operator ns.combination(2).map { |a, b| Math.acos(a.dot(b).clamp(-1, 1)) * 180 / Math::PI }.max.to_f, :<=, (2 * angle) + 1e-6
      end
      o[:pieces].size
    end.each_cons(2) { |a, b| assert_operator a, :>, b }
  end

  def test_split_by_own_numbers
    strip = node('surface_from_function', formula: '0', width: 600, depth: 100, nx: 6, ny: 1)[:surface].to_mesh
    o = assert_split(strip, node('split_mesh', mesh: strip, by: 'numbers', numbers: strip.faces.each_index.map { |f| [1, 1, 5, 5, 1, 1][(strip.points_of(strip.faces[f]).sum(&:x) / strip.faces[f].size / 100).floor] }))
    assert_equal 3, o[:pieces].size, 'the same number far away is another piece'
    assert_raises(CricketError) { node('split_mesh', mesh: strip, by: 'numbers', numbers: [1, 2]) }
    crumbs = node('geodesic_sphere', detail: 6)
    rough = node('split_mesh', mesh: crumbs, by: 'numbers', numbers: crumbs.faces.each_index.map { |f| (f * 7919) % 3 })
    clean = assert_split(crumbs, node('split_mesh', mesh: crumbs, by: 'numbers', numbers: crumbs.faces.each_index.map { |f| (f * 7919) % 3 }, smallest: 1))
    assert_operator clean[:pieces].size, :<, rough[:pieces].size
  end

  def test_split_large_and_loose
    big = node('geodesic_sphere', detail: 13)
    assert_operator ms { assert_split(big, node('split_mesh', mesh: big, count: 40)) }, :<, 6000
    two = Mesh.join([node('box'), node('box').transform(Xform.translate(V3[3000, 0, 0]))])
    assert_equal 2, node('split_mesh', mesh: two, count: 1)[:pieces].size
    refute_empty @warnings
  end

  # ---- distances --------------------------------------------------------------------------

  def test_distance_on_a_plane
    flat = node('surface_from_function', formula: '0', width: 1000, depth: 800, nx: 13, ny: 9)[:surface].to_mesh
    from = [V3[210, 330, 0], V3[900, 40, 0]]
    to = [V3[950, 777, 0], V3[3, 5, 0], V3[500, 400, 0]]
    o = node('mesh_distance', mesh: flat, from: from, to: to, spacing: 100)
    exact = ->(p) { from.map { |f| f.distance(p) }.min }
    flat.verts.zip(o[:at_points]) { |p, d| assert_in_delta exact.(p), d, 1e-6 }
    flat.faces.zip(o[:at_faces]) { |f, d| assert_in_delta exact.(Poly.average(flat.points_of(f))), d, 25 }
    to.each_with_index do |p, i|
      w = o[:ways][i]
      assert_in_delta exact.(p), w.length, 1e-6
      assert_in_delta 0, w.points[0].distance(from[o[:nearest][i]]), 1e-6
      assert_in_delta 0, w.points[-1].distance(p), 1e-6
      assert_equal 2, w.points.size, 'a straight way needs two points'
    end
    o[:rings].each_with_index { |row, k| row.each { |c| c.points.each { |p| assert_in_delta 100 * (k + 1), exact.(p), 4 } } }
  end

  def test_distance_on_a_sphere
    ball = node('geodesic_sphere', radius: 500, detail: 12)
    top = ball.verts.max_by(&:z)
    o = node('mesh_distance', mesh: ball, from: [top], to: [top * -1, V3[500, 0, 0]])
    ball.verts.zip(o[:at_points]) do |p, d|
      arc = 500 * Math.acos((p.dot(top) / 250_000).clamp(-1, 1))
      assert_in_delta arc, d, [arc * 0.02, 1e-6].max
    end
    assert_in_delta 500 * Math::PI, o[:largest], 25
    assert_in_delta 500 * Math::PI, o[:lengths][0], 25
    # The way lies on the ball and is never shorter than the straight line.
    o[:ways].each { |w| w.points.each { |p| assert_in_delta 500, p.length, 8 } }
  end

  def test_distance_over_edges_of_a_box
    # From corner to corner of a cube, unfolded over two sides: root 5 times the side.
    cube = node('box', width: 100, depth: 100, height: 100)
    lo, hi = cube.verts.minmax_by { |p| p.x + p.y + p.z }
    o = node('mesh_distance', mesh: cube, from: [lo], to: [hi])
    assert_in_delta 100 * Math.sqrt(5), o[:lengths][0], 1e-6
    assert_in_delta 100 * Math.sqrt(5), o[:at_points][cube.verts.index(hi)], 4
    two = Mesh.join([cube, cube.transform(Xform.translate(V3[500, 0, 0]))])
    far = node('mesh_distance', mesh: two, from: [lo], to: [V3[600, 0, 0]])
    assert_equal [nil], far[:lengths]
    assert far[:at_points].any?(&:nil?)
    assert_match(/loose parts/, @warnings.join)
  end

  def test_rings_cover_the_mesh
    ball = node('geodesic_sphere', radius: 500, detail: 6)
    o = node('mesh_distance', mesh: ball, from: [[0, 0, 500]], spacing: 200)
    assert_equal (o[:largest] / 200).ceil - 1, o[:rings].size
    o[:rings].each_with_index do |row, k|
      assert_equal 1, row.size
      assert row[0].closed
      assert_in_delta 2 * Math::PI * 500 * Math.sin(200.0 * (k + 1) / 500), row[0].length, 120
    end
    assert_raises(CricketError) { node('mesh_distance', mesh: ball, from: [[0, 0, 500]], spacing: 0.01) }
  end

  # ---- swapping faces and points ------------------------------------------------------------

  def test_dual
    m = node('dual_mesh', mesh: node('geodesic_sphere', radius: 500, detail: 3))[:mesh]
    assert_equal({ 5 => 12, 6 => 80 }, m.faces.map(&:size).tally)
    assert m.closed?
    assert_operator m.volume, :>, 0
    cube = node('dual_mesh', mesh: node('box', width: 100, depth: 100, height: 100))[:mesh]
    assert_equal [6, 8], [cube.verts.size, cube.faces.size]
    assert_in_delta 100**3 / 6.0, cube.volume, 1e-6
    # An open mesh keeps its outline: a flat one keeps its area.
    flat = node('surface_from_function', formula: '0', width: 600, depth: 400, nx: 6, ny: 4)[:surface].to_mesh
    o = node('dual_mesh', mesh: flat)
    assert_in_delta 240_000, o[:mesh].area, 1e-3
    assert_equal flat.verts.size, o[:mesh].faces.size
    assert_equal o[:mesh].faces.size, o[:panels].size
  end

  # ---- unfolding ----------------------------------------------------------------------------

  def flat2(points) = points.map { |p| [p.x, p.y] }

  # Lengths of all sides and diagonals, whichever corner comes first.
  def same_shape?(a, b, tol)
    return false if a.size != b.size

    (0...a.size).any? do |k|
      q = b.rotate(k)
      a.each_index.all? { |i| (0...i).all? { |j| (a[i].distance(a[j]) - q[i].distance(q[j])).abs < tol } }
    end
  end

  # Checks an unfolding of triangles or flat faces with means of its own.
  def assert_unfolded(mesh, out, tab: 0)
    size = mesh.bounds.then { |lo, hi| lo.distance(hi) }
    assert_equal mesh.faces.each_index.to_a, out[:faces].flatten.uniq.sort, 'a face is missing'
    out[:flat].zip(out[:faces]) do |m, from|
      m.faces.zip(from) do |f, k|
        a = m.points_of(f)
        assert_operator Poly.area_vector(a).z, :>, 0, 'a face lies upside down'
        assert same_shape?(a, mesh.points_of(mesh.faces[k]), size * 1e-6), "face #{k} changed its shape" if mesh.faces[k].size == a.size && mesh.holes[k].nil?
      end
    end
    whole = mesh.faces.each_index.sum { |f| mesh.face_triangles(mesh.faces[f], mesh.holes[f]).sum { |t| Poly.area_vector(mesh.points_of(t)).length } }
    assert_in_delta whole, out[:flat].sum(&:area), whole * 1e-9
    # Any overlap would make the outline smaller than the faces and tabs inside it.
    out[:outlines].each_with_index do |c, i|
      inside = c.area.abs - out[:holes][i].sum { |h| h.area.abs }
      if tab.zero?
        assert_in_delta out[:flat][i].area, inside, size * 0.5
      else
        assert_operator inside, :>=, out[:flat][i].area - 1e-6
      end
      next if c.points.size > 300

      # Slits touch at their ends; anything more is a crossing.
      sides = flat2(c.points).each_cons(2).map { |a, b| [0.001, 0.999].map { |t| [a[0] + ((b[0] - a[0]) * t), a[1] + ((b[1] - a[1]) * t)] } }
      refute(sides.combination(2).any? { |a, b| Poly.segments_cross?(*a, *b) }, 'an outline crosses itself')
    end
    # Every number stands at two cuts of the same length, except where a border is open.
    out[:cut_numbers].flatten.tally.each { |n, k| assert_equal 2, k, "number #{n}" }
    out
  end

  # Both sides of a cut: { number => [[length], [length]] } from the edges of the flat faces nearest to each number.
  def cut_sides(out)
    out[:cut_numbers].each_with_index.with_object(Hash.new { |h, k| h[k] = [] }) do |(row, i), h|
      m = out[:flat][i]
      rim = edges_of(m).select { |_, l| l.size == 1 }.keys.map { |e| e.map { |v| m.verts[v] } }
      row.each_with_index do |n, j|
        f = out[:cut_planes][i][j]
        side = rim.select { |a, b| (b - a).normalize.cross(f.x).length < 1e-6 }.min_by { |a, b| Poly.distance_2d([[a.x, a.y], [b.x, b.y]], f.origin.x, f.origin.y) }
        h[n] << side[0].distance(side[1])
      end
    end
  end

  def test_unfold_a_box
    box = node('box', width: 300, depth: 200, height: 100)
    o = assert_unfolded(box, node('unfold_mesh', meshes: [box], tab: 0), tab: 0)
    assert_equal 1, o[:outlines].size
    assert_in_delta 220_000, o[:outlines][0].area, 1e-6
    assert_equal 5, o[:mountain].flatten.size # six faces in a tree
    assert_empty o[:valley].flatten
    assert_equal 7, o[:cut_numbers].flatten.uniq.size
    tabs = node('unfold_mesh', meshes: [box], tab: 15)
    assert_unfolded(box, tabs, tab: 15)
    assert_equal 5 + 7, tabs[:mountain].flatten.size, 'each tab has a fold'
    lengths = cut_sides(o).values
    lengths.each { |a, b| assert_in_delta a, b, 1e-6 }
    # Trapezoids with corners of 45 degrees.
    assert_in_delta 220_000 + (lengths.sum { |a, _| (a - 15) * 15 }), tabs[:outlines][0].area, 1e-3
    assert_equal 6, node('unfold_mesh', meshes: [box], max_angle: 45, tab: 0)[:outlines].size
  end

  def test_unfold_many_shapes
    r = Random.new(3)
    cloud = Array.new(40) { V3[r.rand * 400, r.rand * 300, r.rand * 300] }
    shapes = { hull: node('hull', points: cloud), ball: node('geodesic_sphere', radius: 300, detail: 4), sphere: node('sphere', radius: 200, sides: 10),
               ring: node('torus', radius: 300, tube_radius: 100, segments: 14, sides: 8), star: node('slab', curve: star(300, 120, 6), thickness: 80), plate: node('perforate', boundary: rect, holes: [circle(100, 24, [300, 300, 0])], thickness: 40)[:mesh],
               bumps: node('surface_from_function', formula: 'a*sin(u*360)*sin(v*360)', width: 1000, depth: 1000, nx: 6, ny: 6, a: 150)[:surface].to_mesh }
    shapes.each do |name, m|
      (name == :ring || name == :bumps ? [8] : [0, 8]).each do |tab|
        o = assert_unfolded(m, node('unfold_mesh', meshes: [m], tab: tab), tab: tab)
        cut_sides(o).each { |n, (a, b)| assert_in_delta a, b, 1e-5, "#{name}: cut #{n}" }
        assert_operator o[:outlines].size, :<, 30, name
      end
    end
  end

  def test_convex_shapes_give_few_pieces
    { node('geodesic_sphere', radius: 300, detail: 2) => 1, node('hull', points: node('sphere', sides: 10).verts) => 2 }.each do |m, most|
      assert_operator node('unfold_mesh', meshes: [m], tab: 0)[:outlines].size, :<=, most
    end
  end

  def test_mountains_and_valleys
    # A roof ridge is a mountain and a gutter a valley, seen from outside.
    zigzag = ->(z) { Mesh.new([[0, 0, 0], [100, 0, z], [200, 0, 0], [0, 300, 0], [100, 300, z], [200, 300, 0]].map { |p| V3[*p] }, [[0, 1, 4, 3], [1, 2, 5, 4]]) }
    [[60, :mountain, :valley], [-60, :valley, :mountain]].each do |z, some, none|
      o = node('unfold_mesh', meshes: [zigzag.(z)], tab: 0)
      assert_equal 1, o[some].flatten.size
      assert_in_delta 300, o[some].flatten[0].length, 1e-9
      assert_empty o[none].flatten
    end
    slight = node('unfold_mesh', meshes: [zigzag.(0.5)], min_fold: 5)
    assert_empty slight[:folds].flatten
    dashed = node('unfold_mesh', meshes: [zigzag.(-60)], dash: 20)[:folds].flatten
    assert_equal 8, dashed.size
    assert_in_delta 300, dashed.map(&:points).flatten.combination(2).map { |a, b| a.distance(b) }.max, 1e-9
  end

  def test_size_limit_and_pieces_of_a_split
    ball = node('geodesic_sphere', radius: 300, detail: 4)
    o = assert_unfolded(ball, node('unfold_mesh', meshes: [ball], max_size: 500, tab: 0))
    o[:flat].each { |m| lo, hi = m.bounds; assert_operator [hi.x - lo.x, hi.y - lo.y].max, :<=, 500 + 1e-6 }
    assert_match(/Largest piece/, assert_raises(CricketError) { node('unfold_mesh', meshes: [ball], max_size: 20) }.message)
    assert_operator o[:outlines].size, :>, 1
    parts = node('split_mesh', mesh: ball, count: 5)[:pieces]
    whole = Mesh.join(parts)
    p = assert_unfolded(whole, node('unfold_mesh', meshes: parts, tab: 10), tab: 10)
    assert_equal [0, 1, 2, 3, 4], p[:shape_index].uniq.sort
    # Borders between the shapes are numbered on both sides.
    seams = p[:cut_numbers].each_with_index.with_object(Hash.new { |h, k| h[k] = [] }) { |(row, i), h| row.each { |n| h[n] << p[:shape_index][i] } }
    assert(seams.values.any? { |a, b| a != b })
    # The label plane of a piece and the one on the shape are the same spot of the same face.
    p[:shape_planes].each { |f| assert_operator whole.faces.each_index.map { |k| Poly.centroid(whole.points_of(whole.faces[k])).distance(f.origin) }.min, :<, 1e-6 }
  end

  def test_chain_to_sheets_and_cutting_file
    ball = node('geodesic_sphere', radius: 150, detail: 3)
    o = node('unfold_mesh', meshes: node('split_mesh', mesh: ball, count: 6)[:pieces], tab: 8, text: 5)
    n = node('nest', parts: o[:outlines], holes: o[:holes], lines: o[:folds], labels: o[:labels], width: 600, height: 400)
    assert_equal o[:outlines].size, n[:parts].flatten.size
    assert_in_delta o[:outlines].sum { |c| c.area.abs }, n[:parts].flatten.sum { |c| c.area.abs }, 1e-3
    assert_in_delta o[:folds].flatten.sum(&:length), n[:lines].flatten.sum(&:length), 1e-3
    assert_in_delta o[:labels].flatten.sum(&:length), n[:labels].flatten.sum(&:length), 1e-3
    file = node('cut_file', cut: n[:parts].flatten, holes: n[:holes].flatten, engrave: n[:lines].flatten + n[:labels].flatten, sheets: n[:sheets].flatten)
    refute_nil file
  end

  def test_labels_stay_inside
    ball = node('geodesic_sphere', radius: 150, detail: 2)
    o = node('unfold_mesh', meshes: [ball], tab: 6, text: 8)
    o[:labels].each_with_index do |row, i|
      faces = o[:flat][i].faces.map { |f| Curve.new(o[:flat][i].points_of(f), closed: true) }
      row.each { |c| c.points.each { |p| assert(faces.any? { |f| f.contains?(p) }, 'a number sticks out') } }
    end
  end

  def test_awkward_meshes
    fan = Mesh.new([[0, 0, 0], [0, 0, 100], [100, 0, 0], [0, 100, 0], [-100, 0, 0]].map { |p| V3[*p] }, [[0, 1, 2], [0, 1, 3], [0, 1, 4]])
    o = node('unfold_mesh', meshes: [fan])
    assert_equal 3, o[:outlines].size
    assert_match(/more than two faces/, @warnings.join)
    mixed = Mesh.new([[0, 0, 0], [100, 0, 0], [100, 100, 0], [0, 100, 0], [200, 0, 50], [200, 100, 50]].map { |p| V3[*p] }, [[0, 1, 2, 3], [1, 2, 5, 4]]) # faces look opposite ways
    assert_equal 1, node('unfold_mesh', meshes: [mixed], tab: 0)[:outlines].size
    twisted = Mesh.new([[0, 0, 0], [100, 0, 0], [100, 100, 60], [0, 100, 0]].map { |p| V3[*p] }, [[0, 1, 2, 3]])
    t = node('unfold_mesh', meshes: [twisted], tab: 0)
    assert_equal [0, 0], t[:faces].flatten
    assert_equal 1, t[:folds].flatten.size
    assert_raises(CricketError) { node('unfold_mesh', meshes: [Mesh.new([], [])]) }
    assert_raises(CricketError) { node('unfold_mesh', meshes: [node('geodesic_sphere', detail: 16)]) }
  end
end
