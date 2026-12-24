# frozen_string_literal: true

module Cricket
  # Flat (2D) intersection helpers. Points are [x, y] pairs of floats.
  module Intersect
    module_function

    # Crossing of segments ab and cd: [s, t] with both 0..1, or nil. Parallel segments never cross.
    def segments(a, b, c, d, eps = 1e-9)
      rx = b[0] - a[0]
      ry = b[1] - a[1]
      sx = d[0] - c[0]
      sy = d[1] - c[1]
      den = (rx * sy) - (ry * sx)
      return nil if den.abs <= 1e-12 * (((rx * rx) + (ry * ry)) + ((sx * sx) + (sy * sy)))

      qx = c[0] - a[0]
      qy = c[1] - a[1]
      s = ((qx * sy) - (qy * sx)) / den
      return nil if s < -eps || s > 1 + eps

      t = ((qx * ry) - (qy * rx)) / den
      return nil if t < -eps || t > 1 + eps

      [s.clamp(0.0, 1.0), t.clamp(0.0, 1.0)]
    end

    # All crossings between two lists of segments [[a, b], ...], as [i, s, j, t].
    # Give one list to find where a path crosses itself (neighbours that merely touch are skipped).
    def crossings(segs, other = nil, closed: false, eps: 1e-9)
      items = segs.each_with_index.map { |(a, b), i| box(a, b, i, 0) }
      items += other.each_with_index.map { |(a, b), i| box(a, b, i, 1) } if other
      items.sort_by!(&:first)
      active = []
      out = []
      last = segs.size - 1
      items.each do |it|
        x0, _, y0, y1, i, side = it
        active.reject! { |o| o[1] < x0 }
        active.each do |o|
          next if o[2] > y1 || o[3] < y0

          j = o[4]
          if other
            next if o[5] == side

            p, q = side.zero? ? [i, j] : [j, i]
            hit = segments(*segs[p], *other[q], eps) and out << [p, hit[0], q, hit[1]]
          else
            p, q = i < j ? [i, j] : [j, i]
            next if q - p == 1 || (closed && p.zero? && q == last)

            hit = segments(*segs[p], *segs[q], eps) and out << [p, hit[0], q, hit[1]]
          end
        end
        active << it
      end
      out.sort
    end

    def box(a, b, i, side)
      x0, x1 = a[0] < b[0] ? [a[0], b[0]] : [b[0], a[0]]
      y0, y1 = a[1] < b[1] ? [a[1], b[1]] : [b[1], a[1]]
      [x0 - 1e-9, x1 + 1e-9, y0 - 1e-9, y1 + 1e-9, i, side]
    end

    def segments_of(pts, closed)
      segs = pts.each_cons(2).to_a
      segs << [pts.last, pts.first] if closed && pts.size > 2
      segs
    end

    # Even-odd test: is [x, y] inside the closed outline?
    def inside?(pts, x, y)
      hit = false
      ax, ay = pts.last
      pts.each do |bx, by|
        hit = !hit if (ay > y) != (by > y) && x < ((bx - ax) * (y - ay) / (by - ay)) + ax
        ax = bx
        ay = by
      end
      hit
    end

    # Where two curves cross, seen square to `frame`: [[t on a, t on b, point on a], ...] in order along a.
    def curves(a, b, frame)
      sa = segments_of(a.points.map { |p| l = frame.local(p); [l.x, l.y] }, a.closed)
      sb = segments_of(b.points.map { |p| l = frame.local(p); [l.x, l.y] }, b.closed)
      la = a.lengths
      lb = b.lengths
      hits = crossings(sa, sb).map do |i, s, j, t|
        p = a.points[i].lerp(a.points[(i + 1) % a.points.size], s)
        [(la[i] + ((la[i + 1] - la[i]) * s)) / la.last, (lb[j] + ((lb[j + 1] - lb[j]) * t)) / lb.last, p]
      end
      hits.sort_by(&:first).each_with_object([]) { |h, out| out << h unless out.any? { |o| o[2].near?(h[2], 1e-6) } }
    end
  end
end
