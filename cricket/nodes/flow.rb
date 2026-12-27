# frozen_string_literal: true

module Cricket
  # Two nodes that pass on their input and say whether it is worked out. The evaluator does that part, see DECIDES there.
  module Passing
    module_function

    def on?(value)
      v = value.is_a?(Array) ? value.flatten : [value]
      raise CricketError, 'On: give one yes or no, not a list' unless v.size == 1 && [true, false].include?(v[0])

      v[0]
    end
  end

  node 'data_gate', 'Data gate', category: 'Lists', keywords: %w[stop pause block later expensive slow stream filter wait on off],
       doc: 'Passes on its input untouched. While On is off, what only leads here is not worked out and what comes after it waits, ' \
            'so a slow part costs nothing until you want it. Drawings and files always include it.' do
    input :value, :any, access: :tree
    input :on, :bool, access: :tree, default: true
    output :value, :any
    compute do |i|
      Passing.on?(i[:on])
      i[:value]
    end
  end

  node 'freeze', 'Freeze', category: 'Lists', keywords: %w[hold lock keep pause remember cache data dam slow],
       doc: 'Passes on its input untouched. While On is on, it keeps the result it had and nothing before it is worked out again. ' \
            'It says so when that result is older than the settings. Drawings and files always use up-to-date results.' do
    input :value, :any, access: :tree
    input :on, :bool, access: :tree, default: false
    output :value, :any
    compute do |i|
      Passing.on?(i[:on])
      i[:value]
    end
  end
end
