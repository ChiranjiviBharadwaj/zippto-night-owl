# Zippto Night Owl: Are Late-Night Orders Making or Losing Money?

End-to-end data analysis evaluating Zippto's midnight-to-4 AM delivery launch across 4 cities (Bengaluru, Mumbai, Gurugram, Hyderabad) over 16 weeks (340,249 raw order rows → 316,981 cleaned delivered orders).

## Executive Summary & Recommendation
- **Blended night unit economics lose ₹21.52/order** (−₹6.32L over 8 launch weeks), but **variable CM1 is positive** (+₹48.71/order blended; **+₹61.99/order** with the ₹25 delivery fee). The loss is driven by fixed night store overhead (**₹2,300/store-night** across 16 hubs = ₹70.23/order).
- **Free delivery is a fading novelty spike, not a habit.** Overall 8-week lift is **+14.85%** (0.7467 vs. 0.6501 night orders/user, p = 1.66×10⁻¹⁰), but weekly lift decays from **+36.57% (Wk 9)** to **−0.03% (Wk 16)** while destroying **−₹12.48 CM1/assigned user** (−30.96%).
- **No daytime spillover.** Daytime orders/user show no significant lift (3.4539 vs. 3.4213, p = 0.275; DiD = −0.053, p = 0.089).
- **Decision:** End the ₹25 delivery-fee waiver across all 4 cities, keep 4 hubs in Bengaluru, trim Mumbai from 4 to 3 hubs, and consolidate Gurugram & Hyderabad from 4 to 2 hubs each (piloting for 2 weeks to protect on-time % SLA).

## Repository Contents
| File | Description |
| :--- | :--- |
| `queries.sql` | Full cleaning pipeline (UTC→IST, deduplication, test removal, `-R` refund linkage) and all 12 business question queries |
| `index.html` | Standalone, no-login interactive dashboard (filters: city, hour band, launch week, experiment group + store drill-down) |
| `ZipptoNightOwlReport.pdf` | 6-page report including the 1-page CFO memo, M1–M7 sections, and bonus analyses |

## Live Links
- **Dashboard:** *(Add GitHub Pages link on Day 5)*
- **Report (PDF):** *(Add public Google Drive / PDF link on Day 5)*

## Data Quality Fixes (M1)
| Issue | Raw Rows Affected | Fix |
| :--- | ---: | :--- |
| Mixed UTC & IST timestamps (`legacy_pos`) | 102,224 | Converted UTC (`Z`) to IST (+05:30) |
| Duplicate `order_id` rows | 3,702 | Kept 1 row per `order_id` (`ROW_NUMBER() = 1`) |
| Inconsistent city spellings | 102,359 | Standardized to Bengaluru, Mumbai, Gurugram, Hyderabad |
| Test / QA orders (`C_TEST_QA`) | 917 raw (900 post-dedup) | Excluded `is_test = TRUE` |
| Negative `REFUNDED` rows (`-R` suffix) | 10,005 post-dedup | Linked 1-to-1 to parent delivered orders (+6.0 hrs after order) |

## Key Answers (M3 — Cleaned Delivered Orders)
1. **Delivered orders (all 16 weeks):** 316,981
2. **Net GMV by city since launch:** Bengaluru ₹32.12M · Mumbai ₹29.16M · Gurugram ₹17.02M · Hyderabad ₹16.82M
3. **Night order share since launch:** 16.89% (29,343 / 173,726)
4. **AOV (GMV):** Night ₹475.08 · Day ₹575.30
5. **On-time %:** Night 80.31% · Day 66.58%
6. **CM2 / order (incl. store-nights):** Night −₹21.52 · Day +₹97.17
7. **Most negative city CM2 / night order:** Hyderabad (−₹52.14)
8. **Night repeat rate (2+ night orders):** 85.72% (7,687 / 8,968)
9. **Refund rate (refunded GMV / GMV):** Night 2.72% · Day 1.81%
10. **Duplicate rows removed:** 3,702
11. **Raw UTC-stamped rows:** 102,224
12. **Experiment lift (night orders/user):** 0.7467 vs. 0.6501 (+14.85% overall; −0.03% in Week 16)
