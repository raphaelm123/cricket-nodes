# frozen_string_literal: true

require_relative 'drawings'
require_relative 'raster'

module Cricket
  # Shows planned pages without LayOut, as SVG: for the canvas, for Claude and for tests. The views are simple pictures of
  # the geometry; LayOut draws the real ones, with exact hidden lines.
  class Paper
    MOST = 400_000 # faces in a view; above that every piece is drawn as its box
    LINES = 4000   # faces of a part that is still drawn with lines. Others, and the whole model, become a picture
    PIXELS = 1400  # along the longest side of a picture
    INK = { 'CUT' => '#c80000', 'ENGRAVE' => '#003cc8', 'SHEET' => '#888', frame: '#000', shape: '#000', leader: '#888', angle: '#000' }.freeze
    PT = 25.4 / 72

    # parts: what the Outputs of the recipe show. set: a Drawings::Set. graph: for the table of settings.
    def initialize(set, parts, graph = nil)
      @set = set.dup
      @parts = parts
      low, high = Paper.bounds(parts)
      raise CricketError, 'This recipe shows no geometry yet. Connect the shapes to an Output' if low.nil? && (@set.views.any? || @set.parts.to_a.empty?)

      low ||= V3::O
      high ||= V3::O
      @set.box = (high - low).to_a
      @set.centre = (low + high) * 0.5
      @set.controls = graph ? Drawings.settings(graph) : [] if @set.controls
      @set.states = @set.states && graph ? graph.states.map { |s| [s['name'], nil, Drawings.settings(Graph.load(graph.to_h).tap { |g| States.load(g, s['name']) })] } : []
      @seen = {}
    end

    def pages = @pages ||= @set.pages
    def names = pages.map(&:name)

    def self.bounds(parts)
      all = parts.flat_map { |p| Snapping.pieces(p.geometry) }.map { |q| Snapping.box(q) }
      all.empty? ? nil : Snapping.bounds(all.flatten)
    end

    def svg(k)
      page = pages[k] or raise CricketError, "There is no page #{k + 1}"
      w, h = Drawings::PAPERS.fetch(@set.paper)
      groups = page.blocks.map do |b|
        "<g#{" data-key=\"#{esc(b.key)}\"" if b.key}>#{b.marks.map { |m| mark(m) }.join}</g>"
      end
      "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 #{w} #{h}\" font-family=\"Arial, sans-serif\"><rect width=\"#{w}\" height=\"#{h}\" fill=\"#fff\"/>#{groups.join}</svg>"
    end

    private

    def esc(s) = s.to_s.gsub('&', '&amp;').gsub('<', '&lt;').gsub('>', '&gt;').gsub('"', '&quot;')
    def f(v) = (v.round(2) + 0.0).to_s.sub(/\.0\z/, '')

    def mark(m)
      case m
      when Drawings::View then view(m)
      when Drawings::Dim then dim(m)
      when Drawings::Text then text(m.text, m.x, m.y + (m.size * PT * 0.92), m.size, bold: m.bold, middle: m.align == :centre)
      when Drawings::Line then line(m)
      when Drawings::Round then "<circle cx=\"#{f(m.x)}\" cy=\"#{f(m.y)}\" r=\"#{f(m.r)}\" fill=\"none\" stroke=\"#{INK.fetch(m.layer)}\" stroke-width=\"#{m.layer == :shape ? '.25' : '.15'}\"/>"
      when Drawings::Rows then rows(m)
      end
    end

    def text(s, x, y, size, bold: false, middle: false, turn: nil)
      "<text x=\"#{f(x)}\" y=\"#{f(y)}\" font-size=\"#{f(size * PT)}\"#{' font-weight="bold"' if bold}#{' text-anchor="middle"' if middle}#{" transform=\"rotate(#{f(turn)} #{f(x)} #{f(y)})\"" if turn}>#{esc(s)}</text>"
    end

    def line(m)
      pts = m.closed ? m.points + [m.points[0]] : m.points
      d = "M#{f(pts[0][0])} #{f(pts[0][1])}" + pts.each_cons(2).map do |a, b|
        next "L#{f(b[0])} #{f(b[1])}" if a[2].zero?

        _, r, _, sweep = Cutting.arc(a, b)
        "A#{f(r)} #{f(r)} 0 #{sweep > 180 ? 1 : 0} #{a[2].positive? ? 1 : 0} #{f(b[0])} #{f(b[1])}"
      end.join
      "<path d=\"#{d}\" fill=\"none\" stroke=\"#{INK.fetch(m.layer)}\" stroke-width=\"#{%i[frame shape].include?(m.layer) ? '.25' : '.15'}\"/>"
    end

    def dim(m)
      dx = m.b[0] - m.a[0]
      dy = m.b[1] - m.a[1]
      l = Math.hypot(dx, dy)
      return '' if l < 1e-6

      dx /= l
      dy /= l
      nx = -dy * m.away
      ny = dx * m.away
      a = [m.a[0] + nx, m.a[1] + ny]
      b = [m.b[0] + nx, m.b[1] + ny]
      far = (m.away.abs + 1.5) / [m.away.abs, 1e-9].max
      ends = [m.a, m.b].map { |p| "M#{f(p[0] + (nx / [m.away.abs, 1e-9].max))} #{f(p[1] + (ny / [m.away.abs, 1e-9].max))}L#{f(p[0] + (nx * far))} #{f(p[1] + (ny * far))}" }.join
      ticks = [a, b].map { |p| "M#{f(p[0] - ((dx + dy) * 0.8))} #{f(p[1] - ((dy - dx) * 0.8))}L#{f(p[0] + ((dx + dy) * 0.8))} #{f(p[1] + ((dy - dx) * 0.8))}" }.join
      turn = Math.atan2(dy, dx) * 180 / Math::PI
      turn -= 180 if turn > 90.001
      turn += 180 if turn <= -90.001
      turn = -90.0 if (turn - 90).abs < 0.01
      up = turn * Math::PI / 180
      at = [((a[0] + b[0]) / 2) + (Math.sin(up) * 0.8), ((a[1] + b[1]) / 2) - (Math.cos(up) * 0.8)]
      "<path d=\"#{ends}M#{f(a[0])} #{f(a[1])}L#{f(b[0])} #{f(b[1])}\" fill=\"none\" stroke=\"#000\" stroke-width=\".1\"/><path d=\"#{ticks}\" stroke=\"#000\" stroke-width=\".3\"/>" +
        text(m.text || Drawings.number(l / m.scale), at[0], at[1], 7, middle: true, turn: turn.abs < 0.01 ? nil : turn)
    end

    def rows(m)
      out = +''
      m.cells.each_with_index do |r, j|
        y = m.y + (j * m.height)
        x = m.x
        m.widths.each_with_index do |w, k|
          out << text(r[k].to_s, x + 1.5, y + (m.height * 0.68), m.size, bold: j.zero?)
          x += w
        end
        out << "<path d=\"M#{f(m.x)} #{f(y + m.height)}h#{f(m.widths.sum)}\" stroke=\"#000\" stroke-width=\".1\"/>"
      end
      "#{out}<rect x=\"#{f(m.x)}\" y=\"#{f(m.y)}\" width=\"#{f(m.widths.sum)}\" height=\"#{f(m.height * m.cells.size)}\" fill=\"none\" stroke=\"#000\" stroke-width=\".2\"/>"
    end

    # ---- the simple pictures ------------------------------------------------------

    def view(m)
      return text('This picture is made when you save', m.x, m.y, 9, middle: true) if m.file.is_a?(Array)

      return photo(m) unless m.file.is_a?(Drawings::PartSheet) && m.file.geometry.faces.size <= LINES

      body = @seen[[m.file.is_a?(Drawings::PartSheet) ? m.file.number : m.file, m.dir]] ||= picture(m.file, m.dir)
      "<g transform=\"translate(#{f(m.x)} #{f(m.y)}) scale(#{format('%.7f', m.scale)})\" stroke=\"#333\" stroke-width=\"#{format('%.4g', 0.13 / m.scale)}\" stroke-linejoin=\"round\">#{body}</g>"
    end

    STAND = Xform.new([V3::X, V3::Z, V3[0, -1, 0], V3::O]) # lying on its side, stood up to face the reader

    def picture(file, dir) = draw([[file.geometry.transform(STAND), '#eeeeee']], dir)

    # Pictures of the last model, so that moving a view or turning a page does not draw it again.
    Shots = Struct.new(:of, :all)
    LOCK = Mutex.new

    def self.shots(parts)
      of = parts.flat_map { |p| [p.material, *Snapping.pieces(p.geometry).flatten(1)] }
      LOCK.synchronize do
        same = @shots && @shots.of.size == of.size && @shots.of.zip(of).all? { |a, b| a.equal?(b) || (!a.is_a?(Mesh) && !a.is_a?(Surface) && a == b) }
        @shots = Shots.new(of, {}) unless same
        @shots.all
      end
    end

    # What is seen of the model, or of a part with many faces, pixel by pixel.
    def photo(m)
      part = m.file.is_a?(Drawings::PartSheet)
      store = part ? @seen : @shots ||= Paper.shots(@parts)
      knife = m.file == :section ? (0.5 - @set.section) * @set.box[1] : nil
      data = store[[part ? m.file.number : :model, m.dir, m.w.round(2), m.h.round(2), m.scale.to_f.round(8), knife]] ||= begin
        right, up = Drawings::AXES.fetch(m.dir)
        fine = [PIXELS / [m.w, m.h].max.to_f, 8.0].min
        r = Raster.new(m.w / m.scale.to_f, m.h / m.scale.to_f, m.scale.to_f * fine, right, up, knife: knife)
        (part ? solids(m.file) : @model ||= solids(m.file)).each { |q| r.add(q) }
        [r.png].pack('m0')
      end
      "<image x=\"#{f(m.x - (m.w / 2))}\" y=\"#{f(m.y - (m.h / 2))}\" width=\"#{f(m.w)}\" height=\"#{f(m.h)}\" preserveAspectRatio=\"none\" href=\"data:image/png;base64,#{data}\"/>"
    end

    # Ready for pictures.
    def solids(file)
      return [Raster.ready(file.geometry.transform(STAND), '#eeeeee', Snapping.sharp(file.geometry))] if file.is_a?(Drawings::PartSheet)

      back = Xform.translate(@set.centre * -1)
      known = {}.compare_by_identity
      list = @parts.flat_map { |p| Snapping.pieces(p.geometry).map { |q| [q, colour(p.material)] } }
      many = list.sum { |(s, _), _| s.is_a?(Surface) ? 200 : s.faces.size } > MOST
      list.map do |(shape, xform), c|
        next Raster.ready(Paper.block(*Snapping.box([shape, xform])).transform(back), c) if many

        mesh, edges, tris = known[shape] ||= (shape.is_a?(Surface) ? shape.to_mesh : shape).then { |q| [q, Snapping.sharp(q), Raster.triangles(q)] }
        Raster.ready(mesh.transform(xform ? back * xform : back), c, edges, tris)
      end
    end

    def colour(material) = material.to_s[/#\h{6}/] || '#dddddd'

    def self.block(low, high)
      v = [low.z, high.z].flat_map { |z| [[low.x, low.y], [high.x, low.y], [high.x, high.y], [low.x, high.y]].map { |x, y| V3.new(x, y, z) } }
      Mesh.new(v, [[3, 2, 1, 0], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]])
    end

    # Faces that look at the reader, the furthest first. Good enough for one part with few faces, and sharp at any size.
    def draw(solids, dir)
      right, up = Drawings::AXES.fetch(dir)
      to = right.cross(up) # towards the reader
      faces = []
      solids.each do |mesh, hex|
        rgb = hex.delete('#').scan(/../).map { |q| q.to_i(16) }
        mesh.faces.each_index do |i|
          loops = mesh.loops(i).map { |l| l.map { |k| mesh.verts[k] } }
          n = mesh.face_normal(i)
          next if n.dot(to) < 1e-4

          light = 0.72 + (0.28 * n.dot(V3[-0.3, -0.5, 0.81]).clamp(0, 1))
          d = loops.map { |l| "M#{l.map { |p| "#{f(p.dot(right))} #{f(-p.dot(up))}" }.join('L')}Z" }.join
          faces << [loops[0].sum { |p| p.dot(to) } / loops[0].size, d, rgb.map { |c| (c * light).round.clamp(0, 255) }]
        end
      end
      faces.sort_by.with_index { |(z, _, _), i| [z, i] }.map { |_, d, c| format('<path d="%s" fill="#%02x%02x%02x" fill-rule="evenodd"/>', d, *c) }.join
    end
  end
end
