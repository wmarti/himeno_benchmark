#!/usr/bin/env python3

from __future__ import annotations

import argparse
import json
import os
import platform
import re
import subprocess
import sys
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

NODES_FILE = Path(".himeno/nodes.json")
RESULTS_DIR = Path("results/runs")
RESULT_PATTERN = re.compile(
    r"RESULT size=(?P<size>\S+) target_seconds=(?P<target_seconds>[0-9.eE+-]+) "
    r"loop_count=(?P<loop_count>\d+) mflops=(?P<mflops>[0-9.eE+-]+) "
    r"cpu_seconds=(?P<cpu_seconds>[0-9.eE+-]+) gosa=(?P<gosa>[0-9.eE+-]+)"
)


def run_cmd(cmd: list[str], cwd: Path | None = None, check: bool = True) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        text=True,
        capture_output=True,
        check=check,
    )


def lab_root() -> Path:
    common_git_dir = run_cmd(
        ["git", "rev-parse", "--path-format=absolute", "--git-common-dir"]
    ).stdout.strip()
    return Path(common_git_dir).resolve().parent


def current_worktree_root() -> Path:
    return Path(
        run_cmd(["git", "rev-parse", "--show-toplevel"]).stdout.strip()
    ).resolve()


def load_nodes(root: Path) -> dict:
    path = root / NODES_FILE
    return json.loads(path.read_text())


def save_nodes(root: Path, data: dict) -> None:
    path = root / NODES_FILE
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2) + "\n")


def find_node(data: dict, node_id: str) -> dict:
    for node in data["nodes"]:
        if node["id"] == node_id:
            return node
    raise SystemExit(f"Unknown node: {node_id}")


def resolve_node_worktree(root: Path, node: dict) -> Path:
    return (root / node["worktree"]).resolve()


def sanitize_node_id(raw: str) -> str:
    sanitized = re.sub(r"[^a-z0-9]+", "-", raw.strip().lower()).strip("-")
    if not sanitized:
      raise SystemExit("Node name must contain at least one alphanumeric character.")
    return sanitized


def relative_path(from_root: Path, target: Path) -> str:
    return os.path.relpath(target, from_root)


def git_dirty(cwd: Path) -> bool:
    return bool(run_cmd(["git", "status", "--porcelain"], cwd=cwd).stdout.strip())


def git_branch(cwd: Path) -> str:
    result = run_cmd(["git", "symbolic-ref", "--quiet", "--short", "HEAD"], cwd=cwd, check=False)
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


def default_worktree_path(root: Path, node_id: str) -> Path:
    return root.parent / f"{root.name}-worktrees" / node_id


def sysctl_value(name: str) -> str | None:
    result = run_cmd(["sysctl", "-n", name], check=False)
    if result.returncode != 0:
        return None
    return result.stdout.strip()


def machine_info() -> dict:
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


def command_tree(args: argparse.Namespace) -> int:
    root = lab_root()
    data = load_nodes(root)
    children: dict[str | None, list[dict]] = defaultdict(list)
    for node in data["nodes"]:
        children[node["parent"]].append(node)
    for node_list in children.values():
        node_list.sort(key=lambda entry: entry["id"])

    def walk(parent_id: str | None, prefix: str) -> None:
        entries = children[parent_id]
        for index, node in enumerate(entries):
            connector = "└── " if index == len(entries) - 1 else "├── "
            print(
                f"{prefix}{connector}{node['id']} "
                f"[branch={node['branch']}] [worktree={node['worktree']}]"
            )
            if node.get("focus"):
                print(f"{prefix}{'    ' if index == len(entries) - 1 else '│   '}focus: {node['focus']}")
            next_prefix = prefix + ("    " if index == len(entries) - 1 else "│   ")
            walk(node["id"], next_prefix)

    walk(None, "")
    return 0


def command_node_create(args: argparse.Namespace) -> int:
    root = lab_root()
    data = load_nodes(root)

    if git_dirty(root) and not args.allow_dirty:
        raise SystemExit("Refusing to create a node from a dirty worktree. Commit or stash first, or pass --allow-dirty.")

    node_id = sanitize_node_id(args.name)
    if any(node["id"] == node_id for node in data["nodes"]):
        raise SystemExit(f"Node already exists: {node_id}")

    parent = find_node(data, args.parent)
    branch = args.branch or f"opt/{node_id}"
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

    data["nodes"].append(
        {
            "id": node_id,
            "title": args.title or node_id,
            "parent": parent["id"],
            "branch": branch,
            "worktree": relative_path(root, worktree_path),
            "focus": args.focus or "",
            "created_at": datetime.now(timezone.utc).isoformat(),
        }
    )
    save_nodes(root, data)

    print(f"Created node {node_id}")
    print(f"branch:   {branch}")
    print(f"worktree: {worktree_path}")
    return 0


