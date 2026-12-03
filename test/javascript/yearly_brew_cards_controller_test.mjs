import assert from "node:assert/strict"
import { registerHooks } from "node:module"
import { afterEach, test } from "node:test"

registerHooks({
  resolve(specifier, context, next) {
    if (specifier === "@hotwired/stimulus") return { url: `data:text/javascript,${encodeURIComponent("export class Controller {}")}`, shortCircuit: true }
    if (specifier.startsWith("helpers/")) return { url: new URL(`../../app/javascript/${specifier}.js`, import.meta.url).href, shortCircuit: true }
    return next(specifier, context)
  }
})
const { default: Cards } = await import("../../app/javascript/controllers/yearly_brew_cards_controller.js")
const { truncate, wrap, drawCard, themeFor, SAFE_TOP, SAFE_BOTTOM, CONTENT } = await import("../../app/javascript/helpers/yearly_brew_cards.js")
const { code128Checksum, code128Modules, code128Symbols, PATTERNS } = await import("../../app/javascript/helpers/code128.js")

const file = { name: "extracted-2026-cover.jpg", type: "image/jpeg" }
const original = Object.getOwnPropertyDescriptor(globalThis, "navigator")
const ctx = { measureText: text => ({ width: text.length * 10 }) }

function controller() {
  return Object.assign(new Cards(), { files: [file], urls: ["blob:card"] })
}

function stubBrowser(nav) {
  const clicks = []
  Object.defineProperty(globalThis, "navigator", { value: nav, configurable: true })
  globalThis.document = {
    createElement: () => ({
      click() {
        clicks.push(this)
      },
      remove() {}
    }),
    body: { append() {} }
  }
  return clicks
}

afterEach(() => {
  Object.defineProperty(globalThis, "navigator", original)
  delete globalThis.document
})

test("shares only the file when the browser can share files", () => {
  const shared = []
  const clicks = stubBrowser({ canShare: payload => payload.files.length === 1, share: async payload => shared.push(payload) })
  controller().share({ params: { index: 0 } })
  assert.deepEqual(shared, [{ files: [file] }])
  assert.equal(clicks.length, 0)
})

test("starts sharing synchronously inside the click", () => {
  let called = false
  stubBrowser({ canShare: () => true, share: () => ((called = true), new Promise(() => {})) })
  controller().share({ params: { index: 0 } })
  assert.equal(called, true)
})

test("downloads the jpeg when sharing files is not supported", () => {
  const clicks = stubBrowser({ canShare: () => false, share: async () => assert.fail("must not share") })
  controller().share({ params: { index: 0 } })
  assert.equal(clicks.length, 1)
  assert.equal(clicks[0].href, "blob:card")
  assert.equal(clicks[0].download, "extracted-2026-cover.jpg")
})

test("downloads when the browser has no canShare", () => {
  const clicks = stubBrowser({})
  controller().share({ params: { index: 0 } })
  assert.equal(clicks.length, 1)
})

test("ignores AbortError when the person dismisses the share sheet", async () => {
  const clicks = stubBrowser({ canShare: () => true, share: () => Promise.reject(Object.assign(new Error("dismissed"), { name: "AbortError" })) })
  controller().share({ params: { index: 0 } })
  await new Promise(resolve => setImmediate(resolve))
  assert.equal(clicks.length, 0)
})

test("falls back to a download when sharing fails for another reason", async () => {
  const clicks = stubBrowser({ canShare: () => true, share: () => Promise.reject(Object.assign(new Error("denied"), { name: "NotAllowedError" })) })
  controller().share({ params: { index: 0 } })
  await new Promise(resolve => setImmediate(resolve))
  assert.equal(clicks.length, 1)
})

test("does nothing while the card is still rendering", () => {
  const clicks = stubBrowser({ canShare: () => assert.fail("must not check"), share: async () => assert.fail("must not share") })
  controller().share({ params: { index: 3 } })
  assert.equal(clicks.length, 0)
})

test("truncate keeps text that fits", () => {
  assert.equal(truncate(ctx, "Kenya", 100), "Kenya")
})

