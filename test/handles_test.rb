# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require_relative '../cricket/engine'

# Where the handles of sliders are in the model, and what dragging them gives: core/handles.rb.
class HandlesTest < Minitest::Test
  include Cricket

  def slider(id, value, min, max, step = 1, unit = 'mm', **more)
    { 'id' => id, 'type' => 'slider', 'label' => id.capitalize, 'publish' => true, 'handle' => true, 'inputs' => { 'value' => value, 'min' => min, 'max' => max, 'step' => step, 'unit' => unit } }.merge(more.transform_keys(&:to_s))
  end

  def node(id, type, **inputs) = { 'id' => id, 'type' => type, 'inputs' => inputs.transform_keys(&:to_s) }
  def graph(*nodes) = Graph.load('name' => 'T', 'nodes' => nodes)
  def finder(g) = Handles::Finder.new(g)

  # An example with a handle for every size.
  def example(name)
    g = Graph.load(JSON.parse(File.read(Dir[File.join(ROOT, 'examples', "#{name}*.json")][0], encoding: 'UTF-8')))
    g.nodes.each_value { |n| n.handle = true if n.type == 'slider' && n.publish && Handles.get(n, 'unit') == 'mm' }
    g
  end

  def assert_at(point, other, text = nil) = point.zip(other.to_a).each { |a, b| assert_in_delta a, b, 1e-6, text }

  def box(**more)
    graph(slider('width', 600, 100, 2000, 10), slider('depth', 400, 100, 2000, 10), slider('height', 300, 50, 2000, 10, 'mm', **more),
          node('b', 'box', width: '@width', depth: '@depth', height: '@height'), node('o', 'output', geometry: '@b', name: 'Box'))
  end

  # A plate with rounded corners and a hole: none of these sizes is an outer side.
  def plate(**more)
    graph(slider('radius', 20, 0, 50), slider('hole', 30, 5, 60), slider('thick', 18, 3, 40, 0.5),
          node('r', 'rectangle', width: 400, height: 300, corner_radius: '@radius'), node('c', 'circle', radius: '@hole'),
          node('s', 'extrude', curve: '@r', holes: '@c', height: '@thick'), node('m', 'output', geometry: '@s', name: 'Plate'), *more.values)
  end

  def test_the_sides_of_a_box
    w, d, h = finder(box).all
    assert_equal %w[width depth height], [w, d, h].map(&:id)
    assert_equal %i[side side side], [w, d, h].map(&:kind)
    assert_at [300, 0, 150], w.at
    assert_at [1, 0, 0], w.way
    assert_in_delta 0.5, w.rate, 1e-9, 'a box that stands in the middle grows on both sides'
    assert_in_delta 0.5, d.rate, 1e-9
    assert_in_delta 1, h.rate, 1e-9
    assert_equal 840, w.dragged(600, 120)
    assert_equal 100, w.dragged(600, -5000), 'not below its smallest'
    assert_at [420, 0, 150], w.place(840)
    low, high = w.box(840)
    assert_at [-420, -200, 0], low
    assert_at [420, 200, 300], high
  end

  # What was asked for: sizes inside the shape too.
  def test_sizes_that_move_no_outer_side
    r, hole, thick = finder(plate).all
    assert_equal %i[point point side], [r, hole, thick].map(&:kind)
    assert_in_delta 1, r.rate, 1e-6
    assert_in_delta 1, hole.rate, 1e-6
    assert_in_delta 30, Math.hypot(hole.at.x, hole.at.y), 1e-6, 'on the rim of the hole'
    g = plate
    g['radius'].inputs['value'] = 35
    moved = finder(g).handle('radius')
    assert_at r.place(35).to_a, moved.at, 'the handle goes where the shape goes'
  end

  def test_a_board_inside_a_shelf
    f = finder(example('39'))
    f.all.each { |h| assert_in_delta 1, h.rate, 0.01, h.label }
    assert_equal ['Width', 'Height', 'Depth', 'Board thickness'], f.all.map(&:label)
    assert_equal :point, f.handle('thick').kind
  end

  def test_the_handle_stays_on_the_shape_in_the_examples
    { '19' => %w[side point], '06' => %w[side point], '31' => %w[point] }.each do |name, kinds|
      g = example(name)
      found = finder(g).all
      assert_equal kinds.sort, found.map { |h| h.kind.to_s }.uniq.sort, name
      found.each do |h|
        v = h.snap(h.value + ((h.max - h.min) * (h.value > (h.min + h.max) / 2.0 ? -0.03 : 0.03)))
        other = g.dup
        Handles.set(other[h.id], v)
        back = finder(other).renew(other, [h]).first or next
        assert_operator back.at.distance(h.place(v)), :<, [(h.place(v) - h.at).length * 0.1, 0.01].max, "#{name} #{h.label}" if h.kind == :side
      end
    end
  end

  # In the example the handle of the hole is on its own edge, also after other sizes have changed.
  def test_the_hole_of_the_cut_plate
    raw = JSON.parse(File.read(Dir[File.join(ROOT, 'examples', '19*.json')][0], encoding: 'UTF-8'))
    [[70, 8, 320], [70, 6, 400], [90, 8, 320]].each do |bore, bolts, wide|
      g = Graph.load(raw)
      g['bore'].inputs['value'] = bore
      g['bolts'].inputs['value'] = bolts
      g['wide'].inputs['value'] = wide
      h = finder(g).handle('bore')
      assert_in_delta bore / 2.0, Math.hypot(h.at.x, h.at.y), 0.01
      assert_in_delta 0.5, h.rate, 1e-3
    end
  end

  def test_after_a_change_the_handles_follow
    g = box
    f = finder(g)
    old = f.all
    g['width'].inputs['value'] = 1000
    now = f.renew(g, old)
    assert_equal old.map(&:id), now.map(&:id)
    assert_equal 1000, now[0].value
    assert_at [500, 0, 150], now[0].at
    assert_at [0, 200, 150], now[1].at
    g['width'].handle = nil
    assert_equal %w[depth height], f.renew(g, now).map(&:id)
    p = plate
    f = finder(p)
    old = f.all
    p['thick'].inputs['value'] = 25
    now = f.renew(p, old)
    assert_equal 3, now.size
    assert_in_delta 25, now[2].at.z, 1e-6
  end

  def test_who_gets_one
    ids = ->(g) { Handles.sliders(g).map(&:id) }
    assert_equal %w[width depth height], ids.(box)
    assert_equal %w[width depth], ids.(box(handle: nil)), 'only when it is switched on'
    assert_equal %w[width depth height], ids.(box(publish: false)), 'it need not be in Entity Info'
    g = box(show_when: { 'node' => 'width', 'above' => 1000 })
    assert_equal %w[width depth], ids.(g), 'not while Entity Info hides it'
    g['width'].inputs['value'] = 1200
    assert_equal %w[width depth height], ids.(g)
  end

  # An angle moves nothing along a straight line. Its handle goes along the bend.
  def test_an_angle_goes_along_a_bend
    g = graph(slider('turn', 30, 0, 180, 5, 'deg'), node('b', 'box', plane: [500, 0, 0]), node('t', 'rotate', geometry: '@b', angle: '@turn'), node('o', 'output', geometry: '@t'))
    h = finder(g).handle('turn')
    assert_equal :bend, h.kind
    far = Math.hypot(h.at.x, h.at.y)
    h.path.each { |v, p| assert_in_delta far, Math.hypot(p.x, p.y), 1e-6, v }
    assert_equal h.path.map(&:first).sort, h.path.map(&:first)
    assert_at h.at.to_a, h.place(30)
    a = ->(p) { Math.atan2(p.y, p.x) * 180 / Math::PI }
    assert_in_delta 60, (a.(h.place(90)) - a.(h.at)) % 360, 1.0
    assert_equal 45, h.snap(46.8)
  end

  # Dragged further, it goes along the same bend, and the handle stays on the shape.
  def test_a_bend_after_a_change
    g = graph(slider('turn', 30, 0, 180, 5, 'deg'), node('b', 'box', plane: [500, 0, 0]), node('t', 'rotate', geometry: '@b', angle: '@turn'), node('o', 'output', geometry: '@t'))
    f = finder(g)
    h = f.handle('turn')
    g['turn'].inputs['value'] = 95
    now = f.renew(g, [h])[0]
    assert_equal 95, now.value
    assert_in_delta 0, now.at.distance(finder(g).tap { |x| x.now }.send(:follow, h.spot, finder(g).now)), 1e-6
    assert_includes now.path.map(&:first), 95
    h.path = h.path.first(3)
    assert_empty f.renew(g, [h]), 'only a part of the bend: the rest is looked for'
  end

  # A bar with 8 sides that has only 5 at small angles: the corner that was followed is not there any more.
  def test_a_shape_that_loses_corners_while_it_turns
    g = graph(slider('turn', 90, 0, 180, 5, 'deg'), node('n', 'formula', formula: 'floor(min(x, 25) / 25) * 3 + 5', x: '@turn'), node('p', 'polygon', plane: [500, 0, 0], radius: 40, sides: '@n'),
              node('e', 'extrude', curve: '@p', height: 100), node('t', 'rotate', geometry: '@e', angle: '@turn'), node('o', 'output', geometry: '@t'))
    f = finder(g)
    h = f.handle('turn')
    assert_equal :bend, h.kind
    g['turn'].inputs['value'] = 10
    now = f.renew(g, [h])
    assert_equal [10], now.map(&:value)
    assert_at h.place(10).to_a, now[0].at, 'on the bend it had'
  end

  def test_a_place_that_somebody_chose
    g = plate
    f = finder(g)
    list = f.spots('radius')
    assert_operator list.size, :>, 8
    spot = list.max_by { |s| [s.at.x, s.at.y, s.at.z] }
    link = JSON.parse(JSON.generate(f.link(spot)))
    g = g.edit([{ 'op' => 'set', 'id' => 'radius', 'handle' => link }])
    g = Graph.load(JSON.parse(g.to_json))
    h = finder(g).handle('radius')
    assert_equal :point, h.kind
    assert_at spot.at.to_a.map { |c| c.round(4) }, h.at.to_a.map { |c| c.round(4) }
    # It is still that point when other sizes have changed.
    g['thick'].inputs['value'] = 30
    g['hole'].inputs['value'] = 50
    assert_in_delta spot.at.x, finder(g).handle('radius').at.x, 1e-3
    # When the part is gone, Cricket finds a place itself.
    g['m'].inputs['name'] = 'Other'
    assert_equal :point, finder(g).handle('radius').kind
  end

  # The middle hole of a plate: its centre goes with the slider that moves it.
  def test_the_centre_of_a_hole_can_carry_one
    g = graph(slider('across', 50, 0, 120), node('r', 'rectangle', width: 400, height: 300), node('p', 'point', x: '@across'), node('c', 'circle', plane: '@p', radius: 20),
              node('s', 'extrude', curve: '@r', holes: '@c', height: 10), node('o', 'output', geometry: '@s', name: 'Plate'))
    f = finder(g)
    centre = f.spots('across').find { |s| s.mark.kind == 'centre' }
    g['across'].handle = f.link(centre)
    h = finder(g).handle('across')
    assert_at [1, 0, 0], h.way
    assert_in_delta 1, h.rate, 1e-6
    assert_in_delta 50, h.at.x, 1e-6
  end

  # The number of shelves: the place jumps, and every step on the way is a value.
  def test_a_number_of_things
    g = graph(slider('count', 4, 1, 10, 1, ''), node('n', 'series', count: '@count', step: 300), node('p', 'point', x: '@n'), node('b', 'box', plane: '@p', width: 50, depth: 50, height: 700), node('o', 'output', geometry: '@b'))
    h = finder(g).handle('count')
    assert_equal :side, h.kind
    assert_in_delta 300, h.rate, 1e-6
    assert_equal 6, h.dragged(4, 640)
    assert_equal 10, h.dragged(4, 99_999)
  end

  def test_typing
    set = ->(v, **more) { n = graph(slider('a', 18, 9, 30, 1, more.fetch(:unit, 'mm')))['a']; Handles.set(n, v); n.inputs.values_at('value', 'min', 'max') }
    assert_equal [17.5, 9, 30], set.(17.5)
    assert_equal [44.2, 9, 45], set.(44.2), 'a length goes past its end'
    assert_equal [5, 5, 30], set.(5.0)
    assert_equal [30, 9, 30], set.(300, unit: ''), 'a number of things does not'
    assert_equal [9, 9, 30], set.(-4, unit: 'deg')
  end

  def test_in_the_recipe
    link = { 'part' => 'Plate', 'piece' => 0, 'kind' => 'corner', 'low' => [0, 0, 0], 'high' => [1, 1, 1], 'at' => [0, 0, 0] }
    [true, link].each { |v| assert_equal v, Graph.load(JSON.parse(box(handle: v).to_json))['height'].handle }
    [nil, false, 'yes', 3, { 'part' => 'x' }].each { |v| assert_nil box(handle: v)['height'].handle, 'a wrong one is left out when a recipe is opened' }
    g = box.edit([{ 'op' => 'set', 'id' => 'width', 'handle' => nil }])
    assert_nil g['width'].handle
    refute g['width'].to_h.key?('handle')
    assert_equal true, g.edit([{ 'op' => 'set', 'id' => 'width', 'handle' => true }])['width'].handle
    assert_match(/only a slider/, assert_raises(CricketError) { g.edit([{ 'op' => 'set', 'id' => 'b', 'handle' => true }]) }.message)
    assert_match(/true or null/, assert_raises(CricketError) { g.edit([{ 'op' => 'set', 'id' => 'width', 'handle' => 'left' }]) }.message)
  end

  def test_a_recipe_that_takes_too_long
    f = finder(graph(slider('a', 5, 1, 10), node('b', 'box', width: '@a'), node('o', 'output', geometry: '@b')))
    f.instance_variable_get(:@evaluator).define_singleton_method(:run) { |*, **| sleep 20 }
    was = Handles::PATIENCE
    Handles.send(:remove_const, :PATIENCE)
    Handles.const_set(:PATIENCE, 0.2)
    assert_match(/too long/, assert_raises(CricketError) { f.now }.message)
    assert_nil f.handle('a')
    assert_match(/too long/, f.why['a'])
  ensure
    Handles.send(:remove_const, :PATIENCE)
    Handles.const_set(:PATIENCE, was)
  end

  def test_nothing_to_hold_on_to
    assert_empty finder(graph(slider('a', 5, 1, 10))).all
    f = finder(graph(slider('a', 5, 1, 10), node('b', 'box'), node('o', 'output', geometry: '@b')))
    assert_nil f.handle('a')
    assert_empty f.spots('a')
  end
end
