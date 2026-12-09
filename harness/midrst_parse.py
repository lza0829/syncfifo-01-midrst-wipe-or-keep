"""Parse the mid-reset fixture log into the machine-checkable facts it asserts."""

from __future__ import annotations

from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RUNS = ROOT / "data" / "runs"

KEYS = (
    "MIDRST_SOFT",
    "MIDRST_POLICY",
    "MIDRST_FIXTURE",
    "MIDRST_POST_SET",
    "MIDRST_POST_LEVEL",
    "MIDRST_COLD_EMPTY",
    "MIDRST_B_UNCHANGED",
    "MIDRST_OLD_NOT_DEQUEUED",
    "MIDRST_ORDER_RESUMED",
)


def parse(path: Path) -> dict:
    text = path.read_text(encoding="utf-8", errors="replace") if path.is_file() else ""
    out: dict = {"keys": {}, "pass": False, "fail": False, "banner": "无", "text": text}
    for ln in text.splitlines():
        ln = ln.strip()
        for key in KEYS:
            if ln.startswith(key + "="):
                value = ln.split("=", 1)[1].strip()
                out["keys"][key] = value
        if ln == "MIDRST_PASS":
            out["pass"] = True
        if ln.startswith("MIDRST_FAIL"):
            out["fail"] = True
    if out["pass"]:
        out["banner"] = "MIDRST_PASS"
    elif out["fail"]:
        out["banner"] = "MIDRST_FAIL"
    return out


def policy_log(policy_id: str) -> Path:
    return RUNS / f"midrst_{policy_id}.log"


def both_policies() -> dict:
    """Parse each authority's own log (fixture run once per authority)."""
    out = {}
    for pid in ("midrst_hard_wipe", "midrst_soft_keep"):
        out[pid] = parse(policy_log(pid))
    return out


def both_policies_pass() -> bool:
    return all(p["pass"] for p in both_policies().values())
