require "yaml"
require "digest"
require "pathname"

tap = Pathname.new(ARGV.fetch(0))
dmg = Pathname.new(ARGV.fetch(1))
settings = YAML.load_file("project.yml").fetch("settings").fetch("base")
version = settings.fetch("MARKETING_VERSION")
abort "Invalid version" unless /\A\d+\.\d+\.\d+\z/.match?(version)
minimum = { 14 => "sonoma", 15 => "sequoia", 26 => "tahoe" }.fetch(settings.fetch("MACOSX_DEPLOYMENT_TARGET").to_i)
(tap / "Casks/tokenini.rb").write(<<~CASK)
  cask "tokenini" do
    version "#{version}"
    sha256 "#{Digest::SHA256.file(dmg).hexdigest}"

    url "https://github.com/marcelrgberger/tokenini/releases/download/v\#{version}/Tokenini.dmg"
    name "Tokenini"
    desc "Menu bar monitor for AI subscription usage and quota resets"
    homepage "https://github.com/marcelrgberger/tokenini"

    livecheck do
      url :url
      strategy :github_latest
    end

    depends_on macos: :#{minimum}

    app "Tokenini.app"

    zap trash: [
      "~/Library/Application Support/Tokenini",
      "~/Library/Caches/za.co.digitalfreedom.Tokenini",
      "~/Library/Preferences/za.co.digitalfreedom.Tokenini.plist",
    ]
  end
CASK
readme = tap / "README.md"
unless readme.read.include?("marcelrgberger/tap/tokenini")
  readme.open("a") do |file|
    file.write <<~DOC

      ## [Tokenini](https://github.com/marcelrgberger/tokenini)

      ```bash
      brew install --cask marcelrgberger/tap/tokenini
      brew upgrade --cask tokenini
      brew uninstall --zap --cask tokenini
      ```

      Turn off the optional Claude status line in Tokenini before uninstalling.
    DOC
  end
end
