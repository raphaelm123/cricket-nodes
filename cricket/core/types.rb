# frozen_string_literal: true

# Core data types. Pure Ruby: nothing in core/, geom/ or nodes/ may touch the
# SketchUp API, so the whole engine runs and is tested outside SketchUp.
# All lengths are millimetres, all angles degrees.
module Cricket
  EPS = 1e-6

  class V3
    attr_reader :x, :y, :z

    def initialize(x = 0.0, y = 0.0, z = 0.0)
      @x = x.to_f
      @y = y.to_f
      @z = z.to_f
      freeze
    end

    def self.[](x = 0.0, y = 0.0, z = 0.0) = new(x, y, z)

    def +(o) = V3.new(@x + o.x, @y + o.y, @z + o.z)
    def -(o) = V3.new(@x - o.x, @y - o.y, @z - o.z)
    def *(s) = V3.new(@x * s, @y * s, @z * s)
    def /(s) = V3.new(@x / s, @y / s, @z / s)
    def -@ = V3.new(-@x, -@y, -@z)
    def dot(o) = (@x * o.x) + (@y * o.y) + (@z * o.z)
    def cross(o) = V3.new((@y * o.z) - (@z * o.y), (@z * o.x) - (@x * o.z), (@x * o.y) - (@y * o.x))
    def length = Math.sqrt((@x * @x) + (@y * @y) + (@z * @z))
    def length2 = (@x * @x) + (@y * @y) + (@z * @z)
    def distance(o) = Math.sqrt(((@x - o.x)**2) + ((@y - o.y)**2) + ((@z - o.z)**2))
    def zero? = length2 < 1e-18
    def lerp(o, t) = V3.new(@x + ((o.x - @x) * t), @y + ((o.y - @y) * t), @z + ((o.z - @z) * t))
    def to_a = [@x, @y, @z]
    def finite? = @x.finite? && @y.finite? && @z.finite?
    def near?(o, tol = 1e-4) = distance(o) <= tol
    def ==(other) = other.is_a?(V3) && @x == other.x && @y == other.y && @z == other.z
    alias eql? ==
    def hash = [@x, @y, @z].hash
    def inspect = "(#{[@x, @y, @z].map { |v| w = v.finite? ? v.round(3) : v; w.finite? && w == w.to_i ? w.to_i : w }.join(', ')})"
    alias to_s inspect

    def normalize
      l = length
      l < 1e-12 ? self : V3.new(@x / l, @y / l, @z / l)
    end

    # Rotate about a unit axis through the origin.
    def rotate(axis, degrees)
      a = degrees * Math::PI / 180
      c = Math.cos(a)
      s = Math.sin(a)
      k = axis.normalize
      (self * c) + (k.cross(self) * s) + (k * (k.dot(self) * (1 - c)))
    end

    # Any unit vector perpendicular to this one.
    def perpendicular
      n = normalize
      ref = n.z.abs < 0.9 ? Z : X
      n.cross(ref).normalize
    end

    O = new(0, 0, 0)
    X = new(1, 0, 0)
    Y = new(0, 1, 0)
    Z = new(0, 0, 1)
  end

  # An oriented plane / coordinate system. Orthonormal and right-handed.
  class Frame
    attr_reader :origin, :x, :y, :z

    def initialize(origin = V3::O, x = V3::X, y = V3::Y)
      @origin = origin
      @x = x.normalize
      @z = @x.cross(y).normalize
      @z = @x.perpendicular if @z.zero?
      @y = @z.cross(@x)
      freeze
    end

    def self.from_normal(origin, normal)
      n = normal.zero? ? V3::Z : normal.normalize
      x = n.z.abs > 0.999 ? (V3::X - (n * n.x)).normalize : V3::Z.cross(n).normalize
      new(origin, x, n.cross(x))
    end

    # Local coordinates to world, and back.
    def point(u, v, w = 0.0) = @origin + (@x * u) + (@y * v) + (@z * w)

    def local(p)
      d = p - @origin
      V3.new(d.dot(@x), d.dot(@y), d.dot(@z))
    end

    def at(origin) = Frame.new(origin, @x, @y)
    def to_xform = Xform.new([@x, @y, @z, @origin])
    def ==(other) = other.is_a?(Frame) && @origin == other.origin && @x == other.x && @y == other.y
    def inspect = "Plane at #{@origin.inspect}, normal #{@z.inspect}"
  end

  # Affine transform stored as the images of the X, Y, Z axes and the origin.
  class Xform
    attr_reader :x, :y, :z, :o

    def initialize(cols = [V3::X, V3::Y, V3::Z, V3::O])
      @x, @y, @z, @o = cols
      freeze
    end

    def self.identity = new
    def self.translate(v) = new([V3::X, V3::Y, V3::Z, v])

    def self.scale(centre, sx, sy = sx, sz = sx)
      new([V3.new(sx, 0, 0), V3.new(0, sy, 0), V3.new(0, 0, sz),
           V3.new(centre.x * (1 - sx), centre.y * (1 - sy), centre.z * (1 - sz))])
    end

    def self.rotate(centre, axis, degrees)
      r = new([V3::X.rotate(axis, degrees), V3::Y.rotate(axis, degrees), V3::Z.rotate(axis, degrees), V3::O])
      new([r.x, r.y, r.z, centre - r.vector(centre)])
    end

    # Maps geometry drawn relative to frame `from` so it sits the same way on `to`.
    def self.between(from, to) = to.to_xform * from.to_xform.inverse

    def point(p) = V3.new((@x.x * p.x) + (@y.x * p.y) + (@z.x * p.z) + @o.x,
                          (@x.y * p.x) + (@y.y * p.y) + (@z.y * p.z) + @o.y,
                          (@x.z * p.x) + (@y.z * p.y) + (@z.z * p.z) + @o.z)

    def vector(v) = (@x * v.x) + (@y * v.y) + (@z * v.z)

    # self * other: apply other first, then self.
    def *(other) = Xform.new([vector(other.x), vector(other.y), vector(other.z), point(other.o)])

    def determinant = @x.dot(@y.cross(@z))

    def inverse
      d = determinant
      raise CricketError, 'This transform flattens the shape and cannot be reversed' if d.abs < 1e-15

      r0 = @y.cross(@z) / d
      r1 = @z.cross(@x) / d
      r2 = @x.cross(@y) / d
      cols = [V3.new(r0.x, r1.x, r2.x), V3.new(r0.y, r1.y, r2.y), V3.new(r0.z, r1.z, r2.z)]
      t = Xform.new([*cols, V3::O]).vector(@o)
      Xform.new([*cols, -t])
    end

    def inspect = "Transform, moves origin to #{@o.inspect}"
  end

  # A curve is always a list of points. `smooth` says the corners are only
  # sampling of a curved line (used for softening), not real corners.
  # Closed curves do NOT repeat the first point at the end.
  class Curve
    attr_reader :points, :closed, :smooth

    def initialize(points, closed: false, smooth: false)
      @points = points
      @closed = closed
      @smooth = smooth
    end

    alias closed? closed
    alias smooth? smooth

    def transform(xf) = Curve.new(@points.map { |p| xf.point(p) }, closed: @closed, smooth: @smooth)
    def inspect = "#{@closed ? 'Closed' : 'Open'} #{@smooth ? 'curve' : 'polyline'}, #{@points.size} points"
  end

  # A grid of points: rows[v][u]. Every row has the same number of points.
  # When closed_u / closed_v, the seam points are NOT repeated.
  class Surface
    attr_reader :rows, :closed_u, :closed_v, :smooth

    def initialize(rows, closed_u: false, closed_v: false, smooth: true)
      @rows = rows
      @closed_u = closed_u
      @closed_v = closed_v
      @smooth = smooth
    end

    def transform(xf)
      Surface.new(@rows.map { |r| r.map { |p| xf.point(p) } }, closed_u: @closed_u, closed_v: @closed_v, smooth: @smooth)
    end

    def inspect = "Surface, #{@rows.first&.size || 0} x #{@rows.size} points"
  end

  # verts: [V3]; faces: [[index, ...]] counter-clockwise seen from outside.
  # holes: { face_index => [[index, ...], ...] } for faces with openings.
  # soften: edges whose faces meet at less than this angle are hidden (0 = keep all).
  # color: nil, "#rrggbb", or the name of a material in the model.
  class Mesh
    attr_reader :verts, :faces, :holes, :soften, :color, :making, :mapping

    # making: what a machine has to know besides the shape: SheetMetal::Folds or Btlx::Work. It moves along with the
    # mesh, up to the files that Export saves.
    def initialize(verts, faces, holes: nil, soften: 0, color: nil, making: nil, mapping: nil)
      @mapping = mapping
      @verts = verts
      @faces = faces
      @holes = holes || {}
      @soften = soften
      @color = color
      @making = making
    end

    def folds = (@making if @making.respond_to?(:seen))

    def with(color: @color, soften: @soften, making: @making, mapping: @mapping) = Mesh.new(@verts, @faces, holes: @holes, soften: soften, color: color, making: making, mapping: mapping)

    def transform(xf)
      flip = xf.determinant.negative?
      faces = flip ? @faces.map(&:reverse) : @faces
      holes = flip ? @holes.transform_values { |ls| ls.map(&:reverse) } : @holes
      Mesh.new(@verts.map { |p| xf.point(p) }, faces, holes: holes, soften: @soften, color: @color, making: @making&.transform(xf), mapping: @mapping&.map { |p| xf.point(p) })
    end

    def inspect = "Mesh, #{@faces.size} faces, #{@verts.size} points"
  end

  # Many placements of one shape become many copies of ONE SketchUp component.
  # `shape` is an Array of Mesh / Curve. Share the same Array object between copies.
  class Instance
    attr_reader :shape, :xform, :color, :name, :details

    def initialize(shape, xform = Xform.identity, color: nil, name: nil, details: nil)
      @details = details
      @shape = shape
      @xform = xform
      @color = color
      @name = name
    end

    def with(color: @color, name: @name, details: @details) = Instance.new(@shape, @xform, color: color, name: name, details: details)
    def transform(xf) = Instance.new(@shape, xf * @xform, color: @color, name: @name, details: @details)
    def inspect = "Copy#{" of #{@name}" if @name} at #{@xform.o.inspect}"
  end

  # The shape behind copies of a component that is in the model already. The engine sees its meshes; the writer
  # places the component itself, so it keeps its materials and detail and follows every edit.
  class Original < Array
    attr_reader :title, :ids, :definition

    def initialize(meshes, title:, ids:, definition: nil)
      super(meshes)
      @title = title
      @ids = ids # persistent id and guid of the definition
      @definition = definition
    end
  end

  # What an Output node hands to the writer.
  Part = Struct.new(:name, :geometry, :material, :tag, keyword_init: true)

  # Raise this for problems the user can fix. The message is shown on the node.
  class CricketError < StandardError; end
end
