import { code128Modules } from "helpers/code128"

export const WIDTH = 1080
export const HEIGHT = 1920
export const MARGIN = 90
export const CONTENT = WIDTH - MARGIN * 2
export const SAFE_TOP = 250
export const SAFE_BOTTOM = 1600
export const FOOTER = "visualizer.coffee"
export const FONTS = ["400 40px Inter", "500 40px Inter", "600 40px Inter", "700 40px Inter", "800 40px Inter", "900 40px Inter", "italic 500 40px Cormorant", "italic 600 40px Cormorant"]

const TITLE_GAP = 120
const SECTION_GAP = 88
const HEADING_GAP = 40
const FOOTER_BASELINE = 1860
const PAPER = "#F2EBDF"
const ESPRESSO = "#16100C"
const TERRACOTTA = "#DB3E27"
const FAMILIES = { sans: "Inter, sans-serif", serif: "Cormorant, serif", mono: '"Courier New", Courier, monospace' }
const ARROW = "→"
const arrowWidth = size => size * 0.95
const FRAMED = new Set(["cover", "summary"])
const DECORATIONS = {
  cover: { kind: "rings", x: 930, y: 1500 },
  rhythm: { kind: "halftone", x: WIDTH, y: 0 },
  top: { kind: "rings", x: 0, y: 560 },
  brewing: { kind: "halftone", x: WIDTH, y: HEIGHT },
  shelf: { kind: "rings", x: WIDTH, y: 1380 },
  taste: { kind: "halftone", x: WIDTH, y: 0 }
}
const BASES = {
  terracotta: { name: "terracotta", bg: TERRACOTTA, ink: PAPER, rgb: [242, 235, 223], muted: 0.82, accents: [ESPRESSO] },
  paper: { name: "paper", bg: PAPER, ink: ESPRESSO, rgb: [22, 16, 12], muted: 0.62, accents: ["#DB3E27", "#B9811F", "#4F748B"] },
  espresso: { name: "espresso", bg: ESPRESSO, ink: PAPER, rgb: [242, 235, 223], muted: 0.66, accents: ["#F0634B", "#E3B04E", "#8FB3CA"] }
}
const PANELS = [
  { bg: TERRACOTTA, fg: PAPER },
  { bg: "#D9A441", fg: ESPRESSO },
  { bg: "#4F748B", fg: PAPER }
]

const font = (weight, size, family = "sans", style = "") => `${style ? `${style} ` : ""}${weight} ${size}px ${FAMILIES[family]}`
const rgba = (rgb, alpha) => `rgba(${rgb[0]}, ${rgb[1]}, ${rgb[2]}, ${alpha})`

export function themeFor(cards, index) {
  if (FRAMED.has(cards[index]?.id)) return { ...BASES.terracotta, accent: ESPRESSO, position: 0 }

  const position = cards.slice(0, index).filter(card => !FRAMED.has(card.id)).length
  const base = position % 2 === 0 ? BASES.paper : BASES.espresso
  return { ...base, accent: base.accents[position % base.accents.length], position }
}

export function truncate(ctx, string, maxWidth) {
  const text = String(string)
  if (ctx.measureText(text).width <= maxWidth) return text

  let end = text.length
  while (end > 0 && ctx.measureText(`${text.slice(0, end).trimEnd()}…`).width > maxWidth) end--
  return `${text.slice(0, end).trimEnd()}…`
}

export function wrap(ctx, string, maxWidth, maxLines) {
  const words = String(string).split(/\s+/).filter(Boolean)
  const lines = []
  let line = ""

  for (const [index, word] of words.entries()) {
    const candidate = line ? `${line} ${word}` : word
    if (!line || ctx.measureText(candidate).width <= maxWidth) {
      line = candidate
    } else if (lines.length === maxLines - 1) {
      line = [line, ...words.slice(index)].join(" ")
      break
    } else {
      lines.push(line)
      line = word
    }
  }
  if (line) lines.push(line)
  return lines.map(entry => truncate(ctx, entry, maxWidth))
}

export function createGrain(document) {
  const size = 256
  const tile = document.createElement("canvas")
  tile.width = size
  tile.height = size
  const context = tile.getContext("2d")
  const image = context.createImageData(size, size)
  for (let pixel = 0; pixel < size * size; pixel++) {
    const value = Math.random() < 0.5 ? 0 : 255
    image.data.set([value, value, value, Math.floor(Math.random() * 255)], pixel * 4)
  }
  context.putImageData(image, 0, 0)
  return tile
}

