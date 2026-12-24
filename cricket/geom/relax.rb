# frozen_string_literal: true

require_relative 'mesh'
require_relative 'subdivide'

module Cricket
  # Form finding: nets of lines that settle until every point is in balance, smallest surfaces, and
  # panels made flat.
  #
  # Nets use force densities (force / length of each line). For given force densities the balance is
  # one linear system with exactly one answer, so a round can never blow up. Between rounds the force
  # densities change until every line has the length its force asks for. Lines pull but never push,
  # which makes the shape that comes out unique, and a pure compression shell when turned over.
  module Relax
    MOST_POINTS = 20_000
    WORK = 6_000_000 # points x solver steps: about ten seconds
    STIFF = 100.0 # at load 1 the lines grow by about 1 / STIFF

    module_function

    # Welded, without holes, checked.
    def clean(mesh)
      raise CricketError, 'The mesh has no faces' if mesh.faces.empty?
      raise CricketError, 'The mesh has points that are not real numbers' unless mesh.verts.all?(&:finite?)

      size = size_of(mesh.verts)
      raise CricketError, 'The mesh has no size' if size < 1e-6
      raise CricketError, 'The mesh is too large to work on' if size > 1e12

      m = Subdivide.without_holes(mesh.weld([1e-3, size * 1e-6].min)).compact
      raise CricketError, 'The mesh has no faces' if m.faces.empty?
      if m.verts.size > MOST_POINTS
        raise CricketError, "This mesh has #{m.verts.size} points, and this node takes at most #{MOST_POINTS}. Make it coarser first"
      end

      m
    end

    def size_of(pts)
      a, b = Mesh.bounds_of(pts)
      a.distance(b)
    end

    # Open edges as pairs of points: { point => [neighbours along the border] }
    def border(m)
      n = m.verts.size
      near = {}
      Subdivide.edge_faces(m).each do |k, fs|
        next if fs.size != 1

        a, b = k.divmod(n)
        (near[a] ||= []) << b
        (near[b] ||= []) << a
      end
      near
    end

    # Points of the border where it turns by more than `angle` degrees.
    def corners(m, near, angle = 40)
      limit = Math.cos(angle * Math::PI / 180)
      near.select do |v, l|
        next true if l.size != 2

        a = (m.verts[v] - m.verts[l[0]]).normalize
        b = (m.verts[l[1]] - m.verts[v]).normalize
        a.dot(b) < limit
      end.keys
    end

    # The piece every point belongs to, as a number.
    def pieces(n, ea, eb)
      up = Array.new(n) { |i| i }
      root = lambda do |i|
        i = up[i] = up[up[i]] while up[i] != i
        i
      end
      ea.each_index { |e| a = root.(ea[e]); b = root.(eb[e]); up[a] = b if a != b }
      Array.new(n) { |i| root.(i) }
    end

    # { point of the mesh => where it is held }. The nearest point of the mesh goes to each anchor.
    def snap(verts, anchors)
      held = {}
      anchors.each do |a|
        best = nil
        far = Float::INFINITY
        verts.each_with_index do |p, i|
          x = p.x - a.x
          y = p.y - a.y
          z = p.z - a.z
          d = (x * x) + (y * y) + (z * z)
          next unless d < far

          far = d
          best = i
        end
        held[best] = [far, a] if best && (!held[best] || held[best][0] > far)
      end
      held.transform_values(&:last)
    end

    # Points joined by lines with a force density each. Finds where the free points are in balance.
    class Net
      attr_reader :x, :y, :z, :steps

      # ea, eb: the ends of every line. fixed[i]: point i stays where it is.
      def initialize(x, y, z, ea, eb, fixed)
        @x = x
        @y = y
        @z = z
        @steps = 0
        @free = x.each_index.reject { |i| fixed[i] }
        place = Array.new(x.size)
        @free.each_with_index { |v, i| place[v] = i }
        inner = []
        @rim = [] # [line, free point, held point]
        ea.each_index do |e|
          a = place[ea[e]]
          b = place[eb[e]]
          if a && b then inner << (a < b ? [b, a, e] : [a, b, e])
          elsif a then @rim << [e, a, eb[e]]
          elsif b then @rim << [e, b, ea[e]]
          end
        end
        inner.sort!
        @hi = inner.map { |l| l[0] }
        @lo = inner.map { |l| l[1] }
        @id = inner.map { |l| l[2] }
      end

      def free_count = @free.size

      # Solves sum of q * (other end - p) + f = 0 for every free point, starting from where they are.
      # Conjugate gradients with an incomplete Cholesky factor (Eisenstat's form), x, y and z at once.
      # hold: a light pull towards where the points are now, needed when nothing is fixed.
      def solve(q, fx, fy, fz, gain: 0.03, most: 60, hold: 1e-10)
        n = @free.size
        return 0 if n.zero?

        lo = @lo
        hi = @hi
        id = @id
        free = @free
        count = lo.size
        diag = Array.new(n, 0.0)
        rx = Array.new(n)
        ry = Array.new(n)
        rz = Array.new(n)
        n.times do |i|
          v = free[i]
          rx[i] = fx[v]
          ry[i] = fy[v]
          rz[i] = fz[v]
        end
        px = @x.values_at(*free)
        py = @y.values_at(*free)
        pz = @z.values_at(*free)
        w = Array.new(count)
        e = 0
        while e < count
          a = lo[e]
          b = hi[e]
          k = w[e] = q[id[e]]
          diag[a] += k
          diag[b] += k
          d = (px[b] - px[a]) * k
          rx[a] += d
          rx[b] -= d
          d = (py[b] - py[a]) * k
          ry[a] += d
          ry[b] -= d
          d = (pz[b] - pz[a]) * k
          rz[a] += d
          rz[b] -= d
          e += 1
        end
        @rim.each do |l, i, v|
          k = q[l]
          diag[i] += k
          rx[i] += k * (@x[v] - px[i])
          ry[i] += k * (@y[v] - py[i])
          rz[i] += k * (@z[v] - pz[i])
        end
        top = diag.max
        return 0 unless top.positive?

        extra = top * hold
        n.times { |i| diag[i] += extra }
        piv = diag.dup
        e = 0
        while e < count
          k = w[e]
          piv[hi[e]] -= k * k / piv[lo[e]]
          e += 1
        end
        s = Array.new(n) { |i| 1 / Math.sqrt([piv[i], diag[i] * 1e-6].max) }
        c = Array.new(n) { |i| (diag[i] * s[i] * s[i]) - 2 }
        e = 0
        while e < count
          w[e] *= s[lo[e]] * s[hi[e]]
          e += 1
        end
        n.times do |i|
          k = s[i]
          rx[i] *= k
          ry[i] *= k
          rz[i] *= k
        end
        forward(w, rx, ry, rz)
        ax = Array.new(n, 0.0)
        ay = Array.new(n, 0.0)
        az = Array.new(n, 0.0)
        dx = rx.dup
        dy = ry.dup
        dz = rz.dup
        ox = square(rx)
        oy = square(ry)
        oz = square(rz)
        goal = gain * gain * (ox + oy + oz)
        done = 0
        while done < most && ox + oy + oz > goal
          tx = dx.dup
          ty = dy.dup
          tz = dz.dup
          e = count - 1
          while e >= 0
            a = lo[e]
            b = hi[e]
            k = w[e]
            tx[a] += k * tx[b]
            ty[a] += k * ty[b]
            tz[a] += k * tz[b]
            e -= 1
          end
          ux = Array.new(n)
          uy = Array.new(n)
          uz = Array.new(n)
          i = 0
          while i < n
            k = c[i]
            ux[i] = dx[i] + (k * tx[i])
            uy[i] = dy[i] + (k * ty[i])
            uz[i] = dz[i] + (k * tz[i])
            i += 1
          end
          forward(w, ux, uy, uz)
          mx = my = mz = 0.0
          i = 0
          while i < n
            mx += dx[i] * (ux[i] += tx[i])
            my += dy[i] * (uy[i] += ty[i])
            mz += dz[i] * (uz[i] += tz[i])
            i += 1
          end
          kx = mx.positive? ? ox / mx : 0.0
          ky = my.positive? ? oy / my : 0.0
          kz = mz.positive? ? oz / mz : 0.0
          nx = ny = nz = 0.0
          i = 0
          while i < n
            ax[i] += kx * tx[i]
            ay[i] += ky * ty[i]
            az[i] += kz * tz[i]
            r = rx[i] -= kx * ux[i]
            nx += r * r
            r = ry[i] -= ky * uy[i]
            ny += r * r
            r = rz[i] -= kz * uz[i]
            nz += r * r
            i += 1
          end
          bx = ox.positive? ? nx / ox : 0.0
          by = oy.positive? ? ny / oy : 0.0
          bz = oz.positive? ? nz / oz : 0.0
          i = 0
          while i < n
            dx[i] = rx[i] + (bx * dx[i])
            dy[i] = ry[i] + (by * dy[i])
            dz[i] = rz[i] + (bz * dz[i])
            i += 1
          end
          ox = nx
          oy = ny
          oz = nz
          done += 1
        end
        n.times do |i|
          v = free[i]
          k = s[i]
          @x[v] = px[i] + (ax[i] * k)
          @y[v] = py[i] + (ay[i] * k)
          @z[v] = pz[i] + (az[i] * k)
        end
        @steps += done
        done
      end

      private

      def forward(w, x, y, z)
        lo = @lo
        hi = @hi
        e = 0
        count = lo.size
        while e < count
          a = lo[e]
          b = hi[e]
          k = w[e]
          x[b] += k * x[a]
          y[b] += k * y[a]
          z[b] += k * z[a]
          e += 1
        end
      end

      def square(l)
        s = 0.0
        l.each { |v| s += v * v }
        s
      end
    end

    # Speeds up a loop that slowly settles (Anderson's method): looks at how the last few rounds
    # changed and jumps to where they lead.
    class Jump
      def initialize(keep) = (@keep = keep; clear)

      def clear
        @dx = []
        @df = []
        @products = [] # of every pair in @df, so that each is worked out once
        @x = @f = nil
      end

      # x: the state before the round, f: how much the round wants to change it. Gives the next state.
      def next(x, f)
        if @x
          @dx << x.each_index.map { |i| x[i] - @x[i] }
          @df << f.each_index.map { |i| f[i] - @f[i] }
          if @dx.size > @keep
            @dx.shift
            @df.shift
            @products.shift
            @products.each(&:shift)
          end
          row = @df.map { |d| dot(d, @df.last) }
          @products.each_with_index { |l, i| l << row[i] }
          @products << row
        end
        @x = x
        @f = f
        m = @df.size
        return x.each_index.map { |i| x[i] + f[i] } if m.zero?

        a = @products.map(&:dup)
        b = Array.new(m) { |i| dot(@df[i], f) }
        grow = a.each_index.map { |i| a[i][i] }.max * 1e-8
        m.times { |i| a[i][i] += grow + 1e-300 }
        g = Relax.gauss(a, b)
        out = x.each_index.map { |i| x[i] + f[i] }
        g.each_with_index do |k, j|
          dx = @dx[j]
          df = @df[j]
          i = 0
          n = out.size
          while i < n
            out[i] -= k * (dx[i] + df[i])
            i += 1
          end
        end
        out
      end

      def dot(a, b)
        s = 0.0
        i = 0
        n = a.size
        while i < n
          s += a[i] * b[i]
          i += 1
        end
        s
      end
    end

    # Small dense system with a positive matrix.
    def gauss(a, b)
      n = b.size
      a = a.map(&:dup)
      b = b.dup
      n.times do |i|
        p = a[i][i]
        return Array.new(n, 0.0) if p.abs < 1e-300

        ((i + 1)...n).each do |j|
          k = a[j][i] / p
          (i...n).each { |c| a[j][c] -= k * a[i][c] }
          b[j] -= k * b[i]
        end
      end
      (n - 1).downto(0) do |i|
        ((i + 1)...n).each { |c| b[i] -= a[i][c] * b[c] }
        b[i] /= a[i][i]
      end
      b.all?(&:finite?) ? b : Array.new(n, 0.0)
    end

    # ---- hang, stretch, inflate --------------------------------------------------------------------

    # held: { point => V3 }. load: weight, positive pushes up. free: closed pieces may float when held by
    # nothing (only useful with pressure). Gives { verts:, forces:, edges:, moves:, rounds:, loose: }.
    def form(m, held, stretch:, load: 0.0, pressure: 0.0, rounds: 100, edge: 1.0, free: false)
      n = m.verts.size
      edges = Subdivide.edge_faces(m)
      ea = []
      eb = []
      edges.each_key { |k| a, b = k.divmod(n); ea << a; eb << b }
      count = ea.size
      size = size_of(m.verts)
      mid = m.center
      x = m.verts.map { |p| (p.x - mid.x) / size }
      y = m.verts.map { |p| (p.y - mid.y) / size }
      z = m.verts.map { |p| (p.z - mid.z) / size }
      areas = m.faces.each_index.map { |f| m.face_area(f) / (size * size) }
      long = Array.new(count) { |e| m.verts[ea[e]].distance(m.verts[eb[e]]) / size }
      usual = long.sum / count
      long.map! { |l| [l, usual * 1e-3].max }

      piece = pieces(n, ea, eb)
      anchored = {}
      held.each_key { |v| anchored[piece[v]] = true }
      open = {}
      edges.each_with_index { |(_, fs), e| open[piece[ea[e]]] = true if fs.size != 2 }
      floats = free ? piece.uniq.reject { |p| anchored[p] || open[p] }.to_h { |p| [p, true] } : {}
      loose = piece.uniq.count { |p| !anchored[p] && !floats[p] }
      fixed = Array.new(n) { |v| held.key?(v) || (!anchored[piece[v]] && !floats[piece[v]]) }
      held.each { |v, p| x[v] = (p.x - mid.x) / size; y[v] = (p.y - mid.y) / size; z[v] = (p.z - mid.z) / size }

      # Weight of the points and stiffness of the lines, both from the area around them, so that a finer
      # mesh of the same shape settles the same way.
      weight = Array.new(n, 0.0)
      m.faces.each_with_index { |f, i| f.each { |v| weight[v] += areas[i] / f.size } }
      least = weight.sum / n * 1e-3
      stiff = Array.new(count)
      edges.each_with_index do |(_, fs), e|
        wide = fs.sum { |f| 2 * areas[f] / m.faces[f].size } / long[e]
        stiff[e] = STIFF * wide.clamp(long[e] * 0.05, long[e] * 20) * (fs.size == 1 ? edge : 1.0)
      end
      rest = long.map { |l| l * stretch }
      gx = Array.new(n, 0.0)
      gy = Array.new(n, 0.0)
      gz = Array.new(n) { |v| floats[piece[v]] ? 0.0 : [weight[v], least].max * load }
      fx = gx.dup
      fy = gy.dup
      fz = gz.dup
      push(m.faces, x, y, z, pressure, fx, fy, fz) if pressure != 0

      # Start with lines so weak that they come out too long: too short takes far more rounds to undo.
      strength = [(load.abs + pressure.abs) / STIFF * 0.2, stretch < 0.95 ? 1.0 : 0.0].max.clamp(1e-12, 1e3)
      q = Array.new(count) { |e| stiff[e] / rest[e] * strength }
      low = q.max * 1e-9
      high = q.max * 1e12
      net = Net.new(x, y, z, ea, eb, fixed)
      jump = Jump.new(8)
      still = (n * 6e-8).clamp(2e-6, 1e-4) # share of the size that no longer counts as moving; small nets cost nothing
      air = pressure != 0
      hold = floats.empty? ? 1e-11 : 1e-7
      moves = Float::INFINITY
      best = Float::INFINITY
      round = 0
      quiet = 0
      while round < rounds && net.free_count.positive?
        px = x.dup
        py = y.dup
        pz = z.dup
        net.solve(q, fx, fy, fz, gain: 0.1, most: round < 3 ? 60 : 10, hold: hold)
        round += 1
        moves = farthest(x, y, z, px, py, pz)
        quiet = moves < still ? quiet + 1 : 0
        break if quiet > 1 || net.steps * net.free_count > WORK

        # Force densities are positive, so they are changed by factors: work on their logarithms.
        state = Array.new(count)
        change = Array.new(count)
        e = 0
        while e < count
          a = ea[e]
          b = eb[e]
          dx = x[a] - x[b]
          dy = y[a] - y[b]
          dz = z[a] - z[b]
          l = Math.sqrt((dx * dx) + (dy * dy) + (dz * dz))
          k = q[e]
          t = k * l / stiff[e]
          grown = longer(t, air)
          state[e] = Math.log(k)
          change[e] = Math.log((l / (rest[e] * grown)).clamp(0.02, 50.0))
          e += 1
        end
        if moves > best * 4 then jump.clear
        elsif moves < best then best = moves
        end
        fresh = round < 4 || air ? state.each_index.map { |i| state[i] + change[i] } : jump.next(state, change)
        e = 0
        while e < count
          s = state[e]
          v = fresh[e]
          v = s - 2.5 if v < s - 2.5
          v = s + 2.5 if v > s + 2.5 && round > 3
          v = Math.exp(v)
          q[e] = v < low ? low : v > high ? high : v
          e += 1
        end
        next unless air

        # The push of the air follows the shape, but more slowly than the lines: from half on, a balloon
        # swings between bursting and shrinking away.
        nx = gx.dup
        ny = gy.dup
        nz = gz.dup
        push(m.faces, x, y, z, pressure, nx, ny, nz)
        n.times do |i|
          fx[i] += (nx[i] - fx[i]) * 0.25
          fy[i] += (ny[i] - fy[i]) * 0.25
          fz[i] += (nz[i] - fz[i]) * 0.25
        end
      end
      moves = 0.0 if round.zero? || net.free_count.zero?
      forces = Array.new(count) do |e|
        a = ea[e]
        b = eb[e]
        q[e] * Math.sqrt(((x[a] - x[b])**2) + ((y[a] - y[b])**2) + ((z[a] - z[b])**2))
      end
      most = forces.max
      verts = Array.new(n) { |i| V3.new((x[i] * size) + mid.x, (y[i] * size) + mid.y, (z[i] * size) + mid.z) }
      { verts: verts, edges: ea.zip(eb), forces: forces.map { |f| most.positive? ? f / most : 0.0 }, moves: moves * size,
        rounds: round, steps: net.steps, loose: loose }
    end

    # How long a line gets for the force in it, compared with its length at rest. It gets stiffer when
    # stretched far, so that nothing bursts.
    def longer(t, air)
      return 1 + t if t <= 1

      air ? 2 + Math.log(t) : (3 * Math.cbrt(t)) - 1
    end

    def farthest(x, y, z, px, py, pz)
      most = 0.0
      i = 0
      n = x.size
      while i < n
        a = x[i] - px[i]
        b = y[i] - py[i]
        c = z[i] - pz[i]
        d = (a * a) + (b * b) + (c * c)
        most = d if d > most
        i += 1
      end
      Math.sqrt(most)
    end

    # Adds the push of air on every face to the points around it.
    def push(faces, x, y, z, pressure, fx, fy, fz)
      faces.each do |f|
        o = f[0]
        ox = x[o]
        oy = y[o]
        oz = z[o]
        ax = ay = az = ux = uy = uz = 0.0
        f.each do |v|
          vx = x[v] - ox
          vy = y[v] - oy
          vz = z[v] - oz
          ax += (uy * vz) - (uz * vy)
          ay += (uz * vx) - (ux * vz)
          az += (ux * vy) - (uy * vx)
          ux = vx
          uy = vy
          uz = vz
        end
        k = pressure * 0.5 / f.size
        ax *= k
        ay *= k
        az *= k
        f.each do |v|
          fx[v] += ax
          fy[v] += ay
          fz[v] += az
        end
      end
    end

    # ---- smallest surface --------------------------------------------------------------------------

    # Every round solves for the flattest shape measured on the last one (Pinkall and Polthier), which
    # always makes the area smaller. fixed: { point => true }.
    def soap(m, fixed, rounds)
      n = m.verts.size
      size = size_of(m.verts)
      mid = m.center
      x = m.verts.map { |p| (p.x - mid.x) / size }
      y = m.verts.map { |p| (p.y - mid.y) / size }
      z = m.verts.map { |p| (p.z - mid.z) / size }
      # A face with four corners counts as the average of its two ways to be cut in triangles.
      tris = []
      m.faces.each do |f|
        if f.size == 4
          a, b, c, d = f
          tris << [a, b, c, 0.25] << [a, c, d, 0.25] << [a, b, d, 0.25] << [b, c, d, 0.25]
        else
          m.face_triangles(f).each { |a, b, c| tris << [a, b, c, 0.5] }
        end
      end
      ids = {}
      number = ->(a, b) { ids[a < b ? (a * n) + b : (b * n) + a] ||= ids.size }
      tris.map! { |a, b, c, w| [a, b, c, w, number.(b, c), number.(c, a), number.(a, b)] }
      ea = []
      eb = []
      ids.each_key { |k| a, b = k.divmod(n); ea << a; eb << b }
      count = ea.size
      piece = pieces(n, ea, eb)
      tied = {}
      fixed.each_key { |v| tied[piece[v]] = true }
      stay = Array.new(n) { |v| fixed.key?(v) || !tied[piece[v]] }
      net = Net.new(x, y, z, ea, eb, stay)
      moves = 0.0
      round = 0
      while round < rounds && net.free_count.positive?
        cot = Array.new(count, 0.0)
        tris.each do |a, b, c, w, ia, ib, ic|
          ux = x[b] - x[a]
          uy = y[b] - y[a]
          uz = z[b] - z[a]
          vx = x[c] - x[a]
          vy = y[c] - y[a]
          vz = z[c] - z[a]
          kx = (uy * vz) - (uz * vy)
          ky = (uz * vx) - (ux * vz)
          kz = (ux * vy) - (uy * vx)
          uu = (ux * ux) + (uy * uy) + (uz * uz)
          vv = (vx * vx) + (vy * vy) + (vz * vz)
          uv = (ux * vx) + (uy * vy) + (uz * vz)
          area = Math.sqrt((kx * kx) + (ky * ky) + (kz * kz))
          thin = 1e-3 * (uu + vv)
          area = thin if area < thin
          next if area < 1e-30

          w /= area
          cot[ia] += uv * w
          cot[ib] += (uu - uv) * w
          cot[ic] += (vv - uv) * w
        end
        # Negative weights go to the other side of the equation, which keeps the system solvable.
        q = cot.map { |c| c > 1e-4 ? c : 1e-4 }
        fx = Array.new(n, 0.0)
        fy = Array.new(n, 0.0)
        fz = Array.new(n, 0.0)
        count.times do |e|
          k = q[e] - cot[e]
          next if k.zero?

          a = ea[e]
          b = eb[e]
          d = (x[a] - x[b]) * k
          fx[a] += d
          fx[b] -= d
          d = (y[a] - y[b]) * k
          fy[a] += d
          fy[b] -= d
          d = (z[a] - z[b]) * k
          fz[a] += d
          fz[b] -= d
        end
        px = x.dup
        py = y.dup
        pz = z.dup
        net.solve(q, fx, fy, fz, gain: 0.02, most: 80)
        round += 1
        moves = farthest(x, y, z, px, py, pz)
        break if moves < 3e-6 || (net.steps + (10 * round)) * net.free_count > WORK / 3
      end
      { verts: Array.new(n) { |i| V3.new((x[i] * size) + mid.x, (y[i] * size) + mid.y, (z[i] * size) + mid.z) },
        moves: moves * size, rounds: round, loose: piece.uniq.count { |p| !tied[p] } }
    end

    # ---- flat panels -------------------------------------------------------------------------------

    # Faces with a corner sharper than `angle` degrees, or folded almost straight.
    def thin(m, angle = 12)
      limit = Math.cos(angle * Math::PI / 180)
      m.faces.count do |f|
        pts = m.points_of(f)
        pts.each_index.any? do |i|
          a = (pts[i - 1] - pts[i]).normalize
          b = (pts[(i + 1) % pts.size] - pts[i]).normalize
          a.dot(b) > limit || (pts.size == 4 && a.dot(b) < -limit)
        end
      end
    end

    # How far the corners of every face lie from its middle plane.
    def warps(m)
      m.faces.map do |f|
        next 0.0 if f.size < 4

        pts = m.points_of(f)
        nrm = Poly.area_vector(pts).normalize
        o = Poly.average(pts).dot(nrm)
        pts.map { |p| (p.dot(nrm) - o).abs }.max
      end
    end

    # Moves the points as little as possible until no face is warped by more than `tolerance`. Newton's
    # method on the warps. Neighbours are made to move alike, so the net stays even: `loose` says how
    # freely a point may move on its own.
    def flatten(m, stay, tolerance, rounds, loose: 0.05)
      n = m.verts.size
      x = m.verts.map(&:x)
      y = m.verts.map(&:y)
      z = m.verts.map(&:z)
      loops = m.faces.select { |f| f.size > 3 }
      edges = m.edges
      step = edges.sum { |a, b| m.verts[a].distance(m.verts[b]) } / edges.size * 0.5
      evener = Evener.new(n, edges, stay, loose)
      best = nil
      least = Float::INFINITY
      work = 0
      (rounds + 1).times do |round|
        rows, worst = bends(loops, x, y, z, tolerance * 0.5)
        if worst < least
          least = worst
          best = [x, y, z]
        end
        break if worst <= tolerance * 0.8 || round == rounds || rows.empty? || work > WORK / 2

        dx, dy, dz, steps = straighten(rows, n, evener)
        work += steps * n
        far = Math.sqrt(Array.new(n) { |i| (dx[i]**2) + (dy[i]**2) + (dz[i]**2) }.max)
        break if far < 1e-12 || !far.finite?

        k = far > step ? step / far : 1.0
        x = Array.new(n) { |i| x[i] + (dx[i] * k) }
        y = Array.new(n) { |i| y[i] + (dy[i] * k) }
        z = Array.new(n) { |i| z[i] + (dz[i] * k) }
      end
      x, y, z = best
      Array.new(n) { |i| V3.new(x[i], y[i], z[i]) }
    end

    # One row per way a face can be bent: [corners, share of each corner, normal, size of the bend].
    # A bend smaller than `allowed` counts as none, and a larger one only for the rest.
    def bends(loops, x, y, z, allowed)
      worst = 0.0
      rows = []
      loops.each do |f|
        pts = f.map { |v| V3.new(x[v], y[v], z[v]) }
        o = Poly.average(pts)
        nrm = Poly.area_vector(pts)
        next if nrm.length2 < 1e-18

        nrm = nrm.normalize
        d = pts.map { |p| (p - o).dot(nrm) }
        off = d.map(&:abs).max
        worst = off if off > worst
        part = off > allowed ? 1 - (allowed / off) : 0.0
        u = nrm.perpendicular
        v = nrm.cross(u)
        base = []
        [Array.new(f.size, 1.0), pts.map { |p| (p - o).dot(u) }, pts.map { |p| (p - o).dot(v) }].each { |c| add_axis(base, c) }
        flat = base.size
        f.each_index do |k|
          break if base.size >= f.size

          add_axis(base, Array.new(f.size) { |i| i == k ? 1.0 : 0.0 }, 0.2)
        end
        base[flat..].each { |s| rows << [f, s, nrm.x, nrm.y, nrm.z, s.each_index.sum { |i| s[i] * d[i] } * part] }
      end
      [rows, worst]
    end

    # Adds the part of c that is square to every axis so far.
    def add_axis(base, c, least = 1e-6)
      before = Math.sqrt(c.sum { |v| v * v })
      return if before < 1e-12

      2.times { base.each { |b| k = b.each_index.sum { |i| b[i] * c[i] }; c = c.each_index.map { |i| c[i] - (b[i] * k) } } }
      l = Math.sqrt(c.sum { |v| v * v })
      base << c.map { |v| v / l } if l > least * before
    end

    # The smallest even move that takes every bend away, by conjugate gradients.
    def straighten(rows, n, evener)
      count = rows.size
      row = []
      at = []
      cx = []
      cy = []
      cz = []
      rows.each_with_index do |(f, w, nx, ny, nz), r|
        f.each_with_index do |v, i|
          next if evener.stay[v]

          row << r
          at << v
          cx << (w[i] * nx)
          cy << (w[i] * ny)
          cz << (w[i] * nz)
        end
      end
      ends = at.size
      lift = lambda do |s|
        a = Array.new(n, 0.0)
        b = Array.new(n, 0.0)
        c = Array.new(n, 0.0)
        i = 0
        while i < ends
          k = s[row[i]]
          v = at[i]
          a[v] += k * cx[i]
          b[v] += k * cy[i]
          c[v] += k * cz[i]
          i += 1
        end
        evener.run(a, b, c)
        [a, b, c]
      end
      r = rows.map { |l| -l[5] }
      s = Array.new(count, 0.0)
      p = r.dup
      old = r.sum { |v| v * v }
      goal = old * 1e-5
      steps = 0
      while steps < 60 && old > goal
        a, b, c = lift.(p)
        ap = p.map { |v| v * 1e-6 }
        i = 0
        while i < ends
          v = at[i]
          ap[row[i]] += (a[v] * cx[i]) + (b[v] * cy[i]) + (c[v] * cz[i])
          i += 1
        end
        m = 0.0
        count.times { |j| m += p[j] * ap[j] }
        break unless m.positive?

        k = old / m
        now = 0.0
        count.times do |j|
          s[j] += k * p[j]
          v = r[j] -= k * ap[j]
          now += v * v
        end
        k = now / old
        count.times { |j| p[j] = r[j] + (k * p[j]) }
        old = now
        steps += 1
      end
      [*lift.(s), steps]
    end

    # Spreads a push on some points over their neighbours: one sweep there and back over an incomplete
    # factor of (loose + differences between neighbours). Points that stay get nothing.
    class Evener
      attr_reader :stay

      def initialize(n, edges, stay, loose)
        @stay = stay
        diag = Array.new(n, 0.0)
        edges.each { |a, b| diag[a] += 1; diag[b] += 1 }
        diag.map! { |d| [d, 1].max * (1 + loose) }
        inner = edges.reject { |a, b| stay[a] || stay[b] }.map(&:minmax).sort_by { |a, b| [b, a] }
        @lo = inner.map(&:first)
        @hi = inner.map(&:last)
        piv = diag.dup
        inner.each { |a, b| piv[b] -= 1 / piv[a] }
        @s = piv.map { |v| 1 / Math.sqrt([v, 0.05].max) }
        @w = inner.map { |a, b| @s[a] * @s[b] }
      end

      def run(x, y, z)
        s = @s
        n = x.size
        lo = @lo
        hi = @hi
        w = @w
        i = 0
        while i < n
          k = s[i]
          x[i] *= k
          y[i] *= k
          z[i] *= k
          i += 1
        end
        count = lo.size
        e = 0
        while e < count
          a = lo[e]
          b = hi[e]
          k = w[e]
          x[b] += k * x[a]
          y[b] += k * y[a]
          z[b] += k * z[a]
          e += 1
        end
        e = count - 1
        while e >= 0
          a = lo[e]
          b = hi[e]
          k = w[e]
          x[a] += k * x[b]
          y[a] += k * y[b]
          z[a] += k * z[b]
          e -= 1
        end
        i = 0
        while i < n
          k = s[i]
          x[i] *= k
          y[i] *= k
          z[i] *= k
          i += 1
        end
      end
    end

    # ---- frames ------------------------------------------------------------------------------------

    # Turns every face into a ring of faces. widths: one per face, a share (0..1) of the way to the
    # middle, or mm. Gives [mesh, openings as lists of points].
    def frame(m, widths, share)
      verts = m.verts.dup
      faces = []
      openings = []
      m.faces.each_with_index do |f, fi|
        pts = m.points_of(f)
        mid = Poly.centroid(pts)
        inner = share ? pts.map { |p| p.lerp(mid, widths[fi]) } : inset(pts, mid, widths[fi])
        first = verts.size
        verts.concat(inner)
        c = f.size
        c.times { |i| j = (i + 1) % c; faces << [f[i], f[j], first + j, first + i] }
        openings << inner
      end
      [Mesh.new(verts, faces, soften: m.soften, color: m.color), openings]
    end

    # Every side moves inwards by the same distance. Where that does not fit, a small opening is left.
    def inset(pts, mid, width)
      nrm = Poly.area_vector(pts).normalize
      n = pts.size
      room = Float::INFINITY
      sides = Array.new(n) do |i|
        a = pts[i]
        d = (pts[(i + 1) % n] - a).normalize
        inwards = nrm.cross(d)
        room = [room, (mid - a).dot(inwards)].min
        [d, inwards]
      end
      return pts.map { |p| p.lerp(mid, 0.95) } if room < 1e-9

      w = [width, room * 0.95].min
      Array.new(n) do |i|
        d0, n0 = sides[i - 1]
        _, n1 = sides[i]
        k = 1 + n0.dot(n1)
        next pts[i].lerp(mid, w / room) if k < 0.1 || d0.zero?

        pts[i] + ((n0 + n1) * (w / k))
      end
    end
  end
end
