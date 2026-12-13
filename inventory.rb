# Test-only. Combine the two inventory outputs with the existing, read-only
# dependency planner. No files are created in Homebrew.
def inventory(prefix, exclusions, roots, existing, managed_paths, kegs)
  raise 'missing prefix' unless File.directory?(prefix)
  allowed = {}
  File.foreach(roots, chomp: true) do |name|
    next if name.empty? || name.start_with?('#')
    raise 'unexpected root' unless %w[Cellar Frameworks bin etc include lib opt sbin share var].include?(name)
    raise 'root symlink' if File.symlink?(File.join(prefix, name))
    allowed[name] = true
  end
  present, omit, seen = {}, {}, {}
  File.foreach(kegs, chomp: true) do |keg|
    raise 'invalid keg' unless keg.match?(%r{\ACellar/[A-Za-z0-9@+._-]+/[^/\s]+\z}) &&
      (keg.split('/') & %w[. ..]).empty?
    rack = File.dirname(keg)
    dir = File.join(prefix, rack)
    raise 'rack symlink' if File.symlink?(dir)
    if File.directory?(dir)
      Dir.each_child(dir) do |name|
        next if name.start_with?('.')
        path = File.join(dir, name)
        next if File.symlink?(path) || !File.directory?(path)
        raise 'invalid version' if name.match?(/[\n\t\r]/)
        present[File.join(rack, name)] = true
      end
    end
    path = File.join(prefix, keg)
    omit[keg] = true if File.exist?(path) || File.symlink?(path)
  end
  File.foreach(managed_paths, chomp: true) do |name|
    next if name.empty?
    raise 'unsafe managed path' unless allowed[name.split('/', 2).first] &&
      !name.match?(%r{[\t\r]|//|(?:\A|/)\.\.?(?:/|\z)|/\z})
    item = name
    loop do
      unless seen.key?(item)
        begin
          seen[item] = File.lstat(File.join(prefix, item))
        rescue Errno::ENOENT, Errno::ENOTDIR
          seen[item] = nil
        end
      end
      stat = seen[item]
      omit[item] = true if stat && (item == name || stat.symlink?)
      break unless item.include?('/')
      item = File.dirname(item)
    end
  end
  File.open(exclusions, 'w') { |out| out.puts(omit.keys.sort) }
  File.open(existing, 'w') { |out| out.puts(present.keys.sort) }
end

raise 'expected plan' unless ARGV.length == 12 && ARGV[0] == 'plan'
inventory(ARGV[1], ARGV[8], ARGV[9], ARGV[3], ARGV[10], ARGV[11])
ARGV.slice!(8, 4)
