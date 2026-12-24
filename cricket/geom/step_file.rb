# frozen_string_literal: true

require_relative 'mesh_tools'
require_relative 'cutting'
require_relative 'step_round'

module Cricket
  # STEP files for CAD programs: real faces instead of triangles. A round hole, a bar or a countersink that is drawn with
  # short flat strips becomes a true cylinder or cone again, and so do balls, bends in tubes and other turned shapes: see
  # Turning. Other shapes keep their flat faces.
  class StepFile
    ROUND = 0.005 # mm that a corner may lie off the circle
    TURN = 25.5   # degrees between two strips; a sharper corner is a real corner, as in cutting files
    MOST = 20_000

    # Strips round one axis. rings: at each end the middle and radius. out: the metal lies inside.
    Band = Struct.new(:faces, :axis, :low, :high, :r_low, :r_high, :out, keyword_init: true) do
      def cylinder? = (r_low - r_high).abs < ROUND
    end
    Edge = Struct.new(:from, :to, :kind, :band, :top)

    include Turning
    attr_reader :bands, :turned, :balls

    def initialize(mesh, name)
      @name = name.to_s.encode('US-ASCII', invalid: :replace, undef: :replace, replace: '_').gsub("'", "''").gsub('\\', '/')
      mesh = mesh.weld(1e-4)
      raise CricketError, "#{name} has gaps in its surface, so it cannot become a STEP file" unless mesh.closed?

      @m = MeshTools.merge_flat(mesh.outward, tol: 0.002, angle: 0.05).compact
      full = "#{name} has more than #{MOST} faces, which is the most for a STEP file. Use STL or 3MF for such free shapes"
      raise CricketError, full if @m.faces.size > MOST * 5

      neighbours
      taken = {}
      flat = open_rings(taken)
      @bands = flat + find_bands(taken)
      @bands += find_fans(taken)
      @turned = find_turned
      @bands -= flat # those that did not become part of a turned shape
      @balls = find_balls
      busy = @balls.flat_map(&:list).to_h { |f| [f, true] }
      @bands = @bands.reject { |b| b.faces.any? { |f, _| busy[f] } }.flat_map { |b| halves(b) }
      settle
      raise CricketError, full if @m.faces.size - @of.size > MOST
    end

    def neighbours
      @loops = @m.faces.each_index.map { |f| @m.loops(f) }
      @after = {} # directed edge => [face, corner that comes next]
      @loops.each_with_index { |ls, f| ls.each { |l| l.each_index { |i| @after[[l[i - 1], l[i]]] = [f, l[(i + 1) % l.size]] } } }
    end

    # ---- finding what is round -----------------------------------------------------------

    # The loop of a strip as [low a, low b, high b, high a]. Four corners, no holes.
    def strip?(f) = @loops[f].size == 1 && @loops[f][0].size == 4

    def find_bands(taken)
      out = []
      @loops.each_index do |f|
        next if taken[f] || !strip?(f)

        found = [0, 1].filter_map { |side| band(f, side, taken) }.max_by { |b| b.faces.size } or next
        found.faces.each { |g, _| taken[g] = true }
        out << found
      end
      out
    end

    # Goes from strip to strip over the edges `side` and `side + 2`.
    def band(f, side, taken)
      l = @loops[f][0].rotate(side) # edge l0-l1 leads on, l2-l3 leads back
      return if (@dull ||= {})[[f, [l[0], l[1]].minmax]]

      on = follow(f, l[0], l[1], taken, { f => true })
      whole = on.pop if on[-1] == :whole
      back = whole ? [] : follow(f, l[2], l[3], taken, on.to_h { |g, _| [g, true] }.merge(f => true))
      back.pop if back[-1] == :whole
      # Each strip as [face, corners], corners 3 and 0 on ring one, 2 and 1 on ring two.
      list = back.reverse.map { |g, a, b, c, d| [g, [c, d, a, b]] } + [[f, l]] + on.map { |g, a, b, c, d| [g, [a, b, c, d]] }
      return if list.size < 3

      found = fit(list, whole)
      # Nothing in this row is round, so its other strips need not try again.
      list.each { |g, c| @dull[[g, c.values_at(0, 1).minmax]] = @dull[[g, c.values_at(2, 3).minmax]] = true } unless found
      found
    end

    # => [[face, its corners with the edge that leads on first], ...]
    def follow(f, a, b, taken, seen)
      out = []
      n = @m.face_normal(f)
      loop do
        g, = @after[[b, a]]
        first = g == f
        return out << :whole if g == seen.keys[0] && out.size > 2 && !first && @loops[g][0].size == 4
        return out if taken[g] || seen[g] || !strip?(g)

        k = @m.face_normal(g)
        return out if n.dot(k) < Math.cos(TURN * Math::PI / 180) || n.dot(k) > 0.9999999

        l = @loops[g][0]
        l = l.rotate(l.index(b)) # b, a, then the two of the far side
        c, d = l[2], l[3]
        seen[g] = true
        out << [g, c, d, b, a]
        a, b = c, d
        n = k
      end
    end

    # The longest run of strips from the start whose corners lie on two circles round one axis.
    def fit(list, whole)
      one = list.map { |_, c| c[3] } + [list[-1][1][0]]
      two = list.map { |_, c| c[2] } + [list[-1][1][1]]
      best = nil
      [list.size, 3].uniq.each do |n|
        next unless (best = circles(list.first(n), one.first(n + 1), two.first(n + 1)))

        Cutting.reach(n + 1, list.size) { |k| (more = circles(list.first(k), one.first(k + 1), two.first(k + 1))) && (best = more if k > best.faces.size; true) } if n < list.size
        break
      end
      return best if best || list.size <= 3 || whole

      fit(list[1..], false)
    end

    def circles(list, one, two)
      a, b = [one, two].map { |l| circle(l.map { |v| @m.verts[v] }) }
      return unless a && b && a[2].cross(b[2]).length < 1e-5

      axis = a[2]
      way = b[0] - a[0]
      return if way.cross(axis).length > ROUND || way.length < 1e-3

      axis *= -1 if way.dot(axis).negative?
      p = @m.verts[one[0]]
      n = @m.face_normal(list[0][0])
      Band.new(faces: list, axis: axis, low: a[0], high: b[0], r_low: a[1], r_high: b[1], out: n.dot(p - a[0]).positive?)
    end

    # Middle, radius and axis of the circle through these points, or nil.
    def circle(pts)
      a, b, c = pts[0], pts[pts.size / 3], pts[(pts.size * 2) / 3]
      u, v = b - a, c - a
      n = u.cross(v)
      return if n.length < 1e-9

      mid = a + ((n.cross(u) * v.dot(v)) + (v.cross(n) * u.dot(u))) / (2 * n.length2)
      r = mid.distance(a)
      n = n.normalize
      return if r > 1e6 || pts.any? { |p| (mid.distance(p) - r).abs > ROUND || (p - mid).dot(n).abs > ROUND }

      [mid, r, n]
    end

    def where
      @of = {}
      [@bands, @turned, @balls].each { |l| l.each { |b| b.faces.each { |f, _| @of[f] = b } } }
    end

    # No face goes round more than half: every program reads that well.
    def halves(b)
      sum = b.faces.sum { |_, q| p, r = b.r_low > ROUND ? [q[3], q[0]] : [q[2], q[1]]; at = b.r_low > ROUND ? b.low : b.high; turn(@m.verts[p] - at, @m.verts[r] - at) }
      sum > 181 ? b.faces.each_slice((b.faces.size / (sum / 180.5).ceil.to_f).ceil).map { |l| b.dup.tap { |d| d.faces = l } } : [b]
    end

    def turn(a, b) = Math.acos((a.dot(b) / (a.length * b.length)).clamp(-1, 1)) * 180 / Math::PI

    # ---- edges between the faces ------------------------------------------------------------

    def edges
      @region = @loops.each_index.map { |f| @of[f] || f }
      @kinds = {}
      @wants.each_value { |h| h.each { |e, k| @kinds[e] = k unless k == :line } }
      @rim = {}
      # Where a turned shape ends on its axis there is always a corner.
      @tips = @turned.flat_map { |t| [t.grid[0].map { |_, c| c.values_at(0, 3) }, t.grid[-1].map { |_, c| c.values_at(1, 2) }].flatten(1) }.select { |a, b| a == b }.to_h { |a, _| [a, true] }
      @after.each { |(a, b), (f, _)| @rim[[a, b]] = true unless @region[f].equal?(@region[@after[[b, a]][0]]) }
      @near = Hash.new { |h, k| h[k] = [] }
      @rim.each_key { |a, b| @near[a] << b }
    end

    # Does the edge a-b go on as the edge b-c?
    def goes_on?(a, b, c)
      return false if @near[b].size != 2 || @tips[b]
      return false unless [[a, b], [b, c]].map { |e| [@region[@after[e][0]], @region[@after[e.reverse][0]]].map(&:object_id) }.uniq.size == 1

      k, l = @kinds[[a, b]], @kinds[[b, c]]
      return k[0] == :curve ? k[1] == l[1] : k[1].distance(l[1]) < ROUND * 2 && (k[2] - l[2]).abs < ROUND * 2 && k[3].cross(l[3]).length < 1e-4 if k && l && k[0] == l[0]
      return false if k || l

      u, v = @m.verts[b] - @m.verts[a], @m.verts[c] - @m.verts[b]
      u.cross(v).length < 1e-6 * u.length * v.length && u.dot(v).positive?
    end

    # The outlines of every face, each a list of corners where one edge ends and the next begins.
    # => { region => [[[a, b, first step], ...], ...] }
    def outlines
      out = Hash.new { |h, k| h[k] = [] }.compare_by_identity
      left = @rim.dup
      until left.empty?
        start = left.first[0]
        ring = []
        e = start
        loop do
          ring << e
          left.delete(e)
          a, b = e
          f, c = @after[e]
          f, c = @after[[c, b]].then { |g, _| [g, @after_from[[g, b, c]]] } until @rim[[b, c]]
          e = [b, c]
          break if e == start
        end
        cut = ring.each_index.reject { |i| goes_on?(*ring[i - 1], ring[i][1]) }
        cut = two_corners(ring, cut[0]) if cut.size < 2
        out[@region[@after[start][0]]] << cut.each_index.map { |i| [ring[cut[i]][0], ring[cut[(i + 1) % cut.size]][0], ring[cut[i]][1]] }
      end
      out
    end

    # An outline without corners gets two. The face on the other side runs the other way round and must choose the same ones.
    def two_corners(ring, one)
      from = ring.map(&:first)
      one ||= from.index(from.min)
      half = from.size / 2
      two = from[one - 1] < from[(one + 1) % from.size] ? one - half : one + half
      [one, two % from.size].sort
    end

    # ---- the file ---------------------------------------------------------------------------------

    def text
      edges
      @after_from = {} # leaving corner b of face g, coming from c
      @loops.each_with_index { |ls, g| ls.each { |l| l.each_index { |i| @after_from[[g, l[i], l[i - 1]]] = l[(i + 1) % l.size] } } }
      @rows = []
      @known = {}
      body = solids
      head(body)
    end

    def solids
      rings = outlines
      parts = shells
      faces = {}.compare_by_identity
      rings.each { |region, ls| faces[region] = face(region, ls) }
      @balls.each { |b| faces[b] ||= whole_ball(b) }
      made = parts.map { |fs| [add("CLOSED_SHELL('',(#{fs.flat_map { |f| faces[@region[f]] }.uniq.join(',')}))"), volume(fs), fs] }
      whole, hollow = made.partition { |_, v, _| v.positive? }
      inside = Hash.new { |h, k| h[k] = [] }
      hollow.each { |h| inside[whole.select { |w| within?(h[2], w[2]) }.min_by { |w| w[1] } || whole[0]] << h }
      whole.map do |w|
        voids = inside[w]
        next add("MANIFOLD_SOLID_BREP('#{@name}',#{w[0]})") if voids.empty?

        add("BREP_WITH_VOIDS('#{@name}',#{w[0]},(#{voids.map { |h| add("ORIENTED_CLOSED_SHELL('',*,#{h[0]},.T.)") }.join(',')}))")
      end
    end

    def shells
      left = @loops.each_index.to_h { |f| [f, true] }
      out = []
      until left.empty?
        queue = [left.first[0]]
        left.delete(queue[0])
        found = []
        until queue.empty?
          f = queue.pop
          found << f
          @loops[f].each { |l| l.each_index { |i| g, = @after[[l[i], l[i - 1]]]; queue << g if left.delete(g) } }
        end
        out << found
      end
      out
    end

    def volume(faces) = faces.sum { |f| @loops[f].sum { |l| pts = l.map { |v| @m.verts[v] }; Poly.area_vector(pts).dot(Poly.average(pts)) } }

    def within?(a, b)
      p, q = [a, b].map { |fs| Mesh.bounds_of(fs.flat_map { |f| @loops[f][0].map { |v| @m.verts[v] } }) }
      (p[0] - q[0]).to_a.min > -1e-6 && (q[1] - p[1]).to_a.min > -1e-6
    end

    def add(row)
      return "##{@known[row]}" if @known[row]

      @rows << row
      @known[row] = @rows.size + 100
      "##{@rows.size + 100}"
    end

    def n(v)
      s = format('%.9f', v).sub(/0+\z/, '')
      s == '-0.' ? '0.' : s
    end

    def point(p) = add("CARTESIAN_POINT('',(#{p.to_a.map { |v| n(v) }.join(',')}))")
    def way(v) = add("DIRECTION('',(#{v.to_a.map { |c| format('%.12f', c).sub(/0+\z/, '').then { |s| s == '-0.' ? '0.' : s } }.join(',')}))")
    def place(p, z, x = z.perpendicular.normalize) = add("AXIS2_PLACEMENT_3D('',#{point(p)},#{way(z)},#{way(x)})")
    def vertex(v) = add("VERTEX_POINT('',#{point(@m.verts[v])})")

    def edge(a, b, step)
      kind = @kinds[[a, step]]
      p, q = @m.verts[a], @m.verts[b]
      return profile_edge(a, b, step, kind) if kind && kind[0] == :curve

      key = [[a, b].minmax, kind ? kind[1].to_a.map { |v| v.round(3) } + [middle(a, b, step, kind).to_a.map { |v| v.round(3) }] : nil]
      if (old = (@edges ||= {})[key])
        return add("ORIENTED_EDGE('',*,*,#{old[0]},#{old[1] == a ? '.T.' : '.F.'})")
      end

      if kind
        _, mid, r, axis = kind
        turn = (p - mid).cross(@m.verts[step] - mid).dot(axis)
        curve = add("CIRCLE('',#{place(mid, axis)},#{n(r)})")
        same = turn.positive?
      else
        curve = add("LINE('',#{point(p)},#{add("VECTOR('',#{way((q - p).normalize)},1.)")})")
        same = true
      end
      id = add("EDGE_CURVE('',#{vertex(a)},#{vertex(b)},#{curve},#{same ? '.T.' : '.F.'})")
      @edges[key] = [id, a]
      add("ORIENTED_EDGE('',*,*,#{id},.T.)")
    end

    def profile_edge(a, b, step, kind)
      if (old = (@edges ||= {})[key = [[a, b].minmax, kind[1]]])
        return add("ORIENTED_EDGE('',*,*,#{old[0]},#{old[1] == a ? '.T.' : '.F.'})")
      end

      at = ->(v) { kind[2].each_index.min_by { |i| kind[2][i].distance(@m.verts[v]) } }
      id = add("EDGE_CURVE('',#{vertex(a)},#{vertex(b)},#{spline(kind)},#{at.(step) > at.(a) ? '.T.' : '.F.'})")
      @edges[key] = [id, a]
      add("ORIENTED_EDGE('',*,*,#{id},.T.)")
    end

    # Halfway along an arc: tells the two halves of one circle apart.
    def middle(a, b, step, kind)
      _, mid, r, axis = kind
      u, v, s = [a, b, step].map { |i| @m.verts[i] - mid }
      side = u.cross(s).dot(axis).positive? ? 1 : -1
      angle = Math.atan2(u.cross(v).dot(axis) * side, u.dot(v))
      angle += 2 * Math::PI if angle <= 1e-9
      mid + (u.normalize.rotate(axis, side * angle * 90 / Math::PI) * r)
    end

    def face(region, rings)
      bounds = rings.map { |ring| [ring, add("EDGE_LOOP('',(#{ring.map { |a, b, s| edge(a, b, s) }.join(',')}))")] }
      if region.is_a?(Struct)
        size = ->(_) { 0 }
        surface, same = region.is_a?(Band) ? round(region) : surface_of(region)
      else
        nrm = @m.face_normal(region)
        size = ->(ring) { Poly.area_vector(ring.flat_map { |a, _, s| [a, s].map { |v| @m.verts[v] } }).dot(nrm) }
        surface = add("PLANE('',#{place(@m.verts[@loops[region][0][0]], nrm)})")
        same = true
      end
      outer = bounds.max_by { |ring, _| size.(ring) }
      list = bounds.map { |b| add("#{b.equal?(outer) ? 'FACE_OUTER_BOUND' : 'FACE_BOUND'}('',#{b[1]},.T.)") }
      add("ADVANCED_FACE('',(#{list.join(',')}),#{surface},#{same ? '.T.' : '.F.'})")
    end

    def round(b)
      return [add("CYLINDRICAL_SURFACE('',#{place(b.low, b.axis)},#{n(b.r_low)})"), b.out] if b.cylinder?

      up = b.r_high > b.r_low
      small, r, axis = up ? [b.low, b.r_low, b.axis] : [b.high, b.r_high, b.axis * -1]
      half = Math.atan((b.r_high - b.r_low).abs / b.low.distance(b.high))
      [add("CONICAL_SURFACE('',#{place(small, axis)},#{n(r)},#{n(half)})"), b.out]
    end

    def head(solids)
      point = point(V3::O)
      list = []
      put = ->(s) { list << s; "##{list.size}" }
      app = put.("APPLICATION_CONTEXT('core data for automotive mechanical design processes')")
      put.("APPLICATION_PROTOCOL_DEFINITION('international standard','automotive_design',2000,#{app})")
      product = put.("PRODUCT('#{@name}','#{@name}','',(#{put.("PRODUCT_CONTEXT('',#{app},'mechanical')")}))")
      put.("PRODUCT_RELATED_PRODUCT_CATEGORY('part',$,(#{product}))")
      made = put.("PRODUCT_DEFINITION_FORMATION('','',#{product})")
      shape = put.("PRODUCT_DEFINITION_SHAPE('','',#{put.("PRODUCT_DEFINITION('design','',#{made},#{put.("PRODUCT_DEFINITION_CONTEXT('part definition',#{app},'design')")})")})")
      mm = put.('(LENGTH_UNIT() NAMED_UNIT(*) SI_UNIT(.MILLI.,.METRE.))')
      rad = put.('(NAMED_UNIT(*) PLANE_ANGLE_UNIT() SI_UNIT($,.RADIAN.))')
      sr = put.('(NAMED_UNIT(*) SI_UNIT($,.STERADIAN.) SOLID_ANGLE_UNIT())')
      off = put.("UNCERTAINTY_MEASURE_WITH_UNIT(LENGTH_MEASURE(#{format('%.4f', ROUND)}),#{mm},'distance_accuracy_value','')")
      room = put.("(GEOMETRIC_REPRESENTATION_CONTEXT(3) GLOBAL_UNCERTAINTY_ASSIGNED_CONTEXT((#{off})) GLOBAL_UNIT_ASSIGNED_CONTEXT((#{mm},#{rad},#{sr})) REPRESENTATION_CONTEXT('',''))")
      home = add("AXIS2_PLACEMENT_3D('',#{point},#{way(V3::Z)},#{way(V3::X)})")
      rep = put.("ADVANCED_BREP_SHAPE_REPRESENTATION('#{@name}',(#{[home, *solids].join(',')}),#{room})")
      put.("SHAPE_DEFINITION_REPRESENTATION(#{shape},#{rep})")
      rows = list.each_with_index.map { |s, i| "##{i + 1}=#{s};" } + @rows.each_with_index.map { |s, i| "##{i + 101}=#{s};" }
      ['ISO-10303-21;', 'HEADER;', "FILE_DESCRIPTION(('Made with Cricket'),'2;1');", "FILE_NAME('#{@name}.step','#{Time.now.strftime('%Y-%m-%dT%H:%M:%S')}',(''),(''),'Cricket','Cricket','');",
       "FILE_SCHEMA(('AUTOMOTIVE_DESIGN { 1 0 10303 214 1 1 1 1 }'));", 'ENDSEC;', 'DATA;', *rows, 'ENDSEC;', 'END-ISO-10303-21;', ''].join("\r\n")
    end
  end
end
