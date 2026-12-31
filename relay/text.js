/** Paragraphs kept for people who arrive late. */
const RECENT = 40

/** The text as readers see it, kept up to date with the messages from the app (see share.blood). */
export class Text {
  s = 'waiting'; l = undefined; n = 0; v = null; b = undefined; p = new Map()

  take(m) {
    if (m.all) { this.p.clear(); this.v = null }
    for (const { i, w, h, k, t } of m.p ?? []) {
      const old = this.p.get(i)
      if (!old && k > 0) continue
      this.p.set(i, { i, w, h, k: 0, t: (old?.t ?? '').slice(0, k) + t })
    }
    if (m.n !== undefined) this.n = m.n
    for (const i of this.p.keys()) if (i >= this.n || i < this.n - RECENT) this.p.delete(i)
    if (m.v !== undefined) this.v = m.v
    if (m.s !== undefined) this.s = m.s
    if (m.l !== undefined) this.l = m.l
    if (m.b !== undefined) this.b = m.b
  }

  whole() {
    return { all: true, s: this.s, l: this.l, n: this.n, p: [...this.p.values()].sort((a, b) => a.i - b.i), v: this.v, b: this.b }
  }
}
