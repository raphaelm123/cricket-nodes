# frozen_string_literal: true

require_relative 'surface_map'

module Cricket
  # Things that move together, step by step, like birds or fish (after Craig Reynolds).
  class Flock
    NEAR = 12 # neighbours looked at; in a crowd the rest would not change much
    MOST = 300_000 # movers times steps
    BASE = 1 << 20

    Habits = Struct.new(:step, :turn, :sight, :space, :apart, :align, :together, :pull, :orbit, :follow, :wander, :swirl, :seed, keyword_init: true)

    # targets: points and curves. box: [lowest, highest corner] or nil. ground: a Ground or nil.
    def initialize(starts, headings, habits, targets: [], box: nil, ground: nil)
      @h = habits
      @points, @curves = targets.partition { |t| t.is_a?(V3) }
      @box = box
      @ground = ground
      @p = starts
      @d = headings
      if ground
        @on = starts.map { |p| ground.find(p) }
        @p = @on.map(&:last)
        @on = @on.map(&:first)
        @d = @d.each_with_index.map { |d, i| ground.lay(d, @on[i]) }
      elsif box
        @p = @p.map { |p| V3.new(p.x.clamp(box[0].x, box[1].x), p.y.clamp(box[0].y, box[1].y), p.z.clamp(box[0].z, box[1].z)) }
      end
      @x, @y, @z = %i[x y z].map { |k| @p.map(&k) }
      @u, @v, @w = %i[x y z].map { |k| @d.map(&k) }
      @trails = @p.map { |p| [p] }
      @traces = {}
      @noise = [0, 101, 211].map { |k| Noise.table(@h.seed + k) }
      @most = Math.cos(@h.turn * Math::PI / 180)
      @side = Math.sin(@h.turn * Math::PI / 180)
    end

    # Surfaces are cut finely enough to look smooth.
    def self.ground(shape)
      return Ground.new(Coerce.convert(shape, :mesh)) unless shape.is_a?(Surface)

      u, v = [shape.spans_u, shape.spans_v].map { |n| shape.smooth && n < 40 ? n * (40.0 / n).ceil : n }
      Ground.new(shape.resample(u, v).to_mesh)
    end

    attr_reader :trails

    def headings = @d

    def run(steps)
      steps.times do |s|
        wishes = Array.new(@p.size)
        in_cubes { |i, near| wishes[i] = steer(i, near, s) }
        @p.each_index { |i| advance(i, wishes[i]) }
      end
      self
    end

    private

    def cube(x, y, z) = ((((x * BASE) + y) * BASE) + z)

    # Gives every mover with all that are in the same cube or one beside it.
    def in_cubes
      size = @h.sight
      cubes = {}
      @x.each_index { |i| (cubes[cube((@x[i] / size).floor, (@y[i] / size).floor, (@z[i] / size).floor)] ||= []) << i }
      cubes.each_value do |list|
        i = list[0]
        x = (@x[i] / size).floor
        y = (@y[i] / size).floor
        z = (@z[i] / size).floor
        near = []
        27.times do |q|
          other = cubes[cube(x + (q % 3) - 1, y + (q / 3 % 3) - 1, z + (q / 9) - 1)]
          near.concat(other) if other
        end
        list.each { |k| yield k, near }
      end
    end

    # Where mover i wants to go: its own direction and every pull together.
    def steer(i, near, step)
      xs = @x
      ys = @y
      zs = @z
      px = xs[i]
      py = ys[i]
      pz = zs[i]
      sight = @h.sight
      far = sight * sight
      space = @h.space
      wx = wy = wz = 0.0 # away from those too close
      ax = ay = az = 0.0 # the way the others go
      cx = cy = cz = 0.0 # middle of the others
      n = 0
      count = near.size
      k = ((i * 31) + (step * 17)) % count # in a crowd, someone else is looked at every time
      count.times do
        j = near[k]
        k = k + 1 == count ? 0 : k + 1
        x = xs[j] - px
        y = ys[j] - py
        z = zs[j] - pz
        l2 = (x * x) + (y * y) + (z * z)
        next if l2 > far || j == i

        n += 1
        ax += @u[j]
        ay += @v[j]
        az += @w[j]
        cx += x
        cy += y
        cz += z
        if l2 < space * space && l2 > 1e-18
          l = Math.sqrt(l2)
          push = (space / l) - 1
          push = (push > 5 ? 5.0 : push) / l
          wx -= x * push
          wy -= y * push
          wz -= z * push
        end
        break if n == NEAR
      end
      x = @u[i]
      y = @v[i]
      z = @w[i]
      if n.positive?
        a = @h.apart
        b = @h.align * 0.3 / n
        c = @h.together * 0.3 / n / sight
        x += (wx * a) + (ax * b) + (cx * c)
        y += (wy * a) + (ay * b) + (cy * c)
        z += (wz * a) + (az * b) + (cz * c)
      end
      if @h.wander.positive?
        s = @h.swirl
        a = @h.wander * 0.6
        qx = (px / s) + 0.137
        qy = (py / s) + 0.731
        qz = (pz / s) + 0.419
        x += Noise.raw(qx, qy, qz, @noise[0]) * a
        y += Noise.raw(qx, qy, qz, @noise[1]) * a
        z += Noise.raw(qx, qy, qz, @noise[2]) * a
      end
      w = V3.new(x, y, z)
      p = @p[i]
      w += towards(p) unless @points.empty? && @curves.empty?
      w += traces(p, @d[i]) if @h.follow.positive?
      @box ? w + inwards(p) : w
    end

    # Pulled to the nearest point or curve, and round it.
    def towards(p)
      best = Float::INFINITY
      to = nil
      axis = V3::Z
      @points.each do |q|
        l = q.distance(p)
        next unless l < best

        best = l
        to = q
      end
      @curves.each do |c|
        t, q, l = c.closest(p)
        next unless l < best

        best = l
        to = q
        axis = c.tangent(t)
      end
      return V3::O if best < 1e-9

      way = (to - p) / best
      out = way * (@h.pull * 0.3 * best / (best + @h.space + 1e-9))
      @h.orbit.zero? ? out : out + (axis.cross(way) * (@h.orbit * 0.3))
    end

    # What others left behind a little further on: where they went, and which way.
    def traces(p, d)
      t = @traces[trace_key(p.x + (d.x * @h.sight * 0.6), p.y + (d.y * @h.sight * 0.6), p.z + (d.z * @h.sight * 0.6))] or return V3::O
      n, x, y, z, u, v, w = t
      to = V3.new((x / n) - p.x, (y / n) - p.y, (z / n) - p.z).normalize
      way = V3.new(u, v, w).normalize
      way = -way if way.dot(d).negative?
      (to + way) * (@h.follow * 0.2)
    end

    def trace_key(x, y, z)
      size = @h.sight * 0.5
      cube((x / size).floor, (y / size).floor, (z / size).floor)
    end

    # Turns back before it reaches a side of the box.
    def inwards(p)
      lo, hi = @box
      V3.new(turn_back(p.x, lo.x, hi.x), turn_back(p.y, lo.y, hi.y), turn_back(p.z, lo.z, hi.z))
    end

    def turn_back(v, lo, hi)
      room = [@h.sight, (hi - lo) * 0.25].min
      return 0.0 if room < 1e-9

      if v < lo + room then (lo + room - v) / room
      elsif v > hi - room then (hi - room - v) / room
      else 0.0
      end
    end

    def advance(i, wish)
      p = @p[i]
      d = @d[i]
      wish = @ground.lay(wish, @on[i]) if @ground
      d = turned(d, wish)
      if @ground
        @on[i], q, d = @ground.walk(@on[i], p, d, @h.step)
      else
        q = p + (d * @h.step)
        q, d = back_inside(q, d) if @box
      end
      @p[i] = q
      @d[i] = d
      @x[i] = q.x
      @y[i] = q.y
      @z[i] = q.z
      @u[i] = d.x
      @v[i] = d.y
      @w[i] = d.z
      @trails[i] << q
      return unless @h.follow.positive?

      t = @traces[trace_key(q.x, q.y, q.z)] ||= [0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
      s = (t[4] * d.x) + (t[5] * d.y) + (t[6] * d.z) < 0 ? -1 : 1
      t[0] += 1
      t[1] += q.x
      t[2] += q.y
      t[3] += q.z
      t[4] += d.x * s
      t[5] += d.y * s
      t[6] += d.z * s
    end

    # The direction after turning from d towards the wish, by no more than allowed in one step.
    def turned(d, wish)
      l = wish.length
      return d if l < 1e-9

      wish /= l
      c = d.dot(wish)
      return wish if c >= @most

      side = wish - (d * c)
      l = side.length
      side = l < 1e-6 ? d.perpendicular : side / l
      ((d * @most) + (side * @side)).normalize
    end

    def back_inside(q, d)
      lo, hi = @box
      x, u = bounce(q.x, d.x, lo.x, hi.x)
      y, v = bounce(q.y, d.y, lo.y, hi.y)
      z, w = bounce(q.z, d.z, lo.z, hi.z)
      d = V3.new(u, v, w)
      [V3.new(x, y, z), d.zero? ? V3::X : d.normalize]
    end

    def bounce(v, d, lo, hi)
      return [lo, d.abs] if v < lo
      return [hi, -d.abs] if v > hi

      [v, d]
    end

    # A mesh to walk on in straight lines, over the edges from triangle to triangle.
    class Ground
      def initialize(mesh)
        m = mesh.weld(1e-3)
        @verts = m.verts
        @tris = m.triangles.select { |i, j, k| (@verts[j] - @verts[i]).cross(@verts[k] - @verts[i]).length2 > 1e-12 }
        raise CricketError, 'There is no surface to move on: the shape has no faces' if @tris.empty?

        n = @verts.size
        owner = {}
        @tris.each_with_index { |t, f| 3.times { |k| owner[(t[k] * n) + t[(k + 1) % 3]] ||= f } }
        @normals = @tris.map { |t| Poly.area_vector(m.points_of(t)).normalize }
        # For each side: the way out across it, how far that lies from the origin, and the next triangle.
        @sides = @tris.each_with_index.map do |t, f|
          Array.new(3) do |k|
            a = t[k]
            b = t[(k + 1) % 3]
            along = (@verts[b] - @verts[a]).normalize
            out = along.cross(@normals[f])
            nxt = owner[(b * n) + a]
            [out, out.dot(@verts[a]), nxt == f ? nil : nxt, along]
          end
        end
        @tree = SurfaceMap::Tree.new(@verts, @tris)
      end

      # [triangle, closest place on it]
      def find(p)
        i, s, t = @tree.nearest(p)
        a, b, c = @tris[i].map { |k| @verts[k] }
        [i, a + ((b - a) * s) + ((c - a) * t)]
      end

      # Any place, spread evenly by area.
      def any(rng)
        unless @sums
          sum = 0.0
          @sums = @tris.map { |t| sum += Poly.area_vector(t.map { |k| @verts[k] }).length }
        end
        at = rng.float * @sums.last
        a, b, c = @tris[@sums.bsearch_index { |s| s > at } || -1].map { |k| @verts[k] }
        s = Math.sqrt(rng.float)
        a.lerp(b.lerp(c, rng.float), s)
      end

      # A direction laid flat on a triangle.
      def lay(d, f)
        n = @normals[f]
        l = d - (n * d.dot(n))
        l.length2 < 1e-18 ? @sides[f][0][3] : l.normalize
      end

      # Goes on for a length, bending over edges and turning back at an open edge: [triangle, place, direction].
      def walk(f, p, d, length)
        200.times do
          best = length
          through = nil
          @sides[f].each do |side|
            speed = d.dot(side[0])
            next if speed < 1e-9

            l = (side[1] - p.dot(side[0])) / speed
            l = 0.0 if l.negative?
            next unless l < best

            best = l
            through = side
          end
          p += d * best
          break unless through

          length -= best
          out, _, nxt, along = through
          across = d.dot(out)
          if nxt
            # The part along the edge stays; the part across it goes on in the next triangle.
            d = ((along * d.dot(along)) + (@normals[nxt].cross(along) * -across)).normalize
            f = nxt
          else d -= out * (2 * across)
          end
        end
        [f, p, d]
      end
    end
  end
end
