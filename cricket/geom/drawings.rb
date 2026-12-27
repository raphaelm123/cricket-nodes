# frozen_string_literal: true

require_relative 'cutting'
require_relative 'fabrication'
require_relative 'parts_list'
require_relative 'snapping'
require_relative 'part_sides'

module Cricket
  # Plans sheets of drawings: which view goes where, at which scale, with which dimensions. It knows nothing of LayOut:
  # the plan is a list of pages, each a list of marks in mm from the upper left corner of the paper.
  module Drawings
    PAPERS = { 'A4' => [297, 210], 'A3' => [420, 297], 'A2' => [594, 420], 'A1' => [841, 594], 'A0' => [1189, 841] }.freeze
    SCALES = [10, 5, 2, 1, 1 / 2r, 2 / 5r, 1 / 5r, 1 / 10r, 1 / 20r, 1 / 25r, 1 / 50r, 1 / 100r, 1 / 200r, 1 / 250r, 1 / 500r, 1 / 1000r, 1 / 2000r, 1 / 5000r].freeze
    MARGIN = 10.0
    FOOT = 16.0 # the title strip
    TIER = 7.0  # from one row of dimensions to the next
    CLOSE = 5.0 # dimensions shorter than this on paper would write over each other
    MOST = 30   # sizes in one row
    MOST_PARTS = 200
    SIZES = 8   # kinds of openings with a label, on one side of a part
    LABEL = 4.5 # height of a row of labels

    # file: which model is seen (:model, :section or a part). at: the middle of its box on the paper.
    View = Struct.new(:file, :dir, :x, :y, :w, :h, :scale, :shaded, keyword_init: true)
    # From a to b. away: how far the line stands from the points, to the right of the way from a to b when positive.
    # text: replaces the measured size.
    Dim = Struct.new(:a, :b, :away, :scale, :text, keyword_init: true)
    Text = Struct.new(:text, :x, :y, :size, :bold, :align, keyword_init: true)
    Line = Struct.new(:points, :closed, :layer, keyword_init: true) # points: [x, y, bulge]
    Round = Struct.new(:x, :y, :r, :layer, keyword_init: true)
    Rows = Struct.new(:x, :y, :widths, :height, :cells, :size, keyword_init: true)

    # What can be dragged as one thing on a page. The key says which: a view, or a part by its number.
    Block = Struct.new(:key, :marks)

    class Page
      attr_reader :name, :blocks

      def initialize(name)
        @name = name
        @blocks = []
      end

      def add(key, *marks) = @blocks << Block.new(key && "#{name}/#{key}", marks.flatten.compact)
      def marks = @blocks.flat_map(&:marks)

      # moves: { key => [right, down] in mm on the paper }
      def shift(moves) = @blocks.each { |b| (d = b.key && moves[b.key]) && b.marks.map! { |m| Drawings.shifted(m, *d) } }
    end

    # One part, turned so that it lies on its largest side with its length from left to right.
    # size: length, width, thickness. holes: [x, y, r] from the middle. xs, ys: where the outline steps.
    PartSheet = Struct.new(:number, :name, :material, :count, :size, :geometry, :holes, :slots, :radii, :xs, :ys, :flat, :round, :sizes, :notches, :sides, :cuts, :milled, :to, keyword_init: true) # sizes: dimensions asked for, from the middle

    module_function

    def shifted(m, dx, dy)
      m = m.dup
      case m
      when Dim
        m.a = [m.a[0] + dx, m.a[1] + dy]
        m.b = [m.b[0] + dx, m.b[1] + dy]
      when Line then m.points = m.points.map { |x, y, q| [x + dx, y + dy, q] }
      else
        m.x += dx
        m.y += dy
      end
      m
    end

    # Which way a view looks: what lies to the right and what lies up on the paper.
    AXES = { front: [V3::X, V3::Z], top: [V3::X, V3::Y], left: [V3[0, -1, 0], V3::Z], back: [V3::X, V3[0, 0, -1]], bottom: [V3::X, V3[0, -1, 0]], iso: [V3[1, 1, 0].normalize, V3[-1, 1, 2].normalize] }.freeze

    def scale_text(s)
      r = s.rationalize(1e-9)
      r >= 1 ? "#{Coerce.text(r.to_f.round(3))}:1" : "1:#{Coerce.text((1 / r).to_f.round(3))}"
    end

    # The largest usual scale at which this fits.
    def fit(w, h, room_w, room_h, list = SCALES)
      list.find { |s| (w * s) <= room_w && (h * s) <= room_h } || [room_w / [w, 1e-9].max, room_h / [h, 1e-9].max].min
    end

    def number(v) = Coerce.text(v.to_f.round(1))

    # ---- parts ----------------------------------------------------------------

    def part(shape, xform, number:, name: nil, material: nil, count: 1, facing: nil, sizes: [], kind: nil)
      about = [:drawn, facing&.to_a, xform && [xform.x, xform.y, xform.z, xform.o].map(&:to_a), kind.object_id] if kind && shape.is_a?(Mesh)
      whole = shape.is_a?(Surface) ? shape.to_mesh : shape
      whole = whole.transform(xform) if xform
      raise CricketError, "Part #{number} is a curve. Give it a thickness first, for example with Beam on curve" if whole.is_a?(Curve)

      kind ||= PartsList::Kind.new(whole, Xform.identity, nil, 0.1)
      frame = kind.frame
      frame = turned(whole, frame, facing) if facing
      to = frame.to_xform.inverse
      lying = whole.transform(to)
      low, high = [:min, :max].map { |m| V3.new(*%i[x y z].map { |k| lying.verts.map(&k).public_send(m) }) }
      to = Xform.translate((low + high) * -0.5) * to
      lying = lying.transform(Xform.translate((low + high) * -0.5))
      s = PartSheet.new(number: number.to_s, name: name || "Part #{number}", material: material, count: count, size: (high - low).to_a, geometry: lying,
                        holes: [], notches: [], slots: 0, radii: [], xs: [], ys: [], flat: false,
                        sizes: sizes.map { |d| d.moved(to) }, to: to)
      # A round bar drawn with 24 sides is measured over its corners.
      s.round = facing.nil? && kind.round?
      s.round ? s.size = kind.size : outline(s, lying)
      s.cuts = plain_plate(lying, s.size[2], kind.volume) if s.flat
      sides = about && shape.kept[about] || Sides.all(lying)
      shape.kept[about] = sides if about
      s.sides = sides.transform_values { |q| q.dup.tap { |c| c.sizes, c.spots, c.angles = [], [], [] } } # sizes are hung on these
      s.sides.each_value { |q| q.w, q.h, q.deep = q.name == :front || q.name == :back ? s.size : [s.size[0], s.size[2], s.size[1]] unless %i[left right].include?(q.name) }
      s.holes = s.sides[:front].pockets.select { |q| q.r && q.lean.nil? }.map { |q| [q.x, q.y, q.r] }.sort_by { |x, y, r| [-r.round(2), x.round(2), y.round(2)] } if s.flat
      s.sizes.each { |d| hang(d, s.sides) }
      s
    end

    # The drawing of one kind of part (from PartsList.group). sizes: Dimensions in the model; the ones that lie on one of
    # these pieces are drawn with it.
    def part_of(kind, number, sizes = [], facing: nil)
      piece = kind.pieces[0]
      mine = []
      if sizes.any?
        kind.pieces.first(500).each do |q|
          low, high = Snapping.box([q.shape, q.xform])
          on = ->(p) { (p - low).to_a.min > -0.1 && (high - p).to_a.min > -0.1 }
          here = sizes.select { |d| d.ends.all?(&on) }
          here = here.select { |d| d.kind == :spot ? touches?(q, d.a) : d.ends.all? { |p| Snapping.features([q.shape, q.xform]).any? { |f| (f.at - p).length < 0.2 } || touches?(q, p) } }
          next if here.size <= mine.size

          piece = q
          mine = here
        end
      end
      first = kind.pieces[0]
      # A sheet with bends lies with its drawn side up, as its bend table says.
      facing ||= piece.xform ? piece.xform.vector(piece.shape.folds.up) : piece.shape.folds.up if piece.shape.is_a?(Mesh) && piece.shape.folds
      part(piece.shape, piece.xform, number: number, name: kind.label.name, material: kind.label.material || first.shape.then { |s| s.respond_to?(:color) ? s.color : nil }, count: kind.count, facing: facing, sizes: mine, kind: piece.equal?(first) ? kind.kind : nil)
    end

    # Whether a point lies on the surface of a piece.
    def touches?(piece, point)
      m = piece.shape.is_a?(Surface) ? piece.shape.to_mesh : piece.shape
      p = piece.xform ? piece.xform.inverse.point(point) : point
      m.faces.each_index.any? do |i|
        n = m.face_normal(i)
        next false if n.zero? || (p - m.verts[m.faces[i][0]]).dot(n).abs > 0.2

        u = n.perpendicular.normalize
        v = n.cross(u)
        m.loops(i).count { |l| Sides.inside?(l.map { |k| q = m.verts[k] - p; [q.dot(u), q.dot(v)] }, [1e-4, 1.3e-4]) }.odd?
      end
    end

    # The asked side to the reader, and seen from there the smallest box with its length from left to right.
    def turned(mesh, frame, facing)
      f = Frame.from_normal(frame.origin, facing.normalize)
      a = -Fabrication.best_turn(mesh.verts.map { |p| l = f.local(p); [l.x, l.y] }) * 180 / Math::PI
      x = f.x.rotate(f.z, a)
      y = f.y.rotate(f.z, a)
      wide, high = [x, y].map { |v| mesh.verts.map { |p| p.dot(v) }.minmax.then { |lo, hi| hi - lo } }
      wide + 1e-6 >= high ? Frame.new(frame.origin, x, y) : Frame.new(frame.origin, y, -x)
    end

    # Rows of a table given as CSV. The separator is the one used most in the first line.
    def table(csv)
      return if csv.to_s.strip.empty?

      head = csv.lines[0]
      sep = [';', "\t", ','].max_by { |c| head.count(c) }
      rows = [[+'']]
      quoted = false
      csv.strip.each_char do |c|
        if c == '"' then quoted = !quoted
        elsif c == sep && !quoted then rows[-1] << +''
        elsif c == "\n" && !quoted then rows << [+'']
        elsif c != "\r" then rows[-1][-1] << c
        end
      end
      width = rows.map(&:size).max
      rows.map { |q| q + ([''] * (width - q.size)) }
    end

    # A material as people read it. A bare colour says nothing.
    def material_text(m)
      m = m.to_s
      return if m.empty? || m.start_with?('#')

      m.start_with?('material:') ? m.delete_prefix('material:').split('|')[0] : m
    end

    # On which side of a part an asked size is drawn: where it has its true length, if it can be on the surface.
    # A size or angle does not ask for a back or bottom side that has nothing else to show; a point there does.
    def hang(d, sides)
      points = [d.a, d.b, d.corner].compact
      best = %i[front top back bottom].min_by.with_index do |k, i|
        out = Sides::ROLL[k].inverse.vector(V3::Z)
        ways = d.kind == :spot ? [] : [d.corner ? [d.a - d.corner, d.b - d.corner] : d.along || (d.b - d.a)].flatten.reject(&:zero?).map(&:normalize)
        off = ways.count { |v| v.dot(out).abs > 0.01 }
        extra = d.kind != :spot && %i[back bottom].include?(k) && !sides[k].blind? ? 1 : 0
        [off, extra, points.count { |q| (q.dot(out) - (sides[k].deep / 2)).abs > 0.5 }, i]
      end
      sides[best].public_send({ nil => :sizes, spot: :spots, angle: :angles }.fetch(d.kind)) << d
    end

    # What can be measured on the outline of the largest side: steps, round corners and notches.
    def outline(sheet, lying)
      shapes = Cutting.rims(lying).filter_map { |l| Cutting.trace(l, true) }
      return if shapes.empty?

      rim = shapes.max_by(&:area)
      sheet.flat = true
      return if rim.is_a?(Cutting::Circle)

      sheet.notches = notches(rim.edges.to_a, sheet.size[1] / 2)
      rim.edges.each do |a, b|
        sheet.radii << Cutting.arc(a, b)[1] unless a[2].zero?
        next unless a[2].zero?

        sheet.xs << a[0] if (a[0] - b[0]).abs < 0.05 && (a[1] - b[1]).abs > 0.5
        sheet.ys << a[1] if (a[1] - b[1]).abs < 0.05 && (a[0] - b[0]).abs > 0.5
      end
      sheet.radii = sheet.radii.map { |r| r.round(1) }.uniq.sort.first(4)
    rescue CricketError
      nil # no flat side: only the overall sizes
    end

    # The outline and the openings of a plate that is the same all the way through, as lines, arcs and real circles. nil for
    # other parts.
    def plain_plate(lying, thick, volume)
      return unless volume&.positive?

      loops = Cutting.rims(lying)
      rim, *holes = loops.map { |l| Poly.area_2d(l).abs }.sort.reverse
      loops.filter_map { |l| Cutting.trace(l, true) } if rim && ((rim - holes.sum) * thick - volume).abs < volume * 0.001
    end

    # Rectangular bites out of the long sides, such as half laps: [where it starts, where it ends, depth, 1 for the upper side
    # or -1]. The sides may
    # slant a little, as they do when beams cross at an angle. Measured on the outside of the part.
    def notches(edges, half)
      steep = ->(a, b) { (a[0] - b[0]).abs < (a[1] - b[1]).abs * 0.6 }
      edges.each_index.filter_map do |i|
        one, floor, two = [i - 1, i, (i + 1) % edges.size].map { |k| edges[k] }
        next unless [one, floor, two].all? { |a, _| a[2].zero? } && steep.(*one) && steep.(*two) && (floor[0][1] - floor[1][1]).abs < (floor[0][0] - floor[1][0]).abs * 0.3

        side = one[0][1].positive? ? 1 : -1
        outer = [one[0], two[1]]
        next unless outer.all? { |p| (p[1] * side - half).abs < 0.5 } && [one[1], two[0]].all? { |p| p[1] * side < half - 0.5 }

        deep = half - ((one[1][1] + two[0][1]) / 2 * side)
        [*outer.map(&:first).minmax, deep, side] if deep < half * 1.9
      end.sort
    end

    # Where a row of dimensions stops: both ends, and between them everything that leaves room for its number.
    # first: what has to be there before the others get a place.
    def stations(list, half, scale, first = [])
      gap = CLOSE / scale
      kept = []
      [first, list].each do |l|
        l.map { |v| v.round(2) }.uniq.sort.each { |v| kept << v if v >= -half + gap && v <= half - gap && kept.none? { |k| (k - v).abs < gap } }
      end
      kept.sort!
      kept.size > MOST ? [-half, half] : [-half, *kept, half]
    end

    # The largest side with the left end beside it (first angle, as in Europe) and the part in 3D. Under it the view from
    # above, and the back and the lower side when something has to be made there. The room is a box on the paper.
    def part_marks(p, x, y, w, h, shaded: true)
      t = p.size[2]
      shown = shown_sides(p)
      s, all, left, column, said, iso = arranged(p, shown, w, h)
      while s.nil? && shown.size > 2 # no room for every side on this paper
        shown = shown[0..-2]
        s, all, left, column, said, iso = arranged(p, shown, w, h)
      end
      s, all, left, column, said, iso = arranged(p, shown, w, h, force: true) unless s
      out = [Text.new(text: "#{p.number}  #{p.name}", x: x, y: y, size: 10, bold: true, align: :left)]
      facts = ["#{p.count} pcs", material_text(p.material), "#{p.size.map { |v| number(v) }.join(' x ')} mm", scale_text(s)].compact.reject { |v| v.to_s.empty? }
      out << Text.new(text: facts.join('   '), x: x, y: y + 5, size: 7, align: :left)
      cx = x + left + (p.size[0] * s / 2)
      top = y
      all.each_with_index do |q, k|
        cy = top + q.above + (q.side.h * s / 2)
        out << Text.new(text: Sides::NAMES[q.side.name], x: x + left, y: top + 0.5, size: 7, bold: true, align: :left) if k.positive?
        out.concat(q.marks(cx, cy))
        if k.zero?
          out << View.new(file: p, dir: :left, x: x + column + (t * s / 2), y: cy, w: (t * s) + 3, h: (q.side.h * s) + 3, scale: s, shaded: false)
          low = cy + (q.side.h * s / 2) + 6
          size = Math.sqrt(p.size.sum { |v| v * v })
          out << View.new(file: p, dir: :iso, x: x + column + (iso / 2), y: low + (iso / 2), w: iso, h: iso, scale: iso / size, shaded: shaded)
          out.concat(said.each_with_index.map { |line, i| Text.new(text: line, x: x + column, y: low + iso + 1 + (i * 4), size: 7, align: :left) })
        end
        top += q.height
      end
      out
    end

    # The largest usual scale at which these sides fit in a room, with what is on them. nil when there is none.
    def arranged(p, shown, w, h, force: false)
      iso = [[w, h].min * 0.3, 60.0].min
      best = nil
      room = lambda do |k|
        all = shown.map { |q| Plan.new(p, q, k, w - 35) }
        left = all.map(&:left).max
        column = left + (p.size[0] * k) + 9.0 + (all[0].own[:right].size * TIER)
        said = wrap(notes(p, shown, all), ((w - column) / 1.25).floor)
        best = [k, all, left, column, said, iso]
        column + [p.size[2] * k, iso].max + 3 <= w && all.sum(&:height) <= h && all[0].above + (p.size[1] * k) + 6 + iso + (4 * said.size) + 1 <= h
      end
      return best if SCALES.any?(&room) || (1..12).any? { |k| room.(SCALES[-1] / (2**k)) }

      force ? best : nil
    end

    # The front, one view of the thickness, and every other side with something on it that is not seen from there.
    def shown_sides(p)
      extra = %i[top back bottom].map { |k| p.sides[k] }.select { |q| q.blind? || q.asked? }
      extra << (p.sides[:top].pockets.any? || p.sides[:bottom].pockets.none? ? p.sides[:top] : p.sides[:bottom]) if (extra.map(&:name) & %i[top bottom]).empty? && !p.round
      [p.sides[:front], *extra.sort_by { |q| %i[top back bottom].index(q.name) }]
    end

    def wrap(lines, wide)
      lines.flat_map { |l| l.split(' ').each_with_object([+'']) { |q, out| out[-1].empty? || out[-1].size + q.size < [wide, 16].max ? out[-1] << (out[-1].empty? ? '' : ' ') << q : out << +q } }
    end

    # What people read about an opening.
    def pocket_text(q)
      size = ->(r) { "Ø#{number(2 * r)}" }
      deep = q.depth ? ", #{number(q.depth)} deep" : ''
      words = if q.step && q.sunk then "#{size.(q.step[0])}#{", #{number(q.step[1])} deep" if q.step[1]}, countersunk to #{size.(q.r)}"
              elsif q.step then "#{size.(q.step[0])}#{", #{number(q.step[1])} deep" if q.step[1]}, and #{size.(q.r)}#{deep}"
              elsif q.r && q.depth && q.depth > q.r * 20 then "#{size.(q.r)} inside" # nobody drills that: it is a tube
              elsif q.r then "#{size.(q.r)}#{deep}"
              else "#{q.size.map { |v| number(v) }.join(' x ')}#{q.depth ? deep : ' through'}"
              end
      q.lean ? "#{words}, at #{number(q.lean)}°" : words
    end

    # A corner with its size. one, two: which way the edges go on the paper, as unit vectors.
    def angle_marks(at, one, two, r, text)
      a, b = [one, two].map { |u| [at[0] + (u[0] * r), at[1] + (u[1] * r)] }
      turn = Math.acos(((one[0] * two[0]) + (one[1] * two[1])).clamp(-1, 1))
      side = (one[0] * two[1]) - (one[1] * two[0])
      mid = [one[0] + two[0], one[1] + two[1]]
      long = Math.hypot(*mid)
      mid = long < 1e-6 ? [-one[1], one[0]] : mid.map { |v| v / long }
      far = [r + 2.2, 2.0 / [Math.sin(turn / 2), 0.2].max].max + (mid[0].abs * text.size * 0.55)
      [Line.new(points: [[*a, Math.tan(turn / 4) * (side.negative? ? -1 : 1)], [*b, 0]], closed: false, layer: :angle),
       Text.new(text: text, x: at[0] + (mid[0] * far), y: at[1] + (mid[1] * far) - 1.2, size: 6.5, align: :centre)]
    end

    # One side of a part at one scale: how much room it needs, and its marks.
    class Plan
      attr_reader :side, :own, :above, :below, :left, :missed

      # wide: room for the labels, from the left end of the part.
      def initialize(part, side, scale, wide = 300)
        @p = part
        @wide = wide
        @side = side
        @s = scale
        @front = side.name == :front
        @own, @loose = Drawings.arrange(side.sizes, Sides::AXES[side.name], V3::O, side.w, side.h, 1)
        rows
        labels
        corners
        @above = (@front ? 11.0 : 5.0) + (@front && (@high || @own[:above].any?) && @lines.empty? ? 2.5 : 0) + (TIER * (@own[:above].size + (@high ? 1 : 0))) + (LABEL * @lines.size) + (@lines.any? ? 1 : 0) + (@front ? 0 : 1)
        @below = (TIER * (@own[:below].size + (@low ? 1 : 0) + (@front ? 1 : 0))) + 4
        @left = (2.6 + @own[:left].size) * TIER
      end

      def height = @above + (@side.h * @s) + @below

      # Each step of a row of sizes. Four or more equal ones become one: 19 x 20 = 380.
      def chain(stops)
        return unless stops

        stops.each_cons(2).slice_when { |(a, b), (c, d)| (b - a - d + c).abs > 0.05 }.each do |run|
          next run.each { |u, v| yield u, v, nil } if run.size < 4

          long = run[-1][1] - run[0][0]
          yield run[0][0], run[-1][1], "#{run.size} x #{Drawings.number(long / run.size)} = #{Drawings.number(long)}"
        end
      end

      # Real circles, and much quicker than a view that LayOut has to work out.
      def plate(at)
        return unless @front && @p.cuts

        folds = @p.geometry.folds&.seen.to_a.flat_map do |a, b, _, text|
          a, b = [a, b].map { |q| at.(q.x, q.y) }
          up = (a[0] - b[0]).abs < (a[1] - b[1]).abs
          [Line.new(points: [[*a, 0], [*b, 0]], closed: false, layer: :angle),
           Text.new(text: text, x: ((a[0] + b[0]) / 2) + (up ? 1 : 0), y: ((a[1] + b[1]) / 2) - (up ? 0 : 3.5), size: 7, align: up ? :left : :centre)]
        end
        folds + @p.cuts.map do |c|
          next Round.new(x: at.(c.x, 0)[0], y: at.(0, c.y)[1], r: c.r * @s, layer: :shape) if c.is_a?(Cutting::Circle)

          Line.new(points: c.points.map { |x, y, bulge| [*at.(x, y), -bulge] }, closed: true, layer: :shape) # up is down on paper
        end
      end

      def marks(cx, cy)
        at = ->(x, y) { [cx + (x * @s), cy - (y * @s)] }
        w = @side.w / 2.0
        h = @side.h / 2.0
        size = ->(a, b, away, text = nil) { Dim.new(a: a, b: b, away: away, scale: @s, text: text) }
        out = plate(at) || [View.new(file: @p, dir: @side.name, x: cx, y: cy, w: (@side.w * @s) + 3, h: (@side.h * @s) + 3, scale: @s, shaded: false)]
        chain(@low) { |u, v, text| out << size.(at.(u, -h), at.(v, -h), TIER, text) }
        chain(@steps) { |u, v, text| out << size.(at.(-w, u), at.(-w, v), -TIER, text) }
        out << size.(at.(-w, -h), at.(w, -h), TIER * (@own[:below].size + (@low ? 2 : 1))) if @front
        out << size.(at.(-w, -h), at.(-w, h), -TIER * (@own[:left].size + (@steps ? 2 : 1)))
        chain(@high) { |u, v, text| out << size.(at.(u, h), at.(v, h), -TIER, text) }
        out.concat(Drawings.row_marks(@own, cx, cy, @side.w, @side.h, @s, skip: { below: @low ? 1 : 0, left: @steps ? 1 : 0, above: @high ? 1 : 0 }))
        out.concat(Drawings.loose_marks(@loose, cx, cy, @s))
        @corners.each { |c| out.concat(Drawings.angle_marks(at.(*c.at), [c.one[0], -c.one[1]], [c.two[0], -c.two[1]], [c.reach * @s * 0.8, 6.0].min, "#{Drawings.number(c.angle)}°")) }
        out.concat(asked(at))
        out.concat(label_marks(at, cx - (w * @s), cy - (h * @s)))
        out
      end

      private

      # Positions along the part under it, those that belong to its upper edge above it, and across the part on the left.
      def rows
        bites = @front ? @p.notches.to_a : []
        up, down = bites.partition { |n| n[3].positive? }
        busy = @side.low.any? || down.any?
        above, under = @side.pockets.partition { |q| busy && q.y.positive? }
        long = ->(l) { l.flat_map { |q| q.r ? [q.x] : [q.x - (q.w / 2), q.x + (q.w / 2)] } }
        spots = @side.spots.map { |d| seen(d.a) }
        steps = (@front ? @p.xs : []).reject { |v| up.any? { |n| [n[0], n[1]].any? { |q| (q - v).abs < 0.1 } } && down.none? }
        @low = row(steps + @side.low + long.(under), @side.w, down.map(&:first) + spots.map(&:first))
        rest = @side.high.reject { |v| @side.low.any? { |q| (q - v).abs < 0.5 } }
        @high = row(rest + long.(above), @side.w, up.map(&:first))
        @steps = row((@front ? @p.ys : []) + @side.pockets.flat_map { |q| q.r ? [q.y] : [q.y - (q.h / 2), q.y + (q.h / 2)] }, @side.h, spots.map(&:last))
      end

      def row(list, size, first) = Drawings.stations(list, size / 2.0, @s, first).then { |l| l if l.size > 2 }

      def seen(p) = Sides::AXES[@side.name].map { |a| p.dot(a) }

      # Equal openings share a label. It says how far they are from the edge when no dimension does.
      def labels
        groups = @side.pockets.group_by do |q|
          "#{Drawings.pocket_text(q)}#{across(q)}"
        end
        list = groups.map { |text, l| ["#{"#{l.size} x " if l.size > 1}#{text}", l.min_by { |q| [-q.y.round(1), q.x] }] }.sort_by { |_, q| q.x }
        @missed = [list.size - SIZES, 0].max
        # From right to left, each in the lowest row where its text stays left of every line that comes down beside it.
        # So no line runs through a text.
        @lines = []
        list.first(SIZES).reverse_each do |text, q|
          long = text.size * 1.4
          wish = ((q.x + (@side.w / 2)) * @s) - 1
          x = [[wish, @wide - long].min, 0].max
          k = (0..@lines.size).find { |i| (@lines[i..] || []).flatten(1).all? { |_, from, _, to| x + long + 2 <= [from, to].min } }
          (@lines[k] ||= []) << [text, x, q, wish]
        end
      end

      def across(q)
        known = ->(v) { @steps&.any? { |u| (u - v).abs < 0.05 } }
        return if q.r ? known.(q.y) : known.(q.y - (q.h / 2)) && known.(q.y + (q.h / 2))
        return ', centred' if q.y.abs < 0.3

        ", #{Drawings.number((@side.h / 2) - q.y.abs - (q.r ? 0 : q.h / 2))} from the edge"
      end

      def label_marks(at, left, top)
        base = top - (TIER * (@own[:above].size + (@high ? 1 : 0))) - (@high || @own[:above].any? ? 2 : 1)
        @lines.each_with_index.flat_map do |row, k|
          y = base - (LABEL * (k + 1))
          row.flat_map do |text, x, q, _|
            to = at.(q.x, q.y + (q.r || (q.h / 2)))
            [Text.new(text: text, x: left + x, y: y, size: 7, align: :left), Line.new(points: [[left + x + 1, y + 3.4, 0], [*to, 0]], closed: false, layer: :leader)]
          end
        end
      end

      # Corners that slant alike get one mark, where there is most room for it.
      def corners
        all = @side.corners.group_by(&:kind).values.map { |l| l.max_by { |c| [c.reach * @s * 0.8 >= 2.5 ? 1 : 0, c.angle < 90 ? 1 : 0, c.reach.round(1)] } }
        @corners, small = all.partition { |c| c.reach * @s * 0.8 >= 2.0 }
        @corners, more = [@corners.first(8), @corners.drop(8)]
        @slants = (small + more).map { |c| c.angle > 90 ? 180 - c.angle : c.angle }.map { |v| "#{Drawings.number(v)}°" }.uniq
      end

      public

      attr_reader :slants

      private

      def asked(at)
        out = @side.spots.flat_map do |d|
          x, y = at.(*seen(d.a))
          [Line.new(points: [[x - 1.5, y, 0], [x + 1.5, y, 0]], closed: false, layer: :angle), Line.new(points: [[x, y - 1.5, 0], [x, y + 1.5, 0]], closed: false, layer: :angle),
           (Text.new(text: d.text, x: x + 1.5, y: y - 3.5, size: 7, align: :left) unless d.text.to_s.empty?)].compact
        end
        out + @side.angles.flat_map { |d| Drawings.asked_angle(d, seen(d.corner), seen(d.a), seen(d.b), @s, at) }
      end
    end

    # An asked angle in a view of the whole model.
    def turn_marks(d, dir, centre, cx, cy, s)
      axes = AXES.fetch(dir)
      corner, a, b = [d.corner, d.a, d.b].map { |q| axes.map { |v| (q - centre).dot(v) } }
      asked_angle(d, corner, a, b, s, ->(x, y) { [cx + (x * s), cy - (y * s)] })
    end

    # An angle somebody asked for. The points are seen on the paper through `at`.
    def asked_angle(d, corner, a, b, s, at)
      legs = [a, b].map { |q| [q[0] - corner[0], corner[1] - q[1]] }
      long = legs.map { |q| Math.hypot(*q) }
      return [] if long.min * s < 0.5

      r = d.away.to_f.zero? ? [long.min * s * 0.8, 10.0].min : d.away.to_f.abs
      angle_marks(at.(*corner), *legs.zip(long).map { |q, l| q.map { |v| v / l } }, r, d.label)
    end

    # The dimensions somebody asked for, in one view. Returns the sizes that stand outside the view, in rows on each side
    # ({ below: [[u, v, text], ...rows], ... }, in model mm from the middle), and the ones that stay beside their points.
    # w, h: size of what is seen.
    def arrange(list, dir, centre, w, h, scale)
      right, up = dir.is_a?(Array) ? dir : AXES.fetch(dir)
      sides = { below: [], above: [], left: [], right: [] }
      loose = []
      list.each do |d|
        a, b = [d.a, d.b].map { |q| (q - centre).then { |o| [o.dot(right), o.dot(up)] } }
        flat, high = d.along ? [d.along.dot(right).abs, d.along.dot(up).abs] : [(b[0] - a[0]).abs, (b[1] - a[1]).abs].then { |x, y| x + y < 1e-9 ? [0, 0] : [x / Math.hypot(x, y), y / Math.hypot(x, y)] }
        if !d.away.to_f.zero? || (flat < 0.9999 && high < 0.9999)
          loose << [a, b, d]
        elsif flat > high
          sides[a[1] + b[1] <= 0 ? :below : :above] << [*[a[0], b[0]].minmax, d.text.to_s.empty? ? nil : d.label, [a[1], b[1]]]
        else
          sides[a[0] + b[0] <= 0 ? :left : :right] << [*[a[1], b[1]].minmax, d.text.to_s.empty? ? nil : d.label, [a[0], b[0]]]
        end
      end
      [sides.transform_values { |l| rows_of(l, scale) }, loose]
    end

    # Short ones nearest to the view. Two in one row may touch but not overlap.
    def rows_of(list, _scale)
      list.uniq { |u, v, t, _| [u.round(2), v.round(2), t] }.sort_by { |u, v, _, _| [(v - u).round(3), u] }.each_with_object([]) do |d, rows|
        row = rows.find { |r| r.none? { |u, v, _, _| d[0] < v - 1e-6 && d[1] > u + 1e-6 } } || rows.push([])[-1]
        row << d
      end
    end

    # Marks for rows of sizes around a view with its middle at cx, cy. skip: rows that are taken already on that side.
    def row_marks(sides, cx, cy, w, h, s, skip: {})
      sides.flat_map do |side, rows|
        rows.each_with_index.flat_map do |row, k|
          far = TIER * (k + 1 + skip.fetch(side, 0))
          row.map do |u, v, text, _|
            case side
            when :below then Dim.new(a: [cx + (u * s), cy + (h * s / 2)], b: [cx + (v * s), cy + (h * s / 2)], away: far, scale: s, text: text)
            when :above then Dim.new(a: [cx + (u * s), cy - (h * s / 2)], b: [cx + (v * s), cy - (h * s / 2)], away: -far, scale: s, text: text)
            when :left then Dim.new(a: [cx - (w * s / 2), cy - (u * s)], b: [cx - (w * s / 2), cy - (v * s)], away: -far, scale: s, text: text)
            else Dim.new(a: [cx + (w * s / 2), cy - (u * s)], b: [cx + (w * s / 2), cy - (v * s)], away: far, scale: s, text: text)
            end
          end
        end
      end
    end

    # A size beside its points, or a slanting one.
    def loose_marks(list, cx, cy, s)
      list.filter_map do |a, b, d|
        a, b = [a, b].map { |x, y| [cx + (x * s), cy - (y * s)] }
        if d.along # measured in one direction: from the first point to below or beside the second
          b = (b[0] - a[0]).abs >= (b[1] - a[1]).abs ? [b[0], a[1]] : [a[0], b[1]]
        end
        paper = Math.hypot(b[0] - a[0], b[1] - a[1])
        next if paper < 0.5

        seen = paper / s
        text = d.text.to_s.empty? && (seen - d.length).abs < 0.05 ? nil : d.label
        Dim.new(a: a, b: b, away: d.away.to_f.zero? ? TIER : d.away.to_f, scale: s, text: text)
      end
    end

    # What the drawing does not show.
    def notes(p, shown = [], plans = [])
      tube = p.geometry.is_a?(Mesh) && p.geometry.making
      return tube.notes if tube.respond_to?(:bar)

      rest = []
      more = plans.sum(&:missed)
      rest << "and #{more} more kinds of openings" if more.positive?
      curved = p.sides && p.sides[:front].curved
      rest << "Corners #{p.radii.map { |r| "R#{number(r)}" }.join(', ')}" if p.radii.any? && !curved
      if (p.notches || []).any?
        wide, deep = [p.notches.map { |a, b, _| b - a }, p.notches.map { |n| n[2] }].map { |l| l.minmax.map { |v| number(v) }.uniq.join(' to ') }
        rest << "#{p.notches.size == 1 ? '1 notch' : "#{p.notches.size} notches"}: #{wide} wide, #{deep} deep"
      end
      slants = plans.flat_map(&:slants).uniq
      rest << "Slants #{slants.first(6).join(', ')}" if slants.any?
      steps = shown.empty? ? [] : p.sides[:front].levels
      rest << "Across the thickness: #{[-p.size[2] / 2, *steps, p.size[2] / 2].each_cons(2).map { |a, b| number(b - a) }.join(' + ')}" if steps.any? && steps.size < 5
      %i[left right].each do |k|
        list = p.sides ? p.sides[k].pockets.group_by { |q| pocket_text(q) } : {}
        rest << "#{Sides::NAMES[k]}: #{list.map { |text, l| "#{"#{l.size} x " if l.size > 1}#{text}" }.first(4).join('; ')}" if list.any?
      end
      rest << 'Curved outline: take it from the cutting file' if curved
      rest << "Round, Ø#{number(p.size[1])}" if p.round
      rest << 'Overall sizes only: no flat side to measure on' unless p.flat || p.round
      rest
    end

    # ---- the set ----------------------------------------------------------------

    VIEWS = { 'front' => ['Front', :model, :front], 'plan' => ['Plan', :model, :top], 'side' => ['Left side', :model, :left], 'section' => ['Section', :section, :front] }.freeze

    # box: size of the model. centre: its middle. sizes: Dimensions. moves: what was dragged on the page.
    # states: [name, size, rows of settings]. controls: rows of [name, value].
    Set = Struct.new(:paper, :title, :project, :author, :code, :box, :centre, :views, :section, :scale, :parts, :per_page, :table, :cutting, :states, :controls, :sizes, :moves,
                     keyword_init: true) do
      def pages
        list = []
        @w, @h = Drawings::PAPERS.fetch(paper)
        list << overview if views.include?('3D') || controls.to_a.any?
        list << elevations if (views & Drawings::VIEWS.keys).any?
        list.concat(part_pages)
        list.concat(tables) if table
        list.concat(cut_pages) if cutting
        list.concat(states.to_a.map { |s| state_page(s) })
        raise CricketError, 'There is nothing to draw. Switch on a view, or connect parts' if list.empty?

        list.each_with_index do |p, i|
          p.shift(moves || {})
          frame(p, i + 1, list.size)
        end
        list
      end

      def room = [Drawings::MARGIN, Drawings::MARGIN, @w - (2 * Drawings::MARGIN), @h - (2 * Drawings::MARGIN) - Drawings::FOOT - 4]

      def view3d(file, size, x, y, w, h)
        d = Math.sqrt(size.sum { |v| v * v })
        Drawings::View.new(file: file, dir: :iso, x: x + (w / 2), y: y + (h / 2), w: w, h: h, scale: [w / d, h / d].min * 1.05, shaded: true)
      end

      def overview
        x, y, w, h = room
        rows = controls.to_a.first(((h - 10) / 6).floor)
        side = rows.any? ? 90.0 : 0.0
        p = Drawings::Page.new('Overview')
        p.add('3D view', view3d(:model, box, x, y, w - side - (side.zero? ? 0 : 6), h)) if views.include?('3D')
        p.add('Settings', Drawings::Rows.new(x: x + w - side, y: y, widths: [56.0, 34.0], height: 6.0, cells: [%w[Setting Value]] + rows, size: 8)) if rows.any?
        p
      end

      # In which view a size is drawn: the asked one, or the first in which it is seen at its true length.
      def home(size, shown)
        return size.view if shown.include?(size.view)

        if size.kind == :angle
          n = (size.a - size.corner).cross(size.b - size.corner)
          return shown.find { |v| Drawings::AXES[Drawings::VIEWS[v][2]].all? { |a| n.dot(a).abs < n.length * 0.005 } }
        end

        way = size.along || (size.b - size.a).normalize
        shown.find { |v| Drawings::AXES[Drawings::VIEWS[v][2]].sum { |a| way.dot(a)**2 } > 0.9999 }
      end

      # Sizes that no view of this set can show.
      def lost
        shown = views & Drawings::VIEWS.keys
        sizes.to_a.reject { |d| d.kind == :spot || (shown.any? && home(d, shown)) }
      end

      # Front and section above the plan, the side view beside the front, each with room for its sizes.
      def elevations
        x, y, w, h = room
        l, d, t = box
        shown = views & Drawings::VIEWS.keys
        at = sizes.to_a.reject { |s| s.kind == :spot }.group_by { |s| home(s, shown) }
        turns = at.transform_values { |l| l.select { |s| s.kind == :angle } }
        at = at.transform_values { |l| l.reject { |s| s.kind == :angle } }
        cell = Struct.new(:id, :col, :row, :w, :h, :own, :loose, :base, keyword_init: true) do
          def margin(side) = (Drawings::TIER * (own[side].size + base.fetch(side, 0))) + { left: 6, right: 4, above: 4, below: 12 }[side]
        end
        places = { 'front' => [0, 0, l, t, { below: 1, left: 1 }], 'plan' => [0, 1, l, d, { below: 1, left: 1 }], 'side' => [1, 0, d, t, { below: 1 }], 'section' => [2, 0, l, t, { below: 1 }] }
        cells = Drawings::VIEWS.keys.select { |v| shown.include?(v) }.map do |v|
          col, row, a, b, base = places[v]
          own, loose = Drawings.arrange(at[v] || [], Drawings::VIEWS[v][2], centre || V3::O, a, b, 1)
          cell.new(id: v, col: col, row: row, w: a, h: b, own: own, loose: loose, base: base)
        end
        cols = cells.group_by(&:col).sort.to_h
        rows = cells.group_by(&:row).sort.to_h
        most = ->(list, side) { list.map { |c| c.margin(side) }.max }
        fixed_w = cols.values.sum { |c| most.(c, :left) + most.(c, :right) }
        fixed_h = rows.values.sum { |c| most.(c, :above) + most.(c, :below) }
        wide = cols.values.sum { |c| c.map(&:w).max }
        tall = rows.values.sum { |c| c.map(&:h).max }
        s = scale || Drawings.fit(wide, tall, [w - fixed_w, 20].max, [h - fixed_h, 20].max)
        if (wide * s) + fixed_w > w + 1 || (tall * s) + fixed_h > h + 1
          raise CricketError, "At #{Drawings.scale_text(s)} the views do not fit on #{paper}. Choose a larger paper or a smaller scale"
        end

        mid_x = {}
        left = x
        cols.each do |k, c|
          left += most.(c, :left) + (c.map(&:w).max * s / 2)
          mid_x[k] = left
          left += (c.map(&:w).max * s / 2) + most.(c, :right)
        end
        mid_y = {}
        top = y
        rows.each do |k, c|
          top += most.(c, :above) + (c.map(&:h).max * s / 2)
          mid_y[k] = top
          top += (c.map(&:h).max * s / 2) + most.(c, :below)
        end
        page = Drawings::Page.new('Views')
        cells.each do |c|
          name, file, dir = Drawings::VIEWS[c.id]
          cx = mid_x[c.col]
          cy = mid_y[c.row]
          low = cy + (c.h * s / 2)
          near = cx - (c.w * s / 2)
          # The overall size stands outside the asked ones, which are never longer.
          whole = []
          whole << Drawings::Dim.new(a: [near, low], b: [near + (c.w * s), low], away: Drawings::TIER * (c.own[:below].size + 1), scale: s) if c.base[:below]
          whole << Drawings::Dim.new(a: [near, low], b: [near, low - (c.h * s)], away: -Drawings::TIER * (c.own[:left].size + 1), scale: s) if c.base[:left]
          page.add(name, Drawings::View.new(file: file, dir: dir, x: cx, y: cy, w: (c.w * s) + 4, h: (c.h * s) + 4, scale: s, shaded: false), whole,
                   Drawings.row_marks(c.own, cx, cy, c.w, c.h, s), Drawings.loose_marks(c.loose, cx, cy, s),
                   (turns[c.id] || []).map { |q| Drawings.turn_marks(q, dir, centre || V3::O, cx, cy, s) },
                   Drawings::Text.new(text: "#{name}   #{Drawings.scale_text(s)}", x: cx, y: low + (Drawings::TIER * (c.own[:below].size + 1)) + 3, size: 8, bold: true, align: :centre))
        end
        page
      end

      GRIDS = { 1 => [1, 1], 2 => [1, 2], 3 => [1, 3], 4 => [2, 2], 6 => [2, 3] }.freeze

      # Every part gets a cell. One with work on many sides gets as many whole rows as it needs to be readable.
      def part_pages
        @w, @h = Drawings::PAPERS.fetch(paper)
        x, y, w, h = room
        cols, rows = GRIDS.fetch(per_page)
        gap = 8.0
        cw = (w - (gap * (cols - 1))) / cols
        ch = (h - (gap * (rows - 1))) / rows
        tall = ->(n) { (n * ch) + ((n - 1) * gap) }
        list = []
        free = cols * rows # the first free cell; past the end: a new page
        parts.to_a.each do |p|
          n = wants(p, cw, w, rows, &tall)
          free = (free / cols.to_f).ceil * cols if n && !free.zero?
          if free + ((n || 0) * cols) > cols * rows || free >= cols * rows
            list << Drawings::Page.new("Parts #{list.size + 1}")
            free = 0
          end
          list[-1].add("Part #{p.number}", Drawings.part_marks(p, x + (n ? 0 : (free % cols) * (cw + gap)), y + ((free / cols) * (ch + gap)), n ? w : cw, tall.(n || 1)))
          free += n ? n * cols : 1
        end
        list
      end

      # How many whole rows a part needs, or nil when one cell will do: when it is drawn at least this long (in mm, more
      # when there is much to read), or not much smaller than on a page of its own.
      def wants(part, wide, whole, rows)
        return if rows == 1 && wide == whole

        shown = Drawings.shown_sides(part)
        long = shown.any? { |q| q.pockets.any? } ? 110 : 50
        best = Drawings.arranged(part, shown, whole, yield(rows)) or return rows
        fine = ->(s) { s && (s[0] * part.size[0] >= long || s[0] >= best[0] / 2) }
        return if fine.(Drawings.arranged(part, shown, wide, yield(1)))

        (1..rows).find { |n| fine.(Drawings.arranged(part, shown, whole, yield(n))) }
      end

      # table: rows of texts, the first is the head.
      def tables
        x, y, w, h = room
        row = 6.0
        most = (h / row).floor - 1
        widths = table[0].each_index.map { |c| table.map { |r| r[c].to_s.size }.max.clamp(4, 40).to_f }
        widths = widths.map { |v| v * [w / widths.sum, 3.2].min }
        table.drop(1).each_slice(most).with_index.map do |rows, k|
          Drawings::Page.new(k.zero? ? 'Parts list' : "Parts list #{k + 1}").tap { |p| p.add('Table', Drawings::Rows.new(x: x, y: y, widths: widths, height: row, cells: [table[0]] + rows, size: 8)) }
        end
      end

      # One page for each sheet of material, with the lines that lie on it.
      def cut_pages
        x, y, w, h = room
        sheets = cutting.layers['SHEET'].map(&:box)
        all = cutting.layers['CUT'] + cutting.layers['ENGRAVE']
        sheets = [all.map(&:box).then { |b| [b.map { |q| q[0] }.min, b.map { |q| q[1] }.min, b.map { |q| q[2] }.max, b.map { |q| q[3] }.max] }] if sheets.empty?
        sheets.each_with_index.map do |(x0, y0, x1, y1), k|
          s = Drawings.fit(x1 - x0, y1 - y0, w - 16, h - 16)
          ox = x + ((w - ((x1 - x0) * s)) / 2)
          oy = y + 2
          at = ->(q) { [ox + ((q[0] - x0) * s), oy + ((y1 - q[1]) * s)] }
          marks = [Drawings::Line.new(points: [[x0, y0], [x1, y0], [x1, y1], [x0, y1]].map { |q| [*at.(q), 0] }, closed: true, layer: 'SHEET')]
          %w[CUT ENGRAVE].each do |layer|
            cutting.layers[layer].each do |c|
              b = c.box
              next unless ((b[0] + b[2]) / 2).between?(x0, x1) && ((b[1] + b[3]) / 2).between?(y0, y1)

              marks << if c.is_a?(Cutting::Circle)
                         Drawings::Round.new(x: at.([c.x, c.y])[0], y: at.([c.x, c.y])[1], r: c.r * s, layer: layer)
                       else
                         Drawings::Line.new(points: c.points.map { |q| [*at.(q), -q[2]] }, closed: c.closed, layer: layer) # up is down on paper
                       end
            end
          end
          low = oy + ((y1 - y0) * s)
          marks << Drawings::Dim.new(a: [ox, low], b: [ox + ((x1 - x0) * s), low], away: Drawings::TIER, scale: s)
          marks << Drawings::Text.new(text: "Sheet #{k + 1} of #{sheets.size}   #{Drawings.scale_text(s)}", x: x + (w / 2), y: low + Drawings::TIER + 3, size: 8, bold: true, align: :centre)
          Drawings::Page.new("Cutting sheet #{k + 1}").tap { |p| p.add('Sheet', marks) }
        end
      end

      def state_page(state)
        name, size, rows = state
        x, y, w, h = room
        p = Drawings::Page.new(name)
        p.add(nil, Drawings::Text.new(text: name, x: x, y: y, size: 14, bold: true, align: :left), (Drawings::Text.new(text: "#{size.map { |v| Drawings.number(v) }.join(' x ')} mm", x: x, y: y + 6, size: 8, align: :left) if size))
        side = rows.any? ? 90.0 : 0.0
        p.add('3D view', view3d([:state, name], size || box, x, y + 8, w - side - (side.zero? ? 0 : 6), h - 8))
        p.add('Settings', Drawings::Rows.new(x: x + w - side, y: y + 8, widths: [56.0, 34.0], height: 6.0, cells: [%w[Setting Value]] + rows.first(((h - 18) / 6).floor), size: 8)) if rows.any?
        p
      end

      # The strip at the bottom of every page.
      def frame(page, number, of)
        m = Drawings::MARGIN
        y = @h - m - Drawings::FOOT
        w = @w - (2 * m)
        marks = [Drawings::Line.new(points: [[m, y, 0], [m + w, y, 0], [m + w, y + Drawings::FOOT, 0], [m, y + Drawings::FOOT, 0]], closed: true, layer: :frame)]
        cells = [['Drawing', "#{title}: #{page.name}", 0.4], ['Project', project, 0.22], ['Drawn by', author, 0.14], ['Number', code, 0.12], ['Sheet', "#{number} of #{of}", 0.12]]
        x = m
        cells.each_with_index do |(head, text, share), k|
          marks << Drawings::Line.new(points: [[x, y, 0], [x, y + Drawings::FOOT, 0]], closed: false, layer: :frame) if k.positive?
          marks << Drawings::Text.new(text: head, x: x + 2, y: y + 1.5, size: 6, align: :left)
          marks << Drawings::Text.new(text: text.to_s, x: x + 2, y: y + 6.5, size: k.zero? ? 11 : 9, bold: k.zero?, align: :left) unless text.to_s.empty?
          x += share * w
        end
        page.add(nil, marks)
      end
    end

    # What the pages say about the controls of a recipe.
    def settings(graph)
      graph.published.reject { |n| POINT_EDITORS.include?(n.type) }.map do |n|
        v = n.inputs.fetch(n.spec.setting) { n.spec.inputs[n.spec.setting.to_sym].default }
        v = { true => 'yes', false => 'no' }.fetch(v, v)
        v = number(v) if v.is_a?(Numeric)
        unit = n.type == 'slider' ? n.inputs['unit'].to_s : ''
        [n.title, "#{v} #{unit}".strip]
      end
    end
  end
end
