#!/usr/bin/env python3

from __future__ import annotations

import argparse
import csv
import json
import os
import platform
import re
import subprocess
import sys
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

NODES_FILE = Path(".himeno/nodes.json")
RESULTS_DIR = Path("results/runs")
HISTORY_FILE = Path("results/history.tsv")
CHAMPIONS_FILE = Path("results/champions.md")
PROGRESS_FILE = Path("progress.md")
PROGRAM_FILE = Path("program.md")
BENCHMARK_SPEC_FILE = Path("benchmark_spec.md")
FAMILIES_DIR = Path("families")
NODES_DIR = Path("nodes")
PROFILE_PRIORITY = ["champion", "gate", "iterate", "smoke"]
INT_PATTERN = re.compile(r"^-?\d+$")
FLOAT_PATTERN = re.compile(r"^-?(?:\d+\.\d*|\d*\.\d+|\d+)(?:[eE][+-]?\d+)?$")
HISTORY_FIELDS = [
    "recorded_at",
    "profile",
    "node_id",
    "title",
    "family_slug",
    "path",
    "kind",
    "status",
    "branch",
    "commit",
    "dirty",
    "backend",
    "size",
    "target_seconds",
    "loop_count",
    "mflops",
    "elapsed_seconds",
    "cpu_mflops",
    "cpu_seconds",
    "gpu_mflops",
    "gpu_seconds",
    "gosa",
    "validation",
    "max_abs_diff",
    "cpu_brand",
    "machine",
    "hypothesis",
    "note",
    "result_json",
]


def run_cmd(
    cmd: list[str], cwd: Path | None = None, check: bool = True
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        text=True,
        capture_output=True,
        check=check,
    )


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


def lab_root() -> Path:
    common_git_dir = run_cmd(
        ["git", "rev-parse", "--path-format=absolute", "--git-common-dir"]
    ).stdout.strip()
    return Path(common_git_dir).resolve().parent


def load_nodes(root: Path) -> dict[str, Any]:
    path = root / NODES_FILE
    return json.loads(path.read_text())


def save_nodes(root: Path, data: dict[str, Any]) -> None:
    path = root / NODES_FILE
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2) + "\n")


def nodes_by_id(data: dict[str, Any]) -> dict[str, dict[str, Any]]:
    return {node["id"]: node for node in data["nodes"]}


def find_node(data: dict[str, Any], node_id: str) -> dict[str, Any]:
    mapping = nodes_by_id(data)
    if node_id not in mapping:
        raise SystemExit(f"Unknown node: {node_id}")
    return mapping[node_id]


def resolve_node_worktree(root: Path, node: dict[str, Any]) -> Path:
    return (root / node["worktree"]).resolve()


def git_dirty(cwd: Path) -> bool:
    return bool(run_cmd(["git", "status", "--porcelain"], cwd=cwd).stdout.strip())


def git_branch(cwd: Path) -> str:
    result = run_cmd(
        ["git", "symbolic-ref", "--quiet", "--short", "HEAD"], cwd=cwd, check=False
    )
    if result.returncode == 0:
        return result.stdout.strip()

    result = run_cmd(["git", "rev-parse", "--short", "HEAD"], cwd=cwd, check=False)
    if result.returncode == 0:
        return f"detached@{result.stdout.strip()}"

    return "UNBORN"


def git_commit(cwd: Path) -> str:
    result = run_cmd(["git", "rev-parse", "HEAD"], cwd=cwd, check=False)
    if result.returncode == 0:
        return result.stdout.strip()
    return "UNBORN"


def git_ref_exists(cwd: Path, ref: str) -> bool:
    result = run_cmd(["git", "show-ref", "--verify", "--quiet", ref], cwd=cwd, check=False)
    return result.returncode == 0


def relative_path(from_root: Path, target: Path) -> str:
    return os.path.relpath(target, from_root)


def default_worktree_path(root: Path, node_id: str) -> Path:
    return root.parent / f"{root.name}-worktrees" / node_id


def sanitize_slug(raw: str) -> str:
    sanitized = re.sub(r"[^a-z0-9]+", "-", raw.strip().lower()).strip("-")
    if not sanitized:
        raise SystemExit("Value must contain at least one alphanumeric character.")
    return sanitized


def sanitize_code(raw: str) -> str:
    sanitized = re.sub(r"[^a-z0-9]+", "", raw.strip().lower())
    if not sanitized:
        raise SystemExit("Family code must contain at least one alphanumeric character.")
    return sanitized


def sanitize_suffix(raw: str) -> str:
    sanitized = re.sub(r"[^A-Za-z0-9]+", "", raw.strip())
    if not sanitized:
        raise SystemExit("Suffix must contain at least one alphanumeric character.")
    return sanitized.lower()


