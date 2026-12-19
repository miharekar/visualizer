import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["slider", "value"]
  static values = { ratings: Array }

  connect() {
    this.refresh()
  }

  update() {
    this.refresh()
  }

  refresh() {
    this.sliderTargets.forEach((slider, index) => {
      this.valueTargets[index].textContent = this.ratingText(parseInt(slider.value, 10))
    })
  }

  ratingText(rating) {
    if (!rating) return "Not rated"

    return `${rating} · ${this.ratingsValue[rating - 1]}`
  }
}
