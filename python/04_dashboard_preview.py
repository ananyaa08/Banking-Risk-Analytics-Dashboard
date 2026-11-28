"""
OPTIONAL - A picture of what the Power BI "Executive Overview" page should look like.
Made with matplotlib from the clean data, so you know your target before you build.
Run:  python python/04_dashboard_preview.py   -> outputs/dashboard_preview.png
"""
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
C, OUT = ROOT / "data" / "clean", ROOT / "outputs"
cust = pd.read_csv(C / "customers_clean.csv")
loans = pd.read_csv(C / "loans_clean.csv").merge(cust[["customer_id", "region", "credit_band"]], on="customer_id")
txn = pd.read_csv(C / "transactions_clean.csv", parse_dates=["txn_date"])
risk = pd.read_csv(C / "customer_risk.csv")

active = loans[loans.loan_status != "Closed"]
npa_pct = 100 * loans.loc[loans.is_npa == 1, "outstanding_amount"].sum() / active.outstanding_amount.sum()
kpis = [("Total Disbursed", f"₹{loans.loan_amount.sum()/1e7:,.1f} Cr"),
        ("Total Outstanding", f"₹{active.outstanding_amount.sum()/1e7:,.1f} Cr"),
        ("Gross NPA %", f"{npa_pct:.2f}%"),
        ("High-Risk Customers", f"{(risk.risk_category=='High').sum():,}"),
        ("Flagged Txn %", f"{100*txn.risk_flag.mean():.2f}%")]

INK, MUTED, GRID = "#1F2933", "#6B7785", "#E4E7EB"
GREEN, AMBER, RED, BLUE = "#2E9E6A", "#E8A33D", "#D64550", "#2F6FB3"
plt.rcParams.update({"font.size": 10, "axes.edgecolor": GRID, "axes.labelcolor": MUTED,
                     "xtick.color": MUTED, "ytick.color": MUTED})

fig = plt.figure(figsize=(16, 9), facecolor="white")
fig.text(0.02, 0.95, "Banking Risk Analytics — Executive Overview", fontsize=18, weight="bold", color=INK)
fig.text(0.02, 0.92, "Preview of Power BI page 1 · sample data", fontsize=10, color=MUTED)

for i, (label, value) in enumerate(kpis):                    # KPI cards
    ax = fig.add_axes([0.02 + i * 0.196, 0.76, 0.18, 0.13])
    ax.set_xticks([]); ax.set_yticks([])
    for s in ax.spines.values(): s.set_color(GRID)
    ax.text(0.07, 0.62, value, fontsize=20, weight="bold", color=INK, transform=ax.transAxes)
    ax.text(0.07, 0.22, label, fontsize=10, color=MUTED, transform=ax.transAxes)

ax1 = fig.add_axes([0.05, 0.40, 0.42, 0.30])                 # NPA by region
reg = active.groupby("region").apply(
    lambda d: 100 * d.loc[d.is_npa == 1, "outstanding_amount"].sum() / d.outstanding_amount.sum(),
    include_groups=False).sort_values(ascending=False)
ax1.bar(reg.index, reg.values, color=[RED if v >= 5 else AMBER if v >= 3 else GREEN for v in reg.values], width=0.6)
ax1.set_title("Gross NPA % by region", loc="left", color=INK, weight="bold")
for x, v in zip(reg.index, reg.values): ax1.text(x, v + 0.15, f"{v:.1f}%", ha="center", color=INK)
ax1.spines[["top", "right"]].set_visible(False)

ax2 = fig.add_axes([0.56, 0.40, 0.42, 0.30])                 # NPA rate by credit band
order = ["Poor", "Fair", "Good", "Very Good", "Excellent"]
band = loans.groupby("credit_band").is_npa.mean().reindex(order) * 100
ax2.barh(band.index[::-1], band.values[::-1], color=BLUE, height=0.6)
ax2.set_title("NPA rate % by credit band", loc="left", color=INK, weight="bold")
for y, v in zip(band.index[::-1], band.values[::-1]): ax2.text(v + 0.2, y, f"{v:.1f}%", va="center", color=INK)
ax2.spines[["top", "right"]].set_visible(False)

ax3 = fig.add_axes([0.05, 0.06, 0.58, 0.26])                 # monthly txn value
m = txn.groupby(txn.txn_date.dt.to_period("M")).amount.sum() / 1e5
ax3.plot(m.index.astype(str), m.values, color=BLUE, lw=2, marker="o", ms=3)
ax3.set_title("Monthly transaction value (₹ lakh)", loc="left", color=INK, weight="bold")
ax3.tick_params(axis="x", rotation=45); ax3.grid(axis="y", color=GRID)
ax3.spines[["top", "right"]].set_visible(False)

ax4 = fig.add_axes([0.70, 0.06, 0.25, 0.26])                 # risk mix donut
rc = risk.risk_category.value_counts().reindex(["Low", "Medium", "High"])
ax4.pie(rc.values, labels=[f"{k}\n{v:,}" for k, v in rc.items()], colors=[GREEN, AMBER, RED],
        startangle=90, wedgeprops=dict(width=0.38, edgecolor="white"), textprops={"color": INK})
ax4.set_title("Customers by risk category", color=INK, weight="bold")

plt.savefig(OUT / "dashboard_preview.png", dpi=110)
print("Saved", OUT / "dashboard_preview.png")
