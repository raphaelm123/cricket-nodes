# frozen_string_literal: true

require_relative 'solid_helper'

class SurfaceMapTest < Minitest::Test
  include SolidHelper

  def hash(m) = m.verts.map { |p| p.to_a.map { |c| c.round(6) } }

  # Distance of a point from a surface, by brute force on a very fine net plus a local search.
  def off(surface, p)
    @nets ||= {}
    us, vs, g = (@nets[surface] ||= begin
      us = (0..80).map { |k| k / 80.0 }
      [us, us, surface.grid(us, us)]
    end)
    j, i = (0..80).flat_map { |a| (0..80).map { |b| [a, b] } }.min_by { |a, b| g[a][b].distance(p) }
    u = us[i]
    v = vs[j]
    s = 1 / 80.0
    best = g[j][i].distance(p)
    60.times do
      c = [[s, 0], [-s, 0], [0, s], [0, -s], [s, s], [-s, -s], [s, -s], [-s, s]].map { |a, b| [u + a, v + b] }
      c = c.map { |a, b| [surface.closed_u ? a : a.clamp(0, 1), surface.closed_v ? b : b.clamp(0, 1)] }
      d, w = c.map { |a, b| [surface.at(a, b).distance(p), [a, b]] }.min_by(&:first)
      if d < best then best = d; u, v = w
      else s /= 2
      end
    end
    best
  end

  def box(w = 100, d = 100, h = 50) = node('box', width: w, depth: d, height: h)

  # A solid whose four sides differ, so that a wrong turn shows.
  def odd_module
    outline = poly([0, 0], [100, 0], [100, 60], [70, 60], [70, 100], [0, 100])
    node('extrude', curve: outline, height: 30)
  end

  def dome(r = 1000)
    Surface.new(Array.new(9) { |j| b = Math::PI / 2 * j / 8; Array.new(24) { |i| a = 2 * Math::PI * i / 24; V3[r * Math.cos(b) * Math.cos(a), r * Math.cos(b) * Math.sin(a), r * Math.sin(b)] } }, closed_u: true)
  end

  # ---- morph --------------------------------------------------------------------

  def setup = @tower = tower

  def test_modules_are_solid_and_stand_on_the_surface
    [wavy, tower, ring_surface].each do |s|
      [box, odd_module, node('sphere', radius: 50, sides: 10)].each do |m|
        SurfaceMap::TURNS.each_key do |t|
          [40, -40].each do |h|
            r = node('morph_to_surface', module: [m], surface: s, u: 4, v: 4, height: [h], alternate: t, detail: 3)
            assert_equal 16, r[:meshes].size
            r[:meshes].each { |x| assert_solid x, "#{t} #{h}" }
          end
        end
      end
    end
    m = node('morph_to_surface', module: [box], surface: tower, u: 12, v: 5, height: [40])[:meshes]
    d = m.flat_map(&:verts).uniq.map { |p| off(@tower, p) }
    assert_empty(d.reject { |x| x < 0.01 || (x - 40).abs < 2.5 }) # the top is measured to the closest place, not along the normal
    assert_operator d.select { |x| x < 1 }.max, :<, 1e-3
  end

  def test_neighbours_share_points_and_closed_surfaces_join_up
    [[wavy, false, false], [tower, true, false], [ring_surface, true, true]].each do |s, cu, cv|
      nu = 8
      nv = 6
      %w[none mirror\ to\ match].each do |t|
        ms = node('morph_to_surface', module: [box], surface: s, u: nu, v: nv, height: [40], detail: 2, alternate: t)[:meshes].map { |m| hash(m) }
        nv.times do |j|
          nu.times do |i|
            assert_equal 6, (ms[(j * nu) + i] & ms[(j * nu) + ((i + 1) % nu)]).size, "#{t} #{i},#{j} along u" if cu || i < nu - 1
            assert_equal 6, (ms[(j * nu) + i] & ms[(((j + 1) % nv) * nu) + i]).size, "#{t} #{i},#{j} along v" if cv || j < nv - 1
          end
        end
      end
      one = node('morph_to_surface', module: [box], surface: s, u: nu, v: nv, height: [40], join: true)[:joined]
      assert_solid one
      # Only the skin is left: no walls inside.
      sum = node('morph_to_surface', module: [box], surface: s, u: nu, v: nv, height: [40])[:meshes].sum(&:volume)
      assert_in_delta sum, one.volume, sum * 1e-4
      assert_equal cu ? 0 : 2, one.verts.size - one.edges.size + one.faces.size
    end
    # A pattern that does not match itself does match its mirror image.
    m = odd_module
    joined = node('morph_to_surface', module: [m], surface: tower, u: 8, v: 6, height: [40], alternate: 'mirror to match', join: true, detail: 10)[:joined]
    assert joined.closed?
  end

  def test_domes_single_cells_and_heights
    r = node('morph_to_surface', module: [box], surface: dome, u: 12, v: 4, height: [100], join: true)
    r[:meshes].each { |m| assert_solid m }
    assert_solid r[:joined]
    top = r[:joined].verts.max_by(&:z)
    assert top.near?(V3[0, 0, 1100], 1e-6), top.inspect
    ring = node('morph_to_surface', module: [box], surface: tower, u: 1, v: 1, height: [50])[:meshes]
    assert_equal 0, assert_solid(ring[0]).then { |m| m.verts.size - m.edges.size + m.faces.size }
    assert_solid node('morph_to_surface', module: [box], surface: ring_surface, u: 1, v: 1, height: [30], detail: 24)[:meshes][0].then { |m| m.volume.positive? ? m : flunk('no volume') }, apart: false
    # As drawn: 50 high. One height per cell, and one per corner.
    flat = node('surface_from_function', formula: '0', width: 400, depth: 300, nx: 4, ny: 3)[:surface]
    assert_in_delta 50, node('morph_to_surface', module: [box], surface: flat, u: 2, v: 2)[:meshes][0].bounds[1].z
    assert_equal [10, 20, 30, 40], node('morph_to_surface', module: [box], surface: flat, u: 2, v: 2, height: [10, 20, 30, 40])[:meshes].map { |m| m.bounds[1].z.round(6) }
    c = node('morph_to_surface', module: [box], surface: flat, u: 2, v: 1, height: [10, 20, 30, 40, 50, 60], join: true)
    assert_solid c[:joined]
    assert_in_delta 400 * 300 * 35, c[:joined].volume, 1
    e = assert_raises(CricketError) { node('morph_to_surface', module: [box], surface: flat, u: 2, v: 2, height: [1, 2]) }
    assert_match(/Height has 2 values/, e.message)
    assert_equal 1, node('morph_to_surface', module: [box], surface: flat, u: 2, v: 1, height: [0, 20])[:meshes].count(nil)
    assert_equal 1, @warnings.size
  end

  def test_several_modules_and_detail
    a = box
    b = node('cylinder', radius: 50, sides: 12, height: 50)
    r = node('morph_to_surface', module: [a, b], surface: wavy, u: 3, v: 3, detail: 1)
    assert_equal [6, 14, 6, 14, 6, 14, 6, 14, 6], r[:meshes].map { |m| m.faces.size > 10 ? 14 : 6 }
    r = node('morph_to_surface', module: [a, b], surface: wavy, u: 2, v: 2, index: [1, 1, 0, 1], detail: 1)
    assert_equal [false, false, true, false], r[:meshes].map { |m| m.faces.size == 6 }
    # The more a surface bends inside a cell, the finer the cut. A flat one is not cut.
    assert_equal 6, node('morph_to_surface', module: [a], surface: Surface.new([[V3[0, 0, 0], V3[9, 0, 0]], [V3[0, 9, 0], V3[9, 9, 0]]]), u: 2, v: 2)[:meshes][0].faces.size
    few = node('morph_to_surface', module: [a], surface: tower, u: 6, v: 6)[:meshes][0].faces.size
    more = node('morph_to_surface', module: [a], surface: tower, u: 24, v: 6)[:meshes][0].faces.size
    assert_operator few, :>, more
    # Straight pieces stay within 1.5% of a cell of the surface.
    ms = node('morph_to_surface', module: [a], surface: tower, u: 6, v: 6, height: [1])[:meshes]
    mids = ms.first(12).flat_map { |m| m.faces.map { |f| Poly.average(m.points_of(f)) } }
    assert_operator mids.map { |p| off(@tower, p) }.max, :<, 314 * 0.015
    # Holes stay open and closed solids closed.
    plate = node('extrude', curve: rect(100, 100), holes: [circle(20, 12, [50, 50, 0])], height: 10)
    whole, cut = [box, plate].map { |m| node('morph_to_surface', module: [m], surface: tower, u: 6, v: 6, height: [20])[:meshes] }
    cut.zip(whole) do |m, w|
      assert_solid m
      assert_in_delta 0.88, m.volume / w.volume, 0.01
    end
  end

  # ---- map ------------------------------------------------------------------------

  def test_drawings_land_on_the_surface
    [wavy, tower, ring_surface, dome].each do |s|
      line = node('map_to_surface', geometry: poly([0, 0], [100, 0], [100, 100], [30, 70]), surface: s)[:geometry]
      d = line.points.map { |p| off(s, p) }
      assert_operator d.max, :<, 1e-3
      mids = line.points.each_cons(2).map { |a, b| off(s, a.lerp(b, 0.5)) }
      assert_operator mids.max, :<, 1.0, 'between the points'
    end
    pts = node('map_to_surface', geometry: [V3[0, 0, 0], V3[10, 10, 25], V3[5, 5, 0]], surface: tower)
    assert pts[:geometry][0].near?(tower.at(0, 0), 1e-9)
    assert pts[:geometry][1].near?(tower.at(1, 1) + (tower.normal(1, 1) * 25), 1e-6)
    assert pts[:geometry][2].near?(tower.at(0.5, 0.5), 1e-9)
    assert_equal 3, pts[:planes].size
    assert pts[:planes][2].z.near?(tower.normal(0.5, 0.5), 1e-6)
    # The nesting stays.
    g = node('map_to_surface', geometry: [[V3[0, 0, 0], V3[9, 0, 0]], [V3[0, 9, 0]]], surface: wavy)[:geometry]
    assert_equal [2, 1], g.map(&:size)
  end

  def test_drawn_solids_stay_solid
    tiles = node('extrude', curve: rect(100, 60), holes: [star(20, 10).transform(Xform.translate(V3[50, 30, 0]))], height: 8)
    [wavy, tower, ring_surface].each do |s|
      m = assert_solid node('map_to_surface', geometry: tiles, surface: s, width: 120, depth: 80)[:geometry]
      d = m.verts.each_slice(5).map { |p, *| off(s, p) }
      assert_empty(d.reject { |x| x < 1e-3 || (x - 8).abs < 0.05 })
    end
    # A plate right round a tube joins itself.
    round = assert_solid node('map_to_surface', geometry: node('box', width: 100, depth: 50, height: 8), surface: tower)[:geometry]
    assert_equal 0, round.verts.size - round.edges.size + round.faces.size
    c = node('map_to_surface', geometry: line([0, 5], [10, 5]), surface: tower, depth: 10, corner: V3[0, 0, 0])[:geometry]
    assert c.closed
    copies = node('map_to_surface', geometry: [circle(10, 12), V3[0, 0, 0]], surface: tower, repeat_u: 4, repeat_v: 3)[:geometry]
    assert_equal 24, copies.size
    assert_equal 12, copies.grep(Curve).size
    s = node('map_to_surface', geometry: wavy(6, 6, 100), surface: tower)[:geometry]
    assert_kind_of Surface, s
  end

  def test_past_the_edge_it_goes_on_straight
    c = node('map_to_surface', geometry: line([-50, 50], [150, 50]), surface: wavy, width: 100, depth: 100, corner: V3[0, 0, 0])[:geometry]
    assert c.points.all?(&:finite?)
    assert_operator c.points[0].x, :<, -200
    assert_raises(CricketError) { node('map_to_surface', geometry: line([0, 0], [1e7, 50]), surface: wavy, width: 1, depth: 1) }
    assert_kind_of V3, node('map_to_surface', geometry: V3[3, 4, 0], surface: wavy)[:geometry]
    assert_equal 2, @warnings.size
  end

  # ---- patch --------------------------------------------------------------------------

  def test_patch
    [wavy, tower, ring_surface].each do |s|
      p = node('surface_patch', surface: s, u_from: 0.13, u_to: 0.58, v_from: 0.2, v_to: 0.77)
      us = (0..20).map { |k| k / 20.0 }
      worst = us.product(us).map { |u, v| p.at(u, v).distance(s.at(0.13 + (0.45 * u), 0.2 + (0.57 * v))) }.max
      assert_operator worst, :<, 0.6
      assert p.at(0, 0).near?(s.at(0.13, 0.2), 1e-9)
      assert p.at(1, 1).near?(s.at(0.58, 0.77), 1e-9)
      refute p.closed_u
      assert p.normal(0.5, 0.5).dot(s.normal(0.355, 0.485)) > 0.999
    end
    t = tower
    assert_same t, node('surface_patch', surface: t, u_from: 0, u_to: 1)
    band = node('surface_patch', surface: tower, u_from: 0, u_to: 1, v_from: 0.2, v_to: 0.6)
    assert band.closed_u
    seam = node('surface_patch', surface: tower, u_from: 0.9, u_to: 0.1)
    assert seam.at(0.5, 0.5).near?(tower.at(0, 0.5), 0.5)
    flat = Surface.new(wavy.rows, smooth: false)
    part = node('surface_patch', surface: flat, u_from: 0.1, u_to: 0.95, v_to: 0.5)
    whole = flat.to_mesh
    assert_operator part.to_mesh.area, :<, whole.area
    a = node('surface_patch', surface: flat, u_from: 0, u_to: 0.37).to_mesh.area + node('surface_patch', surface: flat, u_from: 0.37, u_to: 1).to_mesh.area
    assert_in_delta whole.area, a, whole.area * 1e-3
    assert_raises(CricketError) { node('surface_patch', surface: wavy, u_from: 0.5, u_to: 0.5) }
    assert_raises(CricketError) { node('surface_patch', surface: wavy, u_from: 2, u_to: 3) }
    assert_equal 3, node('surface_patch', surface: wavy, u_from: [0, 0.3, 0.6], u_to: [0.3, 0.6, 1]).size
  end

  # ---- scatter ----------------------------------------------------------------------------

  def test_scatter
    [wavy, tower, dome].each do |s|
      r = node('scatter_on', geometry: s, count: 150, spacing: 40, seed: 4)
      assert_equal 150, r[:points].size
      assert_operator r[:points].first(40).map { |p| off(s, p) }.max, :<, 1e-3
      assert_operator r[:points].combination(2).map { |a, b| a.distance(b) }.min, :>=, 40
      r[:planes].zip(r[:uv]) { |f, q| assert f.z.near?(s.normal(q.x, q.y), 1e-6) }
      assert_equal r[:points], node('scatter_on', geometry: s, count: 150, spacing: 40, seed: 4)[:points]
      refute_equal r[:points], node('scatter_on', geometry: s, count: 150, spacing: 40, seed: 5)[:points]
    end
    # Even by area: a box of 100 x 100 x 400 has 1/9 of its area on top and bottom.
    pts = node('scatter_on', geometry: box(100, 100, 400), count: 9000)
    ends = pts[:normals].count { |n| n.z.abs > 0.5 }
    assert_in_delta 1000, ends, 100
    # Half the area of a dome lies below half its height.
    z = node('scatter_on', geometry: dome, count: 6000)[:points].map(&:z)
    assert_in_delta 0.5, z.count { |h| h < 500 } / 6000.0, 0.025
    full = node('scatter_on', geometry: box, count: 5000, spacing: 30)
    assert_operator full[:points].size, :<, 100
    assert_operator full[:points].size, :>, 20
    assert_equal 1, @warnings.size
    assert_empty node('scatter_on', geometry: box, count: 0)[:points]
    assert(node('scatter_on', geometry: dome, count: 9, align: 'upright', random_turn: true)[:planes].all? { |f| f.z.near?(V3::Z) })
  end

  # ---- drop ---------------------------------------------------------------------------------

  def test_drop_straight_down
    hill = ->(x, y) { 80 * Math.sin(x / 200) * Math.cos(y / 150) }
    s = Surface.new(Array.new(41) { |j| Array.new(41) { |i| V3[i * 25, j * 25, hill.(i * 25.0, j * 25.0)] } })
    r = Random.new(5)
    pts = Array.new(300) { V3[r.rand(1000.0), r.rand(1000.0), 500] }
    d = node('drop_onto', geometry: pts, onto: s)
    assert d[:hit].all?
    d[:geometry].zip(pts) { |a, b| assert_in_delta 0, Math.hypot(a.x - b.x, a.y - b.y), 1e-5 }
    assert_operator d[:geometry].map { |p| (p.z - hill.(p.x, p.y)).abs }.max, :<, 0.3 # the surface itself only passes through the points
    assert_operator d[:geometry].first(20).map { |p| off(s, p) }.max, :<, 1e-3
    assert(d[:planes].all? { |f| f.z.z.positive? })
    # On a mesh it is exact on the triangles, with a grid and without.
    m = s.to_mesh
    tris = m.triangles.map { |t| t.map { |i| m.verts[i] } }
    e = node('drop_onto', geometry: pts, onto: m)[:geometry]
    e.first(60).each do |p|
      best = tris.filter_map { |a, b, c| n = (b - a).cross(c - a); z = a.z - (((p.x - a.x) * n.x) + ((p.y - a.y) * n.y)) / n.z
                                         inside = [[a, b], [b, c], [c, a]].all? { |q, w| ((w.x - q.x) * (p.y - q.y)) - ((w.y - q.y) * (p.x - q.x)) >= -1e-6 }
                                         z if inside }.max
      assert_in_delta best, p.z, 1e-6
    end
    miss = node('drop_onto', geometry: [V3[-50, 0, 100], V3[500, 500, -900], V3[500, 500, 900]], onto: s)
    assert_equal [false, false, true], miss[:hit]
    assert_equal [true, true, false], miss[:geometry].map(&:nil?)
    assert_equal [false, true, true], node('drop_onto', geometry: [V3[-50, 0, 100], V3[500, 500, -900], V3[500, 500, 900]], onto: s, way: 'either way')[:hit]
  end

  def test_drop_curves_and_shapes
    m = dome(300)
    c = node('drop_onto', geometry: circle(200, 16, [0, 0, 900]), onto: m)
    assert c[:hit]
    assert c[:geometry].closed
    assert_operator c[:geometry].points.size, :>, 40
    assert_operator c[:geometry].points.map { |p| off(m, p) }.max, :<, 1e-3
    assert_equal c[:geometry].points.size, c[:planes].size
    # Only the middle of a long line lands, and it ends at the rim.
    l = node('drop_onto', geometry: line([-900, 100, 800], [900, 100, 800]), onto: m)
    refute l[:hit]
    assert_kind_of Curve, l[:geometry]
    assert_in_delta(-Math.sqrt(90_000 - 10_000), l[:geometry].points[0].x, 2)
    two = node('join_meshes', meshes: [node('box', plane: V3[0, 0, 0]), node('box', plane: V3[400, 0, 0])])
    assert_equal 2, node('drop_onto', geometry: line([-300, 0, 800], [900, 0, 800]), onto: two)[:geometry].size
    around = node('drop_onto', geometry: rect(400, 40, 900), onto: two)[:geometry]
    assert_equal 2, around.size
    # Shapes and copies land on the middle of their underside.
    b = node('drop_onto', geometry: node('box', plane: V3[0, 0, 2000], width: 10, depth: 10, height: 10), onto: m)
    assert_in_delta 300, b[:geometry].bounds[0].z, 1e-6
    k = node('place', shape: box(10, 10, 10), planes: [V3[50, 0, 900], V3[0, 90, 900]])
    k = node('drop_onto', geometry: k, onto: m)[:geometry]
    assert(k.all?(Instance))
    assert_in_delta Math.sqrt(90_000 - 2500), k[0].xform.o.z, 0.5
  end

  def test_nearest
    r = Random.new(3)
    [wavy, tower, dome, ring_surface].each do |s|
      a, b = Mesh.bounds_of(s.rows.flatten)
      pts = Array.new(25) { V3[a.x + (r.rand * (b.x - a.x)), a.y + (r.rand * (b.y - a.y)), a.z + (r.rand * (b.z - a.z))] }
      got = node('drop_onto', geometry: pts, onto: s, way: 'nearest')[:geometry]
      got.zip(pts) { |g, p| assert_operator g.distance(p), :<=, off(s, p) + 0.01, "#{p} -> #{g}" }
      assert_operator got.map { |g| off(s, g) }.max, :<, 1e-3
    end
    m = node('sphere', radius: 100, sides: 20)
    pts = Array.new(50) { V3[r.rand(-300.0..300), r.rand(-300.0..300), r.rand(-300.0..300)] }
    got = node('drop_onto', geometry: pts, onto: m, way: 'nearest')[:geometry]
    many = m.triangles.flat_map { |i, j, k| x, y, z = [i, j, k].map { |q| m.verts[q] }; (0..12).flat_map { |s| (0..(12 - s)).map { |t| x + ((y - x) * (s / 12.0)) + ((z - x) * (t / 12.0)) } } }
    got.zip(pts) { |g, p| assert_operator g.distance(p), :<=, many.map { |q| q.distance(p) }.min + 1e-6 }
  end

  # ---- silly input ------------------------------------------------------------------------------

  def test_silly_input_is_refused_kindly
    point = Surface.new([[V3::O] * 3] * 3)
    [-> { node('morph_to_surface', module: [box], surface: point) }, -> { node('morph_to_surface', module: [Mesh.new([], [])], surface: wavy) },
     -> { node('morph_to_surface', module: [], surface: wavy) }, -> { node('morph_to_surface', module: [box], surface: wavy, u: 1000, v: 1000) },
     -> { node('morph_to_surface', module: [node('sphere', sides: 60)], surface: wavy, u: 200, v: 200) },
     -> { node('morph_to_surface', module: [Mesh.new([V3::O, V3[0, 1, 0], V3[0, 1, 1]], [[0, 1, 2]])], surface: wavy) },
     -> { node('morph_to_surface', module: [box], surface: wavy, height: [1e308]) },
     -> { node('map_to_surface', geometry: circle, surface: point) }, -> { node('map_to_surface', geometry: V3[Float::NAN, 0, 0], surface: wavy) },
     -> { node('map_to_surface', geometry: [], surface: wavy) }, -> { node('map_to_surface', geometry: circle, surface: wavy, repeat_u: 500, repeat_v: 500) },
     -> { node('scatter_on', geometry: point) }, -> { node('scatter_on', geometry: line([0, 0, 0], [1, 1, 1])) },
     -> { node('drop_onto', geometry: V3::O, onto: wavy, direction: V3::O) }, -> { node('drop_onto', geometry: circle, onto: wavy, step: 1e-9) },
     -> { node('drop_onto', geometry: V3[Float::NAN, 0, 0], onto: wavy) }].each_with_index do |f, i|
      e = assert_raises(CricketError, "case #{i}") { f.call }
      assert_operator e.message.size, :>, 15
    end
    folded = Surface.new([[V3::O, V3::O, V3[100, 0, 0]], [V3[0, 100, 0], V3[0, 100, 0], V3[100, 100, 0]]])
    r = node('morph_to_surface', module: [box], surface: folded, u: 4, v: 4)
    assert(r[:meshes].compact.all? { |m| m.verts.all?(&:finite?) })
  end

  def test_speed
    s = wavy(30, 30)
    big = node('surface_to_mesh', surface: wavy(40, 40, 5000), u: 150, v: 150)
    pts = Array.new(5000) { |k| V3[(k * 37) % 5000, (k * 91) % 5000, 900] }
    ball = node('sphere', radius: 50, sides: 16)
    t = { box_400: ms { node('morph_to_surface', module: [box], surface: s, u: 20, v: 20) },
          ball_400_joined: ms { node('morph_to_surface', module: [ball], surface: s, u: 20, v: 20, join: true) },
          map_300_circles: ms { node('map_to_surface', geometry: node('circle', plane: Array.new(300) { |k| V3[(k % 20) * 100, (k / 20) * 100, 0] }, radius: 40), surface: s) },
          scatter_5000: ms { node('scatter_on', geometry: s, count: 5000, spacing: 8) },
          drop_5000: ms { node('drop_onto', geometry: pts, onto: big) }, nearest_5000: ms { node('drop_onto', geometry: pts, onto: big, way: 'nearest') } }
    puts t.map { |k, v| "#{k} #{v.round}" }.join(', ') if ENV['SPEED']
    assert_operator t.values.max, :<, 20_000
  end
end
