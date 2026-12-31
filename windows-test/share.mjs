// Shares through the stand-in, reads along, and looks whether the tunnel is gone after the app: node share.mjs ok|crash
import { spawn } from 'node:child_process'
import fs from 'node:fs'
const mode = process.argv[2], app = process.env.APP, dir = `${process.env.OUT}\\share-${mode}`
fs.mkdirSync(dir, { recursive: true }); fs.writeFileSync(dir + '\\settings.txt', 'room testroom' + mode.slice(0, 2) + '\n')
const t0 = Date.now(), log = (...x) => console.log(((Date.now() - t0) / 1000).toFixed(1).padStart(5), ...x)
const sleep = ms => new Promise(r => setTimeout(r, ms)), alive = pid => { try { process.kill(pid, 0); return true } catch { return false } }
const p = spawn(app, ['--headless-render', dir + '\\sheet.png', '--frames', '2600', '--settings', dir + '\\settings.txt', '--relay', dir + '\\none.txt', '--play', process.env.WAV, '--example', 'share', '--share', '--tunnel', process.env.STANDIN], { cwd: dir, stdio: ['ignore', fs.openSync(dir + '\\app.log', 'w'), 'inherit'] })
let gone = false; p.on('exit', c => { gone = true; log('app ended', c) })
let tool; while (!tool && !gone && Date.now() - t0 < 60000) { await sleep(200); try { tool = fs.readFileSync(dir + '\\standin.txt', 'utf8').trim() } catch {} }
if (!tool) { log('NO TUNNEL WAS STARTED'); process.exit(1) }
const pid = +tool.split(' ')[0], port = tool.match(/127\.0\.0\.1:(\d+)/)[1]; log('tunnel started:', tool)
const page = await fetch(`http://127.0.0.1:${port}/testroom${mode.slice(0, 2)}`); log('page', page.status, (await page.text()).length, 'letters')
const text = new Map(), verses = []; let state
const ws = new WebSocket(`ws://127.0.0.1:${port}/testroom${mode.slice(0, 2)}/live`)
ws.onmessage = e => { if (e.data === 'pong') return; const m = JSON.parse(e.data); if (m.all) text.clear(); for (const q of m.p ?? []) text.set(q.i, (text.get(q.i) ?? '').slice(0, q.k) + q.t); if (m.v) verses.push(m.v.label); if (m.s && m.s !== state) log('reader:', state = m.s) }
if (mode === 'crash') { await sleep(6000); p.kill('SIGKILL'); log('app killed') }
while (!gone && Date.now() - t0 < 150000) await sleep(200)
const t1 = Date.now(); while (alive(pid) && Date.now() - t1 < 8000) await sleep(100)
log(alive(pid) ? 'TUNNEL STILL RUNNING' : `tunnel gone ${Date.now() - t1} ms after the app`)
log('reader text:', [...text.values()].join(' ')); log('verses:', [...new Set(verses)].join(', '))
process.exit(alive(pid) ? 1 : 0)
