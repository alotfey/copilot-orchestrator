# Checks the template's JSON and agent frontmatter. Run: ruby tests/check-template.rb
require "json"
require "yaml"

Dir.chdir(File.expand_path("../template/.github", __dir__))
JSON.parse(File.read("hooks/subagent-log.json"))

agents = Dir["agents/*.agent.md"]
abort "no agent files found" if agents.empty?
agents.each do |path|
  front = File.read(path, encoding: "UTF-8")[/\A---\n(.*?)\n---\n/m, 1] or abort "#{path}: no frontmatter"
  data = YAML.safe_load(front)
  abort "#{path}: name must match the file name" unless data["name"] == File.basename(path, ".agent.md")
  abort "#{path}: description missing" if data["description"].to_s.empty?
  abort "#{path}: tools must be a list" unless data["tools"].is_a?(Array) && data["tools"].any?
  abort "#{path}: model or models missing" unless data["model"] || data["models"]
  abort "#{path}: modelPolicy must be required" unless data["modelPolicy"] == "required"
end
puts "Template OK (#{agents.size} agents)"
