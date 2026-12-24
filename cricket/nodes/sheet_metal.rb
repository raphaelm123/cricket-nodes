# frozen_string_literal: true

require_relative '../geom/sheet_metal'

module Cricket
  node 'sheet_metal', 'Sheet metal', category: 'Making',
       keywords: ['bend', 'fold', 'press brake', 'flat pattern', 'unfold', 'k-factor', 'bend allowance', 'steel', 'aluminium', 'bracket', 'tray', 'box', 'cassette', 'panel', 'flange', 'fabrication'],
       doc: 'Makes a bent metal part from flat faces that meet at edges: draw one side of the sheet as a thin surface, such as an open box. Gives the part with real bends, and the flat sheet it is ' \
            "cut from, with the stretch of the bends worked out. Wire Flat sheet into How it's made and on to Export: the cutting file then has the bend lines on their own layers, with a table for the press brake." do
    input :faces, :mesh, access: :list, doc: 'Flat faces, connected at their edges, with holes if you like. The metal goes to the back of the drawn side'
    input :thickness, :number, default: 2, min: 0.1, max: 30, doc: 'mm'
    input :radius, :number, default: 2, min: 0, max: 500, label: 'Inside radius', doc: 'Of the bends, in mm. Often about the thickness'
    input :k, :number, default: 0.44, min: 0.2, max: 0.6, step: 0.01, label: 'K-factor', doc: 'How deep in the sheet the layer lies that does not stretch. Ask the workshop: 0.33 to 0.5 for steel and aluminium'
    input :gap, :number, default: 0.5, min: 0, max: 100, label: 'Open corners', doc: 'mm between two sides that meet but are not bent from each other'
    input :flip, :bool, default: false, label: 'Other side', doc: 'Puts the thickness on the other side of the faces'
    output :part, :mesh, doc: 'The bent part'
    output :flat, :mesh, label: 'Flat sheet', doc: "For How it's made, or Lay out on sheets"
    output :lines, :curve, access: :list, label: 'Bend lines', doc: 'On the flat sheet'
    output :table, :text, access: :list, doc: 'The bends in the order to make them, with angle, direction and place'
    output :size, :vector, doc: 'Of the flat sheet'
    compute do |i, ctx|
      raise CricketError, 'There are no faces' if i[:faces].empty?

      faces = Mesh.join(i[:faces])
      s = SheetMetal.new(i[:flip] ? faces.flip : faces, thickness: i[:thickness], radius: i[:radius], k: i[:k], gap: i[:gap])
      s.notes.each { |n| ctx.warn(n) }
      ctx.warn('There is nothing to bend: all faces lie in one plane') if s.bends.empty?
      ctx.warn('The flat sheet overlaps itself, so it cannot be cut in one piece. Split the part in two') if s.overlaps?
      sharp = s.bends.map(&:length).min
      ctx.warn("The radius is less than half the thickness. Many metals crack there") if s.bends.any? && i[:radius] < i[:thickness] * 0.5
      ctx.warn("A bend of #{Drawings.number(sharp)} mm is shorter than the metal is thick") if sharp && sharp < i[:thickness]
      { part: s.solid.outward, flat: s.plate, lines: s.lines, table: s.table.map { |r| r.join('; ') }, size: V3.new(*s.size, i[:thickness]) }
    end
  end
end
