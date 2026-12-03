import { Controller } from "@hotwired/stimulus"
import { FONTS, HEIGHT, WIDTH, createGrain, drawCard, FOOTER, themeFor } from "helpers/yearly_brew_cards"

const typing = element => element?.isContentEditable || ["INPUT", "TEXTAREA", "SELECT"].includes(element?.tagName)

export default class extends Controller {
  static targets = ["deck", "image", "placeholder", "share", "previous", "next", "segment"]
  static values = { cards: Array }

  connect() {
    this.files = []
    this.urls = []
    this.generation = (this.generation || 0) + 1
    document.addEventListener("turbo:before-cache", this.reset)
    document.addEventListener("keydown", this.keydown)
    this.scrolled()
    this.render(this.generation)
  }

  disconnect() {
    document.removeEventListener("turbo:before-cache", this.reset)
    document.removeEventListener("keydown", this.keydown)
    this.reset()
  }

  reset = () => {
    this.generation = (this.generation || 0) + 1
    this.urls?.forEach(url => URL.revokeObjectURL(url))
    this.files = []
    this.urls = []
    if (!this.hasImageTarget) return
    this.imageTargets.forEach(image => {
      image.removeAttribute("src")
      image.classList.add("hidden")
    })
    this.placeholderTargets.forEach(placeholder => placeholder.classList.remove("hidden"))
    this.shareTargets.forEach(button => (button.disabled = true))
  }

  keydown = event => {
    if (event.defaultPrevented || event.altKey || event.ctrlKey || event.metaKey || event.shiftKey || typing(event.target)) return
    if (event.key === "ArrowLeft") this.previous()
    if (event.key === "ArrowRight") this.next()
  }

  share(event) {
    const index = event.params.index
    const file = this.files[index]
    if (!file) return

    const payload = { files: [file] }
    if (navigator.canShare?.(payload)) {
      navigator.share(payload).catch(error => {
        if (error?.name !== "AbortError") this.download(index)
      })
    } else {
      this.download(index)
    }
  }

  download(index) {
    const link = document.createElement("a")
    link.href = this.urls[index]
    link.download = this.files[index].name
    document.body.append(link)
    link.click()
    link.remove()
  }

  previous() {
    this.scroll(-1)
  }

  next() {
    this.scroll(1)
  }

  scroll(direction) {
    const cards = this.deckTarget.children
    const step = cards[1] ? cards[1].offsetLeft - cards[0].offsetLeft : cards[0].offsetWidth
    this.deckTarget.scrollBy({ left: direction * step, behavior: "smooth" })
  }

  scrolled() {
    if (!this.hasDeckTarget) return

    const { index, atStart, atEnd } = this.position()
    this.previousTargets.forEach(button => (button.disabled = atStart))
    this.nextTargets.forEach(button => (button.disabled = atEnd))
    this.segmentTargets.forEach((segment, position) => segment.toggleAttribute("data-active", position <= index))
  }

  position() {
    const deck = this.deckTarget
    const cards = [...deck.children]
    const atStart = deck.scrollLeft <= 1
    const atEnd = deck.scrollLeft + deck.clientWidth >= deck.scrollWidth - 1
    const middle = deck.scrollLeft + deck.clientWidth / 2
    const distances = cards.map(card => Math.abs(card.offsetLeft + card.offsetWidth / 2 - middle))
    let index = distances.indexOf(Math.min(...distances))
    if (atEnd) index = cards.length - 1
    if (atStart) index = 0
    return { index, atStart, atEnd }
  }

  async render(generation) {
    await this.loadFonts()
    try {
      for (const [index, card] of this.cardsValue.entries()) {
        if (generation !== this.generation) return
        const blob = await this.draw(card, index)
        if (generation !== this.generation) return
        if (blob) this.show(index, new File([blob], `extracted-2026-${card.id}.jpg`, { type: "image/jpeg" }))
      }
    } finally {
      this.releaseGrain()
    }
  }

  async loadFonts() {
    const text = JSON.stringify(this.cardsValue) + FOOTER
    await Promise.allSettled(FONTS.map(face => document.fonts.load(face, text)))
  }

  show(index, file) {
    const url = URL.createObjectURL(file)
    this.files[index] = file
    this.urls[index] = url
    this.imageTargets[index].src = url
    this.imageTargets[index].classList.remove("hidden")
    this.placeholderTargets[index].classList.add("hidden")
    this.shareTargets[index].disabled = false
  }

  draw(card, index) {
    const canvas = document.createElement("canvas")
    canvas.width = WIDTH
    canvas.height = HEIGHT
    this.grain ||= createGrain(document)
    drawCard(canvas.getContext("2d"), card, { theme: themeFor(this.cardsValue, index), grain: this.grain })

    return new Promise(resolve =>
      canvas.toBlob(
        blob => {
          canvas.width = 0
          canvas.height = 0
          resolve(blob)
        },
        "image/jpeg",
        0.92
      )
    )
  }

  releaseGrain() {
    if (!this.grain) return

    this.grain.width = 0
    this.grain = null
  }
}
