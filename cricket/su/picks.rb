# frozen_string_literal: true

module Cricket
  # Geometry picked in the model for the node "From the model". The recipe only keeps which things
  # were picked (their persistent ids) and where the component stood. The shapes are read again at
  # every rebuild. A copy is kept with the component for when the originals are gone or left alone.
  module Picks
    TYPE = 'model_geometry'
    TAGGED = 'tagged_geometry'
    TYPES = [TYPE, TAGGED].freeze
    MAX_FACES = 150_000
    MAX_COPY = 400_000 # numbers in a kept copy

    Shape = Struct.new(:meshes, :curves, :points, :places, :key, :note, :components, keyword_init: true)

    module_function

    def links(graph) = graph.nodes.each_value.select { |n| TYPES.include?(n.type) && n.inputs['link'].is_a?(Hash) }

    # The new link for a node. mode: replace, add, remove (index, names or the selection) or clear.
    # A changed link gets a new key, so it never meets the copy of the old one.
    def change(d, old, mode: nil, names: nil, index: nil)
      old = nil unless old.is_a?(Hash)
      case mode || 'replace'
      when 'replace' then link(d, names: names)
      when 'clear' then (old || {}).merge('ids' => [], 'names' => [], 'text' => 'Nothing picked', 'key' => new_key, 'frame' => old&.[]('frame') || IDENTITY.to_a)
      when 'add'
        fresh = link(d, names: names)
        have = old ? find(d.model, old) : []
        have.empty? ? fresh : relink(old, have | find(d.model, fresh))
      when 'remove'
        raise CricketError, 'Nothing is picked yet' unless old && old['ids'].any?

        have = find(d.model, old)
        raise CricketError, 'The originals are not in this model, so they cannot be taken out one by one. Clear the list instead' if have.empty?

        gone = index ? [old['ids'][index]] : (names ? named(d.model, names) : d.model.selection.to_a).map(&:persistent_id)
        left = have.reject { |e| gone.include?(e.persistent_id) }
        raise CricketError, 'None of those things are picked' if left.size == have.size && index.nil?

        left.empty? ? change(d, old, mode: 'clear') : relink(old, left)
      else raise CricketError, "There is no pick mode '#{mode}'. Use replace, add, remove or clear"
      end
    end

    def new_key = rand(36**8).to_s(36)
    def relink(old, list) = old.merge('ids' => list.map(&:persistent_id), 'names' => list.map { |e| title(e) }, 'text' => describe(list), 'key' => new_key)

    # What is selected now, as a link for the node. names: pick these groups and components instead.
    def link(d, names: nil)
      m = d.model
      list = names ? named(m, names) : m.selection.to_a
      list = list.reject { |e| e.is_a?(Sketchup::ComponentInstance) && e.definition == d }
      raise CricketError, 'Select something in SketchUp first, such as a group, faces, lines or guide points' if list.empty?
      raise CricketError, 'Close the group you are in, then select things at the top level of the model' unless list.all? { |e| e.parent == m }

      list.each { |e| raise CricketError, "#{e.definition.name} is itself made from this component, so they would wait for each other" if (e.is_a?(Sketchup::ComponentInstance) || e.is_a?(Sketchup::Group)) && (uses?(e.definition, d) || holds?(e.definition, d)) }
      i = d.instances.find { |x| x.parent == m }
      relink({ 'frame' => (i ? i.transformation.inverse : IDENTITY).to_a }, list)
    end

    # ---- everything on a tag -------------------------------------------------------

    # Looks up again what the nodes Everything on a tag stand for. => true when that changed.
    def gather(d, graph)
      graph.nodes.each_value.select { |n| n.type == TAGGED }.count do |n|
        tag = n.inputs['tag'].to_s.strip
        old = n.inputs['link']
        next if tag.empty? && old.nil?

        # A component that came from another file keeps its copy until this model has the tag too.
        next if old && d.model.layers[tag].nil? && old['tag'] == tag && ((seen[d.persistent_id] || []) & old['ids']).empty?

        list = on_tag(d, tag, n.inputs['named'].to_s.strip)
        next if old && old['ids'] == list.map(&:persistent_id)

        i = d.instances.find { |x| x.parent == d.model }
        n.inputs['link'] = relink({ 'frame' => old&.[]('frame') || (i ? i.transformation.inverse : IDENTITY).to_a, 'tag' => tag }, list).merge('tag' => tag)
        n.inputs['link']['text'] = 'Nothing found' if list.empty?
        true
      end.positive?
    end

    # Leaves out this component and what is made from it: they would wait for each other.
    def on_tag(d, tag, name)
      layer = d.model.layers[tag] or return []
      like = /\A#{name.split('*', -1).map { |s| Regexp.escape(s) }.join('.*')}\z/i unless name.empty?
      d.model.entities.select do |e|
        next false unless e.respond_to?(:layer) && e.layer == layer && KINDS.key?(e.class)

        part = e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance)
        next false if like && !(part && [e.name, e.definition.name].any? { |x| x.to_s.match?(like) })

        !part || !(uses?(e.definition, d) || holds?(e.definition, d))
      end
    end

    def named(m, names)
      names.flat_map do |n|
        found = m.entities.select { |e| (e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance)) && [e.name, e.definition.name].include?(n.to_s) }
        raise CricketError, "Nothing at the top level of the model is called '#{n}'" if found.empty?

        found
      end
    end

    def uses?(a, d, seen = [])
      return false if seen.include?(a) || !Host.cricket?(a)

      seen << a
      links(Host.graph(a)).any? do |n|
        find(a.model, n.inputs['link']).any? { |e| (e.is_a?(Sketchup::ComponentInstance) || e.is_a?(Sketchup::Group)) && (holds?(e.definition, d) || uses?(e.definition, d, seen)) }
      end
    end

    KINDS = { Sketchup::Group => 'group', Sketchup::ComponentInstance => 'component', Sketchup::Face => 'face', Sketchup::Edge => 'line', Sketchup::ConstructionPoint => 'guide point' }.freeze
    def kind(e) = KINDS[e.class] || 'other thing'

    def title(e)
      own = e.respond_to?(:name) ? e.name.to_s : ''
      own = e.definition.name if own.empty? && e.is_a?(Sketchup::ComponentInstance)
      own.empty? ? kind(e).capitalize : own
    end

    def describe(list)
      list.group_by { |e| kind(e) }
          .map { |k, l| "#{l.size} #{k}#{'s' if l.size > 1}" }.join(', ')
    end

    def find(m, link)
      Array(link['ids']).filter_map { |id| e = m.find_entity_by_persistent_id(id); e = e.first if e.is_a?(Array); e if e&.valid? }
    end

    # { key => Shape } for every link in a recipe.
    def read(d, graph)
      links(graph).to_h do |n|
        l = n.inputs['link']
        next [l['key'], nil] if l['ids'].empty?

        here = n.inputs['follow'] == false ? [] : find(d.model, l)
        [l['key'], here.empty? ? copy(d, l, n.inputs['follow'] == false) : shape(here, l)]
      end
    end

    def shape(list, link)
      k = [fingerprint(list), link['frame']].hash
      hit = (@read ||= {})[link['key']]
      return hit if hit && hit.key == k

      tr = Geom::Transformation.new(link['frame'])
      s = Shape.new(meshes: [], curves: [], points: [], places: [], components: [], key: k)
      loose = Body.new
      edges = []
      known = {}
      list.each do |e|
        case e
        when Sketchup::Face then loose.face(e, tr)
        when Sketchup::Edge then edges << e
        when Sketchup::ConstructionPoint then s.points << Shapes.v3(e.position.transform(tr))
        when Sketchup::Group, Sketchup::ComponentInstance
          body(e, tr, s)
          c = component(e, known) and s.components << c
        end
      end
      s.meshes.unshift(loose.mesh) if loose.any?
      inside = list.grep(Sketchup::Face)
      add_curves(s, edges.reject { |e| (e.faces & inside).any? }, tr)
      gone = link['ids'].size - list.size
      s.note = "#{gone} of the #{link['ids'].size} picked things are gone" if gone.positive?
      @read.shift if @read.size > 40
      @read[link['key']] = s
    end

    # Only explicitly public attributes travel into the evaluator. Never read private dictionaries.
    def component_details(e)
      attributes = {}
      if e.respond_to?(:attribute_dictionary)
        e.attribute_dictionary('CricketPublic')&.each_pair { |k, v| attributes[k] = v.to_s }
      end
      { definition: e.definition.name, tag: (e.layer.name if e.respond_to?(:layer)), attributes: attributes }
    end

    # The thing itself, standing at the origin of its own axes, for Place copies.
    def component(e, known)
      d = e.definition
      o = known[d] ||= begin
        b = Body.new
        collect(d.entities, IDENTITY, b, Shape.new(curves: [], points: []))
        b.any? ? Original.new([b.mesh], title: title(e), ids: [d.persistent_id, d.guid], definition: d) : :empty
      end
      return if o == :empty

      t = e.transformation
      x, y, z = [t.xaxis, t.yaxis, t.zaxis].map(&:length)
      x = -x if Body.mirrored?(t)
      Instance.new(o, Xform.new([V3.new(x, 0, 0), V3.new(0, y, 0), V3.new(0, 0, z), V3::O]), color: e.material&.name, name: title(e), details: component_details(e))
    end

    # The definition an Original stands for, also in a file that was opened later. Nil when it is not in this model.
    def original(m, shape)
      return shape.definition if shape.definition&.valid? && shape.definition.model == m

      pid, guid = shape.ids
      m.definitions.find { |d| d.persistent_id == pid && !d.image? } || m.definitions.find { |d| d.guid == guid && !d.image? }
    end

    # Is `d` somewhere inside `a`?
    def holds?(a, d, seen = {})
      return true if a == d
      return false if seen[a]

      seen[a] = true
      a.entities.any? { |e| (e.is_a?(Sketchup::ComponentInstance) || e.is_a?(Sketchup::Group)) && holds?(e.definition, d, seen) }
    end

    def body(e, tr, s)
      t = tr * e.transformation
      s.places << Frame.new(Shapes.v3(t.origin), Shapes.unit(t.xaxis), Shapes.unit(t.yaxis))
      b = Body.new
      collect(e.definition.entities, t, b, s)
      s.meshes << b.mesh if b.any?
    end

    def collect(ents, t, b, s)
      b.fresh
      ents.grep(Sketchup::Face) { |f| b.face(f, t) }
      add_curves(s, ents.grep(Sketchup::Edge).select { |e| e.faces.empty? }, t)
      ents.grep(Sketchup::ConstructionPoint) { |c| s.points << Shapes.v3(c.position.transform(t)) unless c.get_attribute('cricket', 'seed') }
      ents.each { |e| collect(e.definition.entities, t * e.transformation, b, s) if e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance) }
    end

    def add_curves(s, edges, t)
      return if edges.empty?

      s.curves.concat(Shapes.chains(edges.map { |e| [e.start.position.transform(t), e.end.position.transform(t), !e.curve.nil?] }))
    end

    # Faces of one body. Points are shared within one group, not between touching ones.
    class Body
      def initialize
        @verts = []
        @faces = []
        @holes = {}
        fresh
      end

      def fresh = @at = {}
      def any? = @faces.any?

      def face(f, t)
        raise CricketError, "That has more than #{MAX_FACES} faces. Pick something simpler" if @faces.size >= MAX_FACES

        turned = Body.mirrored?(t)
        loops = f.loops.sort_by { |l| l.outer? ? 0 : 1 }.map do |l|
          ids = l.vertices.map { |v| @at[v] ||= (@verts << Shapes.v3(v.position.transform(t))).size - 1 }
          turned ? ids.reverse : ids
        end
        @holes[@faces.size] = loops[1..] if loops.size > 1
        @faces << loops[0]
      end

      def self.mirrored?(t) = (t.xaxis * t.yaxis).dot(t.zaxis).negative?
      def mesh = Mesh.new(@verts, @faces, holes: @holes, soften: 20)
    end

    # ---- noticing changes --------------------------------------------------------

    def fingerprint(list)
      memo = {}
      list.map { |e| [e.persistent_id, trace(e, memo), pick_metadata(e)] }.hash
    end

    # Only the picked instances expose metadata. Nested instances contribute shape only.
    def pick_metadata(e)
      return unless e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance)

      [title(e), e.material&.name, component_details(e)]
    end

    def trace(e, memo)
      case e
      when Sketchup::Group, Sketchup::ComponentInstance
        [e.transformation.to_a, memo[e.definition] ||= [e.definition.entities.map { |x| trace(x, memo) }].hash].hash
      when Sketchup::Edge then [e.start.position.to_a, e.end.position.to_a].hash
      when Sketchup::Face then e.vertices.size
      when Sketchup::ConstructionPoint then e.position.to_a.hash
      else 0
      end
    end

    # After any change in the model: components whose picked things changed are worked out again,
    # as part of the same undo step.
    def follow(m)
      return if @busy

      @busy = true
      changed = watched(m).filter_map do |d, g|
        moved = gather(d, g)
        [d, g, moved] if moved || (marks[d.persistent_id] && marks[d.persistent_id] != mark(d, g))
      end
      changed.each do |d, g, moved|
        Host.operation('Follow picked geometry', join: true) do
          d.set_attribute('cricket', 'recipe', g.to_json) if forget_deleted(d, g) || moved
          keep(d, g)
          d.run_procedures(:force)
        end
        remember(d, g)
      end
    rescue StandardError => e
      Cricket.log(e)
    ensure
      @busy = false
    end

    # Things that were there a moment ago and are deleted now are no longer picked. Things that were
    # never here (the component came from another file) keep their copy.
    def forget_deleted(d, graph)
      links(graph).count do |n|
        l = n.inputs['link']
        next if n.inputs['follow'] == false

        left = find(d.model, l)
        next if left.size == l['ids'].size || !(seen[d.persistent_id] || []).any? { |id| l['ids'].include?(id) && left.none? { |e| e.persistent_id == id } }

        n.inputs['link'] = left.empty? ? change(d, l, mode: 'clear').merge('text' => 'All deleted', 'deleted' => true) : relink(l, left)
      end.positive?
    end

    # A recipe with an emptied pick shows nothing, rather than what was there before.
    def emptied?(graph) = links(graph).any? { |n| n.inputs['link']['ids'] == [] }

    def seen = @seen ||= {}
    def marks = @marks ||= {}
    def watched(m) = m.definitions.filter_map { |d| [d, Host.graph(d)] if Host.cricket?(d) && TYPES.any? { |t| d.get_attribute('cricket', 'recipe').include?(t) } }

    def mark(d, graph)
      lists = links(graph).reject { |n| n.inputs['follow'] == false }.map { |n| find(d.model, n.inputs['link']) }
      lists.map { |l| fingerprint(l) }.hash
    end

    def remember(d, graph)
      marks[d.persistent_id] = mark(d, graph)
      seen[d.persistent_id] = links(graph).flat_map { |n| find(d.model, n.inputs['link']).map(&:persistent_id) }
    end

    # After an undo the shapes are already right: only remember how things stand.
    # The marks belong to one model, and are made anew when a file is opened.
    def opened(m)
      marks.clear
      seen.clear
      settle(m)
    end

    def settle(m) = watched(m).each { |d, g| remember(d, g) }

    # ---- the copy ------------------------------------------------------------------

    # Called inside an operation, before a rebuild.
    def keep(d, graph)
      used = links(graph).map { |n| n.inputs['link']['key'] }
      (d.attribute_dictionary('cricket_picks')&.keys || []).each { |k| d.delete_attribute('cricket_picks', k) unless used.include?(k) }
      links(graph).each do |n|
        l = n.inputs['link']
        next if l['ids'].empty?

        have = !d.get_attribute('cricket_picks', l['key']).nil?
        next if have && n.inputs['follow'] == false

        list = find(d.model, l)
        next if list.size < l['ids'].size && have

        text = pack(shape(list, l))
        d.set_attribute('cricket_picks', l['key'], text) if text
      end
      remember(d, graph)
    end

    def pack(s)
      return nil if (s.meshes + s.components.map { |c| c.shape }.uniq(&:object_id).flatten(1)).sum { |m| m.verts.size * 6 } + s.curves.sum { |c| c.points.size * 3 } > MAX_COPY

      pt = ->(p) { p.to_a.map { |v| v.round(3) } }
      flat = ->(m) { [m.verts.map(&pt), m.faces, m.holes.to_a] }
      kinds = s.components.map(&:shape).uniq(&:object_id)
      JSON.generate(o: kinds.map { |k| [k.title, k.ids, k.map(&flat)] },
                    i: s.components.map { |c| [kinds.index { |k| k.equal?(c.shape) }, c.xform.x.x, c.xform.y.y, c.xform.z.z, c.color] },
                    m: s.meshes.map(&flat), c: s.curves.map { |c| [c.points.map(&pt), c.closed, c.smooth] },
                    p: s.points.map(&pt), f: s.places.map { |f| [pt.(f.origin), f.x.to_a, f.y.to_a] })
    end

    def copy(d, link, wanted)
      text = d.get_attribute('cricket_picks', link['key'])
      return nil unless text

      h = JSON.parse(text)
      v = ->(p) { V3.new(*p) }
      solid = ->((a, f, o)) { Mesh.new(a.map(&v), f, holes: o.to_h, soften: 20) }
      kinds = (h['o'] || []).map { |title, ids, meshes| Original.new(meshes.map(&solid), title: title, ids: ids) }
      placed = (h['i'] || []).map { |k, x, y, z, c| Instance.new(kinds[k], Xform.new([V3.new(x, 0, 0), V3.new(0, y, 0), V3.new(0, 0, z), V3::O]), color: c, name: kinds[k].title) }
      Shape.new(components: placed, meshes: h['m'].map(&solid),
                curves: h['c'].map { |a, c, s| Curve.new(a.map(&v), closed: c, smooth: s) }, points: h['p'].map(&v),
                places: h['f'].map { |o, x, y| Frame.new(v.(o), v.(x), v.(y)) }, key: text.hash,
                note: wanted ? nil : 'The picked things are gone from the model, so the copy kept here is used')
    end
  end
end
