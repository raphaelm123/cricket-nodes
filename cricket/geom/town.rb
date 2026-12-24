# frozen_string_literal: true

module Cricket
  # Streets, blocks, plots and simple buildings. Everything is worked out flat, with [x, y] corners
  # running anticlockwise, and only ever by cutting, so nothing can overlap.
  module Town
    MOST_BLOCKS = 1500
    MOST_PLOTS = 6000
    Street = Struct.new(:nx, :ny, :c, :half, :lines)

    module_function

    def area(poly) = Poly.area_2d(poly).abs

    # The pieces of a polygon with nx*x + ny*y between low and high.
    def strip(poly, nx, ny, low, high) = Poly.cut_2d(poly, nx, ny, high).flat_map { |p| Poly.cut_2d(p, -nx, -ny, -low) }

    def reach(poly, nx, ny) = poly.map { |x, y| (x * nx) + (y * ny) }.minmax

    # Moves all sides inwards. Gives every piece that is left, largest first.
    def inset(poly, d)
      return [poly] if d <= 0

      Curve::Offset.run(poly, true, -d.to_f).select { |l| Poly.area_2d(l).positive? }.map { |l| Poly.clean_2d(l) }.select { |l| l.size > 2 }.sort_by { |l| -area(l) }
    end

    # Layout of a site. o: options of the node.
    class Plan
      Block = Struct.new(:raw, :kerb, :inner, :park)
      attr_reader :site, :streets, :blocks, :plots, :fronts, :owners, :greens

      def initialize(site, o)
        @site = site
        @o = o
        @rng = Rng.new(o[:seed])
        @streets = []
        a = longest_side(site) + (o[:angle] * Math::PI / 180)
        @axis = [Math.cos(a), Math.sin(a)]
        @span = [0, 1].map { |k| site.map { |p| p[k] }.minmax }
        @tol = [@span.map { |l, h| h - l }.max * 1e-7, 1e-3].max
        cells = o[:pattern] == 'grid' ? grid : split(site, 0, [])
        cells = cells.map { |c| Poly.clean_2d(c) }.select { |c| c.size > 2 && Town.area(c) > 1 }
        @blocks = cells.map { |c| block(c) }
        open_parks
        @plots = []
        @fronts = []
        @owners = []
        @greens = []
        too_many_plots if @blocks.sum { |b| b.park ? 0 : b.inner.sum { |land| about(land) } } > MOST_PLOTS * 1.2
        @blocks.each_with_index { |b, k| divide(b, k) }
      end

      private

      def longest_side(poly)
        k = poly.each_index.max_by { |i| Math.hypot(poly[i][0] - poly[i - 1][0], poly[i][1] - poly[i - 1][1]) }
        Math.atan2(poly[k][1] - poly[k - 1][1], poly[k][0] - poly[k - 1][0])
      end

      def too_many(count) = count > MOST_BLOCKS && raise(CricketError, "This makes more than #{MOST_BLOCKS} blocks. Use larger blocks or a smaller site")

      def too_many_plots = raise(CricketError, "This makes more than #{MOST_PLOTS} plots. Use wider plots or a smaller site")

      # How many plots a piece of land gives, more or less. Laying them out takes far longer than this.
      def about(land)
        turn = -Fabrication.best_turn(land)
        low, high = Town.reach(land, Math.cos(turn), Math.sin(turn))
        from, to = Town.reach(land, -Math.sin(turn), Math.cos(turn))
        ((high - low) / @o[:plot]).round * (to - from > @o[:plot] * 1.7 ? 2 : 1)
      end

      # ---- streets --------------------------------------------------------------------

      def grid
        cells = [@site]
        ways = [[@axis, @o[:block_length]], [[-@axis[1], @axis[0]], @o[:block_depth]]]
        rows = ways.map { |(nx, ny), size| evenly(*Town.reach(@site, nx, ny), size) }
        too_many((rows[0].size + 1) * (rows[1].size + 1))
        ways.zip(rows).each do |((nx, ny), _), row|
          row.each do |c, half|
            street = Street.new(nx, ny, c, half, chords(@site, nx, ny, c))
            @streets << street unless street.lines.empty?
            cells = cells.flat_map { |p| Poly.cut_2d(p, nx, ny, c - half) + Poly.cut_2d(p, -nx, -ny, -c - half) }
          end
        end
        cells
      end

      # Middle and half width of the streets that part a length into equal blocks.
      def evenly(low, high, size)
        w = @o[:street]
        n = [((high - low + w) / (size + w)).round, 1].max
        too_many(n)
        main = n / 2
        extra = n > 1 ? @o[:main] - w : 0
        each = (high - low - ((n - 1) * w) - extra) / n
        return [] if n < 2 || each <= 0

        at = low
        (1...n).map do |k|
          half = (k == main ? @o[:main] : w) / 2.0
          at += each + half
          c = at + ((@rng.float - 0.5) * 0.6 * each * @o[:irregular])
          at += half
          [c, half]
        end
      end

      # Cuts a piece of land in two across its longer side, again and again.
      def split(poly, level, around)
        turn = -Fabrication.best_turn(poly) + (level.zero? ? @o[:angle] * Math::PI / 180 : 0)
        u = [Math.cos(turn), Math.sin(turn)]
        v = [-u[1], u[0]]
        ranges = [u, v].map { |a| Town.reach(poly, *a) }
        sizes = ranges.map { |a, b| b - a }
        long = sizes[0] >= sizes[1] ? 0 : 1
        ratio = [sizes[long] / @o[:block_length], sizes[1 - long] / @o[:block_depth]]
        return [poly] if ratio.max < 1.45 || level > 16

        k = ratio[0] >= ratio[1] ? long : 1 - long
        half = (level < 2 ? @o[:main] : @o[:street]) / 2.0
        return [poly] if sizes[k] < half * 6

        t = 0.5 + ((@rng.float - 0.5) * 0.5 * @o[:irregular])
        lean = (@rng.float - 0.5) * 0.7 * @o[:irregular]
        n = [u, v][k]
        along = [u, v][1 - k]
        n = [(n[0] * Math.cos(lean)) + (along[0] * Math.sin(lean)), (n[1] * Math.cos(lean)) + (along[1] * Math.sin(lean))]
        low, high = Town.reach(poly, *n)
        c = low + ((high - low) * t)
        street = Street.new(*n, c, half, chords(poly, *n, c).map { |l| reach_middle(l, around) })
        @streets << street
        too_many(@streets.size)
        near = around + [street]
        (Poly.cut_2d(poly, *n, c - half) + Poly.cut_2d(poly, -n[0], -n[1], -c - half))
          .map { |p| Poly.clean_2d(p) }.select { |p| p.size > 2 && Town.area(p) > 1 }.flat_map { |p| split(p, level + 1, near) }
      end

      # The pieces of the line nx*x + ny*y = c inside a polygon.
      def chords(poly, nx, ny, c)
        hits = []
        poly.each_with_index do |b, i|
          a = poly[i - 1]
          p = (a[0] * nx) + (a[1] * ny) - c
          q = (b[0] * nx) + (b[1] * ny) - c
          next if (p >= 0) == (q >= 0)

          s = p / (p - q)
          x = a[0] + ((b[0] - a[0]) * s)
          y = a[1] + ((b[1] - a[1]) * s)
          hits << [(y * nx) - (x * ny), x, y]
        end
        hits.sort.each_slice(2).filter_map { |a, b| [a.drop(1), b.drop(1)] if b && b[0] - a[0] > 1 }
      end

      # A street that ends at the side of another goes on to its middle.
      def reach_middle(line, around)
        a, b = line
        l = Math.hypot(b[0] - a[0], b[1] - a[1])
        d = [(b[0] - a[0]) / l, (b[1] - a[1]) / l]
        [[a, [-d[0], -d[1]]], [b, d]].map do |(x, y), (dx, dy)|
          on = around.reverse_each.find { |s| (((x * s.nx) + (y * s.ny) - s.c).abs - s.half).abs < @tol * 10 }
          den = on && ((dx * on.nx) + (dy * on.ny))
          far = on && den.abs > 0.2 ? (on.c - (x * on.nx) - (y * on.ny)) / den : 0
          far.between?(0, on ? on.half * 6 : 0) ? [x + (dx * far), y + (dy * far)] : [x, y]
        end
      end

      # ---- blocks ----------------------------------------------------------------------

      def block(raw)
        inner = Town.inset(raw, @o[:pavement]).select { |l| Town.area(l) > (@o[:plot]**2) * 0.1 }
        inner = [] if inner.sum { |l| Town.area(l) } > Town.area(raw)
        Block.new(raw, round_corners(raw), inner, false)
      end

      # Rounds the corners at the streets, as far as the pavement leaves room. Corners on the edge of the site stay.
      def round_corners(poly)
        most = @o[:pavement].positive? ? @o[:corner] : 0 # without a pavement the plots reach into the corners
        n = poly.size
        out = []
        n.times do |i|
          a = poly[i - 1]
          b = poly[i]
          c = poly[(i + 1) % n]
          la = Math.hypot(a[0] - b[0], a[1] - b[1])
          lc = Math.hypot(c[0] - b[0], c[1] - b[1])
          u = [(a[0] - b[0]) / la, (a[1] - b[1]) / la]
          v = [(c[0] - b[0]) / lc, (c[1] - b[1]) / lc]
          half = Math.acos(((u[0] * v[0]) + (u[1] * v[1])).clamp(-1.0, 1.0)) / 2
          inwards = (u[0] * v[1]) - (u[1] * v[0]) >= 0 # a dent, only found at the edge of the site
          r = [most, Math.tan(half) * [la, lc].min * 0.45].min
          r = [r, 0.7 * @o[:pavement] / (1 - Math.sin(half))].min if half < 1.5
          if r < 1 || inwards || half > 1.5 || Poly.distance_2d(@site, *b) < @tol * 10
            out << b
            next
          end
          far = r / Math.sin(half)
          m = [u[0] + v[0], u[1] + v[1]]
          l = Math.hypot(*m)
          ox = b[0] + (m[0] / l * far)
          oy = b[1] + (m[1] / l * far)
          from = Math.atan2(u[0], -u[1]) # square to the side we come along, pointing out
          sweep = Math::PI - (2 * half)
          steps = [(sweep / 0.3).ceil, 2].max
          (0..steps).each { |k| t = from + (sweep * k / steps); out << [ox + (r * Math.cos(t)), oy + (r * Math.sin(t))] }
        end
        out
      end

      def open_parks
        count = (@o[:parks] * @blocks.size).round
        return if count.zero?

        @rng.shuffle((0...@blocks.size).select { |k| @blocks[k].inner.any? }).first(count).each { |k| @blocks[k].park = true }
      end

      # ---- plots -----------------------------------------------------------------------

      def divide(block, number)
        return @greens << block.kerb if block.inner.empty?
        return @greens.concat(block.inner) if block.park

        wide = @o[:plot]
        block.inner.each do |land|
          turn = -Fabrication.best_turn(land)
          u = [Math.cos(turn), Math.sin(turn)]
          v = [-u[1], u[0]]
          low, high = Town.reach(land, *v)
          rows = high - low > wide * 1.7 ? [[low, (low + high) / 2, -1], [(low + high) / 2, high, 1]] : [[low, high, -1]]
          rows.each do |from, to, way|
            pieces = rows.size == 1 ? [land] : Town.strip(land, *v, from, to)
            pieces.each { |p| slices(p, u, wide) { |s| plot(s, [v[0] * way, v[1] * way], number) } }
          end
        end
      end

      # Slices of equal area, so that slanted ends do not give slivers.
      def slices(poly, axis, wide)
        poly = Poly.clean_2d(poly)
        whole = poly.size > 2 ? Town.area(poly) : 0
        return if whole < 1

        low, high = Town.reach(poly, *axis)
        n = [((high - low) / wide).round, 1].max
        too_many_plots if n + @plots.size > MOST_PLOTS

        shares = Array.new(n) { 1 + ((@rng.float - 0.5) * 0.9 * @o[:irregular]) }
        total = shares.sum
        want = 0.0
        cuts = [low - 1]
        shares.take(n - 1).each do |s|
          want += whole * s / total
          a = [cuts[-1], low].max
          b = high
          24.times do
            m = (a + b) / 2
            Poly.cut_2d(poly, *axis, m).sum { |p| Town.area(p) } < want ? a = m : b = m
            break if b - a < 0.01
          end
          cuts << ((a + b) / 2)
        end
        cuts << (high + 1)
        rest = [poly]
        cuts.drop(1).each_with_index do |c, k|
          last = k == n - 1
          (last ? rest : rest.flat_map { |p| Poly.cut_2d(p, *axis, c) }).each { |p| yield(p) }
          rest = last ? [] : rest.flat_map { |p| Poly.cut_2d(p, -axis[0], -axis[1], -c) }
        end
      end

      def plot(poly, out, number)
        poly = Poly.clean_2d(poly)
        return if poly.size < 3 || Town.area(poly) < 1

        turn = Fabrication.best_turn(poly)
        thin = Town.reach(poly, Math.sin(turn), Math.cos(turn)).then { |a, b| b - a }
        return @greens << poly if Town.area(poly) < (@o[:plot]**2) * 0.2 || thin < @o[:plot] * 0.35

        # The street is where the block ends: the side that looks out the most.
        k = poly.each_index.max_by do |i|
          (((poly[i][1] - poly[i - 1][1]) * out[0]) - ((poly[i][0] - poly[i - 1][0]) * out[1]))
        end
        @plots << poly
        @fronts << [(poly[k][0] + poly[k - 1][0]) / 2, (poly[k][1] + poly[k - 1][1]) / 2]
        @owners << number
      end
    end

    # ---- buildings --------------------------------------------------------------------------

    # Solid from outlines stacked on each other, each well inside the one below. levels has one height more than loops.
    def stack(loops, levels)
      verts = []
      faces = []
      holes = {}
      below = nil
      loops.each_with_index do |l, k|
        n = l.size
        o = verts.size
        verts.concat(l.map { |x, y| V3.new(x, y, levels[k]) }).concat(l.map { |x, y| V3.new(x, y, levels[k + 1]) })
        low = (o...(o + n)).to_a
        if below
          holes[faces.size] = [low.reverse]
          faces << below
        else faces << low.reverse
        end
        n.times { |i| j = (i + 1) % n; faces << [o + i, o + j, o + n + j, o + n + i] }
        below = low.map { |i| i + n }
      end
      faces << below
      Mesh.new(verts, faces, holes: holes)
    end

    # A rectangle of at most w x d, along the direction u, with its middle at `at`, made smaller until it fits.
    def rectangle(poly, at, u, w, d)
      v = [-u[1], u[0]]
      make = lambda do |s|
        [[-1, -1], [1, -1], [1, 1], [-1, 1]].map do |i, j|
          [at[0] + (((u[0] * i * w) + (v[0] * j * d)) * s / 2), at[1] + (((u[1] * i * w) + (v[1] * j * d)) * s / 2)]
        end
      end
      fits = ->(r) { r.all? { |x, y| Poly.inside_2d?(poly, x, y) } && !Poly.crossing_2d?(poly, r) }
      return nil unless Poly.inside_2d?(poly, *at)
      return make.(1) if fits.(make.(1))

      a = 0.0
      b = 1.0
      14.times { m = (a + b) / 2; fits.(make.(m)) ? a = m : b = m }
      a > 0.05 ? make.(a) : nil
    end

    KINDS = %w[bar courtyard tower stepped house].freeze
    Building = Struct.new(:kind, :solids, :roofs, :floors, :panes, :footprint, :floor_area, :storeys)

    # One building on a plot, or nil when nothing fits. base: height of the ground, top: height of the first floor.
    class Architect
      def initialize(plot, front, base, top, o, rng)
        @plot = plot
        @o = o
        @rng = rng
        @base = base
        @top = top
        @h = o[:floor_height]
        @land = Town.inset(plot, o[:setback]).first
        side = front ? nearest_side(front) : plot.each_index.max_by { |i| Math.hypot(plot[i][0] - plot[i - 1][0], plot[i][1] - plot[i - 1][1]) }
        a = plot[side - 1]
        b = plot[side]
        l = Math.hypot(b[0] - a[0], b[1] - a[1])
        @u = [(b[0] - a[0]) / l, (b[1] - a[1]) / l]
        @v = [-@u[1], @u[0]] # from the street into the plot
      end

      def build(kind, tall)
        low, high = [@o[:low], @o[:high]].minmax
        @storeys = (low + ((high - low) * tall)).round
        return nil unless @land && Town.area(@land) > (@o[:depth]**2) * 0.2

        kind = choose(tall) if kind == 'mixed'
        send(kind) || bar
      end

      private

      def nearest_side(p)
        @plot.each_index.min_by do |i|
          a = @plot[i - 1]
          b = @plot[i]
          Poly.distance_2d([a, b], *p) + (Math.hypot(((a[0] + b[0]) / 2) - p[0], ((a[1] + b[1]) / 2) - p[1]) * 1e-3)
        end
      end

      def choose(tall)
        by = @o[:depth]
        big = Town.area(@land) / (by * by)
        return 'house' if @storeys < 4 && big < 6
        return 'tower' if tall > 0.7 && big > 1.8 && @storeys > 6
        return 'courtyard' if big > 3 && @rng.float < 0.45

        @rng.float < 0.45 && @storeys > 3 && big > 2 ? 'stepped' : 'bar'
      end

      def levels(*counts)
        z = @top
        [@base] + counts.map { |n| z += n * @h }
      end

      def bar
        near, = Town.reach(@land, *@v)
        foot = Poly.cut_2d(@land, *@v, near + @o[:depth]).map { |p| Poly.clean_2d(p) }.select { |p| p.size > 2 }.max_by { |p| Town.area(p) } or return nil
        finish('bar', [[foot, @storeys]])
      end

      def courtyard
        # The wings get narrower on a small plot, down to about half the depth.
        turn = Fabrication.best_turn(@land)
        low, high = Town.reach(@land, Math.sin(turn), Math.cos(turn))
        wing = [@o[:depth], (high - low) * 0.3].min
        return nil if wing < @o[:depth] * 0.5

        yard = Town.inset(@land, wing).first or return nil
        return nil if Town.area(yard) < wing * wing * 0.5

        outer = @land.map { |x, y| V3.new(x, y, @base) }
        inner = yard.map { |x, y| V3.new(x, y, @base) }
        solid = Solids.prism(outer, [inner], V3.new(0, 0, levels(@storeys)[-1] - @base))
        finish('courtyard', [[@land, @storeys]], yard, solid)
      end

      def tower
        base = @o[:podium]
        up = @storeys - base
        return nil if up < 2

        room = base.zero? ? @land : Town.inset(@land, [@o[:depth] * 0.08, 500].max).first or return nil
        foot = Town.rectangle(room, middle(room), @u, @o[:depth] * 1.6, @o[:depth] * 1.6)
        return nil unless foot && Town.area(foot) > (@o[:depth]**2) * 0.5

        finish('tower', base.zero? ? [[foot, up]] : [[@land, base], [foot, up]])
      end

      def stepped
        steps = [@storeys, 4].min
        back = [@o[:depth] * 0.2, 300].max
        loops = [@land]
        while loops.size < steps
          l = Town.inset(loops[-1], back).first
          break if l.nil? || Town.area(l) < (@o[:depth]**2) * 0.4

          loops << l
        end
        return nil if loops.size < 2

        each = @storeys / loops.size
        finish('stepped', loops.each_with_index.map { |l, k| [l, each + (k < @storeys % loops.size ? 1 : 0)] })
      end

      def house
        near, far = Town.reach(@land, *@v)
        w = @o[:depth]
        d = w * 0.75
        c = middle(@land)
        # Close to the street, if there is room.
        to = near + [d / 2 * 1.02, (far - near) / 2].min - ((c[0] * @v[0]) + (c[1] * @v[1]))
        spot = [c[0] + (@v[0] * to), c[1] + (@v[1] * to)]
        foot = [Town.rectangle(@land, spot, @u, w, d), Town.rectangle(@land, c, @u, w, d)].compact.max_by { |r| Town.area(r).round }
        return nil if foot.nil? || Town.area(foot) < w * d * 0.35
        @storeys = @storeys.clamp(1, 3)
        b = finish('house', [[foot, @storeys]])
        b.roofs = [roof(foot, levels(@storeys)[-1])]
        b
      end

      # Pitched roof with the ridge along the longer side.
      def roof(foot, z)
        a, b, c, d = Curve::Offset.run(foot, true, [@o[:setback] * 0.8, @h * 0.15].min).first || foot
        a, b, c, d = b, c, d, a if Math.hypot(b[0] - a[0], b[1] - a[1]) < Math.hypot(c[0] - b[0], c[1] - b[1])
        high = z + (Math.hypot(d[0] - a[0], d[1] - a[1]) * 0.42)
        mid = ->(p, q) { V3.new((p[0] + q[0]) / 2, (p[1] + q[1]) / 2, high) }
        verts = [a, b, c, d].map { |x, y| V3.new(x, y, z) } + [mid.(b, c), mid.(d, a)]
        Mesh.new(verts, [[3, 2, 1, 0], [0, 1, 4, 5], [2, 3, 5, 4], [1, 2, 4], [3, 0, 5]])
      end

      def middle(poly) = Fabrication.roomiest([poly])

      # parts: [[outline, storeys], ...] from the ground up.
      def finish(kind, parts, yard = nil, solid = nil)
        solid ||= Town.stack(parts.map(&:first), levels(*parts.map(&:last)))
        b = Building.new(kind, [solid], [], [], nil, Town.area(parts[0][0]) - (yard ? Town.area(yard) : 0), 0.0, parts.sum(&:last))
        panes = [[], []]
        z = @top
        parts.each do |loop_, count|
          count.times do
            [loop_, yard].compact.each do |l|
              b.floors << Curve.new(l.map { |x, y| V3.new(x, y, z) }, closed: true)
              glaze(l, z, panes, l.equal?(yard) ? -1 : 1) if @o[:bay].positive?
            end
            b.floor_area += Town.area(loop_) - (yard ? Town.area(yard) : 0)
            z += @h
          end
        end
        b.panes = Mesh.new(*panes) if panes[1].any?
        b
      end

      # Panes just in front of the walls.
      def glaze(l, z, panes, way)
        verts, faces = panes
        out = [@o[:setback] * 0.5, 30].min
        z0 = z + (@h * 0.28)
        z1 = z + (@h * 0.84)
        l.each_with_index do |b, i|
          a = l[i - 1]
          long = Math.hypot(b[0] - a[0], b[1] - a[1])
          n = (long / @o[:bay]).floor
          next if n.zero?
          raise CricketError, 'This makes too many windows. Use a wider bay' if faces.size + n > 20_000

          dx = (b[0] - a[0]) / long
          dy = (b[1] - a[1]) / long
          ox = a[0] + (dy * out * way)
          oy = a[1] - (dx * out * way)
          each = long / n
          n.times do |k|
            s = each * (k + 0.2)
            e = each * (k + 0.8)
            o = verts.size
            verts << V3.new(ox + (dx * s), oy + (dy * s), z0) << V3.new(ox + (dx * e), oy + (dy * e), z0) <<
              V3.new(ox + (dx * e), oy + (dy * e), z1) << V3.new(ox + (dx * s), oy + (dy * s), z1)
            faces << (way.positive? ? [o, o + 1, o + 2, o + 3] : [o + 3, o + 2, o + 1, o])
          end
        end
      end
    end
  end
end