test("truncate cuts long text with an ellipsis inside the width", () => {
  const result = truncate(ctx, "Counter Culture Coffee", 100)
  assert.equal(result, "Counter C…")
  assert.ok(ctx.measureText(result).width <= 100)
})

test("truncate drops the space before the ellipsis", () => {
  assert.equal(truncate(ctx, "Aviary Roasters", 80), "Aviary…")
})

test("wrap breaks on words and truncates the last allowed line", () => {
  const lines = wrap(ctx, "Never met a profile it didn't want to tweak", 150, 2)
  assert.equal(lines.length, 2)
  assert.equal(lines[0], "Never met a")
  assert.ok(lines[1].endsWith("…"))
  assert.ok(lines.every(line => ctx.measureText(line).width <= 150))
})

function deck(count) {
  const classes = () => {
    const names = new Set(["hidden"])
    return { names, add: name => names.add(name), remove: name => names.delete(name) }
  }
  const images = Array.from({ length: count }, () => ({
    src: "blob:x",
    classList: classes(),
    removeAttribute() {
      this.src = null
    }
  }))
  const placeholders = Array.from({ length: count }, () => ({ classList: classes() }))
  const buttons = Array.from({ length: count }, () => ({ disabled: false }))
  return { hasImageTarget: true, imageTargets: images, placeholderTargets: placeholders, shareTargets: buttons }
}

function stubUrls() {
  const revoked = []
  const originalUrl = globalThis.URL
  globalThis.URL = Object.assign(function () {}, { revokeObjectURL: url => revoked.push(url), createObjectURL: () => "blob:new" })
  globalThis.File = class {
    constructor(parts, name, options) {
      this.name = name
      this.type = options?.type
    }
  }
  return { revoked, restore: () => (globalThis.URL = originalUrl) }
}

test("reset revokes the urls, clears the images, shows placeholders and disables sharing", () => {
  const urls = stubUrls()
  try {
    const cards = Object.assign(new Cards(), deck(2), { files: [file, file], urls: ["blob:a", "blob:b"] })
    cards.imageTargets.forEach(image => image.classList.remove("hidden"))
    cards.placeholderTargets.forEach(placeholder => placeholder.classList.add("hidden"))
    cards.shareTargets.forEach(button => (button.disabled = false))
    cards.reset()
    assert.deepEqual(urls.revoked, ["blob:a", "blob:b"])
    assert.deepEqual(cards.files, [])
    assert.deepEqual(cards.urls, [])
    assert.ok(cards.imageTargets.every(image => image.src === null && image.classList.names.has("hidden")))
    assert.ok(cards.placeholderTargets.every(placeholder => !placeholder.classList.names.has("hidden")))
    assert.ok(cards.shareTargets.every(button => button.disabled))
  } finally {
    urls.restore()
  }
})

test("a render in flight when the cache reset runs shows nothing", { timeout: 5000 }, async () => {
  const urls = stubUrls()
  try {
    const cards = Object.assign(new Cards(), deck(2), { files: [], urls: [], generation: 1, cardsValue: [{ id: "cover" }, { id: "top" }] })
    const drawn = []
    let finish
    cards.loadFonts = async () => {}
    cards.draw = card => {
      drawn.push(card.id)
      return new Promise(resolve => (finish = resolve))
    }
    const rendering = cards.render(1)
    await new Promise(resolve => setImmediate(resolve))
    cards.reset()
    finish({})
    await rendering
    assert.deepEqual(drawn, ["cover"])
    assert.deepEqual(cards.files, [])
    assert.ok(cards.imageTargets.every(image => image.src === null))
    assert.ok(cards.shareTargets.every(button => button.disabled))
  } finally {
    urls.restore()
  }
})

test("a reset while fonts load stops the render before drawing", { timeout: 5000 }, async () => {
  const cards = Object.assign(new Cards(), deck(1), { files: [], urls: [], generation: 1, cardsValue: [{ id: "cover" }] })
  let loaded
  cards.loadFonts = () => new Promise(resolve => (loaded = resolve))
  cards.draw = () => assert.fail("must not draw after a reset")
  const rendering = cards.render(1)
  cards.reset()
  loaded()
  await rendering
})

