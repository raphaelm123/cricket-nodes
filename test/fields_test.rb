# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../cricket/engine'

# Every result is compared with the volume worked out by hand.
class FieldsTest < Minitest::Test
  include Cricket

  def run_nodes(nodes) = Evaluator.new.run(Graph.load('nodes' => nodes.map { |id, type, inputs| { 'id' => id, 'type' => type, 'inputs' => inputs || {} } }))

  # The volume of the last node turned into a solid.
  def volume(*nodes, resolution: 40, within: 0.03, of:)
    r = run_nodes(nodes + [['m', 'field_mesh', { 'field' => "@#{nodes.last[0]}", 'resolution' => resolution }]])
    assert_equal({}, r.errors)
    m = r.values['m'][:mesh]
    assert m.closed?, 'the solid is closed'
    assert_in_epsilon of, m.volume, within
    m
  end

  BOX = ['b', 'box', { 'width' => 300, 'depth' => 200, 'height' => 400 }].freeze
  PI = Math::PI
  def ball(r) = 4 / 3.0 * PI * (r**3)

  def test_simple_shapes
    m = volume(['f', 'field_box', { 'plane' => [10, 20, 30], 'size' => [300, 200, 400] }], of: 24e6)
    assert_in_delta 10 + 150, m.bounds[1].x, 1
    volume(['f', 'field_box', { 'size' => [200, 200, 200], 'rounding' => 100 }], of: ball(100))
    volume(['f', 'field_ball', { 'radius' => 100 }], of: ball(100))
    volume(['p', 'plane', { 'origin' => [50, 0, 0], 'normal' => [1, 1, 1] }], ['f', 'field_cylinder', { 'plane' => '@p', 'radius' => 60, 'height' => 200 }], of: PI * 3600 * 200)
    m = volume(['f', 'field_cylinder', { 'radius' => 100, 'height' => 50 }], of: PI * 1e4 * 50)
    assert_in_delta 0, m.bounds[0].z, 0.5
    volume(['c', 'line', { 'from' => [0, 0, 0], 'to' => [300, 100, 50] }], ['f', 'field_bar', { 'curve' => '@c', 'radius' => 40 }],
           of: (PI * 1600 * Math.sqrt(102_500)) + ball(40))
    volume(['f', 'field_formula', { 'formula' => 'sqrt(x^2 + y^2 + z^2) - a', 'a' => 90 }], of: ball(90))
  end

  def test_solids_are_taken_as_they_are
    m = volume(BOX, ['f', 'field_blend', { 'shapes' => '@b' }], of: 24e6, within: 0.01)
    assert_in_delta 400, m.bounds[1].z, 0.5
  end

  def test_cut_join_and_share
    volume(BOX, ['t', 'field_ball', { 'centre' => [0, 0, 400], 'radius' => 80 }], ['f', 'field_cut', { 'shape' => '@b', 'tools' => '@t' }], of: 24e6 - (ball(80) / 2), within: 0.01)
    volume(BOX, ['t', 'field_ball', { 'centre' => [0, 0, 400], 'radius' => 80 }], ['f', 'field_blend', { 'shapes' => ['@b', '@t'], 'blend' => 0 }], of: 24e6 + (ball(80) / 2), within: 0.01)
    volume(BOX, ['t', 'field_ball', { 'centre' => [0, 0, 400], 'radius' => 80 }], ['f', 'field_common', { 'shapes' => ['@b', '@t'] }], of: ball(80) / 2)
  end

  def test_a_blend_only_adds
    v = [0, 60].map do |k|
      r = run_nodes([BOX, ['t', 'field_ball', { 'centre' => [0, 0, 460], 'radius' => 80 }], ['f', 'field_blend', { 'shapes' => ['@b', '@t'], 'blend' => k }], ['m', 'field_mesh', { 'field' => '@f' }]])
      r.values['m'][:mesh].volume
    end
    assert_operator v[1], :>, v[0] * 1.002
  end

  def test_walls_and_offsets
    volume(BOX, ['f', 'field_shell', { 'shape' => '@b', 'thickness' => 30 }], of: 24e6 - (240 * 140 * 340), resolution: 50)
    grown = 24e6 + (2 * 20 * ((300 * 200) + (300 * 400) + (200 * 400))) + (PI * 400 * 900) + ball(20)
    volume(BOX, ['f', 'field_offset', { 'shape' => '@b', 'by' => 20 }], of: grown, within: 0.01)
    volume(BOX, ['f', 'field_offset', { 'shape' => '@b', 'by' => -30 }], of: 240 * 140 * 340)
    volume(['c', 'line', { 'from' => [0, 0, 0], 'to' => [300, 0, 0] }], ['f', 'field_offset', { 'shape' => '@c', 'by' => 40 }], of: (PI * 1600 * 300) + ball(40))
  end

  def test_morph_passes_through_the_middle
    a = ['a', 'field_ball', { 'radius' => 60 }]
    volume(a, ['b', 'field_ball', { 'radius' => 100 }], ['f', 'field_morph', { 'a' => '@a', 'b' => '@b', 'amount' => 0.5 }], of: ball(80))
  end

  def test_filling
    cell = 100
    bars = (3 * PI * 100 * cell) - (8 * Math.sqrt(2) * 1000) # three crossing cylinders of radius 10 per cell
    volume(['b', 'field_box', { 'size' => [200, 200, 200] }], ['f', 'field_fill', { 'shape' => '@b', 'kind' => 'bars', 'cell' => cell, 'wall' => 20 }], of: 8 * bars, resolution: 60, within: 0.08)
    Field::LATTICES.each do |k|
      v = [[0, nil], [12, nil], [0, [0, 0, 0]]].map do |skin, near|
        r = run_nodes([['b', 'field_ball', { 'radius' => 100 }], ['f', 'field_fill', { 'shape' => '@b', 'kind' => k, 'cell' => 80, 'wall' => 14, 'skin' => skin, 'near' => near, 'wall_near' => 40, 'reach' => 150 }], ['m', 'field_mesh', { 'field' => '@f', 'resolution' => 36 }]])
        assert_equal({}, r.errors)
        assert r.values['m'][:mesh].closed?, k
        r.values['m'][:mesh].volume
      end
      assert_operator v[1], :>, v[0], "#{k}: a skin adds material"
      assert_operator v[2], :>, v[0], "#{k}: thicker walls add material"
      assert_operator v.max, :<, ball(100)
    end
  end

  def test_edges_are_crisp
    box = Field.box(Frame.from_normal(V3::O, V3.new(1, 2, 3)), V3.new(200, 120, 80), 0.0)
    m = box.solid(44)[0]
    assert m.closed?
    assert_in_delta 1, m.volume / 1_920_000, 0.001
    off = m.verts.map { |p| box.at(p.x, p.y, p.z, 99).abs }
    assert_operator off.count { |d| d > 0.2 }, :<, off.size / 50
    mesh = Field.mesh(m).solid(44)[0]
    assert_in_delta 1, mesh.volume / 1_920_000, 0.005
  end

  def test_see_through_output
    part = ->(**i) { run_nodes([['b', 'box', {}], ['c', 'colour_by', { 'geometry' => ['@b'], 'values' => [1] }], ['o', 'output', { 'geometry' => '@c.geometry', 'material' => '#112233', **i.transform_keys(&:to_s) }]]).values['o'][:part] }
    assert_equal '#112233', part.().material
    see = part.(see_through: 60)
    assert_equal '#11223366', see.material
    assert_match(/\A#\h{8}\z/, see.geometry[0].color)
  end

  def test_wrap_bridges_gaps
    balls = [['a', 'field_ball', { 'radius' => 100 }], ['b', 'field_ball', { 'centre' => [230, 0, 0], 'radius' => 100 }]]
    wrap = ->(gap, by) { run_nodes(balls + [['w', 'field_wrap', { 'shapes' => ['@a', '@b'], 'gap' => gap, 'distance' => by }], ['m', 'field_mesh', { 'field' => '@w', 'resolution' => 40 }]]).values['m'][:mesh] }
    neck = ->(m) { m.verts.select { |p| (p.x - 115).abs < 8 }.map { |p| Math.hypot(p.y, p.z) }.max }
    assert_nil neck.(wrap.(20, 0))
    assert_in_delta 63.6, neck.(wrap.(200, 0)), 6 # half the gap rolls along both balls
    m = wrap.(200, 20)
    assert m.closed?
    assert_in_delta 470, m.bounds[1].x - m.bounds[0].x, 3
  end

  def test_crumbs_are_dropped
    nodes = ->(on) { [['a', 'field_ball', { 'radius' => 100 }], ['b', 'field_ball', { 'centre' => [160, 0, 0], 'radius' => 8 }], ['f', 'field_blend', { 'shapes' => ['@a', '@b'], 'blend' => 0 }], ['m', 'field_mesh', { 'field' => '@f', 'resolution' => 50, 'drop_crumbs' => on }]] }
    off, on = [false, true].map { |v| run_nodes(nodes.(v)).values['m'][:mesh] }
    assert_in_delta 168, off.bounds[1].x, 2
    assert_in_delta 100, on.bounds[1].x, 1
    assert on.closed?
  end

  def test_what_cannot_be_done_is_explained
    r = run_nodes([['l', 'field_lattice'], ['m', 'field_mesh', { 'field' => '@l' }], ['b', 'field_ball', { 'radius' => 50 }], ['far', 'field_ball', { 'centre' => [900, 0, 0] }],
                   ['c', 'field_common', { 'shapes' => ['@b', '@far'] }], ['gone', 'field_cut', { 'shape' => '@b', 'tools' => '@big' }], ['big', 'field_ball', { 'radius' => 80 }], ['none', 'field_mesh', { 'field' => '@gone' }],
                   ['mv', 'thicken', { 'geometry' => '@b' }]])
    assert_match(/goes on for ever/, r.errors['m'])
    assert_match(/do not meet/, r.errors['c'])
    assert_match(/Nothing is left/, r.errors['none'])
    assert_match(/Field to solid/, r.errors['mv'])
  end

  # The points of the mesh lie on the true shape, not just near it.
  def test_mesh_lies_on_the_shape
    m = run_nodes([['b', 'field_ball', { 'radius' => 100 }], ['m', 'field_mesh', { 'field' => '@b', 'resolution' => 30 }]]).values['m'][:mesh]
    assert m.closed?
    off = m.verts.map { |v| (v.length - 100).abs }
    assert_operator off.sum / off.size, :<, 0.02
    b = run_nodes([['b', 'field_box', { 'size' => [100, 80, 60] }], ['m', 'field_mesh', { 'field' => '@b', 'resolution' => 23 }]]).values['m'][:mesh]
    assert b.closed?
    [100, 80, 60].zip(b.bounds[0].to_a, b.bounds[1].to_a) { |s, lo, hi| assert_in_delta s, hi - lo, 0.05 }
    assert_in_delta 480_000, b.volume, 500
  end

  def test_smooth_shape
    bumpy = lambda do |size|
      run_nodes([['b', 'field_box', { 'size' => [200, 200, 200] }], ['t', 'field_ball', { 'centre' => [0, 0, 200], 'radius' => 12 }], ['u', 'field_blend', { 'shapes' => ['@b', '@t'], 'blend' => 0 }],
                 ['s', 'field_smooth', { 'shape' => '@u', 'size' => size }], ['m', 'field_mesh', { 'field' => '@s', 'resolution' => 40 }]])
    end
    r = bumpy.(0)
    assert_empty r.errors
    sharp = r.values['m'][:mesh]
    r = bumpy.(60)
    assert_empty r.errors
    soft = r.values['m'][:mesh]
    assert soft.closed?
    # Corners and the bump go, the size of the box stays.
    far = lambda do |m|
      mid = (m.bounds[0] + m.bounds[1]) * 0.5
      m.verts.map { |v| (v - mid).length }.max
    end
    assert_operator far.(soft), :<, far.(sharp) - 5
    assert_in_delta 200, soft.bounds[1].x - soft.bounds[0].x, 12
  end
end
