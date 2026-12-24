# frozen_string_literal: true

require_relative '../geom/joints'

module Cricket
  node 'finger_box', 'Box with finger joints', category: 'Making',
       keywords: ['finger joint', 'box joint', 'comb joint', 'laser cut box', 'tabbed box', 'boxes.py', 'makercase', 'crate', 'tray', 'drawer', 'organiser',
                  'organizer', 'dividers', 'interlocking', 'plywood', 'joinery', 'enclosure'],
       doc: 'A box from flat sheet whose plates hook into each other with fingers. Can have a lid and dividers that slide into each other. ' \
            'Plates shows it standing. Wire Outlines and Holes into Lay out on sheets, and its results into Cutting file. ' \
            'For parts at their true size set Cut width there.' do
    input :plane, :plane, default: GROUND, doc: 'Where it stands: the middle of its base'
    input :width, :number, default: 200, min: 0.001
    input :depth, :number, default: 150, min: 0.001
    input :height, :number, default: 80, min: 0.001, doc: 'A loose lid comes on top of this'
    input :sizes, :text, default: 'outer', options: %w[outer inner], doc: 'outer: the sizes are measured outside. inner: they are the room inside'
    input :thickness, :number, default: 4, min: 0.001, label: 'Sheet thickness', doc: 'Measure it: sheet sold as 4 mm is often thinner'
    input :finger, :number, default: 15, min: 0, label: 'Finger size', doc: 'About how wide the fingers are. They are fitted to each edge. 0 = three times the thickness'
    input :clearance, :number, default: 0, min: 0, doc: 'mm that every slot is wider than its finger. 0 is a tight fit, 0.1 to 0.2 goes together by hand, more for thick wood'
    input :lid, :text, default: 'none', options: %w[none loose full], doc: 'none: open box. loose: a lid to lift off, with a rim to glue under it. full: closed on all sides'
    input :across, :int, default: 0, min: 0, max: 60, label: 'Dividers across', doc: 'Plates from front to back, evenly spaced along the width'
    input :along, :int, default: 0, min: 0, max: 60, label: 'Dividers along', doc: 'Plates from left to right, evenly spaced along the depth'
    input :divider_height, :number, default: 0, min: 0, doc: '0 = as high as fits'
    input :apart, :number, default: 0, min: 0, label: 'Pull apart', doc: 'mm between the plates, to show how the box goes together. Does not change the parts'
    input :gap, :number, default: 10, min: 0, doc: 'Space between the flat outlines'
    output :plates, :mesh, access: :list, doc: 'The plates in place, in the order of Names'
    output :outlines, :curve, access: :list, doc: 'The same plates lying flat beside the box'
    output :holes, :curve, access: :grid, doc: 'A row for each plate. A row may be empty'
    output :names, :text, access: :list, doc: 'Front, Back, Left and so on, for Label as lines'
    output :report, :text, doc: 'Sizes outside and inside, and the fingers'
    compute do |i, ctx|
      t = i[:thickness].to_f
      sizes = i.values_at(:width, :depth, :height).map(&:to_f)
      sizes = [sizes[0] + (2 * t), sizes[1] + (2 * t), sizes[2] + (i[:lid] == 'full' ? 2 * t : t)] if i[:sizes] == 'inner'
      w, d, h = sizes
      box = Joints::FingerBox.new(width: w, depth: d, height: h, thickness: t, finger: i[:finger].to_f, clearance: i[:clearance].to_f, lid: i[:lid],
                                  across: i[:across], along: i[:along], divider_height: i[:divider_height].to_f)
      box.notes.each { |n| ctx.warn(n) }
      base = i[:plane].at(i[:plane].point(-w / 2, -d / 2))
      flat = Joints.lay_flat(box.plates, i[:gap].to_f, base.at(base.point(w + i[:apart] + [w, d].max * 0.2, 0)))
      show = ->(l) { l.map { |v| Coerce.text(v.round(2)) }.join(' x ') }
      { plates: box.plates.map { |p| Joints.solid(p, base, t, i[:apart].to_f) }, outlines: flat.map(&:first), holes: flat.map(&:last), names: box.plates.map(&:name),
        report: "Outside #{show.(sizes)} mm, inside #{show.(box.inside)} mm\n#{box.plates.size} plates, #{box.fingers.join(', ')} fingers along width, depth and height" }
    end
  end
end