test("a finished render shows jpeg files named after the card", { timeout: 5000 }, async () => {
  const urls = stubUrls()
  try {
    const cards = Object.assign(new Cards(), deck(1), { files: [], urls: [], generation: 1, cardsValue: [{ id: "cover" }] })
    cards.loadFonts = async () => {}
    cards.draw = async () => ({})
    await cards.render(1)
    assert.deepEqual([cards.files[0].name, cards.files[0].type], ["extracted-2026-cover.jpg", "image/jpeg"])
    assert.equal(cards.imageTargets[0].src, "blob:new")
    assert.ok(cards.shareTargets[0].disabled === false)
  } finally {
    urls.restore()
  }
})

function recordingContext() {
  const stack = []
  const rects = []
  const calls = []
  const ops = []
  const state = { font: "10px sans-serif", letterSpacing: "0px" }
  const size = () => Number(/(\d+(?:\.\d+)?)px/.exec(state.font)[1])
  const width = text => text.length * size() * 0.56 + text.length * parseFloat(state.letterSpacing)
  const context = new Proxy(state, {
    get(target, key) {
      if (key === "measureText") return text => ({ width: width(text) })
      if (key === "fillText") return (text, x, y) => calls.push({ text, x, y, size: size(), width: width(text), align: target.textAlign })
      if (typeof key === "string" && key.startsWith("create")) return () => ({ addColorStop() {} })
      if (key in target) return target[key]
      if (key === "fillRect") return (x, y, width, height) => rects.push({ x, y, width, height })
      if (key === "save") return () => stack.push({ ...target })
      if (key === "restore") {
        return () => {
          const saved = stack.pop()
          Object.keys(target).forEach(name => name in saved || delete target[name])
          Object.assign(target, saved)
        }
      }
      return () => {
        ops.push(key)
      }
    },
    set(target, key, value) {
      target[key] = value
      return true
    }
  })
  return { context, calls, ops, state, rects }
}

