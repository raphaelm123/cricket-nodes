# frozen_string_literal: true

module Cricket
  # Where the sun stands, which faces it reaches and what shadow things throw.
  # Angles in degrees, azimuth clockwise from north, hours as a decimal number (13.5 is half past one).
  module Sun
    D = Math::PI / 180
    YEAR = 2026 # the calendar repeats closely enough: in another year (2000 to 2060) the sun is at most 0.3 degrees away
    MONTHS = %w[January February March April May June July August September October November December].freeze
    LENGTHS = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31].freeze
    MOST_MOMENTS = 3000
    MOST_CORNERS = 60_000
    LIMIT = 15.0 # seconds; the evaluator cannot stop a node half-way

    # zone: hours that the clock is ahead of UTC, summer time included.
    # north: how far north is turned from +Y, anticlockwise seen from above.
    Place = Struct.new(:latitude, :longitude, :zone, :north) do
      def direction(altitude, azimuth)
        a = (azimuth - north) * D
        flat = Math.cos(altitude * D)
        V3.new(flat * Math.sin(a), flat * Math.cos(a), Math.sin(altitude * D))
      end
    end

    module_function

    # Julian day number at 0:00 UTC of a date.
    def julian(year, month, day)
      if month < 3
        year -= 1
        month += 12
      end
      c = year / 100
      (365.25 * (year + 4716)).floor + (30.6001 * (month + 1)).floor + day + 2 - c + (c / 4) - 1524.5
    end

    # [declination in degrees, equation of time in minutes], after Meeus as NOAA uses it.
    def orbit(julian)
      t = (julian - 2_451_545) / 36_525.0
      l = (280.46646 + (t * (36_000.76983 + (0.0003032 * t)))) * D
      m = (357.52911 + (t * (35_999.05029 - (0.0001537 * t)))) * D
      e = 0.016708634 - (t * (0.000042037 + (0.0000001267 * t)))
      centre = (Math.sin(m) * (1.914602 - (t * (0.004817 + (0.000014 * t))))) + (Math.sin(2 * m) * (0.019993 - (0.000101 * t))) + (Math.sin(3 * m) * 0.000289)
      node = (125.04 - (1934.136 * t)) * D
      seen = l + ((centre - 0.00569 - (0.00478 * Math.sin(node))) * D)
      tilt = (23.439291 - (t * (0.0130042 + (t * (0.00000016 - (0.0000005036 * t))))) + (0.00256 * Math.cos(node))) * D
      y = Math.tan(tilt / 2)**2
      time = (y * Math.sin(2 * l)) - (2 * e * Math.sin(m)) + (4 * e * y * Math.sin(m) * Math.cos(2 * l)) - (0.5 * y * y * Math.sin(4 * l)) - (1.25 * e * e * Math.sin(2 * m))
      [Math.asin(Math.sin(tilt) * Math.sin(seen)) / D, 4 * time / D]
    end

    # [altitude, azimuth] without the bending of light by the air.
    def geometric(place, julian, hour)
      ut = hour - place.zone
      dec, eot = orbit(julian + (ut / 24.0))
      turn = (((ut * 60) + eot + (4 * place.longitude)) / 4 - 180) * D
      dec *= D
      lat = place.latitude * D
      east = -Math.cos(dec) * Math.sin(turn)
      north = (Math.cos(lat) * Math.sin(dec)) - (Math.sin(lat) * Math.cos(dec) * Math.cos(turn))
      up = (Math.sin(lat) * Math.sin(dec)) + (Math.cos(lat) * Math.cos(dec) * Math.cos(turn))
      [Math.atan2(up, Math.hypot(east, north)) / D, (Math.atan2(east, north) / D) % 360]
    end

    # How much higher the air makes the sun appear, for ordinary weather at sea level (NOAA).
    def refraction(altitude)
      return 0.0 if altitude > 85

      t = Math.tan(altitude * D)
      if altitude > 5 then ((58.1 / t) - (0.07 / (t**3)) + (0.000086 / (t**5))) / 3600
      elsif altitude > -0.575 then (1735 + (altitude * (-518.2 + (altitude * (103.4 + (altitude * (-12.79 + (altitude * 0.711)))))))) / 3600
      else -20.772 / t / 3600
      end
    end

    # [altitude, azimuth] as seen.
    def position(place, julian, hour)
      altitude, azimuth = geometric(place, julian, hour)
      [altitude + refraction(altitude), azimuth]
    end

    # Clock times when the upper edge of the sun comes up and goes down, as in an almanac. nil when it does not.
    def rise_and_set(place, julian)
      noon = 12 + place.zone - (place.longitude / 15.0)
      noon -= orbit(julian + ((noon - place.zone) / 24))[1] / 60
      above = ->(h) { geometric(place, julian, h)[0] > -0.833 }
      return [nil, nil] unless above.(noon)

      [-12, 12].map do |far|
        dark = noon + far
        next if above.(dark)

        light = noon
        30.times { m = (light + dark) / 2; above.(m) ? light = m : dark = m }
        light % 24
      end
    end

    # Moments spread evenly over the hours of some days, each in the middle of its step, that have the sun above `lowest`.
    # => [directions to the sun, hours each one stands for]
    def moments(place, days, from, to, step, lowest)
      raise CricketError, 'From hour must come before To hour' if to <= from

      n = ((to - from) * 60 / step.to_f - 1e-9).ceil.clamp(1, nil)
      raise CricketError, "This looks at #{n * days.size} moments. Use at most #{MOST_MOMENTS}: a longer step or fewer days" if n * days.size > MOST_MOMENTS

      each = (to - from) / n.to_f
      found = days.flat_map { |jd| (0...n).map { |k| position(place, jd, from + ((k + 0.5) * each)) } }.select { |altitude, _| altitude > lowest }
      [found.map { |altitude, azimuth| place.direction(altitude, azimuth) }, each]
    end

    # ---- the diagram of the paths --------------------------------------------

    # The parts of a round trip (0..1 and back at 0) that lie above the horizon.
    # The block gives [altitude, azimuth]; the result is a list of [list of those, closed?].
    def above(count)
      at = Array.new(count) { |i| yield(i / count.to_f) }
      return [[at, true]] if at.all? { |a,| a >= 0 }

      start = at.index { |a,| a.negative? }
      out = []
      piece = nil
      (1..count).each do |k|
        i = (start + k) % count
        was = at[i - 1][0] >= 0
        now = at[i][0] >= 0
        if was != now
          lo = (start + k - 1) / count.to_f
          hi = (start + k) / count.to_f
          25.times { m = (lo + hi) / 2; (yield(m % 1.0)[0] >= 0) == was ? lo = m : hi = m }
          edge = [0.0, yield(lo % 1.0)[1]]
          if now then piece = [edge]
          else out << [piece << edge, false]
          end
        end
        piece << at[i] if now
      end
      out
    end

    # Path over one day, from midnight to midnight by the sun.
    def day_path(place, julian, count = 96)
      noon = 12 + place.zone - (place.longitude / 15.0)
      above(count) { |t| position(place, julian, noon - 12 + (24 * t)) }
    end

    # Where the sun stands at one hour of the clock through the year.
    def hour_path(place, hour, count = 73)
      first = julian(YEAR, 1, 1)
      above(count) { |t| position(place, first + (365 * t), hour) }
    end

    # ---- direct sun on places --------------------------------------------------

    # Which places the sun reaches, for many directions. Everything is seen from the sun: the places fall into the
    # squares of a grid, and every triangle strikes out the places it covers. Places struck out are not looked at again.
    class Exposure
      # own: the mesh that the places lie on, if any.
      def initialize(points, normals, own, obstacles, both_sides: false)
        # A flat sheet gives itself no shade.
        meshes = own && !Sun.flat?(own) ? [own, *obstacles] : obstacles
        @points = points
        @normals = normals
        @both = both_sides
        @xs = []
        @ys = []
        @zs = []
        tris = meshes.flat_map { |m| take(m) }
        @a, @b, @c, @solid = tris.sort_by { |t| -t[4] }.transpose.first(4)
        @a ||= []
        lo, hi = Mesh.bounds_of(points + meshes.flat_map(&:verts))
        # A place lies just in front of its face, or its own face would shade it.
        @off = [1.0, lo.distance(hi) * 1e-4].min
      end

      # Hours of sun for each place; every direction counts for `each` hours.
      def hours(directions, each)
        late = Process.clock_gettime(Process::CLOCK_MONOTONIC) + LIMIT
        count = Array.new(@points.size, 0)
        directions.each { |s| lit(s, late).each { |i| count[i] += 1 } }
        count.map { |n| n * each }
      rescue Timeout
        raise CricketError, "This is too much work: #{@points.size} places, #{directions.size} positions of the sun and #{@a.size} triangles take more than " \
                            "#{LIMIT.round} seconds. Use larger faces, a longer step or simpler obstacles"
      end

      # Numbers of the places that the sun reaches from one direction.
      def lit(to_sun, late = Float::INFINITY)
        raise Timeout if Process.clock_gettime(Process::CLOCK_MONOTONIC) > late

        frame = Frame.from_normal(V3::O, to_sun)
        ux, uy, uz = frame.x.to_a
        vx, vy, vz = frame.y.to_a
        sx, sy, sz = frame.z.to_a
        pu = []
        pv = []
        pw = []
        ids = []
        @points.each_with_index do |p, i|
          n = @normals[i]
          facing = (n.x * sx) + (n.y * sy) + (n.z * sz)
          next unless facing > 1e-3 || (@both && facing < -1e-3)

          o = facing.positive? ? @off : -@off
          x = p.x + (n.x * o)
          y = p.y + (n.y * o)
          z = p.z + (n.z * o)
          ids << i
          pu << ((x * ux) + (y * uy) + (z * uz))
          pv << ((x * vx) + (y * vy) + (z * vz))
          pw << ((x * sx) + (y * sy) + (z * sz))
        end
        return ids if ids.empty? || @a.empty?

        u0, u1 = pu.minmax
        v0, v1 = pv.minmax
        low = pw.min
        n = Math.sqrt(ids.size / 2.0).ceil.clamp(1, 300)
        fu = n / [u1 - u0, 1e-6].max * 0.999999
        fv = n / [v1 - v0, 1e-6].max * 0.999999
        cells = Array.new(n * n)
        ids.each_index { |k| (cells[(((pv[k] - v0) * fv).to_i * n) + ((pu[k] - u0) * fu).to_i] ||= []) << k }
        left = ids.size
        dark = Array.new(left, false)

        tu = Array.new(@xs.size)
        tv = Array.new(@xs.size)
        tw = Array.new(@xs.size)
        @xs.each_with_index do |x, i|
          y = @ys[i]
          z = @zs[i]
          tu[i] = (x * ux) + (y * uy) + (z * uz)
          tv[i] = (x * vx) + (y * vy) + (z * vz)
          tw[i] = (x * sx) + (y * sy) + (z * sz)
        end
        t = -1
        total = @a.size
        while (t += 1) < total
          raise Timeout if (t & 255).zero? && Process.clock_gettime(Process::CLOCK_MONOTONIC) > late

          a = @a[t]
          b = @b[t]
          c = @c[t]
          aw = tw[a]
          bw = tw[b]
          cw = tw[c]
          next if aw <= low && bw <= low && cw <= low

          au = tu[a]
          bu = tu[b]
          cu = tu[c]
          lo = au < bu ? au : bu
          lo = cu if cu < lo
          next if lo > u1

          hi = au > bu ? au : bu
          hi = cu if cu > hi
          next if hi < u0

          av = tv[a]
          bv = tv[b]
          cv = tv[c]
          lo_v = av < bv ? av : bv
          lo_v = cv if cv < lo_v
          next if lo_v > v1

          hi_v = av > bv ? av : bv
          hi_v = cv if cv > hi_v
          next if hi_v < v0

          area = ((bu - au) * (cv - av)) - ((bv - av) * (cu - au))
          if area <= 0
            # A ray that leaves a solid does so through a side that faces the sun, so the other sides need no look.
            next if @solid[t] || area.zero?

            bu, cu = cu, bu
            bv, cv = cv, bv
            bw, cw = cw, bw
            area = -area
          end
          edge = -1e-9 * area # places on the line between two triangles must not slip through
          i0 = lo <= u0 ? 0 : ((lo - u0) * fu).to_i
          i1 = hi >= u1 ? n - 1 : ((hi - u0) * fu).to_i
          j = lo_v <= v0 ? 0 : ((lo_v - v0) * fv).to_i
          j1 = hi_v >= v1 ? n - 1 : ((hi_v - v0) * fv).to_i
          while j <= j1
            i = (j * n) + i0
            last = (j * n) + i1
            while i <= last
              if (here = cells[i])
                struck = false
                here.each do |k|
                  x = pu[k]
                  y = pv[k]
                  e = ((bu - au) * (y - av)) - ((bv - av) * (x - au))
                  next if e < edge

                  f = ((cu - bu) * (y - bv)) - ((cv - bv) * (x - bu))
                  next if f < edge

                  g = area - e - f
                  next if g < edge || ((e * cw) + (f * aw) + (g * bw)) / area <= pw[k]

                  dark[k] = struck = true
                  left -= 1
                end
                if struck
                  return [] if left.zero?

                  here.reject! { |k| dark[k] }
                  cells[i] = nil if here.empty?
                end
              end
              i += 1
            end
            j += 1
          end
        end
        ids.each_index.filter_map { |k| ids[k] unless dark[k] }
      end

      private

      Timeout = Class.new(StandardError)
      private_constant :Timeout

      # Triangles as [a, b, c, part of a solid?, size].
      def take(mesh)
        solid = mesh.closed?
        mesh = mesh.outward if solid
        o = @xs.size
        mesh.verts.each do |p|
          @xs << p.x
          @ys << p.y
          @zs << p.z
        end
        mesh.triangles.map { |a, b, c| [a + o, b + o, c + o, solid, Poly.area_vector([mesh.verts[a], mesh.verts[b], mesh.verts[c]]).length2] }
      end
    end

    def flat?(mesh)
      n = mesh.faces.each_index.sum(V3::O) { |i| Poly.area_vector(mesh.points_of(mesh.faces[i])) }
      return false if n.zero?

      n = n.normalize
      lo, hi = mesh.verts.map { |p| p.dot(n) }.minmax
      hi - lo <= 2 * Poly::FLAT
    end

    # Middle of a face, always on the face itself.
    def middle(mesh, i)
      f = mesh.faces[i]
      return mesh.face_center(i) if f.size < 5 && !mesh.holes[i]

      Poly.average(mesh.points_of(mesh.face_triangles(f, mesh.holes[i]).max_by { |t| Poly.area_vector(mesh.points_of(t)).length2 }))
    end

    # ---- shadow on a plane --------------------------------------------------------

    # Outlines of the shadow as [[outline, [holes]], ...] of flat [x, y] points on the plane.
    # Of every separate piece only the edges between its lit side and its dark side are needed. Together they go
    # round each place once for every layer above it, so they can be handed on as a single outline.
    def shadow(meshes, light, plane)
      pieces = meshes.flat_map { |m| rims(m, light, plane) }
      points = pieces.sum { |loops| loops.sum(&:size) }
      raise CricketError, "The shadow has #{points} corners before it is joined. Use at most #{MOST_CORNERS}: simplify the shapes" if points > MOST_CORNERS

      # Neighbours beside each other, as seen along the light, are joined first: that leaves few crossings for the next round.
      fall = light - (plane.z * light.dot(plane.z))
      across = plane.z.cross(fall)
      x = across.dot(plane.x)
      y = across.dot(plane.y)
      found = pieces.sort_by { |loops| (loops[0][0][0] * x) + (loops[0][0][1] * y) }
      late = Process.clock_gettime(Process::CLOCK_MONOTONIC) + LIMIT
      begin
        found = found.each_slice(6).map do |some|
          if Process.clock_gettime(Process::CLOCK_MONOTONIC) > late
            raise CricketError, "Joining the shadows of #{pieces.size} pieces takes more than #{LIMIT.round} seconds. Use fewer or simpler shapes"
          end
          join(some.flatten(1))
        end.reject(&:empty?)
      end while found.size > 1
      found.empty? ? [] : split_holes(found[0])
    end

    # Loops of any winding => simple loops round everything they enclose: outlines anticlockwise, holes clockwise.
    def join(loops)
      # From the first loop to every other and back again: the way there and back cancel out.
      home = loops[0][0]
      path = loops[0] + loops[1..].flat_map { |l| [home, *l, l[0]] }
      source = Fabrication::Arrangement::Source.new(path, 0, false, false)
      Fabrication::Arrangement.new([source]).run('union').flat_map { |outer, holes| [outer[0], *holes.map(&:first)] }
    end

    # An outline comes right before its holes.
    def split_holes(loops) = loops.slice_when { |_, l| Poly.area_2d(l).positive? }.map { |outer, *holes| [outer, holes] }.sort_by { |o, _| -Poly.area_2d(o) }

    # The outlines that the separate pieces of a mesh throw on the plane, each as a list of loops.
    def rims(mesh, light, plane)
      solid = mesh.closed?
      mesh = mesh.outward if solid
      fall = light.dot(plane.z)
      height = mesh.verts.map { |p| h = (p - plane.origin).dot(plane.z); h.abs < 1e-6 ? 0.0 : h }
      count = mesh.verts.size
      # Corners go by number; a place where an edge goes through the plane gets a number made from both of its ends.
      at = {}
      mesh.verts.each_with_index { |p, i| q = plane.local(p - (light * (height[i] / fall))); at[i] = [q.x, q.y] }
      through = lambda do |i, j|
        i, j = j, i if j < i
        t = height[i] / (height[i] - height[j])
        k = ((i + 1) * count) + j
        at[k] ||= [at[i][0] + ((at[j][0] - at[i][0]) * t), at[i][1] + ((at[j][1] - at[i][1]) * t)]
        k
      end
      shells(mesh).filter_map do |tris|
        sides = Hash.new(0)
        tris.each do |tri|
          next if tri.all? { |i| height[i] <= 0 }

          area = Poly.area_2d(tri.map { |i| at[i] })
          next if area.zero? || (solid && area.negative?)

          tri = tri.reverse if area.negative?
          ring = tri.each_with_index.flat_map do |b, k|
            a = tri[k - 1]
            keys = height[a] * height[b] < 0 ? [through.(a, b)] : []
            height[b] >= 0 ? keys << b : keys
          end
          # Sides that two faces share cancel out.
          ring.each_with_index { |b, k| a = ring[k - 1]; a < b ? sides[[a, b]] += 1 : sides[[b, a]] -= 1 }
        end
        loops = rounds(sides, at)
        loops unless loops.empty?
      end
    end

    # Triangles of a mesh, sorted into the pieces that hang together.
    def shells(mesh)
      root = (0...mesh.verts.size).to_a
      find = lambda do |i|
        i = root[i] = root[root[i]] while root[i] != i
        i
      end
      tris = mesh.triangles
      tris.each { |a, b, c| r = find.(a); root[find.(b)] = r; root[find.(c)] = r }
      tris.group_by { |t| find.(t[0]) }.values
    end

    # Strings the sides that are left together into closed loops.
    def rounds(sides, at)
      ways = {}
      sides.each { |(a, b), n| n.abs.times { n.positive? ? (ways[a] ||= []) << b : (ways[b] ||= []) << a } }
      ways.keys.flat_map do |start|
        found = []
        while (list = ways[start]) && !list.empty?
          path = [start]
          while (to = ways[path[-1]].pop) != start
            path << to
          end
          found << path.map { |k| at[k] }
        end
        found
      end
    end
  end
end
