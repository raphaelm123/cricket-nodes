# frozen_string_literal: true

require 'zlib'
require_relative 'drawings'
require_relative 'router'
require_relative 'step_file'
require_relative 'btlx'
require_relative 'tubes'
require_relative 'qr'

module Cricket
  # Everything a workshop needs for one model, without any wiring: finds the parts in what the Outputs show, says how each
  # could be made, warns about trouble, and prepares the files. It knows nothing of SketchUp, so all of it can be tested.
  class FabricationPack
    WAYS = { 'sheet' => 'Cut from sheet', 'router' => 'CNC router', 'saw' => 'Saw to length', 'print' => '3D print', 'none' => 'Made another way' }.freeze
    DEFAULTS = { 'width' => 2440, 'height' => 1220, 'gap' => 10, 'kerf' => 0, 'bit' => 6, 'drill' => 12, 'bones' => true, 'stock' => 6000, 'saw' => 3, 'paper' => 'A3', 'separator' => ';', 'numbers' => true, 'finer' => true,
                 'project' => '', 'author' => '', 'files' => %w[cutting saw timber print list drawings pdf], 'ways' => {} }.freeze
    FILES = %w[cutting svg saw timber print stl 3mf step list stickers drawings pdf].freeze
    LIMITS = { 'width' => [50, 20_000], 'height' => [50, 20_000], 'gap' => [0, 500], 'kerf' => [0, 50], 'bit' => [0.1, 100], 'drill' => [0, 100], 'stock' => [100, 30_000], 'saw' => [0, 50] }.freeze
    MOST = 200
    BED = 500 # mm: larger parts are not printed unless somebody asks for it

    # What the node How it's made says about some parts. way: nil for the best guess. each: a way for every different part.
    # found: the different parts, kept because several nodes ask for them.
    # size, first: how many pieces there are, and which one stands for each different part.
    Made = Struct.new(:parts, :way, :each, :options, :found, :size, :first, keyword_init: true)

    Item = Struct.new(:drawing, :way, :can, :open, :material, :volume, :opts, :guess, :batch, :of, :first, keyword_init: true) do
      def number = drawing.number
      def name = drawing.name
      def count = drawing.count
      def size = drawing.size
    end

    attr_reader :items, :options
    attr_accessor :title, :set # a Drawings::Set of the user's own

    # parts: what the Outputs of a recipe give (Part), or what How it's made gives (Made). options: as the window sends them.
    def initialize(parts, title, options = {}, sizes: [])
      @title = title
      @options = DEFAULTS.merge(clean(options))
      @sizes = sizes
      batches = batches_of(parts)
      @items = []
      batches.each_with_index { |b, k| add(b, k) }
      raise CricketError, 'There are no solid parts in this model' if @items.empty?

      twins = @items.group_by(&:name).select { |_, l| l.size > 1 }
      twins.each_value { |l| l.each_with_index { |i, k| i.drawing.name = "#{i.name} #{letter(k)}" } }
    end

    def add(batch, index)
      batch.found ||= different(batch) or return
      made = batch.found
      raise CricketError, "There are #{made.size + @items.size} different parts. A pack can hold #{MOST}. Make a component of one section, or make more parts equal" if made.size + @items.size > MOST

      opts = clean(batch.options)
      made.each_with_index do |(m, drawn, can), k|
        i = item(m, @items.size + 1, opts, drawn, can)
        i.batch = index
        i.of = batch.size
        i.first = batch.first[k]
        want = batch.each[k] || batch.way
        i.way = want if want && WAYS.key?(want)
        @items << i
      end
    end

    def batches_of(parts) = parts.all?(Made) ? parts : [Made.new(parts: parts, each: [], options: {})]

    # Everything solid in a batch. => [the shapes, the Part each belongs to]
    def solids_of(batch)
      shapes = []
      labels = []
      batch.parts.each do |p|
        p.geometry.each do |g|
          next if g.is_a?(Curve) || g.is_a?(V3) || g.is_a?(Frame)

          shapes << g
          labels << p
        end
      end
      [shapes, labels]
    end

    # ---- the same parts in smaller steps ---

    # Do the files need it?
    def finer? = @options['finer'] != false && (wants?('step') || (printing? && @items.any? { |i| i.way == 'print' && !i.open }))

    # parts: as for new, from Finer.shapes. A shape is taken over when it is clearly the same part. => how many were
    def refine(parts)
      @fine = {}
      @kept = []
      @kept << 'The finer shapes could not be worked out, so the files for printing and CAD have the shapes as you see them' if parts.nil?
      return 0 if parts.nil?

      batches_of(parts).each_with_index do |b, k|
        mine = @items.select { |i| i.batch == k && !i.open }
        next if mine.empty?

        shapes, = solids_of(b)
        next if shapes.empty?

        pieces = PartsList.pieces(shapes)
        next unless mine.all? { |i| i.of == pieces.size }

        mine.each do |i|
          k, place = i.first
          q = pieces[k]
          # Blocks that fell may lie elsewhere this time; the shape itself is the same.
          m = finer_shape(i, q.shape, q.xform) || (finer_shape(i, q.shape, place) if q.xform && place) and @fine[i.number] = m
        end
      rescue CricketError
        next
      end
      left = @items.select { |i| !i.open && !@fine[i.number] && (wants?('step') || i.way == 'print') }
      @kept << "Saved as in the model, not finer: #{left.first(8).map { |i| "#{i.number} #{i.name}" }.join(', ')}#{" and #{left.size - 8} more" if left.size > 8}" if left.any?
      @fine.size
    end

    def finer_shape(item, shape, place)
      m = shape.is_a?(Surface) ? shape.to_mesh : shape
      return unless m.is_a?(Mesh)

      m = m.transform(place) if place
      m = m.transform(item.drawing.to)
      old = item.drawing.geometry
      size = old.bounds.zip(m.bounds).map { |a, b| (a - b).to_a.map(&:abs).max }.max
      long = item.size.max
      return if size > (long * 0.03) + 0.1 || !m.closed?

      m = m.outward
      m if (m.volume.abs - old.volume.abs).abs <= old.volume.abs * 0.12
    end

    # What goes in files for printing and for CAD.
    def solid(item) = @fine&.[](item.number) || item.drawing.geometry

    # => [[kind, its drawing, ways it can be made], ...] or nil without solids
    def different(batch)
      shapes, labels = solids_of(batch)
      return if shapes.empty?

      pieces = PartsList.pieces(shapes)
      raise CricketError, "#{pieces.size} pieces are too many to prepare at once. Make a smaller component of the part you want to build" if pieces.size > 20_000

      made = PartsList.group(pieces, pieces.map { |q| label(labels[q.item], q) }, tolerance: 0.1, apart: true)
      raise CricketError, "There are #{made.size} different parts. A pack can hold #{MOST}. Make a component of one section, or make more parts equal" if made.size > MOST

      made.map do |m|
        d = Drawings.part_of(m, 0)
        batch.size = pieces.size
        q = m.pieces[0]
        (batch.first ||= []) << [pieces.index { |x| x.equal?(q) }, q.xform]
        [m, d, ways(Item.new(drawing: d, open: m.kind.volume.nil?, volume: m.kind.volume || 0.0))]
      end
    end

    # New settings from the window. The parts stay as they were found.
    def update(options)
      fresh = clean(options)
      @options = @options.merge(fresh).merge('ways' => @options['ways'].merge(fresh['ways'] || {}))
      @sheets = nil
      @items.each { |i| w = @options['ways'][i.number]; i.way = w if i.can.include?(w) }
      self
    end

    # How the plates lie on the sheets, as pictures.
    def preview
      @told = []
      { sheets: sheets.flat_map { |name, list| list.map { |n, f| { name: list.size > 1 ? "#{name}, sheet #{n}" : name, svg: f.text('svg') } } }, told: told.uniq }
    end

    def clean(given)
      given.to_h.transform_keys(&:to_s).slice(*DEFAULTS.keys).to_h do |k, v|
        if LIMITS[k]
          n = Float(v, exception: false) or raise CricketError, "'#{v}' is not a number"
          [k, n.clamp(*LIMITS[k])]
        else
          [k, k == 'ways' ? v.to_h.transform_keys(&:to_s) : v]
        end
      end.tap { |h| raise CricketError, "There is no paper '#{h['paper']}'" if h['paper'] && !Drawings::PAPERS.key?(h['paper']) }
    end

    def letter(k) = k < 26 ? (65 + k).chr : "#{letter((k / 26) - 1)}#{(65 + (k % 26)).chr}"

    def label(part, piece)
      own = piece.name.to_s
      PartsList::Label.new(own.empty? || own == 'Piece' ? part.name : own, Drawings.material_text(part.material) || part.material, nil, nil, piece.shape.is_a?(Mesh) ? piece.shape.making&.mark : nil)
    end

    def item(made, number, opts, drawn, can)
      d = @sizes.empty? ? drawn.dup.tap { |q| q.number = number.to_s } : Drawings.part_of(made, number, @sizes)
      i = Item.new(drawing: d, open: made.kind.volume.nil?, material: Drawings.material_text(made.label.material), volume: made.kind.volume || 0.0, opts: opts)
      i.can = can
      i.way = @options['ways'][d.number] if i.can.include?(@options['ways'][d.number])
      i.guess = i.can[0]
      i.way ||= i.guess
      i
    end

    # A setting for one part: its own from How it's made, or the one for all.
    def opt(i, key) = i.opts.fetch(key) { @options[key] }

    # What stands in the way of the chosen method, when somebody chose one that the shape does not allow.
    def cannot(i)
      return if i.can.include?(i.way)

      return Router.trouble(i.drawing.geometry) || 'has gaps in its surface, so there are no router files for it' if i.way == 'router'

      { 'sheet' => 'is not a flat plate of one thickness, so there are no cutting files for it', 'saw' => 'is not a straight bar, so the saw list gives only its overall length',
        'print' => 'has gaps in its surface, so it cannot be 3D printed' }[i.way]
    end

    # How a part can be made, the most likely way first.
    def ways(i)
      return (i.size[0] > BED ? %w[saw none print] : %w[saw print none]) if tube(i)

      l, w, t = i.size
      box = l * w * t
      bar = l > 4 * w && w <= 200 && (i.drawing.round || (w <= 5 * t && !i.open && i.volume > box * 0.9))
      list = []
      list << 'saw' if bar && (i.drawing.round || t > 25 || w <= 3 * t)
      list << 'sheet' if plate?(i)
      list << 'saw' if bar
      # Slanted ends and tenons take some of the volume, but it still comes off the saw.
      list << 'saw' if l > 4 * w && w <= 200 && (w <= 5 * t || t >= 15) && !i.open && i.volume > box * 0.6
      big = i.size[0] > BED
      mill = t <= 100 && !i.drawing.round && !i.open && Router.trouble(i.drawing.geometry).nil?
      list << 'router' if mill && t <= 40 && t * 3 < w
      list << 'none' if big
      list << 'print' unless i.open
      list << 'router' if mill
      (list << 'none').uniq
    end

    # The same outline all the way through, and thin.
    def plate?(i)
      d = i.drawing
      return false if d.round || i.open || !d.flat || d.size[2] > 80 || d.size[2] > d.size[1] * 0.75

      rim, *holes = Cutting.rims(d.geometry).map { |l| Cutting.trace(l, true)&.area || 0.0 }.sort.reverse
      ((rim - holes.sum) * d.size[2] - i.volume).abs < i.volume * 0.01
    end

    # ---- what to look out for ----------------------------------------------------

    # [number of the part or nil, text]
    def problems
      @items.flat_map do |i|
        l, w, t = i.size
        out = []
        out << cannot(i) if cannot(i)
        out << 'gaps in the surface, so it cannot be 3D printed or weighed. Check the node that makes it' if i.open && i.way != 'print'
        if i.way == 'router' && !fits_sheet?(i)
          out << "#{mm(l)} x #{mm(w)} mm does not fit on a sheet of #{mm(opt(i, 'width'))} x #{mm(opt(i, 'height'))}"
        end
        if i.way == 'sheet'
          out << "#{mm(l)} x #{mm(w)} mm does not fit on a sheet of #{mm(opt(i, 'width'))} x #{mm(opt(i, 'height'))}" unless fits_sheet?(i)
          small = i.drawing.holes.map { |h| 2 * h[2] }.min
          out << "holes of #{mm(small)} mm in #{mm(t)} mm material: drill them, most cutters need a hole as wide as the material is thick" if small && small < t * 0.5
        elsif i.way == 'saw' && l > opt(i, 'stock')
          out << "#{mm(l)} mm is longer than a bar of #{mm(opt(i, 'stock'))}"
        elsif i.way == 'print'
          out << "#{mm(l)} mm long is more than most 3D printers can make in one piece" if l > 300
          out << "#{mm(t)} mm is too thin for most 3D printers" if t < 0.8
        end
        out.map { |s| [i.number, s] }
      end
    end

    # The margin along the edges is as wide as the gap between parts. A part may lie either way.
    def fits_sheet?(i)
      room = [opt(i, 'width'), opt(i, 'height')].map { |v| v - (2 * opt(i, 'gap')) }.sort
      i.size[0, 2].sort.zip(room).all? { |a, b| a <= b + 1e-6 }
    end

    def mm(v) = Drawings.number(v)

    # A small picture of a part for the window: its outline and holes from the front.
    def picture(i)
      g = i.drawing.geometry
      loops = i.drawing.flat ? Cutting.rims(g) : [Fabrication.hull_2d(g.verts.map { |p| [p.x, p.y] })]
      loops = [Fabrication.hull_2d(g.verts.map { |p| [p.x, p.y] })] if loops.sum(&:size) > 1500
      loops.map { |l| l.map { |x, y| "#{x.round(1)} #{(-y).round(1)}" }.join('L').then { |s| "M#{s}Z" } }.join
    end

    # For the window.
    def to_h
      { title: @title, options: @options, ways: WAYS, papers: Drawings::PAPERS.keys, pieces: @items.sum(&:count), problems: problems, timbers: timbers.size,
        items: @items.map { |i| { number: i.number, name: i.name, count: i.count, size: i.size.map { |v| v.round(1) }, round: i.drawing.round ? true : false, material: i.material, way: i.way, can: i.can, picture: picture(i) } } }
    end

    # ---- the files --------------------------------------------------------------

    def wants?(what) = @options['files'].include?(what)
    def cutting? = wants?('cutting') || wants?('svg')
    def printing? = wants?('print') || wants?('stl') || wants?('3mf')

    # Name in the folder => bytes. The drawings are made by LayOut, so they are not here.
    def files
      @told = @kept.to_a.dup
      @sheets = nil
      out = {}
      out.merge!(cutting_files) if cutting?
      bend_lists(out) if cutting?
      saw_list(out) if wants?('saw')
      tube_files(out) if wants?('saw')
      timber_file(out) if wants?('timber')
      print_files(out) if printing?
      step_files(out) if wants?('step')
      sticker_files(out) if wants?('stickers')
      extra_files(out)
      out['Parts list.csv'] = "\uFEFF#{csv(parts_table)}" if wants?('list')
      out
    end

    def told = @told ||= []

    def made(way) = @items.select { |i| i.way == way }

    def parts_table
      head = ['No', 'Name', 'Count', 'Length mm', 'Width mm', 'Thickness mm', 'Material', 'Made by']
      [head] + @items.map { |i| [i.number, i.name, i.count, *i.size.map { |v| mm(v) }, i.material, WAYS[i.way]] }
    end

    def csv(rows)
      s = @options['separator']
      rows.map { |r| r.map { |v| v.to_s.match?(/[#{Regexp.escape(s)}"\n]/) ? "\"#{v.to_s.gsub('"', '""')}\"" : v.to_s }.join(s) }.join("\r\n") << "\r\n"
    end

    # Plates of one material and thickness go on the same sheets. Each sheet is a file, as machines want it.
    def sheets = @sheets ||= laid('sheet', 'Cutting', %w[kerf]) + laid('router', 'CNC router', %w[bit drill bones])

    # => [[name, [[number, file], ...], folder], ...]
    def laid(way, folder, tools)
      made(way).reject { |i| cannot(i) }.group_by { |i| [i.size[2].round(1), i.material, (%w[width height gap] + tools).map { |k| opt(i, k) }] }.sort_by { |(t, m, _), _| [-t, m.to_s] }.map do |(t, m, (width, height, gap, *with)), list|
        name = "#{mm(t)} mm#{" #{m}" if m}"
        list, large = list.partition { |i| fits_sheet?(i) }
        told << "#{large.map { |i| "#{i.number} #{i.name}" }.join(', ')}: too large for the sheet, so not in the cutting files" if large.any?
        next [name, [], folder] if list.empty?

        all = list.flat_map { |i| [i] * i.count }
        r = run('nest', parts: all.map { |i| way == 'router' ? (i.drawing.milled ||= Router.hollows_up(i.drawing.geometry)) : i.drawing.geometry }, width: width, height: height, gap: gap, margin: gap, packing: all.size > 60 ? 'boxes' : 'tight')
        by = all.each_index.reject { |k| r[:parts][k].nil? }.group_by { |k| r[:sheet_numbers][k] }.sort
        files = by.flat_map do |n, ks|
          next [[n, sheet_file(all, r, n, ks, *with)]] if way == 'sheet'

          front, back = router_file(all, r, n, ks, *with)
          back ? [["#{n} side B", back], ["#{n} side A", front]] : [[n, front]]
        end
        [name, files, folder]
      end
    end

    # What to mill on one sheet, and on its back when something has to be milled there too.
    def router_file(all, nested, number, ks, bit, drill, bones)
      plane = nested[:sheet_planes][number - 1]
      home = Xform.between(plane, Frame.new)
      lying = ks.map { |k| nested[:parts][k].then { |g| g.is_a?(Instance) ? FrameTools.bake(g)[0] : g }.transform(home) }
      edge = nested[:sheets][number - 1].transform(home).points.map { |p| [p.x, p.y] }
      high = edge.map(&:last).max
      over = Xform.new([V3::X, V3[0, -1, 0], V3[0, 0, -1], V3.new(0, high, 0)])
      sides = [[lying, true], [lying.map { |m| m.transform(over) }, false]].map do |list, through|
        s = Router::Sheet.new
        list.each { |m| s.take(Router.plan(m, bit: bit.to_f, drill: drill.to_f, bones: bones, through: through)) }
        next if s.layers.values.all?(&:empty?)

        numbers_on(all, nested, ks).each { |c| s.layers['ENGRAVE'] << Cutting.trace(c.transform(home).points.map { |p| [p.x, p.y] }, c.closed?, smooth: true) } if through
        s.layers['SHEET'] << Cutting.trace(edge, true)
        told << "#{Fabrication.count(s.narrow, 'inside corner')} too narrow for the router bit of #{mm(bit)} mm" if s.narrow.positive?
        s.tidy!
      end
      told << 'Some parts have hollows on both sides: mill side B first, turn the sheet over its long edge, then mill side A and cut the parts loose' if sides[1]
      sides
    end

    def numbers_on(all, nested, ks)
      return [] unless @options['numbers']

      small = ks.map { |k| all[k].size[1] }.min
      run('label', planes: ks.map { |k| nested[:label_planes][k] }, text: ks.map { |k| all[k].number }, height: (small * 0.25).clamp(3, 25))[:lines].flatten.compact
    end

    def sheet_file(all, nested, number, ks, kerf)
      marks = numbers_on(all, nested, ks)
      plane = nested[:sheet_planes][number - 1]
      file = run('cut_file', cut: ks.map { |k| nested[:parts][k] }, engrave: marks, sheets: [nested[:sheets][number - 1]], kerf: kerf, plane: plane)[:file]
      home = Xform.between(plane, Frame.new)
      ks.each do |k|
        nested[:parts][k].then { |g| g.is_a?(Instance) ? FrameTools.bake(g)[0] : g }.transform(home).folds&.seen&.each do |a, b, layer, _|
          (file.layers[layer] ||= []) << Cutting.trace([a, b].map { |p| [p.x, p.y] }, false)
        end
      end
      file
    end

    def cutting_files
      kinds = { 'dxf' => 'cutting', 'svg' => 'svg' }.select { |_, w| wants?(w) }.keys
      sheets.each_with_object({}) do |(name, list, folder), h|
        list.each do |n, f|
          file = "#{folder}/#{safe(name)}#{" sheet #{n}" if list.size > 1}"
          file += ' b' while h.key?("#{file}.#{kinds[0]}") # the same material on sheets of another size
          kinds.each { |k| h["#{file}.#{k}"] = f.text(k) }
        end
      end
    end

    def saw_list(out)
      made('saw').group_by { |i| [*(tube(i) ? [0, 0] : i.size[1, 2].map { |v| v.round(1) }), tube(i)&.bar || i.drawing.round, i.material, opt(i, 'stock'), opt(i, 'saw')] }.each do |(w, t, round, m, stock, saw), list|
        bar = "#{round.is_a?(String) ? round : round ? "Round #{mm(w)}" : "#{mm(w)} x #{mm(t)}"} mm#{" #{m}" if m}"
        fits, long = list.partition { |i| bar_length(i) <= stock }
        told << "#{long.map { |i| "#{i.number} #{i.name}" }.join(', ')}: longer than the bars, so not in the saw list" if long.any?
        next if fits.empty?

        r = run('cut_list', lengths: fits.map { |i| bar_length(i) }, counts: fits.map(&:count), names: fits.map { |i| "#{i.number} #{i.name}" }, stock: stock, saw: saw,
                            separator: @options['separator'])
        file = "Saw list/#{safe(bar)}"
        file += ' b' while out.key?("#{file}.csv")
        out["#{file}.csv"] = "\uFEFF#{r[:csv]}"
      end
    end

    # What is known of a round tube with bends or fitted ends, else nil.
    def tube(i) = i.drawing.geometry.then { |g| g.is_a?(Mesh) && g.making.respond_to?(:bar) ? g.making : nil }
    # What to saw off: bent parts need more than their size.
    def bar_length(i) = tube(i)&.length || i.size[0]

    # Bends of tubes, and papers to wrap round their ends.
    def tube_files(out)
      made('saw').each do |i|
        t = tube(i) or next
        name = "#{i.number} #{i.name}"
        out["Bending/#{safe(name)}.csv"] = "\uFEFF#{csv(t.table)}" if t.table
        t.wraps.each_with_index { |w, k| out["Templates/#{safe("#{name} end #{k + 1}")}.svg"] = Tubes.wrap_svg(t.diameter, w, "#{name}, end #{k + 1}") if w }
      end
    end

    # What a shape brings along itself, such as the path of a hot wire.
    def extra_files(out)
      @items.each { |i| g = i.drawing.geometry; out.merge!(g.making.extras(safe("#{i.number} #{i.name}"), method(:csv))) if g.is_a?(Mesh) && g.making.respond_to?(:extras) }
    end

    # One for every single piece.
    def sticker_files(out)
      rows = @items.flat_map { |i| [[i.number, i.name, "#{i.size.map { |v| mm(v) }.join(' x ')} mm", i.material.to_s]] * i.count }
      if rows.size > Stickers::MOST
        told << "#{rows.size} pieces are too many for stickers. #{Stickers::MOST} is the most"
        return
      end
      pages = Stickers.pages(@title, rows)
      pages.each_with_index { |s, k| out["Stickers/Stickers#{" #{k + 1}" if pages.size > 1}.svg"] = s }
    end

    # The timbers with joints, for a joinery machine. All in one file, as those machines want it.
    def timbers = made('saw').select { |i| i.drawing.geometry.making.is_a?(Btlx::Work) }

    def timber_file(out)
      good, odd = timbers.partition { |i| i.drawing.geometry.making.odd.empty? }
      odd.each { |i| told << "#{i.number} #{i.name} has #{i.drawing.geometry.making.odd.join(' and ')}, which a BTLx file cannot say. It is not in that file#{'. Set Slanted tenons to square to the shoulder' if i.drawing.geometry.making.odd.any? { |s| s.include?('tenon along') }}" }
      return if good.empty?

      out["Timber/#{safe(@title)}.btlx"] = Btlx.file(@title, good.map { |i| [i.number, i.name, i.material, i.count, i.drawing.geometry.making] })
    end

    # Real solids for CAD and for workshops that program from them.
    def step_files(out)
      @items.reject(&:open).each do |i|
        out["STEP/#{safe("#{i.number} #{i.name}")}#{" (#{i.count}x)" if i.count > 1}.step"] = step_text(i)
      rescue CricketError => e
        told << e.message
      end
    end

    # One table for each bent part: which bend first, how far and which way.
    # A finer shape may be too much for a STEP file; then the shape of the model will do. That also goes for a plate
    # with hundreds of holes: they become true circles anyway, and the finer one takes three times as long.
    def step_text(item)
      name = "#{item.number} #{item.name}"
      fine = solid(item)
      fine = item.drawing.geometry if fine.faces.size > 30_000 && plate?(item)
      begin
        return StepFile.new(fine, name).text unless fine.equal?(item.drawing.geometry)
      rescue CricketError
        nil
      end
      StepFile.new(item.drawing.geometry, name).text
    end

    def bend_lists(out)
      made('sheet').each do |i|
        f = i.drawing.geometry.folds or next
        out["Bending/#{safe("#{i.number} #{i.name}")}.csv"] = "\uFEFF#{csv(f.table)}"
      end
    end

    def print_files(out)
      list = made('print').reject(&:open)
      return if list.empty?

      cut = Hash.new { |h, m| h[m] = m.triangles }.compare_by_identity # both kinds of file need them
      list.each { |i| out["3D print/#{safe("#{i.number} #{i.name}")}#{" (#{i.count}x)" if i.count > 1}.stl"] = FabricationPack.stl(solid(i), cut[solid(i)]) } if wants?('print') || wants?('stl')
      out['3D print/All parts.3mf'] = FabricationPack.three_mf(list, ->(i) { solid(i) }, cut) if wants?('print') || wants?('3mf')
    end

    # What Drawings makes into LayOut pages.
    def drawing_set
      return @set if @set

      Drawings::Set.new(paper: @options['paper'], title: @title, project: @options['project'].to_s, author: @options['author'].to_s, code: '', views: %w[3D plan front side], section: 0.5,
                        parts: @items.reject { |i| i.way == 'none' }.map(&:drawing), per_page: 4, table: parts_table.map { |r| r.map(&:to_s) }, controls: [])
    end

    def safe(name) = name.gsub(%r{[<>:"/\\|?*\x00-\x1f]}, '-').strip.sub(/\.+\z/, '')[0, 80]

    def readme(names)
      lines = [@title, '=' * @title.size, '', "#{Fabrication.count(@items.sum(&:count), 'piece')}, #{Fabrication.count(@items.size, 'different part')}. All sizes are in mm.", '']
      lines << 'What is in this folder' << names.map { |n| "  #{n}" } << ''
      lines << 'Cutting files: CUT (red) is cut, ENGRAVE (blue) is only marked, SHEET (grey) is the edge of the sheet and must not be cut.' if names.any? { |n| n.start_with?('Cutting') }
      lines << 'Bent tubes: saw to the straight length in the saw list. For each step in the table, feed the tube on, turn it round its own length and bend it. Lengths are along the middle of the tube, without what the metal stretches: bend one to test.' if made('saw').any? { |i| tube(i)&.table }
      if made('sheet').any? { |i| i.drawing.geometry.making.is_a?(SheetMetal::Folds) }
        lines << 'Bent parts: BEND_UP and BEND_DOWN are the middle of each bend and must not be cut. The tables in Bending give the order, angle and direction, seen from above the sheet as it is drawn. ' \
                 'Lengths are worked out for the inside radius in the table: ask the workshop which radius and K-factor their tools give.'
      end
      kerfs = made('sheet').map { |i| opt(i, 'kerf') }.uniq
      lines << (kerfs.any?(&:positive?) ? "The outlines are moved for a cut of #{kerfs.map { |k| mm(k) }.join(' or ')} mm. Do not correct for it again in the machine." : 'The outlines have the true size: the machine must correct for the width of its cut.') if names.any? { |n| n.start_with?('Cutting') }
      if names.any? { |n| n.start_with?('CNC router') }
        lines << 'CNC router files: each layer says what to do. DRILL_8MM drills right through, DRILL_8MM_DEEP_12MM stops at 12 mm, POCKET_9MM clears a hollow 9 mm deep (outlines inside it stay standing), ' \
                 'INSIDE and OUTSIDE cut right through, on that side of the line. The lines have the true size: let the machine correct for the bit. ENGRAVE is only marked, SHEET is not cut.'
        lines << "Inside corners have room for a bit of #{made('router').map { |i| mm(opt(i, 'bit')) }.uniq.join(' or ')} mm." if made('router').any? { |i| opt(i, 'bones') }
      end
      lines << 'Timber: the BTLx file has every joint for a joinery machine. Look at the timbers in the program of the machine before you cut.' if names.any? { |n| n.end_with?('.btlx') }
      lines << 'STEP: solids for CAD programs. Holes, balls, bends in tubes and turned shapes are truly round. Other free shapes keep small flat faces.' if names.any? { |n| n.start_with?('STEP') }
      lines << 'Templates: print at 100%, cut the paper out, wrap it round the end of the tube with the straight edge square, mark along the top and cut.' if names.any? { |n| n.start_with?('Templates') }
      lines << 'Stickers: print at 100% on A4 label paper of 70 x 37 mm. The square code holds the number, name, size and material.' if names.any? { |n| n.start_with?('Stickers') }
      lines << 'Hot wire: x and y of both ends of the wire for each step. Look at the path in the program of the machine first.' if names.any? { |n| n.start_with?('Hot wire') }
      warn = problems.map { |n, s| "Part #{n}: #{s}." } + told.map { |s| "#{s}." }
      lines << '' << 'Look at these first' << warn.map { |s| "  - #{s}" } if warn.any?
      "#{lines.flatten.join("\r\n")}\r\n"
    end

    # A node, run on its own with plain values.
    def run(id, **given)
      spec = Registry[id]
      args = spec.inputs.each_value.to_h { |p| [p.name, given.fetch(p.name) { Coerce.literal(p.default, p.type) }] }
      ctx = Context.new
      out = spec.body.call(args, ctx)
      ctx.warnings.each { |w| told << w }
      out
    end

    class << self
      # Remembered settings, checked. A pack is made with what is left of them.
      def new_options(kept) = allocate.clean(kept)

      def stl(mesh, triangles = mesh.triangles)
        low = V3.new(*%i[x y z].map { |k| mesh.verts.map(&k).min }) # printers want it on the bed
        list = triangles.map { |t| t.map { |v| mesh.verts[v] } }
        body = list.map do |a, b, c|
          n = (b - a).cross(c - a).normalize
          [n.x, n.y, n.z, *[a, b, c].flat_map { |p| (p - low).to_a }, 0].pack('e12v')
        end
        ['Made with Cricket, sizes in mm'.ljust(80), list.size].pack('a80V') + body.join
      end

      # All parts side by side in one file that knows its unit and the names.
      # shape: gives the mesh of an item.
      def three_mf(items, shape = ->(i) { i.drawing.geometry }, cut = nil)
        n = ->(v) { v.round(5).to_s }
        x = 0.0
        objects = []
        build = []
        items.each_with_index do |i, k|
          m = shape.(i)
          low = V3.new(*%i[x y z].map { |q| m.verts.map(&q).min })
          verts = m.verts.map { |p| q = p - low; "<vertex x=\"#{n.(q.x)}\" y=\"#{n.(q.y)}\" z=\"#{n.(q.z)}\"/>" }.join
          tris = (cut ? cut[m] : m.triangles).map { |a, b, c| "<triangle v1=\"#{a}\" v2=\"#{b}\" v3=\"#{c}\"/>" }.join
          objects << "<object id=\"#{k + 1}\" type=\"model\" name=\"#{"#{i.number} #{i.name}".encode(xml: :text).gsub('"', '&quot;')}\"><mesh><vertices>#{verts}</vertices><triangles>#{tris}</triangles></mesh></object>"
          [i.count, 50].min.times do |c|
            build << "<item objectid=\"#{k + 1}\" transform=\"1 0 0 0 1 0 0 0 1 #{n.(x)} #{n.(c * (i.size[1] + 5))} 0\"/>"
          end
          x += i.size[0] + 5
        end
        head = '<?xml version="1.0" encoding="UTF-8"?>'
        zip('[Content_Types].xml' => "#{head}<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"model\" ContentType=\"application/vnd.ms-package.3dmanufacturing-3dmodel+xml\"/></Types>",
            '_rels/.rels' => "#{head}<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Target=\"/3D/3dmodel.model\" Id=\"rel0\" Type=\"http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel\"/></Relationships>",
            '3D/3dmodel.model' => "#{head}<model unit=\"millimeter\" xml:lang=\"en-US\" xmlns=\"http://schemas.microsoft.com/3dmanufacturing/core/2015/02\"><resources>#{objects.join}</resources><build>#{build.join}</build></model>")
      end

      def zip(files)
        body = +''.b
        list = +''.b
        files.each do |name, text|
          data = text.b
          packed = Zlib::Deflate.new(9, -15).then { |z| z.deflate(data, Zlib::FINISH).tap { z.close } }
          head = [20, 0x800, 8, 0, 0x21, Zlib.crc32(data), packed.bytesize, data.bytesize, name.bytesize, 0]
          list << [0x02014b50, 20, *head, 0, 0, 0, 0, body.bytesize].pack('VvvvvvvVVVvvvvvVV') << name.b
          body << [0x04034b50, *head].pack('VvvvvvVVVvv') << name.b << packed
        end
        body + list + [0x06054b50, 0, 0, files.size, files.size, list.bytesize, body.bytesize, 0].pack('VvvvvVVv')
      end
    end
  end
end
