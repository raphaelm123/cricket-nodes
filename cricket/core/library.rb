# frozen_string_literal: true

require 'json'
require 'fileutils'

module Cricket
  # "My nodes": the person's own nodes, one small file each, ready for every recipe on this computer.
  module Library
    module_function

    def folder = ENV['CRICKET_NODES'] || File.join(ENV['APPDATA'] || File.join(Dir.home, '.config'), 'Cricket', 'nodes')

    # { "my:bolt" => { "my:bolt" => definition, "my:thread" => a node it uses } }
    def all
      files = Dir.exist?(folder) ? Dir.children(folder).select { |f| f.end_with?('.json') }.sort : []
      stamp = files.map { |f| [f, File.mtime(File.join(folder, f)).to_f] }
      return @all if @all && @stamp == stamp

      @stamp = stamp
      @all = files.filter_map { |f| read(File.join(folder, f)) }.to_h
    rescue SystemCallError
      @all || {}
    end

    # A file that cannot be used is left alone and not shown.
    def read(path)
      h = JSON.parse(File.read(path, encoding: 'UTF-8'))
      blocks = Blocks.read(h['blocks'])
      g = Graph.new
      g.share(blocks)
      Blocks.used(g, [h['id']]).each_key { |id| Blocks.type(id, blocks[id]); g.block_nodes(id) }
      [h['id'], blocks] if blocks[h['id']]
    rescue JSON::ParserError, SystemCallError, CricketError, KeyError, NoMethodError, TypeError
      nil
    end

    def path(id) = File.join(folder, "#{id.delete_prefix(Blocks::PREFIX)}.json")

    # => true when it replaced another one
    def save(graph, type)
      raise CricketError, "This recipe has no node of your own called '#{type}'" unless graph.blocks[type]

      had = all.key?(type)
      FileUtils.mkdir_p(folder)
      File.write(path(type), JSON.pretty_generate('cricket' => 1, 'id' => type, 'blocks' => Blocks.used(graph, [type])), encoding: 'UTF-8')
      @all = nil
      had
    end

    def remove(type)
      raise CricketError, "'#{type}' is not in My nodes" unless all.key?(type)

      File.delete(path(type))
      @all = nil
    end

    def same?(graph, type) = all[type] == JSON.parse(JSON.generate(Blocks.used(graph, [type])))

    # For the canvas and the MCP.
    def specs = all.map { |id, blocks| Blocks.type(id, blocks[id]).spec }
  end
end
