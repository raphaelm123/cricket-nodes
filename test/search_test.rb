# frozen_string_literal: true

require_relative 'solid_helper'
require_relative '../cricket/core/search'

class SearchTest < Minitest::Test
  include SolidHelper

  def slider(id, value, min, max, step = 1, **more) = { id: id, type: 'slider', publish: true, inputs: { value: value, min: min, max: max, step: step } }.merge(more)
  def toggle(id, value) = { id: id, type: 'toggle', publish: true, inputs: { value: value } }
  def choice(id, value, options) = { id: id, type: 'choice', publish: true, inputs: { value: value, options: options } }
  def formula(id, text, **wires) = { id: id, type: 'formula', inputs: { formula: text, **wires } }
  def goal(value = '@f', **more) = { id: 'goal', type: 'goal', inputs: { value: value, **more } }
  def recipe(*nodes) = Graph.load('nodes' => nodes)

  def search(graph, tries = 500, **opts)
    s = Search.new(graph, budget: { tries: tries }, **opts)
    s.work(1) until s.done?
    s
  end

  # How many of these seeds find a score this good.
  def found(graph, tries, good, seeds = 1..3)
    seeds.count { |k| b = search(graph, tries, seed: k).best; b[:allowed] && b[:score] <= good }
  end

  def sphere(step: 0.1) = recipe(slider('x', 4, -5, 5, step), slider('y', -4, -5, 5, step), slider('z', 5, -5, 5, step),
                                 formula('f', '(x-1.3)^2 + (y+0.7)^2 + (z-2)^2 + 7', x: '@x', y: '@y', z: '@z'), goal)

  # ---- the node ------------------------------------------------------------

  def test_goal_node
    o = node('goal', value: [3, 4, 5])
    assert_equal [12, true, 12, 0], o.values_at(:score, :allowed, :value, :broken)
    assert_equal(-4.0, node('goal', value: [3, 4, 5], combine: 'average', aim: 'largest')[:score])
    assert_equal 5, node('goal', value: [3, [4, 5]], combine: 'largest')[:value]
    assert_equal 7, node('goal', value: 3, combine: 'smallest', aim: 'target', target: 10)[:score]
    o = node('goal', value: 3, must: [true, false, [false]])
    assert_equal [false, 2], o.values_at(:allowed, :broken)
    assert_raises(CricketError) { node('goal', value: []) }
    assert_raises(CricketError) { node('goal', value: [1e308, 1e308]) }
  end

  # ---- finding known answers -----------------------------------------------

  def test_sphere
    s = search(sphere, 250)
    assert_equal({ 'x' => 1.3, 'y' => -0.7, 'z' => 2.0 }, s.best[:values])
    assert_in_delta 7, s.best[:value]
    assert_equal 3, found(sphere, 250, 7.0001)
  end

  def test_rosenbrock
    g = recipe(slider('x', -1.5, -2, 2, 0.01), slider('y', 1.8, -2, 2, 0.01), formula('f', '100*(y-x*x)^2 + (1-x)^2', x: '@x', y: '@y'), goal)
    assert_operator found(g, 800, 0.01), :>=, 2
  end

  def test_rastrigin
    f = '20 + (x-0.6)^2 - 10*cos(360*(x-0.6)) + (y+1.4)^2 - 10*cos(360*(y+1.4))'
    g = recipe(slider('x', 4.6, -5, 5, 0.05), slider('y', 3.6, -5, 5, 0.05), formula('f', f, x: '@x', y: '@y'), goal)
    assert_operator found(g, 900, 0.6), :>=, 2
  end

  # Least x + 2y with xy >= 1200: x = 49 to 50, y = 24 to 25, on whole steps 98.
  def test_limit_with_a_known_optimum
    g = recipe(slider('x', 118, 1, 120), slider('y', 110, 1, 120), formula('f', 'x + 2*y', x: '@x', y: '@y'),
               formula('ok', 'x*y >= 1200', x: '@x', y: '@y'), goal(must: ['@ok']))
    exact = (1..120).to_a.product((1..120).to_a).select { |x, y| x * y >= 1200 }.map { |x, y| x + (2 * y) }.min
    assert_operator found(g, 400, exact + 1), :>=, 2
    b = search(g, 300).best
    assert_operator b[:values]['x'] * b[:values]['y'], :>=, 1200
  end

  # A silo with two cones: the least sheet for 100 cubic metres has wall, roof and funnel all 0.894 of the radius high, 108.136 square metres.
  def silo(limit)
    recipe(slider('w', 2.4, 2, 9, 0.05), slider('h', 21, 0.5, 24, 0.05), slider('a', 5.5, 0.2, 6, 0.05), slider('b', 1.2, 0.2, 6, 0.05),
           formula('v', 'pi*(x/2)^2 * (y + (a+b)/3)', x: '@w', y: '@h', a: '@a', b: '@b'),
           formula('f', 'pi*x/2 * (2*y + hypot(x/2, a) + hypot(x/2, b))', x: '@w', y: '@h', a: '@a', b: '@b'), *limit, goal(must: '@ok'))
  end

  def test_silo_in_few_tries
    [{ id: 'ok', type: 'compare', inputs: { a: '@v', b: 100, op: '>=' } }, formula('ok', '100 <= x', x: '@v')].each do |limit|
      assert_operator found(silo([limit]), 200, 108.136 * 1.01, 1..2), :>=, 1
    end
    s = search(silo([formula('ok', 'if(x >= 100, 1, 0)', x: '@v')]), 500) # here nobody can tell how far off it is
    assert_operator s.best[:score], :<, 108.136 * 1.08
  end

  def test_how_far_a_limit_is_from_breaking
    spare = lambda do |inputs, type = 'formula'|
      g = recipe(slider('x', 7, 0, 10), { id: 'ok', type: type, inputs: inputs }, goal('@x', must: ['@ok']))
      search(g, 1).send(:ledger).best.spare
    end
    assert_equal [4], spare.({ formula: 'x > 3', x: '@x' })
    assert_equal [-6], spare.({ formula: '2*x <= y + 1', x: '@x', y: 7 })
    assert_equal [-3], spare.({ a: '@x', b: 4, op: '<' }, 'compare')
    assert_equal [2, 1], spare.({ formula: 'x > 5 and (x + 1) <= 9', x: '@x' })
    assert_equal [5, 3], spare.({ a: '@x', b: [2, 4], op: '>=' }, 'compare')
    [{ formula: 'x > 3 or x < 1', x: '@x' }, { formula: 'if(x > 3, 1, 0)', x: '@x' }, { formula: 'x == 7', x: '@x' }, { formula: '1 < x < 9', x: '@x' }].each { |i| assert_equal [], spare.(i) }
    assert_equal [], spare.({ a: '@x', b: 7, op: '=' }, 'compare')
  end

  # From a start that breaks three limits, into a small allowed region (0.7% of all settings).
  def test_finds_its_way_to_the_allowed_designs
    near = ->(id, at) { formula("ok_#{id}", "abs(x-#{at}) <= 9", x: "@#{id}") }
    g = recipe(slider('x', 0, 0, 100), slider('y', 0, 0, 100), slider('z', 0, 0, 100), near.('x', 30), near.('y', 60), near.('z', 80),
               formula('f', 'abs(x-34) + abs(y-60) + abs(z-85)', x: '@x', y: '@y', z: '@z'), goal(must: %w[@ok_x @ok_y @ok_z]))
    s = search(g, 400)
    refute s.start[:allowed]
    assert_equal [0, true], s.best.values_at(:score, :allowed)
    assert_equal 3, found(g, 400, 2)
  end

  def test_mixed_controls
    g = recipe(slider('x', 90, 0, 100), choice('shape', 'round', %w[round square star flat]), toggle('hollow', false), slider('y', 3, 0, 40, 0.5),
               formula('f', '(c-2)^2 + if(d, 0, 3) + ((x-30-10*c)/20)^2 + ((y-12.5)/8)^2', x: '@x', y: '@y', c: '@shape.index', d: '@hollow'), goal)
    b = search(g, 400).best
    assert_equal({ 'x' => 50, 'shape' => 'star', 'hollow' => true, 'y' => 12.5 }, b[:values])
    assert_equal 2, found(g, 400, 0.01, 2..3)
  end

  # Of all boxes with 6 square metres of skin, the cube holds most.
  def test_box_of_largest_volume
    g = recipe(slider('a', 300, 100, 3000, 20), slider('b', 2000, 100, 3000, 20), slider('h', 150, 100, 3000, 20),
               { id: 'box', type: 'box', inputs: { width: '@a', depth: '@b', height: '@h' } }, { id: 'size', type: 'mesh_info', inputs: { mesh: '@box' } },
               { id: 'ok', type: 'compare', inputs: { a: '@size.area', b: 6_000_000.001, op: '<=' } }, goal('@size.volume', aim: 'largest', must: '@ok'))
    s = search(g, 250)
    assert_operator s.best[:value], :>=, 0.985e9
    assert_operator s.best[:value], :<=, 1e9 + 1
    s.best[:values].each_value { |v| assert_in_delta 1000, v, 150 }
    assert_equal 1, found(g, 200, -0.98e9, 2..2)
  end

  def test_target
    g = recipe(slider('x', 10, 0, 200), slider('y', 10, 0, 200), formula('f', 'x*y', x: '@x', y: '@y'), goal(aim: 'target', target: 7031))
    b = search(g, 1500).best
    assert_operator b[:score], :<=, 2
    assert_in_delta 7031, b[:value], 2
  end

  # Whole numbers throughout, and the controls depend on each other.
  def test_smooth_recipe_in_few_tries
    f = '(x-300)*(x-300) + (y-700)*(y-700) + (z-2*x)*(z-2*x) + (y-z)*(y-z)'
    g = recipe(slider('x', 900, 0, 1000), slider('y', 50, 0, 1000), slider('z', 10, 0, 1000), formula('f', f, x: '@x', y: '@y', z: '@z'), goal)
    assert_operator found(g, 90, 1500), :>=, 2 # the best possible is 1429
  end

  def test_twelve_controls
    ids = ('a'..'l').to_a
    g = recipe(*ids.map { |i| slider(i, 5, 0, 60) }, *ids.each_with_index.map { |i, k| formula("f#{i}", "((x-#{15 + (3 * k)})/20)^2", x: "@#{i}") },
               goal(ids.map { |i| "@f#{i}" }))
    s = search(g, 500)
    assert_operator s.start[:score], :>, 15
    assert_operator s.best[:score], :<, 0.1
  end

  # ---- the settings themselves ---------------------------------------------

  def control(**inputs) = Search::Control.new(recipe({ id: 's', type: 'slider', inputs: inputs }).nodes['s'])
  def row(c) = Array.new(c.count) { |i| c.at(i) }

  def test_steps
    assert_equal [2, 5, 8], row(control(value: 5, min: 2, max: 10, step: 3)) # 10 is not on a step
    assert_equal [2, 5, 6, 8], row(control(value: 6, min: 2, max: 10, step: 3)) # the present value stays possible
    assert_equal [0.0, 0.1, 0.2, 0.3], row(control(value: 0.3, min: 0, max: 0.3, step: 0.1))
    assert_equal [0.5, 1.5], row(control(value: 1.5, min: 0.5, max: 2, step: 1))
    assert_equal [1, 2, 3], row(control(value: 99, min: 3, max: 1, step: 1)) # the slider node clamps and turns limits round too
    assert_equal [1, 2, 3], row(control(value: 1, min: 1, max: 3, step: 0))
    assert_equal 1001, control(value: 1, min: 0, max: 0.5, step: 0).count
    assert_equal 1, control(value: 4, min: 4, max: 4).count
    assert_equal 1_000_000_001, control(value: 1, min: 0, max: 1000, step: 0.000001).count
    c = control(value: 7.25, min: 0, max: 10, step: 0.5)
    assert_equal 7.25, c.at(c.start)
  end

  # What the search calls a value is what the slider node gives, and whole sliders stay Integer for SketchUp.
  def test_values_pass_through_the_slider_unchanged
    [{ value: 7, min: 0, max: 40, step: 5 }, { value: 0.7, min: 0, max: 2, step: 0.05 }, { value: 3, min: 0.5, max: 9, step: 1 }].each do |h|
      c = control(**h)
      row(c).each { |v| assert_equal v, node('slider', **h, value: v) }
      whole = h.values.all?(Integer)
      assert(row(c).all? { |v| v.is_a?(whole ? Integer : Float) })
    end
  end

  def test_every_try_is_new_and_on_a_step
    s = search(recipe(slider('x', 33, 0, 100, 5), slider('y', 0.3, 0, 1, 0.25), toggle('t', true), formula('f', 'x + y + a', x: '@x', y: '@y', a: '@t'), goal), 5000)
    tried = s.send(:ledger).tried.values
    seen = tried.map { |d| s.send(:describe, d)[:values] }
    assert_equal 22 * 6 * 2, seen.size # all of them, with the two odd present values
    assert_equal seen.size, seen.uniq.size
    assert_equal({ 'x' => 33, 'y' => 0.3, 't' => true }, seen[0])
    assert(seen.all? { |v| [v['x'] % 5, 0].uniq.size == 1 || v['x'] == 33 })
    assert_equal({ 'x' => 0, 'y' => 0.0, 't' => false }, s.best[:values])
    assert s.done?
  end

  # ---- running -------------------------------------------------------------

  def test_same_seed_same_tries
    log = ->(s) { s.send(:ledger).tried.keys }
    a = search(sphere, 200, seed: 5)
    b = Search.new(sphere, budget: { tries: 200 }, seed: 5)
    b.work(1e-6) until b.done? # one design at a time
    assert_equal log.(a), log.(b)
    refute_equal log.(a), log.(search(sphere, 200, seed: 6))
    assert_equal log.(a), log.(search(sphere, 120, seed: 5).resume({ tries: 200 }).tap { |s| s.work(1) until s.done? })
  end

  def test_stop_and_resume
    s = Search.new(sphere, budget: { tries: 300 })
    assert_nil s.best
    s.work(1e-6)
    assert_equal 1, s.progress[:tries]
    assert_equal s.start, s.best
    s.stop
    assert s.done?
    s.work(1)
    assert_equal 1, s.progress[:tries]
    s.resume.work(60)
    assert_equal 300, s.progress[:tries]
    assert s.done?
  end

  # A clock that only moves when a design is tried.
  class Clocked < Search
    attr_accessor :cost

    def now = @clock ||= 0.0
    def evaluate(key) = super.tap { @clock = now + (@cost || 0.03) }
  end

  def test_time_slices
    s = Clocked.new(sphere, budget: { seconds: 6 })
    10.times do |i|
      t = s.now
      s.work(0.1)
      assert_operator s.now - t, :<=, 0.12, "slice #{i}"
      assert_operator s.now - t, :>=, 0.08
    end
    s.cost = 2 # longer than a slice: one design, then back
    t = s.now
    s.work(0.1)
    assert_in_delta 2, s.now - t, 1e-9
    s.work(0.1) until s.done?
    assert_in_delta 6, s.progress[:seconds], 2.01
    assert_equal 1.0, s.progress[:part]
  end

  def test_never_worse_than_the_start
    best = recipe(slider('x', 1.3, -5, 5, 0.1), slider('y', -0.7, -5, 5, 0.1), formula('f', '(x-1.3)^2 + (y+0.7)^2', x: '@x', y: '@y'), goal)
    s = search(best, 60)
    assert_equal s.start, s.best
    assert_equal({ 'x' => 1.3, 'y' => -0.7 }, s.best[:values])
    (1..5).each { |n| s = search(sphere, n * 7, seed: n); assert_operator s.best[:score], :<=, s.start[:score] }
  end

  def test_progress
    p = search(sphere, 150).progress
    assert_equal [150, 0, 0, nil, 101**3, true], p.values_at(:tries, :not_allowed, :failed, :trouble, :combinations, :allowed)
    scores = p[:history].map { |h| h[:score] }
    assert_equal scores.sort.reverse.uniq, scores
    assert_equal p[:best], scores.last
    assert_equal 1, p[:history][0][:try]
  end

  # Two valleys: the best two designs must not be neighbours.
  def test_top
    g = recipe(slider('x', 50, 0, 100), slider('y', 90, 0, 100), formula('f', 'min(((x-20)/10)^2, ((x-80)/10)^2 + 0.5) + (y/50)^2', x: '@x', y: '@y'), goal)
    s = search(g, 500)
    top = s.top(4)
    assert_equal s.best, top[0]
    assert_equal [20, 80], s.top(2).map { |d| d[:values]['x'] }
    assert_equal top.map { |d| d[:score] }.sort, top.map { |d| d[:score] }
    top.combination(2) { |a, b| assert(%w[x y].any? { |k| (a[:values][k] - b[:values][k]).abs >= 15 }) }
    assert(top.all? { |d| d[:score] <= s.start[:score] })
    assert_equal [], s.top(0)
  end

  # ---- recipes that fail ---------------------------------------------------

  def test_failing_designs
    g = recipe(slider('x', -3, -10, 10, 0.1), slider('y', 5, 0, 10, 0.1), formula('f', 'sqrt(x) + 1/x + (y-2)^2', x: '@x', y: '@y'), goal)
    s = search(g, 400)
    assert_nil s.start[:score]
    refute s.start[:allowed]
    assert_in_delta 1.5874, s.best[:values]['x'], 0.1
    assert_equal 2.0, s.best[:values]['y']
    p = s.progress
    assert_operator p[:failed], :>, 10
    assert_match(/\AF: /, p[:trouble])
  end

  def test_nothing_works
    s = search(recipe(slider('x', 3, 0, 10), formula('f', 'sqrt(0-1-x)', x: '@x'), goal), 100)
    assert_equal 11, s.progress[:failed]
    refute s.best[:allowed]
    assert_equal({ 'x' => 3 }, s.best[:values])
    assert_empty s.top(3)
    s = search(recipe(slider('x', 3, 0, 10), formula('f', 'x', x: '@x'), goal(must: [false])), 100)
    assert_equal [11, 0], s.progress.values_at(:not_allowed, :failed)
    assert_equal({ 'x' => 3 }, s.best[:values])
    s = search(recipe(slider('x', 3, 0, 10), formula('f', 'x', x: '@x'), goal(aim: %w[smallest largest])), 100)
    assert_match(/one aim/, s.progress[:trouble])
    s = search(recipe(slider('x', 3, 0, 10), choice('c', 'gone', %w[a b]), formula('f', 'x + y', x: '@x', y: '@c.index'), goal), 100)
    assert_equal({ 'x' => 0, 'c' => 'a' }, s.best[:values])
  end

  # ---- questions a person can answer ---------------------------------------

  def refuses(pattern, graph, **opts) = assert_match(pattern, assert_raises(CricketError) { Search.new(graph, **opts) }.message)

  def test_clear_errors
    x = slider('x', 3, 0, 10, label: 'Width')
    refuses(/Add a Goal node/, recipe(x))
    two = recipe(x, goal('@x'), { id: 'other', type: 'goal', label: 'Second', inputs: { value: '@x', aim: 'largest' } })
    refuses(/2 Goal nodes.*goal, other/, two)
    assert_equal 10, search(two, 50, goal: 'other').best[:value]
    refuses(/not a Goal/, two, goal: 'x')
    refuses(/no node 'gaol'.*Did you mean 'goal'/, two, goal: 'gaol')
    refuses(/nothing to search.*Width does not affect/, recipe(x, goal(5)))
    refuses(/nothing to search/, recipe(goal(5)))
    refuses(/Width has only one/, recipe(slider('x', 3, 3, 3, label: 'Width'), goal('@x')))
    refuses(/Goal: value needs/, recipe(x, { id: 'goal', type: 'goal' }))
    refuses(/not in Entity Info/, recipe(x.merge(publish: false), goal('@x')), controls: ['x'])
    refuses(/cannot be searched/, recipe(x, { id: 't', type: 'text', publish: true }, goal('@x')), controls: %w[x t])
    refuses(/no node/, recipe(x, goal('@x')), controls: ['y'])
    refuses(/loop/, recipe(x, formula('a', 'x+y', x: '@b', y: '@x'), formula('b', 'x', x: '@a'), goal('@b')))
    [0, -1, {}, 'long', { tries: 0 }].each { |b| refuses(/seconds or tries/, recipe(x, goal('@x')), budget: b) }
  end

  def test_only_what_the_goal_needs
    g = recipe(slider('x', 3, 0, 10), slider('colourful', 1, 0, 9), { id: 'name', type: 'text', publish: true, inputs: { value: '7' } },
               slider('hidden', 4, 0, 9, publish: false), formula('f', 'x + y + z', x: '@x', y: '@name', z: '@hidden'), goal,
               formula('broken', 'sqrt(0-1)'), { id: 'loose', type: 'formula', inputs: { formula: 'x', x: '@colourful' } })
    s = search(g, 50)
    assert_equal [{ id: 'x', title: 'X', type: 'slider', count: 11 }], s.controls
    assert_equal %w[colourful name], s.left_out.map { |o| o[:id] }
    assert_match(/does not affect/, s.left_out[0][:why])
    assert_equal 11, s.best[:value]
    assert_equal 3, g['x'].inputs['value'], 'the recipe itself is not touched'
  end

  # Asking for less must not count as a better design.
  def test_controls_that_only_set_a_limit
    g = recipe(slider('x', 90, 0, 100), slider('needed', 40, 10, 80), slider('aim', 5, 0, 9), formula('ok', 'x >= y', x: '@x', y: '@needed'),
               goal('@x', must: '@ok', aim: 'target', target: '@aim'))
    s = search(g, 300)
    assert_equal({ 'x' => 40 }, s.best[:values])
    assert_equal [['needed', 'only sets a limit or the target'], ['aim', 'only sets a limit or the target']], s.left_out.map { |o| o.values_at(:id, :why) }
    assert_equal({ 'x' => 10, 'needed' => 10 }, search(g, 600, controls: %w[x needed]).best[:values])
  end

  # The parts of a node that a person made themselves are filled in before a recipe runs.
  def test_own_nodes
    own = { 'my:square' => { 'name' => 'Square', 'nodes' => [formula('f', '(x-4)^2', x: { from: 'in:n' })], 'inputs' => [{ 'name' => 'n', 'type' => 'number' }],
                             'outputs' => [{ 'name' => 'out', 'type' => 'number', 'from' => 'f.result' }] } }
    g = Graph.load('blocks' => own, 'nodes' => [slider('x', 9, 0, 20), { id: 'sq', type: 'my:square', inputs: { n: '@x' } }, formula('ok', 'x >= 5', x: '@x'), goal('@sq', must: '@ok')])
    s = search(g, 50)
    assert_equal [0, nil], s.progress.values_at(:failed, :trouble)
    assert_equal({ 'x' => 5 }, s.best[:values])
  end

  def test_chosen_controls
    s = search(sphere, 200, controls: %w[x z])
    assert_equal({ 'x' => 1.3, 'z' => 2.0 }, s.best[:values])
    assert_in_delta 7 + (3.3**2), s.best[:value]
  end

  def test_graph_values
    g = recipe(slider('x', 3, 0, 10), choice('c', 'a', %w[a b]), toggle('t', true), slider('n', 1, 0, 5, publish: false))
    assert_same g, Search.graph_values(g, { 'x' => 7, c: 'b', 't' => false, 'n' => 4, 'gone' => 1 })
    assert_equal [7, 'b', false, 1], %w[x c t n].map { |k| g[k].inputs['value'] }
    Search.graph_values(g, { 'c' => 'z' })
    assert_equal 'b', g['c'].inputs['value']
    g = sphere
    b = search(g, 100).best
    assert_equal b[:score], Evaluator.new.run(Search.graph_values(g, b[:values])).values['goal'][:score]
  end

  def test_memory_stays_small
    g = recipe(slider('n', 90_000, 80_000, 99_000), { id: 'many', type: 'range', inputs: { count: '@n' } },
               { id: 'size', type: 'sum', inputs: { values: '@many.values' } }, goal('@size.total', aim: 'target', target: 45_000))
    s = search(g, 25)
    kept = s.instance_variable_get(:@evaluator).cache.each_value.sum { |out, _| s.send(:weight, out) }
    assert_includes (Search::CACHE / 2)..Search::CACHE, kept
  end
end
