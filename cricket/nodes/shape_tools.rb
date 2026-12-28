# frozen_string_literal: true

require_relative '../geom/shape_tools'

module Cricket
  node 'flat_face', 'Flat face', category: 'Surfaces',
       keywords: ['boundary surfaces', 'boundary', 'planar surface', 'fill', 'cap', 'region', 'face from curves', 'holes', 'islands', 'patch'],
       doc: 'Fills closed flat curves with flat faces that have no thickness. A curve inside another becomes a hole, and a curve inside that hole a face again. ' \
            'Faces look up. Upright ones look to the back (y), or else to the right (x), whichever way the curve was drawn.' do
    input :curves, :curve, access: :list, doc: 'Closed flat curves. They may lie in different planes, but must not cross each other'
    input :holes, :curve, access: :list, default: [], doc: 'Closed curves that are always holes'
    input :flip, :bool, default: false, label: 'Look the other way'
    output :faces, :mesh, access: :list, doc: 'One for each face, in the order of the curves. Thicken makes them solid'
    output :areas, :number, access: :list, doc: 'Without the holes, in square mm'
    compute do |i, ctx|
      raise CricketError, 'There are no curves to fill' if i[:curves].empty?

      work = ShapeTools::Outlines.new(i[:curves], i[:holes])
      faces = work.faces
      work.notes.each { |n| ctx.warn(n) }
      raise CricketError, 'The holes leave nothing of these curves' if faces.empty?

      faces = faces.map(&:flip) if i[:flip]
      { faces: faces, areas: faces.map(&:area) }
    end
  end

  node 'skew', 'Skew', category: 'Transform', keywords: ['shear', 'slant', 'lean', 'oblique', 'italic', 'tilt', 'incline', 'parallelogram'],
       doc: 'Slants geometry, like pushing a pile of paper over: everything slides sideways, further the higher it is above the plane. What lies on the plane stays ' \
            'where it is, and heights stay the same. Copies stay light copies.' do
    input :geometry, :geometry
    input :angle, :number, default: 20, min: -89, max: 89, doc: 'How far upright lines lean over, in degrees'
    input :direction, :vector, required: false, doc: 'Which way it leans. Leave out for the x direction of the plane'
    input :plane, :plane, default: GROUND, doc: 'What lies on it stays put'
    input :distance, :number, required: false, doc: 'Instead of the angle: how many mm it slides at Height'
    input :height, :number, default: 1000, doc: 'Height above the plane where Distance is reached'
    output :geometry, :geometry
    compute do |i|
      raise CricketError, 'The direction has no length' if i[:direction]&.zero?
      raise CricketError, 'Height must not be 0: the plane itself stays put' if i[:distance] && i[:height].abs < 1e-6

      slope = i[:distance] ? i[:distance] / i[:height].to_f : Math.tan(i[:angle] * Math::PI / 180)
      raise CricketError, 'This leans over too far. Use a smaller distance or a larger height' if slope.abs > 1000

      ShapeTools.lean(i[:geometry], ShapeTools.slant(i[:plane], i[:direction] || i[:plane].x, slope))
    end
  end

  node 'clash', 'Do parts touch?', category: 'Measure',
       keywords: ['clash', 'collision', 'interference', 'overlap', 'intersect', 'collide', 'clearance', 'touching', 'check', 'inside', 'too close'],
       doc: 'Finds parts that run into each other, or that lie inside one another. Parts that only touch, or overlap by less than about 0.02 mm, do not count unless you ask for them. ' \
            'Open meshes and surfaces count where they go through something.' do
    input :a, :geometry, access: :list, label: 'Parts', doc: 'Solids, meshes, surfaces or copies. Round ones are made of flat strips, so a peg overlaps a hole of its own size a little unless their strips line up'
    input :b, :geometry, access: :list, default: [], label: 'Other parts', doc: 'Leave empty to compare each pair once within Parts. With two lists, matching entries across lists also count'
    input :touching, :bool, default: false, label: 'Touching counts', doc: 'Also find parts that only touch'
    input :gap, :number, default: 0, min: 0, label: 'Closer than', doc: 'Also find parts closer together than this, in mm. 0 = off'
    output :pairs, :int, access: :grid, doc: 'The numbers of each two parts found, counted from 0'
    output :kinds, :text, access: :list, doc: 'For each pair: overlap, touch or close'
    output :points, :point, access: :list, doc: 'A place where it happens, for each pair'
    output :found, :bool, access: :list, doc: 'For each part: is it in any pair?'
    output :found_other, :bool, access: :list, doc: 'The same for the other parts'
    output :parts, :geometry, access: :list, label: 'Parts found', doc: 'The other parts come last'
    output :free, :geometry, access: :list, label: 'Parts left', doc: 'Parts that are in no pair'
    output :count, :int, doc: 'Number of pairs'
    compute do |i|
      raise CricketError, 'There are no parts to compare' if i[:a].empty?

      hits = ShapeTools::Clash.new(i[:a], i[:b], touching: i[:touching], gap: i[:gap].to_f).run
      ours = Array.new(i[:a].size, false)
      theirs = Array.new(i[:b].size, false)
      hits.each do |h|
        ours[h.a] = true
        (i[:b].empty? ? ours : theirs)[h.b] = true
      end
      pick = ->(list, flags, want) { list.each_index.select { |k| flags[k] == want }.map { |k| list[k] } }
      { pairs: hits.map { |h| [h.a, h.b] }, kinds: hits.map(&:kind), points: hits.map(&:point), found: ours, found_other: theirs,
        parts: pick.(i[:a], ours, true) + pick.(i[:b], theirs, true), free: pick.(i[:a], ours, false), count: hits.size }
    end
  end

  node 'meeting_lines', 'Lines where shapes meet', category: 'Measure',
       keywords: ['intersect', 'intersection', 'intersection curve', 'brep brep', 'mesh mesh', 'crossing', 'seam', 'weld line', 'section', 'surface surface'],
       doc: 'The lines where the surfaces of two shapes go through or touch each other, joined into long curves. Where they lie flat against each other you get the outline ' \
            'of the area they share: a box on a table gives the outline of its foot.' do
    input :a, :geometry, doc: 'A solid, mesh or surface'
    input :b, :geometry, doc: 'Another one'
    output :curves, :curve, access: :list, doc: 'Closed where they can be, longest first'
    output :meets, :bool, doc: 'Is there at least one line?'
    output :length, :number, doc: 'Of all lines together, in mm. For a weld, for example'
    compute do |i, ctx|
      curves, level = ShapeTools::Meet.lines(Measuring.mesh(i[:a]), Measuring.mesh(i[:b]))
      ctx.warn('These shapes lie exactly on each other, so there is no line where one goes through the other') if level && curves.empty?
      { curves: curves, meets: curves.any?, length: curves.sum(0.0, &:length) }
    end
  end
end