const LONG = "Colombia Finca La Esperanza Washed Caturra Anaerobic Lot Reserva 2026 Limited Edition"
const row = (name, value, secondary) => ({ name, value, ...(secondary && { secondary }) })
const stat = (label, value, note) => ({ label, value, ...(note && { note }) })
const DENSE = [
  {
    id: "cover",
    title: null,
    blocks: [{ kind: "cover", wordmark: ["Extracted", "2026"], stamp: "ROOKIE YEAR", value: "12,345", label: "shots pulled", rank: "Top 1% of 3,781 brewers", change: "−2,279 vs 2025", stats: [stat("brew days", "303"), stat("kg ground", "145.4", "~581 bags"), stat("litres in the cup", "371.8"), stat("hours extracting", "65.3")] }]
  },
  {
    id: "rhythm",
    title: "Daily rhythm",
    blocks: [
      { kind: "bars", heading: "Shots by hour", labels: Array.from({ length: 24 }, (_, hour) => String(hour).padStart(2, "0")), values: Array.from({ length: 24 }, (_, hour) => hour * 3 + 1), highlight: 17, label_every: 6 },
      { kind: "stats", items: [stat("peak hour", "17:00"), stat("busiest weekday", "Wednesday"), stat("longest streak", "220 days", "Apr 28 – Dec 3"), stat("biggest day", "May 8", "176 shots")] }
    ]
  },
  {
    id: "top",
    title: "On repeat",
    blocks: [
      { kind: "ranked", heading: "Profiles · 47", unit: "shots", numbered: true, rows: [row(LONG, "936"), row(LONG, "817"), row(LONG, "696"), row(LONG, "648")] },
      { kind: "ranked", heading: "Coffees · 140", unit: "shots", numbered: true, rows: [row(LONG, "109", LONG), row(LONG, "41", LONG), row(LONG, "38", LONG), row(LONG, "20", LONG)] }
    ]
  },
  {
    id: "brewing",
    title: "Behind the bar",
    blocks: [
      { kind: "hero", value: "18.5 g → 142.6 g", label: "espresso house recipe" },
      { kind: "stats", items: [stat("ratio", "1:2.3"), stat("median time", "19.6 s"), stat("most shots", "17–25 s")] },
      { kind: "ranked", heading: "Best-rated recipe", unit: "/100", numbered: false, rows: [row("18 g → 39.5 g in 29.5 s", "74", "1,234 top-rated shots")] },
      { kind: "stats", items: [stat("typical days off roast", "33"), stat("top grinder", LONG, "1,759 shots")] }
    ]
  },
  {
    id: "shelf",
    title: "Coffee shelf",
    blocks: [
      { kind: "ranked", heading: "Roasters · 41", unit: "shots", numbered: true, rows: [row(LONG, "389"), row(LONG, "212"), row(LONG, "162")] },
      { kind: "ranked", heading: "Origins · 24", unit: "shots", numbered: true, rows: [row(LONG, "470"), row(LONG, "322"), row(LONG, "235")] },
      { kind: "stats", items: [stat("bags brewed", "145"), stat("bags finished", "144"), stat("bags frozen", "10")] }
    ]
  },
  {
    id: "taste",
    title: "What tasted best",
    blocks: [
      { kind: "ranked", heading: "Best rated", unit: "/100", numbered: false, rows: [row(LONG, "87", `Coffee · ${LONG}`), row(LONG, "85", "Roaster"), row(LONG, "84", "Profile"), row(LONG, "86", "Origin")] },
      { kind: "bars", heading: "Palate · out of 15", horizontal: true, max: 15, highlight: 5, labels: ["Fragrance", "Aroma", "Flavor", "Aftertaste", "Acidity", "Bitterness", "Sweetness", "Mouthfeel"], values: [6.8, 6.8, 7.8, 7.6, 7.4, 8.4, 6.2, 6.7] }
    ]
  },
  {
    id: "summary",
    title: null,
    blocks: [
      {
        kind: "receipt",
        header: "Extracted 2026",
        barista: "The Weekend Barista",
        items: [stat("brew days", "303"), stat("top profile", LONG), stat("top coffee", LONG), stat("kg ground", "145.4"), stat("longest streak", "220 days"), stat("top grinder", LONG)],
        total: stat("total", "12,345 shots"),
        footer: "See you in 2027"
      }
    ]
  }
]
const PERSONAS = ["The Machine", "The Explorer", "The Tinkerer", "The Ritualist", "The Night Owl", "The Weekend Barista", "The Early Bird", "The Regular"].map((name, index) => ({
  id: "persona",
  title: null,
  blocks: [{ kind: "persona", number: `No. ${String(index + 1).padStart(2, "0")} of 08`, index: index + 1, name, line: "Never met a profile it didn't want to tweak.", main: { value: index % 2 ? "100%" : "Top 100%", label: "shots per brew day" }, stats: [stat("on the top profile", "100%"), stat("shots pulled", "12,345")] }]
}))

function drawAll(cards) {
  return cards.map((card, index) => {
    const { context, calls, ops, rects } = recordingContext()
    const placement = drawCard(context, card, { theme: themeFor(cards, index) })
    return { id: card.id, calls, ops, rects, placement }
  })
}

test("every card keeps its text inside the safe area, at readable sizes and within the content width", () => {
  const decks = [DENSE, PERSONAS]
  for (const cards of decks) {
    for (const { id, calls } of drawAll(cards)) {
      const footer = calls.at(-1)
      assert.match(footer.text, /visualizer\.coffee$/, id)
      assert.equal(footer.y, 1860, id)
      assert.ok(footer.size >= 28, `${id} footer size`)
      for (const call of calls.slice(0, -1)) {
        assert.ok(call.y - call.size >= SAFE_TOP, `${id} "${call.text}" top ${call.y - call.size}`)
        assert.ok(call.y <= SAFE_BOTTOM, `${id} "${call.text}" baseline ${call.y}`)
        assert.ok(call.size >= 36, `${id} "${call.text}" size ${call.size}`)
        assert.ok(call.width <= CONTENT, `${id} "${call.text}" width ${call.width}`)
      }
    }
  }
})

