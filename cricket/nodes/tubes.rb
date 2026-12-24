# frozen_string_literal: true

require_relative '../geom/tubes'

module Cricket
  node 'bent_tube', 'Bent tube or wire', category: 'Making',
       keywords: ['pipe', 'rod', 'wire', 'bar', 'bender', 'cnc bending', 'handrail', 'furniture', 'frame', 'lra', 'ybc', 'steel', 'radius', 'hook'],
       doc: 'Makes a round tube, bar or wire along a line with sharp corners, with real bends, and the table a bender needs: how far to feed, turn and bend. ' \
            "Wire Tube into How it's made and on to Export: the saw list then has the straight length, and the table is in the folder Bending." do
    input :curve, :curve, doc: 'Open, with sharp corners. The middle of the tube'
    input :diameter, :number, default: 25, min: 0.5, max: 1000
    input :wall, :number, default: 2, min: 0, max: 200, doc: 'mm. 0 is a solid bar or wire'
    input :radius, :number, default: 60, min: 0.5, max: 100_000, label: 'Bend radius', doc: 'To the middle of the tube. The bender has a fixed one for each size'
    input :sides, :int, default: 24, min: 6, max: 96
    output :tube, :mesh
    output :length, :number, doc: 'Straight length to saw off, in mm'
    output :table, :text, access: :list, doc: 'Feed, turn and bend for each step'
    output :middle, :curve, label: 'Middle line'
    compute do |i, ctx|
      mesh, notes, path = Tubes.bend(i[:curve], diameter: i[:diameter].to_f, wall: i[:wall].to_f, radius: i[:radius].to_f, sides: i[:sides])
      notes.each { |n| ctx.warn(n) }
      { tube: mesh, length: mesh.making.length, table: mesh.making.table.map { |r| r.map { |v| v.is_a?(Float) ? Drawings.number(v) : v }.join('; ') }, middle: Curve.new(path) }
    end
  end

  node 'tube_joints', 'Tube joints', category: 'Making',
       keywords: ['cope', 'fishmouth', 'notch', 'saddle', 'miter', 'mitre', 'pipe', 'weld', 'space frame', 'truss', 'bike frame', 'template', 'wrap', 'steel'],
       doc: 'Gives every line a round tube whose ends fit the tubes they meet. A tube that ends on another gets a saddle cut, two that end together get a mitre, and where more come together each fits ' \
            "round the ones before it. With How it's made and Export you also get paper templates to wrap round the tube and cut along." do
    input :lines, :curve, access: :list, doc: 'Straight lines that meet. A tube is cut where its line ends on another one'
    input :diameter, :number, access: :list, default: [48.3], min: 1, max: 2000, doc: 'One for all, or one for each line'
    input :wall, :number, access: :list, default: [3], min: 0, max: 500, doc: 'mm. 0 is a solid bar'
    input :mitre, :bool, default: true, doc: 'Where two equal tubes end together. Off: one runs through and the other is cut round it'
    input :sides, :int, default: 32, min: 8, max: 120
    output :tubes, :mesh, access: :list
    output :lengths, :number, access: :list, doc: 'To saw off, up to the longest point of each cut'
    output :templates, :curve, access: :grid, doc: 'Flat papers to wrap round each tube, for its first and last end. Nothing for a flat end'
    compute do |i, ctx|
      lines = i[:lines].compact
      raise CricketError, 'There are no lines' if lines.empty?
      raise CricketError, "These are #{lines.size} tubes. Take at most 2000 at once" if lines.size > 2000

      flat = lines.each_with_index.map { |c, k| p = Along.corners(c.points, false); p.size == 2 ? p : raise(CricketError, "Line #{k + 1} is not straight. Use Explode or Bent tube or wire") }
      raise CricketError, 'Give at least one diameter and one wall' if i[:diameter].empty? || i[:wall].empty?
      bad = i[:diameter].find { |d| d <= 0 } and raise CricketError, "A diameter of #{bad} is not possible"

      made = Tubes.joints(flat, i[:diameter], i[:wall], sides: i[:sides], mitre: i[:mitre])
      made.flat_map(&:last).uniq.first(6).each { |n| ctx.warn(n) }
      { tubes: made.map(&:first), lengths: made.map { |m, _| m.making.length }, templates: made.map { |m, _| m.making.wraps.map { |w| w && Tubes.wrap(m.making.diameter, w) }.compact } }
    end
  end
end
