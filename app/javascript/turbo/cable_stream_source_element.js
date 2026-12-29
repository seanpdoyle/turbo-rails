import { connectStreamSource, disconnectStreamSource } from "@hotwired/turbo"
import { subscribeTo } from "./cable"
import snakeize from "./snakeize"

class TurboCableStreamSourceElement extends HTMLElement {
  static observedAttributes = ["channel", "signed-stream-name"]

  #subscribed = false
  #previouslySubscribed = false

  constructor() {
    super()
    this.addEventListener("turbo:before-morph-attribute", this.#preserveConnectedAttribute)
  }

  async connectedCallback() {
    connectStreamSource(this)
    this.subscription = await subscribeTo(this.channel, {
      received: this.dispatchMessageEvent.bind(this),
      connected: this.subscriptionConnected.bind(this),
      disconnected: this.subscriptionDisconnected.bind(this)
    })
  }

  disconnectedCallback() {
    disconnectStreamSource(this)
    if (this.subscription) this.subscription.unsubscribe()
    this.subscriptionDisconnected()
  }

  attributeChangedCallback() {
    if (this.subscription) {
      this.disconnectedCallback()
      this.#previouslySubscribed = false
      this.connectedCallback()
    }
  }

  dispatchMessageEvent(data) {
    const event = new MessageEvent("message", { data })
    return this.dispatchEvent(event)
  }

  subscriptionConnected() {
    this.setAttribute("connected", "")

    if (!this.#subscribed) {
      // Action Cable's own `reconnected` flag is only true for the first
      // subscription confirmed after the socket reopens, so track it per element
      const reconnected = this.#previouslySubscribed
      this.#subscribed = this.#previouslySubscribed = true
      this.#dispatch("turbo:cable-stream-source-connected", { reconnected })
    }
  }

  subscriptionDisconnected() {
    this.removeAttribute("connected")

    if (this.#subscribed) {
      this.#subscribed = false
      this.#dispatch("turbo:cable-stream-source-disconnected")
    }
  }

  get channel() {
    const channel = this.getAttribute("channel")
    const signed_stream_name = this.getAttribute("signed-stream-name")
    return { channel, signed_stream_name, ...snakeize({ ...this.dataset }) }
  }

  #dispatch(name, detail) {
    this.dispatchEvent(new CustomEvent(name, { bubbles: true, composed: true, detail }))
  }

  #preserveConnectedAttribute = (event) => {
    if (event.target === this && event.detail.attributeName === "connected") {
      event.preventDefault()
    }
  }
}


if (customElements.get("turbo-cable-stream-source") === undefined) {
  customElements.define("turbo-cable-stream-source", TurboCableStreamSourceElement)
}
