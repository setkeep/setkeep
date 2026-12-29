// Build three self-contained local HTML assets from a verified upstream checkout.
// No runtime network dependency. Run from a Node 22+ environment.
import { readFile, writeFile, mkdir } from 'node:fs/promises'
import { join, resolve, dirname } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import { createRequire } from 'node:module'
import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'

const here = dirname(fileURLToPath(import.meta.url))
const manifest = JSON.parse(await readFile(join(here, 'samples.json'), 'utf8'))
const [sourceArg, outputArg] = process.argv.slice(2)
if (!sourceArg || !outputArg || process.argv.length !== 4) {
  throw new Error('Usage: node tool/talktofit_preview/build.mjs <pinned checkout> <output directory>')
}
const source = resolve(sourceArg)
const out = resolve(outputArg)
const git = (...args) => execFileSync('git', ['-C', source, ...args], { encoding: 'utf8' }).trim()
if (git('rev-parse', 'HEAD') !== manifest.commit || git('status', '--porcelain', '--untracked-files=no')) {
  throw new Error('Upstream needs the exact unmodified pinned commit')
}
const requireHere = createRequire(join(source, 'package.json'))
const viteModule = requireHere.resolve('vite')
const { build } = await import(pathToFileURL(viteModule).href)
const result = await build({
  root: source,
  configFile: false,
  publicDir: false,
  logLevel: 'error',
  resolve: { alias: { '@ttf-player': join(source, 'web/src/player/index.ts') } },
  build: {
    write: false,
    target: 'es2020',
    minify: true,
    lib: { entry: join(here, 'viewer.ts'), name: 'SetkeepTalkToFitPreview', formats: ['iife'] },
    rollupOptions: { output: { inlineDynamicImports: true } },
  },
})
const outputs = (Array.isArray(result) ? result : [result]).flatMap(entry => entry.output)
if (outputs.length !== 1 || outputs[0].type !== 'chunk') {
  throw new Error('Expected a standalone player bundle')
}
const bundle = outputs[0].code
const catalog = JSON.parse(await readFile(join(source, 'data/catalog.json'), 'utf8'))
const notices = [
  'TalktoFit v2.2.4 (' + manifest.commit + ')',
  await readFile(join(source, 'LICENSE'), 'utf8'),
  'gym3d equipment',
  await readFile(join(source, 'data/equipment/gym3d-LICENSE.txt'), 'utf8'),
  'three.js',
  await readFile(join(source, 'node_modules/three/LICENSE'), 'utf8'),
].join('\n\n')

