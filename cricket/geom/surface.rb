# frozen_string_literal: true

module Cricket
  # Positions on a surface: u runs along a row (0..1), v from row to row (0..1). They follow the
  # grid of points, not true length. The normal is u-direction x v-direction.
  class Surface
    # Surface through the points, checked.
    def self.from_rows(rows, **opts)
      raise CricketError, 'A surface needs at least 2 rows of 2 points' if rows.size < 2 || rows.first.size < 2
      raise CricketError, 'Every row of points must have the same number of points' unless rows.map(&:size).uniq.size == 1

      new(rows, **opts)
    end

    def columns = @rows.first.size

    def at(u, v) = blend(stencil(u, columns, @closed_u), stencil(v, @rows.size, @closed_v))

    def normal(u, v)
      n = raw_normal(u, v)
      n = raw_normal(u + ((0.5 - u) * 0.02), v + ((0.5 - v) * 0.02)) if n.length2 < 1e-10
      n.zero? ? V3::Z : n.normalize
    end

    # Origin on the surface, x along u, z = normal.
    def frame(u, v)
      n = normal(u, v)
      du = blend(slope(u, columns, @closed_u), stencil(v, @rows.size, @closed_v))
      du = n.perpendicular if du.length2 < 1e-10
      Frame.new(at(u, v), du, n.cross(du))
    end

    # Points for every pair of the given positions: result[v][u].
    def grid(us, vs)
      sweep(us.map { |u| stencil(u, columns, @closed_u) }, vs.map { |v| stencil(v, @rows.size, @closed_v) })
    end

    def normal_grid(us, vs)
      su = us.map { |u| stencil(u, columns, @closed_u) }
      sv = vs.map { |v| stencil(v, @rows.size, @closed_v) }
      a = sweep(us.map { |u| slope(u, columns, @closed_u) }, sv)
      b = sweep(su, vs.map { |v| slope(v, @rows.size, @closed_v) })
      a.each_with_index.map do |row, j|
        row.each_with_index.map do |du, i|
          n = du.cross(b[j][i])
          n.length2 < 1e-10 ? normal(us[i], vs[j]) : n.normalize
        end
      end
    end

    # Evenly spaced positions: count + 1, or count where the surface closes on itself.
    def steps_u(count) = steps(count, @closed_u)
    def steps_v(count) = steps(count, @closed_v)

    def resample(nu, nv)
      Surface.new(grid(steps_u(nu), steps_v(nv)), closed_u: @closed_u, closed_v: @closed_v, smooth: @smooth)
    end

    def offset(distance)
      us = steps_u(@closed_u ? columns : columns - 1)
      vs = steps_v(@closed_v ? @rows.size : @rows.size - 1)
      normals = normal_grid(us, vs)
      rows = @rows.each_with_index.map { |r, j| r.each_with_index.map { |p, i| p + (normals[j][i] * distance) } }
      Surface.new(rows, closed_u: @closed_u, closed_v: @closed_v, smooth: @smooth)
    end

    # Four-cornered faces between the points. nu, nv: how many faces each way (nil = one per gap).
    def to_mesh(nu = nil, nv = nil)
      return resample(nu || spans_u, nv || spans_v).to_mesh if nu || nv

      n = columns
      m = @rows.size
      faces = []
      spans_v.times do |j|
        a = j * n
        b = ((j + 1) % m) * n
        spans_u.times do |i|
          k = i + 1 == n ? 0 : i + 1
          faces << [a + i, a + k, b + k, b + i]
        end
      end
      Mesh.new(@rows.flatten(1), faces, soften: @smooth ? 30 : 0).weld.outward
    end

    # Curve along u at a fixed v (dir :u), or along v at a fixed u (dir :v).
    def iso(dir, t, count = nil)
      if dir == :u
        Curve.new(grid(steps_u(count || spans_u), [t]).first, closed: @closed_u, smooth: @smooth)
      else
        Curve.new(grid([t], steps_v(count || spans_v)).map(&:first), closed: @closed_v, smooth: @smooth)
      end
    end

    def spans_u = @closed_u ? columns : columns - 1
    def spans_v = @closed_v ? @rows.size : @rows.size - 1

    private

    def steps(count, closed)
      n = [count.round, 1].max
      Array.new(closed ? n : n + 1) { |i| i / n.to_f }
    end

    def raw_normal(u, v)
      su = stencil(u, columns, @closed_u)
      sv = stencil(v, @rows.size, @closed_v)
      blend(slope(u, columns, @closed_u), sv).cross(blend(su, slope(v, @rows.size, @closed_v)))
    end

    # Which points matter at t, and how much: [[index, weight], ...].
    def stencil(t, n, closed)
      i, f = locate(t, n, closed)
      return [[i, 1.0]] if f < 1e-12
      return tidy([[i, 1 - f], [i + 1, f]], n, closed) unless @smooth && n > 2

      f2 = f * f
      f3 = f2 * f
      tidy([[i - 1, (-f3 + (2 * f2) - f) / 2], [i, ((3 * f3) - (5 * f2) + 2) / 2],
            [i + 1, ((-3 * f3) + (4 * f2) + f) / 2], [i + 2, (f3 - f2) / 2]], n, closed)
    end

    # The same for the direction of travel.
    def slope(t, n, closed)
      i, f = locate(t, n, closed)
      if !closed && i == n - 1
        i -= 1
        f = 1.0
      end
      return tidy([[i, -1.0], [i + 1, 1.0]], n, closed) unless @smooth && n > 2

      f2 = f * f
      tidy([[i - 1, ((-3 * f2) + (4 * f) - 1) / 2], [i, ((9 * f2) - (10 * f)) / 2],
            [i + 1, ((-9 * f2) + (8 * f) + 1) / 2], [i + 2, ((3 * f2) - (2 * f)) / 2]], n, closed)
    end

    def locate(t, n, closed)
      if closed
        x = (t % 1.0) * n
        i = x.floor
        f = x - i
        i, f = i + 1, 0.0 if f > 1 - 1e-9
        [i % n, f]
      else
        x = t.clamp(0.0, 1.0) * (n - 1)
        i = x.floor
        f = x - i
        i, f = i + 1, 0.0 if f > 1 - 1e-9
        i >= n - 1 ? [n - 1, 0.0] : [i, f]
      end
    end

    # Past an open end the grid carries straight on: p[-1] = 2 p[0] - p[1].
    def tidy(list, n, closed)
      return list.map { |i, w| [i % n, w] } if closed

      out = Hash.new(0.0)
      list.each do |i, w|
        if i.negative?
          out[0] += 2 * w
          out[1] -= w
        elsif i >= n
          out[n - 1] += 2 * w
          out[n - 2] -= w
        else
          out[i] += w
        end
      end
      out.to_a
    end

    def blend(su, sv)
      x = y = z = 0.0
      sv.each do |j, wv|
        row = @rows[j]
        su.each do |i, wu|
          p = row[i]
          w = wu * wv
          x += p.x * w
          y += p.y * w
          z += p.z * w
        end
      end
      V3.new(x, y, z)
    end

    def sweep(sus, svs)
      n = columns
      svs.map do |sv|
        xs = Array.new(n, 0.0)
        ys = Array.new(n, 0.0)
        zs = Array.new(n, 0.0)
        sv.each do |j, w|
          row = @rows[j]
          i = 0
          while i < n
            p = row[i]
            xs[i] += p.x * w
            ys[i] += p.y * w
            zs[i] += p.z * w
            i += 1
          end
        end
        sus.map do |su|
          x = y = z = 0.0
          su.each do |i, w|
            x += xs[i] * w
            y += ys[i] * w
            z += zs[i] * w
          end
          V3.new(x, y, z)
        end
      end
    end
  end

  # Splitting a surface into panels.
  module Panels
    KINDS = %w[quads diamonds triangles hexagons bricks].freeze

    module_function

    # Lists of [u, v] corners in units of one panel, row by row. nu, nv = panels each way.
    def cells(kind, nu, nv, closed_u, closed_v = false)
      case kind
      when 'diamonds' then diamonds(nu, nv, closed_u, closed_v)
      when 'triangles' then triangles(nu, nv, closed_u)
      when 'hexagons' then staggered(nu, nv, closed_u, closed_v, 1.0 / 6)
      when 'bricks' then staggered(nu, nv, closed_u, closed_v, nil)
      else
        Array.new(nv) { |j| Array.new(nu) { |i| [[i, j], [i + 1, j], [i + 1, j + 1], [i, j + 1]] } }
      end
    end

    def diamonds(nu, nv, closed_u, closed_v)
      Array.new(closed_v ? 2 * nv : (2 * nv) + 1) do |j|
        cy = j / 2.0
        xs = j.odd? ? (0...nu).map { |i| i + 0.5 } : (0..(closed_u ? nu - 1 : nu)).to_a
        xs.map do |cx|
          [[cx, cy - 0.5], [cx + 0.5, cy], [cx, cy + 0.5], [cx - 0.5, cy]].map do |x, y|
            [closed_u ? x : x.clamp(0, nu), closed_v ? y : y.clamp(0, nv)]
          end.uniq
        end.select { |c| c.size > 2 }
      end
    end

    # Points up and points down in turn; every other row is the mirror image, so the corners meet.
    def triangles(nu, nv, closed_u)
      Array.new(nv) do |j|
        flip = j.odd?
        lo = flip ? j + 1 : j
        hi = flip ? j : j + 1
        x = ->(v) { closed_u ? v : v.clamp(0, nu) }
        row = []
        (0..nu).each do |k|
          row << [[k, lo], [x.(k + 0.5), hi], [x.(k - 0.5), hi]] unless closed_u && k == nu
          row << [[k, lo], [k + 1, lo], [k + 0.5, hi]] if k < nu
        end
        flip ? row.map(&:reverse) : row
      end
    end

    # Bricks, or hexagons when `zig` is given: every other row moves along by half a panel.
    # Between hexagon rows the joint zigzags; the odd rows' middles sit over the even rows' sides.
    def staggered(nu, nv, closed_u, closed_v, zig)
      Array.new(nv) do |j|
        shift = j.odd? ? 0.5 : 0.0
        first = closed_u || shift.zero? ? 0 : -1
        low = zig && (j.zero? && !closed_v ? 0 : zig)
        high = zig && (j == nv - 1 && !closed_v ? 0 : zig)
        (first...nu).map do |i|
          a = i + shift
          pts = if zig
                  [[a, j + low], [a + 0.5, j - low], [a + 1, j + low], [a + 1, j + 1 - high], [a + 0.5, j + 1 + high], [a, j + 1 - high]]
                else
                  [[a, j], [a + 1, j], [a + 1, j + 1], [a, j + 1]]
                end
          closed_u ? pts : trim(pts, nu)
        end
      end
    end

    # Cuts a panel off at the left and right edges.
    def trim(pts, nu)
      return pts if pts.all? { |x, _| x >= 0 && x <= nu }

      Poly.clean_2d(Poly.cut_2d(Poly.cut_2d(pts, -1, 0, 0).first, 1, 0, nu).first, 1e-6)
    end
  end

  # Surfaces made from edge curves.
  module Coons
    module_function

    # Four edges in any order and direction -> [bottom, right, top, left], bottom and top running
    # the same way, left and right running from bottom to top.
    def arrange(curves)
      a, *rest = curves
      start = a.points.first
      finish = a.points.last
      take = lambda do |p|
        c = rest.min_by { |r| [r.points.first.distance(p), r.points.last.distance(p)].min }
        rest.delete_at(rest.index { |r| r.equal?(c) })
        c.points.first.distance(p) <= c.points.last.distance(p) ? c : c.reverse
      end
      right = take.(finish)
      left = take.(start)
      top = rest.first
      l = left.points.last
      r = right.points.last
      top = top.reverse if top.points.last.distance(l) + top.points.first.distance(r) < top.points.first.distance(l) + top.points.last.distance(r)
      [a, right, top, left]
    end

    def patch(curves, nu, nv)
      b, r, t, l = arrange(curves)
      gap = [b.points.last.distance(r.points.first), r.points.last.distance(t.points.last),
             t.points.first.distance(l.points.last), l.points.first.distance(b.points.first)].max
      size = curves.map(&:length).max
      raise CricketError, 'The four edges do not meet at their ends' if gap > size * 0.02

      bp, tp = [b, t].map { |c| c.divide(nu) }
      lp, rp = [l, r].map { |c| c.divide(nv) }
      Array.new(nv + 1) do |j|
        v = j / nv.to_f
        Array.new(nu + 1) do |i|
          u = i / nu.to_f
          (bp[i] * (1 - v)) + (tp[i] * v) + (lp[j] * (1 - u)) + (rp[j] * u) -
            (bp[0].lerp(bp[-1], u) * (1 - v)) - (tp[0].lerp(tp[-1], u) * v)
        end
      end
    end
  end
end
