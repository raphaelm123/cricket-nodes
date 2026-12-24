# frozen_string_literal: true

require_relative '../geom/cutting'

module Cricket
  node 'cut_file', 'Cutting file', category: 'Making',
       keywords: ['dxf', 'svg', 'laser', 'lasercut', 'laser cut', 'cnc', 'router', 'plasma', 'waterjet', 'export', 'save', 'true circle', 'real arc', 'fabrication', 'kerf', 'kerf compensation'],
       doc: 'Makes a DXF or SVG file for a laser cutter or router, with true circles and arcs instead of short straight lines. ' \
            'Save it with the button on this node or in Entity Info. Works on plates, curves and things picked with From the model.' do
    input :cut, :geometry, access: :tree, doc: 'Outlines and flat plates to cut, lying flat. Plates bring their own holes'
    input :holes, :curve, access: :tree, default: [], doc: 'More lines to cut, such as the Holes of Lay out on sheets'
    input :engrave, :curve, access: :tree, default: [], doc: 'Lines on a layer of their own, such as labels and folds'
    input :sheets, :curve, access: :tree, default: [], doc: 'Edges of the sheets, on the layer SHEET. Do not cut this layer'
    input :plane, :plane, default: GROUND, doc: 'The plane of the sheet. Its origin becomes 0, 0 in the file'
    input :corner, :number, default: 25, min: 1, max: 60, doc: 'Degrees. Edges that turn less than this at every corner are read as a circle or arc. ' \
                                                               'A circle of 24 edges turns 15, one of 12 edges turns 30'
    input :tolerance, :number, default: 0.02, min: 0.0001, max: 1, doc: 'mm. How far an arc may be from the drawn corners'
    input :smooth, :bool, default: true, label: 'Smooth curves', doc: 'Free curves become arcs that flow into each other, so the machine runs on without small stops. Off = the short lines as drawn'
    input :kerf, :number, default: 0, min: 0, max: 100, label: 'Cut width', doc: 'mm the laser or cutter burns or mills away, also called kerf: about 0.2 for a laser, the diameter ' \
                                                                              'for a router bit. Outlines move out and holes move in by half of it, so that the parts get their true size. 0 = cut on the line'
    output :lines, :curve, access: :list, doc: 'What will be cut, moved by the cut width'
    output :engraving, :curve, access: :list
    output :report, :text, doc: 'Number of circles, arcs and the length of the cut'
    output :circles, :int, doc: 'True circles in the file'
    output :length, :number, doc: 'Length of the cut in mm'
    output :file, :any, doc: 'The drawing itself, for the save button'
    compute do |i, ctx|
      back = Xform.between(i[:plane], Frame.new)
      sheet = Cutting::Sheet.new
      shown = { 'CUT' => [], 'ENGRAVE' => [] }
      add = lambda do |layer, list, what|
        [list].flatten.compact.each_with_index.flat_map { |g, k| (g.is_a?(Instance) ? FrameTools.bake(g) : [g]).map { |x| [x, k] } }.each do |g, k|
          flat = g.transform(back)
          raise CricketError, 'is a point or plane, which cannot be cut' if flat.is_a?(V3) || flat.is_a?(Frame)

          if flat.is_a?(Curve)
            z = flat.points.map(&:z).minmax
            raise CricketError, 'does not lie flat. Use Lay out on sheets first' if z[1] - z[0] > 0.05

            loops = [[flat.points.map { |p| [p.x, p.y] }, flat.closed]]
          else
            loops = Cutting.rims(flat).map { |l| [l, true] }
          end
          loops.each do |pts, closed|
            s = Cutting.trace(pts, closed, tolerance: i[:tolerance], turn: i[:corner], smooth: i[:smooth]) or next
            sheet.layers[layer] << s
            shown[layer] << Curve.new(pts.map { |x, y| i[:plane].point(x, y) }, closed: closed) if shown[layer]
          end
        rescue CricketError => e
          raise CricketError, "#{what} #{k + 1} #{e.message}"
        end
      end
      add.('CUT', i[:cut], 'Part')
      add.('CUT', i[:holes], 'Hole')
      add.('ENGRAVE', i[:engrave], 'Engraving line')
      add.('SHEET', i[:sheets], 'Sheet')
      raise CricketError, 'There is nothing to cut' if sheet.cut.empty?

      sheet.tidy!
      if i[:kerf].positive?
        sheet.widen!(i[:kerf].to_f)
        shown['CUT'] = sheet.cut.map { |s| Curve.new(Cutting::Kerf.outline(s).map { |x, y| i[:plane].point(x, y) }, closed: s.closed?) }
      end
      sheet.notes.each { |n| ctx.warn(n) }
      { lines: shown['CUT'], engraving: shown['ENGRAVE'], report: sheet.report, circles: sheet.circles, length: sheet.length, file: sheet }
    end
  end
end
