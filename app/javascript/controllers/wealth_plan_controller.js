import { Controller } from "@hotwired/stimulus";

// Recomputes the wealth card when the "spend less" slider moves. Figures are
// monthly; projections add the surplus with no investment return, matching
// Family::WealthPlan on the server.
export default class extends Controller {
  static targets = ["cut", "cutLabel", "rate", "surplus", "projection"];
  static values = {
    monthlyIncome: Number,
    monthlyExpenses: Number,
    netWorth: Number,
    currency: String,
    locale: String,
  };

  connect() {
    this.money = new Intl.NumberFormat(this.localeValue || undefined, {
      style: "currency",
      currency: this.currencyValue,
      maximumFractionDigits: 0,
    });
    this.percent = new Intl.NumberFormat(this.localeValue || undefined, {
      style: "percent",
      maximumFractionDigits: 0,
    });
  }

  update() {
    const cut = Number(this.cutTarget.value) / 100;
    const expenses = this.monthlyExpensesValue * (1 - cut);
    const surplus = this.monthlyIncomeValue - expenses;

    this.cutLabelTarget.textContent = this.percent.format(cut);
    this.surplusTarget.textContent = this.money.format(surplus);
    if (this.monthlyIncomeValue > 0) {
      this.rateTarget.textContent = this.percent.format(
        surplus / this.monthlyIncomeValue,
      );
    }

    for (const target of this.projectionTargets) {
      const years = Number(target.dataset.years);
      target.textContent = this.money.format(
        this.netWorthValue + surplus * 12 * years,
      );
    }
  }
}
