# Checks the template's agents and hooks, then breaks copies to prove each check works.
# Run: ruby tests/check-template.rb
require "fileutils"
require "json"
require "tmpdir"
require "yaml"

TEMPLATE = File.expand_path("../template/.github", __dir__)

# The setup this project depends on. Change it here when you change a model on purpose.
# Sonnet does the work. The reviewers must not edit, and careful mode needs both.
# The "anthropic/" names are for people who use their own Claude API key.
# "steps" are requirements for each numbered step, and "rules" for the text after the steps. They are
# patterns, so the wording can change. This is a static check: it can't prove that a model follows them.
SONNET = ["claude-sonnet-5.5", "anthropic/claude-sonnet-5.5"].freeze
OPUS = ["claude-opus-5.5", "anthropic/claude-opus-5.5"].freeze
RISKS = [/\blocks\b/, /\bgoroutines\b/, /\bdeferred cleanup\b/, /\bmoney\b/, /\bpermissions\b/, /\bdeleting or migrating data\b/].freeze
LEAD = {
  "model" => SONNET, "effort" => "medium",
  "tools" => %w[read edit execute agent],
  "steps" => {
    0 => [/\breview\b/, /change nothing/, /unclear.*\bask\b/], # read-only requests
    1 => [/before any edit/i, /only `\.github\/hooks\/snapshot\.sh`/, /BASELINE/, /original lines/],
    3 => [/\btests\b/],
    4 => [/\ACHECK/, /without a pipe/, /exit=\$\?/, /AND the output/, /probe/, /\bat most 3 such repair rounds per request\b/i],
    5 => [/\AREVIEW/, /--save <BASELINE>/, /never use an older diff/i, /old and new lines of those changes instead/, /never invent a path or an ID/i,
          /DIFF REVIEW/, /<path>\.files/, /your own probe ran/, /`reviewer`/, /never skip the review/i, /REVIEWED STATE/],
    6 => [/\ARESOLVE every reply, also the last one, before you look at its VERDICT/, /\bhang\b.*under NOTES or next to a PASS.*is a finding/,
          /fix it and add its test/, /report it as open/, /CHECK again \(step 4 only\)/, /Without edits, your results still count/,
          /a FOLLOW-UP is needed if/, /marked RISKY/, /different from what the reviewer said/, *RISKS, /remembers nothing/, /the user's request word for word/,
          /if you edited: .*--save <REVIEWED STATE>/, /for unread parts: the path of the first diff and the exact line ranges/,
          /If you didn't edit, send only these\. Don't save a new diff/, /RESOLVE its reply too/, /only because its reply has the wrong form/],
    7 => [/\AFINISH/, /your probe and each reviewer's probe/, /did not run/, /follow-up <ran \| not needed \| didn't happen/, /open: </, /last edit reviewed: <yes \| no>/,
          /not a passed review/]
  },
  "rules" => [/never run `git stash`/i, /never weaken/i, /time limit/, /live services/,
              /^- Never say the work is done unless all checks pass, .*every finding is resolved.*FOLLOW-UP/]
}.freeze
REVIEWER = {
  "model" => SONNET, "effort" => "high",
  "tools" => %w[read search execute],
  "steps" => {
    1 => [/<path>\.files/, /wc -c/, /only the path/, /\bALL functional changes including the tests\b/, /not reading/, /cut -c/,
          /generated/, /dependencies/, /CONTENT NOT SHOWN/, /diff --text --no-textconv <BEFORE> <STATE>/, /never with HEAD/, /BASELINE/],
    2 => [/request/, /CALLS name: fails when/],
    3 => [/\bALWAYS\b/i, /stdin/, /live services/, /blocked/],
    4 => [/REPLY/]
  },
  "rules" => [/write nothing into it/i, /`stash`/, /within 20 seconds/, /^VERDICT: PASS \| FIX \| INCOMPLETE$/, /^PROBE: .*"partly" needs at least one case of your own that ran/, /^COVERAGE: .*line ranges/,
              /^MUST FIX: .*RISKY/, *RISKS, /^PASS needs complete COVERAGE and no MUST FIX/,
              /^MUST FIX is for every real mistake, however rare: wrong results, crashes, hangs, unmet requirements/, /never put one of those under NOTES/i,
              /^On a FOLLOW-UP you get a diff of the fixes, line ranges .*or both/, /don't start the first review again/, /only unread parts, don't probe unless they raise a doubt/]
}.freeze
AGENTS = {
  "orchestrator-antigravity" => LEAD.merge("steps" => LEAD["steps"].merge(
    5 => LEAD["steps"][5] + [/`reviewer` agent once/],
    6 => LEAD["steps"][6] + [/COVERAGE was incomplete/, /goes to `reviewer`/, /\bOne FOLLOW-UP call at most\b/, /Nobody reviews what you fix after that/]
  )),
  "orchestrator-careful" => LEAD.merge("steps" => LEAD["steps"].merge(
    5 => LEAD["steps"][5] + [/BOTH reviewers at the same time/, /`reviewer-opus`/],
    6 => LEAD["steps"][6] + [/read by neither reviewer \(if only one missed it, just name it/, /goes to `reviewer-opus`/, /\bat most 3 times\b/]
  )),
  "reviewer" => REVIEWER,
  "reviewer-opus" => REVIEWER.merge("model" => OPUS, "effort" => "medium")
}.freeze

# Only the fields this setup uses. Copilot ignores any field it does not know, with only a warning. A misspelled model setting
# makes a worker run on the session's expensive model. These names are from Copilot CLI 1.0.126.
FIELDS = %w[name description model model-policy reasoning-effort infer user-invocable include-custom-instructions tools].freeze

def text?(value)
  value.is_a?(String) && !value.strip.empty?
end

# The text of each numbered step, with its indented lines. A number that is used twice counts as missing.
def steps_of(body)
  found = body.scan(/^(\d+)\. (.*(?:\n[ ]+.*)*)/).group_by(&:first)
  found.reject { |_, texts| texts.size > 1 }.to_h { |number, texts| [number.to_i, texts[0][1]] }
end

def check_agent(path, name)
  return ["#{name}: file missing"] unless File.file?(path)
  front, body = File.read(path, encoding: "UTF-8").match(/\A---\n(.*?)\n---\n(.*)/m)&.captures
  data = front && YAML.safe_load(front)
  return ["#{name}: no frontmatter"] unless data.is_a?(Hash)

  want = AGENTS[name]
  tools = data["tools"]
  errors = []
  ignored = data.keys - FIELDS
  errors << "fields that this setup doesn't use, or that Copilot ignores: #{ignored.join(", ")}" if ignored.any?
  errors << "name must match the file name" unless data["name"] == name
  errors << "description missing" unless text?(data["description"])
  errors << "model must be #{want["model"].inspect}" unless data["model"] == want["model"]
  errors << "reasoning-effort must be #{want["effort"]}" unless data["reasoning-effort"] == want["effort"]
  errors << "model-policy must be required" unless data["model-policy"] == "required"
  errors << "wrong tools" unless tools.is_a?(Array) && tools.all?(String) && tools.sort == want["tools"].sort
  if name.start_with?("reviewer")
    errors << "include-custom-instructions must be true" unless data["include-custom-instructions"] == true
    errors << "must be callable by the orchestrators only" unless data["user-invocable"] == false && data.fetch("infer", true) == true
  else
    errors << "must be callable by the user only" unless data["infer"] == false && data.fetch("user-invocable", true) == true
  end
  steps = steps_of(body)
  want["steps"].each do |number, patterns|
    patterns.each { |p| errors << "step #{number} doesn't mention #{p.inspect}" unless steps[number]&.match?(p) }
  end
  rest = body.sub(/.*^\d+\. [^\n]*(?:\n +[^\n]*)*/m, "") # only what follows the last step
  want["rules"].each { |p| errors << "the rules after the steps don't mention #{p.inspect}" unless rest.match?(p) }
  errors.map { |e| "#{name}: #{e}" }
rescue Psych::Exception => e
  ["#{name}: #{e.message}"]
end

def check(dir)
  errors = AGENTS.keys.flat_map { |name| check_agent("#{dir}/agents/#{name}.agent.md", name) }
  %w[log-subagent.sh snapshot.sh].each do |script|
    errors << "#{script} missing or not executable" unless File.executable?("#{dir}/hooks/#{script}")
  end
  config = JSON.parse(File.read("#{dir}/hooks/subagent-log.json"))
  errors << "hook version must be 1" unless config["version"] == 1
  hooks = config["hooks"] || {}
  { "subagentStart" => "start", "subagentStop" => "stop" }.each do |event, arg|
    expected = [{ "type" => "command", "bash" => "./.github/hooks/log-subagent.sh #{arg}", "cwd" => ".", "timeoutSec" => 10 }]
    errors << "#{event} hook missing or wrong" unless hooks[event] == expected
  end
  errors
rescue JSON::ParserError
  errors << "subagent-log.json is not valid JSON"
end

errors = check(TEMPLATE)
abort errors.join("\n") if errors.any?

replace = lambda do |file, from, to|
  lambda do |dir|
    text = File.read("#{dir}/#{file}", encoding: "UTF-8")
    abort "test is out of date: #{from.inspect} not in #{file}" unless text.match?(from)
    File.write("#{dir}/#{file}", text.sub(from, to))
  end
end
worker = "agents/reviewer-opus.agent.md"
careful = "agents/orchestrator-careful.agent.md"
lead = "agents/orchestrator-antigravity.agent.md"
{
  "agent deleted" => ->(dir) { FileUtils.rm("#{dir}/#{careful}") },
  "frontmatter removed" => replace.(worker, /\A---\n/, ""),
  "invalid YAML" => replace.(worker, /^name: /, "name: ["),
  "wrong name" => replace.(worker, /^name: .*/, "name: worker"),
  "lead is the expensive model" => replace.(careful, /"claude-sonnet-5.5"/, '"claude-opus-5.5"'),
  "reviewer is a cheap model" => replace.(worker, /"claude-opus-5.5"/, '"claude-sonnet-5.5"'),
  "no own-key model" => replace.(worker, /, "anthropic\/claude-opus-5.5"/, ""),
  "lead effort raised" => replace.(careful, /^reasoning-effort: .*/, 'reasoning-effort: "high"'),
  "reviewer effort lowered" => replace.(worker, /^reasoning-effort: .*/, 'reasoning-effort: "low"'),
  "no instructions" => replace.(worker, /^---\n\n.*/m, "---\n"),
  "a mode is missing" => replace.(worker, /^# DIFF REVIEW.*/m, ""),
  "no checks" => replace.(careful, /^4\. .*\n/, ""),
  "no review" => replace.(careful, /^5\. .*\n/, ""),
  "the review is optional" => replace.(careful, /^   Then call BOTH.*\n/, ""),
  "only one review in careful mode" => replace.(careful, /BOTH reviewers at the same time/, "the reviewer"),
  "no repair" => replace.(careful, /^6\. .*/, "6. FIX: Do nothing."),
  "no limit on reviews" => replace.(careful, /, at most 3 times/, ""),
  "30 reviews" => replace.(careful, /at most 3 times/, "at most 30 times"),
  "99 follow-ups" => replace.(lead, /One FOLLOW-UP call at most/, "99 FOLLOW-UP calls at most"),
  "no limit on repairs" => replace.(careful, /At most 3 such/, "Any number of"),
  "30 repairs" => replace.(careful, /At most 3 such/, "At most 30 such"),
  "no read-only step" => replace.(careful, /^0\. .*\n/, ""),
  "reviews may change files" => replace.(careful, /^0\. Question, explanation, review,(.*)"Review this[^"]*" is read-only too\./, '0. Question, explanation,\1'),
  "late baseline" => replace.(careful, /Before any edit, make/, "Make"),
  "old diff file" => replace.(careful, /Never use an older diff\./, ""),
  "hidden exit status" => replace.(careful, / and without a pipe \([^)]*\)/, ""),
  "two versions of a step" => replace.(careful, /^7\. /, "6. Skip this.\n7. "),
  "follow-up only for long fixes" => replace.(lead, /a FOLLOW-UP is needed if .*/, "a FOLLOW-UP is needed if the fix is longer than 1,000 lines."),
  "follow-up doesn't cover concurrent code" => replace.(lead, /code that runs at the same time as other code \([^)]*\), /, ""),
  "a PASS closes a reply with a hang in its notes" => replace.(lead, /, also under NOTES or next to a PASS, however rare,/, ""),
  "the verdict comes before the findings" => replace.(careful, /, before you look at its VERDICT/, ""),
  "the last reply is not resolved" => replace.(careful, /, also the last one/, ""),
  "the reply to a follow-up is not resolved" => replace.(lead, / RESOLVE its reply too\./, ""),
  "the summary mixes up the decision and what ran" => replace.(lead, /follow-up <ran \| not needed/, "follow-up <not needed"),
  "the summary hides an unreviewed last edit" => replace.(lead, /; last edit reviewed: <yes \| no>/, ""),
  "unread parts are sent without their lines" => replace.(lead, / and the exact line ranges/, ""),
  "an empty diff counts as read" => replace.(careful, / If you didn't edit, send only these\..*/, ""),
  "a follow-up relies on memory" => replace.(lead, /, which remembers nothing/, ""),
  "all checks run again without edits" => replace.(lead, / Without edits, your results still count[^.]*\./, ""),
  "a call only for the form of a reply" => replace.(careful, / Never call a reviewer only because.*/, ""),
  "a gap of one reviewer is hidden" => replace.(careful, / \(if only one missed it, just name it in the summary\)/, ""),
  "a path is invented" => replace.(lead, / Never invent a path or an ID\./, ""),
  "a hidden change is compared with HEAD" => replace.(worker, /<BEFORE> <STATE>/, "HEAD"),
  "project checks count as a probe" => replace.(worker, / "partly" needs at least one case[^.]*\./, ""),
  "a follow-up ignores unread parts" => replace.(worker, /, line ranges of the first diff that nobody read, or both/, ""),
  "reading costs a full probe" => replace.(worker, / If you got only unread parts[^.]*\./, ""),
  "a follow-up starts over" => replace.(worker, /, but don't start the first review again/, ""),
  "follow-up compares with the wrong state" => replace.(lead, /--save <REVIEWED STATE>/, "--save <BASELINE>"),
  "fixing runs the first review again" => replace.(lead, /CHECK again \(step 4 only\)/, "do steps 4 and 5 again"),
  "lead hides its own missing probe" => replace.(lead, /whether your probe and each reviewer's probe ran, /, ""),
  "an open review counts as passed" => replace.(lead, / With anything open.*/, ""),
  "reviewer doesn't get the list of files" => replace.(lead, / \(its list is in `<path>\.files`\)/, ""),
  "exit 0 is enough" => replace.(lead, /AND the output the project asks for/, ""),
  "done without conditions" => replace.(lead, /^- Never say the work is done.*\n/, ""),
  "reviewer doesn't rank mistakes" => replace.(worker, /^MUST FIX is for every real mistake.*\n/, ""),
  "reviewer passes what it didn't read" => replace.(worker, /^PASS needs complete COVERAGE[^.]*\./, ""),
  "reviewer doesn't have to read the tests" => replace.(worker, / including the tests/, ""),
  "reviewer doesn't flag risky fixes" => replace.(worker, /, as `1\. RISKY .*? otherwise `1\. file:line \.\.\.`/, ""),
  "lead hidden from the user" => replace.(careful, /^infer: false/, "infer: false\nuser-invocable: false"),
  "lead callable by other agents" => replace.(careful, /^infer: false/, "infer: true"),
  "reviewer not callable" => replace.(worker, /^user-invocable: false/, "user-invocable: false\ninfer: false"),
  "reviewer offered to the user" => replace.(worker, /^user-invocable: false\n/, ""),
  "reviewer may touch live data" => replace.(worker, /never call live services[^.]*\./, ""),
  "reviewer hides a blocked probe" => replace.(worker, /^PROBE: .*\n/, ""),
  "reviewer hides what it skipped" => replace.(worker, /^COVERAGE: .*\n/, ""),
  "reviewer may write" => replace.(worker, /Write nothing into it, and u/, "U"),
  "blank model" => replace.(worker, /^model: .*/, 'model: [""]'),
  "empty model list" => replace.(worker, /^model: .*/, "model: []"),
  "null models" => replace.(worker, /^model: .*/, "model:"),
  "boolean model" => replace.(worker, /^model: .*/, "model: [true]"),
  "number model" => replace.(worker, /^model: .*/, "model: [42]"),
  "nested model list" => replace.(worker, /^model: .*/, 'model: [["a"]]'),
  "one model instead of a list" => replace.(worker, /^model: .*/, "model: a"),
  "number tool" => replace.(worker, /^tools: \["read"/, "tools: [1"),
  "no model" => replace.(careful, /^model: .*\n/, ""),
  "no model-policy" => replace.(careful, /^model-policy: .*\n/, ""),
  "field names Copilot ignores" => replace.(worker, /^model: /, "models: "),
  "extra field Copilot ignores" => replace.(careful, /^model-policy: /, "modelPolicy: \"required\"\nmodel-policy: "),
  "duplicate tool hides a missing one" => replace.(worker, /"execute"/, '"read"'),
  "reviewer cannot run commands" => replace.(worker, /, "execute"/, ""),
  "lead cannot delegate" => replace.(careful, /, "agent"/, ""),
  "all tools" => replace.(careful, /^tools: .*/, 'tools: ["*"]'),
  "no tools" => replace.(careful, /^tools: .*/, "tools: []"),
  "reviewer can edit" => replace.(worker, /^tools: \[/, 'tools: ["edit", '),
  "no custom instructions" => replace.(worker, /^include-custom-instructions: .*\n/, ""),
  "hook script deleted" => ->(dir) { FileUtils.rm("#{dir}/hooks/log-subagent.sh") },
  "hook script not executable" => ->(dir) { File.chmod(0o644, "#{dir}/hooks/snapshot.sh") },
  "hook event missing" => replace.("hooks/subagent-log.json", /subagentStop/, "other"),
  "unknown hook version" => replace.("hooks/subagent-log.json", /"version": 1/, '"version": 999'),
  "wrong hook type" => replace.("hooks/subagent-log.json", /"command"/, '"prompt"'),
  "broken JSON" => replace.("hooks/subagent-log.json", /\A\{/, "")
}.each do |name, break_it|
  Dir.mktmpdir do |tmp|
    FileUtils.cp_r(TEMPLATE, "#{tmp}/copy", preserve: true)
    break_it.call("#{tmp}/copy")
    abort "check did not catch: #{name}" if check("#{tmp}/copy").empty?
  end
end
puts "Template OK (a static check of the files, not of how models behave)"
