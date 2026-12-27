"""Official TWSE daily stock price fallback (STOCK_DAY)."""

from __future__ import annotations

from datetime import date, datetime
from typing import Any, Dict, List, Optional

import requests

from config import HEADERS, TIMEOUT
from utils.logger import get_logger

logger = get_logger(__name__)

TWSE_STOCK_DAY_URL = "https://www.twse.com.tw/rwd/zh/afterTrading/STOCK_DAY"
TPEX_TRADING_STOCK_URL = "https://www.tpex.org.tw/www/zh-tw/afterTrading/tradingStock"


def _parse_roc_date(value: Any) -> Optional[str]:
    parts = str(value or "").strip().split("/")
    if len(parts) != 3:
        return None
    try:
        year = int(parts[0]) + 1911
        month = int(parts[1])
        day = int(parts[2])
        return date(year, month, day).isoformat()
    except ValueError:
        return None


def _parse_float(value: Any) -> Optional[float]:
    text = str(value or "").strip().replace(",", "")
    if not text or text in {"--", "---", "N/A", "nan"}:
        return None
    try:
        num = float(text)
    except ValueError:
        return None
    return num if num > 0 else None


def _month_starts(count: int, *, today: Optional[date] = None) -> List[str]:
    current = today or datetime.now().date()
    year, month = current.year, current.month
    months: List[str] = []
    for _ in range(max(1, count)):
        months.append(f"{year:04d}{month:02d}01")
        month -= 1
        if month == 0:
            month = 12
            year -= 1
    months.reverse()
    return months


def parse_twse_stock_day_payload(payload: Dict[str, Any]) -> List[Dict[str, Any]]:
    """Parse a TWSE STOCK_DAY JSON response into normalized daily OHLCV rows."""
    if not isinstance(payload, dict) or payload.get("stat") != "OK":
        return []
    rows = payload.get("data")
    if not isinstance(rows, list):
        return []
    parsed: List[Dict[str, Any]] = []
    for row in rows:
        if not isinstance(row, list) or len(row) < 7:
            continue
        iso_date = _parse_roc_date(row[0])
        volume = _parse_float(row[1])
        high = _parse_float(row[4])
        low = _parse_float(row[5])
        close = _parse_float(row[6])
        if not iso_date or None in (low, high, close):
            continue
        if not (0 < low <= close <= high):
            continue
        parsed.append(
            {
                "date": iso_date,
                "low": low,
                "high": high,
                "close": close,
                "volume": volume,
            }
        )
    return parsed


def get_twse_daily_prices(
    stock_id: str,
    *,
    months: int = 13,
) -> List[Dict[str, Any]]:
    """Fetch unadjusted daily prices from TWSE STOCK_DAY for listed securities."""
    by_date: Dict[str, Dict[str, Any]] = {}
    session = requests.Session()
    try:
        for month_param in _month_starts(months):
            try:
                response = session.get(
                    TWSE_STOCK_DAY_URL,
                    params={
                        "date": month_param,
                        "stockNo": stock_id,
                        "response": "json",
                    },
                    headers={**HEADERS, "Accept": "application/json"},
                    timeout=TIMEOUT,
                )
                response.raise_for_status()
                payload = response.json()
            except (requests.RequestException, ValueError) as exc:
                logger.warning(
                    "TWSE STOCK_DAY unavailable for %s (%s): %s",
                    stock_id,
                    month_param,
                    exc,
                )
                continue
            for item in parse_twse_stock_day_payload(payload):
                by_date[item["date"]] = item
    finally:
        session.close()
    return [by_date[d] for d in sorted(by_date)]


def _tpex_month_dates(count: int, *, today: Optional[date] = None) -> List[str]:
    current = today or datetime.now().date()
    year, month = current.year, current.month
    months: List[str] = []
    for _ in range(max(1, count)):
        months.append(f"{year:04d}/{month:02d}/01")
        month -= 1
        if month == 0:
            month = 12
            year -= 1
    months.reverse()
    return months


def parse_tpex_trading_stock_payload(payload: Dict[str, Any]) -> List[Dict[str, Any]]:
    """Parse a TPEx tradingStock JSON response into normalized daily OHLCV rows."""
    if not isinstance(payload, dict) or str(payload.get("stat") or "").lower() != "ok":
        return []
    tables = payload.get("tables")
    if not isinstance(tables, list) or not tables or not isinstance(tables[0], dict):
        return []
    rows = tables[0].get("data")
    if not isinstance(rows, list):
        return []
    parsed: List[Dict[str, Any]] = []
    for row in rows:
        if not isinstance(row, list) or len(row) < 7:
            continue
        iso_date = _parse_roc_date(row[0])
        lots = _parse_float(row[1])
        high = _parse_float(row[4])
        low = _parse_float(row[5])
        close = _parse_float(row[6])
        if not iso_date or None in (low, high, close):
            continue
        if not (0 < low <= close <= high):
            continue
        parsed.append(
            {
                "date": iso_date,
                "low": low,
                "high": high,
                "close": close,
                "volume": lots * 1000.0 if lots is not None else None,
            }
        )
    return parsed


def get_tpex_daily_prices(
    stock_id: str,
    *,
    months: int = 13,
) -> List[Dict[str, Any]]:
    """Fetch unadjusted daily prices from TPEx tradingStock for OTC securities."""
    by_date: Dict[str, Dict[str, Any]] = {}
    session = requests.Session()
    try:
        for month_param in _tpex_month_dates(months):
            try:
                response = session.get(
                    TPEX_TRADING_STOCK_URL,
                    params={
                        "code": stock_id,
                        "date": month_param,
                        "response": "json",
                    },
                    headers={**HEADERS, "Accept": "application/json"},
                    timeout=TIMEOUT,
                )
                response.raise_for_status()
                payload = response.json()
            except (requests.RequestException, ValueError) as exc:
                logger.warning(
                    "TPEx tradingStock unavailable for %s (%s): %s",
                    stock_id,
                    month_param,
                    exc,
                )
                continue
            for item in parse_tpex_trading_stock_payload(payload):
                by_date[item["date"]] = item
    finally:
        session.close()
    return [by_date[d] for d in sorted(by_date)]