def family_root(node: dict[str, Any], mapping: dict[str, dict[str, Any]]) -> dict[str, Any]:
    current = node
    while current["kind"] not in ("family", "baseline"):
        parent_id = current["parent"]
        current = mapping[parent_id]
    return current


def node_depth(node: dict[str, Any], mapping: dict[str, dict[str, Any]]) -> int:
    depth = 0
    current = node
    while current["parent"] is not None:
        depth += 1
        current = mapping[current["parent"]]
    return depth


def profile_rank(profile: str) -> int:
    try:
        return PROFILE_PRIORITY.index(profile)
    except ValueError:
        return len(PROFILE_PRIORITY)


def sysctl_value(name: str) -> str | None:
    result = run_cmd(["sysctl", "-n", name], check=False)
    if result.returncode != 0:
        return None
    return result.stdout.strip()


def machine_info() -> dict[str, Any]:
    return {
        "hostname": platform.node(),
        "system": platform.system(),
        "release": platform.release(),
        "machine": platform.machine(),
        "processor": platform.processor(),
        "cpu_brand": sysctl_value("machdep.cpu.brand_string"),
        "logical_cpu_count": os.cpu_count(),
        "physical_cpu_count": sysctl_value("hw.physicalcpu"),
        "memory_bytes": sysctl_value("hw.memsize"),
    }


def ensure_header(path: Path, fields: list[str]) -> None:
    if path.exists():
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields, delimiter="\t")
        writer.writeheader()


def load_history(root: Path) -> list[dict[str, str]]:
    path = root / HISTORY_FILE
    if not path.exists():
        return []
    with path.open(newline="") as handle:
        reader = csv.DictReader(handle, delimiter="\t")
        return [{field: row.get(field, "") for field in HISTORY_FIELDS} for row in reader]


def append_history_row(root: Path, row: dict[str, str]) -> None:
    path = root / HISTORY_FILE
    ensure_header(path, HISTORY_FIELDS)
    with path.open("a", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=HISTORY_FIELDS, delimiter="\t")
        writer.writerow(row)


def parse_result_value(raw: str) -> Any:
    if raw in ("PASS", "FAIL"):
        return raw
    if INT_PATTERN.fullmatch(raw):
        try:
            return int(raw)
        except ValueError:
            return raw
    if FLOAT_PATTERN.fullmatch(raw):
        try:
            return float(raw)
        except ValueError:
            return raw
    return raw


def parse_result_line(output: str) -> dict[str, Any]:
    result_lines = [line.strip() for line in output.splitlines() if line.strip().startswith("RESULT ")]
    if not result_lines:
        raise SystemExit("Failed to parse benchmark output.")

    parsed: dict[str, Any] = {}
    for token in result_lines[-1][len("RESULT "):].split():
        if "=" not in token:
            continue
        key, value = token.split("=", 1)
        parsed[key] = parse_result_value(value)

    for line in output.splitlines():
        stripped = line.strip()
        if stripped.startswith("Validation : "):
            validation_value = stripped.split(":", 1)[1].strip().split()[0]
            parsed.setdefault("validation", validation_value)
    return parsed


def to_float(value: Any, default: float = 0.0) -> float:
    if value in ("", None):
        return default
    return float(value)


def to_text(value: Any) -> str:
    if value is None:
        return ""
    return str(value)


def normalize_result_metrics(fields: dict[str, Any]) -> dict[str, Any]:
    backend = to_text(fields.get("backend") or "cpu")
    primary_mflops = fields.get("mflops")
    if primary_mflops is None:
        primary_mflops = fields.get("gpu_mflops", fields.get("cpu_mflops", ""))

    elapsed_seconds = fields.get("elapsed_seconds")
    if elapsed_seconds is None:
        if backend == "metal" and fields.get("gpu_seconds") is not None:
            elapsed_seconds = fields.get("gpu_seconds")
        else:
            elapsed_seconds = fields.get("cpu_seconds", "")

    cpu_mflops = fields.get("cpu_mflops")
    if cpu_mflops is None and backend == "cpu":
        cpu_mflops = primary_mflops

    cpu_seconds = fields.get("cpu_seconds")
    if cpu_seconds is None and backend == "cpu":
        cpu_seconds = elapsed_seconds

    gosa = fields.get("gosa")
    if gosa is None:
        gosa = fields.get("cpu_gosa", "")

    return {
        "backend": backend,
        "mflops": primary_mflops,
        "elapsed_seconds": elapsed_seconds,
        "cpu_mflops": cpu_mflops,
        "cpu_seconds": cpu_seconds,
        "gpu_mflops": fields.get("gpu_mflops", ""),
        "gpu_seconds": fields.get("gpu_seconds", ""),
        "gosa": gosa,
        "validation": fields.get("validation", ""),
        "max_abs_diff": fields.get("max_abs_diff", ""),
    }


