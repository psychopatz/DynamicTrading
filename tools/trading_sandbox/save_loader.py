"""Read-only PZ Build 42.23 save & MarketSense catalog loader for trading_sandbox.

Mirrors psychopatzCore/tools/convo_sandbox/save_loader.py: reuses
tools/profiler/modstorage_reader.py to read live ModStorage binary shards
(trading/*, catalog) plus live MarketSense item catalogs strictly read-only.
Never writes to any save or ModStorage directory.
"""
from __future__ import annotations

from dataclasses import dataclass
import json
from pathlib import Path
import struct
import sys
from typing import Any, Optional

HERE = Path(__file__).resolve().parent
DT_REPO = HERE.parents[1]
WORKSHOP = DT_REPO.parent
CORE_REPO = WORKSHOP / "psychopatzCore"
MARKETSENSE_REPO = WORKSHOP / "MarketSense"
PROFILER_DIR = CORE_REPO / "tools" / "profiler"

if str(PROFILER_DIR) not in sys.path:
    sys.path.insert(0, str(PROFILER_DIR))

import modstorage_reader as msr  # noqa: E402


@dataclass
class SaveInfo:
    world_uuid: str
    save_name: str
    last_saved_ms: int
    shard_count: int
    trading_shard_count: int


def _decode_string_table(payload: bytes, sections: list[dict[str, Any]]) -> list[str]:
    for sec in sections:
        if sec["id"] == 0:
            cur = msr._Cursor(payload, sec["offset"])
            cur.end = min(len(payload), sec["offset"] + sec["length"])
            count = cur.read_u16()
            return [cur.read_string() or "" for _ in range(count)]
    return []


def _read_active_shard(
    world_uuid: str,
    shard: str,
    root: Optional[Path] = None,
) -> tuple[Optional[bytes], list[dict[str, Any]], list[str]]:
    storage_root = Path(root) if root else msr.default_modstorage_root()
    base = storage_root / "worlds" / world_uuid / shard
    candidates = []
    for suffix in (".a.bin", ".b.bin"):
        candidate = base.with_name(base.name + suffix)
        if candidate.is_file():
            try:
                info = msr.inspect_shard_file(candidate, decode_values=False)
                if info.get("crcOk"):
                    candidates.append((info["generation"], candidate, info["sections"]))
            except ValueError:
                continue
    if not candidates:
        return None, [], []
    candidates.sort(key=lambda item: item[0], reverse=True)
    _, path, sections = candidates[0]
    raw = path.read_bytes()
    payload = msr._decode_bulk_payload(raw, msr.HEADER_SIZE)
    strings = _decode_string_table(payload, sections)
    return payload, sections, strings


def _decode_list_shard(world_uuid: str, shard: str, root: Optional[Path] = None) -> list[Any]:
    payload, sections, strings = _read_active_shard(world_uuid, shard, root)
    if payload is None:
        return []
    for sec in sections:
        if sec["id"] != 0:
            cur = msr._Cursor(payload, sec["offset"], strings=strings)
            cur.end = min(len(payload), sec["offset"] + sec["length"])
            try:
                count = cur.read_u16()
                return [cur.read_value(0, max_items=4000, max_string=4096) for _ in range(count)]
            except ValueError:
                return []
    return []


def _decode_map_shard(world_uuid: str, shard: str, root: Optional[Path] = None) -> dict[str, Any]:
    payload, sections, strings = _read_active_shard(world_uuid, shard, root)
    if payload is None:
        return {}
    for sec in sections:
        if sec["id"] != 0:
            cur = msr._Cursor(payload, sec["offset"], strings=strings)
            cur.end = min(len(payload), sec["offset"] + sec["length"])
            saved_pos = cur.pos
            try:
                val = cur.read_value(0, max_items=4000, max_string=4096)
                if isinstance(val, dict) and cur.pos >= cur.end - 1:
                    return val
            except ValueError:
                pass
            cur.pos = saved_pos
            out: dict[str, Any] = {}
            try:
                count = cur.read_u16()
                for _ in range(count):
                    key = cur.read_string() or ""
                    val = cur.read_value(0, max_items=4000, max_string=4096)
                    if key:
                        out[key] = val
            except ValueError:
                pass
            return out
    return {}


