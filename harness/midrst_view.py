"""Observable mid-reset surface: authority selection, post-reset queue set, and
the cross-surface consistency gate that keeps 波形节选 / 读写对拍 / 满空灯位 /
合取总评 from contradicting each other about the post-reset shape.

Key invariants enforced here:
  * on the same half-full fixture, POST_SET is EMPTY xor PRE (mutually exclusive);
  * cold reset is fixed (always all-empty) under either authority;
  * resetting queue 甲 must leave queue 乙's set/lamps untouched;
  * whichever authority is selected, the observed post-set must match that
    policy's declared expectation, and the opposite authority must disagree.
"""

from __future__ import annotations

from typing import List

from harness import midrst_parse, policy, wave_parse

HALF = 8  # DEPTH/2 for the shipped 16-deep queue


def _fixture_agreement() -> dict:
    """Run both authorities and confirm the fixture is exclusive/opposite."""
    hard = midrst_parse.parse(_path("midrst_hard_wipe"))
    soft = midrst_parse.parse(_path("midrst_soft_keep"))
    keys_h = hard["keys"]
    keys_s = soft["keys"]
    checks: List[tuple[str, bool, str]] = []

    def add(name: str, ok: bool, detail: str) -> None:
        checks.append((name, ok, detail))

    present = bool(keys_h) and bool(keys_s)
    add(
        "两权威均已落盘",
        present,
        "硬抽空与软续跑夹具都需跑到" if not present else "两套夹具均有日志",
    )
    if present:
        h_set = keys_h.get("MIDRST_POST_SET", "?")
        s_set = keys_s.get("MIDRST_POST_SET", "?")
        h_lvl = keys_h.get("MIDRST_POST_LEVEL", "?")
        s_lvl = keys_s.get("MIDRST_POST_LEVEL", "?")
        add(
            "复位后在队集合互斥相反",
            h_set == "EMPTY" and s_set == "PRE",
            f"硬抽空={h_set}(水位{h_lvl}) 软续跑={s_set}(水位{s_lvl})",
        )
        add(
            "同半满夹具",
            keys_h.get("MIDRST_FIXTURE") == "half_full" and keys_s.get("MIDRST_FIXTURE") == "half_full",
            "两权威均在恰好半满处复位",
        )
        add(
            "冷启全空同过",
            keys_h.get("MIDRST_COLD_EMPTY") == "1" and keys_s.get("MIDRST_COLD_EMPTY") == "1",
            "冷复位纪律固定为清空，两权威都须过",
        )
        add(
            "邻队列不被带走",
            keys_h.get("MIDRST_B_UNCHANGED") == "1" and keys_s.get("MIDRST_B_UNCHANGED") == "1",
            "复位甲时乙的在队集合与灯位须原样",
        )
        add(
            "硬抽空旧字节不得出队",
            keys_h.get("MIDRST_OLD_NOT_DEQUEUED") == "1",
            "复位前字节不得作为合法出队出现",
        )
        add(
            "软续跑弹出顺序接上",
            keys_s.get("MIDRST_ORDER_RESUMED") == "1",
            "复位后弹出须接上复位前队形",
        )
    return {"checks": checks, "hard": keys_h, "soft": keys_s, "present": present}


def _path(pid: str):
    return policy.RUNS / f"midrst_{pid}.log"


def observed() -> dict:
    """Facts for the authority currently selected, from its own run log."""
    return midrst_parse.parse(_path(policy.selected_id()))


def selected_ok() -> bool:
    """Whether the selected authority's post-reset shape matches its expectation."""
    ok, _ = _selected_consistent(observed())
    return bool(ok)


def _selected_consistent(sel: dict) -> tuple[bool, str]:
    keys = sel["keys"]
    if not keys:
        return False, "当前权威尚未跑夹具"
    exp = "EMPTY" if policy.current()["soft_resume"] == 0 else "PRE"
    got = keys.get("MIDRST_POST_SET", "?")
    if not sel["pass"]:
        return False, f"夹具未过（{sel['banner']}）"
    if got != exp:
        return False, f"复位后在队集合={got}，与权威期望 {exp} 不符"
    if exp == "EMPTY" and keys.get("MIDRST_POST_LEVEL") != "0":
        return False, "硬抽空后水位未归零"
    if exp == "PRE" and keys.get("MIDRST_POST_LEVEL") != str(HALF):
        return False, "软续跑后水位未等于复位前水位"
    return True, "复位后队形与所选权威一致"


def _cross_surface_agreement(sel_ok: bool) -> tuple[bool, str]:
    """Every surface that shows a post-reset shape must show the same one."""
    banner = wave_parse.sim_banner()
    board_rows = wave_parse.scenario_rows()
    if banner != "TB_PASS":
        return False, "波形节选尚未通过，队形无从核对"
    if not all(r[2] == "过" for r in board_rows):
        return False, "读写对拍存在未过用例"
    if not sel_ok:
        return False, "复位后队形与权威不一致"
    return True, "波形节选、读写对拍、满空灯位与合取总评共享同一复位后队形"


def view() -> dict:
    sel = observed()
    cur = policy.current()
    sel_ok, sel_msg = _selected_consistent(sel)
    cross_ok, cross_msg = _cross_surface_agreement(sel_ok)
    fix = _fixture_agreement()
    ok = sel_ok and cross_ok and fix["present"] and all(c[1] for c in fix["checks"])

    exp_set = "EMPTY" if cur["soft_resume"] == 0 else "PRE"
    lines = [
        f"当前权威：{cur['label']}（{cur['id']}）",
        f"复位后在队集合：{'空' if exp_set == 'EMPTY' else '仍等于复位前那串'}，水位 "
        f"{0 if exp_set == 'EMPTY' else HALF}",
        "同一半满夹具上，两权威的复位后在队集合互斥相反，选错即判负。",
        "冷启那一次始终清空，纪律固定，不随权威改动。",
    ]
    rows = [[n, "过" if good else "否", d] for n, good, d in fix["checks"]]
    return {
        "title": "中途复位",
        "summary": sel_msg if ok else f"{sel_msg}；{cross_msg}",
        "lines": lines,
        "table": {"headers": ["核对项", "结果", "说明"], "rows": rows},
        "detail": {
            "authority": cur["id"],
            "post_set": exp_set,
            "post_level": 0 if exp_set == "EMPTY" else HALF,
            "selected_ok": bool(sel_ok),
            "cross_surface_ok": bool(cross_ok),
            "fixture_ok": bool(fix["present"] and all(c[1] for c in fix["checks"])),
            "options": [[p["id"], p["label"]] for p in policy.catalog()],
        },
        "ok": bool(ok),
    }
