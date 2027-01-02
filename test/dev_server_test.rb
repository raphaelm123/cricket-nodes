# frozen_string_literal: true

require 'minitest/autorun'
require 'net/http'
require_relative '../tools/dev_server'

class DevServerTest < Minitest::Test
  def setup
    @server = Cricket::DevServer.new(0, File.join(__dir__, 'fixtures'))
    @thread = Thread.new { @server.run }
  end

  def teardown
    @server.stop
    @thread.join(1)
  end

  def http = Net::HTTP.new('127.0.0.1', @server.port)
  def rpc(msg) = JSON.parse(http.post('/rpc', JSON.generate(msg)).body)

  def test_page_and_scripts
    assert_match(/<title>Cricket/, http.get('/').body)
    assert_equal '200', http.get('/editor.js').code
    assert_equal '404', http.get('/../engine.rb').code
    assert_equal '403', http.get('/', { 'Host' => 'example.com' }).code
  end

  def test_ready
    init, components = rpc(t: 'ready')
    assert_equal %w[init components], [init['t'], components['t']]
    assert(init['nodes'].any? { |n| n['id'] == 'slider' })
    assert(init['examples'].any? { |e| e['id'] == 'numbers' })
  end

  def test_preview_describes_wires_without_copying_input_values
    rows = Cricket::ExamplePreview.rows('nodes' => [
      { 'id' => 'a', 'type' => 'slider', 'inputs' => { 'value' => 523 } },
      { 'id' => 'b', 'type' => 'box', 'inputs' => { 'width' => '@a.value' } },
      { 'id' => 'c', 'type' => 'output', 'inputs' => { 'geometry' => { 'from' => ['b.mesh', 'b.mesh'] } } }
    ])
    assert_equal [['slider', []], ['box', [0]], ['output', [1]]], rows
  end

  def test_recovery_opens_a_separate_component
    before = rpc(t: 'example', id: 'numbers').first
    copy, result, = rpc(t: 'create_copy', graph: { name: 'Test panel', nodes: [{ id: 'part', type: 'box' }] })
    refute_equal before['ref'], copy['ref']
    assert result['ok'], result.inspect
    assert_equal before['graph'], rpc(t: 'open', ref: before['ref']).first['graph']
  end

  def test_thumbnail_only_reads_the_active_recipe
    graph = rpc(t: 'create_copy', graph: { name: 'Thumbnail', nodes: [{ id: 'm', type: 'box' }] }).first
    message = { t: 'thumbnail', ref: graph['ref'], node: 'm', ticket: 42 }
    sample = rpc(message).first
    assert_equal 42, sample['ticket']
    assert_equal 'thumbnail', sample['t']
    assert_equal 24, sample['lines'].size
    rpc(t: 'new')
    assert_empty rpc(message).first['lines']
  end

  def test_open_set_and_inspect
    graph, result, = rpc(t: 'example', id: 'numbers')
    assert_equal 'graph', graph['t']
    assert result['ok'], result.inspect
    r = rpc(t: 'set', node: 'count', input: 'value', value: 4, final: false, rev: 7).first
    assert_equal 7, r['rev']
    assert_equal 4, r['nodes']['count']['outputs']['value']['sample'].first.to_i
    v = rpc(t: 'inspect', node: 'count', port: 'value', limit: 10).first
    assert_equal({ 't' => 'values_of', 'node' => 'count', 'port' => 'value', 'items' => ['4'], 'total' => 1 }, v)
  end

  def test_unknown_nodes_do_not_stop_the_rest
    g = { nodes: [{ id: 'a', type: 'slider', inputs: { value: 3 } }, { id: 'b', type: 'from_the_future', inputs: { x: '@a' } }, { id: 'c', type: 'toggle', inputs: { odd: 1 } }] }
    rpc(t: 'new')
    r = rpc(t: 'graph', graph: g, rev: 2).first
    refute r['ok']
    assert_nil r['nodes']['a']['error']
    assert_match(/no node type/, r['nodes']['b']['error'])
    assert_match(/no input 'odd'/, r['nodes']['c']['error'])
  end

  def test_loops_and_bad_requests
    rpc(t: 'new')
    g = { nodes: [{ id: 'a', type: 'curve_map', inputs: { x: '@b' } }, { id: 'b', type: 'curve_map', inputs: { x: '@a' } }] }
    assert_match(/loop/, rpc(t: 'graph', graph: g, rev: 3).first['error'])
    assert_equal 'toast', rpc(t: 'nonsense').first['t']
    assert_equal '400', http.post('/rpc', '{').code
  end

  # ---- pages, edits and runs (docs/CONTRACT.md, "browser only") ----------------

  RECIPE = { 'name' => 'A box', 'nodes' => [
    { 'id' => 's', 'type' => 'slider', 'inputs' => { 'value' => 10, 'max' => 500 } }, { 'id' => 'b', 'type' => 'box', 'inputs' => { 'width' => '@s' } },
    { 'id' => 'o', 'type' => 'output', 'inputs' => { 'geometry' => '@b' } }
  ] }.freeze
  LOOP = { 'nodes' => [{ 'id' => 'a', 'type' => 'curve_map', 'inputs' => { 'x' => '@b' } }, { 'id' => 'b', 'type' => 'curve_map', 'inputs' => { 'x' => '@a' } }] }.freeze

  def fresh_host = Cricket::DevHost.new([File.join(__dir__, 'fixtures')])
  def copy(graph) = JSON.parse(JSON.generate(graph))

  # Like the page: every message has its tab, and keys are text.
  def ask(host, page, t, **rest) = JSON.parse(JSON.generate(host.call(copy({ t: t, tab: page, **rest }))))

  def opened(host, page, graph = RECIPE)
    ask(host, page, 'ready')
    ask(host, page, 'create_copy', graph: graph, edit: 1).first['ref']
  end

  def test_an_earlier_page_changes_nothing
    host = fresh_host
    ref = opened(host, 'a')
    ask(host, 'a', 'set', ref: ref, edit: 2, rev: 2, node: 's', input: 'value', value: 20, final: true)
    ask(host, 'b', 'ready')
    assert_equal [{ 't' => 'elsewhere' }], ask(host, 'a', 'set', ref: ref, edit: 3, rev: 9, node: 's', input: 'value', value: 30, final: true)
    assert_equal [{ 't' => 'elsewhere' }], ask(host, 'a', 'new', edit: 3)
    graph, result, components = ask(host, 'b', 'open', ref: ref, edit: 1)
    assert_equal 20, graph['graph']['nodes'].first['inputs']['value']
    refute_equal 9, result['rev']
    assert_equal 1, components['items'].size
  end

  def test_take_over_brings_the_recipe_as_it_is_now
    host = fresh_host
    ref = opened(host, 'a')
    ask(host, 'b', 'ready')
    ask(host, 'b', 'open', ref: ref, edit: 1)
    ask(host, 'b', 'set', ref: ref, edit: 2, rev: 2, node: 's', input: 'value', value: 44, final: true)
    answer = ask(host, 'a', 'take_over', edit: 1)
    assert_equal %w[init graph result components], answer.map { |m| m['t'] }
    assert_equal [ref, 44], [answer[1]['ref'], answer[1]['graph']['nodes'].first['inputs']['value']]
    assert_equal [ref, 1], answer[2].values_at('ref', 'edit')
    assert_equal [{ 't' => 'elsewhere' }], ask(host, 'b', 'work_out', ref: ref, edit: 2)
    assert_equal %w[init components], ask(fresh_host, 'a', 'take_over').map { |m| m['t'] }
  end

  def named(name, value) = { 'cricket' => 1, 'name' => name, 'nodes' => [{ 'id' => 's', 'type' => 'slider', 'inputs' => { 'value' => value } }] }
  def names(answer) = answer.find { |m| m['t'] == 'components' }['items'].map { |c| c['name'] }

  # After a restart only the page has it.
  def test_a_recipe_that_only_the_page_has_is_kept_when_another_is_opened
    host = fresh_host
    ask(host, 'b', 'ready')
    ask(host, 'b', 'create_copy', graph: named('Theirs', 1), edit: 1)
    keep = { ref: 'doc-old-1', graph: named('Mine', 7), changed: false }
    answer = ask(host, 'a', 'take_over', edit: 3, keep: keep)
    assert_equal 'Theirs', answer[1]['graph']['name']
    assert_equal %w[Theirs Mine], names(answer)
    assert_equal [%w[toast info], true], [answer.last.values_at('t', 'level'), answer.last['text'].include?("'Mine'")]
    assert_equal 7, ask(host, 'a', 'open', ref: 'doc-old-1', edit: 3).first['graph']['nodes'].first['inputs']['value']
    host = fresh_host
    assert_equal %w[Mine Untitled], names(ask(host, 'a', 'new', edit: 3, keep: keep))
    [{ ref: 5, graph: named('x', 1) }, { ref: 'doc-old-2', graph: { nodes: 3 } }, { ref: 'doc-old-2' }, 'x'].each { |k| assert_equal 2, names(ask(host, 'a', 'open', ref: 'doc-old-1', edit: 3, keep: k)).size }
  end

  def test_a_change_that_came_too_late_is_kept_as_a_copy
    host = fresh_host
    ref = opened(host, 'a', named('Tower', 1))
    ask(host, 'b', 'ready')
    ask(host, 'b', 'open', ref: ref, edit: 1)
    ask(host, 'b', 'set', ref: ref, edit: 2, rev: 2, node: 's', input: 'value', value: 35, final: true)
    late = { ref: ref, graph: named('Tower', 12), changed: true }
    answer = ask(host, 'a', 'take_over', edit: 2, keep: late)
    assert_equal 35, answer[1]['graph']['nodes'].first['inputs']['value'], 'what was done there comes along'
    assert_equal ['Tower', 'Tower (kept)'], names(answer)
    assert_includes answer.last['text'], "'Tower (kept)'"
    assert_equal 2, names(ask(host, 'a', 'take_over', edit: 2, keep: late)).size, 'once is enough'
    # Without a change of its own, and with the same as here, there is nothing to keep.
    assert_equal %w[init graph result components], ask(host, 'a', 'take_over', edit: 2, keep: late.merge(changed: false)).map { |m| m['t'] }
    assert_equal 2, names(ask(host, 'a', 'take_over', edit: 2, keep: { ref: ref, graph: named('Tower', 35), changed: true })).size
    # The tab at work is the one that knows best, also when its last change is still on its way.
    ask(host, 'a', 'new', edit: 3, keep: { ref: ref, graph: named('Tower', 36), changed: true })
    assert_equal 36, ask(host, 'a', 'open', ref: ref, edit: 3).first['graph']['nodes'].first['inputs']['value']
  end

  def test_a_lower_edit_is_refused
    host = fresh_host
    ref = opened(host, 'a', RECIPE)
    result = ask(host, 'a', 'set', ref: ref, edit: 5, rev: 2, node: 's', input: 'value', value: 50, final: true).first
    assert_equal 5, result['edit']
    assert_equal [{ 't' => 'refused', 'edit' => 5 }], ask(host, 'a', 'set', ref: ref, edit: 4, rev: 3, node: 's', input: 'value', value: 40, final: true)
    assert_equal [{ 't' => 'refused', 'edit' => 5 }], ask(host, 'a', 'graph', ref: ref, edit: 4, rev: 4, graph: LOOP)
    graph, again, = ask(host, 'a', 'open', ref: ref, edit: 5)
    assert_equal [50, result['run'] + 1], [graph['graph']['nodes'].first['inputs']['value'], again['run']]
    # A page that was loaded again counts from the start.
    ask(host, 'a', 'ready')
    assert_equal 'result', ask(host, 'a', 'set', ref: ref, edit: 1, rev: 1, node: 's', input: 'value', value: 60, final: true).first['t']
  end

  def test_run_rises
    host = fresh_host
    ask(host, 'a', 'ready')
    _, first, = ask(host, 'a', 'create_copy', graph: RECIPE, edit: 1)
    ref = first['ref']
    bad = ask(host, 'a', 'graph', ref: ref, edit: 2, rev: 2, graph: LOOP).first
    assert bad['error']
    assert_equal [ref, 2], bad.values_at('ref', 'edit')
    again = ask(host, 'a', 'graph', ref: ref, edit: 3, rev: 3, graph: RECIPE).first
    all = ask(host, 'a', 'work_out', ref: ref, edit: 3).first
    lost = ask(host, 'a', 'set', ref: ref, edit: 4, rev: 4, node: 'nobody', input: 'x', value: 1).first
    assert lost['error']
    runs = [first, bad, again, all, lost].map { |r| r['run'] }
    assert_equal runs.uniq.sort, runs
    assert_equal [first['server']], [first, bad, again, all, lost].map { |r| r['server'] }.uniq
    assert_match(/\A[a-z]{8}\z/, first['server'])
    assert_match(/\Adoc-#{first['server']}-\d+\z/, ref)
    assert_equal again['rev'], all['rev']
  end

  def test_set_for_another_recipe_asks_for_all_of_it
    host = fresh_host
    first = opened(host, 'a')
    second = ask(host, 'a', 'create_copy', graph: RECIPE, edit: 2).first['ref']
    change = { edit: 3, rev: 3, node: 's', input: 'value', value: 70, final: true }
    assert_equal [{ 't' => 'resend' }], ask(host, 'a', 'set', ref: first, **change)
    assert_equal [{ 't' => 'resend' }], ask(host, 'a', 'work_out', ref: first, edit: 3)
    [first, second].each { |r| assert_equal 10, ask(host, 'a', 'open', ref: r, edit: 3).first['graph']['nodes'].first['inputs']['value'] }
    assert_equal [{ 't' => 'resend' }], ask(fresh_host, 'a', 'set', ref: first, **change)
  end

  def test_after_a_restart_a_whole_recipe_is_taken
    old = fresh_host
    ref = opened(old, 'a')
    host = fresh_host
    result = ask(host, 'a', 'graph', ref: ref, edit: 8, rev: 8, graph: RECIPE).first
    assert_equal [ref, 8, 1], result.values_at('ref', 'edit', 'run')
    refute_includes ref, result['server']
    assert_equal ref, ask(host, 'a', 'new', edit: 8).last['items'].first['ref']
  end

  def test_a_drawing_sheet_still_has_its_page_number
    host = fresh_host
    opened(host, 'a')
    assert_equal({ 't' => 'page', 'node' => 'b', 'names' => [], 'text' => 'Repair this node first' }, ask(host, 'a', 'page', node: 'b', page: 2).first)
  end

  def test_a_file_opens_exactly_as_it_is
    host = fresh_host
    before = opened(host, 'a')
    file = { 'cricket' => 1, 'name' => 'From later', 'wires' => 'curvy', 'nodes' => [
      { 'id' => 'a', 'type' => 'box', 'inputs' => { 'width' => 30, 'shine' => 5 }, 'pos' => [1, 2] }, { 'id' => 'b', 'type' => 'from_the_future', 'inputs' => { 'x' => '@a' }, 'odd' => true }
    ] }
    graph, result, components = ask(host, 'a', 'open_file', graph: file, edit: 2)
    assert_equal file, graph['graph']
    refute_equal before, graph['ref']
    assert_equal [graph['ref'], 2], result.values_at('ref', 'edit')
    assert_match(/no node type/, result['nodes']['b']['error'])
    assert_match(/no input 'shine'/, result['nodes']['a']['error'])
    assert_equal [before, graph['ref']], components['items'].map { |c| c['ref'] }
    assert_equal 'A box', ask(host, 'a', 'open', ref: before, edit: 2).first['graph']['name']
  end

  def test_something_else_than_a_recipe_does_not_open
    host = fresh_host
    ref = opened(host, 'a')
    [{ 'nodes' => 3 }, { 'nodes' => [1] }, { 'nodes' => [{ 'id' => 'a' }] }, { 'nodes' => [{ 'id' => 'a', 'type' => 'box', 'inputs' => 7 }] }, {}, [], 'text', nil].each do |file|
      assert_equal [{ 't' => 'toast', 'level' => 'error', 'text' => 'This file is not a Cricket recipe' }], ask(host, 'a', 'open_file', graph: file, edit: 2), file.inspect
    end
    assert_equal 'result', ask(host, 'a', 'set', ref: ref, edit: 3, rev: 3, node: 's', input: 'value', value: 11, final: true).first['t']
  end

  def test_messages_without_a_tab_are_always_answered
    host = fresh_host
    ref = opened(host, 'a')
    answer = JSON.parse(JSON.generate(host.call('t' => 'set', 'rev' => 4, 'node' => 's', 'input' => 'value', 'value' => 12)))
    assert_equal ['result', 4, ref, nil], answer.first.values_at('t', 'rev', 'ref', 'edit')
  end
end
