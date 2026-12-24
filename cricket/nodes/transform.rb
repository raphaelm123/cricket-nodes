# frozen_string_literal: true

# Transform: moving, copying and bending any geometry.
module Cricket
  module Bending
    module_function

    # Runs the block on every point of nested geometry and keeps the nesting. The block gets
    # and returns [x, y, z] measured on `plane`.
    def on_plane(tree, plane, divide = nil, &)
      each_leaf(tree) do |g|
        deform(g, plane, divide) do |p|
          l = plane.local(p)
          plane.point(*yield(l.x, l.y, l.z))
        end
      end
    end

    # Moves the points through the block. divide: [lowest z, step], to first give shapes that are
    # long in the plane's z direction enough points to bend.
    def deform(shape, plane, divide, &)
      return FrameTools.deform(shape, &) unless divide

      parts = (shape.is_a?(Instance) ? FrameTools.bake(shape) : [shape]).map { |s| FrameTools.deform(sliced(s, plane, *divide), &) }
      parts.size == 1 ? parts[0] : parts
    end

    def sliced(shape, plane, low, step, across)
      case shape
      when Curve
        zs = shape.points.map { |p| plane.local(p).z }
        zs << zs[0] if shape.closed
        zs.each_cons(2).any? { |a, b| (a - b).abs > step * 1.5 } ? ReadyMade.divided(shape, step) : shape
      when Mesh
        at = shape.verts.map { |p| l = plane.local(p); [l.z - low, l.x, l.y] }
        long = shape.faces.any? { |f| f.each_with_index.any? { |b, k| (at[b][0] - at[f[k - 1]][0]).abs > step * 1.5 } }
        return shape unless long
        return ReadyMade.divided(shape, step) if across

        verts, faces, holes = SurfaceMap::Slicer.cut(at, shape.faces, shape.holes, 1 / step, 0)
        Mesh.new(verts.map { |z, x, y| plane.point(x, y, z + low) }, faces, holes: holes, soften: [shape.soften, 20].max, color: shape.color)
      else shape
      end
    end

    # What `on_plane` needs to divide a height into this many pieces. across: also divide sideways, for
    # shapes whose flat sides become hollow.
    def pieces(low, height, count, across: false) = count.positive? && height.abs > 1e-9 ? [low, height.abs / count, across] : nil

    def each_leaf(tree, &)
      case tree
      when Array then tree.map { |t| each_leaf(t, &) }
      when nil then nil
      else yield(tree)
      end
    end

    # [lowest z on the plane, height to work over]. All geometry counts together, so the floors
    # of a tower bend as one.
    def reach(tree, plane, height)
      return [0.0, height.to_f] if height.positive?

      lo, hi = FrameTools.points_of([tree].flatten.compact).map { |p| (p - plane.origin).dot(plane.z) }.minmax
      raise CricketError, 'There is no geometry' unless lo
      raise CricketError, 'The geometry has no height above the plane. Set a height' if hi - lo < 1e-9

      [lo, hi - lo]
    end
  end

  DIVIDE_FIRST = ' Long shapes are divided first, so a plain box works too.'

  node 'move', 'Move', category: 'Transform', keywords: %w[translate shift position],
       doc: 'Moves geometry by a vector.' do
    input :geometry, :geometry
    input :by, :vector, default: [0, 0, 0]
    output :geometry, :geometry
    compute { |i| i[:geometry].transform(Xform.translate(i[:by])) }
  end

  node 'rotate', 'Rotate', category: 'Transform', keywords: %w[turn spin angle],
       doc: 'Turns geometry about an axis through a centre. Positive angles are anticlockwise when the axis points at you.' do
    input :geometry, :geometry
    input :angle, :number, default: 90, doc: 'Degrees'
    input :axis, :vector, default: [0, 0, 1]
    input :centre, :point, default: [0, 0, 0]
    output :geometry, :geometry
    compute do |i|
      raise CricketError, 'The axis has no length' if i[:axis].zero?

      i[:geometry].transform(Xform.rotate(i[:centre], i[:axis], i[:angle]))
    end
  end

  node 'scale', 'Scale', category: 'Transform', keywords: %w[resize grow shrink stretch size],
       doc: 'Makes geometry larger or smaller about a centre. Factor works in all directions; x, y and z stretch it further ' \
            'in one direction.' do
    input :geometry, :geometry
    input :factor, :number, default: 1
    input :x, :number, default: 1
    input :y, :number, default: 1
    input :z, :number, default: 1
    input :centre, :point, default: [0, 0, 0]
    output :geometry, :geometry
    compute do |i|
      s = %i[x y z].map { |k| i[k] * i[:factor] }
      raise CricketError, 'A scale of 0 would flatten the geometry' if s.any? { |v| v.abs < 1e-9 }

      i[:geometry].transform(Xform.scale(i[:centre], *s))
    end
  end

  node 'mirror', 'Mirror', category: 'Transform', keywords: %w[reflect flip symmetry],
       doc: 'Mirrors geometry in a plane. The default plane stands upright and swaps left and right (x). Both has the ' \
            'original and its mirror image.' do
    input :geometry, :geometry
    input :plane, :plane, default: { 'origin' => [0, 0, 0], 'normal' => [1, 0, 0] }
    output :geometry, :geometry
    output :both, :geometry, access: :list
    compute do |i|
      n = i[:plane].z
      cols = [V3::X, V3::Y, V3::Z].map { |a| a - (n * (2 * a.dot(n))) }
      m = i[:geometry].transform(Xform.new([*cols, n * (2 * i[:plane].origin.dot(n))]))
      { geometry: m, both: [i[:geometry], m] }
    end
  end

  node 'orient', 'Orient', category: 'Transform', keywords: %w[align plane map place],
       doc: 'Moves and turns geometry from one plane to another. For many copies of one thing use Place copies, which is ' \
            'far lighter.' do
    input :geometry, :geometry
    input :from, :plane, default: GROUND
    input :to, :plane
    output :geometry, :geometry
    compute { |i| i[:geometry].transform(Xform.between(i[:from], i[:to])) }
  end

  # ---- copies ----------------------------------------------------------

  node 'array_linear', 'Copies in a line', category: 'Transform', keywords: %w[array repeat series row],
       doc: 'Repeats geometry, each copy moved on by the same vector. The original counts as the first. Solids become ' \
            'light copies; curves and points stay curves and points.' do
    input :geometry, :geometry
    input :by, :vector, default: [100, 0, 0], doc: 'From one copy to the next'
    input :count, :int, default: 5, min: 0, max: 100_000
    output :geometry, :geometry, access: :list
    compute { |i| Shapes.spread(i[:geometry], Array.new(i[:count]) { |k| Xform.translate(i[:by] * k) }) }
  end

  node 'array_polar', 'Copies in a circle', category: 'Transform', keywords: %w[array radial rotate polar ring stair],
       doc: 'Repeats geometry around an axis. A full 360 spreads the copies evenly; for a smaller angle the last copy ' \
            'sits at the end of it. Rise lifts each copy, for spiral stairs.' do
    input :geometry, :geometry
    input :count, :int, default: 6, min: 0, max: 100_000
    input :angle, :number, default: 360, doc: 'Total angle in degrees'
    input :axis, :vector, default: [0, 0, 1]
    input :centre, :point, default: [0, 0, 0]
    input :rise, :number, default: 0, doc: 'Height from one copy to the next, along the axis'
    output :geometry, :geometry, access: :list
    compute do |i|
      raise CricketError, 'The axis has no length' if i[:axis].zero?

      n = i[:count]
      full = (i[:angle].abs - 360).abs < 1e-9
      step = n < 2 ? 0 : i[:angle] / (full ? n : n - 1).to_f
      up = i[:axis].normalize * i[:rise]
      Shapes.spread(i[:geometry], Array.new(n) { |k| Xform.translate(up * k) * Xform.rotate(i[:centre], i[:axis], step * k) })
    end
  end

  node 'array_grid', 'Copies in a grid', category: 'Transform', keywords: %w[array rows columns box matrix rectangular],
       doc: 'Repeats geometry in rows, columns and layers: along x first, then y, then z.' do
    input :geometry, :geometry
    input :nx, :int, default: 3, min: 0, max: 10_000
    input :ny, :int, default: 3, min: 0, max: 10_000
    input :nz, :int, default: 1, min: 0, max: 10_000
    input :sx, :number, default: 100, doc: 'Distance between copies along x'
    input :sy, :number, default: 100
    input :sz, :number, default: 100
    output :geometry, :geometry, access: :list
    compute do |i|
      raise CricketError, 'This makes more than 200,000 copies' if i[:nx] * i[:ny] * i[:nz] > 200_000

      xs = Array.new(i[:nz]) do |c|
        Array.new(i[:ny]) { |b| Array.new(i[:nx]) { |a| Xform.translate(V3.new(a * i[:sx], b * i[:sy], c * i[:sz])) } }
      end
      Shapes.spread(i[:geometry], xs.flatten)
    end
  end

  node 'array_along_curve', 'Copies along a curve', category: 'Transform', keywords: %w[array path fence posts chain follow],
       doc: 'Repeats geometry at even distances along a curve. Draw it at the origin. "standing" keeps it upright with its ' \
            'x along the curve (posts, people); "along" turns its z along the curve without twisting (rings, beads); ' \
            '"none" only moves it.' do
    input :geometry, :geometry
    input :curve, :curve
    input :count, :int, default: 10, min: 1, max: 100_000, doc: 'Number of gaps: an open curve gives count + 1 copies, a closed one count'
    input :align, :text, default: 'standing', options: %w[standing along none]
    output :geometry, :geometry, access: :list
    compute do |i|
      ts = i[:curve].params(i[:count])
      xs = if i[:align] == 'none' then ts.map { |t| Xform.translate(i[:curve].at(t)) }
           else CurveTools.frames(i[:curve], ts, i[:align] == 'along' ? 'least twist' : 'standing').map(&:to_xform)
           end
      Shapes.spread(i[:geometry], xs)
    end
  end

  node 'place', 'Place copies', category: 'Transform', keywords: %w[orient instance scatter populate component copies planes],
       doc: 'Puts a light copy of a shape on every plane. This is the way to make hundreds or thousands of the same thing: ' \
            'they all share one component. Draw the shape at the origin, lying on the ground: its z will point along the ' \
            'normal of each plane. Everything connected to Shape is kept together as one shape. Points may be used instead of ' \
            'planes. Scale, Turn and Colours take one value, or one for each plane. Gives one copy for each plane, in order.' do
    input :shape, :geometry, access: :tree
    input :planes, :plane, access: :list
    input :scale, :any, access: :list, default: [1], doc: 'A number, or a vector to scale x, y and z differently'
    input :turn, :number, access: :list, default: [0], doc: 'Degrees about the normal of the plane'
    input :colours, :color, access: :list, default: []
    input :from, :plane, default: GROUND, doc: 'The plane the shape was drawn on'
    output :copies, :geometry, access: :list
    compute do |i|
      parts = [i[:shape]].flatten.compact
      n = i[:planes].size
      raise CricketError, 'There is no shape to copy' if parts.empty?
      next [] if n.zero?

      Shapes.copies(parts, Placing.xforms(i, n), i[:colours].empty? ? nil : Values.fit(i[:colours], n, 'Colours'))
    end
  end

  node 'place_choice', 'Place a choice of shapes', category: 'Transform', keywords: %w[variants instance library mix panels types],
       doc: 'Like Place copies, with several shapes to choose from: Index says for each plane which of the Shapes goes there ' \
            '(0 is the first, and it starts again after the last). A few variants placed a thousand times stay light.' do
    input :shapes, :geometry, access: :tree, doc: 'A list of shapes. An inner list counts as one shape'
    input :index, :int, access: :list, default: [0]
    input :planes, :plane, access: :list
    input :scale, :any, access: :list, default: [1], doc: 'A number, or a vector to scale x, y and z differently'
    input :turn, :number, access: :list, default: [0], doc: 'Degrees about the normal of the plane'
    input :colours, :color, access: :list, default: []
    input :from, :plane, default: GROUND, doc: 'The plane the shapes were drawn on'
    output :copies, :geometry, access: :list
    compute do |i|
      kinds = (i[:shapes].is_a?(Array) ? i[:shapes] : [i[:shapes]]).map { |s| [s].flatten.compact }.reject(&:empty?)
      n = i[:planes].size
      raise CricketError, 'There is no shape to copy' if kinds.empty?
      next [] if n.zero?

      which = Values.fit(i[:index], n, 'Index')
      colours = i[:colours].empty? ? Array.new(n) : Values.fit(i[:colours], n, 'Colours')
      Placing.xforms(i, n).each_with_index.flat_map { |x, k| Shapes.copies(kinds[which[k] % kinds.size], [x], [colours[k]]) }
    end
  end

  module Placing
    def self.xforms(i, n)
      scales = Values.fit(i[:scale], n, 'Scale')
      turns = Values.fit(i[:turn], n, 'Turn')
      base = i[:from]
      back = base.origin.zero? && base.z == V3::Z && base.x == V3::X ? nil : base.to_xform.inverse
      Array.new(n) do |k|
        f = i[:planes][k].spin(turns[k])
        s = scales[k]
        sx, sy, sz = s.is_a?(V3) ? s.to_a : Array.new(3, Coerce.number(s))
        raise CricketError, 'A scale of 0 would flatten the copy. Filter those planes out first' if sx.abs < 1e-9 || sy.abs < 1e-9 || sz.abs < 1e-9

        x = sx == 1 && sy == 1 && sz == 1 ? f.to_xform : Xform.new([f.x * sx, f.y * sy, f.z * sz, f.origin])
        back ? x * back : x
      end
    end
  end

  node 'bake', 'Make unique', category: 'Transform', keywords: %w[explode copies real mesh instance],
       doc: 'Turns light copies into separate real meshes and curves, so each can be cut or changed on its own. Heavy for ' \
            'large numbers.' do
    input :geometry, :geometry, access: :list
    output :geometry, :geometry, access: :list
    compute { |i| i[:geometry].flat_map { |g| g.is_a?(Instance) ? FrameTools.bake(g) : [g] } }
  end

  # ---- bending ---------------------------------------------------------

  node 'twist', 'Twist', category: 'Transform', keywords: %w[turn spiral tower deform screw],
       doc: "Turns geometry more and more with height. Everything connected is twisted together about the plane's normal.#{DIVIDE_FIRST}" do
    input :geometry, :geometry, access: :tree
    input :angle, :number, default: 90, doc: 'Turn at the top, in degrees'
    input :plane, :plane, default: GROUND, doc: 'Its normal is the axis'
    input :height, :number, default: 0, min: 0, doc: 'Height for the full angle, from the plane. 0 uses the height of the geometry'
    input :divide, :int, default: 24, min: 0, max: 200, doc: 'Pieces that long shapes without enough points are divided into, over the height. 0 only moves the points they have'
    output :geometry, :geometry
    compute do |i|
      lo, h = Bending.reach(i[:geometry], i[:plane], i[:height])
      k = i[:angle] * Math::PI / 180 / h
      Bending.on_plane(i[:geometry], i[:plane], Bending.pieces(lo, h, i[:divide], across: true)) do |x, y, z|
        a = (z - lo) * k
        c = Math.cos(a)
        s = Math.sin(a)
        [(x * c) - (y * s), (x * s) + (y * c), z]
      end
    end
  end

  node 'taper', 'Taper', category: 'Transform', keywords: %w[narrow cone bulge pinch deform],
       doc: "Makes geometry narrower or wider with height, from Bottom to Top. Bulge swells the middle, or pinches it when " \
            "negative.#{DIVIDE_FIRST}" do
    input :geometry, :geometry, access: :tree
    input :bottom, :number, default: 1
    input :top, :number, default: 0.5
    input :bulge, :number, default: 0
    input :plane, :plane, default: GROUND, doc: 'Its normal is the axis'
    input :height, :number, default: 0, min: 0, doc: '0 uses the height of the geometry'
    input :divide, :int, default: 24, min: 0, max: 200, doc: 'Pieces that long shapes without enough points are divided into, over the height. 0 only moves the points they have'
    output :geometry, :geometry
    compute do |i|
      lo, h = Bending.reach(i[:geometry], i[:plane], i[:height])
      straight = i[:bulge].abs < 1e-9 && !i[:height].positive? # then long edges stay straight
      Bending.on_plane(i[:geometry], i[:plane], straight ? nil : Bending.pieces(lo, h, i[:divide])) do |x, y, z|
        t = ((z - lo) / h).clamp(0.0, 1.0)
        s = i[:bottom] + ((i[:top] - i[:bottom]) * t) + (i[:bulge] * Math.sin(Math::PI * t))
        [x * s, y * s, z]
      end
    end
  end

  node 'bend', 'Bend', category: 'Transform', keywords: %w[curve arc lean deform],
       doc: "Bends geometry that stands on a plane over towards the plane's x axis, into part of a circle. Its length along " \
            "the middle stays the same.#{DIVIDE_FIRST}" do
    input :geometry, :geometry, access: :tree
    input :angle, :number, default: 45, doc: 'How far the top leans over, in degrees'
    input :plane, :plane, default: GROUND
    input :height, :number, default: 0, min: 0, doc: '0 uses the height of the geometry'
    input :divide, :int, default: 24, min: 0, max: 200, doc: 'Pieces that long shapes without enough points are divided into, over the height. 0 only moves the points they have'
    output :geometry, :geometry
    compute do |i|
      next i[:geometry] if i[:angle].abs < 1e-9

      lo, h = Bending.reach(i[:geometry], i[:plane], i[:height])
      total = i[:angle] * Math::PI / 180
      r = h / total
      Bending.on_plane(i[:geometry], i[:plane], Bending.pieces(lo, h, i[:divide])) do |x, y, z|
        a = (z - lo) / r
        over = (z - lo) - h
        if over.positive? # beyond the bend: straight on
          a = total
          [r - ((r - x) * Math.cos(a)) + (over * Math.sin(a)), y, lo + ((r - x) * Math.sin(a)) + (over * Math.cos(a))]
        elsif z < lo then [x, y, z]
        else [r - ((r - x) * Math.cos(a)), y, lo + ((r - x) * Math.sin(a))]
        end
      end
    end
  end

  node 'bend_along_curve', 'Bend along curve', category: 'Transform', keywords: %w[flow follow path wrap deform sweep],
       doc: "Makes geometry that stands on a plane follow a curve instead of going straight up. Sharp corners become clean mitres.#{DIVIDE_FIRST}" do
    input :geometry, :geometry, access: :tree
    input :curve, :curve
    input :plane, :plane, default: GROUND
    input :stretch, :bool, default: true, doc: 'Fit the height of the geometry to the whole curve. Off keeps its size'
    input :divide, :int, default: 24, min: 0, max: 200, doc: 'Pieces that long shapes without enough points are divided into, over the height. 0 only moves the points they have'
    output :geometry, :geometry
    compute do |i, ctx|
      lo, h = Bending.reach(i[:geometry], i[:plane], 0)
      c = i[:curve]
      raise CricketError, 'The curve has no length' if c.length < 1e-9

      size = i[:stretch] ? h : c.length
      if (guide = Bends.guide_for(i[:geometry], i[:plane], c, lo, h, size, i[:divide]))
        guide.notes.each { |n| ctx.warn(n) }
        next Bending.each_leaf(i[:geometry]) { |g| Bends.along(g, i[:plane], guide, Bending.pieces(lo, h, i[:divide]), lo, h, size) }
      end

      frames = {}
      Bending.each_leaf(i[:geometry]) do |g|
        Bending.deform(g, i[:plane], Bending.pieces(lo, h, i[:divide])) do |p|
          l = i[:plane].local(p)
          t = (l.z - lo) / size
          f = frames[t.round(9)] ||= c.frames([c.closed ? t : t.clamp(0.0, 1.0)]).first
          f.point(l.x, l.y, c.closed ? 0 : (t - t.clamp(0.0, 1.0)) * size)
        end
      end
    end
  end

  node 'displace', 'Displace', category: 'Transform', keywords: %w[noise rough deform terrain organic wobble],
       doc: "Pushes every point of the geometry about with smooth noise, for rock, water and hand-made looks. With a " \
            "direction the points only move along it.#{DIVIDE_FIRST}" do
    input :geometry, :geometry, access: :tree
    input :amount, :number, default: 50, doc: 'Largest movement in mm'
    input :scale, :number, default: 500, doc: 'Size of the bumps in mm'
    input :direction, :vector, required: false
    input :octaves, :int, default: 2, min: 1, max: 8, doc: 'Layers of finer detail'
    input :seed, :int, default: 1
    input :divide, :int, default: 24, min: 0, max: 200, doc: 'Pieces that shapes with few points, such as a box, are divided into over their longest side, but not finer than the bumps need. 0 only moves the points they have'
    output :geometry, :geometry
    compute do |i|
      raise CricketError, 'Scale must be more than 0' unless i[:scale].positive?

      o = { scale: i[:scale], seed: i[:seed], octaves: i[:octaves] }
      d = i[:direction]&.normalize
      Bending.each_leaf(i[:geometry]) do |g|
        g = ReadyMade.fine(g, i[:divide], i[:scale] / 6.0) if i[:divide].positive?
        FrameTools.deform(g) { |p| p + ((d ? d * Noise.at(p, **o) : Noise.vector(p, **o)) * i[:amount]) }
      end
    end
  end

  node 'jitter', 'Jitter', category: 'Transform', keywords: %w[random move scatter shake vary disorder],
       doc: 'Moves every item a random distance up to Amount, and can turn and resize it at random about its own middle. ' \
            'Whole items move, their shape stays. The same seed gives the same result.' do
    input :geometry, :geometry, access: :tree
    input :amount, :number, default: 10, min: 0, doc: 'Largest movement in mm'
    input :direction, :text, default: 'any', options: %w[any flat up], doc: 'flat stays level, up only changes the height'
    input :turn, :number, default: 0, min: 0, doc: 'Largest turn about the vertical, either way, in degrees'
    input :resize, :number, default: 0, min: 0, max: 0.95, doc: '0.2 gives sizes from 80% to 120%'
    input :seed, :int, default: 1
    output :geometry, :geometry
    compute do |i|
      r = Rng.new(i[:seed])
      Bending.each_leaf(i[:geometry]) do |g|
        far = r.float
        dir = r.direction
        spin = r.between(-1.0, 1.0)
        size = r.between(-1.0, 1.0)
        v = case i[:direction]
            when 'flat' then V3.new(dir.x, dir.y, 0).normalize * Math.sqrt(far)
            when 'up' then V3.new(0, 0, (far * 2) - 1)
            else dir * (far**(1 / 3.0))
            end
        x = Xform.translate(v * i[:amount])
        if (i[:turn].positive? || i[:resize].positive?) && !g.is_a?(V3)
          m = g.is_a?(Instance) ? g.xform.o : FrameTools.bounds(FrameTools.points_of(g))&.then { |a, b| a.lerp(b, 0.5) }
          m ||= V3::O
          x = x * Xform.scale(m, 1 + (size * i[:resize])) * Xform.rotate(m, V3::Z, spin * i[:turn])
        end
        g.transform(x)
      end
    end
  end
end
