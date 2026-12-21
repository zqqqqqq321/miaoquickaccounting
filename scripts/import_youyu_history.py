#!/usr/bin/env python3
"""
有鱼记账历史数据 (.xlsx) -> 喵喵速记 Cloud Firestore 幂等导入脚本

目标 Firebase 项目与数据库（与项目源码保持一致）：
- Project ID:  accounting-4a3a1
- Database ID: ai-studio-096cc372-14e8-421e-88d0-814b3cfda690

特性：
1. 仅使用 Python 标准库即可解析 .xlsx 并执行 --dry-run 全量校验；
2. 账本映射：
   - 「回国工作R」(CNY) + 「美元账本D」(USD) -> 合并为双币种账本「回国工作」(currency='DUAL')
   - 「北京本科+澳洲留学R」 -> 单币种账本 (currency='CNY')
   - 「美国留学D」 -> 单币种账本 (currency='USD')
3. 分类归并：自动归并同义历史分类；真正写入时会先读取云端已有分类并复用其 categoryId，避免重复分类。
4. 幂等写入：使用确定性文档 ID，重复执行不会产生重复账单。
5. 严格校验：与 firestore.rules 的字段、长度、枚举、金额范围 (>0) 和日期格式保持 100% 一致。
"""

from __future__ import annotations

import argparse
import glob
import hashlib
import os
import re
import sys
import xml.etree.ElementTree as ET
import zipfile
from collections import Counter, defaultdict
from dataclasses import dataclass
from typing import Dict, List, Optional, Tuple

PROJECT_ID = "accounting-4a3a1"
DATABASE_ID = "ai-studio-096cc372-14e8-421e-88d0-814b3cfda690"
DEFAULT_HISTORY_DIR = "/Users/qizheng/dev/accountingApp/history data"

XLSX_NS = {"s": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}

LEDGER_SPECS: Dict[str, Dict[str, str]] = {
    "回国工作R": {
        "ledger_id": "ldg_hist_huiguo_dual",
        "ledger_name": "回国工作",
        "ledger_currency": "DUAL",
        "tx_currency": "CNY",
        "color": "#F26C57",
        "description": "回国工作日常收支（合并原回国工作R与美元账本D，支持双币种）",
    },
    "美元账本D": {
        "ledger_id": "ldg_hist_huiguo_dual",
        "ledger_name": "回国工作",
        "ledger_currency": "DUAL",
        "tx_currency": "USD",
        "color": "#F26C57",
        "description": "回国工作日常收支（合并原回国工作R与美元账本D，支持双币种）",
    },
    "北京本科+澳洲留学R": {
        "ledger_id": "ldg_hist_undergrad_au",
        "ledger_name": "北京本科+澳洲留学R",
        "ledger_currency": "CNY",
        "tx_currency": "CNY",
        "color": "#E89A1C",
        "description": "北京本科与澳洲留学期间人民币账单（2016-2026 历史导入）",
    },
    "美国留学D": {
        "ledger_id": "ldg_hist_us_study",
        "ledger_name": "美国留学D",
        "ledger_currency": "USD",
        "tx_currency": "USD",
        "color": "#4B8DF8",
        "description": "美国留学期间美元账单（历史导入）",
    },
}

EXPENSE_CATEGORY_MAP: Dict[str, str] = {
    "三餐": "餐饮",
    "餐饮": "餐饮",
    "日用品": "日用品",
    "生活日用": "日用品",
    "交通": "交通",
    "打车": "交通",
    "住宿": "住宿",
    "住宿费": "住宿",
    "旅游": "旅游",
    "旅行": "旅游",
    "旅游度假": "旅游",
    "医疗": "医疗",
    "健康医疗": "医疗",
    "护肤美妆": "护肤美妆",
    "护肤化妆": "护肤美妆",
    "猫猫": "猫猫",
    "Pet": "猫猫",
    "猫狗": "猫猫",
    "书+文具": "书+文具",
    "文具": "书+文具",
    "留学": "留学",
    "留学申请": "留学",
    "生日费用": "生日",
    "生日": "生日",
    "按摩": "按摩",
    "健身按摩": "按摩",
    "之前没记": "之前没记",
    "之前总记": "之前没记",
    "其它": "其他",
    "其他": "其他",
}

