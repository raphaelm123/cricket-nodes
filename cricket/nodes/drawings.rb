# frozen_string_literal: true

require_relative '../geom/drawings'

module Cricket
  node 'part_drawings', 'Part drawings', category: 'Making',
       keywords: ['shop drawing', 'workshop', 'dimension', 'dimensions', 'layout', 'orient', 'orientation', 'fabrication', 'manufacturing', 'detail', 'sheet', 'pdf', 'views', 'section'],
       doc: 'Makes a workshop drawing of every different part. Each part is turned to lie on its largest side with its length from left to right, however it stands ' \
            'in the model, and gets views of every side with work on it, a small 3D view and dimensions: overall sizes, steps and angles in the outline, and the places, sizes and depths of holes, mortises and notches. Equal parts get one ' \
            'drawing with their number of pieces. Wire Drawings into Drawing sheet.' do
    input :parts, :geometry, access: :tree, default: [], doc: 'Solids, plates or copies. A copy that holds several solids counts as several pieces'
    input :made, :any, access: :list, default: [], doc: "From How it's made, in place of Parts: the drawings then have the names, materials and numbers that Export uses"
    input :names, :text, access: :list, default: [], doc: 'One for all, one for each connected shape, or one for each different part. An empty text keeps the name a copy has already'
    input :materials, :text, access: :list, default: [], doc: 'Given like Names. Use the same as for Parts list, so that the numbers agree'
    input :prefix, :text, default: '', doc: 'Put in front of every number, for example P'
    input :mirrored, :text, default: 'own number', options: ['same number', 'own number'], doc: 'own number: a mirror image is another part with its own drawing. Set it the same in Parts list'
    input :facing, :vector, access: :list, default: [], doc: 'The side that is drawn as the front, as a direction in the model. One for all, or one for each different part. Leave out for the largest side'
    input :dimensions, :any, access: :list, default: [], doc: 'From Dimension, Angle dimension or Point positions. What lies on one part is added to the drawing of that part'
    input :tolerance, :number, default: 0.1, min: 0.001, max: 100, doc: 'Parts that differ less than this many mm are equal'
    output :drawings, :any, access: :list, doc: 'For Drawing sheet'
    output :table, :text, doc: 'The parts as a table, for the Parts list input of Drawing sheet'
    output :numbers, :text, access: :list, doc: 'The numbers of the different parts'
    output :counts, :int, access: :list
    output :sizes, :vector, access: :list, doc: 'Length, width and thickness of each part as x, y and z'
    output :flat_parts, :mesh, access: :list, doc: 'One of each part, turned as in its drawing, with its middle at 0, 0, 0'
    compute do |i, ctx|
      sizes = i[:dimensions].flatten.compact
      raise CricketError, 'Dimensions takes the Dimension output of Dimension, Angle dimension or Point positions' unless sizes.all?(Dimension)

      made = i[:made].flatten.compact
      raise CricketError, "Made takes the Made output of How it's made" unless made.all?(FabricationPack::Made)
      next Workshop.drawn(FabricationPack.new(made, 'Parts', {}, sizes: sizes)) if made.any?

      shapes = [i[:parts]].flatten.compact
      raise CricketError, "Connect Parts, or Made from How it's made" if shapes.empty?

      pieces = PartsList.pieces(shapes)
      raise CricketError, 'There are no parts to draw' if pieces.empty?

      grouping = { tolerance: i[:tolerance].to_f, apart: i[:mirrored] == 'own number' }
      plain = PartsList.group(pieces, pieces.map { |p| PartsList::Label.new(p.name) }, **grouping)
      columns = { name: [i[:names], 'Names'], material: [i[:materials], 'Materials'] }
      parts = columns.each_value.all? { |list, _| list.empty? } ? plain : PartsList.group(pieces, Listing.labels(columns, shapes.size, pieces, plain), **grouping)
      raise CricketError, "#{parts.size} different parts are too many. Draw at most #{Drawings::MOST_PARTS}" if parts.size > Drawings::MOST_PARTS

      facing = i[:facing].empty? ? nil : Values.fit(i[:facing], parts.size, 'Facing')
      sheets = parts.each_with_index.map do |p, k|
        way = facing && facing[k]
        raise CricketError, 'Facing must have a length' if way&.zero?

        Drawings.part_of(p, "#{i[:prefix]}#{k + 1}", sizes, facing: way)
      end
      round = sheets.count { |s| !s.flat && !s.round }
      ctx.warn("#{Fabrication.count(round, 'part')} without a flat side: only the overall sizes are drawn") if round.positive?
      Workshop.drawings(sheets, [['No', 'Name', 'Count', 'Length mm', 'Width mm', 'Thickness mm', 'Material']] + sheets.map { |s| [s.number, s.name, s.count, *s.size.map { |v| Drawings.number(v) }, Drawings.material_text(s.material)] })
    end
  end

  node 'drawing_set', 'Drawing sheet', category: 'Making',
       keywords: ['layout', 'pdf', 'sheet', 'plan', 'elevation', 'section', 'title block', 'dimension', 'print', 'drawing', 'export', 'page', 'documentation', 'parts list', 'schedule'],
       doc: 'Makes a set of drawings to scale, as a LayOut file you can go on editing or as a PDF. The page is shown on this node, and views can be dragged to another place. It can hold a 3D view, plan, front, side and section with dimensions, a page of drawings for ' \
            'the parts, the parts list as a table, the cutting sheets, and a page for each of the saved settings. Wire it into Export, or save it with the button on this node or in Entity Info. ' \
            'The views show everything this recipe makes.' do
    input :title, :text, default: 'Drawings'
    input :project, :text, default: ''
    input :author, :text, default: '', label: 'Drawn by'
    input :code, :text, default: '', label: 'Number'
    input :paper, :text, default: 'A3', options: Drawings::PAPERS.keys, doc: 'Always lying on its long side'
    input :scale, :number, default: 0, min: 0, max: 100_000, doc: 'Of the plan and side views: 50 means 1:50. 0 = the largest usual scale that fits'
    input :view_3d, :bool, default: true, label: '3D view'
    input :plan, :bool, default: true, doc: 'Seen from above'
    input :front, :bool, default: true
    input :side, :bool, default: true, doc: 'Seen from the left'
    input :section, :bool, default: false, doc: 'Cut from left to right, seen from the front'
    input :section_at, :number, default: 0.5, min: 0.01, max: 0.99, doc: 'Where it is cut: 0 is the front, 1 the back'
    input :settings, :bool, default: true, doc: 'A table with the controls and their values beside the 3D view'
    input :dimensions, :any, access: :list, default: [], doc: 'Your own sizes, from Dimension and Angle dimension. Each goes to the view that shows it best'
    input :parts, :any, access: :list, default: [], doc: 'Drawings from Part drawings'
    input :per_page, :text, default: '4', options: %w[1 2 3 4 6], label: 'Parts on a page', doc: 'With 3 they stand below each other: good for long parts'
    input :table, :text, default: '', label: 'Parts list', doc: 'CSV from Parts list, or any other table as CSV'
    input :cutting, :any, default: nil, required: false, label: 'Cutting sheets', doc: 'The File output of Cutting file. Each sheet gets a page'
    input :saved, :bool, default: false, label: 'Saved settings', doc: 'A page with a picture and the values for each of the saved settings. Each one is worked out anew, which takes time'
    input :moves, :any, access: :tree, default: nil, required: false, label: 'Moved views', wire: false, doc: 'Filled by dragging on the page: [right, down] in mm on paper for each view'
    output :drawing, :any, doc: 'For Export'
    output :report, :text, doc: 'What will be in it'
    compute do |i, ctx|
      parts = i[:parts].flatten.compact
      raise CricketError, 'Parts takes the Drawings output of Part drawings' unless parts.all?(Drawings::PartSheet)
      raise CricketError, 'Cutting sheets takes the File output of Cutting file' unless i[:cutting].nil? || i[:cutting].is_a?(Cutting::Sheet)

      views = { '3D' => :view_3d, 'plan' => :plan, 'front' => :front, 'side' => :side, 'section' => :section }.select { |_, k| i[k] }.keys
      sizes = i[:dimensions].flatten.compact
      raise CricketError, 'Dimensions takes the Dimension output of Dimension, Angle dimension or Point positions' unless sizes.all?(Dimension)

      moves = i[:moves].is_a?(Hash) ? i[:moves].select { |_, v| v.is_a?(Array) && v.size == 2 && v.all?(Numeric) } : {}
      table = Drawings.table(i[:table])
      set = Drawings::Set.new(paper: i[:paper], title: i[:title], project: i[:project], author: i[:author], code: i[:code], views: views, section: i[:section_at].to_f,
                              scale: i[:scale].zero? ? nil : 1 / i[:scale].to_r, parts: parts, per_page: i[:per_page].to_i, table: table, cutting: i[:cutting],
                              states: i[:saved] ? [] : nil, controls: i[:settings] ? [] : nil, sizes: sizes, moves: moves)
      set.lost.each { |s| ctx.warn("The size #{s.label} is not seen at its true length in any of these views. Switch on another view") }
      says = []
      says << "Views: #{views.join(', ')}" if views.any?
      says << Fabrication.count(sizes.size, 'own size') if sizes.any?
      says << "#{Fabrication.count(parts.size, 'part drawing')} on #{Fabrication.count(set.part_pages.size, 'page')}" if parts.any?
      says << "Parts list with #{Fabrication.count(table.size - 1, 'row')}" if table
      says << 'Cutting sheets' if i[:cutting]
      says << 'A page for each of the saved settings' if i[:saved]
      raise CricketError, 'There is nothing to draw. Switch on a view, or connect parts' if says.empty?

      { drawing: set, report: "#{i[:paper]}\n#{says.join("\n")}" }
    end
  end
end