const safeId = (id) => {
  if (typeof id !== 'string' || !/^[A-Za-z0-9_-]+$/.test(id)) throw new Error('Unsafe asset identifier')
  return id
}
const sha = bytes => createHash('sha256').update(bytes).digest('hex')
const escapeHtml = s => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;')
const asScriptJson = value => JSON.stringify(value).replaceAll('<', '\\u003c').replaceAll('\u2028', '\\u2028').replaceAll('\u2029', '\\u2029')
const outputStats = []
await mkdir(out, { recursive: true })
for (const sample of manifest.samples) {
  const exercise = catalog.find(row => row.id === sample.clipId)
  if (!exercise) throw new Error('Missing exact clip: ' + sample.clipId)
  const assets = Object.create(null)
  const folder = join(source, 'data')
  async function add(path, type) {
    if (!assets[path]) {
      const bytes = await readFile(join(folder, path))
      assets[path] = { type, base64: bytes.toString('base64') }
    }
    return Buffer.from(assets[path].base64, 'base64')
  }
  async function pair(folderName, id) {
    const path = folderName + '/' + safeId(id)
    await add(path + '.json', 'application/json')
    return add(path + '.bin', 'application/octet-stream')
  }
  for (const sex of ['male', 'female']) {
    const clip = await add('clips/' + safeId(sample.clipId) + '-' + sex + '.bin', 'application/octet-stream')
    if (clip.subarray(0, 4).toString() !== 'TTF1') throw new Error('Invalid clip')
    const offset = clip.readUInt32LE(4)
    if (offset < 16 || offset % 16 || offset >= clip.length) throw new Error('Invalid clip header')
    const header = JSON.parse(clip.subarray(8, offset).toString())
    const rig = await pair('rigs', header.rig)
    if (sha(rig) !== header.rigHash) throw new Error('Rig mismatch')
    await add('skins/' + sex + '.jpg', 'image/jpeg')
    const equipment = new Set([
      header.prop, header.stationary,
      ...(header.pieces ?? []).map(piece => piece[0]),
      ...(header.rigid ?? []),
    ].filter(Boolean))
    for (const item of equipment) await pair('equipment', item)
  }
  const html = [
    '<!DOCTYPE html><html lang="ja"><head><meta charset="UTF-8">',
    '<meta name="viewport" content="width=device-width,initial-scale=1">',
    "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: blob:; base-uri 'none'; object-src 'none'; connect-src 'none'\">",
    '<title>' + escapeHtml(sample.exerciseName) + '</title>',
    '<style>*{box-sizing:border-box}body{margin:0;font-family:system-ui,sans-serif;background:#fff;color:#171717;font-size:16px}main{max-width:720px;margin:auto;padding:14px}canvas{display:block;width:100%;height:min(62vh,480px);min-height:220px;background:#f3f4f6;border-radius:12px;touch-action:none}.controls{display:flex;flex-wrap:wrap;gap:10px;margin:12px 0;align-items:center}label{display:grid;gap:4px;flex:1 1 120px;font-size:14px}button,select{font:inherit;padding:9px;border:1px solid #bbb;border-radius:8px;background:white;color:#222;max-width:100%}#timeline{width:100%;accent-color:#d4162a}#status{min-height:1.5em;color:#555;font-size:14px}details{font-size:13px;color:#555}pre{white-space:pre-wrap;overflow-wrap:anywhere}</style></head>',
    '<body><main><canvas id="stage" aria-label="3Dフォーム"></canvas><p id="status" role="status">準備中…</p>',
    '<div class="controls"><button id="play" disabled>再生</button>',
    '<label>モデル<select id="sex" disabled><option value="male">男性</option><option value="female">女性</option></select></label>',
    '<label>再生速度<select id="speed" disabled><option value="0.5">0.5倍</option><option value="1" selected>1倍</option><option value="1.5">1.5倍</option></select></label></div>',
    '<input id="timeline" type="range" value="0" min="0" max="1" aria-label="再生位置" disabled>',
    '<div class="controls"><label>対象筋<select id="muscle" disabled><option value="0">すべて</option></select></label>',
    '<label id="formLabel">フォーム<select id="form" disabled><option value="good">正しいフォーム</option></select></label></div>',
    '<p>試用中の3Dフォームです。動きや筋肉表示は参考情報です。</p>',
    '<details><summary>3D素材のライセンス</summary><pre>' + escapeHtml(notices) + '</pre></details>',
    '<script>window.__setkeepPayload=' + asScriptJson({ exercise, assets }) + ';</script>',
    '<script>' + bundle.replace(/<\/script/gi, '<\\/script') + '</script>',
    '</main></body></html>',
  ].join('\n')
  const file = safeId(sample.exerciseId) + '.html'
  await writeFile(join(out, file), html)
  outputStats.push({ exerciseId: sample.exerciseId, clipId: sample.clipId, assetCount: Object.keys(assets).length,
    sourceBytes: Object.values(assets).reduce((sum, asset) => sum + Buffer.from(asset.base64, 'base64').length, 0),
    htmlBytes: Buffer.byteLength(html), sha256: sha(Buffer.from(html)) })
}
console.log(JSON.stringify({ commit: manifest.commit, outputs: outputStats }, null, 2))