export function drawCard(ctx, card, { theme, grain }) {
  const painter = new Painter(ctx, theme)
  painter.background()
  painter.decoration(DECORATIONS[card.id])

  const plans = []
  if (card.title) plans.push({ plan: planTitle(painter, card.title), gap: TITLE_GAP })
  for (const block of card.blocks) plans.push({ plan: planBlock(painter, block), gap: SECTION_GAP })

  const total = plans.reduce((sum, { plan }, index) => sum + plan.height + (index > 0 ? plans[index - 1].gap : 0), 0)
  let top = SAFE_TOP + Math.max(0, (SAFE_BOTTOM - SAFE_TOP - total) / 2)
  const placement = { top, height: total }
  plans.forEach(({ plan, gap }) => {
    plan.draw(top)
    top += plan.height + gap
  })

  painter.footer(FOOTER)
  painter.grain(grain)
  painter.deferred.forEach(draw => draw())
  return placement
}

class Painter {
  constructor(ctx, theme) {
    this.ctx = ctx
    this.theme = theme
    this.deferred = []
    this.muted = rgba(theme.rgb, theme.muted)
    this.rule = rgba(theme.rgb, 0.24)
    this.faint = rgba(theme.rgb, 0.12)
  }

  defer(draw) {
    this.deferred.push(draw)
  }

  setFont({ weight = 500, size, family = "sans", style = "", spacing = 0 }) {
    this.ctx.font = font(weight, size, family, style)
    this.ctx.letterSpacing = `${spacing}px`
  }

  measure(string, options) {
    this.setFont(options)
    return string.split(ARROW).reduce((sum, part, index) => sum + this.ctx.measureText(part).width + (index > 0 ? arrowWidth(options.size) : 0), 0)
  }

  clip(string, options, width) {
    return truncate({ measureText: part => ({ width: this.measure(part, options) }) }, string, width)
  }

  fit(string, options, max, min, width) {
    let size = max
    while (size > min && this.measure(string, { ...options, size }) > width) size -= 4
    return size
  }

  text(string, x, baseline, { color = this.theme.ink, align = "left", ...options }) {
    const parts = string.split(ARROW)
    if (parts.length > 1) return this.textWithArrows(parts, x, baseline, { color, align, ...options })

    this.setFont(options)
    this.ctx.fillStyle = color
    this.ctx.textAlign = align
    this.ctx.textBaseline = "alphabetic"
    this.ctx.fillText(string, x, baseline)
    this.ctx.letterSpacing = "0px"
  }

  textWithArrows(parts, x, baseline, { color, align, ...options }) {
    const total = this.measure(parts.join(ARROW), options)
    let cursor = align === "right" ? x - total : align === "center" ? x - total / 2 : x
    parts.forEach((part, index) => {
      if (index > 0) {
        this.arrow(cursor, baseline, options, color)
        cursor += arrowWidth(options.size)
      }
      this.text(part, cursor, baseline, { ...options, color })
      cursor += this.measure(part, options)
    })
  }

  arrow(x, baseline, { size, weight = 500 }, color) {
    const ctx = this.ctx
    const width = arrowWidth(size)
    const y = baseline - size * 0.32
    const head = size * 0.2
    const left = x + width * 0.14
    const right = x + width * 0.86
    ctx.save()
    ctx.strokeStyle = color
    ctx.lineWidth = size * (weight >= 800 ? 0.1 : weight >= 700 ? 0.09 : 0.07)
    ctx.lineCap = "round"
    ctx.lineJoin = "round"
    ctx.beginPath()
    ctx.moveTo(left, y)
    ctx.lineTo(right, y)
    ctx.moveTo(right - head, y - head)
    ctx.lineTo(right, y)
    ctx.lineTo(right - head, y + head)
    ctx.stroke()
    ctx.restore()
  }

  line(x1, y1, x2, y2, color = this.rule, width = 2) {
    this.ctx.strokeStyle = color
    this.ctx.lineWidth = width
    this.ctx.beginPath()
    this.ctx.moveTo(x1, y1)
    this.ctx.lineTo(x2, y2)
    this.ctx.stroke()
  }

