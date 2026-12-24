# frozen_string_literal: true

module Cricket
  # Tilings of the plane. Tiles are flat [[x, y], ...] outlines that run anticlockwise.
  module Tilings
    MOST = 20_000
    PHI = (1 + Math.sqrt(5)) / 2
    S3 = Math.sqrt(3)

    # points: outline. kind: 0 for the smallest kind of tile, then 1, 2. turn: the way it lies, in degrees.
    Tile = Struct.new(:points, :kind, :middle, :turn)

    module_function

    def rad(degrees) = degrees * Math::PI / 180
    def polar(r, degrees) = [r * Math.cos(rad(degrees)), r * Math.sin(rad(degrees))]

    # Distance from the middle to a corner and to a side, for sides of length 1.
    def corner(n) = 0.5 / Math.sin(Math::PI / n)
    def side(n) = 0.5 / Math.tan(Math::PI / n)

    # A regular tile with sides of 1: [corners, x, y, direction of the first corner].
    def at(n, r, towards, first) = [n, *polar(r, towards), first]

    # Each regular tiling as two steps that repeat it, and the tiles in one step. The first step runs along x.
    REGULAR = {
      'squares' => -> { [[1, 0], [0, 1], [[4, 0, 0, 45]]] },
      'triangles' => -> { [[1, 0], [0.5, S3 / 2], [[3, 0, 0, 90], [3, 0.5, S3 / 6, 270]]] },
      'hexagons' => -> { [[S3, 0], [S3 / 2, 1.5], [[6, 0, 0, 30]]] },
      'octagons and squares' => lambda {
        d = 1 + Math.sqrt(2)
        [[d, 0], [0, d], [[8, 0, 0, 22.5], [4, d / 2, d / 2, 0]]]
      },
      'dodecagons and triangles' => lambda {
        d = 2 + S3
        [[d, 0], [d / 2, d * S3 / 2], [[12, 0, 0, 15], at(3, d / S3, 30, 30), at(3, d / S3, 90, 90)]]
      },
      'dodecagons, hexagons and squares' => lambda {
        d = 3 + S3
        [[d, 0], [d / 2, d * S3 / 2],
         [[12, 0, 0, 15], at(6, d / S3, 30, 0), at(6, d / S3, 90, 0), at(4, d / 2, 0, 45), at(4, d / 2, 60, 105), at(4, d / 2, 120, 165)]]
      },
      'hexagons, squares and triangles' => lambda {
        d = 1 + S3
        [[d, 0], [d / 2, d * S3 / 2],
         [[6, 0, 0, 30], at(3, d / S3, 30, 90), at(3, d / S3, 90, 30), at(4, d / 2, 0, 45), at(4, d / 2, 60, 105), at(4, d / 2, 120, 165)]]
      },
      'hexagons and triangles' => -> { [[2, 0], [1, S3], [[6, 0, 0, 0], at(3, 2 / S3, 30, 30), at(3, 2 / S3, 90, 90)]] },
      'squares and triangles' => lambda {
        d = Math.sqrt(2 + S3)
        r = S3 / 6
        pair = ->(x, y, a) { [a, a + 180].map { |t| p = polar(r, t); [3, x + p[0], y + p[1], t] } }
        [[d, 0], [0, d], [[4, 0, 0, 30], [4, d / 2, d / 2, 60], *pair.(d / 2, 0, 225), *pair.(0, d / 2, 315)]]
      },
      'rows of squares and triangles' => -> { [[1, 0], [0.5, 1 + (S3 / 2)], [[4, 0, 0, 45], [3, 0, 0.5 + (S3 / 6), 90], [3, 0.5, 0.5 + (S3 / 3), 270]]] },
      'hexagons in triangles' => lambda {
        # A net of triangles in which every seventh corner makes way for a hexagon.
        lean = Math.atan2(S3 / 2, 2.5) * 180 / Math::PI
        near = [0, 1, 2, 3, 4, 5].map { |k| polar(1, k * 60) } # corners beside the one that is left out
        d = Math.sqrt(7)
        # Six triangles stand on the sides of the hexagon; the last two fill the gaps between three hexagons.
        tiles = 6.times.map { |k| m = polar(2 / S3, (k * 60) + 30); [3, *m, (k * 60) + 30] }
        tiles += [0, 1].map do |k|
          (px, py), (qx, qy) = near[k], near[k - 1]
          m = [((4 * px) + qx) / 3, ((4 * py) + qy) / 3] # of the corners p, 2p and p + q
          [3, *m, Math.atan2(py - m[1], px - m[0]) * 180 / Math::PI]
        end
        spin = ->((n, x, y, t)) { r = Math.hypot(x, y); [n, *polar(r, (Math.atan2(y, x) * 180 / Math::PI) - lean), t - lean] }
        [[d, 0], [d / 2, d * S3 / 2], [[6, 0, 0, 0], *tiles].map(&spin)]
      }
    }.freeze
    PENROSE = ['penrose rhombs', 'penrose kites and darts'].freeze
    KINDS = (REGULAR.keys + PENROSE).freeze

    # How far a regular tiling runs along x and y before it repeats, for sides of 1.
    def period(kind)
      (ax, _), (bx, by), = REGULAR[kind].call
      bx.zero? ? [ax, by] : [ax, by * 2]
    end

    def polygon(n, x, y, first) = Array.new(n) { |k| p = polar(corner(n), first + (k * 360.0 / n)); [x + p[0], y + p[1]] }

    # Tiles with sides of `size` that touch the box from (-w/2, -d/2) to (w/2, d/2). The middle of a tile lies at 0, 0.
    def cover(kind, size, w, d)
      return penrose(kind, size, w, d) if PENROSE.include?(kind)

      a, b, tiles = REGULAR[kind].call
      each = a[0] * b[1] / tiles.size * size * size
      check((w + (3 * size)) * (d + (3 * size)) / each)
      sizes = tiles.map(&:first).uniq.sort
      reach = tiles.map { |n, x, y| Math.hypot(x, y) + corner(n) }.max
      u = (w / 2.0 / size) + reach
      v = (d / 2.0 / size) + reach
      rows = (v / b[1]).ceil
      out = []
      (-rows..rows).each do |j|
        ((-u - (j * b[0])) / a[0]).floor.upto(((u - (j * b[0])) / a[0]).ceil) do |i|
          ox = (i * a[0]) + (j * b[0])
          oy = j * b[1]
          tiles.each do |n, x, y, t|
            r = corner(n)
            next if (ox + x).abs > (w / 2.0 / size) + r || (oy + y).abs > (d / 2.0 / size) + r

            out << Tile.new(polygon(n, ox + x, oy + y, t).map { |px, py| [px * size, py * size] }, sizes.index(n), [(ox + x) * size, (oy + y) * size], t % 360)
          end
        end
      end
      out
    end

    def check(count)
      raise CricketError, "This makes about #{count.round} tiles. Use at most #{MOST}: a longer side, or a smaller area" if count > MOST
    end

    # ---- Penrose ---------------------------------------------------------------------------

    # Half tiles are triangles [sort, a, b, c]. Every round cuts them into smaller ones of the same two sorts.
    def halves(kind, list)
      rhombs = kind == PENROSE[0]
      part = ->(p, q) { [p[0] + ((q[0] - p[0]) / PHI), p[1] + ((q[1] - p[1]) / PHI)] }
      list.flat_map do |sort, a, b, c|
        if rhombs && sort.zero?
          p = part.(a, b)
          [[0, c, p, b], [1, p, c, a]]
        elsif rhombs
          q = part.(b, a)
          r = part.(b, c)
          [[1, r, c, a], [1, q, r, b], [0, r, q, a]]
        elsif sort.zero?
          q = part.(a, b)
          r = part.(b, c)
          [[1, r, q, b], [0, q, a, r], [0, c, a, r]]
        else
          p = part.(c, a)
          [[1, b, p, a], [0, p, c, b]]
        end
      end
    end

    # A wheel of ten halves, large enough that every side is `size` after a number of rounds.
    def wheel(kind, radius)
      Array.new(10) do |k|
        p, q = [-18, 18].map { |t| polar(radius, (k * 36) + t) }
        p, q = q, p if k.odd?
        kind == PENROSE[0] ? [0, [0.0, 0.0], p, q] : [0, p, [0.0, 0.0], q]
      end
    end

    def penrose(kind, size, w, d)
      check((w + (4 * size)) * (d + (4 * size)) / (size * size * (kind == PENROSE[0] ? 0.81 : 0.5)))
      need = (Math.hypot(w, d) / 2) + (3 * size)
      rounds = [(Math.log(need / (size * Math.cos(rad(18)))) / Math.log(PHI)).ceil, 2].max
      long = size * (PHI**rounds)
      list = wheel(kind, long)
      rounds.times do
        list = halves(kind, list)
        long /= PHI
        x = (w / 2.0) + (2 * long) + (2 * size)
        y = (d / 2.0) + (2 * long) + (2 * size)
        list.select! { |_, a, _, _| a[0].abs < x && a[1].abs < y }
      end
      whole(kind, list).select { |t| t.points.map(&:first).minmax.then { |l, h| l <= w / 2.0 && h >= -w / 2.0 } && t.points.map(&:last).minmax.then { |l, h| l <= d / 2.0 && h >= -d / 2.0 } }
    end

    # Joins every half with its mirror image. A half at the rim gets its other half back.
    def whole(kind, list)
      seen = Spots.new((list.empty? ? 1.0 : Math.hypot(list[0][1][0] - list[0][2][0], list[0][1][1] - list[0][2][1])) * 1e-5)
      list.filter_map do |sort, a, b, c|
        # The halves meet along b c. Kites and darts start at their tip.
        rhomb = kind == PENROSE[0]
        b, c = c, b if !rhomb && sort == 1
        pts = [b, a, c, mirror(a, b, c)]
        pts = [pts[0], pts[3], pts[2], pts[1]] if Poly.area_2d(pts).negative?
        mid = Poly.centroid_2d(pts)
        next unless seen.fresh?(mid)

        Tile.new(pts, rhomb ? sort : 1 - sort, mid, (Math.atan2(b[1] - mid[1], b[0] - mid[0]) * 180 / Math::PI) % 360)
      end
    end

    def mirror(r, p, q)
      ux = q[0] - p[0]
      uy = q[1] - p[1]
      t = (((r[0] - p[0]) * ux) + ((r[1] - p[1]) * uy)) / ((ux * ux) + (uy * uy))
      [(2 * (p[0] + (ux * t))) - r[0], (2 * (p[1] + (uy * t))) - r[1]]
    end

    # ---- cutting off at an outline -----------------------------------------------------------

    # Pieces of the tile inside the outline.
    def clip(tile, outline)
      pts = tile.points
      bend = (0...pts.size).find { |i| turn(pts[i - 2], pts[i - 1], pts[i]) < -1e-9 * Poly.area_2d(pts) }
      return clip_convex(pts, outline) unless bend

      # Only darts have a hollow corner. Cut from there to the tip opposite, and glue the halves again.
      r = pts.rotate(bend - 1)
      sides = [[r[0], r[1], r[2]], [r[0], r[2], r[3]]].map { |t| clip_convex(t, outline) }
      return [pts] if sides.all? { |s| s.size == 1 } && (Poly.area_2d(sides[0][0]) + Poly.area_2d(sides[1][0]) - Poly.area_2d(pts)).abs < 1e-9 * Poly.area_2d(pts)

      curve = ->(p) { Curve.new(p.map { |x, y| V3.new(x, y, 0) }, closed: true) }
      Fabrication.combine([curve.(pts)], [], [curve.(outline)], [], 'intersection').map { |o, _| o.points.map { |p| [p.x, p.y] } }
    end

    def turn(a, b, c) = ((b[0] - a[0]) * (c[1] - b[1])) - ((b[1] - a[1]) * (c[0] - b[0]))

    # What is left of the outline inside a tile without hollow corners.
    def clip_convex(tile, outline)
      pieces = [outline]
      tile.each_with_index do |b, i|
        a = tile[i - 1]
        l = Math.hypot(b[0] - a[0], b[1] - a[1])
        nx = (b[1] - a[1]) / l
        ny = (a[0] - b[0]) / l
        pieces = pieces.flat_map { |p| Poly.cut_2d(p, nx, ny, (nx * a[0]) + (ny * a[1])) }
        return [] if pieces.empty?
      end
      pieces
    end

    # Is the tile wholly inside the outline, wholly outside, or cut by it?
    def side_of(pts, outline, box)
      x0, x1 = pts.map(&:first).minmax
      y0, y1 = pts.map(&:last).minmax
      return :out if x1 <= box[0] || x0 >= box[1] || y1 <= box[2] || y0 >= box[3]
      return :cut if outline.each_with_index.any? do |b, i|
        a = outline[i - 1]
        next false if (a[0] < x0 && b[0] < x0) || (a[0] > x1 && b[0] > x1) || (a[1] < y0 && b[1] < y0) || (a[1] > y1 && b[1] > y1)

        Poly.inside_2d?(pts, *a) || pts.each_with_index.any? { |q, k| Poly.segments_cross?(a, b, pts[k - 1], q) }
      end

      mid = Poly.centroid_2d(pts)
      Poly.inside_2d?(outline, *mid) ? :in : :out
    end
  end

  # Gives points that lie on top of each other the same number.
  class Spots
    attr_reader :all

    def initialize(tolerance)
      @tol = tolerance
      @cell = tolerance * 16
      @cells = {}
      @all = []
    end

    def size = @all.size
    def [](i) = @all[i]

    def id(point)
      find(point) || begin
        (@cells[((point[0] / @cell).floor * 73_856_093) ^ ((point[1] / @cell).floor * 19_349_663)] ||= []) << @all.size
        @all << point
        @all.size - 1
      end
    end

    # True the first time a place is seen.
    def fresh?(point)
      n = size
      id(point) == n
    end

    private

    def find(point)
      x, y = point
      ((x - @tol) / @cell).floor.upto(((x + @tol) / @cell).floor) do |i|
        ((y - @tol) / @cell).floor.upto(((y + @tol) / @cell).floor) do |j|
          k = @cells[(i * 73_856_093) ^ (j * 19_349_663)]&.find { |n| (@all[n][0] - x).abs <= @tol && (@all[n][1] - y).abs <= @tol }
          return k if k
        end
      end
      nil
    end
  end

  # Straight lines between numbered spots, and the areas they enclose.
  class LineNet
    attr_reader :spots, :edges

    def initialize(tolerance)
      @spots = Spots.new(tolerance)
      @edges = {} # [a, b] in both directions
    end

    def add(p, q)
      a = @spots.id(p)
      b = @spots.id(q)
      return if a == b

      @edges[[a, b]] = @edges[[b, a]] = true
      [a, b]
    end

    # Walks round every area with the area on the left. The outside of a group of lines comes out clockwise.
    def faces
      ways = Hash.new { |h, k| h[k] = [] }
      @edges.each_key { |a, b| ways[a] << b }
      nxt = {}
      ways.each do |a, list|
        x, y = @spots[a]
        list.sort_by! { |b| Math.atan2(@spots[b][1] - y, @spots[b][0] - x) }
        list.each_with_index { |b, i| nxt[[b, a]] = [a, list[i - 1]] }
      end
      out = []
      until nxt.empty?
        cur, = nxt.first
        walk = []
        while (to = nxt.delete(cur))
          walk << cur[0]
          cur = to
        end
        out << walk
      end
      out
    end
  end

  # Star patterns by the "polygons in contact" method (E. H. Hankin, 1925): from the middle of every side of a
  # tile two lines run inwards, each until it meets the line of a neighbouring side.
  class StarLines
    attr_reader :bent

    # tiles: [[x, y], ...] anticlockwise. reach: 1 = lines stop where they meet the next side's line, 2 and 3 = go on.
    def initialize(tiles, angle, reach)
      @tiles = tiles
      @angle = angle * Math::PI / 180
      @reach = reach
      @bent = 0
      sides = tiles.sum { |t| t.each_with_index.sum { |b, i| Math.hypot(b[0] - t[i - 1][0], b[1] - t[i - 1][1]) } }
      @side = sides / tiles.sum(&:size)
      @net = LineNet.new(@side * 1e-5)
      @chains = [] # points of a line through one tile, with the side it starts and ends on
      @tiles.each { |t| draw(t) }
      close_rim
    end

    # Areas between the lines, each with the number of sides of the tile it is the star of (0 = none).
    def areas
      cell = @side * 2
      middles = Hash.new { |h, k| h[k] = [] }
      @tiles.each { |t| m = Poly.centroid_2d(t); middles[[(m[0] / cell).floor, (m[1] / cell).floor]] << [m, t.size] }
      @net.faces.filter_map do |ids|
        next if ids.each_with_index.any? { |b, i| @outside.key?([ids[i - 1], b]) }

        pts = ids.map { |i| @net.spots[i] }
        next if Poly.area_2d(pts) <= @side * @side * 1e-9

        x0, x1 = pts.map(&:first).minmax.map { |v| (v / cell).floor }
        y0, y1 = pts.map(&:last).minmax.map { |v| (v / cell).floor }
        star = nil
        x0.upto(x1) { |i| y0.upto(y1) { |j| star ||= middles.fetch([i, j], []).find { |m, _| Poly.inside_2d?(pts, *m) } } }
        [pts, star ? star[1] : 0]
      end
    end

    # The lines joined into long ones that run straight on over the sides of the tiles: [points, closed].
    def strands
      ends = Hash.new { |h, k| h[k] = [] }
      @chains.each_with_index { |(_, from, to), i| ends[[from, 0]] << [i, 0]; ends[[to, 1]] << [i, 1] }
      used = Array.new(@chains.size)
      follow = lambda do |i, leave|
        out = []
        loop do
          used[i] = true
          pts = @chains[i][0]
          out.concat((leave == 1 ? pts : pts.reverse).drop(1))
          i, enter = ends[[@chains[i][leave + 1], leave]].find { |j, _| j != i && !used[j] }
          return out unless i

          leave = 1 - enter
        end
      end
      @chains.each_index.filter_map do |i|
        next if used[i]

        pts = [@chains[i][0][0], *follow.(i, 1)]
        shut = same?(pts[0], pts[-1])
        if shut then pts.pop
        else pts = follow.(i, 0).drop(@chains[i][0].size - 1).reverse + pts
        end
        [corners(pts, shut), shut]
      end
    end

    private

    # Only the points where a line really turns.
    def corners(pts, shut)
      n = pts.size
      pts.each_index.select do |i|
        next true if !shut && (i.zero? || i == n - 1)

        a, b, c = pts[i - 1], pts[i], pts[(i + 1) % n]
        ((b[0] - a[0]) * (c[1] - b[1]) - ((b[1] - a[1]) * (c[0] - b[0]))).abs > @side * 1e-6 * Math.hypot(c[0] - a[0], c[1] - a[1])
      end.map { |i| pts[i] }
    end

    def same?(a, b) = (a[0] - b[0]).abs + (a[1] - b[1]).abs < @side * 1e-5

    def draw(tile)
      n = tile.size
      mid = tile.each_index.map { |i| [(tile[i][0] + tile[(i + 1) % n][0]) / 2, (tile[i][1] + tile[(i + 1) % n][1]) / 2] }
      way = tile.each_index.map do |i|
        dx = tile[(i + 1) % n][0] - tile[i][0]
        dy = tile[(i + 1) % n][1] - tile[i][1]
        l = Math.hypot(dx, dy)
        [dx / l, dy / l]
      end
      c = Math.cos(@angle)
      s = Math.sin(@angle)
      most = [@reach, (n - 1) / 2].min
      lines = tile.each_index.map do |i|
        chain = nil
        most.downto(1) do |k|
          j = (i + k) % n
          ux, uy = way[i]
          vx, vy = way[j]
          p = meet(mid[i], [(ux * c) - (uy * s), (ux * s) + (uy * c)], mid[j], [(-vx * c) - (vy * s), (vx * s) - (vy * c)])
          next unless p && Poly.inside_2d?(tile, *p)

          break chain = [[mid[i], p, mid[j]], j]
        end
        chain || bend(tile, mid, i)
      end
      lines.each_with_index { |(pts, j), i| @chains << [pts, @net.spots.id(mid[i]), @net.spots.id(mid[j])] }
      split(lines.flat_map { |pts, _| pts.each_cons(2).to_a })
    end

    # Where the two lines at a corner miss each other they are joined directly.
    def bend(tile, mid, i)
      j = (i + 1) % tile.size
      corner = tile[j]
      if Tilings.turn(tile[i], corner, tile[(j + 1) % tile.size]).negative?
        @bent += 1
        m = Poly.centroid_2d(tile)
        return [[mid[i], [(corner[0] + m[0]) / 2, (corner[1] + m[1]) / 2], mid[j]], j]
      end
      @bent += 1 if [[mid[i], mid[j]], [mid[j], mid[i]]].any? { |p, q| (corner_angle(corner, p, q) - @angle).abs > 1e-6 }
      [[mid[i], mid[j]], j]
    end

    def corner_angle(a, b, c)
      ux = a[0] - b[0]
      uy = a[1] - b[1]
      vx = c[0] - b[0]
      vy = c[1] - b[1]
      Math.atan2(((ux * vy) - (uy * vx)).abs, (ux * vx) + (uy * vy))
    end

    # Where two rays meet in front of both of them.
    def meet(p, u, q, v)
      den = (u[0] * v[1]) - (u[1] * v[0])
      return nil if den.abs < 1e-9

      dx = q[0] - p[0]
      dy = q[1] - p[1]
      s = ((dx * v[1]) - (dy * v[0])) / den
      t = ((dx * u[1]) - (dy * u[0])) / den
      s > @side * 1e-6 && t > @side * 1e-6 ? [p[0] + (u[0] * s), p[1] + (u[1] * s)] : nil
    end

    # Adds the lines of one tile, divided where they cross.
    def split(segs)
      cuts = Array.new(segs.size) { [0.0, 1.0] }
      segs.each_with_index do |(a, b), i|
        (i + 1).upto(segs.size - 1) do |j|
          s, t = Intersect.segments(a, b, *segs[j])
          next unless s

          cuts[i] << s
          cuts[j] << t
        end
      end
      segs.each_with_index do |(a, b), i|
        cuts[i].uniq.sort.map { |t| [a[0] + ((b[0] - a[0]) * t), a[1] + ((b[1] - a[1]) * t)] }.each_cons(2) { |p, q| @net.add(p, q) }
      end
    end

    # Sides that belong to one tile only close the pattern at its rim.
    def close_rim
      corners = Spots.new(@side * 1e-5)
      seen = {}
      @tiles.each do |t|
        ids = t.map { |p| corners.id(p) }
        ids.each_with_index { |b, i| seen[[ids[i - 1], b]] = [t[i - 1], t[i]] }
      end
      @outside = {}
      seen.each do |(a, b), (p, q)|
        next if seen.key?([b, a])

        m = [(p[0] + q[0]) / 2, (p[1] + q[1]) / 2]
        [[p, m], [m, q]].each { |l| @outside[@net.add(*l).reverse] = true }
      end
    end
  end

  # Drawing by rewriting: every letter of a text is replaced again and again, and a pen follows the result.
  # F and G draw a line, f moves without drawing, + and - turn, | turns back, [ ] go out and back for a branch.
  module LineRules
    MOST = 300_000
    # first text, rules, degrees for a turn, and the direction it starts in
    KINDS = {
      'hilbert' => ['A', 'A=+BF-AFA-FB+, B=-AF+BFB+FA-', 90],
      'hilbert loop' => ['LFL+F+LFL', 'L=-RF+LFL+FR-, R=+LF-RFR-FL+', 90],
      'peano' => ['X', 'X=XFYFX+F+YFXFY-F-XFYFX, Y=YFXFY-F-XFYFX+F+YFXFY', 90],
      'gosper' => ['F', 'F=F-G--G+F++FF+G-, G=+F-GG--G-F++F+G', 60],
      'dragon' => ['FX', 'X=X+YF+, Y=-FX-Y', 90],
      'triangle' => ['XF', 'X=YF+XF+Y, Y=XF-YF-X', 60],
      'snowflake' => ['F--F--F', 'F=F+F--F+F', 60],
      'island' => ['F+F+F+F', 'F=F+F-F-FF+F+F-F', 90],
      'plant' => ['X', 'X=F+[[X]-X]-F[-FX]+X, F=FF', 25, 65]
    }.freeze

    module_function

    def read(text)
      rules = text.split(/[,;\n]/).map(&:strip).reject(&:empty?).to_h do |r|
        m = r.match(/\A(\S)\s*(?:=|->|:)\s*(.*)\z/) or raise CricketError, "Cannot read the rule \"#{r[0, 40]}\". Write rules like X=F+X, F=FF"
        [m[1], m[2].delete(' ')]
      end
      raise CricketError, 'Give at least one rule, such as F=F+F--F+F' if rules.empty?

      rules
    end

    def grow(start, rules, steps)
      count = start.each_char.tally
      size = 0
      steps.times do
        count = count.each_with_object(Hash.new(0)) { |(c, n), h| (rules[c] ? rules[c].each_char : [c]).each { |d| h[d] += n } }
        size = count.each_value.sum
        raise CricketError, "This drawing gets more than #{MOST} letters long. Use fewer steps" if size > MOST
      end
      text = start
      steps.times { text = text.gsub(/./m) { |c| rules[c] || c } }
      text
    end

    # Follows the text. Gives lines of [x, y] with steps of 1.
    def draw(text, angle, start = 0.0)
      full = 360.0 / angle
      whole = full.abs.finite? && (full - full.round).abs < 1e-9 ? full.round.abs : nil # whole turns, so that no error builds up
      x = y = 0.0
      turn = 0
      kept = []
      lines = [[[x, y]]]
      ways = Hash.new do |h, k|
        a = (start + (k * angle)) * Math::PI / 180
        h[k] = [Math.cos(a).then { |v| v.abs < 1e-15 ? 0.0 : v }, Math.sin(a).then { |v| v.abs < 1e-15 ? 0.0 : v }]
      end
      half = 180.0 / angle
      text.each_char do |c|
        case c
        when 'F', 'G', 'f'
          dx, dy = ways[turn]
          x += dx
          y += dy
          c == 'f' ? lines << [[x, y]] : lines[-1] << [x, y]
        when '+' then turn = whole ? (turn + 1) % whole : turn + 1
        when '-' then turn = whole ? (turn - 1) % whole : turn - 1
        when '|' then turn += half
        when '[' then kept << [x, y, turn]
        when ']'
          raise CricketError, 'There is a ] without a [ in the rules' if kept.empty?

          x, y, turn = kept.pop
          lines << [[x, y]]
        end
      end
      raise CricketError, 'There is a [ without a ] in the rules' if kept.any?

      lines.map { |l| straighten(l) }.select { |l| l.size > 1 }
    end

    # Leaves out points in the middle of a straight run.
    def straighten(pts)
      out = []
      pts.each do |p|
        while out.size > 1
          a, b = out[-2], out[-1]
          ux = b[0] - a[0]
          uy = b[1] - a[1]
          vx = p[0] - b[0]
          vy = p[1] - b[1]
          break unless ((ux * vy) - (uy * vx)).abs < 1e-9 * Math.hypot(ux, uy) && ((ux * vx) + (uy * vy)).positive?

          out.pop
        end
        out << p
      end
      out
    end
  end

  # A way through cells that touch each other. Between two cells there is always a way, and only one without extra openings.
  class Maze
    attr_reader :parts, :side # side: the average side of a cell

    # cells: outlines [[x, y], ...]. winding: 1 = long winding ways, 0 = many short dead ends.
    def initialize(cells, seed, winding, loops, width)
      @cells = cells
      @rng = Rng.new(seed)
      sides = cells.sum { |t| t.each_with_index.sum { |b, i| Math.hypot(b[0] - t[i - 1][0], b[1] - t[i - 1][1]) } }
      @side = sides / cells.sum(&:size)
      @narrow = [@side * 0.4, width * 1.6].max
      @spots = Spots.new(@side * 1e-4)
      find_sides
      find_doors
      open(winding, loops)
    end

    # Two ways out at the rim, as far apart as they can be, and the way between them.
    def way
      rims = Hash.new { |h, k| h[k] = [] }
      edges = @owners.filter_map { |e, list| [e, list[0]] if list.size == 1 }
      wide = edges.reject { |e, _| length(e) < @narrow }
      (wide.size > 1 ? wide : edges).each { |e, c| rims[c] << e }
      return nil if rims.empty?

      far = ->(from) { d, = walk(from); rims.keys.select { |c| d[c] }.max_by { |c| [d[c], -c] } }
      a = far.(rims.keys.min)
      b = far.(a)
      gates = [a, b].map { |c| rims[c].max_by { |e| [length(e).round(6), e] } }
      gates[1] = rims[a].reject { |e| e == gates[0] }.max_by { |e| length(e) } if a == b
      return nil unless gates.all?

      gates.each { |e| @open[e] = true }
      _, from = walk(a)
      stops = [b]
      stops << from[stops[-1]] while stops[-1] != a
      pts = [middle(gates[1]), Poly.centroid_2d(@cells[b])]
      stops.each_cons(2) { |c, d| pts << middle(widest(@doors[[c, d].minmax])) << Poly.centroid_2d(@cells[d]) }
      (pts << middle(gates[0])).reverse
    end

    def walls = @owners.keys.reject { |e| @open[e] }.map { |a, b| [@spots[a], @spots[b]] }

    # Outlines of walls of a thickness: [[outline, holes], ...]
    def solids(width)
      net = LineNet.new(@side * 1e-4)
      walls.each { |p, q| net.add(p, q) }
      group = {}
      faces = net.faces
      # Faces that share a line belong to the same wall.
      find = lambda do |k|
        top = k
        top = group[top] while group[top]
        k, group[k] = group[k], top while k != top # keeps the way short, however long the wall
        top
      end
      faces.each { |ids| ids.each_cons(2) { |a, b| a = find.(a); b = find.(b); group[a] = b if a != b } }
      faces.group_by { |ids| find.(ids[0]) }.values.map do |list|
        loops = list.map { |ids| beside(ids.map { |i| net.spots[i] }, width / 2.0) }
        next nil if loops.any?(&:nil?)

        out, holes = loops.partition { |l| Poly.area_2d(l).negative? }
        next nil if out.size != 1

        [out[0].reverse, holes]
      end
    end

    private

    # Every cell as a ring of spots, with the corners of its neighbours that lie on its sides.
    def find_sides
      rings = @cells.map { |c| c.map { |p| @spots.id(p) } }
      grid = Hash.new { |h, k| h[k] = [] }
      @spots.all.each_with_index { |(x, y), i| grid[[(x / @side).floor, (y / @side).floor]] << i }
      tol = @side * 1e-4
      cells = ->(a, b) { ((([a, b].min - tol) / @side).floor..(([a, b].max + tol) / @side).floor) }
      @owners = Hash.new { |h, k| h[k] = [] }
      rings.each_with_index do |ring, c|
        ring.each_with_index do |b, i|
          a = ring[i - 1]
          next if a == b

          (ax, ay), (bx, by) = @spots[a], @spots[b]
          l = Math.hypot(bx - ax, by - ay)
          ux = (bx - ax) / l
          uy = (by - ay) / l
          on = []
          cells.(ax, bx).to_a.product(cells.(ay, by).to_a) do |key|
            grid.fetch(key, []).each do |v|
              x = @spots[v][0] - ax
              y = @spots[v][1] - ay
              t = (x * ux) + (y * uy)
              on << [t, v] if t > tol && t < l - tol && ((x * uy) - (y * ux)).abs < tol * 2
            end
          end
          [a, *on.uniq.sort.map(&:last), b].each_cons(2) { |p, q| @owners[[p, q].minmax] << c }
        end
      end
    end

    def find_doors
      @doors = Hash.new { |h, k| h[k] = [] }
      @owners.each { |e, (a, b)| @doors[[a, b].minmax] << e if b && a != b }
      @next = Array.new(@cells.size) { [] }
      @doors.each_key { |a, b| @next[a] << b; @next[b] << a }
    end

    def length((a, b)) = Math.hypot(@spots[a][0] - @spots[b][0], @spots[a][1] - @spots[b][1])
    def middle((a, b)) = [(@spots[a][0] + @spots[b][0]) / 2, (@spots[a][1] + @spots[b][1]) / 2]
    def widest(list) = list.max_by { |e| length(e) }
    def pass(a, b) = @doors[[a, b].minmax].each { |e| @open[e] = true }.then { @linked[a] << b; @linked[b] << a }

    def open(winding, loops)
      @open = {}
      @linked = Array.new(@cells.size) { [] }
      root = Array.new(@cells.size)
      @cells.each_index do |s|
        next if root[s]

        root[s] = s
        live = [s]
        until live.empty?
          k = @rng.float < winding ? live.size - 1 : @rng.below(live.size)
          c = live[k]
          free = @next[c].reject { |d| root[d] || length(widest(@doors[[c, d].minmax])) < @narrow }
          if free.empty?
            live.delete_at(k)
            next
          end
          d = free[@rng.below(free.size)]
          root[d] = s
          pass(c, d)
          live << d
        end
      end
      # Cells that can only be reached through a narrow opening.
      find = ->(c) { c = root[c] while root[c] != c; c }
      @doors.keys.sort_by { |k| -length(widest(@doors[k])).round(6) }.each do |a, b|
        ra = find.(a)
        rb = find.(b)
        next if ra == rb

        root[ra] = rb
        pass(a, b)
      end
      @parts = @cells.each_index.map { |c| find.(c) }.uniq.size
      return unless loops.positive?

      shut = @doors.keys.reject { |a, b| @linked[a].include?(b) || length(widest(@doors[[a, b]])) < @narrow }
      @rng.shuffle(shut).first((shut.size * loops).round).each { |a, b| pass(a, b) }
    end

    # Number of steps to every cell, and the cell before it.
    def walk(from)
      steps = { from => 0 }
      before = {}
      queue = [from]
      queue.each do |c|
        @linked[c].each do |d|
          next if steps.key?(d)

          steps[d] = steps[c] + 1
          before[d] = c
          queue << d
        end
      end
      [steps, before]
    end

    # The line `h` to the left of a ring of points, square round the end of a wall. nil where it does not fit.
    def beside(pts, h)
      n = pts.size
      way = pts.each_index.map do |i|
        dx = pts[(i + 1) % n][0] - pts[i][0]
        dy = pts[(i + 1) % n][1] - pts[i][1]
        l = Math.hypot(dx, dy)
        [dx / l, dy / l]
      end
      corners = pts.each_index.map do |i|
        x, y = pts[i]
        (ux, uy), (vx, vy) = way[i - 1], way[i]
        cross = (ux * vy) - (uy * vx)
        dot = (ux * vx) + (uy * vy)
        if dot < -0.999999 # the end of a wall
          [[x + ((ux - uy) * h), y + ((uy + ux) * h)], [x + ((ux + uy) * h), y + ((uy - ux) * h)]]
        elsif cross.negative? && dot < -0.5 # a sharp point, cut off
          k = Math.tan(Math.acos(dot.clamp(-1.0, 1.0)) / 4) * h
          [[x - (uy * h) + (ux * k), y + (ux * h) + (uy * k)], [x - (vy * h) - (vx * k), y + (vx * h) - (vy * k)]]
        else
          k = h / (1 + dot)
          [[x - ((uy + vy) * k), y + ((ux + vx) * k)]]
        end
      end
      fits = pts.each_index.all? do |i|
        a = corners[i][-1]
        b = corners[(i + 1) % n][0]
        ((b[0] - a[0]) * way[i][0]) + ((b[1] - a[1]) * way[i][1]) > 1e-9
      end
      fits ? corners.flatten(1) : nil
    end
  end
end
