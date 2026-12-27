# frozen_string_literal: true

module Cricket
  # Saves what a Cutting file node made: from the button in Entity Info or on the canvas, or for Claude.
  module CutFiles
    PREFIX = 'cricket_cut_'
    TYPE = 'cut_file'

    module_function

    def nodes(graph) = graph.nodes.each_value.select { |n| n.type == TYPE }

    def sheet(d, id)
      r = Host.for_files(d)
      raise CricketError, "#{id}: #{r.errors[id]}" if r&.errors&.key?(id)

      r&.values&.dig(id, :file) or raise CricketError, "'#{id}' is not a Cutting file node with a result"
    end

    # A node inside a list gives a list; the file then holds all of it.
    def text(d, id, kind)
      s = [sheet(d, id)].flatten.compact
      raise CricketError, 'This node makes several files at once. Give it one list of parts' if s.size > 1

      s[0].text(kind)
    end

    def save(d, id)
      n = Host.graph(d)[id] or raise CricketError, "There is no node '#{id}'"
      name = "#{n.label || d.name}".gsub(/[^\w -]/, '').strip
      text(d, id, 'dxf') # says what is wrong before asking for a name
      file = UI.savepanel('Save for cutting (.dxf or .svg)', nil, "#{name.empty? ? 'parts' : name}.dxf") or return
      file += '.dxf' unless file.match?(/\.(dxf|svg)\z/i)
      File.binwrite(file, text(d, id, File.extname(file)))
      file
    rescue CricketError, SystemCallError => e
      UI.messagebox("The file is not saved. #{e.message}")
      nil
    end
  end
end