  box(x, y, width, height, radius, color) {
    this.path(x, y, width, height, radius)
    this.ctx.fillStyle = color
    this.ctx.fill()
  }

  path(x, y, width, height, radius) {
    const r = Math.min(radius, width / 2, height / 2)
    const ctx = this.ctx
    ctx.beginPath()
    ctx.moveTo(x + r, y)
    ctx.arcTo(x + width, y, x + width, y + height, r)
    ctx.arcTo(x + width, y + height, x, y + height, r)
    ctx.arcTo(x, y + height, x, y, r)
    ctx.arcTo(x, y, x + width, y, r)
    ctx.closePath()
  }

  circle(x, y, radius) {
    this.ctx.beginPath()
    this.ctx.arc(x, y, radius, 0, Math.PI * 2)
  }

  background() {
    this.ctx.fillStyle = this.theme.bg
    this.ctx.fillRect(0, 0, WIDTH, HEIGHT)
  }

  decoration(spec) {
    if (!spec) return
    if (spec.kind === "rings") this.rings(spec.x, spec.y)
    else this.halftone(spec.x, spec.y)
  }

  rings(x, y) {
    this.ctx.strokeStyle = rgba(this.theme.rgb, 0.1)
    this.ctx.lineWidth = 3
    for (let radius = 150; radius < 1300; radius += 84) {
      this.circle(x, y, radius)
      this.ctx.stroke()
    }
  }

  halftone(x, y) {
    const reach = 480
    const gap = 44
    this.ctx.fillStyle = rgba(this.theme.rgb, 0.12)
    for (let gx = 0; gx <= WIDTH; gx += gap) {
      for (let gy = 0; gy <= HEIGHT; gy += gap) {
        const distance = Math.hypot(gx - x, gy - y)
        if (distance >= reach) continue
        this.circle(gx, gy, 18 * (1 - distance / reach))
        this.ctx.fill()
      }
    }
  }

  footer(string) {
    this.text(string, MARGIN, FOOTER_BASELINE, { weight: 600, size: 30, spacing: 3, color: rgba(this.theme.rgb, 0.5) })
  }

  grain(tile) {
    if (!tile) return
    this.ctx.save()
    this.ctx.globalAlpha = 0.09
    this.ctx.fillStyle = this.ctx.createPattern(tile, "repeat")
    this.ctx.fillRect(0, 0, WIDTH, HEIGHT)
    this.ctx.restore()
  }
}

function planBlock(p, block) {
  const planners = { cover: planCover, bars: planBars, stats: planStats, ranked: planRanked, hero: planHero, persona: planPersona, receipt: planReceipt }
  return planners[block.kind](p, block)
}

function planTitle(p, title) {
  const words = title.split(" ")
  const last = words.pop()
  const lead = words.length ? `${words.join(" ")} ` : ""
  const heavy = size => ({ weight: 900, size, spacing: -2 })
  const italic = size => ({ weight: 600, size: Math.round(size * 1.1), family: "serif", style: "italic" })

  let size = 104
  while (size > 72 && p.measure(lead, heavy(size)) + p.measure(last, italic(size)) > CONTENT) size -= 4

  const baseline = Math.round(size * 1.1)
  const draw = top => {
    p.text(lead, MARGIN, top + baseline, heavy(size))
    p.text(last, MARGIN + p.measure(lead, heavy(size)), top + baseline, { ...italic(size), color: p.theme.accent })
  }
  return { height: baseline, draw }
}

function drawHeading(p, heading, unit, top) {
  const baseline = top + 36
  const options = { weight: 700, size: 36, spacing: 4, color: p.muted }
  const unitWidth = unit ? p.measure(unit, { weight: 500, size: 36 }) + 24 : 0
  p.text(p.clip(heading.toUpperCase(), options, CONTENT - unitWidth), MARGIN, baseline, options)
  if (unit) p.text(unit, MARGIN + CONTENT, baseline, { weight: 500, size: 36, align: "right", color: p.muted })
}

