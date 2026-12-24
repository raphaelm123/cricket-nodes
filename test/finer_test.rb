# frozen_string_literal: true

require 'json'
require 'minitest/autorun'
require_relative '../cricket/engine'

class FinerTest < Minitest::Test
  include Cricket

  def graph(*nodes) = Graph.load('nodes' => nodes.map { |id, type, inputs| { 'id' => id, 'type' => type, 'inputs' => inputs } })

  def pack(graph, files, export: nil)
    r = Evaluator.new.run(graph)
    assert_empty r.errors
    k = export ? r.values[export][:file] : FabricationPack.new(r.parts, 'x')
    k.update('files' => files)
    [k, Finer.shapes(graph, Context.new, export: export)]
  end

  def test_round_parts_get_more_sides_and_flat_ones_stay
    g = graph(['c', 'cylinder', { 'radius' => 20, 'height' => 50 }], ['h', 'cylinder', { 'radius' => 20, 'height' => 60, 'sides' => 6 }],
              ['o', 'output', { 'geometry' => '@c', 'name' => 'Peg' }], ['p', 'output', { 'geometry' => '@h', 'name' => 'Nut' }])
    k, fine = pack(g, %w[print])
    assert k.finer?
    assert_equal 2, k.refine(fine)
    peg, nut = %w[Peg Nut].map { |n| k.items.find { |i| i.name == n } }
    assert_equal 96, k.solid(peg).verts.size / 2
    assert_equal 6, k.solid(nut).verts.size / 2, 'six sides are meant'
    assert_operator k.solid(peg).volume, :>, peg.drawing.geometry.volume
    assert_operator k.files['3D print/1 Peg.stl'].size, :>, 96 * 2 * 50
    assert_empty k.told
    refute Finer.on?, 'only while the shapes are made'
  end

  def test_a_shape_that_changes_is_left_as_it_was
    # Something stands on every corner of the circle: in smaller steps there would be more of them.
    g = graph(['c', 'circle', { 'radius' => 200, 'segments' => 24 }], ['d', 'explode_curve', { 'curve' => '@c' }], ['b', 'sphere', { 'radius' => 10 }], ['m', 'place', { 'shape' => '@b', 'planes' => '@d.points' }],
              ['o', 'output', { 'geometry' => '@m', 'name' => 'Ball' }])
    k, fine = pack(g, %w[print])
    assert_equal 24, k.items[0].count
    assert_equal 0, k.refine(fine)
    assert_same k.items[0].drawing.geometry, k.solid(k.items[0])
    k.files
    assert_match(/Saved as in the model, not finer: 1 Ball/, k.told.join)
  end

  def test_export_node
    g = graph(['s', 'sphere', { 'radius' => 30 }], ['w', 'how_made', { 'parts' => '@s', 'way' => '3D print', 'name' => 'Knob' }], ['x', 'export', { 'made' => '@w', 'step' => true, 'pdf' => false, 'layout' => false }])
    k, fine = pack(g, %w[step print], export: 'x')
    assert_equal 1, k.refine(fine)
    assert_equal 2, k.files.find { |n, _| n.end_with?('.step') }[1].scan('ADVANCED_FACE').size
    k.update('finer' => false)
    refute k.finer?
  end

  def test_what_stays_coarse_on_purpose
    more = ->(id, port, v) { Finer.more(id, Registry[id].inputs[port], v) }
    assert_equal 4, more.('pipe', :sides, 4)
    assert_equal 36, more.('pipe', :sides, 12), 'the default is round'
    assert_equal 1, more.('round_edges', :segments, 1), 'a chamfer'
    assert_equal 12, more.('round_edges', :segments, 4)
    assert_equal 0, more.('arc', :segments, 0)
    Finer::ROUND.each { |id, ports| ports.each { |p| assert Registry[id].inputs.key?(p), "#{id}.#{p}" } }
  end

  def test_the_model_is_not_touched_by_an_error
    g = graph(['s', 'sphere', { 'radius' => 30 }], ['o', 'output', { 'geometry' => '@s', 'name' => 'A' }])
    k, = pack(g, %w[print])
    assert_equal 0, k.refine(nil)
    assert_match(/could not be worked out/, k.tap(&:files).told.join)
  end
end
