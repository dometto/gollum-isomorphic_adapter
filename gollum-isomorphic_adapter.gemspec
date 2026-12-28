Gem::Specification.new do |s|
  s.name        = "gollum-isomorphic_adapter"
  s.version     = "0.1.0"
  s.summary     = "Gollum::Git adapter backed by isomorphic-git, for ruby.wasm"
  s.description = "Lets gollum-lib read Git repositories in the browser through isomorphic-git."
  s.authors     = ["Dawa Ometto"]
  s.email       = ["d.ometto@gmail.com"]
  s.homepage    = "https://example.com/gollum-isomorphic_adapter"
  s.license     = "MIT"

  s.required_ruby_version = ">= 3.1"

  s.files         = Dir["lib/**/*.rb", "js/**/*.js", "README.md", "LICENSE"]
  s.require_paths = ["lib"]
end
