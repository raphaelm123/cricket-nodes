# frozen_string_literal: true

module Cricket
  Port = Struct.new(:name, :type, :access, :label, :doc, :default, :min, :max, :step, :options,
                    :required, :wire, :gallery, keyword_init: true) do
    def rank = { item: 0, list: 1, grid: 2, tree: nil }.fetch(access)
    def to_h = super.reject { |k, v| v.nil? || (k == :wire && v) || (k == :required && !v) || (k == :access && v == :item) }.tap { |h| h[:gallery] = h[:gallery].specs if h[:gallery] }
  end

  class NodeType
    COUNTS = %i[count nx ny nz rings per_ring].freeze
    MOST = 500_000

    attr_reader :id, :name, :category, :doc, :keywords, :inputs, :outputs, :body, :is_control

    def initialize(id, name, category:, doc:, keywords: [], control: false)
      @id = id.to_s
      @name = name
      @category = category
      @doc = doc
      @keywords = keywords
      @is_control = control
      @inputs = {}
      @outputs = {}
    end

    # The input a person changes on a published control.
    def setting = @inputs.key?(:value) ? 'value' : 'points'

    # access: :item (one value), :list, :grid (list of lists) or :tree (raw, untouched)
    # wire: false makes it a setting that can only be typed in, not connected.
    def input(name, type, access: :item, label: nil, doc: nil, default: nil, min: nil, max: nil, step: nil,
              options: nil, required: nil, wire: true, gallery: nil)
      required = default.nil? if required.nil?
      max ||= MOST if type == :int && COUNTS.include?(name) # a slip of the finger must not freeze SketchUp
      @inputs[name] = Port.new(name: name, type: type, access: access, label: label || Registry.humanize(name), doc: doc,
                               default: default, min: min, max: max, step: step, options: options || gallery&.names,
                               required: required, wire: wire, gallery: gallery)
    end

    def output(name, type, access: :item, label: nil, doc: nil)
      @outputs[name] = Port.new(name: name, type: type, access: access, label: label || Registry.humanize(name), doc: doc)
    end

    # The block gets a Hash {input_name => value} and a Context. It returns a Hash
    # {output_name => value}, or just the value when there is one output.
    def compute(&block) = @body = block

    def spec
      { id: @id, name: @name, category: @category, doc: @doc, keywords: @keywords, control: @is_control,
        inputs: @inputs.values.map(&:to_h), outputs: @outputs.values.map(&:to_h) }
    end
  end

  # For nodes that make rows and columns.
  def self.check_grid(rows, columns)
    raise CricketError, "#{rows} x #{columns} is too many. Use at most #{NodeType::MOST} in all" if rows * columns > NodeType::MOST
  end

  module Registry
    CATEGORIES = ['Controls', 'Maths', 'Lists', 'Vectors', 'Measure', 'Curves', 'Surfaces', 'Solids', 'Meshes', 'Fields', 'Transform',
                  'Patterns', 'Growth', 'Folding', 'Terrain', 'Making', 'Structure', 'Analysis', 'Finish'].freeze
    TYPES = %i[number int bool text point vector plane curve surface mesh field geometry transform color any].freeze

    module_function

    def nodes = (@nodes ||= {})

    def define(id, name, **opts, &dsl)
      n = NodeType.new(id, name, **opts)
      n.instance_eval(&dsl)
      raise ArgumentError, "#{id}: unknown category #{n.category}" unless CATEGORIES.include?(n.category)
      raise ArgumentError, "#{id}: no compute block" unless n.body
      (n.inputs.values + n.outputs.values).each do |p|
        raise ArgumentError, "#{id}.#{p.name}: unknown type #{p.type}" unless TYPES.include?(p.type)
      end
      nodes[n.id] = n
    end

    def [](id) = nodes[id.to_s]
    def specs = Menu.arrange(nodes.values.map(&:spec))
    def humanize(sym) = sym.to_s.tr('_', ' ').capitalize
  end

  # Cricket.node 'move', 'Move', category: 'Transform', doc: '...' do ... end
  def self.node(id, name, **opts, &) = Registry.define(id, name, **opts, &)
end
