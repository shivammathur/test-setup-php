// performance.now() starts at Node process initialization. Record the real
// action until exit, and separate the child that installs PHP and Composer.
const {writeFileSync} = require('node:fs');
const {basename} = require('node:path');
const child = require('node:child_process');
const {syncBuiltinESMExports} = require('node:module');
const {performance} = require('node:perf_hooks');
if (basename(process.argv[1] || '') === 'index.js') {
  if (process.env.INPUT_CACHE) throw Error('Cache work must be disabled');
  const clock = {node: process.version, binary: process.execPath};
  const spawn = child.spawn;
  child.spawn = function(file, args, ...options) {
    const install = basename(file) === 'bash' && args[0]?.endsWith('/run.sh');
    if (install) clock.before_ms = performance.now();
    const proc = spawn.call(this, file, args, ...options);
    if (install) proc.once('exit', () => { clock.shell_ms = performance.now() - clock.before_ms; });
    return proc;
  };
  syncBuiltinESMExports();
  process.once('exit', () => {
    clock.install_ms = performance.now();
    writeFileSync(process.env.CLOCK_PATH, JSON.stringify(clock));
  });
}
