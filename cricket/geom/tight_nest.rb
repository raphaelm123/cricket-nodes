# frozen_string_literal: true

require_relative 'fabrication'

module Cricket
  # Packs flat parts by their true outlines, also into the holes and hollows of other parts.
  #
  # Sheets and parts are drawn on fine squared paper. A part grown by half the gap marks every square it
  # touches, so two parts without a common square are always at least the gap apart. Each column of the
  # paper is one whole number with a bit for every square. For a place x the free squares are combined
  # with "and" for all columns of the part at once, which leaves a bit for every height where it fits.
  module TightNest
    ORDERS = [->(p) { -p.area }, ->(p) { -p.long }, ->(p) { -p.box }, ->(p) { [-(p.long / 40).round, -p.area] }].freeze
    Late = Class.new(StandardError)
    PACE = 600_000 # steps a second on a slow computer. Counting steps gives the same result on every computer

    # A part turned one way. cols: its squares, a number for each column. u, v: from its lower left corner to its own origin.
    # looks: [level, column, row], what to look up in the sheet, the largest pieces first.
    Pose = Struct.new(:id, :angle, :cols, :u, :v, :w, :h, :looks, :last, :fit, :squares)
    Item = Struct.new(:index, :poses, :area, :long, :box)

    module_function

    # parts: [Fabrication::SheetPart]. first: the result to beat. Takes and gives what Fabrication.arrange gives.
    def run(parts, wide, high, gap, turning, first)
      shapes = parts.map { |p| silhouette(p) }
      limit = (parts.size * 0.04).clamp(1.0, 12.0)
      Packer.new(shapes, wide, high, gap, turning, first, limit).run
    end

    # What a part covers, seen from above, as directed edges [ax, ay, bx, by] that run round it anticlockwise.
    def silhouette(part)
      f = part.frame
      if part.shape.is_a?(Curve)
        return [part.rims[0], *part.holes.map(&:points)].each_with_index.flat_map do |loop, i|
          l = Poly.to_2d(loop, f)
          l.reverse! if Poly.area_2d(l).negative? == i.zero?
          l.each_index.map { |k| [*l[k - 1], *l[k]] }
        end
      end

      mesh = Coerce.convert(part.shape, :mesh)
      closed = mesh.closed?
      flat = Poly.to_2d(mesh.verts, f)
      edges = Hash.new(0)
      mesh.faces.each_index do |i|
        loops = mesh.loops(i)
        up = loops.sum { |l| Poly.area_2d(l.map { |v| flat[v] }) }
        next if closed && up <= 0

        loops.each do |l|
          l.each_with_index do |b, k|
            a = l[k - 1]
            a, b = b, a if up.negative?
            edges[[b, a]].positive? ? edges[[b, a]] -= 1 : edges[[a, b]] += 1
          end
        end
      end
      edges.flat_map { |(a, b), n| n.positive? ? [[*flat[a], *flat[b]]] * n : [] }
    end

    # The free squares of one sheet. A level holds, for every square, whether a block of 2**right by 2**up
    # squares from there is free. Levels are worked out column by column when they are asked for.
    class Paper
      attr_reader :levels, :from
      attr_accessor :free, :reach

      def initialize(columns, rows)
        @columns = columns
        full = (1 << rows) - 1
        @levels = [Array.new(columns, full)]
        @from = {} # pose => the first column that has not been ruled out
        @free = columns * rows
        @reach = 0
      end

      # level = 32 * right + up
      def block(level, x)
        return 0 if x >= @columns

        (@levels[level] ||= Array.new(@columns))[x] ||=
          if (level & 31).positive?
            v = block(level - 1, x)
            v & (v >> (1 << ((level & 31) - 1)))
          else
            block(level - 32, x) & block(level - 32, x + (1 << ((level >> 5) - 1)))
          end
      end

      def take(pose, x, y)
        base = @levels[0]
        pose.cols.each_with_index { |c, i| base[x + i] ^= c << y }
        @levels.each_with_index do |l, level|
          next if l.nil? || level.zero?

          a = [x + 1 - (1 << (level >> 5)), 0].max
          l.fill(nil, a, x + pose.cols.size - a)
        end
        @free -= pose.squares
        @reach = [@reach, x + pose.cols.size].max
      end
    end

    class Packer
      def initialize(shapes, wide, high, gap, turning, first, limit)
        @shapes = shapes
        @gap = gap
        @turning = turning
        @half = gap / 2.0
        @swap = high > wide # columns run along the longer side
        @long, @short = [wide + gap, high + gap].minmax.reverse
        @first = first
        @stop = clock + (limit * 4) + 4 # the steps are what counts; this is for a computer that is very busy
        @steps = (limit * PACE).round
        sizes = shapes.map { |s| box(s) }
        room = sizes.sum { |w, h| (w + gap) * (h + gap) }
        most = sizes.map { |w, h| Math.hypot(w, h) + gap }.max
        # A sheet far larger than the parts is not looked at in full.
        @high = [@short, [Math.sqrt(room) * 3, most].max].min
        @wide = [@long, (room * 4 / @high) + (most * 3)].min
        @sizes = sizes
      end

      def run
        best = @first[0].any? ? [score_of(@first), @first] : nil
        items = items(@shapes.size > 120 ? 150 : (@shapes.size > 30 ? 220 : 360))
        ORDERS.product([1.0, 0.5]) do |order, lean|
          break if @steps.negative?

          best = try(items.sort_by { |p| [*order.(p), p.index] }, best, lean)
        end
        best = improve(items, best)
        best ? best[1] : [Array.new(@shapes.size), 0]
      rescue Late
        @best ? @best[1] : @first
      end

      private

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      def box(s) = [s.flat_map { |e| [e[0], e[2]] }.minmax, s.flat_map { |e| [e[1], e[3]] }.minmax].map { |a, b| b - a }
      def area(s) = s.sum { |ax, ay, bx, by| (ax * by) - (bx * ay) } / 2

      def items(rows)
        @step = [@high / rows.to_f, Math.sqrt(@high * @wide / 1e6)].max
        @rows = (@high / @step - 1e-9).ceil
        @columns = (@wide / @step - 1e-9).ceil
        alike = {}
        @shapes.each_with_index.filter_map do |s, i|
          x0 = s.map(&:first).min
          y0 = s.map { |e| e[1] }.min
          key = s.map { |e| [e[0] - x0, e[1] - y0, e[2] - x0, e[3] - y0].map { |v| v.round(5) } }.sort
          made = alike[key] ||= [poses(s), x0, y0]
          next if made[0].empty?

          # A copy may have its origin somewhere else.
          list = made[1] == x0 && made[2] == y0 ? made[0] : made[0].map { |p| moved(p, x0 - made[1], y0 - made[2]) }
          w, h = @sizes[i]
          Item.new(i, list, area(s), [w, h].max, w * h)
        end
      end

      def moved(pose, dx, dy)
        x, y = turn(dx, dy, pose.angle)
        x, y = y, x if @swap
        pose.dup.tap { |p| p.u -= x; p.v -= y }
      end

      def turn(x, y, angle)
        c, s = { 0 => [1, 0], 90 => [0, 1], 180 => [-1, 0], 270 => [0, -1] }[angle] || [Math.cos(angle * Math::PI / 180), Math.sin(angle * Math::PI / 180)]
        [(x * c) - (y * s), (x * s) + (y * c)]
      end

      def angles(shape)
        return [0] if @turning == 'none'
        return [0, 90, 180, 270] if @turning == 'quarter'

        hull = Fabrication.hull_2d(shape.map { |e| e[0, 2] })
        sides = hull.each_index.map { |i| [Math.hypot(hull[i][0] - hull[i - 1][0], hull[i][1] - hull[i - 1][1]), Math.atan2(hull[i][1] - hull[i - 1][1], hull[i][0] - hull[i - 1][0]) * 180 / Math::PI] }
        more = @shapes.size > 150 ? 1 : 2
        lean = sides.sort_by { |l, a| [-l.round(3), a.round(3)] }.map { |_, a| -a % 90 }
        lean = (lean + [45.0]).reject { |a| a < 2 || a > 88 }
        lean = lean.each_with_object([]) { |a, l| l << a if l.none? { |b| (a - b).abs < 5 } }.first(more)
        [0.0, *lean].flat_map { |a| [0, 90, 180, 270].map { |q| a.zero? ? q : a + q } }
      end

      def poses(shape)
        list = []
        angles(shape).each do |angle|
          raise Late if clock > @stop

          half = list.find { |p| p.angle == angle - 180 }
          pose = half ? half_turn(half) : pose(shape, angle)
          list << pose if pose && list.none? { |p| p.cols == pose.cols && (p.w - pose.w).abs < @step / 2 && (p.h - pose.h).abs < @step / 2 }
        end
        list
      end

      # The same squares the other way round, which is quicker than drawing them.
      def half_turn(pose)
        rows = pose.cols.map(&:bit_length).max
        cols = pose.cols.reverse.map { |c| c.to_s(2).rjust(rows, '0').reverse.to_i(2) }
        finish(pose.angle + 180, cols, (cols.size * @step) - pose.u - @gap, (rows * @step) - pose.v - @gap, cols.size * @step, rows * @step, pose.squares,
               pose.looks.map { |l, x, y| [l, cols.size - x - (1 << (l >> 5)), rows - y - (1 << (l & 31))] })
      end

      def pose(shape, angle)
        edges = shape.map do |e|
          a = turn(e[0], e[1], angle)
          b = turn(e[2], e[3], angle)
          @swap ? [b[1], b[0], a[1], a[0]] : [*a, *b]
        end
        x0, x1 = edges.flat_map { |e| [e[0], e[2]] }.minmax
        y0, y1 = edges.flat_map { |e| [e[1], e[3]] }.minmax
        w = x1 - x0 + @gap
        h = y1 - y0 + @gap
        return nil if w > @wide + 1e-6 || h > @high + 1e-6

        cols = draw(edges.map { |e| [e[0] - x0 + @half, e[1] - y0 + @half, e[2] - x0 + @half, e[3] - y0 + @half] }, w, h)
        finish(angle, cols, -x0, -y0, w, h, cols.sum { |c| c.to_s(2).count('1') }, looks(cols))
      end

      def finish(angle, cols, u, v, w, h, squares, looks)
        return nil if w > @wide + 1e-6 || h > @high + 1e-6

        last = (((@wide - w) / @step) + 1e-6).floor
        up = (((@high - h) / @step) + 1e-6).floor
        Pose.new(@poses = (@poses || 0) + 1, angle, cols, u, v, w, h, looks, last, (1 << (up + 1)) - 1, squares)
      end

      # The squares touched by a shape grown by half the gap.
      def draw(edges, w, h)
        n = [(w / @step - 1e-6).ceil, 1].max
        m = [(h / @step - 1e-6).ceil, 1].max
        @steps -= (n * 8) + (edges.size * 20)
        cols = Array.new(n, 0)
        cross = Array.new(n) { [] }
        g = @half
        edges.each do |ax, ay, bx, by|
          l = Math.hypot(bx - ax, by - ay)
          next if l < 1e-12

          nx = (by - ay) / l * g
          ny = (ax - bx) / l * g
          lo, hi = ax < bx ? [ax, bx] : [bx, ax]
          from = ((lo - g) / @step).floor.clamp(0, n - 1)
          to = ((hi + g) / @step).floor.clamp(0, n - 1)
          # Columns that see nothing of the round ends.
          plain = ((lo + g) / @step).ceil.clamp(from, to + 1)
          other = ((hi - g) / @step).floor.clamp(plain, to + 1)
          if other > plain
            slope = (by - ay) / (bx - ax)
            rise = slope.abs * @step / 2
            grow = (g * l / (hi - lo)) + rise
            y = ay + (slope * (((plain + 0.5) * @step) - ax))
            plain.upto(other - 1) do |i|
              mark(cols, i, y - grow, y + grow, m)
              y += slope * @step
            end
          end
          [*from...plain, *other..to].each do |i|
            x0 = (i * @step) + 1e-6
            x1 = ((i + 1) * @step) - 1e-6
            low = Float::INFINITY
            top = -low
            if g.positive?
              [[ax, ay], [bx, by]].each do |x, y|
                d = x < x0 ? x0 - x : (x > x1 ? x - x1 : 0.0)
                next if d >= g

                r = Math.sqrt((g * g) - (d * d))
                low = y - r if y - r < low
                top = y + r if y + r > top
              end
            end
            # Both long sides of the grown edge, as far as they run in this column.
            [1, -1].each do |k|
              px = ax + (nx * k)
              py = ay + (ny * k)
              dx = bx - ax
              if dx.abs < 1e-12
                next if px < x0 || px > x1

                t0 = 0.0
                t1 = 1.0
              else
                t0 = (x0 - px) / dx
                t1 = (x1 - px) / dx
                t0, t1 = t1, t0 if t0 > t1
                t0 = 0.0 if t0.negative?
                t1 = 1.0 if t1 > 1
                next if t0 > t1
              end
              [py + ((by - ay) * t0), py + ((by - ay) * t1)].each do |y|
                low = y if y < low
                top = y if y > top
              end
              break if g.zero?
            end
            mark(cols, i, low, top, m) if low <= top
          end
          (((lo / @step) - 0.5).ceil).clamp(0, n).upto((((hi / @step) - 0.5).ceil - 1).clamp(-1, n - 1)) do |i|
            x = (i + 0.5) * @step
            cross[i] << [ay + ((by - ay) * (x - ax) / (bx - ax)), bx > ax ? 1 : -1]
          end
        end
        cross.each_with_index do |list, i|
          inside = 0
          list.sort!.each_with_index do |(y, way), k|
            inside += way
            mark(cols, i, y, list[k + 1][0], m) if inside.positive? && list[k + 1]
          end
        end
        cols
      end

      def mark(cols, i, low, top, m)
        a = ((low + 1e-6) / @step).floor.clamp(0, m - 1)
        b = ((top - 1e-6) / @step).floor.clamp(a, m - 1)
        cols[i] |= ((1 << (b - a + 1)) - 1) << a
      end

      # Splits the squares into blocks, and each block into at most four of 2**n by 2**m that may overlap.
      def looks(cols)
        out = {}
        i = 0
        while i < cols.size
          j = i
          j += 1 while cols[j + 1] == cols[i]
          across = (j - i + 1).bit_length - 1
          xs = [i, j + 1 - (1 << across)].uniq
          bits = cols[i]
          y = 0
          while bits.positive?
            skip = (bits & -bits).bit_length - 1
            bits >>= skip
            y += skip
            run = (~bits & (bits + 1)).bit_length - 1
            up = run.bit_length - 1
            xs.product([y, y + run - (1 << up)].uniq) { |x, v| out[[(across << 5) + up, x, v]] = across + up }
            bits >>= run
            y += run
          end
          i = j + 1
        end
        out.sort_by { |(_, x, _), size| [-size, x] }.map(&:first)
      end

      # Lays the parts down one after another: on the first sheet with room, as far left as it goes.
      def pack(list, lean)
        papers = []
        put = Array.new(@shapes.size)
        list.each do |item|
          raise Late if clock > @stop

          spot = nil
          (0..papers.size).each do |k|
            papers << Paper.new(@columns, @rows) if k == papers.size
            spot = place(papers[k], item, lean) or next
            pose, x, y = spot
            papers[k].take(pose, x, y)
            put[item.index] = [k, pose, x, y]
            break
          end
          papers.pop if spot.nil?
        end
        [put, papers]
      end

      def place(paper, item, lean)
        best = nil
        found = nil
        item.poses.each do |pose|
          next if paper.free < pose.squares

          width = pose.cols.size * lean
          x, y = find(paper, pose, best ? [pose.last, (best - width).ceil].min : pose.last)
          next unless x && (best.nil? || x + width < best || (x + width == best && y < found[2]))

          best = x + width
          found = [pose, x, y]
        end
        found
      end

      # The first column, and the lowest place in it, where a part fits. last: no need to look further.
      def find(paper, pose, last)
        x = start = paper.from[pose.id] || 0
        looks = pose.looks
        n = looks.size
        levels = paper.levels
        fit = pose.fit
        while x <= last
          ok = fit
          i = 0
          while i < n
            level, dx, dy = looks[i]
            ok &= ((l = levels[level]) && l[x + dx] || paper.block(level, x + dx)) >> dy
            break if ok.zero?

            i += 1
          end
          break if i == n

          x += 1
        end
        paper.from[pose.id] = x
        @steps -= ((x - start) * 3) + n
        x <= last ? [x, (ok & -ok).bit_length - 1] : nil
      end

      def try(list, best, lean)
        put, papers = pack(list, lean)
        return best if papers.empty?

        result = [put.map { |k, pose, x, y| pose && located(k, pose, x, y) }, papers.size]
        reach = papers[-1].reach * @step / @long
        score = [put.count(&:nil?), papers.size, reach]
        return best if best && (score <=> best[0]) >= 0

        @list = list
        @best = [score, result]
      end

      def located(sheet, pose, x, y)
        out = [[x * @step, y * @step], [pose.w - @gap, pose.h - @gap], [pose.u, pose.v]]
        out.each(&:reverse!) if @swap
        [sheet, *out[0], pose.angle, *out[1], *out[2]]
      end

      # Changes the best order a little, again and again, as long as there is time.
      def improve(items, best)
        rng = Random.new(1)
        list = @list || items
        left = items.size * 20
        while @steps.positive? && list.size > 1 && (left -= 1).positive?
          next_list = list.dup
          rng.rand(1..3).times do
            a = rng.rand(list.size)
            next_list.insert((a + rng.rand(-(list.size / 3) - 1..(list.size / 3) + 1)).clamp(0, list.size - 1), next_list.delete_at(a))
          end
          won = try(next_list, best, rng.rand < 0.5 ? 0.5 : 1.0)
          list = next_list if won != best
          best = won
        end
        best
      end

      # How far along the sheet the last sheet of a result is used, to compare it with ours.
      def score_of(first)
        put, count = first
        ends = put.compact.select { |s| s[0] == count - 1 }.map { |s| @swap ? s[2] + s[5] : s[1] + s[4] }
        [put.count(&:nil?), count, (ends.max + @gap) / @long]
      end
    end
  end
end
