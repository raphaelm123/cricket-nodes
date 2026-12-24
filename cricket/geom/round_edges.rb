# frozen_string_literal: true

require_relative 'mesh_tools'

module Cricket
  # Rounds or chamfers the edges of a closed solid.
  #
  # A ball that rolls along an edge touches both faces. Between the two lines of touch lies a strip of a
  # cylinder; the faces shrink back to these lines and stay flat. Where edges meet, the strips end in:
  #   pair   two rounded edges that go on into each other, or a mitre
  #   patch  three or more edges, all outer or all inner: a piece of a ball
  #   turn   an outer edge that runs round a rounded inner edge, or the other way about: a piece of a ring
  #   stop   a single rounded edge, cut off by the face at its end
  #   fade   anything else: the rounding gets smaller and ends in a point
  # Everything grows in proportion to the radius, so the places are worked out once, for radius 1.
  module RoundEdges
    RAD = Math::PI / 180
    MOST_FACES = 150_000
    FADE = 2.5 # length of a fade, in radii
    FAR = 60.0 # an edge may not be shortened by more than this many radii at one end
    NEEDLE = 178 * RAD # an edge that turns more than this cannot be rounded
    LEAST = 0.004 # below this share of the wanted radius an edge stays sharp

    module_function

    # Returns [mesh, rounded edges as curves, warnings].
    def run(mesh, radius, segments: 4, angle: 30.0, which: 'all', near: [], distance: 10.0)
      raise CricketError, 'The radius is not an ordinary number' unless radius.to_f.finite?
      raise CricketError, 'The radius cannot be negative' if radius.negative?
      raise CricketError, 'The mesh is empty' if mesh.faces.empty?

      solid = prepare(mesh)
      net = Net.new(solid)
      picked = Choice.new(net, angle * RAD, which, near, distance).edges
      if picked.empty?
        kind = which == 'all' ? 'edge' : "#{which} edge"
        why = near.empty? ? "No #{kind} turns more than #{short(angle)} degrees" : "No such #{kind} lies within #{short(distance)} mm of the points or curves in Near"
        return [mesh, [], ["#{why}, so nothing was rounded"]]
      end
      curves = chains(net, picked)
      return [mesh, curves, []] if radius.zero?
      return [mesh, [], ['A radius below 0.01 mm is too small to see, so nothing was rounded']] if radius < 0.01

      check_size(picked.size / 2, segments)
      job = Job.new(net, picked, radius.to_f, segments, solid)
      out, notes = job.run
      return [mesh, [], ["None of the #{picked.size / 2} edges could be rounded. Sides next to them may be very short, or the solid may run through itself. " \
                            'Try a smaller radius, or clean the mesh with "Merge flat faces" first']] unless out

      [out.flatten_faces.with(color: mesh.color, soften: job.soften(mesh.soften, angle)), curves, notes]
    end

    def wanted?(which, turn) = which == 'all' || (which == 'outer') == turn.positive?

    def short(v) = v.abs >= 100 ? v.round.to_s : format('%.3g', v)

    def check_size(edges, segments)
      return if edges * (segments + 1) <= MOST_FACES

      raise CricketError, "#{edges} edges with #{segments} segments make too many faces. Use fewer segments, or a larger angle"
    end

    # One closed shape with its flat sides in one piece.
    def prepare(mesh)
      m = MeshTools.tidy(mesh)
      raise CricketError, 'The mesh is empty' if m.faces.empty?

      MeshTools.check_size(m.faces.size)
      unless m.closed?
        raise CricketError, 'Only a closed solid can be rounded, and this mesh has open edges or edges with more than two faces. ' \
                            'Give a sheet a thickness with "Thicken" first'
      end
      m = flat(m)
      raise CricketError, 'This solid has no volume' if m.faces.empty? || m.volume.abs < 1e-12

      m.volume.negative? ? m.flip : m
    end

    # Joins faces that lie in one plane, if there are any.
    def flat(m)
      normals = m.faces.each_index.map { |f| m.loops(f).sum(V3::O) { |l| Poly.area_vector(m.points_of(l)) }.normalize }
      n = m.verts.size
      h = m.half_edges
      again = normals.any? { |v| v.length2 < 0.5 } || h.any? do |k, f|
        a, b = k.divmod(n)
        a < b && normals[f].dot(normals[h[(b * n) + a]]) > 0.999998
      end
      return m unless again

      out = MeshTools.merge_flat(m, tol: 0.005, angle: 0.3)
      out.closed? ? out : m
    end

    # Rounded edges joined end to end, wherever just two of them meet.
    def chains(net, picked)
      at = Hash.new { |h, k| h[k] = [] }
      picked.each_key { |h| at[net.org[h]] << h }
      done = {}
      out = []
      walk = lambda do |h|
        ids = [net.org[h]]
        loop do
          done[h] = done[net.twin[h]] = true
          v = net.org[net.twin[h]]
          break if v == ids[0]

          ids << v
          on = at[v]
          h = on.size == 2 && on.find { |x| !done[x] } or break
        end
        ids
      end
      ends = picked.keys.sort_by { |h| at[net.org[h]].size == 2 ? 1 : 0 }
      ends.each do |h|
        next if done[h]

        ids = walk.(h)
        closed = ids.size > 2 && at[ids[0]].size == 2 && picked.key?(net.between(ids[-1], ids[0]))
        out << Curve.new(ids.map { |i| net.verts[i] }, closed: closed)
      end
      out
    end

    # Which place in 0..1 of the profile lies where: shares of (first end - corner) and (last end - corner).
    # With these an arc that is stretched or cut at a slant stays exact.
    def shares(turn, n)
      return [[1.0, 0.0], [0.0, 1.0]] if n == 1

      t = turn.abs
      full = 1 - Math.cos(t)
      Array.new(n + 1) { |j| a = t * j / n; [(1 - Math.cos(t - a)) / full, (1 - Math.cos(a)) / full] }
    end

    def slerp(a, b, t)
      w = Math.atan2(a.cross(b).length, a.dot(b))
      return a.lerp(b, t).normalize if w < 1e-6

      s = Math.sin(w)
      return a.lerp(b, t).normalize if s < 1e-9

      ((a * (Math.sin((1 - t) * w) / s)) + (b * (Math.sin(t * w) / s))).normalize
    end

    # Every edge as two arrows, one for the face on each side. Seen from outside, a face lies to the left of
    # its arrows.
    class Net
      attr_reader :verts, :org, :nxt, :prv, :twin, :face, :normals, :starts, :turn, :dir, :long

      def initialize(mesh)
        @verts = mesh.verts.dup
        @org = []
        @nxt = []
        @prv = []
        @face = []
        @starts = [] # for each face the first arrow of every outline
        @normals = []
        n = @verts.size
        ids = {}
        mesh.faces.each_index do |f|
          loops = mesh.loops(f)
          @normals << loops.sum(V3::O) { |l| Poly.area_vector(mesh.points_of(l)) }.normalize
          @starts << loops.map do |l|
            o = @org.size
            m = l.size
            l.each_with_index do |v, i|
              ids[(v * n) + l[(i + 1) % m]] = o + i
              @org << v
              @face << f
              @nxt << (o + ((i + 1) % m))
              @prv << (o + ((i - 1) % m))
            end
            o
          end
        end
        @twin = Array.new(@org.size)
        ids.each { |k, h| a, b = k.divmod(n); @twin[h] = ids[(b * n) + a] }
        @dir = Array.new(@org.size)
        @long = Array.new(@org.size)
        @turn = Array.new(@org.size)
        @org.each_index { |h| measure(h) if h < @twin[h] }
      end

      def measure(h)
        t = @twin[h]
        d = @verts[@org[t]] - @verts[@org[h]]
        l = d.length
        d /= l if l > 1e-15
        @dir[h] = d
        @dir[t] = -d
        @long[h] = @long[t] = l
        a = @normals[@face[h]]
        b = @normals[@face[t]]
        c = a.cross(b)
        w = Math.atan2(c.length, a.dot(b))
        w = -w if c.dot(d).negative?
        @turn[h] = @turn[t] = w # positive: an outer edge
      end

      # Straight into the face, away from the arrow.
      def inward(h) = @normals[@face[h]].cross(@dir[h])

      # Arrows that leave the start of h, anticlockwise seen from outside.
      def round(h)
        out = [h]
        g = @twin[@prv[h]]
        until g == h
          out << g
          g = @twin[@prv[g]]
        end
        out
      end

      # One list for every point. Where shapes touch in a point there are several.
      def stars
        seen = Array.new(@org.size)
        @org.each_index.filter_map do |h|
          next if seen[h]

          round(h).each { |g| seen[g] = true }
        end
      end

      def between(a, b) = @org.each_index.find { |h| @org[h] == a && @org[@twin[h]] == b }

      # A new point on an edge, this far from the start of h.
      def split(h, at)
        t = @twin[h]
        v = @verts.size
        @verts << (@verts[@org[h]] + (@dir[h] * at))
        a = @org.size
        b = a + 1
        # h: v0 -> new, a: new -> v1; t: v1 -> new, b: new -> v0
        @org << v << v
        @face << @face[h] << @face[t]
        @nxt << @nxt[h] << @nxt[t]
        @prv << h << t
        @prv[@nxt[h]] = a
        @prv[@nxt[t]] = b
        @nxt[h] = a
        @nxt[t] = b
        @twin[h] = b
        @twin << t << h
        @twin[t] = a
        measure(h)
        measure(a)
        [a, b]
      end

      # The separate shapes: a number for every arrow.
      def shells
        out = Array.new(@org.size)
        count = 0
        @org.each_index do |s|
          next if out[s]

          todo = [s]
          out[s] = count
          while (h = todo.pop)
            [@nxt[h], @twin[h], *@starts[@face[h]]].each { |g| todo << g if out[g].nil? && (out[g] = count) }
          end
          count += 1
        end
        out
      end
    end

    # Finds the edges to round.
    class Choice
      def initialize(net, angle, which, near, distance)
        @net = net
        @near = near
        @distance = distance
        @on = {}
        net.turn.each_with_index do |w, h|
          @on[h] = true if w.abs > angle && w.abs < NEEDLE && RoundEdges.wanted?(which, w) && net.long[h] > 1e-9
        end
        @smooth = Math.cos([angle, 30 * RAD].max + 1e-6)
      end

      # Arrows, both of every edge.
      def edges
        return @on if @near.empty?

        points = @near.grep(V3)
        curves = @near.grep(Curve)
        raise CricketError, 'Near takes points and curves' if points.size + curves.size < @near.size

        out = {}
        runs.each do |run|
          hit = points.any? { |p| run.any? { |h| off(p, h) <= @distance } }
          # Edges that only start at the curve do not count: most of the run has to lie along it.
          hit ||= curves.any? do |c|
            along = run.sum { |h| middles(h).count { |p| c_off(c, p) <= @distance } * @net.long[h] / 3.0 }
            along >= run.sum { |h| @net.long[h] } * 0.6
          end
          run.each { |h| out[h] = out[@net.twin[h]] = true } if hit
        end
        out
      end

      private

      # Edges that go on smoothly into each other, such as the rim of a cylinder, are chosen together.
      def runs
        up = {}
        root = ->(h) { h = up[h] while up[h] != h; h }
        @on.each_key { |h| up[h] = h if h < @net.twin[h] }
        name = ->(h) { [h, @net.twin[h]].min }
        @on.keys.group_by { |h| @net.org[h] }.each_value do |hs|
          pairs = hs.combination(2).select { |a, b| -@net.dir[a].dot(@net.dir[b]) >= @smooth && (@net.turn[a] * @net.turn[b]).positive? }
          used = {}
          pairs.sort_by { |a, b| @net.dir[a].dot(@net.dir[b]) }.each do |a, b|
            next if used[a] || used[b]

            used[a] = used[b] = true
            up[root.(name.(a))] = root.(name.(b))
          end
        end
        up.keys.group_by { |h| root.(h) }.values
      end

      def middles(h) = [0.1, 0.5, 0.9].map { |t| @net.verts[@net.org[h]] + (@net.dir[h] * (@net.long[h] * t)) }
      def off(p, h) = to_line(p, @net.verts[@net.org[h]], @net.dir[h], @net.long[h])

      def to_line(p, a, dir, long)
        t = (p - a).dot(dir).clamp(0.0, long)
        p.distance(a + (dir * t))
      end

      def c_off(c, p)
        pts = c.points
        return p.distance(pts[0]) if pts.size == 1

        best = Float::INFINITY
        (c.closed ? 0 : 1).upto(pts.size - 1) do |i|
          d = pts[i] - pts[i - 1]
          l = d.length
          v = l < 1e-12 ? p.distance(pts[i]) : to_line(p, pts[i - 1], d / l, l)
          best = v if v < best
        end
        best
      end
    end

    # What happens at one point. star: arrows leaving it; on: places in the star that are rounded.
    # spans: for each rounded edge the touching places up to the next one, for radius 1.
    Spot = Struct.new(:v, :kind, :star, :on, :spans, :grid, :sign, :size, :group, :touched, keyword_init: true)

    # The points of the new solid, and pieces of a ball between given sides.
    class Pool
      attr_reader :at

      def initialize(segments)
        @at = []
        @n = segments
      end

      def put(p)
        @at << p
        @at.size - 1
      end

      # Three sides: even triangles. sides: points from corner to corner; ns: the directions of the corners;
      # mids: the middle of the ball at each corner, the same three times when all is regular.
      def ball(sides, ns, mids, r)
        n = sides[0].size - 1
        rows = Array.new(n + 1) do |i|
          Array.new(i + 1) do |j|
            next sides[0][i] if j.zero?
            next sides[2][n - i] if j == i
            next sides[1][j] if i == n

            w = [(n - i) / n.to_f, (i - j) / n.to_f, j / n.to_f]
            dir = Array.new(3) do |k|
              a = k
              b = (k + 1) % 3
              c = (k + 2) % 3
              far = 1 - w[a]
              RoundEdges.slerp(RoundEdges.slerp(ns[a], ns[b], far), RoundEdges.slerp(ns[a], ns[c], far), w[c] / (w[b] + w[c]))
            end.inject(:+).normalize
            put((mids[0] * w[0]) + (mids[1] * w[1]) + (mids[2] * w[2]) + (dir * r))
          end
        end
        faces = []
        n.times do |i|
          (0..i).each do |j|
            faces << [rows[i][j], rows[i + 1][j], rows[i + 1][j + 1]]
            faces << [rows[i][j], rows[i + 1][j + 1], rows[i][j + 1]] if j < i
          end
        end
        faces
      end

      # Triangles between the points of an outline only. On the unit ball the best ones are those with all other
      # points beneath them.
      def cover(loop_, normals)
        n = loop_.size
        return [loop_] if n == 3

        # Moved very slightly, so that no four lie in one plane.
        ps = normals.each_with_index.map { |v, i| v * (1 + (((i * 0.6180339887) % 1.0) * 1e-7)) }
        front = {}
        n.times { |i| front[[i, (i + 1) % n]] = true }
        out = []
        until front.empty?
          a, b = front.shift[0]
          c = nil
          m = nil
          n.times do |i|
            next if i == a || i == b || (c && (ps[i] - ps[a]).dot(m) <= 0)

            c = i
            m = (ps[b] - ps[a]).cross(ps[c] - ps[a])
          end
          out << [a, b, c]
          return if out.size > n - 2

          [[c, b], [a, c]].each { |x, y| front.delete([y, x]) || front[[x, y]] = true }
        end
        out.size == n - 2 ? out.map { |t| t.map { |i| loop_[i] } } : nil
      end

      # Any outline: rings that close in on the middle.
      def dome(loop_, normals, r)
        pts = loop_.map { |i| @at[i] }
        return [loop_] if @n == 1 && Poly.flat?(pts, Poly::FLAT * 0.4)

        if @n == 1
          tip = put(Poly.average(pts))
          return loop_.each_index.map { |i| [loop_[i - 1], loop_[i], tip] }
        end
        up = normals.inject(:+).normalize
        # In a narrow piece a point in the middle would only make creases.
        near = normals.map { |n| n.dot(up) }.max
        step = normals.each_index.map { |i| normals[i - 1].dot(normals[i]) }.min
        flat = near > step && cover(loop_, normals)
        return flat if flat

        mids = pts.zip(normals).map { |p, n| p - (n * r) }
        middle = Poly.average(mids)
        rings = (@n + 1) / 2
        faces = []
        from = loop_
        (1...rings).each do |g|
          t = g / rings.to_f
          to = loop_.each_index.map { |i| put(mids[i].lerp(middle, t) + (RoundEdges.slerp(normals[i], up, t) * r)) }
          loop_.each_index { |i| faces << [from[i - 1], from[i], to[i], to[i - 1]] }
          from = to
        end
        tip = put(middle + (up * r))
        loop_.each_index { |i| faces << [from[i - 1], from[i], tip] }
        faces
      end
    end

    class Job
      Trouble = Struct.new(:groups, :factor, :hint) # factor: the radius that fits here; hint: one that may

      def initialize(net, picked, radius, segments, solid)
        @net = net
        @on = picked.dup
        @asked = radius
        @n = segments
        @solid = solid
        @volume = solid.volume
        lo, hi = solid.bounds
        @size = lo.distance(hi)
        @r = [radius, @size * 8].min # no edge has room for more
        @least = [@r * LEAST, @size * 5e-4].min
        @tiny = [@r * 1e-3, 1e-3, @size * 1e-6].min
        @shares = {}
        @faded = 0
        @left = 0
      end

      # Lines within the rounding are hidden, unless that would hide an edge that was left as it is.
      def soften(given, angle)
        return given if @n == 1

        step = (@steepest / @n / RAD) + 1
        kept = @net.turn.each_with_index.any? { |w, h| !@on.key?(h) && w.abs > angle * RAD && w.abs <= step * RAD }
        [given, kept ? [step, angle].min : step].max
      end

      def run
        notes = []
        @steepest = @on.each_key.map { |h| @net.turn[h].abs }.max
        plan
        fade
        out = fit
        used = @on.each_key.group_by { |h| @group[h] }
        less = used.select { |g, _| @radii[g] < @asked * 0.99 }
        if less.any?
          low = RoundEdges.short(less.map { |g, _| @radii[g] }.min)
          notes << if used.size == less.size && @left.zero? then "Radius #{RoundEdges.short(@asked)} does not fit. The largest that fits is #{low}, so that was used"
                   else "Radius #{RoundEdges.short(@asked)} does not fit everywhere. #{Fabrication.count(less.sum { |_, hs| hs.size } / 2, 'edge')} got a smaller one. The largest that fits everywhere is #{low}"
                   end
        end
        notes << "#{Fabrication.count(@left, 'edge')} could not be rounded and stayed sharp" if @left.positive?
        notes << 'The solid runs through itself, and so does the result' if @crossed
        notes << "At #{Fabrication.count(@faded, 'corner')} the rounding fades out, because the edges there cannot be joined smoothly" if @faded.positive?
        [out, notes]
      end

      private

      # ---- what happens where ------------------------------------------------------------------

      def plan
        @spots = []
        @spot = {} # arrow => spot at its start
        @net.stars.each { |star| add_spot(star) }
      end

      def add_spot(star)
        s = Spot.new(v: @net.org[star[0]], star: star, on: star.each_index.select { |i| @on.key?(star[i]) }, size: 1.0)
        settle(s)
        @spots << s
        star.each { |h| @spot[h] = s }
        s
      end

      def settle(s)
        signs = s.on.map { |i| @net.turn[s.star[i]].positive? ? 1 : -1 }.uniq
        s.sign = signs[0]
        s.kind = case s.on.size
                 when 0 then :plain
                 when 1 then stop(s) ? :stop : :fade
                 else
                   if signs.size == 1 && spans(s) then s.on.size == 2 ? :pair : :patch
                   elsif s.star.size == 3 && turn(s) then :turn
                   else :fade
                   end
                 end
      end

      def reach(h) = Math.tan(@net.turn[h].abs / 2)

      # The places where the ball touches, from every rounded edge on to the next.
      def spans(s)
        k = s.star.size
        m = s.on.size
        s.spans = Array.new(m) do |i|
          a = s.on[i]
          b = s.on[(i + 1) % m]
          gap = (b - a) % k
          gap = k if gap.zero?
          span = gap == 1 ? meet(s.star[a], s.star[b]) : along(s.star, a, gap)
          return nil unless span

          span
        end
      end

      # Two rounded edges beside the same face.
      def meet(ha, hb)
        a = @net.inward(ha)
        b = @net.inward(@net.twin[hb])
        da = reach(ha)
        db = reach(hb)
        c = a.dot(b)
        e = @net.dir[ha].dot(@net.dir[hb])
        s = 1 - (c * c)
        if e < -0.85 || (da - db).abs < 1e-9 # they go on nearly straight, or are equal: keep to the middle
          mid = a + b
          l = mid.length2
          return nil if l < 1e-3

          return [mid * ((da + db) / l)]
        end
        return nil if s < 1e-3

        w = (a * ((da - (c * db)) / s)) + (b * ((db - (c * da)) / s))
        w.length > FAR * [da, db, 1].max ? nil : [w]
      end

      # Sharp edges lie between them: the touching places are on those.
      def along(star, a, gap)
        k = star.size
        between = (1...gap).map { |j| @net.dir[star[(a + j) % k]] }
        ha = star[a]
        hb = star[(a + gap) % k]
        first = between[0].dot(@net.inward(ha))
        last = between[-1].dot(@net.inward(@net.twin[hb]))
        return nil if first < 0.05 || last < 0.05

        first = reach(ha) / first
        last = reach(hb) / last
        return nil if [first, last].max > FAR * [reach(ha), reach(hb)].max

        return [between[0] * ((first + last) / 2)] if between.size == 1

        between.each_with_index.map { |d, j| d * (first + ((last - first) * j / (between.size - 1.0))) }
      end

      # One rounded edge that ends at a flat face.
      def stop(s)
        return false unless s.star.size == 3

        h, k1, k2 = s.star.rotate(s.on[0])
        e = @net.dir[h]
        return false if @net.normals[@net.face[k1]].dot(e).abs < 0.2

        a = @net.dir[k1].dot(@net.inward(h))
        b = @net.dir[k2].dot(@net.inward(@net.twin[h]))
        d = reach(h)
        return false if [a.abs, b.abs].min < 0.15

        right = @net.dir[k2] * (d / b)
        left = @net.dir[k1] * (d / a)
        s.star = [h, k1, k2]
        s.on = [0]
        s.grid = [profile(right, V3::O, left, @net.turn[h])]
        true
      end

      # Three edges, one of them unlike the others (an inner edge between outer ones, or the reverse). That one is
      # rounded first. The ball then rolls round it, over the face opposite.
      def turn(s)
        signs = s.star.map { |h| @net.turn[h].positive? ? 1 : -1 }
        return false if signs.uniq.size == 1 || s.star.any? { |h| @net.turn[h].abs < 5 * RAD }

        odd = signs.index(signs.tally.min_by { |_, c| c }[0])
        ho, hx, hy = s.star.rotate(odd)
        return false unless @on.key?(ho)

        x_on = @on.key?(hx)
        y_on = @on.key?(hy)
        top = @net.normals[@net.face[hx]]
        grid = Array.new(@n + 1) do |k|
          f = k / @n.to_f
          size = if x_on && y_on then 1.0
                 elsif y_on then (1 + Math.cos(Math::PI * f)) / 2
                 else (1 - Math.cos(Math::PI * f)) / 2
                 end
          rolled(ho, hy, top, signs[odd].to_f, f, size < 1e-9 ? 0.0 : size) or return false
        end
        s.star = [ho, hx, hy]
        s.on = [true, x_on, y_on]
        s.sign = signs[odd]
        s.grid = grid
        true
      end

      # The ball at f (0..1) of its way round the odd edge: points from the face opposite to the rounded edge.
      def rolled(ho, hy, top, so, f, size)
        e = @net.dir[ho]
        slope = e.dot(top)
        return if slope.abs < 0.2

        left = @net.normals[@net.face[ho]]
        sx = -so
        nk = RoundEdges.slerp(@net.normals[@net.face[hy]], left, f)
        foot = (@net.inward(ho) * reach(ho)) - (left * so) + (nk * so)
        centre = foot - (nk * (sx * size))
        t = ((-sx * size) - centre.dot(top)) / slope
        return if t.abs > FAR

        low = foot + (e * t)
        return Array.new(@n + 1, low) if size.zero?

        between(centre + (e * t) + (top * (sx * size)), top, low, nk)
      end

      # An arc that leaves the plane through a (normal na) and arrives in the plane through b (normal nb).
      def between(a, na, b, nb)
        w = na + nb
        l = w.length2
        return if l < 0.04

        # The corner lies as far from both ends, along the two planes.
        gap = b - a
        corner = a + ((gap - (na * gap.dot(na))) * share_of(gap, na, nb))
        profile(a, corner, b, Math.atan2(na.cross(nb).length, na.dot(nb)))
      end

      def share_of(gap, na, nb)
        along = gap - (na * gap.dot(na))
        k = along.dot(nb)
        k.abs < 1e-12 ? 0.5 : (gap.dot(nb) / k).clamp(0.0, 2.0)
      end

      def profile(a, corner, b, turn)
        u = a - corner
        v = b - corner
        list = (@shares[turn.abs.round(9)] ||= RoundEdges.shares(turn, @n))
        last = list.size - 1
        list.each_with_index.map { |(p, q), j| j.zero? ? a : (j == last ? b : corner + (u * p) + (v * q)) }
      end

      # Roundings that end somewhere get smaller over a short length.
      def fade
        ends = @spots.select { |s| s.kind == :fade }
        @faded = ends.count { |s| s.on.size > 1 }
        long = FADE * @r
        ends.each { |s| s.size = 0.0 }
        ends.each do |s|
          s.on.map { |i| s.star[i] }.each do |h|
            gone = 0.0
            loop do
              rest = long - gone
              l = @net.long[h]
              if l > rest * 1.2
                a, b = @net.split(h, rest)
                @on[a] = @on[b] = true
                add_spot([a, b])
                break
              end
              gone += l
              n = @spot[@net.twin[h]]
              break if n.kind != :pair

              share = gone / long
              break if n.size <= share

              n.size = share
              h = n.on.map { |i| n.star[i] }.find { |g| g != @net.twin[h] } or break
            end
          end
        end
      end

      # Edges that have to share one radius.
      def groups
        up = {}
        root = ->(h) { h = up[h] while up[h] != h; h }
        name = ->(h) { [h, @net.twin[h]].min }
        @on.each_key { |h| up[name.(h)] = name.(h) }
        @spots.each do |s|
          next if %i[plain fade].include?(s.kind)

          hs = s.star.select { |h| @on.key?(h) }.map { |h| root.(name.(h)) }.uniq
          hs.drop(1).each { |h| up[root.(h)] = root.(hs[0]) }
        end
        @group = {}
        @on.each_key { |h| @group[h] = root.(name.(h)) }
        @spots.each { |s| h = s.star.find { |g| @on.key?(g) }; s.group = h && @group[h] }
      end

      # ---- the largest radius that fits --------------------------------------------------------------

      def fit
        groups
        @radii = @group.values.uniq.to_h { |g| [g, @r] }
        @hints = Hash.new { |h, k| h[k] = [] }
        limit = {} # group => smallest radius known to fail
        best = nil
        40.times do
          best, trouble = build
          break if best

          lower(trouble, limit)
          tiny = @radii.select { |_, r| r < @least }.keys
          next if tiny.empty?

          drop(tiny)
          return nil if @on.empty?

          limit.clear
        end
        best && snap(limit, higher(limit, best))
      end

      # Where edges compete for room, those with the largest radius give way.
      def lower(trouble, limit)
        want = {}
        guess = Hash.new(0.0) # the radius at which the last of the sides that are too short disappears
        firm = {}
        trouble.each do |t|
          most = t.groups.map { |g| @radii[g] }.max
          guilty = t.groups.select { |g| @radii[g] > most * 0.99 }
          exact = t.factor && guilty.size == t.groups.size
          guilty.each do |g|
            r = @radii[g]
            want[g] = [want[g] || r, r * (exact ? t.factor : 0.75)].min
            limit[g] = r unless exact
            next firm[g] = true if t.factor || t.hint.nil?

            @hints[g] << (r * t.hint)
            guess[g] = [guess[g], r * t.hint].max
          end
        end
        want.each { |g, r| @radii[g] = !firm[g] && guess[g].between?(r, @radii[g] * 0.999) ? guess[g] : r }
      end

      # Halves the gap between what fits and what does not, until it is small.
      def higher(limit, best)
        good = @radii.dup
        25.times do
          open = limit.select { |g, r| good[g] < r * 0.99 }
          break if open.empty?

          open.each { |g, r| @radii[g] = roundest((good[g] * 0.6) + (r * 0.4), (good[g] * 0.4) + (r * 0.6)) }
          made, trouble = build
          if made
            best = made
            good = @radii.dup
          else
            guilty = open.keys & trouble.flat_map(&:groups)
            (guilty.empty? ? open.keys : guilty).each { |g| limit[g] = @radii[g] }
            @radii = good.dup
          end
        end
        best
      end

      # Tries what may be the true limit, between what works and what does not: the radius at which some side
      # disappears, such as the whole end of a cylinder, or else the round number.
      def snap(limit, best)
        tries = limit.select { |g, r| @radii[g] < r }
        2.times do |k|
          break if tries.empty?

          before = @radii.dup
          tries.each do |g, r|
            hint = @hints[g].select { |v| v > @radii[g] && v < r }.min if k.zero?
            @radii[g] = hint || roundest(@radii[g], r)
          end
          made, = build
          return made if made

          @radii = before
        end
        best
      end

      # The number with the fewest digits between two others.
      def roundest(a, b)
        return a if b <= a

        mag = 10.0**Math.log10(b).ceil
        9.times do
          v = (b / mag).floor * mag
          return v if v >= a && v.positive?

          v = (b / mag * 2).floor * mag / 2
          return v if v >= a && v.positive?

          mag /= 10
        end
        a
      end

      # These edges stay sharp after all.
      def drop(list)
        gone = @on.keys.select { |h| list.include?(@group[h]) }
        @left += gone.size / 2
        gone.each { |h| @on.delete(h) }
        stars = @spots.map { |s| [s.star, s.size] }
        @spots = []
        @spot = {}
        stars.each { |star, size| add_spot(star).size = size }
        @spots.each { |s| s.size = 0.0 if s.kind == :fade }
        old = @radii
        before = @group
        groups
        @radii = @group.to_h { |h, g| [g, old[before[h]] || @r] }
      end

      # ---- making the faces ----------------------------------------------------------------------------

      # Returns [mesh, nil], or [nil, what went wrong].
      def build
        @pool = Pool.new(@n)
        @at = @pool.at
        @corner = Array.new(@net.org.size) # points that replace the start of an arrow in its face
        @end = {} # arrow => points across its strip at its start, from right to left
        @patches = [] # [spot, faces]
        @touch = {} # arrow => a single touching place that may still move
        @spots.each { |s| place(s) }
        shrink_away
        @spots.each { |s| join(s) }
        trouble = lengths
        return [nil, trouble] if trouble.any?

        finish
      end

      def put(p) = @pool.put(p)
      def radius(s) = s.group ? @radii[s.group] * s.size : 0.0

      def place(s)
        v = @net.verts[s.v]
        r = radius(s)
        case s.kind
        when :plain, :fade
          p = put(v)
          s.star.each { |h| @corner[h] = [p]; @end[h] = Array.new(@n + 1, p) if @on.key?(h) }
        when :stop
          ids = s.grid[0].map { |w| put(v + (w * r)) }
          h, k1, k2 = s.star
          @corner[h] = [ids[-1]]
          @corner[k1] = ids
          @corner[k2] = [ids[0]]
          @end[h] = ids
        when :turn
          rows = s.grid.map { |row| row.map { |w| put(v + (w * r)) } }
          ho, hx, hy = s.star
          # Where the rounding of the other edge has shrunk to nothing, one point is enough.
          rows[0] = [rows[0][0]] * (@n + 1) unless s.on[2]
          rows[-1] = [rows[-1][0]] * (@n + 1) unless s.on[1]
          @corner[ho] = [rows[-1][-1]]
          @corner[hx] = rows.map(&:first)
          @corner[hy] = [rows[0][-1]]
          @end[ho] = rows.map(&:last)
          @end[hx] = rows[-1].reverse if s.on[1]
          @end[hy] = rows[0] if s.on[2]
          faces = []
          rows.each_cons(2) { |a, b| @n.times { |j| faces << [b[j], a[j], a[j + 1], b[j + 1]] } }
          @patches << [s, faces]
        else
          k = s.star.size
          s.on.each_with_index do |a, i|
            ids = s.spans[i].map { |w| put(v + (w * r)) }
            (s.touched ||= [])[i] = ids
            gap = (s.on[(i + 1) % s.on.size] - a) % k
            gap = k if gap.zero?
            if gap == 1
              @corner[s.star[a]] = ids
              @touch[s.star[a]] = ids[0] if s.kind == :pair && s.size >= 1
            else
              @corner[s.star[a]] = [ids[0]]
              (1...(gap - 1)).each { |j| @corner[s.star[(a + j) % k]] = [ids[j], ids[j - 1]] }
              @corner[s.star[(a + gap - 1) % k]] = [ids[-1]]
            end
          end
        end
      end

      # A side of a face that is too short for the radius is given up: the touching lines beside it meet in one
      # point, and its strip narrows to that point. This is what happens at finely rounded corners.
      def shrink_away
        @net.starts.each do |starts|
          starts.each do |start|
            hs = [start]
            hs << @net.nxt[hs[-1]] until @net.nxt[hs[-1]] == start
            next unless hs.size > 3 && hs.any? { |h| @touch[h] && @touch[@net.nxt[h]] && side(h).negative? }

            narrow(hs)
          end
        end
      end

      def side(h) = (@at[@corner[@net.nxt[h]][0]] - @at[@corner[h][-1]]).dot(@net.dir[h])

      def narrow(hs)
        n = hs.size
        done = {}
        n.times do |i|
          next if done[i] || side(hs[i]) >= 0

          lo = hi = i
          spot = nil
          ok = loop do
            break false if hi - lo + 3 > n
            break false unless (lo..(hi + 1)).all? { |k| @touch[hs[k % n]] }

            a = hs[(lo - 1) % n]
            b = hs[(hi + 1) % n]
            break false unless (spot = crossing(a, b))

            short_a = (spot - @at[@corner[a][-1]]).dot(@net.dir[a]).negative?
            short_b = (@at[@corner[@net.nxt[b]][0]] - spot).dot(@net.dir[b]).negative?
            break true unless short_a || short_b

            lo -= 1 if short_a
            hi += 1 if short_b
          end
          next unless ok

          (lo..(hi + 1)).each { |k| @at[@touch[hs[k % n]]] = spot }
          (lo..hi).each { |k| done[k % n] = true }
        end
      end

      # Where the touching lines of two sides of a face cross.
      def crossing(ha, hb)
        return if @net.dir[ha].dot(@net.dir[hb]) < -0.85

        a = @net.inward(ha)
        b = @net.inward(hb)
        c = a.dot(b)
        s = 1 - (c * c)
        r = @radii[@group[ha]]
        va = @net.verts[@net.org[ha]]
        vb = @net.verts[@net.org[hb]]
        da = va.dot(a) + (reach(ha) * r)
        db = vb.dot(b) + (reach(hb) * r)
        return if s < 0.003

        n = @net.normals[@net.face[ha]]
        (a * ((da - (c * db)) / s)) + (b * ((db - (c * da)) / s)) + (n * va.dot(n))
      end

      # Profiles and corner pieces between the touching places.
      def join(s)
        return unless s.kind == :pair || s.kind == :patch

        v = @net.verts[s.v]
        s.kind == :pair ? join_pair(s, v) : join_patch(s, v)
      end

      def across(right, corner, left, turn)
        pts = profile(@at[right], corner, @at[left], turn)
        [right, *pts[1...-1].map { |p| put(p) }, left]
      end

      def join_pair(s, v)
        ha, hb = s.on.map { |i| s.star[i] }
        turn = (@net.turn[ha].abs + @net.turn[hb].abs) / 2
        left, right = s.touched # beside ha, then beside hb
        right = right.reverse
        count = [left.size, right.size].max
        rows = Array.new(count) do |i|
          l = left[left.size == 1 ? 0 : (i * (left.size - 1.0) / (count - 1)).round]
          r = right[right.size == 1 ? 0 : (i * (right.size - 1.0) / (count - 1)).round]
          across(r, v, l, turn)
        end
        @end[ha] = rows[0]
        @end[hb] = rows[-1].reverse
        return if count == 1

        faces = []
        rows.each_cons(2) { |a, b| @n.times { |j| faces << [a[j], b[j], b[j + 1], a[j + 1]].reverse } }
        @patches << [s, faces]
      end

      def join_patch(s, v)
        r = radius(s) * s.sign
        m = s.on.size
        loop_ = []
        normals = []
        ends = Array.new(m) do |i|
          h = s.star[s.on[i]]
          right = s.touched[i - 1][-1]
          left = s.touched[i][0]
          e = @net.dir[h]
          t = ((@at[right] - v).dot(e) + (@at[left] - v).dot(e)) / 2
          @end[h] = across(right, v + (e * t), left, @net.turn[h])
        end
        if m == 3 && s.touched.all? { |t| t.size == 1 }
          ns = Array.new(3) { |i| @net.normals[@net.face[@net.twin[s.star[s.on[i]]]]] } # ends[i] starts on this face
          @patches << [s, @pool.ball(ends, ns, Array.new(3) { |i| @at[ends[i][0]] - (ns[i] * r) }, r)]
          return
        end
        m.times do |i|
          h = s.star[s.on[i]]
          a = @net.normals[@net.face[@net.twin[h]]]
          b = @net.normals[@net.face[h]]
          @n.times { |j| loop_ << ends[i][j]; normals << RoundEdges.slerp(a, b, j / @n.to_f) }
          c = @net.normals[@net.face[@net.twin[s.star[s.on[(i + 1) % m]]]]]
          last = s.touched[i].size - 1
          last.times { |j| loop_ << s.touched[i][j]; normals << RoundEdges.slerp(b, c, j / last.to_f) }
        end
        @patches << [s, @pool.dome(loop_, normals, r)]
      end

      # ---- does it fit? ---------------------------------------------------------------------------------

      # Sides of faces that would turn round.
      def lengths
        out = []
        slack = @size * 1e-9
        @net.org.each_index do |h|
          l = side(h)
          next if l >= -slack

          t = @net.twin[h]
          gs = [@spot[h].group, @spot[t].group].compact.uniq
          next if gs.empty?

          full = @net.long[h]
          free = @touch[h] && @touch[@net.nxt[h]]
          out << Trouble.new(gs, free ? nil : full / (full - l), full / (full - l))
        end
        return out if out.any?

        # The same for the lines along the strips.
        @on.each_key do |h|
          t = @net.twin[h]
          next if t < h

          l = @end[h].each_with_index.map { |i, j| (@at[@end[t][@n - j]] - @at[i]).dot(@net.dir[h]) }.min
          out << Trouble.new([@group[h]], @net.long[h] / (@net.long[h] - l), nil) if l < -slack
        end
        out
      end

      def finish
        polys = [] # [loops, name of the part, shell, groups]
        @shells ||= @net.shells
        @net.starts.each_with_index do |starts, f|
          gs = {}
          loops = starts.map do |start|
            ids = []
            h = start
            loop do
              ids.concat(@corner[h])
              g = @spot[h].group
              gs[g] = true if g
              h = @net.nxt[h]
              break if h == start
            end
            ids
          end
          polys << [loops, [:face, f], @shells[starts[0]], gs.keys]
        end
        @on.each_key do |h|
          t = @net.twin[h]
          next if t < h

          a = @end[h]
          b = @end[t].reverse
          @n.times { |j| polys << [[[a[j], b[j], b[j + 1], a[j + 1]]], [:strip, h], @shells[h], [@group[h]]] }
        end
        @patches.each { |s, faces| faces.each { |f| polys << [[f], [:patch, s.v], @shells[s.star[0]], [s.group]] } }
        join_close(polys)
        polys.select! { |p| tidy(p) }
        trouble = flat_trouble(polys)
        return [nil, trouble] if trouble.any?

        trouble = clashes(polys)
        return [nil, trouble.map { |gs| Trouble.new(gs, nil) }] if trouble.any?

        mesh = to_mesh(polys)
        return [nil, [Trouble.new(@radii.keys, nil)]] unless sound?(mesh)

        trouble = folds(mesh, polys)
        trouble.any? ? [nil, trouble] : [mesh, nil]
      end

      # Faces without a size, and faces that lie back on their neighbours.
      def folds(mesh, polys)
        @fold ||= Math.cos([150 * RAD, @net.turn.map(&:abs).max + (2 * RAD)].max.clamp(0, Math::PI))
        n = mesh.verts.size
        normals = polys.map { |loops,| loops.sum(V3::O) { |l| Poly.area_vector(l.map { |i| @at[i] }) }.normalize }
        empty = polys.each_index.select { |f| normals[f].length2 < 0.5 }
        return [Trouble.new(empty.flat_map { |f| polys[f][3] }.uniq, nil)] if empty.any?

        sides = mesh.half_edges
        sides.filter_map do |k, f|
          a, b = k.divmod(n)
          g = sides[(b * n) + a]
          gs = polys[f][3] | polys[g][3]
          Trouble.new(gs, nil) if a < b && normals[f].dot(normals[g]) < @fold && gs.any?
        end
      end

      def clashes(polys)
        return [] if @crossed

        found = Clash.new(@at, polys, @size).run
        return found if found.empty? || @crossed == false

        # A solid that ran through itself from the start cannot be judged by that.
        given = @solid.faces.each_index.map { |f| [@solid.loops(f), [:given, f], 0, [0]] }
        @crossed = Clash.new(@solid.verts, given, @size).run.any?
        @crossed ? [] : found
      end

      # Makes one point of the ends of very short sides.
      def join_close(polys)
        up = Array.new(@at.size) { |i| i }
        root = lambda do |i|
          i = up[i] = up[up[i]] while up[i] != i
          i
        end
        polys.each do |loops,|
          loops.each do |l|
            a = l[-1]
            l.each do |b|
              if a != b && @at[a].distance(@at[b]) <= @tiny
                x = root.(a)
                y = root.(b)
                x < y ? up[y] = x : up[x] = y if x != y
              end
              a = b
            end
          end
        end
        polys.each { |p| p[0] = p[0].map { |l| l.map { |i| root.(i) } } }
      end

      def tidy(p)
        p[0] = p[0].map { |l| Mesh.tidy_loop(l) }
        return false if p[0][0].size < 3

        p[0] = p[0].select { |l| l.size > 2 }
        true
      end

      # Faces whose outlines cross each other or have turned inside out.
      def flat_trouble(polys)
        out = []
        polys.each do |loops, (kind, f), _, gs|
          break unless kind == :face
          next if gs.empty?

          n = @net.normals[f]
          fr = Frame.from_normal(V3::O, n)
          flat = loops.map { |l| Poly.to_2d(l.map { |i| @at[i] }, fr) }
          areas = flat.map { |l| Poly.area_2d(l) }
          wrong = areas[0] < -@tiny * @size || areas.drop(1).any? { |a| a > @tiny * @size }
          wrong ||= flat.drop(1).any? { |l| !Poly.inside_2d?(flat[0], *l[0]) } # a hole that has outgrown its face
          out << Trouble.new(gs, nil) if wrong || Clash.outlines_cross?(loops, flat, [@tiny, 1e-7 * @size].max)
        end
        out
      end

      def to_mesh(polys)
        ids = {}
        verts = []
        name = ->(i) { ids[i] ||= (verts << @at[i]).size - 1 }
        faces = []
        holes = {}
        polys.each do |loops,|
          ls = loops.map { |l| l.map(&name) }
          holes[faces.size] = ls[1..] if ls.size > 1
          faces << ls[0]
        end
        Mesh.new(verts, faces, holes: holes)
      end

      # The last look: closed, facing outwards, and no more changed than the strips allow.
      def sound?(mesh)
        return false unless mesh.closed? && mesh.verts.all?(&:finite?)

        now = mesh.volume
        return false unless now.positive?

        plus = minus = 1e-9 * (@volume + 1)
        @on.each_key do |h|
          next if @net.twin[h] < h

          r = @radii[@group[h]]
          most = 0.5 * ((r * reach(h))**2) * Math.sin(@net.turn[h].abs) * @net.long[h] * 1.02
          @net.turn[h].positive? ? minus += most : plus += most
        end
        # Corners shared by several strips are counted more than once, so this is on the safe side.
        slack = @on.size * (@r**3) * 0.05
        now - @volume <= plus + slack && @volume - now <= minus + slack
      end
    end

    # Looks for parts of the new solid that run through each other.
    class Clash
      # Do the outlines of a flat face touch or cross themselves or each other?
      def self.outlines_cross?(loops, flat, tol)
        segs = []
        loops.each_with_index do |l, k|
          l.each_index do |i|
            a = flat[k][i - 1]
            b = flat[k][i]
            segs << [[a[0], b[0]].min, [a[0], b[0]].max, [a[1], b[1]].min, [a[1], b[1]].max, a, b, l[i - 1], l[i]]
          end
        end
        segs.sort_by!(&:first)
        open = []
        segs.each do |s|
          x = s[0] - tol
          open.reject! { |o| o[1] < x }
          open.each do |o|
            next if o[2] > s[3] + tol || o[3] < s[2] - tol || o[6] == s[6] || o[6] == s[7] || o[7] == s[6] || o[7] == s[7]
            return true if Poly.segments_cross?(o[4], o[5], s[4], s[5]) || close?(o, s, tol)
          end
          open << s
        end
        false
      end

      def self.close?(o, s, tol)
        t = tol * tol
        off2(o[4], s[4], s[5]) < t || off2(o[5], s[4], s[5]) < t || off2(s[4], o[4], o[5]) < t || off2(s[5], o[4], o[5]) < t
      end

      def self.off2(p, a, b)
        dx = b[0] - a[0]
        dy = b[1] - a[1]
        l = (dx * dx) + (dy * dy)
        t = l.zero? ? 0.0 : ((((p[0] - a[0]) * dx) + ((p[1] - a[1]) * dy)) / l).clamp(0.0, 1.0)
        ((a[0] + (dx * t) - p[0])**2) + ((a[1] + (dy * t) - p[1])**2)
      end

      Part = Struct.new(:name, :polys, :ids, :lo, :hi, :shell, :groups)

      def initialize(at, polys, size)
        @at = at
        @eps = size * 1e-7
        @parts = {}
        polys.each do |loops, name, shell, gs|
          part = (@parts[name] ||= Part.new(name, [], {}, nil, nil, shell, gs))
          part.polys << loops
          loops.each { |l| l.each { |i| part.ids[i] = true } }
        end
      end

      # Groups of edges whose roundings run into something.
      def run
        list = @parts.values
        list.each { |p| p.lo, p.hi = Mesh.bounds_of(p.ids.keys.map { |i| @at[i] }) }
        list.sort_by! { |p| p.lo.x }
        open = []
        out = []
        list.each do |p|
          x = p.lo.x + @eps
          open.reject! { |o| o.hi.x <= x }
          open.each do |o|
            next if o.shell != p.shell || (o.name[0] == :face && p.name[0] == :face && o.groups.empty? && p.groups.empty?)
            next if o.lo.y >= p.hi.y - @eps || o.hi.y <= p.lo.y + @eps || o.lo.z >= p.hi.z - @eps || o.hi.z <= p.lo.z + @eps
            next if (o.ids.size < p.ids.size ? [o, p] : [p, o]).then { |a, b| a.ids.any? { |i, _| b.ids.key?(i) } }

            out << (o.groups | p.groups) if meet?(o, p)
          end
          open << p
        end
        out.uniq
      end

      private

      def meet?(a, b)
        a.polys.any? do |p|
          b.polys.any? { |q| pierce?(p, q) || pierce?(q, p) }
        end
      end

      # Does a side of p go through q?
      def pierce?(p, q)
        pts = q.map { |l| l.map { |i| @at[i] } }
        n = Poly.area_vector(pts[0]).normalize
        return false if n.length2 < 0.5

        d = Poly.average(pts[0]).dot(n)
        flat = nil
        p.each do |l|
          a = @at[l[-1]]
          da = a.dot(n) - d
          l.each do |i|
            b = @at[i]
            db = b.dot(n) - d
            if (da > @eps && db < -@eps) || (da < -@eps && db > @eps)
              c = a.lerp(b, da / (da - db))
              flat ||= begin
                fr = Frame.from_normal(V3::O, n)
                [fr, pts.map { |m| Poly.to_2d(m, fr) }]
              end
              x = c.dot(flat[0].x)
              y = c.dot(flat[0].y)
              return true if flat[1].count { |m| Poly.inside_2d?(m, x, y) }.odd? && flat[1].all? { |m| Poly.distance_2d(m, x, y) > @eps * 10 }
            end
            a = b
            da = db
          end
        end
        false
      end
    end
  end
end
