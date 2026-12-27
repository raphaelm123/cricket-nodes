# frozen_string_literal: true

require 'uri'

module Cricket
  # The pages that help people on. They open in the browser, so they need the internet; Cricket itself does not.
  module Help
    SITE = 'https://github.com/raphaelm123/cricket-nodes'

    module_function

    # The form for a problem gets both versions filled in, and nothing else about the computer or the model.
    def url(page, sketchup: nil)
      case page
      when 'first_steps' then "#{SITE}/blob/main/docs/FIRST_STEPS.md"
      when 'problem' then "#{SITE}/issues/new?#{URI.encode_www_form({ template: 'problem.yml', cricket: VERSION, sketchup: sketchup }.compact)}"
      else raise CricketError, "There is no help page '#{page}'"
      end
    end
  end
end
