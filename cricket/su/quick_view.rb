# frozen_string_literal: true

module Cricket
  # Profiles are the thick outlines of SketchUp's edge style. With thousands of copies they make every
  # picture slow, so they go off when Cricket is first used in a model. Whoever turns them on again
  # in Styles keeps them: it happens once for each model.
  module QuickView
    OPTION = 'DrawSilhouettes'
    @done = {}.compare_by_identity

    module_function

    def wanted? = Sketchup.read_default('Cricket', 'profiles_off', true) ? true : false

    def start(model)
      return if @done[model] || !wanted?

      @done[model] = true
      return unless model.rendering_options[OPTION]

      model.rendering_options[OPTION] = false
      Sketchup.status_text = 'Cricket turned profiles off to work faster. Extensions > Cricket brings them back.'
    end

    def toggle(model)
      on = !wanted?
      Sketchup.write_default('Cricket', 'profiles_off', on)
      @done[model] = true
      model.rendering_options[OPTION] = !on
    end
  end
end
