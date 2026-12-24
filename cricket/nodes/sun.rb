# frozen_string_literal: true

require_relative '../geom/sun'
require_relative 'mesh_finish'

# Sun studies: where the sun stands, how long it shines on faces and the shadow it throws.
module Cricket
  module SunNodes
    CLOCK = 'Hour on the clock, 13.5 is half past one'

    module_function

    # The inputs that say where on earth, shared by the nodes below.
    def ask_place(node)
      node.input :latitude, :number, default: 52.4, min: -90, max: 90, doc: 'Degrees. North is positive, south negative'
      node.input :longitude, :number, default: 4.9, min: -180, max: 180, doc: 'Degrees. East is positive, west negative'
      node.input :time_zone, :number, default: 1, min: -12, max: 14, doc: 'Hours that the clock is ahead of UTC in winter: 0 London, 1 Paris, -5 New York'
      node.input :daylight_saving, :bool, default: false, label: 'Summer time', doc: 'Turn on when the hours are in summer time, one hour later'
      node.input :north, :number, default: 0, min: -360, max: 360, doc: 'Degrees that north is turned from the green axis (+Y), anticlockwise seen from above'
    end

    def place(i, ctx)
      off = (i[:time_zone] - (i[:longitude] / 15.0)).abs
      if [off, 24 - off].min > 3.5
        ctx.warn("Time zone #{Coerce.text(i[:time_zone])} does not fit longitude #{Coerce.text(i[:longitude])}: noon on the clock is far from noon by the sun")
      end
      Sun::Place.new(i[:latitude].to_f, i[:longitude].to_f, i[:time_zone] + (i[:daylight_saving] ? 1.0 : 0.0), i[:north].to_f)
    end

    # Day number of a date. A day past the end of a month becomes the last one, so that sliders can move freely.
    def date(month, day, ctx)
      last = Sun::LENGTHS[month - 1]
      ctx.warn("#{Sun::MONTHS[month - 1]} has #{last} days, so the #{last}th is used") if day > last
      Sun.julian(Sun::YEAR, month, [day, last].min)
    end

    def whole(list, range, what)
      raise CricketError, "Give at least one #{what}" if list.empty?

      odd = list.find { |v| !range.cover?(v) }
      raise CricketError, "#{what.capitalize} must be from #{range.min} to #{range.max}, not #{odd}" if odd
      list.uniq
    end

    # Altitude and azimuth to a point on the diagram.
    def spot(place, altitude, azimuth, centre, radius, flat)
      return centre + (place.direction(altitude, azimuth) * radius) unless flat

      centre + (place.direction(0, azimuth) * (radius * Math.tan((90 - altitude) * Sun::D / 2)))
    end

    # Limits of the colour steps, with as many decimals as they need.
    def numbers(list)
      gap = (list[-1] - list[0]).abs / [list.size - 1, 1].max
      digits = gap.zero? ? 2 : (1 - Math.log10(gap).floor).clamp(0, 6)
      list.map { |v| format("%.#{digits}f", v) }.then { |l| digits.positive? && l.all? { |t| t.end_with?('0') } ? l.map { |t| t.sub(/\.?0+\z/, '') } : l }
    end
  end

  node 'sun_position', 'Sun position', category: 'Analysis',
       keywords: %w[ladybug sunpath sun_vector solar daylight altitude azimuth elevation light_direction time date heliodon],
       doc: 'Where the sun stands at a place, date and hour. Give a list of hours for a whole day. Worked out for the year 2026, to about 0.02 degrees; ' \
            'the same date in another year differs by up to 0.3 degrees. Close to the horizon the air can bend the light more or less than counted on. ' \
            'The horizon is flat: no hills.' do
    SunNodes.ask_place(self)
    input :month, :int, default: 6, min: 1, max: 12
    input :day, :int, default: 21, min: 1, max: 31
    input :hour, :number, default: 12, min: 0, max: 24, doc: SunNodes::CLOCK
    output :direction, :vector, doc: 'The way the light travels, length 1. For Shadow on the ground'
    output :to_sun, :vector, doc: 'Towards the sun, length 1'
    output :altitude, :number, doc: 'Degrees above the horizon. Negative at night'
    output :azimuth, :number, doc: 'Compass direction of the sun in degrees: 0 north, 90 east, 180 south, 270 west'
    output :up, :bool, doc: 'Whether the middle of the sun is above the horizon'
    output :sunrise, :number, doc: 'Hour when the upper edge appears that day. Nothing when the sun stays up or down'
    output :sunset, :number, doc: 'Hour when the upper edge disappears'
    compute do |i, ctx|
      place = SunNodes.place(i, ctx)
      day = SunNodes.date(i[:month], i[:day], ctx)
      altitude, azimuth = Sun.position(place, day, i[:hour])
      to = place.direction(altitude, azimuth)
      rise, set = Sun.rise_and_set(place, day)
      { direction: -to, to_sun: to, altitude: altitude, azimuth: azimuth, up: altitude.positive?, sunrise: rise, sunset: set }
    end
  end

  node 'sun_path', 'Sun path', category: 'Analysis',
       keywords: %w[ladybug sunpath sun_diagram solar_chart analemma solstice equinox compass dome stereographic],
       doc: 'The paths of the sun as lines on a dome over your design: across the day at the solstices, the equinox and the months between, and the loop that each hour ' \
            'makes through the year. With a compass on the ground. Wire Label planes and Labels into Label as lines.' do
    SunNodes.ask_place(self)
    input :centre, :point, default: [0, 0, 0]
    input :radius, :number, default: 10_000, min: 0.001, doc: 'In mm'
    input :projection, :text, default: 'dome', options: %w[dome flat], doc: 'flat draws it on the ground as a round chart, with the middle straight up (stereographic)'
    output :seasons, :curve, access: :list, doc: 'Path on 21 December, 21 March and 21 June. The path in September is nearly that of March'
    output :months, :curve, access: :list, doc: 'Path on the 21st of January, February, April and May. The other months nearly repeat these'
    output :hours, :curve, access: :list, label: 'Hour loops', doc: 'Where the sun stands at every whole hour of the clock, through the year'
    output :compass, :curve, access: :list, doc: 'The horizon, with a mark every 10 degrees'
    output :label_planes, :plane, access: :list
    output :labels, :text, access: :list, doc: 'N, E, S, W and the hours'
    compute do |i, ctx|
      place = SunNodes.place(i, ctx)
      flat = i[:projection] == 'flat'
      centre = i[:centre]
      r = i[:radius].to_f
      draw = lambda do |pieces|
        pieces.map { |at, closed| Curve.new(at.map { |altitude, azimuth| SunNodes.spot(place, altitude, azimuth, centre, r, flat) }, closed: closed, smooth: true) }
      end
      paths = [12, 3, 6, 1, 2, 4, 5].to_h { |m| [m, draw.(Sun.day_path(place, Sun.julian(Sun::YEAR, m, 21)))] }
      mark = ->(azimuth, far) { centre + (place.direction(0, azimuth) * (r * far)) }
      ring = Curve.new((0...120).map { |k| mark.(k * 3, 1) }, closed: true, smooth: true)
      ticks = (0...36).map { |k| Curve.new([mark.(k * 10, 1), mark.(k * 10, (k % 9).zero? ? 1.1 : (k % 3).zero? ? 1.06 : 1.03)]) }

      east = place.direction(0, 90)
      north = place.direction(0, 0)
      spots = [0, 90, 180, 270].map { |a| mark.(a, 1.2) }
      texts = %w[N E S W]
      longest = Sun.julian(Sun::YEAR, place.latitude.negative? ? 12 : 6, 21)
      24.times do |h|
        altitude, azimuth = Sun.position(place, longest, h)
        next if altitude < 1

        # On the flat chart just beyond the longest path, on the dome just outside it.
        spots << (flat ? SunNodes.spot(place, altitude, azimuth, centre, r, true) + (north * (place.latitude.negative? ? -r : r) * 0.07) : SunNodes.spot(place, altitude, azimuth, centre, r * 1.06, false))
        texts << h.to_s
      end
      { seasons: [12, 3, 6].flat_map { |m| paths[m] }, months: [1, 2, 4, 5].flat_map { |m| paths[m] },
        hours: (0..23).flat_map { |h| draw.(Sun.hour_path(place, h)) }, compass: [ring, *ticks],
        label_planes: spots.map { |p| Frame.new(p, east, north) }, labels: texts }
    end
  end

  node 'sun_hours', 'Sun hours', category: 'Analysis',
       keywords: %w[ladybug direct_sun sunlight insolation exposure shading overshadowing daylight solar_access right_to_light analysis],
       doc: 'How many hours of direct sun each face of a mesh gets on a day, with the shade of the mesh itself and of obstacles. Colour the mesh with Colour faces. ' \
            'It counts a clear sky and direct sun only: no clouds, no light from the sky or reflected by walls, and it says nothing about heat or energy. ' \
            'Each face is judged at its middle, so use small faces. 2000 faces, 60 moments and 5000 triangles take a few seconds; it stops after 15.' do
    input :mesh, :mesh, required: false, doc: 'What the sun shines on, for example the ground divided into small faces. Sun counts on the outside of the faces'
    input :points, :point, access: :list, default: [], doc: 'Instead of a mesh: places to look at'
    input :normals, :vector, access: :list, default: [], doc: 'Which way each point looks. One for all, or one each. Left out: up'
    input :obstacles, :mesh, access: :list, default: [], doc: 'Everything else that gives shade: buildings, trees, canopies'
    SunNodes.ask_place(self)
    input :months, :int, access: :list, default: [3], doc: 'One or more months. With several dates, the result is the average for one day'
    input :days, :int, access: :list, default: [21], doc: 'One or more days of each month'
    input :from, :number, default: 0, min: 0, max: 24, label: 'From hour', doc: SunNodes::CLOCK
    input :to, :number, default: 24, min: 0, max: 24, label: 'To hour'
    input :step, :number, default: 30, min: 1, max: 240, doc: 'Minutes between two looks at the sun. Smaller is more exact and slower'
    input :lowest, :number, default: 0, min: 0, max: 89, label: 'Lowest sun', doc: 'Leaves out the sun below this many degrees, for hills or a town on the horizon'
    input :both_sides, :bool, default: false, doc: 'For open sheets: also counts sun on the back of the faces'
    output :hours, :number, access: :list, doc: 'Hours of direct sun a day, for each face or point'
    output :share, :number, access: :list, doc: 'The same from 0 to 1, where 1 is all the time that the sun is up between the hours given'
    output :points, :point, access: :list, doc: 'Where it was measured'
    output :normals, :vector, access: :list
    output :average, :number, doc: 'Average hours. For a mesh, large faces count for more'
    output :smallest, :number
    output :largest, :number
    output :possible, :number, doc: 'Hours that the sun is up'
    output :to_sun, :vector, access: :list, doc: 'Every position of the sun that was used, as a direction of length 1'
    compute do |i, ctx|
      mesh = i[:mesh]
      points = i[:points]
      raise CricketError, 'Connect a mesh, or points' if mesh.nil? && points.empty?
      raise CricketError, 'Connect a mesh or points, not both' if mesh && points.any?

      if mesh
        raise CricketError, 'The mesh is empty' if mesh.faces.empty?

        points = mesh.faces.each_index.map { |k| Sun.middle(mesh, k) }
        normals = mesh.faces.each_index.map { |k| mesh.face_normal(k) }
      else
        normals = i[:normals].empty? ? [V3::Z] : i[:normals].map(&:normalize)
        raise CricketError, 'A normal needs a length' if normals.any?(&:zero?)
        raise CricketError, "There are #{points.size} points but #{normals.size} normals" unless [1, points.size].include?(normals.size)

        normals *= points.size if normals.size == 1
      end
      place = SunNodes.place(i, ctx)
      days = SunNodes.whole(i[:months], 1..12, 'month').flat_map { |m| SunNodes.whole(i[:days], 1..31, 'day').map { |d| SunNodes.date(m, d, ctx) } }.uniq
      suns, each = Sun.moments(place, days, i[:from], i[:to], i[:step], i[:lowest])
      ctx.warn('The sun is not up in these hours') if suns.empty?
      each /= days.size
      hours = Sun::Exposure.new(points, normals, mesh, i[:obstacles], both_sides: i[:both_sides]).hours(suns, each)
      possible = suns.size * each
      if mesh && suns.any? && !i[:both_sides] && hours.all?(&:zero?) && !mesh.closed?
        ctx.warn('No face gets any sun. If the faces look the wrong way, turn on Both sides')
      end
      weights = mesh ? mesh.faces.each_index.map { |k| mesh.face_area(k) } : [1.0] * points.size
      all = weights.sum
      { hours: hours, share: hours.map { |h| possible.zero? ? 0.0 : h / possible }, points: points, normals: normals,
        average: all.zero? ? 0.0 : hours.zip(weights).sum { |h, w| h * w } / all, smallest: hours.min, largest: hours.max, possible: possible, to_sun: suns }
    end
  end

  node 'shadow', 'Shadow on the ground', category: 'Analysis',
       keywords: %w[ladybug sun_shadow cast_shadow shadow_study shade silhouette overshadowing project outline],
       doc: 'The shadow that shapes throw on a flat plane, as one flat mesh and as joined outlines. Wire Direction of Sun position into Light; a list of hours gives a list ' \
            'of shadows. The ground under a shape counts as shadow. What lies below the plane is left out. Shadows on other shapes are not drawn.' do
    input :meshes, :mesh, access: :list, doc: 'What throws the shadow'
    input :light, :vector, default: [1, 1, -1], doc: 'The way the light travels. Direction of Sun position'
    input :plane, :plane, default: GROUND
    input :lift, :number, default: 10, min: 0, doc: 'Raises the shadow this many mm, so that it shows on top of a ground face'
    output :mesh, :mesh, doc: 'The shadow as flat faces'
    output :outlines, :curve, access: :list, doc: 'Largest first'
    output :holes, :curve, access: :grid, doc: 'Places in the sun inside each outline. A row may be empty'
    output :area, :number, doc: 'Square metres'
    compute do |i, ctx|
      raise CricketError, 'There is nothing to throw a shadow' if i[:meshes].all? { |m| m.faces.empty? }
      raise CricketError, 'The light needs a direction' if i[:light].zero?

      light = i[:light].normalize
      plane = i[:plane]
      if light.dot(plane.z) > -1e-3
        ctx.warn('The sun is down or right on the horizon, so there is no shadow')
        next { mesh: nil, outlines: [], holes: [], area: 0.0 }
      end
      parts = Sun.shadow(i[:meshes], light, plane)
      ctx.warn('Nothing stands above the plane, so there is no shadow') if parts.empty?
      up = ->(l) { l.map { |x, y| plane.point(x, y, i[:lift]) } }
      verts = []
      faces = []
      holes = {}
      add = ->(l) { verts.concat(up.(l)) && ((verts.size - l.size)...verts.size).to_a }
      parts.each do |outer, inner|
        holes[faces.size] = inner.map(&add) if inner.any?
        faces << add.(outer)
      end
      { mesh: parts.empty? ? nil : Mesh.new(verts, faces, holes: holes), outlines: parts.map { |o, _| Curve.new(up.(o), closed: true) },
        holes: parts.map { |_, hs| hs.map { |h| Curve.new(up.(h), closed: true) } },
        area: parts.sum(0.0) { |o, hs| Poly.area_2d(o).abs - hs.sum { |h| Poly.area_2d(h).abs } } / 1e6 }
    end
  end

  node 'colour_faces', 'Colour faces', category: 'Finish',
       keywords: %w[color heatmap gradient analysis legend key false_colour mesh_colours paint ladybug],
       doc: 'Colours the faces of one mesh by a number for each face, such as hours of sun, and draws a key that says what the colours mean. Faces of one colour stay ' \
            'together as one mesh, so SketchUp stays quick. For separate shapes use Colour by value.' do
    input :mesh, :mesh
    input :values, :number, access: :list, doc: 'One number for each face, in face order'
    input :low, :number, required: false, doc: 'Number at the start of the colours. Left out: the lowest value'
    input :high, :number, required: false, doc: 'Number at the end of the colours. Left out: the highest value'
    input :steps, :int, default: 10, min: 1, max: 32, doc: 'How many colours. Each one becomes a material'
    input :palette, :text, default: 'sunset', options: [*Palette::STOPS.keys, 'custom']
    input :colours, :color, access: :list, default: %w[#1f4e79 #f2efe6 #c0392b], doc: 'Two or more colours for the custom palette'
    input :reverse, :bool, default: false
    input :key_plane, :plane, required: false, doc: 'Where the key starts; it runs along x. Left out: in front of the mesh'
    input :key_width, :number, default: 0, min: 0, doc: 'In mm. 0: as wide as the mesh'
    input :unit, :text, default: '', doc: 'Written behind the last number of the key, for example hours'
    output :meshes, :mesh, access: :list, doc: 'One for each colour that occurs'
    output :key, :mesh, access: :list, doc: 'A row of coloured tiles'
    output :key_text, :curve, access: :list, doc: 'The numbers below the tiles, as lines'
    output :colours, :color, access: :list, doc: 'Colour of each face'
    compute do |i|
      mesh = i[:mesh]
      values = i[:values]
      raise CricketError, 'The mesh is empty' if mesh.faces.empty?
      raise CricketError, "The mesh has #{mesh.faces.size} faces but there are #{values.size} values" unless values.size == mesh.faces.size

      low, high = values.minmax
      low = i[:low] || low
      high = i[:high] || high
      raise CricketError, 'Low must be less than High' if low > high

      n = i[:steps]
      raise CricketError, 'Give at least one colour for the custom palette' if i[:palette] == 'custom' && i[:colours].empty?

      table = Palette.table(i[:palette], i[:colours], n)
      table = table.reverse if i[:reverse]
      step = values.map { |v| high == low ? n / 2 : ((v - low) / (high - low).to_f * n).floor.clamp(0, n - 1) }
      groups = step.each_index.group_by { |k| step[k] }.sort
      meshes = groups.map do |s, ids|
        holes = ids.each_with_index.filter_map { |f, k| [k, mesh.holes[f]] if mesh.holes[f] }.to_h
        Mesh.new(mesh.verts, ids.map { |f| mesh.faces[f] }, holes: holes, soften: mesh.soften, color: table[s]).compact
      end

      lo, hi = mesh.bounds
      wide = i[:key_width].positive? ? i[:key_width].to_f : [hi.x - lo.x, hi.y - lo.y, 1.0].max
      tile = wide / n
      tall = [tile, wide / 10].min * 0.7
      at = i[:key_plane] || Frame.new(V3.new(lo.x, lo.y - (tall * 2.5), lo.z))
      gap = tile * 0.03
      key = Array.new(n) do |k|
        a = k * tile
        Mesh.new([[a + gap, 0], [a + tile - gap, 0], [a + tile - gap, tall], [a + gap, tall]].map { |x, y| at.point(x, y) }, [[0, 1, 2, 3]], color: table[k])
      end
      texts = SunNodes.numbers(high == low ? [low] : (0..n).map { |k| low + ((high - low) * k / n.to_f) })
      every = (n / 5.0).ceil
      shown = texts.each_index.select { |k| (texts.size - 1 - k) % every == 0 }
      size = [tall * 0.45, wide / 30].min
      lines = shown.flat_map do |k|
        x = texts.size == 1 ? wide / 2 : k * tile
        text = k == texts.size - 1 && !i[:unit].empty? ? "#{texts[k]} #{i[:unit]}" : texts[k]
        Fabrication::Strokes.write(text, at.at(at.point(x, -size * 1.2)), size, true)
      end
      { meshes: meshes, key: key, key_text: lines, colours: step.map { |s| table[s] } }
    end
  end
end
