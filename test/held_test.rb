# frozen_string_literal: true

require_relative 'solid_helper'

# Just enough of SketchUp to drag a slider in Entity Info.
module HeldFake
  module App
    class << self
      attr_accessor :status_text

      def platform = :platform_win
      def undo = (@done ||= []) << :undo
      def send_action(a) = (@done ||= []) << a
      def done = @done ||= []
    end
  end

  module Timers
    class << self
      def list = (@list ||= {})
      def start_timer(_seconds, again, &b) = (list[id = (@n = (@n || 0) + 1)] = [again, b]; id)
      def stop_timer(id) = list.delete(id)
      def tick = list.to_a.each { |id, (again, b)| next unless list.key?(id); list.delete(id) unless again; b.call }
    end
  end

  class Model
    attr_reader :ops

    def initialize = @ops = []
    def valid? = true
    def start_operation(_name, _quiet, more, joined) = @ops << [more, joined]
    def commit_operation = @ops.last << :done
  end

  class Definition
    attr_reader :runs, :attributes

    def initialize = (@runs = 0; @attributes = {})
    def valid? = true
    def get_attribute(_, k) = @attributes[k]
    def set_attribute(_, k, v) = @attributes[k] = v
    def delete_attribute(_, k) = @attributes.delete(k)
    def run_procedures(_how) = @runs += 1
  end
end

module Cricket
  Sketchup = HeldFake::App
  UI = HeldFake::Timers
  module Host; DICT = 'cricket' unless const_defined?(:DICT); end
  module SliderHistory # off: see slider_history_test for the two together
    module_function

    def holding?(_d) = false
    def ours = nil
    def drop = nil
  end
  require_relative '../cricket/su/held'
end

class HeldTest < Minitest::Test
  H = Cricket::Held
  T = HeldFake::Timers

  def setup
    T.list.clear
    HeldFake::App.done.clear
    %i[@late @timer].each { |v| H.instance_variable_set(v, nil) }
    @m = HeldFake::Model.new
    @d = HeldFake::Definition.new
  end

  def button(down)
    H.define_singleton_method(:button?) { down }
  end

  def test_a_slow_recipe_is_worked_out_once_after_letting_go
    button(true)
    5.times { assert H.wait?(@m, @d, 900); T.tick }
    assert_equal 0, @d.runs
    button(false)
    3.times { T.tick }
    assert_equal 1, @d.runs
    assert_empty T.list
    assert_empty @d.attributes
    assert(@m.ops.all? { |o| o[1] && o[2] == :done })
    assert_equal [true] * 5 + [false], @m.ops.map(&:first), 'all of it is one undo step, and what comes after is not part of it'
  end

  def test_undo_and_redo_pass_a_step_that_was_not_worked_out
    button(true)
    H.wait?(@m, @d, 900)
    assert @d.get_attribute('cricket', 'held'), 'marked in the step itself'
    button(false)
    T.tick
    T.tick
    d = @d
    Cricket::Host.define_singleton_method(:all) { [d] }
    H.pass(@m, false)
    T.tick
    assert_empty HeldFake::App.done, 'worked out: stop here'
    @d.set_attribute('cricket', 'held', 3)
    [false, true].each { |r| H.pass(@m, r); T.tick }
    assert_equal [:undo, 'editRedo:'], HeldFake::App.done
  end

  def test_a_last_step_after_letting_go_does_the_work_itself
    button(true)
    H.wait?(@m, @d, 900)
    button(false)
    refute H.wait?(@m, @d, 900)
    3.times { T.tick }
    assert_equal 0, @d.runs
    assert_equal false, @m.ops.last.first
    assert_empty T.list
  end

  def test_a_quick_recipe_follows_the_slider_and_an_unknown_one_waits
    button(true)
    refute H.wait?(@m, @d, 40)
    assert H.wait?(@m, @d, nil)
  end

  def test_typing_or_clicking_works_at_once
    button(false)
    refute H.wait?(@m, @d, 900)
    assert_empty T.list
  end

  def test_a_mistake_while_working_it_out_closes_the_undo_step
    button(true)
    H.wait?(@m, @d, 900)
    T.tick
    button(false)
    @d.define_singleton_method(:run_procedures) { |_| raise 'broken' }
    logged = []
    Cricket.define_singleton_method(:log) { |e| logged << e.message }
    T.tick
    assert_equal ['broken'], logged
    assert_equal :done, @m.ops.last.last
  end
end
