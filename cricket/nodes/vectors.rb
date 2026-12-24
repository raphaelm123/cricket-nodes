# frozen_string_literal: true

# Vectors: points, directions and planes, and fields that steer them.
module Cricket
  node 'point', 'Point', category: 'Vectors', keywords: %w[xyz coordinates position construct],
       doc: 'A point from its x, y and z in millimetres.' do
    input :x, :number, default: 0
    input :y, :number, default: 0
    input :z, :number, default: 0
    output :point, :point
    compute { |i| V3.new(i[:x], i[:y], i[:z]) }
  end

  node 'point_parts', 'Point to numbers', category: 'Vectors', keywords: %w[deconstruct xyz coordinates split],
       doc: 'The x, y and z of a point or vector.' do
    input :point, :point
    output :x, :number
    output :y, :number
    output :z, :number
    compute { |i| { x: i[:point].x, y: i[:point].y, z: i[:point].z } }
  end

  node 'vector', 'Vector', category: 'Vectors', keywords: %w[direction move xyz],
       doc: 'A direction and distance from its x, y and z in millimetres.' do
    input :x, :number, default: 0
    input :y, :number, default: 0
    input :z, :number, default: 0
    output :vector, :vector
    compute { |i| V3.new(i[:x], i[:y], i[:z]) }
  end

  node 'unit_vector', 'Along an axis', category: 'Vectors', keywords: %w[direction x y z up unit],
       doc: 'A vector along X, Y or Z with the given length.' do
    input :axis, :text, default: 'Z', options: %w[X Y Z -X -Y -Z]
    input :length, :number, default: 1
    output :vector, :vector
    compute do |i|
      v = { 'X' => V3::X, 'Y' => V3::Y, 'Z' => V3::Z }.fetch(i[:axis][-1])
      v * (i[:axis].start_with?('-') ? -i[:length] : i[:length])
    end
  end

  node 'between', 'Vector between points', category: 'Vectors', keywords: %w[two points direction from to difference],
       doc: 'The vector that leads from a to b, its length, and its direction as a vector of length 1.' do
    input :a, :point
    input :b, :point
    output :vector, :vector
    output :length, :number
    output :direction, :vector
    compute { |i| v = i[:b] - i[:a]; { vector: v, length: v.length, direction: v.normalize } }
  end

  node 'amplitude', 'Set length', category: 'Vectors', keywords: %w[magnitude resize vector unit normalise],
       doc: 'Keeps the direction of a vector and gives it a new length.' do
    input :vector, :vector
    input :length, :number, default: 1
    output :vector, :vector
    compute do |i|
      raise CricketError, 'The vector has no length, so it has no direction' if i[:vector].zero?

      i[:vector].normalize * i[:length]
    end
  end

  node 'cross_product', 'Cross product', category: 'Vectors', keywords: %w[perpendicular normal square],
       doc: 'A vector square to both a and b.' do
    input :a, :vector
    input :b, :vector
    input :unit, :bool, default: true, doc: 'Give it length 1'
    output :vector, :vector
    compute { |i| c = i[:a].cross(i[:b]); i[:unit] ? c.normalize : c }
  end

  node 'dot_product', 'Dot product', category: 'Vectors', keywords: %w[projection facing cosine alignment],
       doc: 'How far two vectors point the same way. With Unit on: 1 is the same direction, 0 square, -1 opposite.' do
    input :a, :vector
    input :b, :vector
    input :unit, :bool, default: false, doc: 'Ignore the lengths'
    output :result, :number
    compute { |i| i[:unit] ? i[:a].normalize.dot(i[:b].normalize) : i[:a].dot(i[:b]) }
  end

  node 'angle', 'Angle between', category: 'Measure', keywords: %w[degrees direction turn],
       doc: 'The angle between two vectors, 0 to 180 degrees. With an axis it becomes the turn from a to b about ' \
            'that axis, -180 to 180, anticlockwise positive.' do
    input :a, :vector
    input :b, :vector
    input :axis, :vector, required: false
    output :angle, :number
    compute do |i|
      raise CricketError, 'A vector without length has no angle' if i[:a].zero? || i[:b].zero?
      next Math.atan2(i[:a].cross(i[:b]).length, i[:a].dot(i[:b])) * 180 / Math::PI unless i[:axis]

      n = i[:axis].normalize
      FrameTools.signed_angle(i[:a] - (n * i[:a].dot(n)), i[:b] - (n * i[:b].dot(n)), n)
    end
  end

  node 'distance', 'Distance', category: 'Measure', keywords: %w[length measure between points],
       doc: 'The distance between two points.' do
    input :a, :point
    input :b, :point, default: [0, 0, 0]
    output :distance, :number
    compute { |i| i[:a].distance(i[:b]) }
  end

  node 'midpoint', 'Point between', category: 'Vectors', keywords: %w[middle average blend tween lerp],
       doc: 'The point halfway between a and b, or elsewhere on that line: t 0 is a, 1 is b.' do
    input :a, :point
    input :b, :point
    input :t, :number, default: 0.5
    output :point, :point
    compute { |i| i[:a].lerp(i[:b], i[:t]) }
  end

  # ---- planes ----------------------------------------------------------

  node 'plane', 'Plane', category: 'Vectors', keywords: %w[frame normal orientation facing],
       doc: 'A plane through a point, facing along its normal. Set x_axis to choose which way its x runs; otherwise it is level.' do
    input :origin, :point, default: [0, 0, 0]
    input :normal, :vector, default: [0, 0, 1]
    input :x_axis, :vector, required: false
    output :plane, :plane
    compute do |i|
      n = i[:normal].zero? ? V3::Z : i[:normal].normalize
      if (x = i[:x_axis])
        x -= n * n.dot(x)
        next FrameTools.frame(i[:origin], n, x) unless x.length < 1e-9
      end
      Frame.from_normal(i[:origin], n)
    end
  end

  node 'plane_xyz', 'Standard plane', category: 'Vectors', keywords: %w[xy xz yz ground wall front side],
       doc: 'A plane lying flat (XY), standing with x to the right and y up (XZ), or standing sideways (YZ). ' \
            'Curves drawn on XZ stand upright.' do
    input :origin, :point, default: [0, 0, 0]
    input :facing, :text, default: 'XY', options: %w[XY XZ YZ]
    output :plane, :plane
    compute do |i|
      a, b = { 'XY' => [V3::X, V3::Y], 'XZ' => [V3::X, V3::Z], 'YZ' => [V3::Y, V3::Z] }.fetch(i[:facing])
      Frame.new(i[:origin], a, b)
    end
  end

  node 'plane_through', 'Plane through points', category: 'Vectors', keywords: %w[three points fit best],
       doc: 'A plane with its origin at a, its x axis towards b, and c lying on it on the y side.' do
    input :a, :point
    input :b, :point
    input :c, :point
    output :plane, :plane
    compute do |i|
      x = i[:b] - i[:a]
      y = i[:c] - i[:a]
      raise CricketError, 'The three points are on one line, so they do not fix a plane' if x.cross(y).length < 1e-9

      Frame.new(i[:a], x, y)
    end
  end

  node 'plane_parts', 'Plane to vectors', category: 'Vectors', keywords: %w[deconstruct origin normal axes],
       doc: 'The origin of a plane and its x, y and z directions. z is the normal.' do
    input :plane, :plane
    output :origin, :point
    output :x, :vector
    output :y, :vector
    output :z, :vector
    compute { |i| f = i[:plane]; { origin: f.origin, x: f.x, y: f.y, z: f.z } }
  end

  node 'adjust_plane', 'Adjust plane', category: 'Vectors', keywords: %w[rotate move offset spin tilt flip],
       doc: 'Moves a plane along its own x, y and z, then turns it in place: Tilt about its x, then Spin about its normal.' do
    input :plane, :plane
    input :x, :number, default: 0
    input :y, :number, default: 0
    input :z, :number, default: 0
    input :spin, :number, default: 0, doc: 'Degrees, anticlockwise about the normal'
    input :tilt, :number, default: 0, doc: 'Degrees about its x axis'
    input :flip, :bool, default: false, doc: 'Face the other way'
    output :plane, :plane
    compute do |i|
      f = i[:plane]
      f = f.at(f.point(i[:x], i[:y], i[:z]))
      f = Frame.new(f.origin, f.x, f.y.rotate(f.x, i[:tilt])) unless i[:tilt].zero?
      f = f.spin(i[:spin])
      i[:flip] ? f.flip : f
    end
  end

  # ---- sets of points --------------------------------------------------

  node 'grid_points', 'Grid of points', category: 'Vectors', keywords: %w[array matrix square rectangular],
       doc: 'Points in rows and columns on a plane, as a list of rows. nx and ny count points; sx and sy are the gaps.' do
    input :plane, :plane, default: GROUND
    input :nx, :int, default: 5, min: 1, doc: 'Points in each row'
    input :ny, :int, default: 5, min: 1, doc: 'Number of rows'
    input :sx, :number, default: 100
    input :sy, :number, default: 100
    input :centred, :bool, default: false
    output :points, :point, access: :grid
    compute do |i|
      Cricket.check_grid(i[:ny], i[:nx])
      ox = i[:centred] ? -i[:sx] * (i[:nx] - 1) / 2.0 : 0.0
      oy = i[:centred] ? -i[:sy] * (i[:ny] - 1) / 2.0 : 0.0
      Array.new(i[:ny]) { |r| Array.new(i[:nx]) { |c| i[:plane].point(ox + (c * i[:sx]), oy + (r * i[:sy])) } }
    end
  end

  node 'hex_points', 'Staggered points', category: 'Vectors', keywords: %w[hexagon honeycomb triangular offset grid],
       doc: 'Points in rows with every other row shifted half a gap, so all neighbours are equally far apart. These are ' \
            'the centres of a honeycomb. Gives a list of rows.' do
    input :plane, :plane, default: GROUND
    input :nx, :int, default: 5, min: 1
    input :ny, :int, default: 5, min: 1
    input :spacing, :number, default: 100
    input :centred, :bool, default: false
    output :points, :point, access: :grid
    compute do |i|
      Cricket.check_grid(i[:ny], i[:nx])
      s = i[:spacing]
      h = s * Math.sqrt(3) / 2
      ox = i[:centred] ? -s * (i[:nx] - (i[:ny] > 1 ? 0.5 : 1)) / 2.0 : 0.0
      oy = i[:centred] ? -h * (i[:ny] - 1) / 2.0 : 0.0
      Array.new(i[:ny]) { |r| Array.new(i[:nx]) { |c| i[:plane].point(ox + ((c + (r.odd? ? 0.5 : 0)) * s), oy + (r * h)) } }
    end
  end

  node 'polar_points', 'Points in rings', category: 'Vectors', keywords: %w[radial circle polar concentric],
       doc: 'Points on rings about the centre of a plane, as a list of rings from the inside out.' do
    input :plane, :plane, default: GROUND
    input :rings, :int, default: 4, min: 1
    input :per_ring, :int, default: 12, min: 1
    input :inner, :number, default: 100, doc: 'Radius of the first ring'
    input :outer, :number, default: 400, doc: 'Radius of the last ring'
    input :stagger, :bool, default: false, doc: 'Turn every other ring by half a step'
    output :points, :point, access: :grid
    compute do |i|
      Cricket.check_grid(i[:rings], i[:per_ring])
      Array.new(i[:rings]) do |r|
        rad = i[:rings] == 1 ? i[:outer] : i[:inner] + ((i[:outer] - i[:inner]) * r / (i[:rings] - 1).to_f)
        Array.new(i[:per_ring]) do |k|
          a = 2 * Math::PI * (k + (i[:stagger] && r.odd? ? 0.5 : 0)) / i[:per_ring]
          i[:plane].point(rad * Math.cos(a), rad * Math.sin(a))
        end
      end
    end
  end

  node 'sphere_points', 'Points on a sphere', category: 'Vectors', keywords: %w[fibonacci ball dome even globe],
       doc: 'Points spread evenly over a sphere, from the bottom to the top, with planes facing outwards. Cut off the ' \
            'bottom with From: 0.5 gives a dome.' do
    input :centre, :point, default: [0, 0, 0]
    input :radius, :number, default: 500
    input :count, :int, default: 200, min: 1
    input :from, :number, default: 0, min: 0, max: 1, doc: 'Where to start in height: 0 = bottom, 0.5 = middle'
    output :points, :point, access: :list
    output :planes, :plane, access: :list
    compute do |i|
      golden = Math::PI * (3 - Math.sqrt(5))
      dirs = Array.new(i[:count]) do |k|
        z = -1 + (2 * (i[:from] + ((1 - i[:from]) * (k + 0.5) / i[:count])))
        r = Math.sqrt([1 - (z * z), 0].max)
        V3.new(r * Math.cos(golden * k), r * Math.sin(golden * k), z)
      end
      pts = dirs.map { |d| i[:centre] + (d * i[:radius]) }
      { points: pts, planes: pts.zip(dirs).map { |p, d| Frame.from_normal(p, d) } }
    end
  end

  node 'random_points', 'Random points', category: 'Vectors', keywords: %w[scatter populate poisson spread forest],
       doc: 'Points scattered in a box on a plane. With a spacing no two are closer than that, which looks far more ' \
            'natural; if they do not all fit you get fewer. A boundary curve keeps them inside an outline.' do
    input :count, :int, default: 100, min: 0
    input :plane, :plane, default: GROUND, doc: 'The box starts at its origin'
    input :size_x, :number, default: 1000
    input :size_y, :number, default: 1000
    input :size_z, :number, default: 0
    input :spacing, :number, default: 0, min: 0, doc: 'Smallest distance between points'
    input :boundary, :curve, required: false, doc: 'A closed curve. The box is then fitted round it'
    input :seed, :int, default: 1
    input :centred, :bool, default: false, doc: 'Put the middle of the box on the plane origin'
    output :points, :point, access: :list
    compute do |i, ctx|
      r = Rng.new(i[:seed])
      f = i[:plane]
      x0 = i[:centred] ? -i[:size_x] / 2.0 : 0.0
      y0 = i[:centred] ? -i[:size_y] / 2.0 : 0.0
      z0 = i[:centred] ? -i[:size_z] / 2.0 : 0.0
      w = i[:size_x]
      h = i[:size_y]
      d = i[:size_z]
      if (b = i[:boundary])
        raise CricketError, 'The boundary must be a closed curve' unless b.closed && b.points.size > 2

        f = b.plane
        xs, ys = b.flat.transpose
        x0, x1 = xs.minmax
        y0, y1 = ys.minmax
        w = x1 - x0
        h = y1 - y0
        z0 = 0.0
      end
      hash = i[:spacing].positive? ? PointHash.new(i[:spacing]) : nil
      out = []
      tries = i[:count] * (hash || b ? 30 : 1)
      while out.size < i[:count] && tries.positive?
        tries -= 1
        x = x0 + (r.float * w)
        y = y0 + (r.float * h)
        z = z0 + (r.float * d)
        next if b && !Intersect.inside?(b.flat, x, y)

        p = f.point(x, y, z)
        next if hash&.near(p)

        hash&.add(p)
        out << p
      end
      ctx.warn("Only #{out.size} of #{i[:count]} points fit") if out.size < i[:count]
      out
    end
  end

  # ---- fields ----------------------------------------------------------

  node 'attractor', 'Attractor', category: 'Vectors', keywords: %w[influence field distance falloff proximity gradient],
       doc: 'How strongly points are affected by the nearest attractor: 1 on top of it, fading to 0 at Radius (gaussian ' \
            'and inverse keep a faint tail). Use Remap to turn the strength into a size or a height.' do
    input :point, :point
    input :attractors, :point, access: :list
    input :radius, :number, default: 1000, min: 0
    input :falloff, :text, default: 'smooth', options: FALLOFFS
    output :strength, :number
    output :distance, :number, doc: 'Distance to the nearest attractor'
    compute do |i|
      raise CricketError, 'There are no attractors' if i[:attractors].empty?

      p = i[:point]
      d = Math.sqrt(i[:attractors].map { |a| ((a.x - p.x)**2) + ((a.y - p.y)**2) + ((a.z - p.z)**2) }.min)
      { strength: Values.falloff(d, i[:radius], i[:falloff]), distance: d }
    end
  end

  node 'curve_attractor', 'Curve attractor', category: 'Vectors', keywords: %w[influence field distance falloff path river],
       doc: 'Like Attractor, but measured to the nearest place on one or more curves.' do
    input :point, :point
    input :curves, :curve, access: :list
    input :radius, :number, default: 1000, min: 0
    input :falloff, :text, default: 'smooth', options: FALLOFFS
    output :strength, :number
    output :distance, :number
    output :closest, :point
    compute do |i|
      raise CricketError, 'There are no curves' if i[:curves].empty?

      _, c, d = i[:curves].map { |k| k.closest(i[:point]) }.min_by(&:last)
      { strength: Values.falloff(d, i[:radius], i[:falloff]), distance: d, closest: c }
    end
  end

  node 'field_vortex', 'Whirl field', category: 'Vectors', keywords: %w[swirl spin vortex rotate field tornado],
       doc: 'A vector at each point that circles round one or more centres. Strength is its length at a centre, fading ' \
            'with distance. Pull draws points in, a negative Pull pushes them out. Move the points by the result.' do
    input :point, :point
    input :centres, :point, access: :list, default: [[0, 0, 0]]
    input :axis, :vector, default: [0, 0, 1]
    input :strength, :number, default: 100
    input :pull, :number, default: 0
    input :radius, :number, default: 1000, min: 0
    input :falloff, :text, default: 'smooth', options: FALLOFFS
    output :vector, :vector
    compute do |i|
      n = i[:axis].zero? ? V3::Z : i[:axis].normalize
      i[:centres].sum(V3::O) do |c|
        r = i[:point] - c
        r -= n * r.dot(n)
        next V3::O if r.length < 1e-9

        u = r.normalize
        ((n.cross(u) * i[:strength]) - (u * i[:pull])) * Values.falloff(r.length, i[:radius], i[:falloff])
      end
    end
  end

  node 'noise_vector', 'Noise field', category: 'Vectors', keywords: %w[perlin flow wind organic random curl],
       doc: 'A smoothly changing random vector at each point. "drift" varies in length up to Amount; "flow" always has ' \
            'length Amount and swirls like water.' do
    input :point, :point
    input :amount, :number, default: 100
    input :scale, :number, default: 1000, doc: 'Size of the swirls in mm'
    input :seed, :int, default: 1
    input :kind, :text, default: 'drift', options: %w[drift flow]
    input :flat, :bool, default: false, doc: 'Keep it level, without any z'
    output :vector, :vector
    compute do |i|
      raise CricketError, 'Scale must be more than 0' unless i[:scale].positive?

      v = if i[:kind] == 'flow' then Noise.swirl(i[:point], scale: i[:scale], seed: i[:seed], flat: i[:flat])
          else Noise.vector(i[:point], scale: i[:scale], seed: i[:seed])
          end
      v = V3.new(v.x, v.y, 0) if i[:flat]
      v * i[:amount]
    end
  end

  node 'closest_point', 'Closest point', category: 'Vectors', keywords: %w[nearest neighbour proximity find],
       doc: 'Finds which point of a list is nearest to the given point. A point does not count as its own neighbour ' \
            'when Skip same is on.' do
    input :point, :point
    input :points, :point, access: :list
    input :skip_same, :bool, default: false
    output :closest, :point
    output :index, :int
    output :distance, :number
    compute do |i|
      p = i[:point]
      best = Float::INFINITY
      k = nil
      i[:points].each_with_index do |q, n|
        d = ((q.x - p.x)**2) + ((q.y - p.y)**2) + ((q.z - p.z)**2)
        next if d >= best || (i[:skip_same] && d < 1e-12)

        best = d
        k = n
      end
      raise CricketError, 'There is no point to find' unless k

      { closest: i[:points][k], index: k, distance: Math.sqrt(best) }
    end
  end

  node 'inside_curve', 'Points inside curve', category: 'Vectors', keywords: %w[contains boundary region filter trim],
       doc: 'Tests points against closed curves, seen square to each curve. Inside has true or false for each point; ' \
            'Kept and Removed are the points themselves.' do
    input :points, :point, access: :list
    input :curves, :curve, access: :list, doc: 'A point inside any of these counts as inside'
    output :kept, :point, access: :list
    output :removed, :point, access: :list
    output :inside, :bool, access: :list
    compute do |i|
      raise CricketError, 'The curves must be closed' unless i[:curves].all?(&:closed)

      hit = i[:points].map { |p| i[:curves].any? { |c| c.contains?(p) } }
      k, r = i[:points].zip(hit).partition(&:last)
      { kept: k.map(&:first), removed: r.map(&:first), inside: hit }
    end
  end
end
