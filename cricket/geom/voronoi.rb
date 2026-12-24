# frozen_string_literal: true

module Cricket
  # Voronoi cells of flat points, cut to an outline. Each cell starts as a big square and is
  # trimmed by its neighbours, nearest first, until no point further out can reach it. There is
  # no global structure to go wrong, so grids and other awkward points are fine.
  module Voronoi
    module_function

    # pts: [[x, y]], outline: [[x, y]] (may be concave).
    # Returns [cells, extras]: cells[i] belongs to pts[i] (nil if it has none); extras are pieces
    # that a concave outline cuts off from their point.
    def cells(pts, outline)
      outline = outline.reverse if Poly.area_2d(outline).negative?
      raw = open_cells(pts, outline)
      extras = []
      out = raw.each_with_index.map do |c, i|
        next unless c

        x, y = pts[i]
        reach = Math.sqrt(c.map { |a, b| ((a - x)**2) + ((b - y)**2) }.max)
        next c if Poly.inside_2d?(outline, x, y) && Poly.distance_2d(outline, x, y) >= reach

        pieces = clip(outline, c)
        next pieces.first if pieces.size < 2

        main = pieces.find { |p| Poly.inside_2d?(p, x, y) } || pieces.max_by { |p| Poly.area_2d(p) }
        extras.concat(pieces.reject { |p| p.equal?(main) })
        main
      end
      [out, extras]
    end

    # The part of any outline inside a convex cell.
    def clip(outline, cell)
      pieces = [outline]
      a = cell[-1]
      cell.each do |b|
        nx = b[1] - a[1]
        ny = a[0] - b[0]
        l = Math.sqrt((nx * nx) + (ny * ny))
        if l > 1e-9
          nx /= l
          ny /= l
          c = (nx * a[0]) + (ny * a[1])
          pieces = pieces.flat_map { |p| Poly.cut_2d(p, nx, ny, c) }
        end
        a = b
      end
      pieces.select { |p| p.size > 2 && Poly.area_2d(p) > 1e-6 }
    end

    def open_cells(pts, outline)
      n = pts.size
      xs = pts.map { |p| p[0].to_f }
      ys = pts.map { |p| p[1].to_f }
      ox0, ox1 = outline.map(&:first).minmax
      oy0, oy1 = outline.map(&:last).minmax
      x0 = [ox0, xs.min].min
      x1 = [ox1, xs.max].max
      y0 = [oy0, ys.min].min
      y1 = [oy1, ys.max].max
      pad = ((x1 - x0) + (y1 - y0)) * 0.05
      size = Math.sqrt([(xs.max - xs.min) * (ys.max - ys.min), ((x1 - x0) * (y1 - y0)) * 0.01, 1e-9].max / n) * 1.3
      gx = xs.min
      gy = ys.min
      nx = ((xs.max - gx) / size).floor + 1
      ny = ((ys.max - gy) / size).floor + 1
      buckets = Array.new(nx * ny) { [] }
      n.times { |i| buckets[((ys[i] - gy) / size).floor * nx + ((xs[i] - gx) / size).floor] << i }
      far = [nx, ny].max
      Array.new(n) do |i|
        px = xs[i]
        py = ys[i]
        bx = ((px - gx) / size).floor
        by = ((py - gy) / size).floor
        cx = [x0 - pad, x1 + pad, x1 + pad, x0 - pad]
        cy = [y0 - pad, y0 - pad, y1 + pad, y1 + pad]
        twin = false
        ring = 0
        while ring <= far
          (by - ring).upto(by + ring) do |r|
            next if r.negative? || r >= ny

            step = ring.zero? || r == by - ring || r == by + ring ? 1 : 2 * ring
            (bx - ring).step(bx + ring, step) do |q|
              next if q.negative? || q >= nx

              buckets[(r * nx) + q].each do |k|
                next if k == i

                dx = xs[k] - px
                dy = ys[k] - py
                if (dx * dx) + (dy * dy) < 1e-6
                  twin = true if k < i
                  next
                end
                trim(cx, cy, dx, dy, (dx * (px + xs[k]) / 2) + (dy * (py + ys[k]) / 2))
              end
            end
          end
          break if twin

          reach = 0.0
          cx.each_index do |k|
            d = ((cx[k] - px)**2) + ((cy[k] - py)**2)
            reach = d if d > reach
          end
          break if (ring * size)**2 >= 4 * reach

          ring += 1
        end
        twin || cx.size < 3 ? nil : cx.zip(cy)
      end
    end

    # Cuts a convex cell in place, keeping dx*x + dy*y <= c.
    def trim(cx, cy, dx, dy, c)
      m = cx.size
      k = 0
      out = false
      while k < m
        if (cx[k] * dx) + (cy[k] * dy) - c > 1e-9
          out = true
          break
        end
        k += 1
      end
      return unless out

      ax = cx[-1]
      ay = cy[-1]
      da = (ax * dx) + (ay * dy) - c
      ox = cx.dup
      oy = cy.dup
      cx.clear
      cy.clear
      k = 0
      while k < m
        bx = ox[k]
        by = oy[k]
        db = (bx * dx) + (by * dy) - c
        if (da > 0) != (db > 0)
          t = da / (da - db)
          cx << (ax + ((bx - ax) * t))
          cy << (ay + ((by - ay) * t))
        end
        if db <= 0
          cx << bx
          cy << by
        end
        ax = bx
        ay = by
        da = db
        k += 1
      end
    end

    # Moves every point to the middle of its cell, several times over (Lloyd's method).
    def relax(pts, outline, iterations, strength = 1.0)
      iterations.times do
        found, = cells(pts, outline)
        pts = pts.each_with_index.map do |p, i|
          next p unless found[i]

          c = Poly.centroid_2d(found[i])
          next p unless Poly.inside_2d?(outline, *c)

          [p[0] + ((c[0] - p[0]) * strength), p[1] + ((c[1] - p[1]) * strength)]
        end
      end
      pts
    end
  end
end
