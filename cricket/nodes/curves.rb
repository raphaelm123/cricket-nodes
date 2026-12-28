# frozen_string_literal: true

# Curves: drawing them, measuring them and changing them.
module Cricket
  module CurveTools
    module_function

    # Curve from a run of parameters: the block gives [u, v] or [u, v, w] on the plane.
    def trace(plane, count, closed: false, smooth: true)
      n = closed ? count : count + 1
      Curve.new(Array.new(n) { |i| plane.point(*yield(i / count.to_f)) }, closed: closed, smooth: smooth)
    end

    # Planes that stand upright on the curve: z up, x along it. Or square to it with y kept up.
    def upright_frames(curve, ts, standing)
      last = nil
      ts.map do |t|
        d = curve.tangent(t)
        side = V3::Z.cross(d)
        side = side.length < 1e-6 ? (last || Frame.from_normal(V3::O, d).x) : side.normalize
        last = side
        standing ? Frame.new(curve.at(t), side.cross(V3::Z), side) : Frame.new(curve.at(t), side, d.cross(side))
      end
    end

    # Planes along a curve; kind is one of KINDS.
    KINDS = ['least twist', 'upright', 'standing'].freeze

    def frames(curve, ts, kind)
      kind == 'least twist' ? curve.frames(ts) : upright_frames(curve, ts, kind == 'standing')
    end

    # Two curves with matching points, ready to blend. Corners of both are kept.
    def matched(a, b)
      return [a.points, b.points] if a.points.size == b.points.size && !a.closed && !b.closed

      shift = 0.0
      if a.closed && b.closed
        b = b.reverse if a.normal.dot(b.normal).negative?
        start = b.centre + ((a.points.first - a.centre) * (b.length / a.length))
        if a.points.size == b.points.size
          k = b.points.each_index.min_by { |i| b.points[i].distance(start) }
          return [a.points, b.points.rotate(k)]
        end
        shift = b.closest(start)[0]
        near = b.lengths.min_by { |l| ((l / b.length) - shift).abs } / b.length
        shift = near if (near - shift).abs < 0.5 / b.points.size
      end
      own = ->(c, off) { [c, c.lengths.map { |l| l == c.length && c.closed ? 0.0 : (off.zero? ? l / c.length : ((l / c.length) - off) % 1.0) }.uniq] }
      ts = a.closed && b.closed ? [0.0] : [0.0, 1.0]
      [own.(a, 0.0), own.(b, shift)].sort_by { |c, us| [c.smooth ? 1 : 0, us.size] }.each do |c, us|
        gap = c.smooth ? 0.3 / us.size : 1e-6
        ts = (ts + us.reject { |u| ts.any? { |t| (t - u).abs < gap } || (a.closed && b.closed && 1 - u < gap) }).sort
      end
      [ts.map { |t| a.closed && t == 1 ? a.points.first : a.at(t) }, ts.map { |t| b.at(b.closed ? t + shift : t) }]
    end

    # Hanging chain from a to b. Give the sag (greatest drop below the straight line) or the length.
    def catenary(a, b, sag, length, count, up)
      s = up ? -1.0 : 1.0
      flat = V3.new(b.x - a.x, b.y - a.y, 0)
      h = flat.length
      v = (b.z - a.z) * s # work with the chain hanging down, mirror for an arch
      chord = a.distance(b)
      raise CricketError, 'The two ends must not be above each other' if h < 1e-6

      dir = flat.normalize
      if length.positive?
        raise CricketError, "The length must be more than #{chord.round(1)} mm, the distance between the ends" if length <= chord * (1 + 1e-9)

        want = Math.sqrt((length * length) - (v * v)) / h
        u = bisect(1e-6, 60.0) { |q| Math.sinh(q) / q > want }
      else
        return Curve.new([a, b]) if sag <= 0

        u = bisect(1e-6, 60.0) { |q| chain_sag(h, v, q) > sag }
      end
      k = h / (2 * u)
      x0 = chain_shift(h, v, k)
      z0 = k * Math.cosh(x0 / k)
      pts = Array.new(count + 1) do |i|
        x = h * i / count.to_f
        a + (dir * x) + V3.new(0, 0, s * ((k * Math.cosh((x - x0) / k)) - z0))
      end
      pts[-1] = b
      Curve.new(pts, smooth: true)
    end

    # Lowest point of the chain, measured from the first end.
    def chain_shift(h, v, k) = (h / 2) - (k * Math.asinh(v / (2 * k * Math.sinh(h / (2 * k)))))

    def chain_sag(h, v, u)
      k = h / (2 * u)
      x0 = chain_shift(h, v, k)
      x = (x0 + (k * Math.asinh(v / h))).clamp(0, h) # where the chain runs parallel to the straight line
      ((v / h) * x) - (k * (Math.cosh((x - x0) / k) - Math.cosh(x0 / k)))
    end

    def bisect(low, high)
      80.times do
        mid = (low + high) / 2
        yield(mid) ? high = mid : low = mid
      end
      (low + high) / 2
    end

    # Lines that follow a noise field from each start. With a spacing, a line ends where it would
    # come too close to one drawn earlier.
    def flow_lines(starts, field, steps, step, spacing, boundary, both)
      taken = spacing.positive? ? PointHash.new(spacing) : nil
      starts.each_with_index.filter_map do |start, id|
        free = lambda do |p|
          (!boundary || boundary.contains?(p)) && !taken&.near(p) { |other| other != id }
        end
        next unless free.(start)

        run = lambda do |sign, n|
          p = start
          pts = []
          n.times do
            d = field.(p)
            mid = field.(p + (d * (sign * step / 2.0))) # midpoint rule keeps the loops closed
            p += mid * (sign * step)
            break unless free.(p)

            pts << p
          end
          pts
        end
        pts = both ? run.(-1, steps / 2).reverse + [start] + run.(1, steps - (steps / 2)) : [start] + run.(1, steps)
        next if pts.size < 3

        pts.each { |p| taken.add(p, id) } if taken
        Curve.new(pts, smooth: true)
      end
    end
  end

  # ---- drawing ---------------------------------------------------------

  node 'line', 'Line', category: 'Curves', keywords: %w[segment edge straight two points],
       doc: 'A straight line between two points.' do
    input :from, :point, default: [0, 0, 0]
    input :to, :point
    output :line, :curve
    compute { |i| Curve.new([i[:from], i[:to]]) }
  end

  node 'line_direction', 'Line from point', category: 'Curves', keywords: %w[sdl ray start direction length],
       doc: 'A straight line that starts at a point and runs in a direction for a given length.' do
    input :start, :point, default: [0, 0, 0]
    input :direction, :vector, default: [0, 0, 1]
    input :length, :number, default: 100
    output :line, :curve
    compute do |i|
      raise CricketError, 'The direction has no length' if i[:direction].zero?

      Curve.new([i[:start], i[:start] + (i[:direction].normalize * i[:length])])
    end
  end

  node 'polyline', 'Polyline', category: 'Curves', keywords: %w[connect points path outline polygon],
       doc: 'Connects points with straight lines.' do
    input :points, :point, access: :list
    input :closed, :bool, default: false
    output :curve, :curve
    compute do |i|
      pts = Curve.distinct(i[:points], i[:closed])
      raise CricketError, 'A polyline needs at least 2 different points' if pts.size < 2

      Curve.new(pts, closed: i[:closed] && pts.size > 2)
    end
  end

  node 'curve_through', 'Curve through points', category: 'Curves', keywords: %w[interpolate spline smooth fit],
       doc: 'A smooth curve that passes through every point.' do
    input :points, :point, access: :list
    input :closed, :bool, default: false
    input :samples, :int, default: 0, min: 0, max: 64, doc: 'Pieces between two points. 0 chooses enough to look smooth'
    output :curve, :curve
    compute do |i|
      c = Curve.interpolate(i[:points], closed: i[:closed], samples: i[:samples].zero? ? nil : i[:samples])
      raise CricketError, 'The curve needs at least 2 different points' if c.points.size < 2

      c
    end
  end

  node 'control_curve', 'Control point curve', category: 'Curves', keywords: %w[bezier nurbs bspline spline smooth],
       doc: 'A soft curve pulled towards its control points without touching them, except at the two ends. A higher ' \
            'degree is softer; degree 1 is a polyline.' do
    input :points, :point, access: :list
    input :degree, :int, default: 3, min: 1, max: 7
    input :closed, :bool, default: false
    input :samples, :int, default: 8, min: 1, max: 64, doc: 'Pieces for each control point'
    output :curve, :curve
    compute do |i|
      c = Curve.control(i[:points], degree: i[:degree], closed: i[:closed], samples: i[:samples])
      raise CricketError, 'The curve needs at least 2 different points' if c.points.size < 2

      c
    end
  end

  node 'circle', 'Circle', category: 'Curves', keywords: %w[round ring radius],
       doc: 'A circle on a plane. It starts at the plane\'s x axis and runs anticlockwise.' do
    input :plane, :plane, default: GROUND
    input :radius, :number, default: 100
    input :segments, :int, default: 48, min: 3, max: 720
    output :curve, :curve
    compute { |i| Curve.circle(i[:plane], i[:radius], i[:segments]) }
  end

  node 'arc', 'Arc', category: 'Curves', keywords: %w[radius angle part circle],
       doc: 'Part of a circle, from one angle to another. 0 degrees is the plane\'s x axis; angles run anticlockwise.' do
    input :plane, :plane, default: GROUND
    input :radius, :number, default: 100
    input :start_angle, :number, default: 0
    input :end_angle, :number, default: 90
    input :segments, :int, default: 0, min: 0, max: 720, doc: '0 chooses a sensible number'
    output :curve, :curve
    compute do |i|
      raise CricketError, 'The start and end angle are the same' if (i[:end_angle] - i[:start_angle]).abs < 1e-9
      raise CricketError, 'An arc can go round 10 times at most' if (i[:end_angle] - i[:start_angle]).abs > 3600

      Curve.arc(i[:plane], i[:radius], i[:start_angle], i[:end_angle], i[:segments].zero? ? nil : i[:segments])
    end
  end

  node 'arc_3_points', 'Arc through 3 points', category: 'Curves', keywords: %w[circle start middle end arch],
       doc: 'An arc that starts at one point, passes through another and ends at the third.' do
    input :start, :point
    input :through, :point
    input :end, :point
    input :segments, :int, default: 0, min: 0, max: 720, doc: '0 chooses a sensible number'
    output :curve, :curve
    output :centre, :point
    output :radius, :number
    compute do |i|
      a, b, c = i.values_at(:start, :through, :end)
      ab = b - a
      ac = c - a
      n = ab.cross(ac)
      raise CricketError, 'The three points are on one line' if n.length < 1e-9 * [ac.length2, 1].max

      o = a + (((n.cross(ab) * ac.length2) + (ac.cross(n) * ab.length2)) / (2 * n.length2))
      f = Frame.new(o, a - o, n.cross(a - o))
      l = f.local(c)
      e = Math.atan2(l.y, l.x) * 180 / Math::PI
      { curve: Curve.arc(f, (a - o).length, 0, e % 360, i[:segments].zero? ? nil : i[:segments]), centre: o, radius: (a - o).length }
    end
  end

  node 'ellipse', 'Ellipse', category: 'Curves', keywords: %w[oval round],
       doc: 'An ellipse on a plane, with a radius along x and one along y.' do
    input :plane, :plane, default: GROUND
    input :radius_x, :number, default: 200
    input :radius_y, :number, default: 100
    input :segments, :int, default: 48, min: 3, max: 720
    output :curve, :curve
    compute { |i| Curve.ellipse(i[:plane], i[:radius_x], i[:radius_y], i[:segments]) }
  end

  node 'rectangle', 'Rectangle', category: 'Curves', keywords: %w[square box rounded corners frame],
       doc: 'A rectangle on a plane, with rounded corners if you like.' do
    input :plane, :plane, default: GROUND
    input :width, :number, default: 200, doc: 'Along the plane\'s x axis'
    input :height, :number, default: 100, doc: 'Along the plane\'s y axis'
    input :corner_radius, :number, default: 0, min: 0
    input :centred, :bool, default: true, doc: 'Off: the plane origin is the bottom left corner'
    output :curve, :curve
    compute do |i|
      w = i[:width]
      h = i[:height]
      raise CricketError, 'Width and height must be more than 0' unless w.positive? && h.positive?

      x, y = i[:centred] ? [-w / 2.0, -h / 2.0] : [0, 0]
      pts = [[x, y], [x + w, y], [x + w, y + h], [x, y + h]].map { |p| i[:plane].point(*p) }
      Curve.new(pts, closed: true).fillet(i[:corner_radius])
    end
  end

  node 'polygon', 'Polygon', category: 'Curves', keywords: %w[hexagon triangle regular sides octagon],
       doc: 'A shape with equal sides on a plane. The first corner is on the x axis unless you turn it.' do
    input :plane, :plane, default: GROUND
    input :radius, :number, default: 100
    input :sides, :int, default: 6, min: 3, max: 360
    input :measure, :text, default: 'corners', options: %w[corners sides], doc: 'Radius measured to the corners, or to the middle of the sides'
    input :rotation, :number, default: 0
    input :corner_radius, :number, default: 0, min: 0
    output :curve, :curve
    compute do |i|
      r = i[:measure] == 'sides' ? i[:radius] / Math.cos(Math::PI / i[:sides]) : i[:radius]
      raise CricketError, 'The radius must be more than 0' unless r.positive?

      a0 = i[:rotation] * Math::PI / 180
      CurveTools.trace(i[:plane], i[:sides], closed: true, smooth: false) { |t| a = a0 + (t * 2 * Math::PI); [r * Math.cos(a), r * Math.sin(a)] }
                .fillet(i[:corner_radius])
    end
  end

  node 'star', 'Star', category: 'Curves', keywords: %w[points spikes gear burst],
       doc: 'A star on a plane. The first tip is on the x axis unless you turn it.' do
    input :plane, :plane, default: GROUND
    input :outer, :number, default: 100
    input :inner, :number, default: 50
    input :points, :int, default: 5, min: 2, max: 360
    input :rotation, :number, default: 0
    input :corner_radius, :number, default: 0, min: 0
    output :curve, :curve
    compute do |i|
      raise CricketError, 'Both radii must be more than 0' unless i[:outer].positive? && i[:inner].positive?

      n = i[:points] * 2
      a0 = i[:rotation] * Math::PI / 180
      pts = Array.new(n) { |k| a = a0 + (Math::PI * 2 * k / n); r = k.even? ? i[:outer] : i[:inner]; i[:plane].point(r * Math.cos(a), r * Math.sin(a)) }
      Curve.new(pts, closed: true).fillet(i[:corner_radius])
    end
  end

  node 'superellipse', 'Superellipse', category: 'Curves', keywords: %w[squircle rounded square lame soft],
       doc: 'Between an ellipse and a rectangle: power 2 is an ellipse, 4 a soft square, 1 a diamond, below 1 a star.' do
    input :plane, :plane, default: GROUND
    input :radius_x, :number, default: 100
    input :radius_y, :number, default: 100
    input :power, :number, default: 4, min: 0.2, max: 50
    input :segments, :int, default: 64, min: 8, max: 720
    output :curve, :curve
    compute do |i|
      raise CricketError, 'The radius must be more than 0' unless i[:radius_x].positive? && i[:radius_y].positive?

      p = i[:power].to_f
      CurveTools.trace(i[:plane], i[:segments], closed: true, smooth: p > 1) do |t|
        c = Math.cos(t * 2 * Math::PI)
        s = Math.sin(t * 2 * Math::PI)
        k = ((c.abs**p) + (s.abs**p))**(-1 / p) # by angle, so points do not bunch up in the corners
        [i[:radius_x] * c * k, i[:radius_y] * s * k]
      end
    end
  end

  node 'spiral', 'Spiral or helix', category: 'Curves', keywords: %w[helix spring coil screw stair winding],
       doc: 'Winds round the centre of a plane while the radius goes from Start to End and it climbs by Height. Equal ' \
            'radii make a helix; Height 0 makes a flat spiral. Negative turns wind clockwise.' do
    input :plane, :plane, default: GROUND
    input :start_radius, :number, default: 200
    input :end_radius, :number, default: 200
    input :height, :number, default: 500
    input :turns, :number, default: 3
    input :segments, :int, default: 36, min: 6, max: 360, doc: 'Pieces for each turn'
    output :curve, :curve
    compute do |i|
      raise CricketError, 'Turns must not be 0' if i[:turns].abs < 1e-6

      n = [(i[:turns].abs * i[:segments]).ceil, 2].max
      raise CricketError, 'This spiral has too many pieces. Use fewer turns or segments' if n > 50_000

      CurveTools.trace(i[:plane], n) do |t|
        a = t * i[:turns] * 2 * Math::PI
        r = i[:start_radius] + ((i[:end_radius] - i[:start_radius]) * t)
        [r * Math.cos(a), r * Math.sin(a), i[:height] * t]
      end
    end
  end

  node 'wave', 'Wave line', category: 'Curves', keywords: %w[sine zigzag triangle square ripple corrugated],
       doc: 'A wave that runs from one point to another, swinging in the given direction.' do
    input :from, :point, default: [0, 0, 0]
    input :to, :point, default: [1000, 0, 0]
    input :amplitude, :number, default: 50
    input :waves, :number, default: 4, doc: 'Number of full waves'
    input :phase, :number, default: 0, doc: 'Shifts the wave along, in degrees'
    input :direction, :vector, default: [0, 0, 1]
    input :shape, :text, default: 'sine', options: %w[sine triangle square]
    input :segments, :int, default: 16, min: 4, max: 128, doc: 'Pieces for each wave of a sine'
    output :curve, :curve
    compute do |i|
      a = i[:from]
      b = i[:to]
      raise CricketError, 'The two points are the same' if a.near?(b, 1e-9)

      d = i[:direction].zero? ? V3::Z : i[:direction].normalize
      ph = i[:phase] / 360.0
      n = i[:waves].abs
      raise CricketError, 'This wave has too many pieces' if n * i[:segments] > 50_000

      if i[:shape] == 'sine'
        c = [(n * i[:segments]).ceil, 1].max
        next Curve.new(Array.new(c + 1) { |k| t = k / c.to_f; a.lerp(b, t) + (d * (i[:amplitude] * Math.sin(2 * Math::PI * ((t * n) + ph)))) }, smooth: true)
      end
      next Curve.new([a, b]) if n.zero?

      pts = []
      if i[:shape] == 'triangle'
        f = ->(w) { q = (w + 0.25) % 1.0; q < 0.5 ? (4 * q) - 1 : 3 - (4 * q) }
        ks = [0.0, 1.0]
        k = ((ph - 0.25) * 2).ceil
        while (t = ((k / 2.0) + 0.25 - ph) / n) < 1
          ks << t if t.positive?
          k += 1
        end
        ks.uniq.sort.each { |t| pts << (a.lerp(b, t) + (d * (i[:amplitude] * f.((t * n) + ph)))) }
      else
        level = ->(w) { (w % 1.0) < 0.5 - 1e-9 || (w % 1.0) > 1 - 1e-9 ? 1 : -1 }
        s = level.(ph)
        pts << (a + (d * (i[:amplitude] * s)))
        k = (ph * 2).floor + 1
        while (t = ((k / 2.0) - ph) / n) < 1 - 1e-9
          pts << (a.lerp(b, t) + (d * (i[:amplitude] * s)))
          s = -s
          pts << (a.lerp(b, t) + (d * (i[:amplitude] * s)))
          k += 1
        end
        pts << (b + (d * (i[:amplitude] * s)))
      end
      Curve.new(Curve.distinct(pts))
    end
  end

  node 'formula_curve', 'Formula curve', category: 'Curves', keywords: %w[parametric equation lissajous rose mathematical],
       doc: 'Draws x(t), y(t), z(t) on a plane while t runs from Start to End. Angles in formulas are in degrees, so ' \
            't from 0 to 360 is one full turn. a, b and c are numbers you can connect.' do
    input :x, :text, default: '300 * cos(t)', wire: false
    input :y, :text, default: '300 * sin(t)', wire: false
    input :z, :text, default: '50 * sin(6 * t)', wire: false
    input :start, :number, default: 0
    input :end, :number, default: 360
    input :count, :int, default: 120, min: 2, max: 20_000, doc: 'Number of pieces'
    input :closed, :bool, default: false, doc: 'Join the end to the start. The point at End is then left out'
    input :smooth, :bool, default: true, wire: false
    input :a, :number, default: 1
    input :b, :number, default: 1
    input :c, :number, default: 1
    input :plane, :plane, default: GROUND
    output :curve, :curve
    compute do |i|
      fs = %i[x y z].map { |k| Expression.parse(i[k]) }
      vars = { 'a' => i[:a], 'b' => i[:b], 'c' => i[:c] }
      CurveTools.trace(i[:plane], i[:count], closed: i[:closed], smooth: i[:smooth]) do |t|
        vars['t'] = i[:start] + ((i[:end] - i[:start]) * t)
        fs.map do |f|
          v = f.call(vars)
          raise CricketError, 'X, Y and Z must each give a number, not yes or no' unless v.is_a?(Numeric)

          v
        end
      end
    end
  end

  node 'torus_knot', 'Knot', category: 'Curves', keywords: %w[torus loop trefoil closed sculpture],
       doc: 'A closed curve that winds P times round the middle and Q times round the ring. 2 and 3 give the classic ' \
            'trefoil. P and Q should have no common divisor.' do
    input :plane, :plane, default: GROUND
    input :radius, :number, default: 300
    input :ring_radius, :number, default: 120
    input :p, :int, default: 2, min: 1, max: 60
    input :q, :int, default: 3, min: 0, max: 60
    input :segments, :int, default: 200, min: 12, max: 5000
    output :curve, :curve
    compute do |i|
      g = i[:p].gcd(i[:q])
      g = i[:p] if i[:q].zero?
      CurveTools.trace(i[:plane], i[:segments], closed: true) do |t|
        a = t * 2 * Math::PI / g
        r = i[:radius] + (i[:ring_radius] * Math.cos(i[:q] * a))
        [r * Math.cos(i[:p] * a), r * Math.sin(i[:p] * a), i[:ring_radius] * Math.sin(i[:q] * a)]
      end
    end
  end

  node 'catenary', 'Hanging chain', category: 'Curves', keywords: %w[catenary cable arch sag rope gaudi],
       doc: 'The shape of a chain hanging between two points, or a pure compression arch when turned upwards. Set the ' \
            'sag (greatest distance from the straight line, measured upright) or, if not 0, the length.' do
    input :from, :point, default: [0, 0, 0]
    input :to, :point, default: [1000, 0, 0]
    input :sag, :number, default: 300, min: 0
    input :length, :number, default: 0, min: 0, doc: 'Length of the chain. 0 uses the sag instead'
    input :arch, :bool, default: false, doc: 'Turn it upwards'
    input :segments, :int, default: 24, min: 2, max: 720
    output :curve, :curve
    output :length, :number
    compute do |i|
      c = CurveTools.catenary(i[:from], i[:to], i[:sag], i[:length], i[:segments], i[:arch])
      { curve: c, length: c.length }
    end
  end

  node 'phyllotaxis', 'Sunflower points', category: 'Curves', keywords: %w[phyllotaxis fibonacci seeds golden spiral flower],
       doc: 'Points arranged like the seeds of a sunflower, from the middle outwards, with planes turned to match. Dome ' \
            'makes them drop towards the edge.' do
    input :plane, :plane, default: GROUND
    input :count, :int, default: 200, min: 0, max: 100_000
    input :spacing, :number, default: 20, doc: 'Roughly the distance between neighbours'
    input :angle, :number, default: 137.50776, doc: 'Turn between one seed and the next'
    input :dome, :number, default: 0, doc: 'How far the outermost point drops, in mm. Negative makes a bowl'
    output :points, :point, access: :list
    output :planes, :plane, access: :list, doc: 'z follows the dome, x points outwards'
    output :radius, :number, access: :list, doc: 'Distance of each point from the middle'
    compute do |i|
      n = i[:count]
      edge = i[:spacing] * 0.5642 * Math.sqrt([n - 0.5, 1].max)
      k = edge.zero? ? 0 : i[:dome] / (edge * edge).to_f
      f = i[:plane]
      pts = []
      planes = []
      rs = []
      n.times do |s|
        r = i[:spacing] * 0.5642 * Math.sqrt(s + 0.5) # 1/sqrt(pi): one point for each square of side `spacing`
        a = s * i[:angle] * Math::PI / 180
        c = Math.cos(a)
        d = Math.sin(a)
        pts << (p = f.point(r * c, r * d, -k * r * r))
        out = (f.x * c) + (f.y * d) - (f.z * (2 * k * r))
        planes << Frame.new(p, out, (f.y * c) - (f.x * d))
        rs << r
      end
      { points: pts, planes: planes, radius: rs }
    end
  end

  node 'flow_line', 'Flow lines', category: 'Curves', keywords: %w[noise field stream artwork contour hair curl],
       doc: 'Lines that drift along an invisible swirling current, one from each start point. With a spacing they never ' \
            'touch: a line stops when it comes too near an earlier one, and starts that are too close are skipped.' do
    input :starts, :point, access: :list
    input :steps, :int, default: 60, min: 2, max: 5000
    input :step, :number, default: 20, doc: 'Length of each step in mm'
    input :scale, :number, default: 1000, doc: 'Size of the swirls in mm'
    input :seed, :int, default: 1
    input :spacing, :number, default: 0, min: 0, doc: 'Smallest distance between lines'
    input :both_ways, :bool, default: true, doc: 'Grow from the start in both directions'
    input :flat, :bool, default: true, doc: 'Stay level'
    input :boundary, :curve, required: false, doc: 'Lines stop at this closed curve'
    output :curves, :curve, access: :list
    compute do |i|
      raise CricketError, 'Scale and Step must be more than 0' unless i[:scale].positive? && i[:step].positive?
      raise CricketError, 'The boundary must be a closed curve' if i[:boundary] && !i[:boundary].closed

      field = ->(p) { Noise.swirl(p, scale: i[:scale], seed: i[:seed], flat: i[:flat]) }
      CurveTools.flow_lines(i[:starts], field, i[:steps], i[:step], i[:spacing], i[:boundary], i[:both_ways])
    end
  end

  # ---- measuring and dividing ------------------------------------------

  node 'divide_curve', 'Divide curve', category: 'Curves', keywords: %w[points split equal segments],
       doc: 'Places points evenly along a curve, from start to end.' do
    input :curve, :curve
    input :count, :int, default: 10, min: 1, doc: 'Number of gaps: an open curve gives count + 1 points, a closed one count'
    output :points, :point, access: :list
    output :tangents, :vector, access: :list, doc: 'Direction of travel at each point'
    output :t, :number, access: :list, doc: 'Position along the curve, 0 to 1'
    compute do |i|
      ts = i[:curve].params(i[:count])
      { points: ts.map { |t| i[:curve].at(t) }, tangents: ts.map { |t| i[:curve].tangent(t) }, t: ts }
    end
  end

  node 'divide_by_length', 'Divide by length', category: 'Curves', keywords: %w[spacing distance pitch steps points],
       doc: 'Places points along a curve at a set distance. "exact" keeps the distance and leaves the rest at the end; ' \
            '"centred" shares the rest over both ends; "fit" changes the distance slightly so it comes out even.' do
    input :curve, :curve
    input :length, :number, default: 100
    input :mode, :text, default: 'exact', options: %w[exact centred fit]
    output :points, :point, access: :list
    output :tangents, :vector, access: :list
    output :t, :number, access: :list
    compute do |i|
      c = i[:curve]
      total = c.length
      raise CricketError, 'The length must be more than 0' unless i[:length].positive?
      raise CricketError, 'This makes more than 100,000 points. Use a larger length' if total / i[:length] > 100_000
      next { points: c.points.first(1), tangents: [V3::X].first(c.points.size), t: [0.0].first(c.points.size) } if total < 1e-9

      n = total / i[:length].to_f
      ts = if i[:mode] == 'fit'
             c.params([n.round, 1].max)
           else
             k = (n + 1e-9).floor
             k -= 1 if c.closed && k.positive? && (n - k) < 1e-6 # the last would land on the first
             start = i[:mode] == 'centred' && !c.closed ? (n - k) / 2 : 0
             Array.new(k + 1) { |j| [(start + j) / n, 1.0].min }
           end
      { points: ts.map { |t| c.at(t) }, tangents: ts.map { |t| c.tangent(t) }, t: ts }
    end
  end

  node 'evaluate_curve', 'Point on curve', category: 'Curves', keywords: %w[evaluate position parameter tangent],
       doc: 'The point at a position along a curve, with the direction there and a plane square to the curve. t runs from ' \
            '0 (start) to 1 (end) by length.' do
    input :curve, :curve
    input :t, :number, default: 0.5
    output :point, :point
    output :tangent, :vector
    output :plane, :plane
    compute { |i| f = i[:curve].frames([i[:t]]).first; { point: f.origin, tangent: i[:curve].tangent(i[:t]), plane: f } }
  end

  node 'frames_along', 'Planes along curve', category: 'Curves', keywords: %w[frames perpendicular perp sweep orient],
       doc: 'Evenly spaced planes on a curve. "least twist" and "upright" are square to it (z along the curve), for ' \
            'profiles and rings: the first never flips or spins, the second keeps y pointing up as far as possible. ' \
            '"standing" has z straight up and x along the curve, for posts and people.' do
    input :curve, :curve
    input :count, :int, default: 10, min: 1, doc: 'Number of gaps: an open curve gives count + 1 planes, a closed one count'
    input :kind, :text, default: 'least twist', options: CurveTools::KINDS
    input :spin, :number, default: 0, doc: 'Total extra turn from start to end, in degrees'
    output :planes, :plane, access: :list
    output :t, :number, access: :list
    compute do |i|
      ts = i[:curve].params(i[:count])
      fs = CurveTools.frames(i[:curve], ts, i[:kind])
      fs = fs.each_with_index.map { |f, k| f.spin(i[:spin] * ts[k]) } unless i[:spin].zero?
      { planes: fs, t: ts }
    end
  end

  node 'curve_info', 'Curve measurements', category: 'Measure', keywords: %w[length area centre centroid start end closed],
       doc: 'Length, area and key points of a curve. The centre is the middle of the area for a closed curve. The plane is ' \
            'the flattest fit through the curve.' do
    input :curve, :curve
    output :length, :number
    output :closed, :bool
    output :area, :number, doc: '0 for an open curve'
    output :centre, :point
    output :start, :point
    output :end, :point
    output :plane, :plane
    compute do |i|
      c = i[:curve]
      raise CricketError, 'The curve has no points' if c.points.empty?

      { length: c.length, closed: c.closed, area: c.closed ? c.area.abs : 0.0, centre: c.centre, start: c.points.first,
        end: c.closed ? c.points.first : c.points.last, plane: c.plane }
    end
  end

  node 'curve_intersections', 'Where curves cross', category: 'Curves', keywords: %w[intersect intersection crossing meet],
       doc: 'The points where two flat curves cross, in order along a. Positions along both curves are given as t, 0 to 1. ' \
            'Curves at different heights are compared as seen square to the plane.' do
    input :a, :curve
    input :b, :curve
    input :plane, :plane, required: false, doc: 'Leave empty to use the plane of the curves'
    output :points, :point, access: :list
    output :t_a, :number, access: :list
    output :t_b, :number, access: :list
    compute do |i|
      f = i[:plane] || Curve.new(i[:a].points + i[:b].points).plane
      hits = i[:a].points.size < 2 || i[:b].points.size < 2 ? [] : Intersect.curves(i[:a], i[:b], f)
      { points: hits.map(&:last), t_a: hits.map(&:first), t_b: hits.map { |h| h[1] } }
    end
  end

  # ---- changing --------------------------------------------------------

  node 'offset_curve', 'Offset curve', category: 'Curves', keywords: %w[parallel inset outset border thickness],
       doc: 'A parallel copy of a flat curve with sharp corners. Closed curves: positive is outwards, negative inwards. ' \
            'Open curves: positive is to the right of the direction of travel, seen from above. If an inset falls apart, ' \
            'Curve is the largest part and Pieces has them all.' do
    input :curve, :curve
    input :distance, :number, default: 10
    output :curve, :curve
    output :pieces, :curve, access: :list
    compute { |i| l = i[:curve].offsets(i[:distance]); { curve: l.first, pieces: l } }
  end

  node 'fillet_curve', 'Round corners', category: 'Curves', keywords: %w[fillet radius smooth soften],
       doc: 'Rounds every corner of a polyline with an arc. Where a side is too short the radius shrinks to fit.' do
    input :curve, :curve
    input :radius, :number, default: 10, min: 0
    input :step, :number, default: 10, min: 1, max: 90, doc: 'Degrees for each piece of the arcs'
    output :curve, :curve
    compute { |i| i[:curve].fillet(i[:radius], i[:step]) }
  end

  node 'join_curves', 'Join curves', category: 'Curves', keywords: %w[connect chain combine weld],
       doc: 'Joins curves whose ends touch into longer ones, turning them round where needed. Runs whose ends meet ' \
            'become closed.' do
    input :curves, :curve, access: :list
    input :tolerance, :number, default: 0.1, min: 0.0001, doc: 'Largest gap to bridge, in mm'
    output :curves, :curve, access: :list
    compute { |i| Curve.join(i[:curves], i[:tolerance]) }
  end

  node 'reverse_curve', 'Reverse curve', category: 'Curves', keywords: %w[flip direction backwards],
       doc: 'Makes a curve run the other way. A closed curve keeps its starting point.' do
    input :curve, :curve
    output :curve, :curve
    compute { |i| i[:curve].reverse }
  end

  node 'trim_curve', 'Part of a curve', category: 'Curves', keywords: %w[cut shorten sub domain section],
       doc: 'The part of a curve between two positions, 0 being the start and 1 the end. On a closed curve it may run ' \
            'past the seam, for example from 0.8 to 0.2.' do
    input :curve, :curve
    input :from, :number, default: 0
    input :to, :number, default: 0.5
    output :curve, :curve
    compute { |i| i[:curve].trim(i[:from], i[:to]) }
  end

  node 'extend', 'Extend curve', category: 'Curves', keywords: %w[longer lengthen shorten ends],
       doc: 'Makes an open curve longer at its ends, carrying straight on. Negative lengths shorten it.' do
    input :curve, :curve
    input :start, :number, default: 0, doc: 'Extra length at the start'
    input :end, :number, default: 100, doc: 'Extra length at the end'
    output :curve, :curve
    compute { |i| i[:curve].extend_ends(i[:start], i[:end]) }
  end

  node 'close_curve', 'Close curve', category: 'Curves', keywords: %w[loop join ends outline],
       doc: 'Connects the end of a curve to its start.' do
    input :curve, :curve
    output :curve, :curve
    compute do |i|
      pts = Curve.distinct(i[:curve].points, true, 0.01)
      raise CricketError, 'A closed curve needs at least 3 different points' if pts.size < 3

      Curve.new(pts, closed: true, smooth: i[:curve].smooth)
    end
  end

  node 'explode_curve', 'Curve to pieces', category: 'Curves', keywords: %w[segments points vertices edges explode],
       doc: 'The straight pieces of a curve as separate lines, and the points it is stored with.' do
    input :curve, :curve
    output :lines, :curve, access: :list
    output :points, :point, access: :list
    compute do |i|
      pts = i[:curve].points
      { lines: Array.new(i[:curve].segment_count) { |k| Curve.new([pts[k], pts[(k + 1) % pts.size]]) }, points: pts }
    end
  end

  node 'tween_curves', 'Curves in between', category: 'Curves', keywords: %w[blend morph interpolate between tween],
       doc: 'Gradually changes one curve into another, giving Count curves in order from a to b.' do
    input :a, :curve
    input :b, :curve
    input :count, :int, default: 5, min: 1
    input :include_ends, :bool, default: true, doc: 'Count includes a and b themselves'
    output :curves, :curve, access: :list
    compute do |i|
      unless [i[:a], i[:b]].all? { |c| c.points.size >= 2 && c.length.positive? }
        raise CricketError, 'Give two curves with non-zero length'
      end
      pa, pb = CurveTools.matched(i[:a], i[:b])
      n = i[:count]
      Array.new(n) do |k|
        t = i[:include_ends] ? (n == 1 ? 0.5 : k / (n - 1).to_f) : (k + 1) / (n + 1).to_f
        Curve.new(pa.zip(pb).map { |p, q| p.lerp(q, t) }, closed: i[:a].closed && i[:b].closed, smooth: i[:a].smooth || i[:b].smooth)
      end
    end
  end

  node 'project_curve', 'Flatten curve', category: 'Curves', keywords: %w[project plane drop shadow flat],
       doc: 'Drops a curve onto a plane, square to it or along a direction.' do
    input :curve, :curve
    input :plane, :plane, default: GROUND
    input :direction, :vector, required: false
    output :curve, :curve
    compute do |i|
      f = i[:plane]
      d = i[:direction] || f.z
      k = d.dot(f.z)
      raise CricketError, 'The direction runs along the plane, so it never meets it' if k.abs < 1e-9 * [d.length, 1].max

      i[:curve].with(points: i[:curve].points.map { |p| p - (d * ((p - f.origin).dot(f.z) / k)) })
    end
  end

  node 'resample', 'Redraw evenly', category: 'Curves', keywords: %w[rebuild simplify points even resample],
       doc: 'Redraws a curve with evenly spaced points. Corners of a polyline are cut unless a point lands on them.' do
    input :curve, :curve
    input :count, :int, default: 24, min: 1, doc: 'Number of pieces'
    input :smooth, :bool, required: false, doc: 'Leave empty to keep it as it is'
    output :curve, :curve
    compute { |i| c = i[:curve].resample(i[:count]); i[:smooth].nil? ? c : c.with(smooth: i[:smooth]) }
  end
end
