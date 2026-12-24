# frozen_string_literal: true

# Runs the Cricket engine for the MCP server when SketchUp is not open.
# Reads one JSON request {method, params} from standard input, writes one JSON reply.
#   nodes                      -> [node specs]
#   check {graph, scene?}      -> { problems, report, parts }; scene: file for tools/render.py
#   inspect {graph, node, port?, limit?} -> same shape as the bridge
require 'json'
$stdin.set_encoding('UTF-8')
$stdout.set_encoding('UTF-8')
real = $stdout.dup
$stdout.reopen($stderr) # stray prints must not end up in the reply

reply = begin
  require_relative '../cricket/engine'
  require_relative '../tools/export'
  include Cricket # rubocop:disable Style/MixinUsage

  req = JSON.parse($stdin.read)
  par = req['params'] || {}
  result = case req['method']
           when 'nodes' then Registry.specs + Library.specs
           when 'check'
             g = Graph.load(par['graph'])
             r = Evaluator.new.run(g)
             scene = Export.scene(r.parts)
             scene.write(par['scene'], title: g.name) if par['scene'] && !scene.empty?
             { problems: g.problems, report: Report.build(g, r), empty: scene.empty?,
               size: scene.bounds && Export.size(scene.bounds),
               parts: scene.parts.map { |q| { name: q[:name], material: q[:material], text: Export.describe(q) } } }
           when 'inspect'
             g = Graph.load(par['graph'])
             n = g.fetch(par['node'])
             r = Evaluator.new.run(g, only: n.id)
             vals = r.values[n.id] or raise CricketError, "#{n.id} has no result: #{r.errors[n.id] || r.errors[:graph]}"
             ports = par['port'] ? [par['port'].to_sym] : n.spec.outputs.keys
             { node: n.id, outputs: ports.to_h { |o| s = Report.output(vals[o], par['limit'] || 20); [o, s.except(:sample).merge(values: s[:sample])] } }
           else raise CricketError, "Unknown method '#{req['method']}'"
           end
  { ok: true, result: result }
rescue Cricket::CricketError => e
  { ok: false, error: e.message }
rescue JSON::ParserError => e
  { ok: false, error: "That was not valid JSON: #{e.message.lines.first}" }
rescue ScriptError, StandardError => e
  { ok: false, crash: true, error: "The Cricket engine failed: #{e.message.lines.first&.strip} (#{File.basename(e.backtrace&.first.to_s)})" }
end
real.puts JSON.generate(reply)
