# frozen_string_literal: true

# Shapes to blend, cut, hollow and fill, in the manner of nTop. Every input called shape takes a
# field, but also any solid, curve or point: those are turned into fields on the way in.
module Cricket
  node 'field_box', 'Field box', category: 'Fields', keywords: %w[cube block rounded implicit sdf],
       doc: 'A box to blend or cut with, centred on its plane. Its edges can be rounded.' do
    input :plane, :plane, default: [0, 0, 0], doc: 'The middle of the box, and which way it faces'
    input :size, :vector, default: [200, 200, 200]
    input :rounding, :number, default: 0, min: 0, doc: 'Radius of the edges'
    output :field, :field
    compute do |i|
      raise CricketError, 'Every side of the box must be more than 0' unless i[:size].to_a.min.positive?

      Field.box(i[:plane], i[:size], i[:rounding].to_f)
    end
  end

  node 'field_ball', 'Field ball', category: 'Fields', keywords: %w[sphere implicit sdf hole],
       doc: 'A ball to blend or cut with. Give several centres for several balls.' do
    input :centre, :point, default: [0, 0, 0]
    input :radius, :number, default: 100
    output :field, :field
    compute do |i|
      raise CricketError, 'The radius must be more than 0' unless i[:radius].positive?

      Field.ball(i[:centre], i[:radius].to_f)
    end
  end

  node 'field_cylinder', 'Field cylinder', category: 'Fields', keywords: %w[drill hole bolt bore pin disc implicit sdf],
       doc: 'A cylinder standing on a plane, to blend or to drill with. Give several planes or points for several holes.' do
    input :plane, :plane, default: [0, 0, 0], doc: 'The middle of its foot, and which way it stands'
    input :radius, :number, default: 50
    input :height, :number, default: 100
    input :rounding, :number, default: 0, min: 0, doc: 'Radius of the two edges'
    output :field, :field
    compute do |i|
      raise CricketError, 'The radius and the height must be more than 0' unless i[:radius].positive? && i[:height].positive?

      Field.cylinder(i[:plane], i[:radius].to_f, i[:height].to_f, i[:rounding].to_f)
    end
  end

  node 'field_bar', 'Field bar', category: 'Fields', keywords: %w[pipe tube rod capsule cylinder drill hole implicit sdf],
       doc: 'A round bar along a curve, with round ends. Cut with it to drill a hole or a channel.' do
    input :curve, :curve
    input :radius, :number, default: 30
    output :field, :field
    compute do |i|
      raise CricketError, 'The radius must be more than 0' unless i[:radius].positive?

      c = i[:curve]
      Field.bar(c.closed ? c.points + [c.points[0]] : c.points, i[:radius].to_f)
    end
  end

  node 'field_formula', 'Field from formula', category: 'Fields', keywords: %w[equation function implicit maths sdf],
       doc: 'The shape where a formula in x, y and z is below 0, kept to a box. x, y and z are millimetres from the middle of the ' \
            'box; angles are in degrees. Offsets and walls are only true to size if the formula gives a distance in millimetres.' do
    input :formula, :text, default: 'sqrt(x^2 + y^2 + z^2) - a + b * sin(x * 4) * sin(y * 4) * sin(z * 4)', doc: 'May use x, y, z, a, b and c'
    input :a, :number, default: 90
    input :b, :number, default: 8
    input :c, :number, default: 0
    input :centre, :point, default: [0, 0, 0]
    input :size, :vector, default: [240, 240, 240], doc: 'Size of the box'
    output :field, :field
    compute do |i|
      raise CricketError, 'Every side of the box must be more than 0' unless i[:size].to_a.min.positive?

      Field.formula(Expression.parse(i[:formula]), { 'a' => i[:a], 'b' => i[:b], 'c' => i[:c] }, i[:centre], i[:size])
    end
  end

  node 'field_lattice', 'Field lattice', category: 'Fields', keywords: %w[gyroid tpms infill porous truss foam implicit],
       doc: 'A lattice without end. Join it to a shape with "Shared part", or use "Fill with lattice" to do both at once.' do
    input :kind, :text, default: 'gyroid', options: Field::LATTICES
    input :cell, :number, default: 100, min: 0.01, doc: 'Size of one repeat of the pattern'
    input :wall, :number, default: 12, min: 0.01, doc: 'Thickness of the walls or bars'
    output :field, :field
    compute { |i| Field.lattice(i[:kind], i[:cell].to_f, i[:wall].to_f) }
  end

  node 'field_blend', 'Blend shapes', category: 'Fields', keywords: %w[union join merge smooth fillet melt weld boolean add ntop],
       doc: 'Joins shapes into one, with a smooth fillet where they meet. Takes solids, fields, curves and points.' do
    input :shapes, :field, access: :list
    input :blend, :number, default: 30, min: 0, doc: 'Size of the fillet. 0 joins them with a sharp corner'
    output :field, :field
    compute do |i|
      raise CricketError, 'Give some shapes to blend' if i[:shapes].empty?

      Field.union(i[:shapes], i[:blend].to_f)
    end
  end

  node 'field_cut', 'Cut shapes', category: 'Fields', keywords: %w[subtract difference boolean drill hole carve trim ntop],
       doc: 'Takes shapes away from another shape, with a smooth edge if wanted. This is how to cut one solid with another.' do
    input :shape, :field, doc: 'What is cut'
    input :tools, :field, access: :list, doc: 'What is taken away'
    input :blend, :number, default: 0, min: 0, doc: 'Rounds the edge of the cut'
    output :field, :field
    compute { |i| Field.cut(i[:shape], i[:tools], i[:blend].to_f) }
  end

  node 'field_common', 'Shared part', category: 'Fields', keywords: %w[intersect intersection boolean overlap trim keep ntop],
       doc: 'Keeps only what lies inside all the shapes.' do
    input :shapes, :field, access: :list
    input :blend, :number, default: 0, min: 0, doc: 'Rounds the edges in between'
    output :field, :field
    compute do |i|
      raise CricketError, 'Give some shapes to compare' if i[:shapes].empty?

      Field.common(i[:shapes], i[:blend].to_f)
    end
  end

  node 'field_offset', 'Grow or shrink', category: 'Fields', keywords: %w[offset inflate round thicken expand ntop],
       doc: 'Moves the skin of a shape outwards, or inwards when negative. Growing rounds the corners. An open sheet, a curve or a point gets a body this way.' do
    input :shape, :field
    input :by, :number, default: 20
    output :field, :field
    compute { |i| Field.offset(i[:shape], i[:by].to_f) }
  end

  node 'field_shell', 'Hollow out', category: 'Fields', keywords: %w[shell wall skin casing thickness ntop],
       doc: 'Leaves only a wall of even thickness along the skin of a shape.' do
    input :shape, :field
    input :thickness, :number, default: 10, min: 0.01
    input :side, :text, default: 'inside', options: %w[inside both outside], doc: 'Which side of the skin the wall is on'
    output :field, :field
    compute do |i|
      t = i[:thickness].to_f
      Field.shell(i[:shape], *{ 'inside' => [-t, 0.0], 'both' => [-t / 2, t / 2], 'outside' => [0.0, t] }[i[:side]])
    end
  end

  node 'field_smooth', 'Smooth shape', category: 'Fields', keywords: %w[filter blur soften gaussian mean laplacian relax denoise dendro ntop],
       doc: 'Melts away bumps, dents and sharp edges smaller than the given size, and leaves the big shape as it is. Good after wrapping rough meshes. Thin parts get thinner.' do
    input :shape, :field
    input :size, :number, default: 20, min: 0, doc: 'About the size of what disappears, in mm'
    output :field, :field
    compute { |i| i[:size].zero? ? i[:shape] : Field.smooth(i[:shape], i[:size].to_f) }
  end

  node 'field_wrap', 'Wrap', category: 'Fields', keywords: %w[shrinkwrap shrink wrap skin cover envelope closing seal fill holes gaps ntop],
       doc: 'A tight skin around one or many shapes. It bridges gaps, holes and hollows up to the given width, and rounds inner corners.' do
    input :shapes, :field, access: :list, doc: 'Solids, curves, points or fields. For things in your model use From the model'
    input :gap, :number, default: 100, min: 0.01, doc: 'Gaps up to this wide are closed'
    input :distance, :number, default: 0, min: 0, doc: 'Keeps the skin this far off the shapes'
    output :field, :field
    compute do |i|
      raise CricketError, 'Give at least one shape to wrap' if i[:shapes].empty?

      Field.wrap(i[:shapes], i[:gap] / 2.0, i[:distance].to_f)
    end
  end

  node 'field_morph', 'Morph', category: 'Fields', keywords: %w[between transition tween mix interpolate ntop],
       doc: 'A shape part of the way from one shape to another.' do
    input :a, :field, doc: 'The shape at 0'
    input :b, :field, doc: 'The shape at 1'
    input :amount, :number, default: 0.5, min: 0, max: 1
    output :field, :field
    compute { |i| Field.morph(i[:a], i[:b], i[:amount].to_f) }
  end

  node 'field_fill', 'Fill with lattice', category: 'Fields', keywords: %w[infill gyroid lattice lightweight porous truss tpms graded skin ntop],
       doc: 'Fills a shape with a lattice, open or behind a closed skin. The walls can get thicker near something: a point, a curve or another shape.' do
    input :shape, :field
    input :kind, :text, default: 'gyroid', options: Field::LATTICES
    input :cell, :number, default: 100, min: 0.01, doc: 'Size of one repeat of the pattern'
    input :wall, :number, default: 12, min: 0.01, doc: 'Thickness of the walls or bars'
    input :skin, :number, default: 0, min: 0, doc: 'Thickness of a closed skin. 0 leaves the lattice open'
    input :near, :field, access: :list, required: false, doc: 'Where the walls get their other thickness'
    input :wall_near, :number, default: 30, min: 0.01, doc: 'Thickness there'
    input :reach, :number, default: 300, min: 0.01, doc: 'Distance over which the thickness changes'
    output :field, :field
    compute do |i|
      near = i[:near].nil? || i[:near].empty? ? nil : Field.union(i[:near], 0.0)
      Field.fill(i[:shape], i[:kind], i[:cell].to_f, i[:wall].to_f, i[:skin].to_f, near, i[:wall_near].to_f, i[:reach].to_f)
    end
  end

  node 'field_mesh', 'Field to solid', category: 'Fields', keywords: %w[mesh result output convert marching cubes remesh ntop],
       doc: 'Turns a field into a real solid. Put this at the end, before the output. Edges and corners stay crisp. A higher resolution shows finer detail.' do
    input :field, :field
    input :resolution, :int, default: 40, min: 6, max: 120, doc: 'Steps along the longest side. Twice as many is eight times the work'
    input :drop_crumbs, :bool, default: false, doc: 'Leaves out tiny loose pieces, such as the cut ends of a lattice'
    input :merge_flat, :bool, default: false, doc: 'Turns each flat side into one face instead of many small ones. Leave it off when more mesh nodes follow'
    input :edges, :number, default: 60, min: 0, max: 180, doc: 'Draws lines on edges that turn more than this many degrees. 180 draws none, good for wraps and blends'
    output :mesh, :mesh
    output :step, :number, doc: 'Size of one step in mm'
    compute do |i, ctx|
      f = i[:field]
      m, coarse, step = f.solid(i[:resolution])
      # Below this many steps a wall may get holes, and a round bar gets a few flat sides and loses thickness.
      few = f.finest < step * 1.2
      if few || (f.round && f.finest < step * 1.95)
        n = f.resolution_for(few && !f.round ? 1.5 : 3, 120)
        better = n ? "Use a resolution of #{n}, which is steps of #{((f.hi - f.lo).to_a.max / n).round(1)} mm" : 'Even the finest steps are too coarse for it: make it thicker, or make the shape in smaller pieces'
      end
      if m.faces.empty?
        raise CricketError, "Nothing is left of this shape. It may be cut away, or too thin for this resolution#{". #{better}" if better}"
      end

      m = Field.drop_crumbs(m) if i[:drop_crumbs]
      if better
        ctx.warn("The thinnest part is #{f.finest.round(1)} mm and a step is #{step.round(1)} mm, so it #{few ? 'may break up' : 'comes out angular and too thin'}. #{better}")
      elsif coarse
        ctx.warn("The resolution was lowered to keep this workable: steps of #{step.round(1)} mm")
      end
      m = MeshTools.merge_flat(m, tol: step * 0.03, angle: 1.0) if i[:merge_flat]
      { mesh: m.with(soften: i[:edges].to_f), step: step } # small roundings are only a few steps wide, so they turn sharply
    end
  end
end
