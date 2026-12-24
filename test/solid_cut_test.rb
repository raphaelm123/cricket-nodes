# frozen_string_literal: true

require_relative 'solid_helper'

class SolidCutTest < Minitest::Test
  include SolidHelper

  def box(x, y, z, w, d, h) = node('box', plane: [x, y, z], width: w, depth: d, height: h, centred: false)

  def test_box_out_of_box
    a = box(0, 0, 0, 100, 80, 60)
    { 'through' => [40, 30, -10, 20, 20, 80, 480_000 - 24_000], 'corner' => [80, 60, 40, 50, 50, 50, 480_000 - 8000], 'flush' => [80, 0, 0, 20, 80, 60, 480_000 - 96_000],
      'blind' => [40, 30, 40, 20, 20, 30, 480_000 - 8000], 'inside' => [40, 30, 20, 20, 20, 20, 480_000 - 8000], 'level' => [40, 30, 40, 20, 20, 20, 480_000 - 8000],
      'beside' => [100, 0, 0, 10, 80, 60, 480_000] }.each do |name, (*b, left)|
      m = node('solid_subtract', geometry: a, cutters: [box(*b)])
      assert m.closed?, name
      assert_in_delta left, m.volume, 1, name
    end
    assert_nil node('solid_subtract', geometry: a, cutters: [box(-1, -1, -1, 200, 200, 200)])
  end

  def test_join_and_overlap
    a = box(0, 0, 0, 100, 80, 60)
    b = box(50, 40, 30, 100, 80, 60)
    j = assert_solid node('solid_join', geometry: [a, b])
    c = assert_solid node('solid_common', geometry: a, others: [b])
    assert_in_delta 50 * 40 * 30, c.volume, 1
    assert_in_delta a.volume + b.volume - c.volume, j.volume, 1
    # Two that share a side become one, without a wall inside.
    assert_in_delta 2 * 480_000, assert_solid(node('solid_join', geometry: [a, box(100, 0, 0, 100, 80, 60)])).volume, 1
    assert_nil node('solid_common', geometry: a, others: [box(300, 0, 0, 5, 5, 5)])
  end

  def test_drilled_holes_are_round
    a = box(0, 0, 0, 100, 80, 20)
    m = assert_solid node('drill', geometry: a, planes: [[50, 40, 20]], diameter: 10, sides: 32)
    rim = m.verts.select { |v| (v.z - 20).abs < 1e-6 && Math.hypot(v.x - 50, v.y - 40) < 20 }
    assert_equal 32, rim.size
    rim.each { |v| assert_in_delta 5, Math.hypot(v.x - 50, v.y - 40), 1e-6 }
    blind = assert_solid node('drill', geometry: a, planes: [[50, 40, 20]], diameter: 10, depth: 8, sides: 32)
    assert_in_delta (a.volume - m.volume) * 0.4, a.volume - blind.volume, 0.5
    sunk = assert_solid node('drill', geometry: a, planes: [[20, 40, 20], [70, 40, 20]], diameter: 5, sink: 10)
    assert_operator sunk.volume, :<, assert_solid(node('drill', geometry: a, planes: [[20, 40, 20], [70, 40, 20]], diameter: 5)).volume
    assert_solid node('drill', geometry: a, planes: [[20, 40, 20]], diameter: 5, sink: 12, sink_shape: 'flat', sink_depth: 6)
  end

  # Crossing holes in every direction, also in a dense and rounded shape, where corners pass each other at a hair's breadth.
  def test_random_holes_stay_closed
    luck = Random.new(7)
    ball = node('sphere', radius: 50, centre: [50, 40, 30], sides: 60)
    assert_operator ball.faces.size, :>, Cricket::SolidCut::DENSE
    [[box(0, 0, 0, 100, 80, 60), 14], [ball, 6]].each do |shape, times|
      times.times do |k|
        tools = Array.new(3) do
          d = k.odd? ? [Cricket::V3::X, Cricket::V3::Y, Cricket::V3::Z][luck.rand(3)] : Cricket::V3[luck.rand - 0.5, luck.rand - 0.5, luck.rand - 0.5].normalize
          c = Cricket::V3[luck.rand(20..80), luck.rand(15..65), luck.rand(10..50)]
          long = (k % 3).zero? ? 25 : 300
          node('cylinder', plane: Cricket::Frame.from_normal(c - (d * (long / 2.0)), d), radius: luck.rand(3.0..12.0), height: long, sides: 32)
        end
        m = Cricket::SolidCut.cut(shape, tools)
        assert m.closed?, "#{shape.faces.size} faces, try #{k}"
        assert_operator m.volume, :<, shape.volume
      end
    end
  end

  # Holes with many narrow sides in a shape without one flat face. Neighbouring sides almost lie in line, so their corners
  # lie a hair apart; that used to leave gaps, and to take minutes.
  def test_fine_holes_in_a_rounded_shape
    ball = node('sphere', radius: 40, sides: 60)
    luck = Random.new(3)
    tries = 0
    carve = Cricket::SolidCut.method(:carve)
    count = ->(*a) { tries += 1; carve.unbind.bind(Cricket::SolidCut).call(*a) }
    Cricket::SolidCut.define_singleton_method(:carve, &count)
    rounds = 0
    8.times do |k|
      tools = [2.75, 4.5].map do |r|
        d = k.even? ? Cricket::V3::Z : Cricket::V3[luck.rand - 0.5, luck.rand - 0.5, luck.rand - 0.5].normalize
        c = Cricket::V3[luck.rand(-25.0..25.0), luck.rand(-25.0..25.0), luck.rand(-15.0..15.0)]
        node('cylinder', plane: Cricket::Frame.from_normal(c - (d * 80), d), radius: r, height: 160, sides: 96)
      end
      rounds += Cricket::SolidCut.rounds(tools).size
      assert Cricket::SolidCut.cut(ball, tools).closed?, "try #{k}"
    end
    assert_operator tries, :<, rounds * 2
  ensure
    Cricket::SolidCut.define_singleton_method(:carve, carve)
  end

  # Is a point inside? Also when the ray from it runs along edges and through corners.
  def test_inside
    skin = Cricket::SolidCut::Skin.new(node('sphere', radius: 40, sides: 48))
    luck = Random.new(5)
    4000.times do
      q = Cricket::V3[luck.rand(-45.0..45.0), luck.rand(-45.0..45.0), luck.rand(-45.0..45.0)]
      assert_equal q.length < 40, skin.inside?(q) if (q.length - 40).abs > 0.5
    end
    skin.instance_variable_get(:@tris).each { |t| assert skin.inside?(t.a - (Cricket::SolidCut::RAY * (0.5 * (t.a.dot(Cricket::SolidCut::RAY) <=> 0)))) if t.a.dot(Cricket::SolidCut::RAY).abs > 5 }
  end

  def test_order_does_not_matter
    a = box(0, 0, 0, 100, 80, 60)
    tools = [box(-5, 30, 20, 110, 10, 10), box(40, -5, 25, 10, 90, 10), box(45, 33, -5, 8, 9, 70)]
    v = tools.permutation.map { |l| Cricket::SolidCut.cut(a, l).volume }
    v.each { |x| assert_in_delta v[0], x, 0.5 }
  end

  def test_wrong_input_gives_a_message
    open_box = Cricket::Mesh.new(box(0, 0, 0, 10, 10, 10).verts, box(0, 0, 0, 10, 10, 10).faces.first(5))
    assert_raises(CricketError) { node('solid_subtract', geometry: open_box, cutters: [box(0, 0, 0, 5, 5, 5)]) }
    assert_raises(CricketError) { node('solid_subtract', geometry: box(0, 0, 0, 5, 5, 5), cutters: []) }
    assert_raises(CricketError) { node('drill', geometry: box(0, 0, 0, 5, 5, 5), planes: []) }
  end

  # A plane that leans just a little keeps leaning.
  def test_nearly_level_planes
    [0, 0.001, 0.01, 0.04, 0.05].each do |x|
      n = Cricket::V3[x, x / 2, 1].normalize
      assert_in_delta 0, (Cricket::Frame.from_normal(Cricket::V3::O, n).z - n).length, 1e-9
    end
  end
end
