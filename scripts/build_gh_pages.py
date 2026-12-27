#!/usr/bin/env python3
"""Build a static GitHub Pages bundle for TW Stock Lab."""

from __future__ import annotations

import argparse
import html
import json
import os
import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from version import __version__  # noqa: E402

DEFAULT_API_BASE = "https://tw-stock-analysis-1112932.onrender.com"


def _offline_directory_from_snapshot() -> dict:
    snapshot_path = ROOT / "stock" / "official_stock_snapshot.json"
    if not snapshot_path.is_file():
        return {"updated_at": "", "source": "snapshot", "securities": []}
    payload = json.loads(snapshot_path.read_text(encoding="utf-8"))
    stocks = payload.get("stocks") or {}
    fetched_at = str(payload.get("fetched_at") or "")
    updated_at = fetched_at.split("T", 1)[0] if "T" in fetched_at else fetched_at
    return {
        "updated_at": updated_at,
        "source": "TWSE/TPEx snapshot",
        "securities": [
            [
                code,
                item.get("name", ""),
                item.get("market", ""),
                item.get("asset_type", ""),
            ]
            for code, item in sorted(stocks.items())
        ],
    }


def _render_public_index(template_text: str, api_base: str) -> str:
    rendered = template_text
    rendered = re.sub(
        r"\{%\s*if local_shutdown_enabled\s*%\}.*?\{%\s*endif\s*%\}",
        "",
        rendered,
        flags=re.DOTALL,
    )
    rendered = re.sub(
        r"\{%\s*if public_mode\s*%\}(.*?)\{%\s*else\s*%\}.*?\{%\s*endif\s*%\}",
        r"\1",
        rendered,
        flags=re.DOTALL,
    )
    if "{{" in rendered or "{%" in rendered:
        raise ValueError("Unresolved Jinja2 syntax remains in templates/index.html")

    escaped_api = html.escape(api_base.rstrip("/"), quote=True)
    meta_tag = f'  <meta name="api-base-url" content="{escaped_api}">\n'
    rendered = rendered.replace(
        '  <link rel="manifest" href="/manifest.json">',
        meta_tag + '  <link rel="manifest" href="./manifest.json">',
        1,
    )
    replacements = {
        'href="/picture/': 'href="./picture/',
        'src="/picture/': 'src="./picture/',
        'href="/static/': 'href="./static/',
        'src="/static/': 'src="./static/',
        'href="/"': 'href="./"',
    }
    for old, new in replacements.items():
        rendered = rendered.replace(old, new)
    return rendered


def _rewrite_offline_html(text: str) -> str:
    replacements = {
        'href="/manifest.json"': 'href="../manifest.json"',
        'href="/picture/': 'href="../picture/',
        'src="/picture/': 'src="../picture/',
        'href="/static/': 'href="../static/',
        'src="/static/': 'src="../static/',
        'href="/"': 'href="../"',
    }
    for old, new in replacements.items():
        text = text.replace(old, new)
    return text


def _build_service_worker(source_text: str) -> str:
    """Adapt root-relative service worker paths for GitHub Pages subpaths."""
    # Replace leading "/" in SHELL paths with "./" so caches.addAll resolves
    # relative to the GitHub Pages repository subpath.
    adapted = source_text.replace('"/static/', '"./static/')
    adapted = adapted.replace('"/offline/', '"./offline/')
    adapted = adapted.replace('"/manifest.json"', '"./manifest.json"')
    adapted = adapted.replace('"/picture/', '"./picture/')
    adapted = adapted.replace(
        'const path = url.pathname + url.search;',
        'const scopePath = new URL("./", self.registration.scope).pathname;\n'
        '  const relPath = url.pathname.startsWith(scopePath) ? "./" + url.pathname.slice(scopePath.length) : url.pathname;\n'
        '  const path = relPath + url.search;',
    )
    adapted = adapted.replace(
        'if (request.mode === "navigate" && url.pathname === "/") {',
        'const scopeHome = new URL("./", self.registration.scope).pathname;\n'
        '  if (request.mode === "navigate" && (url.pathname === scopeHome || url.pathname === scopeHome + "index.html")) {',
    )
    return adapted


def build_pages(output_dir: Path, api_base: str = DEFAULT_API_BASE) -> None:
    if output_dir.exists():
        shutil.rmtree(output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)

    # 1. Render index.html and 404.html
    template_text = (ROOT / "templates" / "index.html").read_text(encoding="utf-8")
    index_html = _render_public_index(template_text, api_base)
    (output_dir / "index.html").write_text(index_html, encoding="utf-8")
    (output_dir / "404.html").write_text(index_html, encoding="utf-8")

    # 2. Copy static assets and rewrite offline.html
    shutil.copytree(ROOT / "static", output_dir / "static")
    offline_html_path = output_dir / "static" / "offline.html"
    offline_html_path.write_text(
        _rewrite_offline_html(offline_html_path.read_text(encoding="utf-8")),
        encoding="utf-8",
    )

    # 3. Copy icons/pictures (excluding legacy ignored folders if present)
    shutil.copytree(
        ROOT / "picture",
        output_dir / "picture",
        ignore=shutil.ignore_patterns("side", "border"),
    )

    # 4. Generate root service-worker.js, manifest.json, offline/securities.json, .nojekyll
    sw_source = (ROOT / "static" / "service-worker.js").read_text(encoding="utf-8")
    (output_dir / "service-worker.js").write_text(
        _build_service_worker(sw_source),
        encoding="utf-8",
    )

    manifest = {
        "name": "台股投資研究室 TW Stock Lab",
        "short_name": "TW Stock Lab",
        "version": __version__,
        "start_url": "./",
        "display": "standalone",
        "background_color": "#f5f7fa",
        "theme_color": "#123047",
        "icons": [
            {
                "src": "./picture/icon/app-icon.svg",
                "sizes": "any",
                "type": "image/svg+xml",
            },
        ],
    }
    (output_dir / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )

    offline_dir = output_dir / "offline"
    offline_dir.mkdir(parents=True, exist_ok=True)
    (offline_dir / "securities.json").write_text(
        json.dumps(
            _offline_directory_from_snapshot(),
            ensure_ascii=False,
            separators=(",", ":"),
        ),
        encoding="utf-8",
    )

    (output_dir / ".nojekyll").write_text("", encoding="utf-8")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output",
        default="_site",
        help="Output directory for the static GitHub Pages bundle (default: _site)",
    )
    parser.add_argument(
        "--api-base",
        default=os.getenv("TWSTOCK_API_BASE_URL", DEFAULT_API_BASE),
        help="Cloud backend API base URL (default: %(default)s)",
    )
    args = parser.parse_args(argv)
    output_dir = (ROOT / args.output).resolve() if not os.path.isabs(args.output) else Path(args.output)
    build_pages(output_dir, api_base=args.api_base)
    print(f"Built GitHub Pages bundle at {output_dir} (API base: {args.api_base})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
