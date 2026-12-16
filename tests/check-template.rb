# Checks the template's agents and hooks, then breaks copies to prove each check works.
# Run: ruby tests/check-template.rb
require "fileutils"
require "json"
require "tmpdir"
require "yaml"

TEMPLATE = File.expand_path("../template/.github", __dir__)

# Planners must not run commands, and only antigravity edits (its plan file).
TOOLS = {
  "orchestrator-antigravity" => %w[read search edit agent todo],
  "orchestrator-careful" => %w[read search agent todo],
  "implementer" => %w[read search edit execute todo]
}

def text?(value)
  value.is_a?(String) && !value.strip.empty?
end

def check_agent(path, name)
  return ["#{name}: file missing"] unless File.file?(path)
  front = File.read(path, encoding: "UTF-8")[/\A---\n(.*?)\n---\n/m, 1]
  data = front && YAML.safe_load(front)
  return ["#{name}: no frontmatter"] unless data.is_a?(Hash)

  models = data.key?("models") ? data["models"] : [data["model"]]
  tools = data["tools"]
  errors = []
  errors << "name must match the file name" unless data["name"] == name
  errors << "description missing" unless text?(data["description"])
  errors << "model must be text, or models a list of text" unless models.is_a?(Array) && models.any? && models.all? { |m| text?(m) }
  errors << "modelPolicy must be required" unless data["modelPolicy"] == "required"
  errors << "wrong tools" unless tools.is_a?(Array) && tools.all?(String) && tools.sort == TOOLS[name].sort
  if name == "implementer"
    errors << "include-custom-instructions must be true" unless data["include-custom-instructions"] == true
    errors << "user-invocable must be false" unless data["user-invocable"] == false
  else
    errors << "infer must be false" unless data["infer"] == false
  end
  errors.map { |e| "#{name}: #{e}" }
rescue Psych::Exception => e
  ["#{name}: #{e.message}"]
end

def check(dir)
  errors = TOOLS.keys.flat_map { |name| check_agent("#{dir}/agents/#{name}.agent.md", name) }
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
