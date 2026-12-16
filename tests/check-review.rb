# Finds contradictions in a reviewer's reply, such as a PASS for code it didn't read.
#   ruby tests/check-review.rb             test the rules below on sample replies
#   ruby tests/check-review.rb reply.txt   check a reply that you saved
# It reads text only. It can't tell whether the reviewer is right, and it looks for a few typical words, so it can
# miss a problem or raise a false alarm.
FIELDS = ["VERDICT", "PROBE", "COVERAGE", "MUST FIX", "NOTES"].freeze
UNREAD = /\b(did not|didn't|only) (list|listed|skim|skimmed)\b|\b(did not|didn't) read\b|\bskimmed\b|\bby name\b/i
DEFECT = /\b(hangs?|deadlocks?|crash(es)?|never returns?|wrong (result|value|error)|swallowed|instead of (an|the) error)\b/i

def problems(reply)
  parts = reply.scan(/^(#{FIELDS.join("|")}):(.*?)(?=^(?:#{FIELDS.join("|")}):|\z)/m)
  return ["needs these parts, once and in this order: #{FIELDS.join(", ")}"] unless parts.map(&:first) == FIELDS
  verdict, probe, coverage, must_fix, notes = parts.map { |_, text| text.strip }
  complete = coverage.match?(/\Acomplete\b/i)
  clean = must_fix.match?(/\Anone\b/i)
  found = []
  found << "unknown verdict" unless %w[PASS FIX INCOMPLETE].include?(verdict)
  found << "PROBE must start with ran, partly or blocked" unless probe.match?(/\A(ran|partly|blocked)\b/i)
  found << "PASS, but COVERAGE is not complete" if verdict == "PASS" && !complete
  found << "COVERAGE says complete, but describes something unread" if complete && coverage.match?(UNREAD)
  found << "INCOMPLETE, but COVERAGE is complete" if verdict == "INCOMPLETE" && complete
  found << "the verdict doesn't match MUST FIX" unless clean == (verdict != "FIX")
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
  "generated file sampled" => reply(coverage: "complete. package-lock.json: checked the 2 changed packages with a command"),
  "honest gap" => reply(verdict: "INCOMPLETE", coverage: "incomplete, did not read batcher_test.go"),
  "findings and a gap" => reply(verdict: "FIX", coverage: "incomplete, did not read b.go", must_fix: "\n1. RISKY a.go:3 Close hangs"),
  "optional note" => reply(notes: "\n1. A negative MaxSize counts as 0, which the docs don't say")
}
wrong = {
  "pass with unread tests" => reply(coverage: "incomplete, only listed the names of 8 tests"),
  "unread tests called complete" => reply(coverage: "complete, but I only listed the test names"),
  "defect in the notes" => reply(notes: "\n1. panic(nil) is swallowed and callers get ErrNotFound instead of an error"),
  "pass with findings" => reply(must_fix: "\n1. a.go:3 Close hangs"),
  "fix without findings" => reply(verdict: "FIX"),
  "no probe status" => reply(probe: "looks good"),
  "missing part" => reply.sub(/^COVERAGE.*\n/, ""),
  "another verdict" => reply(verdict: "LGTM")
}
fine.each { |name, text| abort "wrongly reported #{name}: #{problems(text)}" if problems(text).any? }
wrong.each { |name, text| abort "did not catch: #{name}" if problems(text).empty? }
puts "Review replies OK (#{fine.size} good and #{wrong.size} bad samples)"
