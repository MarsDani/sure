import { Controller } from "@hotwired/stimulus";

// Sends the statement files as soon as they are chosen or dropped.
export default class extends Controller {
  static targets = ["input", "label", "zone"];

  over(event) {
    event.preventDefault();
    this.zoneTarget.classList.add("bg-surface-hover");
  }

  leave() {
    this.zoneTarget.classList.remove("bg-surface-hover");
  }

  drop(event) {
    event.preventDefault();
    this.leave();
    if (event.dataTransfer.files.length === 0) return;

    this.inputTarget.files = event.dataTransfer.files;
    this.send();
  }

  send() {
    if (this.inputTarget.files.length === 0) return;

    this.labelTarget.textContent = this.labelTarget.dataset.working;
    this.zoneTarget.classList.add("pointer-events-none", "opacity-70");
    this.element.requestSubmit();
  }
}
