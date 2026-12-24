# frozen_string_literal: true

require_relative 'folding_solver'
require_relative 'folding_patterns'
require_relative 'folding_tools'
require_relative 'surface'

module Cricket
  module Folding
    # Fits a folded sheet to a surface. The corners move as little as they can until the panels are flat and
    # the angles around every inner point add up to 360 degrees, so that the sheet can be unfolded.
    # (Conditions as in Tachi 2009, "Generalization of rigid-foldable quadrilateral-mesh origami".)
    class Fitting
      WORK = 1_000_000 # some eight seconds on a slow computer

      attr_reader :rounds, :off

      # points: where the corners should be. normals: directions in which it matters most.
      def initialize(points, faces, normals, flat_folding:)
        @faces = faces
        @want = points.flat_map(&:to_a)
        @points = @want.dup
        @normals = normals.flat_map(&:to_a)
        mesh = Mesh.new(points, faces)
        edges = mesh.edges
        @unit = edges.sum { |a, b| points[a].distance(points[b]) } / edges.size
        raise CricketError, 'The surface has no size' if @unit < 1e-6

        @want.map! { |v| v / @unit }
        @points.map! { |v| v / @unit }
        @quads = faces.select { |f| f.size == 4 }
        @fans = Folding.around(mesh).map do |v, ring|
          corners = ring.map { |f, _| l = faces[f]; i = l.index(v); [l[i - 1], l[(i + 1) % l.size]] }
          [v, corners]
        end
        @flat_folding = flat_folding && @fans.any?
        @conditions = @quads.map { |q| [:quad, q] } + @fans.map { |f| [:sum, f] } + (@flat_folding ? @fans.map { |f| [:half, f] } : [])
        uses = @conditions.map { |kind, c| kind == :quad ? c : [c[0], *c[1].flatten].uniq }
        on = Hash.new { |h, k| h[k] = [] }
        uses.each_with_index { |vs, i| vs.each { |v| on[v] << i } }
        @normal = Normal.new(@conditions.size, uses.each_with_index.map { |vs, i| [[i], vs.flat_map { |v| on[v] }.uniq - [i]] })
        raise CricketError, "That is too many panels to fit at once. Use fewer columns or rows#{', or turn Folds flat off' if flat_folding}" if @normal.work > WORK

        @rounds = 0
      end

      def run(most = 60)
        return self if @conditions.empty?

        still = 0
        reach = 0.1
        most.times do |round|
          rows, res = conditions
          @off = off = res.map(&:abs).max
          pull = round < most * 2 / 3 && still < 2 && off < 0.05
          break if off < 1e-10 && !pull

          @rounds += 1
          @normal.factor(rows, @points.size, [off * off * 0.1, 1e-2].min + 1e-9)
          move = across(rows, @normal.solve(res)).map(&:-@)
          if pull
            home = homeward
            jw = rows.map { |r| s = 0.0; j = 0; while j < r.size; s += r[j + 1] * home[r[j]]; j += 2; end; s }
            stay = across(rows, @normal.solve(jw))
            slide = home.each_with_index.map { |h, i| h - stay[i] }
            big = slide.map(&:abs).max
            still = big < 6e-3 ? still + 1 : 0
            # shorter steps where the way bends sharply
            reach = off > 3e-3 ? reach * 0.5 : [reach * 1.3, 0.1].min
            k = [1.0, reach / [big, 1e-12].max].min
            move = move.each_with_index.map { |m, i| m + (slide[i] * k) }
          end
          big = move.map(&:abs).max
          k = [1.0, 0.2 / [big, 1e-12].max].min
          @points = @points.each_with_index.map { |p, i| p + (move[i] * k) }
        end
        self
      end

      # A new goal: the sheet moves along with it.
      def aim(points, normals)
        want = points.flat_map { |p| (p / @unit).to_a }
        @points = @points.each_with_index.map { |p, i| p + want[i] - @want[i] }
        @want = want
        @normals = normals.flat_map(&:to_a)
      end

      def result = @points.each_slice(3).map { |x, y, z| V3.new(x * @unit, y * @unit, z * @unit) }

      private

      # Back to the surface; along the surface only a little.
      def homeward
        out = Array.new(@points.size)
        (0...@points.size).step(3) do |i|
          dx = @want[i] - @points[i]
          dy = @want[i + 1] - @points[i + 1]
          dz = @want[i + 2] - @points[i + 2]
          n = @normals
          s = ((dx * n[i]) + (dy * n[i + 1]) + (dz * n[i + 2])) * 0.9
          out[i] = (dx * 0.1) + (n[i] * s)
          out[i + 1] = (dy * 0.1) + (n[i + 1] * s)
          out[i + 2] = (dz * 0.1) + (n[i + 2] * s)
        end
        out
      end

      def across(rows, x)
        out = Array.new(@points.size, 0.0)
        rows.each_with_index do |r, i|
          v = x[i]
          j = 0
          while j < r.size
            out[r[j]] += r[j + 1] * v
            j += 2
          end
        end
        out
      end

      def conditions
        pts = @points.each_slice(3).map { |x, y, z| V3.new(x, y, z) }
        cache = {}
        rows = []
        res = []
        @conditions.each do |kind, c|
          if kind == :quad
            o, a, b, d = c.map { |i| pts[i] }
            u = a - o
            v = b - o
            w = d - o
            gu = v.cross(w)
            gv = w.cross(u)
            gw = u.cross(v)
            row = []
            put(row, c[0], -(gu + gv + gw))
            put(row, c[1], gu)
            put(row, c[2], gv)
            put(row, c[3], gw)
            res << u.dot(gu)
          else
            fan = cache[c[0]] ||= c[1].map { |p, q| bend(pts[c[0]], pts[p], pts[q]) }
            total = 0.0
            grads = Hash.new(V3::O)
            fan.each_with_index do |(t, gp, gq), i|
              next if kind == :half && i.odd?

              total += t
              p, q = c[1][i]
              grads[p] += gp
              grads[q] += gq
              grads[c[0]] -= gp + gq
            end
            row = []
            grads.each { |i, g| put(row, i, g) }
            res << (total - (kind == :half ? Math::PI : 2 * Math::PI))
          end
          rows << row
        end
        [rows, res]
      end

      # The angle at o between p and q, and how it changes when p and q move.
      def bend(o, p, q)
        a = p - o
        b = q - o
        la = [a.length, 1e-9].max
        lb = [b.length, 1e-9].max
        a /= la
        b /= lb
        s = [a.cross(b).length, 1e-6].max
        c = a.dot(b)
        [Math.atan2(s, c), ((a * c) - b) / (la * s), ((b * c) - a) / (lb * s)]
      end

      def put(row, i, g) = row << (3 * i) << g.x << ((3 * i) + 1) << g.y << ((3 * i) + 2) << g.z
    end

    module_function

    # Lays a folded sheet out flat. => [flat points in the same order, largest gap that was left between panels]
    def develop(mesh)
      n = mesh.verts.size
      edges = edge_faces(mesh)
      ways = Array.new(mesh.faces.size) { [] }
      edges.each { |k, (f, g)| (ways[f] << [g, k]) && ways[g] << [f, k] if g }
      own = mesh.faces.map do |f|
        pts = mesh.points_of(f)
        nrm = Poly.area_vector(pts)
        fr = Frame.new(pts[0], pts[1] - pts[0], nrm.cross(pts[1] - pts[0]))
        f.zip(Poly.to_2d(pts, fr)).to_h
      end
      c = mesh.center
      first = mesh.faces.each_index.min_by { |i| [mesh.face_center(i).distance(c).round(3), i] }
      laid = Array.new(mesh.faces.size)
      laid[first] = own[first]
      list = [first]
      list.each do |f|
        ways[f].each do |g, k|
          next if laid[g]

          a, b = k.divmod(n)
          pa, pb = laid[f].values_at(a, b)
          qa, qb = own[g].values_at(a, b)
          ux, uy = pb[0] - pa[0], pb[1] - pa[1]
          vx, vy = qb[0] - qa[0], qb[1] - qa[1]
          l = Math.hypot(ux, uy) * Math.hypot(vx, vy)
          co = ((ux * vx) + (uy * vy)) / l
          si = ((uy * vx) - (ux * vy)) / l
          laid[g] = own[g].transform_values { |x, y| x -= qa[0]; y -= qa[1]; [(x * co) - (y * si) + pa[0], (x * si) + (y * co) + pa[1]] }
          list << g
        end
      end
      raise CricketError, 'The mesh falls apart into several pieces. Use one at a time' if list.size < mesh.faces.size

      spots = Array.new(n) { [] }
      laid.each { |h| h.each { |v, p| spots[v] << p } }
      gap = 0.0
      flat = spots.map do |l|
        x = l.sum(&:first) / l.size
        y = l.sum(&:last) / l.size
        l.each { |p| gap = [gap, 2 * Math.hypot(p[0] - x, p[1] - y)].max }
        [x, y]
      end
      [flat, gap]
    end

    # The flat pattern of anything that can be unfolded.
    def flatten(pattern)
      return pattern.unfolded if pattern.flat

      a, b = pattern.bounds
      size = a.distance(b)
      nrm = pattern.faces.sum(V3::O) { |f| Poly.area_vector(pattern.points_of(f)) }.normalize
      lo, hi = pattern.verts.map { |p| p.dot(nrm) }.minmax
      return pattern if hi - lo <= [0.01, size * 1e-5].max

      flat, gap = develop(pattern)
      raise CricketError, "This mesh cannot be unfolded in one piece: gaps of #{gap.round(1)} mm stay open. Use Check pattern to find the points" if gap > size * 1e-5

      Pattern.new(flat.map { |x, y| V3.new(x, y) }, pattern.faces, pattern.creases, color: pattern.color)
    end

    # Does the border of a flat pattern run over itself?
    def laps?(sheet)
      ring = sheet.rings[0].map { |i| sheet.at[i] }
      sides = ring.each_index.map { |i| [ring[i - 1], ring[i]] }
      order = sides.each_index.sort_by { |i| [sides[i][0][0], sides[i][1][0]].min }
      order.each_with_index.any? do |i, k|
        a, b = sides[i]
        far = [a[0], b[0]].max
        (k + 1).upto(order.size - 1).any? do |m|
          j = order[m]
          c, d = sides[j]
          break false if [c[0], d[0]].min > far
          next false if [1, ring.size - 1].include?((i - j).abs)

          Poly.segments_cross?(a, b, c, d)
        end
      end
    end

    # Corners of a folded sheet laid over a surface: [points, faces, normals, heights, [u, v]]
    # depth and lean are shares of a panel.
    def cover(surface, kind, columns, rows, depth, lean)
      kind == 'miura' ? cover_miura(surface, columns, rows, depth, lean) : cover_waterbomb(surface, columns, rows, depth, lean)
    end

    def cover_miura(surface, columns, rows, depth, lean)
      cell = surface.iso(:v, 0.5).length / (rows + lean)
      uv = []
      high = []
      (0..rows).each do |j|
        (0..columns).each do |i|
          uv << [i / columns.to_f, (j + (i.odd? ? lean : 0)) / (rows + lean)]
          high << ((j.odd? ? 0.5 : -0.5) * depth * cell)
        end
      end
      w = columns + 1
      faces = Array.new(rows) { |j| Array.new(columns) { |i| a = (j * w) + i; [a, a + 1, a + w + 1, a + w] } }.flatten(1)
      lift(surface, uv, high, faces)
    end

    def cover_waterbomb(surface, columns, rows, depth, lean)
      n = columns * 2
      flat = Patterns.waterbomb(columns, rows, 2.0, 1.0)
      cell = surface.iso(:v, 0.5).length / rows
      uv = []
      high = []
      flat.verts.each do |p|
        k = p.x.round
        j = p.y.floor
        centre = (p.y - j - 0.5).abs < 0.1
        # Along the row lines, corners and middles of the squares step to and fro.
        y = centre ? p.y + (lean / 2) : p.y + ((k + p.y.round).even? ? 0 : lean)
        uv << [k / n.to_f, y / (rows + lean)]
        high << ((centre ? -0.5 : 0.5) * depth * cell)
      end
      lift(surface, uv, high, flat.faces)
    end

    def lift(surface, uv, high, faces)
      at = uv.map { |u, v| surface.at(u, v) }
      normals = uv.map { |u, v| surface.normal(u, v) }
      [at.each_with_index.map { |p, i| p + (normals[i] * high[i]) }, faces, normals, high, uv]
    end

    # The surface on its way from a flat sheet (0) to its own shape (1).
    def halfway(surface, t)
      f = surface.frame(0.5, 0.5)
      w = surface.iso(:u, 0.5).length
      h = surface.iso(:v, 0.5).length
      m = surface.rows.size
      n = surface.columns
      rows = surface.rows.each_with_index.map do |r, j|
        r.each_with_index.map { |p, i| f.point(((i / (n - 1.0)) - 0.5) * w, ((j / (m - 1.0)) - 0.5) * h).lerp(p, t) }
      end
      Surface.new(rows, smooth: surface.smooth)
    end

    # distance: how far corners are from where they belong, measured across the surface.
    # amount: 0..1, how far the pattern is folded in the sense of Rigid. open: gaps when it is laid flat.
    Fit = Struct.new(:mesh, :flat, :distance, :mean, :open, :angle_error, :warp, :amount, :rounds, keyword_init: true) do
      def miss = open + (angle_error / 360)
      def good? = open < 1e-5 && angle_error < 0.01
    end

    def faces_of(kind, columns, rows) = columns * rows * (kind == 'miura' ? 1 : 6)

    # The sheet starts flat, already folded, and follows the surface while that bends into shape. Fitted in one
    # go it would press its folds flat where the surface curves along the zigzags.
    def fit(surface, kind, columns, rows, depth: 0.5, lean: 0.6, flat_folding: true, direction: 'auto')
      surface = opened(surface)
      turned = direction == 'v' || (direction == 'auto' && kind == 'miura' && curl(surface, :u) > curl(surface, :v) * 1.05)
      surface = Surface.new(surface.rows.transpose.map(&:reverse), smooth: surface.smooth) if turned
      # Small steps cost time, so they are only used when large ones lose the way.
      tries = columns * rows > 130 ? [6, 12] : [6, 12, 24]
      best = nil
      tries.each do |stages|
        way = attempt(surface, kind, columns, rows, depth, lean, flat_folding, stages, stages == tries.last) or next
        best = way if best.nil? || way.miss < best.miss
        break if best.good?
      end
      best
    end

    # Turns the flat pattern the way the folded sheet lies.
    def facing(flat, pts)
      cx, cy = flat.transpose.map { |l| l.sum / l.size }
      mid = Poly.average(pts)
      c = s = 0.0
      flat.zip(pts) do |(x, y), p|
        c += ((x - cx) * (p.x - mid.x)) + ((y - cy) * (p.y - mid.y))
        s += ((x - cx) * (p.y - mid.y)) - ((y - cy) * (p.x - mid.x))
      end
      l = Math.hypot(c, s)
      return flat if l < 1e-12

      flat.map { |x, y| [((x * c) - (y * s)) / l, ((x * s) + (y * c)) / l] }
    end

    def attempt(surface, kind, columns, rows, depth, lean, flat_folding, stages, last)
      it = goal = nil
      lost = false
      (0..stages).each do |k|
        goal = cover(k == stages ? surface : halfway(surface, k / stages.to_f), kind, columns, rows, depth, lean)
        it ? it.aim(goal[0], goal[2]) : it = Fitting.new(*goal[0, 3], flat_folding: flat_folding)
        it.run(k == stages ? 40 : (last ? 4 : 3)) unless lost
        lost ||= k < stages && it.off && it.off > 0.03
        return if lost && !last
      end
      pts = it.result
      faces, _, high, uv = goal.drop(1)
      mesh = Mesh.new(pts, faces)
      size = mesh.then { |m| a, b = m.bounds; a.distance(b) }
      flat, gap = develop(mesh)
      gap = size unless gap.finite?
      off = pts.each_with_index.map { |p, i| (height_over(surface, p, uv[i]) - high[i]).abs }
      now = angles(mesh)
      full = now.transform_values { |v| v.negative? ? -180.0 : 180.0 }
      sin = now.values.map { |v| Math.sin(v * DEG).abs }
      amount = sin.sum < 1e-9 ? 0.0 : now.values.each_with_index.sum { |v, i| v.abs * sin[i] } / (180 * sin.sum)
      flat = facing(flat, pts)
      x0, y0 = flat.transpose.map(&:min)
      flat_points = flat.map { |x, y| V3.new(x - x0, y - y0) }
      errors = around(mesh).map { |v, ring| (ring.sum { |f, _| corner(mesh, f, v) } - 360).abs }
      warp = faces.map { |f| f.size < 4 ? 0.0 : mesh.points_of(f).then { |l| nr = Poly.area_vector(l).normalize; lo, hi = l.map { |p| p.dot(nr) }.minmax; hi - lo } }.max
      Fit.new(mesh: Pattern.new(pts, faces, full, flat: flat_points), flat: Pattern.new(flat_points, faces, full),
              distance: off.max, mean: off.sum / off.size, open: gap / size, angle_error: errors.max || 0.0, warp: warp, amount: amount, rounds: it.rounds)
    end

    # A surface that closes on itself is cut open along its seam.
    def opened(s)
      return s unless s.closed_u || s.closed_v

      rows = s.closed_u ? s.rows.map { |r| r + [r[0]] } : s.rows
      Surface.new(s.closed_v ? rows + [rows[0]] : rows, smooth: s.smooth)
    end

    # How much a surface turns along u or v, in degrees.
    def curl(surface, way)
      [0.25, 0.5, 0.75].sum do |t|
        pts = Array.new(13) { |i| way == :u ? surface.at(i / 12.0, t) : surface.at(t, i / 12.0) }
        pts.each_cons(3).sum { |a, b, c| u = b - a; v = c - b; Math.atan2(u.cross(v).length, u.dot(v)) / DEG }
      end / 3
    end

    # How far a point is from a surface, looking near the given place first.
    def height_over(surface, p, uv)
      u, v = uv
      6.times do
        o = surface.at(u, v)
        hu = u > 0.5 ? -1e-3 : 1e-3
        hv = v > 0.5 ? -1e-3 : 1e-3
        a = (surface.at(u + hu, v) - o) / hu
        b = (surface.at(u, v + hv) - o) / hv
        d = p - o
        aa, ab, bb = a.dot(a), a.dot(b), b.dot(b)
        det = (aa * bb) - (ab * ab)
        break if det.abs < 1e-9 * aa * bb || det.zero?

        du = ((d.dot(a) * bb) - (d.dot(b) * ab)) / det
        dv = ((d.dot(b) * aa) - (d.dot(a) * ab)) / det
        u = (u + du).clamp(0.0, 1.0)
        v = (v + dv).clamp(0.0, 1.0)
        break if du.abs + dv.abs < 1e-7
      end
      (p - surface.at(u, v)).dot(surface.normal(u, v))
    end
  end
end