def normalized_result_from_saved_result(result: dict[str, Any]) -> dict[str, Any]:
    fields = dict(result.get("result_fields", {}))
    for key in (
        "backend",
        "size",
        "target_seconds",
        "loop_count",
        "mflops",
        "elapsed_seconds",
        "cpu_mflops",
        "cpu_seconds",
        "gpu_mflops",
        "gpu_seconds",
        "gosa",
        "validation",
        "max_abs_diff",
    ):
        if key in result and key not in fields:
            fields[key] = result[key]
    return normalize_result_metrics(fields)


def family_doc_path(node: dict[str, Any]) -> Path:
    return FAMILIES_DIR / f"{node['family_slug']}.md"


def node_doc_path(node: dict[str, Any]) -> Path:
    return NODES_DIR / f"{node['id']}.md"


def default_benchmark_command(node: dict[str, Any]) -> tuple[str, str]:
    if node["family_slug"] in ("metal-layout", "metal-port"):
        return ("metal", "build/himeno_metal")
    return ("baseline", "build/himeno_cpu_baseline")


def render_family_doc(node: dict[str, Any]) -> str:
    return f"""# Family: {node['title']}

- Family slug: `{node['family_slug']}`
- Family code: `{node['family_code']}`
- Root node id: `{node['id']}`
- Root branch: `{node['branch']}`
- Status: `{node['status']}`
- Focus: {node['focus'] or "TBD"}

## Objective

Describe what this strategy family is trying to achieve and why it is distinct from the other families.

## Success Criteria

- Produce a correct Himeno implementation for this direction.
- Beat the direct parent when compared under the same benchmark profile.
- Promote exactly one subtree champion at a time.

## Open Hypotheses

- Hypothesis 1:
- Hypothesis 2:
- Hypothesis 3:

## Risks

- Risk 1:
- Risk 2:

## Notes For Agents

Read [program.md](../program.md) and [benchmark_spec.md](../benchmark_spec.md) before making changes.
Use the node tree and `results/history.tsv` as the authoritative record of what has been tried and accepted.
"""


def render_node_doc(node: dict[str, Any]) -> str:
    path_display = node["path"] if node["path"] else "root"
    return f"""# Node: {node['title']}

- Node id: `{node['id']}`
- Kind: `{node['kind']}`
- Parent: `{node['parent']}`
- Family slug: `{node['family_slug']}`
- Family code: `{node['family_code']}`
- Path: `{path_display}`
- Branch: `{node['branch']}`
- Worktree: `{node['worktree']}`
- Status: `{node['status']}`
- Focus: {node['focus'] or "TBD"}
- Hypothesis: {node['hypothesis'] or "TBD"}

## Goal

State the concrete objective of this node.

## Benchmark Plan

- Compare against parent node first.
- Use the benchmark profiles defined in [benchmark_spec.md](../benchmark_spec.md).
- Record accepted runs in `results/history.tsv`.

## Constraints

- Keep this node scoped to one hypothesis.
- Preserve correctness before claiming speedups.
- Update shared coordinator files only from the main control-plane workflow.

## Notes

- Observation 1:
- Observation 2:

## Next Step

- Next action:
"""


def ensure_family_doc(root: Path, node: dict[str, Any]) -> None:
    path = root / family_doc_path(node)
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists():
        path.write_text(render_family_doc(node))


def ensure_node_doc(root: Path, node: dict[str, Any]) -> None:
    path = root / node_doc_path(node)
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists():
        path.write_text(render_node_doc(node))


