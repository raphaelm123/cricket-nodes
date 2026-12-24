# frozen_string_literal: true

require 'minitest/autorun'
require_relative '../cricket/engine'

# Shared checks for anything that makes geometry.
module SolidHelper
  include Cricket

  # Runs one node with plain Ruby or JSON-like inputs and returns its outputs.
  def node(type, **inputs)
    spec = Cricket::Registry[type] or flunk "no node #{type}"
    args = spec.inputs.each_value.to_h do |p|
      v = inputs.key?(p.name) ? inputs[p.name] : p.default
      [p.name, v]
    end
    unknown = inputs.keys - spec.inputs.keys
    flunk "#{type} has no input #{unknown.join(', ')}" unless unknown.empty?
    ctx = Cricket::Context.new
    ev = Cricket::Evaluator.new
    ev.instance_variable_set(:@items, 0)
    ev.instance_variable_set(:@deadline, Float::INFINITY)
    args = spec.inputs.each_value.to_h { |p| [p.name, literal(args[p.name], p.type)] }
    single = spec.outputs.size == 1 ? spec.outputs.keys.first : nil
    @warnings = ctx.warnings
    out = ev.send(:loop_over, spec, args, ctx, single)
    assert_equal spec.outputs.keys.sort, out.keys.sort, "#{type} outputs"
    single ? out[single] : out
  end

  def literal(v, type)
    case v
    when Array then v.any? { |x| !x.is_a?(Numeric) } ? v.map { |x| literal(x, type) } : Cricket::Coerce.literal(v, type)
    when Hash then Cricket::Coerce.literal(v, type)
    else Cricket::Coerce.convert(v, type)
    end
  end

  # Watertight, outward-facing, no waste. apart: false allows separate shells that touch.
  def assert_solid(mesh, name = 'solid', apart: true)
    assert_kind_of Cricket::Mesh, mesh, name
    refute_empty mesh.faces, "#{name}: no faces"
    assert mesh.verts.all?(&:finite?), "#{name}: a point is not a number"
    n = mesh.verts.size
    count = Hash.new(0)
    used = Array.new(n)
    mesh.faces.each_index do |f|
      mesh.loops(f).each do |l|
        assert_operator l.size, :>=, 3, "#{name}: face #{f} has #{l.size} corners"
        assert_equal l.size, l.uniq.size, "#{name}: face #{f} uses a point twice"
        l.each_with_index { |b, i| count[(l[i - 1] * n) + b] += 1; used[b] = true }
      end
      assert_operator mesh.face_area(f), :>, 1e-6, "#{name}: face #{f} has no area (#{mesh.points_of(mesh.faces[f]).first(4)})"
      next unless mesh.faces[f].size > 4 || mesh.holes[f]

      assert Cricket::Poly.flat?(mesh.loops(f).flat_map { |l| mesh.points_of(l) }, 0.01), "#{name}: face #{f} is not flat"
    end
    bad = count.count { |k, c| c != 1 || count.fetch(((k % n) * n) + (k / n), 0) != 1 }
    assert_equal 0, bad, "#{name}: #{bad} edges are not shared by exactly two opposite faces"
    assert used.all?, "#{name}: unused points"
    assert_equal n, mesh.weld(1e-3).verts.size, "#{name}: repeated points" if apart
    assert_operator mesh.volume, :>, 0, "#{name}: inside out"
    assert mesh.closed?, "#{name}: closed? disagrees"
    mesh
  end

  def poly(*pts, closed: true, smooth: false) = Cricket::Curve.new(pts.map { |p| Cricket::V3.new(*p) }, closed: closed, smooth: smooth)
  def line(*pts) = poly(*pts, closed: false)
  def circle(r = 100, n = 32, at = [0, 0, 0], normal = [0, 0, 1]) = Cricket::Curve.circle(Cricket::Frame.from_normal(Cricket::V3.new(*at), Cricket::V3.new(*normal)), r, n)
  def rect(w = 1000, d = 600, z = 0) = poly([0, 0, z], [w, 0, z], [w, d, z], [0, d, z])
  def ell(s = 100, z = 0) = poly([0, 0, z], [2 * s, 0, z], [2 * s, s, z], [s, s, z], [s, 2 * s, z], [0, 2 * s, z])

  def star(outer = 100, inner = 40, n = 5, z = 0)
    poly(*Array.new(2 * n) { |i| a = Math::PI * i / n; r = i.even? ? outer : inner; [r * Math.cos(a), r * Math.sin(a), z] })
  end

  def helix(r = 300, h = 600, turns = 2, n = 60)
    poly(*Array.new(n + 1) { |i| a = 2 * Math::PI * turns * i / n; [r * Math.cos(a), r * Math.sin(a), h * i / n.to_f] }, closed: false, smooth: true)
  end

  def wavy(n = 12, m = 9, size = 1000)
    Cricket::Surface.new(Array.new(m) { |j| Array.new(n) { |i| Cricket::V3.new(size * i / (n - 1.0), size * j / (m - 1.0), 80 * Math.sin(i * 0.7) * Math.cos(j * 0.6)) } })
  end

  def tower(r = 300, h = 1200, n = 24, m = 8)
    Cricket::Surface.new(Array.new(m) { |j| k = r * (1 + (0.3 * Math.sin(j * 0.8))); Array.new(n) { |i| a = 2 * Math::PI * i / n; Cricket::V3.new(k * Math.cos(a), k * Math.sin(a), h * j / (m - 1.0)) } }, closed_u: true)
  end

  def ring_surface
    Cricket::Surface.new(Array.new(12) { |j| b = 2 * Math::PI * j / 12; Array.new(24) { |i| a = 2 * Math::PI * i / 24; r = 500 + (150 * Math.cos(b)); Cricket::V3.new(r * Math.cos(a), r * Math.sin(a), 150 * Math.sin(b)) } }, closed_u: true, closed_v: true)
  end

  def ms
    t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
    (Process.clock_gettime(Process::CLOCK_MONOTONIC) - t) * 1000
  end
end
