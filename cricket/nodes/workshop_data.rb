# frozen_string_literal: true

module Cricket
  node 'component_info', 'Component information', category: 'Measure',
       keywords: %w[metadata name layer tag definition attribute],
       doc: 'Connect Components from From the model. Reads the instance name, definition, tag and material. Key reads an attribute from the CricketPublic dictionary of a live instance only.' do
    input :component, :geometry
    input :key, :text, default: ''
    output :name, :text
    output :definition, :text
    output :tag, :text
    output :material, :text
    output :value, :text
    compute do |i, ctx|
      c = i[:component]
      raise CricketError, 'Connect a placed copy or component' unless c.is_a?(Instance)

      meta = c.details || {}
      value = ''
      unless i[:key].empty?
        value = meta.dig(:attributes, i[:key])
        ctx.warn('No such live attribute') if value.nil?
      end
      { name: c.name.to_s, definition: meta[:definition].to_s, tag: meta[:tag].to_s,
        material: c.color.to_s, value: value.to_s }
    end
  end

  node 'validate', 'Validate', category: 'Analysis', keywords: %w[assert warning error rule],
       doc: 'Test a condition and pass the value through. A failed check can warn or stop this branch.' do
    input :value, :any, access: :tree
    input :valid, :bool
    input :message, :text, default: 'Check the design'
    input :stop, :bool, default: false
    output :value, :any, access: :tree
    output :valid, :bool
    compute do |i, ctx|
      unless i[:valid]
        raise CricketError, i[:message] if i[:stop]
        ctx.warn(i[:message])
      end
      { value: i[:value], valid: i[:valid] }
    end
  end

  node 'dictionary', 'Dictionary', category: 'Lists', keywords: %w[lookup map key],
       doc: 'Find a value by its text key. Keys must be unique. A missing key returns the fallback and false.' do
    input :keys, :text, access: :list
    input :values, :any, access: :list
    input :key, :text
    input :fallback, :any, required: false
    output :value, :any
    output :found, :bool
    compute do |i|
      raise CricketError, 'Give one value per key' unless i[:keys].size == i[:values].size
      map = i[:keys].zip(i[:values]).to_h
      raise CricketError, 'Keys must be unique' unless map.size == i[:keys].size
      { value: map.fetch(i[:key], i[:fallback]), found: map.key?(i[:key]) }
    end
  end

  node 'weighted_random', 'Weighted random', category: 'Lists', keywords: %w[probability pick choice],
       doc: 'Pick items with replacement. A weight of zero excludes an item. The same seed repeats the selection.' do
    input :items, :any, access: :list
    input :weights, :number, access: :list
    input :count, :int, default: 1, min: 1
    input :seed, :int, default: 1
    output :items, :any, access: :list
    output :indices, :int, access: :list
    compute do |i|
      weights = i[:weights]
      raise CricketError, 'Give one non-negative weight per item' if weights.size != i[:items].size || weights.any?(&:negative?)
      total = 0.0
      ends = weights.map { |w| total += w }
      raise CricketError, 'Use a finite positive weight total' unless total.positive? && total.finite?
      rng = Rng.new(i[:seed])
      ids = Array.new(i[:count]) do
        t = [rng.float * total, total.prev_float].min
        ends.bsearch_index { |x| x > t }
      end
      { items: ids.map { |k| i[:items][k] }, indices: ids }
    end
  end

  node 'material_library', 'Material library', category: 'Making', keywords: %w[stock price density catalogue],
       doc: 'Select a stock record by name. Connect columns from a local spreadsheet. Dimensions in mm, density in kg per cubic metre and cost per sheet.' do
    input :name, :text
    input :names, :text, access: :list
    %i[width height thickness density price].each do |key|
      input key, :number, access: :list
      output key, :number
    end
    output :per_area, :number, doc: 'Price per square metre'
    output :weight, :number, doc: 'Kilograms per sheet'
    compute do |i|
      k = i[:names].index(i[:name])
      raise CricketError, 'Select one unique material name' unless k && i[:names].count(i[:name]) == 1
      row = %i[width height thickness density price].to_h do |key|
        a = i[key]
        raise CricketError, "Check column #{key}" unless a.size == i[:names].size && a[k] && (a[k].positive? || (key == :price && a[k].zero?))
        [key, a[k]]
      end
      area = row[:width] * row[:height] / 1e6
      row.merge(per_area: row[:price] / area, weight: area * row[:thickness] * row[:density] / 1000)
    end
  end

  node 'hardware_schedule', 'Hardware schedule', category: 'Making', keywords: %w[bolts screws purchase cost],
       doc: 'Total matching hardware codes in first-use order. Adds spare pieces per code and rounds purchases up to whole packs.' do
    input :codes, :text, access: :list
    input :counts, :int, access: :list, default: []
    input :spare, :number, default: 0, min: 0, max: 100, doc: 'Percent'
    input :pack, :int, default: 1, min: 1
    output :codes, :text, access: :list
    output :needed, :int, access: :list
    output :packs, :int, access: :list
    output :buy, :int, access: :list
    compute do |i|
      counts = i[:counts]
      raise CricketError, 'Give one count per code' unless counts.empty? || counts.size == i[:codes].size
      total = Hash.new(0)
      i[:codes].each_with_index do |code, j|
        n = counts.fetch(j, 1)
        raise CricketError, 'Check the code and count' if code.strip.empty? || n.negative?
        total[code] += n
      end
      packs = total.values.map { |n| ((n * (100 + i[:spare])) / (100.0 * i[:pack])).ceil }
      { codes: total.keys, needed: total.values, packs: packs, buy: packs.map { |n| n * i[:pack] } }
    end
  end
end
