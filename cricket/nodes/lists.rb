# frozen_string_literal: true

# Lists: choosing, ordering and regrouping values. Unless a node says otherwise it works on
# one list; given a list of lists it does each inner list on its own.
module Cricket
  # The sentence every plain list node ends its description with.
  EACH_ROW = ' Given a list of lists, it works on each inner list separately.'

  node 'item', 'List item', category: 'Lists', keywords: %w[index get pick element nth],
       doc: "Takes one item by position; 0 is the first and -1 the last. A list of positions gives a list of items.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :index, :int, default: 0
    input :wrap, :bool, default: true, doc: 'Positions past the end start again from the beginning'
    output :item, :any
    compute do |i|
      n = i[:list].size
      raise CricketError, 'The list is empty' if n.zero?

      k = i[:index]
      raise CricketError, "There is no item #{k}: the list has #{n}, counted from 0" if !i[:wrap] && (k >= n || k < -n)

      i[:list][k % n]
    end
  end

  node 'row', 'Row of a grid', category: 'Lists', keywords: %w[branch inner list nested index],
       doc: 'Takes one whole inner list out of a list of lists. 0 is the first and -1 the last.' do
    input :grid, :any, access: :tree
    input :index, :int, default: 0
    input :wrap, :bool, default: true
    output :row, :any, access: :list
    compute do |i|
      g = i[:grid]
      g = [g] unless g.is_a?(Array) && g.any?(Array)
      k = i[:index]
      raise CricketError, "There is no row #{k}: the grid has #{g.size}, counted from 0" if !i[:wrap] && (k >= g.size || k < -g.size)

      r = g[k % g.size]
      r.is_a?(Array) ? r : [r]
    end
  end

  node 'pick', 'Pick', category: 'Lists', keywords: %w[choice option select variant switch dropdown],
       doc: 'Passes on one of its inputs whole, untouched: Index 0 gives a, 1 gives b, and so on. Connect the Index of a ' \
            'Choice node to switch between designs.' do
    input :index, :int, default: 0
    %i[a b c d e f].each { |k| input k, :any, access: :tree, required: false }
    output :result, :any
    compute do |i|
      k = %i[a b c d e f][i[:index]] if i[:index].between?(0, 5)
      raise CricketError, "Index #{i[:index]} is outside 0 to 5" unless k
      raise CricketError, "Nothing is connected to #{k}" if i[k].nil?

      i[k]
    end
  end

  node 'length', 'List length', category: 'Lists', keywords: %w[count size number how many],
       doc: "How many items a list has.#{EACH_ROW}" do
    input :list, :any, access: :list
    output :count, :int
    compute { |i| i[:list].size }
  end

  node 'reverse', 'Reverse list', category: 'Lists', keywords: %w[flip backwards order],
       doc: "Turns the order of a list round.#{EACH_ROW}" do
    input :list, :any, access: :list
    output :list, :any, access: :list
    compute { |i| i[:list].reverse }
  end

  node 'sort_by', 'Sort', category: 'Lists', keywords: %w[order arrange rank keys],
       doc: "Sorts a list from low to high by a matching list of numbers or texts. Without keys the values themselves are sorted. Texts are sorted from A to Z, with 2 before 10. " \
            "Order has the old position of each item.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :keys, :any, access: :list, default: [], doc: 'One number or text for each item'
    input :descending, :bool, default: false, doc: 'High to low, or Z to A'
    output :list, :any, access: :list
    output :order, :int, access: :list
    compute do |i|
      l = i[:list]
      keys = i[:keys].empty? ? l : i[:keys]
      raise CricketError, "There are #{l.size} items but #{keys.size} keys" if keys.size != l.size

      words = keys.any?(String) && keys.any? { |v| v.is_a?(String) && Float(v, exception: false).nil? }
      keys = keys.map { |v| words ? Coerce.text(v).downcase.scan(/\d+|\D+/).map { |s| s.match?(/\d/) ? [0, s.to_i, ''] : [1, 0, s] } : Coerce.number(v) }
      s = i[:descending] ? -1 : 1
      o = (0...l.size).sort { |a, b| (c = (keys[a] <=> keys[b]) * s).zero? ? a <=> b : c }
      { list: o.map { |k| l[k] }, order: o }
    end
  end

  node 'shift', 'Shift list', category: 'Lists', keywords: %w[rotate offset cycle neighbour next],
       doc: "Moves a list along by Offset, so item 1 comes first when Offset is 1. With Wrap the items that fall off " \
            "come back at the other end.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :offset, :int, default: 1
    input :wrap, :bool, default: true
    output :list, :any, access: :list
    compute do |i|
      l = i[:list]
      o = i[:offset]
      next [] if l.empty?
      next l.rotate(o % l.size) if i[:wrap]
      next [] if o.abs >= l.size

      o >= 0 ? l.drop(o) : l.take([l.size + o, 0].max)
    end
  end

  node 'split_every', 'Split into groups', category: 'Lists', keywords: %w[partition chunk group grid rows size],
       doc: "Cuts a list into groups of Size, giving a list of lists. The last group may be shorter.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :size, :int, default: 2, min: 1
    input :drop_rest, :bool, default: false, doc: 'Leave out a last group that is too short'
    output :groups, :any, access: :grid
    compute do |i|
      g = i[:list].each_slice([i[:size], i[:list].size + 1].min).to_a
      g.pop if i[:drop_rest] && g.any? && g.last.size < i[:size]
      g
    end
  end

  node 'flatten', 'Flatten', category: 'Lists', keywords: %w[tree simple single list unnest],
       doc: 'Turns nested lists into one plain list, row after row.' do
    input :list, :any, access: :tree
    input :levels, :int, default: 0, min: 0, max: 100, doc: 'How many levels to remove. 0 removes them all'
    output :list, :any, access: :list
    compute do |i|
      l = i[:list].is_a?(Array) ? i[:list] : [i[:list]]
      (i[:levels].zero? ? l.flatten : l.flatten(i[:levels])).compact
    end
  end

  node 'wrap', 'Wrap items', category: 'Lists', keywords: %w[graft nest tree own list],
       doc: 'Puts every item into a list of its own, so the next node handles each one separately (also known as graft).' do
    input :list, :any, access: :tree
    output :list, :any, access: :grid
    compute do |i|
      f = ->(v) { v.is_a?(Array) ? v.map(&f) : [v] }
      f.(i[:list])
    end
  end

  node 'merge', 'Merge', category: 'Lists', keywords: %w[join combine append concatenate add],
       doc: 'Puts lists one after the other: first everything from a, then b and so on. Lists of lists keep their rows.' do
    %i[a b c d e f].each { |k| input k, :any, access: :tree, required: false }
    output :list, :any, access: :list
    compute { |i| %i[a b c d e f].flat_map { |k| v = i[k]; v.nil? ? [] : (v.is_a?(Array) ? v : [v]) } }
  end

  node 'stack_lists', 'Stack lists', category: 'Lists', keywords: %w[grid rows nest zip loft combine],
       doc: 'Makes a grid in which each connected input is one row.' do
    %i[a b c d e f].each { |k| input k, :any, access: :tree, required: false }
    output :grid, :any, access: :grid
    compute { |i| %i[a b c d e f].filter_map { |k| v = i[k]; v.nil? ? nil : (v.is_a?(Array) ? v : [v]) } }
  end

  node 'match_lists', 'Match lists', category: 'Lists', keywords: ['longest list', 'shortest list', 'data matching', 'same length', 'different lengths', 'pad', 'equal', 'cross reference'],
       doc: 'Makes lists of different lengths equally long, so that other nodes can use them together. Given lists of lists, it matches the number of rows.' do
    LETTERS = %i[a b c d e f].freeze
    LETTERS.each { |k| input k, :any, access: :tree, required: false }
    input :way, :text, default: 'repeat the last', options: ['repeat the last', 'start again', 'shortest'],
                       doc: 'repeat the last: 1 2 3 3 3. start again: 1 2 3 1 2. shortest: every list as long as the shortest one'
    LETTERS.each { |k| output k, :any, access: :list }
    compute do |i, ctx|
      lists = LETTERS.to_h { |k| [k, i[k]] }.compact.transform_values { |v| v.is_a?(Array) ? v : [v] }
      raise CricketError, 'Connect at least one list' if lists.empty?

      empty = lists.select { |_, v| v.empty? }.keys
      full = lists.values.reject(&:empty?)
      ctx.warn("#{empty.join(', ')}: this list is empty, so there is nothing to repeat") if empty.any? && full.any? && i[:way] != 'shortest'
      n = i[:way] == 'shortest' ? lists.values.map(&:size).min : full.map(&:size).max.to_i
      lists.transform_values do |v|
        next v if v.empty? || v.size == n

        Array.new(n) { |k| i[:way] == 'start again' ? v[k % v.size] : v[[k, v.size - 1].min] }
      end
    end
  end

  node 'repeat', 'Repeat', category: 'Lists', keywords: %w[duplicate copy fill times],
       doc: "Repeats a value or a whole list Count times, as one list.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :count, :int, default: 2, min: 0
    input :order, :text, default: 'whole list', options: ['whole list', 'each item'], doc: 'a b a b, or a a b b'
    output :list, :any, access: :list
    compute { |i| i[:order] == 'each item' ? i[:list].flat_map { |v| Array.new(i[:count], v) } : i[:list] * i[:count] }
  end

  node 'cull_pattern', 'Thin out by pattern', category: 'Lists', keywords: %w[cull remove skip alternate pattern],
       doc: "Keeps or drops items following a pattern of true and false that repeats along the list.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :pattern, :bool, access: :list, default: [true, false]
    output :kept, :any, access: :list
    output :removed, :any, access: :list
    compute do |i|
      raise CricketError, 'The pattern is empty' if i[:pattern].empty?

      k, r = i[:list].each_with_index.partition { |_, n| i[:pattern][n % i[:pattern].size] }
      { kept: k.map(&:first), removed: r.map(&:first) }
    end
  end

  node 'filter', 'Filter', category: 'Lists', keywords: %w[keep select where cull dispatch condition],
       doc: "Splits a list in two using one true or false for each item.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :keep, :bool, access: :list
    output :kept, :any, access: :list
    output :removed, :any, access: :list
    compute do |i|
      keep = Values.fit(i[:keep], i[:list].size, 'Keep')
      k, r = i[:list].each_with_index.partition { |_, n| keep[n] }
      { kept: k.map(&:first), removed: r.map(&:first) }
    end
  end

  node 'sublist', 'Part of a list', category: 'Lists', keywords: %w[slice range subset section],
       doc: "Takes Count items from position Start. A negative Start counts from the end; Count 0 takes all the rest.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :start, :int, default: 0
    input :count, :int, default: 0, min: 0
    output :list, :any, access: :list
    output :rest, :any, access: :list
    compute do |i|
      l = i[:list]
      s = (i[:start].negative? ? l.size + i[:start] : i[:start]).clamp(0, l.size)
      n = i[:count].zero? ? l.size : i[:count]
      { list: l[s, n], rest: l[0, s] + (l[s + n..] || []) }
    end
  end

  node 'first_last', 'First and last', category: 'Lists', keywords: %w[ends start end],
       doc: "The first item, the last item, and everything between them.#{EACH_ROW}" do
    input :list, :any, access: :list
    output :first, :any
    output :last, :any
    output :middle, :any, access: :list
    compute do |i|
      raise CricketError, 'The list is empty' if i[:list].empty?

      { first: i[:list].first, last: i[:list].last, middle: i[:list][1...-1] || [] }
    end
  end

  node 'transpose', 'Swap rows and columns', category: 'Lists', keywords: %w[flip matrix grid columns zip],
       doc: 'Turns a grid on its side: the first items of all rows become the first row. Rows may differ in length.' do
    input :grid, :any, access: :grid
    output :grid, :any, access: :grid
    compute do |i|
      g = i[:grid].map { |r| r.is_a?(Array) ? r : [r] }
      Array.new(g.map(&:size).max || 0) { |c| g.filter_map { |r| r[c] if c < r.size } }
    end
  end

  node 'cross', 'All pairs', category: 'Lists', keywords: %w[cross reference combinations product every grid],
       doc: 'Pairs every item of a with every item of b. Both results are grids of the same shape: one row for each a, ' \
            'one column for each b.' do
    input :a, :any, access: :list
    input :b, :any, access: :list
    output :a, :any, access: :grid
    output :b, :any, access: :grid
    compute { |i| { a: i[:a].map { |v| Array.new(i[:b].size, v) }, b: i[:a].map { i[:b].dup } } }
  end

  node 'pairs', 'Neighbouring pairs', category: 'Lists', keywords: %w[consecutive next adjacent segments links],
       doc: "Gives each item (a) with the one after it (b). Closed also pairs the last with the first.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :closed, :bool, default: false
    output :a, :any, access: :list
    output :b, :any, access: :list
    compute do |i|
      l = i[:list]
      next { a: [], b: [] } if l.size < 2

      i[:closed] ? { a: l, b: l.rotate(1) } : { a: l[0...-1], b: l[1..] }
    end
  end

  node 'every_nth', 'Every nth item', category: 'Lists', keywords: %w[cull skip step nth interval],
       doc: "Takes every nth item, beginning at Start. The others come out as Rest.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :n, :int, default: 2, min: 1
    input :start, :int, default: 0, min: 0
    output :picked, :any, access: :list
    output :rest, :any, access: :list
    compute do |i|
      k, r = i[:list].each_with_index.partition { |_, n| n >= i[:start] && ((n - i[:start]) % i[:n]).zero? }
      { picked: k.map(&:first), rest: r.map(&:first) }
    end
  end

  node 'weave', 'Weave', category: 'Lists', keywords: %w[interleave zip alternate mix],
       doc: 'Mixes lists by taking one item from each in turn: a, b, c, d, a, b... Shorter lists simply run out.' do
    input :a, :any, access: :list
    input :b, :any, access: :list
    input :c, :any, access: :list, default: []
    input :d, :any, access: :list, default: []
    output :list, :any, access: :list
    compute do |i|
      ls = %i[a b c d].map { |k| i[k] }
      Array.new(ls.map(&:size).max) { |n| ls.filter_map { |l| [l[n]] if n < l.size } }.flatten(2)
    end
  end

  node 'random_pick', 'Random pick', category: 'Lists', keywords: %w[sample choose reduce subset chance],
       doc: "Picks Count random items, none of them twice, keeping the order of the list.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :count, :int, default: 1, min: 0
    input :seed, :int, default: 1
    output :picked, :any, access: :list
    output :rest, :any, access: :list
    compute do |i|
      l = i[:list]
      hit = Rng.new(i[:seed]).shuffle((0...l.size).to_a).first(i[:count]).to_h { |k| [k, true] }
      k, r = l.each_with_index.partition { |_, n| hit[n] }
      { picked: k.map(&:first), rest: r.map(&:first) }
    end
  end

  node 'shuffle', 'Shuffle', category: 'Lists', keywords: %w[random order jitter mix],
       doc: "Puts a list in random order. The same seed gives the same order.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :seed, :int, default: 1
    output :list, :any, access: :list
    compute { |i| Rng.new(i[:seed]).shuffle(i[:list]) }
  end

  node 'unique', 'Remove repeats', category: 'Lists', keywords: %w[duplicates distinct cull same],
       doc: "Keeps the first of any values that are the same, or closer together than Tolerance.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :tolerance, :number, default: 0.01, min: 0
    output :list, :any, access: :list
    output :index, :int, access: :list, doc: 'Where the kept items were in the list'
    compute do |i|
      tol = [i[:tolerance], 1e-9].max
      seen = {}
      near = PointHash.new(tol)
      keep = i[:list].each_index.select do |k|
        v = i[:list][k]
        p = v.is_a?(V3) ? v : (v.is_a?(Numeric) ? V3.new(v, 0, 0) : nil)
        if p
          next false if near.near(p, tol)

          near.add(p, true)
          true
        else
          seen.key?(v) ? false : (seen[v] = true)
        end
      end
      { list: keep.map { |k| i[:list][k] }, index: keep }
    end
  end

  node 'dispatch', 'Sort into bins', category: 'Lists', keywords: %w[split bins route index group type],
       doc: "Sends each item to the output with its number: index 0 goes to a, 1 to b, up to 5 to f.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :index, :int, access: :list, doc: 'One number from 0 to 5 for each item'
    %i[a b c d e f].each { |k| output k, :any, access: :list }
    compute do |i|
      idx = Values.fit(i[:index], i[:list].size, 'Index')
      bins = Array.new(6) { [] }
      i[:list].each_with_index do |v, n|
        raise CricketError, "Index #{idx[n]} is outside 0 to 5" unless idx[n].between?(0, 5)

        bins[idx[n]] << v
      end
      %i[a b c d e f].zip(bins).to_h
    end
  end

  node 'replace_item', 'Replace item', category: 'Lists', keywords: %w[set change index swap],
       doc: "Swaps the item at Index for another value.#{EACH_ROW}" do
    input :list, :any, access: :list
    input :index, :int, default: 0
    input :value, :any
    output :list, :any, access: :list
    compute do |i|
      n = i[:list].size
      raise CricketError, 'The list is empty' if n.zero?

      out = i[:list].dup
      out[i[:index] % n] = i[:value]
      out
    end
  end

  node 'list_index', 'Position in list', category: 'Lists', keywords: %w[count number fraction gradient enumerate],
       doc: "The position of every item, as 0, 1, 2... and as a fraction from 0 (first) to 1 (last). Handy for gradual " \
            "changes along a list.#{EACH_ROW}" do
    input :list, :any, access: :list
    output :index, :int, access: :list
    output :fraction, :number, access: :list
    compute do |i|
      n = i[:list].size
      { index: (0...n).to_a, fraction: Array.new(n) { |k| n < 2 ? 0.0 : k / (n - 1).to_f } }
    end
  end

  node 'grid_index', 'Position in grid', category: 'Lists', keywords: %w[row column uv checkerboard fraction],
       doc: 'The row and column number of every item in a grid, and the same as fractions from 0 to 1 (u across, v up). ' \
            'All results have the shape of the grid. (row + column) % 2 makes a chequerboard.' do
    input :grid, :any, access: :grid
    output :row, :int, access: :grid
    output :column, :int, access: :grid
    output :u, :number, access: :grid
    output :v, :number, access: :grid
    compute do |i|
      g = i[:grid].map { |r| r.is_a?(Array) ? r : [r] }
      f = ->(k, n) { n < 2 ? 0.0 : k / (n - 1).to_f }
      { row: g.each_with_index.map { |r, y| Array.new(r.size, y) },
        column: g.map { |r| (0...r.size).to_a },
        u: g.map { |r| Array.new(r.size) { |x| f.(x, r.size) } },
        v: g.each_with_index.map { |r, y| Array.new(r.size, f.(y, g.size)) } }
    end
  end

  node 'panel', 'Panel', category: 'Lists', keywords: %w[show data values text debug inspect print look watch],
       doc: 'Shows on the canvas what comes through a wire, value by value, and passes it on unchanged. Put it anywhere to see what a recipe does.' do
    input :value, :any, access: :tree, label: 'Value'
    output :value, :any, access: :tree, label: 'Value'
    compute { |i| { value: i[:value] } }
  end
end
