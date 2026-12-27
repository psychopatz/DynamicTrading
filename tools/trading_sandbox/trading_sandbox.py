#!/usr/bin/env python3
"""trading_sandbox — Save-as-Fixture Trading Pool Audit & Lifecycle Harness.

Mirrors psychopatzCore/tools/convo_sandbox: reads your live PZ Build 42.23 save
and live MarketSense catalog strictly read-only, then executes the real DTCommon
Lua modules inside an isolated Lua 5.1 sandbox worker.
"""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from typing import Any, Optional

HERE = Path(__file__).resolve().parent
DT_REPO = HERE.parents[1]
WORKSHOP = DT_REPO.parent
CORE_REPO = WORKSHOP / "psychopatzCore"

if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

from save_loader import (  # noqa: E402
    list_saves,
    load_catalog_fixture,
    load_live_save_trading_state,
)


def _find_lua_bin() -> str:
    for cand in ("lua5.1", "lua", "luajit"):
        if shutil.which(cand):
            return cand
    raise RuntimeError("No Lua 5.1 interpreter found on PATH (tried lua5.1, lua, luajit)")


class TradingSandboxClient:
    """Fail-fast stdio JSON-lines bridge to sandbox_worker.lua."""

    def __init__(self, items: list[dict[str, Any]], save_state: dict[str, Any]) -> None:
        env = os.environ.copy()
        env["TRADING_SANDBOX_CORE_REPO"] = str(CORE_REPO)
        env["TRADING_SANDBOX_DT_REPO"] = str(DT_REPO)
        lua_bin = _find_lua_bin()
        self.proc = subprocess.Popen(
            [lua_bin, str(HERE / "sandbox_worker.lua")],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            bufsize=1,
            env=env,
        )
        init = self.send({"cmd": "INIT", "items": items, "save": save_state})
        self.loaded = init.get("loaded") or {}

    def send(self, payload: dict[str, Any]) -> dict[str, Any]:
        if self.proc.poll() is not None:
            err = (self.proc.stderr.read() if self.proc.stderr else "").strip()
            raise RuntimeError(f"lua sandbox exited (code={self.proc.returncode}): {err}")
        assert self.proc.stdin and self.proc.stdout
        self.proc.stdin.write(json.dumps(payload) + "\n")
        self.proc.stdin.flush()
        line = self.proc.stdout.readline()
        if not line:
            err = (self.proc.stderr.read() if self.proc.stderr else "").strip()
            raise RuntimeError(f"lua sandbox closed stdout: {err}")
        data = json.loads(line)
        if not data.get("ok"):
            raise RuntimeError(str(data.get("error") or "sandbox error"))
        return data

    def close(self) -> None:
        if self.proc.poll() is None:
            try:
                self.send({"cmd": "QUIT"})
            except Exception:
                self.proc.terminate()
            try:
                self.proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                self.proc.kill()


def _group_counts(rows: list[dict[str, Any]], limit: int = 20) -> list[tuple[tuple[str, str], int, list[str]]]:
    counts: Counter[tuple[str, str]] = Counter()
    samples: dict[tuple[str, str], list[str]] = defaultdict(list)
    for r in rows:
        key = (str(r.get("category") or ""), str(r.get("subcategory") or ""))
        counts[key] += 1
        if len(samples[key]) < 4:
            samples[key].append(str(r.get("fullType") or ""))
    return [(k, n, samples[k]) for k, n in counts.most_common(limit)]


