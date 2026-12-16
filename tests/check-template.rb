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
# "parts" are instructions the workflow can't do without.
SONNET = ["claude-sonnet-5.5", "anthropic/claude-sonnet-5.5"].freeze
OPUS = ["claude-opus-5.5", "anthropic/claude-opus-5.5"].freeze
LEAD = {
  "model" => SONNET, "effort" => "medium",
  "tools" => %w[read edit execute agent],
  "parts" => ["BASELINE", "snapshot.sh", "agent-review.diff", "DIFF REVIEW", "MUST FIX", "git stash", "# Rules"]
}.freeze
REVIEWER = {
  "model" => SONNET, "effort" => "high",
  "tools" => %w[read search execute],
  "parts" => ["# DIFF REVIEW", "agent-review.diff", "CALLS name", "PROBE", "VERDICT:", "MUST FIX:", "`stash`"]
}.freeze
AGENTS = {
  "orchestrator-antigravity" => LEAD,
  "orchestrator-careful" => LEAD.merge("parts" => LEAD["parts"] + ["BOTH reviewers", "`reviewer-opus`"]),
  "reviewer" => REVIEWER,
  "reviewer-opus" => REVIEWER.merge("model" => OPUS, "effort" => "medium")
}.freeze

# Copilot ignores any field it does not know, with only a warning. A misspelled model setting
# makes a worker run on the session's expensive model. These names are from Copilot CLI 1.0.126.
FIELDS = %w[name description model model-policy reasoning-effort infer user-invocable include-custom-instructions tools].freeze

def text?(value)
  value.is_a?(String) && !value.strip.empty?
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
  errors << "Copilot ignores these fields: #{ignored.join(", ")}" if ignored.any?
  errors << "name must match the file name" unless data["name"] == name
  errors << "description missing" unless text?(data["description"])
  errors << "model must be #{want["model"].inspect}" unless data["model"] == want["model"]
  errors << "reasoning-effort must be #{want["effort"]}" unless data["reasoning-effort"] == want["effort"]
  errors << "model-policy must be required" unless data["model-policy"] == "required"
  errors << "wrong tools" unless tools.is_a?(Array) && tools.all?(String) && tools.sort == want["tools"].sort
  if name.start_with?("reviewer")
    errors << "include-custom-instructions must be true" unless data["include-custom-instructions"] == true
    errors << "user-invocable must be false" unless data["user-invocable"] == false
  else
    errors << "infer must be false" unless data["infer"] == false
  end
  want["parts"].each { |part| errors << "instructions missing: #{part}" unless body.include?(part) }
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
  "no review" => replace.(careful, /^4\. .*\n/, ""),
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
puts "Template OK"
