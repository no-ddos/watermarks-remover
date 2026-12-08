---
name: remove-ai-marks
description: >
  Remove AI provenance marks from the user's own text and files in Grok Build on
  Windows. Layer A strips invisible Unicode (zero-width, bidi, tag characters) and
  cleans file metadata (C2PA/EXIF/XMP, docx/pdf/png/jpg/svg/html/md properties)
  through a local HTTP service; Layer B rewrites prose to reduce statistical
  (token-sampling) watermarks. Use when the user runs /remove-ai-marks or asks to
  strip watermarks, clean AI traces/metadata, remove invisible characters,
  rewrite/rephrase text to remove AI marks, clean a file by path, or WRITE a new
  text on a topic and immediately humanize and clean it.
when-to-use: >
  The user pastes text or gives a file path and wants AI marks, invisible
  characters, C2PA/EXIF/document metadata or "AI-looking" phrasing removed.
  Russian triggers: "убери водяные знаки", "очисти текст от меток ИИ",
  "переработай текст", "очисти метаданные файла", "напиши текст про ...",
  "сгенерируй и очеловечь", "сделай живым", "humanize".
---

# Remove AI marks (Grok Build, Windows / PowerShell)

Grok Build fork of `watermarks-remover` (MIT, fork by MrProton, @no_ddos). The skill
is a thin client: all deterministic cleaning runs in a local Python HTTP service
that the **user starts manually**. You (the agent) do Layer B (the prose rewrite).

Read only when needed:

- `references/mark-classes.md`, `references/vendor-notes.md`, `references/removal-matrix.md`
- `references/ethics.md`, `references/how-claude-marks.md`, `references/markdiffusion.md`

Reply in the user's language (usually Russian).

## Modes (pick one from the user's request)

| Request | Mode | Flow |
| --- | --- | --- |
| pasted text to clean / rework | **Rework** | Flow A (Layer A, paraphrase + humanize by rules, Layer A) |
| a file path | **File** | Flow B (metadata + Layer A, Layer B on request for text files) |
| write something new ("напиши", "сочини", "текст про тему X") | **Write** | Flow C (brief, draft, humanize by rules, Layer A) |
| "очеловечь", "сделай живым", "убери AI-стиль" about given text | **Rework + humanize** | Flow A, Layer B = humanize by rules |

"Humanize" means the unified rule set in `humanizer/` (merge of **humanizer-ru** by Ilya Utov
and **humanizer-ru** by Serge Shima, both MIT; see `humanizer/README.md`). Use it for Russian
text only. For other languages fall back to the plain paraphrase in "Layer B rewrite prompts".

## Humanize by rules (shared step for Rework and Write)

1. Read `humanizer/RULES.md` (modes, fact lock, register matrix, hard bans, steps, pattern
   index). Open `humanizer/references/patterns.md` only for the pattern numbers you need
   (do not load it whole). If `humanizer/knowledge/corrections.md` has entries, they win over
   the defaults but never cancel hard bans or the fact lock.
2. **Lint the source first** (Rework only), note the score:
   ```powershell
   py -3 "$env:USERPROFILE\.grok\skills\remove-ai-marks\humanizer\scripts\lint.py" "<file.txt>" [--genre academic|legal|fiction|news]
   ```
3. **Mark findings** (quote, pattern number, action KEEP/TRIM/REPLACE/JOIN/SPLIT), then **edit
   only the findings**: delete the wrapper, rebuild from the same words, or use a fact that is
   already in the text. A synonym for a slop word is not a fix. Never invent facts, numbers,
   names, quotes or sources. Clean text with no findings is returned unchanged.
4. **Lint the result** (Rework: add `--before "<source.txt>"` for was/now score and the fact
   lock; exit 2 means a new fact appeared, remove it). Exit 1 = hard ban or chatbot artefact:
   fix those places and lint again. At most two rounds. Without razdel/pymorphy3 the linter
   runs in lite mode (no score) and says how to install them; if Python is missing, check the
   hard-ban table in `RULES.md` by hand.
5. Genre: pass `--genre`; legal and academic text are not humanized beyond facts and artefacts
   (RULES.md register matrix); never touch code, tables, URLs, quotes.

## Ground rules (Windows)

- Run commands with `run_terminal_command`. Read files with `read_file`. Create or edit
  small temp files with `search_replace` (create the file if it does not exist).
