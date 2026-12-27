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

  # Somebody places the Output first and connects it a moment later.
  def test_an_empty_output_hides_nothing
    d = JSON.parse(File.read(File.join(DOCS, 'first_steps/fence.json'), encoding: 'UTF-8'))
    shown = ->(nodes) { Cricket::Evaluator.new.run(Cricket::Graph.load(d.merge('nodes' => nodes))).parts.map(&:name).sort }
    empty = { 'id' => 'new', 'type' => 'output', 'inputs' => { 'name' => 'New' } }
    loose = d['nodes'].reject { |n| n['type'] == 'output' }
    assert_equal ['Pipe', 'Place copies'], shown.(loose)
    assert_equal ['Pipe', 'Place copies'], shown.(loose + [empty])
    assert_equal %w[Posts Rail], shown.(d['nodes'] + [empty])
    assert_equal %w[New], shown.(loose + [empty.merge('inputs' => { 'name' => 'New', 'geometry' => { 'from' => 'box_1.mesh' } })])
  end

  def test_pictures_and_links_exist
    links = GUIDE.scan(/\]\(([^)]+)\)/).flatten.reject { |l| l.start_with?('http') }
    assert_operator links.size, :>, 12
    links.each { |l| assert File.exist?(File.join(DOCS, l)), l }
  end

  # SketchUp opens these from the menu and the canvas.
  def test_the_help_pages_lead_somewhere
    guide = Cricket::Help.url('first_steps')
    assert File.exist?(File.join(DOCS, '..', guide[%r{/blob/main/(.+)\z}, 1])), guide
    link = URI(Cricket::Help.url('problem', sketchup: '27.0.300'))
    asked = URI.decode_www_form(link.query).to_h
    form = File.read(File.join(DOCS, '../.github/ISSUE_TEMPLATE', asked.delete('template')), encoding: 'UTF-8')
    assert_equal({ 'cricket' => Cricket::VERSION, 'sketchup' => '27.0.300' }, asked, 'the versions and nothing else')
    asked.each_key { |k| assert_match(/^    id: #{k}$/, form, 'the form has this box') }
    assert_raises(Cricket::CricketError) { Cricket::Help.url('elsewhere') }
  end

  def test_the_nodes_it_names_can_be_found
    names = Cricket::Registry.nodes.values.map { |s| s.name.downcase }
    ['box', 'output', 'wave line', 'divide curve', 'place copies', 'move', 'pipe', 'drawn curves'].each { |n| assert_includes names, n }
  end
end
