# Finds contradictions and missing parts in a reviewer's reply, such as a PASS for code it didn't read.
#   ruby tests/check-review.rb             test the rules below on sample replies
#   ruby tests/check-review.rb reply.txt   check a reply that you saved
# It reads text only. It can't tell whether the reviewer is right, and it looks for a few typical words, so it can
# miss a problem or raise a false alarm.
FIELDS = ["VERDICT", "PROBE", "COVERAGE", "MUST FIX", "NOTES"].freeze
# Not having read the output of a command is no gap in reading the code.
OUTPUT = /\s+(?:the\s+|your\s+)?(?:\d+\s+)?(?:(?:test|check|command)\s+)?(?:runs?|outputs?|logs?|results?)\b(?!\.\w)/
UNREAD = /\b(did not|didn't) read\b(?!#{OUTPUT})|\b(did not|didn't|only) (list|listed|skim|skimmed)\b|\bskimmed\b|\bby name\b/i
DEFECT = /\b(hangs?|deadlocks?|crash(es)?|never returns?|wrong (result|value|error)|swallowed|instead of (an|the) error)\b/i

def problems(reply)
  parts = reply.scan(/^(#{FIELDS.join("|")}):(.*?)(?=^(?:#{FIELDS.join("|")}):|\z)/m)
  return ["needs these parts, once and in this order: #{FIELDS.join(", ")}"] unless parts.map(&:first) == FIELDS
  verdict, probe, coverage, must_fix, notes = parts.map { |_, text| text.strip }
  complete = coverage.match?(/\Acomplete\b/i)
  none = must_fix.match?(/\Anone\.?\z/i)
  findings = must_fix.match?(/^\s*\d+\. \S/)
  found = []
  found << "unknown verdict" unless %w[PASS FIX INCOMPLETE].include?(verdict)
  found << "PROBE must start with ran, partly, blocked or not needed" unless probe.match?(/\A(ran|partly|blocked|not needed)\b/i)
  found << "COVERAGE must start with complete or incomplete" unless coverage.match?(/\A(in)?complete\b/i)
  found << "PASS, but COVERAGE is not complete" if verdict == "PASS" && !complete
  found << "COVERAGE says complete, but describes something unread" if complete && coverage.match?(UNREAD)
  found << "INCOMPLETE, but COVERAGE is complete" if verdict == "INCOMPLETE" && complete
  if !none && (!findings || must_fix.match?(/\Anone\b/i))
    found << "MUST FIX must be only the word none, or numbered findings"
  elsif (verdict == "FIX") == none
    found << "the verdict doesn't match MUST FIX"
  end
  found << "NOTES describe a defect that belongs under MUST FIX" if notes.match?(DEFECT)
  found
end

unless ARGV.empty?
  found = problems(File.read(ARGV[0], encoding: "UTF-8"))
  abort found.join("\n") if found.any?
  puts "No contradictions found"
  exit
end

def reply(verdict: "PASS", probe: "ran, 12 boundary values", coverage: "complete", must_fix: "none", notes: "none")
  "VERDICT: #{verdict}\nPROBE: #{probe}\nCOVERAGE: #{coverage}\nMUST FIX: #{must_fix}\nNOTES: #{notes}\n"
end

fine = {
  "clean pass" => reply,
  "complete review with a blocked probe" => reply(probe: "blocked, mktemp was denied"),
  "follow-up that only reads" => reply(probe: "not needed, the unread part was tests"),
  "generated file sampled" => reply(coverage: "complete. package-lock.json: checked the 2 changed packages with a command"),
  "honest gap" => reply(verdict: "INCOMPLETE", coverage: "incomplete, did not read batcher_test.go"),
  "findings and a gap" => reply(verdict: "FIX", coverage: "incomplete, did not read b.go", must_fix: "\n1. RISKY a.go:3 Close hangs"),
  "several findings on many lines, with a color tag" => "🔵 [REVIEWER · Sonnet]\n\n" + reply(verdict: "FIX", must_fix: "\n1. RISKY a.go:3 Close hangs\n   Fix: unlock first\n\n2. b.go:9 wrong sum"),
  "unread command output" => reply(coverage: "complete. I read the whole diff. I did not read the 3 test runs you reported."),
  "optional note" => reply(notes: "\n1. A negative MaxSize counts as 0, which the docs don't say")
}
wrong = {
  "pass with unread tests" => reply(coverage: "incomplete, only listed the names of 8 tests"),
  "unread tests called complete" => reply(coverage: "complete, but I only listed the test names"),
  "unread test file called complete" => reply(coverage: "complete. I did not read batcher_test.go"),
  "pass with a hang in the notes" => reply(notes: "waiters hang after callback exit"),
  "none, followed by a finding" => reply(must_fix: "none\n1. RISKY a.go:3 Close hangs"),
  "fix with blank findings" => reply(verdict: "FIX", must_fix: ""),
  "fix with a finding that has no number" => reply(verdict: "FIX", must_fix: "Close hangs"),
  "incomplete with unknown coverage" => reply(verdict: "INCOMPLETE", coverage: "unknown"),
  "fix with blank coverage" => reply(verdict: "FIX", coverage: "", must_fix: "\n1. bad.go:4 wrong return"),
  "defect in the notes" => reply(notes: "\n1. panic(nil) is swallowed and callers get ErrNotFound instead of an error"),
  "pass with findings" => reply(must_fix: "\n1. a.go:3 Close hangs"),
  "fix without findings" => reply(verdict: "FIX"),
  "no probe status" => reply(probe: "looks good"),
  "missing part" => reply.sub(/^COVERAGE.*\n/, ""),
  "another verdict" => reply(verdict: "LGTM")
}
fine.each { |name, text| abort "wrongly reported #{name}: #{problems(text)}" if problems(text).any? }
wrong.each { |name, text| abort "did not catch: #{name}" if problems(text).empty? }
require "rbconfig"
require "tempfile"
{ fine.values.first => true, wrong.values.first => false }.each do |text, expected|
  Tempfile.create("reply") do |file|
    file.write(text)
    file.close
    worked = system(RbConfig.ruby, __FILE__, file.path, out: File::NULL, err: File::NULL)
    abort "wrong exit status for a #{expected ? "good" : "bad"} reply" unless worked == expected
  end
end
puts "Review replies OK (#{fine.size} good and #{wrong.size} bad samples)"
