# frozen_string_literal: true

module Cricket
  # Brings a table into a recipe: from the button in Entity Info, or for Claude. The canvas reads the file itself.
  module TableChooser
    PREFIX = 'cricket_table_'
    TYPES = 'Tables|*.xlsx;*.xlsm;*.csv;*.tsv;*.txt||'

    module_function

    def nodes(graph) = graph.nodes.each_value.select { |n| n.type == 'table_file' }

    def choose(definition, id)
      file = UI.openpanel('Choose a table', nil, TYPES) or return
      Host.edit(definition, [{ 'op' => 'table', 'id' => id, 'file' => file }])
      Editor.show(definition, 'table') if Editor.visible? && Host.current == definition
    rescue CricketError => e
      UI.messagebox(e.message)
    rescue StandardError => e
      Cricket.log(e)
      UI.messagebox("This table cannot be read: #{e.message}")
    end

    def load(node, path)
      raise CricketError, "Only a node of type table_file can hold a table. #{node.id} is of type #{node.type}" unless node.type == 'table_file'

      path = path.to_s
      raise CricketError, 'Give the full path of a file on this computer, such as C:/lists/parts.xlsx' unless path.match?(%r{\A(?:[A-Za-z]:[/\\]|/(?!/))})
      raise CricketError, "There is no file '#{path}'" unless File.file?(path)
      raise CricketError, "'#{File.basename(path)}' is too large. Keep only the table you need" if File.size(path) > TableFile::MOST_BYTES

      node.inputs['data'] = TableFile.read(File.binread(path), File.basename(path))
      node.inputs['name'] = File.basename(path)
    end

    # Claude sees "(kept ...)" in place of a long table, so a recipe that comes back like that keeps what was there.
    def keep(old, graph)
      nodes(graph).each do |n|
        next unless n.inputs['data'].is_a?(String) && n.inputs['data'].start_with?('(kept')

        was = old[n.id]&.inputs&.fetch('data', nil)
        was ? n.inputs['data'] = was : n.inputs.delete('data')
      end
    end
  end
end