def write_champions(root: Path, data: dict[str, Any], history: list[dict[str, str]]) -> None:
    families = [node for node in data["nodes"] if node["kind"] == "family"]
    rows_by_family: dict[str, list[dict[str, str]]] = defaultdict(list)
    for row in history:
        rows_by_family[row["family_slug"]].append(row)

    lines = [
        "# Champions",
        "",
        f"_Generated at {utc_now()} by `python3 tools/himeno_lab.py refresh-progress`._",
        "",
        "## By Family",
        "",
    ]

    for family in sorted(families, key=lambda node: node["family_slug"]):
        rows = rows_by_family.get(family["family_slug"], [])
        if not rows:
            lines.append(f"- `{family['family_slug']}`: no accepted results yet")
            continue
        best = sorted(
            rows,
            key=lambda row: (
                profile_rank(row["profile"]),
                -to_float(row["mflops"]),
                row["recorded_at"],
            ),
        )[0]
        lines.append(
            f"- `{family['family_slug']}`: `{best['node_id']}` "
            f"at `{best['mflops']}` MFLOPS "
            f"(`backend={best['backend'] or 'cpu'}`, `profile={best['profile']}`, `size={best['size']}`)"
        )

    baseline_rows = [row for row in history if row["family_slug"] == "baseline"]
    if baseline_rows:
        best_baseline = sorted(
            baseline_rows,
            key=lambda row: (
                profile_rank(row["profile"]),
                -to_float(row["mflops"]),
                row["recorded_at"],
            ),
        )[0]
        lines.extend(
            [
                "",
                "## Reference Baseline",
                "",
                (
                    f"- `{best_baseline['node_id']}`: `{best_baseline['mflops']}` MFLOPS "
                    f"(`backend={best_baseline['backend'] or 'cpu'}`, `profile={best_baseline['profile']}`, `size={best_baseline['size']}`)"
                ),
            ]
        )

    (root / CHAMPIONS_FILE).write_text("\n".join(lines) + "\n")


def write_progress(root: Path, data: dict[str, Any], history: list[dict[str, str]]) -> None:
    mapping = nodes_by_id(data)
    families = sorted(
        [node for node in data["nodes"] if node["kind"] == "family"],
        key=lambda node: node["family_slug"],
    )
    active_nodes = sorted(
        [node for node in data["nodes"] if node["status"] in ("active", "candidate", "planned")],
        key=lambda node: (node_depth(node, mapping), node["id"]),
    )
    latest_by_node: dict[str, dict[str, str]] = {}
    for row in history:
        current = latest_by_node.get(row["node_id"])
        if current is None or row["recorded_at"] > current["recorded_at"]:
            latest_by_node[row["node_id"]] = row

    lines = [
        "# Progress Dashboard",
        "",
        f"_Generated at {utc_now()} by `python3 tools/himeno_lab.py refresh-progress`._",
        "",
        "## Objective",
        "",
        "Port and optimize the Himeno benchmark on Apple Silicon while preserving a reproducible experiment tree and benchmark ledger.",
        "",
        "## Core References",
        "",
        "- `program.md`",
        "- `benchmark_spec.md`",
        "- `results/history.tsv`",
        "- `results/champions.md`",
        "",
        "## Family Status",
        "",
    ]

    if families:
        for family in families:
            family_rows = [row for row in history if row["family_slug"] == family["family_slug"]]
            if family_rows:
                best = sorted(
                    family_rows,
                    key=lambda row: (
                        profile_rank(row["profile"]),
                        -to_float(row["mflops"]),
                        row["recorded_at"],
                    ),
                )[0]
                summary = (
                    f"best accepted `{best['node_id']}` at `{best['mflops']}` MFLOPS "
                    f"(`backend={best['backend'] or 'cpu'}`, `profile={best['profile']}`, `size={best['size']}`)"
                )
            else:
                summary = "no accepted results yet"
            lines.append(
                f"- `{family['id']}` / `{family['family_slug']}`: `{family['status']}`. {summary}. Focus: {family['focus'] or 'TBD'}"
            )
    else:
        lines.append("- No strategy families have been created yet.")

    lines.extend(["", "## Active Nodes", ""])

    if active_nodes:
        for node in active_nodes:
            latest = latest_by_node.get(node["id"])
            latest_summary = (
                f" Latest accepted: `{latest['mflops']}` MFLOPS (`backend={latest['backend'] or 'cpu'}`, `profile={latest['profile']}`, `size={latest['size']}`)"
                if latest
                else " No accepted results yet."
            )
            lines.append(
                f"- `{node['id']}`: `{node['status']}`. Parent `{node['parent']}`. Hypothesis: {node['hypothesis'] or 'TBD'}.{latest_summary}"
            )
    else:
        lines.append("- No active, candidate, or planned nodes.")

    lines.extend(["", "## Recent Accepted Results", ""])
    if history:
        for row in sorted(history, key=lambda item: item["recorded_at"], reverse=True)[:10]:
            lines.append(
                f"- `{row['recorded_at']}` `{row['node_id']}` `{row['mflops']}` MFLOPS "
                f"(`backend={row['backend'] or 'cpu'}`, `profile={row['profile']}`, `size={row['size']}`, `dirty={row['dirty']}`)"
            )
    else:
        lines.append("- No accepted results have been recorded yet.")

    lines.extend(
        [
            "",
            "## Next Recommended Actions",
            "",
            "- Keep `main` as the control-plane worktree and keep it clean.",
            "- Create or refine one concrete hypothesis per node.",
            "- Record only accepted runs in `results/history.tsv` and refresh this dashboard afterward.",
        ]
    )

    (root / PROGRESS_FILE).write_text("\n".join(lines) + "\n")


