// Copy into the pinned checkout's web/test folder before running Vitest.
// It exercises the exact generated HTML, not a different upstream demo.
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { createHash } from 'node:crypto'
import { describe, expect, it } from 'vitest'
import { Asset, readClip, type Header, type RigHeader } from '../src/player/asset'
import { paintMuscles } from '../src/player/paint'
import { Skin } from '../src/player/skin'

const out = process.env.SETKEEP_PREVIEW_DIR
if (!out) throw new Error('SETKEEP_PREVIEW_DIR is required')
const ids = ['bench_press', 'wall_sit', 'plate_loaded_bench_press']
type Embedded = {
  exercise: { id: string; frames: number; fps: number; muscles: {share: number}[]; mistakes?: {id: string}[] }
  assets: Record<string, {type: string; base64: string}>
}
function read(id: string): Embedded {
  const html = readFileSync(join(out!, id + '.html'), 'utf8')
  expect(html).toContain("connect-src 'none'")
  expect(html).toContain('gym3d equipment')
  expect(html).toContain('three.js')
  const match = html.match(/<script>window\.__setkeepPayload=(.*?);<\/script>/s)
  if (!match) throw new Error('No embedded payload')
  return JSON.parse(match[1])
}
function buffer(b: Buffer): ArrayBuffer {
  return b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength) as ArrayBuffer
}
describe.each(ids)('%s bundled preview', (id) => {
  it.each(['male', 'female'])('has intact %s poses, every comparison mode and dependencies', (sex) => {
    const {exercise, assets} = read(id)
    const data = (key: string) => {
      const a = assets[key]
      if (!a) throw new Error('Missing ' + key)
      const bytes = Buffer.from(a.base64, 'base64')
      // Byte-for-byte from the pinned checkout. No copied or guessed geometry.
      expect(bytes.equals(readFileSync(new URL('../../data/' + key, import.meta.url)))).toBe(true)
      return bytes
    }
    const pair = <H extends Header>(folder: string, name: string) =>
      new Asset<H>(
        JSON.parse(data(folder + '/' + name + '.json').toString()),
        buffer(data(folder + '/' + name + '.bin')),
      )
    const clip = readClip(buffer(data('clips/' + exercise.id + '-' + sex + '.bin')))
    expect(createHash('sha256').update(data('rigs/' + clip.header.rig + '.bin')).digest('hex')).toBe(clip.header.rigHash)
    expect(data('skins/' + sex + '.jpg').length).toBeGreaterThan(0)
    for (const name of [
      clip.header.prop, clip.header.stationary,
      ...(clip.header.pieces ?? []).map(piece => piece[0]),
      ...(clip.header.rigid ?? []),
    ]) {
      if (name) expect(pair<Header>('equipment', name).floats('positions').length).toBeGreaterThan(0)
    }
    const skin = new Skin(clip, pair<RigHeader>('rigs', clip.header.rig))
    expect(skin.frames).toBe(exercise.frames)
    expect(clip.header.fps).toBe(exercise.fps)
    expect(clip.header.counts.length).toBe(exercise.muscles.length + 1)
    for (const mode of ['good', ...(exercise.mistakes ?? []).map(m => m.id)]) {
      if (mode !== 'good') {
        expect(skin.modes).toContain(mode)
        expect(clip.header.guides?.[mode]).toBeDefined()
      }
      for (const frame of [0, Math.floor(skin.frames / 2), skin.frames - 1]) {
        skin.pose(frame, { [mode]: 1 })
        expect(skin.points.every(v => Number.isFinite(v) && Math.abs(v) < 6)).toBe(true)
      }
    }
    const weights = paintMuscles(skin, exercise.muscles.map(m => m.share * 0.8), 1)
    expect(weights.every(Number.isFinite)).toBe(true)
    expect(weights.some(v => v > 0)).toBe(true)
  })
})
