# frozen_string_literal: true

module Cricket
  # Exact cutting, joining and overlapping of closed solids.
  #
  # Every face that comes near the other solid is split along it into pieces that lie wholly inside or outside.
  # The right pieces are kept and put together again to whole flat faces, so a round hole in a plate is a round hole
  # in one face. Faces far from the other solid stay as they are, which keeps heavy meshes quick.
  module SolidCut
    NEAR = 1e-5 # mm
    FIT = 5e-5 # points closer than this are the same one while carving
    EVEN = 1e-7 # carving: closer to a plane is on it. Where two planes almost lie in line, a coarser step moves their edge too far
    SPREAD = 1e-3 # so far apart can be what should be one corner, where two faces of a hull almost lie in line
    GROW = [0, 0.004, 0.007, 0.011].freeze # mm
    WELD = 1e-3
    RAY = V3.new(0.30171, 0.21137, 0.92966).normalize
    MOST = 60_000

    module_function

    # way: :cut (a without b), :join or :overlap. Gives nil when nothing is left.
    # parts: b as separate shapes without dents, when it is made of those. That is much quicker.
    def combine(a, b, way, parts = nil)
      a = ready(a, 'The shape')
      b = ready(b, 'What it is cut with')
      raise CricketError, "Too many faces to cut exactly (#{a.faces.size + b.faces.size}). Use the Field nodes for shapes like this" if a.faces.size + b.faces.size > MOST

      unless apart?(a.bounds, b.bounds)
        if parts && way == :cut
          made = carve_safely(a, parts, Known.new(Skin.new(a), []))
          return made unless made == false
        end
        if (made = Compiled.combine(a, b, way))
          return made[1].empty? ? nil : sew(a, *made)
        end
        one = pieces(a, b, way == :overlap, way == :overlap || way == :join ? :same : :opposite)
        two = pieces(b, a, way != :join, nil)
        two = two.map { |q| Piece.new(q.points&.reverse, q.normal * -1, q.face, q.whole && q.whole.map(&:reverse)) } if way == :cut
        return stitch(a, one, two)
      end
      case way
      when :cut then a
      when :overlap then nil
      else Mesh.join([a, b])
      end
    end

    # Something that cuts, joins and overlaps in another way, such as SketchUp's own solid tools while a recipe rebuilds.
    # It answers to combine(a, b, way) and gives false when it cannot do it.
    class << self
      attr_accessor :native
    end

    DENSE = 1200 # faces

    # What is inside a shape, also after hulls were taken out of it.
    Known = Struct.new(:skin, :gone) do
      def inside?(p) = skin.inside?(p) && gone.none? { |h| h.planes.all? { |n, d| n.dot(p) < d } }
    end

    def one(a, b, way, parts = nil)
      crowd = native && [a, b].sum { |m| m.respond_to?(:faces) ? m.faces.size : 0 } > MOST # too much for us, perhaps not for SketchUp
      if Compiled.on? && !crowd # quicker than asking SketchUp
        made = combine(a, b, way, parts)
        return made if native.nil? || made.nil? || made.closed?
      end

      made = native&.combine(a, b, way)
      made.nil? || made == false ? combine(a, b, way, parts) : made
    end

    # Many tools at once. Those that keep clear of each other go in one round.
    def cut(shape, tools)
      # SketchUp needs seconds for a dense shape, whatever the size of the hole. Carving only looks around the hole.
      if shape.faces.size > DENSE
        made = carve_all(shape, tools)
        return made unless made == false
      end
      rounds(tools).reduce(shape) do |m, list|
        next nil unless m

        parts = list.map { |t| Hull.of(t) }
        one(m, list.size == 1 ? list[0] : Mesh.join(list), :cut, parts.all? ? parts : nil)
      end
    end

    # False when it does not work out: then something else has to do it. Another order often helps.
    def carve_all(shape, tools)
      hulls = {}.compare_by_identity.tap { |h| tools.each { |t| h[t] = Hull.of(t) } }
      return false unless tools.all? { |t| hulls[t] }

      a = ready(shape, 'The shape')
      skin = Skin.new(a)
      [tools, tools.reverse, tools.rotate(tools.size / 2)].uniq { |l| l.map(&:object_id) }.each do |order|
        known = Known.new(skin, [])
        made = rounds(order).reduce(a) { |m, list| m ? carve_safely(m, list.map { |t| hulls[t] }, known) : m }
        return made unless made == false
      end
      false
    end

    def join(shapes) = shapes.reduce { |m, t| one(m, t, :join) }
    def overlap(shape, tools) = tools.reduce(shape) { |m, t| m && one(m, t, :overlap) }

    def rounds(tools)
      out = []
      tools.each do |t|
        box = t.bounds
        r = out.find { |q| q.all? { |_, b| apart?(b, box, 0.01) } }
        r ? r << [t, box] : out << [[t, box]]
      end
      out.map { |r| r.map(&:first) }
    end

    # A shape without dents: every face with its plane.
    class Hull
      attr_reader :planes, :box, :loops

      def self.of(mesh)
        return nil if mesh.faces.size > 400

        m = mesh.weld(WELD).compact
        return nil unless m.closed?

        m = m.outward
        planes = planes_of(m)
        if planes.uniq { |n, d| [n.x.round(6), n.y.round(6), n.z.round(6), d.round(3)] }.size < planes.size
          m = MeshTools.merge_flat(m)
          planes = planes_of(m)
        end
        return nil unless m.holes.empty? && planes.each { |n, d| return nil if n.zero? || m.verts.any? { |v| n.dot(v) > d + NEAR } }

        new(m, planes)
      end

      def self.planes_of(m) = m.faces.map { |f| p = m.points_of(f); n = Poly.area_vector(p).normalize; [n, n.dot(p[0])] }

      def initialize(mesh, planes)
        @mesh = mesh
        @planes = planes
        @loops = mesh.faces.map { |f| mesh.points_of(f) }
        @box = mesh.bounds
      end

      def grown(by)
        mid = (@box[0] + @box[1]) * 0.5
        size = @box[1] - @box[0]
        k = [size.x, size.y, size.z].map { |s| 1 + (2 * by / [s, 0.1].max) }
        verts = @mesh.verts.map { |p| q = p - mid; mid + V3.new(q.x * k[0], q.y * k[1], q.z * k[2]) }
        Hull.of(@mesh.rebuild(verts, @mesh.faces, @mesh.holes))
      end

      def touches_box?(box) = !SolidCut.apart?(@box, box)
    end

    # An edge of a hull may pass a corner of the shape at a hair's breadth. Which side is it on? Rounding decides, and
    # then a gap can be left. A hull that is a few thousandths of a millimetre larger does not have that. False: no luck.
    def carve_safely(m, hulls, known)
      GROW.each do |by|
        list = by.zero? ? hulls : hulls.map { |h| h.grown(by) }
        made = list.all? && carve(m, list, known)
        next unless made.nil? || (made && made.closed?)

        # Edges far shorter than SketchUp can hold only cause trouble later.
        slim = made&.weld(0.01)&.compact
        made = slim if slim&.closed?

        known.gone.concat(list)
        return made
      end
      false
    end

    # Takes shapes without dents, clear of each other, out of m. What is cut open is closed with their faces: these get
    # exactly the edges that the cutting left, so nothing can gape.
    def carve(m, hulls, known)
      near = m.faces.each_index.select { |f| (box = Mesh.bounds_of(m.points_of(m.faces[f]))) && hulls.any? { |h| h.touches_box?(box) } }
      if (made = Compiled.carve(m, hulls, known, near))
        verts, loops, walls = made
        return loops.empty? && walls.empty? ? nil : assemble(m, verts, loops, walls)
      end
      verts = m.verts.dup
      add = collector(verts, FIT)
      loops = around(m, hulls, near).group_by(&:face).values.map do |g|
        ls = g[0].whole || g.map(&:points)
        [g[0].normal, ls.map { |l| clean(l.map(&add)) }.select { |l| l.size > 2 }, g[0].whole ? true : false]
      end
      # Corners of the hulls that may end up in the skin have to be known before edges are divided.
      rims = hulls.map { |h| h.loops.map { |l| l.map(&add) } }
      # Cutting leaves corners on the edges of cut faces. The faces next to those need them too.
      close = near.to_h { |f| [f, true] }
      theirs = near.flat_map { |f| m.loops(f).flatten }.to_h { |v| [v, true] }
      m.faces.each_index { |f| loops << [nil, m.loops(f), true] if !close[f] && m.loops(f).any? { |l| l.count { |v| theirs[v] } > 1 } && (close[f] = true) }
      loops = share_points(verts, loops, (loops.flat_map { |_, ls, _| ls.flatten } + rims.flatten).uniq, FIT)
      same = one_corner(hulls, rims, loops, verts, m.verts.size)
      loops = loops.filter_map { |n, ls, w| (l = ls.map { |q| clean(q.map { |v| same[v] || v }) }.select { |q| q.size > 2 }).any? ? [n, l, w] : nil } if same.any?
      m.faces.each_index { |f| loops << [nil, m.loops(f), true] unless close[f] }
      net = Hash.new(0)
      loops.each { |_, ls, _| ls.each { |l| l.each_index { |i| net[[l[i - 1], l[i]]] += 1 } } }
      open = net.filter_map { |(a, b), k| [a, b] if k > net.fetch([b, a], 0) }
      walls = hulls.each_with_index.flat_map { |h, i| walls_of(h, rims[i], open, verts, known) }
      return nil if loops.empty? && walls.empty?

      assemble(m, verts, loops, walls)
    end

    # Two faces of a hull that almost lie in line meet the skin in points a hair apart along their edge, where there
    # should be one. => { such a point => the one to use }. Only new points move, by less than 0.001 mm.
    def one_corner(hulls, rims, loops, verts, old)
      all = loops.flat_map { |_, ls, _| ls.flatten }.uniq
      hulls.each_with_index.with_object({}) do |(h, i), same|
        close = all.select { |v| p = verts[v]; !apart?([p, p], h.box, FIT) }
        on = h.planes.map { |n, d| close.select { |v| (n.dot(verts[v]) - d).abs < FIT } }
        at = {}
        rims[i].each_with_index { |r, f| r.each_index { |k| at[[r[k - 1], r[k]]] = f } }
        at.each do |(a, b), f|
          next if a > b

          list = on[f] & (on[at[[b, a]] || next])
          next if list.size < 2

          way = (verts[b] - verts[a]).normalize
          list.sort_by { |v| way.dot(verts[v]) }.slice_when { |u, v| verts[u].distance(verts[v]) > SPREAD }.each do |g|
            keep = g.min
            g.each { |v| same[v] = keep if v != keep && v >= old }
          end
        end
      end
    end

    def walls_of(hull, rims, open, verts, skin)
      near = open.select { |a, b| [a, b].all? { |v| p = verts[v]; !apart?([p, p], hull.box, FIT) } }
      on = near.flatten.uniq
      on_skin = on.to_h { |v| [v, true] }
      state = {}
      beside = {} # side => the plane on its other side
      rims.each_with_index { |r, f| r.each_index { |i| beside[[r[i], r[i - 1]]] = hull.planes[f] } }
      hull.planes.each_with_index.filter_map do |(n, d), f|
        rim = rims[f]
        flat = on.select { |v| (n.dot(verts[v]) - d).abs < FIT }.to_h { |v| [v, true] }
        sides = rim.each_index.map { |i| [rim[i - 1], rim[i]] }
        edges = []
        along = {}
        sides.each do |a, b|
          p = verts[a]
          way = verts[b] - p
          long = way.length
          way /= long
          # Where two faces of a hull almost lie in line, a corner that fits both can be a little further from their edge.
          k, e = beside[[a, b]]
          spots = flat.keys.filter_map do |v|
            q = verts[v] - p
            s = q.dot(way)
            next unless s > -FIT && s < long + FIT

            off = (q - (way * s)).length
            [s, v] if off < FIT || (k && off < SPREAD && (k.dot(verts[v]) - e).abs < FIT)
          end
          spots.each { |_, v| (along[v] ||= []) << [a, b] }
          chain = [a, *spots.sort.map(&:last).reject { |v| v == a || v == b }, b]
          into = n.cross(way)
          chain.each_cons(2) do |u, v|
            # Edges that meet in a corner away from the skin are all inside, or all outside.
            free = [u, v].reject { |w| on_skin[w] }
            known = free.find { |w| state.key?(w) }
            within = known ? state[known] : begin
              mid = verts[u].lerp(verts[v], 0.5) + (into * 0.01)
              skin.inside?(mid + (n * 0.01)) && skin.inside?(mid - (n * 0.01))
            end
            free.each { |w| state[w] = within }
            next unless within

            edges << [v, u] # seen from the solid, the wall faces the other way
          end
        end
        near.each do |a, b|
          next unless flat[a] && flat[b]
          next if along[a] && along[b] && (along[a] & along[b]).any? # runs along a side: seen to above

          edges << [b, a]
        end
        [n * -1, edges] unless edges.empty?
      end
    end

    def assemble(like, verts, loops, walls)
      faces = []
      holes = {}
      put = lambda do |ls|
        next if ls.empty? || ls[0].size < 3

        holes[faces.size] = ls[1..] if ls.size > 1
        faces << ls[0]
      end
      loops.each { |n, ls, whole| whole ? put.(ls) : outlines(ls, n, verts).each(&put) }
      walls.each { |n, edges| rings(edges, n, verts).each(&put) }
      return nil if faces.empty?

      straighten(verts, faces, holes)
      like.rebuild(verts, faces, holes).compact
    end

    # What is left of the skin of m outside the hulls.
    def around(m, hulls, which)
      out = []
      which.each do |f|
        loops = m.loops(f).map { |l| m.points_of(l) }
        n = Poly.area_vector(loops[0]).normalize
        box = Mesh.bounds_of(loops[0])
        near = hulls.select { |h| h.touches_box?(box) && h.planes.none? { |k, d| loops[0].all? { |p| k.dot(p) >= d - EVEN } && !lies_in?(loops[0], n, k, d) } }
        next out << Piece.new(nil, n, f, loops) if near.empty?

        cut = false
        left = m.face_triangles(m.faces[f], m.holes[f]).flat_map do |t|
          near.reduce([m.points_of(t)]) do |list, h|
            list.flat_map { |pts| outside(pts, n, h.planes).tap { |r| cut = true unless r.size == 1 && r[0].equal?(pts) } }
          end
        end
        cut ? left.each { |pts| out << Piece.new(pts, n, f) } : out << Piece.new(nil, n, f, loops)
      end
      out
    end

    def lies_in?(pts, n, k, d) = k.dot(n) > 0.999999 && pts.all? { |p| (k.dot(p) - d).abs < NEAR * 5 }

    # Slices off what lies in front of each plane in turn. What is left at the end is inside, and goes.
    def outside(pts, n, planes)
      gone = []
      rest = pts
      planes.each do |k, d|
        next if lies_in?(rest, n, k, d)

        s = rest.map { |p| k.dot(p) - d }
        return [pts] if s.all? { |x| x >= -EVEN }
        next if s.all? { |x| x <= EVEN }

        up, low = halves(rest, k, d, EVEN)
        next unless low

        gone << up
        rest = low
      end
      gone
    end

    # ---- below: the work itself ------------------------------------------------------------------

    # points: a convex piece. whole: the loops of a face that was not touched.
    Piece = Struct.new(:points, :normal, :face, :whole)

    def ready(mesh, what)
      m = mesh.weld(WELD).compact
      raise CricketError, "#{what} must be a closed solid" if m.faces.empty? || !m.closed?

      m.outward
    end

    def apart?(p, q, slack = NEAR)
      p[0].x > q[1].x + slack || q[0].x > p[1].x + slack || p[0].y > q[1].y + slack || q[0].y > p[1].y + slack ||
        p[0].z > q[1].z + slack || q[0].z > p[1].z + slack
    end

    # The triangles of a solid, found quickly by place.
    class Skin
      Tri = Struct.new(:a, :b, :c, :n, :d, :lo, :hi)

      def initialize(mesh)
        @tris = mesh.faces.each_index.flat_map do |f|
          n = Poly.area_vector(mesh.points_of(mesh.faces[f])).normalize
          mesh.face_triangles(mesh.faces[f], mesh.holes[f]).filter_map do |t|
            p = mesh.points_of(t)
            m = (p[1] - p[0]).cross(p[2] - p[0])
            next if m.length < 1e-9

            m = mesh.faces[f].size > 3 ? n : m.normalize
            Tri.new(*p, m, m.dot(p[0]), *Mesh.bounds_of(p))
          end
        end
        @lo, @hi = mesh.bounds
        @cell = [(@hi - @lo).length / Math.sqrt(@tris.size + 8), 1e-3].max
        @grid = nil # made when somebody asks what is near
        @seen = nil # and this for what is inside
      end

      # For the compiled code: [numbers, how many triangles].
      def packed
        @packed ||= begin
          u = RAY.cross(V3::X).normalize
          d = [@lo, @hi, u, RAY.cross(u), RAY].flat_map(&:to_a) << @cell
          @tris.each { |t| d.concat(t.a.to_a).concat(t.b.to_a).concat(t.c.to_a) }
          [d, @tris.size]
        end
      end

      def sort_in_cells
        @grid = Hash.new { |h, k| h[k] = [] }
        @big = []
        @tris.each do |t|
          x0, y0, z0 = key(t.lo - V3.new(NEAR, NEAR, NEAR))
          x1, y1, z1 = key(t.hi + V3.new(NEAR, NEAR, NEAR))
          next @big << t if (x1 - x0 + 1) * (y1 - y0 + 1) * (z1 - z0 + 1) > 200

          (x0..x1).each { |x| (y0..y1).each { |y| (z0..z1).each { |z| @grid[[x, y, z]] << t } } }
        end
        @grid.default = nil
      end

      def look_along_ray
        # For the test whether a point is inside: the triangles seen along the ray.
        @u = RAY.cross(V3::X).normalize
        @v = RAY.cross(@u)
        @seen = Hash.new { |h, k| h[k] = [] }
        @wide = []
        @tris.each do |t|
          a, b, c = [t.a, t.b, t.c].map { |p| [p.dot(@u), p.dot(@v), p.dot(RAY)] }
          way = ((b[0] - a[0]) * (c[1] - a[1])) - ((c[0] - a[0]) * (b[1] - a[1]))
          next if way.zero?

          us = [a[0], b[0], c[0]].minmax.map { |x| (x / @cell).floor }
          vs = [a[1], b[1], c[1]].minmax.map { |x| (x / @cell).floor }
          seen = [a, b, c, way]
          next @wide << seen if (us[1] - us[0] + 1) * (vs[1] - vs[0] + 1) > 200

          (us[0]..us[1]).each { |i| (vs[0]..vs[1]).each { |j| @seen[[i, j]] << seen } }
        end
        @seen.default = nil
      end

      def key(p) = [(p.x / @cell).floor, (p.y / @cell).floor, (p.z / @cell).floor]

      # Triangles whose box touches the box lo..hi.
      def near(lo, hi)
        box = [lo, hi]
        return [] if SolidCut.apart?(box, [@lo, @hi])

        sort_in_cells unless @grid

        l = V3.new([lo.x, @lo.x].max, [lo.y, @lo.y].max, [lo.z, @lo.z].max)
        h = V3.new([hi.x, @hi.x].min, [hi.y, @hi.y].min, [hi.z, @hi.z].min)
        x0, y0, z0 = key(l)
        x1, y1, z1 = key(h)
        list = if (x1 - x0 + 1) * (y1 - y0 + 1) * (z1 - z0 + 1) > @grid.size
                 @tris
               else
                 found = {}.compare_by_identity
                 (x0..x1).each { |x| (y0..y1).each { |y| (z0..z1).each { |z| @grid[[x, y, z]]&.each { |t| found[t] = true } } } }
                 @big + found.keys
               end
        list.reject { |t| SolidCut.apart?(box, [t.lo, t.hi]) }
      end

      # Counts how often a ray from p goes out more than in. Seen along the ray every triangle is flat, and two that share an
      # edge ask the same question about it, so a ray cannot slip through between them, also where a face is not quite flat.
      def inside?(p)
        return false if p.x < @lo.x || p.y < @lo.y || p.z < @lo.z || p.x > @hi.x || p.y > @hi.y || p.z > @hi.z

        look_along_ray unless @seen
        u = p.dot(@u)
        v = p.dot(@v)
        w = p.dot(RAY)
        k = 0
        [@wide, @seen[[(u / @cell).floor, (v / @cell).floor]]].each do |l|
          l&.each do |a, b, c, way|
            ab = left_of?(a, b, u, v)
            next if ab != left_of?(b, c, u, v) || ab != left_of?(c, a, u, v) || ab != (way > 0)

            # How far along the ray, from what each corner weighs.
            x = ((b[0] - u) * (c[1] - v)) - ((c[0] - u) * (b[1] - v))
            y = ((c[0] - u) * (a[1] - v)) - ((a[0] - u) * (c[1] - v))
            far = ((a[2] * x) + (b[2] * y) + (c[2] * (way - x - y))) / way
            k += way <=> 0 if far > w
          end
        end
        k.positive?
      end

      # On the left of the line from a to b, seen along the ray? From b to a always gives the opposite answer.
      def left_of?(a, b, u, v)
        return !left_of?(b, a, u, v) if (a <=> b).positive?

        ((b[0] - a[0]) * (v - a[1])) - ((b[1] - a[1]) * (u - a[0])) > 0
      end
    end

    def within?(p, t, slack)
      [[t.a, t.b], [t.b, t.c], [t.c, t.a]].all? { |a, b| (b - a).cross(p - a).dot(t.n) >= -slack * (b - a).length }
    end

    # The pieces of m that lie inside (or outside) the other solid.
    # level: which pieces to keep that lie on its skin: those that face the :same way, the :opposite way, or none.
    def pieces(m, other, inside, level)
      skin = Skin.new(other)
      out = []
      m.faces.each_index do |f|
        loops = m.loops(f).map { |l| m.points_of(l) }
        n = Poly.area_vector(loops[0]).normalize
        tris = skin.near(*Mesh.bounds_of(loops[0])).select { |t| touches?(loops[0], n, t) }
        if tris.empty?
          c = m.points_of(m.face_triangles(m.faces[f], m.holes[f])[0])
          out << Piece.new(nil, n, f, loops) if skin.inside?((c[0] + c[1] + c[2]) / 3.0) == inside
          next
        end
        level_with = tris.select { |q| q.n.dot(n).abs > 0.999999 && (q.n.dot(loops[0][0]) - q.d).abs < NEAR * 5 }
        m.face_triangles(m.faces[f], m.holes[f]).each do |t|
          split([m.points_of(t)], n, tris).each do |pts|
            c = Poly.centroid(pts)
            flat = level_with.find { |q| within?(c, q, NEAR) }
            keep = flat ? level == (flat.n.dot(n).positive? ? :same : :opposite) : skin.inside?(c) == inside
            out << Piece.new(pts, n, f) if keep
          end
        end
      end
      out
    end

    def touches?(pts, n, t)
      d = n.dot(pts[0])
      s = [t.a, t.b, t.c].map { |p| n.dot(p) - d }
      return false if s.all? { |x| x > NEAR } || s.all? { |x| x < -NEAR }

      s = pts.map { |p| t.n.dot(p) - t.d }
      !(s.all? { |x| x > NEAR } || s.all? { |x| x < -NEAR })
    end

    # Cuts a piece along every triangle that really runs through it. Each half goes on with only the triangles near it.
    def split(parts, n, tris)
      out = []
      todo = parts.map { |p| [p, tris, 0] }
      until todo.empty?
        pts, list, from = todo.pop
        halved = nil
        while from < list.size
          t = list[from]
          from += 1
          next unless touches?(pts, n, t)

          level = t.n.dot(n).abs > 0.999999
          ways = level ? sides(t) : [[t.n, t.d]]
          next unless level ? cover?(pts, t, ways) : meet?(pts, n, t)

          made = ways.reduce([pts]) { |l, (k, d)| l.flat_map { |q| halves(q, k, d) } }
          next if made.size < 2

          halved = made
          break
        end
        next out << pts unless halved

        halved.each do |q|
          box = Mesh.bounds_of(q)
          todo << [q, (from...list.size).filter_map { |i| list[i] unless apart?(box, [list[i].lo, list[i].hi]) }, 0]
        end
      end
      out
    end

    def sides(t) = [[t.a, t.b], [t.b, t.c], [t.c, t.a]].map { |a, b| k = (b - a).cross(t.n).normalize; [k, k.dot(a)] }

    # Does a triangle in the same plane lie over this piece?
    def cover?(pts, t, ways)
      return false if ways.any? { |k, d| pts.all? { |p| k.dot(p) >= d - NEAR } }

      pts.each_index.none? do |i|
        k = (pts[i] - pts[i - 1]).cross(Poly.area_vector(pts)).normalize
        k.zero? ? false : [t.a, t.b, t.c].all? { |p| k.dot(p - pts[i]) >= -NEAR }
      end
    end

    # Both cross the line where their planes meet. Do they do so in the same place?
    def meet?(pts, n, t)
      line = n.cross(t.n).normalize
      p = reach(pts, t.n, t.d, line)
      q = reach([t.a, t.b, t.c], n, n.dot(pts[0]), line)
      p && q && p[0] < q[1] - NEAR && q[0] < p[1] - NEAR
    end

    def reach(pts, n, d, line)
      s = pts.map { |p| n.dot(p) - d }
      out = []
      pts.each_index do |i|
        out << line.dot(pts[i]) if s[i].abs <= NEAR
        next unless (s[i - 1] > NEAR && s[i] < -NEAR) || (s[i - 1] < -NEAR && s[i] > NEAR)

        out << line.dot(pts[i - 1].lerp(pts[i], s[i - 1] / (s[i - 1] - s[i])))
      end
      out.empty? ? nil : out.minmax
    end

    def halves(pts, n, d, near = NEAR)
      s = pts.map { |p| n.dot(p) - d }
      return [pts] if s.all? { |x| x >= -near } || s.all? { |x| x <= near }

      up = []
      low = []
      pts.each_index do |i|
        a = s[i - 1]
        b = s[i]
        if (a > near && b < -near) || (a < -near && b > near)
          # Always from the same end, so that both faces along an edge get the same point.
          p, q, x, y = (pts[i - 1].to_a <=> pts[i].to_a).positive? ? [pts[i], pts[i - 1], b, a] : [pts[i - 1], pts[i], a, b]
          c = p.lerp(q, x / (x - y))
          up << c
          low << c
        end
        up << pts[i] if b >= -near
        low << pts[i] if b <= near
      end
      [up, low].select { |l| l.size > 2 && Poly.area_vector(l).length > 1e-11 }
    end

    # ---- putting the pieces together again ---------------------------------------------------------

    def stitch(like, one, two)
      return nil if one.empty? && two.empty?

      verts = []
      add = collector(verts)
      groups = [one, two].flat_map do |list|
        list.group_by(&:face).values.map do |g|
          loops = g[0].whole ? g[0].whole : g.map(&:points)
          [g[0].normal, loops.map { |l| clean(l.map(&add)) }.select { |l| l.size > 2 }, g[0].whole ? true : false]
        end
      end
      sew(like, verts, share_points(verts, groups))
    end

    # Groups of loops, one for each flat face => the solid.
    def sew(like, verts, groups)
      faces = []
      holes = {}
      groups.each do |n, loops, whole|
        made = whole ? [loops] : outlines(loops, n, verts)
        made.each do |ls|
          next if ls.empty? || ls[0].size < 3

          holes[faces.size] = ls[1..] if ls.size > 1
          faces << ls[0]
        end
      end
      return nil if faces.empty?

      straighten(verts, faces, holes)
      like.rebuild(verts, faces, holes).compact
    end

    # Gives a point its number. Points in the same place get the same one.
    def collector(verts, fit = WELD)
      cells = {}
      verts.each_with_index { |p, i| cells[[(p.x / fit).round, (p.y / fit).round, (p.z / fit).round]] ||= i }
      lambda do |p|
        x, y, z = [p.x, p.y, p.z].map { |v| (v / fit).round }
        found = nil
        [0, -1, 1].each { |i| [0, -1, 1].each { |j| [0, -1, 1].each { |k| found ||= cells[[x + i, y + j, z + k]]&.then { |v| verts[v].distance(p) < fit ? v : nil } } } }
        found || (cells[[x, y, z]] = verts.size).tap { verts << p }
      end
    end

    def clean(l) = l.each_index.reject { |i| l[i] == l[i - 1] }.map { |i| l[i] }

    # A corner of one face that lies on the side of another becomes a corner there too.
    def share_points(verts, groups, which = verts.each_index, fit = WELD)
      order = which.sort_by { |i| verts[i].x }
      xs = order.map { |i| verts[i].x }
      memo = {}
      between = lambda do |a, b|
        lo, hi = a < b ? [a, b] : [b, a]
        l = memo[[lo, hi]] ||= begin
          p = verts[lo]
          d = verts[hi] - p
          len = d.length
          u = d / len
          from = xs.bsearch_index { |x| x >= [p.x, verts[hi].x].min - fit } || xs.size
          to = [p.x, verts[hi].x].max + fit
          y0, y1 = [p.y, verts[hi].y].minmax
          z0, z1 = [p.z, verts[hi].z].minmax
          on = []
          while from < xs.size && xs[from] <= to
            i = order[from]
            from += 1
            q = verts[i]
            next if i == lo || i == hi || q.y < y0 - fit || q.y > y1 + fit || q.z < z0 - fit || q.z > z1 + fit

            t = u.dot(q - p)
            on << [t, i] if t > 0 && t < len && (q - p - (u * t)).length < fit
          end
          on.sort.map(&:last)
        end
        a < b ? l : l.reverse
      end
      groups.map { |n, loops, whole| [n, loops.map { |l| l.each_index.flat_map { |i| [l[i - 1], *between.(l[i - 1], l[i])] } }, whole] }
    end

    # Pieces of one flat face => its outlines, each with its holes.
    def outlines(loops, normal, verts)
      edges = Hash.new(0)
      loops.each { |l| l.each_index { |i| edges[[l[i - 1], l[i]]] += 1 } }
      rings(edges.filter_map { |(a, b), k| k -= edges.fetch([b, a], 0); [a, b] if k.positive? }, normal, verts)
    end

    # Directed edges in one plane => outlines, each with its holes.
    def rings(left, normal, verts)
      from = left.group_by(&:first).transform_values { |l| l.map(&:last) }
      frame = Frame.from_normal(V3::O, normal)
      at = Hash.new { |h, i| h[i] = Poly.to_2d([verts[i]], frame)[0] }
      found = []
      until from.empty?
        start = from.keys.first
        path = [start]
        loop do
          a = path[-1]
          nexts = from[a] or break
          b = nexts.size == 1 || path.size < 2 ? nexts[0] : sharpest(at, path[-2], a, nexts)
          nexts.delete(b)
          from.delete(a) if nexts.empty?
          k = path.index(b)
          if k
            ring = path.slice!(k..)
            found << ring if ring.size > 2
            path << b
            break if path.size == 1 && !from.key?(b)
          else
            path << b
          end
        end
      end
      found = found.map { |r| [r, Poly.area_2d(r.map { |i| at[i] })] }.reject { |_, a| a.abs < 1e-6 }
      outer = found.select { |_, a| a.positive? }.map { |r, a| [a, [r]] }
      found.each do |r, a|
        next if a.positive?

        x, y = inner_point(r.map { |i| at[i] })
        home = outer.select { |b, ls| b > -a - 1e-6 && Poly.inside_2d?(ls[0].map { |i| at[i] }, x, y) }.min_by(&:first)
        home[1] << r if home
      end
      outer.map(&:last)
    end

    # Turn left as far as possible, so that rings which touch in a point stay apart.
    def sharpest(at, before, a, nexts)
      p = at[before]
      q = at[a]
      back = Math.atan2(p[1] - q[1], p[0] - q[0])
      nexts.min_by { |b| r = at[b]; ((back - Math.atan2(r[1] - q[1], r[0] - q[0])) % (2 * Math::PI)).then { |w| w < 1e-9 ? 7 : w } }
    end

    # A point just inside a ring, beside the middle of its longest side.
    def inner_point(ring)
      i = ring.each_index.max_by { |k| Math.hypot(ring[k][0] - ring[k - 1][0], ring[k][1] - ring[k - 1][1]) }
      a = ring[i - 1]
      b = ring[i]
      l = Math.hypot(b[0] - a[0], b[1] - a[1])
      s = [l * 1e-3, 1e-3].min * (Poly.area_2d(ring).positive? ? 1 : -1)
      [((a[0] + b[0]) / 2) - ((b[1] - a[1]) / l * s), ((a[1] + b[1]) / 2) + ((b[0] - a[0]) / l * s)]
    end

    # Leaves out corners that no face needs.
    def straighten(verts, faces, holes)
      around = Hash.new { |h, k| h[k] = [] }
      all = faces + holes.values.flatten(1)
      all.each { |l| l.each_index { |i| around[l[i]] << [l[i - 1], l[(i + 1) % l.size]] } }
      drop = {}
      around.each do |v, pairs|
        next unless pairs.size == 2 && pairs[0].sort == pairs[1].sort

        a, b = pairs[0].map { |i| verts[i] }
        d = (b - a)
        next if d.length < 1e-9

        off = (verts[v] - a).cross(d).length / d.length
        drop[v] = true if off < NEAR && (verts[v] - a).dot(b - verts[v]).positive?
      end
      return if drop.empty?

      slim = ->(l) { s = l.reject { |v| drop[v] }; s.size > 2 ? s : l }
      faces.map!(&slim)
      holes.transform_values! { |ls| ls.map(&slim) }
    end
  end
end
