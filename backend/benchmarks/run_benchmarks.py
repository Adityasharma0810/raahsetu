"""Benchmark runner: QISA vs plain-SA vs greedy, ablations, multi-seed scaling.

Writes machine-readable results to benchmarks/results/*.json and *.csv.
Reproducibility: fixed seeds, DeterministicTestProvider, iteration budgets
recorded per dataset size. All runs happen on CPU.

Usage (from backend/):
    python -m benchmarks.run_benchmarks --sizes small medium --seeds 42 7
    python -m benchmarks.run_benchmarks --all
"""

from __future__ import annotations

import argparse
import csv
import json
import math
import statistics
import sys
import time
from dataclasses import asdict
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.optimization.baseline import run_greedy_baseline  # noqa: E402
from app.optimization.configuration import AnnealingConfig, EngineConfig  # noqa: E402
from app.optimization.constraints import ConstraintChecker  # noqa: E402
from app.optimization.cost_allocator import CostAllocator  # noqa: E402
from app.optimization.data_models import Problem  # noqa: E402
from app.optimization.distance_matrix import DeterministicTestProvider  # noqa: E402
from app.optimization.input_validation import parse_problem  # noqa: E402
from app.optimization.route_optimizer import RouteOptimizer  # noqa: E402
from app.optimization.simulated_annealing import quantum_inspired_anneal  # noqa: E402
from benchmarks.datasets import generate_dataset  # noqa: E402

RESULTS_DIR = Path(__file__).resolve().parent / "results"

# Iteration budgets per dataset size (tuned for wall-clock sanity; recorded
# in every result so runs are reproducible).
ITERATION_BUDGETS = {"small": 600, "medium": 1200, "large": 400, "stress": 300}
TIME_LIMITS = {"small": 30.0, "medium": 60.0, "large": 60.0, "stress": 60.0}

ABLATION_CONFIGS = {
    "qisa_full": {"replicas": 4, "gamma_initial": 20.0, "candidate_cloud_size": 3},
    "no_tunneling": {"replicas": 4, "gamma_initial": 0.0, "candidate_cloud_size": 3},
    "no_replicas": {"replicas": 1, "gamma_initial": 20.0, "candidate_cloud_size": 3},
    "no_cloud": {"replicas": 4, "gamma_initial": 20.0, "candidate_cloud_size": 1},
    "plain_sa": {"replicas": 1, "gamma_initial": 0.0, "candidate_cloud_size": 1},
}


def build_config(seed: int, size: str, overrides: dict) -> EngineConfig:
    base = dict(
        seed=seed,
        initial_temperature=100.0,
        final_temperature=0.05,
        cooling_rate=0.97,
        iterations_per_temperature=20,
        max_iterations=ITERATION_BUDGETS[size],
        max_runtime_seconds=TIME_LIMITS[size],
        replicas=4,
        gamma_initial=20.0,
        gamma_final=0.05,
        gamma_cooling_rate=0.97,
        tunneling_move_probability=0.15,
        candidate_cloud_size=3,
    )
    base.update(overrides)
    if base["gamma_initial"] == 0.0:
        base["gamma_final"] = 0.0  # tunneling fully disabled, schedule stays valid
    return EngineConfig(annealing=AnnealingConfig(**base))


def evaluate_solution(problem: Problem, solution, provider) -> dict:
    """Common metrics for all algorithms: identical measurement, no favors."""
    checker = ConstraintChecker(problem, distance_provider=provider)
    validation = checker.check_solution(solution)
    plans = RouteOptimizer(problem, checker=checker, distance_provider=provider).optimize_solution(
        solution
    )
    allocator = CostAllocator(distance_provider=provider)
    total_cost = 0.0
    for vehicle_id, plan in plans.items():
        vehicle = problem.vehicle_map[vehicle_id]
        allocation = allocator.allocate_for_plan(plan, problem, vehicle_type=vehicle.vehicle_type)
        total_cost += float(allocation.trip_cost)
    assigned = solution.assigned_shipment_ids()
    from app.optimization.objective import ObjectiveFunction

    breakdown = ObjectiveFunction(problem, distance_provider=provider).evaluate(solution)
    raw = breakdown.raw_map()
    return {
        "energy": round(breakdown.total_energy, 6),
        "total_distance_km": round(raw["distance_km"], 3),
        "vehicles_used": int(raw["vehicle_count"]),
        "capacity_utilization": round(1.0 - raw["underutilization"], 6) if raw["vehicle_count"] else 0.0,
        "empty_return_km": round(raw["empty_return_km"], 3),
        "unassigned_count": int(raw["unassigned_count"]),
        "feasible": validation.is_feasible,
        "avg_cost_per_assigned_shipment": round(
            total_cost / len(assigned), 2
        )
        if assigned
        else 0.0,
    }


