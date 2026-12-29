import { ExercisePlayer, type Mistake, type Sex } from '@ttf-player'
type CatalogExercise = {
  id: string
  muscles: { name: string; share: number }[]
  mistakes?: (Mistake & { label: string })[]
}
type AssetPayload = { type: string; base64: string }
type Payload = {
  exercise: CatalogExercise
  assets: Record<string, AssetPayload>
}
declare global {
  interface Window {
    __setkeepPayload: Payload
    SetkeepTalktoFit?: { postMessage: (message: string) => void }
    __setkeepPause?: () => void
    __setkeepDispose?: () => void
  }
}

const { exercise, assets } = window.__setkeepPayload
const el = <T extends HTMLElement>(id: string) => document.getElementById(id) as T
const status = el<HTMLElement>('status')
const play = el<HTMLButtonElement>('play')
const speed = el<HTMLSelectElement>('speed')
const sexChoice = el<HTMLSelectElement>('sex')
const muscle = el<HTMLSelectElement>('muscle')
const form = el<HTMLSelectElement>('form')
const timeline = el<HTMLInputElement>('timeline')
const controls = [play, speed, sexChoice, muscle, form, timeline]
const base = 'https://setkeep.invalid/talktofit'
// The bundled upstream library fetches binary data. Serve only immutable,
// selected embedded files; never forward unknown requests to the network.
window.fetch = async (input, init) => {
  if (init?.signal?.aborted) throw new DOMException('Aborted', 'AbortError')
  const url = typeof input === 'string' ? input : input instanceof URL ? input.href : input.url
  const key = url.startsWith(base + '/') ? url.slice(base.length + 1) : ''
  const asset = Object.prototype.hasOwnProperty.call(assets, key) ? assets[key] : undefined
  if (!asset) throw new Error('Preview asset unavailable')
  const bytes = Uint8Array.from(atob(asset.base64), c => c.charCodeAt(0))
  return new Response(bytes, { headers: { 'Content-Type': asset.type } })
}

function say(message: string) {
  status.textContent = message
}
function notify(message: string) {
  window.SetkeepTalktoFit?.postMessage(message)
}
function enable(enabled: boolean) {
  controls.forEach(control => { control.disabled = !enabled })
}
function opt(value: string, label: string) {
  const o = document.createElement('option')
  o.value = value
  o.textContent = label
  return o
}
const jaMuscles: Record<string, string> = {
  Chest: '胸', 'Front Delts': '三角筋前部', Adductors: '内転筋', Shoulders: '肩', Triceps: '上腕三頭筋', Biceps: '上腕二頭筋',
  Quads: '大腿四頭筋', Glutes: '臀部', Hamstrings: 'ハムストリングス',
  Calves: 'ふくらはぎ', Back: '背中', Abs: '腹筋',
}
exercise.muscles.forEach((m, i) => muscle.append(opt(String(i + 1), jaMuscles[m.name] ?? m.name)))
const mistakes = exercise.mistakes ?? []
const jaMistakes: Record<string, string> = {
  'Elbows flare out': '肘が開きすぎる',
  'Only half of the way down': '下ろす範囲が浅い',
  'Hips come off the bench': '腰がベンチから浮く',
  'Sitting too high': '腰の位置が高すぎる',
  'Back leaves the wall': '背中が壁から離れる',
  'Knees cave in': '膝が内側に入る',
  'Only half of the way': '動作範囲が浅い',
  'Shoulders creep up to the ears': '肩がすくむ',
}
mistakes.forEach((m, i) => form.append(opt(String(i), jaMistakes[m.label] ?? m.label)))
form.hidden = mistakes.length === 0
el('formLabel').hidden = mistakes.length === 0
let player: ExercisePlayer | undefined
let attempt = 0
let disposed = false
let foreground = true

async function open() {
  const generation = ++attempt
  enable(false)
  say('3Dモデルを読み込み中…')
  try {
    if (!player) {
      player = new ExercisePlayer(el<HTMLCanvasElement>('stage'), {
        data: base, background: 0xf3f4f6, accent: 0xf24958,
        onFrame(frame) { timeline.value = String(frame) },
      })
      // TextureLoader uses an image element rather than fetch; use an embedded
      // data URL for its two licensed textures too.
      player.library.skin = (sex: Sex) => {
        const asset = assets['skins/' + sex + '.jpg']
        if (!asset) throw new Error('Preview skin unavailable')
        return 'data:' + asset.type + ';base64,' + asset.base64
      }
    }
    player.pause()
    const loaded = await player.load(exercise.id, sexChoice.value as Sex, exercise.muscles.map(m => m.share))
    if (disposed || generation !== attempt || !loaded) return
    timeline.max = String(Math.max(0, player.frames - 1))
    timeline.value = '0'
    player.speed = Number(speed.value)
    muscle.value = '0'
    form.value = 'good'
    player.compare(null, false)
    player.select(0)
    if (foreground && !document.hidden) player.play()
    play.textContent = player.playing ? '一時停止' : '再生'
    enable(true)
    say(player.playing ? '再生中・ドラッグで回転' : '一時停止中')
    notify('ready')
  } catch (_) {
    if (disposed || generation !== attempt) return
    say('3Dを読み込めませんでした。元のフォーム画面へ戻ってください。')
    notify('error')
  }
}
play.onclick = () => {
  if (!player) return
  if (player.playing) {
    player.pause()
    play.textContent = '再生'
    say('一時停止中')
  } else {
    foreground = true
    player.play()
    play.textContent = '一時停止'
    say('再生中・ドラッグで回転')
  }
}
speed.onchange = () => { if (player) player.speed = Number(speed.value) }
sexChoice.onchange = () => { void open() }
muscle.onchange = () => {
  if (!player) return
  form.value = 'good'
  player.compare(null, false)
  player.select(Number(muscle.value))
}
form.onchange = () => {
  if (!player) return
  const m = form.value === 'good' ? null : mistakes[Number(form.value)]
  player.compare(m ?? null, Boolean(m))
}
timeline.oninput = () => {
  if (!player) return
  player.pause()
  play.textContent = '再生'
  player.seek(Number(timeline.value))
  say('一時停止中')
}
window.__setkeepPause = () => {
  foreground = false
  player?.pause()
  play.textContent = '再生'
}
window.__setkeepDispose = () => {
  disposed = true
  attempt++
  player?.dispose()
  player = undefined
}
document.addEventListener('visibilitychange', () => {
  if (document.hidden) window.__setkeepPause?.()
})
window.addEventListener('pagehide', () => window.__setkeepDispose?.(), { once: true })
void open()
