# frozen_string_literal: true

module Cricket
  # Claude sees "(kept ...)" in place of a table, a picture, the name of a file or the label of a picture (often a file name). A recipe that comes back like that keeps
  # what was there, also inside nodes of your own.
  module Kept
    MARK = '(kept'
    KEYS = { 'table_file' => %w[data name], 'picture' => %w[image] }.freeze

    module_function

    def restore(old, graph)
      graph.nodes.each_value do |n|
        put(n.type, n.inputs, old[n.id]&.inputs)
        n.label = old[n.id]&.label if n.label.to_s.start_with?(MARK)
      end
      (graph.blocks || {}).each do |id, b|
        was = ((old.blocks || {}).dig(id, 'nodes') || []).to_h { |n| [n['id'], n] }
        (b['nodes'] || []).each do |n|
          before = was[n['id']] || {}
          put(n['type'], n['inputs'], before['inputs']) if n['inputs']
          next unless n['label'].to_s.start_with?(MARK)

          before['label'] ? n['label'] = before['label'] : n.delete('label')
        end
      end
      graph
    end

    def put(type, inputs, was)
      (KEYS[type] || []).each do |k|
        next unless inputs[k].is_a?(String) && inputs[k].start_with?(MARK)

        was&.key?(k) ? inputs[k] = was[k] : inputs.delete(k)
      end
    end
  end
end
