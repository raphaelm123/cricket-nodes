# frozen_string_literal: true

# Runs every node of the library through the real evaluator: once with sensible input, and then with
# each input in turn set to something silly. Nothing may crash, hang or give broken geometry.
require 'minitest/autorun'
require 'timeout'
require_relative '../cricket/engine'

class EveryNodeTest < Minitest::Test
  include Cricket

  SOURCES = [
    { id: 'mesh', type: 'box', inputs: { width: 300, depth: 200, height: 400 } },
    { id: 'chairs', type: 'place', inputs: { shape: '@mesh', planes: [[0, 0, 0]] } },
    { id: 'peg', type: 'cylinder', inputs: { radius: 40, height: 900 } },
    { id: 'curve', type: 'polyline', inputs: { points: [[0, 0, 0], [600, 0, 0], [600, 400, 0], [900, 500, 0]] } },
    { id: 'ring', type: 'rectangle', inputs: { width: 900, height: 600 } },
    { id: 'ring2', type: 'rectangle', inputs: { plane: [0, 0, 700], width: 500, height: 200 } },
    { id: 'rings', type: 'polyline', inputs: { points: [[[0, 0, 0], [400, 0, 0], [400, 300, 0]], [[0, 0, 500], [500, 0, 500], [400, 400, 500]]], closed: true } },
    { id: 'open2', type: 'line', inputs: { from: [[0, 0, 0], [0, 500, 100]], to: [[1000, 0, 0], [1000, 500, 300]] } },
    { id: 'surface', type: 'surface_from_function', inputs: { formula: 'a * sin(180*u) * sin(180*v)', width: 2000, depth: 1500, nx: 8, ny: 8, a: 400 } },
    { id: 'photo', type: 'picture', inputs: {} },
    { id: 'snap', type: 'assembly_part', inputs: { geometry: '@mesh' } },
    { id: 'sheet', type: 'fold_pattern', inputs: { columns: 3, rows: 3 } },
    { id: 'made', type: 'how_made', inputs: { parts: '@mesh' } },
    { id: 'pts', type: 'random_points', inputs: { count: 14, size_x: 1500, size_y: 1200, seed: 3 } }
  ].freeze
  BY_TYPE = { number: 2, int: 2, bool: true, text: 'x', point: [100, 200, 300], vector: [0, 0, 250], plane: [50, 50, 0], curve: '@curve',
              surface: '@surface', mesh: '@mesh', field: '@mesh', geometry: '@mesh', color: '#336699', any: 3 }.freeze
  LISTS = { number: [1, 2, 3, 4], int: [0, 1, 2, 1], bool: [true, false, true, true], text: %w[a b], point: '@pts', vector: [[0, 0, 100], [0, 50, 100]],
            plane: '@pts', curve: ['@rings'], surface: ['@surface'], mesh: ['@mesh'], field: ['@mesh'], geometry: ['@mesh'], color: ['#336699', '#ffcc00'], any: [5, 6, 7, 8] }.freeze
  # Stands in for things picked in SketchUp.
  PICKED = Struct.new(:meshes, :curves, :points, :places, :key, :note, :components).new([Solids.box(Frame.new, 0, 300, 0, 200, 0, 400)], [Curve.new([V3::O, V3.new(500, 0, 0)])], [V3::O], [Frame.new], 1, nil,
                      [Instance.new(Original.new([Solids.box(Frame.new, 0, 300, 0, 200, 0, 400)], title: 'Chair', ids: [1, 'a']))])
  # An own node for Repeat a node.
  BLOCKS = { 'my:step' => { name: 'Step', inputs: [{ name: 'shape', label: 'Shape', type: 'any' }], outputs: [{ name: 'out', label: 'Out', type: 'any', from: 'm.geometry' }],
                            nodes: [{ id: 'm', type: 'move', inputs: { geometry: { from: 'in:shape' }, by: [10, 0, 5] } }] } }.freeze
  # Nodes that need something particular.
  SAMPLES = JSON.parse(File.read(File.join(__dir__, 'fixtures', 'node_samples.json'), encoding: 'UTF-8')).freeze

  def inputs_for(n)
    given = SAMPLES[n.id] || {}
    n.inputs.each_value.with_object({}) do |p, h|
      if given.key?(p.name.to_s) then h[p.name.to_s] = given[p.name.to_s]
      elsif p.required then h[p.name.to_s] = p.access == :item || p.access == :tree ? BY_TYPE[p.type] : LISTS[p.type]
      end
    end
  end

  def run_node(n, inputs)
    g = Graph.load(JSON.parse(JSON.generate(nodes: SOURCES + [{ id: 'it', type: n.id, inputs: inputs }], blocks: BLOCKS)))
    Evaluator.new.run(g, Context.new(picks: { 'picked' => PICKED }))
  end

  def walk(v, &b) = v.is_a?(Array) ? v.each { |x| walk(x, &b) } : b.(v)

  def assert_sound(n, values, what)
    values.each do |port, tree|
      walk(tree) do |v|
        case v
        when Float then assert v.finite?, "#{n.id}.#{port} #{what}: #{v}"
        when V3 then assert v.finite?, "#{n.id}.#{port} #{what}: a point is not a number"
        when Curve then assert v.points.all?(&:finite?), "#{n.id}.#{port} #{what}: a curve point is not a number"
        when Mesh
          assert v.verts.all?(&:finite?), "#{n.id}.#{port} #{what}: a mesh point is not a number"
          assert v.faces.all? { |f| f.all? { |i| i.is_a?(Integer) && i >= 0 && i < v.verts.size } }, "#{n.id}.#{port} #{what}: a face uses a missing point"
        end
      end
    end
  end

  def test_every_node_gives_a_result
    bad = Registry.nodes.each_value.filter_map do |n|
      # script is empty until somebody writes something in it, a note is only text, and a tag needs a model. See script_test.rb and basics_test.rb.
      next if %w[script note tagged_geometry].include?(n.id)

      r = run_node(n, inputs_for(n))
      next "#{n.id}: #{r.errors['it']}" if r.errors['it']

      out = r.values['it']
      empty = out.select { |_, v| v.nil? || [v].flatten.compact.empty? }.keys
      assert_sound(n, out, 'with sensible input')
      "#{n.id}: gives nothing" if empty.size == out.size
    end
    assert_empty bad, bad.join("\n")
  end

  SILLY = [0, -5, 1e7, 0.0001, [], [[]], [nil], 'nonsense', [0, 0, 0], [[0, 0, 0], [0, 0, 0]], '@curve', '@mesh', [1, 2, 3, 4, 5]].freeze

  LIMIT = (ENV['LIMIT'] || 4).to_i # seconds; raise it on a busy computer
  Hang = Class.new(Exception) # not a StandardError, so that the evaluator does not catch it

  # The message a person gets must be about their recipe, never about the inside of the program.
  INSIDE = /\A\w*(Error|Exception): |undefined|nil|NilClass|NoMethod|wrong number|can't be coerced|cannot be coerced|comparison of|no implicit|Cricket::|internal/i

  def test_silly_input_is_refused_politely
    slice, of = (ENV['SLICE'] || '0/1').split('/').map(&:to_i)
    slow = []
    bad = Registry.nodes.values.each_with_index.select { |_, i| i % of == slice }.flat_map do |n, _|
      good = inputs_for(n)
      n.inputs.each_value.flat_map do |p|
        SILLY.filter_map do |v|
          next if !p.wire && v.to_s.start_with?('@')

          t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          begin
            r = Timeout.timeout(LIMIT, Hang) { run_node(n, good.merge(p.name.to_s => v)) }
          rescue CricketError
            next
          rescue Hang
            next "#{n.id}.#{p.name} = #{v.inspect}: still busy after #{LIMIT} seconds"
          rescue StandardError, SystemStackError, NoMemoryError => e
            next "#{n.id}.#{p.name} = #{v.inspect}: CRASH #{e.class} #{e.message[0, 120]}"
          end
          s = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t
          slow << "#{n.id}.#{p.name} = #{v.inspect}: #{s.round(1)} s" if s > LIMIT * 0.75
          e = r.errors['it']
          next "#{n.id}.#{p.name} = #{v.inspect}: #{e}" if e && e.match?(INSIDE)

          next if r.values['it'] && Evaluator.summary(r.values['it'].values)[:count].to_i > 200_000

          begin
            assert_sound(n, r.values['it'], "with #{p.name} = #{v.inspect}") if r.values['it']
            nil
          rescue Minitest::Assertion => e
            e.message
          end
        end
      end
    end
    puts "slow: #{slow.join('; ')}" if slow.any?
    assert_empty bad, "#{bad.size} problems\n#{bad.join("\n")}"
  end
end