def _print_audit(res: dict[str, Any], catalog_meta: dict[str, Any]) -> None:
    t = res["totals"]
    trad = max(1, t["tradable"])
    print(f"=== DynamicTrading Pool Coverage Audit ===")
    print(f"Catalog: {catalog_meta['source']} ({catalog_meta['format']})")
    print(
        f"Items:   obtainable={t['obtainable']} | tradable={t['tradable']} | "
        f"quarantined={t['unsellableQuarantined']} | currency={t['currencySkipped']}"
    )
    print(
        f"Pool:    archetypes={t['archetypesTotal']} (merchants={t['merchantsCount']}, "
        f"specialists={t['specialistsCount']})"
    )
    print("")
    print(f"  [1] Dead Selectors:             {t['deadSelectorCount']}")
    print(
        f"  [2] Merchant Sellable Coverage: {t['merchantSellCovered']} / {t['tradable']} "
        f"({t['merchantSellCovered'] * 100.0 / trad:.1f}%)"
    )
    print(
        f"  [3] Dedicated Specialist Sell:  {t['specialistSellCovered']} / {t['tradable']} "
        f"({t['specialistSellCovered'] * 100.0 / trad:.1f}%)"
    )
    print(
        f"  [4] Buyable (Pref/Acc, Real.):  {t['buyPreferredOrAccepted']} / {t['tradable']} "
        f"({t['buyPreferredOrAccepted'] * 100.0 / trad:.1f}%) "
        f"[reluctant_only={t['buyReluctantOnly']}, refused_all={t['buyRefusedAll']}]"
    )
    print(f"  [5] Unsellable Quarantine Leak: {t['unsellableLeakCount']}")
    print(f"  [6] Monte Carlo Roll Issues:    {t['rollIssueCount']}")

    if res["deadSelectors"]:
        print(f"\nDead Selectors ({len(res['deadSelectors'])}):")
        for d in res["deadSelectors"][:40]:
            print(f"  - [{d['archetype']}] {d['field']} = {d['value']}")

    if res["unsellableLeaks"]:
        print(f"\nUnsellable Quarantine Leaks ({len(res['unsellableLeaks'])}):")
        for l in res["unsellableLeaks"][:20]:
            print(f"  - [{l['archetype']}] {l['fullType']} ({l['category']}.{l['subcategory']})")

    if res["uncoveredMerchantSell"]:
        print(f"\nUncovered by ANY Merchant ({len(res['uncoveredMerchantSell'])}):")
        for (c, s), n, samp in _group_counts(res["uncoveredMerchantSell"]):
            print(f"  - {c:14s} | {s:20s} | {n:4d} | {', '.join(samp)}")

    if res["uncoveredSpecialistSell"]:
        print(f"\nNo Dedicated Specialist ({len(res['uncoveredSpecialistSell'])}):")
        for (c, s), n, samp in _group_counts(res["uncoveredSpecialistSell"]):
            print(f"  - {c:14s} | {s:20s} | {n:4d} | {', '.join(samp)}")

    if res["uncoveredBuy"]:
        print(f"\nRefused by ALL Merchants ({len(res['uncoveredBuy'])}):")
        for (c, s), n, samp in _group_counts(res["uncoveredBuy"]):
            print(f"  - {c:14s} | {s:20s} | {n:4d} | {', '.join(samp)}")

    if res["reluctantOnlyBuy"]:
        print(f"\nReluctant-Only Buyback ({len(res['reluctantOnlyBuy'])}):")
        for (c, s), n, samp in _group_counts(res["reluctantOnlyBuy"]):
            print(f"  - {c:14s} | {s:20s} | {n:4d} | {', '.join(samp)}")

    print("\nPer-Archetype Pool Sizes:")
    print(f"  {'ID':16s} {'Label':26s} {'Pool':6s} {'Sells':>6s} {'Pref':>6s} {'Acc':>6s}")
    for a in res["perArchetype"]:
        pool_tag = "scrap" if a["excluded"] else "merch"
        print(
            f"  {a['id']:16s} {a['label']:26s} {pool_tag:6s} "
            f"{a['sellableCount']:6d} {a['buyPreferredCount']:6d} {a['buyAcceptedCount']:6d}"
        )

    if res["rollIssues"]:
        print(f"\nMonte Carlo Roll Issues ({len(res['rollIssues'])}):")
        for ri in res["rollIssues"][:20]:
            print(f"  - {ri}")


def _strict_failures(res: dict[str, Any]) -> list[str]:
    t = res["totals"]
    fails: list[str] = []
    if t["deadSelectorCount"] > 0:
        fails.append(f"dead_selectors={t['deadSelectorCount']}")
    if t["merchantSellCovered"] < t["tradable"]:
        fails.append(f"uncovered_merchant_sell={t['tradable'] - t['merchantSellCovered']}")
    if t["specialistSellCovered"] < t["tradable"]:
        fails.append(f"uncovered_specialist_sell={t['tradable'] - t['specialistSellCovered']}")
    if t["buyRefusedAll"] > 0:
        fails.append(f"buy_refused_all={t['buyRefusedAll']}")
    if t["buyReluctantOnly"] > 0:
        fails.append(f"buy_reluctant_only={t['buyReluctantOnly']}")
    if t["unsellableLeakCount"] > 0:
        fails.append(f"unsellable_leaks={t['unsellableLeakCount']}")
    if t["rollIssueCount"] > 0:
        fails.append(f"roll_issues={t['rollIssueCount']}")
    return fails


