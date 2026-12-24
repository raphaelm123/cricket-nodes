# frozen_string_literal: true

module Cricket
  # Corners and bends that are tighter than the thing that goes round them. The shape is seen as many lines that run along
  # the path. On the inside of a tight bend such a line would run backwards, which folds the shape over itself. There
  # the piece that runs backwards is left out and the lines before and after it meet instead.
  module Bends
    MITRE = 2.01  # a corner may stick out this many times the radius: up to a turn of 120 degrees
    BACK = -0.99999 # cosine of a turn straight back
    SHORT = 1e-3  # mm
    MANY = 400    # points: with more, looking for places without room takes too long
    TRIES = 7

    module_function

    def turned(v, from, to)
      k = 1 + from.dot(to)
      k < 1e-9 ? v : v - ((from + to) * (v.dot(to) / k))
    end

    # The x axis of the section on every side of a path, carried along without twist. Returns [axes, angle left over on a loop].
    def carried(dirs, x, closed)
      out = [x]
      dirs.each_cons(2) { |a, b| v = turned(out[-1], a, b); out << (v - (b * v.dot(b))).normalize }
      return [out, 0.0] unless closed

      e = turned(out[-1], dirs[-1], dirs[0])
      [out, Math.atan2(e.cross(x).dot(dirs[0]), e.dot(x))]
    end

    # Where two lines meet, or the middle of the place where they pass closest. nil when they are parallel.
    def meet(p, u, q, v)
      n = u.cross(v)
      l = n.length2
      return if l < 1e-6

      w = q - p
      ((p + (u * (w.cross(v).dot(n) / l))) + (q + (v * (w.cross(u).dot(n) / l)))) / 2
    end

    # A vector of the section after a corner, moved along the path onto the mitre plane.
    def onto_mitre(w, before, after)
      s = before + after
      w - (after * (w.dot(s) / after.dot(s)))
    end

    # ---- pipes ---------------------------------------------------------------------

    # Does a pipe with these mitres and radii fold, or stick out far at a corner?
    def tight?(pts, closed, mitres, radii)
      n = pts.size
      reach = mitres.each_with_index.map { |(_, _, s), i| radii[i] * Math.sqrt([(s * s) - 1, 0].max) }
      count = closed ? n : n - 1
      dirs = Array.new(count) { |i| pts[(i + 1) % n] - pts[i] }
      return true if mitres.each_with_index.any? { |(_, _, s), i| s > MITRE || (s == 1.0 && (closed || i.between?(1, n - 2)) && dirs[i - 1].dot(dirs[i]).negative?) }

      dirs.each_with_index.any? { |d, i| reach[i] + reach[(i + 1) % n] > d.length + 1e-6 }
    end

    # Rings of a round pipe that keep clear of each other. radii: one per point; 0 at an end gives a tip.
    # Returns [rings, same, bad]. same: { [ring, side] => [ring, side] } for points that have become one.
    # bad: the places where there is no room, as numbers of points.
    def rings(pts, closed, ts, radii, circle)
      pts, dirs, ts, radii, from = rounded(pts, closed, ts, radii)
      n = pts.size
      xs, off = carried(dirs, start_axis(dirs[0]), closed)
      out = pts.each_index.map do |i|
        r = radii[i]
        next [pts[i]] if r.zero?

        after = closed || i < n - 1 ? i : i - 1
        before = closed || i.positive? ? i - 1 : 0
        d = dirs[after]
        x = xs[after]
        x = x.rotate(d, off * ts[i] * 180 / Math::PI) unless off.zero?
        y = x.cross(d)
        x = onto_mitre(x, dirs[before], d) * r
        y = onto_mitre(y, dirs[before], d) * r
        circle.map { |a, b| pts[i] + (x * a) + (y * b) }
      end
      same = {}
      bad = []
      circle.each_index do |k|
        line = out.map { |ring| ring[k] || ring[0] }
        straighten(line, dirs, closed, bad).each do |i, (to, p)|
          out[to][k] = p if out[to].size > 1
          same[[i, k]] = [to, k] unless i == to
        end
      end
      bad = inside(out, same, pts, closed, radii) if bad.empty? && same.any?
      [out, same, bad.map { |i| from[i] }.uniq]
    end

    # Numbers of the points near a corner where the skin lies inside the pipe itself.
    def inside(rings, same, pts, closed, radii)
      line = Curve.new(pts, closed: closed)
      return [] if pts.size > MANY || line.length < SHORT

      n = pts.size
      ls = line.lengths
      near = same.keys.flat_map { |i, _| [i - 1, i, i + 1] }.uniq.select { |i| closed || i.between?(0, n - 1) }
      near.map { |i| i % n }.uniq.sort.select do |i|
        rings[i].size > 1 && rings[i].each_with_index.any? do |p, side|
          next if same[[i, side]] # its place is that of another point now

          t, _, d = line.closest(p)
          k = ((ls.bsearch_index { |l| l > t * ls[-1] } || ls.size) - 1).clamp(0, ls.size - 2)
          d < [radii[k], radii[(k + 1) % n]].min * 0.9
        end
      end
    end

    def start_axis(d)
      x = d.cross(V3::Z)
      x.length < 0.02 ? d.perpendicular.normalize : x.normalize
    end

    # Very sharp corners become several points in one place, between which the direction turns in small steps:
    # there the outside of the pipe goes round like a ball. Returns the points, the direction of every side, the
    # positions, the radii and the number that every point had.
    def rounded(pts, closed, ts, radii)
      n = pts.size
      ways = Array.new(closed ? n : n - 1) { |i| (pts[(i + 1) % n] - pts[i]).normalize }
      step = n > MANY ? 45.0 : Finer.turn(15.0)
      list = [] # [point number, direction of the side after it]
      n.times do |i|
        a = closed || i.positive? ? ways[i - 1] : nil
        b = ways[i]
        if a && b && (c = a.dot(b).clamp(-1.0, 1.0)) < (2 / (MITRE * MITRE)) - 1
          axis = c < BACK ? a.perpendicular : a.cross(b)
          turn = Math.acos(c) * 180 / Math::PI
          steps = (turn / step).ceil
          steps.times { |k| list << [i, a.rotate(axis.normalize, turn * (k + 0.5) / steps)] }
        end
        list << [i, b]
      end
      from = list.map(&:first)
      [from.map { |i| pts[i] }, list.map(&:last).compact, from.map { |i| ts[i] }, from.map { |i| radii[i] }, from]
    end

    # Takes the pieces that run backwards out of one line along the pipe.
    # Returns { point => [first point it is one with, place] } for the points that change.
    def straighten(line, dirs, closed, bad)
      n = line.size
      m = dirs.size
      first = line.first(m)
      last = Array.new(m) { |s| line[(s + 1) % n] }
      way = Array.new(m) { |s| d = last[s] - first[s]; d.dot(dirs[s]) > d.length * 0.5 && d.length > SHORT ? d.normalize : dirs[s] }
      back = ->(s) { (last[s] - first[s]).dot(dirs[s]) < SHORT }
      todo = (0...m).select(&back)
      return {} if todo.empty?

      before = Array.new(m) { |s| s.zero? && !closed ? nil : (s - 1) % m }
      after = Array.new(m) { |s| s == m - 1 && !closed ? nil : (s + 1) % m }
      gone = Array.new(m)
      left = m
      until todo.empty?
        s = todo.shift
        next if gone[s] || !back.(s)

        a = before[s]
        b = after[s]
        if left <= (closed ? 3 : 1)
          bad << s
          break
        end
        p = if a && b
              meet(line[a], way[a], line[b], way[b]) || begin
                bad << s if way[a].dot(way[b]).negative?
                last[a].lerp(first[b], 0.5)
              end
            else # the end of the pipe itself is in the corner: the end stays
              bad << (a ? s : s + 1)
              a ? last[s] : first[s]
            end
        gone[s] = true
        left -= 1
        last[a] = p if a
        first[b] = p if b
        after[a] = b if a
        before[b] = a if b
        todo.push(*[a, b].compact.select(&back))
      end
      groups(gone, first, last, n, closed)
    end

    def groups(gone, first, last, n, closed)
      m = gone.size
      out = {}
      (0...m).reject { |s| gone[s] }.each do |s|
        list = [s] # points that ended up at the start of side s
        list << ((list[-1] - 1) % n) while gone[(list[-1] - 1) % m] && (closed || list[-1].positive?) && list.size < n
        to = closed ? s : list[-1]
        list.each { |i| out[i] = [to, first[s]] } if list.size > 1
      end
      unless closed
        list = [n - 1]
        list << (list[-1] - 1) while list[-1].positive? && gone[list[-1] - 1]
        list.each { |i| out[i] = [n - 1, last[list[-1] - 1]] } if list.size > 1
      end
      out
    end

    # The mesh with the points that are the same made one. front: the number of rings before the first ring of the path.
    def joined(mesh, rings, same, front)
      at = rings.each_with_object([0]) { |r, l| l << (l[-1] + r.size) }
      map = (0...mesh.verts.size).to_a
      same.each { |(i, k), (to, side)| map[at[i + front] + k] = at[to + front] + (rings[to + front].size > 1 ? side : 0) if rings[i + front].size > 1 }
      mesh.remap(mesh.verts, map)
    end

    # What to do about a pipe without room for its corners. bad: numbers of points.
    def advice(pts, closed, ts, radii, bad)
      n = pts.size
      back = bad.find { |i| (closed || i.between?(1, n - 2)) && (pts[i] - pts[i - 1]).normalize.dot((pts[(i + 1) % n] - pts[i]).normalize) < BACK }
      return "The curve turns straight back on itself at #{place(pts[back])}, so the pipe runs through itself. Take that part of the curve out" if back

      text = "The pipe is too thick for the curve near #{place(pts[bad[0]])}: there it runs through itself. Give the curve more room there"
      good = most(pts, closed, ts, radii)
      good ? "#{text}, or make the radius #{Drawings.number(good)} or less" : text
    end

    # The largest radius that does fit, a little rounded down.
    def most(pts, closed, ts, radii)
      return if pts.size > MANY

      circle = Solids.unit_circle(8)
      low = 0.0
      high = 1.0
      TRIES.times do
        k = (low + high) / 2
        rings(pts, closed, ts, radii.map { |r| r * k }, circle)[2].empty? ? low = k : high = k
      end
      r = radii.max * low
      return if r < 0.1

      step = 10.0**(Math.log10(r).floor - 1)
      (r / step).floor * step
    end

    # ---- anything that follows a curve ------------------------------------------------

    SHARP = 30.0 # degrees: a corner that gets a clean mitre
    PLAIN = 10.0 # degrees: from here on a corner leans over just before and after it, not over the whole side

    # The section of the path at one place: a point and two axes, which on a mitre are longer and lean over.
    Section = Struct.new(:origin, :x, :y, :way) do
      def point(a, b, c = 0) = origin + (x * a) + (y * b) + (way * c)
      def mix(o, f) = Section.new(origin.lerp(o.origin, f), x.lerp(o.x, f), y.lerp(o.y, f), way)
    end

    # The way along a curve with tight corners. at: positions 0..1 of the sections. cuts: positions where geometry
    # needs points of its own. notes: what could not be made to fit.
    Guide = Struct.new(:places, :sections, :cuts, :notes, :closed) do
      def section(t)
        t = closed ? t % 1.0 : t.clamp(0.0, 1.0)
        i = ((places.bsearch_index { |v| v > t } || places.size) - 1).clamp(0, places.size - 2)
        l = places[i + 1] - places[i]
        l < 1e-12 ? sections[i] : sections[i].mix(sections[i + 1], ((t - places[i]) / l).clamp(0.0, 1.0))
      end
    end

    # reach: [[x, y], ...], how far the geometry goes sideways. levels: sorted positions (0..1) where it has points.
    # nil when the curve has no corner or bend that is too tight for it.
    def guide(curve, reach, levels)
      reach = outermost(reach)
      return if reach.all? { |x, y| Math.hypot(x, y) < SHORT }

      way = Way.new(curve, reach)
      return if way.easy?(curve.smooth ? nil : levels)

      way.shorten
      way.guide
    end

    # The points that reach furthest, in 24 directions.
    def outermost(list)
      Array.new(24) { |k| a = k * Math::PI / 12; c = Math.cos(a); s = Math.sin(a); list.max_by { |x, y| (x * c) + (y * s) } }.uniq
    end

    # A path of straight sides on which corners can be taken together.
    class Way
      def initialize(curve, reach)
        @closed = curve.closed
        @reach = reach
        @length = curve.length
        ts = curve.smooth ? fine(curve) : curve.lengths.first(curve.points.size).map { |l| l / @length }
        pts = curve.smooth ? ts.map { |t| curve.at(t) } : curve.points
        @pts = []
        @ts = []
        pts.zip(ts) { |p, t| next if @pts[-1]&.near?(p, SHORT); @pts << p; @ts << t }
        (@pts.pop; @ts.pop) while @closed && @pts.size > 1 && @pts[0].near?(@pts[-1], SHORT)
        raise CricketError, 'The curve needs at least 2 different points' if @pts.size < (@closed ? 3 : 2)

        @start = curve.frames([0.0]).first
        @stuck = {}
        measure
      end

      # Positions close enough together to follow the bends of a smooth curve.
      def fine(curve)
        n = curve.points.size
        ls = curve.lengths
        out = Array.new(curve.segment_count) do |i|
          turn = Math.acos(curve.vertex_tangent(i).dot(curve.vertex_tangent((i + 1) % n)).clamp(-1.0, 1.0)) * 180 / Math::PI
          k = [(turn / 7.5).ceil, 1].max
          Array.new(k) { |j| (ls[i] + ((ls[i + 1] - ls[i]) * j / k)) / @length }
        end.flatten
        @closed ? out : out << 1.0
      end

      def sides = @closed ? @pts.size : @pts.size - 1
      def corner?(i) = @closed || i.between?(1, @pts.size - 2)

      def measure
        n = @pts.size
        @ways = Array.new(sides) { |i| (@pts[(i + 1) % n] - @pts[i]).normalize }
        x = Bends.turned(@start.x, @start.z, @ways[0])
        @xs, @off = Bends.carried(@ways, (x - (@ways[0] * x.dot(@ways[0]))).normalize, @closed)
        @turns = Array.new(n) { |i| corner?(i) ? Math.acos(@ways[i - 1].dot(@ways[i]).clamp(-1.0, 1.0)) * 180 / Math::PI : 0.0 }
        # How far along the path every outermost line is cut off by the mitre at each point. Negative on the outside.
        @cuts = Array.new(n) do |i|
          next Array.new(@reach.size, 0.0) if @turns[i] < 1e-6

          # Straight back there is no mitre, so any size that is far too large will do.
          t = Math.tan([@turns[i], 179.9].min * Math::PI / 360)
          m = (@ways[i] - @ways[i - 1]).normalize
          m = V3::O unless m.length > 0.5
          # Seen from the side after the corner the inward direction is square to it.
          e = (m - (@ways[i] * m.dot(@ways[i])))
          e = e.length > 1e-9 ? e.normalize : @xs[i]
          y = @ways[i].cross(@xs[i])
          a = @xs[i].dot(e)
          b = y.dot(e)
          @reach.map { |u, v| ((u * a) + (v * b)) * t }
        end
      end

      def long(i) = @pts[i].distance(@pts[(i + 1) % @pts.size])
      def inside(i) = [@cuts[i].max, 0.0].max
      def either(i) = @cuts[i].map(&:abs).max

      # Side i is too short when one of the lines beside it would run backwards.
      def pinched?(i)
        j = (i + 1) % @pts.size
        l = long(i)
        inside(i) + inside(j) > l && @cuts[i].zip(@cuts[j]).any? { |a, b| a + b > l - SHORT }
      end

      def easy?(levels)
        @turns.each_index.none? { |i| (@turns[i] > SHARP && either(i) > SHORT) || (levels && crossed?(i, levels)) } && (0...sides).none? { |i| pinched?(i) }
      end

      # Do the points of the geometry just before and just after a slight corner run through each other?
      def crossed?(i, levels)
        r = inside(i) / @length
        return false if r * @length < SHORT

        near = 1e-6
        k = levels.bsearch_index { |t| t > @ts[i] + near } or return false
        j = levels.bsearch_index { |t| t >= @ts[i] - near }
        return false if j.zero?

        if j < k then [levels[k] - @ts[i], @ts[i] - levels[j - 1]].min < r
        else levels[k] - levels[j - 1] < 2 * r
        end
      end

      # Takes sides that are too short out, so that the sides before and after them meet in one corner. Every round takes
      # all that lie clear of each other.
      def shorten
        until (list = runs).empty?
          taken = {}
          corners = []
          list.each do |a, b|
            c, d, p = join(a, b)
            next block(a, b) unless p

            near = ((c - 1)..(d + 2)).map { |k| k % @pts.size }
            next if near.any? { |k| taken[k] }

            near.each { |k| taken[k] = true }
            corners << [c, d, p]
          end
          replace(corners) if corners.any?
        end
      end

      # Sides next to each other that are all too short: [first, last], which on a loop may count on past the end.
      def runs
        bad = Array.new(sides) { |i| !@stuck[@ts[i]] && pinched?(i) }
        return [] unless bad.any?
        return [[0, sides - 1]] if bad.all?

        from = @closed ? bad.index(false) : 0
        (from...(from + sides)).select { |i| bad[i % sides] }.slice_when { |a, b| b > a + 1 }.map { |l| [l[0], l[-1]] }
      end

      def block(a, b)
        n = @pts.size
        (a..b).each { |k| @stuck[@ts[k % n]] = true }
        @full ||= @pts[(a..(b + 1)).map { |k| k % n }.max_by { |k| inside(k) }]
      end

      # Where sides a to b can become one corner: [first side, last side, place]. More sides may have to go. nil when it cannot be done.
      def join(a, b)
        n = @pts.size
        loop do
          return if b - a + 1 > sides - (@closed ? 3 : 2) || (!@closed && (a < 1 || b > sides - 2))

          u = @ways[(a - 1) % n]
          v = @ways[(b + 1) % n]
          p = Bends.meet(@pts[a % n], u, @pts[(b + 1) % n], v) or return
          if (p - @pts[(a - 1) % n]).dot(u) < SHORT then a -= 1
          elsif (@pts[(b + 2) % n] - p).dot(v) < SHORT then b += 1
          else return [a, b, p]
          end
        end
      end

      def replace(corners)
        n = @pts.size
        gone = {}
        fresh = corners.map do |a, b, p|
          (a..(b + 1)).each { |k| gone[k % n] = true }
          [((@ts[a % n] + (a.div(n)) + @ts[(b + 1) % n] + (b + 1).div(n)) / 2) % 1.0, p]
        end
        list = (0...n).reject { |k| gone[k] }.map { |k| [@ts[k], @pts[k]] } + fresh
        @ts, @pts = list.sort_by(&:first).transpose
        measure
      end

      def guide
        n = @pts.size
        rows = [] # [position, section, is it a place to cut?]
        n.times do |i|
          rows << [@ts[i], section(i), @turns[i] > PLAIN]
          next if i >= sides

          j = (i + 1) % n
          l = long(i)
          a, b = [i, j].map { |k| @turns[k] > PLAIN ? either(k) * 2 : 0.0 }
          a, b = a * l / (a + b), b * l / (a + b) if a + b > l
          next if a + b > l - 0.1

          t1 = @ts[j] + (j.zero? ? 1 : 0)
          [[a, a], [b, l - b]].each do |zone, at|
            next if zone < 0.1

            t = @ts[i] + ((t1 - @ts[i]) * at / l)
            rows << [t, flat(@pts[i] + (@ways[i] * at), i, t), true]
          end
        end
        rows << [@ts[0] + 1, rows[0][1], rows[0][2]] if @closed
        if @closed && @ts[0].positive? # the first corner has moved away from the start
          rows.unshift([rows[-2][0] - 1, rows[-2][1], rows[-2][2]])
        end
        Guide.new(rows.map(&:first), rows.map { |r| r[1] }, rows.select(&:last).map { |r| r[0] % 1.0 }.uniq.reject { |t| t < 1e-6 && !@closed }, notes, @closed)
      end

      def axes(i, t)
        d = @ways[i]
        x = @xs[i]
        x = x.rotate(d, @off * t * 180 / Math::PI) unless @off.zero?
        [x, d.cross(x)]
      end

      def flat(p, i, t) = Section.new(p, *axes(i, t), @ways[i])

      def section(i)
        k = [i, sides - 1].min
        s = flat(@pts[i], k, @ts[i])
        return s if @turns[i] < 1e-6 || @turns[i] > 179.4

        s.x, s.y = [s.x, s.y].map { |w| Bends.onto_mitre(w, @ways[i - 1], @ways[k]) }
        s
      end

      def notes
        long = @turns.each_index.max_by { |i| @turns[i] }
        return ["The curve turns straight back on itself at #{Bends.place(@pts[long])}, so the geometry runs through itself. Take that part of the curve out"] if @turns[long] > 179.4
        return ["The geometry is too wide for the curve near #{Bends.place(@full)}: there it runs through itself. Give the curve a wider bend or longer sides there, or make the geometry narrower"] if @full
        return [] if @turns[long] < 121

        ["The curve turns back sharply near #{Bends.place(@pts[long])}, so the geometry gets a long point there. Give the curve a wider bend there"]
      end
    end

    def place(p) = "(#{p.to_a.map { |v| v.round.to_s }.join(', ')})"

    # The guide for geometry that stands on a plane from height lo to lo + h, or nil when the curve needs none.
    def guide_for(geometry, plane, curve, lo, h, size, divide)
      return if curve.points.size < 3

      at = FrameTools.points_of([geometry].flatten.compact).map { |p| plane.local(p) }
      ts = at.map { |p| (p.z - lo) / size }.uniq.sort
      if divide.positive? && ts.each_cons(2).any? { |a, b| (b - a) * size > h / divide * 1.5 } # those will be divided
        ts = (ts + Array.new(divide + 1) { |k| k * h / divide / size }).sort
      end
      ts = ts.map { |t| t % 1.0 }.sort if curve.closed
      guide(curve, at.map { |p| [p.x, p.y] }, ts)
    end

    # One piece of geometry along a guide. pieces: as for Bending.deform.
    def along(shape, plane, guide, pieces, lo, h, size)
      parts = shape.is_a?(Instance) ? FrameTools.bake(shape) : [shape]
      if pieces
        turns = guide.closed ? (h / size).ceil : 1
        cuts = (0...turns).flat_map { |k| guide.cuts.map { |t| lo + ((t + k) * size) } }
        parts = parts.map { |g| split(Bending.sliced(g, plane, *pieces), plane, cuts) }
      end
      known = {}
      out = parts.map do |g|
        FrameTools.deform(g) do |p|
          l = plane.local(p)
          t = (l.z - lo) / size
          s = known[t.round(9)] ||= guide.section(t)
          s.point(l.x, l.y, guide.closed ? 0 : (t - t.clamp(0.0, 1.0)) * size)
        end
      end
      out.size == 1 ? out[0] : out
    end

    # Gives geometry points of its own at these heights above the plane, so that it can bend sharply there.
    def split(shape, plane, heights)
      case shape
      when Curve
        return shape if shape.smooth

        pts = shape.points.each_with_index.flat_map do |p, i|
          q = shape.points[(i + 1) % shape.points.size]
          next [p] if i == shape.points.size - 1 && !shape.closed

          a = plane.local(p).z
          b = plane.local(q).z
          at = heights.filter_map { |h| (h - a) / (b - a) if (h - a) * (h - b) < 0 }.sort
          [p, *at.map { |f| p.lerp(q, f) }]
        end
        shape.with(points: Curve.distinct(pts, shape.closed, SHORT))
      when Mesh
        at = shape.verts.map { |p| l = plane.local(p); [l.z, l.x, l.y] }
        faces, holes = cut(at, shape.faces, shape.holes, heights.sort)
        return shape if faces.size == shape.faces.size

        Mesh.new(at.map { |z, x, y| plane.point(x, y, z) }, faces, holes: holes, soften: [shape.soften, 20].max, color: shape.color)
      else shape
      end
    end

    NEAR = 0.01 # mm: a corner this close to a cut counts as on it

    # Cuts faces at every height. verts: [[height, x, y], ...], gets the new points. Returns [faces, holes].
    def cut(verts, faces, holes, heights)
      tool = SurfaceMap::Slicer
      shared = {}
      out = []
      kept = {}
      faces.each_with_index do |f, i|
        lo, hi = f.map { |v| verts[v][0] }.minmax
        k = heights.bsearch_index { |h| h > lo + NEAR }
        if k.nil? || heights[k] >= hi - NEAR
          kept[out.size] = holes[i] if holes[i]
          next out << f
        end
        (!holes[i] && tool.convex?(f, verts) ? [f] : tool.triangles(f, holes[i], verts)).each do |rest|
          heights[k..].each do |h|
            break if h >= hi - NEAR

            low, rest = tool.split(verts, rest, 0, h, NEAR, shared, {})
            out << low if low
          end
          out << rest
        end
      end
      [out, kept]
    end
  end
end
