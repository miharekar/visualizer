import assert from "node:assert/strict"
import { registerHooks } from "node:module"
import { after, test } from "node:test"

registerHooks({
  resolve(specifier, context, next) {
    const stubs = {
      "@hotwired/stimulus": "export class Controller {}",
      "@rails/request.js": "export const post = (url, options) => globalThis.passkeysTest.post(url, options)",
      "controllers/application": "export const appsignal = { sendError: error => globalThis.passkeysTest.reported.push(error) }"
    }
    if (Object.hasOwn(stubs, specifier)) return { url: `data:text/javascript,${encodeURIComponent(stubs[specifier])}`, shortCircuit: true }
    return next(specifier, context)
  }
})
const { default: Passkeys } = await import("../../app/javascript/controllers/passkeys_controller.js")

const originalNavigator = Object.getOwnPropertyDescriptor(globalThis, "navigator")
const originalConsoleError = console.error
globalThis.window = globalThis
globalThis.prompt = () => "Laptop"
console.error = () => {}

after(() => {
  Object.defineProperty(globalThis, "navigator", originalNavigator)
  console.error = originalConsoleError
})

const buffer = (...bytes) => new Uint8Array(bytes).buffer
const created = { id: "-_8", rawId: buffer(251, 255), type: "public-key", response: { clientDataJSON: buffer(1), attestationObject: buffer(2) } }
const asserted = { id: "-_8", rawId: buffer(251, 255), type: "public-key", response: { clientDataJSON: buffer(1), authenticatorData: buffer(3), signature: buffer(4), userHandle: buffer(5) } }

function passkeys({ ask = async () => asserted, respond = async () => ({}), parse = options => options, supported = true } = {}) {
  const asks = []
  const posts = []
  const reported = []
  const request = options => {
    asks.push(options)
    return ask(options)
  }
  globalThis.passkeysTest = {
    reported,
    post: async (url, options) => {
      posts.push({ url, ...options })
      const { ok = true, json = {} } = await respond(url)
      options.signal?.throwIfAborted()
      return { ok, json: Promise.resolve(json) }
    }
  }
  globalThis.PublicKeyCredential = { isConditionalMediationAvailable: async () => true, ...(supported && { parseCreationOptionsFromJSON: parse, parseRequestOptionsFromJSON: parse }) }
  globalThis.location = {}
  Object.defineProperty(globalThis, "navigator", { value: { credentials: { create: request, get: request } }, configurable: true })

  const notifications = []
  const controller = Object.assign(new Passkeys(), { showNotification: id => notifications.push(id) })
  const autofill = () => controller.signIn({ mediation: "conditional" })
  return { controller, autofill, asks, posts, reported, notifications }
}

async function outcomes(options) {
  const results = {}
  for (const action of ["register", "buttonSignIn", "autofill"]) {
    const { controller, autofill, reported, notifications } = passkeys(options)
    await (action === "autofill" ? autofill() : controller[action]())
    results[action] = { notifications, reported }
  }
  return results
}

const quiet = { notifications: [], reported: [] }
const failed = { notifications: ["passkey-error"], reported: [] }

const externalErrors = {
  "a browser error": new DOMException("An unknown error occurred while talking to the credential manager.", "NotReadableError"),
  "a password manager error without its name": new Error("The operation either timed out or was not allowed."),
  "a rejection without an error": undefined
}

for (const [description, error] of Object.entries(externalErrors)) {
  test(`${description} is shown only when the user asked for a passkey, and never reported`, async () => {
    const throws = () => {
      throw error
    }
    for (const ask of [throws, async () => throws()]) {
      assert.deepEqual(await outcomes({ ask }), { register: failed, buttonSignIn: failed, autofill: quiet })
    }
  })
}

test("autofill stays silent when the browser fails to say whether it supports it", async () => {
  const { autofill, posts, notifications, reported } = passkeys()
  globalThis.PublicKeyCredential.isConditionalMediationAvailable = () => Promise.reject(new Error("boom"))

  await autofill()

  assert.deepEqual({ notifications, reported }, quiet)
  assert.deepEqual(posts, [])
})

