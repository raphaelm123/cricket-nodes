# frozen_string_literal: true

require_relative 'snapping'

module Cricket
  # What a click can hold on to when somebody picks the points of a Dimension: everything the Outputs of a recipe show.
  class SnapSource
    MOST = 40_000
    Point = Struct.new(:at, :kind, :out, :piece, :feature)

    attr_reader :points

    # node: the dimension that gets the points. Outputs that depend on it are left out, or they would wait for each other.
    def initialize(graph, result, node)
      outs = graph.nodes.each_value.select { |n| n.type == 'output' && !n.off && wires(n.inputs['geometry']).any? && !uses?(graph, n.id, node) }
      raise CricketError, 'Connect the shapes to an Output first, so there is something to click on' if outs.empty?

      @outs = outs.map { |n| r = wires(n.inputs['geometry']); [r, Snapping.pieces(r.map { |w| value(result, w, graph) })] }
      @points = []
      @outs.each_with_index do |(_, pieces), o|
        pieces.each_with_index do |q, k|
          break if @points.size >= MOST

          Snapping.features(q).each { |f| @points << Point.new(f.at, f.kind, o, k, f) }
        end
      end
      raise CricketError, 'These shapes have no corners or round holes to click on. Wire points into From and To' if @points.empty?
    end

    # => [wires for On, the link that the node keeps]
    def link(*picked)
      used = picked.map(&:out).uniq.sort
      pieces = used.flat_map { |o| @outs[o][1] }
      points = picked.map { |p| Snapping.describe(pieces, p.piece + used.take_while { |o| o != p.out }.sum { |o| @outs[o][1].size }, p.feature) }
      [used.flat_map { |o| @outs[o][0] }.uniq, { 'points' => points }]
    end

    # Puts the points in the node.
    def fill(graph, id, *picked)
      refs, link = self.link(*picked)
      n = graph.fetch(id)
      n.inputs['of'] = { 'from' => refs.size == 1 ? refs[0] : refs }
      n.inputs['link'] = link
      %w[corner from to].each { |k| n.inputs.delete(k) }
    end

    private

    def wires(input) = input.is_a?(Hash) && input.key?('from') ? [input['from']].flatten : []

    def value(result, ref, graph)
      id, port = ref.split('.', 2)
      port ||= graph[id].spec.outputs.keys.first
      result.values.dig(id, port.to_sym)
    end

    def uses?(graph, id, wanted, seen = {})
      return true if id == wanted
      return false if seen[id] || graph[id].nil?

      seen[id] = true
      graph[id].inputs.each_value.any? { |v| wires(v).any? { |r| uses?(graph, r.split('.', 2)[0], wanted, seen) } }
    end
  end
end
