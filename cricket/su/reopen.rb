# frozen_string_literal: true

module Cricket
  # Only on explicit request. Leave the normal save prompts enabled and never
  # replace an active document that appeared while this command was running.
  module Reopen
    module_function

    def available?(m, path)
      m.valid? && m == Sketchup.active_model && m.path == path && !m.active_path &&
        !Held.pending? && !SliderHistory.busy? && !Host.temporary?(m) &&
        !Editor.visible? && !CurveWindow.visible? && !PackWindow.visible?
    end

    def local_file?(path)
      !path.empty? && !path.start_with?('//', '\\\\') && File.extname(path).downcase == '.skp' &&
        File.file?(path) && File.readable?(path) && File.writable?(path)
    end

    def ask
      m = Host.model
      path = m.path.to_s.dup
      unless local_file?(path)
        return UI.messagebox('Save a writable local SketchUp file first, then try again.')
      end
      unless available?(m, path)
        return UI.messagebox('Finish editing and close the Cricket windows before reopening the model.')
      end

      question = "Save and reopen #{File.basename(path)}?\n\n" \
                 "This saves over the current file and clears all undo and redo history for this model, " \
                 "including work outside Cricket. It may reduce memory use. A full restart may still be needed."
      return unless UI.messagebox(question, MB_YESNO) == IDYES
      return unless available?(m, path) && local_file?(path)

      unless m.save && available?(m, path) && !m.modified? && local_file?(path) && File.size?(path)
        return UI.messagebox('Cricket could not confirm a complete save. The model was left open.')
      end

      SliderHistory.reset
      m.close(false)
      return if m.valid? && m == Sketchup.active_model

      closed = true
      current = Sketchup.active_model
      if Sketchup.platform == :platform_win && current && current.valid? && (current.modified? || !current.path.to_s.empty?)
        return UI.messagebox('Another model is active. Open the saved file manually.')
      end

      status = Sketchup.open_file(path, with_status: true)
      opened = Sketchup.active_model
      unless status == Sketchup::Model::LOAD_STATUS_SUCCESS && opened && opened.valid? && File.identical?(opened.path, path)
        return UI.messagebox('The file was saved. Check the active model and reopen the saved file manually if needed.')
      end
      Sketchup.status_text = 'Cricket reopened the saved model. Undo history has been cleared.'
    rescue StandardError => e
      Cricket.log(e)
      UI.messagebox(closed ? 'The file was saved. Reopen it manually.' : 'Cricket could not confirm the save and reopen. Check the model before continuing.')
    end
  end
end
