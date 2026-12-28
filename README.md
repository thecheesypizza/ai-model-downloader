<p align="center"><img src="docs/images/banner.svg" alt="AI Model Downloader: your own offline archive of AI, on your own drives" width="100%"></p>

<p align="center">
  <img alt="PowerShell 7.2 or newer" src="https://img.shields.io/badge/PowerShell-7.2%2B-4c8dff?style=for-the-badge&logo=powershell&logoColor=white">
  <img alt="Windows 10 and 11" src="https://img.shields.io/badge/Windows-10%20%7C%2011-263244?style=for-the-badge">
  <img alt="1,279 entries" src="https://img.shields.io/badge/entries-1%2C279-17673f?style=for-the-badge">
  <img alt="223 tests" src="https://img.shields.io/badge/tests-223-17673f?style=for-the-badge">
  <img alt="No telemetry" src="https://img.shields.io/badge/telemetry-none-263244?style=for-the-badge">
</p>

<p align="center">
  <b><a href="docs/INSTALL.md">📦 Install</a></b> &nbsp;·&nbsp;
  <b><a href="docs/FAQ.md">❓ Questions</a></b> &nbsp;·&nbsp;
  <b><a href="docs/BUILD.md">🔧 Build</a></b> &nbsp;·&nbsp;
  <b><a href="#%EF%B8%8F-keyboard">⌨️ Shortcuts</a></b>
</p>

Models get deleted, locked behind sign-ins, or quietly replaced. This program helps you keep your own copy.

Tick what you want, press **Download selected**, and walk away. It queues, pauses, resumes, checks files against the checksums their makers publish, and carries on after a crash, a power cut or a lost connection.

<p align="center"><img src="docs/images/demo.gif" alt="Ticking three models, opening the download manager, estimating speeds, sorting the queue by size and opening the separate files of a model" width="800"></p>

<sub>The pictures show the web page with example data: an imaginary PC with a 24 GB graphics card.</sub>

## 🚀 Start in two minutes

1. Install PowerShell 7. Open a terminal and paste:

   ```powershell
   winget install --id Microsoft.PowerShell --source winget
   ```

2. Get this repository: green **Code** button, **Download ZIP**, then unpack it. Or:

   ```powershell
   git clone https://github.com/thecheesypizza/ai-model-downloader
   ```

3. Double-click one of these:

   | File | What you get |
   |---|---|
   | **Start Downloader.cmd** | A desktop window |
   | **Start Web Page.cmd** | The same in your browser, only reachable from your own PC |
   | **Send Models to llama.cpp.cmd** | Every finished GGUF model shows up in your llama.cpp. Run it on any day |
   | **Start llama.cpp.cmd** | The same, and it opens the llama.cpp chat page |

4. Choose a folder on a big drive, tick something, press **Download selected**.

Stuck? The [installation guide](docs/INSTALL.md) covers Windows warnings, Linux, updating and removing it.

## 📚 What is in the list

```mermaid
%%{init: {'theme':'base','themeVariables':{'pie1':'#4c8dff','pie2':'#4ade80','pie3':'#ffc83d','pieStrokeColor':'#3a4660','pieOuterStrokeColor':'#3a4660','pieOpacity':'0.9','pieTitleTextColor':'#7f8aa0','pieLegendTextColor':'#7f8aa0','pieSectionTextColor':'#151a23'}}}%%
pie showData
    title 1,279 entries
    "Models" : 985
    "Software" : 164
    "Knowledge packs" : 130
```

| | |
|---|---|
| 💬 **Language and code** | Chat, reasoning, coding, roleplay, translation, from 1 GB to 1 TB |
| 🎨 **Images, video, 3D** | Generators, editors, ControlNets, upscalers, avatars, world models |
| 🎙️ **Speech and music** | Speech to text, voices, music, OCR, embeddings, search |
| 🔬 **Science** | Biology, chemistry, maths, medicine, weather, satellite, robotics |
| 🔓 **Uncensored text models** | Abliterated and uncensored language models, under their own filter |
| 🌍 **Knowledge for offline use** | Wikipedia and other Kiwix packs, textbooks, maps, NOAA charts, manuals, field guides |
| 🧰 **Software** | Chat apps, runners, image tools, MCP servers, drivers, offline installers |

The list refreshes itself every 12 hours with what is new and popular. You can switch that off.

## ✨ What it can do

### Downloading that does not give up