def refresh_outputs(root: Path, data: dict[str, Any] | None = None) -> None:
    if data is None:
        data = load_nodes(root)
    history = load_history(root)
    write_champions(root, data, history)
    write_progress(root, data, history)


def command_tree(args: argparse.Namespace) -> int:
    root = lab_root()
    data = load_nodes(root)
    mapping = nodes_by_id(data)
    children: dict[str | None, list[dict[str, Any]]] = defaultdict(list)
    for node in data["nodes"]:
        children[node["parent"]].append(node)
    for node_list in children.values():
        node_list.sort(key=lambda entry: entry["id"])

    def walk(parent_id: str | None, prefix: str) -> None:
        entries = children[parent_id]
        for index, node in enumerate(entries):
            connector = "└── " if index == len(entries) - 1 else "├── "
            path_display = node["path"] if node["path"] else "root"
            print(
                f"{prefix}{connector}{node['id']} "
                f"[{node['kind']}] [status={node['status']}] [path={path_display}]"
            )
            print(
                f"{prefix}{'    ' if index == len(entries) - 1 else '│   '}title: {node['title']}"
            )
            if node.get("hypothesis"):
                print(
                    f"{prefix}{'    ' if index == len(entries) - 1 else '│   '}hypothesis: {node['hypothesis']}"
                )
            next_prefix = prefix + ("    " if index == len(entries) - 1 else "│   ")
            walk(node["id"], next_prefix)

    walk(None, "")
    return 0


def command_family_create(args: argparse.Namespace) -> int:
    root = lab_root()
    data = load_nodes(root)
    baseline = find_node(data, "baseline")
    baseline_worktree = resolve_node_worktree(root, baseline)
    if git_dirty(baseline_worktree) and not args.allow_dirty:
        raise SystemExit(
            "Refusing to branch from a dirty baseline worktree. Commit or pass --allow-dirty."
        )

    slug = sanitize_slug(args.slug)
    code = sanitize_code(args.code)
    node_id = code

    if any(node["id"] == node_id for node in data["nodes"]):
        raise SystemExit(f"Node already exists: {node_id}")
    if any(node["family_slug"] == slug for node in data["nodes"]):
        raise SystemExit(f"Family already exists: {slug}")

    branch = args.branch or f"opt/{slug}/root"
    worktree_path = (
        Path(args.worktree).expanduser().resolve()
        if args.worktree
        else default_worktree_path(root, node_id)
    )

    if git_ref_exists(root, f"refs/heads/{branch}"):
        raise SystemExit(f"Branch already exists: {branch}")
    if worktree_path.exists():
        raise SystemExit(f"Worktree path already exists: {worktree_path}")

    run_cmd(["git", "branch", branch, baseline["branch"]], cwd=root)
    worktree_path.parent.mkdir(parents=True, exist_ok=True)
    run_cmd(["git", "worktree", "add", str(worktree_path), branch], cwd=root)

    node = {
        "id": node_id,
        "title": args.title or slug.replace("-", " ").title(),
        "parent": "baseline",
        "kind": "family",
        "family_slug": slug,
        "family_code": code,
        "path": None,
        "branch": branch,
        "worktree": relative_path(root, worktree_path),
        "status": args.status,
        "focus": args.focus or "",
        "hypothesis": args.hypothesis or f"Explore the {slug} strategy family.",
        "doc": str(node_doc_path({"id": node_id})),
        "created_at": utc_now(),
    }
    data["nodes"].append(node)
    save_nodes(root, data)
    ensure_family_doc(root, node)
    ensure_node_doc(root, node)
    refresh_outputs(root, data)

    print(f"Created family root {node_id}")
    print(f"branch:   {branch}")
    print(f"worktree: {worktree_path}")
    return 0


