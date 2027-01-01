# frozen_string_literal: true

module Cricket
  # Advisory only. A failed measurement must never invalidate a committed edit.
  module MemoryNotice
    MESSAGE = 'SketchUp is using a lot of memory. Save your work. Extensions > Cricket > Save, Close & Reopen clears undo history. Restart SketchUp if needed.'
    FALLBACK = 6 * 1024**3

    module_function

    def check
      return if @shown

      @limit ||= threshold
      return unless Guard.used >= @limit

      @shown = true
      Sketchup.status_text = MESSAGE
      Editor.send(t: 'toast', level: 'warn', text: MESSAGE) if defined?(Editor) && Editor.visible?
    rescue StandardError, LoadError
      nil
    end

    def threshold
      require 'fiddle'
      if RUBY_PLATFORM.include?('darwin')
        require 'etc'
        bytes = Etc.sysconf(Etc::SC_PHYS_PAGES) * Etc.sysconf(Etc::SC_PAGESIZE)
      elsif RUBY_PLATFORM.match?(/mingw|mswin/)
        kernel = Fiddle.dlopen('kernel32')
        query = Fiddle::Function.new(kernel['GlobalMemoryStatusEx'], [Fiddle::TYPE_VOIDP], Fiddle::TYPE_INT)
        data = Fiddle::Pointer.malloc(64, Fiddle::RUBY_FREE)
        data[0, 4] = [64].pack('V')
        return FALLBACK if query.call(data).zero?

        bytes = data[8, 8].unpack1('Q<')
      else
        return FALLBACK
      end
      bytes.positive? ? bytes * 2 / 5 : FALLBACK
    rescue StandardError, LoadError
      FALLBACK
    end
  end
end
