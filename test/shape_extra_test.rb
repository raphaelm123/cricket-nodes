# frozen_string_literal: true

require_relative 'solid_helper'
require 'tmpdir'

# The shortest way between two shapes, repairing meshes and solid letters.
class ShapeExtraTest < Minitest::Test
  include SolidHelper

  def box(x = 0, y = 0, z = 0, w = 100, d = 100, h = 100) = Solids.box(Frame.new(V3[x, y, z]), 0, w, 0, d, 0, h)
  def ball(r, at = [0, 0, 0], sides = 24) = Solids.ball(V3[*at], r, sides)
  def tilt = Xform.translate(V3[300, -200, 90]) * Xform.rotate(V3::O, V3[1, 2, 0.5], 63)
  def refused(match, &) = assert_match(match, assert_raises(CricketError, &).message)
  def turned(rng, far) = Xform.translate(V3[*Array.new(3) { rng.rand(-far..far) }]) * Xform.rotate(V3::O, V3[rng.rand + 0.1, rng.rand, rng.rand], rng.rand * 360)

  # ---- shortest distance ----------------------------------------------------------------------------

  # A second way that shares nothing with the first: the distance between two convex shapes falls steadily towards its
  # lowest value, so going to and fro between nearest points finds it (each shape as the planes it lies behind).
  def to_and_fro(a, b)
    planes = [a, b].map { |m| m.faces.each_index.map { |f| [m.face_normal(f), m.face_normal(f).dot(m.verts[m.faces[f][0]])] } }
    # Dykstra: the nearest point of a convex shape, from its planes only.
    near = lambda do |p, list|
      add = Array.new(list.size, V3::O)
      300.times do
        old = p
        list.each_with_index do |(n, d), i|
          q = p + add[i]
          h = n.dot(q) - d
          p = h.positive? ? q - (n * h) : q
          add[i] = q - p
        end
        break if p.distance(old) < 1e-9
      end
      p
    end
    p = a.verts.sum(V3::O) / a.verts.size
    q = nil
    2000.times do
      q = near.(p, planes[1])
      r = near.(q, planes[0])
      break if r.distance(p) < 1e-8

      p = r
    end
    p.distance(q)
  end

  # Every side against every side and every corner against every face, through other code.
  def by_force(a, b)
    lines = [a, b].map { |m| m.edges.map { |i, j| [m.verts[i], m.verts[j]] } }
    sides = lines[0].product(lines[1]).map { |(p, q), (r, s)| x, y = Measuring.between(p, q, r, s); x.distance(y) }.min
    corners = [[a, b], [b, a]].flat_map { |m, o| t = SurfaceMap::Target.new(o); m.verts.map { |v| t.nearest(v).point.distance(v) } }.min
    [sides, corners].min
  end

  def test_clearance_of_random_boxes
    rng = Random.new(5)
    apart = 0
    30.times do |k|
      a, b = Array.new(2) { box(-50, -30, -20, 100, 60, 40).transform(turned(rng, 90)) }
      o = node('clearance', a: a, b: b)
      if o[:touch]
        assert_equal 0, o[:distance]
        assert_nil o[:line]
        assert_operator to_and_fro(a, b), :<, 1e-2, "boxes #{k}"
        next
      end
      apart += 1
      assert_in_delta by_force(a, b), o[:distance], 1e-6, "boxes #{k}"
      assert_in_delta to_and_fro(a, b), o[:distance], 1e-2, "boxes #{k}"
      assert_in_delta o[:distance], o[:on_a].distance(o[:on_b]), 1e-9
      assert_equal [o[:on_a], o[:on_b]], o[:line].points
      [[a, o[:on_a]], [b, o[:on_b]]].each { |m, p| assert_operator SurfaceMap::Target.new(m).nearest(p).point.distance(p), :<, 1e-6 }
      assert_in_delta o[:distance], node('clearance', a: b, b: a)[:distance], 1e-9
    end
    assert_operator apart, :>, 8
    assert_operator apart, :<, 30
  end

  def test_clearance_between_edges
    # Two crossed sticks: no corner and no face is anywhere near the nearest place.
    a = box(-500, -5, -5, 1000, 10, 10).transform(Xform.rotate(V3::O, V3::X, 45))
    b = box(-5, -500, -5, 10, 1000, 10).transform(Xform.translate(V3[0, 0, 50]) * Xform.rotate(V3::O, V3::Y, 45))
    o = node('clearance', a: a, b: b)
    assert_in_delta 50 - (2 * 5 * Math.sqrt(2)), o[:distance], 1e-9
    assert o[:on_a].near?(V3[0, 0, 5 * Math.sqrt(2)], 1e-6)
  end

  def test_clearance_when_nothing_is_between
    assert node('clearance', a: box, b: box(100))[:touch], 'side against side'
    assert node('clearance', a: box, b: box(100, 100, 100))[:touch], 'corner on corner'
    assert node('clearance', a: box, b: box)[:touch], 'the same'
    assert node('clearance', a: box(-500, 40, 40, 2000, 5, 5), b: box)[:touch], 'right through, no corner inside'
    inside = node('clearance', a: box(40, 40, 40, 5, 5, 5), b: box)
    assert_equal 0, inside[:distance]
    assert inside[:on_a].near?(inside[:on_b])
    assert node('clearance', a: box, b: box(40, 40, 40, 5, 5, 5))[:touch]
    refute node('clearance', a: box, b: box(100.01))[:touch]
  end

  def test_clearance_in_a_hollow
    hollow = Mesh.join([box(0, 0, 0, 100, 100, 100), box(10, 10, 10, 80, 80, 80).flip])
    assert_in_delta 5, node('clearance', a: hollow, b: box(15, 20, 20, 10, 10, 10))[:distance], 1e-9
    assert node('clearance', a: hollow, b: box(2, 50, 50, 2, 2, 2))[:touch], 'in the wall'
    open = Mesh.new(box.verts, box.faces[1..])
    assert_in_delta 40, node('clearance', a: open, b: box(40, 40, 50, 5, 5, 5))[:distance], 1e-9
  end

  def test_clearance_of_copies_and_surfaces
    shape = [box(-10, -10, 0, 20, 20, 50), ball(15, [0, 0, 80])]
    move = Xform.new([V3[0, 2, 0], V3[-2, 0, 0], V3[0, 0, 2], V3[400, 100, 0]])
    mirrored = Xform.new([V3[-1, 0, 0], V3::Y, V3::Z, V3[-200, 0, 0]])
    a = Instance.new(shape, move)
    b = Instance.new(shape, mirrored)
    whole = shape.product(shape).map { |s, t| node('clearance', a: s.transform(move), b: t.transform(mirrored))[:distance] }.min
    assert_in_delta whole, node('clearance', a: a, b: b)[:distance], 1e-9
    assert_in_delta shape.product(shape).map { |s, t| by_force(s.transform(move), t.transform(mirrored)) }.min, whole, 1e-6
    o = node('clearance', a: wavy, b: box(200, 200, 500))
    assert_in_delta by_force(wavy.to_mesh, box(200, 200, 500)), o[:distance], 1e-6
    assert_equal 3, node('clearance', a: box, b: [box(200), box(300), box(50)])[:distance].size
  end

  def test_clearance_refuses
    refused(/not a curve/) { node('clearance', a: line([0, 0, 0], [1, 0, 0]), b: box) }
    refused(/empty/) { node('clearance', a: Mesh.new([], []), b: box) }
    flat = Mesh.new([V3::O, V3[10, 0, 0], V3[20, 0, 0]], [[0, 1, 2]]) # no area, but still something
    assert_in_delta 80, node('clearance', a: flat, b: box(100))[:distance], 1e-9
  end

  def test_clearance_is_quick
    a = ball(100, [0, 0, 0], 100)
    b = ball(100, [250, 30, 20], 100)
    assert_operator a.faces.size, :>=, 5000
    t = ms { @o = node('clearance', a: a, b: b) }
    centres = V3[250, 30, 20].length
    assert_operator @o[:distance], :>=, centres - 200
    assert_in_delta centres - 200, @o[:distance], 0.4
    puts "clearance of 2 x 5000 faces: #{t.round} ms"
    assert_operator t, :<, 6000
  end

  # ---- repair ---------------------------------------------------------------------------------------

  def loose(mesh) = Mesh.new(mesh.faces.flat_map { |f| mesh.points_of(f) }, mesh.faces.each_with_object([]) { |f, l| o = l.sum(&:size); l << (o...(o + f.size)).to_a })
  def without(mesh, *gone) = Mesh.new(mesh.verts, mesh.faces.reject.with_index { |_, i| gone.include?(i) })
  def tri(mesh) = Mesh.new(mesh.verts, mesh.triangles)
  def tube(r, h, n = 24, up: 1) = Mesh.new([0, h].flat_map { |z| circle(r, n, [0, 0, z]).points }, Array.new(n) { |i| j = (i + 1) % n; f = [i, j, j + n, i + n]; up == 1 ? f : f.reverse })

  def repaired(mesh, volume, name, **more)
    o = node('repair_mesh', mesh: mesh, **more)
    assert o[:closed], "#{name}: #{o[:report]}"
    assert_empty o[:open_edges], name
    assert_solid(o[:mesh], name, apart: false)
    assert_in_delta volume, o[:mesh].volume, volume * 1e-6, name
    o
  end

  def test_a_sound_mesh_stays_as_it_is
    hollow = Mesh.join([box, box(10, 10, 10, 80, 80, 80).flip])
    touching = Mesh.join([box, box(100), box(200, 100)])
    list = [box, tri(box).transform(tilt), ball(100), hollow, touching, Solids.prism(rect.points, [circle(50, 24, [300, 300, 0]).points], V3[0, 0, 20]), wavy.to_mesh, tower.to_mesh]
    list.each_with_index do |m, i|
      o = node('repair_mesh', mesh: m, largest_hole: 50)
      assert_same m, o[:mesh], "mesh #{i}: #{o[:report]}"
      assert_equal 'Nothing to repair', o[:report]
      assert_equal m.closed?, o[:closed]
    end
  end

  def test_loose_faces_are_joined
    [box, ball(100), tri(box).transform(tilt)].each { |m| repaired(loose(m), m.volume, 'loose') }
    rng = Random.new(2)
    m = loose(ball(100))
    rough = Mesh.new(m.verts.map { |v| v + V3[*Array.new(3) { rng.rand(-0.002..0.002) }] }, m.faces)
    o = node('repair_mesh', mesh: rough)
    assert o[:closed], o[:report]
    assert_in_delta ball(100).volume, o[:mesh].volume, 1000
    refute node('repair_mesh', mesh: rough, tolerance: 0.0001, largest_hole: 0)[:closed]
  end

  def test_faces_look_outwards
    m = tri(ball(100))
    rng = Random.new(3)
    mixed = Mesh.new(m.verts, m.faces.map { |f| rng.rand < 0.4 ? f.reverse : f })
    assert_match(/Turned \d+ faces round/, repaired(mixed, m.volume, 'mixed')[:report])
    repaired(m.flip, m.volume, 'inside out')
    # Two solids, one of them inside out: together they still have a volume above zero.
    two = Mesh.join([box(0, 0, 0, 200, 200, 200), box(300).flip])
    assert_equal 'Turned 6 faces round', repaired(two, 9_000_000, 'one of two')[:report]
    # A hollow stays a hollow.
    hollow = Mesh.join([box, box(10, 10, 10, 80, 80, 80).flip])
    repaired(Mesh.new(hollow.verts, hollow.faces.each_with_index.map { |f, i| [1, 8].include?(i) ? f.reverse : f }), hollow.volume, 'hollow')
  end

  def test_double_and_empty_faces_go
    b = tri(box)
    repaired(Mesh.new(b.verts, b.faces + [b.faces[3], b.faces[5].reverse, b.faces[0].rotate(1)]), b.volume, 'double')
    repaired(Mesh.new(b.verts, b.faces + [[0, 1, 1], [2, 2, 2]]), b.volume, 'collapsed')
    assert_equal 6, repaired(Mesh.join([box, box]), box.volume, 'all of it twice')[:mesh].faces.size
    # A needle without area between two faces, whose neighbour does not know its middle corner.
    v = box.verts + [V3[50, 0, 0]]
    f = box.faces.dup
    f[2] = [0, 8, 1, 5, 4]
    repaired(Mesh.new(v, f + [[0, 1, 8]]), box.volume, 'needle')
    # Two boxes with the wall between them left in twice.
    walls = Mesh.join([box, box(100)]).weld
    o = repaired(without(walls, 0), 2_000_000, 'wall between', largest_hole: 200)
    assert_match(/double/, o[:report])
  end

  def test_cracks_close
    # One side is divided, the one next to it is not.
    v = box.verts + [V3[50, 0, 100], V3[50, 0, 0]]
    f = box.faces.dup
    f[2] = [0, 9, 8, 4]
    m = Mesh.new(v, f + [[9, 1, 5, 8]])
    refute m.closed?
    assert_match(/Closed cracks along 2 edges/, repaired(m, 1_000_000, 'crack')[:report])
  end

  def test_holes_are_filled
    6.times { |i| repaired(without(box, i), 1_000_000, "side #{i}", largest_hole: 142) }
    m = tri(ball(100))
    [[5], [40, 41], [200, 201, 202, 203], [0, 1]].each do |gone|
      o = node('repair_mesh', mesh: without(m, *gone))
      assert o[:closed], "ball without #{gone}: #{o[:report]}"
      assert_solid(o[:mesh], 'ball')
      assert_in_delta m.volume, o[:mesh].volume, m.volume * 0.01
    end
    o = node('repair_mesh', mesh: without(box, 1), largest_hole: 100)
    refute o[:closed]
    assert_match(/use 142/, @warnings.join)
    assert_equal 1, o[:open_edges].size
    assert_in_delta 400, o[:open_edges][0].length, 1e-6
  end

  def test_the_end_of_a_tube_is_a_ring
    a = circle(50, 24).area - circle(40, 24).area
    [-1, 1].each do |way| # the walls agree, or the inner one looks the wrong way
      m = Mesh.join([tube(50, 200), tube(40, 200, up: way)])
      o = repaired(m, a * 200, "tube #{way}")
      assert_equal(2, o[:mesh].holes.size)
      assert_match(/Filled 2 holes/, o[:report])
    end
    # Too large for the outside: then the bore is not closed either.
    o = node('repair_mesh', mesh: Mesh.join([tube(50, 200), tube(40, 200, up: -1)]), largest_hole: 90)
    assert_equal 4, o[:open_edges].size
  end

  def test_a_sheet_keeps_its_edge
    n = 6
    at = ->(i, j) { (j * (n + 1)) + i }
    pts = Array.new((n + 1)**2) { |k| V3[(k % (n + 1)) * 10, (k / (n + 1)) * 10, 0] }
    quads = Array.new(n * n) { |k| i = k % n; j = k / n; [at.(i, j), at.(i + 1, j), at.(i + 1, j + 1), at.(i, j + 1)] }
    o = node('repair_mesh', mesh: Mesh.new(pts, quads.reject.with_index { |_, k| k == 14 }))
    assert_equal 'Filled 1 hole', o[:report]
    refute o[:closed]
    assert_in_delta 3600, o[:mesh].area, 1e-6
    assert_equal 1, o[:open_edges].size
  end

  def test_solids_that_share_an_edge
    m = Mesh.join([box, box(100, 100)]).weld
    refute m.closed?
    o = repaired(m, 2_000_000, 'edge')
    assert_match(/Parted 2 solids/, o[:report])
  end

  def test_a_filling_does_not_run_through_the_shape
    # A box without its lid and a post that sticks out of it.
    post = box(45, 45, 20, 10, 10, 200)
    o = node('repair_mesh', mesh: Mesh.join([without(box, 1), post]), largest_hole: 500)
    refute o[:closed]
    assert_match(/could not be filled/, @warnings.join)
  end

  def test_what_cannot_be_repaired_is_said
    n = 12
    pts = Array.new(n) { |i| a = 2 * Math::PI * i / n; [-1, 1].map { |s| r = 100 + (20 * s * Math.cos(a / 2)); V3[r * Math.cos(a), r * Math.sin(a), 20 * s * Math.sin(a / 2)] } }.flatten(1)
    strip = Array.new(n) { |i| i == n - 1 ? [2 * i, (2 * i) + 1, 0, 1] : [2 * i, (2 * i) + 1, (2 * i) + 3, (2 * i) + 2] }
    o = node('repair_mesh', mesh: Mesh.new(pts, strip), largest_hole: 0)
    assert_match(/Moebius/, o[:report])
    # A wall inside a solid.
    m = Mesh.new(box.verts, box.faces + [[0, 1, 6, 7]])
    o = node('repair_mesh', mesh: m)
    refute o[:closed]
    assert_match(/2 edges are shared by more than two faces/, o[:report])
    refused(/no faces/) { node('repair_mesh', mesh: Mesh.new([], [])) }
    refused(/tolerance/) { node('repair_mesh', mesh: without(box, 0), tolerance: 1000) }
  end

  # Damages of all kinds together. What says closed has to be closed and of the right size.
  def test_random_damage
    rng = Random.new(11)
    shapes = [ball(100, [0, 0, 0], 16), box, Solids.prism(ell.points, [], V3[0, 0, 70]), Solids.revolve(rect(30, 40).transform(Xform.translate(V3[60, 0, 0]) * Xform.rotate(V3::O, V3::X, 90)), V3::O, V3::Z, 360, 20)]
    closed = 0
    40.times do |k|
      good = tri(shapes[k % 4]).transform(turned(rng, 500))
      gone = rng.rand(good.faces.size)
      faces = good.faces.reject.with_index { |_, i| i == gone }.map { |f| rng.rand < 0.2 ? f.reverse : f }
      faces += Array.new(3) { faces[rng.rand(faces.size)].rotate(rng.rand(3)) }
      o = node('repair_mesh', mesh: loose(Mesh.new(good.verts, faces.shuffle(random: rng))), largest_hole: 1000)
      next unless o[:closed]

      closed += 1
      assert_solid(o[:mesh], "damage #{k}", apart: false)
      assert_in_delta good.volume, o[:mesh].volume, good.volume * 1e-6, "damage #{k}"
    end
    assert_equal 40, closed
  end

  # ---- letters --------------------------------------------------------------------------------------

  # A font of our own, in memory: 1000 units, capitals 700 high.
  # glyphs: lists of contours of [x, y, on?], or a composite [:made, [number, dx, dy, scale], ...].
  def font_data(glyphs, codes, name: 'Test Sans', style: 'Regular', wide: 600, format: 4, pairs: {})
    shapes = glyphs.map do |g|
      next ''.b if g.empty?

      if g[0] == :made
        parts = g[1..]
        next [-1, 0, 0, 0, 0].pack('s>5') + parts.each_with_index.map { |(id, dx, dy, k), i| [0x0b | (i < parts.size - 1 ? 0x20 : 0), id, dx, dy, (k * 16_384).to_i].pack('n2s>3') }.join
      end
      all = g.flatten(1)
      xs, ys = [0, 1].map { |a| all.each_index.map { |i| all[i][a] - (i.zero? ? 0 : all[i - 1][a]) } }
      ends = g.map(&:size).each_with_object([]) { |n, l| l << (n + (l[-1] || -1)) }
      d = [g.size, *all.map(&:first).minmax.then { |a, b| [a, all.map { |p| p[1] }.min, b, all.map { |p| p[1] }.max] }].pack('s>5') +
          ends.pack('n*') + [0].pack('n') + all.map { |p| p[2] ? 1 : 0 }.pack('C*') + xs.pack('s>*') + ys.pack('s>*')
      d.bytesize.odd? ? "#{d}\0".b : d
    end
    places = shapes.each_with_object([0]) { |s, l| l << (l[-1] + s.bytesize) }
    rows = codes.sort
    cmap = if format == 12
             [12, 0, 16 + (rows.size * 12), 0, rows.size].pack('n2N3') + rows.map { |c, i| [c, c, i].pack('N3') }.join
           else
             segs = rows + [[0xffff, 0]]
             [4, 16 + (segs.size * 8), 0, segs.size * 2, 0, 0, 0].pack('n7') + segs.map(&:first).pack('n*') + [0].pack('n') + segs.map(&:first).pack('n*') +
               segs.map { |c, i| (i - c) & 0xffff }.pack('n*') + ([0] * segs.size).pack('n*')
           end
    texts = { 1 => name, 2 => style, 4 => "#{name} #{style}" }.map { |k, t| [k, t.encode('UTF-16BE').b] }
    at = 0
    rows2 = texts.map { |k, t| [3, 1, 0x409, k, t.bytesize, at].pack('n6').tap { at += t.bytesize } }.join
    tables = {
      'cmap' => [0, 1, 3, format == 12 ? 10 : 1, 12].pack('n4N') + cmap,
      'glyf' => shapes.join, 'head' => ([0] * 18).pack('C*') + [1000].pack('n') + ([0] * 30).pack('C*') + [1, 0].pack('n2'),
      'hhea' => ([0] * 34).pack('C*') + [glyphs.size].pack('n'), 'hmtx' => glyphs.map { [wide, 0].pack('n2') }.join,
      'loca' => places.pack('N*'), 'maxp' => [0x10000, glyphs.size].pack('Nn'), 'name' => [0, texts.size, 6 + (texts.size * 12)].pack('n3') + rows2 + texts.map(&:last).join
    }
    tables['kern'] = [0, 1, 0, 14 + (pairs.size * 6), 1, pairs.size, 0, 0, 0].pack('n9') + pairs.sort.map { |(a, b), v| [a, b, v].pack('n2s>') }.join if pairs.any?
    offset = 12 + (tables.size * 16)
    dir = tables.map { |t, d| [t, 0, offset, d.bytesize].pack('a4N3').tap { offset += d.bytesize } }.join
    [0x10000, tables.size, 0, 0, 0].pack('Nn4') + dir + tables.values.join
  end

  def square(a, b, clockwise: true) = [[a, a, true], [a, b, true], [b, b, true], [b, a, true]].then { |l| clockwise ? l : l.reverse }

  GLYPHS = lambda do |t|
    [t.square(0, 700).then { |s| [s] },                                       # 0: for characters it does not have
     [t.square(0, 700)],                                                      # 1 H: a full square
     [t.square(0, 700), t.square(200, 500, clockwise: false)],                # 2 O: with a hole
     [[[0, 350, true], [0, 700, false], [350, 700, true], [700, 700, false], [700, 350, true], [700, 0, false], [350, 0, true], [0, 0, false]]], # 3 o: round
     [:made, [1, 0, 0, 0.5], [2, 0, 800, 0.25]],                              # 4 i: made of two others
     [[[0, 0, true], [0, 700, true], [400, 700, true], [400, 0, true]], [[300, 0, true], [300, 300, true], [700, 300, true], [700, 0, true]]], # 5 L: two that overlap
     [[[0, 350, false], [0, 700, false], [700, 700, false], [700, 0, false], [0, 0, false]]], # 6 c: no point on the curve at all
     []]                                                                      # 7: space
  end
  CODES = { 'H' => 1, 'O' => 2, 'o' => 3, 'i' => 4, 'L' => 5, 'c' => 6, ' ' => 7 }.transform_keys(&:ord).freeze

  # Runs with only these files as the fonts of this computer.
  def with_fonts(files)
    Dir.mktmpdir do |dir|
      files.each { |n, d| File.binwrite(File.join(dir, n), d) }
      FontFile::Installed.folders = [dir]
      FontFile::Installed.forget
      yield dir
    end
  ensure
    FontFile::Installed.folders = nil
    FontFile::Installed.forget
  end

  def mesh_of(copy) = Mesh.join(FrameTools.bake(copy))

  def test_letters_have_the_right_volume
    with_fonts('a.ttf' => font_data(GLYPHS.(self), CODES)) do
      o = node('text_3d', text: 'HOoiLc', font: 'Test Sans', height: 70, thickness: 10, detail: 16)
      assert_equal 'Test Sans Regular', o[:used]
      assert_empty @warnings
      meshes = o[:letters].map { |l| mesh_of(l) }
      meshes.each_with_index { |m, i| assert_solid(m, "letter #{i}", apart: false) }
      # A bend with its handle in the corner of a square cuts a sixth of that square off.
      round = 4900 * (1 - (4 * (1 / 4.0) / 6))
      want = [4900, 4900 - 900, round, (4900 / 4.0) + ((4900 - 900) / 16.0), (40 * 70) + (30 * 30)]
      want.each_with_index { |a, i| assert_in_delta a * 10, meshes[i].volume, a * 0.02, "letter #{i}" }
      assert_equal [0, 60, 120, 180, 240, 300], o[:letters].map { |l| l.xform.o.x.round(6) }
      assert_in_delta 360, o[:width], 1e-6
      assert_equal 1 + 2 + 1 + 3 + 1 + 1, o[:outlines].size
      assert_in_delta 4900, o[:outlines][0].length**2 / 16, 1e-6
      assert_equal 2, meshes[1].holes.size
    end
  end

  def test_all_kinds_of_tables
    want = nil
    [4, 12].each do |format|
      codes = CODES.merge('ä'.ord => 2).merge(format == 12 ? { 0x1f600 => 3 } : {})
      with_fonts('a.ttf' => font_data(GLYPHS.(self), codes, format: format, pairs: { [1, 2] => -100 })) do
        o = node('text_3d', text: 'HOä', font: 'test sans', height: 70)
        assert_equal [0, 50, 110], o[:letters].map { |l| l.xform.o.x.round(6) }, 'H and O stand closer'
        assert_empty @warnings
        want ||= o[:letters].map { |l| l.shape[0].verts }
        assert_equal want, o[:letters].map { |l| l.shape[0].verts }
        next unless format == 12

        node('text_3d', text: "\u{1f600}", font: 'test sans')
        assert_empty @warnings
      end
    end
  end

  def test_equal_letters_are_one_shape
    o = node('text_3d', text: 'BOB', font: 'built-in')
    assert_same o[:letters][0].shape, o[:letters][2].shape
    refute_same o[:letters][0].shape, o[:letters][1].shape
    two = node('text_3d', text: %w[BO OB], font: 'built-in')[:letters]
    assert_same two[0][0].shape, two[1][1].shape
    refute_same o[:letters][0].shape, node('text_3d', text: 'B', font: 'built-in', height: 100)[:letters][0].shape
  end

  def test_built_in_letters_are_solids
    all = (Fabrication::Strokes::GLYPHS.keys - ["\0", ' ', '\\']).join
    [[200, 4], [12, 1], [3000, 9]].each do |height, detail|
      o = node('text_3d', text: all, font: 'built-in', height: height, detail: detail)
      assert_empty @warnings
      assert_equal all.size, o[:letters].size
      o[:letters].each_with_index { |l, i| assert_solid(mesh_of(l), "#{all[i]} #{height}", apart: false) }
      holes = ->(c) { o[:letters][all.index(c)].shape[0].holes.values.map(&:size).max || 0 }
      assert_equal [1, 2, 2, 0, 1], %w[O 8 B C e].map(&holes) if height == 200
      h = mesh_of(o[:letters][all.index('H')]).bounds
      assert_in_delta height, h[1].y - h[0].y, height * 0.001
    end
  end

  def test_a_font_that_is_not_there
    with_fonts('a.ttf' => font_data(GLYPHS.(self), CODES)) do
      o = node('text_3d', text: 'HOH', font: 'Nowhere')
      assert_equal 'built-in', o[:used]
      assert_match(/The font Nowhere is not on this computer/, @warnings.join)
      assert_equal 3, o[:letters].size
      node('text_3d', text: 'HOH', font: 'C:/Users/me/secret.ttf')
      refute_match(/secret|Users/, @warnings.join)
      node('text_3d', text: 'HOH', font: 'Test Sans', style: 'bold')
      assert_match(/no bold style/, @warnings.join)
      o = node('text_3d', text: 'HQ', font: 'Test Sans')
      assert_match(/no letter for: Q/, @warnings.join)
      assert_equal 2, o[:letters].size
    end
    with_fonts({}) { assert_equal 'built-in', node('text_3d')[:used] }
  end

  def test_the_right_style_is_found
    other = GLYPHS.(self).dup.tap { |l| l[1] = [square(0, 350)] }
    with_fonts('a.ttf' => font_data(GLYPHS.(self), CODES), 'b.ttf' => font_data(other, CODES, style: 'Bold'), 'c.ttf' => font_data(other, CODES, name: 'Test Sans Narrow')) do
      assert_equal 'Test Sans Regular', node('text_3d', text: 'H', font: 'Test Sans')[:used]
      assert_equal 'Test Sans Bold', node('text_3d', text: 'H', font: 'Test Sans', style: 'bold')[:used]
      assert_equal 'Test Sans Bold', node('text_3d', text: 'H', font: 'Test Sans Bold')[:used]
      assert_equal 'Test Sans Narrow Regular', node('text_3d', text: 'H', font: 'Test Sans Narrow')[:used]
    end
  end

  def test_damaged_fonts
    good = font_data(GLYPHS.(self), CODES, pairs: { [1, 2] => -100 })
    rng = Random.new(4)
    bad = { 'testempty.ttf' => '', 'testnoise.ttf' => rng.bytes(5000), 'testcut.ttf' => good[0, 300], 'testzero.ttf' => "\0" * 4000 }
    with_fonts(bad) do |dir|
      bad.each_key do |f|
        e = assert_raises(CricketError, f) { node('text_3d', text: 'H', font: File.basename(f, '.ttf')) }
        assert_match(/damaged/, e.message)
        refute_includes e.message, dir
        refute_includes e.message, '.ttf'
      end
    end
    # Single bytes that are wrong: a letter, a message, but nothing else, and never a long wait.
    slowest = 0
    300.times do |k|
      data = good.dup
      rng.rand(1..6).times { data.setbyte(rng.rand(data.bytesize), rng.rand(256)) }
      t = ms do
        font = FontFile.new(data)
        CODES.each_key { |c| o = Letters.solid(font, c.chr, 4, 70.0, 10.0) and o.each { |m| assert m.verts.all?(&:finite?) } }
        font.pair('H', 'O')
      rescue FontFile::Damaged, FontFile::Other, CricketError
        nil
      rescue StandardError => e
        flunk "damage #{k}: #{e.class} #{e.message} #{e.backtrace[0, 3]}"
      end
      slowest = [slowest, t].max
    end
    assert_operator slowest, :<, 3000
    # A letter that is made of itself.
    with_fonts('a.ttf' => font_data(GLYPHS.(self).dup.tap { |l| l[4] = [:made, [4, 0, 0, 1], [4, 0, 0, 1]] }, CODES)) do
      refused(/damaged at the letter i/) { node('text_3d', text: 'i', font: 'Test Sans') }
    end
  end

  def test_layout
    write = ->(**o) { node('text_3d', text: "HH\\nH", font: 'built-in', height: 100, **o) }
    reach = ->(o) { Mesh.join(o[:letters].map { |l| mesh_of(l) }).bounds }
    a = reach.(write.call)
    assert_in_delta 100, a[1].y, 0.1
    assert_in_delta(-160, a[0].y, 0.1)
    assert_in_delta(-320, reach.(write.call(line_gap: 2))[0].y, 0.1)
    assert_in_delta 0, reach.(write.call(level: 'top'))[1].y, 0.1
    assert_in_delta 0, reach.(write.call(level: 'bottom'))[0].y, 0.1
    m = reach.(write.call(level: 'middle'))
    assert_in_delta 0, m[0].y + m[1].y, 0.1
    w = write.call[:width]
    assert_in_delta w + 7, write.call(letter_gap: 7)[:width], 1e-9
    xs = ->(o) { o[:letters].map { |l| l.xform.o.x.round(6) } }
    assert_equal [-w, -w / 2, -w / 2].map { |v| v.round(6) }, xs.(write.call(align: 'right'))
    assert_equal [-w / 2, 0, -w / 4].map { |v| v.round(6) }, xs.(write.call(align: 'centred'))
    # On a wall: upright, readable from the front, thick towards the reader.
    b = reach.(write.call(plane: { 'origin' => [0, 0, 1000], 'normal' => [0, -1, 0] }, thickness: 15))
    assert_in_delta 1100, b[1].z, 0.1
    assert_in_delta(-15, b[0].y, 1e-6)
    assert_in_delta 0, b[1].y, 1e-6
    refused(/no text/) { node('text_3d', text: ' ') }
    refused(/at most 5000/) { node('text_3d', text: 'a' * 5001) }
  end

  def test_the_fonts_of_this_computer
    FontFile::Installed.forget
    font = %w[Arial Verdana Georgia].find { |n| FontFile::Installed.find(n, 'regular') } or skip 'none of these fonts is here'
    all = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789&%@é'
    o = node('text_3d', text: all, font: font)
    assert_equal font, o[:used]
    o[:letters].each_with_index { |l, i| assert_solid(mesh_of(l), "#{font} #{all[i]}", apart: false) }
    count = ->(c) { o[:letters][all.index(c)].shape[0].holes.values.map(&:size).max || 0 }
    assert_equal [1, 2, 2, 0], %w[O 8 B C].map(&count)
    b = mesh_of(o[:letters][7]).bounds
    assert_in_delta 200, b[1].y - b[0].y, 0.5
    t = ms { node('text_3d', text: 'The quick brown fox ' * 50, font: font) }
    puts "1000 letters: #{t.round} ms"
    assert_operator t, :<, 5000
  end
end
