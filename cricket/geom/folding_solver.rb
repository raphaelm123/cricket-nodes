# frozen_string_literal: true

require_relative 'folding'
require_relative 'fabrication'

module Cricket
  module Folding
    # Solves (J J' + a little) x = b for a sparse J, by Cholesky with an envelope. The little extra settles
    # conditions that repeat each other; it does not change J' x.
    class Normal
      # blocks: rows of J that belong together share the same unknowns, given as lists of row numbers.
      def initialize(count, near)
        @n = count
        order(near)
      end

      attr_reader :work

      # rows: [[unknown, value, unknown, value, ...]] in the order of the conditions
      def factor(rows, unknowns, extra)
        uses = Array.new(unknowns) { [] }
        rows.each_with_index do |r, i|
          k = @place[i]
          j = 0
          while j < r.size
            uses[r[j]] << k << r[j + 1]
            j += 2
          end
        end
        l = @first.each_with_index.map { |f, i| Array.new(i - f + 1, 0.0) }
        uses.each do |u|
          a = 0
          while a < u.size
            i = u[a]
            x = u[a + 1]
            b = 0
            while b < u.size
              j = u[b]
              l[i][j - @first[i]] += x * u[b + 1] if j <= i
              b += 2
            end
            a += 2
          end
        end
        i = 0
        while i < @n
          ri = l[i]
          fi = @first[i]
          ri[-1] += extra
          j = fi
          while j < i
            rj = l[j]
            fj = @first[j]
            s = ri[j - fi]
            k = fi > fj ? fi : fj
            p = k - fi
            q = k - fj
            e = j - fi
            while p < e - 3 # four at a time: this is where the time goes
              s -= (ri[p] * rj[q]) + (ri[p + 1] * rj[q + 1]) + (ri[p + 2] * rj[q + 2]) + (ri[p + 3] * rj[q + 3])
              p += 4
              q += 4
            end
            while p < e
              s -= ri[p] * rj[q]
              p += 1
              q += 1
            end
            ri[e] = s * rj[-1] # the diagonal holds 1 / d
            j += 1
          end
          d = ri[-1]
          k = 0
          e = i - fi
          while k < e
            d -= ri[k] * ri[k]
            k += 1
          end
          ri[-1] = d > extra * 1e-3 ? 1 / Math.sqrt(d) : 0.0
          i += 1
        end
        @l = l
        self
      end

      def solve(b)
        y = Array.new(@n, 0.0)
        b.each_with_index { |v, i| y[@place[i]] = v }
        @l.each_with_index do |r, i|
          s = y[i]
          j = @first[i]
          k = 0
          while j < i
            s -= r[k] * y[j]
            j += 1
            k += 1
          end
          y[i] = s * r[-1]
        end
        i = @n - 1
        while i >= 0
          r = @l[i]
          s = y[i] *= r[-1]
          j = @first[i]
          k = 0
          while j < i
            y[j] -= r[k] * s
            j += 1
            k += 1
          end
          i -= 1
        end
        Array.new(@n) { |q| y[@place[q]] }
      end

      private

      # Numbers the conditions so that neighbours stay close together (reverse Cuthill-McKee).
      # near: [[conditions of one block], [numbers of neighbouring blocks]]
      def order(near)
        seen = Array.new(near.size)
        list = []
        near.each_index.sort_by { |i| [near[i][1].size, i] }.each do |s|
          next if seen[s]

          s = far_end(near, far_end(near, s))
          seen[s] = true
          list << s
          k = list.size - 1
          while k < list.size
            near[list[k]][1].reject { |j| seen[j] }.uniq.sort_by { |j| [near[j][1].size, j] }.each { |j| (seen[j] = true) && list << j }
            k += 1
          end
        end
        list.reverse!
        @place = Array.new(@n)
        at = 0
        start = {}
        list.each do |b|
          start[b] = at
          near[b][0].each { |r| @place[r] = at; at += 1 }
        end
        @first = Array.new(@n)
        near.each_with_index do |(rows, others), b|
          low = [start[b], *others.map { |o| start[o] }].min
          rows.each { |r| @first[@place[r]] = low }
        end
        @work = @first.each_with_index.sum { |f, i| (i - f)**2 }
      end

      def far_end(near, s)
        seen = { s => true }
        level = [s]
        loop do
          nxt = level.flat_map { |i| near[i][1] }.uniq.reject { |j| seen[j] }
          return level.min_by { |i| [near[i][1].size, i] } if nxt.empty?

          nxt.each { |j| seen[j] = true }
          level = nxt
        end
      end
    end

    # Rigid folding. The unknowns are the fold angles alone, so that no panel can stretch or bend. All the
    # way round every inner point the turns must cancel out (Tachi 2009, "Simulation of rigid origami").
    # Of all ways to do that, the one closest to `amount` x the largest angle of every fold is taken.
    class Rigid
      WORK = 6_000_000 # about ten seconds on a slow computer
      EXACT = 1e-9

      attr_reader :rounds

      def initialize(sheet)
        @sheet = sheet
        cs = sheet.creases
        @m = cs.size
        @x = cs.map(&:x)
        @y = cs.map(&:y)
        # Joints without a mark only follow, but folding them costs a little, which keeps the answer unique.
        @pull = cs.map { |c| c.most.zero? ? 0.05 : 1.0 }
        @loops = sheet.loops
        rows = 0
        @at = @loops.map { |l| r = rows; rows += l.hole ? 6 : 3; r }
        @rows = rows
        on = Array.new(@m) { [] }
        @loops.each_with_index { |l, i| l.steps.each { |k, _| on[k] << i } }
        near = @loops.each_with_index.map { |l, i| [Array.new(l.hole ? 6 : 3) { |r| @at[i] + r }, l.steps.flat_map { |k, _| on[k] }.uniq - [i]] }
        @normal = Normal.new(rows, near)
        raise CricketError, 'This pattern is too large to fold at once. Use fewer panels' if @normal.work > WORK

        @rounds = 0
      end

      # Angles in radians for an amount 0..1, and the share of it that was reached.
      def fold(amount)
        full = @sheet.creases.map { |c| c.most * DEG }
        return [full.map { |g| g * amount }, amount] if @loops.empty? || amount.zero?

        done, rho = start(full)
        return [Array.new(@m, 0.0), 0.0] unless rho

        # One large step is enough where the guess is exact.
        step = (amount - done).abs
        step = [step, 0.25].min unless off(ahead(rho, full, amount)) < 1e-6
        loop do
          to = done < amount ? [done + step, amount].min : [done - step, amount].max
          try = settle(ahead(rho, full, to), full.map { |g| g * to }, (to - amount).abs < 1e-12)
          if try
            rho = try
            done = to
            break if to == amount
          else
            step /= 2
            break if step < 0.004
          end
        end
        [rho, done]
      end

      # The first state away from flat decides which way every fold goes. Close to flat all ways lie close
      # together, so it is taken well away from it, and all amounts, large and small, are reached from there.
      def start(full)
        best = nil
        [0.2, 0.3, 0.12, 0.4, 0.06].each do |a|
          rho = settle(full.map { |g| g * a }, full.map { |g| g * a }, false) or next
          wrong = rho.each_with_index.count { |r, k| r * full[k] < -1e-9 }
          best = [wrong, a, rho] if best.nil? || wrong < best[0]
          break if wrong.zero?
        end
        best&.drop(1)
      end

      # Folds that turn the other way than they are marked.
      def wrong(rho) = @sheet.creases.each_index.select { |k| rho[k] * @sheet.creases[k].most < -1e-6 }

      # Is this a state that cannot move on without bending a panel?
      def stiff?(rho)
        return false if @loops.empty? || rho.all? { |r| r.abs < 1e-9 }

        full = @sheet.creases.map(&:most)
        rows, = conditions(rho)
        factor(rows)
        stay = turn(rows, @normal.solve(rows.map { |r| (0...r.size).step(2).sum { |j| r[j + 1] * full[r[j]] } }))
        full.each_with_index.sum { |f, k| (f - stay[k])**2 } < 1e-4 * full.sum { |f| f * f }
      end

      def off(rho) = conditions(rho)[1].map(&:abs).max || 0.0

      # A guess for the next stage: at points where four folds meet, the tangents of the half angles
      # keep their ratios all the way, which makes this guess exact for miura and its relatives.
      def ahead(rho, goal, to)
        t = rho.map { |r| Math.tan(r.clamp(-3.1, 3.1) / 2) }
        lo = -12.0
        hi = 40.0
        cost = lambda do |e|
          s = Math.exp(e)
          c = 0.0
          t.each_with_index { |v, k| d = (2 * Math.atan(v * s)) - (goal[k] * to); c += d * d * @pull[k] }
          c
        end
        g = (Math.sqrt(5) - 1) / 2
        80.times do
          a = hi - (g * (hi - lo))
          b = lo + (g * (hi - lo))
          cost.(a) < cost.(b) ? hi = b : lo = a
        end
        s = Math.exp((lo + hi) / 2)
        t.map { |v| 2 * Math.atan(v * s) }
      end

      # Newton steps back onto the possible states, sliding along them towards the goal.
      def settle(rho, goal, last)
        40.times do |round|
          rows, res = conditions(rho)
          off = res.map(&:abs).max
          return nil if off > 1.5 || (round > 8 && off > 0.3)

          factor(rows)
          back = turn(rows, @normal.solve(res))
          want = goal.each_with_index.map { |g, k| (g - rho[k]) * @pull[k] }
          jw = rows.map { |r| s = 0.0; j = 0; while j < r.size; s += r[j + 1] * want[r[j]]; j += 2; end; s }
          along = turn(rows, @normal.solve(jw))
          along = want.each_with_index.map { |w, k| w - along[k] }
          big = along.map(&:abs).max
          fix = back.map(&:abs).max
          k = [1.0, 0.5 / [big, 1e-12].max].min
          h = [1.0, 0.7 / [fix, 1e-12].max].min
          rho = rho.each_with_index.map { |r, i| (r - (back[i] * h) + (along[i] * k)).clamp(-Math::PI, Math::PI) }
          return finish(rho) if big < (last ? 1e-5 : 0.05) && fix < 1e-2
        end
        finish(rho)
      end

      # Only back onto the possible states. The last factors are close enough to be used again.
      def finish(rho)
        12.times do |round|
          rows, res = conditions(rho)
          return rho if res.map(&:abs).max < EXACT

          factor(rows) if round == 5
          back = turn(@rows_then, @normal.solve(res)) # rows and factors of the same moment, or repeated conditions blow up
          rho = rho.each_with_index.map { |r, i| (r - back[i]).clamp(-Math::PI, Math::PI) }
        end
        off(rho) < 1e-6 ? rho : nil
      end

      def factor(rows)
        @rounds += 1
        @rows_then = rows
        @normal.factor(rows, @m, 1e-9)
      end

      def turn(rows, x)
        out = Array.new(@m, 0.0)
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

      # Rows of the derivative and what is left over, for every loop.
      def conditions(rho)
        rows = Array.new(@rows)
        res = Array.new(@rows, 0.0)
        c = rho.map { |r| Math.cos(r / 2) }
        s = rho.map { |r| Math.sin(r / 2) }
        @loops.each_with_index do |l, i|
          w = 1.0
          x = y = z = 0.0
          r0 = []
          r1 = []
          r2 = []
          l.steps.each do |k, side|
            dx = @x[k]
            dy = @y[k]
            # the fold line, turned by all folds before it
            tx = -2 * z * dy
            ty = 2 * z * dx
            tz = 2 * ((x * dy) - (y * dx))
            r0 << k << (side * (dx + (w * tx) + (y * tz) - (z * ty)))
            r1 << k << (side * (dy + (w * ty) + (z * tx) - (x * tz)))
            r2 << k << (side * ((w * tz) + (x * ty) - (y * tx)))
            sk = s[k] * side
            ck = c[k]
            qx = sk * dx
            qy = sk * dy
            w, x, y, z = (w * ck) - (x * qx) - (y * qy), (w * qx) + (x * ck) - (z * qy), (w * qy) + (y * ck) + (z * qx), (z * ck) + (x * qy) - (y * qx)
          end
          a = @at[i]
          rows[a] = r0
          rows[a + 1] = r1
          rows[a + 2] = r2
          # a turn of 360 degrees is no way back
          g = w.negative? ? 2.0 : 0.0
          res[a] = (2 * x) + g
          res[a + 1] = 2 * y
          res[a + 2] = 2 * z
          around_hole(l, a, rho, rows, res) if l.hole
        end
        [rows, res]
      end

      def around_hole(l, a, rho, rows, res)
        size = @sheet.size
        o = V3.new(*@sheet.at[l.vertex], 0)
        pose = Pose::HOME
        more = [[], [], []]
        l.steps.each do |k, side|
          c = @sheet.creases[k]
          axis = pose.turn(V3.new(c.x * side, c.y * side, 0))
          v = axis.cross(o - pose.point(V3.new(c.px, c.py, 0))) / size
          more[0] << k << v.x
          more[1] << k << v.y
          more[2] << k << v.z
          pose = pose.over(c, rho[k] * side)
        end
        t = (pose.point(o) - o) / size
        3.times do |i|
          rows[a + 3 + i] = more[i]
          res[a + 3 + i] = t.to_a[i]
        end
      end

      # Where every panel goes when the first one stays: worked outwards from it, fold by fold.
      def poses(rho, first)
        out = Array.new(@sheet.faces.size)
        out[first] = Pose::HOME
        list = [first]
        list.each do |f|
          @sheet.ways[f].each do |k, g, side|
            next if out[g]

            out[g] = out[f].over(@sheet.creases[k], rho[k] * side)
            list << g
          end
        end
        out
      end
    end

    # A turn and a move.
    class Pose
      attr_reader :x, :y, :z, :o

      def initialize(x, y, z, o)
        @x = x
        @y = y
        @z = z
        @o = o
      end

      HOME = new(V3::X, V3::Y, V3::Z, V3::O)

      def turn(v) = V3.new((@x.x * v.x) + (@y.x * v.y) + (@z.x * v.z), (@x.y * v.x) + (@y.y * v.y) + (@z.y * v.z), (@x.z * v.x) + (@y.z * v.y) + (@z.z * v.z))
      def point(v) = turn(v) + @o

      # First a turn about a fold of the flat pattern, then this pose.
      def over(crease, angle)
        d = V3.new(crease.x, crease.y, 0)
        c = Math.cos(angle)
        s = Math.sin(angle)
        px = crease.px
        py = crease.py
        cols = [V3::X, V3::Y, V3::Z].map { |e| (e * c) + (d.cross(e) * s) + (d * (d.dot(e) * (1 - c))) }
        p = V3.new(px, py, 0)
        o = p - (cols[0] * px) - (cols[1] * py)
        Pose.new(turn(cols[0]), turn(cols[1]), turn(cols[2]), point(o))
      end
    end

    # What came out of folding. mesh: the folded Pattern. angles: degrees, for every fold of the sheet.
    # reached: how far the folds really are, on average, as a share of their largest angle.
    # stretch: largest change in length of any side or diagonal of a panel, as a share. warp: mm out of flat.
    State = Struct.new(:mesh, :sheet, :angles, :reached, :stuck, :stretch, :warp, :wrong, :rounds, keyword_init: true)

    module_function

    # Folds a pattern, from flat. keep: number of the panel that stays where it is, or nil to stand it level.
    def fold(pattern, amount, keep: nil, turn_over: false)
      pattern = flatten(pattern)
      sheet = Sheet.new(pattern)
      raise CricketError, 'The pattern falls apart into several pieces. Fold them one by one' if sheet.pieces > 1
      raise CricketError, 'No fold is marked as mountain or valley. Wire the lines into Mountain and Valley, or use Fold pattern' if sheet.creases.all? { |c| c.most.zero? }

      sheet.creases.each { |c| c.most = -c.most } if turn_over
      solver = Rigid.new(sheet)
      # A sheet pressed quite flat has no up and down any more, so it stops a hair's breadth before.
      full = amount
      amount = [amount, 0.9995].min if sheet.creases.any? { |c| c.most.abs > 179.9 }
      rho, reached = solver.fold(amount)
      mid = Poly.average(sheet.at.map { |x, y| V3.new(x, y) })
      first = keep || sheet.middles.each_index.min_by { |i| x, y = sheet.middles[i]; [Math.hypot(x - mid.x, y - mid.y).round(3), i] }
      poses = solver.poses(rho, first)
      poses = level(sheet, poses, mid) unless keep
      n = sheet.at.size
      sum = Array.new(n, V3::O)
      count = Array.new(n, 0)
      sheet.faces.each_with_index do |f, i|
        f.each do |v|
          x, y = sheet.at[v]
          sum[v] += poses[i].point(V3.new(x, y, 0))
          count[v] += 1
        end
      end
      pts = sum.each_with_index.map { |p, i| p / count[i] }
      pts = settle_down(pts) unless keep
      stretch, warp = strain(sheet, pts)
      # Where nothing can move on, or the folds hardly followed, what counts is how far they are closed.
      most = sheet.creases.map { |c| c.most * DEG }
      share = rho.each_with_index.sum { |r, i| r * most[i] } / most.sum { |m| m * m }
      stuck = reached < amount - 1e-9 || share < amount * 0.4 || solver.stiff?(rho)
      reached = stuck ? [reached, share].min : full
      verts = pts.map { |p| sheet.frame.point(p.x, p.y, p.z) }
      creases = pattern.creases
      creases = creases.transform_values(&:-@) if turn_over
      mesh = Pattern.new(verts, pattern.faces, creases, flat: pattern.verts, color: pattern.color)
      State.new(mesh: mesh, sheet: sheet, angles: rho.map { |r| r / DEG }, reached: reached, stuck: stuck, stretch: stretch, warp: warp, wrong: solver.wrong(rho), rounds: solver.rounds)
    end

    # Turns everything so that the middle of the sheet lies level and keeps its direction. The panels around a
    # point (or beside a fold) are averaged first: in a miura their slopes cancel out exactly. Only those near
    # the middle count, so that a sheet that closes to a ring does not tip over on the way.
    def level(sheet, poses, mid)
      reach = sheet.creases.sum(&:length) / sheet.creases.size
      areas = sheet.faces.map { |f| Poly.area_2d(f.map { |v| sheet.at[v] }) }
      stars = sheet.loops.reject(&:hole).map { |l| [sheet.at[l.vertex], l.steps.map { |k, side| c = sheet.creases[k]; side.positive? ? c.left : c.right }] }
      stars = sheet.creases.map { |c| [[c.px + (c.x * c.length / 2), c.py + (c.y * c.length / 2)], [c.left, c.right]] } if stars.empty?
      x = y = z = V3::O
      stars.each do |(px, py), fs|
        w = Math.exp(-(((px - mid.x)**2) + ((py - mid.y)**2)) / (2 * reach * reach)) / fs.sum { |f| areas[f] }
        fs.each do |f|
          x += poses[f].x * (areas[f] * w)
          y += poses[f].y * (areas[f] * w)
          z += poses[f].z * (areas[f] * w)
        end
      end
      home = middle_turn(x, y, z) or return poses
      put = ->(v) { home.local(v) }
      turned = poses.map { |p| Pose.new(put.(p.x), put.(p.y), put.(p.z), put.(p.o)) }
      flat = sheet.middles.map { |mx, my| V3.new(mx, my, 0) }
      off = turned.each_with_index.sum(V3::O) { |p, i| flat[i] - p.point(flat[i]) } / turned.size
      shift = V3.new(off.x, off.y, 0)
      turned.map { |p| Pose.new(p.x, p.y, p.z, p.o + shift) }
    end

    # The turn closest to an average of turns. It stays steady when one of the three directions averages to nothing.
    def middle_turn(x, y, z)
      cross = ->(m) { [m[1].cross(m[2]), m[2].cross(m[0]), m[0].cross(m[1])] }
      top = [x, y, z].map(&:length).max
      return if top < 1e-12

      m = [x, y, z].map { |v| v / top }
      m = m.zip(cross.(m)).map { |a, b| a + b }
      20.times do
        c = cross.(m)
        det = m[0].dot(c[0])
        return if det < 1e-9

        m = m.zip(c).map { |a, b| (a + (b / det)) * 0.5 }
      end
      Frame.new(V3::O, m[0], m[1])
    end

    # Lets a shape that nearly stands on the ground stand on it: three far apart points then touch it. A shape
    # that could roll on a small foot is only lowered, or it would tip to and fro while it folds.
    def settle_down(pts)
      c = Poly.average(pts)
      lo, hi = Mesh.bounds_of(pts)
      feet = support(pts, c, lo.distance(hi))
      if feet
        nrm = (feet[1] - feet[0]).cross(feet[2] - feet[0])
        nrm = nrm.normalize
        on = pts.select { |p| (p - feet[0]).dot(nrm).abs < 1e-4 * lo.distance(hi) }
        wide = Poly.area_2d(Fabrication.hull_2d(on.map { |p| [p.x, p.y] })).abs / [(hi.x - lo.x) * (hi.y - lo.y), 1e-12].max
        nrm = -nrm if nrm.z.negative?
        tilt = Math.acos(nrm.z.clamp(-1.0, 1.0)) / DEG
        turn = tilt * ((8 - tilt) / 4).clamp(0.0, 1.0) * ((wide - 0.1) / 0.1).clamp(0.0, 1.0)
        if turn > 1e-9
          x = Xform.rotate(c, nrm.cross(V3::Z), turn)
          pts = pts.map { |p| x.point(p) }
        end
      end
      low = pts.map(&:z).min
      pts.map { |p| p - V3.new(0, 0, low) }
    end

    # The three points it would stand on: the lowest triangle right under the middle.
    def support(pts, c, size)
      feet = [90, 210, 330].map { |a| V3.new(c.x + (10 * size * Math.cos(a * DEG)), c.y + (10 * size * Math.sin(a * DEG)), c.z + (100 * size)) }
      200.times do
        nrm = (feet[1] - feet[0]).cross(feet[2] - feet[0])
        return nil if nrm.z.abs < 1e-9 * size * size

        p = pts.min_by { |q| (q - feet[0]).dot(nrm) * (nrm.z <=> 0) }
        if (p - feet[0]).dot(nrm) * (nrm.z <=> 0) > -1e-9 * size * nrm.length
          return feet.all? { |f| f.z < c.z + (2 * size) } ? feet : nil
        end
        side = ->(a, b) { ((b.x - a.x) * (c.y - a.y)) - ((b.y - a.y) * (c.x - a.x)) }
        feet = 3.times.map { |i| feet.each_index.map { |j| j == i ? p : feet[j] } }.max_by { |t| s = [side.(t[0], t[1]), side.(t[1], t[2]), side.(t[2], t[0])]; [s.min, -s.max].max }
      end
      nil
    end

    def strain(sheet, pts)
      stretch = warp = 0.0
      sheet.faces.each do |f|
        f.combination(2) do |a, b|
          was = Math.hypot(sheet.at[a][0] - sheet.at[b][0], sheet.at[a][1] - sheet.at[b][1])
          s = ((pts[a].distance(pts[b]) / was) - 1).abs
          stretch = s if s > stretch
        end
        next if f.size < 4

        loop_ = f.map { |i| pts[i] }
        nrm = Poly.area_vector(loop_).normalize
        lo, hi = loop_.map { |p| p.dot(nrm) }.minmax
        warp = hi - lo if hi - lo > warp
      end
      [stretch, warp]
    end
  end
end
