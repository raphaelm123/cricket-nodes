# frozen_string_literal: true

require 'tmpdir'
require 'fileutils'

module Cricket
  # The Fabrication pack window: shows the parts of a component, how each will be made and what to watch out for,
  # and saves one new folder with everything. It never writes over an existing folder.
  module PackWindow
    # The project and who drew it are not among them: the next model is often for somebody else, and files are passed on.
    KEEP = %w[width height gap kerf bit drill bones stock saw paper separator numbers finer files].freeze

    module_function

    def visible? = !@dialog.nil? && @dialog.visible?

    def open(definition)
      @target = definition
      @ways = {}
      if visible?
        @dialog.bring_to_front
        return show
      end
      @ready = false
      @dialog = UI::HtmlDialog.new(dialog_title: 'Fabrication pack', preferences_key: 'cricket.pack', scrollable: true, resizable: true,
                                   width: 760, height: 720, min_width: 480, min_height: 420, style: UI::HtmlDialog::STYLE_DIALOG)
      @dialog.add_action_callback('cricket') { |_, json| receive(json) }
      @dialog.set_file(File.expand_path('../ui/pack.html', __dir__))
      @dialog.show
    end

    def send(msg)
      @dialog.execute_script("window.CricketPack&&window.CricketPack.receive(#{JSON.generate(msg)})") if visible? && @ready
    end

    def show
      @pack = nil
      raise CricketError, 'This component is no longer in the model' unless @target && Host.cricket?(@target)

      @pack = make(@target, remembered)
      @made_of = Host.graph(@target).to_json
      send({ t: 'pack', drawings: LayoutSheets.possible? }.merge(@pack.to_h))
    rescue CricketError => e
      send(t: 'stop', text: e.message)
    end

    def make(definition, options)
      r = everything(definition)
      raise CricketError, 'This recipe gave no result yet. Open it on the canvas to see why' unless r
      raise CricketError, "Repair the recipe first: #{r.errors.first.join(': ')}" if r.errors.any?

      FabricationPack.new(r.parts, definition.name, options)
    end

    # The result with nothing left out for a draft and nothing held back.
    def everything(definition)
      Host.report(definition)
      s = Host.state(definition)
      s.result && (Draft.on?(s.graph) || !s.result.up_to_date?) ? Host.for_files(definition) : s.result
    end

    # Was the recipe changed after the window listed the parts?
    def old? = @made_of != Host.graph(@target).to_json

    # Lists the parts again with the same settings. Raises, so that nothing is saved that nobody has seen.
    def renew
      @pack = make(@target, FabricationPack.new_options(@pack.options.slice(*KEEP, 'project', 'author')))
      @made_of = Host.graph(@target).to_json
      send({ t: 'pack', drawings: LayoutSheets.possible? }.merge(@pack.to_h))
      raise CricketError, 'The model changed after this window was opened. The list is up to date now: look at it and press the button again'
    end

    # Sheet sizes and the like are the same for the next model.
    def remembered
      kept = JSON.parse(Sketchup.read_default('Cricket', 'pack', '{}').to_s)
      FabricationPack.new_options(kept.slice(*KEEP))
    rescue JSON::ParserError, CricketError
      {}
    end

    def receive(json)
      m = JSON.parse(json)
      case m['t']
      when 'ready'
        @ready = true
        show
      when 'again' then show
      when 'options'
        @pack&.update(m['options'])
        send({ t: 'pack', drawings: LayoutSheets.possible? }.merge(@pack.to_h)) if @pack
      when 'preview' then send({ t: 'preview' }.merge(@pack.preview)) if @pack
      when 'save' then ask
      when 'nodes' then nodes
      when 'open' then UI.openURL("file:///#{@folder.tr('\\', '/')}") if @folder && File.directory?(@folder)
      end
    rescue CricketError, SystemCallError => e
      send(t: 'wrong', text: e.message)
    rescue StandardError => e
      Cricket.log(e)
      send(t: 'wrong', text: "#{e.class.name.split('::').last}: #{e.message}")
    end

    # Puts the choices of this window in the recipe as nodes, connected, and shows them on the canvas.
    def nodes
      return unless @pack
      return renew if old?

      g = Host.graph(@target)
      had = g.nodes.keys
      id, made = Workshop.place(g, everything(@target), @pack)
      if made
        Host.replace(@target, g)
        @made_of = Host.graph(@target).to_json
      end
      Editor.open(@target, look: made ? g.nodes.keys - had : [id])
      send(t: 'cancelled', text: made ? 'The nodes are on the canvas. Press Save everything on the Export node.' : "This recipe already has the node '#{g[id].title}'. Its button saves everything.")
    end

    # ---- the Export node ----------------------------------------------------------

    PREFIX = 'cricket_export_'

    def exports(graph) = graph.nodes.each_value.select { |n| n.type == 'export' && !n.off }

    def of_node(d, id)
      n = Host.graph(d)[id] or raise CricketError, "There is no node '#{id}'"
      r = Host.for_files(d)
      raise CricketError, r.errors[id] if r&.errors&.key?(id)

      pack = [r&.values&.dig(id, :file)].flatten.compact
      raise CricketError, "'#{n.title}' is not an Export node with a result" unless pack.size == 1 && pack[0].is_a?(FabricationPack)

      pack[0].dup.tap { |q| q.title = d.name if q.title.to_s.empty? }
    end

    # From the button on the node or in Entity Info.
    def save_node(d, id)
      pack = of_node(d, id)
      into = UI.select_directory(title: 'Where should the new folder come?') or return
      Sketchup.status_text = 'Cricket is making the files. This can take a minute.'
      r = save(d, pack, into, node: id)
      notes = r[:notes].any? ? "\n\nLook at this first:\n#{r[:notes].first(6).map { |s| "- #{s}" }.join("\n")}" : ''
      open = UI.messagebox("Saved #{Fabrication.count(r[:files].size, 'file')} in the new folder #{File.basename(r[:folder])}.#{notes}\n\nOpen the folder?", MB_YESNO)
      UI.openURL("file:///#{r[:folder].tr('\\', '/')}") if open == IDYES
      r
    rescue CricketError, SystemCallError, ArgumentError => e
      UI.messagebox("Nothing was saved. #{e.message}")
      nil
    rescue StandardError => e
      Cricket.log(e)
      UI.messagebox("Nothing was saved. #{e.message}")
      nil
    ensure
      Sketchup.status_text = ''
    end

    def ask
      return unless @pack
      return renew if old?

      into = UI.select_directory(title: 'Where should the new folder come?')
      return send(t: 'cancelled') unless into

      send(t: 'busy', text: @pack.wants?('drawings') || @pack.wants?('pdf') ? 'Making the files and drawings. SketchUp does not respond meanwhile; this can take a minute.' : 'Making the files.')
      UI.start_timer(0.1, false) do # lets the text above appear first
        r = save(@target, @pack, into)
        Sketchup.write_default('Cricket', 'pack', JSON.generate(@pack.options.slice(*KEEP)))
        @folder = r[:folder]
        send({ t: 'saved' }.merge(r))
      rescue CricketError, SystemCallError, ArgumentError => e
        send(t: 'wrong', text: "Nothing was saved. #{e.message}")
      rescue StandardError => e
        Cricket.log(e)
        send(t: 'wrong', text: "Nothing was saved. #{e.message}")
      end
    end

    # Everything is made in a temporary folder first, so a failure leaves nothing half done.
    # The parts in smaller steps, for the files that need it.
    def finer(definition, pack, node = nil)
      return unless pack.finer?

      Host.report(definition)
      g = Host.state(definition).graph || Host.graph(definition) # with the values set in Entity Info
      pack.refine(Finer.shapes(g, Shapes.context(definition, g), export: node))
    end

    def save(definition, pack, into, node: nil)
      raise CricketError, "The folder #{into} does not exist" unless File.directory?(into)
      raise CricketError, 'Switch on at least one kind of file' if pack.options['files'].empty?

      dir = Dir.mktmpdir('cricket')
      finer(definition, pack, node)
      files = pack.files
      notes = pack.told.uniq
      files.each do |name, data|
        path = File.join(dir, name)
        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite(path, data)
      end
      notes.concat(drawings(definition, pack, dir))
      names = Dir.glob('**/*', base: dir).select { |n| File.file?(File.join(dir, n)) }.sort
      raise CricketError, 'There is nothing to save. Switch on at least one kind of file' if names.empty?

      File.binwrite(File.join(dir, 'Read me first.txt'), "\uFEFF#{pack.readme(names)}")
      folder = free(into, "#{pack.safe(pack.title)} pack")
      FileUtils.cp_r(dir, folder)
      { folder: folder, files: ['Read me first.txt'] + names, notes: notes }
    ensure
      FileUtils.remove_entry(dir, true) if dir
    end

    def drawings(definition, pack, dir)
      kinds = { 'drawings' => 'Drawings.layout', 'pdf' => 'Drawings.pdf' }.select { |k, _| pack.wants?(k) }.values
      return [] if kinds.empty?
      return ['The drawings are left out: this SketchUp has no LayOut tools'] unless LayoutSheets.possible?

      LayoutSheets.make(definition, pack.drawing_set, kinds.map { |k| File.join(dir, k) })[:notes]
    end

    def free(into, name)
      (1..999).each do |k|
        path = File.join(into, k == 1 ? name : "#{name} #{k}")
        return path unless File.exist?(path)
      end
      raise CricketError, 'There are too many packs in this folder'
    end
  end
end
