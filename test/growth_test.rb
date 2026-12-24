# frozen_string_literal: true

require 'json'
require_relative 'solid_helper'

class GrowthTest < Minitest::Test
  include SolidHelper
  A = Cricket::Assembly
  PHI = (1 + Math.sqrt(5)) / 2
  R2 = Math.sqrt(2)
  R3 = Math.sqrt(3)
  R5 = Math.sqrt(5)
  # Corners, edges, and the volume for edges of length 1.
  REGULAR = {
    'tetrahedron' => [4, 6, R2 / 12], 'cube' => [8, 12, 1], 'octahedron' => [6, 12, R2 / 3],
    'dodecahedron' => [20, 30, (15 + (7 * R5)) / 4], 'icosahedron' => [12, 30, 5 * (3 + R5) / 12],
    'truncated tetrahedron' => [12, 18, 23 * R2 / 12], 'cuboctahedron' => [12, 24, 5 * R2 / 3], 'truncated cube' => [24, 36, 7 + (14 * R2 / 3)],
    'truncated octahedron' => [24, 36, 8 * R2], 'rhombicuboctahedron' => [24, 48, 4 + (10 * R2 / 3)], 'truncated cuboctahedron' => [48, 72, 22 + (14 * R2)],
    'snub cube' => [24, 60, 7.889477399975], 'icosidodecahedron' => [30, 60, (45 + (17 * R5)) / 6],
    'truncated dodecahedron' => [60, 90, 5 * (99 + (47 * R5)) / 12], 'truncated icosahedron' => [60, 90, (125 + (43 * R5)) / 4],
    'rhombicosidodecahedron' => [60, 120, 20 + (29 * R5 / 3)], 'truncated icosidodecahedron' => [120, 180, 95 + (50 * R5)],
    'snub dodecahedron' => [60, 150, 37.616649962733]
  }.freeze

  def edge_lengths(m) = m.edges.map { |a, b| m.verts[a].distance(m.verts[b]) }
  def euler(m) = m.verts.size - m.edges.size + m.faces.size
  def assert_flat(m, tol = 0.005) = m.faces.each { |f| assert Cricket::Poly.flat?(m.points_of(f), tol), 'a face is bent' }

  # ---- polyhedra ----------------------------------------------------------------------------

  def test_regular_solids
    assert_equal REGULAR.keys, Cricket::Polyhedra::KINDS.keys
    REGULAR.each do |name, (v, e, volume)|
      o = node('polyhedron', shape: name, size: 200, size_by: 'edge')
      m = assert_solid(o[:mesh], name)
      assert_equal [v, e, e - v + 2], [m.verts.size, m.edges.size, m.faces.size], name
      edge_lengths(m).each { |l| assert_in_delta 200, l, 1e-6, name }
      assert_in_delta volume * 200**3, m.volume, volume * 200**3 * 1e-9, name
      assert_flat(m, 1e-6)
      # Every face is regular: it has the area of a regular one.
      m.faces.each_index { |f| n = m.faces[f].size; assert_in_delta n * 200**2 / (4 * Math.tan(Math::PI / n)), m.face_area(f), 1e-3, name }
      assert_equal m.faces.map(&:size), o[:sides]
      far = m.verts.map { |p| p.distance(m.centroid) }
      assert_in_delta far.min, far.max, 1e-6, name
      assert_in_delta o[:radius], far.max, 1e-6
      assert_in_delta 0, m.bounds[0].z, 1e-9
      assert_equal name, o[:name]
    end
  end

  def test_partners
    REGULAR.each do |name, (v, e, _)|
      o = node('polyhedron', shape: name, partner: true, stand: false, size: 700)
      m = assert_solid(o[:mesh], o[:name])
      assert_equal [e - v + 2, e, v], [m.verts.size, m.edges.size, m.faces.size], o[:name]
      assert_flat(m, 1e-6)
      # All faces are equal, and one ball touches every edge.
      areas = m.faces.each_index.map { |f| m.face_area(f) }
      assert_in_delta areas.min, areas.max, 1e-4, o[:name]
      far = m.edges.map { |a, b| p = m.verts[a]; d = (m.verts[b] - p).normalize; (p - (d * p.dot(d))).length }
      assert_in_delta far.min, far.max, 1e-6, o[:name]
      assert_in_delta 700, m.verts.map(&:length).max, 1e-6
    end
    assert_in_delta 16 * R3 / 9, node('polyhedron', shape: 'cuboctahedron', partner: true, size: 100, size_by: 'edge')[:mesh].volume / 1e6, 1e-9
    assert_equal 'rhombic dodecahedron', node('polyhedron', shape: 'cuboctahedron', partner: true)[:name]
  end

  def test_prisms
    (3..12).each do |n|
      area = n / (4 * Math.tan(Math::PI / n))
      m = assert_solid(node('polyhedron', shape: 'prism', sides: n, size: 100, size_by: 'edge')[:mesh])
      assert_in_delta area * 1e6, m.volume, 1e-2
      m = assert_solid(node('polyhedron', shape: 'antiprism', sides: n, size: 100, size_by: 'edge')[:mesh])
      edge_lengths(m).each { |l| assert_in_delta 100, l, 1e-6 }
      c = Math.cos(Math::PI / (2 * n))
      exact = n * Math.sqrt((4 * c * c) - 1) * Math.sin(3 * Math::PI / (2 * n)) / (12 * Math.sin(Math::PI / n)**2)
      assert_in_delta exact * 1e6, m.volume, 1e-2
      %w[prism antiprism].each do |s|
        d = assert_solid(node('polyhedron', shape: s, sides: n, partner: true)[:mesh])
        assert_equal [2 * n, s == 'prism' ? 3 : 4], [d.faces.size, d.faces.map(&:size).uniq.first]
        assert_flat(d, 1e-6)
      end
    end
    tilted = node('polyhedron', shape: 'cube', size: 100, size_by: 'edge', plane: { 'origin' => [10, 20, 30], 'normal' => [1, 1, 0] })[:mesh]
    assert_in_delta 1e6, tilted.volume, 1e-3
    assert_in_delta 0, tilted.verts.map { |p| (p - V3[10, 20, 30]).dot(V3[1, 1, 0]) }.min, 1e-6
  end

  # From one solid to the next, against the solids made in the other way.
  def test_operations_make_known_solids
    same = lambda do |from, operation, to|
      m = assert_solid(node('reshape_solid', mesh: node('polyhedron', shape: from)[:mesh], operation: operation)[:mesh], "#{operation} #{from}")
      l = edge_lengths(m)
      assert_in_delta l.min, l.max, 1e-6, "#{operation} #{from}"
      v, e, volume = REGULAR.fetch(to)
      assert_equal [v, e], [m.verts.size, m.edges.size], "#{operation} #{from}"
      assert_in_delta volume, m.volume / (l.max**3), volume * 1e-8, "#{operation} #{from}"
    end
    same.('cube', 'dual', 'octahedron')
    same.('dodecahedron', 'dual', 'icosahedron')
    same.('cube', 'ambo', 'cuboctahedron')
    same.('icosahedron', 'ambo', 'icosidodecahedron')
    { 'tetrahedron' => 'truncated tetrahedron', 'cube' => 'truncated cube', 'octahedron' => 'truncated octahedron',
      'dodecahedron' => 'truncated dodecahedron', 'icosahedron' => 'truncated icosahedron' }.each { |a, b| same.(a, 'truncate', b) }
    same.('cube', 'expand', 'rhombicuboctahedron')
    same.('icosahedron', 'expand', 'rhombicosidodecahedron')
    same.('cube', 'snub', 'snub cube')
    same.('octahedron', 'snub', 'snub cube')
    same.('dodecahedron', 'snub', 'snub dodecahedron')
    rhombic = node('reshape_solid', mesh: node('polyhedron', shape: 'cuboctahedron')[:mesh], operation: 'dual')[:mesh]
    assert_in_delta 16 * R3 / 9, rhombic.volume / (edge_lengths(rhombic).max**3), 1e-9
  end

  def test_operations_on_any_solid
    hollow = node('perforate', boundary: rect, holes: [circle(100, 12, [300, 300, 0])], thickness: 100)[:mesh]
    shapes = { box: node('box', width: 300, depth: 200, height: 400), torus: node('torus', segments: 14, sides: 7), ell: node('extrude', curve: ell),
               star: node('extrude', curve: star, height: 60), ball: node('geodesic_sphere', detail: 2), hollow: hollow }
    shapes.each do |name, m|
      Cricket::Polyhedra::Conway::OPERATIONS.each do |op|
        r = node('reshape_solid', mesh: m, operation: op)[:mesh]
        assert_solid(r, "#{op} #{name}")
        assert_equal %i[torus hollow].include?(name) ? 0 : 2, euler(r), "#{op} #{name}"
      end
    end
    box = shapes[:box]
    assert_in_delta box.volume * 5 / 6, node('reshape_solid', mesh: box, operation: 'ambo')[:mesh].volume, 1
    # A truncated box loses a tetrahedron at each corner.
    assert_in_delta box.volume * (1 - (8 * 0.2**3 / 6)), node('reshape_solid', mesh: box, operation: 'truncate', amount: 0.2)[:mesh].volume, 1
    tips = node('reshape_solid', mesh: node('box', width: 100, depth: 100, height: 100), operation: 'kis', amount: 0.3)[:mesh]
    assert_in_delta 1e6 * (1 + (6 * 0.3 / 3)), tips.volume, 1
    pits = node('reshape_solid', mesh: node('box', width: 100, depth: 100, height: 100), operation: 'kis', amount: -5)[:mesh]
    assert_solid pits
    refute_empty @warnings
    assert_raises(Cricket::CricketError) { node('reshape_solid', mesh: node('surface_to_mesh', surface: wavy)) }
    assert_raises(Cricket::CricketError) { node('reshape_solid', mesh: shapes[:ball], times: 6) }
    assert_equal box.verts, node('reshape_solid', mesh: box, times: 0)[:mesh].verts
  end

  def test_round
    m = node('polyhedron', shape: 'cuboctahedron', size: 400)[:mesh]
    [[m, 'expand', 1], [node('box', width: 300, depth: 200, height: 400), 'truncate', 1], [node('polyhedron', shape: 'dodecahedron')[:mesh], 'kis', 1]].each do |mesh, op, n|
      r = assert_solid(node('reshape_solid', mesh: mesh, operation: op, times: n, round: true)[:mesh])
      c = r.edges.sum(V3::O) { |a, b| p = r.verts[a]; d = (r.verts[b] - p).normalize; p - (d * p.dot(d)) } / r.edges.size
      # The foot of every edge, seen from the middle, is equally far away.
      feet = lambda { |o| r.edges.map { |a, b| p = r.verts[a] - o; d = (r.verts[b] - r.verts[a]).normalize; (p - (d * p.dot(d))).length } }
      middle = r.centroid
      best = [c, middle].min_by { |o| feet.(o).minmax.reduce(:-).abs }
      assert_in_delta feet.(best).min, feet.(best).max, 0.02, op
      assert_flat r
    end
    assert_raises(Cricket::CricketError) { node('reshape_solid', mesh: node('torus', segments: 8, sides: 5), round: true) }
  end

  # ---- collisions -----------------------------------------------------------------------------

  def bricks
    @bricks ||= { box: node('box', width: 100, depth: 60, height: 400), hex: node('extrude', curve: circle(100, 6), height: 30), ell: node('extrude', curve: ell, height: 60),
                  cone: node('cone', radius: 90, height: 200, sides: 7) }
  end

  def piece(mesh, planes = [], faces: 'every face', kinds: [], name: 'P') = A.part(name, [mesh], planes, faces, kinds, nil)[0]

  def test_collisions_against_other_ways
    rng = Cricket::Rng.new(5)
    parts = bricks.transform_values { |m| piece(m) }
    whole = bricks.transform_values { |m| A::Solid.new(m) }
    hits = 0
    parts.keys.repeated_combination(2) do |a, b|
      40.times do
        m = A.place(Cricket::Frame.new(V3[*Array.new(3) { rng.between(-170, 170) }], rng.direction, rng.direction))
        r = A.collide?(parts[a], A::HOME, parts[b], m, 1.0)
        assert_equal r, A.collide?(parts[b], m, parts[a], A::HOME, 1.0) if A.collide?(parts[a], A::HOME, parts[b], m, 2.5) == A.collide?(parts[a], A::HOME, parts[b], m, 0.4)
        # Edges against faces, on the uncut shapes. A band round the limit is left open.
        assert r, "#{a} #{b} missed" if A.cross?(whole[a], whole[b], A.undo(m), 3.0)
        refute r, "#{a} #{b} imagined" unless A.cross?(whole[a], whole[b], A.undo(m), 0.2)
        # A point well inside both.
        inverse = A.undo(m)
        found = 60.times.any? do
          x = whole[a].bounds
          q = Array.new(3) { |k| rng.between(x[k], x[k + 3]) }
          whole[a].deep?(*q, 2.0) && whole[b].deep?(*A.carry(inverse, q), 2.0)
        end
        assert r, "#{a} #{b}: a shared point but no collision" if found
        hits += 1 if r
      end
    end
    assert_operator hits, :>, 40
  end

  def test_touching_is_not_colliding
    p = piece(bricks[:box])
    at = ->(x, y, z) { A.place(Cricket::Frame.new(V3[x, y, z])) }
    refute A.collide?(p, A::HOME, p, at.(100, 0, 0), 1.0)
    refute A.collide?(p, A::HOME, p, at.(99.5, 20, 10), 1.0)
    assert A.collide?(p, A::HOME, p, at.(98, 20, 10), 1.0)
    assert A.collide?(p, A::HOME, p, at.(0, 0, 0), 1.0)
    e = piece(bricks[:ell])
    refute A.collide?(e, A::HOME, e, A.place(Cricket::Frame.new(V3[300, 300, 0], V3[-1, 0, 0], V3[0, -1, 0])), 1.0)
    assert A.collide?(e, A::HOME, e, A.place(Cricket::Frame.new(V3[290, 290, 0], V3[-1, 0, 0], V3[0, -1, 0])), 1.0)
  end

  # ---- assembling --------------------------------------------------------------------------------

  def baked(copies) = copies.map { |c| Cricket::FrameTools.bake(c).first }

  def assert_apart(copies)
    solids = baked(copies).map { |m| A::Solid.new(m) }
    solids.combination(2) { |a, b| refute(A.meet?(a.bounds, b.bounds) && A.cross?(a, b, A::HOME, 1.3), 'two parts overlap') }
  end

  def test_assembly_is_sound
    { box: [0, 90], hex: [0, 60, 120], ell: [0, 90, 180, 270], cone: [0, 40] }.each do |k, turns|
      part = node('assembly_part', geometry: bricks[k])
      %w[random compact].each do |grow|
        o = node('assemble', parts: [part[:part]], count: 60, turns: turns, grow: grow, seed: 4)
        assert_equal 60, o[:copies].size
        assert_apart o[:copies]
        assert_equal 1, o[:copies].map { |c| c.shape.object_id }.uniq.size, 'one shape for all copies'
        assert_equal(-1, o[:parents][0])
        o[:parents].each_with_index do |q, i|
          next if q.negative?

          assert_operator q, :<, i
          assert_equal o[:steps][q] + 1, o[:steps][i]
          mine, others = [i, q].map { |n| part[:planes].map { |f| f.transform(o[:copies][n].xform) } }
          met = mine.product(others).find { |a, b| a.origin.near?(b.origin, 1e-5) && a.z.dot(b.z) < -0.99999 }
          assert met, "part #{i} does not meet part #{q}"
          turn = Cricket::FrameTools.signed_angle(met[1].y, met[0].y, met[1].z) % 360
          assert(turns.any? { |t| ((turn - t + 180) % 360 - 180).abs < 1e-3 }, "turned by #{turn}")
        end
        assert_equal 59, o[:links].size
        o[:copies].zip(o[:planes]).each { |c, f| assert c.xform.o.near?(f.origin) }
      end
    end
  end

  def test_same_seed_same_result
    part = node('assembly_part', geometry: bricks[:hex])[:part]
    where = ->(seed) { node('assemble', parts: [part], count: 80, turns: [0, 60], seed: seed)[:planes].map { |f| [f.origin.to_a, f.x.to_a] } }
    assert_equal where.(3), where.(3)
    refute_equal where.(3), where.(4)
  end

  def test_cubes_fill_a_ball
    part = node('assembly_part', geometry: node('box', width: 100, depth: 100, height: 100))[:part]
    o = node('assemble', parts: [part], count: 200, grow: 'compact', wander: 0)
    cells = baked(o[:copies]).map { |m| m.center.to_a.map { |v| (v / 50).round } }
    assert_equal 200, cells.uniq.size
    # The 200th cube of a ball lies at 3.6 cubes from the middle, or a little more.
    assert_operator baked(o[:copies]).map { |m| m.center.distance(V3[0, 0, 50]) }.max, :<, 470
    # Every free plane really is free.
    taken = cells.to_h { |c| [c, true] }
    o[:free].each { |f| refute taken.key?((f.origin + (f.z * 50)).to_a.map { |v| (v / 50).round }) }
    surface = cells.sum { |x, y, z| [[2, 0, 0], [-2, 0, 0], [0, 2, 0], [0, -2, 0], [0, 0, 2], [0, 0, -2]].count { |a, b, c| !taken.key?([x + a, y + b, z + c]) } }
    assert_equal surface, o[:free].size
  end

  def test_rules_and_shares
    bar = node('assembly_part', geometry: node('box', width: 600, depth: 60, height: 60), faces: 'ends', kinds: ['A'], name: 'bar')
    assert_equal [2, %w[A A]], [bar[:planes].size, bar[:kinds]]
    hub = node('assembly_part', geometry: node('box', width: 60, depth: 60, height: 60), kinds: ['B'], name: 'hub')
    parts = [bar[:part], hub[:part]]
    o = node('assemble', parts: parts, count: 150, rules: 'A_B, B_A', turns: [0, 90], seed: 2)
    o[:parents].each_with_index { |q, i| refute_equal o[:which][q], o[:which][i], 'a bar joined to a bar' if q >= 0 }
    p = node('assemble', parts: parts, count: 30, rules: 'bar.A_bar.A')
    assert_equal [0], p[:which].uniq
    ends = Cricket::FrameTools.bounds(baked(p[:copies]).flat_map(&:verts))
    assert_in_delta 18_000, (ends[1] - ends[0]).to_a.max, 1e-3 # one straight line
    many = node('assemble', parts: parts, count: 400, shares: [1, 4], seed: 5)[:which]
    assert_operator many.count(1), :>, many.count(0)
    assert_raises(Cricket::CricketError) { node('assemble', parts: parts, rules: 'A_C') }
    assert_raises(Cricket::CricketError) { node('assemble', parts: parts, rules: 'A') }
    assert_raises(Cricket::CricketError) { node('assemble', parts: [3]) }
  end

  def test_boundary_and_obstacles
    part = node('assembly_part', geometry: bricks[:ell])[:part]
    ball = node('sphere', centre: [0, 0, 0], radius: 700, sides: 24)
    post = node('cylinder', plane: [350, 0, -800], radius: 80, height: 1600, sides: 12)
    o = node('assemble', parts: [part], count: 80, turns: [0, 90], boundary: ball, obstacles: [post], seed: 3)
    walls = [ball, post].map { |m| A::Solid.new(m) }
    baked(o[:copies]).each do |m|
      m.verts.each { |p| assert walls[0].deep?(p.x, p.y, p.z, -1.5), 'outside the boundary' }
      refute A.cross?(A::Solid.new(m), walls[1], A::HOME, 1.3), 'runs into the obstacle'
    end
    full = node('assemble', parts: [node('assembly_part', geometry: node('box', width: 100, depth: 100, height: 100))[:part]], count: 500,
                            boundary: node('box', width: 300, depth: 300, height: 300))
    assert_equal 27, full[:copies].size
    refute_empty @warnings
    assert_raises(Cricket::CricketError) { node('assemble', parts: [part], boundary: node('box', width: 50, depth: 50, height: 50)) }
    assert_raises(Cricket::CricketError) { node('assemble', parts: [part], boundary: node('surface_to_mesh', surface: wavy)) }
  end

  def test_growing_towards_something
    part = node('assembly_part', geometry: node('box', width: 300, depth: 60, height: 60))[:part]
    middles = ->(**o) { baked(node('assemble', parts: [part], count: 150, turns: [0, 90], **o)[:copies]).map(&:center) }
    assert_operator middles.(grow: 'direction', direction: [1, 0, 0]).map(&:x).max, :>, 5000
    path = helix(1500, 2000, 1)
    near = middles.(grow: 'guide', guide: [path], start: [{ 'origin' => [1500, 0, 0] }]).map { |p| path.closest(p)[2] }
    assert_operator near.sum / near.size, :<, 250
    assert_operator middles.(grow: 'compact').map(&:length).max, :<, middles.(grow: 'random').map(&:length).max
    assert_raises(Cricket::CricketError) { middles.(grow: 'guide') }
  end

  def test_planes_on_faces
    hex = bricks[:hex]
    assert_equal [8, 6, 2], ['every face', 'rim', 'broad sides'].map { |f| node('assembly_part', geometry: hex, faces: f)[:planes].size }
    node('assembly_part', geometry: hex)[:planes].each { |f| refute A::Solid.new(hex).deep?(*(f.origin + (f.z * 0.01)).to_a, 0) }
    # Upright faces keep their y up.
    node('assembly_part', geometry: hex, faces: 'rim')[:planes].each { |f| assert_in_delta 1, f.y.z, 1e-9 }
    inward = node('assembly_part', geometry: hex, planes: [{ 'origin' => [0, 0, 15], 'normal' => [0, 0, 1] }])[:part]
    assert_equal 1, node('assemble', parts: [inward], count: 9)[:copies].size
    assert_match(/outwards/, @warnings.join)
    # A sheet and a bundle of lines still work, by the box around them.
    sheet = node('assembly_part', geometry: rect(200, 100), planes: [{ 'origin' => [200, 50, 0], 'normal' => [1, 0, 0] }, { 'origin' => [0, 50, 0], 'normal' => [-1, 0, 0] }])
    refute_empty @warnings
    assert_equal 5, node('assemble', parts: [sheet[:part]], count: 5)[:copies].size
    assert_raises(Cricket::CricketError) { node('assembly_part', geometry: node('sphere', sides: 40)) }
  end

  # Parts go through wires, lists, the report and the memory of the evaluator like anything else.
  def test_parts_in_a_recipe
    nodes = [{ id: 'bar', type: 'box', inputs: { width: 400, depth: 60, height: 60 } }, { id: 'hub', type: 'box', inputs: { width: 60, depth: 60, height: 60 } },
             { id: 'a', type: 'assembly_part', inputs: { geometry: '@bar', kinds: ['A'], faces: 'ends', name: 'bar' } },
             { id: 'b', type: 'assembly_part', inputs: { geometry: '@hub', kinds: ['B'], name: 'hub' } },
             { id: 'grow', type: 'assemble', inputs: { parts: ['@a', '@b'], count: 40, rules: 'A_B, B_A' } },
             { id: 'out', type: 'output', inputs: { geometry: '@grow.copies', name: 'Frame' } }]
    evaluator = Cricket::Evaluator.new
    first = evaluator.run(Cricket::Graph.load(JSON.parse(JSON.generate(nodes: nodes))))
    assert_empty first.errors
    nodes[4][:inputs][:count] = 60
    graph = Cricket::Graph.load(JSON.parse(JSON.generate(nodes: nodes)))
    second = evaluator.run(graph)
    assert_empty second.errors
    assert_equal 2, second.computed, 'only the growing and the output are worked out again'
    assert_match(/bar, 2 connections/, Cricket::Report.build(graph, second)[:nodes].to_s)
    assert_equal 60, second.parts.sum { |p| [p.geometry].flatten.size }
  end

  def test_a_thousand_parts
    part = node('assembly_part', geometry: node('box', width: 600, depth: 90, height: 45))[:part]
    o = nil
    assert_operator ms { o = node('assemble', parts: [part], count: 1000, turns: [0, 90]) }, :<, 6000
    assert_equal 1000, o[:copies].size
  end

  # ---- flock --------------------------------------------------------------------------------------------

  def test_flock_keeps_its_rules
    o = node('flock', count: 40, steps: 80, step: 30, turn: 12, seed: 3)
    assert_equal [40, 81], [o[:trails].size, o[:trails][0].points.size]
    o[:trails].each { |t| t.points.each { |p| assert p.x.abs <= 2000 && p.y.abs <= 2000 && p.z.between?(0, 2500) } }
    free = node('flock', starts: Array.new(20) { |i| V3[i * 60, 0, 0] }, steps: 80, step: 30, turn: 12)
    free[:trails].each_with_index do |t, i|
      assert_equal V3[i * 60, 0, 0], t.points[0]
      ways = t.points.each_cons(2).map { |a, b| assert_in_delta 30, a.distance(b), 1e-6; (b - a).normalize }
      ways.each_cons(2) { |a, b| assert_operator a.dot(b), :>=, Math.cos(12.001 * Math::PI / 180) }
    end
    assert_equal free[:trails].map { |t| t.points.last }, node('flock', starts: Array.new(20) { |i| V3[i * 60, 0, 0] }, steps: 80, step: 30, turn: 12)[:trails].map { |t| t.points.last }
    free[:ends].each_with_index { |f, i| assert f.origin.near?(free[:trails][i].points.last) && f.z.near?(free[:directions][i]) }
    assert_raises(Cricket::CricketError) { node('flock', count: 5000, steps: 5000) }
  end

  def test_flock_habits_do_something
    order = ->(**o) { d = node('flock', count: 60, steps: 60, wander: 0, seed: 2, **o)[:directions]; d.sum(V3::O).length / d.size }
    assert_operator order.(alignment: 4), :>, order.(alignment: 0, cohesion: 0) + 0.2
    gap = lambda do |**o|
      e = node('flock', count: 60, steps: 60, wander: 0, box: [node('box', width: 900, depth: 900, height: 900)], **o)[:trails].map { |t| t.points.last }
      e.sum { |p| e.map { |q| q.equal?(p) ? 1e9 : q.distance(p) }.min } / e.size
    end
    assert_operator gap.(separation: 3), :>, gap.(separation: 0)
    far = ->(k) { node('flock', starts: Array.new(12) { |i| V3[i * 300, 2000, 0] }, steps: 80, attractors: [V3::O], attraction: k, wander: 0)[:trails].sum { |t| t.points.last.length } / 12 }
    assert_operator far.(4), :<, 900
    assert_operator far.(-4), :>, 3000
  end

  def test_flock_on_a_surface
    # Alone on a cube without wind, one goes straight round it and is back after four sides.
    cube = node('box', width: 1000, depth: 1000, height: 1000)
    t = node('flock', starts: [[0, 100, 1000]], direction: [[1, 0, 0]], steps: 80, step: 50, wander: 0, surface: cube)[:trails][0]
    assert t.points[80].near?(t.points[0], 1e-6), t.points[80].inspect
    assert_equal 4, t.points.map { |p| [p.x.round(3), p.z.round(3)] }.select { |x, z| x.abs == 500 && (z - 500).abs < 1 || (z == 0 || z == 1000) && x.abs < 1 }.uniq.size
    ball = node('geodesic_sphere', radius: 1000, detail: 8)
    node('flock', count: 40, steps: 60, surface: ball)[:trails].each { |c| c.points.each { |p| assert p.length.between?(985, 1000.001) } }
    # At an open edge they turn back.
    flat = Cricket::Surface.new([[V3[0, 0, 0], V3[1000, 0, 0]], [V3[0, 1000, 0], V3[1000, 1000, 0]]], smooth: false)
    node('flock', count: 30, steps: 100, surface: flat)[:trails].each do |c|
      c.points.each { |p| assert p.x.between?(-1e-6, 1000 + 1e-6) && p.y.between?(-1e-6, 1000 + 1e-6) && p.z.abs < 1e-9 }
    end
  end

  def test_flock_is_quick
    assert_operator ms { node('flock', count: 200, steps: 200) }, :<, 7000
  end
end
