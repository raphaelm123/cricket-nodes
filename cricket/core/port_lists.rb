# frozen_string_literal: true

module Cricket
  # Switches on one input or output that change the shape of its list, without a node for it. In a recipe:
  #   "lists": { "in.points": ["flatten"], "out.mesh": ["reverse", "graft"] }
  module PortLists
    WAYS = %w[reverse simplify flatten graft].freeze # in the order in which they work

    module_function

    # Checked and tidied; nil when there is nothing. loose: what belongs to a port that is gone is left out.
    def read(raw, spec, id, loose: false)
      return if raw.nil?
      raise CricketError, "#{id}: lists must look like { \"in.points\": [\"flatten\"] }" unless raw.is_a?(Hash)

      out = raw.filter_map do |port, ways|
        side, name = port.to_s.split('.', 2)
        ports = { 'in' => spec.inputs, 'out' => spec.outputs }[side] or raise CricketError, "#{id}: '#{port}' must start with in. or out."
        next if loose && !ports.key?(name.to_s.to_sym)

        ports.key?(name.to_s.to_sym) or raise CricketError, "#{id} has no #{side}put '#{name}'"
        ways = Array(ways).map(&:to_s)
        odd = ways - WAYS
        raise CricketError, "#{id}: '#{odd[0]}' is not one of: #{WAYS.join(', ')}" if odd.any?

        ways -= ['graft'] if ways.include?('flatten')
        [port.to_s, WAYS & ways]
      end.to_h
      out.reject { |_, w| w.empty? }.sort.to_h.then { |h| h.empty? ? nil : h }
    end

    def apply(value, ways)
      return value if ways.nil? || value.nil?

      WAYS.each { |w| value = send(w, value) if ways.include?(w) }
      value
    end

    def list?(v) = v.is_a?(Array)

    # Every innermost list the other way round.
    def reverse(v)
      return v unless list?(v)

      v.any?(Array) ? v.map { |x| reverse(x) } : v.reverse
    end

    # Takes away levels that never hold more than one thing.
    def simplify(v)
      while list?(v) && v.any?(Array)
        if v.size == 1 then v = v[0]
        elsif v.all? { |x| list?(x) && x.size == 1 } then v = v.map(&:first)
        elsif v.all? { |x| x.nil? || list?(x) } && (w = v.map { |x| simplify(x) }) != v then v = w
        else break
        end
      end
      v
    end

    def flatten(v) = list?(v) ? v.flatten : v

    # Every item in a list of its own.
    def graft(v) = list?(v) ? v.map { |x| graft(x) } : [v]
  end
end
