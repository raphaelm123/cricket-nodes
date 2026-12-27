# frozen_string_literal: true

module Cricket
  # Draft mode: a light version of a recipe while somebody tries values. What costs most is left out and round
  # things get fewer sides. In the recipe: "draft": { "on": true, "skip": ["seats"] }, where skip holds the ids of
  # the outputs that are left out. A node with "draft": "keep" always stays and one with "draft": "skip" always goes.
  module Draft
    BUDGET = 8_000 # faces and copies together; SketchUp shows that in well under a second
    PIECES = 3_000 # an output that stays shows at most about this many pieces
    WAYS = %w[keep skip].freeze

    module_function

    def read(h) = h.is_a?(Hash) && h['on'] ? { 'on' => true, 'skip' => Array(h['skip']).map(&:to_s) } : nil

    def on?(graph) = !graph.draft.nil?

    # The same recipe with everything in it, for files. The graph itself stays a draft.
    def full(graph) = on?(graph) ? Graph.load(graph.to_h).tap { |g| g.draft = nil } : graph

    # Files must not quietly miss a part: raises when an Output has an error, or waits for a node that has one.
    def complete!(graph, result)
      raise CricketError, 'A Data gate or a Freeze holds something back, so this is not up to date' unless result.up_to_date?

      bad = outputs(graph).select { |n| !n.off && (result.errors.key?(n.id) || (result.waiting || []).include?(n.id)) }
      return if bad.empty?

      why = result.errors.map { |id, text| "#{graph[id]&.title || id}: #{text}" }.first
      raise CricketError, "#{bad.map(&:title).first(3).join(', ')} would be missing. Repair the recipe first#{". #{why}" if why}"
    end

    # Which outputs to leave out, judged by the last full result.
    def switch(graph, on, result = nil)
      return graph.draft = nil unless on

      graph.draft = { 'on' => true, 'skip' => result ? choose(graph, result) : [] }
    end

    def choose(graph, result)
      costs = outputs(graph).filter_map do |n|
        part = result.values.dig(n.id, :part)
        [n, cost([part].flatten.compact.flat_map(&:geometry))] if part
      end
      total = costs.sum(&:last)
      left = costs.size
      skip = []
      costs.reject { |n, _| n.draft }.sort_by { |_, c| -c }.each do |n, c|
        break if total <= BUDGET || left <= 1

        skip << n.id
        total -= c
        left -= 1
      end
      skip
    end

    def outputs(graph) = graph.nodes.each_value.select { |n| n.type == 'output' }

    # Every copy counts for one, every different shape for its faces.
    def cost(geometry)
      seen = {}.compare_by_identity
      walk = lambda do |g|
        case g
        when Instance
          shapes = [g.shape].flatten
          1 + (seen[g.shape] ? 0 : (seen[g.shape] = true) && shapes.sum { |s| walk.(s) })
        when Mesh then g.faces.size
        when Surface then g.rows.size * (g.rows.first&.size || 0)
        else 1
        end
      end
      geometry.sum { |g| walk.(g) }
    end

    # The ids of the outputs left out now.
    def skipped(graph)
      return [] unless on?(graph)

      all = outputs(graph)
      ids = all.select { |n| n.draft == 'skip' || (n.draft != 'keep' && graph.draft['skip'].include?(n.id)) }.map(&:id)
      ids.size == all.size ? [] : ids
    end

    # Fewer sides and coarser steps, only for nodes that make nothing but solids.
    def lighter(spec, args)
      return args.merge(cut: false) if spec.id == 'timber_joints'
      return args unless light?(spec)

      %i[resolution sides segments detail].each do |k|
        next unless spec.inputs[k] && args[k]

        args[k] = each(args[k]) { |v| v.is_a?(Integer) ? less(spec.id, k, v) : v }
      end
      args
    end

    def light?(spec) = %w[Solids Fields].include?(spec.category) && spec.outputs.each_value.all? { |p| %i[mesh number].include?(p.type) } && spec.outputs.any?

    def less(type, key, v)
      return [v, 2].min if type == 'round_edges'

      case key
      when :resolution then [(v * 0.6).round, [v, 12].min].max
      when :detail then [(v / 2.0).ceil, 1].max
      else v > 12 ? [(v / 4.0).ceil * 2, 12].max : v # a square bar stays square
      end
    end

    def each(v, &) = v.is_a?(Array) ? v.map { |x| each(x, &) } : yield(v)

    # => [parts with fewer pieces, notes about what is not shown]
    def thin(parts)
      notes = {}
      parts = parts.map do |p|
        k = (p.geometry.size / PIECES.to_f).ceil
        next p if k < 2

        notes[p.name] = k
        Part.new(name: p.name, geometry: p.geometry.each_slice(k).map(&:first), material: p.material, tag: p.tag)
      end
      [parts, notes]
    end
  end
end
