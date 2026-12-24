# frozen_string_literal: true

module Cricket
  # Profiles carried along two rails. Every row of points runs from a place on one rail to the matching
  # place on the other. A profile is kept as x (0 on rail A, 1 on rail B), y (height, square to the way
  # ahead) and z (how far it leans ahead).
  module TwoRails
    TURN = 7.5     # degrees a profile may tip from one row to the next
    BLEND = 8      # rows from one profile to the next
    MOST = 300_000 # points

    # flip: the rows run the other way round than the upper side of the profile wants.
    Skin = Struct.new(:rows, :closed_u, :closed_v, :smooth, :flip, :notes)

    module_function

    # drawn: the profiles are flat drawings; otherwise they already stand in their place between the rails.
    def run(profiles, rail_a, rail_b, drawn: true, scale: false)
      raise CricketError, 'Give at least 1 profile' if profiles.empty?

      closed = profiles.first.closed
      raise CricketError, 'Use only closed profiles or only open profiles, not a mixture' unless profiles.all? { |p| p.closed == closed }

      rails = Pair.new(rail_a, rail_b)
      notes = []
      spots = drawn ? spread(profiles.size, rails.closed) : rails.pin(profiles, notes)
      order = spots.each_index.sort_by { |i| spots[i] }
      spots = spots.sort
      profiles = profiles.values_at(*order)
      rows = rails.rows(spots)
      check_width(rows, rails.closed, closed && !scale)
      shapes = profiles.each_with_index.map do |p, i|
        drawn ? flat_shape(p, scale) : placed_shape(p, rows.find { |r| r.a == spots[i] }, scale)
      end
      shapes = matched(shapes, profiles, rows.sum(&:width) / rows.size, scale) if shapes.size > 1
      count = rows.size * shapes[0].size
      raise CricketError, "This makes #{count} points. Use rails and profiles with fewer points" if count > MOST

      points = rows.map { |r| place(blend(shapes, spots, r.a, rails.closed), r, scale) }
      if folded?(points, rows, rails.closed)
        notes << 'The shape folds over itself where the rails bend sharply. Use a lower profile, or rails with wider bends'
      end
      round = ->(c) { c.smooth || (!c.closed && c.points.size == 2) }
      Skin.new(points, closed, rails.closed, rails.round? && profiles.all?(&round), closed == rails.upright?, notes)
    end

    def spread(count, closed)
      return [0.0] if count == 1

      Array.new(count) { |i| i / (closed ? count : count - 1).to_f }
    end

    # ---- profiles --------------------------------------------------------------

    def corners_of(profile)
      pts = profile.closed ? Poly.clean_loop(profile.points) : Curve.distinct(profile.points, false, 1e-3)
      raise CricketError, 'The profile is too small to sweep' if pts.size < (profile.closed ? 3 : 2)

      pts
    end

    # From a drawing on the XY plane. An open one is turned until its two ends are level.
    def flat_shape(profile, scale)
      pts = corners_of(profile)
      upright = 'Draw the profile on the XY plane (seen from above), or set Position to in place'
      if profile.closed
        a = Poly.area_2d(pts.map { |p| [p.x, p.y] })
        raise CricketError, upright if a.abs < 1e-6

        pts = [pts[0], *pts.drop(1).reverse] if a.negative?
        low, high = pts.map(&:x).minmax
        unit = scale ? high - low : 1.0
        return pts.map { |p| V3.new((p.x - low) / (high - low), p.y / unit, 0) }
      end
      raise CricketError, upright if pts.map(&:y).minmax.inject(:-).zero? && pts.map(&:z).minmax.inject(:-).abs > 1e-3

      pts = pts.reverse if pts[0].x > pts[-1].x + 1e-6
      pts = pts.map { |p| V3.new(p.x - pts[0].x, p.y - pts[0].y, 0) }
      l = pts[-1].length
      raise CricketError, 'The two ends of the profile are in the same place. Close it, or move the ends apart' if l < 1e-3

      x = pts[-1] / l
      unit = scale ? l : 1.0
      pts.map { |p| V3.new(p.dot(x) / l, ((x.x * p.y) - (x.y * p.x)) / unit, 0) }
    end

    # From a curve that stands between the rails, as seen from its row.
    def placed_shape(profile, row, scale)
      pts = corners_of(profile)
      raise CricketError, 'The rails touch where a profile stands. Put the profile where they are apart' if row.width < 1e-3

      unit = scale ? row.room : 1.0
      det = row.across.dot(row.up.cross(row.ahead))
      pts = pts.map do |p|
        d = p - row.low
        V3.new(d.dot(row.up.cross(row.ahead)) / det, row.across.dot(d.cross(row.ahead)) / det / unit, row.across.dot(row.up.cross(d)) / det / unit)
      end
      if profile.closed
        a = Poly.area_2d(pts.map { |p| [p.x, p.y] })
        raise CricketError, 'A profile lies along the rails instead of across them' if a.abs < 1e-9

        return a.negative? ? [pts[0], *pts.drop(1).reverse] : pts
      end
      pts[0].x > pts[-1].x ? pts.reverse : pts
    end

    # The same number of points for all, corner opposite corner. Measured at a middling width.
    def matched(shapes, profiles, width, scale)
      h = scale ? width : 1.0
      curves = shapes.each_with_index.map do |s, i|
        Curve.new(s.map { |p| V3.new(p.x * width, p.y * h, p.z * h) }, closed: profiles[i].closed, smooth: profiles[i].smooth)
      end
      Solids.match(curves).map { |pts| pts.map { |p| V3.new(p.x / width, p.y / h, p.z / h) } }
    end

    # The profile at a place between the given ones: straight from one to the other for two, smooth for more.
    def blend(shapes, spots, at, closed)
      n = shapes.size
      return shapes[0] if n == 1

      xs = spots
      list = shapes
      if closed
        xs = [spots[-1] - 1, *spots, spots[0] + 1]
        list = [shapes[-1], *shapes, shapes[0]]
      end
      k = xs.rindex { |x| x <= at } || 0
      return list[k] if k == xs.size - 1 || at <= xs[0]

      l = xs[k + 1] - xs[k]
      t = (at - xs[k]) / l
      return list[k].zip(list[k + 1]).map { |p, q| p.lerp(q, t) } if n == 2

      # Slopes from the neighbours, which run on round a loop.
      slope = lambda do |i|
        a, b = closed ? [i - 1, i + 1] : [[i - 1, 0].max, [i + 1, n - 1].min]
        if closed && (i.zero? || i == list.size - 1)
          a = i.zero? ? n - 1 : i - 1
          b = i.zero? ? 1 : 2
          span = i.zero? ? (xs[n] - xs[n - 1]) + (xs[1] - xs[0]) : (xs[i] - xs[i - 1]) + (xs[2] - xs[1])
          next [list[a], list[b], l / span]
        end
        [list[a], list[b], l / (xs[b] - xs[a])]
      end
      a0, b0, s0 = slope.(k)
      a1, b1, s1 = slope.(k + 1)
      t2 = t * t
      t3 = t2 * t
      m0 = (t3 - (2 * t2) + t) * s0
      m1 = (t3 - t2) * s1
      h = (3 * t2) - (2 * t3)
      Array.new(shapes[0].size) do |i|
        list[k][i].lerp(list[k + 1][i], h) + ((b0[i] - a0[i]) * m0) + ((b1[i] - a1[i]) * m1)
      end
    end

    def place(shape, row, scale)
      h = scale ? row.room : 1.0
      o = row.low
      x = row.across
      y = row.up * h
      z = row.ahead * h
      shape.map do |p|
        V3.new(o.x + (x.x * p.x) + (y.x * p.y) + (z.x * p.z), o.y + (x.y * p.x) + (y.y * p.y) + (z.y * p.z),
               o.z + (x.z * p.x) + (y.z * p.y) + (z.z * p.z))
      end
    end

    # ---- checks ------------------------------------------------------------------

    def check_width(rows, closed, solid)
      least = rows.map(&:width).max * 1e-3
      tight = rows.each_index.select { |i| rows[i].width <= least }
      if tight.any? { |i| closed || (i.positive? && i < rows.size - 1) }
        raise CricketError, 'The rails touch between their ends. Move them apart, or split them there'
      end
      return if tight.empty? || !solid

      raise CricketError, 'The rails meet at an end. Set Height to scale, so that the solid can end in a point there'
    end

    # Does any point move back while the rails move ahead?
    def folded?(points, rows, closed)
      (closed ? rows.size : rows.size - 1).times.any? do |i|
        j = (i + 1) % rows.size
        m = (rows[j].low + (rows[j].across * 0.5)) - (rows[i].low + (rows[i].across * 0.5))
        least = -1e-3 * m.length2
        points[i].each_index.any? { |k| (points[j][k] - points[i][k]).dot(m) < least }
      end
    end

    # ---- rails --------------------------------------------------------------------

    # Where a profile stands. low: the place on rail A; across: from there to rail B; up: as long as one mm of
    # height needs here, which is more in a corner; room: the width square to the way ahead.
    Row = Struct.new(:a, :low, :across, :width, :room, :ahead, :before, :after, :up)

    # Two rails and which places on them belong together.
    class Pair
      LOOK = 120       # places compared when lining up closed rails
      BEND = Math.cos(20 * Math::PI / 180)
      SIDE = 1e-6      # how far from a corner its two directions are read

      attr_reader :closed

      def initialize(a, b)
        @a = tidy(a, 'Rail A')
        @b = tidy(b, 'Rail B')
        raise CricketError, 'Use two open rails or two closed rails, not one of each' unless @a.closed == @b.closed

        @closed = @a.closed
        @closed ? line_up_loops : line_up
      end

      # Neither rail has a corner.
      def round? = [@a, @b].all? { |r| r.points.size == 2 || (r.smooth && corners(r).empty?) }

      # Does the upper side of the profile point the way of (A to B) x (way ahead)?
      def upright? = @sign.positive?

      # Where the profiles stand, as places on rail A. The places they touch on both rails are made to match.
      def pin(profiles, notes)
        gap = 0.0
        pins = profiles.map do |p|
          a, b = p.closed ? [touch(@a, p.points), touch(@b, p.points)] : ends_on(p)
          gap = [gap, a[2], b[2]].max
          [a[0], b[0]]
        end
        size = profiles.map { |p| p.points.first.distance(p.points.max_by { |q| q.distance(p.points.first) }) }.min
        raise CricketError, 'A profile stands far away from the rails. Its two sides must touch them' if gap > size
        notes << "A profile misses the rails by #{gap.round(1)} mm" if gap > [size * 0.01, 0.1].max

        pins = pins.map { |a, b| [a, b + (match(a) - b).round] } if @closed
        order = pins.sort
        ring = @closed ? order + [[order[0][0] + 1, order[0][1] + 1]] : order
        if ring.each_cons(2).any? { |p, q| q[0] - p[0] < 1e-4 || q[1] - p[1] < 1e-4 }
          raise CricketError, 'Two profiles cross each other or stand in the same place'
        end

        # The places that matched before stay, as far as they still fit in between.
        kept = @match.select { |m| pins.all? { |p| apart?(m, p) } }
        self.match = (kept + pins).sort
        pins.map(&:first)
      end

      # Every Row, from the start of the rails to their end.
      def rows(spots)
        from, to = @closed ? [0.0, 1.0] : [@match[0][0], @match[-1][0]]
        fixed = spots.dup
        fixed.push(from, to) unless @closed
        fixed << 0.0 if @closed && fixed.empty?
        loose = []
        [[@a, ->(t) { t }], [@b, method(:back)]].each do |rail, own|
          ts = rail.points.each_index.map { |i| rail.lengths[i] / rail.length }
          hard = rail.smooth ? corners(rail) : ts
          fixed.concat(hard.map(&own))
          loose << (ts - hard).map(&own)
        end
        at = thin(fixed.map { |t| @closed ? t % 1.0 : t }.select { |t| t.between?(from, to) }, spots)
        loose.sort_by { |l| -l.size }.each { |l| at = fill(at, l.select { |t| t.between?(from, to) }) }
        at = blended(at, spots) if spots.size > 1
        at = (at + [0.0, 0.25, 0.5, 0.75]).uniq.sort if @closed && at.size < 4
        out = stand(tipped(at))
        return out if out.each_cons(2).all? { |r, s| r.after.dot(s.before) > 0.2 }

        raise CricketError, 'The rails cross each other. Use rails that stay side by side'
      end

      private

      def tidy(rail, what)
        pts = Curve.distinct(rail.points, rail.closed, 1e-3)
        shut = rail.closed || (pts.size > 3 && pts[0].near?(pts[-1], 1e-3))
        pts = pts[0...-1] if shut && !rail.closed
        raise CricketError, "#{what} is too short" if pts.size < (shut ? 3 : 2)

        Curve.new(pts, closed: shut, smooth: rail.smooth)
      end

      # ---- which place belongs to which

      def line_up
        there = back = 0.0
        17.times do |i|
          p = @a.at(i / 16.0)
          there += (p - @b.at(i / 16.0)).length2
          back += (p - @b.at(1 - (i / 16.0))).length2
        end
        @b = @b.reverse if back < there * (1 - 1e-9)
        ca = corners(@a)
        cb = corners(@b)
        pairs = ca.size == cb.size ? ca.zip(cb) : []
        pairs = near_pairs(ca, cb) if pairs.empty? || pairs.any? { |s, t| (s - t).abs > 0.25 }
        self.match = [[0.0, 0.0], *pairs, [1.0, 1.0]]
      end

      def line_up_loops
        pa = Array.new(LOOK) { |i| @a.at(i / LOOK.to_f).to_a }
        best = [@b, @b.reverse].flat_map do |rail|
          pb = Array.new(LOOK) { |i| rail.at(i / LOOK.to_f).to_a }
          Array.new(LOOK) do |s|
            sum = 0.0
            pa.each_with_index do |(x, y, z), i|
              u, v, w = pb[(i + s) - LOOK]
              sum += ((x - u)**2) + ((y - v)**2) + ((z - w)**2)
            end
            [sum, s / LOOK.to_f, rail]
          end
        end.min_by(&:first)
        @b = best[2]
        shift = settle(best[1])
        ca = corners(@a)
        cb = corners(@b).map { |t| t + (shift - t).ceil }.sort # one turn, starting from the shift
        pairs = []
        if ca.any? && ca.size == cb.size
          # Of all ways to go round, the one with the corners closest together.
          pairs = (-1..1).flat_map { |turn| cb.map { |t| t + turn } }.each_cons(ca.size).map { |list| ca.zip(list) }
                         .min_by { |ps| ps.sum { |s, t| (@a.at(s) - @b.at(t)).length2 + ((t - s - shift).abs * 1e-6) } }
          pairs = [] if pairs.any? { |s, t| (t - s - shift).abs > 0.25 }
        end
        pairs = near_pairs(ca, cb, shift) if pairs.empty?
        self.match = pairs.empty? ? [[0.0, shift]] : pairs
      end

      # The best shift between two steps of the first look.
      def settle(shift)
        cost = ->(s) { (0...40).sum { |i| (@a.at(i / 40.0) - @b.at((i / 40.0) + s)).length2 } }
        lo = shift - (1.0 / LOOK)
        hi = shift + (1.0 / LOOK)
        40.times do
          m = lo + ((hi - lo) * 0.382)
          n = lo + ((hi - lo) * 0.618)
          cost.(m) <= cost.(n) ? hi = n : lo = m
        end
        s = (lo + hi) / 2
        near = @b.points.each_index.map { |i| t = @b.lengths[i] / @b.length; t + (s - t).round }.min_by { |t| (t - s).abs }
        (near - s).abs < 1e-5 ? near : s
      end

      # Corners that lie about opposite each other.
      def near_pairs(ca, cb, shift = 0.0)
        out = []
        ca.each do |s|
          t = cb.map { |b| @closed ? b + (s + shift - b).round : b }.min_by { |b| (b - s - shift).abs } or break
          out << [s, t] if (t - s - shift).abs < 0.05 && (out.empty? || t > out[-1][1] + 1e-6)
        end
        out.size > 1 && @closed && out[-1][1] - out[0][1] >= 1 ? [] : out
      end

      # list: [[place on A, place on B], ...], both rising.
      def match=(list)
        @match = list
        @table = @closed ? [[list[-1][0] - 1, list[-1][1] - 1], *list, [list[0][0] + 1, list[0][1] + 1]] : list
      end

      def match(a) = look_up(a, 0, 1)

      def back(b)
        if @closed
          b += (@table[0][1] - b).ceil
          b -= 1 while b > @table[-1][1]
        end
        look_up(b, 1, 0)
      end

      def look_up(v, from, to)
        k = (@table.rindex { |r| r[from] <= v } || 0).clamp(0, @table.size - 2)
        p = @table[k]
        q = @table[k + 1]
        p[to] + ((q[to] - p[to]) * (v - p[from]) / (q[from] - p[from]))
      end

      def apart?(m, pin)
        return (m[0] - pin[0]) * (m[1] - pin[1]) > 0 && (m[0] - pin[0]).abs > 1e-4 && (m[1] - pin[1]).abs > 1e-4 unless @closed

        (-1..1).all? { |t| (m[0] + t - pin[0]) * (m[1] + t - pin[1]) > 1e-8 }
      end

      def ends_on(profile)
        p = profile.points.first
        q = profile.points.last
        one = [@a.closest(p), @b.closest(q)]
        two = [@a.closest(q), @b.closest(p)]
        one.sum { |c| c[2] } <= two.sum { |c| c[2] } ? one : two
      end

      def touch(rail, points) = points.map { |p| rail.closest(p) }.min_by { |c| c[2] }

      # Places where a rail turns a real corner.
      def corners(rail)
        least = rail.smooth ? Curve::CORNER : BEND
        n = rail.points.size
        dirs = Array.new(rail.segment_count) { |i| (rail.points[(i + 1) % n] - rail.points[i]).normalize }
        (rail.closed ? (0...n) : (1...(n - 1))).select { |i| dirs[i - 1].dot(dirs[i]) < least }.map { |i| rail.lengths[i] / rail.length }
      end

      # ---- where the rows go

      # Sorted, without places that coincide. Of two, the one that a profile stands on stays.
      def thin(list, keep)
        out = []
        list.uniq.sort.each do |t|
          if out.any? && t - out[-1] < 1e-6
            out[-1] = t if keep.include?(t)
          else
            out << t
          end
        end
        out.shift if @closed && out.size > 1 && out[0] + 1 - out[-1] < 1e-6 && !keep.include?(out[0])
        out
      end

      # Adds places that are not close to one that is there already.
      def fill(at, more)
        return at if more.empty?

        room = 0.4 / more.size
        more = more.sort.select do |t|
          k = at.bsearch_index { |x| x >= t }
          near = [k ? at[k] : (@closed && at.any? ? at[0] + 1 : 9), k.nil? || k.positive? ? at[(k || 0) - 1] : (@closed ? at[-1] - 1 : -9)]
          near.all? { |x| (x - t).abs > room }
        end
        (at + more).sort
      end

      # Divides wide steps between two profiles, so that there are at least BLEND from one to the other.
      def blended(at, spots)
        ring = @closed ? at + [at[0] + 1] : at
        stops = @closed ? spots + [spots[0] + 1] : spots
        ring.each_cons(2).flat_map do |a, b|
          mid = (a + b) / 2
          mid += 1 if @closed && mid < stops[0]
          s, t = stops.each_cons(2).find { |x, y| mid.between?(x, y) }
          n = s ? ((b - a) * BLEND / (t - s) - 1e-6).ceil : 1
          Array.new([n, 1].max) { |i| (a + ((b - a) * i / n)) % (@closed ? 1.0 : 2.0) }
        end.then { |list| @closed ? list.sort : list << at[-1] }
      end

      # More rows where the profile tips over.
      def tipped(at)
        rows = stand(at)
        out = []
        rows.each_with_index do |r, i|
          out << r.a
          s = rows[i + 1] || (rows[0] if @closed) or next
          angle = Math.acos(r.after.dot(s.before).clamp(-1.0, 1.0)) * 180 / Math::PI
          n = (angle / TURN - 1e-6).ceil
          to = i + 1 == rows.size ? s.a + 1 : s.a
          (1...n).each { |k| out << ((r.a + ((to - r.a) * k / n)) % (@closed ? 1.0 : 2.0)) }
        end
        out.sort
      end

      # Rows with all their directions.
      def stand(at)
        rows = at.map { |a| row(a) }
        known = rows.select(&:before)
        raise CricketError, 'The rails touch or run in line with each other, so there is no room for a profile between them' if known.empty?

        rows.each_with_index do |r, i|
          next if r.before

          # Where the rails meet, the directions come from the nearest row that has some.
          near = known.min_by { |k| (rows.index(k) - i).abs }
          r.before = r.after = near.before
        end
        z = known.sum { |r| r.before.z }
        @sign = z < -0.05 * known.size ? -1 : 1
        rows.each_with_index do |r, i|
          r.before *= @sign
          r.after *= @sign
          k = 1 + r.before.dot(r.after)
          r.up = k < 0.05 ? r.before : (r.before + r.after) / k
          r.up = r.up.normalize * 5 if r.up.length > 5
        end
      end

      def row(a)
        b = match(a)
        p = @a.at(a)
        across = @b.at(b) - p
        width = across.length
        first = !@closed && a <= SIDE
        last = !@closed && a >= 1 - SIDE
        ways = [-SIDE, SIDE].map { |d| (@a.tangent(a + d) + @b.tangent(b + d)).normalize }
        ways[0] = ways[1] if first
        ways[1] = ways[0] if last
        ahead = (ways[0] + ways[1]).normalize
        square = ->(t) { across.cross(t).length / [width, 1e-12].max }
        ups = ways.map { |t| u = across.cross(t); u.length < 1e-3 * width || width < 1e-6 ? nil : u.normalize }
        ups = [nil, nil] unless ups.all?
        # In a corner the row runs slantwise, so the rails are further apart along it than they really are.
        room = ups[0] ? width * square.(ways[0]) / [square.(ahead), 1e-6].max : width
        Row.new(a, p, across, width, room, ahead, *ups)
      end
    end
  end
end
