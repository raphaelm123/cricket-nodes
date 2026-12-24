# frozen_string_literal: true

require_relative '../geom/folding_patterns'
require_relative '../geom/folding_onto'
require_relative '../geom/folding_solids'

module Cricket
  # The folds of what comes in: its own, or those along the given lines.
  def self.fold_input(inputs, ctx)
    pattern, lost = Folding.read(inputs[:pattern], inputs[:mountain] || [], inputs[:valley] || [])
    ctx.warn("#{Fabrication.count(lost, 'line')} left out: on no edge between two panels") if lost.positive?
    pattern
  end

  node 'fold_pattern', 'Fold pattern', category: 'Folding',
       keywords: ['origami', 'crease pattern', 'crane', 'miura', 'miura ori', 'waterbomb', 'yoshimura', 'diamond', 'resch', 'accordion', 'pleats', 'square twist', 'tessellation', 'folded plate'],
       doc: 'A flat sheet of panels with its mountain and valley folds. Wire Pattern into Fold. The pattern remembers its folds, so the lines ' \
            'are only needed for drawing and cutting. All patterns fold without bending a panel: miura packs small and stays flat, arched miura ' \
            'and yoshimura make vaults, waterbomb a tube, resch triangles a dome that closes to a smooth skin.' do
    input :kind, :text, default: 'miura', options: Folding::Patterns::ALL
    input :columns, :int, default: 8, min: 1, max: 400, doc: 'Panels across. Triangle pairs for yoshimura, squares for waterbomb and twist, stars for resch'
    input :rows, :int, default: 8, min: 1, max: 400, doc: 'Not used for pleats'
    input :width, :number, default: 500, min: 0.1, max: 1e6, doc: 'Of one panel or square, in mm. Resch: side of the flat triangles. Square twist: side of the still squares'
    input :height, :number, default: 500, min: 0.1, max: 1e6, doc: 'Of one panel, square or row. Square twist: side of the turning squares. Not used for resch'
    input :angle, :number, default: 60, min: 10, max: 89, doc: 'Miura: the sharp corner of the panels; smaller gives deeper zigzags. Square twist: 50 to 80'
    input :bend, :number, default: 150, min: 0, max: 720, doc: 'Arched miura: degrees the arc turns in all, from about half folded on. 180 is a half circle, 360 closes a ring'
    input :plane, :plane, default: GROUND, doc: 'Its origin is the lower left corner of the sheet'
    output :pattern, :mesh
    output :mountain, :curve, access: :list, doc: 'Folds that stick up when folded'
    output :valley, :curve, access: :list
    output :border, :curve, access: :list, doc: 'Edges of the sheet'
    compute do |i|
      p = Folding::Patterns.make(i[:kind], i[:columns], i[:rows], i[:width].to_f, i[:height].to_f, i[:angle].to_f, i[:bend].to_f).transform(i[:plane].to_xform)
      m, v, _, b = Folding.lines(p)
      { pattern: p, mountain: m, valley: v, border: b }
    end
  end

  node 'fold_from_lines', 'Fold pattern from lines', category: 'Folding',
       keywords: ['origami', 'crease pattern', 'crane', 'draw folds', 'own pattern', 'mountain', 'valley', 'import crease', 'folded plate'],
       doc: 'Turns drawn lines into a pattern of panels that Fold can fold. Lines may cross, meet in the middle of another line or have ' \
            'small gaps. Without a border the outermost lines are the edge of the sheet. Check pattern tells which points cannot fold.' do
    input :mountain, :curve, access: :list, default: [], doc: 'Folds that will stick up'
    input :valley, :curve, access: :list, default: [], doc: 'Folds that will go down'
    input :border, :curve, access: :list, default: [], doc: 'Edges of the sheet, and of holes in it'
    input :other, :curve, access: :list, default: [], label: 'Other folds', doc: 'Joints between panels that may turn either way'
    input :gap, :number, default: 2, min: 0, max: 1e5, doc: 'mm. Ends closer than this are joined'
    output :pattern, :mesh
    output :mountain, :curve, access: :list, doc: 'The folds cut to length, as they lie between panels'
    output :valley, :curve, access: :list
    output :border, :curve, access: :list
    output :panels, :int, doc: 'Number of panels'
    compute do |i, ctx|
      d = Folding::Drawing.new({ mountain: i[:mountain], valley: i[:valley], border: i[:border], free: i[:other] }, i[:gap].to_f)
      p = d.pattern
      d.notes.each { |n| ctx.warn(n) }
      m, v, _, b = Folding.lines(p)
      { pattern: p, mountain: m, valley: v, border: b, panels: p.faces.size }
    end
  end

  node 'fold', 'Fold', category: 'Folding',
       keywords: ['origami', 'crane', 'rigid folding', 'fold angle', 'folding simulation', 'kinetic', 'deploy', 'collapse', 'unfold', 'miura', 'folded plate'],
       doc: 'Folds a pattern by an amount from 0 (flat) to 100 % (every fold closed). The panels stay stiff and flat, so it can be built from ' \
            'boards. Wire a slider into Amount to see it move. Give a list of amounts for several stages. When the folds of a pattern do not ' \
            'work together it stops where it gets stuck and says so.' do
    input :pattern, :mesh, doc: 'From Fold pattern, Fold pattern from lines or Fold onto surface. Another flat mesh needs Mountain and Valley'
    input :amount, :number, default: 50, min: 0, max: 100, doc: 'Percent. How far the folds close, on average'
    input :mountain, :curve, access: :list, default: [], doc: 'Only for a plain mesh, or to replace the folds of the pattern'
    input :valley, :curve, access: :list, default: []
    input :turn_over, :bool, default: false, doc: 'Swaps mountain and valley folds, so an arch becomes a bowl'
    input :fixed, :int, default: -1, min: -1, label: 'Fixed panel', doc: 'Number of a panel that stays where it is; 0 is the first. -1 stands the shape level on the plane of the pattern'
    output :mesh, :mesh, doc: 'The folded sheet'
    output :mountain, :curve, access: :list, doc: 'The folds where they are now'
    output :valley, :curve, access: :list
    output :folds, :curve, access: :list, doc: 'All folds, in the order of Angles'
    output :angles, :number, access: :list, doc: 'Degrees each fold is turned from flat. Valley is above 0, mountain below'
    output :reached, :number, doc: 'Percent. Lower than Amount when the pattern got stuck'
    output :stretch, :number, doc: 'Largest change of any length in a panel, in percent. 0 = the panels kept their shape'
    output :warp, :number, doc: 'How far any panel is from flat, in mm'
    output :collisions, :int, doc: 'Pairs of panels that pass through each other'
    compute do |i, ctx|
      p = Cricket.fold_input(i, ctx)
      raise CricketError, "There is no panel #{i[:fixed]}. The last one is #{p.faces.size - 1}" if i[:fixed] >= p.faces.size

      s = Folding.fold(p, i[:amount] / 100.0, keep: i[:fixed].negative? ? nil : i[:fixed], turn_over: i[:turn_over])
      if s.stuck && i[:amount].positive?
        ctx.warn("Got stuck at #{(s.reached * 100).round} %: with stiff panels these folds cannot go to #{i[:amount].round(1)} %. Check pattern can say where the trouble is")
      end
      ctx.warn("#{Fabrication.count(s.wrong.size, 'fold')} turn the other way than marked. Other marks may suit this pattern better") if s.wrong.any?
      hits = Folding.collisions(s.mesh).size
      ctx.warn("#{Fabrication.count(hits, 'pair')} of panels pass through each other. Fold less, or use fewer panels") if hits.positive?
      m, v, = Folding.lines(s.mesh)
      line = ->(c) { Curve.new([s.mesh.verts[c.a], s.mesh.verts[c.b]]) }
      raise CricketError, 'The folded shape could not be worked out' unless s.mesh.verts.all?(&:finite?)

      { mesh: s.mesh, mountain: m, valley: v, folds: s.sheet.creases.map(&line), angles: s.angles, reached: s.reached * 100, stretch: s.stretch * 100, warp: s.warp, collisions: hits }
    end
  end

  node 'fold_onto', 'Fold onto surface', category: 'Folding',
       keywords: ['origami', 'crane', 'form finding', 'freeform', 'fit', 'tessellation', 'miura', 'waterbomb', 'developable', 'unfoldable', 'panelling', 'cladding', 'facade'],
       doc: 'Covers a surface, also one that curves both ways, with a folded sheet that can be made from one flat piece. The panels are shaped until ' \
            'the sheet unfolds without gaps; how far that moves it from the surface is given in Distance. Gives the folded shape and the flat pattern.' do
    input :surface, :surface
    input :kind, :text, default: 'miura', options: %w[miura waterbomb], doc: 'miura: four-cornered panels. waterbomb: triangles, follows strong curves better'
    input :columns, :int, default: 8, min: 2, max: 60, doc: 'More columns follow a strong curve better'
    input :rows, :int, default: 6, min: 2, max: 60
    input :depth, :number, default: 50, min: 5, max: 120, doc: 'Height of the folds, in percent of a panel'
    input :zigzag, :number, default: 60, min: 10, max: 120, doc: 'How far the folds swing to and fro, in percent of a panel. More helps on strong curves'
    input :folds_flat, :bool, default: true, doc: 'On: a miura can be folded up from flat with stiff panels, and packed. Off: closer to the surface and faster, but the panels have to bend on the way there'
    input :direction, :text, default: 'auto', options: %w[auto u v], doc: 'Which way the zigzag lines run. They like the direction that curves least'
    input :plane, :plane, default: GROUND, doc: 'Where the flat pattern lies'
    output :mesh, :mesh, doc: 'The folded sheet on the surface'
    output :pattern, :mesh, doc: 'The same sheet, flat. Wire it into Fold or Fold lines'
    output :mountain, :curve, access: :list, doc: 'Folds on the surface'
    output :valley, :curve, access: :list
    output :amount, :number, doc: 'Percent this sheet is folded. For a miura with Folds flat on, Fold with Pattern and this amount gives the shape back'
    output :distance, :number, doc: 'Largest distance of a corner from where it was wanted, in mm'
    output :average, :number, label: 'Average distance'
    output :open, :number, label: 'Gaps when flat', doc: 'mm. 0 = it unfolds exactly'
    output :report, :text
    compute do |i, ctx|
      n = Folding.faces_of(i[:kind], i[:columns], i[:rows])
      raise CricketError, "This makes #{n} panels. Use at most 400" if n > 400

      f = Folding.fit(i[:surface], i[:kind], i[:columns], i[:rows], depth: i[:depth] / 100.0, lean: i[:zigzag] / 100.0, flat_folding: i[:folds_flat], direction: i[:direction])
      raise CricketError, 'The surface has no usable shape here' unless f.mesh.verts.all?(&:finite?)

      size = f.mesh.then { |m| a, b = m.bounds; a.distance(b) }
      gap = f.open * size
      if f.good?
        hits = Folding.collisions(f.mesh).size
        ctx.warn("#{Fabrication.count(hits, 'pair')} of panels pass through each other. Use less Depth or more columns") if hits.positive?
        side = f.mesh.creases.keys.sum { |k| f.mesh.verts.values_at(*k.divmod(f.mesh.verts.size)).then { |a, b| a.distance(b) } } / [f.mesh.creases.size, 1].max
        if f.distance > side / 2
          ctx.warn("It unfolds, but lies up to #{f.distance.round} mm from the surface. #{i[:folds_flat] ? 'Turn Folds flat off, or use' : 'Use'} more columns and rows#{', waterbomb' if i[:kind] == 'miura'} or a flatter surface")
        end
        ctx.warn('The flat pattern runs over itself. Use a smaller part of the surface') if Folding.laps?(Folding::Sheet.new(f.flat))
      else
        ctx.warn("This sheet cannot be made from one flat piece: gaps up to #{gap.round(1)} mm stay open and angles are off by up to #{f.angle_error.round(2)} degrees. " \
                 "Use more columns, more Zigzag#{', turn Folds flat off' if i[:folds_flat]}#{', waterbomb' if i[:kind] == 'miura'} or a flatter surface")
      end
      move = i[:plane].to_xform
      flat = f.flat.transform(move)
      m, v, = Folding.lines(f.mesh)
      text = "#{n} panels, #{f.good? ? 'unfolds flat' : 'does NOT unfold flat'}. Corners are #{f.mean.round(1)} mm from the wanted shape on average, #{f.distance.round(1)} at most. " \
             "Panels are flat within #{f.warp.round(3)} mm. Folded #{(f.amount * 100).round} %"
      { mesh: f.mesh, pattern: flat, mountain: m, valley: v, amount: f.amount * 100, distance: f.distance, average: f.mean, open: gap, report: text }
    end
  end

  node 'fold_check', 'Check pattern', category: 'Folding',
       keywords: ['origami', 'crane', 'kawasaki', 'maekawa', 'flat foldable', 'developable', 'validate', 'angle sum', 'test'],
       doc: 'Looks at every inner point of a pattern or folded mesh. It unfolds flat when the angles around the point add up to 360 degrees. ' \
            'It can be pressed flat when every second angle adds up to 180 and there are two more folds of one kind than of the other. ' \
            'Each point is judged by itself: whether the layers of the whole sheet get in each other\'s way is not checked.' do
    input :pattern, :mesh
    input :mountain, :curve, access: :list, default: [], doc: 'Only for a plain mesh, or to replace the folds of the pattern'
    input :valley, :curve, access: :list, default: []
    input :tolerance, :number, default: 0.1, min: 0.0001, max: 30, doc: 'Degrees'
    output :unfolds, :bool, doc: 'On when every point can be laid flat'
    output :folds_flat, :bool, doc: 'On when every point can also be pressed flat'
    output :problems, :point, access: :list, doc: 'Points where one of the two fails'
    output :notes, :text, access: :list, doc: 'What is wrong, for each of the Problems'
    output :worst, :number, doc: 'Largest angle missing or left over at a point, in degrees'
    output :report, :text
    compute do |i, ctx|
      p = Cricket.fold_input(i, ctx)
      pts = Folding.check(p, i[:tolerance].to_f)
      bad = pts.reject(&:flat)
      open = pts.reject(&:unfolds)
      text = if pts.empty? then 'No inner points, so nothing stands in the way'
             else
               "#{Fabrication.count(pts.size, 'inner point')}. " +
                 (open.empty? ? 'All can be unfolded flat. ' : "#{open.size} cannot be unfolded flat. ") +
                 (bad.empty? ? 'All can be pressed flat' : "#{bad.size} cannot be pressed flat")
             end
      { unfolds: open.empty?, folds_flat: bad.empty?, problems: bad.map(&:at), notes: bad.map { |b| b.notes.join('; ') },
        worst: pts.map { |x| (x.sum - 360).abs }.max || 0.0, report: text }
    end
  end

  node 'fold_thick', 'Thick panels', category: 'Folding',
       keywords: ['origami', 'crane', 'thickness', 'hinge', 'bevel', 'rigid panels', 'plywood', 'folded plate', 'rivet', 'panelise', 'boards'],
       doc: 'Makes every panel of a folded or flat sheet a solid board. The folds stay as hinge lines and the boards are cut back beside them: ' \
            'on top at valley folds, underneath at mountain folds, so that they have room to turn from flat up to the angle they have now. ' \
            'Holes for rivets, straps or tape can be drilled along the folds.' do
    input :pattern, :mesh, doc: 'The Mesh of Fold or Fold onto surface, a pattern, or any mesh with flat panels'
    input :thickness, :number, default: 18, min: 0.01, max: 1e5
    input :position, :text, default: 'middle', options: %w[middle above below], doc: 'Where the board lies: middle puts the hinge lines in the middle of the boards'
    input :gap, :number, default: 2, min: 0, max: 1e5, doc: 'Space left between two boards at the hinge line'
    input :edges, :text, default: 'bevel', options: %w[bevel square], doc: 'bevel: sloping edges that touch when folded. square: straight edges, cut back further, for a saw or laser that cuts upright'
    input :up_to, :number, default: 0, min: 0, max: 150, label: 'Room up to', doc: 'Degrees every fold must be able to close. 0 = as far as it is folded now, or 90 for a flat pattern'
    input :holes, :number, default: 0, min: 0, max: 1e4, label: 'Hole diameter', doc: '0 = no holes'
    input :spacing, :number, default: 250, min: 1, max: 1e6, doc: 'About one hole for this length of fold'
    input :edge, :number, default: 25, min: 0, max: 1e5, label: 'Hole to edge', doc: 'From the edge of the board to the middle of the hole'
    output :panels, :mesh, access: :list, doc: 'One solid for each panel, in the order of the pattern'
    output :hinges, :curve, access: :list, doc: 'Hinge lines, for example for Pipe'
    output :hole_points, :point, access: :list, doc: 'Middle of every hole, on the level of the folds'
    output :clashes, :int, doc: 'Pairs of boards that push into each other as they stand. Boards with a corner that points inwards are not checked'
    compute do |i, ctx|
      p, = Folding.read(i[:pattern])
      now = Folding.angles(p)
      flat = now.each_value.all? { |v| v.abs < 0.01 }
      least = i[:up_to].zero? && flat ? 90.0 : i[:up_to].to_f
      marked = p.creases.each_value.any? { |v| !v.zero? }
      room = now.to_h do |k, v|
        way = v.abs > 0.01 ? v : p.creases[k].to_f
        [k, way.zero? ? 0.0 : (way <=> 0) * [v.abs, least].max]
      end
      ctx.warn('The pattern lies flat, so the folds get room for 90 degrees. Set Room up to for more or less') if flat && marked && i[:up_to].zero?
      t = i[:thickness].to_f
      low, high = { 'middle' => [-t / 2, t / 2], 'above' => [0.0, t], 'below' => [-t, 0.0] }[i[:position]]
      drill = i[:holes].positive? ? { diameter: i[:holes].to_f, spacing: i[:spacing].to_f, edge: i[:edge].to_f } : nil
      raise CricketError, "Holes every #{i[:spacing]} mm are too many. Use a wider Spacing" if drill && Folding.lines(p).first(3).flatten.sum(&:length) / i[:spacing] > 5000

      work = Folding::Thick.new(p, low: low, high: high, gap: i[:gap].to_f, room: room, square: i[:edges] == 'square').run(drill)
      ctx.warn("#{Fabrication.count(work.steep, 'fold')} close further than #{Folding::Thick::STEEP.round} degrees, where no board can follow. They get room for #{Folding::Thick::STEEP.round}") if work.steep.positive?
      ctx.warn("#{Fabrication.count(work.skipped, 'hole')} left out: no room on the panel") if work.skipped.positive?
      hits = Folding.clashes(work.solids, [t * 0.02, 0.05].max).size
      ctx.warn("#{Fabrication.count(hits, 'pair')} of boards push into each other. Use thinner boards, a wider gap or square edges, or fold less") if hits.positive?
      { panels: work.solids, hinges: Folding.lines(p).first(3).flatten, hole_points: work.centres, clashes: hits }
    end
  end

  node 'fold_lines', 'Fold lines for cutting', category: 'Folding',
       keywords: ['origami', 'crane', 'crease pattern', 'perforation', 'perforate', 'dashed', 'score', 'laser', 'cut', 'plotter', 'fabrication', 'template'],
       doc: 'The flat outline of a pattern with its mountain and valley lines, ready to cut from one sheet. Folds that run on in a line are joined. ' \
            'With a Dash they become rows of short cuts. In Cutting file wire Outline and Point holes into Cut, and the folds into Holes to cut them or ' \
            'into Engrave to score them. Lay out on sheets takes the folds under Lines.' do
    input :pattern, :mesh, doc: 'A pattern, or a folded sheet: that is unfolded first'
    input :mountain, :curve, access: :list, default: [], doc: 'Only for a plain mesh, or to replace the folds of the pattern'
    input :valley, :curve, access: :list, default: []
    input :dash, :number, default: 0, min: 0, max: 1e5, doc: 'Length of the cuts in mm. 0 = one line'
    input :gap, :number, default: 5, min: 0.01, max: 1e5, doc: 'Length left uncut between them'
    input :relief, :number, default: 0, min: 0, max: 1e5, label: 'Holes at points', doc: 'Diameter of a hole where folds meet, so that the sheet does not tear. 0 = none'
    output :outline, :curve, doc: 'Edge of the flat sheet'
    output :holes, :curve, access: :list, doc: 'Holes in the sheet'
    output :mountain, :curve, access: :list
    output :valley, :curve, access: :list
    output :point_holes, :curve, access: :list
    compute do |i, ctx|
      p = Folding.flatten(Cricket.fold_input(i, ctx))
      sheet = Folding::Sheet.new(p)
      ctx.warn('The flat pattern runs over itself, so it cannot be cut from one sheet') if Folding.laps?(sheet)
      rings = sheet.rings.map { |r| Curve.new(Poly.clean_2d(r.map { |v| sheet.at[v] }, 1e-6).map { |x, y| sheet.frame.point(x, y) }, closed: true) }
      cut = lambda do |list|
        runs = Folding.runs(p, list.map(&:first))
        next runs.map { |a, b| Curve.new([a, b]) } if i[:dash].zero?

        many = runs.sum { |a, b| a.distance(b) } / (i[:dash] + i[:gap])
        raise CricketError, "This makes #{many.round} dashes. Use longer ones" if many > 100_000

        runs.flat_map { |a, b| Folding.dashes(a, b, i[:dash].to_f, i[:gap].to_f) }
      end
      m, v = p.creases.reject { |_, a| a.zero? }.partition { |_, a| a.negative? }
      spots = i[:relief].positive? ? sheet.corner_points : []
      { outline: rings[0], holes: rings.drop(1), mountain: cut.(m), valley: cut.(v),
        point_holes: spots.map { |k| Curve.circle(sheet.frame.at(p.verts[k]), i[:relief] / 2.0, 24) } }
    end
  end
end
