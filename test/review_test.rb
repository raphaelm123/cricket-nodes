# frozen_string_literal: true

require_relative 'solid_helper'

# What a review of the test version found. Each test failed before.
class ReviewTest < Minitest::Test
  include SolidHelper

  def teardown = Compiled.use(true)

  def ways
    [false, true].each do |yes|
      Compiled.use(yes)
      next if yes && !Compiled.on?

      yield(yes ? 'compiled' : 'ruby')
    end
  end

  def ring(shift)
    Curve.new(Array.new(720) { |i| t = (i * 0.5) + (i.odd? ? shift : 0); V3[100 * Math.cos(t * Math::PI / 180), 100 * Math.sin(t * Math::PI / 180), 0] }, closed: true)
  end

  def kind(c) = PartsList::Kind.new(c, nil, nil, 0.1)

  def test_nearly_round_parts_are_not_all_the_same
    ways do |how|
      assert_nil kind(ring(0)).send(:fits, kind(ring(0.3)), 1), how
      refute_nil kind(ring(0)).onto(kind(ring(0))), how
      turned = ring(0).transform(Frame.new(V3[5, 6, 7], V3[1, 2, 0], V3[-2, 1, 0]).to_xform)
      refute_nil kind(ring(0)).onto(kind(turned)), how
    end
  end

  def test_open_and_closed_with_the_same_corners_differ
    pts = [[0, 0, 0], [100, 0, 0], [100, 100, 0], [0, 100, 0]].map { |p| V3[*p] }
    ways { |how| assert_nil kind(Curve.new(pts, closed: false)).onto(kind(Curve.new(pts, closed: true))), how }
  end

  # The other tests compare with Ruby and would also pass when nothing compiled ran.
  def test_the_compiled_steps_really_answer
    skip Compiled.reason unless Compiled.on?

    box = ->(x) { Solids.prism([[0, 0], [100, 0], [100, 100], [0, 100]].map { |a, b| V3[a + x, b + x, x] }, [], V3[0, 0, 50]).outward }
    assert Compiled.combine(box.(0), box.(20), :join)
    k = kind(box.(0))
    assert_equal 2, Compiled.fits(k.send(:numbers), k.send(:numbers), 0, 1, 1, 0.1).size
    assert_equal 1, Compiled.outlines(k.corners.flat_map(&:to_a), [V3[0, 0, 1]]).size
    seen = 0
    was = Compiled.method(:carve)
    Compiled.define_singleton_method(:carve) { |*a| was.call(*a).tap { |r| seen += 1 if r } }
    SolidNodes.drill(box.(0), [Frame.from_normal(V3[50, 50, 0], V3[0, 0, 1])], { diameter: 10.0, depth: 0.0, both: false, sink: 0.0, shape: 'cone', sink_depth: 0.0, sides: 16 })
    assert_operator seen, :>, 0
  ensure
    Compiled.define_singleton_method(:carve, was) if was
  end

  def chain(n) = { 'nodes' => (0...n).to_a.reverse.map { |i| { 'id' => "n#{i}", 'type' => i.zero? ? 'slider' : 'formula', 'inputs' => i.zero? ? { 'value' => 1 } : { 'formula' => 'x + 1', 'x' => { 'from' => "n#{i - 1}" } } } } }

  def test_a_very_long_chain
    g = Graph.load(chain(3202))
    assert_equal %w[n0 n1 n2], g.order.first(3)
    r = Evaluator.new(budget: 60).run(g)
    assert_empty r.errors
    assert_in_delta 3202 - 1 + 1, r.values['n3201'].values.first, 0
  end

  def test_a_loop_is_still_named
    g = chain(4)
    g['nodes'].last['type'] = 'formula'
    g['nodes'].last['inputs'] = { 'formula' => 'x', 'x' => { 'from' => 'n3' } }
    e = assert_raises(CricketError) { Graph.load(g).order }
    assert_match(/form a loop: n\d > n\d > n\d > n\d > n\d/, e.message)
  end

  def test_what_claude_does_not_see_comes_back
    table = { 'rows' => [%w[Name Price], ['A', 3]] }
    node = ->(data, name) { { 'id' => 't', 'type' => 'table_file', 'inputs' => { 'data' => data, 'name' => name } } }
    recipe = ->(d, n) { { 'nodes' => [node.(d, n)], 'blocks' => { 'my_x' => { 'name' => 'X', 'inputs' => [], 'outputs' => [], 'nodes' => [node.(d, n)] } } } }
    old = Struct.new(:nodes, :blocks) { def [](id) = nodes[id] }
    load = lambda do |h|
      nodes = h['nodes'].to_h { |n| [n['id'], Struct.new(:id, :type, :inputs, :label).new(n['id'], n['type'], n['inputs'])] }
      old.new(nodes, h['blocks'])
    end
    back = Kept.restore(load.(recipe.(table, 'a.xlsx')), load.(recipe.('(kept: a table)', '(kept: the name of the file)')))
    [back['t'].inputs, back.blocks['my_x']['nodes'][0]['inputs']].each { |i| assert_equal({ 'data' => table, 'name' => 'a.xlsx' }, i) }
  end

  def test_the_label_of_a_picture_comes_back
    load = ->(label) { Graph.load('nodes' => [{ 'id' => 'p', 'type' => 'picture', 'label' => label, 'inputs' => {} }]) }
    assert_equal 'Mine', Kept.restore(load.('Mine'), load.('(kept: the label of the picture)'))['p'].label
    assert_equal 'New', Kept.restore(load.('Mine'), load.('New'))['p'].label
  end

  def test_the_compiled_file_has_its_version_in_its_name
    skip unless Compiled.file

    assert_equal [File.basename(Compiled.file)], Dir.children(File.join(Cricket::ROOT, 'bin'))
    assert Compiled.on?, Compiled.reason
    assert_includes File.read(File.join(__dir__, '../compiled/build.bat')), "set \"N=#{Compiled::VERSION}\""
  end

  def test_files_do_not_miss_a_part
    out = ->(id, from) { { 'id' => id, 'type' => 'output', 'inputs' => { 'geometry' => { 'from' => from }, 'name' => id } } }
    make = lambda do |formula|
      g = Graph.load('nodes' => [{ 'id' => 'b', 'type' => 'box', 'inputs' => {} }, { 'id' => 'f', 'type' => 'formula', 'inputs' => { 'formula' => formula } },
                                 { 'id' => 'c', 'type' => 'box', 'inputs' => { 'width' => { 'from' => 'f.result' } } }, out.('good', 'b.mesh'), out.('bad', 'c.mesh')])
      [g, Evaluator.new.run(g)]
    end
    assert_nil Draft.complete!(*make.('5'))
    g, r = make.('nonsense(')
    assert_equal 1, r.parts.size
    assert_match(/Bad would be missing/, assert_raises(CricketError) { Draft.complete!(g, r) }.message)
  end

  # Summaries of results that did not change are not made again, and say the same.
  def test_reports_remember_what_did_not_change
    recipe = ->(w) { { 'nodes' => [{ 'id' => 'w', 'type' => 'slider', 'inputs' => { 'value' => w } }, { 'id' => 'a', 'type' => 'box', 'inputs' => { 'width' => { 'from' => 'w.value' } } }, { 'id' => 'b', 'type' => 'box', 'inputs' => {} }, { 'id' => 'p', 'type' => 'panel', 'inputs' => { 'value' => { 'from' => 'w.value' } } }] } }
    known = {}.compare_by_identity
    ev = Evaluator.new
    look = ->(w) { g = Graph.load(recipe.(w)); r = ev.run(g); [Report.build(g, r, known: known), Report.build(g, r)] }
    first = look.(50)[0]
    [60, 50, 60].each do |w|
      quick, slow = look.(w)
      assert_equal slow, quick
      assert_same first[:nodes]['b'][:outputs], quick[:nodes]['b'][:outputs]
      assert_equal 4, known.size
    end
  end
end
