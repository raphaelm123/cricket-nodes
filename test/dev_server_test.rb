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
