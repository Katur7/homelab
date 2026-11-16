---
name: add-recipe
description: Add a recipe (from text, URL, or photo) to recipes.pippinn.me (Flatnotes) in Icelandic markdown format.
allowed-tools: Read, run_command, WebFetch
---

# /add-recipe — Add Recipe to `recipes.pippinn.me`

Add recipes directly to Flatnotes (`services/flatnotes/`) without searching the repository.

## Target Details
- **URL:** `https://recipes.pippinn.me`
- **Service:** Flatnotes (`services/flatnotes/`, `FLATNOTES_AUTH_TYPE=none`)
- **API:** `POST https://recipes.pippinn.me/api/notes` with JSON `{"title": "<Title>", "content": "<Markdown>"}`
- **Data Directory:** `/home/grimur/homelab/services/flatnotes/data/` (gitignored)

## Formatting Convention
Match existing recipes in `/home/grimur/homelab/services/flatnotes/data/`:
- Keep the recipe title clean (e.g. `Skinkupasta ala Johan`). Do not duplicate `# Title` inside the markdown body since Flatnotes renders the note title from `title`.
- Use Icelandic headings and a markdown table for ingredients when practical:
  ```markdown
  ## Hráefni

  | Magn | Hráefni |
  | --- | --- |
  | ... | ... |

  ## Leiðbeiningar

  1. ...

  #uppskriftir #elda
  ```
- Tag with `#uppskriftir` plus `#elda` (cooking) or `#baka` (baking). Check existing tags via `curl -sk https://recipes.pippinn.me/api/tags` if unsure.
- If attaching an image, upload via `POST /api/attachments` or place in `/home/grimur/homelab/services/flatnotes/data/attachments/` and embed as `![filename](attachments/filename)`.

## Execution Steps
1. Transcribe or extract the title, ingredients, steps, and optional source link/image.
2. Create the note via Flatnotes API (`POST /api/notes`) so the Whoosh search index under `.flatnotes/` updates immediately.
   - Example with Python `urllib` (`ssl` unverified if using local self-signed/LAN cert) or `curl -sk`.
   - If the Flatnotes container is down, fall back to writing `/home/grimur/homelab/services/flatnotes/data/<Title>.md` directly.
3. Verify creation:
   - `curl -sk "https://recipes.pippinn.me/api/search?term=<Title>"`
   - Return the direct link `https://recipes.pippinn.me/note/<URL-encoded Title>`.
