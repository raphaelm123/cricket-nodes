# frozen_string_literal: true

module Cricket
  # Saved settings: named sets of control values, kept in the recipe.
  #   "states": [ { "name": "Tall", "values": { "height": { "value": 9000 }, "shape": { "points": [...], "smooth": true } } } ]
  # They hold the controls a person sees in Entity Info. A control that was removed or
  # changed since is skipped, and one that was added since keeps its present value.
  module States
    MAX = 60

    module_function

    def read(list)
      return [] unless list.is_a?(Array)

      list.filter_map { |s| { 'name' => s['name'].to_s, 'values' => s['values'] } if s.is_a?(Hash) && s['values'].is_a?(Hash) && !s['name'].to_s.strip.empty? }
    end

    def names(graph) = graph.states.map { |s| s['name'] }

    def find(graph, name)
      graph.states.find { |s| s['name'].casecmp?(name.to_s.strip) } or
        raise CricketError, "There are no saved settings called '#{name}'#{Graph.suggest(name, names(graph))}#{". Saved: #{names(graph).join(', ')}" if graph.states.any?}"
    end

    # What a control holds: its value, or the points of a curve and whether they are joined smoothly.
    def current(node)
      keys = [node.spec.setting]
      keys << 'smooth' if node.spec.inputs.key?(:smooth)
      keys.to_h { |k| [k, node.inputs.fetch(k, node.spec.inputs[k.to_sym].default)] }
    end

    def values(graph) = graph.published.to_h { |n| [n.id, current(n)] }

    # Saves under this name, over an older one of the same name.
    def save(graph, name)
      name = name.to_s.strip[0, 60]
      raise CricketError, 'Give these settings a name' if name.empty?

      now = values(graph)
      raise CricketError, 'There are no controls in Entity Info yet, so there is nothing to save' if now.empty?

      old = graph.states.find { |s| s['name'].casecmp?(name) }
      raise CricketError, "There is room for #{MAX} saved settings. Remove one first" if old.nil? && graph.states.size >= MAX

      old ? old.replace('name' => name, 'values' => now) : graph.states << { 'name' => name, 'values' => now }
      name
    end

    def remove(graph, name) = graph.states.delete(find(graph, name))

    # Puts the values back. => how many controls changed
    def load(graph, name)
      find(graph, name)['values'].count do |id, vals|
        n = graph[id]
        next unless n&.spec&.is_control && vals.is_a?(Hash)

        fit = vals.select { |k, v| current(n).key?(k) && fits?(n, k, v) }
        changed = fit.any? { |k, v| current(n)[k] != v }
        graph.set_inputs(n, fit) if changed
        changed
      end
    end

    # A slider may have become a choice since, or a choice may have lost an option.
    def fits?(node, key, value)
      case node.type
      when 'slider' then value.is_a?(Numeric)
      when 'button' then value.is_a?(Integer) && value >= 0
      when 'slider_2d' then value.is_a?(Array) && !Pad.read(value).nil?
      when 'toggle' then [true, false].include?(value)
      when 'choice' then node.inputs.fetch('options', node.spec.inputs[:options].default).map(&:to_s).include?(value.to_s)
      when *POINT_EDITORS then key == 'smooth' ? [true, false].include?(value) : value.is_a?(Array) && !value.empty?
      else value.is_a?(String)
      end
    end

    # The saved settings that match what the controls hold now, if any.
    def active(graph)
      now = values(graph)
      graph.states.find { |s| now.any? && now.all? { |id, v| s['values'][id] == v } }&.fetch('name')
    end
  end
end
