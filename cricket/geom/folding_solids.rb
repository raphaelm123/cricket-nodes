# frozen_string_literal: true

require_relative 'folding_tools'

module Cricket
  module Folding
    # Panels with a thickness. The folds stay where they are, as hinge lines, and every panel is cut back beside
    # them just enough to turn: at the top of a valley fold and at the bottom of a mountain fold.
    class Thick
      STEEP = 150.0 # degrees; a fold that closes further would need endless room
      Side = Struct.new(:from, :to, :out, :length, :up, :down, :gap, :key) # up, down: how far it is cut back for every mm of height

      attr_reader :solids, :centres, :skipped, :steep

      # low, high: where the solid lies, measured from the folded sheet. room: { edge => degrees it must be able to fold }
      def initialize(mesh, low:, high:, gap:, room:, square:)
        @mesh = mesh
        @low = low
        @high = high
        @gap = gap / 2.0
        @square = square
        @steep = room.values.count { |v| v.abs > STEEP }
        @room = room.transform_values { |v| v.clamp(-STEEP, STEEP) }
        @solids = []
        @centres = [] # of the holes
        @skipped = 0
      end

      # drill: nil or { diameter:, spacing:, edge: }
      def run(drill = nil)
        @mesh.faces.each_index do |i|
          nrm = Poly.area_vector(@mesh.points_of(@mesh.faces[i])).normalize
          raise CricketError, "Panel #{i + 1} is not flat" unless Poly.flat?(@mesh.points_of(@mesh.faces[i]), 0.05)

          o = @mesh.verts[@mesh.faces[i][0]]
          @frame = Frame.new(o, @mesh.verts[@mesh.faces[i][1]] - o, nrm.cross(@mesh.verts[@mesh.faces[i][1]] - o))
          sides = sides_of(i)
          levels = [@low, (0.0 if @low < 0 && @high.positive? && !@square), @high].compact
          @rings = levels.map { |z| ring(sides, z, i) }
          @levels = levels
          holes = drill ? drill_holes(sides, drill) : []
          @solids << solid(holes, drill)
        end
        self
      end

      private

      def sides_of(i)
        f = @mesh.faces[i]
        n = @mesh.verts.size
        flat = Poly.to_2d(@mesh.points_of(f), @frame)
        list = f.each_index.map do |j|
          a = flat[j]
          b = flat[(j + 1) % f.size]
          l = Math.hypot(b[0] - a[0], b[1] - a[1])
          key = Folding.key(n, f[j], f[(j + 1) % f.size])
          bend = @room[key]
          t = bend ? Math.tan(bend.abs * DEG / 2) : 0.0
          Side.new(a, b, [(b[1] - a[1]) / l, (a[0] - b[0]) / l], l, bend.to_f.positive? ? t : 0.0, bend.to_f.negative? ? t : 0.0, bend ? @gap : 0.0, key)
        end
        # Sides that run on in a straight line are cut as one.
        while list.size > 3 && (j = list.each_index.find { |k| straight?(list[k - 1], list[k]) })
          a = list[j - 1]
          b = list.delete_at(j)
          list[list.index(a)] = Side.new(a.from, b.to, a.out, a.length + b.length, [a.up, b.up].max, [a.down, b.down].max, [a.gap, b.gap].max, a.key)
        end
        list
      end

      def straight?(a, b) = ((a.out[0] * b.out[1]) - (a.out[1] * b.out[0])).abs < 1e-6 && (a.out[0] * b.out[0]) + (a.out[1] * b.out[1]) > 0

      def back(side, z)
        return side.gap + [side.up * [@high, 0].max, side.down * [-@low, 0].max].max if @square

        side.gap + (z.positive? ? side.up * z : side.down * -z)
      end

      # The outline of the panel at one height.
      def ring(sides, z, i)
        pts = sides.each_with_index.map do |s, k|
          r = sides[k - 1]
          # where the two sides beside this corner meet after moving in
          a = (r.out[0] * r.from[0]) + (r.out[1] * r.from[1]) - back(r, z)
          b = (s.out[0] * s.from[0]) + (s.out[1] * s.from[1]) - back(s, z)
          d = (r.out[0] * s.out[1]) - (r.out[1] * s.out[0])
          [((a * s.out[1]) - (b * r.out[1])) / d, ((r.out[0] * b) - (s.out[0] * a)) / d]
        end
        good = pts.each_index.all? do |k|
          s = sides[k]
          q = pts[(k + 1) % pts.size]
          (q[0] - pts[k][0]) * -s.out[1] + ((q[1] - pts[k][1]) * s.out[0]) > 0.01
        end
        good &&= Poly.area_2d(pts) > 0.01
        unless good
          sharp = sides.map { |s| 2 * Math.atan([s.up, s.down].max) / DEG }.max
          raise CricketError, "Panel #{i + 1} is too small for this thickness: its folds close up to #{sharp.round} degrees and that takes " \
                              'the whole panel away. Use thinner or larger panels, or fold less'
        end
        pts
      end

      def drill_holes(sides, drill)
        r = drill[:diameter] / 2.0
        found = []
        sides.each do |s|
          next unless @room.key?(s.key)

          inset = [back(s, @low), back(s, 0.0), back(s, @high)].max + drill[:edge]
          count = [(s.length / drill[:spacing]).floor, 1].max
          count.times do |k|
            t = ((k + 0.5) / count) * s.length
            c = [s.from[0] - (s.out[1] * t) - (s.out[0] * inset), s.from[1] + (s.out[0] * t) - (s.out[1] * inset)]
            fits = @rings.all? { |ring| Poly.inside_2d?(ring, *c) && Poly.distance_2d(ring, *c) > r * 1.1 } && found.all? { |f| Math.hypot(f[0] - c[0], f[1] - c[1]) > 2.2 * r }
            fits ? found << c : @skipped += 1
          end
        end
        @centres.concat(found.map { |x, y| @frame.point(x, y) })
        found
      end

      def solid(holes, drill)
        n = @rings[0].size
        verts = @rings.each_with_index.flat_map { |ring, k| ring.map { |x, y| @frame.point(x, y, @levels[k]) } }
        top = (@rings.size - 1) * n
        faces = [(0...n).to_a.reverse, (top...(top + n)).to_a]
        (@rings.size - 1).times do |k|
          n.times do |j|
            q = (j + 1) % n
            faces << [(k * n) + j, (k * n) + q, ((k + 1) * n) + q, ((k + 1) * n) + j]
          end
        end
        cut = { 0 => [], 1 => [] }
        holes.each do |x, y|
          m = 16
          r = drill[:diameter] / 2.0
          at = verts.size
          [@low, @high].each { |z| m.times { |j| a = 2 * Math::PI * j / m; verts << @frame.point(x + (r * Math.cos(a)), y + (r * Math.sin(a)), z) } }
          cut[0] << (at...(at + m)).to_a
          cut[1] << ((at + m)...(at + (2 * m))).to_a.reverse
          m.times { |j| q = (j + 1) % m; faces << [at + q, at + j, at + m + j, at + m + q] }
        end
        Mesh.new(verts, faces, holes: holes.empty? ? nil : cut, color: @mesh.color)
      end
    end

    module_function

    # Pairs of solids that push into each other by more than `depth`. Corners that point inwards are bridged,
    # so these panels are left out.
    def clashes(solids, depth)
      boxes = solids.map(&:bounds)
      order = solids.each_index.sort_by { |i| boxes[i][0].x }
      found = []
      parts = {}
      order.each_with_index do |i, k|
        (k + 1).upto(order.size - 1) do |m|
          j = order[m]
          break if boxes[j][0].x > boxes[i][1].x - depth
          next if %i[y z].any? { |c| boxes[j][0].public_send(c) > boxes[i][1].public_send(c) - depth || boxes[i][0].public_send(c) > boxes[j][1].public_send(c) - depth }

          a = parts[i] ||= corners_and_ways(solids[i])
          b = parts[j] ||= corners_and_ways(solids[j])
          next unless a && b

          found << [i, j].minmax if pushes?(a, b, depth)
        end
      end
      found
    end

    # [corners, directions of the sides, directions of the edges], or nil when a corner points inwards
    def corners_and_ways(solid)
      faces = solid.faces
      normals = faces.first(2).each_index.map { |i| solid.face_normal(i) }
      ring = solid.points_of(faces[1])
      n = ring.size
      bent = ring.each_index.any? { |i| (ring[i] - ring[i - 1]).cross(ring[(i + 1) % n] - ring[i]).dot(normals[1]) < -1e-6 }
      return if bent

      used = faces.each_index.select { |i| i < 2 || faces[i].all? { |v| v < faces[1].max + 1 } }
      pts = (0..faces[1].max).map { |i| solid.verts[i] }
      ways = used.map { |i| solid.face_normal(i) }
      edges = used.flat_map { |i| l = solid.points_of(faces[i]); l.each_index.map { |j| (l[j] - l[j - 1]).normalize } }
      kept = []
      edges.each { |e| kept << e unless kept.any? { |o| o.dot(e).abs > 0.99999 } }
      [pts, ways, kept]
    end

    # Two solids without inward corners are apart when some direction shows a gap between them.
    def pushes?(a, b, depth)
      apart = lambda do |d|
        lo = hi = nil
        a[0].each { |p| v = (p.x * d.x) + (p.y * d.y) + (p.z * d.z); lo = v if lo.nil? || v < lo; hi = v if hi.nil? || v > hi }
        l2 = h2 = nil
        b[0].each { |p| v = (p.x * d.x) + (p.y * d.y) + (p.z * d.z); l2 = v if l2.nil? || v < l2; h2 = v if h2.nil? || v > h2 }
        [hi, h2].min - [lo, l2].max <= depth
      end
      return false if a[1].any?(&apart) || b[1].any?(&apart)

      a[2].each do |e|
        b[2].each do |f|
          d = e.cross(f)
          next if d.length < 1e-6
          return false if apart.(d.normalize)
        end
      end
      true
    end
  end
end