INCOME_CATEGORY_MAP: Dict[str, str] = {
    "卖家具": "卖二手",
    "卖二手": "卖二手",
    "股票": "投资收益",
    "投资收益": "投资收益",
}

CATEGORY_STYLE_RULES: List[Tuple[str, str, str]] = [
    (r"餐|饭|吃|食|外卖|零食|奶茶|水果|酸奶|工资|薪", "#E89A1C", "utensils"),
    (r"日用|购|淘宝|买|网费|话费", "#3F98B6", "shopping-bag"),
    (r"交通|车|地铁|公交|油|出行|换汇", "#2E9E77", "car"),
    (r"住宿|家|房|物业|公积", "#7D8B68", "home"),
    (r"娱乐|玩|游戏|电影|书影", "#5A73C4", "gamepad"),
    (r"医|药|健康|体检", "#C95A6B", "heart-pulse"),
    (r"学|书|文具|留学|GT", "#4B8D7A", "graduation-cap"),
    (r"旅|机票|酒店|迁徙", "#C28A5B", "plane"),
    (r"服饰|衣|鞋|护肤|美妆", "#B0745A", "shirt"),
    (r"猫|宠", "#E89A1C", "cat"),
    (r"礼|红包|人情|生日", "#D4625A", "gift"),
    (r"投资|理财|股|基金|收益|利息|返点", "#2BB69B", "trending-up"),
    (r"按摩|健身", "#8B6CE8", "dumbbell"),
]


@dataclass
class ParsedTransaction:
    doc_id: str
    ledger_id: str
    ledger_name: str
    tx_type: str
    category_name: str
    amount: float
    currency: str
    occurred_at: str
    note: str
    source_file: str
    source_row: int


def col_index_from_ref(cell_ref: str) -> int:
    m = re.match(r"([A-Z]+)", cell_ref)
    if not m:
        return 0
    idx = 0
    for ch in m.group(1):
        idx = idx * 26 + (ord(ch) - ord("A") + 1)
    return idx - 1


def read_xlsx_sheet1(path: str) -> List[List[str]]:
    with zipfile.ZipFile(path) as zf:
        shared: List[str] = []
        if "xl/sharedStrings.xml" in zf.namelist():
            sst = ET.fromstring(zf.read("xl/sharedStrings.xml"))
            for si in sst.findall(".//s:si", XLSX_NS):
                shared.append("".join(t.text or "" for t in si.findall(".//s:t", XLSX_NS)))

        sheet_xml = ET.fromstring(zf.read("xl/worksheets/sheet1.xml"))
        rows: List[List[str]] = []
        for row in sheet_xml.findall(".//s:sheetData/s:row", XLSX_NS):
            vals: Dict[int, str] = {}
            for cell in row.findall("s:c", XLSX_NS):
                ci = col_index_from_ref(cell.attrib.get("r", "A1"))
                ctype = cell.attrib.get("t")
                v_el = cell.find("s:v", XLSX_NS)
                t_el = cell.find(".//s:t", XLSX_NS)
                if ctype == "s" and v_el is not None and v_el.text is not None:
                    vals[ci] = shared[int(v_el.text)]
                elif t_el is not None and t_el.text is not None:
                    vals[ci] = t_el.text
                elif v_el is not None and v_el.text is not None:
                    vals[ci] = v_el.text
                else:
                    vals[ci] = ""
            if vals:
                max_col = max(vals.keys())
                rows.append([vals.get(i, "") for i in range(max_col + 1)])
        return rows


def map_category(tx_type: str, raw_name: str) -> str:
    clean = raw_name.strip()
    if not clean:
        return "其他" if tx_type == "expense" else "其他收入"
    if tx_type == "expense":
        return EXPENSE_CATEGORY_MAP.get(clean, clean)[:32]
    return INCOME_CATEGORY_MAP.get(clean, clean)[:32]


def infer_category_style(tx_type: str, name: str) -> Tuple[str, str]:
    for pattern, color, icon in CATEGORY_STYLE_RULES:
        if re.search(pattern, name):
            return color, icon
    if tx_type == "income":
        return "#2BB69B", "wallet"
    return "#6E7582", "star"


