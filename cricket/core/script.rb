# frozen_string_literal: true

require 'digest'
require 'fileutils'
require 'ripper'
require_relative 'guard'

module Cricket
  # Nodes written in Ruby. They are nodes of the person's own whose definition has "code" in place of nodes:
  #   "my:zigzag": { "name": "Zigzag", "nodes": [], "code": "...", "inputs": [...], "outputs": [...] }
  # A script can do anything on this computer, so code runs only when the person wrote it on the canvas here, or read it
  # and pressed Allow. That is kept on this computer, never in the recipe. What Claude writes waits for that too.
  module Script
    SECONDS = 30
    LONGEST = 200_000
    WAITS = 'This script did not come from this canvas. Open it, read it, and press Allow if you trust it'
    WORDS = %w[alias and begin break case class def defined do else elsif end ensure false for if in module next nil not or redo rescue retry return self
               super then true undef unless until when while yield __method__ __FILE__ __LINE__ __ENCODING__].freeze
    ACCESS = %w[item list grid tree].freeze

    module_function

    # ---- leave to run -----------------------------------------------------------

    def file = File.join(Library.folder, 'allowed scripts.txt')
    def mark(code) = Digest::SHA256.hexdigest(code.to_s.gsub("\r\n", "\n"))

    def allowed?(code)
      stamp = File.exist?(file) ? File.mtime(file).to_f : 0
      unless @list && @stamp == [file, stamp]
        @list = File.exist?(file) ? File.readlines(file, chomp: true).to_h { |l| [l[/\A\h{64}/], true] } : {}
        @stamp = [file, stamp]
      end
      m = mark(code)
      @list.key?(m) || shipped.key?(m)
    rescue SystemCallError
      false
    end

    # Only from the canvas, where the person sees the code.
    def allow(code)
      return if allowed?(code)

      FileUtils.mkdir_p(File.dirname(file))
      File.open(file, 'a', encoding: 'UTF-8') { |f| f.puts(mark(code)) }
      @list = nil
    end

    # The scripts in the examples that come with Cricket.
    def shipped
      @shipped ||= Dir[File.expand_path('../examples/*.json', __dir__)].each_with_object({}) do |f, h|
        text = File.read(f, encoding: 'UTF-8')
        next unless text.include?('"code"')

        (JSON.parse(text)['blocks'] || {}).each_value { |b| h[mark(b['code'])] = true if b['code'] }
      end
    end

    # ---- writing ------------------------------------------------------------------

    # h: name, doc, code, inputs and outputs [{name:, type:, access:, default:, doc:}], and id of the node to put it in.
    # => id of the node
    def write(graph, h)
      name = h['name'].to_s.strip[0, 60]
      type = Blocks.id_for(name)
      code = h['code'].to_s.dup.force_encoding('UTF-8').scrub('?').gsub("\r\n", "\n")
      raise CricketError, 'Write some code first' if code.strip.empty?
      raise CricketError, 'This script is too long' if code.size > LONGEST

      ins = ports(h['inputs'], 'input')
      outs = ports(h['outputs'], 'output')
      raise CricketError, 'Give the node at least one output' if outs.empty?

      block = { 'name' => name, 'nodes' => [], 'code' => code, 'inputs' => ins, 'outputs' => outs }
      block['doc'] = h['doc'].strip if h['doc'].is_a?(String) && !h['doc'].strip.empty?
      check(block)
      node = h['id'] && graph.fetch(h['id'])
      raise CricketError, "#{node.title} is not a script" if node && node.type != 'script' && !graph.blocks.dig(node.type, 'code')

      if (old = graph.blocks[type]) && !(old['code'] && (node.nil? || node.type == type))
        raise CricketError, "There is already a node called '#{old['name']}'. Choose another name"
      end

      was = node&.type
      graph.define_block(type, block)
      graph.nodes.each_value { |n| Blocks.refit(graph, n) if n.type == type }
      return graph.add('type' => type, 'inputs' => h['values'] || {}).id unless node

      node.type = type if was != type
      Blocks.refit(graph, node)
      graph.order
      node.id
    end

    def ports(list, what)
      list = Array(list).map { |p| p.is_a?(Hash) ? p.transform_keys(&:to_s) : { 'name' => p } }
      list.map do |p|
        label = p['label'].to_s.strip.empty? ? p['name'].to_s.strip : p['label'].to_s.strip
        name = p['name'].to_s.strip.downcase.gsub(/[^a-z0-9]+/, '_').gsub(/\A_+|_+\z/, '')
        raise CricketError, "Give every #{what} a name that starts with a letter" unless name.match?(/\A[a-z]/)
        raise CricketError, "'#{name}' is a word of Ruby itself. Choose another name for this #{what}" if WORDS.include?(name)

        type = p['type'].to_s.empty? ? 'any' : p['type'].to_s
        raise CricketError, "'#{type}' is not a kind of #{what}. Use one of: #{Registry::TYPES.join(', ')}" unless Registry::TYPES.include?(type.to_sym)
        raise CricketError, "'#{p['access']}' is not a way to give values. Use one of: #{ACCESS.join(', ')}" unless p['access'].nil? || ACCESS.include?(p['access'])

        q = { 'name' => name, 'label' => label == name ? Registry.humanize(name) : label, 'type' => type }
        q['access'] = p['access'] if p['access'] && p['access'] != 'item'
        %w[default doc min max step].each { |k| q[k] = p[k] unless p[k].nil? || p[k] == '' }
        q['required'] = true if what == 'input' && q['default'].nil?
        q
      end.tap { |l| twice = l.map { |q| q['name'] }.tally.find { |_, n| n > 1 } and raise CricketError, "Two #{what}s are called '#{twice[0]}'" }
    end

    # Ruby itself falls over on brackets or sums without end, and never comes back from a redo outside a block.
    def tame(code)
      deep = ops = 0
      Ripper.lex(code).each do |(line, _), kind, text, _|
        case kind
        when :on_lparen, :on_lbracket, :on_lbrace, :on_tlambeg, :on_embexpr_beg then deep += 1
        when :on_rparen, :on_rbracket, :on_rbrace, :on_embexpr_end then deep -= 1
        when :on_op, :on_period then ops += 1
        when :on_nl, :on_semicolon then ops = 0
        when :on_kw then raise CricketError, "Line #{line}: redo does not work in a script. Use a loop" if text == 'redo'
        end
        raise CricketError, "Line #{line}: there are too many brackets inside each other" if deep > 200
        raise CricketError, "Line #{line}: this line is too long to work out. Split it in parts" if ops > 2000
      end
    end

    # Reads the code without running it.
    def check(block)
      tame(block['code'].to_s.scrub('?'))
      RubyVM::InstructionSequence.compile(source(block), 'script', 'script', 0)
    rescue SyntaxError => e
      raise CricketError, tidy(e.message, block['code'].lines.size)
    end

    def source(block) = "->(#{block['inputs'].map { |p| p['name'] }.join(', ')}) do\n#{block['code']}\nend"

    # Something left open is only noticed at the end, one line after the code.
    def tidy(message, last)
      line = message[/script:(\d+)/, 1]&.to_i&.clamp(1, last)
      text = message.lines.map(&:strip).reject { |l| l.empty? || l.match?(/\A[>|\d\s^~]*\|/) || l.match?(/syntax errors? found/) }
      why = message.lines.filter_map { |l| l[/\|\s*[\^~]+\s*(.+)/, 1] || l[/syntax error,? (.+)/, 1] }.first || text.first.to_s
      "#{"Line #{line}: " if line}#{why.sub(/\Ascript:\d+:(?:in .*?: )?/, '').strip}"
    end

    # ---- running --------------------------------------------------------------------

    def body(block)
      known = nil # asked once for this text, not for every item of a list
      lambda do |args, ctx|
        unless known.equal?(block['code'])
          raise CricketError, WAITS unless allowed?(block['code'])

          known = block['code'].freeze
        end

        run(block, args, ctx)
      end
    end

    def run(block, args, ctx)
      out, stopped = Guard.run(SECONDS) do
        made = Desk.new(ctx).make(source(block)).call(*block['inputs'].map { |p| own(args[p['name'].to_sym]) })
        made.is_a?(Hash) ? made.transform_values { |v| listed(v) } : listed(made)
      end
      raise CricketError, "Stopped: this script took more than #{SECONDS} seconds. Is there a loop that never ends?" if stopped == :time
      raise CricketError, 'Stopped: this script used more than 4 GB of memory. Is there a list that keeps growing?' if stopped

      names = block['outputs'].map { |p| p['name'] }
      out = out.transform_keys(&:to_s) if out.is_a?(Hash)
      unless out.is_a?(Hash) && (out.keys - names).empty?
        raise CricketError, "End the script with { #{names.map { |n| "#{n}: ..." }.join(', ')} }" if names.size > 1

        out = { names[0] => out }
      end
      block['outputs'].to_h { |p| [p['name'].to_sym, given(out[p['name']], p)] }
    rescue CricketError
      raise
    rescue SyntaxError => e
      raise CricketError, tidy(e.message, block['code'].lines.size)
    rescue Exception => e # rubocop:disable Lint/RescueException -- exit and the like may not end SketchUp
      line = (e.backtrace || []).filter_map { |b| b[/\Ascript:(\d+)/, 1] }.first
      raise CricketError, "#{"Line #{line}: " if line}#{said(e)}"
    end

    # The message of an error, short and never empty, even when the error itself is broken.
    def said(error)
      text = begin
        error.message.to_s.scrub('?').lines.first.to_s.strip
      rescue StandardError
        ''
      end
      text = error.class.name.to_s.empty? ? 'Something went wrong' : error.class.name if text.empty?
      text = text.gsub(/ for (an instance of|nil).*/) { |m| m.sub('Cricket::', '') }
      text.size > 300 ? "#{text[0, 300]}..." : text
    end

    # A script may change its lists; other nodes still need them as they were.
    def own(value) = value.is_a?(Array) ? value.map { |v| own(v) } : value

    def listed(value) = value.is_a?(Enumerator) || value.is_a?(Range) ? value.to_a : value

    # [x, y, z] is a point where a point is asked for; the rest is converted as always.
    def given(value, port)
      Coerce.literal(value, port['type'].to_sym)
    rescue CricketError => e
      raise CricketError, "Output #{port['label'] || port['name']}: #{e.message}"
    end

    # What a script can use without a prefix: V3, Curve, Mesh, Frame, Xform, Instance, and these.
    class Desk
      def initialize(ctx) = @ctx = ctx
      def make(source) = binding.eval(source, 'script', 0)

      # A message on the node.
      def warn(text) = @ctx.warn(text.to_s.then { |s| s.size > 500 ? "#{s[0, 500]}..." : s })

      # These would close SketchUp.
      def exit(*) = raise(CricketError, 'exit does not work here. Use return or next to stop early')
      alias exit! exit
      alias abort exit

      # A point.
      def pt(x = 0, y = 0, z = 0) = V3.new(x.to_f, y.to_f, z.to_f)

      # Lines through points.
      def polyline(points, closed: false, smooth: false) = Curve.new(points.map { |p| p.is_a?(V3) ? p : V3.new(*p.map(&:to_f)) }, closed: closed, smooth: smooth)

      # Any node of Cricket: node('box', width: 100). Gives its output, or all of them as a Hash when there are more.
      def node(type, **inputs)
        spec = Registry[type.to_s] or raise CricketError, "There is no node '#{type}'#{Graph.suggest(type, Registry.nodes.keys)}"
        odd = inputs.keys - spec.inputs.keys
        raise CricketError, "'#{type}' has no input #{odd.join(', ')}. It has: #{spec.inputs.keys.join(', ')}" if odd.any?

        args = spec.inputs.each_value.to_h do |p|
          v = inputs.fetch(p.name, p.default)
          raise CricketError, "'#{type}' needs #{p.name}" if v.nil? && p.required

          v = [v] if p.access == :list && !v.is_a?(Array) && !v.nil?
          [p.name, p.access == :tree && !p.wire ? v : Coerce.literal(v, p.type)]
        end
        out = spec.body.call(args, @ctx)
        one = spec.outputs.size == 1
        one && out.is_a?(Hash) && out.keys == spec.outputs.keys ? out.values[0] : out
      end
    end
  end

  # What stands in the list of nodes. Writing the code turns it into a node of your own.
  node 'script', 'Ruby script', category: 'Maths', keywords: %w[code python program custom own write function c# ghpython],
       doc: 'A node you write yourself in Ruby, with your own inputs and outputs. Press Write the script. It then becomes one of your own nodes, which you can use again in this recipe and keep in My nodes. Python does not work inside SketchUp.' do
    output :result, :any
    compute do |_, ctx|
      ctx.warn('Nothing is written yet. Press Write the script')
      { result: nil }
    end
  end
end
