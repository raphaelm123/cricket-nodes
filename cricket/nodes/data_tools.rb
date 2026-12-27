# frozen_string_literal: true

require_relative 'lists' # for EACH_ROW
require_relative 'text_tools' # for the decimal signs

# Lists: grouping by a key, looking up in a table and cleaning. The work is in geom/data_tools.rb.
module Cricket
  node 'group_by_key', 'Group by key', category: 'Lists', keywords: %w[group category class material name partition collect bucket tally count same sort by],
       doc: "Puts items with the same key together, as a list of lists: parts by material, holes by size. The text \"12\" and the number 12 are different keys.#{EACH_ROW}" do
    input :list, :any, access: :tree, doc: 'Anything, also shapes. They come out unchanged'
    input :keys, :any, access: :tree, doc: 'One text, number, colour or yes or no for each item. An item without a key is left out'
    input :sorted, :bool, default: false, doc: 'On: keys from low to high or A to Z. Off: in the order in which they first appear'
    output :groups, :any, access: :grid, doc: 'One list for each key'
    output :keys, :any, access: :list, doc: 'The key of each group'
    output :counts, :int, access: :list, doc: 'How many items each group has'
    output :index, :int, access: :grid, label: 'Positions', doc: 'Where the items were in the list, grouped in the same way'
    compute do |i, ctx|
      DataTools.by_row({ 'List' => i[:list], 'Keys' => i[:keys] }) do |list, keys|
        DataTools.group(list, Values.fit(keys, list.size, 'Keys'), i[:sorted], ctx)
      end
    end
  end

  node 'clean_list', 'Clean list', category: 'Lists', keywords: %w[remove empty gap null nil invalid nan blank zero missing compact tidy cull],
       doc: "Takes gaps and broken values out of a list, and empty texts, zeros or repeats if you like. Use Positions with List item to thin out a matching list in the same way.#{EACH_ROW}" do
    input :list, :any, access: :tree
    input :empty_text, :bool, default: true, label: 'Remove empty texts', doc: 'Also those with only spaces'
    input :zeros, :bool, default: false, label: 'Remove zeros'
    input :repeats, :bool, default: false, label: 'Remove repeats', doc: 'Keeps the first of equal values. For values that are only close together use the node Remove repeats'
    output :list, :any, access: :list
    output :index, :int, access: :list, label: 'Positions', doc: 'Where the kept items were in the list'
    output :removed, :int, doc: 'How many were taken out'
    compute do |i|
      DataTools.by_row({ 'List' => i[:list] }) do |list|
        keep = DataTools.keep(list, empty_text: i[:empty_text], zeros: i[:zeros], repeats: i[:repeats])
        { list: keep.map { |k| list[k] }, index: keep, removed: list.size - keep.size }
      end
    end
  end

  node 'table_lookup', 'Look up in a table', category: 'Lists', keywords: %w[vlookup xlookup hlookup find search match key value excel dictionary price break],
       doc: 'Finds a key in one column of a table and gives what another column has in that row, such as the price of a material. Wire in Rows and Headings of Table from a file.' do
    input :rows, :any, access: :grid
    input :headings, :text, access: :list, default: []
    input :find, :any, access: :tree, label: 'Look for', doc: 'One text or number, or many in any grouping'
    input :key_column, :text, default: '0', label: 'Look in column', doc: 'The heading, capitals do not matter; or the number of the column: 0 is the first and -1 the last'
    input :value_column, :text, default: '1', label: 'Take from column', doc: 'The heading or number of the column with the answer'
    input :match, :text, default: DataTools::Lookup::EXACT, options: DataTools::Lookup::WAYS,
                         doc: 'nearest below: the row with the highest number that is not above it, for prices that change from 10, 50 or 100 pieces'
    input :decimal, :text, default: 'point', options: TextTools::SIGNS.keys, label: 'Decimal sign',
                           doc: 'Only matters where both are possible: with point "1,250" is 1250, with comma it is 1.25'
    input :otherwise, :any, required: false, doc: 'Used where nothing is found. Without it a missing key is an error'
    output :text, :text
    output :number, :number, doc: 'The same as a number, or a gap'
    output :row, :int, doc: 'The number of the row, counted from 0, or a gap'
    output :found, :bool, doc: 'Ready for Filter'
    compute do |i, ctx|
      rows = i[:rows].map { |r| r.is_a?(Array) ? r : [r] }
      wide = [rows.map(&:size).max || 0, i[:headings].size].max
      raise CricketError, 'The table is empty' if wide.zero?

      spare = i[:otherwise]
      raise CricketError, "Otherwise must be a text or a number, not #{Coerce.describe(spare)}" unless [nil, true, false].include?(spare) || spare.is_a?(String) || spare.is_a?(Numeric)

      from, to = %i[key_column value_column].map { |c| TextTools.column(i[c], i[:headings], wide, ctx) }
      name = i[:headings][from].to_s.strip.then { |h| h.empty? ? from.to_s : "'#{h}'" }
      table = DataTools::Lookup.new(rows.map { |r| r[from].nil? ? '' : r[from] }, i[:match], i[:decimal], name, ctx)

      keys = [i[:find]].flatten
      hits = keys.uniq.to_h { |k| [k, k.nil? ? [] : table.rows(k)] }
      lost = hits.select { |k, at| at.empty? && !k.nil? }.keys
      raise CricketError, table.missing(lost) if lost.any? && spare.nil?

      twice = hits.select { |_, at| at.size > 1 }
      twice.first(3).each { |k, at| ctx.warn("#{at.size} rows fit #{DataTools::Lookup.say(k)}: #{at.first(4).join(', ')}#{' and more' if at.size > 4}. The first is used") }
      ctx.warn("The same goes for #{twice.size - 3} more") if twice.size > 3

      cell = hits.transform_values { |at| at.empty? ? spare : rows[at[0]][to] || '' }
      there = hits.select { |_, at| at.any? }.keys
      number = there.zip(TextTools.numbers(cell.values_at(*there), i[:decimal], ctx, quiet: true).map { |r| r&.number }).to_h
      number.default = spare.is_a?(Numeric) ? spare : (TextTools.number(spare, i[:decimal])&.number if spare.is_a?(String))
      put = ->(v, &b) { v.is_a?(Array) ? v.map { |x| put.(x, &b) } : (b.(v) unless v.nil?) }
      { text: put.(i[:find]) { |k| Coerce.text(cell[k]) }, number: put.(i[:find]) { |k| number[k] },
        row: put.(i[:find]) { |k| hits[k][0] }, found: put.(i[:find]) { |k| hits[k].any? } }
    end
  end
end