test("cancelling stays silent", async () => {
  for (const name of ["AbortError", "NotAllowedError"]) {
    assert.deepEqual(await outcomes({ ask: () => Promise.reject(new DOMException("", name)) }), { register: quiet, buttonSignIn: quiet, autofill: quiet })
  }
})

test("register recognizes an existing passkey even when name and message are swapped", async () => {
  const message = "The authenticator was previously registered"
  for (const error of [new DOMException(message, "InvalidStateError"), new DOMException("InvalidStateError", message)]) {
    const { register } = await outcomes({ ask: () => Promise.reject(error) })
    assert.deepEqual(register, { notifications: ["passkey-already-registered"], reported: [] })
  }
})

test("network failures and error responses are never reported", async () => {
  for (const respond of [() => Promise.reject(new TypeError("Failed to fetch")), async () => ({ ok: false })]) {
    assert.deepEqual(await outcomes({ respond }), { register: failed, buttonSignIn: failed, autofill: quiet })
  }
})

test("browsers without passkey support get an error only after asking for a passkey", async () => {
  assert.deepEqual(await outcomes({ supported: false }), { register: failed, buttonSignIn: failed, autofill: quiet })

  const { controller, autofill, posts, notifications, reported } = passkeys()
  delete globalThis.PublicKeyCredential
  await autofill()
  await controller.buttonSignIn()
  assert.deepEqual({ notifications, reported }, failed)
  assert.deepEqual(posts, [])
})

test("our own errors are still reported", async () => {
  const error = new Error("boom")
  const parse = () => {
    throw error
  }
  const reported = { notifications: ["passkey-error"], reported: [error] }
  assert.deepEqual(await outcomes({ parse }), { register: reported, buttonSignIn: reported, autofill: { notifications: [], reported: [error] } })
})

test("autofill shows an error once the user picked a passkey", async () => {
  const { autofill, notifications, reported } = passkeys({ respond: async url => ({ ok: url !== "/passkeys/callback" }) })

  await autofill()

  assert.deepEqual(notifications, ["passkey-error"])
  assert.deepEqual(reported, [])
})

test("the button cancels autofill that is still loading its options", async () => {
  const { promise: slow, resolve: release } = Promise.withResolvers()
  const responses = [slow]
  const { controller, autofill, asks, notifications } = passkeys({ respond: async () => responses.shift() ?? {} })

  const loading = autofill()
  await new Promise(setImmediate)
  await controller.buttonSignIn()
  release({})
  await loading

  assert.deepEqual(
    asks.map(({ mediation, signal }) => [mediation, signal.aborted]),
    [["required", false]]
  )
  assert.deepEqual(notifications, [])
})

test("disconnect cancels the pending request", async () => {
  const pending = ({ signal }) => new Promise((_, reject) => signal.addEventListener("abort", () => reject(signal.reason)))
  const { controller, autofill, asks, notifications } = passkeys({ ask: pending })

  const waiting = autofill()
  await new Promise(setImmediate)
  controller.disconnect()

  assert.equal(asks[0].signal.aborted, true)
  await waiting
  assert.deepEqual(notifications, [])
})

test("register saves the passkey and asks for the updated list", async () => {
  const { controller, posts, notifications } = passkeys({ ask: async () => created })

  await controller.register()

  assert.deepEqual(posts.at(-1).body, { id: "-_8", rawId: "-_8", type: "public-key", response: { clientDataJSON: "AQ", attestationObject: "Ag" }, nickname: "Laptop" })
  assert.equal(posts.at(-1).responseKind, "turbo-stream")
  assert.deepEqual(notifications, ["passkey-success"])
})

test("signing in sends the assertion and follows the redirect", async () => {
  const { controller, posts } = passkeys({ respond: async url => ({ json: url === "/passkeys/callback" ? { redirect_to: "/shots" } : {} }) })

  await controller.buttonSignIn()

  assert.deepEqual(posts.at(-1).body, { id: "-_8", rawId: "-_8", type: "public-key", response: { clientDataJSON: "AQ", authenticatorData: "Aw", signature: "BA" } })
  assert.equal(globalThis.location.href, "/shots")
})
