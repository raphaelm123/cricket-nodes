# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../cricket/engine'

class FunctionsTest < Minitest::Test
  include Cricket

  def out(type, inputs, port = nil)
    g = Graph.load('nodes' => [{ 'id' => 'n', 'type' => type, 'inputs' => inputs }])
    r = Evaluator.new.run(g)
    raise CricketError, r.errors['n'] if r.errors['n']

    r.values['n'][port || g['n'].spec.outputs.keys.first]
  end

  def test_trigonometry_works_in_degrees
    assert_in_delta 0.5, out('trig', { 'x' => 30 })
    assert_in_delta 0.5, out('trig', { 'x' => 60, 'function' => 'cosine' })
    assert_in_delta 1, out('trig', { 'x' => 45, 'function' => 'tangent' })
    assert_in_delta 90, out('trig', { 'x' => 1, 'function' => 'arc sine' })
    assert_match(/no answer/, assert_raises(CricketError) { out('trig', { 'x' => 270, 'function' => 'tangent' }) }.message)
    assert_match(/-1 to 1/, assert_raises(CricketError) { out('trig', { 'x' => 2, 'function' => 'arc cosine' }) }.message)
  end

  def test_waves_repeat_and_stay_between_their_limits
    Functions::WAVES.each_key do |shape|
      v = out('number_wave', { 'x' => (0..40).to_a, 'shape' => shape, 'wavelength' => 20, 'height' => 5, 'middle' => 100 })
      assert v.all? { |x| x.between?(95 - 1e-9, 105 + 1e-9) }, shape
      assert v.max > 104.9 || shape == 'sawtooth' && v.max > 104, shape
      assert v.min < 95.1, shape
      v.first(20).zip(v[20, 20]) { |a, b| assert_in_delta a, b, 1e-6, shape }
    end
    assert_in_delta 0, out('number_wave', { 'x' => 0, 'shape' => 'triangle' })
    assert_in_delta 1, out('number_wave', { 'x' => 2.5, 'shape' => 'triangle' })
  end

  def test_shapes_start_and_end_where_they_should
    Functions::SHAPES.each_key do |shape|
      [0.5, 1, 2, 5].each do |k|
        a, m, b = out('ease', { 't' => [-1, 0.5, 2], 'shape' => shape, 'strength' => k, 'low' => 10, 'high' => 20 })
        ends = %w[hill parabola bell peak].include?(shape) ? nil : 20
        assert_in_delta 20, m, 1e-6, shape unless ends
        next if shape == 'bell' # never quite reaches the bottom

        assert_in_delta 10, a, 1e-6, "#{shape} #{k}"
        assert_in_delta ends || 10, b, 1e-6, "#{shape} #{k}"
      end
    end
  end

  def test_functions_of_one_number
    { 'square root' => [9, 3], 'cube root' => [-8, -2], 'absolute' => [-4, 4], 'one divided by' => [4, 0.25], 'natural log' => [Math::E, 1], 'log 10' => [1000, 3],
      'fraction' => [2.25, 0.25], 'radians to degrees' => [Math::PI, 180] }.each { |f, (x, y)| assert_in_delta y, out('function', { 'x' => x, 'function' => f }), 1e-9, f }
    { 'square root' => -1, 'natural log' => 0, 'one divided by' => 0 }.each { |f, x| assert_raises(CricketError, f) { out('function', { 'x' => x, 'function' => f }) } }
    assert_equal 1024, out('power', { 'a' => 2, 'b' => 10 })
    assert_raises(CricketError) { out('power', { 'a' => -2, 'b' => 0.5 }) }
    assert_raises(CricketError) { out('power', { 'a' => 0, 'b' => -1 }) }
    assert_equal [0, 1, 2, 0], out('remainder', { 'a' => [0, 1, 2, 3], 'b' => 3 })
    assert_equal(-2, out('remainder', { 'a' => -4, 'b' => 3 }, :times))
  end

  def test_blending_passes_through_the_values
    v = [10, 40, 20, 90]
    [true, false].each { |s| assert_equal v, out('blend_numbers', { 'values' => v, 't' => [0, 1 / 3.0, 2 / 3.0, 1], 'smooth' => s }).map { |x| x.round(6) } }
    assert_in_delta 25, out('blend_numbers', { 'values' => v, 't' => 1 / 6.0, 'smooth' => false })
    assert_in_delta 25, out('blend_numbers', { 'values' => [10, 20, 30, 40], 't' => 0.5 })
    assert_equal 7, out('blend_numbers', { 'values' => [7], 't' => 0.3 })
  end

  def test_ripples_add_up
    assert_in_delta 100, out('ripples', { 'points' => [0, 0, 0] })
    assert_in_delta 50, out('ripples', { 'points' => [1000, 0, 0], 'fade' => 1000 })
    assert_in_delta 200, out('ripples', { 'points' => [0, 0, 0], 'centres' => [[1000, 0, 0], [0, 2000, 0]] })
  end

  def test_sequences_and_statistics
    assert_equal [1, 1, 2, 3, 5, 8], out('fibonacci', { 'count' => 6 })
    assert_equal [1], out('fibonacci', { 'count' => 1 })
    assert_equal 3, out('spread', { 'values' => [9, 1, 3] })
    assert_in_delta 2, out('spread', { 'values' => [2, 4, 4, 4, 5, 5, 7, 9] }, :deviation)
    assert_in_delta Math.sinh(1), Expression.parse('sinh(x)').call('x' => 1)
  end
end
