# frozen_string_literal: true

# Stands in for SketchUp so the canvas can be used and tested in a browser.
#   ruby tools/dev_server.rb [port] [extra folder with recipes]
# Serves cricket/ui and answers POST /rpc with the real engine. Nothing is written to disk.
require 'json'
require 'securerandom'
require 'socket'
require_relative '../cricket/engine'
require_relative '../cricket/core/example_preview'
require_relative '../cricket/core/thumbnail'

module Cricket
  # The host side of the canvas protocol (docs/CONTRACT.md) without SketchUp.
  class DevHost
    def initialize(folders)
      @folders = folders
      @evaluator = Evaluator.new
      @docs = {} # ref => recipe as plain data
      @ref = nil
      @count = 0
      @rev = 0
      @server = SecureRandom.alphanumeric(8, chars: [*'a'..'z'])
      @run = 0 # goes up with every result, also one that failed
      @tab = nil # the browser page that is at work here
      @edit = 0 # the newest change that page has sent
    end

    # The Fabrication pack window, for the recipe that is open. 'recipe' picks an example. Saving only says what would be saved.
    def pack(msg)
      case msg['t']
      when 'ready', 'again'
        call('t' => 'example', 'id' => msg['recipe'] || '39_shelf_with_drawings') if msg['recipe'] || !@ref
        (switch_to(next_ref); @docs[@ref] = { 'cricket' => 1, 'name' => 'Empty', 'nodes' => [] }) if msg['recipe'] && !examples[msg['recipe']]
        @pack = nil
        g = Graph.load(@docs[@ref])
        r = Evaluator.new.run(g)
        @drawn = g
        @pack = FabricationPack.new(r.parts, g.name)
      when 'options' then @pack.update(msg['options'])
      when 'nodes'
        g = Graph.load(@docs[@ref])
        id, made = Workshop.place(g, Evaluator.new.run(g), @pack)
        @docs[@ref] = g.to_h if made
        return [{ t: 'cancelled', text: made ? 'The nodes are on the canvas. Press Save everything on the Export node.' : "This recipe already has the node '#{g[id].title}'. Its button saves everything." }]
      when 'preview' then return [{ t: 'preview' }.merge(@pack.preview)]
      when 'save'
        @pack.refine(Finer.shapes(@drawn, Context.new)) if @pack.finer?
        return [{ t: 'saved', folder: "C:\\Workshop\\#{@pack.title} pack", files: ['Read me first.txt'] + @pack.files.keys, notes: @pack.told.uniq }]
      end
      [{ t: 'pack', drawings: true }.merge(@pack.to_h)]
    rescue CricketError => e
      [{ t: @pack ? 'wrong' : 'stop', text: e.message }]
    end

    # => list of messages for the page
    def call(msg)
      stop = from_tab(msg) and return [stop]

      kept = keep(msg)
      @rev = msg['rev'] if msg['rev']
      @given = msg['edit']
      case msg['t']
      when 'ready' then [init, components]
      when 'take_over' then doc ? [init, graph_message, result, components, kept].compact : [init, components]
      when 'create_copy' then open_doc(Graph.load(msg.fetch('graph')).to_h)
      when 'open_file' then open_file(msg['graph'])
      when 'new' then open_doc({ 'cricket' => 1, 'name' => 'Untitled', 'nodes' => [] })
      when 'example'
        file = examples[msg['id']] or return [toast("There is no example called '#{msg['id']}'")]
        open_doc(JSON.parse(File.read(file, encoding: 'UTF-8')))
      when 'open'
        return [toast('That component no longer exists')] unless @docs[msg['ref']]

        switch_to(msg['ref'])
        [graph_message, result, components]
      when 'graph'
        switch_to((msg['tab'] && msg['ref']) || @ref || next_ref)
        @docs[@ref] = msg['graph']
        [result]
      when 'set'
        return [toast('No recipe is open')] unless doc

        set(msg)
        [result]
      when 'work_out' then [result(all: true)]
      when 'inspect' then inspect_values(msg)
      when 'thumbnail'
        values = @thumbnail_values&.dig(msg['node']) if msg['ref'] == @ref
        [{ t: 'thumbnail', ticket: msg['ticket'], node: msg['node'], lines: Thumbnail.of(values) }]
      when 'preview', 'zoom', 'bake', 'peek' then []
      when 'tags' then [{ t: 'tags', node: msg['node'], items: %w[Walls Posts Untagged] }]
      when 'cut', 'sheets', 'save_pack', 'film' then [toast('Files are saved inside SketchUp only')]
      when 'pick', 'dimension' then [toast('Picking works inside SketchUp only')]
      when 'export', 'import' then [toast('Files are handled by the browser here')]
      when 'help' then [toast("SketchUp opens #{Help.url(msg['page'], sketchup: '27.0.0')}", 'info')]
      else commands(msg)
      end
    rescue CricketError => e
      [told({ ok: false, ms: 0, error: e.message, nodes: {}, parts: [], stats: {} })]
    end

    private

    # One browser page at a time works here: the one that was loaded last, or that took over. Another one changes nothing, or it
    # would undo what Freeze holds and mix its changes with these. => what to answer instead, or nil to go on.
    # Messages without a tab, from tests and other tools, are always taken.
    def from_tab(msg)
      tab = msg['tab'] or return
      if @tab.nil? || %w[ready take_over].include?(msg['t'])
        @tab = tab
        @edit = 0
      end
      return { t: 'elsewhere' } unless tab == @tab
      return { t: 'resend' } if %w[set work_out].include?(msg['t']) && (msg['ref'] != @ref || !doc)
      return unless %w[graph set].include?(msg['t']) && msg['edit']
      return { t: 'refused', edit: @edit } if msg['edit'] < @edit

      @edit = msg['edit']
      nil
    end

    # A message that puts another recipe on the screen brings the one that is there now along: {ref, graph, changed}. After a restart it
    # is not known here, and a change may not have arrived. 'changed' says whether the page has one that got no result.
    # => what to tell, or nil
    def keep(msg)
      ref, graph, changed = msg['keep'].values_at('ref', 'graph', 'changed') if msg['keep'].is_a?(Hash)
      return unless ref.is_a?(String) && recipe?(graph)

      name = graph['name']
      if msg['t'] != 'take_over'
        @docs[ref] = graph if changed || !@docs[ref]
        return
      elsif !@docs[ref]
        @docs[ref] = graph
      elsif changed && @docs[ref] != graph
        # Another tab was at work on the same recipe, and its work counts.
        name = "#{name} (kept)"
        @docs[next_ref] = graph.merge('name' => name) unless @docs.value?(graph.merge('name' => name))
      else return
      end
      toast("What you had here is in the list of recipes as '#{name}'", 'info')
    end

    def recipe?(data) = data.is_a?(Hash) && data['nodes'].is_a?(Array) && data['nodes'].all? { |n| n.is_a?(Hash) && n['id'].is_a?(String) && n['type'].is_a?(String) }

    def switch_to(ref)
      return if ref == @ref

      @ref = ref
      @evaluator.kept.clear # it belongs to another recipe
    end

    # A result, with what it belongs to.
    def told(report)
      { t: 'result', rev: @rev, run: @run += 1, server: @server, ref: @ref }.merge(@given ? { edit: @given } : {}, report)
    end

    def commands(msg)
      (doc ? run : [nil, nil]).then { |g, r| CanvasCommands.call(msg, r, g) } || [toast("Unknown message '#{msg['t']}'")]
    rescue CricketError => e
      [toast(e.message)]
    end

    def doc = @docs[@ref]
    def next_ref = "doc-#{@server}-#{@count += 1}"
    def toast(text, level = 'error') = { t: 'toast', level: level, text: text }

    def examples
      @folders.flat_map { |f| Dir[File.join(f, '*.json')].sort }.to_h { |f| [File.basename(f, '.json'), f] }
    end

    def init
      list = examples.map do |id, file|
        h = JSON.parse(File.read(file, encoding: 'UTF-8'))
        png = file.sub(/json\z/, 'png')
        { id: id, name: h['name'] || id, doc: h['doc'], preview: ExamplePreview.rows(h) }.merge(File.exist?(png) ? { image: "/examples/#{id}.png" } : {})
      end
      { t: 'init', nodes: Registry.specs, categories: Registry::CATEGORIES, examples: list, library: Library.all, scripts: Script.shelf, version: VERSION, host: 'dev', compiled: Compiled.on? || Compiled.reason }
    end

    def components
      { t: 'components', items: @docs.map { |ref, g| { ref: ref, name: g['name'], recipe: g['name'], active: ref == @ref } } }
    end

    def open_doc(data)
      switch_to(next_ref)
      @docs[@ref] = data
      [graph_message, result, components]
    end

    # A recipe from a file stays as it is, also what this version does not know. The one that is open now stays when it is no recipe.
    def open_file(data)
      good = recipe?(data)
      begin
        sound(data) if good
      rescue StandardError
        good = false
      end
      good ? open_doc(data) : [toast('This file is not a Cricket recipe')]
    end

    def graph_message = { t: 'graph', graph: doc, ref: @ref, rev: @rev, origin: 'open' }

    def set(msg)
      node = doc['nodes'].find { |n| n['id'] == msg['node'] } or raise CricketError, "There is no node '#{msg['node']}'"
      inputs = (node['inputs'] ||= {})
      msg['value'].nil? ? inputs.delete(msg['input']) : inputs[msg['input']] = msg['value']
    end

    # Unknown nodes and ports are reported on the node and left out, so the rest still runs.
    def sound(data)
      lost = {}
      known = Graph.load(data.merge('nodes' => []))
      nodes = data['nodes'].filter_map do |n|
        spec = known.spec(n['type'])
        next (lost[n['id']] = "There is no node type '#{n['type']}'") && nil unless spec

        odd = (n['inputs'] || {}).keys.reject { |k| spec.inputs.key?(k.to_sym) }
        lost[n['id']] = "#{spec.name} has no input '#{odd.first}'" if odd.any?
        n.merge('inputs' => (n['inputs'] || {}).except(*odd))
      end
      [Graph.load(data.merge('nodes' => nodes)), lost]
    end

    def run(all: false)
      graph, lost = sound(doc)
      [graph, @evaluator.run(graph, later: all ? false : :click, hold: true), lost]
    end

    def result(all: false)
      graph, res, lost = run(all: all)
      @thumbnail_values = res.values
      report = Report.build(graph, res, stats: stats(res.parts))
      lost.each { |id, text| report[:nodes][id] = { ms: 0, error: text } }
      report[:ok] = false if lost.any?
      told(report)
    end

    def stats(parts)
      faces = copies = 0
      parts.each do |p|
        p.geometry.each do |g|
          case g
          when Mesh then faces += g.faces.size
          when Surface then faces += (g.rows.size - 1) * (g.rows.first.size - 1)
          when Instance
            copies += 1
            faces += FrameTools.bake(g).grep(Mesh).sum { |s| s.faces.size }
          end
        end
      end
      { faces: faces, copies: copies }
    end

    def inspect_values(msg)
      return [] unless doc

      graph, res, = run(all: true)
      return [] if graph[msg['node']].nil?

      value = @evaluator.values_of(msg['node'], res, graph) { Context.new }&.dig(msg['port'].to_s.to_sym)

      value = value.geometry if value.is_a?(Part)
      s = Evaluator.summary(value, sample: (msg['limit'] || 100).to_i.clamp(1, 5000))
      [{ t: 'values_of', node: msg['node'], port: msg['port'], items: s[:sample], total: s[:count] }]
    end
  end

  # Just enough HTTP for one person on this computer.
  class DevServer
    UI = File.expand_path('../cricket/ui', __dir__)
    TYPES = { '.html' => 'text/html; charset=utf-8', '.css' => 'text/css; charset=utf-8', '.js' => 'text/javascript; charset=utf-8',
              '.png' => 'image/png', '.svg' => 'image/svg+xml', '.json' => 'application/json' }.freeze
    attr_reader :port

    def initialize(port, extra = nil)
      @folders = [File.expand_path('../cricket/examples', __dir__), extra && File.expand_path(extra)].compact
      @host = DevHost.new(@folders)
      @server = TCPServer.new('127.0.0.1', port)
      @port = @server.addr[1]
      @lock = Mutex.new
    end

    def run
      loop { Thread.new(@server.accept) { |c| serve(c) } }
    rescue IOError, Errno::EBADF, Errno::ENOTSOCK
      nil # closed
    end

    def stop = @server.close

    private

    def serve(client)
      verb, path = client.gets.to_s.split
      return unless path

      headers = {}
      while (line = client.gets) && line != "\r\n"
        k, v = line.split(':', 2)
        headers[k.downcase] = v.to_s.strip
      end
      # Only pages from this server may talk to it.
      return reply(client, 403, 'text/plain', 'Not allowed') unless [nil, "127.0.0.1:#{@port}", "localhost:#{@port}"].include?(headers['host'])
      # Other websites may not send anything here: the canvas can run scripts.
      return reply(client, 403, 'text/plain', 'Not allowed') unless [nil, "http://127.0.0.1:#{@port}", "http://localhost:#{@port}"].include?(headers['origin'])

      if verb == 'POST' && path == '/rpc'
        msg = JSON.parse(client.read(headers['content-length'].to_i).force_encoding('UTF-8'))
        reply(client, 200, TYPES['.json'], JSON.generate(@lock.synchronize { @host.call(msg) }))
      elsif verb == 'POST' && path == '/pack'
        msg = JSON.parse(client.read(headers['content-length'].to_i).force_encoding('UTF-8'))
        reply(client, 200, TYPES['.json'], JSON.generate(@lock.synchronize { @host.pack(msg) }))
      else
        file(client, path)
      end
    rescue JSON::ParserError
      reply(client, 400, 'text/plain', 'Bad JSON')
    rescue Errno::ECONNRESET, Errno::EPIPE, Errno::ECONNABORTED
      nil
    rescue StandardError => e
      warn "#{e.class}: #{e.message}\n  #{e.backtrace.first(4).join("\n  ")}"
      reply(client, 500, 'text/plain', e.message)
    ensure
      client.close
    end

    def file(client, path)
      name = path.split('?').first
      name = '/editor.html' if name == '/'
      base = File.basename(name)
      found = if name.start_with?('/examples/') then @folders.map { |f| File.join(f, base) }.find { |f| File.file?(f) }
              else [File.join(UI, base)].find { |f| File.file?(f) }
              end
      found ? reply(client, 200, TYPES.fetch(File.extname(found), 'application/octet-stream'), File.binread(found)) : reply(client, 404, 'text/plain', 'Not found')
    end

    def reply(client, status, type, body)
      client.write("HTTP/1.1 #{status} OK\r\nContent-Type: #{type}\r\nContent-Length: #{body.bytesize}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n")
      client.write(body)
    end
  end
end

if $PROGRAM_NAME == __FILE__
  server = Cricket::DevServer.new((ARGV[0] || 8787).to_i, ARGV[1])
  puts "Cricket canvas: http://127.0.0.1:#{server.port}/"
  $stdout.flush
  trap('INT') { exit }
  server.run
end