def main(argv: Optional[list[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="DynamicTrading save-fixture trading pool audit harness")
    parser.add_argument("--gui", action="store_true", help="Launch desktop Tkinter GUI (default when run.sh has no args)")
    parser.add_argument("--list-saves", action="store_true", help="List available PZ ModStorage saves")
    parser.add_argument("--save", default=None, help="Save name or world UUID (defaults to latest trading save)")
    parser.add_argument("--catalog", default=None, help="Explicit MarketSense cache JSON or MS_Items directory")
    parser.add_argument("--ms-items", action="store_true", help="Prefer live MS_Items text shards over cache JSON")
    parser.add_argument("--audit", action="store_true", help="Run full trading pool coverage audit (default)")
    parser.add_argument("--strict", action="store_true", help="Exit non-zero if any coverage or selector gate fails")
    parser.add_argument("--rolls", type=int, default=5, help="Monte Carlo StockGenerator rolls per merchant")
    parser.add_argument("--inspect-save", action="store_true", help="Audit live traders from the loaded save")
    parser.add_argument("--grade-audit", action="store_true", help="Audit deterministic Commerce Grade 1-4 curve across all categories")
    parser.add_argument("--simulate-lifecycle", default=None, metavar="ARCHETYPE", help="Simulate trader Tier 1->4 lifecycle and upgrades")
    parser.add_argument("--days", type=int, default=30, help="Days to simulate for --simulate-lifecycle")
    parser.add_argument("--archetype", default=None, help="Inspect a single archetype pool + sample roll")
    parser.add_argument("--item", default=None, help="Trace who sells and buys a specific item fullType")
    parser.add_argument("--json-out", default=None, help="Write raw JSON result to file")
    args = parser.parse_args(argv)

    if args.gui:
        from trading_sandbox_gui import launch_gui
        return launch_gui(initial_save=args.save, initial_catalog=args.catalog)

    if args.list_saves:
        saves = list_saves()
        print(f"ModStorage saves ({len(saves)}):")
        for s in saves[:20]:
            print(
                f"  {s.save_name:24s}  {s.world_uuid:32s}  "
                f"shards={s.shard_count:3d}  trading={s.trading_shard_count:2d}"
            )
        return 0

    catalog = load_catalog_fixture(args.catalog, prefer_ms_items=args.ms_items)
    save_state = load_live_save_trading_state(args.save)

    client = TradingSandboxClient(catalog["items"], save_state)
    try:
        output_payload: dict[str, Any] = {}
        exit_code = 0

        if args.item:
            res = client.send({"cmd": "INSPECT_ITEM", "fullType": args.item})["result"]
            output_payload["item"] = res
            if not res.get("found"):
                print(f"Item not found in catalog: {args.item}")
                return 1
            it = res["item"]
            print(f"=== Item Trace: {it['fullType']} ({it['category']}.{it['subcategory']}, ${it['price']}, {it['rarity']}) ===")
            print(f"Tags: {', '.join(it.get('expandedTags') or [])}")
            sellers_ok = [s for s in res["sellers"] if s["canSell"]]
            print(f"Sellers ({len(sellers_ok)}): {', '.join(s['id'] + '(' + str(s['pool']) + ')' for s in sellers_ok) or 'NONE'}")
            buyers_ok = [b for b in res["buyers"] if b["accepted"]]
            print(f"Buyers  ({len(buyers_ok)}): {', '.join(b['id'] + '(' + str(b['tier']) + ')' for b in buyers_ok) or 'NONE'}")

        if args.archetype:
            res = client.send({"cmd": "INSPECT_ARCHETYPE", "archetypeID": args.archetype})["result"]
            output_payload["archetype"] = res
            if not res.get("found"):
                print(f"Archetype not found: {args.archetype}")
                return 1
            a = res["archetype"]
            print(f"=== Archetype: {a['id']} ({a['label']}) — {res['sellableTotal']} eligible items ===")
            for k, v in sorted(res["sellableBySubcategory"].items(), key=lambda kv: -kv[1])[:20]:
                print(f"  {k:30s}: {v}")
            print(f"Sample roll ({len(res['sampleRoll'])} items):")
            for r in res["sampleRoll"]:
                print(f"  [{r.get('shelf'):10s}] {r['fullType']:36s} x{r['quantity']}")

        if args.inspect_save:
            res = client.send({"cmd": "INSPECT_SAVE"})["result"]
            output_payload["save"] = res
            if not res.get("available"):
                print(f"Live save unavailable: {res.get('reason')}")
            else:
                m = res["meta"]
                print(
                    f"=== Live Save Inspection: {m['saveName']} ({m['worldUuid']}) "
                    f"traders={m['traderCount']} markets={m['marketCount']} ==="
                )
                print(
                    f"  unknownArchetypes={res['unknownArchetypes']} | "
                    f"unknownItems={res['unknownItems']} | unsellableStock={res['unsellableStock']}"
                )
                for tr in res["traders"]:
                    print(
                        f"  {tr['id']:22s} | {tr['archetypeID']:14s} | {tr['worldRole']:8s} | "
                        f"budget=${tr['budget']}/${tr['targetBudget']} | slots={tr['stockSlots']}"
                    )

        if args.grade_audit:
            res = client.send({"cmd": "GRADE_AUDIT"})["result"]
            output_payload["gradeAudit"] = res
            gt = res["totals"]
            print(f"=== Deterministic Commerce Grade 1-4 Audit (G1={gt['g1']}, G2={gt['g2']}, G3={gt['g3']}, G4={gt['g4']}) ===")
            print(f"  {'Category':14s} {'G1':>5s} {'G2':>5s} {'G3':>5s} {'G4':>5s} {'Total':>6s}")
            for r in res["byCategory"]:
                print(f"  {r['category']:14s} {r['g1']:5d} {r['g2']:5d} {r['g3']:5d} {r['g4']:5d} {r['total']:6d}")
            for g_key in ("g1", "g2", "g3", "g4"):
                print(f"  Sample {g_key.upper()}: {', '.join(res['samples'][g_key])}")

        if args.simulate_lifecycle:
            res = client.send({
                "cmd": "SIMULATE_LIFECYCLE",
                "archetypeID": args.simulate_lifecycle,
                "days": args.days,
            })["result"]
            output_payload["lifecycle"] = res
            if not res.get("found"):
                print(f"Archetype not found: {args.simulate_lifecycle}")
                return 1
            print(f"=== Lifecycle Simulation: {res['archetypeID']} ({res['label']}) over {res['days']} days ===")
            print(
                f"  {'Day':>3s} | {'Tier':13s} | {'XP':>4s} | {'Ord':>3s} | {'Rte':>3s} | "
                f"{'Upgrades':18s} | {'MaxW':>5s} | {'Slots':>5s} | {'Budg':>5s} | {'MaxG':>4s} | {'AvgG':>4s}"
            )
            for row in res["timeline"]:
                ups = []
                if row["pack"] > 0:
                    ups.append(f"pack{row['pack']}")
                if row["coldStorage"]:
                    ups.append("cold")
                if row["supplyLine"]:
                    ups.append("supply")
                up_str = ",".join(ups) or "-"
                print(
                    f"  {row['day']:3d} | T{row['tier']} {row['tierLabel']:10s} | {row['xp']:4d} | "
                    f"{row['ordersFilled']:3d} | {row['routesDone']:3d} | {up_str:18s} | "
                    f"{row['maxWeight']:5d} | {row['slotLimit']:5d} | {row['budgetMult']:5.2f} | "
                    f"{row['maxItemGrade']:4d} | {row['avgItemGrade']:4.2f}"
                )

        run_audit = args.audit or (
            not args.item and not args.archetype and not args.inspect_save
            and not args.grade_audit and not args.simulate_lifecycle
        )
        if run_audit:
            res = client.send({"cmd": "AUDIT", "options": {"rolls": args.rolls}})["result"]
            output_payload["audit"] = res
            _print_audit(res, catalog)
            if args.strict:
                fails = _strict_failures(res)
                if fails:
                    print(f"\nSTRICT AUDIT FAILED: {', '.join(fails)}")
                    exit_code = 1
                else:
                    print("\nSTRICT AUDIT PASSED: 100% coverage, 0 dead selectors, 0 leaks.")

        if args.json_out:
            out_p = Path(args.json_out).expanduser().resolve()
            out_p.parent.mkdir(parents=True, exist_ok=True)
            out_p.write_text(json.dumps(output_payload, indent=2), encoding="utf-8")
            print(f"Wrote JSON report: {out_p}")

        return exit_code
    finally:
        client.close()


if __name__ == "__main__":
    raise SystemExit(main())
