# frozen_string_literal: true

module Cricket
  # When a control or button is shown in Entity Info. Kept on the node itself:
  #   "show_when": { "node": "roof", "is": true }                 a switch is on
  #   "show_when": { "node": "facade", "is": ["Glass", "Fins"] }  a choice is one of these
  #   "show_when": { "node": "floors", "above": 3 }               a number
  # It only changes what a person sees: a hidden control keeps its value and the shape stays the same. A condition that
  # cannot be right, such as one on a node that is gone, hides nothing. The canvas does the same: M.hidden in ui/model.js.
  module Conditions
    WAYS = %w[is is_not above below].freeze
    LEADS = %w[toggle choice slider].freeze # what a condition can look at
    BUTTONS = %w[picture table_file cut_file drawing_set export].freeze # not controls, but with a button in Entity Info

    module_function

    def fits?(node) = node.spec.is_control || BUTTONS.include?(node.type)

    # What is wrong with the condition of this node, or nil.
    def trouble(graph, node)
      c = node.show_when or return
      return "#{node.title} is not in Entity Info, so there is nothing to show or hide" unless fits?(node)

      way = c.is_a?(Hash) ? c.keys & WAYS : []
      return "show_when looks like {\"node\": \"roof\", \"is\": true}, with one of: #{WAYS.join(', ')}" unless way.size == 1 && c.keys.size == 2 && c['node'].is_a?(String)

      lead = graph[c['node']] or return "show_when looks at '#{c['node']}', which does not exist#{Graph.suggest(c['node'], graph.nodes.keys)}"
      return "show_when can look at a toggle, choice or slider. #{lead.title} is of type #{lead.type}" unless LEADS.include?(lead.type)
      return 'This control and the one it depends on hide each other' if loop?(graph, node)

      wrong_value(lead, way[0], c[way[0]])
    end

    def wrong_value(lead, way, value)
      number = lead.type == 'slider'
      return "'#{way}' needs a slider. #{lead.title} is a #{lead.type}" if %w[above below].include?(way) && !number
      return "'#{way}' needs a number" if %w[above below].include?(way) && !value.is_a?(Numeric)

      list = value.is_a?(Array) ? value : [value]
      return "'#{way}' needs a value" if list.empty?

      case lead.type
      when 'toggle' then "#{lead.title} is on or off, so use true or false" unless list.all? { |v| [true, false].include?(v) }
      when 'slider' then "#{lead.title} is a slider, so use a number" unless list.all?(Numeric)
      else
        have = Array(now(lead, 'options')).map(&:to_s)
        lost = list.map(&:to_s) - have
        "#{lead.title} has no choice '#{lost[0]}'. It has: #{have.join(', ')}" if lost.any?
      end
    end

    # Does the row of conditions from this node lead back to one it already passed?
    def loop?(graph, node)
      seen = [node.id]
      while node&.show_when.is_a?(Hash)
        id = node.show_when['node']
        return true if seen.include?(id)

        seen << id
        node = graph[id]
      end
      false
    end

    # What a control holds now.
    def now(node, key = 'value') = node.inputs.fetch(key, node.spec.inputs[key.to_sym].default)

    def met?(graph, node)
      c = node.show_when
      lead = graph[c['node']]
      v = now(lead)
      return true if lead.type == 'slider' && !v.is_a?(Numeric)
      return v > c['above'] if c.key?('above')
      return v < c['below'] if c.key?('below')

      key = c.key?('is') ? 'is' : 'is_not'
      list = c[key].is_a?(Array) ? c[key] : [c[key]]
      hit = lead.type == 'choice' ? list.map(&:to_s).include?(v.to_s) : list.include?(v)
      hit == (key == 'is')
    end

    def ruled(graph) = graph.nodes.each_value.select { |n| n.show_when && trouble(graph, n).nil? }

    # The ids of what is not shown at present. What depends on a hidden control is hidden with it.
    def hidden(graph)
      ruled(graph).select { |n| hidden?(graph, n) }.map(&:id)
    end

    def hidden?(graph, node)
      return false if node.show_when.nil? || trouble(graph, node)

      !met?(graph, node) || hidden?(graph, graph[node.show_when['node']])
    end

    # In words: "Roof is on".
    def text(graph, node)
      return unless node.show_when && trouble(graph, node).nil?

      c = node.show_when
      lead = graph[c['node']]
      way = (c.keys & WAYS)[0]
      list = c[way].is_a?(Array) ? c[way] : [c[way]]
      if lead.type == 'toggle' then "#{lead.title} is #{list.include?(way == 'is') ? 'on' : 'off'}"
      else "#{lead.title} is #{{ 'is' => '', 'is_not' => 'not ', 'above' => 'above ', 'below' => 'below ' }[way]}#{list.join(' or ')}"
      end
    end

    def rename(graph, id, new_id)
      graph.nodes.each_value { |n| n.show_when = n.show_when.merge('node' => new_id) if n.show_when.is_a?(Hash) && n.show_when['node'] == id }
    end

    # After nodes are gone: what depended on them is always shown again.
    def tidy(graph)
      graph.nodes.each_value { |n| n.show_when = nil if n.show_when.is_a?(Hash) && graph[n.show_when['node'].to_s].nil? }
    end
  end
end
