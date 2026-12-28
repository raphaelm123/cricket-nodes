# frozen_string_literal: true

module Cricket
  # Getting things ready to cut: combining flat outlines, cutting solids, unrolling, laying parts
  # out on sheets and writing labels. Flat points are [x, y] pairs of floats.
  module Fabrication
    module_function

    # ---- loops -------------------------------------------------------------

    # Follows directed edges [[a, b], ...], material on the left, and gives simple loops of ids.
    # Loops that only touch at a corner come out apart. at: id => [x, y]. Loose ends are dropped.
    def loops(edges, at)
      follow = {}
      edges.each { |a, b| (follow[a] ||= []) << b }
      out = []
      edges.each do |start,|
        next if follow[start].empty?

        path = [start]
        where = { start => 0 }
        cur = start
        prev = nil
        while (ways = follow[cur]) && !ways.empty?
          to = ways.size == 1 || prev.nil? ? ways.shift : ways.delete_at(sharpest(ways, at, prev, cur))
          prev = cur
          cur = to
          if (i = where[to])
            out << path[i..] if path.size - i > 2
            path.pop.then { |v| where.delete(v) } while path.size > i + 1
          else
            where[to] = path.size
            path << to
          end
        end
      end
      out
    end

    # The way on that keeps closest to the material on the left.
    def sharpest(ways, at, prev, cur)
      x, y = at[cur]
      back = Math.atan2(at[prev][1] - y, at[prev][0] - x)
      ways.each_index.min_by do |i|
        px, py = at[ways[i]]
        turn = (back - Math.atan2(py - y, px - x)) % (2 * Math::PI)
        turn < 1e-12 ? 2 * Math::PI : turn
      end
    end

    # Sorts loops into [[outline, [holes]], ...]. Outlines run anticlockwise, holes clockwise.
    # A hole outside every outline becomes an entry of its own.
    def group(loops, at)
      flat = loops.map { |l| l.map { |i| at[i] } }
      areas = flat.map { |l| Poly.area_2d(l) }
      boxes = flat.map { |l| box_of(l) }
      outer, inner = loops.each_index.partition { |i| areas[i] >= 0 }
      outer.sort_by! { |i| areas[i] }
      held = outer.to_h { |i| [i, []] }
      loose = []
      inner.each do |h|
        l = flat[h]
        k = l.each_index.max_by { |i| ((l[i][0] - l[i - 1][0])**2) + ((l[i][1] - l[i - 1][1])**2) }
        x = (l[k][0] + l[k - 1][0]) / 2
        y = (l[k][1] + l[k - 1][1]) / 2
        o = outer.find do |i|
          b = boxes[i]
          areas[i] > -areas[h] * 0.999999 && x >= b[0] && x <= b[1] && y >= b[2] && y <= b[3] && Poly.inside_2d?(flat[i], x, y)
        end
        o ? held[o] << loops[h] : loose << [loops[h], []]
      end
      outer.reverse.map { |i| [loops[i], held[i]] } + loose
    end

    def box_of(pts) = [*pts.map(&:first).minmax, *pts.map(&:last).minmax]

    # The turn (radians) that gives points the smallest box, long side along x.
    def best_turn(pts)
      hull = hull_2d(pts)
      return 0.0 if hull.size < 2

      best = nil
      hull.each_with_index do |(bx, by), i|
        ax, ay = hull[i - 1]
        l = Math.hypot(bx - ax, by - ay)
        next if l < 1e-12

        c = (bx - ax) / l
        s = (by - ay) / l
        x0, x1 = hull.map { |x, y| (x * c) + (y * s) }.minmax
        y0, y1 = hull.map { |x, y| (y * c) - (x * s) }.minmax
        area = (x1 - x0) * (y1 - y0)
        next if best && area >= best[0] * (1 - 1e-9)

        a = Math.atan2(s, c)
        a += Math::PI / 2 if y1 - y0 > (x1 - x0) * (1 + 1e-9)
        best = [area, a]
      end
      return 0.0 unless best

      # Of the two ways round, the one closest to how it was drawn.
      a = -best[1]
      ((a + (Math::PI / 2)) % Math::PI) - (Math::PI / 2)
    end

    def hull_2d(pts)
      pts = pts.uniq.sort
      return pts if pts.size < 3

      half = lambda do |list|
        list.each_with_object([]) do |p, h|
          h.pop while h.size > 1 && ((h[-1][0] - h[-2][0]) * (p[1] - h[-2][1])) - ((h[-1][1] - h[-2][1]) * (p[0] - h[-2][0])) <= 0
          h << p
        end
      end
      half.(pts)[0...-1] + half.(pts.reverse)[0...-1]
    end

    def count(n, word) = "#{n} #{word}#{'s' unless n == 1}"

    # ---- flat outlines -------------------------------------------------------

    # Union, difference or intersection of flat closed curves.
    # Gives [[outline, [holes]], ...], largest first. Outlines run anticlockwise seen from above.
    def combine(a, holes_a, b, holes_b, operation)
      sets = [[a, 0, false], [holes_a, 0, true], [b, 1, false], [holes_b, 1, true]]
      all = sets.flat_map(&:first)
      return [] if a.empty? && b.empty?

      points = all.sum { |c| c.points.size }
      raise CricketError, "The outlines have #{points} points in all. Use at most #{Arrangement::MOST}" if points > Arrangement::MOST

      all.each { |c| check_flat(c) }
      main = (a.empty? ? b : a).max_by { |c| Poly.area_vector(c.points).length }
      frame = up_frame(main)
      size = 0.0
      sources = sets.flat_map do |curves, set, hole|
        curves.map do |c|
          l = c.points.map { |p| frame.local(p) }
          size = [size, *l.map { |p| [p.x.abs, p.y.abs].max }].max
          if l.any? { |p| p.z.abs > [0.02, size * 1e-5].max }
            raise CricketError, 'The outlines must all lie in the same plane. Use Flatten curve first'
          end
          Arrangement::Source.new(l.map { |p| [p.x, p.y] }, set, hole, c.smooth)
        end
      end
      Arrangement.new(sources).run(operation).map do |outer, holes|
        [outer, *holes].map { |pts, smooth| Curve.new(pts.map { |x, y| frame.point(x, y) }, closed: true, smooth: smooth) }.then { |l| [l[0], l[1..]] }
      end
    end

    def check_flat(curve, what = 'Every outline')
      raise CricketError, "#{what} must be a closed curve" unless curve.closed
      raise CricketError, "#{what} needs at least 3 points" if curve.points.size < 3
      raise CricketError, "#{what} needs ordinary numbers" unless curve.points.all?(&:finite?)

      n = Poly.area_vector(curve.points)
      raise CricketError, "#{what} must enclose an area" if n.length < 1e-6

      lo, hi = Mesh.bounds_of(curve.points)
      return if Poly.flat?(curve.points, [0.02, lo.distance(hi) * 1e-5].max)

      raise CricketError, "#{what} must be flat. Use Flatten curve first"
    end

    # Plane of a closed curve, facing up where it can.
    def up_frame(curve)
      n = Poly.area_vector(curve.points).normalize
      Frame.from_normal(curve.points[0], facing_up(n))
    end

    def facing_up(n)
      return n.z.positive? ? n : -n if n.z.abs > 1e-6
      return n.y.positive? ? n : -n if n.y.abs > 1e-6

      n.x.positive? ? n : -n
    end

    # Flat outlines cut into pieces that meet only at their ends. All corners sit on a fine grid of whole
    # numbers, so "left of" and "crossing" are exact and shared edges, touching corners and overlaps
    # need no special care. Every piece knows which outlines it came from, and in which direction.
    class Arrangement
      MOST = 60_000
      CROSSINGS = 60_000
      Source = Struct.new(:points, :set, :hole, :smooth)

      def initialize(sources, segments: false)
        @sources = sources
        pts = sources.flat_map(&:points)
        @x0, x1, @y0, y1 = Fabrication.box_of(pts)
        size = [x1 - @x0, y1 - @y0].max
        @unit = [[1e-3, size * 1e-6].min, size / (1 << 29)].max
        @unit = 1e-9 if @unit < 1e-9
        @ids = {}
        @xs = []
        @ys = []
        @at = []
        @edges = {} # [low id, high id] => { source => times it runs from low to high }
        sources.each_with_index do |s, k|
          a = vertex(*s.points[segments ? 0 : -1])
          s.points.each do |p|
            b = vertex(*p)
            add(@edges, a, b, { k => 1 }) if a != b
            a = b
          end
        end
      end

      def run(operation)
        split
        want = { 'union' => ->(a, b) { a || b }, 'difference' => ->(a, b) { a && !b }, 'intersection' => ->(a, b) { a && b } }.fetch(operation)
        rim = {}
        sides do |a, b, left, right|
          l = want.(inside?(left, 0), inside?(left, 1))
          r = want.(inside?(right, 0), inside?(right, 1))
          rim[l ? [a, b] : [b, a]] = true if l != r
        end
        found = Fabrication.loops(rim.keys, @at).select { |l| real?(l) }
        Fabrication.group(found, @at).filter_map do |outer, holes|
          next if Poly.area_2d(outer.map { |i| @at[i] }).negative?

          [tidy(outer), holes.map { |h| tidy(h) }]
        end
      end

      private

      def vertex(x, y)
        ix = ((x - @x0) / @unit).round
        iy = ((y - @y0) / @unit).round
        @ids[(ix << 31) | iy] ||= begin
          @xs << ix
          @ys << iy
          @at << [x, y]
          raise CricketError, 'These outlines cross each other too many times' if @at.size > CROSSINGS + MOST

          @at.size - 1
        end
      end

      def add(edges, a, b, runs)
        a, b, flip = b, a, true if b < a
        have = (edges[(a << 24) | b] ||= {})
        runs.each do |k, v|
          n = have.fetch(k, 0) + (flip ? -v : v)
          n.zero? ? have.delete(k) : have[k] = n
        end
      end

      def ends(key) = [key >> 24, key & 0xffffff]

      # Splits every edge where another one crosses or touches it, until nothing changes. Rounding a crossing
      # to the grid moves an edge by less than a grid step, which can make a new touch; hence the rounds.
      def split
        @edges.reject! { |_, runs| runs.empty? }
        fresh = nil
        30.times do
          cuts = touches(fresh)
          break if cuts.empty?

          fresh = {}
          cuts.each do |key, ids|
            runs = @edges.delete(key)
            a, b = ends(key)
            dx = @xs[b] - @xs[a]
            dy = @ys[b] - @ys[a]
            chain = [a, *ids.uniq.sort_by { |i| ((@xs[i] - @xs[a]) * dx) + ((@ys[i] - @ys[a]) * dy) }, b]
            chain.each_cons(2) do |p, q|
              add(@edges, p, q, runs)
              fresh[p < q ? (p << 24) | q : (q << 24) | p] = true
            end
          end
          @edges.reject! { |_, r| r.empty? }
          fresh.select! { |k, _| @edges.key?(k) }
        end
      end

      # { edge => [points to split it at] }
      def touches(fresh)
        cuts = {}
        n = Math.sqrt(@edges.size).ceil.clamp(1, 220)
        cell = ([@xs.max, @ys.max].max / n) + 1
        cells = {}
        list = @edges.keys.map do |key|
          a, b = ends(key)
          x0, x1 = @xs[a] < @xs[b] ? [@xs[a], @xs[b]] : [@xs[b], @xs[a]]
          y0, y1 = @ys[a] < @ys[b] ? [@ys[a], @ys[b]] : [@ys[b], @ys[a]]
          [key, a, b, x0 - 1, x1 + 1, y0 - 1, y1 + 1, fresh.nil? || fresh.key?(key)]
        end
        list.each do |e|
          (e[3] / cell).upto(e[4] / cell) { |i| (e[5] / cell).upto(e[6] / cell) { |j| (cells[(i * 1024) + j] ||= []) << e } }
        end
        cells.each do |id, here|
          next if here.size < 2

          here.each_with_index do |e, k|
            ex0 = e[3]
            ex1 = e[4]
            ey0 = e[5]
            ey1 = e[6]
            new = e[7]
            m = k
            size = here.size
            while (m += 1) < size
              f = here[m]
              next if f[3] > ex1 || f[4] < ex0 || f[5] > ey1 || f[6] < ey0 || !(new || f[7])

              # Each pair is looked at once: in the cell where their boxes start to overlap.
              next if (((f[3] > ex0 ? f[3] : ex0) / cell) * 1024) + ((f[5] > ey0 ? f[5] : ey0) / cell) != id

              meet(e, f, cuts)
            end
          end
        end
        cuts
      end

      def meet(e, f, cuts)
        a = e[1]
        b = e[2]
        c = f[1]
        d = f[2]
        ax = @xs[a]
        ay = @ys[a]
        cx = @xs[c]
        cy = @ys[c]
        ux = @xs[b] - ax
        uy = @ys[b] - ay
        vx = @xs[d] - cx
        vy = @ys[d] - cy
        uu = (ux * ux) + (uy * uy)
        vv = (vx * vx) + (vy * vy)
        # How far each end lies to the left of the other edge, times the length of that edge.
        wx = cx - ax
        wy = cy - ay
        c_off = (ux * wy) - (uy * wx)
        d_off = c_off + (ux * vy) - (uy * vx)
        a_off = (vy * wx) - (vx * wy)
        b_off = a_off + (vx * uy) - (vy * ux)
        share = a == c || a == d || b == c || b == d
        near = false
        lim = 0.6 * uu
        if c != a && c != b && c_off * c_off <= lim && ((wx * ux) + (wy * uy)).then { |t| t.positive? && t < uu }
          (cuts[e[0]] ||= []) << c
          near = true
        end
        if d != a && d != b && d_off * d_off <= lim && (((wx + vx) * ux) + ((wy + vy) * uy)).then { |t| t.positive? && t < uu }
          (cuts[e[0]] ||= []) << d
          near = true
        end
        lim = 0.6 * vv
        if a != c && a != d && a_off * a_off <= lim && ((-wx * vx) - (wy * vy)).then { |t| t.positive? && t < vv }
          (cuts[f[0]] ||= []) << a
          near = true
        end
        if b != c && b != d && b_off * b_off <= lim && (((ux - wx) * vx) + ((uy - wy) * vy)).then { |t| t.positive? && t < vv }
          (cuts[f[0]] ||= []) << b
          near = true
        end
        return if near || share
        return if c_off.zero? || d_off.zero? || a_off.zero? || b_off.zero?
        return if c_off.positive? == d_off.positive? || a_off.positive? == b_off.positive?

        # The place itself comes from the exact corners, not from the grid.
        o = @at[a]
        o2 = @at[b]
        p = @at[c]
        q = @at[d]
        off = ((o2[0] - o[0]) * (p[1] - o[1])) - ((o2[1] - o[1]) * (p[0] - o[0]))
        run = ((o2[0] - o[0]) * (q[1] - p[1])) - ((o2[1] - o[1]) * (q[0] - p[0]))
        t = run.zero? ? c_off / (c_off - d_off).to_f : (-off / run).clamp(0.0, 1.0)
        i = vertex(p[0] + ((q[0] - p[0]) * t), p[1] + ((q[1] - p[1]) * t))
        (cuts[e[0]] ||= []) << i if i != a && i != b
        (cuts[f[0]] ||= []) << i if i != c && i != d
      end

      # Calls the block for every edge with the outlines wound round its left and its right side,
      # as { source => times }. One look along x settles one edge; from there it is passed on round
      # every corner to all edges that hang together.
      def sides
        bands, band = in_bands
        round_corner = corners
        known = {}
        turned = {}
        @edges.each_key do |first|
          next if known.key?(first)

          known[first] = look(first, bands, band)
          queue = [first]
          while (key = queue.pop)
            ends(key).each do |v|
              next if turned[v]

              turned[v] = true
              fan = round_corner[v]
              at = fan.index { |k,| k == key }
              left, right = known[key]
              now = key >> 24 == v ? left : right # what lies anticlockwise of this edge
              1.upto(fan.size - 1) do |i|
                k, out = fan[(at + i) % fan.size]
                past = wound(now, @edges[k], out)
                known[k] ||= (queue << k) && (out.positive? ? [past, now] : [now, past])
                now = past
              end
            end
          end
        end
        known.each { |key, (left, right)| yield(*ends(key), left, right) }
      end

      # For every corner its edges in anticlockwise order, with 1 when they are stored running away from it.
      def corners
        fans = Hash.new { |h, k| h[k] = [] }
        @edges.each_key do |key|
          a, b = ends(key)
          angle = Math.atan2(@ys[b] - @ys[a], @xs[b] - @xs[a])
          fans[a] << [key, 1, angle]
          fans[b] << [key, -1, angle.positive? ? angle - Math::PI : angle + Math::PI]
        end
        fans.each_value { |l| l.sort_by!(&:last) }
      end

      def wound(round, runs, sign)
        out = round.dup
        runs.each do |s, v|
          n = out.fetch(s, 0) + (v * sign)
          n.zero? ? out.delete(s) : out[s] = n
        end
        out
      end

      # The edges by height, so that a look along x meets few of them.
      def in_bands
        top = (@ys.max || 0) * 2
        n = (Math.sqrt(@edges.size) * 3).ceil.clamp(1, 4000)
        band = (top / n) + 1
        bands = Array.new((top / band) + 1) { [] }
        @edges.each do |key, runs|
          a, b = ends(key)
          next if @ys[a] == @ys[b]

          lo, hi, up = @ys[a] < @ys[b] ? [a, b, 1] : [b, a, -1]
          e = [@xs[lo] * 2, @ys[lo] * 2, @xs[hi] * 2, @ys[hi] * 2, up, runs, key]
          (e[1] / band).upto(e[3] / band) { |i| bands[i] << e }
        end
        [bands, band]
      end

      # What is wound round the left and the right of one edge, seen along x from its middle.
      def look(key, bands, band)
        a, b = ends(key)
        mx = @xs[a] + @xs[b]
        my = @ys[a] + @ys[b]
        round = {}
        bands[my / band].each do |lx, ly, hx, hy, up, r, k|
          next if my < ly || my >= hy || (lx < mx && hx < mx) || k == key
          next unless (lx > mx && hx > mx) || ((hx - lx) * (my - ly)) - ((hy - ly) * (mx - lx)) > 0

          round = wound(round, r, up)
        end
        # For a level edge that is what lies just above it, for any other what lies to its right.
        if @ys[a] == @ys[b] ? @xs[b] > @xs[a] : @ys[b] < @ys[a] then [round, wound(round, @edges[key], -1)]
        else [wound(round, @edges[key], 1), round]
        end
      end

      # A place belongs to a set when it is in one of its outlines and in none of its holes.
      # An outline lying in a hole of a larger one counts again.
      def inside?(round, set)
        outlines = nil
        holes = nil
        round.each do |k, v|
          next if v.zero? || @sources[k].set != set

          @sources[k].hole ? (holes ||= []) << k : (outlines ||= []) << k
        end
        return false unless outlines
        return true unless holes

        outlines.any? { |o| holes.all? { |h| island?(o, h) } }
      end

      def island?(o, h)
        @islands ||= {}
        @islands.fetch([o, h]) do
          @islands[[o, h]] = within?(o, h) &&
                             @sources.each_index.any? { |k| k != o && !@sources[k].hole && @sources[k].set == @sources[o].set && within?(h, k) }
        end
      end

      # Does outline i lie inside outline k?
      def within?(i, k)
        a = @sources[i].points
        b = @sources[k].points
        return false if Poly.area_2d(a).abs > Poly.area_2d(b).abs * (1 + 1e-9)

        a.all? { |x, y| Poly.inside_2d?(b, x, y) || Poly.distance_2d(b, x, y) <= @unit * 2 }
      end

      # Leaves out slivers no wider than the grid.
      def real?(loop_)
        pts = loop_.map { |i| @at[i] }
        round = 0.0
        pts.each_with_index { |p, i| round += Math.hypot(p[0] - pts[i - 1][0], p[1] - pts[i - 1][1]) }
        Poly.area_2d(pts).abs > @unit * round
      end

      # [points, smooth], without points in the middle of a straight side.
      def tidy(loop_)
        smooth = loop_.each_with_index.all? do |b, i|
          a = loop_[i - 1]
          @edges[a < b ? (a << 24) | b : (b << 24) | a].each_key.all? { |k| @sources[k].smooth }
        end
        pts = loop_.map { |i| @at[i] }
        out = []
        pts.each_with_index do |(x, y), i|
          px, py = out[-1] || pts[-1]
          qx, qy = pts[(i + 1) % pts.size]
          dx = qx - px
          dy = qy - py
          l = Math.hypot(dx, dy)
          t = ((x - px) * dx) + ((y - py) * dy)
          out << [x, y] unless l > 0 && t.between?(0, l * l) && (((x - px) * dy) - ((y - py) * dx)).abs <= @unit * 1.5 * l
        end
        [out.size < 3 ? pts : out, smooth]
      end
    end

    # ---- cutting a mesh in two ---------------------------------------------------

    # [part in front of the plane, part behind it, [[outline, [holes]], ...] of the cut, was it closed?]
    # A part is nil when nothing lies on that side.
    def cut(mesh, frame)
      size = size_of(mesh)
      raise CricketError, 'The mesh is empty' if mesh.faces.empty? || size.zero?

      whole = balanced?(mesh)
      unless whole
        m = mesh.weld([1e-3, size * 1e-6].min)
        mesh, whole = m, true if balanced?(m)
      end
      n = frame.z
      d0 = frame.origin.dot(n)
      eps = [0.004, size * 1e-5].min
      side = mesh.verts.map { |p| d = p.dot(n) - d0; d.abs <= eps ? 0.0 : d }
      return [nil, mesh, [], whole] unless side.any?(&:positive?)
      return [mesh, nil, [], whole] unless side.any?(&:negative?)

      halves = Halves.new(mesh, side, n, whole)
      front, back = halves.run
      [front, back, halves.rims, whole]
    end

    # Corner to corner.
    def size_of(mesh)
      raise CricketError, 'The mesh has points that are not ordinary numbers' unless mesh.verts.all?(&:finite?)

      a, b = mesh.bounds
      a.distance(b)
    end

    # Does every edge have a face on both sides, running opposite ways?
    def balanced?(mesh) = open_edges(mesh.verts.size, mesh.faces.each_index.flat_map { |i| mesh.loops(i) }).empty?

    # Directed edges, as [a, b], that no opposite edge answers.
    def open_edges(n, loops)
      net = Hash.new(0)
      loops.each do |l|
        a = l[-1]
        l.each do |b|
          a < b ? net[(a * n) + b] += 1 : net[(b * n) + a] -= 1
          a = b
        end
      end
      net.flat_map do |k, c|
        next [] if c.zero?

        a, b = k.divmod(n)
        Array.new(c.abs) { c.positive? ? [a, b] : [b, a] }
      end
    end

    class Halves
      def initialize(mesh, side, normal, whole)
        @mesh = mesh
        @side = side.dup
        @normal = normal
        @whole = whole
        @verts = mesh.verts.dup
        @made = {}
        @parts = [[], []] # [[outline, holes], ...] in front and behind
      end

      def run
        @mesh.faces.each_index { |f| sort(f) }
        @caps = [[], []]
        if @whole
          frame = Frame.from_normal(V3::O, @normal)
          @caps[0] = cap(0, frame.flip)
          @caps[1] = cap(1, frame)
        end
        [0, 1].map { |k| build(@parts[k] + @caps[k]) }
      end

      # The cut as [[outline, [holes]], ...] of curves, anticlockwise about the plane's normal.
      def rims
        @caps[1].filter_map do |outer, holes|
          loops = [outer, *holes].map { |l| Poly.clean_loop(l.map { |i| @verts[i] }) }
          next if loops[0].size < 3 || Poly.area_vector(loops[0]).length < 1e-6

          loops = loops.select { |l| l.size > 2 }.map { |l| Curve.new(l, closed: true) }
          [loops[0], loops[1..]]
        end
      end

      private

      def sort(f)
        loops = @mesh.loops(f)
        up = down = false
        loops.each { |l| l.each { |v| s = @side[v]; up ||= s.positive?; down ||= s.negative? } }
        return @parts[0] << [loops[0], loops[1..]] if up && !down
        return @parts[1] << [loops[0], loops[1..]] if down && !up
        return split(f, loops) if up

        # Lying in the plane. The new faces of the cut take its place, so there is no seam.
        return if @whole

        @parts[@mesh.face_normal(f).dot(@normal).positive? ? 1 : 0] << [loops[0], loops[1..]]
      end

      # Cuts the triangles of a face and joins what is left on each side into whole faces again.
      def split(f, loops)
        pieces = [[], []]
        real = {}
        loops.each { |l| l.each_with_index { |b, i| real[key(l[i - 1], b)] = true } }
        inner = {}
        tris = @mesh.face_triangles(@mesh.faces[f], @mesh.holes[f])
        tris.each { |t| clip(t, pieces, real, inner) }
        flat = tris.size > 1 && Poly.flat?(loops.flat_map { |l| @mesh.points_of(l) })
        unless tris.size > 1 && flat
          pieces.each_with_index { |ps, k| ps.each { |p| @parts[k] << [p, []] } }
          return
        end
        frame = Poly.frame(@mesh.points_of(loops[0]))
        pieces.each_with_index do |ps, k|
          edges = Fabrication.open_edges(@verts.size, ps)
          found = join(edges, frame).map { |o, hs| [o, *hs].map { |l| l.reject { |v| inner[v] } } }
          if found.any? { |ls| ls.any? { |l| l.size < 3 } } then ps.each { |p| @parts[k] << [p, []] }
          else found.each { |ls| @parts[k] << [ls[0], ls[1..]] }
          end
        end
      end

      def key(a, b) = a < b ? [a, b] : [b, a]

      def clip(tri, pieces, real, inner)
        front = []
        back = []
        a = tri[-1]
        tri.each do |b|
          if @side[a] * @side[b] < 0
            v = between(a, b)
            inner[v] = true unless real.key?(key(a, b))
            front << v
            back << v
          end
          s = @side[b]
          front << b if s >= 0
          back << b if s <= 0
          a = b
        end
        pieces[0] << front if front.size > 2 && front.any? { |v| @side[v].positive? }
        pieces[1] << back if back.size > 2 && back.any? { |v| @side[v].negative? }
      end

      def between(a, b)
        a, b = b, a if b < a
        @made[[a, b]] ||= begin
          @verts << @verts[a].lerp(@verts[b], @side[a] / (@side[a] - @side[b]))
          @side << 0.0
          @verts.size - 1
        end
      end

      def join(edges, frame)
        ids = edges.flatten.uniq
        at = ids.zip(Poly.to_2d(ids.map { |i| @verts[i] }, frame)).to_h
        Fabrication.group(Fabrication.loops(edges, at), at)
      end

      # New faces that close the open edges, which all lie in the plane.
      def cap(k, frame)
        loops = @parts[k].flat_map { |o, hs| [o, *hs] }
        join(Fabrication.open_edges(@verts.size, loops).map(&:reverse), frame)
      end

      def build(list)
        return nil if list.empty?

        holes = {}
        list.each_with_index { |(_, hs), i| holes[i] = hs unless hs.empty? }
        @mesh.rebuild(@verts, list.map(&:first), holes).compact
      end
    end

    # ---- unrolling -----------------------------------------------------------------

    # One flat piece. Everything is in flat [x, y]: loops = [outline, *holes], folds = [[a, b], ...].
    # spot = [x, y] in the middle of a face; place = the plane of that spot on the real shape.
    Piece = Struct.new(:loops, :folds, :spot, :place, :width, :height, keyword_init: true)

    class Unroller
      MOST = 20_000

      # split: folds sharper than this many degrees are cut. fold: flatter ones are not drawn.
      # longest: largest size of a piece, 0 = any.
      def initialize(mesh, split: 180.0, fold: 1.0, longest: 0.0)
        @split = split
        @fold = fold
        @longest = longest
        @size = Fabrication.size_of(mesh)
        raise CricketError, 'There is nothing to unroll' if mesh.faces.empty? || @size < 1e-6

        @mesh = mesh.weld([1e-3, @size * 1e-6].min)
        raise CricketError, "This shape has #{@mesh.faces.size} faces. Unroll at most #{MOST} at once" if @mesh.faces.size > MOST

        prepare
      end

      def run
        placed = Array.new(@faces.size)
        order = @faces.each_index.sort_by { |f| [-@areas[f].round(6), f] }
        pieces = []
        order.each do |f|
          next if placed[f]

          members = grow(f, placed, pieces.size)
          pieces << finish(members, placed)
        end
        pieces
      end

      private

      def prepare
        @faces = [] # [loop, *holes] of point numbers
        @mesh.faces.each_index do |i|
          loops = @mesh.loops(i)
          pts = loops.flat_map { |l| @mesh.points_of(l) }
          if pts.size < 4 || Poly.flat?(pts, [0.01, @size * 1e-5].min) then @faces << loops
          else @mesh.face_triangles(loops[0], @mesh.holes[i]).each { |t| @faces << [t] }
          end
        end
        @faces.select! { |ls| ls[0].uniq.size > 2 && Poly.area_vector(@mesh.points_of(ls[0])).length > @size * @size * 1e-14 }
        raise CricketError, 'There is nothing to unroll' if @faces.empty?

        link
        turn_round
        @normals = @faces.map { |ls| Poly.area_vector(@mesh.points_of(ls[0])).normalize }
        @areas = @faces.map { |ls| ls.sum(V3::O) { |l| Poly.area_vector(@mesh.points_of(l)) }.length }
        @flat = @faces.each_index.map do |f|
          pts = @mesh.points_of(@faces[f][0])
          k = (0...pts.size).max_by { |i| pts[i].distance(pts[i - 1]) }
          x = (pts[k] - pts[k - 1]).normalize
          fr = Frame.new(pts[0], x, @normals[f].cross(x))
          ids = @faces[f].flatten
          [fr, ids.zip(Poly.to_2d(@mesh.points_of(ids), fr)).to_h]
        end
        @tris = @faces.each_index.map do |f|
          ids = @faces[f].flatten
          next [ids] if ids.size == 3

          at = @flat[f][1]
          Triangulate.polygon(@faces[f][0].map { |i| at[i] }, @faces[f][1..].map { |h| h.map { |i| at[i] } }).map { |t| t.map { |i| ids[i] } }
        end
        sides = @links.keys.map { |k| length_of(k) }
        sides = @faces.first(50).map { |ls| @mesh.points_of(ls[0]).then { |p| p[0].distance(p[1]) } } if sides.empty?
        @side = [sides.sum / sides.size, @size * 1e-6].max
        @most = [sides.max, 1e-12].max
      end

      def length_of(key) = key.divmod(@mesh.verts.size).then { |a, b| @mesh.verts[a].distance(@mesh.verts[b]) }

      # Which two faces meet at an edge. Where three or more meet, the shape is cut.
      def link
        n = @mesh.verts.size
        uses = {}
        @faces.each_with_index do |ls, f|
          ls.each { |l| l.each_with_index { |b, i| a = l[i - 1]; (uses[a < b ? (a * n) + b : (b * n) + a] ||= []) << [f, a < b] } }
        end
        @links = {}
        @next = Array.new(@faces.size) { [] }
        uses.each do |k, list|
          next unless list.size == 2 && list[0][0] != list[1][0]

          @links[k] = list
          @next[list[0][0]] << [list[1][0], k]
          @next[list[1][0]] << [list[0][0], k]
        end
      end

      # Makes neighbouring faces look the same way, so that no face is laid down as its mirror image.
      def turn_round
        flip = Array.new(@faces.size)
        @faces.each_index do |s|
          next unless flip[s].nil?

          flip[s] = false
          group = [s]
          group.each do |f|
            @next[f].each do |g, k|
              next unless flip[g].nil?

              (_, da), (_, db) = @links[k]
              flip[g] = da == db ? !flip[f] : flip[f]
              group << g
            end
          end
          group.each { |f| flip[f] = !flip[f] } if group.count { |f| flip[f] } * 2 > group.size
        end
        @faces.each_index { |f| @faces[f] = @faces[f].map(&:reverse) if flip[f] }
      end

      # Lays faces down one after the other, flattest and longest folds first. A face that would land on
      # another one waits for a different neighbour, or starts a new piece.
      def grow(first, placed, id)
        @cell = @side * 2
        @cells = {}
        @wide = []
        @spread = nil
        members = [first]
        lay(first, 1.0, 0.0, 0.0, 0.0, placed, id)
        queue = []
        push = ->(f) { @next[f].each { |g, k| enqueue(queue, f, g, k) unless placed[g] } }
        push.(first)
        while (_, f, g, k = queue.pop)
          next if placed[g]

          t = hinge(placed[f][1], g, k)
          next unless t && free?(g, t)

          lay(g, *t, placed, id)
          members << g
          push.(g)
        end
        members
      end

      def enqueue(queue, f, g, k)
        angle = Math.acos(@normals[f].dot(@normals[g]).clamp(-1.0, 1.0)) * 180 / Math::PI
        return if angle > @split + 1e-6

        rank = angle.round(1) + (1 - (length_of(k) / @most))
        at = queue.bsearch_index { |q| q[0] <= rank } || queue.size
        queue.insert(at, [rank, f, g, k])
      end

      # The move (cos, sin, x, y) that puts face g against edge k as it lies on the paper.
      def hinge(lying, g, k)
        a, b = k.divmod(@mesh.verts.size)
        ax, ay = lying[a]
        bx, by = lying[b]
        px, py = @flat[g][1][a]
        qx, qy = @flat[g][1][b]
        ux = bx - ax
        uy = by - ay
        vx = qx - px
        vy = qy - py
        l = Math.sqrt(((ux * ux) + (uy * uy)) * ((vx * vx) + (vy * vy)))
        return nil if l < 1e-18

        c = ((ux * vx) + (uy * vy)) / l
        s = ((uy * vx) - (ux * vy)) / l
        # Middle on middle, so that tiny differences in length are shared.
        mx = (px + qx) / 2
        my = (py + qy) / 2
        [c, s, ((ax + bx) / 2) - ((mx * c) - (my * s)), ((ay + by) / 2) - ((mx * s) + (my * c))]
      end

      def moved(g, c, s, tx, ty) = @flat[g][1].transform_values { |x, y| [(x * c) - (y * s) + tx, (x * s) + (y * c) + ty] }

      def lay(g, c, s, tx, ty, placed, id)
        at = moved(g, c, s, tx, ty)
        placed[g] = [id, at, c, s]
        @spread = widened(at)
        @tris[g].each do |t|
          tri = t.map { |i| at[i] }
          b = Fabrication.box_of(tri)
          i0, i1, j0, j1 = b.map { |v| (v / @cell).floor }
          next @wide << [tri, b] if (i1 - i0 + 1) * (j1 - j0 + 1) > 300

          i0.upto(i1) { |i| j0.upto(j1) { |j| (@cells[(i * 1_000_003) + j] ||= []) << [tri, b] } }
        end
      end

      def widened(at)
        b = Fabrication.box_of(at.values)
        o = @spread or return b
        [[o[0], b[0]].min, [o[1], b[1]].max, [o[2], b[2]].min, [o[3], b[3]].max]
      end

      def free?(g, move)
        at = moved(g, *move)
        if @longest.positive?
          w = widened(at)
          return false if w[1] - w[0] > @longest || w[3] - w[2] > @longest
        end
        slack = [@side * 5e-4, 0.05].min
        @tris[g].all? do |t|
          tri = t.map { |i| at[i] }
          b = Fabrication.box_of(tri)
          i0, i1, j0, j1 = b.map { |v| (v / @cell).floor }
          hit = ->((other, o)) { o[0] < b[1] && o[1] > b[0] && o[2] < b[3] && o[3] > b[2] && overlap?(tri, other, slack) }
          next false if @wide.any?(&hit)

          if (i1 - i0 + 1) * (j1 - j0 + 1) > 300 then @cells.each_value.none? { |l| l.any?(&hit) }
          else i0.upto(i1).none? { |i| j0.upto(j1).any? { |j| @cells[(i * 1_000_003) + j]&.any?(&hit) } }
          end
        end
      end

      # Do two triangles share more than a strip `slack` wide?
      def overlap?(p, q, slack)
        [[p, q], [q, p]].each do |s, o|
          3.times do |i|
            ax, ay = s[i - 1]
            bx, by = s[i]
            l = Math.hypot(bx - ax, by - ay)
            next if l < 1e-12

            nx = (by - ay) / l
            ny = (ax - bx) / l
            s0, s1 = s.map { |x, y| (x * nx) + (y * ny) }.minmax
            o0, o1 = o.map { |x, y| (x * nx) + (y * ny) }.minmax
            return false if [s1, o1].min - [s0, o0].max <= slack
          end
        end
        true
      end

      # Outline, holes and folds of the faces lying together on the paper.
      def finish(members, placed)
        id = placed[members[0]][0]
        near = [0.02, @size * 1e-5].min
        root = {}
        find = lambda do |k|
          while (up = root[k])
            root[k] = root[up] if root[up] # shorten the way for next time
            k = up
          end
          k
        end
        n = @mesh.verts.size
        joined = {}
        folds = []
        members.each do |f|
          @next[f].each do |g, k|
            next if g < f || placed[g].nil? || placed[g][0] != id

            a, b = k.divmod(n)
            pf = placed[f][1]
            pg = placed[g][1]
            next if [a, b].any? { |v| Math.hypot(pf[v][0] - pg[v][0], pf[v][1] - pg[v][1]) > near }

            joined[k] = true
            [a, b].each do |v|
              r = find.((f * n) + v)
              s = find.((g * n) + v)
              root[s] = r if r != s
            end
            folds << [pf[a], pf[b]] if @normals[f].dot(@normals[g]) < Math.cos([@fold, 0.01].max * Math::PI / 180)
          end
        end
        at = {}
        edges = members.flat_map do |f|
          @faces[f].flat_map do |l|
            l.each_with_index.filter_map do |b, i|
              a = l[i - 1]
              next if joined[a < b ? (a * n) + b : (b * n) + a]

              [a, b].map { |v| find.((f * n) + v).tap { |r| at[r] ||= placed[f][1][v] } }
            end
          end
        end
        loops = Fabrication.loops(edges, at).map { |l| l.map { |i| at[i] } }.sort_by { |l| -Poly.area_2d(l) }
        square_up(loops, folds, members, placed)
      end

      # Turns the piece so that it fits the smallest box, with a corner of that box at 0, 0. Of the two
      # ways round it takes the one that reads upwards on the real shape, so that labels all agree.
      def square_up(outlines, folds, members, placed, a = nil)
        settled = !a.nil?
        a ||= Fabrication.best_turn(outlines[0])
        c = Math.cos(a)
        s = Math.sin(a)
        spin = ->((x, y)) { [(x * c) - (y * s), (x * s) + (y * c)] }
        turned = outlines.map { |l| l.map(&spin) }
        x0, x1, y0, y1 = Fabrication.box_of(turned[0])
        shift = ->((x, y)) { [x - x0, y - y0] }
        loops = turned.map { |l| Poly.clean_2d(l.map(&shift), [1e-3, @size * 1e-6].min) }.select { |l| l.size > 2 }
        mid = Poly.centroid_2d(loops[0])
        big = members.map { |f| @areas[f] }.max
        best = members.select { |f| @areas[f] >= big * 0.3 }.min_by do |f|
          x, y = shift.(spin.(middle(f, placed)))
          Math.hypot(x - mid[0], y - mid[1])
        end
        spot = shift.(spin.(middle(best, placed)))
        # Paper x, seen on the real face: turn back by the turn of the piece and of the face.
        fr = @flat[best][0]
        _, _, fc, fs = placed[best]
        ux = (c * fc) - (s * fs)
        uy = -((s * fc) + (c * fs))
        x = (fr.x * ux) + (fr.y * uy)
        unless settled
          y = fr.z.cross(x)
          up = x.z + (2 * y.z)
          up = x.x + (2 * y.y) if up.abs < 1e-3
          return square_up(outlines, folds, members, placed, a + Math::PI) if up.negative?
        end
        local = middle_of(best)
        Piece.new(loops: loops, folds: folds.map { |f| f.map { |p| shift.(spin.(p)) } }, spot: spot,
                  place: Frame.new(fr.point(*local), x, fr.z.cross(x)), width: x1 - x0, height: y1 - y0)
      end

      # A point well inside a face, in the face's own flat coordinates.
      def middle_of(f)
        @middles ||= {}
        @middles[f] ||= begin
          at = @flat[f][1]
          pts = @faces[f][0].map { |i| at[i] }
          c = Poly.centroid_2d(pts)
          holes = @faces[f][1..].map { |h| h.map { |i| at[i] } }
          if Poly.inside_2d?(pts, *c) && holes.none? { |h| Poly.inside_2d?(h, *c) } then c
          else
            t = @tris[f].max_by { |i| Poly.area_2d(i.map { |v| at[v] }).abs }.map { |v| at[v] }
            [t.sum(&:first) / 3, t.sum(&:last) / 3]
          end
        end
      end

      def middle(f, placed)
        x, y = middle_of(f)
        _, at, c, s = placed[f]
        v = @faces[f][0][0]
        px, py = @flat[f][1][v]
        [at[v][0] + ((x - px) * c) - ((y - py) * s), at[v][1] + ((x - px) * s) + ((y - py) * c)]
      end
    end

    # Rows of pieces with a gap between them. Gives the lower left corner of each.
    def rows(sizes, gap)
      area = sizes.sum { |w, h| (w + gap) * (h + gap) }
      wide = [Math.sqrt(area * 1.6), sizes.map(&:first).max].max * (1 + 1e-9)
      x = y = tall = 0.0
      sizes.map do |w, h|
        if x.positive? && x + w > wide
          y += tall + gap
          x = tall = 0.0
        end
        at = [x, y]
        x += w + gap
        tall = h if h > tall
        at
      end
    end

    # ---- laying parts on sheets --------------------------------------------------------

    # Packs rectangles: keeps every largest free rectangle of each sheet (the "maxrects" method).
    module Packing
      MOST = 4000

      module_function

      # sizes: [[w, h] or nil]. Gives [[sheet, x, y, turned] or nil, ...] and the number of sheets.
      # Several orders are tried and the fullest result wins.
      def run(sizes, wide, high, turn)
        ids = sizes.each_index.select { |i| sizes[i] && (fits?(sizes[i], wide, high) || (turn && fits?(sizes[i].reverse, wide, high))) }
        return [Array.new(sizes.size), 0] if ids.empty?

        orders = [->((w, h)) { [w, h].max }, ->((w, h)) { w * h }, ->((w, h)) { w + h }, ->((w, h)) { [w, h].min }, ->((_, h)) { h }]
        tries = orders.product(%i[tight low])
        tries = tries.first(ids.size > 1200 ? 1 : 3) if ids.size > 300
        best = nil
        tries.each do |order, rule|
          list = ids.sort_by { |i| [-order.(sizes[i]).round(3), -sizes[i].sum.round(3), i] }
          put, full = pack(list, sizes, wide, high, turn, rule)
          score = [full.size, -full.sum { |a| a * a }]
          best = [score, put, full.size] if best.nil? || (score <=> best[0]).negative?
          break if ids.size > 1 && full.size == 1 && full[0] > wide * high * 0.9
        end
        [sizes.each_index.map { |i| best[1][i] }, best[2]]
      end

      def fits?(size, wide, high) = size[0] <= wide + 1e-6 && size[1] <= high + 1e-6

      def pack(list, sizes, wide, high, turn, rule)
        sheets = []
        full = []
        put = {}
        list.each do |i|
          w, h = sizes[i]
          k = nil
          spot = nil
          sheets.each_with_index do |free, s|
            spot = find(free, w, h, turn, rule) and break k = s
          end
          unless spot
            k = sheets.size
            sheets << [[0.0, 0.0, wide, high]]
            full << 0.0
            spot = find(sheets[k], w, h, turn, rule)
          end
          x, y, turned = spot
          w, h = h, w if turned
          sheets[k] = take(sheets[k], x, y, w, h)
          full[k] += w * h
          put[i] = [k, x, y, turned]
        end
        [put, full]
      end

      def find(free, w, h, turn, rule)
        best = nil
        spot = nil
        free.each do |x, y, fw, fh|
          [false, true].each do |t|
            next if t && (!turn || (w - h).abs < 1e-9)

            a, b = t ? [h, w] : [w, h]
            next if a > fw + 1e-6 || b > fh + 1e-6

            short, long = [fw - a, fh - b].minmax
            score = rule == :low ? (y + b) + (x * 1e-6) : short + (long * 1e-6)
            next if best && score >= best

            best = score
            spot = [x, y, t]
          end
        end
        spot
      end

      def take(free, x, y, w, h)
        x1 = x + w
        y1 = y + h
        kept = []
        cut = []
        free.each do |r|
          rx, ry, rw, rh = r
          rx1 = rx + rw
          ry1 = ry + rh
          next kept << r if rx >= x1 - 1e-7 || rx1 <= x + 1e-7 || ry >= y1 - 1e-7 || ry1 <= y + 1e-7

          cut << [rx, ry, x - rx, rh] if x - rx > 1e-6
          cut << [x1, ry, rx1 - x1, rh] if rx1 - x1 > 1e-6
          cut << [rx, ry, rw, y - ry] if y - ry > 1e-6
          cut << [rx, y1, rw, ry1 - y1] if ry1 - y1 > 1e-6
        end
        # Only the new ones can lie inside another.
        cut = cut.sort_by { |r| -r[2] * r[3] }.each_with_object([]) { |r, l| l << r unless l.any? { |o| holds?(o, r) } }
        kept + cut.reject { |r| kept.any? { |o| holds?(o, r) } }
      end

      def holds?(o, r)
        o[0] <= r[0] + 1e-7 && o[1] <= r[1] + 1e-7 && o[0] + o[2] >= r[0] + r[2] - 1e-7 && o[1] + o[3] >= r[1] + r[3] - 1e-7
      end
    end

    # Where every part goes. Gives [[sheet, x, y, angle, width, height, to the origin in x, in y] or nil, ...] and the
    # number of sheets: the lower left corner and size of the turned part, and from there to the origin of its frame.
    def arrange(parts, wide, high, gap, turning, packing)
      put, count = Packing.run(parts.map { |p| [p.width + gap, p.height + gap] }, wide + gap, high + gap, turning != 'none')
      put = put.each_with_index.map do |(sheet, x, y, turned), k|
        w, h = turned ? [parts[k].height, parts[k].width] : [parts[k].width, parts[k].height]
        sheet && [sheet, x, y, turned ? 90 : 0, w, h, w / 2, h / 2]
      end
      # One part alone lies well in the corner already.
      packing == 'tight' && (parts.size > 1 || count.zero?) ? TightNest.run(parts, wide, high, gap, turning, [put, count]) : [put, count]
    end

    # A flat part, ready to be laid down. frame: its own plane, with the origin in the middle of its box, at the bottom.
    SheetPart = Struct.new(:shape, :frame, :width, :height, :thick, :area, :rims, :holes, :lines, :labels, keyword_init: true)

    # square: turn every part so that its box is as small as possible.
    def sheet_part(shape, number, square)
      case shape
      when Curve
        check_flat(shape, "Part #{number}")
        pts = shape.points
        area = Poly.area_vector(pts).length
        n = Poly.area_vector(pts).normalize
        rims = [pts]
      else
        mesh = Coerce.convert(shape, :mesh)
        raise CricketError, "Part #{number} is empty" if mesh.faces.empty?

        shape = mesh unless shape.is_a?(Instance)
        pts = mesh.verts
        raise CricketError, "Part #{number} has points that are not ordinary numbers" unless pts.all?(&:finite?)

        n, area = broad_side(mesh)
        rims = mesh.loops(mesh.faces.each_index.max_by { |i| mesh.face_area(i) }).map { |l| mesh.points_of(l) }
      end
      raise CricketError, "Part #{number} has no area" if n.length < 0.5 || area < 1e-6

      frame = Frame.from_normal(pts[0], facing_up(n))
      flat = pts.map { |p| frame.local(p) }
      frame = frame.spin(-best_turn(flat.map { |p| [p.x, p.y] }) * 180 / Math::PI) if square || frame.z.z.abs < 0.9999
      flat = pts.map { |p| frame.local(p) }
      x0, x1 = flat.map(&:x).minmax
      y0, y1 = flat.map(&:y).minmax
      z0, z1 = flat.map(&:z).minmax
      SheetPart.new(shape: shape, frame: frame.at(frame.point((x0 + x1) / 2, (y0 + y1) / 2, z0)), width: x1 - x0, height: y1 - y0,
                    thick: z1 - z0, area: area, rims: rims, holes: [], lines: [], labels: [])
    end

    # A place with room for a label: [x, y] in the part's own plane.
    def label_spot(part)
      loops = (part.rims + (part.shape.is_a?(Curve) ? part.holes.map(&:points) : [])).map { |l| l.map { |p| q = part.frame.local(p); [q.x, q.y] } }
      roomiest(loops)
    end

    # The point furthest from every edge, near enough. loops = [outline, *holes].
    def roomiest(loops)
      few = loops.map { |l| l.size > 80 ? l.each_slice((l.size / 80.0).ceil).map(&:first) : l }
      boxes = loops.map { |l| box_of(l) }
      room = lambda do |x, y|
        next -1.0 unless Poly.inside_2d?(loops[0], x, y)

        # Only loops whose box is nearer than the nearest edge so far can matter.
        far = boxes.map { |a, b, c, d| Math.hypot([a - x, x - b, 0.0].max, [c - y, y - d, 0.0].max) }
        next -1.0 if (1...loops.size).any? { |k| far[k].zero? && Poly.inside_2d?(loops[k], x, y) }

        near = Float::INFINITY
        far.each_with_index { |d, k| near = [near, Poly.distance_2d(few[k], x, y)].min if d < near }
        near
      end
      x0, x1, y0, y1 = box_of(loops[0])
      best = Poly.centroid_2d(loops[0])
      most = room.(*best)
      return best if most >= [x1 - x0, y1 - y0].min * 0.35

      [9, 5, 5].each do |n|
        dx = (x1 - x0) / n
        dy = (y1 - y0) / n
        cx = x0
        cy = y0
        n.times do |i|
          n.times do |j|
            x = cx + (dx * (i + 0.5))
            y = cy + (dy * (j + 0.5))
            d = room.(x, y)
            best, most = [x, y], d if d > most * 1.02 && d.positive?
          end
        end
        x0 = best[0] - dx
        x1 = best[0] + dx
        y0 = best[1] - dy
        y1 = best[1] + dy
      end
      best
    end

    # Direction and area of the largest flat side of a plate.
    def broad_side(mesh)
      groups = [] # [normal, area facing it, area facing away]
      sides = mesh.faces.each_index.map { |i| mesh.loops(i).sum(V3::O) { |l| Poly.area_vector(mesh.points_of(l)) } }
      sides.sort_by { |v| -v.length2 }.each do |v|
        a = v.length
        next if a < 1e-12

        u = v / a
        if (g = groups.find { |k| k[0].dot(u).abs > 0.9999 }) then g[g[0].dot(u).positive? ? 1 : 2] += a
        elsif groups.size < 40 then groups << [u, a, 0.0]
        end
      end
      g = groups.max_by { |k| k[1..].max } or return [V3::O, 0.0]
      [g[0], g[1..].max]
    end

    # Hands holes or lines out to the parts: row by row when there is a row for each part, or
    # otherwise to the smallest part they lie on. Returns how many found no part.
    def hand_out(rows, parts, field)
      all = rows.flatten.compact
      raise CricketError, "#{field.to_s.capitalize} need ordinary numbers" unless all.all? { |c| c.points.all?(&:finite?) }
      raise CricketError, 'Every hole must be a closed curve' if field == :holes && !all.all? { |c| c.closed && c.points.size > 2 }

      if rows.size == parts.size && (rows.size > 1 || parts.size == 1)
        rows.each_with_index { |r, i| parts[i][field].concat([r].flatten.compact) }
        return 0
      end
      all.count do |c|
        next false if c.points.empty?

        near = parts.select do |p|
          c.points.each_with_index.all? do |q, i|
            next true if i.positive? && i < c.points.size - 1 && (i % 7).positive? # a few points are enough

            l = p.frame.local(q)
            l.x.abs <= (p.width / 2) + 0.01 && l.y.abs <= (p.height / 2) + 0.01 && l.z.between?(-1.0, p.thick + 1)
          end
        end
        near = near.select { |p| !p.shape.is_a?(Curve) || p.shape.contains?(c.points[c.points.size / 2]) } if near.size > 1
        part = near.min_by(&:area)
        part[field] << c if part
        part.nil?
      end
    end

    # ---- letters made of single lines ------------------------------------------------------

    # Capitals are 6 high, small letters 4, tails go down to -2. In a stroke "x,y" is a point and
    # "x,y,rx,ry,from,to" an arc in degrees; strokes are split by |. The first number is the width.
    module Strokes
      GLYPHS = {
        'A' => '4;0,0 2,6 4,0|0.7,2.1 3.3,2.1', 'B' => '4;0,3.2 2.5,3.2 2.5,4.6,1.4,1.4,-90,90 0,6 0,0 2.4,0 2.4,1.6,1.6,1.6,-90,90',
        'C' => '4;2.3,3,2.3,3,45,315', 'D' => '4;0,0 0,6 1.5,6 1.5,3,2.5,3,90,-90 0,0', 'E' => '3.4;3.4,6 0,6 0,0 3.4,0|0,3.1 2.8,3.1',
        'F' => '3.3;3.3,6 0,6 0,0|0,3.1 2.8,3.1', 'G' => '4.5;2.3,3,2.3,3,45,345 4.5,2.8 2.7,2.8', 'H' => '4;0,0 0,6|4,0 4,6|0,3.1 4,3.1',
        'I' => '1.6;0,0 1.6,0|0.8,0 0.8,6|0,6 1.6,6', 'J' => '3;3,6 3,1.6 1.5,1.6,1.5,1.6,0,-180', 'K' => '4;0,0 0,6|4,6 0,2.2|1.5,3.62 4,0',
        'L' => '3.3;0,6 0,0 3.3,0', 'M' => '5;0,0 0,6 2.5,2 5,6 5,0', 'N' => '4;0,0 0,6 4,0 4,6', 'O' => '4.7;2.35,3,2.35,3,90,450',
        'P' => '4;0,0 0,6 2.4,6 2.4,4.4,1.6,1.6,90,-90 0,2.8', 'Q' => '4.7;2.35,3,2.35,3,90,450|2.9,1.5 4.7,-0.4',
        'R' => '4;0,0 0,6 2.4,6 2.4,4.4,1.6,1.6,90,-90 0,2.8|2.2,2.8 4,0', 'S' => '4;2,4.5,1.8,1.5,30,270 2,1.5,2,1.5,90,-150',
        'T' => '4;0,6 4,6|2,6 2,0', 'U' => '4;0,6 0,2 2,2,2,2,180,360 4,6', 'V' => '4;0,6 2,0 4,6', 'W' => '6;0,6 1.5,0 3,5 4.5,0 6,6',
        'X' => '4;0,0 4,6|0,6 4,0', 'Y' => '4;0,6 2,3 4,6|2,3 2,0', 'Z' => '4;0,6 4,6 0,0 4,0',
        '0' => '3.8;1.9,3,1.9,3,90,450', '1' => '2.6;0,4.7 1.5,6 1.5,0|0.4,0 2.6,0', '2' => '3.8;1.9,4.25,1.8,1.75,165,-45 0,0 3.8,0',
        '3' => '3.8;1.9,4.55,1.6,1.45,150,-90 1.9,1.55,1.9,1.55,90,-150', '4' => '4;3,0 3,6 0,1.8 4,1.8',
        '5' => '3.8;3.5,6 0.6,6 0.35,3.3 1.8,1.95,2,1.95,135,-150', '6' => '3.8;3.2,6 3.2,1.9,3.2,4.1,90,180 1.9,1.9,1.9,1.9,180,540',
        '7' => '3.8;0,6 3.8,6 1.3,0', '8' => '3.8;1.9,4.55,1.6,1.45,-90,270|1.9,1.55,1.9,1.55,90,450',
        '9' => '3.8;0.6,0 0.6,4.1,3.2,4.1,-90,0 1.9,4.1,1.9,1.9,0,360',
        'a' => '3.2;1.6,2,1.6,2,0,360|3.2,4 3.2,0', 'b' => '3.2;0,6 0,0|1.6,2,1.6,2,180,540', 'c' => '3;1.7,2,1.7,2,45,315',
        'd' => '3.2;1.6,2,1.6,2,0,360|3.2,6 3.2,0', 'e' => '3.3;0,2 3.3,2 1.65,2,1.65,2,0,315', 'f' => '2.1;2,4.9,1.2,1.1,75,180 0.8,0|0,4 2,4',
        'g' => '3.2;1.6,2,1.6,2,0,360|3.2,4 3.2,-0.5 1.7,-0.5,1.5,1.5,0,-150', 'h' => '3.2;0,6 0,0|0,2.4 1.6,2.4,1.6,1.6,180,0 3.2,0',
        'i' => '0.4;0.2,0 0.2,4|0.2,5.2 0.2,5.7', 'j' => '1.4;1.2,4 1.2,-0.9 0.1,-0.9,1.1,1.1,0,-105|1.2,5.2 1.2,5.7',
        'k' => '3.1;0,0 0,6|3,4 0,1.5|1.2,2.5 3.1,0', 'l' => '1.1;0.2,6 0.2,0.9 1.1,0.9,0.9,0.9,180,270',
        'm' => '5;0,0 0,4|0,2.7 1.25,2.7,1.25,1.3,180,0 2.5,0|2.5,2.7 3.75,2.7,1.25,1.3,180,0 5,0', 'n' => '3.2;0,0 0,4|0,2.4 1.6,2.4,1.6,1.6,180,0 3.2,0',
        'o' => '3.4;1.7,2,1.7,2,90,450', 'p' => '3.2;0,4 0,-2|1.6,2,1.6,2,180,540', 'q' => '3.2;3.2,4 3.2,-2|1.6,2,1.6,2,0,360',
        'r' => '2.3;0,0 0,4|0,2.4 1.5,2.4,1.5,1.6,180,60', 's' => '3;1.5,3,1.4,1,30,270 1.5,1,1.5,1,90,-150', 't' => '2.1;0.8,5.6 0.8,1 1.8,1,1,1,180,285|0,4 2,4',
        'u' => '3.2;0,4 0,1.6 1.6,1.6,1.6,1.6,180,360|3.2,4 3.2,0', 'v' => '3.2;0,4 1.6,0 3.2,4', 'w' => '4.8;0,4 1.2,0 2.4,3.4 3.6,0 4.8,4',
        'x' => '3.2;0,0 3.2,4|0,4 3.2,0', 'y' => '3.2;0,4 1.6,0|3.2,4 0.8,-2', 'z' => '3;0,4 3,4 0,0 3,0', ' ' => '1.6;',
        '.' => '0.4;0.2,0.2,0.2,0.2,0,360', ',' => '0.6;0.5,0.4 0.1,-0.9', ':' => '0.4;0.2,0.4,0.2,0.2,0,360|0.2,3.4,0.2,0.2,0,360',
        ';' => '0.6;0.5,0.4 0.1,-0.9|0.4,3.4,0.2,0.2,0,360', '-' => '2.2;0,2.6 2.2,2.6', '_' => '3.6;0,-0.8 3.6,-0.8', '+' => '3;0,2.6 3,2.6|1.5,1.1 1.5,4.1',
        '=' => '3;0,1.9 3,1.9|0,3.4 3,3.4', '/' => '3;0,-0.6 3,6.6', '\\' => '3;0,6.6 3,-0.6', '|' => '0.4;0.2,-1 0.2,7', '(' => '1.4;1.4,6.8 1.9,3,1.9,3.9,105,255',
        ')' => '1.4;0,6.8 -0.5,3,1.9,3.9,75,-75', '[' => '1.4;1.4,6.8 0,6.8 0,-0.8 1.4,-0.8', ']' => '1.4;0,6.8 1.4,6.8 1.4,-0.8 0,-0.8',
        '<' => '3;3,4.6 0,2.6 3,0.6', '>' => '3;0,4.6 3,2.6 0,0.6', '#' => '4;1,0 1.6,6|2.8,0 3.4,6|0,2 3.8,2|0.4,4 4.2,4',
        '*' => '2.6;1.3,3 1.3,6|0,3.75 2.6,5.25|0,5.25 2.6,3.75', "'" => '0.4;0.2,4.4 0.2,6', '"' => '1.2;0.1,4.4 0.1,6|1.1,4.4 1.1,6',
        '!' => '0.4;0.2,1.6 0.2,6|0.2,0.2,0.2,0.2,0,360', '?' => '3.2;1.6,4.4,1.6,1.6,165,-45 1.6,2.5 1.6,1.6|1.6,0.2,0.2,0.2,0,360',
        '%' => '4.4;0.4,0 4,6|1,4.9,1,1.1,0,360|3.4,1.1,1,1.1,0,360', '&' => '4.2;4.2,0 0.95,4.1 1.8,4.8,1.15,1.2,215,-45 0.55,2.6 1.55,1.45,1.45,1.45,130,315 4,2.8',
        '@' => '5.8;4.1,2.8,1.3,1.4,0,360|4.1,2.8,1.3,1.4,0,0 5.4,1.9 2.9,2.8,2.9,3.2,-16,270', '°' => '1.6;0.8,5.2,0.8,0.8,0,360', '²' => '1.9;0.95,5.1,0.9,0.9,165,-45 0,3 1.9,3',
        '³' => '1.9;0.9,5.25,0.75,0.75,150,-90 0.9,3.7,0.95,0.8,90,-150', '×' => '2.8;0.2,1.2 2.6,3.8|0.2,3.8 2.6,1.2',
        "\0" => '3.4;0,0 3.4,0 3.4,6 0,6 0,0'
      }.freeze
      PLAIN = ['àáâãäåçèéêëìíîïñòóôõöøùúûüýÿÀÁÂÃÄÅÇÈÉÊËÌÍÎÏÑÒÓÔÕÖØÙÚÛÜÝ–—−‘’“”', 'aaaaaaceeeeiiiinoooooouuuuyyAAAAAACEEEEIIIINOOOOOOUUUUY\-\-\-\'\'""'].freeze
      GAP = 1.5
      LINE = 9.5

      module_function

      # Strokes of one letter: [width, [[points, closed, smooth], ...]]
      def glyph(char)
        @glyphs ||= {}
        @glyphs[char] ||= begin
          wide, rest = GLYPHS.fetch(char) { GLYPHS["\0"] }.split(';', 2)
          [wide.to_f, rest.split('|').map { |s| stroke(s) }]
        end
      end

      def stroke(text)
        round = false
        pts = text.split.flat_map do |t|
          x, y, rx, ry, from, to = t.split(',').map(&:to_f)
          next [[x, y]] unless rx

          round = true
          n = [((to - from).abs / 15).ceil, 1].max
          Array.new(n + 1) { |i| a = (from + ((to - from) * i / n)) * Math::PI / 180; [x + (rx * Math.cos(a)), y + (ry * Math.sin(a))] }
        end
        pts = pts.chunk_while { |a, b| Math.hypot(a[0] - b[0], a[1] - b[1]) < 1e-6 }.map(&:first)
        closed = pts.size > 3 && Math.hypot(pts[0][0] - pts[-1][0], pts[0][1] - pts[-1][1]) < 1e-6
        pts.pop if closed
        [pts, closed, round]
      end

      # Curves for one text. The plane's origin is the middle of the text, or the start of its first line.
      def write(text, frame, height, centred)
        size = height / 6.0
        lines = text.tr(*PLAIN).split(/\r?\n/).map { |l| l.gsub("\t", '    ').gsub(/[[:cntrl:]]/, '') }
        lines.each_with_index.flat_map do |line, row|
          letters = line.each_char.map { |c| glyph(c) }
          wide = letters.sum(&:first) + (GAP * [letters.size - 1, 0].max)
          x = centred ? -wide / 2 : 0.0
          y = (centred ? ((lines.size - 1) * LINE / 2) - 3 : 0.0) - (row * LINE)
          letters.flat_map do |w, strokes|
            here = x
            x += w + GAP
            strokes.map do |pts, closed, smooth|
              Curve.new(pts.map { |px, py| frame.point((here + px) * size, (y + py) * size) }, closed: closed, smooth: smooth)
            end
          end
        end
      end
    end
  end
end
