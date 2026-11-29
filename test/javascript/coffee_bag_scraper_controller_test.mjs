import assert from "node:assert/strict"
import { registerHooks } from "node:module"
import { test } from "node:test"

registerHooks({
  resolve(specifier, context, next) {
    if (specifier === "@hotwired/stimulus") return { url: "data:text/javascript,export class Controller {}", shortCircuit: true }
    if (specifier === "channels/consumer") return { url: "data:text/javascript,export default { subscriptions: { create: () => ({ unsubscribe() {} }) } }", shortCircuit: true }
    return next(specifier, context)
  }
})
globalThis.window = globalThis
const { default: Scraper } = await import("../../app/javascript/controllers/coffee_bag_scraper_controller.js")

const STEPS = [
  ["starting", 10],
  ["fetching", 35],
  ["retrying", 50],
  ["extracting", 75],
  ["finalizing", 90]
]

const classList = initial => {
  const classes = new Set(initial)
  return {
    add: name => classes.add(name),
    remove: name => classes.delete(name),
    contains: name => classes.has(name),
    toggle: (name, force) => (force ? classes.add(name) : classes.delete(name))
  }
}

const state = element => {
  if (element.classList.contains("line-through")) return "complete"
  if (element.classList.contains("text-terracotta-600")) return "active"
  return "idle"
}

const build = () => {
  const scraper = new Scraper()
  const stepElements = STEPS.map(([step, progress]) => {
    const label = { classList: classList() }
    return { dataset: { step, progress: String(progress) }, classList: classList(step === "retrying" ? ["hidden"] : []), querySelector: () => label }
  })
  scraper.element = { querySelectorAll: () => [] }
  scraper.progressTarget = { classList: classList(["hidden"]), querySelectorAll: () => stepElements }
  scraper.progressBarTarget = { style: { width: "0%" } }
  scraper.connect()
  return scraper
}

const states = scraper => Object.fromEntries(scraper.stepElements.map(element => [element.dataset.step, state(element)]))
const hidden = (scraper, step) => scraper.stepElements.find(element => element.dataset.step === step).classList.contains("hidden")

test("showProgress sets the bar width for every step", () => {
  const scraper = build()

  STEPS.forEach(([step, progress]) => {
    scraper.showProgress(step)
    assert.equal(scraper.progressBarTarget.style.width, `${progress}%`, step)
  })
})

test("showProgress unhides the progress panel", () => {
  const scraper = build()

  scraper.showProgress("starting")

  assert.equal(scraper.progressTarget.classList.contains("hidden"), false)
})

test("showProgress marks earlier steps complete, the current step active and later steps idle", () => {
  const scraper = build()

  scraper.showProgress("fetching")
  assert.deepEqual(states(scraper), { starting: "complete", fetching: "active", retrying: "idle", extracting: "idle", finalizing: "idle" })

  scraper.showProgress("extracting")
  assert.deepEqual(states(scraper), { starting: "complete", fetching: "complete", retrying: "complete", extracting: "active", finalizing: "idle" })
})

test("retrying is hidden until a retry happens", () => {
  const scraper = build()

  scraper.showProgress("fetching")
  assert.equal(hidden(scraper, "retrying"), true)

  scraper.showProgress("retrying")
  assert.equal(hidden(scraper, "retrying"), false)
  assert.equal(states(scraper).retrying, "active")

  scraper.showProgress("extracting")
  assert.equal(hidden(scraper, "retrying"), false)
})

test("an unknown step renders an empty bar", () => {
  const scraper = build()

  scraper.showProgress("bogus")

  assert.equal(scraper.progressBarTarget.style.width, "0%")
})

test("resetProgress hides the panel and sets every step idle", () => {
  const scraper = build()
  scraper.showProgress("extracting")

  scraper.resetProgress()

  assert.equal(scraper.progressTarget.classList.contains("hidden"), true)
  assert.equal(scraper.progressBarTarget.style.width, "0%")
  assert.deepEqual(states(scraper), { starting: "idle", fetching: "idle", retrying: "idle", extracting: "idle", finalizing: "idle" })
})

test("completeProgress fills the bar and completes every step", () => {
  const scraper = build()
  scraper.showProgress("extracting")

  scraper.completeProgress()
  scraper.clearProgressTimeout()

  assert.equal(scraper.progressBarTarget.style.width, "100%")
  assert.deepEqual(states(scraper), { starting: "complete", fetching: "complete", retrying: "complete", extracting: "complete", finalizing: "complete" })
})

test("connect derives the step order from the rendered steps", () => {
  const scraper = build()

  assert.deepEqual(scraper.stepOrder, ["starting", "fetching", "retrying", "extracting", "finalizing"])
})
