# frozen_string_literal: true

require 'json'

module Cricket
  # A recipe. Plain data that is saved as JSON inside the component.
  #
  #   { "cricket": 1, "name": "Stair", "doc": "...",
  #     "nodes": [
  #       { "id": "h", "type": "slider", "label": "Height", "publish": true,
  #         "inputs": { "value": 3000, "min": 1000, "max": 6000 }, "pos": [0, 0] },
  #       { "id": "up", "type": "move", "inputs": { "geometry": {"from": "tread.mesh"}, "by": {"from": "pts"} } } ],
  #     "groups": [ { "title": "Treads", "nodes": ["a", "b"], "color": "#..." } ] }
  #
  # An input is a literal, {"from": "node.port"} (port optional: the first output),
  # or {"from": ["a.x", "b.y"]} to join several wires into one list.
  # The shorthand "@node.port" is accepted everywhere and rewritten to {"from": ...}.
  class Graph
    ID = /\A[A-Za-z][A-Za-z0-9_]*\z/

    # quiet: its wires are not drawn. off: the node passes on what it gets. draft: 'keep' or 'skip', see Draft.
    # lists: what its inputs and outputs do to their lists, see PortLists. show_when: when Entity Info shows it, see Conditions.
    # number_box: a slider that Entity Info shows as a box to type in, see SliderInfo.
    # handle: whether and where a slider has a handle in the model, see Handles.
    Node = Struct.new(:id, :type, :label, :inputs, :pos, :publish, :note, :off, :draft, :quiet, :lists, :show_when, :number_box, :handle, keyword_init: true) do
      attr_writer :spec # for nodes made of other nodes, whose definition is in the recipe

      def spec = @spec || Registry[type]
      def title = label && !label.empty? ? label : id.tr('_', ' ').capitalize
      def wires = inputs.select { |_, v| v.is_a?(Hash) && v.key?('from') }

      def sources = wires.values.flat_map { |v| Array(v['from']) }.map { |r| Graph.split(r).first }

      def to_h
        h = { 'id' => id, 'type' => type }
        h['label'] = label if label && !label.empty?
        h['publish'] = true if publish
        h['show_when'] = show_when if show_when
        h['number_box'] = true if number_box
        h['handle'] = handle if handle
        h['off'] = true if off
        h['draft'] = draft if draft
        h['quiet'] = true if quiet
        h['lists'] = lists if lists
        h['inputs'] = inputs unless inputs.empty?
        h['pos'] = pos if pos
        h['note'] = note if note
        h
      end
    end

    attr_accessor :name, :doc, :groups, :states, :draft
    attr_writer :origin # the recipe this one was unpacked from

    def origin = @origin || self
    attr_reader :nodes, :blocks

    def self.wire?(v) = v.is_a?(Hash) && v.key?('from')
    def self.split(ref) = ref.to_s.delete_prefix('@').split('.', 2)

    def self.load(src)
      h = src.is_a?(String) ? JSON.parse(src) : JSON.parse(JSON.generate(src))
      raise CricketError, 'A recipe must be a JSON object with a "nodes" list' unless h.is_a?(Hash) && h['nodes'].is_a?(Array)

      g = new(h['name'], h['doc'], h['groups'].is_a?(Array) ? h['groups'].select { |x| x.is_a?(Hash) && (x['nodes'].nil? || x['nodes'].is_a?(Array)) } : [])
      g.states = States.read(h['states'])
      g.draft = Draft.read(h['draft'])
      g.blocks.merge!(Blocks.read(h['blocks']))
      h['nodes'].each { |n| g.add(n) }
      g
    rescue JSON::NestingError
      raise CricketError, 'This recipe is nested too deeply. Use fewer levels of lists'
    rescue JSON::ParserError, JSON::GeneratorError
      raise CricketError, 'This recipe is damaged and cannot be read'
    end

    def initialize(name = nil, doc = nil, groups = [])
      @name = name || 'Untitled'
      @doc = doc
      @groups = groups
      @states = []
      @nodes = {}
      @blocks = {}
      @specs = {}
      @inside = {}
    end

    def dup = Graph.load(to_h)

    def to_h
      h = { 'cricket' => 1, 'name' => @name }
      h['doc'] = @doc if @doc
      h['nodes'] = @nodes.values.map(&:to_h)
      h['groups'] = @groups unless @groups.empty?
      h['states'] = @states unless @states.empty?
      h['draft'] = @draft if @draft
      used = Blocks.used(self)
      h['blocks'] = used unless used.empty?
      h
    end

    def to_json(*) = JSON.generate(to_h)
    def [](id) = @nodes[id]
    def fetch(id) = @nodes[id.to_s] || raise(CricketError, "There is no node '#{id}'#{Graph.suggest(id, @nodes.keys)}")

    def self.suggest(word, options)
      near = options.min_by { |o| distance(word.to_s.downcase, o.to_s.downcase) }
      near && distance(word.to_s.downcase, near.to_s.downcase) <= [2, word.to_s.size / 2].max ? ". Did you mean '#{near}'?" : ''
    end

    def self.distance(a, b)
      row = (0..b.size).to_a
      a.each_char.with_index(1) do |ca, i|
        prev = row[0]
        row[0] = i
        b.each_char.with_index(1) do |cb, j|
          cur = row[j]
          row[j] = [row[j] + 1, row[j - 1] + 1, prev + (ca == cb ? 0 : 1)].min
          prev = cur
        end
      end
      row.last
    end

    # ---- nodes made of other nodes ---------------------------------------

    # A definition that is not in the recipe yet is taken from the person's own collection.
    def spec(type)
      return Registry[type] unless type.start_with?(Blocks::PREFIX)

      Library.all[type]&.then { |b| b.each { |k, v| @blocks[k] ||= v } } unless @blocks[type]
      @blocks[type] && (@specs[type] ||= Blocks.type(type, @blocks[type]))
    end

    def define_block(type, block)
      @blocks[type] = block
      @specs = {}
      @inside = {}
    end

    # The nodes inside one, with wires from "in:..." where its inputs come in.
    def block_nodes(type)
      @inside[type] ||= begin
        g = Graph.new
        g.share(@blocks)
        @blocks.fetch(type)['nodes'].each { |n| g.add(n) }
        g.nodes.values
      end
    end

    def share(blocks) = @blocks = blocks
    def off?(node) = node.off ? true : false

    # ---- editing -------------------------------------------------------

    def add(h)
      raise CricketError, 'A node of this recipe is damaged: it must be a group of settings with an id and a type' unless h.is_a?(Hash)

      h = h.transform_keys(&:to_s)
      type = h['type'].to_s
      spec = self.spec(type) or raise CricketError, unknown(type)
      id = h['id'] ? h['id'].to_s : free_id(type)
      raise CricketError, "'#{id}' is not a usable id. Use letters, digits and _" unless id.match?(ID)
      raise CricketError, "The id '#{id}' is used twice" if @nodes[id]

      n = Node.new(id: id, type: type, label: h['label']&.to_s, inputs: {}, pos: h['pos'], note: h['note'],
                   publish: h['publish'] ? true : false, off: h['off'] ? true : nil, draft: h['draft'], quiet: h['quiet'] ? true : nil, lists: PortLists.read(h['lists'], spec, id, loose: true), show_when: h['show_when'],
                   number_box: h['number_box'] && type == 'slider' ? true : nil, handle: (Handles.read(h['handle']) if type == 'slider'))
      n.spec = spec if type.start_with?(Blocks::PREFIX)
      raise CricketError, "#{id}: only Controls nodes can be published" if n.publish && !spec.is_control
      check_ways(n)
      @nodes[id] = n
      set_inputs(n, h['inputs'] || {})
      n
    end

    def unknown(type)
      return "The recipe has no node of your own called '#{type}'. It is not in My nodes either" if type.start_with?(Blocks::PREFIX)

      near = Graph.suggest(type, Registry.nodes.keys)
      "There is no node type '#{type}'#{near.empty? ? '. The recipe may come from a newer version of Cricket' : near}"
    end

    def check_ways(node)
      raise CricketError, "#{node.id}: a control cannot be switched off" if node.off && node.spec.is_control
      raise CricketError, "#{node.id}: draft must be one of: #{Draft::WAYS.join(', ')}" if node.draft && !Draft::WAYS.include?(node.draft)
    end

    def set_inputs(node, inputs)
      raise CricketError, "The inputs of #{node.id} are damaged: they must be a group of settings" unless inputs.is_a?(Hash)

      inputs.each do |k, v|
        k = k.to_s
        port = node.spec.inputs[k.to_sym] or
          raise CricketError, "#{node.id} (#{node.type}) has no input '#{k}'. It has: #{node.spec.inputs.keys.join(', ')}"
        v = normalize(v)
        raise CricketError, "#{node.id}.#{k} is a setting and cannot be wired" if v.is_a?(Hash) && v.key?('from') && !port.wire

        v.nil? ? node.inputs.delete(k) : node.inputs[k] = v
      end
    end

    # Applies a list of edits. All or nothing: works on a copy and returns it.
    #   {"op":"add","node":{...}}            {"op":"remove","id":"a"}
    #   {"op":"set","id":"a","inputs":{...},"label":..,"publish":..,"pos":..}   (null clears an input)
    #   {"op":"connect","from":"a.out","to":"b.in","append":false}
    #   {"op":"disconnect","to":"b.in"}      {"op":"rename","id":"a","new_id":"b"}
    #   {"op":"expose","id":"a","input":"width","label":..,"min":..,"max":..,"step":..,"unit":..}   a published control for any input
    #   {"op":"save_state","name":..}   {"op":"load_state","name":..}   {"op":"remove_state","name":..}   see States
    #   {"op":"make_node","ids":["a","b"],"name":"Bolt","doc":..}   packs nodes into one of your own    {"op":"unpack","id":"bolt"}
    #   {"op":"write_node","name":"Zigzag","code":..,"inputs":[{"name":"n","type":"int","default":5}],"outputs":[..],"values":{..}}   a node written in Ruby, see Script
    #   {"op":"draft","on":true}   "set" also takes "off":true and "draft":"keep"|"skip"|null
    #   "set" also takes "show_when":{"node":"roof","is":true}|null, see Conditions, and for a slider "number_box":true, see SliderInfo,
    #   and "handle":true|null, see Handles
    #   {"op":"recipe","name":..,"doc":..,"groups":[..]}
    def edit(ops)
      g = dup
      ops.each_with_index do |op, i|
        g.apply(op.transform_keys(&:to_s))
      rescue CricketError => e
        raise CricketError, "Edit #{i + 1} (#{op['op'] || op[:op]}): #{e.message}"
      end
      g
    end

    def apply(op)
      case op['op']
      when 'add' then add(op['node'] || op.except('op'))
      when 'remove'
        fetch(op['id'])
        @nodes.delete(op['id'])
        @nodes.each_value { |n| n.wires.each { |k, v| unlink(n, k, v) { |r| Graph.split(r).first == op['id'] } } }
        @groups.each { |gr| gr['nodes']&.delete(op['id']) }
        Conditions.tidy(self)
      when 'set'
        n = fetch(op['id'])
        set_inputs(n, op['inputs'] || {})
        n.label = op['label'] if op.key?('label')
        n.pos = op['pos'] if op.key?('pos')
        n.note = op['note'] if op.key?('note')
        n.off = op['off'] ? true : nil if op.key?('off')
        n.draft = op['draft'] if op.key?('draft')
        n.quiet = op['quiet'] ? true : nil if op.key?('quiet')
        n.lists = PortLists.read(op['lists'], n.spec, n.id) if op.key?('lists')
        check_ways(n)
        if op.key?('publish')
          raise CricketError, "#{n.id}: only Controls nodes can be published" if op['publish'] && !n.spec.is_control
          n.publish = op['publish'] ? true : false
        end
        if op.key?('show_when')
          n.show_when = op['show_when']
          bad = Conditions.trouble(self, n) and raise CricketError, "#{n.id}: #{bad}"
        end
        if op.key?('number_box')
          raise CricketError, "#{n.id}: only a slider can be a number box in Entity Info" if op['number_box'] && n.type != 'slider'
          n.number_box = op['number_box'] ? true : nil
        end
        if op.key?('handle')
          raise CricketError, "#{n.id}: only a slider can have a handle in the model" if op['handle'] && n.type != 'slider'
          raise CricketError, "#{n.id}: handle is true or null. Somebody places it on a point by clicking in SketchUp" unless !op['handle'] || Handles.read(op['handle'])
          n.handle = op['handle'] || nil
        end
      when 'connect'
        id, port = Graph.split(op['to'])
        n = fetch(id)
        port ||= n.spec.inputs.values.find(&:wire)&.name.to_s
        old = n.inputs[port]
        from = op['append'] && old.is_a?(Hash) && old['from'] ? Array(old['from']) + [op['from']] : op['from']
        set_inputs(n, port => { 'from' => from })
      when 'disconnect'
        id, port = Graph.split(op['to'])
        fetch(id).inputs.delete(port)
      when 'expose' then expose(op)
      when 'make_node' then Blocks.pack(self, Array(op['ids']).map(&:to_s), op['name'], doc: op['doc'])
      when 'unpack' then Blocks.unpack(self, op['id'])
      when 'write_node' then Script.write(self, op)
      when 'draft' then Draft.switch(self, op.fetch('on', true))
      when 'save_state' then States.save(self, op['name'])
      when 'load_state' then States.load(self, op['name'])
      when 'remove_state' then States.remove(self, op['name'])
      when 'rename'
        rename(op['id'], op['new_id'].to_s)
      when 'recipe'
        @name = op['name'] if op['name']
        @doc = op['doc'] if op.key?('doc')
        @groups = op['groups'] || [] if op.key?('groups')
      else raise CricketError, "Unknown edit '#{op['op']}'. Use add, set, remove, connect, disconnect, expose, rename, save_state, load_state, remove_state, make_node, write_node, unpack, draft or recipe"
      end
    end

    def expose(op) = Expose.new(self, op['id'], op['input'], label: op['label'], range: op.slice('min', 'max', 'step', 'unit')).call

    def rename(id, new_id)
      fetch(id)
      raise CricketError, "'#{new_id}' is not a usable id" unless new_id.match?(ID)
      raise CricketError, "The id '#{new_id}' is already used" if @nodes[new_id]

      sub = ->(r) { a, b = Graph.split(r); a == id ? [new_id, b].compact.join('.') : r }
      @nodes = @nodes.to_h { |k, n| k == id ? [new_id, n.tap { n.id = new_id }] : [k, n] }
      @nodes.each_value do |n|
        n.wires.each { |k, v| n.inputs[k] = { 'from' => v['from'].is_a?(Array) ? v['from'].map(&sub) : sub.(v['from']) } }
      end
      @groups.each { |gr| gr['nodes']&.map! { |x| x == id ? new_id : x } }
      @states.each { |s| s['values'] = s['values'].transform_keys { |k| k == id ? new_id : k } }
      Conditions.rename(self, id, new_id)
    end

    # ---- checking ------------------------------------------------------

    # => [{ node:, message: }]
    # links: sources, when the caller has them already.
    def problems(links = nil)
      # Keep every invalid node out of evaluation, but bound the cost of spelling hints.
      hints = 5
      names = nil
      out = []
      @nodes.each_value do |n|
        n.wires.each do |k, v|
          Array(v['from']).each do |r|
            src, port = Graph.split(r)
            s = @nodes[src]
            if s.nil?
              hint = ''
              if hints.positive? && @nodes.size <= 2000 && src.to_s.size.between?(1, 64)
                hints -= 1
                names ||= @nodes.keys.select { |id| id.size <= 64 }
                hint = Graph.suggest(src, names)
              end
              out << { node: n.id, message: "#{k} is wired to '#{src}', which does not exist#{hint}" }
            elsif port && !s.spec.outputs.key?(port.to_sym)
              out << { node: n.id, message: "#{k} is wired to #{src}.#{port}, but #{s.type} has: #{s.spec.outputs.keys.join(', ')}" }
            end
          end
        end
        next if n.off

        n.spec.inputs.each_value do |p|
          out << { node: n.id, message: "#{p.label.downcase == p.name.to_s.tr('_', ' ') ? p.name : "#{p.label} (#{p.name})"} needs a value or a wire" } if p.required && !n.inputs.key?(p.name.to_s)
        end
      end
      order(links) unless links == false # false: the caller asks for the order itself
      out
    rescue CricketError => e
      out << { node: nil, message: e.message }
    end

    # Which nodes each node takes something from.
    def links = @nodes.transform_values(&:sources)

    # Dependency order.
    def order(links = nil)
      links ||= self.links
      state = {}
      list = []
      @nodes.each_key do |first|
        next if state[first]

        state[first] = :open
        trail = [[first, links[first], 0]] # not a method that calls itself: a long chain would be too deep for that
        until trail.empty?
          id, all, k = trail.last
          if k == all.size
            state[id] = :done
            list << id
            trail.pop
            next
          end
          trail.last[2] += 1
          s = all[k]
          next if state[s] == :done || !@nodes[s]
          if state[s] == :open
            cycle = trail.map(&:first).drop_while { |t| t != s }
            cycle = cycle.first(8) + ["... (#{cycle.size - 8} more)"] if cycle.size > 8
            raise CricketError, "The nodes form a loop: #{(cycle + [s]).join(' > ')}"
          end

          state[s] = :open
          trail << [s, links[s], 0]
        end
      end
      list
    end

    def published = @nodes.values.select(&:publish)

    def unlink(node, key, wire, &gone)
      return (node.inputs.delete(key) if gone.call(wire['from'])) unless wire['from'].is_a?(Array)

      left = wire['from'].reject(&gone)
      left.empty? ? node.inputs.delete(key) : node.inputs[key] = { 'from' => left }
    end

    private

    def free_id(type)
      base = type.delete_prefix(Blocks::PREFIX).then { |t| t.match?(ID) ? t : 'node' }
      (1..).each { |i| return "#{base}_#{i}" unless @nodes["#{base}_#{i}"] }
    end

    def normalize(v)
      return { 'from' => v.delete_prefix('@') } if v.is_a?(String) && v.match?(/\A@[A-Za-z][A-Za-z0-9_]*(\.[a-z0-9_]+)?\z/)
      if v.is_a?(Array) && !v.empty? && v.all? { |x| x.is_a?(String) && x.start_with?('@') }
        return { 'from' => v.map { |x| x.delete_prefix('@') } }
      end
      if v.is_a?(Hash) && v.key?('from')
        f = v['from']
        return { 'from' => f.is_a?(Array) ? f.map { |x| x.to_s.delete_prefix('@') } : f.to_s.delete_prefix('@') }
      end

      v
    end
  end
end
