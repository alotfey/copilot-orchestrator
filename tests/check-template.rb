# Checks the template's agents and hooks, then breaks copies to prove each check works.
# Run: ruby tests/check-template.rb
require "fileutils"
require "json"
require "tmpdir"
require "yaml"

TEMPLATE = File.expand_path("../template/.github", __dir__)

# The setup this project depends on. Change it here when you change a model on purpose.
# Planners must not run commands, and only antigravity edits (its plan file).
# "parts" are instructions the workflow can't do without.
AGENTS = {
  "orchestrator-antigravity" => {
    "model" => "claude-opus-5.5", "effort" => "high",
    "tools" => %w[read search edit agent todo],
    "parts" => ["SCOUT MODE", "PLAN MODE", "CHECK MODE", "BASELINE", "## 5. Review", "## 6. Repair", "# Limits"]
  },
  "orchestrator-careful" => {
    "model" => "claude-opus-5.5", "effort" => "high",
    "tools" => %w[read search agent todo],
    "parts" => ["SCOUT MODE", "TASK MODE", "CHECK MODE", "BASELINE", "REVIEW", "Final check", "# Limits"]
  },
  "implementer" => {
    "models" => ["claude-sonnet-5.5", "gemini-4-hydrogen"], "effort" => "medium",
    "tools" => %w[read search edit execute todo],
    "parts" => ["# SCOUT MODE", "# TASK MODE", "# PLAN MODE", "# CHECK MODE", "# Report format", "# Rules"]
  }
}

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
  errors << "name must match the file name" unless data["name"] == name
  errors << "description missing" unless text?(data["description"])
  errors << "model must be #{want["model"].inspect}" unless data["model"] == want["model"]
  errors << "models must be #{want["models"].inspect}" unless data["models"] == want["models"]
  errors << "reasoningEffort must be #{want["effort"]}" unless data["reasoningEffort"] == want["effort"]
  errors << "modelPolicy must be required" unless data["modelPolicy"] == "required"
  errors << "wrong tools" unless tools.is_a?(Array) && tools.all?(String) && tools.sort == want["tools"].sort
  if name == "implementer"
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
worker = "agents/implementer.agent.md"
careful = "agents/orchestrator-careful.agent.md"
{
  "agent deleted" => ->(dir) { FileUtils.rm("#{dir}/#{careful}") },
  "frontmatter removed" => replace.(worker, /\A---\n/, ""),
  "invalid YAML" => replace.(worker, /^name: /, "name: ["),
  "wrong name" => replace.(worker, /^name: .*/, "name: worker"),
  "worker is the expensive model" => replace.(worker, /"claude-sonnet-5.5"/, '"claude-opus-5.5"'),
  "fallback first" => replace.(worker, /"claude-sonnet-5.5", "gemini-4-hydrogen"/, '"gemini-4-hydrogen", "claude-sonnet-5.5"'),
  "no fallback" => replace.(worker, /, "gemini-4-hydrogen"/, ""),
  "worker effort raised" => replace.(worker, /^reasoningEffort: .*/, 'reasoningEffort: "high"'),
  "planner effort lowered" => replace.(careful, /^reasoningEffort: .*/, 'reasoningEffort: "low"'),
  "no instructions" => replace.(worker, /^---\n\n.*/m, "---\n"),
  "a mode is missing" => replace.(worker, /^# CHECK MODE.*?^---$/m, ""),
  "no final check" => replace.(careful, /^7\. .*\n/, ""),
  "blank model" => replace.(worker, /^models: .*/, 'models: [""]'),
  "empty model list" => replace.(worker, /^models: .*/, "models: []"),
  "null models" => replace.(worker, /^models: .*/, "models:"),
  "boolean model" => replace.(worker, /^models: .*/, "models: [true]"),
  "number model" => replace.(worker, /^models: .*/, "models: [42]"),
  "nested model list" => replace.(worker, /^models: .*/, 'models: [["a"]]'),
  "models is not a list" => replace.(worker, /^models: .*/, "models: a"),
  "number tool" => replace.(worker, /^tools: \["read"/, "tools: [1"),
  "no model" => replace.(careful, /^model: .*\n/, ""),
  "no modelPolicy" => replace.(careful, /^modelPolicy: .*\n/, ""),
  "duplicate tool hides a missing one" => replace.(worker, /"execute"/, '"read"'),
  "worker cannot run commands" => replace.(worker, /"execute", /, ""),
  "planner cannot delegate" => replace.(careful, /"agent", /, ""),
  "all tools" => replace.(careful, /^tools: .*/, 'tools: ["*"]'),
  "no tools" => replace.(careful, /^tools: .*/, "tools: []"),
  "planner can edit" => replace.(careful, /^tools: \[/, 'tools: ["edit", '),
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
