# frozen_string_literal: true

require 'digest'
require 'timeout'

module Cricket
  # What nodes can see besides their inputs: shapes the user drew inside the component.
  class Context
    attr_reader :curves, :points, :faces, :picks, :warnings

    def initialize(curves: [], points: [], faces: [], picks: {})
      @curves = curves
      @points = points
      @faces = faces # closed boundary curves
      @picks = picks # things picked elsewhere in the model, by the key of their link
      @warnings = []
    end

    def warn(msg) = @warnings << msg
    def key = @key ||= Digest::MD5.hexdigest([@curves, @faces].map { |l| l.map { |c| [c.closed, c.points.map(&:to_a)] } }.inspect + @points.map(&:to_a).inspect + @picks.map { |k, s| [k, s&.key] }.inspect)
  end

  # waiting: ids of workshop nodes that were left for later, see LATER.
  # left_out: ids of outputs a draft skips. thinned: { part name => only every nth piece is shown }
  Result = Struct.new(:values, :errors, :warnings, :times, :parts, :ms, :computed, :left_out, :thinned, :waiting, keyword_init: true) do
    def ok? = errors.empty?
  end

  # Runs a graph.
  #
  # LISTS. A wire carries one value, a list, or a list of lists. Each input says how
  # much it wants (item / list / grid). Whatever is nested deeper than that is looped
  # over, outermost level first, and the results are nested the same way:
  #   * a single value (or a list of one) is reused for every step;
  #   * otherwise lists looped together must have the same length;
  #   * a grid with a list pairs row i with item i.
  class Evaluator
    MAX_ITEMS = 400_000

    LONGEST = 60 # seconds for one node
    class TooLong < Exception; end # rubocop:disable Lint/InheritException -- a rescue in a node must not catch it

    # Making drawings and packs takes time and changes nothing in the model. With later: true they are left out,
    # unless an Output needs them, so that a slider stays quick. A second run without it only does what was left.
    LATER = %w[how_made part_drawings drawing_set export].freeze

    def initialize(budget: 40.0)
      @budget = budget
      @cache = {}
    end

    attr_reader :cache

    # only: evaluate just what this node id needs.
    def run(graph, context = Context.new, only: nil, later: false)
      return run_flat(graph, context, only, later) unless graph.nodes.each_value.any? { |n| Blocks.open?(n, graph) }

      t0 = now
      early = graph.problems.each_with_object({}) { |p, h| h[p[:node] || :graph] ||= p[:message] }
      return nothing(early) if early[:graph]

      flat = Blocks.expand(graph)
      r = Blocks.fold(graph, flat, run_flat(flat, context, only, later), early)
      r.ms = ((now - t0) * 1000).round(1)
      r
    rescue CricketError => e # a definition that cannot be unpacked
      nothing({ graph: e.message })
    end

    def nothing(errors) = Result.new(values: {}, errors: errors, warnings: {}, times: {}, parts: [], ms: 0, computed: 0, left_out: [], thinned: {})

    def run_flat(graph, context, only, later = false)
      t0 = now
      @deadline = t0 + @budget
      later = false if only
      @items = 0
      values = {}
      errors = {}
      warnings = {}
      times = {}
      keys = {}
      computed = 0
      graph.problems.each { |p| (errors[p[:node] || :graph] ||= p[:message]) }
      if errors[:graph]
        return nothing(errors)
      end

      order = graph.order
      skip = only ? [] : Draft.skipped(graph)
      if only then order &= upstream(graph, graph[only] ? [only] : order.select { |id| id.start_with?("#{only}/") })
      elsif skip.any? then order &= upstream(graph, ends(graph) - skip)
      end
      waiting = later ? postponed(graph, order) : []
      order -= waiting
      @draft = Draft.on?(graph)
      order.each do |id|
        node = graph[id]
        next if errors[id]

        blocked = node.sources.find { |s| errors[s] }
        next errors[id] = "Waiting for '#{graph[blocked].label || blocked.split('/').first}'" if blocked

        keys[id] = key = cache_key(node, keys, context, graph)
        if (hit = @cache[key])
          values[id], warnings[id] = hit
          times[id] = 0.0
          @cache[key] = @cache.delete(key) # newest last
          next
        end
        t = now
        context.warnings.clear
        begin
          # Between items the time is checked by tick; this stops one endless step, so SketchUp always comes back.
          values[id] = Timeout.timeout(LONGEST, TooLong) { run_node(node, values, context, graph) }
          warnings[id] = context.warnings.uniq unless context.warnings.empty?
          @cache[key] = [values[id], warnings[id]]
          computed += 1
        rescue CricketError => e
          errors[id] = e.message
        rescue TooLong
          errors[id] = "Stopped: this took more than #{LONGEST} seconds. Use fewer or simpler items"
        rescue NoMemoryError
          errors[id] = 'This needs more memory than there is. Use fewer or simpler items'
        rescue ZeroDivisionError, FloatDomainError
          errors[id] = 'Divided by zero, or got a number too large to use'
        rescue StandardError, SystemStackError => e
          errors[id] = "This node cannot work with this input. Check what is wired into it. (#{e.class.name.split('::').last}: #{e.message.lines.first&.strip}, #{File.basename(e.backtrace&.first.to_s)})"
        end
        times[id] = ((now - t) * 1000).round(2)
      end
      most = [600, order.size * 3].max
      @cache.shift while @cache.size > most
      parts = only ? [] : collect_parts(graph, values, order)
      parts, thinned = Draft.thin(parts) if @draft
      Result.new(values: values, errors: errors, warnings: warnings.compact, times: times,
                 parts: parts, ms: ((now - t0) * 1000).round(1), computed: computed, left_out: skip, thinned: thinned || {}, waiting: waiting)
    end

    def self.depth(v) = v.is_a?(Array) ? 1 + (v.map { |x| depth(x) }.max || 0) : 0

    # Short description of a value for tooltips, badges and the MCP.
    def self.summary(value, sample: 6)
      leaves = 0
      types = Hash.new(0)
      first = []
      walk = lambda do |v|
        next v.each(&walk) if v.is_a?(Array)

        leaves += 1
        types[Coerce.describe(v).sub(/\Aan? /, '')] += 1 unless v.nil?
        first << (v.nil? ? 'nothing' : Coerce.text(v)) if first.size < sample
      end
      walk.(value)
      d = depth(value)
      shape = []
      v = value
      while v.is_a?(Array)
        shape << v.size
        v = v.first
      end
      { type: types.keys.join(' + '), depth: d, count: leaves, shape: shape, sample: first }
    end

    private

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    def upstream(graph, ids)
      seen = {}
      stack = ids.dup
      while (n = stack.pop)
        next if seen[n] || !graph[n]

        seen[n] = true
        stack.concat(graph[n].sources)
      end
      seen.keys
    end

    # The workshop nodes and what comes after them, except what the model itself needs.
    def postponed(graph, order)
      out = {}
      order.each { |id| out[id] = true if LATER.include?(graph[id].type) || graph[id].sources.any? { |s| out[s] } }
      out.empty? ? [] : out.keys - upstream(graph, order.select { |id| graph[id].type == 'output' })
    end

    # Nodes that nothing else uses.
    def ends(graph)
      used = graph.nodes.each_value.flat_map(&:sources).to_h { |s| [s, true] }
      graph.nodes.keys.reject { |id| used[id] }
    end

    def cache_key(node, keys, context, graph)
      parts = node.inputs.sort.map do |k, v|
        if v.is_a?(Hash) && v.key?('from')
          "#{k}<#{Array(v['from']).map { |r| a, b = Graph.split(r); "#{keys[a]}.#{b}" }.join('+')}#{'*' if v['from'].is_a?(Array)}"
        else
          "#{k}=#{v.inspect}"
        end
      end
      parts << context.key if node.spec.category == 'Controls'
      parts << 'off' if node.off
      parts << node.lists.inspect if node.lists
      code = graph.origin.blocks.dig(node.type, 'code')
      parts << Digest::MD5.hexdigest(graph.origin.blocks[node.type].inspect) << Script.allowed?(code) if code
      parts << Rounds.stamp(node, graph) if node.type == Rounds::NODE
      parts << 'draft' if @draft && (Draft.light?(node.spec) || node.type == 'timber_joints')
      Digest::MD5.hexdigest("#{node.type}|#{parts.join('|')}")
    end

    def run_node(node, values, context, graph)
      spec = node.spec
      return pass_on(node, values, graph) if node.off

      args = {}
      spec.inputs.each_value do |p|
        raw = node.inputs[p.name.to_s]
        v = if raw.is_a?(Hash) && raw.key?('from')
              Coerce.deep(read_wire(raw['from'], values, graph), p.type)
            else
              p.access == :tree && !p.wire ? raw : Coerce.literal(raw.nil? ? p.default : raw, p.type) # a link is kept as it is
            end
        args[p.name] = node.lists ? PortLists.apply(v, node.lists["in.#{p.name}"]) : v
      rescue CricketError => e
        raise CricketError, "#{p.label}: #{e.message}"
      end
      args = Draft.lighter(spec, args) if @draft
      args = Finer.args(spec, args) if Finer.on?
      out = if node.type == Rounds::NODE
              Rounds.run(node, args, graph.origin, context, @deadline - now)
            else
              loop_over(spec, args, context, spec.outputs.size == 1 ? spec.outputs.keys.first : nil)
            end
      node.lists && out.is_a?(Hash) ? out.to_h { |k, v| [k, PortLists.apply(v, node.lists["out.#{k}"])] } : out
    end

    SHAPES = %i[geometry mesh surface curve].freeze

    # A node that is switched off: each output gives what came in on the first wire of that kind, or nothing.
    def pass_on(node, values, graph)
      wires = node.wires
      ins = node.spec.inputs.each_value.select { |p| wires.key?(p.name.to_s) }
      node.spec.outputs.each_value.to_h do |o|
        p = (ins.find { |x| x.type == o.type } || ins.find { |x| [x, o].all? { |q| SHAPES.include?(q.type) } }) unless node.type == 'output'
        [o.name, p && read_wire(wires[p.name.to_s]['from'], values, graph)]
      end
    end

    def read_wire(from, values, graph)
      fetch = lambda do |r|
        id, port = Graph.split(r)
        out = values.fetch(id)
        out[port ? port.to_sym : graph[id].spec.outputs.keys.first]
      end
      return fetch.(from) unless from.is_a?(Array)

      from.flat_map { |r| v = fetch.(r); v.is_a?(Array) ? v : [v] }
    end

    def loop_over(spec, args, context, single)
      extra = {}
      spec.inputs.each_value do |p|
        next if p.access == :tree

        e = Evaluator.depth(args[p.name]) - p.rank
        extra[p.name] = e if e.positive?
      end
      return call(spec, args, context, single) if extra.empty?

      sizes = extra.keys.to_h { |k| [k, args[k].size] }
      n = sizes.values.reject { |s| s == 1 }.uniq
      if n.size > 1
        list = sizes.reject { |_, s| s == 1 }.map { |k, s| "#{spec.inputs[k].label} has #{s}" }.join(', ')
        raise CricketError, "The lists have different lengths: #{list}. Use one value, or the same number of values"
      end
      count = n.first || 1
      return each_item(spec, args, extra.keys, count, context, single) if extra.each_value.all?(1)

      results = Array.new(count) do |i|
        loop_over(spec, args.merge(extra.keys.to_h { |k| [k, args[k].size == 1 ? args[k][0] : args[k][i]] }), context, single)
      end
      spec.outputs.keys.to_h { |o| [o, results.map { |r| r && r[o] }] }
    end

    # The innermost loop, where long lists spend their time: what is the same for every item is checked once.
    def each_item(spec, args, changing, count, context, single)
      out = spec.outputs.keys.to_h { |o| [o, Array.new(count)] }
      changing = changing.reject { |k| args[k].size == 1 && (args = args.merge(k => args[k][0])) }
      ports = changing.map { |k| [spec.inputs[k], args[k]] }
      fixed = {}
      spec.inputs.each_value do |p|
        next if changing.include?(p.name)

        fixed[p.name] = v = checked(p, args[p.name])
        return out if gap?(p, v)
      end
      body = spec.body
      count.times do |i|
        tick
        clean = fixed.dup
        next if ports.any? { |p, list| (list[i].nil? && p.type != :any) || gap?(p, clean[p.name] = checked(p, list[i])) }

        r = body.call(clean, context)
        if single && !(r.is_a?(Hash) && r.key?(single)) then out[single][i] = r
        else out.each { |o, list| list[i] = r && r[o] }
        end
      end
      out
    end

    def tick
      @items += 1
      raise CricketError, "This makes more than #{MAX_ITEMS} steps. Use shorter lists" if @items > MAX_ITEMS
      raise CricketError, "Stopped after #{@budget.round} seconds. Use fewer or simpler items" if (@items & 63).zero? && now > @deadline
    end

    # A gap in a list stays a gap in the result.
    def gap?(port, v) = v.nil? && (port.required || !port.default.nil?)

    def checked(p, v)
      if p.access != :tree && p.rank.positive? && !v.nil?
        v = [v] unless v.is_a?(Array)
        v = [v] if p.rank == 2 && !v.empty? && v.none?(Array)
        return v.compact
      end
      if v.is_a?(Numeric)
        raise CricketError, "#{p.label} must be at least #{Coerce.text(p.min)}" if p.min && v < p.min
        raise CricketError, "#{p.label} must be at most #{Coerce.text(p.max)}" if p.max && v > p.max
      elsif p.options && v.is_a?(String) && !p.options.include?(v)
        raise CricketError, "#{p.label} must be one of: #{p.options.join(', ')}"
      end
      v
    end

    def call(spec, args, context, single)
      tick
      clean = {}
      spec.inputs.each_value do |p|
        clean[p.name] = v = checked(p, args[p.name])
        return spec.outputs.keys.to_h { |o| [o, nil] } if gap?(p, v)
      end
      out = spec.body.call(clean, context)
      single && !(out.is_a?(Hash) && out.key?(single)) ? { single => out } : out
    end

    # Every Output node becomes a Part. With no Output node, show loose ends. An Output with nothing connected does not count
    # yet: placing one must not make the model disappear.
    def collect_parts(graph, values, order)
      outs = graph.nodes.values.select { |n| n.type == 'output' && !n.inputs['geometry'].nil? }
      return outs.filter_map { |n| values[n.id] && values[n.id][:part] }.flatten.compact if outs.any?

      (ends(graph) & order).map { |id| graph[id] }.reject { |n| n.off || n.type == 'output' }.filter_map do |n|
        v = values[n.id] or next
        port = n.spec.outputs.values.find { |p| %i[geometry mesh curve surface].include?(p.type) } or next
        Part.new(name: n.label || n.spec.name, geometry: [v[port.name]].flatten.compact)
      end
    end
  end
end
