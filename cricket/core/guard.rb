# frozen_string_literal: true

module Cricket
  # Runs a piece of a person's own code and stops it when it takes too long or fills the memory, whatever the code does.
  # The code stays on the main thread, as SketchUp asks. One other thread keeps an eye on it.
  module Guard
    class Stop < Exception; end # rubocop:disable Lint/InheritException -- a plain rescue in the code must not catch it

    Watch = Struct.new(:thread, :till, :tag, :room, :why, :told, :over)
    EVERY = 0.05
    MEMORY = 4 * (1024**3) # more than this on top of what was in use before

    @lock = Mutex.new

    module_function

    # Gives [what the block gives, nil], or [nil, :time or :memory] when it was stopped.
    def run(seconds, memory: MEMORY)
      watch = Watch.new(Thread.current, clock + seconds, Object.new, memory, nil, 0)
      out = nil
      Thread.handle_interrupt(Stop => :never) do
        before = begin_watch(watch)
        # Threads that the code starts land in the same group as the thread that runs it.
        home = Thread.current.group
        mine = ThreadGroup.new.add(Thread.current)
        begin
          catch(watch.tag) do
            out = Thread.handle_interrupt(Stop => :immediate) { yield }
          ensure
            watch.over = true
          end
        rescue Stop
          nil
        ensure
          home.add(Thread.current)
          mine.list.each(&:kill)
          end_watch(before)
        end
      end
      watch.why ? [nil, watch.why] : [out, nil]
    end

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    def begin_watch(watch)
      used # made ready here: a busy main thread would keep the other one waiting for it
      @lock.synchronize do
        before = @watch
        @watch = watch
        @seen = clock
        ThreadGroup::Default.add(@thread = Thread.new { look }) unless @thread&.alive?
        before
      end
    end

    def end_watch(before)
      @lock.synchronize { @watch = before }
      @trace&.disable
      @trace = nil
      # A stop that came just as the code was ready must not hit something else later.
      while Thread.pending_interrupt?(Stop)
        begin
          Thread.handle_interrupt(Stop => :immediate) { Thread.pass }
        rescue Stop
          nil
        end
      end
    end

    def look
      base = used
      now = nil
      loop do
        sleep EVERY
        @lock.synchronize do
          unless (w = @watch)
            now = nil
            base = used
            Thread.exit if clock - @seen > 5
            next
          end
          base = used if now.nil?
          now = w
          w.why ||= :time if clock > w.till
          w.why ||= :memory if used - base > w.room
          stop(w) if w.why
        end
      end
    end

    # First an error. Code that catches even that is left at its next line, in a way that nothing can catch.
    def stop(watch)
      watch.told += 1
      watch.thread.raise(Stop)
      return if watch.told < 2 || @trace

      @trace = TracePoint.new(:line, :b_call, :c_call) do |event|
        # Never in this file itself: the way out has to stay open.
        throw watch.tag if Thread.current == watch.thread && !watch.over && event.path != __FILE__
      end
      @trace.enable
    end

    # Memory of this program in bytes, 0 when that cannot be found out.
    def used
      @ask ||= begin
        require 'fiddle'
        RUBY_PLATFORM.include?('darwin') ? asks_mac : asks_windows
      rescue StandardError, LoadError
        -> { 0 }
      end
      @ask.call
    end

    # What the Activity Monitor calls Memory, with what macOS has squeezed or put aside: ri_phys_footprint in the
    # rusage_info_v0 of <sys/resource.h>, after a uuid of 16 bytes and seven numbers of 8.
    def asks_mac
      f = Fiddle::Function.new(Fiddle::Handle::DEFAULT['proc_pid_rusage'], [Fiddle::TYPE_INT, Fiddle::TYPE_INT, Fiddle::TYPE_VOIDP], Fiddle::TYPE_INT)
      store = Fiddle::Pointer.malloc(96, Fiddle::RUBY_FREE)
      -> { f.call(Process.pid, 0, store).zero? ? store[72, 8].unpack1('Q') : 0 }
    end

    def asks_windows
      k = Fiddle.dlopen('kernel32')
      size = Fiddle::SIZEOF_VOIDP
      me = Fiddle::Function.new(k['GetCurrentProcess'], [], Fiddle::TYPE_VOIDP).call
      f = Fiddle::Function.new(k['K32GetProcessMemoryInfo'], [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_INT], Fiddle::TYPE_INT)
      long = 8 + (size * 8)
      store = Fiddle::Pointer.malloc(long, Fiddle::RUBY_FREE)
      store[0, 4] = [long].pack('L')
      # PagefileUsage: also what Windows has put aside.
      -> { f.call(me, store, long).zero? ? 0 : store[8 + (size * 6), size].unpack1(size == 8 ? 'Q' : 'L') }
    end
  end
end
