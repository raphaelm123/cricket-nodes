# frozen_string_literal: true

require_relative 'mesh'
require_relative 'triangulate'

module Cricket
  # Origami: crease patterns whose panels stay flat and stiff while they turn about their folds.
  # Fold angles are degrees a crease turns away from flat: valley folds (sides come up) are positive,
  # mountain folds negative.
  module Folding
    DEG = Math::PI / 180
    MOST = 4000 # panels of a pattern

    # A mesh that knows its folds. It works like any other mesh; what makes a new mesh out of it drops the folds.
    class Pattern < Mesh
      # creases: { a * points + b (a < b) => largest fold angle, 0 where the panels are only joined }
      # flat:    the unfolded points in the same order, or nil when this is the flat pattern itself
      attr_reader :creases, :flat

      def initialize(verts, faces, creases, flat: nil, soften: 0, color: nil)
        super(verts, faces, soften: soften, color: color)
        @creases = creases
        @flat = flat
      end

      def with(color: @color, soften: @soften) = Pattern.new(@verts, @faces, @creases, flat: @flat, soften: soften, color: color)

      # Mirroring swaps mountains and valleys, and stretching changes the panels: neither leaves a pattern.
      def transform(xf)
        k = xf.x.length
        skew = (xf.y.length - k).abs + (xf.z.length - k).abs + ((xf.x.dot(xf.y).abs + xf.y.dot(xf.z).abs + xf.z.dot(xf.x).abs) / [k, 1e-9].max)
        return super if xf.determinant <= 0 || skew > 1e-9 * k

        Pattern.new(@verts.map { |p| xf.point(p) }, @faces, @creases, flat: @flat&.map { |p| p * k }, soften: @soften, color: @color)
      end

      def unfolded = @flat ? Pattern.new(@flat, @faces, @creases, color: @color) : self
      def inspect = "#{@flat ? 'Folded' : 'Crease'} pattern, #{@faces.size} panels, #{@creases.size} folds"
    end

    # Collects panels and folds by the names of their corners.
    class Paper
      attr_reader :spots

      def initialize
        @spots = {}
        @faces = []
        @folds = {}
      end

      def at(name, x, y) = @spots[name] ||= [@spots.size, V3.new(x, y)]
      def panel(*names) = @faces << names.map { |n| @spots.fetch(n)[0] }
      def fold(a, b, angle) = @folds[[@spots.fetch(a)[0], @spots.fetch(b)[0]].minmax] = angle.to_f

      # Folds on the edge of the sheet and points without a panel are left out.
      def pattern
        n = @spots.size
        points = @spots.values.map(&:last)
        used = @faces.flatten.uniq.sort
        place = used.each_with_index.to_h
        inner = Folding.edge_faces(Mesh.new(points, @faces)).select { |_, fs| fs.size == 2 }
        creases = inner.to_h { |k, _| ab = k.divmod(n); [Folding.key(used.size, *ab.map { |i| place[i] }), @folds[ab] || 0.0] }
        Pattern.new(used.map { |i| points[i] }, @faces.map { |f| f.map { |i| place[i] } }, creases)
      end
    end

    # The panels lying flat, with what the solver needs to know about them.
    class Sheet
      # a, b: ends. left, right: the panels beside it, looking from a to b. x, y: direction. most: largest fold angle.
      Crease = Struct.new(:a, :b, :left, :right, :x, :y, :px, :py, :length, :most)
      Loop = Struct.new(:steps, :hole, :vertex) # steps: [crease, +1 or -1] all the way round a point or a hole

      # rings: border of the sheet, then its holes, as lists of points
      attr_reader :pattern, :frame, :at, :faces, :creases, :loops, :rings, :size

      def initialize(pattern)
        @pattern = pattern
        @faces = pattern.faces
        pts = pattern.verts
        area = @faces.sum(V3::O) { |f| Poly.area_vector(pattern.points_of(f)) }
        a, b = pattern.bounds
        @size = a.distance(b)
        raise CricketError, 'The pattern has no size' if @size < 1e-6 || area.length < 1e-12 * @size * @size

        @frame = Frame.from_normal(Poly.average(pts), area)
        @at = pts.map { |p| @frame.local(p) }
        off = @at.map { |p| p.z.abs }.max
        raise CricketError, 'The pattern does not lie flat' if off > [0.01, @size * 1e-5].max

        @at = @at.map { |p| [p.x, p.y] }
        link
        find_loops
      end

      # Panels beside each panel: [[crease, other panel, side]]
      def ways
        @ways ||= @creases.each_with_index.with_object(Array.new(@faces.size) { [] }) do |(c, k), w|
          w[c.left] << [k, c.right, -1]
          w[c.right] << [k, c.left, 1]
        end
      end

      def middles = @middles ||= @faces.map { |f| Poly.centroid_2d(f.map { |i| @at[i] }) }
      def corner_points = @loops.reject(&:hole).map(&:vertex)

      # Are all panels joined to one another?
      def pieces
        seen = Array.new(@faces.size)
        @faces.each_index.count do |s|
          next false if seen[s]

          seen[s] = true
          stack = [s]
          while (f = stack.pop)
            ways[f].each { |_, g, _| (seen[g] = true) && stack << g unless seen[g] }
          end
          true
        end
      end

      private

      def link
        n = @at.size
        @half = {}
        @faces.each_with_index do |f, i|
          raise CricketError, 'A panel touches itself in a point. Draw one more fold there' if f.uniq.size < f.size
          raise CricketError, 'A panel lies upside down or has no area. Draw the pattern as one flat sheet' if Poly.area_2d(f.map { |v| @at[v] }) <= @size * @size * 1e-12

          a = f[-1]
          f.each do |b|
            raise CricketError, 'Panels lie on top of each other. Draw the pattern as one flat sheet' if @half.key?((a * n) + b)

            @half[(a * n) + b] = i
            a = b
          end
        end
        @creases = []
        @index = {}
        @half.each do |k, left|
          a, b = k.divmod(n)
          next if a > b
          right = @half[(b * n) + a] or next

          ax, ay = @at[a]
          dx = @at[b][0] - ax
          dy = @at[b][1] - ay
          l = Math.hypot(dx, dy)
          @index[k] = @creases.size
          @creases << Crease.new(a, b, left, right, dx / l, dy / l, ax, ay, l, @pattern.creases[k] || 0.0)
        end
        @after = {}
        @faces.each_with_index { |f, i| f.each_index { |j| @after[(i * n) + f[j - 1]] = f[j] } }
        @before = {}
        @faces.each_with_index { |f, i| f.each_index { |j| @before[(i * n) + f[j]] = f[j - 1] } }
      end

      # Round every inner point, and round every hole, the folds must bring a panel back to where it was.
      def find_loops
        n = @at.size
        edge = @half.keys.reject { |k| a, b = k.divmod(n); @half.key?((b * n) + a) }
        @border = edge.to_h { |k| [k, true] }
        rim = Array.new(n)
        edge.each { |k| k.divmod(n).each { |v| rim[v] = true } }
        first = {}
        @faces.each_with_index { |f, i| f.each { |v| first[v] ||= i } }
        @loops = first.filter_map do |v, f|
          next if rim[v]

          steps = []
          g = f
          loop do
            u = @before[(g * n) + v]
            steps << step(u, v, g)
            g = @half[(v * n) + u]
            break if g == f
          end
          Loop.new(steps, false, v)
        end
        rings = rim_loops(edge, n)
        outer = rings.max_by { |r| Poly.area_2d(r.map { |v| @at[v] }) }
        @rings = [outer, *(rings - [outer])]
        @loops.concat((rings - [outer]).map { |r| round_hole(r, n) })
      end

      def step(a, b, from)
        k = @index[a < b ? (a * @at.size) + b : (b * @at.size) + a]
        [k, @creases[k].left == from ? -1 : 1]
      end

      # Next edge of the sheet after a -> b, turning through the panels at b.
      def next_rim(a, b, n, steps = nil)
        f = @half[(a * n) + b]
        c = @after[(f * n) + b]
        until @border[(b * n) + c]
          steps << step(b, c, f) if steps
          f = @half[(c * n) + b]
          c = @after[(f * n) + b]
        end
        [b, c]
      end

      def rim_loops(edge, n)
        left = edge.to_h { |k| [k, true] }
        out = []
        until left.empty?
          a, b = left.keys.first.divmod(n)
          ring = []
          while left.delete((a * n) + b)
            ring << b
            a, b = next_rim(a, b, n)
          end
          out << ring
        end
        out
      end

      def round_hole(ring, n)
        steps = []
        a = ring[-1]
        b = ring[0]
        ring.size.times { a, b = next_rim(a, b, n, steps) }
        Loop.new(steps, true, ring[0])
      end
    end

    module_function

    def key(n, a, b) = a < b ? (a * n) + b : (b * n) + a

    # { edge => the panels on it }
    def edge_faces(mesh)
      n = mesh.verts.size
      mesh.faces.each_with_index.with_object({}) do |(f, i), h|
        a = f[-1]
        f.each do |b|
          (h[a < b ? (a * n) + b : (b * n) + a] ||= []) << i
          a = b
        end
      end
    end

    # Fold angle of every inner edge as the mesh stands: { edge => degrees, valley positive }
    def angles(mesh)
      n = mesh.verts.size
      normals = mesh.faces.map { |f| Poly.area_vector(mesh.points_of(f)).normalize }
      half = {}
      mesh.faces.each_with_index { |f, i| f.each_index { |j| half[(f[j - 1] * n) + f[j]] = i } }
      half.each_with_object({}) do |(k, f), h|
        a, b = k.divmod(n)
        next if a > b
        g = half[(b * n) + a] or next

        axis = (mesh.verts[b] - mesh.verts[a]).normalize
        # Looking along a -> b the left panel is f. A valley brings the right one up towards it.
        h[k] = -Math.atan2(normals[f].cross(normals[g]).dot(axis), normals[f].dot(normals[g])) / DEG
      end
    end

    # A mesh, with lines that say where it folds, as a pattern. Lines on no edge are counted in `lost`.
    def read(mesh, mountain = [], valley = [])
      raise CricketError, 'The pattern has no panels' if mesh.faces.empty?
      raise CricketError, 'The pattern has points that are not real numbers' unless mesh.verts.all?(&:finite?)
      raise CricketError, "This pattern has #{mesh.faces.size} panels. Use at most #{MOST}" if mesh.faces.size > MOST

      unless mesh.is_a?(Pattern)
        raise CricketError, 'Panels with holes cannot fold' if mesh.holes.any?

        a, b = mesh.bounds
        size = a.distance(b)
        raise CricketError, 'The pattern has no size' if size < 1e-6 || size > 1e10

        mesh = mesh.weld([1e-3, size * 1e-6].min)
        raise CricketError, 'The pattern has no panels' if mesh.faces.empty?
        raise CricketError, 'More than two panels share an edge. A pattern is one sheet' if edge_faces(mesh).any? { |_, fs| fs.size > 2 } || mesh.half_edges.nil?

        now = angles(mesh)
        bent = now.each_value.any? { |v| v.abs > 0.5 }
        creases = now.transform_values { |v| bent && v.abs > 0.5 ? 180.0 * (v <=> 0) : 0.0 }
        mesh = Pattern.new(mesh.verts, mesh.faces, creases, soften: mesh.soften, color: mesh.color)
      end
      return [mesh, 0] if mountain.empty? && valley.empty?

      assign(mesh, mountain, valley)
    end

    # Folds taken from drawn lines: an edge is a mountain when its middle lies along a mountain line.
    def assign(mesh, mountain, valley)
      n = mesh.verts.size
      a, b = mesh.bounds
      near = [a.distance(b) * 1e-4, 0.5].min
      lost = 0
      creases = mesh.creases.transform_values { 0.0 }
      mids = creases.keys.map { |k| p, q = k.divmod(n).map { |i| mesh.verts[i] }; [k, p.lerp(q, 0.5), (q - p).normalize] }
      { -180.0 => mountain, 180.0 => valley }.each do |angle, lines|
        lines.each do |c|
          pts = c.closed ? c.points + [c.points[0]] : c.points
          hit = false
          pts.each_cons(2) do |p, q|
            d = q - p
            l2 = d.length2
            next if l2 < 1e-18

            u = d.normalize
            mids.each do |k, m, dir|
              t = (m - p).dot(d) / l2
              next unless t.between?(0, 1) && dir.dot(u).abs > 0.999 && m.distance(p + (d * t)) <= near

              creases[k] = angle
              hit = true
            end
          end
          lost += 1 unless hit
        end
      end
      [Pattern.new(mesh.verts, mesh.faces, creases, flat: mesh.flat, soften: mesh.soften, color: mesh.color), lost]
    end

    # Fold lines as curves: [mountain, valley, free, border]
    def lines(pattern)
      n = pattern.verts.size
      line = ->(k) { a, b = k.divmod(n); Curve.new([pattern.verts[a], pattern.verts[b]]) }
      m, rest = pattern.creases.partition { |_, v| v.negative? }
      v, free = rest.partition { |_, x| x.positive? }
      [m, v, free].map { |l| l.map { |k, _| line.(k) } } << edge_faces(pattern).filter_map { |k, fs| line.(k) if fs.size == 1 }
    end
  end
end
