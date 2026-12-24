# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../cricket/engine'
require_relative '../cricket/geom/step_file'

# Round shapes in STEP files. The volumes were compared with a CAD kernel by hand; here the kinds of faces are counted.
class StepTest < Minitest::Test
  include Cricket

  def make(type, **inputs)
    line = inputs.delete(:line)
    nodes = [{ 'id' => 'n', 'type' => type, 'inputs' => inputs.transform_keys(&:to_s) }]
    nodes.unshift('id' => 'l', 'type' => 'polyline', 'inputs' => { 'points' => line }) if line
    r = Evaluator.new.run(Graph.load('nodes' => nodes))
    assert_empty r.errors
    r.values['n'].values.flatten.compact.find { |x| x.is_a?(Mesh) }
  end

  def kinds(mesh)
    text = StepFile.new(mesh, 'x').text
    ids = text.scan(/^#(\d+)=(\w+)\(/).to_h
    faces = text.scan(/ADVANCED_FACE\('',\([^)]*\),#(\d+),/).map { |s,| ids[s] }.tally
    # Every edge belongs to two faces, once in each direction.
    used = text.scan(/ORIENTED_EDGE\('',\*,\*,(#\d+),(\.[TF]\.)\)/)
    assert used.group_by(&:first).values.all? { |l| l.map(&:last).sort == ['.F.', '.T.'] }, 'the faces do not close'
    faces
  end

  def turned(points, **o) = make('revolve', line: points, profile: '@l', **o)
  def arc(z, from, to, r = 20) = (0..8).map { |i| t = (from + ((to - from) * i / 8.0)) * Math::PI / 180; [r * Math.cos(t), 0, z + (r * Math.sin(t))] }

  def test_balls
    assert_equal({ 'SPHERICAL_SURFACE' => 2 }, kinds(make('sphere', radius: 50)))
    assert_equal({ 'SPHERICAL_SURFACE' => 2 }, kinds(make('sphere', radius: 50, sides: 25)))
    assert_equal({ 'SPHERICAL_SURFACE' => 2 }, kinds(make('geodesic_sphere', radius: 50)))
    assert_equal({ 'SPHERICAL_SURFACE' => 2 }, kinds(make('sphere', radius: 50).transform(Xform.rotate(V3::O, V3[1, 2, 3].normalize, 37))))
    assert_equal({ 'SPHERICAL_SURFACE' => 4, 'CYLINDRICAL_SURFACE' => 2 }, kinds(turned(arc(0, -90, 0) + arc(60, 0, 90))))
  end

  def test_rings_and_bends
    assert_equal({ 'TOROIDAL_SURFACE' => 4 }, kinds(make('torus', radius: 100, tube_radius: 20)))
    bent = make('bent_tube', line: [[0, 0, 0], [300, 0, 0], [300, 200, 0], [300, 200, 250]], curve: '@l', diameter: 30, wall: 2, radius: 60)
    assert_equal({ 'CYLINDRICAL_SURFACE' => 12, 'TOROIDAL_SURFACE' => 8, 'PLANE' => 2 }, kinds(bent))
  end

  def test_turned_shapes
    vase = (0..20).map { |i| [40 + (15 * Math.sin(i * 10 / 35.0)), 0, i * 10] }
    assert_equal({ 'PLANE' => 2, 'SURFACE_OF_REVOLUTION' => 2 }, kinds(turned([[0, 0, 0]] + vase + [[0, 0, 200]])))
    assert_equal({ 'PLANE' => 4, 'SURFACE_OF_REVOLUTION' => 1 }, kinds(turned([[0, 0, 0]] + vase + [[0, 0, 200]], angle: 90)))
    assert_equal({ 'PLANE' => 1, 'CONICAL_SURFACE' => 2 }, kinds(make('cone', radius: 50, height: 100, top_radius: 0)))
  end

  def test_rounded_box
    r = Evaluator.new.run(Graph.load('nodes' => [{ 'id' => 'b', 'type' => 'box', 'inputs' => {} }, { 'id' => 'r', 'type' => 'round_edges', 'inputs' => { Registry['round_edges'].inputs.keys[0].to_s => '@b', 'radius' => 10, 'segments' => 5 } }]))
    m = r.values['r'].values.flatten.find { |x| x.is_a?(Mesh) }
    assert_equal({ 'PLANE' => 6, 'CYLINDRICAL_SURFACE' => 12, 'SPHERICAL_SURFACE' => 8 }, kinds(m))
  end

  def test_flat_shapes_stay_flat
    assert_equal({ 'PLANE' => 6 }, kinds(make('box')))
  end
end