function planRanked(p, block) {
  const numbered = block.numbered !== false
  const heights = block.rows.map(row => 84 + (row.secondary ? 36 : 0))
  const height = 36 + HEADING_GAP + heights.reduce((sum, value) => sum + value, 0)
  const offset = numbered ? 100 : 0

  const draw = top => {
    drawHeading(p, block.heading, block.unit, top)
    let rowTop = top + 36 + HEADING_GAP
    block.rows.forEach((row, index) => {
      const baseline = rowTop + 54
      const value = { weight: 800, size: 44, align: "right" }
      const valueWidth = p.measure(row.value, value)
      const nameOptions = { weight: 700, size: 44 }
      if (numbered) p.text(String(index + 1), MARGIN, baseline, { weight: 900, size: 56, color: p.theme.accent })
      p.text(row.value, MARGIN + CONTENT, baseline, value)
      p.text(p.clip(row.name, nameOptions, CONTENT - offset - valueWidth - 40), MARGIN + offset, baseline, nameOptions)
      if (row.secondary) {
        const secondary = { weight: 500, size: 36, color: p.muted }
        p.text(p.clip(row.secondary, secondary, CONTENT - offset - valueWidth - 40), MARGIN + offset, baseline + 44, secondary)
      }
      if (index < block.rows.length - 1) p.line(MARGIN, rowTop + heights[index] - 1, MARGIN + CONTENT, rowTop + heights[index] - 1)
      rowTop += heights[index]
    })
  }
  return { height, draw }
}

function planStats(p, block) {
  const items = block.items
  const columns = items.length <= 3 ? items.length : 2
  const rows = Math.ceil(items.length / columns)
  const hasNote = items.some(item => item.note)
  const rowHeight = 20 + 64 + 52 + (hasNote ? 46 : 0) + 20
  const cellWidth = CONTENT / columns

  const draw = top => {
    items.forEach((item, index) => {
      const column = index % columns
      const cellTop = top + Math.floor(index / columns) * rowHeight
      const cellLeft = MARGIN + column * cellWidth
      const x = cellLeft + (column > 0 ? 28 : 0)
      const inner = cellWidth - (column > 0 ? 28 : 0) - 24
      const value = { weight: 800, family: "sans" }
      const size = p.fit(item.value, value, 64, 44, inner)
      p.line(cellLeft, cellTop, cellLeft + cellWidth - (column < columns - 1 ? 24 : 0), cellTop)
      if (column > 0) p.line(cellLeft, cellTop + 20, cellLeft, cellTop + rowHeight - 20)
      p.text(p.clip(item.value, { ...value, size }, inner), x, cellTop + 20 + 64, { ...value, size })
      const label = { weight: 600, size: 44, family: "serif", style: "italic", color: p.muted }
      p.text(p.clip(item.label, label, inner), x, cellTop + 20 + 64 + 52, label)
      if (item.note) {
        const note = { weight: 500, size: 36, color: p.theme.accent }
        p.text(p.clip(item.note, note, inner), x, cellTop + 20 + 64 + 52 + 46, note)
      }
    })
  }
  return { height: rows * rowHeight, draw }
}

function planHero(p, block) {
  const options = { weight: 900, spacing: -3 }
  const size = p.fit(block.value, options, 140, 72, CONTENT)
  const label = { weight: 600, size: 68, family: "serif", style: "italic", color: p.theme.accent }

  const draw = top => {
    p.text(p.clip(block.value, { ...options, size }, CONTENT), MARGIN, top + size, { ...options, size })
    p.text(p.clip(block.label, label, CONTENT), MARGIN, top + size + 26 + 68, label)
  }
  return { height: size + 26 + 68 + 12, draw }
}

function planBars(p, block) {
  if (block.horizontal) return planHorizontalBars(p, block)

  const chart = 340
  const max = Math.max(...block.values, 1)
  const every = block.label_every || 1
  const gap = 8
  const count = block.values.length
  const barWidth = (CONTENT - gap * (count - 1)) / count

  const draw = top => {
    drawHeading(p, block.heading, null, top)
    const base = top + 36 + HEADING_GAP + chart
    block.values.forEach((value, index) => {
      const x = MARGIN + index * (barWidth + gap)
      const height = Math.max((chart * value) / max, 6)
      p.box(x, base - height, barWidth, height, 3, index === block.highlight ? p.theme.accent : rgba(p.theme.rgb, 0.3))
      if (index % every === 0) p.text(block.labels[index], x, base + 44, { weight: 500, size: 36, color: p.muted })
    })
  }
  return { height: 36 + HEADING_GAP + chart + 52, draw }
}

