# frozen_string_literal: true

require_relative '../geom/snap_source'

module Cricket
  # Click two points of what a recipe shows, for a Dimension node, or three for an Angle dimension. It holds on to corners, middles of edges and centres
  # of round holes, near the mouse.
  class DimensionTool
    NEAR = 14 # pixels
    COLOURS = { 'corner' => [0, 150, 80], 'middle' => [0, 140, 200], 'centre' => [200, 40, 120] }.freeze

    STEPS = {
      'dimension' => ['Click the first point of the dimension: a corner, the middle of an edge or the centre of a hole', 'Click the second point of the dimension. Escape: choose the first point again'],
      'dimension_angle' => ['Click the corner where the two sides of the angle meet', 'Click a point on the first side. Escape: go back', 'Click a point on the second side. Escape: go back']
    }.freeze

    def self.start(d, id)
      g = Host.graph(d)
      raise CricketError, "'#{id}' is not a Dimension node" unless STEPS.key?(g[id]&.type)

      Host.report(d)
      r = Host.state(d).result or raise CricketError, 'This recipe gave no result yet'
      place = d.instances.find { |i| i.parent == d.model } or raise CricketError, 'Place the component in the model first'
      d.model.close_active while d.model.active_path
      d.model.select_tool(new(d, id, SnapSource.new(g, r, id), place.transformation, STEPS[g[id].type]))
      Sketchup.focus
    end

    def initialize(definition, id, source, place, steps)
      @steps = steps
      @taken = []
      @d = definition
      @id = id
      @source = source
      @world = source.points.map { |p| Geom::Point3d.new(*p.at.to_a.map { |v| v / 25.4 }).transform(place) }
    end

    def activate = say
    def resume(view) = (say; view.invalidate)
    def deactivate(view) = view.invalidate
    def getExtents = Geom::BoundingBox.new.add(@world)

    def onMouseMove(_flags, x, y, view)
      k = nearest(x, y, view)
      return if k == @over && @mouse && @taken.empty?

      @over = k
      @mouse = [x, y]
      view.tooltip = k ? Snapping::KINDS[@source.points[k].kind].capitalize : ''
      view.invalidate
    end

    def onLButtonDown(_flags, x, y, view)
      k = nearest(x, y, view) or return UI.beep
      return UI.beep if @taken.include?(k)

      @taken << k
      return finish if @taken.size == @steps.size

      say
      view.invalidate
    end

    # Escape: first the last point goes, then the tool.
    def onCancel(_reason, view)
      if @taken.any?
        @taken.pop
        say
        view.invalidate
      else
        @d.model.select_tool(nil)
      end
    end

    def draw(view)
      spots(view)
      view.line_width = 2
      if @taken.any? && (@over || @mouse)
        view.drawing_color = Sketchup::Color.new(30, 30, 30)
        to = @over ? view.screen_coords(@world[@over]) : Geom::Point3d.new(*@mouse, 0)
        from = view.screen_coords(@world[@taken[0]])
        ends = @taken.drop(1).map { |k| view.screen_coords(@world[k]) } + [to]
        ends.each { |q| view.draw2d(GL_LINES, [flat(from), flat(q)]) }
        if @over && !@taken.include?(@over) && (words = value(@over))
          view.draw_text(Geom::Point3d.new(((from.x + to.x) / 2) + 10, (from.y + to.y) / 2, 0), words, size: 12, bold: true, color: 'black')
        end
      end
      [*@taken, @over].compact.uniq.each { |k| mark(view, k) }
    end

    private

    def flat(p) = Geom::Point3d.new(p.x, p.y, 0)

    def say
      Sketchup.status_text = @steps[@taken.size]
    end

    # What the dimension will say when this point is clicked.
    def value(k)
      at = [*@taken, k].map { |i| @source.points[i].at }
      return if at.size < @steps.size
      return "#{Drawings.number((at[1] - at[0]).to_a.map(&:abs).max)} mm" if at.size == 2

      "#{Drawings.number(Dimension.new(a: at[1], b: at[2], corner: at[0], kind: :angle).length)}°"
    end

    def mark(view, k)
      p = view.screen_coords(@world[k])
      view.drawing_color = Sketchup::Color.new(*COLOURS[@source.points[k].kind])
      view.draw2d(GL_QUADS, [[-5, -5], [5, -5], [5, 5], [-5, 5]].map { |x, y| Geom::Point3d.new(p.x + x, p.y + y, 0) })
    end

    # Where the points are on the screen; worked out again only when the view changed.
    def spots(view)
      c = view.camera
      key = [c.eye.to_a, c.target.to_a, c.up.to_a, c.perspective? ? c.fov : c.height, view.vpwidth, view.vpheight]
      return @spots if @key == key

      @key = key
      eye = c.eye
      way = c.direction
      @spots = @world.map do |p|
        depth = (p - eye).dot(way)
        next if c.perspective? && depth <= 0

        q = view.screen_coords(p)
        [q.x, q.y, depth]
      end
    end

    # The closest to the mouse; of points that lie behind each other, the one in front.
    def nearest(x, y, view)
      near = spots(view).each_with_index.filter_map do |q, k|
        next if q.nil? || (q[0] - x).abs > NEAR || (q[1] - y).abs > NEAR

        r = Math.hypot(q[0] - x, q[1] - y)
        [r, q[2], k] if r <= NEAR
      end
      return if near.empty?

      least = near.min[0]
      near.select { |r, _, _| r <= least + 3 }.min_by { |_, depth, _| depth }[2]
    end

    def finish
      raise CricketError, 'The component is no longer in the model' unless @d.valid? && Host.cricket?(@d)

      g = Host.graph(@d)
      raise CricketError, 'The Dimension node is gone' unless g[@id]

      points = @taken.map { |i| @source.points[i] }
      @source.fill(g, @id, *points)
      @d.model.select_tool(nil)
      Editor.picked(@d, g, @id, "Picked: #{points.map { |q| Snapping::KINDS[q.kind] }.join(', ')}")
    rescue StandardError => e
      Cricket.log(e) unless e.is_a?(CricketError)
      UI.messagebox("The points are not used. #{e.message}")
    end
  end
end
