# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../cricket/engine'

class MaterialTest < Minitest::Test
  include Cricket

  def n(id, type, **inputs) = { 'id' => id, 'type' => type, 'inputs' => inputs.transform_keys(&:to_s) }
  def run_it(*nodes) = Evaluator.new.run(Graph.load('name' => 't', 'nodes' => nodes))

  def test_a_preset_and_own_values
    r = run_it(n('a', 'material', name: 'Brass', colour: '#b08d57', kind: 'polished metal'),
               n('b', 'material', name: 'x|y', colour: '#102030', kind: 'own values', metal: 0.3, rough: 0.7, see_through: 40))
    assert_empty r.errors
    a = Matter.read(r.values['a'][:material])
    assert_equal ["Brass", "#b08d57", 1.0, 1.0, 0.08], a.to_a.first(5)
    b = Matter.read(r.values['b'][:material])
    assert_equal ['x y', '#102030', 0.3, 0.7], [b.name, b.hex, b.metal, b.rough]
    assert_in_delta 0.6, b.alpha, 0.005
  end

  def test_light
    r = run_it(n('a', 'material', name: 'Lamp', colour: '#ffffff', kind: 'light', light: '#fff8dc'), n('b', 'material', kind: 'glass', glow: 50_000, colour: '#ff0000'),
               n('c', 'material', kind: 'matt'))
    assert_empty r.errors
    a, b, c = %w[a b c].map { |id| Matter.read(r.values[id][:material]) }
    assert_equal [5000.0, '#fff8dc'], [a.glow, a.light]
    assert_equal [50_000.0, '#ff0000'], [b.glow, b.light]
    assert_equal 0, c.glow
    xml = Matter.enscape(a)
    assert xml.start_with?("\uFEFF<?xml"), 'as Enscape writes it'
    assert_includes xml, '<EmissiveStrength>5000.0</EmissiveStrength>'
    assert_includes xml, '<EmissiveColor>#FFF8DC</EmissiveColor>'
    require 'rexml/document'
    assert_equal 'SketchupMaterial', REXML::Document.new(xml.delete_prefix("\uFEFF")).root.name
  rescue LoadError
    skip 'no rexml'
  end

  def test_plain_colours_are_left_alone
    assert_nil Matter.read('#ff0000')
    assert_nil Matter.read('Wood_Cherry')
    assert_nil Matter.read(nil)
  end

  def test_it_reaches_an_output_and_a_shape
    r = run_it(n('m', 'material', name: 'Steel', kind: 'brushed metal'), n('b', 'box', width: 10, depth: 10, height: 10),
               n('c', 'set_colour', geometry: { from: 'b' }, colour: { from: 'm' }), n('o', 'output', geometry: { from: 'c' }, name: 'Bar', material: { from: 'm' }))
    assert_empty r.errors
    assert Matter.read(r.parts[0].material)
  end

  def test_every_preset_reads_back
    Matter::PRESETS.each { |k, (metal, rough, _)| m = Matter.read(Matter.write('', '#abcdef', metal, rough, 0)); assert_equal ['#abcdef', metal, rough], [m.name, m.metal, m.rough], k }
  end
end
