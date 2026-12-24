import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as esbuild from 'esbuild';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const distDir = path.join(__dirname, 'dist');
const appAssetDir = path.resolve(__dirname, '..', 'app', 'assets', 'web_extension');

fs.rmSync(distDir, { recursive: true, force: true });
fs.mkdirSync(distDir, { recursive: true });

const entries = [
  ['src/background.mjs', 'background.js'],
  ['src/content_chatgpt.mjs', 'content_chatgpt.js'],
  ['src/content_claude.mjs', 'content_claude.js'],
  ['src/content_gemini.mjs', 'content_gemini.js'],
  ['src/welcome.mjs', 'welcome.js'],
  ['src/popup.mjs', 'popup.js'],
];

for (const [src, outName] of entries) {
  await esbuild.build({
    entryPoints: [path.join(__dirname, src)],
    outfile: path.join(distDir, outName),
    bundle: true,
    minify: true,
    format: 'iife',
    target: ['chrome114'],
    platform: 'browser',
    legalComments: 'none',
  });
}

const staticFiles = [
  ['manifest.json', 'manifest.json'],
  ['src/welcome.html', 'welcome.html'],
  ['src/popup.html', 'popup.html'],
  ['src/styles.css', 'styles.css'],
  ['icons/icon16.png', 'icon16.png'],
  ['icons/icon48.png', 'icon48.png'],
  ['icons/icon128.png', 'icon128.png'],
];

for (const [src, dst] of staticFiles) {
  fs.copyFileSync(path.join(__dirname, src), path.join(distDir, dst));
}

const allDistFiles = fs.readdirSync(distDir).sort();

// Copy flat bundle into Flutter app/assets/web_extension/ + manifest_files.json for 1-click extraction
fs.rmSync(appAssetDir, { recursive: true, force: true });
fs.mkdirSync(appAssetDir, { recursive: true });
for (const name of allDistFiles) {
  fs.copyFileSync(path.join(distDir, name), path.join(appAssetDir, name));
}
fs.writeFileSync(
  path.join(appAssetDir, 'manifest_files.json'),
  `${JSON.stringify(allDistFiles, null, 2)}\n`,
);

console.log(`Built Flex T. extension (${allDistFiles.length} files):`);
for (const name of allDistFiles) {
  const sz = fs.statSync(path.join(distDir, name)).size;
  console.log(`  ${name.padEnd(22)} ${(sz / 1024).toFixed(1)} KB`);
}
