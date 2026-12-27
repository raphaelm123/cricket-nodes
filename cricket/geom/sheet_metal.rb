# frozen_string_literal: true

require_relative 'mesh'
require_relative 'fabrication'

module Cricket
  # Folds a sheet of metal along the edges between flat faces. Gives the bent part with real radii, and the flat sheet it
  # is made from: shorter or longer than the faces, because metal stretches on the outside of a bend.
  class SheetMetal
    # Travels with the flat sheet. lines: [from, to, down, angle, number]. up: the side that was drawn.
    Folds = Struct.new(:lines, :up, :table) do
      def transform(xf) = Folds.new(lines.map { |a, b, *rest| [xf.point(a), xf.point(b), *rest] }, xf.vector(up), table)

      # Seen from above: => [from, to, layer, text]
      def seen
        lines.map do |a, b, down, angle, number|
          way = down ^ up.z.negative? ? 'DOWN' : 'UP'
          [a, b, "BEND_#{way}", "#{number}: #{way.downcase} #{Drawings.number(angle)}°"]
        end
      end

      # Sheets with other bends are other parts, even with the same outline.
      def mark = lines.map { |a, b, down, angle, _| [a.distance(b).round(1), down, angle.round(2)] }.sort_by(&:to_s)
    end

    MOST = 400
    STEP = 7.5 # degrees in one flat strip of a bend

    # A flat face. loops: numbers of points in @points. edges: what is on the other side of each side.
    Panel = Struct.new(:normal, :x, :y, :origin, :loops, :spots, :flat, :depth)
    # Panels one and two meet along a, b. angle in degrees; down: away from the side that was drawn. back: how far the bend starts from the edge.
    Bend = Struct.new(:one, :two, :a, :b, :angle, :down, :back, :length, :kept, :line, :number, :sides)

    attr_reader :bends, :notes, :thickness, :radius

    # k: where the middle of the sheet lies that does not stretch, as a share of the thickness.
    def initialize(mesh, thickness:, radius:, k: 0.44, gap: 0.5)
      raise CricketError, 'The thickness must be more than 0' unless thickness.positive?

      @thickness = thickness.to_f
      @radius = [radius.to_f, 0.01].max
      @k = k.to_f
      @gap = gap.to_f
      @notes = []
      mesh = mesh.weld(1e-2).compact
      raise CricketError, 'There are no faces to bend' if mesh.faces.empty?
      raise CricketError, "#{mesh.faces.size} faces are too many. Sheet metal needs a few flat faces, not a curved surface" if mesh.faces.size > 5000

      @mesh = mesh
      panels
      meetings
      tree
      trim
      lay_flat
    end

    def allowance(angle) = angle * Math::PI / 180 * (@radius + (@k * @thickness))

    # ---- reading the faces ----------------------------------------------------------

    # All faces the same way round, and those in one plane together.
    def panels
      loops = @mesh.faces.each_index.map { |i| @mesh.loops(i).map(&:dup) }
      beside = Hash.new { |h, k| h[k] = [] }
      loops.each_with_index { |ls, f| ls.each { |l| l.each_index { |i| beside[[l[i - 1], l[i]].minmax] << [f, l[i - 1] < l[i]] } } }
      if (bad = beside.find { |_, v| v.size > 2 })
        raise CricketError, "More than two faces meet at #{Coerce.text(@mesh.verts[bad[0][0]])}. A sheet can only go on in one way there"
      end
      flip = Array.new(loops.size)
      near = Array.new(loops.size) { [] }
      beside.each_value { |v| next if v.size < 2; (f, s), (g, t) = v; near[f] << [g, s == t]; near[g] << [f, s == t] }
      loops.size.times do |first|
        next unless flip[first].nil?

        raise CricketError, 'The faces are not all connected. Use one node for each part' if first.positive?

        flip[first] = false
        queue = [first]
        until queue.empty?
          f = queue.shift
          near[f].each do |g, turned|
            want = flip[f] ^ turned
            raise CricketError, 'These faces have no front and back, like a Möbius strip' if !flip[g].nil? && flip[g] != want
            next unless flip[g].nil?

            flip[g] = want
            queue << g
          end
        end
      end
      loops.each_index { |f| loops[f].each(&:reverse!) if flip[f] }
      normals = loops.map { |ls| ls.sum(V3::O) { |l| Poly.area_vector(l.map { |v| @mesh.verts[v] }) }.normalize }
      group = (0...loops.size).to_a
      root = ->(i) { i = group[i] while group[i] != i; i }
      near.each_with_index { |l, f| l.each { |g, _| group[root.(g)] = root.(f) if normals[f].dot(normals[g]) > 0.99996 } }
      @face_loops = loops
      @panels = loops.each_index.group_by { |f| root.(f) }.values.map do |fs|
        n = fs.max_by { |f| @mesh.face_area(f) }.then { |f| normals[f] }
        edges = {}
        fs.each { |f| loops[f].each { |l| l.each_index { |i| edges[[l[i - 1], l[i]]] = true } } }
        rim = edges.each_key.reject { |a, b| edges[[b, a]] }
        o = @mesh.verts[rim[0][0]]
        raise CricketError, 'One of the faces is not flat. Use flat faces, with an edge at every bend' if rim.any? { |a, _| (@mesh.verts[a] - o).dot(n).abs > 0.05 }

        x = n.perpendicular.normalize
        p = Panel.new(n, x, n.cross(x), o, nil, [], nil, 0)
        at = Hash.new { |h, v| d = @mesh.verts[v] - o; h[v] = [d.dot(p.x), d.dot(p.y)] } # only the corners of this panel
        p.loops = Fabrication.loops(rim, at).sort_by { |l| -Poly.area_2d(l.map { |v| at[v] }) }
        p
      end
      raise CricketError, "#{@panels.size} flat faces are too many. Keep to #{MOST}" if @panels.size > MOST
    end

    def meetings
      sides = {}
      @panels.each_with_index { |p, k| p.loops.each { |l| l.each_index { |i| sides[[l[i], l[(i + 1) % l.size]]] = k } } }
      @side = {} # [panel, a, b] => bend
      @bends = sides.filter_map do |(a, b), one|
        two = sides[[b, a]]
        next if two.nil? || one > two || (one == two && a > b)
        next if one == two

        p, q = @panels[one], @panels[two]
        pa, pb = @mesh.verts[a], @mesh.verts[b]
        turn = Math.atan2(p.normal.cross(q.normal).dot((pb - pa).normalize), p.normal.dot(q.normal)) * 180 / Math::PI
        raise CricketError, 'Two faces are folded flat onto each other. A bend can turn up to about 170 degrees' if turn.abs > 175

        m = Bend.new(one, two, a, b, turn.abs, turn.positive?, 0.0, pa.distance(pb), false)
        @side[[one, a, b]] = @side[[two, b, a]] = m
      end
    end

    # Which edges are bent. Where faces go round in a ring, the shortest edges stay open.
    def tree
      group = @panels.each_index.to_a
      root = ->(i) { i = group[i] while group[i] != i; i }
      pairs = @bends.group_by { |m| [m.one, m.two] }.values.sort_by { |l| -l.sum(&:length) }
      pairs.each do |l|
        next if root.(l[0].one) == root.(l[0].two)

        group[root.(l[0].two)] = root.(l[0].one)
        # Pieces of one line are one bend. Another line between the same faces cannot bend as well.
        a, b = @mesh.verts[l[0].a], @mesh.verts[l[0].b]
        way = (b - a).normalize
        l.each { |m| m.kept = [m.a, m.b].all? { |v| (@mesh.verts[v] - a).cross(way).length < 0.05 } }
      end
      half = ->(m) { Math.tan(m.angle * Math::PI / 360) }
      @bends.each { |m| m.back = m.kept ? half.(m) * (m.down ? @radius + @thickness : @radius) : (m.down ? half.(m) * @thickness : 0.0) + (@gap / 2) }
      @open = @bends.reject(&:kept)
      @bends = @bends.select(&:kept)
      @notes << "#{Fabrication.count(@open.size, 'edge')} left open, because the faces go round in a ring there. Weld or rivet them" if @open.any?
    end

    # Every side moves back to where its bend begins. spots[loop][i]: the new points at corner i, one or two of them.
    def trim
      @points = [] # [panel, x, y]
      @start = {}  # [panel, a, b] => [number of the first point, number of the last]
      @panels.each_with_index do |p, k|
        p.spots = p.loops.map do |l|
          at = l.map { |v| d = @mesh.verts[v] - p.origin; [d.dot(p.x), d.dot(p.y)] }
          n = l.size
          lines = Array.new(n) do |i|
            a, b = at[i], at[(i + 1) % n]
            len = Math.hypot(b[0] - a[0], b[1] - a[1])
            d = [(b[0] - a[0]) / len, (b[1] - a[1]) / len]
            m = @side[[k, l[i], l[(i + 1) % n]]]
            [a, d, m ? m.back : 0.0, m]
          end
          corners = Array.new(n) do |i|
            corner(lines[i - 1], lines[i], at[i]).map { |x, y| @points << [k, x, y]; @points.size - 1 }
          end
          n.times do |i|
            from, to = corners[i][-1], corners[(i + 1) % n][0]
            a, b = @points[from], @points[to]
            d = lines[i][1]
            if ((b[1] - a[1]) * d[0]) + ((b[2] - a[2]) * d[1]) < 1e-3
              raise CricketError, "A face is too small for its bends near #{Coerce.text(@mesh.verts[l[i]])}. Use a smaller radius or a wider flap"
            end
            @start[[k, l[i], l[(i + 1) % n]]] = [from, to]
          end
          corners
        end
      end
    end

    def corner(one, two, v)
      (_, d, r), (_, e, s) = one, two
      p = [v[0] - (d[1] * r), v[1] + (d[0] * r)] # left of the side is inside
      q = [v[0] - (e[1] * s), v[1] + (e[0] * s)]
      cross = (d[0] * e[1]) - (d[1] * e[0])
      if cross.abs < 0.02
        return Math.hypot(p[0] - q[0], p[1] - q[1]) < 1e-6 ? [p] : [p, q]
      end
      t = (((q[0] - p[0]) * e[1]) - ((q[1] - p[1]) * e[0])) / cross
      [[p[0] + (d[0] * t), p[1] + (d[1] * t)]]
    end

    # ---- the flat sheet ------------------------------------------------------------------

    def lay_flat
      near = Hash.new { |h, k| h[k] = [] }
      @bends.each { |m| near[m.one] << m; near[m.two] << m }
      first = @panels.each_index.max_by { |k| @panels[k].loops[0].map { |v| @mesh.verts[v] }.then { |pts| Poly.area_vector(pts).length } }
      @panels[first].flat = [1.0, 0.0, 0.0, 0.0]
      queue = [first]
      until queue.empty?
        k = queue.shift
        near[k].each do |m|
          other = m.one == k ? m.two : m.one
          next if @panels[other].flat

          a, b = m.one == k ? [m.a, m.b] : [m.b, m.a]
          pa, pb = [a, b].map { |v| placed(k, *local(k, v)) }
          len = Math.hypot(pb[0] - pa[0], pb[1] - pa[1])
          d = [(pb[0] - pa[0]) / len, (pb[1] - pa[1]) / len]
          far = allowance(m.angle) - (2 * m.back)
          to = [pa[0] + (d[1] * far), pa[1] - (d[0] * far)]
          qa, qb = [a, b].map { |v| local(other, v) }
          e = [(qb[0] - qa[0]) / len, (qb[1] - qa[1]) / len]
          c = (d[0] * e[0]) + (d[1] * e[1])
          s = (d[1] * e[0]) - (d[0] * e[1])
          @panels[other].flat = [c, s, to[0] - ((qa[0] * c) - (qa[1] * s)), to[1] - ((qa[0] * s) + (qa[1] * c))]
          @panels[other].depth = @panels[k].depth + 1
          queue << other
        end
      end
      square_up
      @bends.sort_by! { |m| [-[@panels[m.one].depth, @panels[m.two].depth].max, m.length] }
      number = {}
      @bends.each do |m|
        m.number = (number[[m.one, m.two]] ||= number.size + 1)
        m.sides = strip(m)
        p1, p2, q1, q2 = m.sides.map { |i| @spread[i] }
        m.line = [[(p1[0] + q1[0]) / 2, (p1[1] + q1[1]) / 2], [(p2[0] + q2[0]) / 2, (p2[1] + q2[1]) / 2]]
      end
      rim = {}
      each_flat { |l| l.each_index { |i| rim[[l[i - 1], l[i]]] = true } }
      @rim = rim.each_key.reject { |a, b| rim[[b, a]] }
      @outline = Fabrication.loops(@rim, @spread).sort_by { |l| -Poly.area_2d(l.map { |i| @spread[i] }) }
    end

    # The points of the strip between two panels: both ends on the first, both on the second.
    def strip(m) = @start[[m.one, m.a, m.b]] + @start[[m.two, m.b, m.a]].reverse

    # Panels, and the strips of the bends, all anticlockwise.
    def each_flat
      @panels.each { |p| p.spots.each { |c| yield c.flatten } }
      @bends.each { |m| p1, p2, q1, q2 = m.sides; yield [p2, p1, q1, q2] }
    end

    def local(k, v) = (d = @mesh.verts[v] - @panels[k].origin) && [d.dot(@panels[k].x), d.dot(@panels[k].y)]
    def placed(k, x, y) = @panels[k].flat.then { |c, s, u, v| [(x * c) - (y * s) + u, (x * s) + (y * c) + v] }

    # Longest side along x, lower left corner at 0.
    def square_up
      @spread = @points.map { |k, x, y| placed(k, x, y) }
      hull = Fabrication.hull_2d(@spread)
      a = -Fabrication.best_turn(hull)
      turn = ->(t) { @spread.map { |x, y| [(x * Math.cos(t)) - (y * Math.sin(t)), (x * Math.sin(t)) + (y * Math.cos(t))] } }
      list = turn.(a)
      wide, high = [0, 1].map { |i| list.map { |p| p[i] }.minmax.then { |l, h| h - l } }
      list = turn.(a + (Math::PI / 2)) if high > wide + 1e-6
      x, y = [0, 1].map { |i| list.map { |p| p[i] }.min }
      @spread = list.map { |p| [p[0] - x, p[1] - y] }
    end

    def size = [0, 1].map { |i| @spread.map { |p| p[i] }.max }

    # Parts of the flat sheet that lie on top of each other.
    def overlaps?
      sum = 0.0
      curves = []
      each_flat do |l|
        pts = l.map { |i| @spread[i] }
        next if (a = Poly.area_2d(pts)).abs < 1e-6

        sum += a
        curves << Curve.new(pts.map { |x, y| V3.new(x, y) }, closed: true) if a.positive?
      end
      whole = Fabrication.combine(curves, [], [], [], 'union').sum { |o, hs| Poly.area_vector(o.points).length - hs.sum { |h| Poly.area_vector(h.points).length } }
      whole = Fabrication.combine(curves, [], [], [], 'union').sum { |o, _| Poly.area_2d(o.points.map { |p| [p.x, p.y] }).abs } if whole.zero?
      whole < sum - 1 - (sum * 1e-4)
    end

    def outline = @outline.map { |l| Curve.new(l.map { |i| V3.new(*@spread[i]) }, closed: true) }
    def lines = @bends.map { |m| Curve.new(m.line.map { |x, y| V3.new(x, y, @thickness) }) }

    def plate
      n = @spread.size
      verts = @spread.map { |x, y| V3.new(x, y, @thickness) } + @spread.map { |x, y| V3.new(x, y, 0.0) }
      tops = @outline
      faces = [tops[0], tops[0].map { |i| i + n }.reverse]
      holes = tops.size > 1 ? { 0 => tops[1..], 1 => tops[1..].map { |l| l.map { |i| i + n }.reverse } } : {}
      @rim.each { |a, b| faces << [a + n, b + n, b, a] }
      up = V3::Z
      Mesh.new(verts, faces, holes: holes).compact.with(making: Folds.new(@bends.map { |m| [*m.line.map { |x, y| V3.new(x, y, @thickness) }, m.down, m.angle, m.number] }, up, table))
    end

    # ---- the bent part --------------------------------------------------------------------

    def solid
      verts = @points.map { |k, x, y| p = @panels[k]; p.origin + (p.x * x) + (p.y * y) }
      ways = @points.map { |k, _, _| @panels[k].normal }
      faces = []
      holes = {}
      @panels.each do |p|
        ls = p.spots.map(&:flatten)
        holes[faces.size] = ls[1..] if ls.size > 1
        faces << ls[0]
      end
      ends = {} # the short ends of a bend => the points along it
      @bends.each do |m|
        p1, p2, q1, q2 = m.sides
        n = @panels[m.one].normal
        axis = (@mesh.verts[m.b] - @mesh.verts[m.a]).normalize
        count = Finer.count([(m.angle / STEP).ceil, 1].max)
        turn = m.down ? m.angle : -m.angle
        far = m.down ? @radius + @thickness : -@radius
        rows = [[p1, q1], [p2, q2]].map do |from, to|
          c = verts[from] - (n * far)
          slide = axis * (verts[to] - verts[from]).dot(axis)
          (1...count).map do |i|
            w = n.rotate(axis, turn * i / count)
            verts << (c + (w * far) + (slide * (i / count.to_f)))
            ways << w
            verts.size - 1
          end.then { |l| [from, *l, to] }
        end
        count.times { |i| faces << [rows[1][i], rows[0][i], rows[0][i + 1], rows[1][i + 1]] }
        rows.each { |r| ends[[r[0], r[-1]]] = r; ends[[r[-1], r[0]]] = r.reverse }
      end
      n = verts.size
      total = faces.size
      total.times do |f|
        holes[faces.size] = holes[f].map { |l| l.map { |i| i + n }.reverse } if holes[f]
        faces << faces[f].map { |i| i + n }.reverse
      end
      @rim.each { |a, b| (ends[[a, b]] || [a, b]).each_cons(2) { |c, d| faces << [d, c, c + n, d + n] } }
      Mesh.new(verts + verts.each_with_index.map { |p, i| p - (ways[i] * @thickness) }, faces, holes: holes, soften: 20).compact
    end

    # Outermost flaps first, so that they do not get in the way of the next bend.
    def table
      done = {}
      rows = @bends.filter_map do |m|
        next done[m.number][3] += m.length if done[m.number]

        x, y = m.line.transpose.map(&:minmax)
        across = x[1] - x[0] < y[1] - y[0]
        slanted = [x, y].all? { |l, h| h - l > 0.05 }
        done[m.number] = [m.number, m.angle, m.down ? 'down' : 'up', m.length, slanted ? 'slanted, see drawing' : "#{Drawings.number(across ? x[0] : y[0])} from the #{across ? 'left' : 'bottom'}", 180 - m.angle]
      end
      rows = rows.grep(Array)
      [['Bend', 'Turn by degrees', 'Way', 'Inside angle', 'Inside radius mm', 'Length mm', 'Line mm']] +
        rows.map { |k, a, way, len, line, inside| [k, Drawings.number(a), way, Drawings.number(inside), Drawings.number(@radius), Drawings.number(len), line] }
    end
  end
end
