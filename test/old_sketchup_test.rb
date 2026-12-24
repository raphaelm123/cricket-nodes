# frozen_string_literal: true

# Starts Cricket in a pretend SketchUp: an old one must get one message and nothing else.
require 'minitest/autorun'
require 'tmpdir'
require 'rbconfig'
require 'open3'
require 'json'

class OldSketchupTest < Minitest::Test
  ROOT = File.expand_path('..', __dir__)

  # Loads cricket.rb twice, as SketchUp loads an extension, in a Ruby of its own.
  STUB = <<~'RUBY'
    require 'json'
    version, procedures, root = ARGV
    $told, $registered, $loads = [], [], []
    module Sketchup
      class << self
        attr_accessor :version
        def register_extension(ext, load)
          $registered << ext.name
          return unless load
          $loads << File.basename(ext.path)
          require ext.path unless ext.path.end_with?('main')
        end
      end
    end
    Sketchup.version = version
    Sketchup.const_set(:Procedure, Class.new) if procedures == 'yes'
    module UI
      def self.messagebox(text) = $told << text
    end
    class SketchupExtension
      attr_reader :name, :path
      attr_accessor :version, :creator, :copyright, :description
      def initialize(name, path) = (@name, @path = name, path)
    end
    def file_loaded?(f) = ($files ||= []).include?(f)
    def file_loaded(f) = ($files ||= []) << f
    2.times { load File.join(root, 'cricket.rb') }
    puts JSON.generate(told: $told, registered: $registered, loads: $loads, constants: Cricket.constants,
                       files: $LOADED_FEATURES.select { |f| f.start_with?(File.join(root, 'cricket')) }.map { |f| File.basename(f) })
  RUBY

  def start(version, procedures)
    Dir.mktmpdir do |d|
      %w[sketchup extensions].each { |f| File.write(File.join(d, "#{f}.rb"), '') }
      File.write(File.join(d, 'start.rb'), STUB)
      out, err, st = Open3.capture3(RbConfig.ruby, '-I', d, File.join(d, 'start.rb'), version, procedures, ROOT)
      assert st.success?, err
      JSON.parse(out)
    end
  end

  def test_an_old_sketchup_gets_one_message_and_nothing_else
    [%w[17.2.2555 no], %w[26.0.429 no], %w[26.1.0 yes], %w[27.0.1 no]].each do |version, procedures|
      r = start(version, procedures)
      assert_equal 1, r['told'].size, version
      assert_match(/\ACricket needs SketchUp 2027 or newer/, r['told'][0])
      assert_equal ['Cricket'], r['registered'], 'listed in the Extension Manager, so it can be taken out there'
      assert_equal ['too_old.rb'], r['files'], version
      assert_empty r['constants'], version
    end
  end

  def test_sketchup_2027_and_later_load_cricket
    %w[27.0.1 28.0.0].each do |version|
      r = start(version, 'yes')
      assert_empty r['told'], version
      assert_equal ['main'], r['loads'], version
    end
  end

  # What came after Ruby 2.2 and is easily written by habit. No old Ruby is needed to run this.
  def test_old_ruby_can_read_what_comes_before_the_check
    %w[cricket.rb cricket/too_old.rb].each do |f|
      code = File.read(File.join(ROOT, f), encoding: 'UTF-8')
      assert code.ascii_only?, f
      refute_match(/&\.|<<~|^\s*def [^\n]*\)?\s=\s|=>\s*e\s+in\b|\bit\b\s*[.}]|\w+:\s*[,)}]|\.then\b|\(\.\.\.\)/, code, f)
    end
  end
end
