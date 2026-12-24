# frozen_string_literal: true

module Cricket
  # Exact work on solids. While a recipe rebuilds, SketchUp's own solid tools do it.
  module SolidNodes
    module_function

    def solids(geometry, what)
      list = geometry.flat_map { |g| g.is_a?(Instance) ? FrameTools.bake(g) : [g] }.map { |g| Coerce.convert(g, :mesh) }
      list.each { |m| raise CricketError, "#{what} must be closed solids. An open mesh cannot be cut" unless m.weld(1e-3).closed? }
      list
    end

    def drill(mesh, planes, options)
      far = planes.map { |f| mesh.verts.map { |v| (v - f.origin).length }.max }.max.to_f + 10
      tools = planes.flat_map do |f|
        n = f.z
        deep = options[:depth].positive? ? options[:depth] : far
        # The hole starts a little above its plane, so that a flat face is really cut.
        start = options[:both] ? far : 1.0
        list = [round(f, n, start, -deep, options[:diameter] / 2.0, options[:diameter] / 2.0, options[:sides])]
        if options[:sink] > options[:diameter]
          drop = options[:shape] == 'flat' ? options[:sink_depth] : (options[:sink] - options[:diameter]) / 2.0
          low = options[:shape] == 'flat' ? options[:sink] : options[:diameter]
          if drop.positive?
            list << (options[:shape] == 'flat' ? round(f, n, far * 0.02 + 1, -drop, options[:sink] / 2.0, low / 2.0, options[:sides]) : cone(f, n, drop, options))
          end
        end
        list
      end
      SolidCut.cut(mesh, tools)
    end

    def ring(f, n, at, r, sides) = Array.new(sides) { |i| a = 2 * Math::PI * i / sides; f.point(r * Math.cos(a), r * Math.sin(a)) + (n * at) }

    def round(f, n, top, low, _wide, r, sides)
      Solids.prism(ring(f, n, low, r, sides), [], n * (top - low)).outward
    end

    # Goes on a little above the plane at the same slope.
    def cone(f, n, drop, o)
      Solids.skin([ring(f, n, -drop, o[:diameter] / 2.0, o[:sides]), ring(f, n, 1.0, (o[:sink] / 2.0) + 1.0, o[:sides])]).outward
    end
  end

  node 'solid_subtract', 'Subtract solids', category: 'Solids',
       keywords: ['boolean', 'difference', 'cut', 'trim', 'solid difference', 'solid tools', 'notch', 'hole', 'carve', 'remove'],
       doc: 'Cuts solids out of other solids, exactly: flat faces stay flat and round holes stay round. Every shape is cut with all the cutters.' do
    input :geometry, :geometry, doc: 'What is cut'
    input :cutters, :geometry, access: :list, doc: 'What is taken away'
    output :mesh, :mesh, doc: 'Nothing when it is cut away completely'
    compute do |i, ctx|
      shape, = SolidNodes.solids([i[:geometry]], 'Geometry')
      raise CricketError, 'There is nothing to cut with' if i[:cutters].empty?

      cutters = SolidNodes.solids(i[:cutters], 'Cutters')
      out = SolidCut.cut(shape, cutters)
      ctx.warn('Nothing is left of this shape') unless out
      out&.with(soften: [out, *cutters].map(&:soften).max) # a hole of a round cutter looks round too
    end
  end

  node 'solid_join', 'Join solids', category: 'Solids',
       keywords: ['boolean', 'union', 'add', 'merge', 'fuse', 'weld', 'solid union', 'solid tools', 'outer shell'],
       doc: 'Makes one solid of several that overlap or touch, without walls inside.' do
    input :geometry, :geometry, access: :list
    output :mesh, :mesh
    compute do |i|
      raise CricketError, 'There is nothing to join' if i[:geometry].empty?

      SolidCut.join(SolidNodes.solids(i[:geometry], 'Geometry'))
    end
  end

  node 'solid_common', 'Overlap of solids', category: 'Solids',
       keywords: ['boolean', 'intersect', 'intersection', 'common', 'solid intersection', 'solid tools', 'trim'],
       doc: 'Keeps only what lies in both the shape and every one of the others.' do
    input :geometry, :geometry
    input :others, :geometry, access: :list
    output :mesh, :mesh, doc: 'Nothing when they do not overlap'
    compute do |i, ctx|
      shape, = SolidNodes.solids([i[:geometry]], 'Geometry')
      raise CricketError, 'There is nothing to compare with' if i[:others].empty?

      out = SolidCut.overlap(shape, SolidNodes.solids(i[:others], 'Others'))
      ctx.warn('These solids do not overlap') unless out
      out
    end
  end

  node 'drill', 'Drill holes', category: 'Solids',
       keywords: ['hole', 'bore', 'screw hole', 'bolt hole', 'countersink', 'counterbore', 'pocket', 'socket', 'round', 'perforate'],
       doc: 'Drills truly round holes into a finished solid. Best done last, also in shapes from Field to solid: holes made in the field itself look jagged.' do
    input :geometry, :geometry, doc: 'What is drilled'
    input :planes, :plane, access: :list, default: [GROUND], doc: 'Where the drill goes in, against the direction of the plane. Points will do for holes that go straight down'
    input :diameter, :number, default: 8, min: 0.1
    input :depth, :number, default: 0, min: 0, doc: '0 goes all the way through'
    input :both_ways, :bool, default: false, doc: 'On: the hole also goes on upwards from the plane'
    input :sink, :number, default: 0, min: 0, label: 'Wider at the top', doc: 'Diameter of a countersink for a screw head. 0 for none'
    input :sink_shape, :text, default: 'cone', options: %w[cone flat]
    input :sink_depth, :number, default: 5, min: 0, doc: 'For a flat one'
    input :sides, :int, default: 32, min: 6, max: 128, doc: 'More sides look rounder'
    output :mesh, :mesh
    compute do |i, ctx|
      shape, = SolidNodes.solids([i[:geometry]], 'Geometry')
      raise CricketError, 'There are no planes to drill at' if i[:planes].empty?

      out = SolidNodes.drill(shape, i[:planes], { diameter: i[:diameter].to_f, depth: i[:depth].to_f, both: i[:both_ways], sink: i[:sink].to_f,
                                                  shape: i[:sink_shape], sink_depth: i[:sink_depth].to_f, sides: i[:sides] })
      raise CricketError, 'Nothing is left after drilling' unless out

      ctx.warn('No hole touches the shape') if out.equal?(shape) || (out.volume - shape.volume).abs < 1e-6
      i[:sides] > 15 ? out.with(soften: [out.soften, (360.0 / i[:sides]) + 1].max) : out # no lines along a round hole
    end
  end

  node 'timber_joints', 'Timber joints', category: 'Making',
       keywords: ['wood', 'joinery', 'carpentry', 'mortise', 'tenon', 'half lap', 'peg', 'beam', 'post', 'brace', 'frame', 'glulam', 'splice', 'scarf', 'reindeer', 'notch'],
       doc: 'Turns the middle lines of a frame into timbers with real joints. Where two cross, both are halved. Where an end meets a side, it gets a tenon that fits in ' \
            'a mortise, held by round pegs. Two ends in one line are spliced. Lines have to meet or cross; those that stay clear of each other are left alone.' do
    input :lines, :curve, access: :list, doc: 'One straight line for each timber'
    input :width, :number, access: :list, default: [80], min: 1, doc: 'One for all, or one for each line'
    input :height, :number, access: :list, default: [160], min: 1, doc: 'Size in the Up direction'
    input :up, :vector, access: :list, default: [[0, 0, 1]], doc: 'Which way the height points'
    input :tenon, :number, default: 0.34, min: 0.1, max: 0.9, label: 'Tenon thickness', doc: 'Share of the timber'
    input :depth, :number, default: 0.65, min: 0, max: 1.5, label: 'Tenon depth', doc: 'Share of the timber it goes into. 1 goes right through, more sticks out, 0 leaves tenons away'
    input :square, :text, default: 'along the timber', options: ['along the timber', 'square to the shoulder'], label: 'Slanted tenons', doc: 'In braces. Square to the shoulder is how timber machines cut them, and what BTLx files need'
    input :shoulder, :number, default: 10, min: 0, doc: 'How much narrower the tenon is on both edges'
    input :pegs, :int, default: 1, min: 0, max: 4, doc: 'In each tenon and splice'
    input :peg_size, :number, default: 16, min: 1, label: 'Peg diameter'
    input :proud, :number, default: 4, min: -50, max: 200, label: 'Pegs stick out'
    input :gap, :number, default: 0.3, min: 0, max: 5, doc: 'Play around every joint, in mm'
    input :splice, :number, default: 2.5, min: 0, max: 8, label: 'Splice length', doc: 'In timber heights. 0 leaves the ends straight'
    input :cut, :bool, default: true, label: 'Cut the joints', doc: 'Off: plain timbers, much quicker while you try things. Draft mode does this by itself'
    output :timbers, :mesh, access: :list, doc: 'One solid for each line, in the same order'
    output :pegs, :mesh, access: :list
    output :points, :point, access: :list, doc: 'Where the joints are'
    output :kinds, :text, access: :list, doc: 'The kind of each joint'
    output :count, :int, doc: 'Number of joints'
    compute do |i, ctx|
      raise CricketError, 'There are no lines' if i[:lines].empty?
      raise CricketError, "#{i[:lines].size} timbers are too many at once. Keep to 400" if i[:lines].size > 400

      lines = i[:lines].map.with_index(1) do |c, k|
        a, *between, b = c.points
        raise CricketError, "Line #{k} is closed" if c.closed?
        raise CricketError, "Line #{k} is bent. Timbers are straight, so split it into lines" if between.any? { |p| (p - a).cross((b - a).normalize).length > 0.5 }

        [a, b]
      end
      n = lines.size
      o = Timber::Options.new(tenon: i[:tenon].to_f, depth: i[:depth].to_f, shoulder: i[:shoulder].to_f, pegs: i[:pegs], peg: i[:peg_size].to_f,
                              gap: i[:gap].to_f, proud: i[:proud].to_f, splice: i[:splice].to_f, square: i[:square].start_with?('square'))
      out = Timber.build(lines, Values.fit(i[:width], n, 'Width'), Values.fit(i[:height], n, 'Height'), Values.fit(i[:up], n, 'Up'), o, cut: i[:cut])
      out.notes.uniq.each { |t| ctx.warn(t) }
      ctx.warn('None of these timbers meet, so there are no joints') if out.joints.empty? && n > 1 && i[:cut]
      { timbers: out.beams, pegs: out.pegs.map { |f, l| Timber.rod(f.origin, f.z * l, o.peg / 2.0).with(soften: 30) },
        points: out.joints.map(&:point), kinds: out.joints.map(&:kind), count: out.joints.size }
    end
  end
end