test("every footer is just the address", () => {
  const footers = drawAll([...DENSE, PERSONAS[0]]).map(({ calls }) => calls.at(-1).text)
  assert.deepEqual(footers, Array(DENSE.length + 1).fill("visualizer.coffee"))
})

test("middle cards alternate paper and espresso by their position and the ends are terracotta", () => {
  const themes = DENSE.map((card, index) => themeFor(DENSE, index).name)
  assert.deepEqual(themes, ["terracotta", "paper", "espresso", "paper", "espresso", "paper", "terracotta"])
  const without = DENSE.filter(card => card.id !== "rhythm")
  assert.deepEqual(
    without.map((card, index) => themeFor(without, index).name),
    ["terracotta", "paper", "espresso", "paper", "espresso", "terracotta"]
  )
})

function deckStub({ scrollLeft = 0, clientWidth = 400, scrollWidth = 1400 } = {}) {
  const cards = [0, 380, 760, 1140].map(offsetLeft => ({ offsetLeft, offsetWidth: 360 }))
  const scrolls = []
  const segments = cards.map(() => ({
    active: false,
    toggleAttribute(name, on) {
      this.active = on
    }
  }))
  const arrows = { previous: { disabled: false }, next: { disabled: false } }
  const instance = Object.assign(new Cards(), {
    hasDeckTarget: true,
    deckTarget: { scrollLeft, clientWidth, scrollWidth, children: cards, scrollBy: options => scrolls.push(options) },
    previousTargets: [arrows.previous],
    nextTargets: [arrows.next],
    segmentTargets: segments
  })
  return { instance, segments, arrows, scrolls }
}

test("at the start the previous arrow is disabled and only the first segment is filled", () => {
  const { instance, segments, arrows } = deckStub()
  instance.scrolled()
  assert.deepEqual([arrows.previous.disabled, arrows.next.disabled], [true, false])
  assert.deepEqual(
    segments.map(segment => segment.active),
    [true, false, false, false]
  )
})

test("at the end the next arrow is disabled and every segment is filled", () => {
  const { instance, segments, arrows } = deckStub({ scrollLeft: 1000 })
  instance.scrolled()
  assert.deepEqual([arrows.previous.disabled, arrows.next.disabled], [false, true])
  assert.ok(segments.every(segment => segment.active))
})

test("in the middle both arrows work and the progress follows the card nearest the centre", () => {
  const { instance, segments, arrows } = deckStub({ scrollLeft: 380 })
  instance.scrolled()
  assert.deepEqual([arrows.previous.disabled, arrows.next.disabled], [false, false])
  assert.deepEqual(
    segments.map(segment => segment.active),
    [true, true, false, false]
  )
  assert.equal(instance.position().index, 1)
})

test("a deck that cannot scroll disables both arrows", () => {
  const { instance, arrows } = deckStub({ clientWidth: 1400 })
  instance.scrolled()
  assert.deepEqual([arrows.previous.disabled, arrows.next.disabled], [true, true])
})

test("arrows scroll by one card", () => {
  const { instance, scrolls } = deckStub({ scrollLeft: 380 })
  instance.next()
  instance.previous()
  assert.deepEqual(
    scrolls.map(options => options.left),
    [380, -380]
  )
})

function key(name, target = {}, extra = {}) {
  return { key: name, target, defaultPrevented: false, ...extra }
}

test("arrow keys move the deck", () => {
  const { instance, scrolls } = deckStub()
  instance.keydown(key("ArrowRight"))
  instance.keydown(key("ArrowLeft"))
  instance.keydown(key("Enter"))
  assert.deepEqual(
    scrolls.map(options => options.left),
    [380, -380]
  )
})

