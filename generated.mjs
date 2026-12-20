import {strict as assert} from 'node:assert';
import fs from 'node:fs';
import {addExtensionDarwin} from './action/lib/extensions.js';
import {optimizeScript} from './action/lib/utils.js';
const formulas = fs.readFileSync('action/src/configs/brew_extensions','utf8').trim().split('\n').map(line=>line.split('=')[0]);
const tokens = [...formulas, 'http', ':redis', ':php-xdebug', 'none', 'pdo_oci', 'sqlite','ioncube','pdo_ibm','blackfire','event-3.0.4','grpc-beta','xdebug-2.9.8','redis-phpredis/phpredis@develop','pdo_sqlite', 'zend xdebug', 'apcu-5.1.17', 'oci8'];
const mixed=await addExtensionDarwin('none, ast, http, pecl_http, :ast, xdebug2, psr, grpc-1.2.3, ds, event, redis', '7.4');
const optimized=optimizeScript(mixed,'darwin');
assert.deepEqual(optimized.match(/^prepare_brew_extensions .+$/gm),['prepare_brew_extensions ast pecl_http','prepare_brew_extensions ds event redis']);
assert.match(optimized,/add_brew_extension xdebug2 zend_extension 2.9.8\nadd_brew_extension psr extension\nadd_pecl_extension grpc 1.2.3 extension\nprepare_brew_extensions ds event redis/);
assert.ok(optimized.trim().endsWith('disable_extension ast'));
const requested = process.env.EXTENSIONS_REQUESTED;
const full = optimizeScript(await addExtensionDarwin(requested,'8.1'),'darwin');
assert.deepEqual(full.match(/^prepare_brew_extensions .+$/gm),['prepare_brew_extensions '+requested.replaceAll(',','')]);
assert.equal(full.match(/^brew_extension_reported /gm).length,49);
let cases=0;
for(const version of ['5.3','5.4','5.5','5.6','7.0','7.1','7.2','7.3','7.4','8.0','8.1','8.2','8.3','8.4','8.5','8.6','8.7']) {
 for(const left of tokens) for(const right of tokens) {
    const input=['igbinary',left,right,'msgpack'].join(', ');
    const raw=await addExtensionDarwin(input,version);
    const out=optimizeScript(raw,'darwin');
    assert.equal((out+"\n").replace(/^(?:prepare_brew_extensions .+|brew_extension_reported .+|})\n/gm,''),raw+'\n');
    for (const os of ['linux','win32']) assert.equal(optimizeScript(raw,os),raw);
    assert.equal(optimizeScript(raw.replaceAll('/','\\'),'darwin'),out.replaceAll('/','\\'));
    assert.equal(optimizeScript(raw.replaceAll('\\','/'),'darwin'),out.replaceAll('\\','/'));
    const groups=[...out.matchAll(/^prepare_brew_extensions (.+)$/gm)];
    for(const [,g] of groups) {
      const f=g.split(' ');
      assert.ok(f.length>1 && f.length===new Set(f).size);
      assert.ok(f.every(formula=>/^\w+$/.test(formula)));
    }
    cases++;
 }
}
console.log('Verified',cases,'extension lists, 17 PHP versions, both path separators, unchanged handlers, aliases, pins, removals and the full 49-module batch');
