# frozen_string_literal: true

module Cricket
  # Colours and edges.
  module Palette
    STOPS = {
      'viridis' => %w[#440154 #3b528b #21918c #5ec962 #fde725],
      'magma' => %w[#1d1147 #641a80 #b73779 #fc8961 #fcfdbf],
      'sunset' => %w[#2d2a5a #7b3f7d #d1556b #f59a5b #fbe09b],
      'ocean' => %w[#0b2545 #13568a #2a9db5 #8fd6c9 #f1faee],
      'forest' => %w[#1b3a2f #3d6b46 #7d9f55 #c5c77e #f4eeca],
      'terracotta' => %w[#4a2018 #8f3b22 #c8693a #e4a671 #f6e2c8],
      'timber' => %w[#3b2417 #6b4226 #a06a3b #cf9d63 #ecd2a2],
      'heat' => %w[#2c5f9e #7fb2d3 #f5f1e6 #ee9a68 #b5282e],
      'spectrum' => %w[#4b5fc7 #35a7b8 #6cc36b #f0c948 #ee7f3b #cf3a4e],
      'greys' => %w[#22252a #6b7078 #b4b8bd #f5f5f3]
    }.freeze
    NAMED = { 'white' => '#ffffff', 'black' => '#000000', 'red' => '#d93636', 'orange' => '#ee8434', 'yellow' => '#f3cf45', 'green' => '#4c9f56',
              'blue' => '#2f6fb7', 'purple' => '#7a4fa3', 'pink' => '#e58aa8', 'brown' => '#7a4b2b', 'grey' => '#808080', 'gray' => '#808080' }.freeze

    module_function

    def rgb(text)
      h = NAMED[text.strip.downcase] || text.strip
      h = "##{h[1..].chars.map { |c| c * 2 }.join}" if h.match?(/\A#\h{3}\z/)
      raise CricketError, "'#{text}' is not a colour. Use the form #rrggbb" unless h.match?(/\A#?\h{6}\z/)

      h.delete_prefix('#').scan(/../).map { |x| x.to_i(16) }
    end

    # Colour at t (0..1) along evenly spaced stops, blended in linear light.
    def at(stops, t)
      return format('#%02x%02x%02x', *stops[0]) if stops.size == 1

      x = t.clamp(0.0, 1.0) * (stops.size - 1)
      k = [x.floor, stops.size - 2].min
      f = x - k
      format('#%02x%02x%02x', *stops[k].zip(stops[k + 1]).map { |a, b| Math.sqrt((a * a * (1 - f)) + (b * b * f)).round })
    end

    # The n colours of a palette. Kept, because a gradient is asked for once per item.
    def table(palette, colours, n)
      @tables ||= {}
      @tables.clear if @tables.size > 40
      @tables[[palette, palette == 'custom' ? colours : nil, n]] ||= begin
        stops = (palette == 'custom' ? colours : STOPS[palette]).map { |c| rgb(c) }
        raise CricketError, 'Give at least one colour for the custom palette' if stops.empty?

        Array.new(n) { |k| at(stops, n == 1 ? 0.5 : k / (n - 1.0)) }
      end
    end

    # A coloured copy. Surfaces and closed curves become coloured faces.
    def paint(g, color)
      case g
      when Mesh, Instance then g.with(color: color)
      when Surface then g.to_mesh.with(color: color)
      when Curve then g.closed ? g.to_mesh.with(color: color) : g
      else g
      end
    end
  end

  node 'colour_by', 'Colour by value', category: 'Finish', keywords: %w[color gradient heatmap analysis map paint],
       doc: 'Gives each item a colour from a gradient, according to its number. Meshes and copies keep their shape; ' \
            'closed curves and surfaces become coloured faces. One value per item, in the same order.' do
    input :geometry, :geometry, access: :tree
    input :values, :number, access: :tree
    input :low, :number, required: false, doc: 'Value for the first colour. Left out: the lowest value'
    input :high, :number, required: false, doc: 'Value for the last colour. Left out: the highest value'
    input :palette, :text, default: 'viridis', options: [*Palette::STOPS.keys, 'custom']
    input :colours, :color, access: :list, default: %w[#1f4e79 #f2efe6 #c0392b], doc: 'Two or more colours for the custom palette'
    input :steps, :int, default: 16, min: 1, max: 64, doc: 'Number of different colours, so only this many materials are made'
    input :reverse, :bool, default: false
    output :geometry, :geometry, doc: 'Same order and grouping as the input'
    output :colours, :color, doc: 'The colour of each item'
    compute do |i, ctx|
      geo = i[:geometry]
      vals = i[:values]
      flat = [vals].flatten.compact
      raise CricketError, 'There are no values' if flat.empty?

      lo = i[:low] || flat.min
      hi = i[:high] || flat.max
      stops = i[:palette] == 'custom' ? i[:colours].map { |c| Palette.rgb(c) } : Palette::STOPS[i[:palette]].map { |c| Palette.rgb(c) }
      raise CricketError, 'Give at least one colour for the custom palette' if stops.empty?

      stops = stops.reverse if i[:reverse]
      n = i[:steps]
      table = (0...n).map { |k| Palette.at(stops, n == 1 ? 0.5 : k / (n - 1.0)) }
      pick = lambda do |v|
        t = hi == lo ? 0.5 : (v - lo) / (hi - lo).to_f
        table[(t.clamp(0.0, 1.0) * n).floor.clamp(0, n - 1)]
      end
      plain = 0
      walk = lambda do |g, v|
        next [nil, nil] if g.nil? || v.nil?

        if g.is_a?(Array)
          if v.is_a?(Array)
            v = [v[0]] * g.size if v.size == 1
            raise CricketError, "There are #{g.size} items but #{v.size} values" unless g.size == v.size

            next g.zip(v).map { |a, b| walk.(a, b) }.then { |l| [l.map(&:first), l.map(&:last)] }
          end
          next g.map { |a| walk.(a, v) }.then { |l| [l.map(&:first), l.map(&:last)] }
        end
        v = v.flatten.compact.then { |l| l.sum / l.size.to_f } if v.is_a?(Array) && v.flatten.compact.any?
        plain += 1 if g.is_a?(V3) || (g.is_a?(Curve) && !g.closed)
        c = pick.(v)
        [Palette.paint(g, c), c]
      end
      g, c = walk.(geo, vals)
      ctx.warn('Points and open curves cannot be coloured') if plain.positive?
      { geometry: g, colours: c }
    end
  end

  node 'set_colour', 'Set colour', category: 'Finish', keywords: %w[color paint material],
       doc: 'Gives geometry one colour or material. Closed curves and surfaces become coloured faces.' do
    input :geometry, :geometry
    input :colour, :color, default: '#c8a26a', doc: 'A colour (#rrggbb) or the name of a material in the model'
    output :geometry, :geometry
    compute { |i| Palette.paint(i[:geometry], i[:colour]) }
  end

  node 'material', 'Material', category: 'Finish',
       keywords: %w[metal metalness rough gloss shiny glass pbr reflection texture finish light lamp led glow glowing emissive emission luminous self-illuminated enscape],
       doc: 'A material that reflects or gives light: metal, glass, gloss, matt or a lamp. Wire it into the material of an Output or into ' \
            'Set colour. SketchUp shows reflections when an environment is on. Light shows in Enscape, not in SketchUp itself.' do
    input :name, :text, default: '', doc: 'Its name in SketchUp. Empty uses the colour'
    input :colour, :color, default: '#b8bcc0'
    input :kind, :text, default: 'brushed metal', options: [*Matter::PRESETS.keys, Matter::OWN], doc: 'Own values uses the three numbers below'
    input :metal, :number, default: 0, min: 0, max: 1, doc: '0 is not metal, 1 is metal'
    input :rough, :number, default: 0.5, min: 0, max: 1, doc: '0 is a mirror, 1 is chalk'
    input :see_through, :number, default: 0, min: 0, max: 100, doc: '0 is solid, 100 is invisible'
    input :glow, :number, default: 0, min: 0, max: 1_000_000, doc: 'How bright it is in Enscape, in cd/m2. 5000 is a bright lamp cover, 50000 a strong LED. 0 gives no light, or 5000 for the kind light'
    input :light, :color, required: false, label: 'Light colour', doc: 'Leave out to use the colour. #fff8dc is warm white'
    output :material, :color
    compute do |i|
      metal, rough, clear = Matter::PRESETS[i[:kind]] || [i[:metal], i[:rough], i[:see_through]]
      raise CricketError, 'Give the material a colour of the form #rrggbb' if Matter.read(i[:colour])

      glow = i[:kind] == 'light' && i[:glow].zero? ? Matter::LAMP : i[:glow]
      Matter.write(i[:name], i[:colour], metal, rough, clear, glow, i[:light])
    end
  end

  node 'gradient', 'Gradient colour', category: 'Finish', keywords: %w[color palette blend ramp],
       doc: 'A colour for each number between 0 and 1.' do
    input :t, :number, default: 0.5
    input :palette, :text, default: 'viridis', options: [*Palette::STOPS.keys, 'custom']
    input :colours, :color, access: :list, default: %w[#1f4e79 #f2efe6 #c0392b], doc: 'Two or more colours for the custom palette'
    input :steps, :int, default: 16, min: 1, max: 64, doc: 'Number of different colours'
    output :colour, :color
    compute do |i|
      n = i[:steps]
      table = Palette.table(i[:palette], i[:colours], n)
      table[(i[:t].clamp(0.0, 1.0) * n).floor.clamp(0, n - 1)]
    end
  end

  node 'soften', 'Soften edges', category: 'Finish', keywords: %w[smooth hide edges shading],
       doc: 'Hides the edges between faces that meet at less than the given angle, so curved shapes look smooth. 0 shows every edge, ' \
            '180 hides them all, which keeps small or far away things from turning black.' do
    input :mesh, :mesh
    input :angle, :number, default: 30, min: 0, max: 180, doc: 'Degrees'
    output :mesh, :mesh
    compute { |i| i[:mesh].with(soften: i[:angle]) }
  end
end
