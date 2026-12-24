# frozen_string_literal: true

require_relative 'lists' # for EACH_ROW

# Lists: putting items in and taking them out, and comparing two lists.
module Cricket
  # Finds a value again in a collection, also when numbers and points differ by a little.
  class Finder
    def initialize(tolerance)
      @tol = tolerance + 1e-9
      @same = {}
      @near = {}
    end

    def add(value, index)
      @same[key(value)] ||= index
      (@near[cell(value)] ||= []) << [value, index] if soft?(value)
    end

    # => index of the first equal value, else of the nearest within the tolerance, or nil
    def find(value)
      i = @same[key(value)]
      return i if i || !soft?(value)

      best = nil
      far = @tol
      around(cell(value)) do |c|
        @near[c]&.each do |v, k|
          d = v.is_a?(V3) ? v.distance(value) : (v - value).abs
          (far = d; best = k) if d < far || (d == far && (best.nil? || k < best))
        end
      end
      best
    end

    private

    def soft?(v) = v.is_a?(Numeric) || v.is_a?(V3)

    def key(v)
      case v
      when Numeric then v.to_f
      when Frame then [v.origin, v.x, v.y]
      else v
      end
    end

    def cell(v) = v.is_a?(V3) ? v.to_a.map { |x| (x / @tol).floor } : (v / @tol).floor

    def around(cell)
      return (-1..1).each { |a| yield cell + a } unless cell.is_a?(Array)

      x, y, z = cell
      (-1..1).each { |a| (-1..1).each { |b| (-1..1).each { |c| yield [x + a, y + b, z + c] } } }
    end
  end

  node 'insert_item', 'Insert item', category: 'Lists', keywords: %w[add put between index position list append prepend],
       doc: "Puts values into a list, each before the item that is at its position now. Give several values for one position, one value for several positions, or as many of both.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :values, :any, access: :list
    input :index, :int, access: :list, default: [0], label: 'Position',
                        doc: '0 puts it at the start and -1 before the last item. A position past the end, such as 9999, puts it at the end'
    output :list, :any, access: :list
    compute do |i|
      l = i[:list]
      at = i[:index]
      raise CricketError, 'Give at least one position' if at.empty?

      put = i[:values]
      next l if put.empty?

      at = Values.fit(at, put.size, 'Position') unless put.size == 1
      put = Values.fit(put, at.size, 'Values')
      new = Array.new(l.size + 1) { [] }
      at.zip(put) { |k, v| new[(k.negative? ? l.size + k : k).clamp(0, l.size)] << v }
      l.each_with_index.flat_map { |v, k| new[k] << v } + new.last
    end
  end

  node 'remove_item', 'Remove item', category: 'Lists', keywords: %w[delete cull index position take out list drop],
       doc: "Takes the items at one or several positions out of a list. All positions count in the list as it comes in.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :index, :int, access: :list, default: [0], label: 'Position', doc: '0 is the first and -1 the last'
    input :wrap, :bool, default: true, doc: 'Positions past the end start again from the beginning'
    output :list, :any, access: :list, doc: 'What is left'
    output :removed, :any, access: :list, doc: 'In the order of the list'
    compute do |i|
      n = i[:list].size
      raise CricketError, 'The list is empty' if n.zero?

      out = i[:index].to_h do |k|
        raise CricketError, "There is no item #{k}: the list has #{n}, counted from 0" if !i[:wrap] && (k >= n || k < -n)

        [k % n, true]
      end
      gone, left = i[:list].each_with_index.partition { |_, k| out[k] }
      { list: left.map(&:first), removed: gone.map(&:first) }
    end
  end

  node 'compare_lists', 'Compare lists', category: 'Lists', keywords: %w[set union intersection difference common shared member find index position search contains match],
       doc: "What two lists of numbers, texts or points have in common and what not; everything is given once. Also finds each item of A in B. The text \"12\" and the number 12 are different.#{EACH_ROW}" do
    input :a, :any, access: :list
    input :b, :any, access: :list
    input :tolerance, :number, default: 0.01, min: 0, doc: 'Numbers and points this close together count as equal'
    output :both, :any, access: :list, doc: 'In A and also in B'
    output :only_a, :any, access: :list, doc: 'In A, not in B'
    output :only_b, :any, access: :list, doc: 'In B, not in A'
    output :either, :any, access: :list, doc: 'All of A, then what only B has'
    output :position, :int, access: :list, doc: 'For each item of A its position in B, or a gap'
    output :found, :bool, access: :list, doc: 'For each item of A whether it is in B. Ready for Filter'
    compute do |i|
      once = lambda do |list|
        seen = Finder.new(i[:tolerance])
        list.each_with_index.select { |v, k| seen.find(v).nil? && (seen.add(v, k); true) }.map(&:first)
      end
      of = ->(list) { Finder.new(i[:tolerance]).tap { |f| list.each_with_index { |v, k| f.add(v, k) } } }
      in_a = of.(i[:a])
      in_b = of.(i[:b])
      a = once.(i[:a])
      only_b = once.(i[:b]).reject { |v| in_a.find(v) }
      both, only_a = a.partition { |v| in_b.find(v) }
      position = i[:a].map { |v| in_b.find(v) }
      { both: both, only_a: only_a, only_b: only_b, either: a + only_b, position: position, found: position.map { |k| !k.nil? } }
    end
  end
end
