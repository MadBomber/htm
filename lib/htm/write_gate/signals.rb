# frozen_string_literal: true

class HTM
  module WriteGate
    # The lines of a text and how much of it a set of them is. The line
    # signals score by characters, not line count, so one long paragraph of
    # prose outweighs the three short lines of output quoted under it.
    module Lines
      module_function

      # @param text [String]
      # @return [Array<String>] the non-blank lines, without trailing whitespace
      def of(text) = text.to_s.each_line.map(&:rstrip).reject(&:empty?)

      # @param lines [Array<String>] every non-blank line
      # @param matched [Array<String>] the lines a signal recognised
      # @return [Float] share of the characters that are on matched lines, 0.0 to 1.0
      def share(lines, matched)
        total = lines.sum(&:length)
        total.zero? ? 0.0 : (matched.sum(&:length).to_f / total).round(2)
      end
    end

    # Terminal and package-manager output: shell prompts, bundler, npm,
    # pip, cargo, apt, docker and git progress lines, ANSI escapes,
    # progress bars and timestamped log lines.
    module TerminalOutput
      # Fewer recognised lines than this never score: a memory may quote a command
      MIN_LINES = 3

      # One pattern per kind of line
      PATTERNS = [
        /\A\s*[$❯➜] \S/,                                                      # "$ bundle install"
        /\A[\w.-]+@[\w.-]+:\S* ?[$#] /,                                        # "me@host:~/src$ ls"
        /\e\[[0-9;]*[A-Za-z]/,                                                 # ANSI escape sequence
        /\A(?:Using|Installing|Fetching) [\w.-]+ \d+(?:\.\w+)+/,               # bundler gem lines
        /\AFetching (?:gem metadata|source index|https?:)/,
        /\A(?:Resolving dependencies|Bundle (?:complete|updated)!|Bundled gems are installed)/,
        /\Anpm (?:warn|err!|notice|error)\b/i,
        /\A(?:added|removed|changed|audited) \d+ packages?\b/,
        /\Afound \d+ vulnerabilit/,
        /\Ayarn (?:install|add|run) v\d/,
        %r{\A\[\d+/\d+\] },                                                    # yarn and ninja steps
        /\A\s*(?:Collecting|Downloading|Using cached|Building wheels? for|Installing collected packages:) ?\S/,
        /\A\s*(?:Requirement already satisfied:|Successfully (?:installed|built|uninstalled)) /,
        /\A\s+(?:Compiling|Downloaded|Downloading|Finished|Running|Checking|Updating|Fresh) \S/, # cargo
        /\Amake(?:\[\d+\])?: /,
        /\Ago: (?:downloading|finding) /,
        /\A(?:Get|Hit|Ign):\d+ /,                                              # apt
        /\A(?:Reading package lists|Building dependency tree|Reading state information)/,
        /\A(?:Setting up|Unpacking|Preparing to unpack|Selecting previously unselected) /,
        /\A==> /,                                                              # homebrew
        %r{\A(?:Step \d+/\d+ :| ---> |#\d+ (?:\[|DONE|CACHED|\d+\.\d+ ))},     # docker build
        /\A\h{12}: (?:Pulling|Pull complete|Waiting|Download|Extracting|Verifying|Already exists)/,
        /\A(?:remote: |(?:Enumerating|Counting|Compressing|Receiving|Unpacking) objects: |Resolving deltas: )/,
        /\d{1,3}%\s*[|\[][#=█▓░ >.-]{5,}/, # progress bar
        /\A\[?\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}\S*\]? .*\b(?:DEBUG|INFO|WARN(?:ING)?|ERROR|FATAL|TRACE)\b/,
        /\A[DIWEF], \[\d{4}-\d{2}-\d{2}T/ # Ruby Logger
      ].freeze

      PATTERN = Regexp.union(PATTERNS)

      module_function

      # @param text [String]
      # @return [Float] share of the text that is terminal output, 0.0 with fewer than MIN_LINES such lines
      def score(text)
        lines = Lines.of(text)
        matched = lines.grep(PATTERN)
        matched.size < MIN_LINES ? 0.0 : Lines.share(lines, matched)
      end
    end

    # Stack traces: Ruby, Python, Java, JavaScript, .NET, Go and Rust frames.
    module StackTrace
      # Fewer frames than this never score: a memory may name the line that failed
      MIN_FRAMES = 3

      # A Python frame; the source line printed under it belongs to the trace too
      PYTHON_FRAME = /\A\s*File "[^"]+", line \d+/

      # One pattern per kind of frame line
      PATTERNS = [
        /\A\s*(?:from )?\S+\.(?:rb|rake|erb|ru|gemspec):\d+:in [`']/, # Ruby
        PYTHON_FRAME,
        /\ATraceback \(most recent call last\):/,
        /\A\s*at \S.*[(:]\S*:\d+(?::\d+)?\)?\s*\z/,                     # Java, JavaScript, Rust
        /\A\s*at \S+\((?:Native Method|Unknown Source)\)\s*\z/,
        /\A\s*at \S.* in \S.*:line \d+\s*\z/,                           # .NET
        /\A\s*\.\.\. \d+ (?:more|common frames omitted)\s*\z/,
        /\ACaused by: /,
        /\Agoroutine \d+ \[/, # Go
        /\A\t\S+\.go:\d+(?: \+0x\h+)?\s*\z/,
        /\A\s*\d+: +(?:0x\h+ - )?\w+(?:::[\w<>{}$]+)+/ # Rust backtrace
      ].freeze

      PATTERN = Regexp.union(PATTERNS)

      module_function

      # @param text [String]
      # @return [Float] share of the text that is stack frames, 0.0 with fewer than MIN_FRAMES frames
      def score(text)
        lines = Lines.of(text)
        frames = frame_lines(lines)
        frames.size < MIN_FRAMES ? 0.0 : Lines.share(lines, frames)
      end

      # @param lines [Array<String>] non-blank lines
      # @return [Array<String>] the frame lines, each Python frame with the source line under it
      def frame_lines(lines)
        lines.each_with_index.select { |line, index| frame?(line, index.zero? ? nil : lines[index - 1]) }.map(&:first)
      end

      # @param line [String]
      # @param previous [String, nil] the line before it
      # @return [Boolean] whether line is a frame, or the source line of the Python frame before it
      def frame?(line, previous)
        line.match?(PATTERN) || (line.start_with?('    ') && previous.to_s.match?(PYTHON_FRAME))
      end
    end

    # Trivial acknowledgements: "ok", "Done.", "thanks, got it".
    module Acknowledgement
      # Longer content is never an acknowledgement, whatever it says
      MAX_LENGTH = 40

      PHRASES = [
        'ok', 'okay', 'k', 'kk', 'done', 'yes', 'yep', 'yeah', 'yup', 'no', 'nope', 'thanks', 'thank you', 'thx', 'ty',
        'sure', 'cool', 'great', 'nice', 'good', 'fine', 'perfect', 'awesome', 'noted', 'ack', 'roger', 'understood',
        'agreed', 'lgtm', 'alright', 'right', 'correct', 'exactly', 'got it', 'sounds good', 'looks good', 'will do',
        'on it', 'no problem', 'np', 'makes sense', 'i see', 'all good', 'all set', '+1'
      ].freeze

      PATTERN = begin
        phrase = Regexp.union(PHRASES.sort_by { -it.length })
        /\A#{phrase}(?: #{phrase})*\z/
      end

      module_function

      # @param text [String]
      # @return [Float] 1.0 when the text is nothing but acknowledgements, else 0.0
      def score(text) = normalize(text).match?(PATTERN) ? 1.0 : 0.0

      # @param text [String]
      # @return [String] lowercase, punctuation dropped, single spaces; "" when over MAX_LENGTH
      def normalize(text)
        stripped = text.to_s.strip
        return '' if stripped.length > MAX_LENGTH

        stripped.downcase.gsub(/[.!,;:…?]+/, ' ').squeeze(' ').strip
      end
    end

    # Long dumps with few sentence breaks: minified JSON, base64, CSV,
    # hex, a pasted file. Prose and lists have a break every line or two.
    module Dump
      # Shorter content is never a dump
      MIN_LENGTH = 1000
      # Average characters per sentence break at which the score starts and peaks
      PROSE_RUN = 300
      DUMP_RUN = 1000
      # Never quite certain: it is the weakest of the signals
      MAX_SCORE = 0.9

      # A sentence end, or the start of a list item
      BREAK = /[.!?](?=\s|\z)|^\s*(?:[-*+]|\d+[.)])\s/

      module_function

      # @param text [String]
      # @return [Float] 0.0 for short or well-punctuated text, up to MAX_SCORE as the breaks thin out
      def score(text)
        text = text.to_s
        return 0.0 if text.length < MIN_LENGTH

        (((run_length(text) - PROSE_RUN).to_f / (DUMP_RUN - PROSE_RUN)).clamp(0.0, 1.0) * MAX_SCORE).round(2)
      end

      # @param text [String]
      # @return [Integer] average characters between sentence breaks
      def run_length(text) = text.length / (text.scan(BREAK).size + 1)
    end

    # The user's own patterns (write_gate.ignore_patterns): content that
    # matches one is never worth storing, whatever else it says.
    module IgnorePatterns
      module_function

      # @param text [String]
      # @param patterns [Array<Regexp>]
      # @return [Float] 1.0 when any pattern matches, else 0.0
      def score(text, patterns) = patterns.any? { text.to_s.match?(it) } ? 1.0 : 0.0
    end
  end
end
