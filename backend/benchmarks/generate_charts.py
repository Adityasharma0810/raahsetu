"""Generate SVG charts from benchmark results (no external deps).

Usage: python -m benchmarks.generate_charts <results_json> <output_svg>
Produces: (1) mean energy by dataset x algorithm, (2) mean runtime scaling.
"""

from __future__ import annotations

import json
import statistics
import sys
from collections import defaultdict
from pathlib import Path

ALGO_ORDER = ["qisa_full", "no_tunneling", "no_replicas", "no_cloud", "plain_sa", "greedy"]
ALGO_LABELS = {
    "qisa_full": "QISA (full)",
    "no_tunneling": "no tunneling",
    "no_replicas": "no replicas",
    "no_cloud": "no cloud",
    "plain_sa": "plain SA",
    "greedy": "greedy",
}
SIZES = ["small", "medium", "large", "stress"]

WIDTH = 960
ROW_H = 34
MARGIN = 260


def esc(text: str) -> str:
    return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def grouped_bars(values: dict, title: str, unit: str, colors: dict) -> list[str]:
    parts = [f'<text x="20" y="26" font-size="16" font-weight="bold">{esc(title)}</text>']
    datasets = [s for s in SIZES if s in values]
    max_value = max(
        (statistics.mean(v) for groups in values.values() for v in groups.values()), default=1.0
    )
    max_value = max_value if max_value > 0 else 1.0
    y = 50
    for dataset in datasets:
        parts.append(f'<text x="20" y="{y + 12}" font-size="13" font-weight="bold">{esc(dataset)}</text>')
        y += ROW_H
        for algorithm in ALGO_ORDER:
            if algorithm not in values[dataset]:
                continue
            mean_value = statistics.mean(values[dataset][algorithm])
            bar_w = max(2, int((mean_value / max_value) * 620))
            label = f"{mean_value:,.2f}"
            parts.append(
                f'<rect x="{MARGIN}" y="{y}" width="{bar_w}" height="20" fill="{colors[algorithm]}" rx="3"/>'
            )
            parts.append(
                f'<text x="{MARGIN + bar_w + 6}" y="{y + 15}" font-size="11">{label} {esc(unit)}</text>'
            )
            parts.append(
                f'<text x="{MARGIN - 8}" y="{y + 15}" font-size="11" text-anchor="end">{esc(ALGO_LABELS[algorithm])}</text>'
            )
            y += ROW_H - 8
        y += 8
    return parts


def main() -> None:
    results_path = Path(sys.argv[1])
    output_path = Path(sys.argv[2])
    data = json.loads(results_path.read_text(encoding="utf-8"))
    rows = data["results"]

    energy = defaultdict(lambda: defaultdict(list))
    runtime = defaultdict(lambda: defaultdict(list))
    unassigned = defaultdict(lambda: defaultdict(list))
    for row in rows:
        energy[row["dataset"]][row["algorithm"]].append(row["energy"])
        runtime[row["dataset"]][row["algorithm"]].append(row["runtime_seconds"])
        unassigned[row["dataset"]][row["algorithm"]].append(row["unassigned_count"])

    colors = {
        "qisa_full": "#2563eb", "no_tunneling": "#7c3aed", "no_replicas": "#0d9488",
        "no_cloud": "#d97706", "plain_sa": "#6b7280", "greedy": "#111827",
    }
    height = 60 + sum((len(ALGO_ORDER) + 2) * (ROW_H - 8) + 40 for _ in SIZES)
    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH}" height="{height}" '
        'font-family="Segoe UI, Arial, sans-serif">',
        f'<rect width="{WIDTH}" height="{height}" fill="#ffffff"/>',
    ]
    parts += grouped_bars(energy, "Mean objective energy (lower is better)", "energy", colors)
    parts += grouped_bars(runtime, "Mean runtime (CPU, seconds)", "s", colors)
    parts += grouped_bars(unassigned, "Mean unassigned shipments (lower is better)", "", colors)
    parts.append("</svg>")
    output_path.write_text("\n".join(parts), encoding="utf-8")
    print(f"wrote {output_path}")


if __name__ == "__main__":
    main()
