# frozen_string_literal: true

require_relative 'mesh'
require_relative 'subdivide'

module Cricket
  # Beta. Straight bars that meet in joints: how far they move and how hard they work under a load.
  # For comparing early ideas only, never for structural design.
  #
  # Linear static analysis: small movements, straight elastic bars (Euler-Bernoulli), 6 movements in every
  # joint, or 3 when the joints are hinges. Inside, everything is in N and mm (so MPa for stress); a load in
  # kN/m is the same number in N/mm.
  module Structure
    NOTE = 'Beta: for comparing ideas only, not for structural design'
    GRAVITY = 9.81
    MOST_BARS = 6000
    MOST_WORK = 120_000_000 # multiplications in one solve: some ten seconds on a busy computer
    SOFT = 1e-11 # a joint that keeps less than this part of its stiffness is free to move
    BEND = Math.cos(30 * Math::PI / 180) # lines that bend more than this end a buckling length

    # Strengths are design values: the load is taken as given. Timber: characteristic values x 0.8 / 1.3 (1.25 for glulam).
    # For buckling: bow = how crooked real bars are (nil: by the shape), stocky = slenderness below which nothing buckles,
    # soft = how much sooner it buckles than the average stiffness says, counted against the design strength.
    # Steel EN 1993-1-1 6.3.1, timber EN 1995-1-1 6.3.2 (5% stiffness: 7400 and 9600 MPa), aluminium EN 1999-1-1 6.3.1 class A.
    Material = Struct.new(:name, :e, :g, :density, :bend, :pull, :push, :bow, :stocky, :soft)
    MATERIALS = [
      Material.new('steel S235', 210_000.0, 81_000.0, 7850.0, 235.0, 235.0, 235.0, nil, 0.2, 1.0),
      Material.new('steel S355', 210_000.0, 81_000.0, 7850.0, 355.0, 355.0, 355.0, nil, 0.2, 1.0),
      Material.new('timber C24', 11_000.0, 690.0, 420.0, 14.8, 8.9, 12.9, 0.2, 0.3, 21 / 7400.0 * 11_000 / 12.9),
      Material.new('glulam GL24h', 11_500.0, 650.0, 420.0, 15.4, 12.3, 15.4, 0.1, 0.3, 24 / 9600.0 * 11_500 / 15.4),
      Material.new('aluminium 6082-T6', 70_000.0, 27_000.0, 2700.0, 227.0, 227.0, 227.0, 0.2, 0.1, 1.1)
    ].to_h { |m| [m.name, m] }.freeze

    # The shape of a bar cut across. Local y points sideways, z along the height.
    class Section
      KINDS = ['round tube', 'square tube', 'solid round', 'rectangle', 'I-beam'].freeze
      attr_reader :kind, :width, :height, :thickness, :flange, :material, :area, :iy, :iz, :j, :wy, :wz

      def initialize(kind, width, height, thickness, flange, material)
        @kind = kind
        @material = material
        @width = b = width.to_f
        @height = h = round? ? b : height.to_f
        @thickness = t = thickness.to_f
        @flange = f = flange.to_f
        check
        case kind
        when 'round tube', 'solid round'
          d = kind == 'solid round' ? 0.0 : b - (2 * t)
          @area = Math::PI / 4 * ((b * b) - (d * d))
          @iy = @iz = Math::PI / 64 * ((b**4) - (d**4))
          @j = 2 * @iy
        when 'square tube'
          p = b - (2 * t)
          q = h - (2 * t)
          @area = (b * h) - (p * q)
          @iy = ((b * (h**3)) - (p * (q**3))) / 12
          @iz = ((h * (b**3)) - (q * (p**3))) / 12
          round = 2 * (b - t + h - t) # along the middle of the wall
          @j = (4 * (((b - t) * (h - t))**2) * t / round) + (round * (t**3) / 3)
        when 'rectangle'
          @area = b * h
          @iy = b * (h**3) / 12
          @iz = h * (b**3) / 12
          c, a = [b, h].minmax
          @j = a * (c**3) * ((1 / 3.0) - (0.21 * c / a * (1 - ((c**4) / (12 * (a**4))))))
        else
          web = h - (2 * f)
          @area = (2 * b * f) + (web * t)
          @iy = ((b * (h**3)) - ((b - t) * (web**3))) / 12
          @iz = ((2 * f * (b**3)) + (web * (t**3))) / 12
          @j = ((2 * b * (f**3)) + ((h - f) * (t**3))) / 3
        end
        @wy = 2 * @iy / h
        @wz = 2 * @iz / b
        raise CricketError, 'This cross section is too small or too large to calculate with' unless [@area, @iy, @iz, @j].all? { |v| v.finite? && v.positive? }
      end

      def round? = @kind == 'round tube' || @kind == 'solid round'
      def weight = @area * @material.density * 1e-6 # kg per metre
      def bow = @material.bow || (@kind.end_with?('tube') ? 0.34 : 0.49) # steel: curve b for tubes, c for the rest

      def check
        raise CricketError, 'The width and the height must be more than 0' unless @width.positive? && @height.positive?
        raise CricketError, 'This cross section is larger than 100 m' if [@width, @height].max > 1e5
        return if @kind == 'rectangle' || @kind == 'solid round'
        raise CricketError, 'The wall thickness must be more than 0' unless @thickness.positive?

        if @kind == 'I-beam'
          raise CricketError, 'The flanges must be thicker than 0' unless @flange.positive?
          raise CricketError, 'The flanges are thicker than half the height' if 2 * @flange >= @height
          raise CricketError, 'The web is thicker than the beam is wide' if @thickness > @width
        elsif 2 * @thickness >= [@width, @height].min
          raise CricketError, "The wall of #{num(@thickness)} mm is too thick for a tube of #{num([@width, @height].min)} mm. Use less than half, or a solid shape"
        end
      end

      # Outside only, turning from y to z. A tube is drawn without its hollow.
      def outline
        @outline ||= begin
          y = @width / 2
          z = @height / 2
          if round? then Array.new(12) { |i| a = Math::PI * ((2 * i) + 1) / 12; [y * Math.cos(a), y * Math.sin(a)] }
          elsif @kind == 'I-beam'
            w = @thickness / 2
            k = z - @flange
            w >= y ? [[y, -z], [y, z], [-y, z], [-y, -z]] : [[y, -z], [y, -k], [w, -k], [w, k], [y, k], [y, z], [-y, z], [-y, k], [-w, k], [-w, -k], [-y, -k], [-y, -z]]
          else [[y, -z], [y, z], [-y, z], [-y, -z]]
          end
        end
      end

      def num(v) = v == v.round ? v.to_i.to_s : v.round(2).to_s

      def name
        size = case @kind
               when 'round tube' then "#{num(@width)} x #{num(@thickness)}"
               when 'solid round' then num(@width)
               when 'rectangle' then "#{num(@width)} x #{num(@height)}"
               when 'square tube' then "#{num(@width)} x #{num(@height)} x #{num(@thickness)}"
               else "#{num(@width)} x #{num(@height)}, web #{num(@thickness)}, flanges #{num(@flange)}"
               end
        "#{@kind} #{size} mm, #{@material.name}"
      end
      alias inspect name
      alias to_s name
    end

    # One straight bar between two joints, with its stiffness.
    class Bar
      attr_reader :a, :b, :line, :x, :y, :z, :length, :section, :ea, :by, :bz, :cy, :cz, :gj, :ky, :kz
      attr_accessor :reach, :q # buckling length in mm; even load in N/mm

      def initialize(a, b, line, x, up, length)
        @a = a
        @b = b
        @line = line
        @x = x
        @y = up.cross(x).normalize
        @z = x.cross(@y)
        @length = length
        @reach = length
        @q = V3::O
      end

      def section=(s)
        @section = s
        m = s.material
        l = @length
        @ea = m.e * s.area / l
        @by = 12 * m.e * s.iz / (l**3)
        @bz = 12 * m.e * s.iy / (l**3)
        @cy = 6 * m.e * s.iz / (l * l)
        @cz = 6 * m.e * s.iy / (l * l)
        @gj = m.g * s.j / l
        @ky = 2 * m.e * s.iy / l
        @kz = 2 * m.e * s.iz / l
      end
    end

    # Raised inside when something can move freely. mode: { joint => [movement, turn] }
    class Loose < StandardError
      attr_reader :mode

      def initialize(mode)
        @mode = mode
        super('loose')
      end
    end

    Answer = Struct.new(:u, :reactions, :moments, :forces, keyword_init: true)
    Check = Struct.new(:axial, :moment, :stress, :use, :why, :strength, :buckling)

    # Lines turned into bars and joints.
    class Model
      attr_reader :points, :bars, :notes, :held, :size, :hinged, :load_at, :pieces

      # lines: [Curve]. supports: [V3], kinds: one kind for each. at: points where the loads act.
      def initialize(lines, supports: [], kinds: [], at: [], tolerance: 1.0, crossings: false, hinged: false)
        @tol = tolerance.to_f
        @hinged = hinged
        @notes = []
        @points = []
        @cells = {}
        segments = read(lines)
        cross(segments) if crossings
        spots = supports.each_with_index.map { |p, i| place(p, segments, 'Support', i) }
        @load_at = at.each_with_index.map { |p, i| place(p, segments, 'Load point', i) }
        split(segments)
        raise CricketError, 'The lines have no length' if @bars.empty?

        lo, hi = Mesh.bounds_of(@points)
        @size = lo.distance(hi)
        hold(spots, kinds)
        upright
        connect
        reaches
      end

      def where(p) = "(#{p.to_a.map { |v| v.abs < 0.5 ? 0 : v.round }.join(', ')})"

      private

      def cell(v) = (v / (@tol * 4)).floor

      def near(p)
        best = nil
        least = @tol
        (cell(p.x - @tol)..cell(p.x + @tol)).each do |i|
          (cell(p.y - @tol)..cell(p.y + @tol)).each do |j|
            (cell(p.z - @tol)..cell(p.z + @tol)).each do |k|
              @cells[[i, j, k]]&.each do |n|
                d = @points[n].distance(p)
                next if d > least

                least = d
                best = n
              end
            end
          end
        end
        best
      end

      def joint(p)
        near(p) || begin
          (@cells[[cell(p.x), cell(p.y), cell(p.z)]] ||= []) << @points.size
          @points << p
          @points.size - 1
        end
      end

      # [[joint, joint, line], ...]
      def read(lines)
        raise CricketError, 'There are no lines to analyse' if lines.empty?

        total = lines.sum { |c| c.points.size }
        raise CricketError, "These lines have #{total} points, and at most #{MOST_BARS} bars can be analysed. Use fewer or coarser lines" if total > 2 * MOST_BARS + 2

        out = []
        empty = 0
        lines.each_with_index do |c, i|
          raise CricketError, "Line #{i} has a point that is not a real number" unless c.points.all?(&:finite?)
          raise CricketError, "Line #{i} is more than 1000 km from the origin" if c.points.any? { |p| p.length > 1e9 }

          pts = c.closed ? c.points + c.points.first(1) : c.points
          ids = pts.map { |p| joint(p) }
          before = out.size
          ids.each_cons(2) { |a, b| out << [a, b, i] if a != b }
          empty += 1 if out.size == before
        end
        raise CricketError, 'The lines have no length' if out.empty?

        @notes << "#{Structure.count(empty, 'line')} without length left out" if empty.positive?
        out
      end

      # Adds a joint where two lines cross halfway.
      def cross(segments)
        boxes = segments.map do |a, b, _|
          p = @points[a]
          q = @points[b]
          [[p.x, q.x].min - @tol, [p.x, q.x].max + @tol, [p.y, q.y].min - @tol, [p.y, q.y].max + @tol, [p.z, q.z].min - @tol, [p.z, q.z].max + @tol, a, b]
        end
        boxes.sort_by! { |b| b[0] }
        made = 0
        boxes.each_with_index do |s, i|
          k = i
          while (t = boxes[k += 1]) && t[0] <= s[1]
            next if t[2] > s[3] || t[3] < s[2] || t[4] > s[5] || t[5] < s[4]
            next if s[6] == t[6] || s[6] == t[7] || s[7] == t[6] || s[7] == t[7]

            p = meet(@points[s[6]], @points[s[7]], @points[t[6]], @points[t[7]]) or next
            next if near(p)

            joint(p)
            made += 1
            raise CricketError, "The lines cross in more than #{MOST_BARS} places. Use fewer lines" if made > MOST_BARS
          end
        end
        @notes << "#{Structure.count(made, 'crossing')} joined" if made.positive?
      end

      def meet(a, b, c, d)
        u = b - a
        v = d - c
        w = a - c
        uu = u.dot(u)
        uv = u.dot(v)
        vv = v.dot(v)
        den = (uu * vv) - (uv * uv)
        return if den <= 1e-12 * uu * vv

        s = ((uv * v.dot(w)) - (vv * u.dot(w))) / den
        t = ((uu * v.dot(w)) - (uv * u.dot(w))) / den
        return unless s.between?(0, 1) && t.between?(0, 1)

        p = a + (u * s)
        q = c + (v * t)
        p.lerp(q, 0.5) if p.distance(q) <= @tol
      end

      # The joint at p; a new one when p lies halfway a line.
      def place(p, segments, what, i)
        raise CricketError, "#{what} #{i} is not a real point" unless p.finite?

        n = near(p)
        return n if n

        best = nil
        least = Float::INFINITY
        segments.each do |a, b, _|
          s = @points[a]
          d = @points[b] - s
          t = ((p - s).dot(d) / d.length2).clamp(0.0, 1.0)
          c = s + (d * t)
          e = c.distance(p)
          next if e >= least

          least = e
          best = c
        end
        return joint(best) if least <= @tol

        raise CricketError, "#{what} #{i} at #{where(p)} is #{Structure.num(least)} mm away from the nearest line. Move it onto a line, or raise the tolerance"
      end

      # Cuts the lines at every joint that lies on them, and leaves out bars that lie double.
      def split(segments)
        mean = segments.sum { |a, b, _| @points[a].distance(@points[b]) } / segments.size
        step = [mean, @tol * 4].max
        grid = {}
        @points.each_with_index { |p, n| (grid[[(p.x / step).floor, (p.y / step).floor, (p.z / step).floor]] ||= []) << n }
        seen = {}
        double = 0
        @bars = []
        segments.each do |a, b, line|
          p = @points[a]
          d = @points[b] - p
          l2 = d.length2
          on = []
          test = lambda do |n|
            next if n == a || n == b

            w = @points[n] - p
            t = w.dot(d) / l2
            on << [t, n] if t > 0 && t < 1 && (w - (d * t)).length <= @tol
          end
          q = @points[b]
          x, y, z = %i[x y z].map { |k| (([p.send(k), q.send(k)].min - @tol) / step).floor..(([p.send(k), q.send(k)].max + @tol) / step).floor }
          if x.size * y.size * z.size > @points.size then @points.each_index(&test)
          else x.each { |i| y.each { |j| z.each { |k| grid[[i, j, k]]&.each(&test) } } }
          end
          [a, *on.sort.map(&:last), b].each_cons(2) do |s, e|
            next if s == e

            key = s < e ? (s * 100_000) + e : (e * 100_000) + s
            next double += 1 if seen[key]

            seen[key] = true
            v = @points[e] - @points[s]
            @bars << Bar.new(s, e, line, v.normalize, V3::Z, v.length)
          end
        end
        @notes << "#{Structure.count(double, 'bar')} lying double left out" if double.positive?
        return if @bars.size <= MOST_BARS

        raise CricketError, "These lines make #{@bars.size} bars, and at most #{MOST_BARS} can be analysed. Use fewer or coarser lines"
      end

      # @held: { joint => [x, y, z, turning] held or not }
      def hold(spots, kinds)
        @held = {}
        used = {}
        @bars.each { |b| used[b.a] = used[b.b] = true }
        if spots.empty?
          low = used.keys.map { |n| @points[n].z }.min
          reach = [@tol, @size * 1e-5].max
          spots = used.keys.select { |n| @points[n].z <= low + reach }
          if spots.size == used.size
            raise CricketError, 'There are no supports. All lines lie level, so it is not clear where they stand: connect Supports'
          end

          @notes << "No supports given: held at #{Structure.count(spots.size, 'lowest joint')}"
          kinds = kinds.first(1) * spots.size
        end
        spots.zip(kinds) do |n, kind|
          h = kind == 'sliding' ? [false, false, true, false] : [true, true, true, kind == 'fixed' && !@hinged]
          @held[n] = @held[n] ? @held[n].zip(h).map { |a, b| a || b } : h
        end
      end

      # The height of a section points up. For a standing bar it points along the first level or sloping bar that meets it.
      def upright
        at = Array.new(@points.size) { [] }
        @bars.each_with_index { |b, i| at[b.a] << i; at[b.b] << i }
        @at = at
        done = {}
        standing = ->(b) { b.x.z.abs > 0.9999 }
        @bars.each_with_index do |b, i|
          next if done[i] || !standing.(b)

          group = [i]
          done[i] = true
          meets = []
          group.each do |k|
            [@bars[k].a, @bars[k].b].each do |n|
              at[n].each do |m|
                next meets << m unless standing.(@bars[m])
                next if done[m]

                done[m] = true
                group << m
              end
            end
          end
          first = meets.min
          v = first ? @bars[first].x : V3::X
          v = V3.new(v.x, v.y, 0).normalize
          group.each { |k| o = @bars[k]; @bars[k] = Bar.new(o.a, o.b, o.line, o.x, v, o.length) }
        end
      end

      Piece = Struct.new(:joints, :bars, :order)

      # Connected parts, each with an order of its joints that keeps the matrix narrow.
      def connect
        mark = Array.new(@points.size)
        @pieces = []
        @bars.each do |b|
          next if mark[b.a]

          k = @pieces.size
          mark[b.a] = k
          joints = [b.a]
          joints.each { |n| neighbours(n).each { |m| mark[m] ||= (joints << m) && k } }
          @pieces << Piece.new(joints, [], nil)
        end
        @bars.each { |b| @pieces[mark[b.a]].bars << b }
        loose = @pieces.reject { |p| p.joints.any? { |n| @held[n] } }
        if loose.any?
          p = @points[loose[0].joints[0]]
          raise CricketError, "This frame has no support that holds it: connect Supports" if @pieces.size == 1

          raise CricketError, "#{Structure.count(loose.size, 'loose part')} #{loose.size == 1 ? 'does' : 'do'} not touch any support or supported bar" \
                              "#{', the first' if loose.size > 1} at #{where(p)} with #{Structure.count(loose[0].bars.size, 'bar')}. " \
                              'Lines join only where an end lies on another line; check for gaps, raise the tolerance, or turn on Join crossings'
        end
        @pieces.each { |p| p.order = narrow(p.joints) }
      end

      def neighbours(n) = @at[n].map { |i| @bars[i].a == n ? @bars[i].b : @bars[i].a }

      # Tries a few orders and keeps the cheapest.
      def narrow(joints)
        return joints if joints.size < 3

        far = joints[0]
        2.times { far = breadth(far).last }
        tries = [breadth(far).reverse, breadth(breadth(far).last).reverse]
        %i[x y z].each { |k| tries << joints.sort_by { |n| [@points[n].send(k), n] } }
        tries.min_by { |o| cost(o) }
      end

      def breadth(start)
        seen = { start => true }
        list = [start]
        list.each do |n|
          neighbours(n).reject { |m| seen[m] }.uniq.sort_by { |m| @at[m].size }.each { |m| seen[m] = true; list << m }
        end
        list
      end

      def cost(order)
        pos = {}
        order.each_with_index { |n, i| pos[n] = i }
        order.each_with_index.sum { |n, i| h = i - neighbours(n).map { |m| pos[m] }.push(i).min + 1; h * h }
      end

      # Buckling length of each bar: from one real joint to the next, straight on through points that only cut the
      # line up. Twice that when the far end hangs free.
      def reaches
        return if @hinged

        done = {}
        @bars.each_with_index do |_, i|
          next if done[i]

          run = [i]
          done[i] = true
          free = false
          [:a, :b].each do |side|
            k = i
            n = @bars[i].send(side)
            loop do
              free = true if @at[n].size == 1 && !@held[n]
              break if @at[n].size != 2 || @held[n]

              m = @at[n].find { |o| o != k } or break
              break if done[m]

              p = @bars[k]
              q = @bars[m]
              turn = p.x.dot(q.x) * ((p.b == n) == (q.a == n) ? 1 : -1)
              break if turn < BEND

              done[m] = true
              run << m
              k = m
              n = q.a == n ? q.b : q.a
            end
          end
          reach = run.sum { |k| @bars[k].length } * (free ? 2 : 1)
          run.each { |k| @bars[k].reach = reach }
        end
      end
    end

    # Movements of a model under its loads.
    class Solver
      attr_reader :kept # what Buckling needs: [part, matrix, diagonal, profile, how it is held sideways] for every part that can move

      # push: { joint => V3 in N }. The bars carry their own even load q.
      def initialize(model, push, most = MOST_WORK)
        @m = model
        @most = most
        @pts = model.points
        @push = push
        @free = model.hinged ? 3 : 6
        n = 6 * @pts.size
        @u = Array.new(n, 0.0)
        @scale = push.each_value.sum(&:length) + model.bars.sum { |b| b.q.length * b.length }
      end

      def run
        load = loads
        @reactions = {}
        @moments = {}
        @kept = []
        work = @m.pieces.sum { |p| profile(p)[:work] }
        if work > @most
          raise CricketError, "This frame is too large to analyse here (#{@m.bars.size} bars, #{@m.points.size} joints, about #{(work / 1.2e7).round} seconds). " \
                              "Use fewer bars#{', or pinned joints, which are much quicker' unless @m.hinged}#{', or do not let it choose sections' if @most < MOST_WORK}"
        end
        @m.pieces.each { |p| piece(p, load) }
        raise CricketError, 'The movements are too large to calculate. Check the loads, sizes and material' unless @u.all? { |v| v.finite? && v.abs < 1e12 }

        balance
        Answer.new(u: @u, reactions: @reactions, moments: @moments, forces: @m.bars.map { |b| ends(b) })
      end

      # Solves for b in place, with the split matrix. The movements of one joint mostly start in the same row, so three
      # columns at a time save a third of the time.
      def back(a, d, pr, b)
        first = pr[:first]
        at = pr[:at]
        n = pr[:rows]
        j = 0
        while j < n
          i = first[j]
          c = at[j]
          s = b[j]
          if first[j + 2] == i
            e = at[j + 1]
            f = at[j + 2]
            t = b[j + 1]
            u = b[j + 2]
            while i < j
              v = b[i]
              s -= a[c + i] * v
              t -= a[e + i] * v
              u -= a[f + i] * v
              i += 1
            end
            b[j] = s
            b[j + 1] = t -= a[e + j] * s
            b[j + 2] = u - (a[f + j] * s) - (a[f + j + 1] * t)
            j += 3
          else
            while i < j
              s -= a[c + i] * b[i]
              i += 1
            end
            b[j] = s
            j += 1
          end
        end
        n.times { |k| b[k] /= d[k] }
        while (j -= 1) >= 0
          i = first[j]
          c = at[j]
          v = b[j]
          if j > 1 && first[j - 2] == i
            e = at[j - 1]
            f = at[j - 2]
            w = b[j - 1] -= a[c + j - 1] * v
            x = b[j - 2] -= (a[c + j - 2] * v) + (a[e + j - 2] * w)
            j -= 2
            while i < j
              b[i] -= (a[c + i] * v) + (a[e + i] * w) + (a[f + i] * x)
              i += 1
            end
          else
            while i < j
              b[i] -= a[c + i] * v
              i += 1
            end
          end
        end
        b
      end

      private

      # Loads on the joints: the points, and the even loads of the bars brought to their ends.
      def loads
        f = Array.new(6 * @pts.size, 0.0)
        @push.each { |n, v| add(f, 6 * n, v) }
        @m.bars.each do |b|
          h = b.q * (b.length / 2)
          add(f, 6 * b.a, h)
          add(f, 6 * b.b, h)
          next if @m.hinged

          t = b.x.cross(b.q) * (b.length * b.length / 12)
          add(f, (6 * b.a) + 3, t)
          add(f, (6 * b.b) + 3, -t)
        end
        f
      end

      def add(f, i, v)
        f[i] += v.x
        f[i + 1] += v.y
        f[i + 2] += v.z
      end

      # Numbers the free movements and finds the first entry of every column.
      def profile(p)
        (@profiles ||= {}.compare_by_identity)[p] ||= begin
          num = {}
          top = {}
          rows = 0
          p.order.each do |n|
            h = @m.held[n]
            top[n] = rows
            num[n] = Array.new(@free) { |k| h && h[k < 3 ? k : 3] ? -1 : (rows += 1) - 1 }
          end
          least = top.dup
          p.bars.each do |b|
            least[b.a] = top[b.b] if top[b.b] < least[b.a]
            least[b.b] = top[b.a] if top[b.a] < least[b.b]
          end
          first = Array.new(rows)
          num.each { |n, list| list.each { |i| first[i] = least[n] if i >= 0 } }
          at = Array.new(rows)
          total = 0
          work = 0
          first.each_with_index do |f, j|
            at[j] = total - f
            total += j - f + 1
            work += (j - f) * (j - f) / 2
          end
          { num: num, first: first, at: at, total: total, work: work, rows: rows }
        end
      end

      # Tries the part as it is. A flat frame or a straight beam may still topple or spin although nothing pushes it
      # that way: it is then taken as held sideways, as long as that hold carries nothing.
      def piece(p, load)
        mode = nil
        [nil, *level(p)].each do |hold|
          solve(p, load, hold)
          @m.notes << 'Flat or straight parts are taken as held sideways, by something not drawn' if hold && @m.notes.none?(/held sideways/)
          return
        rescue Loose => e
          mode = e.mode unless mode && e.mode.empty?
        end
        raise CricketError, Structure.loose_text(@m, p, mode)
      end

      # Ways to hold a flat part: [normal, turning only]
      def level(p)
        a = @pts[p.joints[0]]
        b = p.joints.map { |n| @pts[n] }.max_by { |q| q.distance(a) }
        a = p.joints.map { |n| @pts[n] }.max_by { |q| q.distance(b) }
        d = (b - a).normalize
        off = ->(q) { w = q - a; w - (d * w.dot(d)) }
        c = p.joints.map { |n| off.(@pts[n]) }.max_by(&:length)
        flat = (@m.size * 1e-6) + 1e-3
        return [[d, true], [p.bars[0].y, false]] if c.length <= flat

        n = d.cross(c).normalize
        p.joints.all? { |k| (@pts[k] - a).dot(n).abs <= flat } ? [[n, false]] : []
      end

      def solve(p, load, hold)
        pr = profile(p)
        return react(p, residual(p, load, nil, 0, 0)) if pr[:rows].zero?

        a = Array.new(pr[:total], 0.0)
        p.bars.each { |b| stiffen(a, pr, b) }
        kt = kr = 0.0
        if hold
          kt = p.bars.sum(&:ea) / p.bars.size
          kr = @m.hinged ? 0.0 : p.bars.sum { |b| b.gj + b.ky + b.kz } / p.bars.size
          brace(a, pr, hold, kt, kr, p)
        end
        d = factor(a, pr)
        clear = -> { p.joints.each { |n| 6.times { |k| @u[(6 * n) + k] = 0.0 } } }
        clear.()
        last = nil
        3.times do |round|
          r = residual(p, load, hold, kt, kr)
          b = Array.new(pr[:rows], 0.0)
          pr[:num].each { |n, l| l.each_with_index { |i, k| b[i] = r[(6 * n) + k] if i >= 0 } }
          back(a, d, pr, b)
          raise CricketError, 'The movements are too large to calculate. Check the loads, sizes and material' unless b.all?(&:finite?)

          pr[:num].each { |n, l| l.each_with_index { |i, k| @u[(6 * n) + k] += b[i] if i >= 0 } }
          size = b.map(&:abs).max
          if round.zero? then last = size
          elsif size > last * 1e-3 then raise CricketError, unsure
          elsif size < last * 1e-9 then break
          end
        end
        r = residual(p, load, hold, kt, kr)
        worst = 0.0
        pr[:num].each { |n, l| l.each_with_index { |i, k| worst = [worst, r[(6 * n) + k].abs / (k < 3 ? 1 : @m.size)].max if i >= 0 } }
        raise CricketError, unsure if worst > @scale * 1e-7
        if hold && lean(p, hold, kt, kr) > @scale * 1e-6
          clear.()
          raise Loose, {}
        end

        @kept << [p, a, d, pr, hold]
        react(p, r)
      end

      def unsure = 'The result is not in balance, so it is not shown. Very short or thin bars next to very long or thick ones usually cause this'

      # What a sideways hold has to carry, in N.
      def lean(p, hold, kt, kr)
        v, spin = hold
        most = 0.0
        (spin ? p.joints.first(1) : p.joints).each do |n|
          w = V3.new(@u[(6 * n) + 3], @u[(6 * n) + 4], @u[(6 * n) + 5])
          if spin then most = [most, (w.dot(v) * kr).abs / @m.size].max
          else
            t = V3.new(@u[6 * n], @u[(6 * n) + 1], @u[(6 * n) + 2])
            most = [most, (t.dot(v) * kt).abs, (w - (v * w.dot(v))).length * kr / @m.size].max
          end
        end
        most
      end

      def brace(a, pr, hold, kt, kr, p)
        v, spin = hold
        c = v.to_a
        (spin ? p.joints.first(1) : p.joints).each do |n|
          l = pr[:num][n]
          3.times do |i|
            3.times do |j|
              put(a, pr, l[i], l[j], kt * c[i] * c[j]) unless spin
              put(a, pr, l[i + 3], l[j + 3], kr * (spin ? c[i] * c[j] : (i == j ? 1 : 0) - (c[i] * c[j]))) if @free == 6
            end
          end
        end
      end

      def put(a, pr, i, j, v)
        a[pr[:at][j] + i] += v if i >= 0 && j >= i
      end

      # Adds a bar to the matrix (upper half, column by column).
      def stiffen(a, pr, b)
        at = pr[:at]
        la = pr[:num][b.a]
        lb = pr[:num][b.b]
        x = b.x.to_a
        if @free == 3
          3.times do |i|
            3.times do |j|
              v = b.ea * x[i] * x[j]
              put(a, pr, la[i], la[j], v)
              put(a, pr, lb[i], lb[j], v)
              put(a, pr, la[i], lb[j], -v)
              put(a, pr, lb[i], la[j], -v)
            end
          end
          return
        end
        y = b.y.to_a
        z = b.z.to_a
        3.times do |i|
          3.times do |j|
            xx = x[i] * x[j]
            yy = y[i] * y[j]
            zz = z[i] * z[j]
            t = (b.ea * xx) + (b.by * yy) + (b.bz * zz)
            c = (b.cy * y[i] * z[j]) - (b.cz * z[i] * y[j]) # force i from turn j
            n = (b.gj * xx) + (2 * b.ky * yy) + (2 * b.kz * zz)
            f = (b.ky * yy) + (b.kz * zz) - (b.gj * xx)
            ti = la[i]
            tj = lb[i]
            ri = la[i + 3]
            rj = lb[i + 3]
            put(a, pr, ti, la[j], t)
            put(a, pr, tj, lb[j], t)
            put(a, pr, ti, lb[j], -t)
            put(a, pr, tj, la[j], -t)
            put(a, pr, ri, la[j + 3], n)
            put(a, pr, rj, lb[j + 3], n)
            put(a, pr, ri, lb[j + 3], f)
            put(a, pr, rj, la[j + 3], f)
            [la[j + 3], lb[j + 3]].each do |r|
              next if r.negative?

              if ti >= 0 then ti <= r ? a[at[r] + ti] += c : a[at[ti] + r] += c end
              if tj >= 0 then tj <= r ? a[at[r] + tj] -= c : a[at[tj] + r] -= c end
            end
          end
        end
      end

      # Splits the matrix into U'DU in place, column by column. Returns D. Takes three rows at a time where it can, like back.
      def factor(a, pr)
        first = pr[:first]
        at = pr[:at]
        n = pr[:rows]
        d = Array.new(n, 0.0)
        j = 0
        while j < n
          fj = first[j]
          cj = at[j]
          i = fj
          while i < j
            fi = first[i]
            k = fi > fj ? fi : fj
            p = at[i]
            if i + 2 < j && first[i + 2] == fi
              q = at[i + 1]
              r = at[i + 2]
              s = t = u = 0.0
              while k < i
                v = a[cj + k]
                s += a[p + k] * v
                t += a[q + k] * v
                u += a[r + k] * v
                k += 1
              end
              v = a[cj + i] -= s
              w = a[cj + i + 1] -= t + (a[q + i] * v)
              a[cj + i + 2] -= u + (a[r + i] * v) + (a[r + i + 1] * w)
              i += 3
            else
              s = 0.0
              while k < i
                s += a[p + k] * a[cj + k]
                k += 1
              end
              a[cj + i] -= s
              i += 1
            end
          end
          whole = left = a[cj + j]
          k = fj
          while k < j
            g = a[cj + k]
            if g != 0.0
              v = g / d[k]
              left -= v * g
              a[cj + k] = v
            end
            k += 1
          end
          raise CricketError, 'The numbers of this frame are too large or too small to calculate with' unless left.finite?
          raise Loose, mode(a, pr, j) if left <= whole * SOFT

          d[j] = left
          j += 1
        end
        d
      end


      # The way the joints move when column j has no stiffness left.
      def mode(a, pr, j)
        x = Array.new(j + 1, 0.0)
        x[j] = 1.0
        j.downto(1) do |k|
          v = x[k]
          next if v == 0.0

          (pr[:first][k]...k).each { |i| x[i] -= a[pr[:at][k] + i] * v }
        end
        pr[:num].to_h do |n, l|
          v = l.map { |i| i >= 0 && i <= j ? x[i] : 0.0 }
          [n, [V3.new(*v[0, 3]), V3.new(*(v[3, 3] || [0, 0, 0]))]]
        end
      end

      # Loads less what the bars push back with.
      def residual(p, load, hold, kt, kr)
        r = load.dup
        p.bars.each do |b|
          f, m, o = elastic(b)
          add(r, 6 * b.a, -f)
          add(r, 6 * b.b, f)
          next if @free == 3

          add(r, (6 * b.a) + 3, -m)
          add(r, (6 * b.b) + 3, -o)
        end
        return r unless hold

        v, spin = hold
        (spin ? p.joints.first(1) : p.joints).each do |n|
          i = 6 * n
          add(r, i, v * -(kt * ((@u[i] * v.x) + (@u[i + 1] * v.y) + (@u[i + 2] * v.z)))) unless spin
          w = V3.new(@u[i + 3], @u[i + 4], @u[i + 5])
          along = v * w.dot(v)
          add(r, i + 3, (spin ? along : w - along) * -kr)
        end
        r
      end

      # Force and moment on the start of a bar and moment on its end, from the movements alone. The force on the end is opposite.
      def elastic(b)
        i = 6 * b.a
        k = 6 * b.b
        u = @u
        d = V3.new(u[i] - u[k], u[i + 1] - u[k + 1], u[i + 2] - u[k + 2])
        return [b.x * (b.ea * d.dot(b.x)), V3::O, V3::O] if @free == 3

        s = V3.new(u[i + 3], u[i + 4], u[i + 5])
        e = V3.new(u[k + 3], u[k + 4], u[k + 5])
        dy = d.dot(b.y)
        dz = d.dot(b.z)
        sy = s.dot(b.y)
        sz = s.dot(b.z)
        ey = e.dot(b.y)
        ez = e.dot(b.z)
        f = (b.x * (b.ea * d.dot(b.x))) + (b.y * ((b.by * dy) + (b.cy * (sz + ez)))) + (b.z * ((b.bz * dz) - (b.cz * (sy + ey))))
        t = b.x * (b.gj * (s - e).dot(b.x))
        m = t + (b.y * ((b.ky * ((2 * sy) + ey)) - (b.cz * dz))) + (b.z * ((b.kz * ((2 * sz) + ez)) + (b.cy * dy)))
        o = -t + (b.y * ((b.ky * (sy + (2 * ey))) - (b.cz * dz))) + (b.z * ((b.kz * (sz + (2 * ez))) + (b.cy * dy)))
        [f, m, o]
      end

      # True force and moment on the start of a bar, with its even load.
      def ends(b)
        f, m, = elastic(b)
        half = b.q * (b.length / 2)
        [f - half, @free == 3 ? V3::O : m - (b.x.cross(b.q) * (b.length * b.length / 12))]
      end

      def react(p, r)
        p.joints.each do |n|
          h = @m.held[n] or next
          @reactions[n] = V3.new(*3.times.map { |k| h[k] ? -r[(6 * n) + k] : 0.0 })
          @moments[n] = h[3] ? V3.new(*3.times.map { |k| -r[(6 * n) + 3 + k] }) : V3::O
        end
      end

      # Independent check: all loads and reactions together must cancel out, also in turning.
      def balance
        c = @pts[@m.bars[0].a]
        f = V3::O
        t = V3::O
        put = lambda do |p, v|
          f += v
          t += (p - c).cross(v)
        end
        @push.each { |n, v| put.(@pts[n], v) }
        @m.bars.each { |b| put.(@pts[b.a].lerp(@pts[b.b], 0.5), b.q * b.length) }
        @reactions.each { |n, v| put.(@pts[n], v) }
        @moments.each_value { |v| t += v }
        raise CricketError, unsure if f.length > @scale * 1e-6 || t.length > @scale * @m.size * 1e-6
      end
    end

    # Linear buckling: the smallest factor by which all loads can grow before the frame gives way sideways.
    #
    # Each bar bends as the cubic its two ends give it, plus a few shapes of its own that leave the ends alone (from
    # Legendre polynomials). These take the place of splitting the bar into parts: a single bar that buckles between its
    # joints comes within 0.01% of the exact value, and the matrix that is already split can be used again, because in the
    # stiffness the own shapes stand apart from the joints and from each other.
    #
    # With K = stiffness and G = what the pushes and pulls do in a bent shape, G x = (1 / factor) K x is solved for the
    # largest 1 / factor with Lanczos steps. Pull only makes negative values, as do loads the other way round.
    class Buckling
      # factor: nil when nothing can buckle. moves: V3 along every bar, the largest 1. sure: exact, not within some percent.
      # joints: how far the joints move, nearly 0 when a bar buckles on its own. at: number of the bar that moves most.
      # flat: a flat part was taken as held sideways, so its joints cannot buckle that way.
      Result = Struct.new(:factor, :moves, :sure, :joints, :at, :flat) do
        def alone? = joints < 0.3
      end
      STEPS = 60
      CLOSE = 1e-6
      ROUGH = 0.03 # for more than LARGE unknowns, to save time: the factor then comes out up to 3% too high, mostly below 1%
      LARGE = 1500
      OWN = 0.05 # bars whose push is less than this part of the most critical one keep their simple shape

      def initialize(model, solver, forces, parts)
        @m = model
        @s = solver
        @parts = parts
        @force = {}.compare_by_identity
        model.bars.zip(forces) { |b, f| @force[b] = f[0] }
        @tiny = forces.sum { |f, _| f.length } / forces.size * 1e-7
      end

      def run
        best = nil
        @s.kept.each do |part|
          found = lowest(*part.first(4)) or next
          best = [*found, part] if best.nil? || found[0] > best[0]
        end
        flat = @s.kept.any? { |*, hold| hold && !hold[1] }
        return Result.new(flat: flat) unless best

        size, x, sure, part = best
        prepare(part[0], part[3])
        draw(size, x).tap { |r| r.sure = sure; r.flat = flat }
      end

      private

      # Push at the start of a bar and at its end, in N.
      def pushes(b)
        n = @force[b].dot(b.x)
        [n, n + (b.q.dot(b.x) * b.length)]
      end

      # One row of numbers for each bar and each of the two ways it can bend.
      def prepare(p, pr)
        ends = p.bars.map { |b| pushes(b) }
        @worst = p.bars.zip(ends).map { |b, e| e.max > @tiny ? e.max / Structure.euler(b.section, b.length) : 0.0 }.max
        return if @worst.zero?

        @rows = pr[:rows]
        @own = [] # stiffness of the own shapes
        @ways = []
        kinds = @m.hinged ? [4.0, 4 / 3.0, 0.8, 4 / 7.0, 4 / 9.0] : [0.8, 4 / 7.0, 4 / 9.0]
        p.bars.zip(ends) do |b, (n, o)|
          e = b.section.material.e
          l = b.length
          ia = pr[:num][b.a]
          ib = pr[:num][b.b]
          [[b.y, b.z, b.section.iz], [b.z, -b.y, b.section.iy]].each do |v, t, i|
            own = nil
            if [n.abs, o.abs].max * l * l / (Math::PI**2 * e * i) > @worst * OWN
              own = @rows + @own.size
              kinds.each { |k| @own << (k * e * i / l) }
            end
            @ways << [b, ia, ib, v.x / l, v.y / l, v.z / l, t.x, t.y, t.z, l * (n + o) / 2, l * (o - n) / 2, own]
          end
        end
        @size = @rows + @own.size + 1 # the last place is for what is held: index -1
      end

      # G x. The slope along a bar is a sum of Legendre polynomials: s0 to s5.
      def press(x)
        g = Array.new(@size, 0.0)
        hinged = @m.hinged
        @ways.each do |_, a, b, vx, vy, vz, tx, ty, tz, n, d, own|
          a0, a1, a2, a3, a4, a5 = a
          b0, b1, b2, b3, b4, b5 = b
          s0 = (vx * (x[b0] - x[a0])) + (vy * (x[b1] - x[a1])) + (vz * (x[b2] - x[a2]))
          if hinged
            c0 = own ? x[own] : 0.0
            c1 = own ? x[own + 1] : 0.0
            k = own && (own + 2)
          else
            ta = (tx * x[a3]) + (ty * x[a4]) + (tz * x[a5])
            tb = (tx * x[b3]) + (ty * x[b4]) + (tz * x[b5])
            c0 = (tb - ta) / 2
            c1 = (1.5 * (ta + tb)) - (3 * s0)
            k = own
          end
          if k
            c2 = x[k] / 5
            c3 = x[k + 1] / 7
            s5 = x[k + 2] / 9
            s1 = c0 - c2
            s2 = (c1 / 3) - c3
            s3 = c2 - s5
            f0 = (n * s0) + (d * s1 / 3)
            f1 = (n * s1 / 3) + (d * ((s0 / 3) + (s2 * 2 / 15)))
            f2 = (n * s2 / 5) + (d * ((s1 * 2 / 15) + (s3 * 3 / 35)))
            f3 = (n * s3 / 7) + (d * ((s2 * 3 / 35) + (c3 * 4 / 63)))
            f4 = (n * c3 / 9) + (d * ((s3 * 4 / 63) + (s5 * 5 / 99)))
            f5 = (n * s5 / 11) + (d * c3 * 5 / 99)
            g[k] = (f3 - f1) / 5
            g[k + 1] = (f4 - f2) / 7
            g[k + 2] = (f5 - f3) / 9
          else
            s2 = c1 / 3
            f0 = (n * s0) + (d * c0 / 3)
            f1 = (n * c0 / 3) + (d * ((s0 / 3) + (s2 * 2 / 15)))
            f2 = (n * s2 / 5) + (d * c0 * 2 / 15)
          end
          if !hinged
            half = f2 / 2
            f0 -= f2
            r = half - (f1 / 2)
            g[a3] += tx * r
            g[a4] += ty * r
            g[a5] += tz * r
            r = half + (f1 / 2)
            g[b3] += tx * r
            g[b4] += ty * r
            g[b5] += tz * r
          elsif own
            g[own] = f1
            g[own + 1] = f2 / 3
          end
          r = vx * f0
          g[a0] -= r
          g[b0] += r
          r = vy * f0
          g[a1] -= r
          g[b1] += r
          r = vz * f0
          g[a2] -= r
          g[b2] += r
        end
        g[-1] = 0.0
        g
      end

      # x with K x = g.
      def give(g, a, d, pr)
        x = g.dup
        @s.back(a, d, pr, x)
        i = @rows
        @own.each { |k| x[i] /= k; i += 1 }
        x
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

      # [largest 1 / factor, shape, sure or not] of one part, or nil.
      def lowest(p, a, d, pr)
        prepare(p, pr)
        return if @worst.zero?

        @close = @size > LARGE ? ROUGH : CLOSE
        rng = Random.new(1)
        x = Array.new(@size) { rng.rand(-1.0..1.0) }
        long = p.bars.sum(&:length) / p.bars.size # so that joints move about as much as bars bend
        pr[:num].each_value { |l| l.first(3).each { |i| x[i] *= long } }
        x[-1] = 0.0
        g = press(x)
        most = nil
        4.times do
          x = give(g, a, d, pr)
          most, x, kx = climb(x, g, a, d, pr)
          return unless most

          g = press(x)
          y = give(g, a, d, pr)
          size = dot(x, kx)
          most = dot(x, g) / size
          off = 0.0 # how far x is from a true shape, measured with K
          x.each_index { |i| off += (y[i] - (most * x[i])) * (g[i] - (most * kx[i])) }
          return unless most.positive? && most.finite?
          return [most, x, @close == CLOSE] if off <= size * ((most * @close * 3)**2)

          @last = x
        end
        [most, @last, false]
      end

      # Lanczos steps from x, with g = K x. Returns the largest value, its shape x and K x.
      def climb(x, g, a, d, pr)
        xs = []
        gs = []
        al = []
        be = []
        top = stop = nil
        [STEPS, @size - 1].min.times do |k|
          len = dot(x, g)
          break unless len.positive? && len.finite?

          len = Math.sqrt(len)
          break if k.positive? && len < al.map(&:abs).max * 1e-12

          be << len if k.positive?
          x.map! { |v| v / len }
          g = g.map { |v| v / len }
          xs << x
          gs << g
          h = press(x)
          al << dot(x, h)
          y = give(h, a, d, pr)
          c = al[k]
          e = k.positive? ? be[k - 1] : 0.0
          u = xs[k - 1]
          w = gs[k - 1]
          i = 0
          n = y.size
          while i < n
            y[i] -= (c * x[i]) + (e * u[i])
            h[i] -= (c * g[i]) + (e * w[i])
            i += 1
          end
          x = y
          g = h
          top, part = peak(al, be)
          next unless top.positive? && k > 2

          left = dot(x, g)
          break if left <= 0

          # Some steps more than seem needed: a lower factor can hide behind the first one found.
          stop ||= k + (@close == ROUGH ? 3 : 3 + (k / 2)) if Math.sqrt(left) * part[-1].abs < top * @close
          break if stop && k >= stop
        end
        return unless top && top.positive?

        _, part = peak(al, be)
        [top, blend(xs, part), blend(gs, part)]
      end

      def blend(list, part)
        out = Array.new(list[0].size, 0.0)
        list.zip(part) do |v, k|
          i = 0
          n = out.size
          while i < n
            out[i] += v[i] * k
            i += 1
          end
        end
        out
      end

      # Largest value of a matrix with al on its diagonal and be beside it, and its vector of length 1.
      def peak(al, be)
        n = al.size
        hi = al.each_index.map { |i| al[i] + (i.zero? ? 0.0 : be[i - 1].abs) + (be[i] || 0.0).abs }.max
        lo = al.max
        above = lambda do |t| # is every value below t?
          q = t - al[0]
          (1...n).each do |i|
            return false if q <= 0

            q = t - al[i] - (be[i - 1]**2 / q)
          end
          q > 0
        end
        hi += (hi.abs * 1e-12) + 1e-300
        60.times do
          mid = (lo + hi) / 2
          break if mid <= lo || mid >= hi

          above.(mid) ? hi = mid : lo = mid
        end
        v = Array.new(n)
        v[n - 1] = 1.0
        q = hi - al[n - 1]
        (n - 2).downto(0) do |i|
          v[i] = v[i + 1] * q / be[i]
          q = hi - al[i] - (be[i]**2 / q)
        end
        len = Math.sqrt(v.sum { |k| k * k })
        [hi, v.map { |k| k / len }]
      end

      # The shape as movements along every bar.
      def draw(size, x)
        steps = @parts
        tables = (0..steps).map { |k| [k / steps.to_f, *bows((2.0 * k / steps) - 1)] }
        moves = {}.compare_by_identity
        most = V3::O
        joints = 0.0
        at = nil
        @ways.each_slice(2) do |side, up|
          b, ia, ib, = side
          sx, sy, sz = x.values_at(*ia.first(3))
          ex, ey, ez = x.values_at(*ib.first(3))
          half = b.length / 2
          c0, c1, c2, c3, c4 = own_shape(x, *side.drop(1)).map { |c| c * half }
          d0, d1, d2, d3, d4 = own_shape(x, *up.drop(1)).map { |c| c * half }
          y = b.y
          z = b.z
          list = moves[b] = tables.map do |t, t0, t1, t2, t3, t4|
            v = (c0 * t0) + (c1 * t1) + (c2 * t2) + (c3 * t3) + (c4 * t4)
            w = (d0 * t0) + (d1 * t1) + (d2 * t2) + (d3 * t3) + (d4 * t4)
            V3.new(sx + ((ex - sx) * t) + (y.x * v) + (z.x * w), sy + ((ey - sy) * t) + (y.y * v) + (z.y * w), sz + ((ez - sz) * t) + (y.z * v) + (z.z * w))
          end
          joints = [joints, list[0].length, list[-1].length].max
          far = list.max_by(&:length)
          most, at = far, b if at.nil? || far.length > most.length
        end
        len = most.length * (most.to_a.max_by(&:abs).negative? ? -1 : 1)
        still = Array.new(steps + 1, V3::O)
        Result.new(1 / size, @m.bars.map { |b| moves[b]&.map { |v| v / len } || still }, nil, joints / len.abs, @m.bars.index { |b| b.equal?(at) })
      end

      # How much of each of the five shapes a bar has, one way.
      def own_shape(x, ia, ib, vx, vy, vz, tx, ty, tz, _, _, own)
        return own ? x[own, 5] : [0.0] * 5 if @m.hinged

        s = (vx * (x[ib[0]] - x[ia[0]])) + (vy * (x[ib[1]] - x[ia[1]])) + (vz * (x[ib[2]] - x[ia[2]]))
        a = (tx * x[ia[3]]) + (ty * x[ia[4]]) + (tz * x[ia[5]])
        b = (tx * x[ib[3]]) + (ty * x[ib[4]]) + (tz * x[ib[5]])
        [(b - a) / 2, (1.5 * (a + b)) - (3 * s), *(own ? x[own, 3] : [0.0] * 3)]
      end

      # Sideways movement of the five shapes at t (-1..1), for a bar of length 2.
      def bows(t)
        l = [1.0, t]
        6.times { |k| l << ((((2 * k) + 3) * t * l[k + 1]) - ((k + 1) * l[k])) / (k + 2) }
        sum = ->(m) { (l[m + 1] - l[m - 1]) / ((2 * m) + 1) } # of polynomial m up to t
        [sum.(1), sum.(2) / 3, (sum.(3) - sum.(1)) / 5, (sum.(4) - sum.(2)) / 7, (sum.(5) - sum.(3)) / 9]
      end
    end

    module_function

    def count(n, word) = "#{n} #{word}#{'s' if n != 1}"

    def num(v)
      a = v.abs
      return v.round.to_s if a >= 100
      return '0' if a < 5e-4

      s = v.round(a >= 10 ? 1 : a >= 1 ? 2 : 3)
      s == s.round ? s.round.to_s : s.to_s
    end

    def percent(v) = v > 1e5 ? 'more than 100000%' : "#{v >= 9.5 || v.zero? ? v.round : v.round(1)}%"

    # Says in words what moves freely.
    def loose_text(model, part, mode)
      moves = mode.select { |_, (t, _)| t.length > 0 }
      most = moves.map { |_, (t, _)| t.length }.max || 0.0
      moves = moves.select { |_, (t, _)| t.length > most * 1e-3 }
      n = moves.max_by { |_, (t, _)| t.length }&.first
      turning = mode.map { |_, (_, w)| w.length }.max || 0.0
      hint = if model.hinged then 'Add a diagonal or a support there, or choose rigid joints'
             elsif part.joints.any? { |k| model.held[k] && !model.held[k][0] } then 'Add a support there, or choose pinned or fixed supports'
             else 'Add a support there, or choose fixed supports'
             end
      if n.nil? || most < turning * model.size * 1e-9
        n ||= part.joints[0]
        return "This frame is not stable: the bars at #{model.where(model.points[n])} can turn freely. #{hint}"
      end
      v = moves[n][0].normalize
      way = v.z.abs > 0.8 ? 'up and down' : v.z.abs < 0.3 ? 'sideways' : 'sideways and up and down'
      held = part.joints.count { |k| model.held[k] }
      whole = moves.size >= part.joints.size - held
      what = if whole && !model.hinged
               "the whole part at #{model.where(model.points[n])} can slide or swing freely #{way}, because #{held == 1 ? 'one support holds' : "#{held} supports hold"} it too little"
             elsif moves.size == 1 then "the joint at #{model.where(model.points[n])} can move freely #{way}"
             else "#{moves.size} joints can move freely together, the farthest at #{model.where(model.points[n])}, #{way}"
             end
      "This frame is not stable: #{what}. #{hint}"
    end

    # How hard a bar with this section works, for forces found earlier.
    def check(bar, force, sec = bar.section)
      f, m = force
      l = bar.length
      q = bar.q
      fy = f.dot(bar.y)
      fz = f.dot(bar.z)
      my = m.dot(bar.y)
      mz = m.dot(bar.z)
      n0 = -f.dot(bar.x)
      qx = q.dot(bar.x)
      qy = q.dot(bar.y)
      qz = q.dot(bar.z)
      mat = sec.material
      spots = [0.0, l, *peaks(sec, l, fy, fz, my, mz, qz)]
      axial = moment = stress = use = push = bent = 0.0
      spots.each do |s|
        next unless s >= 0 && s <= l

        n = n0 - (s * qx)
        a = -my - (s * fz) - (s * s / 2 * qz)
        b = -mz + (s * fy) + (s * s / 2 * qy)
        bend = sec.round? ? Math.sqrt((a * a) + (b * b)) / sec.wy : (a.abs / sec.wy) + (b.abs / sec.wz)
        axial = n if n.abs > axial.abs
        push = -n if -n > push
        moment = [moment, Math.sqrt((a * a) + (b * b))].max
        stress = [stress, (n.abs / sec.area) + bend].max
        bent = [bent, bend / mat.bend].max
        use = [use, (n.abs / sec.area / (n.positive? ? mat.pull : mat.push)) + (bend / mat.bend)].max
      end
      return Check.new(axial, moment, stress, use * 100, 'stress', use * 100, 0.0) unless push.positive?

      limit, top = resistance(sec, bar.reach)
      buckle = push / limit
      both = together(buckle, bent, push / top)
      why = both <= use * 1.02 ? 'stress' : buckle > both * 0.9 ? 'buckling' : 'bending and buckling together'
      Check.new(axial, moment, stress, [both, use].max * 100, why, use * 100, buckle * 100)
    end

    # Push a bar that is a little crooked can take, and the push at which a perfectly straight one buckles, in N.
    # The curves of EN 1993-1-1 6.3.1, which EN 1995 and EN 1999 share with other numbers.
    def resistance(sec, length)
      m = sec.material
      full = sec.area * m.push
      top = euler(sec, length) / m.soft
      slender = Math.sqrt(full / top)
      k = (1 + (sec.bow * (slender - m.stocky)) + (slender * slender)) / 2
      cut = slender <= m.stocky ? 1.0 : [1 / (k + Math.sqrt([(k * k) - (slender * slender), 0.0].max)), 1.0].min
      [full * cut, top]
    end

    # Push (as part of the crooked bar's limit) and bending (as part of the strength), which a push near the straight
    # bar's limit (part c) makes worse: a + b / (1 - c) = 1 is full use. Returns 1 / the load factor that gets there.
    def together(a, b, c)
      s = a + b + c
      (s + Math.sqrt([(s * s) - (4 * a * c), 0.0].max)) / 2
    end

    # Where along a bar the bending can be largest, besides its ends. The even load bends it one way only (qz),
    # but the forces at its ends may bend it the other way too, which moves the spot.
    def peaks(sec, l, fy, fz, my, mz, qz)
      return [] if qz.abs * l < 1e-9

      s = -fz / qz
      side = fy / qz * sec.wy / sec.wz
      out = sec.round? ? [s] : [s, s - side, s + side]
      3.times do # to where both ways together are largest
        a = -my - (s * fz) - (s * s / 2 * qz)
        b = -mz + (s * fy)
        da = -fz - (s * qz)
        fall = (da * da) + (fy * fy) - (a * qz)
        return out if fall >= 0

        s -= ((a * da) + (b * fy)) / fall
      end
      out << s
    end

    # Push at which a straight bar of this length buckles, in N.
    def euler(sec, length) = Math::PI**2 * sec.material.e * [sec.iy, sec.iz].min / (length * length)

    # Movement at t (0..1) along a bar.
    def moved(bar, u, t, hinged)
      i = 6 * bar.a
      k = 6 * bar.b
      l = bar.length
      s = t * l
      a = V3.new(u[i], u[i + 1], u[i + 2])
      b = V3.new(u[k], u[k + 1], u[k + 2])
      e = bar.section.material.e
      qy = bar.q.dot(bar.y) / (24 * e * bar.section.iz)
      qz = bar.q.dot(bar.z) / (24 * e * bar.section.iy)
      if hinged
        sag = s * ((l**3) - (2 * l * s * s) + (s**3))
        return a.lerp(b, t) + (bar.y * (qy * sag)) + (bar.z * (qz * sag))
      end
      p = V3.new(u[i + 3], u[i + 4], u[i + 5])
      q = V3.new(u[k + 3], u[k + 4], u[k + 5])
      h = t * t * (3 - (2 * t))
      g = l * t * (1 - t) * (1 - t)
      j = -l * t * t * (1 - t)
      sag = (s * (l - s))**2
      d = b - a
      along = a.dot(bar.x) + (d.dot(bar.x) * t) + (bar.q.dot(bar.x) * s * (l - s) / (2 * e * bar.section.area))
      v = a.dot(bar.y) + (d.dot(bar.y) * h) + (p.dot(bar.z) * g) + (q.dot(bar.z) * j) + (qy * sag)
      w = a.dot(bar.z) + (d.dot(bar.z) * h) - (p.dot(bar.y) * g) - (q.dot(bar.y) * j) + (qz * sag)
      (bar.x * along) + (bar.y * v) + (bar.z * w)
    end

    # Everything at once. sections: one for each line. choose: nil, or { from: [Section], each: bool, target: percent }
    # push: V3 in N at model.load_at. even: N/mm downwards for each line. Returns [Answer, [Check], strong enough or not, Solver]
    def analyse(model, sections, push: [], even: [], weight: true, choose: nil)
      at = {}
      model.load_at.zip(push) { |n, v| at[n] = (at[n] || V3::O) + v }
      if at.each_value.any? { |v| !v.finite? || v.length > 1e15 } || even.any? { |v| v.abs > 1e12 }
        raise CricketError, 'The loads are too large to calculate with'
      end
      if choose && choose[:from].size * model.bars.size > 100_000
        raise CricketError, "#{choose[:from].size} sections for #{model.bars.size} bars are too many to try. Give fewer sections to choose from"
      end

      list = choose && choose[:from].sort_by.with_index { |s, i| [s.weight, i] }
      pick = choose && Array.new(sections.size, 0)
      groups = choose && (choose[:each] ? model.bars.group_by(&:line).values : [model.bars])
      rounds = 0
      loop do
        rounds += 1
        model.bars.each do |b|
          s = choose ? list[pick[b.line]] : sections[b.line]
          b.section = s unless b.section.equal?(s)
          own = weight ? s.weight * GRAVITY * 1e-3 : 0.0
          b.q = V3.new(0, 0, -own - even[b.line])
        end
        model.notes.reject! { |n| n.include?('held sideways') }
        solver = Solver.new(model, at, choose ? MOST_WORK / 10 : MOST_WORK)
        answer = solver.run
        force = {}.compare_by_identity
        model.bars.zip(answer.forces) { |b, f| force[b] = f }
        checks = model.bars.map { |b| check(b, force[b]) }
        return [answer, checks, true, solver] unless choose

        changed = false
        short = false
        groups.each do |g|
          now = pick[g[0].line]
          k = list.index { |s| g.all? { |b| check(b, force[b], s).use <= choose[:target] } }
          short = true unless k
          k ||= list.size - 1
          k = now if k < now && rounds > 3 # after a few rounds only thicker, so that it ends
          next if k == now

          changed = true
          g.each { |b| pick[b.line] = k }
        end
        return [answer, checks, !short, solver] if !changed || rounds >= 12
      end
    end

    COLOURS = %w[#cfd8dc #a9cfc4 #86c79b #b9d069 #f0cf4c #f3b13f #ef8f35 #e56a2e #d9442b #b91f27].freeze
    OVER = '#5b1a6e'

    # Pale = hardly used, yellow = half, red = full, purple = too much.
    def colour(use) = use > 100.0001 ? OVER : COLOURS[(use / 10).floor.clamp(0, 9)]

    # A bar drawn with its section along a row of points.
    def solid(bar, points, colour)
      outline = bar.section.outline
      n = outline.size
      verts = points.each_with_index.flat_map do |p, i|
        x = (points[[i + 1, points.size - 1].min] - points[[i - 1, 0].max]).normalize
        y = bar.z.cross(x)
        y = y.length < 1e-6 ? bar.y : y.normalize
        z = x.cross(y)
        outline.map { |a, b| p + (y * a) + (z * b) }
      end
      faces = [(0...n).to_a.reverse]
      (points.size - 1).times { |i| n.times { |j| k = (j + 1) % n; faces << [(i * n) + j, (i * n) + k, ((i + 1) * n) + k, ((i + 1) * n) + j] } }
      faces << Array.new(n) { |j| ((points.size - 1) * n) + j }
      m = Mesh.new(verts, faces, soften: bar.section.round? ? 40 : (points.size > 2 ? 20 : 0), color: colour)
      points.size > 2 ? m.flatten_faces : m
    end

    # Spreads a load per square metre over the corners of a mesh. Returns [points, forces in kN, area in m2].
    def spread(meshes, load, kind)
      total = 0.0
      sums = {}
      order = []
      meshes.each do |mesh|
        mesh = Subdivide.without_holes(mesh) unless mesh.holes.empty?
        raise CricketError, 'The mesh has points that are not real numbers' unless mesh.verts.all?(&:finite?)

        ids = mesh.verts.map do |p|
          key = [(p.x * 100).round, (p.y * 100).round, (p.z * 100).round]
          sums[key] ||= [p, V3::O].tap { |s| order << s }
        end
        mesh.faces.each do |f|
          c = f.sum(V3::O) { |i| mesh.verts[i] } / f.size.to_f
          parts = f.each_index.map { |i| (mesh.verts[f[i]] - c).cross(mesh.verts[f[(i + 1) % f.size]] - c) / 2 }
          whole = parts.sum(V3::O)
          normal = whole.normalize
          size = whole.length
          next if size < 1e-9

          total += size
          way = case kind
                when 'snow' then V3.new(0, 0, -normal.z.abs)
                when 'wind' then -normal
                else V3.new(0, 0, -1)
                end
          way *= load * 1e-6 # kN per square mm
          share = parts.map { |v| v.dot(normal) / 3 }
          f.each_index { |i| s = ids[f[i]]; s[1] += way * (share[i] + share[i - 1] + (size / 3 / f.size)) }
        end
      end
      raise CricketError, 'The mesh has no area to load' unless total.positive?

      [order.map(&:first), order.map(&:last), total * 1e-6]
    end
  end
end
