# frozen_string_literal: true

require_relative 'solid_cut'
require_relative 'fabrication'
require_relative 'btlx'

module Cricket
  # Timbers along lines, with the joints a carpenter would cut where they meet:
  #   two that cross            half lap: each gives up half of the depth
  #   an end against a side     mortise and tenon, with round pegs through both
  #   two ends in one line      halved splice, with pegs
  #   two ends in a corner      the steeper one goes on, the other gets a tenon
  module Timber
    Options = Struct.new(:tenon, :depth, :shoulder, :pegs, :peg, :gap, :proud, :splice, :square, keyword_init: true)
    Joint = Struct.new(:kind, :point, :members, :peg_axes)
    Result = Struct.new(:beams, :pegs, :joints, :notes)
    ROUND = 32

    # One timber. d runs along it, y across its width, z across its height.
    class Member
      attr_reader :a, :d, :y, :z, :w, :h, :number, :planes, :add, :cut, :work # work: the same cuts, in words for a machine
      attr_accessor :from, :to

      def initialize(number, a, b, width, height, up)
        raise CricketError, "Line #{number} has no length" if a.distance(b) < 1.0

        Solids.positive!(width, 'The width')
        Solids.positive!(height, 'The height')
        @number = number
        @a = a
        @d = (b - a).normalize
        y = @d.cross(up)
        y = @d.cross(V3::Y) if y.length < 1e-3
        @y = y.normalize * -1
        @z = @d.cross(@y)
        @w = width.to_f
        @h = height.to_f
        @from = 0.0
        @to = a.distance(b)
        @length = @to
        @planes = [] # what lies behind these is cut away
        @add = []
        @cut = []
        @work = []
      end

      attr_reader :length

      def at(s) = @a + (@d * s)
      # How far it reaches from its middle line in a direction square to it.
      def reach(n) = ((@y.dot(n).abs * @w) + (@z.dot(n).abs * @h)) / 2

      # The part between two distances along the line, or a slimmer or longer version of it.
      def bar(from, to, w = @w, h = @h)
        Solids.box(Frame.new(@a, @d, @y), from, to, -w / 2, w / 2, -h / 2, h / 2).outward
      end

      def solid
        m = bar(@from, @to)
        @planes.each { |f| m = Fabrication.cut(m, f)[0] or raise CricketError, "Nothing is left of timber #{@number}: its ends are too close together" }
        m = SolidCut.join([m, *@add]) if @add.any?
        m = SolidCut.cut(m, @cut) if @cut.any?
        raise CricketError, "Nothing is left of timber #{@number}" unless m

        m.with(making: Btlx.work(self, m))
      end
    end

    module_function

    def build(lines, widths, heights, ups, options, cut: true)
      members = lines.each_index.map { |i| Member.new(i + 1, *lines[i], widths[i], heights[i], ups[i]) }
      out = Result.new([], [], [], [])
      return out.tap { out.beams = members.map(&:solid) } unless cut

      meets = pairs(members).filter_map { |a, b| meeting(a, b) }
      meets = without_shared(meets)
      # Corners first: the timber that goes on gets longer there, which the others have to know.
      meets.each { |m| corner(m) if m.kind == :corner }
      meets.each { |m| send(m.kind, m, options, out) }
      out.beams = members.map(&:solid)
      out
    end

    Meeting = Struct.new(:kind, :one, :two, :s, :t, :n, :end_one, :end_two)

    # Braces that end at the same spot in one post are each joined to the post, not to each other.
    def without_shared(meets)
      hosts = meets.select { |m| m.kind == :tenon }.group_by { |m| [m.one, m.end_one] }.transform_values { |l| l.map(&:two) }
      meets.reject do |m|
        next false unless %i[corner splice].include?(m.kind)

        ((hosts[[m.one, m.end_one]] || []) & (hosts[[m.two, m.end_two]] || [])).any?
      end
    end

    # Only those whose boxes come near each other.
    def pairs(members)
      boxes = members.map do |m|
        r = Math.hypot(m.w, m.h) / 2
        v = V3.new(r, r, r)
        lo, hi = Mesh.bounds_of([m.at(0), m.at(m.length)])
        [lo - v, hi + v]
      end
      order = members.each_index.sort_by { |i| boxes[i][0].x }
      out = []
      order.each_with_index do |i, k|
        order[(k + 1)..].each do |j|
          break if boxes[j][0].x > boxes[i][1].x

          out << [i, j].minmax unless SolidCut.apart?(boxes[i], boxes[j])
        end
      end
      out.sort.map { |i, j| [members[i], members[j]] }
    end

    def meeting(a, b)
      n = a.d.cross(b.d)
      return in_line(a, b) if n.length < 0.05

      n = n.normalize
      s, t = nearest(a, b)
      return nil if (a.at(s) - b.at(t)).dot(n).abs > a.reach(n) + b.reach(n) - 0.5

      ea = ending(a, s, b, n)
      eb = ending(b, t, a, n)
      return nil if ea == :beyond || eb == :beyond

      kind = ea && eb ? :corner : (ea || eb ? :tenon : :lap)
      return Meeting.new(kind, b, a, t, s, n, eb, ea) if kind == :tenon && eb

      Meeting.new(kind, a, b, s, t, n, ea, eb)
    end

    # Where two lines come closest, as distances along each.
    def nearest(a, b)
      w = a.a - b.a
      k = a.d.dot(b.d)
      p = a.d.dot(w)
      q = b.d.dot(w)
      m = 1 - (k * k)
      [((k * q) - p) / m, (q - (k * p)) / m]
    end

    # Does timber a stop inside b? 0 is its start, 1 its end, nil when it goes on, :beyond when it does not get there.
    def ending(a, s, b, n)
      m = n.cross(b.d).normalize
      r = (b.reach(m) / a.d.dot(m).abs) + 1.0
      return :beyond if s < -r || s > a.length + r
      return s < a.length - s ? 0 : 1 if s < r || a.length - s < r

      nil
    end

    def in_line(a, b)
      [[0, 0], [0, 1], [1, 0], [1, 1]].each do |i, j|
        p = a.at(i * a.length)
        q = b.at(j * b.length)
        next if p.distance(q) > 2.0 || (a.d.dot(b.d).positive? == (i == j))

        return Meeting.new(:splice, a, b, i * a.length, j * b.length, a.z, i, j)
      end
      nil
    end

    # The steeper timber goes on past the other.
    def corner(meet)
      if meet.one.d.z.abs > meet.two.d.z.abs + 0.05
        meet.one, meet.two, meet.s, meet.t, meet.end_one, meet.end_two = meet.two, meet.one, meet.t, meet.s, meet.end_two, meet.end_one
      end
      on = meet.two
      m = meet.n.cross(meet.one.d).normalize
      far = meet.one.reach(m) / on.d.dot(m).abs
      meet.end_two.zero? ? on.from = [on.from, meet.t - far].min : on.to = [on.to, meet.t + far].max
      meet.kind = :tenon
    end

    # ---- mortise and tenon ----------------------------------------------------------------------

    def tenon(meet, opt, out)
      a = meet.one
      b = meet.two
      way = a.d * (meet.end_one.zero? ? -1 : 1)
      m, half = [[b.y, b.w / 2], [b.y * -1, b.w / 2], [b.z, b.h / 2], [b.z * -1, b.h / 2]].min_by { |v, _| v.dot(way) }
      slope = -m.dot(way)
      raise CricketError, "Timber #{a.number} meets timber #{b.number} too flat for a joint" if slope < 0.2

      return square(meet, opt, out, m, half, slope) if opt.square || slope > 0.999999

      face = b.at(meet.t) + (m * half)
      extra = (a.w + a.h + (half * 2) + 50) / slope
      meet.end_one.zero? ? a.from = [a.from, meet.s - extra].min : a.to = [a.to, meet.s + extra].max
      a.planes << Frame.from_normal(face, m)

      deep = opt.depth.positive? ? half * 2 * opt.depth : 0
      flat = a.y.dot(meet.n).abs > a.z.dot(meet.n).abs # which side of the timber the tenon is thin in
      thick = (flat ? a.w : a.h) * opt.tenon
      broad = (flat ? a.h : a.w) - (opt.shoulder * 2)
      if deep.zero? || broad < 5 || thick < 2
        a.work << [:cut, face, m, meet.end_one]
        out.joints << Joint.new('butt', face, [a.number, b.number], [])
        return
      end
      [a, b].each { |t| t.work << [:odd, 'a tenon along a slanted timber'] }

      through = opt.depth >= 1
      piece = lambda do |more, top, bottom|
        bar = flat ? a.bar(meet.s - extra, meet.s + extra, thick + more, broad + more) : a.bar(meet.s - extra, meet.s + extra, broad + more, thick + more)
        bar = Fabrication.cut(bar, Frame.from_normal(face + (m * top), m * -1))[0]
        Fabrication.cut(bar, Frame.from_normal(face - (m * bottom), m))[0].outward
      end
      deep = (half * 2) + (opt.depth > 1 ? half * 2 * (opt.depth - 1) : 0) if through
      a.add << piece.(0.0, 0.0, deep)
      b.cut << piece.(opt.gap * 2, 1.0, through ? deep + 1 : deep + opt.gap)

      # Straight through the timber that has the mortise, however slanted the other one arrives.
      side = m.cross(b.d).normalize
      wide = side.cross(a.d).normalize
      at = face - (m * [deep, half * 2].min * 0.5)
      middle = a.at((at - a.a).dot(m) / a.d.dot(m))
      axes = pegs(middle, side, wide, broad, b.reach(side), opt, out)
      axes.each { |tool| a.cut << tool; b.cut << tool }
      out.joints << Joint.new(through ? 'through tenon' : 'tenon', face, [a.number, b.number], axes.size)
    end

    # A tenon that stands square on the shoulder, as timber machines cut it. It has to fit in what is there of the timber,
    # so in a slanted one it is shorter.
    def square(meet, opt, out, m, half, slope)
      a = meet.one
      b = meet.two
      face = a.at((b.at(meet.t) + (m * half) - a.a).dot(m) / a.d.dot(m))
      extra = (a.w + a.h + (half * 2) + 50) / slope
      meet.end_one.zero? ? a.from = [a.from, meet.s - extra].min : a.to = [a.to, meet.s + extra].max
      a.planes << Frame.from_normal(face, m)
      flat = a.y.dot(meet.n).abs > a.z.dot(meet.n).abs
      thin, broad = flat ? [a.y, a.z] : [a.z, a.y]
      thin = (thin - (m * thin.dot(m))).normalize
      along = m.cross(thin).normalize
      thick = (flat ? a.w : a.h) * opt.tenon
      k = along.dot(broad)
      reach = (flat ? a.h : a.w) / 2 / k.abs # of the shoulder, to both sides
      lean = m.dot(broad) / k
      deep = half * 2 * opt.depth
      deep = [deep, reach * 1.2 / lean.abs].min if lean.abs > 1e-6
      low = [-reach, -reach + (deep * lean)].max + (opt.shoulder / k.abs)
      high = [reach, reach + (deep * lean)].min - (opt.shoulder / k.abs)
      if deep.zero? || high - low < 5 || thick < 2
        a.work << [:cut, face, m, meet.end_one]
        out.joints << Joint.new('butt', face, [a.number, b.number], [])
        return
      end

      through = deep >= (half * 2) - 1e-6
      middle = face + (along * ((low + high) / 2))
      long = high - low
      piece = lambda do |more, top, bottom|
        f = Frame.new(middle, along, thin)
        z = f.z.dot(m).positive? ? [-bottom, top] : [-top, bottom]
        Solids.box(f, (-long / 2) - more, (long / 2) + more, (-thick / 2) - more, (thick / 2) + more, *z).outward
      end
      a.add << piece.(0.0, 0.0, deep)
      hole = through ? deep + 1 : deep + opt.gap
      b.cut << piece.(opt.gap, 1.0, hole)
      a.work << [:tenon, middle, m, along, long, thick, deep, meet.end_one]
      b.work << [:mortise, middle, m, along, long + (opt.gap * 2), thick + (opt.gap * 2), through ? half * 2 : hole]

      side = m.cross(b.d).normalize
      axes = pegs(middle - (m * [deep, half * 2].min * 0.5), side, along, long, b.reach(side), opt, out)
      axes.each { |tool| a.cut << tool; b.cut << tool }
      pegged(a, b, out, axes.size, opt)
      out.joints << Joint.new(through ? 'through tenon' : 'tenon', face, [a.number, b.number], axes.size)
    end

    # Tells both timbers about the holes for the last pegs.
    def pegged(one, two, out, count, opt)
      out.pegs.last(count).each { |f, _| [one, two].each { |t| t.work << [:drill, f.origin, f.z, opt.peg] } } if count.positive?
    end

    # Round holes for one or two pegs, and the pegs.
    def pegs(middle, along, spread, room, half, opt, out)
      return [] if opt.pegs.zero? || opt.peg <= 0

      if room < opt.peg * (opt.pegs == 1 ? 2 : 4)
        out.notes << 'Some tenons are too narrow for the pegs. Use thinner or fewer pegs'
        return []
      end
      spots = opt.pegs == 1 ? [0.0] : Array.new(opt.pegs) { |k| ((k + 0.5) / opt.pegs - 0.5) * room }
      spots.map do |s|
        p = middle + (spread * s)
        out.pegs << [Frame.from_normal(p - (along * (half + opt.proud)), along), (half + opt.proud) * 2]
        rod(p - (along * (half + 5)), along * ((half + 5) * 2), opt.peg / 2.0)
      end
    end

    def rod(from, along, radius)
      f = Frame.from_normal(from, along)
      Solids.prism(Array.new(ROUND) { |i| w = 2 * Math::PI * i / ROUND; f.point(radius * Math.cos(w), radius * Math.sin(w)) }, [], along).outward
    end

    # ---- half lap ------------------------------------------------------------------------------

    def lap(meet, opt, out)
      a = meet.one
      b = meet.two
      n = meet.n
      n *= -1 if n.z.negative? || (n.z.zero? && n.x + n.y < 0)
      p = a.at(meet.s)
      q = b.at(meet.t)
      ha = p.dot(n)
      hb = q.dot(n)
      a, b, p, q, ha, hb = b, a, q, p, hb, ha if ha > hb + 0.01 # a lies lower
      top = [ha + a.reach(n), hb + b.reach(n)].min
      low = [ha - a.reach(n), hb - b.reach(n)].max
      return if top - low < 0.5

      mid = (top + low) / 2
      a.cut << notch(b, q, n, mid, ha + a.reach(n) + 5, a, opt.gap)
      b.cut << notch(a, p, n, hb - b.reach(n) - 5, mid, b, opt.gap)
      [[a, b, q, n], [b, a, p, n * -1]].each do |own, other, at, up|
        side, wide = flank(other, n)
        next own.work << [:odd, 'a half lap between tilted timbers'] if side.dot(n).abs > 1e-4

        own.work << [:lap, at + (n * (mid - at.dot(n))) - (side * (wide + opt.gap)), up, other.d, side, (wide + opt.gap) * 2, 0.0]
      end
      out.joints << Joint.new('half lap', (p + q) / 2.0, [a.number, b.number], 0)
    end

    # The room that timber `other` takes up around p, between two heights along n. Its sides follow the sides of the
    # other timber, so the joint is tight however the two are tilted, and it still slides together: along the line that
    # lies in the sides of both.
    def notch(other, p, n, from, to, own, gap)
      m = n.cross(other.d).normalize
      far = (own.w + own.h + other.w + other.h) / [own.d.dot(m).abs, 0.2].max
      side, half = flank(other, n)
      way = side.cross(flank(own, n)[0])
      way = way.length < 1e-6 ? n : way.normalize
      way *= -1 if way.dot(n).negative?
      if way.dot(n) < 0.5 # tilted too much against each other to slide: straight in, with room to spare
        base = p - (n * p.dot(n))
        return Solids.box(Frame.new(base, other.d, m), -far, far, -other.reach(m) - gap, other.reach(m) + gap, from, to).outward
      end

      half += gap
      ring = [[-far, -half], [far, -half], [far, half], [-far, half]].map { |u, s| p + (other.d * u) + (side * s) }
      at = ->(q, h) { q + (way * ((h - q.dot(n)) / way.dot(n))) }
      verts = ring.map { |q| at.(q, from) } + ring.map { |q| at.(q, to) }
      Mesh.new(verts, [[3, 2, 1, 0], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]]).outward
    end

    # The sides of a timber that stand along n: which way they face, and how far they are from the middle.
    def flank(t, n) = t.y.dot(n).abs <= t.z.dot(n).abs ? [t.y, t.w / 2.0] : [t.z, t.h / 2.0]

    # ---- splice ----------------------------------------------------------------------------------

    def splice(meet, opt, out)
      a = meet.one
      b = meet.two
      long = [a.h, b.h].min * opt.splice
      if long < 1
        out.joints << Joint.new('butt', a.at(meet.s), [a.number, b.number], 0)
        return
      end

      way = a.d * (meet.end_one.zero? ? -1 : 1) # out of a, into b
      c = a.at(meet.s)
      [[a, meet.end_one], [b, meet.end_two]].each { |t, e| e.zero? ? t.from -= long / 2 : t.to += long / 2 }
      w = a.w + b.w + 10
      h = a.h + b.h + 10
      f = Frame.new(c, way, a.z.cross(way))
      a.cut << Solids.box(f, (-long / 2) - opt.gap, long, -w, w, 0, h).outward
      b.cut << Solids.box(f, -long, (long / 2) + opt.gap, -w, w, -h, 0).outward
      a.work << [:lap, c + (way * ((-long / 2) - opt.gap)), a.z, a.z.cross(way), way, long * 1.5, 0.0]
      b.work << [:lap, c - (way * long), a.z * -1, a.z.cross(way), way, (long * 1.5) + opt.gap, 0.0]
      axes = pegs(c, a.z, way, long, a.h / 2, opt, out)
      axes.each { |tool| a.cut << tool; b.cut << tool }
      pegged(a, b, out, axes.size, opt)
      out.joints << Joint.new('splice', c, [a.number, b.number], axes.size)
    end
  end
end
