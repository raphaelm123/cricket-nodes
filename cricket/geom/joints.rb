# frozen_string_literal: true

require_relative 'solids'
require_relative 'fabrication'

module Cricket
  # Boxes from flat sheet whose plates hook into each other with fingers.
  #
  # Every edge of the box belongs to two plates, which take turns along it. An odd number of fingers makes
  # both ends of an edge belong to the same plate. Where three plates meet, the front or back plate has the
  # corner: it also has the ends of both edges there, so the corner never hangs loose.
  module Joints
    MOST = 501 # fingers on one edge
    LIP = 0.5 # mm of room on every side of the rim under a loose lid

    # A flat plate. outline and holes: [x, y] in its own frame, thickness along the frame's normal.
    # out: which way it goes when the box is pulled apart.
    Plate = Struct.new(:name, :outline, :holes, :frame, :out)

    # The box in numbers. All sizes are outside sizes; the lid of a loose lid comes on top of the height.
    class FingerBox
      attr_reader :plates, :notes, :inside

      def initialize(width:, depth:, height:, thickness:, finger:, clearance: 0.0, lid: 'none', across: 0, along: 0, divider_height: 0.0)
        @w = width
        @d = depth
        @h = height
        @t = thickness
        @finger = finger.positive? ? finger : thickness * 3
        @c = clearance
        @lid = lid
        @notes = []
        @top = lid == 'full' ? @h - @t : @h # where the inside ends
        @inside = [@w - (2 * @t), @d - (2 * @t), @top - @t]
        if @inside.min < [@t * 0.01, 1e-3].max
          raise CricketError, "The box is too small for a sheet of #{Coerce.text(@t)} mm. Make it larger than the sheets on both sides, or use thinner sheet"
        end
        slots = { across: spots(across, @inside[0], 'across'), along: spots(along, @inside[1], 'along') }
        @lift = slots.values.all?(&:empty?) ? 0 : 2
        inner = dividers(slots, divider_height)
        @plates = walls(inner.empty? ? {} : slots.transform_values { |l| l.map { |s| slit(s) } }) + inner + loose_lid
      end

      def fingers = [@x, @y, @z].map { |cells| cells.size - 1 }

      private

      # Where the fingers of an edge begin and end. The first and last cell belong to the stronger plate.
      def cells(from, to, edge)
        long = to - from
        n = (2 * (((long / @finger) - 1) / 2).round) + 1
        raise CricketError, "This makes #{n} fingers on one edge. Use a larger finger size" if n > MOST

        if n < 3
          n = long / 3 < [@t / 2, @c * 2].max ? 1 : 3
          @notes << "The #{edge} edges are too short for fingers, so the plates only touch there" if n == 1
        end
        if n > 1 && long / n <= @c
          raise CricketError, "The clearance of #{Coerce.text(@c)} mm is too much for fingers of #{Coerce.text((long / n).round(2))} mm. Use a smaller clearance or a larger finger size"
        end
        Array.new(n + 1) { |i| from + (long * i / n) }
      end

      # The corners along one side of a plate, as [distance along the side, 0 (reaches out) or thickness].
      # mine: the plate has the first and the last finger.
      def side(cells, mine)
        cells[1...-1].each_with_index.flat_map do |at, i|
          has = i.even? == mine # the plate has the cell before this corner
          at += has ? -@c / 4 : @c / 4
          has ? [[at, 0.0], [at, @t]] : [[at, @t], [at, 0.0]]
        end
      end

      # sides: bottom, right, top, left, each [cells, mine] or nil for a free edge.
      def plate_outline(w, h, sides)
        deep = sides.map { |cells, mine| cells.nil? || mine ? 0.0 : @t }
        steps = sides.map { |cells, mine| cells ? side(cells, mine) : [] }
        [[deep[3], deep[0]], *steps[0], [w - deep[1], deep[0]], *steps[1].map { |s, d| [w - d, s] },
         [w - deep[1], h - deep[2]], *steps[2].reverse.map { |s, d| [s, h - d] }, [deep[3], h - deep[2]], *steps[3].reverse.map { |s, d| [d, s] }]
      end

      # slits: holes for the tabs of the dividers.
      def walls(slits)
        @x = cells(@t, @w - @t, 'long')
        @y = cells(@t, @d - @t, 'side')
        @z = cells(@t, @top, 'upright')
        full = @lid == 'full'
        front = plate_outline(@w, @h, [[@x, true], [@z, true], full ? [@x, true] : nil, [@z, true]])
        left = plate_outline(@d, @h, [[@y, true], [@z, false], full ? [@y, true] : nil, [@z, false]])
        floor = plate_outline(@w, @d, [[@x, false], [@y, false], [@x, false], [@y, false]])
        a = slits[:across] || []
        b = slits[:along] || []
        list = [Plate.new('Front', front, a, facing_y(0), -V3::Y), Plate.new('Back', front, a, facing_y(@d - @t), V3::Y),
                Plate.new('Left', left, b, facing_x(0), -V3::X), Plate.new('Right', left, b, facing_x(@w - @t), V3::X),
                Plate.new('Bottom', floor, [], Frame.new, -V3::Z)]
        list << Plate.new('Top', floor, [], Frame.new(V3[0, 0, @h - @t]), V3::Z * (@lift + 1)) if full
        list
      end

      # Standing planes for a plate that fills y..y + thickness, or x..x + thickness. Their own y is up.
      def facing_y(y) = Frame.new(V3[0, y + @t, 0], V3::X, V3::Z)
      def facing_x(x) = Frame.new(V3[x, 0, 0], V3::Y, V3::Z)

      def loose_lid
        return [] unless @lid == 'loose'

        e = @t + LIP + (@c / 2)
        raise CricketError, 'The box is too small for a loose lid' if [@w, @d].min - (2 * e) < @t

        [Plate.new('Lid', box(0, @w, 0, @d), [], Frame.new(V3[0, 0, @h]), V3::Z * (@lift + 2)),
         Plate.new('Lid rim', box(e, @w - e, e, @d - e), [], Frame.new(V3[0, 0, @h - @t]), V3::Z * (@lift + 1))]
      end

      def box(x0, x1, y0, y1) = [[x0, y0], [x1, y0], [x1, y1], [x0, y1]].map { |p| p.map(&:to_f) }

      # Plates between the walls, with a tab through the wall at each end. Where two cross, both are cut halfway.
      def dividers(slots, height)
        return [] if @lift.zero?

        room = @inside[2] - { 'none' => 0.0, 'full' => @c, 'loose' => @t + @c }[@lid]
        height = height.positive? ? [height, room].min : room
        raise CricketError, 'The box is too low for dividers' if height < @t

        half = [@finger, height / 2].min / 2
        @tab = [@t + (height / 2) - half, @t + (height / 2) + half]
        across = divider(@d, slots[:along], height, true)
        along = divider(@w, slots[:across], height, false)
        slots[:across].each_with_index.map { |x, i| Plate.new("Across #{i + 1}", across, [], facing_x(x), V3::Z) } +
          slots[:along].each_with_index.map { |y, i| Plate.new("Along #{i + 1}", along, [], facing_y(y), V3::Z * 2) }
      end

      def slit(at) = box(at - (@c / 2), at + @t + (@c / 2), @tab[0] - (@c / 2), @tab[1] + (@c / 2))

      def spots(n, room, way)
        return [] if n.zero?

        free = (room - (n * @t)) / (n + 1)
        raise CricketError, "#{n} dividers #{way} leave no room between them. Use fewer" if free < [@c * 2, @t * 0.2, 0.01].max

        Array.new(n) { |i| @t + free + (i * (free + @t)) }
      end

      # from_top: cut from the top, otherwise from below.
      def divider(long, slots, height, from_top)
        a = @t + (@c / 2)
        z0 = @t
        z1 = @t + height
        mid = @t + (height / 2)
        cut = slots.flat_map do |s|
          s0 = s - (@c / 2)
          s1 = s + @t + (@c / 2)
          from_top ? [[s1, z1], [s1, mid - (@c / 2)], [s0, mid - (@c / 2)], [s0, z1]] : [[s0, z0], [s0, mid + (@c / 2)], [s1, mid + (@c / 2)], [s1, z0]]
        end
        cut = cut.each_slice(4).to_a.reverse.flatten(1) if from_top
        right = [[long - a, @tab[0]], [long.to_f, @tab[0]], [long.to_f, @tab[1]], [long - a, @tab[1]]]
        left = [[a, @tab[1]], [0.0, @tab[1]], [0.0, @tab[0]], [a, @tab[0]]]
        [[a, z0], *(from_top ? [] : cut), [long - a, z0], *right, [long - a, z1], *(from_top ? cut : []), [a, z1], *left]
      end
    end

    module_function

    # Outline and holes of every plate, in rows on the plane.
    def lay_flat(plates, gap, base)
      boxes = plates.map { |p| Fabrication.box_of(p.outline) }
      spots = Fabrication.rows(boxes.map { |x0, x1, y0, y1| [x1 - x0, y1 - y0] }, gap)
      plates.each_with_index.map do |p, k|
        x = spots[k][0] - boxes[k][0]
        y = spots[k][1] - boxes[k][2]
        put = ->(loop) { Curve.new(loop.map { |u, v| base.point(u + x, v + y) }, closed: true) }
        [put.(p.outline), p.holes.map(&put)]
      end
    end

    # base: the plane of the box, with its origin in the corner. apart: how far the plates are pulled apart.
    def solid(plate, base, thickness, apart)
      f = plate.frame.at(plate.frame.origin + ((plate.out + V3::Z) * apart)) # the bottom stays on the ground
      put = ->(loop) { loop.map { |x, y| base.point(*f.point(x, y).to_a) } }
      Solids.prism(put.(plate.outline), plate.holes.map(&put), base.to_xform.vector(f.z) * thickness)
    end
  end
end
