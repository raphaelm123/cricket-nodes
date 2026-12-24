# frozen_string_literal: true

require_relative 'mesh'

module Cricket
  # Cleaning up meshes: fewer triangles, larger flat faces, evenly sized triangles.
  module MeshTools
    MOST_IN = 250_000 # triangles
    MOST_OUT = 60_000

    module_function

    # Joined points and checked numbers. A closed mesh stays closed: shells that only touch are left apart.
    def tidy(mesh)
      raise CricketError, 'The mesh has points that are not real numbers' unless mesh.verts.all?(&:finite?)

      lo, hi = mesh.bounds
      size = lo.distance(hi)
      return Mesh.new([], []) if mesh.faces.empty? || size < 1e-9

      raise CricketError, 'The mesh is too large to work on' if size > 1e12

      m = mesh.weld([1e-3, size * 1e-6].min)
      !m.equal?(mesh) && mesh.closed? && !m.closed? ? mesh : m
    end

    def check_size(count)
      return if count <= MOST_IN

      raise CricketError, "This mesh has #{count} triangles, and this node takes at most #{MOST_IN}. Make it coarser first, for example with a lower resolution"
    end

    # A triangle mesh in plain number lists that can be changed in place. It works in its own units: the
    # shape is moved to the origin and scaled to a size of 1, so limits do not depend on the size of the model.
    #
    # line: pairs of points on an open border or a sharp edge => number of the chain they belong to.
    # kind: 0 = free, 1 = on a line, 2 = never moves (a corner, or a place where more than two faces meet).
    class Tri
      BIG = 1 << 24
      THIN = 1e-6  # (height / longest side)^2 below which a triangle has no direction of its own
      TILT = 0.09  # square of the cosine by which a triangle may turn in one step

      attr_reader :x, :y, :z, :t, :nx, :ny, :nz, :star, :kind, :line, :on_line, :scale, :origin, :live, :source

      # angle: edges sharper than this are lines. nil = only open borders, and their points may move.
      def initialize(mesh, angle)
        lo, hi = mesh.bounds
        @origin = lo.lerp(hi, 0.5)
        @scale = lo.distance(hi)
        @given = mesh.verts
        @source = (0...@given.size).to_a # the given point it still stands on, or nil
        ox, oy, oz = @origin.to_a
        @x = @given.map { |p| (p.x - ox) / @scale }
        @y = @given.map { |p| (p.y - oy) / @scale }
        @z = @given.map { |p| (p.z - oz) / @scale }
        @t = []
        mesh.triangles.each { |a, b, c| @t.push(a, b, c) unless a == b || b == c || c == a }
        n = @t.size / 3
        MeshTools.check_size(n)
        @live = n
        @star = Array.new(@x.size) { [] }
        n.times { |i| k = i * 3; @star[@t[k]] << i; @star[@t[k + 1]] << i; @star[@t[k + 2]] << i }
        @nx = Array.new(n, 0.0)
        @ny = Array.new(n, 0.0)
        @nz = Array.new(n, 0.0)
        @mark = Array.new(@x.size, 0)
        @tag = 0
        @near_t = []
        @near_n = []
        find_normals
        find_lines(angle)
      end

      def dead?(i) = @t[i * 3].nil?
      def key(a, b) = a < b ? (a * BIG) + b : (b * BIG) + a
      def line?(a, b) = @on_line[a] && @on_line[b] && @line.key?(a < b ? (a * BIG) + b : (b * BIG) + a)

      def distance2(a, b)
        dx = @x[a] - @x[b]
        dy = @y[a] - @y[b]
        dz = @z[a] - @z[b]
        (dx * dx) + (dy * dy) + (dz * dz)
      end

      # Every edge once, as [a, b] with a < b.
      def edges
        seen = {}
        t = @t
        k = 0
        n = t.size
        while k < n
          if (a = t[k])
            b = t[k + 1]
            c = t[k + 2]
            seen[a < b ? (a * BIG) + b : (b * BIG) + a] = true
            seen[b < c ? (b * BIG) + c : (c * BIG) + b] = true
            seen[a < c ? (a * BIG) + c : (c * BIG) + a] = true
          end
          k += 3
        end
        seen.keys
      end

      def to_mesh(like, soften)
        ox, oy, oz = @origin.to_a
        ids = Array.new(@x.size)
        verts = []
        faces = []
        @t.each_slice(3) do |f|
          next unless f[0]

          faces << f.map do |v|
            ids[v] ||= begin
              verts << (@source[v] ? @given[@source[v]] : V3.new((@x[v] * @scale) + ox, (@y[v] * @scale) + oy, (@z[v] * @scale) + oz))
              verts.size - 1
            end
          end
        end
        Mesh.new(verts, faces, soften: soften, color: like.color)
      end

      # ---- changes -------------------------------------------------------------------------------

      def shift(v, x, y, z)
        @x[v] = x
        @y[v] = y
        @z[v] = z
        @source[v] = nil
      end

      # Can the edge u-v shrink to a point without tearing, pinching or folding the mesh?
      # (The points next to both ends must be exactly the tips of the triangles on the edge.)
      def joinable?(u, v)
        t = @t
        mark = @mark
        tag = @tag += 1
        su = @star[u]
        sv = @star[v]
        a = b = nil
        su.each do |i|
          k = i * 3
          p = t[k]
          q = t[k + 1]
          r = t[k + 2]
          if p == u then p = r
          elsif q == u then q = r
          end
          if p == v || q == v
            return false if b

            tip = p == v ? q : p
            a ? b = tip : a = tip
          end
          mark[p] = tag
          mark[q] = tag
        end
        return false if a.nil? || a == b

        shared = 0
        sv.each do |i|
          k = i * 3
          3.times do |c|
            w = t[k + c]
            next if w == v || w == u || mark[w] != tag

            mark[w] = 0
            shared += 1
          end
        end
        return false if shared != (b ? 2 : 1)

        if b
          return false if tip_pair?(su, a, b) && tip_pair?(sv, a, b)
          return false if line?(u, v) && ((line?(u, a) && line?(v, a)) || (line?(u, b) && line?(v, b)))
        elsif line?(u, a) && line?(v, a) # the last triangle of a strip, or an ear between two lines
          return false
        end
        true
      end

      def tip_pair?(star, a, b)
        t = @t
        star.any? do |i|
          k = i * 3
          p = t[k]
          q = t[k + 1]
          r = t[k + 2]
          (p == a || q == a || r == a) && (p == b || q == b || r == b)
        end
      end

      # May u (and v, if given) move to this place? Every triangle that stays must keep facing its way and
      # must not become a needle. The new directions are remembered for `take_normals`.
      def fits?(u, v, px, py, pz, long2 = nil)
        t = @t
        x = @x
        y = @y
        z = @z
        near_t = @near_t.clear
        near_n = @near_n.clear
        w = u
        while w
          other = w == u ? v : u
          @star[w].each do |i|
            k = i * 3
            a = t[k]
            b = t[k + 1]
            c = t[k + 2]
            next if other && (a == other || b == other || c == other)

            # Turn the triangle so the moving corner comes first.
            if b == w then b, c = c, a
            elsif c == w then b, c = a, b
            end
            ux = x[b] - px
            uy = y[b] - py
            uz = z[b] - pz
            vx = x[c] - px
            vy = y[c] - py
            vz = z[c] - pz
            l1 = (ux * ux) + (uy * uy) + (uz * uz)
            l2 = (vx * vx) + (vy * vy) + (vz * vz)
            return false if long2 && (l1 > long2 || l2 > long2)

            ex = vx - ux
            ey = vy - uy
            ez = vz - uz
            l3 = (ex * ex) + (ey * ey) + (ez * ez)
            l1 = l2 if l2 > l1
            l1 = l3 if l3 > l1
            nx = (uy * vz) - (uz * vy)
            ny = (uz * vx) - (ux * vz)
            nz = (ux * vy) - (uy * vx)
            n2 = (nx * nx) + (ny * ny) + (nz * nz)
            if n2 < THIN * l1 * l1 || n2.zero?
              # Too thin. Only allowed if it was at least as thin before; it keeps the direction it had.
              return false if n2 <= 1e-24 * l1 * l1 && shape2(i) > 1e-24
              return false if n2 < shape2(i) * l1 * l1

              near_t << i
              near_n.push(@nx[i], @ny[i], @nz[i])
              next
            end
            d = (nx * @nx[i]) + (ny * @ny[i]) + (nz * @nz[i])
            return false if d <= 0 || d * d < TILT * n2

            l = Math.sqrt(n2)
            near_t << i
            near_n.push(nx / l, ny / l, nz / l)
          end
          w = w == u ? v : nil
        end
        true
      end

      def take_normals
        k = 0
        @near_t.each do |i|
          @nx[i] = @near_n[k]
          @ny[i] = @near_n[k + 1]
          @nz[i] = @near_n[k + 2]
          k += 3
        end
      end

      # (twice the area / longest side squared)^2: 0.75 for an even triangle, 0 for one without area.
      def shape2(i)
        k = i * 3
        shape_of(@t[k], @t[k + 1], @t[k + 2])[0]
      end

      # [shape2, direction] of three points. The direction has length 1, or is nil for a needle.
      def shape_of(a, b, c)
        ux = @x[b] - @x[a]
        uy = @y[b] - @y[a]
        uz = @z[b] - @z[a]
        vx = @x[c] - @x[a]
        vy = @y[c] - @y[a]
        vz = @z[c] - @z[a]
        nx = (uy * vz) - (uz * vy)
        ny = (uz * vx) - (ux * vz)
        nz = (ux * vy) - (uy * vx)
        n2 = (nx * nx) + (ny * ny) + (nz * nz)
        l = [distance2(a, b), distance2(b, c), distance2(c, a)].max
        return [0.0, nil] if l < 1e-30 || n2.zero?

        q = n2 / (l * l)
        r = Math.sqrt(n2)
        [q, q < THIN ? nil : [nx / r, ny / r, nz / r]]
      end

      # Shrinks the edge u-v into u. Call after joinable? and fits?
      def join(u, v)
        t = @t
        su = @star[u]
        sv = @star[v]
        if @on_line[v]
          ends = {}
          sv.each { |i| 3.times { |c| w = t[(i * 3) + c]; ends[w] = true if w != v } }
          ends.each_key do |w|
            id = @line.delete(key(v, w)) or next
            @line[key(u, w)] = id unless w == u
          end
          @on_line[u] = true
        end
        @kind[u] = @kind[v] if @kind[v] > @kind[u]
        sv.each do |i|
          k = i * 3
          a = t[k]
          b = t[k + 1]
          c = t[k + 2]
          if a == u || b == u || c == u
            t[k] = t[k + 1] = t[k + 2] = nil
            @live -= 1
            su.delete(i)
            w = a != u && a != v ? a : (b != u && b != v ? b : c)
            @star[w].delete(i)
          else
            if a == v then t[k] = u
            elsif b == v then t[k + 1] = u
            else t[k + 2] = u
            end
            su << i
          end
        end
        @star[v] = []
      end

      # Puts a new point halfway along u-v, in every triangle that has this edge. Returns its number, or nil
      # where two sheets lie on top of each other with the same corners: halving would fuse them.
      def split(u, v)
        t = @t
        both = @star[u].select { |i| k = i * 3; t[k] == v || t[k + 1] == v || t[k + 2] == v }
        if both.size > 1
          tips = both.map { |i| k = i * 3; t[k] + t[k + 1] + t[k + 2] }
          return if tips.uniq.size < tips.size
        end

        m = @x.size
        @x << ((@x[u] + @x[v]) * 0.5)
        @y << ((@y[u] + @y[v]) * 0.5)
        @z << ((@z[u] + @z[v]) * 0.5)
        @source << nil
        @mark << 0
        id = @line.delete(key(u, v))
        @on_line << !id.nil?
        @kind << (id.nil? ? 0 : (id.negative? ? 2 : 1))
        @line[key(u, m)] = @line[key(m, v)] = id if id
        mine = []
        @star << mine
        both.each do |i|
          k = i * 3
          j = t.size / 3
          3.times do |c|
            w = t[k + c]
            t << (w == u ? m : w)
            @star[w] << j unless w == u
            t[k + c] = m if w == v
          end
          @star[v].delete(i)
          mine << i << j
          @nx << @nx[i]
          @ny << @ny[i]
          @nz << @nz[i]
          @live += 1
        end
        m
      end

      # Turns the edge between two triangles the other way. n1 and n2 are the new directions.
      # i holds u -> v, j holds v -> u; a and b are their tips.
      def turn(u, v, i, j, a, b, n1, n2)
        t = @t
        t[i * 3] = a
        t[(i * 3) + 1] = u
        t[(i * 3) + 2] = b
        t[j * 3] = b
        t[(j * 3) + 1] = v
        t[(j * 3) + 2] = a
        @star[v].delete(i)
        @star[u].delete(j)
        @star[b] << i
        @star[a] << j
        @nx[i], @ny[i], @nz[i] = n1
        @nx[j], @ny[j], @nz[j] = n2
      end

      private

      # A needle takes the direction of the face beyond its longest side, where it really lies.
      def find_normals
        thin = []
        (@t.size / 3).times do |i|
          _, n = shape_of(@t[i * 3], @t[(i * 3) + 1], @t[(i * 3) + 2])
          n ? (@nx[i], @ny[i], @nz[i] = n) : thin << i
        end
        6.times do
          break if thin.empty?

          left = thin.reject do |i|
            a, b, c = @t[i * 3, 3]
            u, v = [[a, b], [b, c], [c, a]].max_by { |p, q| distance2(p, q) }
            j = @star[u].find { |f| f != i && @t[f * 3, 3].include?(v) && !(@nx[f].zero? && @ny[f].zero? && @nz[f].zero?) }
            next false unless j

            @nx[i] = @nx[j]
            @ny[i] = @ny[j]
            @nz[i] = @nz[j]
            true
          end
          break if left.size == thin.size

          thin = left
        end
      end

      def find_lines(angle)
        one = {} # directed edge => triangle
        odd = {}
        @t.each_slice(3).with_index do |(a, b, c), i|
          [(a * BIG) + b, (b * BIG) + c, (c * BIG) + a].each { |k| one.key?(k) ? odd[k] = true : one[k] = i }
        end
        @line = {}
        limit = angle && Math.cos([angle, 0.1].max * Math::PI / 180)
        limit = -2 if angle && angle >= 180
        one.each do |k, i|
          a, b = k.divmod(BIG)
          back = (b * BIG) + a
          if odd.key?(k) || odd.key?(back) then @line[key(a, b)] = -1
          elsif (j = one[back]).nil? then @line[key(a, b)] = 0
          elsif limit && a < b && (@nx[i] * @nx[j]) + (@ny[i] * @ny[j]) + (@nz[i] * @nz[j]) < limit then @line[k] = 0
          end
        end
        n = @x.size
        ends = Array.new(n)
        @kind = Array.new(n, 0)
        @on_line = Array.new(n, false)
        @line.each do |k, id|
          a, b = k.divmod(BIG)
          (ends[a] ||= []) << b
          (ends[b] ||= []) << a
          @on_line[a] = @on_line[b] = true
          @kind[a] = @kind[b] = 2 if id.negative?
        end
        turn = Math.cos([[angle || 45, 20].max, 45].min * Math::PI / 180)
        ends.each_with_index do |l, v|
          next if l.nil? || @kind[v] == 2

          if angle.nil? then @kind[v] = l.size == 2 ? 0 : 2
          else @kind[v] = l.size == 2 && straight?(l[0], v, l[1], turn) ? 1 : 2
          end
        end
      end

      def straight?(a, v, b, limit)
        ux = @x[v] - @x[a]
        uy = @y[v] - @y[a]
        uz = @z[v] - @z[a]
        vx = @x[b] - @x[v]
        vy = @y[b] - @y[v]
        vz = @z[b] - @z[v]
        l = Math.sqrt(((ux * ux) + (uy * uy) + (uz * uz)) * ((vx * vx) + (vy * vy) + (vz * vz)))
        l > 1e-30 && ((ux * vx) + (uy * vy) + (uz * vz)) >= limit * l
      end
    end

    # ---- fewer triangles -------------------------------------------------------------------------

    # [mesh, reached]. reached is false when no more triangles could go although more were asked for.
    def simplify(mesh, keep, max_error: 0.0, keep_edges: true)
      m = tidy(mesh)
      return [m, true] if m.faces.empty? || keep >= 1

      s = Simplifier.new(m, keep_edges)
      want = [(s.start * [keep, 0.0].max).round, 1].max
      s.run(want, max_error)
      return [mesh, false] if s.tri.live == s.start

      [s.tri.to_mesh(mesh, [mesh.soften, 30].max), s.tri.live <= want || max_error.positive?]
    end

    # Shrinks edges one by one, cheapest first. The cost of an edge is the squared distance of its new point
    # to all the planes that met there (Garland and Heckbert), kept as ten numbers per point.
    class Simplifier
      attr_reader :tri, :start

      def initialize(mesh, keep_edges)
        @tri = Tri.new(mesh, keep_edges ? 40.0 : nil)
        @start = @tri.live
        @stamp = Array.new(@tri.x.size, 0)
        @moved = Array.new(@tri.x.size, 0.0) # how far the surface may be off here
        planes
      end

      def run(want, max_error)
        limit = max_error.positive? ? max_error / @tri.scale : nil
        6.times do
          before = @tri.live
          round(want, limit)
          # Edges that were in the way of others may be free now.
          break if @tri.live <= want || before - @tri.live < 1 + (before / 200)
        end
      end

      private

      def planes
        t = @tri
        @q = Array.new(t.x.size * 10, 0.0)
        ids = t.t
        t.live.times do |i|
          a = ids[i * 3]
          b = ids[(i * 3) + 1]
          c = ids[(i * 3) + 2]
          nx = t.nx[i]
          ny = t.ny[i]
          nz = t.nz[i]
          area = 0.5 * Math.sqrt(t.shape_of(a, b, c)[0]) * [t.distance2(a, b), t.distance2(b, c), t.distance2(c, a)].max
          d = -((nx * t.x[a]) + (ny * t.y[a]) + (nz * t.z[a]))
          add_plane(a, nx, ny, nz, d, area)
          add_plane(b, nx, ny, nz, d, area)
          add_plane(c, nx, ny, nz, d, area)
          next unless t.on_line[a] || t.on_line[b] || t.on_line[c]

          # A wall standing on each line holds it in place.
          [[a, b], [b, c], [c, a]].each do |u, v|
            next unless t.line?(u, v)

            ex = t.x[v] - t.x[u]
            ey = t.y[v] - t.y[u]
            ez = t.z[v] - t.z[u]
            wx = (ey * nz) - (ez * ny)
            wy = (ez * nx) - (ex * nz)
            wz = (ex * ny) - (ey * nx)
            l = Math.sqrt((wx * wx) + (wy * wy) + (wz * wz))
            next if l < 1e-15

            wx /= l
            wy /= l
            wz /= l
            d = -((wx * t.x[u]) + (wy * t.y[u]) + (wz * t.z[u]))
            add_plane(u, wx, wy, wz, d, l * l * 2)
            add_plane(v, wx, wy, wz, d, l * l * 2)
          end
        end
      end

      def add_plane(v, a, b, c, d, w)
        q = @q
        o = v * 10
        wa = w * a
        wb = w * b
        wc = w * c
        q[o] += wa * a
        q[o + 1] += wa * b
        q[o + 2] += wa * c
        q[o + 3] += wa * d
        q[o + 4] += wb * b
        q[o + 5] += wb * c
        q[o + 6] += wb * d
        q[o + 7] += wc * c
        q[o + 8] += wc * d
        q[o + 9] += w * d * d
      end

      def round(want, limit)
        @cost = []
        @eu = []
        @ev = []
        @es = []
        @ex = []
        @ey = []
        @ez = []
        @tri.edges.each { |k| price(k / Tri::BIG, k % Tri::BIG) }
        cost = @cost
        @heap = (0...cost.size).sort_by { |i| cost[i] }
        t = @tri
        stamp = @stamp
        near = []
        while t.live > want && (e = pop)
          u = @eu[e]
          v = @ev[e]
          next if @es[e] != stamp[u] + stamp[v] # changed since; a newer entry exists

          px = @ex[e]
          py = @ey[e]
          pz = @ez[e]
          next unless t.joinable?(u, v) && t.fits?(u, v, px, py, pz)

          if limit
            off = off_by(u, v, px, py, pz)
            next if off > limit

            @moved[u] = off
          end
          t.take_normals
          if px == t.x[v] && py == t.y[v] && pz == t.z[v] then place_as(u, v)
          elsif px != t.x[u] || py != t.y[u] || pz != t.z[u] then t.shift(u, px, py, pz)
          end
          t.join(u, v)
          q = @q
          a = u * 10
          b = v * 10
          10.times { |i| q[a + i] += q[b + i] }
          stamp[u] += 1
          stamp[v] = -1_000_000_000
          near.clear
          ids = t.t
          t.star[u].each do |i|
            k = i * 3
            w = ids[k]
            near << w unless w == u || near.include?(w)
            w = ids[k + 1]
            near << w unless w == u || near.include?(w)
            w = ids[k + 2]
            near << w unless w == u || near.include?(w)
          end
          near.each { |w| e = price(u, w) and push(e) }
        end
      end

      # u takes the exact place of v, so that points of the original stay exactly where they were.
      def place_as(u, v)
        t = @tri
        s = t.source[v]
        t.shift(u, t.x[v], t.y[v], t.z[v])
        t.source[u] = s
      end

      # An upper bound for the distance to the original surface, added up over all steps.
      def off_by(u, v, px, py, pz)
        t = @tri
        far = 0.0
        [u, v].each do |w|
          x = px - t.x[w]
          y = py - t.y[w]
          z = pz - t.z[w]
          t.star[w].each do |i|
            d = ((x * t.nx[i]) + (y * t.ny[i]) + (z * t.nz[i])).abs
            far = d if d > far
          end
          next unless t.on_line[w] && (x != 0 || y != 0 || z != 0)

          # On a line: how far the old corner is from the new, straighter line.
          t.star[w].each do |i|
            3.times do |c|
              o = t.t[(i * 3) + c]
              next if o == u || o == v || !t.line?(w, o)

              d = to_segment(t.x[w], t.y[w], t.z[w], px, py, pz, t.x[o], t.y[o], t.z[o])
              far = d if d > far
            end
          end
        end
        far + (@moved[u] > @moved[v] ? @moved[u] : @moved[v])
      end

      def to_segment(x, y, z, ax, ay, az, bx, by, bz)
        dx = bx - ax
        dy = by - ay
        dz = bz - az
        l = (dx * dx) + (dy * dy) + (dz * dz)
        s = l.zero? ? 0.0 : ((((x - ax) * dx) + ((y - ay) * dy) + ((z - az) * dz)) / l).clamp(0.0, 1.0)
        Math.sqrt(((ax + (dx * s) - x)**2) + ((ay + (dy * s) - y)**2) + ((az + (dz * s) - z)**2))
      end

      # Works out the best place and the cost for an edge. Returns the number of the new entry.
      def price(u, v)
        t = @tri
        ku = t.kind[u]
        kv = t.kind[v]
        return if ku == 2 && kv == 2
        return if t.on_line[u] && t.on_line[v] && !t.line?(u, v)

        q = @q
        a = u * 10
        b = v * 10
        xx = q[a] + q[b]
        xy = q[a + 1] + q[b + 1]
        xz = q[a + 2] + q[b + 2]
        xw = q[a + 3] + q[b + 3]
        yy = q[a + 4] + q[b + 4]
        yz = q[a + 5] + q[b + 5]
        yw = q[a + 6] + q[b + 6]
        zz = q[a + 7] + q[b + 7]
        zw = q[a + 8] + q[b + 8]
        ww = q[a + 9] + q[b + 9]
        ux = t.x[u]
        uy = t.y[u]
        uz = t.z[u]
        vx = t.x[v]
        vy = t.y[v]
        vz = t.z[v]
        dx = ux - vx
        dy = uy - vy
        dz = uz - vz
        len2 = (dx * dx) + (dy * dy) + (dz * dz)
        weight = xx + yy + zz
        px = nil
        if ku.zero? && kv.zero?
          # The lowest point of the cost, where that is well defined and close by.
          c1 = (yy * zz) - (yz * yz)
          c2 = (yz * xz) - (xy * zz)
          c3 = (xy * yz) - (yy * xz)
          det = (xx * c1) + (xy * c2) + (xz * c3)
          if det > 1e-5 * weight * weight * weight
            sx = -((c1 * xw) + (c2 * yw) + (c3 * zw)) / det
            sy = -((c2 * xw) + (((xx * zz) - (xz * xz)) * yw) + (((xy * xz) - (xx * yz)) * zw)) / det
            sz = -((c3 * xw) + (((xy * xz) - (xx * yz)) * yw) + (((xx * yy) - (xy * xy)) * zw)) / det
            ex = sx - ((ux + vx) * 0.5)
            ey = sy - ((uy + vy) * 0.5)
            ez = sz - ((uz + vz) * 0.5)
            if (ex * ex) + (ey * ey) + (ez * ez) <= len2
              px = sx
              py = sy
              pz = sz
              cost = (px * ((xx * px) + (2 * ((xy * py) + (xz * pz) + xw)))) + (py * ((yy * py) + (2 * ((yz * pz) + yw)))) + (pz * ((zz * pz) + (2 * zw))) + ww
            end
          end
        end
        unless px
          if ku >= kv
            px = ux
            py = uy
            pz = uz
            cost = (px * ((xx * px) + (2 * ((xy * py) + (xz * pz) + xw)))) + (py * ((yy * py) + (2 * ((yz * pz) + yw)))) + (pz * ((zz * pz) + (2 * zw))) + ww
          end
          if kv >= ku
            c = (vx * ((xx * vx) + (2 * ((xy * vy) + (xz * vz) + xw)))) + (vy * ((yy * vy) + (2 * ((yz * vz) + yw)))) + (vz * ((zz * vz) + (2 * zw))) + ww
            if cost.nil? || c < cost
              cost = c
              px = vx
              py = vy
              pz = vz
            end
          end
          if ku.zero? && kv.zero?
            mx = (ux + vx) * 0.5
            my = (uy + vy) * 0.5
            mz = (uz + vz) * 0.5
            c = (mx * ((xx * mx) + (2 * ((xy * my) + (xz * mz) + xw)))) + (my * ((yy * my) + (2 * ((yz * mz) + yw)))) + (mz * ((zz * mz) + (2 * zw))) + ww
            if c < cost * 0.99 - (1e-9 * len2 * weight)
              cost = c
              px = mx
              py = my
              pz = mz
            end
          end
        end
        cost = 0.0 if cost.negative?
        e = @cost.size
        @cost << (cost + (1e-7 * len2 * weight)) # where all is flat, short edges go first
        @eu << u
        @ev << v
        @es << (@stamp[u] + @stamp[v])
        @ex << px
        @ey << py
        @ez << pz
        e
      end

      def push(e)
        heap = @heap
        cost = @cost
        c = cost[e]
        i = heap.size
        while i.positive?
          up = (i - 1) >> 1
          f = heap[up]
          break if cost[f] <= c

          heap[i] = f
          i = up
        end
        heap[i] = e
      end

      def pop
        heap = @heap
        top = heap[0] or return
        last = heap.pop
        n = heap.size
        return top if n.zero?

        cost = @cost
        c = cost[last]
        i = 0
        while (k = (2 * i) + 1) < n
          f = heap[k]
          fc = cost[f]
          if k + 1 < n && cost[heap[k + 1]] < fc
            k += 1
            f = heap[k]
            fc = cost[f]
          end
          break if c <= fc

          heap[i] = f
          i = k
        end
        heap[i] = last
        top
      end
    end

    # ---- larger flat faces -------------------------------------------------------------------------

    # tol: how far points may be from a common plane (mm). angle: how much faces may differ (degrees).
    def merge_flat(mesh, tol: 0.01, angle: 1.0)
      m = tidy(mesh)
      return m if m.faces.empty?

      check_size(m.faces.size)
      out = FlatFaces.new(m.flatten_faces([tol, Poly::FLAT].max), tol, angle).run
      # Never give back something worse than what came in.
      m.closed? && !out.closed? ? mesh : out
    end

    class FlatFaces
      def initialize(mesh, tol, angle)
        @m = mesh
        @n = mesh.verts.size
        @tol = tol
        @cos = Math.cos(angle * Math::PI / 180)
        @loops = Array.new(mesh.faces.size) { |f| mesh.loops(f) }
        @normals = []
        @areas = []
        mesh.faces.each_index do |f|
          v = @loops[f].sum(V3::O) { |l| Poly.area_vector(mesh.points_of(l)) }
          a = v.length
          @areas << a
          # A sliver has no direction of its own; it joins any plane that its points lie in.
          long = longest(@loops[f][0])
          @normals << (a > 1e-4 * long * long ? v / a : nil)
        end
      end

      def run
        edges
        regions = grow
        regions = regions.flat_map { |r| r.size == 1 ? [r] : whole(r) }
        verts = flatten(regions)
        regions = regions.flat_map { |r| simple?(r) ? [r] : level(r, verts) }
        faces = []
        holes = {}
        regions.each do |r|
          made = r.size == 1 ? [@loops[r[0]]] : (outline(r, verts) || r.map { |f| @loops[f] })
          made.each do |loops|
            holes[faces.size] = loops[1..] if loops.size > 1
            faces << loops[0]
          end
        end
        straighten(verts, faces, holes)
        @m.rebuild(verts, faces, holes).compact.flatten_faces
      end

      private

      # One face that is flat already, or that is drawn as triangles anyway.
      def simple?(r) = r.size == 1 && @loops[r[0]].size == 1 && @loops[r[0]][0].size < 5

      def longest(l) = l.each_index.map { |i| @m.verts[l[i - 1]].distance(@m.verts[l[i]]) }.max

      # Directed edges => face. Edges that more than two faces share are left out, so nothing joins across them.
      def edges
        @edges = {}
        odd = []
        @loops.each_with_index do |ls, f|
          each_edge(ls) { |a, b| k = (a * @n) + b; @edges.key?(k) ? odd << k : @edges[k] = f }
        end
        odd.each do |k|
          a, b = k.divmod(@n)
          @edges.delete(k)
          @edges.delete((b * @n) + a)
        end
      end

      def each_edge(loops)
        loops.each do |l|
          a = l[-1]
          l.each do |b|
            yield a, b
            a = b
          end
        end
      end

      # Lists of faces, each grown from its largest face over neighbours in the same plane. The plane is
      # worked out again whenever the group has doubled: one small face says little about a large, uneven one.
      def grow
        home = Array.new(@loops.size)
        middles = @loops.map { |ls| Poly.average(@m.points_of(ls[0])) }
        out = []
        @loops.each_index.sort_by { |f| -@areas[f] }.each do |seed|
          next if home[seed]

          home[seed] = true
          group = [seed]
          normal = @normals[seed]
          next out << group if normal.nil? || !near?(@loops[seed], normal, d = middles[seed].dot(normal))

          around = lambda do |f|
            each_edge(@loops[f]) do |a, b|
              o = @edges[(b * @n) + a]
              next if o.nil? || home[o] || (@normals[o] && @normals[o].dot(normal) < @cos) || !near?(@loops[o], normal, d)

              home[o] = true
              group << o
            end
          end
          fit = lambda do
            sum = group.sum(V3::O) { |f| @normals[f] ? @normals[f] * @areas[f] : V3::O }
            normal = sum.normalize
            d = group.sum { |f| middles[f].dot(normal) * @areas[f] } / group.sum { |f| @areas[f] }
          end
          at = 0
          refit = 4
          8.times do
            while at < group.size
              around.(group[at])
              at += 1
              next if group.size < refit

              fit.()
              refit = group.size * 2
            end
            break if group.size == 1

            # What was refused at first may lie in the better plane.
            fit.()
            before = group.size
            before.times { |k| around.(group[k]) }
            break if group.size == before
          end
          if group.size > 1
            group, off = group.partition { |f| near?(@loops[f], normal, d) }
            off.each { |f| home[f] = nil }
            group = [seed] if group.empty?
            group.each { |f| home[f] = true }
          end
          out << group
        end
        # A face that was let go after its turn stands by itself.
        home.each_with_index { |h, f| out << [f] unless h }
        out
      end

      def near?(loops, normal, d)
        loops.all? { |l| l.all? { |v| (@m.verts[v].dot(normal) - d).abs <= @tol } }
      end

      # Splits a group where it touches itself in a single point: SketchUp needs outlines and holes apart.
      def whole(group)
        done = []
        todo = [group]
        until todo.empty?
          set = todo.pop.to_h { |f| [f, true] }
          parts(set).each do |part|
            next done << part if part.size == 1

            inside = part.to_h { |f| [f, true] }
            out = Hash.new(0)
            part.each { |f| each_edge(@loops[f]) { |a, b| out[a] += 1 unless inside[@edges[(b * @n) + a]] } }
            pinched = out.select { |_, c| c > 1 }
            next done << part if pinched.empty?

            drop = smaller_sides(part, pinched)
            rest = part.reject { |f| drop[f] }
            next part.each { |f| done << [f] } if rest.empty? || drop.empty?

            todo << rest << drop.keys
          end
        end
        done
      end

      # Groups of faces that hang together by their edges.
      def parts(set)
        left = set.dup
        out = []
        until left.empty?
          group = [left.shift[0]]
          group.each do |f|
            each_edge(@loops[f]) { |a, b| o = @edges[(b * @n) + a]; group << o if o && left.delete(o) }
          end
          out << group
        end
        out
      end

      # At every pinched point: all faces but those of the largest fan.
      def smaller_sides(part, pinched)
        round = Hash.new { |h, k| h[k] = {} }
        part.each { |f| @loops[f].each { |l| l.each { |v| round[v][f] = true if pinched.key?(v) } } }
        drop = {}
        round.each do |v, faces|
          fans = []
          left = faces.reject { |f, _| drop[f] }
          until left.empty?
            fan = [left.shift[0]]
            fan.each do |f|
              each_edge(@loops[f]) do |a, b|
                next unless a == v || b == v

                o = @edges[(b * @n) + a]
                fan << o if o && left.delete(o)
              end
            end
            fans << fan
          end
          fans.sort_by! { |fan| -fan.sum { |f| @areas[f] } }
          fans.drop(1).each { |fan| fan.each { |f| drop[f] = true } }
        end
        drop
      end

      def plane(group, verts)
        v = group.sum(V3::O) { |f| @loops[f].sum(V3::O) { |l| Poly.area_vector(l.map { |i| verts[i] }) } }
        return if v.length < 1e-15

        v = v.normalize
        total = sum = 0.0
        group.each do |f|
          total += @areas[f]
          sum += @areas[f] * verts[@loops[f][0][0]].dot(v)
        end
        total.positive? ? [v, sum / total] : nil
      end

      # Moves points into the planes they belong to, never by more than about the tolerance.
      def flatten(regions)
        verts = @m.verts.dup
        on = {}
        regions.sort_by { |r| -r.sum { |f| @areas[f] } }.each do |r|
          next if simple?(r)

          pl = plane(r, verts) or next
          r.flat_map { |f| @loops[f] }.flatten.uniq.each { |v| (on[v] ||= []) << pl }
        end
        moved = {}
        on.each do |v, planes|
          p = verts[v]
          next if planes.all? { |n, d| (p.dot(n) - d).abs < 1e-7 }

          verts[v] = onto(p, planes)
          moved[v] = true
        end
        # A tiny face must not turn over by this.
        3.times do
          bad = @loops.each_index.select do |f|
            @normals[f] && @loops[f][0].any? { |v| moved[v] } &&
              @loops[f].sum(V3::O) { |l| Poly.area_vector(l.map { |i| verts[i] }) }.dot(@normals[f]) <= 0
          end
          break if bad.empty?

          bad.each { |f| @loops[f].flatten.each { |v| moved.delete(v) and verts[v] = @m.verts[v] } }
        end
        verts
      end

      # The place nearest to p that lies in these planes, given from large to small. A plane that would
      # take the point too far away is skipped, so the smallest faces give way.
      def onto(p, planes)
        q = p
        fixed = []
        planes.each do |n, d|
          free = fixed.inject(n) { |f, b| f - (b * f.dot(b)) }
          l = free.length
          next if l < 0.02

          to = q - (free * ((q.dot(n) - d) / (l * l)))
          next if to.distance(p) > @tol * 4

          q = to
          fixed << (free / l)
        end
        q
      end

      # The part of a group that is really flat now. Faces at points that could not be moved leave it.
      def level(group, verts)
        out = []
        5.times do
          n, d = plane(group, verts)
          break unless n

          good, bad = group.partition { |f| @loops[f].all? { |l| l.all? { |v| (verts[v].dot(n) - d).abs <= Poly::FLAT * 0.4 } } }
          return out << group if bad.empty?

          out.concat(bad.map { |f| [f] })
          return out if good.empty?

          group, *rest = whole(good).sort_by { |g| -g.sum { |f| @areas[f] } }
          rest.each { |g| out.concat(g.map { |f| [f] }) }
        end
        out.concat(group.map { |f| [f] })
      end

      # [[outside, hole, hole...]] of a group, or nil if its border makes no sense.
      def outline(group, verts)
        inside = group.to_h { |f| [f, true] }
        follow = {}
        group.each do |f|
          each_edge(@loops[f]) do |a, b|
            next if inside[@edges[(b * @n) + a]]
            return nil if follow.key?(a)

            follow[a] = b
          end
        end
        loops = []
        until follow.empty?
          first, cur = follow.shift
          l = [first]
          until cur == first
            l << cur
            cur = follow.delete(cur) or return nil
          end
          loops << l
        end
        n, = plane(group, verts)
        return nil if n.nil? || loops.any? { |l| l.size < 3 }

        outer, holes = loops.partition { |l| Poly.area_vector(l.map { |v| verts[v] }).dot(n).positive? }
        outer.size == 1 ? [[outer[0], *holes]] : nil
      end

      # Drops points in the middle of a straight line, from both faces at once.
      def straighten(verts, faces, holes)
        all = faces.each_with_index.flat_map { |f, i| [f, *holes[i]] }
        edges = {}
        at = Array.new(@n)
        nxt = []
        prv = []
        point = []
        size = []
        home = []
        all.each_with_index do |l, li|
          o = point.size
          size << l.size
          l.each_with_index do |v, i|
            point << v
            home << li
            prv << (o + ((i - 1) % l.size))
            nxt << (o + ((i + 1) % l.size))
            (at[v] ||= []) << (o + i)
            edges[(v * @n) + l[(i + 1) % l.size]] = true
          end
        end
        gone = {}
        at.each_with_index do |spots, v|
          next if spots.nil? || spots.size > 2

          s, r = spots
          a = point[prv[s]]
          b = point[nxt[s]]
          next if a == b || size[home[s]] < 4
          next if r && (point[prv[r]] != b || point[nxt[r]] != a || size[home[r]] < 4 || (home[r] == home[s] && size[home[s]] < 5))
          next if edges.key?((a * @n) + b) || edges.key?((b * @n) + a)
          next unless straight?(verts[a], verts[v], verts[b])

          spots.each do |i|
            p = prv[i]
            q = nxt[i]
            edges.delete((point[p] * @n) + v)
            edges.delete((v * @n) + point[q])
            edges[(point[p] * @n) + point[q]] = true
            nxt[p] = q
            prv[q] = p
            size[home[i]] -= 1
            gone[i] = true
          end
        end
        return if gone.empty?

        i = -1
        faces.each_index do |f|
          faces[f] = faces[f].select { !gone[i += 1] }
          holes[f] = holes[f].map { |l| l.select { !gone[i += 1] } } if holes[f]
        end
      end

      def straight?(a, v, b)
        ab = b - a
        l = ab.length
        return false if l < 1e-9

        off = (v - a).cross(ab).length / l
        near = [(v - a).length, (b - v).length].min
        off <= 1e-3 && off <= 1e-3 * near && (v - a).dot(ab).between?(0, l * l)
      end
    end

    # ---- even triangles ------------------------------------------------------------------------------

    def remesh(mesh, edge, rounds: 4, angle: 40.0)
      m = tidy(mesh)
      return m if m.faces.empty? || rounds < 1

      raise CricketError, 'The edge length must be more than 0' unless edge.positive?

      lo, hi = m.bounds
      size = lo.distance(hi)
      raise CricketError, "The edge length is larger than the whole mesh. Use less than #{nice(size / 2)} mm" if edge > size

      # An even triangle with sides e has an area of 0.433 e^2.
      area = m.area
      count = area / (0.433 * edge * edge)
      if count > MOST_OUT
        least = Math.sqrt(area / (0.433 * MOST_OUT))
        raise CricketError, "An edge of #{nice(edge)} mm would make about #{count > 1e9 ? 'a billion or more' : count.round} triangles, and the most is #{MOST_OUT}. Use at least #{nice(least)} mm"
      end
      out = Remesher.new(m, edge, angle).run(rounds).to_mesh(mesh, [mesh.soften, 30].max)
      if m.closed? && out.volume.abs < m.volume.abs * 0.3
        raise CricketError, "With an edge of #{nice(edge)} mm this shape loses most of its volume. Use a smaller edge length"
      end
      out
    end

    # A length to show, rounded up to two or three figures.
    def nice(v)
      return v.ceil if v >= 100

      step = 10.0**(Math.log10([v, 1e-9].max).floor - 1)
      ((v / step).ceil * step).round(12)
    end

    # Split long edges, shrink short ones, even out the number of neighbours, spread the points and put
    # them back on the original surface (Botsch and Kobbelt).
    class Remesher
      def initialize(mesh, edge, angle)
        @tri = Tri.new(mesh, angle)
        @edge = edge
        l = edge / @tri.scale
        @long2 = (l * 4 / 3)**2
        @short2 = (l * 4 / 5)**2
        @most = @tri.live + (MOST_OUT * 2.5).to_i # halving overshoots before short edges go
        @given = Nearest.new(@tri)
        @face = Array.new(@tri.x.size) { |v| @tri.star[v][0] } # the original triangle each point was last seen on
        chains
      end

      def run(rounds)
        rounds.times do
          split_long
          join_short
          turn_edges
          spread
          spread
        end
        turn_edges
        @tri
      end

      private

      # The original lines as rows of points between corners. Points on a line only slide along their own row.
      def chains
        t = @tri
        near = Hash.new { |h, k| h[k] = [] }
        t.line.each { |k, id| a, b = k.divmod(Tri::BIG); next if id.negative?; near[a] << b; near[b] << a }
        @rows = []
        @place = Array.new(t.x.size) # for a point on a line: about where it is in its row
        walk = lambda do |a, b|
          row = [a, b]
          t.line[t.key(a, b)] = @rows.size + 1
          while t.kind[row[-1]] == 1 && row[-1] != a
            nxt = near[row[-1]].find { |w| t.line[t.key(row[-1], w)]&.zero? } or break
            t.line[t.key(row[-1], nxt)] = @rows.size + 1
            row << nxt
          end
          row.each_with_index { |v, i| @place[v] = i if t.kind[v] == 1 }
          @rows << [row.map { |v| t.x[v] }, row.map { |v| t.y[v] }, row.map { |v| t.z[v] }, row[0] == row[-1]]
        end
        [2, 1].each do |kind|
          near.each { |v, l| l.each { |w| walk.(v, w) if t.line[t.key(v, w)].zero? } if t.kind[v] == kind }
        end
      end

      def split_long
        t = @tri
        60.times do
          long = t.edges.filter_map do |k|
            d = t.distance2(k / Tri::BIG, k % Tri::BIG)
            [d, k] if d > @long2
          end
          break if long.empty?

          long.sort_by! { |d, _| -d }
          # Halving the longest first gives better shapes; much shorter ones wait for the next turn.
          least = long[0][0] / 4
          before = t.live
          long.each do |d, k|
            break if d < least

            u = k / Tri::BIG
            v = k % Tri::BIG
            id = t.line[k]
            m = t.split(u, v) or next
            @face[m] = @face[u]
            @place[m] = @place[u] || @place[v] || 0 if id
            next if t.live <= @most

            raise CricketError, "An edge of #{MeshTools.nice(@edge)} mm would make far more than #{MOST_OUT} triangles here. Use a larger edge length"
          end
          break if t.live == before
        end
      end

      def join_short
        t = @tri
        short = t.edges.filter_map do |k|
          d = t.distance2(k / Tri::BIG, k % Tri::BIG)
          [d, k] if d < @short2
        end
        short.sort_by!(&:first)
        short.each do |_, k|
          u = k / Tri::BIG
          v = k % Tri::BIG
          next if t.star[u].empty? || t.star[v].empty? || t.distance2(u, v) >= @short2

          ku = t.kind[u]
          kv = t.kind[v]
          next if ku == 2 && kv == 2
          next if t.on_line[u] && t.on_line[v] && !t.line?(u, v)

          u, v, ku, kv = v, u, kv, ku if kv > ku
          x = t.x[u]
          y = t.y[u]
          z = t.z[u]
          if ku == kv
            x = (x + t.x[v]) * 0.5
            y = (y + t.y[v]) * 0.5
            z = (z + t.z[v]) * 0.5
          end
          next unless t.joinable?(u, v) && t.fits?(u, v, x, y, z, @long2)

          t.take_normals
          t.shift(u, x, y, z) if ku == kv
          t.join(u, v)
        end
      end

      def turn_edges
        t = @tri
        ids = t.t
        star = t.star
        t.edges.each do |k|
          next if t.line.key?(k)

          u = k / Tri::BIG
          v = k % Tri::BIG
          i = j = a = b = nil
          star[u].each do |f|
            o = f * 3
            p = ids[o]
            q = ids[o + 1]
            r = ids[o + 2]
            if p == u then p, q = q, r
            elsif q == u then p, q = r, p
            end
            if p == v
              i = f
              a = q
            elsif q == v
              j = f
              b = p
            end
          end
          next if i.nil? || j.nil? || a == b

          gain = off(u, 0) + off(v, 0) + off(a, 0) + off(b, 0) - off(u, -1) - off(v, -1) - off(a, 1) - off(b, 1)
          old = nil
          if gain <= 0
            # Also worth it to get rid of a needle.
            next if gain < -4

            q1 = t.shape2(i)
            q2 = t.shape2(j)
            old = q1 < q2 ? q1 : q2
            next if old > 0.2
          end
          next if star[a].any? { |f| o = f * 3; ids[o] == b || ids[o + 1] == b || ids[o + 2] == b }

          s1, n1 = t.shape_of(a, u, b)
          next if n1.nil? || s1 < 0.01 && old.nil?

          s2, n2 = t.shape_of(b, v, a)
          next if n2.nil? || s2 < 0.01 && old.nil?
          next if old && (s1 < s2 ? s1 : s2) < old * 1.5
          next unless [n1, n2].all? do |n|
            (n[0] * t.nx[i]) + (n[1] * t.ny[i]) + (n[2] * t.nz[i]) > 0.7 && (n[0] * t.nx[j]) + (n[1] * t.ny[j]) + (n[2] * t.nz[j]) > 0.7
          end

          t.turn(u, v, i, j, a, b, n1, n2)
        end
      end

      # How far a point is from its ideal number of triangles, squared.
      def off(v, more)
        t = @tri
        best = t.kind[v] == 2 ? 5 : 6
        best = 3 if t.on_line[v] && open?(v)
        d = t.star[v].size + more - best
        d * d
      end

      # On an open border? Worked out once per point; a point never leaves its border.
      def open?(v)
        @open ||= {}
        @open.fetch(v) do
          t = @tri
          count = Hash.new(0)
          t.star[v].each { |f| t.t[f * 3, 3].each { |w| count[w] += 1 unless w == v } }
          @open[v] = count.any? { |_, c| c == 1 }
        end
      end

      # Moves every point towards the middle of its neighbours, along the surface.
      def spread
        t = @tri
        ids = t.t
        tx = t.x
        ty = t.y
        tz = t.z
        t.star.each_with_index do |star, v|
          next if star.empty? || t.kind[v] == 2
          next slide(v, star) if t.kind[v] == 1

          x = y = z = nx = ny = nz = 0.0
          star.each do |f|
            o = f * 3
            a = ids[o]
            b = ids[o + 1]
            c = ids[o + 2]
            x += tx[a] + tx[b] + tx[c]
            y += ty[a] + ty[b] + ty[c]
            z += tz[a] + tz[b] + tz[c]
            nx += t.nx[f]
            ny += t.ny[f]
            nz += t.nz[f]
          end
          l = Math.sqrt((nx * nx) + (ny * ny) + (nz * nz))
          next if l < 1e-9

          nx /= l
          ny /= l
          nz /= l
          px = tx[v]
          py = ty[v]
          pz = tz[v]
          # Every neighbour was counted twice, and the point itself once per triangle.
          n = star.size
          x = ((x / n) - px) * 0.5 - px
          y = ((y / n) - py) * 0.5 - py
          z = ((z / n) - pz) * 0.5 - pz
          h = (x * nx) + (y * ny) + (z * nz)
          x -= h * nx
          y -= h * ny
          z -= h * nz
          [0.9, 0.3, 0.0].each do |s|
            to = @given.closest(px + (x * s), py + (y * s), pz + (z * s), nx, ny, nz, @face[v]) or next
            next unless t.fits?(v, nil, to[0], to[1], to[2])

            t.take_normals
            t.shift(v, to[0], to[1], to[2])
            @face[v] = to[3]
            break
          end
        end
      end

      def slide(v, star)
        t = @tri
        ends = []
        star.each { |f| t.t[f * 3, 3].each { |w| ends << w if w != v && !ends.include?(w) && t.line?(v, w) } }
        return unless ends.size == 2

        row = t.line[t.key(v, ends[0])]
        return unless row.positive?

        a, b = ends
        [0.45, 0.15, 0.0].each do |s|
          x = t.x[v] + ((t.x[a] + t.x[b] - (2 * t.x[v])) * s)
          y = t.y[v] + ((t.y[a] + t.y[b] - (2 * t.y[v])) * s)
          z = t.z[v] + ((t.z[a] + t.z[b] - (2 * t.z[v])) * s)
          x, y, z, at = along(@rows[row - 1], x, y, z, @place[v] || 0)
          next unless t.fits?(v, nil, x, y, z)

          t.take_normals
          t.shift(v, x, y, z)
          @place[v] = at
          break
        end
      end

      # The nearest place on a row of points, looking both ways from where the point was last.
      def along(row, x, y, z, start)
        xs, ys, zs, ring = row
        n = xs.size - 1
        best = Float::INFINITY
        out = nil
        [1, -1].each do |dir|
          i = [start, n - 1].min
          i -= 1 if dir.negative?
          since = 0
          n.times do
            i %= n if ring
            break if i.negative? || i >= n

            dx = xs[i + 1] - xs[i]
            dy = ys[i + 1] - ys[i]
            dz = zs[i + 1] - zs[i]
            l = (dx * dx) + (dy * dy) + (dz * dz)
            s = l.zero? ? 0.0 : (((x - xs[i]) * dx) + ((y - ys[i]) * dy) + ((z - zs[i]) * dz)) / l
            s = 0.0 if s.negative?
            s = 1.0 if s > 1
            px = xs[i] + (dx * s)
            py = ys[i] + (dy * s)
            pz = zs[i] + (dz * s)
            d = ((px - x)**2) + ((py - y)**2) + ((pz - z)**2)
            if d < best
              best = d
              out = [px, py, pz, i]
              since = 0
            elsif (since += 1) > 24
              break
            end
            i += dir
          end
        end
        out
      end
    end

    # Finds the nearest point on a set of triangles, with a grid of cubes.
    class Nearest
      def initialize(tri)
        t = tri.t
        n = t.size / 3
        @n = n
        @a = Array.new(n * 9)
        n.times do |i|
          3.times do |c|
            v = t[(i * 3) + c]
            @a[(i * 9) + (c * 3)] = tri.x[v]
            @a[(i * 9) + (c * 3) + 1] = tri.y[v]
            @a[(i * 9) + (c * 3) + 2] = tri.z[v]
          end
        end
        @nx = tri.nx.dup
        @ny = tri.ny.dup
        @nz = tri.nz.dup
        @d = Array.new(n) { |i| (@nx[i] * @a[i * 9]) + (@ny[i] * @a[(i * 9) + 1]) + (@nz[i] * @a[(i * 9) + 2]) }
        @seen = Array.new(n, 0)
        @tag = 0
        # The shape is about 1 across. Large triangles fill many cubes, so use fewer cubes when that gets out of hand.
        @size = [1.5 / Math.sqrt(n), 1.0 / 150].max
        @size *= 1.6 until fill((n * 12) + 500)
      end

      def fill(most)
        @cells = {}
        half = @size * 0.8661
        count = 0
        @n.times do |i|
          o = i * 9
          x0, x1 = [@a[o], @a[o + 3], @a[o + 6]].minmax
          y0, y1 = [@a[o + 1], @a[o + 4], @a[o + 7]].minmax
          z0, z1 = [@a[o + 2], @a[o + 5], @a[o + 8]].minmax
          (x0 / @size).floor.upto((x1 / @size).floor) do |x|
            (y0 / @size).floor.upto((y1 / @size).floor) do |y|
              (z0 / @size).floor.upto((z1 / @size).floor) do |z|
                far = (@nx[i] * (x + 0.5) * @size) + (@ny[i] * (y + 0.5) * @size) + (@nz[i] * (z + 0.5) * @size) - @d[i]
                # The direction of a needle is borrowed, so it does not say where the needle is.
                next if far.abs > half * 1.01 && @size > 0.02 && !thin?(i)

                (@cells[((x + 512) << 20) | ((y + 512) << 10) | (z + 512)] ||= []) << i
                count += 1
                return false if count > most && @size < 0.7
              end
            end
          end
        end
        true
      end

      def thin?(i)
        o = i * 9
        (((@a[o + 3] * @nx[i]) + (@a[o + 4] * @ny[i]) + (@a[o + 5] * @nz[i])) - @d[i]).abs > 1e-7 ||
          (((@a[o + 6] * @nx[i]) + (@a[o + 7] * @ny[i]) + (@a[o + 8] * @nz[i])) - @d[i]).abs > 1e-7
      end

      # [x, y, z, triangle], looking only at triangles that face about the same way. hint: where to look first.
      def closest(x, y, z, nx, ny, nz, hint)
        @tag += 1
        best = 1e30
        out = nil
        if hint && (@nx[hint] * nx) + (@ny[hint] * ny) + (@nz[hint] * nz) > 0.2
          @seen[hint] = @tag
          out = on(hint, x, y, z)
          best = out.pop
          return out if best < 1e-16
        end
        r = best < 1e29 ? Math.sqrt(best) : @size * 0.5
        loop do
          x0 = ((x - r) / @size).floor
          x1 = ((x + r) / @size).floor
          y0 = ((y - r) / @size).floor
          y1 = ((y + r) / @size).floor
          z0 = ((z - r) / @size).floor
          z1 = ((z + r) / @size).floor
          if (x1 - x0 + 1) * (y1 - y0 + 1) * (z1 - z0 + 1) > @cells.size + 64
            # Looking through everything is quicker, and settles it.
            @cells.each_value { |c| best, out = nearer(c, x, y, z, nx, ny, nz, best, out) }
            return out
          end
          i = x0
          while i <= x1
            j = y0
            while j <= y1
              k = z0
              while k <= z1
                c = @cells[((i + 512) << 20) | ((j + 512) << 10) | (k + 512)]
                best, out = nearer(c, x, y, z, nx, ny, nz, best, out) if c
                k += 1
              end
              j += 1
            end
            i += 1
          end
          return out if best <= r * r * 1.000001

          r = best < 1e29 ? [Math.sqrt(best), r * 2].min : r * 2
        end
      end

      # [squared distance, place] after looking at one cube.
      def nearer(cell, x, y, z, nx, ny, nz, best, out)
        seen = @seen
        tag = @tag
        cell.each do |f|
          next if seen[f] == tag

          seen[f] = tag
          ax = @nx[f]
          ay = @ny[f]
          az = @nz[f]
          next if (ax * nx) + (ay * ny) + (az * nz) <= 0.2

          h = (ax * x) + (ay * y) + (az * z) - @d[f]
          next if h * h >= best

          to = on(f, x, y, z)
          d = to.pop
          next if d >= best

          best = d
          out = to
        end
        [best, out]
      end

      # [x, y, z, triangle, squared distance] of the nearest point of one triangle (Ericson).
      def on(f, x, y, z)
        o = f * 9
        a = @a
        ax = a[o]
        ay = a[o + 1]
        az = a[o + 2]
        ux = a[o + 3] - ax
        uy = a[o + 4] - ay
        uz = a[o + 5] - az
        vx = a[o + 6] - ax
        vy = a[o + 7] - ay
        vz = a[o + 8] - az
        px = x - ax
        py = y - ay
        pz = z - az
        d1 = (ux * px) + (uy * py) + (uz * pz)
        d2 = (vx * px) + (vy * py) + (vz * pz)
        uu = (ux * ux) + (uy * uy) + (uz * uz)
        uv = (ux * vx) + (uy * vy) + (uz * vz)
        vv = (vx * vx) + (vy * vy) + (vz * vz)
        d3 = d1 - uu # the same from the second corner
        d4 = d2 - uv
        d5 = d1 - uv # and from the third
        d6 = d2 - vv
        vc = (d1 * d4) - (d3 * d2)
        vb = (d5 * d2) - (d1 * d6)
        va = (d3 * d6) - (d5 * d4)
        s = r = 0.0
        if d1 <= 0 && d2 <= 0 then nil
        elsif d3 >= 0 && d4 <= d3 then s = 1.0
        elsif d6 >= 0 && d5 <= d6 then r = 1.0
        elsif vc <= 0 && d1 >= 0 && d3 <= 0 then s = d1 / (d1 - d3)
        elsif vb <= 0 && d2 >= 0 && d6 <= 0 then r = d2 / (d2 - d6)
        elsif va <= 0 && d4 - d3 >= 0 && d5 - d6 >= 0
          r = (d4 - d3) / ((d4 - d3) + (d5 - d6))
          s = 1 - r
        else
          sum = va + vb + vc
          unless sum.zero?
            s = vb / sum
            r = vc / sum
          end
        end
        s = r = 0.0 unless s.finite? && r.finite?
        qx = ax + (ux * s) + (vx * r)
        qy = ay + (uy * s) + (vy * r)
        qz = az + (uz * s) + (vz * r)
        [qx, qy, qz, f, ((qx - x)**2) + ((qy - y)**2) + ((qz - z)**2)]
      end
    end
  end
end
