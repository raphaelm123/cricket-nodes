# frozen_string_literal: true

module Cricket
  # Solids with regular faces, and ways to turn one solid into another (after John Conway).
  module Polyhedra
    # Three mirrors through the middle meet at angles of 180/p, 60 and 90 degrees. Reflecting one point in them again and
    # again gives all corners of the solid. The three numbers say how far the point lies from each mirror.
    KINDS = {
      'tetrahedron' => [3, [1, 0, 0]], 'cube' => [4, [1, 0, 0]], 'octahedron' => [4, [0, 0, 1]],
      'dodecahedron' => [5, [1, 0, 0]], 'icosahedron' => [5, [0, 0, 1]],
      'truncated tetrahedron' => [3, [1, 1, 0]], 'cuboctahedron' => [4, [0, 1, 0]], 'truncated cube' => [4, [1, 1, 0]],
      'truncated octahedron' => [4, [0, 1, 1]], 'rhombicuboctahedron' => [4, [1, 0, 1]], 'truncated cuboctahedron' => [4, [1, 1, 1]],
      'snub cube' => [4, :snub], 'icosidodecahedron' => [5, [0, 1, 0]], 'truncated dodecahedron' => [5, [1, 1, 0]],
      'truncated icosahedron' => [5, [0, 1, 1]], 'rhombicosidodecahedron' => [5, [1, 0, 1]],
      'truncated icosidodecahedron' => [5, [1, 1, 1]], 'snub dodecahedron' => [5, :snub]
    }.freeze
    NAMES = [*KINDS.keys, 'prism', 'antiprism'].freeze
    PARTNERS = {
      'tetrahedron' => 'tetrahedron', 'cube' => 'octahedron', 'octahedron' => 'cube', 'dodecahedron' => 'icosahedron', 'icosahedron' => 'dodecahedron',
      'truncated tetrahedron' => 'triakis tetrahedron', 'cuboctahedron' => 'rhombic dodecahedron', 'truncated cube' => 'triakis octahedron',
      'truncated octahedron' => 'tetrakis hexahedron', 'rhombicuboctahedron' => 'deltoidal icositetrahedron',
      'truncated cuboctahedron' => 'disdyakis dodecahedron', 'snub cube' => 'pentagonal icositetrahedron',
      'icosidodecahedron' => 'rhombic triacontahedron', 'truncated dodecahedron' => 'triakis icosahedron',
      'truncated icosahedron' => 'pentakis dodecahedron', 'rhombicosidodecahedron' => 'deltoidal hexecontahedron',
      'truncated icosidodecahedron' => 'disdyakis triacontahedron', 'snub dodecahedron' => 'pentagonal hexecontahedron',
      'prism' => 'bipyramid', 'antiprism' => 'trapezohedron'
    }.freeze
    WORK = 1000.0 # size while working, so that fixed tolerances suit it

    module_function

    # A solid round the origin, standing on a face, with its furthest corner at distance 1000.
    def solid(name, sides, dual)
      @made ||= {}
      @made.shift if @made.size > 80
      @made[[name, name.end_with?('prism') ? sides : 0, dual]] ||= begin
        m = case name
            when 'prism', 'antiprism' then drum(sides, name == 'antiprism')
            else
              p, rings = KINDS.fetch(name)
              Solids.hull(resize(corners(p, rings)))
            end
        m = Conway.new(m).polar(V3::O) if dual
        m = settle(m) unless name.end_with?('prism')
        m.rebuild(resize(m.verts), m.faces)
      end
    end

    def resize(pts)
      k = WORK / pts.map(&:length).max
      pts.map { |p| p * k }
    end

    def corners(p, rings)
      c = Math.cos(Math::PI / p)
      s = Math.sin(Math::PI / p)
      mirrors = [V3::X, V3.new(-c, s, 0), V3.new(0, -0.5 / s, Math.sqrt(1 - (0.25 / (s * s))))]
      far = rings == :snub ? even_distances(c, s) : rings
      det = mirrors[0].dot(mirrors[1].cross(mirrors[2]))
      start = (0..2).sum(V3::O) { |i| mirrors[(i + 1) % 3].cross(mirrors[(i + 2) % 3]) * (far[i] / det) }
      flip = ->(q, i) { q - (mirrors[i] * (2 * q.dot(mirrors[i]))) }
      # A snub solid uses only turns: two reflections at a time.
      steps = rings == :snub ? [0, 1, 2].permutation(2).map { |i, j| ->(q) { flip.(flip.(q, i), j) } } : (0..2).map { |i| ->(q) { flip.(q, i) } }
      seen = { key(start) => start }
      todo = [start]
      while (q = todo.shift)
        steps.each do |step|
          r = step.(q)
          next if seen.key?(key(r))

          seen[key(r)] = r
          todo << r
        end
      end
      seen.values
    end

    def key(q) = [(q.x * 1e6).round, (q.y * 1e6).round, (q.z * 1e6).round]

    # Distances to the mirrors that give all edges of a snub solid the length 2.
    def even_distances(c, s)
      first = ->(t) { Math.sqrt(1 - ((s * Math.cos(t))**2)) - (c * Math.cos(t)) }
      other = ->(t) { Math.sqrt(1 - (0.75 * (Math.sin(t)**2))) - (0.5 * Math.sin(t)) }
      lo = 0.0
      hi = Math::PI / 2
      60.times do
        t = (lo + hi) / 2
        first.(t) < other.(t) ? lo = t : hi = t
      end
      [Math.cos(lo), first.(lo), Math.sin(lo)]
    end

    def drum(n, twisted)
      r = 0.5 / Math.sin(Math::PI / n)
      turn = twisted ? Math::PI / n : 0.0
      h = twisted ? Math.sqrt(1 - ((2 * r * Math.sin(turn / 2))**2)) : 1.0
      ring = ->(z, a0) { Array.new(n) { |i| a = a0 + (2 * Math::PI * i / n); V3.new(r * Math.cos(a), r * Math.sin(a), z) } }
      a0 = -(Math::PI / 2) - (Math::PI / n) # one side to the front
      sides = Array.new(n) do |i|
        j = (i + 1) % n
        twisted ? [[i, j, n + i], [j, n + j, n + i]] : [[i, j, n + j, n + i]]
      end
      Mesh.new(resize(ring.(-h / 2, a0) + ring.(h / 2, a0 + turn)), [(0...n).to_a.reverse, (n...2 * n).to_a, *sides.flatten(1)])
    end

    # Turns the largest face down, with one edge along x.
    def settle(m)
      f = m.faces.each_index.max_by { |i| [m.face_area(i).round(3), -i] }
      down = m.face_normal(f)
      a, b = m.points_of(m.faces[f].first(2))
      lying = Frame.new(V3::O, a - b, -down.cross(a - b))
      m.rebuild(m.verts.map { |p| lying.local(p) }, m.faces)
    end

    # ---- one solid into another ----------------------------------------------------------

    # Works on a closed mesh. Corners, edges and faces are looked up by who is next to whom.
    class Conway
      MOST = 60_000
      OPERATIONS = %w[dual ambo truncate kis expand snub].freeze
      attr_reader :mesh, :limited

      def initialize(mesh)
        m = Subdivide.without_holes(mesh.weld(1e-3))
        raise CricketError, 'This needs a closed solid. Cap or thicken it first' unless m.closed?

        m = split_dents(without_middles(m.outward))
        @mesh = m
        @verts = m.verts
        @faces = m.faces
        @n = @verts.size
        @edges = m.half_edges or raise CricketError, 'This needs a simple closed solid'
        @prev = {}
        @faces.each_with_index { |f, i| f.each_with_index { |v, k| @prev[(i * @n) + v] = f[k - 1] } }
      end

      def run(operation, amount)
        grown = operation == 'kis' ? @edges.size : @edges.size * (operation == 'dual' ? 1 : 2)
        raise CricketError, "This would make about #{grown} faces. Use fewer rounds" if grown > MOST

        case operation
        when 'dual' then dual
        when 'ambo' then ambo
        when 'truncate' then truncate(amount)
        when 'kis' then kis(amount)
        when 'expand' then expand(amount)
        when 'snub' then snub(amount)
        else raise CricketError, "There is no operation #{operation}. Use one of: #{OPERATIONS.join(', ')}"
        end
      end

      # A corner for every face, a face for every corner.
      def dual
        m = @mesh.rebuild(centres, rings.map(&:last))
        flat?(m) || !convex? ? m : polar(@mesh.centroid)
      end

      # The dual whose faces are flat: every corner lies square to its face, further out for a face that is closer in.
      def polar(centre)
        r2 = @edges.each_key.sum(0.0) { |k| a, b = k.divmod(@n); foot(@verts[a] - centre, @verts[b] - centre).length2 } / @edges.size
        pts = @faces.each_index.map do |f|
          v = normals[f]
          centre + (v * (r2 / v.dot(centres[f] - centre)))
        end
        @mesh.rebuild(pts, rings.map(&:last))
      end

      # Cuts every corner off as far as the middles of the edges.
      def ambo
        middles = mesh_of(->(a, b) { @verts[a].lerp(@verts[b], 0.5) })
        return middles if flat?(middles) || !convex?

        # Where a ball touches all edges, the touching points give flat faces.
        c = @mesh.centroid
        touching = mesh_of(->(a, b) { c + foot(@verts[a] - c, @verts[b] - c) })
        flat?(touching) ? touching : middles
      end

      def truncate(amount)
        return ambo if amount && amount >= 0.499

        share = amount || (@faces.sum { |f| f.size / (2 * (1 + Math.cos(Math::PI / f.size))) } / @edges.size)
        raise CricketError, 'For truncate, Amount must be more than 0 and at most 0.5' unless share.positive?

        share = [share, 0.01].max # SketchUp loses faces that are much smaller

        points = {}
        rings.each do |v, fs|
          ways = fs.map { |f| @prev[(f * @n) + v] }
          cuts(v, ways, share).each_with_index { |p, i| points[(v * @n) + ways[i]] = p }
        end
        build(points,
              @faces.map { |f| f.each_with_index.flat_map { |v, i| [(v * @n) + f[i - 1], (v * @n) + f[(i + 1) % f.size]] } } +
              rings.map { |v, fs| fs.map { |f| (v * @n) + @prev[(f * @n) + v] } })
      end

      # A pyramid on every face.
      def kis(amount)
        round = amount ? nil : ball
        @limited = false
        tips = @faces.each_index.map do |f|
          h = if amount then amount * side(f)
              elsif round then reach(round, f)
              else 0.3 * side(f)
              end
          l = allowed(f, h)
          @limited ||= l.abs < h.abs - 1e-9
          centres[f] + (normals[f] * l)
        end
        faces = @faces.each_with_index.flat_map { |f, i| f.each_with_index.map { |v, k| [f[k - 1], v, @n + i] } }
        @mesh.rebuild(@verts + tips, faces)
      end

      # Every face shrinks; new faces fill the gaps along the edges and at the corners.
      def expand(amount)
        if amount.nil?
          l = gap = 0.0
          @edges.each { |k, f| a, b = k.divmod(@n); l += @verts[a].distance(@verts[b]); gap += centres[f].distance(centres[@edges[(b * @n) + a]]) }
          amount = l / (l + gap)
        end
        pull_apart(1 - share!(amount, 'expand'), 0.0) { |fa, fb, ga, gb| [[fb, fa, ga, gb]] }
      end

      # Like expand, with every face turned a little, so that the gaps become triangles.
      def snub(amount)
        sums = twist_sums
        angle = lambda do |k|
          lo = 0.0
          hi = Math::PI / 2
          50.times { t = (lo + hi) / 2; quadratic(sums[0], k, t) < quadratic(sums[1], k, t) ? lo = t : hi = t }
          lo
        end
        if amount then k = 1 - share!(amount, 'snub')
        else
          lo = 0.05
          hi = 0.95
          50.times { k = (lo + hi) / 2; k * k * sums[2] < quadratic(sums[0], k, angle.(k)) ? lo = k : hi = k }
          k = lo
        end
        pull_apart(k, angle.(k)) { |fa, fb, ga, gb| [[fb, fa, gb], [fa, ga, gb]] }
      end

      # Corners moved until every edge touches one ball and all faces are flat (George Hart's canonical form).
      def round
        raise CricketError, 'Only a shape without holes can be made round' unless @n - (@edges.size / 2) + @faces.size == 2
        raise CricketError, "This has #{@faces.size} faces, too many to make round. Use fewer rounds, or turn Round off" if @edges.size > 6000

        pts = Rounding.new(@verts, @faces, @edges.keys.filter_map { |k| k.divmod(@n) if k / @n < k % @n }, @mesh.centroid).run
        m = @mesh.rebuild(pts, @faces)
        good = m.verts.all?(&:finite?) && m.volume.positive? && Conway.new(m).convex?
        raise CricketError, 'This solid cannot be made round. Turn Round off' unless good

        m
      end

      # Is there a fold outwards at every edge? Flat edges do not count as one.
      def convex?
        return @convex unless @convex.nil?

        eps = @mesh.bounds.reduce { |a, b| a.distance(b) } * 1e-7
        middle = Poly.average(@verts)
        @convex = @n - (@edges.size / 2) + @faces.size == 2 && @edges.all? do |k, f|
          a, b = k.divmod(@n)
          g = @edges[(b * @n) + a]
          (centres[g] - @verts[a]).dot(normals[f]) < -eps && normals[f].dot(@verts[a] - middle) > eps
        end
      end

      private

      # Corners with only two edges are not corners.
      def without_middles(m)
        uses = Array.new(m.verts.size, 0)
        m.faces.each { |f| f.each { |v| uses[v] += 1 } }
        return m unless uses.include?(2)

        m.rebuild(m.verts, m.faces.map { |f| f.reject { |v| uses[v] == 2 } }.select { |f| f.size > 2 }).compact
      end

      def split_dents(m)
        dented = m.faces.each_index.select do |i|
          next false if m.faces[i].size < 4

          p = m.points_of(m.faces[i])
          n = Poly.area_vector(p)
          p.each_index.any? { |k| (p[k] - p[k - 1]).cross(p[(k + 1) % p.size] - p[k]).dot(n).negative? }
        end
        dented.empty? ? m : m.rebuild(m.verts, m.faces.each_with_index.flat_map { |f, i| dented.include?(i) ? m.face_triangles(f) : [f] })
      end

      def centres = @centres ||= @faces.map { |f| Poly.average(@mesh.points_of(f)) }
      def normals = @normals ||= @faces.each_index.map { |i| @mesh.face_normal(i) }

      def side(f)
        p = @mesh.points_of(@faces[f])
        p.each_index.sum { |i| p[i].distance(p[i - 1]) } / p.size
      end

      # [corner, the faces round it, anticlockwise seen from outside]. A corner where the solid only touches itself comes twice.
      def rings
        @rings ||= begin
          done = {}
          @faces.each_with_index.flat_map do |face, f|
            face.filter_map do |v|
              next if done[(f * @n) + v]

              ring = []
              g = f
              until done[(g * @n) + v]
                done[(g * @n) + v] = true
                ring << g
                g = @edges[(v * @n) + @prev[(g * @n) + v]]
              end
              [v, ring]
            end
          end
        end
      end

      # Point closest to the origin on the line through a and b.
      def foot(a, b)
        d = b - a
        a - (d * (a.dot(d) / d.length2))
      end

      def flat?(m)
        tol = @mesh.bounds.reduce { |a, b| a.distance(b) } * 1e-7
        m.faces.all? { |f| Poly.flat?(m.points_of(f), tol) }
      end

      def build(points, faces)
        at = {}
        points.each_key { |k| at[k] = at.size }
        @mesh.rebuild(points.values, faces.map { |f| f.map { |k| at[k] } })
      end

      def mesh_of(place)
        name = ->(a, b) { a < b ? (a * @n) + b : (b * @n) + a }
        points = {}
        @edges.each_key { |k| a, b = k.divmod(@n); points[k] = place.(a, b) if a < b }
        build(points, @faces.map { |f| f.each_with_index.map { |v, i| name.(f[i - 1], v) } } +
                      rings.map { |v, fs| fs.map { |f| name.(v, @prev[(f * @n) + v]) } })
      end

      # Where the edges from corner v are cut: by one flat plane where that is possible.
      def cuts(v, ways, share)
        d = ways.map { |w| @verts[w] - @verts[v] }
        axis = Poly.area_vector(d.map { |q| q * share })
        deep = d.map { |q| q.dot(axis) }
        if deep.map(&:abs).min > 1e-6 * axis.length * d.map(&:length).max && (deep.all?(&:positive?) || deep.all?(&:negative?))
          k = deep.map { |q| share * deep.sum / d.size / q }
          return d.each_with_index.map { |q, i| @verts[v] + (q * k[i]) } if k.max < 0.4999
        end
        d.map { |q| @verts[v] + (q * share) }
      end

      def share!(amount, name)
        return amount.clamp(0.01, 0.99) if amount.positive? && amount < 1

        raise CricketError, "For #{name}, Amount must be between 0 and 1"
      end

      # Every face scaled by k and turned by t about its middle.
      def pull_apart(k, t)
        c = Math.cos(t) * k
        s = Math.sin(t) * k
        points = {}
        @faces.each_with_index do |face, f|
          face.each do |v|
            u = @verts[v] - centres[f]
            points[(f * @n) + v] = centres[f] + (u * c) + (normals[f].cross(u) * s)
          end
        end
        gaps = @edges.flat_map do |e, f|
          a, b = e.divmod(@n)
          next [] if a > b

          g = @edges[(b * @n) + a]
          yield((f * @n) + a, (f * @n) + b, (g * @n) + a, (g * @n) + b)
        end
        build(points, @faces.each_with_index.map { |face, f| face.map { |v| (f * @n) + v } } + gaps +
                      rings.map { |v, fs| fs.map { |f| (f * @n) + v } })
      end

      # Average squares of the lengths between neighbouring faces, as sums that hold for every size and turn:
      # [along the sides, across the gap, and of the edges themselves].
      def twist_sums
        side = Array.new(6, 0.0)
        across = Array.new(6, 0.0)
        own = 0.0
        @edges.each do |e, f|
          a, b = e.divmod(@n)
          g = @edges[(b * @n) + a]
          own += (@verts[a] - @verts[b]).length2 / @edges.size
          [[side, a], [across, b]].each do |sum, v|
            u = @verts[a] - centres[f]
            w = @verts[v] - centres[g]
            c = centres[f] - centres[g]
            p = u - w
            q = normals[f].cross(u) - normals[g].cross(w)
            [c.length2, 2 * c.dot(p), 2 * c.dot(q), p.length2, q.length2, 2 * p.dot(q)].each_with_index { |x, i| sum[i] += x / @edges.size }
          end
        end
        [side, across, own]
      end

      def quadratic(s, k, t)
        x = k * Math.cos(t)
        y = k * Math.sin(t)
        s[0] + (s[1] * x) + (s[2] * y) + (s[3] * x * x) + (s[4] * y * y) + (s[5] * x * y)
      end

      # [centre, radius] of the ball through all corners, if there is one.
      def ball
        return nil unless convex?

        c = @mesh.centroid
        lo, hi = @verts.map { |p| p.distance(c) }.minmax
        hi - lo < hi * 1e-3 ? [c, (lo + hi) / 2] : nil
      end

      def reach((centre, radius), f)
        p = centres[f] - centre
        b = p.dot(normals[f])
        Math.sqrt([(b * b) - p.length2 + (radius * radius), 0].max) - b
      end

      # The height of a pyramid, kept so low that it does not meet the pyramid next to it.
      def allowed(f, height)
        most = Float::INFINITY
        face = @faces[f]
        face.each_with_index do |v, i|
          p = @verts[face[i - 1]]
          along = (@verts[v] - p).normalize
          inward = normals[f].cross(along)
          g = @edges[(v * @n) + face[i - 1]]
          fold = Math.atan2(normals[f].cross(normals[g]).dot(along), normals[f].dot(normals[g])) # positive = sticks out
          room = (Math::PI + (height.positive? ? fold : -fold)) / 2
          most = [most, (centres[f] - p).dot(inward) * Math.tan(room) * 0.95].min if room < Math::PI / 2
        end
        height.abs > most ? most * (height <=> 0) : height
      end
    end

    # Pulls corners towards a ball of size 1, a little in every round.
    class Rounding
      # How far to go for the edges, for the faces, and the part of the last movement that is kept, which gets there
      # much sooner. When that makes the shape swing ever wider, the next, more careful row is used.
      PACES = [[0.4, 0.6, 0.92], [0.3, 0.6, 0.88], [0.15, 0.3, 0.0]].freeze

      def initialize(verts, faces, edges, centre)
        @faces = faces
        @edges = edges
        @centre = centre
        @size = verts.sum { |p| p.distance(centre) } / verts.size
        raise CricketError, 'The solid is too small' if @size < 1e-6

        @start = verts.map { |p| (p - centre) / @size }
        used = edges.flatten.tally
        @ease = verts.each_index.map { |i| 3.0 / used[i] } # corners with many edges would be pushed too far
      end

      def run(most = 200_000 / @edges.size)
        PACES.any? { |pace| settle(most, *pace) }
        far = @x.each_index.sum { |i| Math.sqrt((@x[i]**2) + (@y[i]**2) + (@z[i]**2)) } / @x.size
        k = @size / far
        @x.each_index.map { |i| V3.new(@centre.x + (@x[i] * k), @centre.y + (@y[i] * k), @centre.z + (@z[i] * k)) }
      end

      # false when the movements grow instead of dying out.
      def settle(most, edge, face, swing)
        @x = @start.map(&:x)
        @y = @start.map(&:y)
        @z = @start.map(&:z)
        last = [@x, @y, @z].map(&:dup)
        most.times do
          [@x, @y, @z].each_with_index do |list, k|
            old = last[k]
            list.each_index do |i|
              v = list[i]
              list[i] = v + (swing * (v - old[i]))
              old[i] = v
            end
          end
          off = [touch(edge), flatten(face)].max
          return false unless off < 10
          break if off < 1e-7
        end
        true
      end

      # Moves every edge so that the ball touches it, and keeps the whole centred. Gives the largest distance found.
      def touch(share)
        x = @x
        y = @y
        z = @z
        n = x.size
        mx = Array.new(n, 0.0)
        my = Array.new(n, 0.0)
        mz = Array.new(n, 0.0)
        sx = sy = sz = worst = 0.0
        @edges.each do |a, b|
          ax = x[a]
          ay = y[a]
          az = z[a]
          dx = x[b] - ax
          dy = y[b] - ay
          dz = z[b] - az
          t = ((ax * dx) + (ay * dy) + (az * dz)) / ((dx * dx) + (dy * dy) + (dz * dz))
          ax -= dx * t
          ay -= dy * t
          az -= dz * t
          sx += ax
          sy += ay
          sz += az
          far = Math.sqrt((ax * ax) + (ay * ay) + (az * az))
          worst = (far - 1).abs if (far - 1).abs > worst
          k = (share * ((1 / far) - 1)).clamp(-0.5, 0.5)
          ax *= k
          ay *= k
          az *= k
          mx[a] += ax
          my[a] += ay
          mz[a] += az
          mx[b] += ax
          my[b] += ay
          mz[b] += az
        end
        sx /= @edges.size
        sy /= @edges.size
        sz /= @edges.size
        n.times do |i|
          k = @ease[i]
          x[i] += (mx[i] * k) - sx
          y[i] += (my[i] * k) - sy
          z[i] += (mz[i] * k) - sz
        end
        worst
      end

      # Moves corners towards the average plane of each face. Gives the largest distance found.
      def flatten(share)
        x = @x
        y = @y
        z = @z
        worst = 0.0
        @faces.each do |f|
          m = f.size
          next if m == 3

          cx = cy = cz = nx = ny = nz = 0.0
          a = f[-1]
          f.each do |b|
            cx += x[b]
            cy += y[b]
            cz += z[b]
            nx += (y[a] * z[b]) - (z[a] * y[b])
            ny += (z[a] * x[b]) - (x[a] * z[b])
            nz += (x[a] * y[b]) - (y[a] * x[b])
            a = b
          end
          l = Math.sqrt((nx * nx) + (ny * ny) + (nz * nz))
          nx /= l
          ny /= l
          nz /= l
          d = ((cx * nx) + (cy * ny) + (cz * nz)) / m
          f.each do |b|
            h = d - (x[b] * nx) - (y[b] * ny) - (z[b] * nz)
            worst = h.abs if h.abs > worst
            h *= share
            x[b] += nx * h
            y[b] += ny * h
            z[b] += nz * h
          end
        end
        worst
      end
    end
  end
end
