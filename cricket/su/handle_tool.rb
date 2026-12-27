# frozen_string_literal: true

module Cricket
  # Handles in the model: drag one, or click it and type. SketchUp gives clicks only to the active tool, so this is one.
  # Where the handles are is found by Handles::Finder.
  class HandleTool
    NEAR = 12      # pixels around a handle that take a click
    OUT = 34       # pixels from the shape to its handle
    LIVE = 150     # ms: a recipe that takes longer is rebuilt when the mouse rests or lets go. Until then an outline moves along
    RESTS = 1500   # ms: slower still, and it waits until the mouse lets go
    BLUE = [0, 110, 220].freeze
    ORANGE = [230, 120, 0].freeze

    class << self
      attr_accessor :current

      def on?(d = nil) = !@current.nil? && (d.nil? || @current.definition == d)

      # Shows the handles of this component, or puts them away again.
      def toggle(d)
        on?(d) ? d.model.select_tool(nil) : start(d)
      rescue CricketError => e
        UI.messagebox(e.message)
      end

      def start(d, chosen: nil)
        raise CricketError, 'No slider of this component has a handle yet. Open it in Cricket, right-click a slider and choose Handle in the model' if Handles.sliders(Host.graph(d)).empty?

        d.model.select_tool(new(d, instance(d), chosen))
        Sketchup.focus
      end

      # The copy that is selected, or else one that stands in the model itself.
      def instance(d)
        m = d.model
        i = m.selection.grep(Sketchup::ComponentInstance).find { |x| x.definition == d }
        return i if i

        i = d.instances.find { |x| x.parent == m } or raise CricketError, 'Select the component first'
        m.close_active while m.active_path
        i
      end
    end

    attr_reader :handles, :queue, :cost

    def definition = @d

    def initialize(definition, instance, chosen = nil)
      @d = definition
      @i = instance
      @last = chosen
      @evaluator = Evaluator.new
      @handles = []
      @queue = []
      @cost = Host.state(definition).report&.dig(:stats, :total_ms).to_f
    end

    def activate
      self.class.current = self
      search
      say
    end

    def resume(view) = (say; view.invalidate)

    def deactivate(view)
      self.class.current = nil if self.class.current == self
      [@looking, @soon, @rest].compact.each { |t| UI.stop_timer(t) }
      @queue = []
      view.invalidate
    end

    def enableVCB? = true

    def getExtents
      b = Geom::BoundingBox.new
      return b unless alive?

      b.add(@i.bounds.min, @i.bounds.max)
      @grab && @grab[:h].box(@grab[:shown])&.then { |ends| b.add(ends.map { |p| world(p) }) }
      b
    end

    # ---- the mouse

    def onMouseMove(_flags, x, y, view)
      return drag(x, y, view) if @grab

      k = near(x, y, view)
      return if k == @over

      @over = k
      view.invalidate
    end

    def onLButtonDown(_flags, x, y, view)
      follow
      id = near(x, y, view)
      @chosen = id
      if (h = handle(id))
        base, tip = spot(h, view)
        # The mouse holds the handle; the shape is always the same number of pixels away from it.
        @grab = { h: h, from: h.value, shown: h.value, made: h.value, ops: 0, moved: false, xy: [x, y], off: [x - base.x, y - base.y], dir: [tip.x - base.x, tip.y - base.y] }
      end
      say
      view.invalidate
    end

    def onLButtonUp(_flags, _x, _y, view)
      g = @grab or return
      rested
      make(g[:shown]) if g[:shown] != g[:made]
      @grab = nil
      follow
      say
      view.invalidate
    end

    def getMenu(menu, _flags = nil, x = nil, y = nil, view = nil)
      h = handle(x && near(x, y, view)) || handle(@chosen)
      if h
        menu.add_item("Put the handle of #{h.label} somewhere else") { UI.start_timer(0, false) { HandleSpotTool.ask(@d, h.id) } }
        menu.add_item("No handle for #{h.label}") { UI.start_timer(0, false) { drop(h.id) } }
        menu.add_separator
      end
      menu.add_item('Put the handles away') { Sketchup.active_model.select_tool(nil) }
    end

    # ---- the keyboard

    def onUserText(text, view)
      h = handle(@chosen) or return UI.beep
      v = Float(text.strip.tr(',', '.').sub(/\s*(mm|deg|°|%)\z/, ''), exception: false)
      return UI.beep unless v && (h.unit != 'mm' || v.positive? || h.min.negative?)

      change(h.id, v, join: false)
      follow
      say
      view.invalidate
    end

    # Escape lets go of a handle first; then it puts the handles away.
    def onCancel(_reason, view)
      if @grab
        g = @grab
        rested
        @grab = nil
        Sketchup.undo if g[:ops].positive?
        follow
      elsif @chosen
        @chosen = nil
      else
        return Sketchup.active_model.select_tool(nil)
      end
      say
      view.invalidate
    end

    # ---- drawing

    def draw(view)
      return leave unless alive?

      watch(view)
      outline(view) if @grab && @grab[:shown] != @grab[:made]
      spots(view).each do |h, base, tip|
        held = @grab && @grab[:h].id == h.id
        strong = held || @chosen == h.id
        view.line_stipple = ''
        view.line_width = 2
        view.drawing_color = Sketchup::Color.new(*(strong ? ORANGE : BLUE))
        view.draw2d(GL_LINES, [base, tip])
        r = held || @over == h.id ? 8 : 6
        view.draw2d(GL_POLYGON, (0...16).map { |i| Geom::Point3d.new(tip.x + (r * Math.cos(i * Math::PI / 8)), tip.y + (r * Math.sin(i * Math::PI / 8)), 0) })
        next unless strong || @over == h.id

        bend(view, h) if h.path
        view.draw_text(Geom::Point3d.new(tip.x + 14, tip.y - 8, 0), "#{h.label}  #{h.words(held ? @grab[:shown] : h.value)}", size: 12, bold: true, color: 'black')
      end
    end

    # Every handle with the two ends of its stem on the screen: [handle, on the shape, at the grip].
    def spots(view)
      done = []
      @handles.each do |h|
        base, tip = spot(h, view, @grab && @grab[:h].id == h.id ? h.place(@grab[:shown]) : h.at)
        next unless base

        # Two that would lie on each other: the second goes beside the first.
        side = Geom::Vector3d.new(base.y - tip.y, tip.x - base.x, 0)
        side.length = NEAR * 2
        tip = tip.offset(side) while done.any? { |_, _, t| t.distance(tip) < NEAR * 1.6 }
        done << [h, base, tip]
      end
      done
    end

    private

    def alive? = @d.valid? && @i.valid? && Host.cricket?(@d)
    def view = Sketchup.active_model.active_view

    # The component is gone, for example because undo took it away.
    def leave
      UI.start_timer(0, false) { Sketchup.active_model.select_tool(nil) if self.class.current == self }
    end

    def handle(id) = id && @handles.find { |h| h.id == id }
    def world(p) = Geom::Point3d.new(*p.to_a.map { |c| c / 25.4 }).transform(@i.transformation)
    def flat(x, y) = Geom::Point3d.new(x, y, 0)

    # ---- finding them

    # What the handles were found for. The recipe itself is kept in the component, the values of its controls beside it.
    def state = [@d.get_attribute(Host::DICT, 'recipe'), @d.get_procedure_parameters]

    def frame(graph) = graph.to_h['nodes'].map { |n| n['type'] == 'slider' ? n.merge('inputs' => n['inputs'].to_h.except('value', 'min', 'max'), 'pos' => nil) : n.merge('pos' => nil) }

    # Everything again. They come one by one, so SketchUp is not held up.
    def search
      g = Host.graph(@d)
      @state = state
      @frame = frame(g)
      @evaluator.kept = Host.state(@d).evaluator.kept # what the model shows, also behind a Freeze
      @finder = Handles::Finder.new(g, Shapes.context(@d, g), evaluator: @evaluator)
      @handles = []
      @trouble = nil
      @found_for = g.nodes.keys
      return leave if Handles.sliders(g).empty? # the last one was switched off
      return (@trouble = Handles::TOO_SLOW) if @cost > Handles::PATIENCE * 1000

      line_up(Handles.sliders(g))
    end

    def line_up(nodes)
      @queue = nodes.sort_by.with_index { |n, i| [n.id == @last ? 0 : 1, i] }.map(&:id)
      @total = @queue.size
      next_one
    end

    def next_one
      UI.stop_timer(@looking) if @looking
      @looking = UI.start_timer(0.01, false) do
        @looking = nil
        find_one if alive? && self.class.current == self
      end
    end

    def find_one
      return next_one if @grab

      id = @queue.shift or return
      h = @finder.handle(id)
      keep(h) if h
      @trouble = @finder.why.values.uniq.join('. ').then { |w| w.empty? || w.include?('too long') ? w : "#{w[0].upcase}#{w[1..]}. Choose it yourself on the canvas" } if @queue.empty?
      say
      view.invalidate
      next_one if @queue.any?
    end

    def keep(h) = @handles = [*@handles.reject { |x| x.id == h.id }, h].sort_by { |x| @found_for.index(x.id) || 0 }

    # After any change, here or elsewhere: the handles go along with the shape. => true when something had changed
    def follow
      return false unless alive?
      return false if state == @state

      g = Host.graph(@d)
      return (search; true) if frame(g) != @frame

      @state = state
      had = @handles
      waiting = @queue
      @handles = @finder.renew(g, had)
      lost = had.map(&:id) - @handles.map(&:id)
      line_up(Handles.sliders(g).select { |n| lost.include?(n.id) || waiting.include?(n.id) })
      true
    rescue CricketError => e
      @handles = []
      @trouble = e.message
      true
    end

    # Entity Info, the canvas and undo change the shape while this tool is on. Drawing may not take long, so it looks a moment later.
    def watch(view)
      return if @grab || @soon || (@seen && Time.now - @seen < 0.3)

      @seen = Time.now
      @soon = UI.start_timer(0, false) do
        @soon = nil
        if alive? && self.class.current == self && follow
          say
          view.invalidate
        end
      end
    end

    # ---- on the screen

    def way(h)
      return h.way if h.way

      a, b = h.path.each_cons(2).min_by { |(x, _), (y, _)| (((x + y) / 2.0) - h.value).abs }
      (b[1] - a[1]).then { |d| d.length < 1e-6 ? V3.new(0, 0, 1) : d.normalize }
    end

    def spot(h, view, at = h.at)
      p = world(at)
      return if view.camera.perspective? && (p - view.camera.eye).dot(view.camera.direction) <= 0

      a = view.screen_coords(p)
      b = view.screen_coords(p.offset(Geom::Vector3d.new(*way(h).to_a).transform(@i.transformation).normalize, view.pixels_to_model(OUT, p)))
      dx = b.x - a.x
      dy = b.y - a.y
      n = Math.hypot(dx, dy)
      dx, dy, n = 0, -1, 1 if n < 3 # it points at the viewer
      [flat(a.x, a.y), flat(a.x + (dx / n * OUT), a.y + (dy / n * OUT))]
    end

    def near(x, y, view)
      return if @handles.empty?

      d, id = spots(view).map { |h, _, t| [Math.hypot(t.x - x, t.y - y), h.id] }.min_by(&:first)
      id if d && d <= NEAR
    end

    # Where the shape will be, while a slow recipe has not been rebuilt yet.
    def outline(view)
      g = @grab
      view.line_width = 2
      view.line_stipple = '-'
      view.drawing_color = Sketchup::Color.new(*ORANGE)
      if (ends = g[:h].box(g[:shown]))
        l, h = ends.map(&:to_a)
        corner = ->(i) { world(V3.new(*3.times.map { |k| i[k].zero? ? l[k] : h[k] })) }
        view.draw(GL_LINES, (0..7).flat_map { |i| 3.times.filter_map { |k| [corner.(i), corner.(i | (1 << k))] if i[k].zero? } }.flatten)
      else
        view.draw(GL_LINES, [world(g[:h].at), world(g[:h].place(g[:shown]))])
      end
    end

    def bend(view, h)
      pts = h.path.map { |_, p| world(p) }
      view.line_width = 1
      view.drawing_color = Sketchup::Color.new(*ORANGE)
      view.draw(GL_LINE_STRIP, pts) if pts.size > 1
    end

    # ---- dragging

    def drag(x, y, view)
      g = @grab
      return if !g[:moved] && Math.hypot(x - g[:xy][0], y - g[:xy][1]) < 4

      g[:moved] = true
      px = x - g[:off][0]
      py = y - g[:off][1]
      v = g[:h].path ? on_bend(px, py, view) : on_line(x, y, px, py, view)
      return if v.nil? || v == g[:shown]

      g[:shown] = v
      Sketchup.vcb_value = g[:h].words(v)
      if @cost < LIVE then make(v)
      elsif @cost < RESTS
        rested
        @rest = UI.start_timer(0.25, false) do
          @rest = nil
          make(@grab[:shown]) if @grab && alive? && @grab[:shown] != @grab[:made]
        end
      end
      view.invalidate
    end

    def rested
      UI.stop_timer(@rest) if @rest
      @rest = nil
    end

    # The value for a mouse position, for a handle that goes along a straight line.
    def on_line(x, y, px, py, view)
      g = @grab
      h = g[:h]
      p = world(h.at)
      q = Geom.closest_points([p, Geom::Vector3d.new(*h.way.to_a).transform(@i.transformation)], view.pickray(px, py))&.first or return
      back = @i.transformation.inverse
      far = (q.transform(back) - p.transform(back)).to_a.each_with_index.sum { |c, i| c * h.way.to_a[i] } * 25.4
      # Past the place where the line vanishes, the ray meets it behind the viewer: the size stays as it is.
      to = ((x - g[:xy][0]) * g[:dir][0]) + ((y - g[:xy][1]) * g[:dir][1])
      h.dragged(g[:from], far) unless to * far < 0 && far.abs > 1
    end

    # The same along a bend: the closest place on the screen. A bend may cross itself, so a value close to the present one counts for more.
    def on_bend(px, py, view)
      h = @grab[:h]
      camera = view.camera
      pts = h.path.map { |v, p| [v, world(p)] }.reject { |_, p| camera.perspective? && (p - camera.eye).dot(camera.direction) <= 0 }.map { |v, p| [v, view.screen_coords(p)] }
      range = (h.max - h.min).to_f
      best = pts.each_cons(2).map do |(v, a), (w, b)|
        dx = b.x - a.x
        dy = b.y - a.y
        l = (dx * dx) + (dy * dy)
        t = l < 1e-9 ? 0.0 : ((((px - a.x) * dx) + ((py - a.y) * dy)) / l).clamp(0.0, 1.0)
        x = v + ((w - v) * t)
        [Math.hypot(a.x + (dx * t) - px, a.y + (dy * t) - py) + (60 * (x - @grab[:shown]).abs / range), x]
      end.min_by(&:first)
      best && h.snap(best[1])
    end

    # One drag is one step for undo, however often it is rebuilt.
    def make(v)
      t = Time.now
      change(@grab[:h].id, v, join: @grab[:ops].positive?)
      @cost = (Time.now - t) * 1000
      @grab[:made] = v
      @grab[:ops] += 1
    end

    def change(id, v, join:)
      g = Host.graph(@d)
      Handles.set(g.fetch(id), v)
      Host.replace(@d, g, join: join)
      Editor.dragged(@d, g[id])
    end

    def drop(id)
      g = Host.graph(@d).edit([{ 'op' => 'set', 'id' => id, 'handle' => nil }])
      Host.restyle(@d, g)
      Editor.settings_changed(@d, g, id, "#{g[id].title} has no handle any more")
      @chosen = @over = nil
      follow
      view.invalidate
    end

    # ---- words

    def say
      h = handle(@chosen)
      Sketchup.status_text =
        if h then "#{h.label}: drag, or type a value and press Enter. Escape lets go"
        elsif @queue.any? then "Looking for handles… #{@total - @queue.size} of #{@total}"
        elsif !@trouble.to_s.empty? then @trouble
        else 'Drag a handle, or click one and type. Right-click for more. Escape puts them away'
        end
      Sketchup.vcb_label = h ? h.label : ''
      Sketchup.vcb_value = h ? h.words(@grab ? @grab[:shown] : h.value) : ''
    end
  end

  # Places the handle of one slider: it shows every point that moves with it, and one click chooses.
  class HandleSpotTool < DimensionTool
    Point = Struct.new(:at, :kind, :spot)
    Source = Struct.new(:points)
    COLOUR = [0, 110, 220].freeze

    def self.ask(d, id)
      start(d, id)
    rescue CricketError => e
      UI.messagebox(e.message)
    end

    def self.start(d, id)
      g = Host.graph(d)
      n = g.fetch(id)
      raise CricketError, "#{n.title} is not a slider, so it cannot have a handle" unless n.type == 'slider'

      i = HandleTool.instance(d)
      finder = Handles::Finder.new(g, Shapes.context(d, g))
      list = finder.spots(id)
      raise CricketError, "Nothing in the model moves when #{n.title} changes a little, so there is no place for its handle" if list.empty?

      d.model.select_tool(new(d, id, finder, list, i))
      Sketchup.focus
    end

    def initialize(definition, id, finder, list, instance)
      @finder = finder
      super(definition, id, Source.new(list.map { |s| Point.new(s.at, s.mark.kind, s) }), instance.transformation, ["Click the point that #{Host.graph(definition)[id].title} should be dragged by. Escape stops"])
    end

    def onMouseMove(flags, x, y, view)
      super
      view.tooltip = '' if @over && @source.points[@over].kind == 'vertex'
    end

    def draw(view)
      view.drawing_color = Sketchup::Color.new(*COLOUR)
      dots = spots(view).compact.flat_map { |x, y, _| [[-2, -2], [3, -2], [3, 3], [-2, 3]].map { |a, b| Geom::Point3d.new(x + a, y + b, 0) } }
      view.draw2d(GL_QUADS, dots) if dots.any?
      super
    end

    private

    def value(_k) = nil

    def mark(view, k)
      p = view.screen_coords(@world[k])
      view.drawing_color = Sketchup::Color.new(230, 120, 0)
      view.draw2d(GL_QUADS, [[-6, -6], [6, -6], [6, 6], [-6, 6]].map { |x, y| Geom::Point3d.new(p.x + x, p.y + y, 0) })
    end

    def finish
      raise CricketError, 'The component is no longer in the model' unless @d.valid? && Host.cricket?(@d)

      g = Host.graph(@d).edit([{ 'op' => 'set', 'id' => @id, 'handle' => @finder.link(@source.points[@taken[0]].spot) }])
      Host.restyle(@d, g)
      Editor.settings_changed(@d, g, @id, "#{g[@id].title} has its handle there now")
      HandleTool.start(@d, chosen: @id)
    rescue StandardError => e
      Cricket.log(e) unless e.is_a?(CricketError)
      UI.messagebox("The handle is not placed. #{e.message}")
    end
  end
end
