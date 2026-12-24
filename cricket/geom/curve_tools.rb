# frozen_string_literal: true

require_relative 'curve'
require_relative 'cutting'
require_relative 'measuring'
require_relative 'solid_cut'

module Cricket
  # Taking curves apart. Places on a curve are in mm along its straight pieces. On a smooth curve they are then
  # moved to where the bend itself meets the other shape, not the straight piece that stands for it.
  module CurveParts
    TOUCH = 0.01 # mm; curves that pass each other closer than this meet
    SKIN = 1e-3 # mm; nearer to a surface or border than this is on it
    SAME = 1e-3 # mm; two places closer than this are one
    @ready = ObjectSpace::WeakMap.new

    module_function

    def check(curve)
      raise CricketError, 'The curve has no length' if curve.points.size < 2 || curve.length < SAME

      curve
    end

    # Places in order, without repeats and without the ends of an open curve.
    def tidy(curve, places)
      l = curve.length
      list = places.map { |s| curve.closed ? s % l : s }.sort
      list = list.reject { |s| s < SAME || s > l - SAME } unless curve.closed
      out = []
      list.each { |s| out << s if out.empty? || s - out[-1] > SAME }
      out.pop if curve.closed && out.size > 1 && out[0] + l - out[-1] <= SAME
      out
    end

    # The points of the curve from a to b. On a closed curve b may lie past the seam.
    def slice(curve, a, b)
      l = curve.length
      return [curve.at(a / l)] if b - a < 1e-9

      all = curve.lengths
      n = curve.points.size
      inner = (curve.closed ? [0, l] : [0]).flat_map do |turn|
        i = all.bsearch_index { |s| s + turn > a + 1e-6 } || all.size
        list = []
        while i < n && all[i] + turn < b - 1e-6
          list << curve.points[i]
          i += 1
        end
        list
      end
      Curve.distinct([curve.at(a / l), *inner, curve.at(b > l + 1e-9 ? (b - l) / l : b / l)])
    end

    # Pieces between places that `tidy` gave.
    def pieces(curve, places)
      return [curve] if places.empty?

      l = curve.length
      stops = curve.closed ? places + [places[0] + l] : [0.0, *places, l]
      stops.each_cons(2).map { |a, b| Curve.new(slice(curve, a, b), smooth: curve.smooth) }
    end

    def split(curve, shares, points, cutters, plane)
      l = check(curve).length
      unless curve.closed || shares.all? { |t| t.between?(-1e-9, 1 + 1e-9) }
        raise CricketError, 'Positions along an open curve go from 0 at the start to 1 at the end'
      end

      crossed = cutters.map { |c| check(c); meets(curve, c, plane) }
      places = tidy(curve, shares.map { |t| t * l } + points.map { |p| nearest(curve, p) } + crossed.flatten)
      [pieces(curve, places), places, crossed.count(&:empty?)]
    end

    # The place nearest to a point.
    def nearest(curve, point)
      l = curve.length
      s = curve.closest(point)[0] * l
      return s unless curve.smooth

      reach = curve.lengths.each_cons(2).map { |a, b| b - a }.max
      low, high = [s - reach, s + reach]
      low, high = [[low, 0.0].max, [high, l].min] unless curve.closed
      ahead = ->(x) { (point - curve.at(x / l)).dot(curve.tangent(x / l)) }
      return s unless ahead.(low).positive? && ahead.(high).negative?

      60.times { m = (low + high) / 2; ahead.(m).positive? ? low = m : high = m }
      curve.at(low / l).distance(point) <= curve.at(s / l).distance(point) + 1e-9 ? low % l : s
    end

    Side = Struct.new(:i, :p, :q, :sag, :lo, :hi, :from)

    # Where b meets a: places along a, in order, some perhaps twice. frame: seen square to that plane, otherwise only where they really touch.
    def meets(a, b, frame = nil)
      items = sides(a, frame).map { |s| [s, true] } + sides(b, frame).map { |s| [s, false] }
      items.sort_by! { |s, _| s.lo.x }
      active = []
      out = []
      items.each do |s, first|
        active.reject! { |o, _| o.hi.x < s.lo.x }
        active.each do |o, other|
          next if other == first || o.lo.y > s.hi.y || o.hi.y < s.lo.y || o.lo.z > s.hi.z || o.hi.z < s.lo.z

          hit = first ? meet(a, s, b, o, frame) : meet(a, o, b, s, frame)
          out << hit if hit
        end
        active << [s, first]
      end
      # Near a corner of b its next side may come within reach as well. Then only the real meeting counts.
      out.sort.chunk_while { |p, q| q[0] - p[0] < TOUCH * 5 }.flat_map do |group|
        real = group.select { |_, gap| gap < 1e-6 }
        (real.empty? ? [group.min_by(&:last)] : real).map(&:first)
      end
    end

    def sides(curve, frame)
      n = curve.points.size
      pts = frame ? curve.points.map { |p| flat(p, frame) } : curve.points
      all = curve.lengths
      Array.new(curve.segment_count) do |i|
        p = pts[i]
        q = pts[(i + 1) % n]
        next if p.near?(q, 1e-7)

        # How far the bend stands off its straight piece.
        sag = curve.smooth ? curve.at((all[i] + all[i + 1]) / 2 / curve.length).distance(curve.points[i].lerp(curve.points[(i + 1) % n], 0.5)) * 1.2 : 0.0
        lo, hi = Mesh.bounds_of([p, q])
        room = V3.new(sag + TOUCH, sag + TOUCH, sag + TOUCH)
        Side.new(i, p, q, sag, lo - room, hi + room, all[i])
      end.compact
    end

    def flat(p, frame)
      l = frame.local(p)
      V3.new(l.x, l.y, 0)
    end

    def meet(a, s, b, o, frame)
      u = s.q - s.p
      v = o.q - o.p
      return if u.cross(v).length2 < 1e-12 * u.length2 * v.length2 # side by side

      x, y = Measuring.between(s.p, s.q, o.p, o.q)
      gap = x.distance(y)
      return if gap > TOUCH + s.sag + o.sag

      at = s.from + ((a.lengths[s.i + 1] - s.from) * x.distance(s.p) / u.length)
      if a.smooth || b.smooth
        on = o.from + ((b.lengths[o.i + 1] - o.from) * y.distance(o.p) / v.length)
        fine = settle(a, s, at, b, o, on, frame)
        return fine if fine
      end
      [at, gap] if gap <= TOUCH
    end

    # Newton steps to where two bends meet: [place, gap], or nil when that leads nowhere.
    def settle(a, s, at, b, o, on, frame)
      one = walker(a, s, frame)
      two = walker(b, o, frame)
      x = at
      y = on
      reach = (a.lengths[s.i + 1] - s.from) * 1.5
      far = (b.lengths[o.i + 1] - o.from) * 1.5
      50.times do
        p, u = one.(x)
        q, v = two.(y)
        d = q - p
        uu = u.dot(u)
        vv = v.dot(v)
        uv = u.dot(v)
        det = (uu * vv) - (uv * uv)
        return if det < 1e-14

        dx = ((vv * u.dot(d)) - (uv * v.dot(d))) / det
        dy = ((uv * u.dot(d)) - (uu * v.dot(d))) / det
        x = (x + dx).clamp(at - reach, at + reach)
        y = (y + dy).clamp(on - far, on + far)
        break if dx.abs + dy.abs < 1e-10
      end
      x, y = [[a, x], [b, y]].map { |c, k| c.closed ? k % c.length : k.clamp(0.0, c.length) }
      p, q = [[a, x], [b, y]].map { |c, k| r = c.at(k / c.length); frame ? flat(r, frame) : r }
      [x, p.distance(q)] if p.distance(q) <= TOUCH
    end

    # Place => [point, direction]. A straight piece goes on past its ends.
    def walker(curve, side, frame)
      l = curve.length
      unless curve.smooth
        way = (side.q - side.p) / (curve.lengths[side.i + 1] - side.from)
        return ->(s) { [side.p + (way * (s - side.from)), way] }
      end
      lambda do |s|
        t = curve.closed ? s / l : (s / l).clamp(0.0, 1.0)
        p = curve.at(t)
        d = curve.tangent(t)
        frame ? [flat(p, frame), V3.new(d.dot(frame.x), d.dot(frame.y), 0)] : [p, d]
      end
    end

    # A closed solid that curves are cut with.
    class Solid
      def initialize(shape)
        m = SolidCut.ready(shape, 'What you cut with')
        # Bent faces with four corners are only exact as triangles.
        @skin = SolidCut::Skin.new(Mesh.new(m.verts, m.triangles))
      end

      # Every place where the curve may go in or out. Some too many do no harm.
      def places(curve)
        n = curve.points.size
        all = curve.lengths
        Array.new(curve.segment_count) do |i|
          a = curve.points[i]
          b = curve.points[(i + 1) % n]
          l = all[i + 1] - all[i]
          next [] if l < 1e-9

          room = V3.new(SKIN, SKIN, SKIN)
          lo, hi = Mesh.bounds_of([a, b])
          @skin.near(lo - room, hi + room).flat_map { |t| on_triangle(a, b, l, t).map { |s| [all[i] + s, l, t] } }
        end.flatten(1)
      end

      def on_triangle(a, b, l, t)
        da = t.n.dot(a) - t.d
        db = t.n.dot(b) - t.d
        return [] if [da, db].min > SKIN || [da, db].max < -SKIN

        out = []
        if (da - db).abs > 1e-9 * l
          k = (da / (da - db)).clamp(0.0, 1.0)
          out << (k * l) if SolidCut.within?(a.lerp(b, k), t, SKIN)
        end
        if (da - db).abs < 0.02 * l # nearly along the triangle: it may leave over a side
          [[t.a, t.b], [t.b, t.c], [t.c, t.a]].each do |p, q|
            x, y = Measuring.between(a, b, p, q)
            out << x.distance(a) if x.distance(y) <= SKIN
          end
        end
        out
      end

      # On a smooth curve: from the straight piece to the bend itself.
      def refine(curve, place, span, tri)
        l = curve.length
        s = place
        30.times do
          t = curve.closed ? s / l : (s / l).clamp(0.0, 1.0)
          down = curve.tangent(t).dot(tri.n)
          return place if down.abs < 1e-4

          step = (tri.d - tri.n.dot(curve.at(t))) / down
          s += step
          return place if (s - place).abs > span
          break if step.abs < 1e-10
        end
        curve.closed ? s : s.clamp(0.0, l)
      end

      def holds?(p)
        room = V3.new(SKIN, SKIN, SKIN)
        @skin.near(p - room, p + room).any? { |t| (t.n.dot(p) - t.d).abs <= SKIN && SolidCut.within?(p, t, SKIN) } || @skin.inside?(p)
      end
    end

    # A flat closed outline, seen square to it.
    class Outline
      def initialize(curve)
        raise CricketError, 'The outlines to cut with must be closed. Close curve can do that' unless curve.closed && curve.points.size > 2
        raise CricketError, 'The outlines to cut with must be flat. Use Flatten curve first' unless curve.planar?([curve.length * 1e-6, TOUCH].max)

        @curve = curve
        raise CricketError, 'An outline to cut with has no area' if curve.area.abs < 1e-9 * curve.length * curve.length

        @border = Curve.new(curve.points.map { |p| CurveParts.flat(p, curve.plane) }, closed: true)
      end

      def places(curve) = CurveParts.meets(curve, @curve, @curve.plane).map { |s| [s] }

      def refine(_, place) = place

      def holds?(p)
        q = CurveParts.flat(p, @curve.plane)
        Intersect.inside?(@curve.flat, q.x, q.y) || @border.closest(q)[2] <= SKIN
      end
    end

    def cutters(shapes)
      raise CricketError, 'Connect a solid or a closed outline to cut with' if shapes.empty?

      # Many curves are cut with the same shapes, one after the other.
      shapes.flat_map do |shape|
        @ready[shape] ||= (shape.is_a?(Instance) ? FrameTools.bake(shape) : [shape]).map do |g|
          raise CricketError, 'A point cannot cut a curve. Use Split curve' if g.is_a?(V3)

          g.is_a?(Curve) ? Outline.new(g) : Solid.new(Coerce.convert(g, :mesh))
        end
      end
    end

    # [pieces inside, pieces outside, places where it goes in or out]
    def cut(curve, cutters)
      l = check(curve).length
      found = cutters.flat_map { |c| c.places(curve).map { |p| [p[0], c, p] } }.sort_by(&:first)
      found = found.reject { |s, *| s < 1e-6 || s > l - 1e-6 } unless curve.closed
      marks = found.each_with_object([]) { |f, out| out << f if out.empty? || f[0] - out[-1][0] > 1e-6 }
      inside = ->(s) { p = middle(curve, s); cutters.any? { |c| c.holds?(p) } }
      stops = marks.map(&:first)
      stops = curve.closed ? stops + (stops.empty? ? [] : [stops[0] + l]) : [0.0, *stops, l]
      # Too short to tell: goes along with what comes before.
      spans = stops.each_cons(2).map { |a, b| b - a < SKIN * 2 ? nil : inside.((a + b) / 2) }
      return whole(curve, spans.compact.empty? ? inside.(l / 2) : spans.compact[0]) if spans.compact.uniq.size < 2

      first = spans.index { |s| !s.nil? }
      spans = spans.rotate(first) if curve.closed
      marks = marks.rotate(first) if curve.closed
      state = curve.closed ? spans.compact[-1] : spans[first]
      changes = []
      spans.each_with_index do |now, i|
        next if now.nil? || now == state

        changes << [*(curve.closed ? marks[i] : marks[i - 1]), now]
        state = now
      end
      sides = changes.map { |place, cutter, how, now| [curve.smooth ? cutter.refine(curve, place, *how.drop(1)) : place, now] }
      sides = changes.map { |place, *, now| [place, now] } if tidy(curve, sides.map(&:first)).size != sides.size
      sides = sides.map { |place, now| [curve.closed ? place % l : place, now] }.sort_by(&:first)
      places = sides.map(&:first)
      after = sides.map(&:last)
      after.unshift(spans[first]) unless curve.closed
      one, two = pieces(curve, places).partition.with_index { |_, i| after[i] }
      [one, two, places]
    end

    def whole(curve, inside) = inside ? [[curve], [], []] : [[], [curve], []]

    # A place on the straight pieces.
    def middle(curve, s)
      s %= curve.length
      all = curve.lengths
      i = [(all.bsearch_index { |x| x > s } || all.size) - 1, curve.segment_count - 1].min
      d = all[i + 1] - all[i]
      curve.points[i].lerp(curve.points[(i + 1) % curve.points.size], d.zero? ? 0.0 : (s - all[i]) / d)
    end
  end

  # Corners and the start of a curve.
  module CurveCorners
    module_function

    # How far the curve turns at each point, in degrees. 0 at loose ends.
    def turns(curve)
      pts = curve.points
      n = pts.size
      Array.new(n) do |i|
        next 0.0 if !curve.closed && (i.zero? || i == n - 1)

        a = pts[i] - pts[i - 1]
        b = pts[(i + 1) % n] - pts[i]
        Math.atan2(a.cross(b).length, a.dot(b)) * 180 / Math::PI
      end
    end

    # [curve, the new short sides]
    def chamfer(curve, distance, angle)
      c = curve.clean
      return [curve, []] if distance < CurveParts::SAME || c.points.size < 3 || (curve.smooth && Touching.circle(curve))

      l = c.length
      at = turns(c).each_with_index.filter_map { |turn, i| c.lengths[i] if turn > [angle, 0.01].max && turn < 179.5 }
      return [curve, []] if at.empty?

      # Two corners share the side between them. With fewer than three all round, something must stay in between.
      share = c.closed && at.size < 3 ? 1 / 3.0 : 0.5
      cuts = at.each_with_index.map do |s, k|
        before = c.closed || k.positive? ? ((s - at[k - 1]) % l).then { |d| d.zero? ? l : d } * share : s
        after = c.closed || k < at.size - 1 ? ((at[(k + 1) % at.size] - s) % l).then { |d| d.zero? ? l : d } * share : l - s
        [distance, before, after].min
      end
      ends = at.zip(cuts).map { |s, d| [s - d, s + d] }
      gaps = ends.each_cons(2).map { |p, q| [p[1], q[0]] }
      gaps = c.closed ? gaps + [[ends[-1][1], ends[0][0] + l]] : [[0.0, ends[0][0]], *gaps, [ends[-1][1], l]]
      # A place just before the seam or past it is moved one turn.
      runs = gaps.map { |a, b| k = c.closed ? (a / l).floor * l : 0.0; CurveParts.slice(c, a - k, [b - k, a - k].max) }
      pts = runs.flatten
      if c.closed && (k = pts.index { |p| p.equal?(c.points[0]) })
        pts = pts.rotate(k)
      end
      place = ->(s) { c.at(c.closed ? (s % l) / l : s / l) }
      [Curve.new(Curve.distinct(pts, c.closed, 1e-5), closed: c.closed), ends.map { |a, b| Curve.new([place.(a), place.(b)]) }]
    end

    SHARP = 20.0

    def corners(curve) = Touching.circle(curve) ? [] : turns(curve).each_with_index.filter_map { |turn, i| i if turn > SHARP }

    # The same closed curve, starting at a place along it.
    def restart(curve, place)
      l = curve.length
      place %= l
      if (r = Touching.circle(curve))
        # A circle keeps its even pieces.
        n = curve.points.size
        x = curve.at(place / l) - r.centre
        f = Frame.new(r.centre, x, r.frame.z.cross(x))
        return Curve.new(Array.new(n) { |i| a = 2 * Math::PI * i / n; f.point(r.radius * Math.cos(a), r.radius * Math.sin(a)) }, closed: true, smooth: curve.smooth)
      end
      pts = curve.points
      k = pts.each_index.min_by { |i| d = (curve.lengths[i] - place).abs; [d, l - d].min }
      return curve.with(points: pts.rotate(k)) if (d = (curve.lengths[k] - place).abs) < CurveParts::SAME || l - d < CurveParts::SAME

      i = curve.lengths.bsearch_index { |s| s > place }
      rest = pts.rotate(i)
      # The old start is not needed any more when it lies halfway a straight side.
      rest.delete_at((pts.size - i) % pts.size) if !curve.smooth && turns(curve)[0] < 1e-6
      curve.with(points: [curve.at(place / l), *rest])
    end

    # The place on `curve` that matches the start of `before`: the same way out from the middle.
    def alike(curve, before)
      way = before.points[0] - before.centre
      axis = before.normal.cross(curve.normal)
      way = way.rotate(axis, FrameTools.signed_angle(before.normal, curve.normal, axis.normalize)) if axis.length > 1e-9
      goal = curve.centre + (way * (curve.length / before.length))
      list = corners(before).include?(0) ? corners(curve) : []
      return CurveParts.nearest(curve, goal) if list.empty?

      curve.lengths[list.min_by { |i| curve.points[i].distance(goal) }]
    end
  end

  # Lines and arcs that touch circles. All sums are done with the true circles behind the short straight pieces.
  module Touching
    Round = Struct.new(:centre, :radius, :frame)
    Straight = Struct.new(:from, :to) # in the plane, [x, y]
    Disc = Struct.new(:at, :r)

    module_function

    # The circle a curve stands for (also when it is only an arc of it), or nil.
    def circle(curve)
      n = curve.points.size
      return if n < (curve.smooth ? 3 : 4) # any three points lie on a circle

      lo, hi = curve.bounds
      size = lo.distance(hi)
      tolerance = [[size * 1e-4, 0.02].min, size * 1e-9].max
      return if size < 1e-6 || !curve.planar?(tolerance)

      most = curve.smooth ? 3.1 : 25 * Math::PI / 180
      pts = curve.flat
      found = curve.closed ? Cutting.fit(pts + [pts[0]], 0, n, tolerance, most, whole: true) : Cutting.fit(pts, 0, n - 1, tolerance, most)
      return unless found

      f = curve.plane.at(curve.plane.point(found[0], found[1]))
      Round.new(f.origin, found[2], f)
    end

    def circle!(curve, name)
      circle(curve) or raise CricketError, "#{name} is not a circle. Connect a Circle or an Arc"
    end

    # The plane two things lie in, with its normal up where it can.
    def looking_up(frame)
      z = frame.z
      down = z.z < -1e-9 || (z.z.abs <= 1e-9 && (z.y > 1e-9 || (z.y.abs <= 1e-9 && z.x.negative?)))
      Frame.from_normal(frame.origin, down ? -z : z)
    end

    def same_plane!(frame, points, size)
      off = points.map { |p| frame.local(p).z.abs }.max
      return if off <= [0.01, size * 1e-6].max

      raise CricketError, 'The two must lie in the same plane. Use Flatten curve to bring them together'
    end

    def pair(a, b) = Math.hypot(b[0] - a[0], b[1] - a[1])
    def flat(frame, p) = (l = frame.local(p)) && [l.x, l.y]

    # [lines from the point, or none, reason]. The left one first, seen from the point.
    def from_point(point, round)
      f = looking_up(round.frame)
      l = f.local(point)
      d = Math.hypot(l.x, l.y)
      r = round.radius
      return [[], 'The point lies inside the circle, so no line from it can touch the circle'] if d < r * (1 - 1e-9)
      return [[], 'The point lies on the circle itself, so there is no line to draw'] if d < r * (1 + 1e-9)

      out = Math.atan2(l.y, l.x)
      half = Math.acos(r / d)
      [[-1, 1].map { |s| a = out + (s * half); Curve.new([point, f.point(r * Math.cos(a), r * Math.sin(a))]) }, nil]
    end

    # [outer lines, inner lines, reasons]. Each from circle a to circle b, the left one first.
    def between(a, b)
      f = looking_up(a.frame)
      same_plane!(f, [b.centre, b.centre + (b.frame.x * b.radius), b.centre + (b.frame.y * b.radius)], a.radius + b.radius)
      l = f.local(b.centre)
      d = Math.hypot(l.x, l.y)
      to = Math.atan2(l.y, l.x)
      close = 1e-9 * (a.radius + b.radius)
      why = []
      outer, inner = [1, -1].map do |side|
        reach = a.radius - (side * b.radius)
        if d <= reach.abs + close
          why << if side == 1
                   d < close && reach.abs <= close ? 'The two circles are the same' : 'One circle lies inside the other, so no line touches both'
                 elsif d >= (a.radius - b.radius).abs - close
                   'The circles overlap or touch, so there are no inner lines'
                 end
          next []
        end
        half = Math.acos((reach / d).clamp(-1.0, 1.0))
        [1, -1].map do |s|
          n = to + (s * half)
          c = Math.cos(n)
          e = Math.sin(n)
          Curve.new([f.point(a.radius * c, a.radius * e), f.point(l.x + (side * b.radius * c), l.y + (side * b.radius * e))])
        end
      end
      [outer, inner, why.compact]
    end

    # Arcs of radius `radius` from a to b, each a circle or a straight line.
    # => { bridging:, hugging:, mixed: }, each a list of [arc, centre], and why there are none.
    def arcs(a, b, radius, segments = nil)
      raise CricketError, 'The radius must be more than 0' unless radius.positive?

      f, (one, two) = together(a, b)
      # 1: the arc curves away from the circle and meets it from outside. -1: it goes round it.
      kinds = { bridging: [[1, 1]], hugging: [[-1, -1]], mixed: [[-1, 1], [1, -1]] }
      kinds = { bridging: [[1, 1]], hugging: [[-1, -1]], mixed: [] } if one.is_a?(Straight) != two.is_a?(Straight)
      kinds = { bridging: [[1, 1]], hugging: [], mixed: [] } if one.is_a?(Straight) && two.is_a?(Straight)
      beyond = false
      made = kinds.transform_values do |list|
        list.flat_map do |k1, k2|
          middles(one, k1, two, k2, radius).filter_map do |o, side|
            p = touch(one, o)
            q = touch(two, o)
            beyond ||= p.nil? || q.nil?
            c = arc(f, o, p, q, radius, side, segments) if p && q
            c && [c, f.point(*o)]
          end
        end
      end
      made[:hugging].reverse! # its middle lies on the other side, and the left arc comes first
      [made, made.values.all?(&:empty?) ? reason(one, two, radius, beyond) : nil]
    end

    def together(a, b)
      rounds = [a, b].map { |c| straight?(c) ? nil : circle(c) }
      [a, b].zip(rounds, %w[A B]) { |c, r, name| raise CricketError, "#{name} is not a circle, an arc or a straight line" unless r || straight?(c) }
      if (r = rounds.compact[0])
        f = looking_up(r.frame)
        size = r.radius
      else
        u, v = [a, b].map { |c| (c.points[-1] - c.points[0]).normalize }
        n = u.cross(v)
        raise CricketError, 'The two lines run side by side, so no arc of this kind fits' if n.length < 1e-9

        f = looking_up(Frame.from_normal(a.points[0], n.normalize))
        size = a.length + b.length
      end
      things = [a, b].zip(rounds).map do |c, q|
        ends = q ? [q.centre, q.centre + (q.frame.x * q.radius), q.centre + (q.frame.y * q.radius)] : [c.points[0], c.points[-1]]
        same_plane!(f, ends, size)
        q ? Disc.new(flat(f, q.centre), q.radius) : Straight.new(flat(f, ends[0]), flat(f, ends[1]))
      end
      [f, things]
    end

    def straight?(curve)
      return false if curve.closed || curve.length < 1e-6

      a = curve.points[0]
      b = curve.points[-1]
      # Not just a flat arc: every point must lie on the line.
      a.distance(b) > curve.length * (1 - 1e-9) && curve.points.all? { |p| (p - a).cross(b - a).length <= 1e-6 * a.distance(b) }
    end

    # Where the middle of the arc can be: [[x, y], side], side 1 when it lies left of the way from one to two.
    def middles(one, k1, two, k2, radius)
      paths = [[one, k1], [two, k2]].map { |t, k| t.is_a?(Disc) ? round_path(t, k, radius) : side_paths(t, radius) }
      paths[0].product(paths[1]).flat_map { |p, q| crossings(p, q) }
    end

    def round_path(disc, kind, radius)
      r = radius + (kind * disc.r)
      r > 1e-9 * radius ? [Disc.new(disc.at, r)] : []
    end

    def side_paths(line, radius)
      l = pair(line.from, line.to)
      x = (line.to[1] - line.from[1]) * radius / l
      y = (line.from[0] - line.to[0]) * radius / l
      [1, -1].map { |s| Straight.new([line.from[0] + (s * x), line.from[1] + (s * y)], [line.to[0] + (s * x), line.to[1] + (s * y)]) }
    end

    def crossings(p, q)
      case [p, q]
      in [Disc, Disc]
        dx = q.at[0] - p.at[0]
        dy = q.at[1] - p.at[1]
        d = Math.hypot(dx, dy)
        return [] if d < 1e-9

        x = ((d * d) + ((p.r - q.r) * (p.r + q.r))) / (2 * d)
        h2 = (p.r - x) * (p.r + x)
        return [] if h2 < -1e-9 * p.r * p.r

        h = Math.sqrt([h2, 0.0].max)
        [1, -1].map { |s| [[p.at[0] + (((dx * x) - (s * dy * h)) / d), p.at[1] + (((dy * x) + (s * dx * h)) / d)], s] }
      in [Straight, Straight]
        ux = p.to[0] - p.from[0]
        uy = p.to[1] - p.from[1]
        vx = q.to[0] - q.from[0]
        vy = q.to[1] - q.from[1]
        t = (((q.from[0] - p.from[0]) * vy) - ((q.from[1] - p.from[1]) * vx)) / ((ux * vy) - (uy * vx))
        [[[p.from[0] + (ux * t), p.from[1] + (uy * t)], 1]]
      in [Disc, Straight] then crossings(q, p)
      in [Straight, Disc]
        l = pair(p.from, p.to)
        ux = (p.to[0] - p.from[0]) / l
        uy = (p.to[1] - p.from[1]) / l
        t = ((q.at[0] - p.from[0]) * ux) + ((q.at[1] - p.from[1]) * uy)
        foot = [p.from[0] + (ux * t), p.from[1] + (uy * t)]
        off = pair(foot, q.at)
        h2 = (q.r - off) * (q.r + off)
        return [] if h2 < -1e-9 * q.r * q.r

        h = Math.sqrt([h2, 0.0].max)
        [1, -1].map { |s| [[foot[0] + (s * ux * h), foot[1] + (s * uy * h)], s] }
      end
    end

    # The way from the middle of the arc to where it touches, or nil past the end of a line.
    def touch(thing, o)
      if thing.is_a?(Disc)
        d = pair(o, thing.at)
        return nil if d < 1e-9 * thing.r

        return [(thing.at[0] - o[0]) / d, (thing.at[1] - o[1]) / d]
      end
      l = pair(thing.from, thing.to)
      ux = (thing.to[0] - thing.from[0]) / l
      uy = (thing.to[1] - thing.from[1]) / l
      t = ((o[0] - thing.from[0]) * ux) + ((o[1] - thing.from[1]) * uy)
      return nil unless t.between?(-0.001, l + 0.001)

      x = thing.from[0] + (ux * t) - o[0]
      y = thing.from[1] + (uy * t) - o[1]
      d = Math.hypot(x, y)
      [x / d, y / d]
    end

    # The short way round from p to q, in enough pieces to be known again as an arc.
    def arc(frame, o, p, q, radius, side, segments)
      turn = Math.atan2((p[0] * q[1]) - (p[1] * q[0]), (p[0] * q[0]) + (p[1] * q[1]))
      turn = side * turn.abs if turn.abs > Math::PI - 1e-6 # half a circle: one on each side
      return if turn.abs * radius < 1e-6

      n = segments || Finer.count([(turn.abs * 180 / Math::PI / 7.5).ceil, 8].max)
      from = Math.atan2(p[1], p[0])
      Curve.new(Array.new(n + 1) { |i| a = from + (turn * i / n); frame.point(o[0] + (radius * Math.cos(a)), o[1] + (radius * Math.sin(a))) }, smooth: n > 1)
    end

    def reason(one, two, radius, beyond)
      return 'The arcs would touch past the ends of the line. Make the line longer or the radius smaller' if beyond
      return 'No arc of this radius touches both. Try a larger radius' unless one.is_a?(Disc) && two.is_a?(Disc)

      d = pair(one.at, two.at)
      return 'One circle lies inside the other, so no arc of these kinds touches both' if d <= (one.r - two.r).abs * (1 + 1e-9)

      need = (d - one.r - two.r) / 2
      need > radius ? "The circles are too far apart for this radius. Use at least #{need.ceil(1)} mm" : 'No arc of this radius touches both circles'
    end
  end
end
