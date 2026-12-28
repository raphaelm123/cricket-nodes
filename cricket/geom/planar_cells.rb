# frozen_string_literal: true

module Cricket
  module Fabrication
    # Reuse the boolean engine's snapped intersections. Walk each side of
    # every segment once, always taking the next clockwise exit.
    class Cells < Arrangement
      def regions
        split
        neighbours = Hash.new { |h, k| h[k] = [] }
        @edges.each_key do |key|
          a, b = ends(key)
          neighbours[a] << b
          neighbours[b] << a
        end
        turn = {}
        neighbours.each do |b, list|
          list.sort_by! { |a| Math.atan2(@ys[a] - @ys[b], @xs[a] - @xs[b]) }
          list.each_with_index { |a, k| turn[[a, b]] = [b, list[k - 1]] }
        end
        loops = []
        turn.keys.each do |start|
          next unless turn.key?(start)
          edge = start
          path = []
          index = {}
          while edge
            a = edge.first
            if index.key?(a)
              ring = path.slice!(index[a]..)
              ring.each { |j| index.delete(j) }
              loops << ring if ring.size >= 3 && real?(ring)
            end
            index[a] = path.size
            path << a
            edge = turn.delete(edge)
          end
        end
        # The unbounded side is negative. A disconnected island forms
        # a hole in the smallest strictly larger surrounding region.
        area = loops.to_h { |l| [l, Poly.area_2d(l.map { |j| @at[j] })] }
        outside, holes = loops.partition { |l| area[l].positive? }
        result = outside.sort_by { |l| area[l] }.to_h { |l| [l, []] }
        holes.each do |h|
          container = result.each_key.find do |l|
            area[l] > -area[h] + @unit**2 && Poly.inside_2d?(l.map { |j| @at[j] }, *@at[h.first])
          end
          result[container] << h if container
        end
        result.map { |l, hs| [l, *hs].map { |ring| ring.map { |j| @at[j] } } }
      end
    end
  end
end
