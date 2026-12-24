# frozen_string_literal: true

module Cricket
  # Cuts, joins and overlaps with the procedural Solid Tools of SketchUp 2027, and its Follow Me and Copy Along.
  #
  # The two solids go into a component of their own, which gets SketchUp's procedure, and the result is read back.
  # Attaching a procedure during a rebuild makes SketchUp start that rebuild once more. `busy?` tells Host to skip
  # that one; without it this never ends.
  # Without SketchUp, or when it cannot do it, SolidCut does the work itself.
  class NativeSolids
    WAYS = { cut: 'subtract', join: 'union', overlap: 'intersect' }.freeze
    INCH = 1 / 25.4

    class << self
      attr_reader :busy, :count
      alias busy? busy

      def work
        before = @busy
        @busy = true
        @count = (@count || 0) + 1
        yield
      ensure
        @busy = before
      end
    end

    # Uses SketchUp's tools while the block runs.
    def self.within(model)
      before = SolidCut.native
      SolidCut.native = new(model)
      yield
    ensure
      SolidCut.native = before
    end

    def initialize(model) = @model = model

    # Gives nil when it cannot do it.
    def combine(a, b, way)
      return nil if SolidCut.apart?(a.bounds, b.bounds)

      d = nil
      self.class.work do
        d = @model.definitions.add('Cricket cut')
        # SketchUp takes the first shape away from the second.
        [b, a].each { |m| add(d.entities, m.weld(1e-3).compact.outward) }
        next nil unless d.entities.all?(&:manifold?)

        d.attach_procedure(Sketchup::PROCEDURE_ID_SOLID_TOOLS, { operation: WAYS.fetch(way) })
        made = d.entities.to_a
        next nil unless made.size == 1 && made[0].is_a?(Sketchup::Group)

        out = read(made[0], a)
        out if out.closed?
      end
    rescue StandardError => e
      Cricket.log(e)
      nil
    ensure
      @model.definitions.remove(d) if d&.valid?
    end

    # A profile with its hollows, already at the start of the path. own: makes the same without SketchUp, for its settings.
    def follow(loops, path, own)
      procedure(Sketchup::PROCEDURE_ID_FOLLOW_ME, {}) do |e|
        rows = loops.map { |l| l.map { |p| point(p) } }
        e.build { |b| b.add_face(rows[0], holes: rows[1..]) }
        e.add_edges(path.map { |p| point(p) })
      end.then do |made|
        next nil unless made&.size == 1 && made[0].is_a?(Sketchup::Group)

        out = read(made[0], own.())
        out if out.closed?
      end
    rescue StandardError => e
      Cricket.log(e)
      nil
    ensure
      clear
    end

    TURNS = { 'road' => 'roadlike', 'turn' => 'stairlike', 'keep' => 'none' }.freeze

    # Where n copies come, the first at `first`, step mm from one to the next. => transforms, or nil
    def along(path, first, step, n, turn)
      return nil if path.each_cons(2).any? { |a, b| (b.x - a.x).abs + (b.y - a.y).abs < 1e-6 } # on upright pieces SketchUp turns copies oddly

      return nil if turn == 'road' && path.size > 2 && (path[1].z - path[0].z).abs > 1e-6 # it leans copies over when the path starts on a slope

      made = procedure(Sketchup::PROCEDURE_ID_COPY_ALONG, { 'placement_mode' => 'entire_curve', 'distribution' => 'distance', 'distance' => (step * (1 - 1e-9)) * INCH,
                                                            'exact_spacing' => true, 'orientation' => TURNS.fetch(turn), 'margin_mode' => 'absolute', 'smooth_corners' => false }) do |e|
        @mark ||= @model.definitions.add('Cricket mark').tap { |d| d.entities.add_face([0, 0, 0], [0.1, 0, 0], [0, 0.1, 0]) }
        o, x, y, z = [V3::O].map { |p| point(first.point(p)) } + [V3::X, V3::Y, V3::Z].map { |v| first.vector(v).then { |q| Geom::Vector3d.new(q.x, q.y, q.z) } }
        e.add_instance(@mark, Geom::Transformation.axes(o, x, y, z))
        e.add_edges(path.map { |p| point(p) })
      end
      found = made.to_a.grep(Sketchup::ComponentInstance)
      return nil if found.size < n

      found.first(n).map do |i|
        t = i.transformation
        x, y, z = [t.xaxis, t.yaxis, t.zaxis].map { |v| V3.new(v.x.to_f, v.y.to_f, v.z.to_f) }
        Xform.new([x, y, z, V3.new(*t.origin.to_a.map { |v| v.to_f * 25.4 })])
      end
    rescue StandardError => e
      Cricket.log(e)
      nil
    ensure
      clear
      @model.definitions.remove(@mark) if @mark&.valid?
      @mark = nil
    end

    private

    # Fills a component with the block, gives it one of SketchUp's procedures and hands over what that made.
    def procedure(id, settings)
      self.class.work do
        @made = @model.definitions.add('Cricket tool')
        yield @made.entities
        @made.attach_procedure(id, settings)
        @made.entities.to_a # a fresh list: the old one still shows what went in
      end
    end

    def clear
      @model.definitions.remove(@made) if @made&.valid?
      @made = nil
    end

    def point(p) = Geom::Point3d.new(p.x * INCH, p.y * INCH, p.z * INCH)

    def add(entities, mesh)
      g = entities.add_group
      pts = mesh.verts.map { |p| Geom::Point3d.new(p.x * INCH, p.y * INCH, p.z * INCH) }
      g.entities.build do |b|
        mesh.faces.each_index do |f|
          if mesh.holes[f] || mesh.faces[f].size > 3
            loops = mesh.loops(f).map { |l| l.map { |i| pts[i] } }
            b.add_face(loops[0], holes: loops[1..])
          else
            b.add_face(mesh.faces[f].map { |i| pts[i] })
          end
        end
      end
      g
    end

    def read(group, like)
      xf = group.transformation
      ids = {}
      verts = []
      faces = []
      holes = {}
      group.entities.grep(Sketchup::Face).each do |f|
        loops = [f.outer_loop, *(f.loops - [f.outer_loop])].map do |l|
          l.vertices.map do |v|
            ids[v] ||= begin
              p = v.position.transform(xf)
              verts << V3.new(p.x.to_f * 25.4, p.y.to_f * 25.4, p.z.to_f * 25.4)
              verts.size - 1
            end
          end
        end
        holes[faces.size] = loops[1..] if loops.size > 1
        faces << loops[0]
      end
      like.rebuild(verts, faces, holes).compact.outward
    end
  end
end
