# frozen_string_literal: true

require_relative 'cutting'
require_relative 'fabrication'

module Cricket
  # Files for a CNC router. Every depth gets a layer of its own that says how deep to go, every drill its own layer, and
  # inside corners get room for a round bit. The part lies flat, z is up, and only straight walls and level floors count.
  module Router
    LEVEL = 0.99999 # a face that looks this far up or down is level
    SMALL = 0.01    # mm
    COLOURS = [30, 40, 50, 60, 70, 100, 130, 150, 190, 210].freeze # DXF colours for pockets
    HEX = %w[#ff7f00 #ffbf00 #c9c900 #bfff00 #7fff00 #00ff3f #00ffff #007fff #7f00ff #ff00ff].freeze
    # layers: name => shapes. deep: { layer => mm }. narrow: corners without room for a dogbone.
    Plan = Struct.new(:layers, :notes, :deep, :narrow, keyword_init: true) do
      def blind = layers.select { |k, _| k.start_with?('POCKET') || k.include?('DEEP') }
    end

    module_function

    def mesh_of(shape) = (shape.is_a?(Surface) ? shape.to_mesh : shape)

    # Why a router with a straight bit cannot make this shape, or nil.
    def trouble(mesh)
      return 'has too much detail for a router file' if mesh.faces.size > 20_000

      sloped = level = 0.0
      mesh.faces.each_index do |i|
        z = mesh.face_normal(i).z.abs
        a = mesh.face_area(i)
        level += a if z > LEVEL
        sloped += a if z.between?(0.01, LEVEL)
      end
      return 'has no level side' if level.zero?
      return 'has sloping or rounded faces, which a straight router bit cannot make' if sloped > level * 0.002

      up = areas(mesh, 1).values.sum
      'has a hollow under an edge, which a straight router bit cannot reach' if up > silhouette_area(mesh) * 1.001
    end

    # Height of each level => area of the faces there that look up (1) or down (-1).
    def areas(mesh, way)
      mesh.faces.each_index.with_object(Hash.new(0.0)) do |i, h|
        n = mesh.face_normal(i).z * way
        h[(mesh.verts[mesh.faces[i][0]].z / SMALL).round] += mesh.face_area(i) if n > LEVEL
      end
    end

    # Levels between the top and the bottom that can be milled from above (1) or from below (-1).
    def floors(mesh, way = 1)
      low, high = mesh.verts.map(&:z).minmax
      far = way.positive? ? high : low
      areas(mesh, way).select { |z, a| (far - (z * SMALL)).abs > 0.05 && a > 0.01 }.keys
    end

    # The part with its hollows up, as far as they can be. Turned over its length.
    def hollows_up(mesh)
      up, down = [1, -1].map { |w| (l = floors(mesh, w)).sum { |z| areas(mesh, w)[z] } }
      down > up ? turned(mesh) : mesh
    end

    def turned(mesh) = mesh.transform(Xform.new([V3::X, V3[0, -1, 0], V3[0, 0, -1], V3::O]))

    def silhouette_area(mesh) = silhouette(mesh).sum { |outer, holes| Poly.area_2d(outer).abs - holes.sum { |h| Poly.area_2d(h).abs } }

    # Everything the part covers, seen from above: [[outline, holes], ...]
    def silhouette(mesh)
      areas(mesh, 1).keys.map { |z| region(mesh, z) }.reduce(nil) do |sum, r|
        next r unless sum

        curves = ->(list) { list.map { |l| Curve.new(l.map { |x, y| V3.new(x, y) }, closed: true) } }
        a, b = [sum, r].map { |g| [curves.(g.map(&:first)), curves.(g.flat_map(&:last))] }
        Fabrication.combine(*a, *b, 'union').map { |o, hs| [o, *hs].map { |c| c.points.map { |p| [p.x, p.y] } }.then { |l| [l[0], l[1..]] } }
      end || []
    end

    # The faces on one level that look up: [[outline, holes], ...]
    def region(mesh, level) = grouped(mesh, rims(mesh, level)).map { |o, hs| [o, *hs].map { |l| l.map { |v| [mesh.verts[v].x, mesh.verts[v].y] } }.then { |l| [l[0], l[1..]] } }

    def rims(mesh, level)
      edges = {}
      mesh.faces.each_index do |i|
        next unless mesh.face_normal(i).z > LEVEL && (mesh.verts[mesh.faces[i][0]].z / SMALL).round == level

        mesh.loops(i).each { |l| l.each_with_index { |a, q| edges[[a, l[(q + 1) % l.size]]] = true } }
      end
      Fabrication.loops(edges.each_key.reject { |a, b| edges[[b, a]] }, mesh.verts.map { |p| [p.x, p.y] })
    end

    def grouped(mesh, loops) = Fabrication.group(loops, mesh.verts.map { |p| [p.x, p.y] })

    # What to mill from above. drill: round holes up to this diameter are drilled. bit: its diameter, for the corners.
    # through: also cut the part loose.
    def plan(shape, bit: 6.0, drill: 12.0, bones: true, through: true)
      mesh = mesh_of(shape).weld(1e-3).compact
      out = Plan.new(layers: {}, notes: [], deep: {}, narrow: 0)
      top = mesh.verts.map(&:z).max
      whole = silhouette(mesh)
      if through
        whole.each do |outer, holes|
          put(out, 'OUTSIDE', outer, :outside, bit, bones)
          holes.each do |h|
            c = Cutting.trace(h, true) or next
            next add(out, "DRILL_#{size(c.r * 2)}", c, nil) if c.is_a?(Cutting::Circle) && c.r * 2 <= drill + 1e-6

            put(out, 'INSIDE', h, :inside, bit, bones)
          end
        end
      end
      higher = neighbours(mesh)
      floors(mesh).sort.reverse_each do |z|
        depth = top - (z * SMALL)
        grouped(mesh, rims(mesh, z)).each do |outer, holes|
          ring = outer.map { |v| [mesh.verts[v].x, mesh.verts[v].y] }
          c = Cutting.trace(ring, true) or next
          inner = holes.select { |h| higher.(h, z * SMALL) } # the others are where it goes deeper
          if c.is_a?(Cutting::Circle) && c.r * 2 <= drill + 1e-6 && inner.empty?
            add(out, "DRILL_#{size(c.r * 2)}_DEEP_#{size(depth)}", c, depth)
          else
            layer = "POCKET_#{size(depth)}"
            open_ends(ring, whole, bit).each { |r| put(out, layer, r, :inside, bit, bones, depth, whole) }
            inner.each { |h| put(out, layer, h.map { |v| [mesh.verts[v].x, mesh.verts[v].y] }, :outside, bit, bones, depth) }
          end
        end
      end
      out
    end

    # DXF layer names have no dots: 9.5 is written 9_5MM.
    def size(mm) = "#{Cutting.short(mm.round(2)).tr('.', '_')}MM"

    def add(plan, layer, shape, depth)
      (plan.layers[layer] ||= []) << shape
      plan.deep[layer] = depth
    end

    # Where a hollow comes out at the edge of the part, the bit goes on past that edge, or it leaves a lip there.
    def open_ends(ring, whole, bit)
      ring = ring.reverse if Poly.area_2d(ring).negative?
      out = ring.each_index.filter_map do |i|
        a, b = ring[i], ring[(i + 1) % ring.size]
        l = Math.hypot(b[0] - a[0], b[1] - a[1])
        next if l < 0.05

        x, y = (b[1] - a[1]) / l, (a[0] - b[0]) / l # away from the hollow
        next if covered?(whole, ((a[0] + b[0]) / 2) + (x * 0.05), ((a[1] + b[1]) / 2) + (y * 0.05))

        Curve.new([a, [a[0] + (x * bit), a[1] + (y * bit)], [b[0] + (x * bit), b[1] + (y * bit)], b].map { |p| V3.new(*p) }, closed: true)
      end
      return [ring] if out.empty?

      main = Curve.new(ring.map { |x, y| V3.new(x, y) }, closed: true)
      Fabrication.combine([main], [], out, [], 'union').map { |o, _| o.points.map { |p| [p.x, p.y] } }
    end

    def covered?(whole, x, y) = whole.any? { |o, hs| Poly.inside_2d?(o, x, y) && hs.none? { |h| Poly.inside_2d?(h, x, y) } }

    def put(plan, layer, ring, side, bit, bones, depth = nil, whole = nil)
      s = Cutting.trace(ring, true, smooth: true) or return
      if bones && s.is_a?(Cutting::Path)
        # Corners in the air, beside the part, need no room.
        s, narrow = dogbones(s, side, bit / 2.0) { |x, y| whole.nil? || [[0.1, 0.07], [-0.1, 0.07], [0.1, -0.07], [-0.1, -0.07]].count { |p, q| covered?(whole, x + p, y + q) } > 2 }
        plan.narrow += narrow
      end
      add(plan, layer, s, depth)
    end

    # Tells whether the walls along a loop go up from this height.
    def neighbours(mesh)
      beside = {}
      mesh.faces.each_index { |i| mesh.loops(i).each { |l| l.each_with_index { |a, q| beside[[a, l[(q + 1) % l.size]]] = i } } }
      lambda do |ring, z|
        ring.each_index.any? do |q|
          f = beside[[ring[(q + 1) % ring.size], ring[q]]]
          f && mesh.points_of(mesh.faces[f]).any? { |p| p.z > z + 0.05 }
        end
      end
    end

    # A round bit leaves material in sharp corners it goes into. There it gets a bite that reaches the corner itself.
    # side: where the bit runs. => [path, corners without room]
    def dogbones(path, side, radius)
      pts = path.points
      n = pts.size
      left = Cutting::Kerf.area(path).positive? == (side == :inside) # which turns are too sharp for the bit
      out = []
      narrow = 0
      n.times do |i|
        a, v, b = pts[i - 1], pts[i], pts[(i + 1) % n]
        next out << v.dup unless a[2].zero? && v[2].zero?

        l1 = Math.hypot(v[0] - a[0], v[1] - a[1])
        l2 = Math.hypot(b[0] - v[0], b[1] - v[1])
        d1 = [(v[0] - a[0]) / l1, (v[1] - a[1]) / l1]
        d2 = [(b[0] - v[0]) / l2, (b[1] - v[1]) / l2]
        turn = Math.atan2((d1[0] * d2[1]) - (d1[1] * d2[0]), (d1[0] * d2[0]) + (d1[1] * d2[1]))
        next out << v.dup if turn.abs < 0.35 || turn.positive? != left || (block_given? && !yield(v[0], v[1]))

        half = (Math::PI - turn.abs) / 2
        reach = 2 * radius * Math.cos(half)
        if reach > [l1, l2].min * 0.48
          narrow += 1
          next out << v.dup
        end
        out << [v[0] - (d1[0] * reach), v[1] - (d1[1] * reach), (turn <=> 0) / Math.tan(half)]
        out << [v[0] + (d2[0] * reach), v[1] + (d2[1] * reach), 0.0]
      end
      [Cutting::Path.new(out, true), narrow]
    end

    # One sheet with parts, ready to be saved.
    class Sheet < Cutting::Sheet
      attr_accessor :narrow

      def initialize
        @layers = Hash.new { |h, k| h[k] = [] }
        @notes = []
        @narrow = 0
      end

      def take(plan)
        plan.layers.each { |k, l| @layers[k].concat(l) }
        @narrow += plan.narrow
      end

      def cut = @layers.reject { |k, _| %w[ENGRAVE SHEET].include?(k) }.values.flatten

      # Drills first, then pockets, inside before outside: so a part is only loose when everything else is done.
      def tidy!
        order = ->(k) { [%w[ENGRAVE DRILL POCKET INSIDE OUTSIDE SHEET].index { |s| k.start_with?(s) } || 9, k[/\d+/].to_i, k] }
        @layers = @layers.reject { |_, l| l.empty? }.sort_by { |k, _| order.(k) }.to_h
        @layers.transform_values! { |l| l.uniq(&:key).sort_by { |s| s.closed? ? s.area : -1 } }
        self
      end

      def look(layer)
        return Cutting::LAYERS[layer] if Cutting::LAYERS.key?(layer)
        return [1, '#ff0000'] if layer == 'OUTSIDE'
        return [6, '#d000d0'] if layer == 'INSIDE'

        k = @layers.keys.reject { |q| %w[OUTSIDE INSIDE ENGRAVE SHEET].include?(q) }.index(layer).to_i % COLOURS.size
        [COLOURS[k], HEX[k]]
      end

      def report = @layers.except('SHEET').map { |k, l| "#{k}: #{Fabrication.count(l.size, k.start_with?('DRILL') ? 'hole' : 'outline')}" }.join("\n")
    end
  end
end
