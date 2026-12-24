# frozen_string_literal: true

# Writes docs/NODES.md from the node registry:  ruby tools/node_docs.rb [out.md]
# With --list, prints one short line per node instead.
require 'json'
require_relative '../cricket/engine'

module Cricket
  module NodeDocs
    module_function

    def value(v) = v.is_a?(String) ? "`\"#{v}\"`" : "`#{JSON.generate(v)}`"
    def kind(p) = { item: '', list: 'list of ', grid: 'grid of ', tree: 'any nesting of ' }[p.access] + p.type.to_s
    def cell(s) = s.to_s.gsub('|', '\\|').gsub("\n", ' ')

    def input(p)
      notes = []
      notes << p.doc if p.doc
      notes << "One of #{p.options.reject { |o| o.to_s.empty? }.join(', ')}." if p.options && !p.gallery
      notes << 'One of the list below.' if p.gallery
      notes << (p.min && p.max ? "#{p.min} to #{p.max}." : p.min ? "At least #{p.min}." : "At most #{p.max}.") if p.min || p.max
      notes << 'Typed in, not wired.' unless p.wire
      default = if p.required then '**required**'
                elsif p.default.nil? || p.default == '' then ''
                else value(p.default)
                end
      "| `#{p.name}` | #{kind(p)} | #{cell(default)} | #{cell(notes.map { |n| n.end_with?('.', '?') ? n : "#{n}." }.join(' '))} |"
    end

    def node(n)
      out = ["### `#{n.id}` #{n.name}", '', n.doc.to_s, '']
      if n.inputs.any?
        out << '| Input | Type | Default | Notes |' << '|---|---|---|---|'
        n.inputs.each_value { |p| out << input(p) }
        out << ''
      end
      n.inputs.each_value.select(&:gallery).each do |p|
        asks = p.gallery.choices.each_value.any? { |c| c.asks.any? }
        out << "| #{p.label} | What it does |#{' Inputs |' if asks}" << "|---|---|#{'---|' if asks}"
        p.gallery.choices.each_value { |c| out << "| #{cell(c.name)} | #{cell(c.note)} |#{" #{c.asks.map { |k, (l, d, u)| "`#{k}` #{cell(l)}#{" (#{u})" if u} = #{d}" }.join(', ')} |" if asks}" }
        out << ''
      end
      outs = n.outputs.values.map { |p| "`#{p.name}` #{kind(p)}#{" (#{p.doc.sub(/\.\z/, '')})" if p.doc}" }
      out << "Gives: #{outs.join('; ')}" << ''
    end

    def text
      all = Registry.nodes.values
      out = ['# Cricket nodes', '', "#{all.size} nodes. Made by `ruby tools/node_docs.rb`; do not edit by hand.",
             'How recipes and lists work is in [RECIPES.md](RECIPES.md).', '']
      groups = Registry::CATEGORIES.filter_map { |c| (l = all.select { |n| n.category == c }).any? && [c, l.sort_by(&:id)] }
      groups.each { |c, l| out << "- [#{c}](##{c.downcase}): #{l.map { |n| "`#{n.id}`" }.join(' ')}" }
      groups.each { |c, l| out << '' << "## #{c}" << ''; l.each { |n| out.concat(node(n)) } }
      "#{out.join("\n").strip}\n"
    end

    def list
      Registry.nodes.values.sort_by { |n| [Registry::CATEGORIES.index(n.category), n.id] }.map do |n|
        a = ->(p) { "#{p.name}#{{ list: '[]', grid: '[][]', tree: '*' }[p.access]}:#{p.type}#{'!' if p.respond_to?(:required) && p.required}" }
        "#{n.category[0, 4]} #{n.id}(#{n.inputs.values.map(&a).join(', ')}) -> #{n.outputs.values.map(&a).join(', ')}"
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  if ARGV.delete('--list')
    puts Cricket::NodeDocs.list
  else
    file = ARGV[0] || File.join(__dir__, '..', 'docs', 'NODES.md')
    File.write(file, Cricket::NodeDocs.text)
    puts "Wrote #{Cricket::Registry.nodes.size} nodes to #{File.expand_path(file)}"
  end
end
