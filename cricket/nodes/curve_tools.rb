# frozen_string_literal: true

require_relative '../geom/curve_tools'

module Cricket
  node 'chamfer_curve', 'Cut corners', category: 'Curves', keywords: %w[chamfer bevel mitre corner straight clip polyline trim],
       doc: 'Cuts every corner of a polyline off with a straight line. Where a side is too short the cut shrinks to fit. Bends flatter ' \
            'than Angle, such as the rounded part of an outline, stay as they are. Round corners makes arcs instead.' do
    input :curve, :curve
    input :distance, :number, default: 10, min: 0, doc: 'In mm, from the corner along both sides'
    input :angle, :number, default: 20, min: 0, max: 179, doc: 'Only corners where the curve turns more than this many degrees. A right angle turns 90'
    output :curve, :curve
    output :cuts, :curve, access: :list, doc: 'The new short sides, as lines'
    compute { |i| c, cuts = CurveCorners.chamfer(i[:curve], i[:distance], i[:angle]); { curve: c, cuts: cuts } }
  end

  node 'split_curve', 'Split curve', category: 'Curves', keywords: %w[shatter break divide cut pieces segments parameter crossing intersect],
       doc: 'Splits a curve into pieces: at positions, at the places nearest to points, and where other curves cross it. The pieces come ' \
            'in order along the curve. A closed curve split at one place becomes one open curve.' do
    input :curve, :curve
    input :at, :number, access: :list, default: [], doc: 'Positions along the curve, 0 to 1. For 5 equal pieces: Divide curve, output T'
    input :points, :point, access: :list, default: [], doc: 'Splits at the place nearest to each'
    input :curves, :curve, access: :list, default: [], doc: 'Splits where these cross or touch it'
    input :plane, :plane, required: false, doc: 'For curves at different heights: they cross as seen square to this plane. Without it they must really meet'
    output :pieces, :curve, access: :list
    output :points, :point, access: :list, doc: 'Where it was split, in order'
    output :t, :number, access: :list, doc: 'The same places as positions, 0 to 1'
    compute do |i, ctx|
      c = i[:curve]
      pieces, places, missed = CurveParts.split(c, i[:at], i[:points], i[:curves], i[:plane])
      if missed.positive?
        ctx.warn("#{missed == 1 ? 'One of the curves does' : "#{missed} of the curves do"} not cross it#{'. If they lie at different heights, connect a Plane to look along' unless i[:plane]}")
      end
      { pieces: pieces, points: places.map { |s| c.at(s / c.length) }, t: places.map { |s| s / c.length } }
    end
  end

  node 'cut_curve', 'Cut curve with shape', category: 'Curves', keywords: %w[trim brep region inside outside split solid mesh outline clip contain],
       doc: 'Divides a curve into the parts inside and the parts outside a closed solid or a flat closed outline. An outline cuts as seen square ' \
            'to it, however far away the curve is. Several shapes count together as one. What runs along the surface counts as inside.' do
    input :curve, :curve
    input :shapes, :geometry, access: :list, doc: 'Closed solids, flat closed curves, or both'
    output :inside, :curve, access: :list, doc: 'In order along the curve'
    output :outside, :curve, access: :list, doc: 'In order along the curve'
    output :points, :point, access: :list, doc: 'Where the curve goes in or out'
    compute do |i|
      c = i[:curve]
      inside, outside, places = CurveParts.cut(c, CurveParts.cutters(i[:shapes]))
      { inside: inside, outside: outside, points: places.map { |s| c.at(s / c.length) } }
    end
  end

  node 'start_point', 'Move start', category: 'Curves', keywords: %w[seam closed curve start align direction loft twist adjust shift],
       doc: 'Moves the place where closed curves start and end; the shape stays the same. alike makes a list of curves start on the same side. ' \
            'Then points, planes and lines made from them match up, and none run crosswise.' do
    input :curves, :curve, access: :list, doc: 'Closed curves'
    input :to, :text, default: 'alike', options: %w[alike position point corner],
                      doc: 'alike: the first stays, every next one starts where the one before it does. position: use Position. point: the place ' \
                           'nearest to Point. corner: the corner nearest to Point, or to the start it has now'
    input :position, :number, default: 0.5, doc: 'Along the curve as it is now, 0 to 1. For position'
    input :points, :point, access: :list, default: [], doc: 'One for all curves, or one for each. For point and corner'
    input :same_way, :bool, default: true, doc: 'Turn curves round that run the other way than the first'
    output :curves, :curve, access: :list
    output :points, :point, access: :list, doc: 'The new starts'
    compute do |i, ctx|
      list = i[:curves]
      to = i[:to]
      open = list.index { |c| !c.closed || c.points.size < 3 || c.length < CurveParts::SAME }
      raise CricketError, "Curve #{open + 1} is not closed, so its start cannot move. Reverse curve swaps the ends of an open curve" if open

      pts = i[:points]
      raise CricketError, 'Connect the point to start near' if to == 'point' && pts.empty?
      raise CricketError, "There are #{pts.size} points for #{list.size} curves. Use one point, or one for each curve" if %w[point corner].include?(to) && pts.size > 1 && pts.size != list.size

      made = []
      list.each_with_index do |c, k|
        before = made[-1]
        c = c.reverse if i[:same_way] && before && before.normal.dot(c.normal).negative?
        near = pts.size > 1 ? pts[k] : pts[0]
        place = case to
                when 'position' then i[:position] * c.length
                when 'point' then CurveParts.nearest(c, near)
                when 'corner'
                  found = CurveCorners.corners(c)
                  ctx.warn("Curve #{k + 1} has no corners, so its start #{near ? 'goes to the nearest place' : 'stays'}") if found.empty?
                  if found.any? then c.lengths[found.min_by { |q| c.points[q].distance(near || c.points[0]) }]
                  else near ? CurveParts.nearest(c, near) : 0.0
                  end
                else before ? CurveCorners.alike(c, before) : 0.0
                end
        made << CurveCorners.restart(c, place)
      end
      { curves: made, points: made.map { |c| c.points[0] } }
    end
  end

  node 'tangent_lines', 'Lines touching circles', category: 'Curves', keywords: %w[tangent circle belt pulley outer inner external internal touch],
       doc: 'The straight lines that just touch a circle: two from a point, or four between two circles. Outer lines run along the outside, like ' \
            'a belt; inner lines cross in between. An arc counts as its whole circle.' do
    input :circle, :curve
    input :point, :point, required: false, doc: 'Draws the lines from here to the circle'
    input :other, :curve, required: false, label: 'Other circle', doc: 'Draws the lines between the two circles. In the same plane'
    output :from_point, :curve, access: :list, doc: 'From the point to where they touch, the left one first'
    output :outer, :curve, access: :list, doc: 'From touching point to touching point, the left one first'
    output :inner, :curve, access: :list, doc: 'Nothing when the circles overlap'
    compute do |i, ctx|
      raise CricketError, 'Connect a point or a second circle' unless i[:point] || i[:other]

      a = Touching.circle!(i[:circle], 'Circle')
      lines, why = i[:point] ? Touching.from_point(i[:point], a) : [[], nil]
      outer, inner, more = i[:other] ? Touching.between(a, Touching.circle!(i[:other], 'Other circle')) : [[], [], []]
      [why, *more].compact.each { |w| ctx.warn(w) }
      { from_point: lines, outer: outer, inner: inner }
    end
  end

  node 'tangent_arcs', 'Arcs touching circles', category: 'Curves', keywords: %w[tangent circle fillet blend radius bridge link hook touch rounding],
       doc: 'Arcs of one radius that run smoothly from one circle into another. Bridging arcs curve in between the circles, like a waist; hugging arcs ' \
            'go round the outside of both, like an egg. Instead of a circle, a or b may be a straight line.' do
    input :a, :curve, doc: 'A circle, an arc (counts as its whole circle) or a straight line'
    input :b, :curve, doc: 'In the same plane as a'
    input :radius, :number, default: 100, min: 0, doc: 'Of the arcs, in mm'
    input :segments, :int, default: 0, min: 0, max: 720, doc: 'Pieces for each arc. 0 chooses a sensible number'
    output :bridging, :curve, access: :list, doc: 'From a to b, the left one first. Between two lines: the rounded corner'
    output :hugging, :curve, access: :list, doc: 'From a to b, the left one first. Needs a large radius'
    output :mixed, :curve, access: :list, doc: 'Arcs that go round one circle and touch the other from outside: first round a, then round b'
    output :centres, :point, access: :list, doc: 'The middle of every arc: bridging, then hugging, then mixed'
    compute do |i, ctx|
      found, why = Touching.arcs(i[:a], i[:b], i[:radius].to_f, i[:segments].zero? ? nil : i[:segments])
      ctx.warn(why) if why
      { **found.transform_values { |l| l.map(&:first) }, centres: found.values.flatten(1).map(&:last) }
    end
  end
end
