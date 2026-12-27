# frozen_string_literal: true

module Cricket
  # How a slider looks in Entity Info: as a slider, or with "number_box": true as a box to type in.
  # SketchUp cannot show both for one value.
  module SliderInfo
    PLACES = 2 # SketchUp's box rounds whatever is typed to so many decimals
    FAR = 10_000_000.0 # 10 km, where a typed length ends. Without a maxValue SketchUp's box stops at 99.99 and shows wrong values

    module_function

    def get(node, key) = node.inputs.fetch(key, node.spec.inputs[key.to_sym].default)

    def asked?(node) = node.type == 'slider' && node.number_box ? true : false
    def box?(node) = asked?(node) && !fine?(node)
    def fine?(node) = %w[min max step].any? { |k| get(node, k).then { |v| (v - v.round(PLACES)).abs > 1e-9 } }

    # Why a slider that should be a box is not, or nil.
    def trouble(node)
      "SketchUp's box has two decimals. These steps are finer, so this stays a slider in Entity Info" if asked?(node) && fine?(node)
    end

    # A typed length may go past Max, and Max goes along, as on the canvas. Any other number stops there: with a zero too many
    # in the number of shelves, SketchUp would be busy for hours.
    def open?(node) = box?(node) && get(node, 'unit') == 'mm'

    def widen(node, value)
      return unless value.is_a?(Numeric) && open?(node)

      key = %w[min max].max_by { |k| get(node, k) }
      node.inputs[key] = value.ceil if value > get(node, key)
    end

    # Whether SketchUp gets its value as an Integer. In a box, something with a unit can always have decimals: a board can be
    # 17.5 mm thick, and a box for whole numbers drops the point without a word. A number of things stays whole.
    def whole?(node)
      return false if box?(node) && !get(node, 'unit').to_s.empty?

      %w[min max step].all? { |k| get(node, k).then { |v| v == v.round } }
    end

    def value(node) = get(node, 'value').then { |v| whole?(node) ? v.round : v.to_f }

    # As SketchUp's declare_params_and_ui wants it.
    def widget(node)
      unit = get(node, 'unit').to_s
      whole = whole?(node)
      box = box?(node)
      low, high = [get(node, 'min'), get(node, 'max')].then { |l| box ? l.minmax : l }.map { |v| whole ? v.to_i : v.to_f }
      w = { widgetType: box ? 'text' : 'slider', valueType: whole ? 'int' : 'float', label: unit.empty? ? node.title : "#{node.title} (#{unit})", minValue: low, maxValue: high }
      w[:maxValue] = [FAR, high].max if open?(node)
      step = get(node, 'step')
      w[:step] = whole ? [step.to_i, 1].max : step.to_f if step.positive? && !(box && whole) # a box for whole numbers has no step
      w
    end
  end
end
