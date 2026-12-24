# frozen_string_literal: true

# Controls: the values a person changes. Those with publish: true also appear in
# SketchUp's Entity Info. The published setting is the input called `value`; a curve has
# points instead, and gets a button there that opens it in a small window.
module Cricket
  node 'slider', 'Number slider', category: 'Controls', control: true, keywords: %w[number input parameter],
       doc: 'A number you can drag. Lengths are in millimetres. Set unit to "mm" or "deg" to show it in the label.' do
    input :value, :number, default: 10, wire: false
    input :min, :number, default: 0, wire: false
    input :max, :number, default: 100, wire: false
    input :step, :number, default: 1, wire: false, doc: 'Size of one step. 1 gives whole numbers'
    input :unit, :text, default: '', options: ['', 'mm', 'deg', '%'], wire: false
    output :value, :number
    compute do |i|
      v = i[:value].clamp(*[i[:min], i[:max]].minmax)
      i[:step].positive? && i[:step] == i[:step].round && v == v.round ? v.round : v
    end
  end

  node 'toggle', 'On / off', category: 'Controls', control: true, keywords: %w[boolean checkbox switch],
       doc: 'A checkbox.' do
    input :value, :bool, default: true, wire: false
    output :value, :bool
    compute { |i| i[:value] }
  end

  # Its value is [x, y]. Entity Info can only hold it as a text, "x, y".
  module Pad
    module_function

    def text(value) = value.map { |v| Coerce.text(v) }.join(', ')

    # => [x, y], or nil when it is not a pair of numbers
    def read(value)
      list = value.is_a?(String) ? value.split(/[;,\s]+/).reject(&:empty?).map { |s| Float(s, exception: false) } : value
      return unless list.is_a?(Array) && list.size == 2 && list.all? { |v| v.is_a?(Numeric) && v.finite? }

      list.map { |v| v == v.round ? v.round : v }
    end
  end

  node 'slider_2d', '2D slider', category: 'Controls', control: true, keywords: ['multi dimensional slider', 'md slider', 'xy', 'pad', 'joystick', 'two', 'position'],
       doc: 'A square with a knob: drag it to change two numbers at once, such as the place of an attractor.' do
    input :value, :number, access: :list, default: [50, 50], wire: false, doc: 'The two numbers: across and up'
    input :x_min, :number, default: 0, wire: false, label: 'Left'
    input :x_max, :number, default: 100, wire: false, label: 'Right'
    input :y_min, :number, default: 0, wire: false, label: 'Bottom'
    input :y_max, :number, default: 100, wire: false, label: 'Top'
    input :step, :number, default: 1, min: 0, wire: false, doc: 'Size of one step. 0 for any value'
    output :point, :point, doc: 'The two numbers as a point on the ground'
    output :x, :number
    output :y, :number
    compute do |i|
      v = Pad.read(i[:value]) or raise CricketError, 'The value must be two numbers, such as [50, 50]'
      x, y = [[v[0], i[:x_min], i[:x_max]], [v[1], i[:y_min], i[:y_max]]].map { |n, a, b| n.clamp(*[a, b].minmax) }
      { point: V3.new(x, y, 0), x: x, y: y }
    end
  end

  node 'button', 'Push button', category: 'Controls', control: true, keywords: %w[press click trigger next variant seed dice count],
       doc: 'Counts one further at every press. Wire it into a Seed to see another version, or into List item to go through a list.' do
    input :value, :int, default: 0, min: 0, wire: false, label: 'Count'
    input :start_over, :int, default: 0, min: 0, wire: false, doc: 'Back to 0 after this many presses. 0 keeps counting'
    output :count, :int
    output :even, :bool, doc: 'Changes at every press: true, false, true'
    compute do |i|
      n = i[:start_over].positive? ? i[:value] % i[:start_over] : i[:value]
      { count: n, even: n.even? }
    end
  end

  node 'note', 'Note', category: 'Controls', keywords: %w[comment sticky scribble text remark title heading explain],
       doc: 'Text on the canvas, to explain a recipe. It does nothing else. Double-click it to write.' do
    input :text, :text, default: '', wire: false
    input :size, :text, default: 'normal', options: %w[normal heading], wire: false
    input :colour, :text, default: 'yellow', options: %w[yellow green blue pink plain], wire: false
    compute { {} }
  end

  node 'choice', 'Choice', category: 'Controls', control: true, keywords: %w[dropdown select option value list],
       doc: 'A dropdown. Gives the chosen text and its position (0 for the first), ready for the Pick node.' do
    input :options, :text, access: :list, default: %w[A B], wire: false
    input :value, :text, default: 'A', wire: false
    output :value, :text
    output :index, :int
    compute do |i|
      n = i[:options].index(i[:value]) or raise CricketError, "'#{i[:value]}' is not one of: #{i[:options].join(', ')}"
      { value: i[:value], index: n }
    end
  end

  node 'colour', 'Colour', category: 'Controls', control: true, keywords: %w[color material swatch],
       doc: 'A colour as #rrggbb, or the name of a material in the model.' do
    input :value, :text, default: '#c8a26a', wire: false
    output :value, :color
    compute { |i| i[:value] }
  end

  node 'text', 'Text', category: 'Controls', control: true, keywords: %w[string label panel],
       doc: 'A piece of text.' do
    input :value, :text, default: '', wire: false
    output :value, :text
    compute { |i| i[:value] }
  end

  node 'curve_map', 'Curve editor', category: 'Controls', control: true, keywords: %w[graph mapper profile easing remap],
       doc: 'Shapes numbers through a curve you draw. Input 0..1 across, output 0..1 up, scaled to low..high. ' \
            'Great for profiles, fades and swells. Published, it gets a button in Entity Info that opens the curve.' do
    input :x, :number, doc: 'Position along the curve, 0 to 1'
    input :points, :number, access: :grid, default: [[0, 0], [0.5, 1], [1, 0]], wire: false, doc: 'Control points as [x, y], both 0 to 1'
    input :low, :number, default: 0
    input :high, :number, default: 1
    input :smooth, :bool, default: true, wire: false
    output :y, :number
    compute do |i|
      raise CricketError, 'Give the curve some points, each as [x, y]' if i[:points].empty? || i[:points].any? { |p| !p.is_a?(Array) || p.compact.size < 2 }

      pts = i[:points].sort_by(&:first)
      x = i[:x].clamp(0.0, 1.0)
      y = i[:smooth] ? Cricket.monotone(pts, x) : Cricket.piecewise(pts, x)
      i[:low] + ((i[:high] - i[:low]) * y)
    end
  end

  node 'profile', 'Profile editor', category: 'Controls', control: true, keywords: %w[curve vase revolve lathe section silhouette draw shape spline graph editor],
       doc: 'A curve you shape by dragging points, ready for Revolve, Sweep or Extrude. Left is the bottom and right is the top; the higher ' \
            'a point, the further it stands out. Published, it gets a button in Entity Info that opens it.' do
    input :points, :number, access: :grid, default: [[0, 0.5], [0.35, 0.95], [0.75, 0.3], [1, 0.5]], wire: false, doc: 'Control points as [x, y], both 0 to 1'
    input :smooth, :bool, default: true, wire: false
    input :height, :number, default: 1000, doc: 'From the first end to the other'
    input :reach, :number, default: 400, doc: 'How far out the top of the graph is'
    input :inner, :number, default: 0, doc: 'How far out the bottom of the graph is'
    input :plane, :plane, default: [0, 0, 0], doc: 'Where the foot of the axis stands'
    input :lie, :text, default: 'upright', options: %w[upright flat], doc: 'Upright suits Revolve; flat draws it on the ground, along x'
    input :steps, :int, default: 40, min: 1, max: 500
    output :curve, :curve
    output :outline, :curve, doc: 'Closed back along the axis, for Extrude and Slab'
    compute do |i|
      raise CricketError, 'Give the profile some points, each as [x, y]' if i[:points].empty? || i[:points].any? { |p| !p.is_a?(Array) || p.compact.size < 2 }
      raise CricketError, 'The height must not be 0' if i[:height].abs < 1e-6

      pts = i[:points].sort_by(&:first)
      at = i[:smooth] ? (0..i[:steps]).map { |k| k / i[:steps].to_f } : ([0.0] + pts.map { |p| p[0].to_f.clamp(0.0, 1.0) } + [1.0]).uniq
      f = i[:plane]
      put = ->(t, out) { i[:lie] == 'flat' ? f.point(t * i[:height], out) : f.point(out, 0.0, t * i[:height]) }
      line = at.map { |t| put.(t, i[:inner] + ((i[:reach] - i[:inner]) * (i[:smooth] ? Cricket.monotone(pts, t) : Cricket.piecewise(pts, t)))) }
      ring = line + [put.(1.0, 0.0), put.(0.0, 0.0)]
      ring = ring.each_with_index.reject { |p, k| (p - ring[k - 1]).length < 1e-6 }.map(&:first)
      { curve: Curve.new(line, smooth: i[:smooth]), outline: ring.size > 2 ? Curve.new(ring, closed: true) : nil }
    end
  end

  # The controls that are a curve with points to drag.
  POINT_EDITORS = %w[curve_map profile].freeze

  node 'drawn_curves', 'Drawn curves', category: 'Controls', keywords: %w[sketch path input reference pick guide],
       doc: 'The lines and curves you drew inside the component (double-click it to edit them). ' \
            'Uses the fallback when nothing is drawn.' do
    input :fallback, :curve, access: :list, default: [], doc: 'Used when nothing is drawn'
    output :curves, :curve, access: :list
    compute do |i, ctx|
      ctx.warn('Nothing is drawn inside the component, so the fallback is used') if ctx.curves.empty?
      ctx.curves.empty? ? i[:fallback] : ctx.curves
    end
  end

  node 'drawn_faces', 'Drawn faces', category: 'Controls', keywords: %w[sketch boundary outline region input reference],
       doc: 'The outlines of flat faces you drew inside the component, as closed curves.' do
    input :fallback, :curve, access: :list, default: []
    output :outlines, :curve, access: :list
    compute do |i, ctx|
      ctx.warn('No face is drawn inside the component, so the fallback is used') if ctx.faces.empty?
      ctx.faces.empty? ? i[:fallback] : ctx.faces
    end
  end

  node 'drawn_points', 'Drawn points', category: 'Controls', keywords: %w[sketch attractor guide input reference],
       doc: 'Guide points you placed inside the component. Move one to steer an attractor.' do
    input :fallback, :point, access: :list, default: []
    output :points, :point, access: :list
    compute do |i, ctx|
      ctx.warn('No guide point is placed inside the component, so the fallback is used') if ctx.points.empty?
      ctx.points.empty? ? i[:fallback] : ctx.points
    end
  end

  node 'model_geometry', 'From the model', category: 'Controls', keywords: %w[reference pick select selection geometry brep internalise link existing import],
       doc: 'Uses groups, components, faces, lines or guide points that are already in your model. Select them in SketchUp, then press ' \
            '"Use selection". It follows them when they move or change. Its last output places your own components as furniture or modules.' do
    input :link, :any, access: :tree, required: false, wire: false, label: 'Picked', doc: 'Pick again to use something else'
    input :follow, :bool, default: true, wire: false, doc: 'On: follows the originals, also when you delete them. Off: keeps the shapes as they were'
    output :meshes, :mesh, access: :list, doc: 'One for each group or component, and one for all loose faces'
    output :curves, :curve, access: :list, doc: 'Lines that do not border a face'
    output :points, :point, access: :list, doc: 'Guide points'
    output :places, :plane, access: :list, doc: 'Where each group or component stands'
    output :components, :geometry, access: :list, doc: 'The groups and components themselves, with their own materials, at the origin. Wire them into Place copies'
    compute do |i, ctx|
      raise CricketError, 'Nothing is picked yet. Select something in SketchUp, then press "Use selection"' unless i[:link].is_a?(Hash)

      Cricket.from_model(i[:link], ctx, 'Select others and press "Use selection"') do
        i[:link]['deleted'] ? 'Everything that was picked is deleted. Pick something else, or undo' : 'Nothing is picked. Select something in SketchUp, then press "Use selection"'
      end
    end
  end

  def self.from_model(link, ctx, advice)
    if link['ids'] == []
      ctx.warn(yield)
      return { meshes: [], curves: [], points: [], places: [], components: [] }
    end

    s = ctx.picks[link['key']]
    raise CricketError, "The picked things are not in this model. #{advice}" unless s

    ctx.warn(s.note) if s.note
    { meshes: s.meshes, curves: s.curves, points: s.points, places: s.places, components: s.components || [] }
  end

  node 'tagged_geometry', 'Everything on a tag', category: 'Controls', keywords: ['geometry pipeline', 'layer', 'tag', 'all', 'automatic', 'reference', 'filter', 'by name'],
       doc: 'Uses everything in the model that has a certain tag, and keeps itself up to date: draw something new on that tag and it joins in. ' \
            'Looks at the top level of the model, not inside groups.' do
    input :tag, :text, default: '', wire: false, doc: 'Name of a tag in this model'
    input :named, :text, default: '', wire: false, label: 'Only named', doc: 'Only groups and components with this name. * stands for any letters: Post*'
    input :link, :any, access: :tree, required: false, wire: false, label: 'Found', doc: 'Filled in by itself'
    output :meshes, :mesh, access: :list, doc: 'One for each group or component, and one for all loose faces'
    output :curves, :curve, access: :list, doc: 'Lines that do not border a face'
    output :points, :point, access: :list, doc: 'Guide points'
    output :places, :plane, access: :list, doc: 'Where each group or component stands'
    output :components, :geometry, access: :list, doc: 'The groups and components themselves, with their own materials, at the origin. Wire them into Place copies'
    compute do |i, ctx|
      raise CricketError, 'Choose a tag first' if i[:tag].strip.empty?
      raise CricketError, 'The things on a tag can only be found inside SketchUp' unless i[:link].is_a?(Hash)

      Cricket.from_model(i[:link], ctx, 'Choose another tag') { "Nothing at the top level of the model is on the tag '#{i[:tag]}'#{" with the name #{i[:named]}" unless i[:named].strip.empty?}" }
    end
  end

  # Straight segments through sorted [x, y] pairs.
  def self.piecewise(pts, x)
    return pts.first[1].to_f if x <= pts.first[0]

    pts.each_cons(2) { |a, b| return a[1] + ((b[1] - a[1]) * (x - a[0]) / (b[0] - a[0]).to_f) if x <= b[0] && b[0] > a[0] }
    pts.last[1].to_f
  end

  # Smooth curve through the points that never overshoots (Fritsch-Carlson).
  def self.monotone(pts, x)
    pts = pts.uniq(&:first)
    return piecewise(pts, x) if pts.size < 3 || x <= pts.first[0] || x >= pts.last[0]

    d = pts.each_cons(2).map { |a, b| (b[1] - a[1]) / (b[0] - a[0]).to_f }
    m = [d.first, *d.each_cons(2).map { |a, b| a * b <= 0 ? 0.0 : 2 * a * b / (a + b) }, d.last]
    k = pts.each_cons(2).find_index { |_, b| x <= b[0] }
    (x0, y0), (x1, y1) = pts[k], pts[k + 1]
    h = (x1 - x0).to_f
    t = (x - x0) / h
    (y0 * ((2 * t**3) - (3 * t * t) + 1)) + (h * m[k] * (t**3 - (2 * t * t) + t)) +
      (y1 * ((3 * t * t) - (2 * t**3))) + (h * m[k + 1] * (t**3 - (t * t)))
  end
end
