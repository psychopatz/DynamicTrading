#!/usr/bin/env python3
"""trading_sandbox_gui — Interactive Save-as-Fixture Trade, Convo & Trace Workbench.

Runs 100% real DynamicTrading + PsychopatzCore Lua directly from disk in an
isolated Lua 5.1 sandbox worker. Strictly read-only against save files and
ModStorage; all trades, spawns, restocks, settlements, and conversations live in RAM.
"""
from __future__ import annotations

from pathlib import Path
import queue
import sys
import threading
import tkinter as tk
from tkinter import filedialog, messagebox, ttk
from typing import Any, Optional

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

from save_loader import (  # noqa: E402
    SaveInfo,
    list_saves,
    load_catalog_fixture,
    load_live_save_trading_state,
)
from trading_sandbox import TradingSandboxClient  # noqa: E402

# High-contrast dark slate palette matching convo_sandbox_gui.py
BG = "#12161d"
PANEL = "#1a1f29"
PANEL_ALT = "#242b38"
INPUT_BG = "#202734"
HOVER = "#313b4d"
BORDER = "#364154"
TEXT = "#eef2f8"
MUTED = "#a3b1c6"
ACCENT = "#58a6ff"
GREEN = "#4ade80"
AMBER = "#fbbf24"
RED = "#f87171"
PURPLE = "#c084fc"
TEAL = "#2dd4bf"

SPAWNER_CHIPS = ("All", "Food", "Meds", "Weapons", "Bags", "Coolers", "Luxury", "Junk")


