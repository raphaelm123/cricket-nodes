# frozen_string_literal: true

module Cricket
  # Turns an evaluation Result into plain data for the canvas and the MCP.
  module Report
    module_function

    # known: what was said about results before, from the last call. A result that is still the same object is not looked at again.
    def build(graph, result, stats: {}, sample: 6, known: nil)
      still = {}.compare_by_identity
      waiting = (result.waiting || []).to_h { |id| [id.split('/').first, true] }
      clicks = (result.clicks || []).to_h { |id| [id.split('/').first, true] }
      gated = (result.gated || []).to_h { |id| [id.split('/').first, true] }
      idle = (result.unused || []).to_h { |id| [id, true] }
      nodes = graph.nodes.each_with_object({}) do |(id, n), h|
        r = { ms: result.times[id] || 0 }
        r[:error] = result.errors[id] if result.errors[id]
        said = [*result.warnings[id], n.show_when && Conditions.trouble(graph, n), n.publish && SliderInfo.trouble(n)].select(&:itself)
        r[:warning] = said.join('. ') if said.any?
        r[:later] = gated[id] ? 'gate' : clicks[id] ? 'click' : true if waiting[id]
        r[:idle] = true if idle[id]
        if (v = result.values[id])
          still[v] = said = known&.dig(v) || { type: n.type, outputs: n.spec.outputs.keys.to_h { |o| [o, output(v[o], sample)] }, lines: (lines(v[:value]) if n.type == 'panel') }
          r[:outputs] = said[:outputs]
          r[:lines] = said[:lines] if said[:lines]
        end
        h[id] = r
      end
      known&.replace(still)
      { ok: result.ok?, ms: result.ms, computed: result.computed, error: result.errors[:graph], nodes: nodes,
        parts: result.parts.map { |p| { name: p.name, material: p.material, tag: p.tag, pieces: p.geometry.size } }, stats: stats }
        .merge(result.held.to_a.any? ? { older: true } : {})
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