test("arrow keys are ignored while typing or with modifiers", () => {
  const { instance, scrolls } = deckStub()
  instance.keydown(key("ArrowRight", { tagName: "INPUT" }))
  instance.keydown(key("ArrowRight", { tagName: "TEXTAREA" }))
  instance.keydown(key("ArrowRight", { tagName: "DIV", isContentEditable: true }))
  instance.keydown(key("ArrowRight", {}, { metaKey: true }))
  instance.keydown(key("ArrowLeft", {}, { defaultPrevented: true }))
  assert.equal(scrolls.length, 0)
})

test("draw exports a jpeg and releases the canvas backing store", async () => {
  const exported = []
  const { context } = recordingContext()
  const canvas = {
    width: 0,
    height: 0,
    getContext: () => context,
    toBlob: (callback, type, quality) => {
      exported.push([type, quality])
      callback({ size: 1 })
    }
  }
  globalThis.document = { createElement: () => canvas }
  const cards = Object.assign(new Cards(), { grain: {}, cardsValue: DENSE })
  const blob = await cards.draw(DENSE[0], 0)
  assert.deepEqual(blob, { size: 1 })
  assert.deepEqual(exported, [["image/jpeg", 0.92]])
  assert.deepEqual([canvas.width, canvas.height], [0, 0])
})

const headingAt = (calls, text) => calls.find(call => call.text === text)
const numerals = calls => calls.filter(call => /^[1-5]$/.test(call.text) && call.size === 56)

test("titles sit at least 120 px above the first content", () => {
  for (const { id, calls } of drawAll(DENSE).filter(({ id }) => ["rhythm", "top", "brewing", "shelf", "taste"].includes(id))) {
    const title = calls.find(call => call.size >= 70 && call.y < 700)
    const first = calls.find(call => call.size === 36 && call.y > title.y)
    assert.ok(first.y - 36 - title.y >= 120, `${id} title gap ${first.y - 36 - title.y}`)
  }
})

test("headings keep 40 px from their rows, sections 88 px apart and rows at least 84 px tall", () => {
  const { calls } = drawAll(DENSE).find(({ id }) => id === "top")
  const [profiles, coffees] = [headingAt(calls, "PROFILES · 47"), headingAt(calls, "COFFEES · 140")]
  const ranks = numerals(calls)
  const [first, second] = [ranks.slice(0, 4), ranks.slice(4, 8)]

  assert.ok(first[0].y - 54 - profiles.y >= 40, "heading to first row")
  assert.ok(second[0].y - 54 - coffees.y >= 40, "second heading to first row")
  assert.ok(coffees.y - 36 - (first[3].y + 30) >= 88, "gap between sections")
  first.slice(1).forEach((rank, index) => assert.ok(rank.y - first[index].y >= 84, "plain row height"))
  second.slice(1).forEach((rank, index) => assert.ok(rank.y - second[index].y >= 120, "row height with secondary text"))
})

test("content is centred in the safe area and never leaves it", () => {
  for (const { id, placement } of drawAll([...DENSE, ...PERSONAS])) {
    assert.ok(placement.top >= SAFE_TOP, `${id} top ${placement.top}`)
    assert.ok(placement.top + placement.height <= SAFE_BOTTOM, `${id} bottom ${placement.top + placement.height}`)
  }
  const short = [{ id: "top", title: "On repeat", blocks: [{ kind: "ranked", heading: "Profiles · 2", unit: "shots", numbered: true, rows: [row("Adaptive", "12"), row("Default", "3")] }] }]
  const { placement } = drawAll(short)[0]
  assert.ok(placement.top - SAFE_TOP > 150, `short card top ${placement.top}`)
  assert.ok(Math.abs(placement.top - SAFE_TOP - (SAFE_BOTTOM - SAFE_TOP - placement.height) / 2) < 1)
})

test("the persona card is a full-width card centred in the safe area", () => {
  const { calls, placement } = drawAll(PERSONAS)[5]
  assert.ok(placement.height >= 1200, `persona height ${placement.height}`)
  assert.ok(Math.abs(placement.top - SAFE_TOP - (SAFE_BOTTOM - SAFE_TOP - placement.height) / 2) < 1)
  assert.equal(calls[0].x, 90 + 64)
  assert.ok(calls.some(call => call.x === 90 + CONTENT - 64 && call.align === "right"))
})

