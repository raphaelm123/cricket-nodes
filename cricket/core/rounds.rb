# frozen_string_literal: true

require 'digest'

module Cricket
  # Loops: runs one of the recipe's own nodes again and again, each time on its own results.
  # The first output goes back into the first input, the second into the second and so on; an output and an input with
  # the same name go together wherever they are. An input called Round gets 1, 2, 3 ...
  module Rounds
    MOST = 10_000
    NODE = 'loop'
    START = %i[a b c d].freeze
    COUNT = 'round'
    HELD = 'held:any'

    module_function

    # The id of the own node a loop runs, given by its name or id. nil if there is none.
    def target(type, inputs, blocks)
      return unless type == NODE

      name = inputs['node'].to_s.strip
      return name if blocks.key?(name)

      blocks.find { |_, b| b['name'].to_s.casecmp?(name) }&.first
    end

    def stamp(node, graph)
      whole = graph.origin
      id = target(NODE, node.inputs, whole.blocks) or return 'none'
      Digest::MD5.hexdigest(Blocks.used(whole, [id]).to_a.inspect)
    end

    def run(node, args, graph, context, seconds)
      id = target(NODE, node.inputs, graph.blocks)
      raise CricketError, missing([args[:node]].flatten.compact.first, graph) unless id

      times = [args[:times]].flatten.compact
      raise CricketError, "Times: give one number, not #{times.empty? ? 'an empty list' : "a list of #{times.size}"}" unless times.size == 1

      raise CricketError, "#{Coerce.text(times[0])} rounds is too many. Use at most #{MOST}" if times[0] > MOST

      block = graph.blocks[id]
      ins = block['inputs'].reject { |p| round?(p) }
      raise CricketError, "'#{block['name']}' needs an input and an output that belong together" if ins.empty? || block['outputs'].empty?

      state = ins.each_with_index.to_h { |p, i| [p['name'], START[i] && args[START[i]]] }.compact
      back = links(ins, block['outputs'])
      counter = block['inputs'].find { |p| round?(p) }
      eng = Evaluator.new(budget: seconds)
      ends = now + seconds
      history = []
      out = {}
      times[0].times do |i|
        raise CricketError, "Stopped in round #{i + 1}: this takes too long. Use fewer rounds" if now > ends

        out = once(eng, graph, id, counter ? state.merge(counter['name'] => i + 1) : state, i, context)
        back.each { |o, p| state[p] = out[o] }
        history << out[block['outputs'].first['name']]
        break if out.any? && back.keys.all? { |o| nothing?(out[o]) } # everything has gone
      end
      finals = block['outputs'].map { |o| out[o['name']] }
      { a: finals[0], b: finals[1], c: finals[2], d: finals[3], every_a: history }
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    def round?(port) = port['name'] == COUNT || port['label'].to_s.downcase == COUNT
    def nothing?(v) = v.nil? || (v.is_a?(Array) && v.flatten.compact.empty?)

    def missing(name, graph)
      have = graph.blocks.each_value.map { |b| b['name'] }
      return 'Make a node of your own first (select nodes and press Ctrl+M), then choose it here' if have.empty?

      "#{name.to_s.empty? ? 'Choose the node to repeat' : "There is no node of your own called '#{name}'"}. Use one of: #{have.join(', ')}"
    end

    # { output name => input name }
    def links(ins, outs)
      key = ->(p) { (p['label'] || p['name']).to_s.downcase }
      pairs = outs.to_h { |o| [o['name'], ins.find { |i| i['name'] == o['name'] || key.(i) == key.(o) }&.fetch('name')] }
      outs.each_with_index do |o, i|
        pairs[o['name']] ||= ins[i]['name'] if ins[i] && !pairs.value?(ins[i]['name'])
      end
      pairs.compact
    end

    def once(eng, graph, id, state, round, context)
      g = Graph.new('round')
      g.share(graph.blocks)
      inputs = state.to_h do |name, v|
        g.nodes[name] = Graph::Node.new(id: name, type: HELD, inputs: { 'round' => round, 'at' => v.object_id }).tap { |n| n.spec = held(v) }
        [name, { 'from' => "#{name}.value" }]
      end
      g.nodes['do it'] = Graph::Node.new(id: 'do it', type: id, inputs: inputs).tap { |n| n.spec = g.spec(id) }
      r = eng.run(g, context)
      bad = r.errors['do it'] || r.errors.values.first
      raise CricketError, "Round #{round + 1}: #{bad}" if bad

      (r.warnings['do it'] || []).each { |w| context.warn(w) }
      r.values['do it'].transform_keys(&:to_s)
    end

    # A node that simply has this value, whatever it is.
    def held(value)
      NodeType.new(HELD, 'Value', category: 'Lists', doc: '').tap do |t|
        t.input :round, :int
        t.input :at, :int
        t.output :value, :any
        t.compute { { value: value } }
      end
    end
  end

  node Rounds::NODE, 'Repeat a node', category: 'Lists', keywords: %w[loop anemone iterate recursive feedback rounds again grow],
       doc: 'Runs one of your own nodes many times, each time on its own results. The first output goes back into the first input, the second into the second, or by name when the names are the same. An input called Round gets 1, 2, 3 ...' do
    input :node, :text, default: '', wire: false, doc: 'The name of a node of your own in this recipe'
    input :times, :int, default: 10, min: 1, max: 5000
    input :a, :any, access: :tree, label: 'Start A', required: false, doc: 'What the first input begins with'
    input :b, :any, access: :tree, label: 'Start B', required: false
    input :c, :any, access: :tree, label: 'Start C', required: false
    input :d, :any, access: :tree, label: 'Start D', required: false
    output :a, :any, access: :tree, label: 'A', doc: 'The first output after the last round'
    output :b, :any, access: :tree, label: 'B'
    output :c, :any, access: :tree, label: 'C'
    output :d, :any, access: :tree, label: 'D'
    output :every_a, :any, access: :tree, label: 'A of every round', doc: 'The first output of each round, as a list'
    compute { raise CricketError, 'This node only runs inside a recipe' }
  end
end
