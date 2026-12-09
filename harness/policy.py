"""Mid-reset authority policy: 硬抽空 (hard wipe) vs 软续跑 (soft keep).

The two post-reset shapes are mutually exclusive on the same half-full
fixture: after the reset edge the queue set is either EMPTY or still equal to
the pre-reset string.  Whichever authority is selected, its expectation is
checked end-to-end; selecting the opposite authority must flip the observed
queue set.  Cold reset behaviour is fixed (always wipes) and is not selectable.
"""

from __future__ import annotations

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
POLICY_DIR = ROOT / "harness" / "policies"
RUNS = ROOT / "data" / "runs"

DEFAULT_POLICY = "midrst_hard_wipe"

ALLOWED_IDS = ("midrst_hard_wipe", "midrst_soft_keep")


def _load(policy_id: str) -> dict:
    path = POLICY_DIR / policy_id / "policy.json"
    data = json.loads(path.read_text(encoding="utf-8"))
    data.setdefault("id", policy_id)
    data["soft_resume"] = 1 if int(data.get("soft_resume", 0)) else 0
    data["post_set"] = "PRE" if data["soft_resume"] else "EMPTY"
    return data


def catalog() -> list[dict]:
    return [_load(pid) for pid in ALLOWED_IDS]


def normalize(policy_id: str | None) -> str:
    if policy_id in ALLOWED_IDS:
        return policy_id
    return DEFAULT_POLICY


def selected_id() -> str:
    """Persisted authority (survives until explicitly flipped)."""
    path = RUNS / "policy.json"
    if path.is_file():
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            data = {}
        pid = data.get("id")
        if pid in ALLOWED_IDS:
            return pid
    return DEFAULT_POLICY


def persist(policy_id: str) -> dict:
    pid = normalize(policy_id)
    path = RUNS / "policy.json"
    data = _load(pid)
    RUNS.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return data


def current() -> dict:
    return _load(selected_id())
