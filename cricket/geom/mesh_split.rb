# frozen_string_literal: true

module Cricket
  # Smallest number first.
  class SmallestFirst
    def initialize = @heap = []
    def empty? = @heap.empty?

    def push(rank, value)
      h = @heap
      i = h.size
      h << nil
      while i.positive?
        up = (i - 1) >> 1
        break if h[up][0] <= rank

        h[i] = h[up]
        i = up
      end
      h[i] = [rank, value]
    end

    # [rank, value]
    def pop
      h = @heap
      top = h[0]
      last = h.pop
      return top if h.empty?

      n = h.size
      i = 0
      while (k = (2 * i) + 1) < n
        k += 1 if k + 1 < n && h[k + 1][0] < h[k][0]
        break if h[k][0] >= last[0]

        h[i] = h[k]
        i = k
      end
      h[i] = last
      top
    end
  end

  # Which faces of a mesh lie next to each other. Keeps the numbers of the faces.
  class FaceGraph
    # edge: two point numbers, low first. bend: degrees that the surface turns there, positive outwards.
    Side = Struct.new(:face, :edge, :length, :bend)

    attr_reader :mesh, :ids, :loops, :areas, :normals, :centres, :sides, :owners, :size

    def initialize(mesh)
      raise CricketError, 'The mesh is empty' if mesh.faces.empty?
      raise CricketError, 'The mesh has points that are not ordinary numbers' unless mesh.verts.all?(&:finite?)

      a, b = mesh.bounds
      @size = a.distance(b)
      raise CricketError, 'The mesh is too small' if @size < 1e-6

      @mesh = mesh
      @ids = same_points
      @loops = mesh.faces.each_index.map { |f| mesh.loops(f).map { |l| Mesh.tidy_loop(l.map { |v| @ids[v] }) }.reject { |l| l.size < 3 } }
      vectors = mesh.faces.each_index.map { |f| mesh.loops(f).sum(V3::O) { |l| Poly.area_vector(mesh.points_of(l)) } }
      @areas = vectors.map(&:length)
      @normals = vectors.map(&:normalize)
      @centres = mesh.faces.map { |f| Poly.centroid(mesh.points_of(f)) }
      link
    end

    def count = @loops.size
    def point(v) = @mesh.verts[v]
    def length(edge) = point(edge[0]).distance(point(edge[1]))

    private

    # Points in the same place count as one.
    def same_points
      tol = [@size * 1e-7, 1e-3].min
      cell = tol * 16
      seen = {}
      @mesh.verts.each_with_index.map do |p, i|
        found = nil
        ranges = p.to_a.map { |v| ((v - tol) / cell).floor..((v + tol) / cell).floor }
        ranges[0].each { |x| ranges[1].each { |y| ranges[2].each { |z| found ||= seen[[x, y, z]]&.find { |k| @mesh.verts[k].near?(p, tol) } } } }
        next found if found

        (seen[p.to_a.map { |v| (v / cell).floor }] ||= []) << i
        i
      end
    end

    def link
      @owners = {}
      @loops.each_with_index { |ls, f| ls.each { |l| l.each_with_index { |b, i| a = l[i - 1]; (@owners[a < b ? [a, b] : [b, a]] ||= []) << [f, a < b] } } }
      @sides = Array.new(count) { [] }
      @owners.each do |edge, list|
        next unless list.size == 2 && list[0][0] != list[1][0]

        (f, up), (g, down) = list
        n = @normals[f]
        m = up == down ? -@normals[g] : @normals[g]
        along = point(edge[1]) - point(edge[0])
        l = along.length
        bend = Math.atan2(n.cross(m).dot(along) / l * (up ? 1 : -1), n.dot(m)) * 180 / Math::PI
        @sides[f] << Side.new(g, edge, l, bend)
        @sides[g] << Side.new(f, edge, l, bend)
      end
    end
  end

  # Divides the faces of a mesh over pieces. Every method gives the piece of each face, from 0.
  module MeshPieces
    module_function

    # Neighbours that meet at less than `angle` stay together.
    def by_crease(graph, angle) = flood(graph) { |_, s| s.bend.abs <= angle + 1e-6 }

    # Touching faces with the same number.
    def by_number(graph, numbers) = flood(graph) { |f, s| numbers[f] == numbers[s.face] }

    # Faces that look the same way: each goes with the nearest of the directions.
    def by_direction(graph, directions)
      ways = directions.map(&:normalize)
      by_number(graph, graph.normals.map { |n| ways.each_index.max_by { |k| [n.dot(ways[k]).round(9), -k] } })
    end

    def flood(graph)
      piece = Array.new(graph.count)
      n = -1
      piece.each_index do |s|
        next if piece[s]

        piece[s] = n += 1
        queue = [s]
        queue.each do |f|
          graph.sides[f].each do |side|
            next if piece[side.face] || !yield(f, side)

            piece[side.face] = n
            queue << side.face
          end
        end
      end
      piece
    end

    # Pieces in which every face looks within `angle` of one direction. The flattest spots go first.
    def by_flatness(graph, angle)
      least = Math.cos(angle * Math::PI / 180) - 1e-9
      rough = graph.sides.map { |list| list.map { |s| s.bend.abs }.max || 0.0 }
      piece = Array.new(graph.count)
      n = -1
      graph.areas.each_index.sort_by { |f| [rough[f].round(3), -graph.areas[f], f] }.each do |s|
        next if piece[s]

        # Once with a direction that follows the faces, then with that direction fixed.
        way = graph.normals[s]
        group = [s]
        2.times do |round|
          sum = way * graph.areas[s]
          group = [s]
          seen = { s => true }
          queue = SmallestFirst.new
          grow = ->(f) { graph.sides[f].each { |e| queue.push(-way.dot(graph.normals[e.face]), e.face) unless seen[e.face] || piece[e.face] } }
          grow.(s)
          until queue.empty?
            _, f = queue.pop
            next if seen[f] || way.dot(graph.normals[f]) < least

            seen[f] = true
            group << f
            if round.zero?
              sum += graph.normals[f] * graph.areas[f]
              way = sum.normalize if sum.normalize.dot(graph.normals[s]) >= least
            end
            grow.(f)
          end
        end
        n += 1
        group.each { |f| piece[f] = n }
      end
      piece
    end

    # `count` patches of about the same size, that like to end at the sharp edges.
    def by_patches(graph, count, seeds: [], seed: 1, rounds: 12)
      step = graph.sides.each_with_index.map do |list, f|
        list.map do |s|
          m = graph.point(s.edge[0]).lerp(graph.point(s.edge[1]), 0.5)
          [s.face, (graph.centres[f].distance(m) + m.distance(graph.centres[s.face])) * (1 + (s.bend.abs / 45.0))]
        end
      end
      starts = seeds.empty? ? spread(step, count, seed) : seeds
      piece = nil
      rounds.times do
        piece = nearest(step, starts)
        middles = centre_faces(graph, piece, starts.size)
        break if middles == starts

        starts = middles
      end
      even_out(graph, nearest(step, starts))
    end

    # Faces far from each other, one after the other. Every loose part of the mesh gets one.
    def spread(step, count, seed)
      far = Array.new(step.size, Float::INFINITY)
      starts = [Rng.new(seed).below(step.size)]
      loop do
        reach(step, far, [starts[-1]])
        most = far.each_index.max_by { |f| [far[f], -f] }
        break if far[most].zero? || (starts.size >= count && far[most].finite?)

        starts << most
      end
      starts
    end

    # Lowers the distances `far` with those from some faces. The block hears which start a face goes with.
    def reach(step, far, starts)
      queue = SmallestFirst.new
      starts.each_with_index { |s, k| far[s] = 0.0; yield(s, k) if block_given?; queue.push(0.0, [s, k]) }
      until queue.empty?
        d, (f, k) = queue.pop
        next if d > far[f]

        step[f].each do |g, l|
          e = d + l
          next if e >= far[g]

          far[g] = e
          yield(g, k) if block_given?
          queue.push(e, [g, k])
        end
      end
    end

    def nearest(step, starts)
      piece = Array.new(step.size)
      reach(step, Array.new(step.size, Float::INFINITY), starts) { |f, k| piece[f] = k }
      piece
    end

    def centre_faces(graph, piece, count)
      sums = Array.new(count) { V3::O }
      areas = Array.new(count, 0.0)
      piece.each_with_index { |k, f| sums[k] += graph.centres[f] * graph.areas[f]; areas[k] += graph.areas[f] }
      best = Array.new(count)
      least = Array.new(count, Float::INFINITY)
      piece.each_with_index do |k, f|
        d = graph.centres[f].distance(areas[k].positive? ? sums[k] / areas[k] : graph.centres[f])
        best[k], least[k] = f, d if d < least[k] - 1e-9
      end
      best
    end

    # Takes teeth out of the borders: a face goes over to the piece it shares most of its outline with.
    def even_out(graph, piece)
      left = piece.tally
      4.times do
        moved = false
        piece.each_index do |f|
          shared = Hash.new(0.0)
          graph.sides[f].each { |s| shared[piece[s.face]] += s.length / (1 + (s.bend.abs / 20.0)) }
          k, l = shared.max_by { |_, v| v }
          next if k.nil? || k == piece[f] || l <= shared[piece[f]] * 1.05 || left[piece[f]] < 2

          left[piece[f]] -= 1
          left[k] += 1
          piece[f] = k
          moved = true
        end
        break unless moved
      end
      # What came loose joins the neighbours again.
      join_small(graph, by_number(graph, piece), piece)
    end

    # Loose bits next to the largest part of each wished piece.
    def join_small(graph, parts, wish)
      areas = Hash.new(0.0)
      parts.each_with_index { |k, f| areas[k] += graph.areas[f] }
      main = parts.each_with_index.map { |k, f| [wish[f], k] }.uniq.group_by(&:first).transform_values { |l| l.map(&:last).max_by { |k| [areas[k], -k] } }.values
      absorb(graph, parts, areas.keys - main)
    end

    # Pieces smaller than this share of the average join the neighbour they share the longest border with.
    def without_small(graph, piece, share)
      loop do
        areas = Hash.new(0.0)
        piece.each_with_index { |k, f| areas[k] += graph.areas[f] }
        limit = graph.areas.sum / areas.size * share
        small = areas.keys.select { |k| areas[k] < limit }.sort_by { |k| areas[k] }
        after = absorb(graph, piece, small.first([small.size / 2, 1].max))
        return after if after.uniq.size == areas.size || small.empty?

        piece = after
      end
    end

    def absorb(graph, piece, small)
      piece = piece.dup
      members = piece.each_index.group_by { |f| piece[f] }
      small.each do |k|
        shared = Hash.new(0.0)
        members[k].each { |f| graph.sides[f].each { |s| shared[piece[s.face]] += s.length / (1 + (s.bend.abs / 20.0)) if piece[s.face] != k } }
        to, = shared.max_by { |_, v| v }
        next unless to

        members[k].each { |f| piece[f] = to }
        members[to].concat(members.delete(k))
      end
      piece
    end

    # Numbers the pieces from the bottom up, going round.
    def in_order(graph, piece)
      sums = Hash.new { |h, k| h[k] = [V3::O, 0.0] }
      piece.each_with_index { |k, f| s = sums[k]; s[0] += graph.centres[f] * graph.areas[f]; s[1] += graph.areas[f] }
      mid = graph.mesh.center
      band = [graph.size / 12, 1e-9].max
      order = sums.keys.sort_by do |k|
        c = sums[k][1].positive? ? sums[k][0] / sums[k][1] : mid
        [((c.z - mid.z) / band).round, (Math.atan2(c.y - mid.y, c.x - mid.x) % (2 * Math::PI)).round(6), k]
      end
      place = order.each_with_index.to_h
      piece.map { |k| place[k] }
    end

    # On the face nearest to the middle of a piece, square to its average direction.
    def plane(graph, faces)
      area = faces.sum { |f| graph.areas[f] }
      mid = area.positive? ? faces.sum(V3::O) { |f| graph.centres[f] * graph.areas[f] } / area : graph.centres[faces[0]]
      way = faces.sum(V3::O) { |f| graph.normals[f] * graph.areas[f] }
      f = faces.min_by { |k| graph.centres[k].distance(mid) }
      Frame.from_normal(graph.centres[f], way.length < area * 1e-6 ? graph.normals[f] : way)
    end

    def meshes(mesh, piece)
      piece.each_index.group_by { |f| piece[f] }.sort.map do |_, faces|
        holes = faces.each_with_index.filter_map { |f, i| [i, mesh.holes[f]] if mesh.holes[f] }.to_h
        mesh.rebuild(mesh.verts, faces.map { |f| mesh.faces[f] }, holes).compact
      end
    end

    # Lines between the pieces: { [piece, piece] => [curves] }.
    def borders(graph, piece)
      lines = Hash.new { |h, k| h[k] = [] }
      graph.owners.each do |(a, b), list|
        ks = list.map { |f, _| piece[f] }.uniq.sort
        lines[ks] << Curve.new([graph.point(a), graph.point(b)]) if ks.size > 1
      end
      lines.sort.to_h { |k, l| [k, Curve.join(l, [graph.size * 1e-6, 0.01].min)] }
    end

    # A small number for each piece, so that pieces which touch never have the same one.
    def tints(graph, piece)
      near = Hash.new { |h, k| h[k] = {} }
      graph.sides.each_with_index { |list, f| list.each { |s| near[piece[f]][piece[s.face]] = true if piece[f] != piece[s.face] } }
      n = piece.max + 1
      out = Array.new(n)
      seen = Array.new(n) { {} } # numbers of the neighbours
      left = (0...n).sort_by { |k| [-near[k].size, k] }
      until left.empty?
        # The piece with the most different neighbours is the hardest, so it goes first.
        at = left.size > 1000 ? 0 : left.each_index.max_by { |i| [seen[left[i]].size, -i] }
        k = left.delete_at(at)
        out[k] = (0..).find { |c| !seen[k].key?(c) }
        near[k].each_key { |j| seen[j][out[k]] = true }
      end
      out
    end
  end

  # Distances over a mesh, as an ant would walk them, and the shortest ways. The distance runs on from point to
  # point like a wave. In every triangle the spot is found that the wave seems to come from, which is exact
  # while the way does not lead past a corner of the mesh.
  class MeshWalk
    FINE = 3000 # triangles: a coarser mesh is divided first

    attr_reader :verts, :tris, :far

    def initialize(mesh)
      @graph = FaceGraph.new(mesh)
      @size = @graph.size
      @faces = [] # which face each triangle is part of
      @tris = []
      ids = {}
      @verts = []
      number = ->(v) { ids[v] ||= (@verts << mesh.verts[v]).size - 1 }
      mesh.faces.each_index do |f|
        ls = @graph.loops[f]
        next if ls.empty?

        list = ls.size == 1 && ls[0].size == 3 ? ls : mesh.face_triangles(ls[0], ls.size > 1 ? ls.drop(1) : nil)
        list.each do |t|
          next if t.uniq.size < 3 || Poly.area_vector(mesh.points_of(t)).length < @size * @size * 1e-14

          @tris << t.map(&number)
          @faces << f
        end
      end
      raise CricketError, 'The mesh has no faces with an area' if @tris.empty?

      @ids = ids
      refine while @tris.size < FINE
      link
    end

    # Distance at each point of the original mesh. Points that no face uses get nil.
    def point_distances = @graph.ids.map { |v| @ids[v] && @far[@ids[v]].then { |d| d.finite? ? d : nil } }

    # Lets the wave run from these points. Gives the spots on the mesh that they start from.
    def run(points)
      n = @verts.size
      @far = Array.new(n, Float::INFINITY)
      @root = Array.new(n)          # the last corner, or start, that the way bends round
      @before = Array.new(n, 0.0)   # the distance up to there
      @starts = points.map { |p| locate(p) }
      @here = Hash.new { |h, k| h[k] = [] }
      queue = SmallestFirst.new
      @starts.each_with_index do |(t, p), k|
        @here[t] << [k, p]
        @tris[t].each do |v|
          d = @verts[v].distance(p)
          next if d >= @far[v]

          @far[v] = d
          @root[v] = -1 - k
          @before[v] = 0.0
          queue.push(d, v)
        end
      end
      until queue.empty?
        d, v = queue.pop
        next if d > @far[v]

        @around[v].each do |t|
          a, b, c = @tris[t]
          a, b, c = b, c, a if v == b
          a, b, c = c, a, b if v == c && v != a
          reach(b, a, c, queue)
          reach(c, a, b, queue)
        end
      end
      @starts.map(&:last)
    end

    # Distance at a point on triangle t.
    def at(t, p) = best_way(t, p)[0]

    # Distance in the middle of each face of the original mesh.
    def face_distances
      own = Hash.new { |h, k| h[k] = [] }
      @faces.each_with_index { |f, t| own[f] << t }
      @graph.centres.each_with_index.map do |p, f|
        next nil if own[f].empty?

        t = own[f].min_by { |k| closest(p, k)[0] }
        d = at(t, closest(p, t)[1])
        d.finite? ? d : nil
      end
    end

    # Lines at the same distance: one list of curves for each level.
    def level_lines(step)
      most = @far.select(&:finite?).max
      count = (most / step).floor
      raise CricketError, "This makes #{count} lines. Use a larger spacing" if count > 500

      tris = @tris.reject { |t| t.any? { |v| @far[v].infinite? } }
      top = tris.map { |t| t.map { |v| @far[v] }.minmax }
      (1..count).map do |k|
        d = step * k
        near = tris.each_index.select { |i| top[i][0] <= d && top[i][1] >= d }.map { |i| tris[i] }
        Section.cut_sides(@verts, near, @far.map { |v| v.finite? ? v - d : 0.0 }, V3::Z)
      end
    end

    # The shortest way from a point to the nearest start, as [points, number of the start], or nil.
    def way(point)
      t, p = locate(point)
      d, = best_way(t, p)
      return nil if d.infinite?

      strip, start = follow(t, p) || follow(t, p, true)
      return nil unless strip

      goal = @starts[start][1]
      [straighten(strip, p, goal).reverse, start]
    end

    # Leaves out points in the middle of a straight run.
    def self.straight_runs(pts)
      out = []
      pts.each do |p|
        while out.size > 1
          a, b = out.last(2)
          along = p - a
          break unless along.cross(b - a).length <= 1e-9 * along.length2 && (b - a).dot(p - b).positive?

          out.pop
        end
        out << p
      end
      out
    end

    private

    def refine
      mid = {}
      half = lambda do |a, b|
        mid[a < b ? (a * 10_000_000) + b : (b * 10_000_000) + a] ||= (@verts << @verts[a].lerp(@verts[b], 0.5)).size - 1
      end
      faces = []
      tris = []
      @tris.each_with_index do |(a, b, c), i|
        x = half.(a, b)
        y = half.(b, c)
        z = half.(c, a)
        tris.push([a, x, z], [x, b, y], [z, y, c], [y, z, x])
        4.times { faces << @faces[i] }
      end
      @tris = tris
      @faces = faces
    end

    def link
      @around = Array.new(@verts.size) { [] }
      @tris.each_with_index { |t, i| t.each { |v| @around[v] << i } }
      @x = @verts.map(&:x)
      @y = @verts.map(&:y)
      @z = @verts.map(&:z)
    end

    def distance(a, b)
      x = @x[a] - @x[b]
      y = @y[a] - @y[b]
      z = @z[a] - @z[b]
      Math.sqrt((x * x) + (y * y) + (z * z))
    end

    # Can point c be reached sooner past a, or across the line from a to b?
    def reach(c, a, b, queue)
      la = distance(a, c)
      d = @far[a] + la
      root = a
      before = @far[a]
      root = @root[a] if before == @before[a] # a lies on the bend itself
      if @far[b].finite?
        e, from = across(@far[a], @far[b], a, b, la, distance(b, c), distance(a, b))
        d, root, before = e, *(from || [c, e]) if e && e <= d
      end
      tiny = 1e-11 * @size
      # Of two ways of equal length the one that bends first is really straight for longer.
      return unless d < @far[c] - tiny || (d < @far[c] + tiny && before < @before[c] - tiny)

      @far[c] = d
      @root[c] = root
      @before[c] = before
      queue.push(d, c)
    end

    # The distance of a third point, straight across the line a b from where the wave comes from. Nothing when
    # that way does not cross the line. With the last bend, and the crossing from 0 at a to 1 at b.
    def across(da, db, a, b, la, lb, ab)
      cx = ((la * la) - (lb * lb) + (ab * ab)) / (2 * ab)
      cy = Math.sqrt([(la * la) - (cx * cx), 0.0].max)
      return straight(da, db, a, b, cx, cy, ab) unless @root[a] == @root[b]

      before = @before[a]
      da -= before
      db -= before
      sx = ((da * da) - (db * db) + (ab * ab)) / (2 * ab)
      sy = (da * da) - (sx * sx)
      return nil if sy < -1e-9 * ab * ab

      sy = sy.positive? ? Math.sqrt(sy) : 0.0
      return nil if sy + cy < 1e-12 * ab

      t = sx + ((cx - sx) * sy / (sy + cy))
      return nil if t < -1e-9 * ab || t > ab * (1 + 1e-9)

      [before + Math.hypot(cx - sx, cy + sy), [@root[a], before], (t / ab).clamp(0.0, 1.0)]
    end

    # The same where a and b were reached round different corners: as a wave with a straight front.
    def straight(da, db, a, b, cx, cy, ab)
      sine = (db - da) / ab
      return nil if sine.abs >= 1

      cosine = Math.sqrt(1 - (sine * sine))
      t = (cx - (cy * sine / cosine)) / ab
      return nil unless t.between?(0, 1)

      d = da + (cx * sine) + (cy * cosine)
      [d, nil, t]
    end

    # From a point on triangle t: [distance, :start, number], [distance, :side, a, b, part] or [distance, :corner, v].
    def best_way(t, p, not_across = nil)
      best = [Float::INFINITY]
      @here.fetch(t, []).each { |k, s| d = p.distance(s); best = [d, :start, k] if d < best[0] }
      ds = @tris[t].map { |v| @verts[v].distance(p) }
      @tris[t].each_with_index { |v, i| d = @far[v] + ds[i]; best = [d, :corner, v] if d < best[0] - 1e-12 }
      3.times do |i|
        j = (i + 1) % 3
        a = @tris[t][i]
        b = @tris[t][j]
        next if not_across == [a, b].minmax || @far[a].infinite? || @far[b].infinite?

        d, _, part = across(@far[a], @far[b], a, b, ds[i], ds[j], distance(a, b))
        best = [d, :side, a, b, part] if d && d <= best[0]
      end
      best
    end

    def beyond(t, a, b) = @around[a].find { |k| k != t && @tris[k].include?(b) }

    # The triangles on the way from a point to the start it belongs to. simple: from corner to corner only.
    def follow(t, p, simple = false)
      strip = [t]
      side = nil
      last = Float::INFINITY
      seen = {}
      loop do
        return nil if seen[[t, side, p]]

        seen[[t, side, p]] = true
        d, kind, a, b, part = best_way(t, p, side)
        kind, a = :corner, @tris[t].min_by { |v| @far[v] + @verts[v].distance(p) } if simple && kind == :side
        return [strip, a] if kind == :start
        return nil if d.infinite? || d > last + (@size * 1e-9)

        last = d
        if kind == :side
          p = @verts[a].lerp(@verts[b], part)
          n = beyond(t, a, b)
          if n
            t = n
            side = [a, b].minmax
            strip << t
            next
          end
          a = part < 0.5 ? a : b
        end
        t, p, side, start = past_corner(a, strip, simple)
        return nil unless t
        return [strip, start] if start

        last = @far[a]
      end
    end

    # From a corner on: turns round it to the triangle where the way goes on.
    def past_corner(v, strip, simple)
      best = nil
      @around[v].each do |t|
        @here.fetch(t, []).each { |k, s| d = @verts[v].distance(s); best = [d, t, nil, k] if best.nil? || d < best[0] }
        a, b = @tris[t] - [v]
        [a, b].each { |w| d = @far[w] + distance(v, w); best = [d, t, w] if @far[w] < @far[v] && (best.nil? || d < best[0] - 1e-12) }
        next if simple || @far[a].infinite? || @far[b].infinite?

        d, _, part = across(@far[a], @far[b], a, b, distance(a, v), distance(b, v), distance(a, b))
        best = [d, t, [a, b, part]] if d && (best.nil? || d <= best[0] + 1e-12)
      end
      return nil unless best

      _, t, to, start = best
      strip.concat(turn(v, strip[-1], t))
      return [t, nil, nil, start] if start
      return [t, @verts[to]] if to.is_a?(Integer)

      a, b, part = to
      n = beyond(t, a, b)
      return [t, @verts[part < 0.5 ? a : b]] unless n

      strip << n
      [n, @verts[a].lerp(@verts[b], part), [a, b].minmax]
    end

    # Triangles after `from` up to and including `to`, round corner v, the short way.
    def turn(v, from, to)
      return [] if from == to

      ways = (@tris[from] - [v]).filter_map { |w| fan(v, from, w, to) }
      ways.min_by { |l| l.sum { |t| corner(t, v) } } || []
    end

    # Goes round v, first across the line to w. nil when the mesh ends before `to`.
    def fan(v, from, w, to)
      out = []
      t = from
      @around[v].size.times do
        t = beyond(t, v, w) or return nil
        out << t
        return out if t == to

        w = (@tris[t] - [v, w])[0]
      end
      nil
    end

    def corner(t, v)
      a, b = (@tris[t] - [v]).map { |w| @verts[w] - @verts[v] }
      Math.atan2(a.cross(b).length, a.dot(b))
    end

    # The shortest line from p to q. The strip of triangles is laid flat and the line pulled tight; where it still
    # bends round a corner of the mesh, it goes round the other side of that corner if that is shorter.
    def straighten(strip, p, q)
      best = nil
      all = true # change every bend at once, for as long as that helps
      300.times do
        strip = shorten(strip, p, q)
        pts, bends, flat = pull(strip, p, q)
        length = pts.each_cons(2).sum { |a, b| a.distance(b) }
        if best.nil? || length < best[0] - (@size * 1e-10) then best = [length, pts, strip, bends, flat]
        elsif all then all = false
        else break
        end
        _, _, strip, bends, flat = best
        turns = bends.filter_map { |b| other_side(strip, flat, *b) }.sort_by { |t| -t[0] }
        break if turns.empty?

        strip = strip.dup
        last = strip.size
        (all ? turns : turns.first(1)).each do |i, j, round|
          next if j >= last

          strip[i..j] = [strip[i], *round]
          last = i
        end
      end
      tidy(best[1])
    end

    def tidy(pts) = pts.chunk_while { |a, b| a.near?(b, @size * 1e-9) }.map(&:first)

    # Drops triangles that are entered and left on the same side, and ends that already touch the point.
    def shorten(strip, p, q)
      out = []
      strip.each do |t|
        if out[-1] == t then next
        elsif out[-2] == t then out.pop
        else out << t
        end
      end
      out.shift while out.size > 1 && on_side?(p, out[0], out[1])
      out.pop while out.size > 1 && on_side?(q, out[-1], out[-2])
      out
    end

    def on_side?(p, t, n)
      a, b = (@tris[t] & @tris[n]).map { |v| @verts[v] }
      ab = b - a
      s = ((p - a).dot(ab) / ab.length2).clamp(0.0, 1.0)
      p.near?(a + (ab * s), @size * 1e-9)
    end

    # [points on the mesh, bends, corners of the strip laid flat]
    def pull(strip, p, q)
      at = lay(strip)
      start = place(p, strip[0], at[0])
      goal = place(q, strip[-1], at[-1])
      gates = strip.each_cons(2).with_index.map do |(t, n), i|
        a, b = @tris[t] & @tris[n]
        c = (@tris[t] - [a, b])[0]
        pa, pb, pc = at[i].values_at(a, b, c)
        turn2(pc, pa, pb).positive? ? [b, a, pb, pa] : [a, b, pa, pb] # left, right as seen from behind
      end
      path = string(start, goal, gates)
      line = path.map(&:first)
      # Where the line crosses each gate.
      pts = [p]
      k = 0
      gates.each_with_index do |(l, r, pl, pr), i|
        k += 1 while k < path.size - 2 && path[k + 1][1] <= i
        a = line[k]
        b = line[k + 1]
        dx = b[0] - a[0]
        dy = b[1] - a[1]
        sl = (dx * (pl[1] - a[1])) - (dy * (pl[0] - a[0]))
        sr = (dx * (pr[1] - a[1])) - (dy * (pr[0] - a[0]))
        s = (sl - sr).abs < 1e-300 ? 0.0 : (sl / (sl - sr)).clamp(0.0, 1.0)
        pts << @verts[l].lerp(@verts[r], s)
      end
      bends = path[1...-1].each_with_index.map { |(at_, gate, v), i| [v, gate, [at_[0] - line[i][0], at_[1] - line[i][1]], [line[i + 2][0] - at_[0], line[i + 2][1] - at_[1]]] }
      [pts << q, bends, at]
    end

    def turn2(a, b, c) = ((b[0] - a[0]) * (c[1] - a[1])) - ((b[1] - a[1]) * (c[0] - a[0]))

    def lay(strip)
      a, b, c = @tris[strip[0]]
      ab = distance(a, b)
      at = [{ a => [0.0, 0.0], b => [ab, 0.0], c => third([0.0, 0.0], [ab, 0.0], distance(a, c), distance(b, c), 1) }]
      strip.each_cons(2) do |t, n|
        a, b = @tris[t] & @tris[n]
        old = (@tris[t] - [a, b])[0]
        new = (@tris[n] - [a, b])[0]
        pa, pb, po = at[-1].values_at(a, b, old)
        at << { a => pa, b => pb, new => third(pa, pb, distance(a, new), distance(b, new), turn2(pa, pb, po).positive? ? -1 : 1) }
      end
      at
    end

    # The point at distances la and lb of a and b, on one side of the line.
    def third(a, b, la, lb, side)
      dx = b[0] - a[0]
      dy = b[1] - a[1]
      ab = Math.hypot(dx, dy)
      x = ((la * la) - (lb * lb) + (ab * ab)) / (2 * ab)
      y = Math.sqrt([(la * la) - (x * x), 0.0].max) * side
      [a[0] + (((dx * x) - (dy * y)) / ab), a[1] + (((dy * x) + (dx * y)) / ab)]
    end

    # A point of triangle t as it lies flat.
    def place(p, t, at)
      a, b, c = @tris[t]
      pa, pb, pc = @verts.values_at(a, b, c)
      n = (pb - pa).cross(pc - pa)
      l = n.length2
      u = (pc - pb).cross(p - pb).dot(n) / l
      v = (pa - pc).cross(p - pc).dot(n) / l
      w = 1 - u - v
      [0, 1].map { |k| (at[a][k] * u) + (at[b][k] * v) + (at[c][k] * w) }
    end

    # Pulls a string tight through the gates: [[x, y], gate, corner] for each bend, with the ends.
    def string(start, goal, gates)
      path = [[start, -1, nil]]
      apex = start
      left = right = nil
      li = ri = 0
      i = 0
      all = gates + [[nil, nil, goal, goal]]
      while i < all.size
        l, r, pl, pr = all[i]
        if right.nil? || turn2(apex, right[0], pr) >= 0
          if right.nil? || left.nil? || turn2(apex, left[0], pr) <= 0 || right[0] == apex
            right = [pr, r]
            ri = i
          else
            path << [left[0], li, left[1]]
            apex = left[0]
            i = li + 1
            left = right = nil
            next
          end
        end
        if left.nil? || turn2(apex, left[0], pl) <= 0
          if left.nil? || right.nil? || turn2(apex, right[0], pl) >= 0 || left[0] == apex
            left = [pl, l]
            li = i
          else
            path << [right[0], ri, right[1]]
            apex = right[0]
            i = ri + 1
            left = right = nil
            next
          end
        end
        i += 1
      end
      path << [goal, all.size, nil]
    end

    # Part i..j of the strip goes round corner v. Gives i, j and the triangles after i on the other side, if that is shorter.
    def other_side(strip, flat, v, gate, into, out)
      i = j = gate
      i -= 1 while i.positive? && @tris[strip[i - 1]].include?(v)
      j += 1 while j < strip.size - 1 && @tris[strip[j + 1]].include?(v)
      return nil if i == j

      inner = (i..j).sum { |k| corner(strip[k], v) }
      all = @around[v].sum { |t| corner(t, v) }
      # Angle between the line and the outer sides of the first and last triangle round v.
      w = (@tris[strip[i]] - [v]).find { |x| !@tris[strip[i + 1]].include?(x) }
      u = (@tris[strip[j]] - [v]).find { |x| !@tris[strip[j - 1]].include?(x) }
      c = flat[i][v]
      d = flat[j][v]
      first = angle([-into[0], -into[1]], [flat[i][w][0] - c[0], flat[i][w][1] - c[1]])
      last = angle(out, [flat[j][u][0] - d[0], flat[j][u][1] - d[1]])
      return nil if all - (inner - first - last) >= Math::PI - 1e-7

      round = fan(v, strip[i], w, strip[j])
      round && [i, j, round]
    end

    def angle(a, b) = Math.atan2(((a[0] * b[1]) - (a[1] * b[0])).abs, (a[0] * b[0]) + (a[1] * b[1]))

    # The nearest place on the mesh: [triangle, point].
    def locate(p)
      @middles ||= @tris.map { |t| Poly.average(@verts.values_at(*t)) }
      @radii ||= @tris.each_with_index.map { |t, i| t.map { |v| @verts[v].distance(@middles[i]) }.max }
      best = [Float::INFINITY]
      near = @middles.each_with_index.map { |m, i| m.distance(p) - @radii[i] }
      s = near.each_index.min_by { |i| near[i] }
      [s, *near.each_index].each do |i|
        next if near[i] >= best[0]

        d, q = closest(p, i)
        best = [d, i, q] if d < best[0]
      end
      best.drop(1)
    end

    # Nearest point of triangle i: [distance, point].
    def closest(p, i)
      a, b, c = @verts.values_at(*@tris[i])
      n = (b - a).cross(c - a)
      q = p - (n * ((p - a).dot(n) / n.length2))
      return [q.distance(p), q] if [[a, b], [b, c], [c, a]].all? { |u, v| (v - u).cross(q - u).dot(n) >= 0 }

      [[a, b], [b, c], [c, a]].map { |u, v| w = u + ((v - u) * ((p - u).dot(v - u) / (v - u).length2).clamp(0.0, 1.0)); [w.distance(p), w] }.min_by(&:first)
    end
  end

  # Unfolds any mesh into flat pieces that do not overlap, with numbers on the cuts and tabs to glue. The folds that
  # stay form trees over the faces. Several trees are grown, and pieces that fit are joined again; the fewest pieces win.
  class PaperModel
    MOST = 4000
    WORK = 2500 # faces times tries

    # faces: { face => { point number => [x, y] } }. tabs: { edge => [face, outline] }
    Piece = Struct.new(:faces, :cells, :box, :tabs)
    # outline and holes: [[x, y], ...]. mountain, valley: lines. marks: [number, middle, direction, height] of the cuts.
    # flat: outlines of the faces, in the order of `from`: the face of the mesh each one came from.
    Sheet = Struct.new(:outline, :holes, :mountain, :valley, :marks, :points, :flat, :from, :spot, :place, :width, :height, keyword_init: true)

    attr_reader :notes

    # groups: a number for each face; faces with different numbers are cut apart. split: folds sharper than this
    # are cut. longest: largest size of a piece, 0 = any. tab: height of the tabs. room: rather makes more pieces
    # than a slit too narrow for a tab.
    def initialize(mesh, groups: [], split: 180.0, longest: 0.0, tab: 0.0, room: true)
      @graph = FaceGraph.new(mesh)
      @size = @graph.size
      @groups = groups
      @split = split
      @longest = longest
      @tab = tab
      @wide = room
      @room = room && tab.positive?
      @notes = []
      prepare(mesh)
    end

    def run(text: 0.0, fold: 1.0)
      pieces = best_pieces
      @joined = pieces.map { |q| joined(q) }
      number(pieces)
      @tabs = @tab.positive? ? tabs(pieces) : {}
      pieces.each_with_index.map { |q, k| sheet(q, k, text, fold) }
    end

    def report(sheets)
      [Fabrication.count(sheets.size, 'piece'), Fabrication.count(@numbers.size, 'cut') + ' to join', Fabrication.count(@tabs.size, 'tab'),
       "#{sheets.sum { |s| s.mountain.size }} mountain and #{sheets.sum { |s| s.valley.size }} valley folds"].join(', ')
    end

    def self.dashes(curve, length)
      a, b = curve.points
      n = [(a.distance(b) / length).ceil | 1, 401].min # odd: starts and ends with a dash
      (0...n).step(2).map { |k| Curve.new([a.lerp(b, k / n.to_f), a.lerp(b, (k + 1) / n.to_f)]) }
    end

    # 6 and 9 look the same upside down.
    def self.unmixed(number) = number.to_s.match?(/\A[0689]*[69][0689]*\z/) ? "#{number}." : number.to_s

    private

    # Faces as single loops that lie flat; the others are divided into triangles.
    def prepare(mesh)
      @faces = []
      @from = []
      @graph.loops.each_with_index do |ls, f|
        next if ls.empty?

        pts = mesh.points_of(ls[0])
        parts = ls.size == 1 && (pts.size == 3 || Poly.flat?(pts, [0.01, @size * 1e-5].min)) ? ls : mesh.face_triangles(ls[0], ls.size > 1 ? ls.drop(1) : nil)
        parts.each do |l|
          next if l.uniq.size < 3 || Poly.area_vector(mesh.points_of(l)).length < @size * @size * 1e-14

          @faces << l
          @from << f
        end
      end
      raise CricketError, 'There is nothing to unfold' if @faces.empty?
      raise CricketError, "This shape has #{@faces.size} faces. Unfold at most #{MOST}, or use Simplify mesh first" if @faces.size > MOST

      @mesh = mesh
      link
      turn_round
      measure
    end

    def link
      @owners = {}
      @faces.each_with_index { |l, f| l.each_with_index { |b, i| a = l[i - 1]; (@owners[a < b ? [a, b] : [b, a]] ||= []) << f } }
      @next = Array.new(@faces.size) { [] }
      crowded = 0
      @owners.each do |e, list|
        next if list.size == 1
        next crowded += 1 if list.size > 2 || list[0] == list[1]

        @next[list[0]] << [list[1], e]
        @next[list[1]] << [list[0], e]
      end
      @notes << "#{Fabrication.count(crowded, 'edge')} where more than two faces meet #{crowded == 1 ? 'is' : 'are'} cut without a number" if crowded.positive?
    end

    def ahead?(f, edge)
      l = @faces[f]
      i = l.index(edge[0])
      l[(i + 1) % l.size] == edge[1]
    end

    # Makes neighbours look the same way, so that no face lies down as its mirror image.
    def turn_round
      flip = Array.new(@faces.size)
      @faces.each_index do |s|
        next unless flip[s].nil?

        flip[s] = false
        group = [s]
        group.each do |f|
          @next[f].each do |g, e|
            next unless flip[g].nil?

            flip[g] = ahead?(f, e) == ahead?(g, e) ? !flip[f] : flip[f]
            group << g
          end
        end
        group.each { |f| flip[f] = !flip[f] } if group.count { |f| flip[f] } * 2 > group.size
      end
      @faces.each_index { |f| @faces[f] = @faces[f].reverse if flip[f] }
    end

    def measure
      @normals = @faces.map { |l| Poly.area_vector(@mesh.points_of(l)) }
      @areas = @normals.map(&:length)
      @normals.map!(&:normalize)
      @flat = @faces.map do |l|
        pts = @mesh.points_of(l)
        k = (0...pts.size).max_by { |i| pts[i].distance(pts[i - 1]) }
        fr = Frame.new(pts[0], pts[k] - pts[k - 1], Poly.area_vector(pts).cross(pts[k] - pts[k - 1]))
        [fr, l.zip(Poly.to_2d(pts, fr)).to_h]
      end
      # Hollow faces are divided for the overlap test only.
      @convex = @faces.each_index.map do |f|
        l = @faces[f]
        at = @flat[f][1]
        pts = l.map { |v| at[v] }
        next [l] if pts.each_index.all? { |i| Tilings.turn(pts[i - 2], pts[i - 1], pts[i]) >= -1e-9 * @areas[f] }

        Triangulate.polygon(pts).map { |t| t.map { |i| l[i] } }
      end
      @lengths = @owners.keys.to_h { |e| [e, @mesh.verts[e[0]].distance(@mesh.verts[e[1]])] }
      @bends = @owners.to_h do |e, list|
        next [e, 0.0] unless list.size == 2

        up = ahead?(list[0], e)
        along = @mesh.verts[e[1]] - @mesh.verts[e[0]]
        n, m = @normals.values_at(*list)
        [e, Math.atan2(n.cross(m).dot(along) / @lengths[e] * (up ? 1 : -1), n.dot(m)) * 180 / Math::PI]
      end
      @side = @lengths.values.sum / @lengths.size
      @slack = [@side * 5e-4, 0.05].min
      @cell = @side * 2
    end

    # ---- choosing the folds ----------------------------------------------------------------

    # Each group of faces that hangs together is tried in several ways, until it fits in one piece.
    def best_pieces
      long = @lengths.values.max
      # Flat folds first; long strips; long edges first; round patches.
      ways = [->(e, _) { @bends[e].abs.round(1) + 1 - (@lengths[e] / long) }, ->(e, d) { (@bends[e].abs / 90) - (@lengths[e] / long) - d },
              ->(e, _) { (@bends[e].abs / 720) - (@lengths[e] / long) }, ->(e, d) { d - (@lengths[e] / long) }]
      tries = (WORK / @faces.size).clamp(1, 24)
      parts.flat_map do |faces|
        rng = Rng.new(faces.size)
        best = nil
        tries.times do |k|
          list = without_crumbs(together(grow(ways[k] || by_chance(rng), k < 4 ? faces : faces.rotate(rng.below(faces.size)))))
          score = [list.size, cut_length(list).round(3)]
          best = [score, list] if best.nil? || (score <=> best[0]).negative?
          break if list.size == 1
        end
        best[1]
      end
    end

    def by_chance(rng)
      luck = Hash.new { |h, e| h[e] = rng.float }
      ->(e, _) { luck[e] + (@bends[e].abs / 90) }
    end

    # Groups of faces that hang together by edges that may fold, each with its largest face first.
    def parts
      seen = Array.new(@faces.size)
      @faces.each_index.sort_by { |f| [-@areas[f].round(6), f] }.filter_map do |s|
        next if seen[s]

        seen[s] = true
        queue = [s]
        queue.each { |f| @next[f].each { |g, e| (seen[g] = true) && queue << g if !seen[g] && folds?(e) } }
        queue
      end
    end

    # May the paper stay whole along this edge?
    def folds?(edge)
      f, g = @owners[edge]
      @bends[edge].abs <= @split + 1e-6 && @groups[@from[f]] == @groups[@from[g]]
    end

    def cut_length(pieces) = pieces.sum { |q| joined(q).each_key.sum { |e| -@lengths[e] } }

    # Lays every face down next to one that already lies, the best rank first. A face that would land on
    # another one waits for a different neighbour, or starts a new piece.
    def grow(rank, faces)
      placed = Array.new(@faces.size)
      pieces = []
      faces.each do |s|
        next if placed[s]

        piece = Piece.new({}, {}, nil, {})
        depth = { s => 0 }
        unless add(piece, [[s, @flat[s][1]]])
          size = Fabrication.box_of(@flat[s][1].values).then { |x0, x1, y0, y1| [x1 - x0, y1 - y0].max }
          raise CricketError, "One face is already #{size.ceil} mm. Make Largest piece larger, or divide the mesh first"
        end
        placed[s] = true
        queue = SmallestFirst.new
        order = 0
        push = lambda do |f|
          @next[f].each { |g, e| queue.push(rank.(e, depth[f]) + ((order += 1) * 1e-9), [f, g, e]) if !placed[g] && folds?(e) }
        end
        push.(s)
        until queue.empty?
          _, (f, g, e) = queue.pop
          next if placed[g]

          at = move(@flat[g][1], *hinge(piece.faces[f], @flat[g][1], e))
          next unless add(piece, [[g, at]])

          placed[g] = true
          depth[g] = depth[f] + 1
          push.(g)
        end
        pieces << piece
      end
      pieces
    end

    # A loose piece of one or two faces is worse than a cut without a tab.
    def without_crumbs(pieces)
      return pieces unless @room

      @room = false
      together(pieces, 2)
    ensure
      @room = @tab.positive? && @wide
    end

    # Joins whole pieces of at most `most` faces along a cut wherever there is room, small ones first.
    def together(pieces, most = @faces.size)
      home = {}
      pieces.each { |q| q.faces.each_key { |f| home[f] = q } }
      queue = pieces.select { |q| q.faces.size <= most }.sort_by { |q| q.faces.size }
      while (small = queue.shift)
        ways = small.faces.keys.flat_map { |f| @next[f].filter_map { |g, e| [f, g, e] if !home[g].equal?(small) && folds?(e) } }
        ways.sort_by { |_, _, e| [@bends[e].abs.round, -@lengths[e], e] }.first(24).each do |f, g, e|
          large = home[g]
          t = hinge(large.faces[g], small.faces[f], e)
          moved = small.faces.map { |k, at| [k, move(at, *t)] }
          tabs = small.tabs.transform_values { |k, shape| [k, shape.map { |x, y| [(x * t[0]) - (y * t[1]) + t[2], (x * t[1]) + (y * t[0]) + t[3]] }] }
          next unless add(large, moved, tabs)

          moved.each { |k, _| home[k] = large }
          small.faces.clear
          queue << large if large.faces.size <= most && queue.none? { |q| q.equal?(large) }
          break
        end
      end
      pieces.reject { |q| q.faces.empty? }
    end

    # The move (cos, sin, x, y) that brings edge e of `from` onto the same edge of `to`.
    def hinge(to, from, e)
      ax, ay = to[e[0]]
      bx, by = to[e[1]]
      px, py = from[e[0]]
      qx, qy = from[e[1]]
      ux = bx - ax
      uy = by - ay
      vx = qx - px
      vy = qy - py
      l = Math.hypot(ux, uy) * Math.hypot(vx, vy)
      c = ((ux * vx) + (uy * vy)) / l
      s = ((uy * vx) - (ux * vy)) / l
      mx = (px + qx) / 2
      my = (py + qy) / 2
      [c, s, ((ax + bx) / 2) - ((mx * c) - (my * s)), ((ay + by) / 2) - ((mx * s) + (my * c))]
    end

    def move(at, c, s, tx, ty) = at.transform_values { |x, y| [(x * c) - (y * s) + tx, (x * s) + (y * c) + ty] }

    def cells_of(box, cell = @cell)
      i0, i1, j0, j1 = box.map { |v| (v / cell).floor }
      return nil if (i1 - i0 + 1) * (j1 - j0 + 1) > 400

      (i0..i1).flat_map { |i| (j0..j1).map { |j| (i * 1_000_003) + j } }
    end

    # Lays faces and their tabs down, if they fit. Every slit that this makes must have room for a tab.
    def add(piece, faces, tabs = {})
      tiny = 1e-6 * @side
      return false unless fits?(piece, faces) && tabs.each_value.all? { |_, shape| free?(piece, shape, tiny) }

      box = piece.box
      log = []
      faces.each do |f, at|
        piece.faces[f] = at
        piece.box = wider(piece.box, Fabrication.box_of(at.values))
        @convex[f].each { |l| put(piece, l.map { |v| at[v] }, log) }
      end
      tabs.each_value { |_, shape| put(piece, shape, log) }
      found = tabs
      if @room
        found = tabs.dup
        fits = faces.all? do |f, _|
          @next[f].all? do |g, e|
            next true if piece.faces[g].nil? || found[e] || piece.tabs[e] || whole?(piece, f, g, e)
            next true if (slits(piece, f, g, e).values.max || 0).between?(1e-9, 0.09) # so narrow that it closes by itself
            next false unless (found[e] = tab_for(e, piece, piece))

            put(piece, found[e][1], log)
          end
        end
        unless fits
          log.each { |k| piece.cells[k].pop }
          faces.each { |f, _| piece.faces.delete(f) }
          piece.box = box
          return false
        end
      end
      piece.tabs.merge!(found)
      true
    end

    def put(piece, shape, log = [])
      box = Fabrication.box_of(shape)
      (cells_of(box) || [:wide]).each { |k| (piece.cells[k] ||= []) << [shape, box]; log << k }
    end

    # Do both faces lie against each other on the paper?
    def whole?(piece, f, g, e)
      near = [0.02, @size * 1e-5].min
      p = piece.faces[f]
      q = piece.faces[g]
      e.all? { |v| Math.hypot(p[v][0] - q[v][0], p[v][1] - q[v][1]) <= near }
    end

    def wider(a, b) = a ? [[a[0], b[0]].min, [a[1], b[1]].max, [a[2], b[2]].min, [a[3], b[3]].max] : b

    def fits?(piece, faces)
      if @longest.positive?
        b = faces.reduce(piece.box) { |box, (_, at)| wider(box, Fabrication.box_of(at.values)) }
        return false if b[1] - b[0] > @longest || b[3] - b[2] > @longest
      end
      faces.all? { |f, at| @convex[f].all? { |l| free?(piece, l.map { |v| at[v] }, @slack) } }
    end

    def free?(piece, shape, slack)
      box = Fabrication.box_of(shape)
      hit = ->((other, o)) { o[0] < box[1] && o[1] > box[0] && o[2] < box[3] && o[3] > box[2] && overlap?(shape, other, slack) }
      return false if piece.cells[:wide]&.any?(&hit)

      keys = cells_of(box) || piece.cells.keys
      keys.none? { |k| piece.cells[k]&.any?(&hit) }
    end

    # Do two convex shapes share more than a strip `slack` wide?
    def overlap?(p, q, slack)
      [[p, q], [q, p]].each do |s, o|
        s.each_with_index do |(bx, by), i|
          ax, ay = s[i - 1]
          l = Math.hypot(bx - ax, by - ay)
          next if l < 1e-12

          nx = (by - ay) / l
          ny = (ax - bx) / l
          edge = (ax * nx) + (ay * ny) # the shape lies below this
          return false if o.map { |x, y| (x * nx) + (y * ny) }.min >= edge - slack
        end
      end
      true
    end

    # ---- finishing ----------------------------------------------------------------------------

    # Edges that stay whole.
    def joined(piece)
      piece.faces.each_key.with_object({}) do |f, out|
        @next[f].each { |g, e| out[e] = true if g > f && piece.faces[g] && @groups[@from[f]] == @groups[@from[g]] && whole?(piece, f, g, e) }
      end
    end

    # The same number for both sides of every cut.
    def number(pieces)
      whole = @joined.reduce({}) { |a, b| a.merge(b) }
      @numbers = {}
      pieces.each do |q|
        q.faces.each_key do |f|
          @next[f].each { |_, e| @numbers[e] ||= @numbers.size + 1 unless whole.key?(e) }
        end
      end
    end

    # Tabs { [face, edge] => [corner, corner] } for all cuts, those kept while laying and the others.
    def tabs(pieces)
      home = {}
      pieces.each { |q| q.faces.each_key { |f| home[f] = q } }
      out = {}
      @numbers.each_key do |e|
        q, r = @owners[e].map { |f| home[f] }
        f, shape = q.tabs[e]
        unless f
          f, shape = tab_for(e, q, r)
          next unless f

          put(home[f], shape)
        end
        out[[f, e]] = shape[1, 2]
      end
      none = @numbers.size - out.size
      @notes << "#{Fabrication.count(none, 'cut')} #{none == 1 ? 'has' : 'have'} no room for a tab" if none.positive?
      out
    end

    # A tab for one of the two sides of a cut, where there is most room: [face, outline].
    def tab_for(edge, piece, other)
      f, g = @owners[edge]
      slits = piece.equal?(other) ? slits(piece, f, g, edge) : {}
      best = nil
      [[f, g, piece], [g, f, other]].each do |a, b, home|
        [1, 0.7, 0.45].each do |k|
          shape = tab(home.faces[a], a, b, edge, @tab * k, slits)
          next unless shape && free?(home, shape, 1e-6 * @side)

          best = [a, shape] if best.nil? || height_of(shape) > height_of(best[1]) * 1.01
          break
        end
      end
      best
    end

    # Angle of the slit at each end of a cut where both sides still touch: { point number => radians }.
    def slits(piece, f, g, edge)
      p = piece.faces[f]
      q = piece.faces[g]
      edge.each_with_object({}) do |v, out|
        w = edge.find { |k| k != v }
        next if Math.hypot(p[v][0] - q[v][0], p[v][1] - q[v][1]) > @side * 1e-3

        ux = p[w][0] - p[v][0]
        uy = p[w][1] - p[v][1]
        vx = q[w][0] - q[v][0]
        vy = q[w][1] - q[v][1]
        out[v] = Math.atan2(((ux * vy) - (uy * vx)).abs, (ux * vx) + (uy * vy))
      end
    end

    def height_of(shape) = Poly.distance_2d([shape[0], shape[3]], *shape[1])

    # A tab on face f that hides behind face g once it is glued. Runs anticlockwise with the face on its left.
    def tab(at, f, g, edge, height, slits)
      a, b = ahead?(f, edge) ? edge : edge.reverse
      ax, ay = at[a]
      bx, by = at[b]
      l = Math.hypot(bx - ax, by - ay)
      ux = (bx - ax) / l
      uy = (by - ay) / l
      cots = [a, b].map { |v| 1 / Math.tan([corner(g, v) - 0.05, Math::PI / 4, (slits[v] || 9) * 0.9].min.clamp(0.02, 1.5)) }
      h = [height, l * 0.8 / cots.sum].min
      return nil if h < height * 0.15 && h < l * 0.08

      # Outwards is to the right of the edge.
      p = [ax + (uy * h) + (ux * h * cots[0]), ay - (ux * h) + (uy * h * cots[0])]
      q = [bx + (uy * h) - (ux * h * cots[1]), by - (ux * h) - (uy * h * cots[1])]
      [[ax, ay], p, q, [bx, by]]
    end

    def corner(f, v)
      l = @faces[f]
      i = l.index(v)
      at = @flat[f][1]
      x, y = at[v]
      p = at[l[i - 1]]
      q = at[l[(i + 1) % l.size]]
      (Math.atan2(p[1] - y, p[0] - x) - Math.atan2(q[1] - y, q[0] - x)) % (2 * Math::PI)
    end

    def sheet(piece, k, text, fold)
      whole = @joined[k]
      root = {}
      find = ->(v) { v = root[v] while root[v]; v }
      whole.each_key do |e|
        f, g = @owners[e]
        e.each { |v| a = find.([f, v]); b = find.([g, v]); root[b] = a if a != b }
      end
      ids = {}
      at = []
      id = ->(f, v) { r = find.([f, v]); ids[r] ||= (at << piece.faces[r[0]][r[1]]).size - 1 }
      rim = []
      extra = {}
      marks = []
      lines = { true => [], false => [] }
      piece.faces.each_key do |f|
        @faces[f].each_with_index do |b, i|
          a = @faces[f][i - 1]
          e = [a, b].minmax
          p = piece.faces[f][a]
          q = piece.faces[f][b]
          if whole.key?(e)
            lines[@bends[e].positive?] << [p, q] if @owners[e][0] == f && @bends[e].abs >= fold
            next
          end
          rim << [id.(f, a), id.(f, b)]
          marks << [@numbers[e], *mark(piece, f, p, q, @numbers[e], text)] if @numbers[e] && text.positive?
          next unless (t = @tabs[[f, e]])

          extra[rim[-1]] = t
          lines[@bends[e] >= 0] << [p, q]
        end
      end
      loops = Fabrication.loops(rim, at).map { |l| l.each_index.flat_map { |i| [at[l[i]], *extra[[l[i], l[(i + 1) % l.size]]]] } }
      loops = loops.sort_by { |l| -Poly.area_2d(l) }
      flat = piece.faces.map { |f, _| @faces[f].map { |v| id.(f, v) } }
      square_up(Sheet.new(outline: loops[0], holes: loops.drop(1), mountain: lines[true], valley: lines[false], marks: marks,
                          points: at, flat: flat, from: piece.faces.keys.map { |f| @from[f] }), piece)
    end

    # Middle, direction and height of a number that stays inside its own part of the face.
    def mark(piece, f, p, q, number, height)
      l = Math.hypot(q[0] - p[0], q[1] - p[1])
      shape = @convex[f].find { |c| c.map { |v| piece.faces[f][v] }.then { |s| s.include?(p) && s.include?(q) } } || @convex[f][0]
      m = Poly.centroid_2d(shape.map { |v| piece.faces[f][v] })
      deep = Poly.distance_2d([p, q], *m)
      wide = (number.to_s.size * 0.95) + 0.2 # for a height of 1
      h = [height, l * 0.85 / (wide + (1.6 * l / deep))].min
      s = 0.8 * h / deep
      mid = [(p[0] + q[0]) / 2, (p[1] + q[1]) / 2]
      [[mid[0] + ((m[0] - mid[0]) * s), mid[1] + ((m[1] - mid[1]) * s)], [(q[0] - p[0]) / l, (q[1] - p[1]) / l], h]
    end

    # Turns the piece so that it fits the smallest box, with a corner of that box at 0, 0.
    def square_up(sheet, piece)
      a = Fabrication.best_turn(sheet.outline)
      a = 0.0 if @longest.positive? && Fabrication.box_of(sheet.points.map { |x, y| [(x * Math.cos(a)) - (y * Math.sin(a)), (x * Math.sin(a)) + (y * Math.cos(a))] })
                                                  .then { |x0, x1, y0, y1| [x1 - x0, y1 - y0].max > @longest }
      c = Math.cos(a)
      s = Math.sin(a)
      x0, _, y0, = Fabrication.box_of(sheet.outline.map { |x, y| [(x * c) - (y * s), (x * s) + (y * c)] })
      put = ->((x, y)) { [(x * c) - (y * s) - x0, (x * s) + (y * c) - y0] }
      %i[outline points].each { |k| sheet[k] = sheet[k].map(&put) }
      %i[holes mountain valley].each { |k| sheet[k] = sheet[k].map { |l| l.map(&put) } }
      sheet.outline = Poly.clean_2d(sheet.outline, [1e-3, @size * 1e-6].min)
      sheet.holes = sheet.holes.map { |h| Poly.clean_2d(h, [1e-3, @size * 1e-6].min) }.select { |h| h.size > 2 }
      sheet.marks.each { |m| x, y = m[2]; m[1] = put.(m[1]); m[2] = [(x * c) - (y * s), (x * s) + (y * c)] }
      _, sheet.width, _, sheet.height = Fabrication.box_of(sheet.outline)
      # The label of the piece goes on a large face with few cuts, so that it stays clear of their numbers.
      f = piece.faces.keys.max_by { |k| [@areas[k] / (1 + (2 * @faces[k].each_with_index.count { |b, i| @numbers.key?([@faces[k][i - 1], b].minmax) })), -k] }
      fr, local = @flat[f]
      m = Poly.centroid_2d(@faces[f].map { |v| local[v] })
      e = @faces[f].first(2)
      cs, sn, tx, ty = hinge(piece.faces[f], local, e)
      sheet.spot = put.([(m[0] * cs) - (m[1] * sn) + tx, (m[0] * sn) + (m[1] * cs) + ty])
      # Paper x on the real face.
      ux = (c * cs) - (s * sn)
      uy = -((s * cs) + (c * sn))
      sheet.place = Frame.new(fr.point(*m), (fr.x * ux) + (fr.y * uy), fr.z.cross((fr.x * ux) + (fr.y * uy)))
      sheet
    end
  end

  # Swaps the faces and the corners of a mesh: every corner becomes a face with its corners in the middles of the old faces.
  module MeshDual
    module_function

    def run(mesh)
      graph = FaceGraph.new(mesh)
      raise CricketError, 'More than two faces meet at an edge. Use a mesh without such edges' if graph.owners.any? { |_, l| l.size > 2 }

      verts = graph.centres.dup
      around = Hash.new { |h, k| h[k] = {} }
      graph.loops.each_with_index { |ls, f| ls.each { |l| l.each_with_index { |v, i| around[v][l[(i + 1) % l.size]] = [f, l[i - 1]] } } }
      rim = {}
      middle = ->(a, b) { rim[[a, b].minmax] ||= (verts << graph.point(a).lerp(graph.point(b), 0.5)).size - 1 }
      faces = around.filter_map do |v, ways|
        start = (ways.keys - ways.values.map(&:last))[0]
        w = start || ways.keys[0]
        ring = start ? [(verts << graph.point(v)).size - 1, middle.(v, start)] : []
        ways.size.times do
          f, w2 = ways[w] || break
          ring << f
          w = w2
        end
        ring << middle.(v, w) if start
        ring if ring.uniq.size > 2
      end
      mesh.rebuild(verts, faces).compact
    end
  end
end
