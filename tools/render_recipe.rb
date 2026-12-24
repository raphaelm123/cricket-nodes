# frozen_string_literal: true

# Draws a recipe without SketchUp.
#   ruby tools/render_recipe.rb recipe.json out.png [--view iso|back|front|right|left|top|"az,el"]
#        [--size 1400x900] [--set node=value ...] [--sheet] [--plain] [--timing]
# Leave out.png away to get the report only. --set takes node=value (a control) or node.input=value.
require 'json'
require 'tmpdir'
require 'rbconfig'
require_relative '../cricket/engine'
require_relative 'export'

module Cricket
  module RenderRecipe
    USAGE = File.readlines(__FILE__)[3, 5].map { |l| l.delete_prefix('# ').delete_prefix('#') }.join

    module_function

    def options(argv)
      o = { view: 'iso', size: '1400x900', set: [], files: [] }
      a = argv.dup
      until a.empty?
        s = a.shift
        case s
        when '--view' then o[:view] = a.shift
        when '--size' then o[:size] = a.shift
        when '--set' then o[:set] << a.shift
        when '--sheet' then o[:sheet] = true
        when '--plain' then o[:plain] = true
        when '--timing' then o[:timing] = true
        when '-h', '--help' then abort USAGE
        when /\A--/ then abort "Unknown option #{s}\n#{USAGE}"
        else o[:files] << s
        end
      end
      abort USAGE if o[:files].empty? || o[:files].size > 2
      abort "The size must look like 1400x900" unless o[:size].to_s.match?(/\A\d{2,5}x\d{2,5}\z/)
      o
    end

    def set(graph, pairs)
      pairs.each do |pair|
        ref, value = pair.to_s.split('=', 2)
        raise CricketError, "--set needs node=value, got '#{pair}'" if value.nil?

        id, input = ref.split('.', 2)
        value = begin
          JSON.parse(value)
        rescue JSON::ParserError
          value
        end
        node = graph.fetch(id)
        graph.set_inputs(node, (input || node.spec.setting) => value)
      end
      graph
    end

    # Text report. Returns the scene, so the caller can draw it.
    def report(graph, result, out: $stdout)
      out.puts "#{graph.name}: #{result.ok? ? 'ok' : 'HAS ERRORS'}, #{graph.nodes.size} nodes, #{result.ms} ms"
      result.errors.each { |id, m| out.puts "  ERROR #{id}: #{m}" }
      result.warnings.each { |id, m| out.puts "  warning #{id}: #{Array(m).join('. ')}" }
      result.times.select { |_, ms| ms > 5 }.sort_by { |_, ms| -ms }.each { |id, ms| out.puts "  #{ms} ms  #{id} (#{graph[id].type})" }
      scene = Export.scene(result.parts)
      scene.parts.each { |q| out.puts "  #{q[:name]}#{" [#{q[:material]}]" if q[:material]}: #{Export.describe(q)}" }
      out.puts "  Whole: #{Export.size(scene.bounds)}, #{scene.triangles} triangles" if scene.bounds
      out.puts '  Nothing to show' if scene.empty?
      scene
    end

    def python = ENV['CRICKET_PYTHON'] || 'python'

    def draw(scene, png, opts, title: nil)
      Dir.mktmpdir('cricket') do |dir|
        file = File.join(dir, 'scene.bin')
        scene.write(file, title: title)
        cmd = [python, File.join(__dir__, 'render.py'), file, png, '--view', opts[:view].to_s, '--size', opts[:size]]
        cmd << '--sheet' if opts[:sheet]
        cmd << '--plain' if opts[:plain]
        cmd << '--timing' if opts[:timing]
        system(*cmd) or raise CricketError, 'The picture could not be drawn'
      end
    end

    def main(argv)
      o = options(argv)
      graph = set(Graph.load(File.read(o[:files][0], encoding: 'UTF-8')), o[:set])
      result = Evaluator.new.run(graph)
      scene = report(graph, result)
      if o[:files][1] && !scene.empty?
        t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        draw(scene, o[:files][1], o, title: graph.name)
        puts "  Drew #{o[:files][1]} in #{(Process.clock_gettime(Process::CLOCK_MONOTONIC) - t).round(1)} s"
      end
      result.ok? ? 0 : 1
    rescue CricketError, JSON::ParserError, SystemCallError => e
      warn "Cannot draw this recipe: #{e.message}"
      2
    end
  end
end

exit Cricket::RenderRecipe.main(ARGV) if $PROGRAM_NAME == __FILE__
