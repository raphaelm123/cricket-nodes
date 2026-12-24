# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require 'tmpdir'
ENV['CRICKET_NODES'] = File.join(Dir.mktmpdir('cricket'), 'nodes')
Minitest.after_run { FileUtils.rm_rf(File.dirname(ENV['CRICKET_NODES'])) }
require_relative '../cricket/engine'

# Flatten, graft, simplify and reverse on an input or output itself.
class PortListsTest < Minitest::Test
  include Cricket

  def go(*nodes, **more) = Evaluator.new.run(Graph.load({ 'nodes' => nodes, **more.transform_keys(&:to_s) })).tap { |r| assert_empty r.errors }
  def n(id, type, inputs = {}, lists = nil) = { 'id' => id, 'type' => type, 'inputs' => inputs, 'lists' => lists }.compact

  def test_what_each_does
    l = [[1, 2], [3], []]
    assert_equal [1, 2, 3], PortLists.apply(l, ['flatten'])
    assert_equal [[2, 1], [3], []], PortLists.apply(l, ['reverse'])
    assert_equal [3, 2, 1], PortLists.apply([1, 2, 3], ['reverse'])
    assert_equal [[1], [2]], PortLists.apply([1, 2], ['graft'])
    assert_equal [[[1], [2]], [[3]], []], PortLists.apply(l, ['graft'])
    assert_equal [1, 2], PortLists.apply([[[1]], [[2]]], ['simplify'])
    assert_equal [1, 2], PortLists.apply([[1, 2]], ['simplify'])
    assert_equal l, PortLists.apply(l, ['simplify'])
    assert_equal [], PortLists.apply([], %w[reverse simplify flatten])
    assert_equal [5], PortLists.apply(5, ['graft'])
    assert_nil PortLists.apply(nil, ['graft'])
  end

  def test_the_same_as_the_nodes
    base = [n('s', 'series', { 'count' => 12 }), n('g', 'split_every', { 'list' => '@s', 'size' => 4 })]
    a = go(*base, n('f', 'flatten', { 'list' => '@g' }), n('x', 'reverse', { 'list' => '@s' }))
    b = go(*base[0, 1], n('g', 'split_every', { 'list' => '@s', 'size' => 4 }, { "out.#{Registry['split_every'].outputs.keys[0]}" => ['flatten'] }), n('x', 'panel', { 'value' => '@s' }, { 'in.value' => ['reverse'] }))
    assert_equal a.values['f'].values[0], b.values['g'].values[0]
    assert_equal 12, b.values['g'].values[0].size
  end

  def test_graft_makes_rows
    r = go(n('a', 'series', { 'count' => 3 }), n('p', 'add', { 'a' => '@a', 'b' => 1 }, { 'in.a' => ['graft'] }))
    assert_equal [[1], [2], [3]], r.values['p'].values[0].map { |x| x.map(&:to_i) }
  end

  def test_it_stays_in_the_recipe_and_counts_as_a_change
    g = Graph.load('nodes' => [n('s', 'series', { 'count' => 3 }, { 'out.numbers' => %w[graft reverse] }.transform_keys { "out.#{Registry['series'].outputs.keys[0]}" })])
    port = "out.#{Registry['series'].outputs.keys[0]}"
    assert_equal({ port => %w[reverse graft] }, g.to_h['nodes'][0]['lists'])
    e = Evaluator.new
    assert_equal [[2], [1], [0]], e.run(g).values['s'].values[0].map { |x| x.map(&:to_i) }
    g.edit([{ 'op' => 'set', 'id' => 's', 'lists' => nil }]).then { |h| assert_equal [0, 1, 2], e.run(h).values['s'].values[0].map(&:to_i) }
    assert_match(/not one of: reverse/, assert_raises(CricketError) { g.edit([{ 'op' => 'set', 'id' => 's', 'lists' => { port => ['prune'] } }]) }.message)
    assert_match(/has no input 'nope'/, assert_raises(CricketError) { g.edit([{ 'op' => 'set', 'id' => 's', 'lists' => { 'in.nope' => ['flatten'] } }]) }.message)
    # After an update of a node a port may be gone. The recipe still opens.
    assert_nil Graph.load('nodes' => [n('s', 'series', {}, { 'in.gone' => ['flatten'] })])['s'].lists
  end

  # An own node with a switch inside another own node.
  def test_deeper
    g = Graph.load('nodes' => [n('s', 'series', { 'count' => 3 }), n('a', 'add', { 'a' => '@s', 'b' => 1 })])
    g = g.edit([{ 'op' => 'make_node', 'ids' => ['a'], 'name' => 'In' }])
    out = g['in'].spec.outputs.keys[0]
    g = g.edit([{ 'op' => 'set', 'id' => 'in', 'lists' => { "out.#{out}" => ['reverse'] } }, { 'op' => 'make_node', 'ids' => ['in'], 'name' => 'Around' }])
    r = Evaluator.new.run(g)
    assert_empty r.errors
    assert_equal [3, 2, 1], r.values['around'].values[0].map(&:to_i)
  end

  def test_on_a_node_made_of_nodes_and_on_a_script
    g = Graph.load('nodes' => [n('s', 'series', { 'count' => 4 }), n('a', 'add', { 'a' => '@s', 'b' => 10 }), n('m', 'multiply', { 'a' => '@a', 'b' => 2 }), n('p', 'panel', { 'value' => '@m' })])
    g = g.edit([{ 'op' => 'make_node', 'ids' => %w[a m], 'name' => 'Both' }])
    b = g['both']
    ins = b.spec.inputs.keys.find { |k| b.inputs[k.to_s].is_a?(Hash) }
    out = b.spec.outputs.keys[0]
    plain = Evaluator.new.run(g).values['p'].values[0].map(&:to_i)
    assert_equal [20, 22, 24, 26], plain
    [["in.#{ins}"], ["out.#{out}"]].each do |(port)|
      h = g.edit([{ 'op' => 'set', 'id' => 'both', 'lists' => { port => ['reverse'] } }])
      r = Evaluator.new.run(h)
      assert_empty r.errors
      assert_equal plain.reverse, r.values['p'].values[0].map(&:to_i), port
      assert_equal plain.reverse, r.values['both'][out].map(&:to_i), port
      assert_match(/Take Flatten/, assert_raises(CricketError) { h.edit([{ 'op' => 'unpack', 'id' => 'both' }]) }.message)
    end
    Script.write(g, 'name' => 'Count', 'code' => 'l.size', 'inputs' => [{ 'name' => 'l', 'type' => 'number', 'access' => 'list' }], 'outputs' => [{ 'name' => 'n', 'type' => 'int' }], 'values' => { 'l' => '@s' })
    Script.allow('l.size')
    h = g.edit([{ 'op' => 'set', 'id' => 'count_1', 'lists' => { 'in.l' => ['graft'] } }])
    assert_equal [1, 1, 1, 1], Evaluator.new.run(h).values['count_1'][:n]
  end
end
