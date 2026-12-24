# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require 'tmpdir'
ENV['CRICKET_NODES'] = File.join(Dir.mktmpdir('cricket'), 'nodes')
Minitest.after_run { FileUtils.rm_rf(File.dirname(ENV['CRICKET_NODES'])) }
require_relative '../cricket/engine'

# Nodes written in Ruby: they work like any node, and never run without leave.
class ScriptTest < Minitest::Test
  include Cricket

  ZIGZAG = { 'name' => 'Zigzag', 'code' => "(0...n).map { |i| pt(i * step, i.odd? ? 100 : 0) }",
             'inputs' => [{ 'name' => 'n', 'type' => 'int', 'default' => 5 }, { 'name' => 'step', 'type' => 'number', 'default' => 10 }],
             'outputs' => [{ 'name' => 'points', 'type' => 'point', 'access' => 'list' }] }.freeze

  def setup = (File.delete(Script.file) if File.exist?(Script.file))
  def written(**change) = Graph.new('t').tap { |g| @id = Script.write(g, ZIGZAG.merge(change.transform_keys(&:to_s))) }
  def go(g) = Evaluator.new.run(g)
  def allow(g) = (g.blocks.each_value { |b| Script.allow(b['code']) if b['code'] }; g)
  def result(**change) = go(allow(written(**change))).tap { |r| assert_empty r.errors }.values[@id].values.first
  def error(**change) = go(allow(written(**change))).errors[@id].to_s

  def test_it_is_a_node_with_its_own_inputs
    g = allow(written)
    r = go(g)
    assert_empty r.errors
    assert_equal [0, 100, 0, 100, 0], r.values['zigzag_1'][:points].map(&:y)
    g['zigzag_1'].inputs['n'] = 3
    assert_equal 3, go(g).values['zigzag_1'][:points].size
  end

  def test_nothing_runs_without_leave
    $ran = false
    g = written(code: '$ran = true; [pt]')
    assert_match(/read it, and press Allow/, go(g).errors['zigzag_1'])
    refute $ran, 'the code ran'
    copy = Graph.load(JSON.parse(g.to_json))
    assert_match(/press Allow/, go(copy).errors['zigzag_1'], 'not after opening the recipe either')
    Script.allow(g.blocks['my:zigzag']['code'])
    assert_empty go(copy).errors
    assert $ran
  end

  def test_leave_is_for_this_code_only
    g = allow(written)
    g.blocks['my:zigzag']['code'] += ' # changed'
    assert_match(/press Allow/, go(Graph.load(g.to_h)).errors['zigzag_1'])
  end

  def test_a_recipe_cannot_bring_its_own_leave
    g = written
    h = g.to_h
    h['blocks']['my:zigzag'].merge!('allowed' => true, 'trusted' => true)
    h['allowed scripts'] = [Script.mark(ZIGZAG['code'])]
    assert_match(/press Allow/, go(Graph.load(h)).errors['zigzag_1'])
  end

  def test_an_edit_from_claude_waits_for_leave
    g = Graph.new('t').edit([{ 'op' => 'write_node' }.merge(ZIGZAG, 'values' => { 'n' => 4 })])
    assert_equal 4, g['zigzag_1'].inputs['n']
    assert_match(/press Allow/, go(g).errors['zigzag_1'])
  end

  def test_the_canvas_gives_leave
    g = Graph.load('nodes' => [{ 'id' => 'a', 'type' => 'script' }])
    ok, now = CanvasCommands.call({ 't' => 'script', 'graph' => g.to_h, 'node' => 'a', 'script' => ZIGZAG })
    assert_equal 'script_ok', ok[:t]
    r = go(Graph.load(now[:graph]))
    assert_empty r.errors
    assert_equal 5, r.values['a'][:points].size
    bad, = CanvasCommands.call({ 't' => 'script', 'graph' => g.to_h, 'node' => 'a', 'script' => ZIGZAG.merge('code' => 'File.read("x"') })
    assert_equal 'script_bad', bad[:t]
    refute Script.allowed?('File.read("x"')
  end

  def test_it_waits_inside_another_node_and_in_a_loop
    g = Graph.load('nodes' => [{ 'id' => 'x', 'type' => 'series', 'inputs' => { 'count' => 3 } }])
    Script.write(g, 'name' => 'Double', 'code' => 'x * 2', 'inputs' => [{ 'name' => 'x', 'type' => 'number' }], 'outputs' => [{ 'name' => 'y', 'type' => 'number' }], 'values' => { 'x' => '@x' })
    g.add('id' => 'more', 'type' => 'add', 'inputs' => { 'a' => '@double_1', 'b' => 1 })
    loop_ = g.dup
    loop_.add('id' => 'l', 'type' => 'loop', 'inputs' => { 'node' => 'Double', 'times' => 5, 'a' => 1 })
    packed = g.edit([{ 'op' => 'make_node', 'ids' => %w[double_1 more], 'name' => 'Both' }])
    assert_match(/press Allow/, go(loop_).errors['l'])
    assert_match(/press Allow/, go(packed).errors['both'])
    allow(g)
    assert_equal [1, 3, 5].map(&:to_f), go(packed).values['both'].values.first.map(&:to_f)
    assert_equal 32, go(loop_).values['l'][:a]
  end

  def test_the_results
    assert_equal V3[1, 2, 3], result(code: '[1, 2, 3]', outputs: [{ name: 'p', type: 'point' }])
    assert_kind_of Mesh, result(code: "node('box', width: n * 10)", outputs: [{ name: 'b', type: 'mesh' }])
    assert_kind_of Curve, result(code: 'polyline([[0, 0, 0], [n, 1, 0]])', outputs: [{ name: 'c', type: 'curve' }])
    g = allow(written(code: '{ a: 1, b: "x" }', outputs: [{ name: 'a', type: 'number' }, { name: 'b', type: 'text' }]))
    assert_equal({ a: 1, b: 'x' }, go(g).values['zigzag_1'].slice(:a, :b))
  end

  def test_what_goes_wrong_is_said_with_its_line
    assert_match(/\ALine 2: undefined.*foo/, error(code: "1\nfoo + 1"))
    assert_match(/\ALine 2: Halt/, error(code: "1\nraise 'Halt'"))
    assert_match(/no input widht.*width/, error(code: "node('box', widht: 1)"))
    assert_match(/Output Points/, error(code: '"no point"'))
    assert_match(/\ALine 1: .+/, assert_raises(CricketError) { written(code: '(1 + ') }.message)
    assert_match(/word of Ruby/, assert_raises(CricketError) { written(inputs: [{ name: 'end' }]) }.message)
    assert_match(/Two inputs are called/, assert_raises(CricketError) { written(inputs: [{ name: 'a' }, { name: 'A' }]) }.message)
    assert_match(/End the script with \{ a: /, error(code: '3', outputs: [{ name: 'a', type: 'any' }, { name: 'b', type: 'any' }]))
  end

  def test_a_script_cannot_change_what_other_nodes_get
    g = Graph.load('nodes' => [{ 'id' => 'x', 'type' => 'series', 'inputs' => { 'count' => 3 } }])
    Script.write(g, 'name' => 'Greedy', 'code' => 'l.map! { 9 }', 'inputs' => [{ 'name' => 'l', 'type' => 'number', 'access' => 'list' }], 'outputs' => [{ 'name' => 'y', 'type' => 'number', 'access' => 'list' }], 'values' => { 'l' => '@x' })
    r = go(allow(g))
    assert_equal [9, 9, 9], r.values['greedy_1'][:y]
    assert_equal [0, 1, 2], r.values['x'].values.first
  end

  def test_a_loop_without_end_is_stopped
    old = Script::SECONDS
    Script.send(:remove_const, :SECONDS)
    Script.const_set(:SECONDS, 0.5)
    assert_match(/Stopped.*loop that never ends/, error(code: "loop { begin; loop { }; rescue StandardError; end }"))
  ensure
    Script.send(:remove_const, :SECONDS)
    Script.const_set(:SECONDS, old)
  end

  def test_code_that_tries_to_get_out_of_its_box_does_not_load
    # The inputs are part of the program text, so nothing but a plain name may be there.
    h = written.to_h
    h['blocks']['my:zigzag']['inputs'][0]['name'] = 'n=system("calc")'
    assert_raises(CricketError) { go(Graph.load(h)) }
  end

  def test_it_can_be_changed_and_not_overwritten_by_accident
    g = allow(written)
    Script.write(g, ZIGZAG.merge('id' => 'zigzag_1', 'inputs' => [{ 'name' => 'n', 'type' => 'int', 'default' => 2 }], 'code' => '[pt] * n'))
    assert_equal 2, go(allow(g)).values['zigzag_1'][:points].size
    g.add('id' => 'b', 'type' => 'script')
    assert_match(/already a node called/, assert_raises(CricketError) { Script.write(g, ZIGZAG.merge('id' => 'b')) }.message)
    assert_match(/is a script/, assert_raises(CricketError) { Blocks.unpack(g, 'zigzag_1') }.message)
  end

  def test_the_examples_run
    Script::EXAMPLES.each do |x|
      g = Graph.new('t')
      id = Script.write(g, x.transform_keys(&:to_s))
      r = go(allow(g))
      assert_empty r.errors, x['name']
      refute_empty r.values[id].values.first(1)
    end
  end

  def test_several_scripts_are_kept_for_every_recipe
    keep = ->(s, **o) { CanvasCommands.save_script({ 'script' => s }.merge(o.transform_keys(&:to_s))) }
    assert_equal %w[library script_kept], keep[ZIGZAG].map { |m| m[:t] }
    keep[ZIGZAG.merge('name' => 'Other')]
    assert_equal %w[Other Zigzag], Script.shelf[:mine].map { |m| m['name'] }.sort
    refute(Script.shelf[:mine].any? { |m| m['waits'] })
    assert_match(/already/, keep[ZIGZAG][0][:text])
    changed = ZIGZAG.merge('code' => '[pt]')
    assert_equal 'script_ask', keep[changed][0][:t]
    assert_includes Script.shelf[:mine].find { |m| m['name'] == 'Zigzag' }['code'], 'map'
    assert_match(/Replaced/, keep[changed, replace: true][-1][:text])
    assert_equal '[pt]', Script.shelf[:mine].find { |m| m['name'] == 'Zigzag' }['code']
    assert_equal 'script_bad', keep[ZIGZAG.merge('code' => '(((')][0][:t]
  end
end