def stable_category_id(tx_type: str, name: str) -> str:
    digest = hashlib.sha1(f"{tx_type}:{name}".encode("utf-8")).hexdigest()[:12]
    return f"cat_hist_{tx_type[:3]}_{digest}"


def parse_all_excels(history_dir: str) -> Tuple[List[ParsedTransaction], List[Dict[str, str]], List[str]]:
    files = sorted(glob.glob(os.path.join(history_dir, "*.xlsx")))
    if not files:
        raise FileNotFoundError(f"未在目录中找到 .xlsx 文件: {history_dir}")

    transactions: List[ParsedTransaction] = []
    skipped_zero: List[str] = []
    ledgers_by_id: Dict[str, Dict[str, str]] = {}
    dup_counter: Counter[str] = Counter()

    for fpath in files:
        fname = os.path.basename(fpath)
        rows = read_xlsx_sheet1(fpath)
        for row_num, raw in enumerate(rows[1:], start=2):
            padded = raw + [""] * max(0, 11 - len(raw))
            if not any(cell.strip() for cell in padded):
                continue

            time_s = padded[0].strip()
            io_type_raw = padded[4].strip()
            raw_cat = padded[5].strip()
            amt_raw = padded[6].strip()
            note_raw = padded[8].strip()
            raw_book = padded[9].strip()

            if raw_book not in LEDGER_SPECS:
                raise ValueError(f"{fname} 第 {row_num} 行发现未映射的账本: {raw_book!r}")

            if io_type_raw == "支出":
                tx_type = "expense"
            elif io_type_raw == "收入":
                tx_type = "income"
            else:
                raise ValueError(f"{fname} 第 {row_num} 行发现未知收支类型: {io_type_raw!r}")

            amount_val = round(abs(float(amt_raw)), 2)
            if amount_val <= 0:
                skipped_zero.append(f"{fname}:{row_num} | {time_s} | {raw_book} | {raw_cat} | {amt_raw} | {note_raw}")
                continue
            if amount_val > 100_000_000:
                raise ValueError(f"{fname} 第 {row_num} 行金额超限: {amount_val}")

            occurred_at = time_s[:10]
            if not re.match(r"^\d{4}-\d{2}-\d{2}$", occurred_at):
                raise ValueError(f"{fname} 第 {row_num} 行日期格式非法: {time_s!r}")

            spec = LEDGER_SPECS[raw_book]
            ledgers_by_id[spec["ledger_id"]] = {
                "id": spec["ledger_id"],
                "name": spec["ledger_name"],
                "currency": spec["ledger_currency"],
                "color": spec["color"],
                "description": spec["description"],
            }

            category_name = map_category(tx_type, raw_cat)
            note = note_raw[:140]

            base_sig = f"{time_s}|{raw_book}|{tx_type}|{raw_cat}|{amount_val:.2f}|{note}"
            dup_counter[base_sig] += 1
            sig = f"{base_sig}#{dup_counter[base_sig]}"
            doc_id = f"tx_hist_{hashlib.sha1(sig.encode('utf-8')).hexdigest()[:16]}"

            transactions.append(
                ParsedTransaction(
                    doc_id=doc_id,
                    ledger_id=spec["ledger_id"],
                    ledger_name=spec["ledger_name"],
                    tx_type=tx_type,
                    category_name=category_name,
                    amount=amount_val,
                    currency=spec["tx_currency"],
                    occurred_at=occurred_at,
                    note=note,
                    source_file=fname,
                    source_row=row_num,
                )
            )

    id_set = {tx.doc_id for tx in transactions}
    assert len(id_set) == len(transactions), "生成了重复的交易文档 ID"
    for tx in transactions:
        assert re.match(r"^[a-zA-Z0-9_\-]{1,128}$", tx.doc_id)
        assert 1 <= len(tx.category_name) <= 32
        assert len(tx.note) <= 140
        assert tx.currency in ("CNY", "USD", "HKD", "JPY", "EUR")

    order = ["ldg_hist_huiguo_dual", "ldg_hist_undergrad_au", "ldg_hist_us_study"]
    ledgers = [ledgers_by_id[lid] for lid in order if lid in ledgers_by_id]
    return transactions, ledgers, skipped_zero


