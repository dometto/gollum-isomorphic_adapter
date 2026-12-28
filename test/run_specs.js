// Usage: node run_specs.js [spec names...]   e.g. node run_specs.js commit tree
const fs = require('node:fs');
const path = require('node:path');
const { DefaultRubyVM } = require('@ruby/wasm-wasi/dist/node');
require('../js/node.js');

const specDir = path.resolve(__dirname, 'adapter_specs/spec');
const adapter = path.resolve(__dirname, '../lib/isomorphic_adapter/git_layer_isomorphic.rb');
// Read-only specs; repo_modification needs writes
const names = process.argv.length > 2 ? process.argv.slice(2)
  : ['actor', 'blob', 'commit', 'git', 'ref', 'repo', 'tree'];

(async () => {
  const wasm = await WebAssembly.compile(
    fs.readFileSync(path.join(__dirname, 'ruby.wasm')));
  const { vm } = await DefaultRubyVM(wasm);

  // Ruby source is read by Node, so nothing needs mounting in WASI
  const load = (file) => vm.evalAsync(
    fs.readFileSync(file, 'utf8').replace(/^require ['"]spec_helper['"].*$/m, ''));

  await vm.evalAsync(`
    require "/bundle/setup"
    require "js"
    require "rspec"
    # Fixtures are read by isomorphic-git, so this is a host path
    def fixture(name) = File.join(${JSON.stringify(specDir + '/fixtures')}, name)
  `);
  await load(adapter);
  for (const n of names) await load(path.join(specDir, `gollum_git_${n}_spec.rb`));

  const status = await vm.evalAsync('RSpec::Core::Runner.run([])');
  process.exitCode = Number(status.toString());
})().catch((e) => { console.error(e); process.exit(1); });
