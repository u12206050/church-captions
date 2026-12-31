// Checks the relay while it runs on this computer:
//   npx wrangler dev --var PUBLISH_KEY:test-key      in one terminal
//   node --test --test-force-exit test.mjs          in another
import { test } from 'node:test'
import assert from 'node:assert/strict'

const AT = process.env.RELAY ?? 'http://localhost:8787', KEY = process.env.PUBLISH_KEY ?? 'test-key'
const code = () => Array.from({ length: 10 }, () => 'abcdefghjkmnpqrstuvwxyz23456789'[Math.random() * 31 | 0]).join('')
const sleep = ms => new Promise(r => setTimeout(r, ms))

/** A connection that remembers what it was sent. */
async function join(room, what = 'live', key = KEY) {
  const ws = new WebSocket(`${AT.replace('http', 'ws')}/${room}/${what}`, what === 'send' ? { headers: { authorization: `Bearer ${key}` } } : undefined)
  const got = []
  ws.addEventListener('message', e => got.push(e.data === 'pong' ? 'pong' : JSON.parse(e.data)))
  await new Promise((yes, no) => { ws.onopen = yes; ws.onerror = () => no(new Error('refused')) })
  return {
    ws, got, say: m => ws.send(JSON.stringify(m)), leave: async () => { ws.close(); await sleep(150) },
    until: async f => { for (let i = 0; i < 100; i++) { const m = got.find(f); if (m) return m; await sleep(20) } assert.fail(`never came: ${f}\ngot ${JSON.stringify(got)}`) },
  }
}
const start = { all: true, s: 'live', n: 1, p: [{ i: 0, w: '', h: true, k: 0, t: 'Good morning' }], v: null, b: 'http://192.168.1.2:8080/abcdefghjk' }

test('only the church computer can write', async () => {
  const room = code()
  await assert.rejects(join(room, 'send', 'wrong'), /refused/)
  await assert.rejects(join(room, 'send', ''), /refused/)
  const app = await join(room, 'send'), a = await join(room), b = await join(room)
  app.say(start)
  await b.until(m => m.p?.[0].t === 'Good morning')
  a.say({ all: true, s: 'live', n: 1, p: [{ i: 0, w: '', h: true, k: 0, t: 'Not from the church' }] })
  await sleep(300)
  assert.ok(!JSON.stringify(b.got).includes('Not from'))
  for (const x of [app, a, b]) await x.leave()
})

test('bad addresses show nothing', async () => {
  for (const [path, want] of [['/', 404], ['/short', 404], ['/ABCDEFGHJK', 404], ['/abcdefghjk/x/y', 404], ['/abcdefghjk/live', 426], ['/abcdefghjk', 200]]) {
    const r = await fetch(AT + path)
    assert.equal(r.status, want, path)
    if (want === 200) { assert.match(r.headers.get('content-security-policy'), /default-src 'none'/); assert.equal(r.headers.get('x-robots-tag'), 'noindex') }
    await r.arrayBuffer()
  }
})

test('someone who comes late sees the text as it is now', async () => {
  const room = code(), app = await join(room, 'send'), early = await join(room)
  app.say(start)
  app.say({ n: 2, p: [{ i: 0, w: 'Anna', h: true, k: 12, t: ', everyone.' }, { i: 1, w: 'Anna', h: false, k: 0, t: 'Welcome' }] })
  await early.until(m => m.n === 2)
  const late = await join(room), m = await late.until(m => m.all)
  assert.deepEqual(m, { all: true, s: 'live', n: 2, p: [{ i: 0, w: 'Anna', h: true, k: 0, t: 'Good morning, everyone.' }, { i: 1, w: 'Anna', h: false, k: 0, t: 'Welcome' }], v: null, b: start.b })
  assert.equal((await app.until(m => m.viewers === 2)).viewers, 2)
  await late.leave()
  await sleep(200)
  assert.equal(app.got.at(-1).viewers, 1)
  for (const x of [app, early]) await x.leave()
})

test('only the latest paragraphs are kept', async () => {
  const room = code(), app = await join(room, 'send')
  app.say({ all: true, s: 'live', n: 100, p: Array.from({ length: 100 }, (_, i) => ({ i, w: '', h: false, k: 0, t: `${i}` })), v: null })
  const m = await (await join(room)).until(m => m.p)
  assert.deepEqual([m.p.length, m.p[0].i, m.p.at(-1).i], [40, 60, 99])
  await app.leave()
})

test('a relay that forgot the text asks the app for it', async () => {
  const room = code(), app = await join(room, 'send'), reader = await join(room)
  await app.until(m => m.want === 'all')
  app.say({ p: [{ i: 0, w: '', h: true, k: 5, t: 'x' }] })
  app.say(start)
  await reader.until(m => m.all && m.p?.[0].t === 'Good morning')
  for (const x of [app, reader]) await x.leave()
})

test('readers are told when the church computer goes, and when it is back', async () => {
  const room = code(), reader = await join(room)
  await reader.until(m => m.s === 'away')
  let app = await join(room, 'send'); app.say(start)
  await reader.until(m => m.s === 'live')
  reader.got.length = 0
  await app.leave()
  await reader.until(m => m.s === 'away')
  app = await join(room, 'send'); app.say(start)
  await reader.until(m => m.s === 'live')
  // The app came back before the old connection was noticed to be dead.
  reader.got.length = 0
  const again = await join(room, 'send'); again.say(start)
  await reader.until(m => m.s === 'live')
  await sleep(300)
  assert.ok(!reader.got.some(m => m.s === 'away'))
  // Stopped on purpose: "ended" stays on the readers' screens.
  again.say({ s: 'ended' }); await reader.until(m => m.s === 'ended'); await again.leave()
  assert.ok(!reader.got.some(m => m.s === 'away'))
  // The same when the room had gone to sleep and forgotten the text.
  app = await join(room, 'send'); app.say({ s: 'ended' }); await app.leave()
  assert.ok(!reader.got.some(m => m.s === 'away'))
  await reader.leave()
})

test('a page can check that its connection is alive', async () => {
  const reader = await join(code())
  reader.ws.send('ping')
  await reader.until(m => m === 'pong')
  await reader.leave()
})
