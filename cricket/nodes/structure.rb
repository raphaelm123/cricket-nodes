# frozen_string_literal: true

require_relative '../geom/structure'

# Beta: a first idea of how a frame moves and how hard its bars work. Never for safety decisions.
module Cricket
  module StructureNodes
    CHOICES = ['as given', 'one for all', 'one per line'].freeze
    HOLDS = %w[pinned fixed sliding].freeze

    module_function

    def one_per(list, n, label, what)
      return list if list.size == n
      return Array.new(n, list.first) if list.size == 1

      raise CricketError, "#{label} has #{list.size} values for #{Structure.count(n, what)}. Give one value, or one for each #{what}"
    end

    def usual = @usual ||= Structure::Section.new('round tube', 100, 100, 5, 5, Structure::MATERIALS['steel S235'])

    def sections(list)
      list.each do |s|
        next if s.is_a?(Structure::Section)

        raise CricketError, "Sections must come from the Cross section node, but got #{Coerce.describe(s)}"
      end
    end

    # Rows of points along the bars, moved by these movements times the scale.
    def shifted(model, moves, scale)
      model.bars.zip(moves).map { |b, m| m.each_with_index.map { |v, k| model.points[b.a].lerp(model.points[b.b], k / (m.size - 1.0)) + (v * scale) } }
    end

    # A round number, so that the largest movement shows as about a twelfth of the frame.
    def scale(size, most)
      return 1.0 if most < size * 1e-9

      want = size / 12.0 / most
      ten = 10.0**Math.log10(want).floor
      [([5, 2, 1].find { |k| k * ten <= want } || 1) * ten, 1.0].max
    end

    # Largest movement, looked at closely in the bar where it happens.
    def farthest(model, moves, u)
      at = moves.each_index.max_by { |i| moves[i].map(&:length).max }
      bar = model.bars[at]
      n = moves[at].size - 1
      k = moves[at].each_index.max_by { |i| moves[at][i].length }
      lo = [(k - 1) / n.to_f, 0.0].max
      hi = [(k + 1) / n.to_f, 1.0].min
      best = (0..64).map { |i| lo + ((hi - lo) * i / 64) }.push(k / n.to_f).max_by { |t| Structure.moved(bar, u, t, model.hinged).length }
      [Structure.moved(bar, u, best, model.hinged).length, model.points[bar.a].lerp(model.points[bar.b], best)]
    end

    def summary(model, i, r)
      n = Structure.method(:num)
      over = r[:checks].count { |c| c.use > 100.0001 }
      worst = r[:checks].each_index.max_by { |k| r[:checks][k].use }
      c = r[:checks][worst]
      up = r[:reactions].count { |v| v.z < -[r[:total] * 1e-6, 1e-9].max }
      kinds = i[:support_type].uniq.join(' and ')
      out = ["#{Structure::NOTE}."]
      out << "#{Structure.count(model.bars.size, 'bar')}, #{Structure.count(model.points.size, 'joint')} (#{i[:joints]}), #{Structure.count(model.held.size, 'support')} (#{kinds})."
      out << "Weight #{n.(r[:weight])} kg#{' (not counted as a load)' unless i[:own_weight]}. All loads together #{n.(r[:total])} kN; the supports carry the same."
      out << "Largest movement #{n.(r[:most])} mm at #{model.where(r[:spot])}."
      out << "Hardest working: bar #{worst} (counted from 0) at #{model.where(model.points[model.bars[worst].a].lerp(model.points[model.bars[worst].b], 0.5))}, " \
             "#{Structure.percent(c.use)} of its strength, by #{c.why}: #{"#{c.axial.negative? ? 'push' : 'pull'} #{n.(c.axial.abs / 1000)} kN, " if c.axial.abs >= 1}" \
             "bending #{n.(c.moment / 1e6)} kNm, stress #{n.(c.stress)} MPa."
      out << "That bar: #{Structure.percent(c.strength)} by stress alone, #{Structure.percent(c.buckling)} by buckling alone." if c.why != 'stress'
      out << "What decides: #{r[:checks].map(&:why).tally.sort_by { |_, k| -k }.map { |why, k| "#{why} in #{Structure.count(k, 'bar')}" }.join(', ')}."
      out << "#{Structure.count(over, 'bar')} over 100%." if over.positive?
      out.concat(buckling(model, r[:wave])) if r[:wave]
      out << "Chosen: #{r[:chosen]}." if r[:chosen]
      out << 'The heaviest section is still not enough to stay below the target.' if r[:short]
      out << "#{Structure.count(up, 'support')} must hold the frame down." if up.positive?
      out << 'The frame moves so far that these numbers no longer count: they are for small movements.' if r[:most] > model.size / 20
      out << "Bent shape drawn #{n.(r[:scale])} times larger." if r[:scale] != 1
      out << 'The bars are drawn in the buckled shape, whose size means nothing.' if i[:draw_buckled] && r[:wave]&.factor
      out.concat(model.notes.map { |t| "#{t}." })
      out << 'Loads count as given, without safety factors: stay well below 100%, about 65%.'
      out << "Not checked: #{'buckling of the frame as a whole (switched off), ' unless r[:wave]}sideways buckling of beams, joints, shear and twist, vibration, any building code."
      out.join("\n")
    end

    # Buckling of the frame as a whole, in words.
    def buckling(model, w)
      return ['Nothing in this frame is pushed, so the frame as a whole cannot buckle.'] unless w.factor

      f = w.factor
      bar = model.bars[w.at]
      k = w.moves[w.at].each_index.max_by { |i| w.moves[w.at][i].length }
      v = w.moves[w.at][k]
      spot = model.where(model.points[bar.a].lerp(model.points[bar.b], k / (w.moves[w.at].size - 1.0)))
      way = v.z.abs > 0.8 ? 'up and down' : v.z.abs < 0.3 ? 'sideways' : 'sideways and up and down'
      how = w.alone? ? "bar #{w.at} bends out between its joints, most at #{spot}" : "the frame gives way #{way}, most at #{spot}"
      times = "#{'about ' unless w.sure || f > 1000}#{f > 1000 ? 'more than 1000' : Structure.num(f)} times this load"
      out = [f < 1 ? "TOO WEAK: at #{times}, before it carries all of it, #{how}." : "Buckling: at #{times} #{how}."]
      out << "Below about 10 times, swaying makes movements and bending worse than shown here, by up to about #{Structure.percent(100 / (f - 1))}." if f > 1.0001 && f < 10
      out << 'A flat part is held sideways by something not drawn, so sideways its joints were not allowed to buckle.' if w.flat
      out
    end

    # Movement that shows the buckled shape well: a real size does not exist.
    def bulge(model, wave) = [model.size / 12, *(model.bars[wave.at].length / 5 if wave.alone?)].min
  end

  node 'section', 'Beta: Cross section', category: 'Structure',
       keywords: %w[karamba profile cross-section crosec material steel timber wood glulam aluminium tube pipe chs shs rhs ipe hea heb i-beam girder
                    inertia moment modulus beta structural],
       doc: 'Beta. The shape and material of a bar, for Analyse frame. For comparing ideas only, not for structural design. Sizes in mm. ' \
            'Material values are typical textbook design strengths: S235 235 MPa, S355 355, C24 14.8 in bending, GL24h 15.4, aluminium 227.' do
    input :shape, :text, default: 'round tube', options: Structure::Section::KINDS
    input :width, :number, default: 100, doc: 'mm. For round shapes the diameter'
    input :height, :number, required: false, doc: 'mm, upwards. Left out: the same as the width'
    input :thickness, :number, default: 5, doc: 'mm. Wall of a tube, or web of an I-beam'
    input :flange, :number, required: false, doc: 'mm. Thickness of the flanges of an I-beam. Left out: 1.5 times the web'
    input :material, :text, default: 'steel S235', options: [*Structure::MATERIALS.keys, 'custom']
    input :stiffness, :number, required: false, label: 'Stiffness (E)', doc: 'MPa. For custom, or to replace the value of the material. Steel 210000, timber 11000'
    input :strength, :number, required: false, doc: 'MPa, design value. For custom, or to replace the value of the material'
    input :density, :number, required: false, doc: 'kg per cubic metre. For custom, or to replace the value of the material. Steel 7850, timber 420'
    output :section, :any, doc: 'For the Sections input of Analyse frame'
    output :area, :number, doc: 'mm2'
    output :inertia, :number, doc: 'Second moment of area for bending up and down, mm4'
    output :inertia_sideways, :number, doc: 'Second moment of area for bending sideways, mm4'
    output :weight, :number, doc: 'kg per metre'
    output :outline, :curve, doc: 'The outside of the shape, on the ground plane, for Extrude or Sweep. Height runs along y'
    compute do |i|
      given = { stiffness: 'Stiffness', strength: 'Strength', density: 'Density' }.to_h { |k, label| [k, [i[k], label]] }
      given.each_value { |v, label| raise CricketError, "#{label} must be more than 0" if v && v <= 0 }
      base = Structure::MATERIALS[i[:material]]
      if base.nil?
        missing = given.each_value.select { |v, _| v.nil? }.map(&:last)
        raise CricketError, "A custom material needs its #{missing.join(', ').downcase}" if missing.any?
      end
      e = (i[:stiffness] || base.e).to_f
      s = i[:strength]&.to_f
      raise CricketError, 'The material values are too large. Give MPa and kg per cubic metre' if [e, s || 0, i[:density] || 0].max > 1e9

      m = Structure::Material.new(i[:material], e, i[:stiffness] || base.nil? ? e / 2.6 : base.g, (i[:density] || base.density).to_f, s || base.bend, s || base.pull, s || base.push,
                                  base&.bow || (0.49 unless base), base ? base.stocky : 0.2, base ? base.soft : 1.0)
      width = i[:width]
      sec = Structure::Section.new(i[:shape], width, i[:height] || width, i[:thickness], i[:flange] || (i[:thickness] * 1.5), m)
      { section: sec, area: sec.area, inertia: sec.iy, inertia_sideways: sec.iz, weight: sec.weight,
        outline: Curve.new(sec.outline.map { |y, z| V3.new(-y, z) }.reverse, closed: true, smooth: sec.round?) }
    end
  end

  node 'area_load', 'Beta: Load on area', category: 'Structure',
       keywords: %w[karamba load snow wind floor live surface pressure kn/m2 glass cladding roof beta structural],
       doc: 'Beta. Spreads a load per square metre over the corners of a mesh, for the Load points and Forces of Analyse frame. For comparing ideas only, not for ' \
            'structural design. The corners must lie on the lines of the frame, for example the panels between them.' do
    input :meshes, :mesh, access: :list, doc: 'Meshes or surfaces, such as the panes of a roof'
    input :load, :number, default: 1, min: -1e6, max: 1e6, doc: 'kN per square metre. Snow is about 1, a floor with people 2 to 5, glass 0.5'
    input :kind, :text, default: 'weight', options: %w[weight snow wind],
                        doc: 'weight: down, per square metre of the surface itself. snow: down, per square metre seen from above. wind: square to the faces, against their outside'
    output :points, :point, access: :list
    output :forces, :vector, access: :list, doc: 'kN at each point'
    output :total, :number, doc: 'All forces together, kN'
    output :area, :number, doc: 'Square metres'
    compute do |i|
      raise CricketError, 'There are no meshes to load' if i[:meshes].empty?

      points, forces, area = Structure.spread(i[:meshes], i[:load].to_f, i[:kind])
      { points: points, forces: forces, total: forces.sum(V3::O).length, area: area }
    end
  end

  node 'analyse_frame', 'Beta: Analyse frame', category: 'Structure',
       keywords: %w[karamba structural analysis fem fea finite element stress strain deflection deformation bending buckling euler utilisation utilization
                    truss frame statics beam column load reaction optimise size engineering beta structure analyze],
       doc: 'BETA: FOR COMPARING IDEAS ONLY, NOT FOR STRUCTURAL DESIGN. How far a frame of straight bars moves under its loads, and how hard each bar works. ' \
            'Lines join where an end or corner of one lies on another; pieces without a support are refused. ' \
            'It assumes small movements and elastic material. Use is stress from push, pull and bending against the strength of the material; for a pushed bar it also ' \
            'counts buckling together with bending: N / Nb + M / (Mel (1 - N / Ncr)). At 100% this sum is 1, and the use grows evenly with the load. ' \
            'Nb is what a slightly crooked bar carries, by the curves of EN 1993-1-1 (0.34 for steel tubes, 0.49 for other steel and custom), EN 1995-1-1 for timber and ' \
            'EN 1999-1-1 for aluminium. The buckling length runs from joint to joint, twice that for a free end. ' \
            'Buckling of the frame as a whole, swaying included, is a separate result: the buckling factor. Above 10 is comfortable, below 1 it falls down. ' \
            'Real frames reach less than this factor, flat domes much less. ' \
            'Loads count as given, without safety factors, so stay well below 100%, about 65%. About 1000 bars take a second or two; 6000 is the most.' do
    input :lines, :curve, access: :list, doc: 'Middle lines of the bars. A polyline becomes one bar for each piece'
    input :sections, :any, access: :list, default: [], doc: 'From Cross section: one, or one for each line. Left empty: a steel tube of 100 x 5 mm'
    input :choose, :text, default: 'as given', options: StructureNodes::CHOICES, label: 'Choose sections',
                          doc: 'one for all, or one per line: Sections is then a list to choose from, and the lightest that keeps the use below Target is taken'
    input :target, :number, default: 65, min: 1, max: 100, doc: 'Highest use in %, when it chooses the sections'
    input :supports, :point, access: :list, default: [], doc: 'Points that are held, on the lines. Left empty: the lowest joints stand on the ground'
    input :support_type, :text, access: :list, default: ['pinned'],
                                doc: 'pinned: cannot move, can turn. fixed: cannot turn either. sliding: held only up and down. One for all, or one for each support'
    input :joints, :text, default: 'rigid', options: %w[rigid pinned], doc: 'rigid: welded, bars bend along. pinned: every joint is a hinge, as in a truss, which needs triangles everywhere'
    input :own_weight, :bool, default: true, doc: 'Counts the weight of the bars as a load'
    input :line_load, :number, access: :list, default: [0], doc: 'Even load on the lines, downwards, in kN per metre of line. One for all, or one for each line'
    input :load_points, :point, access: :list, default: [], doc: 'Where forces act, on the lines'
    input :forces, :vector, access: :list, default: [[0, 0, -1]], doc: 'kN. One for all load points, or one for each. [0, 0, -1] is 1 kN (100 kg) down'
    input :scale, :number, default: 0, min: 0, max: 1e6, label: 'Bent shape scale', doc: 'How much larger the movement is drawn. 0 = automatic, 1 = real'
    input :draw_bent, :bool, default: false, doc: 'Draws the coloured bars in their bent shape'
    input :frame_buckling, :bool, default: true, label: 'Check frame buckling', doc: 'Finds the load at which the frame as a whole buckles. Off saves up to half of the time'
    input :draw_buckled, :bool, default: false, doc: 'Draws the coloured bars in the shape in which the frame buckles. Its size means nothing, only its form'
    input :join_crossings, :bool, default: false, doc: 'Also joins lines that cross halfway. Off: they pass each other like loose braces'
    input :tolerance, :number, default: 1, min: 0.001, max: 1000, doc: 'mm. Ends, supports and loads this close to a line are joined to it'
    output :bars, :mesh, access: :list, doc: 'Every bar with its section, coloured by use: pale = hardly used, yellow = half, red = full, purple = over 100%. Tubes are drawn solid'
    output :summary, :text, doc: 'The result in words, with its limits. Read this first'
    output :lines, :curve, access: :list, doc: 'The bars as lines, cut at every joint. All lists per bar have this order'
    output :bent, :curve, access: :list, doc: 'The bent shape of each bar, drawn larger by the scale'
    output :use, :number, access: :list, doc: 'Use of strength of each bar in %, for Colour by value. 100 is full. The worst of stress, and bending and buckling together'
    output :axial, :number, access: :list, doc: 'Largest force along each bar, kN. Positive pulls, negative pushes'
    output :moment, :number, access: :list, doc: 'Largest bending moment in each bar, kNm'
    output :stress, :number, access: :list, doc: 'Largest stress in each bar, MPa'
    output :sections, :any, access: :list, doc: 'Section of each bar'
    output :line_index, :int, access: :list, doc: 'Which input line each bar comes from, counted from 0'
    output :largest_movement, :number, doc: 'mm'
    output :joints, :point, access: :list
    output :movements, :vector, access: :list, doc: 'Movement of each joint, mm. Wired into a number it gives the distance'
    output :held, :point, access: :list, doc: 'The supports'
    output :reactions, :vector, access: :list, doc: 'What each support gives to the frame, kN'
    output :weight, :number, doc: 'All bars together, kg'
    output :buckling_factor, :number, doc: 'How many times this load the frame as a whole carries before it buckles. Below 1 it fails, above 10 is comfortable. Empty when nothing is pushed'
    output :buckled, :curve, access: :list, doc: 'The shape in which the frame buckles first, one curve for each bar. Only its form counts, not its size'
    output :use_stress, :number, access: :list, doc: 'Use of each bar by push, pull and bending alone, %'
    output :use_buckling, :number, access: :list, doc: 'Use of each bar by its push against its own buckling alone, %. 0 for bars that are pulled'
    output :governs, :text, access: :list, doc: 'What decides the use of each bar: stress, buckling, or bending and buckling together'
    compute do |i, ctx|
      lines = i[:lines]
      given = i[:sections].flatten.compact
      StructureNodes.sections(given)
      usual = given.empty?
      given = [StructureNodes.usual] if usual
      choose = i[:choose] == 'as given' ? nil : { from: given, each: i[:choose] == 'one per line', target: i[:target].to_f }
      raise CricketError, 'There are no lines to analyse' if lines.empty?

      secs = choose ? Array.new(lines.size, given.first) : StructureNodes.one_per(given, lines.size, 'Sections', 'line')
      even = StructureNodes.one_per(i[:line_load].empty? ? [0] : i[:line_load], lines.size, 'Line load', 'line').map(&:to_f)
      types = i[:support_type].empty? ? ['pinned'] : i[:support_type]
      odd = types.find { |t| !StructureNodes::HOLDS.include?(t) }
      raise CricketError, "Support type must be pinned, fixed or sliding, not '#{odd}'" if odd
      raise CricketError, 'There are no supports to give different types to. Connect Supports, or give one type' if i[:supports].empty? && types.size > 1

      kinds = i[:supports].empty? ? types : StructureNodes.one_per(types, i[:supports].size, 'Support type', 'support')
      raise CricketError, "At most #{Structure::MOST_BARS} supports and load points can be used" if [i[:supports], i[:load_points]].any? { |l| l.size > Structure::MOST_BARS }

      at = i[:load_points]
      raise CricketError, 'There are load points but no forces' if at.any? && i[:forces].empty?

      push = at.empty? ? [] : StructureNodes.one_per(i[:forces], at.size, 'Forces', 'load point').map { |v| v * 1000.0 }
      model = Structure::Model.new(lines, supports: i[:supports], kinds: kinds, at: at, tolerance: i[:tolerance], crossings: i[:join_crossings], hinged: i[:joints] == 'pinned')
      model.notes << 'No section given: steel tubes of 100 x 5 mm' if usual
      model.notes << "#{at.empty? ? 'No' : 'Zero'} loads: nothing presses on this frame" if !i[:own_weight] && even.all?(&:zero?) && push.all?(&:zero?)
      answer, checks, enough, solver = Structure.analyse(model, secs, push: push, even: even, weight: i[:own_weight], choose: choose)

      u = answer.u
      steps = model.bars.size > 1500 ? 4 : 8
      moves = model.bars.map { |b| (0..steps).map { |k| Structure.moved(b, u, k / steps.to_f, model.hinged) } }
      most, spot = StructureNodes.farthest(model, moves, u)
      scale = i[:scale].zero? ? StructureNodes.scale(model.size, most) : i[:scale].to_f
      bent = StructureNodes.shifted(model, moves, scale)
      wave = Structure::Buckling.new(model, solver, answer.forces, steps).run if i[:frame_buckling]
      ctx.warn("This frame buckles at #{Structure.num(wave.factor)} times its load. Make it stiffer or brace it") if wave&.factor && wave.factor < 1
      buckled = wave&.factor ? StructureNodes.shifted(model, wave.moves, StructureNodes.bulge(model, wave)) : []
      colours = checks.map { |c| Structure.colour(c.use) }
      weight = model.bars.sum { |b| b.section.weight * b.length / 1000 }
      total = push.sum(V3::O) + model.bars.sum(V3::O) { |b| b.q * b.length }
      held = answer.reactions.keys
      report = { checks: checks, reactions: answer.reactions.values.map { |v| v / 1000 }, weight: weight, total: total.length / 1000, most: most, spot: spot, scale: scale, short: !enough, wave: wave }
      if choose
        kinds_used = model.bars.map(&:section).tally.sort_by { |_, n| -n }
        report[:chosen] = kinds_used.first(6).map { |s, n| "#{n} x #{s}" }.join('; ') + (kinds_used.size > 6 ? "; and #{kinds_used.size - 6} more" : '')
      end
      drawn = i[:draw_buckled] && buckled.any? ? buckled : i[:draw_bent] ? bent : nil
      { bars: model.bars.each_with_index.map { |b, k| Structure.solid(b, drawn ? drawn[k] : [model.points[b.a], model.points[b.b]], colours[k]) },
        summary: StructureNodes.summary(model, i, report), lines: model.bars.map { |b| Curve.new([model.points[b.a], model.points[b.b]]) },
        bent: bent.map { |p| Curve.new(p, smooth: true) }, use: checks.map(&:use), axial: checks.map { |c| c.axial / 1000 }, moment: checks.map { |c| c.moment / 1e6 },
        stress: checks.map(&:stress), sections: model.bars.map(&:section), line_index: model.bars.map(&:line), largest_movement: most, joints: model.points,
        movements: model.points.each_index.map { |n| V3.new(u[6 * n], u[(6 * n) + 1], u[(6 * n) + 2]) }, held: held.map { |n| model.points[n] },
        reactions: report[:reactions], weight: weight, buckling_factor: wave&.factor, buckled: buckled.map { |p| Curve.new(p, smooth: true) },
        use_stress: checks.map(&:strength), use_buckling: checks.map(&:buckling), governs: checks.map(&:why) }
    end
  end
end
