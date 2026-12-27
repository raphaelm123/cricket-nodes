# frozen_string_literal: true

require_relative 'fabrication'

module Cricket
  # Counts what a design is made of. Every solid, copy or bar is a piece; equal pieces share a part number, however
  # they lie, also when one is the mirror image of the other.
  module PartsList
    MOST = 20_000

    # One piece: a shape and where it stands. item: which of the connected things it came from. name: of the copy itself.
    # place: moves the first shape of this kind onto this piece, perhaps as a mirror image.
    Piece = Struct.new(:shape, :xform, :item, :name, :part, :place, :mirrored)

    # A group of equal pieces.
    Part = Struct.new(:kind, :label, :pieces) do
      def count = pieces.size
      def mirrored = pieces.count(&:mirrored)
      def size = kind.size
      def volume = kind.volume || 0.0
      def weight = volume * (label.density || 0) / 1e9
    end
    Label = Struct.new(:name, :material, :density, :price, :folds)

    module_function

    # Everything that is inside copies, and copies inside copies, without making a single new mesh.
    def pieces(geometry)
      list = []
      geometry.each_with_index { |g, i| unpack(g, nil, i, nil, list) }
      raise CricketError, 'There are no parts to list' if list.empty?

      list
    end

    def unpack(shape, xform, item, name, list)
      case shape
      when Instance
        inner = xform ? xform * shape.xform : shape.xform
        shape.shape.each { |g| unpack(g, inner, item, shape.name || name || (shape.shape.title if shape.shape.is_a?(Original)), list) }
      when Mesh, Curve, Surface
        raise CricketError, "This makes more than #{MOST} pieces. List fewer at once" if list.size >= MOST

        list << Piece.new(shape, xform, item, name)
      else raise CricketError, "#{Coerce.describe(shape).capitalize} cannot be a part. Connect solids, copies, or curves for bars"
      end
    end

    # Gives every piece its part, in the order of the first pieces. labels: what else has to be the same, one for each piece.
    def group(pieces, labels, profile: nil, tolerance: 0.1, apart: false)
      known = Known.new(tolerance, profile)
      parts = {}
      pieces.each_with_index do |p, i|
        kind, p.place = known.find(p.shape, p.xform || Xform.identity)
        turned = kind.chiral? && p.place.determinant.negative?
        part = parts[[kind, labels[i], apart && turned]] ||= Part.new(kind, labels[i], [])
        part.pieces << p
        p.part = part
        p.mirrored = turned != (kind.chiral? && part.pieces[0].place.determinant.negative?)
      end
      parts.values
    end

    # Kinds of shapes seen so far. Copies of one shape are compared only once.
    class Known
      def initialize(tolerance, profile)
        @tolerance = tolerance
        @profile = profile
        @seen = {}.compare_by_identity
        @bins = {}
      end

      # [Kind, how to move the first of that kind onto this one].
      def find(shape, xform)
        # Only how a copy is stretched makes another shape, not where it is or how it is turned.
        x, y, z = xform.x, xform.y, xform.z
        stretch = [x.dot(x), y.dot(y), z.dot(z), x.dot(y), x.dot(z), y.dot(z)].map { |v| v.round(6) + 0.0 }
        kind, place = (@seen[shape] ||= {})[stretch] ||= begin
          plain = stretch == [1, 1, 1, 0, 0, 0]
          base = plain ? Xform.identity : xform
          # The list, the drawings and How it's made ask the same about the same shapes.
          kind = plain && shape.is_a?(Mesh) ? shape.kept[[:kind, @tolerance]] ||= Kind.new(shape, nil, nil, @tolerance) : Kind.new(shape, base, @profile, @tolerance)
          k, move = match(kind)
          [k, base.inverse * move]
        end
        [kind, xform * place]
      end

      private

      def match(kind)
        cell = (kind.reach / (4 * @tolerance)).floor
        (cell - 1..cell + 1).each do |c|
          (@bins[[kind.corners.size, c]] || []).each do |other|
            move = other.onto(kind) and return [other, move]
          end
        end
        (@bins[[kind.corners.size, cell]] ||= []) << kind
        [kind, Xform.identity]
      end
    end

    # A shape with everything that can be measured on it.
    class Kind
      TRIES = 4000
      MOST_WAYS = 40 # directions to try for the smallest box, and fewer for shapes with many corners

      attr_reader :corners, :reach, :area, :volume, :length

      def initialize(shape, xform, profile, tolerance)
        shape = shape.to_mesh if shape.is_a?(Surface)
        @shape = xform ? shape.transform(xform) : shape
        @tolerance = tolerance
        @profile = profile if shape.is_a?(Curve)
        raise CricketError, 'One of the parts is empty' if points.empty?

        measure
      end

      def bar? = @shape.is_a?(Curve)
      def closed? = @shape.closed ? true : false
      def points = bar? ? @shape.points : @shape.verts

      def measure
        if bar?
          @length = @shape.length
          @area = @profile ? (@profile.round * @length) + (@shape.closed ? 0 : 2 * @profile.area) : 0.0
          @volume = @profile ? @profile.area * @length : 0.0
          @corners = points
        else
          @area = @shape.area
          @volume = @shape.closed? ? @shape.volume.abs : nil
          @corners = real_corners
        end
        @middle = Poly.average(@corners)
        @arms = @corners.map { |p| p - @middle }
        @radii = @arms.map(&:length)
        @reach = @radii.max
      end

      # Points in the middle of a flat side or a straight edge say nothing about the shape.
      def real_corners
        sides = Array.new(@shape.verts.size) { [] }
        @shape.faces.each_index do |i|
          n = @shape.face_normal(i)
          @shape.loops(i).each { |l| l.each { |v| sides[v] << n if sides[v].size < 3 && sides[v].none? { |o| o.dot(n) > 0.99999 } } }
        end
        real = @shape.verts.each_index.select { |v| sides[v].size > 2 }.map { |v| @shape.verts[v] }
        real = @shape.verts if real.size < 4
        real.uniq { |p| p.to_a.map { |c| (c / @tolerance).round } }
      end

      # The move that lays this shape on an equal one, if need be by mirroring it. nil when they differ.
      def onto(other)
        return unless bar? == other.bar? && alike?(other)

        fits(other, 1) || (chiral? ? fits(other, -1) : nil)
      end

      def alike?(other)
        t = @tolerance
        return false if other.corners.size != @corners.size || (other.reach - @reach).abs > t

        return false if bar? && (other.closed? != closed? || (other.length - @length).abs > t * 4)
        return false if (sorted.zip(other.sorted).map { |a, b| (a - b).abs }.max || 0) > t

        rough = [@reach * t * 20, 1e-6].max
        (other.area - @area).abs <= rough + (@area * 1e-6) && other.volume.nil? == @volume.nil? && ((other.volume || 0) - (@volume || 0)).abs <= rough * @reach
      end

      def sorted = @sorted ||= @radii.sort

      # Does it differ from its own mirror image?
      def chiral? = @chiral.nil? ? @chiral = fits(self, -1).nil? : @chiral

      # Two corners and the middle fix how a shape is turned. Two corners that few others are like are tried on all their
      # likes, until all corners lie on those of the other.
      def fits(other, side)
        a, b = guides
        return move(Frame.new, Frame.new, 1, other) unless a

        if (found = Compiled.fits(numbers, other.numbers, a, b, side, @tolerance))
          i, j = found
          return i && move(frame_on(@arms[a], b && @arms[b]), frame_on(other.arms[i], b && other.arms[j]), side, other)
        end
        table = other.table
        from = frame_on(@arms[a], b && @arms[b])
        first = other.like(@radii[a])
        second = b ? other.like(@radii[b]) : [nil]
        want = b && @arms[a].dot(@arms[b])
        slack = b && (@tolerance * (@radii[a] + @radii[b] + @tolerance) * 2)
        tries = 0
        first.each do |i|
          p = other.arms[i]
          second.each do |j|
            q = j && other.arms[j]
            next if i == j || (q && (p.dot(q) - want).abs > slack)

            to = frame_on(p, q)
            return move(from, to, side, other) if covers?(from, to, side, table)
            next if (tries += 1) <= TRIES

            # A ball or the like. A copy has its corners in the same order, so that is looked at last; otherwise they count as different.
            to = frame_on(other.arms[a], b && other.arms[b])
            return covers?(from, to, side, table) ? move(from, to, side, other) : nil
          end
        end
        nil
      end

      def frame_on(p, q) = q ? Frame.new(V3::O, p, q) : Frame.from_normal(V3::O, p)

      def move(from, to, side, other)
        Xform.translate(other.middle) * to.to_xform * Xform.scale(V3::O, 1, 1, side) * from.to_xform.inverse * Xform.translate(-@middle)
      end

      protected

      attr_reader :arms, :radii, :middle

      def like(radius) = @radii.each_index.select { |i| (@radii[i] - radius).abs <= @tolerance }

      # For the compiled code.
      def numbers = @numbers ||= @arms.flat_map(&:to_a)

      # Corners by place, to look them up.
      def table
        @table ||= @arms.each_with_object({}) { |p, h| (h[cell(p.x, p.y, p.z)] ||= []) << p }
      end

      private

      def cell(x, y, z)
        s = @tolerance * 4
        [(x / s).floor, (y / s).floor, (z / s).floor]
      end

      def guides
        @guides ||= begin
          far = @radii.each_index.select { |i| @radii[i] > @reach * 0.3 }
          classes = far.group_by { |i| (@radii[i] / (@tolerance * 2)).round }.values.sort_by { |c| [c.size, -@radii[c[0]]] }
          a = classes.empty? ? nil : classes[0][0]
          b = a && classes.lazy.flat_map { |c| c }.find { |i| i != a && @arms[i].cross(@arms[a]).length > @radii[i] * @radii[a] * 0.2 }
          b ||= a && @arms.each_index.max_by { |i| @arms[i].cross(@arms[a]).length }.then { |i| @arms[i].cross(@arms[a]).length > @tolerance * @reach ? i : nil }
          [a, b]
        end
      end

      def covers?(from, to, side, table)
        t = @tolerance * 2
        t2 = t * t
        @arms.all? do |p|
          l = from.local(p)
          q = to.point(l.x, l.y, l.z * side)
          hit?(table, q, t, t2)
        end
      end

      def hit?(table, q, t, t2)
        s = @tolerance * 4
        x0, y0, z0 = cell(q.x - t, q.y - t, q.z - t)
        x1 = ((q.x + t) / s).floor
        y1 = ((q.y + t) / s).floor
        z1 = ((q.z + t) / s).floor
        (x0..x1).any? { |i| (y0..y1).any? { |j| (z0..z1).any? { |k| table[[i, j, k]]&.any? { |p| (p - q).length2 <= t2 } } } }
      end

      public

      # Length, width and thickness of the smallest box around it, however it lies.
      def size = box[0]

      # A straight round bar or tube, not a disc.
      def round? = !bar? && box && @round

      # The middle of that box: x along the length, the normal across the thickness.
      def frame = box[1]

      # From the middle to the top.
      def lift = bar? ? 0.0 : size[2] / 2

      def box = @box ||= bar? ? bar_box : solid_box

      def bar_box
        w, t = @profile ? @profile.size : [0.0, 0.0]
        mid = @shape.at(0.5)
        way = (@shape.at(0.51) - @shape.at(0.49)).normalize
        way = V3::X if way.zero?
        side = way.cross(V3::Z)
        side = V3::Y if side.length < 0.01
        [[@length, w, t], Frame.new(mid, way, -side)]
      end

      def solid_box
        best = nil
        ball = @reach - @radii.min < @reach * 0.005 && (@volume || 0) > 3.5 * (@reach**3)
        flat = @corners.flat_map(&:to_a) if Compiled.on?
        seen = nil
        list = ways
        list.each_with_index do |z, nth|
          f = Frame.from_normal(V3::O, z)
          # The first one is often enough.
          seen = nth.zero? ? Compiled.outlines(flat, [z]) : [nil, *Compiled.outlines(flat, list.drop(1))] if flat && nth < 2
          low, high, rim = seen && seen[nth] || outline_from(f, z)
          # A box in this direction is at least as large as the outline times the height.
          next if best && Poly.area_2d(rim).abs * [high - low, @tolerance].max * 0.95 > best[0]

          sides = rectangle(rim).map { |size, (x, y), twice| [size, (f.x * x) + (f.y * y), twice] }
          spans = [*sides, [high - low, z, low + high]]
          # A round bar drawn with 24 sides is as wide as its corners, on both sides.
          wide = round(rim)
          room = spans.map { |s,| [s, @tolerance].max }.reduce(:*) * (wide ? 0.95 : 1)
          spans[0][0] = spans[1][0] = wide if wide
          if best.nil? || better?(room, spans, *best)
            best = [room, spans]
            @round = !wide.nil? && high - low > wide
          end
          break if nth.zero? && plate?(z, low, high, spans)
        end
        round_bar(best[1]) unless @round
        spans = best[1].sort_by.with_index { |s, i| [-s[0].round(4), i] }
        middle = spans.sum(V3::O) { |_, way, twice| way * (twice / 2) }
        [ball ? [2 * @reach] * 3 : spans.map(&:first), Frame.new(middle, spans[0][1], spans[1][1])]
      end

      def outline_from(f, z)
        [*@corners.map { |p| p.dot(z) }.minmax, Fabrication.hull_2d(@corners.map { |p| l = f.local(p); [l.x.round(9), l.y.round(9)] })]
      end

      # The ends of a bar with many sides are small, so nobody may have looked at it from there yet.
      def round_bar(spans)
        size, way, = long = spans.max_by(&:first)
        f = Frame.from_normal(V3::O, way)
        wide = round(Fabrication.hull_2d(@corners.map { |p| l = f.local(p); [l.x.round(9), l.y.round(9)] }))
        return unless wide && size > wide

        @round = true
        spans.each { |s| s[0] = wide unless s.equal?(long) }
      end

      # Thin, with every corner on one of its two sides: no other direction can give a smaller box.
      def plate?(z, low, high, spans)
        t = high - low
        t * 5 < [spans[0][0], spans[1][0]].min && @corners.all? { |p| d = p.dot(z); d - low < 1e-4 || high - d < 1e-4 }
      end

      # The smallest rectangle around a flat outline, as two [size, direction, twice the middle].
      def rectangle(rim)
        best = nil
        rim.each_index do |i|
          (ax, ay), (bx, by) = rim.values_at(i - 1, i)
          l = Math.hypot(bx - ax, by - ay)
          next if l < 1e-9

          c = (bx - ax) / l
          s = (by - ay) / l
          spans = [[c, s], [-s, c]].map { |x, y| a, b = rim.map { |u, v| (u * x) + (v * y) }.minmax; [b - a, [x, y], a + b] }
          room = spans[0][0] * spans[1][0]
          best = [room, spans] if best.nil? || better?(room, spans, *best)
        end
        best ? best[1] : [[1.0, 0.0], [0.0, 1.0]].map { |x, y| [0.0, [x, y], 2 * ((rim[0][0] * x) + (rim[0][1] * y))] }
      end

      # A triangle with a right angle fits several boxes that are equally small: then the shortest one counts, however it lies.
      def better?(room, spans, other, others)
        near = other * 1e-5
        return room < other if (room - other).abs > near

        spans.map(&:first).max < (others.map(&:first).max * 0.99999)
      end

      # The diameter of a flat outline that is round, or nil.
      def round(rim)
        return if rim.size < 10

        cx, cy = Poly.centroid_2d(rim)
        low, high = rim.map { |x, y| Math.hypot(x - cx, y - cy) }.minmax
        # The two ends of a bar seen from the side are as far away as each other too, but with long lines between them.
        long = rim.each_index.map { |i| Math.hypot(rim[i][0] - rim[i - 1][0], rim[i][1] - rim[i - 1][1]) }.max
        2 * high if high - low < high * 0.005 && long < high * 0.7
      end

      # Directions square to the sides, the largest first, to the sides of the hull when there are not too many, and the
      # axes it was drawn on.
      def ways
        most = @corners.size > 60 ? MOST_WAYS / 4 : MOST_WAYS
        areas = Hash.new(0.0)
        @shape.faces.each_index do |i|
          n = @shape.face_normal(i)
          next if n.zero?

          areas[axis(n)] += @shape.face_area(i)
        end
        list = areas.sort_by { |_, a| -a }.first(most).map(&:first)
        list += hull_ways(most) if @corners.size.between?(4, 200)
        (list + [V3::Z, V3::Y, V3::X]).uniq { |n| n.to_a.map { |c| c.round(4) } }
      end

      def hull_ways(most)
        h = Solids.hull(@corners)
        h.faces.each_index.map { |i| [axis(h.face_normal(i)), h.face_area(i)] }.sort_by { |_, a| -a }.first(most).map(&:first)
      rescue CricketError
        [] # flat
      end

      def axis(n)
        n = -n if n.z < -1e-9 || (n.z.abs <= 1e-9 && (n.y < -1e-9 || (n.y.abs <= 1e-9 && n.x.negative?)))
        V3.new(*n.to_a.map { |c| c.round(6) + 0.0 }).normalize
      end
    end

    # The section of bars, from its outline and the outlines of its hollows.
    Section = Struct.new(:size, :area, :round) do
      def self.of(curves)
        return if curves.empty?

        raise CricketError, 'The profile must be a closed curve' unless curves.all?(&:closed)

        areas = curves.map { |c| Poly.area_vector(c.points) }
        k = areas.each_index.max_by { |i| areas[i].length }
        raise CricketError, 'The profile has no area' if areas[k].length < 1e-9

        flat = Poly.to_2d(curves[k].points, Frame.from_normal(V3::O, areas[k]))
        a = Fabrication.best_turn(flat)
        x = flat.map { |u, v| (u * Math.cos(a)) - (v * Math.sin(a)) }.minmax
        y = flat.map { |u, v| (u * Math.sin(a)) + (v * Math.cos(a)) }.minmax
        area = areas.each_with_index.sum { |v, i| i == k ? v.length : -v.length }
        raise CricketError, 'The hollows of the profile are larger than the profile' if area <= 0

        new([x[1] - x[0], y[1] - y[0]].sort.reverse, area, curves.sum(&:length))
      end
    end

    # Where the number of a piece goes: on the largest side of its box, the right way up.
    def label_plane(piece)
      f = piece.part.kind.frame
      x = piece.place.vector(f.x).normalize
      z = piece.place.vector(f.z).normalize
      z = -z unless ahead?(z.z, -z.y, z.x)
      x = -x unless ahead?(x.x, x.y, x.z)
      Frame.new(piece.place.point(f.origin) + (z * piece.part.kind.lift), x, z.cross(x))
    end

    # The first number that is not 0 is positive.
    def ahead?(*list) = list.find { |v| v.abs > 1e-6 }.to_f.positive?

    # ---- the list as a table ---------------------------------------------------------

    # The value of each piece of a part in the unit it is sold by.
    AMOUNTS = {
      'piece' => ->(_) { 1.0 }, 'kg' => ->(p) { p.weight }, 'm' => ->(p) { p.size[0] / 1e3 },
      'm2' => ->(p) { p.size[0] * p.size[1] / 1e6 }, 'm3' => ->(p) { p.volume / 1e9 }
    }.freeze

    def cost(part, per) = (part.label.price || 0) * AMOUNTS.fetch(per).(part)

    # Columns: [heading, value of a part, decimals or :text, total?]. Only those that say something.
    def columns(parts, numbers, per, decimals)
      show = [['No', ->(p) { numbers[p] }, :text]]
      show << ['Name', ->(p) { p.label.name }, :text] if parts.any? { |p| p.label.name }
      show << ['Material', ->(p) { p.label.material }, :text] if parts.any? { |p| p.label.material }
      show << ['Count', ->(p) { p.count }, 0, true]
      show << ['Mirrored', ->(p) { p.mirrored }, 0, true] if parts.any? { |p| p.mirrored.positive? }
      %w[Length Width Thickness].each_with_index { |t, i| show << ["#{t} mm", ->(p) { p.size[i] }, decimals] if parts.any? { |p| p.size[i].positive? } }
      sums = [['Area m2', ->(p) { p.kind.area * p.count / 1e6 }], ['Volume m3', ->(p) { p.volume * p.count / 1e9 }],
              ['Weight kg', ->(p) { p.weight * p.count }], ['Cost', ->(p) { cost(p, per) * p.count }]]
      sums.each do |title, value|
        values = parts.map(&value)
        next if values.all?(&:zero?)

        show << [title, value, title == 'Cost' ? 2 : digits(values), true]
      end
      show
    end

    # Enough decimals for four figures of the total, and for something of the smallest part.
    def digits(values) = [3 - Math.log10(values.sum).floor, -Math.log10(values.select(&:positive?).min).floor].max.clamp(1, 6)

    # Rows of text: heading, one for each part, totals. align: true for columns of numbers.
    Table = Struct.new(:head, :rows, :total, :align)

    def table(parts, numbers, per, decimals)
      show = columns(parts, numbers, per, decimals)
      write = ->(v, places) { places == :text ? v.to_s : format("%.#{places}f", v) }
      rows = parts.map { |p| show.map { |_, value, places| write.(value.(p), places) } }
      total = show.map { |_, value, places, add| add ? write.(parts.sum { |p| value.(p) }, places) : '' }
      total[0] = 'Total'
      Table.new(show.map(&:first), rows, total, show.map { |c| c[2] != :text })
    end

    def text(table)
      all = [table.head, *table.rows, table.total].compact
      wide = table.head.each_index.map { |c| all.map { |r| r[c].size }.max }
      line = ->(r) { r.each_with_index.map { |v, c| table.align[c] ? v.rjust(wide[c]) : v.ljust(wide[c]) }.join('  ').rstrip }
      rule = '-' * (wide.sum + (2 * (wide.size - 1)))
      [line.(table.head), rule, *table.rows.map(&line), *(table.total && [rule, line.(table.total)])].join("\n")
    end

    # Without the totals, so that a spreadsheet can add up and sort by itself.
    def csv(table, separator)
      quote = ->(v) { v.match?(/[#{Regexp.escape(separator)}"\r\n]|\A\s|\s\z/) ? "\"#{v.gsub('"', '""')}\"" : v }
      [table.head, *table.rows].map { |r| r.map(&quote).join(separator) }.join("\r\n") + "\r\n"
    end

    # The table as [letters, rules]: curves on a plane, whose origin is the upper left corner.
    def draw(table, title, plane, height)
      all = [table.head, *table.rows, table.total].compact
      gap = height * 0.9
      wide = table.head.each_index.map { |c| all.map { |r| width(r[c], height) }.max + (2 * gap) }
      wide[-1] += [width(title, height * 1.4) + (2 * gap) - wide.sum, 0].max
      full = wide.sum
      step = height * 2.2
      edges = wide.each_with_object([0.0]) { |w, e| e << (e[-1] + w) }
      letters = []
      rules = []
      rule = ->(x0, y0, x1, y1) { rules << Curve.new([plane.point(x0, y0), plane.point(x1, y1)]) }
      put = ->(t, x, y, h) { letters.concat(Fabrication::Strokes.write(t, plane.at(plane.point(x, y)), h, false)) }
      y = 0.0
      unless title.empty?
        put.(title, gap, -height * 2.1, height * 1.4)
        y = -height * 3
      end
      top = y
      rule.(0, 0, full, 0) unless title.empty?
      rule.(0, y, full, y)
      all.each_with_index do |r, i|
        rule.(0, y, full, y) if table.total && i == all.size - 1
        r.each_with_index do |v, c|
          x = table.align[c] ? edges[c + 1] - gap - width(v, height) : edges[c] + gap
          put.(v, x, y - ((step + height) / 2), height) unless v.empty?
        end
        y -= step
        rule.(0, y, full, y) if i.zero? || i == all.size - 1
      end
      edges[1..-2].each { |x| rule.(x, top, x, y) }
      [0, full].each { |x| rule.(x, 0, x, y) }
      [letters, rules]
    end

    def width(text, height)
      strokes = Fabrication::Strokes
      letters = text.tr(*strokes::PLAIN).each_char.map { |c| strokes.glyph(c)[0] }
      (letters.sum + (strokes::GAP * [letters.size - 1, 0].max)) * height / 6
    end

  end

  # Cuts bars of given lengths from stock with as little waste as possible.
  module CutList
    MOST = 5000
    TRIES = 60_000
    EXACT = 40 # up to this many bars the best answer is looked for

    # What to cut from one bar of stock: indices into the lengths, and what is left.
    Bar = Struct.new(:items, :rest)
    Plan = Struct.new(:bars, :best) # best: nothing better is possible

    module_function

    # Every cut takes `saw`. The last piece needs none when it ends where the stock ends.
    def run(lengths, stock, saw)
      sizes = lengths.map { |l| units(l + saw) }
      room = units(stock + saw)
      least = [(sizes.sum / room.to_f).ceil, sizes.count { |s| s > room / 2 }].max
      order = sizes.each_index.sort_by { |i| [-sizes[i], i] }
      plans = [fullest(order, sizes, room), first_fit(order, sizes, room)]
      plan = plans.min_by.with_index { |p, i| [p.size, i] }
      best = plan.size == least
      if !best && sizes.size <= EXACT
        search = Search.new(order, sizes, room, plan.size)
        plan = search.found || plan
        best = search.finished
      end
      bars = plan.map { |items| Bar.new(items.sort_by { |i| [-sizes[i], i] }, [stock - items.sum { |i| lengths[i] } - (saw * items.size), 0.0].max) }
      Plan.new(bars.sort_by.with_index { |b, i| [b.rest, i] }, best)
    end

    # Whole hundredths of a millimetre, so that sums are exact.
    def units(length) = (length * 100).round

    def first_fit(order, sizes, room)
      bars = []
      order.each do |i|
        bar = bars.find { |b| b[1] >= sizes[i] } || [[], room].tap { |b| bars << b }
        bar[0] << i
        bar[1] -= sizes[i]
      end
      bars.map(&:first)
    end

    # Fills one bar after another as full as can be, each beginning with the longest piece that is left.
    def fullest(order, sizes, room)
      left = order.dup
      bars = []
      until left.empty?
        first = left.shift
        more = fill(left, sizes, room - sizes[first])
        left -= more
        bars << [first, *more]
      end
      bars
    end

    # The pieces that together come closest to `room`.
    def fill(list, sizes, room)
      best = []
      most = 0
      tries = 0
      tails = list.reverse.each_with_object([0]) { |i, t| t << (t[-1] + sizes[i]) }.reverse
      go = lambda do |at, taken, sum|
        if sum > most
          most = sum
          best = taken.dup
        end
        k = at
        while k < list.size
          return if most == room || (tries += 1) > 3000 || sum + tails[k] <= most

          s = sizes[list[k]]
          if sum + s <= room
            taken << list[k]
            go.(k + 1, taken, sum + s)
            taken.pop
          end
          k += 1
          k += 1 while k < list.size && sizes[list[k]] == s # equal pieces give the same again
        end
      end
      go.(0, [], 0)
      best
    end

    # Looks for a plan with fewer bars than `limit` by trying all that could be better, up to a number of tries.
    class Search
      attr_reader :found, :finished

      def initialize(order, sizes, room, limit)
        @sizes = sizes
        @room = room
        @tries = 0
        @finished = true
        total = sizes.sum
        # One bar fewer each time, until that fails.
        while limit > 1 && total <= (limit - 1) * room && (plan = pack(order, limit - 1, ((limit - 1) * room) - total))
          @found = plan
          limit = plan.size
        end
        @finished = @tries <= TRIES
      end

      private

      # Fits `left` into so many bars, wasting no more than `spare`. Each bar begins with the longest piece left.
      def pack(left, bars, spare)
        return [] if left.empty?
        return if bars.zero? || (@tries += 1) > TRIES

        first, *rest = left
        each_filling(rest, @room - @sizes[first], spare) do |more, waste|
          plan = pack(rest - more, bars - 1, spare - waste)
          return [[first, *more], *plan] if plan
          return if @tries > TRIES
        end
        nil
      end

      # Every way to fill the room that wastes no more than allowed, fullest first. When a piece that still fits is left
      # out, another way is at least as good.
      def each_filling(list, room, spare)
        ways = []
        go = lambda do |at, taken, free|
          ways << [taken.dup, free] if free <= spare && (list - taken).none? { |i| @sizes[i] <= free }
          k = at
          while k < list.size
            return if (@tries += 1) > TRIES

            s = @sizes[list[k]]
            if s <= free
              taken << list[k]
              go.(k + 1, taken, free - s)
              taken.pop
            end
            k += 1
            k += 1 while k < list.size && @sizes[list[k]] == s
          end
        end
        go.(0, [], room)
        ways.uniq { |t, _| t.map { |i| @sizes[i] } }.sort_by.with_index { |(_, w), i| [w, i] }.each { |t, w| yield t, w }
      end
    end

    # A plan put into words and drawn. which: for each piece the number of its length.
    class Sheet
      def initialize(plan, which, lengths, names, stock, saw, trim)
        @plan = plan
        @which = which
        @lengths = lengths
        @names = names
        @stock = stock
        @saw = saw
        @trim = trim
      end

      def waste = 100 * (1 - (@which.sum { |k| @lengths[k] } / (@stock * @plan.bars.size).to_f))

      # Bars that are cut the same way: [how many, lengths by number, what is left].
      def ways
        @ways ||= @plan.bars.group_by { |b| b.items.map { |i| @which[i] } }.map { |cut, bars| [bars.size, cut, bars[0].rest] }.sort_by.with_index { |(n, _, _), i| [-n, i] }
      end

      def show(length) = Coerce.text(length.to_f.round(1))
      def label(k) = @names ? "#{@names[k]}: #{show(@lengths[k])}" : show(@lengths[k])

      def text
        head = "#{Fabrication.count(@plan.bars.size, 'bar')} of #{show(@stock)} mm for #{Fabrication.count(@which.size, 'piece')}, #{format('%.1f', waste)} % waste"
        rows = ways.map do |n, cut, rest|
          "#{n} x  #{cut.chunk_while { |a, b| a == b }.map { |c| "#{c.size} x #{label(c[0])}" }.join('  +  ')}   (#{show(rest)} left)"
        end
        [head, @plan.best ? 'Fewer bars are not possible' : 'Perhaps one or two bars fewer are possible', '', *rows].join("\n")
      end

      def csv(separator)
        rows = ways.map { |n, cut, rest| [n.to_s, cut.map { |k| show(@lengths[k]) }.join(' + '), *(@names && [cut.map { |k| @names[k] }.join(' + ')]), show(rest)] }
        head = ['Bars', 'Pieces mm', *(@names && ['Names']), 'Left mm']
        PartsList.csv(PartsList::Table.new(head, rows, nil, nil), separator)
      end

      # Ways of cutting under each other, with the number of bars in front.
      def draw(plane, height, scale)
        out = { pieces: [], offcuts: [], lines: [] }
        size = height * 0.4
        ahead = ways.map { |n, _, _| PartsList.width("#{n} x", size) }.max + (height * 0.6)
        ways.each_with_index do |(n, cut, rest), row|
          y = -row * height * 1.5
          box = lambda do |from, long|
            x = ahead + (from * scale)
            Curve.new([[x, y - height], [x + (long * scale), y - height], [x + (long * scale), y], [x, y]].map { |u, v| plane.point(u, v) }, closed: true)
          end
          write = ->(words, x, v, h, mid) { out[:lines].concat(Fabrication::Strokes.write(words, plane.at(plane.point(x, v)), h, mid)) }
          write.("#{n} x", 0, y - ((height + size) / 2), size, false)
          at = @trim
          cut.each do |k|
            l = @lengths[k]
            out[:pieces] << box.(at, l)
            words = label(k)
            h = [size, size * l * scale * 0.85 / PartsList.width(words, size)].min
            write.(words, ahead + ((at + (l / 2.0)) * scale), y - (height / 2), h, true) if h > size * 0.3
            at += l + @saw
          end
          out[:offcuts] << box.(at, @stock - @trim - at) if rest > 0.05
        end
        out
      end
    end
  end
end
