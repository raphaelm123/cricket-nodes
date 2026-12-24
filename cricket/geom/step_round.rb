# frozen_string_literal: true

module Cricket
  class StepFile
    # Finds the double curved round shapes in a mesh: strips that lie next to each other round one axis form a torus
    # (a bend in a tube, a ring), a sphere, or any other turned shape; facets on one ball form a piece of a sphere.
    module Turning
      SMOOTH = 18.0 # degrees; what turns more than this along the profile is a real edge
      FAN = 8       # triangles round one point that make the tip of a cone

      # A piece of a turned surface. grid: rows of [face, corners] as in Band. ends: does it end on the axis?
      # profile: [[radius, height], ...] for the rings, and what it is: [:ball, middle, radius], [:ring, middle, large radius, small radius] or [:free].
      Turned = Struct.new(:grid, :axis, :origin, :profile, :shape, :out, :bands, keyword_init: true) do
        def faces = grid.flatten(1)
        def ball? = shape[0] == :ball
      end
      # Any piece of a ball.
      Ball = Struct.new(:list, :middle, :radius, :out) do
        def faces = list.map { |f| [f, nil] }
      end

      # Where a ring or a bend is level, a whole row of its facets lies in one plane and has become one face. It is cut into
      # facets again, but only when the shape goes on smoothly on both sides.
      def open_rings(taken)
        found = @loops.each_index.filter_map { |f| rings_of(f)&.then { |o, i| [f, o, i] if [o, i].all? { |l| smooth_beyond?(f, l) } } }
        return [] if found.empty?

        faces = @m.faces.dup
        holes = @m.holes.dup
        out = found.map do |f, outer, inner|
          holes.delete(f)
          quads = outer.each_cons(2).zip(inner.each_cons(2)).map { |(a, b), (c, d)| [a, b, d, c] }
          at = [f] + (faces.size...(faces.size + quads.size - 1)).to_a
          quads.each_with_index { |q, k| faces[at[k]] = q }
          at.each { |k| taken[k] = true }
          c = circle(outer.map { |v| @m.verts[v] })
          r = circle(inner.map { |v| @m.verts[v] })
          # Corners 3 and 0 on ring one (outer), 2 and 1 on ring two.
          Band.new(faces: at.zip(quads).map { |k, (a, b, d, e)| [k, [b, d, e, a]] }, axis: c[2], low: c[0], high: r[0], r_low: c[1], r_high: r[1], out: true)
        end
        @m = Mesh.new(@m.verts, faces, holes: holes)
        neighbours
        out
      end

      # The two arcs or circles round a flat face, both as corners in the direction of the outline. nil when it is something else.
      def rings_of(f)
        a, b, more = @loops[f]
        return if more

        if b
          return if a.size != b.size || a.size < 8

          b = b.reverse
          k = b.each_index.min_by { |i| @m.verts[b[i]].distance(@m.verts[a[0]]) }
          b = b.rotate(k)
          pair = [a + [a[0]], b + [b[0]]]
          return pair if coaxial?(*pair) && beside?(*pair)

          return
        end
        n = a.size / 2
        return if a.size.odd? || n < 4

        n.times do |k|
          l = a.rotate(k)
          pair = [l.first(n), l.last(n).reverse]
          next unless coaxial?(*pair) && beside?(*pair)

          return pair
        end
        nil
      end

      def coaxial?(a, b)
        c, d = [a, b].map { |l| circle(l.map { |v| @m.verts[v] }) }
        c && d && c[0].distance(d[0]) < ROUND && (c[1] - d[1]).abs > ROUND
      end

      # Do the corners of both lie on the same rays?
      def beside?(a, b)
        o = circle(a.map { |v| @m.verts[v] })[0]
        a.zip(b).all? { |p, q| (@m.verts[p] - o).normalize.distance((@m.verts[q] - o).normalize) < 1e-4 }
      end

      def smooth_beyond?(f, line)
        n = @m.face_normal(f)
        line.each_cons(2).all? do |a, b|
          g = [@after[[a, b]], @after[[b, a]]].compact.map(&:first).find { |x| x != f }
          g && @loops[g].size == 1 && n.dot(@m.face_normal(g)) > Math.cos(TURN * Math::PI / 180)
        end
      end

      # The tips of cones: triangles round one point, as strips whose upper ring is that point.
      def find_fans(taken)
        out = []
        @loops.each_index do |f|
          next if taken[f] || @loops[f].size > 1 || @loops[f][0].size != 3

          l = @loops[f][0]
          found = (0..2).filter_map { |k| fan(f, l.rotate(k), taken) }.max_by { |b| b.faces.size } or next
          found.faces.each { |g, _| taken[g] = true }
          out << found
        end
        out
      end

      # l: the tip, then the two corners on the ring.
      def fan(f, l, taken)
        tip = l[0]
        on = spread(f, tip, taken, { f => true }) { |a| [a[2], tip] }
        back = on[-1] == :whole ? [] : spread(f, tip, taken, on.to_h { |g, _| [g, true] }.merge(f => true)) { |a| [tip, a[1]] }
        on.pop if (whole = on[-1] == :whole)
        return if back.include?(:whole)

        list = back.reverse + [[f, l]] + on
        return if list.size < FAN

        ring = list.map { |_, t| t[1] } + (whole ? [] : [list[-1][1][2]])
        c = circle(ring.map { |v| @m.verts[v] }) or return
        way = @m.verts[tip] - c[0]
        return if way.length < 1e-3 || way.cross(c[2]).length > ROUND

        axis = way.normalize
        n = @m.face_normal(f)
        # Seen from outside the ring runs from corner 3 to corner 0, the tip is both 1 and 2.
        Band.new(faces: list.map { |g, t| [g, [t[2], tip, tip, t[1]]] }, axis: axis, low: c[0], high: @m.verts[tip], r_low: c[1], r_high: 0.0, out: n.dot(@m.verts[l[1]] - c[0]).positive?)
      end

      def spread(f, tip, taken, seen)
        out = []
        t = @loops[f][0].rotate(@loops[f][0].index(tip))
        n = @m.face_normal(f)
        first = seen.keys[0]
        loop do
          a, b = yield(t)
          g, = @after[[b, a]]
          return out << :whole if g == first && out.size > 1
          return out if g.nil? || taken[g] || seen[g] || @loops[g].size > 1 || @loops[g][0].size != 3

          k = @m.face_normal(g)
          return out if n.dot(k) < Math.cos(TURN * Math::PI / 180)

          seen[g] = true
          t = @loops[g][0].rotate(@loops[g][0].index(tip))
          out << [g, t]
          n = k
        end
      end

      # ---- strips next to each other ---------------------------------------------------------

      def low_edges(b) = b.faces.map { |_, c| [c[3], c[0]].minmax }
      def high_edges(b) = b.faces.map { |_, c| [c[1], c[2]].minmax }

      # Takes the strips that belong together out of @bands and gives the turned shapes made of them.
      def find_turned
        at = Hash.new { |h, k| h[k] = [] }
        @bands.each { |b| [[b.r_low, low_edges(b)], [b.r_high, high_edges(b)]].each { |r, l| at[l.sort] << b if r > ROUND } }
        left = @bands.to_h { |b| [b.object_id, b] }
        out = []
        @bands.each do |b|
          next unless left.delete(b.object_id)

          chain = [b]
          closed = climb(chain, at, left, :after)
          climb(chain, at, left, :before) unless closed
          out.concat(cut_up(chain, closed)) if chain.size > 2
        end
        used = out.flat_map(&:faces).to_h { |f, _| [f, true] } # by face: some strips were turned round, which makes new ones
        @bands = @bands.reject { |b| used[b.faces[0][0]] }
        out
      end

      # Goes on from the end of the chain. Every strip is turned the way of the first one. => did it come round?
      def climb(chain, at, left, side)
        loop do
          b = side == :after ? chain[-1] : chain[0]
          r, edges = side == :after ? [b.r_high, high_edges(b)] : [b.r_low, low_edges(b)]
          return false if r < ROUND

          near = at[edges.sort].reject { |o| o.equal?(b) || same_strip?(o, b) }
          return false unless near.size == 1

          o = near[0]
          return true if side == :after && chain.size > 2 && same_strip?(o, chain[0])
          return false unless left.key?(o.object_id) && o.axis.cross(b.axis).length < 1e-5

          left.delete(o.object_id)
          o = flipped(o) unless (side == :after ? low_edges(o) : high_edges(o)).sort == edges.sort
          side == :after ? chain << o : chain.unshift(o)
        end
      end

      def same_strip?(a, b) = a.faces[0][0] == b.faces[0][0] || a.faces.any? { |f, _| f == b.faces[0][0] }

      def flipped(b) = Band.new(faces: b.faces.map { |f, c| [f, c.rotate(2)] }, axis: b.axis * -1, low: b.high, high: b.low, r_low: b.r_high, r_high: b.r_low, out: b.out)

      # The chain as a grid, its profile, and that profile in pieces of one kind.
      def cut_up(chain, closed)
        axis = chain[0].axis
        origin = chain[0].low
        rows = lined_up(chain) or return []
        h = ->(p) { (p - origin).dot(axis) }
        pts = [[chain[0].r_low, 0.0]] + chain.map { |b| [b.r_high, h.(b.high)] }
        return [] if chain.any? { |b| (b.low - origin).cross(axis).length > ROUND }

        n = chain.size
        if closed
          if (c = Cutting.fit(pts, 0, n, ROUND, TURN * Math::PI / 180, whole: true)) && c[0] > c[2] + ROUND
            half = n / 2
            return [[0, half], [half, n]].flat_map { |a, b| patches(chain, rows, pts, a, b, [:ring, *c], axis, origin) }
          end
          k = (0...n).max_by { |i| bend(pts[i - 1 < 0 ? n - 1 : i - 1], pts[i], pts[i + 1]).abs }
          chain, rows = chain.rotate(k), rows.rotate(k)
          pts = pts[0...n].rotate(k).then { |l| l + [l[0]] }
        end
        out = []
        i = 0
        while i < n
          j = Cutting.reach(i + 3, n) { |q| round_part(pts, i, q) }
          if j
            c = round_part(pts, i, j)
            cuts = c[3].abs > Math::PI * 1.05 ? [i, (i + j) / 2, j] : [i, j]
            shape = c[0].abs < ROUND ? [:ball, c[1], c[2]] : [:ring, *c.first(3)]
            cuts.each_cons(2) { |a, b| out.concat(patches(chain, rows, pts, a, b, shape, axis, origin)) }
          else
            j = i + 1
            j += 1 while j < n && bend(pts[j - 1], pts[j], pts[j + 1]).abs < SMOOTH && !(Cutting.reach(j + 3, n) { |q| round_part(pts, j, q) }&.>= j + 5)
            if j - i > 2
              # A long free profile would come round to itself.
              cuts = closed && j - i == n ? [i, (i + j) / 2, j] : [i, j]
              cuts.each_cons(2) { |a, b| out.concat(patches(chain, rows, pts, a, b, [:free, out.size], axis, origin)) }
            end
          end
          i = j
        end
        out
      end

      # A circle through part of the profile that a file can hold: a ball on the axis, or a ring that does not reach it.
      def round_part(pts, i, j)
        c = Cutting.fit(pts, i, j, ROUND, TURN * Math::PI / 180) or return
        c if c[0].abs < ROUND || c[0] > c[2] + ROUND
      end

      def bend(a, b, c)
        u, v = [b[0] - a[0], b[1] - a[1]], [c[0] - b[0], c[1] - b[1]]
        Math.atan2((u[0] * v[1]) - (u[1] * v[0]), (u[0] * v[0]) + (u[1] * v[1])) * 180 / Math::PI
      end

      # Every row in the order of the first, so that columns run on from one to the next.
      def lined_up(chain)
        rows = [chain[0].faces]
        chain.each_cons(2) do |a, b|
          by = b.faces.to_h { |f, c| [[c[3], c[0]].minmax, [f, c]] }
          row = rows[-1].map { |_, c| by[[c[1], c[2]].minmax] }
          return nil if row.any?(&:nil?)

          rows << row
        end
        rows
      end

      # Rows a...b, in pieces that go round no more than half.
      def patches(chain, rows, pts, a, b, shape, axis, origin)
        part = rows[a...b]
        r = pts[a..b].each_with_index.max_by { |q, _| q[0] }[1]
        ring = part[r.zero? ? 0 : r - 1].map { |_, c| r.zero? ? [c[3], c[0]] : [c[2], c[1]] }
        mid = origin + (axis * pts[a + r][1])
        sum = ring.sum { |p, q| turn(@m.verts[p] - mid, @m.verts[q] - mid) }
        wide = (ring.size / (sum > 181 ? (sum / 180.5).ceil : 1).to_f).ceil
        shape = [shape[0], *shape[1..], pts[a..b]] if shape[0] == :free
        out = chain[a].out
        n = @m.face_normal(part[0][0][0])
        if shape[0] == :ring
          p = @m.verts[part[0][0][1][3]]
          arm = p - (origin + (axis * (p - origin).dot(axis)))
          hub = origin + (axis * shape[2]) + (arm.normalize * shape[1])
          out = n.dot(p - hub).positive?
        elsif shape[0] == :ball
          out = n.dot(@m.verts[part[0][0][1][3]] - (origin + (axis * shape[1]))).positive?
        end
        (0...ring.size).each_slice(wide).map do |cols|
          Turned.new(grid: part.map { |row| row.values_at(*cols) }, axis: axis, origin: origin, profile: pts[a..b], shape: shape, out: out, bands: chain[a...b])
        end
      end

      # ---- pieces of a ball, whatever the facets look like ---------------------------------------------------

      def find_balls
        tried = {}
        @turned.each { |t| t.faces.each { |f, _| tried[f] = true } }
        busy = tried.dup
        around = @loops.map { |ls| ls.flat_map { |l| l.each_index.map { |i| @after[[l[i], l[i - 1]]]&.first } }.compact.uniq }
        strips = @bands.each_with_object({}) { |b, h| b.faces.each { |f, _| h[f] = b } }
        by = Hash.new { |h, k| h[k] = [] }
        @loops.each_with_index { |ls, f| ls.flatten.each { |v| by[v] << f } }
        out = []
        @loops.each_index do |f|
          next if tried[f] || @loops[f].size > 1

          ball = around[f].reject { |g| busy[g] }.lazy.filter_map { |g| through(f, g) }.filter_map { |c, r| grow(f, c, r, around, busy) }.first
          tried[f] = true
          next unless ball

          list, c, r = ball
          list.each { |g| tried[g] = true }
          mine = list.to_h { |g| [g, true] }
          inner = list.flat_map { |g| @loops[g][0] }.uniq.count { |v| by[v].all? { |g| mine[g] } }
          next if inner < 2 || list.size < 8
          # A ball that takes only some strips of a cylinder or cone is chance: the corners of a rounded cube also lie on a large ball.
          next if list.filter_map { |g| strips[g] }.uniq(&:object_id).any? { |b| b.faces.any? { |g, _| !mine[g] } }

          list.each { |g| busy[g] = true }
          out << Ball.new(list, c, r, @m.face_normal(f).dot(@m.verts[@loops[f][0][0]] - c).positive?)
        end
        out
      end

      # The ball through face f and the corner of g that is furthest from its plane.
      def through(f, g)
        a, b, c = @loops[f][0].values_at(0, @loops[f][0].size / 3, @loops[f][0].size * 2 / 3).map { |v| @m.verts[v] }
        n = @m.face_normal(f)
        return if n.dot(@m.face_normal(g)) < Math.cos(TURN * Math::PI / 180)

        d = @loops[g][0].map { |v| @m.verts[v] }.max_by { |p| (p - a).dot(n).abs }
        u, v, w = b - a, c - a, d - a
        k = 2 * u.dot(v.cross(w))
        return if k.abs < 1e-9

        o = ((v.cross(w) * u.dot(u)) + (w.cross(u) * v.dot(v)) + (u.cross(v) * w.dot(w))) / k
        [a + o, o.length] if o.length < 1e5
      end

      def grow(f, c, r, around, busy)
        # A large face is a flat side of something else, even when its corners lie on the ball.
        on = lambda do |g|
          l = @loops[g][0].map { |v| @m.verts[v] }
          @loops[g].size == 1 && l.all? { |p| (p.distance(c) - r).abs < ROUND } && l.all? { |p| p.distance(l[0]) < r * 0.6 }
        end
        return unless on.(f)

        seen = { f => true }
        queue = [f]
        until queue.empty?
          g = queue.pop
          n = @m.face_normal(g)
          around[g].each do |h|
            next if seen[h] || busy[h] || n.dot(@m.face_normal(h)) < Math.cos(TURN * Math::PI / 180) || !on.(h)

            seen[h] = true
            queue << h
          end
        end
        [seen.keys, c, r] if seen.size > 7
      end

      # ---- the edges round these shapes ------------------------------------------------------------------------

      # The kind of every edge of a round shape: [:arc, middle, radius, axis], [:curve, number, its points, normal] or :line.
      def edges_of(s)
        out = {}
        put = ->(a, b, k) { out[[a, b]] = out[[b, a]] = k unless a == b }
        case s
        when Band
          s.faces.each do |_, c|
            put.(c[1], c[2], [:arc, s.high, s.r_high, s.axis])
            put.(c[3], c[0], [:arc, s.low, s.r_low, s.axis])
            put.(c[0], c[1], :line)
            put.(c[2], c[3], :line)
          end
        when Turned
          s.grid.each_with_index do |row, i|
            row.each do |_, c|
              put.(c[3], c[0], [:arc, s.origin + (s.axis * s.profile[i][1]), s.profile[i][0], s.axis])
              put.(c[1], c[2], [:arc, s.origin + (s.axis * s.profile[i + 1][1]), s.profile[i + 1][0], s.axis])
            end
          end
          # The outer sides: which corners those are depends on the way the columns run.
          one, two = s.grid[0].values_at(0, 1).map { |f| f && f[1] }
          run = two.nil? || [two[0], two[1]].sort == [one[2], one[3]].sort
          [[0, *(run ? [0, 1] : [2, 3])], [-1, *(run ? [2, 3] : [0, 1])]].each do |col, x, y|
            line = s.grid.map { |row| row[col][1].values_at(x, y) }
            k = meridian(s, line)
            line.each { |a, b| put.(a, b, k) }
          end
        when Ball
          mine = s.list.to_h { |f| [f, true] }
          s.list.each do |f|
            l = @loops[f][0]
            l.each_index do |i|
              a, b = l[i - 1], l[i]
              g, = @after[[b, a]]
              put.(a, b, ball_edge(s, g, a, b)) unless mine[g]
            end
          end
        end
        out
      end

      # The curve along one side of a turned shape.
      def meridian(s, line)
        far = line.flatten.map { |v| @m.verts[v] }.max_by { |p| (p - s.origin).cross(s.axis).length }
        arm = far - (s.origin + (s.axis * (far - s.origin).dot(s.axis)))
        x = arm.normalize
        z = x.cross(s.axis).normalize
        return [:arc, s.origin + (s.axis * s.shape[1]), s.shape[2], z] if s.ball?
        return [:arc, s.origin + (s.axis * s.shape[2]) + (x * s.shape[1]), s.shape[3], z] if s.shape[0] == :ring

        pts = s.profile.map { |r, h| s.origin + (s.axis * h) + (x * r) }
        [:curve, pts.values_at(0, pts.size / 2, -1).flat_map { |p| p.to_a.map { |v| v.round(3) } }, pts, z]
      end

      # Where a ball meets the flat face g, or another round shape.
      def ball_edge(ball, g, a, _)
        o = @of[g]
        if o.is_a?(Ball)
          n = (o.middle - ball.middle)
          return :line if n.length < ROUND

          n = n.normalize
        elsif o then return @wants[o][[a, _]] || :line
        else n = @m.face_normal(g)
        end
        d = (@m.verts[a] - ball.middle).dot(n)
        r2 = (ball.radius**2) - (d * d)
        r2 > 1e-9 ? [:arc, ball.middle + (n * d), Math.sqrt(r2), n] : :line
      end

      # Round shapes whose neighbours cannot follow them become flat facets again, a turned shape first its strips.
      def settle
        loop do
          where
          @wants = {}.compare_by_identity
          list = @bands + @turned + @balls
          list.each { |s| @wants[s] = edges_of(s) }
          bad = {}.compare_by_identity
          list.each { |s| s.faces.each { |f, _| check(s, f, bad) } }
          return if bad.empty?

          worst = bad.keys
          back = worst.grep(Turned)
          if back.any? # their strips may still do
            gone = @turned.select { |t| back.any? { |b| (b.bands.map(&:object_id) & t.bands.map(&:object_id)).any? } }
            @turned -= gone
            @bands += gone.flat_map(&:bands).uniq(&:object_id).flat_map { |b| halves(b) }
          else
            balls = worst.grep(Ball)
            balls.any? ? @balls.reject! { |b| balls.any? { |x| x.equal?(b) } } : @bands.reject! { |b| bad[b] }
          end
        end
      end

      def check(s, f, bad)
        @loops[f].each do |l|
          l.each_index do |i|
            a, b = l[i - 1], l[i]
            g, = @after[[b, a]]
            o = @of[g]
            next if o.equal?(s)

            k = @wants[s][[a, b]] || :line
            unless agree?(k, o ? @wants[o][[a, b]] || :line : nil, g)
              bad[s] = true
              bad[o] = true if o
            end
          end
        end
      end

      # other: what the round neighbour wants, or nil for the flat face g.
      def agree?(kind, other, g)
        return kind == :line || flat_on?(kind, g) if other.nil?
        return kind == other if kind == :line || other == :line
        return kind[0] == other[0] && kind[1] == other[1] if kind[0] == :curve || other[0] == :curve

        kind[1].distance(other[1]) < ROUND * 2 && (kind[2] - other[2]).abs < ROUND * 2 && kind[3].cross(other[3]).length < 1e-4
      end

      def flat_on?(kind, g) = @m.face_normal(g).cross(kind[3]).length < 1e-5

      # ---- in the file --------------------------------------------------------------------------------------------

      def surface_of(s)
        return [add("SPHERICAL_SURFACE('',#{place(s.middle, V3::Z)},#{n(s.radius)})"), s.out] if s.is_a?(Ball)
        return [add("SPHERICAL_SURFACE('',#{place(s.origin + (s.axis * s.shape[1]), s.axis)},#{n(s.shape[2])})"), s.out] if s.ball?
        return [add("TOROIDAL_SURFACE('',#{place(s.origin + (s.axis * s.shape[2]), s.axis)},#{n(s.shape[1])},#{n(s.shape[3])})"), s.out] if s.shape[0] == :ring

        face, c = s.grid[0][0]
        k = @wants[s][[c[0], c[1]]] || @wants[s][[c[2], c[3]]]
        c = c.rotate(2).reverse if k.nil? || @wants[s][[c[0], c[1]]].nil? # c[0] low and c[1] high on the side with the curve
        p = @m.verts[s.profile[0][0] > s.profile[1][0] ? c[0] : c[1]]
        on = (@m.verts[c[1]] - @m.verts[c[0]])
        same = s.axis.cross(p - s.origin).cross(on).dot(@m.face_normal(face)).positive?
        [add("SURFACE_OF_REVOLUTION('',#{spline(k)},#{add("AXIS1_PLACEMENT('',#{point(s.origin)},#{way(s.axis)})")})"), same]
      end

      # A smooth curve through the points of a profile. It leaves the axis square to it.
      def spline(kind)
        (@splines ||= {})[kind[1]] ||= begin
          pts = kind[2]
          h = pts.each_cons(2).map { |a, b| a.distance(b) }
          u = pts.each_cons(2).map { |a, b| (b - a).normalize }
          ways = pts.each_index.map { |i| i.zero? || i == h.size ? nil : ((u[i - 1] * h[i]) + (u[i] * h[i - 1])).normalize }
          mirror = ->(w, v) { w ? (v * (2 * w.dot(v))) - w : v }
          ways[0] = mirror.(ways[1], u[0])
          ways[-1] = mirror.(ways[-2], u[-1])
          poles = [pts[0]]
          h.each_index { |i| poles << (pts[i] + (ways[i] * (h[i] / 3))) << (pts[i + 1] - (ways[i + 1] * (h[i] / 3))) }
          poles << pts[-1]
          at = h.each_with_object([0.0]) { |l, a| a << (a[-1] + l) }
          add("B_SPLINE_CURVE_WITH_KNOTS('',3,(#{poles.map { |p| point(p) }.join(',')}),.UNSPECIFIED.,.F.,.F.,(#{[4, *[2] * (h.size - 1), 4].join(',')}),(#{at.map { |v| n(v) }.join(',')}),.UNSPECIFIED.)")
        end
      end

      # A ball without neighbours has no edges of its own, so it gets one great circle between two halves.
      def whole_ball(ball)
        o, r = ball.middle, ball.radius
        a, b = [V3::X, -V3::X].map { |v| add("VERTEX_POINT('',#{point(o + (v * r))})") }
        circle = add("CIRCLE('',#{place(o, V3::Z, V3::X)},#{n(r)})")
        one, two = add("EDGE_CURVE('',#{a},#{b},#{circle},.T.)"), add("EDGE_CURVE('',#{b},#{a},#{circle},.T.)")
        surface = add("SPHERICAL_SURFACE('',#{place(o, V3::Z)},#{n(r)})")
        [true, false].map do |up|
          list = (up == ball.out ? [[one, true], [two, true]] : [[two, false], [one, false]]).map { |e, s| add("ORIENTED_EDGE('',*,*,#{e},#{s ? '.T.' : '.F.'})") }
          add("ADVANCED_FACE('',(#{add("FACE_OUTER_BOUND('',#{add("EDGE_LOOP('',(#{list.join(',')}))")},.T.)")}),#{surface},#{ball.out ? '.T.' : '.F.'})")
        end
      end
    end
  end
end