def print_summary(
    transactions: List[ParsedTransaction],
    ledgers: List[Dict[str, str]],
    skipped_zero: List[str],
) -> None:
    print("=" * 64)
    print("有鱼记账历史数据解析与校验报告")
    print("=" * 64)
    print(f"目标 Firebase Project : {PROJECT_ID}")
    print(f"目标 Firestore DB     : {DATABASE_ID}")
    print(f"有效交易总笔数        : {len(transactions)}")
    print(f"跳过 0 金额记录数     : {len(skipped_zero)}")
    for line in skipped_zero:
        print(f"  [SKIP] {line}")

    dates = [t.occurred_at for t in transactions]
    print(f"日期范围              : {min(dates)} ~ {max(dates)}")

    print("\n--- 目标账本汇总 ---")
    by_ledger = defaultdict(lambda: Counter())
    sums_by_ledger = defaultdict(lambda: defaultdict(float))
    for tx in transactions:
        by_ledger[tx.ledger_id][tx.currency] += 1
        sums_by_ledger[tx.ledger_id][(tx.currency, tx.tx_type)] += tx.amount

    for ldg in ledgers:
        lid = ldg["id"]
        cur_counts = dict(by_ledger[lid])
        print(f"• {ldg['name']} (id={lid}, currency={ldg['currency']})")
        print(f"  笔数分布: {cur_counts}")
        for cur in sorted(cur_counts.keys()):
            inc = sums_by_ledger[lid].get((cur, "income"), 0.0)
            exp = sums_by_ledger[lid].get((cur, "expense"), 0.0)
            print(f"  {cur} 累计收入: {inc:,.2f} | 累计支出: {exp:,.2f} | 净结余: {inc - exp:,.2f}")

    exp_cats = Counter(tx.category_name for tx in transactions if tx.tx_type == "expense")
    inc_cats = Counter(tx.category_name for tx in transactions if tx.tx_type == "income")
    print(f"\n--- 归并后支出分类 ({len(exp_cats)} 个) ---")
    print("  " + ", ".join(f"{k}({v})" for k, v in exp_cats.most_common()))
    print(f"\n--- 归并后收入分类 ({len(inc_cats)} 个) ---")
    print("  " + ", ".join(f"{k}({v})" for k, v in inc_cats.most_common()))
    print("\n[OK] 所有记录 100% 通过 firestore.rules 字段格式与范围校验。")


