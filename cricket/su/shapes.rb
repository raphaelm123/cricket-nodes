# frozen_string_literal: true

module Cricket
  # Reads what the user drew inside a component (its control entities) as a Context.
  module Shapes
    MM = 25.4

    module_function

    def context(definition, graph = nil)
      ents = definition.procedural? ? definition.control_entities : definition.entities
      points = []
      edges = []
      faces = []
      collect(ents, IDENTITY, points, edges, faces)
      Context.new(curves: chains(edges), points: points, faces: faces, picks: graph ? Picks.read(definition, graph) : {})
    end

    def collect(ents, tr, points, edges, faces)
      ents.each do |e|
        case e
        when Sketchup::ConstructionPoint then points << v3(e.position.transform(tr)) unless e.get_attribute('cricket', 'seed')
        when Sketchup::Edge then edges << [e.start.position.transform(tr), e.end.position.transform(tr), !e.curve.nil?] if e.faces.empty?
        when Sketchup::Face
          pts = e.outer_loop.vertices.map { |v| v3(v.position.transform(tr)) }
          faces << Curve.new(pts, closed: true, smooth: false)
        when Sketchup::Group then collect(e.definition.entities, tr * e.transformation, points, edges, faces)
        when Sketchup::ComponentInstance then points << v3((tr * e.transformation).origin)
        end
      end
    end

    def v3(p) = V3.new(p.x.to_f * MM, p.y.to_f * MM, p.z.to_f * MM)
    def unit(v) = V3.new(v.x, v.y, v.z).normalize
    def key(p) = [(p.x * 1000).round, (p.y * 1000).round, (p.z * 1000).round]

    # Joins loose edges into the longest runs that don't cross a junction.
    def chains(edges)
      at = Hash.new { |h, k| h[k] = [] }
      edges.each_with_index { |(a, b, _), i| at[key(a)] << i; at[key(b)] << i }
      used = {}
      walk = lambda do |start, first|
        pts = [start]
        smooth = true
        i = first
        p = start
        until i.nil? || used[i]
          used[i] = true
          a, b, s = edges[i]
          smooth &&= s
          p = key(a) == key(p) ? b : a
          pts << p
          nxt = at[key(p)]
          i = nxt.size == 2 ? nxt.find { |j| !used[j] } : nil
        end
        closed = pts.size > 3 && key(pts.first) == key(pts.last)
        pts.pop if closed
        Curve.new(pts.map { |q| v3(q) }, closed: closed, smooth: smooth)
      end
      out = []
      edges.each_with_index do |(a, b, _), i|
        next if used[i]

        out << walk.(a, i) if at[key(a)].size != 2
        out << walk.(b, i) if !used[i] && at[key(b)].size != 2
      end
      edges.each_with_index { |(a, _, _), i| out << walk.(a, i) unless used[i] }
      out
    end
  end
end
