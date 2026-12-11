# Run at compile time by `Radbas::Desktop.embed_page`, not part of the library:
# prints every file below the folder given as the argument as a Crystal hash
# literal, `{"assets/app.js" => "...".to_slice, ...} of String => Bytes`.
# Keys are relative paths with `/`, sorted; bodies are string literals, so
# binary files stay as they are (invalid UTF-8 is written as `\xHH`) and end
# up in the executable's read-only data.
def collect(root : Path, dir : Path, names : Array(String)) : Nil
  Dir.each_child(dir) do |child|
    path = dir / child
    if File.directory?(path)
      collect(root, path, names)
    elsif File.file?(path)
      names << path.relative_to(root).to_posix.to_s
    end
  end
end

root = Path.new(ARGV[0]? || abort("usage: page_files <dir>"))
unless File.file?(root / "index.html")
  abort "#{root / "index.html"} not found, build the page first (`pnpm build`)"
end

names = [] of String
collect(root, root, names)
puts "{"
names.sort.each do |name|
  print "  ", name.inspect, " => "
  File.read(root / name).inspect(STDOUT)
  puts ".to_slice,"
end
puts "} of String => Bytes"
