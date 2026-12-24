# frozen_string_literal: true

require_relative 'mesh'
require_relative 'fabrication'
require_relative 'flow'

module Cricket
  # Files for a laser cutter or router. Shapes are stored as short straight edges, but the corners of
  # those edges lie exactly on the circle or arc that was meant. So the true circle is found again, and
  # the file gets real circles and arcs.
  module Cutting
    LAYERS = { 'CUT' => [1, '#ff0000'], 'ENGRAVE' => [5, '#0000ff'], 'SHEET' => [8, '#808080'] }.freeze # DXF colour, SVG colour
    BENDS = { 'BEND_UP' => [3, '#00a000'], 'BEND_DOWN' => [6, '#d000d0'] }.freeze # only in files with bends
    HUGE = 1e6 # mm; a flatter arc is a line

    Circle = Struct.new(:x, :y, :r) do
      def closed? = true
      def length = 2 * Math::PI * r
      def area = Math::PI * r * r
      def arcs = 0
      def box = [x - r, y - r, x + r, y + r]
      def key = [x, y, r].map { |v| v.round(2) }
    end

    # points: [x, y, bulge], the bulge (a quarter of the angle, as a tangent) belongs to the edge that starts there.
    Path = Struct.new(:points, :closed) do
      def closed? = closed
      def edges = (closed ? points + [points[0]] : points).each_cons(2)
      def arcs = edges.count { |a, _| a[2] != 0 }
      def length = edges.sum { |a, b| d = Math.hypot(b[0] - a[0], b[1] - a[1]); a[2].zero? ? d : d * (t = 2 * Math.atan(a[2].abs)) / Math.sin(t) }
      def area = Kerf.area(self).abs # with what the arcs add
      def key = [closed, points.map { |p| [p[0].round(2), p[1].round(2)] }.sort]

      def box
        xs = []
        ys = []
        edges.each do |a, b|
          xs << a[0] << b[0]
          ys << a[1] << b[1]
          next if a[2].zero?

          c, r, from, sweep = Cutting.arc(a, b)
          4.times { |q| (((q * 90) - from) % 360 < sweep) && (xs << (c[0] + (r * [1, 0, -1, 0][q]))) && (ys << (c[1] + (r * [0, 1, 0, -1][q]))) }
        end
        [xs.min, ys.min, xs.max, ys.max]
      end
    end

    module_function

    def short(n) = n.round(4).to_s.sub(/\.0\z/, '')

    # Centre, radius, start angle and sweep (degrees, anticlockwise) of an edge with a bulge.
    def arc(a, b)
      dx = b[0] - a[0]
      dy = b[1] - a[1]
      k = ((1 / a[2]) - a[2]) / 2
      c = [((a[0] + b[0]) - (k * dy)) / 2, ((a[1] + b[1]) + (k * dx)) / 2]
      s = a[2].positive? ? a : b
      [c, Math.hypot(a[0] - c[0], a[1] - c[1]), Math.atan2(s[1] - c[1], s[0] - c[0]) * 180 / Math::PI, 4 * Math.atan(a[2].abs) * 180 / Math::PI]
    end

    # [[x, y], ...] => Circle or Path. turn: a corner sharper than this many degrees is a real corner.
    # smooth: a free curve becomes arcs that flow into each other, instead of short lines and arcs with small kinks.
    def trace(points, closed, tolerance: 0.02, turn: 25.0, smooth: false)
      pts = points.each_with_object([]) { |p, l| l << p if l.empty? || Math.hypot(p[0] - l[-1][0], p[1] - l[-1][1]) > 1e-6 }
      pts.pop if closed && pts.size > 1 && Math.hypot(pts[0][0] - pts[-1][0], pts[0][1] - pts[-1][1]) <= 1e-6
      return nil if pts.size < 2

      closed = false if pts.size < 3
      most = turn * Math::PI / 180
      if closed
        c = pts.size > 5 && fit(pts + [pts[0]], 0, pts.size, tolerance, most, whole: true)
        return Circle.new(*c) if c

        # An outline may start in the middle of an arc. Three steps further there is a real joint.
        round = pts + pts + [pts[0]]
        k = 0
        3.times { k = step(round, k, tolerance, most, [k + pts.size, round.size - 1].min)[0] }
        pts = pts.rotate(k % pts.size) + [pts[k % pts.size]]
      end
      out = []
      spans = []
      i = 0
      while i < pts.size - 1
        j, c = step(pts, i, tolerance, most)
        spans << [i, j, c]
        if c
          # More than half a circle becomes two arcs: not every program reads a larger one well.
          (c[3].abs > Math::PI * 1.05 ? [i, (i + j) / 2, j] : [i, j]).each_cons(2) { |a, b| out << [*pts[a], Math.tan(sweep(pts, a, b, c[0], c[1]) / 4)] }
        else
          out << [*pts[i], 0.0]
        end
        i = j
      end
      out = Flow.run(pts, spans, closed, tolerance, most) if smooth && spans.size > 1
      out << [*pts[-1], 0.0] unless closed
      Path.new(out, closed)
    end

    # The longest line or arc from point i: where it ends, and the arc if it is one.
    def step(pts, i, tolerance, most, last = pts.size - 1)
      line = reach(i + 1, last) { |j| straight?(pts, i, j, tolerance / 4) }
      bend = reach(i + 3, last) { |j| fit(pts, i, j, tolerance, most) }
      bend && bend > line ? [bend, fit(pts, i, bend, tolerance, most)] : [line, nil]
    end

    # The last j for which the block is true, or nil. Larger steps first, then closer.
    def reach(first, last)
      return nil if first > last || !yield(first)

      good = first
      step = 1
      while good < last
        j = [good + step, last].min
        break (bad = j) unless yield(j)

        good = j
        step *= 2
      end
      return good if good == last

      bad = [good + step, last].min
      while bad - good > 1
        m = (good + bad) / 2
        yield(m) ? good = m : bad = m
      end
      good
    end

    def straight?(pts, i, j, tolerance)
      a = pts[i]
      dx = pts[j][0] - a[0]
      dy = pts[j][1] - a[1]
      l = Math.hypot(dx, dy)
      return false if l < 1e-9

      ((i + 1)...j).all? do |k|
        px = pts[k][0] - a[0]
        py = pts[k][1] - a[1]
        ((px * dy) - (py * dx)).abs / l <= tolerance && ((px * dx) + (py * dy)).between?(0, l * l)
      end
    end

    # Do points i..j lie on one arc? => [x, y, radius, angle] or nil
    def fit(pts, i, j, tolerance, most, whole: false)
      n = j - i
      a, b, c = whole ? [pts[i], pts[i + (n / 3)], pts[i + (2 * n / 3)]] : [pts[i], pts[i + (n / 2)], pts[j]]
      ux = b[0] - a[0]
      uy = b[1] - a[1]
      vx = c[0] - a[0]
      vy = c[1] - a[1]
      d = 2 * ((ux * vy) - (uy * vx))
      return nil if d.abs < 1e-12

      u = (ux * ux) + (uy * uy)
      v = (vx * vx) + (vy * vy)
      x = a[0] + (((vy * u) - (uy * v)) / d)
      y = a[1] + (((ux * v) - (vx * u)) / d)
      r = Math.hypot(a[0] - x, a[1] - y)
      return nil if r > HUGE

      total = 0.0
      (i..j).each do |k|
        return nil if (Math.hypot(pts[k][0] - x, pts[k][1] - y) - r).abs > tolerance
        next if k == i

        t = angle(pts[k - 1], pts[k], x, y)
        return nil if t.abs > most || (t * total).negative? || t.zero?

        total += t
      end
      return nil if whole ? (total.abs - (2 * Math::PI)).abs > 1e-6 : total.abs > 2 * Math::PI

      [x, y, r, total].first(whole ? 3 : 4)
    end

    def angle(p, q, x, y)
      ax = p[0] - x
      ay = p[1] - y
      bx = q[0] - x
      by = q[1] - y
      Math.atan2((ax * by) - (ay * bx), (ax * bx) + (ay * by))
    end

    def sweep(pts, i, j, x, y) = ((i + 1)..j).sum { |k| angle(pts[k - 1], pts[k], x, y) }

    # Outlines of a flat plate or other mesh: the rims of its largest flat side, seen from above.
    def rims(shape)
      mesh = Coerce.convert(shape, :mesh)
      return [] if mesh.faces.empty?

      sides = Hash.new(0.0)
      flat = mesh.faces.each_index.map do |i|
        n = mesh.face_normal(i)
        next if n.z.abs < 0.99999

        k = [n.z.positive?, (mesh.verts[mesh.faces[i][0]].z / 0.01).round]
        sides[k] += mesh.face_area(i)
        k
      end
      raise CricketError, 'does not lie flat. Use Lay out on sheets first' if sides.empty?

      top = sides.max_by { |k, a| [a.round(3), k[0] ? 1 : 0] }[0]
      edges = {}
      flat.each_with_index { |k, i| mesh.loops(i).each { |l| l.each_with_index { |a, q| edges[[a, l[(q + 1) % l.size]]] = true } } if k == top }
      rim = edges.each_key.reject { |a, b| edges[[b, a]] }
      Fabrication.loops(rim, mesh.verts.map { |p| [p.x, p.y] }).map { |l| l.map { |v| [mesh.verts[v].x, mesh.verts[v].y] } }
    end

    # Moves closed cutting lines sideways by half the width of the cut: outlines outwards, holes inwards.
    # Lines stay lines, arcs keep their centre, circles stay circles.
    module Kerf
      SPIKE = 4 # a mitre longer than this many times the distance becomes a round corner
      FLAT = 0.005 # radians; a joint that turns less than this is smooth
      NUDGE = 0.0005 # mm

      # A line (c nil) or an arc from a to b. src: the edge it came from.
      Seg = Struct.new(:a, :b, :c, :r, :ccw, :src) do
        def sweep
          t = angle_to(b)
          t < 1e-9 ? 2 * Math::PI : t
        end

        def angle_to(p) = ((Math.atan2(p[1] - c[1], p[0] - c[0]) - Math.atan2(a[1] - c[1], a[0] - c[0])) * (ccw ? 1 : -1)) % (2 * Math::PI)
        def length = c ? sweep * r : Kerf.gap(a, b)

        # Unit direction at a point on it.
        def way(p)
          return [(b[0] - a[0]) / (l = Kerf.gap(a, b)), (b[1] - a[1]) / l] unless c

          x = (p[0] - c[0]) / r
          y = (p[1] - c[1]) / r
          ccw ? [-y, x] : [y, -x]
        end

        def flip = Seg.new(b, a, c, r, !ccw, src)
        def between(p, q) = Seg.new(p, q, c, r, ccw, src)

        # The same edge d further to the right, or nil when an arc shrinks away.
        def shift(d)
          unless c
            x, y = way(a)
            return Seg.new([a[0] + (y * d), a[1] - (x * d)], [b[0] + (y * d), b[1] - (x * d)], nil, nil, nil, src)
          end
          k = r + (ccw ? d : -d)
          k > 1e-6 ? Seg.new(on(a, k), on(b, k), c, k, ccw, src) : nil
        end

        def on(p, k = r) = [c[0] + ((p[0] - c[0]) * k / (l = Kerf.gap(p, c))), c[1] + ((p[1] - c[1]) * k / l)]

        # How far along the edge a point on its line or circle lies, or nil when it is beyond the ends.
        def along(p)
          unless c
            x, y = way(a)
            t = ((p[0] - a[0]) * x) + ((p[1] - a[1]) * y)
            return t.between?(-1e-7, length + 1e-7) ? t : nil
          end
          t = angle_to(p) * r
          t = 0.0 if t > (2 * Math::PI * r) - 1e-7
          t <= length + 1e-7 ? t : nil
        end

        def middle
          return [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2] unless c

          t = Math.atan2(a[1] - c[1], a[0] - c[0]) + (sweep / (ccw ? 2 : -2))
          [c[0] + (r * Math.cos(t)), c[1] + (r * Math.sin(t))]
        end

        def far(p)
          return r if c && Kerf.gap(p, c) < 1e-9

          q = foot(p)
          along(q) ? Kerf.gap(p, q) : [Kerf.gap(p, a), Kerf.gap(p, b)].min
        end

        def foot(p)
          return on(p) if c

          x, y = way(a)
          t = ((p[0] - a[0]) * x) + ((p[1] - a[1]) * y)
          [a[0] + (x * t), a[1] + (y * t)]
        end

        def box
          x0, x1 = [a[0], b[0]].minmax
          y0, y1 = [a[1], b[1]].minmax
          return [x0, y0, x1, y1] unless c

          most = sweep
          [[1, 0], [0, 1], [-1, 0], [0, -1]].each do |x, y|
            p = [c[0] + (x * r), c[1] + (y * r)]
            next if angle_to(p) > most

            x0 = p[0] if p[0] < x0
            x1 = p[0] if p[0] > x1
            y0 = p[1] if p[1] < y0
            y1 = p[1] if p[1] > y1
          end
          [x0, y0, x1, y1]
        end

        # Where the full lines or circles of two edges cross.
        def crossings(o)
          return o.crossings(self) if c && !o.c

          if !c && !o.c
            x, y = way(a)
            u, v = o.way(o.a)
            k = (x * v) - (y * u)
            return [] if k.abs < 1e-9

            t = (((o.a[0] - a[0]) * v) - ((o.a[1] - a[1]) * u)) / k
            return [[a[0] + (x * t), a[1] + (y * t)]]
          end
          if c
            l = Kerf.gap(c, o.c)
            return [] if l < 1e-9

            x = (o.c[0] - c[0]) / l
            y = (o.c[1] - c[1]) / l
            t = ((l * l) + (r * r) - (o.r * o.r)) / (2 * l)
            m = [c[0] + (x * t), c[1] + (y * t)]
            h = (r * r) - (t * t)
          else
            x, y = way(a)
            m = foot(o.c)
            h = (o.r * o.r) - ((m[0] - o.c[0])**2) - ((m[1] - o.c[1])**2)
            x, y = y, -x
          end
          return [] if h < -1e-9

          h = Math.sqrt([h, 0.0].max)
          [[m[0] - (y * h), m[1] + (x * h)], [m[0] + (y * h), m[1] - (x * h)]]
        end

        # Where two edges meet. Edges lying on each other meet where one of them ends.
        def meets(o)
          same = c && o.c ? Kerf.gap(c, o.c) < 1e-7 && (r - o.r).abs < 1e-7 : !c && !o.c && [o.a, o.b].all? { |p| Kerf.gap(p, foot(p)) < 1e-7 }
          list = same ? [a, b, o.a, o.b] : crossings(o)
          list.select { |p| along(p) && o.along(p) }
        end
      end

      # Things by their place, found again within 0.002 mm.
      class Spots
        def initialize = @cells = {}
        def key(p) = [(p[0] / 0.01).floor, (p[1] / 0.01).floor]
        def add(p, thing) = (@cells[key(p)] ||= []) << [p, thing]

        def near(p)
          x, y = key(p)
          (-1..1).flat_map { |i| (-1..1).flat_map { |j| @cells[[x + i, y + j]] || [] } }.filter_map { |q, thing| thing if Kerf.gap(p, q) < 0.002 }
        end
      end

      # Finds what lies near what, for thousands of boxes [x0, y0, x1, y1].
      class Cells
        def initialize(boxes)
          @boxes = boxes
          @x = boxes.map { |b| b[0] }.min || 0.0
          @y = boxes.map { |b| b[1] }.min || 0.0
          n = Math.sqrt(boxes.size).ceil.clamp(1, 200)
          @size = [((boxes.map { |b| b[2] }.max || 0) - @x) / n, ((boxes.map { |b| b[3] }.max || 0) - @y) / n, 1e-3].max
          @cells = {}
          boxes.each_with_index do |b, i|
            cell(b[0], @x).upto(cell(b[2], @x)) { |u| cell(b[1], @y).upto(cell(b[3], @y)) { |v| (@cells[[u, v]] ||= []) << i } }
          end
        end

        def cell(v, from) = ((v - from) / @size).floor

        def at(x, y)
          (@cells[[cell(x, @x), cell(y, @y)]] || []).select { |i| b = @boxes[i]; x >= b[0] && x <= b[2] && y >= b[1] && y <= b[3] }
        end

        def pairs
          @cells.each do |id, list|
            list.each_with_index do |i, k|
              a = @boxes[i]
              (k + 1...list.size).each do |m|
                b = @boxes[list[m]]
                next if a[0] > b[2] || a[2] < b[0] || a[1] > b[3] || a[3] < b[1]

                yield i, list[m] if id == [cell([a[0], b[0]].max, @x), cell([a[1], b[1]].max, @y)] # each pair once
              end
            end
          end
        end
      end

      module_function

      def gap(p, q) = Math.hypot(q[0] - p[0], q[1] - p[1])

      # Closed shapes => [moved shapes, { out:, in:, lost:, closed:, stuck:, near: }]. Everything else stays.
      def run(shapes, width)
        d = width / 2.0
        done = Hash.new(0)
        solid, rest = shapes.partition { |s| s.closed? && area(s).abs > 1e-9 }
        solid, twins = unlike(solid)
        done[:twice] = twins
        deep = depths(solid)
        moved = solid.each_with_index.flat_map do |s, i|
          hole = deep[i].odd?
          got, note = s.is_a?(Circle) ? circle(s, hole ? -d : d) : path(s, hole ? -d : d)
          done[note] += 1 if note
          done[hole ? :in : :out] += 1 unless note == :lost || note == :stuck
          got
        end
        done[:near] = touching(moved)
        [moved + rest, done]
      end

      def circle(s, d) = s.r + d > 1e-6 ? [[Circle.new(s.x, s.y, s.r + d)], nil] : [[], :lost]

      # One closed path moved outwards by d, or inwards when d is negative. It may fall apart or vanish.
      def path(s, d)
        segs = segs(s)
        quick = trimmed(segs, d)
        # A slot exactly as wide as the cut leaves a line without width. A hair less keeps it.
        quick ||= trimmed(segs, d.positive? ? d - NUDGE : d + NUDGE) if d.abs > NUDGE * 4
        return [[to_path(quick)], nil] if quick

        loops, narrow = untangled(s, segs, d.abs > NUDGE * 4 ? d - ((d <=> 0) * NUDGE) : d)
        return [[s], :stuck] unless loops
        return [[], :lost] if loops.empty?

        [loops.map { |l| to_path(l) }, narrow ? :closed : nil]
      end

      # Edges of a path, anticlockwise.
      def segs(s)
        list = s.edges.filter_map.with_index do |(a, b), i|
          next if gap(a, b) < 1e-7

          a[2].zero? ? Seg.new(a[0, 2], b[0, 2], nil, nil, nil, i) : Seg.new(a[0, 2], b[0, 2], *Cutting.arc(a, b)[0, 2], a[2].positive?, i)
        end
        area(s).negative? ? list.reverse.map(&:flip) : list
      end

      def area(s)
        return s.area if s.is_a?(Circle)

        s.edges.sum do |a, b|
          flat = ((a[0] * b[1]) - (b[0] * a[1])) / 2
          next flat if a[2].zero?

          t = 4 * Math.atan(a[2])
          flat + ((Cutting.arc(a, b)[1]**2) * (t - Math.sin(t)) / 2)
        end
      end

      # How the moved edges s and t meet at corner v: [end of s, start of t, edges in between], or nil when
      # they overlap there and have to be cut.
      def joint(v, s, t, d)
        x, y = s.way(v)
        u, w = t.way(v)
        turn = Math.atan2((x * w) - (y * u), (x * u) + (y * w))
        k = 1 + (x * u) + (y * w)
        sharp = k < 2.0 / (SPIKE * SPIKE)
        m = [v[0] + ((y + w) * d / k), v[1] - ((x + u) * d / k)] unless sharp
        p = s.shift(d)
        q = t.shift(d)
        if turn.abs < FLAT
          m = p.on(m) if p&.c
          m = q.on(m) if q&.c && !p&.c
          return [m, m, []]
        end
        if (s.c || t.c) && m
          guess = m
          m = p && q && p.crossings(q).min_by { |g| gap(g, m) }
          m = nil if m && gap(m, guess) > d.abs * Math.tan(turn.abs / 2) * 2 # bent edges may meet far away
        end
        return m && [m, m, [], true] if (turn * d).negative?

        p = s.c ? s.on(v, s.r + (s.ccw ? d : -d)) : p.b if p
        q = t.c ? t.on(v, t.r + (t.ccw ? d : -d)) : q.a if q
        # The way on past the end of an arc must be the short one.
        m = nil if m && ((p && s.c && beyond?(s, v, m)) || (q && t.c && beyond?(t.flip, v, m)))
        m ? [m, m, []] : [p, q, p && q ? [Seg.new(p, q, v, d.abs, d.positive?, -1)] : []]
      end

      def beyond?(arc, v, m) = (arc.between(v, m).angle_to(m)) > Math::PI / 2

      # The usual case: every edge survives, a little longer or shorter. nil when it does not.
      def trimmed(segs, d)
        n = segs.size
        ends = Array.new(n) { |i| joint(segs[i].a, segs[i - 1], segs[i], d) }
        return nil unless ends.all? { |p, q,| p && q }

        out = []
        segs.each_with_index do |s, i|
          m = s.shift(d) or return nil
          e = m.between(ends[i][1], ends[(i + 1) % n][0])
          return nil if gap(e.a, e.b) < 1e-7

          if s.c then return nil if e.sweep > s.sweep + 1.6
          else
            x, y = s.way(s.a)
            u, v = e.way(e.a)
            return nil if (x * u) + (y * v) < 0
          end
          out.concat(ends[i][2]) << e
        end
        size = out.size
        Cells.new(out.map(&:box)).pairs do |i, j|
          i, j = j, i if j < i
          joints = []
          joints << out[i].b if j == i + 1
          joints << out[j].b if i.zero? && j == size - 1
          return nil if out[i].meets(out[j]).any? { |p| joints.none? { |q| gap(p, q) < 1e-4 } }
        end
        out
      end

      # The hard case: all moved edges are cut where they cross, and only what keeps its distance stays.
      def untangled(shape, segs, d)
        n = segs.size
        ends = Array.new(n) { |i| joint(segs[i].a, segs[i - 1], segs[i], d) }
        raw = []
        segs.each_with_index do |s, i|
          m = s.shift(d)
          if m
            from = ends[i]
            to = ends[(i + 1) % n]
            a = from && from[1] && !from[3] ? from[1] : m.a
            b = to && to[0] && !to[3] ? to[0] : m.b
            raw << m.between(a, b) if gap(a, b) > 1e-7
          end
          raw.concat(ends[i][2]) if ends[i]
        end
        cuts = raw.map { |s| [[0.0, s.a], [s.length, s.b]] }
        Cells.new(raw.map(&:box)).pairs do |i, j|
          raw[i].meets(raw[j]).each { |p| [i, j].each { |k| cuts[k] << [raw[k].along(p), p] } }
        end
        old = Cells.new(segs.map { |s| s.box.zip([-1, -1, 1, 1]).map { |v, k| v + (k * d.abs) } })
        parts = raw.each_with_index.flat_map do |s, i|
          list = cuts[i].sort_by(&:first).each_with_object([]) { |c, l| l << c if l.empty? || c[0] - l[-1][0] > 1e-6 }
          list.each_cons(2).map { |(_, p), (_, q)| s.between(p, q) }
        end
        room = (d.abs * (1 - (FLAT**2))) - 1e-5
        parts.select! do |s|
          m = s.middle
          old.at(*m).none? { |k| segs[k].far(m) < room } && inside?(shape, m) == d.negative?
        end
        loops = chained(without_crumbs(single(parts), d.abs * SPIKE * 2)) or return nil
        kept = parts.to_h { |s| [s.src, true] }
        [loops, segs.any? { |s| !kept[s.src] && s.length > d.abs * 2 }]
      end

      # Two sides of a closed slot leave the same piece twice.
      def single(parts)
        seen = Spots.new
        parts.select do |s|
          m = s.middle
          seen.near(m).none? { |o| gap(o.a, s.a) < 0.002 && gap(o.b, s.b) < 0.002 } && seen.add(m, s)
        end
      end

      # Flat crossings and mitres that run into another side leave tails behind the crossing.
      def without_crumbs(parts, size)
        100.times do
          starts = Spots.new
          ends = Spots.new
          parts.each { |s| starts.add(s.a, s) && ends.add(s.b, s) }
          left = parts.reject { |s| s.length < size && (starts.near(s.b).empty? || ends.near(s.a).empty?) }
          return parts if left.size == parts.size

          parts = left
        end
        parts
      end

      # Pieces end to end => closed loops, or nil when an end is left over.
      def chained(parts)
        starts = Spots.new
        parts.each { |s| starts.add(s.a, s) }
        left = parts.to_h { |s| [s.object_id, s] }
        loops = []
        until left.empty?
          s = left.first[1]
          loop = []
          while s
            left.delete(s.object_id)
            s = s.between(loop[-1].b, s.b) if loop.any? && !s.c
            loop << s
            break if gap(s.b, loop[0].a) < 0.002

            s = starts.near(s.b).select { |o| left.key?(o.object_id) }.max_by(&:length)
          end
          return nil unless s

          loop = loop.slice_when { |p, q| p.src != q.src || p.src == -1 }.map { |l| l[0].between(l[0].a, l[-1].b) }
          loop[0] = loop.pop.then { |e| e.between(e.a, loop[0].b) } if loop.size > 2 && loop[0].src == loop[-1].src && loop[0].src != -1
          loops << loop if loop.size > 1 && area(to_path(loop)).abs > 1e-4
        end
        loops
      end

      def to_path(segs)
        Path.new(segs.flat_map do |s|
          next [[*s.a, 0.0]] unless s.c

          t = s.sweep * (s.ccw ? 1 : -1)
          t.abs > Math::PI * 1.05 ? [[*s.a, Math.tan(t / 8)], [*s.middle, Math.tan(t / 8)]] : [[*s.a, Math.tan(t / 4)]]
        end, true)
      end

      # Nearly the same outline twice would turn an outline into a hole.
      def unlike(shapes)
        seen = {}
        list = shapes.select do |s|
          b = s.box
          k = b.map { |v| (v / 0.05).round }
          twin = [-1, 0, 1].any? do |i|
            [-1, 0, 1].any? { |j| (seen[[k[0] + i, k[1] + j]] || []).any? { |o, c| c.zip(b).all? { |p, q| (p - q).abs < 0.03 } && (o.length - s.length).abs < 0.1 && (area(o).abs - area(s).abs).abs < 0.03 * s.length } }
          end
          (seen[k[0, 2]] ||= []) << [s, b] unless twin
          !twin
        end
        [list, shapes.size - list.size]
      end

      # How many other outlines lie around each one. Odd: it is a hole.
      def depths(shapes)
        cells = Cells.new(shapes.map(&:box))
        areas = shapes.map { |s| area(s).abs }
        shapes.each_with_index.map do |s, i|
          p = inner(s)
          cells.at(*p).count { |k| k != i && areas[k] > areas[i] && inside?(shapes[k], p) }
        end
      end

      def inside?(s, p)
        return gap(p, [s.x, s.y]) < s.r if s.is_a?(Circle)

        # The corners, and then the slices between each arc and its chord.
        s.edges.inject(Poly.inside_2d?(s.points, *p)) do |yes, (a, b)|
          next yes if a[2].zero?

          c, r = Cutting.arc(a, b)
          side = ((b[0] - a[0]) * (p[1] - a[1])) - ((b[1] - a[1]) * (p[0] - a[0]))
          gap(p, c) < r && side * a[2] < 0 ? !yes : yes
        end
      end

      # A point well inside a shape: the middle of the widest stretch halfway up.
      def inner(s)
        return [s.x, s.y] if s.is_a?(Circle)

        _, y0, _, y1 = s.box
        pts = outline(s)
        [0.4871, 0.2713, 0.7391].each do |k|
          y = y0 + ((y1 - y0) * k)
          xs = pts.each_index.filter_map do |i|
            a = pts[i - 1]
            b = pts[i]
            a[0] + ((b[0] - a[0]) * (y - a[1]) / (b[1] - a[1])) if (a[1] > y) != (b[1] > y)
          end
          wide = xs.sort.each_slice(2).select { |l| l.size == 2 }.max_by { |a, b| b - a }
          return [wide.sum / 2, y] if wide
        end
        pts[0]
      end

      # Corners for showing, with arcs in short steps.
      def outline(s)
        return Array.new(72) { |i| a = Math::PI * i / 36; [s.x + (s.r * Math.cos(a)), s.y + (s.r * Math.sin(a))] } if s.is_a?(Circle)

        list = s.edges.flat_map do |a, b|
          next [a[0, 2]] if a[2].zero?

          c, r, _, sweep = Cutting.arc(a, b)
          from = Math.atan2(a[1] - c[1], a[0] - c[0])
          n = (sweep / 7.5).ceil.clamp(1, 60)
          step = sweep * Math::PI / 180 / n * (a[2] <=> 0)
          Array.new(n) { |i| i.zero? ? a[0, 2] : [c[0] + (r * Math.cos(from + (i * step))), c[1] + (r * Math.sin(from + (i * step)))] }
        end
        s.closed ? list : list << s.points[-1][0, 2]
      end

      # Outlines that run into another one after moving.
      def touching(shapes)
        edges = []
        owner = []
        shapes.each_with_index do |s, i|
          list = s.is_a?(Circle) ? [[s.x + s.r, s.x - s.r], [s.x - s.r, s.x + s.r]].map { |a, b| Seg.new([a, s.y], [b, s.y], [s.x, s.y], s.r, true, i) } : segs(s)
          edges.concat(list)
          owner.concat([i] * list.size)
        end
        hit = {}
        Cells.new(edges.map(&:box)).pairs { |i, j| hit[[owner[i], owner[j]].minmax] ||= true if owner[i] != owner[j] && edges[i].meets(edges[j]).any? }
        hit.keys.flatten.uniq.size
      end
    end

    # What goes into the file, by layer.
    class Sheet
      attr_reader :layers, :notes

      def initialize = (@layers = LAYERS.keys.to_h { |k| [k, []] }) && (@notes = [])

      def cut = @layers['CUT']
      def look(layer) = LAYERS[layer] || BENDS.fetch(layer) # [DXF colour, SVG colour]
      def shapes = @layers.values.flatten
      def circles = shapes.grep(Circle).size
      def arcs = shapes.sum(&:arcs)
      def length = cut.sum(&:length)

      # Small shapes first, so that a hole is cut before the part around it comes loose. Nothing is cut twice.
      def tidy!
        all = shapes.size
        @layers.transform_values! { |l| l.uniq(&:key).sort_by { |s| s.closed? ? s.area : -1 } }
        twice = all - shapes.size
        @notes << "#{Fabrication.count(twice, 'double line')} left out" if twice.positive?
        open = cut.count { |s| !s.closed? }
        @notes << "#{Fabrication.count(open, 'cutting line')} not closed" if open.positive?
        self
      end

      # Moves the cutting line off the parts by half the width of the cut, so that they come out at their true size.
      def widen!(width)
        half = Cutting.short(width / 2.0)
        moved, n = Kerf.run(cut, width)
        @layers['CUT'] = moved.sort_by { |s| s.closed? ? s.area : -1 }
        @moved = "Cut width #{Cutting.short(width)} mm: #{Fabrication.count(n[:out], 'outline')} moved #{half} mm outwards, #{Fabrication.count(n[:in], 'hole')} #{half} mm inwards"
        @notes << "#{Fabrication.count(n[:twice], 'double line')} left out" if n[:twice].positive?
        @notes << "#{Fabrication.count(n[:lost], 'hole')} narrower than the cut width left out" if n[:lost].positive?
        @notes << "#{Fabrication.count(n[:closed], 'outline')} with a place narrower than the cut width, which is not cut out" if n[:closed].positive?
        @notes << "#{Fabrication.count(n[:stuck], 'outline')} could not be moved and will be cut as drawn" if n[:stuck].positive?
        @notes << "#{n[:near]} outlines run into each other: they are closer together than the cut width. Use a larger gap" if n[:near].positive?
        raise CricketError, 'Nothing is left to cut. Use a smaller cut width' if cut.empty?

        self
      end

      def box
        b = shapes.map(&:box).transpose
        [b[0].min, b[1].min, b[2].max, b[3].max]
      end

      def report
        x0, y0, x1, y1 = box
        out = ["#{Fabrication.count(cut.size, 'cutting line')}, #{(length / 1000).round(2)} m in all. " \
               "#{Fabrication.count(circles, 'true circle')} and #{Fabrication.count(arcs, 'true arc')}",
               "Size #{(x1 - x0).round(1)} x #{(y1 - y0).round(1)} mm"]
        out << "#{Fabrication.count(@layers['ENGRAVE'].size, 'engraving line')}" if @layers['ENGRAVE'].any?
        out << @moved if @moved
        (out + @notes).join("\n")
      end

      def to_s = "Cutting file, #{Fabrication.count(shapes.size, 'line')}"

      # DXF release 12, which every cutter reads. Units are mm.
      def dxf
        n = ->(v) { format('%.6f', v).sub(/\.?0+\z/, '').sub(/\A-0\z/, '0') }
        x0, y0, x1, y1 = box
        o = [0, 'SECTION', 2, 'HEADER', 9, '$ACADVER', 1, 'AC1009', 9, '$INSUNITS', 70, 4, 9, '$MEASUREMENT', 70, 1,
             9, '$EXTMIN', 10, n.(x0), 20, n.(y0), 30, 0, 9, '$EXTMAX', 10, n.(x1), 20, n.(y1), 30, 0, 0, 'ENDSEC',
             0, 'SECTION', 2, 'TABLES', 0, 'TABLE', 2, 'LTYPE', 70, 1, 0, 'LTYPE', 2, 'CONTINUOUS', 70, 0, 3, 'Solid line', 72, 65, 73, 0, 40, 0, 0, 'ENDTAB',
             0, 'TABLE', 2, 'LAYER', 70, @layers.size]
        @layers.each_key { |k| o.push(0, 'LAYER', 2, k, 70, 0, 62, look(k)[0], 6, 'CONTINUOUS') }
        o.push(0, 'ENDTAB', 0, 'ENDSEC', 0, 'SECTION', 2, 'ENTITIES')
        @layers.each do |layer, list|
          list.each do |s|
            next o.push(0, 'CIRCLE', 8, layer, 10, n.(s.x), 20, n.(s.y), 30, 0, 40, n.(s.r)) if s.is_a?(Circle)

            o.push(0, 'POLYLINE', 8, layer, 66, 1, 10, 0, 20, 0, 30, 0, 70, s.closed ? 1 : 0)
            s.points.each { |x, y, b| o.push(0, 'VERTEX', 8, layer, 10, n.(x), 20, n.(y), 30, 0, 42, format('%.9f', b)) }
            o.push(0, 'SEQEND', 8, layer)
          end
        end
        o.push(0, 'ENDSEC', 0, 'EOF')
        "#{o.each_slice(2).map { |c, v| "#{c.to_s.rjust(3)}\r\n#{v}" }.join("\r\n")}\r\n"
      end

      # One unit is one mm. SVG counts downwards, so the drawing is turned over.
      def svg
        x0, y0, x1, y1 = box
        n = ->(v) { (v.round(5) + 0.0).to_s.sub(/\.0\z/, '') }
        px = ->(p) { "#{n.(p[0] - x0)} #{n.(y1 - p[1])}" }
        body = @layers.reject { |_, l| l.empty? }.map do |layer, list|
          rows = list.map do |s|
            next %(  <circle cx="#{n.(s.x - x0)}" cy="#{n.(y1 - s.y)}" r="#{n.(s.r)}"/>) if s.is_a?(Circle)

            d = "M#{px.(s.points[0])}#{s.edges.map { |a, b| a[2].zero? ? " L#{px.(b)}" : " A#{r = n.(Cutting.arc(a, b)[1])} #{r} 0 #{a[2].abs > 1 ? 1 : 0} #{a[2].positive? ? 0 : 1} #{px.(b)}" }.join}"
            %(  <path d="#{d}#{' Z' if s.closed}"/>)
          end
          %(<g id="#{layer}" stroke="#{look(layer)[1]}">\n#{rows.join("\n")}\n</g>)
        end
        w, h = n.(x1 - x0), n.(y1 - y0)
        %(<?xml version="1.0" encoding="UTF-8"?>\n<svg xmlns="http://www.w3.org/2000/svg" width="#{w}mm" height="#{h}mm" viewBox="0 0 #{w} #{h}" fill="none" stroke-width="0.1">\n#{body.join("\n")}\n</svg>\n)
      end

      def text(kind) = kind.to_s.downcase.delete('.') == 'svg' ? svg : dxf
    end
  end
end
