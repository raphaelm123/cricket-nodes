# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require_relative '../cricket/engine'
require_relative '../cricket/core/canvas_commands'

# Matching lists, the 2D slider, the push button, notes and things on a tag.
class BasicsTest < Minitest::Test
  include Cricket

  def run_nodes(*nodes) = Evaluator.new.run(Graph.load('name' => 't', 'nodes' => nodes.map { |id, type, inputs| { 'id' => id, 'type' => type, 'inputs' => inputs || {} } }))
  def out(type, inputs) = run_nodes(['n', type, inputs]).then { |r| assert_empty(r.errors); r.values['n'] }

  def test_lists_are_matched_in_three_ways
    lists = { 'a' => [1, 2, 3], 'b' => [5, 6] }
    assert_equal [5, 6, 6], out('match_lists', lists)[:b]
    assert_equal [5, 6, 5], out('match_lists', lists.merge('way' => 'start again'))[:b]
    assert_equal [1, 2], out('match_lists', lists.merge('way' => 'shortest'))[:a]
  end

  def test_a_single_value_and_rows_are_matched
    v = out('match_lists', 'a' => [1, 2, 3], 'c' => 7)
    assert_equal [7, 7, 7], v[:c]
    v = out('match_lists', 'a' => [[1, 2], [3], [4]], 'b' => [[9], [8]])
    assert_equal [[9], [8], [8]], v[:b]
  end

  def test_an_empty_list_warns_and_stays_empty
    r = run_nodes(['n', 'match_lists', { 'a' => [1, 2], 'b' => [] }])
    assert_match(/empty/, r.warnings['n'].to_s)
    assert_equal [1, 2], r.values['n'][:a]
  end

  def test_matched_lists_repair_the_error
    r = run_nodes(['a', 'series', { 'count' => 5 }], ['b', 'series', { 'count' => 3 }], ['c', 'add', { 'a' => '@a', 'b' => '@b' }])
    assert_match(/\AThe lists have different lengths: A has 5, B has 3/, r.errors['c'])
    r = run_nodes(['a', 'series', { 'count' => 5 }], ['b', 'series', { 'count' => 3 }], ['m', 'match_lists', { 'a' => '@a', 'b' => '@b' }], ['c', 'add', { 'a' => '@m.a', 'b' => '@m.b' }])
    assert_empty r.errors
    assert_equal 5, r.values['c'][:result].size
  end

  def test_the_two_d_slider_stays_inside_its_square
    v = out('slider_2d', 'value' => [150, -20])
    assert_equal [100, 0], v.values_at(:x, :y)
    assert_equal [100, 0, 0], v[:point].to_a
    assert_equal [5, 80], out('slider_2d', 'value' => [5, 80], 'y_min' => 100, 'y_max' => 0).values_at(:x, :y)
    assert_match(/two numbers/, run_nodes(['n', 'slider_2d', { 'value' => [1] }]).errors['n'])
  end

  def test_the_two_d_slider_reads_what_people_type
    assert_equal [500, 7.5], Pad.read('500, 7.5')
    assert_equal [1, 2], Pad.read('1;2')
    assert_nil Pad.read('1, two')
    assert_nil Pad.read('')
    assert_equal '500, 7.5', Pad.text([500, 7.5])
  end

  def test_the_button_counts_and_starts_over
    assert_equal({ count: 7, even: false }, out('button', 'value' => 7))
    assert_equal 1, out('button', 'value' => 7, 'start_over' => 3)[:count]
  end

  def test_a_note_does_nothing
    r = run_nodes(['n', 'note', { 'text' => 'Hello' }], ['b', 'box', {}])
    assert_empty r.errors
    assert_empty r.values['n']
  end

  def test_things_on_a_tag_ask_for_a_tag_first
    assert_match(/Choose a tag/, run_nodes(['n', 'tagged_geometry', {}]).errors['n'])
    assert_match(/inside SketchUp/, run_nodes(['n', 'tagged_geometry', { 'tag' => 'Posts' }]).errors['n'])
    r = run_nodes(['n', 'tagged_geometry', { 'tag' => 'Posts', 'link' => { 'ids' => [] } }])
    assert_match(/'Posts'/, r.warnings['n'].to_s)
    assert_equal [], r.values['n'][:meshes]
  end

  def test_texts_are_sorted_from_a_to_z_with_numbers_in_order
    assert_equal %w[A3 b p2 P10], out('sort_by', 'list' => %w[P10 p2 A3 b])[:list]
    assert_equal %w[P10 p2 b A3], out('sort_by', 'list' => %w[P10 p2 A3 b], 'descending' => true)[:list]
    assert_equal [3, 1, 2], out('sort_by', 'list' => [1, 2, 3], 'keys' => [2, 2, 1])[:list]
    assert_equal [2, 10], out('sort_by', 'list' => %w[10 2]).then { |v| v[:list].map(&:to_i) }
  end
end
