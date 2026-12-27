# frozen_string_literal: true

require_relative '../geom/parts_list'
require_relative '../geom/fasteners'
require_relative '../geom/settle'

module Cricket
  # What the parts list and the cut list have in common.
  module Listing
    SEPARATORS = { ',' => ',', ';' => ';', 'tab' => "\t" }.freeze

    module_function

    # One value for all, one for each connected thing, or one for each different part. Gives [values by item, values by part].
    def spread(list, items, parts, what)
      case list.size
      when 0 then [nil, nil]
      when 1 then [Array.new(items, list[0]), nil]
      when items then [list, nil]
      when parts then [nil, list]
      else
        raise CricketError, "#{what} has #{list.size} values, but #{Fabrication.count(items, 'shape')} came in and there are #{Fabrication.count(parts, 'different part')}. " \
                            'Use one value, one for each shape, or one for each different part'
      end
    end

    # What is known of each piece: from the lists, or the name its copy has already.
    def labels(columns, items, pieces, plain)
      number = plain.each_with_index.to_h.compare_by_identity
      labels = pieces.map { |p| PartsList::Label.new(p.name) }
      columns.each do |field, (list, what)|
        by_item, by_part = spread(list, items, plain.size, what)
        pieces.each_with_index do |p, k|
          v = by_item ? by_item[p.item] : by_part && by_part[number[p.part]]
          labels[k][field] = v unless v.nil? || v == ''
        end
      end
      labels
    end
  end

  node 'parts_list', 'Parts list', category: 'Making',
       keywords: ['bom', 'bill of materials', 'schedule', 'count', 'quantity', 'takeoff', 'weight', 'cost', 'price', 'csv', 'excel', 'table', 'part numbers', 'cut list',
                  'inventory', 'peter', 'elefront'],
       doc: 'Counts the parts of a design and measures each one: length, width, thickness, area, volume, weight, cost. Parts that are equal get the same number, ' \
            'however they are moved, turned or mirrored. Copies inside copies count too. Curves count as bars. Wire Text into Panel to read it, ' \
            'Lines into an Output to put the table beside the model, and Label planes and Numbers into Label as lines. ' \
            'It is worked out when you press its button or save the drawings, so that changing the model stays quick. A list that an Output shows is always up to date.' do
    input :parts, :geometry, access: :tree, doc: 'Solids, plates, copies, or curves for bars. A copy that holds several solids counts as several pieces'
    input :names, :text, access: :list, default: [], doc: 'One for all, one for each connected shape, or one for each different part in the order of the list. An empty text keeps the name a copy has already, as bolts do'
    input :materials, :text, access: :list, default: [], doc: 'Given like Names'
    input :density, :number, access: :list, default: [], min: 0, doc: 'In kg per m3, for the weight. Given like Names. Steel 7850, aluminium 2700, oak 700, plywood 600, concrete 2400, glass 2500'
    input :price, :number, access: :list, default: [], min: 0, doc: 'Price of one unit. Given like Names'
    input :price_per, :text, default: 'piece', options: PartsList::AMOUNTS.keys, doc: 'The unit of Price. m: by length. m2: length times width'
    input :profile, :curve, access: :list, default: [], doc: 'For curves: the outline of the bar, and the outline of its hollow if it is a tube'
    input :mirrored, :text, default: 'same number', options: ['same number', 'own number'], doc: 'same number: mirror images are one part, and the list says how many are mirrored'
    input :prefix, :text, default: '', doc: 'Put in front of every number, for example P'
    input :tolerance, :number, default: 0.1, min: 0.001, max: 100, doc: 'Parts that differ less than this many mm are equal'
    input :decimals, :int, default: 1, min: 0, max: 4, doc: 'For the sizes in mm'
    input :separator, :text, default: ',', options: Listing::SEPARATORS.keys, label: 'CSV separator', doc: 'Excel in many European countries expects ;'
    input :title, :text, default: 'Parts list'
    input :plane, :plane, default: GROUND, doc: 'Where the table is drawn: its upper left corner'
    input :text_height, :number, default: 40, min: 0.001, doc: 'Height of the capitals in the drawn table'
    output :text, :text, doc: 'The table, for Panel. Areas, volume, weight and cost are for all pieces of a part together'
    output :csv, :text, label: 'CSV', doc: 'The same table for a spreadsheet, without the totals'
    output :table, :text, access: :grid, doc: 'The same table cell by cell: a row of headings, a row for each part, a row of totals'
    output :part_numbers, :text, access: :list, doc: 'The numbers of the different parts, in the order of the list'
    output :part_names, :text, access: :list
    output :counts, :int, access: :list
    output :sizes, :vector, access: :list, doc: 'Length, width and thickness of each part as x, y and z'
    output :one_of_each, :geometry, access: :list, doc: 'The first piece of each part, where it stands'
    output :numbers, :text, access: :list, doc: 'The part number of every single piece'
    output :label_planes, :plane, access: :list, doc: 'A plane on every single piece, for Label as lines'
    output :lines, :curve, access: :list, doc: 'The table drawn as lines: the letters'
    output :rules, :curve, access: :list, doc: 'The lines between the rows and columns'
    output :weight, :number, doc: 'Total in kg'
    output :cost, :number, doc: 'Total'
    compute do |i, ctx|
      { density: 'Density', price: 'Price' }.each { |k, what| raise CricketError, "#{what} cannot be less than 0" if i[k].any?(&:negative?) }

      shapes = [i[:parts]].flatten.compact
      profile = PartsList::Section.of(i[:profile])
      pieces = PartsList.pieces(shapes)
      grouping = { profile: profile, tolerance: i[:tolerance].to_f, apart: i[:mirrored] == 'own number' }
      plain = PartsList.group(pieces, pieces.map { |p| PartsList::Label.new(p.name) }, **grouping)
      columns = { name: [i[:names], 'Names'], material: [i[:materials], 'Materials'], density: [i[:density], 'Density'], price: [i[:price], 'Price'] }
      parts = columns.each_value.all? { |list, _| list.empty? } ? plain : PartsList.group(pieces, Listing.labels(columns, shapes.size, pieces, plain), **grouping)
      open = parts.count { |p| p.kind.volume.nil? }
      ctx.warn("#{Fabrication.count(open, 'part')} not closed, so without volume and weight") if open.positive?
      ctx.warn('Give the bars a profile to get their width, area and volume') if profile.nil? && parts.any? { |p| p.kind.bar? }
      ctx.warn('Set a density to get the weight') if i[:density].empty? && i[:price_per] == 'kg' && i[:price].any?

      numbers = parts.each_with_index.to_h { |p, k| [p, "#{i[:prefix]}#{k + 1}"] }.compare_by_identity
      table = PartsList.table(parts, numbers, i[:price_per], i[:decimals])
      letters, rules = PartsList.draw(table, i[:title], i[:plane], i[:text_height].to_f)
      { text: PartsList.text(table), csv: PartsList.csv(table, Listing::SEPARATORS[i[:separator]]),
        table: [table.head, *table.rows, table.total],
        part_numbers: numbers.values, part_names: parts.map { |p| p.label.name || numbers[p] }, counts: parts.map(&:count), sizes: parts.map { |p| V3.new(*p.size) },
        one_of_each: parts.map { |p| p.pieces[0].then { |q| q.xform ? Instance.new(Shapes.shared([q.shape]), q.xform) : q.shape } },
        numbers: pieces.map { |p| numbers[p.part] }, label_planes: pieces.map { |p| PartsList.label_plane(p) }, lines: letters, rules: rules,
        weight: parts.sum(0.0) { |p| p.weight * p.count }, cost: parts.sum(0.0) { |p| PartsList.cost(p, i[:price_per]) * p.count } }
    end
  end

  node 'cut_list', 'Cut list for bars', category: 'Making',
       keywords: ['cutting list', 'stock', 'cutting stock', 'saw', 'linear', 'nesting', '1d nesting', 'bar', 'timber', 'steel', 'tube', 'profile', 'offcut', 'waste', 'optimise', 'optimize'],
       doc: 'Says how to cut bars of different lengths from stock with the least waste, as text and as a drawing. Up to 40 bars it looks for the very best answer; ' \
            'beyond that a good one. Lengths can come from Curve info, or from the sizes of a Parts list.' do
    input :lengths, :number, access: :list, min: 0, doc: 'In mm'
    input :counts, :int, access: :list, default: [1], min: 0, doc: 'How many of each length. One value, or one for each'
    input :names, :text, access: :list, default: [], doc: 'Written on the bars, one for each length, such as the numbers of a parts list'
    input :stock, :number, default: 6000, min: 0.001, label: 'Stock length'
    input :saw, :number, default: 3, min: 0, max: 100, label: 'Saw width', doc: 'mm that every cut takes away'
    input :trim, :number, default: 0, min: 0, doc: 'mm cut off both ends of the stock first'
    input :separator, :text, default: ',', options: Listing::SEPARATORS.keys, label: 'CSV separator', doc: 'Excel in many European countries expects ;'
    input :plane, :plane, default: GROUND, doc: 'Where the bars are drawn: the upper left corner'
    input :bar_height, :number, default: 150, min: 0.001, doc: 'Height of a drawn bar'
    input :scale, :number, default: 1, min: 0.001, doc: 'Of the drawing along the bars: 1 is full size, 0.1 a tenth'
    output :text, :text, doc: 'For Panel'
    output :csv, :text, label: 'CSV', doc: 'A row for each different way of cutting a bar'
    output :bars_needed, :int, doc: 'Bars of stock to buy'
    output :waste, :number, doc: 'Share of the stock that is lost, in percent, with the saw cuts'
    output :patterns, :number, access: :grid, doc: 'A row for each bar of stock: the lengths to cut from it'
    output :pieces, :curve, access: :list, doc: 'The pieces, drawn as rectangles'
    output :offcuts, :curve, access: :list, doc: 'What is left of each bar'
    output :lines, :curve, access: :list, doc: 'Lengths and names written on the pieces'
    compute do |i, ctx|
      lengths = i[:lengths]
      raise CricketError, 'There are no lengths to cut' if lengths.empty?
      raise CricketError, 'Every length must be more than 0' if lengths.any? { |l| l <= 0 }

      counts = Values.fit(i[:counts], lengths.size, 'Counts')
      raise CricketError, 'A count cannot be less than 0' if counts.any?(&:negative?)

      raise CricketError, 'The scale must be more than 0' unless i[:scale].positive?

      names = i[:names].empty? ? nil : Values.fit(i[:names], lengths.size, 'Names')
      total = counts.sum
      raise CricketError, 'Every count is 0, so there is nothing to cut' if total.zero?
      raise CricketError, "#{total} bars are too many. Cut at most #{CutList::MOST} at once" if total > CutList::MOST

      stock = i[:stock] - (2 * i[:trim])
      raise CricketError, 'The trim leaves nothing of the stock' if stock <= 0

      long = lengths.max
      raise CricketError, "The longest bar is #{Coerce.text(long.to_f.round(1))} mm, but the stock gives only #{Coerce.text(stock.to_f.round(1))} mm" if long > stock + 1e-6

      which = counts.each_with_index.flat_map { |n, k| [k] * n }
      plan = CutList.run(which.map { |k| lengths[k].to_f }, stock.to_f, i[:saw].to_f)
      sheet = CutList::Sheet.new(plan, which, lengths, names, i[:stock].to_f, i[:saw].to_f, i[:trim].to_f)
      drawn = sheet.draw(i[:plane], i[:bar_height].to_f, i[:scale].to_f)
      { text: sheet.text, csv: sheet.csv(Listing::SEPARATORS[i[:separator]]), bars_needed: plan.bars.size, waste: sheet.waste,
        patterns: plan.bars.map { |b| b.items.map { |k| lengths[which[k]] } }, **drawn }
    end
  end

  node 'fastener', 'Bolts and nuts', category: 'Making',
       keywords: ['bolt', 'screw', 'nut', 'washer', 'threaded rod', 'stud', 'thread', 'fastener', 'fixing', 'metric', 'iso', 'm8', 'allen', 'hardware', 'hole', 'clearance'],
       doc: 'Metric bolts, nuts, washers and threaded rods, M3 to M36, on every plane as light copies. A plane lies on the plate where the head sits, and the bolt ' \
            'goes in against its normal. Holes gives the matching circles for Plate with holes and Cutting file.' do
    input :planes, :plane, access: :list, default: [GROUND], doc: 'Where the heads sit. Points will do for bolts that go straight down'
    input :size, :text, default: 'M8', options: Fasteners::SIZES.keys
    input :head, :text, default: 'hex', options: Fasteners::HEADS.keys, doc: 'none: a threaded rod, with a nut on both ends'
    input :grip, :number, default: 20, min: 0, doc: 'Thickness of everything the bolt holds together, in mm. The nut sits below it'
    input :length, :number, default: 0, min: 0, doc: 'Of the bolt, without its head. 0: the shortest standard length that is enough'
    input :nut, :bool, default: true, doc: 'Off: the bolt goes on into what lies below, as deep as it is thick'
    input :washers, :text, default: 'both', options: %w[none head nut both]
    input :fit, :text, default: 'medium', options: Fasteners::FITS, doc: 'How wide the holes are'
    input :real_thread, :bool, default: false, doc: 'Draws the thread itself. Pretty from nearby, but heavy'
    input :detail, :int, default: 24, min: 6, max: 96, doc: 'Sides of a round shaft'
    output :all, :geometry, access: :list, doc: 'Everything together'
    output :bolts, :geometry, access: :list
    output :nuts, :geometry, access: :list
    output :washers, :geometry, access: :list
    output :holes, :curve, access: :list, doc: 'Clearance holes, one on every plane'
    output :bolt_length, :number
    output :name, :text, doc: 'What to order'
    compute do |i, ctx|
      size = Fasteners.size(i[:size])
      raise CricketError, "The grip of #{Coerce.text(i[:grip].to_f)} mm is too long for a bolt" if i[:grip] > 20_000

      set = Fasteners::Joint.new(size, i[:head], i[:grip].to_f, i[:length].to_f, i[:nut], i[:washers])
      ctx.warn("The bolt is #{Coerce.text(set.short.round(1))} mm too short. Set the length to 0 to find the right one") if set.short > 0.01
      out = set.build(i[:planes], i[:detail], i[:real_thread])
      across = size.holes[Fasteners::FITS.index(i[:fit])]
      { all: out.values.flatten, **out, holes: i[:planes].map { |f| Curve.circle(f, across / 2.0, 48) }, bolt_length: set.length, name: set.name }
    end
  end

  node 'settle', 'Drop and settle', category: 'Growth',
       keywords: ['physics', 'gravity', 'pile', 'heap', 'fall', 'collision', 'rigid body', 'box2d', 'flexhopper', 'kangaroo', 'bullet', 'stones', 'rubble', 'pour',
                  'fill', 'scatter', 'floating', 'simulation', 'tumble', 'gabion'],
       doc: 'Lets solids fall until they lie still: on the ground, in a bowl or box, against a wall or on a terrain. They bump, slide, roll and pile up. ' \
            'Boxes, balls and other shapes without hollows fall as they are; hollow shapes fall as if wrapped tightly. Gives light copies. ' \
            'With Count 0 every shape falls from where it stands, which also puts floating things down.' do
    input :shapes, :geometry, access: :list, doc: 'Closed solids of about one size. Several take turns'
    input :count, :int, default: 30, min: 0, max: Settle::MOST, doc: 'How many are poured. 0 = each shape once, from where it is now. Not used with several start planes. 150 take several seconds'
    input :start, :plane, access: :list, default: [], doc: 'One: the middle of the spot where they are poured. Several: one shape starts on each, placed as Place copies does. ' \
                                                          'Leave out to pour over the middle of the container'
    input :container, :geometry, access: :list, default: [], doc: 'What stands still: a bowl, walls, a table or a terrain. May be a solid or an open mesh'
    input :ground, :plane, default: GROUND, doc: 'A flat floor. It may slope. When the container reaches lower, the floor is moved down to its lowest point'
    input :spread, :number, default: 0, min: 0, doc: 'Radius of the spot they are poured over, in mm. 0 = fitted to the container or the number of shapes'
    input :friction, :number, default: 0.5, min: 0, max: 2, doc: '0 = ice, 0.3 = smooth, 0.5 = wood, 0.8 = rough stone. A block slides on a slope steeper than this (rise per run)'
    input :bounce, :number, default: 0, min: 0, max: 0.9, doc: '0 = none, 0.5 = wooden ball, 0.8 = rubber ball'
    input :tumble, :bool, default: true, doc: 'On: poured shapes start turned in all directions. Off: they start upright'
    input :seed, :int, default: 1, doc: 'Another number gives another pile'
    output :copies, :geometry, access: :list
    output :planes, :plane, access: :list, doc: 'Where the ground plane of each shape went, for Place copies or Orient'
    output :at_rest, :bool, doc: 'Off when something was still moving at the end'
    compute do |i, ctx|
      shapes = i[:shapes]
      raise CricketError, 'There are no shapes to drop' if shapes.empty?

      solids = shapes.map { |s| Settle.solid(s) }
      still = i[:container].map { |s| Coerce.convert(s, :mesh) }
      starts = i[:start]
      poured = starts.size < 2 && i[:count].positive?
      planes = if poured then Settle.pour(solids, i[:count], still, starts[0], i[:ground], i[:spread].to_f, i[:seed], i[:tumble])
               elsif starts.empty? then Array.new(shapes.size) { Frame.new }
               else starts
               end
      r = Settle.run(solids, planes, container: still, ground: i[:ground], friction: i[:friction], bounce: i[:bounce], hang: poured)
      r.notes.uniq.each { |n| ctx.warn(n) }
      copies = r.frames.each_with_index.map { |f, k| Shapes.copies([shapes[k % shapes.size]], [f.to_xform])[0] }
      { copies: copies, planes: r.frames, at_rest: r.rest }
    end
  end
end