function planHorizontalBars(p, block) {
  const rowHeight = 48
  const trackX = MARGIN + 270
  const trackWidth = CONTENT - 270 - 100

  const draw = top => {
    drawHeading(p, block.heading, null, top)
    block.values.forEach((value, index) => {
      const rowTop = top + 36 + HEADING_GAP + index * rowHeight
      const baseline = rowTop + 36
      const active = index === block.highlight
      p.text(p.clip(block.labels[index], { weight: 600, size: 38 }, 250), MARGIN, baseline, { weight: 600, size: 38 })
      p.box(trackX, rowTop + 10, trackWidth, 22, 4, p.faint)
      p.box(trackX, rowTop + 10, Math.max((trackWidth * value) / block.max, 8), 22, 4, active ? p.theme.accent : p.theme.ink)
      p.text(Number(value).toFixed(1), MARGIN + CONTENT, baseline, { weight: 800, size: 38, align: "right", color: active ? p.theme.accent : p.theme.ink })
    })
  }
  return { height: 36 + HEADING_GAP + block.values.length * rowHeight, draw }
}

function planCover(p, block) {
  const stats = planStats(p, { items: block.stats })
  const wordmark = { weight: 900, size: 92, spacing: 6 }
  const year = { weight: 600, size: 190, family: "serif", style: "italic" }
  const valueOptions = { weight: 900, spacing: -4 }
  const valueSize = p.fit(block.value, valueOptions, 220, 100, CONTENT)
  const label = { weight: 600, size: 72, family: "serif", style: "italic" }
  const heroTop = 92 + 16 + 190 + 70
  const rankTop = heroTop + valueSize + 20 + 72 + 64
  const changeTop = rankTop + 52
  const statsTop = (block.change ? changeTop : rankTop) + 72
  const height = statsTop + stats.height

  const draw = top => {
    p.text(block.wordmark[0].toUpperCase(), MARGIN, top + 92, wordmark)
    p.text(block.wordmark[1], MARGIN - 6, top + 92 + 16 + 190, year)
    drawStamp(p, block.stamp, WIDTH - MARGIN - 120, top + 150)
    p.text(p.clip(block.value, { ...valueOptions, size: valueSize }, CONTENT), MARGIN, top + heroTop + valueSize, { ...valueOptions, size: valueSize })
    p.text(block.label, MARGIN, top + heroTop + valueSize + 20 + 72, { ...label, color: p.theme.accent })
    if (block.rank) p.text(p.clip(block.rank, { weight: 700, size: 44 }, CONTENT), MARGIN, top + rankTop, { weight: 700, size: 44 })
    if (block.change) p.text(p.clip(block.change, { weight: 500, size: 40 }, CONTENT), MARGIN, top + changeTop, { weight: 500, size: 40, color: p.muted })
    stats.draw(top + statsTop)
  }
  return { height, draw }
}

function drawStamp(p, stamp, x, y) {
  const ctx = p.ctx
  const [first, ...rest] = stamp.split(" ")
  const second = rest.join(" ")
  ctx.save()
  ctx.translate(x, y)
  ctx.rotate(-0.21)
  ctx.translate(-x, -y)
  p.circle(x, y, 118)
  ctx.strokeStyle = p.theme.accent
  ctx.lineWidth = 6
  ctx.stroke()
  p.circle(x, y, 100)
  ctx.lineWidth = 2
  ctx.stroke()
  const color = p.theme.accent
  if (/^\d+$/.test(second)) {
    p.text(first, x, y - 24, { weight: 800, size: 40, spacing: 4, align: "center", color })
    p.text(second, x, y + 56, { weight: 900, size: 84, align: "center", color })
  } else {
    p.text(first, x, y - 6, { weight: 800, size: 40, spacing: 4, align: "center", color })
    p.text(second, x, y + 42, { weight: 800, size: 40, spacing: 4, align: "center", color })
  }
  ctx.restore()
}