def _read_f32(cur: Any) -> float:
    raw = cur._take(4)
    return float(struct.unpack(">f", raw)[0])


def _read_bool(cur: Any) -> bool:
    return cur.read_u8() != 0


def _read_binary_inventory(cur: Any, item_id_map: dict[int, str]) -> dict[str, Any]:
    """Decode PsychopatzInventoryBinaryCodec.writeInventory payload."""
    v_schema = cur.read_u8()
    r_schema = cur.read_u8()
    revision = cur.read_u32()
    has_max_w = _read_bool(cur)
    max_weight = _read_f32(cur) if has_max_w else None
    count = cur.read_u16()
    records: list[dict[str, Any]] = []
    for _ in range(count):
        type_id = cur.read_u32()
        qty = cur.read_u32()
        flags = cur.read_u16()
        codec_id = cur.read_u8()
        unit_weight = _read_f32(cur)
        has_state = _read_bool(cur)
        state = cur.read_value(0, max_items=500, max_string=2048) if has_state else {}
        has_disc = _read_bool(cur)
        disc = cur.read_value(0, max_items=100, max_string=512) if has_disc else None
        records.append({
            "typeId": type_id,
            "fullType": item_id_map.get(type_id, f"type#{type_id}"),
            "quantity": qty,
            "flags": flags,
            "codecId": codec_id,
            "unitWeight": round(unit_weight, 4),
            "state": state if isinstance(state, dict) else {},
            "discriminator": disc,
        })
    return {
        "schema": v_schema,
        "recordSchema": r_schema,
        "revision": revision,
        "maxWeight": round(max_weight, 3) if max_weight is not None else None,
        "records": records,
    }


def _decode_world_catalog_items(world_uuid: str, root: Optional[Path] = None) -> dict[int, str]:
    """Decode PsychopatzWorldCatalog binary shard (domain 1 = ITEMS)."""
    payload, sections, strings = _read_active_shard(world_uuid, "catalog", root)
    if payload is None:
        return {}
    id_map: dict[int, str] = {}
    for sec in sections:
        if sec["id"] == 0:
            continue
        cur = msr._Cursor(payload, sec["offset"], strings=strings)
        cur.end = min(len(payload), sec["offset"] + sec["length"])
        try:
            _total_rev = cur.read_u32()
            domain_count = cur.read_u8()
            for _ in range(domain_count):
                domain_id = cur.read_u8()
                _rev = cur.read_u32()
                _next_id = cur.read_u32()
                count = cur.read_u32()
                for _ in range(count):
                    item_id = cur.read_u32()
                    value = cur.read_string() or ""
                    if domain_id == 1 and item_id > 0 and value:
                        id_map[item_id] = value
        except ValueError:
            continue
    return id_map


def _decode_hot_trader_bucket(
    world_uuid: str,
    shard: str,
    item_id_map: dict[int, str],
    root: Optional[Path] = None,
) -> dict[str, dict[str, Any]]:
    """Decode DTCommon_TraderCodec.writeHotBucket."""
    payload, sections, strings = _read_active_shard(world_uuid, shard, root)
    if payload is None:
        return {}
    out: dict[str, dict[str, Any]] = {}
    for sec in sections:
        if sec["id"] == 0:
            continue
        cur = msr._Cursor(payload, sec["offset"], strings=strings)
        cur.end = min(len(payload), sec["offset"] + sec["length"])
        try:
            count = cur.read_u16()
            for _ in range(count):
                tid = cur.read_string() or ""
                hot = cur.read_value(0, max_items=2000, max_string=4096)
                if not isinstance(hot, dict):
                    hot = {}
                inv_tag = cur.read_u8()
                if inv_tag == 1:
                    hot["inventory"] = _read_binary_inventory(cur, item_id_map)
                elif inv_tag == 2:
                    hot["inventory"] = cur.read_value(0, max_items=2000, max_string=4096)
                if tid:
                    out[tid] = hot
        except ValueError:
            pass
    return out