def command_node_create(args: argparse.Namespace) -> int:
    root = lab_root()
    data = load_nodes(root)
    mapping = nodes_by_id(data)
    parent = find_node(data, args.parent)

    if parent["kind"] == "baseline":
        raise SystemExit("Use family-create to create a top-level strategy family under baseline.")

    parent_worktree = resolve_node_worktree(root, parent)
    if git_dirty(parent_worktree) and not args.allow_dirty:
        raise SystemExit(
            f"Refusing to branch from dirty parent worktree {parent_worktree}. Commit or pass --allow-dirty."
        )

    suffix = sanitize_suffix(args.suffix)
    root_family = family_root(parent, mapping)
    child_path = suffix if parent["kind"] == "family" else f"{parent['path']}.{suffix}"
    node_id = f"{root_family['family_code']}-{child_path.replace('.', '-')}"

    if any(node["id"] == node_id for node in data["nodes"]):
        raise SystemExit(f"Node already exists: {node_id}")

    branch = args.branch or f"opt/{root_family['family_slug']}/node/{child_path.replace('.', '-')}"
    worktree_path = (
        Path(args.worktree).expanduser().resolve()
        if args.worktree
        else default_worktree_path(root, node_id)
    )

    if git_ref_exists(root, f"refs/heads/{branch}"):
        raise SystemExit(f"Branch already exists: {branch}")
    if worktree_path.exists():
        raise SystemExit(f"Worktree path already exists: {worktree_path}")

    run_cmd(["git", "branch", branch, parent["branch"]], cwd=root)
    worktree_path.parent.mkdir(parents=True, exist_ok=True)
    run_cmd(["git", "worktree", "add", str(worktree_path), branch], cwd=root)

    node = {
        "id": node_id,
        "title": args.title or f"{root_family['title']} {child_path}",
        "parent": parent["id"],
        "kind": "experiment",
        "family_slug": root_family["family_slug"],
        "family_code": root_family["family_code"],
        "path": child_path,
        "branch": branch,
        "worktree": relative_path(root, worktree_path),
        "status": args.status,
        "focus": args.focus or "",
        "hypothesis": args.hypothesis or "",
        "doc": str(node_doc_path({"id": node_id})),
        "created_at": utc_now(),
    }
    data["nodes"].append(node)
    save_nodes(root, data)
    ensure_node_doc(root, node)
    refresh_outputs(root, data)

    print(f"Created node {node_id}")
    print(f"path:     {child_path}")
    print(f"branch:   {branch}")
    print(f"worktree: {worktree_path}")
    return 0


def command_node_update(args: argparse.Namespace) -> int:
    root = lab_root()
    data = load_nodes(root)
    node = find_node(data, args.node)

    if args.title:
        node["title"] = args.title
    if args.status:
        node["status"] = args.status
    if args.focus is not None:
        node["focus"] = args.focus
    if args.hypothesis is not None:
        node["hypothesis"] = args.hypothesis

    save_nodes(root, data)
    refresh_outputs(root, data)
    print(f"Updated node {node['id']}")
    return 0


def command_bench_run(args: argparse.Namespace) -> int:
    root = lab_root()
    data = load_nodes(root)
    node = find_node(data, args.node)
    cwd = resolve_node_worktree(root, node)
    default_target, default_binary = default_benchmark_command(node)
    build_target = args.build_target or default_target
    binary = args.binary or default_binary

    run_cmd(["make", build_target], cwd=cwd)

    binary_path = (cwd / binary).resolve()
    env = os.environ.copy()
    env["HIMENO_TARGET_SECONDS"] = str(args.target_seconds)

    process = subprocess.run(
        [str(binary_path), args.size, str(args.target_seconds)],
        cwd=str(cwd),
        text=True,
        capture_output=True,
        check=True,
        env=env,
    )
    print(process.stdout, end="")
    if process.stderr:
        print(process.stderr, file=sys.stderr, end="")

    result_fields = parse_result_line(process.stdout)
    metrics = normalize_result_metrics(result_fields)

    timestamp = datetime.now(timezone.utc)
    result = {
        "recorded_at": timestamp.isoformat(),
        "profile": args.profile,
        "node": node["id"],
        "title": node["title"],
        "kind": node["kind"],
        "family_slug": node["family_slug"],
        "family_code": node["family_code"],
        "path": node["path"],
        "status": node["status"],
        "branch": git_branch(cwd),
        "commit": git_commit(cwd),
        "dirty": git_dirty(cwd),
        "worktree": str(cwd),
        "build_target": build_target,
        "binary": binary,
        "backend": metrics["backend"],
        "size": result_fields.get("size", args.size),
        "target_seconds": result_fields.get("target_seconds", args.target_seconds),
        "loop_count": result_fields.get("loop_count", ""),
        "mflops": metrics["mflops"],
        "elapsed_seconds": metrics["elapsed_seconds"],
        "cpu_mflops": metrics["cpu_mflops"],
        "cpu_seconds": metrics["cpu_seconds"],
        "gpu_mflops": metrics["gpu_mflops"],
        "gpu_seconds": metrics["gpu_seconds"],
        "gosa": metrics["gosa"],
        "validation": metrics["validation"],
        "max_abs_diff": metrics["max_abs_diff"],
        "result_fields": result_fields,
        "focus": node["focus"],
        "hypothesis": node["hypothesis"],
        "machine": machine_info(),
    }

    results_dir = root / RESULTS_DIR
    results_dir.mkdir(parents=True, exist_ok=True)
    result_path = results_dir / (
        f"{timestamp.strftime('%Y%m%dT%H%M%SZ')}-{node['id']}-{args.profile}-{result['size']}.json"
    )
    result_path.write_text(json.dumps(result, indent=2) + "\n")
    print(f"Saved result to {result_path}")
    return 0