function planPersona(p, block) {
  const dark = p.theme.name === "paper"
  const face = dark ? ESPRESSO : PAPER
  const ink = dark ? PAPER : ESPRESSO
  const inkRgb = dark ? [242, 235, 223] : [22, 16, 12]
  const panel = PANELS[(block.index - 1) % PANELS.length]
  const width = CONTENT
  const left = MARGIN
  const pad = 64
  const inner = width - pad * 2
  const nameOptions = { weight: 900, spacing: -2 }
  const nameSize = p.fit(block.name, nameOptions, 104, 60, inner)
  const rowHeight = 96
  const panelHeight = block.stats.length > 2 ? 480 : 580
  const line = { weight: 600, size: 58, family: "serif", style: "italic" }
  p.setFont(line)
  const lines = wrap(p.ctx, block.line, inner, 2)
  const height = pad + 40 + 44 + nameSize + 44 + panelHeight + 54 + lines.length * 64 + 32 + block.stats.length * rowHeight + 22

  const draw = top => {
    const ctx = p.ctx
    p.box(left, top, width, height, 44, face)
    ctx.save()
    p.path(left + 4, top + 4, width - 8, height - 8, 40)
    const foil = ctx.createLinearGradient(left, top, left + width, top + height)
    ;[
      [0, "#F4B8A6"],
      [0.25, "#C7B8FF"],
      [0.5, "#9FDCE8"],
      [0.75, "#F7E4A3"],
      [1, "#F4B8A6"]
    ].forEach(([stop, color]) => foil.addColorStop(stop, color))
    ctx.strokeStyle = foil
    ctx.lineWidth = 9
    ctx.stroke()
    ctx.restore()

    let y = top + pad
    p.text(block.number.toUpperCase(), left + pad, y + 40, { weight: 700, size: 40, spacing: 4, color: rgba(inkRgb, 0.62) })
    y += 40 + 44
    p.text(p.clip(block.name, { ...nameOptions, size: nameSize }, inner), left + pad, y + nameSize, { ...nameOptions, size: nameSize, color: ink })
    y += nameSize + 44

    const panelLeft = left + pad
    ctx.save()
    p.box(panelLeft, y, inner, panelHeight, 24, panel.bg)
    p.path(panelLeft, y, inner, panelHeight, 24)
    ctx.clip()
    const cx = panelLeft + inner / 2 + ((block.index * 47) % 160) - 80
    const cy = y + panelHeight / 2 + ((block.index * 31) % 110) - 55
    ctx.strokeStyle = rgba(panel.fg === PAPER ? [242, 235, 223] : [22, 16, 12], 0.22)
    ctx.lineWidth = 3
    for (let radius = 56 + (block.index % 3) * 14; radius < 720; radius += 50) {
      p.circle(cx, cy, radius)
      ctx.stroke()
    }
    ctx.restore()
    const valueOptions = { weight: 900, spacing: -3 }
    const valueSize = p.fit(block.main.value, valueOptions, 190, 90, inner - 40)
    const centreY = y + panelHeight / 2 + valueSize * 0.28
    p.text(p.clip(block.main.value, { ...valueOptions, size: valueSize }, inner - 40), panelLeft + inner / 2, centreY, { ...valueOptions, size: valueSize, align: "center", color: panel.fg })
    const mainLabel = { weight: 600, size: 60, family: "serif", style: "italic", align: "center", color: panel.fg }
    p.text(p.clip(block.main.label, mainLabel, inner - 40), panelLeft + inner / 2, centreY + 76, mainLabel)
    y += panelHeight + 54

    lines.forEach((text, index) => p.text(text, left + pad, y + 48 + index * 64, { ...line, color: ink }))
    y += lines.length * 64 + 32

    block.stats.forEach(stat => {
      p.line(left + pad, y, left + pad + inner, y, rgba(inkRgb, 0.24))
      const baseline = y + 60
      const valueText = { weight: 800, size: 48, align: "right", color: ink }
      const valueWidth = p.measure(stat.value, valueText)
      p.text(stat.value, left + pad + inner, baseline, valueText)
      const labelText = { weight: 500, size: 40, color: rgba(inkRgb, 0.66) }
      p.text(p.clip(stat.label, labelText, inner - valueWidth - 30), left + pad, baseline, labelText)
      y += rowHeight
    })
  }
  return { height, draw }
}

