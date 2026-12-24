# frozen_string_literal: true

module Cricket
  # A shape kept as "how far is this place from the skin, negative inside", worked out on a grid
  # only when a mesh is asked for. That makes blending, cutting, hollowing and lattices simple
  # sums, where the same on faces and edges would be hard and fragile.
  class Field
    FAR = 1e9
    MOST = 500_000 # points in a grid
    LATTICES = ['gyroid', 'diamond', 'primitive', 'bars', 'crossed bars'].freeze
    # Boxes of numbers: x runs fastest.
    Grid = Struct.new(:x, :y, :z, :cell, :nx, :ny, :nz) do
      def size = nx * ny * nz
      def xs = Array.new(nx) { |i| x + (i * cell) }
      def ys = Array.new(ny) { |i| y + (i * cell) }
      def zs = Array.new(nz) { |i| z + (i * cell) }

      # The part around a box, and where it starts in this grid. nil when they do not meet.
      def around(lo, hi, pad)
        a = [lo.x - pad - x, lo.y - pad - y, lo.z - pad - z].map { |v| [(v / cell).floor, 0].max }
        b = [hi.x + pad - x, hi.y + pad - y, hi.z + pad - z].zip([nx, ny, nz]).map { |v, n| [(v / cell).ceil, n - 1].min }
        n = a.zip(b).map { |p, q| q - p + 1 }
        n.min < 1 ? nil : [Grid.new(x + (a[0] * cell), y + (a[1] * cell), z + (a[2] * cell), cell, *n), a]
      end
    end

    # lo, hi: a box around the shape, or nil when it goes on for ever. finest: its thinnest part.
    # round: is that thinnest part a bar or a pin? Those need more steps than a flat wall.
    attr_reader :lo, :hi, :finest, :round

    # at: the exact distance at one place, for (x, y, z, how far away still matters).
    def initialize(lo, hi, finest: FAR, round: false, at: nil, &sample)
      @round = round
      @at = at
      @lo = lo
      @hi = hi
      @finest = finest
      @sample = sample
    end

    # Distances on the grid. They are only needed exactly up to `reach` from the skin.
    def sample(grid, reach)
      v = @sample.call(grid, reach)
      @seen = [grid, @at ? nil : v.dup] unless @at
      v
    end

    # At one place. Shapes without a formula, such as meshes, are read off their last grid.
    def at(x, y, z, far)
      if @lo
        return FAR if x < @lo.x - far || y < @lo.y - far || z < @lo.z - far || x > @hi.x + far || y > @hi.y + far || z > @hi.z + far
      end
      @at ? @at.call(x, y, z, far) : between(x, y, z)
    end

    def between(x, y, z)
      g, v = @seen
      return FAR unless g

      x = (x - g.x) / g.cell
      y = (y - g.y) / g.cell
      z = (z - g.z) / g.cell
      i = x.floor
      j = y.floor
      k = z.floor
      return FAR if i.negative? || j.negative? || k.negative? || i > g.nx - 2 || j > g.ny - 2 || k > g.nz - 2

      x -= i
      y -= j
      z -= k
      a = (((k * g.ny) + j) * g.nx) + i
      b = a + g.nx
      c = a + (g.nx * g.ny)
      d = c + g.nx
      p = (v[a] * (1 - x)) + (v[a + 1] * x)
      q = (v[b] * (1 - x)) + (v[b + 1] * x)
      s = (v[c] * (1 - x)) + (v[c + 1] * x)
      u = (v[d] * (1 - x)) + (v[d + 1] * x)
      (((p * (1 - y)) + (q * y)) * (1 - z)) + (((s * (1 - y)) + (u * y)) * z)
    end
    def endless? = @lo.nil?
    def inspect = endless? ? 'Field without end' : "Field, #{(@hi - @lo).to_a.map { |v| v.round }.join(' x ')} mm"

    # => [mesh, was the resolution lowered?]
    def solid(resolution, crisp: true)
      raise CricketError, 'This goes on for ever. Keep the part inside a shape with "Shared part", or use "Fill with lattice"' if endless?

      cell, nx, ny, nz, coarse = Isosurface.lattice(@hi - @lo, resolution, MOST)
      nx, ny, nz = nx + 2, ny + 2, nz + 2 if crisp # directions need two more layers to look at
      m = crisp ? 1 : 0
      g = Grid.new(@lo.x - (cell * (m + 1.21)), @lo.y - (cell * (m + 1.17)), @lo.z - (cell * (m + 1.23)), cell, nx, ny, nz)
      v = sample(g, cell * (crisp ? 3.2 : 2))
      seal(v, g)
      o = V3.new(g.x, g.y, g.z)
      [crisp ? Dual.mesh(v, nx, ny, nz, o, cell, field: self) : Isosurface.march(v, nx, ny, nz, o, cell), coarse, cell]
    end

    # The resolution at which the thinnest part is this many steps thick, or nil when that is too much to work out.
    def resolution_for(steps, most)
      size = @hi - @lo
      n = (size.to_a.max * steps / @finest).ceil
      n <= most && !Isosurface.lattice(size, n, MOST).last ? n : nil
    end

    # Leaves out pieces that hang loose and have under 2% of the faces of the biggest piece.
    def self.drop_crumbs(mesh)
      up = Array.new(mesh.verts.size) { |i| i }
      root = lambda do |i|
        i = up[i] = up[up[i]] while up[i] != i
        i
      end
      mesh.faces.each { |f| a = root.(f[0]); f.each { |i| b = root.(i); up[b] = a if a != b } }
      own = mesh.faces.map { |f| root.(f[0]) }
      sizes = own.tally
      least = (sizes.values.max || 0) * 0.02
      return mesh if sizes.values.all? { |n| n >= least }

      ids = {}
      faces = mesh.faces.each_with_index.filter_map { |f, k| f.map { |i| ids[i] ||= ids.size } if sizes[own[k]] >= least }
      Mesh.new(ids.keys.map { |i| mesh.verts[i] }, faces, soften: mesh.soften, color: mesh.color)
    end

    # The outermost layer has to be outside.
    def seal(v, g)
      nxy = g.nx * g.ny
      small = g.cell * 0.01
      put = ->(p) { v[p] = small if v[p] < small }
      g.nz.times do |k|
        g.ny.times do |j|
          r = (k * nxy) + (j * g.nx)
          if k.zero? || k == g.nz - 1 || j.zero? || j == g.ny - 1 then g.nx.times { |i| put.(r + i) }
          else
            put.(r)
            put.(r + g.nx - 1)
          end
        end
      end
    end

    # Exact distances to a mesh, for places within a grid step of it.
    class Near
      attr_reader :cell

      def initialize(tris, cell, closed)
        @cell = cell
        @closed = closed
        @side = cell * 3.0
        @box = {}
        @small = {}
        tris.each do |a, b, c|
          lo, hi = Mesh.bounds_of([a, b, c])
          n = (b - a).cross(c - a)
          next if n.length < 1e-9

          t = [a, b, c, n.normalize]
          r = %i[x y z].map { |s| (((lo.send(s) - (cell * 1.8)) / @side).floor)..(((hi.send(s) + (cell * 1.8)) / @side).floor) }
          big = r.map(&:size).inject(:*) > 27
          r[0].each { |i| r[1].each { |j| r[2].each { |k| (@box[[i, j, k]] ||= []) << t if !big || meets?(t, i, j, k) } } }
        end
      end

      # Leaves out boxes a large triangle passes at a distance.
      def meets?(t, i, j, k)
        half = @side / 2
        m = V3.new((i * @side) + half, (j * @side) + half, (k * @side) + half)
        n = t[3]
        (m - t[0]).dot(n).abs <= (half * (n.x.abs + n.y.abs + n.z.abs)) + (@cell * 1.8)
      end

      def at(x, y, z)
        list = close(x, y, z) or return FAR
        best = FAR
        side = lean = 0.0
        list.each do |a, b, c, n|
          h = ((x - a.x) * n.x) + ((y - a.y) * n.y) + ((z - a.z) * n.z)
          next if h * h > best + 1e-6

          d = reach2(a, b, c, n, h, x, y, z)
          # On an edge both sides are equally close: the one seen most squarely tells in from out.
          next unless d < best - 1e-6 || (d < best + 1e-6 && h.abs > lean)

          best = d if d < best
          side = h
          lean = h.abs
        end
        d = Math.sqrt(best)
        @closed && side < 0 ? -d : d
      end

      # Of the triangles in a box, those that can be the nearest one somewhere in a small part of it.
      def close(x, y, z)
        s = @side / 4
        i = (x / s).floor
        j = (y / s).floor
        k = (z / s).floor
        key = [i, j, k]
        return @small[key] if @small.key?(key)

        list = @box[[i.div(4), j.div(4), k.div(4)]]
        if list && list.size > 4
          x = (i + 0.5) * s
          y = (j + 0.5) * s
          z = (k + 0.5) * s
          far = list.map { |a, b, c, n| Math.sqrt(reach2(a, b, c, n, ((x - a.x) * n.x) + ((y - a.y) * n.y) + ((z - a.z) * n.z), x, y, z)) }
          most = far.min + (s * 1.7321) + 1e-3 # from the middle to a corner and back
          list = list.each_index.filter_map { |t| list[t] if far[t] <= most }
        end
        @small[key] = list
      end

      def reach2(a, b, c, n, h, x, y, z)
        px = x - (n.x * h)
        py = y - (n.y * h)
        pz = z - (n.z * h)
        inside = [[a, b], [b, c], [c, a]].all? do |p, q|
          ex = q.x - p.x
          ey = q.y - p.y
          ez = q.z - p.z
          wx = px - p.x
          wy = py - p.y
          wz = pz - p.z
          ((((ey * wz) - (ez * wy)) * n.x) + (((ez * wx) - (ex * wz)) * n.y) + (((ex * wy) - (ey * wx)) * n.z)) >= 0
        end
        return h * h if inside

        [Field.line2(a, b, x, y, z), Field.line2(b, c, x, y, z), Field.line2(c, a, x, y, z)].min
      end
    end

    # Exact distances to a long row of lines. Each box of space keeps the few lines that can be the nearest one there.
    class Close
      FEW = 6

      def initialize(segs, radius)
        lo, hi = Mesh.bounds_of(segs.flatten)
        # Per line: where it starts, where it goes, one over its length squared.
        @segs = segs.map { |a, b| v = b - a; l = v.length2; [a.x, a.y, a.z, v.x, v.y, v.z, l.zero? ? 0.0 : 1.0 / l] }
        @side = [radius / 3.0, (hi - lo).to_a.max / 256.0, 1e-6].max
        @boxes = [{}, {}] # large ones, four times as wide, and small ones
      end

      def at(x, y, z)
        list = @segs.size > FEW ? box(1, @side, x, y, z) : @segs
        best = FAR * FAR
        list.each { |s| d = reach2(s, x, y, z); best = d if d < best }
        Math.sqrt(best)
      end

      def reach2(s, x, y, z)
        ax, ay, az, dx, dy, dz, w = s
        x -= ax
        y -= ay
        z -= az
        t = ((x * dx) + (y * dy) + (z * dz)) * w
        if t > 0
          t = 1.0 if t > 1
          x -= dx * t
          y -= dy * t
          z -= dz * t
        end
        (x * x) + (y * y) + (z * z)
      end

      def box(level, side, x, y, z)
        i = (x / side).floor
        j = (y / side).floor
        k = (z / side).floor
        @boxes[level][[i, j, k]] ||= begin
          mx = (i + 0.5) * side
          my = (j + 0.5) * side
          mz = (k + 0.5) * side
          from = level.zero? ? @segs : box(0, side * 4, mx, my, mz)
          far = from.map { |s| Math.sqrt(reach2(s, mx, my, mz)) }
          most = far.min + (side * 1.7321) # from the middle to a corner and back
          from.each_index.filter_map { |n| from[n] if far[n] <= most }
        end
      end
    end

    class << self
      # ---- simple shapes ---------------------------------------------------------

      def ball(c, r)
        v = V3.new(r, r, r)
        at = ->(x, y, z, _) { Math.sqrt(((x - c.x)**2) + ((y - c.y)**2) + ((z - c.z)**2)) - r }
        new(c - v, c + v, finest: r.zero? ? FAR : r * 2, round: true, at: at) do |g, _|
          xx = g.xs.map { |x| (x - c.x)**2 }
          yy = g.ys.map { |y| (y - c.y)**2 }
          out = []
          g.zs.each { |z| zz = (z - c.z)**2; yy.each { |y2| s = y2 + zz; xx.each { |x2| out << (Math.sqrt(x2 + s) - r) } } }
          out
        end
      end

      # size is the whole box, centred on the frame.
      def box(f, size, round)
        h = size * 0.5
        round = [round, h.x, h.y, h.z].min
        corners = [-1, 1].product([-1, 1], [-1, 1]).map { |a, b, c| f.point(a * h.x, b * h.y, c * h.z) }
        hx = h.x - round
        hy = h.y - round
        hz = h.z - round
        o = f.origin
        ax = f.x
        ay = f.y
        az = f.z
        at = lambda do |x, y, z, _|
          x -= o.x
          y -= o.y
          z -= o.z
          a = ((x * ax.x) + (y * ax.y) + (z * ax.z)).abs - hx
          b = ((x * ay.x) + (y * ay.y) + (z * ay.z)).abs - hy
          c = ((x * az.x) + (y * az.y) + (z * az.z)).abs - hz
          if a <= 0 && b <= 0 && c <= 0
            m = a > b ? a : b
            next (m > c ? m : c) - round
          end
          a = 0.0 if a < 0
          b = 0.0 if b < 0
          c = 0.0 if c < 0
          Math.sqrt((a * a) + (b * b) + (c * c)) - round
        end
        new(*Mesh.bounds_of(corners), finest: h.to_a.min * 2, at: at) do |g, _|
          out = []
          xs = g.xs.map { |x| x - o.x }
          g.zs.each do |z|
            z -= o.z
            g.ys.each do |y|
              y -= o.y
              u0 = (y * ax.y) + (z * ax.z)
              v0 = (y * ay.y) + (z * ay.z)
              w0 = (y * az.y) + (z * az.z)
              xs.each do |x|
                a = (u0 + (x * ax.x)).abs - hx
                b = (v0 + (x * ay.x)).abs - hy
                c = (w0 + (x * az.x)).abs - hz
                if a <= 0 && b <= 0 && c <= 0
                  m = a > b ? a : b
                  out << ((m > c ? m : c) - round)
                else
                  a = 0.0 if a < 0
                  b = 0.0 if b < 0
                  c = 0.0 if c < 0
                  out << (Math.sqrt((a * a) + (b * b) + (c * c)) - round)
                end
              end
            end
          end
          out
        end
      end

      # Stands on the frame, like the cylinder solid.
      def cylinder(f, r, h, round)
        round = [round, r, h / 2].min
        mid = f.point(0, 0, h / 2)
        az = f.z
        v = V3.new(*az.to_a.map { |c| (c.abs * h / 2) + (r * Math.sqrt([1 - (c * c), 0].max)) })
        r1 = r - round
        h1 = (h / 2) - round
        at = lambda do |x, y, z, _|
          x -= mid.x
          y -= mid.y
          z -= mid.z
          w = (x * az.x) + (y * az.y) + (z * az.z)
          a = (x * x) + (y * y) + (z * z) - (w * w)
          a = a > 0 ? Math.sqrt(a) - r1 : -r1
          b = w.abs - h1
          (a <= 0 || b <= 0 ? (a > b ? a : b) : Math.sqrt((a * a) + (b * b))) - round
        end
        new(mid - v, mid + v, finest: [r * 2, h].min, round: r * 2 <= h, at: at) do |g, _|
          out = []
          xs = g.xs.map { |x| x - mid.x }
          g.zs.each do |z|
            z -= mid.z
            g.ys.each do |y|
              y -= mid.y
              w0 = (y * az.y) + (z * az.z)
              s0 = (y * y) + (z * z)
              xs.each do |x|
                w = w0 + (x * az.x)
                a = s0 + (x * x) - (w * w)
                a = a > 0 ? Math.sqrt(a) - r1 : -r1
                b = w.abs - h1
                out << if a <= 0 || b <= 0 then (a > b ? a : b) - round
                       else Math.sqrt((a * a) + (b * b)) - round
                       end
              end
            end
          end
          out
        end
      end

      # A round bar along a line, thick at its radius (0 for just the line).
      def bar(points, radius)
        lo, hi = Mesh.bounds_of(points)
        v = V3.new(radius, radius, radius)
        segs = points.size == 1 ? [[points[0], points[0]]] : points.each_cons(2).to_a
        close = Close.new(segs, radius)
        at = ->(x, y, z, _) { close.at(x, y, z) - radius }
        new(lo - v, hi + v, finest: radius.zero? ? FAR : radius * 2, round: true, at: at) do |g, reach|
          near(g, reach, segs.map { |s| Mesh.bounds_of(s) }, least: radius + (g.cell * 2), want: radius + reach) do |i, best, band|
            a, b = segs[i]
            stamp_line(g, best, a, b, band)
          end.map { |d| d - radius }
        end
      end

      # A closed solid has an inside. An open sheet is a skin without thickness.
      def mesh(m)
        raise CricketError, 'This solid is empty' if m.faces.empty?

        vs = m.verts
        tris = m.triangles.map { |t| t.map { |i| vs[i] } }
        closed = m.closed?
        near_by = nil
        at = lambda do |x, y, z, _|
          near_by ? near_by.at(x, y, z) : FAR
        end
        new(*m.bounds, at: at) do |g, reach|
          near_by = Near.new(tris, g.cell, closed) if near_by.nil? || near_by.cell > g.cell * 1.001
          best = near(g, reach, tris.map { |t| Mesh.bounds_of(t) }, least: g.cell * 2, want: reach) { |i, b, band| stamp_triangle(g, b, *tris[i], band) }
          closed ? sign(g, best, tris) : best
        end
      end

      def formula(expression, vars, centre, size)
        h = size * 0.5
        frame = box(Frame.new(centre), size, 0)
        at = lambda do |x, y, z, far|
          vars = vars.merge('x' => x - centre.x, 'y' => y - centre.y, 'z' => z - centre.z)
          f = expression.call(vars).to_f
          d = frame.at(x, y, z, far)
          f > d || f.nan? ? f : d
        end
        new(centre - h, centre + h, at: at) do |g, reach|
          d = frame.sample(g, reach)
          vars = vars.dup
          p = -1
          g.zs.each do |z|
            vars['z'] = z - centre.z
            g.ys.each do |y|
              vars['y'] = y - centre.y
              g.xs.each do |x|
                next if d[p += 1] > g.cell * 2

                vars['x'] = x - centre.x
                f = expression.call(vars)
                raise CricketError, 'The formula must give a number' unless f.is_a?(Numeric)

                f = f.to_f
                d[p] = f if f > d[p] || f.nan?
              end
            end
          end
          d
        end
      end

      # ---- putting shapes together -------------------------------------------------

      def union(fields, blend)
        thin = fields.min_by(&:finest)
        return fields[0] if fields.size == 1

        lo, hi = fields.any?(&:endless?) ? nil : Mesh.bounds_of(fields.flat_map { |f| [f.lo, f.hi] })
        v = V3.new(1, 1, 1) * (blend / 4.0)
        at = ->(x, y, z, far) { fields.inject(FAR) { |a, f| lower(a, f.at(x, y, z, far + blend), blend) } }
        new(lo && (lo - v), hi && (hi + v), finest: thin.finest, round: thin.round, at: at) do |g, reach|
          out = Array.new(g.size, FAR)
          fields.each { |f| merge(g, out, f, reach + blend, blend) }
          out
        end
      end

      def cut(shape, tools, blend)
        at = ->(x, y, z, far) { -tools.inject(-shape.at(x, y, z, far + blend)) { |a, f| lower(a, f.at(x, y, z, far + blend), blend) } }
        new(shape.lo, shape.hi, finest: shape.finest, round: shape.round, at: at) do |g, reach|
          out = shape.sample(g, reach + blend)
          out.map!(&:-@)
          tools.each { |f| merge(g, out, f, reach + blend, blend) }
          out.map!(&:-@)
        end
      end

      def common(fields, blend)
        ends = fields.reject(&:endless?)
        lo = hi = nil
        unless ends.empty?
          lo = V3.new(*%i[x y z].map { |a| ends.map { |f| f.lo.send(a) }.max })
          hi = V3.new(*%i[x y z].map { |a| ends.map { |f| f.hi.send(a) }.min })
          raise CricketError, 'These shapes do not meet, so they share nothing' unless (hi - lo).to_a.all?(&:positive?)
        end
        at = ->(x, y, z, far) { -fields.inject(FAR) { |a, f| lower(a, -f.at(x, y, z, far + blend), blend) } }
        thin = fields.min_by(&:finest)
        new(lo, hi, finest: thin.finest, round: thin.round, at: at) do |g, reach|
          out = Array.new(g.size, FAR)
          fields.each { |f| blend_in(out, f.sample(g, reach + blend).map!(&:-@), blend, g.nx, g.nz * g.ny, 0) }
          out.map!(&:-@)
        end
      end

      def offset(shape, by)
        v = V3.new(by, by, by)
        raise CricketError, 'Nothing is left when it shrinks this much' if !shape.endless? && (shape.hi - shape.lo + (v * 2)).to_a.min <= 0

        at = ->(x, y, z, far) { shape.at(x, y, z, far + by.abs) - by }
        new(shape.lo && (shape.lo - v), shape.hi && (shape.hi + v), finest: [shape.finest + (2 * by), 0.01].max, round: shape.round, at: at) do |g, reach|
          shape.sample(g, reach + by.abs).map { |d| d - by }
        end
      end

      # Evens out the numbers themselves: bumps and sharp edges smaller than `by` melt away, big shapes stay.
      def smooth(shape, by)
        raise CricketError, 'A shape without end cannot be smoothed. Keep a part of it with "Shared part" first' if shape.endless?

        new(shape.lo, shape.hi, finest: shape.finest, round: shape.round) do |g, reach|
          band = reach + (by * 2)
          v = shape.sample(g, band).map { |d| d.clamp(-band, band) }
          # Three passes with a flat window come close to a bell curve.
          half = by / g.cell / 2.0
          3.times { [[1, g.nx], [g.nx, g.ny], [g.nx * g.ny, g.nz]].each { |step, n| v = window(v, step, n, half) } } if half > 0.05
          v
        end
      end

      # The mean over `half` steps to both sides, parts of a step included.
      def window(v, step, n, half)
        whole = half.floor
        part = half - whole
        wide = 1 + (2 * half)
        out = Array.new(v.size)
        block = step * n
        (0...v.size).step(block) do |b|
          step.times do |s|
            a = b + s
            row = Array.new(n) { |i| v[a + (i * step)] }
            # Around the grid the distance goes on as it did: the empty space there counts too.
            pad = whole + 1
            first, last = n > 1 ? [row[0] - row[1], row[-1] - row[-2]] : [0.0, 0.0]
            row = Array.new(pad) { |i| row[0] + (first * (pad - i)) } + row + Array.new(pad) { |i| row[-1] + (last * (i + 1)) }
            sum = (1..(2 * whole) + 1).sum { |i| row[i] }
            n.times do |i|
              low = row[i]
              high = row[i + (2 * pad)]
              out[a + (i * step)] = (sum + (part * (low + high))) / wide
              sum += high - row[i + 1]
            end
          end
        end
        out
      end

      # from..to: where the wall lies, measured outwards from the skin.
      def shell(shape, from, to)
        v = V3.new(1, 1, 1) * [to, 0].max
        mid = (from + to) / 2.0
        half = (to - from) / 2.0
        at = ->(x, y, z, far) { (shape.at(x, y, z, far + from.abs + to.abs) - mid).abs - half }
        new(shape.lo && (shape.lo - v), shape.hi && (shape.hi + v), finest: [shape.finest, to - from].min, round: shape.round && shape.finest < to - from, at: at) do |g, reach|
          shape.sample(g, reach + [from.abs, to.abs].max).map { |d| (d - mid).abs - half }
        end
      end

      # Tight skin around shapes: hollows and gaps narrower than 2 * r are bridged. Everything that
      # stays r away from the grown outside belongs to the skin.
      def wrap(fields, r, by)
        shape = union(fields, 0.0)
        raise CricketError, 'These shapes go on for ever, so they cannot be wrapped' if shape.endless?

        v = V3.new(1, 1, 1) * by
        new(shape.lo - v, shape.hi + v, finest: r) do |g, reach|
          pad = ((r + reach) / g.cell).ceil + 2
          w = Grid.new(g.x - (pad * g.cell), g.y - (pad * g.cell), g.z - (pad * g.cell), g.cell, g.nx + (2 * pad), g.ny + (2 * pad), g.nz + (2 * pad))
          raise CricketError, 'The gap to close is too large for this resolution. Use a lower resolution or a smaller gap' if w.size > 1_500_000

          d = shape.sample(w, r + reach)
          e = from_outside(w, d, r)
          out = Array.new(g.size)
          p = -1
          g.nz.times do |k|
            g.ny.times do |j|
              q = ((((k + pad) * w.ny) + j + pad) * w.nx) + pad
              g.nx.times do |i|
                a = d[q + i]
                b = r - e[q + i]
                b = a if a < b || a >= r
                out[p += 1] = b - by
              end
            end
          end
          out
        end
      end

      # For places closer than r to the shape: how far to where the shape is r away. Each keeps the
      # nearest place found so far, handed on from neighbour to neighbour in sweeps.
      def from_outside(g, d, r)
        nx = g.nx
        ny = g.ny
        nz = g.nz
        nxy = nx * ny
        c = g.cell
        e = Array.new(g.size, FAR)
        seed = Array.new(g.size)
        list = []
        1.upto(nz - 2) do |k|
          1.upto(ny - 2) do |j|
            a = (k * nxy) + (j * nx)
            1.upto(nx - 2) do |i|
              q = a + i
              v = d[q]
              next if v >= r || v < -2 * c

              list << q << i << j << k
              next unless v > r - (1.8 * c)

              gx = d[q + 1] - d[q - 1]
              gy = d[q + nx] - d[q - nx]
              gz = d[q + nxy] - d[q - nxy]
              l = Math.sqrt((gx * gx) + (gy * gy) + (gz * gz))
              next if l < c * 0.6

              s = (r - v) / l / c
              seed[q] = [i + (gx * s), j + (gy * s), k + (gz * s)]
              e[q] = r - v
            end
          end
        end
        ways = [-1, 0, 1].product([-1, 0, 1], [-1, 0, 1]).map { |x, y, z| x + (y * nx) + (z * nxy) }.select(&:negative?)
        rows = list.each_slice(4).to_a
        4.times do |n|
          changed = false
          (n.even? ? rows : rows.reverse).each do |q, i, j, k|
            best = e[q]
            ways.each do |s|
              t = seed[n.even? ? q + s : q - s] or next
              x = i - t[0]
              y = j - t[1]
              z = k - t[2]
              f = Math.sqrt((x * x) + (y * y) + (z * z)) * c
              if f < best - 1e-9
                best = f
                seed[q] = t
                changed = true
              end
            end
            e[q] = best
          end
          break unless changed
        end
        e
      end

      def morph(a, b, t)
        raise CricketError, 'Morph needs two shapes with an end' if a.endless? || b.endless?

        lo, hi = Mesh.bounds_of([a.lo, a.hi, b.lo, b.hi])
        s = 1.0 - t
        all = (hi - lo).length
        at = ->(x, y, z, far) { (a.at(x, y, z, far + all) * s) + (b.at(x, y, z, far + all) * t) }
        new(lo, hi, at: at) do |g, reach|
          far = reach + all
          other = b.sample(g, far)
          a.sample(g, far).each_with_index.map { |d, i| (d * s) + (other[i] * t) }
        end
      end

      # ---- lattices ------------------------------------------------------------------

      def lattice(kind, cell, wall)
        new(nil, nil, finest: wall, round: kind.end_with?('bars'), at: ->(x, y, z, _) { lattice_at(x, y, z, kind, cell, wall) }) { |g, _| lattice_values(g, kind, cell, wall) }
      end

      # A shape filled with a lattice, with a closed skin if wanted. near: where the walls go
      # from `wall` to `wall_near`, over a distance of `spread`.
      def fill(shape, kind, cell, wall, skin, near, wall_near, spread)
        raise CricketError, 'The shape goes on for ever, so it cannot be filled' if shape.endless?

        thin = [wall, near ? wall_near : wall, skin.positive? ? skin : wall].min
        at = lambda do |x, y, z, far|
          a = shape.at(x, y, z, far + skin)
          w = wall
          if near
            t = (near.at(x, y, z, far + spread) / spread).clamp(0.0, 1.0)
            w = wall_near + ((wall - wall_near) * t * t * (3 - (2 * t)))
          end
          core = lattice_at(x, y, z, kind, cell, w)
          core = a if a > core
          if skin.positive?
            s = -a - skin
            s = a if a > s
            core = s if s < core
          end
          core
        end
        new(shape.lo, shape.hi, finest: thin, round: kind.end_with?('bars') && !(skin.positive? && skin <= thin), at: at) do |g, reach|
          d = shape.sample(g, reach + skin)
          walls = wall
          if near
            walls = near.sample(g, spread.to_f).map do |q|
              t = q / spread
              t = 0.0 if t < 0
              t = 1.0 if t > 1
              wall_near + ((wall - wall_near) * t * t * (3 - (2 * t)))
            end
          end
          l = lattice_values(g, kind, cell, walls, d)
          d.each_index do |i|
            a = d[i]
            b = l[i]
            core = a > b ? a : b
            if skin.positive?
              s = -a - skin
              s = a if a > s
              core = s if s < core
            end
            l[i] = core
          end
          l
        end
      end

      # The same as lattice_values, for one place.
      def lattice_at(x, y, z, kind, size, wall)
        if kind.end_with?('bars')
          x = ((x / size) - (x / size).round) * size
          y = ((y / size) - (y / size).round) * size
          z = ((z / size) - (z / size).round) * size
          s = (x * x) + (y * y) + (z * z)
          if kind == 'bars'
            x = x.abs
            y = y.abs
            z = z.abs
            t = x > y ? x : y
            t = z if z > t
            s -= t * t
          else
            # The nearest of four diagonals is the one that points the same way in x, y and z.
            t = x.abs + y.abs + z.abs
            s -= t * t / 3
          end
          return (s > 0 ? Math.sqrt(s) : 0.0) - (wall / 2.0)
        end
        w = 2 * Math::PI / size
        sx = Math.sin(x * w)
        cx = Math.cos(x * w)
        sy = Math.sin(y * w)
        cy = Math.cos(y * w)
        sz = Math.sin(z * w)
        cz = Math.cos(z * w)
        case kind
        when 'primitive'
          f = cx + cy + cz
          s = (sx * sx) + (sy * sy) + (sz * sz)
        when 'diamond'
          f = (cx * cy * cz) - (sx * sy * sz)
          s = (((sx * cy * cz) + (cx * sy * sz))**2) + (((cx * sy * cz) + (sx * cy * sz))**2) + (((cx * cy * sz) + (sx * sy * cz))**2)
        else
          f = (sx * cy) + (sy * cz) + (sz * cx)
          s = (((cx * cy) - (sz * sx))**2) + (((cy * cz) - (sx * sy))**2) + (((cz * cx) - (sy * sz))**2)
        end
        (f.abs / (Math.sqrt(s < 0.15 ? 0.15 : s) * w)) - (wall / 2.0)
      end

      # The lower of two, rounded off where they are within k of each other.
      def lower(a, b, k)
        d = b - a
        return a if d >= k
        return b if d <= -k
        return d < 0 ? b : a if k.zero?

        h = k - (d < 0 ? -d : d)
        (d < 0 ? b : a) - (h * h / (k * 4.0))
      end

      # Squared distance from a place to the line from a to b.
      def line2(a, b, x, y, z)
        dx = b.x - a.x
        dy = b.y - a.y
        dz = b.z - a.z
        x -= a.x
        y -= a.y
        z -= a.z
        l = (dx * dx) + (dy * dy) + (dz * dz)
        t = l.zero? ? 0.0 : (((x * dx) + (y * dy) + (z * dz)) / l).clamp(0.0, 1.0)
        ((x - (dx * t))**2) + ((y - (dy * t))**2) + ((z - (dz * t))**2)
      end

      # Values only where `inside` is close to or below zero.
      def lattice_values(g, kind, size, walls, inside = nil)
        w = 2 * Math::PI / size
        limit = g.cell * 2
        even = walls.is_a?(Array) ? nil : walls / 2.0
        bars = kind.end_with?('bars')
        table = lambda do |list|
          bars ? list.map { |v| ((v / size) - (v / size).round) * size } : list.map { |v| [Math.sin(v * w), Math.cos(v * w)] }
        end
        xs = table.(g.xs)
        ys = table.(g.ys)
        zs = table.(g.zs)
        out = Array.new(g.size, FAR)
        p = -1
        zs.each do |sz, cz|
          ys.each do |sy, cy|
            xs.each do |sx, cx|
              p += 1
              next if inside && inside[p] > limit

              if bars
                x2 = sx * sx
                y2 = sy * sy
                z2 = sz * sz
                if kind == 'bars'
                  m = x2 + y2
                  n = y2 + z2
                  m = n if n < m
                  n = x2 + z2
                  m = n if n < m
                else
                  # The four diagonals through the middle of each cell.
                  a = sx + sy
                  b = sx - sy
                  t = (a + sz).abs
                  n = (a - sz).abs
                  t = n if n > t
                  n = (b + sz).abs
                  t = n if n > t
                  n = (b - sz).abs
                  t = n if n > t
                  m = x2 + y2 + z2 - (t * t / 3)
                  m = 0.0 if m < 0
                end
                out[p] = Math.sqrt(m) - (even || (walls[p] / 2.0))
                next
              end

              case kind
              when 'primitive'
                f = cx + cy + cz
                gx = sx
                gy = sy
                gz = sz
              when 'diamond'
                f = (cx * cy * cz) - (sx * sy * sz)
                gx = (sx * cy * cz) + (cx * sy * sz)
                gy = (cx * sy * cz) + (sx * cy * sz)
                gz = (cx * cy * sz) + (sx * sy * cz)
              else
                f = (sx * cy) + (sy * cz) + (sz * cx)
                gx = (cx * cy) - (sz * sx)
                gy = (cy * cz) - (sx * sy)
                gz = (cz * cx) - (sy * sz)
              end
              s = (gx * gx) + (gy * gy) + (gz * gz)
              out[p] = (f.abs / (Math.sqrt(s < 0.15 ? 0.15 : s) * w)) - (even || (walls[p] / 2.0))
            end
          end
        end
        out
      end

      # ---- the sums underneath --------------------------------------------------------

      # Works a shape into `out`, looking only at the part of the grid around it.
      def merge(g, out, field, reach, blend)
        if field.endless?
          blend_in(out, field.sample(g, reach), blend, g.nx, g.ny * g.nz, 0)
          return
        end
        sub, (i0, j0, k0) = g.around(field.lo, field.hi, reach)
        return unless sub

        vals = field.sample(sub, reach)
        sub.nz.times do |k|
          blend_in(out, vals, blend, sub.nx, sub.ny, (((k0 + k) * g.ny) + j0) * g.nx + i0, g.nx, k * sub.nx * sub.ny)
        end
      end

      # Keeps the lower of two in `out`, rounded off where they are within k of each other.
      def blend_in(out, vals, k, wide, rows, to, stride = wide, from = 0)
        k4 = k * 4.0
        p = from
        rows.times do |j|
          q = to + (j * stride)
          stop = q + wide
          while q < stop
            a = out[q]
            b = vals[p]
            d = b - a
            if d < k
              if d <= -k || k.zero? then out[q] = b if d < 0
              else
                h = k - (d < 0 ? -d : d)
                out[q] = (d < 0 ? b : a) - (h * h / k4)
              end
            end
            q += 1
            p += 1
          end
        end
      end

      BUDGET = 1_200_000

      # Shortest distances to many small pieces. Each piece is stamped on the grid around itself;
      # what lies further away is filled in from its neighbours, a few percent off at most.
      def near(g, reach, boxes, least:, want:)
        band = want
        cost = ->(b) { boxes.sum { |lo, hi| [hi.x - lo.x, hi.y - lo.y, hi.z - lo.z].zip([g.nx, g.ny, g.nz]).inject(1) { |t, (s, n)| t * [((s + (2 * b)) / g.cell) + 1, n].min } } }
        band = [band * 0.6, least].max while band > least && cost.(band) > BUDGET
        raise CricketError, 'This is too much detail to work out. Use a lower resolution, a smaller radius or fewer faces' if cost.(band) > BUDGET * 30

        best = Array.new(g.size, FAR)
        boxes.each_index { |i| yield i, best, band }
        spread(g, best) if band < want && best.include?(FAR)
        best
      end

      # Loops over the grid points within `band` of a box.
      def range(from, to, start, cell, n, band)
        a = ((from - band - start) / cell).ceil
        b = ((to + band - start) / cell).floor
        [a < 0 ? 0 : a, b > n - 1 ? n - 1 : b]
      end

      def stamp_line(g, best, a, b, band)
        lo, hi = Mesh.bounds_of([a, b])
        i0, i1 = range(lo.x, hi.x, g.x, g.cell, g.nx, band)
        j0, j1 = range(lo.y, hi.y, g.y, g.cell, g.ny, band)
        k0, k1 = range(lo.z, hi.z, g.z, g.cell, g.nz, band)
        dx = b.x - a.x
        dy = b.y - a.y
        dz = b.z - a.z
        l2 = (dx * dx) + (dy * dy) + (dz * dz)
        l2 = 1.0 if l2.zero?
        cell = g.cell
        k0.upto(k1) do |k|
          pz = g.z + (k * cell) - a.z
          j0.upto(j1) do |j|
            py = g.y + (j * cell) - a.y
            r = ((k * g.ny) + j) * g.nx
            s = (py * dy) + (pz * dz)
            i = i0
            while i <= i1
              px = g.x + (i * cell) - a.x
              t = ((px * dx) + s) / l2
              t = 0.0 if t < 0
              t = 1.0 if t > 1
              ex = px - (dx * t)
              ey = py - (dy * t)
              ez = pz - (dz * t)
              d = Math.sqrt((ex * ex) + (ey * ey) + (ez * ez))
              best[r + i] = d if d < best[r + i]
              i += 1
            end
          end
        end
      end

      def stamp_triangle(g, best, a, b, c, band)
        n = (b - a).cross(c - a)
        l = n.length
        # A sliver is as good as its longest side.
        if l < 1e-9
          p, q = [[a, b], [b, c], [c, a]].max_by { |s, e| s.distance(e) }
          return stamp_line(g, best, p, q, band)
        end
        n /= l
        lo, hi = Mesh.bounds_of([a, b, c])
        i0, i1 = range(lo.x, hi.x, g.x, g.cell, g.nx, band)
        j0, j1 = range(lo.y, hi.y, g.y, g.cell, g.ny, band)
        k0, k1 = range(lo.z, hi.z, g.z, g.cell, g.nz, band)
        nx = n.x
        ny = n.y
        nz = n.z
        cell = g.cell
        # Per side: its start, direction, length squared, and the direction inwards.
        sides = [[a, b], [b, c], [c, a]].map do |s, e|
          v = e - s
          w = n.cross(v)
          [s.x - a.x, s.y - a.y, s.z - a.z, v.x, v.y, v.z, v.length2, w.x, w.y, w.z]
        end
        k0.upto(k1) do |k|
          pz = g.z + (k * cell) - a.z
          j0.upto(j1) do |j|
            py = g.y + (j * cell) - a.y
            r = ((k * g.ny) + j) * g.nx
            s = (py * ny) + (pz * nz)
            i = i0 - 1
            while (i += 1) <= i1
              px = g.x + (i * cell) - a.x
              h = (s + (px * nx)).abs
              old = best[r + i]
              next if h >= old || h > band

              d2 = nil
              sides.each do |sx, sy, sz, vx, vy, vz, l2, wx, wy, wz|
                qx = px - sx
                qy = py - sy
                qz = pz - sz
                next if (qx * wx) + (qy * wy) + (qz * wz) >= 0

                t = ((qx * vx) + (qy * vy) + (qz * vz)) / l2
                t = 0.0 if t < 0
                t = 1.0 if t > 1
                qx -= vx * t
                qy -= vy * t
                qz -= vz * t
                e2 = (qx * qx) + (qy * qy) + (qz * qz)
                d2 = e2 if d2.nil? || e2 < d2
              end
              h = Math.sqrt(d2) if d2
              best[r + i] = h if h < old
            end
          end
        end
      end

      # Makes the distances negative inside, by counting the walls passed along each row.
      def sign(g, best, tris)
        rows = Array.new(g.ny * g.nz)
        oy = g.y + (g.cell * 1.237e-5) # just off the grid, so that a row never runs along an edge
        oz = g.z + (g.cell * 2.713e-5)
        tris.each do |a, b, c|
          ay = a.y - oy
          az = a.z - oz
          by = b.y - oy
          bz = b.z - oz
          cy = c.y - oy
          cz = c.z - oz
          area = ((by - ay) * (cz - az)) - ((bz - az) * (cy - ay))
          next if area.abs < 1e-12

          j0 = [([ay, by, cy].min / g.cell).ceil, 0].max
          j1 = [([ay, by, cy].max / g.cell).floor, g.ny - 1].min
          k0 = [([az, bz, cz].min / g.cell).ceil, 0].max
          k1 = [([az, bz, cz].max / g.cell).floor, g.nz - 1].min
          way = area.positive? ? 1 : -1
          k0.upto(k1) do |k|
            z = k * g.cell
            j0.upto(j1) do |j|
              y = j * g.cell
              u = (((by - y) * (cz - z)) - ((bz - z) * (cy - y))) / area
              v = (((cy - y) * (az - z)) - ((cz - z) * (ay - y))) / area
              w = 1 - u - v
              next if u < 0 || v < 0 || w < 0

              (rows[(k * g.ny) + j] ||= []) << [(a.x * u) + (b.x * v) + (c.x * w), way]
            end
          end
        end
        rows.each_with_index do |hits, r|
          next unless hits

          hits.sort_by!(&:first)
          turns = 0
          hits.each_with_index do |(x, way), n|
            turns += way
            next if turns.zero? || n == hits.size - 1

            i = [((x - g.x) / g.cell).ceil, 0].max
            last = [((hits[n + 1][0] - g.x) / g.cell).ceil - 1, g.nx - 1].min
            (i..last).each { |q| best[(r * g.nx) + q] = -best[(r * g.nx) + q].abs }
          end
        end
        best
      end

      # Fills in what was not reached, sweeping there and back.
      def spread(g, d)
        nx = g.nx
        nxy = nx * g.ny
        back = []
        [-1, 0].each { |z| [-1, 0, 1].each { |y| [-1, 0, 1].each { |x| back << [(z * nxy) + (y * nx) + x, g.cell * Math.sqrt((x * x) + (y * y) + (z * z))] if ([z, y, x] <=> [0, 0, 0]) == -1 } } }
        sweep = lambda do |ks, js, is, steps|
          ks.each do |k|
            js.each do |j|
              r = (k * nxy) + (j * nx)
              is.each do |i|
                p = r + i
                m = d[p]
                steps.each { |o, l| v = d[p + o] + l; m = v if v < m }
                d[p] = m
              end
            end
          end
        end
        inner = [g.nz, g.ny, nx].map { |n| (1..(n - 2)).to_a }
        sweep.(*inner, back)
        sweep.(*inner.map(&:reverse), back.map { |o, l| [-o, l] })
        # The outermost layer takes over from the one inside it.
        fix = ->(v, n) { v.clamp(1, [n - 2, 1].max) }
        g.nz.times do |k|
          g.ny.times do |j|
            edge = k.zero? || k == g.nz - 1 || j.zero? || j == g.ny - 1
            (edge ? (0...nx) : [0, nx - 1]).each do |i|
              p = (k * nxy) + (j * nx) + i
              q = (fix.(k, g.nz) * nxy) + (fix.(j, g.ny) * nx) + fix.(i, nx)
              d[p] = d[q] if d[p] >= FAR && q < d.size
            end
          end
        end
      end
    end
  end
end
