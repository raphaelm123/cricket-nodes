# frozen_string_literal: true

module Cricket
  # Turns an evaluation Result into plain data for the canvas and the MCP.
  module Report
    module_function

    def build(graph, result, stats: {}, sample: 6)
      waiting = (result.waiting || []).to_h { |id| [id.split('/').first, true] }
      nodes = graph.nodes.each_with_object({}) do |(id, n), h|
        r = { ms: result.times[id] || 0 }
        r[:error] = result.errors[id] if result.errors[id]
        r[:warning] = result.warnings[id].join('. ') if result.warnings[id]
        r[:later] = true if waiting[id]
        if (v = result.values[id])
          r[:outputs] = n.spec.outputs.keys.to_h { |o| [o, output(v[o], sample)] }
          r[:lines] = lines(v[:value]) if n.type == 'panel'
        end
        h[id] = r
      end
      { ok: result.ok?, ms: result.ms, computed: result.computed, error: result.errors[:graph], nodes: nodes,
        parts: result.parts.map { |p| { name: p.name, material: p.material, tag: p.tag, pieces: p.geometry.size } }, stats: stats }
        .merge(Draft.on?(graph) ? { draft: { left_out: (result.left_out || []).map { |id| graph[id].inputs['name'].then { |x| x.is_a?(String) ? x : graph[id].title } }, thinned: result.thinned || {} } } : {})
    end

    # What a panel shows: one line for each value, with a heading above each inner list.
    def lines(value, most: 200)
      out = []
      rest = 0
      walk = lambda do |v, path|
        if v.is_a?(Array) && v.any?(Array)
          v.each_with_index { |x, i| walk.(x, path + [i]) }
        else
          out << { head: "List #{path.map { |i| i + 1 }.join('.')}", count: v.size } if path.any? && v.is_a?(Array) && out.size < most
          (v.is_a?(Array) ? v : [v]).each_with_index do |x, i|
            next rest += 1 if out.size >= most

            out << { n: v.is_a?(Array) ? i : nil, text: x.nil? ? 'nothing' : Coerce.text(x) }.compact
          end
        end
      end
      walk.(value, [])
      out << { more: rest } if rest.positive?
      out
    end

    def output(value, sample)
      return Evaluator.summary(value.geometry, sample: sample).merge(type: 'part') if value.is_a?(Part)

      Evaluator.summary(value, sample: sample)
    end
  end
end
