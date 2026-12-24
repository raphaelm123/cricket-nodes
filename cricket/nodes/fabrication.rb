# frozen_string_literal: true

require_relative '../geom/tight_nest'

module Cricket
  node 'outline_boolean', 'Combine outlines', category: 'Curves',
       keywords: ['boolean', 'region union', 'region difference', 'region intersection', 'merge', 'subtract', 'cut', 'trim', 'clip', 'overlap'],
       doc: 'Joins, subtracts or overlaps flat closed curves lying in one plane. Union needs only A: it merges everything that touches. ' \
            'Gives the outlines, largest first, and for each of them a row with its holes. Wire Outlines and Holes straight into Slab.' do
    input :a, :curve, access: :list, doc: 'Flat closed curves'
    input :b, :curve, access: :list, default: [], doc: 'Flat closed curves in the same plane. A grid gives one result for each row, so use Flatten to work with all at once'
    input :operation, :text, default: 'union', options: %w[union difference intersection],
                             doc: 'union: A and B together. difference: A without B. intersection: where A and B overlap'
    input :holes_a, :curve, access: :grid, default: [], label: 'Holes in A', doc: 'For example the holes of another Combine outlines'
    input :holes_b, :curve, access: :grid, default: [], label: 'Holes in B'
    output :outlines, :curve, access: :list
    output :holes, :curve, access: :grid, doc: 'One row for each outline. A row may be empty'
    output :area, :number, doc: 'Total area without the holes, in square mm'
    compute do |i, ctx|
      found = Fabrication.combine(i[:a], i[:holes_a].flatten.compact, i[:b], i[:holes_b].flatten.compact, i[:operation])
      ctx.warn('Nothing is left') if found.empty?
      { outlines: found.map(&:first), holes: found.map(&:last),
        area: found.sum(0.0) { |o, hs| Poly.area_vector(o.points).length - hs.sum { |h| Poly.area_vector(h.points).length } } }
    end
  end

  node 'cut_solid', 'Cut solid with plane', category: 'Solids',
       keywords: ['split', 'slice', 'trim', 'section', 'half', 'cap', 'trim solid', 'split brep', 'cap holes', 'mesh plane'],
       doc: 'Cuts a solid in two with a plane and closes the cut with a flat face. Front is the side the plane\'s normal points to. ' \
            'A solid gives two solids. An open mesh is cut too, and stays open.' do
    input :mesh, :mesh
    input :plane, :plane, default: GROUND, doc: 'A point cuts level through that point'
    input :keep, :text, default: 'both', options: %w[both front back], doc: 'What Pieces holds'
    output :pieces, :mesh, access: :list, doc: 'The sides that are kept, front first'
    output :front, :mesh, doc: 'Nothing when there is no mesh in front of the plane'
    output :back, :mesh, doc: 'Nothing when there is no mesh behind the plane'
    output :outlines, :curve, access: :list, doc: 'Outlines of the new face'
    output :holes, :curve, access: :grid, doc: 'A row of holes for each outline'
    compute do |i, ctx|
      front, back, rims, whole = Fabrication.cut(i[:mesh], i[:plane])
      ctx.warn('The mesh has open edges, so the cut is left open') if !whole && front && back
      ctx.warn('The plane does not go through the mesh') unless front && back
      kept = { 'both' => [front, back], 'front' => [front], 'back' => [back] }[i[:keep]].compact
      ctx.warn('Nothing is left on that side') if kept.empty?
      { pieces: kept, front: front, back: back, outlines: rims.map(&:first), holes: rims.map(&:last) }
    end
  end

  node 'unroll', 'Unroll flat', category: 'Making',
       keywords: ['unfold', 'develop', 'flatten', 'unroll brep', 'unroll surface', 'net', 'papercraft', 'sheet metal', 'strip', 'template'],
       doc: 'Lays strips, bent surfaces and folded shapes out flat at true size, seen from outside. Every face keeps its shape and folds along ' \
            'its edges. Where a face would land on another, a new piece starts, so shapes that curve both ways fall apart into several. ' \
            'All shapes of a list are numbered through and laid side by side. Wire Label planes into Label as lines for the numbers, ' \
            'and Outlines, Holes, Folds into Lay out on sheets.' do
    input :geometry, :mesh, access: :list, doc: 'Surfaces or meshes. Use the thin surface, not a solid with a thickness'
    input :join, :bool, default: false, doc: 'On: shapes whose edges touch unroll as one'
    input :max_angle, :number, default: 180, min: 0, max: 180, label: 'Cut folds above', doc: 'Edges that fold sharper than this many degrees are cut'
    input :max_size, :number, default: 0, min: 0, label: 'Largest piece', doc: 'Pieces get no longer or wider than about this. 0 = no limit'
    input :min_fold, :number, default: 1, min: 0, max: 180, label: 'Hide folds below', doc: 'Folds flatter than this many degrees are not drawn'
    input :plane, :plane, default: GROUND, doc: 'Where the pieces are laid out. Its origin is the lower left corner'
    input :gap, :number, default: 50, min: 0, doc: 'Space between the pieces'
    output :outlines, :curve, access: :list, doc: 'One for each piece'
    output :holes, :curve, access: :grid, doc: 'A row for each piece'
    output :folds, :curve, access: :grid, doc: 'Fold lines, a row for each piece'
    output :numbers, :int, access: :list, doc: '1, 2, 3 and so on'
    output :label_planes, :plane, access: :list, doc: 'A plane inside each flat piece'
    output :shape_planes, :plane, access: :list, doc: 'The same spot on the real shape, to write the same number there'
    output :shape_index, :int, access: :list, doc: 'Which shape of the list each piece came from. 0 is the first'
    compute do |i|
      meshes = i[:geometry]
      raise CricketError, 'There is nothing to unroll' if meshes.empty?

      meshes = [Mesh.join(meshes)] if i[:join]
      faces = meshes.sum { |m| m.faces.size }
      raise CricketError, "These shapes have #{faces} faces. Unroll at most #{Fabrication::Unroller::MOST} at once" if faces > Fabrication::Unroller::MOST

      from = []
      pieces = meshes.each_with_index.flat_map do |m, k|
        list = Fabrication::Unroller.new(m, split: i[:max_angle], fold: i[:min_fold], longest: i[:max_size]).run
        from.concat([k] * list.size)
        list
      end
      spots = Fabrication.rows(pieces.map { |p| [p.width, p.height] }, i[:gap])
      f = i[:plane]
      put = ->(k, p) { f.point(p[0] + spots[k][0], p[1] + spots[k][1]) }
      line = ->(k, pts, closed) { Curve.new(pts.map { |p| put.(k, p) }, closed: closed) }
      { outlines: pieces.each_with_index.map { |p, k| line.(k, p.loops[0], true) },
        holes: pieces.each_with_index.map { |p, k| p.loops.drop(1).map { |l| line.(k, l, true) } },
        folds: pieces.each_with_index.map { |p, k| p.folds.map { |l| line.(k, l, false) } },
        numbers: (1..pieces.size).to_a, label_planes: pieces.each_with_index.map { |p, k| f.at(put.(k, p.spot)) },
        shape_planes: pieces.map(&:place), shape_index: from }
    end
  end

  node 'nest', 'Lay out on sheets', category: 'Making',
       keywords: ['nesting', 'opennest', 'pack', 'packing', 'cut sheet', 'cutting list', 'laser', 'cnc', 'plywood', 'fabrication', 'bin', 'no-fit polygon', 'true shape'],
       doc: 'Lays flat parts side by side on as few sheets as it can, each as a rectangle or closely by its true outline. Parts are closed curves, or plates ' \
            'and other meshes lying in any plane: these are laid on their largest side. Holes, lines and labels move along with their part. ' \
            'All outputs keep the order of the parts. A part that does not fit is left out with a warning.' do
    input :parts, :geometry, access: :list, doc: 'Flat closed curves, or thin plates in any position'
    input :holes, :curve, access: :grid, default: [], doc: 'A row for each part, or one list: each then goes with the part it lies on'
    input :lines, :curve, access: :grid, default: [], doc: 'Fold or engraving lines, given like Holes'
    input :labels, :curve, access: :grid, default: [], doc: 'Lines of the labels, given like Holes'
    input :width, :number, default: 2440, min: 0.001, label: 'Sheet width'
    input :height, :number, default: 1220, min: 0.001, label: 'Sheet height'
    input :gap, :number, default: 10, min: 0, doc: 'Smallest space between parts'
    input :margin, :number, default: 10, min: 0, doc: 'Space kept free along the edges of the sheet'
    input :turning, :text, default: 'quarter', options: %w[none quarter best],
                           doc: 'none: keep the direction, for grain. quarter: may turn by 90 degrees. best: first turn each part so that it takes the least room'
    input :packing, :text, default: 'boxes', options: %w[boxes tight],
                           doc: 'boxes: each part takes a rectangle, quick. tight: by the true outlines, also into holes and hollows. Takes seconds for many parts, and with best turning tries more angles'
    input :plane, :plane, default: GROUND, doc: 'Lower left corner of the first sheet'
    input :sheet_gap, :number, default: 200, min: 0, doc: 'Space between the sheets'
    output :parts, :geometry, access: :list, doc: 'The parts on their sheets, in the order they came. Nothing for a part that did not fit'
    output :holes, :curve, access: :grid, doc: 'A row for each part'
    output :lines, :curve, access: :grid, doc: 'A row for each part'
    output :labels, :curve, access: :grid, doc: 'A row for each part'
    output :sheets, :curve, access: :list, doc: 'Outlines of the sheets'
    output :sheet_numbers, :int, access: :list, doc: 'The sheet of each part. 1 is the first'
    output :used, :number, access: :list, doc: 'Share of each sheet covered by parts, 0 to 1'
    output :label_planes, :plane, access: :list, doc: 'A plane on top of each part, well inside it, for Label as lines'
    output :from_planes, :plane, access: :list, doc: 'With To planes and the Orient node anything else can follow the parts'
    output :to_planes, :plane, access: :list, doc: 'The middle of each part on its sheet'
    output :transforms, :transform, access: :list, doc: 'The move of each part'
    output :sheet_planes, :plane, access: :list, doc: 'Lower left corner of each sheet'
    compute do |i, ctx|
      shapes = i[:parts]
      most = Fabrication::Packing::MOST
      raise CricketError, 'There are no parts to lay out' if shapes.empty?
      raise CricketError, "#{shapes.size} parts are too many. Lay out at most #{most} at once" if shapes.size > most

      wide = i[:width] - (2 * i[:margin])
      high = i[:height] - (2 * i[:margin])
      raise CricketError, 'The margin leaves no room on the sheet' if wide <= 0 || high <= 0

      parts = shapes.each_with_index.map { |s, k| Fabrication.sheet_part(s, k + 1, i[:turning] == 'best') }
      { holes: 'hole', lines: 'line', labels: 'label line' }.each do |field, word|
        lost = Fabrication.hand_out(i[field], parts, field)
        ctx.warn("#{Fabrication.count(lost, word)} left out: not on any part") if lost.positive?
      end
      gap = i[:gap]
      put, count = Fabrication.arrange(parts, wide, high, gap, i[:turning], i[:packing])
      out = put.each_index.reject { |k| put[k] }
      unless out.empty?
        list = out.first(4).map { |k| "#{k + 1} (#{parts[k].width.round} x #{parts[k].height.round} mm)" }.join(', ')
        text = "Too big for the sheet: part #{list}#{" and #{out.size - 4} more" if out.size > 4}"
        raise CricketError, "#{text}. Use a larger sheet" if out.size == parts.size

        ctx.warn(text)
      end
      across = [Math.sqrt(count * i[:height] / i[:width].to_f).ceil, 1].max
      corners = Array.new(count) { |k| i[:plane].at(i[:plane].point((k % across) * (i[:width] + i[:sheet_gap]), -(k / across) * (i[:height] + i[:sheet_gap]))) }
      targets = parts.each_index.map do |k|
        sheet, x, y, angle, _, _, ox, oy = put[k]
        next unless sheet

        c = corners[sheet]
        c.at(c.point(x + i[:margin] + ox, y + i[:margin] + oy)).spin(angle)
      end
      moves = parts.each_with_index.map { |p, k| targets[k] && Xform.between(p.frame, targets[k]) }
      spots = parts.each_with_index.map do |p, k|
        next unless moves[k]

        c = corners[put[k][0]].at(targets[k].point(*Fabrication.label_spot(p), p.thick))
        w, h = put[k][4, 2]
        h > w * 1.5 ? c.spin(90) : c
      end
      area = Array.new(count, 0.0)
      parts.each_with_index do |p, k|
        next unless put[k]

        cut = p.shape.is_a?(Curve) ? p.holes.sum { |h| Poly.area_vector(h.points).length } : 0
        area[put[k][0]] += [p.area - cut, 0].max
      end
      follow = ->(field) { parts.each_with_index.map { |p, k| moves[k] ? p[field].map { |c| c.transform(moves[k]) } : [] } }
      { parts: parts.each_with_index.map { |p, k| moves[k] && p.shape.transform(moves[k]) },
        holes: follow.(:holes), lines: follow.(:lines), labels: follow.(:labels),
        sheets: corners.map { |c| Curve.new([[0, 0], [i[:width], 0], [i[:width], i[:height]], [0, i[:height]]].map { |x, y| c.point(x, y) }, closed: true) },
        sheet_numbers: put.map { |s| s && (s[0] + 1) }, used: area.map { |a| a / (i[:width] * i[:height]) },
        label_planes: spots, from_planes: parts.map(&:frame), to_planes: targets, transforms: moves, sheet_planes: corners }
    end
  end

  node 'label', 'Label as lines', category: 'Making',
       keywords: ['text', 'tag', 'number', 'numbering', 'engrave', 'single line font', 'text tag', 'text to curves', 'write', 'letters', 'name parts'],
       doc: 'Writes text as single lines that a laser, plotter or router can follow. Without a text it numbers the planes: 1, 2, 3. ' \
            'Gives one row of curves for each plane.' do
    input :planes, :plane, access: :list, doc: 'One label on each. Points work too'
    input :text, :text, access: :list, default: [], doc: 'One text for all, or one for each plane. Leave out to number them. \n starts a new line'
    input :prefix, :text, default: '', doc: 'Put in front of every text or number, for example P-'
    input :start, :int, default: 1, doc: 'The first number'
    input :height, :number, default: 50, min: 0.001, doc: 'Height of the capitals'
    input :align, :text, default: 'centred', options: %w[centred left], doc: 'centred: the plane is in the middle of the text. left: the text starts there'
    output :lines, :curve, access: :grid, doc: 'A row of curves for each label'
    output :texts, :text, access: :list, doc: 'What was written'
    compute do |i, ctx|
      planes = i[:planes]
      given = i[:text].map { |t| t.gsub('\n', "\n") }
      if given.empty? || given == ['']
        texts = Array.new(planes.size) { |k| "#{i[:prefix]}#{i[:start] + k}" }
      else
        if given.size != 1 && given.size != planes.size
          raise CricketError, "The lists have different lengths: Text has #{given.size}, Planes has #{planes.size}. Use one text, or the same number of texts"
        end
        texts = Array.new(planes.size) { |k| i[:prefix] + given[given.size == 1 ? 0 : k] }
      end
      letters = texts.sum(&:size)
      raise CricketError, "This makes #{letters} letters. Use at most 50000" if letters > 50_000

      odd = texts.join.tr(*Fabrication::Strokes::PLAIN).gsub(/[[:cntrl:]]/, '').each_char.uniq.reject { |c| Fabrication::Strokes::GLYPHS.key?(c) }
      ctx.warn("Drawn as a box, there is no letter for: #{odd.first(10).join(' ')}") if odd.any?
      { lines: planes.zip(texts).map { |f, t| Fabrication::Strokes.write(t, f, i[:height], i[:align] == 'centred') }, texts: texts }
    end
  end
end
