import { Controller } from "@hotwired/stimulus"
import { post } from "@rails/request.js"
import { appsignal } from "controllers/application"

class ExternalError extends Error {}

export default class extends Controller {
  static values = { autologin: Boolean }

  connect() {
    if (this.autologinValue) this.signIn({ mediation: "conditional" })
  }

  disconnect() {
    this.abortController?.abort()
  }

  async register() {
    const signal = this.startAttempt()

    try {
      const options = await this.fetchOptions("/passkeys/options", signal)
      const publicKey = PublicKeyCredential.parseCreationOptionsFromJSON(options)
      const credential = await this.external(() => navigator.credentials.create({ publicKey, signal }))
      if (!credential) return

      const nickname = prompt("Name this passkey", "Passkey")
      await this.post("/passkeys", { body: { ...this.buildPayload(credential), nickname }, responseKind: "turbo-stream" })

      this.showNotification("passkey-success")
    } catch (error) {
      this.handleError(error)
    }
  }

  async buttonSignIn() {
    await this.signIn({ mediation: "required" })
  }

  async signIn({ mediation }) {
    const signal = this.startAttempt()
    const autofill = mediation === "conditional"
    let credential

    try {
      if (autofill && !(await this.external(() => PublicKeyCredential.isConditionalMediationAvailable()))) return

      const options = await this.fetchOptions("/passkeys/sign_in", signal)
      const publicKey = PublicKeyCredential.parseRequestOptionsFromJSON(options)
      credential = await this.external(() => navigator.credentials.get({ publicKey, mediation, signal }))
      if (!credential) return

      const response = await this.post("/passkeys/callback", { body: this.buildPayload(credential) })
      const { redirect_to } = await response.json
      window.location.href = redirect_to
    } catch (error) {
      this.handleError(error, { silent: autofill && !credential })
    }
  }

  startAttempt() {
    this.abortController?.abort()
    this.abortController = new AbortController()
    return this.abortController.signal
  }

  async fetchOptions(url, signal) {
    if (!window.PublicKeyCredential?.parseRequestOptionsFromJSON) throw new ExternalError("This browser doesn't support passkeys")

    const response = await this.post(url, { signal })
    return this.external(() => response.json)
  }

  async post(url, options) {
    const response = await this.external(() => post(url, { responseKind: "json", ...options }))
    if (!response.ok) throw new ExternalError(`${url} responded with ${response.statusCode}`)

    return response
  }

  async external(call) {
    try {
      return await call()
    } catch (cause) {
      throw new ExternalError(cause?.message, { cause })
    }
  }

  buildPayload({ id, rawId, type, response }) {
    const fields = ["clientDataJSON", "attestationObject", "authenticatorData", "signature"].filter(field => response[field])
    return { id, rawId: this.b64url(rawId), type, response: Object.fromEntries(fields.map(field => [field, this.b64url(response[field])])) }
  }

  b64url(buf) {
    const b = String.fromCharCode(...new Uint8Array(buf))
    return btoa(b).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")
  }

  handleError(error, { silent = false } = {}) {
    if (!(error instanceof ExternalError)) appsignal.sendError(error)

    const reasons = [error.cause?.name, error.cause?.message]
    if (silent || reasons.includes("AbortError") || reasons.includes("NotAllowedError")) return

    console.error("Passkey failed", error)
    this.showNotification(reasons.includes("InvalidStateError") ? "passkey-already-registered" : "passkey-error")
  }

  showNotification(templateId) {
    const container = document.getElementById("notifications-container")
    const template = document.getElementById(templateId)
    if (container && template) container.insertAdjacentHTML("beforeend", template.innerHTML)
  }
}
