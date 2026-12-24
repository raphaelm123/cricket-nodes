# frozen_string_literal: true

module Cricket
  # Runs a Search in small slices, each asked for by the canvas or by Claude, so that SketchUp stays alive in between
  # and stopping always works. One search for each of the two.
  module Searching
    SLICE = 0.25
    SECONDS = 30
    LONGEST = 600
    @running = {}

    module_function

    def start(who, graph, goal: nil, controls: nil, seconds: nil, context: Context.new)
      s = Search.new(graph, context, goal: goal, controls: controls, budget: { seconds: limit(seconds || SECONDS) })
      @running[who] = s
      more(who)
    end

    def more(who)
      s = running(who)
      s.work(SLICE)
      message(s)
    end

    def stop(who) = message(running(who).stop && running(who))

    # Goes on where it ended.
    def longer(who, seconds: SECONDS)
      s = running(who)
      s.resume({ seconds: limit(s.progress[:seconds] + seconds) })
      more(who)
    end

    def forget(who) = @running.delete(who)
    def running(who) = @running[who] || raise(CricketError, 'There is no search to go on with. Start a new one')

    def limit(seconds)
      raise CricketError, 'Give the search a number of seconds, more than 0' unless seconds.is_a?(Numeric) && seconds.positive?

      seconds.clamp(1, LONGEST)
    end

    def message(search)
      p = search.progress
      now = search.start
      m = { t: 'search', node: search.goal, done: search.done?, part: p[:part].round(3), tries: p[:tries], combinations: p[:combinations],
            now: short(now), best: short(search.best), trouble: p[:trouble], failed: p[:failed], not_allowed: p[:not_allowed] }
      return m unless search.done?

      m.merge(designs: designs(search, now), controls: search.controls.to_h { |c| [c[:id], c[:title]] },
              left_out: search.left_out.map { |o| "#{o[:title]}: #{o[:why]}" })
    end

    def short(design) = design && { value: design[:value], allowed: design[:allowed] }

    # The best one first, then others that clearly differ. None when nothing beats the present settings.
    def designs(search, now)
      best = search.best
      return [] if best.nil? || best[:value].nil? || (now && now[:values] == best[:values])

      ([best] + search.top(4)).uniq { |d| d[:values] }.first(4).reject { |d| now && d[:values] == now[:values] }
                              .map { |d| d.slice(:values, :value, :allowed) }
    end
  end
end