test("arrows are drawn as vector shapes, not as font glyphs", () => {
  const brewing = drawAll(DENSE).find(({ id }) => id === "brewing")
  const all = drawAll(DENSE).flatMap(({ calls }) => calls)
  assert.ok(all.every(call => !/[→≈]/.test(call.text)))
  const hero = brewing.calls.find(call => call.text === "18.5 g ")
  const after = brewing.calls.find(call => call.text === " 142.6 g")
  assert.ok(after.x - hero.x >= hero.width + hero.size * 0.95 - 0.001, "the text after the arrow leaves room for it")
  assert.ok(brewing.ops.filter(op => op === "stroke").length >= 2)
})

function connectStub(overrides = {}) {
  const events = []
  globalThis.document = {
    addEventListener: (name, listener) => events.push(["add", name, listener]),
    removeEventListener: (name, listener) => events.push(["remove", name, listener])
  }
  const instance = Object.assign(new Cards(), { render() {} }, overrides)
  return { instance, events }
}

test("connect listens for the Turbo cache and the keyboard, disconnect stops and resets", () => {
  const urls = stubUrls()
  try {
    const { instance, events } = connectStub(deck(1))
    const { reset, keydown } = instance
    instance.connect()
    assert.deepEqual(events, [
      ["add", "turbo:before-cache", reset],
      ["add", "keydown", keydown]
    ])
    instance.urls = ["blob:a"]
    events.length = 0
    instance.disconnect()
    assert.deepEqual(events, [
      ["remove", "turbo:before-cache", reset],
      ["remove", "keydown", keydown]
    ])
    assert.deepEqual(urls.revoked, ["blob:a"])
  } finally {
    urls.restore()
  }
})

test("render releases the grain texture when it finishes and when it is interrupted", { timeout: 5000 }, async () => {
  const urls = stubUrls()
  try {
    const finished = Object.assign(new Cards(), deck(1), { files: [], urls: [], generation: 1, grain: { width: 256 }, cardsValue: [{ id: "cover" }] })
    const grain = finished.grain
    finished.loadFonts = async () => {}
    finished.draw = async () => ({})
    await finished.render(1)
    assert.equal(finished.grain, null)
    assert.equal(grain.width, 0)

    const interrupted = Object.assign(new Cards(), deck(1), { files: [], urls: [], generation: 2, grain: { width: 256 }, cardsValue: [{ id: "cover" }] })
    const other = interrupted.grain
    interrupted.loadFonts = async () => {}
    await interrupted.render(1)
    assert.equal(interrupted.grain, null)
    assert.equal(other.width, 0)
  } finally {
    urls.restore()
  }
})

test("arrow keys with shift, alt or control are left alone", () => {
  const { instance, scrolls } = deckStub()
  instance.keydown(key("ArrowRight", {}, { shiftKey: true }))
  instance.keydown(key("ArrowRight", {}, { altKey: true }))
  instance.keydown(key("ArrowRight", {}, { ctrlKey: true }))
  assert.equal(scrolls.length, 0)
})

test("at the end of a wide deck the last card is current even when another sits nearer the centre", () => {
  const { instance, segments } = deckStub({ scrollLeft: 400, clientWidth: 1000 })
  instance.scrolled()
  assert.equal(instance.position().index, 3)
  assert.ok(segments.every(segment => segment.active))
})

test("drawing an arrow does not leak its line caps into later strokes", () => {
  const { context, state } = recordingContext()
  drawCard(context, DENSE[3], { theme: themeFor(DENSE, 3) })
  assert.equal(state.lineCap, undefined)
  assert.equal(state.lineJoin, undefined)
})

test("at the start of a wide deck the first card is current even when the second sits nearer the centre", () => {
  const { instance, segments } = deckStub({ scrollLeft: 0, clientWidth: 960 })
  instance.scrolled()
  assert.equal(instance.position().index, 0)
  assert.deepEqual(
    segments.map(segment => segment.active),
    [true, false, false, false]
  )
})

