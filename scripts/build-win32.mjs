import {readFileSync, readdirSync, writeFileSync} from 'node:fs';
import {basename, join} from 'node:path';
import {fileURLToPath} from 'node:url';

const root = fileURLToPath(new URL('../src/scripts/win32/', import.meta.url));
const output = join(root, '..', 'win32.generated.ps1');
const names = new Set();
const commands = readdirSync(root, {recursive: true})
  .filter(path => path.endsWith('.ps1'))
  .sort()
  .map(path => {
    const source = readFileSync(join(root, path), 'utf8').replace(
      /\r\n/g,
      '\n'
    );
    const [name, ...extra] = [
      ...source.matchAll(/^function\s+([\w-]+)/gim)
    ].map(m => m[1]);
    if (
      !name ||
      extra.length ||
      name !== basename(path, '.ps1') ||
      names.has(name.toLowerCase())
    ) {
      throw new Error(`Expected one unique function matching ${path}`);
    }
    names.add(name.toLowerCase());
    return source.trimEnd();
  });

const bundle =
  [
    '# Generated from src/scripts/win32 by npm run bundle:win32. Edit the source functions.',
    ...commands
  ].join('\n\n') + '\n';
if (process.argv.includes('--check')) {
  if (readFileSync(output, 'utf8').replace(/\r\n/g, '\n') !== bundle) {
    throw new Error('Run npm run bundle:win32 to refresh the Windows script');
  }
} else {
  writeFileSync(output, bundle);
}
