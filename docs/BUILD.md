# 🔧 Building and changing it

[← Back to the README](../README.md)

You only need this if you want to change the program. To use it, see [Installation](INSTALL.md).

## Build

```powershell
.\build.ps1          # build
.\build.ps1 -Test    # build and run the tests
```

You need PowerShell 7.2 or newer. For the tests you also need Pester 5:

```powershell
Install-Module Pester -Scope CurrentUser -Force
```

There is nothing to compile, and the build does not use the internet.

```mermaid
flowchart LR
    S["src/*.ps1"] -->|joined| P["Get-AIModels.ps1"]
    P -->|list, shortcuts, FAQ| H["AI-Model-List.html"]
    G["src/page.html"] --> H
```

The two built files are in the repository, so people can run it without building. **Edit `src/`, never the built files,** and commit both.

## What is where

| File | What it holds |
|---|---|
| `src/app.ps1` | The model table, engines, queue, window, web server and text menu. The other parts are inserted at its `#EXTRA#` line. |
| `src/extra.ps1` | Archive tools: planner, drives, second copies, health checks, rules, alerts |
| `src/net.ps1` | Speed limit, timetable, network watch, slow downloads |
| `src/peek.ps1` | Speed estimates, sorting, separate files |
| `src/folders.ps1` | Download folders and destinations |
| `src/tree.ps1` | The folder tree: sections, plan, organizing and putting back |
| `src/treewin.ps1` | The same in the window |
| `src/queue.ps1` | Order of the queue, and actions for several downloads at once |
| `src/groupwin.ps1` | Ticking and dragging in the window |
| `src/menuwin.ps1` | Right click anywhere in the window |
| `src/arcwin.ps1`, `foldwin.ps1`, `optwin.ps1` | Windows for the archive tools, folders and options |
| `src/remote.ps1`, `remotewin.ps1` | Phone remote: Tailscale, pairing, notifications, QR code, adding by link, and their windows |
| `src/page.html` | The whole web page: markup, styles and script |
| `Get-AIModels.Tests.ps1` | The tests. Nothing is downloaded from the internet. |

## Add a model

The list is a plain table near the top of `src/app.ps1`:

```text
# No | Set | Name | GB | Use | License | Source | Files (blank = whole repo, ! = skip) | Warning
7   |Core |gpt-oss-20b GGUF   |12.1 |Chat, reasoning |Apache-2.0 |ggml-org/gpt-oss-20b-GGUF |gpt-oss-20b-MXFP4.gguf
```

Use a free number below 5000. The program uses the numbers above that for trending and newly found models.

| Source | Meaning |
|---|---|
| `owner/name` | A model on Hugging Face |
| `data:owner/name` | A dataset on Hugging Face |
| `gh:owner/name` | A release on GitHub |
| `file:https://…` | One direct download |
| `dir:https://…/` | The newest matching file in a web folder |
| `zim:…` | The newest Kiwix pack of that name |
| `web:https://…` | A page that is only opened |

Then run `.\build.ps1 -Test`.

## How the parts talk

- **Every download has its own worker,** a separate PowerShell runspace that loads the script with `-Engine`. It shares progress through one synchronised table.
- **The window and the web page are thin.** Both call the same functions, so a new feature should reach both.
- **The queue is a file** in your user folder, written at every change. That is how it survives a crash.
- **The web server listens on 127.0.0.1 only.** Every request needs the key from the address of the page.
- **The phone remote uses the same server and page.** `tailscale serve` hands requests from your own network to it. `Get-WebCaller` decides whether a request comes from this PC or from a phone, and `Find-Phone` checks the key of that phone.
- **Notifications are Web Push** (RFC 8291 and 8292), made with what .NET has built in.
- **Speed limits** go through a small local gate that all engines use, so one limit counts for everything together.

## Before you send a change

1. `.\build.ps1 -Test` passes.
2. You tried it in the window and on the web page.
3. The questions and shortcuts in `src/app.ps1` still tell the truth. The app shows them, so they are part of the program.
