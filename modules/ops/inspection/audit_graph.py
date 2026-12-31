"""Audit a private whole-checkout graph without evaluating Nix again."""

from collections import Counter, defaultdict
import json
from pathlib import Path
import sys

import networkx as nx


def layer(path):
    parts = path.split("/")
    return "/".join(parts[:2]) if parts[0] in {"modules", "public"} else parts[0]


def audit(links):
    graph = nx.DiGraph()
    owners = defaultdict(set)
    declarations = defaultdict(set)
    for edge in links:
        source, target = edge["source"], edge["target"]
        relation = edge["relation"]
        if not source.startswith("file:"):
            continue
        path = source.removeprefix("file:")
        if relation in {"references", "imports_from"} and target.startswith("file:"):
            graph.add_edge(path, target.removeprefix("file:"))
        elif relation == "owns":
            owners[target].add(path)
        elif relation == "declares":
            declarations[target].add(path)

    checks = Counter(path for check, files in declarations.items() for path in owners.get(check, files))
    across = sorted((a, b) for a, b in graph.edges if layer(a) != layer(b))
    return {
        "fileEdges": graph.number_of_edges(),
        "cycles": sorted(sorted(group) for group in nx.strongly_connected_components(graph) if len(group) > 1),
        "selfReferences": sorted(nx.nodes_with_selfloops(graph)),
        "crossLayer": across,
        "reverseReach": {path: len(nx.ancestors(graph, path)) for path in sorted(graph) if graph.in_degree(path)},
        "checksByOwner": dict(sorted(checks.items())),
    }


if __name__ == "__main__":
    print(json.dumps(audit(json.loads(Path(sys.argv[1]).read_text())["links"]), indent=2))
