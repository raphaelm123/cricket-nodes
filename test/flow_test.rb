# frozen_string_literal: true

# What is worked out and what is not: Switch and Pick take only the chosen branch, Data gate and Freeze hold back what is slow.
require 'minitest/autorun'
require_relative '../cricket/engine'

module Cricket
  COUNTED = Hash.new(0)

  node 't_count', 'Test count', category: 'Maths', doc: 'Adds, and counts how often it runs' do
    input :name, :text, default: ''
    input :a, :any, access: :tree, default: 0
    input :b, :any, access: :tree, default: 0
    output :value, :any
    compute do |i|
      COUNTED[i[:name]] += 1
      raise CricketError, 'too much' if i[:a].is_a?(Integer) && i[:a] == 13

      [i[:a], i[:b]].flatten.sum
    end
  end
end

class FlowTest < Minitest::Test
  include Cricket

  def setup = COUNTED.clear
  def n(id, type, **inputs) = { 'id' => id, 'type' => type, 'inputs' => inputs.transform_keys(&:to_s) }
  def count(id, a = 1, b = 0) = n(id, 't_count', name: id, a: a, b: b)
  def graph(*nodes, **more) = Graph.load({ 'nodes' => nodes }.merge(more.transform_keys(&:to_s)))
  def ran = COUNTED.keys.sort.tap { COUNTED.clear }
  def set(graph, id, **inputs) = graph.edit([{ 'op' => 'set', 'id' => id, 'inputs' => inputs.transform_keys(&:to_s) }])
  def said(graph, result) = Report.build(graph, result)[:nodes]

  # ---- Switch and Pick --------------------------------------------------------

  def choice(on, *more) = graph(n('on', 'toggle', value: on), count('deep', 5), count('yes', '@deep'), count('no', 7), n('s', 'switch', condition: '@on', yes: '@yes', no: '@no'), count('end', '@s'), *more)

  def test_a_switch_works_out_one_branch
    ev = Evaluator.new
    r = ev.run(g = choice(true))
    assert r.ok?
    assert_equal 5, r.values['end'][:value]
    assert_equal %w[deep end yes], ran
    assert_equal %w[no], r.unused
    assert_empty r.waiting
    assert said(g, r)['no'][:idle]
    assert_nil Draft.complete!(g, r)
    r = ev.run(g = set(g, 'on', value: false))
    assert_equal 7, r.values['end'][:value]
    assert_equal %w[end no], ran
    ev.run(g = set(g, 'on', value: true))
    assert_empty ran, 'both branches are remembered'
    ev.run(set(g, 'no', a: 8))
    assert_empty ran, 'a change in the other branch makes no difference'
  end

  def test_what_is_used_elsewhere_or_looked_at_is_worked_out
    r = Evaluator.new.run(choice(true, count('other', '@no')))
    assert_equal 7, r.values['other'][:value]
    assert_empty r.unused
    r = Evaluator.new.run(choice(true, n('p', 'panel', value: '@no')))
    assert_empty r.unused
    r = Evaluator.new.run(graph(n('b', 'box'), n('o', 'output', geometry: '@b', name: 'Box'), n('c', 'cylinder'), n('s', 'switch', condition: true, yes: '@c', no: '@b'), n('o2', 'output', geometry: '@s', name: 'S')))
    assert_equal %w[Box S], r.parts.map(&:name).sort
    ev = Evaluator.new
    r = ev.run(g = choice(true))
    assert_equal 7, ev.values_of('no', r, g) { Context.new }[:value]
    assert_equal 7, Evaluator.new.run(g, only: 'no').values['no'][:value]
    COUNTED.clear
    assert_equal 5, Evaluator.new.run(g, only: 's').values['s'][:result]
    assert_equal %w[deep yes], ran
  end

  def test_a_list_of_conditions_takes_everything
    [[true, false], [true]].each do |c|
      r = Evaluator.new.run(graph(count('yes', 1), count('no', 2), n('s', 'switch', condition: c, yes: '@yes', no: '@no')))
      assert_equal c.map { |x| x ? 1 : 2 }, r.values['s'][:result]
      assert_equal %w[no yes], ran
    end
    r = Evaluator.new.run(graph(count('a', 1), count('b', 2), n('p', 'pick', index: [1, 0], a: '@a', b: '@b')))
    assert_equal [2, 1], r.values['p'][:result]
    assert_equal %w[a b], ran
  end

  def test_pick_works_out_one_input
    make = ->(i) { graph(count('i', i), count('a', 1), count('b', 2), n('p', 'pick', index: '@i', a: '@a', b: '@b')) }
    r = Evaluator.new.run(make.(1))
    assert_equal 2, r.values['p'][:result]
    assert_equal %w[b i], ran
    assert_match(/Nothing is connected to c/, Evaluator.new.run(make.(2)).errors['p'])
    assert_match(/outside 0 to 5/, Evaluator.new.run(make.(9)).errors['p'])
    assert_match(/outside 0 to 5/, Evaluator.new.run(make.(-1)).errors['p'])
    assert_match(/Index/, Evaluator.new.run(graph(count('a'), n('p', 'pick', index: 'x', a: '@a'))).errors['p'])
  end

  def test_an_error_in_the_other_branch_does_not_matter_until_it_is_chosen
    g = graph(n('on', 'toggle', value: true), count('yes', 1), count('no', 13), n('s', 'switch', condition: '@on', yes: '@yes', no: '@no'), count('end', '@s'))
    assert Evaluator.new.run(g).ok?
    r = Evaluator.new.run(set(g, 'on', value: false))
    assert_equal 'too much', r.errors['no']
    assert_match(/Waiting for/, r.errors['s'])
    # What is still missing there is told, but it is no error.
    g = graph(n('m', 'move', by: [0, 0, 1]), count('yes', 1), n('s', 'switch', condition: true, yes: '@yes', no: '@m'), count('end', '@s'))
    r = Evaluator.new.run(g)
    assert r.ok?
    assert_match(/needs a value/, said(g, r)['m'][:warning])
    refute_empty Evaluator.new.run(set(g, 's', condition: false)).errors
    # The condition itself has an error.
    r = Evaluator.new.run(graph(count('c', 13), count('yes'), n('s', 'switch', condition: '@c', yes: '@yes')))
    assert_match(/Waiting for/, r.errors['s'])
  end

  def test_nested_choices_and_a_long_chain
    list = [n('on', 'toggle', value: true), count('x0', 1)]
    (1..3000).each { |i| list << (i.odd? ? n("x#{i}", 'switch', condition: '@on', yes: "@x#{i - 1}", no: '@bad') : count("x#{i}", "@x#{i - 1}")) }
    r = Evaluator.new.run(graph(count('bad', 13), *list))
    assert r.ok?, r.errors.first.inspect
    assert_equal 1, r.values['x3000'][:value]
    refute_includes ran, 'bad'
  end

  # ---- nodes of your own ------------------------------------------------------

  def block(nodes, outputs) = { 'name' => 'Own', 'nodes' => nodes, 'inputs' => [{ 'name' => 'x', 'label' => 'X', 'type' => 'any' }], 'outputs' => outputs }
  def out(name, from) = { 'name' => name, 'label' => name, 'type' => 'any', 'from' => from }

  def test_a_node_of_your_own_in_the_other_branch
    own = block([count('i', { 'from' => 'in:x' }), count('spare', '@i')], [out('a', 'i.value'), out('b', 'spare.value')])
    make = ->(on) { graph(count('y'), n('own', 'my:own', x: 4), n('s', 'switch', condition: on, yes: '@y', no: '@own.a'), blocks: { 'my:own' => own }) }
    r = Evaluator.new.run(g = make.(true))
    assert_equal %w[y], ran
    assert_equal %w[own], r.unused
    assert said(g, r)['own'][:idle]
    r = Evaluator.new.run(make.(false))
    assert_equal({ a: 4, b: 4 }, r.values['own'])
    assert_equal %w[i spare], ran
    assert_equal %w[y], r.unused
  end

  def test_gate_and_freeze_inside_a_node_of_your_own
    own = block([count('i', { 'from' => 'in:x' }), n('f', 'freeze', value: '@i', on: true)], [out('a', 'f.value')])
    ev = Evaluator.new
    g = graph(n('p', 'my:own', x: 1), n('q', 'my:own', x: 2), count('end', '@p', '@q'), blocks: { 'my:own' => own })
    assert_equal 3, ev.run(g, hold: true).values['end'][:value]
    r = ev.run(g = set(g, 'q', x: 5), hold: true)
    assert_equal 3, r.values['end'][:value]
    assert_equal ['q/f'], r.held
    assert_match(/older result/, said(g, r)['q'][:warning])
    assert_nil said(g, r)['p'][:warning]
    assert_equal 6, ev.run(g).values['end'][:value]
    own = block([count('i', { 'from' => 'in:x' }), n('g', 'data_gate', value: '@i', on: false)], [out('a', 'g.value')])
    g = graph(n('p', 'my:own', x: 1), count('end', '@p'), blocks: { 'my:own' => own })
    COUNTED.clear
    r = Evaluator.new.run(g, hold: true)
    assert_empty ran
    assert r.ok?
    assert_equal(%w[gate gate], %w[p end].map { |id| said(g, r)[id][:later] })
  end

  # ---- Data gate --------------------------------------------------------------

  def test_a_gate_that_is_off_costs_nothing
    g = graph(n('on', 'toggle', value: false), count('slow'), n('gate', 'data_gate', value: '@slow', on: '@on'), count('after', '@gate'), count('free', 3))
    ev = Evaluator.new
    r = ev.run(g, hold: true)
    assert_equal %w[free], ran
    assert r.ok?
    refute r.up_to_date?
    assert_equal %w[after gate], r.waiting.sort
    assert_equal %w[after gate], r.gated.sort
    assert_equal %w[slow], r.unused
    assert_equal(['gate', 'gate', nil], %w[gate after slow].map { |id| said(g, r)[id][:later] })
    assert_equal 1, ev.values_of('slow', r, g) { Context.new }[:value]
    assert_nil ev.values_of('after', r, g) { Context.new }
    live = ev.run(g)
    assert_equal 1, live.values['after'][:value]
    assert live.up_to_date?
    assert_empty live.waiting
    r = ev.run(set(g, 'on', value: true), hold: true)
    assert r.up_to_date?
    assert_equal 1, r.values['after'][:value]
  end

  def test_files_never_miss_what_a_gate_holds_back
    g = graph(n('b', 'box'), n('gate', 'data_gate', value: '@b', on: false), n('o', 'output', geometry: '@gate', name: 'Box'), n('l', 'parts_list', parts: '@b'))
    r = Evaluator.new.run(g, hold: true, later: true)
    assert_empty r.parts
    assert_equal %w[l], r.clicks
    assert_equal %w[gate o], r.gated.sort
    assert_raises(CricketError) { Draft.complete!(g, r) }
    r = Evaluator.new.run(Draft.full(g))
    assert_equal ['Box'], r.parts.map(&:name)
    assert_nil Draft.complete!(g, r)
    g.draft = { 'on' => true, 'skip' => [] }
    assert_equal ['Box'], Evaluator.new.run(Draft.full(g)).parts.map(&:name)
  end

  def test_on_must_be_one_yes_or_no
    %w[data_gate freeze].each do |type|
      [false, true].each do |hold|
        ev = Evaluator.new
        2.times { assert_match(/one yes or no/, ev.run(graph(count('a'), n('x', type, value: '@a', on: [true, false])), hold: hold).errors['x']) }
      end
      x = graph(count('a'), n('x', type, value: '@a')).edit([{ 'op' => 'expose', 'id' => 'x', 'input' => 'on' }])
      assert_equal [type == 'data_gate'], x.published.map { |c| c.inputs['value'] }
      g = graph(count('a'), n('x', type, value: '@a', on: type == 'freeze')).edit([{ 'op' => 'set', 'id' => 'x', 'off' => true }])
      r = Evaluator.new.run(g, hold: true)
      assert_equal 1, r.values['x'][:value], 'a node that is switched off passes on'
    end
  end

  # ---- Freeze -----------------------------------------------------------------

  def frozen(on, a = 1) = graph(count('slow', a), n('f', 'freeze', value: '@slow', on: on), count('after', '@f'))

  def test_freeze_keeps_the_result_it_had
    ev = Evaluator.new
    r = ev.run(g = frozen(true), hold: true)
    assert_equal %w[after slow], ran, 'nothing is kept yet, so it is worked out once'
    assert r.up_to_date?
    assert_nil said(g, r)['f'][:warning]
    r = ev.run(g = frozen(true, 2), hold: true)
    assert_empty ran
    assert_equal 1, r.values['after'][:value]
    assert_equal %w[f], r.held
    assert_equal %w[slow], r.unused
    assert r.ok?
    assert_match(/older result/, said(g, r)['f'][:warning])
    assert Report.build(g, r)[:older]
    assert_raises(CricketError) { Draft.complete!(g, r) }
    assert ev.run(frozen(true), hold: true).up_to_date?, 'back to what it was made from'
    # Live, as for files, and the frozen model afterwards.
    assert_equal 2, ev.run(g).values['after'][:value]
    assert_equal 1, ev.run(g, hold: true).values['after'][:value]
    r = ev.run(frozen(false, 2), hold: true)
    assert_equal 2, r.values['after'][:value]
    assert r.up_to_date?
    assert_empty ev.kept
  end

  def test_freeze_hides_an_error_from_the_model_only
    ev = Evaluator.new
    ev.run(frozen(true), hold: true)
    r = ev.run(frozen(true, 13), hold: true)
    assert r.ok?
    assert_equal %w[f], r.held
    refute ev.run(frozen(true, 13)).ok?
    ev = Evaluator.new
    refute ev.run(frozen(true, 13), hold: true).ok?
    assert_empty ev.kept, 'an error is not kept'
  end

  def test_what_is_kept_goes_with_the_node
    ev = Evaluator.new
    ev.run(frozen(true), hold: true)
    assert_equal %w[f], ev.kept.keys
    ev.run(frozen(true, 2), only: 'slow', hold: :look)
    ev.run(frozen(false, 2), hold: :look)
    assert_equal 1, ev.kept['f'][2][:value], 'a look changes nothing'
    ev.run(graph(count('slow')), hold: true)
    assert_empty ev.kept
  end

  # A freeze that was filled from another one that was out of date is out of date too, also when the first is live again.
  def test_a_freeze_after_a_freeze
    make = ->(a, f, h) { graph(count('slow', a), n('f', 'freeze', value: '@slow', on: f), count('mid', '@f'), n('h', 'freeze', value: '@mid', on: h), count('after', '@h')) }
    ev = Evaluator.new
    ev.run(make.(1, true, false), hold: true)
    ev.run(make.(2, true, false), hold: true)
    assert_equal %w[f], ev.run(make.(2, true, true), hold: true).held
    r = ev.run(make.(2, false, true), hold: true)
    assert_equal 1, r.values['after'][:value]
    assert_equal %w[h], r.held
  end

  def test_after_undo_a_freeze_says_that_it_is_not_sure
    ev = Evaluator.new
    ev.run(frozen(true), hold: true)
    ev.doubt = true
    r = ev.run(g = frozen(true), hold: true)
    refute r.up_to_date?
    assert_match(/Undo/, said(g, r)['f'][:warning])
    assert ev.run(frozen(false), hold: true).up_to_date?
    assert_equal %w[f], ev.run(frozen(true), hold: true).held
    ev.doubt = false
    assert ev.run(frozen(true), hold: true).up_to_date?
  end

  # ---- against the full calculation -------------------------------------------

  # The plain way: everything, in order. :error where the node or anything it uses has one.
  def plain(nodes)
    nodes.each_with_object({}) do |h, v|
      get = ->(k) { (x = h['inputs'][k]).is_a?(String) && x.start_with?('@') ? v[x.delete_prefix('@')] : x }
      i = h['inputs'].keys.to_h { |k| [k, get.(k)] }
      v[h['id']] =
        case h['type']
        when 'toggle' then i['value']
        when 'switch' then i['condition'].is_a?(Array) ? (i.value?(:error) ? :error : i['condition'].map { |c| c ? i['yes'] : i['no'] }) : (i['condition'] ? i['yes'] : i['no'])
        when 'pick' then i['index'] == :error ? :error : i[%w[a b c][i['index'] % 3]]
        when 'data_gate', 'freeze' then i['value']
        else i['a'] == :error || i['b'] == :error || i['a'] == 13 ? :error : [i['a'], i['b']].flatten.sum
        end
    end
  end

  def some_graph(r)
    list = Array.new(4) { |k| n("t#{k}", 'toggle', value: r.rand < 0.5) } + Array.new(3) { |k| count("c#{k}", r.rand(12..15), k) }
    nums = %w[c0 c1 c2] # these give one number
    any = nums.dup
    (3 + r.rand(25)).times do |k|
      id = "n#{k}"
      a, b, c = Array.new(3) { "@#{nums.sample(random: r)}" }
      case r.rand(9)
      when 0..2 then list << count(id, a, "@#{any.sample(random: r)}")
      when 3, 4 then list << n(id, 'switch', condition: "@t#{r.rand(4)}", yes: a, no: b)
      when 5 then list << n(id, 'pick', index: r.rand(3), a: a, b: b, c: c)
      when 6 then list << n(id, 'data_gate', value: a, on: "@t#{r.rand(4)}")
      when 7 then list << n(id, 'freeze', value: a, on: "@t#{r.rand(4)}")
      else
        list << n(id, 'switch', condition: [true, false], yes: a, no: b)
        next any << id
      end
      nums << id
      any << id
    end
    list
  end

  def assert_live(nodes, r, what)
    want = plain(nodes)
    ends = nodes.map { |h| h['id'] } - nodes.flat_map { |h| h['inputs'].values.grep(/\A@/).map { |x| x.delete_prefix('@') } }
    r.values.each { |id, v| assert_equal want[id], v.values[0], "#{what}: #{id}" }
    r.errors.each_key { |id| assert_equal :error, want[id], "#{what}: #{id} has no error" }
    ends.each { |id| assert r.values[id] || r.errors[id], "#{what}: #{id} was left out" }
  end

  def test_random_recipes_give_what_the_full_calculation_gives
    left = held = 0
    100.times do |seed|
      r = Random.new(seed)
      nodes = some_graph(r)
      files = Evaluator.new
      model = Evaluator.new
      8.times do |turn|
        what = "seed #{seed}, turn #{turn}"
        h = nodes[r.rand(7)]
        h['type'] == 'toggle' ? h['inputs']['value'] = !h['inputs']['value'] : h['inputs']['a'] = r.rand(12..15)
        g = graph(*nodes)
        assert_live(nodes, Evaluator.new.run(g), what)
        assert_live(nodes, files.run(g), what)
        shown = model.run(g, hold: true)
        shown.up_to_date? ? assert_live(nodes, shown, "#{what}, model") : held += 1
        left += shown.unused.size
        # One evaluator for both, as in SketchUp: neither spoils the other.
        assert_live(nodes, model.run(g), "#{what}, files of the model")
        again = model.run(g, hold: true)
        # A Freeze that was filled just now needs nothing before it the second time.
        assert_equal shown.values.slice(*again.values.keys), again.values, what
        assert_empty shown.values.keys - again.values.keys - again.unused, what
        assert_equal [shown.up_to_date?, shown.gated], [again.up_to_date?, again.gated], what
      end
    end
    assert_operator left, :>, 500
    assert_operator held, :>, 50
  end
end
