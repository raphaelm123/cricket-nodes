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

  # waiting: ids of workshop nodes that were left for later, see LATER. clicks: those among them that a person has to ask for.
  # left_out: ids of outputs a draft skips. thinned: { part name => only every nth piece is shown }
  # gated: those of waiting that a Data gate holds back. held: Freeze nodes with an older result. unused: nodes that nothing needs now.
  Result = Struct.new(:values, :errors, :warnings, :times, :parts, :ms, :computed, :left_out, :thinned, :waiting, :clicks, :gated, :held, :unused, keyword_init: true) do
    def ok? = errors.empty?
    def up_to_date? = [gated, held].all? { |l| l.nil? || l.empty? }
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
    CACHE_WEIGHT = 1_000_000 # approximate points, faces and list items in older results

    LIGHT = 100_000 # shrink older history above this much active geometry

    LONGEST = 60 # seconds for one node
    class TooLong < Exception; end # rubocop:disable Lint/InheritException -- a rescue in a node must not catch it

    # Making drawings and packs takes time and changes nothing in the model. With later: true they are left out,
    # unless an Output needs them, so that a slider stays quick. A second run without it only does what was left.
    LATER = %w[how_made parts_list part_drawings drawing_set export].freeze
    # Of those, what is worked out only when a person asks for it, together with everything after it. With later: :click only
    # these are left out.
    ON_CLICK = %w[parts_list].freeze

    # Nodes that need only some of their inputs, and the input that says which. That one is worked out first.
    DECIDES = { 'switch' => 'condition', 'pick' => 'index', 'data_gate' => 'on', 'freeze' => 'on' }.freeze
    PASSES = %w[data_gate freeze].freeze
    OLDER = 'Holds an older result: what comes into it has changed since. Turn On off to bring it up to date'
    DOUBT = 'After Undo the model may show an older result here. Turn On off to be sure'

    def initialize(budget: 40.0, cache_weight: CACHE_WEIGHT)
      @weight_limit = cache_weight
      @budget = budget
      @cache = {}
      @current = @previous = {}
      @kept = {}
    end

    # A temporary export shares immutable results but has its own eviction
    # order and Freeze entries. Keys in @current and @previous are read only.
    def initialize_copy(other)
      super
      @cache = other.cache.dup
      @kept = other.kept.dup
    end

    attr_reader :cache
    # kept: what the Freeze nodes hold, { id => [sign, key, outputs, warnings] }. doubt: the model was changed behind our back
    # (Undo), so what it shows may be older than what is kept.
    attr_accessor :kept, :doubt

    # only: evaluate just what this node id needs.
    # hold: whether Data gate and Freeze do their work. Without it everything is worked out live, as files need it.
    # With :look nothing that a Freeze keeps is changed, for a look at other values.
    def run(graph, context = Context.new, only: nil, later: false, hold: false)
      @hold = hold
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

    # The values of one node. One that nothing needs is worked out now, because somebody looks at it. The block gives the context.
    def values_of(id, result, graph)
      result.values[id] || (result.unused&.include?(id) ? run(graph, yield, only: id, hold: :look).values[id] : nil)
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
      links = graph.links # once: everything below asks for them again and again
      graph.problems(false).each { |p| (errors[p[:node] || :graph] ||= p[:message]) }
      begin
        order = graph.order(links) unless errors[:graph]
      rescue CricketError => e
        errors[:graph] = e.message
      end
      return nothing(errors) if errors[:graph]

      @kept.delete_if { |id, _| graph[id]&.type != 'freeze' } if hold? && !only
      all = order
      skip = only ? [] : Draft.skipped(graph)
      if only then order &= upstream(links, graph[only] ? [only] : order.select { |id| id.start_with?("#{only}/") })
      elsif skip.any? then order &= upstream(links, ends(links) - skip)
      end
      clicks = later ? postponed(graph, order, ON_CLICK, links) : []
      waiting = later && later != :click ? postponed(graph, order, LATER, links) : clicks
      @draft = Draft.on?(graph)
      # need: the nodes it takes something from. ports: the inputs it uses, nil for all.
      solve = lambda do |id, need, ports|
        node = graph[id]
        next if errors[id]

        blocked = need.find { |s| errors[s] }
        next errors[id] = "Waiting for '#{graph[blocked].label || blocked.split('/').first}'" if blocked

        keys[id] = key = cache_key(node, keys, context, graph, ports)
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
          values[id] = Timeout.timeout(LONGEST, TooLong) { run_node(node, values, context, graph, ports) }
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
      if order.any? { |id| DECIDES.key?(graph[id].type) }
        roots = only ? order & [only, *order.select { |id| id.start_with?("#{only}/") }] : ends(links) - skip
        wait = (waiting | clicks).select { |id| LATER.include?(graph[id].type) }.to_h { |id| [id, ON_CLICK.include?(graph[id].type) ? :click : :later] }
        done, held = walk(graph, roots, links, wait, { values: values, errors: errors, warnings: warnings, times: times, keys: keys }, solve,
                          tails: only ? {} : tails(graph, roots), sign: signs(graph, all, context))
        waiting = order.select { |id| wait[id] && done[id] }
        clicks = waiting.select { |id| wait[id] == :click }
        gated = waiting.select { |id| wait[id] == :gate }
        unused = order.reject { |id| done[id] }
        # What is missing there does not matter now, but it is good to know.
        unused.each { |id| (text = errors.delete(id)) && warnings[id] = [text] }
      else
        (order - waiting).each { |id| solve.(id, links[id], nil) }
      end
      trim_cache(keys, order.size, remember: !only && @hold != :look)
      parts = only ? [] : collect_parts(graph, values, order)
      parts, thinned = Draft.thin(parts) if @draft
      Result.new(values: values, errors: errors, warnings: warnings.compact, times: times,
                 parts: parts, ms: ((now - t0) * 1000).round(1), computed: computed, left_out: skip, thinned: thinned || {}, waiting: waiting, clicks: clicks,
                 gated: gated || [], held: held || [], unused: unused || [])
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
        types[v.is_a?(Numeric) ? 'a number' : Coerce.describe(v)] += 1 unless v.nil?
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
      { type: types.keys.map { |t| t.sub(/\Aan? /, '') }.uniq.join(' + '), depth: d, count: leaves, shape: shape, sample: first }
    end

    private

    # Only a full calculation advances history. A tooltip or a drag preview must
    # not push out the geometry that is still in the model. Keep keys, never
    # references to evicted geometry. Measure a new entry at most once.
    def trim_cache(keys, count, remember: true)
      used = keys.each_value.to_h { |key| [key, true] }
      if remember && used != @current
        @previous = @current
        @current = used
      end
      current = remember ? used : @current.merge(used)
      return if @cache.size == current.size && current.each_key.all? { |key| @cache.key?(key) }

      work = current.each_key.sum { |k| @cache.key?(k) ? history_weight(@cache[k]).to_i : 0 }
      remaining = @weight_limit
      older = remaining * LIGHT / [work, LIGHT].max
      slots = [600, count * 3, @current.size * 3].max - current.size
      # Reserve the previous distinct setting first. Everything older shares
      # the same absolute cap and has a smaller allowance on large recipes.
      recent, rest = @cache.keys.reverse.partition { |key| @previous.key?(key) }
      [recent, rest].each do |group|
        remaining = [remaining, older].min if group.equal?(rest)
        group.each do |key|
          next if current.key?(key)

          weight = slots.positive? && remaining.positive? && history_weight(@cache[key])
          if weight && weight <= remaining
            remaining -= weight
            slots -= 1
          else
            @cache.delete(key)
          end
        end
      end
    end

    # A script can return an incomplete shape. Discard just that cache entry
    # if it cannot be measured, so subsequent edits can still be evaluated.
    def history_weight(entry)
      weight = entry[2] ||= retained_weight(entry.first)
      weight if weight.is_a?(Integer) && weight.positive?
    rescue StandardError, SystemStackError
      nil
    end

    def retained_weight(value, shared = {}.compare_by_identity)
      # Placed copies reuse a shape. Visit shared lists only once per cache entry.
      if value.is_a?(Array) || value.is_a?(Hash)
        return 1 if shared.key?(value)

        shared[value] = true
      end
      case value
      when Mesh then 1 + value.verts.size + value.faces.size
      when Curve then 1 + value.points.size
      when Surface then 1 + value.rows.sum(&:size)
      when Part then 1 + retained_weight(value.geometry, shared)
      when Instance then 1 + retained_weight(value.shape, shared)
      when Array then 1 + value.sum { |v| retained_weight(v, shared) }
      when Hash then 1 + value.each_value.sum { |v| retained_weight(v, shared) }
      when String then 1 + value.bytesize / 16
      else 1
      end
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    def upstream(links, ids)
      seen = {}
      stack = ids.dup
      while (n = stack.pop)
        next if seen[n] || !links[n]

        seen[n] = true
        stack.concat(links[n])
      end
      seen.keys
    end

    # The workshop nodes and what comes after them, except what the model itself needs.
    def postponed(graph, order, types, links)
      needed = upstream(links, order.select { |id| graph[id].type == 'output' }).to_h { |id| [id, true] }
      out = {}
      order.each { |id| out[id] = true if !needed[id] && (types.include?(graph[id].type) || links[id].any? { |s| out[s] }) }
      out.keys
    end

    # Nodes that nothing else uses.
    def ends(links)
      used = links.each_value.flat_map(&:itself).to_h { |s| [s, true] }
      links.keys.reject { |id| used[id] }
    end

    def hold? = @hold == true

    # Works out what the roots need, asking back from there: a node that decides first gets the input that says what it needs,
    # and then only that. Everything comes before what uses it. => [{ id => seen }, ids of Freeze nodes with an older result]
    # wait: { id => why it is left for later }, which grows. found: values, errors and so on by id.
    # tails: loose ends inside a node of your own, by its id: they are worked out as soon as anything else in it is.
    def walk(graph, roots, links, wait, found, solve, tails:, sign:)
      errors = found[:errors]
      done = {}
      plan = {}
      old = {} # made from an older result
      held = []
      roots -= tails.values.flatten
      stack = roots.reverse.map { |id| [id, :first] }
      until stack.empty?
        id, step = stack.pop
        node = graph[id]
        next if done[id] || !node

        decides = DECIDES[node.type] unless node.off || errors[id]
        case step
        when :first
          tails.delete(id.split('/').first)&.each { |t| stack.unshift([t, :first]) } unless tails.empty?
          @kept.delete(id) if node.off && hold?
          need = decides ? sources(node, [decides]) : links[id]
          plan[id] = [need, nil]
          stack << [id, decides ? :decide : :work]
        when :decide
          need = plan[id][0]
          next stack << [id, :work] if need.any? { |s| wait[s] || errors[s] }

          on, ports = decide(node, decides, found[:values], graph)
          if node.type == 'data_gate' && on == false && @hold
            wait[id] = :gate
            next done[id] = true
          elsif node.type == 'freeze' && on && @hold && (kept = @kept[id])
            stale = kept[0] != sign.(id)
            hand_on(id, kept, found, stale ? OLDER : (DOUBT if @doubt))
            held << id if stale || @doubt
            old[id] = true if stale
            next done[id] = true
          end
          @kept.delete(id) if node.type == 'freeze' && !on && hold?
          need = ports ? need | sources(node, ports) : links[id]
          plan[id] = [need, ports, on]
          stack << [id, :work]
        else
          done[id] = true
          need, ports, on = plan[id]
          unless wait.empty?
            why = [wait[id], *need.map { |s| wait[s] }]
            next wait[id] = %i[gate click later].find { |w| why.include?(w) } if why.any?
          end

          solve.(id, need, ports)
          old[id] = true if !old.empty? && need.any? { |s| old[s] }
          next unless node.type == 'freeze' && on && @hold && !errors[id]

          @kept[id] = [old[id] ? nil : sign.(id), found[:keys][id], found[:values][id], found[:warnings][id]] if hold?
          next unless @doubt

          held << id
          found[:warnings][id] = [*found[:warnings][id], DOUBT]
          next
        end
        need.reverse_each { |s| stack << [s, :first] unless done[s] }
      end
      [done, held]
    end

    # A Freeze that is on. It gets the key its result had when that was worked out, so what comes after it has the same keys as
    # then: a stored result always belongs to the values it was made from, also when a live run for files shares the cache.
    def hand_on(id, kept, found, note)
      _, found[:keys][id], found[:values][id], warnings = kept
      found[:warnings][id] = note ? [*warnings, note] : warnings
      found[:times][id] = 0.0
    end

    # => [the value that decides, the inputs that are needed], or nothing when all are: for a list, or for a value that is no good.
    def decide(node, port, values, graph)
      v = given(node, node.spec.inputs[port.to_sym], values, graph)
      case node.type
      when 'switch' then [v, [v ? 'yes' : 'no']] if [true, false].include?(v)
      when 'pick' then [v, v.between?(0, 5) ? [%w[a b c d e f][v]] : []] if v.is_a?(Integer)
      else [Passing.on?(v), ['value']]
      end
    rescue StandardError # told when the node itself runs
      nil
    end

    def sources(node, ports) = ports.flat_map { |k| (v = node.inputs[k]).is_a?(Hash) && v.key?('from') ? Array(v['from']).map { |r| Graph.split(r).first } : [] }

    # { id of a node of your own that something uses => the ends inside it that nothing uses }
    def tails(graph, roots)
      inside = roots.select { |id| id.include?('/') }
      return {} if inside.empty?

      used = graph.origin.links.each_value.flat_map(&:itself).to_h { |s| [s, true] }
      inside.group_by { |id| id.split('/').first }.select { |id, _| used[id] }
    end

    # What a result depends on when everything is live, without working anything out. A Freeze is up to date while this is the same.
    def signs(graph, order, context)
      all = nil
      lambda do |id|
        all ||= order.each_with_object({}) { |i, h| h[i] = cache_key(graph[i], h, context, graph, PASSES.include?(graph[i].type) ? ['value'] : nil) }
        all[id]
      end
    end

    # ports: the inputs that were chosen. The others, and what chose, make no difference to the result, so they are not in the key.
    def cache_key(node, keys, context, graph, ports = nil)
      parts = (ports ? node.inputs.slice(*ports) : node.inputs).sort.map do |k, v|
        if v.is_a?(Hash) && v.key?('from')
          "#{k}<#{Array(v['from']).map { |r| a, b = Graph.split(r); "#{keys[a]}.#{b}" }.join('+')}#{'*' if v['from'].is_a?(Array)}"
        else
          "#{k}=#{v.inspect}"
        end
      end
      parts << "only #{ports.join}" if ports
      parts << context.key if node.spec.category == 'Controls'
      parts << 'off' if node.off
      parts << node.lists.inspect if node.lists
      code = graph.origin.blocks.dig(node.type, 'code')
      parts << Digest::MD5.hexdigest(graph.origin.blocks[node.type].inspect) << Script.allowed?(code) if code
      parts << Rounds.stamp(node, graph) if node.type == Rounds::NODE
      parts << 'draft' if @draft && (Draft.light?(node.spec) || node.type == 'timber_joints')
      Digest::MD5.hexdigest("#{node.type}|#{parts.join('|')}")
    end

    def run_node(node, values, context, graph, ports = nil)
      spec = node.spec
      return pass_on(node, values, graph) if node.off

      args = {}
      spec.inputs.each_value do |p|
        unasked = ports && !ports.include?(p.name.to_s) && DECIDES[node.type] != p.name.to_s
        args[p.name] = unasked ? nil : given(node, p, values, graph)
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

    # What an input holds, as the type it wants.
    def given(node, p, values, graph)
      raw = node.inputs[p.name.to_s]
      v = if raw.is_a?(Hash) && raw.key?('from')
            Coerce.deep(read_wire(raw['from'], values, graph), p.type)
          else
            p.access == :tree && !p.wire ? raw : Coerce.literal(raw.nil? ? p.default : raw, p.type) # a link is kept as it is
          end
      node.lists ? PortLists.apply(v, node.lists["in.#{p.name}"]) : v
    rescue CricketError => e
      raise CricketError, "#{p.label}: #{e.message}"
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

      (ends(graph.links) & order).map { |id| graph[id] }.reject { |n| n.off || n.type == 'output' }.filter_map do |n|
        v = values[n.id] or next
        port = n.spec.outputs.values.find { |p| %i[geometry mesh curve surface].include?(p.type) } or next
        Part.new(name: n.label || n.spec.name, geometry: [v[port.name]].flatten.compact)
      end
    end
  end
end
