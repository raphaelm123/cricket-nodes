# frozen_string_literal: true

require_relative 'surface_map'

module Cricket
  # Parts that snap together at planes, one after another, without running into each other.
  #
  # Two parts collide when they overlap by more than a small slack, so parts that only touch are fine.
  # First a grid of cubes finds the parts nearby, then their tightest boxes are compared (separating axes). What is still
  # undecided gets an exact test: shapes with dents are cut into pieces without, which are compared by separating axes
  # as well. Shapes that would fall into too many pieces are tested edges against faces.
  #
  # Where a part stands is 12 numbers: its x, y and z axes and its origin.
  module Assembly
    MOST_FACES = 1500
    MOST_PIECES = 16
    HOME = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0].freeze

    module_function

    # ---- from the inputs of the nodes ------------------------------------------------------------

    # Everything that has to be known about a part. Gives [piece, notes for the person].
    def part(name, geometry, planes, where, kinds, stand_in)
      raise CricketError, 'There is no shape to make a part of' if geometry.empty?

      notes = []
      meshes = geometry.flat_map { |g| g.is_a?(Instance) ? FrameTools.bake(g) : [g] }
      meshes = meshes.filter_map { |g| g.is_a?(Curve) ? nil : Coerce.convert(g, :mesh) }.map { |m| m.weld(1e-3).outward }
      room = stand_in ? [stand_in.weld(1e-3).outward] : meshes.select(&:closed?)
      raise CricketError, 'The collision shape must be a closed solid' unless room.all?(&:closed?)

      if room.empty?
        notes << 'The shape is not a closed solid, so the box around it is used to test for collisions'
        room = [box_of(FrameTools.points_of(geometry), meshes)]
      elsif room.sum { |m| m.faces.size } > MOST_FACES
        notes << "The shape has more than #{MOST_FACES} faces, so its hull is used to test for collisions. A simple Collision shape is better"
        room = [Solids.hull(room.flat_map(&:verts))]
      end
      planes = face_planes(meshes.empty? ? room : meshes, where) if planes.empty?
      kinds = kinds.empty? ? planes.each_index.map(&:to_s) : Values.fit(kinds, planes.size, 'Kinds').map(&:strip)
      [Piece.new(name, Shapes.shared(geometry), planes, kinds, room), notes]
    end

    def box_of(points, meshes)
      normals = meshes.flat_map { |m| m.faces.first(20).each_index.map { |i| m.face_normal(i) } }.reject(&:zero?)
      b = Box.around(points, normals)
      thin = b.half.max * 0.005
      raise CricketError, 'The shape has no size' if thin < 1e-4

      Solids.box(Frame.new(b.middle, b.axes[0], b.axes[1]), *b.half.flat_map { |h| h = [h, thin].max; [-h, h] })
    end

    # Planes in the middle of flat faces, facing out. y points as far up as it can while square to a side of the face,
    # so that equal faces fit onto each other.
    def face_planes(meshes, where)
      faces = meshes.flat_map do |m|
        m = MeshTools.merge_flat(m)
        m.faces.each_index.map { |i| [m.face_area(i), m.face_normal(i), m.points_of(m.faces[i])] }
      end
      faces.reject! { |a, _, _| a < 1e-3 }
      broad = faces.each_index.max_by(2) { |i| [faces[i][0].round(3), -i] }.sort
      case where
      when 'ends'
        b = Box.around(faces.flat_map(&:last), faces.first(12).map { |f| f[1] })
        long = b.axes[b.half.each_index.max_by { |i| b.half[i] }]
        faces.select! { |_, n, _| n.dot(long).abs > 0.7 }
      when 'broad sides' then faces = faces.values_at(*broad)
      when 'rim' then faces = faces.each_index.reject { |i| broad.include?(i) }.map { |i| faces[i] }
      end
      raise CricketError, "This shape has #{faces.size} faces. Give the connection planes yourself" if faces.size > 100
      raise CricketError, 'There are no such faces. Give the connection planes yourself' if faces.empty?

      faces.map do |_, n, pts|
        up = n.z.abs > 0.99 ? V3::Y : V3::Z
        y = pts.each_index.map { |i| n.cross(pts[i] - pts[i - 1]).normalize }.max_by.with_index { |d, i| [d.dot(up).round(6), -i] }
        Frame.new(Poly.centroid(pts), y.cross(n), y)
      end
    end

    # "A_B, wall.C_floor.D": what an open connection accepts. nil when everything goes.
    def rules(text, pieces)
      list = text.split(/[,;\n]+/).map(&:strip).reject(&:empty?)
      return nil if list.empty?

      list.map do |rule|
        sides = rule.split(/[_>]/).map(&:strip)
        raise CricketError, "Cannot read the rule '#{rule}'. Write it like A_B" unless sides.size == 2 && sides.none?(&:empty?)

        sides.map do |side|
          name, dot, kind = side.rpartition('.')
          name = nil if dot.empty?
          next [name, kind] if pieces.any? { |p| (name.nil? || p.name == name) && p.kinds.include?(kind) }

          raise CricketError, "No connection fits '#{side}' in the rule '#{rule}'. There are: " \
                              "#{pieces.map { |p| "#{p.name} with #{p.kinds.uniq.first(12).join(', ')}" }.join('; ')}"
        end
      end
    end

    # How far a place lies from the nearest of some shapes. Those whose ball is further away are skipped.
    def nearness(shapes)
      ways = shapes.map do |g|
        lo, hi = FrameTools.bounds(FrameTools.points_of(g))
        raise CricketError, 'The guide has no points' unless lo

        target = SurfaceMap::Target.new(g) unless g.is_a?(V3) || g.is_a?(Curve)
        [g, target, lo.lerp(hi, 0.5), lo.distance(hi) / 2]
      end
      lambda do |p|
        best = Float::INFINITY
        ways.each do |g, target, middle, reach|
          l = middle.distance(p)
          next if l - reach >= best

          l = target ? target.nearest(p).point.distance(p) : g.closest(p)[2] unless g.is_a?(V3)
          best = l if l < best
        end
        best
      end
    end

    # ---- shapes without dents --------------------------------------------------------------------

    # The solids that stand for a closed mesh in the tests.
    def solids(mesh)
      whole = Solid.new(mesh)
      return [whole] if whole.plain?

      pieces = undented(mesh)
      pieces ? pieces.map { |m| Solid.new(m) } : [whole]
    end

    # Cuts along a face at every dent, until none is left. nil when that takes too many pieces.
    def undented(mesh)
      todo = [mesh]
      done = []
      while (m = todo.shift)
        return nil if todo.size + done.size >= MOST_PIECES

        plane = dent(m)
        next done << m unless plane

        halves = Fabrication.cut(m, plane).first(2).compact
        return nil if halves.size < 2

        todo.concat(halves.flat_map { |h| Voronoi3.shells(h.weld(1e-3)) })
      end
      good = done.all? { |m| m.closed? && m.volume.positive? } && (done.sum(&:volume) - mesh.volume).abs < mesh.volume * 1e-5
      good && done.all? { |m| Solid.new(m).plain? } ? done : nil
    rescue CricketError
      nil
    end

    # The plane of a face that meets another at an inner edge.
    def dent(mesh)
      n = mesh.verts.size
      edges = mesh.half_edges or return nil
      normals = mesh.faces.each_index.map { |i| mesh.face_normal(i) }
      edges.each do |k, f|
        a, b = k.divmod(n)
        g = edges[(b * n) + a] or return nil
        next if normals[f].cross(normals[g]).dot(mesh.verts[b] - mesh.verts[a]) > -1e-5 * mesh.verts[a].distance(mesh.verts[b])

        return Frame.from_normal(mesh.verts[a], normals[f])
      end
      nil
    end

    def place(frame) = [*frame.x.to_a, *frame.y.to_a, *frame.z.to_a, *frame.origin.to_a]
    def xform(m) = Xform.new([V3.new(m[0], m[1], m[2]), V3.new(m[3], m[4], m[5]), V3.new(m[6], m[7], m[8]), V3.new(m[9], m[10], m[11])])
    def frame(m) = Frame.new(V3.new(m[9], m[10], m[11]), V3.new(m[0], m[1], m[2]), V3.new(m[3], m[4], m[5]))

    # b first, then a.
    def join(a, b)
      a0, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11 = a
      b0, b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11 = b
      [(a0 * b0) + (a3 * b1) + (a6 * b2), (a1 * b0) + (a4 * b1) + (a7 * b2), (a2 * b0) + (a5 * b1) + (a8 * b2),
       (a0 * b3) + (a3 * b4) + (a6 * b5), (a1 * b3) + (a4 * b4) + (a7 * b5), (a2 * b3) + (a5 * b4) + (a8 * b5),
       (a0 * b6) + (a3 * b7) + (a6 * b8), (a1 * b6) + (a4 * b7) + (a7 * b8), (a2 * b6) + (a5 * b7) + (a8 * b8),
       (a0 * b9) + (a3 * b10) + (a6 * b11) + a9, (a1 * b9) + (a4 * b10) + (a7 * b11) + a10, (a2 * b9) + (a5 * b10) + (a8 * b11) + a11]
    end

    def undo(m)
      x, y, z = m[9], m[10], m[11]
      [m[0], m[3], m[6], m[1], m[4], m[7], m[2], m[5], m[8],
       -((m[0] * x) + (m[1] * y) + (m[2] * z)), -((m[3] * x) + (m[4] * y) + (m[5] * z)), -((m[6] * x) + (m[7] * y) + (m[8] * z))]
    end

    # Points as [x, y, z, x, y, z, ...], moved.
    def carry(m, pts)
      m0, m1, m2, m3, m4, m5, m6, m7, m8, m9, m10, m11 = m
      out = Array.new(pts.size)
      i = 0
      n = pts.size
      while i < n
        x = pts[i]
        y = pts[i + 1]
        z = pts[i + 2]
        out[i] = (m0 * x) + (m3 * y) + (m6 * z) + m9
        out[i + 1] = (m1 * x) + (m4 * y) + (m7 * z) + m10
        out[i + 2] = (m2 * x) + (m5 * y) + (m8 * z) + m11
        i += 3
      end
      out
    end

    def bounds(pts)
      x0 = y0 = z0 = Float::INFINITY
      x1 = y1 = z1 = -Float::INFINITY
      i = 0
      while i < pts.size
        x = pts[i]
        y = pts[i + 1]
        z = pts[i + 2]
        x0 = x if x < x0
        x1 = x if x > x1
        y0 = y if y < y0
        y1 = y if y > y1
        z0 = z if z < z0
        z1 = z if z > z1
        i += 3
      end
      [x0, y0, z0, x1, y1, z1]
    end

    def meet?(a, b) = a[0] < b[3] && b[0] < a[3] && a[1] < b[4] && b[1] < a[4] && a[2] < b[5] && b[2] < a[5]

    # ---- one part -------------------------------------------------------------------------

    # What the designer defines: a shape, where it connects, and the solids used to test for collisions.
    class Piece
      attr_reader :name, :shape, :joints, :kinds, :solids, :corners, :box

      # meshes: closed meshes that take up the room of the part.
      def initialize(name, shape, joints, kinds, meshes)
        @name = name
        @shape = shape
        @joints = joints.freeze
        @kinds = kinds.freeze
        @solids = meshes.flat_map { |m| Assembly.solids(m) }.freeze
        @corners = meshes.flat_map { |m| m.verts.first(300).flat_map(&:to_a) }.freeze
        @box = solids.size == 1 ? solids[0].box : Box.around(solids.flat_map { |s| s.mesh.verts }, solids.flat_map(&:directions))
        freeze
      end

      # Are the solids nothing more than the box?
      def boxy? = @solids.size == 1 && @solids[0].boxy?

      def inspect = "Part #{@name}, #{@joints.size} connections (#{@kinds.uniq.first(8).join(', ')})"
    end

    # The smallest box round some points that has a side along one of the faces: middle, axes and half sizes.
    Box = Struct.new(:middle, :axes, :half) do
      def self.around(points, directions)
        frames = [Frame.new] + directions.first(12).flat_map { |n| directions.filter_map { |d| FrameTools.frame(V3::O, n, d) if n.dot(d).abs < 0.99 } }.first(60)
        frames.map do |f|
          a = [f.x, f.y, f.z]
          spans = a.map { |d| points.map { |p| p.dot(d) }.minmax }
          [spans.reduce(1.0) { |v, (lo, hi)| v * (hi - lo) }, a, spans]
        end.min_by.with_index { |(v, _, _), i| [v.round(6), i] }.then do |_, a, spans|
          half = spans.map { |lo, hi| (hi - lo) / 2 }
          new(a.zip(spans).sum(V3::O) { |d, (lo, hi)| d * ((lo + hi) / 2) }, a, half)
        end
      end

      def volume = 8 * half.reduce(:*)
      def reach = Math.sqrt(half.sum { |h| h * h })
    end

    # A closed mesh, prepared for testing against others.
    class Solid
      AXES = 80 # with more directions than this, edges against faces is quicker
      attr_reader :mesh, :box, :points, :tris, :edges, :planes, :directions, :bounds

      def initialize(mesh)
        @mesh = mesh
        @points = mesh.verts.flat_map(&:to_a).freeze
        @bounds = Assembly.bounds(@points)
        normals = mesh.faces.each_index.map { |i| mesh.loops(i).sum(V3::O) { |l| Poly.area_vector(mesh.points_of(l)) }.normalize }
        @edges = sharp_edges(normals)
        along = distinct(@edges.map { |a, b| (mesh.verts[b] - mesh.verts[a]).normalize }, true)
        order = mesh.faces.each_index.sort_by { |i| -mesh.face_area(i) }
        @directions = distinct(order.map { |i| normals[i] }, true).first(24) + along.first(12)
        @box = Box.around(mesh.verts, @directions)
        @home = Assembly.stand(@box, HOME)
        size = @box.reach
        faces = distinct(normals, false)
        @planes = faces.map { |n| [n.x, n.y, n.z, mesh.verts.map { |p| p.dot(n) }.max] }
        dents = mesh.faces.each_index.any? { |i| mesh.verts.any? { |p| (p - mesh.verts[mesh.faces[i][0]]).dot(normals[i]) > size * 1e-6 } }
        @along = along.map(&:to_a)
        @axes = dents ? nil : @planes.size + @along.size
        @tris = mesh.triangles.map { |t| t.map { |i| i * 3 } }
        @boxy = !dents && mesh.volume > @box.volume * 0.99999
        @shells = Voronoi3.shells(mesh).map { |m| mesh.verts.index(m.verts[0]) * 3 }
        @tests = @shells | Array.new([mesh.verts.size, 8].min) { |i| i * 3 }
      end

      # home: its box where it was drawn. tests: a corner of every shell, and a few more.
      attr_reader :along, :shells, :home, :tests

      def boxy? = @boxy
      # Without dents?
      def plain? = !@axes.nil?
      def few_axes?(other) = @axes && other.axes && @planes.size + other.planes.size + (@along.size * other.along.size) <= AXES

      # The points moved inwards by the slack.
      def shrunk(slack)
        @shrunk ||= {}
        @shrunk[slack] ||= begin
          push = Solids.corner_push(@mesh)
          @mesh.verts.each_with_index.flat_map { |p, i| (p - (push[i] * slack)).to_a }
        end
      end

      # Does a ball of this size round the point lie inside?
      def deep?(x, y, z, slack)
        return @planes.all? { |a, b, c, d| (a * x) + (b * y) + (c * z) < d - slack } if @axes

        pts = shrunk(slack)
        Assembly.inside?(pts, @tris, @bounds, x, y, z)
      end

      protected

      attr_reader :axes

      private

      # Edges between faces that lie in one plane do not matter.
      def sharp_edges(normals)
        n = @mesh.verts.size
        h = @mesh.half_edges
        h.filter_map do |k, f|
          a, b = k.divmod(n)
          [a, b] if a < b && normals[f].dot(normals[h[(b * n) + a]]) < 0.999999
        end
      end

      def distinct(list, both_ways)
        seen = {}
        list.select do |v|
          v = -v if both_ways && [v.x, v.y, v.z].find { |c| c.abs > 1e-6 }&.negative?
          k = v.to_a.map { |c| (c * 1e5).round }
          !seen.key?(k) && (seen[k] = true)
        end
      end
    end

    # ---- do they collide? ---------------------------------------------------------------------

    # Do two parts, standing at ma and mb, overlap by more than the slack?
    def collide?(a, ma, b, mb, slack)
      return false if boxes_apart?(stand(a.box, ma), stand(b.box, mb), slack)
      return true if a.boxy? && b.boxy?

      m = join(undo(mb), ma)
      a.solids.any? do |p|
        box = stand(p.box, m)
        b.solids.any? do |q|
          next false if boxes_apart?(box, q.home, slack)
          next true if p.boxy? && q.boxy?

          p.few_axes?(q) ? !axes_apart?(p, q, m, slack) : cross?(p, q, m, slack)
        end
      end
    end

    # A box standing at m, as 15 numbers: middle, half sizes, axes.
    def stand(box, m)
      c = box.middle
      [(m[0] * c.x) + (m[3] * c.y) + (m[6] * c.z) + m[9], (m[1] * c.x) + (m[4] * c.y) + (m[7] * c.z) + m[10], (m[2] * c.x) + (m[5] * c.y) + (m[8] * c.z) + m[11],
       *box.half, *box.axes.flat_map { |v| [(m[0] * v.x) + (m[3] * v.y) + (m[6] * v.z), (m[1] * v.x) + (m[4] * v.y) + (m[7] * v.z), (m[2] * v.x) + (m[5] * v.y) + (m[8] * v.z)] }]
    end

    # Is there a direction in which two standing boxes lie apart? The 15 that can matter are tried.
    def boxes_apart?(a, b, slack)
      ox, oy, oz, ha, hb, hc, a0, a1, a2, b0, b1, b2, c0, c1, c2 = a
      dx, dy, dz, hp, hq, hr, p0, p1, p2, q0, q1, q2, r0, r1, r2 = b
      dx -= ox
      dy -= oy
      dz -= oz
      tx = (dx * a0) + (dy * a1) + (dz * a2)
      ty = (dx * b0) + (dy * b1) + (dz * b2)
      tz = (dx * c0) + (dy * c1) + (dz * c2)
      r00 = (a0 * p0) + (a1 * p1) + (a2 * p2)
      r10 = (b0 * p0) + (b1 * p1) + (b2 * p2)
      r20 = (c0 * p0) + (c1 * p1) + (c2 * p2)
      r01 = (a0 * q0) + (a1 * q1) + (a2 * q2)
      r11 = (b0 * q0) + (b1 * q1) + (b2 * q2)
      r21 = (c0 * q0) + (c1 * q1) + (c2 * q2)
      r02 = (a0 * r0) + (a1 * r1) + (a2 * r2)
      r12 = (b0 * r0) + (b1 * r1) + (b2 * r2)
      r22 = (c0 * r0) + (c1 * r1) + (c2 * r2)
      s00 = r00.abs
      s10 = r10.abs
      s20 = r20.abs
      s01 = r01.abs
      s11 = r11.abs
      s21 = r21.abs
      s02 = r02.abs
      s12 = r12.abs
      s22 = r22.abs
      return true if tx.abs > ha + (hp * s00) + (hq * s01) + (hr * s02) - slack
      return true if ty.abs > hb + (hp * s10) + (hq * s11) + (hr * s12) - slack
      return true if tz.abs > hc + (hp * s20) + (hq * s21) + (hr * s22) - slack
      return true if ((tx * r00) + (ty * r10) + (tz * r20)).abs > hp + (ha * s00) + (hb * s10) + (hc * s20) - slack
      return true if ((tx * r01) + (ty * r11) + (tz * r21)).abs > hq + (ha * s01) + (hb * s11) + (hc * s21) - slack
      return true if ((tx * r02) + (ty * r12) + (tz * r22)).abs > hr + (ha * s02) + (hb * s12) + (hc * s22) - slack

      # Square to an edge of each. Nothing new when the two edges are parallel.
      (l = 1 - (r00 * r00)) > 1e-6 && ((tz * r10) - (ty * r20)).abs > (hb * s20) + (hc * s10) + (hq * s02) + (hr * s01) - (slack * Math.sqrt(l)) ||
        (l = 1 - (r01 * r01)) > 1e-6 && ((tz * r11) - (ty * r21)).abs > (hb * s21) + (hc * s11) + (hp * s02) + (hr * s00) - (slack * Math.sqrt(l)) ||
        (l = 1 - (r02 * r02)) > 1e-6 && ((tz * r12) - (ty * r22)).abs > (hb * s22) + (hc * s12) + (hp * s01) + (hq * s00) - (slack * Math.sqrt(l)) ||
        (l = 1 - (r10 * r10)) > 1e-6 && ((tx * r20) - (tz * r00)).abs > (ha * s20) + (hc * s00) + (hq * s12) + (hr * s11) - (slack * Math.sqrt(l)) ||
        (l = 1 - (r11 * r11)) > 1e-6 && ((tx * r21) - (tz * r01)).abs > (ha * s21) + (hc * s01) + (hp * s12) + (hr * s10) - (slack * Math.sqrt(l)) ||
        (l = 1 - (r12 * r12)) > 1e-6 && ((tx * r22) - (tz * r02)).abs > (ha * s22) + (hc * s02) + (hp * s11) + (hq * s10) - (slack * Math.sqrt(l)) ||
        (l = 1 - (r20 * r20)) > 1e-6 && ((ty * r00) - (tx * r10)).abs > (ha * s10) + (hb * s00) + (hq * s22) + (hr * s21) - (slack * Math.sqrt(l)) ||
        (l = 1 - (r21 * r21)) > 1e-6 && ((ty * r01) - (tx * r11)).abs > (ha * s11) + (hb * s01) + (hp * s22) + (hr * s20) - (slack * Math.sqrt(l)) ||
        ((l = 1 - (r22 * r22)) > 1e-6 && ((ty * r02) - (tx * r12)).abs > (ha * s12) + (hb * s02) + (hp * s21) + (hq * s20) - (slack * Math.sqrt(l)))
    end

    # The same for any two shapes without dents. m brings p to where q lies.
    def axes_apart?(p, q, m, slack)
      pts = carry(m, p.points)
      others = q.points
      return true if q.planes.any? { |x, y, z, d| lowest(pts, x, y, z) > d - slack }
      return false if deep_inside?(q.planes, pts, slack) || deep_inside?(p.planes, carry(undo(m), others), slack) # usual when they do collide

      ways = p.planes.any? do |x, y, z, d|
        u = (m[0] * x) + (m[3] * y) + (m[6] * z)
        v = (m[1] * x) + (m[4] * y) + (m[7] * z)
        w = (m[2] * x) + (m[5] * y) + (m[8] * z)
        lowest(others, u, v, w) > d + (u * m[9]) + (v * m[10]) + (w * m[11]) - slack
      end
      return true if ways

      p.along.any? do |x, y, z|
        u = (m[0] * x) + (m[3] * y) + (m[6] * z)
        v = (m[1] * x) + (m[4] * y) + (m[7] * z)
        w = (m[2] * x) + (m[5] * y) + (m[8] * z)
        q.along.any? do |a, b, c|
          i = (v * c) - (w * b)
          j = (w * a) - (u * c)
          k = (u * b) - (v * a)
          l = Math.sqrt((i * i) + (j * j) + (k * k))
          next false if l < 1e-3

          i /= l
          j /= l
          k /= l
          lo, hi = span(pts, i, j, k)
          from, to = span(others, i, j, k)
          lo > to - slack || from > hi - slack
        end
      end
    end

    # Is one of the points inside all the planes?
    def deep_inside?(planes, pts, slack)
      i = 0
      while i < pts.size
        x = pts[i]
        y = pts[i + 1]
        z = pts[i + 2]
        return true if planes.all? { |a, b, c, d| (a * x) + (b * y) + (c * z) < d - slack }

        i += 3
      end
      false
    end

    def span(pts, x, y, z)
      low = Float::INFINITY
      high = -low
      i = 0
      n = pts.size
      while i < n
        d = (pts[i] * x) + (pts[i + 1] * y) + (pts[i + 2] * z)
        low = d if d < low
        high = d if d > high
        i += 3
      end
      [low, high]
    end

    def lowest(pts, x, y, z)
      low = Float::INFINITY
      i = 0
      n = pts.size
      while i < n
        d = (pts[i] * x) + (pts[i + 1] * y) + (pts[i + 2] * z)
        low = d if d < low
        i += 3
      end
      low
    end

    # For any closed shapes: p is made smaller by the slack. They collide when an edge of one goes through a face of the
    # other, or when one lies inside the other.
    def cross?(p, q, m, slack)
      pts = carry(m, p.shrunk(slack))
      box = bounds(pts)
      return false unless meet?(box, q.bounds)

      pierce?(pts, p.edges, near_faces(q.points, q.tris, box)) || pierce?(q.points, q.edges, near_faces(pts, p.tris, q.bounds)) ||
        p.shells.any? { |i| inside?(q.points, q.tris, q.bounds, pts[i], pts[i + 1], pts[i + 2]) } ||
        q.shells.any? { |i| inside?(pts, p.tris, box, q.points[i], q.points[i + 1], q.points[i + 2]) }
    end

    # The triangles that reach into a box, each with its own box and plane.
    def near_faces(pts, tris, box)
      x0, y0, z0, x1, y1, z1 = box
      tris.filter_map do |a, b, c|
        ax = pts[a]
        bx = pts[b]
        cx = pts[c]
        next if (ax < x0 && bx < x0 && cx < x0) || (ax > x1 && bx > x1 && cx > x1)

        ay = pts[a + 1]
        by = pts[b + 1]
        cy = pts[c + 1]
        next if (ay < y0 && by < y0 && cy < y0) || (ay > y1 && by > y1 && cy > y1)

        az = pts[a + 2]
        bz = pts[b + 2]
        cz = pts[c + 2]
        next if (az < z0 && bz < z0 && cz < z0) || (az > z1 && bz > z1 && cz > z1)

        face(ax, ay, az, bx, by, bz, cx, cy, cz)
      end
    end

    # [box, normal and distance, corners and the ways inwards]: all that is needed to see whether an edge goes through.
    def face(ax, ay, az, bx, by, bz, cx, cy, cz)
      ux = bx - ax
      uy = by - ay
      uz = bz - az
      vx = cx - ax
      vy = cy - ay
      vz = cz - az
      nx = (uy * vz) - (uz * vy)
      ny = (uz * vx) - (ux * vz)
      nz = (ux * vy) - (uy * vx)
      l2 = (nx * nx) + (ny * ny) + (nz * nz)
      return nil if l2 < 1e-16

      # Turned so that the dot product with a point gives its share of b and of c.
      sx = ((vy * nz) - (vz * ny)) / l2
      sy = ((vz * nx) - (vx * nz)) / l2
      sz = ((vx * ny) - (vy * nx)) / l2
      tx = ((ny * uz) - (nz * uy)) / l2
      ty = ((nz * ux) - (nx * uz)) / l2
      tz = ((nx * uy) - (ny * ux)) / l2
      x0, x1 = [ax, bx, cx].minmax
      y0, y1 = [ay, by, cy].minmax
      z0, z1 = [az, bz, cz].minmax
      [x0, y0, z0, x1, y1, z1, nx, ny, nz, (nx * ax) + (ny * ay) + (nz * az), sx, sy, sz, (sx * ax) + (sy * ay) + (sz * az),
       tx, ty, tz, (tx * ax) + (ty * ay) + (tz * az)]
    end

    def pierce?(pts, edges, faces)
      return false if faces.empty?

      edges.any? do |a, b|
        a *= 3
        b *= 3
        through?(pts[a], pts[a + 1], pts[a + 2], pts[b], pts[b + 1], pts[b + 2], faces)
      end
    end

    # Does the line from p to q go through one of the faces?
    def through?(px, py, pz, qx, qy, qz, faces)
      faces.each do |f|
        next if (px < f[0] && qx < f[0]) || (px > f[3] && qx > f[3]) || (py < f[1] && qy < f[1]) || (py > f[4] && qy > f[4]) ||
                (pz < f[2] && qz < f[2]) || (pz > f[5] && qz > f[5])

        d = (f[6] * px) + (f[7] * py) + (f[8] * pz) - f[9]
        e = (f[6] * qx) + (f[7] * qy) + (f[8] * qz) - f[9]
        next unless d * e < 0

        t = d / (d - e)
        x = px + ((qx - px) * t)
        y = py + ((qy - py) * t)
        z = pz + ((qz - pz) * t)
        u = (f[10] * x) + (f[11] * y) + (f[12] * z) - f[13]
        next if u < -1e-9

        v = (f[14] * x) + (f[15] * y) + (f[16] * z) - f[17]
        return true if v >= -1e-9 && u + v <= 1 + 1e-9
      end
      false
    end

    # Adds up the angle every triangle covers, seen from the point.
    def inside?(pts, tris, box, x, y, z)
      return false if x <= box[0] || y <= box[1] || z <= box[2] || x >= box[3] || y >= box[4] || z >= box[5]

      sum = 0.0
      tris.each do |a, b, c|
        ax = pts[a] - x
        ay = pts[a + 1] - y
        az = pts[a + 2] - z
        bx = pts[b] - x
        by = pts[b + 1] - y
        bz = pts[b + 2] - z
        cx = pts[c] - x
        cy = pts[c + 1] - y
        cz = pts[c + 2] - z
        la = Math.sqrt((ax * ax) + (ay * ay) + (az * az))
        lb = Math.sqrt((bx * bx) + (by * by) + (bz * bz))
        lc = Math.sqrt((cx * cx) + (cy * cy) + (cz * cz))
        sum += Math.atan2((ax * ((by * cz) - (bz * cy))) + (ay * ((bz * cx) - (bx * cz))) + (az * ((bx * cy) - (by * cx))),
                          (la * lb * lc) + (((ax * bx) + (ay * by) + (az * bz)) * lc) + (((bx * cx) + (by * cy) + (bz * cz)) * la) +
                          (((cx * ax) + (cy * ay) + (cz * az)) * lb))
      end
      sum.abs > Math::PI
    end

    # ---- what stands around -------------------------------------------------------------------------

    # A boundary or an obstacle: any mesh, however large, that stays where it is.
    class Wall
      attr_reader :closed

      def initialize(mesh)
        m = mesh.weld(1e-3)
        @closed = m.closed?
        @pts = m.verts.flat_map(&:to_a)
        @bounds = Assembly.bounds(@pts)
        @tris = m.triangles.map { |t| t.map { |i| i * 3 } }
        @faces = @tris.filter_map { |a, b, c| Assembly.face(*@pts[a, 3], *@pts[b, 3], *@pts[c, 3]) }
        @edges = m.edges.map { |a, b| [*@pts[a * 3, 3], *@pts[b * 3, 3]] }
        @corners = @closed ? Voronoi3.shells(m).map { |s| s.verts[0].to_a } : []
        size = (0..2).map { |k| @bounds[k + 3] - @bounds[k] }.max
        @cell = [size / Math.cbrt(@tris.size * 3.0).clamp(1, 60), 1e-6].max
        @near_faces = sort_in(@faces) { |f| f }
        @near_edges = sort_in(@edges) { |e| [*[0, 1, 2].map { |k| [e[k], e[k + 3]].min }, *[0, 1, 2].map { |k| [e[k], e[k + 3]].max }] }
        # For the lines straight up: the triangles over each square of a flat grid, with the box round each.
        @square = [size / Math.sqrt(@tris.size).clamp(1, 120), 1e-6].max
        @columns = {}
        @tris.each do |t|
          x0, x1 = t.map { |i| @pts[i] }.minmax
          y0, y1 = t.map { |i| @pts[i + 1] }.minmax
          entry = [t, x0, y0, x1, y1, t.map { |i| @pts[i + 2] }.max]
          (x0 / @square).floor.upto((x1 / @square).floor) { |x| (y0 / @square).floor.upto((y1 / @square).floor) { |y| (@columns[[x, y]] ||= []) << entry } }
        end
      end

      # Does the part standing at m run into this? within: it must lie inside instead.
      def blocks?(piece, m, slack, within)
        piece.solids.any? do |s|
          pts = Assembly.carry(m, s.shrunk(slack))
          box = Assembly.bounds(pts)
          next within unless Assembly.meet?(box, @bounds)
          # A corner on the wrong side settles it.
          next true if @closed && s.tests.any? { |i| inside?(pts[i], pts[i + 1], pts[i + 2]) != within }

          Assembly.pierce?(pts, s.edges, pick(@near_faces, box)) || edges_through?(pts, s.tris, box) ||
            @corners.any? { |c| Assembly.inside?(pts, s.tris, box, *c) }
        end
      end

      # Counts how often a line straight up goes through the faces.
      def inside?(x, y, z)
        return false if z <= @bounds[2] || z >= @bounds[5]

        above = 0
        @columns[[(x / @square).floor, (y / @square).floor]]&.each do |t, x0, y0, x1, y1, z1|
          next if z1 <= z || x < x0 || x > x1 || y < y0 || y > y1

          odd = false
          i = t[2]
          t.each do |j|
            # Always from the lower number to the higher, so that two neighbours agree about the edge they share.
            a, b = i < j ? [i, j] : [j, i]
            ay = @pts[a + 1]
            by = @pts[b + 1]
            odd = !odd if (ay > y) != (by > y) && x < @pts[a] + ((@pts[b] - @pts[a]) * (y - ay) / (by - ay))
            i = j
          end
          above += 1 if odd && height(t, x, y) > z
        end
        above.odd?
      end

      private

      def height(t, x, y)
        a, b, c = t
        ax = @pts[a]
        ay = @pts[a + 1]
        ux = @pts[b] - ax
        uy = @pts[b + 1] - ay
        vx = @pts[c] - ax
        vy = @pts[c + 1] - ay
        d = (ux * vy) - (uy * vx)
        s = (((x - ax) * vy) - ((y - ay) * vx)) / d
        r = ((ux * (y - ay)) - (uy * (x - ax))) / d
        @pts[a + 2] + (s * (@pts[b + 2] - @pts[a + 2])) + (r * (@pts[c + 2] - @pts[a + 2]))
      end

      def sort_in(list)
        cells = {}
        list.each { |e| each_cell(yield(e)) { |k| (cells[k] ||= []) << e } }
        cells
      end

      def each_cell(box)
        (box[0] / @cell).floor.upto((box[3] / @cell).floor) do |x|
          (box[1] / @cell).floor.upto((box[4] / @cell).floor) do |y|
            (box[2] / @cell).floor.upto((box[5] / @cell).floor) { |z| yield [x, y, z] }
          end
        end
      end

      def pick(cells, box)
        # Only the part of the box that can meet anything.
        both = [*(0..2).map { |k| [box[k], @bounds[k]].max }, *(3..5).map { |k| [box[k], @bounds[k]].min }]
        found = []
        each_cell(both) { |k| list = cells[k] and found.concat(list) }
        found.uniq(&:object_id)
      end

      def edges_through?(pts, tris, box)
        edges = pick(@near_edges, box)
        return false if edges.empty?

        faces = Assembly.near_faces(pts, tris, @bounds)
        edges.any? { |e| Assembly.through?(*e, faces) }
      end
    end

    # ---- putting them together ------------------------------------------------------------------------

    # The least first.
    class Queue
      def initialize = @list = []
      def empty? = @list.empty?

      def push(key, value)
        i = @list.size
        @list << [key, value]
        while i.positive? && @list[up = (i - 1) / 2][0] > key
          @list[i], @list[up] = @list[up], @list[i]
          i = up
        end
      end

      def pop
        top = @list[0]
        last = @list.pop
        return top[1] if @list.empty?

        @list[0] = last
        i = 0
        loop do
          k = (2 * i) + 1
          break if k >= @list.size

          k += 1 if k + 1 < @list.size && @list[k + 1][0] < @list[k][0]
          break if @list[k][0] >= last[0]

          @list[i], @list[k] = @list[k], @list[i]
          i = k
        end
        top[1]
      end
    end

    # One way to add a part: which part, by which connection, and where that puts it seen from the part it joins.
    Way = Struct.new(:piece, :joint, :place)
    Placed = Struct.new(:piece, :place, :parent, :joint, :step, :used, :cluster)

    class Builder
      TRIES = 60 # places tried at one connection
      MOST = 120_000 # places tried in all
      attr_reader :parts

      # score: gives a number for a place, the lowest is filled first. nil: by chance.
      def initialize(pieces, rules: nil, turns: [0], shares: nil, slack: 1.0, wander: 0.0, boundary: nil, obstacles: [], seed: 1, score: nil)
        @pieces = pieces
        @rules = rules
        @turns = turns
        @shares = shares || Array.new(pieces.size, 1.0)
        @slack = [slack, *pieces.map { |p| p.solids.flat_map { |s| s.box.half }.min * 0.2 }].min
        @boundary = boundary
        @obstacles = obstacles
        @rng = Rng.new(seed)
        @score = score
        @size = pieces.sum { |p| p.box.reach * 2 } / pieces.size
        @wander = wander * @size
        long = pieces.map { |p| p.box.half.sort }
        @cell = [long.sum { |h| h[2] } / long.size * 0.8, long.sum { |h| h[1] } / long.size * 2].max
        @cells = {}
        @boxes = []
        @stand = []
        @seen = []
        @tag = 0
        @tried = 0
        @parts = []
        @spots = {}
        @probes = {}
        @known = {}
        @open = [] # for every start, its free connections
      end

      # The clusters of several starts take turns.
      def run(starts, count)
        starts.first(count).each do |f|
          m = Assembly.place(f)
          next unless free?(@pieces[0], m, nil)

          @open << (@score ? Queue.new : [])
          add(0, m, -1, nil, 0, @open.size - 1)
        end
        while @parts.size < count && !tired?
          busy = @open.reject(&:empty?)
          break if busy.empty?

          busy.each do |list|
            before = @parts.size
            grow(*take(list)) until list.empty? || @parts.size > before || tired?
            break if @parts.size >= count
          end
        end
        self
      end

      def tired? = @tried >= MOST
      # Did no connection offer a single place?
      def stuck? = @spots.any? && @spots.each_value.all?(&:empty?)

      # The connections nothing is joined to: [part, connection, plane]. Two that meet by chance count as joined.
      def loose
        all = @parts.each_with_index.flat_map do |p, i|
          x = Assembly.xform(p.place)
          @pieces[p.piece].joints.each_index.reject { |k| p.used[k] }.map { |k| [i, k, @pieces[p.piece].joints[k].transform(x)] }
        end
        near = PointHash.new([@slack * 2, @size * 1e-3].max)
        all.each { |j| near.add(j[2].origin, j) }
        all.reject { |i, _, f| near.near(f.origin) { |o| o[0] != i && o[2].z.dot(f.z) < -0.999 } }
      end

      private

      def take(list)
        return list.pop if @score

        i = @rng.below(list.size)
        list[i], list[-1] = list[-1], list[i]
        list.pop
      end

      def grow(part, joint)
        p = @parts[part]
        spots = spots_at(p.piece, joint)
        return if spots.empty? || probes(p.piece, joint).any? { |q| taken?(*Assembly.carry(p.place, q), part) }

        keyed = spots.each_with_index.map do |ways, k|
          w = ways[0]
          m = Assembly.join(p.place, w.place) if @score
          key = @score ? @score.call(middle(w.piece, m)) + (@wander * @rng.float) : -Math.log(1 - @rng.float) / (@shares[w.piece] * ways.size)
          [key, k, m]
        end
        keyed.sort_by!(&:first)
        keyed.first(TRIES).each do |_, k, m|
          w = spots[k][0]
          next unless free?(@pieces[w.piece], m || Assembly.join(p.place, w.place), part)

          w = spots[k][@rng.below(spots[k].size)]
          p.used[joint] = true
          return add(w.piece, Assembly.join(p.place, w.place), part, w.joint, p.step + 1, p.cluster)
        end
      end

      def middle(piece, m)
        c = @pieces[piece].box.middle
        V3.new((m[0] * c.x) + (m[3] * c.y) + (m[6] * c.z) + m[9], (m[1] * c.x) + (m[4] * c.y) + (m[7] * c.z) + m[10], (m[2] * c.x) + (m[5] * c.y) + (m[8] * c.z) + m[11])
      end

      # Every way to join a part here that the rules allow and that does not run into the part it joins. Ways that put
      # an equal solid in the same place come together, so that they are tested only once.
      def spots_at(piece, joint)
        @spots[[piece, joint]] ||= begin
          me = @pieces[piece]
          at = me.joints[joint]
          face = Frame.new(at.origin, -at.x, at.y)
          ways = @pieces.each_with_index.flat_map do |other, q|
            next [] unless @shares[q].positive?

            other.joints.each_with_index.flat_map do |j, k|
              next [] unless allowed?(me, joint, other, k)

              back = Assembly.undo(Assembly.place(j))
              @turns.map { |t| Way.new(q, k, Assembly.join(Assembly.place(face.spin(-t)), back)) }
            end
          end
          ways = ways.group_by { |w| [w.piece, Assembly.carry(w.place, @pieces[w.piece].corners).each_slice(3).map { |c| c.map { |v| (v * 10 / @slack).round } }.sort] }.values
          ways.reject { |same| Assembly.collide?(@pieces[same[0].piece], same[0].place, me, HOME, @slack) }
        end
      end

      # Points just outside a connection that lie well inside every part that could go there. When one of them is taken,
      # nothing can be joined.
      def probes(piece, joint)
        @probes[[piece, joint]] ||= begin
          j = @pieces[piece].joints[joint]
          [@slack * 3, @size * 0.05, @size * 0.15].map { |h| (j.origin + (j.z * h)).to_a }.select do |q|
            spots_at(piece, joint).all? do |ways|
              at = Assembly.carry(Assembly.undo(ways[0].place), q)
              @pieces[ways[0].piece].solids.any? { |s| s.deep?(*at, @slack) }
            end
          end
        end
      end

      def taken?(x, y, z, but)
        @cells[cell((x / @cell).floor, (y / @cell).floor, (z / @cell).floor)]&.any? do |i|
          next if i == but

          b = @boxes[i]
          next if x < b[0] || y < b[1] || z < b[2] || x > b[3] || y > b[4] || z > b[5]

          o = @parts[i]
          at = Assembly.carry(Assembly.undo(o.place), [x, y, z])
          @pieces[o.piece].solids.any? { |s| s.deep?(*at, @slack) }
        end
      end

      def allowed?(a, i, b, j) = @rules.nil? || @rules.any? { |from, to| fits_rule?(from, a, i) && fits_rule?(to, b, j) }
      def fits_rule?((name, kind), piece, joint) = (name.nil? || name == piece.name) && kind == piece.kinds[joint]

      def free?(piece, m, parent)
        @tried += 1
        @standing = Assembly.stand(piece.box, m)
        box = around(@standing)

        # What was in the way last time often still is.
        return false if @last && @last != parent && @last < @parts.size && hits?(piece, m, box, @last)

        @tag += 1
        each_cell(box) do |k|
          @cells[k]&.each do |i|
            next if @seen[i] == @tag

            @seen[i] = @tag
            next if i == parent || i == @last || !hits?(piece, m, box, i)

            @last = i
            return false
          end
        end
        !(@boundary && @boundary.blocks?(piece, m, @slack, true)) && @obstacles.none? { |o| o.blocks?(piece, m, @slack, false) }
      end

      # Equal parts often lie next to each other in the same way, so answers are kept.
      def hits?(piece, m, box, i)
        return false unless Assembly.meet?(box, @boxes[i])

        o = @parts[i]
        other = @pieces[o.piece]
        return false if Assembly.boxes_apart?(@standing, @stand[i], @slack)
        return true if piece.boxy? && other.boxy?

        r = Assembly.join(Assembly.undo(o.place), m)
        key = [piece.object_id, o.piece, *r.first(9).map { |v| (v * 1e5).round }, *r.last(3).map { |v| (v * 100 / @slack).round }]
        return @known[key] if @known.key?(key)

        @known[key] = Assembly.collide?(piece, r, other, HOME, @slack)
      end

      # The box square to the axes round a standing one.
      def around((x, y, z, a, b, c, *n))
        dx = (n[0].abs * a) + (n[3].abs * b) + (n[6].abs * c)
        dy = (n[1].abs * a) + (n[4].abs * b) + (n[7].abs * c)
        dz = (n[2].abs * a) + (n[5].abs * b) + (n[8].abs * c)
        [x - dx, y - dy, z - dz, x + dx, y + dy, z + dz]
      end

      def each_cell(box)
        y0 = (box[1] / @cell).floor
        y1 = (box[4] / @cell).floor
        z0 = (box[2] / @cell).floor
        z1 = (box[5] / @cell).floor
        (box[0] / @cell).floor.upto((box[3] / @cell).floor) do |x|
          y0.upto(y1) { |y| z0.upto(z1) { |z| yield cell(x, y, z) } }
        end
      end

      def cell(x, y, z) = (((x * 2_097_152) + y) * 2_097_152) + z

      def add(piece, m, parent, joint, step, cluster)
        i = @parts.size
        used = {}
        used[joint] = true if joint
        @parts << Placed.new(piece, m, parent, joint, step, used, cluster)
        @stand << Assembly.stand(@pieces[piece].box, m)
        box = around(@stand.last)
        @boxes << box
        each_cell(box) { |k| (@cells[k] ||= []) << i }
        @pieces[piece].joints.each_with_index do |j, k|
          next if used[k]

          if @score
            f = j.origin + (j.z * (@size * 0.3))
            at = V3.new((m[0] * f.x) + (m[3] * f.y) + (m[6] * f.z) + m[9], (m[1] * f.x) + (m[4] * f.y) + (m[7] * f.z) + m[10], (m[2] * f.x) + (m[5] * f.y) + (m[8] * f.z) + m[11])
            @open[cluster].push(@score.call(at) + (@wander * 4 * @rng.float), [i, k])
          else @open[cluster] << [i, k]
          end
        end
      end
    end
  end
end
