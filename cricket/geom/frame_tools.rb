# frozen_string_literal: true

module Cricket
  # Usual default for a plane input: lying flat at the origin.
  GROUND = { 'origin' => [0, 0, 0], 'normal' => [0, 0, 1] }.freeze

  # Points and planes answer `transform` like every other kind of geometry.
  class V3
    def transform(xform) = xform.point(self)
  end

  class Frame
    # A plane stays orthonormal, so scaling only moves its origin.
    def transform(xform)
      nx = xform.vector(@x)
      ny = xform.vector(@y)
      nx.cross(ny).zero? ? Frame.new(xform.point(@origin), @x, @y) : Frame.new(xform.point(@origin), nx, ny)
    end

    # Turned about its own normal.
    def spin(degrees)
      return self if degrees.zero?

      a = degrees * Math::PI / 180
      Frame.new(@origin, (@x * Math.cos(a)) + (@y * Math.sin(a)), (@y * Math.cos(a)) - (@x * Math.sin(a)))
    end

    def flip = Frame.new(@origin, @x, -@y)
  end

  module FrameTools
    module_function

    # Carries `r` (perpendicular to t0) from point p0 to p1 with the least possible twist
    # (double reflection, Wang et al. 2008). t0 and t1 are the unit tangents there.
    def carry(r, t0, p0, p1, t1)
      v = p1 - p0
      c = v.length2
      if c < 1e-18
        k = 1 + t0.dot(t1)
        return r if k < 1e-9

        return r - ((t0 + t1) * (r.dot(t1) / k))
      end
      rl = r - (v * (2 * v.dot(r) / c))
      tl = t0 - (v * (2 * v.dot(t0) / c))
      w = t1 - tl
      d = w.length2
      d < 1e-12 ? rl : rl - (w * (2 * w.dot(rl) / d))
    end

    # Frame whose normal is `z`, with x as close as possible to `x`.
    def frame(origin, z, x)
      x -= z * x.dot(z)
      x = z.perpendicular if x.length2 < 1e-12
      Frame.new(origin, x, z.cross(x))
    end

    # Signed angle in degrees from a to b, seen with `axis` pointing at you.
    def signed_angle(a, b, axis) = Math.atan2(a.cross(b).dot(axis), a.dot(b)) * 180 / Math::PI

    # Moves every point of any geometry through the block. Copies are turned into real meshes and
    # curves first, because a bent copy is no longer a copy. Gives one item, or several for a copy.
    def deform(geometry, &)
      case geometry
      when V3 then yield(geometry)
      when Curve then Curve.new(geometry.points.map(&), closed: geometry.closed, smooth: geometry.smooth)
      when Surface
        Surface.new(geometry.rows.map { |r| r.map(&) }, closed_u: geometry.closed_u, closed_v: geometry.closed_v, smooth: geometry.smooth)
      when Mesh
        Mesh.new(geometry.verts.map(&), geometry.faces, holes: geometry.holes, soften: geometry.soften, color: geometry.color)
      when Instance
        out = bake(geometry).map { |g| deform(g, &) }
        out.size == 1 ? out.first : out
      else raise CricketError, "Cannot bend #{Coerce.describe(geometry)}"
      end
    end

    # The meshes and curves of a copy, moved to where the copy stands.
    def bake(instance)
      instance.shape.flat_map do |g|
        g = g.transform(instance.xform)
        next bake(g.color ? g : g.with(color: instance.color)) if g.is_a?(Instance)

        [g.is_a?(Mesh) && instance.color ? g.with(color: instance.color) : g]
      end
    end

    # Every point of a geometry, for measuring.
    def points_of(geometry)
      case geometry
      when V3 then [geometry]
      when Frame then [geometry.origin]
      when Curve then geometry.points
      when Surface then geometry.rows.flatten(1)
      when Mesh then geometry.verts
      when Instance then geometry.shape.flat_map { |g| points_of(g) }.map { |p| geometry.xform.point(p) }
      when Array then geometry.flat_map { |g| points_of(g) }
      else []
      end
    end

    # [lowest corner, highest corner], or nil when there are no points.
    def bounds(points)
      return nil if points.empty?

      x0, x1 = points.map(&:x).minmax
      y0, y1 = points.map(&:y).minmax
      z0, z1 = points.map(&:z).minmax
      [V3.new(x0, y0, z0), V3.new(x1, y1, z1)]
    end
  end
end

module Cricket
  # Turns geometry into light copies. One set of parts always gives the very same `shape` Array,
  # however many times it is asked for, so SketchUp can make every copy from one component.
  module Shapes
    GROUP = 24 # different shapes that begin with the same part
    @known = ObjectSpace::WeakMap.new

    module_function

    # [shape or nil, copies found inside]. `parts` is a flat list of geometry.
    def split(parts)
      copies, plain = parts.partition { |g| g.is_a?(Instance) }
      [plain.empty? ? nil : shared(plain), copies]
    end

    def shared(parts)
      group = @known[parts.first] || []
      known = group.find { |s| same?(s.instance_variable_get(:@source), parts) }
      return known if known

      shape = parts.map do |g|
        case g
        when Mesh, Curve, Instance then g
        when Surface then g.to_mesh
        else raise CricketError, "Cannot make copies of #{Coerce.describe(g)}. Connect a mesh, surface or curve"
        end
      end
      shape.instance_variable_set(:@source, parts.dup.freeze)
      group = [*group.last(GROUP - 1), shape]
      group.each { |s| s.instance_variable_set(:@group, group) } # the map itself keeps nothing alive
      @known[parts.first] = group
      shape
    end

    def same?(a, b) = a.size == b.size && a.each_index.all? { |i| a[i].equal?(b[i]) }

    # Copies of the parts under each transform. Parts that hold copies themselves stay together: a furnished
    # floor placed forty times is one component used forty times. A single copy, or copies that all get a
    # colour of their own, are simply repeated.
    def copies(parts, xforms, colors = nil)
      return xforms.map { |x| Instance.new(shared(parts), x) } if colors.nil? && parts.size > 1 && xforms.size > 1 && parts.any?(Instance)

      shape, inner = split(parts)
      return xforms.each_with_index.map { |x, i| Instance.new(shape, x, color: colors && colors[i]) } if inner.empty?

      xforms.each_with_index.flat_map do |x, i|
        c = colors && colors[i]
        (shape ? [Instance.new(shape, x, color: c)] : []) +
          inner.map { |k| Instance.new(k.shape, x * k.xform, color: c || k.color, name: k.name) }
      end
    end

    # What an array node gives back: light copies of solids, but real curves and points,
    # because those usually go on to be lofted or divided.
    def spread(geometry, xforms)
      case geometry
      when Mesh, Surface, Instance then copies([geometry], xforms)
      else xforms.map { |x| geometry.transform(x) }
      end
    end
  end
end
