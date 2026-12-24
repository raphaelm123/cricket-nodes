# frozen_string_literal: true

module Cricket
  module Measuring
    UNITS = { 'mm' => 1.0, 'cm' => 10.0, 'm' => 1000.0, 'inch' => 25.4, 'foot' => 304.8 }.freeze
    POWER = { 'length' => 1, 'area' => 2, 'volume' => 3 }.freeze

    module_function

    def amount(shape, what)
      parts = shape.is_a?(Instance) ? FrameTools.bake(shape) : [shape]
      parts.sum(0.0) do |g|
        case what
        when 'length'
          raise CricketError, "#{Coerce.describe(g).capitalize} has no length. Give it a curve, or measure area or volume" unless g.is_a?(Curve)

          g.length
        when 'area'
          next (g.closed ? g.area.abs : raise(CricketError, 'An open curve has no area. Close it first')) if g.is_a?(Curve)

          Coerce.convert(g, :mesh).area
        else
          m = Coerce.convert(g, :mesh)
          raise CricketError, 'One of the shapes has gaps in its surface, so it has no volume' unless m.closed?

          m.volume.abs
        end
      end
    end

    # A number as people write it: no more decimals than asked for, and no zeros at the end.
    def tell(value, decimals = 1)
      case value
      when Float, Rational
        r = value.to_f.round(decimals)
        r == r.to_i ? r.to_i.to_s : r.to_s
      when V3 then "(#{value.to_a.map { |v| tell(v, decimals) }.join(', ')})"
      when Array then value.map { |v| tell(v, decimals) }.join(', ')
      when nil then ''
      when true then 'yes'
      when false then 'no'
      else Coerce.text(value)
      end
    end
  end

  node 'size_of', 'Size and height', category: 'Measure', keywords: %w[width depth height top bottom extent dimensions bounds tall level],
       doc: 'How wide, deep and high each thing is, and at which height it begins and ends. Bounding box measures a whole list together.' do
    input :geometry, :geometry
    input :plane, :plane, default: GROUND, doc: 'Width is measured along its x, depth along y, height along its normal'
    output :width, :number
    output :depth, :number
    output :height, :number
    output :bottom, :number, doc: 'Height of the lowest point above the plane'
    output :top, :number, doc: 'Height of the highest point above the plane'
    output :centre, :point
    compute do |i|
      pts = FrameTools.points_of([i[:geometry]]).map { |p| i[:plane].local(p) }
      raise CricketError, 'There is nothing to measure' if pts.empty?

      a, b = Mesh.bounds_of(pts)
      s = b - a
      { width: s.x, depth: s.y, height: s.z, bottom: a.z, top: b.z, centre: i[:plane].point(*a.lerp(b, 0.5).to_a) }
    end
  end

  node 'height_of', 'Height of a point', category: 'Measure', keywords: %w[level elevation above ground plane distance foot perpendicular signed z],
       doc: 'How high a point lies above a plane, negative when it is below, and the place straight under it on the plane.' do
    input :point, :point
    input :plane, :plane, default: GROUND, doc: 'The ground when left out. A sloping plane measures square to itself'
    output :height, :number
    output :foot, :point, doc: 'Straight under the point, on the plane'
    output :line, :curve, doc: 'From the foot to the point'
    compute do |i|
      l = i[:plane].local(i[:point])
      foot = i[:plane].point(l.x, l.y)
      { height: l.z, foot: foot, line: Measuring.link(foot, i[:point]) }
    end
  end

  node 'point_at_length', 'Point at a distance', category: 'Measure', keywords: %w[along curve line position length station offset from start end evaluate millimetres],
       doc: 'Points on a line or curve, so many millimetres from its start or its end. Give it a list of distances for several points. Point on curve does the same with a share from 0 to 1.' do
    input :curve, :curve
    input :distance, :number, default: 100, doc: 'In mm, measured along the curve'
    input :from, :text, default: 'start', options: %w[start end middle], doc: 'middle: forwards from halfway, or backwards when negative'
    output :point, :point
    output :tangent, :vector, doc: 'The way the curve goes there'
    output :plane, :plane, doc: 'Square to the curve'
    output :t, :number, doc: 'The place as a share, 0 to 1'
    output :left_over, :number, doc: 'What is left of the curve after this point'
    compute do |i, ctx|
      c = i[:curve]
      raise CricketError, 'The curve has no length' if c.points.size < 2 || c.length < 1e-9

      at = { 'start' => i[:distance], 'end' => c.length - i[:distance], 'middle' => (c.length / 2) + i[:distance] }.fetch(i[:from])
      if c.closed then at %= c.length
      elsif at < -1e-6 || at > c.length + 1e-6
        ctx.warn("The curve is only #{Measuring.tell(c.length)} mm long, so a point further away is put at its end")
        at = at.clamp(0.0, c.length)
      end
      t = (at / c.length).clamp(0.0, 1.0)
      f = c.frames([t]).first
      { point: f.origin, tangent: c.tangent(t), plane: f, t: t, left_over: c.length - at }
    end
  end

  node 'closest_on_curve', 'Closest point on a curve', category: 'Measure', keywords: %w[nearest distance to line perpendicular project pull parameter],
       doc: 'The place on a line or curve that is nearest to a point, how far away it is, and where along the curve it lies.' do
    input :curve, :curve
    input :point, :point
    output :closest, :point
    output :distance, :number
    output :t, :number, doc: 'The place as a share, 0 to 1'
    output :along, :number, doc: 'The place in mm from the start of the curve'
    output :line, :curve, doc: 'The shortest line from the point to the curve'
    compute do |i|
      t, p, d = i[:curve].closest(i[:point])
      { closest: p, distance: d, t: t, along: t * i[:curve].length, line: Measuring.link(i[:point], p) }
    end
  end

  node 'closest_on_shape', 'Closest point on a shape', category: 'Measure', keywords: %w[nearest distance to surface mesh solid inside outside contains pull normal],
       doc: 'The place on a solid, mesh or surface that is nearest to a point, how far away it is, and whether the point is inside a solid.' do
    input :shape, :geometry
    input :point, :point, access: :list
    output :closest, :point, access: :list
    output :distance, :number, access: :list
    output :inside, :bool, access: :list, doc: 'Only for a closed solid'
    output :normals, :vector, access: :list, doc: 'Square to the shape there'
    output :lines, :curve, access: :list, doc: 'The shortest line from each point to the shape'
    compute do |i|
      m = Measuring.mesh(i[:shape])
      raise CricketError, 'The shape is empty' if m.faces.empty?

      target = SurfaceMap::Target.new(i[:shape].is_a?(Surface) ? i[:shape] : m)
      solid = m.closed?
      found = i[:point].map { |p| target.nearest(p) }
      { closest: found.map(&:point), distance: found.each_with_index.map { |h, k| h.point.distance(i[:point][k]) }, inside: i[:point].map { |p| solid && Measuring.inside?(m, p) },
        normals: found.map(&:normal), lines: found.each_with_index.map { |h, k| Measuring.link(i[:point][k], h.point) } }
    end
  end

  node 'curve_gap', 'Distance between curves', category: 'Measure', keywords: %w[shortest nearest clearance gap proximity closest lines],
       doc: 'The shortest distance between two lines or curves, and the place on each where they come closest.' do
    input :a, :curve
    input :b, :curve
    output :distance, :number
    output :on_a, :point
    output :on_b, :point
    output :line, :curve, doc: 'From a to b. Nothing when they touch'
    compute do |i|
      a, b, d = Measuring.gap(i[:a], i[:b])
      { distance: d, on_a: a, on_b: b, line: Measuring.link(a, b) }
    end
  end

  node 'bend_radius', 'Radius of a bend', category: 'Measure', keywords: %w[curvature curve radius tightest minimum circle osculating bending],
       doc: 'How tightly a curve bends at a place, and where its tightest bend is: useful for pipes, handrails and wood that has to be bent.' do
    input :curve, :curve
    input :t, :number, default: 0.5, min: 0, max: 1, doc: 'The place, from 0 at the start to 1 at the end'
    output :radius, :number, doc: 'Radius at that place. Nothing where the curve is straight'
    output :centre, :point, doc: 'The middle of the circle that fits there'
    output :tightest, :number, doc: 'The smallest radius of the whole curve. 0 = a sharp corner'
    output :tightest_place, :point
    compute do |i|
      c = i[:curve]
      raise CricketError, 'The curve has no length' if c.points.size < 2 || c.length < 1e-9

      d = 1.0 / [c.segment_count, 100].max
      m = c.closed ? i[:t] : i[:t].clamp(d, 1 - d)
      r = Measuring.circle(c.at(m - d), c.at(m), c.at(m + d))
      r = nil if r && r[0] > c.length * 1e5
      low = Measuring.tightest(c)
      { radius: r && r[0], centre: r && r[1], tightest: low && low[0], tightest_place: low && low[1] }
    end
  end

  node 'curve_pieces', 'Sides and corners', category: 'Measure', keywords: %w[segments lengths angles polyline edges corner mitre directions],
       doc: 'The length of every straight piece of an outline or polyline, and the angle at every corner, for cutting and mitres.' do
    input :curve, :curve
    output :lengths, :number, access: :list
    output :middles, :point, access: :list, doc: 'The middle of each piece'
    output :directions, :vector, access: :list
    output :corners, :point, access: :list
    output :angles, :number, access: :list, doc: 'Between the two pieces at each corner. 180 = straight on'
    compute do |i|
      c = i[:curve].clean
      pts = c.closed ? c.points + [c.points[0]] : c.points
      pieces = pts.each_cons(2).to_a
      ways = pieces.map { |a, b| (b - a).normalize }
      pairs = c.closed ? pieces.each_index.map { |k| [k - 1, k] } : (1...pieces.size).map { |k| [k - 1, k] }
      { lengths: pieces.map { |a, b| a.distance(b) }, middles: pieces.map { |a, b| a.lerp(b, 0.5) }, directions: ways, corners: pairs.map { |_, k| pieces[k][0] },
        angles: pairs.map { |j, k| 180 - (Math.atan2(ways[j].cross(ways[k]).length, ways[j].dot(ways[k])) * 180 / Math::PI) } }
    end
  end

  node 'slope_of', 'Slope', category: 'Measure', keywords: %w[steepness pitch gradient incline angle horizontal percent ratio ramp roof fall],
       doc: 'How steep a line, vector, plane or face is, in degrees, in percent, and as 1 in so many. Lines that go down are negative.' do
    input :of, :any, doc: 'A line, vector, plane or flat shape. For a curve: from its start to its end'
    output :degrees, :number, doc: '0 = level, 90 = upright'
    output :percent, :number, doc: '45 degrees is 100 %. Nothing when it stands upright'
    output :one_in, :number, doc: '20 means 1 up for every 20 along. Nothing when it is level'
    output :direction, :vector, doc: 'The way it goes; for a plane or face the steepest way up'
    compute do |i|
      deg, way = Measuring.slope(i[:of])
      steep = deg.abs < 89.999 ? Math.tan(deg * Math::PI / 180) : nil
      { degrees: deg, percent: steep && steep * 100, one_in: steep.nil? ? 0.0 : (steep.abs > 1e-9 ? 1 / steep.abs : nil), direction: way }
    end
  end

  node 'line_hits', 'Where a line meets a shape', category: 'Measure', keywords: %w[intersect intersection ray shoot pierce plane mesh solid surface curve section crossing],
       doc: 'The points where lines or curves go through a solid, surface or plane, in order along the line, with their distance from its start.' do
    input :line, :curve
    input :shape, :geometry, required: false
    input :plane, :plane, required: false, doc: 'Instead of a shape, or as well'
    input :longer, :bool, default: false, doc: 'Also look past both ends of a straight line'
    output :points, :point, access: :list
    output :distances, :number, access: :list, doc: 'From the start of the line, in mm along it'
    output :meets, :bool, doc: 'Is there at least one?'
    compute do |i|
      raise CricketError, 'Connect a shape or a plane' if i[:shape].nil? && i[:plane].nil?

      c = i[:line]
      m = i[:shape] && Measuring.mesh(i[:shape])
      pts = c.closed ? c.points + [c.points[0]] : c.points
      raise CricketError, 'The line has no length' if pts.size < 2 || c.length < 1e-9
      raise CricketError, 'This is too much to compare at once. Use a simpler shape or curve' if m && m.faces.size * pts.size > Measuring::MOST

      before = 0.0
      found = pts.each_cons(2).flat_map do |a, b|
        l = a.distance(b)
        next [] if l < 1e-9

        way = (b - a) / l
        low, high = i[:longer] && pts.size == 2 ? [-Float::INFINITY, Float::INFINITY] : [0.0, l]
        at = m ? Measuring.hits(m, a, way, low, high) : []
        if i[:plane]
          down = way.dot(i[:plane].z)
          t = down.abs < 1e-12 ? nil : (i[:plane].origin - a).dot(i[:plane].z) / down
          at << t if t && t >= low - 1e-9 && t <= high + 1e-9
        end
        out = at.map { |t| [before + t, a + (way * t)] }
        before += l
        out
      end
      found = found.sort_by(&:first).chunk_while { |x, y| y[0] - x[0] < 1e-6 }.map(&:first)
      { points: found.map(&:last), distances: found.map(&:first), meets: found.any? }
    end
  end

  node 'quantity', 'How much of it', category: 'Measure', keywords: %w[total length area volume weight mass count quantity takeoff material litres kg metres square cubic],
       doc: 'Adds up the length, area, volume or weight of everything connected, in the unit you want, and says it in words.' do
    input :geometry, :geometry, access: :tree
    input :what, :text, default: 'area', options: %w[length area volume weight count]
    input :unit, :text, default: 'm', options: Measuring::UNITS.keys, doc: 'm gives metres, square metres or cubic metres'
    input :density, :number, default: 7850, min: 0, doc: 'For the weight, in kg per m3. Steel 7850, aluminium 2700, concrete 2400, glass 2500, oak 700, plywood 600'
    output :total, :number, doc: 'Weight is in kg'
    output :each, :number, access: :list, doc: 'For every shape'
    output :words, :text
    compute do |i|
      list = [i[:geometry]].flatten.compact
      what = i[:what]
      size = Measuring::UNITS[i[:unit]]
      each = case what
             when 'count' then list.map { 1 }
             when 'weight' then list.map { |g| Measuring.amount(g, 'volume') / 1e9 * i[:density] }
             else list.map { |g| Measuring.amount(g, what) / (size**Measuring::POWER[what]) }
             end
      total = each.sum
      unit = { 'count' => '', 'weight' => 'kg', 'length' => i[:unit], 'area' => "#{i[:unit]}²", 'volume' => "#{i[:unit]}³" }[what]
      { total: total, each: each, words: "#{what.capitalize}: #{Measuring.tell(total, total.abs < 10 ? 3 : 1)} #{unit}".strip }
    end
  end

  node 'text_with_numbers', 'Text with numbers', category: 'Measure', keywords: %w[format string concatenate join label write round decimals show],
       doc: 'Puts numbers and other values into a sentence: "Height: {a} mm" becomes "Height: 1250 mm". For labels, names and panels.' do
    input :text, :text, default: '{a} mm', doc: 'Write {a}, {b}, {c} or {d} where a value belongs'
    %i[a b c d].each { |k| input k, :any, required: false }
    input :decimals, :int, default: 1, min: 0, max: 9
    output :text, :text
    compute { |i| i[:text].gsub(/\{([abcd])\}/) { Measuring.tell(i[Regexp.last_match(1).to_sym], i[:decimals]) } }
  end
end
