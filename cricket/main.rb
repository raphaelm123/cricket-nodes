# frozen_string_literal: true

require 'sketchup'
require 'json'
require_relative 'engine'

module Cricket
  def self.log(e)
    @log ||= []
    @log << (e.is_a?(Exception) ? "#{e.class}: #{e.message}\n  #{e.backtrace&.first(6)&.join("\n  ")}" : e.to_s)
    @log.shift while @log.size > 100
    puts "[Cricket] #{@log.last}"
  end

  def self.recent_log = @log || []
  def self.bridge = (@bridge ||= Bridge.new)
  def self.help(page) = UI.openURL(Help.url(page, sketchup: Sketchup.version))

  # For development: reads every file again without restarting SketchUp.
  def self.reload
    Dir[File.join(ROOT, '{core,geom,nodes,su}', '*.rb')].sort_by { |f| [f.include?('/core/types') ? 0 : f.include?('/core/reg') ? 1 : f.include?('/core/') ? 2 : 3, f] }.each { |f| load f }
    Host.live.clear
    'reloaded'
  end
end

%w[quick_view native_solids writer shapes picks procedure host held slider_history reopen bake editor saved_settings picture_file table_chooser cut_files film layout_sheets dimension_tool handle_tool pack_window curve_window preview bridge].each { |f| require_relative "su/#{f}" }

module Cricket
  unless defined?(PROCEDURE)
    PROCEDURE = RecipeProcedure.new
    Sketchup.register_procedure(PROCEDURE)

    class ModelWatcher < Sketchup::SelectionObserver
      def onSelectionBulkChange(selection) = Editor.selection_changed(selection.model)
      def onSelectionCleared(_selection) = nil
    end

    class DefinitionWatcher < Sketchup::DefinitionsObserver
      # Cleaning up can remove a thousand at once; looking once afterwards is enough.
      def onComponentRemoved(_definitions, _definition)
        return if @soon

        @soon = true
        UI.start_timer(0, false) do
          @soon = false
          Host.release_removed
          Editor.gone
        end
      end
    end

    # Undo puts the old geometry and recipe back without a rebuild, so the canvas has to be told.
    # SketchUp makes an empty step whenever it saves, also by itself every few minutes. That adds nothing to undo, so nobody has to know.
    class UndoWatcher < Sketchup::ModelObserver
      def onTransactionCommit(model)
        Host.committed(model)
        SliderHistory.event(model, :commit)
        UI.start_timer(0, false) { Picks.follow(model) if model.valid? }
      end

      def onTransactionAbort(model) = SliderHistory.event(model, :abort)
      def onActivePathChanged(model) = SliderHistory.event(model, :path)
      def onDeleteModel(model)
        SliderHistory.reset
        Host.closed(model)
      end

      def onTransactionUndo(model) = went(model, false)
      def onTransactionRedo(model) = went(model, true)

      def went(model, again)
        internal = SliderHistory.event(model, again ? :redo : :undo)
        return if Host.temporary?(model)

        Host.forget(model)
        Picks.settle(model)
        return if internal || SliderHistory.busy? # a rebuild that failed is reported as an undo too

        Editor.undone
        Held.pass(model, again)
      end
    end

    class AppWatcher < Sketchup::AppObserver
      def expectsStartupModelNotifications = true
      def onNewModel(model) = watch(model)
      def onOpenModel(model) = watch(model)
      def onActivateModel(_model) = SliderHistory.reset
      def onQuit = Cricket.bridge.stop

      def watch(model)
        SliderHistory.reset
        follow(model.selection, @selection ||= ModelWatcher.new)
        follow(model.definitions, @definitions ||= DefinitionWatcher.new)
        follow(model, @undo ||= UndoWatcher.new)
        UI.start_timer(0, false) do
          Host.opened(model) if model.valid?
          Picks.opened(model) if model.valid?
          Editor.gone
        end
      end

      # Once only, even if SketchUp reports the same model twice.
      def follow(subject, observer)
        subject.remove_observer(observer)
        subject.add_observer(observer)
      end
    end

    APP_WATCHER = AppWatcher.new
    Sketchup.add_observer(APP_WATCHER)
    # Installed while SketchUp was already running: the open model is not announced any more.
    APP_WATCHER.watch(Sketchup.active_model) if Sketchup.active_model

    open_canvas = UI::Command.new('Cricket canvas') { Editor.open }
    open_canvas.tooltip = 'Open the Cricket canvas'
    open_canvas.status_bar_text = 'Build shapes from connected nodes.'
    icon = File.join(ROOT, 'ui', 'icon.svg')
    open_canvas.small_icon = open_canvas.large_icon = icon if File.exist?(icon)
    menu = UI.menu('Extensions').add_submenu('Cricket')
    menu.add_item(open_canvas)
    more = menu.add_submenu('Examples')
    Host.examples.each do |x|
      more.add_item(x[:name]) do
        Host.create(Host.example(x[:id]))
        Host.model.active_view.zoom(Host.current.instances)
      end
    end
    menu.add_item('Fabrication pack…') do
      d = Host.selected_definition || (Host.all.first if Host.all.size == 1)
      d ? PackWindow.open(d) : UI.messagebox('Select one Cricket component first.')
    end
    menu.add_item('Handles in the model') do
      d = Host.selected_definition || (Host.all.first if Host.all.size == 1)
      d ? HandleTool.toggle(d) : UI.messagebox('Select one Cricket component first.')
    end
    quick = menu.add_item('Profiles off for speed') { QuickView.toggle(Host.model) }
    menu.set_validation_proc(quick) { QuickView.wanted? ? MF_CHECKED : MF_UNCHECKED }
    menu.add_separator
    memory = menu.add_item('One undo for heavy changes (experimental)…') { SliderHistory.toggle }
    menu.set_validation_proc(memory) { SliderHistory.enabled? ? MF_CHECKED : MF_UNCHECKED }
    menu.add_item('Save, Close & Reopen…') { Reopen.ask }
    menu.add_item('Purge unused components…') { Host.ask_purge }
    menu.add_item('First steps') { help('first_steps') }
    menu.add_item('Report a problem') { help('problem') }
    bar = UI::Toolbar.new('Cricket')
    bar.add_item(open_canvas)
    bar.restore
    UI.add_context_menu_handler do |m|
      d = Host.selected_definition
      next unless d

      m.add_item('Edit in Cricket') { Editor.open(d) }
      m.add_item(HandleTool.on?(d) ? 'Put the handles away' : 'Handles in the model') { HandleTool.toggle(d) } if Host.handles?(d)
      m.add_item('Fabrication pack…') { PackWindow.open(d) }
      bake = m.add_submenu('Bake (plain geometry)')
      bake.add_item('Make a plain copy beside it') { Bake.ask(d) }
      bake.add_item('Replace it (Undo brings it back)') { Bake.ask(d, replace: true) }
    end
    bridge.start
  end
end
