# frozen_string_literal: true

require_relative 'solid_helper'

# Follow Me and Copy Along without SketchUp. That they do the same as SketchUp's own is checked there.
class AlongTest < Minitest::Test
  include Cricket
  SQUARE = [[-20, -30], [20, -30], [20, 30], [-20, 30]].freeze
  HOLLOW = [[-15, -25], [15, -25], [15, 25], [-15, 25]].freeze

  def pts(*l) = l.map { |p| V3.new(*p) }
  def path(*l, closed: false) = Curve.new(pts(*l), closed: closed)
  def closed(l) = Curve.new(l.map { |x, y| V3.new(x, y) }, closed: true)
  def run_node(id, **given)
    spec = Registry[id]
    spec.body.call(spec.inputs.each_value.to_h { |p| [p.name, given.fetch(p.name) { Coerce.literal(p.default, p.type) }] }, Context.new)
  end

  def test_volumes_are_exact
    # Mitred corners: the middle line counts, whatever the angle.
    m = Along.follow([SQUARE], pts([0, 0, 0], [1000, 0, 0], [1000, 800, 0]))
    assert m.closed?
    assert_in_delta 40 * 60 * 1800, m.volume, 1
    tube = Along.follow([SQUARE, HOLLOW], pts([0, 0, 0], [0, 0, 500], [400, 0, 500], [400, 600, 900]))
    assert tube.closed?
    assert_in_delta ((40 * 60) - (30 * 50)) * (900 + Math.hypot(600, 400)), tube.volume, 1
    frame = Along.follow([SQUARE], pts([0, 0, 0], [1000, 0, 0], [1000, 800, 0], [0, 800, 0]), closed: true)
    assert frame.closed?
    assert_in_delta 40 * 60 * 3600, frame.volume, 1
  end

  def test_the_profile_stays_upright
    m = Along.follow([SQUARE], pts([0, 0, 0], [500, 0, 0]))
    b = m.bounds
    assert_in_delta 60, b[1].z - b[0].z, 1e-6
    assert_in_delta 40, b[1].y - b[0].y, 1e-6
  end

  def test_what_cannot_be_done_is_said
    assert_raises(CricketError) { Along.follow([SQUARE], pts([0, 0, 0], [500, 0, 0], [0, 0.1, 0])) }
    assert_raises(CricketError) { run_node('follow_me', profile: [closed(SQUARE), closed([[100, 100], [120, 100], [120, 120]])], path: path([0, 0, 0], [500, 0, 0])) }
  end

  def spots(**o) = Along.places(pts([0, 0, 0], [1000, 0, 0]), closed: false, **o).map { |x| x.o.x.round(1) }

  def test_spacing
    assert_equal [0, 333.3, 666.7, 1000], spots(by: 'number', count: 4)
    assert_equal [0, 330, 660, 990], spots(by: 'distance', distance: 330, exact: true)
    assert_equal [0, 333.3, 666.7, 1000], spots(by: 'distance', distance: 330)
    assert_equal [0, 230, 460, 690], spots(by: 'gap', distance: 130, size: 100, exact: true)
    assert_equal [0, 300, 600, 900], spots(by: 'gap', distance: 130, size: 100)
    assert_equal [100, 500, 900], spots(by: 'number', count: 3, from: 100, to: 100)
    assert_equal [0], spots(by: 'distance', distance: 3000)
  end

  def test_turning
    p = pts([0, 0, 0], [500, 0, 0], [500, 500, 300])
    road = Along.places(p, closed: false, by: 'number', each: 'corners', orientation: 'road')
    assert_in_delta 0.857, road[1].vector(V3::X).y, 0.001
    assert_in_delta 0.514, road[1].vector(V3::X).z, 0.001
    turn = Along.places(p, closed: false, by: 'number', each: 'corners', orientation: 'turn')
    assert_in_delta 1, turn[1].vector(V3::X).y, 1e-6
    assert_in_delta 1, turn[1].vector(V3::Z).z, 1e-6
    keep = Along.places(p, closed: false, by: 'number', each: 'corners', orientation: 'keep')
    assert_in_delta 1, keep[1].vector(V3::X).x, 1e-6
  end

  def test_a_closed_path_has_no_double_copy
    sq = pts([0, 0, 0], [1000, 0, 0], [1000, 1000, 0], [0, 1000, 0])
    assert_equal 8, Along.places(sq, closed: true, by: 'number', count: 8).map { |x| x.o.to_a.map { |v| v.round(3) } }.uniq.size
    assert_equal 40, Along.places(sq, closed: true, by: 'distance', distance: 100).size
    assert_equal 12, Along.places(sq, closed: true, by: 'number', count: 3, each: 'every side').size
  end
end
