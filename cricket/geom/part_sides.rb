# frozen_string_literal: true

module Cricket
  module Drawings
    # An opening in one side of a part. x, y: its middle. w, h: along the part and across it. r: half the diameter of a
    # round one. depth: nil when it goes right through. lean: the angle between its walls and the surface.
    # step: [r, depth] of the narrower hole that goes on inside; sunk: the wide part is a cone.
    # size: how long and wide it is along its own edges.
    Pocket = Struct.new(:x, :y, :w, :h, :size, :r, :depth, :lean, :step, :sunk, keyword_init: true)
    # A corner of the outline that is not square. one, two: the ways its edges go. reach: how long the shorter one is.
    Corner = Struct.new(:at, :one, :two, :angle, :reach, :kind, keyword_init: true)
    # One side of a part as the reader sees it. low, high: where slanting edges end on the lower and the upper long side.
    # levels: heights in the depth of the drawing where the part steps back.
    Side = Struct.new(:name, :w, :h, :deep, :pockets, :corners, :low, :high, :levels, :sizes, :spots, :angles, :curved, keyword_init: true) do
      def blind? = pockets.any? { |q| q.depth || q.step }
      def asked? = [sizes, spots, angles].any? { |l| l.to_a.any? }
    end

    # Looks at the sides of a part that lies flat, with its middle at 0. The part is rolled over its length like a beam on
    # trestles, so left stays left on all four long sides.
    module Sides
      ROLL = { front: Xform.identity, top: Xform.new([V3::X, V3::Z, V3[0, -1, 0], V3::O]), back: Xform.new([V3::X, V3[0, -1, 0], V3[0, 0, -1], V3::O]),
               bottom: Xform.new([V3::X, V3[0, 0, -1], V3::Y, V3::O]), left: Xform.new([V3[0, 0, -1], V3::Y, V3::X, V3::O]), right: Xform.new([V3::Z, V3::Y, V3[-1, 0, 0], V3::O]) }.freeze
      # What lies to the right and what lies up, in the part as it lies.
      AXES = ROLL.transform_values { |x| i = x.inverse; [i.vector(V3::X), i.vector(V3::Y)] }.freeze
      NAMES = { top: 'Top side', back: 'Back', bottom: 'Bottom side', left: 'Left end', right: 'Right end' }.freeze
      MOST = 20_000 # faces
      SQUARE = 0.1
      HOLES = 5000 # more openings than this in one side are not measured

      module_function

      def all(lying) = ROLL.keys.to_h { |k| [k, look(k, lying.transform(ROLL[k]), lying)] }

      # mesh: turned, with this side up. lying: the same faces, before that.
      def look(name, mesh, lying)
        size = %i[x y z].map { |k| mesh.verts.map(&k).minmax.then { |a, b| b - a } }
        side = Side.new(name: name, w: size[0], h: size[1], deep: size[2], pockets: [], corners: [], low: [], high: [], levels: [], sizes: [], spots: [], angles: [])
        return side if mesh.faces.size > MOST

        levels = Hash.new { |h, k| h[k] = [] }
        areas = Hash.new(0.0)
        up = ROLL[name].inverse.vector(V3::Z)
        mesh.faces.each_index do |i|
          facing = lying.face_normal(i).dot(up)
          next if facing.abs < 0.99999

          z = mesh.verts[mesh.faces[i][0]].z
          areas[(z / 0.02).round * 0.02] += lying.face_area(i) if (facing * z).positive? # not the walls of a slot in the middle
          levels[(z / 0.02).round] << i if facing.positive?
        end
        inside = areas.select { |z, a| z.abs < (size[2] / 2) - 0.5 && a > size[0] * size[1] * 0.002 }
        side.levels = inside.select { |_, a| a > inside.values.max * 0.25 }.keys.sort
        return side if levels.empty?

        main = levels.max_by { |_, l| l.sum { |i| lying.face_area(i) }.round(3) }[0]
        whole, holes = rings(mesh, levels[main])
        whole.each { |l| corners(side, l.map { |v| [mesh.verts[v].x, mesh.verts[v].y] }) }
        side.pockets = holes.any? && holes.size <= HOLES ? pockets(mesh, holes, lying, name) : []
        # Holes in what lies further back, such as a tenon.
        side.levels.select(&:positive?).each do |z|
          k = (z / 0.02).round
          next if k == main || levels[k].empty?

          more = rings(mesh, levels[k])[1]
          next if more.empty? || more.size > 100

          side.pockets.concat(pockets(mesh, more, lying, name).reject { |q| side.pockets.any? { |o| (o.x - q.x).abs < (o.w / 2) + 0.1 && (o.y - q.y).abs < (o.h / 2) + 0.1 } })
        end
        side
      end

      # Around these faces: [the outlines, the holes in them]
      def rings(mesh, faces)
        edges = {}
        faces.each { |i| mesh.loops(i).each { |l| l.each_with_index { |a, q| edges[[a, l[(q + 1) % l.size]]] = true } } }
        rim = edges.each_key.reject { |a, b| edges[[b, a]] }
        Fabrication.loops(rim, mesh.verts.map { |p| [p.x, p.y] }).partition { |l| Poly.area_2d(l.map { |v| [mesh.verts[v].x, mesh.verts[v].y] }).positive? }
      end

      def corners(side, ring)
        path = Cutting.trace(ring, true)
        return if path.nil? || path.is_a?(Cutting::Circle)

        list = path.edges.to_a
        return side.curved = true if list.each_index.count { |i| bend(list[i - 1], list[i]).between?(0.2, 20) } > 3

        list.each_index do |i|
          (a, v), (_, b) = list[i - 1], list[i]
          next unless a[2].zero? && v[2].zero?

          one, two = [a, b].map { |q| [q[0] - v[0], q[1] - v[1]] }
          la, lb = [one, two].map { |q| Math.hypot(*q) }
          next if [la, lb].min < [1, side.h * 0.1].max

          one, two = one.map { |q| q / la }, two.map { |q| q / lb }
          angle = Math.acos(((one[0] * two[0]) + (one[1] * two[1])).clamp(-1, 1)) * 180 / Math::PI
          next if (angle - 90).abs < SQUARE || angle > 179

          slant = [one, two].min_by { |q| q.map(&:abs).max }
          side.corners << Corner.new(at: v[0, 2], one: one, two: two, angle: angle, reach: [la, lb].min, kind: [(angle - 90).abs.round(1), slant[0] * slant[1] <=> 0])
          side.low << v[0] if (v[1] + (side.h / 2)).abs < 0.05
          side.high << v[0] if (v[1] - (side.h / 2)).abs < 0.05
        end
      end

      # How much an outline turns between two edges, in degrees. 0 next to an arc.
      def bend(one, two)
        (a, b), (c, d) = one, two
        return 0 unless a[2].zero? && c[2].zero?

        turn = Math.atan2(d[1] - c[1], d[0] - c[0]) - Math.atan2(b[1] - a[1], b[0] - a[0])
        (((turn * 180 / Math::PI) + 540) % 360 - 180).abs
      end

      # ---- openings ----------------------------------------------------------------

      def pockets(mesh, holes, lying, name)
        beside = {}
        mesh.faces.each_index { |i| mesh.loops(i).each { |l| l.each_with_index { |a, q| beside[[a, l[(q + 1) % l.size]]] = i } } }
        look = Looker.new(mesh, lying, ROLL[name])
        holes.map { |l| pocket(look, l, l.each_with_index.filter_map { |a, q| beside[[l[(q + 1) % l.size], a]] }.uniq) }
      end

      def pocket(look, ring, walls)
        mesh = look.mesh
        pts = ring.map { |v| mesh.verts[v] }
        x0, x1 = pts.map(&:x).minmax
        y0, y1 = pts.map(&:y).minmax
        shape = Cutting.trace(pts.map { |p| [p.x, p.y] }, true)
        r = shape.is_a?(Cutting::Circle) ? shape.r : nil
        way = along(walls.map { |i| look.normal(i) })
        q = Pocket.new(x: r ? shape.x : (x0 + x1) / 2, y: r ? shape.y : (y0 + y1) / 2, w: x1 - x0, h: y1 - y0, r: r, size: edges_of(shape) || [x1 - x0, y1 - y0])
        if way && way.z.abs < 0.99999
          q.lean = Math.asin(way.z.abs.clamp(0, 1)) * 180 / Math::PI
          flat = Snapping.circle(pts.map { |p| p - (way * p.dot(way)) })
          q.r = (pts[0] - (way * pts[0].dot(way)) - flat).length if flat
        end
        top = pts[0].z
        start = V3.new(q.x, q.y, top)
        return q unless inside?(pts.map { |p| [p.x, p.y] }, [q.x, q.y])

        steps(q, look, ring, walls, top) if q.r && q.lean.nil?
        far = look.hit(start, way || V3[0, 0, -1])
        q.step ? q.step[1] = far : q.depth = far
        q
      end

      # Of a rectangle that lies at an angle: [the sides most along the part, the other ones]
      def edges_of(shape)
        return unless shape.is_a?(Cutting::Path) && shape.points.size == 4 && shape.arcs.zero?

        long, wide = shape.edges.map { |a, b| [b[0] - a[0], b[1] - a[1]] }.partition { |x, y| x.abs >= y.abs }
        [long, wide].map { |l| l.sum { |q| Math.hypot(*q) } / 2 } if long.size == 2
      end

      # A countersink, or a wide hole with a narrow one in its floor.
      def steps(q, look, ring, walls, top)
        mesh = look.mesh
        ends = walls.map { |i| (mesh.faces[i] - ring).map { |v| mesh.verts[v] } }.flatten
        return if ends.empty?

        low, high = ends.map(&:z).minmax
        return if high - low > 0.02 || top - low < 0.05

        away = ->(p) { Math.hypot(p.x - q.x, p.y - q.y) }
        near = ends.map(&away)
        if near.max < q.r - 0.05
          q.sunk = true
          q.step = [near.max, nil]
        else
          inner = look.around(q.x, q.y, q.r).select { |p| (p.z - low).abs < 0.02 }.map(&away).select { |d| d < q.r - 0.05 }
          return if inner.empty? || inner.min < 0.2

          q.depth = top - low
          q.step = [inner.max, nil]
        end
      end

      # The one direction in which all these walls run, pointing into the part, or nil.
      def along(normals)
        a = normals[0] or return
        b = normals.max_by { |n| n.cross(a).length }
        d = a.cross(b)
        return if d.length < 0.05

        d = d.normalize
        d *= -1 if d.z.positive?
        d if d.z < -0.05 && normals.all? { |n| n.dot(d).abs < 0.02 }
      end

      def inside?(ring, p)
        x, y = p
        ring.each_index.count { |i| (ax, ay), (bx, by) = ring[i - 1], ring[i]; (ay > y) != (by > y) && x < ax + ((y - ay) * (bx - ax) / (by - ay)) }.odd?
      end

      # Answers the same questions about one shape for many openings. Everything is sorted into squares, so that each opening
      # only looks at what is near it.
      class Looker
        attr_reader :mesh

        def initialize(mesh, lying, roll)
          @mesh = mesh
          @lying = lying
          @roll = roll
          @back = roll.inverse
          @normals = []
          @ways = {}
        end

        def normal(i) = @normals[i] ||= @roll.vector(@lying.face_normal(i))

        # Corners at most this far away, seen from above, and perhaps some more.
        def around(x, y, r)
          @corners ||= Squares.new(@mesh.verts.map { |p| [p.x, p.y, p.x, p.y] })
          @corners.within(x - r, y - r, x + r, y + r).map { |i| @mesh.verts[i] }
        end

        # How far something can go from here before it meets the part, or nil when it comes out again.
        def hit(from, way)
          u, v, flat, list, squares = @ways[way.to_a.map { |c| c.round(7) }] ||= facing(way)
          p = [from.dot(u), from.dot(v)]
          best = nil
          squares.within(*p, *p).each do |k|
            i = list[k]
            n = normal(i)
            t = (@mesh.verts[@mesh.faces[i][0]] - from).dot(n) / n.dot(way)
            next if t < 1e-3 || (best && t >= best)

            best = t if @mesh.loops(i).count { |l| Sides.inside?(l.map { |q| flat[q] }, p) }.odd?
          end
          best
        end

        private

        def facing(way)
          u = way.perpendicular.normalize
          v = way.cross(u)
          flat = @mesh.verts.map { |p| [p.dot(u), p.dot(v)] }
          before = @back.vector(way)
          list = @mesh.faces.each_index.select { |i| @lying.face_normal(i).dot(before) < -1e-4 }
          boxes = list.map { |i| xs, ys = @mesh.faces[i].map { |q| flat[q] }.transpose.map(&:minmax); [xs[0], ys[0], xs[1], ys[1]] }
          [u, v, flat, list, Squares.new(boxes)]
        end
      end

      # Boxes [x0, y0, x1, y1] sorted into squares of one size.
      class Squares
        def initialize(boxes)
          @boxes = boxes
          @cells = Hash.new { |h, k| h[k] = [] }
          return if boxes.empty?

          @x, @y = boxes.map { |b| b[0] }.min, boxes.map { |b| b[1] }.min
          wide = [boxes.map { |b| b[2] }.max - @x, boxes.map { |b| b[3] }.max - @y].max
          @size = [wide / Math.sqrt(boxes.size).clamp(1, 200), 1e-6].max
          boxes.each_with_index { |b, i| cells(*b) { |k| @cells[k] << i } }
        end

        def within(x0, y0, x1, y1)
          return [] if @boxes.empty?

          out = []
          cells(x0, y0, x1, y1) { |k| out.concat(@cells[k]) if @cells.key?(k) }
          out.uniq.select { |i| b = @boxes[i]; b[0] <= x1 && b[2] >= x0 && b[1] <= y1 && b[3] >= y0 }
        end

        private

        def cells(x0, y0, x1, y1)
          a, b = [x0, x1].map { |x| ((x - @x) / @size).floor.clamp(0, 200) }
          c, d = [y0, y1].map { |y| ((y - @y) / @size).floor.clamp(0, 200) }
          (a..b).each { |i| (c..d).each { |j| yield((i * 256) + j) } }
        end
      end
    end
  end
end
