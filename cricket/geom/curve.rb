# frozen_string_literal: true

require_relative 'frame_tools'
require_relative 'intersect'
require_relative 'random'

module Cricket
  # Measuring, dividing, offsetting and joining curves. Positions along a curve (t) run from
  # 0 to 1 by length. On a smooth curve, places between the stored points follow the bend
  # instead of cutting the corner, so dividing a coarse circle still gives points on the circle.
  class Curve
    CORNER = 0.45 # cosine: a turn sharper than about 63 degrees is a real corner even on a smooth curve

    # ---- making --------------------------------------------------------

    def self.circle(frame = Frame.new, radius = 100.0, segments = 48)
      ellipse(frame, radius, radius, segments)
    end

    def self.ellipse(frame, rx, ry, segments = 48)
      raise CricketError, 'The radius must be more than 0' unless rx.positive? && ry.positive?

      n = [segments.round, 3].max
      new(Array.new(n) { |i| a = 2 * Math::PI * i / n; frame.point(rx * Math.cos(a), ry * Math.sin(a)) }, closed: true, smooth: true)
    end

    # Arc on a plane, angles in degrees from the plane's x axis. segments: nil picks a sensible number.
    def self.arc(frame, radius, from, to, segments = nil)
      raise CricketError, 'The radius must be more than 0' unless radius.positive?

      sweep = to - from
      return circle(frame.spin(from), radius, segments || 48) if sweep.abs >= 360 - 1e-9 && sweep.positive?

      n = [(segments || (sweep.abs / Finer.turn(7.5)).ceil).round, 1].max
      new(Array.new(n + 1) { |i| a = (from + (sweep * i / n.to_f)) * Math::PI / 180; frame.point(radius * Math.cos(a), radius * Math.sin(a)) }, smooth: n > 1)
    end

    # Smooth curve that passes through every point (cubic spline, centripetal spacing).
    # samples = points per gap; nil chooses enough to look smooth.
    def self.interpolate(points, closed: false, samples: nil)
      pts = distinct(points, closed)
      closed = false if pts.size < 3
      return new(pts, closed: closed, smooth: false) if pts.size < 3

      n = pts.size
      gaps = closed ? n : n - 1
      h = Array.new(gaps) { |i| Math.sqrt(pts[i].distance(pts[(i + 1) % n])) }
      m = closed ? periodic_moments(pts, h) : natural_moments(pts, h)
      count = samples ? [samples.round, 1].max : smooth_samples(pts, h, m)
      out = []
      gaps.times do |i|
        a = pts[i]
        b = pts[(i + 1) % n]
        ma = m[i]
        mb = m[(i + 1) % n]
        k = h[i] * h[i] / 6
        out << a
        (1...count).each do |j|
          v = j / count.to_f
          u = 1 - v
          cu = ((u * u * u) - u) * k
          cv = ((v * v * v) - v) * k
          out << V3.new((a.x * u) + (b.x * v) + (ma.x * cu) + (mb.x * cv), (a.y * u) + (b.y * v) + (ma.y * cu) + (mb.y * cv),
                        (a.z * u) + (b.z * v) + (ma.z * cu) + (mb.z * cv))
        end
      end
      out << pts.last unless closed
      new(out, closed: closed, smooth: true)
    end

    # Smooth curve pulled towards its control points (uniform B-spline). An open one starts and
    # ends on the first and last point.
    def self.control(points, degree: 3, closed: false, samples: 8)
      pts = distinct(points, closed)
      closed = false if pts.size < 3
      return new(pts, closed: closed) if pts.size < 3 || degree < 2

      n = pts.size
      d = closed ? degree : [degree, n - 1].min
      if closed
        ctrl = Array.new(n + d) { |i| pts[(i - (d / 2)) % n] }
        knots = Array.new(ctrl.size + d + 1) { |i| (i - d).to_f }
        spans = n
      else
        ctrl = pts
        spans = n - d
        knots = Array.new(d, 0.0) + (0..spans).map(&:to_f) + Array.new(d, spans.to_f)
      end
      count = [samples.round, 1].max
      out = Array.new(spans * count) { |i| de_boor(ctrl, knots, d, i / count, i / count.to_f) }
      out << pts.last unless closed
      new(out, closed: closed, smooth: true)
    end

    # Joins curves whose ends meet, turning them round where needed. Always gives a list:
    # one curve for each connected run. A run whose ends meet comes out closed.
    def self.join(curves, tolerance = 0.01)
      done, open = curves.partition { |c| c.closed || c.points.size < 2 }
      done = done.select(&:closed)
      ends = Hash.new { |h, k| h[k] = [] }
      key = ->(p) { [(p.x / (tolerance * 4)).floor, (p.y / (tolerance * 4)).floor, (p.z / (tolerance * 4)).floor] }
      open.each_with_index { |c, i| [c.points.first, c.points.last].each { |p| ends[key.(p)] << i } }
      used = Array.new(open.size, false)
      find = lambda do |p|
        kx, ky, kz = key.(p)
        (-1..1).each do |a|
          (-1..1).each do |b|
            (-1..1).each do |c|
              list = ends.fetch([kx + a, ky + b, kz + c], nil) or next
              i = list.find { |j| !used[j] && (open[j].points.first.near?(p, tolerance) || open[j].points.last.near?(p, tolerance)) }
              return i if i
            end
          end
        end
        nil
      end
      open.each_with_index do |c, i|
        next if used[i]

        used[i] = true
        pts = c.points.dup
        smooth = c.smooth
        2.times do
          while !pts.first.near?(pts.last, tolerance) && (j = Curve.lookup(find, pts.last))
            used[j] = true
            add = open[j].points
            add = add.reverse unless add.first.near?(pts.last, tolerance)
            pts.concat(add.drop(1))
            smooth &&= open[j].smooth
          end
          pts.reverse!
        end
        shut = pts.size > 3 && pts.first.near?(pts.last, tolerance)
        pts.pop if shut
        done << new(pts, closed: shut, smooth: smooth)
      end
      done
    end

    def self.lookup(find, point) = find.call(point)

    # Drops points that repeat the one before (and the seam of a closed curve).
    def self.distinct(points, closed = false, tol = 1e-6)
      out = []
      points.each { |p| out << p unless out.last&.near?(p, tol) }
      out.pop while closed && out.size > 1 && out.first.near?(out.last, tol)
      out
    end

    # ---- measuring -----------------------------------------------------

    def segment_count = @closed && @points.size > 1 ? @points.size : [@points.size - 1, 0].max

    # Running length at every point, starting with 0; closed curves get one more entry for the seam.
    def lengths
      @lengths ||= begin
        sum = 0.0
        n = @points.size
        [0.0] + Array.new(segment_count) { |i| sum += @points[i].distance(@points[(i + 1) % n]) }
      end
    end

    def length = lengths.last

    def bounds = FrameTools.bounds(@points)

    def at(t)
      i, f = locate(t)
      span_point(i, f)
    end

    # Unit direction of travel. At a corner it points halfway between the two sides.
    def tangent(t)
      i, f = locate(t)
      span_tangent(i, f)
    end

    # Evenly spaced positions: count + 1 for an open curve (both ends), count for a closed one.
    def params(count)
      raise CricketError, 'The count must be at least 1' if count < 1

      Array.new(@closed ? count : count + 1) { |i| i / count.to_f }
    end

    def divide(count) = params(count).map { |t| at(t) }

    def resample(count)
      return self if @points.size < 2

      Curve.new(divide(@closed ? [count, 3].max : count), closed: @closed, smooth: @smooth)
    end

    # Planes along the curve: origin on it, z = direction of travel, and as little twist as possible.
    # y points up where it can. On a closed curve the leftover twist is spread so the ends meet.
    def frames(ts)
      return ts.map { Frame.new(@points.first) } if @points.size < 2 || length < 1e-9

      base = carried_axes
      twist = @closed ? seam_twist : 0.0
      ts.map do |t|
        i, f = locate(t)
        p = span_point(i, f)
        z = span_tangent(i, f)
        x = f < 1e-9 ? base[i] : FrameTools.carry(base[i], vertex_tangent(i), @points[i], p, z)
        x = x.rotate(z, -twist * (lengths[i] + (f * (lengths[i + 1] - lengths[i]))) / length) unless twist.zero?
        FrameTools.frame(p, z, x)
      end
    end

    # Best-fit plane. The origin is the middle of the area (closed) or of the line (open).
    def plane = @plane ||= Frame.from_normal(centre, normal)

    # Closed curves run anticlockwise about their normal. For open curves it points up (or towards +y, +x).
    def normal
      @normal ||= begin
        c = area_vector
        size = @points.empty? ? 0.0 : bounds[0].distance(bounds[1])
        if @closed && c.length > 1e-9 * size * size && c.length > 1e-12
          c.normalize
        else
          up(flattest_direction)
        end
      end
    end

    # Enclosed area, counted positive when the curve runs anticlockwise about `about`.
    def area(about = normal) = area_vector.dot(about)

    # Middle of the enclosed area for a closed curve, middle of the line for an open one.
    def centre
      @centre ||= find_centre
    end
    alias center centre

    def planar?(tol = 0.01)
      return true if @points.size < 4

      o = @points.first
      n = normal
      hs = @points.map { |p| (p - o).dot(n) }
      hs.max - hs.min <= tol * 2
    end

    # Nearest place on the curve: [t, point, distance].
    def closest(point)
      raise CricketError, 'The curve has no points' if @points.empty?
      return [0.0, @points.first, point.distance(@points.first)] if @points.size < 2 || length.zero?

      px = point.x
      py = point.y
      pz = point.z
      best = Float::INFINITY
      # The place found last time is usually close, and gives a safe first limit for skipping.
      reach = @last_found ? point.distance(@last_found) + 1e-6 : Float::INFINITY
      bi = 0
      bf = 0.0
      search_chunks.each do |cx, cy, cz, r, segs|
        lim = reach + r
        next if ((px - cx) * (px - cx)) + ((py - cy) * (py - cy)) + ((pz - cz) * (pz - cz)) > lim * lim

        segs.each do |i, ax, ay, az, dx, dy, dz, l2|
          qx = px - ax
          qy = py - ay
          qz = pz - az
          f = l2.zero? ? 0.0 : ((qx * dx) + (qy * dy) + (qz * dz)) / l2
          f = f < 0 ? 0.0 : (f > 1 ? 1.0 : f)
          qx -= dx * f
          qy -= dy * f
          qz -= dz * f
          d = (qx * qx) + (qy * qy) + (qz * qz)
          next unless d < best

          best = d
          bi = i
          bf = f
        end
        r = Math.sqrt(best) + 1e-9
        reach = r if r < reach
      end
      @last_found = @points[bi].lerp(@points[(bi + 1) % @points.size], bf)
      [(lengths[bi] + (bf * (lengths[bi + 1] - lengths[bi]))) / length, @last_found, Math.sqrt(best)]
    end

    # Is the point inside this closed curve, seen square to its plane?
    def contains?(point)
      return false if !@closed || @points.size < 3

      l = plane.local(point)
      Intersect.inside?(flat, l.x, l.y)
    end

    # The points as [x, y] in the curve's own plane.
    def flat = @flat ||= @points.map { |p| l = plane.local(p); [l.x, l.y] }

    # ---- changing ------------------------------------------------------

    def reverse
      pts = @closed && @points.any? ? [@points.first] + @points.drop(1).reverse : @points.reverse
      Curve.new(pts, closed: @closed, smooth: @smooth)
    end

    def with(points: @points, closed: @closed, smooth: @smooth) = Curve.new(points, closed: closed, smooth: smooth)

    def clean(tol = 1e-4)
      pts = Curve.distinct(@points, @closed, tol)
      return with(points: pts) if @smooth || pts.size < 3

      out = []
      n = pts.size
      n.times do |i|
        if @closed || (i.positive? && i < n - 1)
          a = out.last || pts[i - 1]
          b = pts[i]
          c = pts[(i + 1) % n]
          ac = c - a
          l = ac.length
          next if l > tol && (b - a).cross(ac).length / l < tol && (b - a).dot(c - b).positive?
        end
        out << pts[i]
      end
      with(points: out)
    end

    # The part between two positions. On a closed curve it may run through the seam (from 0.8 to 0.2).
    def trim(t0, t1)
      if @closed
        t0 %= 1.0
        t1 = t1 == 1 ? 1.0 : t1 % 1.0
        t1 += 1 if t1 <= t0 + 1e-12
      else
        t0, t1 = [t0.clamp(0.0, 1.0), t1.clamp(0.0, 1.0)].minmax
      end
      raise CricketError, 'The start and end are the same, so nothing is left' if (t1 - t0) * length < 1e-9

      n = @points.size
      turns = @closed ? 2 : 1
      inner = (0...turns).flat_map do |k|
        (0...n).filter_map { |i| u = (lengths[i] / length) + k; @points[i] if u > t0 + 1e-9 && u < t1 - 1e-9 }
      end
      Curve.new(Curve.distinct([at(t0), *inner, at(t1 > 1 ? t1 - 1 : t1)]), smooth: @smooth)
    end

    # Longer at each end, carrying straight on.
    def extend_ends(start_by, end_by)
      raise CricketError, 'A closed curve has no ends to extend' if @closed
      return self if @points.size < 2 || length.zero?

      return trim(-start_by / length, 1.0).extend_ends(0, end_by) if start_by.negative?
      return trim(0.0, 1 + (end_by / length)).extend_ends(start_by, 0) if end_by.negative?

      pts = @points.dup
      pts.unshift(@points.first - (tangent(0.0) * start_by)) if start_by.positive?
      pts.push(@points.last + (tangent(1.0) * end_by)) if end_by.positive?
      with(points: pts)
    end

    # Rounds every corner. Where a side is too short the radius shrinks to fit.
    def fillet(radius, step = 10.0)
      c = clean
      pts = c.points
      return self if radius <= 0 || pts.size < 3

      n = pts.size
      out = []
      n.times do |i|
        b = pts[i]
        next out << b if !@closed && (i.zero? || i == n - 1)

        a = pts[i - 1]
        d = pts[(i + 1) % n]
        u = (a - b).normalize
        v = (d - b).normalize
        cos = u.dot(v).clamp(-1.0, 1.0)
        turn = Math::PI - Math.acos(cos)
        next out << b if turn < 0.01 || turn > Math::PI - 0.01

        room_a = a.distance(b) * (@closed || i > 1 ? 0.5 : 1.0)
        room_d = d.distance(b) * (@closed || i < n - 2 ? 0.5 : 1.0)
        cut = [radius * Math.tan(turn / 2), room_a, room_d].min
        r = cut / Math.tan(turn / 2)
        o = b + ((u + v).normalize * (r / Math.cos(turn / 2)))
        e1 = (b + (u * cut)) - o
        axis = e1.cross(u).normalize
        steps = [(turn * 180 / Math::PI / step).ceil, 2].max
        (0..steps).each { |k| out << (o + e1.rotate(-axis, turn * 180 / Math::PI * k / steps)) }
      end
      Curve.new(Curve.distinct(out, @closed, 1e-4), closed: @closed, smooth: true)
    end

    # Parallel curve, mitred at the corners. Closed: positive = outwards. Open: positive = to the
    # right of the direction of travel, seen from the side its normal points to. When an offset
    # falls apart into several outlines, this is the largest.
    def offset(distance) = offsets(distance).max_by { |c| c.closed ? c.area : c.length }

    # Every outline of the offset, largest first.
    def offsets(distance)
      return [self] if distance.abs < 1e-9 || @points.size < 2
      raise CricketError, 'Only a flat curve can be offset' unless planar?([length * 1e-4, 0.01].max)

      c = clean
      raise CricketError, 'The curve is too small to offset' if c.points.size < (@closed ? 3 : 2)

      fr = plane
      pts = c.points.map { |p| l = fr.local(p); [l.x, l.y] }
      loops = Offset.run(pts, @closed, distance.to_f)
      raise CricketError, 'The offset is too large: nothing is left of the curve' if loops.empty?

      loops.map { |l| Curve.new(l.map { |x, y| fr.point(x, y) }, closed: @closed, smooth: @smooth) }
           .sort_by { |k| -(@closed ? k.area.abs : k.length) }
    end

    # Offsetting in 2D: build the shifted path, cut it where it crosses itself and keep the
    # parts that really are `d` away from the original.
    module Offset
      module_function

      def run(pts, closed, d)
        raw = path(pts, closed, d)
        segs = Intersect.segments_of(raw, closed)
        hits = Intersect.crossings(segs, closed: closed)
        if hits.any? || dented?(pts)
          # Nudge the points by less than a millionth, so no crossing falls exactly on a corner and
          # sides that lie on top of each other do cross. Without crossings the exact points stay.
          r = Rng.new(raw.size)
          e = d.abs * 1e-7
          nudged = raw.map { |x, y| [x + r.between(-e, e), y + r.between(-e, e)] }
          near = Intersect.segments_of(nudged, closed)
          found = Intersect.crossings(near, closed: closed, eps: 0.0)
          raw, segs, hits = nudged, near, found if hits.any? || found.any?
        end
        cuts = Hash.new { |h, k| h[k] = [] }
        hits.each_with_index do |(i, s, j, t), id|
          p = [segs[i][0][0] + ((segs[i][1][0] - segs[i][0][0]) * s), segs[i][0][1] + ((segs[i][1][1] - segs[i][0][1]) * s)]
          cuts[i] << [s, id, p]
          cuts[j] << [t, id, p]
        end
        original = Curve.new(pts.map { |x, y| V3.new(x, y, 0) }, closed: closed)
        loops = split(raw, segs, cuts)
        unless closed
          good = tidy(loops.first, false)
          return good.size > 1 ? [good] : []
        end
        loops.map { |l| tidy(l, true) }.select { |l| l.size > 2 && area(l) > 1e-6 && far?(l, true, original, d) }
      end

      # Does the line bend both ways?
      def dented?(pts)
        left = right = false
        n = pts.size
        n.times do |i|
          (ax, ay), (bx, by), (cx, cy) = pts[i - 1], pts[i], pts[(i + 1) % n]
          c = ((bx - ax) * (cy - by)) - ((by - ay) * (cx - bx))
          left ||= c > 1e-9
          right ||= c < -1e-9
        end
        left && right
      end

      # Takes the path apart at its crossings: wherever two strands meet, each carries on along the
      # other. What comes out are loops that no longer cross, starting with the one from the first point.
      def split(raw, segs, cuts)
        nodes = []
        pair = {}
        first = {}
        raw.each_with_index do |p, i|
          nodes << p
          next if i >= segs.size || !cuts.key?(i)

          cuts[i].sort_by(&:first).each do |_, id, q|
            if (k = first[id])
              pair[k] = nodes.size
              pair[nodes.size] = k
            else
              first[id] = nodes.size
            end
            nodes << q
          end
        end
        seen = Array.new(nodes.size, false)
        nodes.each_index.filter_map do |start|
          next if seen[start]

          loop_ = []
          i = start
          while i < nodes.size && !seen[i]
            seen[i] = true
            loop_ << nodes[i]
            i = (pair[i] || i) + 1
            i = 0 if i == nodes.size && segs.size == raw.size
          end
          loop_
        end
      end

      def path(pts, closed, d)
        n = pts.size
        count = closed ? n : n - 1
        lens = []
        normals = Array.new(count) do |i|
          ax, ay = pts[i]
          bx, by = pts[(i + 1) % n]
          lens << (l = Math.hypot(bx - ax, by - ay))
          [(by - ay) / l, (ax - bx) / l]
        end
        out = []
        n.times do |i|
          x, y = pts[i]
          n0 = closed || i.positive? ? normals[i - 1] : normals[0]
          n1 = closed || i < n - 1 ? normals[i] : normals[-1]
          k = 1 + (n0[0] * n1[0]) + (n0[1] * n1[1])
          side = ((n0[0] * n1[1]) - (n0[1] * n1[0])) * d # above 0: the offset runs round the outside of this corner
          if side <= 0 && side.abs > k * 0.45 * [lens[i - 1], lens[i] || lens[-1]].min
            # Inside a corner with a side too short for it: go back through the corner itself, which
            # makes the leftover loop run backwards so that it can be told apart.
            out << [x + (n0[0] * d), y + (n0[1] * d)] << [x, y] << [x + (n1[0] * d), y + (n1[1] * d)]
          elsif k < 0.12 # sharper than about 28 degrees: cut the tip square instead of making a long spike
            r = d.abs
            out << [x + (n0[0] * d) - (n0[1] * r), y + (n0[1] * d) + (n0[0] * r)]
            out << [x + (n1[0] * d) + (n1[1] * r), y + (n1[1] * d) - (n1[0] * r)]
          else
            out << [x + ((n0[0] + n1[0]) * d / k), y + ((n0[1] + n1[1]) * d / k)]
          end
        end
        out
      end

      def tidy(pts, closed)
        out = []
        pts.each { |p| out << p unless out.any? && (out.last[0] - p[0]).abs < 1e-6 && (out.last[1] - p[1]).abs < 1e-6 }
        out.pop while closed && out.size > 1 && (out[0][0] - out[-1][0]).abs < 1e-6 && (out[0][1] - out[-1][1]).abs < 1e-6
        out
      end

      def area(pts)
        s = 0.0
        ax, ay = pts.last
        pts.each { |bx, by| s += (ax * by) - (bx * ay); ax = bx; ay = by }
        s / 2
      end

      def far?(pts, closed, original, d)
        segs = Intersect.segments_of(pts, closed)
        step = [segs.size / 48, 1].max
        need = d.abs - [d.abs * 1e-3, 1e-4].max
        (0...segs.size).step(step).all? do |i|
          (ax, ay), (bx, by) = segs[i]
          original.closest(V3.new((ax + bx) / 2, (ay + by) / 2, 0))[2] >= need
        end
      end
    end

    # ---- inside workings -----------------------------------------------

    # Direction at a stored point.
    def vertex_tangent(i)
      @vertex_tangents ||= {}
      @vertex_tangents[i] ||= begin
        a, b = side_tangents(i)
        s = a + b
        s.length2 < 1e-6 ? a : s.normalize
      end
    end

    private

    # Which span t falls in, and how far along it (0..1).
    def locate(t)
      raise CricketError, 'The curve has no points' if @points.empty?
      return [0, 0.0] if @points.size < 2

      t = @closed ? t % 1.0 : t.clamp(0.0, 1.0)
      ls = lengths
      s = t * ls.last
      return [0, 0.0] if ls.last.zero?

      i = (ls.bsearch_index { |l| l > s } || ls.size) - 1
      i = segment_count - 1 if i >= segment_count
      i -= 1 while i.positive? && ls[i + 1] == ls[i]
      l = ls[i + 1] - ls[i]
      f = l.zero? ? 0.0 : ((s - ls[i]) / l).clamp(0.0, 1.0)
      f < 1e-9 ? [i, 0.0] : [i, f]
    end

    def span_point(i, f)
      a = @points[i]
      return a if f.zero?

      b = @points[(i + 1) % @points.size]
      return b if f >= 1 - 1e-12

      return a.lerp(b, f) unless @smooth

      d0, d1 = span_ends(i)
      f2 = f * f
      f3 = f2 * f
      h1 = f3 - (2 * f2) + f
      h2 = f3 - f2
      k = (3 * f2) - (2 * f3)
      V3.new(a.x + ((b.x - a.x) * k) + (d0.x * h1) + (d1.x * h2), a.y + ((b.y - a.y) * k) + (d0.y * h1) + (d1.y * h2),
             a.z + ((b.z - a.z) * k) + (d0.z * h1) + (d1.z * h2))
    end

    def span_tangent(i, f)
      return V3::X if @points.size < 2
      return vertex_tangent(i) if f < 1e-9
      return vertex_tangent((i + 1) % @points.size) if f > 1 - 1e-9

      a = @points[i]
      b = @points[(i + 1) % @points.size]
      return direction(i) unless @smooth

      d0, d1 = span_ends(i)
      f2 = f * f
      (((b - a) * (6 * (f - f2))) + (d0 * ((3 * f2) - (4 * f) + 1)) + (d1 * ((3 * f2) - (2 * f)))).normalize
    end

    # Hermite end slopes of a span, sized so equal turns trace a circular arc.
    def span_ends(i)
      @span_ends ||= {}
      @span_ends[i] ||= begin
        l = lengths[i + 1] - lengths[i]
        d = direction(i)
        t0 = side_tangents(i)[1]
        t1 = side_tangents((i + 1) % @points.size)[0]
        k = 2 * l / (1 + [(d.dot(t0) + d.dot(t1)) / 2, 0.2].max)
        [t0 * k, t1 * k]
      end
    end

    def direction(i)
      @directions ||= {}
      @directions[i] ||= begin
        d = @points[(i + 1) % @points.size] - @points[i]
        if d.length2 < 1e-20 # a repeated point: look back, then ahead, for a real direction
          n = segment_count
          j = (1...n).find { |k| (@closed || i >= k) && lengths[((i - k) % n) + 1] - lengths[(i - k) % n] > 1e-10 }
          k = j ? (i - j) % n : (i...n).find { |m| lengths[m + 1] - lengths[m] > 1e-10 }
          d = k ? @points[(k + 1) % @points.size] - @points[k] : V3::X
        end
        d.normalize
      end
    end

    # [arriving, leaving] direction at a stored point. They differ only at corners.
    def side_tangents(i)
      @side_tangents ||= {}
      @side_tangents[i] ||= begin
        last = @points.size - 1
        if !@closed && (i.zero? || i == last)
          t = i.zero? ? end_tangent(0, 1) : end_tangent(last - 1, last - 1)
          [t, t]
        else
          a = direction((i - 1) % segment_count)
          b = direction(i)
          if !@smooth then [a, b]
          elsif corner?(i) then [end_tangent((i - 1) % segment_count, i - 1), end_tangent(i, i + 1)]
          else
            t = blended(i)
            [t, t]
          end
        end
      end
    end

    # Direction at the loose end of span `s`, mirrored from the point at its other end.
    def end_tangent(s, other)
      d = direction(s)
      other %= @points.size
      return d if !@smooth || (!@closed && [0, @points.size - 1].include?(other)) || corner?(other)

      t = blended(other)
      ((d * (2 * d.dot(t))) - t).normalize
    end

    def corner?(i) = direction((i - 1) % segment_count).dot(direction(i)) < CORNER

    def blended(i)
      j = (i - 1) % segment_count
      a = direction(j)
      b = direction(i)
      la = lengths[j + 1] - lengths[j]
      lb = lengths[i + 1] - lengths[i]
      # A long straight side next to a finely divided bend stays straight.
      return a if la > lb * 2.5
      return b if lb > la * 2.5

      ((a * lb) + (b * la)).normalize
    end

    # The x axis carried from point to point along the whole curve.
    def carried_axes
      @carried_axes ||= begin
        n = @points.size
        start = (0...n).find { |i| vertex_tangent(i).z.abs < 0.999 }
        t = vertex_tangent(start || 0)
        x = start ? V3::Z.cross(t).normalize : Frame.from_normal(V3::O, t).x
        s = start || 0
        axes = Array.new(n)
        axes[s] = x
        step = lambda do |from, to|
          r = FrameTools.carry(axes[from], vertex_tangent(from), @points[from], @points[to], z = vertex_tangent(to))
          axes[to] = (r - (z * r.dot(z))).normalize
        end
        (s + 1...n).each { |i| step.(i - 1, i) }
        (s - 1).downto(0) { |i| step.(i + 1, i) }
        axes
      end
    end

    # How far the carried plane has turned after one trip round a closed curve, in degrees.
    def seam_twist
      @seam_twist ||= begin
        z = vertex_tangent(0)
        x = FrameTools.carry(carried_axes.last, vertex_tangent(@points.size - 1), @points.last, @points.first, z)
        a = FrameTools.signed_angle(carried_axes.first, x, z)
        a.abs < 1e-7 ? 0.0 : a
      end
    end

    # Half the sum of cross products: area times normal.
    def area_vector
      @area_vector ||= begin
        o = @points.first || V3::O
        x = y = z = 0.0
        @points.each_cons(2) do |p, q|
          ax = p.x - o.x
          ay = p.y - o.y
          az = p.z - o.z
          bx = q.x - o.x
          by = q.y - o.y
          bz = q.z - o.z
          x += (ay * bz) - (az * by)
          y += (az * bx) - (ax * bz)
          z += (ax * by) - (ay * bx)
        end
        V3.new(x / 2, y / 2, z / 2)
      end
    end

    def find_centre
      return V3::O if @points.empty?

      if @closed && @points.size > 2
        n = normal
        o = @points.first
        sum = 0.0
        acc = V3::O
        @points.each_cons(2) do |p, q|
          a = (p - o).cross(q - o).dot(n)
          sum += a
          acc += ((p - o) + (q - o)) * a
        end
        return o + (acc / (3 * sum)) if sum.abs > 1e-9 * length * length
      end
      return @points.first if length.zero?

      acc = V3::O
      segment_count.times do |i|
        acc += (@points[i] + @points[(i + 1) % @points.size]) * ((lengths[i + 1] - lengths[i]) / 2)
      end
      acc / length
    end

    def up(v)
      return -v if v.z < -1e-6
      return v if v.z > 1e-6
      return -v if v.y < -1e-6

      v.y > 1e-6 || v.x >= 0 ? v : -v
    end

    # Normal of the best-fit plane: the direction in which the points spread least.
    def flattest_direction
      return V3::Z if @points.size < 2

      m = @points.sum(V3::O) / @points.size
      c = Array.new(3) { Array.new(3, 0.0) }
      @points.each do |p|
        d = (p - m).to_a
        3.times { |i| 3.times { |j| c[i][j] += d[i] * d[j] } }
      end
      values, vectors = Curve.eigen(c)
      order = [0, 1, 2].sort_by { |i| values[i] }
      return V3::Z if values[order[2]] < 1e-18
      if values[order[1]] < 1e-12 * values[order[2]] # a straight line: prefer a plane that looks up
        d = vectors[order[2]]
        n = V3::Z - (d * d.z)
        return n.length < 1e-3 ? V3::X : n.normalize
      end
      vectors[order[0]]
    end

    # Bounding balls over runs of segments, so `closest` can skip most of a long curve.
    def search_chunks
      @search_chunks ||= begin
        n = @points.size
        segs = Array.new(segment_count) do |i|
          a = @points[i]
          b = @points[(i + 1) % n]
          d = b - a
          [i, a.x, a.y, a.z, d.x, d.y, d.z, d.length2]
        end
        segs.each_slice(8).map do |list|
          pts = list.flat_map { |s| [V3.new(s[1], s[2], s[3]), V3.new(s[1] + s[4], s[2] + s[5], s[3] + s[6])] }
          lo, hi = FrameTools.bounds(pts)
          c = lo.lerp(hi, 0.5)
          [c.x, c.y, c.z, pts.map { |p| p.distance(c) }.max, list]
        end
      end
    end

    class << self
      # Eigenvalues and vectors of a symmetric 3x3 matrix (Jacobi).
      def eigen(m)
        a = m.map(&:dup)
        v = [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]]
        24.times do
          p, q = [[0, 1], [0, 2], [1, 2]].max_by { |i, j| a[i][j].abs }
          break if a[p][q].abs < 1e-14 * (a[0][0].abs + a[1][1].abs + a[2][2].abs)

          th = 0.5 * Math.atan2(2 * a[p][q], a[q][q] - a[p][p])
          c = Math.cos(th)
          s = Math.sin(th)
          3.times { |k| x = a[k][p]; y = a[k][q]; a[k][p] = (c * x) - (s * y); a[k][q] = (s * x) + (c * y) }
          3.times { |k| x = a[p][k]; y = a[q][k]; a[p][k] = (c * x) - (s * y); a[q][k] = (s * x) + (c * y) }
          3.times { |k| x = v[k][p]; y = v[k][q]; v[k][p] = (c * x) - (s * y); v[k][q] = (s * x) + (c * y) }
        end
        [[a[0][0], a[1][1], a[2][2]], Array.new(3) { |j| V3.new(v[0][j], v[1][j], v[2][j]) }]
      end

      private

      def spline_rhs(pts, h, i)
        n = pts.size
        (((pts[(i + 1) % n] - pts[i]) / h[i]) - ((pts[i] - pts[i - 1]) / h[i - 1])) * 6
      end

      # Second derivatives at the points, zero at both ends.
      def natural_moments(pts, h)
        inner = pts.size - 2
        diag = Array.new(inner) { |i| 2 * (h[i] + h[i + 1]) }
        off = Array.new(inner - 1) { |i| h[i + 1] }
        rhs = Array.new(inner) { |i| spline_rhs(pts, h, i + 1) }
        [V3::O, *tridiagonal(off, diag, off, rhs), V3::O]
      end

      # The same for a loop (Sherman-Morrison on the wrap-around corners).
      def periodic_moments(pts, h)
        n = pts.size
        diag = Array.new(n) { |i| 2 * (h[i - 1] + h[i]) }
        off = Array.new(n - 1) { |i| h[i] }
        rhs = Array.new(n) { |i| spline_rhs(pts, h, i) }
        corner = h[n - 1]
        g = -diag[0]
        diag[0] -= g
        diag[-1] -= corner * corner / g
        y = tridiagonal(off, diag, off, rhs)
        unit = Array.new(n, V3::O)
        unit[0] = V3.new(g, 0, 0)
        unit[-1] = V3.new(corner, 0, 0)
        z = tridiagonal(off, diag, off, unit).map(&:x)
        k = 1 + z[0] + (corner * z[-1] / g)
        f = (y[0] + (y[-1] * (corner / g))) / k
        Array.new(n) { |i| y[i] - (f * z[i]) }
      end

      def tridiagonal(lower, diag, upper, rhs)
        n = diag.size
        c = []
        d = []
        n.times do |i|
          m = i.zero? ? diag[0] : diag[i] - (lower[i - 1] * c[i - 1])
          c << (i < n - 1 ? upper[i] / m : 0.0)
          d << (i.zero? ? rhs[0] : rhs[i] - (d[i - 1] * lower[i - 1])) / m
        end
        (n - 2).downto(0) { |i| d[i] -= d[i + 1] * c[i] }
        d
      end

      # Enough points per gap that no step turns more than about 7.5 degrees.
      def smooth_samples(pts, h, m)
        n = pts.size
        worst = 0.0
        h.each_index do |i|
          j = (i + 1) % n
          chord = (pts[j] - pts[i]) / h[i]
          k = h[i] / 6
          a = (chord - (((m[i] * 2) + m[j]) * k)).normalize
          b = (chord + ((m[i] - m[j]) * (k / 4))).normalize
          c = (chord + ((m[i] + (m[j] * 2)) * k)).normalize
          turn = Math.acos(a.dot(b).clamp(-1.0, 1.0)) + Math.acos(b.dot(c).clamp(-1.0, 1.0))
          worst = turn if turn > worst
        end
        (worst * 180 / Math::PI / 7.5).ceil.clamp(2, 24) * (Finer.on? ? Finer::TIMES : 1)
      end

      def de_boor(ctrl, knots, d, span, u)
        k = span + d
        p = Array.new(d + 1) { |j| ctrl[k - d + j] }
        1.upto(d) do |r|
          d.downto(r) do |j|
            lo = knots[k - d + j]
            hi = knots[k + 1 + j - r]
            p[j] = p[j - 1].lerp(p[j], hi == lo ? 0.0 : (u - lo) / (hi - lo))
          end
        end
        p[d]
      end
    end
  end
end
