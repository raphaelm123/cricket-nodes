# frozen_string_literal: true

require_relative 'isosurface'

module Cricket
  # Meshes a field of numbers with crisp edges (dual contouring). Marching cubes can only put
  # points on grid lines, so it rounds off every edge raggedly. Here each cube the skin passes
  # through gets a point of its own, placed where the flat pieces of skin around it meet: on the
  # edge or in the corner itself. Between them lie mostly even, four-sided faces.
  #
  # The directions come from the grid numbers alone. Near an edge the numbers bend, so every
  # difference is taken on the side where they run straightest.
  module Dual
    PULL = 0.01 # keeps points near the middle of their skin where nothing else fixes them
    SLACK = 0.5 # in cubes: how far a point on an edge may leave its own
    FINISH = 3 # rounds of putting points back on the exact skin
    TURN = 0.8 # cosine: faces around a point that differ more belong to different sides of an edge
    # Flat pieces that touch a round skin meet about 0.25 * reach * turn beside it, those of an edge on it.
    ROUND = 0.18
    SHARP = 0.03
    FOLD = 0.5 # cosine: a face that turns more than this from the skin is folded over
    ROUNDS = 4 # of evening out, once along edges and once over the skin between them

    module_function

    # Same input as Isosurface.march: x fastest, inside where negative, outermost layer outside.
    # crisp: where the skin turns more than this many degrees at once, it is an edge.
    def mesh(values, nx, ny, nz, origin, cell, crisp: 50, soften: 45, field: nil)
      Run.new(values, nx, ny, nz, origin, cell, crisp, field).mesh(soften)
    end

    # For each corner pattern of a cube: which skin (0, 1, ...) every crossed edge belongs to, or nil.
    def skins
      @skins ||= Array.new(256) do |mask|
        up = {}
        Isosurface.case_for(mask).then do |tris, middles, edges|
          edges.each { |e| up[e] = e }
          root = ->(e) { e = up[e] while up[e] != e; e }
          tris.each { |t| l = t.flat_map { |e| e < 12 ? [e] : [middles[e - 12][0]] }; l.each { |e| up[root.(e)] = root.(l[0]) } }
          names = {}
          Array.new(12) { |e| up[e] && (names[root.(e)] ||= names.size) }
        end
      end.freeze
    end

    class Run
      def initialize(values, nx, ny, nz, origin, cell, crisp, field = nil)
        @field = field
        @v = values
        @n = [nx, ny, nz]
        @step = [1, nx, nx * ny]
        @o = origin
        @cell = cell.to_f
        @slopes = {}
        @cross = {}
        @turn = Math.cos(crisp * Math::PI / 180)
        @points = []
        @edge = [] # is this point on an edge?
        @of = {} # [cube, skin] => point number
        @mids = {}
      end

      def mesh(soften)
        cross_edges
        return Mesh.new([], []) if @cross.empty?

        place_points
        loops = @cross.map { |key, c| face(key, c) }
        even_out(loops)
        finish(loops) if @field
        faces = []
        @cross.each_value.with_index { |c, i| cut(loops[i], c, faces) }
        Mesh.new(@points, faces, soften: soften)
      end

      private

      # ---- where grid lines pass through the skin ------------------------------------------

      # @cross[node * 3 + axis] = [x, y, z, nx, ny, nz, does the line run outwards?], in grid steps
      def cross_edges
        v = @v
        inside = @inside = v.map(&:negative?)
        nx, ny, nz = @n
        sx, sy, sz = @step
        nz.times do |k|
          ny.times do |j|
            a = (k * sz) + (j * sy) - 1
            i = -1
            while (i += 1) < nx
              a += 1
              s = inside[a]
              cross(a, 0, a + sx, i, j, k, s) if i < nx - 1 && inside[a + sx] != s
              cross(a, 1, a + sy, i, j, k, s) if j < ny - 1 && inside[a + sy] != s
              cross(a, 2, a + sz, i, j, k, s) if k < nz - 1 && inside[a + sz] != s
            end
          end
        end
      end

      def cross(a, axis, b, i, j, k, outwards)
        v0 = @v[a]
        v1 = @v[b]
        g0 = slope(a, i, j, k)
        g1 = slope(b, axis.zero? ? i + 1 : i, axis == 1 ? j + 1 : j, axis == 2 ? k + 1 : k)
        s0 = g0[axis]
        s1 = g1[axis]
        d0 = v1 - v0 - s0
        d1 = v0 - v1 + s1
        t = v0 / (v0 - v1)
        g = nil
        limit = 0.01 * @cell
        # Two straight pieces that meet between the nodes: find where the right one crosses.
        if (d0 > limit && d1 > limit) || (d0 < -limit && d1 < -limit)
          t0 = s0.abs > 1e-9 ? -v0 / s0 : nil
          t1 = s1.abs > 1e-9 ? 1 - (v1 / s1) : nil
          t0 = nil if t0 && !t0.between?(0, 1)
          t1 = nil if t1 && !t1.between?(0, 1)
          first = (d0 > 0) == (v0 < 0)
          if t0 && t1 then t, g = (t0 < t1) == first ? [t0, g0] : [t1, g1]
          elsif t0 then t = t0; g = g0
          elsif t1 then t = t1; g = g1
          end
        end
        # On an edge a direction halfway between both sides is wrong: take the side that fits this line.
        g ||= (d0.abs < d1.abs ? g0 : g1) if apart?(g0, g1)
        if @field && (g || d0.abs > limit || d1.abs > limit)
          t, g = exact(axis, i, j, k, t, v0, v1) || [t, g]
        end
        x, y, z = g || [g0[0] + ((g1[0] - g0[0]) * t), g0[1] + ((g1[1] - g0[1]) * t), g0[2] + ((g1[2] - g0[2]) * t)]
        l = Math.sqrt((x * x) + (y * y) + (z * z))
        l = 1.0 if l < 1e-12
        @cross[(a * 3) + axis] = [axis.zero? ? i + t : i.to_f, axis == 1 ? j + t : j.to_f, axis == 2 ? k + t : k.to_f, x / l, y / l, z / l, outwards]
      end

      # Asks the shape itself where the line meets the skin, and which way the skin faces there.
      def exact(axis, i, j, k, t, v0, v1)
        rising = v0 < 0
        c = @cell
        x = @o.x + (i * c)
        y = @o.y + (j * c)
        z = @o.z + (k * c)
        far = 3 * c
        f = @field
        on = ->(q) { v = axis.zero? ? f.at(x + (q * c), y, z, far) : axis == 1 ? f.at(x, y + (q * c), z, far) : f.at(x, y, z + (q * c), far); rising ? v : -v }
        a = 0.0
        b = 1.0
        fa = -v0.abs
        fb = v1.abs
        most = (2 * (fb - fa)) + c # a shape that gives more than this does not know the place
        v = nil
        8.times do |n|
          t = n.zero? ? t.clamp(0.001, 0.999) : (n.odd? ? a - (fa * (b - a) / (fb - fa)) : (a + b) / 2)
          v = on.(t)
          break if v.abs < c * 1e-3
          return nil if v.abs > most

          if v < 0 then a = t; fa = v
          else b = t; fb = v
          end
        end
        x += t * c if axis.zero?
        y += t * c if axis == 1
        z += t * c if axis == 2
        v = -v unless rising
        e = c * 1e-3
        [t, [f.at(x + e, y, z, far) - v, f.at(x, y + e, z, far) - v, f.at(x, y, z + e, far) - v]]
      end

      def apart?(a, b)
        d = (a[0] * b[0]) + (a[1] * b[1]) + (a[2] * b[2])
        d <= 0 || d * d < 0.85 * ((a[0] * a[0]) + (a[1] * a[1]) + (a[2] * a[2])) * ((b[0] * b[0]) + (b[1] * b[1]) + (b[2] * b[2]))
      end

      def slope(a, i, j, k)
        @slopes[a] ||= [straightest(a, 1, i, @n[0]), straightest(a, @step[1], j, @n[1]), straightest(a, @step[2], k, @n[2])]
      end

      # The difference to the next or to the previous node, whichever side bends least.
      def straightest(a, s, i, n)
        v = @v
        c = v[a]
        f = i < n - 1 ? v[a + s] - c : nil
        b = i.positive? ? c - v[a - s] : nil
        return f || b unless f && b

        bf = i < n - 2 ? (v[a + s + s] - v[a + s] - f).abs : 1e30
        bb = i > 1 ? (b - v[a - s] + v[a - s - s]).abs : 1e30
        mid = (f - b).abs
        return (f + b) / 2 if mid <= bf && mid <= bb

        bf < bb ? f : b
      end

      # ---- one point per cube and skin ------------------------------------------------------

      def place_points
        sx, sy, sz = @step
        seen = {}
        @cross.each_key do |key|
          a, axis = key.divmod(3)
          s, t = axis.zero? ? [sy, sz] : axis == 1 ? [sx, sz] : [sx, sy]
          seen[a] = seen[a - s] = seen[a - t] = seen[a - s - t] = true
        end
        off = Array.new(8) { |c| (c & 1) + ((c >> 1 & 1) * sy) + ((c >> 2 & 1) * sz) }
        @slot = Isosurface::EDGES.map { |c, axis| (off[c] * 3) + axis }
        @mask = {}
        seen.each_key do |q|
          m = 0
          8.times { |c| m |= 1 << c if @inside[q + off[c]] }
          @mask[q] = m
          skins = Dual.skins[m]
          groups = {}
          12.times { |e| (s = skins[e]) && (groups[s] ||= []) << @cross[(q * 3) + @slot[e]] }
          k, r = q.divmod(sz)
          j, i = r.divmod(sy)
          groups.each do |s, list|
            sharp = edge?(list)
            at = meet(list, i, j, k, sharp)
            at = meet(list, i, j, k, sharp = false) if sharp && @field && bend?(list, *at)
            @of[(q * 4) + s] = put(*at, sharp)
          end
        end
      end

      def edge?(list)
        list.each_with_index do |a, i|
          i.times { |j| b = list[j]; return true if (a[3] * b[3]) + (a[4] * b[4]) + (a[5] * b[5]) < @turn }
        end
        false
      end

      # Is this not an edge but a round skin that turns a lot within one step? See onto_edge.
      def bend?(list, x, y, z)
        turn = list.combination(2).map { |a, b| (a[3] * b[3]) + (a[4] * b[4]) + (a[5] * b[5]) }.min
        reach = list.sum { |c| Math.sqrt(((c[0] - x)**2) + ((c[1] - y)**2) + ((c[2] - z)**2)) } / list.size
        d = off(V3.new(@o.x + (x * @cell), @o.y + (y * @cell), @o.z + (z * @cell)))
        d.abs > ROUND * reach * @cell * Math.acos(turn.clamp(-1.0, 1.0))
      end

      def put(x, y, z, sharp = false)
        @edge << sharp
        @points << V3.new(@o.x + (x * @cell), @o.y + (y * @cell), @o.z + (z * @cell))
        @points.size - 1
      end

      # The place closest to all the flat pieces, starting from the middle of their crossings.
      def meet(list, i, j, k, sharp)
        n = list.size.to_f
        cx = cy = cz = 0.0
        list.each { |c| cx += c[0]; cy += c[1]; cz += c[2] }
        cx /= n
        cy /= n
        cz /= n
        xx = yy = zz = (sharp ? PULL : 0.2) * n
        xy = xz = yz = bx = by = bz = 0.0
        list.each do |px, py, pz, x, y, z, _|
          d = ((px - cx) * x) + ((py - cy) * y) + ((pz - cz) * z)
          xx += x * x
          yy += y * y
          zz += z * z
          xy += x * y
          xz += x * z
          yz += y * z
          bx += d * x
          by += d * y
          bz += d * z
        end
        a = (yy * zz) - (yz * yz)
        b = (xz * yz) - (xy * zz)
        c = (xy * yz) - (xz * yy)
        det = (xx * a) + (xy * b) + (xz * c)
        x = cx + (((a * bx) + (b * by) + (c * bz)) / det)
        y = cy + (((b * bx) + (((xx * zz) - (xz * xz)) * by) + (((xy * xz) - (xx * yz)) * bz)) / det)
        z = cz + (((c * bx) + (((xy * xz) - (xx * yz)) * by) + (((xx * yy) - (xy * xy)) * bz)) / det)
        # Off an edge, points stay just inside their cube, so neighbours never fall together. On an edge
        # they may reach over a little, because the edge itself often passes beside the cube.
        s = sharp ? SLACK : -0.01
        [x.clamp(i - s, i + 1 + s), y.clamp(j - s, j + 1 + s), z.clamp(k - s, k + 1 + s)]
      end

      # ---- faces: one around every crossed grid line ------------------------------------------

      def face(key, cr)
        a, axis = key.divmod(3)
        p = @step[(axis + 1) % 3]
        q = @step[(axis + 2) % 3]
        bp = 1 << ((axis + 1) % 3)
        bq = 1 << ((axis + 2) % 3)
        cubes = [[a - p - q, bp | bq], [a - q, bq], [a, 0], [a - p, bp]]
        ids = cubes.map { |c, corner| @of[(c * 4) + Dual.skins[@mask[c]][EDGE[(corner * 3) + axis]]] }
        # The sides cubes share: across -q, +p, +q, -p
        way = [-q, p, q, -p]
        loop = []
        4.times do |s|
          loop << ids[s]
          m = between(a, @step[axis], way[s], key)
          loop << m if m
        end
        # Fanned from the extra point later on: a line past it would be shared by four faces.
        loop.rotate!(loop.index { |x| !ids.include?(x) }) if loop.size > 4
        cr[6] ? loop : [loop[0], *loop[1..].reverse]
      end

      def cut(loop, cr, faces)
        if loop.size == 4 then quad(loop, cr, faces)
        else (1..(loop.size - 2)).each { |t| faces << [loop[0], loop[t], loop[t + 1]] }
        end
      end

      # ---- evening out ----------------------------------------------------------------------

      # Points on edges move only along their edge, all others over the skin. Corners stay. Every
      # second step goes back a little further, which keeps the shape from shrinking.
      def even_out(loops)
        near = Array.new(@points.size) { [] }
        loops.each do |l|
          l.each_index do |i|
            a = l[i - 1]
            b = l[i]
            near[a] << b # each line is met once from either side
          end
        end
        ways = near.each_with_index.map do |l, i|
          next l unless @edge[i]

          e = l.select { |x| @edge[x] }
          e = along(i, e) if e.size > 2
          e.size == 2 && !corner?(i, e) ? e : nil
        end
        pts = @points
        ROUNDS.times do
          [0.5, -0.53].each do |s|
            pts = pts.each_with_index.map do |p, i|
              l = ways[i]
              next p if l.nil? || l.empty?

              x = y = z = 0.0
              l.each { |q| q = pts[q]; x += q.x; y += q.y; z += q.z }
              n = l.size
              V3.new(p.x + (((x / n) - p.x) * s), p.y + (((y / n) - p.y) * s), p.z + (((z / n) - p.z) * s))
            end
          end
        end
        @points = pts
      end

      # Evening out leaves points a little beside the skin, and edges a little wavy. Here every point asks the shape
      # itself how far off it is. A point on an edge goes to the line where both sides meet, one in a corner to the
      # spot where three do.
      def finish(loops)
        near = Array.new(@points.size) { [] }
        around = Array.new(@points.size) { [] }
        loops.each_with_index do |l, f|
          l.each_index { |i| near[l[i - 1]] << l[i]; around[l[i]] << f }
        end
        @round = Array.new(@points.size)
        FINISH.times do |round|
          normals = loops.map { |l| Poly.area_vector(l.map { |i| @points[i] }).normalize }
          sides = around.map { |fs| sides_of(fs, normals) }
          @points = @points.each_with_index.map { |p, i| settle(p, i, near[i], sides, loops, round) }
        end
      end

      # The directions the skin has around a point: one on smooth skin, two on an edge, three in a corner.
      def sides_of(faces, normals)
        out = []
        faces.each do |f|
          n = normals[f]
          home = out.max_by { |s| s[0].dot(n) }
          if home && home[0].normalize.dot(n) > TURN then home[0] += n; home[1] << f
          else out << [n, [f]]
          end
        end
        out.each { |s| s[0] = s[0].normalize }
      end

      def settle(p, i, near, sides, loops, round)
        own = sides[i]
        return p if own.any? { |n, _| n.zero? }

        last = round == FINISH - 1
        if own.size.between?(2, 3) && !@round[i]
          q = p
          if own.size == 2 && !last
            e = near.select { |k| sides[k].size > 1 && !@round[k] }
            e = along(i, e) if e.size > 2
            q = p + ((((@points[e[0]] + @points[e[1]]) / 2.0) - p) * 0.4) if e.size == 2 && !corner?(i, e)
          end
          moved = onto_edge(q, own, loops)
          return moved if moved.is_a?(V3) && moved.distance(p) < @cell * 0.9

          @round[i] = true if moved == :round
        end
        n = own.size == 1 ? own[0][0] : lean(p)
        return p if n.nil?

        q = p
        if !last && (own.size == 1 || @round[i])
          m = near.sum(V3::O) { |k| @points[k] } / near.size.to_f - p
          q = p + ((m - (n * m.dot(n))) * 0.4)
        end
        # Where the skin bends a lot within a step, one move is not enough.
        moved = onto_skin(q, n)
        moved = (n = lean(moved)) && onto_skin(moved, n) if moved && own.size > 1
        moved && moved.distance(p) < @cell * 0.9 ? moved : p
      end

      def off(q) = @field.at(q.x, q.y, q.z, 3 * @cell)

      # Which way the shape itself faces at a place.
      def lean(q, d = off(q))
        return nil if d.abs > @cell

        e = @cell * 1e-3
        far = 3 * @cell
        n = V3.new(@field.at(q.x + e, q.y, q.z, far) - d, @field.at(q.x, q.y + e, q.z, far) - d, @field.at(q.x, q.y, q.z + e, far) - d)
        n.length < e * 0.1 ? nil : n.normalize
      end

      def onto_skin(q, n)
        d = off(q)
        d.abs < @cell ? q - (n * d) : nil
      end

      # Looks a little way into each side, where the other one is not in the way, and lets the flat pieces found there meet.
      # => the place, nil when there is none, or :round when the skin only bends there: then it passes beside the meeting place.
      def onto_edge(q, sides, loops)
        ways = sides.map do |n, fs|
          way = fs.sum(V3::O) { |f| Poly.average(loops[f].map { |k| @points[k] }) } / fs.size.to_f - q
          way -= n * way.dot(n)
          return nil if way.length < @cell * 0.02

          way
        end
        reach = [ways.map(&:length).max, @cell * 0.35].min
        m, beside = where_met(q, ways.map { |w| w.normalize * [w.length, reach].min }, reach)
        return m unless m.is_a?(V3) && beside > SHARP
        return :round if beside > ROUND

        # An edge beside a round skin, or no edge at all? From closer by the first looks sharper and the second flatter.
        near = @cell * 0.08
        closer, beside = where_met(m, ways.map { |w| w.normalize * near }, near)
        closer.is_a?(V3) && beside < ROUND ? closer : :round
      end

      # => [the place, how far the skin passes beside it as a share of reach * turn]
      def where_met(q, ways, reach)
        planes = ways.map do |w|
          s = q + w
          d = off(s)
          n = lean(s, d) or return nil
          [n, d - w.dot(n)]
        end
        a, b, c = planes
        ab = a[0].dot(b[0])
        if c
          det = a[0].dot(b[0].cross(c[0]))
          return :round if det.abs < 0.15

          m = q + (((b[0].cross(c[0]) * -a[1]) + (c[0].cross(a[0]) * -b[1]) + (a[0].cross(b[0]) * -c[1])) / det)
        else
          k = 1 - (ab * ab)
          return :round if k < 0.05

          m = q + (a[0] * ((-a[1] + (ab * b[1])) / k)) + (b[0] * ((-b[1] + (ab * a[1])) / k))
        end
        [m, off(m).abs / (reach * Math.acos(ab.clamp(-1.0, 1.0)))]
      end

      # Of several neighbours on edges, the two that carry this edge on most directly.
      def along(i, list)
        p = @points[i]
        d = list.map { |x| (@points[x] - p).normalize }
        a, b = (0...list.size).to_a.combination(2).min_by { |u, v| d[u].dot(d[v]) }
        [list[a], list[b]]
      end

      def corner?(i, pair)
        p = @points[i]
        a, b = pair.map { |x| (@points[x] - p).normalize }
        a.dot(b) > -0.6
      end

      EDGE = Array.new(24) { |x| c, axis = x.divmod(3); Isosurface::EDGES.index([c, axis]) }.freeze

      # Where a cube side has inside corners only on a diagonal, two pieces of skin pass between the
      # same two cubes. A point of its own for each keeps them from sharing a line.
      def between(a, along, side, key)
        b = a + along
        return nil unless @inside[a] == @inside[b + side] && @inside[b] == @inside[a + side]

        i, o, dir = @inside[a] ? [a, b + side, 1] : [b, a + side, -1]
        @mids[[i, o]] ||= begin
          c1 = @cross[key]
          other = dir == 1 ? a : b
          c2 = @cross[(side.positive? ? other * 3 : (other + side) * 3) + @step.index(side.abs)]
          put((c1[0] + c2[0]) / 2, (c1[1] + c2[1]) / 2, (c1[2] + c2[2]) / 2)
        end
      end

      # Bent faces are folded along the diagonal that follows the skin best.
      def quad(l, cr, faces)
        w = l.map { |i| @points[i] }
        return faces << l if Poly.flat?(w)

        out = cr[3, 3]
        one = [fits(w[0], w[1], w[2], out), fits(w[0], w[2], w[3], out)].min
        two = [fits(w[1], w[2], w[3], out), fits(w[1], w[3], w[0], out)].min
        # Both ways lie well: then the fold whose middle is closest to the shape.
        if @field && one > FOLD && two > FOLD
          m = (w[0] + w[2]) * 0.5
          d = off(m)
          one = -d.abs
          two = -(d + (((w[1] + w[3]) * 0.5) - m).dot(Poly.area_vector(w).normalize)).abs
        end
        if one >= two then faces << [l[0], l[1], l[2]] << [l[0], l[2], l[3]]
        else faces << [l[1], l[2], l[3]] << [l[1], l[3], l[0]]
        end
      end

      def fits(a, b, c, n)
        ux = b.x - a.x
        uy = b.y - a.y
        uz = b.z - a.z
        vx = c.x - a.x
        vy = c.y - a.y
        vz = c.z - a.z
        x = (uy * vz) - (uz * vy)
        y = (uz * vx) - (ux * vz)
        z = (ux * vy) - (uy * vx)
        l = Math.sqrt((x * x) + (y * y) + (z * z))
        l < 1e-9 ? 0 : ((x * n[0]) + (y * n[1]) + (z * n[2])) / l
      end
    end
  end
end
