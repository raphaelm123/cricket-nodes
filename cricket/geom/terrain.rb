# frozen_string_literal: true

module Cricket
  # Ground: an open net of triangles in which every place has one height.
  module Terrain
    MOST = 120_000 # triangles

    module_function

    # Net of triangles that can be cut finer without changing its shape. Every cut goes through both
    # neighbours, so it stays free of cracks. Points are numbers in xs, ys, zs.
    class Net
      BIG = 1 << 26
      attr_reader :xs, :ys, :zs, :tris, :tol

      def self.of(mesh)
        raise CricketError, "This ground has #{mesh.faces.size} faces. Use at most #{MOST}" if mesh.faces.size > MOST

        mesh = mesh.weld(0.02) if mesh.verts.size > mesh.faces.size * 1.5 # every face has points of its own
        v = mesh.verts
        plan = lambda do |a, b, c|
          p = v[a]
          ((v[b].x - p.x) * (v[c].y - p.y)) - ((v[b].y - p.y) * (v[c].x - p.x))
        end
        all = mesh.triangles
        up = all.select { |t| plan.(*t) > 1e-6 }
        up = all.filter_map { |t| t.reverse if plan.(*t) < -1e-6 } if up.empty?
        raise CricketError, 'This is no ground: none of its faces can be seen from above' if up.empty?

        ids = {}
        tris = up.map { |t| t.map { |i| ids[i] ||= ids.size } }
        pts = ids.keys.map { |i| v[i] }
        new(pts.map(&:x), pts.map(&:y), pts.map(&:z), tris)
      end

      def initialize(xs, ys, zs, tris)
        @xs = xs
        @ys = ys
        @zs = zs
        @tris = tris
        @fields = [xs, ys, zs]
        @side = {} # a * BIG + b => triangle on the left of a -> b
        @at = Array.new(xs.size)
        tris.each_with_index do |(a, b, c), t|
          @side[(a * BIG) + b] ||= t
          @side[(b * BIG) + c] ||= t
          @side[(c * BIG) + a] ||= t
          @at[a] = @at[b] = @at[c] = t
        end
        @x0, @x1 = xs.minmax
        @y0, @y1 = ys.minmax
        @tol = [[@x1 - @x0, @y1 - @y0].max * 1e-6, 0.03].max
        @last = 0
      end

      def box = [@x0, @x1, @y0, @y1]

      # Numbers per point that are carried along, evenly, when an edge is cut.
      def carry(list) = @fields << list

      def side(a, b) = @side[(a * BIG) + b]

      def turn(a, b, x, y) = ((@xs[b] - @xs[a]) * (y - @ys[a])) - ((@ys[b] - @ys[a]) * (x - @xs[a]))

      # The triangle over [x, y], or nil outside the ground.
      def find(x, y)
        t = @last
        slack = -@tol * @tol * 1e-3
        ((4 * Math.sqrt(@tris.size)) + 50).to_i.times do
          a, b, c = @tris[t]
          to = if turn(a, b, x, y) < slack then side(b, a)
               elsif turn(b, c, x, y) < slack then side(c, b)
               elsif turn(c, a, x, y) < slack then side(a, c)
               else return @last = t
               end
          break unless to

          t = to
        end
        return nil if x < @x0 - @tol || x > @x1 + @tol || y < @y0 - @tol || y > @y1 + @tol

        k = @tris.index { |a, b, c| turn(a, b, x, y) >= slack && turn(b, c, x, y) >= slack && turn(c, a, x, y) >= slack }
        k && (@last = k)
      end

      def height(x, y)
        t = find(x, y) or return nil
        height_in(t, x, y)
      end

      def height_in(t, x, y)
        a, b, c = @tris[t]
        u = turn(b, c, x, y)
        v = turn(c, a, x, y)
        w = turn(a, b, x, y)
        ((@zs[a] * u) + (@zs[b] * v) + (@zs[c] * w)) / (u + v + w)
      end

      # ---- cutting finer -----------------------------------------------------------

      # A point on the net at [x, y], new or already there within `slack`. nil outside.
      def put(x, y, slack = @tol)
        t = find(x, y) or return nil
        ids = @tris[t]
        near = ids.min_by { |i| ((@xs[i] - x)**2) + ((@ys[i] - y)**2) }
        return near if ((@xs[near] - x)**2) + ((@ys[near] - y)**2) <= slack * slack

        [[0, 1], [1, 2], [2, 0]].each do |i, j|
          a = ids[i]
          b = ids[j]
          dx = @xs[b] - @xs[a]
          dy = @ys[b] - @ys[a]
          l2 = (dx * dx) + (dy * dy)
          next if turn(a, b, x, y) > slack * Math.sqrt(l2)

          s = (((x - @xs[a]) * dx) + ((y - @ys[a]) * dy)) / l2
          return cut(a, b, s) if s.between?(0, 1)
        end
        m = add(x, y, height_in(t, x, y))
        a, b, c = ids
        replace(t, a, b, m)
        append(b, c, m)
        append(c, a, m)
        m
      end

      # Cuts the edge a-b at a share s of its length. Gives the new point.
      def cut(a, b, s)
        m = @xs.size
        @fields.each { |f| f << (f[a] + ((f[b] - f[a]) * s)) }
        @at << nil
        t1 = side(a, b)
        t2 = side(b, a)
        halve(t1, a, b, m) if t1
        halve(t2, b, a, m) if t2
        m
      end

      # Every edge along which `list` changes sign is cut where it is 0.
      def cut_at_zero(list)
        tol = @tol
        crossing = []
        each_edge(@tris.reject { |a, b, c| list[a].positive? ? list[b].positive? && list[c].positive? : list[a].negative? && list[b].negative? && list[c].negative? }) do |a, b|
          p = list[a]
          q = list[b]
          next unless (p.positive? && q.negative?) || (p.negative? && q.positive?)

          l = Math.hypot(@xs[b] - @xs[a], @ys[b] - @ys[a])
          s = p / (p - q)
          if s * l < tol then list[a] = 0.0
          elsif (1 - s) * l < tol then list[b] = 0.0
          else crossing << a << b
          end
        end
        crossing.each_slice(2) do |a, b|
          p = list[a]
          q = list[b]
          next unless (p.positive? && q.negative?) || (p.negative? && q.positive?)

          list[cut(a, b, p / (p - q))] = 0.0
        end
      end

      # Cuts edges longer than `limit` in half, longest first, until none is left or the net is full.
      # The block says which edges count.
      # near: numbers of the triangles to look at, all if left out.
      def refine(limit, most, near = nil)
        return if longest <= limit

        6.times do
          long = []
          l2 = limit * limit
          each_edge(near ? @tris.values_at(*near) : @tris) do |a, b|
            d = length2(a, b)
            long << [d, a, b] if d > l2 && yield(a, b)
          end
          return if long.empty?

          count = @tris.size
          long.sort_by! { |d, a, b| [-d, a, b] }
          long.each do |_, a, b|
            return if @tris.size > most

            cut(a, b, 0.5)
          end
          near&.concat((count...@tris.size).to_a)
        end
      end

      # Makes the straight line between two points of the net run along edges. false when it leaves the net.
      # With more slack it may take a point a little beside the line, for fewer thin triangles.
      def join(from, to, slack = @tol)
        cur = from
        4000.times do
          return true if cur == to

          x = @xs[cur]
          y = @ys[cur]
          dx = @xs[to] - x
          dy = @ys[to] - y
          l = Math.hypot(dx, dy)
          dx /= l
          dy /= l
          on = nil
          best = @tol * 1e-3
          pass = nil
          star(cur) do |p, q|
            [p, q].each do |i|
              return true if i == to

              ex = @xs[i] - x
              ey = @ys[i] - y
              along = (ex * dx) + (ey * dy)
              next if along <= best || along > l || ((ex * dy) - (ey * dx)).abs > slack

              on = i
              best = along
            end
            cp = ((@xs[p] - x) * dy) - ((@ys[p] - y) * dx)
            cq = (dx * (@ys[q] - y)) - (dy * (@xs[q] - x))
            pass = [p, q, cp / (cp + cq)] if cp.positive? && cq.positive?
          end
          if on then cur = on
          elsif pass then cur = cut(*pass)
          else return false
          end
        end
        false
      end

      # The other two corners of every triangle round a point.
      def star(v)
        first = t = @at[v]
        loop do
          p, q = others(t, v)
          yield(p, q)
          t = side(v, q)
          return if t == first
          break unless t
        end
        t = first
        loop do
          p, = others(t, v)
          t = side(p, v) or return
          return if t == first

          yield(*others(t, v))
        end
      end

      # Every edge once.
      def each_edge(tris = @tris)
        tris.each do |a, b, c|
          yield(a, b) if a < b || !@side.key?((b * BIG) + a)
          yield(b, c) if b < c || !@side.key?((c * BIG) + b)
          yield(c, a) if c < a || !@side.key?((a * BIG) + c)
        end
      end

      def longest = @longest ||= Math.sqrt(@tris.map { |a, b, c| [length2(a, b), length2(b, c), length2(c, a)].max }.max)
      def length2(a, b) = ((@xs[b] - @xs[a])**2) + ((@ys[b] - @ys[a])**2)

      def plan_area(t)
        a, b, c = @tris[t]
        turn(a, b, @xs[c], @ys[c]) / 2
      end

      def middle(t)
        a, b, c = @tris[t]
        [(@xs[a] + @xs[b] + @xs[c]) / 3, (@ys[a] + @ys[b] + @ys[c]) / 3]
      end

      def mesh(tris = @tris, zs = @zs, soften: 0)
        map = {}
        faces = tris.map { |t| t.map { |i| map[i] ||= map.size } }
        Mesh.new(map.each_key.map { |i| V3.new(@xs[i], @ys[i], zs[i]) }, faces, soften: soften)
      end

      # Directed edges with no triangle on the other side.
      def rim(tris = nil)
        return @side.each_key.filter_map { |k| a, b = k.divmod(BIG); [a, b] unless @side.key?((b * BIG) + a) } unless tris

        have = {}
        tris.each { |a, b, c| have[(a * BIG) + b] = have[(b * BIG) + c] = have[(c * BIG) + a] = true }
        have.each_key.filter_map { |k| a, b = k.divmod(BIG); [a, b] unless have.key?((b * BIG) + a) }
      end

      # Only what lies inside a flat outline, cut exactly along it.
      def trimmed(poly)
        ids = poly.map { |x, y| put(x, y) }
        raise CricketError, 'The outline reaches past the ground' if ids.any?(&:nil?)

        ids.each_with_index { |b, i| join(ids[i - 1], b) || raise(CricketError, 'The outline reaches past the ground') }
        inside = Plan.new(poly)
        kept = @tris.each_index.select { |t| inside.has?(*middle(t)) }.map { |t| @tris[t] }
        raise CricketError, 'The outline is too small for this ground' if kept.empty?

        map = {}
        tris = kept.map { |t| t.map { |i| map[i] ||= map.size } }
        old = map.keys
        Net.new(old.map { |i| @xs[i] }, old.map { |i| @ys[i] }, old.map { |i| @zs[i] }, tris)
      end

      private

      def add(x, y, z)
        @fields.each_with_index { |f, i| f << (i.zero? ? x : (i == 1 ? y : (i == 2 ? z : 0.0))) }
        @at << nil
        @xs.size - 1
      end

      def others(t, v)
        a, b, c = @tris[t]
        if a == v then [b, c]
        elsif b == v then [c, a]
        else [a, b]
        end
      end

      def halve(t, a, b, m)
        x, y, z = @tris[t]
        c = x == a ? z : (y == a ? x : y)
        @side.delete((a * BIG) + b)
        replace(t, a, m, c)
        append(m, b, c)
      end

      def replace(t, a, b, c)
        @tris[t] = [a, b, c]
        @side[(a * BIG) + b] = @side[(b * BIG) + c] = @side[(c * BIG) + a] = t
        @at[a] = @at[b] = @at[c] = t
      end

      def append(a, b, c)
        t = @tris.size
        @tris << nil
        replace(t, a, b, c)
      end
    end

    # A flat outline that is asked many times whether a point lies inside: its sides sorted into bands.
    class Plan
      attr_reader :poly

      def initialize(poly)
        @poly = poly
        @y0, y1 = poly.map(&:last).minmax
        n = (poly.size / 3).clamp(1, 200)
        @step = [(y1 - @y0) / n, 1e-9].max
        @bands = Array.new(n + 1) { [] }
        poly.each_with_index do |b, i|
          a = poly[i - 1]
          lo, hi = [a[1], b[1]].minmax
          (((lo - @y0) / @step).floor..((hi - @y0) / @step).floor).each { |k| @bands[k.clamp(0, n)] << [a[0], a[1], b[0], b[1]] }
        end
        @bands.each(&:uniq!)
      end

      def has?(x, y)
        return false if y < @y0

        inside = false
        @bands[((y - @y0) / @step).floor]&.each do |ax, ay, bx, by|
          inside = !inside if (ay > y) != (by > y) && x < ((ax - bx) * (y - by) / (ay - by)) + bx
        end
        inside
      end
    end

    # The volume above and below 0 of a flat triangle whose corners stand at heights a, b and c. Exact.
    def parts(area, a, b, c)
      whole = area * (a + b + c) / 3
      return [whole, 0.0] if a >= 0 && b >= 0 && c >= 0
      return [0.0, -whole] if a <= 0 && b <= 0 && c <= 0

      # One corner lies on its own side of 0: a small triangle there, the rest on the other side.
      odd, p, q = if (a.positive? && b <= 0 && c <= 0) || (a.negative? && b >= 0 && c >= 0) then [a, b, c]
                  elsif (b.positive? && a <= 0 && c <= 0) || (b.negative? && a >= 0 && c >= 0) then [b, c, a]
                  else [c, a, b]
                  end
      tip = area * odd * (odd / (odd - p)) * (odd / (odd - q)) / 3
      odd.positive? ? [tip, tip - whole] : [whole - tip, -tip]
    end

    # ---- making ground ----------------------------------------------------------------

    # A flat grid of heights, rows[j][i], as a net. Every square is split along its flatter diagonal.
    # drained: water can run from every spot to its lowest neighbour, also across the corner of a square.
    def grid_net(x0, y0, dx, dy, rows, drained: false)
      nx = rows[0].size
      xs = []
      ys = []
      zs = []
      rows.each_with_index do |r, j|
        r.each_with_index do |z, i|
          xs << (x0 + (dx * i))
          ys << (y0 + (dy * j))
          zs << z
        end
      end
      tris = []
      (rows.size - 1).times do |j|
        (nx - 1).times do |i|
          a = (j * nx) + i
          b = a + 1
          c = b + nx
          d = a + nx
          along = drained ? [zs[a], zs[c]].min <= [zs[b], zs[d]].min : (zs[a] - zs[c]).abs <= (zs[b] - zs[d]).abs
          if along then tris << [a, b, c] << [a, c, d]
          else tris << [a, b, d] << [b, c, d]
          end
        end
      end
      Net.new(xs, ys, zs, tris)
    end

    # The outline as clean [x, y] corners, running anticlockwise. Its own heights do not count.
    def flat_outline(curve, what = 'The outline')
      raise CricketError, "#{what} must be a closed curve" unless curve.closed

      pts = curve.points.map { |p| [p.x, p.y] }
      raise CricketError, "#{what} is far too large" if pts.flatten.any? { |v| v.abs > 1e9 }

      size = pts.empty? ? 0 : pts.transpose.map { |l| l.max - l.min }.max
      pts = Poly.clean_2d(pts, [size * 1e-6, 0.03].max)
      raise CricketError, "#{what} needs at least 3 points, seen from above" if pts.size < 3 || Poly.area_2d(pts).abs < 1
      raise CricketError, "#{what} has more than 3000 points" if pts.size > 3000
      raise CricketError, "#{what} crosses itself" if Intersect.crossings(Intersect.segments_of(pts, true), closed: true).any?

      Poly.area_2d(pts).negative? ? pts.reverse : pts
    end

    # Hills from layered noise, as rows of heights from 0 to 1.
    def hill_rows(nx, ny, scale, rough, valleys, plain, seed)
      t = Noise.table(seed)
      gain = 0.22 + (0.4 * rough)
      layers = Array.new(6) { |k| [2**k, gain**k] }.select { |f, _| scale / f > 1.5 }
      layers = [[1, 1.0]] if layers.empty?
      rows = Array.new(ny + 1) do |j|
        Array.new(nx + 1) do |i|
          x = (i / scale) + 0.137
          y = (j / scale) + 0.731
          layers.each_with_index.sum(0.0) { |(f, a), k| Noise.raw((x * f) + (17.31 * k), (y * f) + (5.77 * k), 0.419, t) * a }
        end
      end
      stretch(rows)
      wet = valleys.positive? && nx > 3 && ny > 3
      wear(rows, valleys, scale) if wet
      level_off(rows, plain) if plain.positive?
      fill_pools(rows) if wet
      stretch(rows)
    end

    def stretch(rows)
      lo, hi = rows.flatten.minmax
      rows.each { |r| r.map! { |z| hi - lo < 1e-9 ? 0.0 : (z - lo) / (hi - lo) } }
    end

    # The lowest part of the land becomes a plain that runs smoothly into the hills.
    def level_off(rows, share)
      all = rows.flatten.sort
      at = all[((all.size - 1) * share).round]
      soft = 0.05
      rows.each { |r| r.map! { |z| d = (z - at) / soft; d > 30 ? z - at : soft * Math.log(1 + Math.exp(d)) } }
    end

    # Running water: every spot drains to the edge of the land, and the more water passes, the deeper it cuts.
    def wear(rows, amount, scale)
      ny = rows.size
      nx = rows[0].size
      n = nx * ny
      z = rows.flatten
      high = scale * 0.8
      z.map! { |v| v * high }
      force = 0.02 + (0.1 * amount)
      5.times do
        order, to, far, edge = drains(z, nx)
        water = Array.new(n, 1.0)
        order.reverse_each { |k| water[to[k]] += water[k] if to[k] }
        2.times do
          order.each do |k|
            r = to[k] or next
            f = force * Math.sqrt(water[k]) / far[k]
            lower = (z[k] + (f * z[r])) / (1 + f)
            z[k] = lower if lower < z[k]
          end
        end
        soft = z.dup
        n.times { |k| soft[k] = (z[k] * 0.6) + ((z[k - 1] + z[k + 1] + z[k - nx] + z[k + nx]) * 0.1) unless edge[k] }
        z = soft
      end
      rows.each_index { |j| rows[j] = z[j * nx, nx] }
    end

    # Every spot lies at least a little above the one it drains to.
    def fill_pools(rows)
      nx = rows[0].size
      z = rows.flatten
      order, to, far = drains(z, nx)
      order.each { |k| (r = to[k]) && z[k] = [z[k], z[r] + (far[k] * 1e-5)].max }
      rows.each_index { |j| rows[j] = z[j * nx, nx] }
    end

    # Floods the land from its edge upwards. Gives the spots in that order, where each drains to, how far that is,
    # and which spots are on the edge.
    def drains(z, nx)
      n = z.size
      around = [[1, 1.0], [-1, 1.0], [nx, 1.0], [-nx, 1.0], [nx + 1, 1.41421], [nx - 1, 1.41421], [1 - nx, 1.41421], [-nx - 1, 1.41421]]
      edge = Array.new(n) { |k| i = k % nx; i.zero? || i == nx - 1 || k < nx || k >= n - nx }
      lo, hi = z.minmax
      steps = 2000
      by = hi > lo ? steps / (hi - lo) : 0.0
      shelves = Array.new(steps + 1) { [] }
      seen = edge.dup
      n.times { |k| shelves[((z[k] - lo) * by).to_i] << k if edge[k] }
      to = Array.new(n)
      far = Array.new(n, 1.0)
      order = []
      shelves.each_with_index do |shelf, level|
        i = 0
        while i < shelf.size
          k = shelf[i]
          i += 1
          order << k
          around.each do |d, l|
            m = k + d
            next if m.negative? || m >= n || seen[m] || (edge[k] && edge[m])

            seen[m] = true
            to[m] = k
            far[m] = l
            s = ((z[m] - lo) * by).to_i
            shelves[s > level ? s : level] << m
          end
        end
      end
      [order, to, far, edge]
    end

    # Smoothest ground through loose heights [[x, y, z], ...], as rows on a grid: bends as little as it can,
    # first on a wide grid and then on finer ones.
    def smooth_rows(data, x0, y0, nx, ny, step)
      k = 1
      k *= 2 while [nx, ny].max / k > 8
      rows = nil
      while k >= 1
        mx = (nx / k.to_f).ceil
        my = (ny / k.to_f).ceil
        s = step * k
        spots = data.group_by { |x, y, _| [((x - x0) / s).floor.clamp(0, mx - 1), ((y - y0) / s).floor.clamp(0, my - 1)] }.map do |(i, j), l|
          c = l.size.to_f
          u = (l.sum { |p| p[0] } / c - x0) / s - i
          v = (l.sum { |p| p[1] } / c - y0) / s - j
          [i, j, (1 - u) * (1 - v), u * (1 - v), (1 - u) * v, u * v, l.sum { |p| p[2] } / c]
        end
        rows = rows ? finer(rows, mx, my) : first_guess(spots, mx, my)
        (20_000 / (rows.size * rows[0].size)).clamp(12, 250).times { relax(rows, spots) }
        k /= 2
      end
      rows
    end

    # A flat plane through the middle of the heights.
    def first_guess(spots, mx, my)
      pts = spots.map { |i, j, _, b, c, d, z| [i + b + d, j + c + d, z] }
      n = pts.size.to_f
      ax, ay, az = pts.transpose.map { |l| l.sum / n }
      xx = yy = xy = xz = yz = 0.0
      pts.each do |x, y, z|
        x -= ax
        y -= ay
        z -= az
        xx += x * x
        yy += y * y
        xy += x * y
        xz += x * z
        yz += y * z
      end
      det = (xx * yy) - (xy * xy)
      a, b = det > 1e-6 * ((xx + yy)**2) ? [((xz * yy) - (yz * xy)) / det, ((yz * xx) - (xz * xy)) / det] : [0.0, 0.0]
      Array.new(my + 1) { |j| Array.new(mx + 1) { |i| az + (a * (i - ax)) + (b * (j - ay)) } }
    end

    def finer(rows, mx, my)
      Array.new(my + 1) do |j|
        a = rows[j / 2]
        b = j.odd? ? rows[(j / 2) + 1] : a
        Array.new(mx + 1) do |i|
          h = i / 2
          i.odd? ? (a[h] + a[h + 1] + b[h] + b[h + 1]) / 4 : (a[h] + b[h]) / 2
        end
      end
    end

    def relax(rows, spots)
      bend = off_level(rows)
      twist = off_level(bend)
      # Mostly the least bending, with a little pull so that the land stays calm where nothing is known.
      # With more than 0.45 the heights would swing up.
      rows.each_with_index do |r, j|
        c = bend[j]
        q = twist[j]
        i = r.size
        r[i] += (0.06 * c[i]) - (0.42 * q[i]) while (i -= 1) >= 0
      end
      spots.each do |i, j, a, b, c, d, z|
        r = rows[j]
        q = rows[j + 1]
        off = (z - ((r[i] * a) + (r[i + 1] * b) + (q[i] * c) + (q[i + 1] * d))) / ((a * a) + (b * b) + (c * c) + (d * d))
        r[i] += off * a
        r[i + 1] += off * b
        q[i] += off * c
        q[i + 1] += off * d
      end
    end

    # How far the mean of the neighbours lies above every spot. Along the edge the land goes straight on.
    def off_level(rows)
      last = rows[0].size - 1
      rows.each_with_index.map do |r, j|
        up = rows[j + 1]
        down = rows[j - 1] if j.positive?
        out = Array.new(last + 1, 0.0)
        i = 1
        if up && down
          [0, last].each { |k| out[k] = ((up[k] + down[k]) * 0.25) - (r[k] * 0.5) }
          while i < last
            out[i] = ((r[i - 1] + r[i + 1] + up[i] + down[i]) * 0.25) - r[i]
            i += 1
          end
        else
          while i < last
            out[i] = ((r[i - 1] + r[i + 1]) * 0.25) - (r[i] * 0.5)
            i += 1
          end
        end
        out
      end
    end

    # Ground through points and along contour lines. step: size of the triangles between them.
    # smooth: hilltops and valleys between the lines are rounded; otherwise straight triangles from line to line.
    def through(points, lines, outline, step, smooth)
      pts = points.map { |p| [p.x, p.y, p.z] }
      raw = pts + lines.flat_map { |c| c.points.map { |p| [p.x, p.y, p.z] } }
      raise CricketError, 'Give at least 3 points, or some contour lines' if raw.size < 3
      raise CricketError, 'The points are too far apart to use' if raw.flatten.any? { |v| v.abs > 1e9 }

      x0, x1, y0, y1 = Fabrication.box_of(raw.map { |p| p.first(2) } + (outline || []))
      size = [x1 - x0, y1 - y0].max
      raise CricketError, 'The points lie in one line, seen from above' if [x1 - x0, y1 - y0].min < size * 1e-6 || size < 1

      step = size / 60 unless step.positive?
      step = [step, size / 100].max
      lines.each do |c|
        c.points.each_with_index do |b, i|
          next if i.zero? && !c.closed

          a = c.points[i - 1]
          n = (Math.hypot(b.x - a.x, b.y - a.y) / step).floor
          (1..n).each { |k| p = a.lerp(b, k / (n + 1.0)); pts << [p.x, p.y, p.z] }
          pts << [b.x, b.y, b.z]
        end
        pts << [c.points[0].x, c.points[0].y, c.points[0].z] unless c.closed
      end
      raise CricketError, "These are #{pts.size} points. Use at most 60000" if pts.size > 60_000

      # Of points on the same spot the first counts.
      tiny = [size * 1e-6, 0.03].max * 4
      seen = {}
      pts = pts.select { |x, y, _| k = [(x / tiny).round, (y / tiny).round]; !seen.key?(k) && (seen[k] = true) }
      # Only as large a part as is needed, a little wider than the outline.
      if smooth || outline
        gx = x0 - (step * 1.31)
        gy = y0 - (step * 1.27)
        nx = ((x1 + (step * 1.31) - gx) / step).ceil
        ny = ((y1 + (step * 1.27) - gy) / step).ceil
        rows = smooth_rows(pts, gx, gy, nx, ny, step)
        near = {}
        pts.each { |x, y, _| near[[((x - gx) / step).round, ((y - gy) / step).round]] = true }
        hull = Fabrication.hull_2d(pts.map { |x, y, _| [x, y] })
        rows.each_with_index do |r, j|
          r.each_with_index do |z, i|
            next if near[[i, j]]

            x = gx + (i * step)
            y = gy + (j * step)
            known = Poly.inside_2d?(hull, x, y)
            next if outline ? known && !smooth : !known || Poly.distance_2d(hull, x, y) < step * 0.4

            pts << [x, y, z]
          end
        end
      end
      tris = Triangulate.delaunay(pts)
      raise CricketError, 'The points lie in one line, seen from above' if tris.empty?

      net = Net.new(pts.map { |p| p[0].to_f }, pts.map { |p| p[1].to_f }, pts.map { |p| p[2].to_f }, tris)
      outline ? net.trimmed(outline) : net
    end

    # ---- block and layers ----------------------------------------------------------------

    # Solid with this ground on top and a flat bottom at height `low`.
    def block(net, low)
      n = net.xs.size
      verts = Array.new(n) { |i| V3.new(net.xs[i], net.ys[i], net.zs[i]) }
      at = ->(i) { [net.xs[i], net.ys[i]] }
      rim = net.rim
      down = {}
      rim.each { |a, _| down[a] ||= (verts << V3.new(net.xs[a], net.ys[a], low)).size - 1 }
      rim.each { |_, b| down[b] ||= (verts << V3.new(net.xs[b], net.ys[b], low)).size - 1 }
      faces = net.tris.dup
      rim.each { |a, b| faces << [b, a, down[a], down[b]] }
      holes = {}
      Fabrication.group(Fabrication.loops(rim, at), at).each do |outer, inner|
        holes[faces.size] = inner.map { |l| l.reverse.map { |i| down[i] } } if inner.any?
        faces << outer.reverse.map { |i| down[i] }
      end
      Mesh.new(verts, faces, holes: holes, soften: 45)
    end

    # The part of the ground at or above a height, seen from above: [[outline, [holes]], ...] of [x, y] loops.
    # `spans` are the triangles that cross this height.
    def above(net, rim, spans, level)
      edges = []
      zs = net.zs
      at = {}
      name = lambda do |a, b|
        a, b = b, a if a > b
        k = (a * Net::BIG) + b
        at[k] ||= begin
          # A little beside the corners: at a corner exactly at this height the outline would touch itself.
          free = [0.2 / Math.sqrt(net.length2(a, b)), 0.5].min
          s = ((level - zs[a]) / (zs[b] - zs[a])).clamp(free, 1 - free)
          [net.xs[a] + ((net.xs[b] - net.xs[a]) * s), net.ys[a] + ((net.ys[b] - net.ys[a]) * s)]
        end
        k
      end
      own = lambda do |i|
        at[-1 - i] ||= [net.xs[i], net.ys[i]]
        -1 - i
      end
      rim.each do |a, b|
        if zs[a] >= level
          edges << (zs[b] >= level ? [own.(a), own.(b)] : [own.(a), name.(a, b)])
        elsif zs[b] >= level then edges << [name.(a, b), own.(b)]
        end
      end
      spans.each do |a, b, c|
        ia = zs[a] >= level
        ib = zs[b] >= level
        ic = zs[c] >= level
        if ib == ic then p, q, r, up = a, b, c, ia
        elsif ia == ic then p, q, r, up = b, c, a, ib
        else p, q, r, up = c, a, b, ic
        end
        edges << (up ? [name.(p, q), name.(p, r)] : [name.(p, r), name.(p, q)])
      end
      edges.reject! { |a, b| a == b }
      loops = Fabrication.loops(edges, at).select { |l| l.size > 2 }
      Fabrication.group(loops, at).filter_map do |outer, holes|
        o = Poly.clean_2d(outer.map { |i| at[i] }, 0.05)
        next if o.size < 3 || Poly.area_2d(o) < 1

        [o, holes.map { |h| Poly.clean_2d(h.map { |i| at[i] }, 0.05) }.select { |h| h.size > 2 && Poly.area_2d(h) < -1 }]
      end
    end

    # Triangles that cross each of the evenly spaced heights from + k * gap.
    def spans(net, from, gap, count)
      out = Array.new(count) { [] }
      net.tris.each do |t|
        lo, hi = t.map { |i| net.zs[i] }.minmax
        k = [((lo - from) / gap).floor, 0].max
        k += 1 while from + (k * gap) <= lo
        while k < count && from + (k * gap) <= hi
          out[k] << t
          k += 1
        end
      end
      out
    end

    # ---- water -----------------------------------------------------------------------------

    # The way water takes from a place: straight down the slope of every triangle, and along the valleys between them.
    # Gives [points, whether it ends in a hollow].
    def water(net, x, y)
      t = net.find(x, y) or return nil
      xs = net.xs
      ys = net.ys
      zs = net.zs
      path = [V3.new(x, y, net.height_in(t, x, y))]
      from = nil # the edge or corner we stand on
      50_000.times do
        if from.is_a?(Integer)
          kind, a, b, s = leave_corner(net, from)
          return [path, !on_rim?(net, from)] unless kind

          if kind == :corner then from = a
          else
            p = cut_point(net, a, b, s)
            path << p
            t = net.side(b, a) or return [path, false]
            from = [b, a, 1 - s]
            next
          end
        else
          gx, gy = slope_of(net, t)
          if from && !flows_in?(net, from[0], from[1], gx, gy)
            # Both sides fall towards this edge: follow it down.
            a, b = from
            from = zs[a] < zs[b] ? a : b
            return [path, true] if (zs[a] - zs[b]).abs < 1e-9
          elsif (gx * gx) + (gy * gy) < 1e-16 then return [path, true]
          else
            a, b, s = way_out(net, t, path[-1].x, path[-1].y, -gx, -gy, from)
            return [path, true] unless a

            path << cut_point(net, a, b, s)
            t = net.side(b, a) or return [path, false]
            if s < 1e-6 then from = a
            elsif s > 1 - 1e-6 then from = b
            else from = [b, a, 1 - s]
            end
            next unless from.is_a?(Integer)
          end
        end
        q = V3.new(xs[from], ys[from], zs[from])
        path[-1].distance(q) < 1e-6 ? path[-1] = q : path << q
      end
      [path, false]
    end

    def cut_point(net, a, b, s)
      V3.new(net.xs[a] + ((net.xs[b] - net.xs[a]) * s), net.ys[a] + ((net.ys[b] - net.ys[a]) * s), net.zs[a] + ((net.zs[b] - net.zs[a]) * s))
    end

    def on_rim?(net, v)
      net.star(v) { |p, q| return true if !net.side(v, q) || !net.side(p, v) }
      false
    end

    # How fast a triangle climbs along x and y.
    def slope_of(net, t)
      a, b, c = net.tris[t]
      ux = net.xs[b] - net.xs[a]
      uy = net.ys[b] - net.ys[a]
      uz = net.zs[b] - net.zs[a]
      vx = net.xs[c] - net.xs[a]
      vy = net.ys[c] - net.ys[a]
      vz = net.zs[c] - net.zs[a]
      d = (ux * vy) - (uy * vx)
      [((uz * vy) - (vz * uy)) / d, ((vz * ux) - (uz * vx)) / d]
    end

    # Does water on edge a -> b run into the triangle on its left?
    def flows_in?(net, a, b, gx, gy)
      ex = net.xs[b] - net.xs[a]
      ey = net.ys[b] - net.ys[a]
      (ex * -gy) - (ey * -gx) > 1e-12 * Math.hypot(ex, ey) * Math.hypot(gx, gy)
    end

    # Where a line through a triangle leaves it: [a, b, share along a -> b].
    def way_out(net, t, x, y, dx, dy, from)
      ids = net.tris[t]
      best = nil
      3.times do |i|
        a = ids[i]
        b = ids[(i + 1) % 3]
        next if from && from[0] == a && from[1] == b

        ex = net.xs[b] - net.xs[a]
        ey = net.ys[b] - net.ys[a]
        den = (dx * ey) - (dy * ex)
        next if den <= 0 # we would come in here, not go out

        far = (((net.xs[a] - x) * ey) - ((net.ys[a] - y) * ex)) / den
        s = (((net.xs[a] - x) * dy) - ((net.ys[a] - y) * dx)) / den
        best = [far, a, b, s.clamp(0.0, 1.0)] if best.nil? || far < best[0]
      end
      best && best.drop(1)
    end

    # The steepest way down from a corner: into a triangle or along an edge.
    def leave_corner(net, v)
      best = 1e-9
      out = nil
      net.star(v) do |p, q|
        [p, q].each do |w|
          l = Math.hypot(net.xs[w] - net.xs[v], net.ys[w] - net.ys[v])
          fall = (net.zs[v] - net.zs[w]) / l
          best, out = fall, [:corner, w] if fall > best * (1 + 1e-9)
        end
        t = net.side(v, p)
        gx, gy = slope_of(net, t)
        fall = Math.hypot(gx, gy)
        next if fall <= best * (1 + 1e-9)

        cp = ((net.xs[p] - net.xs[v]) * -gy) - ((net.ys[p] - net.ys[v]) * -gx)
        cq = (-gx * (net.ys[q] - net.ys[v])) - (-gy * (net.xs[q] - net.xs[v]))
        best, out = fall, [:edge, p, q, cp / (cp + cq)] if cp.positive? && cq.positive?
      end
      out
    end

    # ---- pads and roads -----------------------------------------------------------------------

    # Flat pads and roads pressed into the ground. Next to them the new ground lies as close to the old as the
    # side slope allows: between a slope that falls away from the pad and one that climbs from it.
    class Earthworks
      Pad = Struct.new(:poly, :plan, :box, :height, :number)
      Leg = Struct.new(:ax, :ay, :az, :bx, :by, :bz) # a straight piece of a road
      FULL = 90_000 # triangles
      attr_reader :net, :pads, :roads, :steepest, :notes

      # pads: [[outline, height or nil]]. roads: lists of V3. drawn: roads keep their own heights.
      def initialize(net, pads, roads, width, slope, climb, drawn)
        @net = net
        @half = width / 2.0
        @tan = Math.tan(slope * Math::PI / 180)
        @climb = climb / 100.0
        @drawn = drawn
        @notes = []
        @steepest = 0.0
        @tight = 0 # points on banks that are clearly steeper than asked
        x0, x1, y0, y1 = net.box
        @size = [x1 - x0, y1 - y0].max
        @pads = pads.each_with_index.filter_map { |(poly, h), i| lay_out(poly, h, i) }
        @fine = limit
        @legs = []
        @pads.each { |p| balance(p) unless p.height }
        @roads = roads.each_with_index.filter_map { |r, i| road(r, i) }
        shape
      end

      # New heights of all points, and per triangle: number of the pad, :road, :bank or nil.
      attr_reader :heights, :kinds

      def squeezed? = @tight > @low.size / 300

      # [cut, fill, change of every triangle], in cubic mm and mm.
      def volumes
        cut = fill = 0.0
        change = @net.tris.each_index.map do |t|
          d = @net.tris[t].map { |i| @heights[i] - @net.zs[i] }
          up, down = Terrain.parts(@net.plan_area(t), *d)
          fill += up
          cut += down
          d.sum / 3
        end
        [cut, fill, change]
      end

      private

      def lay_out(poly, height, i)
        ids = poly.map { |x, y| @net.put(x, y) }
        if ids.any?(&:nil?) || !ids.each_with_index.all? { |b, k| @net.join(ids[k - 1], b) }
          @notes << "Pad #{i + 1} reaches past the edge of the ground and is left out"
          return nil
        end
        Pad.new(poly, Plan.new(poly), Fabrication.box_of(poly), height, i)
      end

      # Edges near the pads are made at most this long.
      def limit = [[*@pads.map { |p| [p.box[1] - p.box[0], p.box[3] - p.box[2]].min / 4 }, @size].min, @size / 250].max

      # The height at which a pad needs no earth from elsewhere, with its slopes, as if it were the only one.
      def balance(pad)
        pad.height = level_ground(pad)
        gap = nil
        4.times do
          count = @net.tris.size
          gap = away(pad)
          moved = ->(k) { off_by(pad.height, gap[k], @net.zs[k]) }
          make_finer(gap, &moved)
          round_corners([pad], gap.size, moved)
          gap = away(pad) if @net.tris.size > count
          pad.height = no_earth_left(gap)
          break if @net.tris.size == count
        end
      end

      def level_ground(pad)
        area = sum = 0.0
        @net.tris.each_index do |t|
          next unless pad.plan.has?(*@net.middle(t))

          a = @net.plan_area(t)
          area += a
          sum += a * @net.tris[t].sum { |i| @net.zs[i] } / 3
        end
        area.positive? ? sum / area : @net.height(*pad.poly[0])
      end

      # Distance of every point to a pad, or something larger than its banks can reach.
      def away(pad)
        lo, hi = @net.zs.minmax
        reach = (((hi - lo) / @tan) + @net.longest)**2
        Array.new(@net.xs.size) do |k|
          x = @net.xs[k]
          y = @net.ys[k]
          past_box(pad, x, y) > reach ? 1e15 : from_pad(pad, x, y)
        end
      end

      # Distance to a pad, 0 on it.
      def from_pad(pad, x, y)
        b = pad.box
        inside = x >= b[0] && x <= b[1] && y >= b[2] && y <= b[3] && pad.plan.has?(x, y)
        d = inside ? 0.0 : Poly.distance_2d(pad.poly, x, y)
        d < @net.tol * 2 ? 0.0 : d
      end

      # The height for which earth_for is 0, closed in on from both sides.
      def no_earth_left(gap)
        lo, hi = @net.zs.minmax
        near = @net.tris.filter_map do |t|
          next unless t.any? { |k| gap[k] * @tan < hi - lo }

          top = t.map { |k| @net.zs[k] + (gap[k] * @tan) }
          bottom = t.map { |k| @net.zs[k] - (gap[k] * @tan) }
          a, b, c = t
          [@net.turn(a, b, @net.xs[c], @net.ys[c]) / 2, top, bottom, top.min, bottom.max]
        end
        less = earth_for(near, lo)
        more = earth_for(near, hi)
        side = 0
        60.times do
          return (lo + hi) / 2 if hi - lo < 1e-6 || more - less < 1e-9

          z = (((lo * more) - (hi * less)) / (more - less)).clamp(lo, hi)
          e = earth_for(near, z)
          return z if e.abs < 1

          if e.positive?
            hi = z
            more = e
            less /= 2 if side == 1
            side = 1
          else
            lo = z
            less = e
            more /= 2 if side == -1
            side = -1
          end
        end
        (lo + hi) / 2
      end

      # Earth to bring in, less the earth dug away.
      def earth_for(near, height)
        near.sum(0.0) do |area, top, bottom, lowest, highest|
          (height > lowest ? Terrain.parts(area, height - top[0], height - top[1], height - top[2])[0] : 0) -
            (height < highest ? Terrain.parts(area, bottom[0] - height, bottom[1] - height, bottom[2] - height)[0] : 0)
        end
      end

      def off_by(height, gap, z) = (height - z).abs > gap * @tan

      def make_finer(gap, long = @fine)
        busy = {}
        known = ->(k) { k < gap.size && (busy.key?(k) ? busy[k] : busy[k] = yield(k)) }
        @net.refine(long, FULL) { |a, b| known.(a) || known.(b) }
      end

      # Banks are round at the corners of a pad. Edges that cut off much of the curve are split.
      def round_corners(pads, known, moved)
        done = {}
        far = [@net.longest, @fine].min * 3
        near = @net.tris.each_index.select do |t|
          i = @net.tris[t][0]
          pads.any? { |p| past_box(p, @net.xs[i], @net.ys[i]) < far * far }
        end
        @net.refine(@fine / 4, FULL, near) do |a, b|
          next unless a < known && b < known && (moved.(a) || moved.(b))
          next if done[k = (a * Net::BIG) + b]

          done[k] = true
          ax = @net.xs[a]
          ay = @net.ys[a]
          bx = @net.xs[b]
          by = @net.ys[b]
          x = (ax + bx) / 2
          y = (ay + by) / 2
          long = Math.hypot(bx - ax, by - ay)
          pads.any? do |p|
            next if past_box(p, x, y) > (long * 2.5)**2 # the curve is too wide there to matter

            (from_pad(p, ax, ay) + from_pad(p, bx, by)) / 2 - from_pad(p, x, y) > long * 0.06
          end
        end
      end

      # Squared distance to the box around a pad.
      def past_box(pad, x, y)
        x0, x1, y0, y1 = pad.box
        u = x < x0 ? x0 - x : (x > x1 ? x - x1 : 0.0)
        v = y < y0 ? y0 - y : (y > y1 ? y - y1 : 0.0)
        (u * u) + (v * v)
      end

      # ---- roads ----------------------------------------------------------------------------

      # The middle line of a road with its heights, or nil when it does not touch the ground.
      def road(line, number)
        step = [@half, @size / 60].max
        pts = [line[0]]
        line.each_cons(2) do |a, b|
          n = [(Math.hypot(b.x - a.x, b.y - a.y) / step).ceil, 1].max
          (1..n).each { |k| pts << a.lerp(b, k / n.to_f) }
        end
        raise CricketError, "Road #{number + 1} is too long for its width" if pts.size > 5000

        # Only the longest stretch that lies on the ground.
        ground = pts.map { |p| @net.height(p.x, p.y) }
        run = (0...pts.size).slice_when { |a, b| ground[a].nil? != ground[b].nil? }.reject { |r| ground[r[0]].nil? }.max_by(&:size)
        unless run && run.size > 1
          @notes << "Road #{number + 1} does not lie on the ground"
          return nil
        end
        # A road that runs off the land goes on a little, so that it reaches the edge over its whole width.
        off = ->(k) { k.between?(0, pts.size - 1) && ground[k].nil? }
        before = (1..3).map { |k| run[0] - k }.take_while(&off)
        after = (1..3).map { |k| run[-1] + k }.take_while(&off)
        before.each { |k| ground[k] = ground[run[0]] }
        after.each { |k| ground[k] = ground[run[-1]] }
        run = before.reverse + run + after
        pts = pts.values_at(*run)
        # The net gets points along the middle, so that no road slips between them. They need not lie on it exactly.
        slack = [@half * 0.15, @net.longest * 0.1].min
        ids = pts.map { |p| @net.put(p.x, p.y, slack) }.compact
        ids.each_cons(2) { |a, b| @net.join(a, b, slack) }
        far = [0.0]
        pts.each_cons(2) { |a, b| far << (far[-1] + Math.hypot(b.x - a.x, b.y - a.y)) }
        level = @drawn ? pts.map(&:z) : profile(ground.values_at(*run), far, pins(pts), number)
        @steepest = [@steepest, *(1...far.size).map { |k| (level[k] - level[k - 1]).abs / [far[k] - far[k - 1], 1e-6].max }].max
        out = pts.each_index.map { |k| V3.new(pts[k].x, pts[k].y, level[k]) }
        @legs.concat(out.each_cons(2).map { |a, b| Leg.new(a.x, a.y, a.z, b.x, b.y, b.z) })
        on_land(out, before.size, after.size)
      end

      # Without the ends past the edge of the land.
      def on_land(line, before, after)
        ends = [[before - 1, before], [-after, -after - 1]]
        first, last = [before, after].zip(ends).map do |n, (off, on)|
          next if n.zero?

          a = line[on]
          b = line[off]
          20.times { m = a.lerp(b, 0.5); @net.height(m.x, m.y) ? a = m : b = m }
          a
        end
        [first, *line[before, line.size - before - after], last].compact
      end

      # Where a road meets a pad or an earlier road, it has the same height.
      def pins(pts)
        pts.each_with_index.filter_map do |p, k|
          pad = @pads.find { |q| from_pad(q, p.x, p.y) <= @half * 1.05 }
          next [k, pad.height] if pad

          d, z = nearest_leg(@legs, p.x, p.y)
          [k, z] if d && d < @half * 1.05
        end
      end

      # Follows the ground, evened out and never steeper than allowed.
      def profile(ground, far, pins, number)
        n = ground.size
        soft = ground.dup
        reach = @half * 5
        n.times do |k|
          sum = w = 0.0
          [-1, 1].each do |way|
            i = k
            while i >= 0 && i < n && (d = (far[i] - far[k]).abs) < reach
              g = 1 - (d / reach)
              sum += ground[i] * g
              w += g
              i += way
            end
          end
          soft[k] = sum / w
        end
        high = soft.dup
        low = soft.dup
        [(1...n).map { |k| [k, k - 1] }, (n - 2).downto(0).map { |k| [k, k + 1] }].each do |steps|
          steps.each do |k, i|
            rise = @climb * (far[k] - far[i]).abs
            high[k] = [high[k], high[i] + rise].min
            low[k] = [low[k], low[i] - rise].max
          end
        end
        level = Array.new(n) { |k| (high[k] + low[k]) / 2 }
        return level if pins.empty?

        pins.each_cons(2) do |(a, za), (b, zb)|
          next if (za - zb).abs <= (@climb * (far[b] - far[a])) + 1e-6 || b == a + 1

          @notes << "Road #{number + 1} has to climb more steeply than asked to reach the heights at its ends"
          break
        end
        Array.new(n) do |k|
          top = pins.map { |i, z| z + (@climb * (far[k] - far[i]).abs) }.min
          floor = pins.map { |i, z| z - (@climb * (far[k] - far[i]).abs) }.max
          next level[k].clamp(floor, top) if floor <= top

          # Not possible: straight from one fixed height to the next.
          a = pins.reverse_each.find { |i, _| i <= k }
          b = pins.find { |i, _| i >= k }
          next (a || b)[1] if a.nil? || b.nil? || a[0] == b[0]

          a[1] + ((b[1] - a[1]) * (far[k] - far[a[0]]) / (far[b[0]] - far[a[0]]))
        end
      end

      # Distance from a road's middle line and its height there.
      def nearest_leg(legs, x, y)
        best = Float::INFINITY
        z = nil
        legs.each do |l|
          dx = l.bx - l.ax
          dy = l.by - l.ay
          l2 = (dx * dx) + (dy * dy)
          f = l2.zero? ? 0.0 : (((x - l.ax) * dx) + ((y - l.ay) * dy)) / l2
          f = f < 0 ? 0.0 : (f > 1 ? 1.0 : f)
          ex = l.ax + (dx * f) - x
          ey = l.ay + (dy * f) - y
          d = (ex * ex) + (ey * ey)
          best, z = d, l.az + ((l.bz - l.az) * f) if d < best
        end
        [Math.sqrt(best), z] if z
      end

      # ---- the new ground ---------------------------------------------------------------------

      def shape
        tiles
        3.times do
          measure
          count = @net.tris.size
          if @pads.any?
            moved = ->(k) { @low[k] && (@low[k] > @net.zs[k] || @high[k] < @net.zs[k]) }
            make_finer(@low, &moved)
            round_corners(@pads, @low.size, moved)
          end
          make_finer(@rim, [@half, @size / 60].max) { |k| @rim[k] && @rim[k] < @half * 0.2 }
          break if @net.tris.size == count
        end
        measure
        far = @reach * 1e3
        n = @net.xs.size
        rim = Array.new(n) { |k| @rim[k] || far } # below 0 on a road
        @net.carry(rim)
        @net.cut_at_zero(rim)
        measure # the ground bends at the edge of a road, so the points there get their own limits
        n = @net.xs.size
        fill = Array.new(n) { |k| @low[k] ? @low[k] - @net.zs[k] : -far }
        cut = Array.new(n) { |k| @high[k] ? @net.zs[k] - @high[k] : -far }
        [fill, cut].each { |f| @net.carry(f) }
        [fill, cut].each { |f| @net.cut_at_zero(f) }
        @heights = Array.new(@net.xs.size) do |k|
          @net.zs[k] + (fill[k].positive? ? fill[k] : 0) - (cut[k].positive? && fill[k] <= 0 ? cut[k] : 0)
        end
        @kinds = @net.tris.map do |t|
          pad = on_pad(t)
          if pad then pad
          elsif @legs.any? && t.sum { |k| rim[k] }.negative? then :road
          elsif t.any? { |k| fill[k].positive? || cut[k].positive? } then :bank
          end
        end
      end

      def on_pad(t)
        return nil if @pads.empty?

        x = t.sum { |k| @net.xs[k] } / 3
        y = t.sum { |k| @net.ys[k] } / 3
        @pads.find { |p| b = p.box; x >= b[0] && x <= b[1] && y >= b[2] && y <= b[3] && p.plan.has?(x, y) }&.number
      end

      # The land in squares, each with the pads and legs that can reach it.
      def tiles
        x0, x1, y0, y1 = @net.box
        long = @net.longest # cutting only makes edges shorter
        @tile = [@size / 25, long].max
        @nx = ((x1 - x0) / @tile).floor + 1
        @ny = ((y1 - y0) / @tile).floor + 1
        range = Array.new(@nx * @ny)
        @net.zs.each_with_index do |z, i|
          k = tile_of(@net.xs[i], @net.ys[i])
          range[k] = range[k] ? [[range[k][0], z].min, [range[k][1], z].max] : [z, z]
        end
        @reach = [@size, @net.zs.max - @net.zs.min].max + (@pads.map { |p| p.height.abs } + @legs.map { |l| l.az.abs }).max.to_f
        slack = (@tile * 0.71) + (long * 1.5)
        @near = Array.new(@nx * @ny) do |k|
          x = x0 + (((k % @nx) + 0.5) * @tile)
          y = y0 + (((k / @nx) + 0.5) * @tile)
          # Triangles reach into the next square.
          around = [-1, 0, 1].product([-1, 0, 1]).filter_map do |i, j|
            u = (k % @nx) + i
            v = (k / @nx) + j
            range[(v * @nx) + u] if u.between?(0, @nx - 1) && v.between?(0, @ny - 1)
          end
          next [[], []] if around.empty?

          lo = around.map(&:first).min
          hi = around.map(&:last).max
          within = ->(z) { slack + ([(z - lo).abs, (z - hi).abs].max / @tan) }
          pads = @pads.select { |p| (b = p.box) && x > b[0] - (w = within.(p.height)) && x < b[1] + w && y > b[2] - w && y < b[3] + w }
          legs = @legs.select do |l|
            w = within.(l.az) + @half + ((l.bz - l.az).abs / @tan)
            x > [l.ax, l.bx].min - w && x < [l.ax, l.bx].max + w && y > [l.ay, l.by].min - w && y < [l.ay, l.by].max + w
          end
          [pads, legs]
        end
      end

      def tile_of(x, y)
        b = @net.box
        (((y - b[2]) / @tile).floor.clamp(0, @ny - 1) * @nx) + ((x - b[0]) / @tile).floor.clamp(0, @nx - 1)
      end

      # The lowest and highest the new ground may lie at every point (@low, @high), and the distance to
      # the edge of the nearest road (@rim). nil where no work comes near.
      def measure
        @low ||= []
        @high ||= []
        @rim ||= []
        @low.size.upto(@net.xs.size - 1) do |k|
          x = @net.xs[k]
          y = @net.ys[k]
          pads, legs = @near[tile_of(x, y)]
          @low[k], @high[k], @rim[k] = pads.empty? && legs.empty? ? [nil, nil, nil] : room(x, y, pads, legs)
        end
      end

      def room(x, y, pads, legs)
        low = -Float::INFINITY
        high = Float::INFINITY
        a = b = nil # height and distance of what sets each limit
        flat = nil
        pads.each do |p|
          d = from_pad(p, x, y)
          flat ||= p.height if d.zero?
          s = p.height - (d * @tan)
          low, a = s, [p.height, d] if s > low
          s = p.height + (d * @tan)
          high, b = s, [p.height, d] if s < high
        end
        rim = nil
        best = @half
        on = nil
        legs.each do |l|
          dx = l.bx - l.ax
          dy = l.by - l.ay
          l2 = (dx * dx) + (dy * dy)
          f = l2.zero? ? 0.0 : (((x - l.ax) * dx) + ((y - l.ay) * dy)) / l2
          f = f < 0 ? 0.0 : (f > 1 ? 1.0 : f)
          ex = l.ax + (dx * f) - x
          ey = l.ay + (dy * f) - y
          c = Math.sqrt((ex * ex) + (ey * ey))
          z = l.az + ((l.bz - l.az) * f)
          rim = c if rim.nil? || c < rim
          if c <= best + 1e-9
            best = c
            on = z
          end
          d = c - @half
          d = 0.0 if d.negative?
          s = z - (d * @tan)
          low, a = s, [z, d] if s > low
          s = z + (d * @tan)
          high, b = s, [z, d] if s < high
        end
        rim -= @half if rim
        return [flat, flat, rim] if flat
        return [on, on, rim] if on
        return [low, high, rim] if low <= high

        # Two works at different heights with too little room between: straight from one to the other.
        apart = a[1] + b[1]
        @tight += 1 if (a[0] - b[0]).abs > [apart * @tan * 1.4, @half * 0.1].max
        z = ((a[0] * b[1]) + (b[0] * a[1])) / apart
        [z, z, rim]
      end
    end
  end
end
