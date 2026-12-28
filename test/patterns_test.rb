# frozen_string_literal: true

require_relative 'solid_helper'

class PatternsTest < Minitest::Test
  include SolidHelper

  def scatter(n, w = 1000, h = 600, seed = 1)
    r = Random.new(seed)
    Array.new(n) { V3[r.rand * w, r.rand * h, 0] }
  end

  # Every node of mine, run through a real recipe with its defaults and the least it needs.
  # The value says what the outputs must be: names of ports that hold closed solids.
  def sweep_cases
    pts = scatter(20)
    s = wavy
    flat = [line([0, 0, 0], [100, 0, 0]), line([0, 100, 0], [100, 100, 0])]
    {
      'build_mesh' => [{ vertices: [Cricket::V3[0, 0], Cricket::V3[100, 0], Cricket::V3[0, 100]], faces: [[0, 1, 2]] }],
      'mesh_topology' => [{ mesh: node('box') }],
      'shell_solid' => [{ mesh: node('box'), openings: [1], thickness: 5 }, :mesh],
      'material_library' => [{ name: 'Birch', names: ['Birch'], width: [2000], height: [1000], thickness: [20], density: [700], price: [100] }],
      'hardware_schedule' => [{ codes: %w[A A B] }],
      'module_solver' => [{}], 'stock_panels' => [{}],
      'edge_banding' => [{ outline: rect, indices: [0, 1] }],
      'follow_me' => [{ profile: [rect], path: line([0, 0, 0], [0, 0, 900]) }, :mesh], 'bent_tube' => [{ curve: Cricket::Curve.new([[0, 0, 0], [500, 0, 0], [500, 400, 0]].map { |q| Cricket::V3[*q] }) }, :tube],
      'tube_joints' => [{ lines: [line([0, 0, 0], [900, 0, 0]), line([400, 0, 0], [500, 0, 700])] }, :tubes], 'mould' => [{ shape: node('box') }, :lower, :upper],
      'hot_wire' => [{ left: rect, right: Cricket::Curve.new(rect.points.map { |q| q + Cricket::V3[0, 0, 300] }, closed: true) }, :shape], 'fabric_pattern' => [{ pieces: [rect] }],
      'assembly_steps' => [{ parts: [node('box'), node('box')], step: 2 }], 'drill_jig' => [{ part: node('box'), plane: Cricket::Frame.new(node('box').bounds[1].then { |q| Cricket::V3[0, 0, q.z] }), holes: [node('box').bounds[0] + Cricket::V3[20, 20, 0]] }, :jig],
      'sheet_metal' => [{ faces: [Cricket::Mesh.new([[0, 0, 0], [200, 0, 0], [200, 100, 0], [0, 100, 0], [0, 0, 50], [200, 0, 50]].map { |q| Cricket::V3[*q] }, [[0, 1, 2, 3], [1, 0, 4, 5]])] }],
      'parts_list' => [{ parts: [node('box')] }], 'cut_list' => [{ lengths: [1200, 800], counts: [3, 2] }], 'fastener' => [{}],
      'flat_face' => [{ curves: [rect, circle(50, 24, [200, 200, 0])] }],
      'settle' => [{ shapes: [node('box')], count: 4 }], 'how_made' => [{ parts: [node('box')] }], 'part_drawings' => [{ parts: [node('box')] }],
      'drawing_set' => [{}], 'dimension' => [{ from: [[0, 0, 0]], to: [[100, 0, 0]] }], 'export' => [{ made: [node('how_made', parts: [node('box')])[:made]] }],
      'picture' => [{}], 'picture_at' => [{ picture: node('picture')[:picture], points: [[0, 0, 0], [50, 50, 0]] }],
      'picture_relief' => [{ picture: node('picture')[:picture], detail: 20 }, :mesh], 'trace_picture' => [{ picture: node('picture')[:picture] }, :plates],
      'finger_box' => [{ across: 2, along: 1, lid: 'full' }, :plates], 'cut_file' => [{ cut: [circle] }], 'round_edges' => [{ mesh: node('box') }, :mesh],
      'surface_from_points' => [{ points: s.rows }], 'loft_surface' => [{ curves: [circle, circle(50, 20, [0, 0, 100])] }],
      'surface_from_function' => [{ formula: 'a * sin(u * 360)' }], 'edge_surface' => [{ curves: flat }], 'offset_surface' => [{ surface: s }],
      'evaluate_surface' => [{ surface: s }], 'divide_surface' => [{ surface: s }], 'iso_curves' => [{ surface: s }], 'surface_to_mesh' => [{ surface: s }],
      'panels' => [{ surface: s }], 'frame_panels' => [{ panel: rect }, :frames, :glass], 'contour' => [{ geometry: s }],
      'ribs' => [{ geometry: s }, :plates], 'waffle' => [{ geometry: s }, :plates_x, :plates_y],
      'box' => [{}, :mesh], 'box_between' => [{}, :mesh], 'cylinder' => [{}, :mesh], 'cone' => [{}, :mesh], 'sphere' => [{}, :mesh],
      'geodesic_sphere' => [{}, :mesh], 'torus' => [{}, :mesh], 'extrude' => [{ curve: star }, :mesh], 'slab' => [{ curve: ell }, :mesh],
      'revolve' => [{ profile: line([50, 0, 0], [80, 0, 100]) }, :mesh], 'loft' => [{ curves: [circle, circle(50, 20, [0, 0, 100])] }, :mesh],
      'pipe' => [{ curve: helix }, :mesh], 'sweep' => [{ profile: ell(10), path: helix }, :mesh], 'beam' => [{}, :mesh],
      'beam_on_curve' => [{ curve: helix }, :mesh], 'strut_network' => [{ lines: [line([0, 0, 0], [9, 9, 99])] }, :mesh],
      'thicken' => [{ geometry: s }, :mesh], 'hull' => [{ points: s.rows.flatten }, :mesh], 'metaballs' => [{ points: pts }, :mesh],
      'isosurface' => [{}, :mesh], 'infill' => [{}, :mesh], 'join_meshes' => [{ meshes: [node('box')] }, :mesh],
      'mesh_info' => [{ mesh: node('box') }], 'mesh_faces' => [{ mesh: node('box') }], 'mesh_edges' => [{ mesh: node('box') }],
      'bounding_box' => [{ geometry: node('box') }, :box],
      'voronoi' => [{ points: pts, boundary: rect }], 'voronoi_relax' => [{ points: pts, boundary: rect }], 'offset_cells' => [{ cell: rect }],
      'perforate' => [{ boundary: rect, holes: [circle(50, 24, [200, 200, 0])] }, :mesh], 'delaunay' => [{ points: pts }], 'hex_grid' => [{}],
      'brick_pattern' => [{}], 'truchet' => [{}], 'recursive_subdivision' => [{ boundary: rect }], 'substrate' => [{ boundary: rect }],
      'diagrid' => [{ surface: s }], 'space_frame' => [{ surface: s }], 'weave_surface' => [{ surface: s }, :strips_u, :strips_v],
      'subdivide' => [{ mesh: node('box') }, :mesh], 'smooth_mesh' => [{ mesh: node('sphere') }, :mesh], 'tree' => [{}],
      'cut_solid' => [{ mesh: node('box'), plane: V3[0, 0, 50] }, :pieces], 'unroll' => [{ geometry: [s] }], 'nest' => [{ parts: [rect] }],
      'simplify_mesh' => [{ mesh: node('sphere') }, :mesh], 'merge_flat_faces' => [{ mesh: node('sphere') }, :mesh], 'remesh' => [{ mesh: node('box') }, :mesh],
      'morph_to_surface' => [{ module: node('box'), surface: s }, :meshes], 'map_to_surface' => [{ geometry: rect, surface: s }], 'surface_patch' => [{ surface: s }],
      'scatter_on' => [{ geometry: s }], 'form_find' => [{ mesh: s }], 'soap_film' => [{ mesh: s }], 'flatten_panels' => [{ mesh: s }], 'mesh_frame' => [{ mesh: node('box'), thickness: 5 }, :mesh],
      'sweep_two' => [{ profiles: [rect(100, 40)], rail_a: line([0, 0, 0], [0, 500, 0]), rail_b: line([200, 0, 0], [300, 500, 50]) }, :mesh],
      'network_surface' => [{ along: flat, across: [line([0, 0, 0], [0, 100, 0]), line([100, 0, 0], [100, 100, 0])] }],
      'voronoi_3d' => [{ points: [[20, 20, 20], [-30, 10, 60], [0, -30, 90]], solid: node('box') }, :cells],
      'label' => [{ planes: [[0, 0, 0]], text: 'A1' }], 'repeat_transform' => [{ geometry: node('box') }],
      'split_mesh' => [{ mesh: node('box') }], 'mesh_distance' => [{ mesh: node('box'), from: [[0, 0, 0]] }], 'dual_mesh' => [{ mesh: node('box') }, :mesh],
      'unfold_mesh' => [{ meshes: [node('box')] }], 'tiling' => [{}], 'star_pattern' => [{ tiles: [rect] }], 'line_rules' => [{}], 'maze' => [{}],
      'polyhedron' => [{}, :mesh], 'reshape_solid' => [{ mesh: node('box') }, :mesh], 'flock' => [{ count: 12, steps: 30 }],
      'ready_surface' => [{}], 'drill' => [{ geometry: node('box'), planes: [[20, 20, 0]] }, :mesh],
      'solid_subtract' => [{ geometry: node('box'), cutters: [node('sphere')] }], 'solid_join' => [{ geometry: [node('box'), node('sphere')] }],
      'solid_common' => [{ geometry: node('box'), others: [node('sphere')] }],
      'timber_joints' => [{ lines: [line([0, 0, 0], [2000, 0, 0]), line([1000, 0, 0], [1000, 1500, 0])] }, :timbers],
      'dimension_angle' => [{ corner: [[0, 0, 0]], from: [[100, 0, 0]], to: [[0, 100, 0]] }], 'dimension_points' => [{ points: [[0, 0, 0]] }],
      'repair_mesh' => [{ mesh: node('box') }, :mesh], 'text_3d' => [{ font: 'built-in' }],
      'assembly_part' => [{ geometry: node('box') }],
      'assemble' => [{ parts: [node('assembly_part', geometry: node('box'))[:part]], count: 40 }]
    }
  end

  def test_every_node_with_defaults
    cases = sweep_cases
    mine = Cricket::Registry.nodes.values.select { |n| %w[Surfaces Solids Meshes Patterns Growth Making].include?(n.category) }.map(&:id)
    assert_empty mine - cases.keys, 'nodes without a test'
    cases.each do |id, (inputs, *solids)|
      out = node(id, **inputs)
      ports = Cricket::Registry[id].outputs.keys
      out = { ports[0] => out } if ports.size == 1
      main = [out[ports[0]]].flatten.compact
      refute_empty main, "#{id} gives nothing"
      solids.each { |p| [out[p]].flatten.each { |m| assert_solid m, "#{id}.#{p}", apart: false } }
    end
  end

  def test_voronoi_areas
    r = Random.new(4)
    grid = Array.new(9) { |i| Array.new(7) { |j| V3[i * 125, j * 100, 0] } }.flatten
    hollow = poly([0, 0], [1000, 0], [1000, 600], [600, 600], [600, 100], [400, 100], [400, 600], [0, 600])
    [scatter(1), scatter(2), scatter(200), grid].each do |pts|
      [rect, rect.reverse, hollow, circle(290, 48, [500, 300, 0]), star(300, 150, 6).transform(Xform.translate(V3[500, 300, 0]))].each do |b|
        o = node('voronoi', points: pts, boundary: b)
        assert_equal pts.size, o[:cells].size
        assert_in_delta b.area.abs, (o[:cells].compact + o[:extras]).sum { |c| c.area.abs }, b.area.abs * 1e-4
        next unless b.points.size == 4

        o[:cells].each_with_index { |c, i| assert(c.contains?(pts[i].lerp(c.centre, 0.01)), 'own point') }
      end
    end
    # On a tilted plane, with a repeated point.
    tilt = Xform.rotate(V3::O, V3[1, 1, 0], 50)
    o = node('voronoi', points: [V3[100, 100, 0], V3[100, 100, 0], V3[800, 300, 0]].map { |p| tilt.point(p) }, boundary: rect.transform(tilt))
    assert_nil o[:cells][1]
    assert_in_delta 600_000, o[:cells].compact.sum { |c| c.area.abs }, 60
    even = node('voronoi_relax', points: scatter(40), boundary: rect, steps: 20)
    a = node('voronoi', points: even, boundary: rect)[:cells].map { |c| c.area.abs }
    assert_operator a.max / a.min, :<, 2.5
    assert_operator ms { node('voronoi', points: Array.new(500) { V3[r.rand * 1000, r.rand * 600, 0] }, boundary: rect) }, :<, 600
  end

  def test_voronoi_screen
    cells = node('voronoi', points: scatter(60), boundary: rect)[:cells]
    [0, 0.5, 1].each do |k|
      holes = node('offset_cells', cell: cells, inset: 12, roundness: k).compact
      o = node('perforate', boundary: rect, holes: holes, thickness: 18)
      assert_solid o[:mesh]
      assert_equal holes.size, o[:kept]
      assert_in_delta (600_000 - holes.sum { |h| h.area.abs }) * 18, o[:mesh].volume, 10
    end
    assert_nil node('offset_cells', cell: rect(20, 20), inset: 15)
    assert_in_delta 8100, node('offset_cells', cell: rect(100, 100), inset: 5, roundness: 0).area.abs, 1
  end

  def test_delaunay
    pts = scatter(150).each_with_index.map { |p, i| V3[p.x, p.y, i % 7] }
    o = node('delaunay', points: pts)
    n = o[:mesh].faces.size
    assert_equal o[:edges].size, pts.size + n - 1 # Euler
    assert(o[:mesh].faces.each_index.all? { |f| o[:mesh].face_normal(f).z.positive? })
    assert_raises(CricketError) { node('delaunay', points: [[0, 0, 0], [1, 0, 0], [2, 0, 0]]) }
  end

  def test_tilings
    h = node('hex_grid', columns: 3, rows: 4, size: 100)
    assert_in_delta 12 * (100**2) * Math.sqrt(3) / 2, h[:cells].sum(&:area), 1
    b = node('brick_pattern', width: 1000, rows: 4, joint: 0, length: 200, height: 50)
    assert_in_delta 200_000, b[:cells].sum(&:area), 1
    assert_equal 5 + 6 + 5 + 6, b[:cells].size
    tiles = node('truchet', columns: 6, rows: 5, size: 10)
    assert_in_delta 60 * 5 * Math::PI / 2, tiles.sum(&:length), 8 # nothing lost by joining
    %w[diagonals triangles].each { |k| refute_empty node('truchet', kind: k) }
    [rect, circle(300, 40), ell].each do |c|
      o = node('recursive_subdivision', boundary: c, levels: 5, angle: 15)
      assert_in_delta c.area.abs, o[:cells].sum { |x| x.area.abs }, c.area.abs * 1e-3
    end
    a = node('substrate', boundary: rect, seed: 7)
    assert_equal a.map { |l| l.points.map(&:to_a) }, node('substrate', boundary: rect, seed: 7).map { |l| l.points.map(&:to_a) }
  end

  def test_on_surfaces
    [wavy, tower, ring_surface].each_with_index do |s, i|
      o = node('weave_surface', surface: s, u: 6, v: 6)
      (o[:strips_u] + o[:strips_v]).each { |m| assert_solid m, "weave #{i}" }
      d = node('diagrid', surface: s, u: 6, v: 4)
      f = node('space_frame', surface: s, u: 5, v: 4)
      assert_equal 4 * 20, f[:webs].size
      { d[:lines] => d[:points], f[:top] + f[:bottom] + f[:webs] => f[:points] }.each do |lines, pts|
        known = pts.to_h { |p| [p.to_a.map { |c| c.round(3) }, true] }
        assert(lines.flat_map(&:points).all? { |p| known[p.to_a.map { |c| c.round(3) }] }, "joints #{i}")
      end
    end
  end

  def test_subdivide_and_smooth
    [node('box'), node('torus', segments: 8, sides: 5), node('extrude', curve: ell, holes: [circle(20, 6, [50, 50, 0])])].each do |m|
      %w[catmull-clark loop flat].each { |k| assert_solid node('subdivide', mesh: m, scheme: k, levels: 2), k }
      assert_solid node('subdivide', mesh: m, crease: 60)
      assert_in_delta m.volume, node('subdivide', mesh: m, scheme: 'flat').volume, m.volume * 1e-6
    end
    refute node('subdivide', mesh: wavy).closed?
    ball = node('sphere', radius: 100)
    assert_in_delta ball.volume, assert_solid(node('smooth_mesh', mesh: ball)).volume, ball.volume * 0.05
  end

  def test_tree_to_struts
    t = node('tree', levels: 4, branches: 3)
    assert_equal [40, 40, 40, 27], [t[:lines].size, t[:radii].size, t[:levels].size, t[:tips].size]
    assert_solid node('strut_network', lines: t[:lines], radii: t[:radii], end_radii: t[:end_radii]), apart: false
  end

  def test_colours
    boxes = node('box', plane: [[0, 0, 0], [200, 0, 0], [400, 0, 0]])
    o = node('colour_by', geometry: boxes, values: [1, 5, 9])
    assert_equal ['#440154', '#fde725'], [o[:colours][0], o[:colours][2]]
    assert_equal o[:colours], o[:geometry].map(&:color)
    o = node('colour_by', geometry: [boxes, boxes], values: [[1, 2, 3], [4, 5, 6]], palette: 'custom', colours: %w[red #fff], steps: 2)
    assert_equal ['#d93636'] * 3, o[:colours][0]
    shape = [boxes[0]]
    copies = Array.new(100) { |i| Instance.new(shape, Xform.translate(V3[i, 0, 0])) }
    o = node('colour_by', geometry: copies, values: (0...100).to_a)
    assert_equal 16, o[:colours].uniq.size
    assert(o[:geometry].all? { |c| c.shape.equal?(shape) })
    assert_raises(CricketError) { node('colour_by', geometry: boxes, values: [1, 2]) }
    assert_equal 0, node('soften', mesh: boxes[0], angle: 0).soften
    assert_equal '#c8a26a', node('set_colour', geometry: rect).color
    assert_match(/\A#\h{6}\z/, node('gradient'))
  end
end
