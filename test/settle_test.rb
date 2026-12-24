# frozen_string_literal: true

require_relative 'solid_helper'

# Falling, sliding and piling up. Overlaps are measured here in another way than the simulation does it.
class SettleTest < Minitest::Test
  include SolidHelper

  def brick(x = 1.0, y = 1.0, z = 1.0)
    m = Solids.box(Frame.new, -x / 2, x / 2, -y / 2, y / 2, -z / 2, z / 2)
    Settle::Hull.solid(m, m.centroid)
  end

  def box(x, y, z) = Solids.box(Frame.new, 0, x, 0, y, 0, z)

  # ---- laws of motion, in units: size 1, gravity 1 ----

  def test_a_ball_falls_by_the_formula
    w = Settle::World.new
    b = w.add(Settle::Hull.ball(0.5), [0.0, 0.0, 20.0], speed: [1.0, 0.0, 0.5, 3.0, 0.0, 0.0])
    while b.z > 1.5
      w.step
      t = w.time
      assert_in_delta 20 + (0.5 * t) - (t * t / 2), b.z, 1e-3
      assert_in_delta t, b.x, 1e-9
    end
    assert_operator w.time, :>, 5
  end

  def test_a_block_slides_when_the_slope_is_steeper_than_its_friction
    [0.2, 0.5, 0.8].each do |friction|
      [brick, brick(2.0, 1.0, 0.4)].each do |hull|
        moved = [-0.5, 0.5].map do |more|
          a = Math.atan(friction) + (more * Math::PI / 180)
          w = Settle::World.new(friction: friction, down: [Math.sin(a), 0.0, -Math.cos(a)])
          b = w.add(hull, [0.0, 0.0, hull.verts.each_slice(3).map(&:last).max + 0.003])
          60.times { w.step }
          [b.x, 0.5 * w.time * w.time * (Math.sin(a) - (friction * Math.cos(a)))]
        end
        assert_operator moved[0][0], :<, 0.03, "friction #{friction}: stays"
        assert_operator moved[1][0], :>, 0.2, "friction #{friction}: slides"
      end
    end
    # Well over the limit it slides by the formula.
    a = Math.atan(0.5) + 0.1
    w = Settle::World.new(friction: 0.5, down: [Math.sin(a), 0.0, -Math.cos(a)])
    b = w.add(brick(2.0, 1.0, 0.4), [0.0, 0.0, 0.203])
    60.times { w.step }
    far = 0.5 * (w.time**2) * (Math.sin(a) - (0.5 * Math.cos(a)))
    assert_in_delta far, b.x, far * 0.03
  end

  def test_a_ball_bounces_to_the_right_height_and_never_higher
    [0.0, 0.5, 0.8].each do |bounce|
      w = Settle::World.new(bounce: bounce)
      b = w.add(Settle::Hull.ball(0.5), [0.0, 0.0, 4.5])
      hit = false
      top = 0.0
      falling = true
      120.times do
        w.step
        rising = w.speed_of(b)[2].positive?
        break if hit && falling == false && !rising

        hit ||= rising
        falling = !rising
        top = [top, b.z - 0.5].max if hit
      end
      assert_operator top, :<=, (4 * bounce * bounce) + 0.01
      assert_operator top, :>=, 4 * bounce * bounce * 0.9
    end
  end

  def test_energy_never_grows
    [0.0, 0.6].each do |bounce|
      w = Settle::World.new(bounce: bounce)
      rng = Rng.new(4)
      25.times { |i| w.add(i.odd? ? brick : brick(1.8, 0.9, 0.5), [rng.between(-1.5, 1.5), rng.between(-1.5, 1.5), 1.5 + (1.6 * i)], speed: [0, 0, 0, rng.float, rng.float, 0].map(&:to_f)) }
      last = first = w.energy
      250.times do
        w.step
        now = w.energy
        assert_operator now, :<, last + (first * 1e-4)
        last = now
      end
    end
  end

  def test_a_stack_stays_standing
    w = Settle::World.new
    list = Array.new(10) { |i| w.add(brick, [0.0, 0.0, 0.503 + (i * 1.003)]) }
    300.times { w.step }
    assert w.still?
    list.each_with_index do |b, i|
      assert_operator Math.hypot(b.x, b.y), :<, 0.02
      assert_in_delta 0.5 + i, b.z, 0.05
    end
  end

  # ---- piles ----

  # Depth of overlap of two convex solids: the least over all directions that could separate them.
  Convex = Struct.new(:points, :normals, :edges, :low, :high)
  def convex(mesh, frame = Frame.new)
    m = mesh.transform(frame.to_xform)
    edges = m.faces.flat_map { |f| f.each_index.map { |k| (m.verts[f[k]] - m.verts[f[k - 1]]).normalize } }
    Convex.new(m.verts, m.faces.each_index.map { |i| m.face_normal(i) }.uniq { |n| n.to_a.map { |c| c.abs.round(6) } }, edges.uniq { |n| n.to_a.map { |c| c.abs.round(6) } }, *m.bounds)
  end

  def depth(a, b)
    return 0.0 unless %i[x y z].all? { |k| a.low.send(k) < b.high.send(k) && b.low.send(k) < a.high.send(k) }

    ways = a.normals + b.normals + a.edges.product(b.edges).map { |e, f| e.cross(f) }.reject { |c| c.length < 1e-4 }.map(&:normalize)
    ways.map do |w|
      a0, a1 = a.points.map { |p| p.dot(w) }.minmax
      b0, b1 = b.points.map { |p| p.dot(w) }.minmax
      d = [a1 - b0, b1 - a0].min
      return 0.0 if d <= 0

      d
    end.min
  end

  # Nothing overlaps by more than one hundredth of its size, and everything lies on the ground.
  def assert_pile(shapes, out, container = [])
    assert out[:at_rest], @warnings.join
    size = Math.cbrt(shapes.sum(&:volume) / shapes.size)
    bodies = out[:planes].each_with_index.map { |f, i| convex(shapes[i % shapes.size], f) }
    walls = container.map { |m| convex(m) }
    bodies.combination(2) { |a, b| assert_operator depth(a, b), :<, size * 0.012 }
    bodies.product(walls) { |a, b| assert_operator depth(a, b), :<, size * 0.02 }
    bodies.each { |b| assert_operator b.low.z, :>, -size * 0.015 }
    # Nobody hangs in the air: each touches the ground, a wall or a neighbour below its middle.
    bodies.each do |b|
      down = Convex.new(b.points.map { |p| p - (V3::Z * size * 0.03) }, b.normals, b.edges, b.low - (V3::Z * size * 0.03), b.high)
      assert b.low.z < size * 0.03 || (bodies - [b] + walls).any? { |o| depth(down, o).positive? }, 'something floats'
    end
    out
  end

  def stones(n, size = 90)
    r = Random.new(8)
    Array.new(n) { Solids.hull(Array.new(16) { V3.new(r.rand - 0.5, r.rand - 0.5, r.rand - 0.5).normalize.then { |d| V3.new(d.x * size, d.y * size * 0.8, d.z * size * 0.6) } }) }
  end

  def test_blocks_on_the_ground
    shapes = [box(210, 100, 65), box(100, 100, 100)]
    a = assert_pile(shapes, node('settle', shapes: shapes, count: 40, seed: 3))
    assert_equal 40, a[:copies].size
    assert_equal 2, a[:copies].map { |c| c.shape.object_id }.uniq.size, 'light copies'
    b = node('settle', shapes: shapes, count: 40, seed: 3)
    assert_equal a[:planes].map(&:origin), b[:planes].map(&:origin), 'the same seed gives the same pile'
    refute_equal a[:planes][0].origin, node('settle', shapes: shapes, count: 5, seed: 4)[:planes][0].origin
  end

  def test_stones_in_a_box
    walls = [box(700, 700, 10), box(10, 700, 500), box(700, 10, 500), box(10, 700, 500).transform(Xform.translate(V3.new(690, 0, 0))), box(700, 10, 500).transform(Xform.translate(V3.new(0, 690, 0)))]
    shapes = stones(3)
    o = assert_pile(shapes, node('settle', shapes: shapes, count: 15, container: walls), walls)
    o[:planes].each { |f| assert f.origin.x.between?(0, 700) && f.origin.y.between?(0, 700) && f.origin.z > 0 }
  end

  def test_an_open_sheet_holds_them_too
    bowl = node('revolve', profile: line([1, 0, 0], [300, 0, 20], [500, 0, 130], [650, 0, 400]), solid: false, sides: 24)
    shapes = [box(100, 100, 100)]
    o = node('settle', shapes: shapes, count: 12, container: [bowl], seed: 2)
    assert o[:at_rest]
    o[:copies].each do |c|
      c.shape[0].transform(c.xform).verts.each do |p|
        r = Math.hypot(p.x, p.y)
        floor = r < 300 ? 20 * (r - 1) / 299 : 20 + (110 * (r - 300) / 200)
        assert_operator p.z, :>, floor * Math.cos(Math::PI / 24) - 6
        assert_operator r, :<, 660
      end
    end
  end

  def test_floating_furniture_is_put_down
    table = box(800, 600, 40).transform(Xform.translate(V3.new(0, 0, 700)))
    cup = box(80, 80, 100).transform(Xform.translate(V3.new(300, 200, 790)))
    crate = box(300, 300, 300).transform(Xform.translate(V3.new(2000, 0, 55)))
    o = node('settle', shapes: [cup, crate], count: 0, container: [table])
    tops = o[:copies].map { |c| c.shape[0].transform(c.xform).bounds }
    assert_in_delta 740, tops[0][0].z, 2
    assert_in_delta 0, tops[1][0].z, 2
    assert_in_delta 300, tops[0][0].x, 2
    assert_in_delta 2000, tops[1][0].x, 2
  end

  def test_slope_through_the_node
    [[15, true], [35, false]].each do |angle, stays|
      a = angle * Math::PI / 180
      ground = Frame.from_normal(V3::O, V3.new(Math.sin(a), 0, Math.cos(a)))
      block = Solids.box(ground, -100, 100, -50, 50, 1, 41)
      o = node('settle', shapes: [block], count: 0, ground: ground)
      assert_equal stays, o[:at_rest]
      gone = o[:planes][0].origin.length
      stays ? assert_operator(gone, :<, 5) : assert_operator(gone, :>, 1000)
    end
  end

  def test_refuses_politely
    assert_raises(CricketError) { node('settle', shapes: []) }
    assert_raises(CricketError) { node('settle', shapes: [rect]) }
    assert_raises(CricketError) { node('settle', shapes: [box(10, 10, 10), box(1000, 1000, 1000)], count: 2) }
    assert_raises(CricketError) { node('settle', shapes: [box(10, 10, 10)], count: 301) }
    node('settle', shapes: [box(100, 100, 100)] * 3, count: 0)
    assert_match(/lifted out/, @warnings.join)
  end
end
