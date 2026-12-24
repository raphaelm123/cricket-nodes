# frozen_string_literal: true

require_relative 'solid_helper'

# Folding is checked against formulas from the literature and against the plain meaning of the word:
# no length inside a panel may change, and panels stay flat.
class FoldingTest < Minitest::Test
  include SolidHelper

  RAD = Math::PI / 180

  def pattern(kind = 'miura', **more) = node('fold_pattern', kind: kind, columns: 6, rows: 6, width: 400, height: 300, **more)[:pattern]

  # Largest change of a side or diagonal, measured here and not taken from the node.
  def stretch(flat, folded)
    flat.faces.flat_map { |f| f.combination(2).map { |a, b| ((folded.verts[a].distance(folded.verts[b]) / flat.verts[a].distance(flat.verts[b])) - 1).abs } }.max
  end

  def same_shape?(a, b, tol = 0.01)
    (a.verts.size == b.verts.size) && [0, a.verts.size / 3, a.verts.size - 1].all? do |i|
      a.verts.each_index.all? { |j| (a.verts[i].distance(a.verts[j]) - b.verts[i].distance(b.verts[j])).abs < tol }
    end
  end

  # Miura against its closed form (Schenk & Guest 2013), with the tilt of the panels taken from one fold angle.
  def test_miura_closed_form
    { 60 => [6, 4], 45 => [5, 3], 80 => [3, 7] }.each do |angle, (nx, ny)|
      p = node('fold_pattern', columns: nx, rows: ny, width: 400, height: 300, angle: angle)[:pattern]
      a = angle * RAD
      b = 400 / Math.sin(a) # length of a zigzag side
      [2, 15, 40, 63, 88, 97].each do |amount|
        o = node('fold', pattern: p, amount: amount)
        zigzag = o[:folds].zip(o[:angles]).select { |c, _| (c.points[0].z - c.points[1].z).abs < 1e-6 }.map { |_, v| v.abs }
        straight = o[:angles].map(&:abs) - zigzag
        tilt = zigzag[0] / 2 * RAD
        zigzag.each { |v| assert_in_delta zigzag[0], v, 1e-5 }
        straight.each { |v| assert_in_delta Math.cos(a) * Math.tan(tilt), Math.tan(v / 2 * RAD), 1e-5 * (1 + Math.tan(tilt)) }
        k = Math.sqrt(1 + ((Math.cos(tilt) * Math.tan(a))**2))
        size = o[:mesh].bounds.then { |lo, hi| hi - lo }
        assert_in_delta nx * b * Math.cos(tilt) * Math.tan(a) / k, size.x, 1e-3, "width at #{amount}"
        assert_in_delta (ny * 300 * Math.sqrt(1 - ((Math.sin(tilt) * Math.sin(a))**2))) + (b / k), size.y, 1e-3, "length at #{amount}"
        assert_in_delta 300 * Math.sin(tilt) * Math.sin(a), size.z, 1e-3, "height at #{amount}"
        assert_in_delta 0, o[:mesh].bounds[0].z, 1e-6
        assert_in_delta amount, o[:reached], 1.5
      end
    end
  end

  def test_every_pattern_folds_without_stretching
    Folding::Patterns::ALL.each do |kind|
      o = node('fold_pattern', kind: kind, columns: 4, rows: 4, width: 400, height: 300, bend: 90)
      flat = o[:pattern]
      assert(flat.faces.each_index.all? { |f| flat.face_normal(f).z > 0.999 }, kind)
      assert_equal flat.area.round(3), flat.boundary_loops.sum { |l| Poly.area_vector(flat.points_of(l)).length }.round(3), "#{kind} has gaps"
      [3, 20, 50, 80, 97].each do |amount|
        r = node('fold', pattern: flat, amount: amount)
        what = "#{kind} at #{amount}"
        assert_operator stretch(flat, r[:mesh]), :<, 1e-6, what
        assert(r[:mesh].faces.all? { |f| Poly.flat?(r[:mesh].points_of(f), 1e-3) }, what)
        assert_operator r[:reached], :>, amount - 3, what
        signs = Folding.angles(r[:mesh])
        r[:mesh].creases.each { |k, v| assert_operator signs[k] * v, :>, 0, "#{what}: a fold goes the wrong way" }
        assert_equal r[:mountain].size, r[:angles].count(&:negative?), what
        assert_equal o[:valley].size, r[:angles].count(&:positive?), what
      end
    end
  end

  def test_mountain_sticks_up
    p = node('fold_pattern', kind: 'pleats', columns: 2, width: 100, height: 300)
    assert_equal 1, p[:mountain].size
    r = node('fold', pattern: p[:pattern], amount: 50)
    assert_in_delta(-90, r[:angles][0], 1e-9)
    assert_in_delta 100 / Math.sqrt(2), r[:mountain][0].points[0].z, 1e-6
    over = node('fold', pattern: p[:pattern], amount: 50, turn_over: true)
    assert_in_delta 0, over[:valley][0].points[0].z, 1e-6
    assert_empty over[:mountain]
  end

  def test_steady
    %w[waterbomb yoshimura resch\ triangles].each do |kind|
      p = pattern(kind, columns: 4, rows: 3)
      last = nil
      [30, 31, 32, 33].each do |a|
        m = node('fold', pattern: p, amount: a)[:mesh]
        assert_equal m.verts, node('fold', pattern: p, amount: a)[:mesh].verts, "#{kind}: not the same twice"
        move = last && m.verts.zip(last.verts).map { |x, y| x.distance(y) }.max
        assert_operator move, :<, 200, "#{kind} jumps at #{a}" if move
        last = m
      end
    end
  end

  def test_arch
    p = node('fold_pattern', kind: 'arched miura', columns: 4, rows: 12, width: 400, height: 600, bend: 180)[:pattern]
    m = node('fold', pattern: p, amount: 60)[:mesh]
    # Every second zigzag row lies on one circle around a level axis along x.
    ring = (0..12).step(2).map { |j| m.verts[(j * 5) + 2] }
    a, b, c = ring.values_at(0, 3, 6)
    assert_operator b.z, :>, a.z + 500, 'stands on its ends'
    assert_in_delta a.x, c.x, 1e-3
    d = 2 * ((a.y * (b.z - c.z)) + (b.y * (c.z - a.z)) + (c.y * (a.z - b.z)))
    q = [a, b, c].map { |v| (v.y**2) + (v.z**2) }
    y = ((q[0] * (b.z - c.z)) + (q[1] * (c.z - a.z)) + (q[2] * (a.z - b.z))) / d
    z = ((q[0] * (c.y - b.y)) + (q[1] * (a.y - c.y)) + (q[2] * (b.y - a.y))) / d
    r = ring.map { |v| Math.hypot(v.y - y, v.z - z) }
    assert_in_delta r.min, r.max, 0.01
    assert_raises(CricketError) { node('fold_pattern', kind: 'arched miura', rows: 3, bend: 360) }
  end

  def test_resch_closes_to_a_flat_skin
    p = pattern('resch triangles', columns: 3, rows: 3, width: 300)
    m = node('fold', pattern: p, amount: 100)[:mesh]
    skin = m.faces.select { |f| f.each_index.all? { |i| (p.verts[f[i]].distance(p.verts[f[i - 1]]) - 300).abs < 1e-6 } }
    assert_equal 8, skin.size
    zs = skin.flatten.map { |i| m.verts[i].z }
    assert_in_delta zs.min, zs.max, 1.5 # it stops just before 100 %
    assert_in_delta 300 / Math.sqrt(3), zs.max, 1.5 # the tripods below
  end

  def test_unroll_gives_the_pattern_back
    { 'miura' => 60, 'waterbomb' => 25, 'yoshimura' => 12, 'resch triangles' => 50, 'arched miura' => 40 }.each do |kind, amount|
      p = pattern(kind, columns: 4, rows: 4, bend: 90)
      m = node('fold', pattern: p, amount: amount)[:mesh]
      u = node('unroll', geometry: [Mesh.new(m.verts, m.faces)])
      assert_equal 1, u[:outlines].size, kind
      border = p.points_of(p.boundary_loops[0])
      assert_in_delta p.area, u[:outlines][0].area.abs, p.area * 1e-6, kind
      assert_in_delta border.each_index.sum { |i| border[i].distance(border[i - 1]) }, u[:outlines][0].length, 0.01, kind
      assert_equal p.creases.size, u[:folds][0].size, kind
      flat, gap = Folding.develop(m)
      assert_operator gap, :<, 1e-3
      assert same_shape?(p, Mesh.new(flat.map { |x, y| V3[x, y] }, p.faces)), kind
    end
  end

  def test_folded_mesh_works_elsewhere
    m = node('fold', pattern: pattern, amount: 40)[:mesh]
    assert_solid node('thicken', geometry: m, thickness: 5)
    assert_equal 36, node('morph_to_surface', module: [m], surface: wavy, u: 2, v: 2, detail: 1)[:meshes].first.faces.size
    moved = m.transform(Xform.rotate(V3::O, V3[1, 2, 3], 40))
    again = node('fold', pattern: moved, amount: 40)[:mesh]
    assert same_shape?(m, again), 'a folded sheet can be folded again'
    # A plain mesh keeps its shape but forgets its folds: they are read from how it is bent.
    assert same_shape?(m, node('fold', pattern: Mesh.new(m.verts, m.faces), amount: 40)[:mesh])
  end

  def test_fixed_panel_and_plane
    p = pattern.transform(Xform.rotate(V3[100, 0, 0], V3::X, 70))
    m = node('fold', pattern: p, amount: 50, fixed: 7)[:mesh]
    p.faces[7].each { |v| assert m.verts[v].near?(p.verts[v], 1e-6) }
    assert_raises(CricketError) { node('fold', pattern: p, fixed: 36) }
    level = node('fold', pattern: p, amount: 50)[:mesh]
    n = p.face_normal(0)
    assert_in_delta 0, level.verts.map { |v| (v - p.verts[0]).dot(n) }.min, 1e-3
  end

  def test_lines_to_pattern
    # A square with a cross and one more fold, drawn carelessly: gaps, overlaps, lines that run past each other.
    lines = { border: [poly([0, 0], [1000, 0.5], [1000, 1000], [0, 1000])],
              valley: [line([0, 0, 0], [999, 999.4, 0]), line([1, 999, 0], [1000, 0, 0])], mountain: [line([500, -1, 0], [500, 1001, 0])] }
    o = node('fold_from_lines', **lines, gap: 3)
    assert_equal 6, o[:panels]
    assert_equal [2, 4], [o[:mountain].size, o[:valley].size]
    assert_empty @warnings
    assert_in_delta 1e6, o[:pattern].area, 3000
    r = node('fold', pattern: o[:pattern], amount: 60)
    assert_operator r[:stretch], :<, 1e-4
    assert_operator r[:reached], :>, 55
    # The lines of a pattern give the same pattern back.
    p = node('fold_pattern', kind: 'waterbomb', columns: 3, rows: 3)
    q = node('fold_from_lines', mountain: p[:mountain], valley: p[:valley], border: p[:border])
    assert_equal p[:pattern].faces.size, q[:panels]
    assert_equal node('fold', pattern: p[:pattern], amount: 30)[:angles].map { |a| a.round(3) }.sort, node('fold', pattern: q[:pattern], amount: 30)[:angles].map { |a| a.round(3) }.sort
  end

  def test_careless_lines
    box = rect(1000, 600)
    o = node('fold_from_lines', border: [box], mountain: [line([0, 300, 0], [400, 300, 0])])
    assert_equal 1, o[:panels]
    assert_match(/inside a panel/, @warnings.join)
    o = node('fold_from_lines', border: [box, rect(100, 100).transform(Xform.translate(V3[200, 250, 0]))], mountain: [line([0, 300, 0], [200, 300, 0]), line([300, 300, 0], [1000, 300, 0])])
    assert_equal 2, o[:panels]
    assert_equal 2, o[:pattern].boundary_loops.size
    # A hole in the way: the fold on both sides of it runs in one line, so it still folds.
    r = node('fold', pattern: o[:pattern], amount: 40)
    assert_operator r[:stretch], :<, 1e-4
    r[:angles].each { |a| assert_in_delta(-72, a, 1) }
    [{}, { border: [line([0, 0, 0], [100, 0, 0])] }, { border: [helix] }, { mountain: [line([0, 0, 0], [0, 0, 0])] }].each { |h| assert_raises(CricketError) { node('fold_from_lines', **h) } }
  end

  def test_stuck_is_said
    # Three folds that meet in a point cannot fold with stiff panels.
    out = [[0, 0], [1000, 0], [1000, 1000], [0, 1000]]
    p = node('fold_from_lines', border: [poly(*out)], mountain: [line([500, 500, 0], [0, 0, 0]), line([500, 500, 0], [1000, 0, 0]), line([500, 500, 0], [500, 1000, 0])])[:pattern]
    r = node('fold', pattern: p, amount: 50)
    assert_match(/stuck/, @warnings.join)
    assert_operator r[:reached], :<, 5
    assert_operator r[:stretch], :<, 1e-4
    c = node('fold_check', pattern: p)
    assert c[:unfolds]
    refute c[:folds_flat]
    assert_match(/odd number/, c[:notes][0])
    assert c[:problems][0].near?(V3[500, 500, 0])
  end

  def test_collisions
    p = pattern('yoshimura', columns: 8, rows: 2, width: 600, height: 200)
    assert_equal 0, node('fold', pattern: p, amount: 10)[:collisions]
    assert_operator node('fold', pattern: p, amount: 60)[:collisions], :>, 0
    assert_match(/pass through/, @warnings.join)
    a = Mesh.new([V3[0, 0, 0], V3[100, 0, 0], V3[0, 100, 0], V3[20, 20, -50], V3[20, 20, 50], V3[60, 80, 50]], [[0, 1, 2], [3, 4, 5]])
    assert_equal [[0, 1]], Folding.collisions(a)
    assert_empty Folding.collisions(Mesh.new([*a.verts[0, 3], *a.verts[3, 3].map { |v| v + V3[200, 0, 0] }], a.faces))
  end

  def test_check
    Folding::Patterns::ALL.each do |kind|
      c = node('fold_check', pattern: pattern(kind, bend: 90))
      assert c[:unfolds], kind
      # Resch's stars close to tripods, which stand up instead of lying flat.
      assert_equal kind != 'resch triangles', c[:folds_flat], "#{kind}: #{c[:notes].first}"
    end
    c = node('fold_check', pattern: node('fold', pattern: pattern, amount: 55)[:mesh])
    assert c[:folds_flat]
    assert_in_delta 0, c[:worst], 1e-5
    c = node('fold_check', pattern: node('geodesic_sphere'))
    refute c[:unfolds]
    wrong = node('fold_pattern', columns: 2, rows: 2)
    c = node('fold_check', pattern: wrong[:pattern], mountain: wrong[:mountain] + wrong[:valley])
    assert_match(/4 mountain and 0 valley/, c[:notes][0])
    skew = node('fold_from_lines', border: [rect(1000, 1000)], mountain: [line([400, 500, 0], [0, 0, 0]), line([400, 500, 0], [1000, 0, 0]), line([400, 500, 0], [1000, 1000, 0])], valley: [line([400, 500, 0], [0, 1000, 0])])
    assert_match(/every second angle/, node('fold_check', pattern: skew[:pattern])[:notes][0])
  end

  # Independent of the test in the node: no corner of a board lies inside another board.
  def deep_corners(solids, depth)
    planes = solids.map { |s| s.faces.each_index.map { |f| [s.face_normal(f), s.verts[s.faces[f][0]]] } }
    solids.each_with_index.sum do |s, i|
      solids.each_index.sum { |j| i == j ? 0 : s.verts.count { |v| planes[j].all? { |n, o| (v - o).dot(n) < -depth } } }
    end
  end

  def test_thick_panels
    { 'miura' => 55, 'waterbomb' => 20, 'arched miura' => 45, 'square twist' => 12 }.each do |kind, amount|
      m = node('fold', pattern: pattern(kind, columns: 3, rows: 3, width: 700, height: 700, bend: 90), amount: amount)[:mesh]
      %w[bevel square].product(%w[middle above below]).each do |edges, position|
        o = node('fold_thick', pattern: m, thickness: 16, edges: edges, position: position, gap: 1)
        what = "#{kind} #{edges} #{position}"
        assert_equal m.faces.size, o[:panels].size
        o[:panels].each { |s| assert_solid s, what }
        # Beside a fold there is always room. Boards that only share a corner may still meet; that must be said.
        assert_equal 0, o[:clashes], what if %w[miura waterbomb].include?(kind)
        assert_equal 0, deep_corners(o[:panels], 0.4), what if o[:clashes].zero?
        assert_match(/push into/, @warnings.join) if o[:clashes].positive?
      end
    end
  end

  def test_boards_have_room_on_the_right_side
    p = node('fold_pattern', kind: 'pleats', columns: 3, width: 400, height: 300)[:pattern]
    m = node('fold', pattern: p, amount: 50, fixed: 1)[:mesh] # valley at x = 800, mountain at x = 400
    s = node('fold_thick', pattern: m, thickness: 20, gap: 0)[:panels][1]
    x = ->(z, way) { s.verts.select { |v| (v.z - z).abs < 1e-6 }.map(&:x).public_send(way) }
    # 90 degree folds: cut back by half the thickness at the closing side only
    assert_in_delta 410, x.(-10, :min), 1e-6
    assert_in_delta 400, x.(10, :min), 1e-6
    assert_in_delta 790, x.(10, :max), 1e-6
    assert_in_delta 800, x.(-10, :max), 1e-6
    # Room for 90 degrees is enough for every angle below, also when the boards are cut from the flat pattern.
    flat = node('fold_thick', pattern: p, thickness: 20, gap: 0)[:panels][1]
    assert_in_delta s.volume, flat.volume, 1e-3
    assert_in_delta 20 * ((400 * 300) - (2 * 300 * 2.5)), s.volume, 1e-3
  end

  def test_drilled_boards
    m = node('fold', pattern: pattern('miura', columns: 3, rows: 3), amount: 40)[:mesh]
    o = node('fold_thick', pattern: m, thickness: 12, holes: 10, spacing: 150, edge: 30)
    o[:panels].each { |s| assert_solid s }
    assert_operator o[:hole_points].size, :>, 40
    bare = node('fold_thick', pattern: m, thickness: 12)[:panels].sum(&:volume)
    drilled = o[:panels].sum(&:volume)
    ring = 16 * 0.5 * 25 * Math.sin(2 * Math::PI / 16)
    assert_in_delta bare - drilled, o[:hole_points].size * 12 * ring, 1e-2
    assert_raises(CricketError) { node('fold_thick', pattern: m, thickness: 2000) }
    node('fold_thick', pattern: m, thickness: 12, holes: 10, edge: 300)
    assert_match(/no room/, @warnings.join)
  end

  def surfaces
    dome = ->(u, v) { V3[u * 6000, v * 5000, 1400 * Math.sin(Math::PI * u) * Math.sin(Math::PI * v)] }
    { 'hill' => dome, 'vault' => ->(u, v) { V3[u * 5000, 2500 * Math.sin((v - 0.5) * 2), 2500 * Math.cos((v - 0.5) * 2)] },
      'saddle' => ->(u, v) { V3[u * 6000, v * 6000, 4000 * (((u - 0.5)**2) - ((v - 0.5)**2))] } }
      .transform_values { |f| Surface.new(Array.new(13) { |j| Array.new(13) { |i| f.(i / 12.0, j / 12.0) } }) }
  end

  def test_fold_onto_surface
    surfaces.each do |name, s|
      [['miura', 9, 7, true], ['miura', 9, 7, false], ['waterbomb', 5, 5, false]].each do |kind, nx, ny, press|
        next if press && name == 'saddle' # slow, and covered by the hill

        o = node('fold_onto', surface: s, kind: kind, columns: nx, rows: ny, folds_flat: press)
        what = "#{kind} on #{name}"
        assert_empty @warnings, what
        assert_operator stretch(o[:pattern], o[:mesh]), :<, 1e-6, what
        assert(o[:mesh].faces.all? { |f| Poly.flat?(o[:mesh].points_of(f), 1e-3) }, what)
        assert(o[:pattern].verts.all? { |v| v.z.abs < 1e-9 }, what)
        c = node('fold_check', pattern: o[:mesh])
        assert c[:unfolds], what
        assert c[:folds_flat], "#{what}: #{c[:notes].first}" if press
        assert_operator o[:average], :<, 70, what
        # Folding the flat pattern leads to the same shape.
        assert same_shape?(o[:mesh], node('fold', pattern: o[:pattern], amount: o[:amount])[:mesh], 0.5), what if press
      end
    end
  end

  def test_impossible_surface_is_said
    ball = Surface.new(Array.new(13) { |j| Array.new(13) { |i| a = i * 0.24; b = (j - 6) * 0.24; V3[1000 * Math.cos(b) * Math.cos(a), 1000 * Math.cos(b) * Math.sin(a), 1000 * Math.sin(b)] } })
    o = node('fold_onto', surface: ball, columns: 6, rows: 6)
    assert_operator o[:open], :>, 1
    assert_match(/cannot be made from one flat piece/, @warnings.join)
    refute node('fold_check', pattern: o[:mesh])[:unfolds]
    assert(o[:mesh].verts.all?(&:finite?))
  end

  def test_cut_lines
    p = pattern('miura', columns: 4, rows: 4)
    o = node('fold_lines', pattern: node('fold', pattern: p, amount: 30)[:mesh])
    assert_in_delta p.area, o[:outline].area.abs, 1
    total = p.creases.keys.sum { |k| a, b = k.divmod(p.verts.size); p.verts[a].distance(p.verts[b]) }
    assert_in_delta total, (o[:mountain] + o[:valley]).sum(&:length), 1e-6
    d = node('fold_lines', pattern: p, dash: 20, gap: 10, relief: 12)
    assert_equal 9, d[:point_holes].size
    dashes = d[:mountain] + d[:valley]
    assert_in_delta total * 2 / 3, dashes.sum(&:length), 1
    dashes.each { |c| assert_in_delta 20, c.length, 2 }
    file = node('cut_file', cut: [d[:outline], *d[:point_holes]], holes: dashes, engrave: o[:mountain])
    assert_equal 9, file[:circles]
    sheet = node('nest', parts: [o[:outline]], lines: [o[:mountain] + o[:valley]], width: 3000, height: 2000)
    assert_equal o[:mountain].size + o[:valley].size, sheet[:lines][0].size
    # pleats: straight folds are one line each
    assert_equal 5, node('fold_lines', pattern: pattern('waterbomb', columns: 3, rows: 5))[:mountain].count { |c| c.length > 1499 }
  end

  def test_silly_input
    p = pattern
    [-> { node('fold', pattern: node('box')) }, -> { node('fold', pattern: rect.to_mesh) }, -> { node('fold', pattern: Mesh.new([], [])) },
     -> { node('fold_pattern', columns: 400, rows: 400) }, -> { node('fold_thick', pattern: p, thickness: 1000) },
     -> { node('fold_onto', surface: wavy, columns: 60, rows: 60) }, -> { node('fold_lines', pattern: node('sphere')) },
     -> { node('fold_pattern', kind: 'square twist', angle: 20) }].each { |run| assert_raises(CricketError, &run) }
    node('fold', pattern: p, amount: 10, mountain: [line([0, 0, 50], [100, 0, 50])], valley: [line([400, 0, 0], [400, 2000, 0])])
    assert_match(/1 line left out/, @warnings.join)
    node('fold', pattern: p, amount: 0)[:mesh].verts.zip(p.verts) { |a, b| assert a.near?(b, 1e-6), 'nothing moves at 0' }
  end

  def test_quick
    p = node('fold_pattern', columns: 17, rows: 17)[:pattern]
    node('fold', pattern: pattern, amount: 30)
    assert_operator ms { node('fold', pattern: p, amount: 55) }, :<, 4000
    w = node('fold_pattern', kind: 'waterbomb', columns: 8, rows: 6)[:pattern]
    assert_operator ms { node('fold', pattern: w, amount: 55) }, :<, 4000
    big = node('fold_pattern', columns: 60, rows: 60)[:pattern]
    assert_operator ms { assert_raises(CricketError) { node('fold', pattern: big) } }, :<, 2000
  end
end
