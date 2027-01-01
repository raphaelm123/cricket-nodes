# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'

class ReopenTest < Minitest::Test
  class Document
    attr_accessor :path, :modified, :fail, :active_path, :cancel, :after_save
    attr_reader :events
    def initialize(path)
      @path = path
      @events = []
      @valid = true
    end

    def valid? = @valid
    def modified? = @modified
    def save
      @events << :save
      @after_save&.call
      !@fail
    end

    def close(ignore)
      @events << [:close, ignore]
      @valid = false unless @cancel
    end
  end

  def setup
    @scope = Module.new
    @scope.const_set(:IDYES, 6)
    @scope.const_set(:MB_YESNO, 4)
    @api = @scope.const_set(:Sketchup, Module.new)
    @api.const_set(:Model, Class.new).const_set(:LOAD_STATUS_SUCCESS, 0)
    @ui = @scope.const_set(:UI, Module.new)
    @scope.module_eval(File.read(File.expand_path('../cricket/su/reopen.rb', __dir__)))
    @command = @scope::Cricket::Reopen
    @dir = Dir.mktmpdir
    @path = File.join(@dir, 'Test.skp')
    File.binwrite(@path, 'saved')
    @model = @current = Document.new(@path)
    @calls, @messages = [], []
    @answer = 6
    @result = 0
    owner = self
    @api.define_singleton_method(:active_model) { owner.current }
    @api.define_singleton_method(:platform) { :platform_win }
    @api.define_singleton_method(:status_text=) { |_| }
    @api.define_singleton_method(:open_file) { |path, with_status:| owner.open(path, with_status) }
    @ui.define_singleton_method(:messagebox) { |text, *| owner.ask(text) }
    %i[Host SliderHistory Held Editor CurveWindow PackWindow].each do |name|
      mod = @scope::Cricket.const_set(name, Module.new)
      mod.define_singleton_method(:model) { owner.current }
      %i[busy? pending? reset temporary? visible?].each { |key| mod.define_singleton_method(key) { |*| false } }
    end
  end

  def teardown = FileUtils.remove_entry(@dir)
  attr_reader :current

  def ask(text)
    @messages << text
    @switch&.call
    @answer
  end

  def open(path, with_status)
    @calls << [path, with_status]
    @current = Document.new(path)
    @result
  end

  def test_explicit_save_then_close_then_verified_open
    @command.ask
    assert_match(/undo and redo/, @messages.first)
    assert_equal [:save, [:close, false]], @model.events
    assert_equal [[@path, true]], @calls
    assert_equal 1, @messages.size
  end

  def test_no_or_switched
    @answer = 7
    @command.ask
    @answer = 6
    @switch = -> { @current = Document.new(@path) }
    @command.ask
    assert_empty @model.events
    assert_empty @current.events
    assert_empty @calls
  end

  def test_incomplete_save_or_later_edit_never_closes
    @model.fail = true
    @command.ask
    @model.fail = false
    @model.modified = true
    @command.ask
    @model.modified = false
    @model.after_save = -> { @current = Document.new(@path) }
    @command.ask
    assert_equal [:save] * 3, @model.events
    assert_empty @calls
  end

  def test_missing_file_or_open_context_never_saves
    @model.active_path = [:editing]
    @command.ask
    @model.active_path = nil
    @model.path = ''
    @command.ask
    assert_empty @model.events
    assert_empty @calls
  end

  def test_cancelled_close_and_failed_reopen
    @model.cancel = true
    @command.ask
    assert_empty @calls
    @model.cancel = false
    @result = false
    @command.ask
    assert_match(/manually/, @messages.last)
    assert_equal 1, @calls.size
  end
end
