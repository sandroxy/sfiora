require "digest"
require "open3"
require "tmpdir"

module MavenSignatures
  class Error < StandardError; end
  HASHES = {"md5" => Digest::MD5, "sha1" => Digest::SHA1, "sha256" => Digest::SHA256, "sha512" => Digest::SHA512}.freeze
  PAYLOAD_HASHES = HASHES.reject { |key, _| key == "sha512" }.freeze
  module_function

  def command(*arguments)
    output, error, status = Open3.capture3(*arguments.map(&:to_s))
    raise Error, "Maven signature verification failed: #{error.strip}" unless status.success?
    output
  end

  def payloads(version)
    raise Error, "Unexpected Maven version" unless
      version.is_a?(String) && version.match?(/\A(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\z/)
    %w[sfiora sfiora-ui].flat_map do |name|
      prefix = "io/github/sandroxy/#{name}/#{version}/#{name}-#{version}"
      [".aar", ".pom", ".module", "-sources.jar", "-javadoc.jar"].map { |suffix| prefix + suffix }
    end
  end

  def checksums(version, name)
    # Retain the exact contract for previously signed repositories.
    return HASHES if Gem::Version.new(version) <= Gem::Version.new("1.3.0")
    name.end_with?(".asc") ? {} : PAYLOAD_HASHES
  end

  def inventory(version, signed)
    payloads(version).flat_map do |path|
      (signed ? [path, path + ".asc"] : [path]).flat_map do |name|
        [name] + checksums(version, name).keys.map { |hash| name + "." + hash }
      end
    end.sort
  end

  def verify_inventory!(repository, version, signed)
    expected = inventory(version, signed)
    entries = command("unzip", "-Z1", repository).lines.map(&:chomp)
    raise Error, "Maven archive contains unexpected, duplicate or unsafe entries" unless entries.sort == expected
    inputs = payloads(version)
    inputs += inputs.map { |path| path + ".asc" } if signed
    inputs.each do |name|
      content = command("unzip", "-p", repository, name)
      checksums(version, name).each do |algorithm, type|
        recorded = command("unzip", "-p", repository, name + "." + algorithm).strip
        raise Error, "Maven #{algorithm} mismatch: #{name}" unless recorded == type.hexdigest(content)
      end
      yield name, content if block_given?
    end
  end

  def verify!(repository:, aars:, version:, signer:)
    raise Error, "An explicit signing fingerprint is required" unless
      signer.is_a?(String) && signer.match?(/\A(?:[0-9A-F]{40}|[0-9A-F]{64})\z/)
    raise Error, "Unexpected Maven artifacts" unless aars.keys.sort == %w[sfiora sfiora-ui]
    Dir.mktmpdir("sfiora-maven-signatures-") do |directory|
      verify_inventory!(repository, version, true) do |entry, content|
        File.binwrite(File.join(directory, File.basename(entry)), content)
      end
      payloads(version).each do |path|
        payload = File.join(directory, File.basename(path))
        output = command("gpg", "--batch", "--no-auto-key-retrieve", "--no-auto-check-trustdb",
          "--status-fd", "1", "--verify", payload + ".asc", payload)
        signatures = output.lines.map(&:split).select { |fields| fields[0, 2] == ["[GNUPG:]", "VALIDSIG"] }
        raise Error, "Maven signature does not match the selected key: #{path}" unless signatures.length == 1 &&
          [signatures.first[2], signatures.first[11]].include?(signer)
      end
      aars.each do |name, path|
        raise Error, "Standalone #{name} AAR differs from signed Maven bytes" unless
          File.binread(path) == File.binread(File.join(directory, "#{name}-#{version}.aar"))
      end
    end
  end
end
