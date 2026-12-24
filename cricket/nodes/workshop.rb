# frozen_string_literal: true

require_relative '../geom/fabrication_pack'
require_relative '../geom/paper'

module Cricket
  # The names people see for the ways in FabricationPack.
  MADE_BY = { 'automatic' => nil, 'cut from sheet' => 'sheet', 'CNC router' => 'router', 'saw to length' => 'saw', '3D print' => 'print', 'made another way' => 'none' }.freeze

  node 'how_made', "How it's made", category: 'Making',
       keywords: ['fabrication', 'manufacturing', 'method', 'cnc', 'laser', 'router', 'saw', '3d print', 'workshop', 'material', 'sheet', 'bar', 'stock', 'cut'],
       doc: 'Says how parts are made: cut from a sheet, milled by a CNC router, sawn from bars, 3D printed, or another way. Automatic looks at the shape only: thin plates are cut from sheet, ' \
            'plates with hollows go to the router, long straight bars are sawn, other closed shapes up to 500 mm are printed. Wire Made into Export. Use one of these nodes for each kind of part.' do
    input :parts, :geometry, access: :tree, doc: 'Solids, plates or copies'
    input :way, :text, default: 'automatic', options: MADE_BY.keys, label: 'Made by'
    input :name, :text, default: '', doc: 'What the parts are called in lists and drawings. Leave empty for the names they have'
    input :material, :text, default: '', doc: 'For lists and file names, for example Birch plywood. Plates of the same material and thickness share their sheets'
    input :width, :number, default: 2440, min: 50, max: 20_000, label: 'Sheet width'
    input :height, :number, default: 1220, min: 50, max: 20_000, label: 'Sheet height'
    input :gap, :number, default: 10, min: 0, max: 500, label: 'Space between', doc: 'Between parts on a sheet, and along its edges'
    input :kerf, :number, default: 0, min: 0, max: 50, label: 'Width of the cut', doc: 'Of the laser or router. 0 when the machine corrects for it'
    input :bit, :number, default: 6, min: 0.1, max: 100, label: 'Router bit', doc: 'Its diameter in mm. Inside corners get room for it'
    input :bones, :bool, default: true, label: 'Room in corners', doc: 'Little bites in inside corners (dogbones), so that a square part fits where a round bit has been'
    input :drill, :number, default: 12, min: 0, max: 100, label: 'Drill up to', doc: 'Round holes up to this diameter get a drill layer of their own. 0 mills them all'
    input :stock, :number, default: 6000, min: 100, max: 30_000, label: 'Bar length', doc: 'Of the bars you buy'
    input :saw, :number, default: 3, min: 0, max: 50, label: 'Saw cut', doc: 'What the saw takes away'
    input :each, :text, access: :list, default: [], label: 'Part by part', doc: "Another way for each different part, in the order of the report. Use the words of Made by. Leave out to make them all the same way"
    output :made, :any, doc: 'For Export'
    output :report, :text, doc: 'The different parts, with their size and how they are made'
    output :ways, :text, access: :list, doc: 'How each different part is made'
    output :counts, :int, access: :list
    compute do |i, ctx|
      each = i[:each].map { |w| MADE_BY.key?(w) ? MADE_BY[w] : (raise CricketError, "Part by part does not know '#{w}'. Use #{MADE_BY.keys.join(', ')}") }
      shapes = [i[:parts]].flatten.compact
      label = ->(s) { i[:material].empty? ? (Drawings.material_text(s.color) if s.respond_to?(:color)) : i[:material] } # a shade is not a material
      parts = shapes.map { |s| Part.new(name: i[:name].empty? ? 'Part' : i[:name], geometry: [i[:name].empty? || !s.is_a?(Instance) ? s : s.with(name: nil)], material: label.(s)) }
      made = FabricationPack::Made.new(parts: parts, way: MADE_BY[i[:way]], each: each, options: %w[width height gap kerf bit bones drill stock saw].to_h { |k| [k, i[k.to_sym]] })
      next { made: made } if Finer.on?

      pack = FabricationPack.new([made], 'Parts')
      raise CricketError, "Part by part has #{each.size} ways for #{pack.items.size} different parts" if each.any? && each.size != pack.items.size

      Workshop.warn(pack, ctx)
      { made: made, report: Workshop.report(pack), ways: pack.items.map { |p| MADE_BY.key(p.way) }, counts: pack.items.map(&:count) }
    end
  end

  # What the workshop nodes share.
  module Workshop
    module_function

    # Where the points are now that somebody clicked for a dimension. names: which point is which.
    def picked(i, ctx, names)
      picks = i[:link].is_a?(Hash) ? i[:link]['points'].to_a : []
      raise CricketError, names.size == 2 ? 'Press Pick points, or wire points into From and To' : 'Press Pick points, or wire points into Corner, From and To' unless picks.size == names.size

      pieces = Snapping.pieces(i[:of])
      raise CricketError, 'The shape with the picked points is not connected. Press Pick points again' if pieces.empty?

      found = picks.map { |q| Snapping.locate(q, pieces) }
      found.each_with_index { |(_, sure), k| ctx.warn("The #{names[k]} point (#{Snapping::KINDS[picks[k]['kind']]}) is no longer there. Pick the points again") unless sure }
      found.map(&:first)
    end

    def angle_lines(d)
      a, b = [d.a, d.b].map { |q| (q - d.corner) }
      r = [a.length, b.length].min * 0.4
      a, b = a.normalize, b.normalize
      out = [Curve.new([d.corner, d.a]), Curve.new([d.corner, d.b])]
      n = a.cross(b)
      return out if n.length < 1e-6

      steps = [(d.length / 7.5).ceil, 2].max
      out << Curve.new((0..steps).map { |k| d.corner + (a.rotate(n.normalize, d.length * k / steps) * r) })
    end

    def drawn(pack) = drawings(pack.items.map(&:drawing), pack.parts_table)

    def drawings(sheets, table)
      { drawings: sheets, table: table.map { |r| r.map { |v| v.to_s.match?(/[;"\n]/) ? "\"#{v.to_s.gsub('"', '""')}\"" : v.to_s }.join(';') }.join("\n"), numbers: sheets.map(&:number),
        counts: sheets.map(&:count), sizes: sheets.map { |s| V3.new(*s.size) }, flat_parts: sheets.map(&:geometry) }
    end

    def report(pack)
      pack.items.map { |i| "#{i.number} #{i.name}: #{i.count} x #{i.drawing.round ? "#{Drawings.number(i.size[0])} long, Ø#{Drawings.number(i.size[1])}" : i.size.map { |v| Drawings.number(v) }.join(' x ')}, #{MADE_BY.key(i.way)}" }.join("\n")
    end

    def warn(pack, ctx)
      list = pack.problems
      list.first(4).each { |n, s| ctx.warn("Part #{n}: #{s}") }
      ctx.warn("and #{list.size - 4} more") if list.size > 4
    end
  end

  DIRECTIONS = { 'width (x)' => V3::X, 'depth (y)' => V3::Y, 'height (z)' => V3::Z }.freeze

  node 'dimension', 'Dimension', category: 'Making',
       keywords: ['measure', 'size', 'distance', 'length', 'annotation', 'snap', 'drawing', 'linear', 'layout'],
       doc: 'A size between two points, for Drawing sheet and Part drawings. Press Pick points and click two corners, middles of edges or centres of holes in the model: ' \
            'the size then follows when a slider changes the shape. Or wire points into From and To: lists of the same length make several sizes.' do
    input :link, :any, access: :tree, default: nil, required: false, label: 'Picked points', wire: false, doc: 'Filled by Pick points'
    input :of, :geometry, access: :tree, default: [], label: 'On', doc: 'The shapes the picked points are on. Pick points connects this for you'
    input :from, :point, access: :list, default: []
    input :to, :point, access: :list, default: []
    input :direction, :text, default: 'automatic', options: ['automatic', 'straight', *DIRECTIONS.keys], doc: 'automatic: width, depth or height, whichever is largest between the two points. straight: the true distance'
    input :view, :text, default: 'automatic', options: ['automatic', *Drawings::VIEWS.keys], doc: 'The view of Drawing sheet that shows it. automatic: the first in which it has its true length'
    input :text, :text, default: '', doc: 'Written instead of the number. <> stands for the number, as in <> clear'
    input :away, :number, default: 0, min: -300, max: 300, doc: 'Distance in mm on paper from the points to the line, to one side or, when negative, the other. 0 puts it outside the view'
    output :dimension, :any, access: :list, doc: 'For Drawing sheet or Part drawings'
    output :length, :number, access: :list
    output :lines, :curve, access: :list, doc: 'The size as lines and digits, to show it in the model with an Output'
    output :points, :point, access: :list, doc: 'Both ends, one after the other'
    compute do |i, ctx|
      ends = if i[:from].any? || i[:to].any?
               raise CricketError, 'Wire points into both From and To' if i[:from].empty? || i[:to].empty?

               n = [i[:from].size, i[:to].size].max
               Values.fit(i[:from], n, 'From').zip(Values.fit(i[:to], n, 'To'))
             else
               [Workshop.picked(i, ctx, %w[first second])]
             end
      list = ends.map do |a, b|
        d = (b - a).to_a.map(&:abs)
        along = case i[:direction]
                when 'automatic' then DIRECTIONS.values[d.index(d.max)]
                when 'straight' then nil
                else DIRECTIONS[i[:direction]]
                end
        Dimension.new(a: a, b: b, along: along, away: i[:away], text: i[:text], view: i[:view])
      end
      ctx.warn('Both points are at the same height, width or depth in this direction, so the size is 0') if list.any? { |s| s.length < 1e-6 }
      { dimension: list, length: list.map(&:length), lines: list.flat_map { |s| Workshop.lines(s) }, points: list.flat_map { |s| [s.a, s.b] } }
    end
  end

  node 'dimension_angle', 'Angle dimension', category: 'Making',
       keywords: ['angle', 'degrees', 'slope', 'corner', 'mitre', 'bevel', 'measure', 'annotation', 'snap', 'drawing', 'protractor'],
       doc: 'The angle at a corner between the directions to two points, for Drawing sheet and Part drawings. Press Pick points and click the corner first, then a point on ' \
            'each side of it. Or wire points in: lists of the same length make several angles. Part drawings shows slanting edges by itself.' do
    input :link, :any, access: :tree, default: nil, required: false, label: 'Picked points', wire: false, doc: 'Filled by Pick points'
    input :of, :geometry, access: :tree, default: [], label: 'On', doc: 'The shapes the picked points are on. Pick points connects this for you'
    input :corner, :point, access: :list, default: [], doc: 'Where the two sides meet'
    input :from, :point, access: :list, default: []
    input :to, :point, access: :list, default: []
    input :view, :text, default: 'automatic', options: ['automatic', *Drawings::VIEWS.keys], doc: 'The view of Drawing sheet that shows it. automatic: the first that looks at it squarely'
    input :text, :text, default: '', doc: 'Written instead of the number. <> stands for the number'
    input :away, :number, default: 0, min: 0, max: 300, label: 'Radius', doc: 'Of the arc, in mm on paper. 0 chooses one that fits'
    output :dimension, :any, access: :list, doc: 'For Drawing sheet or Part drawings'
    output :angle, :number, access: :list, doc: 'In degrees, from 0 to 180'
    output :lines, :curve, access: :list, doc: 'Both sides and the arc, to show it in the model with an Output'
    compute do |i, ctx|
      wired = i.values_at(:corner, :from, :to)
      ends = if wired.any?(&:any?)
               raise CricketError, 'Wire points into Corner, From and To' if wired.any?(&:empty?)

               n = wired.map(&:size).max
               Values.fit(wired[0], n, 'Corner').zip(Values.fit(wired[1], n, 'From'), Values.fit(wired[2], n, 'To'))
             else
               [Workshop.picked(i, ctx, %w[corner first second])]
             end
      list = ends.map do |c, a, b|
        raise CricketError, 'A point lies on the corner itself, so there is no angle' if [a, b].any? { |q| (q - c).length < 1e-6 }

        Dimension.new(a: a, b: b, corner: c, kind: :angle, away: i[:away], text: i[:text], view: i[:view])
      end
      { dimension: list, angle: list.map(&:length), lines: list.flat_map { |s| Workshop.angle_lines(s) } }
    end
  end

  node 'dimension_points', 'Point positions', category: 'Making',
       keywords: ['ordinate', 'coordinates', 'place', 'position', 'mark', 'drill', 'screw', 'dimension', 'measure', 'annotation', 'spot', 'locate', 'drawing'],
       doc: 'Shows on Part drawings where points lie on a part, measured along it and across it, each with a small cross. For screws, brackets or anything else that has no hole of ' \
            'its own. A point belongs to every part it touches.' do
    input :points, :point, access: :list
    input :text, :text, access: :list, default: [''], doc: 'Written beside the cross. One for all, or one for each point'
    output :dimension, :any, access: :list, doc: 'For the Dimensions input of Part drawings or Export'
    compute do |i|
      raise CricketError, 'There are no points' if i[:points].empty?

      { dimension: i[:points].zip(Values.fit(i[:text], i[:points].size, 'Text')).map { |q, s| Dimension.new(a: q, b: q, kind: :spot, text: s) } }
    end
  end

  module Workshop
    # A size as it is drawn in the model: beside the points, with its number.
    def self.lines(s)
      way = s.along || (s.b - s.a)
      return [] if s.length < 1e-6

      way = way.normalize
      side = way.z.abs > 0.9 ? V3[-1, 0, 0] : V3[0, 0, 1].cross(way).normalize * -1
      far = [s.length * 0.08, 20].max
      a = s.a
      b = a + (way * (s.b - s.a).dot(way))
      ends = [[s.a, a + (side * far * 1.2)], [s.b, b + (side * far * 1.2)]]
      line = [a, b].map { |p| p + (side * far) }
      size = far * 0.5
      up = side * -1
      flip = way.cross(up).z.negative? || (way.z.abs > 0.9 && way.z.negative?)
      frame = Frame.new(((line[0] + line[1]) * 0.5) + (side * size * 0.35 * (flip ? 1 : -1)), flip ? way * -1 : way, flip ? up * -1 : up)
      digits = Registry['label'].then do |spec|
        args = spec.inputs.each_value.to_h { |p| [p.name, Coerce.literal(p.default, p.type)] }
        spec.body.call(args.merge(planes: [frame], text: [s.label], height: size), Context.new)[:lines]
      end
      (ends + [line]).map { |p| Curve.new(p, closed: false) } + [digits].flatten.compact
    end
  end

  node 'export', 'Export', category: 'Making',
       keywords: ['save', 'dxf', 'dwg', 'pdf', 'layout', 'stl', '3mf', 'csv', 'svg', 'file', 'fabrication', 'manufacturing', 'button', 'folder', 'workshop', 'pack'],
       doc: "Saves everything a workshop needs in one new folder, with the button on this node or in Entity Info. Connect How it's made, and Drawing sheet for your own drawings. " \
            'Without a Drawing sheet it makes standard drawings.' do
    input :made, :any, access: :list, doc: "From How it's made. Connect as many as you like. Shapes work too: their method is guessed"
    input :drawings, :any, default: nil, required: false, doc: 'The Drawing output of Drawing sheet'
    input :name, :text, default: '', doc: 'Of the folder. Leave empty for the name of the recipe'
    input :pdf, :bool, default: true, label: 'PDF', doc: 'The drawings to print or send'
    input :layout, :bool, default: true, label: 'LayOut', doc: 'The same drawings, to go on editing'
    input :dxf, :bool, default: true, label: 'DXF', doc: 'Cutting files for laser, router or plasma'
    input :svg, :bool, default: false, label: 'SVG', doc: 'The same cutting files for programs that want SVG'
    input :stl, :bool, default: true, label: 'STL', doc: 'One file for each printed part'
    input :mf, :bool, default: true, label: '3MF', doc: 'All printed parts in one file'
    input :step, :bool, default: false, label: 'STEP', doc: 'Every part as a solid for CAD programs. Holes, balls, bends in tubes and turned shapes are truly round'
    input :btlx, :bool, default: true, label: 'BTLx', doc: 'Timbers from Timber joints, for a joinery machine'
    input :finer, :bool, default: true, label: 'Finer than the model', doc: 'Works out round and curved shapes once more in smaller steps, for STL, 3MF and STEP. The model stays light. Off saves what you see'
    input :csv, :bool, default: true, label: 'CSV', doc: 'The parts list and the saw lists, for Excel'
    input :stickers, :bool, default: false, doc: 'A sheet of labels with a QR code for every piece'
    input :numbers, :bool, default: true, label: 'Engrave numbers', doc: 'Marks every cut part with its number'
    input :separator, :text, default: ';', options: [';', ','], doc: 'Between the columns of a CSV. Excel wants ; in most of Europe and , elsewhere'
    output :report, :text, doc: 'What will be saved, and what to look at first'
    output :file, :any, doc: 'For the button'
    compute do |i, ctx|
      given = i[:made].flatten.compact
      raise CricketError, "Connect How it's made" if given.empty?
      raise CricketError, 'Drawings takes the Drawing output of Drawing sheet' unless i[:drawings].nil? || i[:drawings].is_a?(Drawings::Set)

      made, rest = given.partition { |g| g.is_a?(FabricationPack::Made) }
      odd = rest.find { |g| ![Mesh, Surface, Instance].include?(g.class) }
      raise CricketError, "Made takes the Made output of How it's made, not #{odd.is_a?(Drawings::Set) ? 'drawings' : Coerce.text(odd)}" if odd

      made << FabricationPack::Made.new(parts: rest.map { |s| Part.new(name: 'Part', geometry: [s], material: nil) }, each: [], options: {}) if rest.any?
      next { file: made } if Finer.on?

      files = { 'cutting' => :dxf, 'svg' => :svg, 'stl' => :stl, '3mf' => :mf, 'step' => :step, 'timber' => :btlx, 'saw' => :csv, 'list' => :csv, 'stickers' => :stickers, 'pdf' => :pdf, 'drawings' => :layout }.select { |_, k| i[k] }.keys
      raise CricketError, 'Switch on at least one kind of file' if files.empty?

      pack = FabricationPack.new(made, i[:name], { 'files' => files, 'finer' => i[:finer], 'numbers' => i[:numbers], 'separator' => i[:separator] })
      pack.set = i[:drawings]
      Workshop.warn(pack, ctx)
      { report: Workshop.report(pack), file: pack }
    end
  end
end

module Cricket
  module Workshop
    # Adds the nodes that do what the Fabrication pack window does, connected to what the Outputs show.
    # => [id of the Export node, true when it is new]
    def self.place(graph, result, pack)
      old = graph.nodes.each_value.find { |n| n.type == 'export' }
      return [old.id, false] if old

      wires = ->(v) { v.is_a?(Hash) && v['from'] ? [v['from']].flatten : [] }
      outs = graph.nodes.each_value.select { |n| n.type == 'output' && !n.off && wires.(n.inputs['geometry']).any? }
      fresh = ->(base) { (1..).lazy.map { |k| k == 1 ? base : "#{base}_#{k}" }.find { |id| graph[id].nil? } }
      add = lambda do |base, type, label, inputs|
        id = fresh.(base)
        graph.add('id' => id, 'type' => type, 'label' => label, 'inputs' => inputs.compact)
        id
      end
      defaults = FabricationPack::DEFAULTS
      own = ->(keys) { keys.to_h { |k| [k, pack.options[k]] }.reject { |k, v| v == defaults[k] } }
      made = outs.filter_map do |o|
        values = wires.(o.inputs['geometry']).map { |r| id, port = r.split('.', 2); h = result.values[id]; port ? h&.[](port.to_sym) : h&.values&.first }.flatten.compact
        next if Snapping.pieces(values).empty? # an Output with lines only

        name = o.inputs['name'].is_a?(String) ? o.inputs['name'] : o.title
        material = o.inputs['material'].is_a?(String) && !o.inputs['material'].match?(/\A#|\|/) ? o.inputs['material'] : ''
        part = Part.new(name: name, geometry: values, material: o.inputs['material'].is_a?(String) ? o.inputs['material'] : nil)
        kinds = FabricationPack.new([FabricationPack::Made.new(parts: [part], each: [], options: {})], 'x').items
        ways = kinds.map do |k|
          same = pack.items.find { |i| i.size.zip(k.size).all? { |a, b| (a - b).abs < 0.05 } && (i.volume - k.volume).abs <= 1e-6 * [k.volume.abs, 1].max && i.name.start_with?(k.name[/\A.*?(?= [A-Z]{1,2}\z)|\A.*\z/]) }
          same ? same.way : k.way
        end
        inputs = { 'parts' => o.inputs['geometry'], 'name' => name, 'material' => material.empty? ? nil : material }
        inputs.merge!(own.(%w[width height gap kerf])) if ways.include?('sheet')
        inputs.merge!(own.(%w[width height gap bit bones drill])) if ways.include?('router')
        inputs.merge!(own.(%w[stock saw])) if ways.include?('saw')
        if ways.uniq.size == 1 then inputs['way'] = MADE_BY.key(ways[0])
        else inputs['each'] = ways.map { |w| MADE_BY.key(w) }
        end
        "@#{add.("made_#{o.id}"[0, 40], 'how_made', "How #{name} is made", inputs)}"
      end
      raise CricketError, 'There are no solid parts in this model' if made.empty?

      files = pack.options['files']
      draws = %w[drawings pdf].any? { |f| files.include?(f) }
      if draws
        parts = add.('part_drawings', 'part_drawings', 'Part drawings', { 'made' => made })
        sheet = add.('drawing_sheet', 'drawing_set', 'Drawing sheet', { 'parts' => "@#{parts}.drawings", 'table' => "@#{parts}.table", 'title' => pack.title }.merge(own.(%w[paper project author]).reject { |_, v| v.to_s.empty? }))
      end
      switches = { 'pdf' => 'pdf', 'layout' => 'drawings', 'dxf' => 'cutting', 'svg' => 'svg' }.transform_values { |f| files.include?(f) }
      switches['stl'] = files.include?('print') || files.include?('stl')
      switches['mf'] = files.include?('print') || files.include?('3mf')
      switches['step'] = files.include?('step')
      switches['stickers'] = files.include?('stickers')
      switches['btlx'] = files.include?('timber')
      switches['csv'] = files.include?('list') || files.include?('saw')
      id = add.('export', 'export', 'Export', { 'made' => made, 'drawings' => draws ? "@#{sheet}.drawing" : nil, 'name' => pack.title }.merge(switches, own.(%w[numbers separator finer])))
      ids = made.map { |m| m[1..] } + [parts, sheet, id].compact
      graph.groups << { 'title' => 'Fabrication', 'nodes' => ids, 'color' => '#3a8f8a' }
      [id, true]
    end
  end
end
