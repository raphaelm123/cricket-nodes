# frozen_string_literal: true

module Cricket
  # A smooth surface through two families of crossing curves (a Gordon surface): the surface through the
  # first family, plus the one through the second, minus the one through the points where they cross.
  module CurveNetwork
    MOST = 100       # curves in one family
    SAMPLES = 64     # places per curve in the first look for a crossing
    TURN = 5.0       # degrees between two points of the surface
    POINTS = 250_000

    # surface; crossings[row][column]; gap: the largest distance between two curves where they should cross;
    # left: the longest end that sticks out past the last crossing.
    Result = Struct.new(:surface, :crossings, :gap, :left, :size)

    module_function

    # steps_u, steps_v: gaps between the points of the surface, 0 = enough to look smooth.
    def run(along, across, steps_u = 0, steps_v = 0)
      us = family(along, 'along')
      vs = family(across, 'across')
      both = [*us, *vs].flat_map(&:points)
      lo, hi = Mesh.bounds_of(both)
      size = lo.distance(hi)
      seen = [us, vs].map { |list| list.map { |c| samples(c) } }
      cross = us.each_with_index.map { |u, i| vs.each_with_index.map { |v, j| meet(u, v, seen[0][i], seen[1][j]) } }
      gap = check_gaps(us, vs, cross, size)
      us, vs, cross = arrange(us, vs, cross)

      # Where the crossings lie along both families, on average.
      knots_u = knots(cross.map { |row| row.map(&:first) }, us, 'across')
      knots_v = knots(cross.transpose.map { |col| col.map { |c| c[1] } }, vs, 'along')
      ways_u = us.each_with_index.map { |c, i| Way.new(c, knots_u, cross[i].map(&:first)) }
      ways_v = vs.each_with_index.map { |c, j| Way.new(c, knots_v, cross.map { |row| row[j][1] }) }
      at_u = places(ways_u, knots_u, steps_u)
      at_v = places(ways_v, knots_v, steps_v)
      count = at_u.size * at_v.size
      raise CricketError, "This makes #{count} points. Use fewer steps, or curves with fewer points" if count > POINTS

      middle = cross.map { |row| row.map { |c| c[2].lerp(c[3], 0.5) } }
      rows = weave(ways_u, ways_v, middle, at_u, at_v, knots_u, knots_v)
      round = [*us, *vs].all? { |c| c.smooth || c.points.size == 2 } && [*ways_u, *ways_v].all? { |w| w.corners.empty? }
      surface = Surface.from_rows(rows, closed_u: us[0].closed, closed_v: vs[0].closed, smooth: round)
      Result.new(surface, middle, gap, [*ways_u, *ways_v].map(&:left).max, size)
    end

    def family(curves, name)
      raise CricketError, "Give at least 2 curves #{name}" if curves.size < 2
      raise CricketError, "That is #{curves.size} curves #{name}. Use at most #{MOST}" if curves.size > MOST

      list = curves.map do |c|
        pts = Curve.distinct(c.points, c.closed, 1e-4)
        shut = c.closed || (pts.size > 3 && pts[0].near?(pts[-1], 1e-3))
        pts = pts[0...-1] if shut && !c.closed
        raise CricketError, "One of the curves #{name} is too short" if pts.size < (shut ? 3 : 2)

        Curve.new(pts, closed: shut, smooth: c.smooth)
      end
      return list if list.map(&:closed).uniq.size == 1

      raise CricketError, "The curves #{name} must all be open or all be closed"
    end

    # Where two curves come closest: [place on u, place on v, point on u, point on v].
    # a, b: samples of both.
    def meet(u, v, a, b)
      best = Float::INFINITY
      i = j = 0
      a.each_with_index do |(x, y, z), k|
        b.each_with_index do |(p, q, r), l|
          d = ((x - p) * (x - p)) + ((y - q) * (y - q)) + ((z - r) * (z - r))
          next if d >= best

          best = d
          i = k
          j = l
        end
      end
      t = i / SAMPLES.to_f
      s = j / SAMPLES.to_f
      p = u.at(t)
      q = v.at(s)
      # Step to where the two tangent lines come closest, as long as that helps.
      12.times do
        d = q - p
        e = u.tangent(t) * u.length
        f = v.tangent(s) * v.length
        ee = e.length2
        ff = f.length2
        ef = e.dot(f)
        det = (ee * ff) - (ef * ef)
        break if det < 1e-9 * ee * ff

        dt = ((d.dot(e) * ff) - (d.dot(f) * ef)) / det
        ds = ((d.dot(e) * ef) - (d.dot(f) * ee)) / det
        step = 1.0
        found = nil
        5.times do
          nt = inside(u, t + (dt * step))
          ns = inside(v, s + (ds * step))
          np = u.at(nt)
          nq = v.at(ns)
          break found = [nt, ns, np, nq] if np.distance(nq) < p.distance(q)

          step /= 2
        end
        break unless found

        moved = p.distance(found[2]) + q.distance(found[3])
        t, s, p, q = found
        break if moved < 1e-9
      end
      return [t, s, p, q] if u.smooth && v.smooth

      # Corners mislead the tangents, so also go to and fro between the curves.
      8.times do
        ns, nq, = v.closest(p)
        nt, np, d = u.closest(nq)
        break if d >= p.distance(q) - 1e-9

        t, s, p, q = nt, ns, np, nq
      end
      [t, s, p, q]
    end

    def inside(curve, t) = curve.closed ? t % 1.0 : t.clamp(0.0, 1.0)

    def samples(curve)
      Array.new(curve.closed ? SAMPLES : SAMPLES + 1) { |i| curve.at(i / SAMPLES.to_f).to_a }
    end

    def check_gaps(us, vs, cross, size)
      gap = 0.0
      us.each_index do |i|
        vs.each_index do |j|
          _, _, p, q = cross[i][j]
          d = p.distance(q)
          gap = d if d > gap
          next if d <= size * 0.05

          raise CricketError, "Curve #{i + 1} along and curve #{j + 1} across pass each other at #{d.round(1)} mm. " \
                              'Every curve of one list must cross every curve of the other'
        end
      end
      gap
    end

    # ---- order and direction ------------------------------------------------------

    # Sorts both families and turns curves round, so that all crossings follow each other the same way.
    def arrange(us, vs, cross)
      order_v = sorted(cross[0].map(&:first), us[0].closed)
      vs = vs.values_at(*order_v)
      cross = cross.map { |row| row.values_at(*order_v) }
      order_u = sorted(cross.map { |row| row[0][1] }, vs[0].closed)
      us = us.values_at(*order_u)
      cross = cross.values_at(*order_u)
      us = us.each_with_index.map { |c, i| turn(c, us[0], cross[i], cross[0], 0) }
      vs = vs.each_with_index.map { |c, j| turn(c, vs[0], cross.map { |row| row[j] }, cross.map(&:first), 1) }
      [us, vs, cross]
    end

    # Along the first curve; round a loop from the first of the list on.
    def sorted(places, closed)
      first = closed ? places[0] : 0.0
      places.each_index.sort_by { |i| closed ? (places[i] - first) % 1.0 : places[i] }
    end

    # Turns a curve round when it runs the other way than the first one. Changes its places in `cross` as well.
    def turn(curve, first, cross, model, side)
      ts = cross.map { |c| c[side] }
      back = if !curve.closed then ts[-1] < ts[0]
             elsif ts.size > 2 then ((ts[1] - ts[0]) % 1.0) > ((ts[2] - ts[0]) % 1.0)
             else # two crossings on a loop do not tell, so compare the loops themselves
               there, back = [1, -1].map do |k|
                 (1..7).sum { |i| (curve.at((ts[0] + (k * i / 8.0)) % 1.0) - first.at((model[0][side] + (i / 8.0)) % 1.0)).length2 }
               end
               back < there
             end
      return curve unless back

      cross.each { |c| c[side] = curve.closed ? -c[side] % 1.0 : 1 - c[side] }
      curve.reverse
    end

    # Mean places of the crossings, from 0 to 1. Changes the places of closed curves so that they rise.
    def knots(places, curves, name)
      closed = curves[0].closed
      sum = Array.new(places[0].size, 0.0)
      places.each do |ts|
        run = closed ? ts.map { |t| (t - ts[0]) % 1.0 } : ts
        if run.each_cons(2).any? { |a, b| b - a < 1e-5 }
          raise CricketError, "The curves #{name} touch or cross each other, or lie in a different order on different curves"
        end

        span = closed ? 1.0 : run[-1] - run[0]
        run.each_with_index { |t, k| sum[k] += (t - run[0]) / span / places.size }
      end
      sum[-1] = 1.0 unless closed
      sum
    end

    # ---- curves over shared places -------------------------------------------------

    # A curve measured so that its crossings come at the shared places (knots).
    class Way
      attr_reader :corners, :left, :closed

      def initialize(curve, knots, places)
        @curve = curve
        @closed = curve.closed
        @x = knots.dup
        @y = @closed ? places.map { |t| places[0] + ((t - places[0]) % 1.0) } : places.dup
        if @closed
          @x << 1.0
          @y << (@y[0] + 1)
        end
        @slopes = slopes
        @left = @closed ? 0.0 : [places[0], 1 - places[-1]].max * curve.length
        @corners = find_corners
      end

      def point(u) = @curve.at(place(u))

      # How far the curve turns between two places, in degrees.
      def turn(from, to)
        dirs = Array.new(9) { |i| @curve.tangent(place(from + ((to - from) * i / 8.0))) }
        dirs.each_cons(2).sum { |a, b| Math.acos(a.dot(b).clamp(-1.0, 1.0)) } * 180 / Math::PI
      end

      def span(from, to) = (place(to) - place(from)).abs * @curve.length

      private

      # Rises everywhere and bends smoothly (Fritsch and Carlson).
      def slopes
        n = @x.size
        d = Array.new(n - 1) { |i| (@y[i + 1] - @y[i]) / (@x[i + 1] - @x[i]) }
        h = Array.new(n - 1) { |i| @x[i + 1] - @x[i] }
        mean = lambda do |i, k|
          w = (2 * h[k]) + h[i]
          v = h[k] + (2 * h[i])
          (w + v) / ((w / d[i]) + (v / d[k]))
        end
        inner = (1...(n - 1)).map { |i| mean.(i - 1, i) }
        return [mean.(n - 2, 0), *inner, mean.(n - 2, 0)] if @closed
        return [d[0], d[0]] if n == 2

        tip = lambda do |a, b, ha, hb|
          s = ((((2 * ha) + hb) * a) - (ha * b)) / (ha + hb)
          s.clamp(a * 0.1, a * 3)
        end
        [tip.(d[0], d[1], h[0], h[1]), *inner, tip.(d[-1], d[-2], h[-1], h[-2])]
      end

      def place(u)
        u = u.clamp(0.0, 1.0)
        k = ((@x.bsearch_index { |x| x > u } || @x.size) - 1).clamp(0, @x.size - 2)
        h = @x[k + 1] - @x[k]
        t = (u - @x[k]) / h
        return @y[k] if t.zero?

        t2 = t * t
        t3 = t2 * t
        y = (@y[k] * ((2 * t3) - (3 * t2) + 1)) + (@slopes[k] * h * (t3 - (2 * t2) + t)) + (@y[k + 1] * ((3 * t2) - (2 * t3))) + (@slopes[k + 1] * h * (t3 - t2))
        @closed ? y % 1.0 : y.clamp(0.0, 1.0)
      end

      # The shared places where this curve turns sharply.
      def find_corners
        pts = @curve.points
        n = pts.size
        least = @curve.smooth ? Curve::CORNER : 1 - 1e-6
        dirs = Array.new(@curve.segment_count) { |i| (pts[(i + 1) % n] - pts[i]).normalize }
        (@closed ? (0...n) : (1...(n - 1))).filter_map do |i|
          next if dirs[i - 1].dot(dirs[i]) >= least

          t = @curve.lengths[i] / @curve.length
          t += 1 if @closed && t < @y[0]
          next if t <= @y[0] || t >= @y[-1]

          lo = 0.0
          hi = 1.0
          50.times do
            m = (lo + hi) / 2
            y = place(m)
            y += 1 if @closed && y < @y[0]
            y < t ? lo = m : hi = m
          end
          (lo + hi) / 2
        end
      end
    end

    # Places for the points of the surface: at every crossing, at the corners, and evenly in between.
    def places(ways, knots, steps)
      ring = ways[0].closed ? knots + [1.0] : knots
      spans = ring.each_cons(2).to_a
      length = spans.map { |a, b| ways.sum { |w| w.span(a, b) } }
      total = length.sum
      out = spans.each_with_index.flat_map do |(a, b), k|
        n = if steps.positive? then (steps * length[k] / total).round
            else ways.map { |w| (w.corners.empty? ? w.turn(a, b) / TURN : 1).ceil }.max.clamp(3, 48)
            end
        n = [n, 1].max
        Array.new(n) { |i| a + ((b - a) * i / n) }
      end
      out << 1.0 unless ways[0].closed
      extra = ways.flat_map(&:corners).uniq { |c| (c * 1e5).round }
      out = out.reject { |t| !ring.include?(t) && extra.any? { |c| (c - t).abs < 0.3 / out.size } } + extra
      out.sort.each_with_object([]) { |t, list| list << t if list.empty? || t - list[-1] > 1e-6 }
    end

    # ---- putting it together ---------------------------------------------------------

    def weave(ways_u, ways_v, middle, at_u, at_v, knots_u, knots_v)
      share_u = Splines.weights(knots_u, at_u, ways_u[0].closed) # [place][curve across]
      share_v = Splines.weights(knots_v, at_v, ways_v[0].closed)
      # Every curve along, less what the crossings already give.
      base = ways_u.each_with_index.map do |w, i|
        at_u.each_with_index.map do |u, k|
          p = w.point(u)
          x = p.x
          y = p.y
          z = p.z
          share_u[k].each_with_index do |s, j|
            q = middle[i][j]
            x -= q.x * s
            y -= q.y * s
            z -= q.z * s
          end
          [x, y, z]
        end
      end
      at_v.each_with_index.map do |v, r|
        cols = ways_v.map { |w| w.point(v) }
        at_u.each_index.map do |k|
          x = y = z = 0.0
          share_v[r].each_with_index do |s, i|
            a, b, c = base[i][k]
            x += a * s
            y += b * s
            z += c * s
          end
          share_u[k].each_with_index do |s, j|
            q = cols[j]
            x += q.x * s
            y += q.y * s
            z += q.z * s
          end
          V3.new(x, y, z)
        end
      end
    end

    # Cubic splines written as weights: how much each knot counts at a place.
    module Splines
      module_function

      # 2 knots give a straight line, 3 a parabola. More: the outer two spans on each side share one cubic.
      def weights(knots, at, closed)
        n = knots.size
        return at.map { |t| [1 - t, t] } if n == 2 && !closed
        return at.map { |t| parabola(knots, t) } if n == 3 && !closed

        ring = closed ? knots + [knots[0] + 1] : knots
        h = ring.each_cons(2).map { |a, b| b - a }
        bend = moments(n, h, closed) # [knot][curve]: second slope at the knot when only that curve is 1
        at.map do |t|
          k = ((ring.bsearch_index { |x| x > t } || ring.size) - 1).clamp(0, ring.size - 2)
          b = (t - ring[k]) / h[k]
          a = 1 - b
          i = k
          j = (k + 1) % n
          ca = ((a * a * a) - a) * h[k] * h[k] / 6
          cb = ((b * b * b) - b) * h[k] * h[k] / 6
          Array.new(n) { |c| (i == c ? a : 0.0) + (j == c ? b : 0.0) + (bend[i][c] * ca) + (bend[j][c] * cb) }
        end
      end

      def parabola(knots, t)
        Array.new(3) do |i|
          a = knots[i - 1]
          b = knots[i - 2]
          (t - a) * (t - b) / ((knots[i] - a) * (knots[i] - b))
        end
      end

      def moments(n, h, closed)
        m = Array.new(n) { Array.new(n, 0.0) }
        r = Array.new(n) { Array.new(n, 0.0) }
        n.times do |i|
          if closed || (i.positive? && i < n - 1)
            p = (i - 1) % n
            q = (i + 1) % n
            m[i][p] += h[i - 1] / 6
            m[i][i] += (h[i - 1] + h[i]) / 3
            m[i][q] += h[i] / 6
            r[i][p] += 1 / h[i - 1]
            r[i][i] -= (1 / h[i - 1]) + (1 / h[i])
            r[i][q] += 1 / h[i]
          else # the third slope does not change at the knot next to the end
            a, b, c, d, e = i.zero? ? [0, 1, 2, h[0], h[1]] : [n - 1, n - 2, n - 3, h[-1], h[-2]]
            m[i][a] = e
            m[i][b] = -(d + e)
            m[i][c] = d
          end
        end
        solve(m, r)
      end

      # Gauss, with the right-hand sides as columns.
      def solve(m, r)
        n = m.size
        n.times do |c|
          p = (c...n).max_by { |i| m[i][c].abs }
          m[c], m[p] = m[p], m[c]
          r[c], r[p] = r[p], r[c]
          n.times do |i|
            next if i == c || m[i][c].zero?

            f = m[i][c] / m[c][c]
            (c...n).each { |k| m[i][k] -= m[c][k] * f }
            n.times { |k| r[i][k] -= r[c][k] * f }
          end
        end
        r.each_with_index.map { |row, i| row.map { |v| v / m[i][i] } }
      end
    end
  end
end
