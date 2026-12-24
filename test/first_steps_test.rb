# frozen_string_literal: true

require 'minitest/autorun'
require 'json'
require_relative '../cricket/engine'

# The guide for beginners: what it shows must be there and must work.
class FirstStepsTest < Minitest::Test
  DOCS = File.expand_path('../docs', __dir__)
  GUIDE = File.read(File.join(DOCS, 'FIRST_STEPS.md'), encoding: 'UTF-8')

  def fence(**values)
    d = JSON.parse(File.read(File.join(DOCS, 'first_steps/fence.json'), encoding: 'UTF-8'))
    d['nodes'].each { |n| n['inputs']['value'] = values[n['label'].to_sym] if n['type'] == 'slider' && values.key?(n['label'].to_sym) }
    Cricket::Evaluator.new.run(Cricket::Graph.load(d))
  end

  def test_the_fence_works_over_the_whole_range_of_its_sliders
    [{}, { Height: 500, Posts: 5 }, { Height: 2500, Posts: 120 }].each do |v|
      r = fence(**v)
      assert r.ok?, r.errors.inspect
      assert_equal %w[Posts Rail], r.parts.map(&:name).sort
    end
  end

  def test_pictures_and_links_exist
    links = GUIDE.scan(/\]\(([^)]+)\)/).flatten.reject { |l| l.start_with?('http') }
    assert_operator links.size, :>, 12
    links.each { |l| assert File.exist?(File.join(DOCS, l)), l }
  end

  def test_the_nodes_it_names_can_be_found
    names = Cricket::Registry.nodes.values.map { |s| s.name.downcase }
    ['box', 'output', 'wave line', 'divide curve', 'place copies', 'move', 'pipe', 'drawn curves'].each { |n| assert_includes names, n }
  end
end
