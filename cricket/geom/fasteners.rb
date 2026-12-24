# frozen_string_literal: true

require_relative 'curve'
require_relative 'mesh'

module Cricket
  # Metric bolts, nuts, washers and threaded rods as closed solids. A bolt is drawn with the underside of its head on
  # z = 0 (a countersunk one with its top there) and its shaft going down.
  module Fasteners
    # Millimetres. pitch; hex head: width, height; nut: height; washer: hole, outside, thickness; socket head: diameter,
    # key; countersunk: diameter of the cone if it were sharp, real diameter, key, depth of the socket; button: diameter,
    # height, key, depth; clearance holes: fine, medium, coarse.
    Size = Struct.new(:d, :pitch, :hex, :nut, :washer, :socket, :sunk, :button, :holes)
    SIZES = [
      [3, 0.5, [5.5, 2], 2.4, [3.2, 7, 0.5], [5.5, 2.5], [6.72, 5.54, 2, 1.1], [5.7, 1.65, 2, 1.04], [3.2, 3.4, 3.6]],
      [4, 0.7, [7, 2.8], 3.2, [4.3, 9, 0.8], [7, 3], [8.96, 7.53, 2.5, 1.5], [7.6, 2.2, 2.5, 1.3], [4.3, 4.5, 4.8]],
      [5, 0.8, [8, 3.5], 4.7, [5.3, 10, 1], [8.5, 4], [11.2, 9.43, 3, 1.9], [9.5, 2.75, 3, 1.56], [5.3, 5.5, 5.8]],
      [6, 1, [10, 4], 5.2, [6.4, 12, 1.6], [10, 5], [13.44, 11.34, 4, 2.2], [10.5, 3.3, 4, 2.08], [6.4, 6.6, 7]],
      [8, 1.25, [13, 5.3], 6.8, [8.4, 16, 1.6], [13, 6], [17.92, 15.24, 5, 3], [14, 4.4, 5, 2.6], [8.4, 9, 10]],
      [10, 1.5, [16, 6.4], 8.4, [10.5, 20, 2], [16, 8], [22.4, 19.22, 6, 3.6], [17.5, 5.5, 6, 3.12], [10.5, 11, 12]],
      [12, 1.75, [18, 7.5], 10.8, [13, 24, 2.5], [18, 10], [26.88, 23.12, 8, 4.3], [21, 6.6, 8, 4.16], [13, 13.5, 14.5]],
      [14, 2, [21, 8.8], 12.8, [15, 28, 2.5], [21, 12], [30.8, 26.52, 10, 4.5], nil, [15, 15.5, 16.5]],
      [16, 2, [24, 10], 14.8, [17, 30, 3], [24, 14], [33.6, 29.01, 10, 4.8], [28, 8.8, 10, 5.2], [17, 17.5, 18.5]],
      [20, 2.5, [30, 12.5], 18, [21, 37, 3], [30, 17], [40.32, 36.05, 12, 5.6], nil, [21, 22, 24]],
      [24, 3, [36, 15], 21.5, [25, 44, 4], [36, 19], nil, nil, [25, 26, 28]],
      [27, 3, [41, 17], 23.8, [28, 50, 4], [40, 19], nil, nil, [28, 30, 32]],
      [30, 3.5, [46, 18.7], 25.6, [31, 56, 4], [45, 22], nil, nil, [31, 33, 35]],
      [36, 4, [55, 22.5], 31, [37, 66, 5], [54, 27], nil, nil, [37, 39, 42]]
    ].to_h { |row| ["M#{row[0]}", Size.new(*row)] }.freeze
    HEADS = { 'hex' => 'Hex bolt', 'socket' => 'Socket head screw', 'countersunk' => 'Countersunk screw', 'button' => 'Button head screw',
              'none' => 'Threaded rod' }.freeze
    FITS = %w[fine medium coarse].freeze
    LENGTHS = [5, 6, 8, 10, 12, 16, 20, 25, 30, 35, 40, 45, 50, 55, 60, 65, 70, 80, 90, 100, 110, 120, 130, 140, 150, 160, 180, 200, 220, 240, 260, 280, 300].freeze
    MOST_TURNS = 150
    SLOPE = Math.tan(Math::PI / 6)

    module_function

    def size(name) = SIZES[name] || raise(CricketError, "There is no size #{name}. Choose one of #{SIZES.keys.join(', ')}")

    # The shortest standard length that reaches so far.
    def standard_length(least) = LENGTHS.find { |l| l >= least - 1e-6 } || ((least / 20.0).ceil * 20)

    # Standard bolts have a plain part under the head once they are long enough.
    def plain_part(size, length)
      thread = (2 * size.d) + (length <= 125 ? 6 : length <= 200 ? 12 : 25)
      length - thread > 3 * size.pitch ? length - thread : 0.0
    end

    def bolt(size, head, length, sides, thread)
      k = head == 'none' ? 0.0 : head_depth(size, head)
      raise CricketError, "This bolt is too short. Make it longer than #{Coerce.text((k + size.d).round(1))} mm" if length < k + (size.d * 0.5)

      b = Builder.new(sides)
      # From the top down to where the shaft begins.
      ring = case head
             when 'hex' then hex_head(b, size)
             when 'socket' then socket_head(b, size)
             when 'button' then button_head(b, size)
             when 'countersunk' then sunk_head(b, size)
             else rod_end(b, size, thread)
             end
      plain = head == 'none' ? 0.0 : plain_part(size, length)
      thread ? threaded(b, ring, size, head == 'none' ? -0.4 * size.pitch : -k, -length, plain) : plain_shaft(b, ring, size, -length)
      b.mesh
    end

    # How far a countersunk head goes into the plate.
    def head_depth(size, head) = head == 'countersunk' ? (sunk(size)[0] - size.d) / 2.0 : 0.0

    def sunk(size) = size.sunk || raise(CricketError, "Countersunk screws go from M3 to M20, not M#{size.d}")
    def button(size) = size.button || raise(CricketError, "Button head screws come in M3 to M12 and M16, not M#{size.d}")

    def plain_shaft(b, ring, size, low)
      c = 0.6 * size.pitch
      r = size.d / 2.0
      ring = b.wall(ring, b.circle(r, low + c))
      b.lid(b.wall(ring, b.circle(r - c, low)), up: false)
    end

    # The radius at the bottom of the thread.
    def root(size) = (size.d / 2.0) - (0.6134 * size.pitch)

    # Radius of a thread with ridges of 60 degrees, by distance from the middle of a ridge, and the heights of its edges.
    def ridge(size, radius, deep)
      flat = size.pitch / 16.0
      side = deep * SLOPE
      [->(away) { radius - (deep * ((away - flat) / side).clamp(0.0, 1.0)) }, [-flat - side, -flat, flat, flat + side]]
    end

    # A thread that fades out before both ends.
    def threaded(b, ring, size, top, low, plain)
      p = size.pitch
      r = size.d / 2.0
      if plain.positive?
        ring = b.wall(ring, b.circle(r, -plain))
        top = root(size) - r - plain
      end
      top -= 0.05 * p
      ring = b.wall(ring, b.circle(root(size), top))
      cut, marks = ridge(size, r, 0.6134 * p)
      ring = b.helix(ring, top, low + (0.4 * p), p, marks, 0.0, root(size), cut)
      b.lid(b.wall(ring, b.circle(root(size) - (0.4 * p), low)), up: false)
    end

    def rod_end(b, size, thread)
      c = (thread ? 0.4 : 0.6) * size.pitch
      r = thread ? root(size) : size.d / 2.0
      ring = b.lid(b.circle(r - c, 0.0), up: true)
      b.wall(ring, b.circle(r, -c))
    end

    def hex_head(b, size)
      wide, high = size.hex
      rim = b.hexagon(wide / 2.0, 0.0)
      top = b.circle(wide * 0.475, high)
      b.lid(top, up: true)
      upper = b.chamfer(top, wide / 2.0, high, -1)
      b.hex_sides(upper, rim)
      ring = b.circle(size.d / 2.0, 0.0)
      b.plate(rim, ring, up: false)
      ring
    end

    def socket_head(b, size)
      wide, key = size.socket
      r = wide / 2.0
      c = size.d * 0.08
      rim = b.circle(r - c, size.d.to_f)
      b.recess(rim, key, size.d.to_f, size.d / 2.0)
      low = b.circle(r, 0.0)
      b.wall(b.wall(rim, b.circle(r, size.d - c)), low)
      ring = b.circle(size.d / 2.0, 0.0)
      b.plate(low, ring, up: false)
      ring
    end

    def button_head(b, size)
      wide, high, key, deep = button(size)
      r = wide / 2.0
      flat = [key * 0.65, r * 0.5].max
      # The dome is part of a ball that passes through its lower and its upper edge.
      mid = ((flat * flat) + (high * high) - (r * r)) / (2 * high)
      ball = Math.hypot(r, mid)
      ring = b.circle(flat, high.to_f)
      b.recess(ring, key, high.to_f, deep)
      (1..4).each do |i|
        z = high * (1 - ((i / 4.0)**1.5))
        ring = b.wall(ring, b.circle(Math.sqrt((ball * ball) - ((z - mid)**2)), z))
      end
      shaft = b.circle(size.d / 2.0, 0.0)
      b.plate(ring, shaft, up: false)
      shaft
    end

    def sunk_head(b, size)
      cone, wide, key, deep = sunk(size)
      ring = b.circle(wide / 2.0, 0.0)
      b.recess(ring, key, 0.0, deep)
      ring = b.wall(ring, b.circle(wide / 2.0, -(cone - wide) / 2.0))
      b.wall(ring, b.circle(size.d / 2.0, -(cone - size.d) / 2.0))
    end

    # A nut that hangs below z = 0. at: height of a ridge of the bolt, seen from there, so that the threads fit together.
    def nut(size, sides, thread, at)
      wide = size.hex[0]
      high = size.nut
      p = size.pitch
      r = thread ? (size.d / 2.0) + (0.04 * p) : size.d * 0.505
      b = Builder.new(sides)
      top = b.circle(wide * 0.475, 0.0)
      low = b.circle(wide * 0.475, -high)
      b.hex_sides(b.chamfer(top, wide / 2.0, 0.0, -1), b.chamfer(low, wide / 2.0, -high, 1))
      upper = b.circle(r, 0.0)
      b.plate(top, upper, up: true)
      if thread
        cut, marks = ridge(size, r, 0.5413 * p)
        lower = b.helix(upper, 0.0, -high, p, marks, at, r, cut, hole: true)
      else
        lower = b.circle(r, -high)
        b.wall(lower, upper)
      end
      b.plate(low, lower, up: false)
      b.mesh
    end

    # Lies on z = 0.
    def washer(size, sides)
      hole, wide, high = size.washer
      b = Builder.new(sides)
      rings = [[wide, high], [wide, 0], [hole, 0], [hole, high]].map { |w, z| b.circle(w / 2.0, z.to_f) }
      b.wall(rings[0], rings[1])
      b.plate(rings[1], rings[2], up: false)
      b.wall(rings[2], rings[3])
      b.plate(rings[0], rings[3], up: true)
      b.mesh
    end

    # A bolt with the nuts and washers that belong to it, for something `grip` thick. Heights are above the plane.
    class Joint
      attr_reader :length, :short

      def initialize(size, head, grip, length, nut, washers)
        @size = size
        @head = head
        rod = head == 'none'
        on_top = %w[head both].include?(washers) && head != 'countersunk' && (nut || !rod) ? size.washer[2] : 0.0
        below = nut && %w[nut both].include?(washers) ? size.washer[2] : 0.0
        # Washers by their lower side, nuts by their upper side.
        @washers = [*(0.0 if on_top.positive?), *(-grip - below if below.positive?)]
        @nuts = nut ? [*(on_top + size.nut if rod), -grip - below] : []
        @start = rod && nut ? on_top + size.nut + (2 * size.pitch) : on_top.to_f
        # Without a nut it goes on into what lies below.
        reach = @start + grip + (nut ? below + size.nut : size.d)
        @length = length.positive? ? length : standard(reach + (nut ? size.pitch : 0), rod)
        @short = [reach - @length, 0.0].max
      end

      def name = "#{HEADS[@head]} M#{@size.d} x #{Coerce.text(@length)}"

      def standard(least, rod) = (rod ? (least / 5.0).ceil * 5 : Fasteners.standard_length(least)).to_f

      # { bolts:, nuts:, washers: }, as light copies on the planes.
      def build(planes, sides, thread)
        phases = @nuts.to_h { |z| [z, thread ? ((@start - z) % @size.pitch).round(6) : 0.0] }
        nuts = phases.values.uniq.to_h { |at| [at, Fasteners.nut(@size, sides, thread, at)] }
        { bolts: copies(Fasteners.bolt(@size, @head, @length, sides, thread), @start, planes, name),
          nuts: @nuts.flat_map { |z| copies(nuts[phases[z]], z, planes, "Nut M#{@size.d}") },
          washers: @washers.empty? ? [] : Fasteners.washer(@size, sides).then { |w| @washers.flat_map { |z| copies(w, z, planes, "Washer M#{@size.d}") } } }
      end

      def copies(mesh, z, planes, name)
        shape = Shapes.shared([mesh])
        up = Xform.translate(V3.new(0, 0, z))
        planes.map { |f| Instance.new(shape, f.to_xform * up, name: name) }
      end
    end

    # Puts a solid together from rings of points that all have the same number of sides. Rings run anticlockwise and
    # hold numbers of points.
    class Builder
      COS30 = Math.cos(Math::PI / 6)

      def initialize(sides)
        @n = (sides / 6.0).ceil * 6
        @verts = []
        @faces = []
        @holes = {}
        @turns = Array.new(@n) { |i| a = 2 * Math::PI * i / @n; [Math.cos(a), Math.sin(a)] }
      end

      def mesh = Mesh.new(@verts, @faces, holes: @holes, soften: 35)

      def point(x, y, z)
        @verts << V3.new(x, y, z)
        @verts.size - 1
      end

      def circle(radius, z) = @turns.map { |c, s| point(c * radius, s * radius, z) }

      # The corners of a hexagon, half as wide as `half` says between its flat sides.
      def hexagon(half, z) = Array.new(6) { |i| a = Math::PI * i / 3; point(Math.cos(a) * half / COS30, Math.sin(a) * half / COS30, z) }

      # A side between an upper and a lower ring, seen from outside. For the side of a hole, name the lower one first.
      def wall(upper, lower)
        @n.times do |i|
          j = (i + 1) % @n
          @faces << [upper[i], lower[i], lower[j], upper[j]]
        end
        lower
      end

      def lid(ring, up:)
        @faces << (up ? ring : ring.reverse)
        ring
      end

      # A flat face with a hole.
      def plate(rim, hole, up:)
        @holes[@faces.size] = [up ? hole.reverse : hole]
        @faces << (up ? rim : rim.reverse)
      end

      # The cone that takes the corners off a hexagon. Returns the edge it leaves on the flat sides.
      def chamfer(circle, half, z, way)
        inner = half * 0.95
        edge = @turns.each_with_index.map do |(c, s), i|
          a = ((i * 360.0 / @n) % 60) - 30
          r = half / Math.cos(a * Math::PI / 180)
          point(c * r, s * r, z + (way * (r - inner) * SLOPE))
        end
        way.negative? ? wall(circle, edge) : wall(edge, circle)
        edge
      end

      # Six flat sides between two edges; the lower may have just the corners.
      def hex_sides(upper, lower)
        part = ->(edge, k) { m = edge.size / 6; Array.new(m + 1) { |i| edge[((k * m) + i) % edge.size] } }
        6.times { |k| @faces << (part.(upper, k).reverse + part.(lower, k)) }
      end

      # The top of a head with a hexagonal hole for the key.
      def recess(ring, key, z, deep)
        mouth = hexagon(key / 2.0, z)
        floor = hexagon(key / 2.0, z - deep)
        plate(ring, mouth, up: true)
        6.times { |i| j = (i + 1) % 6; @faces << [mouth[j], floor[j], floor[i], mouth[i]] }
        lid(floor, up: true)
      end

      # A screw surface from z = top down to z = low. marks: heights of the edges of one ridge about its middle; at: height
      # where a ridge begins on the x axis; cut: radius by distance from the middle of the ridge. Near both ends it
      # turns into a cylinder of radius `calm`, which ends in a ring.
      def helix(ring, top, low, pitch, marks, at, calm, cut, hole: false)
        first = (((low - at - marks[0]) / pitch) + 0.1).ceil
        last = (((top - at - marks[-1]) / pitch) - 0.1).floor - 1
        raise CricketError, 'This is too short for a real thread. Turn Real thread off' if last <= first
        raise CricketError, "A real thread with #{last - first} turns is too heavy. Turn Real thread off, or make it shorter" if last - first > MOST_TURNS

        size = marks.size
        begins = at + ((first + 1) * pitch) + marks[0]
        ends = at + (last * pitch) + marks[-1]
        # Column i holds the points above each other at angle i. After a full turn column 0 comes again, one ridge higher,
        # so it is one ridge longer.
        columns = @turns.each_with_index.map do |(c, s), i|
          (first..last + (i.zero? ? 1 : 0)).flat_map do |turn|
            marks.map do |m|
              z = at + ((turn + (i / @n.to_f)) * pitch) + m
              r = calm + ((cut.(m.abs) - calm) * ([z - begins, ends - z].min / pitch).clamp(0.0, 1.0))
              point(c * r, s * r, z)
            end
          end
        end
        bottom = circle(calm, low)
        faces = []
        count = (last - first + 1) * size
        @n.times do |i|
          j = (i + 1) % @n
          a = columns[i]
          b = j.zero? ? columns[0].drop(size) : columns[j]
          (count - 1).times do |k|
            quad = [a[k + 1], a[k], b[k], b[k + 1]]
            faces.concat(Poly.flat?(quad.map { |v| @verts[v] }) ? [quad] : [quad.values_at(0, 1, 2), quad.values_at(0, 2, 3)])
          end
          faces << [a[0], bottom[i], bottom[j], *(j.zero? ? columns[0][0..size] : [b[0]])]
          faces << [ring[i], *(i.zero? ? a[count - 1, size + 1].reverse : [a[count - 1]]), b[count - 1], ring[j]]
        end
        @faces.concat(hole ? faces.map(&:reverse) : faces)
        bottom
      end
    end
  end
end