- **One queue** for everything. Pause one, pause all, or pause everything except what is running.
- **Resumes** after a crash, a restart or a dropped connection. The queue survives closing the app.
- **Three engines:** [HuggingFaceModelDownloader](https://github.com/bodaay/HuggingFaceModelDownloader), aria2 and curl. A speed test picks the fastest for you.
- **Slow downloads make room.** Below 1 MB/s for a minute, an item moves to the end of the queue and the next one starts.
- **Timetable.** Download only at night, or slower during the day.
- **Speed limit and network watch**, so the rest of the house can still make video calls.

### A download manager that answers questions

<img align="right" src="docs/images/manager.png" alt="Download manager with one running download, estimated speeds, and the separate files of a waiting model" width="400">

- **How fast will it be?** *Estimate speeds* tests a few megabytes of everything that waits.
- **What goes first?** Sort by size or by estimated speed.
- **What is in it?** Open any item to see its separate files.
- **Will it fit?** Needed and free space, for every drive.
- **Why is it slow?** One button measures the source, your line and your drive, and tells you which one it is.
- **Tidy folders.** *Organize into folders* sorts your downloads into Models, Software and Knowledge, with the sections of the list. You see the plan first, and one button puts it all back.
- **Temporary files.** Look into the folder for unfinished downloads, continue or delete what is in it. The queue always matches what is really there.
- **Where does it go?** Right-click an item to send it to another folder or drive, even while it runs.

<br clear="right">

### 📱 A remote for your phone

<p align="center"><img src="docs/images/phone.png" alt="The phone remote: the running download, the list with two ticked models, and a pasted link with a choice of files" width="760"></p>

See and control everything from your phone, at home or away: pause, reorder, search the list, add downloads, change settings.

- **Get a notification** when a download needs an answer, and answer it there by ticking what you want.
- **Paste a link** from Hugging Face or GitHub, or to a file, and choose what to fetch.
- **Private.** It runs over [Tailscale](https://tailscale.com), your own encrypted network. Nothing is put on the internet, and every phone is paired with a code from the PC.

It is off until you switch it on: press **Phone remote** (<kbd>W</kbd>). [How to set it up](docs/INSTALL.md#phone-remote)

### An archive that lasts

- **Checksums** for every file that has one, plus a verify tool for any file on your PC (SHA-256, MD5 and more).
- **Health checks** that read everything again and repair damage from repair data or a second copy.
- **Papers with every download:** what it is, the exact version, its licence and where each file came from.
- **Disappearing filter:** shows what was deleted, locked, changed or moved at its source.
- **Several drives,** second copies, and a list that remembers what is on an unplugged disk.
- **Archive planner:** give it a size and a style, and it proposes what to keep.

### It knows your PC

Every model is marked **green** (runs well), **yellow** (slower) or **red** (too big), from your real graphics card, memory and free space.

<p align="center"><img src="docs/images/list-dark.png" alt="The list in the dark theme, cards coloured by how well they run" width="49%"> <img src="docs/images/list-light.png" alt="The same list in the light theme" width="49%"></p>

### It tells you what things are

Point at any item. One box shows its numbers, a second one says in plain words **what it is**, what the version means (GGUF, Q4, abliterated) and **what it needs**, with a ✓ for what you have and a yellow **!** for what is missing.

### Your models in llama.cpp

llama.cpp only looks one folder deep, so it does not find a sorted archive. Press **llama.cpp** (<kbd>J</kbd>): the app gives it a list of every GGUF model you have finished, starts it and opens its chat page. Nothing is moved or copied, the list follows your downloads, and only your own PC can reach it.

## 🧭 How it works

```mermaid
flowchart LR
    W["🖥️ Desktop window"] --> Q
    B["🌐 Web page<br>127.0.0.1 only"] --> Q
    P["📱 Your phone"] -->|Tailscale| B
    T["⌨️ Text menu"] --> E
    Q["Queue<br>saved at every change"] --> E{"Engine"}
    E --> H["HuggingFace-<br>ModelDownloader"]
    E --> A["aria2"]
    E --> C["curl"]
    H & A & C --> V["Check size<br>and checksum"]
    V --> D[("Your drives")]
    D --> K["Second copies, repair data,<br>health checks"]
```

One PowerShell script holds the engine, the window, the web server and the text menu. The web page is one HTML file with the list inside. There is no installer, no database and no account.

## ⌨️ Keyboard

The same keys work in the window and on the web page. Press <kbd>?</kbd> in the app to see them.

<details>
<summary><b>Show all shortcuts</b></summary>

| Key | What it does |
|---|---|
| <kbd>D</kbd> | Download the ticked items (adds them to the queue) |
| <kbd>P</kbd> | Pause or continue all downloads |
| <kbd>O</kbd> | Pause or continue everything except what is running now |
| <kbd>V</kbd> | Estimate the speed of everything that waits, or stop that test |
| <kbd>Z</kbd> | Sort the queue by size: smallest first, then largest first |
| <kbd>F</kbd> | Show or hide the separate files of everything in the queue |
| <kbd>R</kbd> | Resume everything unfinished |
| <kbd>Q</kbd> | Open or close the download manager |
| <kbd>S</kbd> | Options: timetable, speed, folders and all other settings |
| <kbd>T</kbd> | Refresh the trending list |
| <kbd>1</kbd> <kbd>2</kbd> <kbd>3</kbd> <kbd>4</kbd> | Models, Trending, Knowledge, Software |
| <kbd>/</kbd> or <kbd>Ctrl</kbd>+<kbd>F</kbd> | Search (on a Mac: / or Cmd+K) |
| <kbd>A</kbd> | Tick everything that is showing, except what you have already |
| <kbd>C</kbd> | Clear all ticks |
| <kbd>G</kbd> | Read my graphics card, processor, memory and drives |
| <kbd>M</kbd> | Verify a file against an MD5 / SHA checksum |
| <kbd>K</kbd> | Archive tools: planner, drives, health, rules, trials, alerts |
| <kbd>B</kbd> | Organize my downloads into folders like the list |
| <kbd>X</kbd> | Temporary files: look inside, delete, or continue |
| <kbd>J</kbd> | llama.cpp: give it all your models, and start it |
| <kbd>N</kbd> | Add a download by its link |
| <kbd>W</kbd> | Phone remote: control the downloads from your phone |
| <kbd>E</kbd> | Open or close all categories |
| <kbd>L</kbd> | Show or hide the status log |
| <kbd>I</kbd> | Dark or light theme |
| <kbd>?</kbd> or <kbd>F1</kbd> | This list |
| <kbd>H</kbd> | Instructions and questions |
| <kbd>Esc</kbd> | Close a pop-up, or empty the search box |

</details>

## 🔒 Privacy and safety

- **No telemetry, no account.** It talks to the sites you download from, and to a few services you switch on yourself, such as phone alerts.
- **The web page answers only your own PC,** and only the tab that was opened with the right key. With the phone remote on, phones that you paired get in too, through your own Tailscale account. A paired phone can do everything the page can, so remove it on the PC if you lose it.
- **Your Hugging Face token stays in memory.** It is never written to disk. A proxy password is not saved either.
- **Everything that acts by itself starts switched off,** apart from the list refresh, slow-download handling, and carrying on with your own queue.
- **It asks for administrator rights** when it starts on Windows. You can say no, or start it with `-NoAdmin`.
- **A matching checksum** proves that a file is the one its publisher lists. It does not prove that the publisher is honest.

## ⚠️ Good to know

- **Sizes add up.** Single models reach 1 TB. Check the free space line before you tick a whole category.
- **Each model has its own licence,** made by its maker. The list shows it; reading and following it is up to you.
- **Uncensored models** answer things others refuse. You are responsible for what you do with them.
- **Nautical charts and field manuals** here are for archiving and study. For navigation, use current official charts.
- **Platforms:** built for Windows and used there. The web page and engine are also tested on Linux. macOS is untested.

## 🛠️ Change it

The source is in [`src/`](src), and one command builds it:

```powershell
.\build.ps1 -Test
```

The [build guide](docs/BUILD.md) explains the parts and how to add a model of your own.

## 🙏 Thanks

- [HuggingFaceModelDownloader](https://github.com/bodaay/HuggingFaceModelDownloader), [aria2](https://github.com/aria2/aria2) and [curl](https://curl.se) do the heavy lifting. They are downloaded from their own projects when needed and are not part of this repository.
- The window layout was inspired by [ChrisTitusTech/winutil](https://github.com/ChrisTitusTech/winutil).
- Everyone who publishes open models, books, maps and tools.

## 📄 Licence

No licence has been chosen yet, so the usual copyright rules apply to this code: you can read and fork it on GitHub, and other uses need permission. The models, packs and programs in the list belong to their makers and have their own licences. This project is not affiliated with any of them.
