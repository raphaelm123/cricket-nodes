# frozen_string_literal: true

module Cricket
  # Boils a list down to the one number the search looks at.
  module Goals
    COMBINE = {
      'sum' => ->(v) { v.sum }, 'average' => ->(v) { v.sum / v.size.to_f },
      'largest' => ->(v) { v.max }, 'smallest' => ->(v) { v.min }
    }.freeze
    AIMS = { 'smallest' => ->(v, _) { v }, 'largest' => ->(v, _) { -v }, 'target' => ->(v, t) { (v - t).abs } }.freeze
  end

  node 'goal', 'Goal', category: 'Analysis',
       keywords: %w[galapagos optimise optimize optimisation evolutionary genetic fitness solver best search improve minimum maximum minimise maximise target limit constraint],
       doc: 'Says what the search for the best settings must improve, for example the least material or the most volume. Connect one number and choose the aim. ' \
            'Limits hold what a design must not break, as true or false values from Compare or Formula. Until you start a search it only reports how good ' \
            'the present design is.' do
    input :value, :number, access: :tree, doc: 'What to improve. Several values become one, see Combine'
    input :aim, :text, default: 'smallest', options: Goals::AIMS.keys, doc: 'Make it as small or as large as possible, or bring it close to Target'
    input :target, :number, default: 0, doc: 'The number to come close to, when Aim is target'
    input :must, :bool, access: :tree, default: [], label: 'Limits', doc: 'Conditions that must all be true, such as volume >= 1000. Designs that break one are not allowed'
    input :combine, :text, default: 'sum', options: Goals::COMBINE.keys, doc: 'How several values become one'
    output :score, :number, doc: 'Lower is better'
    output :allowed, :bool, doc: 'Are all limits kept?'
    output :value, :number, doc: 'The one number being improved'
    output :broken, :int, doc: 'How many limits are broken'
    compute do |i|
      values = [i[:value]].flatten.compact
      raise CricketError, 'There is no value to improve. Connect a number' if values.empty?

      v = Goals::COMBINE[i[:combine]].call(values)
      score = Goals::AIMS[i[:aim]].call(v, i[:target])
      raise CricketError, 'The value is too large to use' unless score.to_f.finite? && v.to_f.finite?

      broken = [i[:must]].flatten.count { |ok| !ok }
      { score: score, allowed: broken.zero?, value: v, broken: broken }
    end
  end
end
