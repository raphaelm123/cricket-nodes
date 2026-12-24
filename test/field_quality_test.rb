# frozen_string_literal: true

require_relative 'solid_helper'

# How well "Field to solid" follows round shapes when its steps are coarse, and that edges stay sharp.
class FieldQualityTest < Minitest::Test
  include SolidHelper

  R = 50.0

  # A bar of radius R, meshed with this many steps to its diameter. => [mesh, distance to its middle line]
  def bar(way, steps)
    a = V3.new(3.3, 2.1, 1.7)
    b = a + (way.normalize * 400.0)
    f = Field.bar([a, b], R)
    [mesh(f, steps), ->(p) { Math.sqrt(Field.line2(a, b, p.x, p.y, p.z)) }]
  end

  def mesh(field, steps)
    m = field.solid((field.hi - field.lo).to_a.max / (2 * R / steps))[0]
    assert m.closed?
    m
  end

  # Degrees between each triangle and the true skin, weighed by size.
  def tilt(mesh, out)
    sum = all = 0.0
    mesh.triangles.each do |t|
      a, b, c = t.map { |i| mesh.verts[i] }
      n = (b - a).cross(c - a)
      next if n.length < 1e-6

      sum += Math.acos(n.normalize.dot(out.((a + b + c) / 3.0)).clamp(-1, 1)) * n.length
      all += n.length
    end
    sum / all * 180 / Math::PI
  end

  def test_points_of_thin_bars_lie_on_the_bar
    [V3.new(1, 0, 0), V3.new(1, 1, 0), V3.new(1, 2, 3)].each do |way|
      { 1.5 => 20, 2 => 13, 3 => 6.5, 4 => 4.5, 6 => 3 }.each do |steps, most|
        m, far = bar(way, steps)
        m.verts.each { |p| assert_in_delta R, far.(p), R * 0.002, "#{way} #{steps}" }
        a = V3.new(3.3, 2.1, 1.7)
        d = way.normalize
        out = ->(p) { p -= a; (p - (d * p.dot(d).clamp(0, 400))).normalize }
        assert_operator tilt(m, out), :<, most, "#{way} #{steps}"
      end
    end
  end

  def test_long_curves_are_as_exact_as_short_ones
    line = Array.new(200) { |i| t = i / 199.0 * Math::PI; V3.new(Math.cos(t) * 250, Math.sin(t) * 250, i * 0.9) }
    far = ->(p) { line.each_cons(2).map { |a, b| Field.line2(a, b, p.x, p.y, p.z) }.min**0.5 }
    f = Field.bar(line, R)
    rng = Random.new(4)
    300.times { p = V3.new(*Array.new(3) { rng.rand(-600.0..600.0) }); assert_in_delta far.(p) - R, f.at(p.x, p.y, p.z, 1e6), 1e-6 }
    mesh(f, 3).verts.each { |p| assert_in_delta R, far.(p), R * 0.01 }
  end

  def test_one_place_of_a_lattice_is_the_same_as_the_grid
    g = Field::Grid.new(-31.0, 22.0, 13.0, 13.7, 8, 8, 8)
    Field::LATTICES.each do |k|
      v = Field.lattice_values(g, k, 100.0, 12.0)
      p = -1
      g.zs.each { |z| g.ys.each { |y| g.xs.each { |x| assert_in_delta v[p += 1], Field.lattice_at(x, y, z, k, 100.0, 12.0), 1e-9, k } } }
    end
  end

  def test_lattice_bars_are_round
    f = Field.fill(Field.box(Frame.new(V3::O), V3.new(600, 600, 600), 0.0), 'crossed bars', 300.0, 2 * R, 0.0, nil, 0.0, 1.0)
    off = mesh(f, 3).verts.map { |p| f.at(p.x, p.y, p.z, 1e6).abs }
    assert_operator off.max, :<, R * 0.03
    assert_operator off.sum / off.size, :<, R * 0.001
  end

  # Sharp edges must not be taken for round ones.
  def test_corners_stay_exact
    size = V3.new(200, 120, 80)
    [Frame.new(V3::O), Frame.from_normal(V3::O, V3.new(1, 2, 3))].each do |frame|
      box = Field.box(frame, size, 0.0)
      hole = Field.cylinder(Frame.new(frame.point(0, 0, -60), frame.x, frame.y), 25.0, 120.0, 0.0)
      { 'box' => box, 'cut box' => Field.cut(box, [hole], 0.0), 'shell' => Field.shell(box, -12.0, 0.0), 'box of faces' => Field.mesh(box.solid(8)[0]) }.each do |name, f|
        [15, 24, 33].each do |n|
          m = f.solid(n)[0]
          assert m.closed?, name
          [-100, 100].product([-60, 60], [-40, 40]).each do |a, b, c|
            p = frame.point(a, b, c)
            assert_operator m.verts.map { |v| v.distance(p) }.min, :<, 0.02, "#{name} #{n}"
          end
          assert_in_delta 1, m.volume / 1_920_000, 0.001, name if name.start_with?('box')
        end
      end
    end
  end

  def test_the_rim_of_a_thin_pin_stays_sharp
    f = Field.cylinder(Frame.new(V3::O), 50.0, 400.0, 0.0)
    m = f.solid(12)[0]
    rim = m.verts.select { |p| (p.z - 400).abs < 0.5 && (Math.hypot(p.x, p.y) - 50).abs < 1 }
    assert_operator rim.size, :>=, 6
    assert_in_delta 400, m.bounds[1].z, 0.05
  end

  def test_a_step_too_coarse_is_explained
    line = Curve.new([V3::O, V3.new(400, 0, 0)])
    f = Field.bar(line.points, 10.0)
    node('field_mesh', field: f, resolution: 20)
    assert_match(/break up.*resolution of (\d+)/, @warnings.join)
    node('field_mesh', field: f, resolution: 36)
    assert_match(/angular.*resolution of (\d+)/, @warnings.join)
    node('field_mesh', field: f, resolution: @warnings.join[/resolution of (\d+)/, 1].to_i)
    assert_empty @warnings
    e = assert_raises(CricketError) { node('field_mesh', field: Field.bar(line.points, 1.0), resolution: 20) }
    assert_match(/too thin.*thicker/, e.message)
    # A flat wall does not need that many steps.
    wall = Field.box(Frame.new(V3::O), V3.new(400, 400, 20), 0.0)
    node('field_mesh', field: wall, resolution: 32)
    assert_empty @warnings
  end
end
