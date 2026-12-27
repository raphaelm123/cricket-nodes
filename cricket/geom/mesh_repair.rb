# frozen_string_literal: true

require_relative 'mesh_tools'
require_relative 'clearance'

module Cricket
  # Makes a sound mesh of a damaged one: joins points, takes out faces that are double or have no area, closes cracks and
  # holes, and turns all faces the right way. A mesh that needs nothing comes back as it is.
  class MeshRepair
    LIMIT = 15.0   # seconds; the evaluator cannot stop a node half-way
    THIN = 1e-3    # mm; SketchUp cannot hold a face as thin as this
    LONGEST = 1000 # corners of a hole
    BENT = 60      # corners of a hole that is not flat, for the best way to fill it; more are filled as seen from above
    MANY = 3000    # holes

    # rims: outlines of what is still open. too_large: sizes of the holes left open for that. odd: number of holes that could not be filled.
    Result = Struct.new(:mesh, :closed, :notes, :rims, :too_large, :odd, keyword_init: true)

    # An open outline, in the direction its filling has to run. part: number of the piece it belongs to.
    Rim = Struct.new(:ids, :pts, :part, :normal, :size, :flat, :box, :inside, :depth)

    def initialize(mesh, tolerance: 0.01, hole: 100.0)
      raise CricketError, 'The mesh has no faces' if mesh.faces.empty?
      raise CricketError, 'The mesh has points that are not real numbers' unless mesh.verts.all?(&:finite?)

      MeshTools.check_size(mesh.triangles.size)
      @given = mesh
      @tol = tolerance.to_f
      @hole = hole.to_f
      @count = Hash.new(0)
      @too_large = []
      @turned = {}
    end

    def run
      was = @given.closed?
      thin = was ? 1e-6 : @tol.clamp(1e-9, THIN)
      if was && (0...@given.faces.size).none? { |f| thin?(@given.points_of(@given.faces[f]), thin) }
        read(@given)
        drop_double_pieces
      else
        join_points
        2.times do
          drop_thin(thin)
          drop_double
          close_cracks
        end
        turn_alike
        fill_holes if @hole.positive?
      end
      turn_out
      @count[:turned] = @turned.size
      made = SAID.each_key.any? { |k| @count[k].positive? } ? build : @given
      closed = made.closed?
      made, closed = untangle(made) unless closed
      if was && !closed
        # Never worse than it was.
        made = @given
        closed = true
        @count.clear
        @too_large.clear
      end
      report(made, closed)
    end

    private

    # faces: for each face its outlines, the outside first.
    def read(mesh)
      @verts = mesh.verts.dup
      @faces = Array.new(mesh.faces.size) { |i| mesh.loops(i) }
    end

    def build
      faces = @faces.map(&:first)
      holes = @faces.each_with_index.filter_map { |ls, i| [i, ls[1..]] if ls.size > 1 }.to_h
      @given.rebuild(@verts, faces, holes).compact.flatten_faces
    end

    def pts(loop_) = loop_.map { |i| @verts[i] }

    # Is it nowhere wider than this?
    def thin?(points, width)
      lo, hi = Mesh.bounds_of(points)
      2 * Poly.area_vector(points).length <= width * lo.distance(hi)
    end

    def edges_of(face) = face.flat_map { |l| l.each_index.map { |i| [l[i - 1], l[i]] } }
    def key(a, b) = a < b ? (a << 24) | b : (b << 24) | a

    # ---- points and faces ----------------------------------------------------------------------------

    def join_points
      m = @given.compact
      w = m.weld([@tol, 1e-9].max)
      @count[:joined] += m.verts.size - w.verts.size
      @count[:collapsed] += m.faces.size - w.faces.size
      raise CricketError, 'Nothing is left of the mesh: all of it is smaller than the tolerance. Use a smaller one' if w.faces.empty?

      read(w)
    end

    def drop_thin(width)
      before = @faces.size
      @faces.reject! { |f| thin?(pts(f[0]), width) }
      raise CricketError, 'The faces of this mesh have no area, so there is nothing to repair' if @faces.empty?

      @count[:thin] += before - @faces.size
    end

    # The same whatever corner an outline starts at and whichever way it runs. back: it had to be turned round for that.
    def sign(face)
      rows = face.map do |l|
        a = l.rotate(l.index(l.min))
        b = [a[0], *a[1..].reverse]
        (a <=> b).positive? ? [b, true] : [a, false]
      end
      [[rows[0][0], *rows[1..].map(&:first).sort], rows[0][1]]
    end

    def drop_double
      seen = {}
      gone = {}
      uses = nil
      @faces.each_with_index do |f, i|
        k, back = sign(f)
        j, other = seen[k]
        next seen[k] = [i, back] unless j

        gone[i] = true
        next if back == other

        # Back to back. Between two solids that lie against each other both go: faces go on all round it, and somewhere on
        # both sides. Else one stays.
        uses ||= count_edges(@faces.uniq { |g| sign(g)[0] })
        round = edges_of(f).map { |a, b| uses[key(a, b)] }
        gone[j] = true if round.min > 1 && round.max > 2
        seen.delete(k) if gone[j]
      end
      return if gone.empty? || gone.size == @faces.size

      @count[:double] += gone.size
      @faces = @faces.each_with_index.filter_map { |f, i| f unless gone[i] }
    end

    def count_edges(faces = @faces)
      uses = Hash.new(0)
      faces.each do |f|
        f.each do |l|
          a = l[-1]
          l.each do |b|
            uses[a < b ? (a << 24) | b : (b << 24) | a] += 1
            a = b
          end
        end
      end
      uses
    end

    # For a closed mesh: a whole piece that is there twice. Single faces must stay, or it would come open.
    def drop_double_pieces
      place = {}
      same = @verts.each_with_index.map { |p, i| place[p] ||= i }
      return if place.size == @verts.size

      seen = {}
      gone = {}
      pieces.each do |list, _|
        k = list.map { |i| sign(@faces[i].map { |l| l.map { |v| same[v] } }) }.sort_by(&:hash)
        seen.key?(k) ? list.each { |i| gone[i] = true } : seen[k] = true
      end
      @count[:double] += gone.size
      @faces = @faces.each_with_index.filter_map { |f, i| f unless gone[i] } if gone.any?
    end

    # Where a corner lies on the open side of another face, that side gets a corner there too.
    def close_cracks
      uses = count_edges
      open = uses.select { |_, n| n == 1 }.keys
      return if open.empty?

      ends = open.map { |k| [k >> 24, k & 0xffffff] }
      long = ends.sum { |a, b| @verts[a].distance(@verts[b]) } / ends.size
      cell = [long, @tol * 4, 1e-6].max
      near = Hash.new { |h, k| h[k] = [] }
      at = ->(x) { (x / cell).floor }
      ends.flatten.uniq.each { |i| p = @verts[i]; near[[at.(p.x), at.(p.y), at.(p.z)]] << i }
      near.default = nil
      cuts = {}
      ends.each do |a, b|
        found = on_side(a, b, near, cell, at)
        next if found.empty?

        chain = [a, *found, b]
        # Only where the neighbour really goes on along this side.
        cuts[key(a, b)] = [a, found] if chain.each_cons(2).any? { |p, q| uses.fetch(key(p, q), 0) == 1 }
      end
      return if cuts.empty?

      done = 0
      @faces.map! do |f|
        f.map do |l|
          l.each_index.flat_map do |i|
            from = l[i - 1]
            start, list = cuts[key(from, l[i])]
            next [l[i]] if start.nil? || list.any? { |v| l.include?(v) }

            done += 1
            [*(start == from ? list : list.reverse), l[i]]
          end
        end
      end
      @count[:cracks] += done
    end

    def on_side(a, b, near, cell, at)
      p = @verts[a]
      d = @verts[b] - p
      len = d.length
      return [] if len < 1e-9

      u = d / len
      steps = (len / cell).ceil
      found = {}
      steps.times do |s|
        q = p + (u * (len * s / steps))
        r = p + (u * (len * (s + 1) / steps))
        lo, hi = Mesh.bounds_of([q, r])
        at.(lo.x - @tol).upto(at.(hi.x + @tol)) do |x|
          at.(lo.y - @tol).upto(at.(hi.y + @tol)) do |y|
            at.(lo.z - @tol).upto(at.(hi.z + @tol)) do |z|
              near[[x, y, z]]&.each do |i|
                next if i == a || i == b || found.key?(i)

                w = @verts[i] - p
                t = w.dot(u)
                found[i] = t if t.positive? && t < len && (w - (u * t)).length <= @tol
              end
            end
          end
        end
      end
      found.sort_by(&:last).map(&:first)
    end

    # ---- which way faces look ------------------------------------------------------------------------

    # Faces that hang together over sides that exactly two of them share:
    # [[their numbers, { number => does it have to be turned to agree with the first? }, do they all agree?], ...]
    def pieces
      # For each side the faces there, one after the other: number * 2, and 1 more when it runs from the low corner to the high one.
      sides = {}
      @faces.each_with_index do |f, i|
        f.each do |l|
          a = l[-1]
          l.each do |b|
            k = a < b ? (a << 24) | b : (b << 24) | a
            v = a < b ? (i * 2) + 1 : i * 2
            (have = sides[k]) ? have << v : sides[k] = [v]
            a = b
          end
        end
      end
      turn = {}
      @faces.each_index.filter_map do |first|
        next if turn.key?(first)

        turn[first] = false
        list = [first]
        fine = true
        list.each do |i|
          @faces[i].each do |l|
            a = l[-1]
            l.each do |b|
              one, other, more = sides[a < b ? (a << 24) | b : (b << 24) | a]
              a = b
              next if other.nil? || more || one >> 1 == other >> 1

              j = (one >> 1 == i ? other : one) >> 1
              want = turn[i] ^ (one & 1 == other & 1)
              if turn.key?(j) then fine = false if turn[j] != want
              else
                turn[j] = want
                list << j
              end
            end
          end
        end
        [list, turn, fine]
      end
    end

    def turn!(i)
      @faces[i] = @faces[i].map(&:reverse)
      @turned[i] ? @turned.delete(i) : @turned[i] = true
    end

    # Every piece looks one way: the way most of it looked before.
    def turn_alike
      @part = Array.new(@faces.size)
      @parts = pieces.each_with_index.map do |(list, turn, fine), k|
        list.each { |i| @part[i] = k }
        @count[:twisted] += 1 unless fine
        wrong, right = list.partition { |i| turn[i] }
        wrong = right if area(wrong) > area(right) && right.any?
        wrong.each { |i| turn!(i) }
        list
      end
    end

    def area(list) = list.sum(0.0) { |i| Poly.area_vector(pts(@faces[i][0])).length }

    # Closed pieces look outwards. One that lies in another may be the inside of a hollow shape, so that stays as it was.
    def turn_out
      closed = pieces.filter_map do |list, _|
        m = Mesh.new(@verts, list.map { |i| @faces[i][0] }, holes: list.each_with_index.filter_map { |i, k| [k, @faces[i][1..]] if @faces[i].size > 1 }.to_h).compact
        [list, m, m.bounds] if m.closed?
      end
      closed.sort_by! { |_, _, b| b[0].x }
      closed.each_with_index do |(list, m, box), k|
        next unless m.volume.negative?
        next if closed.each_with_index.any? do |(_, o, b), j|
          break false if b[0].x > box[0].x
          next false if j == k || !holds?(b, box)

          Clearance::Body.new(o, nil).inside?(m.verts[0])
        end

        list.each { |i| turn!(i) }
      end
    end

    def holds?(b, box)
      b[0].x <= box[0].x && b[0].y <= box[0].y && b[0].z <= box[0].z && b[1].x >= box[1].x && b[1].y >= box[1].y && b[1].z >= box[1].z
    end

    # ---- holes ---------------------------------------------------------------------------------------

    def fill_holes
      @uses = count_edges
      rims = find_rims
      if rims.size > MANY
        @count[:odd] += rims.size
        return
      end
      nest(rims)
      @rims_of = Hash.new { |h, k| h[k] = [] }
      rims.each { |r| @rims_of[r.part] << r }
      @late = clock + LIMIT
      @many = rims.size
      kids = rims.select(&:inside).group_by { |r| r.inside.object_id }
      made = []
      rims.each do |r|
        next if r.depth.odd? # filled together with the one around it
        next @too_large << r.size if r.size > @hole

        raise CricketError, "This mesh takes more than #{LIMIT.round} seconds to repair. Use Simplify mesh first" if clock > @late

        holes = kids[r.object_id] || []
        fill = holes.empty? ? patch(r) : ring(r, holes)
        next @count[:odd] += 1 unless fill && free?(fill)

        fill.each { |f| edges_of(f).each { |a, b| @uses[key(a, b)] += 1 } }
        @count[:filled] += 1
        made.concat(fill)
      end
      @faces.concat(made)
    end

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    # The outlines of all holes. What runs round a sheet is no hole: filled, it would lie back to back with the sheet.
    def find_rims
      @parts.each_index.flat_map do |k|
        ways = {}
        beside = {}
        @parts[k].each do |i|
          n = nil
          edges_of(@faces[i]).each do |a, b|
            next unless @uses[key(a, b)] == 1

            n ||= Poly.area_vector(pts(@faces[i][0])).normalize
            (ways[b] ||= []) << a
            beside[key(a, b)] = n
          end
        end
        trace(ways).filter_map do |ids|
          p = pts(ids)
          normal = Poly.area_vector(p)
          long = agree = 0.0
          ids.each_index do |i|
            l = p[i - 1].distance(p[i])
            long += l
            agree += l * beside[key(ids[i - 1], ids[i])].dot(normal.normalize)
          end
          next if agree < -0.7 * long

          far = p.max_by { |q| q.distance(p[0]) }
          Rim.new(ids, p, k, normal, p.map { |q| q.distance(far) }.max, normal.length > 1e-6 && Poly.flat?(p), Mesh.bounds_of(p))
        end
      end
    end

    # Goes round from corner to corner. Where it comes past the same corner again, what lies between is a loop of its own.
    def trace(ways)
      out = []
      until ways.empty?
        path = [ways.keys.first]
        place = { path[0] => 0 }
        while (list = ways[path[-1]])
          to = list.pop
          ways.delete(path[-1]) if list.empty?
          if (from = place[to])
            ring = path.slice!((from + 1)..)
            ring.each { |v| place.delete(v) }
            out << [to, *ring] if ring.size > 1
          else
            place[to] = path.size
            path << to
          end
        end
        @count[:odd] += 1 if path.size > 1
      end
      out
    end

    # Flat outlines in one plane, one in the other: the end of a tube is a ring, not two discs.
    def nest(rims)
      flat = rims.select(&:flat)
      rims.each do |r|
        around = !r.flat ? [] : flat.select do |o|
          next false if o.equal?(r) || !holds?(grown(o.box), r.box) || o.normal.length <= r.normal.length

          n = o.normal.normalize
          d = n.dot(o.pts[0])
          next false unless r.pts.all? { |p| (n.dot(p) - d).abs <= Poly::FLAT * 2 }

          frame = Frame.from_normal(o.pts[0], n)
          Poly.inside_2d?(Poly.to_2d(o.pts, frame), *Poly.to_2d([r.pts[0]], frame)[0])
        end
        r.depth = around.size
        r.inside = around.min_by { |o| o.normal.length }
      end
    end

    def grown(box) = ShapeTools.grown(box, Poly::FLAT)

    def patch(rim)
      return if rim.ids.size > LONGEST
      return [[rim.ids]] if rim.flat && simple?(Poly.to_2d(rim.pts, Poly.frame(rim.pts)))

      (rim.ids.size > BENT ? from_above(rim) : best_fill(rim))&.map { |t| [t] }
    end

    def ring(rim, holes)
      return if [rim, *holes].sum { |h| h.ids.size } > LONGEST

      holes.each do |h|
        next if h.normal.dot(rim.normal).negative?

        # The inside of a tube that is loose from its outside may still have to turn round.
        mine, other = [rim, h].map { |r| group(r.part) }
        return if mine.equal?(other)

        other.each { |k| turn_part(k) }
      end
      holes.each do |h|
        mine, other = [rim, h].map { |r| group(r.part) }
        next if mine.equal?(other)

        mine.concat(other)
        other.each { |k| @groups[k] = mine }
      end
      frame = Frame.from_normal(rim.pts[0], rim.normal)
      flat = [rim, *holes].map { |h| Poly.to_2d(h.pts, frame) }
      return unless flat.all? { |l| simple?(l) } && flat.combination(2).none? { |a, b| Poly.crossing_2d?(a, b) }

      [[rim.ids, *holes.map(&:ids)]]
    end

    def group(part) = (@groups ||= {})[part] ||= [part]

    def turn_part(k)
      @parts[k].each { |i| turn!(i) }
      @rims_of[k].each { |r| r.ids = r.ids.reverse; r.pts = r.pts.reverse; r.normal = r.normal * -1 }
    end

    # Does an outline keep clear of itself?
    def simple?(poly)
      n = poly.size
      return true if n < 4

      sides = Array.new(n) { |i| a = poly[i]; b = poly[(i + 1) % n]; [[a[0], b[0]].min, [a[0], b[0]].max, a, b, i] }.sort_by { |s| s[0] }
      open = []
      sides.each do |s|
        open.reject! { |o| o[1] < s[0] }
        return false if open.any? { |o| ![1, n - 1].include?((o[4] - s[4]) % n) && Poly.segments_cross?(o[2], o[3], s[2], s[3]) }

        open << s
      end
      true
    end

    # Triangles over a bent outline with the smallest area together, and none of their sides there already.
    def best_fill(rim)
      ids = rim.ids
      p = rim.pts
      n = ids.size
      cost = Array.new(n) { Array.new(n, 0.0) }
      via = Array.new(n) { [] }
      2.upto(n - 1) do |gap|
        0.upto(n - 1 - gap) do |i|
          k = i + gap
          cost[i][k] = Float::INFINITY
          next if !(i.zero? && k == n - 1) && @uses.fetch(key(ids[i], ids[k]), 0).positive?

          (i + 1).upto(k - 1) do |j|
            c = cost[i][j] + cost[j][k]
            next if c >= cost[i][k]

            c += (p[j] - p[i]).cross(p[k] - p[i]).length
            next if c >= cost[i][k] || thin?([p[i], p[j], p[k]], 1e-4)

            cost[i][k] = c
            via[i][k] = j
          end
        end
      end
      return if cost[0][n - 1].infinite?

      out = []
      todo = [[0, n - 1]]
      while (i, k = todo.pop)
        next if k - i < 2

        j = via[i][k]
        out << [ids[i], ids[j], ids[k]]
        todo << [i, j] << [j, k]
      end
      out
    end

    def from_above(rim)
      return if rim.normal.length < 1e-6

      flat = Poly.to_2d(rim.pts, Poly.frame(rim.pts))
      return unless simple?(flat)

      tris = Triangulate.polygon(flat).map { |t| t.map { |i| rim.ids[i] } }
      sides = rim.ids.each_index.to_h { |i| [key(rim.ids[i - 1], rim.ids[i]), true] }
      tris if tris.size == rim.ids.size - 2 &&
              tris.all? { |t| !thin?(pts(t), 1e-4) && edges_of([t]).all? { |a, b| sides[key(a, b)] || @uses.fetch(key(a, b), 0).zero? } }
    end

    # Does the filling keep clear of the rest of the shape?
    def free?(fill)
      m = Mesh.new(@verts, fill.map(&:first), holes: fill[0].size > 1 ? { 0 => fill[0][1..] } : nil)
      tris = m.triangles.map { |t| pts(t) }
      tris.none? do |a, b, c|
        n = (b - a).cross(c - a)
        next if n.length < 1e-9

        n = n.normalize
        box = Mesh.bounds_of([a, b, c])
        t = SolidCut::Skin::Tri.new(a, b, c, n, n.dot(a), *box)
        near(box).any? do |u|
          next if [u.a, u.b, u.c].any? { |v| v == a || v == b || v == c } || !through?(t, u) || !through?(u, t)

          line = ShapeTools.shared(t, u, 1e-4)
          line.is_a?(Array) && line[0].distance(line[1]) > THIN
        end
      end
    end

    # The triangles of the shape near a box. For a few holes looking them all through is quicker than sorting them.
    def near(box)
      return (@tree ||= ShapeTools::Placed.new(ShapeTools::Tree.new(build))).near(*box) if @many > 100

      @rest ||= build.then { |m| m.triangles.map { |t| p = m.points_of(t); [p, Mesh.bounds_of(p)] } }
      @rest.filter_map do |(a, b, c), b2|
        next if SolidCut.apart?(b2, box, 0.0)

        n = (b - a).cross(c - a)
        SolidCut::Skin::Tri.new(a, b, c, n = n.normalize, n.dot(a), *b2) if n.length > 1e-9
      end
    end

    # Has the triangle corners on both sides of the plane of the other?
    def through?(t, u) = ShapeTools.heights(t, u.n, u.d, 1e-3)&.minmax.then { |lo, hi| lo && lo.negative? && hi.positive? }

    # ---- what was done --------------------------------------------------------------------------------

    # Solids that share an edge or a corner are each closed, but not together. Apart they are.
    def untangle(mesh)
      return [mesh, false] if @faces.nil? || count_edges.each_value.none? { |n| n > 2 }

      verts = []
      own = Array.new(@faces.size)
      list = pieces
      return [mesh, false] if list.size < 2

      list.each do |faces, _|
        at = {}
        faces.each { |i| own[i] = @faces[i].map { |l| l.map { |v| at[v] ||= (verts << @verts[v]).size - 1 } } }
      end
      keep = [@verts, @faces]
      @verts = verts
      @faces = own
      apart = build
      return [apart, true].tap { @count[:parted] = list.size } if apart.closed?

      @verts, @faces = keep
      [mesh, false]
    end

    SAID = {
      joined: ['Joined %d point', 'Joined %d points'], collapsed: ['Removed %d face smaller than the tolerance', 'Removed %d faces smaller than the tolerance'],
      thin: ['Removed %d face without area', 'Removed %d faces without area'], double: ['Removed %d double face', 'Removed %d double faces'],
      cracks: ['Closed a crack along %d edge', 'Closed cracks along %d edges'], turned: ['Turned %d face round', 'Turned %d faces round'],
      filled: ['Filled %d hole', 'Filled %d holes'], parted: ['', 'Parted %d solids that shared an edge']
    }.freeze

    def report(mesh, closed)
      notes = SAID.filter_map { |k, words| format(words[@count[k] == 1 ? 0 : 1], @count[k]) if @count[k].positive? }
      notes << 'Nothing to repair' if notes.empty?
      notes << "#{@count[:twisted] == 1 ? 'One piece is' : "#{@count[:twisted]} pieces are"} twisted like a Moebius strip, so the faces cannot all look the same way" if @count[:twisted].positive?
      crowded = closed ? 0 : count_edges.count { |_, n| n > 2 }
      notes << "#{crowded == 1 ? '1 edge is' : "#{crowded} edges are"} shared by more than two faces" if crowded.positive?
      rims = closed ? [] : mesh.boundary_loops.map { |l| Curve.new(l.map { |i| mesh.verts[i] }, closed: true) }.select { |c| c.points.size > 2 }
      Result.new(mesh: mesh, closed: closed, notes: notes, rims: rims, too_large: @too_large, odd: @count[:odd])
    end
  end
end
