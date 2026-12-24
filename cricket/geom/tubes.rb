# frozen_string_literal: true

require_relative 'along'

module Cricket
  # Round tube, pipe, bar and wire as a workshop makes it: bent with a table for the bender, or cut at the ends to fit other tubes.
  module Tubes
    STEP = 7.5 # degrees between the strips of a bend
    MOST = 400

    def self.text(diameter, wall) = "Round #{Drawings.number(diameter)}#{" x #{Drawings.number(wall)}" if wall.positive?}"

    # For the files that Export saves. rows: how to bend it.
    Bent = Struct.new(:diameter, :wall, :length, :rows) do
      def bar = Tubes.text(diameter, wall)
      def table = [['Step', 'Feed mm', 'Turn degrees', 'Bend degrees', 'Radius mm']] + rows.each_with_index.map { |r, i| [i + 1, *r.map { |v| v && v.round(2) }] }
      def mark = rows.map { |r| r.map { |v| v&.round(2) } }

      def notes
        bends = rows.filter_map { |r| r[2] }.map { |b| "#{Drawings.number(b)}°" }.uniq
        [bar, "Straight length #{Drawings.number(length)}", ("#{Fabrication.count(rows.size - 1, 'bend')} of #{bends.first(5).join(', ')}, R#{Drawings.number(rows[0][3])} to the middle" if bends.any?), ('Order and turns: see the bending table' if bends.any?)].compact
      end
      def wraps = []
      # Seen in a mirror every turn goes the other way.
      def transform(xf) = xf.determinant.negative? ? Bent.new(diameter, wall, length, rows.map { |f, t, b, r| [f, t && -t, b, r] }) : self
    end

    # wraps: for each end nil, or how far the metal reaches at each step round the tube, seen from outside with the end up.
    Coped = Struct.new(:diameter, :wall, :length, :wraps) do
      def bar = Tubes.text(diameter, wall)
      def table = nil
      def mark = wraps.map { |w| w&.map { |v| v.round(1) } }
      def notes = [bar, "Length #{Drawings.number(length)}, to the longest points", ('Ends cut to fit: see the paper templates' if wraps.any?)].compact
      def transform(xf) = xf.determinant.negative? ? Coped.new(diameter, wall, length, wraps.map { |w| w && w.reverse }) : self
    end

    module_function

    def ring(radius, sides) = Array.new(sides) { |i| a = 2 * Math::PI * i / sides; [radius * Math.cos(a), radius * Math.sin(a)] }

    # => [mesh, notes]. radius: of the bends, to the middle of the tube.
    def bend(curve, diameter:, wall:, radius:, sides: 24)
      raise CricketError, 'The wall must be thinner than half the tube' if wall * 2 >= diameter
      raise CricketError, 'Take an open curve. A closed frame is bent from two or more parts' if curve.closed?
      raise CricketError, 'The bend radius must be more than half the tube' if radius <= diameter / 2

      pts = Along.corners(curve.points, false)
      raise CricketError, "This curve has #{pts.size - 2} bends. Give a curve with sharp corners: the node makes the bends itself" if pts.size > MOST

      ways = pts.each_cons(2).map { |a, b| (b - a).normalize }
      turns = ways.each_cons(2).map { |a, b| Math.acos(a.dot(b).clamp(-1, 1)) }
      sharp = turns.index { |a| a > 178 * Math::PI / 180 } and raise CricketError, "Bend #{sharp + 1} turns straight back"

      takes = turns.map { |a| radius * Math.tan(a / 2) }
      feeds = ways.each_index.map { |i| pts[i].distance(pts[i + 1]) - (i.zero? ? 0 : takes[i - 1]) - (takes[i] || 0) }
      short = feeds.index { |f| f < -0.01 }
      raise CricketError, "There is no room for the bends at side #{short + 1}: it is #{Drawings.number(-feeds[short])} mm too short for a radius of #{Drawings.number(radius)}" if short

      normals = ways.each_cons(2).map { |a, b| a.cross(b).normalize }
      rows = feeds.each_with_index.map do |f, i|
        next [f, nil, nil, nil] unless turns[i]

        turn = i.zero? ? 0.0 : Math.atan2(normals[i - 1].cross(normals[i]).dot(ways[i]), normals[i - 1].dot(normals[i])) * 180 / Math::PI
        [f.clamp(0, nil), turn, turns[i] * 180 / Math::PI, radius]
      end
      path = [pts[0]]
      square = [ways[0]]
      turns.each_with_index do |a, i|
        from = pts[i + 1] - (ways[i] * takes[i])
        mid = from + (normals[i].cross(ways[i]) * radius)
        n = Finer.count([(a * 180 / Math::PI / STEP).ceil, 1].max)
        (0..n).each do |k|
          t = a * 180 / Math::PI * k / n
          p = mid + (from - mid).rotate(normals[i], t)
          next if p.distance(path[-1]) < 0.01

          path << p
          square << ways[i].rotate(normals[i], t)
        end
      end
      if path[-1].distance(pts[-1]) < 0.01 then path[-1] = pts[-1]
      else
        path << pts[-1]
        square << ways[-1]
      end
      loops = [ring(diameter / 2, sides)]
      loops << ring((diameter / 2) - wall, sides) if wall.positive?
      notes = []
      notes << "A radius of #{Drawings.number(radius)} is tight for a tube of #{Drawings.number(diameter)}: thin tube kinks below about twice its size" if wall.positive? && radius < diameter * 1.5 && turns.any?
      near = feeds[1..-2].to_a.min
      notes << "Only #{Drawings.number([near, 0].max)} mm between two bends. Many benders need about twice the tube to hold it" if near && near < diameter * 2
      length = feeds.sum + turns.sum { |a| a * radius }
      # Not with SketchUp's Follow Me: that mitres every little corner, so a bend is no longer quite round. Here each section is a true circle.
      f = Along.start(path)
      loops = loops.each_with_index.map { |l, k| (k.zero? ? l : l.reverse).map { |x, y| f.origin + (f.x * x) + (f.y * y) } }
      mesh = Along.ringed(loops, path, false, 30, square: square)
      [mesh.with(making: Bent.new(diameter, wall, length, rows)), notes, path]
    end

    # ---- ends that fit -----------------------------------------------------------

    Tube = Struct.new(:a, :b, :r, :wall, :number) do
      def d = (b - a).normalize
      def tip(k) = k.zero? ? a : b
      def out(k) = k.zero? ? d * -1 : d # towards that end
    end

    # lines: [[a, b], ...]. => [[mesh, notes], ...]
    def joints(lines, diameters, walls, sides: 32, mitre: true)
      tubes = lines.each_with_index.map do |(a, b), i|
        r = diameters[i % diameters.size] / 2.0
        w = walls[i % walls.size].to_f
        raise CricketError, "Line #{i + 1} is too short for its tube" if a.distance(b) < r * 2
        raise CricketError, 'The wall must be thinner than half the tube' if w >= r

        Tube.new(a, b, r, w, i)
      end
      tubes.map { |t| one(t, tubes, sides, mitre) }
    end

    def one(tube, tubes, sides, mitre)
      notes = []
      x = tube.d.perpendicular.normalize
      y = tube.d.cross(x)
      long = tube.a.distance(tube.b)
      cuts = [0, 1].map { |k| cutters(tube, k, tubes, mitre, notes) }
      radii = tube.wall.positive? ? [tube.r, tube.r - tube.wall] : [tube.r]
      # How far each line along the tube goes on beyond its end point; at both ends.
      reach = lambda do |radius, k|
        ring(radius, sides).map { |u, v| q = tube.tip(k) + (x * u) + (y * v); [q, far(q, tube.out(k), cuts[k], long)] }
      end
      rings = radii.map { |r| [0, 1].map { |k| reach[r, k] } }
      if rings[0].transpose.any? { |s, e| s[1] + e[1] + long < 1 }
        raise CricketError, "Tube #{tube.number + 1} is too short: nothing is left between its two ends"
      end

      pts = rings.map { |ends| ends.each_with_index.map { |l, k| l.map { |q, t| q + (tube.out(k) * t) } } }
      mesh = skin(pts, tube, cuts, long)
      tips = rings[0].map { |l| l.map(&:last) }
      wraps = tips.each_with_index.map do |l, k|
        next if l.max - l.min < 0.05

        l = [l[0], *l[1..].reverse] if k.zero? # from outside, with this end up, the numbers run the other way
        l.map { |t| t - l.max }
      end
      [mesh.with(making: Coped.new(tube.r * 2, tube.wall, long + tips.sum(&:max), wraps)), notes.uniq]
    end

    # What ends a tube at end k: [:round, tube, only this side of the joint], [:flat, point, normal] or nothing.
    def cutters(tube, k, tubes, mitre, notes)
      e = tube.tip(k)
      through = []
      ends = []
      (tubes - [tube]).each do |o|
        s = (e - o.a).dot(o.d)
        next if s < -1 || s > o.a.distance(o.b) + 1 || (o.a + (o.d * s)).distance(e) > 1

        at = [0, 1].find { |j| o.tip(j).distance(e) <= [1.0, o.r * 0.05].max }
        next notes << "Tubes #{tube.number + 1} and #{o.number + 1} lie in line, so their ends stay flat" && nil if o.d.cross(tube.d).length < 0.02

        at ? ends << [o, at] : through << o
      end
      if through.empty? && ends.size == 1 && mitre && (ends[0][0].r - tube.r).abs < 0.01
        o, at = ends[0]
        return [[:flat, e, (tube.out(k) - o.out(at)).normalize]]
      end

      before = ->(o) { [-o.r, o.number] }
      lead = through.empty? && ends.all? { |o, _| (before[tube] <=> before[o]).negative? }
      return [[:flat, e + (tube.out(k) * ends.map { |o, _| o.r }.max), tube.out(k)]] if lead && ends.any?

      list = through.map { |o| [:round, o, nil] }
      list += ends.select { |o, _| (before[o] <=> before[tube]).negative? }.map { |o, at| [:round, o, [e, o.out(at)]] }
      wide = through.find { |o| o.r < tube.r - 0.01 }
      notes << "Tube #{tube.number + 1} is thicker than tube #{wide.number + 1} that it ends on, so it cannot fit all the way round" if wide
      list
    end

    # Where a line from q in direction w first meets a cutter.
    def far(q, w, cuts, long)
      hits = cuts.filter_map do |kind, o, side|
        next((o - q).dot(side) / w.dot(side)) if kind == :flat && w.dot(side).abs > 1e-6
        next if kind == :flat

        v = q - o.a
        v -= o.d * v.dot(o.d)
        u = w - (o.d * w.dot(o.d))
        a = u.dot(u)
        b = v.dot(u)
        root = (b * b) - (a * (v.dot(v) - (o.r * o.r)))
        t = (-b - Math.sqrt([root, 0].max)) / a # beside the other tube: where it passes closest
        next if side && (q + (w * t) - side[0]).dot(side[1]) > o.r

        t
      end
      hits.empty? ? 0.0 : hits.min.clamp(-long, long)
    end

    def skin(pts, tube, cuts, long)
      n = pts[0][0].size
      verts = pts.flatten
      at = ->(shell, k, i) { (((shell * 2) + k) * n) + (i % n) }
      faces = []
      n.times do |i|
        faces << [at[0, 0, i], at[0, 0, i + 1], at[0, 1, i + 1], at[0, 1, i]]
        if pts.size == 2
          faces << [at[1, 0, i + 1], at[1, 0, i], at[1, 1, i], at[1, 1, i + 1]]
          faces << [at[0, 1, i], at[0, 1, i + 1], at[1, 1, i + 1]] << [at[0, 1, i], at[1, 1, i + 1], at[1, 1, i]]
          faces << [at[0, 0, i + 1], at[0, 0, i], at[1, 0, i]] << [at[0, 0, i + 1], at[1, 0, i], at[1, 0, i + 1]]
        else
          faces << [at[0, 1, i], at[0, 1, i + 1], verts.size + 1] << [at[0, 0, i + 1], at[0, 0, i], verts.size]
        end
      end
      verts += [0, 1].map { |k| tube.tip(k) + (tube.out(k) * far(tube.tip(k), tube.out(k), cuts[k], long)) } if pts.size == 1
      Mesh.new(verts, faces, soften: 30)
    end

    # ---- paper to wrap round the tube ----------------------------------------------

    MARGIN = 30 # mm of paper below the deepest point of the cut

    # The outline of the paper, flat: x round the tube, y along it, the cut on top.
    def wrap(diameter, reach)
      low = reach.min
      round = Math::PI * diameter
      top = (reach + [reach[0]]).each_with_index.map { |t, i| V3.new(round * i / reach.size, t - low + MARGIN) }
      Curve.new([V3.new(round, 0), *top.reverse, V3.new(0, 0)], closed: true)
    end

    # Prints at true size. name: what stands on it.
    def wrap_svg(diameter, reach, name)
      c = wrap(diameter, reach).points
      w, h = c.map(&:x).max, c.map(&:y).max
      n = ->(v) { Drawings.number(v.round(3)) .tr(',', '.') }
      flat = ->(p) { "#{format('%.3f', p.x + 5)},#{format('%.3f', h - p.y + 5)}" }
      quarters = (0..4).map { |q| x = (w * q / 4) + 5; %(<line x1="#{format('%.3f', x)}" y1="#{format('%.3f', h - 8 + 5)}" x2="#{format('%.3f', x)}" y2="#{format('%.3f', h + 5)}"/>) }
      <<~SVG
        <svg xmlns="http://www.w3.org/2000/svg" width="#{format('%.3f', w + 10)}mm" height="#{format('%.3f', h + 24)}mm" viewBox="0 0 #{format('%.3f', w + 10)} #{format('%.3f', h + 24)}">
        <g fill="none" stroke="#000" stroke-width="0.25"><polygon points="#{c.map(&flat).join(' ')}"/>#{quarters.join}</g>
        <g font-family="sans-serif" font-size="4" fill="#000"><text x="7" y="#{format('%.3f', h - 6)}">#{name.encode(xml: :text)}</text>
        <text x="5" y="#{format('%.3f', h + 12)}" font-size="3">Print at 100%: #{n.(w)} mm wide, once round the tube.</text>
        <text x="5" y="#{format('%.3f', h + 17)}" font-size="3">Straight edge #{n.(h)} mm from the end. Cut along the top.</text></g>
        </svg>
      SVG
    end
  end
end
