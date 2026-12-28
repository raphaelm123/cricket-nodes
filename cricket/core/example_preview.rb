# frozen_string_literal: true

module Cricket
  # The gallery needs only node kinds and connections, never node input values.
  module ExamplePreview
    def self.rows(recipe)
      nodes = Array(recipe['nodes']).select { |n| n.is_a?(Hash) }
      index = nodes.each_with_index.to_h { |n, i| [n['id'], i] }
      nodes.map do |n|
        inputs = n['inputs'].is_a?(Hash) ? n['inputs'].values : []
        sources = inputs.flat_map do |value|
          if Graph.wire?(value)
            Array(value['from'])
          elsif value.is_a?(String) && value.start_with?('@')
            [value]
          elsif value.is_a?(Array) && value.all? { |x| x.is_a?(String) && x.start_with?('@') }
            value
          else
            []
          end
        end
        [n['type'], sources.filter_map { |ref| index[Graph.split(ref).first] }.uniq]
      end
    end
  end
end
