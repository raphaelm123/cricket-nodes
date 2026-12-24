# frozen_string_literal: true

module Cricket
  # Fills outlines with triangles, and joins loose points into a Delaunay mesh.
  module Triangulate
    MANY = 8 # holes; from here on a grid finds what lies near

    # Squares over a flat area, each with what lies in it.
    class Cells
      def initialize(xy, count)
        xs, ys = xy.map { |q| q[0] }.minmax, xy.map { |q| q[1] }.minmax
        @x = xs[0]
        @y = ys[0]
        wide, high = xs[1] - xs[0], ys[1] - ys[0]
        @size = [Math.sqrt([wide * high, 1e-12].max / count) * 1.5, [wide, high].max / 1000.0, 1e-9].max
        @in = {}
      end

      attr_reader :size

      def at(x, y) = [((x - @x) / @size).floor, ((y - @y) / @size).floor]
      def [](col, row) = @in[(col * 1_000_003) + row]
      def add(col, row, item) = ((@in[(col * 1_000_003) + row] ||= {})[item] = true)
      def drop(col, row, item) = @in[(col * 1_000_003) + row]&.delete(item)
    end

    # Cuts a slit from the outline to every hole, like join_holes, for outlines with many holes.
    class Slits
      def initialize(ring, loops, xy)
        @xy = xy
        @loops = loops.map { |l| l.rotate(l.each_index.max_by { |i| xy[l[i]] }) }.sort_by { |l| xy[l[0]] }.reverse
        count = ring.size + loops.sum(&:size)
        @corners = Cells.new(xy, count)
        @edges = Cells.new(xy, count)
        @long = []
        # The ring as a chain: which corner, and what comes before and after.
        @id = ring.dup
        @nxt = ring.each_index.map { |i| (i + 1) % ring.size }
        @prv = ring.each_index.map { |i| (i - 1) % ring.size }
        ring.each_index { |i| @corners.add(*@corners.at(*xy[ring[i]]), i) }
        [ring, *loops].each { |l| l.each_index { |i| edge(l[i - 1], l[i]) } }
      end

      def ring
        @loops.each { |l| tie(l) }
        out = [@id[0]]
        i = 0
        out << @id[i] until (i = @nxt[i]).zero?
        out
      end

      def edge(a, b)
        c0, r0 = @edges.at(*@xy[a].zip(@xy[b]).map(&:min))
        c1, r1 = @edges.at(*@xy[a].zip(@xy[b]).map(&:max))
        return @long << [a, b] if (c1 - c0 + 1) * (r1 - r0 + 1) > 400

        (c0..c1).each { |c| (r0..r1).each { |r| @edges.add(c, r, [a, b]) } }
      end

      def tie(hole)
        at = nearest(hole[0])
        first = @id.size
        ids = hole + [hole[0], @id[at]] # round the hole, back to its start and back to the ring
        after = @nxt[at]
        ids.each_with_index do |v, k|
          @id << v
          @prv << (k.zero? ? at : first + k - 1)
          @nxt << (k == ids.size - 1 ? after : first + k + 1)
          @corners.add(*@corners.at(*@xy[v]), first + k)
        end
        @nxt[at] = first
        @prv[after] = @id.size - 1
        edge(@id[at], hole[0])
      end

      # The nearest corner of the ring that can see this one.
      def nearest(v)
        x, y = @xy[v]
        col, row = @corners.at(x, y)
        found = []
        done = nil
        reach = 0
        waiting = @id.size
        loop do
          around(col, row, reach) { |i| found << [((@xy[@id[i]][0] - x)**2) + ((@xy[@id[i]][1] - y)**2), i] }
          sure = (reach * @corners.size)**2 # nothing nearer than this can turn up any more
          now, found = found.partition { |d, _| d <= sure }
          waiting -= now.size
          now.sort.each { |_, i| done ||= i; return i if sees?(i, v) }
          return done if waiting.zero?

          reach += 1
        end
      end

      def around(col, row, reach, &)
        (-reach..reach).each do |c|
          (c.abs == reach ? (-reach..reach) : [-reach, reach]).each { |r| @corners[col + c, row + r]&.each_key(&) }
        end
      end

      def sees?(i, b)
        a = @id[i]
        p, n = @id[@prv[i]], @id[@nxt[i]]
        cross = ->(*q) { Triangulate.cross(@xy, *q) }
        ok = cross.(p, a, n) >= 0 ? cross.(p, a, b).positive? && cross.(a, n, b).positive? : !(cross.(p, a, b) <= 0 && cross.(a, n, b) <= 0)
        return false unless ok

        pa, pb = @xy[a], @xy[b]
        hit = ->((c, d)) { c != a && d != a && c != b && d != b && @xy[c] != pa && @xy[d] != pa && Poly.segments_cross?(pa, pb, @xy[c], @xy[d]) }
        return false if @long.any?(&hit)

        c0, r0 = @edges.at(*pa.zip(pb).map(&:min))
        c1, r1 = @edges.at(*pa.zip(pb).map(&:max))
        (c0..c1).none? { |c| (r0..r1).any? { |r| @edges[c, r]&.each_key&.any?(&hit) } }
      end
    end

    module_function

    # Splits a four-cornered face along its better diagonal.
    def quad(f, verts)
      a, b, c, d = f.map { |i| verts[i] }
      ac = c - a
      n1 = (b - a).cross(ac)
      n2 = ac.cross(d - a)
      bd = d - b
      m1 = (c - b).cross(bd)
      m2 = bd.cross(a - b)
      ok1 = n1.dot(n2).positive?
      ok2 = m1.dot(m2).positive?
      first = ok1 == ok2 ? ac.length2 <= bd.length2 * 1.000001 : ok1
      first ? [[f[0], f[1], f[2]], [f[0], f[2], f[3]]] : [[f[1], f[2], f[3]], [f[1], f[3], f[0]]]
    end

    # Triangles facing the same way as the loop. Indices count through the outline, then each hole.
    def loop3d(pts, holes = [])
      fr = Poly.frame(pts)
      polygon(Poly.to_2d(pts, fr), holes.map { |h| Poly.to_2d(h, fr) })
    end

    # Ear clipping. Every outline edge ends up in exactly one triangle, so neighbours still match.
    # poly must run anticlockwise and holes clockwise; they are turned round here when they do not.
    def polygon(poly, holes = [])
      xy = poly + holes.flatten(1)
      ring = (0...poly.size).to_a
      flipped = Poly.area_2d(poly).negative?
      ring.reverse! if flipped
      o = poly.size
      loops = holes.map do |h|
        l = (o...(o + h.size)).to_a
        o += h.size
        Poly.area_2d(h).positive? ? l.reverse : l
      end
      ring = loops.size > MANY ? Slits.new(ring, loops, xy).ring : join_holes(ring, loops, xy) unless loops.empty?
      tris = clip(ring, xy)
      flipped ? tris.map(&:reverse) : tris
    end

    def cross(xy, a, b, c)
      pa = xy[a]
      pb = xy[b]
      pc = xy[c]
      ((pb[0] - pa[0]) * (pc[1] - pa[1])) - ((pb[1] - pa[1]) * (pc[0] - pa[0]))
    end

    # Cuts a slit from the outline to every hole, rightmost hole first.
    def join_holes(ring, loops, xy)
      waiting = loops.map { |l| l.rotate(l.each_index.max_by { |i| xy[l[i]] }) }.sort_by { |l| xy[l[0]] }.reverse
      waiting.each_with_index do |hole, hi|
        later = waiting[(hi + 1)..]
        m = xy[hole[0]]
        near = ring.each_index.sort_by { |i| ((xy[ring[i]][0] - m[0])**2) + ((xy[ring[i]][1] - m[1])**2) }
        at = near.find { |i| sees?(ring, i, hole, xy, later) } || near.first
        ring = ring[0..at] + hole + [hole[0]] + ring[at..]
      end
      ring
    end

    def sees?(ring, i, hole, xy, others)
      a = ring[i]
      b = hole[0]
      # The slit must leave the corner on the inside.
      p = ring[i - 1]
      n = ring[(i + 1) % ring.size]
      ok = if cross(xy, p, a, n) >= 0
             cross(xy, p, a, b).positive? && cross(xy, a, n, b).positive?
           else
             !(cross(xy, p, a, b) <= 0 && cross(xy, a, n, b) <= 0)
           end
      return false unless ok

      [ring, hole, *others].each do |l|
        c = l[-1]
        l.each do |d|
          if c != a && d != a && c != b && d != b && xy[c] != xy[a] && xy[d] != xy[a] &&
             Poly.segments_cross?(xy[a], xy[b], xy[c], xy[d])
            return false
          end

          c = d
        end
      end
      true
    end

    def clip(ring, xy)
      n = ring.size
      return [] if n < 3
      return [ring] if n == 3

      nxt = Array.new(n) { |i| (i + 1) % n }
      prv = Array.new(n) { |i| (i - 1) % n }
      size = Math.sqrt(Poly.area_2d(ring.map { |i| xy[i] }).abs)
      tiny = 1e-12 * size * size
      # Only corners that bend inwards (or not at all) can lie inside an ear.
      blunt = {}
      n.times { |i| blunt[i] = true if cross(xy, ring[prv[i]], ring[i], ring[nxt[i]]) <= tiny }
      cells = nil
      if blunt.size > 300
        cells = Cells.new(ring.map { |v| xy[v] }, blunt.size)
        blunt.each_key { |k| cells.add(*cells.at(*xy[ring[k]]), k) }
      end
      tris = []
      left = n
      i = 0
      tried = 0
      strict = true
      while left > 3
        a = prv[i]
        c = nxt[i]
        if ear?(ring, xy, a, i, c, blunt, tiny, strict, cells)
          tris << [ring[a], ring[i], ring[c]]
          nxt[a] = c
          prv[c] = a
          cells&.drop(*cells.at(*xy[ring[i]]), i) if blunt.delete(i)
          [a, c].each do |k|
            if cross(xy, ring[prv[k]], ring[k], ring[nxt[k]]) <= tiny
              cells&.add(*cells.at(*xy[ring[k]]), k) unless blunt[k]
              blunt[k] = true
            elsif blunt.delete(k)
              cells&.drop(*cells.at(*xy[ring[k]]), k)
            end
          end
          left -= 1
          i = nxt[c]
          tried = 0
          strict = true
        else
          i = c
          tried += 1
          if tried > left
            break unless strict

            strict = false # a damaged outline: take any corner that turns the right way
            tried = 0
          end
        end
      end
      if left == 3
        tris << [ring[prv[i]], ring[i], ring[nxt[i]]]
      else
        first = i
        k = nxt[i]
        while nxt[k] != first
          tris << [ring[first], ring[k], ring[nxt[k]]]
          k = nxt[k]
        end
      end
      tris
    end

    def ear?(ring, xy, a, b, c, blunt, tiny, strict, cells = nil)
      return false if blunt[b]

      ax, ay = pa = xy[ring[a]]
      bx, by = pb = xy[ring[b]]
      cx, cy = pc = xy[ring[c]]
      return false if ((bx - ax) * (cy - ay)) - ((by - ay) * (cx - ax)) <= tiny
      return true unless strict

      left, right = [ax, bx, cx].minmax
      low, high = [ay, by, cy].minmax
      if cells
        c0, r0 = cells.at(left, low)
        c1, r1 = cells.at(right, high)
        near = (c0..c1).flat_map { |q| (r0..r1).filter_map { |r| cells[q, r]&.keys } }.flatten(1) if (c1 - c0 + 1) * (r1 - r0 + 1) < blunt.size
      end
      (near || blunt.keys).each do |k|
        next if k == a || k == c

        x, y = p = xy[ring[k]]
        next if x < left || x > right || y < low || y > high || p == pa || p == pb || p == pc

        return false if ((bx - ax) * (y - ay)) - ((by - ay) * (x - ax)) >= -tiny &&
                        ((cx - bx) * (y - by)) - ((cy - by) * (x - bx)) >= -tiny &&
                        ((ax - cx) * (y - cy)) - ((ay - cy) * (x - cx)) >= -tiny
      end
      true
    end

    # Delaunay triangles of flat points [[x, y], ...], anticlockwise. Sweeps outwards from the
    # middle, flipping edges as it goes (the method of the Delaunator library).
    def delaunay(xy)
      n = xy.size
      return [] if n < 3

      xs = xy.map { |p| p[0].to_f }
      ys = xy.map { |p| p[1].to_f }
      cx = (xs.min + xs.max) / 2
      cy = (ys.min + ys.max) / 2
      dist = ->(i, x, y) { ((xs[i] - x)**2) + ((ys[i] - y)**2) }
      i0 = (0...n).min_by { |i| dist.(i, cx, cy) }
      i1 = (0...n).min_by { |i| (d = dist.(i, xs[i0], ys[i0])) < 1e-12 ? Float::INFINITY : d }
      best = Float::INFINITY
      i2 = nil
      n.times do |i|
        next if i == i0 || i == i1

        r = circumradius2(xs[i0], ys[i0], xs[i1], ys[i1], xs[i], ys[i])
        i2, best = i, r if r < best
      end
      return [] unless i2

      # Triangles run clockwise while working; they are turned round at the end.
      i1, i2 = i2, i1 if turn(xs[i0], ys[i0], xs[i1], ys[i1], xs[i2], ys[i2]).negative?
      ccx, ccy = circumcentre(xs[i0], ys[i0], xs[i1], ys[i1], xs[i2], ys[i2])
      dists = Array.new(n) { |i| dist.(i, ccx, ccy) }
      ids = (0...n).sort_by { |i| dists[i] }

      hprev = Array.new(n, 0)
      hnext = Array.new(n, 0)
      htri = Array.new(n, 0)
      hsize = Math.sqrt(n).ceil
      hhash = Array.new(hsize, -1)
      key = lambda do |x, y|
        dx = x - ccx
        dy = y - ccy
        s = dx.abs + dy.abs
        p = s.zero? ? 0.0 : dx / s
        (((dy.positive? ? 3 - p : 1 + p) / 4) * hsize).floor % hsize
      end
      start = i0
      hnext[i0] = hprev[i2] = i1
      hnext[i1] = hprev[i0] = i2
      hnext[i2] = hprev[i1] = i0
      htri[i0] = 0
      htri[i1] = 1
      htri[i2] = 2
      [i0, i1, i2].each { |i| hhash[key.(xs[i], ys[i])] = i }
      tris = []
      halves = []
      link = lambda do |a, b|
        halves[a] = b
        halves[b] = a if b != -1
      end
      add = lambda do |a, b, c, x, y, z|
        t = tris.size
        tris << a << b << c
        link.(t, x)
        link.(t + 1, y)
        link.(t + 2, z)
        t
      end
      legalize = lambda do |a|
        stack = []
        ar = 0
        loop do
          b = halves[a]
          a0 = a - (a % 3)
          ar = a0 + ((a + 2) % 3)
          if b == -1
            break if stack.empty?

            a = stack.pop
            next
          end
          b0 = b - (b % 3)
          al = a0 + ((a + 1) % 3)
          bl = b0 + ((b + 2) % 3)
          p0 = tris[ar]
          pr = tris[a]
          pl = tris[al]
          p1 = tris[bl]
          if in_circle?(xs[p0], ys[p0], xs[pr], ys[pr], xs[pl], ys[pl], xs[p1], ys[p1])
            tris[a] = p1
            tris[b] = p0
            hbl = halves[bl]
            if hbl == -1
              e = start
              loop do
                if htri[e] == bl
                  htri[e] = a
                  break
                end
                e = hprev[e]
                break if e == start
              end
            end
            link.(a, hbl)
            link.(b, halves[ar])
            link.(ar, bl)
            stack << (b0 + ((b + 1) % 3))
          else
            break if stack.empty?

            a = stack.pop
          end
        end
        ar
      end

      add.(i0, i1, i2, -1, -1, -1)
      lx = ly = nil
      ids.each do |i|
        x = xs[i]
        y = ys[i]
        next if lx && (x - lx).abs <= 1e-9 && (y - ly).abs <= 1e-9

        lx = x
        ly = y
        next if i == i0 || i == i1 || i == i2

        s = 0
        k = key.(x, y)
        hsize.times do |j|
          s = hhash[(k + j) % hsize]
          break if s != -1 && s != hnext[s]
        end
        s = hprev[s]
        e = s
        q = nil
        until turn(x, y, xs[e], ys[e], xs[q = hnext[e]], ys[q]).negative?
          e = q
          if e == s
            e = -1
            break
          end
        end
        next if e == -1

        t = add.(e, i, hnext[e], -1, -1, htri[e])
        htri[i] = legalize.(t + 2)
        htri[e] = t
        m = hnext[e]
        while turn(x, y, xs[m], ys[m], xs[q = hnext[m]], ys[q]).negative?
          t = add.(m, i, q, htri[i], -1, htri[m])
          htri[i] = legalize.(t + 2)
          hnext[m] = m
          m = q
        end
        if e == s
          while turn(x, y, xs[q = hprev[e]], ys[q], xs[e], ys[e]).negative?
            t = add.(q, i, e, -1, htri[e], htri[q])
            legalize.(t + 2)
            htri[q] = t
            hnext[e] = e
            e = q
          end
        end
        start = hprev[i] = e
        hnext[e] = hprev[m] = i
        hnext[i] = m
        hhash[key.(x, y)] = i
        hhash[key.(xs[e], ys[e])] = e
      end
      out = []
      span2 = ((xs.max - xs.min)**2) + ((ys.max - ys.min)**2)
      tris.each_slice(3) do |a, b, c|
        t = turn(xs[a], ys[a], xs[b], ys[b], xs[c], ys[c])
        next if t.abs < span2 * 1e-12

        out << (t.positive? ? [a, c, b] : [a, b, c])
      end
      out
    end

    # Positive when a, b, c turn clockwise.
    def turn(ax, ay, bx, by, cx, cy) = ((by - ay) * (cx - ax)) - ((bx - ax) * (cy - ay))

    def circumcentre(ax, ay, bx, by, cx, cy)
      dx = bx - ax
      dy = by - ay
      ex = cx - ax
      ey = cy - ay
      bl = (dx * dx) + (dy * dy)
      cl = (ex * ex) + (ey * ey)
      d = 0.5 / ((dx * ey) - (dy * ex))
      [ax + (((ey * bl) - (dy * cl)) * d), ay + (((dx * cl) - (ex * bl)) * d)]
    end

    def circumradius2(ax, ay, bx, by, cx, cy)
      dx = bx - ax
      dy = by - ay
      ex = cx - ax
      ey = cy - ay
      cr = (dx * ey) - (dy * ex)
      return Float::INFINITY if cr.abs < 1e-9

      x, y = circumcentre(ax, ay, bx, by, cx, cy)
      ((x - ax)**2) + ((y - ay)**2)
    end

    def in_circle?(ax, ay, bx, by, cx, cy, px, py)
      dx = ax - px
      dy = ay - py
      ex = bx - px
      ey = by - py
      fx = cx - px
      fy = cy - py
      ap = (dx * dx) + (dy * dy)
      bp = (ex * ex) + (ey * ey)
      cp = (fx * fx) + (fy * fy)
      ((dx * ((ey * cp) - (bp * fy))) - (dy * ((ex * cp) - (bp * fx))) + (ap * ((ex * fy) - (ey * fx)))).negative?
    end
  end
end
