# frozen_string_literal: true

require 'socket'
require 'json'
require 'securerandom'
require 'fileutils'
require 'tmpdir'

module Cricket
  # Lets the MCP server on this computer talk to SketchUp. One JSON object per line over
  # 127.0.0.1; every request must carry the token from the registry file. Polled from a
  # timer so that all work happens on SketchUp's main thread. No request can run code.
  class Bridge
    PORTS = (9890..9909)
    DIR = File.join(ENV['LOCALAPPDATA'] || Dir.tmpdir, 'cricket', 'bridges')
    VIEWS = { 'iso' => [[-1, -1.3, 0.8], [0, 0, 1]], 'top' => [[0, 0, 1], [0, 1, 0]], 'front' => [[0, -1, 0], [0, 0, 1]],
              'back' => [[0, 1, 0], [0, 0, 1]], 'left' => [[-1, 0, 0], [0, 0, 1]], 'right' => [[1, 0, 0], [0, 0, 1]] }.freeze

    attr_reader :port

    def start
      return if @server

      PORTS.each do |p|
        @server = TCPServer.new('127.0.0.1', p)
        @port = p
        break
      rescue SystemCallError
        next
      end
      return Cricket.log('No free port for the MCP bridge') unless @server

      @token = SecureRandom.hex(16)
      @clients = {}
      FileUtils.mkdir_p(DIR)
      File.write(file, JSON.generate(port: @port, pid: Process.pid, token: @token, started: Time.now.to_i, version: VERSION))
      @timer = UI.start_timer(0.05, true) { tick }
    end

    def stop
      UI.stop_timer(@timer) if @timer
      @clients&.each_key { |s| s.close rescue nil } # rubocop:disable Style/RescueModifier
      @server&.close
      @server = @timer = nil
      File.delete(file) if @port && File.exist?(file)
    end

    private

    def file = File.join(DIR, "#{@port}.json")

    def tick
      return if @busy

      @busy = true
      while (s = @server.accept_nonblock(exception: false)).is_a?(TCPSocket)
        @clients[s] = String.new(encoding: Encoding::BINARY)
      end
      @clients.keys.each { |c| serve(c) }
    rescue StandardError => e
      Cricket.log(e)
    ensure
      @busy = false
    end

    def serve(sock)
      data = sock.read_nonblock(1 << 20, exception: false)
      return if data == :wait_readable
      return drop(sock) if data.nil?

      buf = @clients[sock] << data
      return drop(sock) if buf.bytesize > 32_000_000

      while (i = buf.index("\n"))
        line = buf.slice!(0..i).force_encoding(Encoding::UTF_8).strip
        sock.write("#{answer(line)}\n") unless line.empty?
      end
    rescue IOError, SystemCallError
      drop(sock)
    end

    def drop(sock)
      @clients.delete(sock)
      sock.close
    rescue IOError
      nil
    end

    def answer(line)
      req = JSON.parse(line)
      id = req['id']
      raise CricketError, 'Wrong token' unless req['token'].to_s == @token

      name = "do_#{req['method']}"
      raise CricketError, "Unknown method '#{req['method']}'" unless req['method'].to_s.match?(/\A[a-z_]+\z/) && respond_to?(name, true)

      JSON.generate(id: id, ok: true, result: send(name, req['params'] || {}))
    rescue JSON::ParserError
      JSON.generate(id: nil, ok: false, error: 'That was not JSON')
    rescue CricketError => e
      JSON.generate(id: id, ok: false, error: e.message)
    rescue StandardError => e
      Cricket.log(e)
      JSON.generate(id: id, ok: false, error: "#{e.class}: #{e.message}")
    end

    def full(d)
      Host.ready(d)
      { ref: Host.ref(d), name: d.name, report: Host.report(d) }
    end

    def do_status(_p)
      m = Host.model
      { version: VERSION, sketchup: Sketchup.version, model: m.title.empty? ? 'Untitled' : m.title,
        components: Host.all.size, active: (d = Host.selected_definition || Host.current) && Host.ref(d) }
    end

    def do_nodes(_p) = Registry.specs + Library.specs
    def do_components(_p) = Host.all.map { |d| Host.info(d) }
    def do_create(p) = full(Host.create(p['graph'], position: p['position'], name: p['name'])).tap { Editor.follow }

    def do_get(p)
      d = Host.find(p['ref'])
      { ref: Host.ref(d), name: d.name, graph: Host.graph(d).to_h }
    end

    def do_edit(p)
      d = Host.find(p['ref'])
      r = Host.edit(d, p['ops'] || [])
      Editor.follow('mcp')
      { ref: Host.ref(d), graph: Host.graph(d).to_h, report: r }
    end

    def do_replace(p)
      d = Host.find(p['ref'])
      r = Host.replace(d, Host.keep_pictures(d, Graph.load(p['graph'])))
      Editor.follow('mcp')
      { ref: Host.ref(d), report: r }
    end

    def do_check(p)
      g = Graph.load(p['graph'])
      { problems: g.problems, report: Report.build(g, Evaluator.new.run(g)) }
    end

    def do_set(p)
      d = Host.find(p['ref'])
      { ref: Host.ref(d), report: Host.set_values(d, p['values'] || {}).tap { Editor.follow('mcp') } }
    end

    def do_inspect(p)
      d = Host.find(p['ref'])
      Host.report(d)
      n = Host.graph(d).fetch(p['node'])
      vals = Host.values_of(d, n.id) or raise CricketError, "#{n.id} has no result: #{Host.state(d).result&.errors&.dig(n.id) || ('a Data gate before it is off' if Host.report(d).dig(:nodes, n.id, :later) == 'gate')}"
      ports = p['port'] ? [p['port'].to_sym] : n.spec.outputs.keys
      { node: n.id, outputs: ports.to_h { |o| s = Report.output(vals[o], (p['limit'] || 20).clamp(1, 500)); [o, s.except(:sample).merge(values: s[:sample])] } }
    end

    def do_variant(p)
      d = Host.find(p['ref'])
      full(Host.variant(d, values: p['values'] || {}, position: p['position'], name: p['name'], state: p['state'])).tap { Editor.follow }
    end

    # Slices of a quarter of a second, so that SketchUp stays alive while Claude waits.
    def do_search(p)
      return Searching.more(:claude) if p['do'] == 'more'

      d = Host.find(p['ref'])
      g = Host.graph(d)
      Searching.start(:claude, g, goal: p['goal'], controls: p['controls'], seconds: p['seconds'], context: Shapes.context(d, g))
    end

    def do_bake(p)
      d = Host.find(p['ref'])
      name = d.name
      p['replace'] ? Bake.replace(d) : Bake.copy(d)
      { name: name, replaced: p['replace'] ? true : false }
    end

    def do_cut_file(p)
      d = Host.find(p['ref'])
      ids = CutFiles.nodes(Host.graph(d)).map(&:id)
      raise CricketError, 'This recipe has no node of type cut_file. Add one first' if ids.empty?
      raise CricketError, "Say which node: #{ids.join(', ')}" if p['node'].nil? && ids.size > 1

      id = p['node'] || ids[0]
      { node: id, text: CutFiles.text(d, id, p['kind']), report: CutFiles.sheet(d, id).report }
    end

    # Only makes a new folder; what exists stays as it is.
    def do_save_pack(p)
      d = Host.find(p['ref'])
      ids = PackWindow.exports(Host.graph(d)).map(&:id)
      raise CricketError, 'This recipe has no Export node. Add how_made (parts and how they are made), then export with made wired to it' if ids.empty?
      raise CricketError, "Say which node: #{ids.join(', ')}" if p['node'].nil? && ids.size > 1

      PackWindow.save(d, PackWindow.of_node(d, p['node'] || ids[0]), p['folder'], node: p['node'] || ids[0])
    end

    def do_examples(_p) = Host.examples
    def do_example(p) = full(Host.create(Host.example(p['id']), position: p['position'])).tap { Editor.follow }
    def do_remove(p) = { removed: Host.remove(Host.find(p['ref'])) }

    def do_open_editor(p)
      Editor.open(p['ref'] || Host.all.any? ? Host.find(p['ref']) : nil)
      { opened: true }
    end

    def do_screenshot(p)
      m = Host.model
      v = m.active_view
      target = p['ref'] ? Host.find(p['ref']).instances : nil
      raise CricketError, 'That component is not placed in the model, so there is nothing to show' if target && target.empty?
      w = (p['width'] || 1200).clamp(200, 3000)
      h = (p['height'] || 800).clamp(200, 3000)
      if (dir = VIEWS[p['view']])
        b = target ? target.each_with_object(Geom::BoundingBox.new) { |i, x| x.add(i.bounds) } : m.bounds
        v.camera = fitted_camera(b, dir, p['view'] == 'iso', w.to_f / h)
      elsif target
        v.zoom(target)
      end
      f = File.join(Dir.tmpdir, "cricket_#{Process.pid}.png")
      v.write_image(filename: f, width: w, height: h, antialias: true)
      { png: [File.binread(f)].pack('m0') }
    ensure
      File.delete(f) if f && File.exist?(f)
    end

    # A camera that shows the whole box, just filling a picture of the given shape.
    def fitted_camera(box, dir, perspective, aspect)
      back = Geom::Vector3d.new(*dir[0]).normalize
      up = Geom::Vector3d.new(*dir[1])
      right = (up * back).normalize
      top = back * right
      c = box.center
      corners = (0..7).map { |i| c.vector_to(box.corner(i)) }
      tall = Math.tan(15.degrees) * 0.97
      far = corners.map { |q| (q % back) + [(q % top).abs / tall, (q % right).abs / (tall * aspect)].max }.max
      far = [far, box.diagonal, 1.0].max
      cam = Sketchup::Camera.new(c.offset(back, far), c, up, perspective, 30.0)
      cam.height = [corners.map { |q| [(q % top).abs, (q % right).abs / aspect].max }.max * 2.15, 0.1].max unless perspective
      cam
    end
  end
end
