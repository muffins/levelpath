"""Checks on a normalized Dataset. Errors stop the build; warnings are reported.

Real QuestieDB data references quests and NPCs from content that a faction pack leaves out, so
dangling references are warnings. Things that would make the planner wrong (a prerequisite cycle)
are errors.
"""

from __future__ import annotations

from dataclasses import dataclass

from .model import Dataset

ERROR = "error"
WARNING = "warning"


@dataclass(frozen=True)
class Issue:
    severity: str
    kind: str
    entity: str
    entity_id: int
    message: str

    def __str__(self) -> str:
        return f"{self.severity}: {self.kind}: {self.entity} {self.entity_id}: {self.message}"


def validate(data: Dataset) -> list[Issue]:
    issues: list[Issue] = []
    issues += _check_finishers(data)
    issues += _check_references(data)
    issues += _check_objective_spawns(data)
    issues += _check_prereq_cycles(data)
    return sorted(issues, key=lambda i: (i.severity != ERROR, i.kind, i.entity_id))


def errors(issues: list[Issue]) -> list[Issue]:
    return [i for i in issues if i.severity == ERROR]


def _check_finishers(data: Dataset) -> list[Issue]:
    out = []
    for qid, q in data.quests.items():
        if not q["endNpcs"] and not q["endObjects"]:
            out.append(Issue(WARNING, "no_finisher", "quest", qid, "no NPC or object turns this quest in"))
        for npc in q["endNpcs"] + q["startNpcs"]:
            if npc not in data.npcs:
                out.append(Issue(WARNING, "unknown_npc", "quest", qid, f"references NPC {npc} not in the data"))
            elif not data.npcs[npc]["spawns"]:
                out.append(Issue(WARNING, "npc_no_spawn", "quest", qid, f"quest NPC {npc} has no spawn location"))
    return out


def _check_references(data: Dataset) -> list[Issue]:
    out = []
    for qid, q in data.quests.items():
        for field in ("preQuestSingle", "preQuestGroup", "exclusiveTo"):
            for other in q[field]:
                if other not in data.quests:
                    out.append(Issue(WARNING, "unknown_quest", "quest", qid, f"{field} references quest {other}"))
    return out


def _check_objective_spawns(data: Dataset) -> list[Issue]:
    out = []
    for qid, q in data.quests.items():
        for npc in q["killNpcs"]:
            if npc in data.npcs and not data.npcs[npc]["spawns"]:
                out.append(Issue(WARNING, "objective_no_spawn", "quest", qid, f"kill target {npc} has no spawns"))
        if q["collectItems"] and not q.get("itemNpcs") and not q.get("itemObjects"):
            out.append(Issue(WARNING, "item_no_source", "quest", qid, "no known place to get its quest items"))
    return out


def _check_prereq_cycles(data: Dataset) -> list[Issue]:
    """A quest that (transitively) requires itself can never become available."""
    graph = {
        qid: [p for p in q["preQuestSingle"] + q["preQuestGroup"] if p in data.quests]
        for qid, q in data.quests.items()
    }
    WHITE, GREY, BLACK = 0, 1, 2
    color = dict.fromkeys(graph, WHITE)
    reported: set[frozenset] = set()
    out = []

    for start in sorted(graph):
        if color[start] != WHITE:
            continue
        stack = [(start, iter(graph[start]))]
        path = [start]
        color[start] = GREY
        while stack:
            node, children = stack[-1]
            child = next(children, None)
            if child is None:
                color[node] = BLACK
                stack.pop()
                path.pop()
            elif color[child] == GREY:
                cycle = path[path.index(child):]
                key = frozenset(cycle)
                if key not in reported:
                    reported.add(key)
                    chain = " -> ".join(str(c) for c in cycle + [child])
                    out.append(Issue(ERROR, "prereq_cycle", "quest", min(cycle), f"prerequisite cycle: {chain}"))
            elif color[child] == WHITE:
                color[child] = GREY
                stack.append((child, iter(graph[child])))
                path.append(child)
    return out
