# frozen_string_literal: true

require_relative '../geom/clearance'
require_relative '../geom/mesh_repair'
require_relative '../geom/letters'

module Cricket
  node 'clearance', 'Minimum clearance', category: 'Measure',
       keywords: ['gap', 'shortest distance', 'between solids', 'closest', 'nearest', 'mesh to mesh', 'proximity', 'free space', 'safety distance', 'tolerance', 'overlap'],
       doc: 'The true shortest distance between two solids, meshes or surfaces, from face to face and edge to edge, and the place on each where they come ' \
            'closest. 0 when they touch, overlap or one lies inside the other. To check many parts at once, use Do parts touch.' do
    input :a, :geometry, doc: 'A solid, mesh, surface or copy. Round ones are made of flat strips and measured as such'
    input :b, :geometry, doc: 'Another one'
    output :distance, :number, doc: 'In mm'
    output :on_a, :point
    output :on_b, :point
    output :line, :curve, doc: 'From a to b, ready for Dimension. Nothing when they touch'
    output :touch, :bool, doc: 'They touch, overlap or one lies inside the other'
    compute do |i|
      h = Clearance.between(i[:a], i[:b])
      { distance: h.distance, on_a: h.on_a, on_b: h.on_b, line: h.distance.zero? ? nil : Curve.new([h.on_a, h.on_b]), touch: h.distance.zero? }
    end
  end

  node 'repair_mesh', 'Repair mesh', category: 'Meshes',
       keywords: ['fix', 'heal', 'clean', 'weld', 'merge vertices', 'unify normals', 'flip', 'fill holes', 'cap', 'watertight', 'closed', 'solid', 'stl', 'manifold', 'gaps', 'duplicate faces', 'degenerate'],
       doc: 'Makes a sound solid of a damaged mesh, such as an import: joins points, removes double faces and faces without area, closes cracks and holes, and turns all ' \
            'faces the right way. Report says what was done. A sound mesh stays as it is. Shapes that run through themselves are not taken apart.' do
    input :mesh, :mesh
    input :tolerance, :number, default: 0.01, min: 0, max: 1000, doc: 'Points closer together than this become one, in mm. Keep it well below the smallest detail'
    input :largest_hole, :number, default: 100, min: 0, doc: 'Holes up to this size are filled, in mm from corner to corner. 0 fills none. The outer edge of a sheet is not a hole'
    output :mesh, :mesh
    output :closed, :bool, doc: 'Is it a closed solid now?'
    output :report, :text, doc: 'What was done, in words'
    output :open_edges, :curve, access: :list, doc: 'The outlines of what is still open'
    compute do |i, ctx|
      r = MeshRepair.new(i[:mesh], tolerance: i[:tolerance], hole: i[:largest_hole]).run
      if r.too_large.any? && i[:largest_hole].positive?
        n = r.too_large.size
        ctx.warn("#{n == 1 ? 'One hole is' : "#{n} holes are"} larger than Largest hole and left open. To fill #{n == 1 ? 'it' : 'them'}, use #{r.too_large.max.ceil}")
      end
      ctx.warn("#{r.odd == 1 ? 'One hole' : "#{r.odd} holes"} could not be filled without faces that run through each other. See Open edges") if r.odd.positive?
      { mesh: r.mesh, closed: r.closed, report: r.notes.join('. '), open_edges: r.rims }
    end
  end

  node 'text_3d', '3D text', category: 'Solids',
       keywords: ['letters', 'lettering', 'font', 'truetype', 'sign', 'signage', 'logo', 'name', 'write', 'extrude text', 'text to solid', 'word', 'number', 'house number', 'type'],
       doc: 'Solid letters in a font that is on this computer. Equal letters are copies of one shape, so long texts stay light. Bake turns them into solids for cutting. ' \
            'On a computer without the font you get plain built-in letters and a warning. For thin lines to engrave, use Label as lines.' do
    input :text, :text, default: 'Cricket', doc: '\n starts a new line'
    input :font, :text, default: 'Arial', doc: 'Its name, such as Times New Roman. "built-in" gives plain round letters that look the same on every computer'
    input :style, :text, default: 'regular', options: ['regular', 'bold', 'italic', 'bold italic']
    input :height, :number, default: 200, min: 1, max: 100_000, doc: 'Height of the capitals, in mm'
    input :thickness, :number, default: 20, min: 0.01, max: 100_000, doc: 'In mm, along the normal of the plane'
    input :plane, :plane, default: GROUND, doc: 'The text runs along its x and stands along its y. For a wall that you look at towards y, use the normal 0, -1, 0'
    input :align, :text, default: 'left', options: %w[left centred right], doc: 'Where the plane is along each line'
    input :level, :text, default: 'baseline', options: %w[baseline middle top bottom], doc: 'Where the plane is in height. baseline: under the first line. bottom: under the last'
    input :letter_gap, :number, default: 0, min: -100_000, max: 100_000, doc: 'Extra space between letters, in mm. May be negative'
    input :line_gap, :number, default: 1, min: 0.1, max: 100, doc: '1 is normal, 2 is twice as far'
    input :detail, :int, default: 4, min: 1, max: 16, doc: 'Straight pieces for each bend of a letter'
    output :letters, :geometry, access: :list, doc: 'One for each letter, without the spaces'
    output :outlines, :curve, access: :list, doc: 'All outlines and holes on the plane, for a cut file'
    output :width, :number, doc: 'Of the longest line, in mm'
    output :used, :text, label: 'Font used'
    compute do |i, ctx|
      raise CricketError, 'There is no text to write' if i[:text].gsub('\n', '').strip.empty?
      raise CricketError, "This text has #{i[:text].size} letters. Use at most #{Letters::MOST}" if i[:text].size > Letters::MOST

      font, note = Letters.font(i[:font], i[:style])
      ctx.warn(note) if note
      t = Letters.lay_out(i[:text], font, i[:height].to_f, i[:align], i[:level], i[:letter_gap].to_f, i[:line_gap].to_f)
      ctx.warn("There is no letter for: #{t.missing.first(10).join(' ')}. A built-in letter or a box stands there") if t.missing.any?
      letters = []
      outlines = []
      t.spots.each do |c, u, v|
        shape = Letters.solid(font, c, i[:detail], i[:height], i[:thickness])
        next if shape.empty?

        frame = i[:plane].at(i[:plane].point(u, v))
        letters << Instance.new(shape, frame.to_xform)
        Letters.scaled(font, c, i[:detail], i[:height]).each { |o, hs| [o, *hs].each { |l| outlines << Curve.new(l.map { |x, y| frame.point(x, y) }, closed: true) } }
      end
      { letters: letters, outlines: outlines, width: t.wide, used: font ? font.name : Letters::BUILT_IN }
    end
  end
end
