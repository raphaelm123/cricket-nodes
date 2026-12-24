# frozen_string_literal: true

module Cricket
  # Choices with a picture and a plain explanation, for nodes that offer many ready-made formulas. Each choice can give the
  # inputs of the node names of its own, so nobody has to know what "a" means.
  class Gallery
    # asks: {input name => [label, default, unit or note]}. path: the picture, an SVG path in a square of 40 x 40.
    Choice = Struct.new(:name, :group, :note, :asks, :path, :body, :closed)
    SIZE = 40.0
    EDGE = 4.0

    attr_reader :choices

    def initialize
      @choices = {}
      yield self
    end

    def add(name, group, note, path: nil, **asks, &body)
      raise ArgumentError, "#{name} is there twice" if @choices[name]

      @choices[name] = Choice.new(name, group, note, asks, path, body)
    end

    def names = @choices.keys
    def [](name) = @choices[name] || raise(CricketError, "There is no '#{name}'. Choose one of #{names.first(6).join(', ')} or another from the list")

    # The numbers a choice asks for, with its own defaults where nothing is given.
    def numbers(choice, inputs) = choice.asks.map { |k, (_, default)| (inputs[k].nil? ? default : inputs[k]).to_f }

    # What an input means for the choice a node has made: [label, default, unit], or nil.
    def self.ask(node, name)
      port = node.spec.inputs.each_value.find(&:gallery) or return
      v = node.inputs[port.name.to_s]
      port.gallery.choices[v.is_a?(String) ? v : port.default]&.asks&.fetch(name.to_sym, nil)
    end

    # For the canvas and for Claude.
    def specs
      @choices.each_value.map do |c|
        { value: c.name, group: c.group, note: c.note, path: c.path && c.path.respond_to?(:call) ? c.path.call : c.path,
          asks: c.asks.empty? ? nil : c.asks.transform_values { |label, default, unit| { label: label, default: default, unit: unit }.compact } }.compact
      end
    end

    # ---- pictures ------------------------------------------------------------------

    class << self
      # Lines through points [x, y] (y up), fitted into the square.
      def draw(lines, even: true)
        all = lines.flatten(1)
        x0, x1 = all.map(&:first).minmax
        y0, y1 = all.map(&:last).minmax
        room = SIZE - (2 * EDGE)
        sx = room / [x1 - x0, 1e-9].max
        sy = room / [y1 - y0, 1e-9].max
        sx = sy = [sx, sy].min if even
        sy = 0 if y1 - y0 < 1e-9
        cx = (x0 + x1) / 2.0
        cy = (y0 + y1) / 2.0
        lines.map do |l|
          l.map { |x, y| "#{short((SIZE / 2) + ((x - cx) * sx))} #{short((SIZE / 2) - ((y - cy) * sy))}" }.chunk_while { |a, b| a == b }.map(&:first).join('L').then { |s| "M#{s}" }
        end.join
      end

      # Named functions without inputs of their own, with a picture and a word of explanation each.
      def plain(functions, notes, group = nil)
        new { |g| functions.each_key { |name| g.add(name, group, notes[name].is_a?(Array) ? notes[name][0] : notes[name], path: yield(name)) } }
      end

      # The graph of a function between two values, over a base line.
      def graph(from = 0.0, to = 1.0, steps = 72)
        pts = Array.new(steps + 1) { |k| x = from + ((to - from) * k / steps); [(x - from) / (to - from).to_f, yield(x)] }
        draw([pts], even: false)
      end

      # A tilted look at a point in space.
      def tilt(p) = [(p[0] * 0.91) - (p[1] * 0.42), (p[0] * 0.2) + (p[1] * 0.43) + (p[2] * 0.88)]

      def short(v) = (r = v.round(1)) == r.to_i ? r.to_i.to_s : r.to_s
    end
  end
end
