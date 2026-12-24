# frozen_string_literal: true

module Cricket
  # What the canvas can ask for that changes a recipe and needs nothing from SketchUp.
  # Used by su/editor.rb and by tools/dev_server.rb.
  module CanvasCommands
    module_function

    # => messages for the canvas, or nil when it is something else. result: what the recipe gave last. The block gives
    # the things in the model that a recipe uses.
    def call(msg, result = nil, graph = nil)
      case msg['t']
      when 'expose'
        g = Graph.load(msg['graph'])
        x = g.expose('id' => msg['node'], 'input' => msg['input'])
        [changed(g, x.ids, x.text)]
      when 'pack' then pack(msg)
      when 'unpack'
        g = Graph.load(msg['graph'])
        name = g.fetch(msg['node']).title
        ids = Blocks.unpack(g, msg['node'])
        [changed(g, ids, "'#{name}' is separate nodes again. Change them, then make a node with the same name")]
      when 'save_node'
        had = Library.save(Graph.load(msg['graph']), msg['type'])
        [library, toast(had ? 'Replaced it in My nodes' : 'Saved in My nodes, ready for every recipe')]
      when 'remove_node'
        Library.remove(msg['type'])
        [library, toast('Taken out of My nodes. Recipes that use it keep their own copy')]
      when 'use_library' then use_library(msg)
      when 'script' then script(msg)
      when 'save_script' then save_script(msg)
      when 'draft' then draft(msg, result)
      when 'table' then [table(msg)]
      when 'page' then [page(msg, result, graph)]
      when 'search' then search(msg, block_given? ? ->(g) { yield g } : ->(_) { Context.new })
      end
    end

    # One page of a Drawing sheet, to show on its node.
    def page(msg, result, graph)
      answer = { t: 'page', node: msg['node'] }
      set = [result&.values&.dig(msg['node'], :drawing)].flatten.compact
      return answer.merge(names: [], text: 'Repair this node first') if set.empty?

      paper = Paper.new(set[0], result.parts, graph)
      k = msg['page'].to_i.clamp(0, paper.names.size - 1)
      answer.merge(names: paper.names, page: k, svg: paper.svg(k))
    rescue CricketError => e
      answer.merge(names: [], text: e.message)
    end

    # A chosen file, sent by the canvas. Its content goes into the recipe.
    def table(msg)
      g = Graph.load(msg['graph'])
      n = g.fetch(msg['node'])
      raise CricketError, 'Only a node of type table_file can hold a table' unless n.type == 'table_file'

      n.inputs['data'] = TableFile.read(msg['data'].to_s.unpack1('m'), msg['name'].to_s)
      n.inputs['name'] = msg['name'].to_s
      changed(g, [n.id], "Read #{msg['name']}")
    rescue CricketError => e
      toast(e.message, 'error')
    end

    def changed(graph, ids, text) = { t: 'exposed', graph: graph.to_h, ids: ids, text: text }
    def toast(text, level = 'info') = { t: 'toast', level: level, text: text }
    def library = { t: 'library', items: Library.all, scripts: Script.shelf }

    def pack(msg)
      g = Graph.load(msg['graph'])
      id, others = Blocks.pack(g, msg['ids'], msg['name'])
      type = g[id].type
      name = g.blocks[type]['name']
      text = "#{name} is now one node"
      text += ". #{others} other #{others == 1 ? 'copy' : 'copies'} changed with it" if others.positive?
      return [changed(g, [id], text)] if Library.same?(g, type)
      # Never over an older one without being asked.
      return [changed(g, [id], "#{text}. My nodes has a different #{name}: right-click it and choose Save to My nodes to replace that")] if Library.all.key?(type)

      Library.save(g, type)
      [library, changed(g, [id], "#{text}, and it is in My nodes for other recipes")]
    end

    # The person wrote or read this code on the canvas and pressed the button: that is the leave to run it.
    def script(msg)
      g = Graph.load(msg['graph'])
      id = Script.write(g, msg['script'].merge('id' => msg['node']))
      Script.allow(g.blocks[g[id].type]['code'])
      type = g[id].type
      others = g.nodes.each_value.count { |n| n.type == type } - 1
      [{ t: 'script_ok', node: id }, changed(g, [id], "#{g[id].spec.name} is ready#{". #{others} other #{others == 1 ? 'copy' : 'copies'} changed with it" if others.positive?}")]
    rescue CricketError => e
      [{ t: 'script_bad', text: e.message }]
    end

    # Keeps a script among the person's own nodes, also when it is not in any recipe yet. They see the code, so it may run.
    def save_script(msg)
      g = Graph.new('Script')
      id = Script.write(g, msg['script'].except('id'))
      type = g[id].type
      code = g.blocks[type]['code']
      return [{ t: 'script_kept', text: 'It is in My scripts already', type: type }] if Library.same?(g, type) && Script.allowed?(code)
      if Library.all.key?(type) && !Library.same?(g, type) && !msg['replace']
        return [{ t: 'script_ask', text: "My scripts has another '#{g.blocks[type]['name']}'. Press Save again to replace it, or give this one a new name" }]
      end

      Script.allow(code)
      had = Library.save(g, type)
      [library, { t: 'script_kept', text: had ? 'Replaced it in My scripts' : 'Saved in My scripts, ready for every recipe', type: type }]
    rescue CricketError => e
      [{ t: 'script_bad', text: e.message }]
    end

    def use_library(msg)
      g = Graph.load(msg['graph'])
      type = msg['type']
      blocks = Library.all[type] or raise CricketError, 'This node is not in My nodes'
      blocks.each { |id, b| g.define_block(id, b) }
      same = g.nodes.each_value.select { |n| blocks.key?(n.type) }
      same.each { |n| Blocks.refit(g, n) }
      [changed(g, same.select { |n| n.type == type }.map(&:id), 'Now the same as in My nodes')]
    end

    # do: start, more, stop or longer. The canvas asks for each slice itself.
    def search(msg, context)
      answer = case msg['do']
               when 'start'
                 g = Graph.load(msg['graph'])
                 Searching.start(:canvas, g, goal: msg['node'], context: context.(g))
               when 'stop' then Searching.stop(:canvas)
               when 'longer' then Searching.longer(:canvas)
               else Searching.more(:canvas)
               end
      [answer.merge(run: msg['run'])]
    rescue CricketError => e
      [{ t: 'search', node: msg['node'], run: msg['run'], done: true, error: e.message }]
    end

    def draft(msg, result)
      g = Graph.load(msg['graph'])
      Draft.switch(g, msg['on'], result)
      names = Draft.skipped(g).map { |id| g[id].inputs['name'].then { |n| n.is_a?(String) ? n : g[id].title } }
      text = if !msg['on'] then 'Full detail is back'
             elsif names.empty? then 'Draft is on. This recipe is light enough to show everything'
             else "Draft is on. Left out for now: #{names.join(', ')}"
             end
      [changed(g, [], text)]
    end
  end
end
