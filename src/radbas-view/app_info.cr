module RadbasView
  # App identity. `name` is shown in the title bar, the macOS menu and dialogs,
  # `id` names the executable, the data folder and the Linux .desktop file,
  # `bundle_id` is the macOS CFBundleIdentifier.
  record AppInfo, name : String, id : String, bundle_id : String, version : String

  # Reads the app identity from *path* at compile time, the same file
  # `bin/radbas-view` reads, and the version from the shard.yml next to it.
  # *path* is relative to the calling file.
  #
  # ```yaml
  # # radbas-view.yml, flat `key: value` lines only
  # name: My App
  # id: my-app
  # bundle_id: com.example.my-app
  # ```
  macro app_info(path = "../radbas-view.yml", dir = __DIR__)
    {% file = (path.starts_with?("/") || path =~ /^[A-Za-z]:[\\\/]/) ? path : "#{dir.id}/#{path.id}" %}
    {% fields = {} of Nil => Nil %}
    {% for line in read_file(file).lines %}
      {% line = line.strip %}
      {% unless line.empty? || line.starts_with?("#") %}
        {% key = line.gsub(/\s*:.*$/, "") %}
        {% fields[key] = line.gsub(/^[^:]*:\s*/, "").gsub(/^"(.*)"$/, "\\1").gsub(/^'(.*)'$/, "\\1") %}
      {% end %}
    {% end %}
    {% for key in %w[name id bundle_id] %}
      {% raise "#{file.id}: '#{key.id}' is missing" if fields[key] == nil || fields[key].empty? %}
    {% end %}
    {% raise "#{file.id}: id '#{fields["id"].id}' may only use a-z, 0-9, '.', '_' and '-'" unless fields["id"] =~ /^[a-z0-9][a-z0-9._-]*$/ %}
    {% root = file.gsub(/[\\\/][^\\\/]*$/, "") %}
    ::RadbasView::AppInfo.new(
      name: {{ fields["name"] }},
      id: {{ fields["id"] }},
      bundle_id: {{ fields["bundle_id"] }},
      version: {{ system("shards version \"#{root.id}\"").chomp.stringify }},
    )
  end
end