def _count_trading_shards_fast(world_uuid: str, storage_root: Path) -> int:
    trading_dir = storage_root / "worlds" / world_uuid / "trading"
    if not trading_dir.is_dir():
        return 0
    # Count unique shard bases (.a.bin / .b.bin) without opening or CRC-checking every file.
    bases: set[str] = set()
    try:
        for p in trading_dir.iterdir():
            name = p.name
            if name.endswith(".a.bin"):
                bases.add(name[:-6])
            elif name.endswith(".b.bin"):
                bases.add(name[:-6])
    except OSError:
        return 0
    return len(bases)


def list_saves(modstorage_root: Optional[Path] = None) -> list[SaveInfo]:
    storage_root = Path(modstorage_root) if modstorage_root else msr.default_modstorage_root()
    data = msr.list_worlds(storage_root)
    worlds = data.get("worlds") or []
    rows: list[SaveInfo] = []
    for entry in worlds:
        uuid = str(entry.get("worldUuid") or "")
        save_name = str(entry.get("saveName") or "")
        trading_count = _count_trading_shards_fast(uuid, storage_root)
        rows.append(SaveInfo(
            world_uuid=uuid,
            save_name=save_name,
            last_saved_ms=int(entry.get("lastSavedMs") or 0),
            shard_count=int(entry.get("shardCount") or 0),
            trading_shard_count=trading_count,
        ))
    rows.sort(key=lambda r: r.last_saved_ms, reverse=True)
    return rows


def resolve_save(
    selector: Optional[str] = None,
    modstorage_root: Optional[Path] = None,
    saves: Optional[list[SaveInfo]] = None,
) -> Optional[SaveInfo]:
    saves = saves if saves is not None else list_saves(modstorage_root)
    if not saves:
        return None
    if not selector:
        for row in saves:
            if row.trading_shard_count > 0:
                return row
        return saves[0]
    needle = selector.strip()
    for row in saves:
        if row.world_uuid == needle or row.save_name == needle:
            return row
    for row in saves:
        if needle.lower() in row.save_name.lower() or needle.lower() in row.world_uuid.lower():
            return row
    raise FileNotFoundError(f"save not found: {selector}")


def _list_trading_shard_names_fast(world_uuid: str, storage_root: Path) -> list[str]:
    trading_dir = storage_root / "worlds" / world_uuid / "trading"
    if not trading_dir.is_dir():
        return []
    bases: set[str] = set()
    try:
        for p in trading_dir.iterdir():
            name = p.name
            if name.endswith(".a.bin") or name.endswith(".b.bin"):
                bases.add("trading/" + name[:-6])
    except OSError:
        return []
    return sorted(bases)


def load_live_save_trading_state(
    selector: Optional[str] = None,
    modstorage_root: Optional[Path] = None,
    saves: Optional[list[SaveInfo]] = None,
) -> dict[str, Any]:
    """Load read-only trading state (traders + markets) from the current PZ save."""
    storage_root = Path(modstorage_root) if modstorage_root else msr.default_modstorage_root()
    save = resolve_save(selector, storage_root, saves=saves)
    if not save:
        return {"available": False, "reason": "no_saves_found", "traders": {}, "markets": {}}

    shard_names = _list_trading_shard_names_fast(save.world_uuid, storage_root)
    item_id_map = _decode_world_catalog_items(save.world_uuid, storage_root)

    cold_by_id: dict[str, dict[str, Any]] = {}
    hot_by_id: dict[str, dict[str, Any]] = {}
    markets: dict[str, Any] = {}
    meta: dict[str, Any] = {}

    for name in shard_names:
        if name.startswith("trading/traders_cold_b"):
            for rec in _decode_list_shard(save.world_uuid, name, modstorage_root):
                if isinstance(rec, dict) and rec.get("id"):
                    cold_by_id[str(rec["id"])] = rec
        elif name.startswith("trading/traders_hot_b"):
            hot_by_id.update(_decode_hot_trader_bucket(save.world_uuid, name, item_id_map, modstorage_root))
        elif name == "trading/traders_meta":
            meta = _decode_map_shard(save.world_uuid, name, modstorage_root)
        elif name.startswith("trading/markets"):
            m_data = _decode_map_shard(save.world_uuid, name, modstorage_root)
            if isinstance(m_data, dict):
                markets.update(m_data)

    traders: dict[str, dict[str, Any]] = {}
    for tid in sorted(set(cold_by_id.keys()) | set(hot_by_id.keys())):
        c = cold_by_id.get(tid) or {}
        h = hot_by_id.get(tid) or {}
        cca = c.get("ca") if isinstance(c.get("ca"), dict) else {}
        hca = h.get("ca") if isinstance(h.get("ca"), dict) else {}
        merged_ca = dict(cca)
        merged_ca.update(hca)
        inv = h.get("inventory") if isinstance(h.get("inventory"), dict) else {}
        traders[tid] = {
            "id": tid,
            "name": c.get("n") or tid,
            "archetypeID": c.get("sp") or merged_ca.get("specialtyID") or "general",
            "budget": h.get("b") or 0,
            "targetBudget": c.get("tb") or merged_ca.get("targetBudget") or 0,
            "worldRole": merged_ca.get("worldRole") or "roaming",
            "lifecycleState": merged_ca.get("lifecycleState") or "active",
            "homeSettlementID": merged_ca.get("homeSettlementID"),
            "currentSettlementID": merged_ca.get("currentSettlementID"),
            "visitCount": merged_ca.get("visitCount") or 0,
            "restockCount": merged_ca.get("restockCount") or 0,
            "inventory": inv.get("records") if isinstance(inv.get("records"), list) else [],
            "maxWeight": inv.get("maxWeight"),
        }

    return {
        "available": True,
        "meta": {
            "worldUuid": save.world_uuid,
            "saveName": save.save_name,
            "lastSavedMs": save.last_saved_ms,
            "tradingShardCount": save.trading_shard_count,
            "catalogItemsMapped": len(item_id_map),
            "traderCount": len(traders),
            "marketCount": len(markets),
            "readOnly": True,
        },
        "tradersMeta": meta,
        "traders": traders,
        "markets": markets,
    }


