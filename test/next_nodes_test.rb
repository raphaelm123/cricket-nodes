# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../cricket/engine'

class NextNodesTest < Minitest::Test
  include Cricket

  SAMPLES = JSON.parse(File.read(File.join(__dir__, 'fixtures', 'node_samples.json')))

  def result(type, **changes)
    nodes = [
      { id: 'mesh', type: 'box', inputs: { width: 300, depth: 200, height: 400 } },
      { id: 'ring', type: 'rectangle', inputs: { width: 900, height: 600 } },
      { id: 'chairs', type: 'place', inputs: { shape: '@mesh', planes: [[0, 0, 0]] } },
      { id: 'check', type: type, inputs: SAMPLES.fetch(type).merge(changes.transform_keys(&:to_s)) }
    ]
    Evaluator.new.run(Graph.load(JSON.parse(JSON.generate(nodes: nodes))))
  end

  def values(type, **changes)
    r = result(type, **changes)
    assert_empty r.errors, "#{type} #{r.errors}"
    r.values.fetch('check')
  end

  def test_shop_data
    assert_equal 42, values('validate')[:value]
    assert result('validate', valid: false, stop: true).errors.key?('check')
    assert_equal 7, values('dictionary')[:value]
    assert result('dictionary', keys: %w[a a]).errors.key?('check')
    assert_equal [1, 1, 1], values('weighted_random')[:indices]
    assert result('weighted_random', weights: [0, 0]).errors.key?('check')
    assert_equal [2, 1], values('hardware_schedule')[:packs]
    library = values('material_library')
    assert_in_delta 28, library[:weight]
    assert_in_delta 50, library[:per_area]
    assert values('component_info').key?(:name)
  end

  def test_component_reads_only_public_metadata
    c = Instance.new([], name: 'Shelf', details: { tag: 'Furniture', attributes: { 'SKU' => 'A' } })
    info = Registry['component_info'].body.call({ component: c, key: 'SKU' }, Context.new)
    assert_equal 'A', info[:value]
    assert_equal 'Furniture', info[:tag]
  end

  def test_clash_compares_positions_even_when_geometry_is_shared
    mesh = Solids.box(Frame.new(V3::O), 0, 100, 0, 100, 0, 100)
    assert_empty ShapeTools::Clash.new([mesh], []).run
    assert_equal [[0, 1]], ShapeTools::Clash.new([mesh, mesh], []).run.map { |h| [h.a, h.b] }
    assert_equal ['overlap'], ShapeTools::Clash.new([mesh], [mesh]).run.map(&:kind)
  end

  def test_fit_and_gap
    assert_equal [5, 1, 0, 0], values('module_solver')[:counts]
    assert_equal [4, 4], values('module_solver', sizes: [6, 4], length: 8)[:widths]
    assert_equal 1, values('module_solver', sizes: [4], length: 10, gap: 1)[:remaining]
    assert_equal 2, values('module_solver', sizes: [4], length: 2)[:remaining]
    assert_equal [1000, 1000, 380], values('stock_panels')[:widths]
    assert_in_delta 1500, values('edge_banding')[:total]
    assert_equal [0], values('keep_out')[:indices]
    assert_in_delta 24, values('assembly_centre')[:weight]
  end

  def test_spatial
    assert_in_delta 0, values('fit_plane')[:maximum]
    assert_equal [0, 0, 0, 1], values('point_clusters')[:ids]
    assert_equal V3[100, 0, 0], values('snap_geometry')[:geometry]
    assert_equal [1, 1], values('multi_offset')[:counts]
    assert_in_delta 24_000_000, values('oriented_box')[:box].volume, 0.1
  end

  def test_regions
    assert_in_delta 540_000, values('planar_regions')[:areas].sum, 0.1
    square = { points: [[0, 0, 0], [10, 0, 0], [10, 10, 0], [0, 10, 0]], closed: true }
    cut = { points: [[5, -1, 0], [5, 11, 0]] }
    assert_equal [50, 50], values('planar_regions', curves: [square, cut])[:areas].map(&:round)
    assert_empty values('planar_regions', curves: [cut, { points: [[0, 4, 0], [12, 4, 0]] }])[:outlines]
  end

  def test_mesh
    assert_equal 1, values('build_mesh')[:mesh].faces.size
    assert result('build_mesh', faces: [[0, 1, 9]]).errors.key?('check')
    topology = values('mesh_topology')
    assert_equal 12, topology[:edges].size
    assert_empty topology[:boundary]
    assert_equal 1, values('silhouette')[:outlines].size
    assert_equal 3, values('texture_mapping')[:mesh].mapping.size
    shell = values('shell_solid')[:mesh]
    assert shell.closed?
    assert result('shell_solid', thickness: 200).errors.key?('check')
    assert_in_delta 24_000_000 - (290 * 190 * 395), shell.volume, 0.1
  end
end
