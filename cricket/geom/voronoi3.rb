# frozen_string_literal: true

module Cricket
  # Voronoi cells in space. Each cell starts as a big box and is trimmed by its neighbours, nearest
  # first, until no point further out can reach it. A convex container trims the cells in the same way;
  # the faces of any other solid are clipped to every cell and closed again.
  module Voronoi3
    MOST = 3000
    FEW = 300    # up to this many sides, trimming by every side of a convex container is the quicker way
    SPARE = 0.4  # part of its points that a cut has to take off a solid to be worth its time
    SAME = 1e-3  # mm: points closer than this count as one
    SHARP = Math.cos(30 * Math::PI / 180)

    # cells: one mesh or nil per point; extras: pieces a hollow solid cuts off from their point.
    Result = Struct.new(:cells, :extras, :edges, :walls, :complete)

    module_function

    def run(points, container, gap)
      raise CricketError, "That is #{points.size} points. Use at most #{MOST}" if points.size > MOST
      raise CricketError, 'The points are too far away' unless points.all? { |p| p.to_a.all? { |v| v.abs < 1e9 } }

      solid = tidy(container || box_around(points))
      lo, hi = solid.bounds
      mid = lo.lerp(hi, 0.5)
      back = Xform.translate(mid)
      solid = solid.transform(Xform.translate(-mid))
      pts = points.map { |p| p - mid }
      volume = solid.volume
      planes = convex_planes(solid)
      found = planes && planes.size <= FEW && convex(pts, solid, planes, gap, volume)
      found ||= hollow(pts, solid, gap, volume)
      move = ->(g) { g&.transform(back) }
      Result.new(found.cells.map(&move), found.extras.map(&move), found.edges.map(&move), found.walls.map(&move), found.complete)
    end

    # A box with room for half a cell round the outermost points.
    def box_around(points)
      lo, hi = Mesh.bounds_of(points)
      size = hi - lo
      longest = [size.x, size.y, size.z].max
      raise CricketError, 'Give a solid to divide, or at least 2 different points' if longest < SAME

      m = longest / (points.size**(1.0 / 3)) / 2
      Solids.box(Frame.new, lo.x - m, hi.x + m, lo.y - m, hi.y + m, lo.z - m, hi.z + m)
    end

    def tidy(mesh)
      raise CricketError, 'The solid is empty' if mesh.faces.empty?

      m = mesh.weld([1e-3, Fabrication.size_of(mesh) * 1e-6].min)
      unless Fabrication.balanced?(m)
        raise CricketError, 'The solid has open edges. Use a closed solid, or give a surface a thickness with Thicken first'
      end

      m = m.flip if m.volume.negative?
      raise CricketError, 'The solid has no volume' if m.volume < 1e-3
      return m if m.faces.each_index.all? { |i| flat?(m, i) }

      faces = []
      holes = {}
      m.faces.each_with_index do |f, i|
        next faces.concat(m.face_triangles(f, m.holes[i])) unless flat?(m, i)

        holes[faces.size] = m.holes[i] if m.holes[i]
        faces << f
      end
      m.rebuild(m.verts, faces, holes)
    end

    def flat?(mesh, i) = Poly.flat?(mesh.loops(i).flat_map { |l| mesh.points_of(l) })

    # The planes of a solid that bulges outwards everywhere, as [nx, ny, nz, c], or nil. Several convex
    # solids side by side pass too: `convex` finds that out from the volume.
    def convex_planes(m)
      return nil unless m.holes.empty? && (sides = m.half_edges)

      tol = [Fabrication.size_of(m) * 1e-6, 1e-3].min
      n = m.verts.size
      planes = m.faces.each_index.map { |f| v = m.face_normal(f); [v.x, v.y, v.z, v.dot(m.verts[m.faces[f][0]])] }
      sides.each do |k, f|
        g = sides[((k % n) * n) + (k / n)] or return nil
        x, y, z, c = planes[f]
        return nil if m.faces[g].any? { |i| v = m.verts[i]; (x * v.x) + (y * v.y) + (z * v.z) - c > tol }
      end
      planes.uniq { |x, y, z, c| [x.round(6), y.round(6), z.round(6), (c / tol / 4).round] }
    end

    # ---- a convex container ----------------------------------------------------

    def convex(pts, solid, planes, gap, volume)
      raw = open_cells(pts, *solid.bounds)
      total = 0.0
      raw.each_with_index do |c, i|
        next unless c

        c.trim(planes, pts[i])
        total += c.volume
      end
      return nil if (total - volume).abs > volume * 1e-4

      net = Net.new
      cells = raw.each_with_index.map do |c, i|
        next if c.nil? || c.empty?

        net.add(i, c.points, c.faces, c.labels)
        c.inset(gap / 2.0) if gap.positive?
        finish(c.to_mesh(solid.soften))
      end
      Result.new(cells, [], net.edges, net.walls, true)
    end

    def finish(mesh)
      return nil if mesh.nil? || mesh.faces.size < 4

      m = mesh.weld(SAME)
      m.faces.size < 4 || m.volume < 1e-3 ? nil : m
    end

    # ---- any other container -----------------------------------------------------

    def hollow(pts, solid, gap, volume)
      lo, hi = solid.bounds
      room = V3.new(1, 1, 1) * (lo.distance(hi) * 0.01)
      raw = open_cells(pts, lo - room, hi + room)
      parts = share_out(solid, raw, pts)
      total = parts.sum { |p| p ? p.volume : 0.0 }
      net = Net.new
      parts.each_with_index { |p, i| net.add(i, p.points, p.faces, p.labels, p.holes) if p }
      if gap.positive?
        raw.each_with_index { |c, i| parts[i] ? c.inset(gap / 2.0) : raw[i] = nil }
        parts = share_out(solid, raw, pts)
      end
      extras = []
      cells = parts.each_with_index.map do |part, i|
        pieces = part ? shells(part.to_mesh(solid.soften)).filter_map { |m| finish(m) } : []
        next pieces.first if pieces.size < 2

        main = pieces.find { |m| inside?(m, pts[i]) } || pieces.max_by(&:volume)
        extras.concat(pieces.reject { |m| m.equal?(main) })
        main
      end
      Result.new(cells, extras, net.edges, net.walls, (total - volume).abs < volume * 1e-3)
    end

    # The part of the solid in each cell. The few cells where the direct way meets a tie, such as a corner of
    # the solid right on the edge of a cell, take the slow way.
    def share_out(solid, raw, pts)
      crust = Crust.new(solid)
      hard = []
      parts = raw.each_with_index.map do |c, i|
        next if c.nil? || c.empty?

        part = crust.inside(c)
        hard << i if part == :tie
        part == :tie ? nil : part
      end
      halve(Body.new(solid), hard, raw, pts, parts) if hard.any?
      parts
    end

    # Cuts the parts out of the solid plane by plane. Halving the cells again and again, and the solid with them,
    # means that each cell is only cut from the bit of the solid around it. Most bits are convex, which is quick.
    def halve(body, ids, raw, pts, out)
      return if ids.empty?

      lo, hi = Mesh.bounds_of(ids.flat_map { |i| raw[i].points })
      room = lo.distance(hi) * 0.01
      body = body.dup
      %i[x y z].each_with_index do |k, axis|
        n = [0.0, 0.0, 0.0]
        n[axis] = 1.0
        at = body.points.map { |p| p.public_send(k) }
        # Each cut costs time as well, so only where it takes enough away.
        few = at.size * SPARE
        body.cut(*n, hi.public_send(k) + room, nil) if at.count { |v| v > hi.public_send(k) + room } > few
        body.cut(*n.map(&:-@), room - lo.public_send(k), nil) if at.count { |v| v < lo.public_send(k) - room } > few
      end
      return if body.empty?

      bit = Mesh.new(body.points, body.faces)
      if (planes = convex_planes(bit)) && shells(bit).size == 1
        ids.each do |i|
          c = raw[i].dup
          c.trim(planes, pts[i])
          out[i] = Part.new(c.points, c.faces, c.labels, {}) unless c.empty?
        end
      elsif ids.size == 1
        raw[ids[0]].walls.each { |k, plane| body.cut(*plane, k) }
        out[ids[0]] = body.part unless body.empty?
      else
        axis = %i[x y z].max_by { |k| hi.public_send(k) - lo.public_send(k) }
        ids = ids.sort_by { |i| Poly.average(raw[i].points).public_send(axis) }
        ids.each_slice((ids.size + 1) / 2) { |half| halve(body, half, raw, pts, out) }
      end
    end

    # The parts of a mesh that hang together.
    def shells(mesh)
      up = (0...mesh.verts.size).to_a
      root = lambda do |i|
        i = up[i] = up[up[i]] while up[i] != i
        i
      end
      mesh.faces.each_index { |f| a = root.(mesh.faces[f][0]); mesh.loops(f).each { |l| l.each { |v| up[root.(v)] = a } } }
      groups = mesh.faces.each_index.group_by { |f| root.(mesh.faces[f][0]) }
      return [mesh] if groups.size == 1

      groups.each_value.map do |fs|
        holes = fs.each_with_index.filter_map { |f, k| [k, mesh.holes[f]] if mesh.holes[f] }.to_h
        mesh.rebuild(mesh.verts, fs.map { |f| mesh.faces[f] }, holes).compact
      end
    end

    # Adds up the angle every triangle covers, seen from the point: all round inside, nothing outside.
    def inside?(mesh, point)
      sum = 0.0
      mesh.triangles.each do |t|
        a, b, c = t.map { |i| mesh.verts[i] - point }
        la = a.length
        lb = b.length
        lc = c.length
        sum += Math.atan2(a.dot(b.cross(c)), (la * lb * lc) + (a.dot(b) * lc) + (b.dot(c) * la) + (c.dot(a) * lb))
      end
      sum.abs > Math::PI
    end

    # ---- the cells themselves ----------------------------------------------------

    # One Cell for every point, reaching no further than the box lo..hi. nil for a point that repeats an earlier one.
    def open_cells(pts, lo, hi)
      n = pts.size
      places = Places.new(SAME)
      first = pts.map { |p| known = places.points.size; places.number(p) == known } # not a repeat of an earlier point
      xs = pts.map(&:x)
      ys = pts.map(&:y)
      zs = pts.map(&:z)
      gx = xs.min
      gy = ys.min
      gz = zs.min
      spans = [xs.max - gx, ys.max - gy, zs.max - gz]
      size = [Math.cbrt(spans.inject(:*) / n), spans.max / n, SAME].max
      size *= 1.2 while spans.inject(1) { |a, s| a * ((s / size).floor + 1) } > 2 * n
      nx, ny, nz = spans.map { |s| (s / size).floor + 1 }
      buckets = Array.new(nx * ny * nz) { [] }
      home = Array.new(n) { |i| [((xs[i] - gx) / size).floor, ((ys[i] - gy) / size).floor, ((zs[i] - gz) / size).floor] }
      home.each_with_index { |(a, b, c), i| buckets[(((c * ny) + b) * nx) + a] << i if first[i] }
      far = [nx, ny, nz].max
      eps = [lo.distance(hi) * 1e-9, 1e-9].max
      Array.new(n) do |i|
        next unless first[i]

        cell = Cell.new(lo, hi, eps)
        x = xs[i]
        y = ys[i]
        z = zs[i]
        reach = cell.reach2(x, y, z)
        ring = 1
        while ring <= far + 1
          near = []
          look = lambda do |b|
            buckets[b].each do |k|
              next if k == i

              dx = xs[k] - x
              dy = ys[k] - y
              dz = zs[k] - z
              d2 = (dx * dx) + (dy * dy) + (dz * dz)
              near << [d2, k, dx, dy, dz] if d2 < 4 * reach
            end
          end
          shell(home[i], 0, nx, ny, nz, &look) if ring == 1 # the nearest two rounds together, so the best cuts come first
          shell(home[i], ring, nx, ny, nz, &look)
          near.sort!
          near.each do |d2, k, dx, dy, dz|
            break if d2 > 4 * reach

            l = Math.sqrt(d2)
            dx /= l
            dy /= l
            dz /= l
            next unless cell.cut(dx, dy, dz, (dx * x) + (dy * y) + (dz * z) + (l / 2), k)

            reach = cell.reach2(x, y, z)
          end
          break if cell.empty? || (ring * size)**2 >= 4 * reach

          ring += 1
        end
        cell
      end
    end

    # The buckets `ring` steps away from the one at `home`.
    def shell(home, ring, nx, ny, nz)
      a, b, c = home
      (c - ring).clamp(0, nz).upto([c + ring, nz - 1].min) do |k|
        (b - ring).clamp(0, ny).upto([b + ring, ny - 1].min) do |j|
          o = ((k * ny) + j) * nx
          if (k - c).abs == ring || (j - b).abs == ring
            (a - ring).clamp(0, nx).upto([a + ring, nx - 1].min) { |i| yield o + i }
          else
            yield o + a - ring if a >= ring
            yield o + a + ring if a + ring < nx
          end
        end
      end
    end

    # A convex body that planes cut pieces off. Faces run anticlockwise seen from outside; the label of a
    # face is the number given with the plane that made it.
    class Cell
      attr_reader :faces, :labels

      def initialize(lo, hi, eps)
        @eps = eps
        @x = [lo.x, hi.x, hi.x, lo.x] * 2
        @y = [lo.y, lo.y, hi.y, hi.y] * 2
        @z = ([lo.z] * 4) + ([hi.z] * 4)
        @faces = Solids::BOX
        @labels = [nil] * 6
        @walls = {} # label => [nx, ny, nz, c] of the planes that made a face
      end

      def empty? = @faces.empty?
      def points = @points ||= @x.each_index.map { |i| V3.new(@x[i], @y[i], @z[i]) }
      def to_mesh(soften = 0) = empty? ? nil : Mesh.new(points, @faces, soften: soften)
      def volume = empty? ? 0.0 : to_mesh.volume

      def reach2(x, y, z)
        best = 0.0
        i = @x.size
        while (i -= 1) >= 0
          dx = @x[i] - x
          dy = @y[i] - y
          dz = @z[i] - z
          d = (dx * dx) + (dy * dy) + (dz * dz)
          best = d if d > best
        end
        best
      end

      # Cuts with the planes of a container that come close enough.
      def trim(planes, point)
        x, y, z = point.to_a
        reach = Math.sqrt(reach2(x, y, z))
        planes.each do |nx, ny, nz, c|
          next if (nx * x) + (ny * y) + (nz * z) + reach <= c
          next unless cut(nx, ny, nz, c, nil, @eps * 100)
          return if empty?

          reach = Math.sqrt(reach2(x, y, z))
        end
      end

      # Moves the walls between cells inwards.
      def inset(by) = walls.each { |k, (x, y, z, c)| cut(x, y, z, c - by, k) }

      def initialize_copy(other)
        super
        @walls = @walls.dup
      end

      # The walls that are still there.
      def walls = @walls.slice(*@labels.compact)

      # Keeps the part where nx*x + ny*y + nz*z <= c. False when nothing changes.
      def cut(nx, ny, nz, c, label, eps = @eps)
        n = @x.size
        d = Array.new(n)
        out = within = false
        i = 0
        while i < n
          v = (nx * @x[i]) + (ny * @y[i]) + (nz * @z[i]) - c
          if v > eps then out = true
          elsif v < -eps then within = true
          else v = 0.0
          end
          d[i] = v
          i += 1
        end
        return false unless out

        @points = nil
        return clear unless within

        # Points that stay, renumbered.
        at = Array.new(n)
        xs = []
        ys = []
        zs = []
        on = []
        i = 0
        while i < n
          if d[i] <= 0
            on << d[i].zero?
            at[i] = xs.size
            xs << @x[i]
            ys << @y[i]
            zs << @z[i]
          end
          i += 1
        end
        kept = xs.size
        made = {}
        faces = []
        labels = []
        @faces.each_with_index do |f, k|
          ids = []
          next if f.all? { |v| d[v].zero? } # lies in the plane: the new face takes its place

          a = f[-1]
          f.each do |b|
            ids << (made[a < b ? (a * n) + b : (b * n) + a] ||= between(a, b, d, xs, ys, zs)) if d[a] * d[b] < 0
            ids << at[b] if at[b]
            a = b
          end
          next if ids.size < 3

          faces << ids
          labels << @labels[k]
        end
        close(rims(faces, on, kept), xs, ys, zs, V3.new(nx, ny, nz)).each do |l|
          faces << l
          labels << label
        end
        @walls[label] = [nx, ny, nz, c] if label
        @x = xs
        @y = ys
        @z = zs
        @faces = faces
        @labels = labels
        true
      end

      private

      def clear
        @x = []
        @y = []
        @z = []
        @faces = []
        @labels = []
        true
      end

      def between(a, b, d, xs, ys, zs)
        a, b = b, a if b < a
        t = d[a] / (d[a] - d[b])
        xs << (@x[a] + ((@x[b] - @x[a]) * t))
        ys << (@y[a] + ((@y[b] - @y[a]) * t))
        zs << (@z[a] + ((@z[b] - @z[a]) * t))
        xs.size - 1
      end

      # Sides in the cutting plane that have no face on their other side, as [from, to] round the new faces.
      # `on` tells which of the kept points lie in the plane; points from `kept` on were just made there.
      def rims(faces, on, kept)
        sides = {}
        faces.each do |f|
          a = f[-1]
          f.each do |b|
            sides[(a << 20) | b] = true if (a >= kept || on[a]) && (b >= kept || on[b])
            a = b
          end
        end
        sides.each_key.filter_map do |k|
          a = k >> 20
          b = k & 0xfffff
          [b, a] unless sides.key?((b << 20) | a)
        end
      end

      # The new faces, from their sides. A convex body gets one.
      def close(rim, *)
        follow = rim.to_h
        loops = []
        until follow.empty?
          l = [follow.keys.first]
          while (to = follow.delete(l[-1]))
            l << to
          end
          l.pop if l[0] == l[-1]
          loops << l if l.size > 2
        end
        loops
      end
    end

    # The same for any solid: its faces are kept as convex pieces, and a cut may give several new faces, with holes.
    class Body < Cell
      def initialize(mesh)
        @eps = [Fabrication.size_of(mesh) * 1e-6, 1e-4].min
        @x = mesh.verts.map(&:x)
        @y = mesh.verts.map(&:y)
        @z = mesh.verts.map(&:z)
        @faces = []
        @labels = []
        @walls = {}
        Pieces.of(mesh) do |piece, face|
          @faces << piece
          @labels << (-1 - face)
        end
      end

      def part = Pieces.join(points, @faces, @labels)

      private

      def close(rim, xs, ys, zs, normal)
        frame = Frame.from_normal(V3::O, normal)
        at = rim.flatten.uniq.to_h { |i| p = V3.new(xs[i], ys[i], zs[i]); [i, [p.dot(frame.x), p.dot(frame.y)]] }
        Fabrication.group(Fabrication.loops(rim, at), at).flat_map do |outer, inner|
          next [outer] if inner.empty? && Pieces.convex?(outer.map { |i| at[i] })

          ids = outer + inner.flatten
          Triangulate.polygon(outer.map { |i| at[i] }, inner.map { |l| l.map { |i| at[i] } }).map { |t| t.map { |i| ids[i] } }
        end
      end
    end

    # A solid whose faces know what is behind them: the number of a cell, or below 0 for a face of the container.
    Part = Struct.new(:points, :faces, :labels, :holes) do
      def to_mesh(soften = 0) = Mesh.new(points, faces, holes: holes, soften: soften).compact
      def volume = Mesh.new(points, faces, holes: holes).volume
    end

    # Faces as convex pieces, and back.
    module Pieces
      module_function

      def of(mesh)
        mesh.faces.each_with_index do |f, i|
          pts = mesh.points_of(f)
          whole = mesh.holes[i].nil? && convex?(Poly.to_2d(pts, Poly.frame(pts)))
          (whole ? [f] : mesh.face_triangles(f, mesh.holes[i])).each { |t| yield t, i }
        end
      end

      # Does an anticlockwise outline bulge outwards all round? Points on a straight side are fine.
      def convex?(poly)
        poly.each_index.all? do |i|
          ax, ay = poly[i - 2]
          bx, by = poly[i - 1]
          cx, cy = poly[i]
          ux = bx - ax
          uy = by - ay
          vx = cx - bx
          vy = cy - by
          (ux * vy) - (uy * vx) >= -1e-9 * (((ux * ux) + (uy * uy)) + ((vx * vx) + (vy * vy)))
        end
      end

      # Puts pieces with the same label together again. more: [[outline, holes, label], ...], whole faces to add.
      def join(points, pieces, labels, more = [])
        n = points.size
        found = pieces.each_index.group_by { |i| labels[i] }.flat_map do |label, list|
          own = list.map { |i| pieces[i] }
          next [[own[0], [], label]] if own.size == 1

          big = own.map { |l| l.map { |v| points[v] } }.max_by { |l| Poly.area_vector(l).length2 }
          whole = outlines(points, Fabrication.open_edges(n, own), Poly.frame(big))
          whole = own.map { |l| [l, []] } if whole.any? { |l, _| l.size < 3 }
          whole.map { |outer, inner| [outer, inner, label] }
        end
        found.concat(more)
        # A point that only two faces use lies in the middle of a straight side.
        uses = Hash.new(0)
        found.each { |outer, inner,| [outer, *inner].each { |l| l.each { |v| uses[v] += 1 } } }
        short = ->(l) { l.reject { |v| uses[v] == 2 } }
        holes = found.each_with_index.filter_map { |(_, inner, _), i| [i, inner.map(&short)] unless inner.empty? }.to_h
        Part.new(points, found.map { |outer,| short.(outer) }, found.map(&:last), holes)
      end

      # Sides [from, to] as [[outline, holes], ...], flat on a plane.
      def outlines(points, sides, frame)
        ids = sides.flatten.uniq
        at = ids.zip(Poly.to_2d(ids.map { |i| points[i] }, frame)).to_h
        Fabrication.group(Fabrication.loops(sides, at), at)
      end
    end

    # The faces of a solid, ready to find the part of the solid inside a convex cell. The faces are clipped by the
    # walls of the cell. A wall is then closed by the sides left on it and by the bits of its own edges that lie
    # inside the solid. Points are known by what they lie on, never by where they are, so that all faces agree.
    class Crust
      def initialize(mesh)
        @verts = mesh.verts
        @tol = [Fabrication.size_of(mesh) * 1e-7, 1e-4].min
        @pieces = []
        Pieces.of(mesh) do |ids, face|
          pts = ids.map { |i| @verts[i] }
          @pieces << [ids, -1 - face, *Mesh.bounds_of(pts), Poly.area_vector(pts)]
        end
        lo, hi = mesh.bounds
        size = hi - lo
        @lo = lo
        @step = [Math.cbrt(size.x * size.y * size.z / @pieces.size), [size.x, size.y, size.z].max / 40].max
        @grid = {}
        @pieces.each_with_index { |(_, _, a, b), i| spots(a, b) { |k| (@grid[k] ||= []) << i } }
      end

      # A Part, nil when nothing is left, or :tie.
      def inside(cell)
        @cell = cell
        @walls = cell.walls
        @points = []
        @ids = {}
        @off = {}
        lo, hi = Mesh.bounds_of(cell.points)
        near = {}
        spots(lo, hi) { |k| @grid[k]&.each { |i| near[i] = true unless near.key?(i) || apart?(i, lo, hi) } }
        faces = []
        labels = []
        @rims = Hash.new { |h, k| h[k] = [] }
        @ends = {}
        @hits = Hash.new { |h, k| h[k] = [] }
        near.each_key do |i|
          loop_ = clip(i) or next
          faces << loop_.map(&:first)
          labels << @pieces[i][1]
        end
        return :tie unless close_edges(faces.empty?)
        return nil if faces.empty? && @rims.empty?

        more = @rims.flat_map do |k, sides|
          x, y, z, = @walls[k]
          Pieces.outlines(@points, sides, Frame.from_normal(V3::O, V3.new(x, y, z))).map { |outer, inner| [outer, inner, k] }
        end
        return :tie unless Fabrication.open_edges(@points.size, faces + more.flat_map { |outer, inner,| [outer, *inner] }).empty?

        Pieces.join(@points, faces, labels, more)
      end

      private

      def apart?(i, lo, hi)
        _, _, a, b = @pieces[i]
        a.x > hi.x || b.x < lo.x || a.y > hi.y || b.y < lo.y || a.z > hi.z || b.z < lo.z
      end

      def spots(a, b)
        x, y, z = %i[x y z].map { |k| ((a.public_send(k) - @lo.public_send(k)) / @step).floor..((b.public_send(k) - @lo.public_send(k)) / @step).floor }
        x.each { |i| y.each { |j| z.each { |k| yield (((k * 1000) + j) * 1000) + i } } }
      end

      def point(key)
        @ids[key] ||= begin
          @points << yield
          @points.size - 1
        end
      end

      # The part of a piece inside the cell, as [[point, what the side after it lies on], ...]. A side lies on an
      # edge of the solid, given as [a, b], or on a wall.
      def clip(i)
        ids, = @pieces[i]
        loop_ = ids.each_with_index.map do |v, k|
          w = ids[(k + 1) % ids.size]
          [point(v) { @verts[v] }, v < w ? [v, w] : [w, v]]
        end
        @walls.each do |wall, (x, y, z, c)|
          far = (@off[wall] ||= {})
          ds = loop_.map { |v,| far[v] ||= (p = @points[v]; (x * p.x) + (y * p.y) + (z * p.z) - c + @tol) }
          next if ds.all?(&:negative?)
          return nil if ds.none?(&:negative?)

          out = []
          loop_.each_with_index do |(v, on), k|
            m = (k + 1) % loop_.size
            a = ds[k]
            b = ds[m]
            out << [v, on] if a.negative?
            next if a.negative? == b.negative?

            id = cross(i, v, loop_[m][0], a, b, on, wall)
            out << [id, a.negative? ? wall : on]
          end
          loop_ = out
        end
        return nil if loop_.size < 3

        loop_.each_with_index do |(v, on), k|
          @rims[on] << [loop_[(k + 1) % loop_.size][0], v] unless on.is_a?(Array)
          @ends[v]&.then { |pair, piece| @hits[pair] << [v, piece] }
        end
        loop_
      end

      # Where the side from p to q goes through a wall.
      def cross(i, p, q, a, b, on, wall)
        if on.is_a?(Array)
          return point([*on, wall]) do
            x, y, z, c = @walls[wall]
            s, t = on.map { |v| @verts[v] }
            ds, dt = [s, t].map { |v| (x * v.x) + (y * v.y) + (z * v.z) - c }
            s.lerp(t, (ds / (ds - dt)).clamp(0.0, 1.0))
          end
        end
        pair = on < wall ? [on, wall] : [wall, on]
        point([:edge, i, *pair]) do
          @ends[@points.size] = [pair, i]
          @points[p].lerp(@points[q], ((a - @tol) / (a - b)).clamp(0.0, 1.0))
        end
      end

      # Adds the bits of the cell's own edges that lie inside the solid to the walls on both sides. false for a tie.
      def close_edges(bare)
        sides = {}
        @cell.faces.each_with_index { |f, k| f.each_with_index { |b, i| sides[[f[i - 1], b]] = @cell.labels[k] } }
        corners = {}
        links = Hash.new { |h, k| h[k] = [] }
        cuts = {}
        found = 0
        sides.each do |(a, b), k|
          next if a > b

          l = sides[[b, a]]
          hits = k && l ? @hits.fetch([k, l].minmax, []) : []
          if hits.empty?
            links[a] << b
            links[b] << a
            next
          end
          found += hits.size
          from = @cell.points[a]
          way = @cell.points[b] - from
          hits = hits.sort_by { |id,| (@points[id] - from).dot(way) }
          leaves = hits.map { |_, i| @pieces[i][4].dot(way).positive? }
          return false if leaves.each_cons(2).any? { |s, t| s == t }
          return false unless mark(corners, a, leaves[0]) && mark(corners, b, !leaves[-1])

          cuts[[a, b]] = hits.map(&:first)
        end
        return false if found < @hits.sum { |_, l| l.size } # on an edge that this cell does not have

        corners[0] = holds?(@cell.points[0]) if corners.empty?
        queue = corners.keys
        while (a = queue.pop)
          links[a].each do |b|
            queue << b unless corners.key?(b)
            return false unless mark(corners, b, corners[a])
          end
        end
        return true if bare && corners[0] == false && @hits.empty?

        sides.each do |(a, b), k|
          next if a > b

          stops = [*(corner(a) if corners[a]), *cuts[[a, b]], *(corner(b) if corners[b])]
          stops.each_slice(2) do |p, q|
            l = sides[[b, a]]
            @rims[k] << [p, q] if k
            @rims[l] << [q, p] if l
          end
        end
        true
      end

      def mark(corners, i, state)
        return corners[i] == state if corners.key?(i)

        corners[i] = state
        true
      end

      def corner(i) = point([:corner, i]) { @cell.points[i] }

      # Counts the faces above a point.
      def holds?(p)
        up = 0
        @top ||= @verts.map(&:z).max
        seen = {}
        spots(p, V3.new(p.x, p.y, [@top, p.z].max)) do |k|
          @grid[k]&.each do |i|
            next if seen[i]

            seen[i] = true
            ids, _, a, b, n = @pieces[i]
            next if n.z.zero? || p.x < a.x || p.x > b.x || p.y < a.y || p.y > b.y || b.z < p.z

            flat = ids.map { |v| [@verts[v].x, @verts[v].y] }
            up += 1 if Poly.inside_2d?(flat, p.x, p.y) && (@verts[ids[0]] - p).dot(n) * n.z > 0
          end
        end
        up.odd?
      end
    end

    # Collects the walls between cells and the lines where they meet, each of them once.
    class Net
      attr_reader :walls

      def initialize
        @places = Places.new(0.01)
        @lines = {}
        @walls = []
      end

      # labels: for every face the number of the cell behind it, or nil on the outside.
      def add(cell, verts, faces, labels, holes = {})
        ids = {}
        sides = {}
        faces.each_with_index do |f, k|
          wall_of(f.map { |v| verts[v] }) if labels[k] && labels[k] > cell
          [f, *holes[k]].each { |l| l.each_with_index { |b, i| a = l[i - 1]; (sides[a < b ? [a, b] : [b, a]] ||= []) << k } }
        end
        wall = ->(k) { labels[k] && labels[k] >= 0 }
        normals = {}
        normal = ->(k) { normals[k] ||= Poly.area_vector(faces[k].map { |v| verts[v] }).normalize }
        sides.each do |(a, b), (f, g)|
          next if g && !(wall.(f) || wall.(g)) && normal.(f).dot(normal.(g)) > SHARP

          a = ids[a] ||= @places.number(verts[a])
          b = ids[b] ||= @places.number(verts[b])
          @lines[a < b ? [a, b] : [b, a]] = true if a != b
        end
      end

      def edges = @lines.keys.map { |a, b| Curve.new([@places.points[a], @places.points[b]]) }

      private

      def wall_of(points)
        pts = Poly.clean_loop(points)
        @walls << Curve.new(pts, closed: true) if pts.size > 2 && Poly.area_vector(pts).length > 1e-3
      end
    end

    # Gives points in the same place the same number.
    class Places
      attr_reader :points

      def initialize(near)
        @near = near
        @points = []
        @grid = {}
      end

      def number(p)
        size = @near * 16
        xs, ys, zs = p.to_a.map { |v| ((v - @near) / size).floor..((v + @near) / size).floor }
        xs.each do |i|
          ys.each do |j|
            zs.each do |k|
              found = @grid[[i, j, k]]&.find { |v| @points[v].near?(p, @near) }
              return found if found
            end
          end
        end
        (@grid[p.to_a.map { |v| (v / size).floor }] ||= []) << @points.size
        @points << p
        @points.size - 1
      end
    end
  end
end