const bits = modules => modules.map((width, index) => String(index % 2 === 0 ? 1 : 0).repeat(width)).join("")

test("the Code 128 table has 107 symbols of the right width", () => {
  assert.equal(PATTERNS.length, 107)
  PATTERNS.slice(0, 106).forEach((pattern, symbol) => {
    const widths = [...pattern].map(Number)
    assert.equal(widths.length, 6, `symbol ${symbol}`)
    assert.equal(
      widths.reduce((sum, width) => sum + width, 0),
      11,
      `symbol ${symbol}`
    )
    assert.ok(widths.every(width => width >= 1 && width <= 4))
  })
  assert.equal(new Set(PATTERNS).size, 107)
})

test("Code 128 symbols match the published patterns", () => {
  const modules = symbol => [...PATTERNS[symbol]].map(Number)
  assert.equal(bits(modules(104)), "11010010000")
  assert.equal(bits(modules(16)), "10011101100")
  assert.equal(bits(modules(33)), "10100011000")
  assert.equal(bits(modules(106)), "1100011101011")
})

test("the Code 128 checksum follows the published PJJ123C example and the X00Y example", () => {
  assert.equal(code128Checksum([103, 48, 42, 42, 17, 18, 19, 35]), 54)
  assert.deepEqual(code128Symbols("X00Y"), [104, 56, 16, 16, 57, 56, 106])
})

test("visualizer.coffee encodes to 20 symbols and 222 modules", () => {
  assert.deepEqual(code128Symbols("visualizer.coffee"), [104, 86, 73, 83, 85, 65, 76, 73, 90, 69, 82, 14, 67, 79, 70, 70, 69, 69, 61, 106])
  assert.equal(
    code128Modules("visualizer.coffee").reduce((sum, width) => sum + width, 0),
    222
  )
})

test("visualizer.coffee draws the bit pattern built from the published symbol patterns", () => {
  assert.equal(bits(code128Modules("visualizer.coffee")), "110100100001111010010010000110100101111001001001111001010010110000110010100001000011010011011110110101100100001001001111010011001110100001011001000111101010110000100101100001001011001000010110010000110010000101100011101011")
})

test("set B refuses characters it cannot encode", () => {
  assert.throws(() => code128Symbols("caf\u00e9"), RangeError)
})

test("the receipt prints a scannable Code 128 barcode with wide modules, quiet zones and no text", () => {
  const receipt = drawAll(DENSE).find(({ id }) => id === "summary")
  const bars = receipt.rects.filter(rect => rect.height === 110)
  const modules = code128Modules("visualizer.coffee")
  const widths = bars.map(bar => bar.width)
  const unit = widths[0] / modules[0]
  const slipLeft = 130
  const slipRight = 950

  assert.ok(Number.isInteger(unit) && unit >= 3, `module ${unit}`)
  assert.deepEqual(
    widths,
    modules.filter((_, index) => index % 2 === 0).map(width => width * unit)
  )
  assert.ok(bars[0].x - slipLeft >= 10 * unit, "left quiet zone")
  assert.ok(slipRight - (bars.at(-1).x + bars.at(-1).width) >= 10 * unit, "right quiet zone")
  assert.equal(bars[0].x % 1, 0)
  assert.ok(
    receipt.calls.every(call => !call.text.toLowerCase().includes("visualizer") || call.y === 1860),
    "the encoded text is not printed"
  )
})

test("the barcode bars are drawn after the grain so the grain never touches them", () => {
  const { context, rects } = recordingContext()
  drawCard(
    context,
    DENSE.find(card => card.id === "summary"),
    { theme: themeFor(DENSE, 6), grain: {} }
  )

  const full = rects.map((rect, index) => ({ rect, index })).filter(({ rect }) => rect.width === 1080 && rect.height === 1920)
  const bars = rects.map((rect, index) => ({ rect, index })).filter(({ rect }) => rect.height === 110)

  assert.equal(full.length, 2, "background and grain")
  assert.ok(bars.length > 0)
  assert.ok(bars.every(({ index }) => index > full[1].index))
})