def command_history_add(args: argparse.Namespace) -> int:
    root = lab_root()
    data = load_nodes(root)
    history = load_history(root)

    result_path = Path(args.result_json).expanduser().resolve()
    result = json.loads(result_path.read_text())
    node = find_node(data, result["node"])
    metrics = normalized_result_from_saved_result(result)

    canonical_result_path = relative_path(root, result_path)
    if any(row["result_json"] == canonical_result_path for row in history) and not args.force:
        raise SystemExit(f"Result already recorded: {canonical_result_path}")

    machine = result.get("machine", {})
    row = {
        "recorded_at": result["recorded_at"],
        "profile": result.get("profile", args.profile or "unknown"),
        "node_id": result["node"],
        "title": result.get("title", node["title"]),
        "family_slug": result.get("family_slug", node["family_slug"]),
        "path": result.get("path") or "",
        "kind": result.get("kind", node["kind"]),
        "status": node["status"],
        "branch": result.get("branch", ""),
        "commit": result.get("commit", ""),
        "dirty": str(result.get("dirty", "")),
        "backend": metrics["backend"],
        "size": str(result.get("size", "")),
        "target_seconds": str(result.get("target_seconds", "")),
        "loop_count": str(result.get("loop_count", "")),
        "mflops": to_text(metrics["mflops"]),
        "elapsed_seconds": to_text(metrics["elapsed_seconds"]),
        "cpu_mflops": to_text(metrics["cpu_mflops"]),
        "cpu_seconds": to_text(metrics["cpu_seconds"]),
        "gpu_mflops": to_text(metrics["gpu_mflops"]),
        "gpu_seconds": to_text(metrics["gpu_seconds"]),
        "gosa": to_text(metrics["gosa"]),
        "validation": to_text(metrics["validation"]),
        "max_abs_diff": to_text(metrics["max_abs_diff"]),
        "cpu_brand": str(machine.get("cpu_brand", "")),
        "machine": str(machine.get("hostname", "")),
        "hypothesis": result.get("hypothesis", node["hypothesis"]),
        "note": args.note,
        "result_json": canonical_result_path,
    }

    append_history_row(root, row)
    if args.refresh:
        refresh_outputs(root, data)

    print(f"Recorded accepted result for {row['node_id']}")
    return 0


def command_compare(args: argparse.Namespace) -> int:
    lhs = json.loads(Path(args.left).read_text())
    rhs = json.loads(Path(args.right).read_text())
    lhs_metrics = normalized_result_from_saved_result(lhs)
    rhs_metrics = normalized_result_from_saved_result(rhs)

    speedup = to_float(rhs_metrics["mflops"]) / to_float(lhs_metrics["mflops"])
    delta_percent = (speedup - 1.0) * 100.0
    elapsed_ratio = to_float(rhs_metrics["elapsed_seconds"]) / to_float(lhs_metrics["elapsed_seconds"])

    print(f"left : {args.left}")
    print(f"right: {args.right}")
    print(f"backend: {lhs_metrics['backend']} -> {rhs_metrics['backend']}")
    print(f"size : {lhs.get('size')} -> {rhs.get('size')}")
    print(f"mflops: {to_float(lhs_metrics['mflops']):.6f} -> {to_float(rhs_metrics['mflops']):.6f}")
    print(f"delta : {delta_percent:+.2f}%")
    print(f"secs  : {to_float(lhs_metrics['elapsed_seconds']):.6f} -> {to_float(rhs_metrics['elapsed_seconds']):.6f}")
    print(f"ratio : {elapsed_ratio:.4f}x")
    return 0