def find_latest_marketsense_cache() -> Optional[Path]:
    cache_dir = MARKETSENSE_REPO / "tools" / ".cache" / "results"
    if not cache_dir.is_dir():
        return None
    candidates = sorted(cache_dir.glob("*.json"), key=lambda p: p.stat().st_mtime, reverse=True)
    return candidates[0] if candidates else None


def find_ms_items_dir() -> Optional[Path]:
    for cand in (
        Path.home() / "Zomboid" / "mod_storage" / "marketsense" / "MS_Items",
        Path.home() / "Zomboid" / "Lua" / "MS_Items",
    ):
        if cand.is_dir():
            return cand
    return None


def _compact_catalog_item(it: dict[str, Any]) -> dict[str, Any]:
    av = it.get("availability") if isinstance(it.get("availability"), dict) else {}
    stock = it.get("stock") if isinstance(it.get("stock"), dict) else {}
    return {
        "fullType": str(it.get("fullType") or ""),
        "displayName": str(it.get("displayName") or it.get("fullType") or ""),
        "category": str(it.get("category") or ""),
        "subcategory": str(it.get("subcategory") or ""),
        "primary": str(it.get("primary") or ""),
        "price": float(it.get("price") or it.get("basePrice") or 0),
        "weight": float(it.get("weight") or 0),
        "rarity": str(it.get("rarity") or "Common"),
        "sourceModId": str(it.get("sourceModId") or "Vanilla"),
        "tags": list(it.get("tags") or []),
        "expandedTags": list(it.get("expandedTags") or it.get("tags") or []),
        "stock": {"min": int(stock.get("min") or 1), "max": int(stock.get("max") or 4)},
        "obtainable": av.get("obtainable") is not False,
        "blacklisted": bool(it.get("blacklisted") or it.get("policyBlocked")),
    }


