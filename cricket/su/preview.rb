# frozen_string_literal: true

module Cricket
  # Highlights the results of nodes in the SketchUp view, with the position in the list beside them if wanted.
  class PreviewOverlay < Sketchup::Overlay
    def initialize = super('cricket.preview', 'Cricket preview')

    attr_accessor :lines, :points, :triangles, :bounds, :labels

    def draw(view)
      return unless @lines

      view.line_width = 2
      unless @triangles.empty?
        view.drawing_color = Sketchup::Color.new(255, 122, 26, 70)
        view.draw(GL_TRIANGLES, @triangles)
      end
      unless @lines.empty?
        view.drawing_color = Sketchup::Color.new(255, 98, 0)
        view.draw(GL_LINES, @lines)
      end
      number(view) if @labels && !@labels.empty?
      return if @points.empty?

      view.draw_points(@points, size: 8, style: Sketchup::View::DRAW_FILLED_CIRCLE, color: Sketchup::Color.new(255, 98, 0)) rescue view.draw_points(@points, 8, 2, 'orange') # rubocop:disable Style/RescueModifier
    end

    def number(view)
      @labels.each do |p, text|
        q = view.screen_coords(p)
        next if q.x.negative? || q.y.negative? || q.x > view.vpwidth || q.y > view.vpheight

        view.draw_text(Geom::Point3d.new(q.x + 6, q.y - 14, 0), text, size: 10, bold: true, color: Sketchup::Color.new(150, 50, 0))
      end
    end

    def getExtents = @bounds || Geom::BoundingBox.new
  end

  module Preview
    LIMIT = 60_000
    LABELS = 600
    ARROW = 80 # mm, for directions without a size of their own

    module_function

    # nodes: ids. numbers: write the position in the list beside each item.
    def show(nodes, definition = nil, numbers: false)
      @nodes = Array(nodes)
      @numbers = numbers
      @definition = definition
      refresh(definition)
    end

    def refresh(definition)
      return if definition != @definition || (@nodes.to_a.empty? && @overlay.nil?)

      o = overlay or return
      o.lines = []
      o.points = []
      o.triangles = []
      o.labels = []
      o.bounds = Geom::BoundingBox.new
      if @nodes.to_a.any? && definition && Host.cricket?(definition)
        s = Host.state(definition)
        inst = definition.instances.first
        tr = inst ? inst.transformation : IDENTITY
        @nodes.each { |id| node(id, s, tr, o) }
      end
      Sketchup.active_model.active_view.invalidate
    end

    def node(id, state, tr, o)
      vals = state.result&.values&.dig(id) or return
      ports = state.graph[id]&.spec&.outputs or return
      vals.each do |k, v|
        next arrows(v, vals.values_at(*ports.keys.select { |x| %i[point plane].include?(ports[x].type) }), tr, o) if ports[k]&.type == :vector

        walk(v, Xform.identity, tr, o)
      end
      return unless @numbers

      # One output is enough: the others are in the same order.
      k = ports.keys.find { |x| !%i[number int bool text color vector].include?(ports[x].type) && ![nil, []].include?(vals[x]) }
      count(vals[k], [], tr, o) if k
    end

    # Directions start at the points of the same node when there is one for each, otherwise at the origin.
    def arrows(value, places, tr, o)
      vs = [value].flatten.compact
      at = places.map { |x| [x].flatten.compact }.find { |x| x.size == vs.size } || []
      vs.first(5000).each_with_index do |v, i|
        next if v.length < 1e-9

        p = at[i].is_a?(Frame) ? at[i].origin : at[i] || V3::O
        w = v.length <= 1.001 ? v.normalize * ARROW : v
        side = w.cross(w.normalize.z.abs > 0.9 ? V3::X : V3::Z).normalize * (w.length * 0.08)
        tip = p + w
        [[p, tip], [tip, p + (w * 0.82) + side], [tip, p + (w * 0.82) - side]].each { |a, b| o.lines << place(a, tr, o) << place(b, tr, o) }
      end
    end

    def count(v, path, tr, o)
      return if o.labels.size >= LABELS
      return v.each_with_index { |x, i| count(x, path + [i], tr, o) } if v.is_a?(Array)

      p = middle(v) and o.labels << [place(p, tr, o), path.empty? ? '0' : path.join('.')]
    end

    def middle(v)
      case v
      when V3 then v
      when Frame then v.origin
      when Curve then v.closed ? v.points.sum(V3::O) * (1.0 / v.points.size) : v.points[v.points.size / 2]
      when Surface then middle(v.to_mesh)
      when Mesh then v.verts.empty? ? nil : v.verts.sum(V3::O) * (1.0 / v.verts.size)
      when Instance then [v.shape].flatten.first&.then { |s| m = middle(s) and v.xform.point(m) }
      end
    end

    def place(p, tr, o)
      r = Geom::Point3d.new(p.x / 25.4, p.y / 25.4, p.z / 25.4).transform(tr)
      o.bounds.add(r)
      r
    end

    def overlay
      m = Sketchup.active_model or return
      return @overlay if @overlay&.valid? && @overlay_model == m

      @overlay = PreviewOverlay.new
      m.overlays.add(@overlay)
      @overlay.enabled = true
      @overlay_model = m
      @overlay
    rescue ArgumentError
      @overlay = m.overlays.find { |x| x.overlay_id == 'cricket.preview' }
    end

    def walk(v, xf, tr, o)
      return if o.lines.size > LIMIT || o.triangles.size > LIMIT

      pt = ->(p) { place(xf.point(p), tr, o) }
      case v
      when Array then v.each { |x| walk(x, xf, tr, o) }
      when V3 then o.points << pt.(v)
      when Frame
        c = pt.(v.origin)
        [v.x, v.y, v.z * 2].each { |a| o.lines << c << pt.(v.origin + (a * 60)) }
      when Curve
        ps = v.points.map(&pt)
        ps << ps.first if v.closed
        ps.each_cons(2) { |a, b| o.lines << a << b }
      when Surface then walk(v.to_mesh, xf, tr, o)
      when Mesh
        ps = v.verts.map(&pt)
        v.faces.each_with_index do |f, i|
          f.each_with_index { |a, k| o.lines << ps[a] << ps[f[k - 1]] }
          (1...(f.size - 1)).each { |k| o.triangles << ps[f[0]] << ps[f[k]] << ps[f[k + 1]] } unless v.holes[i]
        end
      when Instance then walk(v.shape, xf * v.xform, tr, o)
      when Part then walk(v.geometry, xf, tr, o)
      end
    end
  end

  # Boxes where parts will be, while a slider of a slow recipe is dragged.
  class PeekOverlay < Sketchup::Overlay
    def initialize = super('cricket.peek', 'Cricket while dragging')

    attr_accessor :lines

    def draw(view)
      return if @lines.nil? || @lines.empty?

      view.line_width = 2
      view.line_stipple = '-'
      view.drawing_color = Sketchup::Color.new(255, 98, 0)
      view.draw(GL_LINES, @lines)
    end

    def getExtents = Geom::BoundingBox.new.tap { |b| @lines&.each { |p| b.add(p) } }
  end

  module Peek
    # Each corner belongs to three edges. Transform it only once per box.
    BOX_LINES = (0..7).flat_map do |k|
      3.times.filter_map { |a| [k, k | (1 << a)] if k[a].zero? }
    end.flatten.freeze
    MANY = 1500 # boxes; a part of more copies gets one box around all of them

    module_function

    def show(definition, parts, before)
      same = before.flat_map(&:geometry).to_h { |g| [g.object_id, true] }
      i = definition.instances.first or return
      tr = i.transformation
      lines = parts.flat_map do |p|
        fresh = p.geometry.reject { |g| same[g.object_id] }
        (fresh.size > MANY ? [fresh] : fresh.map { |g| [g] }).flat_map { |list| edges(list, tr) }
      end
      o = overlay or return
      o.lines = lines
      definition.model.active_view.invalidate
    end

    def edges(geometry, tr)
      low, high = Paper.bounds([Part.new(name: '', geometry: geometry)])
      return [] unless low

      l = low.to_a
      h = high.to_a
      corners = Array.new(8) do |k|
        Geom::Point3d.new(*3.times.map { |a| (k[a].zero? ? l[a] : h[a]) / 25.4 }).transform(tr)
      end
      corners.values_at(*BOX_LINES)
    end

    def clear
      return if @overlay.nil? || !@overlay.valid? || @overlay.lines.to_a.empty?

      @overlay.lines = []
      Sketchup.active_model.active_view.invalidate
    end

    def overlay
      m = Sketchup.active_model or return
      return @overlay if @overlay&.valid? && @model == m

      @overlay = PeekOverlay.new
      m.overlays.add(@overlay)
      @overlay.enabled = true
      @model = m
      @overlay
    rescue ArgumentError
      @overlay = m.overlays.find { |x| x.overlay_id == 'cricket.peek' }
    end
  end
end
