# frozen_string_literal: true

require_relative 'shape_tools'

module Cricket
  # The shortest way from one shape to another, triangle to triangle. The triangles of both stand in groups of groups, and
  # only groups that can still beat the best distance so far are looked into. Everything here is in plain lists of numbers:
  # with points as objects it takes several times as long.
  class Clearance
    MOST = 400_000 # faces
    PAIRS = 250_000 # pieces of one shape times pieces of the other
    LIMIT = 15.0 # seconds; the evaluator cannot stop a node half-way
    TOUCH = 1e-6 # mm
    HALF = Math.sqrt(0.5)
    WAY = V3[0.5377, 0.2718, 0.7981].normalize # the ray that tells inside from outside

    Hit = Struct.new(:distance, :on_a, :on_b)

    # Which triangles go together. This stays the same for all copies of a shape.
    # tris: corner numbers, in the order of the groups. left, right: the two halves of a group, or nil.
    class Groups
      LEAF = 2

      attr_reader :verts, :tris, :left, :right, :first, :size, :spots, :closed

      def self.of(mesh)
        mesh.kept[:clearance] ||= begin
          m = mesh
          closed = m.closed?
          unless closed
            welded = mesh.weld(1e-3)
            m = welded if (closed = welded.closed?)
          end
          new(m, closed)
        end
      end

      def initialize(mesh, closed)
        @closed = closed
        @verts = mesh.verts
        list = mesh.triangles.reject { |a, b, c| a == b || b == c || c == a }
        @spots = pieces(list)
        mids = list.map { |t| a, b, c = t.map { |i| @verts[i] }; [a.x + b.x + c.x, a.y + b.y + c.y, a.z + b.z + c.z, t] }
        @tris = []
        @left = []
        @right = []
        @first = []
        @size = []
        divide(mids) unless mids.empty?
      end

      private

      # A point of every separate piece.
      def pieces(list)
        up = Array.new(@verts.size) { |i| i }
        root = ->(i) { i = up[i] = up[up[i]] while up[i] != i; i }
        list.each { |a, b, c| r = root.(a); up[root.(b)] = r; up[root.(c)] = r }
        list.map(&:first).uniq { |i| root.(i) }
      end

      def divide(mids)
        me = @size.size
        @size << mids.size
        @first << @tris.size
        @left << nil
        @right << nil
        if mids.size <= LEAF
          mids.each { |m| @tris << m[3] }
          return me
        end
        axis = [0, 1, 2].max_by { |k| lo, hi = mids.minmax_by { |m| m[k] }; hi[k] - lo[k] }
        mids = mids.sort_by { |m| m[axis] }
        half = mids.size / 2
        @left[me] = divide(mids[0...half])
        @right[me] = divide(mids[half..])
        me
      end
    end

    # A shape where it stands. p: nine numbers for each triangle. n: its normal and height, nil for one without area.
    # e: how far each group reaches in nine directions, as low and high.
    class Body
      attr_reader :groups, :p, :n, :e, :box

      def initialize(mesh, xform)
        @groups = Groups.of(mesh)
        @xform = xform
        @verts = xform ? @groups.verts.map { |v| xform.point(v) } : @groups.verts
        @box = Mesh.bounds_of(@verts)
      end

      def empty? = @groups.tris.empty?
      def spots = @groups.spots.map { |i| @verts[i] }

      def ready
        return if @p

        @p = []
        @n = []
        @groups.tris.each do |t|
          a, b, c = t.map { |i| @verts[i] }
          @p.push(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z)
          n = (b - a).cross(c - a)
          l = n.length
          next @n.push(nil, 0.0, 0.0, 0.0) if l < 1e-9

          @n.push(n.x / l, n.y / l, n.z / l, ((n.x * a.x) + (n.y * a.y) + (n.z * a.z)) / l)
        end
        reach
      end

      # From the smallest groups to the largest: a group is always numbered before its halves.
      def reach
        g = @groups
        @e = e = Array.new(g.size.size * 18)
        (g.size.size - 1).downto(0) do |i|
          o = i * 18
          if (l = g.left[i])
            l *= 18
            r = g.right[i] * 18
            k = 0
            while k < 18
              a = e[l + k]
              b = e[r + k]
              e[o + k] = a < b ? a : b
              a = e[l + k + 1]
              b = e[r + k + 1]
              e[o + k + 1] = a > b ? a : b
              k += 2
            end
          else
            rows = Array.new(g.size[i] * 3) do |k|
              s = (g.first[i] * 9) + (k * 3)
              x = @p[s]
              y = @p[s + 1]
              z = @p[s + 2]
              [x, y, z, (x + y) * HALF, (x - y) * HALF, (x + z) * HALF, (x - z) * HALF, (y + z) * HALF, (y - z) * HALF]
            end
            9.times { |k| e[o + (2 * k)], e[o + (2 * k) + 1] = rows.map { |w| w[k] }.minmax }
          end
        end
      end

      # Counts how often a ray from the point goes out more than in. Two triangles that share an edge ask the same
      # question about it, so the ray cannot slip through between them.
      def inside?(point)
        lo, hi = @box
        return false if !@groups.closed || point.x < lo.x || point.y < lo.y || point.z < lo.z || point.x > hi.x || point.y > hi.y || point.z > hi.z

        @seen ||= begin
          u = WAY.cross(V3::X).normalize
          v = WAY.cross(u)
          [u, v, @verts.map { |w| [w.dot(u), w.dot(v), w.dot(WAY)] }]
        end
        u, v, seen = @seen
        x = point.dot(u)
        y = point.dot(v)
        z = point.dot(WAY)
        count = 0
        @groups.tris.each do |i, j, k|
          a = seen[i]
          b = seen[j]
          c = seen[k]
          next if (a[0] < x && b[0] < x && c[0] < x) || (a[0] > x && b[0] > x && c[0] > x) || (a[1] < y && b[1] < y && c[1] < y) || (a[1] > y && b[1] > y && c[1] > y)

          way = left_of?(a, b, x, y)
          next if way != left_of?(b, c, x, y) || way != left_of?(c, a, x, y)

          r = ((b[0] - x) * (c[1] - y)) - ((c[0] - x) * (b[1] - y))
          s = ((c[0] - x) * (a[1] - y)) - ((a[0] - x) * (c[1] - y))
          t = ((a[0] - x) * (b[1] - y)) - ((b[0] - x) * (a[1] - y))
          all = r + s + t
          next if all.zero?

          count += way ? 1 : -1 if ((a[2] * r) + (b[2] * s) + (c[2] * t)) / all > z
        end
        !count.zero?
      end

      def left_of?(a, b, x, y)
        return !left_of?(b, a, x, y) if (a <=> b).positive?

        ((b[0] - a[0]) * (y - a[1])) - ((b[1] - a[1]) * (x - a[0])) > 0
      end
    end

    def self.between(a, b) = new(a, b).run

    def initialize(a, b)
      @a = bodies(a, 'A')
      @b = bodies(b, 'B')
      faces = (@a + @b).sum { |k| k.groups.tris.size }
      raise CricketError, "These shapes have too many faces (#{faces}). Use Simplify mesh first" if faces > MOST
      raise CricketError, 'These shapes have too many separate pieces to compare. Use fewer at once' if @a.size * @b.size > PAIRS

      @best = Float::INFINITY
      @late = clock + LIMIT
      @steps = 0
    end

    def run
      pairs = @a.product(@b).map { |p, q| [ShapeTools.apart(p.box, q.box), p, q] }.sort_by.with_index { |r, i| [r[0], i] }
      # One that lies in the other has nothing to look for.
      pairs.each do |d, p, q|
        break if d.positive?

        [[p, q], [q, p]].each { |one, two| s = one.spots.find { |v| in_time && two.inside?(v) } and return Hit.new(0.0, s, s) }
      end
      pairs.each do |d, p, q|
        break if d >= @best || @best <= TOUCH

        search(p, q)
      end
      @best <= TOUCH ? Hit.new(0.0, V3.new(*@at[0, 3]), V3.new(*@at[0, 3])) : Hit.new(@best, V3.new(*@at[0, 3]), V3.new(*@at[3, 3]))
    end

    private

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    def in_time
      return true if clock < @late

      raise CricketError, "These shapes are too detailed: comparing them takes more than #{LIMIT.round} seconds. Use Simplify mesh first"
    end

    def bodies(shape, name)
      list = []
      collect(shape, nil, list)
      list.reject!(&:empty?)
      raise CricketError, "Shape #{name} is empty" if list.empty?

      list.each { |k| raise CricketError, "Shape #{name} has a point that is not a real place" unless k.box.all?(&:finite?) }
    end

    def collect(g, xform, out)
      case g
      when Instance then g.shape.each { |s| collect(s, xform ? xform * g.xform : g.xform, out) }
      when Surface then collect(g.to_mesh, xform, out)
      when Mesh then out << (xform ? Body.new(g, xform) : g.kept[:clearance_body] ||= Body.new(g, nil)) unless g.faces.empty?
      else raise CricketError, "Give it a solid, mesh or surface, not #{Coerce.describe(g)}. For lines there is Distance between curves"
      end
    end

    def search(a, b)
      a.ready
      b.ready
      g = a.groups
      h = b.groups
      e = a.e
      f = b.e
      todo = [0, 0, 0.0]
      until todo.empty?
        d = todo.pop
        n = todo.pop
        m = todo.pop
        next if d >= @best
        return if @best <= TOUCH

        in_time if ((@steps += 1) & 255).zero?
        l = g.left[m]
        r = h.left[n]
        if l.nil? && r.nil?
          i = g.first[m]
          to = i + g.size[m]
          while i < to
            j = h.first[n]
            til = j + h.size[n]
            while j < til
              compare(a, i, b, j)
              j += 1
            end
            i += 1
          end
          next
        end
        if r.nil? || (l && g.size[m] >= h.size[n])
          m1 = l
          m2 = g.right[m]
          n1 = n2 = n
        else
          m1 = m2 = m
          n1 = r
          n2 = h.right[n]
        end
        d1 = apart(e, m1 * 18, f, n1 * 18)
        d2 = apart(e, m2 * 18, f, n2 * 18)
        # The nearest is looked at first. Where both overlap, the one whose middles are closest.
        if d1 == d2 ? middle(e, m1 * 18, f, n1 * 18) > middle(e, m2 * 18, f, n2 * 18) : d1 > d2
          todo.push(m1, n1, d1) if d1 < @best
          todo.push(m2, n2, d2) if d2 < @best
        else
          todo.push(m2, n2, d2) if d2 < @best
          todo.push(m1, n1, d1) if d1 < @best
        end
      end
    end

    # Two groups are at least this far apart: by their boxes, and by how far they reach slantwise.
    def apart(e, i, f, j)
      most = 0.0
      sum = 0.0
      k = 0
      while k < 18
        d = f[j + k] - e[i + k + 1]
        o = e[i + k] - f[j + k + 1]
        d = o if o > d
        if d > 0.0
          return d if d >= @best

          most = d if d > most
          sum += d * d if k < 6
        end
        k += 2
      end
      sum = Math.sqrt(sum)
      sum > most ? sum : most
    end

    def middle(e, i, f, j)
      x = e[i] + e[i + 1] - f[j] - f[j + 1]
      y = e[i + 2] + e[i + 3] - f[j + 2] - f[j + 3]
      z = e[i + 4] + e[i + 5] - f[j + 4] - f[j + 5]
      (x * x) + (y * y) + (z * z)
    end

    # Two triangles: through each other, else corner to face, else side to side.
    def compare(a, i, b, j)
      p = a.p
      q = b.p
      s = i * 9
      t = j * 9
      level = nil
      crossing = true
      if (nx = b.n[j * 4])
        ny = b.n[(j * 4) + 1]
        nz = b.n[(j * 4) + 2]
        d = b.n[(j * 4) + 3]
        h0 = (p[s] * nx) + (p[s + 1] * ny) + (p[s + 2] * nz) - d
        h1 = (p[s + 3] * nx) + (p[s + 4] * ny) + (p[s + 5] * nz) - d
        h2 = (p[s + 6] * nx) + (p[s + 7] * ny) + (p[s + 8] * nz) - d
        return if (h0 >= @best && h1 >= @best && h2 >= @best) || (h0 <= -@best && h1 <= -@best && h2 <= -@best)

        crossing = false if (h0 > 0 && h1 > 0 && h2 > 0) || (h0 < 0 && h1 < 0 && h2 < 0)
        level = true
      end
      if (mx = a.n[i * 4])
        my = a.n[(i * 4) + 1]
        mz = a.n[(i * 4) + 2]
        d = a.n[(i * 4) + 3]
        g0 = (q[t] * mx) + (q[t + 1] * my) + (q[t + 2] * mz) - d
        g1 = (q[t + 3] * mx) + (q[t + 4] * my) + (q[t + 5] * mz) - d
        g2 = (q[t + 6] * mx) + (q[t + 7] * my) + (q[t + 8] * mz) - d
        return if (g0 >= @best && g1 >= @best && g2 >= @best) || (g0 <= -@best && g1 <= -@best && g2 <= -@best)

        crossing = false if (g0 > 0 && g1 > 0 && g2 > 0) || (g0 < 0 && g1 < 0 && g2 < 0)
      end
      if crossing && level && mx
        return if through(p, s, h0, h1, h2, q, t, nx, ny, nz) || through(q, t, g0, g1, g2, p, s, mx, my, mz)
      end
      if level
        corner(p, s, h0, q, t, nx, ny, nz, false)
        corner(p, s + 3, h1, q, t, nx, ny, nz, false)
        corner(p, s + 6, h2, q, t, nx, ny, nz, false)
      end
      if mx
        corner(q, t, g0, p, s, mx, my, mz, true)
        corner(q, t + 3, g1, p, s, mx, my, mz, true)
        corner(q, t + 6, g2, p, s, mx, my, mz, true)
      end
      sides(p, s, s + 3, q, t)
      sides(p, s + 3, s + 6, q, t)
      sides(p, s + 6, s, q, t)
    end

    # Is the place in the triangle, seen along its normal?
    def over?(x, y, z, q, t, nx, ny, nz)
      k = 0
      while k < 9
        o = t + k
        r = k == 6 ? t : o + 3
        ax = q[o]
        ay = q[o + 1]
        az = q[o + 2]
        ex = q[r] - ax
        ey = q[r + 1] - ay
        ez = q[r + 2] - az
        ax = x - ax
        ay = y - ay
        az = z - az
        return false if (((ey * az) - (ez * ay)) * nx) + (((ez * ax) - (ex * az)) * ny) + (((ex * ay) - (ey * ax)) * nz) < 0.0

        k += 3
      end
      true
    end

    # Straight down from a corner to the other triangle.
    def corner(p, s, height, q, t, nx, ny, nz, back)
      d = height.abs
      return if d >= @best || !over?(p[s], p[s + 1], p[s + 2], q, t, nx, ny, nz)

      @best = d
      here = [p[s], p[s + 1], p[s + 2]]
      foot = [p[s] - (nx * height), p[s + 1] - (ny * height), p[s + 2] - (nz * height)]
      @at = back ? foot + here : here + foot
    end

    # Where a side of one triangle goes through the other.
    def through(p, s, h0, h1, h2, q, t, nx, ny, nz)
      [[s, s + 3, h0, h1], [s + 3, s + 6, h1, h2], [s + 6, s, h2, h0]].any? do |a, b, g, h|
        next false unless g * h < 0

        w = g / (g - h)
        x = p[a] + ((p[b] - p[a]) * w)
        y = p[a + 1] + ((p[b + 1] - p[a + 1]) * w)
        z = p[a + 2] + ((p[b + 2] - p[a + 2]) * w)
        next false unless over?(x, y, z, q, t, nx, ny, nz)

        @best = 0.0
        @at = [x, y, z, x, y, z]
      end
    end

    # One side of the first triangle to the three of the second.
    def sides(p, i, j, q, t)
      px = p[i]
      py = p[i + 1]
      pz = p[i + 2]
      ax = p[j] - px
      ay = p[j + 1] - py
      az = p[j + 2] - pz
      a = (ax * ax) + (ay * ay) + (az * az)
      return if a < 1e-24

      o = 0
      while o < 9
        r = t + o
        s = o == 6 ? t : r + 3
        o += 3
        rx = q[r]
        ry = q[r + 1]
        rz = q[r + 2]
        bx = q[s] - rx
        by = q[s + 1] - ry
        bz = q[s + 2] - rz
        e = (bx * bx) + (by * by) + (bz * bz)
        next if e < 1e-24

        wx = px - rx
        wy = py - ry
        wz = pz - rz
        f = (bx * wx) + (by * wy) + (bz * wz)
        c = (ax * wx) + (ay * wy) + (az * wz)
        b = (ax * bx) + (ay * by) + (az * bz)
        den = (a * e) - (b * b)
        u = 0.0
        if den > 1e-12 * a * e
          u = ((b * f) - (c * e)) / den
          u = 0.0 if u < 0.0
          u = 1.0 if u > 1.0
        end
        v = ((b * u) + f) / e
        if v < 0.0
          v = 0.0
          u = -c / a
        elsif v > 1.0
          v = 1.0
          u = (b - c) / a
        end
        u = 0.0 if u < 0.0
        u = 1.0 if u > 1.0
        dx = wx + (ax * u) - (bx * v)
        dy = wy + (ay * u) - (by * v)
        dz = wz + (az * u) - (bz * v)
        d = Math.sqrt((dx * dx) + (dy * dy) + (dz * dz))
        next if d >= @best

        @best = d
        @at = [px + (ax * u), py + (ay * u), pz + (az * u), rx + (bx * v), ry + (by * v), rz + (bz * v)]
      end
    end
  end
end
