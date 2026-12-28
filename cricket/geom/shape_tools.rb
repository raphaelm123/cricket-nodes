# frozen_string_literal: true

module Cricket
  # Flat faces from outlines, slanting, and finding where shapes meet or run into each other.
  module ShapeTools
    module_function

    # Slides everything along `direction`, `slope` mm for every mm of height above the plane.
    def slant(plane, direction, slope)
      n = plane.z
      way = direction - (n * direction.dot(n))
      raise CricketError, 'The direction points straight out of the plane, so nothing can lean that way. Give a direction along the plane' if way.length < 1e-6 * [direction.length, 1e-6].max

      by = way.normalize * slope
      Xform.new([V3::X + (by * n.x), V3::Y + (by * n.y), V3::Z + (by * n.z), by * -plane.origin.dot(n)])
    end

    # Leaning over makes some edges between the faces of a round shape sharper. They have to stay hidden.
    def lean(geometry, xform)
      made = geometry.transform(xform)
      return made unless made.is_a?(Mesh) && made.soften.positive?

      hidden = 0.0
      seen = 180.0
      half = geometry.half_edges || {}
      n = geometry.verts.size
      half.each do |k, f|
        a, b = k.divmod(n)
        next if a > b || (g = half[(b * n) + a]).nil?

        after = turn(made, f, g)
        turn(geometry, f, g) < geometry.soften ? hidden = [hidden, after].max : seen = [seen, after].min
      end
      hidden < made.soften || hidden >= seen ? made : made.with(soften: [hidden + 1, (hidden + seen) / 2].min)
    end

    def turn(mesh, f, g)
      a = mesh.face_normal(f)
      b = mesh.face_normal(g)
      Math.atan2(a.cross(b).length, a.dot(b)) * 180 / Math::PI
    end

    # ---- flat faces ------------------------------------------------------------------------------

    # Sorts closed flat curves into faces with holes.
    class Outlines
      FIT = 0.01 # mm; outlines closer than this touch
      FLAT = 0.02
      MOST = 60_000

      Loop = Struct.new(:name, :points, :normal, :area, :hole, :smooth, :flat, :box, :around, :role, :within)

      attr_reader :notes

      def initialize(curves, holes)
        count = (curves + holes).sum { |c| c.points.size }
        raise CricketError, "The curves have #{count} points in all. Use at most #{MOST}" if count > MOST

        @notes = []
        @loops = curves.each_with_index.map { |c, i| read(c, "Curve #{i + 1}", false) } + holes.each_with_index.map { |c, i| read(c, "Hole #{i + 1}", true) }
      end

      # One mesh for each face, in the order of the curves.
      def faces
        made = planes.flat_map { |list, normal| sort(list, normal) }
        order = {}.compare_by_identity
        @loops.each_with_index { |l, i| order[l] = i }
        made.sort_by { |l, _| order[l] }.flat_map(&:last)
      end

      private

      def read(curve, name, hole)
        pts = curve.points
        raise CricketError, "#{name} has a point that is not a real place" unless pts.all?(&:finite?)
        raise CricketError, "#{name} is open. Close it first with Close curve, or connect loose lines with Join curves" unless curve.closed || (pts.size > 3 && pts[0].distance(pts[-1]) < FIT)

        pts = Poly.clean_loop(pts)
        v = pts.size < 3 ? V3::O : Poly.area_vector(pts)
        raise CricketError, "#{name} encloses no area, or crosses itself" if v.length < 1e-6

        n = v.normalize
        heights = pts.map { |p| (p - pts[0]).dot(n) }
        off = heights.max - heights.min
        lo, hi = Mesh.bounds_of(pts)
        if off > [FLAT, lo.distance(hi) * 1e-6].max
          raise CricketError, "#{name} is not flat: it goes #{off < 1 ? off.round(2) : off.round} mm up and down. Use Flatten curve first, or Smallest surface to fill a bent outline"
        end

        Loop.new(name, pts, n, v.length, hole, curve.smooth)
      end

      # [curves, the way their faces look] for every plane that has any. The largest curve says where the plane is.
      def planes
        found = []
        near = Hash.new { |h, k| h[k] = [] }
        @loops.sort_by { |l| -l.area }.each do |l|
          cell = l.normal.to_a.map { |v| (v.abs * 50).floor }
          home = [-1, 0, 1].product([-1, 0, 1], [-1, 0, 1]).lazy.filter_map { |d| near.fetch(cell.zip(d).map(&:sum), nil)&.find { |g| on?(l, g) } }.first
          next home[0] << l if home

          found << (group = [[l], facing(l.normal), l.points[0]])
          near[cell] << group
        end
        found
      end

      def on?(loop, group)
        n = group[1]
        d = group[2].dot(n)
        slack = [FLAT, loop.points[0].distance(group[2]) * 1e-6].max
        loop.points.all? { |p| (p.dot(n) - d).abs <= slack }
      end

      # Up where it can, else towards y, else towards x: whatever way the curve was drawn.
      def facing(n)
        lead = [n.z, n.y, n.x].find { |v| v.abs > 1e-4 }
        lead.negative? ? n * -1 : n
      end

      # [[outer loop, its meshes], ...]
      def sort(loops, normal)
        frame = Frame.from_normal(loops[0].points[0], normal)
        loops.each { |l| lay(l, frame) }
        loops = compare(loops)
        loops.each { |l| give_role(l) }
        loops.select { |l| l.role == :face }.map do |l|
          holes = loops.select { |h| h.role == :hole && h.within.equal?(l) }
          [l, fill(l, holes, frame)]
        end
      end

      def lay(loop, frame)
        points = loop.points.map do |p|
          h = (p - frame.origin).dot(frame.z)
          h.abs < 1e-6 ? p : p - (frame.z * h)
        end
        loop.flat = Poly.to_2d(points, frame)
        turned = Poly.area_2d(loop.flat).negative?
        loop.points = turned ? points.reverse : points
        loop.flat = loop.flat.reverse if turned
        loop.box = [*loop.flat.map(&:first).minmax, *loop.flat.map(&:last).minmax]
        loop.around = []
        check_simple(loop)
      end

      def check_simple(loop)
        f = loop.flat
        back = f.each_index.any? do |i|
          a = f[i - 2]
          b = f[i - 1]
          c = f[i]
          ux = b[0] - a[0]
          uy = b[1] - a[1]
          vx = c[0] - b[0]
          vy = c[1] - b[1]
          ((ux * vx) + (uy * vy)).negative? && ((ux * vy) - (uy * vx)).abs < 1e-9 * (Math.hypot(ux, uy) * Math.hypot(vx, vy))
        end
        return unless back || Intersect.crossings(Intersect.segments_of(f, true), closed: true).any?

        raise CricketError, "#{loop.name} crosses or touches itself. Split it into separate outlines"
      end

      # Notes for every loop which others lie around it, and which it touches. Gives the loops without doubles.
      def compare(loops)
        @touching = {}.compare_by_identity
        gone = {}.compare_by_identity
        order = loops.sort_by { |l| l.box[0] }
        order.each_with_index do |a, i|
          ((i + 1)...order.size).each do |k|
            b = order[k]
            break if b.box[0] > a.box[1] + FIT
            next if gone[a] || gone[b] || b.box[2] > a.box[3] + FIT || a.box[2] > b.box[3] + FIT

            one = sides(a, b)
            two = sides(b, a)
            if (one[:in] && one[:out]) || (two[:in] && two[:out])
              raise CricketError, "#{[a, b].map(&:name).sort.join(' and ')} cross each other. Combine outlines can join or subtract them first"
            elsif !one[:in] && !one[:out]
              keep, drop = [a, b].sort_by { |l| @loops.index { |m| m.equal?(l) } }
              @notes << "#{drop.name} is the same as #{keep.name[0].downcase}#{keep.name[1..]}, so it counts once" unless keep.hole != drop.hole
              keep.hole ||= drop.hole
              gone[drop] = true
            else
              a.around << b if one[:in]
              b.around << a if two[:in]
              ((@touching[a] ||= []) << b) && ((@touching[b] ||= []) << a) if one[:on] || two[:on]
            end
          end
        end
        loops.reject { |l| gone[l] }.each { |l| l.around.reject! { |o| gone[o] } }
      end

      # Which parts of the outline of a lie inside, outside and on the outline of b.
      def sides(a, b)
        x0, x1, y0, y1 = a.box
        rims = b.flat.each_index.filter_map do |i|
          p = b.flat[i - 1]
          q = b.flat[i]
          [p, q] unless [p[0], q[0]].min > x1 + FIT || [p[0], q[0]].max < x0 - FIT || [p[1], q[1]].min > y1 + FIT || [p[1], q[1]].max < y0 - FIT
        end
        found = {}
        far = nil
        a.flat.each_index do |i|
          p = a.flat[i - 1]
          q = a.flat[i]
          lx, hx = [p[0], q[0]].minmax
          ly, hy = [p[1], q[1]].minmax
          near = rims.reject { |c, d| (c[0] > hx + FIT && d[0] > hx + FIT) || (c[0] < lx - FIT && d[0] < lx - FIT) || (c[1] > hy + FIT && d[1] > hy + FIT) || (c[1] < ly - FIT && d[1] < ly - FIT) }
          if near.empty? # the same side as the piece before it, as nothing lies between
            far = Poly.inside_2d?(b.flat, *q) ? :in : :out if far.nil?
            next found[far] = true
          end
          far = nil
          stops(p, q, near).each_cons(2) do |s, t|
            next if (t - s) * Math.hypot(q[0] - p[0], q[1] - p[1]) < FIT

            m = (s + t) / 2
            x = p[0] + ((q[0] - p[0]) * m)
            y = p[1] + ((q[1] - p[1]) * m)
            side = if near.any? { |c, d| Poly.distance_2d([c, d], x, y) <= FIT } then :on
                   else Poly.inside_2d?(b.flat, x, y) ? :in : :out
                   end
            found[side] = true
          end
          found[:on] ||= near.any? { |c, d| touch?(p, q, c, d) }
        end
        found
      end

      def touch?(p, q, c, d)
        Poly.segments_cross?(p, q, c, d) || Poly.distance_2d([p, q], *c) <= FIT || Poly.distance_2d([p, q], *d) <= FIT ||
          Poly.distance_2d([c, d], *p) <= FIT || Poly.distance_2d([c, d], *q) <= FIT
      end

      def stops(p, q, near)
        dx = q[0] - p[0]
        dy = q[1] - p[1]
        l = (dx * dx) + (dy * dy)
        list = [0.0, 1.0]
        near.each do |c, d|
          hit = Intersect.segments(p, q, c, d)
          list << hit[0] if hit
          [c, d].each { |r| list << ((((r[0] - p[0]) * dx) + ((r[1] - p[1]) * dy)) / l).clamp(0.0, 1.0) }
        end
        list.sort
      end

      # A curve in a face is a hole, and a curve in a hole is a face again. The largest have to come first.
      def give_role(loop)
        home = loop.around.reject { |o| o.role == :none }.min_by(&:area)
        loop.within = home
        loop.role = if home&.role == :face then :hole
                    elsif loop.hole then :none
                    else :face
                    end
        @notes << "#{loop.name} lies in no face, so it cuts nothing" if loop.role == :none
      end

      def fill(outer, holes, frame)
        soften = [outer, *holes].any?(&:smooth) ? 30 : 0
        touching = holes.any? { |h| @touching[h]&.any? { |o| o.equal?(outer) || holes.any? { |k| k.equal?(o) } } }
        return [Outlines.face(outer.points, holes.map(&:points), soften)] unless touching

        curves = [outer, *holes].map { |l| Curve.new(l.points, closed: true, smooth: l.smooth) }
        made = Fabrication.combine([curves[0]], [], curves[1..], [], 'difference').map { |o, hs| Outlines.face(turn(o.points, frame.z), hs.map { |h| turn(h.points, frame.z) }, soften) }
        @notes << "The holes leave nothing of #{outer.name[0].downcase}#{outer.name[1..]}" if made.empty?
        made
      end

      def turn(points, normal) = Poly.area_vector(points).dot(normal).negative? ? points.reverse : points

      # All loops given anticlockwise. Holes run the other way round in a mesh.
      def self.face(outer, holes, soften)
        n = outer.size
        rows = holes.map { |h| Array.new(h.size) { |i| n + i }.reverse.tap { n += h.size } }
        Mesh.new(outer + holes.flatten(1), [(0...outer.size).to_a], holes: rows.empty? ? nil : { 0 => rows }, soften: soften)
      end
    end

    # ---- where two triangles meet ------------------------------------------------------------------

    # The triangles of a mesh in boxes in boxes. Copies of a shape share one.
    class Tree
      LEAF = 6
      Node = Struct.new(:id, :mid, :half, :kids, :tris)

      attr_reader :verts, :tris, :root

      # Only what comes near `box`, when there is one.
      def initialize(mesh, box = nil)
        @verts = mesh.verts
        @tris = mesh.triangles
        @lows = []
        @highs = []
        @tris = @tris.select do |t|
          lo, hi = Mesh.bounds_of(t.map { |k| @verts[k] })
          next false if box && SolidCut.apart?([lo, hi], box)

          @lows << lo
          @highs << hi
        end
        @count = 0
        @root = @tris.empty? ? nil : node((0...@tris.size).to_a)
      end

      private

      def node(list)
        ls = @lows.values_at(*list)
        hs = @highs.values_at(*list)
        lo = V3.new(ls.map(&:x).min, ls.map(&:y).min, ls.map(&:z).min)
        hi = V3.new(hs.map(&:x).max, hs.map(&:y).max, hs.map(&:z).max)
        id = @count
        @count += 1
        size = hi - lo
        kids = halves(list, %i[x y z].max_by { |k| size.public_send(k) }) if list.size > LEAF
        Node.new(id, (lo + hi) * 0.5, size * 0.5, kids&.map { |l| node(l) }, kids ? nil : list)
      end

      def halves(list, axis)
        at = list.to_h { |k| [k, @lows[k].public_send(axis) + @highs[k].public_send(axis)] }
        middle = at.each_value.sum / list.size
        one, two = list.partition { |k| at[k] < middle }
        few = list.size / 8
        one.size <= few || two.size <= few ? list.sort_by { |k| at[k] }.each_slice((list.size + 1) / 2).to_a : [one, two]
      end
    end

    # A tree of triangles where it stands. Only what somebody looks at is worked out.
    class Placed
      attr_reader :tree

      def initialize(tree, xform = nil)
        @tree = tree
        @xform = xform
        @turned = xform&.determinant&.negative?
        @boxes = []
        @tris = []
      end

      def box(node)
        @boxes[node.id] ||= begin
          m = node.mid
          h = node.half
          if @xform
            m = @xform.point(m)
            x, y, z = @xform.x, @xform.y, @xform.z
            h = V3.new((x.x.abs * h.x) + (y.x.abs * h.y) + (z.x.abs * h.z), (x.y.abs * h.x) + (y.y.abs * h.y) + (z.y.abs * h.z),
                       (x.z.abs * h.x) + (y.z.abs * h.y) + (z.z.abs * h.z))
          end
          [m - h, m + h]
        end
      end

      # false for one without area.
      def tri(k)
        t = @tris[k]
        return t unless t.nil?

        a, b, c = @tree.tris[k].map { |v| @xform ? @xform.point(@tree.verts[v]) : @tree.verts[v] }
        b, c = c, b if @turned
        n = (b - a).cross(c - a)
        l = n.length
        @tris[k] = if l < 1e-9 then false
                   else SolidCut::Skin::Tri.new(a, b, c, n /= l, n.dot(a), *Mesh.bounds_of([a, b, c]))
                   end
      end

      def near(lo, hi)
        out = []
        return out unless @tree.root

        around = [lo, hi]
        todo = [@tree.root]
        while (n = todo.pop)
          next if SolidCut.apart?(box(n), around, 0.0)
          next todo.concat(n.kids) if n.kids

          n.tris.each { |k| t = tri(k) and !SolidCut.apart?([t.lo, t.hi], around, 0.0) && out << t }
        end
        out
      end

      # Every two triangles whose boxes are no further apart than `by`, more or less the nearest first.
      def pairs(other, by)
        return unless @tree.root && other.tree.root

        todo = [[@tree.root, other.tree.root]]
        while (m, n = todo.pop)
          if m.kids.nil? && n.kids.nil?
            m.tris.each do |j|
              t = tri(j) or next
              at = [t.lo, t.hi]
              n.tris.each { |k| u = other.tri(k) and !SolidCut.apart?(at, [u.lo, u.hi], by) && yield(t, u) }
            end
            next
          end
          first = n.kids.nil? || (m.kids && m.half.length2 >= n.half.length2)
          twos = first ? m.kids.map { |k| [k, n] } : n.kids.map { |k| [m, k] }
          twos = twos.filter_map { |x, y| d = ShapeTools.apart(box(x), other.box(y)); [d, x, y] if d <= by }
          twos.reverse! if twos.size == 2 && twos[0][0] < twos[1][0]
          twos.each { |_, x, y| todo << [x, y] }
        end
      end
    end

    # How far apart two boxes are.
    def apart(p, q)
      x = [q[0].x - p[1].x, p[0].x - q[1].x, 0.0].max
      y = [q[0].y - p[1].y, p[0].y - q[1].y, 0.0].max
      z = [q[0].z - p[1].z, p[0].z - q[1].z, 0.0].max
      Math.sqrt((x * x) + (y * y) + (z * z))
    end

    def grown(box, by) = [box[0] - V3.new(by, by, by), box[1] + V3.new(by, by, by)]

    def common(p, q)
      [V3.new([p[0].x, q[0].x].max, [p[0].y, q[0].y].max, [p[0].z, q[0].z].max), V3.new([p[1].x, q[1].x].min, [p[1].y, q[1].y].min, [p[1].z, q[1].z].min)]
    end

    # The piece of line two triangles share, as [from, to]; :level when they lie in one plane; or nil.
    def shared(t, u, eps)
      one = heights(t, u.n, u.d, eps) or return
      two = heights(u, t.n, t.d, eps) or return
      return :level if one.all?(&:zero?) || two.all?(&:zero?)

      line = t.n.cross(u.n)
      l = line.length
      return if l < 1e-9

      line /= l
      a, b = ends(t, one, line)
      c, d = ends(u, two, line)
      return unless b && d

      from = a[0] >= c[0] ? a : c
      to = b[0] <= d[0] ? b : d
      [from[1], to[1]] if to[0] - from[0] > eps
    end

    def heights(t, n, d, eps)
      a = n.dot(t.a) - d
      b = n.dot(t.b) - d
      c = n.dot(t.c) - d
      a = 0.0 if a.abs < eps
      b = 0.0 if b.abs < eps
      c = 0.0 if c.abs < eps
      return if (a > 0 && b > 0 && c > 0) || (a < 0 && b < 0 && c < 0)

      [a, b, c]
    end

    # Where a triangle goes through a plane, given the height of its corners above it.
    def ends(t, s, line)
      p = [t.a, t.b, t.c]
      out = []
      3.times do |i|
        out << p[i] if s[i].zero?
        next unless s[i - 1] * s[i] < 0

        # Always from the same end, so that the triangle on the other side of the edge finds the same point.
        g, h = (p[i - 1].to_a <=> p[i].to_a).positive? ? [i, i - 1] : [i - 1, i]
        out << p[g].lerp(p[h], s[g] / (s[g] - s[h]))
      end
      return if out.size < 2

      out.map { |q| [q.dot(line), q] }.minmax_by(&:first)
    end

    # Which ways a surface goes from a place on a line, square to that line.
    def rays(tris, m, line, step, slack)
      tris.flat_map do |t|
        next [] if (t.n.dot(m) - t.d).abs > slack || t.n.dot(line).abs > 0.01 || !SolidCut.within?(m, t, slack)

        w = t.n.cross(line).normalize
        [w, w * -1].select { |r| SolidCut.within?(m + (r * step), t, 0.0) }
      end
    end

    # ---- lines where shapes meet -------------------------------------------------------------------

    module Meet
      EPS = 1e-4 # mm
      WELD = 1e-3
      SHORT = 0.03 # SketchUp cannot hold shorter edges
      STRAIGHT = 1e-3
      MOST = 400_000

      module_function

      # [curves, do the two lie exactly on each other somewhere?]
      def lines(a, b)
        raise CricketError, "These shapes have too many faces (#{a.faces.size + b.faces.size}). Use Simplify mesh first" if a.faces.size + b.faces.size > MOST
        return [[], false] if a.faces.empty? || b.faces.empty?

        box = ShapeTools.common(a.bounds, b.bounds)
        return [[], false] if box[0].x > box[1].x + EPS || box[0].y > box[1].y + EPS || box[0].z > box[1].z + EPS

        box = ShapeTools.grown(box, WELD)
        one = Placed.new(Tree.new(a, box))
        two = Placed.new(Tree.new(b, box))
        level = false
        found = []
        one.pairs(two, EPS) do |t, u|
          piece = ShapeTools.shared(t, u, EPS) or next
          next found << piece unless piece == :level

          level = true
          found.concat(rims(t, u)).concat(rims(u, t))
        end
        verts, pieces = divide(found)
        pieces = pieces.reject { |i, j| alike?(one, two, verts[i], verts[j]) } if level
        smooth = a.soften.positive? || b.soften.positive?
        [chains(verts, pieces).filter_map { |ids, closed| tidy(ids.map { |i| verts[i] }, closed, smooth) }.sort_by { |c| -c.length }, level]
      end

      # The parts of the sides of t that lie on u, in the same plane.
      def rims(t, u)
        ways = SolidCut.sides(u)
        [[t.a, t.b], [t.b, t.c], [t.c, t.a]].filter_map do |p, q|
          from = 0.0
          to = 1.0
          ways.each do |k, d|
            s = k.dot(p) - d
            e = k.dot(q) - d
            next if s <= EPS && e <= EPS
            break from = 2.0 if s > EPS && e > EPS

            x = (s / (s - e)).clamp(0.0, 1.0)
            s > e ? from = [from, x].max : to = [to, x].min
          end
          [p.lerp(q, from), p.lerp(q, to)] if (to - from) * p.distance(q) > WELD
        end
      end

      # Pieces that overlap or end on each other are divided there, and doubles go: [points, [[from, to], ...]]
      def divide(found)
        verts = []
        add = SolidCut.collector(verts, WELD)
        pairs = found.map { |l| l.map(&add) }.reject { |i, j| i == j }.uniq(&:sort)
        cut = SolidCut.share_points(verts, pairs.map { |l| [nil, [l], true] })
        [verts, cut.each_with_index.flat_map { |(_, ls, _), k| ls[0][0..ls[0].index(pairs[k][0])].each_cons(2).to_a }.uniq(&:sort)]
      end

      # Do both surfaces go on from this piece in the same directions? Then they lie on each other and nothing begins here.
      def alike?(one, two, p, q)
        m = p.lerp(q, 0.5)
        line = (q - p).normalize
        box = ShapeTools.grown([m, m], WELD)
        r, s = [one, two].map { |k| ShapeTools.rays(k.near(*box), m, line, 0.01, WELD) }
        r.all? { |v| s.any? { |w| v.dot(w) > 0.99999 } } && s.all? { |v| r.any? { |w| v.dot(w) > 0.99999 } }
      end

      # Strings pieces together. Where more than two come together, the straightest go on into each other.
      def chains(verts, pieces)
        at = Hash.new { |h, k| h[k] = [] }
        pieces.each_with_index { |l, k| l.each { |v| at[v] << k } }
        follow = {}
        at.each do |v, list|
          ways = list.to_h { |k| [k, (verts[pieces[k].find { |w| w != v }] - verts[v]).normalize] }
          list.combination(2).sort_by { |j, k| ways[j].dot(ways[k]) }.each do |j, k|
            next if follow[[v, j]] || follow[[v, k]]

            follow[[v, j]] = k
            follow[[v, k]] = j
          end
        end
        used = {}
        walk = lambda do |v, k|
          ids = [v]
          while k && !used[k]
            used[k] = true
            v = pieces[k].find { |w| w != v }
            ids << v
            k = follow[[v, k]]
          end
          ids
        end
        open = at.flat_map { |v, list| list.reject { |k| follow[[v, k]] }.map { |k| [v, k] } }
        out = open.filter_map { |v, k| [walk.(v, k), false] unless used[k] }
        pieces.each_with_index { |(v, _), k| out << [walk.(v, k)[0..-2], true] unless used[k] }
        out
      end

      # Without the points that only come from how the faces are divided.
      def tidy(pts, closed, smooth)
        pts = pts.rotate(pts.each_index.max_by { |i| bend(pts[i - 1], pts[i], pts[(i + 1) % pts.size]) }) if closed
        pts += [pts[0]] if closed
        near = pts[0..0]
        pts[1..-2].each { |p| near << p if p.distance(near[-1]) > SHORT && p.distance(pts[-1]) > SHORT }
        near << pts[-1]
        out = [near[0]]
        from = 0
        while from < near.size - 1
          to = from + 1
          to += 1 while to < near.size - 1 && straight?(near, from, to + 1)
          out << near[to]
          from = to
        end
        out.pop if closed
        return if out.size < (closed ? 3 : 2) || (!closed && out.size == 2 && out[0].distance(out[1]) < SHORT)

        out.reverse! if closed && Poly.area_vector(out).z < -1e-9
        round = smooth && out.size > 6 && (closed ? out.each_index : 1...(out.size - 1)).all? { |i| bend(out[i - 1], out[i], out[(i + 1) % out.size]) < 30 }
        Curve.new(out, closed: closed, smooth: round)
      end

      def bend(a, b, c) = Math.atan2((b - a).cross(c - b).length, (b - a).dot(c - b)) * 180 / Math::PI

      def straight?(pts, from, to)
        return false if to - from > 200

        d = pts[to] - pts[from]
        l = d.length
        l > 1e-9 && (from + 1...to).all? { |i| e = pts[i] - pts[from]; e.cross(d).length / l < STRAIGHT && e.dot(d).between?(0, l * l) }
      end
    end

    # ---- which parts run into each other -------------------------------------------------------------

    # One closed shape or sheet of a part. What never changes when a shape is copied is worked out once.
    class Body
      HULL = 200 # flat sides; with more, looking them all through takes longer than it saves

      Kind = Struct.new(:mesh, :closed, :planes, :shells, :tree) do
        def skin = @skin ||= SolidCut::Skin.new(mesh)
      end

      # known: kinds by shape, shared between all copies.
      def self.kind(mesh, known)
        known[mesh] ||= begin
          m = mesh.weld(1e-3)
          closed = m.closed?
          m = m.outward if closed
          tri = m.rebuild(m.verts, m.triangles)
          Kind.new(tri, closed, closed ? hull(tri) : nil, shells(tri), Tree.new(tri))
        end
      end

      # One large triangle in each side of a shape without dents. nil when it has any.
      def self.hull(mesh)
        lo, hi = mesh.bounds
        slack = lo.distance(hi) * 1e-7
        best = {}
        mesh.faces.each_index do |f|
          n = mesh.face_normal(f)
          next if n.zero?

          key = [n.x.round(5), n.y.round(5), n.z.round(5), (n.dot(mesh.verts[mesh.faces[f][0]]) / slack / 100).round]
          best[key] = f if best[key].nil? || mesh.face_area(f) > mesh.face_area(best[key])
          return if best.size > HULL
        end
        best.each_value do |f|
          n = mesh.face_normal(f)
          d = n.dot(mesh.verts[mesh.faces[f][0]]) + slack
          return if mesh.verts.any? { |v| n.dot(v) > d }
        end
        best.values
      end

      # The points of every separate piece.
      def self.shells(mesh)
        up = Array.new(mesh.verts.size) { |i| i }
        root = ->(i) { i = up[i] = up[up[i]] while up[i] != i; i }
        mesh.faces.each { |a, b, c| up[root.(a)] = root.(b); up[root.(b)] = root.(c) }
        mesh.faces.map(&:first).uniq { |i| root.(i) }.then { |firsts| all = (0...up.size).group_by { |i| root.(i) }; firsts.map { |i| all[root.(i)] } }
      end

      def initialize(kind, xform)
        @kind = kind
        @xform = xform
      end

      def closed? = @kind.closed
      def hull? = !@kind.planes.nil?
      def verts = @verts ||= @xform ? @kind.mesh.verts.map { |v| @xform.point(v) } : @kind.mesh.verts
      def box = @box ||= Mesh.bounds_of(verts)
      def tris = @tris ||= Placed.new(@kind.tree, @xform)
      def centre = @centre ||= Poly.average(verts)
      def shells = @kind.shells
      def planes = @planes ||= @kind.planes.map { |f| t = tris.tri(f); [t.n, t.d] }

      # Looked up in the shape itself, so copies need nothing of their own.
      def inside?(p) = @kind.skin.inside?(@xform ? (@back ||= @xform.inverse).point(p) : p)

      # Is there material all around p, at least `deep` to every side?
      def holds?(p, deep)
        return planes.all? { |n, d| d - n.dot(p) >= deep } if hull?

        inside?(p) && !close?(p, deep)
      end

      def close?(p, by) = tris.near(*ShapeTools.grown([p, p], by)).any? { |t| Clash.off(p, t)[0] < by }

      # Does another shape stay more than `by` in front of one of the flat sides? Negative: go in by no more than that.
      def clear_of?(other, by)
        c = other.centre
        planes.any? do |n, d|
          x = n.x
          y = n.y
          z = n.z
          d += by
          (x * c.x) + (y * c.y) + (z * c.z) > d && other.verts.all? { |v| (x * v.x) + (y * v.y) + (z * v.z) > d }
        end
      end
    end

    # Compares parts two by two.
    class Clash
      DEEP = 0.01 # mm; a ball this large has to fit in both parts before they overlap
      MOST = 10_000
      PAIRS = 300_000

      Part = Struct.new(:bodies, :box)
      Hit = Struct.new(:a, :b, :kind, :point)

      # touching: parts that only touch count too. gap: so do parts closer together than this.
      def initialize(a, b, touching: false, gap: 0.0)
        raise CricketError, "#{a.size + b.size} parts are too many to compare at once. Keep to #{MOST}" if a.size + b.size > MOST

        @known = {}.compare_by_identity
        @meshes = {}.compare_by_identity
        @a = a.each_with_index.map { |g, i| part(g, i) }
        @b = b.empty? ? nil : b.each_with_index.map { |g, i| part(g, i) }
        @touching = touching || gap.positive?
        @gap = [gap, @touching ? DEEP : 0.0].max
        @only_touch = gap <= DEEP
      end

      def run
        candidates.filter_map do |i, j|
          p = @a[i]
          q = (@b || @a)[j]
          kind, at = compare(p, q)
          Hit.new(i, j, kind, at) if kind
        end.sort_by { |h| [h.a, h.b] }
      end

      # [distance, nearest place on the triangle]
      def self.off(p, t)
        h = t.n.dot(p) - t.d
        foot = p - (t.n * h)
        return [h.abs, foot] if SolidCut.within?(foot, t, 0.0)

        [[t.a, t.b], [t.b, t.c], [t.c, t.a]].map do |a, b|
          d = b - a
          l = d.length2
          q = l < 1e-18 ? a : a + (d * ((p - a).dot(d) / l).clamp(0.0, 1.0))
          [q.distance(p), q]
        end.min_by(&:first)
      end

      private

      def part(geometry, index)
        list = []
        collect(geometry, nil, list)
        raise CricketError, "Part #{index} is #{Coerce.describe(geometry)}. Only solids, meshes and surfaces can be compared" if list.empty?

        boxes = list.map { |kind, x| rough(kind, x) }
        lo = V3.new(boxes.map { |l, _| l.x }.min, boxes.map { |l, _| l.y }.min, boxes.map { |l, _| l.z }.min)
        hi = V3.new(boxes.map { |_, h| h.x }.max, boxes.map { |_, h| h.y }.max, boxes.map { |_, h| h.z }.max)
        raise CricketError, "Part #{index} has a point that is not a real place" unless lo.finite? && hi.finite?

        Part.new(list.map { |kind, x| Body.new(kind, x) }, [lo, hi])
      end

      def collect(g, xform, out)
        case g
        when Instance
          x = xform ? xform * g.xform : g.xform
          g.shape.each { |s| collect(s, x, out) }
        when Surface then collect(@meshes[g] ||= g.to_mesh, xform, out)
        when Mesh then out << [Body.kind(g, @known), xform] unless g.faces.empty?
        end
      end

      # A box around a copy, from the box around its shape. The exact one is only made when something comes near.
      def rough(kind, xform)
        lo, hi = (@boxes ||= {}.compare_by_identity)[kind] ||= kind.mesh.bounds
        return [lo, hi] unless xform

        Mesh.bounds_of([lo.x, hi.x].product([lo.y, hi.y], [lo.z, hi.z]).map { |c| xform.point(V3.new(*c)) })
      end

      # Pairs whose boxes come near each other.
      def candidates
        items = @a.each_with_index.map { |p, i| [p.box, i, 0] }
        items += @b.each_with_index.map { |p, i| [p.box, i, 1] } if @b
        axis = %i[x y z].max_by { |k| mids = items.map { |b, _, _| b[0].public_send(k) }; mids.max.to_f - mids.min.to_f }
        items = items.map { |b, i, side| [b[0].public_send(axis), b[1].public_send(axis) + @gap, b, i, side] }.sort_by { |r| [r[0], r[4], r[3]] }
        out = []
        active = []
        items.each do |row|
          low, _, box, i, side = row
          active.reject! { |r| r[1] < low }
          active.each do |r|
            next if (@b && r[4] == side) || SolidCut.apart?(box, r[2], @gap)

            pair = if @b then side.zero? ? [i, r[3]] : [r[3], i]
                   else [i, r[3]].minmax
                   end
            # Two input slots can share a cached mesh. The sweep already excludes self-pairs.

            out << pair
          end
          raise CricketError, 'Too many of these parts are close together to compare them all. Use fewer parts or a smaller gap' if out.size > PAIRS

          active << row
        end
        out
      end

      def compare(p, q)
        pairs = p.bodies.product(q.bodies).reject { |a, b| SolidCut.apart?(a.box, b.box, @gap) }
        pairs.each { |a, b| at = overlap(a, b) and return ['overlap', at] }
        return unless @touching

        best = nil
        pairs.each do |a, b|
          at = nearer(a, b, DEEP) and return ['touch', at]
          best ||= nearer(a, b, @gap) unless @only_touch
        end
        best && ['close', best]
      end

      # A place that lies in both, or nil.
      def overlap(a, b)
        return if SolidCut.apart?(a.box, b.box, 0.0)

        box = ShapeTools.common(a.box, b.box)
        if a.closed? && b.closed?
          size = box[1] - box[0]
          return if [size.x, size.y, size.z].min < 2 * DEEP

          if a.hull? && b.hull?
            at = [box[0].lerp(box[1], 0.5), a.centre.lerp(b.centre, 0.5), a.centre, b.centre].find { |m| in_both?(m, a, b) }
            return at if at
            return if a.clear_of?(b, -2 * DEEP) || b.clear_of?(a, -2 * DEEP)
          end
        end
        meeting(a, b) || within(a, b) || within(b, a)
      end

      def in_both?(m, a, b) = a.holds?(m, DEEP) && b.holds?(m, DEEP)

      # Follows the lines where the outsides meet, and looks beside them for a place that lies in both.
      def meeting(a, b)
        a.tris.pairs(b.tris, Meet::EPS) do |t, u|
          piece = ShapeTools.shared(t, u, Meet::EPS)
          next if piece.nil? || piece == :level

          at = beside(a, b, piece[0].lerp(piece[1], 0.5), (piece[1] - piece[0]).normalize) and return at
        end
        nil
      end

      def beside(a, b, m, line)
        box = ShapeTools.grown([m, m], Meet::WELD)
        near = [a, b].map { |k| k.tris.near(*box).select { |t| (t.n.dot(m) - t.d).abs < Meet::WELD && SolidCut.within?(m, t, Meet::WELD) } }
        return between(*near.flatten.map(&:n).uniq { |n| n.to_a.map { |v| v.round(5) } }, a: a, b: b, m: m) if a.closed? && b.closed?

        ways = near.map { |l| ShapeTools.rays(l, m, line, 3 * DEEP, Meet::WELD) }
        if a.closed? || b.closed?
          solid, sheet = a.closed? ? [a, ways[1]] : [b, ways[0]]
          return sheet.flat_map { |r| [3, 10, 50].map { |k| m + (r * (DEEP * k)) } }.find { |p| solid.holds?(p, DEEP) }
        end
        through = [[ways[0], near[1]], [ways[1], near[0]]].all? { |rs, l| l.any? { |t| s = rs.map { |r| r.dot(t.n) }; s.any? { |v| v > 0.01 } && s.any? { |v| v < -0.01 } } }
        m if through
      end

      # The room that two solids share beside a line is a wedge between two of the faces there. Its middle is looked at.
      def between(*normals, a:, b:, m:)
        normals.each_index do |i|
          (i...normals.size).each do |j|
            way = normals[i] + normals[j]
            l = way.length2
            next if l < 4e-4

            p = m - (way * (3 * DEEP / l))
            return p if in_both?(p, a, b)
          end
        end
        nil
      end

      # Nothing goes through b's outside, so each piece of a is wholly in b or wholly out of it.
      def within(a, b)
        return unless b.closed?

        lo, hi = b.box
        a.shells.each do |ids|
          ids.each do |i|
            p = a.verts[i]
            break if p.x < lo.x || p.y < lo.y || p.z < lo.z || p.x > hi.x || p.y > hi.y || p.z > hi.z
            next if b.close?(p, 2 * DEEP)
            break unless b.inside?(p)

            return p
          end
        end
        nil
      end

      # A place where a and b are no further apart than `by`, or nil.
      def nearer(a, b, by)
        return if ShapeTools.apart(a.box, b.box) > by
        lo, hi = Mesh.bounds_of(a.box + b.box)
        return a.centre.lerp(b.centre, 0.5) if lo.distance(hi) <= by
        return if a.hull? && b.hull? && (a.clear_of?(b, by) || b.clear_of?(a, by))

        a.tris.pairs(b.tris, by) { |t, u| at = gap(t, u, by) and return at }
        nil
      end

      def gap(t, u, by)
        return if ShapeTools.apart([t.lo, t.hi], [u.lo, u.hi]) > by || clear?(t, u, by) || clear?(u, t, by)

        [[t, u], [u, t]].each do |s, r|
          [s.a, s.b, s.c].each { |p| d, q = Clash.off(p, r); return p.lerp(q, 0.5) if d <= by }
        end
        ours = [[t.a, t.b], [t.b, t.c], [t.c, t.a]]
        theirs = [[u.a, u.b], [u.b, u.c], [u.c, u.a]]
        ours.each { |p, q| theirs.each { |r, s| x, y = Measuring.between(p, q, r, s); return x.lerp(y, 0.5) if x.distance(y) <= by } }
        piece = ShapeTools.shared(t, u, Meet::EPS)
        piece.is_a?(Array) ? piece[0] : nil
      end

      def clear?(t, u, by)
        a = t.n.dot(u.a) - t.d
        b = t.n.dot(u.b) - t.d
        c = t.n.dot(u.c) - t.d
        (a > by && b > by && c > by) || (a < -by && b < -by && c < -by)
      end
    end
  end
end