def execute_import(
    transactions: List[ParsedTransaction],
    ledgers: List[Dict[str, str]],
    uid: str,
    service_account_path: Optional[str],
) -> None:
    try:
        import firebase_admin
        from firebase_admin import credentials
        from google.cloud import firestore as gc_firestore
    except ImportError:
        print(
            "缺少依赖包，请先安装：\n"
            "  python3 -m pip install --user firebase-admin google-cloud-firestore",
            file=sys.stderr,
        )
        sys.exit(1)

    if service_account_path:
        cred = credentials.Certificate(service_account_path)
        app = firebase_admin.initialize_app(cred, {"projectId": PROJECT_ID})
        db = gc_firestore.Client(
            project=PROJECT_ID,
            database=DATABASE_ID,
            credentials=cred.get_credential(),
        )
    else:
        app = firebase_admin.initialize_app(options={"projectId": PROJECT_ID})
        db = gc_firestore.Client(project=PROJECT_ID, database=DATABASE_ID)

    _ = app
    server_ts = gc_firestore.SERVER_TIMESTAMP

    existing_cats: Dict[Tuple[str, str], str] = {}
    max_sort_order = 0
    for doc in db.collection("categories").where("ownerId", "==", uid).stream():
        data = doc.to_dict() or {}
        ctype = data.get("type")
        cname = data.get("name")
        if ctype in ("expense", "income") and isinstance(cname, str):
            existing_cats[(ctype, cname)] = doc.id
            max_sort_order = max(max_sort_order, int(data.get("sortOrder", 0) or 0))
    print(f"已检测到云端现有分类 {len(existing_cats)} 个，将自动复用同名分类。")

    batch = db.batch()
    for ldg in ledgers:
        ref = db.collection("ledgers").document(ldg["id"])
        snap = ref.get()
        payload = {
            "ownerId": uid,
            "name": ldg["name"],
            "description": ldg["description"],
            "currency": ldg["currency"],
            "color": ldg["color"],
            "monthlyBudget": 8000.0 if ldg["id"] == "ldg_hist_huiguo_dual" else 0.0,
            "updatedAt": server_ts,
        }
        if not snap.exists:
            payload["createdAt"] = server_ts
            batch.set(ref, payload)
        else:
            batch.set(ref, payload, merge=True)
    batch.commit()
    print(f"已写入/更新 {len(ledgers)} 个账本。")

    needed_cats: List[Tuple[str, str]] = []
    seen_pairs = set()
    for tx in transactions:
        pair = (tx.tx_type, tx.category_name)
        if pair not in seen_pairs:
            seen_pairs.add(pair)
            needed_cats.append(pair)

    cat_id_map: Dict[Tuple[str, str], str] = dict(existing_cats)
    new_cat_count = 0
    cat_batch = db.batch()
    next_sort = max_sort_order + 1
    for tx_type, cname in needed_cats:
        if (tx_type, cname) in cat_id_map:
            continue
        cid = stable_category_id(tx_type, cname)
        color, icon = infer_category_style(tx_type, cname)
        cat_batch.set(
            db.collection("categories").document(cid),
            {
                "ownerId": uid,
                "ledgerId": "global",
                "type": tx_type,
                "name": cname,
                "color": color,
                "icon": icon,
                "sortOrder": next_sort,
                "createdAt": server_ts,
                "updatedAt": server_ts,
            },
        )
        cat_id_map[(tx_type, cname)] = cid
        next_sort += 1
        new_cat_count += 1
    if new_cat_count > 0:
        cat_batch.commit()
    print(f"已新增 {new_cat_count} 个历史分类，复用 {len(needed_cats) - new_cat_count} 个已有分类。")

    batch_size = 400
    total = len(transactions)
    for start in range(0, total, batch_size):
        chunk = transactions[start : start + batch_size]
        tx_batch = db.batch()
        for tx in chunk:
            cid = cat_id_map[(tx.tx_type, tx.category_name)]
            tx_batch.set(
                db.collection("transactions").document(tx.doc_id),
                {
                    "ownerId": uid,
                    "ledgerId": tx.ledger_id,
                    "categoryId": cid,
                    "categoryName": tx.category_name,
                    "type": tx.tx_type,
                    "amount": tx.amount,
                    "currency": tx.currency,
                    "occurredAt": tx.occurred_at,
                    "note": tx.note,
                    "source": "manual",
                    "createdAt": server_ts,
                    "updatedAt": server_ts,
                },
            )
        tx_batch.commit()
        done = min(start + batch_size, total)
        print(f"  已写入交易 {done}/{total} ({done * 100 // total}%)")

    print(f"\n[DONE] 全部 {total} 条历史账单已成功导入 Firestore！")


def main() -> None:
    parser = argparse.ArgumentParser(description="有鱼记账历史数据 -> Firestore 导入工具")
    parser.add_argument(
        "--history-dir",
        default=DEFAULT_HISTORY_DIR,
        help=f"历史 .xlsx 目录（默认：{DEFAULT_HISTORY_DIR}）",
    )
    parser.add_argument(
        "--execute",
        action="store_true",
        help="实际写入 Firestore（不加此参数时仅做 --dry-run 本地校验）",
    )
    parser.add_argument("--uid", help="你的 Firebase Auth UID（--execute 时必填）")
    parser.add_argument(
        "--service-account",
        help="Firebase Admin SDK 服务账号密钥 JSON 路径（可选，不填则使用 Application Default Credentials）",
    )
    args = parser.parse_args()

    transactions, ledgers, skipped_zero = parse_all_excels(args.history_dir)
    print_summary(transactions, ledgers, skipped_zero)

    if not args.execute:
        print("\n当前为 Dry-Run 预演模式，未修改云端数据。")
        print("确认无误后，使用 --execute --uid <你的UID> --service-account <密钥JSON> 执行导入。")
        return

    if not args.uid:
        print("错误：使用 --execute 时必须提供 --uid <你的Firebase UID>", file=sys.stderr)
        sys.exit(2)

    execute_import(transactions, ledgers, args.uid.strip(), args.service_account)


if __name__ == "__main__":
    main()