def _load_ms_items_dir(ms_dir: Path) -> list[dict[str, Any]]:
    """Parse live MS_ITEMS_V2 text shards written by Project Zomboid's MarketSense runtime."""
    items: list[dict[str, Any]] = []
    for txt in sorted(ms_dir.rglob("*.txt")):
        if txt.name == "MS_ItemsIndex.txt":
            continue
        category = ""
        subcategory = ""
        cur_origin = "Vanilla"
        cur_tags: list[str] = []
        try:
            lines = txt.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            continue
        for raw_line in lines:
            line = raw_line.strip()
            if not line:
                continue
            if line.startswith("# "):
                kv = line[2:]
                if kv.startswith("category="):
                    category = kv.split("=", 1)[1].strip()
                elif kv.startswith("subcategory="):
                    subcategory = kv.split("=", 1)[1].strip()
            elif line.startswith("@origin="):
                cur_origin = line.split("=", 1)[1].strip() or "Vanilla"
            elif line.startswith("@tags="):
                cur_tags = [t.strip() for t in line.split("=", 1)[1].split("|") if t.strip()]
            elif "|" in line and not line.startswith(("#", "@")):
                parts = line.split("|")
                ft = parts[0].strip()
                if not ft:
                    continue
                price = float(parts[1]) if len(parts) > 1 and parts[1] else 1.0
                s_min = int(float(parts[2])) if len(parts) > 2 and parts[2] else 1
                s_max = int(float(parts[3])) if len(parts) > 3 and parts[3] else max(s_min, 4)
                rarity = "Common"
                for t in cur_tags:
                    if t.startswith("Rarity."):
                        rarity = t[7:]
                        break
                expanded = list(cur_tags)
                if category and category not in expanded:
                    expanded.append(category)
                items.append({
                    "fullType": ft,
                    "displayName": ft.split(".", 1)[-1],
                    "category": category,
                    "subcategory": subcategory,
                    "primary": cur_tags[0] if cur_tags else "",
                    "price": price,
                    "weight": 0.5,
                    "rarity": rarity,
                    "sourceModId": cur_origin,
                    "tags": list(cur_tags),
                    "expandedTags": expanded,
                    "stock": {"min": s_min, "max": s_max},
                    "obtainable": True,
                    "blacklisted": False,
                })
    return items


def _load_or_build_compact_cache(cache_json_path: Path) -> list[dict[str, Any]]:
    """Cache a ~1.5 MB stripped projection of the ~100 MB MarketSense cache JSON."""
    st = cache_json_path.stat()
    compact_dir = Path.home() / ".cache" / "dynamictrading_sandbox"
    compact_path = compact_dir / f"{cache_json_path.stem}_{st.st_mtime_ns}_{st.st_size}.compact.json"
    if compact_path.is_file():
        try:
            with compact_path.open("r", encoding="utf-8") as fh:
                data = json.load(fh)
            if isinstance(data, list) and data:
                return data
        except Exception:
            pass
    with cache_json_path.open("r", encoding="utf-8") as fh:
        raw = json.load(fh)
    rows = raw.get("result", {}).get("items") if isinstance(raw.get("result"), dict) else raw.get("items")
    items = [_compact_catalog_item(it) for it in (rows or []) if isinstance(it, dict) and it.get("fullType")]
    try:
        compact_dir.mkdir(parents=True, exist_ok=True)
        tmp = compact_path.with_suffix(".tmp")
        tmp.write_text(json.dumps(items, separators=(",", ":")), encoding="utf-8")
        tmp.replace(compact_path)
    except OSError:
        pass
    return items


def load_catalog_fixture(
    catalog_path: Optional[str] = None,
    prefer_ms_items: bool = False,
) -> dict[str, Any]:
    """Load the live MarketSense catalog (compact cache JSON or live MS_Items dir)."""
    if catalog_path:
        p = Path(catalog_path).expanduser().resolve()
        if p.is_dir():
            items = _load_ms_items_dir(p)
            return {"source": str(p), "format": "ms_items_v2", "items": items}
        items = _load_or_build_compact_cache(p)
        return {"source": str(p), "format": "marketsense_cache_json", "items": items}

    if prefer_ms_items:
        ms_dir = find_ms_items_dir()
        if ms_dir:
            items = _load_ms_items_dir(ms_dir)
            if items:
                return {"source": str(ms_dir), "format": "ms_items_v2", "items": items}

    cache = find_latest_marketsense_cache()
    if cache:
        items = _load_or_build_compact_cache(cache)
        return {"source": str(cache), "format": "marketsense_cache_json", "items": items}

    ms_dir = find_ms_items_dir()
    if ms_dir:
        items = _load_ms_items_dir(ms_dir)
        return {"source": str(ms_dir), "format": "ms_items_v2", "items": items}

    raise FileNotFoundError(
        "No live MarketSense catalog found. Run MarketSense offline scan or pass --catalog PATH."
    )
