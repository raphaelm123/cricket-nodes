# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require 'tmpdir'
ENV['CRICKET_NODES'] = File.join(Dir.mktmpdir('cricket'), 'nodes')
Minitest.after_run { FileUtils.rm_rf(File.dirname(ENV['CRICKET_NODES'])) }
require_relative '../cricket/engine'

# Bad, odd and hostile scripts. Whatever a script does, the recipe has to go on with a clear message on that node, and the
# next node has to work as before.
class ScriptStressTest < Minitest::Test
  include Cricket

  def limit(seconds)
    old = Script::SECONDS
    Script.send(:remove_const, :SECONDS)
    Script.const_set(:SECONDS, seconds)
    yield
  ensure
    Script.send(:remove_const, :SECONDS)
    Script.const_set(:SECONDS, old)
  end

  # Runs the code between two other nodes. => [error or nil, value]
  def go(code, type: 'any', access: nil, inputs: [], values: {}, quick: 20)
    g = Graph.load('nodes' => [{ 'id' => 'a', 'type' => 'series', 'inputs' => { 'count' => 4 } }, { 'id' => 'z', 'type' => 'box' }])
    out = { 'name' => 'out', 'type' => type }
    out['access'] = access if access
    id = Script.write(g, 'name' => 'Odd one', 'code' => code, 'inputs' => inputs, 'outputs' => [out], 'values' => values)
    Script.allow(g.blocks['my:odd_one']['code'])
    g.add('id' => 'after', 'type' => 'panel', 'inputs' => { 'value' => "@#{id}" }) if Registry['panel']
    t = Time.now
    r = Evaluator.new.run(g)
    assert_operator Time.now - t, :<, quick, code
    assert r.values['z'], "the other nodes stopped after: #{code}"
    assert_equal 6, r.values['z'].values.first.faces.size, "a box is no longer a box after: #{code}"
    assert_equal [0, 1, 2, 3], r.values['a'].values.first.map(&:to_i), code
    e = r.errors[id]
    assert(e.nil? || (e.is_a?(String) && !e.strip.empty? && e.size < 700), "message: #{e.inspect[0, 200]} of #{code}")
    JSON.generate(e) if e
    [e, r.values.dig(id, :out)]
  end

  STOPPERS = {
    'exit' => /exit does not/, 'exit!' => /exit/, 'abort("x")' => /./, 'Kernel.exit' => /./, 'Kernel.abort' => /./, 'raise Exception, "deep"' => /deep/, 'raise Interrupt' => /./, 'throw :x' => /./, 'raise SystemExit' => /./,
    'def r(n) = r(n + 1); r(0)' => /./, 'raise NoMemoryError' => /./, 'Integer("x")' => /./, 'nil.foo' => /./, 'BasicObject.new.foo' => /./, 'raise' => /./, 'raise ""' => /./,
    'raise "a" * 5_000' => /./, "raise \"\\xFF\\xFE\"" => /./, 'require "no_such_thing"' => /./, 'return 5; foo' => nil, 'break 5' => nil, 'next 5' => nil, 'Thread.new { raise "x" }.join' => /./,
    'Class.new(StandardError) { def message = nil }.new.then { |e| raise e }' => /./, 'Class.new(StandardError) { def message = raise("again") }.new.then { |e| raise e }' => /./,
    'eval("1 +")' => /./, 'node("no")' => /There is no node/, 'node("script")' => nil, 'node("box", width: "x")' => /./, 'node("box", width: nil)' => nil, 'node(nil)' => /./,
    'node("loop")' => /./, 'polyline([])' => nil, 'polyline([1])' => /./, 'polyline(nil)' => /./, 'pt("x")' => nil, 'warn(nil)' => nil, 'warn("a" * 100_000)' => nil
  }.freeze

  def test_whatever_stops_a_script_is_told_on_the_node
    STOPPERS.each do |code, want|
      e, = go(code)
      want ? assert_match(want, e.to_s, code) : nil
    end
  end

  def test_endless_scripts_stop
    limit(0.4) do
      ['loop {}', 'while true; end', 'begin; raise "x"; rescue; retry; end', 'begin; loop {}; ensure; loop {}; end', 'def f = f2; def f2 = 1; while true; f; end', 'sleep', 'while true; begin; sleep 1; rescue Exception; end; end', 'a = []; loop { a << 1 }', '(1..).to_a', '(1..)', 'Enumerator.new { |y| loop { y << 1 } }',
       'Thread.new { loop {} }.join', 'Mutex.new.then { |m| m.lock; Thread.new { m.lock }.join }', 'begin; loop {}; ensure; x = 1; end', '(1..).each { |i| i }', 'begin; loop {}; rescue Exception; loop {}; end'].each do |code|
        e, = go(code, quick: 6)
        assert_match(/Stopped|too|end/i, e.to_s, code)
      end
    end
  end

  def test_a_script_that_fills_the_memory_is_stopped
    skip 'SketchUp does not run on Linux' if RUBY_PLATFORM.include?('linux')
    # Not a wrong number from somewhere else in what the system tells: it grows by what is taken.
    before = Guard.used
    assert_includes 5_000_000..20_000_000_000, before
    kept = 'x' * 300_000_000
    assert_in_delta 300_000_000, Guard.used - before, 60_000_000
    assert_equal 300_000_000, kept.size
    kept = nil
    out, why = Guard.run(20, memory: 200 * (1024**2)) { a = []; loop { a << ('x' * 1_000_000) } }
    assert_nil out
    assert_equal :memory, why
  end

  def test_nothing_is_stopped_afterwards
    30.times { |i| Guard.run(0.05) { sleep(0.03 + (i * 0.0015)) } }
    sleep 0.2
    assert_equal [5, nil], Guard.run(1) { 5 }
    assert_equal [[1, nil], nil], Guard.run(1) { Guard.run(1) { 1 } }
    assert_equal [[nil, :time], nil], Guard.run(2) { Guard.run(0.1) { loop {} } }
    assert_raises(ArgumentError) { Guard.run(1) { raise ArgumentError } }
    # Threads of a script end with it, or they would slow everything down from then on.
    n = Thread.list.size
    Guard.run(0.2) { Thread.new { loop {} }.join }
    Guard.run(1) { 3.times { Thread.new { sleep } } }
    Guard.run(1) { Guard.run(1) { Thread.new { loop {} } } }
    sleep 0.1
    assert_equal n, Thread.list.size
    assert_equal ThreadGroup::Default, Thread.current.group
  end

  RETURNS = ['nil', '[]', '[nil]', '[[], [nil]]', 'Object.new', 'BasicObject.new', '-> { 1 }', ':a', '"x"', '"\xFF"', '1/3r', 'Complex(1, 2)', '0.0/0', '1.0/0', '[0.0/0] * 3', 'pt(0.0/0)', 'pt(1.0/0, 0, 0)', '10**400', '1e300',
             'a = []; a << a; a', 'h = {}; h[:out] = h; h', '{ out: 1 }', '{ "out" => 1 }', '{ 1 => 2 }', '{ out: 1, more: 2 }', 'self', 'binding', 'Class', 'V3', 'Time.now', '1..5', '"a".."e"', '(1..3).each', '(1..3).lazy.map { |i| i }',
             'Struct.new(:a).new(1)', '[1, "a", nil, pt, [2]]', 'a = 1; 300.times { a = [a] }; a', 'a = 1; 60_000.times { a = [a] }; a', 'node("box")', '[node("box"), pt]', 'Mesh.new([], [])', 'Mesh.new([pt], [[0, 1, 2]])', 'Mesh.new([pt, pt(1), pt(0, 1)], [[0, 1, 9]])',
             'Mesh.new([1, 2, 3], [[0, 1, 2]])', 'Curve.allocate', 'Mesh.allocate', 'V3.allocate', 'Frame.new', 'true', 'method(:puts)', '$stdout', 'Float::NAN', '"5"', '" 7.5 "', '"[1, 2, 3]"', '[1, 2]', '[1, 2, 3, 4]', '[[1, 2, 3], [4, 5]]'].freeze

  # Every kind of result on every kind of output.
  def test_correcting_or_removing_incomplete_meshes_recovers_without_restarting
    ['out = Mesh.allocate', 'out = Mesh.new(nil, nil)'].each do |code|
      ev = Evaluator.new
      graph = Graph.load('nodes' => [{ id: 'other', type: 'box' }])
      spec = { 'name' => 'Odd one', 'code' => code, 'inputs' => [], 'outputs' => [{ 'name' => 'out', 'type' => 'mesh' }] }
      id = Script.write(graph, spec)
      Script.allow(code)
      assert_equal 6, ev.run(graph).values.fetch('other').fetch(:mesh).faces.size
      fixed = 'out = 42'
      Script.write(graph, spec.merge('id' => id, 'code' => fixed, 'outputs' => [{ 'name' => 'out', 'type' => 'number' }]))
      Script.allow(fixed)
      assert_equal 42, ev.run(graph).values.fetch(id).fetch(:out)
      Script.write(graph, spec.merge('id' => id))
      ev.run(graph)
      cleaned = graph.edit([{ 'op' => 'remove', 'id' => id }])
      2.times { assert_equal 6, ev.run(cleaned).values.fetch('other').fetch(:mesh).faces.size }
    end
  end

  def test_whatever_a_script_gives_back
    crashes = []
    Registry::TYPES.each do |type|
      [nil, 'list', 'grid'].each do |access|
        RETURNS.each do |code|
          go(code, type: type.to_s, access: access)
        rescue Minitest::Assertion, StandardError, SystemStackError, NoMemoryError => e
          crashes << "#{type} #{access} #{code}: #{e.class} #{e.message[0, 160]} #{(e.backtrace || [])[0]}"
        end
      end
    end
    assert_empty crashes, crashes.first(12).join("\n")
  end

  # Kinds of input, each with values that do not belong there.
  def test_whatever_goes_into_a_script
    odd = ['@a', '@z', '@nope', nil, 'x', '', [], [[]], [1, [2, [3]]], {}, { 'origin' => 1 }, true, 1e308, -1, '=1+']
    bad = []
    Registry::TYPES.each do |type|
      [nil, 'list', 'grid', 'tree'].each do |access|
        odd.each do |v|
          port = { 'name' => 'x', 'type' => type.to_s, 'default' => 1 }
          port['access'] = access if access
          go('x.class.to_s', type: 'text', inputs: [port], values: { 'x' => v })
        rescue CricketError
          nil # refused when it is written
        rescue Minitest::Assertion, StandardError, SystemStackError => e
          bad << "#{type} #{access} #{v.inspect}: #{e.class} #{e.message[0, 160]} #{(e.backtrace || [])[0]}"
        end
      end
    end
    assert_empty bad, bad.first(12).join("\n")
  end

  # A script gets the very shapes that other nodes use.
  def test_a_script_cannot_spoil_the_shapes_of_other_nodes
    box = { 'name' => 'b', 'type' => 'mesh' }
    ['b.verts.clear', 'b.faces.clear', 'b.faces[0] << 99', 'b.verts[0] = nil', 'b.verts.map! { |v| v * 2 }', 'b.instance_variable_set(:@verts, [])', 'b.verts[0].instance_variable_set(:@x, 9)', 'b.holes[0] = [[1, 2, 3]]'].each do |code|
      go("#{code}; b", type: 'mesh', inputs: [box], values: { 'b' => '@z' })
    end
    go('l.clear; l', access: 'list', inputs: [{ 'name' => 'l', 'type' => 'number', 'access' => 'list' }], values: { 'l' => '@a' })
  end

  def test_odd_program_text
    ["__END__\nfoo", "=begin\nx", "=begin\nx\n=end\n5", "end\n5", "end; ->() do", '5 }', '5; }; {', "<<A\nx", "<<A\nx\nA\n", '"', "'", '%w[', '#{', "\u0000", "5 # \u{1F600} é", "5\r\n6", "\t\t5", ';' * 5000, "x\u2028y", '@@a', '$', 'BEGIN { }', 'END { }', 'yield', 'super', 'retry', 'break', 'return', 'class A; end', 'def a; end',
     'module Cricket; end', 'A = 1; A', '1 if', 'case', 'puts 1', 'gets', '`echo 1`.to_s', "'" * 9999, '(' * 3000, "#{'(' * 3000}1#{')' * 3000}", "1#{'+1' * 20_000}", "a#{'.a' * 20_000}", '[' * 5000, 'if 1;' * 3000, '!' * 20_000 + '1', '-> {' * 3000, 'redo',  "a = 1\n" * 20_000, "\xFF".dup.force_encoding('UTF-8')].each do |code|
      go(code)
    rescue CricketError => e
      assert e.message.size < 700, e.message[0, 200]
    end
  end

  def test_many_scripts_and_many_items
    g = Graph.load('nodes' => [{ 'id' => 'a', 'type' => 'series', 'inputs' => { 'count' => 3000 } }])
    last = '@a'
    30.times { |i| id = Script.write(g, 'name' => "S#{i}", 'code' => "x + #{i}", 'inputs' => [{ 'name' => 'x', 'type' => 'number' }], 'outputs' => [{ 'name' => 'y', 'type' => 'number' }], 'values' => { 'x' => last }); last = "@#{id}" }
    g.blocks.each_value { |b| Script.allow(b['code']) if b['code'] }
    t = Time.now
    r = Evaluator.new.run(g)
    assert_empty r.errors
    assert_equal 435, r.values[last[1..]].values.first[0]
    assert_operator Time.now - t, :<, 25
    puts "90 000 script runs: #{(Time.now - t).round(1)} s"
  end
end
