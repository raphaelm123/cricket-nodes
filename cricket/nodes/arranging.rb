# frozen_string_literal: true

# Transform: lining things up, spacing them out, bringing them to size and following a move made elsewhere.
module Cricket
  node 'align', 'Align', category: 'Transform',
       keywords: ['line up', 'flush', 'left', 'right', 'centre', 'center', 'middle', 'top', 'bottom', 'front', 'back', 'justify', 'level', 'edges'],
       doc: 'Lines objects up by the sides or the middle of the box round each of them: with each other, with another shape or with a point. ' \
            'Every object only moves, and copies stay light copies. A list of lists is lined up row by row.' do
    input :objects, :geometry, access: :list
    input :x, :text, default: 'left', options: %w[keep left centre right], doc: 'keep: do not move in this direction'
    input :y, :text, default: 'keep', options: %w[keep front centre back]
    input :z, :text, default: 'keep', options: %w[keep bottom centre top]
    input :to, :geometry, access: :list, default: [], doc: 'A point, or shapes that count together: left goes to their left side, top to their top. Leave out to use the box round all the objects'
    output :objects, :geometry, access: :list, doc: 'In the order they came'
    output :transforms, :transform, access: :list, doc: 'The move of each object, for Apply transform'
    compute do |i|
      next { objects: [], transforms: [] } if i[:objects].empty?

      moves = Arranging.align(i[:objects], [i[:x], i[:y], i[:z]], i[:to]).map { |v| Xform.translate(v) }
      { objects: i[:objects].zip(moves).map { |g, m| g.transform(m) }, transforms: moves }
    end
  end

  node 'distribute', 'Distribute', category: 'Transform',
       keywords: ['space evenly', 'spacing', 'equal gaps', 'spread', 'row', 'side by side', 'next to each other', 'stack', 'gap', 'in a line', 'fill length'],
       doc: 'Puts objects of different sizes one after the other with equal gaps between them. The gap is fixed, or made to fill a length with the first ' \
            'and last object touching the ends. Objects only move along the direction; Align lines up the rest.' do
    input :objects, :geometry, access: :list
    input :direction, :vector, default: [1, 0, 0], doc: 'Sizes are measured along it. [0, 0, 1] stacks upwards'
    input :spacing, :text, default: 'fixed gap', options: ['fixed gap', 'fill length']
    input :gap, :number, default: 100, doc: 'mm between one object and the next, for fixed gap. Negative lets them overlap'
    input :length, :number, default: 0, min: 0, doc: 'mm from the start of the first to the end of the last, for fill length. 0 keeps the length they take now'
    input :order, :text, default: 'as in the list', options: ['as in the list', 'by position'], doc: 'by position: in the order in which they stand along the direction'
    input :start, :point, required: false, doc: 'The first object begins level with this point. Leave out to begin where the objects begin now'
    output :objects, :geometry, access: :list, doc: 'In the order of the list'
    output :gap, :number, doc: 'Space between two objects'
    output :length, :number, doc: 'Of the whole row'
    output :transforms, :transform, access: :list, doc: 'The move of each object, for Apply transform'
    compute do |i, ctx|
      raise CricketError, 'The direction has no length' if i[:direction].zero?
      next { objects: [], gap: nil, length: 0, transforms: [] } if i[:objects].empty?

      fill = i[:spacing] == 'fill length'
      ctx.warn('One object cannot fill a length. It is put at the start') if fill && i[:objects].size == 1 && i[:length].positive?
      moves, gap, length = Arranging.distribute(i[:objects], i[:direction].normalize, gap: fill ? nil : i[:gap], length: i[:length],
                                                                                    sorted: i[:order] == 'by position', start: i[:start])
      moves = moves.map { |v| Xform.translate(v) }
      { objects: i[:objects].zip(moves).map { |g, m| g.transform(m) }, gap: gap, length: length, transforms: moves }
    end
  end

  node 'fit_to_size', 'Fit to size', category: 'Transform',
       keywords: ['resize', 'exact size', 'dimensions', 'width', 'depth', 'height', 'scale to', 'stretch', 'set size', 'fit in box', 'proportions'],
       doc: 'Makes a shape exactly so wide, deep and high, measured by the box round it. It can stretch, or keep its proportions. Every shape in a list is ' \
            'fitted by itself. Copies stay light copies.' do
    input :geometry, :geometry
    input :width, :number, default: 1000, min: 0, doc: 'Along x, in mm. 0 does not ask for a width'
    input :depth, :number, default: 0, min: 0, doc: 'Along y. 0 does not ask for a depth'
    input :height, :number, default: 0, min: 0, doc: 'Along z. 0 does not ask for a height'
    input :proportions, :text, default: 'stretch', options: ['stretch', 'fit inside', 'fill'],
                               doc: 'stretch: each size by itself. fit inside: keep the proportions, as large as fits in the sizes. fill: keep them, as small as covers the sizes'
    input :x, :text, default: 'centre', options: %w[left centre right], label: 'Stays in x', doc: 'The side that stays in place'
    input :y, :text, default: 'centre', options: %w[front centre back], label: 'Stays in y'
    input :z, :text, default: 'bottom', options: %w[bottom centre top], label: 'Stays in z'
    output :geometry, :geometry
    output :transform, :transform, doc: 'The change of size, for Apply transform'
    compute do |i|
      x = Arranging.fit(i[:geometry], [i[:width], i[:depth], i[:height]], [i[:x], i[:y], i[:z]], i[:proportions])
      { geometry: i[:geometry].transform(x), transform: x }
    end
  end

  node 'apply_transform', 'Apply transform', category: 'Transform',
       keywords: ['transform', 'matrix', 'follow', 'same move', 'move along', 'inverse', 'undo', 'back', 'reuse', 'nest'],
       doc: 'Does to other geometry what was done elsewhere. Wire in the transforms of Lay out on sheets, Align, Distribute or Fit to size, and the geometry follows. ' \
            'One transform works on many shapes, two lists go item by item, and one solid with many transforms becomes light copies.' do
    input :geometry, :geometry, access: :tree
    input :transform, :transform, access: :tree,
                                  doc: 'A plane counts as the move from the ground to that plane, a light copy as the move from its shape to where it stands, and a vector as a plain move'
    input :inverse, :bool, default: false, doc: 'The other way: takes things back to where they were'
    output :geometry, :geometry
    compute do |i|
      Arranging.apply(i[:geometry], i[:inverse] ? Bending.each_leaf(i[:transform], &:inverse) : i[:transform])
    end
  end
end
