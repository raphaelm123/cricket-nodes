# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../cricket/engine'

class ReadyMadeTest < Minitest::Test
  include Cricket

  BOX = { 'id' => 'b', 'type' => 'box', 'inputs' => { 'width' => 100, 'depth' => 200, 'height' => 300 } }.freeze
  GALLERIES = { 'ready_formula' => ['formula', ReadyMade::SUMS], 'ready_numbers' => ['pattern', ReadyMade::PATTERNS],
                'ready_curve' => ['shape', ReadyMade::CURVES], 'ready_surface' => ['shape', ReadyMade::SURFACES],
                'ready_reshape' => ['how', ReadyMade::SHAPERS] }.freeze

  def out(type, inputs, port = nil, extra: [BOX])
    r = Evaluator.new.run(Graph.load('nodes' => extra + [{ 'id' => 'n', 'type' => type, 'inputs' => inputs }]))
    raise CricketError, r.errors['n'] if r.errors['n']

    r.values['n'][port || Registry.nodes[type].outputs.keys.first]
  end

  def sum(name, *nums) = out('ready_formula', { 'formula' => name, **%w[a b c d].zip(nums).to_h.compact })

  def test_sums_people_can_check_by_hand
    { ['diagonal of a rectangle', 300, 400] => 500, ['height of a slope', 1000, 45] => 1000, ['length of a slope', 1000, 60] => 2000,
      ['angle of a slope', 500, 500] => 45, ['slope in percent', 45] => 100, ['third side of a triangle', 300, 400, 90] => 500,
      ['angle in a triangle', 500, 400, 300] => 90, ['length round a circle', 100] => 314.159, ['diameter from the length round', 314.159] => 100,
      ['length of an arc', 1000, 180] => 3141.593, ['chord of an arc', 500, 180] => 1000, ['radius of an arch', 2000, 1000] => 1000,
      ['height of an arch', 2000, 1000] => 1000, ['side of a polygon', 500, 6] => 500, ['radius of a polygon', 500, 6] => 500,
      ['area of a triangle', 300, 400, 500] => 60_000, ['area of a circle', 200] => 31_415.927, ['litres in a box', 1000, 1000, 1000] => 1000,
      ['weight', 1_000_000, 7850] => 7.85, ['number of steps', 2800, 180] => 16, ['number of gaps', 3000, 100, 0] => 30,
      ['percent of', 20, 150] => 30, ['how many percent', 30, 150] => 20, ['add percent', 100, 10] => 110, ['inches to mm', 2] => 50.8,
      ['mm to inches', 25.4] => 1, ['feet and inches to mm', 1, 2] => 355.6, ['metres to mm', 1.5] => 1500, ['mm² to m²', 1_000_000] => 1,
      ['mm³ to m³', 1_000_000_000] => 1 }.each { |(name, *nums), want| assert_in_delta want, sum(name, *nums), want.abs * 1e-5, name }
  end

  def test_every_choice_works_with_the_numbers_it_suggests
    GALLERIES.each do |type, (port, gallery)|
      gallery.names.each do |name|
        v = [out(type, { port => name, **(type == 'ready_reshape' ? { 'geometry' => '@b' } : {}) })].flatten
        refute_empty v, name
        nums = v.flat_map { |x| x.is_a?(Numeric) ? x : FrameTools.points_of(x).flat_map(&:to_a) }
        assert nums.any? && nums.all?(&:finite?), "#{type}: #{name}"
        assert v.all?(&:closed?), "#{name} opens the box" if type == 'ready_reshape'
      end
    end
  end

  def test_every_choice_says_what_it_does_and_has_a_picture
    GALLERIES.each_value do |_, gallery|
      gallery.specs.each { |s| assert s.values.none?(&:nil?), s.inspect[0, 120] if s.is_a?(Hash) }
      gallery.names.each { |n| refute_empty gallery[n].note.to_s, n; refute_empty gallery[n].path.to_s, n }
    end
  end

  def test_numbers_that_make_no_sense_give_a_message
    assert_raises(CricketError) { sum('angle in a triangle', 5000, 1, 1) }
    assert_raises(CricketError) { sum('no such formula') }
  end

  def test_measuring
    s = %w[width depth height].map { |k| out('size_of', { 'geometry' => '@b' }, k.to_sym) }
    assert_equal [100, 200, 300], s.map(&:round)
    line = { 'id' => 'l', 'type' => 'line', 'inputs' => { 'from' => [0, 0, 0], 'to' => [1000, 0, 0] } }
    over = { 'id' => 'm', 'type' => 'line', 'inputs' => { 'from' => [500, -300, 80], 'to' => [500, 300, 80] } }
    assert_in_delta 750, out('point_at_length', { 'curve' => '@l', 'distance' => 250, 'from' => 'end' }, extra: [line]).x
    assert_in_delta 80, out('curve_gap', { 'a' => '@l', 'b' => '@m' }, :distance, extra: [line, over])
    assert_in_delta 400, out('closest_on_curve', { 'curve' => '@l', 'point' => [300, 400, 0] }, :distance, extra: [line])
    assert_in_delta 5, out('slope_of', { 'of' => '@s' }, :percent, extra: [{ 'id' => 's', 'type' => 'line', 'inputs' => { 'from' => [0, 0, 0], 'to' => [2000, 0, 100] } }])
    assert_in_delta 30, out('height_of', { 'point' => [10, 20, 30] })
    through = { 'id' => 'h', 'type' => 'line', 'inputs' => { 'from' => [-500, 7, 150], 'to' => [500, 7, 150] } }
    assert_equal 2, out('line_hits', { 'line' => '@h', 'shape' => '@b' }, extra: [BOX, through]).size
    assert_equal 'Height: 1250 mm, yes', out('text_with_numbers', { 'text' => 'Height: {a} mm, {b}', 'a' => 1250.04, 'b' => true }).to_s
  end

  # A box has only eight points; it used to come out as a broken wedge.
  def test_a_plain_box_bends_smoothly_and_stays_closed
    line = { 'id' => 'l', 'type' => 'arc_3_points', 'inputs' => { 'start' => [0, 0, 0], 'through' => [300, 0, 700], 'end' => [1000, 0, 1000] } }
    { 'twist' => { 'angle' => 180 }, 'bend' => { 'angle' => 90 }, 'taper' => { 'bulge' => 0.4 }, 'displace' => { 'amount' => 20, 'scale' => 200 },
      'bend_along_curve' => { 'curve' => '@l' } }.each do |type, more|
      m = out(type, { 'geometry' => '@b', **more }, extra: [BOX, line])
      assert m.closed?, type
      assert_operator m.verts.size, :>, 60, type
      assert_operator m.soften, :>, 0, type
      # Twisting keeps the volume, and bending does so about the middle.
      assert_in_delta 6_000_000, m.volume, 200_000, type if %w[twist bend].include?(type)
      assert_equal 8, out(type, { 'geometry' => '@b', 'divide' => 0, **more }, extra: [BOX, line]).verts.size, type
    end
  end
end
