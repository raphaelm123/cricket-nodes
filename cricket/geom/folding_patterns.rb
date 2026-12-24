# frozen_string_literal: true

require_relative 'folding'

module Cricket
  module Folding
    # Crease patterns, lying on the ground with their lower left corner near 0, 0.
    module Patterns
      M = -180.0
      V = 180.0
      TWIST = [[1, 1, -1, 1, -1, 1, 1, -1], [-1, 1, 1, 1, 1, -1, 1, -1]].freeze # one of the few ways that fold without bending a panel

      module_function

      # Straight folds along y, zigzag folds along x. lean: how far the zigzag of every row leans up and down.
      # The panels are parallelograms when all rows lean the same.
      def zigzag(columns, rows, w, heights, leans)
        paper = Paper.new
        y = [0.0]
        heights.each { |h| y << (y.last + h) }
        (0..rows).each { |j| (0..columns).each { |i| paper.at([i, j], i * w, y[j] + (i.odd? ? leans[j] : 0)) } }
        rows.times { |j| columns.times { |i| paper.panel([i, j], [i + 1, j], [i + 1, j + 1], [i, j + 1]) } }
        (0..rows).each { |j| columns.times { |i| paper.fold([i, j], [i + 1, j], j.odd? ? M : V) } }
        rows.times { |j| (0..columns).each { |i| paper.fold([i, j], [i, j + 1], (i + j).even? ? M : V) } }
        paper.pattern
      end

      def miura(columns, rows, w, h, angle) = zigzag(columns, rows, w, [h] * rows, [w / Math.tan(angle * DEG)] * (rows + 1))

      # Miura whose zigzags lean more and less in turn. Folded, the sheet bends into an arc: folded flat it has
      # turned by `bend` degrees in all.
      def arch(columns, rows, w, h, angle, bend)
        half = bend / (2.0 * [rows - 1, 1].max)
        a, b = [angle + half, angle - half]
        if a > 89 || b < 15
          raise CricketError, "This many rows cannot bend by #{bend.round} degrees. Use more rows, less bend, or an angle nearer to 50"
        end

        lean = [w / Math.tan(b * DEG), w / Math.tan(a * DEG)] # in this order the arc stands on its ends
        d = lean[1] - lean[0]
        # Short and long sides in turn; both keep the middle of a panel h high.
        raise CricketError, "The panels are too low for this bend. Use a height above #{(d.abs / 2 * 1.05).ceil} mm, more rows or less bend" if h <= d.abs / 2 * 1.05

        zigzag(columns, rows, w, Array.new(rows) { |j| h + (j.even? ? -d / 2 : d / 2) }, Array.new(rows + 1) { |j| lean[j % 2] })
      end

      def pleats(columns, w, h)
        paper = Paper.new
        (0..columns).each { |i| 2.times { |j| paper.at([i, j], i * w, j * h) } }
        columns.times { |i| paper.panel([i, 0], [i + 1, 0], [i + 1, 1], [i, 1]) }
        (0..columns).each { |i| paper.fold([i, 0], [i, 1], i.odd? ? M : V) }
        paper.pattern
      end

      # Rows of triangles. Every second row moves along by half a triangle; half triangles fill the ends.
      def yoshimura(columns, rows, w, h)
        paper = Paper.new
        line = lambda do |j|
          xs = j.even? ? (0..columns).map { |i| i * 2 } : [0, *(0...columns).map { |i| (i * 2) + 1 }, columns * 2]
          xs.map { |x| paper.at([x, j], x * w / 2, j * h) && [x, j] }
        end
        rows_ = (0..rows).map(&line)
        rows_.each { |r| r.each_cons(2) { |a, b| paper.fold(a, b, V) } }
        rows.times do |j|
          low, high = rows_[j], rows_[j + 1]
          a = b = 0
          while a < low.size - 1 || b < high.size - 1
            # the next corner further along, below or above
            if b == high.size - 1 || (a < low.size - 1 && low[a + 1][0] + low[a][0] < high[b + 1][0] + high[b][0]) || (a < low.size - 1 && low[a + 1][0] + low[a][0] == high[b + 1][0] + high[b][0] && j.odd?)
              paper.panel(low[a], low[a + 1], high[b])
              a += 1
            else
              paper.panel(low[a], high[b + 1], high[b])
              b += 1
            end
            paper.fold(low[a], high[b], M) if low[a][0] != high[b][0]
          end
        end
        paper.pattern
      end

      # Squares with a cross and an upright line; every second row moves along by half a square.
      def waterbomb(columns, rows, w, h)
        paper = Paper.new
        n = columns * 2
        (0..rows).each { |j| (0..n).each { |k| paper.at([k, 2 * j], k * w / 2, j * h) } }
        (0..rows).each { |j| n.times { |k| paper.fold([k, 2 * j], [k + 1, 2 * j], M) } }
        rows.times do |j|
          lo = 2 * j
          mid = lo + 1
          hi = lo + 2
          (0..n).each do |k|
            next paper.fold([k, lo], [k, hi], M) unless (k + j).odd?

            paper.at([k, mid], k * w / 2, (j + 0.5) * h)
            paper.fold([k, lo], [k, mid], M)
            paper.fold([k, mid], [k, hi], M)
            [k - 1, k + 1].each { |q| [lo, hi].each { |y| paper.fold([q, y], [k, mid], V) } if q.between?(0, n) }
          end
          (0..n).each do |k|
            next unless (k + j).odd?

            c = [k, mid]
            if k.positive?
              paper.panel([k - 1, lo], [k, lo], c)
              paper.panel(c, [k, hi], [k - 1, hi])
              paper.panel([k - 1, hi], [k - 1, lo], c)
            end
            next unless k < n

            paper.panel([k, lo], [k + 1, lo], c)
            paper.panel([k + 1, hi], [k, hi], c)
            paper.panel([k + 1, lo], [k + 1, hi], c)
          end
        end
        paper.pattern
      end

      # Ron Resch's triangles: flat triangles that close to a skin, with the spare paper of the stars between
      # them tucked away behind. Every star is a triangle twice as large, cut into six from its middle.
      def resch(columns, rows, side)
        paper = Paper.new
        d = side * Math.sqrt(3)
        out = [0, 120, 240].map { |a| [Math.cos(a * DEG), Math.sin(a * DEG)] }
        to = [[1, 0], [-1, 1], [0, -1]] # the next star in these directions
        middle = ->(q, r) { [(q + (r / 2.0)) * d, r * side * 1.5] }
        tip = lambda do |q, r, k|
          x, y = middle.(q, r)
          paper.at([q, r, k], x + (out[k][0] * d * 2 / 3), y + (out[k][1] * d * 2 / 3))
          [q, r, k]
        end
        stars = (0...rows).flat_map { |r| (0...columns).map { |i| [i - (r / 2), r] } }
        known = stars.to_h { |s| [s, true] }
        stars.each do |q, r|
          o = [q, r]
          paper.at(o, *middle.(q, r))
          # tips of this star, and between them the tips of its neighbours that touch the middles of its sides
          ring = 3.times.flat_map { |k| b = to[(k + 2) % 3]; [tip.(q, r, k), tip.(q - b[0], r - b[1], (k + 2) % 3)] }
          ring.each_with_index do |p, i|
            n = ring[(i + 1) % 6]
            paper.panel(o, p, n)
            paper.fold(p, n, -90)
            paper.fold(o, p, i.even? ? V : -60)
          end
          paper.panel(tip.(q, r, 0), tip.(q + 1, r, 1), tip.(q, r + 1, 2)) if known[[q + 1, r]] && known[[q, r + 1]]
          paper.panel(tip.(q, r, 1), tip.(q, r + 1, 2), tip.(q - 1, r + 1, 0)) if known[[q, r + 1]] && known[[q - 1, r + 1]]
        end
        paper.pattern
      end

      # Squares that turn as they fold, with a pleat running out of every side. Neighbours turn opposite ways.
      # gap: smallest side of the still panels between them. side: of the turning squares.
      def twists(columns, rows, gap, side, angle, marks = TWIST)
        paper = Paper.new
        r = side / Math.sqrt(2)
        tile = gap + (2 * r * Math.cos((45 - angle) * DEG))
        w = columns * tile
        h = rows * tile
        spot = lambda do |i, j, k|
          a = (45 + (90 * k) + ((i + j).even? ? angle : -angle)) * DEG
          [((i + 0.5) * tile) + (r * Math.cos(a)), ((j + 0.5) * tile) + (r * Math.sin(a))]
        end
        # A corner of a square, or the point on the edge of the sheet that its pleat runs to.
        name = lambda do |i, j, k|
          inside = [i.clamp(0, columns - 1), j.clamp(0, rows - 1)]
          if inside == [i, j] then paper.at([i, j, k], *spot.(i, j, k))
          elsif inside[0] == i then paper.at([i, j, k], spot.(i, inside[1], 3 - k)[0], j.negative? ? 0 : h)
          elsif inside[1] == j then paper.at([i, j, k], i.negative? ? 0 : w, spot.(inside[0], j, k ^ 1)[1])
          else paper.at([i, j, k], i.negative? ? 0 : w, j.negative? ? 0 : h)
          end
          [i, j, k]
        end
        (-1..columns).each do |i|
          (-1..rows).each do |j|
            here = marks[(i + j) % 2]
            c = Array.new(4) { |k| name.(i, j, k) }
            if i.between?(0, columns - 1) && j.between?(0, rows - 1)
              paper.panel(*c)
              4.times { |k| paper.fold(c[k], c[(k + 1) % 4], here[k] * 180) }
            end
            if i < columns && j.between?(0, rows - 1)
              a, b = [name.(i + 1, j, 2), name.(i + 1, j, 1)]
              paper.panel(c[3], a, b, c[0])
              paper.fold(c[0], b, here[4] * 180)
              paper.fold(c[3], a, here[5] * 180)
            end
            if j < rows && i.between?(0, columns - 1)
              a, b = [name.(i, j + 1, 3), name.(i, j + 1, 2)]
              paper.panel(c[1], c[0], a, b)
              paper.fold(c[0], a, here[6] * 180)
              paper.fold(c[1], b, here[7] * 180)
            end
            paper.panel(c[0], name.(i + 1, j, 1), name.(i + 1, j + 1, 2), name.(i, j + 1, 3)) if i < columns && j < rows
          end
        end
        paper.pattern
      end

      ALL = ['miura', 'arched miura', 'waterbomb', 'yoshimura', 'pleats', 'resch triangles', 'square twist'].freeze

      def count(kind, columns, rows)
        case kind
        when 'waterbomb' then columns * rows * 6
        when 'yoshimura' then rows * ((2 * columns) + 1)
        when 'pleats' then columns
        when 'resch triangles' then columns * rows * 8
        when 'square twist' then ((2 * columns) + 1) * ((2 * rows) + 1)
        else columns * rows
        end
      end

      def make(kind, columns, rows, w, h, angle, bend)
        n = count(kind, columns, rows)
        raise CricketError, "This makes #{n} panels. Use at most #{MOST}" if n > MOST

        case kind
        when 'miura' then miura(columns, rows, w, h, angle)
        when 'arched miura' then arch(columns, rows, w, h, angle, bend)
        when 'waterbomb' then waterbomb(columns, rows, w, h)
        when 'yoshimura' then yoshimura(columns, rows, w, h)
        when 'pleats' then pleats(columns, w, h)
        when 'resch triangles' then resch(columns, rows, w)
        else
          raise CricketError, 'For the square twist use an angle from 50 to 80' unless angle.between?(50, 80)

          twists(columns, rows, w, h, 90 - angle)
        end
      end
    end
  end
end
