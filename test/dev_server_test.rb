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
end
