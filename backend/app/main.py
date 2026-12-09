"""
纹深控制面：只回 title/summary/lines/table/report，禁止把原始结构包甩给页面。
"""

from __future__ import annotations

from typing import Any

from fastapi import Body, FastAPI
from fastapi.middleware.cors import CORSMiddleware

from harness import midrst_view, policy, suite

app = FastAPI(title="纹深", version="0.2.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)


def ui_only(payload: dict) -> dict:
    """Strip anything the page must not render as a raw dump."""
    out: dict[str, Any] = {
        "title": payload.get("title") or "",
        "summary": payload.get("summary") or "",
        "lines": list(payload.get("lines") or []),
    }
    if payload.get("table") is not None:
        out["table"] = payload["table"]
    if payload.get("report"):
        out["report"] = payload["report"]
    if payload.get("detail") is not None:
        out["detail"] = payload["detail"]
    if "ok" in payload:
        out["ok"] = bool(payload["ok"])
    # Never forward keys like log / raw / dump / payload / json
    return out


@app.get("/api/health")
def health():
    return ui_only(
        {
            "title": "健康",
            "summary": "纹深控制面可用",
            "lines": ["同步队列器件观测就绪"],
            "ok": True,
        }
    )


@app.get("/api/catalog")
def api_catalog():
    return ui_only(suite.catalog_view())


@app.post("/api/wave")
def api_wave():
    return ui_only(suite.run_simulation())


@app.get("/api/scoreboard")
def api_scoreboard():
    return ui_only(suite.scoreboard_view())


@app.get("/api/flags")
def api_flags():
    return ui_only(suite.flags_view())


@app.get("/api/levels")
def api_levels():
    return ui_only(suite.level_view())


@app.post("/api/synth")
def api_synth():
    return ui_only(suite.run_synth())


@app.post("/api/suite")
def api_suite():
    return ui_only(suite.run_suite())


@app.get("/api/contrast")
def api_contrast():
    return ui_only(suite.contrast_view())


@app.get("/api/policy")
def api_policy():
    """List the two mutually exclusive mid-reset authorities and which one is active."""
    return ui_only(
        {
            "title": "复位权威",
            "summary": f"当前：{policy.current()['label']}",
            "lines": [f"{p['label']}（{p['id']}）：{p['summary']}" for p in policy.catalog()],
            "table": {
                "headers": ["权威", "复位后在队集合", "是否选中"],
                "rows": [
                    [
                        p["label"],
                        "空" if p["post_set"] == "EMPTY" else "仍等于复位前那串",
                        "是" if p["id"] == policy.selected_id() else "",
                    ]
                    for p in policy.catalog()
                ],
            },
            "detail": {
                "selected": policy.selected_id(),
                "options": [[p["id"], p["label"]] for p in policy.catalog()],
            },
            "ok": True,
        }
    )


@app.post("/api/policy")
def api_policy_select(body: dict = Body(default={})):
    """Flip the authority.  Only affects mid-stream reset; cold reset is fixed."""
    pid = policy.persist(str(body.get("id", "")))
    # Re-run the fixture under the newly selected authority so every surface
    # reads the same post-reset shape immediately.  Also refresh the shared
    # wave/scoreboard logs so the cross-surface agreement gate has live data.
    suite.run_midrst(pid["id"])
    suite.run_simulation()
    return ui_only(midrst_view.view())


@app.get("/api/midrst")
def api_midrst_read():
    """Read the current authority's post-reset view without spending sim time."""
    return ui_only(midrst_view.view())


@app.post("/api/midrst")
def api_midrst_run():
    """Re-run the fixture under the selected authority, then read the view."""
    return ui_only(suite.run_midrst())
