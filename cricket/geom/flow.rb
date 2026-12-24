# frozen_string_literal: true

module Cricket
  module Cutting
    # Free curves for cutting files. A curve is stored as short straight lines; here a run of those becomes a few arcs
    # that flow into each other without a kink, which every machine reads. Lines, true arcs and real corners stay.
    # pts: [[x, y], ...], a closed outline ends on its first point. spans: [[from, to, arc or nil], ...] over all of pts.
    class Flow
      KINK = 0.2 * Math::PI / 180 # less than this is no kink
      MOST = 18 * Math::PI / 180  # more than this is a corner somebody meant
      LONG = 4                    # a line this many times longer than the next one is a line, not a piece of a curve

      # => [[x, y, bulge], ...] without the last point
      def self.run(pts, spans, closed, tolerance, most) = new(pts, spans, closed, tolerance, [most, MOST].min).run

      def initialize(pts, spans, closed, tolerance, most)
        @pts = pts
        @closed = closed
        @n = pts.size - 1 # edges
        @tolerance = tolerance
        @most = most
        @spans = spans.map { |a, b, c| [a, b, c, *ways(a, b, c)] }
      end

      def p(i) = @closed ? @pts[i % @n] : @pts[i]

      def unit(a, b)
        l = Math.hypot(b[0] - a[0], b[1] - a[1])
        [(b[0] - a[0]) / l, (b[1] - a[1]) / l]
      end

      def long(i) = Math.hypot(p(i + 1)[0] - p(i)[0], p(i + 1)[1] - p(i)[1])
      def turn(u, v) = Math.atan2((u[0] * v[1]) - (u[1] * v[0]), (u[0] * v[0]) + (u[1] * v[1]))

      # The directions in which a line or arc starts and ends.
      def ways(a, b, c)
        return [unit(@pts[a], @pts[b])] * 2 unless c

        s = c[3] <=> 0
        [a, b].map { |i| x, y = @pts[i]; [-(y - c[1]) / c[2] * s, (x - c[0]) / c[2] * s] }
      end

      def run
        joints = @spans.each_index.map { |k| k.zero? && !@closed ? nil : turn(@spans[k - 1][4], @spans[k][3]).abs }
        loose = @spans.each_index.map { |k| !held?(k) }
        link = @spans.each_index.map { |k| joints[k] && joints[k] > KINK && joints[k] <= @most && loose[k] && loose[k - 1] && (k.positive? || @closed) }
        start = link.index { |l| !l }
        return whole if start.nil?

        order = @spans.each_index.to_a.rotate(start)
        order.slice_when { |_, k| !link[k] }.flat_map do |group|
          from = @spans[group[0]][0]
          edges = group.sum { |k| @spans[k][1] - @spans[k][0] }
          next group.flat_map { |k| plain(k) } if edges < 4

          curve(from, from + edges, before(group[0], joints), after(group[-1], joints))
        end
      end

      # A line much longer than what comes before or after it.
      def held?(k)
        a, b, c = @spans[k]
        return false if c

        l = Math.hypot(@pts[b][0] - @pts[a][0], @pts[b][1] - @pts[a][1])
        near = []
        near << long(a - 1) if @closed || a.positive?
        near << long(b) if @closed || b < @n
        b - a > 1 || near.any? { |m| l > m * LONG }
      end

      # The direction of the neighbour when the curve goes on from it without a corner.
      def before(k, joints) = (@spans[k - 1][4] if joints[k] && joints[k] <= @most)

      def after(k, joints)
        k = (k + 1) % @spans.size
        @spans[k][3] if joints[k] && joints[k] <= @most
      end

      def plain(k)
        a, b, c = @spans[k]
        return [[*@pts[a], 0.0]] unless c

        (c[3].abs > Math::PI * 1.05 ? [a, (a + b) / 2, b] : [a, b]).each_cons(2).map { |i, j| [*@pts[i], Math.tan(Cutting.sweep(@pts, i, j, c[0], c[1]) / 4)] }
      end

      def whole = curve(0, @n, along(0), along(0))

      # Direction of the circle through a point and its neighbours.
      def along(i)
        u, v = unit(p(i - 1), p(i)), unit(p(i), p(i + 1))
        k, l = long(i - 1), long(i)
        w = [(u[0] * l) + (v[0] * k), (u[1] * l) + (v[1] * k)]
        unit([0, 0], w)
      end

      # Mirrored in the first or last line: the same bend goes on up to the end.
      def mirrored(w, u)
        d = 2 * ((w[0] * u[0]) + (w[1] * u[1]))
        [(d * u[0]) - w[0], (d * u[1]) - w[1]]
      end

      def curve(from, to, first, last)
        way = lambda do |i|
          if i == from then first || mirrored(along(from + 1), unit(p(from), p(from + 1)))
          elsif i == to then last || mirrored(along(to - 1), unit(p(to - 1), p(to)))
          else along(i)
          end
        end
        ways = (from..to).to_h { |i| [i, way.(i)] }
        out = []
        i = from
        while i < to
          j = Cutting.reach(i + 1, to) { |k| k == i + 1 || near?(two(p(i), ways[i], p(k), ways[k]), i, k) }
          out.concat(two(p(i), ways[i], p(j), ways[j]) || [[*p(i), 0.0]])
          i = j
        end
        out
      end

      # Two arcs from a in direction u to b in direction v, as one where that fits. nil when they would swing far out.
      def two(a, u, b, v)
        x, y = b[0] - a[0], b[1] - a[1]
        s = [u[0] + v[0], u[1] + v[1]]
        vs = (x * s[0]) + (y * s[1])
        k = 2 * (1 - ((u[0] * v[0]) + (u[1] * v[1])))
        d = if k > 1e-9 then (Math.sqrt((vs * vs) + (k * ((x * x) + (y * y)))) - vs) / k
            else vs.abs < 1e-12 ? (return nil) : ((x * x) + (y * y)) / (2 * vs)
            end
        return nil unless d.positive? && d.finite?

        m = [(a[0] + b[0] + (d * (u[0] - v[0]))) / 2, (a[1] + b[1] + (d * (u[1] - v[1]))) / 2]
        return nil if Math.hypot(m[0] - a[0], m[1] - a[1]) < 1e-9 || Math.hypot(m[0] - b[0], m[1] - b[1]) < 1e-9

        one, other = turn(u, unit(a, m)), turn(unit(m, b), v)
        return nil if one.abs > 0.9 || other.abs > 0.9

        c = unit(a, b)
        p, q = turn(u, c), turn(c, v)
        return [[*a, bulge(p)]] if (p - q).abs < 1e-6

        [[*a, bulge(one)], [*m, bulge(other)]]
      end

      def bulge(half) = half.abs < 1e-8 ? 0.0 : Math.tan(half / 2)

      # Do the points between i and j lie on these arcs?
      def near?(arcs, i, j)
        return false unless arcs

        list = arcs.each_with_index.map { |a, k| [a, k + 1 < arcs.size ? arcs[k + 1] : p(j)] }.map do |a, b|
          a[2].zero? ? [a, unit(a, b)] : [a, nil, *Cutting.arc(a, b)[0, 2]]
        end
        split = arcs[1]
        cut = split && [unit(p(i), p(j)), split]
        ((i + 1)...j).all? do |k|
          q = p(k)
          a, u, c, r = list[cut && ((q[0] - split[0]) * cut[0][0]) + ((q[1] - split[1]) * cut[0][1]) > 0 ? 1 : 0]
          (u ? ((q[0] - a[0]) * u[1]) - ((q[1] - a[1]) * u[0]) : Math.hypot(q[0] - c[0], q[1] - c[1]) - r).abs <= @tolerance
        end
      end
    end
  end
end
