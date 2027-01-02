import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import {pathToFileURL} from 'node:url';

const digest = '30181894b1fc11bfeb707eb1e443e60ae041fd090fb7942a1299816243d232ac';
const asset = 'https://github.com/shivammathur/cache-extensions/releases/download/v1.15.15/setup-php-cache.tgz';
export async function loadCache(request,post=false) {
  if(!request) return;
  const env = process.env;
  const folder = fs.mkdtempSync(path.join(env.RUNNER_TEMP,'setup-php-cache-'));
  const file = post ? env.STATE_archive : path.join(folder,'cache.tgz');
  const buf = post ? fs.readFileSync(file) : Buffer.from(await (await fetch(asset, {signal:AbortSignal.timeout(15000)})).arrayBuffer());
  if(createHash('sha256').update(buf).digest('hex')!==digest) throw new Error('Failed to verify cache helper');
  if(!post){
    fs.writeFileSync(file,buf);
    fs.appendFileSync(env.GITHUB_STATE, 'archive='+file+'\n');
  }
  execFileSync('tar',['-xzf','-','-C',folder],{input:buf});
  const helper = await import(pathToFileURL(path.join(folder,'opt/index.js')).href);
  if(post) await helper.save();
  else await helper.restore(request);
}
const isPost = process.argv[2] !== 'restore';
await loadCache(isPost ? process.env.STATE_pending : process.env.INPUT_CACHE,isPost).catch(e=>console.warn("Cache skipped",e.message))
