# frozen_string_literal: true

require_relative 'solids'
require_relative 'voronoi3'

module Cricket
  # Rigid bodies that fall, bump into each other and come to rest: convex shapes and balls, on a level ground
  # and against shapes that stand still.
  #
  # Contacts are solved with sequential impulses: every contact point pushes just hard enough, and all of them
  # take turns until they agree. The pushes of the last step are the first guess for the next (warm starting),
  # and each step is cut in four, with contacts that give way a little like a stiff, damped spring. Bodies that
  # lie still are put to sleep and cost nothing until something moving touches them. At the end all are woken
  # together to see whether the pile really stands, and the last small overlaps are taken out.
  #
  # Inside, one unit is the size of a typical body and gravity is 1, so that pebbles and boulders fall alike.
  module Settle
    MOST_CORNERS = 60

    # A convex shape around its centre of mass. faces: [nx, ny, nz, distance, [corner, ...]].
    class Hull
      attr_reader :verts, :core, :faces, :ball, :reach, :thin, :rolls, :inertia, :mass, :inverse, :centre

      # Takes a closed convex Mesh. Corners are stored as one flat list of numbers.
      def self.solid(mesh, centre = nil)
        tris = mesh.triangles.map { |t| t.map { |i| mesh.verts[i] } }
        mass, middle, inertia = weigh(tris)
        at = centre || middle
        verts = mesh.verts.flat_map { |v| (v - at).to_a }
        faces = mesh.faces.each_index.map do |i|
          n = mesh.face_normal(i)
          [n.x, n.y, n.z, mesh.faces[i].map { |k| (mesh.verts[k] - at).dot(n) }.max, mesh.faces[i]]
        end
        new(verts, faces, mass: mass, inertia: inertia, centre: at)
      end

      def self.ball(radius, centre = V3::O)
        m = 4 / 3.0 * Math::PI * (radius**3)
        i = 0.4 * m * radius * radius
        new([0.0, 0.0, 0.0], [], ball: radius, mass: m, inertia: [i, 0.0, 0.0, i, 0.0, i], centre: centre)
      end

      # Volume, centre and moments about the centre (xx, xy, xz, yy, yz, zz), from a fan of tetrahedra.
      def self.weigh(tris)
        o = tris[0][0]
        sum = 0.0
        c = V3::O
        s = Array.new(6, 0.0)
        tris.each do |t|
          p, q, r = t.map { |v| v - o }
          w = p.dot(q.cross(r)) / 6
          sum += w
          m = p + q + r
          c += m * (w / 4)
          pairs = [%i[x x], %i[x y], %i[x z], %i[y y], %i[y z], %i[z z]]
          pairs.each_with_index { |(a, b), k| s[k] += w / 20 * ([p, q, r, m].sum { |v| v.public_send(a) * v.public_send(b) }) }
        end
        c /= sum
        xx, xy, xz, yy, yz, zz = s
        xx -= sum * c.x * c.x
        xy -= sum * c.x * c.y
        xz -= sum * c.x * c.z
        yy -= sum * c.y * c.y
        yz -= sum * c.y * c.z
        zz -= sum * c.z * c.z
        [sum, o + c, [yy + zz, -xy, -xz, xx + zz, -yz, xx + yy]]
      end

      def initialize(verts, faces, mass:, inertia:, centre:, ball: 0.0)
        @verts = verts
        @faces = faces
        @ball = ball
        @mass = mass
        @centre = centre
        @inertia = inertia
        @inverse = invert(inertia)
        @reach = verts.each_slice(3).map { |x, y, z| Math.sqrt((x * x) + (y * y) + (z * z)) }.max + ball
        @thin = ball.positive? ? ball : faces.map { |f| f[3] }.min
        @rolls = ball.positive? || faces.size > 9 ? @thin : 0.0 # radius to roll on, 0 for what cannot
        @core = ball.positive? ? verts : shrink([0.04, faces.map { |f| f[3] }.min * 0.2].min)
      end

      def invert(m)
        a, b, c, d, e, f = m
        k = (a * ((d * f) - (e * e))) - (b * ((b * f) - (c * e))) + (c * ((b * e) - (c * d)))
        [((d * f) - (e * e)) / k, ((c * e) - (b * f)) / k, ((b * e) - (c * d)) / k,
         ((a * f) - (c * c)) / k, ((b * c) - (a * e)) / k, ((a * d) - (b * b)) / k]
      end

      # The same corners moved inwards, about `depth` behind every face. Two shapes that just touch have cores
      # that are apart, and the shortest way between the cores tells which way the shapes should be pushed.
      def shrink(depth)
        sums = Array.new(verts.size / 3) { Array.new(9, 0.0) }
        faces.each do |nx, ny, nz, _, loop|
          loop.each do |i|
            s = sums[i]
            [nx * nx, nx * ny, nx * nz, ny * ny, ny * nz, nz * nz, nx, ny, nz].each_with_index { |v, k| s[k] += v }
          end
        end
        sums.each_with_index.flat_map do |s, i|
          s[0] += 1e-3
          s[3] += 1e-3
          s[5] += 1e-3
          a, b, c, d, e, f = invert(s[0, 6])
          x, y, z = s[6, 3]
          way = V3.new((a * x) + (b * y) + (c * z), (b * x) + (d * y) + (e * z), (c * x) + (e * y) + (f * z))
          way = way.normalize * 3 if way.length > 3
          at = V3.new(*verts[i * 3, 3])
          (at - (way * depth)).to_a
        end
      end
    end

    # One flat, convex piece of a shape that stands still and is not convex as a whole. Only its front counts.
    # bends: for every edge, how far the surface folds back behind it, in degrees.
    class Facet < Hull
      attr_reader :bends

      def initialize(points, bends)
        n = Poly.area_vector(points).normalize
        flat = points.flat_map(&:to_a)
        ids = (0...points.size).to_a
        d = points[0].dot(n)
        super(flat, [[n.x, n.y, n.z, d, ids], [-n.x, -n.y, -n.z, -d, ids.reverse]], mass: 1.0, inertia: [1.0, 0.0, 0.0, 1.0, 0.0, 1.0], centre: V3::O)
        @core = @verts
        @bends = bends
      end
    end

    class Body
      attr_reader :hull, :id, :pts, :r, :low, :high, :fixed
      attr_accessor :x, :y, :z, :q, :im, :ii, :asleep, :calm, :moved, :pace, :room, :slot, :load, :slip, :mark, :since, :path

      def initialize(hull, id, at, quaternion, fixed: false)
        @hull = hull
        @id = id
        @x, @y, @z = at
        @q = quaternion
        @fixed = fixed
        @asleep = fixed
        @calm = 0
        @moved = 0.0
        @pace = @load = @slip = @path = 0.0
        @im = fixed ? 0.0 : 1 / hull.mass
        @ii = Array.new(6, 0.0)
        pose
      end

      def facet? = @hull.is_a?(Facet)

      # Works out the corners, the box around them and the moments for the present position.
      def pose
        w, i, j, k = @q
        @r = r = [1 - (2 * ((j * j) + (k * k))), 2 * ((i * j) - (w * k)), 2 * ((i * k) + (w * j)),
                  2 * ((i * j) + (w * k)), 1 - (2 * ((i * i) + (k * k))), 2 * ((j * k) - (w * i)),
                  2 * ((i * k) - (w * j)), 2 * ((j * k) + (w * i)), 1 - (2 * ((i * i) + (j * j)))]
        @pts = place(@hull.verts)
        @core = @hull.core.equal?(@hull.verts) ? @pts : nil
        fit
        turn_moments(r) unless @fixed
      end

      def core = @core ||= place(@hull.core)

      def place(list)
        a, b, c, d, e, f, g, h, i = @r
        out = Array.new(list.size)
        k = 0
        n = list.size
        while k < n
          x = list[k]
          y = list[k + 1]
          z = list[k + 2]
          out[k] = (a * x) + (b * y) + (c * z) + @x
          out[k + 1] = (d * x) + (e * y) + (f * z) + @y
          out[k + 2] = (g * x) + (h * y) + (i * z) + @z
          k += 3
        end
        out
      end

      def fit
        b = @hull.ball
        if b.positive?
          @low = [@x - b, @y - b, @z - b]
          @high = [@x + b, @y + b, @z + b]
          return
        end
        p = @pts
        x0 = x1 = p[0]
        y0 = y1 = p[1]
        z0 = z1 = p[2]
        k = 3
        n = p.size
        while k < n
          v = p[k]
          if v < x0 then x0 = v
          elsif v > x1 then x1 = v
          end
          v = p[k + 1]
          if v < y0 then y0 = v
          elsif v > y1 then y1 = v
          end
          v = p[k + 2]
          if v < z0 then z0 = v
          elsif v > z1 then z1 = v
          end
          k += 3
        end
        @low = [x0, y0, z0]
        @high = [x1, y1, z1]
      end

      # Inverse moments in world directions: R * inverse * R transposed.
      def turn_moments(r)
        a, b, c, d, e, f = @hull.inverse
        r0, r1, r2, r3, r4, r5, r6, r7, r8 = r
        x0 = (r0 * a) + (r1 * b) + (r2 * c)
        x1 = (r0 * b) + (r1 * d) + (r2 * e)
        x2 = (r0 * c) + (r1 * e) + (r2 * f)
        y0 = (r3 * a) + (r4 * b) + (r5 * c)
        y1 = (r3 * b) + (r4 * d) + (r5 * e)
        y2 = (r3 * c) + (r4 * e) + (r5 * f)
        z0 = (r6 * a) + (r7 * b) + (r8 * c)
        z1 = (r6 * b) + (r7 * d) + (r8 * e)
        z2 = (r6 * c) + (r7 * e) + (r8 * f)
        @ii = [(x0 * r0) + (x1 * r1) + (x2 * r2), (x0 * r3) + (x1 * r4) + (x2 * r5), (x0 * r6) + (x1 * r7) + (x2 * r8),
               (y0 * r3) + (y1 * r4) + (y2 * r5), (y0 * r6) + (y1 * r7) + (y2 * r8), (z0 * r6) + (z1 * r7) + (z2 * r8)]
      end

      # World direction -> direction in the body.
      def inward(x, y, z)
        r = @r
        [(r[0] * x) + (r[3] * y) + (r[6] * z), (r[1] * x) + (r[4] * y) + (r[7] * z), (r[2] * x) + (r[5] * y) + (r[8] * z)]
      end

      def outward(x, y, z)
        r = @r
        [(r[0] * x) + (r[1] * y) + (r[2] * z), (r[3] * x) + (r[4] * y) + (r[5] * z), (r[6] * x) + (r[7] * y) + (r[8] * z)]
      end

      # The face that looks most along a world direction.
      def facing(x, y, z)
        u, v, w = inward(x, y, z)
        best = nil
        most = -2.0
        @hull.faces.each do |f|
          d = (f[0] * u) + (f[1] * v) + (f[2] * w)
          next if d <= most

          most = d
          best = f
        end
        best
      end

      # The corner furthest along a direction, and how far it is.
      def furthest(list, x, y, z)
        best = 0
        most = (list[0] * x) + (list[1] * y) + (list[2] * z)
        k = 3
        n = list.size
        while k < n
          d = (list[k] * x) + (list[k + 1] * y) + (list[k + 2] * z)
          if d > most
            most = d
            best = k
          end
          k += 3
        end
        [best, most]
      end
    end

    # Where two convex shapes meet.
    module Meeting
      module_function

      # [nx, ny, nz (from a to b), distance, corners and their share] between the cores, or nil when they overlap.
      # Grows a simplex of differences of corners towards the origin (Gilbert, Johnson and Keerthi).
      def nearest(a, b, first)
        pa = a.core
        pb = b.core
        i, j = first || [0, 0]
        s = [[i, j, pb[j] - pa[i], pb[j + 1] - pa[i + 1], pb[j + 2] - pa[i + 2], 1.0]]
        x = y = z = d2 = 0.0
        30.times do
          s = closest(s) or return nil
          x = y = z = 0.0
          s.each do |_, _, u, v, w, share|
            x += u * share
            y += v * share
            z += w * share
          end
          d2 = (x * x) + (y * y) + (z * z)
          return nil if d2 < 1e-12

          i, da = a.furthest(pa, x, y, z)
          j, db = b.furthest(pb, -x, -y, -z)
          break if d2 + da + db <= 1e-5 * d2 || s.any? { |t| t[0] == i && t[1] == j }

          s << [i, j, pb[j] - pa[i], pb[j + 1] - pa[i + 1], pb[j + 2] - pa[i + 2], 0.0]
        end
        d = Math.sqrt(d2)
        [x / d, y / d, z / d, d, s]
      end

      # Keeps the corners of the simplex that hold the point closest to the origin, with their shares.
      def closest(s)
        case s.size
        when 1 then s[0][5] = 1.0
        when 2 then s = on_line(s[0], s[1])
        when 3 then s = on_triangle(*s)
        else
          best = nil
          least = Float::INFINITY
          [[0, 1, 2, 3], [0, 3, 1, 2], [0, 2, 3, 1], [1, 3, 2, 0]].each do |i, j, k, l|
            next unless outside?(s[i], s[j], s[k], s[l])

            t = on_triangle(s[i], s[j], s[k]).map(&:dup)
            x = t.sum { |q| q[2] * q[5] }
            y = t.sum { |q| q[3] * q[5] }
            z = t.sum { |q| q[4] * q[5] }
            d = (x * x) + (y * y) + (z * z)
            best, least = t, d if d < least
          end
          s = best
        end
        s
      end

      def on_line(p, q)
        ux = q[2] - p[2]
        uy = q[3] - p[3]
        uz = q[4] - p[4]
        l = (ux * ux) + (uy * uy) + (uz * uz)
        t = l < 1e-18 ? 0.0 : -((p[2] * ux) + (p[3] * uy) + (p[4] * uz)) / l
        if t <= 0
          p[5] = 1.0
          [p]
        elsif t >= 1
          q[5] = 1.0
          [q]
        else
          p[5] = 1 - t
          q[5] = t
          [p, q]
        end
      end

      # Closest point of a triangle to the origin, region by region (Ericson, Real-Time Collision Detection).
      def on_triangle(a, b, c)
        ax, ay, az = a[2], a[3], a[4]
        bx, by, bz = b[2], b[3], b[4]
        cx, cy, cz = c[2], c[3], c[4]
        ux = bx - ax
        uy = by - ay
        uz = bz - az
        vx = cx - ax
        vy = cy - ay
        vz = cz - az
        d1 = -((ux * ax) + (uy * ay) + (uz * az))
        d2 = -((vx * ax) + (vy * ay) + (vz * az))
        return alone(a) if d1 <= 0 && d2 <= 0

        d3 = -((ux * bx) + (uy * by) + (uz * bz))
        d4 = -((vx * bx) + (vy * by) + (vz * bz))
        return alone(b) if d3 >= 0 && d4 <= d3

        vc = (d1 * d4) - (d3 * d2)
        return shared(a, b, d1 / (d1 - d3)) if vc <= 0 && d1 >= 0 && d3 <= 0

        d5 = -((ux * cx) + (uy * cy) + (uz * cz))
        d6 = -((vx * cx) + (vy * cy) + (vz * cz))
        return alone(c) if d6 >= 0 && d5 <= d6

        vb = (d5 * d2) - (d1 * d6)
        return shared(a, c, d2 / (d2 - d6)) if vb <= 0 && d2 >= 0 && d6 <= 0

        va = (d3 * d6) - (d5 * d4)
        return shared(b, c, (d4 - d3) / ((d4 - d3) + (d5 - d6))) if va <= 0 && d4 >= d3 && d5 >= d6

        k = va + vb + vc
        a[5] = va / k
        b[5] = vb / k
        c[5] = vc / k
        [a, b, c]
      end

      def alone(p)
        p[5] = 1.0
        [p]
      end

      def shared(p, q, t)
        p[5] = 1 - t
        q[5] = t
        [p, q]
      end

      # Is the origin on the other side of the face a, b, c than corner d? Also true for a flat tetrahedron.
      def outside?(a, b, c, d)
        ux = b[2] - a[2]
        uy = b[3] - a[3]
        uz = b[4] - a[4]
        vx = c[2] - a[2]
        vy = c[3] - a[3]
        vz = c[4] - a[4]
        nx = (uy * vz) - (uz * vy)
        ny = (uz * vx) - (ux * vz)
        nz = (ux * vy) - (uy * vx)
        own = -((nx * a[2]) + (ny * a[3]) + (nz * a[4]))
        other = (nx * (d[2] - a[2])) + (ny * (d[3] - a[3])) + (nz * (d[4] - a[4]))
        own * other <= 0 || other.abs < 1e-12
      end

      # Where a and b touch, or will within `margin`: [[nx, ny, nz], [[x, y, z, gap], ...], first corners], where the
      # normal points from a to b and x, y, z lies halfway across the gap. Or a number: how far apart they are at least.
      def find(a, b, margin, first)
        return facet(b, a, margin, first) if a.facet?
        return with_ball(a, b, margin, first) if a.hull.ball.positive? || b.hull.ball.positive?

        near = nearest(a, b, first)
        unless near
          n, gap, of_a = deepest(a, b)
          return gap if gap > margin

          return [n, clip(a, b, n, of_a, margin), nil]
        end
        x, y, z, dist, s = near
        return dist - 0.25 if dist - 0.25 > margin # the cores lie at most 0.12 inside

        gap = between(a, b, x, y, z)
        return gap if gap > margin

        n = [x, y, z]
        kind = nil
        # Pushing square to a face is steadier, so that wins unless it is clearly worse.
        limit = gap - 0.002
        f = a.facing(x, y, z)
        u = a.outward(f[0], f[1], f[2])
        g = between(a, b, *u)
        return g if g > margin

        n, gap, kind, limit = u, g, true, g + 0.002 if g > limit
        f = b.facing(-x, -y, -z)
        u = b.outward(-f[0], -f[1], -f[2])
        g = between(a, b, *u)
        return g if g > margin

        n, gap, kind = u, g, false if g > limit
        hint = s[0][0, 2]
        unless kind.nil?
          points = clip(a, b, n, kind, margin)
          return [n, points, hint] unless points.empty?
        end
        [n, [touch(a, b, s, n, gap)], hint]
      end

      # Free space between two shapes, measured along a direction. Negative when they overlap there.
      def between(a, b, x, y, z) = -b.furthest(b.pts, -x, -y, -z)[1] - a.furthest(a.pts, x, y, z)[1]

      # The point halfway between the closest spots of two edges.
      def touch(a, b, s, n, gap)
        x = y = z = 0.0
        s.each do |i, j, _, _, _, share|
          h = share / 2
          x += (a.pts[i] + b.pts[j]) * h
          y += (a.pts[i + 1] + b.pts[j + 1]) * h
          z += (a.pts[i + 2] + b.pts[j + 2]) * h
        end
        [x, y, z, gap]
      end

      # For shapes that already overlap deeply: the face with the shortest way out.
      def deepest(a, b)
        best = nil
        [[a, 1], [b, -1]].each do |body, sign|
          body.hull.faces.each do |f|
            u = body.outward(f[0] * sign, f[1] * sign, f[2] * sign)
            g = between(a, b, *u)
            best = [u, g, sign == 1] if best.nil? || g > best[1]
          end
        end
        best
      end

      # Corners of the face of one shape that lie over the face of the other, only the few that matter.
      # top: of its far side instead.
      def clip(a, b, n, of_a, margin, top: false)
        x, y, z = n
        flat, other, side = of_a ? [a, b, 1] : [b, a, -1]
        x *= side
        y *= side
        z *= side
        base = flat.facing(x, y, z)[4]
        p = flat.pts
        o = base[0] * 3
        level = (p[o] * x) + (p[o + 1] * y) + (p[o + 2] * z)
        q = other.pts
        poly = (top ? other.facing(x, y, z) : other.facing(-x, -y, -z))[4].map { |i| [q[i * 3], q[(i * 3) + 1], q[(i * 3) + 2]] }
        k = base[-1] * 3
        walls = []
        base.each do |i|
          i *= 3
          ex = p[i] - p[k]
          ey = p[i + 1] - p[k + 1]
          ez = p[i + 2] - p[k + 2]
          # Square to the edge, pointing out of the face.
          ox = (ey * z) - (ez * y)
          oy = (ez * x) - (ex * z)
          oz = (ex * y) - (ey * x)
          walls << [ox, oy, oz, (p[i] * ox) + (p[i + 1] * oy) + (p[i + 2] * oz)]
          poly = cut(poly, *walls[-1])
          break if poly.empty?

          k = i
        end
        unless top # the deepest corner may belong to another face
          i, = other.furthest(q, -x, -y, -z)
          u, v, w = q[i, 3]
          poly << [u, v, w] if walls.size == base.size && walls.all? { |ox, oy, oz, limit| (u * ox) + (v * oy) + (w * oz) <= limit }
        end
        points = poly.filter_map do |u, v, w|
          gap = (u * x) + (v * y) + (w * z) - level
          h = gap / 2
          [u - (x * h), v - (y * h), w - (z * h), gap] if gap < margin
        end
        points.size > 3 && !top ? few(points, x, y, z) : points
      end

      def cut(poly, x, y, z, limit)
        out = []
        a = poly[-1]
        da = (a[0] * x) + (a[1] * y) + (a[2] * z) - limit
        poly.each do |b|
          db = (b[0] * x) + (b[1] * y) + (b[2] * z) - limit
          if (da <= 0) != (db <= 0)
            t = da / (da - db)
            out << [a[0] + ((b[0] - a[0]) * t), a[1] + ((b[1] - a[1]) * t), a[2] + ((b[2] - a[2]) * t)]
          end
          out << b if db <= 0
          a = b
          da = db
        end
        out
      end

      # A few points hold a body as well as many: the outermost of the lowest, and the very lowest. They are chosen along
      # fixed directions, so that a body at rest keeps the same ones. When few are low, the next ones that may come down are added.
      def few(points, x, y, z)
        points = points.sort_by { |p| p[3] }.uniq { |p| p.map { |c| c.round(3) } }
        low = points.take_while { |p| p[3] < points[0][3] + 0.02 }
        return points.first([low.size + 2, 5].min) if low.size < 5

        u = x.abs > 0.6 ? V3.new(-y, x, 0.0) : V3.new(0.0, -z, y)
        w = V3.new(x, y, z).cross(u)
        [u, w].flat_map { |d| low.minmax_by { |p| (p[0] * d.x) + (p[1] * d.y) + (p[2] * d.z) } }.push(low[0]).uniq(&:object_id)
      end

      def with_ball(a, b, margin, first)
        ra = a.hull.ball
        rb = b.hull.ball
        # The true corners are used here: the middle of a ball is never inside the other shape, unless it is far gone.
        near = nearest(a.pts.size == 3 ? a : Plain.new(a), b.pts.size == 3 ? b : Plain.new(b), first)
        unless near
          n, gap = deepest(a, b) || [[0.0, 0.0, 1.0], 0.0]
          gap -= ra + rb
          return gap if gap > margin

          return [n, [ball_point(ra.positive? ? a : b, n, gap, ra.positive? ? 1 : -1)], nil]
        end
        x, y, z, dist, s = near
        gap = dist - ra - rb
        return gap if gap > margin

        [[x, y, z], [ra.positive? ? ball_point(a, [x, y, z], gap, 1) : ball_point(b, [x, y, z], gap, -1)], s[0][0, 2]]
      end

      def ball_point(ball, n, gap, side)
        k = (ball.hull.ball + (gap / 2)) * side
        [ball.x + (n[0] * k), ball.y + (n[1] * k), ball.z + (n[2] * k), gap]
      end

      # A body with its true corners as its core.
      Plain = Struct.new(:body) do
        def core = body.pts
        def furthest(list, x, y, z) = body.furthest(list, x, y, z)
      end

      # A moving body against one piece of a standing surface. The edges between pieces that lie flat or form a
      # hollow never push: otherwise a body would trip over seams that nobody can see.
      def facet(body, piece, margin, first)
        x, y, z, d = piece.hull.faces[0]
        r = body.hull.ball
        low = -body.furthest(body.pts, -x, -y, -z)[1] - d - r
        return low if low > margin

        n = [x, y, z]
        over = (body.x * x) + (body.y * y) + (body.z * z) - d
        return [-over, 0.02].max if over.negative? && !reaches_over?(piece, body, n)

        near = r.positive? ? nearest(piece, Plain.new(body), first) : nearest(piece, body, first)
        if near
          u, v, w, dist, s = near
          gap = r.positive? ? dist - r : between(piece, body, u, v, w)
          return gap if gap > margin

          hint = s[0][0, 2]
          sharp = edge(piece.hull, s)
          if r.positive?
            return [n, [ball_point(body, n, low, -1)], hint] if sharp.nil?

            return sharp > 1 ? [[u, v, w], [ball_point(body, [u, v, w], gap, -1)], hint] : 1e-3
          end
          return [[u, v, w], [touch(piece, body, s, [u, v, w], gap)], hint] if sharp && sharp > 25 && gap > low + 0.002
        end
        return [n, [ball_point(body, n, low, -1)], hint] if r.positive?

        points = clip(piece, body, n, true, margin) + corners_over(piece, body, margin)
        points = points.reject { |p| p[3] < -0.05 } if near # deep behind, but not touching: a matter for the neighbours
        points.empty? ? 1e-3 : [n, few(points, x, y, z), hint]
      end

      # A long body can lie across a hill with its middle behind the far slope. Over that slope most of it is in front.
      def reaches_over?(piece, body, n)
        return false if body.hull.ball.positive? || piece.hull.bends.max > 60 || body.furthest(body.pts, *n)[1] < piece.hull.faces[0][3]

        low = clip(piece, body, n, true, Float::INFINITY).map { |p| p[3] }.min
        high = clip(piece, body, n, true, Float::INFINITY, top: true).map { |p| p[3] }.max
        low && high && high > -low
      end

      # Corners of a body straight in front of a piece.
      def corners_over(piece, body, margin)
        x, y, z, d, ids = piece.hull.faces[0]
        p = piece.pts
        body.pts.each_slice(3).filter_map do |u, v, w|
          gap = (u * x) + (v * y) + (w * z) - d
          next if gap >= margin

          k = ids[-1] * 3
          inside = ids.all? do |i|
            i *= 3
            ex = p[i] - p[k]
            ey = p[i + 1] - p[k + 1]
            ez = p[i + 2] - p[k + 2]
            side = ((u - p[k]) * ((ey * z) - (ez * y))) + ((v - p[k + 1]) * ((ez * x) - (ex * z))) + ((w - p[k + 2]) * ((ex * y) - (ey * x)))
            k = i
            side <= 0
          end
          h = gap / 2
          [u - (x * h), v - (y * h), w - (z * h), gap] if inside
        end
      end

      # How sharply the surface bends at the edge or corner closest to the body, or nil when that is inside the piece.
      def edge(hull, simplex)
        ids = simplex.map { |t| t[0] / 3 }.uniq
        n = hull.bends.size
        case ids.size
        when 1 then [hull.bends[ids[0] - 1], hull.bends[ids[0]]].max
        when 2
          i, j = ids.minmax
          if j == i + 1 then hull.bends[i]
          elsif i.zero? && j == n - 1 then hull.bends[j]
          end
        end
      end
    end

    # Two bodies that touch, with the pushes that keep them apart. points: [a's side x, y, z, b's side x, y, z (both in
    # the body), gap when it was measured, push]
    class Touch
      attr_accessor :a, :b, :n, :points, :rows, :slide, :spin, :roll, :first, :slack, :from_a, :from_b, :gap, :free, :slips

      def initialize(a, b)
        @a = a
        @b = b
        @points = []
        @slide = V3::O
        @spin = 0.0
        @roll = V3::O
        @slack = -1.0
        @from_a = @from_b = 0.0
        @gap = 0.0
      end
    end

    class World
      LONGEST = 0.12 # steps get shorter when something moves fast
      SHORTEST = 0.03
      PARTS = 4
      CALM = 0.04 # speed below which a body counts as still
      REST = 5 # calm steps before it sleeps
      BASE = 0.015 # contacts are looked for this far ahead
      GAP = 0.003 # room left between bodies, so that they do not end up inside each other
      SLOW = 0.3 # below this speed bodies that touch something lose speed a little faster, so that piles stop trembling
      LOSS = 3.0 # how fast
      CREEP = 0.002 # what slides on is never still, however slow
      SPOT = 0.03 # who gets no further than this
      LONG = 6.0 # in this time only trembles
      TREMBLE = 6 # and so does who comes less far than its path divided by this
      WAKE = 0.2 # a body this fast wakes what it touches
      SLACK = 0.015 # two bodies are measured again when they moved this far
      TRAVEL = 1.0 # how far a body may go in one step, in times its smallest radius
      AWAKE = 48 # bodies hang where they start until fewer than this are on the move
      HASTE = 0.3 # and until those below them are slower than this
      ENOUGH = 100.0 # everything that comes to rest does so within this time
      ROLLING = 0.25 # how much balls and drums resist rolling, against sliding: enough that they come to a stop on a floor
      DAMP = 10.0 # how much contacts dampen: 1 would just stop them from swinging
      NONE = Array.new(6, 0.0).freeze

      attr_reader :bodies, :statics, :time, :steps, :work
      attr_accessor :drop # how far waiting bodies fall before they touch something; nil: from where they are

      # down: direction of gravity. The ground is always level at height 0; a slope is a ground with gravity at an angle.
      def initialize(friction: 0.5, bounce: 0.0, down: [0.0, 0.0, -1.0])
        @friction = friction.to_f
        @bounce = bounce.to_f
        @down = down
        @bodies = []
        @statics = []
        @touching = {}
        @speed = Array.new(6, 0.0) # x, y, z and turning of every body; the first six stay zero for all that stands still
        @shift = Array.new(6, 0.0)
        @time = 0.0
        @steps = 0
        @work = 0
        @sleepy = true
        @waiting = []
        @cells = {}
        @wide = [] # too large for the cells
        @dt = LONGEST
      end

      # hang: true lets the body wait for its turn in `run`.
      def add(hull, at, quaternion = [1.0, 0.0, 0.0, 0.0], speed: nil, hang: false)
        b = Body.new(hull, @bodies.size + @statics.size, at, quaternion)
        b.slot = @speed.size
        @speed.push(*(speed || [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]))
        @shift.push(0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
        @bodies << b
        if hang
          b.asleep = true
          @waiting << b
          @waiting.sort_by! { |w| [w.low[2], w.id] }
        end
        b
      end

      # Something that stands still. Its corners are given where they are in the world.
      def add_static(hull)
        b = Body.new(hull, @bodies.size + @statics.size, [0.0, 0.0, 0.0], [1.0, 0.0, 0.0, 0.0], fixed: true)
        b.slot = 0
        @statics << b
        wide = (b.high[0] - b.low[0]) * (b.high[1] - b.low[1]) > 400
        wide ? @wide << b : cells(b.low, b.high) { |k| (@cells[k] ||= []) << b }
        b
      end

      def speed_of(body) = @speed[body.slot, 6]

      # Movement and height together. Never grows, apart from a trace when an overlap is undone.
      def energy = @bodies.sum { |b| movement(b) + height(b) }

      # The deepest overlap of all contacts, 0 when there is none.
      def overlap = @touching.each_value.flat_map { |t| t.points.map { |p| -gap_now(t, p) } }.push(0.0).max

      def still? = @waiting.empty? && @bodies.all? { |b| b.asleep || b.calm >= REST }

      # Runs until everything lies still, also when all are awake together. false when that takes more than `most` work,
      # counted in contacts so that the result does not depend on the speed of the computer, or for things that slide on and on.
      def run(most)
        begun = @time
        enough = @friction < 0.05 ? ENOUGH / 8 : ENOUGH # on ice nothing ever stops
        until @work > most || @time - begun > enough
          begun = @time if @waiting.any?
          release
          step
          yield self if block_given?
          next unless still? && proven?

          3.times { part }
          return true
        end
        false
      end

      def step
        rouse
        awake = @bodies.reject(&:asleep)
        fastest = awake.each { |b| b.pace = pace(b) }.map { |b| b.pace / b.hull.thin }.max || 0.0
        dt = (TRAVEL / [fastest, 1e-9].max).clamp(SHORTEST, LONGEST)
        @again = dt / @dt # pushes belong to the length of a step
        @dt = dt
        awake.each do |b|
          b.room = BASE + (b.pace * dt) + (dt * dt)
          b.load = b.slip = 0.0
        end
        active = meet(awake)
        @work += active.size + (awake.size / 4) + 5
        free = awake.to_h { |b| [b.id, true] }
        active.each do |t|
          prepare(t)
          free.delete(t.a.id)
          free.delete(t.b.id) if t.b
        end
        bound = awake.reject { |b| free.key?(b.id) }
        before = bound.sum { |b| movement(b) + height(b) }
        soften(dt / PARTS)
        PARTS.times do
          awake.each { |b| fall(b) }
          active.each { |t| push_on(t) }
          solve(active, true)
          awake.each { |b| drift(b, free.key?(b.id)) }
          solve(active, false)
        end
        rebound(active) if @bounce.positive?
        active.each { |t| keep(t) }
        awake.each { |b| move(b, free.key?(b.id)) }
        tame(bound, before)
        @steps += 1
        @time += dt
      end

      private

      # Lets the next bodies go, lowest first. With `drop` they are first let down to just above what lies below them, as soon
      # as that has become calm: this saves the time of a long fall, and the pile is not hit so hard.
      def release
        return if @waiting.empty?

        on = @bodies.count { |b| !b.asleep }
        there = @drop && (@bodies - @waiting + @statics)
        @waiting.dup.each do |b|
          break if on >= AWAKE

          if there
            below = there.select { |o| beside?(o, b) && o.low[2] < b.low[2] }
            next if below.any? { |o| !o.asleep && pace(o) > HASTE }

            down = b.low[2] - (below.map { |o| o.high[2] }.max || 0.0).clamp(0.0, nil) - @drop
            if down.positive?
              b.z -= down
              b.pose
            end
            there << b
          end
          wake(b)
          on += 1
        end
      end

      def beside?(a, b) = a.low[0] < b.high[0] && b.low[0] < a.high[0] && a.low[1] < b.high[1] && b.low[1] < a.high[1]

      # Sleeping bodies hold still by force. Only when nobody sleeps can be seen whether the pile really stands.
      # When it does not, those that lie still go back to sleep and the others move on.
      def proven?
        @bodies.each { |b| wake(b) }
        @sleepy = false
        calm = 0
        12.times do
          step
          fastest = @bodies.map { |b| trembles?(b) ? 0.0 : pace(b) }.max
          calm = fastest < CALM ? calm + 1 : 0
          return true if calm == 3
          break if fastest > WAKE
        end
        @bodies.each { |b| rest(b) if pace(b) < CALM || trembles?(b) }
        false
      ensure
        @sleepy = true
      end

      # Everything lies still, but where the load is heavy bodies are pressed into each other a little. Moves them apart by
      # that much and no more, with the same rows as the pushes: here a push changes places instead of speeds.
      def part
        @bodies.each do |b|
          wake(b)
          b.room = BASE
        end
        @speed.fill(0.0)
        @touching.each_value { |t| t.slack = -1.0 }
        active = meet(@bodies)
        active.each { |t| prepare(t) }
        rows = active.flat_map { |t| t.rows[0].map { |r| [r, *t.rows[7, 6]] } }
        rows.each { |r,| r[17] = 0.0 }
        30.times do
          rows.each do |r, ma, _, mb, _, sa, sb|
            want = [r[17] - (r[15] * (along(r, sa, sb) + r[16] + (GAP * 0.8))), 0.0].max
            next if want == r[17]

            apply(r, ma, mb, sa, sb, want - r[17])
            r[17] = want
          end
        end
        @shift, @speed = @speed, @shift
        @bodies.each { |b| move(b, true) }
        @speed.fill(0.0)
      end

      # For how long the body has stayed in one spot, even if it does not hold quite still.
      def same_spot(b)
        x, y, z, q = b.mark
        if x
          turn = 2 * Math.sqrt([1 - (b.q.zip(q).sum { |i, j| i * j }**2), 0.0].max)
          gone = Math.sqrt(((b.x - x)**2) + ((b.y - y)**2) + ((b.z - z)**2)) + (b.hull.reach * turn)
        end
        far = SPOT * [b.hull.reach, 1.0].max
        if x.nil? || gone > 4 * far || (gone > far && gone * TREMBLE > b.path)
          b.mark = [b.x, b.y, b.z, b.q]
          b.path = 0.0
          b.since = @time
        end
        @time - b.since
      end

      def trembles?(b) = same_spot(b) > LONG

      def rest(b)
        b.asleep = true
        b.pace = 0.0
        @speed.fill(0.0, b.slot, 6)
      end

      def cells(low, high)
        (low[0] / 2).floor.upto((high[0] / 2).floor) { |i| (low[1] / 2).floor.upto((high[1] / 2).floor) { |j| yield((i * 100_003) + j) } }
      end

      def movement(b)
        vx, vy, vz, wx, wy, wz = @speed[b.slot, 6]
        x, y, z = b.inward(wx, wy, wz)
        i, j, k, l, m, n = b.hull.inertia
        ((b.hull.mass * ((vx * vx) + (vy * vy) + (vz * vz))) + (i * x * x) + (l * y * y) + (n * z * z) + (2 * ((j * x * y) + (k * x * z) + (m * y * z)))) / 2
      end

      def height(b) = -b.hull.mass * ((b.x * @down[0]) + (b.y * @down[1]) + (b.z * @down[2]))

      # Awkward corners can give bodies more speed than they had. The excess is taken away from all that touch something.
      def tame(bodies, before)
        after = bodies.sum { |b| height(b) }
        moving = bodies.sum { |b| movement(b) }
        excess = after + moving - before
        return if excess < 1e-9 || moving.zero?

        k = Math.sqrt([1 - (excess / moving), 0.0].max)
        bodies.each { |b| b.slot.upto(b.slot + 5) { |i| @speed[i] *= k } }
      end

      # Speed of the fastest corner, or a little more.
      def pace(b)
        vx, vy, vz, wx, wy, wz = @speed[b.slot, 6]
        Math.sqrt((vx * vx) + (vy * vy) + (vz * vz)) + (Math.sqrt((wx * wx) + (wy * wy) + (wz * wz)) * b.hull.reach)
      end

      # Contacts give way like damped springs, after the soft constraints of Erin Catto.
      def soften(h)
        @h = h
        spring = 2 * Math::PI * 0.25 / h
        a1 = (2 * DAMP) + (h * spring)
        a2 = h * spring * a1
        @soft = 1 / (1 + a2)
        @hard = a2 * @soft
        @bias = spring / a1
      end

      def fall(b)
        s = b.slot
        @speed[s] += @down[0] * @h
        @speed[s + 1] += @down[1] * @h
        @speed[s + 2] += @down[2] * @h
      end

      # Moves on for a part of a step. A body that was suddenly hit goes no further than contacts were looked for,
      # and catches up in the next step: otherwise it could end up inside a neighbour nobody expected it to reach.
      def drift(b, free)
        s = b.slot
        d = @shift
        x, y, z, u, v, w = @speed[s, 6]
        if free # exactly along the curve of a free fall
          x -= @down[0] * @h / 2
          y -= @down[1] * @h / 2
          z -= @down[2] * @h / 2
        end
        way = (Math.sqrt((x * x) + (y * y) + (z * z)) + (Math.sqrt((u * u) + (v * v) + (w * w)) * b.hull.reach)) * @h
        b.room -= way
        h = b.room.negative? ? @h * [1 + (b.room / way), 0.0].max : @h
        b.room = 0.0 if b.room.negative?
        d[s] += x * h
        d[s + 1] += y * h
        d[s + 2] += z * h
        d[s + 3] += u * h
        d[s + 4] += v * h
        d[s + 5] += w * h
      end

      def wake(b)
        return unless b.asleep && !b.fixed

        b.asleep = false
        b.calm = 0
        @waiting.delete(b)
      end

      # What moves wakes the sleepers it touches.
      def rouse
        @touching.each_value do |t|
          b = t.b or next
          a = t.a
          next if a.asleep == b.asleep || t.points.empty? || t.gap > 0.02

          wake(a) if a.asleep && b.pace > WAKE
          wake(b) if b.asleep && a.pace > WAKE
        end
      end

      # Finds everything that touches something awake.
      def meet(awake)
        active = []
        seen = {}
        awake.each { |b| ground(b, active) }
        pairs(awake) do |a, b|
          key = (a.id * 1_000_003) + b.id
          next if seen[key]

          seen[key] = true
          t = @touching[key] ||= Touch.new(a, b)
          measure(t)
          active << t unless t.points.empty?
        end
        @touching.delete_if { |k, t| !seen[k] && k.positive? && !(t.a.asleep && t.b.asleep) } if (@steps % 16).zero?
        active
      end

      def pairs(awake)
        list = @bodies.map do |b|
          r = b.asleep ? BASE : b.room
          [b.low[0] - r, b.high[0] + r, b.low[1] - r, b.high[1] + r, b.low[2] - r, b.high[2] + r, b]
        end
        list.sort_by!(&:first)
        n = list.size
        list.each_with_index do |(_, x1, y0, y1, z0, z1, a), i|
          j = i + 1
          while j < n
            o = list[j]
            break if o[0] > x1

            j += 1
            next if o[2] > y1 || o[3] < y0 || o[4] > z1 || o[5] < z0

            b = o[6]
            next if a.asleep && b.asleep

            a.id < b.id ? yield(a, b) : yield(b, a)
          end
        end
        return if @statics.empty?

        awake.each do |b|
          r = b.room
          low = b.low.map { |v| v - r }
          high = b.high.map { |v| v + r }
          near = @wide.dup
          cells(low, high) { |k| near.concat(@cells[k]) if @cells.key?(k) }
          near.each do |s|
            next if s.low[0] > high[0] || s.high[0] < low[0] || s.low[1] > high[1] || s.high[1] < low[1] || s.low[2] > high[2] || s.high[2] < low[2]

            yield(s, b)
          end
        end
      end

      # The ground is level at 0. a is the ground (nil), so that the normal points up.
      def ground(b, active)
        margin = b.room
        return if b.low[2] > margin

        t = @touching[-1 - b.id] ||= Touch.new(b, nil)
        if (b.moved - t.from_a) > t.slack
          points = if b.hull.ball.positive? then [[b.x, b.y, b.low[2] / 2, b.low[2]]]
                   else
                     b.pts.each_slice(3).filter_map { |x, y, z| [x, y, z / 2, z] if z < margin }
                   end
          points = Meeting.few(points, 0.0, 0.0, 1.0) if points.size > 4
          renew(t, [0.0, 0.0, -1.0], points)
          t.slack = SLACK
          t.from_a = b.moved
        end
        active << t unless t.points.empty?
      end

      # Looks again where two bodies touch, unless both have hardly moved since the last time.
      def measure(t)
        a = t.a
        b = t.b
        ahead = (a.asleep ? BASE : a.room) + (b.asleep ? BASE : b.room)
        gone = (a.moved - t.from_a) + (b.moved - t.from_b)
        return if t.points.empty? ? t.slack - gone > ahead : gone <= t.slack

        found = Meeting.find(a, b, ahead, t.first)
        t.from_a = a.moved
        t.from_b = b.moved
        if found.is_a?(Numeric)
          t.points = []
          t.slack = found
          return
        end
        n, points, t.first = found
        renew(t, n, points)
        t.slack = points.empty? ? 0.0 : SLACK
      end

      # New contact points take over the pushes of the old ones close by.
      def renew(t, n, points)
        old = t.points
        x, y, z = n
        a = t.a
        b = t.b
        t.points = points.map do |px, py, pz, gap|
          la = a.inward(px - a.x, py - a.y, pz - a.z)
          lb = b ? b.inward(px - b.x, py - b.y, pz - b.z) : [px, py, pz]
          k = old.index { |o| ((o[0] - la[0])**2) + ((o[1] - la[1])**2) + ((o[2] - la[2])**2) < 0.01 }
          push = k ? old.delete_at(k)[7] : 0.0
          [*la, *lb, gap, push]
        end
        same = t.n && (t.n[0] * x) + (t.n[1] * y) + (t.n[2] * z) > 0.95
        t.n = n
        return if same

        t.slide = t.roll = V3::O
        t.spin = 0.0
        t.points.each { |p| p[7] = 0.0 } if t.n
      end

      # The gap at a point after the bodies moved on.
      def gap_now(t, p)
        ax, ay, az = ends(t.a, p, 0)
        bx, by, bz = t.b ? ends(t.b, p, 3) : p[3, 3]
        n = t.n
        p[6] + ((bx - ax) * n[0]) + ((by - ay) * n[1]) + ((bz - az) * n[2])
      end

      def ends(body, p, at)
        x, y, z = body.outward(p[at], p[at + 1], p[at + 2])
        [x + body.x, y + body.y, z + body.z]
      end

      # Turns the contact into rows for the solver. Each row: a direction for both bodies, how the bodies react to a
      # push along it, the push that would change the speed by 1, the gap, the push so far and the speed before.
      def prepare(t)
        a = t.a
        b = t.b
        x, y, z = t.n
        ma = a.asleep ? 0.0 : a.im
        ia = a.asleep ? NONE : a.ii
        mb = b.nil? || b.asleep ? 0.0 : b.im
        ib = b.nil? || b.asleep ? NONE : b.ii
        sa = a.asleep ? 0 : a.slot
        sb = b.nil? || b.asleep ? 0 : b.slot
        cx = cy = cz = 0.0
        least = Float::INFINITY
        rows = t.points.map do |p|
          ax, ay, az = a.outward(p[0], p[1], p[2])
          if b
            bx, by, bz = b.outward(p[3], p[4], p[5])
            gx = b.x + bx
            gy = b.y + by
            gz = b.z + bz
          else
            gx, gy, gz = p[3], p[4], p[5]
            bx = by = bz = 0.0
          end
          hx = a.x + ax
          hy = a.y + ay
          hz = a.z + az
          gap = p[6] + ((gx - hx) * x) + ((gy - hy) * y) + ((gz - hz) * z)
          least = gap if gap < least
          cx += (gx + hx) / 2
          cy += (gy + hy) / 2
          cz += (gz + hz) / 2
          row(x, y, z, ax, ay, az, bx, by, bz, ma, ia, mb, ib, gap - GAP, p[7] * @again, sa, sb)
        end
        t.gap = least
        k = rows.size.to_f
        cx /= k
        cy /= k
        cz /= k
        u = x.abs > 0.6 ? V3.new(-y, x, 0.0) : V3.new(0.0, -z, y)
        u = u.normalize
        w = V3.new((y * u.z) - (z * u.y), (z * u.x) - (x * u.z), (x * u.y) - (y * u.x))
        ax = cx - a.x
        ay = cy - a.y
        az = cz - a.z
        bx = b ? cx - b.x : 0.0
        by = b ? cy - b.y : 0.0
        bz = b ? cz - b.z : 0.0
        first = row(u.x, u.y, u.z, ax, ay, az, bx, by, bz, ma, ia, mb, ib, 0.0, t.slide.dot(u) * @again, sa, sb)
        second = row(w.x, w.y, w.z, ax, ay, az, bx, by, bz, ma, ia, mb, ib, 0.0, t.slide.dot(w) * @again, sa, sb)
        reach = 0.0
        twist = resist = 0.0
        if k > 1
          t.points.each do |p|
            hx, hy, hz = a.outward(p[0], p[1], p[2])
            reach += Math.sqrt(((hx - ax)**2) + ((hy - ay)**2) + ((hz - az)**2))
          end
          reach /= k
          twist = ((ia[0] + ib[0]) * x * x) + ((ia[3] + ib[3]) * y * y) + ((ia[5] + ib[5]) * z * z) +
                  (2 * (((ia[1] + ib[1]) * x * y) + ((ia[2] + ib[2]) * x * z) + ((ia[4] + ib[4]) * y * z)))
        end
        ball = [a.hull.rolls, b ? b.hull.rolls : 0.0].max
        resist = [ia[0] + ib[0], ia[3] + ib[3], ia[5] + ib[5]].max if ball.positive?
        t.rows = [rows, first, second, reach, twist.positive? ? 1 / twist : 0.0, ball, resist.positive? ? 1 / resist : 0.0, ma, ia, mb, ib, sa, sb]
        t.free = false
      end

      def row(x, y, z, ax, ay, az, bx, by, bz, ma, ia, mb, ib, gap, push, sa, sb)
        px = (ay * z) - (az * y)
        py = (az * x) - (ax * z)
        pz = (ax * y) - (ay * x)
        qx = (by * z) - (bz * y)
        qy = (bz * x) - (bx * z)
        qz = (bx * y) - (by * x)
        ux = (ia[0] * px) + (ia[1] * py) + (ia[2] * pz)
        uy = (ia[1] * px) + (ia[3] * py) + (ia[4] * pz)
        uz = (ia[2] * px) + (ia[4] * py) + (ia[5] * pz)
        wx = (ib[0] * qx) + (ib[1] * qy) + (ib[2] * qz)
        wy = (ib[1] * qx) + (ib[3] * qy) + (ib[4] * qz)
        wz = (ib[2] * qx) + (ib[4] * qy) + (ib[5] * qz)
        k = ma + mb + (ux * px) + (uy * py) + (uz * pz) + (wx * qx) + (wy * qy) + (wz * qz)
        v = @speed
        before = (x * (v[sb] - v[sa])) + (y * (v[sb + 1] - v[sa + 1])) + (z * (v[sb + 2] - v[sa + 2])) +
                 (qx * v[sb + 3]) + (qy * v[sb + 4]) + (qz * v[sb + 5]) - (px * v[sa + 3]) - (py * v[sa + 4]) - (pz * v[sa + 5])
        [x, y, z, px, py, pz, qx, qy, qz, ux, uy, uz, wx, wy, wz, k.positive? ? 1 / k : 0.0, gap, push, before, 0.0]
      end

      # Changes the speed of both bodies by a push along a row.
      def apply(r, ma, mb, sa, sb, push)
        v = @speed
        x, y, z, _, _, _, _, _, _, ux, uy, uz, wx, wy, wz = r
        k = push * ma
        v[sa] -= x * k
        v[sa + 1] -= y * k
        v[sa + 2] -= z * k
        v[sa + 3] -= ux * push
        v[sa + 4] -= uy * push
        v[sa + 5] -= uz * push
        k = push * mb
        v[sb] += x * k
        v[sb + 1] += y * k
        v[sb + 2] += z * k
        v[sb + 3] += wx * push
        v[sb + 4] += wy * push
        v[sb + 5] += wz * push
      end

      def turn(ia, ib, sa, sb, x, y, z)
        v = @speed
        v[sa + 3] -= (ia[0] * x) + (ia[1] * y) + (ia[2] * z)
        v[sa + 4] -= (ia[1] * x) + (ia[3] * y) + (ia[4] * z)
        v[sa + 5] -= (ia[2] * x) + (ia[4] * y) + (ia[5] * z)
        v[sb + 3] += (ib[0] * x) + (ib[1] * y) + (ib[2] * z)
        v[sb + 4] += (ib[1] * x) + (ib[3] * y) + (ib[4] * z)
        v[sb + 5] += (ib[2] * x) + (ib[4] * y) + (ib[5] * z)
      end

      # The pushes of the last round, once more.
      def push_on(t)
        rows, first, second, _, _, ball, _, ma, ia, mb, ib, sa, sb = t.rows
        rows.each { |r| apply(r, ma, mb, sa, sb, r[17]) unless r[17].zero? }
        apply(first, ma, mb, sa, sb, first[17])
        apply(second, ma, mb, sa, sb, second[17])
        n = t.n
        turn(ia, ib, sa, sb, n[0] * t.spin, n[1] * t.spin, n[2] * t.spin) unless t.spin.zero?
        turn(ia, ib, sa, sb, t.roll.x, t.roll.y, t.roll.z) if ball.positive?
      end

      # One round over all contacts. The first of each pair of rounds also closes gaps and undoes overlaps, the
      # second takes away the speed that gave.
      def solve(active, correct)
        v = @speed
        d = @shift
        mu = @friction
        active.each do |t|
          rows, first, second, reach, twist, ball, resist, ma, ia, mb, ib, sa, sb = t.rows
          load = 0.0
          rows.each { |r| load += r[17] } unless correct
          if !correct && (load.positive? || !t.free)
            t.free = load.zero? # without a load there is no grip, also none left from before
            grip = mu * load
            p1 = first[17] - (first[15] * along(first, sa, sb))
            p2 = second[17] - (second[15] * along(second, sa, sb))
            size = Math.sqrt((p1 * p1) + (p2 * p2))
            t.slips = size > grip
            if t.slips
              p1 *= grip / size
              p2 *= grip / size
            end
            apply(first, ma, mb, sa, sb, p1 - first[17])
            apply(second, ma, mb, sa, sb, p2 - second[17])
            first[17] = p1
            second[17] = p2
            x, y, z = t.n
            if rows.size > 1 || !t.spin.zero?
              most = grip * reach
              s = t.spin - (twist * (((v[sb + 3] - v[sa + 3]) * x) + ((v[sb + 4] - v[sa + 4]) * y) + ((v[sb + 5] - v[sa + 5]) * z)))
              s = s.clamp(-most, most)
              k = s - t.spin
              turn(ia, ib, sa, sb, x * k, y * k, z * k)
              t.spin = s
            end
            if ball.positive?
              most = ROLLING * grip * ball
              o = t.roll
              q = V3.new(o.x - (resist * (v[sb + 3] - v[sa + 3])), o.y - (resist * (v[sb + 4] - v[sa + 4])), o.z - (resist * (v[sb + 5] - v[sa + 5])))
              l = q.length
              if l > most
                t.slips = true
                q *= most / l
              end
              turn(ia, ib, sa, sb, q.x - o.x, q.y - o.y, q.z - o.z)
              t.roll = q
            end
          end
          rows.each do |r|
            next if r[17].zero? && !correct

            x, y, z, px, py, pz, qx, qy, qz, ux, uy, uz, wx, wy, wz, mass, gap, push = r
            gap += (x * (d[sb] - d[sa])) + (y * (d[sb + 1] - d[sa + 1])) + (z * (d[sb + 2] - d[sa + 2])) +
                   (qx * d[sb + 3]) + (qy * d[sb + 4]) + (qz * d[sb + 5]) - (px * d[sa + 3]) - (py * d[sa + 4]) - (pz * d[sa + 5])
            bias = 0.0
            hard = 1.0
            soft = 0.0
            if gap.positive? then bias = gap / @h
            elsif correct
              bias = gap * @bias
              bias = -1.0 if bias < -1.0
              hard = @hard
              soft = @soft
            end
            now = (x * (v[sb] - v[sa])) + (y * (v[sb + 1] - v[sa + 1])) + (z * (v[sb + 2] - v[sa + 2])) +
                  (qx * v[sb + 3]) + (qy * v[sb + 4]) + (qz * v[sb + 5]) - (px * v[sa + 3]) - (py * v[sa + 4]) - (pz * v[sa + 5])
            want = push - (mass * hard * (now + bias)) - (soft * push)
            want = 0.0 if want.negative?
            k = want - push
            next if k.zero?

            r[17] = want
            r[19] = want if want > r[19]
            m = k * ma
            v[sa] -= x * m
            v[sa + 1] -= y * m
            v[sa + 2] -= z * m
            v[sa + 3] -= ux * k
            v[sa + 4] -= uy * k
            v[sa + 5] -= uz * k
            m = k * mb
            v[sb] += x * m
            v[sb + 1] += y * m
            v[sb + 2] += z * m
            v[sb + 3] += wx * k
            v[sb + 4] += wy * k
            v[sb + 5] += wz * k
          end
        end
      end

      def along(r, sa, sb)
        v = @speed
        x, y, z, px, py, pz, qx, qy, qz = r
        (x * (v[sb] - v[sa])) + (y * (v[sb + 1] - v[sa + 1])) + (z * (v[sb + 2] - v[sa + 2])) +
          (qx * v[sb + 3]) + (qy * v[sb + 4]) + (qz * v[sb + 5]) - (px * v[sa + 3]) - (py * v[sa + 4]) - (pz * v[sa + 5])
      end

      # Gives back part of the speed of a hard knock.
      def rebound(active)
        active.each do |t|
          rows = t.rows[0]
          ma, _, mb, _, sa, sb = t.rows[7, 6]
          rows.each do |r|
            next if r[18] > -0.3 || r[19].zero?

            want = [r[17] - (r[15] * (along(r, sa, sb) + (@bounce * r[18]))), 0.0].max
            apply(r, ma, mb, sa, sb, want - r[17])
            r[17] = want
          end
        end
      end

      # Remembers the pushes for the next step, and what every body rests on.
      def keep(t)
        rows, first, second = t.rows
        load = 0.0
        rows.each_with_index { |r, i| load += t.points[i][7] = r[17] }
        [t.a, t.b].each do |b|
          next unless b

          b.load += load
          b.slip += load if t.slips
        end
        t.slide = V3.new((first[0] * first[17]) + (second[0] * second[17]), (first[1] * first[17]) + (second[1] * second[17]),
                         (first[2] * first[17]) + (second[2] * second[17]))
      end

      def momentum(b, x, y, z)
        a, c, d, e, f, g = b.ii
        # Solves inverse moments * momentum = turning speed.
        m = b.hull.invert([a, c, d, e, f, g])
        [(m[0] * x) + (m[1] * y) + (m[2] * z), (m[1] * x) + (m[3] * y) + (m[4] * z), (m[2] * x) + (m[4] * y) + (m[5] * z)]
      end

      def move(b, free)
        s = b.slot
        v = @speed
        dx, dy, dz, ax, ay, az = @shift[s, 6]
        @shift.fill(0.0, s, 6)
        b.x += dx
        b.y += dy
        b.z += dz
        angle = Math.sqrt((ax * ax) + (ay * ay) + (az * az))
        wx = v[s + 3]
        wy = v[s + 4]
        wz = v[s + 5]
        if angle > 1e-12
          h = Math.sin(angle / 2) / angle
          w0 = Math.cos(angle / 2)
          x0 = ax * h
          y0 = ay * h
          z0 = az * h
          w1, x1, y1, z1 = b.q
          q = [(w0 * w1) - (x0 * x1) - (y0 * y1) - (z0 * z1), (w0 * x1) + (x0 * w1) + (y0 * z1) - (z0 * y1),
               (w0 * y1) - (x0 * z1) + (y0 * w1) + (z0 * x1), (w0 * z1) + (x0 * y1) - (y0 * x1) + (z0 * w1)]
          l = Math.sqrt(q.sum { |c| c * c })
          b.q = q.map { |c| c / l }
          tumble(b, s, wx, wy, wz) { b.pose }
        else
          b.pose
        end
        way = Math.sqrt((dx * dx) + (dy * dy) + (dz * dz)) + (angle * b.hull.reach)
        b.moved += way
        b.path += way
        now = pace(b)
        spot = same_spot(b)
        slides = b.slip > b.load * 0.6 && now > CREEP
        if now < SLOW && !free
          k = 1 - (@dt * LOSS * (1 - (now / SLOW)))
          on = !slides || spot > LONG / 2
          s.upto(s + 2) { |i| v[i] *= k } if on # what slides down a slope keeps its speed
          (s + 3).upto(s + 5) { |i| v[i] *= k } if on || b.hull.rolls.zero?
        end
        return b.calm = 0 if (slides || now > CALM) && spot < LONG

        b.calm += 1
        return if b.calm < REST || !@sleepy

        rest(b)
      end

      # A long body turns faster when it comes to spin about its long axis, as a skater does. Never gains energy by it.
      def tumble(b, s, wx, wy, wz)
        l = momentum(b, wx, wy, wz)
        before = (l[0] * wx) + (l[1] * wy) + (l[2] * wz)
        yield
        a, c, d, e, f, g = b.ii
        x = (a * l[0]) + (c * l[1]) + (d * l[2])
        y = (c * l[0]) + (e * l[1]) + (f * l[2])
        z = (d * l[0]) + (f * l[1]) + (g * l[2])
        after = (l[0] * x) + (l[1] * y) + (l[2] * z)
        k = after > before && after.positive? ? Math.sqrt(before / after) : 1.0
        @speed[s + 3] = x * k
        @speed[s + 4] = y * k
        @speed[s + 5] = z * k
      end
    end

    # ---- from shapes in the model to bodies and back --------------------------------

    MOST = 300
    MOST_FACES = 30_000
    ROUND = 0.97 # how evenly far from the middle the sides of a ball are

    Result = Struct.new(:frames, :rest, :notes)

    # A shape to drop: its body, what to subtract from a point and how it was made smaller to get there.
    Kind = Struct.new(:hull, :centre, :size, :volume)

    module_function

    # shapes: meshes, one for each body or one that all share. starts: Frames that say where the ground plane of each shape goes.
    # hang: let them down to just above what lies below. Returns the Frames where they end up.
    def run(shapes, starts, container: [], ground: Frame.new, friction: 0.5, bounce: 0.0, hang: false)
      raise CricketError, "#{starts.size} shapes are too many to drop at once. Use at most #{MOST}" if starts.size > MOST

      notes = []
      kinds = shapes.to_h { |m| [m, wrap(m, notes)] }.compare_by_identity
      sizes = kinds.each_value.map(&:size)
      raise CricketError, 'The largest shape is more than 20 times the size of the smallest. Drop shapes of about one size' if sizes.max > sizes.min * 20

      unit = Math.cbrt(shapes.sum { |m| kinds[m].volume } / shapes.size)
      walls, low = facets(container, ground, unit)
      into = Xform.scale(V3::O, 1 / unit) * Xform.translate(V3.new(0, 0, -low)) * ground.to_xform.inverse
      down = into.vector(V3.new(0, 0, -1)).normalize
      world = World.new(friction: friction, bounce: bounce, down: down.to_a)
      walls.each { |w| world.add_static(w) }
      hulls = kinds.transform_values { |k| scaled(k, unit) }
      put = starts.each_with_index.map do |f, i|
        k = kinds[shapes[i % shapes.size]]
        g = into * f.to_xform * Xform.scale(V3::O, unit)
        [hulls[shapes[i % shapes.size]], g.point(k.centre / unit), quaternion(g), k.centre / unit]
      end
      solid = container.select(&:closed?).map { |m| m.transform(into) }
      lift(world, put, solid, notes)
      world.drop = 0.3 if hang && down.z < -0.999
      bodies = put.map { |h, at, q, _| world.add(h, at.to_a, q, hang: true) }
      rest = world.run([6000 + (1000 * bodies.size), 80_000].min)
      notes << 'Not everything has come to rest yet. Use more friction, less bounce, fewer shapes, or walls that hold them' unless rest
      back = into.inverse
      frames = bodies.zip(put).map do |b, (_, _, _, centre)|
        x = V3.new(*b.outward(1.0, 0.0, 0.0))
        y = V3.new(*b.outward(0.0, 1.0, 0.0))
        z = V3.new(*b.outward(0.0, 0.0, 1.0))
        o = V3.new(b.x, b.y, b.z) - (x * centre.x) - (y * centre.y) - (z * centre.z)
        Frame.new(back.point(o), back.vector(x), back.vector(y))
      end
      Result.new(frames, rest, notes)
    end

    # The convex body that stands in for a shape.
    def wrap(mesh, notes)
      points = mesh.verts
      hull = Solids.hull(points.size > MOST_CORNERS * 4 ? outermost(points) : points)
      ball = ball_in(hull, points)
      return ball if ball

      hull = Solids.hull(outermost(points, MOST_CORNERS)) if hull.verts.size > MOST_CORNERS
      volume = hull.volume
      if mesh.closed? && mesh.volume.abs < volume * 0.85
        notes << 'Hollow and bent shapes fall as if they were wrapped tightly, so nothing gets into their hollows'
      end
      lo, hi = hull.bounds
      Kind.new(hull, hull.centroid, lo.distance(hi), volume)
    end

    def ball_in(hull, points)
      return if hull.verts.size < 12

      c = hull.centroid
      r = points.map { |p| p.distance(c) }.max
      return unless hull.faces.each_index.all? { |i| (hull.verts[hull.faces[i][0]] - c).dot(hull.face_normal(i)) > r * ROUND } ||
                    (hull.verts.size > 60 && hull.verts.all? { |p| p.distance(c) > r * 0.999 } && Math.cbrt(hull.volume / r**3 * 0.75 / Math::PI) > ROUND)

      Kind.new(r, c, r * 2, 4 / 3.0 * Math::PI * (r**3))
    end

    # The points that lie furthest out in evenly spread directions.
    def outermost(points, count = MOST_CORNERS * 4)
      turn = Math::PI * (3 - Math.sqrt(5))
      Array.new(count) do |i|
        z = 1 - ((2 * i + 1) / count.to_f)
        r = Math.sqrt(1 - (z * z))
        x = r * Math.cos(turn * i)
        y = r * Math.sin(turn * i)
        points.max_by { |p| (p.x * x) + (p.y * y) + (p.z * z) }
      end.uniq
    end

    def scaled(kind, unit)
      return Hull.ball(kind.hull / unit, kind.centre / unit) if kind.hull.is_a?(Float)

      Hull.solid(kind.hull.transform(Xform.scale(V3::O, 1 / unit)), kind.centre / unit)
    end

    # The turning part of a transform as [w, x, y, z].
    def quaternion(xform)
      a = xform.x
      b = xform.y
      c = xform.z
      w = a.x + b.y + c.z
      q = if w.positive? then [w + 1, b.z - c.y, c.x - a.z, a.y - b.x]
          elsif a.x >= b.y && a.x >= c.z then [b.z - c.y, 1 + a.x - b.y - c.z, b.x + a.y, c.x + a.z]
          elsif b.y >= c.z then [c.x - a.z, b.x + a.y, 1 + b.y - a.x - c.z, c.y + b.z]
          else [a.y - b.x, c.x + a.z, c.y + b.z, 1 + c.z - a.x - b.y]
          end
      l = Math.sqrt(q.sum { |v| v * v })
      q.map { |v| v / l }
    end

    # Things that stand still, as flat pieces measured in units, and how far the lowest reaches below the ground.
    # An open sheet holds things up on both sides.
    def facets(meshes, ground, unit)
      return [[], 0.0] if meshes.empty?

      meshes = meshes.map { |m| m.transform(ground.to_xform.inverse).weld(unit * 1e-5).flatten_faces }
      count = meshes.sum { |m| m.faces.size }
      raise CricketError, "The container has #{count} faces. Use at most #{MOST_FACES}: Simplify mesh helps" if count > MOST_FACES

      low = [meshes.map { |m| m.bounds[0].z }.min, 0.0].min
      shift = Xform.scale(V3::O, 1 / unit) * Xform.translate(V3.new(0, 0, -low))
      pieces = meshes.flat_map do |m|
        m = m.outward
        own = pieces_of(m, shift, unit * 1e-3)
        m.closed? ? own : own + pieces_of(m.flip, shift, unit * 1e-3)
      end
      [pieces, low]
    end

    def pieces_of(mesh, shift, flat_enough)
      list = []
      Voronoi3::Pieces.of(mesh) do |f, i|
        next if mesh.face_area(i) < 1e-9

        flat = Poly.flat?(mesh.points_of(f), flat_enough)
        (flat ? [f] : mesh.face_triangles(f)).each { |t| list << t }
      end
      n = mesh.verts.size
      owner = {}
      list.each_with_index { |f, k| f.each_with_index { |a, i| owner[(a * n) + f[(i + 1) % f.size]] = k } }
      normals = list.map { |f| Poly.area_vector(mesh.points_of(f)).normalize }
      list.each_with_index.filter_map do |f, k|
        next if normals[k].zero?

        at = mesh.verts[f[0]]
        bends = f.each_with_index.map do |a, i|
          other = owner[(f[(i + 1) % f.size] * n) + a] or next 180.0
          far = list[other].map { |v| (mesh.verts[v] - at).dot(normals[k]) }.min_by { |d| -d.abs }
          angle = Math.acos(normals[k].dot(normals[other]).clamp(-1.0, 1.0)) * 180 / Math::PI
          far.negative? ? angle : -angle
        end
        Facet.new(f.map { |v| shift.point(mesh.verts[v]) }, bends)
      end
    end

    # Shapes that start inside each other, inside the container or below the ground are lifted until they are free.
    def lift(world, put, solid, notes)
      lifted = 0
      done = []
      put.each_index.sort_by { |i| [put[i][1].z, i] }.each do |i|
        hull, at, q, = put[i]
        b = Body.new(hull, 0, at.to_a, q)
        first = b.z
        60.times do
          up = clear(b, done, world.statics, solid) or break
          b.z += up
          b.pose
        end
        put[i][1] = V3.new(b.x, b.y, b.z)
        lifted += 1 if b.z - first > 0.05
        done << b
      end
      notes << "#{lifted} of the shapes started inside something and were lifted out" if lifted.positive?
    end

    # How far up a body has to go to get past the first thing it is stuck in, or nil.
    def clear(b, others, statics, solid)
      return -b.low[2] + 0.001 if b.low[2] < -0.02

      o = others.find { |c| boxes_meet?(b, c) && deep?(b, c) }
      return o.high[2] - b.low[2] + 0.01 if o

      s = statics.select { |c| boxes_meet?(b, c) && Meeting.nearest(c, Meeting::Plain.new(b), nil).then { |n| n.nil? || n[3] < b.hull.ball - 0.02 } }
      return s.map { |c| c.high[2] }.max - b.low[2] + 0.01 if s.any?

      at = V3.new(b.x, b.y, b.z)
      box = solid.find { |m| m.bounds.then { |lo, hi| at.x > lo.x && at.y > lo.y && at.z > lo.z && at.x < hi.x && at.y < hi.y && at.z < hi.z } && Voronoi3.inside?(m, at) }
      box && (box.bounds[1].z - b.low[2] + 0.01)
    end

    def boxes_meet?(a, b) = (0..2).all? { |k| a.low[k] < b.high[k] && b.low[k] < a.high[k] }

    def deep?(a, b)
      found = Meeting.find(a, b, 0.05, nil)
      found.is_a?(Array) && found[1].any? { |p| p[3] < -0.02 }
    end

    def solid(shape)
      raise CricketError, "Only solids can be dropped, not #{Coerce.describe(shape)}" unless [Mesh, Surface, Instance].any? { |c| shape.is_a?(c) }

      mesh = Coerce.convert(shape, :mesh)
      raise CricketError, 'A shape to drop is empty' if mesh.verts.empty?

      mesh
    end

    # Starting planes for `count` shapes poured over a round spot, in layers.
    def pour(meshes, count, container, start, ground, spread, seed, tumble)
      raise CricketError, "#{count} shapes are too many to drop at once. Use at most #{MOST}" if count > MOST

      boxes = meshes.map(&:bounds)
      middles = boxes.map { |lo, hi| lo.lerp(hi, 0.5) }
      reach = boxes.map { |lo, hi| lo.distance(hi) / 2 }.max
      raise CricketError, 'A shape to drop has no size' unless reach.positive?

      step = reach * 2.05
      lo, hi = container.empty? ? nil : Mesh.bounds_of(container.flat_map(&:verts))
      room = lo ? [hi.x - lo.x, hi.y - lo.y].min * 0.35 : step * 0.45 * Math.sqrt(count)
      spread = room if spread.zero?
      centre = start&.origin || (lo ? V3.new((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, hi.z) : ground.origin)
      rng = Rng.new(seed)
      n = [(spread / step).floor, 40].min
      cells = (-n..n).to_a.product((-n..n).to_a).select { |i, j| Math.hypot(i, j) * step <= spread }
      turn = 0
      aside = V3::O # every layer comes down a little beside the one before, or they would make towers
      Array.new(count) do |k|
        layer, at = k.divmod(cells.size)
        if at.zero?
          cells = rng.shuffle(cells)
          turn = rng.float * 90
          aside = V3::X.rotate(V3::Z, rng.float * 360) * ([spread, step / 2].min * Math.sqrt(rng.float))
        end
        x, y = cells[at]
        p = Frame.new(centre + aside + V3.new(0, 0, (layer + 0.55) * step)).spin(turn).point(x * step, y * step)
        f = (tumble ? Frame.from_normal(p, rng.direction) : Frame.new(p)).spin(rng.float * 360)
        f.at(f.point(*(middles[k % middles.size] * -1).to_a))
      end
    end
  end
end
