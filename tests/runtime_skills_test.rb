# frozen_string_literal: true

require "pathname"
require "open3"
require "yaml"

root = Pathname(__dir__).join("..").expand_path
workflow_path = root.join("workflows/evergreen.md")
workflow_text = workflow_path.read
frontmatter = workflow_text.split(/^---\s*$\n/, 3).fetch(1)
workflow = YAML.safe_load(frontmatter, aliases: true)

expected_skills = %w[evergreen-diagnose evergreen-repair]
skill_pins = workflow.fetch("skills")
abort "expected exactly two runtime skills" unless skill_pins.length == 2

pinned_names = skill_pins.map do |pin|
  match = pin.match(%r{\Agithubnext/evergreen/\.github/skills/([a-z0-9-]+)@([0-9a-f]{40})\z})
  abort "runtime skill must use a full githubnext/evergreen commit SHA: #{pin}" unless match

  match[1]
end

abort "unexpected runtime skills: #{pinned_names.join(", ")}" unless pinned_names.sort == expected_skills
abort "runtime skills must share one reviewed source commit" unless skill_pins.map { |pin| pin.split("@").last }.uniq.one?
pinned_sha = skill_pins.first.split("@").last

_, commit_status = Open3.capture2e("git", "-C", root.to_s, "cat-file", "-e", "#{pinned_sha}^{commit}")
abort "runtime skill commit is unavailable: #{pinned_sha}" unless commit_status.success?

imports = workflow.fetch("imports")
abort "workflow still imports a vendored skill" if imports.any? { |path| path.include?("shared/skills") }
vendored_files = root.join("workflows/shared/skills").glob("**/*").select(&:file?)
abort "vendored workflow skill files still exist" unless vendored_files.empty?

expected_skills.each do |skill_name|
  skill_dir = root.join(".github/skills", skill_name)
  skill_path = skill_dir.join("SKILL.md")
  abort "missing #{skill_path.relative_path_from(root)}" unless skill_path.file?

  text = skill_path.read
  metadata = YAML.safe_load(text.split(/^---\s*$\n/, 3).fetch(1))
  abort "#{skill_name} frontmatter must contain only name and description" unless metadata.keys.sort == %w[description name]
  abort "#{skill_name} metadata name does not match its directory" unless metadata["name"] == skill_name
  abort "#{skill_name} needs a description" if metadata["description"].to_s.strip.empty?
  abort "#{skill_name} contains an unfinished marker" if text.match?(/\b(?:TODO|FIXME)\b/)

  linked_refs = text.scan(/\]\((references\/[^)#]+)\)/).flatten.uniq.sort
  packaged_refs = skill_dir.glob("references/*.md").map { |path| path.relative_path_from(skill_dir).to_s }.sort
  abort "#{skill_name} must link at least one reference" if linked_refs.empty?
  abort "#{skill_name} reference links do not match packaged files" unless linked_refs == packaged_refs

  package_path = skill_dir.relative_path_from(root).to_s
  pinned_output, pinned_status = Open3.capture2e(
    "git", "-C", root.to_s, "ls-tree", "-r", "--name-only", pinned_sha, "--", package_path
  )
  abort "could not inspect #{skill_name} at #{pinned_sha}" unless pinned_status.success?

  current_files = skill_dir.glob("**/*").select(&:file?).map { |path| path.relative_path_from(root).to_s }.sort
  pinned_files = pinned_output.lines(chomp: true).sort
  abort "#{skill_name} files differ from pinned commit #{pinned_sha}" unless current_files == pinned_files

  current_files.each do |relative_path|
    pinned_content, show_status = Open3.capture2e(
      "git", "-C", root.to_s, "show", "#{pinned_sha}:#{relative_path}"
    )
    abort "could not read #{relative_path} at #{pinned_sha}" unless show_status.success?
    abort "#{relative_path} differs from pinned commit #{pinned_sha}" unless pinned_content.b == root.join(relative_path).binread
  end
end

puts "PASS: runtime skill packages and pins are valid"
