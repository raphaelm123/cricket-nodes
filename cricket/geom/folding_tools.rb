# frozen_string_literal: true

require_relative 'folding'

module Cricket
  module Folding
    module_function

    # Pairs of panels that pass through each other. Panels that only touch do not count.
    def collisions(mesh, limit: 10_000)
      pts = mesh.verts
      n = pts.size
      edges = edge_faces(mesh)
      return [] if edges.empty?

      long = edges.keys.map { |k| a, b = k.divmod(n); pts[a].distance(pts[b]) }
      cell = long.sum / long.size
      return [] if cell <= 0

      box = ->(ps) { Mesh.bounds_of(ps).flat_map { |p| [(p.x / cell).floor, (p.y / cell).floor, (p.z / cell).floor] } }
      each_cell = lambda do |ps, &run|
        x0, y0, z0, x1, y1, z1 = box.(ps)
        return if (x1 - x0 + 1) * (y1 - y0 + 1) * (z1 - z0 + 1) > 20_000

        x0.upto(x1) { |x| y0.upto(y1) { |y| z0.upto(z1) { |z| run.((((x * 1_000_003) + y) * 1_000_003) + z) } } }
      end
      tris = []
      grid = {}
      mesh.faces.each_with_index do |f, i|
        (f.size == 3 ? [f] : mesh.face_triangles(f)).each do |t|
          ps = t.map { |v| pts[v] }
          nrm = (ps[1] - ps[0]).cross(ps[2] - ps[0])
          next if nrm.length < 1e-12 * cell * cell

          each_cell.(ps) { |k| (grid[k] ||= []) << tris.size }
          tris << [i, f, ps, nrm.normalize]
        end
      end
      found = {}
      edges.each do |k, fs|
        a, b = k.divmod(n)
        p = pts[a]
        q = pts[b]
        near = []
        each_cell.([p, q]) { |c| near.concat(grid[c]) if grid[c] }
        near.uniq.each do |t|
          i, f, ps, nrm = tris[t]
          next if f.include?(a) || f.include?(b) || !through?(p, q, ps, nrm, cell * 1e-3)

          fs.each { |g| found[[i, g].minmax] = true }
        end
        break if found.size > limit
      end
      found.keys
    end

    # Does the line p-q go through the inside of a triangle?
    def through?(p, q, tri, nrm, tol)
      d = (p - tri[0]).dot(nrm)
      e = (q - tri[0]).dot(nrm)
      return false unless (d > tol && e < -tol) || (d < -tol && e > tol)

      x = p.lerp(q, d / (d - e))
      3.times.all? do |i|
        side = tri[i] - tri[i - 1]
        nrm.cross(side).normalize.dot(x - tri[i - 1]) > tol
      end
    end

    # The panels around every inner point, in order: { point => [[panel, the fold it leads to], ...] }
    def around(mesh)
      n = mesh.verts.size
      half = {}
      mesh.faces.each_with_index { |f, i| f.each_index { |j| half[(f[j - 1] * n) + f[j]] = i } }
      rim = {}
      half.each_key { |k| a, b = k.divmod(n); (rim[a] = rim[b] = true) unless half.key?((b * n) + a) }
      start = {}
      mesh.faces.each_with_index { |f, i| f.each { |v| start[v] ||= i } }
      start.reject { |v, _| rim[v] }.to_h do |v, first|
        ring = []
        f = first
        loop do
          face = mesh.faces[f]
          u = face[face.index(v) - 1]
          ring << [f, key(n, u, v)]
          f = half[(v * n) + u]
          break if f == first || ring.size > mesh.faces.size
        end
        [v, ring]
      end
    end

    def corner(mesh, face, v)
      f = mesh.faces[face]
      i = f.index(v)
      a = mesh.verts[f[i - 1]] - mesh.verts[v]
      b = mesh.verts[f[(i + 1) % f.size]] - mesh.verts[v]
      s = b.cross(a)
      t = Math.atan2(s.length, a.dot(b)) / DEG
      f.size > 3 && s.dot(Poly.area_vector(mesh.points_of(f))).negative? ? 360 - t : t # a corner that points inwards
    end

    Point = Struct.new(:at, :sum, :unfolds, :flat, :notes)

    # What every inner point can do on its own: angles adding up to 360 degrees unfold, and the rules of
    # Kawasaki and Maekawa say whether it can be pressed flat.
    def check(pattern, tolerance)
      around(pattern).map do |v, ring|
        angles = ring.map { |f, _| corner(pattern, f, v) }
        sum = angles.sum
        notes = []
        unfolds = (sum - 360).abs <= tolerance
        notes << "angles add up to #{sum.round(2)} instead of 360" unless unfolds
        folds = ring.each_index.reject { |i| pattern.creases[ring[i][1]].to_f.zero? }
        flat = true
        unless folds.empty?
          signs = folds.map { |i| pattern.creases[ring[i][1]].positive? ? 1 : -1 }
          # Sector i lies between fold i - 1 and fold i.
          sectors = folds.each_index.map do |j|
            from = folds[j - 1] + 1
            to = folds[j]
            (from <= to ? (from..to).to_a : (from...ring.size).to_a + (0..to).to_a).sum { |i| angles[i] }
          end
          rule = lambda do |ok, text|
            next if ok

            flat = false
            notes << text
          end
          if folds.size.odd? then rule.(false, "#{folds.size} folds meet, an odd number")
          elsif folds.size == 2 then rule.((sectors[0] - sectors[1]).abs <= 2 * tolerance, 'a fold changes direction')
          else
            odd = sectors.each_with_index.sum { |a, i| i.odd? ? a : 0 }
            even = sectors.sum - odd
            rule.((odd - even).abs <= 2 * tolerance, "every second angle adds up to #{odd.round(2)} and #{even.round(2)}, these must be equal")
            m = signs.count(-1)
            rule.((m - (signs.size - m)).abs == 2, "#{m} mountain and #{signs.size - m} valley folds, there must be 2 more of one kind")
            tight = sectors.each_index.any? do |i|
              s = sectors[i] + tolerance
              s < sectors[i - 1] && s < sectors[(i + 1) % sectors.size] && signs[i] == signs[i - 1]
            end
            rule.(!tight, 'the smallest angle lies between two folds of the same kind')
          end
        end
        Point.new(pattern.verts[v], sum, unfolds, flat && unfolds, notes)
      end
    end

    # Joins folds of one kind that run on in a straight line: [[from, to]]
    def runs(pattern, keys)
      n = pattern.verts.size
      at = pattern.verts
      ends = Hash.new { |h, k| h[k] = [] }
      keys.each { |k| k.divmod(n).each { |v| ends[v] << k } }
      left = keys.to_h { |k| [k, true] }
      keys.filter_map do |k|
        next unless left.delete(k)

        a, b = k.divmod(n)
        2.times do
          dir = (at[b] - at[a]).normalize
          while (nxt = ends[b].find { |e| left[e] && (at[e.divmod(n).sum - b] - at[b]).normalize.dot(dir) > 0.999999 })
            left.delete(nxt)
            b = nxt.divmod(n).sum - b
          end
          a, b = b, a
        end
        [at[a], at[b]]
      end
    end

    # Evenly spaced dashes with half a gap at both ends, so that no two folds are cut through where they meet.
    def dashes(from, to, dash, gap)
      l = from.distance(to)
      count = [(l / (dash + gap)).round, 1].max
      share = dash / (dash + gap)
      Array.new(count) { |i| Curve.new([(i + ((1 - share) / 2)) / count, (i + ((1 + share) / 2)) / count].map { |t| from.lerp(to, t) }) }
    end

    # Turns drawn lines into panels.
    class Drawing
      MOST = 4000
      RANK = { free: 0, border: 1, valley: 2, mountain: 3 }.freeze

      attr_reader :notes

      # lines: { mountain: [Curve], valley: [...], border: [...], free: [...] }
      def initialize(lines, gap)
        @notes = []
        segs = lines.flat_map do |kind, curves|
          curves.flat_map { |c| (c.closed ? [*c.points, c.points[0]] : c.points).each_cons(2).map { |a, b| [a, b, kind] } }
        end
        raise CricketError, 'There are no lines' if segs.empty?
        raise CricketError, "That is #{segs.size} lines. Use at most #{MOST}" if segs.size > MOST

        pts = segs.flat_map { |a, b, _| [a, b] }
        raise CricketError, 'A point is not a real number' unless pts.all?(&:finite?)

        lo, hi = Mesh.bounds_of(pts)
        @size = lo.distance(hi)
        raise CricketError, 'The lines have no size' if @size < 1e-6 || @size > 1e10

        @frame = plane(pts)
        @gap = [gap.clamp(1e-3, @size / 20), @size * 1e-9].max
        off = pts.map { |p| (p - @frame.origin).dot(@frame.z).abs }.max
        raise CricketError, 'The lines do not lie in one flat plane' if off > [@gap, @size * 1e-4].max

        @segs = segs.map { |a, b, k| [*[a, b].map { |p| q = @frame.local(p); [q.x, q.y] }, k] }
      end

      def pattern
        corners
        split
        prune
        faces = panels
        raise CricketError, 'The lines close no panel. Draw the border too, or raise Gap so that ends meet' if faces.empty?

        build(faces)
      end

      private

      def plane(pts)
        c = Poly.average(pts)
        a = pts.max_by { |p| p.distance(c) }
        u = (a - c).normalize
        b = pts.max_by { |p| (p - c).cross(u).length }
        n = u.cross(b - c)
        raise CricketError, 'All lines run along one straight line' if n.length < @size * 1e-6

        n = -n if [n.z, n.y, n.x].find { |v| v.abs > 1e-6 * n.length }.negative?
        Frame.from_normal(c, n)
      end

      # Numbers the points; points closer than the gap become one.
      def spot(x, y)
        i = (x / @gap).floor
        j = (y / @gap).floor
        best = nil
        (i - 1).upto(i + 1) do |p|
          (j - 1).upto(j + 1) do |q|
            @cells[(p * 1_000_003) + q]&.each do |k|
              d = Math.hypot(@at[k][0] - x, @at[k][1] - y)
              best = [d, k] if d <= @gap && (best.nil? || d < best[0])
            end
          end
        end
        return best[1] if best

        (@cells[(i * 1_000_003) + j] ||= []) << @at.size
        @at << [x, y]
        @at.size - 1
      end

      def corners
        @at = []
        @cells = {}
        @lines = @segs.filter_map do |a, b, kind|
          p = spot(*a)
          q = spot(*b)
          [p, q, kind] unless p == q
        end
        @lines = @lines.group_by { |a, b, _| [a, b].minmax }.map { |(a, b), l| [a, b, l.map(&:last).max_by { |k| RANK[k] }] }
      end

      # Cuts every line where another one crosses it or ends on it.
      def split
        cuts = Array.new(@lines.size) { [] }
        boxes = @lines.map { |a, b, _| [*[@at[a][0], @at[b][0]].minmax, *[@at[a][1], @at[b][1]].minmax] }
        order = boxes.each_index.sort_by { |i| boxes[i][0] }
        order.each_with_index do |i, k|
          bi = boxes[i]
          (k + 1).upto(order.size - 1) do |m|
            j = order[m]
            bj = boxes[j]
            break if bj[0] > bi[1] + @gap
            next if bj[2] > bi[3] + @gap || bi[2] > bj[3] + @gap

            cross(i, j, cuts)
          end
        end
        @edges = {}
        @lines.each_with_index do |(a, b, kind), i|
          chain = [[0.0, a], *cuts[i], [1.0, b]].sort_by(&:first).map(&:last)
          chain.each_cons(2) do |p, q|
            next if p == q

            k = [p, q].minmax
            @edges[k] = kind if @edges[k].nil? || RANK[kind] > RANK[@edges[k]]
          end
        end
      end

      def cross(i, j, cuts)
        a, b = @lines[i]
        c, d = @lines[j]
        ends = false
        [[c, i, a, b], [d, i, a, b], [a, j, c, d], [b, j, c, d]].each do |v, line, p, q|
          next ends = true if v == p || v == q

          t = along(@at[v], @at[p], @at[q]) or next
          cuts[line] << [t, v]
          ends = true
        end
        return if ends

        ax, ay = @at[a]
        rx = @at[b][0] - ax
        ry = @at[b][1] - ay
        sx = @at[d][0] - @at[c][0]
        sy = @at[d][1] - @at[c][1]
        w = (rx * sy) - (ry * sx)
        return if w.abs < 1e-12 * Math.hypot(rx, ry) * Math.hypot(sx, sy)

        ex = @at[c][0] - ax
        ey = @at[c][1] - ay
        t = ((ex * sy) - (ey * sx)) / w
        u = ((ex * ry) - (ey * rx)) / w
        return unless t.between?(0, 1) && u.between?(0, 1)

        v = spot(ax + (rx * t), ay + (ry * t))
        cuts[i] << [t, v]
        cuts[j] << [u, v]
      end

      # Position of a point on a line, if it lies on it.
      def along(p, a, b)
        dx = b[0] - a[0]
        dy = b[1] - a[1]
        l2 = (dx * dx) + (dy * dy)
        t = (((p[0] - a[0]) * dx) + ((p[1] - a[1]) * dy)) / l2
        return unless t.positive? && t < 1

        t if Math.hypot(a[0] + (dx * t) - p[0], a[1] + (dy * t) - p[1]) <= @gap
      end

      # Lines that end in the middle of a panel cannot fold it.
      def prune
        @near = Hash.new { |h, k| h[k] = [] }
        @edges.each_key { |a, b| @near[a] << b; @near[b] << a }
        loose = @near.keys.select { |v| @near[v].size == 1 }
        lost = 0
        while (v = loose.pop)
          next unless @near[v].size == 1

          w = @near[v].pop
          @near[w].delete(v)
          @edges.delete([v, w].minmax)
          lost += 1
          loose << w if @near[w].size == 1
        end
        @notes << "#{lost} line#{'s' if lost > 1} left out: #{lost > 1 ? 'they end' : 'it ends'} inside a panel. Raise Gap if the ends should meet" if lost.positive?
      end

      def panels
        turn = @near.transform_values { nil }
        @near.each do |v, list|
          x, y = @at[v]
          turn[v] = list.sort_by { |w| Math.atan2(@at[w][1] - y, @at[w][0] - x) }
        end
        half = {}
        loops = []
        @edges.each_key do |e|
          [e, e.reverse].each do |a, b|
            next if half[[a, b]]

            ring = []
            until half[[a, b]]
              half[[a, b]] = loops.size
              ring << a
              list = turn[b]
              a, b = b, list[list.index(a) - 1] # the next line clockwise keeps the panel on the left
            end
            loops << ring
          end
        end
        faces = loops.each_with_index.select { |r, _| r.size > 2 && Poly.area_2d(r.map { |v| @at[v] }) > @gap * @gap }
        island(faces, half)
      end

      # Keeps what hangs together with the largest panel, and takes out holes: panels with nothing but
      # border around them that lie inside the rest.
      def island(faces, half)
        ids = faces.to_h { |r, i| [i, r] }
        beside = ids.transform_values { |r| r.each_index.map { |j| [half[[r[j], r[j - 1]]], @edges[[r[j], r[j - 1]].minmax]] } }
        holes = ids.keys.select { |i| beside[i].all? { |_, k| k == :border } && beside[i].any? { |g, _| ids[g] } }
        holes.each { |i| ids.delete(i) }
        return [] if ids.empty?

        first = ids.keys.max_by { |i| Poly.area_2d(ids[i].map { |v| @at[v] }) }
        seen = { first => true }
        stack = [first]
        while (i = stack.pop)
          beside[i].each { |g, _| (seen[g] = true) && stack << g if ids[g] && !seen[g] }
        end
        lost = ids.size - seen.size
        @notes << "#{lost} panel#{'s' if lost > 1} left out, not joined to the rest along an edge" if lost.positive?
        seen.keys.sort.map { |i| ids[i] }
      end

      def build(faces)
        paper = Paper.new
        faces.each do |r|
          r.each { |v| paper.at(v, *@at[v]) }
          paper.panel(*r)
        end
        used = faces.flatten.to_h { |v| [v, true] }
        @edges.each do |(a, b), kind|
          paper.fold(a, b, { mountain: -180, valley: 180 }[kind] || 0) if used[a] && used[b]
        end
        flat = paper.pattern
        Pattern.new(flat.verts.map { |p| @frame.point(p.x, p.y) }, flat.faces, flat.creases)
      end
    end
  end
end