function planReceipt(p, block) {
  const slipWidth = 820
  const left = (WIDTH - slipWidth) / 2
  const pad = 48
  const inner = slipWidth - pad * 2
  const mono = { weight: 700, size: 36, family: "mono" }
  const rowHeight = 62
  const barcodeHeight = 110
  const barcode = code128Modules(FOOTER)
  const barcodeModules = barcode.reduce((sum, units) => sum + units, 0)
  const module = Math.max(3, Math.floor(slipWidth / (barcodeModules + 20)))
  const height = 96 + 56 + 36 + (block.barista ? 52 : 0) + 16 + 24 + block.items.length * rowHeight + 24 + 64 + 70 + barcodeHeight + 48 + 90
  const slipInk = ESPRESSO
  const slipRgb = [22, 16, 12]

  const draw = top => {
    const ctx = p.ctx
    zigzag(p, left + 12, top + 14, slipWidth, height, "rgba(22, 16, 12, 0.22)")
    zigzag(p, left, top, slipWidth, height, PAPER)

    let y = top + 96
    p.text(p.clip(block.header.toUpperCase(), { ...mono, weight: 800, size: 52, spacing: 2 }, inner), left + slipWidth / 2, y, { ...mono, weight: 800, size: 52, spacing: 2, align: "center", color: slipInk })
    y += 56
    dashed(p, left + pad, y, inner, slipRgb)
    y += 52
    if (block.barista) {
      p.text(p.clip(`BARISTA: ${block.barista.toUpperCase()}`, mono, inner), left + slipWidth / 2, y, { ...mono, align: "center", color: slipInk })
      y += 52
    }
    y += 24

    block.items.forEach(item => {
      const label = item.label.toUpperCase()
      const valueWidth = Math.min(p.measure(item.value, mono), inner - p.measure(label, mono) - 60)
      const value = p.clip(item.value, mono, Math.max(valueWidth, 80))
      const actual = p.measure(value, mono)
      p.text(label, left + pad, y, { ...mono, color: slipInk })
      p.text(value, left + pad + inner, y, { ...mono, align: "right", color: slipInk })
      const labelWidth = p.measure(label, mono)
      ctx.fillStyle = rgba(slipRgb, 0.5)
      for (let dot = left + pad + labelWidth + 16; dot < left + pad + inner - actual - 16; dot += 14) {
        p.circle(dot, y - 6, 2)
        ctx.fill()
      }
      y += rowHeight
    })

    y += 24
    p.line(left + pad, y, left + pad + inner, y, slipInk, 3)
    p.line(left + pad, y + 8, left + pad + inner, y + 8, slipInk, 3)
    y += 44 + 20
    const totalOptions = { weight: 800, size: 46, family: "mono", color: slipInk }
    p.text(block.total.label.toUpperCase(), left + pad, y, totalOptions)
    p.text(p.clip(block.total.value, totalOptions, inner - 200), left + pad + inner, y, { ...totalOptions, align: "right" })
    y += 70

    const barcodeTop = y
    p.defer(() => {
      let x = left + (slipWidth - barcodeModules * module) / 2
      ctx.fillStyle = slipInk
      barcode.forEach((units, index) => {
        if (index % 2 === 0) ctx.fillRect(x, barcodeTop, units * module, barcodeHeight)
        x += units * module
      })
    })
    y += barcodeHeight + 48
    p.text(block.footer.toUpperCase(), left + slipWidth / 2, y, { ...mono, align: "center", color: slipInk })
  }
  return { height, draw }
}

function dashed(p, x, y, width, rgb) {
  p.ctx.fillStyle = rgba(rgb, 0.45)
  for (let dash = x; dash < x + width; dash += 16) p.ctx.fillRect(dash, y, 8, 3)
}

function zigzag(p, x, y, width, height, color) {
  const ctx = p.ctx
  const teeth = Math.round(width / 24)
  const tooth = width / teeth
  ctx.beginPath()
  ctx.moveTo(x, y + 16)
  for (let index = 0; index < teeth; index++) {
    ctx.lineTo(x + (index + 0.5) * tooth, y)
    ctx.lineTo(x + (index + 1) * tooth, y + 16)
  }
  ctx.lineTo(x + width, y + height - 16)
  for (let index = teeth - 1; index >= 0; index--) {
    ctx.lineTo(x + (index + 0.5) * tooth, y + height)
    ctx.lineTo(x + index * tooth, y + height - 16)
  }
  ctx.closePath()
  ctx.fillStyle = color
  ctx.fill()
}
