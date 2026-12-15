# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'write_gate_test_support'

# The noise signals of HTM::WriteGate, each on its own
class WriteGateSignalsTest < Minitest::Test
  include WriteGateTestSupport

  Gate = HTM::WriteGate

  # ---- Lines ----

  def test_lines_drops_blank_lines_and_trailing_whitespace
    assert_equal ['one', '  two'], Gate::Lines.of("one  \n\n  two\n   \n")
  end

  def test_lines_share_counts_characters_not_lines
    lines = ['a' * 90, 'bbbbb', 'ccccc']

    assert_in_delta 0.1, Gate::Lines.share(lines, %w[bbbbb ccccc])
  end

  def test_lines_share_of_nothing_is_zero
    assert_in_delta 0.0, Gate::Lines.share([], [])
  end

  # ---- TerminalOutput ----

  def test_terminal_output_scores_package_manager_output
    assert_operator Gate::TerminalOutput.score(BUNDLE_OUTPUT), :>=, 0.9
  end

  def test_terminal_output_recognises_other_tools
    npm = "npm warn deprecated inflight@1.0.6\nadded 312 packages in 9s\nfound 0 vulnerabilities\n"
    pip = "Collecting requests\n  Downloading requests-2.32.3-py3-none-any.whl\nSuccessfully installed requests-2.32.3\n"
    log = "2026-03-04 10:11:12 INFO started\n2026-03-04 10:11:13 WARN slow\n2026-03-04 10:11:14 ERROR failed\n"

    [npm, pip, log].each { assert_in_delta 1.0, Gate::TerminalOutput.score(it), 0.001, it }
  end

  def test_terminal_output_ignores_a_memory_that_quotes_a_command
    text = "To set up the project run:\n$ bundle install\nThen copy the sample config and edit the database section."

    assert_in_delta 0.0, Gate::TerminalOutput.score(text)
  end

  def test_terminal_output_ignores_prose_and_markdown
    markdown = "# Using PostgreSQL\n\nInstalling the extension is one command.\n\n- Building the index takes a minute\n"

    assert_in_delta 0.0, Gate::TerminalOutput.score(PROSE)
    assert_in_delta 0.0, Gate::TerminalOutput.score(markdown)
  end

  def test_terminal_output_is_diluted_by_the_prose_around_it
    text = "#{'The install finally worked after we cleared the cache and pinned the compiler. ' * 4}\n#{BUNDLE_OUTPUT}"

    assert_operator Gate::TerminalOutput.score(text), :<, 0.7
  end

  # ---- StackTrace ----

  def test_stack_trace_scores_a_ruby_trace
    assert_operator Gate::StackTrace.score(RUBY_TRACE), :>=, 0.7
  end

  def test_stack_trace_scores_python_java_javascript_and_go
    python = "Traceback (most recent call last):\n  File \"app.py\", line 3, in <module>\n    main()\n  " \
             "File \"app.py\", line 9, in main\n    run(None)\nTypeError: bad\n"
    java = "java.lang.IllegalStateException: boom\n\tat com.acme.Order.total(Order.java:42)\n" \
           "\tat com.acme.Cart.sum(Cart.java:17)\n\tat com.acme.Main.main(Main.java:8)\n"
    node = "TypeError: x is not a function\n    at run (/srv/app/index.js:10:5)\n    " \
           "at /srv/app/boot.js:3:1\n    at Module._compile (node:internal/modules/cjs/loader:1105:14)\n"
    go = "panic: nil map\n\ngoroutine 1 [running]:\nmain.run()\n\t/srv/app/main.go:12 +0x1d\nmain.main()\n" \
         "\t/srv/app/main.go:7 +0x17\n\t/srv/app/boot.go:3 +0x11\n"

    { python:, java:, node: }.each { |name, text| assert_operator Gate::StackTrace.score(text), :>=, 0.7, name }
    assert_operator Gate::StackTrace.score(go), :>=, 0.3
  end

  def test_stack_trace_needs_three_frames
    text = "It failed at app/models/order.rb:42:in `customer_name'\n\tfrom bin/invoice.rb:8:in `<main>'"

    assert_in_delta 0.0, Gate::StackTrace.score(text)
  end

  def test_stack_trace_ignores_prose
    assert_in_delta 0.0, Gate::StackTrace.score(PROSE)
    assert_in_delta 0.0, Gate::StackTrace.score('We looked at the file order.rb at line 42 and at invoice.rb at line 17.')
  end

  def test_frame_lines_take_the_source_line_under_a_python_frame
    lines = ['  File "app.py", line 3, in <module>', '    main()', 'TypeError: bad']

    assert_equal lines.first(2), Gate::StackTrace.frame_lines(lines)
  end

  def test_frame_needs_a_python_frame_before_an_indented_line
    refute Gate::StackTrace.frame?('    main()', 'some prose')
    refute Gate::StackTrace.frame?('    main()', nil)
    assert Gate::StackTrace.frame?('    main()', '  File "app.py", line 3, in <module>')
  end

  # ---- Acknowledgement ----

  def test_acknowledgement_scores_trivial_replies
    ['ok', 'OK.', 'Done!', 'thanks', 'Thank you!', 'ok, thanks', 'Got it.', 'LGTM', '+1', 'yes'].each do |text|
      assert_in_delta 1.0, Gate::Acknowledgement.score(text), 0.001, text
    end
  end

  def test_acknowledgement_ignores_anything_with_content
    ['ok, use port 5433', 'Done: migrated the users table', 'No, the limit is 500', 'okra', PROSE].each do |text|
      assert_in_delta 0.0, Gate::Acknowledgement.score(text), 0.001, text
    end
  end

  def test_acknowledgement_normalize
    assert_equal 'ok thanks', Gate::Acknowledgement.normalize('  OK,  thanks!! ')
    assert_equal '', Gate::Acknowledgement.normalize('ok ' * 20)
  end

  # ---- Dump ----

  def test_dump_scores_a_long_run_with_no_sentence_breaks
    json = "{#{(1..120).map { %("key#{it}":"value#{it}") }.join(',')}}"

    assert_operator json.length, :>, Gate::Dump::MIN_LENGTH
    assert_in_delta Gate::Dump::MAX_SCORE, Gate::Dump.score(json)
  end

  def test_dump_ignores_short_content
    assert_in_delta 0.0, Gate::Dump.score('x' * (Gate::Dump::MIN_LENGTH - 1))
  end

  def test_dump_ignores_long_prose_and_lists
    list = (1..60).map { "- item number #{it} of the release checklist" }.join("\n")

    assert_in_delta 0.0, Gate::Dump.score("#{PROSE} " * 20)
    assert_in_delta 0.0, Gate::Dump.score(list)
  end

  def test_dump_run_length_is_the_average_between_breaks
    assert_equal 10, Gate::Dump.run_length("#{'a' * 9}. #{'b' * 9}. #{'c' * 8}")
  end

  # ---- IgnorePatterns ----

  def test_ignore_patterns
    assert_in_delta 1.0, Gate::IgnorePatterns.score('heartbeat 12', [/\Aheartbeat \d+\z/])
    assert_in_delta 0.0, Gate::IgnorePatterns.score('a real memory', [/\Aheartbeat \d+\z/])
    assert_in_delta 0.0, Gate::IgnorePatterns.score('heartbeat 12', [])
  end
end
