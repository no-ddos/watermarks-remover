#!/usr/bin/env python3
"""Единый линтер humanizer (remove-ai-marks): один вход, два режима.

    py -3 lint.py файл.txt [--genre academic|legal|fiction|news] [--before исходник.txt] [--json]
    py -3 lint.py - < текст          (текст из stdin, UTF-8)
    py -3 lint.py --self-test

Полный режим (если стоят razdel и pymorphy3): балл чистоты, хард-баны, маркеры, ритм,
морфология, структура, факт-замок (--before). Движок: scan.py + humanizer_metrics
(ilyautov/humanizer-ru, MIT).
Лёгкий режим (только стандартная библиотека Python 3.10+): хард-баны и маркеры из
humanizer_metrics/markers.py, без балла, ритма и факт-замка.
В обоих режимах добавлены проверки из smixs/humanizer-ru (MIT): математические знаки
в прозе и горизонтальные разделители «---».
Код выхода: 0 чисто, 1 есть хард-бан или ошибка, 2 сбой (нет файла, новый факт при --before).
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import os
import re
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
GENRES = ("marketing", "academic", "legal", "fiction", "news")
INSTALL_HINT = "py -3 -m pip install --user razdel pymorphy3 pymorphy3-dicts-ru"

# --- проверки из smixs/humanizer-ru (паттерн 69 и разделители) ---
MATH_RE = re.compile(r"(?:[≈≥≤≠±⇒⇐←→]|(?<=\s)[=><&+](?=\s)|\d\+(?!\d)|\bvs\.?(?=\s))")
HR_RE = re.compile(r"^\s*(-{3,}|\*{3,}|_{3,})\s*$")
STRIP_RE = re.compile(r"```.*?```|`[^`\n]+`|https?://\S+", re.S)
EXTRAS_MUTED = {"academic", "legal"}  # формулы и разделители там законны


def _blank(m: re.Match) -> str:
    return re.sub(r"[^\n]", " ", m.group(0))


def extra_errors(text: str, genre: str) -> list[str]:
    if genre in EXTRAS_MUTED:
        return []
    out: list[str] = []
    body = STRIP_RE.sub(_blank, text)
    lines = body.split("\n")
    start = 0
    if lines and lines[0].strip() == "---":  # frontmatter
        for i in range(1, min(len(lines), 40)):
            if lines[i].strip() == "---":
                start = i + 1
                break
    for n, line in enumerate(lines[start:], start + 1):
        if line.lstrip().startswith("|"):  # таблицы не трогаем
            continue
        if HR_RE.match(line):
            out.append(f"стр. {n}: разделитель «---» между абзацами (границы задают заголовки)")
            continue
        m = MATH_RE.search(line)
        if m:
            out.append(f"стр. {n}: знак «{m.group(0).strip()}» в прозе (#69, писать словами)")
    return out


def utf8_console() -> None:
    if hasattr(sys.stdin, "reconfigure"):
        sys.stdin.reconfigure(encoding="utf-8", errors="strict")
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8", errors="replace")


def read_text(src: str) -> str:
    try:
        if src == "-":
            return sys.stdin.read().lstrip("\ufeff")
        return Path(src).read_text(encoding="utf-8-sig")
    except FileNotFoundError:
        print(f"[ошибка] файл не найден: {src}", file=sys.stderr)
        raise SystemExit(2)
    except UnicodeDecodeError:
        print(f"[ошибка] {src} не в UTF-8, сохрани файл в UTF-8", file=sys.stderr)
        raise SystemExit(2)
    except OSError as exc:
        print(f"[ошибка] не могу прочитать {src}: {exc.strerror or exc}", file=sys.stderr)
        raise SystemExit(2)


def load_markers():
    """markers.py без пакета humanizer_metrics: ему нужны только re и dataclasses."""
    path = HERE / "humanizer_metrics" / "markers.py"
    spec = importlib.util.spec_from_file_location("hm_markers", path)
    mod = importlib.util.module_from_spec(spec)
    sys.modules["hm_markers"] = mod  # dataclass ищет модуль по имени
    spec.loader.exec_module(mod)
    return mod


def have_full() -> bool:
    try:
        import razdel  # noqa: F401
        import pymorphy3  # noqa: F401
        return True
    except ImportError:
        return False


def lines_of(text: str, positions: list[int], limit: int = 3) -> str:
    ls = sorted({text.count("\n", 0, p) + 1 for p in positions})
    more = f", +{len(ls) - limit}" if len(ls) > limit else ""
    return "стр. " + ", ".join(str(n) for n in ls[:limit]) + more


def run_lite(text: str, genre: str, as_json: bool) -> int:
    mk = load_markers()
    words = len(re.findall(r"\w+", text))
    bans = mk.mute_by_genre(mk.effective_hard_bans(mk.scan_hard_bans(text), words),
                            genre, mk.GENRE_MUTED_BANS)
    soft = mk.mute_by_genre(mk.scan_markers(text), genre, mk.GENRE_MUTED_CATEGORIES)
    extras = extra_errors(text, genre)
    if as_json:
        print(json.dumps({"mode": "lite", "genre": genre,
                          "hard_bans": [{"marker": h.marker, "count": h.count} for h in bans],
                          "markers": [{"category": h.category, "marker": h.marker, "count": h.count}
                                      for h in soft],
                          "extra_errors": extras, "verdict": mk.marker_verdict(soft)},
                         ensure_ascii=False, indent=2))
    else:
        print("=== lint (лёгкий режим: без балла, ритма и факт-замка) ===")
        print(f"жанр: {genre}\n")
        print("HARD BANS:" if bans or extras else "Хард-банов нет.")
        for h in bans:
            print(f"  ⛔ {h.marker} ×{h.count} ({lines_of(text, h.positions)})")
        for e in extras:
            print(f"  ⛔ {e}")
        if soft:
            print(f"\nМаркеры: {len(soft)}, вердикт: {mk.marker_verdict(soft)}")
            for h in soft:
                print(f"  • [{h.category}] «{h.marker}» ×{h.count} ({lines_of(text, h.positions)})")
        print(f"\nПолный режим (балл, ритм, факт-замок): {INSTALL_HINT}")
    return 1 if (bans or extras) else 0


def run_full(src: str, text: str, genre: str, before: str | None, as_json: bool) -> int:
    path, tmp = src, None
    if src == "-":
        fd, tmp = tempfile.mkstemp(suffix=".txt")
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        path = tmp
    sys.path.insert(0, str(HERE))
    try:
        import scan
        argv = [path, "--genre", genre] + (["--before", before] if before else []) + (["--json"] if as_json else [])
        sys.argv = ["scan.py"] + argv
        rc = scan.main()
    finally:
        if tmp:
            os.unlink(tmp)
    extras = extra_errors(text, genre)
    if extras:
        out = sys.stderr if as_json else sys.stdout
        print("\nДОП. ПРОВЕРКИ (smixs):", file=out)
        for e in extras:
            print(f"  ⛔ {e}", file=out)
        rc = rc or 1
    return rc


def self_test() -> int:
    bad = ("В современном мире важно отметить, что это не просто текст, а ключевой этап. "
           "Скорость > идеальности.\n\n---\n\nИдея → прототип.")
    good = "Мы выпустили версию 2.1 в пятницу. Баг с загрузкой файлов исправлен."
    mk = load_markers()
    assert mk.scan_hard_bans(bad), "хард-баны не найдены"
    assert len(extra_errors(bad, "marketing")) >= 3, "extras: ждали >=3"
    assert not extra_errors(bad, "academic"), "extras должны глушиться в academic"
    assert not mk.scan_hard_bans(good) and not extra_errors(good, "marketing"), "ложное срабатывание"
    print("self-test OK (лёгкий режим); полный режим:", "доступен" if have_full() else "недоступен (нет razdel/pymorphy3)")
    return 0


def main() -> int:
    utf8_console()
    ap = argparse.ArgumentParser(description="Единый линтер humanizer")
    ap.add_argument("source", nargs="?", help="файл или '-' для stdin")
    ap.add_argument("--genre", choices=GENRES, default="marketing")
    ap.add_argument("--before", help="исходник до правки (только полный режим): было/стало и факт-замок")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--lite", action="store_true", help="принудительно лёгкий режим")
    ap.add_argument("--self-test", action="store_true")
    a = ap.parse_args()
    if a.self_test:
        return self_test()
    if not a.source:
        ap.error("нужен файл или '-'")
    text = read_text(a.source)
    if not text.strip():
        print("Текст пуст, проверять нечего.")
        return 0
    if a.lite or not have_full():
        if a.before:
            print("[предупреждение] --before работает только в полном режиме", file=sys.stderr)
        return run_lite(text, a.genre, a.json)
    return run_full(a.source, text, a.genre, a.before, a.json)


if __name__ == "__main__":
    raise SystemExit(main())
