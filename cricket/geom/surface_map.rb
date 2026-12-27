# frozen_string_literal: true

require_relative 'surface'
require_relative 'mesh'

module Cricket
  # Fitting flat things onto curved surfaces, and dropping things onto them.
  module SurfaceMap
    # Point on a surface, the way out of it, and the directions of growing u and v (per whole surface).
    Probe = Struct.new(:point, :normal, :du, :dv) do
      def frame = FrameTools.frame(point, normal, du)
      def lift(height) = height.zero? ? point : point + (normal * height)
    end

    # Reads many places of one surface quickly: what places with the same u or v share is worked out once.
    class Sampler
      attr_reader :surface, :size

      def initialize(surface)
        @surface = surface
        @rows = surface.rows
        @columns = surface.columns
        @spans_u = surface.spans_u.to_f
        @spans_v = surface.spans_v.to_f
        @us = {}
        @lines = {}
        @poles = {}
        a, b = Mesh.bounds_of(@rows.flatten(1))
        @size = a.distance(b)
        raise CricketError, 'The surface has no size' unless @size.finite? && @size > 1e-6
      end

      # Past an open edge the surface carries on straight.
      def probe(u, v)
        cu = @surface.closed_u ? u : u.clamp(0.0, 1.0)
        cv = @surface.closed_v ? v : v.clamp(0.0, 1.0)
        x, y, z, ax, ay, az, bx, by, bz = numbers(cu, cv)
        du = V3.new(ax * @spans_u, ay * @spans_u, az * @spans_u)
        dv = V3.new(bx * @spans_v, by * @spans_v, bz * @spans_v)
        nx = (ay * bz) - (az * by)
        ny = (az * bx) - (ax * bz)
        nz = (ax * by) - (ay * bx)
        l = (nx * nx) + (ny * ny) + (nz * nz)
        s = (ax * ax) + (ay * ay) + (az * az) + (bx * bx) + (by * by) + (bz * bz)
        p = V3.new(x, y, z)
        if l <= 1e-14 * s * s
          n = pole(cu, cv, p, du.length2 < dv.length2)
        else
          l = Math.sqrt(l)
          n = V3.new(nx / l, ny / l, nz / l)
        end
        p = p + (du * (u - cu)) + (dv * (v - cv)) unless u == cu && v == cv
        Probe.new(p, n, du, dv)
      end

      def pole?(u, v)
        r = probe(u, v)
        r.du.length < @size * 1e-7 || r.dv.length < @size * 1e-7
      end

      # Into how many pieces each of nu x nv cells must be cut so that straight pieces stay within
      # `tol` (a share of the cell) of the surface: [along u, along v]. 1 where it is straight.
      def pieces(nu, nv, tol, most)
        cu = spread(nu)
        cv = spread(nv)
        us = cu.flat_map { |i| (0..4).map { |k| (i + (k / 4.0)) / nu } }
        vs = cv.flat_map { |j| (0..4).map { |k| (j + (k / 4.0)) / nv } }
        grid = @surface.grid(us, vs)
        bow_u = bow_v = twist = 0.0
        cv.each_index do |j|
          cu.each_index do |i|
            c = Array.new(5) { |b| grid[(j * 5) + b][i * 5, 5] }
            5.times do |k|
              bow_u = [bow_u, bow(c[k])].max
              bow_v = [bow_v, bow(c.map { |r| r[k] })].max
            end
            d = [c[0][0].distance(c[4][4]), c[0][4].distance(c[4][0])].max
            twist = [twist, (c[0][0] - c[0][4] - c[4][0] + c[4][4]).length / (4 * d)].max if d > @size * 1e-7
          end
        end
        [bow_u, bow_v].map { |b| Math.sqrt([b, twist].max / tol).ceil.clamp(1, most) }
      end

      private

      def spread(n) = n <= 24 ? (0...n).to_a : Array.new(24) { |k| (k * (n - 1) / 23.0).round }

      # How far five points stand off the straight line between the outer two, as a share of its length.
      def bow(pts)
        a = pts[0]
        d = pts[4] - a
        l = d.length
        off = pts[1, 3].map { |p| l < 1e-9 ? p.distance(a) : (p - a).cross(d).length / l }.max
        off < @size * 1e-9 ? 0.0 : off / [l, off / 2.5].max
      end

      def numbers(u, v)
        @us.clear if @us.size > 50_000
        @lines.clear if @lines.size > 400
        su, tu = (@us[u] ||= [@surface.send(:stencil, u, @columns, @surface.closed_u), @surface.send(:slope, u, @columns, @surface.closed_u)])
        line = (@lines[v] ||= [@surface.send(:stencil, v, @rows.size, @surface.closed_v), @surface.send(:slope, v, @rows.size, @surface.closed_v), Array.new(@columns)])
        cols = line[2]
        x = y = z = bx = by = bz = 0.0
        su.each do |i, w|
          c = cols[i] || column(line, i)
          x += c[0] * w
          y += c[1] * w
          z += c[2] * w
          bx += c[3] * w
          by += c[4] * w
          bz += c[5] * w
        end
        ax = ay = az = 0.0
        tu.each do |i, w|
          c = cols[i] || column(line, i)
          ax += c[0] * w
          ay += c[1] * w
          az += c[2] * w
        end
        [x, y, z, ax, ay, az, bx, by, bz]
      end

      def column(line, i)
        x = y = z = bx = by = bz = 0.0
        line[0].each do |j, w|
          p = @rows[j][i]
          x += p.x * w
          y += p.y * w
          z += p.z * w
        end
        line[1].each do |j, w|
          p = @rows[j][i]
          bx += p.x * w
          by += p.y * w
          bz += p.z * w
        end
        line[2][i] = [x, y, z, bx, by, bz]
      end

      # Where a whole edge shrinks to one point (the top of a dome) every direction shares the middle normal.
      def pole(u, v, point, along_u)
        key = [along_u, along_u ? v : u]
        n = @poles[key]
        return n if n

        at = ->(t) { along_u ? [t, v] : [u, t] }
        nudged = ->(t) { along_u ? @surface.normal(t, v + ((0.5 - v) * 2e-3)) : @surface.normal(u + ((0.5 - u) * 2e-3), t) }
        whole = [0.1, 0.35, 0.6, 0.85].all? { |t| @surface.at(*at.(t)).distance(point) < @size * 1e-6 }
        return @surface.normal(u + ((0.5 - u) * 2e-3), v + ((0.5 - v) * 2e-3)) unless whole

        sum = (0...16).map { |k| nudged.((k + 0.5) / 16) }.reduce(:+)
        @poles[key] = sum.length < 1 ? nudged.(along_u ? u : v) : sum.normalize
      end
    end

    # Cuts the faces of a shape along lines of equal x and y, so that they can bend. Neighbouring faces
    # are cut in the same places, so a closed shape stays closed.
    module Slicer
      NEAR = 1e-7 # of the distance between lines: a corner this close to a line counts as on it

      module_function

      # verts: [[x, y, z]]. nx, ny: lines per unit. range_x, range_y: which lines count (nil = all).
      # Returns [verts, faces, holes]; whole faces that no line crosses are kept as they are.
      def cut(verts, faces, holes, nx, ny, range_x: nil, range_y: nil, most: 400_000)
        verts = verts.dup
        ways = [[0, nx, range_x], [1, ny, range_y]]
        whole = []
        plain = [] # [corners, number of the face it came from]
        rim = {}   # sides of the faces that came in, and (as negative numbers) new points on them, which must stay
        rough = {} # faces that had to be split into triangles first
        faces.each_with_index do |f, i|
          h = holes[i]
          next whole << [f, h] if ways.none? { |axis, n, r| lines(verts, f, axis, n, r).size.positive? }

          [f, *h].each { |l| l.each_with_index { |b, k| rim[side(l[k - 1], b)] = true } }
          next plain << [f, i] if !h && convex?(f, verts)

          rough[i] = true
          triangles(f, h, verts).each { |t| plain << [t, i] }
        end
        first = verts.size
        shared = {}
        ways.each { |axis, n, r| plain = cut_axis(verts, plain, axis, n, r, most, rim, shared) }
        whole.concat(rough.empty? ? plain.map { |f,| [f, nil] } : tidy(verts, plain, rough, ways, rim, first))
        number = {} # points that are still in use, in order of appearance
        renew = ->(l) { l.map { |i| number[i] ||= number.size } }
        new_holes = {}
        out = whole.each_with_index.map do |(f, h), k|
          new_holes[k] = h.map(&renew) if h
          renew.(f)
        end
        [number.keys.map { |i| verts[i] }, out, new_holes]
      end

      def side(a, b) = a < b ? (a << 32) + b : (b << 32) + a

      def lines(verts, f, axis, n, range)
        lo, hi = f.map { |i| verts[i][axis] }.minmax
        a = ((lo * n) + NEAR).floor + 1
        b = ((hi * n) - NEAR).ceil - 1
        if range
          a = [a, range.begin].max
          b = [b, range.end].min
        end
        (a..b)
      end

      def cut_axis(verts, faces, axis, n, range, most, rim, shared)
        # Every line across a face makes one more piece, so this is known before the work begins.
        raise CricketError, 'This makes too many pieces. Use a lower detail or a simpler shape' if faces.sum { |f,| lines(verts, f, axis, n, range).size } > most

        out = []
        faces.each do |f, from|
          rest = f
          lines(verts, f, axis, n, range).each do |k|
            low, rest = split(verts, rest, axis, k / n.to_f, NEAR / n, shared, rim)
            out << [low, from] if low
            raise CricketError, 'This makes too many pieces. Use a lower detail or a simpler shape' if out.size > most
          end
          out << [rest, from]
        end
        out
      end

      # Cuts a convex face in two: [part below the line or nil, the rest]. Every side ends up in one part only.
      def split(verts, f, axis, at, near, shared, rim)
        way = f.map { |i| d = verts[i][axis] - at; d.abs <= near ? 0 : (d.positive? ? 1 : -1) }
        n = f.size
        start = (0...n).find { |k| way[k] == -1 && way[k - 1] != -1 }
        return [nil, f] unless start && way.include?(1)

        stop = start
        stop += 1 while way[(stop + 1) % n] == -1
        one = meet(verts, f[start], f[start - 1], way[start - 1], axis, at, shared, rim)
        two = meet(verts, f[stop % n], f[(stop + 1) % n], way[(stop + 1) % n], axis, at, shared, rim)
        low = [one, *(start..stop).map { |k| f[k % n] }, two]
        high = (stop + 1...start + n).map { |k| f[k % n] }
        high.unshift(two) unless high[0] == two
        high.push(one) unless high[-1] == one
        high.size > 2 ? [low, high] : [nil, f]
      end

      # Where the side from corner i (below the line) to corner j meets the line: j itself, or a new point.
      def meet(verts, i, j, way, axis, at, shared, rim)
        return j if way.zero?

        key = side(i, j)
        shared[key] ||= begin
          a, b = [i, j].minmax
          p = verts[a]
          q = verts[b]
          t = (at - p[axis]) / (q[axis] - p[axis])
          r = Array.new(3) { |c| p[c] + ((q[c] - p[c]) * t) }
          r[axis] = at
          verts << r
          m = verts.size - 1
          rim[side(a, m)] = rim[side(b, m)] = rim[-m] = true if rim[key]
          m
        end
      end

      # Puts the triangles of a face together again within every square, so that no slivers are left.
      # Slivers bend badly. Returns [[corners, holes or nil], ...].
      def tidy(verts, pieces, rough, ways, rim, first)
        kept, loose = pieces.partition { |_, i| !rough[i] }
        out = kept.map { |f,| [f, nil] }
        loose.group_by(&:last).each_value do |list|
          normal = list.map { |f,| Poly.area_vector(points(f, verts)) }.reduce(:+)
          squares = list.map(&:first).group_by do |f|
            ways.map do |axis, n, range|
              k = (f.sum { |i| verts[i][axis] } * n / f.size + 1e-6).floor
              range ? k.clamp(range.begin - 1, range.end) : k
            end
          end
          done = squares.values.map { |fs| together(verts, fs, normal) }
          drop = needless(verts, done, rim, first)
          done.each do |faces|
            faces.each do |f, hs|
              f = f.reject { |i| drop[i] }
              hs = hs&.map { |h| h.reject { |i| drop[i] } }
              out << [f, hs] if f.size > 2
            end
          end
        end
        out
      end

      # The outline (and holes) round some faces that lie side by side in one plane, or the faces themselves.
      def together(verts, faces, normal)
        plain = faces.map { |f| [f, nil] }
        return plain if faces.size == 1

        edges = {}
        faces.each { |f| f.each_with_index { |b, k| edges.delete([b, f[k - 1]]) || edges[[f[k - 1], b]] = true } }
        follow = {}
        edges.each_key do |a, b|
          return plain if follow.key?(a) # two outlines touch in a point

          follow[a] = b
        end
        loops = []
        until follow.empty?
          l = [follow.first[0]]
          while (nxt = follow.delete(l[-1])) && nxt != l[0]
            l << nxt
          end
          return plain if nxt.nil? || l.size < 3

          loops << l
        end
        outer, inner = loops.partition { |l| Poly.area_vector(points(l, verts)).dot(normal).positive? }
        return plain if outer.empty? || (outer.size > 1 && inner.any?)

        inner.empty? ? outer.map { |l| [l, nil] } : [[outer[0], inner]]
      end

      # New points that only the cut-up triangles needed: in the middle of a straight side wherever they are used.
      def needless(verts, done, rim, first)
        drop = {}
        done.each do |faces|
          faces.each do |f, hs|
            [f, *hs].each do |l|
              l.each_with_index do |i, k|
                next if i < first || rim[-i] || drop[i] == false

                a, p, b = [l[k - 1], i, l[(k + 1) % l.size]].map { |j| V3.new(*verts[j]) }
                along = b - a
                drop[i] = (p - a).cross(along).length <= 1e-9 * along.length && (p - a).dot(along).between?(0, along.length2)
              end
            end
          end
        end
        drop
      end

      def points(f, verts) = f.map { |i| V3.new(*verts[i]) }

      def convex?(f, verts)
        return true if f.size == 3

        pts = points(f, verts)
        n = Poly.area_vector(pts)
        s = n.length2 * 1e-9
        pts.each_index.all? { |i| (pts[i] - pts[i - 1]).cross(pts[(i + 1) % pts.size] - pts[i]).dot(n) > -s }
      end

      def triangles(f, holes, verts)
        return [f] if f.size == 3 && !holes

        idx = holes ? f + holes.flatten : f
        plane = Poly.frame(points(f, verts))
        flat = Poly.to_2d(points(idx, verts), plane)
        n = 0
        parts = [f, *holes].map { |l| flat[n, l.size].tap { n += l.size } }
        compact(Triangulate.polygon(parts[0], parts[1..]), flat).map { |t| t.map { |i| idx[i] } }
      end

      # The same triangles made compact again after bending: a surface may stretch or lean the squares.
      def settle(tris, points)
        return tris if tris.size < 2

        idx = tris.flatten.uniq
        out = tris.map { |t| Poly.area_vector(t.map { |i| points[i] }) }.reduce(:+)
        return tris if out.length2 < 1e-12

        xy = idx.zip(Poly.to_2d(idx.map { |i| points[i] }, Frame.from_normal(points[idx[0]], out))).to_h
        # Folded over in this view: leave it alone.
        return tris if tris.any? { |a, b, c| Triangulate.cross(xy, a, b, c) <= 0 }

        compact(tris.map(&:dup), xy)
      end

      # Swaps sides between triangles until they are as round as they can be: thin ones bend badly.
      def compact(tris, xy)
        return tris if tris.size < 2 || tris.size > 3000

        face = {}
        tris.each_with_index { |t, k| 3.times { |e| face[[t[e], t[(e + 1) % 3]]] = k } }
        todo = face.keys
        left = tris.size * 20
        while (a, b = todo.pop) && (left -= 1).positive?
          k = face[[a, b]]
          m = face[[b, a]]
          next unless k && m && k != m

          c = tris[k].find { |i| i != a && i != b }
          d = tris[m].find { |i| i != a && i != b }
          next if face.key?([c, d]) || face.key?([d, c])
          next unless Triangulate.in_circle?(*xy[b], *xy[a], *xy[c], *xy[d]) # it wants them clockwise

          size = Triangulate.cross(xy, a, b, c) + Triangulate.cross(xy, b, a, d)
          next if [Triangulate.cross(xy, a, d, c), Triangulate.cross(xy, d, b, c)].min <= size * 1e-6

          tris[k] = [a, d, c]
          tris[m] = [d, b, c]
          face.delete([a, b])
          face.delete([b, a])
          [k, m].each { |q| 3.times { |e| face[[tris[q][e], tris[q][(e + 1) % 3]]] = q } }
          todo.push([a, d], [d, b], [b, c], [c, a])
        end
        tris
      end
    end

    # A shape ready to be bent into cells: positions within the cell, and faces.
    class Shape
      attr_reader :spots, :spot_of, :zs, :faces, :holes, :soften, :color, :cut

      # verts in cell units: x and y from 0 to 1.
      def initialize(verts, faces, holes, soften, color, nx, ny)
        n = faces.size
        verts, @faces, @holes = Slicer.cut(verts, faces, holes, nx, ny)
        @cut = @faces.size > n
        @soften = @cut ? [soften, 20].max : soften
        @color = color
        @zs = verts.map { |v| v[2] }
        known = {}
        @spot_of = verts.map { |x, y,| known[[y, x]] ||= known.size }
        @spots = known.keys # [y, x]
        @verts = verts
        @triangles = {}
        @flipped = {}
      end

      def loops(i) = @holes[i] ? [@faces[i], *@holes[i]] : [@faces[i]]
      def triangles(i) = @triangles[i] ||= Slicer.triangles(@faces[i], @holes[i], @verts)

      # Faces for these points: [[loop, holes or nil, triangles or nil], ...]. Triangles are given where the face is bent.
      def fit(points, inside_out)
        @faces.each_index.map do |i|
          ls = loops(i)
          bent = (ls.size > 1 || ls[0].size > 4) && !Poly.flat?(ls.flat_map { |l| l.map { |k| points[k] } })
          t = bent ? Slicer.settle(triangles(i), points) : nil
          if inside_out
            ls = ls.map(&:reverse)
            t = t&.map(&:reverse)
          end
          [ls[0], ls.size > 1 ? ls[1..] : nil, t]
        end
      end
    end

    module_function

    FAR = 1e12 # mm

    def finite!(points)
      return points if points.all? { |p| p.x.abs < FAR && p.y.abs < FAR && p.z.abs < FAR } # never true for NaN

      raise CricketError, 'The numbers are too large to use. Check the sizes'
    end

    # ---- modules in cells ------------------------------------------------------------

    TURNS = {
      'none' => ->(_i, _j) { :same },
      'mirror to match' => ->(i, j) { %i[same mirror_x mirror_y turn_180][(i % 2) + (2 * (j % 2))] },
      'mirror x' => ->(i, j) { (i + j).odd? ? :mirror_x : :same },
      'mirror y' => ->(i, j) { (i + j).odd? ? :mirror_y : :same },
      'turn 90' => ->(i, j) { (i + j).odd? ? :turn_90 : :same },
      'turn 180' => ->(i, j) { (i + j).odd? ? :turn_180 : :same }
    }.freeze

    TURN = {
      same: ->(x, y) { [x, y] }, mirror_x: ->(x, y) { [1.0 - x, y] }, mirror_y: ->(x, y) { [x, 1.0 - y] },
      turn_90: ->(x, y) { [1.0 - y, x] }, turn_180: ->(x, y) { [1.0 - x, 1.0 - y] }
    }.freeze

    MOST_FACES = 400_000

    # The module's own box becomes 0..1 in x and y; heights count from the lowest point of all modules.
    def units(meshes)
      z0, z1 = meshes.flat_map(&:verts).map(&:z).minmax
      tall = z1 - z0
      tall = 0.0 if tall < 1e-9
      list = meshes.map do |m|
        a, b = m.bounds
        w = b.x - a.x
        d = b.y - a.y
        raise CricketError, 'The module needs a width along x and a depth along y. Draw it lying on the ground, as seen from above' if w < 1e-6 || d < 1e-6

        snap = ->(t) { t < 1e-9 ? 0.0 : (t > 1 - 1e-9 ? 1.0 : t) }
        [m, m.verts.map { |p| [snap.((p.x - a.x) / w), snap.((p.y - a.y) / d), tall.zero? ? 0.0 : (p.z - z0) / tall] }]
      end
      [list, tall]
    end

    # heights: nil (as drawn), one number, one per cell, or one per corner of the cells.
    # Returns [mesh or nil for every cell, joined mesh or nil].
    def morph(surface, meshes, nu, nv, heights: nil, turn: 'none', detail: 0, index: [], join: false)
      meshes = meshes.reject { |m| m.faces.empty? }
      raise CricketError, 'The module is empty' if meshes.empty?

      sampler = Sampler.new(surface)
      cells = nu * nv
      list, tall = units(meshes)
      raise too_many(cells, meshes) if meshes.map { |m| m.faces.size }.min * cells > MOST_FACES

      auto = detail.zero?
      du, dv = auto ? sampler.pieces(nu, nv, 0.01, 16) : [detail, detail]
      ready = {}
      prepare = lambda do |k, way|
        ready[[k, way]] ||= begin
          m, vs = list[k]
          flip = %i[mirror_x mirror_y].include?(way)
          faces = flip ? m.faces.map(&:reverse) : m.faces
          holes = flip ? m.holes.transform_values { |ls| ls.map(&:reverse) } : m.holes
          made = Shape.new(vs.map { |x, y, z| [*TURN[way].(x, y), z] }, faces, holes, m.soften, m.color, du, dv)
          while auto && made.faces.size * cells > MOST_FACES && (du > 1 || dv > 1) # fewer pieces rather than none at all
            du = [du - 1, 1].max
            dv = [dv - 1, 1].max
            made = Shape.new(vs.map { |x, y, z| [*TURN[way].(x, y), z] }, faces, holes, m.soften, m.color, du, dv)
          end
          raise too_many(cells, [made]) if made.faces.size * cells > MOST_FACES

          made
        end
      end
      way = TURNS.fetch(turn)
      # All kinds are cut before the first cell is made, so that they all end with the same number of pieces.
      pairs = Array.new(cells) { |c| [index.empty? ? ((c % nu) + (c / nu)) % list.size : index[c] % list.size, way.(c % nu, c / nu)] }
      loop do
        before = [du, dv]
        pairs.uniq.each { |k, w| prepare.(k, w) }
        break if [du, dv] == before

        ready.clear
      end

      height = height_at(heights, tall, nu, nv, surface)
      around = (surface.closed_u && nu == 1) || (surface.closed_v && nv == 1)
      cramped = [0.0, 0.25, 0.5, 0.75, 1.0].any? { |t| sampler.pole?(t, 0.0) || sampler.pole?(t, 1.0) || sampler.pole?(0.0, t) || sampler.pole?(1.0, t) }
      raw = pairs.each_with_index.map do |pair, c|
        i = c % nu
        j = c / nu
        shape = ready[pair]
        probes = shape.spots.map { |y, x| sampler.probe((i + x) / nu, (j + y) / nv) }
        hs = shape.spots.map { |y, x| height.(c, i, j, x, y) }
        pts = shape.spot_of.each_with_index.map { |s, k| probes[s].lift(hs[s] * shape.zs[k]) }
        finite!(pts)
        [pts, shape.fit(pts, hs.sum.negative?), shape, tall.positive? && hs.any? { |h| h.abs < 1e-3 }]
      end
      out = raw.map do |pts, faces, shape, flat|
        m = around || cramped || flat || probe_small?(pts) ? merge([[pts, faces, shape]]) : assemble(pts, faces, shape.soften, shape.color)
        m unless m.faces.empty?
      end
      [out, join ? merge(raw) : nil]
    end

    def too_many(cells, shapes)
      CricketError.new("#{cells} modules with #{shapes.map { |m| m.faces.size }.max} faces each are too many (at most #{MOST_FACES} faces). " \
                       'Use fewer cells, a simpler module or a lower detail')
    end

    # Cells so small that their points could fall together.
    def probe_small?(pts)
      a, b = Mesh.bounds_of(pts)
      a.distance(b) < 1
    end

    def height_at(heights, tall, nu, nv, surface)
      return ->(*) { tall } if heights.nil?
      return ->(*) { heights[0] } if heights.size == 1
      return ->(c, *) { heights[c] } if heights.size == nu * nv

      wide = surface.closed_u ? nu : nu + 1
      high = surface.closed_v ? nv : nv + 1
      unless heights.size == wide * high
        raise CricketError, "Height has #{heights.size} values. Use one, #{nu * nv} (one for each cell) or #{wide * high} (one for each corner)"
      end

      lambda do |_c, i, j, x, y|
        a = (j % high) * wide
        b = ((j + 1) % high) * wide
        k = (i + 1) % wide
        (((heights[a + i] * (1 - x)) + (heights[a + k] * x)) * (1 - y)) + (((heights[b + i] * (1 - x)) + (heights[b + k] * x)) * y)
      end
    end

    def assemble(pts, faces, soften, color)
      out = []
      holes = {}
      faces.each do |loop_, hs, tris|
        next out.concat(tris) if tris

        holes[out.size] = hs if hs
        out << loop_
      end
      Mesh.new(pts, out, holes: holes, soften: soften, color: color)
    end

    # Gives back which points fall together instead of a mesh.
    class Welder < Mesh
      def remap(verts, map) = [verts, map]
      def weld(tol = 1e-3) = (r = super).is_a?(Array) ? r : [@verts, (0...@verts.size).to_a]
    end

    # One mesh from many: shared points become one, and walls between touching neighbours disappear.
    def merge(raw)
      verts, map = Welder.new(raw.flat_map(&:first), []).weld
      o = 0
      seen = {}
      raw.each do |pts, faces, _|
        faces.each do |loop_, hs, tris|
          l = Mesh.tidy_loop(loop_.map { |i| map[i + o] })
          next if l.size < 3

          hs = hs&.map { |h| Mesh.tidy_loop(h.map { |i| map[i + o] }) }&.select { |h| h.size > 2 }
          tris = tris&.map { |t| t.map { |i| map[i + o] } }&.select { |t| t.uniq.size == 3 }
          key = [l, *hs].flatten.sort
          (seen[key] ||= []) << [l, hs && !hs.empty? ? hs : nil, tris]
        end
        o += pts.size
      end
      faces = seen.each_value.flat_map do |same|
        same.size == 1 ? same : without_pairs(same)
      end
      colors = raw.map { |r| r[2].color }.uniq
      assemble(verts, faces, raw.map { |r| r[2].soften }.max || 0, colors.size == 1 ? colors[0] : nil).compact
    end

    # Of faces on the very same points, each two that look opposite ways cancel out.
    def without_pairs(same)
      a = same[0][0][0]
      nxt = same.map { |l,| l[(l.index(a) + 1) % l.size] }
      one, other = same.each_with_index.partition { |_, i| nxt[i] == nxt[0] }.map { |part| part.map(&:first) }
      n = [one.size, other.size].min
      one.drop(n) + other.drop(n)
    end

    # ---- drawings laid on a surface ------------------------------------------------------

    MOST_POINTS = 400_000

    # Lays flat drawings on a surface. Every result is one leaf of the tree that came in.
    class Wrap
      # corner: [x, y] of the drawing area, width and depth its size. Copy (a, b) of repeat (ru, rv).
      def initialize(surface, corner, width, depth, repeat)
        @surface = surface
        @sampler = Sampler.new(surface)
        @x, @y = corner
        @w = width
        @d = depth
        @ru, @rv = repeat
        @made = 0
        @tol = @sampler.size * 2e-4
        @planes = []
      end

      attr_reader :planes

      def lay(geometry, copy)
        case geometry
        when V3
          count(1)
          u, v = place(geometry, copy)
          r = @sampler.probe(u, v)
          at = SurfaceMap.finite!([r.lift(geometry.z)])[0]
          @planes << FrameTools.frame(at, r.normal, r.du)
          at
        when Curve then curve(geometry, copy)
        when Mesh then mesh(geometry, copy)
        when Surface
          nu, nv = lines.zip([geometry.spans_u, geometry.spans_v]).map { |a, b| [[a, b].max, 200].min }
          fine = nu > geometry.spans_u || nv > geometry.spans_v ? geometry.resample(nu, nv) : geometry
          count(fine.rows.size * fine.columns)
          Surface.new(fine.rows.map { |r| SurfaceMap.finite!(r.map { |p| at(p, copy) }) }, closed_u: fine.closed_u, closed_v: fine.closed_v,
                                                                                         smooth: fine.smooth || @surface.smooth)
        when Instance
          out = FrameTools.bake(geometry).map { |g| lay(g, copy) }
          out.size == 1 ? out[0] : out
        else raise CricketError, "Cannot lay #{Coerce.describe(geometry)} on a surface"
        end
      end

      private

      def count(n)
        @made += n
        raise CricketError, "This makes more than #{MOST_POINTS} points. Use fewer repeats or a simpler drawing" if @made > MOST_POINTS
      end

      def place(p, copy)
        u = (copy[0] + ((p.x - @x) / @w)) / @ru
        v = (copy[1] + ((p.y - @y) / @d)) / @rv
        raise CricketError, 'The drawing is more than 50 times larger than the drawing area. Set a larger width and depth' if u.abs > 50 || v.abs > 50

        [u, v]
      end

      def at(p, copy) = @sampler.probe(*place(p, copy)).lift(p.z)

      # Lines across the surface needed to follow its bends: [in u, in v].
      def lines
        @lines ||= begin
          n = [@surface.spans_u, @surface.spans_v].map { |k| [k, 24].min }
          whole = @sampler.pieces(1, 1, 1e-6, 2)
          each = @sampler.pieces(*n, 0.006, 8)
          flat = whole == [1, 1] && @sampler.pieces(*n, 1e-6, 2) == [1, 1]
          flat ? [1, 1] : n.zip(each).map { |a, b| [a * b, 160].min }
        end
      end

      def curve(c, copy)
        pts = c.points
        raise CricketError, 'The curve has no points' if pts.empty?

        ends = c.closed ? pts + [pts[0]] : pts
        out = [at(pts[0], copy)]
        ends.each_cons(2) do |a, b|
          out.concat(segment(a, b, copy))
          count(out.size) if out.size > MOST_POINTS
        end
        count(out.size)
        SurfaceMap.finite!(out)
        kept = Curve.distinct(out, false, 1e-4)
        kept = [kept[0], kept[0]] if kept.size < 2 && out.size > 1
        # A line once round a closed surface comes back to where it began.
        closed = kept.size > 3 && kept[0].distance(kept[-1]) < @sampler.size * 1e-7
        kept.pop if closed
        Curve.new(kept, closed: closed || c.closed, smooth: c.smooth || (pts.size == 2 && @surface.smooth))
      end

      # Points after a, up to b: evenly spaced, as many as the bend asks for.
      def segment(a, b, copy)
        u0, v0 = place(a, copy)
        u1, v1 = place(b, copy)
        n = [(u1 - u0).abs * @surface.spans_u, (v1 - v0).abs * @surface.spans_v].max.ceil.clamp(1, 4000)
        whole = true
        loop do
          pts = (0..(2 * n)).map { |k| at(a.lerp(b, k / (2.0 * n)), copy) }
          off = (0...n).map { |k| pts[(2 * k) + 1].distance(pts[2 * k].lerp(pts[(2 * k) + 2], 0.5)) }.max
          if whole # not bent at all: the two ends will do
            d = pts[-1] - pts[0]
            l = d.length
            return [pts[-1]] if l > 1e-9 && pts.all? { |p| (p - pts[0]).cross(d).length / l < @tol * 0.01 }

            whole = false
          end
          return (1..n).map { |k| pts[2 * k] } if off < @tol || n >= 4000

          n *= 2
        end
      end

      def mesh(m, copy)
        nu, nv = lines
        verts = m.verts.map { |p| [*place(p, copy), p.z] }
        verts, faces, holes = Slicer.cut(verts, m.faces, m.holes, nu, nv, range_x: @surface.closed_u ? nil : (0..nu),
                                                                          range_y: @surface.closed_v ? nil : (0..nv), most: MOST_POINTS)
        count(verts.size)
        pts = SurfaceMap.finite!(verts.map { |u, v, z| @sampler.probe(u, v).lift(z) })
        cut = faces.size > m.faces.size
        out = faces.each_with_index.map do |f, i|
          ls = holes[i] ? [f, *holes[i]] : [f]
          bent = (ls.size > 1 || f.size > 4) && !Poly.flat?(ls.flat_map { |l| l.map { |k| pts[k] } })
          [f, holes[i], bent ? Slicer.settle(Slicer.triangles(f, holes[i], verts), pts) : nil]
        end
        look = Struct.new(:soften, :color).new(cut ? [m.soften, 20].max : m.soften, m.color)
        SurfaceMap.merge([[pts, out, look]])
      end
    end

    # ---- part of a surface --------------------------------------------------------------------

    def patch(surface, u0, u1, v0, v1)
      ups = [[surface.closed_u, surface.spans_u, u0, u1, 'u'], [surface.closed_v, surface.spans_v, v0, v1, 'v']].map do |closed, spans, a, b, name|
        stretch(closed, spans, a.to_f, b.to_f, surface.smooth, name)
      end
      return surface if ups.all?(&:nil?)

      us, vs = ups.zip([[surface.closed_u, surface.spans_u], [surface.closed_v, surface.spans_v]]).map do |s, (closed, spans)|
        s ? s[0] : (0..(closed ? spans - 1 : spans)).map { |k| k / spans.to_f }
      end
      if us.size * vs.size > MOST_POINTS
        raise CricketError, 'The surface has too many points to cut out a part. Use Divide surface for a coarser one first'
      end

      Surface.from_rows(surface.grid(us, vs), closed_u: ups[0] ? ups[0][1] : surface.closed_u, closed_v: ups[1] ? ups[1][1] : surface.closed_v,
                                              smooth: surface.smooth)
    end

    # Positions from a to b, and whether they still go all the way round: nil keeps the whole direction as it is.
    def stretch(closed, spans, a, b, smooth, name)
      if closed
        raise CricketError, "The two #{name} values are the same. The part needs some width" if (a - b).abs < 1e-6

        width = b - a
        width %= 1.0 if width.negative? # on through the seam
        a %= 1.0
        if width > 1 - 1e-6
          return nil if a < 1e-9

          return [Array.new(spans * (smooth ? 4 : 1)) { |k| a + (k / (spans * (smooth ? 4.0 : 1.0))) }, true]
        end
      else
        a, b = [a, b].minmax.map { |t| t.clamp(0.0, 1.0) }
        width = b - a
        raise CricketError, "The part between the two #{name} values is empty. Use two different values from 0 to 1" if width < 1e-6
        return nil if width > 1 - 1e-9
      end
      n = (width * spans) - 1e-9
      return [Array.new((n * 4).ceil.clamp(4, 8000) + 1) { |k| a + (width * k / (n * 4).ceil.clamp(4, 8000)) }, false] if smooth

      # Straight facets keep their own corners.
      inner = (((a * spans) + 1e-6).floor + 1..((a + width) * spans - 1e-6).ceil - 1).map { |k| k / spans.to_f }
      [[a, *inner, a + width], false]
    end

    # ---- triangles to land on --------------------------------------------------------------------

    # What a point found: where, the normal there, the direction for the x of a plane (or nil), and [u, v] or nil.
    Hit = Struct.new(:point, :normal, :along, :uv) do
      def frame(z = normal) = along ? FrameTools.frame(point, z, along) : Frame.from_normal(point, z)
    end

    # The triangles of a mesh, or of a fine net over a surface. A place found on the net is then moved
    # onto the true surface.
    class Target
      attr_reader :size, :sampler

      def initialize(geometry)
        geometry.is_a?(Surface) ? net(geometry) : take(Coerce.convert(geometry, :mesh))
        raise CricketError, 'There is no surface here: the shape has no faces' if @tris.empty?

        a, b = Mesh.bounds_of(@verts)
        @size = a.distance(b)
        raise CricketError, 'The shape has no size' unless @size.finite? && @size > 1e-6
      end

      def areas
        @areas ||= @tris.map do |i, j, k|
          a = @verts[i]
          (@verts[j] - a).cross(@verts[k] - a).length / 2
        end
      end

      # Usual length of a side.
      def grain = @grain ||= Math.sqrt(2.0 * areas.sum / @tris.size)

      # The place s, t along the two sides of triangle i.
      def spot(i, s, t)
        if @uvs
          u, v = uv_at(i, s, t)
          r = @sampler.probe(u, v)
          return Hit.new(r.point, r.normal, r.du, [u, v])
        end
        a, b, c = @tris[i].map { |k| @verts[k] }
        Hit.new(a + ((b - a) * s) + ((c - a) * t), (b - a).cross(c - a).normalize, nil, nil)
      end

      # First place met from p along the unit vector d, or nil. both: the nearest one either way.
      def along(p, d, both)
        shadow(d)
        x = p.dot(@ax)
        y = p.dot(@ay)
        w = p.dot(d)
        return nil unless x.between?(@x0 - @edge, @x1 + @edge) && y.between?(@y0 - @edge, @y1 + @edge)

        list = @boxes[(box(x, @x0, @nx) * @ny) + box(y, @y0, @ny)] or return nil
        best = nil
        found = nil
        list.each do |i|
          ax, ay, aw, bx, by, bw, cx, cy, cw, det = @flat[i]
          px = x - ax
          py = y - ay
          s = ((px * cy) - (py * cx)) / det
          next if s < -1e-7 || s > 1 + 1e-7

          t = ((bx * py) - (by * px)) / det
          next if t < -1e-7 || s + t > 1 + 1e-7

          far = aw + (bw * s) + (cw * t) - w
          next if !both && far < -@edge

          far = far.abs
          next if best && far >= best

          best = far
          found = [i, s, t]
        end
        return nil unless found

        hit = spot(*found)
        i, s, t = found
        a, b, c = @tris[i].map { |k| @verts[k] }
        flat = p + (d * ((a + ((b - a) * s) + ((c - a) * t) - p).dot(d)))
        @uvs ? onto_ray(hit, p, d, flat, i) : Hit.new(flat, hit.normal, nil, nil)
      end

      # The closest place to p.
      def nearest(p)
        @tree ||= Tree.new(@verts, @tris)
        i, s, t = @tree.nearest(p)
        hit = spot(i, s, t)
        @uvs ? closer(hit, p) : hit
      end

      private

      def take(mesh)
        @verts = mesh.verts
        tris = mesh.triangles
        @tris = tris.select { |i, j, k| (@verts[j] - @verts[i]).cross(@verts[k] - @verts[i]).length2 > 1e-16 }
      end

      def net(surface)
        @sampler = Sampler.new(surface)
        @surface = surface
        nu = surface.spans_u
        nv = surface.spans_v
        ku, kv = surface.smooth ? @sampler.pieces(nu, nv, 0.01, 8) : [1, 1]
        # Smooth surfaces get at least a net of 24, so the start is always close.
        ku = [ku, (24.0 / nu).ceil].max if surface.smooth
        kv = [kv, (24.0 / nv).ceil].max if surface.smooth
        while nu * nv * ku * kv > 40_000 && ku + kv > 2
          ku > kv ? ku -= 1 : (kv > 1 ? kv -= 1 : ku -= 1)
        end
        nu *= ku
        nv *= kv
        us = (0..nu).map { |i| i / nu.to_f }
        vs = (0..nv).map { |j| j / nv.to_f }
        @verts = surface.grid(us, vs).flatten(1)
        @uvs = vs.flat_map { |v| us.map { |u| [u, v] } }
        @tris = []
        w = nu + 1
        nv.times do |j|
          nu.times do |i|
            a = (j * w) + i
            [[a, a + 1, a + w + 1], [a, a + w + 1, a + w]].each do |t|
              @tris << t if (@verts[t[1]] - @verts[t[0]]).cross(@verts[t[2]] - @verts[t[0]]).length2 > 1e-16
            end
          end
        end
      end

      def uv_at(i, s, t)
        a, b, c = @tris[i].map { |k| @uvs[k] }
        [a[0] + ((b[0] - a[0]) * s) + ((c[0] - a[0]) * t), a[1] + ((b[1] - a[1]) * s) + ((c[1] - a[1]) * t)]
      end

      def inside(u, v)
        [@surface.closed_u ? u : u.clamp(0.0, 1.0), @surface.closed_v ? v : v.clamp(0.0, 1.0)]
      end

      # From the net onto the surface itself, staying on the line through p along d (Newton's method).
      def onto_ray(hit, p, d, flat, i)
        u, v = hit.uv
        r = nil
        8.times do
          r = @sampler.probe(u, v)
          off = r.point - p
          off -= d * off.dot(d)
          if off.length < @size * 1e-10
            break
          end

          a = r.dv.cross(d)
          det = r.du.dot(a)
          break if det.abs < 1e-12 * r.du.length * r.dv.length

          u, v = inside(u - (off.dot(a) / det), v - (off.dot(d.cross(r.du)) / det))
        end
        off = r.point - p
        reach = @tris[i].each_cons(2).map { |j, k| @verts[j].distance(@verts[k]) }.max
        good = (off - (d * off.dot(d))).length < @size * 1e-8 && r.point.distance(flat) < reach
        good ? Hit.new(r.point, r.normal, r.du, [u, v]) : Hit.new(flat, hit.normal, hit.along, hit.uv)
      end

      # From the net to the closest place of the surface itself. Every step must come closer.
      def closer(hit, p)
        u, v = hit.uv
        r = @sampler.probe(u, v)
        far = r.point.distance(p)
        30.times do
          off = p - r.point
          a = r.du.length2
          b = r.du.dot(r.dv)
          c = r.dv.length2
          det = (a * c) - (b * b)
          break if det <= 1e-14 * a * c || det.zero?

          e = off.dot(r.du)
          f = off.dot(r.dv)
          du = ((e * c) - (f * b)) / det
          dv = ((f * a) - (e * b)) / det
          # At an open edge, slide along it.
          if !@surface.closed_u && ((u <= 0 && du.negative?) || (u >= 1 && du.positive?))
            du = 0.0
            dv = f / c
          elsif !@surface.closed_v && ((v <= 0 && dv.negative?) || (v >= 1 && dv.positive?))
            dv = 0.0
            du = e / a
          end
          break if (r.du * du).length2 + (r.dv * dv).length2 < (@size * 1e-7)**2

          # The straight step first; where that leads nowhere, along u or v alone.
          better = shorter(p, far, u, v, du, dv) || shorter(p, far, u, v, e / a, 0.0) || shorter(p, far, u, v, 0.0, f / c)
          break unless better

          moved = better[1].point.distance(r.point)
          (u, v), r, far = better
          break if moved < @size * 1e-9
        end
        Hit.new(r.point, r.normal, r.du, [u, v])
      end

      # The best of ever smaller steps, if it comes closer to p: [[u, v], probe, distance], or nil. A full
      # step may jump just as far past the closest place, so it is not enough that it comes closer.
      def shorter(p, far, u, v, du, dv)
        k = 1.0
        best = nil
        12.times do
          q = inside(u + (du * k), v + (dv * k))
          n = @sampler.probe(*q)
          l = n.point.distance(p)
          if l < (best ? best[2] : far - (@size * 1e-13)) then best = [q, n, l]
          elsif best then break
          end
          k /= 2
        end
        best
      end

      # The triangles seen along d, sorted into the squares of a flat grid.
      def shadow(d)
        return if @seen == d

        @seen = d
        f = Frame.from_normal(V3::O, d)
        @ax = f.x
        @ay = f.y
        xs = @verts.map { |p| p.dot(@ax) }
        ys = @verts.map { |p| p.dot(@ay) }
        ws = @verts.map { |p| p.dot(d) }
        @x0, @x1 = xs.minmax
        @y0, @y1 = ys.minmax
        @edge = @size * 1e-9
        small = @size * @size * 1e-18
        @flat = @tris.map do |i, j, k|
          bx = xs[j] - xs[i]
          by = ys[j] - ys[i]
          cx = xs[k] - xs[i]
          cy = ys[k] - ys[i]
          det = (bx * cy) - (by * cx)
          det.abs < small ? nil : [xs[i], ys[i], ws[i], bx, by, ws[j] - ws[i], cx, cy, ws[k] - ws[i], det]
        end
        n = Math.sqrt(@tris.size).ceil.clamp(1, 400)
        w = [@x1 - @x0, @y1 - @y0].max
        begin
          @nx = [(n * (@x1 - @x0) / [w, 1e-12].max).ceil, 1].max
          @ny = [(n * (@y1 - @y0) / [w, 1e-12].max).ceil, 1].max
          filled = 0
          @boxes = {}
          @flat.each_with_index do |t, i|
            next unless t

            ax, bx = [t[0], t[0] + t[3], t[0] + t[6]].minmax
            ay, by = [t[1], t[1] + t[4], t[1] + t[7]].minmax
            i0 = box(ax - @edge, @x0, @nx)
            i1 = box(bx + @edge, @x0, @nx)
            j0 = box(ay - @edge, @y0, @ny)
            j1 = box(by + @edge, @y0, @ny)
            filled += (i1 - i0 + 1) * (j1 - j0 + 1)
            break if filled > 3_000_000 && n > 1

            i0.upto(i1) { |a| j0.upto(j1) { |b| (@boxes[(a * @ny) + b] ||= []) << i } }
          end
          again = filled > 3_000_000 && n > 1
          n = (n / 3.0).ceil if again
        end while again
      end

      def box(x, x0, n)
        w = x0 == @x0 && n == @nx ? @x1 - @x0 : @y1 - @y0
        w <= 0 ? 0 : ((x - x0) / w * n).floor.clamp(0, n - 1)
      end
    end

    # Boxes within boxes round the triangles, for finding the closest one.
    class Tree
      LEAF = 6

      def initialize(verts, tris)
        @tris = tris.map { |i, j, k| [verts[i], verts[j], verts[k]] }
        lo, hi = Mesh.bounds_of(verts)
        scale = 1023.0 / [hi.x - lo.x, hi.y - lo.y, hi.z - lo.z, 1e-9].max
        codes = @tris.map do |a, b, c|
          mix(((a.x + b.x + c.x) / 3 - lo.x) * scale, 0) | mix(((a.y + b.y + c.y) / 3 - lo.y) * scale, 1) | mix(((a.z + b.z + c.z) / 3 - lo.z) * scale, 2)
        end
        @order = (0...@tris.size).sort_by { |i| codes[i] }
        @root = build(0, @order.size)
      end

      # [triangle, s, t]: the place s, t along its two sides.
      def nearest(p)
        x = p.x
        y = p.y
        z = p.z
        best = Float::INFINITY
        found = nil
        stack = [[gap(@root, x, y, z), @root]]
        while (far, node = stack.pop)
          next if far >= best

          if node[6].is_a?(Integer)
            node[6].upto(node[7] - 1) do |k|
              i = @order[k]
              d, s, t = close(@tris[i], x, y, z)
              next unless d < best

              best = d
              found = [i, s, t]
            end
          else
            a = gap(node[6], x, y, z)
            b = gap(node[7], x, y, z)
            if a < b
              stack << [b, node[7]] << [a, node[6]]
            else
              stack << [a, node[6]] << [b, node[7]]
            end
          end
        end
        raise CricketError, 'The numbers are too large to use. Check the sizes' unless found

        found
      end

      private

      def mix(value, shift)
        n = value.to_i.clamp(0, 1023)
        n = (n | (n << 16)) & 0x030000FF
        n = (n | (n << 8)) & 0x0300F00F
        n = (n | (n << 4)) & 0x030C30C3
        ((n | (n << 2)) & 0x09249249) << shift
      end

      def build(from, to)
        if to - from <= LEAF
          pts = @order[from...to].flat_map { |i| @tris[i] }
          a, b = Mesh.bounds_of(pts)
          return [a.x, a.y, a.z, b.x, b.y, b.z, from, to]
        end
        mid = (from + to) / 2
        l = build(from, mid)
        r = build(mid, to)
        [l[0] < r[0] ? l[0] : r[0], l[1] < r[1] ? l[1] : r[1], l[2] < r[2] ? l[2] : r[2],
         l[3] > r[3] ? l[3] : r[3], l[4] > r[4] ? l[4] : r[4], l[5] > r[5] ? l[5] : r[5], l, r]
      end

      def gap(n, x, y, z)
        dx = x < n[0] ? n[0] - x : (x > n[3] ? x - n[3] : 0.0)
        dy = y < n[1] ? n[1] - y : (y > n[4] ? y - n[4] : 0.0)
        dz = z < n[2] ? n[2] - z : (z > n[5] ? z - n[5] : 0.0)
        (dx * dx) + (dy * dy) + (dz * dz)
      end

      # Closest place on a triangle (Ericson, Real-Time Collision Detection): [distance squared, s, t].
      def close(tri, x, y, z)
        a, b, c = tri
        bx = b.x - a.x
        by = b.y - a.y
        bz = b.z - a.z
        cx = c.x - a.x
        cy = c.y - a.y
        cz = c.z - a.z
        px = x - a.x
        py = y - a.y
        pz = z - a.z
        d1 = (bx * px) + (by * py) + (bz * pz)
        d2 = (cx * px) + (cy * py) + (cz * pz)
        bb = (bx * bx) + (by * by) + (bz * bz)
        bc = (bx * cx) + (by * cy) + (bz * cz)
        cc = (cx * cx) + (cy * cy) + (cz * cz)
        d3 = d1 - bb
        d4 = d2 - bc
        d5 = d1 - bc
        d6 = d2 - cc
        if d1 <= 0 && d2 <= 0 then s = t = 0.0
        elsif d3 >= 0 && d4 <= d3
          s = 1.0
          t = 0.0
        elsif d6 >= 0 && d5 <= d6
          s = 0.0
          t = 1.0
        else
          vc = (d1 * d4) - (d3 * d2)
          vb = (d5 * d2) - (d1 * d6)
          va = (d3 * d6) - (d5 * d4)
          if vc <= 0 && d1 >= 0 && d3 <= 0
            s = d1 / (d1 - d3)
            t = 0.0
          elsif vb <= 0 && d2 >= 0 && d6 <= 0
            s = 0.0
            t = d2 / (d2 - d6)
          elsif va <= 0 && d4 - d3 >= 0 && d5 - d6 >= 0
            t = (d4 - d3) / ((d4 - d3) + (d5 - d6))
            s = 1 - t
          else
            sum = va + vb + vc
            s = vb / sum
            t = vc / sum
          end
        end
        ex = px - (bx * s) - (cx * t)
        ey = py - (by * s) - (cy * t)
        ez = pz - (bz * s) - (cz * t)
        [(ex * ex) + (ey * ey) + (ez * ez), s, t]
      end
    end

    # ---- scattering --------------------------------------------------------------------------------

    # Up to `count` places spread evenly by area, no two closer than `spacing`.
    def scatter(target, count, spacing, seed)
      rng = Rng.new(seed)
      sum = 0.0
      upto = target.areas.map { |a| sum += a }
      raise CricketError, 'The shape has no area' unless sum.finite? && sum > 1e-9

      out = []
      cells = {}
      gap2 = spacing * spacing
      misses = 0
      tries = 20_000 + (4 * count)
      while out.size < count && misses < 600 && (tries -= 1) >= 0
        want = rng.float * sum
        i = upto.bsearch_index { |a| a > want } || (upto.size - 1)
        s = rng.float
        t = rng.float
        s, t = 1 - s, 1 - t if s + t > 1
        hit = target.spot(i, s, t)
        if spacing.positive?
          p = hit.point
          x = (p.x / spacing).floor
          y = (p.y / spacing).floor
          z = (p.z / spacing).floor
          if crowded?(cells, x, y, z, p, gap2)
            misses += 1
            next
          end
          misses = 0
          (cells[key(x, y, z)] ||= []) << p
        end
        out << hit
      end
      out
    end

    def key(x, y, z) = (x * 73_856_093) ^ (y * 19_349_663) ^ (z * 83_492_791)

    def crowded?(cells, x, y, z, p, gap2)
      (x - 1).upto(x + 1) do |i|
        (y - 1).upto(y + 1) do |j|
          (z - 1).upto(z + 1) do |k|
            cells[key(i, j, k)]&.each { |q| return true if ((q.x - p.x)**2) + ((q.y - p.y)**2) + ((q.z - p.z)**2) < gap2 }
          end
        end
      end
      false
    end

    # ---- dropping ------------------------------------------------------------------------------------

    Landed = Struct.new(:geometry, :hit, :planes)

    # Moves points, curves and whole shapes onto a target. way: 'direction', 'either way' or 'nearest'.
    class Drop
      def initialize(target, direction, way, step)
        @target = target
        @way = way
        @step = step
        @made = 0
        raise CricketError, 'The direction has no length' if way != 'nearest' && direction.length < 1e-9

        @d = direction.zero? ? -V3::Z : direction.normalize
      end

      # [moved geometry or nil, hit?, plane or list of planes or nil]
      def move(g)
        case g
        when V3
          h = find(g) or return [nil, false, nil]
          [h.point, true, plane(h)]
        when Curve then curve(g)
        when Mesh, Surface, Instance
          pts = FrameTools.points_of(g)
          raise CricketError, 'The shape to drop is empty' if pts.empty?

          a, b = Mesh.bounds_of(pts)
          foot = a.lerp(b, 0.5)
          foot += @d * (pts.map { |p| p.dot(@d) }.max - foot.dot(@d)) # the side that lands first
          h = find(foot) or return [nil, false, nil]
          [g.transform(Xform.translate(h.point - foot)), true, plane(h)]
        else raise CricketError, "Cannot drop #{Coerce.describe(g)}"
        end
      end

      private

      def find(p)
        @made += 1
        raise CricketError, "This makes more than #{MOST_POINTS} points. Use shorter lists or a larger step" if @made > MOST_POINTS

        h = @way == 'nearest' ? @target.nearest(p) : @target.along(p, @d, @way == 'either way')
        SurfaceMap.finite!([h.point]) if h
        h
      end

      # The planes look back to where things came from.
      def plane(h) = h.frame(@way != 'nearest' && h.normal.dot(@d).positive? ? -h.normal : h.normal)

      def curve(c)
        pts = finely(c)
        hits = pts.map { |p| find(p) }
        smooth = c.smooth || c.points.size == 2
        if hits.all?
          return [Curve.new(clean(hits.map(&:point)), closed: c.closed, smooth: smooth), true, hits.map { |h| plane(h) }]
        end
        return [nil, false, nil] if hits.none?

        # Only part of the curve lands: give the pieces, each ending right at the edge.
        n = pts.size
        first = c.closed ? hits.index(nil) : 0
        order = Array.new(c.closed ? n + 1 : n) { |k| (first + k) % n }
        runs = []
        run = nil
        order.each_with_index do |i, k|
          before = k.zero? ? nil : order[k - 1]
          if hits[i]
            run ||= before ? [edge(pts[i], pts[before], hits[i])] : []
            run << hits[i]
          elsif run
            run << edge(pts[before], pts[i], hits[before])
            runs << run
            run = nil
          end
        end
        runs << run if run
        curves = runs.map { |r| Curve.new(clean(r.map(&:point)), smooth: smooth) }.select { |k| k.points.size > 1 }
        return [nil, false, nil] if curves.empty?

        [curves.size == 1 ? curves[0] : curves, false, runs.flatten.map { |h| plane(h) }]
      end

      def clean(points)
        kept = Curve.distinct(points, false, 1e-6)
        kept.size < 2 ? points : kept
      end

      # Last place that still lands between `on`, which does, and `off`, which does not.
      def edge(on, off, hit)
        a = 0.0
        b = 1.0
        24.times do
          m = (a + b) / 2
          h = find(on.lerp(off, m))
          h ? (a = m; hit = h) : b = m
        end
        hit
      end

      def finely(c)
        raise CricketError, 'The curve has no points' if c.points.empty?

        long = c.length
        step = @step.positive? ? @step : [[@target.grain / 2, long / 48].min, long / 2000].max
        return c.points if step <= 0
        raise CricketError, "That step makes more than #{MOST_POINTS} points. Use a larger step" if long / step > MOST_POINTS

        ends = c.closed ? c.points + [c.points[0]] : c.points
        out = [ends[0]]
        ends.each_cons(2) do |a, b|
          n = [(a.distance(b) / step - 1e-9).ceil, 1].max
          (1..n).each { |k| out << (k == n ? b : a.lerp(b, k / n.to_f)) }
        end
        out.pop if c.closed && out.size > 1
        out
      end
    end
  end
end
