# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../cricket/engine'
require_relative '../cricket/core/thumbnail'

class ThumbnailTest < Minitest::Test
  include Cricket

  def test_mesh_and_transformed_copy
    box = Solids.box(Frame.new, 0, 100, 0, 50, 0, 30)
    plain = Thumbnail.of(mesh: box)
    assert_equal 24, plain.size
    copy = Instance.new([box], Xform.translate(V3[0, 0, 50]))
    moved = Thumbnail.of(other: 123, geometry: [copy])
    assert_equal plain.size, moved.size
    assert_in_delta plain.first[1] - 50, moved.first[1]
    assert_equal plain.first[0], moved.first[0]
  end

  def test_curves_surfaces_and_points
    a = [V3[0, 0], V3[1, 0], V3[1, 1]]
    assert_equal 3, Thumbnail.of(curve: Curve.new(a, closed: true)).size
    assert_equal 7, Thumbnail.of(surface: Surface.new([a, a.map { |v| v + V3::Z }])).size
    assert_equal 3, Thumbnail.of(points: a).size
    assert_empty Thumbnail.of(nothing: nil, value: 'a string')
  end

  def test_bounded_and_defensive
    points = Array.new(10_000) { |i| V3[i, 10] }
    lines = Thumbnail.of(points: points)
    assert_equal Thumbnail::LIMIT, lines.size
    assert lines.flatten.all?(&:finite?)
    assert_empty Thumbnail.of(mesh: Mesh.allocate)
    assert_empty Thumbnail.of(point: V3[Float::INFINITY, 0])
    looped = []
    looped << looped
    assert_empty Thumbnail.of(list: looped)
  end
end