class TradingSandboxGUI:
    def __init__(
        self,
        root: tk.Tk,
        initial_save: Optional[str] = None,
        initial_catalog: Optional[str] = None,
    ) -> None:
        self.root = root
        self.root.title("DynamicTrading Sandbox — Trade, Convo, Trace & Benchmark (Live Mod Lua)")
        self.root.geometry("1480x880")
        self.root.minsize(1200, 720)
        self.root.configure(bg=BG)

        self.saves: list[SaveInfo] = []
        self.client: Optional[TradingSandboxClient] = None
        self.catalog_meta: dict[str, Any] = {}
        self.save_state: dict[str, Any] = {}
        self.traders: list[dict[str, Any]] = []
        self.settlements: list[dict[str, Any]] = []
        self.active_trader_id: Optional[str] = None
        self.trade_state: Optional[dict[str, Any]] = None
        self.buy_cart: dict[str, int] = {}
        self.sell_cart: dict[str, int] = {}
        self.chat_logs: dict[str, list[tuple[str, str]]] = {}
        self.convo_choices: list[dict[str, Any]] = []
        self.search_hits: list[dict[str, Any]] = []
        self.archetype_ids: list[str] = []

        self.worker_lock = threading.Lock()
        self.ui_queue: queue.Queue[tuple[str, Any]] = queue.Queue()
        self._after_id: Optional[str] = None
        self._search_debounce_id: Optional[str] = None
        self._ac_debounce_id: Optional[str] = None
        self._ac_icons: dict[str, tk.PhotoImage] = {}
        self._ac_items: list[dict[str, Any]] = []
        self._sashes_initialized = False
        self._closing = False
        self._initial_save = initial_save
        self.custom_catalog_path: Optional[str] = initial_catalog

        # Tk variables (always read/written strictly on main thread)
        self.save_var = tk.StringVar()
        self.catalog_mode_var = tk.StringVar(value="Auto (Latest Cache)")
        self.status_var = tk.StringVar(value="Booting real-Lua DynamicTrading sandbox...")
        self.spawn_arch_var = tk.StringVar(value="medic")
        self.spawn_role_var = tk.StringVar(value="roaming")
        self.spawn_settlement_var = tk.StringVar(value="commercial")
        self.route_profile_var = tk.StringVar(value="farm")
        self.gift_shortfall_var = tk.BooleanVar(value=False)

        self.active_chip_var = tk.StringVar(value="All")
        self.item_search_var = tk.StringVar()
        self.search_result_var = tk.StringVar()
        self.item_cond_var = tk.StringVar(value="Pristine")
        self.chat_input_var = tk.StringVar()
        self.convo_channel_var = tk.StringVar(value="In-Person")
        self.convo_role_var = tk.StringVar(value="Merchant")

        self.rolls_var = tk.IntVar(value=5)
        self.trace_item_var = tk.StringVar(value="Base.HairDyeRare")
        self.sim_arch_var = tk.StringVar(value="medic")
        self.sim_days_var = tk.IntVar(value=30)

        self._configure_styles()
        self._build_layout()
        self.root.protocol("WM_DELETE_WINDOW", self._on_close)
        self._after_id = self.root.after(50, self._drain_queue)
        self._boot_async()

    def _configure_styles(self) -> None:
        style = ttk.Style()
        try:
            style.theme_use("clam")
        except tk.TclError:
            pass
        style.configure(".", background=BG, foreground=TEXT, fieldbackground=INPUT_BG, bordercolor=BORDER)
        style.configure("TFrame", background=BG)
        style.configure("Panel.TFrame", background=PANEL)
        style.configure("Alt.TFrame", background=PANEL_ALT)
        style.configure("TLabel", background=BG, foreground=TEXT, font=("Sans", 10))
        style.configure("Panel.TLabel", background=PANEL, foreground=TEXT, font=("Sans", 10))
        style.configure("Alt.TLabel", background=PANEL_ALT, foreground=TEXT, font=("Sans", 10))
        style.configure("Muted.TLabel", background=PANEL, foreground=MUTED, font=("Sans", 9))
        style.configure("Title.TLabel", background=PANEL, foreground=TEXT, font=("Sans", 10, "bold"))
        style.configure("TButton", background=PANEL_ALT, foreground=TEXT, borderwidth=1, padding=(7, 3))
        style.map("TButton", background=[("active", HOVER)])
        style.configure("Chip.TButton", background=INPUT_BG, foreground=MUTED, borderwidth=1, padding=(6, 2), font=("Sans", 8, "bold"))
        style.map("Chip.TButton", background=[("active", HOVER)])
        style.configure("StockChip.TButton", background="#102418", foreground="#86efac", borderwidth=1, padding=(6, 2), font=("Sans", 8, "bold"))
        style.map("StockChip.TButton", background=[("active", "#183825")])
        style.configure("ChipActive.TButton", background=ACCENT, foreground="#0b1017", borderwidth=1, padding=(6, 2), font=("Sans", 8, "bold"))
        style.configure("Accent.TButton", background=ACCENT, foreground="#0b1017", font=("Sans", 9, "bold"), padding=(9, 4))
        style.map("Accent.TButton", background=[("active", "#79b8ff")])
        style.configure("Green.TButton", background=GREEN, foreground="#09150d", font=("Sans", 10, "bold"), padding=(12, 4))
        style.map("Green.TButton", background=[("active", "#86efac")])
        style.configure("TCheckbutton", background=PANEL_ALT, foreground=TEXT)
        style.configure("TNotebook", background=BG, borderwidth=0)
        style.configure("TNotebook.Tab", background=PANEL_ALT, foreground=MUTED, padding=(14, 7), font=("Sans", 10, "bold"))
        style.map("TNotebook.Tab", background=[("selected", PANEL)], foreground=[("selected", TEXT)])
        style.configure("Treeview", background=INPUT_BG, foreground=TEXT, fieldbackground=INPUT_BG, rowheight=22, borderwidth=0)
        style.configure("Treeview.Heading", background=PANEL_ALT, foreground=TEXT, font=("Sans", 9, "bold"), relief="flat")
        style.map("Treeview", background=[("selected", "#294166")], foreground=[("selected", TEXT)])
        style.configure("TCombobox", fieldbackground=INPUT_BG, background=PANEL_ALT, foreground=TEXT, arrowcolor=TEXT)
        style.map("TCombobox", fieldbackground=[("readonly", INPUT_BG)], selectbackground=[("readonly", INPUT_BG)], selectforeground=[("readonly", TEXT)])

    def _build_layout(self) -> None:
        # Compact top bar
        top = ttk.Frame(self.root, style="Panel.TFrame", padding=(10, 6))
        top.pack(fill=tk.X, padx=8, pady=(8, 4))

        ttk.Label(top, text="Save:", style="Panel.TLabel").pack(side=tk.LEFT)
        self.save_combo = ttk.Combobox(top, textvariable=self.save_var, state="readonly", width=28)
        self.save_combo.pack(side=tk.LEFT, padx=(6, 10))

        ttk.Label(top, text="Catalog:", style="Panel.TLabel").pack(side=tk.LEFT)
        self.cat_combo = ttk.Combobox(
            top,
            textvariable=self.catalog_mode_var,
            state="readonly",
            values=("Auto (Latest Cache)", "Live MS_Items", "Custom Path..."),
            width=18,
        )
        self.cat_combo.pack(side=tk.LEFT, padx=(6, 8))
        self.cat_combo.bind("<<ComboboxSelected>>", self._on_catalog_mode_change)

        ttk.Button(top, text="Reload Mod Lua", style="Accent.TButton", command=self._reload_fixture).pack(side=tk.LEFT, padx=(2, 8))
        ttk.Button(top, text="Run Perf & Save Benchmark", command=self._run_benchmark).pack(side=tk.LEFT)

        self.runtime_badge = tk.Label(top, text="LIVE MOD LUA", bg="#1f3a2c", fg=GREEN, font=("Sans", 8, "bold"), padx=8, pady=3)
        self.runtime_badge.pack(side=tk.RIGHT)
        tk.Label(top, text="READ-ONLY", bg="#2c2438", fg=PURPLE, font=("Sans", 8, "bold"), padx=8, pady=3).pack(side=tk.RIGHT, padx=(0, 6))

        self.nb = ttk.Notebook(self.root)
        self.nb.pack(fill=tk.BOTH, expand=True, padx=8, pady=4)

        self.tab_workbench = ttk.Frame(self.nb, style="Panel.TFrame", padding=8)
        self.tab_settlements = ttk.Frame(self.nb, style="Panel.TFrame", padding=10)
        self.tab_audit = ttk.Frame(self.nb, style="Panel.TFrame", padding=10)

        self.nb.add(self.tab_workbench, text="1. Trade, Convo & Trace")
        self.nb.add(self.tab_settlements, text="2. Settlements, Grades & Benchmark")
        self.nb.add(self.tab_audit, text="3. Pool Coverage & Item Tracer")

        self._build_workbench_tab()
        self._build_settlements_tab()
        self._build_audit_tab()

        bar = ttk.Frame(self.root, style="Panel.TFrame", padding=(10, 4))
        bar.pack(fill=tk.X, padx=8, pady=(0, 8))
        ttk.Label(bar, textvariable=self.status_var, style="Muted.TLabel").pack(side=tk.LEFT)

    # ------------------------------------------------------------------
    # TAB 1: DYNAMIC RESPONSIVE TRADE WORKBENCH + SPAWNER + CONVO + TRACE
    # ------------------------------------------------------------------
    def _build_workbench_tab(self) -> None:
        self.outer_pane = ttk.PanedWindow(self.tab_workbench, orient=tk.HORIZONTAL)
        self.outer_pane.pack(fill=tk.BOTH, expand=True)

        # LEFT COLUMN: Trader Roster + Spawn Trader
        left = ttk.Frame(self.outer_pane, style="Panel.TFrame", padding=(0, 0, 5, 0))
        ttk.Label(left, text="Traders", style="Title.TLabel").pack(anchor=tk.W, pady=(0, 4))

        tr_wrap = ttk.Frame(left, style="Panel.TFrame")
        tr_wrap.pack(fill=tk.BOTH, expand=True)
        self.trader_tree = ttk.Treeview(tr_wrap, columns=("name", "arch", "cash"), show="headings", height=14)
        self.trader_tree.heading("name", text="Name")
        self.trader_tree.heading("arch", text="Specialty")
        self.trader_tree.heading("cash", text="Cash")
        self.trader_tree.column("name", width=108, minwidth=75, stretch=True, anchor=tk.W)
        self.trader_tree.column("arch", width=76, minwidth=60, stretch=False, anchor=tk.W)
        self.trader_tree.column("cash", width=56, minwidth=48, stretch=False, anchor=tk.E)
        tr_sb = ttk.Scrollbar(tr_wrap, orient=tk.VERTICAL, command=self.trader_tree.yview)
        self.trader_tree.configure(yscrollcommand=tr_sb.set)
        self.trader_tree.pack(side=tk.LEFT, fill=tk.BOTH, expand=True)
        tr_sb.pack(side=tk.RIGHT, fill=tk.Y)
        self.trader_tree.bind("<<TreeviewSelect>>", self._on_trader_selected)

        spawn_box = tk.Frame(left, bg=PANEL_ALT, highlightbackground=BORDER, highlightthickness=1, padx=8, pady=7)
        spawn_box.pack(fill=tk.X, pady=(6, 0))
        spawn_box.columnconfigure(1, weight=1)
        tk.Label(spawn_box, text="Spawn Test Trader", bg=PANEL_ALT, fg=TEXT, font=("Sans", 9, "bold")).grid(row=0, column=0, columnspan=2, sticky="w", pady=(0, 4))

        tk.Label(spawn_box, text="Specialty:", bg=PANEL_ALT, fg=MUTED, font=("Sans", 9)).grid(row=1, column=0, sticky="w", pady=2, padx=(0, 6))
        self.spawn_arch_combo = ttk.Combobox(spawn_box, textvariable=self.spawn_arch_var, state="readonly", width=12)
        self.spawn_arch_combo.grid(row=1, column=1, sticky="ew", pady=2)

        tk.Label(spawn_box, text="Role:", bg=PANEL_ALT, fg=MUTED, font=("Sans", 9)).grid(row=2, column=0, sticky="w", pady=2, padx=(0, 6))
        ttk.Combobox(spawn_box, textvariable=self.spawn_role_var, state="readonly", values=("roaming", "resident"), width=12).grid(row=2, column=1, sticky="ew", pady=2)

        tk.Label(spawn_box, text="Home:", bg=PANEL_ALT, fg=MUTED, font=("Sans", 9)).grid(row=3, column=0, sticky="w", pady=2, padx=(0, 6))
        ttk.Combobox(
            spawn_box,
            textvariable=self.spawn_settlement_var,
            state="readonly",
            values=("refugee", "farm", "industrial", "military", "commercial"),
            width=12,
        ).grid(row=3, column=1, sticky="ew", pady=2)

        ttk.Button(spawn_box, text="+ Spawn Trader", style="Accent.TButton", command=self._spawn_trader).grid(row=4, column=0, columnspan=2, sticky="ew", pady=(6, 0))
        self.outer_pane.add(left, weight=2)

        # CENTER COLUMN: Responsive Trade Header + Dual Tables + Barter + Spawner
        center = ttk.Frame(self.outer_pane, style="Panel.TFrame", padding=(4, 0, 4, 0))

        # 2-row non-clipping header
        hdr = tk.Frame(center, bg=PANEL_ALT, highlightbackground=BORDER, highlightthickness=1, padx=8, pady=6)
        hdr.pack(fill=tk.X, pady=(0, 6))
        self.trader_title_lbl = tk.Label(hdr, text="Select a trader", bg=PANEL_ALT, fg=TEXT, font=("Sans", 10, "bold"), anchor="w", justify=tk.LEFT)
        self.trader_title_lbl.pack(fill=tk.X)

        hdr_mid = tk.Frame(hdr, bg=PANEL_ALT)
        hdr_mid.pack(fill=tk.X, pady=(2, 4))
        self.trader_stats_lbl = tk.Label(hdr_mid, text="Cash: -- | Carry: -- | Settlement: --", bg=PANEL_ALT, fg=MUTED, font=("Sans", 9), anchor="w", justify=tk.LEFT)
        self.trader_stats_lbl.pack(fill=tk.X)

        hdr_act = tk.Frame(hdr, bg=PANEL_ALT)
        hdr_act.pack(fill=tk.X)
        tk.Label(hdr_act, text="Route:", bg=PANEL_ALT, fg=MUTED, font=("Sans", 9)).pack(side=tk.LEFT, padx=(0, 4))
        ttk.Combobox(
            hdr_act,
            textvariable=self.route_profile_var,
            state="readonly",
            values=("refugee", "farm", "industrial", "military", "commercial"),
            width=11,
        ).pack(side=tk.LEFT, padx=(0, 6))
        ttk.Button(hdr_act, text="Route Visit", command=self._route_visit_active_trader).pack(side=tk.LEFT, padx=(0, 6))
        ttk.Button(hdr_act, text="Restock (+48h)", command=self._restock_active_trader).pack(side=tk.LEFT)

        # Compact 2-row Standing + 12-Feeling Test Strip (never clips 12-Audit button!)
        hdr_soc = tk.Frame(hdr, bg=PANEL_ALT)
        hdr_soc.pack(fill=tk.X, pady=(4, 0))
        tk.Label(hdr_soc, text="Standing:", bg=PANEL_ALT, fg=MUTED, font=("Sans", 8)).pack(side=tk.LEFT, padx=(0, 3))
        for label, preset in (("Hostile", "hostile"), ("Stranger", "stranger"), ("Regular", "regular"), ("Favorite", "favorite")):
            ttk.Button(hdr_soc, text=label, style="Chip.TButton", command=lambda p=preset: self._set_standing(p)).pack(side=tk.LEFT, padx=(0, 2))
        hdr_feel = tk.Frame(hdr, bg=PANEL_ALT)
        hdr_feel.pack(fill=tk.X, pady=(3, 0))
        tk.Label(hdr_feel, text="Feeling:", bg=PANEL_ALT, fg=MUTED, font=("Sans", 8)).pack(side=tk.LEFT, padx=(0, 3))
        self.feeling_test_var = tk.StringVar(value="happy")
        ttk.Combobox(
            hdr_feel,
            textvariable=self.feeling_test_var,
            state="readonly",
            values=("happy", "grateful", "flirty", "proud", "sad", "afraid", "guilty", "annoyed", "angry", "disgust", "suspicious", "calm"),
            width=11,
        ).pack(side=tk.LEFT, padx=(0, 4))
        ttk.Button(hdr_feel, text="Set", style="Chip.TButton", command=self._set_feeling).pack(side=tk.LEFT, padx=(0, 4))
        ttk.Button(hdr_feel, text="12-Audit", style="Chip.TButton", command=self._run_feeling_audit).pack(side=tk.LEFT)

        # Pack bottom controls FIRST so tables shrink gracefully without ever clipping bottom strips!
        spawner = tk.Frame(center, bg=PANEL_ALT, highlightbackground=BORDER, highlightthickness=1, padx=8, pady=6)
        spawner.pack(side=tk.BOTTOM, fill=tk.X, pady=(5, 0))

        # Spawner Row 1: Wallet + Quick buttons
        s_top = tk.Frame(spawner, bg=PANEL_ALT)
        s_top.pack(fill=tk.X, pady=(0, 4))
        self.player_wallet_lbl = tk.Label(s_top, text="Cash: $1500 | Bag: 0.0 / 50.0", bg=PANEL_ALT, fg=GREEN, font=("Sans", 9, "bold"))
        self.player_wallet_lbl.pack(side=tk.LEFT)
        ttk.Button(s_top, text="Clear Bag", command=self._clear_player_bag).pack(side=tk.RIGHT, padx=(3, 0))
        ttk.Button(s_top, text="$0 Cash", command=lambda: self._set_money(0)).pack(side=tk.RIGHT, padx=(3, 0))
        ttk.Button(s_top, text="+$5k", command=lambda: self._give_money(5000)).pack(side=tk.RIGHT, padx=(3, 0))
        ttk.Button(s_top, text="+$500", command=lambda: self._give_money(500)).pack(side=tk.RIGHT, padx=(3, 0))
        ttk.Button(s_top, text="+ Kit", command=self._give_upgrade_kit).pack(side=tk.RIGHT, padx=(3, 0))

        # Spawner Row 2: Responsive 8-column equal-width chip grid (all 8 chips ALWAYS visible)
        chips_row = tk.Frame(spawner, bg=PANEL_ALT)
        chips_row.pack(fill=tk.X, pady=(0, 5))
        self.chip_buttons: dict[str, ttk.Button] = {}
        for idx, chip in enumerate(SPAWNER_CHIPS):
            chips_row.columnconfigure(idx, weight=1, uniform="chips")
            btn = ttk.Button(
                chips_row,
                text=chip,
                style="ChipActive.TButton" if chip == "All" else "Chip.TButton",
                command=lambda c=chip: self._select_chip(c),
            )
            btn.grid(row=0, column=idx, sticky="ew", padx=(0 if idx == 0 else 2, 0))
            self.chip_buttons[chip] = btn

        # Spawner Row 3a: Filter + stretching Result combobox
        s_find = tk.Frame(spawner, bg=PANEL_ALT)
        s_find.pack(fill=tk.X, pady=(0, 4))
        s_find.columnconfigure(2, weight=1)
        tk.Label(s_find, text="Filter:", bg=PANEL_ALT, fg=MUTED, font=("Sans", 9)).grid(row=0, column=0, sticky="w", padx=(0, 4))
        search_ent = tk.Entry(s_find, textvariable=self.item_search_var, width=14, bg=INPUT_BG, fg=TEXT, insertbackground=TEXT, relief="flat")
        search_ent.grid(row=0, column=1, sticky="w", padx=(0, 6), ipady=3)
        search_ent.bind("<KeyRelease>", self._on_search_key)
        search_ent.bind("<Return>", lambda _e: self._search_catalog())
        self.search_combo = ttk.Combobox(s_find, textvariable=self.search_result_var, state="readonly")
        self.search_combo.grid(row=0, column=2, sticky="ew")

        # Spawner Row 3b: Condition + 1-click spawn actions (+1 / +5 / +20 Glut) — NEVER clipped!
        s_give = tk.Frame(spawner, bg=PANEL_ALT)
        s_give.pack(fill=tk.X)
        tk.Label(s_give, text="Condition:", bg=PANEL_ALT, fg=MUTED, font=("Sans", 9)).pack(side=tk.LEFT, padx=(0, 4))
        ttk.Combobox(s_give, textvariable=self.item_cond_var, state="readonly", values=("Pristine", "Damaged", "Rotten"), width=9).pack(side=tk.LEFT)
        ttk.Button(s_give, text="+20 Glut", command=lambda: self._give_selected_item(20)).pack(side=tk.RIGHT, padx=(4, 0))
        ttk.Button(s_give, text="+5", width=4, command=lambda: self._give_selected_item(5)).pack(side=tk.RIGHT, padx=(4, 0))
        ttk.Button(s_give, text="+1 Item", style="Accent.TButton", command=lambda: self._give_selected_item(1)).pack(side=tk.RIGHT, padx=(4, 0))

        # Barter Strip (2 clean rows so Gift shortfall & Execute Barter never clip)
        barter = tk.Frame(center, bg=PANEL_ALT, highlightbackground=BORDER, highlightthickness=1, padx=8, pady=5)
        barter.pack(side=tk.BOTTOM, fill=tk.X, pady=(5, 0))
        self.cart_summary_lbl = tk.Label(barter, text="Cart: Buy $0 | Sell $0 | Even Barter ($0)", bg=PANEL_ALT, fg=TEXT, font=("Sans", 9, "bold"), anchor="w")
        self.cart_summary_lbl.pack(fill=tk.X, pady=(0, 3))
        b_btns = tk.Frame(barter, bg=PANEL_ALT)
        b_btns.pack(fill=tk.X)
        ttk.Checkbutton(b_btns, text="Gift shortfall", variable=self.gift_shortfall_var).pack(side=tk.LEFT)
        ttk.Button(b_btns, text="Execute Barter", style="Green.TButton", command=self._execute_barter).pack(side=tk.RIGHT, padx=(5, 0))
        ttk.Button(b_btns, text="Give as Gift", style="Accent.TButton", command=self._give_selected_as_gift).pack(side=tk.RIGHT, padx=(5, 0))
        ttk.Button(b_btns, text="Clear Cart", command=self._clear_cart).pack(side=tk.RIGHT)

        # Dual Trade Tables (dynamically share all remaining vertical & horizontal space)
        self.tables_pane = ttk.PanedWindow(center, orient=tk.HORIZONTAL)
        self.tables_pane.pack(fill=tk.BOTH, expand=True)

        # Trader Stock table + scrollbar
        t_frame = ttk.Frame(self.tables_pane, style="Panel.TFrame", padding=(0, 0, 3, 0))
        t_bar = ttk.Frame(t_frame, style="Panel.TFrame")
        t_bar.pack(fill=tk.X, pady=(0, 3))
        ttk.Label(t_bar, text="TRADER STOCK", style="Title.TLabel").pack(side=tk.LEFT)
        ttk.Button(t_bar, text="+1", width=3, command=lambda: self._adjust_buy_cart(1)).pack(side=tk.RIGHT, padx=(2, 0))
        ttk.Button(t_bar, text="-1", width=3, command=lambda: self._adjust_buy_cart(-1)).pack(side=tk.RIGHT)
        t_wrap = ttk.Frame(t_frame, style="Panel.TFrame")
        t_wrap.pack(fill=tk.BOTH, expand=True)
        self.stock_tree = ttk.Treeview(t_wrap, columns=("item", "qty", "price", "cart"), show="headings")
        self.stock_tree.heading("item", text="Item")
        self.stock_tree.heading("qty", text="Qty")
        self.stock_tree.heading("price", text="Buy $")
        self.stock_tree.heading("cart", text="Cart")
        self.stock_tree.column("item", width=130, minwidth=80, stretch=True, anchor=tk.W)
        self.stock_tree.column("qty", width=36, minwidth=32, stretch=False, anchor=tk.E)
        self.stock_tree.column("price", width=52, minwidth=44, stretch=False, anchor=tk.E)
        self.stock_tree.column("cart", width=38, minwidth=32, stretch=False, anchor=tk.E)
        t_sb = ttk.Scrollbar(t_wrap, orient=tk.VERTICAL, command=self.stock_tree.yview)
        self.stock_tree.configure(yscrollcommand=t_sb.set)
        self.stock_tree.pack(side=tk.LEFT, fill=tk.BOTH, expand=True)
        t_sb.pack(side=tk.RIGHT, fill=tk.Y)
        self.stock_tree.bind("<Double-1>", lambda _e: self._adjust_buy_cart(1))
        self.tables_pane.add(t_frame, weight=1)

        # Player Bag table + scrollbar
        p_frame = ttk.Frame(self.tables_pane, style="Panel.TFrame", padding=(3, 0, 0, 0))
        p_bar = ttk.Frame(p_frame, style="Panel.TFrame")
        p_bar.pack(fill=tk.X, pady=(0, 3))
        ttk.Label(p_bar, text="YOUR BAG", style="Title.TLabel").pack(side=tk.LEFT)
        ttk.Button(p_bar, text="+5", width=3, command=lambda: self._adjust_sell_cart(5)).pack(side=tk.RIGHT, padx=(2, 0))
        ttk.Button(p_bar, text="+1", width=3, command=lambda: self._adjust_sell_cart(1)).pack(side=tk.RIGHT, padx=(2, 0))
        ttk.Button(p_bar, text="-1", width=3, command=lambda: self._adjust_sell_cart(-1)).pack(side=tk.RIGHT)
        p_wrap = ttk.Frame(p_frame, style="Panel.TFrame")
        p_wrap.pack(fill=tk.BOTH, expand=True)
        self.bag_tree = ttk.Treeview(p_wrap, columns=("item", "qty", "offer", "appetite", "cart"), show="headings")
        self.bag_tree.heading("item", text="Item")
        self.bag_tree.heading("qty", text="Qty")
        self.bag_tree.heading("offer", text="Offer $")
        self.bag_tree.heading("appetite", text="Interest")
        self.bag_tree.heading("cart", text="Cart")
        self.bag_tree.column("item", width=110, minwidth=70, stretch=True, anchor=tk.W)
        self.bag_tree.column("qty", width=34, minwidth=30, stretch=False, anchor=tk.E)
        self.bag_tree.column("offer", width=50, minwidth=44, stretch=False, anchor=tk.E)
        self.bag_tree.column("appetite", width=136, minwidth=105, stretch=False, anchor=tk.W)
        self.bag_tree.column("cart", width=36, minwidth=30, stretch=False, anchor=tk.E)
        self.bag_tree.tag_configure("preferred", foreground=GREEN)
        self.bag_tree.tag_configure("wanted", foreground=TEAL)
        self.bag_tree.tag_configure("reluctant", foreground=AMBER)
        self.bag_tree.tag_configure("refused", foreground=RED)
        p_sb = ttk.Scrollbar(p_wrap, orient=tk.VERTICAL, command=self.bag_tree.yview)
        self.bag_tree.configure(yscrollcommand=p_sb.set)
        self.bag_tree.pack(side=tk.LEFT, fill=tk.BOTH, expand=True)
        p_sb.pack(side=tk.RIGHT, fill=tk.Y)
        self.bag_tree.bind("<Double-1>", lambda _e: self._adjust_sell_cart(1))
        self.tables_pane.add(p_frame, weight=1)

        self.outer_pane.add(center, weight=6)

        # RIGHT COLUMN: Vertical split — Conversation (top) + Live Trace Inspector (bottom)
        self.right_split = ttk.PanedWindow(self.outer_pane, orient=tk.VERTICAL)

        # Top: Conversation (pack Ask bar & 2-col Choices at BOTTOM first so NEVER clipped!)
        convo_box = ttk.Frame(self.right_split, style="Panel.TFrame", padding=(5, 0, 0, 4))
        c_hdr = ttk.Frame(convo_box, style="Panel.TFrame")
        c_hdr.pack(side=tk.TOP, fill=tk.X, pady=(0, 3))
        self.convo_title_lbl = ttk.Label(c_hdr, text="Conversation", style="Title.TLabel")
        self.convo_title_lbl.pack(side=tk.LEFT)
        ttk.Button(c_hdr, text="Re-open", command=self._reopen_convo).pack(side=tk.RIGHT)
        ch_cb = ttk.Combobox(c_hdr, textvariable=self.convo_channel_var, values=("In-Person", "Radio"), state="readonly", width=9)
        ch_cb.pack(side=tk.RIGHT, padx=(0, 4))
        ch_cb.bind("<<ComboboxSelected>>", self._on_channel_change)
        role_cb = ttk.Combobox(c_hdr, textvariable=self.convo_role_var, values=("Merchant", "Guard"), state="readonly", width=9)
        role_cb.pack(side=tk.RIGHT, padx=(0, 4))
        role_cb.bind("<<ComboboxSelected>>", self._on_role_change)

        ad_bar = ttk.Frame(convo_box, style="Panel.TFrame")
        ad_bar.pack(side=tk.TOP, fill=tk.X, pady=(0, 4))
        ttk.Label(ad_bar, text="Live Ads:", style="Muted.TLabel").pack(side=tk.LEFT, padx=(0, 4))
        ttk.Button(ad_bar, text="Radio Ad", style="Chip.TButton", command=self._broadcast_radio_ad).pack(side=tk.LEFT, padx=(0, 3))
        ttk.Button(ad_bar, text="Street Bark", style="Chip.TButton", command=self._trigger_street_bark).pack(side=tk.LEFT, padx=(0, 3))
        ttk.Button(ad_bar, text="Answer Ad", style="Chip.TButton", command=self._answer_radio_ad).pack(side=tk.LEFT)

        say_row = ttk.Frame(convo_box, style="Panel.TFrame")
        say_row.pack(side=tk.BOTTOM, fill=tk.X, pady=(4, 0))
        self.chat_entry = tk.Entry(say_row, textvariable=self.chat_input_var, bg=INPUT_BG, fg=TEXT, insertbackground=TEXT, relief="flat", font=("Sans", 10))
        self.chat_entry.pack(side=tk.LEFT, fill=tk.X, expand=True, ipady=4, padx=(0, 6))
        self.chat_entry.bind("<Return>", lambda _e: self._send_chat_text())
        self.chat_entry.bind("<KeyRelease>", self._on_chat_key)
        ttk.Button(say_row, text="Ask", style="Accent.TButton", command=self._send_chat_text).pack(side=tk.RIGHT)

        # Live Icon-Backed Autocomplete / Autocorrect Strip (1-to-1 Core PsychopatzSemanticAutocomplete)
        self.ac_frame = ttk.Frame(convo_box, style="Panel.TFrame")
        self.ac_frame.pack(side=tk.BOTTOM, fill=tk.X, pady=(3, 0))

        self.choices_frame = ttk.Frame(convo_box, style="Panel.TFrame")
        self.choices_frame.pack(side=tk.BOTTOM, fill=tk.X, pady=(4, 0))

        chat_wrap = ttk.Frame(convo_box, style="Panel.TFrame")
        chat_wrap.pack(fill=tk.BOTH, expand=True)
        self.chat_text = tk.Text(chat_wrap, bg=INPUT_BG, fg=TEXT, insertbackground=TEXT, wrap=tk.WORD, relief="flat", font=("Sans", 9), state=tk.DISABLED, padx=8, pady=6, height=8)
        self.chat_text.tag_configure("player", foreground=ACCENT, font=("Sans", 9, "bold"))
        self.chat_text.tag_configure("npc", foreground=TEXT, font=("Sans", 9))
        self.chat_text.tag_configure("npc_name", foreground=GREEN, font=("Sans", 9, "bold"))
        self.chat_text.tag_configure("system", foreground=AMBER, font=("Sans", 9, "italic"))
        chat_sb = ttk.Scrollbar(chat_wrap, orient=tk.VERTICAL, command=self.chat_text.yview)
        self.chat_text.configure(yscrollcommand=chat_sb.set)
        self.chat_text.pack(side=tk.LEFT, fill=tk.BOTH, expand=True)
        chat_sb.pack(side=tk.RIGHT, fill=tk.Y)
        self.right_split.add(convo_box, weight=3)

        # Bottom: Live Trace & Telemetry Inspector + scrollbar
        trace_box = ttk.Frame(self.right_split, style="Panel.TFrame", padding=(5, 4, 0, 0))
        tr_hdr = ttk.Frame(trace_box, style="Panel.TFrame")
        tr_hdr.pack(fill=tk.X, pady=(0, 3))
        ttk.Label(tr_hdr, text="Live Subsystem Trace", style="Title.TLabel").pack(side=tk.LEFT)
        ttk.Button(tr_hdr, text="Clear", width=6, command=self._clear_trace).pack(side=tk.RIGHT)

        tr_wrap = ttk.Frame(trace_box, style="Panel.TFrame")
        tr_wrap.pack(fill=tk.BOTH, expand=True)
        self.trace_text = tk.Text(tr_wrap, bg="#0e1218", fg=TEXT, insertbackground=TEXT, wrap=tk.WORD, relief="flat", font=("Monospace", 9), state=tk.DISABLED, padx=8, pady=6, height=8)
        self.trace_text.tag_configure("SOCIAL", foreground=GREEN, font=("Monospace", 9, "bold"))
        self.trace_text.tag_configure("CARAVAN", foreground=TEAL, font=("Monospace", 9, "bold"))
        self.trace_text.tag_configure("SETTLEMENT", foreground=ACCENT, font=("Monospace", 9, "bold"))
        self.trace_text.tag_configure("GOSSIP", foreground=AMBER, font=("Monospace", 9, "bold"))
        self.trace_text.tag_configure("ECONOMY", foreground=PURPLE, font=("Monospace", 9, "bold"))
        self.trace_text.tag_configure("TRADE", foreground=ACCENT, font=("Monospace", 9, "bold"))
        self.trace_text.tag_configure("CONVO", foreground=MUTED, font=("Monospace", 9, "bold"))
        self.trace_text.tag_configure("BENCH", foreground=GREEN, font=("Monospace", 9, "bold"))
        self.trace_text.tag_configure("ADVERT", foreground=AMBER, font=("Monospace", 9, "bold"))
        self.trace_text.tag_configure("WM", foreground=TEAL, font=("Monospace", 9, "bold"))
        self.trace_text.tag_configure("HOLD", foreground=PURPLE, font=("Monospace", 9, "bold"))
        self.trace_text.tag_configure("SOURCE", foreground=ACCENT, font=("Monospace", 9, "bold"))
        self.trace_text.tag_configure("FEELING", foreground=GREEN, font=("Monospace", 9, "bold"))
        self.trace_text.tag_configure("CHANNEL", foreground=TEAL, font=("Monospace", 9, "bold"))
        self.trace_text.tag_configure("detail", foreground=TEXT, font=("Monospace", 9))
        self.trace_text.tag_configure("ms", foreground=MUTED, font=("Monospace", 8))
        trace_sb = ttk.Scrollbar(tr_wrap, orient=tk.VERTICAL, command=self.trace_text.yview)
        self.trace_text.configure(yscrollcommand=trace_sb.set)
        self.trace_text.pack(side=tk.LEFT, fill=tk.BOTH, expand=True)
        trace_sb.pack(side=tk.RIGHT, fill=tk.Y)
        self.right_split.add(trace_box, weight=2)

        self.outer_pane.add(self.right_split, weight=4)
        self.root.after(120, self._apply_initial_sashes)

    def _apply_initial_sashes(self) -> None:
        if self._closing or self._sashes_initialized:
            return
        try:
            self.root.update_idletasks()
            w = self.outer_pane.winfo_width()
            if w > 600:
                left_w = max(255, min(300, int(w * 0.19)))
                center_end = max(left_w + 540, int(w * 0.67))
                self.outer_pane.sashpos(0, left_w)
                self.outer_pane.sashpos(1, center_end)
            tw = self.tables_pane.winfo_width()
            if tw > 300:
                self.tables_pane.sashpos(0, int(tw * 0.46))
            rh = self.right_split.winfo_height()
            if rh > 300:
                self.right_split.sashpos(0, int(rh * 0.56))
            self._sashes_initialized = True
        except Exception:
            pass

    # ------------------------------------------------------------------
    # TAB 2: SETTLEMENTS SIMULATOR, GRADES & PERFORMANCE BENCHMARK
    # ------------------------------------------------------------------
    def _build_settlements_tab(self) -> None:
        paned = ttk.PanedWindow(self.tab_settlements, orient=tk.VERTICAL)
        paned.pack(fill=tk.BOTH, expand=True)

        # Top: Settlement Economy Simulator (Refugee Camp -> Post -> Hub)
        s_box = ttk.Frame(paned, style="Panel.TFrame")
        s_ctrl = ttk.Frame(s_box, style="Panel.TFrame")
        s_ctrl.pack(fill=tk.X, pady=(0, 6))
        ttk.Label(s_ctrl, text="Settlement Economies (Select a settlement & simulate PH events)", style="Title.TLabel").pack(side=tk.LEFT)
        ttk.Button(s_ctrl, text="Simulate Hostile Raid", command=lambda: self._sim_settlement("raid")).pack(side=tk.RIGHT, padx=(4, 0))
        ttk.Button(s_ctrl, text="Simulate Resident Trade Run", command=lambda: self._sim_settlement("excursion")).pack(side=tk.RIGHT, padx=(4, 0))
        ttk.Button(s_ctrl, text="Simulate PH Scavenge Haul", style="Accent.TButton", command=lambda: self._sim_settlement("scavenge")).pack(side=tk.RIGHT)

        scols = ("name", "profile", "maturity", "wealth", "treasury", "food", "med", "events")
        self.settlement_tree = ttk.Treeview(s_box, columns=scols, show="headings", height=6)
        for c, h, w in (
            ("name", "Settlement", 190), ("profile", "Profile", 90), ("maturity", "Maturity", 110),
            ("wealth", "Wealth", 70), ("treasury", "Treasury", 90), ("food", "Food %", 65),
            ("med", "Med %", 65), ("events", "Active Gossip / Events", 300),
        ):
            self.settlement_tree.heading(c, text=h)
            self.settlement_tree.column(c, width=w, anchor=tk.W if c in ("name", "profile", "maturity", "events") else tk.E)
        self.settlement_tree.pack(fill=tk.BOTH, expand=True)
        paned.add(s_box, weight=2)

        # Bottom split: Grades + Lifecycle + Benchmark summary
        bot = ttk.PanedWindow(paned, orient=tk.HORIZONTAL)

        g_box = ttk.Frame(bot, style="Panel.TFrame", padding=(0, 6, 6, 0))
        g_ctrl = ttk.Frame(g_box, style="Panel.TFrame")
        g_ctrl.pack(fill=tk.X, pady=(0, 4))
        ttk.Label(g_ctrl, text="Commerce Grade 1-4 Curve", style="Title.TLabel").pack(side=tk.LEFT)
        ttk.Button(g_ctrl, text="Refresh", command=self._run_grade_audit).pack(side=tk.RIGHT)
        self.grade_tree = ttk.Treeview(g_box, columns=("cat", "g1", "g2", "g3", "g4", "tot"), show="headings", height=9)
        for c, h, w in (("cat", "Category", 110), ("g1", "G1", 55), ("g2", "G2", 55), ("g3", "G3", 55), ("g4", "G4", 55), ("tot", "Total", 60)):
            self.grade_tree.heading(c, text=h)
            self.grade_tree.column(c, width=w, anchor=tk.W if c == "cat" else tk.E)
        self.grade_tree.pack(fill=tk.BOTH, expand=True)
        bot.add(g_box, weight=2)

        b_box = ttk.Frame(bot, style="Panel.TFrame", padding=(6, 6, 0, 0))
        b_ctrl = ttk.Frame(b_box, style="Panel.TFrame")
        b_ctrl.pack(fill=tk.X, pady=(0, 4))
        ttk.Label(b_ctrl, text="Performance & PZS1 Save-Size Benchmark", style="Title.TLabel").pack(side=tk.LEFT)
        ttk.Button(b_ctrl, text="Run Benchmark", style="Accent.TButton", command=self._run_benchmark).pack(side=tk.RIGHT)
        self.bench_text = tk.Text(b_box, bg="#0e1218", fg=TEXT, relief="flat", font=("Monospace", 9), height=9, padx=8, pady=8)
        self.bench_text.pack(fill=tk.BOTH, expand=True)
        self.bench_text.insert(tk.END, "Click 'Run Benchmark' to measure live Snapshot, Restock, MarketFlow latency & PZS1 serialized bytes.\n")
        bot.add(b_box, weight=3)

        paned.add(bot, weight=3)

    # ------------------------------------------------------------------
    # TAB 3: POOL COVERAGE AUDIT & ITEM TRACER
    # ------------------------------------------------------------------
    def _make_card(self, parent: tk.Widget, title: str) -> tk.Label:
        frame = tk.Frame(parent, bg=PANEL_ALT, highlightbackground=BORDER, highlightthickness=1, padx=10, pady=6)
        frame.pack(side=tk.LEFT, fill=tk.X, expand=True, padx=4)
        tk.Label(frame, text=title, bg=PANEL_ALT, fg=MUTED, font=("Sans", 8, "bold")).pack(anchor=tk.W)
        val = tk.Label(frame, text="--", bg=PANEL_ALT, fg=TEXT, font=("Sans", 12, "bold"))
        val.pack(anchor=tk.W, pady=(2, 0))
        return val

    def _build_audit_tab(self) -> None:
        ctrl = ttk.Frame(self.tab_audit, style="Panel.TFrame")
        ctrl.pack(fill=tk.X, pady=(0, 8))
        ttk.Button(ctrl, text="Run Full Coverage Audit", style="Accent.TButton", command=self._run_audit).pack(side=tk.LEFT)
        ttk.Label(ctrl, text="Rolls / merchant:", style="Panel.TLabel").pack(side=tk.LEFT, padx=(12, 4))
        tk.Spinbox(ctrl, from_=0, to=25, textvariable=self.rolls_var, width=4, bg=INPUT_BG, fg=TEXT, insertbackground=TEXT, relief="flat").pack(side=tk.LEFT)
        self.audit_catalog_lbl = ttk.Label(ctrl, text="", style="Muted.TLabel")
        self.audit_catalog_lbl.pack(side=tk.RIGHT)

        cards = ttk.Frame(self.tab_audit, style="Panel.TFrame")
        cards.pack(fill=tk.X, pady=(0, 8))
        self.card_dead = self._make_card(cards, "DEAD SELECTORS")
        self.card_sell = self._make_card(cards, "SPECIALIST SELLABLE")
        self.card_buy = self._make_card(cards, "BUYABLE (REALISTIC)")
        self.card_leaks = self._make_card(cards, "QUARANTINE LEAKS")
        self.card_rolls = self._make_card(cards, "ROLL ISSUES")

        paned = ttk.PanedWindow(self.tab_audit, orient=tk.VERTICAL)
        paned.pack(fill=tk.BOTH, expand=True)

        top_box = ttk.Frame(paned, style="Panel.TFrame")
        ttk.Label(top_box, text="Archetype Pool Coverage (double-click to spawn in Workbench)", style="Title.TLabel").pack(anchor=tk.W, pady=(0, 4))
        self.audit_tree = ttk.Treeview(top_box, columns=("id", "label", "pool", "sells", "prefers", "accepts"), show="headings", height=10)
        for c, h, w in (("id", "ID", 130), ("label", "Label", 180), ("pool", "Pool", 80), ("sells", "Sells", 90), ("prefers", "Buys (Pref)", 100), ("accepts", "Buys (Acc)", 100)):
            self.audit_tree.heading(c, text=h)
            self.audit_tree.column(c, width=w, anchor=tk.E if c in ("sells", "prefers", "accepts") else tk.W)
        self.audit_tree.pack(fill=tk.BOTH, expand=True)
        self.audit_tree.bind("<Double-1>", self._on_audit_spawn_dblclick)
        paned.add(top_box, weight=3)

        bot_box = ttk.Frame(paned, style="Panel.TFrame", padding=(0, 6, 0, 0))
        t_row = ttk.Frame(bot_box, style="Panel.TFrame")
        t_row.pack(fill=tk.X, pady=(0, 4))
        ttk.Label(t_row, text="Item Tracer:", style="Title.TLabel").pack(side=tk.LEFT)
        ent = tk.Entry(t_row, textvariable=self.trace_item_var, width=28, bg=INPUT_BG, fg=TEXT, insertbackground=TEXT, relief="flat")
        ent.pack(side=tk.LEFT, padx=(8, 6), ipady=3)
        ent.bind("<Return>", lambda _e: self._run_trace_item())
        ttk.Button(t_row, text="Trace Who Sells / Buys", style="Accent.TButton", command=self._run_trace_item).pack(side=tk.LEFT)
        for ft in ("Base.Apple", "Base.Bag_ALICEpack", "Base.HairDyeRare", "Base.Katana"):
            ttk.Button(t_row, text=ft.split(".", 1)[-1], command=lambda x=ft: (self.trace_item_var.set(x), self._run_trace_item())).pack(side=tk.LEFT, padx=(6, 0))

        self.audit_log = tk.Text(bot_box, bg=INPUT_BG, fg=TEXT, insertbackground=TEXT, relief="flat", height=8, font=("Monospace", 9))
        self.audit_log.pack(fill=tk.BOTH, expand=True)
        paned.add(bot_box, weight=2)

    # ------------------------------------------------------------------
    # ASYNC WORKER COORDINATION
    # ------------------------------------------------------------------
    def _on_catalog_mode_change(self, _evt: Any = None) -> None:
        if self.catalog_mode_var.get() == "Custom Path...":
            chosen = filedialog.askopenfilename(title="Select MarketSense Cache JSON", filetypes=[("JSON", "*.json"), ("All", "*.*")])
            if chosen:
                self.custom_catalog_path = chosen
            else:
                self.catalog_mode_var.set("Auto (Latest Cache)")

    def _run_bg(self, label: str, fn: Any, tag: str) -> None:
        self.status_var.set(label)

        def _worker() -> None:
            try:
                with self.worker_lock:
                    res = fn()
                self.ui_queue.put((tag, res))
            except Exception as exc:
                self.ui_queue.put(("ERROR", f"{label}: {exc}"))

        threading.Thread(target=_worker, daemon=True).start()

    def _boot_async(self) -> None:
        mode = self.catalog_mode_var.get()
        cat_path = self.custom_catalog_path if mode == "Custom Path..." else None
        prefer_ms = mode == "Live MS_Items"
        initial_save = self._initial_save

        def _boot() -> dict[str, Any]:
            saves = list_saves()
            save_sel = initial_save
            if not save_sel and saves:
                picked = next((s for s in saves if s.trading_shard_count > 0), saves[0])
                save_sel = picked.save_name
            return self._load_session(saves, save_sel, cat_path, prefer_ms)

        self._run_bg("Loading real mod Lua, live save & catalog...", _boot, "BOOT_DONE")

    def _reload_fixture(self) -> None:
        label = self.save_var.get()
        save_sel = label.split(" | ", 1)[0].strip() if " | " in label else (label or None)
        mode = self.catalog_mode_var.get()
        cat_path = self.custom_catalog_path if mode == "Custom Path..." else None
        prefer_ms = mode == "Live MS_Items"
        self.buy_cart.clear()
        self.sell_cart.clear()
        self.chat_logs.clear()

        def _reload() -> dict[str, Any]:
            saves = list_saves()
            return self._load_session(saves, save_sel, cat_path, prefer_ms)

        self._run_bg("Reloading real mod Lua from disk & save fixture...", _reload, "BOOT_DONE")

    def _load_session(
        self,
        saves: list[SaveInfo],
        save_sel: Optional[str],
        cat_path: Optional[str],
        prefer_ms: bool,
    ) -> dict[str, Any]:
        catalog = load_catalog_fixture(cat_path, prefer_ms_items=prefer_ms)
        save_state = load_live_save_trading_state(save_sel, saves=saves)
        if self.client is not None:
            try:
                self.client.close()
            except Exception:
                pass
            self.client = None
        client = TradingSandboxClient(catalog["items"], save_state)
        self.client = client
        self.catalog_meta = catalog
        self.save_state = save_state

        traders = client.send({"cmd": "LIST_TRADERS"})["result"]
        if not traders:
            spawned = client.send({"cmd": "SPAWN_TRADER", "options": {"archetypeID": "medic", "worldRole": "roaming"}})["result"]
            traders = [spawned]
        first_id = traders[0]["id"]
        trade_state = client.send({"cmd": "GET_TRADE_STATE", "traderID": first_id})["result"]
        convo = client.send({"cmd": "CONVO_OPEN", "traderID": first_id})["result"]
        settlements = client.send({"cmd": "LIST_SETTLEMENTS"})["result"]
        grade = client.send({"cmd": "GRADE_AUDIT"})["result"]
        hits = client.send({"cmd": "SEARCH_CATALOG", "query": "", "category": "Bags", "limit": 40})["result"]
        return {
            "saves": saves,
            "selectedSave": save_sel,
            "loaded": client.loaded,
            "traders": traders,
            "settlements": settlements,
            "activeTraderID": first_id,
            "tradeState": trade_state,
            "convo": convo,
            "grade": grade,
            "searchHits": hits,
        }

    # ------------------------------------------------------------------
    # WORKBENCH ACTIONS
    # ------------------------------------------------------------------
    def _on_trader_selected(self, _evt: Any = None) -> None:
        if not self.client:
            return
        sel = self.trader_tree.selection()
        if not sel:
            return
        tid = str(sel[0])
        if tid == self.active_trader_id:
            return
        self.active_trader_id = tid
        self.buy_cart.clear()
        self.sell_cart.clear()

        def _load_t() -> dict[str, Any]:
            st = self.client.send({"cmd": "GET_TRADE_STATE", "traderID": tid})["result"]  # type: ignore[union-attr]
            cv = self.client.send({"cmd": "CONVO_OPEN", "traderID": tid})["result"]  # type: ignore[union-attr]
            return {"tradeState": st, "convo": cv}

        self._run_bg(f"Opening trader '{tid}'...", _load_t, "TRADER_OPENED")

    def _spawn_trader(self) -> None:
        if not self.client:
            return
        opts = {
            "archetypeID": self.spawn_arch_var.get() or "medic",
            "worldRole": self.spawn_role_var.get() or "roaming",
            "profileID": self.spawn_settlement_var.get() or "commercial",
        }
        self.buy_cart.clear()
        self.sell_cart.clear()

        def _do() -> dict[str, Any]:
            spawned = self.client.send({"cmd": "SPAWN_TRADER", "options": opts})["result"]  # type: ignore[union-attr]
            tid = spawned["id"]
            traders = self.client.send({"cmd": "LIST_TRADERS"})["result"]  # type: ignore[union-attr]
            st = self.client.send({"cmd": "GET_TRADE_STATE", "traderID": tid})["result"]  # type: ignore[union-attr]
            cv = self.client.send({"cmd": "CONVO_OPEN", "traderID": tid})["result"]  # type: ignore[union-attr]
            return {"traders": traders, "activeTraderID": tid, "tradeState": st, "convo": cv}

        self._run_bg(f"Spawning {opts['archetypeID']} ({opts['worldRole']})...", _do, "TRADER_SPAWNED")

    def _adjust_buy_cart(self, delta: int) -> None:
        if not self.trade_state:
            return
        sel = self.stock_tree.selection()
        if not sel:
            return
        ft = str(sel[0])
        row = next((r for r in self.trade_state["items"] if r["fullType"] == ft), None)
        if not row:
            return
        max_q = int(row.get("quantity") or 0)
        nxt = max(0, min(max_q, self.buy_cart.get(ft, 0) + delta))
        if nxt == 0:
            self.buy_cart.pop(ft, None)
        else:
            self.buy_cart[ft] = nxt
        self._render_trade_tables()

    def _adjust_sell_cart(self, delta: int) -> None:
        if not self.trade_state:
            return
        sel = self.bag_tree.selection()
        if not sel:
            return
        ft = str(sel[0])
        row = next((r for r in self.trade_state["sellRows"] if r["fullType"] == ft), None)
        if not row:
            return
        if row.get("refused"):
            self.status_var.set(f"Refused {ft}: {row.get('refusedReason') or 'No'}")
            return
        max_q = int(row.get("quantity") or 0)
        if row.get("maxAcceptQty") is not None:
            max_q = min(max_q, int(row["maxAcceptQty"]))
        nxt = max(0, min(max_q, self.sell_cart.get(ft, 0) + delta))
        if nxt == 0:
            self.sell_cart.pop(ft, None)
        else:
            self.sell_cart[ft] = nxt
        self._render_trade_tables()

    def _clear_cart(self) -> None:
        self.buy_cart.clear()
        self.sell_cart.clear()
        self._render_trade_tables()

    def _set_standing(self, preset: str) -> None:
        if not self.client or not self.active_trader_id:
            return
        tid = self.active_trader_id

        def _do() -> dict[str, Any]:
            res = self.client.send({"cmd": "SET_STANDING", "traderID": tid, "preset": preset})["result"]  # type: ignore[union-attr]
            cv = self.client.send({"cmd": "CONVO_OPEN", "traderID": tid})["result"]  # type: ignore[union-attr]
            return {"res": res, "convo": cv, "traderID": tid}

        self._run_bg(f"Setting real SocialAuthority standing -> {preset}...", _do, "STANDING_DONE")

    def _set_feeling(self) -> None:
        if not self.client or not self.active_trader_id:
            return
        tid = self.active_trader_id
        feeling = self.feeling_test_var.get().strip() or "calm"

        def _do() -> dict[str, Any]:
            res = self.client.send({"cmd": "SET_FEELING", "traderID": tid, "feeling": feeling})["result"]  # type: ignore[union-attr]
            cv = self.client.send({"cmd": "CONVO_OPEN", "traderID": tid})["result"]  # type: ignore[union-attr]
            return {"res": res, "convo": cv, "traderID": tid}

        self._run_bg(f"Setting Core Feeling stimulus -> {feeling}...", _do, "FEELING_DONE")

    def _run_feeling_audit(self) -> None:
        if not self.client:
            return

        def _do() -> dict[str, Any]:
            return self.client.send({"cmd": "FEELING_AUDIT"})["result"]  # type: ignore[union-attr]

        self._run_bg("Running 12-Feeling coverage audit...", _do, "FEELING_AUDIT_DONE")

    def _give_selected_as_gift(self) -> None:
        if not self.client or not self.active_trader_id:
            return
        sel = self.bag_tree.selection()
        if not sel:
            self.status_var.set("Select an item in YOUR BAG first to give as a gift.")
            return
        ft = str(sel[0])
        tid = self.active_trader_id
        self.sell_cart.pop(ft, None)

        def _do() -> dict[str, Any]:
            res = self.client.send({"cmd": "GIVE_GIFT", "traderID": tid, "fullType": ft})["result"]  # type: ignore[union-attr]
            return {"res": res, "traderID": tid}

        self._run_bg(f"Gifting {ft}...", _do, "GIFT_DONE")

    def _execute_barter(self) -> None:
        if not self.client or not self.active_trader_id:
            return
        if not self.buy_cart and not self.sell_cart:
            self.status_var.set("Double-click items in Trader Stock or Your Bag to add to cart.")
            return
        tid = self.active_trader_id
        buy_items = [{"fullType": ft, "quantity": q} for ft, q in self.buy_cart.items() if q > 0]
        sell_items = [{"fullType": ft, "quantity": q} for ft, q in self.sell_cart.items() if q > 0]
        gift = bool(self.gift_shortfall_var.get())

        def _do() -> dict[str, Any]:
            res = self.client.send({  # type: ignore[union-attr]
                "cmd": "EXECUTE_TRADE",
                "traderID": tid,
                "buyItems": buy_items,
                "sellItems": sell_items,
                "acceptShortfallAsGift": gift,
            })["result"]
            traders = self.client.send({"cmd": "LIST_TRADERS"})["result"]  # type: ignore[union-attr]
            settlements = self.client.send({"cmd": "LIST_SETTLEMENTS"})["result"]  # type: ignore[union-attr]
            return {"tradeRes": res, "traders": traders, "settlements": settlements, "traderID": tid}

        self._run_bg("Executing barter via DTCommon.TraderService...", _do, "BARTER_DONE")

    def _restock_active_trader(self) -> None:
        if not self.client or not self.active_trader_id:
            return
        tid = self.active_trader_id
        self.buy_cart.clear()
        self.sell_cart.clear()

        def _do() -> dict[str, Any]:
            res = self.client.send({"cmd": "RESTOCK_TRADER", "traderID": tid})["result"]  # type: ignore[union-attr]
            traders = self.client.send({"cmd": "LIST_TRADERS"})["result"]  # type: ignore[union-attr]
            settlements = self.client.send({"cmd": "LIST_SETTLEMENTS"})["result"]  # type: ignore[union-attr]
            return {"res": res, "traders": traders, "settlements": settlements, "traderID": tid}

        self._run_bg("Running DTCommon.TraderRestock (+48h)...", _do, "RESTOCK_DONE")

    def _route_visit_active_trader(self) -> None:
        if not self.client or not self.active_trader_id:
            return
        tid = self.active_trader_id
        prof = self.route_profile_var.get() or "farm"

        def _do() -> dict[str, Any]:
            res = self.client.send({"cmd": "ROUTE_VISIT", "traderID": tid, "profileID": prof})["result"]  # type: ignore[union-attr]
            traders = self.client.send({"cmd": "LIST_TRADERS"})["result"]  # type: ignore[union-attr]
            return {"res": res, "traders": traders, "traderID": tid}

        self._run_bg(f"Simulating route visit ({prof})...", _do, "ROUTE_DONE")

    def _give_money(self, amount: int) -> None:
        if not self.client or not self.active_trader_id:
            return
        tid = self.active_trader_id

        def _do() -> dict[str, Any]:
            self.client.send({"cmd": "GIVE_PLAYER_MONEY", "amount": amount})  # type: ignore[union-attr]
            return self.client.send({"cmd": "GET_TRADE_STATE", "traderID": tid})["result"]  # type: ignore[union-attr]

        self._run_bg(f"Adding ${amount}...", _do, "STATE_REFRESH")

    def _set_money(self, amount: int) -> None:
        if not self.client or not self.active_trader_id:
            return
        tid = self.active_trader_id

        def _do() -> dict[str, Any]:
            self.client.send({"cmd": "SET_PLAYER_MONEY", "amount": amount})  # type: ignore[union-attr]
            return self.client.send({"cmd": "GET_TRADE_STATE", "traderID": tid})["result"]  # type: ignore[union-attr]

        self._run_bg(f"Setting cash to ${amount}...", _do, "STATE_REFRESH")

    def _give_upgrade_kit(self) -> None:
        if not self.client or not self.active_trader_id:
            return
        tid = self.active_trader_id

        def _do() -> dict[str, Any]:
            for ft in ("Base.Bag_ALICEpack", "Base.Bag_BigHikingBag", "Base.Cooler", "Base.AntibioticsBox"):
                self.client.send({"cmd": "GIVE_PLAYER_ITEM", "fullType": ft, "quantity": 1})  # type: ignore[union-attr]
            return self.client.send({"cmd": "GET_TRADE_STATE", "traderID": tid})["result"]  # type: ignore[union-attr]

        self._run_bg("Giving ALICE Pack + Hiking Bag + Cooler + Antibiotics...", _do, "STATE_REFRESH")

    def _clear_player_bag(self) -> None:
        if not self.client or not self.active_trader_id:
            return
        tid = self.active_trader_id
        self.sell_cart.clear()

        def _do() -> dict[str, Any]:
            self.client.send({"cmd": "CLEAR_PLAYER_BAG", "keepMoney": True})  # type: ignore[union-attr]
            return self.client.send({"cmd": "GET_TRADE_STATE", "traderID": tid})["result"]  # type: ignore[union-attr]

        self._run_bg("Clearing player bag...", _do, "STATE_REFRESH")

    def _select_chip(self, chip: str) -> None:
        self.active_chip_var.set(chip)
        for name, btn in self.chip_buttons.items():
            btn.configure(style="ChipActive.TButton" if name == chip else "Chip.TButton")
        self._search_catalog()

    def _on_search_key(self, _evt: Any = None) -> None:
        if self._search_debounce_id is not None:
            try:
                self.root.after_cancel(self._search_debounce_id)
            except Exception:
                pass
        self._search_debounce_id = self.root.after(150, self._search_catalog)

    def _search_catalog(self) -> None:
        self._search_debounce_id = None
        if not self.client:
            return
        q = self.item_search_var.get().strip()
        chip = self.active_chip_var.get() or "All"
        self._run_bg(
            f"Filtering items ({chip})...",
            lambda: self.client.send({"cmd": "SEARCH_CATALOG", "query": q, "category": chip, "limit": 50})["result"],  # type: ignore[union-attr]
            "SEARCH_DONE",
        )

    def _give_selected_item(self, qty: int) -> None:
        if not self.client or not self.active_trader_id:
            return
        raw = self.search_result_var.get().strip()
        ft = raw.split(" | ", 1)[0].strip() if " | " in raw else self.item_search_var.get().strip()
        if not ft:
            return
        cond = self.item_cond_var.get()
        opts = {"damaged": cond == "Damaged", "rotten": cond == "Rotten"}
        tid = self.active_trader_id

        def _do() -> dict[str, Any]:
            self.client.send({"cmd": "GIVE_PLAYER_ITEM", "fullType": ft, "quantity": qty, "options": opts})  # type: ignore[union-attr]
            return self.client.send({"cmd": "GET_TRADE_STATE", "traderID": tid})["result"]  # type: ignore[union-attr]

        self._run_bg(f"Giving {qty}x {ft} ({cond})...", _do, "STATE_REFRESH")

    def _reopen_convo(self) -> None:
        if not self.client or not self.active_trader_id:
            return
        tid = self.active_trader_id
        self.chat_logs[tid] = []
        self._run_bg(
            "Opening conversation...",
            lambda: self.client.send({"cmd": "CONVO_OPEN", "traderID": tid})["result"],  # type: ignore[union-attr]
            "CONVO_OPENED",
        )

    def _choose_convo_topic(self, choice_id: str) -> None:
        if not self.client or not self.active_trader_id:
            return
        if choice_id == "gift_shortfall_deal":
            self.gift_shortfall_var.set(True)
            self._execute_barter()
            return
        tid = self.active_trader_id
        self._run_bg(
            f"Asking '{choice_id}'...",
            lambda: self.client.send({"cmd": "CONVO_CHOICE", "traderID": tid, "choiceID": choice_id})["result"],  # type: ignore[union-attr]
            "CONVO_REPLY",
        )

    def _on_channel_change(self, _evt: Any = None) -> None:
        if not self.client or not self.active_trader_id:
            return
        tid = self.active_trader_id
        chan = "radio" if self.convo_channel_var.get() == "Radio" else "in_person"
        self._run_bg(
            f"Switching channel -> {chan}...",
            lambda: self.client.send({"cmd": "CONVO_SET_CHANNEL", "traderID": tid, "channel": chan})["result"],  # type: ignore[union-attr]
            "CHANNEL_DONE",
        )

    def _on_role_change(self, _evt: Any = None) -> None:
        if not self.client or not self.active_trader_id:
            return
        tid = self.active_trader_id
        role = "guard" if self.convo_role_var.get() == "Guard" else "merchant"
        self._run_bg(
            f"Switching speaker role -> {role}...",
            lambda: self.client.send({"cmd": "CONVO_SET_ROLE", "traderID": tid, "role": role})["result"],  # type: ignore[union-attr]
            "CHANNEL_DONE",
        )

    def _broadcast_radio_ad(self) -> None:
        if not self.client or not self.active_trader_id:
            return
        tid = self.active_trader_id
        self._run_bg(
            "Publishing live RadioEphemeralSignals trader ad...",
            lambda: self.client.send({"cmd": "AD_BROADCAST", "traderID": tid, "force": True})["result"],  # type: ignore[union-attr]
            "AD_BROADCAST_DONE",
        )

    def _trigger_street_bark(self) -> None:
        if not self.client or not self.active_trader_id:
            return
        tid = self.active_trader_id
        self._run_bg(
            "Triggering physical proximity street bark...",
            lambda: self.client.send({"cmd": "AD_BARK", "traderID": tid})["result"],  # type: ignore[union-attr]
            "AD_BARK_DONE",
        )

    def _answer_radio_ad(self) -> None:
        if not self.client or not self.active_trader_id:
            return
        tid = self.active_trader_id
        self._run_bg(
            "Answering trader radio broadcast (dt.trader_ad)...",
            lambda: self.client.send({"cmd": "AD_ANSWER", "traderID": tid})["result"],  # type: ignore[union-attr]
            "AD_ANSWER_DONE",
        )

    def _get_ac_icon(self, category: str, kind: str) -> tk.PhotoImage:
        key = (category or kind or "default").lower()
        if key in self._ac_icons:
            return self._ac_icons[key]
        # Crisp 14x14 procedural pixel icons per MarketSense root category (mirrors in-game PsychopatzImageResolver icons)
        palettes: dict[str, tuple[str, list[str]]] = {
            "food": ("#ef4444", [
                "......gg......", ".....g..g.....", "...rrrrrrrr...", "..rrrrrrrrrr..",
                ".rrrrwrrrrrrr.", ".rrrwrrrrrrrr.", ".rrrrrrrrrrrr.", ".rrrrrrrrrrrr.",
                "..rrrrrrrrrr..", "..rrrrrrrrrr..", "...rrrrrrrr...", "....rr..rr....",
                "..............", "..............",
            ]),
            "medical": ("#f87171", [
                "..............", "..wwwwwwwwww..", "..wwwwrrwwww..", "..wwwwrrwwww..",
                "..wwrrrrrrww..", "..wwrrrrrrww..", "..wwwwrrwwww..", "..wwwwrrwwww..",
                "..wwwwwwwwww..", "..wwwwwwwwww..", "..............", "..............",
                "..............", "..............",
            ]),
            "weapon": ("#94a3b8", [
                "...........ss.", "..........sss.", ".........sss..", "........sss...",
                ".......sss....", "......sss.....", ".....sss......", "....sss.......",
                "..bbbs........", "...bbb........", "..b..b........", ".b............",
                "..............", "..............",
            ]),
            "tool": ("#f59e0b", [
                ".........aaaa.", "........aa..aa", "........aa....", ".......aaa....",
                "......aaa.....", ".....aaa......", "....aaa.......", "...aaa........",
                "..aaa.........", ".aa..a........", ".aaaa.........", "..............",
                "..............", "..............",
            ]),
            "container": ("#22c55e", [
                "....gggggg....", "...gg....gg...", "..gggggggggg..", "..gddddddddg..",
                "..gdggggggdg..", "..gdgwwwwgdg..", "..gdggggggdg..", "..gddddddddg..",
                "..gddddddddg..", "..gggggggggg..", "...gg....gg...", "..............",
                "..............", "..............",
            ]),
            "clothing": ("#60a5fa", [
                "....bbbbbb....", "..bbbbbbbbbb..", ".bbbbbbbbbbbb.", ".bbb.bbbb.bbb.",
                ".bb..bbbb..bb.", ".....bbbb.....", ".....bbbb.....", ".....bbbb.....",
                ".....bbbb.....", ".....bbbb.....", "..............", "..............",
                "..............", "..............",
            ]),
            "literature": ("#a78bfa", [
                "..pppppppppp..", "..pwwwwwwwwp..", "..pwppppppwp..", "..pwwwwwwwwp..",
                "..pwppppppwp..", "..pwwwwwwwwp..", "..pwwwwwwwwp..", "..pppppppppp..",
                "..pppppppppp..", "..............", "..............", "..............",
                "..............", "..............",
            ]),
            "electronics": ("#fbbf24", [
                "...........y..", "..........y...", "..yyyyyyyyyy..", "..yddddddddy..",
                "..ydggggggdy..", "..ydggggggdy..", "..yddddddddy..", "..ydwwddwwdy..",
                "..yddddddddy..", "..yyyyyyyyyy..", "..............", "..............",
                "..............", "..............",
            ]),
            "liquid": ("#38bdf8", [
                "......cc......", ".....cccc.....", "....cccccc....", "...cccwcccc...",
                "..cccwcccccc..", "..cccccccccc..", "..cccccccccc..", "..cccccccccc..",
                "...cccccccc...", "....cccccc....", "..............", "..............",
                "..............", "..............",
            ]),
            "building": ("#d97706", [
                "..............", ".oooooooooooo.", ".oddddddddddo.", ".oooooooooooo.",
                "..............", ".oooooooooooo.", ".oddddddddddo.", ".oooooooooooo.",
                "..............", ".oooooooooooo.", "..............", "..............",
                "..............", "..............",
            ]),
            "resource": ("#94a3b8", [
                ".....ssss.....", "..ss.ssss.ss..", "..ssssssssss..", "...ssddddss...",
                ".ssssddddssss.", ".ssssddddssss.", "...ssddddss...", "..ssssssssss..",
                "..ss.ssss.ss..", ".....ssss.....", "..............", "..............",
                "..............", "..............",
            ]),
            "misc": ("#cbd5e1", [
                "..............", "..wwwwwwwwww..", ".wddddddddddw.", ".wddddddddddw.",
                ".wdwwwwwwwwdw.", ".wddddddddddw.", ".wddddddddddw.", ".wddddddddddw.",
                "..wwwwwwwwww..", "..............", "..............", "..............",
                "..............", "..............",
            ]),
        }
        cmap = {
            "r": "#ef4444", "g": "#22c55e", "w": "#f8fafc", "s": "#cbd5e1", "b": "#60a5fa",
            "a": "#f59e0b", "d": "#1e293b", "p": "#a78bfa", "y": "#fbbf24", "c": "#38bdf8", "o": "#d97706",
        }
        _, rows = palettes.get(key, palettes["misc"])
        img = tk.PhotoImage(width=14, height=14)
        for y, row in enumerate(rows):
            for x, ch in enumerate(row):
                col = cmap.get(ch)
                if col:
                    img.put(col, (x, y))
        self._ac_icons[key] = img
        return img

    def _on_chat_key(self, evt: Any = None) -> None:
        if evt is not None and getattr(evt, "keysym", "") in ("Return", "KP_Enter", "Escape"):
            if getattr(evt, "keysym", "") == "Escape":
                self._render_ac_chips([])
            return
        if self._ac_debounce_id is not None:
            try:
                self.root.after_cancel(self._ac_debounce_id)
            except Exception:
                pass
        self._ac_debounce_id = self.root.after(110, self._refresh_chat_autocomplete)

    def _refresh_chat_autocomplete(self) -> None:
        self._ac_debounce_id = None
        if not self.client or not self.active_trader_id:
            return
        raw = self.chat_input_var.get()
        if len(raw.strip()) < 2:
            self._render_ac_chips([])
            return
        tid = self.active_trader_id
        self._run_bg(
            self.status_var.get(),
            lambda: self.client.send({"cmd": "CONVO_AUTOCOMPLETE", "traderID": tid, "text": raw, "limit": 6})["result"],  # type: ignore[union-attr]
            "AC_DONE",
        )

    def _apply_ac_item(self, item: dict[str, Any]) -> None:
        rep = str(item.get("replacement") or "")
        if not rep:
            return
        cur = self.chat_input_var.get().strip().lower()
        self.chat_input_var.set(rep)
        try:
            self.chat_entry.icursor(tk.END)
            self.chat_entry.focus_set()
        except Exception:
            pass
        ft = item.get("fullType") or item.get("iconFullType")
        if ft:
            mod_tag = f" [Mod: {item.get('sourceModId')}]" if item.get("isModded") else ""
            self._append_trace([{
                "kind": "CONVO",
                "label": f"Autocomplete.Pick -> {item.get('label')}",
                "detail": f"icon={ft} | cat={item.get('category') or 'item'}{mod_tag} | kind={item.get('kind')}",
                "ms": 0,
            }])
        if cur == rep.strip().lower():
            self._render_ac_chips([])
        else:
            self._refresh_chat_autocomplete()

    def _render_ac_chips(self, items: list[dict[str, Any]]) -> None:
        self._ac_items = items
        for child in self.ac_frame.winfo_children():
            child.destroy()
        if not items:
            return
        for idx, it in enumerate(items[:6]):
            r, c = divmod(idx, 3)
            self.ac_frame.columnconfigure(c, weight=1)
            has_icon = bool(it.get("iconFullType") or it.get("fullType"))
            is_stock = str(it.get("kind") or "") == "npc_inventory"
            title = str(it.get("title") or it.get("label") or "")
            if is_stock and it.get("price") and not ("$" in title):
                qty_s = f" (x{int(it['qty'])})" if it.get("qty") else ""
                title = f"{title} ${int(round(float(it['price'])))}{qty_s}"
            if it.get("isModded") and it.get("sourceModId"):
                title = f"{title} [{it['sourceModId']}]"
            btn_kwargs: dict[str, Any] = {
                "text": title,
                "style": "StockChip.TButton" if is_stock else "Chip.TButton",
                "command": lambda x=it: self._apply_ac_item(x),
            }
            if has_icon:
                btn_kwargs["image"] = self._get_ac_icon(str(it.get("category") or ""), str(it.get("kind") or ""))
                btn_kwargs["compound"] = tk.LEFT
            ttk.Button(self.ac_frame, **btn_kwargs).grid(row=r, column=c, sticky="ew", padx=(0 if c == 0 else 3, 0), pady=1)

    def _send_chat_text(self) -> None:
        if not self.client or not self.active_trader_id:
            return
        text = self.chat_input_var.get().strip()
        if not text:
            return
        self.chat_input_var.set("")
        self._render_ac_chips([])
        tid = self.active_trader_id
        self._run_bg(
            "Sending message...",
            lambda: self.client.send({"cmd": "CONVO_SAY", "traderID": tid, "text": text})["result"],  # type: ignore[union-attr]
            "CONVO_REPLY",
        )

    # ------------------------------------------------------------------
    # TAB 2 & 3 ACTIONS
    # ------------------------------------------------------------------
    def _sim_settlement(self, kind: str) -> None:
        if not self.client:
            return
        sel = self.settlement_tree.selection()
        sid = str(sel[0]) if sel else "sb_refugee"
        tid = self.active_trader_id
        self._run_bg(
            f"Simulating {kind} on {sid}...",
            lambda: self.client.send({"cmd": "SETTLEMENT_EVENT", "settlementID": sid, "kind": kind, "traderID": tid})["result"],  # type: ignore[union-attr]
            "SETTLEMENT_DONE",
        )

    def _run_benchmark(self) -> None:
        if not self.client:
            return
        tid = self.active_trader_id
        self._run_bg(
            "Running live Lua latency & PZS1 save-size benchmark...",
            lambda: self.client.send({"cmd": "RUN_BENCHMARK", "traderID": tid})["result"],  # type: ignore[union-attr]
            "BENCH_DONE",
        )

    def _run_audit(self) -> None:
        if not self.client:
            return
        rolls = max(0, int(self.rolls_var.get()))
        self._run_bg(
            f"Running full coverage audit ({rolls} rolls/merchant)...",
            lambda: self.client.send({"cmd": "AUDIT", "options": {"rolls": rolls}})["result"],  # type: ignore[union-attr]
            "AUDIT_DONE",
        )

    def _run_trace_item(self) -> None:
        if not self.client:
            return
        ft = self.trace_item_var.get().strip()
        if not ft:
            return
        self._run_bg(
            f"Tracing '{ft}'...",
            lambda: self.client.send({"cmd": "INSPECT_ITEM", "fullType": ft})["result"],  # type: ignore[union-attr]
            "TRACE_DONE",
        )

    def _on_audit_spawn_dblclick(self, _evt: Any = None) -> None:
        sel = self.audit_tree.selection()
        if not sel:
            return
        aid = str(self.audit_tree.item(sel[0], "values")[0])
        self.spawn_arch_var.set(aid)
        self.nb.select(self.tab_workbench)
        self._spawn_trader()

    def _run_grade_audit(self) -> None:
        if not self.client:
            return
        self._run_bg("Computing Commerce Grades...", lambda: self.client.send({"cmd": "GRADE_AUDIT"})["result"], "GRADE_DONE")  # type: ignore[union-attr]

    # ------------------------------------------------------------------
    # RENDERERS
    # ------------------------------------------------------------------
    def _clear_trace(self) -> None:
        self.trace_text.config(state=tk.NORMAL)
        self.trace_text.delete("1.0", tk.END)
        self.trace_text.config(state=tk.DISABLED)

    def _append_trace(self, entries: list[dict[str, Any]]) -> None:
        if not entries:
            return
        self.trace_text.config(state=tk.NORMAL)
        for e in entries:
            kind = str(e.get("kind") or "INFO").upper()
            label = str(e.get("label") or "")
            detail = str(e.get("detail") or "")
            ms = float(e.get("ms") or 0)
            tag = kind if kind in ("SOCIAL", "CARAVAN", "SETTLEMENT", "GOSSIP", "ECONOMY", "TRADE", "CONVO", "BENCH", "ADVERT", "WM", "HOLD", "SOURCE", "FEELING", "CHANNEL") else "detail"
            self.trace_text.insert(tk.END, f"[{kind:10s}] ", tag)
            self.trace_text.insert(tk.END, f"{label}", "detail")
            if ms > 0:
                self.trace_text.insert(tk.END, f" ({ms:.1f}ms)", "ms")
            if detail:
                self.trace_text.insert(tk.END, f"\n             {detail}", "detail")
            self.trace_text.insert(tk.END, "\n")
        self.trace_text.see(tk.END)
        self.trace_text.config(state=tk.DISABLED)

    def _render_trader_list(self) -> None:
        self.trader_tree.delete(*self.trader_tree.get_children())
        for tr in self.traders:
            self.trader_tree.insert(
                "",
                tk.END,
                iid=tr["id"],
                values=(str(tr.get("name") or tr["id"]), tr.get("archetypeID"), f"${tr.get('budget', 0)}"),
            )
        if self.active_trader_id and self.trader_tree.exists(self.active_trader_id):
            self.trader_tree.selection_set(self.active_trader_id)

    def _render_settlements(self) -> None:
        sel = self.settlement_tree.selection()
        prev_id = str(sel[0]) if sel else None
        self.settlement_tree.delete(*self.settlement_tree.get_children())
        for s in self.settlements:
            ev_list = [e.get("headline") or e.get("type") for e in (s.get("activeEvents") or [])]
            self.settlement_tree.insert(
                "",
                tk.END,
                iid=s["id"],
                values=(
                    s["name"], s["profileID"], s["maturity"],
                    f"{s['wealth']:.2f}", f"${s['treasury']}",
                    f"{s['foodSupply']}%", f"{s['medSupply']}%",
                    "; ".join(ev_list[:2]) or "Calm",
                ),
            )
        target = prev_id if (prev_id and self.settlement_tree.exists(prev_id)) else (self.settlements[0]["id"] if self.settlements else None)
        if target and self.settlement_tree.exists(target):
            self.settlement_tree.selection_set(target)

    def _render_trade_tables(self) -> None:
        st = self.trade_state
        if not st:
            return
        tr = st["trader"]
        carry = st.get("carry") or {}
        crew = int(carry.get("crewCount") or tr.get("crewCount") or 1)
        bags = carry.get("wornBags") or []
        bag_w = int(carry.get("wornBagWeight") or 0)
        sett = st.get("settlement") or {}
        sett_str = f"{sett.get('maturity', 'Post')} (w={sett.get('wealth', 0.5):.2f})" if sett else "--"
        dem = st.get("demeanor") or {}
        dem_lbl = dem.get("label") or "calm (mercantile)"
        quirk_lbl = dem.get("quirk") or "none"
        stand = st.get("standing") or {}
        stand_lbl = stand.get("label") or "Stranger"
        pmod = int(stand.get("pricePercent") or 0)
        pmod_str = f"{pmod:+d}%" if pmod != 0 else "0%"

        role_desc = f"Crew {crew}, {len(bags)} bag(s)" if tr.get("worldRole") != "resident" else f"Resident ({sett_str})"
        self.trader_title_lbl.config(
            text=f"{tr['name']} — {tr['archetypeLabel']}  |  {dem_lbl}"
            + (f" ({quirk_lbl})" if quirk_lbl != "none" else "")
            + f"  |  {role_desc}"
        )
        self.trader_stats_lbl.config(
            text=(
                f"Cash: ${st['budget']}/${st['targetBudget']}  |  "
                f"Carry: {st['usedWeight']:.1f}/{st['maxWeight']:.0f}wt  |  "
                f"Standing: {stand_lbl} (app={stand.get('approval', 0)}, prices {pmod_str})"
            )
        )
        self.player_wallet_lbl.config(
            text=f"Cash: ${st['playerMoney']}   |   Bag: {st['playerWeight']:.1f} / {st['playerMaxWeight']:.0f} wt"
        )

        # Clean Trader Stock table (no Grd column)
        self.stock_tree.delete(*self.stock_tree.get_children())
        buy_total = 0
        for r in st.get("items") or []:
            ft = r["fullType"]
            c_qty = self.buy_cart.get(ft, 0)
            unit = int(r.get("unitPrice") or 0)
            buy_total += c_qty * unit
            short = ft.split(".", 1)[-1]
            self.stock_tree.insert(
                "",
                tk.END,
                iid=ft,
                values=(short, r.get("quantity", 1), f"${unit}", c_qty if c_qty > 0 else ""),
            )

        # Player Bag table
        self.bag_tree.delete(*self.bag_tree.get_children())
        sell_total = 0
        for r in st.get("sellRows") or []:
            ft = r["fullType"]
            c_qty = self.sell_cart.get(ft, 0)
            unit = int(r.get("unitPrice") or 0)
            if not r.get("refused"):
                sell_total += c_qty * unit
            short = ft.split(".", 1)[-1]
            tier = str(r.get("appetiteTier") or "ACCEPTED")
            if r.get("refused"):
                app_txt = f"REFUSED: {r.get('refusedReason') or 'No'}"
                tag = "refused"
            else:
                app_txt = tier
                tag = tier.lower() if tier.lower() in ("preferred", "wanted", "reluctant") else ""
            self.bag_tree.insert(
                "",
                tk.END,
                iid=ft,
                values=(short, r.get("quantity", 1), f"${unit}" if not r.get("refused") else "--", app_txt, c_qty if c_qty > 0 else ""),
                tags=(tag,) if tag else (),
            )

        net = buy_total - sell_total
        if net > 0:
            net_str = f"You Pay ${net}"
            color = AMBER if net <= st["playerMoney"] else RED
        elif net < 0:
            payout = abs(net)
            net_str = f"Trader Pays ${payout}" + (" (EXCEEDS CASH)" if payout > st["budget"] else "")
            color = GREEN if payout <= st["budget"] else AMBER
        else:
            net_str = "Even Barter ($0)"
            color = GREEN
        self.cart_summary_lbl.config(text=f"Cart: Buy ${buy_total}  |  Sell ${sell_total}  |  {net_str}", fg=color)

    def _append_chat(self, trader_id: str, role: str, text: str) -> None:
        log = self.chat_logs.setdefault(trader_id, [])
        log.append((role, text))
        if trader_id == self.active_trader_id:
            self._render_chat()

    def _render_chat(self) -> None:
        tid = self.active_trader_id
        self.chat_text.config(state=tk.NORMAL)
        self.chat_text.delete("1.0", tk.END)
        for role, msg in self.chat_logs.get(tid or "", []):
            if role == "player":
                self.chat_text.insert(tk.END, "You: ", "player")
                self.chat_text.insert(tk.END, msg + "\n\n", "npc")
            elif role == "system":
                self.chat_text.insert(tk.END, f"[{msg}]\n\n", "system")
            else:
                self.chat_text.insert(tk.END, f"{role}: ", "npc_name")
                self.chat_text.insert(tk.END, msg + "\n\n", "npc")
        self.chat_text.see(tk.END)
        self.chat_text.config(state=tk.DISABLED)

    def _render_convo_choices(self, choices: list[dict[str, Any]]) -> None:
        self.convo_choices = choices
        for child in self.choices_frame.winfo_children():
            child.destroy()
        visible = [ch for ch in choices if ch.get("id") != "open_trade"]
        self.choices_frame.columnconfigure(0, weight=1, uniform="choices")
        self.choices_frame.columnconfigure(1, weight=1, uniform="choices")
        for idx, ch in enumerate(visible):
            r, c = divmod(idx, 2)
            ttk.Button(
                self.choices_frame,
                text=str(ch.get("label") or ch.get("id")),
                command=lambda cid=str(ch["id"]): self._choose_convo_topic(cid),
            ).grid(row=r, column=c, sticky="ew", padx=(0 if c == 0 else 3, 0), pady=1)

    def _render_audit(self, res: dict[str, Any]) -> None:
        t = res["totals"]
        trad = max(1, t["tradable"])
        self.card_dead.config(text=str(t["deadSelectorCount"]), fg=GREEN if t["deadSelectorCount"] == 0 else RED)
        self.card_sell.config(text=f"{t['specialistSellCovered']}/{t['tradable']} ({t['specialistSellCovered']*100/trad:.1f}%)", fg=GREEN if t["specialistSellCovered"] == t["tradable"] else AMBER)
        self.card_buy.config(text=f"{t['buyPreferredOrAccepted']}/{t['tradable']} ({t['buyPreferredOrAccepted']*100/trad:.1f}%)", fg=GREEN if t["buyRefusedAll"] == 0 and t["buyReluctantOnly"] == 0 else AMBER)
        self.card_leaks.config(text=str(t["unsellableLeakCount"]), fg=GREEN if t["unsellableLeakCount"] == 0 else RED)
        self.card_rolls.config(text=str(t["rollIssueCount"]), fg=GREEN if t["rollIssueCount"] == 0 else RED)
        self.audit_catalog_lbl.config(text=f"{self.catalog_meta.get('format')} | {t['obtainable']} items ({t['tradable']} tradable)")

        self.audit_tree.delete(*self.audit_tree.get_children())
        arch_ids = []
        for a in res["perArchetype"]:
            arch_ids.append(a["id"])
            self.audit_tree.insert("", tk.END, values=(a["id"], a["label"], "scrap" if a["excluded"] else "merchant", a["sellableCount"], a["buyPreferredCount"], a["buyAcceptedCount"]))
        self.archetype_ids = arch_ids
        self.spawn_arch_combo["values"] = arch_ids

        self.audit_log.delete("1.0", tk.END)
        lines: list[str] = []
        if t["deadSelectorCount"] == 0 and t["specialistSellCovered"] == t["tradable"] and t["buyRefusedAll"] == 0 and t["buyReluctantOnly"] == 0 and t["unsellableLeakCount"] == 0 and t["rollIssueCount"] == 0:
            lines.append("ALL GATES PASSED: 100.0% specialist sellable, 100.0% buyable (Realistic), 0 dead selectors, 0 quarantine leaks.")
        for d in res["deadSelectors"][:25]:
            lines.append(f"[DEAD] [{d['archetype']}] {d['field']} = {d['value']}")
        for u in res["uncoveredSpecialistSell"][:20]:
            lines.append(f"[NO SPECIALIST] {u['fullType']} ({u['category']}.{u['subcategory']})")
        self.audit_log.insert(tk.END, "\n".join(lines))

    def _render_trace(self, res: dict[str, Any]) -> None:
        self.audit_log.delete("1.0", tk.END)
        if not res.get("found"):
            self.audit_log.insert(tk.END, f"Item not found: {res.get('fullType')}\n")
            return
        it = res["item"]
        sellers = [f"{s['id']}({s['pool']})" for s in res["sellers"] if s["canSell"]]
        buyers = [f"{b['id']}({b['tier']})" for b in res["buyers"] if b["accepted"]]
        self.audit_log.insert(
            tk.END,
            f"ITEM: {it['fullType']} | {it['category']}.{it['subcategory']} | ${it['price']} | {it['rarity']}\n"
            f"TAGS: {', '.join(it.get('expandedTags') or [])}\n"
            f"SELLERS ({len(sellers)}): {', '.join(sellers) or 'NONE'}\n"
            f"BUYERS  ({len(buyers)}): {', '.join(buyers) or 'NONE'}\n",
        )

    def _render_grade(self, res: dict[str, Any]) -> None:
        self.grade_tree.delete(*self.grade_tree.get_children())
        for r in res["byCategory"]:
            self.grade_tree.insert("", tk.END, values=(r["category"], r["g1"], r["g2"], r["g3"], r["g4"], r["total"]))
        gt = res["totals"]
        self.grade_tree.insert("", tk.END, values=("TOTAL", gt["g1"], gt["g2"], gt["g3"], gt["g4"], gt["g1"] + gt["g2"] + gt["g3"] + gt["g4"]))

    def _render_benchmark(self, res: dict[str, Any]) -> None:
        sb = res["saveBytes"]
        s_ms = res["snapshotMs"]
        r_ms = res["restockMs"]
        f_ms = res["marketFlowMs"]
        self.bench_text.delete("1.0", tk.END)
        self.bench_text.insert(
            tk.END,
            f"=== Live Lua Performance & PZS1 Save Footprint ===\n"
            f"Trader Benchmarked: {res['traderID']}\n\n"
            f"LATENCY (real mod Lua):\n"
            f"  TraderService.Snapshot (25x):   p50={s_ms['p50']:.2f}ms  p95={s_ms['p95']:.2f}ms  max={s_ms['max']:.2f}ms\n"
            f"  TraderRestock.Run (5x):         p50={r_ms['p50']:.2f}ms  p95={r_ms['p95']:.2f}ms  max={r_ms['max']:.2f}ms\n"
            f"  TradeFlow + Gossip (15x):       p50={f_ms['p50']:.2f}ms  p95={f_ms['p95']:.2f}ms  max={f_ms['max']:.2f}ms\n\n"
            f"PZS1 BINARY SAVE FOOTPRINT:\n"
            f"  Per Trader Total:               {sb['traderTotal']} bytes (cold={sb['traderCold']}B, hot={sb['traderHot']}B)\n"
            f"  Markets Total ({sb['settlementCount']} towns):      {sb['marketsTotal']} bytes (~{sb['perSettlement']}B / settlement)\n",
        )
        self._append_trace(res.get("trace") or [])

    # ------------------------------------------------------------------
    # MAIN-THREAD EVENT QUEUE
    # ------------------------------------------------------------------
    def _drain_queue(self) -> None:
        try:
            while True:
                tag, data = self.ui_queue.get_nowait()
                if tag == "ERROR":
                    self.status_var.set(f"Error: {data}")
                    messagebox.showerror("Trading Sandbox Error", str(data))
                elif tag == "BOOT_DONE":
                    self.saves = data["saves"]
                    labels = [f"{s.save_name} | trading={s.trading_shard_count} shards" for s in self.saves]
                    self.save_combo["values"] = labels
                    if data["selectedSave"]:
                        match = next((lbl for lbl in labels if lbl.startswith(data["selectedSave"] + " |")), labels[0] if labels else "")
                        self.save_var.set(match)
                    loaded = data.get("loaded") or {}
                    self.runtime_badge.config(text=f"LIVE LUA ({loaded.get('dtRuntime', '42.23')})")
                    self.traders = data["traders"]
                    self.settlements = data.get("settlements") or []
                    self.active_trader_id = data["activeTraderID"]
                    self.trade_state = data["tradeState"]
                    self._render_trader_list()
                    self._render_settlements()
                    self._render_trade_tables()
                    self._render_grade(data["grade"])

                    cv = data["convo"]
                    self.convo_title_lbl.config(text=f"Chat: {cv['speaker']} ({cv['archetypeLabel']})")
                    self.chat_logs[self.active_trader_id] = [(cv["speaker"], cv["greeting"])]
                    self._render_chat()
                    self._render_convo_choices(cv.get("choices") or [])
                    self._append_trace(cv.get("trace") or [])

                    self._apply_search_hits(data.get("searchHits") or [])
                    self.status_var.set(f"Ready — {len(self.traders)} traders, {len(self.settlements)} settlements loaded.")
                    self._run_audit()
                elif tag in ("TRADER_OPENED", "TRADER_SPAWNED"):
                    if "traders" in data:
                        self.traders = data["traders"]
                    if "activeTraderID" in data:
                        self.active_trader_id = data["activeTraderID"]
                    self.trade_state = data["tradeState"]
                    self._render_trader_list()
                    self._render_trade_tables()
                    cv = data["convo"]
                    self.convo_title_lbl.config(text=f"Chat: {cv['speaker']} ({cv['archetypeLabel']})")
                    if self.active_trader_id and not self.chat_logs.get(self.active_trader_id):
                        self.chat_logs[self.active_trader_id] = [(cv["speaker"], cv["greeting"])]
                    self._render_chat()
                    self._render_convo_choices(cv.get("choices") or [])
                    self._append_trace(cv.get("trace") or [])
                    self.status_var.set(f"Active trader: {cv['speaker']} ({cv['archetypeLabel']})")
                elif tag == "STATE_REFRESH":
                    self.trade_state = data
                    self._render_trade_tables()
                    self.status_var.set("Inventory & quotes refreshed.")
                elif tag == "BARTER_DONE":
                    res = data["tradeRes"]
                    self.traders = data["traders"]
                    self.settlements = data.get("settlements") or self.settlements
                    tid = data["traderID"]
                    if res.get("tradeState"):
                        self.trade_state = res["tradeState"]
                    self._append_trace(res.get("trace") or [])
                    speaker = self.trade_state["trader"]["name"] if self.trade_state else "Trader"
                    beat = res.get("spokenBeat") or {}
                    if beat.get("playerLine"):
                        self._append_chat(tid, "player", str(beat["playerLine"]))
                    if beat.get("npcLine"):
                        self._append_chat(tid, speaker, str(beat["npcLine"]))
                    if res.get("accepted"):
                        self.buy_cart.clear()
                        self.sell_cart.clear()
                        self.gift_shortfall_var.set(False)
                        if not beat.get("npcLine") and res.get("reactionLine"):
                            self._append_chat(tid, speaker, str(res["reactionLine"]))
                        # Strip any temporary refusal follow-up choices once deal succeeds
                        base_choices = [c for c in self.convo_choices if c.get("id") != "gift_shortfall_deal"]
                        self._render_convo_choices(base_choices)
                        self.status_var.set(f"Trade complete (Net ${res.get('totalValue', 0)} in {res.get('totalMs', 0)}ms)")
                    else:
                        if not beat.get("npcLine"):
                            self._append_chat(tid, speaker, "Can't close that deal as it stands - let's adjust the offer.")
                        follow_ups = beat.get("followUps") or []
                        if follow_ups:
                            merged = list(follow_ups) + [c for c in self.convo_choices if c.get("id") != "gift_shortfall_deal"]
                            self._render_convo_choices(merged)
                        self.status_var.set(f"Deal not closed ({res.get('reason')}) — check trace for details.")
                    self._render_trader_list()
                    self._render_settlements()
                    self._render_trade_tables()
                elif tag == "RESTOCK_DONE":
                    res = data["res"]
                    self.traders = data["traders"]
                    self.settlements = data.get("settlements") or self.settlements
                    if res.get("tradeState"):
                        self.trade_state = res["tradeState"]
                    self._append_trace(res.get("trace") or [])
                    self._render_trader_list()
                    self._render_settlements()
                    self._render_trade_tables()
                    self.status_var.set(f"Restock (+48h): +{res.get('added', 0)} units, protected {res.get('protectedSold', 0)}.")
                elif tag == "ROUTE_DONE":
                    res = data["res"]
                    self.traders = data["traders"]
                    if res.get("tradeState"):
                        self.trade_state = res["tradeState"]
                    self._append_trace(res.get("trace") or [])
                    self._render_trader_list()
                    self._render_trade_tables()
                    self.status_var.set(f"Route visit ({res.get('profileID')}) complete.")
                elif tag == "STANDING_DONE":
                    res = data["res"]
                    cv = data["convo"]
                    tid = data["traderID"]
                    if res.get("tradeState"):
                        self.trade_state = res["tradeState"]
                    self._append_trace(res.get("trace") or [])
                    self._append_trace(cv.get("trace") or [])
                    self.chat_logs[tid] = [(cv["speaker"], cv["greeting"])]
                    self._render_chat()
                    self._render_convo_choices(cv.get("choices") or [])
                    self._render_trade_tables()
                    self.status_var.set(f"Standing set to '{res.get('preset')}' — live prices & tone updated.")
                elif tag == "FEELING_DONE":
                    res = data["res"]
                    cv = data["convo"]
                    tid = data["traderID"]
                    if res.get("tradeState"):
                        self.trade_state = res["tradeState"]
                    self._append_trace(res.get("trace") or [])
                    self._append_trace(cv.get("trace") or [])
                    self.chat_logs[tid] = [(cv["speaker"], cv["greeting"])]
                    self._render_chat()
                    self._render_convo_choices(cv.get("choices") or [])
                    self._render_trade_tables()
                    self.status_var.set(f"Core Feeling set -> {res.get('feeling')} ({res.get('feelingFamily')}).")
                elif tag == "FEELING_AUDIT_DONE":
                    self._append_trace(data.get("trace") or [])
                    self.status_var.set(
                        f"12-Feeling Audit: opener={data.get('openerExact', 0)}/12 | "
                        f"Core={data.get('core', {}).get('feelingAwarePools', 0)}/{data.get('core', {}).get('poolCount', 0)} | "
                        f"DT={data.get('dt', {}).get('feelingAwarePools', 0)}/{data.get('dt', {}).get('poolCount', 0)}"
                    )
                elif tag == "GIFT_DONE":
                    res = data["res"]
                    tid = data["traderID"]
                    if res.get("tradeState"):
                        self.trade_state = res["tradeState"]
                    self._append_trace(res.get("trace") or [])
                    if res.get("playerLine"):
                        self._append_chat(tid, "player", str(res["playerLine"]))
                    if res.get("npcLine"):
                        self._append_chat(tid, str(res.get("speaker") or "Trader"), str(res["npcLine"]))
                    self._render_trade_tables()
                    self.status_var.set(f"Gift outcome: {res.get('outcome')}")
                elif tag == "SETTLEMENT_DONE":
                    self.settlements = data.get("settlements") or self.settlements
                    if data.get("tradeState"):
                        self.trade_state = data["tradeState"]
                        self._render_trade_tables()
                    self._append_trace(data.get("trace") or [])
                    self._render_settlements()
                    self.status_var.set("Settlement economy updated.")
                elif tag == "BENCH_DONE":
                    self._render_benchmark(data)
                    self.status_var.set("Benchmark complete.")
                elif tag == "SEARCH_DONE":
                    self._apply_search_hits(data)
                    self.status_var.set(f"{len(data)} items match filter.")
                elif tag == "CONVO_OPENED":
                    tid = data["traderID"]
                    self.chat_logs[tid] = [(data["speaker"], data["greeting"])]
                    self._render_chat()
                    self._render_convo_choices(data.get("choices") or [])
                    self._append_trace(data.get("trace") or [])
                    self.status_var.set("Conversation reopened.")
                elif tag == "CHANNEL_DONE":
                    ch = str(data.get("channel") or "in_person")
                    rl = str(data.get("role") or "merchant")
                    self.convo_channel_var.set("Radio" if ch == "radio" else "In-Person")
                    self.convo_role_var.set("Guard" if rl == "guard" else "Merchant")
                    prefix = "Radio" if ch == "radio" else "Chat"
                    if data.get("speaker"):
                        self.convo_title_lbl.config(text=f"{prefix}: {data['speaker']} ({data.get('archetypeLabel') or rl})")
                    self._render_convo_choices(data.get("choices") or [])
                    self._append_trace(data.get("trace") or [])
                    self._append_chat(data["traderID"], "system", f"Mode: {ch.upper()} / {rl.upper()}")
                    self.status_var.set(f"Conversation mode: {ch} ({rl}).")
                elif tag == "AD_BROADCAST_DONE":
                    tid = data["traderID"]
                    self._append_chat(
                        tid,
                        "system",
                        f"RADIO AD [{data.get('adKind')}] (RadioOS: AD: {data.get('headline')}) — {data.get('speaker')}: \"{data.get('radioLine')}\"",
                    )
                    self._append_trace(data.get("trace") or [])
                    self.status_var.set(f"Published Radio Ad ({data.get('activeAdCount')}/{data.get('maxConcurrentAds')} active) — click 'Answer Ad' to break in.")
                elif tag == "AD_BARK_DONE":
                    tid = data["traderID"]
                    self._append_chat(tid, "system", f"OVERHEAD STREET BARK (3..14 tiles) — {data.get('speaker')}: \"{data.get('barkLine')}\"")
                    self._append_trace(data.get("trace") or [])
                    self.status_var.set("Triggered physical proximity street bark.")
                elif tag == "AD_ANSWER_DONE":
                    tid = data["traderID"]
                    self.convo_channel_var.set("Radio")
                    self.convo_title_lbl.config(text=f"Radio Ad Call: {data['speaker']} ({data['archetypeLabel']})")
                    self._append_chat(tid, "system", "Broke in on Trader Broadcast (dt.trader_ad -> Radio Conversation)")
                    self._append_chat(tid, data["speaker"], data["greeting"])
                    self._render_convo_choices(data.get("choices") or [])
                    self._append_trace(data.get("trace") or [])
                    self.status_var.set("Radio ad callback opened with WorkingMemory focus pre-loaded.")
                elif tag == "AC_DONE":
                    self._render_ac_chips(data or [])
                elif tag == "CONVO_REPLY":
                    tid = data["traderID"]
                    if data.get("playerSay"):
                        self._append_chat(tid, "player", str(data["playerSay"]))
                    if data.get("npcSay"):
                        self._append_chat(tid, str(data.get("speaker") or "Trader"), str(data["npcSay"]))
                    self._render_convo_choices(data.get("choices") or [])
                    self._append_trace(data.get("trace") or [])
                    if data.get("traders"):
                        self.traders = data["traders"]
                        self._render_trader_list()
                    if data.get("tradeState"):
                        self.trade_state = data["tradeState"]
                        self.buy_cart.clear()
                        self.sell_cart.clear()
                        self._render_trade_tables()
                    self.status_var.set("Trader replied.")
                elif tag == "AUDIT_DONE":
                    self._render_audit(data)
                    self.status_var.set("Coverage audit complete.")
                elif tag == "TRACE_DONE":
                    self._render_trace(data)
                    self.status_var.set("Item trace complete.")
                elif tag == "GRADE_DONE":
                    self._render_grade(data)
        except queue.Empty:
            pass
        if not self._closing:
            self._after_id = self.root.after(50, self._drain_queue)

    def _apply_search_hits(self, hits: list[dict[str, Any]]) -> None:
        self.search_hits = hits
        vals = [f"{h['fullType']} | ${int(round(float(h['price'])))} ({h['category']}.{h['subcategory']})" for h in hits]
        self.search_combo["values"] = vals
        if vals:
            self.search_result_var.set(vals[0])

    def _on_close(self) -> None:
        self._closing = True
        if self._after_id is not None:
            try:
                self.root.after_cancel(self._after_id)
            except Exception:
                pass
            self._after_id = None
        if self._search_debounce_id is not None:
            try:
                self.root.after_cancel(self._search_debounce_id)
            except Exception:
                pass
            self._search_debounce_id = None
        if self._ac_debounce_id is not None:
            try:
                self.root.after_cancel(self._ac_debounce_id)
            except Exception:
                pass
            self._ac_debounce_id = None
        if self.client is not None:
            try:
                self.client.close()
            except Exception:
                pass
            self.client = None
        self.root.destroy()


def launch_gui(initial_save: Optional[str] = None, initial_catalog: Optional[str] = None) -> int:
    root = tk.Tk()
    TradingSandboxGUI(root, initial_save=initial_save, initial_catalog=initial_catalog)
    root.mainloop()
    return 0


if __name__ == "__main__":
    raise SystemExit(launch_gui())
