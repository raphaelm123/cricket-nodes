# frozen_string_literal: true

module Cricket
  # Turns any input into something a person can change in Entity Info: adds the fitting
  # control with the present value, wires it in and publishes it.
  class Expose
    MM = /length|width|height|depth|thick|radius|radii|size|distance|spacing|gap|offset|amplitude|cell|diameter|x$|y$|z$/
    DEG = /angle|turn|twist|rotat|phase|degrees/
    SKETCH = { curve: 'drawn_curves', point: 'drawn_points' }.freeze

    attr_reader :ids, :text

    def initialize(graph, id, input, label: nil, range: {})
      @g = graph
      @node = graph.fetch(id)
      @port = @node.spec.inputs[input.to_s.to_sym] or
        raise CricketError, "#{@node.id} (#{@node.type}) has no input '#{input}'. It has: #{@node.spec.inputs.keys.join(', ')}"
      @ask = Gallery.ask(@node, @port.name)
      @label = label || [@node.label.to_s.empty? ? @node.spec.name : @node.label, (@ask ? @ask[0] : @port.label).downcase].join(' ')
      @range = range.transform_keys(&:to_s).slice('min', 'max', 'step', 'unit').compact
      @ids = []
    end

    def call
      return publish(@node) if @node.spec.is_control && @node.spec.setting == @port.name.to_s

      v = @node.inputs[@port.name.to_s]
      raise CricketError, "#{name} is a fixed setting, so it cannot be driven from outside" unless @port.wire
      return wired(v) if v.is_a?(Hash) && v.key?('from')

      v = @port.default if v.nil?
      v = @ask[1] if v.nil? && @ask
      return again(v) if inner_control && !v.nil?

      raise CricketError, "#{name} is empty. Wire a node into it first" if @port.type == :any && @port.access != :item && (v.nil? || v == [])

      v = v[0] if v.is_a?(Array) && v.size == 1
      control(v)
      self
    end

    private

    def name = "'#{@port.label}' of '#{@node.label || @node.spec.name}'"

    # In a node of your own, an input that was a control before gets the same one back.
    def inner_control = @inner_control ||= @g.blocks.dig(@node.type, 'inputs')&.find { |p| p['name'] == @port.name.to_s }&.fetch('control', nil)

    def again(v)
      own = inner_control['inputs'].merge('value' => v)
      own = ranged({ 'min' => 0, 'max' => 100 }.merge(own)) if inner_control['type'] == 'slider'
      one(inner_control['type'], own)
      @text = "#{@label} is now in Entity Info"
      self
    end

    def publish(node)
      node.publish = true
      @ids << node.id
      @text = "#{node.title} is now in Entity Info"
      self
    end

    # Already driven by another node: publish that if it is a control, or let a drawing take over.
    def wired(wire)
      refs = Array(wire['from'])
      src = refs.size == 1 ? @g.fetch(Graph.split(refs[0]).first) : nil
      return publish(src) if src&.spec&.is_control
      return sketch(wire) if SKETCH[@port.type] && !SKETCH.value?(src&.type)

      from = src ? "'#{src.label || src.spec.name}'" : 'several nodes'
      raise CricketError, "#{name} already comes from #{from}. Expose an input there, or disconnect the wire first"
    end

    def sketch(present)
      link(add(SKETCH[@port.type], @port.name, { 'fallback' => present }, publish: false))
      what = @port.type == :curve ? 'lines' : 'guide points'
      @text = "Double-click the component in SketchUp and draw your own #{what}. " +
              (present.nil? || present == [] ? 'Until then this input is empty' : 'Until then the present ones are used')
      self
    end

    def control(v)
      case @port.type
      when :bool then one('toggle', 'value' => v == true)
      when :number, :int, :any, :text, :color then value(v)
      when :point, :vector, :plane then place(v)
      when :curve then sketch(v)
      else raise CricketError, "#{name} takes a shape, so it has to come from another node"
      end
      @text ||= "#{@label} is now in Entity Info"
    end

    def value(v)
      if @port.options then one('choice', 'options' => @port.options, 'value' => (v || @port.options.first).to_s)
      elsif @port.type == :color then one('colour', 'value' => v.is_a?(String) ? v : '#c8a26a')
      elsif v.is_a?(String) || @port.type == :text then one('text', 'value' => v.to_s)
      elsif [true, false].include?(v) then one('toggle', 'value' => v)
      elsif v.nil? || v.is_a?(Numeric) then one('slider', slider(v || 0, @ask ? (@ask[2] == '°' ? 'angle' : @ask[0].downcase) : @port.name.to_s))
      else raise CricketError, "#{name} holds a list. Wire a node into it, or expose the inputs that make the list"
      end
    end

    def one(type, inputs) = link(add(type, @port.name, inputs))

    # Three sliders into a point or a vector. A plane keeps the way it faces.
    def place(v)
      frame = v.is_a?(Hash) ? v : {}
      v = frame['origin'] if v.is_a?(Hash)
      return sketch(v) if v.is_a?(Array) && (v.empty? || v[0].is_a?(Array))

      v = [0, 0, v] if v.is_a?(Numeric)
      v = (Array(v) + [0, 0, 0]).first(3).map { |c| c.is_a?(Numeric) ? c : raise(CricketError, "#{name} does not hold plain numbers") }
      unit = @port.type == :vector && v.all? { |c| c.abs <= 1 }
      at = %w[x y z].zip(v).to_h do |axis, c|
        s = if unit then { 'value' => c, 'min' => -1, 'max' => 1, 'step' => 0.05 }
            elsif c.zero? then { 'value' => c, 'min' => -5000, 'max' => 5000, 'step' => 10, 'unit' => 'mm' }
            else slider(c, axis)
            end
        [axis, { 'from' => add('slider', "#{@port.name}_#{axis}", ranged(s), label: "#{@label} #{axis.upcase}") }]
      end
      id = add(@port.type == :vector ? 'vector' : 'point', @port.name, at, publish: false)
      id = add('plane', "#{@port.name}_plane", frame.except('origin').slice('normal', 'x_axis').merge('origin' => { 'from' => id }), publish: false) if frame.keys.size > 1
      link(id)
    end

    def slider(v, word)
      whole = @port.type == :int || v == v.round
      deg = word.match?(DEG)
      low, high = if deg then [v.negative? || v.zero? ? -360 : 0, 360]
                  elsif v.zero? then [word.match?(/offset|move|shift|x$|y$|z$/) ? -100 : 0, 100]
                  elsif v.abs < 1 then [v.negative? ? -1 : 0, 1]
                  else [v.negative? ? -nice(v.abs * 3) : 0, nice(v.abs * 3)]
                  end
      low = [low, @port.min].max if @port.min
      low = [low, 1].max if @port.type == :int && v.positive?
      high = [high, @port.max].min if @port.max
      low = [low, v].min
      high = [high, v].max
      s = { 'value' => v, 'min' => low, 'max' => high, 'step' => step(high - low, v, whole) }
      s['unit'] = deg ? 'deg' : 'mm' if deg || (@port.type == :number && word.match?(MM) && v.abs >= 5)
      ranged(s)
    end

    # The limits somebody asks for, widened if the present value is outside them.
    def ranged(s)
      s = s.merge(@range)
      s.merge('min' => [s['min'], s['value']].min, 'max' => [s['max'], s['value']].max)
    end

    def nice(x)
      p = 10**Math.log10(x).floor
      [1, 2, 3, 5, 10].find { |k| k * p >= x * 0.999 } * p
    end

    # About a hundred steps or more, and the present value must be on one of them.
    def step(range, v, whole)
      return [1000, 500, 100, 50, 10, 5, 1].find { |s| range / s >= 100 && (v % s).zero? } || 1 if whole && (range >= 10 || @port.type == :int)

      places = [v.to_s[/\.(\d+)\z/, 1].to_s.sub(/\A0\z/, '').size, 4].min
      [range >= 10 ? 0.1 : 0.01, 10.0**-places].min
    end

    def add(type, word, inputs, label: @label, publish: true)
      base = "#{@node.id}_#{word}"
      id = base
      n = 1
      id = "#{base}_#{n += 1}" while @g[id]
      @g.add('id' => id, 'type' => type, 'label' => label, 'publish' => publish, 'inputs' => inputs.compact)
      @ids << id
      id
    end

    def link(id) = @g.set_inputs(@node, @port.name.to_s => { 'from' => id })
  end
end
