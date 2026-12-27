# frozen_string_literal: true

module Cricket
  # Nodes a person made out of other nodes. The definition travels in the recipe, so the file works anywhere:
  #   "blocks": { "my:bolt": { "name": "Bolt", "doc": "...", "nodes": [...],
  #       "inputs":  [ { "name": "radius", "label": "Radius", "type": "number", "default": 5, "min": 0 } ],
  #       "outputs": [ { "name": "mesh", "label": "Mesh", "type": "mesh", "from": "body.mesh" } ] } }
  # Inside, a wire from "in:radius" stands for that input. Before a recipe runs, every such node is replaced by
  # its contents, so lists go through it exactly as if the nodes had never been packed.
  module Blocks
    PREFIX = 'my:'
    CATEGORY = 'My nodes'
    INLET = 'in:'
    NAME = /\Amy:[a-z0-9_]{1,40}\z/ # also the name of a file, so nothing else is let in
    DEEPEST = 12
    MOST = 20_000
    PORT = %w[name label type access doc default min max step options required].freeze
    # These belong to the model or to Entity Info, so they stay outside.
    OUTSIDE = %w[output model_geometry tagged_geometry drawn_curves drawn_points drawn_faces cut_file goal export].freeze
    PLAIN = %w[slider toggle choice text colour].freeze # these turn into inputs

    module_function

    def id_for(name)
      slug = name.to_s.downcase.gsub(/[^a-z0-9]+/, '_').gsub(/\A_+|_+\z/, '')[0, 40].to_s
      raise CricketError, 'Give the node a name with letters or digits' if slug.empty?

      PREFIX + slug
    end

    def read(list)
      return {} unless list.is_a?(Hash)

      list.each do |id, b|
        fine = id.match?(NAME) && b.is_a?(Hash) && b['nodes'].is_a?(Array) && (b['code'].nil? || b['code'].is_a?(String)) && b['inputs'].is_a?(Array) && b['outputs'].is_a?(Array)
        fine &&= b['nodes'].all? { |n| n.is_a?(Hash) && n['type'].is_a?(String) && (n['inputs'].nil? || n['inputs'].is_a?(Hash)) }
        fine &&= (b['inputs'] + b['outputs']).all? { |p| p.is_a?(Hash) && p['name'].is_a?(String) } && (b['code'] || b['outputs'].all? { |p| p['from'].is_a?(String) })
        raise CricketError, "The definition of '#{id}' is damaged" unless fine
      end
      list
    end

    # What the rest of Cricket sees: an ordinary node type.
    def type(id, block)
      t = NodeType.new(id, block['name'], category: CATEGORY, doc: block['doc'])
      block['inputs'].each { |p| t.inputs[p['name'].to_sym] = port(id, p) }
      block['outputs'].each { |p| t.outputs[p['name'].to_sym] = port(id, p) }
      t.compute(&Script.body(block)) if block['code']
      t
    end

    def port(id, p)
      type = p['type'].to_s.to_sym
      raise CricketError, "The definition of '#{id}' is damaged" unless Registry::TYPES.include?(type) && p['name'].to_s.match?(/\A[a-z0-9_]+\z/)

      Port.new(name: p['name'].to_sym, type: type, access: { 'list' => :list, 'grid' => :grid, 'tree' => :tree }.fetch(p['access'].to_s, :item),
               label: p['label'] || Registry.humanize(p['name']), doc: p['doc'], default: p['default'], min: p['min'], max: p['max'],
               step: p['step'], options: p['options'], required: p['required'] ? true : false, wire: true)
    end

    # The definitions a recipe needs, including those used inside others.
    def used(graph, ids = graph.nodes.each_value.flat_map { |n| [n.type, Rounds.target(n.type, n.inputs, graph.blocks)].compact })
      out = {}
      todo = ids.select { |t| t.start_with?(PREFIX) }
      while (id = todo.pop)
        next if out[id] || !graph.blocks[id]

        out[id] = graph.blocks[id]
        inner = out[id]['nodes'].flat_map { |n| [n['type'].to_s, Rounds.target(n['type'], n['inputs'] || {}, graph.blocks)].compact }
        todo.concat(inner.select { |t| t.start_with?(PREFIX) })
      end
      out
    end

    # ---- running ------------------------------------------------------------

    # The same recipe without nodes of our own. Their contents get ids like "bolt/body".
    def expand(graph)
      flat = Graph.new(graph.name)
      flat.origin = graph
      flat.draft = graph.draft
      ends = {}
      graph.nodes.each_value { |n| open?(n, graph) ? unfold(n, graph, flat, ends, [n.type]) : flat.nodes[n.id] = copy(n) }
      flat.nodes.each_value { |n| n.wires.each { |k, w| n.inputs[k] = { 'from' => follow(w['from'], ends) } } } unless ends.empty?
      flat
    end

    def open?(node, graph) = node.type.start_with?(PREFIX) && !graph.off?(node) && !graph.blocks.dig(node.type, 'code') # a script runs as one node

    def copy(node, id: node.id, inputs: node.inputs.dup)
      Graph::Node.new(id: id, type: node.type, label: node.label, inputs: inputs, publish: false, off: node.off, draft: node.draft, lists: node.lists).tap { |n| n.spec = node.spec }
    end

    # ends: where a wire from an output of ours really starts. It may be another output of ours.
    def follow(from, ends)
      one = lambda do |r|
        r = ends[r] while ends.key?(r)
        r
      end
      from.is_a?(Array) ? from.map(&one) : one.(from)
    end

    def unfold(node, graph, flat, ends, trail)
      block = graph.blocks[node.type]
      raise CricketError, "'#{block['name']}' contains itself" if trail.uniq.size < trail.size
      raise CricketError, 'These nodes are packed too deeply into each other' if trail.size > DEEPEST
      raise CricketError, "This recipe unpacks into more than #{MOST} nodes" if flat.nodes.size > MOST

      given = node.spec.inputs.each_value.to_h { |p| [INLET + p.name.to_s, node.inputs.fetch(p.name.to_s, p.default)] }
      # What a port of ours does to its list needs a node of its own in there.
      (node.lists || {}).each do |port, ways|
        side, name = port.split('.', 2)
        given[INLET + name] = { 'from' => relay(node, INLET + name, given[INLET + name], flat, ways) } if side == 'in' && !given[INLET + name].nil?
      end
      inside(node.type, graph).each do |m|
        id = "#{node.id}/#{m.id}"
        inputs = {}
        m.inputs.each do |k, v|
          v = fed(v, node, given, flat) if Graph.wire?(v)
          inputs[k] = v unless v.nil?
        end
        c = copy(m, id: id, inputs: inputs)
        open?(c, graph) ? unfold(c, graph, flat, ends, trail + [c.type]) : flat.nodes[id] = c
      end
      block['outputs'].each { |o| ends["#{node.id}.#{o['name']}"] = "#{node.id}/#{o['from']}" }
      block['outputs'].each do |o|
        ways = node.lists && node.lists["out.#{o['name']}"] or next
        id = "#{node.id}/out:#{o['name']}"
        kind = node.spec.outputs[o['name'].to_sym].type
        flat.nodes[id] = Graph::Node.new(id: id, type: "relay:#{kind}", inputs: { 'value' => { 'from' => "#{node.id}/#{o['from']}" } }, lists: { 'out.value' => ways }).tap { |n| n.spec = relay_type(kind) }
        ends["#{node.id}.#{o['name']}"] = "#{id}.value"
      end
      first = block['outputs'].first
      ends[node.id] = ends["#{node.id}.#{first['name']}"] if first
    end

    def inside(type, graph) = graph.block_nodes(type)

    # What reaches an inner input: wires inside, what the outer input holds, or both joined.
    def fed(wire, node, given, flat)
      refs = Array(wire['from'])
      return given[refs[0]] if refs.size == 1 && refs[0].start_with?(INLET)

      list = refs.flat_map do |r|
        next ["#{node.id}/#{r}"] unless r.start_with?(INLET)

        v = given[r]
        next [] if v.nil?

        Graph.wire?(v) ? Array(v['from']) : [relay(node, r, v, flat)]
      end
      list.empty? ? nil : { 'from' => wire['from'].is_a?(Array) ? list : list[0] }
    end

    # A typed-in value that joins a list of wires needs a node to come from.
    def relay(node, inlet, value, flat, ways = nil)
      kind = node.spec.inputs[inlet.delete_prefix(INLET).to_sym].type
      id = "#{node.id}/#{inlet}"
      flat.nodes[id] ||= Graph::Node.new(id: id, type: "relay:#{kind}", inputs: { 'value' => value }, lists: ways && { 'out.value' => ways }).tap { |n| n.spec = relay_type(kind) }
      "#{id}.value"
    end

    def relay_type(kind)
      (@relays ||= {})[kind] ||= NodeType.new("relay:#{kind}", 'Value', category: 'Lists', doc: '').tap do |t|
        t.input :value, kind
        t.output :value, kind
        t.compute { |i| i[:value] }
      end
    end

    # Puts results, times and messages of the contents back on the nodes they belong to.
    def fold(graph, flat, result, early)
      if result.unused&.any? # a node of ours counts as unused when all of it is
        busy = (flat.nodes.keys - result.unused).to_h { |k| [k.split('/').first, true] }
        result.unused = result.unused.map { |k| k.split('/').first }.uniq.reject { |k| busy[k] }
      end
      early.each { |id, text| result.unused&.include?(id) ? result.warnings[id] = [text] : result.errors[id] = text }
      ours = graph.nodes.each_value.select { |n| open?(n, graph) }
      inner = result.times.keys.concat(result.errors.keys).uniq.grep(String).select { |k| k.include?('/') }.group_by { |k| k.split('/').first }
      ours.each do |n|
        ids = inner[n.id] || []
        result.times[n.id] = ids.sum { |i| result.times[i] || 0 }.round(2)
        bad, wait = ids.select { |i| result.errors[i] }.partition { |i| !result.errors[i].start_with?('Waiting') }
        result.errors[n.id] ||= "#{called(flat[bad[0]])}: #{result.errors[bad[0]]}" if bad.any?
        result.errors[n.id] ||= result.errors[wait[0]] if wait.any?
        notes = ids.flat_map { |i| (result.warnings[i] || []).map { |w| "#{called(flat[i])}: #{w}" } }.uniq
        result.warnings[n.id] = notes.first(4) unless notes.empty?
        result.values[n.id] = outlets(graph.blocks[n.type], n.id, result.values, graph, flat) if ids.any? && !result.errors[n.id]
      end
      [result.values, result.errors, result.warnings, result.times].each { |h| h.delete_if { |k, _| k.is_a?(String) && k.include?('/') } }
      result
    end

    def called(node) = node.label.to_s.empty? ? node.spec.name : node.label

    def outlets(block, id, values, graph, flat)
      ends = {}
      graph.nodes.each_value { |n| gather(n.type, n.id, graph, ends) if n.id == id }
      block['outputs'].to_h do |o|
        at, port = Graph.split(follow("#{id}/#{o['from']}", ends))
        v = values[at]
        v &&= v[(port || flat[at].spec.outputs.keys.first).to_sym]
        [o['name'].to_sym, PortLists.apply(v, graph[id].lists&.dig("out.#{o['name']}"))]
      end
    end

    def gather(type, id, graph, ends)
      inside(type, graph).each do |m|
        next unless open?(m, graph)

        gather(m.type, "#{id}/#{m.id}", graph, ends)
        graph.blocks[m.type]['outputs'].each { |o| ends["#{id}/#{m.id}.#{o['name']}"] = m.lists&.key?("out.#{o['name']}") ? "#{id}/#{m.id}/out:#{o['name']}.value" : "#{id}/#{m.id}/#{o['from']}" }
      end
    end

    # ---- packing and unpacking ----------------------------------------------

    # Turns nodes of a recipe into one node. => [id of the new node, how many others of that name changed with it]
    def pack(graph, ids, name, doc: nil)
      name = name.to_s.strip[0, 60]
      type = id_for(name)
      chosen = ids.map { |i| graph.fetch(i) }.uniq
      members = chosen.reject { |n| OUTSIDE.include?(n.type) || n.publish }
      plain, body = members.partition { |n| PLAIN.include?(n.type) }
      raise CricketError, 'Select at least one node that does something. Outputs, picked geometry and controls shown in Entity Info stay outside' if body.empty?
      raise CricketError, "A '#{name}' cannot contain another '#{name}'" if used(graph, body.map(&:type)).key?(type)

      work = Packing.new(graph, body, plain)
      block = { 'name' => name, 'nodes' => work.nodes, 'inputs' => work.inputs, 'outputs' => work.outputs }
      doc = (doc || graph.blocks.dig(type, 'doc')).to_s.strip
      block['doc'] = doc unless doc.empty?
      raise CricketError, 'Nothing comes out of these nodes' if work.outputs.empty?

      others = graph.nodes.each_value.select { |n| n.type == type } - chosen
      graph.define_block(type, block)
      others.each { |n| refit(graph, n) }
      id = work.swap(type)
      Conditions.tidy(graph)
      graph.order # a loop raises here
      [id, others.size]
    end

    # A definition changed: drop what no longer exists on a node that uses it.
    def refit(graph, node)
      spec = graph.spec(node.type)
      node.spec = spec
      node.inputs.select! { |k, _| spec.inputs.key?(k.to_sym) }
      node.lists = PortLists.read(node.lists, spec, node.id, loose: true)
      gone = ->(r) { a, b = Graph.split(r); a == node.id && b && !spec.outputs.key?(b.to_sym) }
      graph.nodes.each_value { |n| n.wires.each { |k, w| graph.unlink(n, k, w, &gone) if Array(w['from']).any?(&gone) } }
    end

    # Puts the contents back on the canvas. => ids of the nodes
    def unpack(graph, id)
      node = graph.fetch(id)
      raise CricketError, "#{node.title} is not made of other nodes" unless node.type.start_with?(PREFIX)
      raise CricketError, "#{node.title} is a script, so there are no nodes in it. Open the script to change it" if graph.blocks.dig(node.type, 'code')

      raise CricketError, "Take Flatten and the like off the inputs and outputs of #{node.title} first" if node.lists

      block = graph.blocks[node.type]
      names = {}
      block['nodes'].each { |m| names[m['id']] = free(graph, m['id'], names.values) }
      extra = []
      given = back_to_controls(graph, node, block, names, extra)
      left = block['nodes'].map { |m| m['pos'] }.compact
      corner = left.empty? ? [0, 0] : [left.map(&:first).min, left.map(&:last).min]
      at = node.pos || [0, 0]
      made = block['nodes'].map do |m|
        inputs = (m['inputs'] || {}).to_h { |k, v| [k, Graph.wire?(v) ? opened(v, names, given, graph, extra, node) : v] }.compact
        pos = m['pos'] && [at[0] + m['pos'][0] - corner[0], at[1] + m['pos'][1] - corner[1]]
        m.merge('id' => names[m['id']], 'inputs' => inputs, 'pos' => pos)
      end
      ends = block['outputs'].to_h { |o| a, b = Graph.split(o['from']); ["#{id}.#{o['name']}", "#{names[a]}.#{b}"] }
      ends[id] = ends.values.first
      graph.nodes.delete(id)
      (extra + made).each { |m| graph.add(m) }
      graph.nodes.each_value { |n| n.wires.each { |k, w| n.inputs[k] = { 'from' => follow(w['from'], ends) } } }
      graph.groups.each { |g| g['nodes'] = g['nodes'].flat_map { |x| x == id ? names.values : [x] } if g['nodes']&.include?(id) }
      extra.map { |m| m['id'] } + names.values
    end

    # What each input held; those that were sliders and switches become that again.
    def back_to_controls(graph, node, block, names, extra)
      block['inputs'].to_h do |p|
        v = node.inputs.fetch(p['name'], p['default'])
        c = p['control']
        if c && !v.nil? && !Graph.wire?(v)
          id = free(graph, p['name'], names.values + extra.map { |x| x['id'] })
          pos = node.pos && [node.pos[0] - 260, node.pos[1] + (extra.size * 90)]
          extra << { 'id' => id, 'type' => c['type'], 'label' => p['label'], 'inputs' => c['inputs'].merge('value' => v), 'pos' => pos }
          v = { 'from' => id }
        end
        [INLET + p['name'], v]
      end
    end

    def opened(wire, names, given, graph, extra, node)
      refs = Array(wire['from'])
      return given[refs[0]] if refs.size == 1 && refs[0].start_with?(INLET)

      list = refs.flat_map do |r|
        a, b = Graph.split(r)
        next ["#{names[a]}#{".#{b}" if b}"] unless r.start_with?(INLET)

        v = given[r]
        next [] if v.nil?
        next Array(v['from']) if Graph.wire?(v)

        p = node.spec.inputs[r.delete_prefix(INLET).to_sym]
        kind = p.type == :number || p.type == :int ? 'slider' : 'text'
        nid = free(graph, p.name.to_s, names.values + extra.map { |x| x['id'] })
        extra << { 'id' => nid, 'type' => kind, 'label' => p.label, 'inputs' => { 'value' => v }, 'pos' => node.pos }
        [nid]
      end
      list.empty? ? nil : { 'from' => list }
    end

    def free(graph, base, taken = [])
      base = "n_#{base}" unless base.match?(Graph::ID)
      return base unless graph[base] || taken.include?(base)

      (2..).each { |i| return "#{base}_#{i}" unless graph[id = "#{base}_#{i}"] || taken.include?(id) }
    end

    # Works out what goes in and what comes out of a set of nodes.
    class Packing
      attr_reader :nodes, :inputs, :outputs

      def initialize(graph, body, plain)
        @graph = graph
        @body = body
        others = graph.nodes.values - body
        @plain = plain.select { |c| body.any? { |n| n.sources.include?(c.id) } && others.none? { |n| n.sources.include?(c.id) } && !place_used?(c, body) }
        @inputs = []
        @outputs = []
        @given = {}  # what each input of the new node is wired to
        @sources = {} # outside ref or control => name of the input
        @ports = {}  # inner ref => name of the output
        @own = body.map(&:id)
        @plain.each { |n| from_control(n) }
        @nodes = body.map { |n| packed(n) }
        find_outputs
      end

      # Replaces the nodes in the recipe by one of the new type.
      def swap(type)
        id = Blocks.free(@graph, type.delete_prefix(PREFIX))
        gone = @own + @plain.map(&:id)
        spots = @body.filter_map(&:pos)
        pos = [spots.sum(&:first) / spots.size, spots.sum(&:last) / spots.size] unless spots.empty?
        @graph.nodes.each_value do |n|
          n.wires.each { |k, w| n.inputs[k] = { 'from' => w['from'].is_a?(Array) ? w['from'].map { |r| moved(r, id) } : moved(w['from'], id) } }
        end
        gone.each { |g| @graph.nodes.delete(g) }
        node = @graph.add('id' => id, 'type' => type, 'pos' => pos)
        @given.each { |k, r| node.inputs[k] = { 'from' => r } }
        @graph.groups.each { |g| g['nodes'] = (g['nodes'].map { |x| gone.include?(x) ? id : x }).uniq if g['nodes'] }
        id
      end

      private

      # The position a choice gives cannot be typed in, so such a choice stays outside.
      def place_used?(control, body) = control.type == 'choice' && body.any? { |n| n.wires.values.flat_map { |w| Array(w['from']) }.include?("#{control.id}.index") }

      def full(ref)
        a, b = Graph.split(ref)
        "#{a}.#{b || @graph[a].spec.outputs.keys.first}"
      end

      def moved(ref, id) = (name = @ports[full(ref)]) ? "#{id}.#{name}" : ref

      def name_for(base, taken)
        base = base.to_s.downcase.gsub(/[^a-z0-9]+/, '_').gsub(/\A_+|_+\z/, '')
        base = 'value' if base.empty?
        return base unless taken.any? { |p| p['name'] == base }

        (2..).each { |i| return "#{base}_#{i}" unless taken.any? { |p| p['name'] == "#{base}_#{i}" } }
      end

      # A slider or switch inside becomes an input that holds its value. "control" brings it back when unpacked.
      def from_control(n)
        get = ->(k) { n.inputs.fetch(k, n.spec.inputs[k.to_sym]&.default) }
        p = { 'label' => n.title, 'default' => get.('value'), 'control' => { 'type' => n.type, 'inputs' => n.inputs.except('value') } }
        case n.type
        when 'slider'
          kinds = @body.flat_map { |b| b.wires.filter_map { |k, w| b.spec.inputs[k.to_sym]&.type if Array(w['from']).any? { |r| Graph.split(r).first == n.id } } }.uniq
          p.merge!('type' => kinds == [:int] ? 'int' : 'number', 'step' => get.('step'))
        when 'toggle' then p['type'] = 'bool'
        when 'colour' then p['type'] = 'color'
        when 'choice' then p.merge!('type' => 'text', 'options' => get.('options').map(&:to_s))
        else p['type'] = 'text'
        end
        add_input(n.title, p, n.spec.outputs.keys.map { |o| "#{n.id}.#{o}" })
      end

      def add_input(base, port, refs)
        name = name_for(base, @inputs)
        @inputs << { 'name' => name }.merge(port)
        refs.each { |r| @sources[r] = INLET + name }
        name
      end

      def packed(n)
        h = JSON.parse(JSON.generate(n.to_h))
        h.delete('publish')
        h.delete('show_when')
        h.delete('number_box')
        h.delete('handle')
        inputs = h['inputs'] || {}
        inputs.each do |k, v|
          next unless Graph.wire?(v)

          refs = Array(v['from']).map { |r| inner(full(r), n, k) }
          inputs[k] = { 'from' => v['from'].is_a?(Array) ? refs : refs[0] }
        end
        n.spec.inputs.each_value do |p| # still open: whoever uses the node has to give it
          next unless p.required && p.wire && !inputs.key?(p.name.to_s)

          inputs[p.name.to_s] = { 'from' => INLET + add_input(p.name, like(p, n).merge('required' => true), []) }
        end
        h['inputs'] = inputs
        h
      end

      def inner(ref, node, key)
        return ref if @own.include?(Graph.split(ref).first)
        return @sources[ref] if @sources[ref]

        p = node.spec.inputs[key.to_sym]
        port = like(p, node).merge('required' => p.required)
        source, out = Graph.split(ref)
        source = @graph[source]
        from = source&.label.to_s # what a person called it says more than "shape"
        from = source.spec.outputs[out.to_sym]&.label.to_s if from.empty? && source && source.spec.id.start_with?(PREFIX)
        port['label'] = from if !from.empty? && @inputs.none? { |x| x['label'] == from }
        name = add_input(from.empty? ? p.name : from, port, [ref])
        @given[name] = ref
        INLET + name
      end

      # An input like the one it leads to.
      def like(p, node)
        label = @inputs.any? { |x| x['label'] == p.label } ? "#{node.title} #{p.label.downcase}" : p.label
        h = { 'label' => label, 'type' => p.type.to_s, 'access' => p.access.to_s, 'doc' => p.doc, 'min' => p.min, 'max' => p.max, 'step' => p.step, 'options' => p.options }
        h['default'] = p.default if [Numeric, String, TrueClass, FalseClass, Array, Hash].any? { |c| p.default.is_a?(c) }
        h.compact
      end

      # What is used outside, and the main result of nodes that lead nowhere.
      def find_outputs
        outside = @graph.nodes.values - @body
        refs = outside.flat_map { |n| n.wires.values.flat_map { |w| Array(w['from']) } }.map { |r| full(r) }.select { |r| @own.include?(Graph.split(r).first) }
        busy = @graph.nodes.each_value.flat_map(&:sources).uniq
        refs += @body.reject { |n| busy.include?(n.id) }.map { |n| full(n.id) }
        refs.uniq.sort_by { |r| @own.index(Graph.split(r).first) }.each do |r|
          a, b = Graph.split(r)
          p = @graph[a].spec.outputs[b.to_sym] or next
          label = @graph[a].label.to_s.empty? ? p.label : @graph[a].label
          name = name_for(@graph[a].label.to_s.empty? ? p.name : label, @outputs)
          @outputs << { 'name' => name, 'label' => label, 'type' => p.type.to_s, 'access' => p.access.to_s, 'from' => r }
          @ports[r] = name
        end
      end
    end
  end
end