def command_refresh_progress(args: argparse.Namespace) -> int:
    root = lab_root()
    data = load_nodes(root)
    refresh_outputs(root, data)
    print(f"Refreshed {PROGRESS_FILE} and {CHAMPIONS_FILE}")
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Manage Himeno optimization families, nodes, and benchmark history."
    )
    subparsers = parser.add_subparsers(dest="command", required=True)

    tree_parser = subparsers.add_parser("tree", help="Print the optimization tree.")
    tree_parser.set_defaults(func=command_tree)

    family_parser = subparsers.add_parser("family-create", help="Create a top-level strategy family.")
    family_parser.add_argument("slug", help="Family slug, for example metal-port.")
    family_parser.add_argument("code", help="Short stable family code, for example mp.")
    family_parser.add_argument("--title", default="", help="Human-readable family title.")
    family_parser.add_argument("--focus", default="", help="Short description of the family focus.")
    family_parser.add_argument("--hypothesis", default="", help="Initial hypothesis for the family root.")
    family_parser.add_argument(
        "--status",
        default="planned",
        choices=["planned", "active", "candidate", "champion", "dead-end", "reference"],
        help="Initial family status.",
    )
    family_parser.add_argument("--branch", default="", help="Branch name. Defaults to opt/<slug>/root.")
    family_parser.add_argument("--worktree", default="", help="Worktree path. Defaults to ../<repo>-worktrees/<code>.")
    family_parser.add_argument("--allow-dirty", action="store_true", help="Allow branching from a dirty baseline worktree.")
    family_parser.set_defaults(func=command_family_create)

    node_create_parser = subparsers.add_parser("node-create", help="Create a descendant experiment node.")
    node_create_parser.add_argument("--parent", required=True, help="Parent node id.")
    node_create_parser.add_argument("--suffix", required=True, help="Child suffix to append to the parent path.")
    node_create_parser.add_argument("--title", default="", help="Human-readable node title.")
    node_create_parser.add_argument("--focus", default="", help="Short description of the node focus.")
    node_create_parser.add_argument("--hypothesis", default="", help="Concrete node hypothesis.")
    node_create_parser.add_argument(
        "--status",
        default="active",
        choices=["planned", "active", "candidate", "champion", "dead-end", "reference"],
        help="Initial node status.",
    )
    node_create_parser.add_argument("--branch", default="", help="Branch name. Defaults to opt/<family>/node/<path-with-dashes>.")
    node_create_parser.add_argument("--worktree", default="", help="Worktree path. Defaults to ../<repo>-worktrees/<node-id>.")
    node_create_parser.add_argument("--allow-dirty", action="store_true", help="Allow branching from a dirty parent worktree.")
    node_create_parser.set_defaults(func=command_node_create)

    node_update_parser = subparsers.add_parser("node-update", help="Update node metadata.")
    node_update_parser.add_argument("--node", required=True, help="Node id to update.")
    node_update_parser.add_argument("--title", default="", help="Updated title.")
    node_update_parser.add_argument(
        "--status",
        default="",
        choices=["", "planned", "active", "candidate", "champion", "dead-end", "reference"],
        help="Updated status.",
    )
    node_update_parser.add_argument("--focus", default=None, help="Updated focus string.")
    node_update_parser.add_argument("--hypothesis", default=None, help="Updated hypothesis string.")
    node_update_parser.set_defaults(func=command_node_update)

    bench_run_parser = subparsers.add_parser("bench-run", help="Build and run a benchmark for a node.")
    bench_run_parser.add_argument("--node", default="baseline", help="Node id to build and run.")
    bench_run_parser.add_argument(
        "--profile",
        default="smoke",
        help="Benchmark profile label, for example smoke, iterate, gate, or champion.",
    )
    bench_run_parser.add_argument("--size", default="XS", help="Benchmark size: XS, S, M, L, or XL.")
    bench_run_parser.add_argument("--target-seconds", type=float, default=1.0, help="Target measurement duration.")
    bench_run_parser.add_argument(
        "--build-target",
        default="",
        help="Make target to build. Defaults to a node-aware target (`metal` for Metal families, `baseline` otherwise).",
    )
    bench_run_parser.add_argument(
        "--binary",
        default="",
        help="Binary path relative to the node worktree. Defaults to a node-aware binary (`build/himeno_metal` for Metal families, `build/himeno_cpu_baseline` otherwise).",
    )
    bench_run_parser.set_defaults(func=command_bench_run)

    history_add_parser = subparsers.add_parser("history-add", help="Append an accepted result JSON to results/history.tsv.")
    history_add_parser.add_argument("result_json", help="Path to a raw result JSON file.")
    history_add_parser.add_argument("--note", default="", help="Short note describing why the run was accepted.")
    history_add_parser.add_argument("--profile", default="", help="Optional fallback profile label if missing from the result.")
    history_add_parser.add_argument("--force", action="store_true", help="Allow duplicate result_json entries.")
    history_add_parser.add_argument("--refresh", action="store_true", default=True, help="Refresh progress and champions after appending history.")
    history_add_parser.set_defaults(func=command_history_add)

    compare_parser = subparsers.add_parser("compare", help="Compare two result JSON files.")
    compare_parser.add_argument("left", help="Left-hand result JSON path.")
    compare_parser.add_argument("right", help="Right-hand result JSON path.")
    compare_parser.set_defaults(func=command_compare)

    refresh_parser = subparsers.add_parser("refresh-progress", help="Regenerate progress.md and results/champions.md.")
    refresh_parser.set_defaults(func=command_refresh_progress)

    return parser


def main() -> int:
    parser = build_parser()
    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
