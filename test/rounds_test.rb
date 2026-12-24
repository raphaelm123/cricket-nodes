# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../cricket/engine'

class RoundsTest < Minitest::Test
  include Cricket

  def n(id, type, **inputs) = { 'id' => id, 'type' => type, 'inputs' => inputs.transform_keys(&:to_s) }
  def port(name, type, **o) = { 'name' => name, 'label' => name.capitalize, 'type' => type }.merge(o.transform_keys(&:to_s))

  def recipe(nodes, blocks) = Graph.load('name' => 't', 'nodes' => nodes, 'blocks' => blocks)

  GROW = { 'name' => 'Grow', 'inputs' => [{ 'name' => 'x', 'label' => 'X', 'type' => 'number' }, { 'name' => 'by', 'label' => 'By', 'type' => 'number', 'default' => 2 }],
           'outputs' => [{ 'name' => 'result', 'label' => 'Result', 'type' => 'number', 'from' => 'f.result' }],
           'nodes' => [{ 'id' => 'f', 'type' => 'formula', 'inputs' => { 'formula' => 'x * y', 'x' => { 'from' => 'in:x' }, 'y' => { 'from' => 'in:by' } } }] }.freeze

  def run_it(nodes, blocks)
    r = Evaluator.new.run(recipe(nodes, blocks))
    [r.values['l'], r.errors, r]
  end

  def test_feeds_results_back
    v, e = run_it([n('l', 'loop', node: 'Grow', times: 10, a: 1)], 'my:grow' => GROW)
    assert_empty e
    assert_equal 1024, v[:a]
    assert_equal (1..10).map { |i| 2**i }, v[:every_a]
  end

  def test_second_input_is_kept_when_nothing_goes_back_into_it
    v, = run_it([n('l', 'loop', node: 'my:grow', times: 3, a: 1, b: 5)], 'my:grow' => GROW)
    assert_equal 125, v[:a]
  end

  def test_whole_lists_go_round
    v, = run_it([n('s', 'series', start: 1, step: 1, count: 3), n('l', 'loop', node: 'grow', times: 4, a: '@s.values')], 'my:grow' => GROW)
    assert_equal [16, 32, 48], v[:a]
  end

  def test_round_number_and_two_results
    fib = { 'name' => 'Fib', 'inputs' => [port('p', 'number'), port('q', 'number'), port('round', 'int')],
            'outputs' => [port('q2', 'number', from: 'a.result'), port('sum', 'number', from: 'b.result'), port('r', 'number', from: 'c.result')],
            'nodes' => [n('a', 'formula', formula: 'x', x: { 'from' => 'in:q' }), n('b', 'formula', formula: 'x + y', x: { 'from' => 'in:p' }, y: { 'from' => 'in:q' }), n('c', 'formula', formula: 'x', x: { 'from' => 'in:round' })] }
    v, e = run_it([n('l', 'loop', node: 'Fib', times: 10, a: 0, b: 1)], 'my:fib' => fib)
    assert_empty e
    assert_equal [55, 89, 10], [v[:a], v[:b], v[:c]]
  end

  def test_geometry_goes_round
    step = { 'name' => 'Turn', 'inputs' => [port('shape', 'geometry')], 'outputs' => [port('geometry', 'geometry', from: 'm.geometry')],
             'nodes' => [n('m', 'move', geometry: { 'from' => 'in:shape' }, by: [10, 0, 0])] }
    v, e = run_it([n('b', 'box', width: 10, depth: 10, height: 10), n('l', 'loop', node: 'Turn', times: 5, a: '@b')], 'my:turn' => step)
    assert_empty e
    assert_in_delta 50, v[:a].bounds.then { |b| (b[0].x + b[1].x) / 2 }, 1e-9
    assert_equal 5, v[:every_a].size
  end

  def test_errors_say_what_to_do
    _, e = run_it([n('l', 'loop', node: 'Nope', a: 1)], 'my:grow' => GROW)
    assert_match(/Use one of: Grow/, e['l'])
    _, e = run_it([n('l', 'loop', a: 1)], {})
    assert_match(/Ctrl\+M/, e['l'])
    bad = GROW.merge('nodes' => [n('f', 'formula', formula: '1 / (x - 4)', x: { 'from' => 'in:x' })])
    _, e = run_it([n('l', 'loop', node: 'Grow', times: 9, a: 4)], 'my:grow' => bad)
    assert_match(/Round 1/, e['l'])
  end

  def test_the_definition_stays_with_the_recipe_and_its_change_counts
    g = recipe([n('l', 'loop', node: 'Grow', times: 3, a: 1)], 'my:grow' => GROW)
    assert_equal ['my:grow'], g.to_h['blocks'].keys
    eng = Evaluator.new
    assert_equal 8, eng.run(g).values['l'][:a]
    assert_equal 0, eng.run(g).computed
    changed = GROW.merge('inputs' => [GROW['inputs'][0], GROW['inputs'][1].merge('default' => 3)])
    assert_equal 27, eng.run(recipe([n('l', 'loop', node: 'Grow', times: 3, a: 1)], 'my:grow' => changed)).values['l'][:a]
  end

  def test_a_loop_inside_an_own_node
    outer = { 'name' => 'Outer', 'inputs' => [port('x', 'number')], 'outputs' => [port('y', 'any', from: 'l.a')],
              'nodes' => [n('l', 'loop', node: 'Grow', times: 2, a: { 'from' => 'in:x' })] }
    r = Evaluator.new.run(recipe([n('o', 'my:outer', x: 7)], 'my:outer' => outer, 'my:grow' => GROW))
    assert_empty r.errors
    assert_equal 28, r.values['o'][:y]
  end

  def test_a_node_that_loops_itself_is_refused
    me = { 'name' => 'Me', 'inputs' => [port('x', 'number')], 'outputs' => [port('y', 'any', from: 'l.a')], 'nodes' => [n('l', 'loop', node: 'Me', times: 2, a: { 'from' => 'in:x' })] }
    r = Evaluator.new.run(recipe([n('o', 'my:me', x: 7)], 'my:me' => me))
    refute_empty r.errors
  end

  def test_a_thousand_rounds_are_quick
    t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    v, = run_it([n('l', 'loop', node: 'Grow', times: 1000, a: 1, b: 1.001)], 'my:grow' => GROW)
    assert_in_delta 1.001**1000, v[:a], 1e-6
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - t, :<, 2
  end
end
