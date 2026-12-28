import { Controller } from "@hotwired/stimulus";

// A new account asks for its balance; an existing one already has it.
export default class extends Controller {
  static targets = ["choice", "balance", "reason"];

  connect() {
    this.suggested = this.choiceTarget.value;
  }

  update() {
    const choice = this.choiceTarget.value;
    // The reason explains the suggestion, not what was picked instead.
    if (this.hasReasonTarget) {
      this.reasonTarget.classList.toggle("hidden", choice !== this.suggested);
    }
    if (!this.hasBalanceTarget) return;

    const isNew = choice === "new";
    this.balanceTarget.classList.toggle("hidden", !isNew);
    this.balanceTarget.querySelector("input").required = isNew;
  }
}
