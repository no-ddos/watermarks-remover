# watermarks-remover — Grok Build edition

**EN:** A Grok Build-only fork of [guillaumemeyer/watermarks-remover](https://github.com/guillaumemeyer/watermarks-remover).
It installs a `/remove-ai-marks` skill into Grok Build on Windows 11 (PowerShell 5.1, Python 3.10+ via `py`).
Paste text or give a file path: invisible Unicode and file metadata (C2PA/EXIF/XMP, docx/pdf/png/...) are
cleaned by a small local Python service, and the prose is rewritten by the agent to reduce statistical AI
watermarks. Start the service by hand; there is no autostart. MIT license.

> Grok Build fork by MrProton (@no_ddos, GitHub `no-ddos`). Оригинальный автор и лицензия MIT сохранены (см. `LICENSE`, `NOTICE`).

---

## Что это и как работает

Ты пишешь в чате Grok Build `/remove-ai-marks`, вставляешь текст или даёшь путь к файлу. Дальше:

```
Текст из чата ──▶ временный файл ──▶ Слой A (сервис: невидимые символы)
                                            │
                                            ▼
                               Слой B (агент Grok: перефразирование)
                                            │
                                            ▼
                         Слой A ещё раз (сервис) ──▶ готовый текст в чате

Путь к файлу ──▶ inspect (отчёт) ──▶ clean (сервис) ──▶ <имя>.cleaned.<расширение> рядом с оригиналом
```

- **Слой A** (детерминированный, без ИИ): убирает zero-width, bidi, tag-символы, странные пробелы; чистит
  метаданные файлов (C2PA, EXIF, XMP, свойства docx/xlsx/pptx/odt/epub, pdf, png/jpg/webp/gif/svg, html/md/tex).
- **Слой B** (по желанию): статистические водяные знаки сидят в выборе слов, их нельзя «вычистить» скриптом.
  Агент перефразирует текст, сохраняя факты, числа, имена, код. Это best effort, не гарантия.
- **Сервис** — маленький Python-скрипт на стандартной библиотеке, слушает только `127.0.0.1:8765`.
  Ты запускаешь его **вручную**. Автозапуска нет.
- Скилл вызывает сервис через `scripts\wm.ps1` (PowerShell 5.1), а не через сырой `curl`, чтобы не ломаться
  на кавычках и лимите длины команды в Windows.

Используй только для **своего** контента (приватность, гигиена, исследования). Результат не доказывает, что
текст написан человеком; сдача «очищенных» работ как своих там, где это запрещено, — вопрос академической
честности, а не технологии (`skills/remove-ai-marks/references/ethics.md`).

## Требования

- Windows 11, PowerShell 5.1 (есть из коробки; PowerShell 7 тоже подойдёт)
- Python 3.10+ с лаунчером `py` (у тебя 3.11, проверка: `py -3 --version`)
- Grok Build (`grok --version`) и Git (или скачай ZIP репозитория)
- Для расширенной очистки файлов, по желанию: `exiftool` + `qpdf` (PDF), `ghostscript` (картинки внутри PDF),
  `ffmpeg` (видео/аудио), `c2patool` (C2PA). Без них docx/xlsx/pptx/png/jpg/svg/html/md/txt работают.

## Установка

```powershell
git clone https://github.com/no-ddos/watermarks-remover.git
cd watermarks-remover
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

`install.ps1` проверит Python, скопирует скилл в `%USERPROFILE%\.grok\skills\remove-ai-marks`
(старую копию не удаляет, а переносит в `%USERPROFILE%\.grok\skills-backup\`) и напечатает следующие шаги.
Ключ `-ExecutionPolicy Bypass` нужен потому, что на Windows 11 по умолчанию запуск `.ps1` запрещён.

### Запуск сервиса (вручную, в отдельном окне PowerShell)

```powershell
cd путь\до\watermarks-remover
py -3 service\scripts\server.py --host 127.0.0.1 --port 8765
```

Или то же самое помощником: `powershell -NoProfile -ExecutionPolicy Bypass -File .\start-service.ps1`
(он ещё сам скажет, что сервис уже запущен или порт занят). Окно оставь открытым, пока работаешь; `Ctrl+C` останавливает.

### Проверка

```powershell
curl.exe -s http://127.0.0.1:8765/health     # {"ok": true, "version": "..."}
grok inspect                                  # remove-ai-marks должен быть в списке skills (source: user)
```

Затем **перезапусти Grok Build** (или открой новую сессию) и в чате введи `/remove-ai-marks`.

## Обновление и запуск (Windows PowerShell)

```powershell
cd watermarks-remover
git pull
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
# закрой окно со старым сервисом, потом в отдельном окне:
powershell -NoProfile -ExecutionPolicy Bypass -File .\start-service.ps1
# затем открой НОВУЮ сессию Grok Build и: /remove-ai-marks напиши текст про ...
```

`install.ps1` сам ставит пакеты для полного линтера (`razdel`, `pymorphy3`; пропуск: `-NoDeps`). Не поставились: линтер работает в лёгком режиме, ничего не ломается.

## Примеры в чате

Текст:

```
/remove-ai-marks
Переработай этот текст и убери метки ИИ:
<вставленный текст>
```

Только невидимые символы, без рерайта:

```
/remove-ai-marks очисти только скрытые символы в этом тексте, ничего не переписывай: ...
```

Файл (результат рядом: `доклад.cleaned.docx`, оригинал не трогается):

```
/remove-ai-marks очисти метаданные файла C:\Users\Anon\Documents\доклад.docx
```

Файл + рерайт текста внутри:

```
/remove-ai-marks очисти C:\Users\Anon\Documents\эссе.txt и перефразируй текст
```

Перезаписать оригинал (только если прямо сказать): «... и сохрани поверх оригинала».

Что скилл отвечает: сколько символов удалено, какие метаданные сброшены, что сделал слой B, оговорки
(«нельзя утверждать, что текст неотличим от человеческого»).

> **Скрытые символы и вставка из чата.** При вставке текста в чат невидимые символы могут потеряться ещё до того,
> как текст дойдёт до сервиса. Если нужна именно проверка/чистка скрытых символов, дай **путь к файлу** или сохрани
> текст в файл сам.

## Режим «написать текст» (+ очеловечивание)

Скилл умеет не только перерабатывать готовый текст, но и **написать новый** и сразу его очеловечить и почистить.
Правила очеловечивания объединены из двух MIT-проектов, [ilyautov/humanizer-ru](https://github.com/ilyautov/humanizer-ru) и
[smixs/humanizer-ru](https://github.com/smixs/humanizer-ru), без повторов: один `RULES.md`, один справочник на 75 паттернов, один линтер
(`skills/remove-ai-marks/humanizer/`, подробности в его README).

```
/remove-ai-marks напиши текст на 300 слов про пользу сна для студентов
```

Что происходит внутри:

```
бриф ──▶ черновик (агент Grok) ──▶ очеловечивание по единым правилам
                                          │
                                          ▼
                              линтер (хард-баны, балл, факт-замок)
                                          │
                                          ▼
                              слой A (сервис: невидимые символы) ──▶ готовый текст в чате
```

Другие варианты:

```
/remove-ai-marks очеловечь этот текст: <вставленный текст>
/remove-ai-marks переработай и очеловечь текст из файла C:\Users\Anon\Documents\эссе.txt
/remove-ai-marks переработай текст, но без очеловечивания: <текст>
```

Для уже готового текста (вставленного или файла) переработка идёт так: слой A, перефраз, очеловечивание по правилам, снова слой A.

Честно про результат:
- Невидимые символы и метаданные слой A убирает надёжно.
- Очеловечивание убирает стилевые признаки ИИ-текста (канцелярит, шаблонные обороты, ровный ритм), но **не доказывает**,
  что текст написан человеком, и не гарантирует обход детекторов ИИ.
- Черновик пишет та же модель, что и переписывает (Grok), так что «рерайта другой моделью» здесь нет.
- Правила очеловечивания рассчитаны на русский язык. Для других языков используется обычный перефраз.

## Очистка файлов

| Тип | Что делается | Нужно доставить |
| --- | --- | --- |
| `.txt` | слой A (+ рерайт агентом по запросу) | — |
| `.md` `.html` `.tex` | метаданные/frontmatter + слой A | — |
| `.docx` `.xlsx` `.pptx` `.odt` `.epub` | свойства документа + скрытые символы в XML | — |
| `.png` `.jpg` `.webp` `.gif` `.tiff` `.bmp` `.avif` `.heic` `.svg` | метаданные (EXIF/XMP/C2PA-чанки) | — |
| `.pdf` | метаданные; без `exiftool`+`qpdf` результат помечается как неполный | `exiftool`, `qpdf` (+ `ghostscript`) |
| видео/аудио | метаданные контейнера | `ffmpeg` |
| папка/сайт | только аудит: `py -3 service\scripts\audit_dir.py "папка" --json` | — |

Не покрывается: водяные знаки внутри самих пикселей/аудио/видео (нужны тяжёлые бэкенды CtrlRegen и др., на обычной
установке их нет), C2PA soft binding, секретные ключевые детекторы. Подробнее: `skills/remove-ai-marks/SKILL.md`.

Скрипт напрямую (без Grok), удобно для проверки:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File skills\remove-ai-marks\scripts\wm.ps1 health
powershell -NoProfile -ExecutionPolicy Bypass -File skills\remove-ai-marks\scripts\wm.ps1 inspect -Path C:\path\file.docx
powershell -NoProfile -ExecutionPolicy Bypass -File skills\remove-ai-marks\scripts\wm.ps1 clean -Path C:\path\file.docx
```

## Если что-то не работает

| Симптом | Причина и решение |
| --- | --- |
| `curl` выдаёт странное предупреждение или `Invoke-WebRequest` | В PowerShell `curl` — это алиас `Invoke-WebRequest`. Пиши **`curl.exe`**. Скилл и `wm.ps1` уже так делают |
| `service not reachable` / `Connection refused` | Сервис не запущен. Запусти в отдельном окне (см. выше) |
| Порт 8765 занят | Либо сервис уже работает (`curl.exe -s http://127.0.0.1:8765/health`), либо запусти на другом: `.\start-service.ps1 -Port 8766` и в сессии Grok `$env:WATERMARKS_SERVICE_URL = "http://127.0.0.1:8766"` |
| «running scripts is disabled on this system» | Запускай с `powershell -NoProfile -ExecutionPolicy Bypass -File ...` (так делает и скилл) |
| `grok inspect` не показывает скилл | Проверь, что есть `%USERPROFILE%\.grok\skills\remove-ai-marks\SKILL.md`; перезапусти Grok Build; нет ли второй копии в `~\.claude\skills`, `~\.cursor\skills`, `~\.agents\skills` (installer предупредит) |
| Агент пытается ходить в сервис через `web_fetch` | Не надо: в Grok Build `web_fetch` по умолчанию отключён и не пускает на loopback (`allow_local` выкл). Скилл использует `run_terminal_command` + `curl.exe`/`wm.ps1`. Напомни: «используй wm.ps1, не web_fetch» |
| `py` не найден | Поставь Python 3.11 с python.org, отметь «py launcher» |
| PDF «degraded» | Не установлены `exiftool`/`qpdf`; см. таблицу выше |
| Кракозябры в консоли | Скрипты принудительно выводят UTF-8; в старой консоли попробуй Windows Terminal |
| Рерайт на сервере: `Layer B strategy needs an LLM rewrite backend` | Это про флаг `-WithRewrite`. По умолчанию рерайт делает агент и бэкенд не нужен |
| Grok использует Git Bash вместо PowerShell | Скилл вызывает `powershell.exe` явно, поэтому работает; в Bash не бери `$env:...`, а используй `%USERPROFILE%`/полный путь |

Удаление: удали папку `%USERPROFILE%\.grok\skills\remove-ai-marks` (и клон репозитория).

## Что изменено относительно оригинала

- `skills/remove-ai-marks/SKILL.md` переписан под Grok Build: PowerShell 5.1, `curl.exe`, инструменты Grok
  (`run_terminal_command`, `read_file`, `search_replace`), чёткие сценарии «текст из чата» и «файл по пути».
- Новый `skills/remove-ai-marks/scripts/wm.ps1` — клиент сервиса (health/inspect/detect/clean, UTF-8, большие файлы).
- Новые `install.ps1`, `start-service.ps1`, `.gitattributes` (CRLF для `.ps1`).
- Сервис: добавлена опция `/clean` → `skip_layer_b` (только слой A для текста, без серверного рерайта). Остальное без изменений.
- Удалены: `.claude-plugin/`, хуки Claude (`hooks/`, `hook_written_file.py`), `install_skill.py`, `install-skill.sh`,
  Cowork-архив, Cursor-интеграция, скилл `clean-user-facing-text`, их тесты и цели Makefile.
- Оригинальный README сохранён как `docs/UPSTREAM-README.md` (справка по сервису, Docker, бэкендам).
- Добавлен режим «написать текст»: бриф, черновик, очеловечивание, линтер, слой A. Очеловечивание добавлено и в режим переработки.
- Очеловечивание: объединены ilyautov/humanizer-ru и smixs/humanizer-ru (MIT, оба). Единый RULES.md, 75 паттернов, жанры, факт-замок, один линтер (полный режим ставит `install.ps1`).

## Разработка

```powershell
py -3 -m pip install -r requirements-dev.txt
py -3 -m pytest -q
```

Лицензия: MIT, © 2026 Guillaume Meyer and contributors (см. `LICENSE`). Grok Build fork by MrProton (@no_ddos, GitHub no-ddos).