def command_bench_run(args: argparse.Namespace) -> int:
    root = lab_root()
    data = load_nodes(root)
    node = find_node(data, args.node)
    cwd = resolve_node_worktree(root, node)

    run_cmd(["make", args.build_target], cwd=cwd)

    binary_path = (cwd / args.binary).resolve()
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

    match = RESULT_PATTERN.search(process.stdout)
    if not match:
        raise SystemExit("Failed to parse benchmark output.")

    timestamp = datetime.now(timezone.utc)
    result = {
        "recorded_at": timestamp.isoformat(),
        "node": node["id"],
        "title": node["title"],
        "branch": git_branch(cwd),
        "commit": git_commit(cwd),
        "dirty": git_dirty(cwd),
        "worktree": str(cwd),
        "build_target": args.build_target,
        "binary": args.binary,
        "size": match.group("size"),
        "target_seconds": float(match.group("target_seconds")),
        "loop_count": int(match.group("loop_count")),
        "mflops": float(match.group("mflops")),
        "cpu_seconds": float(match.group("cpu_seconds")),
        "gosa": float(match.group("gosa")),
        "machine": machine_info(),
    }

    results_dir = root / RESULTS_DIR
    results_dir.mkdir(parents=True, exist_ok=True)
    result_path = results_dir / (
        f"{timestamp.strftime('%Y%m%dT%H%M%SZ')}-{node['id']}-{result['size']}.json"
    )
    result_path.write_text(json.dumps(result, indent=2) + "\n")
    print(f"Saved result to {result_path}")
    return 0


def command_compare(args: argparse.Namespace) -> int:
    lhs = json.loads(Path(args.left).read_text())
    rhs = json.loads(Path(args.right).read_text())

    speedup = rhs["mflops"] / lhs["mflops"]
    delta_percent = (speedup - 1.0) * 100.0
    cpu_ratio = rhs["cpu_seconds"] / lhs["cpu_seconds"]

    print(f"left : {args.left}")
    print(f"right: {args.right}")
    print(f"size : {lhs['size']} -> {rhs['size']}")
    print(f"mflops: {lhs['mflops']:.6f} -> {rhs['mflops']:.6f}")
    print(f"delta : {delta_percent:+.2f}%")
    print(f"cpu   : {lhs['cpu_seconds']:.6f} -> {rhs['cpu_seconds']:.6f}")
    print(f"ratio : {cpu_ratio:.4f}x")
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Manage Himeno optimization nodes and results.")
    subparsers = parser.add_subparsers(dest="command", required=True)

    tree_parser = subparsers.add_parser("tree", help="Print the optimization tree.")
    tree_parser.set_defaults(func=command_tree)

    node_create_parser = subparsers.add_parser("node-create", help="Create a new optimization node.")
    node_create_parser.add_argument("name", help="Node name. It will be sanitized into an id.")
    node_create_parser.add_argument("--parent", default="baseline", help="Parent node id.")
    node_create_parser.add_argument("--title", default="", help="Human-readable node title.")
    node_create_parser.add_argument("--focus", default="", help="Short description of the optimization direction.")
    node_create_parser.add_argument("--branch", default="", help="Branch name. Defaults to opt/<node-id>.")
    node_create_parser.add_argument("--worktree", default="", help="Worktree path. Defaults to ../<repo>-worktrees/<node-id>.")
    node_create_parser.add_argument("--allow-dirty", action="store_true", help="Allow branching from a dirty worktree.")
    node_create_parser.set_defaults(func=command_node_create)

    bench_run_parser = subparsers.add_parser("bench-run", help="Build and run a benchmark for a node.")
    bench_run_parser.add_argument("--node", default="baseline", help="Node id to build and run.")
    bench_run_parser.add_argument("--size", default="XS", help="Benchmark size: XS, S, M, L, or XL.")
    bench_run_parser.add_argument("--target-seconds", type=float, default=1.0, help="Target measurement duration.")
    bench_run_parser.add_argument("--build-target", default="baseline", help="Make target to build.")
    bench_run_parser.add_argument("--binary", default="build/himeno_cpu_baseline", help="Binary path relative to the node worktree.")
    bench_run_parser.set_defaults(func=command_bench_run)

    compare_parser = subparsers.add_parser("compare", help="Compare two result JSON files.")
    compare_parser.add_argument("left", help="Left-hand result JSON path.")
    compare_parser.add_argument("right", help="Right-hand result JSON path.")
    compare_parser.set_defaults(func=command_compare)

    return parser


def main() -> int:
    parser = build_parser()
    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
