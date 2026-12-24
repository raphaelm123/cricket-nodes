# frozen_string_literal: true

require_relative '../geom/two_rails'
require_relative '../geom/curve_network'
require_relative '../geom/voronoi3'

module Cricket
  node 'sweep_two', 'Sweep along two rails', category: 'Solids',
       keywords: ['sweep2', 'sweep 2 rails', 'two rail sweep', 'birail', 'rail', 'profile', 'hull', 'chair', 'blade', 'canopy', 'ramp'],
       doc: 'Carries a profile along two rails and stretches it to reach from one to the other. The left end of the profile follows rail A, ' \
            'the right end rail B, and y stands up from the rails. A closed profile gives a solid, an open one a sheet. ' \
            'Several profiles blend into each other. The rails may differ in length; one that runs the other way is turned round.' do
    input :profiles, :curve, access: :list, doc: 'One or more, all open or all closed'
    input :rail_a, :curve, label: 'Rail A'
    input :rail_b, :curve, label: 'Rail B', doc: 'Open like rail A, or closed like it'
    input :position, :text, default: 'flat', options: ['flat', 'in place'],
                            doc: 'flat: drawn on the XY plane, spread evenly from start to end. in place: standing between the rails already, each where it belongs'
    input :height, :text, default: 'keep', options: %w[keep scale], doc: 'keep: the same height all along. scale: the height grows and shrinks with the width'
    input :caps, :bool, default: true, doc: 'Close the two ends of a solid'
    output :mesh, :mesh
    output :surface, :surface, doc: 'The same without caps, for Panels, Thicken or Points on a surface. u runs across, v along the rails'
    compute do |i, ctx|
      skin = TwoRails.run(i[:profiles], i[:rail_a], i[:rail_b], drawn: i[:position] == 'flat', scale: i[:height] == 'scale')
      skin.notes.each { |n| ctx.warn(n) }
      soften = skin.smooth || [*i[:profiles], i[:rail_a], i[:rail_b]].any?(&:smooth) || i[:profiles].size > 1 ? 30 : 0
      rows = skin.rows
      rows = rows.map { |r| [r[0], *r.drop(1).reverse] } if skin.flip && skin.closed_u
      rows = rows.map(&:reverse) if skin.flip && !skin.closed_u
      surface = Surface.from_rows(rows, closed_u: skin.closed_u, closed_v: skin.closed_v, smooth: skin.smooth)
      next { mesh: surface.to_mesh.with(soften: soften), surface: surface } unless skin.closed_u

      rings = rows.map { |r| r.all? { |p| p.near?(r[0], 1e-6) } ? [r[0]] : r }
      { mesh: Solids.skin(rings, closed: skin.closed_v, caps: i[:caps], soften: soften), surface: surface }
    end
  end

  node 'network_surface', 'Surface from a curve network', category: 'Surfaces',
       keywords: ['gordon', 'network', 'curve net', 'nurbs', 'patch', 'skin', 'interpolate', 'hull', 'shell', 'freeform'],
       doc: 'A smooth surface that passes through two sets of crossing curves, like cloth over a wire frame. Every curve of one set must cross every ' \
            'curve of the other. Order and direction do not matter. Closed curves in one set give a tube. Ends that stick out are left off.' do
    input :along, :curve, access: :list, doc: 'At least 2 curves. u runs along them'
    input :across, :curve, access: :list, doc: 'At least 2 curves that cross the others. v runs along them'
    input :u, :int, default: 0, min: 0, max: 1000, doc: 'Gaps along u. 0 = enough to look smooth'
    input :v, :int, default: 0, min: 0, max: 1000, doc: 'Gaps along v. 0 = enough to look smooth'
    output :surface, :surface
    output :points, :point, access: :grid, doc: 'Where the curves cross: one row for each curve along'
    output :gap, :number, doc: 'The largest distance between two curves where they should cross. Best is 0'
    compute do |i, ctx|
      Cricket.check_grid(i[:v], i[:u])
      r = CurveNetwork.run(i[:along], i[:across], i[:u], i[:v])
      if r.gap > [r.size * 1e-3, 0.1].max
        ctx.warn("Some curves miss each other, by #{r.gap.round(1)} mm at most. There the surface runs halfway between them")
      end
      ctx.warn("Curves stick out past the last crossing, by #{r.left.round(1)} mm at most. Those ends are left off") if r.left > [r.size * 5e-3, 0.1].max
      { surface: r.surface, points: r.crossings, gap: r.gap }
    end
  end

  node 'voronoi_3d', 'Voronoi in space', category: 'Patterns',
       keywords: ['voronoi', 'voronoi 3d', 'cells', 'foam', 'bubbles', 'crystal', 'shatter', 'fracture', 'stones', 'bone', 'nearest'],
       doc: 'Divides a solid into one cell per point: the space closer to that point than to any other. Cells come out as closed solids, in the same ' \
            'order as the points. The solid may be hollow or curved. Wire Edges into Struts for an open foam.' do
    input :points, :point, access: :list
    input :solid, :mesh, required: false, doc: 'One closed solid that does not cross itself. Leave out for a box round the points'
    input :gap, :number, default: 0, min: 0, doc: 'Room between neighbouring cells. The outside stays where it is'
    output :cells, :mesh, access: :list, doc: 'One solid per point. Nothing for a repeated point, one too far outside, or a cell the gap swallows'
    output :extras, :mesh, access: :list, doc: 'Pieces that a hollow solid cuts off from their point'
    output :edges, :curve, access: :list, doc: 'The lines where walls meet each other or the outside, and the sharp edges of the solid. Each once, without the gap'
    output :walls, :curve, access: :list, doc: 'Outline of each wall between two cells, once, without the gap'
    compute do |i, ctx|
      next { cells: [], extras: [], edges: [], walls: [] } if i[:points].empty?

      r = Voronoi3.run(i[:points], i[:solid], i[:gap].to_f)
      raise CricketError, 'Nothing is left of the cells. Use a smaller gap' if r.cells.none? && i[:gap].positive?

      none = r.cells.count(nil)
      ctx.warn("#{none} point#{'s' if none > 1} got no cell (repeated, outside the solid, or smaller than the gap)") if none.positive?
      ctx.warn('Some pieces were lost while cutting this solid. Make it one clean solid, or move the points a little') unless r.complete
      { cells: r.cells, extras: r.extras, edges: r.edges, walls: r.walls }
    end
  end
end