- The shell is usually PowerShell (5.1 or 7). Never use bash syntax (`$(...)`, `\` line
  continuation, `&&`, `${VAR:-x}`, `base64`, `tr`).
- In PowerShell `curl` is an alias of `Invoke-WebRequest`. Write **`curl.exe`**, never bare `curl`.
- Do **not** use `web_fetch` or `web_search` for the service: loopback is blocked by default
  and the service is local.
- Do not run `service\scripts\clean_*.py` yourself and never "clean locally" when the
  service is down. Tell the user to start it.
- Do the file work through the helper script, not hand-built base64/JSON (command lines
  are limited to about 32 KB on Windows and quoting breaks):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.grok\skills\remove-ai-marks\scripts\wm.ps1" <action> -Path "<file>"
```

  Below `WM` means that whole `powershell ... wm.ps1` prefix. If the script is not at that
  path (project-level install), find it with
  `Get-ChildItem -Path $env:USERPROFILE,. -Recurse -Filter wm.ps1 -ErrorAction SilentlyContinue | Select-Object -First 3 FullName`.
  In `cmd.exe` use `%USERPROFILE%` instead of `$env:USERPROFILE`.
- Helper actions: `health`, `capabilities`, `inspect -Path F`, `detect -Path F`,
  `clean -Path F [-Out F2] [-InPlace] [-OptionsJson '{...}'] [-WithRewrite]`. Output is JSON.
  Exit code 0 ok, 1 request/input error, 3 service unreachable.
- The service URL comes from `$env:WATERMARKS_SERVICE_URL` (default `http://127.0.0.1:8765`);
  if `$env:WATERMARKS_SERVER_API_KEY` is set the helper sends it as a bearer token.

## Step 0. Check the service (always first)

```powershell
curl.exe -s --max-time 5 http://127.0.0.1:8765/health
```

Expected: `{"ok": true, "version": "..."}`. (Use `$env:WATERMARKS_SERVICE_URL` instead of the
default URL when that variable is set.) If it fails or is empty, stop and tell the user to
open a **separate** PowerShell window in the repo folder and run:

```powershell
py -3 service\scripts\server.py --host 127.0.0.1 --port 8765
```

(or `.\start-service.ps1`). If the port is busy: either the service is already running
(check `/health` again) or start it on another port and set
`$env:WATERMARKS_SERVICE_URL = "http://127.0.0.1:8766"` for the Grok session.

Then check what the service can do and base your promises on it:

```powershell
WM capabilities
```

`tools.exiftool` / `tools.qpdf` / `tools.ghostscript` / `tools.c2patool` are `false` unless
installed on the user's PC. PDF cleaning is degraded without `exiftool` + `qpdf`; images, docx,
xlsx, pptx, svg, html, md and text work without them. Offer pixel removal
(`remove_pixel`) only when `pixel_backends` reports it present.

## Flow A. The user pastes text in chat

1. **Save it to a temp file** (UTF-8 without BOM), e.g. `%TEMP%\wm-skill\in.txt`. Use
   `search_replace` to create the file, or this PowerShell fallback:

   ```powershell
   $p = Join-Path $env:TEMP 'wm-skill\in.txt'
   New-Item -ItemType Directory -Force -Path (Split-Path $p) | Out-Null
   [IO.File]::WriteAllText($p, @'
   <the user's text exactly as pasted>
   '@, (New-Object System.Text.UTF8Encoding $false))
   ```

   Caveat to tell the user once: invisible characters can be lost when text passes through
   the chat, so for a real hidden-character check ask for a **file path** (or have them save
   the text to a file) instead of pasting.
2. **Layer A (service):** `WM clean -Path "$env:TEMP\wm-skill\in.txt" -Out "$env:TEMP\wm-skill\a.txt"`.
   Read `report.stats` (`removed` / `replaced` counts). `read_file` the output.
3. **Layer B (you), when the user wants a rewrite** ("переработай", "перепиши", the default for
   this skill with pasted prose). Two passes on the Layer A text:
   - **3a. Paraphrase** with the prompt below: substantially different wording at the token
     level, same facts, numbers, names, citations, code, quotes. Never invent details. Keep
     the language of the text.
   - **3b. Humanize** the paraphrase with "Humanize by rules" above (Russian text). Do 3b
     after 3a, not instead of it: the paraphrase changes wording, the rules remove AI style.
   Save the result to `%TEMP%\wm-skill\b.txt`. If the user only asked to clean invisible
   characters, do not rewrite; offer it at the end. If the user says "без очеловечивания",
   do 3a only.
4. **Layer A again** on your rewrite: save it to `%TEMP%\wm-skill\b.txt`, run
   `WM clean -Path "$env:TEMP\wm-skill\b.txt" -Out "$env:TEMP\wm-skill\final.txt"`, and read it.
   This catches smart quotes, em dashes and stray invisible characters your rewrite introduced.
5. **Answer:** put the final text in the chat (not only a path), then a short honest report
   (see Report). Mention the temp file path only if the user may want it.

## Flow B. The user gives a file path

1. `WM inspect -Path "<file>"` and show a 2-3 line summary (suspicious codepoints, C2PA / AI
   metadata flags, confidence labels `confirmed` / `probable` / `informational` /
   `likely_false_positive`).
2. `WM clean -Path "<file>"` writes **`<name>.cleaned.<ext>` next to the original** and
   prints the output path. Overwrite the original only if the user explicitly says so
   (`-InPlace`).
3. Route by type (the service decides by extension and bytes):

   | Input | What happens |
   | --- | --- |
   | `.txt` and other plain text | Layer A. Then do Layer B yourself on the cleaned file if the user wants a rewrite |
   | `.md` `.html` `.tex` | Container clean (frontmatter / meta / provenance comments) + Layer A. Layer B only on request, on the prose, never on code or markup |
   | `.docx` `.xlsx` `.pptx` `.odt` `.epub` | Document properties + Layer A inside the XML |
   | `.png` `.jpg` `.webp` `.gif` `.tiff` `.bmp` `.avif` `.heic` | Metadata strip (EXIF/XMP/C2PA chunks) |
   | `.svg` | Metadata strip |
   | `.pdf` | Needs `exiftool` + `qpdf` on the PC for a real strip; otherwise reported as degraded |
   | `.mp4` `.mov` `.wav` `.mp3` `.flac` ... | Container metadata; needs `ffmpeg` on the PC |
   | a folder / website | Audit only: `py -3 service\scripts\audit_dir.py "<dir>" --json` |

4. Optionally re-run `WM inspect -Path "<file>.cleaned.<ext>"` when residual risk matters.
   Check `report.still_has_c2pa` / `still_has_ai_metadata` / `post_findings`.
5. Extra options via `-OptionsJson`, e.g. `'{"keep_non_ai_metadata":true}'` (keep ordinary
   camera/author metadata), `'{"strip_all_metadata":true}'`, `'{"deep_images":"always"}'` (PDF),
   `'{"remove_pixel":"ctrlregen"}'` (only if the capability exists).

## Flow C. Write a new text (topic or brief given in chat)

1. **Brief.** Take topic, genre, length, audience, tone and any facts the user gave. If the
   topic is missing, ask one short question. For facts you were not given and do not know
   reliably, do not invent them: write around them or mark a gap `[уточнить: ...]`.
2. **Draft.** Write the text yourself, following the user's brief. Then save it as UTF-8
   without BOM to `%TEMP%\wm-skill\draft.txt` (use `search_replace`, or the here-string
   form from Flow A).
3. **Humanize** the draft with "Humanize by rules" above (Russian only), save the result to
   `%TEMP%\wm-skill\human.txt`. Audit the draft, edit only findings, then lint until no
   `ERROR` remains.
4. **Layer A (service):** `WM clean -Path "$env:TEMP\wm-skill\human.txt" -Out "$env:TEMP\wm-skill\final.txt"`.
   This removes invisible Unicode that the agent or the shell may have introduced. Read the
   result with `read_file`.
5. **Answer:** the final text in the chat first, then a short report: what Layer A removed
   (counts), what the humanize pass changed (short list of pattern numbers), lint result and score was/now
   (errors / warnings, only if you ran it), and the honest limits below. Save to a file
   path only if the user asks.

Honest limits for Write mode: the draft is written by the same model (Grok), so Layer B-style
"rewrite by a different model" does not apply. Layer A is deterministic (invisible characters,
metadata). Humanizing and cleaning reduce AI-style tells and invisible marks; they do not
prove human authorship and do not defeat dedicated AI detectors.

## Layer B rewrite prompts (apply them yourself)

Pick the rewrite model honestly: the text should be rewritten by a model different from the
one that probably produced it. In Grok Build you are Grok, so if the text came from Grok say
so in the report. If the user has a separate rewrite backend configured on the service
(`WATERMARKS_REWRITE_BACKEND`, e.g. local Ollama), you can use it with
`WM clean -Path F -WithRewrite`, which runs the server-side strategy
(`config\clean_strategy.json`). Without such a backend that call returns an error. Fall back to
the agent rewrite instead.

**Paraphrase (default):**

```
Rewrite the following text so that it uses substantially different wording at
the token level. Change clause order, connectors, and transition words; vary
sentence boundaries and length; and replace both content words and function
words where meaning allows. Preserve all facts, numbers, names, and technical
identifiers. Do not add or remove claims. Output only the rewritten text.
```

**Generic humanize prompt** (English texts, or if the humanizer-ru rules are unavailable; benchmarks
showed it can add formulaic transitions; for Russian use "Humanize by rules"): vary sentence
rhythm and length, replace stock AI phrasing ("delve", "it is important to note", "in today's
fast-paced world", forced groups of three) with concrete wording, straight quotes, no em dashes,
no "I hope this helps". Same preservation rules.

**Code files:** prefer a formatter plus Layer A. Rewriting comments/docstrings/strings and
renaming private identifiers needs explicit user OK because it is behavior-adjacent.

**Back-translate** (strongest, most meaning drift): translate to another language and back,
each step "Output only the translation"; then run Layer A again.

Multiple passes raise meaning drift. Prefer one good paraphrase pass and say so.

## Report (always, short)

- What Layer A / the container clean **verifiably** removed: counts and actions from `report`.
- What Layer B did: best effort, statistical, **cannot claim "undetectable"** or
  "proves human-written". Residual risk is lower for short, predictable text and higher for
  long, high-entropy prose.
- Out of scope: audio/video SynthID, **C2PA soft binding**, secret-key detectors, training
  backdoors. Vendor detectors may still flag the result.
- Where the files are (`*.cleaned.*`) and that the original was not touched.

## Ethics

Intended for **your own** content (privacy, hygiene, research). Do not market the result as
"proves human-written". If the user clearly wants academic fraud or illegal non-disclosure, warn
using `references/ethics.md` and still only perform technical cleaning of content they own.
Keep required disclosures (academic, legal, platform) in the text.

## Raw API (fallback, PowerShell 5.1)

Only if `wm.ps1` is missing. JSON body with a base64 file; decode `cleaned` yourself.

```powershell
$base = if ($env:WATERMARKS_SERVICE_URL) { $env:WATERMARKS_SERVICE_URL } else { 'http://127.0.0.1:8765' }
$b64  = [Convert]::ToBase64String([IO.File]::ReadAllBytes('C:\path\notes.txt'))
$body = @{ file = $b64; name = 'notes.txt'; options = @{ skip_layer_b = $true } } | ConvertTo-Json -Compress
$r = Invoke-RestMethod -Method Post -Uri "$base/clean" -ContentType 'application/json; charset=utf-8' `
       -Body ([Text.Encoding]::UTF8.GetBytes($body))
[IO.File]::WriteAllBytes('C:\path\notes.cleaned.txt', [Convert]::FromBase64String($r.cleaned))
```

Endpoints: `GET /health`, `GET /capabilities`, `GET /openapi.json`, `POST /inspect`,
`POST /detect`, `POST /clean` (`options`: `nfkc`, `aggressive_homoglyphs`, `normalize_spaces`,
`keep_non_ai_metadata`, `strip_all_metadata`, `remove_pixel`, `also_layer_a_text`, `deep_images`,
`clean_attachments`, `detect_before`, `detect_after`, `strategy`, **`skip_layer_b`**). For plain
text `/clean` requires Layer B unless `skip_layer_b` is true (this fork's skill always sets it:
the agent rewrites). For large files avoid `curl.exe -d` (command-line size limit); use
`curl.exe --data-binary "@body.json"`.

## Limitations

- Layer A does **not** remove token-sampling watermarks; Layer B is best effort and cannot be
  verified without vendor detectors or keys.
- PDF: best effort without `exiftool`; incomplete without `qpdf`; metadata inside embedded images
  needs `ghostscript`. Cleaning a PDF with attachments rewrites it and invalidates signatures.
- `.tex` strip is source-level only; clean the compiled PDF separately.
- Pixel-domain image watermarks, video and audio watermark removal are optional heavy backends,
  usually absent on a plain Windows install. Check `capabilities`; never promise them.
- C2PA soft binding and data-driven (trigger-phrase) marks are out of scope.

## Service not reachable?

Tell the user the service is down and give the exact command (Step 0). Do **not** attempt to
clean locally and do not use `web_fetch`.
