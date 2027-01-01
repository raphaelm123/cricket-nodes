# frozen_string_literal: true

module Cricket
  # Writes Parts into SketchUp. Runs inside Procedure#run, where push/pull and
  # changing other procedural components are not possible, so everything goes
  # through Entities#build and plain definitions.
  #
  # Each Part becomes one component. An unchanged Part is reused as it is.
  #
  # SketchUp's Dynamic Components look through every object inside a new definition when it is added, copies of copies
  # included: seconds for a building, minutes for a town. An old definition that is filled again, or one that was still
  # empty when it was added, costs nothing. So definitions with copies in them come from the component itself, once
  # nothing uses them any more, or from `reserve`, which Host.create fills in a step of its own.
  # A part with a tag sits one component deeper: SketchUp can't save a procedural component as a file of its own when a
  # tag is on the things directly inside it. `Writer.pieces` gives the parts themselves.
  # Live recipes can recover their part maps after an undo. Export writers never stamp a model.
  class Writer
    INCH = 1 / 25.4
    FLAT = 0.02 # mm; SketchUp's own limit is 0.0254
    DICT = 'cricket'
    MANY_LINES = 40
    MAX_GROUPS = 1500 # beyond this, solids are merged into one body per part

    # A definition we made, the geometry it was made from (held so that its object ids
    # are not reused) and the shapes it places copies of.
    Kept = Struct.new(:definition, :source, :shapes) do
      # One validation per shared shape per write. Never carry validity across model edits.
      def usable?(checked)
        return checked[self] if checked.key?(self)

        checked[self] = definition.valid? && definition.entities.length.positive? &&
                        shapes.each_value.all? { |child| child.usable?(checked) }
      end
    end

    attr_reader :stats
    attr_writer :reserve

    def initialize
      @parts = {}
      @shapes = {}
      @reserve = []
    end

    def initialize_copy(other)
      super
      @history = @history&.dup
      @reserve = @reserve.dup
    end

    HISTORY = 4
    SESSION = Random.urandom(16).unpack1('H*').freeze
    Snapshot = Struct.new(:model, :owner, :parts, :shapes, :versions)

    def self.next_stamp
      @sequence = (@sequence || 0) + 1
      "#{SESSION}-#{@sequence}"
    end

    def self.stamp(d) = d.get_attribute(DICT, 'write_stamp')

    # Do no model work inside an observer. The stamp travels with the model,
    # including a rollback, whereas the session counter can only increase.
    def invalidate
      @parts = {}
      @shapes = {}
      @reserve = []
      @stats = @stamp = @open = nil
    end

    # A successful replacement has discarded this redo branch in SketchUp.
    # Do not keep the corresponding meshes alive in the four-entry history.
    def discard(stamp)
      @history&.delete(stamp) unless @stamp == stamp
    end

    def write_live(model, definition, parts)
      @history ||= {}
      stamp = Writer.stamp(definition)
      restored = restore(model, definition, stamp) if stamp != @stamp || (@into && @into != definition)
      stats = write(model, definition, parts)
      sole_names if stats[:drawing][:rebuilt].positive?
      @stamp = Writer.next_stamp
      definition.set_attribute(DICT, 'write_stamp', @stamp)
      # Kept records and their nested maps are immutable after a write. The
      # next write constructs new maps. Do not copy meshes or SketchUp objects.
      @open = @history[@stamp] = Snapshot.new(model, definition, @parts, @shapes)
      @history.shift while @history.size > HISTORY
      stats[:drawing][:restored] = !!restored
      stats
    rescue StandardError
      invalidate
      raise
    end

    # SketchUp gives changed definitions another GUID when it commits, so they are read when it reports that. Only the first
    # commit after a write is ours. A snapshot without versions is never restored.
    def committed
      return unless @open

      snapshot, @open = @open, nil
      snapshot.versions = (snapshot.parts.values + snapshot.shapes.values).map(&:definition).uniq.to_h { |d| [d, [d.guid, d.entities.length]] }
    rescue StandardError => e
      Cricket.log(e)
    end

    # The placed parts of a Cricket component, with their name, material and tag.
    def self.pieces(definition)
      definition.entities.grep(Sketchup::ComponentInstance).flat_map do |i|
        i.definition.get_attribute(DICT, 'holder') ? i.definition.entities.grep(Sketchup::ComponentInstance) : [i]
      end
    end

    # How many definitions with copies in them these parts need at most.
    def self.nests(parts)
      seen = {}
      walk = lambda do |geo|
        geo.each { |g| walk.(seen[g.shape.object_id] = g.shape) if g.is_a?(Instance) && !seen[g.shape.object_id] }
      end
      parts.each { |p| walk.(p.geometry) }
      parts.size + seen.each_value.count { |s| s.any?(Instance) }
    end

    def write(model, definition, parts)
      @model = model
      @into = definition
      @materials = {}
      @stats = { faces: 0, copies: 0, parts: 0, solids: 0 }
      started = clock
      checked = {}.compare_by_identity
      keys = parts.map { |part| key_of(part) }
      kept = {}
      keys.each do |key|
        previous = @parts[key]
        kept[key] = previous if previous&.usable?(checked)
      end
      old = Writer.pieces(definition).map(&:definition).uniq
      holders = definition.entities.grep(Sketchup::ComponentInstance).map(&:definition).uniq.select { |d| d.get_attribute(DICT, 'holder') }
      @loose = []
      if keys.any? { |key| !kept.key?(key) }
        @shapes = @shapes.select { |_, k| k.usable?(checked) }
        @needed = needed(parts)
        @spare = spare(old, kept)
      end
      prepared = clock
      rebuilt = 0
      timings = []
      fresh = parts.each_with_index.map do |part, index|
        key = keys[index]
        k = kept[key]
        if !k && !part.geometry.empty?
          @mesh_time = [0.0, 0.0]
          before = clock
          k = kept_part(part, kept, key)
          timings << [index, clock - before, *@mesh_time]
          rebuilt += 1 if k
        end
        [part, k]
      end
      built = clock
      # Always, also when every part can stay: SketchUp shows nothing at all when only the parts inside were drawn again, until
      # somebody clicks.
      definition.entities.clear!
      holders.each { |h| h.entities.clear! }
      cleared = clock
      counts = {}
      fresh.each do |part, k|
        next unless k

        into = part.tag ? holder(definition, holders.shift, part.name) : definition
        i = into.entities.add_instance(k.definition, IDENTITY)
        i.name = part.name.to_s
        i.material = material(part.material) if part.material
        i.layer = layer(part.tag) if part.tag
        @stats[:parts] += 1
        add_stats(k.definition, counts)
      end
      placed = clock
      holders.each { |h| @model.definitions.remove(h) if h.instances.empty? }
      @parts = kept
      # Keep reachable nested definitions too. A changed parent can still place
      # the same child shape even when no top-level part places it directly.
      @shapes = {}
      kept.each_value { |k| remember(k) }
      sweep((old - fresh.filter_map { |_, k| k&.definition }) | @loose | @reserve)
      @reserve = []
      finished = clock
      @stats[:drawing] = {
        prepared: milliseconds(prepared - started), built: milliseconds(built - prepared),
        cleared: milliseconds(cleared - built), placed: milliseconds(placed - cleared),
        cleanup: milliseconds(finished - placed), rebuilt: rebuilt, reused: @stats[:parts] - rebuilt,
        slowest: timings.max_by(8) { |_, elapsed| elapsed }.map do |i, elapsed, faces, edges|
          [i, milliseconds(elapsed), milliseconds(faces), milliseconds(edges)]
        end
      }
      @stats
    ensure
      @mesh_time = @needed = @spare = @placed = @loose = nil
    end

    private

    def restore(model, definition, stamp)
      invalidate
      saved = @history.delete(stamp)
      return false unless saved&.versions && saved.model == model && saved.owner == definition
      return false unless saved.versions.all? { |d, (guid, count)| d.valid? && d.guid == guid && d.entities.length == count }
      present = Writer.pieces(definition).to_h { |i| [i.definition, true] }
      return false unless present == saved.parts.values.to_h { |k| [k.definition, true] }

      @history[stamp] = saved # keep a frequently revisited starting point
      @parts, @shapes = saved.parts, saved.shapes
      true
    rescue StandardError
      false # a purged or otherwise inaccessible definition requires a complete redraw
    end

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    def milliseconds(seconds) = (seconds * 1000).round(1)

    def remember(part)
      part.shapes.each do |key, child|
        next if @shapes.key?(key)

        @shapes[key] = child
        remember(child)
      end
    end

    # Placed while it is still empty, for the sake of Dynamic Components (see the top).
    def holder(definition, old, name)
      h = old || @model.definitions.add('Part')
      h.set_attribute(DICT, 'holder', true)
      h.name = "#{name.to_s.empty? ? 'Part' : name} (tag)"
      definition.entities.add_instance(h, IDENTITY).name = name.to_s
      h
    end

    # ---- parts and shapes --------------------------------------------------

    def kept_part(part, kept, key)
      geo = part.geometry

      d = emptied(@spare[part.name.to_s]&.shift) || reserved(part.name) || new_definition(part.name)
      @placed = {}
      fill(d.entities, geo)
      if d.entities.length.zero?
        @model.definitions.remove(d) if d.instances.empty?
        return nil
      end
      d.set_attribute(DICT, 'part', part.name.to_s)
      kept[key] = Kept.new(d, geo, @placed)
    end

    def key_of(part) = [part.name, part.geometry.map(&:object_id)]

    # Definitions of changed parts that only this component uses, by name of the part.
    def spare(old, kept)
      (old - kept.values.map(&:definition))
        .select { |d| ours?(d) && d.count_instances == 1 }
        .group_by { |d| d.get_attribute(DICT, 'part').to_s }
    end

    def ours?(definition) = definition.valid? && !definition.get_attribute(DICT, 'made').nil?

    # Object ids of every shape in the new parts.
    def needed(parts)
      seen = {}
      walk = lambda do |geo|
        geo.each do |g|
          next if !g.is_a?(Instance) || seen[g.shape.object_id]

          seen[g.shape.object_id] = true
          walk.(g.shape)
        end
      end
      parts.each { |p| walk.(p.geometry) }
      seen
    end

    # A definition that nothing uses any more, for a shape with copies in it.
    def recycled(name)
      d = @loose.find { |x| ours?(x) && x.count_instances.zero? && !promised?(x) && x.entities.any?(Sketchup::ComponentInstance) }
      return unless d

      @loose.delete(d)
      @shapes.delete_if { |_, k| k.definition == d }
      emptied(d).tap { |x| x.name = name.to_s.empty? ? 'Part' : name.to_s }
    end

    def promised?(definition) = @shapes.any? { |key, k| @needed[key] && k.definition == definition }

    def emptied(definition)
      return unless definition

      @loose |= definition.entities.grep(Sketchup::ComponentInstance).map(&:definition).uniq
      definition.entities.clear!
      definition.delete_attribute(DICT, 'faces') # counted again
      definition
    end

    # The one component behind all copies of a shape. Shapes may contain copies themselves.
    def shape_definition(instance)
      shape = instance.shape
      key = shape.object_id
      k = @placed[key] || @shapes[key]
      if !k && shape.is_a?(Original) && (d = Picks.original(@model, shape)) && !Picks.holds?(d, @into)
        k = @shapes[key] = Kept.new(d, shape, {})
      end
      unless k
        outer = @placed
        @placed = {}
        name = instance.name || 'Piece'
        d = (shape.any?(Instance) && (recycled(name) || reserved(name))) || new_definition(name)
        fill(d.entities, shape)
        k = Kept.new(d, shape, @placed)
        @placed = outer
        if d.entities.length.zero?
          @model.definitions.remove(d)
          return nil
        end
        @shapes[key] = k
      end
      @placed[key] = k
      k.definition
    end

    def reserved(name)
      d = @reserve.shift
      d.name = name.to_s.empty? ? 'Part' : name.to_s if d
      d
    end

    def new_definition(name)
      d = @model.definitions.add(name.to_s.empty? ? 'Part' : name.to_s)
      d.set_attribute(DICT, 'made', true)
      d
    end

    # After an undo SketchUp can give a new definition a name that is taken. It corrects that at the next save, in an undo step of
    # its own, so that is done here first. Only definitions of ours get another name.
    def sole_names
      all = @model.definitions.group_by(&:name)
      all.select { |_, same| same.size > 1 }.each do |name, same|
        base = name.sub(/#\d+\z/, '')
        number = 1
        same.select { |d| d.get_attribute(DICT, 'made') || d.get_attribute(DICT, 'holder') }.last(same.size - 1).each do |d|
          number += 1 while all.key?("#{base}##{number}")
          d.name = "#{base}##{number}"
          all[d.name] = [d]
        end
      end
    end

    # Removes definitions of ours that nothing uses any more.
    def sweep(list)
      list.each do |d|
        next unless d.valid? && d.get_attribute(DICT, 'made') && d.instances.empty?

        inner = d.entities.grep(Sketchup::ComponentInstance).map(&:definition).uniq
        @model.definitions.remove(d)
        sweep(inner)
      end
    end

    def add_stats(d, counts)
      d.get_attribute(DICT, 'faces') || measure(d, counts)
      @stats[:faces] += d.get_attribute(DICT, 'faces', 0)
      @stats[:copies] += d.get_attribute(DICT, 'copies', 0)
      @stats[:solids] += d.get_attribute(DICT, 'solids', 0)
    end

    def measure(d, counts)
      faces, copies, solids = count(d, counts)
      d.set_attribute(DICT, 'faces', faces)
      d.set_attribute(DICT, 'copies', copies)
      d.set_attribute(DICT, 'solids', solids)
    end

    # Faces and copies as you see them, and separate solids; copies inside copies count too.
    def count(d, known)
      known[d] ||= begin
        own = copies = solids = inner = 0
        d.entities.each do |e|
          case e
          when Sketchup::Face then own += 1
          when Sketchup::Group
            inner += e.definition.entities.grep(Sketchup::Face).size
            solids += 1
          when Sketchup::ComponentInstance
            f, c, = count(e.definition, known)
            copies += 1 + c
            inner += f
          end
        end
        solids += 1 if own.positive? && copies.zero? && solids.zero?
        [own + inner, copies, solids]
      end
    end

    # ---- geometry ----------------------------------------------------------

    def fill(ents, geometry)
      meshes = []
      curves = []
      geometry.each do |g|
        case g
        when Mesh then meshes << g
        when Surface then meshes << g.to_mesh
        when Curve then curves << g
        when Instance
          d = shape_definition(g) or next
          i = ents.add_instance(d, transformation(g.xform))
          i.material = material(g.color) if g.color
        when V3 then ents.add_cpoint(point(g))
        end
      end
      # Separate solids get a group each, so touching ones don't fuse together.
      solids, sheets = meshes.partition { |m| m.faces.size > 3 }
      if solids.size > MAX_GROUPS || (solids.size == 1 && sheets.empty?)
        build(ents, meshes)
      else
        build(ents, sheets) unless sheets.empty?
        solids.each do |m|
          g = ents.add_group
          build(g.entities, [m.color && !m.mapping ? m.with(color: nil) : m])
          g.material = material(m.color) if m.color
        end
      end
      curves.size > MANY_LINES && ents.length.zero? ? add_lines(ents, curves) : curves.each { |c| add_curve(ents, c) }
    end

    # A drawing of hundreds of lines. One by one SketchUp compares each with all the others, which takes twenty times as long.
    def add_lines(ents, curves)
      made = []
      ents.build do |b|
        curves.each do |c|
          list = corners(c).each_cons(2).filter_map { |p, q| b.add_edge(p, q) }
          made << list if c.smooth && list.size > 1
        end
      end
      made.each { |list| ents.weld(list) if list.all? { |e| e.valid? && e.curve.nil? } }
    end

    def corners(curve)
      pts = curve.points.map { |p| point(p) }
      pts << pts.first if curve.closed && pts.size > 2
      pts.chunk_while { |a, b| a == b }.map(&:first)
    end

    def add_curve(ents, curve)
      pts = corners(curve)
      return if pts.size < 2

      curve.smooth ? ents.add_curve(pts) : ents.add_edges(pts)
    end

    def build(ents, meshes)
      soft = {}
      mapped = []
      start = clock
      ents.build do |b|
        meshes.each { |m| build_mesh(b, m, soft, mapped) }
      end
      @mesh_time[0] += clock - start if @mesh_time
      # Position after EntitiesBuilder finishes. A projection parallel to the
      # face collapses to a line, so leave those side faces at the default UV.
      mapped.each do |face, mat, mapping|
        next unless face.valid?
        a, b, c = mapping.map { |p| point(p) }
        normal = (b - a).cross(c - a)
        next unless normal.valid? && normal.normalize.dot(face.normal).abs > 1e-6
        uv = [a, Geom::Point3d.new(0, 0, 0), b, Geom::Point3d.new(1, 0, 0), c, Geom::Point3d.new(0, 1, 0)]
        raise CricketError, 'Cannot map this texture' unless face.position_material(mat, uv, true)
      end
      return if soft.empty?

      start = clock
      soften_edges(ents.grep(Sketchup::Edge), soft)
      @mesh_time[1] += clock - start if @mesh_time
    end

    def soften_edges(edges, soft)
      # Geometry is complete here. Setting edge flags does not move the faces.
      normals = {}
      edges.each do |e|
        f = e.faces
        next unless f.size == 2

        a, b = f
        limit = [soft[a] || 0, soft[b] || 0].max
        # Cladding uses 180 degrees. No diagonal lookup is needed in that case.
        forced = limit >= 180 || soft[[a, b]] || soft[[b, a]]
        next unless forced || limit.positive?

        na = normals[a] ||= a.normal
        nb = normals[b] ||= b.normal
        angle = na.angle_between(nb) * 57.29577951308232
        next unless forced || angle < limit

        e.soft = true
        e.smooth = true if angle < 60 # sharp corners lose their line but keep their shading
      end
    end

    # The checks run on our own numbers (mm): arithmetic on SketchUp Lengths is slow.
    def build_mesh(b, mesh, soft, mapped)
      verts = mesh.verts
      pts = Array.new(verts.size)
      at = ->(k) { pts[k] ||= point(verts[k]) }
      mat = mesh.color && material(mesh.color)
      if mesh.mapping && !mat&.texture
        raise CricketError, 'Choose an existing SketchUp material with a texture'
      end
      soften = mesh.soften.positive? && mesh.soften
      mesh.faces.each_with_index do |f, i|
        f = tidy(f, verts)
        next if f.size < 3

        if (holes = mesh.holes[i])
          inner = holes.map { |h| tidy(h, verts) }.reject { |h| h.size < 3 }
          made = [add_face(b, f.map(&at), inner.map { |h| h.map(&at) })]
        elsif f.size == 3 || flat?(f, verts)
          made = [add_face(b, f.map(&at))]
        else
          made = split(f, verts).map { |t| add_face(b, t.map(&at)) }
        end
        made.each do |face|
          next unless face

          face.material = mat if mat
          mapped << [face, mat, mesh.mapping] if mesh.mapping && mat&.texture
          soft[face] = soften if soften
        end
        made.compact.each_cons(2) { |x, y| soft[[x, y]] = true } if made.size > 1
      end
    end

    def add_face(b, loop_, holes = nil)
      holes && !holes.empty? ? b.add_face(loop_, holes: holes) : b.add_face(loop_)
    rescue ArgumentError
      nil # a sliver too thin for SketchUp
    end

    MIN2 = 0.03**2 # mm; closer points are one point to SketchUp

    def tidy(f, verts)
      n = f.size
      i = 0
      while i < n
        a = verts[f[i]]
        c = verts[f[i - 1]]
        dx = a.x - c.x
        dy = a.y - c.y
        dz = a.z - c.z
        if (dx * dx) + (dy * dy) + (dz * dz) < MIN2
          out = f.dup
          out.delete_at(i)
          return out.size < 3 ? out : tidy(out, verts)
        end
        i += 1
      end
      f
    end

    def flat?(f, verts)
      # Newell normal: steady for thin and concave outlines.
      nx = ny = nz = cx = cy = cz = 0.0
      q = verts[f[-1]]
      f.each do |k|
        p = verts[k]
        nx += (q.y - p.y) * (q.z + p.z)
        ny += (q.z - p.z) * (q.x + p.x)
        nz += (q.x - p.x) * (q.y + p.y)
        cx += p.x
        cy += p.y
        cz += p.z
        q = p
      end
      l = Math.sqrt((nx * nx) + (ny * ny) + (nz * nz))
      return true if l < 1e-9

      n = f.size
      cx /= n
      cy /= n
      cz /= n
      limit = FLAT * l
      f.all? do |k|
        p = verts[k]
        (((p.x - cx) * nx) + ((p.y - cy) * ny) + ((p.z - cz) * nz)).abs < limit
      end
    end

    # Bent quads split along the shorter diagonal; larger outlines fan out.
    def split(f, verts)
      if f.size == 4 && verts[f[1]].distance(verts[f[3]]) < verts[f[0]].distance(verts[f[2]])
        [[f[1], f[2], f[3]], [f[1], f[3], f[0]]]
      else
        (1...(f.size - 1)).map { |i| [f[0], f[i], f[i + 1]] }
      end
    end

    # ---- small conversions ---------------------------------------------------

    def point(p) = Geom::Point3d.new(p.x * INCH, p.y * INCH, p.z * INCH)

    def transformation(x)
      Geom::Transformation.new([x.x.x, x.x.y, x.x.z, 0.0, x.y.x, x.y.y, x.y.z, 0.0,
                                x.z.x, x.z.y, x.z.z, 0.0, x.o.x * INCH, x.o.y * INCH, x.o.z * INCH, 1.0])
    end

    def material(name)
      return nil if name.nil? || name.empty?

      @materials[name] ||= (kind = Matter.read(name)) ? finish(kind, name) : begin
        hex = name[/\A#?\h{6}(\h{2})?\z/]
        label = hex ? "Cricket ##{hex.delete('#').downcase}" : name
        @model.materials[label] || new_material(label, hex)
      end
    end

    def new_material(label, hex)
      m = @model.materials.add(label)
      m.alpha = hex.delete('#')[6, 2].hex / 255.0 if hex && hex.delete('#').size == 8
      m.color = hex ? "##{hex.delete('#')[0, 6]}" : begin
        Sketchup::Color.new(label)
      rescue ArgumentError
        '#cccccc'
      end
      m
    end

    # A material of ours keeps its name while its values change. Another one of that name gets a number.
    def finish(kind, spec)
      owner = @into&.persistent_id || 0
      list = @model.materials
      label = kind.name
      n = 1
      while (m = list[label]) && m.get_attribute('cricket', 'spec') != spec && m.get_attribute('cricket', 'owner') != owner
        label = "#{kind.name} #{n += 1}"
      end
      return m if m && m.get_attribute('cricket', 'spec') == spec

      m = list.add(label) if m.nil? || @materials.value?(m)
      m.color = kind.hex
      m.alpha = kind.alpha
      if m.respond_to?(:metalness_enabled=)
        m.metalness_enabled = true
        m.metallic_factor = kind.metal
        m.roughness_enabled = true
        m.roughness_factor = kind.rough
      end
      if kind.glow.positive?
        m.set_attribute('Enscape.Material', 'MaterialData', Matter.enscape(kind))
      elsif m.get_attribute('cricket', 'spec') # it may have been a lamp before
        m.delete_attribute('Enscape.Material')
      end
      m.set_attribute('cricket', 'spec', spec)
      m.set_attribute('cricket', 'owner', owner)
      m
    end

    def layer(name) = @model.layers[name] || @model.layers.add(name)
  end
end
