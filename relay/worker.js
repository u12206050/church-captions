// The online relay: takes the captions from the church computer and passes them to everyone who has
// the link. It keeps the last few paragraphs in memory for people who arrive late, and writes
// nothing down. See the README, "Sharing with phones".
//
//   /CODE        the page people read
//   /CODE/live   its connection, open to anyone with the link
//   /CODE/send   the church computer's connection, which needs PUBLISH_KEY
import { DurableObject } from 'cloudflare:workers'
import page from '../assets/viewer.html'
import { Text } from './text.js'

const CODE = /^[a-z2-9]{10}$/
const HEADERS = {
  'content-type': 'text/html; charset=utf-8',
  'cache-control': 'no-store',
  'content-security-policy': "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self' wss: ws:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
  'referrer-policy': 'no-referrer',
  'x-content-type-options': 'nosniff',
  'x-robots-tag': 'noindex',
}

export default {
  async fetch(req, env) {
    const [, code, what, more] = new URL(req.url).pathname.split('/')
    if (!CODE.test(code) || more !== undefined) return new Response('This link is not complete.', { status: 404 })
    if (!what && req.method === 'GET') return new Response(page, { headers: HEADERS })
    if (what !== 'live' && what !== 'send') return new Response('Not found', { status: 404 })
    if (req.headers.get('upgrade') !== 'websocket') return new Response('Expected a WebSocket', { status: 426 })
    if (what === 'send' && !await allowed(req, env)) return new Response('Wrong key', { status: 403 })
    const rooms = env.EU_ONLY === 'yes' ? env.ROOMS.jurisdiction('eu') : env.ROOMS
    return rooms.get(rooms.idFromName(code)).fetch(req)
  },
}

/** Compares hashes, so the time it takes says nothing about the key. */
async function allowed(req, env) {
  if (!env.PUBLISH_KEY) return false
  const hash = async s => new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s)))
  const [a, b] = await Promise.all([hash(req.headers.get('authorization') ?? ''), hash(`Bearer ${env.PUBLISH_KEY}`)])
  return crypto.subtle.timingSafeEqual(a, b)
}

/** One link. It sleeps while nobody speaks, which forgets the text, so it can ask the app for it again. */
export class Room extends DurableObject {
  text = null
  ended = false

  constructor(ctx, env) {
    super(ctx, env)
    // Answered without waking the room.
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair('ping', 'pong'))
  }

  fetch(req) {
    const { 0: theirs, 1: ours } = new WebSocketPair()
    if (req.url.endsWith('/send')) {
      // The newest connection wins: after a dropped line the old one can linger for minutes.
      for (const old of this.ctx.getWebSockets('app')) old.close(4000, 'replaced')
      this.text = null
      this.ended = false
      this.ctx.acceptWebSocket(ours, ['app'])
      this.count()
    } else {
      this.ctx.acceptWebSocket(ours, ['viewer'])
      const app = this.app()
      if (!app) ours.send('{"all":true,"s":"away"}')
      else if (this.text) ours.send(JSON.stringify(this.text.whole()))
      else app.send('{"want":"all"}')
      this.count()
    }
    return new Response(null, { status: 101, webSocket: theirs })
  }

  app() { return this.ctx.getWebSockets('app').find(w => w.readyState === WebSocket.OPEN) }

  /** Tells the church computer how many are reading. */
  count(leaving) {
    const n = this.ctx.getWebSockets('viewer').filter(w => w !== leaving && w.readyState === WebSocket.OPEN).length
    try { this.app()?.send(JSON.stringify({ viewers: n })) } catch {}
  }

  tell(message) {
    for (const w of this.ctx.getWebSockets('viewer')) try { w.send(message) } catch {}
  }

  webSocketMessage(ws, message) {
    // Readers have nothing to say.
    if (!this.ctx.getTags(ws).includes('app')) return
    if (typeof message !== 'string' || message.length > 512 * 1024) return ws.close(1009, 'too big')
    let m
    try { m = JSON.parse(message) } catch { return ws.close(1007, 'not JSON') }
    if (m.s) this.ended = m.s === 'ended'
    if (m.all) this.text = new Text()
    if (this.text) this.text.take(m)
    else if (!this.ended) ws.send('{"want":"all"}')
    this.tell(message)
  }

  webSocketClose(ws) {
    if (this.ctx.getTags(ws).includes('app')) {
      if (this.app()) return
      this.text = null
      if (!this.ended) this.tell('{"s":"away"}')
    } else this.count(ws)
  }
  webSocketError(ws) { this.webSocketClose(ws) }
}
