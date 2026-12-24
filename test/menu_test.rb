# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../cricket/engine'

class MenuTest < Minitest::Test
  include Cricket

  def test_every_node_has_one_place_in_its_own_category
    placed = Menu::LAYOUT.flat_map { |c, groups| groups.values.flatten.map { |id| [id, c] } }
    assert_empty placed.map(&:first).tally.select { |_, n| n > 1 }.keys, 'listed twice'
    here = Registry.nodes.reject { |id, _| id.start_with?('t_') }
    assert_empty placed.map(&:first) - here.keys, 'listed, but there is no such node'
    assert_empty here.keys - placed.map(&:first), 'not in core/menu.rb yet'
    assert_empty(placed.reject { |id, c| here[id].category == c }.map { |id, c| "#{id}: listed in #{c}, says #{here[id].category}" })
    assert_equal Registry::CATEGORIES, Menu::LAYOUT.keys
  end

  def test_no_group_is_too_long_to_read
    long = Menu::LAYOUT.flat_map { |c, groups| groups.map { |t, ids| ["#{c}, #{t}", ids.size] } }.select { |_, n| n > 13 }
    assert_empty long
  end

  def test_names_are_unique
    assert_empty Registry.nodes.values.map(&:name).tally.select { |_, n| n > 1 }.keys
  end

  def test_every_node_has_an_icon
    text = File.read(File.expand_path('../cricket/ui/icons.js', __dir__), encoding: 'UTF-8')
    drawn = text.scan(/(?:^\s+|, )([a-z][a-z_0-9]*): '[^']*\|/).flatten
    ids = Menu::LAYOUT.values.flat_map { |groups| groups.values.flatten }
    assert_empty ids - drawn, 'no picture in ui/icons.js yet'
    assert_empty drawn - ids, 'a picture without a node'
  end

  def test_every_example_says_what_it_is
    files = Dir[File.expand_path('../cricket/examples/*.json', __dir__)]
    refute_empty files
    silent = files.select { |f| JSON.parse(File.read(f, encoding: 'UTF-8'))['doc'].to_s.strip.empty? }
    assert_empty silent.map { |f| File.basename(f) }, 'no "doc" yet'
  end

  def test_specs_come_in_the_order_of_the_menu
    specs = Registry.specs
    assert_equal Registry.nodes.size, specs.size
    assert_equal Registry::CATEGORIES & specs.map { |s| s[:category] }, specs.map { |s| s[:category] }.uniq
    assert(specs.all? { |s| s[:section] })
    assert_equal 'slider', specs[0][:id]
  end
end
