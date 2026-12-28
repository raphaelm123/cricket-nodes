# frozen_string_literal: true

module Cricket
  # Distances, heights, bends and slopes between the things of a recipe.
  module Measuring
    MOST = 40_000_000 # pairs of a line and a triangle

    module_function

    # Everything solid or flat in a shape, as one mesh.
    def mesh(shape)
      list = [shape].flatten.compact.flat_map { |g| g.is_a?(Instance) ? FrameTools.bake(g) : [g] }
      curve = list.find { |g| g.is_a?(Curve) || g.is_a?(V3) }
      raise CricketError, "Give it a solid, mesh or surface, not #{Coerce.describe(curve)}" if curve

      Mesh.join(list.map { |g| Coerce.convert(g, :mesh) })
    end

    def link(a, b) = a.distance(b) < 1e-9 ? nil : Curve.new([a, b])

    # Is a point inside a closed mesh? Counts how often a slanted line from it goes through the outside.
    WAY = V3[0.5377, 0.2718, 0.7981].normalize
    def inside?(mesh, point) = hits(mesh, point, WAY, 0.0, nil).size.odd?

    # How far along a line from a point it goes through each triangle, in order. low, high: which part of the line counts.
    def hits(mesh, from, way, low, high)
      v = mesh.verts
      found = mesh.triangles.filter_map do |i, j, k|
        a = v[i]
        e = v[j] - a
        f = v[k] - a
        p = way.cross(f)
        det = e.dot(p)
        next if det.abs < 1e-12 * [e.length * f.length, 1e-12].max

        s = from - a
        u = s.dot(p) / det
        next if u < -1e-9 || u > 1 + 1e-9

        q = s.cross(e)
        w = way.dot(q) / det
        next if w < -1e-9 || u + w > 1 + 1e-9

        t = f.dot(q) / det
        t if t >= low - 1e-9 && (high.nil? || t <= high + 1e-9)
      end
      # Triangles beside each other share an edge, so a line through it is found twice.
      found.sort.chunk_while { |x, y| y - x < 1e-6 }.map(&:first)
    end

    # [place on a, place on b, distance] where two curves come closest to each other.
    def gap(a, b)
      raise CricketError, 'The curve has no points' if a.points.empty? || b.points.empty?

      best = [[a, b, false], [b, a, true]].flat_map do |one, two, back|
        one.points.map { |p| q = two.closest(p); [q[2], *(back ? [q[1], p] : [p, q[1]])] }
      end.min_by(&:first)
      sa, sb = [a, b].map { |c| pts = c.closed ? c.points + [c.points[0]] : c.points; pts.each_cons(2).reject { |p, q| p == q }.map { |p, q| [p, q, p.lerp(q, 0.5), p.distance(q) / 2] } }
      raise CricketError, 'These curves have too many points to compare. Use Resample first' if sa.size * sb.size > 25_000_000

      sa.each do |p, q, m, r|
        sb.each do |s, t, n, l|
          # Pieces further apart than the best so far cannot come closer.
          far = best[0] + r + l
          dx = m.x - n.x
          next if dx > far || dx < -far

          dy = m.y - n.y
          dz = m.z - n.z
          next if (dx * dx) + (dy * dy) + (dz * dz) > far * far

          x, y = between(p, q, s, t)
          d = x.distance(y)
          best = [d, x, y] if d < best[0]
        end
      end
      [best[1], best[2], best[0]]
    end

    # The closest places on two straight pieces.
    def between(p, q, s, t)
      d1 = q - p
      d2 = t - s
      r = p - s
      a = d1.length2
      e = d2.length2
      f = d2.dot(r)
      c = d1.dot(r)
      b = d1.dot(d2)
      den = (a * e) - (b * b)
      u = den > 1e-12 * a * e ? (((b * f) - (c * e)) / den).clamp(0.0, 1.0) : 0.0
      w = ((b * u) + f) / e
      if w.negative?
        w = 0.0
        u = (-c / a).clamp(0.0, 1.0)
      elsif w > 1
        w = 1.0
        u = ((b - c) / a).clamp(0.0, 1.0)
      end
      [p.lerp(q, u), s.lerp(t, w)]
    end

    # [radius, centre] of the circle through three points, or nil when they lie on a line.
    def circle(a, b, c)
      u = b - a
      v = c - a
      n = u.cross(v)
      l = n.length2
      return if l < 1e-16 * u.length2 * v.length2 || l.zero?

      m = ((v.cross(n) * -u.length2) + (u.cross(n) * v.length2)) * (0.5 / l)
      m = -m if (m - u).length > (m + u).length # towards b, whatever way the three lie
      [m.length, a + m]
    end

    # [smallest radius, where]. A sharp corner has radius 0. nil for a straight line.
    def tightest(curve)
      pts = curve.points
      n = pts.size
      places = curve.closed ? (0...n).to_a : (1...n - 1).to_a
      places.filter_map do |i|
        a, b, c = pts[i - 1], pts[i], pts[(i + 1) % n]
        u = b - a
        v = c - b
        next if u.zero? || v.zero?

        turn = Math.atan2(u.cross(v).length, u.dot(v)) * 180 / Math::PI
        next if turn < 1e-4
        next [0.0, b] if turn > (curve.smooth ? 60 : 30)

        r = circle(a, b, c)
        r && [r[0], b]
      end.min_by(&:first)
    end

    # Steepness of whatever has one: [degrees, the way it rises].
    def slope(thing)
      raise CricketError, 'Slope needs two points' if thing.is_a?(Curve) && thing.points.size < 2

      up = case thing
           when Frame then return tilt(thing.z)
           when Curve then thing.points[-1] - thing.points[0]
           when V3 then thing
           when Mesh, Surface, Instance
             m = mesh(thing)
             return tilt(m.faces.each_index.map { |i| m.face_normal(i) * m.face_area(i) }.map { |v| v.z.negative? ? -v : v }.reduce(V3::O, :+))
           else raise CricketError, "#{Coerce.describe(thing).capitalize} has no slope. Give it a line, a plane, a vector or a flat face"
           end
      raise CricketError, 'It starts and ends at the same place, so it has no slope' if up.zero?

      [Math.atan2(up.z, Math.hypot(up.x, up.y)) * 180 / Math::PI, up.normalize]
    end

    # A plane rises at right angles to the way its normal leans.
    def tilt(normal)
      raise CricketError, 'It has no flat side' if normal.zero?

      n = normal.normalize
      n = -n if n.z.negative?
      flat = Math.hypot(n.x, n.y)
      way = flat < 1e-9 ? V3::X : V3[-n.x * n.z / flat, -n.y * n.z / flat, flat]
      [Math.atan2(flat, n.z) * 180 / Math::PI, way]
    end
  end
end
