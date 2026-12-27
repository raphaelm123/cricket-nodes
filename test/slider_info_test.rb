# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require_relative '../cricket/engine'

# A slider in Entity Info, as a slider or as a box to type in: core/slider_info.rb.
class SliderInfoTest < Minitest::Test
  include Cricket

  def graph(inputs = {}, **more)
    Graph.load('name' => 'T', 'nodes' => [{ 'id' => 'a', 'type' => 'slider', 'label' => 'Board', 'publish' => true, 'inputs' => { 'value' => 18, 'min' => 9, 'max' => 30, 'step' => 1 }.merge(inputs) }.merge(more.transform_keys(&:to_s))])
  end

  def widget(inputs = {}, **more) = SliderInfo.widget(graph(inputs, **more)['a'])

  def test_a_slider_stays_as_it_was
    assert_equal({ widgetType: 'slider', valueType: 'int', label: 'Board', minValue: 9, maxValue: 30, step: 1 }, widget)
    assert_equal({ widgetType: 'slider', valueType: 'int', label: 'Board (mm)', minValue: 9, maxValue: 30, step: 2 }, widget({ 'unit' => 'mm', 'step' => 2 }))
    assert_equal({ widgetType: 'slider', valueType: 'float', label: 'Board', minValue: 0.0, maxValue: 1.0, step: 0.001 }, widget({ 'min' => 0, 'max' => 1, 'step' => 0.001 }))
  end

  def test_a_size_takes_decimals_and_a_count_does_not
    size = graph({ 'unit' => 'mm' }, number_box: true)['a']
    assert_equal({ widgetType: 'text', valueType: 'float', label: 'Board (mm)', minValue: 9.0, maxValue: 10_000_000.0, step: 1.0 }, SliderInfo.widget(size))
    assert_same true, SliderInfo.value(size).is_a?(Float), 'SketchUp gets the kind of number that the box is made for'
    count = graph({}, number_box: true)['a']
    assert_equal({ widgetType: 'text', valueType: 'int', label: 'Board', minValue: 9, maxValue: 30 }, SliderInfo.widget(count))
    assert_same true, SliderInfo.value(count).is_a?(Integer)
    assert_equal 'float', widget({ 'step' => 0.25 }, number_box: true)[:valueType]
  end

  def test_a_typed_size_arrives_and_a_whole_one_stays_whole
    { 17.5 => 17.5, 18.0 => 18 }.each do |typed, out|
      r = Evaluator.new.run(graph({ 'value' => typed, 'unit' => 'mm' }, number_box: true), Context.new)
      assert_equal out, r.values['a'][:value]
      assert_instance_of out.class, r.values['a'][:value]
    end
  end

  def test_a_range_the_wrong_way_round
    w = widget({ 'min' => 30, 'max' => 9 }, number_box: true)
    assert_equal [9, 30], w.values_at(:minValue, :maxValue)
  end

  # Without a maxValue SketchUp's box stops at 99.99, so there is always one.
  def test_only_a_length_goes_past_the_maximum
    [[{ 'unit' => 'mm' }, true, 45], [{ 'unit' => 'deg' }, true, 30], [{}, true, 30], [{ 'unit' => 'mm' }, false, 30], [{ 'unit' => 'mm', 'step' => 0.001 }, true, 30]].each do |inputs, box, max|
      n = graph(inputs, number_box: box)['a']
      assert_equal max == 45 ? 10_000_000 : 30, SliderInfo.widget(n)[:maxValue], inputs.inspect
      SliderInfo.widen(n, 44.2)
      assert_equal max, n.inputs['max'], inputs.inspect
      SliderInfo.widen(n, 12)
      assert_equal max, n.inputs['max'], 'a smaller value leaves it'
    end
    n = graph({ 'min' => 30, 'max' => 9, 'unit' => 'mm' }, number_box: true)['a']
    SliderInfo.widen(n, 40)
    assert_equal [40, 9], n.inputs.values_at('min', 'max')
  end

  def test_too_fine_for_the_box
    [{ 'step' => 0.001 }, { 'min' => 0.125 }, { 'max' => 1.005 }].each do |fine|
      g = graph(fine, number_box: true)
      assert_equal 'slider', SliderInfo.widget(g['a'])[:widgetType], fine.inspect
      assert_match(/stays a slider/, Report.build(g, Evaluator.new.run(g, Context.new))[:nodes]['a'][:warning])
      assert_nil Report.build(g = graph(fine), Evaluator.new.run(g, Context.new))[:nodes]['a'][:warning]
    end
    [{ 'step' => 0.01 }, { 'step' => 0.1, 'max' => 12_345.67 }, { 'step' => 0.07 }].each { |ok| assert_equal 'text', widget(ok, number_box: true)[:widgetType], ok.inspect }
  end

  def test_it_is_kept_in_the_recipe_and_can_be_edited
    g = graph.edit([{ 'op' => 'set', 'id' => 'a', 'number_box' => true }])
    assert_equal true, g.to_h['nodes'][0]['number_box']
    assert_equal true, Graph.load(g.to_json)['a'].number_box
    refute g.edit([{ 'op' => 'set', 'id' => 'a', 'number_box' => false }]).to_h['nodes'][0].key?('number_box')
    refute graph.to_h['nodes'][0].key?('number_box')
  end

  def test_only_a_slider_can_be_a_box
    g = Graph.load('name' => 'T', 'nodes' => [{ 'id' => 't', 'type' => 'toggle', 'number_box' => true, 'inputs' => {} }])
    assert_nil g['t'].number_box, 'opening a recipe leaves it out'
    e = assert_raises(CricketError) { g.edit([{ 'op' => 'set', 'id' => 't', 'number_box' => true }]) }
    assert_match(/only a slider/, e.message)
  end

  def test_the_examples_with_boxes
    found = Dir[File.join(__dir__, '../cricket/examples/*.json')].flat_map do |f|
      g = Graph.load(File.read(f, encoding: 'UTF-8'))
      g.nodes.each_value.select(&:number_box).each { |n| assert n.publish && SliderInfo.box?(n), "#{File.basename(f)}: #{n.title}" }.map(&:title)
    end
    assert_includes found, 'Board thickness'
  end
end
