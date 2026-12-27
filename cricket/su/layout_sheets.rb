# frozen_string_literal: true

require 'tmpdir'
require 'fileutils'

module Cricket
  # Makes the LayOut file that a Drawings node asks for. LayOut does not draw what a procedure made, so every view is
  # of a small SketchUp file with a plain copy in it. LayOut keeps its own copy of those files inside the document.
  module LayoutSheets
    TYPE = 'drawing_set'
    PREFIX = 'cricket_sheets_'
    IN = 25.4
    TURN = [[1, 0, 0], [0, 0, 1], [0, -1, 0]].freeze # a part lying flat, stood up to face the reader
    GREY = [120, 120, 120].freeze
    MANY = 3000 # faces. LayOut takes long to draw lines over a picture of more, so it gets only the picture
    LINES = 25_000 # faces. Finding the hidden lines of more takes minutes for each view
    INKS = { 'CUT' => [200, 0, 0], 'ENGRAVE' => [0, 60, 200], 'SHEET' => GREY, frame: [0, 0, 0], shape: [0, 0, 0], leader: GREY, angle: [0, 0, 0] }.freeze

    module_function

    def nodes(graph) = graph.nodes.each_value.select { |n| n.type == TYPE }

    def possible? = defined?(Layout::Document) ? true : false

    # From the button: asks where, and says what went wrong.
    def ask(d, id)
      n = Host.graph(d)[id] or raise CricketError, "There is no node '#{id}'"
      order(d, id)
      name = (n.label || d.name).gsub(/[^\w -]/, '').strip
      file = UI.savepanel('Save the drawings (.layout or .pdf)', nil, "#{name.empty? ? 'drawings' : name}.layout") or return
      file += '.layout' unless file.match?(/\.(layout|pdf)\z/i)
      Sketchup.status_text = 'Cricket is making the drawings. This can take a minute.'
      r = save(d, id, file)
      UI.messagebox("#{r[:pages]} pages saved in #{File.basename(file)}.#{" #{r[:notes].join(' ')}" if r[:notes].any?}")
      UI.openURL("file:///#{file.tr('\\', '/')}") if r[:pages].positive?
      file
    rescue CricketError, SystemCallError, ArgumentError => e
      UI.messagebox("The drawings are not saved. #{e.message}")
      nil
    rescue StandardError => e
      Cricket.log(e)
      UI.messagebox("The drawings are not saved: #{e.message}")
      nil
    end

    # What the node wants drawn.
    def order(d, id)
      r = Host.for_files(d)
      raise CricketError, r.errors[id] if r&.errors&.key?(id)

      o = [r&.values&.dig(id, :drawing)].flatten.compact
      raise CricketError, "'#{id}' is not a Drawing sheet node with a result" if o.empty?
      raise CricketError, 'This node makes several sets at once. Give it single values' if o.size > 1

      o[0]
    end

    def save(d, id, file)
      raise CricketError, 'This SketchUp has no LayOut tools. They come with SketchUp Pro and Studio on a computer' unless possible?

      order(d, id).then { |want| make(d, want, [file]) }
    end

    # want: a Drawings::Set. One set can be saved as LayOut and as PDF.
    def make(d, want, files)
      dir = Dir.mktmpdir('cricket')
      without_shadows(d.model) { Sheets.new(d, want, dir).save(files) }
    ensure
      FileUtils.remove_entry(dir, true) if dir
    end

    # The shadows of the model would lie across the plan and be cut off at the edge of each view.
    def without_shadows(model)
      return yield unless model.shadow_info['DisplayShadows']

      begin
        shadows(model, false)
        yield
      ensure
        shadows(model, true)
      end
    end

    def shadows(model, on)
      model.start_operation('Cricket drawings', true, false, true)
      model.shadow_info['DisplayShadows'] = on
      model.commit_operation
    end

    class Sheets
      def initialize(d, want, dir)
        @d = d
        @want = want
        @dir = dir
        @files = {}
        @faces = {}
        @notes = []
      end

      def save(files)
        g = Host.graph(@d)
        set = @want.dup
        r = Host.for_files(@d)
        Draft.complete!(Draft.full(g), r) if r && (set.views.any? || set.states)
        @full = r.parts if r && (Draft.on?(Host.state(@d).graph) || !Host.state(@d).result.up_to_date?) # the model shows less than the drawings need
        @low, @high = Paper.bounds(r&.parts || [])
        raise CricketError, 'This recipe shows no geometry yet' if @low.nil? && (set.views.any? || set.parts.to_a.empty?)

        @low ||= V3::O
        @high ||= V3::O
        set.box = (@high - @low).to_a
        set.centre = (@low + @high) * 0.5
        set.controls = Drawings.settings(g) if set.controls
        set.states = set.states ? states(g) : []
        pages = set.pages
        doc = Layout::Document.new
        info = doc.page_info
        w, h = Drawings::PAPERS.fetch(set.paper)
        info.width = w / IN
        info.height = h / IN
        doc.units = Layout::Document::DECIMAL_MILLIMETERS
        @layer = doc.layers.first
        pages.each_with_index do |p, k|
          page = k.zero? ? doc.pages.first : doc.pages.add(p.name)
          page.name = p.name
          p.marks.each { |m| [draw(m)].flatten.compact.each { |e| doc.add_entity(e, @layer, page) } }
        end
        files.each { |f| f.match?(/\.pdf\z/i) ? doc.export(f) : doc.save(f) }
        { file: files[0], pages: pages.size, notes: @notes }
      end

      private

      def mm(box) = [box.width, box.height, box.depth].map { |v| v * IN }

      # ---- the small SketchUp files --------------------------------------------

      def model = @d.model

      # A plain definition, filled by the block, saved, and gone again.
      def plain(name)
        file = File.join(@dir, "#{name}.skp")
        model.start_operation('Cricket drawings', true)
        begin
          w = model.definitions.add('Cricket drawing')
          yield w
          @faces[file] = faces(w)
          raise CricketError, 'The drawing file could not be written' unless w.save_as(file)
        ensure
          model.abort_operation
        end
        file
      end

      # Faces as you see them, copies included.
      def faces(definition, known = {})
        known[definition] ||= definition.entities.sum do |e|
          case e
          when Sketchup::Face then 1
          when Sketchup::Group, Sketchup::ComponentInstance then faces(e.definition, known)
          else 0
          end
        end
      end

      def file_of(what, dir = nil)
        rolled = dir if ROLLED.key?(dir)
        @files[what.is_a?(Drawings::PartSheet) ? [what.object_id, rolled] : what] ||=
          case what
          when :model then plain('model') { |w| copy(w, aim - middle) }
          when :section then cuts_shown { plain('section') { |w| cut(w) } }
          when Drawings::PartSheet then plain("part_#{@files.size}") { |w| part(w, what, rolled) }
          else raise CricketError, "Nothing to show for #{what.inspect}"
          end
      end

      def middle = Geom::Point3d.new(*((@low + @high) * 0.5).to_a.map { |v| v / IN })

      def copy(into, by)
        t = Geom::Transformation.new(by)
        if @full
          Writer.new.write(model, into, @full)
          into.entities.transform_entities(t, into.entities.to_a)
          raise CricketError, 'This recipe shows no geometry yet' if into.entities.length.zero?

          return
        end
        Writer.pieces(@d).each do |i|
          n = into.entities.add_instance(i.definition, t * i.transformation)
          n.material = i.material
          n.layer = i.layer
        end
        raise CricketError, 'This recipe shows no geometry yet' if into.entities.length.zero?
      end

      # LayOut follows the display settings that are saved in the file: with section cuts switched off it would show the uncut model.
      def cuts_shown
        o = model.rendering_options
        was = o['DisplaySectionCuts']
        o['DisplaySectionCuts'] = true unless was
        yield
      ensure
        o['DisplaySectionCuts'] = was unless was
      end

      # Cut open from front to back at the asked share of the depth. The half behind the cut stays.
      def cut(into)
        copy(into, aim - middle)
        y = aim.y + ((@high.y - @low.y) / IN * (@want.section - 0.5))
        s = into.entities.add_section_plane([Geom::Point3d.new(aim.x, y, aim.z), Y_AXIS])
        into.entities.active_section_plane = s if s
      end

      def part(into, sheet, rolled = nil)
        stand = Xform.new([V3[1, 0, 0], V3[0, 0, 1], V3[0, -1, 0], V3[*aim.to_a.map { |v| v * IN }]])
        Writer.new.write(model, into, [Part.new(name: sheet.name, geometry: [sheet.geometry.transform(rolled ? stand * Drawings::Sides::ROLL[rolled] : stand)], material: sheet.material)])
      end

      # Every saved setting is worked out apart from the model, so the component itself does not change.
      def states(graph)
        graph.states.map do |s|
          g = Graph.load(Draft.full(graph).to_h) # the pages show everything, also while the model shows a draft
          States.load(g, s['name'])
          r = Evaluator.new.run(g, Shapes.context(@d, g))
          raise CricketError, "The settings '#{s['name']}' give an error: #{r.errors.values.first || 'nothing is shown'}" if r.parts.empty? || r.errors.any? # never a page with parts missing

          size = nil
          first = plain("state_#{@files.size}") do |w|
            Writer.new.write(model, w, r.parts)
            b = w.bounds
            size = mm(b)
            w.entities.transform_entities(Geom::Transformation.new(aim - b.center), w.entities.to_a)
          end
          @files[[:state, s['name']]] = first
          [s['name'], size, Drawings.settings(g)]
        end
      end

      # ---- where LayOut looks --------------------------------------------------

      VIEWS = { front: :FRONT_VIEW, top: :TOP_VIEW, left: :LEFT_VIEW, iso: :ISO_VIEW, back: :FRONT_VIEW, bottom: :FRONT_VIEW }.freeze
      ROLLED = { back: true, bottom: true }.freeze # these parts are turned over first, and then seen from the front

      # The standard views of LayOut turn around a point that depends on the template, near this one.
      def aim
        @aim ||= begin
          size = 0.05
          f = plain('aim') { |w| w.entities.add_line([-1, -1, -1], [1, 1, 1]) }
          a, b = %i[front top].map { |v| miss(f, v, size, ORIGIN) }
          Geom::Point3d.new(-a[0] / size, b[1] / size, a[1] / size)
        end
      end

      def viewport(file, dir, scale, box)
        v = Layout::SketchUpModel.new(file, box)
        v.view = Layout::SketchUpModel.const_get(VIEWS.fetch(dir))
        v.perspective = false
        v.scale = scale.to_f
        v
      end

      # How far this point is from the middle of the view, in inches on paper.
      def miss(file, dir, scale, point)
        v = viewport(file, dir, scale, Geom::Bounds2d.new(0, 0, 2, 2))
        v.render
        p = v.model_to_paper_point(point)
        [p.x.to_f - 1, p.y.to_f - 1]
      end

      # A larger frame makes up for what LayOut looks past the middle, and a mask shows only what was asked for.
      def view(m)
        f = file_of(m.file, m.dir)
        w = m.w / IN
        h = m.h / IN
        x = m.x / IN
        y = m.y / IN
        frame = Geom::Bounds2d.new(x - (w / 2), y - (h / 2), w, h)
        # Where LayOut looks is the same for every way of drawing, and a plain picture is by far the quickest.
        v = dress(viewport(f, m.dir, m.scale, frame), Layout::SketchUpModel::RASTER_RENDER)
        at = v.model_to_paper_point(aim)
        dx = at.x.to_f - x
        dy = at.y.to_f - y
        if [dx, dy].any? { |d| d.abs > 0.004 }
          wide = w + (2 * dx.abs)
          high = h + (2 * dy.abs)
          v = viewport(f, m.dir, m.scale, Geom::Bounds2d.new(x - dx - (wide / 2), y - dy - (high / 2), wide, high))
          v.clip_mask = Layout::Rectangle.new(frame)
        end
        dress(v, way(m, f))
      end

      def way(m, file)
        n = @faces.fetch(file, 0)
        return n > LINES ? Layout::SketchUpModel::RASTER_RENDER : Layout::SketchUpModel::VECTOR_RENDER unless m.shaded

        n > MANY ? Layout::SketchUpModel::RASTER_RENDER : Layout::SketchUpModel::HYBRID_RENDER
      end

      def dress(v, mode)
        v.display_background = false
        v.render_mode = mode
        v.line_weight = 0.35
        v.render
        v
      end

      # ---- marks -----------------------------------------------------------------

      def pt(x, y) = Geom::Point2d.new(x / IN, y / IN)
      def ink(c) = Sketchup::Color.new(*c)

      def draw(m)
        case m
        when Drawings::View then view(m)
        when Drawings::Dim then dim(m)
        when Drawings::Text then text(m)
        when Drawings::Line then line(m)
        when Drawings::Round then stroke(Layout::Ellipse.new(Geom::Bounds2d.new((m.x - m.r) / IN, (m.y - m.r) / IN, 2 * m.r / IN, 2 * m.r / IN)), m.layer)
        when Drawings::Rows then rows(m)
        end
      end

      def dim(m)
        d = Layout::LinearDimension.new(pt(*m.a), pt(*m.b), -m.away / IN)
        s = d.style
        long = Math.hypot(m.a[0] - m.b[0], m.a[1] - m.b[1]) / m.scale
        s.set_dimension_units(Layout::Style::DECIMAL_MILLIMETERS, (long - long.round).abs < 0.05 ? 1.0 : 0.1)
        s.start_arrow_size = s.end_arrow_size = 1.0
        s.suppress_dimension_units = true
        s.stroke_width = 0.35
        t = s.get_sub_style(Layout::Style::DIMENSION_TEXT)
        t.font_size = 7
        s.set_sub_style(Layout::Style::DIMENSION_TEXT, t)
        d.style = s
        d.auto_scale = false
        d.scale = m.scale.to_f
        if m.text
          d.custom_text = true
          words = d.text
          words.plain_text = m.text
          small = words.style(0)
          small.font_family = 'Arial'
          small.font_size = 7
          words.apply_style(small)
          d.text = words
        end
        d
      end

      ANCHORS = { left: :ANCHOR_TYPE_TOP_LEFT, centre: :ANCHOR_TYPE_TOP_CENTER }.freeze

      def words(text, size, bold: false, anchor: :left, at: pt(0, 0))
        t = Layout::FormattedText.new(text.to_s.empty? ? ' ' : text.to_s, at, Layout::FormattedText.const_get(ANCHORS.fetch(anchor)))
        s = t.style(0)
        s.font_family = 'Arial'
        s.font_size = size
        s.text_bold = bold ? true : false
        t.apply_style(s)
        t
      end

      def text(m) = words(m.text, m.size, bold: m.bold, anchor: m.align || :left, at: pt(m.x, m.y))

      def stroke(e, layer)
        s = e.style
        s.stroke_width = { frame: 0.7, shape: 0.6 }.fetch(layer, 0.4)
        s.stroke_color = ink(INKS.fetch(layer))
        s.solid_filled = false
        e.style = s
        e
      end

      def line(m)
        edges = (m.closed ? m.points + [m.points[0]] : m.points).each_cons(2)
        if m.points.all? { |p| p[2].zero? }
          p = Layout::Path.new(pt(*m.points[0][0, 2]), pt(*m.points[1][0, 2]))
          m.points.drop(2).each { |q| p.append_point(pt(*q[0, 2])) }
          p.close if m.closed && m.points.size > 2
          return stroke(p, m.layer)
        end
        # LayOut cannot mix lines and arcs in one path from here, so a shape with arcs is a group.
        parts = edges.map { |a, b| stroke(a[2].zero? ? Layout::Path.new(pt(*a[0, 2]), pt(*b[0, 2])) : arc(a, b), m.layer) }
        parts.size > 1 ? Layout::Group.new(parts) : parts
      end

      # LayOut refuses arcs that are next to nothing on paper; a short line looks the same.
      def arc(a, b)
        c, r, from, sweep = Cutting.arc(a, b)
        return Layout::Path.new(pt(*a[0, 2]), pt(*b[0, 2])) if sweep < 0.5 || r < 0.02

        Layout::Path.new_arc(pt(*c), r / IN, from * Math::PI / 180, (from + sweep) * Math::PI / 180)
      end

      def rows(m)
        t = Layout::Table.new(Geom::Bounds2d.new(m.x / IN, m.y / IN, m.widths.sum / IN, m.height * m.cells.size / IN), m.cells.size, m.widths.size)
        m.widths.each_with_index { |w, k| t.get_column(k).width = w / IN }
        m.cells.each_with_index { |r, j| m.widths.each_index { |k| t[j, k].data = words(r[k], m.size, bold: j.zero?) } }
        t
      end
    end
  end
end