def run_one(dataset, algorithm: str, seed: int, size: str) -> dict:
    # ONE provider shared by optimization, routing and evaluation: mixed
    # geometry would make deadline feasibility inconsistent between stages.
    provider = DeterministicTestProvider()
    problem = parse_problem(dataset.payload())
    checker = ConstraintChecker(problem, distance_provider=provider)
    started = time.perf_counter()
    if algorithm == "greedy":
        result = run_greedy_baseline(problem, checker=checker)
        solution = result.solution
        meta = {"vehicles_used_greedy": result.vehicles_used}
    else:
        config = build_config(seed, size, ABLATION_CONFIGS[algorithm])
        qisa = quantum_inspired_anneal(problem, config=config, checker=checker)
        solution = qisa.best_solution
        meta = {
            "iterations": qisa.stats.iterations,
            "accepted_moves": qisa.stats.accepted_moves,
            "tunneling_steps": qisa.stats.tunneling_steps,
            "coupling_attempts": qisa.stats.coupling_attempts,
            "candidates_sampled": qisa.stats.candidates_sampled,
            "status": qisa.status,
        }
    runtime = time.perf_counter() - started
    metrics = evaluate_solution(problem, solution, provider)
    return {"dataset": dataset.config.name, "algorithm": algorithm, "seed": seed,
            "runtime_seconds": round(runtime, 4), **meta, **metrics}


def stats(values: list[float]) -> dict:
    if not values:
        return {}
    return {
        "mean": round(statistics.mean(values), 6),
        "median": round(statistics.median(values), 6),
        "min": round(min(values), 6),
        "max": round(max(values), 6),
        "stdev": round(statistics.stdev(values), 6) if len(values) > 1 else 0.0,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sizes", nargs="+", default=["small", "medium"], choices=list(ITERATION_BUDGETS))
    parser.add_argument("--seeds", nargs="+", type=int, default=[42, 7, 123])
    parser.add_argument("--all", action="store_true", help="all sizes")
    args = parser.parse_args()
    sizes = list(ITERATION_BUDGETS) if args.all else args.sizes

    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    rows: list[dict] = []
    dataset_manifests = []

    for size in sizes:
        dataset = generate_dataset(
            size,
            {"small": (10, 3), "medium": (25, 5), "large": (50, 10), "stress": (100, 20)}[size][0],
            {"small": (10, 3), "medium": (25, 5), "large": (50, 10), "stress": (100, 20)}[size][1],
            seed=42,
        )
        dataset_manifests.append(asdict(dataset.config))
        n_infeasible = sum(1 for s in dataset.shipments if s.get("_infeasible_by_design"))
        n_unavailable = sum(1 for v in dataset.vehicles if v["status"] == "unavailable")
        print(
            f"[{size}] shipments={dataset.config.n_shipments} vehicles={dataset.config.n_vehicles} "
            f"infeasible_by_design={n_infeasible} unavailable_vehicles={n_unavailable}",
            flush=True,
        )
        for algorithm in list(ABLATION_CONFIGS) + ["greedy"]:
            for seed in args.seeds:
                row = run_one(dataset, algorithm, seed, size)
                rows.append(row)
                print(
                    f"  {algorithm:14s} seed={seed:<4d} energy={row['energy']:>10.3f} "
                    f"dist={row['total_distance_km']:>9.1f}km vehicles={row['vehicles_used']} "
                    f"unassigned={row['unassigned_count']} feasible={row['feasible']} "
                    f"t={row['runtime_seconds']:.2f}s",
                    flush=True,
                )

    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    json_path = RESULTS_DIR / f"benchmark_results_{stamp}.json"
    csv_path = RESULTS_DIR / f"benchmark_results_{stamp}.csv"
    summary = {
        "generated_at": stamp,
        "environment": {
            "python": sys.version.split()[0],
            "platform": sys.platform,
        },
        "iteration_budgets": ITERATION_BUDGETS,
        "time_limits_seconds": TIME_LIMITS,
        "datasets": dataset_manifests,
        "ablation_configs": ABLATION_CONFIGS,
        "results": rows,
    }
    json_path.write_text(json.dumps(summary, indent=2), encoding="utf-8")

    fieldnames = sorted({key for row in rows for key in row})
    with csv_path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows(rows)

    # Aggregated stats per (dataset, algorithm).
    agg = {}
    for row in rows:
        key = (row["dataset"], row["algorithm"])
        agg.setdefault(key, {"energies": [], "runtimes": [], "feasible": 0, "n": 0})
        agg[key]["energies"].append(row["energy"])
        agg[key]["runtimes"].append(row["runtime_seconds"])
        agg[key]["feasible"] += 1 if row["feasible"] else 0
        agg[key]["n"] += 1
    summary_stats = {
        f"{dataset}/{algorithm}": {
            "energy": stats(v["energies"]),
            "runtime_seconds": stats(v["runtimes"]),
            "feasible_runs": v["feasible"],
            "runs": v["n"],
        }
        for (dataset, algorithm), v in sorted(agg.items())
    }
    stats_path = RESULTS_DIR / f"benchmark_summary_{stamp}.json"
    stats_path.write_text(json.dumps(summary_stats, indent=2), encoding="utf-8")
    print(f"\nwrote {json_path}\nwrote {csv_path}\nwrote {stats_path}")


if __name__ == "__main__":
    main()
