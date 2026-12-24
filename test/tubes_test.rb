# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../cricket/engine'
require_relative '../cricket/geom/fabrication_pack'

class TubesTest < Minitest::Test
  include Cricket

  def v(x, y = 0, z = 0) = V3.new(x, y, z)
  def joints(lines, d, w = [0.0], **o) = Tubes.joints(lines, d, w, **o)

  # The table alone must lead a bender along the same line.
  def replay(rows, at, way, side)
    out = [at]
    rows.each do |feed, turn, bend, radius|
      at += way * feed
      out << at
      next unless bend

      side = side.rotate(way, turn)
      mid = at + (side.cross(way) * radius)
      at = mid + (at - mid).rotate(side, bend)
      way = way.rotate(side, bend)
      out << at
    end
    out
  end

  def test_the_bending_table_leads_to_the_same_shape
    rnd = Random.new(4)
    20.times do
      pts = [v(0)]
      6.times { pts << (pts[-1] + (v(rnd.rand - 0.3, rnd.rand - 0.5, rnd.rand - 0.5).normalize * (300 + (rnd.rand * 300)))) }
      mesh, _, path = Tubes.bend(Curve.new(pts), diameter: 20.0, wall: 2.0, radius: 30.0)
      assert mesh.closed?
      a, b = (pts[1] - pts[0]).normalize, (pts[2] - pts[1]).normalize
      made = replay(mesh.making.rows, pts[0], a, a.cross(b).normalize)
      assert_operator made[-1].distance(path[-1]), :<, 1e-6
      made.each { |q| assert_operator path.map { |x| x.distance(q) }.min, :<, 1e-6 }
      long = mesh.making.length
      assert_in_delta mesh.volume, long * 0.5 * 24 * Math.sin(Math::PI / 12) * ((10**2) - (8**2)), long * 2.0
    end
  end

  def test_handedness_of_the_turns
    pts = [v(0), v(500), v(500, 300), v(500, 300, 400)]
    turn = ->(q) { Tubes.bend(Curve.new(q), diameter: 20.0, wall: 0.0, radius: 40.0)[0].making.rows[1][1].round(6) }
    assert_equal(-turn.(pts), turn.(pts.map { |p| v(p.x, -p.y, p.z) }))
    mesh = Tubes.bend(Curve.new(pts), diameter: 20.0, wall: 0.0, radius: 40.0)[0]
    mirror = Xform.new([v(1), v(0, -1), v(0, 0, 1), v(0)])
    assert_equal(-turn.(pts), mesh.transform(mirror).making.rows[1][1].round(6))
  end

  def test_clear_messages
    bend = ->(pts, **o) { Tubes.bend(Curve.new(pts), **{ diameter: 20.0, wall: 2.0, radius: 60.0 }.merge(o)) }
    assert_match(/no room/, assert_raises(CricketError) { bend.([v(0), v(50), v(50, 50)]) }.message)
    assert_match(/wall/, assert_raises(CricketError) { bend.([v(0), v(500)], wall: 10.0) }.message)
    assert_match(/straight back/, assert_raises(CricketError) { bend.([v(0), v(500), v(1, 0.5)], radius: 11.0) }.message)
    assert_match(/too short/, assert_raises(CricketError) { joints([[v(0), v(10)]], [40.0]) }.message)
  end

  # Each corner of a saddle lies on the skin of the other tube.
  def test_a_saddle_touches_all_round
    [[500, 800], [1100, 800], [200, 900]].each do |x, z|
      a, b = joints([[v(0), v(2000)], [v(500), v(x, 0, z)]], [60.0, 40.0]).map(&:first)
      assert b.closed?
      assert_equal [nil, nil], a.making.wraps
      low = b.verts.first(32)
      low.each { |p| assert_in_delta 30, Math.hypot(p.y, p.z), 1e-6 }
      assert(b.verts.all? { |p| Math.hypot(p.y, p.z) > 29.99 })
    end
  end

  def test_a_mitre_shares_one_plane
    a, b = joints([[v(0), v(1000)], [v(1000), v(1000, 0, 700)]], [50.0]).map(&:first)
    [a.verts[32, 32], b.verts.first(32)].each { |l| l.each { |p| assert_in_delta 1000 - p.x, p.z, 1e-6 } }
    a, b = joints([[v(0), v(1000)], [v(1000), v(1000, 0, 700)]], [50.0], mitre: false).map(&:first)
    assert_in_delta 1025, a.verts.map(&:x).max, 0.01
    b.verts.first(32).each { |p| assert_in_delta 25, Math.hypot(p.y, p.z), 1e-6 }
  end

  def test_several_at_one_point
    ends = [v(900), v(-900, 100), v(50, 900, 200), v(0, -400, 800), v(300, 200, -900)]
    list = joints(ends.map { |e| [v(0), e] }, [60.0, 50.0, 50.0, 40.0, 30.0], [3.0])
    list.each { |m, _| assert m.closed? && m.volume.positive? }
    # No tube reaches into the space of one before it, seen along that one's length.
    solid = joints(ends.map { |e| [v(0), e] }, [60.0, 50.0, 50.0, 40.0, 30.0])
    solid.each_with_index do |(m, _), i|
      ends.first(i).each_with_index do |e, j|
        d = e.normalize
        r = [30, 25, 25, 20, 15][j]
        m.verts.first(32).each { |p| s = p.dot(d); assert (p - (d * s)).length > r - 0.01, "#{i} in #{j}" if s > r && s < e.length }
      end
    end
  end

  # Wrapped round the tube, the paper gives the cut.
  def test_the_paper_fits
    m = joints([[v(0), v(2000)], [v(500), v(900, 0, 800)]], [60.0, 40.0])[1][0]
    c = Tubes.wrap(40.0, m.making.wraps[0])
    assert_in_delta Math::PI * 40, c.points.map(&:x).max, 1e-6
    up = (v(500) - v(900, 0, 800)).normalize
    first = m.verts[0]
    round = first - v(500)
    round = (round - (up * round.dot(up))).normalize
    side = up.cross(round)
    top = m.verts.first(32).map { |p| (p - v(500)).dot(up) }.max
    c.points[1..-2].each do |q|
      a = q.x / 20
      at = v(500) + (((round * Math.cos(a)) + (side * Math.sin(a))) * 20) + (up * (top - c.points.map(&:y).max + q.y))
      assert_in_delta 30, Math.hypot(at.y, at.z), 1e-6
    end
  end

  def test_files
    made = Evaluator.new.run(Graph.load('nodes' => [
      { 'id' => 'a', 'type' => 'line', 'inputs' => { 'from' => [0, 0, 0], 'to' => [2000, 0, 0] } },
      { 'id' => 'b', 'type' => 'line', 'inputs' => { 'from' => [500, 0, 0], 'to' => [500, 0, 800] } },
      { 'id' => 't', 'type' => 'tube_joints', 'inputs' => { 'lines' => ['@a', '@b'] } },
      { 'id' => 'p', 'type' => 'polyline', 'inputs' => { 'points' => [[0, 500, 0], [600, 500, 0], [600, 900, 0]] } },
      { 'id' => 'w', 'type' => 'bent_tube', 'inputs' => { 'curve' => '@p' } }
    ]))
    assert_empty made.errors
    parts = made.values['t'][:tubes] + [made.values['w'][:tube]]
    files = FabricationPack.new([Part.new(name: 'Frame', geometry: parts)], 'x').files
    assert_equal 1, files.keys.grep(%r{\ABending/}).size, files.keys.inspect
    assert_equal 1, files.keys.grep(%r{\ATemplates/}).size
    assert(files.keys.grep(%r{\ASaw list/}).any? { |f| f.include?('48.3 x 3') })
    pack = FabricationPack.new([Part.new(name: 'Frame', geometry: parts)], 'x')
    text = pack.readme(files.keys)
    assert_match(/Bent tubes/, text)
    refute_match(/BEND_UP/, text)
    said = pack.items.map { |i| Drawings.notes(i.drawing).join(' ') }
    assert(said.any? { |s| s.include?('1 bend of 90°, R60') }, said.inspect)
    assert(said.any? { |s| s.include?('templates') })
    refute(said.any? { |s| s.include?('deep') })
    bent = made.values['w'][:length].round(1)
    assert(files.any? { |k, x| k.start_with?('Saw list/') && x.include?(Drawings.number(bent)) }, bent.to_s)
  end
end
