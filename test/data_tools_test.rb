# frozen_string_literal: true

require_relative 'solid_helper'

# Grouping by a key, cleaning a list and looking things up in a table, each against a slow and simple calculation.
class DataToolsTest < Minitest::Test
  include SolidHelper

  def refused(like, &) = assert_match(like, assert_raises(CricketError, &).message)

  # Through a real recipe, so that gaps and wires count too.
  def recipe(*nodes)
    r = Evaluator.new.run(Graph.load(JSON.parse(JSON.generate(nodes: nodes))))
    assert_empty r.errors
    r
  end

  # ---- group by key ------------------------------------------------------------------

  def test_group_against_a_plain_loop
    rnd = Random.new(4)
    pools = [%w[oak birch pine ash], [1, 2.5, 400, -3], [true, false], ['#ff0000', '#00ff00'], ['a', 1, true, 'A', '1']]
    60.times do |n|
      pool = pools[n % pools.size]
      keys = Array.new(rnd.rand(1..40)) { pool[rnd.rand(pool.size)] }
      list = Array.new(keys.size) { rnd.rand(1000) }
      want = []
      keys.each_with_index do |k, i|
        g = want.find { |x| x[0].eql?(k) } || want.push([k, [], []]).last
        g[1] << list[i]
        g[2] << i
      end
      out = node('group_by_key', list: list, keys: keys)
      assert_equal want.map { |g| g[0] }, out[:keys]
      assert_equal want.map { |g| g[1] }, out[:groups]
      assert_equal want.map { |g| g[2] }, out[:index]
      assert_equal want.map { |g| g[1].size }, out[:counts]
      sorted = node('group_by_key', list: list, keys: keys, sorted: true)
      assert_equal want.map { |g| g[2] }.sort, sorted[:index].sort, 'the same groups in another order'
      assert_equal pool.grep(Numeric).sort & keys, sorted[:keys] if pool.all?(Numeric)
    end
  end

  def test_the_same_shapes_come_out
    boxes = Array.new(5) { |k| Solids.box(Frame.new, 0, 10 + k, 0, 10, 0, 10) }
    out = node('group_by_key', list: boxes, keys: %w[a b a b a])
    [[0, 2, 4], [1, 3]].each_with_index { |ks, g| ks.each_with_index { |k, n| assert_same boxes[k], out[:groups][g][n] } }
  end

  def test_numbers_with_noise_are_one_key
    assert_equal [2, 1], node('group_by_key', list: [1, 2, 3], keys: [0.1 + 0.2, 0.3, 0.301])[:counts]
    big = 1_234_567.891 * 1000
    assert_equal [2], node('group_by_key', list: [1, 2], keys: [big, big + 1e-6])[:counts]
    assert_equal [2], node('group_by_key', list: [1, 2], keys: [0.0, -0.0])[:counts]
    assert_equal [2], node('group_by_key', list: [1, 2], keys: [5, 5.0])[:counts]
    # Article numbers are whole numbers: one more is another article.
    [1_234_567_890, 4_006_381_333_931, 10**17].each { |n| assert_equal [1, 1], node('group_by_key', list: [1, 2], keys: [n, n + 1])[:counts] }
    rnd = Random.new(9)
    true_keys = Array.new(300) { rnd.rand(20) }
    keys = true_keys.map { |k| (k * 137.31) + ((rnd.rand - 0.5) * 1e-11) }
    assert_equal true_keys.each_index.group_by { |i| true_keys[i] }.values, node('group_by_key', list: true_keys, keys: keys)[:index]
  end

  def test_group_order_and_kinds
    assert_equal ['M2', 'M10', 'x'], node('group_by_key', list: [1, 2, 3], keys: %w[x M10 M2], sorted: true)[:keys]
    assert_equal %w[9 10], node('group_by_key', list: [1, 2], keys: %w[10 9], sorted: true)[:keys]
    assert_equal [2, 'a', false, true], node('group_by_key', list: [1, 2, 3, 4], keys: [true, 'a', false, 2], sorted: true)[:keys]
    assert_equal [2], node('group_by_key', list: [1, 2], keys: %w[#FF00aa #ff00AA])[:counts], 'one colour'
    assert_equal [1, 1], node('group_by_key', list: [1, 2], keys: %w[Oak oak])[:counts]
  end

  def test_group_rows_gaps_and_wrong_sizes
    out = node('group_by_key', list: [[1, 2, 3], [4, 5, 6]], keys: %w[a b a])
    assert_equal [[[1, 3], [2]], [[4, 6], [5]]], out[:groups]
    assert_equal [%w[a b], %w[a b]], out[:keys]
    assert_equal [[[1, 2]], [[3], [4]]], node('group_by_key', list: [[1, 2], [3, 4]], keys: [%w[x x], %w[x y]])[:groups]
    assert_equal [[1, 2, 3]], node('group_by_key', list: [1, 2, 3], keys: 'all')[:groups]
    assert_equal({ groups: [], keys: [], counts: [], index: [] }, node('group_by_key', list: [], keys: []))
    # A gap does not push the others out of step.
    r = recipe({ id: 'k', type: 'text_to_number', inputs: { text: %w[7 none 7 8] } }, { id: 'g', type: 'group_by_key', inputs: { list: %w[a b c d], keys: '@k.number' } })
    assert_equal [%w[a c], %w[d]], r.values['g'][:groups]
    assert_equal [[0, 2], [3]], r.values['g'][:index]
    assert_match(/1 of 4 items has no key/, r.warnings['g'].join)
    refused(/Keys has 2 values, but 3 are needed/) { node('group_by_key', list: [1, 2, 3], keys: [1, 2]) }
    refused(/different numbers of rows/) { node('group_by_key', list: [[1], [2]], keys: [[1], [2], [3]]) }
    refused(/not a point/) { node('group_by_key', list: [1], keys: [V3::O]) }
  end

  # ---- clean list --------------------------------------------------------------------

  def test_clean_against_a_plain_loop
    rnd = Random.new(2)
    pool = [nil, '', '  ', "\u00A0", 'a', 'b', 0, 0.0, 1, 1.0, 2.5, Float::NAN, Float::INFINITY, false, true]
    80.times do |n|
      list = Array.new(rnd.rand(1..30)) { pool[rnd.rand(pool.size)] }
      texts, zeros, repeats = [1, 2, 4].map { |b| (n & b).positive? }
      want = []
      list.each_with_index do |v, k|
        next if v.nil? || (v.is_a?(Float) && (v.nan? || v.infinite?))
        next if texts && v.is_a?(String) && v.delete(" \u00A0").empty?
        next if zeros && [0, 0.0].include?(v)
        next if repeats && want.any? { |j| list[j] == v }

        want << k
      end
      out = DataTools.keep(list, empty_text: texts, zeros: zeros, repeats: repeats)
      assert_equal want, out, list.inspect
    end
  end

  def test_clean_node
    r = recipe({ id: 'k', type: 'text_to_number', inputs: { text: ['7', 'x', '0', '7'] } }, { id: 'c', type: 'clean_list', inputs: { list: '@k.number' } },
               { id: 'z', type: 'clean_list', inputs: { list: '@k.number', zeros: true, repeats: true } })
    assert_equal({ list: [7, 0, 7], index: [0, 2, 3], removed: 1 }, r.values['c'])
    assert_equal({ list: [7], index: [0], removed: 3 }, r.values['z'])
    assert_equal({ list: [['a'], [], ['b']], index: [[0], [], [1]], removed: [1, 1, 1] }, node('clean_list', list: [['a', ''], [''], ['', 'b']]))
    assert_equal ['', 'a'], node('clean_list', list: ['', 'a'], empty_text: false)[:list]
    assert_equal [V3::X], node('clean_list', list: [V3::X, V3.new(1, -0.0, 0)], repeats: true)[:list]
    box = Solids.box(Frame.new, 0, 1, 0, 1, 0, 1)
    out = node('clean_list', list: [Mesh.new([], []), box, V3.new(Float::NAN, 0, 0), Curve.new([])])
    assert_same box, out[:list][0]
    assert_equal [1], out[:index]
  end

  # ---- looking up --------------------------------------------------------------------

  HEADS = %w[Name Price Stock].freeze
  ROWS = [['Oak', '12.50', '3'], ['Birch', '9', ''], ['oak ', '1', '5'], ['Pine', 'on request', '8']].freeze
  def look(find, **more) = node('table_lookup', rows: ROWS, headings: HEADS, find: find, value_column: 'price', **more)

  def test_look_up
    assert_equal({ text: '12.50', number: 12.5, row: 0, found: true }, look('Oak'))
    assert_equal({ text: %w[9 12.50], number: [9, 12.5], row: [1, 0], found: [true, true] }, look(%w[Birch Oak]))
    assert_equal [[9], [12.5, 9]], look([['Birch'], %w[Oak Birch]])[:number]
    assert_equal '3', look('Oak', value_column: '-1')[:text]
    assert_equal 'Birch', look(9, key_column: 'Price', value_column: 'Name')[:text]
    assert_equal({ text: 'on request', number: nil, row: 3, found: true }, look('Pine'))
    assert_equal({ text: '', number: nil, row: 1, found: true }, look('Birch', value_column: 'Stock'))
  end

  def test_a_missing_key
    refused(/There is no row for 'Elm' in the column 'Name'/) { look('Elm') }
    refused(/other capitals or spaces: set Match/) { look('BIRCH') }
    refused(/no row for an empty text/) { look('') }
    refused(/no column 'Colour'/) { look('Oak', value_column: 'Colour') }
    refused(/not a mesh/) { look(Solids.box(Frame.new, 0, 1, 0, 1, 0, 1)) }
    refused(/table is empty/) { node('table_lookup', rows: [], find: 'a') }
    assert_equal({ text: %w[5 9], number: [5, 9], row: [nil, 1], found: [false, true] }, look(%w[Elm Birch], otherwise: 5))
    assert_equal({ text: 'ask', number: nil, row: nil, found: false }, look('Elm', otherwise: 'ask'))
    # What else is in the table is not told: errors are also read by the assistant.
    e = assert_raises(CricketError) { look('Elm') }.message
    ROWS.flatten.reject { |c| c.size < 3 }.each { |c| refute_includes e, c }
  end

  def test_a_key_that_is_there_twice
    out = look('OAK', match: 'ignoring capitals and spaces')
    assert_equal 12.5, out[:number]
    assert_match(/2 rows fit 'OAK': 0, 2. The first is used/, @warnings.join)
    look('Oak')
    assert_empty @warnings
  end

  def test_texts_and_numbers_as_keys
    rows = [['007', 'a'], ['7', 'b'], ['1.250,5', 'c'], ['0.123456789', 'd'], ['12 mm', 'e']]
    of = ->(find, **more) { node('table_lookup', rows: rows, find: find, otherwise: '-', **more)[:text] }
    assert_equal 'b', of.('7'), 'a text only fits the same text'
    assert_equal 'a', of.(7), 'a number fits every way of writing it'
    assert_equal 'c', of.(1250.5)
    assert_equal 'd', of.(0.123456789)
    assert_equal '-', of.(0.1235)
    assert_equal '-', of.(12), 'a unit is not dropped in silence'
    # Rows made by other nodes hold real numbers.
    assert_equal 'x', node('table_lookup', rows: [[400, 'x'], [500, 'y']], find: '400')[:text]
    assert_equal 'y', node('table_lookup', rows: [[0.1 + 0.2, 'y']], find: 0.3)[:text]
  end

  def test_nearest_below_against_a_plain_loop
    rnd = Random.new(6)
    40.times do
      steps = Array.new(rnd.rand(1..12)) { (rnd.rand * 100).round(1) }.uniq
      rows = steps.map { |s| [s.to_s, (s * 2).to_s] }
      keys = Array.new(20) { (rnd.rand * 120).round(1) } + steps
      out = node('table_lookup', rows: rows, find: keys, match: 'nearest below', otherwise: -1)
      want = keys.map { |k| steps.select { |s| s <= k }.max }
      assert_equal want.map { |s| s ? steps.index(s) : nil }, out[:row]
      assert_equal want.map { |s| !s.nil? }, out[:found]
      want.zip(out[:number]) { |s, n| assert_in_delta s ? s * 2 : -1, n, 1e-9 }
    end
  end

  def test_nearest_below_in_words
    rows = [['100 pcs', '3'], ['1', '5'], ['10', '4'], ['many', '2']]
    of = ->(find, **more) { node('table_lookup', rows: rows, headings: %w[From Price], find: find, match: 'nearest below', **more) }
    assert_equal [5, 4, 4, 3], of.([1, 10, '99 pcs', 1e6])[:number]
    assert_match(/1 of 4 cells in the column 'From' is not a number and is skipped/, @warnings.join)
    assert_equal 4, of.(10 - 1e-13)[:number]
    refused(/0.5 is below the lowest number in the column 'From'/) { of.(0.5) }
    refused(/'some' is not one/) { of.('some') }
    refused(/has no numbers/) { node('table_lookup', rows: [%w[a b]], find: 1, match: 'nearest below') }
  end

  def test_with_the_table_node
    r = recipe({ id: 't', type: 'table_file', inputs: { data: { rows: [%w[Name Price], ['Oak', 12.5], ['Pine', 7]] } } },
               { id: 'l', type: 'table_lookup', inputs: { rows: '@t.rows', headings: '@t.headings', find: ['Pine', 'Oak'], value_column: 'Price' } })
    assert_equal [7, 12.5], r.values['l'][:number]
  end

  def test_large_tables_stay_quick
    rows = Array.new(10_000) { |k| ["part #{k}", k.to_s] }
    keys = Array.new(20_000) { |k| "part #{(k * 7919) % 10_000}" }
    t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    out = node('table_lookup', rows: rows, find: keys)
    assert_equal Array.new(20_000) { |k| (k * 7919) % 10_000 }, out[:number]
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - t, :<, 10
  end
end
