# frozen_string_literal: true

# Flattens Parts into compact arrays for tools/render.py, and measures them.
# Pure Ruby. Has its own triangulator so it does not depend on geom/.
module Cricket
  module Export
    IDENTITY = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0].freeze

    # Splits a flat face, with or without holes, into triangles (indexes into verts).
    # Ear clipping with bridges to the holes; a z-order index keeps big faces quick.
    module Triangulate
      class Node
        attr_accessor :i, :x, :y, :prev, :nxt, :z, :pz, :nz

        def initialize(i, x, y)
          @i = i
          @x = x
          @y = y
        end
      end

      module_function

      # verts: [V3], loop: [index], holes: [[index]] -> [[a, b, c]] turning the same way as loop
      def face(verts, loop, holes = nil)
        n = loop.size
        return [] if n < 3
        return [loop] if n == 3 && (holes.nil? || holes.empty?)

        nx, ny, nz = newell(verts, loop)
        ax, ay, az = nx.abs, ny.abs, nz.abs
        # Drop the axis the face looks along most, keeping it counter-clockwise.
        uv = if az >= ax && az >= ay then nz >= 0 ? ->(p) { [p.x, p.y] } : ->(p) { [p.y, p.x] }
             elsif ax >= ay then nx >= 0 ? ->(p) { [p.y, p.z] } : ->(p) { [p.z, p.y] }
             else ny >= 0 ? ->(p) { [p.z, p.x] } : ->(p) { [p.x, p.z] }
             end
        pts = loop.map { |i| [i, *uv.(verts[i])] }
        if holes.nil? || holes.empty?
          return (1...(n - 1)).map { |k| [loop[0], loop[k], loop[k + 1]] } if convex?(pts)
        end
        rings = [pts, *(holes || []).map { |h| h.map { |i| [i, *uv.(verts[i])] } }]
        want = rings.sum { |r| double_area(r) } # holes turn the other way
        best = nil
        # Holes lined up exactly can confuse the bridges. Turning the face a little settles it.
        [0.0, 0.37, 1.1, 2.3].each do |turn|
          c = Math.cos(turn)
          s = Math.sin(turn)
          flat = turn.zero? ? rings : rings.map { |r| r.map { |i, x, y| [i, (x * c) - (y * s), (x * s) + (y * c)] } }
          tris = earcut(flat[0], flat[1..])
          at = {}
          flat.each { |r| r.each { |i, x, y| at[i] = [x, y] } }
          got = 0.0
          tris = tris.map do |a, b, d|
            pa, pb, pd = at[a], at[b], at[d]
            z = ((pb[0] - pa[0]) * (pd[1] - pa[1])) - ((pb[1] - pa[1]) * (pd[0] - pa[0]))
            got += z.abs
            z.negative? ? [a, d, b] : [a, b, d]
          end
          off = (got - want.abs).abs
          best = [off, tris] if best.nil? || off < best[0]
          break if off <= want.abs * 1e-7
        end
        best[1]
      end

      def double_area(ring)
        _, px, py = ring[-1]
        ring.sum { |_, x, y| a = (px * y) - (x * py); px = x; py = y; a }
      end

      def newell(verts, loop)
        nx = ny = nz = 0.0
        a = verts[loop[-1]]
        loop.each do |i|
          b = verts[i]
          nx += (a.y - b.y) * (a.z + b.z)
          ny += (a.z - b.z) * (a.x + b.x)
          nz += (a.x - b.x) * (a.y + b.y)
          a = b
        end
        [nx, ny, nz]
      end

      # Also refuses loops that wind round more than once (stars).
      def convex?(pts)
        n = pts.size
        turns = 0
        last = nil
        n.times do |k|
          _, ax, ay = pts[k - 2]
          _, bx, by = pts[k - 1]
          _, cx, cy = pts[k]
          return false if ((bx - ax) * (cy - by)) - ((by - ay) * (cx - bx)) < 0

          s = bx - ax >= 0
          turns += 1 if !last.nil? && s != last
          last = s
        end
        turns <= 3
      end

      def earcut(outer, holes)
        node = list(outer, true) or return []
        node = bridge_holes(holes, node) if holes.any?
        size = nil
        box = [0, 0]
        total = outer.size + holes.sum(&:size)
        if total > 80
          xs = outer.map { |p| p[1] }.minmax
          ys = outer.map { |p| p[2] }.minmax
          s = [xs[1] - xs[0], ys[1] - ys[0]].max
          size = s.zero? ? nil : 32_767.0 / s
          box = [xs[0], ys[0]]
        end
        out = []
        clip(node, out, box, size, 0)
        out
      end

      def list(pts, ccw)
        area = 0.0
        j = pts.last
        pts.each { |p| area += (j[1] - p[1]) * (p[2] + j[2]); j = p }
        pts = pts.reverse unless ccw == area.positive?
        last = nil
        pts.each { |i, x, y| last = insert(i, x, y, last) }
        if last && same(last, last.nxt)
          n = last.nxt
          remove(last)
          last = n
        end
        last && last.nxt.equal?(last) ? nil : last
      end

      def insert(i, x, y, last)
        p = Node.new(i, x, y)
        if last
          p.nxt = last.nxt
          p.prev = last
          last.nxt.prev = p
          last.nxt = p
        else
          p.prev = p.nxt = p
        end
        p
      end

      def remove(p)
        p.nxt.prev = p.prev
        p.prev.nxt = p.nxt
        p.pz.nz = p.nz if p.pz
        p.nz.pz = p.pz if p.nz
      end

      def same(a, b) = a.x == b.x && a.y == b.y
      def area(p, q, r) = ((q.y - p.y) * (r.x - q.x)) - ((q.x - p.x) * (r.y - q.y))

      def tidy(start, stop = nil)
        return start unless start

        stop ||= start
        p = start
        loop do
          again = false
          if same(p, p.nxt) || area(p.prev, p, p.nxt).zero?
            remove(p)
            p = stop = p.prev
            break if p.equal?(p.nxt)

            again = true
          else
            p = p.nxt
          end
          break unless again || !p.equal?(stop)
        end
        stop
      end

      def clip(ear, out, box, size, pass)
        return unless ear

        index(ear, box, size) if pass.zero? && size
        stop = ear
        until ear.prev.equal?(ear.nxt)
          a = ear.prev
          c = ear.nxt
          if size ? ear_hashed?(ear, box, size) : ear?(ear)
            out << [a.i, ear.i, c.i]
            remove(ear)
            ear = stop = c.nxt
            next
          end
          ear = c
          next unless ear.equal?(stop)

          case pass
          when 0 then clip(tidy(ear), out, box, size, 1)
          when 1 then clip(cure(tidy(ear), out), out, box, size, 2)
          else split(ear, out, box, size)
          end
          break
        end
      end

      def inside?(ax, ay, bx, by, cx, cy, px, py)
        (cx - px) * (ay - py) >= (ax - px) * (cy - py) && (ax - px) * (by - py) >= (bx - px) * (ay - py) &&
          (bx - px) * (cy - py) >= (cx - px) * (by - py)
      end

      # A corner sitting exactly on an ear's corner (a bridge) does not block it.
      def blocks?(p, a, b, c)
        !(p.x == a.x && p.y == a.y) && inside?(a.x, a.y, b.x, b.y, c.x, c.y, p.x, p.y) && area(p.prev, p, p.nxt) >= 0
      end

      def ear?(ear)
        a = ear.prev
        c = ear.nxt
        return false if area(a, ear, c) >= 0

        p = c.nxt
        until p.equal?(a)
          return false if blocks?(p, a, ear, c)

          p = p.nxt
        end
        true
      end

      def ear_hashed?(ear, box, size)
        a = ear.prev
        c = ear.nxt
        return false if area(a, ear, c) >= 0

        x0, x1 = [a.x, ear.x, c.x].minmax
        y0, y1 = [a.y, ear.y, c.y].minmax
        lo = order(x0, y0, box, size)
        hi = order(x1, y1, box, size)
        p = ear.pz
        while p && p.z >= lo
          return false if p.x >= x0 && p.x <= x1 && p.y >= y0 && p.y <= y1 && !p.equal?(a) && !p.equal?(c) && blocks?(p, a, ear, c)

          p = p.pz
        end
        p = ear.nz
        while p && p.z <= hi
          return false if p.x >= x0 && p.x <= x1 && p.y >= y0 && p.y <= y1 && !p.equal?(a) && !p.equal?(c) && blocks?(p, a, ear, c)

          p = p.nz
        end
        true
      end

      def order(x, y, box, size) = spread(((x - box[0]) * size).to_i) | (spread(((y - box[1]) * size).to_i) << 1)

      def spread(x)
        x = (x | (x << 8)) & 0x00FF00FF
        x = (x | (x << 4)) & 0x0F0F0F0F
        x = (x | (x << 2)) & 0x33333333
        (x | (x << 1)) & 0x55555555
      end

      def index(start, box, size)
        all = []
        p = start
        loop do
          p.z = order(p.x, p.y, box, size)
          all << p
          p = p.nxt
          break if p.equal?(start)
        end
        all = all.sort_by(&:z)
        all.each_with_index do |q, k|
          q.pz = k.zero? ? nil : all[k - 1]
          q.nz = all[k + 1]
        end
      end

      # Cuts off small self-crossings.
      def cure(start, out)
        return unless start

        p = start
        loop do
          a = p.prev
          b = p.nxt.nxt
          if !same(a, b) && cross?(a, p, p.nxt, b) && locally_inside?(a, b) && locally_inside?(b, a)
            out << [a.i, p.i, b.i]
            remove(p)
            remove(p.nxt)
            p = start = b
          end
          p = p.nxt
          break if p.equal?(start)
        end
        tidy(p)
      end

      def split(start, out, box, size)
        a = start
        loop do
          b = a.nxt.nxt
          until b.equal?(a.prev)
            if a.i != b.i && diagonal?(a, b)
              c = join(a, b)
              clip(tidy(a, a.nxt), out, box, size, 0)
              clip(tidy(c, c.nxt), out, box, size, 0)
              return
            end
            b = b.nxt
          end
          a = a.nxt
          break if a.equal?(start)
        end
      end

      def bridge_holes(holes, outer)
        starts = holes.filter_map do |h|
          l = list(h, false) or next
          p = left = l
          loop do
            left = p if p.x < left.x || (p.x == left.x && p.y < left.y)
            p = p.nxt
            break if p.equal?(l)
          end
          left
        end
        # Corners are filed by height, so each hole only looks at the edges level with it.
        ys = []
        each_node(outer) { |p| ys << p.y }
        low, high = ys.minmax
        size = Math.sqrt(holes.size * 4).ceil
        rows = Array.new(size + 1) { [] }
        row = ->(y) { high == low ? 0 : ((y - low) / (high - low).to_f * size).floor.clamp(0, size) }
        file = ->(p) { a, b = [row.(p.y), row.(p.nxt.y)].minmax; (a..b).each { |k| rows[k] << p } }
        each_node(outer, &file)
        starts.sort_by { |p| [p.x, p.y] }.each do |hole|
          b = bridge(hole, rows, row) or next
          around = []
          each_node(hole) { |p| around << p }
          r = join(b, hole)
          [b, r, r.nxt, *around].each(&file)
        end
        tidy(outer)
      end

      def each_node(start)
        p = start
        loop do
          yield p
          p = p.nxt
          break if p.equal?(start)
        end
      end

      # The corner of the outline (or of a hole already joined) that can see this hole's leftmost corner.
      def bridge(hole, rows, row)
        hx = hole.x
        hy = hole.y
        qx = -Float::INFINITY
        m = nil
        rows[row.(hy)].each do |p|
          n = p.nxt
          return p if hx == p.x && hy == p.y
          next unless hy <= p.y && hy >= n.y && n.y != p.y

          x = p.x + ((hy - p.y) * (n.x - p.x) / (n.y - p.y))
          next unless x <= hx && x > qx

          qx = x
          m = p.x < n.x ? p : n
          return m if x == hx
        end
        return unless m

        first = m
        mx = m.x
        my = m.y
        best = Float::INFINITY
        a, b = [row.(hy), row.(my)].minmax
        (a..b).each do |k|
          rows[k].each do |p|
            next unless hx >= p.x && p.x >= mx && hx != p.x && !p.equal?(first) &&
                        inside?(hy < my ? hx : qx, hy, mx, my, hy < my ? qx : hx, hy, p.x, p.y)

            t = (hy - p.y).abs / (hx - p.x)
            if locally_inside?(p, hole) && (t < best || (t == best && (p.x > m.x || (p.x == m.x && sector?(m, p)))))
              m = p
              best = t
            end
          end
        end
        m
      end

      def sector?(m, p) = area(m.prev, m, p.prev).negative? && area(p.nxt, m, m.nxt).negative?

      def join(a, b)
        a2 = Node.new(a.i, a.x, a.y)
        b2 = Node.new(b.i, b.x, b.y)
        an = a.nxt
        bp = b.prev
        a.nxt = b
        b.prev = a
        a2.nxt = an
        an.prev = a2
        b2.nxt = a2
        a2.prev = b2
        bp.nxt = b2
        b2.prev = bp
        b2
      end

      def locally_inside?(a, b)
        if area(a.prev, a, a.nxt).negative?
          area(a, b, a.nxt) >= 0 && area(a, a.prev, b) >= 0
        else
          area(a, b, a.prev).negative? || area(a, a.nxt, b).negative?
        end
      end

      def cross?(p1, q1, p2, q2)
        o1 = area(p1, q1, p2) <=> 0
        o2 = area(p1, q1, q2) <=> 0
        o3 = area(p2, q2, p1) <=> 0
        o4 = area(p2, q2, q1) <=> 0
        o1 != o2 && o3 != o4
      end

      def diagonal?(a, b)
        return false if a.nxt.i == b.i || a.prev.i == b.i

        p = a
        mid = false
        mx = (a.x + b.x) / 2.0
        my = (a.y + b.y) / 2.0
        loop do
          n = p.nxt
          return false if p.i != a.i && n.i != a.i && p.i != b.i && n.i != b.i && cross?(p, n, a, b)

          mid = !mid if (p.y > my) != (n.y > my) && n.y != p.y && mx < ((n.x - p.x) * (my - p.y) / (n.y - p.y)) + p.x
          p = n
          break if p.equal?(a)
        end
        mid && locally_inside?(a, b) && locally_inside?(b, a) && !(area(a.prev, a, b.prev).zero? && area(a, b.prev, b).zero?)
      end
    end

    # Collects everything in a list of Parts.
    class Scene
      attr_reader :parts, :bounds

      def initialize(parts)
        @shapes = {}.compare_by_identity # Mesh -> index
        @curves = {}.compare_by_identity
        @surfaces = {}.compare_by_identity
        @measures = {}.compare_by_identity
        @verts = []
        @tris = []
        @edges = []
        @mesh_rows = []
        @mesh_places = []
        @mesh_xf = []
        @curve_pts = []
        @curve_rows = []
        @curve_places = []
        @curve_xf = []
        @dots = []
        @dot_colors = []
        @colors = {}
        @bounds = nil
        @nfaces = 0
        @parts = parts.each_with_index.map { |p, i| part(p, i) }
      end

      def triangles = @mesh_places.each_slice(3).sum { |m, _, _| @mesh_rows[(m * 9) + 3] }
      def empty? = @mesh_places.empty? && @curve_places.empty? && @dots.empty?

      # Header line (JSON) followed by the raw numbers.
      def write(path, extra = {})
        blocks = { verts: ['<f8', @verts.pack('E*')], tris: ['<i4', @tris.pack('l<*')], edges: ['<i4', @edges.pack('l<*')],
                   meshes: ['<i4', @mesh_rows.pack('l<*')], places: ['<i4', @mesh_places.pack('l<*')], xforms: ['<f8', @mesh_xf.pack('E*')],
                   cpoints: ['<f8', @curve_pts.pack('E*')], curves: ['<i4', @curve_rows.pack('l<*')],
                   cplaces: ['<i4', @curve_places.pack('l<*')], cxforms: ['<f8', @curve_xf.pack('E*')],
                   dots: ['<f8', @dots.pack('E*')], dotcolors: ['<i4', @dot_colors.pack('l<*')] }
        at = 0
        head = { colors: @colors.keys, bounds: @bounds, blocks: {} }.merge(extra)
        blocks.each { |k, (type, raw)| head[:blocks][k] = [type, at, raw.bytesize]; at += raw.bytesize }
        File.binwrite(path, "#{JSON.generate(head)}\n".b + blocks.values.map(&:last).join)
      end

      private

      def part(p, index)
        @part = { name: p.name, material: p.material, tag: p.tag, faces: 0, pieces: 0, copies: 0, curves: 0, points: 0,
                  solids: 0, open: 0, inside_out: 0, volume: 0.0, box: nil, shapes: {}.compare_by_identity }
        @index = index
        p.geometry.each { |g| add(g, nil, p.material, false) }
        @part[:shapes] = @part[:shapes].size
        grow_all(@part[:box])
        @part
      end

      def add(g, xf, color, copied)
        case g
        when Array then g.each { |x| add(x, xf, color, copied) }
        when Mesh then mesh(g, xf, color, copied)
        when Surface then add(surface(g), xf, color, copied)
        when Curve then curve(g, xf, color)
        when Instance
          @part[:copies] += 1
          @part[:shapes][g.shape] = true
          m = xf ? xf * g.xform : g.xform
          g.shape.each { |s| add(s, m, g.color || color, true) }
        when V3
          v = xf ? xf.point(g) : g
          @part[:points] += 1
          @dots.push(v.x, v.y, v.z)
          @dot_colors << color_id(color)
          grow(v.x, v.y, v.z)
        when Frame then add(g.origin, xf, color, copied)
        end
      end

      def surface(s)
        @surfaces[s] ||= s.respond_to?(:to_mesh) ? s.to_mesh : grid(s)
      end

      def grid(s)
        nu = s.rows.first.size
        nv = s.rows.size
        faces = []
        (s.closed_v ? nv : nv - 1).times do |v|
          (s.closed_u ? nu : nu - 1).times do |u|
            a = (v * nu) + u
            b = (v * nu) + ((u + 1) % nu)
            up = ((v + 1) % nv) * nu
            faces << [a, b, up + ((u + 1) % nu), up + u]
          end
        end
        Mesh.new(s.rows.flatten, faces, soften: s.smooth ? 40 : 0)
      end

      def mesh(m, xf, color, _copied)
        return if m.faces.empty?

        id = @shapes[m] ||= store(m)
        @mesh_places.push(id, color_id(m.color || color), @index)
        @mesh_xf.concat(xf ? flat(xf) : IDENTITY)
        q = @measures[m] ||= Export.measure(m)
        @part[:faces] += m.faces.size
        @part[:pieces] += 1
        if q[:closed]
          @part[:solids] += 1
          @part[:volume] += q[:volume] * (xf ? xf.determinant.abs : 1)
          @part[:inside_out] += 1 if q[:volume].negative?
        else
          @part[:open] += 1
          (@part[:open_reasons] ||= Hash.new(0))[q[:reason]] += 1
        end
        if xf
          a, b, c, d, e, f, g, h, i, x, y, z = flat(xf)
          m.verts.each do |v|
            grow((a * v.x) + (d * v.y) + (g * v.z) + x, (b * v.x) + (e * v.y) + (h * v.z) + y, (c * v.x) + (f * v.y) + (i * v.z) + z)
          end
        else
          m.verts.each { |v| grow(v.x, v.y, v.z) }
        end
      end

      def store(m)
        v0 = @verts.size / 3
        t0 = @tris.size / 4
        e0 = @edges.size / 3
        m.verts.each { |v| @verts.push(v.x, v.y, v.z) }
        m.faces.each_with_index do |f, k|
          face = @nfaces + k
          holes = m.holes[k]
          Triangulate.face(m.verts, f, holes).each { |a, b, c| @tris.push(v0 + a, v0 + b, v0 + c, face) }
          [f, *holes].each { |l| l.each_with_index { |b, j| @edges.push(v0 + l[j - 1], v0 + b, face) } }
        end
        @mesh_rows.push(v0, m.verts.size, t0, (@tris.size / 4) - t0, e0, (@edges.size / 3) - e0, @nfaces, m.faces.size, (m.soften * 100).round)
        @nfaces += m.faces.size
        (@mesh_rows.size / 9) - 1
      end

      def curve(c, xf, color)
        return if c.points.empty?

        id = @curves[c] ||= begin
          p0 = @curve_pts.size / 3
          pts = c.closed ? c.points + [c.points.first] : c.points
          pts.each { |v| @curve_pts.push(v.x, v.y, v.z) }
          @curve_rows.push(p0, pts.size)
          (@curve_rows.size / 2) - 1
        end
        @curve_places.push(id, color_id(color))
        @curve_xf.concat(xf ? flat(xf) : IDENTITY)
        @part[:curves] += 1
        c.points.each { |v| v = xf.point(v) if xf; grow(v.x, v.y, v.z) }
      end

      def flat(xf) = [xf.x.x, xf.x.y, xf.x.z, xf.y.x, xf.y.y, xf.y.z, xf.z.x, xf.z.y, xf.z.z, xf.o.x, xf.o.y, xf.o.z]
      def color_id(c) = c.nil? || c.empty? ? -1 : (@colors[Matter.read(c)&.hex || c[/\A#\h{6}/] || c] ||= @colors.size) # drawn solid

      def grow(x, y, z)
        b = @part[:box] ||= [x, y, z, x, y, z]
        b[0] = x if x < b[0]
        b[1] = y if y < b[1]
        b[2] = z if z < b[2]
        b[3] = x if x > b[3]
        b[4] = y if y > b[4]
        b[5] = z if z > b[5]
      end

      def grow_all(b)
        return unless b

        @bounds = @bounds ? [*@bounds[0, 3].zip(b[0, 3]).map(&:min), *@bounds[3, 3].zip(b[3, 3]).map(&:max)] : b.dup
      end
    end

    module_function

    def scene(parts) = Scene.new(parts)

    # Is it watertight, and which way does it face?
    # => { closed:, volume: (mm3, negative when inside out), reason: }
    def measure(mesh)
      ids = {}
      weld = mesh.verts.map { |v| ids[[(v.x * 1000).round, (v.y * 1000).round, (v.z * 1000).round]] ||= ids.size }
      sides = Hash.new(0)
      vol = 0.0
      mesh.faces.each_with_index do |f, k|
        [f, *mesh.holes[k]].each do |l|
          a = weld[l[-1]]
          l.each { |i| b = weld[i]; sides[[a, b]] += 1 unless a == b; a = b }
        end
        o = mesh.verts[f[0]]
        # Newell area vector dotted with a corner gives six times the volume under a flat face, halved.
        nx = ny = nz = 0.0
        [f, *mesh.holes[k]].each { |l| x, y, z = Triangulate.newell(mesh.verts, l); nx += x; ny += y; nz += z }
        vol += (o.x * nx) + (o.y * ny) + (o.z * nz)
      end
      loose = 0
      clash = 0
      sides.each do |(a, b), n|
        back = sides.fetch([b, a], 0)
        back == n ? (clash += 1 if n > 1) : (n + back == 1 ? loose += 1 : clash += 1)
      end
      reason = if loose.positive? then 'loose edges'
               elsif clash.positive? then 'faces that turn the wrong way or share an edge'
               end
      { closed: reason.nil?, volume: vol / 6, reason: reason, loose: loose, clash: clash }
    end

    # Plain sentences about one part, shared by the command line and the MCP server.
    def describe(q)
      bits = []
      if q[:pieces].positive?
        bits << (q[:copies].positive? ? "#{q[:copies]} copies of #{q[:shapes]} shape#{'s' if q[:shapes] != 1}" : "#{q[:pieces]} mesh#{'es' if q[:pieces] != 1}")
        bits << "#{q[:faces]} faces"
        solid = if q[:open].zero? then "#{q[:solids] == 1 ? 'a closed solid' : 'all closed solids'}, #{format('%.4g', q[:volume] / 1e9)} m3"
                elsif q[:solids].zero? then "open (#{q[:open_reasons].keys.join(', ')})"
                else "#{q[:solids]} closed solids, #{q[:open]} open (#{q[:open_reasons].keys.join(', ')})"
                end
        bits << solid
        bits << "#{q[:inside_out]} INSIDE OUT" if q[:inside_out].positive?
      end
      bits << "#{q[:curves]} curve#{'s' if q[:curves] != 1}" if q[:curves].positive?
      bits << "#{q[:points]} point#{'s' if q[:points] != 1}" if q[:points].positive?
      bits << size(q[:box]) if q[:box]
      bits.empty? ? 'empty' : bits.join(', ')
    end

    def size(b)
      "#{(0..2).map { |i| (b[i + 3] - b[i]).round }.join(' x ')} mm from (#{b[0, 3].map(&:round).join(', ')})"
    end
  end
end
