# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require_relative '../cricket/engine'
require_relative '../cricket/geom/fabrication_pack'

# Moulds, hot wire, sewing patterns, assembly steps, drilling templates, stickers and STEP.
class MakingMoreTest < Minitest::Test
  include Cricket

  def go(type, pre = [], **i) # => outputs
    nodes = pre + [{ 'id' => 'x', 'type' => type, 'inputs' => i.transform_keys(&:to_s) }]
    @r = Evaluator.new.run(Graph.load('nodes' => nodes))
    assert_empty @r.errors
    @r.values['x']
  end

  def fails(type, pre = [], **i)
    Evaluator.new.run(Graph.load('nodes' => pre + [{ 'id' => 'x', 'type' => type, 'inputs' => i.transform_keys(&:to_s) }])).errors['x']
  end

  def n(id, type, **i) = { 'id' => id, 'type' => type, 'inputs' => i.transform_keys(&:to_s) }
  BOX = [{ 'id' => 's', 'type' => 'box', 'inputs' => { 'width' => 80, 'depth' => 50, 'height' => 40 } }].freeze

  def test_a_mould_leaves_the_shape
    ball = [n('s', 'sphere', radius: 50)]
    [{}, { pull: [1, 0, 0] }, { pull: [1, 2, 3] }].each do |o|
      m = go('mould', ball, shape: '@s', pins: false, **o)
      shape = @r.values['s'].values[0]
      assert_empty m[:stuck]
      assert m[:lower].closed? && m[:upper].closed?
      lo, hi = m[:lower].bounds
      next unless o.empty?

      block = 140.0 * 140 * 140
      assert_in_delta block, m[:lower].volume + m[:upper].volume + shape.volume, block * 1e-3
      assert_operator hi.z, :<, 1
      assert_operator lo.z, :<, -69
    end
    m = go('mould', ball, shape: '@s', auto: false, split: 0.8, shrink: 2)
    refute_empty m[:stuck]
    assert_match(/stuck/, @r.warnings['x'][0])
    assert_in_delta @r.values['s'].values[0].volume * (1.02**3) / 1e6, m[:volume], 1e-3
    assert_match(/gaps/, fails('mould', [n('a', 'rectangle'), n('s', 'fill', curve: '@a')], shape: '@s')) if Registry['fill']
  end

  # Pins and holes: the closed halves never share space, and a pin fills most of its hole.
  def test_pins_fit
    m = go('mould', BOX, shape: '@s', slack: 0.3)
    b = go('mould', BOX, shape: '@s', pins: false)
    pins = m[:lower].volume - b[:lower].volume
    holes = b[:upper].volume - m[:upper].volume
    assert_operator pins, :>, 100
    assert_operator holes, :>, pins
    assert_operator holes, :<, pins * 1.4
  end

  def test_the_wire_goes_through_both_outlines
    pre = [n('a', 'ellipse', radius_x: 100, radius_y: 20), n('b0', 'ellipse', radius_x: 60, radius_y: 12), n('b', 'move', geometry: '@b0', by: [10, 5, 400])]
    skip 'no ellipse' unless Registry['ellipse']
    w = go('hot_wire', pre, left: '@a', right: '@b', kerf: 0, room: 80, lead: 0)
    assert w[:shape].closed?
    a, b = @r.values.values_at('a', 'b').map { |h| h.values[0] }
    w[:left_path].points.zip(w[:right_path].points).each do |p, q|
      assert_in_delta(-80, p.z, 1e-6)
      assert_in_delta 480, q.z, 1e-6
      at = ->(z) { p + ((q - p) * ((z - p.z) / (q.z - p.z))) }
      assert_operator at.(0).distance(a.closest(at.(0)).then { |c| c.is_a?(V3) ? c : a.at(Array(c)[0]) }), :<, 0.2
      assert_operator at.(400).distance(b.closest(at.(400)).then { |c| c.is_a?(V3) ? c : b.at(Array(c)[0]) }), :<, 0.2
    end
    assert_match(/same plane/, fails('hot_wire', pre, left: '@a', right: '@b0'))
    pack = FabricationPack.new([Part.new(name: 'Wing', geometry: [w[:shape]])], 'x')
    assert_equal 1, pack.files.keys.grep(%r{\AHot wire/.*csv}).size
  end

  def test_the_seam
    s = go('fabric_pattern', [n('a', 'rectangle', width: 600, height: 300)], pieces: '@a', seam: 10, spacing: 100, notch: 4)
    assert_in_delta 620 * 320, s[:cut][0].area.abs, 1
    marks = s[:notches].flatten
    assert_equal (5 * 2) + (2 * 2), marks.size
    marks.each do |m|
      p, q = m.points
      assert_in_delta 10, [p.x.abs - 300, p.y.abs - 150].max, 1e-6
      assert_in_delta 6, [q.x.abs - 300, q.y.abs - 150].max, 1e-6
    end
  end

  def test_steps
    pre = [n('s', 'box', width: 100, depth: 100, height: 20), n('l', 'series', count: 4, step: 20), n('m', 'move', geometry: '@s', by: '@l')]
    r = go('assembly_steps', pre, parts: '@m', step: 3)
    assert_equal [2, 1, 4], [r[:done].size, r[:now].size, r[:steps]]
    assert_equal 'Step 3 of 4', r[:text]
    assert_equal [1, 2, 3, 4], r[:row].map { |l| l.count { |g| !g.is_a?(Curve) } }
    assert_equal 0, go('assembly_steps', pre, parts: '@m', step: 0)[:now].size
    down = go('assembly_steps', pre + [n('v', 'reverse', list: '@m')], parts: '@v', step: 1, order: 'bottom up')
    low = (down[:now][0].is_a?(Instance) ? FrameTools.bake(down[:now][0]) : down[:now]).flat_map(&:verts).map(&:z).min
    assert_in_delta 200, low, 1e-6
  end

  def test_the_template_is_drilled_where_the_holes_are
    at = [[-30, -10, 40], [-10, -15, 40]]
    r = go('drill_jig', BOX, part: '@s', plane: { 'origin' => [0, 0, 40], 'normal' => [0, 0, 1] }, holes: at, diameter: [5, 8])
    jig = r[:jig]
    assert jig.closed?
    skin = SolidCut::Skin.new(jig)
    at.each_with_index do |(x, y), k|
      radius = [2.6, 4.1][k]
      refute skin.inside?(V3.new(x, y, 45))
      assert skin.inside?(V3.new(x + radius + 0.3, y + 0.1, 45))
      refute skin.inside?(V3.new(x + radius - 0.3, y + 0.1, 45))
    end
    part = @r.values['s'].values[0]
    assert_nil(SolidCut.combine(jig, part, :overlap)) # it does not cut into the part
    assert_match(/outside/, fails('drill_jig', BOX, part: '@s', plane: { 'origin' => [0, 0, 40], 'normal' => [0, 0, 1] }, holes: [[300, 0, 40]]))
  end

  def test_stickers
    parts = [Part.new(name: 'A & B <side>', geometry: [Solids.box(Frame.new, 0, 600, 0, 300, 0, 18)] * 30, material: 'Oak')]
    f = FabricationPack.new(parts, 'Table', { 'files' => %w[stickers] }).files.select { |k, _| k.start_with?('Stickers/') }
    assert_equal 2, f.size
    assert_equal 30, f.values.sum { |s| s.scan('<path').size }
    assert_includes f.values[0], 'A &amp; B &lt;side&gt;'
    assert_raises(CricketError) { QR.make('x' * 200) }
    # The example from the standard: 'mask 5, level M' must give this row of 15 bits.
    assert_equal '100000011001110', QR.info_bits(5)
  end

  # Every STEP line refers to lines that exist, and a round hole is a true cylinder.
  def test_step
    hole = Curve.circle(Frame.new(V3.new(50, 50, 0)), 10, 48)
    m = Solids.prism([V3.new(0, 0), V3.new(100, 0), V3.new(100, 100), V3.new(0, 100)], [hole.points], V3.new(0, 0, 20), soften: 30)
    t = StepFile.new(m, 'Plate').text
    assert t.start_with?('ISO-10303-21;')
    made = t.scan(/^#(\d+)\s*=/).flatten
    assert_equal made.uniq.size, made.size
    assert_empty t.scan(/#(\d+)/).flatten.uniq - made
    assert_equal 1, t.scan('CYLINDRICAL_SURFACE').size
  end
end
