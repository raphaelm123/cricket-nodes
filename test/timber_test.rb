# frozen_string_literal: true

require_relative 'solid_helper'

class TimberTest < Minitest::Test
  include SolidHelper

  def frame(lines, **o) = node('timber_joints', lines: lines.map { |a, b| Cricket::Curve.new([Cricket::V3[*a], Cricket::V3[*b]]) }, **o)

  def check(out)
    out[:timbers].each { |m| assert_solid m }
    all = out[:timbers]
    all.combination(2) { |a, b| v = Cricket::SolidCut.overlap(a, [b]); assert_operator v ? v.volume : 0, :<, 1, 'timbers run into each other' }
    out
  end

  def test_kinds
    { 'half lap' => [[[-500, 0, 0], [500, 0, 0]], [[0, -500, 0], [0, 500, 0]]],
      'tenon' => [[[0, 0, 0], [0, 0, 2000]], [[-800, 0, 1000], [0, 0, 1000]]],
      'splice' => [[[-1000, 0, 0], [0, 0, 0]], [[0, 0, 0], [1000, 0, 0]]] }.each do |kind, lines|
      out = check(frame(lines))
      assert_equal [kind], out[:kinds], kind
      assert_equal 1, out[:points].size
      assert_equal kind == 'half lap' ? 0 : 1, out[:pegs].size
    end
  end

  # Two beams that are tilted against each other: the notch is as wide as the other beam, not wider.
  def test_tilted_laps_are_tight
    [0, 100, 200].each do |up|
      out = check(frame([[[-1000, 0, -up], [1000, 0, up]], [[0, -1000, up], [0, 1000, -up]]], width: [80], height: [180], gap: 0))
      whole = frame([[[-1000, 0, -up], [1000, 0, up]], [[0, -1000, up], [0, 1000, -up]]], width: [80], height: [180], gap: 0, cut: false)
      lost = whole[:timbers].sum(&:volume) - out[:timbers].sum(&:volume)
      # What went is exactly what both had in common.
      both = Cricket::SolidCut.overlap(whole[:timbers][0], [whole[:timbers][1]]).volume
      assert_in_delta both, lost, both * 0.06
    end
  end

  def test_pegs_go_straight_through_the_mortise
    out = frame([[[0, 0, 0], [0, 0, 2000]], [[-800, 0, 300], [0, 0, 1000]]], width: [120, 60], height: [120, 90])
    peg = out[:pegs][0]
    ends = peg.verts.each_slice(peg.verts.size / 2).map { |l| l.reduce(:+) / l.size.to_f }
    assert_in_delta 0, (ends[1] - ends[0]).normalize.dot(Cricket::V3::Z), 1e-6
  end

  def test_plain_and_apart
    lines = [[[-500, 0, 0], [500, 0, 0]], [[0, -500, 0], [0, 500, 0]]]
    assert_in_delta 2 * 1000 * 80 * 160, frame(lines, cut: false)[:timbers].sum(&:volume), 1
    far = frame([[[-500, 0, 0], [500, 0, 0]], [[-500, 0, 900], [500, 0, 900]]])
    assert_empty far[:kinds]
    assert_raises(CricketError) { frame([]) }
    assert_raises(CricketError) { frame([[[0, 0, 0], [0, 0, 0.1]]]) }
  end
end
