# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require_relative '../cricket/engine'

# When a control or button is shown in Entity Info: core/conditions.rb.
class ConditionsTest < Minitest::Test
  include Cricket

  SHARED = JSON.parse(File.read(File.join(__dir__, 'fixtures', 'conditions.json'), encoding: 'UTF-8'))

  def graph(when_ = {}, values = {}, extra = [])
    nodes = JSON.parse(JSON.generate(SHARED['nodes'] + extra))
    nodes.each do |n|
      n['show_when'] = when_[n['id']] if when_.key?(n['id'])
      n['inputs']['value'] = values[n['id']] if values.key?(n['id'])
    end
    Graph.load('name' => 'Test', 'nodes' => nodes)
  end

  def on = { 'x' => { 'node' => 'roof', 'is' => true } }

  def test_the_cases_the_canvas_also_has
    SHARED['cases'].each do |c|
      g = graph(c['when'], c['values'], c['extra'] || [])
      assert_equal c['hidden'].sort, Conditions.hidden(g).sort, c['name']
      assert_equal c['text'], Conditions.text(g, g['x']).to_s, c['name'] if c['text']
      wrong = c['name'].start_with?('wrong: ')
      assert_equal wrong, !Conditions.trouble(g, g['x']).nil?, "#{c['name']}: #{Conditions.trouble(g, g['x']).inspect}" if c['when'].key?('x')
    end
  end

  def test_it_is_kept_in_the_recipe
    g = Graph.load(graph(on).to_json)
    assert_equal({ 'node' => 'roof', 'is' => true }, g.to_h['nodes'].find { |n| n['id'] == 'x' }['show_when'])
    refute g.to_h['nodes'].find { |n| n['id'] == 'roof' }.key?('show_when')
  end

  def test_edits
    g = graph.edit([{ 'op' => 'set', 'id' => 'x', 'show_when' => { 'node' => 'roof', 'is' => false } }])
    assert_equal ['x'], Conditions.hidden(g)
    assert_nil g.edit([{ 'op' => 'set', 'id' => 'x', 'show_when' => nil }])['x'].show_when
    renamed = g.edit([{ 'op' => 'rename', 'id' => 'roof', 'new_id' => 'top' }])
    assert_equal 'top', renamed['x'].show_when['node']
    assert_equal ['x'], Conditions.hidden(renamed)
    assert_equal 'roof', g['x'].show_when['node'], 'the recipe it came from stays as it was'
    gone = g.edit([{ 'op' => 'remove', 'id' => 'roof' }])
    assert_nil gone['x'].show_when, 'always shown again'
  end

  def test_a_wrong_edit_is_refused_and_says_why
    { { 'node' => 'gone', 'is' => true } => /does not exist/, { 'node' => 'kind', 'is' => 'Brick' } => /no choice 'Brick'. It has: Glass, Fins, None/,
      { 'node' => 'roof', 'above' => 1 } => /needs a slider/, { 'node' => 'x', 'is' => 1 } => /hide each other/, { 'is' => true } => /looks like/ }.each do |w, says|
      e = assert_raises(CricketError) { graph.edit([{ 'op' => 'set', 'id' => 'x', 'show_when' => w }]) }
      assert_match says, e.message
    end
    g = graph({}, {}, [{ 'id' => 'box', 'type' => 'box', 'inputs' => {} }])
    e = assert_raises(CricketError) { g.edit([{ 'op' => 'set', 'id' => 'box', 'show_when' => { 'node' => 'roof', 'is' => true } }]) }
    assert_match(/not in Entity Info/, e.message)
  end

  # A wrong condition in a recipe from elsewhere: it still opens and works, everything is shown, and the node says what is wrong.
  def test_a_wrong_condition_only_warns
    g = graph({ 'x' => { 'node' => 'gone', 'is' => true } })
    r = Evaluator.new.run(g, Context.new)
    assert r.ok?
    assert_match(/'gone', which does not exist/, Report.build(g, r)[:nodes]['x'][:warning])
    assert_nil Report.build(graph(on), Evaluator.new.run(graph(on), Context.new))[:nodes]['x'][:warning]
  end

  def test_the_shape_and_the_values_stay_the_same
    out = [{ 'id' => 'b', 'type' => 'box', 'inputs' => { 'width' => '@x' } }, { 'id' => 'o', 'type' => 'output', 'inputs' => { 'geometry' => '@b' } }]
    wide = lambda do |g|
      lo, hi = Evaluator.new.run(g, Context.new).parts[0].geometry[0].bounds
      hi.x - lo.x
    end
    shown = graph({}, { 'roof' => false, 'x' => 70 }, out)
    away = graph(on, { 'roof' => false, 'x' => 70 }, out)
    assert_equal ['x'], Conditions.hidden(away)
    assert_in_delta 70, wide.(away), 1e-9
    assert_in_delta wide.(shown), wide.(away), 1e-9
    assert_equal States.values(shown), States.values(away)
  end

  def test_a_packed_node_takes_no_condition_along
    g = graph({ 'low' => { 'node' => 'roof', 'is' => true } }, {}, [{ 'id' => 'low', 'type' => 'slider', 'inputs' => { 'value' => 4 }, 'show_when' => { 'node' => 'roof', 'is' => true } },
                                                                    { 'id' => 'b', 'type' => 'box', 'inputs' => { 'width' => '@low' } }])
    g['x'].show_when = { 'node' => 'low', 'above' => 2 }
    Blocks.pack(g, %w[low b], 'Bar')
    refute_match(/show_when/, JSON.generate(g.blocks))
    assert_nil g['x'].show_when, 'the slider it looked at is inside the new node now'
  end

  EXAMPLES = Dir[File.join(__dir__, '..', 'cricket', 'examples', '*.json')].sort.map { |f| JSON.parse(File.read(f, encoding: 'UTF-8')) }.select { |d| d['nodes'].any? { |n| n['show_when'] } }

  def test_there_are_examples_of_it
    assert_operator EXAMPLES.size, :>=, 3
    EXAMPLES.each do |d|
      g = Graph.load(d)
      g.nodes.each_value { |n| assert_nil Conditions.trouble(g, n), "#{d['name']}: #{n.id}" }
      g.nodes.each_value do |n| # so that a switch does not jump when something above it goes
        next unless n.show_when
        assert_operator g.nodes.keys.index(n.show_when['node']), :<, g.nodes.keys.index(n.id), "#{d['name']}: #{n.title} comes after what decides about it"
      end
    end
  end

  # What an example hides must do nothing at that moment, or a person would look for it in vain.
  EXAMPLES.each do |d|
    define_method("test_what_is_hidden_does_nothing_in_#{d['name'].downcase.gsub(/[^a-z0-9]+/, '_')}") do
      ev = Evaluator.new
      made = lambda do |set|
        g = Graph.load(d)
        set.each { |id, v| g[id].inputs[g[id].spec.setting] = v }
        [ev.run(g, Context.new).parts, Conditions.hidden(g)]
      end
      g = Graph.load(d)
      Conditions.ruled(g).each do |n|
        off = away(g, n)
        base, hidden = made.(off)
        assert_includes hidden, n.id
        assert same?(base, made.(off.merge(n.id => other(n)))[0]), "#{n.title} is hidden but still changes something"
      end
    end
  end

  # Values that hide this node.
  def away(graph, node)
    c = node.show_when
    lead = graph[c['node']]
    tries = lead.type == 'toggle' ? [true, false] : lead.type == 'choice' ? lead.inputs['options'] : %w[min max].map { |k| Conditions.now(lead, k) }
    v = tries.find { |x| h = graph.dup; h[lead.id].inputs['value'] = x; Conditions.hidden?(h, h[node.id]) }
    refute_nil v, "nothing hides #{node.title}"
    { lead.id => v }
  end

  def other(node)
    now = Conditions.now(node, node.spec.setting)
    case node.type
    when 'choice' then (node.inputs['options'] - [now])[0]
    when 'toggle' then !now
    when 'curve_map' then [[0, 1], [1, 0.2]]
    when 'slider' then now == Conditions.now(node, 'min') ? Conditions.now(node, 'max') : Conditions.now(node, 'min')
    else flunk "teach this test another value for a #{node.type}"
    end
  end

  # Do these hold the same? The engine keeps what did not change, so most of it is the very same object.
  def same?(a, b)
    return true if a.equal?(b)
    return false unless a.class == b.class

    case a
    when Array then a.size == b.size && a.each_with_index.all? { |v, i| same?(v, b[i]) }
    when Hash then a.size == b.size && a.all? { |k, v| b.key?(k) && same?(v, b[k]) }
    when Numeric, String, Symbol then a == b
    when Struct then same?(a.to_a, b.to_a)
    else a.instance_variables == b.instance_variables && a.instance_variables.all? { |v| same?(a.instance_variable_get(v), b.instance_variable_get(v)) }
    end
  end
end
