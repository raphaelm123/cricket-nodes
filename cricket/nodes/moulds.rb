# frozen_string_literal: true

require_relative '../geom/moulds'

module Cricket
  node 'mould', 'Mould in two halves', category: 'Making',
       keywords: ['mold', 'cast', 'casting', 'concrete', 'resin', 'silicone', 'plaster', 'form', 'formwork', 'negative', 'split', 'undercut', 'parting line'],
       doc: 'Makes a block in two halves with the shape cut out of it, to cast the shape in. It looks for the height where both halves come off, and shows the places where the shape would get stuck. ' \
            "Pins make the halves fit together. Connect both halves to How it's made for printing or milling." do
    input :shape, :mesh, doc: 'A closed solid'
    input :pull, :vector, default: V3::Z, label: 'Open towards', doc: 'The way the upper half is lifted off'
    input :wall, :number, default: 20, min: 1, max: 5000, doc: 'mm around the shape'
    input :auto, :bool, default: true, label: 'Find the best split'
    input :split, :number, default: 0.5, min: 0, max: 1, label: 'Split at', doc: '0 is the bottom of the shape and 1 the top. Only used when Find the best split is off'
    input :pins, :bool, default: true, doc: 'Four pins on the lower half and holes in the upper one. One pin sits elsewhere, so they only fit one way'
    input :slack, :number, default: 0.2, min: 0, max: 10, label: 'Room for the pins', doc: 'mm all round'
    input :pour, :number, default: 0, min: 0, max: 2000, label: 'Pouring hole', doc: 'Diameter in mm, above the highest point of the shape. 0 for none'
    input :shrink, :number, default: 0, min: 0, max: 20, label: 'Shrinkage', doc: 'Percent that the material shrinks. The hollow becomes that much larger'
    input :open, :number, default: 0, min: 0, label: 'Show open', doc: 'mm between the halves in the model'
    output :lower, :mesh
    output :upper, :mesh
    output :stuck, :mesh, access: :list, doc: 'The faces that hold the shape back. Give them a bright colour'
    output :plane, :plane, doc: 'Where the halves meet'
    output :volume, :number, label: 'Litres to pour', doc: 'Contents of the hollow, without the pouring hole'
    compute do |i, ctx|
      raise CricketError, 'Open towards has no direction' if i[:pull].length < 1e-9

      shape = i[:shape]
      f = Frame.from_normal(shape.center, i[:pull].normalize)
      home = Xform.between(f, Frame.new)
      back = Xform.between(Frame.new, f)
      flat = shape.transform(home)
      flat = flat.transform(Xform.scale(V3::O, 1 + (i[:shrink] / 100.0))) if i[:shrink].positive?
      lo, hi = flat.bounds
      r = Moulds.halves(flat, wall: i[:wall].to_f, split: i[:auto] ? nil : lo.z + ((hi.z - lo.z) * i[:split]), pins: i[:pins], slack: i[:slack].to_f, pour: i[:pour].to_f)
      ctx.warn('The shape gets stuck in this mould. Stuck shows where. Try another direction, or cast it in a soft material') if r[:stuck]
      up = Xform.translate(i[:pull].normalize * i[:open])
      { lower: r[:lower].transform(back), upper: r[:upper].transform(back).transform(up), stuck: [r[:stuck]&.transform(back)].compact, plane: Frame.new(back.point(V3.new(0, 0, r[:split])), f.x, f.y),
        volume: (flat.volume.abs / 1e6).round(4) }
    end
  end

  node 'hot_wire', 'Hot wire cut', category: 'Making',
       keywords: ['foam', 'eps', 'xps', 'styrofoam', 'wing', 'cnc', 'polystyrene', 'taper', 'ruled', 'insulation', '4 axis', 'path'],
       doc: 'Cuts foam with a straight hot wire that follows one outline on each side, as for a wing or a tapered block. Gives the shape and the path for both ends of the wire. ' \
            "Wire Shape into How it's made and on to Export: the path is saved as a table in the folder Hot wire." do
    input :left, :curve, doc: 'Closed and flat, on one side of the foam'
    input :right, :curve, doc: 'Closed, on the other side, in a parallel plane'
    input :kerf, :number, default: 1, min: 0, max: 50, label: 'Melted width', doc: 'mm the wire takes away in all. The path runs half of it outside the outline'
    input :room, :number, default: 50, min: 0, max: 10_000, label: 'Foam to machine', doc: 'mm from each side of the foam to where the machine holds the wire'
    input :lead, :number, default: 30, min: 0, max: 5000, label: 'Lead in', doc: 'mm outside the shape where the wire starts and ends'
    output :shape, :mesh
    output :left_path, :curve
    output :right_path, :curve
    output :wires, :curve, access: :list, doc: 'The wire at every step'
    output :table, :text, doc: 'x and y of both ends for each step, in mm from the lowest corner'
    compute do |i, ctx|
      r = HotWire.cut(i[:left], i[:right], kerf: i[:kerf].to_f, room: i[:room].to_f, lead: i[:lead].to_f)
      ctx.warn('The outlines have different numbers of corners, so they are matched by length. Look at Wires to see if that is what you want') unless r[:same] || (i[:left].smooth && i[:right].smooth)
      ctx.warn('The wire crosses itself in one side. A smaller Foam to machine or outlines that differ less help') if [r[:left], r[:right]].any? { |c| c.length > 6 * [i[:left].length, i[:right].length].max }
      { shape: r[:solid], left_path: r[:left], right_path: r[:right], wires: r[:left].points.zip(r[:right].points).map { |a, b| Curve.new([a, b]) },
        table: (['Left X; Left Y; Right X; Right Y'] + r[:rows].map { |l| l.map { |v| Drawings.number(v) }.join('; ') }).join("\n") }
    end
  end

  node 'fabric_pattern', 'Sewing pattern', category: 'Making',
       keywords: ['fabric', 'textile', 'sail', 'cushion', 'seam', 'allowance', 'notch', 'tent', 'membrane', 'leather', 'upholstery', 'cloth'],
       doc: 'Adds a seam allowance around flat pieces of fabric, and notches to match them when sewing. Sides of the same length get the same notches. ' \
            'Make the flat pieces with Unroll flat or Unfold with tabs, and wire Cut, Sew and Notches into Cutting file.' do
    input :pieces, :curve, access: :list, doc: 'Flat closed outlines: the line to sew on'
    input :seam, :number, default: 15, min: 0.1, max: 1000, label: 'Seam allowance'
    input :spacing, :number, default: 150, min: 1, max: 100_000, label: 'Notch every', doc: 'mm, about. They are spread evenly over each side'
    input :notch, :number, default: 6, min: 0, max: 1000, label: 'Notch length', doc: '0 for none'
    input :angle, :number, default: 30, min: 5, max: 170, label: 'Corner from', doc: 'Degrees. A sharper turn starts a new side'
    output :cut, :curve, access: :list, doc: 'The outer line'
    output :sew, :curve, access: :list
    output :notches, :curve, access: :grid, doc: 'Short lines from the edge inwards, for each piece'
    output :area, :number, doc: 'Fabric in m2, with the allowance and without what is lost between the pieces'
    compute do |i|
      raise CricketError, 'There are no pieces' if i[:pieces].empty?

      cuts = []
      notches = i[:pieces].each_with_index.map do |c, k|
        raise CricketError, "Piece #{k + 1} is not closed" unless c.closed?
        raise CricketError, "Piece #{k + 1} is not flat. Use Unroll flat first" unless c.planar?([c.length * 1e-4, 0.01].max)

        c = c.clean
        cuts << c.offset(i[:seam])
        next [] if i[:notch].zero?

        n = c.points.size
        ways = Array.new(n) { |j| (c.points[(j + 1) % n] - c.points[j]).normalize }
        turns = (0...n).select { |j| ways[j - 1].dot(ways[j]) < Math.cos(i[:angle] * Math::PI / 180) }
        turns = [0] if turns.empty?
        turns.each_with_index.flat_map do |a, t|
          b = t + 1 < turns.size ? turns[t + 1] : turns[0] + n
          side = Curve.new((a..b).map { |j| c.points[j % n] })
          m = (side.length / i[:spacing]).round
          next [] if m < 2 && side.length < i[:spacing]

          m = [m, 2].max
          (1...m).map do |q|
            at = side.at(q / m.to_f)
            out = side.tangent(q / m.to_f).cross(c.normal).normalize
            Curve.new([at + (out * i[:seam]), at + (out * (i[:seam] - i[:notch]))])
          end
        end
      end
      { cut: cuts, sew: i[:pieces], notches: notches, area: (cuts.sum { |c| c.area.abs } / 1e6).round(4) }
    end
  end

  node 'assembly_steps', 'Assembly steps', category: 'Making',
       keywords: ['instructions', 'manual', 'order', 'sequence', 'build', 'explode', 'step by step', 'arrows', 'put together'],
       doc: 'Shows how to put parts together, one step at a time, like the booklet with flat-pack furniture. Wire a slider into Step, or use In a row to see every step at once.' do
    input :parts, :geometry, access: :list, doc: 'In the order in which they are put in place'
    input :step, :int, default: 1, min: 0, max: 5000, doc: '0 shows nothing yet'
    input :at_once, :int, default: 1, min: 1, max: 1000, label: 'Parts per step'
    input :order, :text, default: 'as given', options: ['as given', 'bottom up'], doc: 'bottom up: the lowest part first'
    input :from, :vector, access: :list, default: [V3.new(0, 0, 200)], label: 'Comes from', doc: 'How far away a new part is shown. One for all, or one for each part'
    input :apart, :number, default: 1.3, min: 0.5, max: 20, label: 'Room in the row', doc: 'Distance between two steps in the row, as a share of the width of the whole'
    output :done, :geometry, access: :list, doc: 'What stands there already'
    output :now, :geometry, access: :list, doc: 'The parts of this step, on their way'
    output :arrows, :curve, access: :list
    output :row, :geometry, access: :grid, label: 'In a row', doc: 'Every step beside the one before it'
    output :steps, :int
    output :text, :text, doc: 'Which step this is'
    compute do |i, ctx|
      parts = i[:parts].compact
      raise CricketError, 'There are no parts' if parts.empty?

      box = ->(g) { FrameTools.bounds((g.is_a?(Instance) ? FrameTools.bake(g) : [g]).flat_map { |m| m.is_a?(Curve) ? m.points : m.is_a?(V3) ? [m] : m.is_a?(Frame) ? [m.origin] : Coerce.convert(m, :mesh).verts }) }
      boxes = parts.map(&box)
      ways = parts.each_index.map { |k| i[:from].empty? ? V3::O : i[:from][k % i[:from].size] }
      order = parts.each_index.to_a
      order = order.sort_by { |k| [boxes[k][0].z.round(3), boxes[k][1].z.round(3), k] } if i[:order] == 'bottom up'
      sets = order.each_slice(i[:at_once]).to_a
      step = [i[:step], sets.size].min
      move = ->(k, v) { Shapes.copies([parts[k]], [Xform.translate(v)])[0] }
      now = step.zero? ? [] : sets[step - 1]
      arrows = lambda do |ks, v|
        ks.filter_map do |k|
          next if ways[k].length < 1e-6

          c = ((boxes[k][0] + boxes[k][1]) / 2) + v
          tip = c + (ways[k] * 0.15)
          d = ways[k].normalize
          side = d.perpendicular.normalize * (ways[k].length * 0.06)
          back = d * (ways[k].length * 0.12)
          [Curve.new([c + (ways[k] * 0.85), tip]), Curve.new([tip + back + side, tip, tip + back - side])]
        end.flatten
      end
      size = boxes.map(&:last).map(&:x).max - boxes.map(&:first).map(&:x).min
      total = sets.each_index.sum { |s| sets.first(s + 1).sum(&:size) }
      row = if total > 5000
              ctx.warn("In a row would need #{total} copies, so it stays empty. Put more parts in one step")
              []
            else
              sets.each_index.map { |s| v = V3.new(size * i[:apart] * s, 0, 0); sets.first(s).flatten.map { |k| move[k, v] } + sets[s].map { |k| move[k, v + ways[k]] } + arrows[sets[s], v] }
            end
      { done: sets.first([step - 1, 0].max).flatten.map { |k| parts[k] }, now: now.map { |k| move[k, ways[k]] }, arrows: arrows[now, V3::O], row: row, steps: sets.size,
        text: "Step #{step} of #{sets.size}" }
    end
  end

  node 'drill_jig', 'Drilling template', category: 'Making',
       keywords: ['jig', 'guide', 'template', 'drill', 'holes', 'bushing', 'hinge', 'dowel', 'screw', 'print'],
       doc: 'A small tool to 3D print: lay it on a corner of the part and drill through it, and every hole is in the right place. Two lips hold it against the edges. ' \
            'The holes must be near a square corner of the part.' do
    input :part, :mesh, doc: 'With straight sides, square to the plane'
    input :plane, :plane, default: GROUND, doc: 'On the side to drill in, z pointing out of the part. The corner is on the side of low x and low y'
    input :holes, :point, access: :list, doc: 'Middles of the holes'
    input :diameter, :number, access: :list, default: [5], min: 0.5, max: 200, doc: 'One for all, or one for each hole'
    input :slack, :number, default: 0.2, min: 0, max: 5, label: 'Extra room', doc: 'mm added to the holes and between the lips and the part'
    input :thickness, :number, default: 10, min: 1, max: 200, doc: 'Thicker keeps the drill straighter'
    input :lip, :number, default: 10, min: 1, max: 500, doc: 'How far the lips reach down'
    input :margin, :number, default: 12, min: 1, max: 1000, doc: 'mm of material around the holes and in the lips'
    output :jig, :mesh, doc: 'Where it lies on the part'
    output :size, :vector
    compute do |i, ctx|
      raise CricketError, 'There are no holes' if i[:holes].empty?

      f = i[:plane]
      lo, hi = FrameTools.bounds(i[:part].verts.map { |p| f.local(p) })
      ats = i[:holes].map { |p| f.local(p) }
      rs = ats.each_index.map { |k| (i[:diameter][k % i[:diameter].size] / 2.0) + (i[:slack] / 2) }
      ats.each_with_index do |p, k|
        raise CricketError, "Hole #{k + 1} lies outside the part" if p.x < lo.x || p.y < lo.y || p.x > hi.x || p.y > hi.y

        near = (0...k).find { |j| Math.hypot(ats[j].x - p.x, ats[j].y - p.y) < rs[j] + rs[k] + 1 }
        raise CricketError, "Holes #{near + 1} and #{k + 1} are too close together for a template" if near
      end
      m, s = i[:margin].to_f, i[:slack].to_f
      x0, y0 = lo.x - s, lo.y - s
      x1 = ats.each_with_index.map { |p, k| p.x + rs[k] }.max + m
      y1 = ats.each_with_index.map { |p, k| p.y + rs[k] }.max + m
      top = hi.z
      ctx.warn('The plane is not on the outside of the part. The template lies on the highest point') if hi.z.abs > 0.1
      rim = ->(l, z) { l.map { |x, y| f.point(x, y, z) } }
      deep = [i[:lip], hi.z - lo.z].min
      ring = ats.each_with_index.map { |p, k| Solids.unit_circle(48).map { |a, b| [p.x + (a * rs[k]), p.y + (b * rs[k])] } }
      plate = Solids.prism(rim[[[x0 - m, y0 - m], [x1, y0 - m], [x1, y1], [x0 - m, y1]], top], ring.map { |l| rim[l, top] }, f.z * i[:thickness], soften: 30)
      lips = Solids.prism(rim[[[x0 - m, y0 - m], [x1, y0 - m], [x1, y0], [x0, y0], [x0, y1], [x0 - m, y1]], top - deep], [], f.z * deep)
      jig = SolidCut.one(plate, lips, :join)
      { jig: jig, size: V3.new(x1 - x0 + m, y1 - y0 + m, i[:thickness] + deep) }
    end
  end
end
