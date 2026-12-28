# ❓ Questions and answers

[← Back to the README](../README.md)

Everything below **About the project** is also inside the app: press <kbd>H</kbd>.

- [About the project](#about-the-project)
- [Getting started](#getting-started)
- [Downloading and the queue](#downloading-and-the-queue)
- [Speed and schedule](#speed-and-schedule)
- [Folders and drives](#folders-and-drives)
- [Building an archive](#building-an-archive)
- [Phone remote](#phone-remote)
- [Checksums and safety](#checksums-and-safety)

## About the project

<details>
<summary><b>What is this for?</b></summary>

For keeping your own copies of AI models, knowledge packs and AI software, so you still have them when a page disappears or the internet is down.

</details>

<details>
<summary><b>Does it cost anything?</b></summary>

No. The program is free to download, and so is everything it fetches. You pay only for your internet connection and your drives.

</details>

<details>
<summary><b>Do I need an account?</b></summary>

No. Some makers want you to accept their terms first. Only for those models do you need a free Hugging Face account and a read token.

</details>

<details>
<summary><b>Does it run the models too?</b></summary>

It downloads and looks after them. For GGUF chat models it can also start llama.cpp with all of them in its list. Other models need a program from the Software tab, such as LM Studio, Ollama or ComfyUI.

</details>

<details>
<summary><b>Is it a virus? Windows warns me.</b></summary>

Windows warns about most scripts that come from the internet. The whole program is readable text in this repository, and you can build it yourself with one command. The installation guide shows how to unblock it.

</details>

<details>
<summary><b>Does it send anything about me anywhere?</b></summary>

No. There is no telemetry. Sites you download from see your internet address, as with any download. Phone alerts go to the service you choose, and only if you switch them on.

</details>

<details>
<summary><b>Does it work on Linux or a Mac?</b></summary>

The web page and the text menu run on Linux with PowerShell 7. The desktop window needs Windows. macOS is untested.

</details>

<details>
<summary><b>Which licence do the models have?</b></summary>

Each has its own, chosen by its maker. The list shows the name, and a copy is saved with every download. Read it before you use a model for work.

</details>

<details>
<summary><b>What do abliterated and uncensored mean?</b></summary>

These are text models changed so that they refuse less. They have their own filter, so you can find or avoid them. What you do with the answers is your responsibility.

</details>

<details>
<summary><b>Where are my settings kept?</b></summary>

In your user folder, in files whose names start with .ai-model-downloader. The installation guide lists how to remove everything.

</details>

## Getting started

<details>
<summary><b>Where do I start?</b></summary>

Tick a Core model with a green outline that fits your card, and LM Studio in the Software tab. GGUF models open in LM Studio, Ollama, KoboldCpp and llama.cpp.

</details>

<details>
<summary><b>What do Core, Extra, Small and Restricted licence mean?</b></summary>

Core is a good first choice. Small is about 6 GB or less. Restricted licence means the maker sets extra conditions; read the licence on its page.

</details>

<details>
<summary><b>What does the percentage with the thumb mean?</b></summary>

Hugging Face and GitHub have likes and stars, but no reviews and no down-votes. The community score combines likes or stars with downloads. Thumbs up is 60% or more. It shows how well liked something is, not how good its answers are. New models start low.

</details>

<details>
<summary><b>Why does it ask for administrator rights?</b></summary>

So downloads can go to protected folders. If you answer no, it still works in normal folders. A network drive letter is often invisible to administrator programs; use its full `\\server\share` name.

</details>

<details>
<summary><b>A model asks me to sign in. What now?</b></summary>

Open its page, accept the terms with your Hugging Face account, make a read token there and paste it with the Hugging Face Token button. The token is kept in memory only.

</details>

<details>
<summary><b>What does the PC detector read?</b></summary>

Press Detect GPU, CPU and RAM (G). It reads your graphics cards and their memory, your processor (cores, speed, AVX2 and AVX-512), your computer memory (size, type, speed, modules, free slots) and your drives. It runs by itself the first time. The result colours the list green, yellow or red. Everything is read on this PC and nothing is sent anywhere. If a number is wrong, press Set memory by hand.

</details>

<details>
<summary><b>What do the live meters show?</b></summary>

GPU load, temperature and power, video memory, processor load and computer memory in use, read every two seconds while the app is open. NVIDIA cards are read with the tool that comes with their driver. For AMD and Intel graphics the counters of Windows are used, which know no temperature. With several cards you see the largest one. Yellow means above 75%, red above 90%.

</details>

## Downloading and the queue

<details>
<summary><b>What happens if the power goes out or Windows restarts?</b></summary>

Nothing finished is lost. While downloads run, the program asks Windows to open it again after a restart, and it then carries on by itself. Windows shows its permission question first. Downloads you paused yourself stay paused.

</details>

<details>
<summary><b>Why does a finished download still say Joining, Checking or Moving?</b></summary>

Everything is fetched, and this PC is putting the pieces together, comparing the checksum or moving it to its folder. That does not hold up the next download: as soon as a file starts its check, the next one starts downloading. Checks take turns, one file at a time. On a hard disk joining takes minutes, so there the program normally uses curl, which has nothing to join.

</details>

<details>
<summary><b>How do I avoid downloading something twice?</b></summary>

A green tick on a card means you have it. A blue arrow means it is in the queue, an orange sign means it is half done, and a grey one means it is on a drive that is not connected or that you have another version. The box in front of a category ticks everything in it except what you have or what is waiting.

</details>

<details>
<summary><b>Is my queue still there after I close the browser or the app?</b></summary>

Yes. Closing the browser changes nothing: the downloads run on in the black window. Start Web Page again brings the page back. When you close the app itself, the whole queue is kept, with its order, pauses and folders, and carries on when you open the app again. If you had paused everything, it stays paused. You can change that in Options.

</details>

<details>
<summary><b>What if the internet drops?</b></summary>

It waits until the connection is back and carries on. It does not give up on the queue.

</details>

<details>
<summary><b>What does removing a download delete?</b></summary>

It asks you. You can take it out of the queue and keep what was fetched, or delete those files as well.

</details>

<details>
<summary><b>What are temporary files, and can I delete them?</b></summary>

The parts of downloads that are not complete yet. Press Temporary files (X) to look inside, continue or delete them. Whatever is deleted there also leaves the queue. If you delete them outside the app, it notices, takes the download out of the queue and tells you.

</details>

<details>
<summary><b>How do I change the order of the queue, or pause several at once?</b></summary>

Open the download manager (Q) and drag a waiting download by the three lines next to its name. That also works while others are downloading; those carry on. Tick several, or use Select all, paused or failed, and you can pause, resume, remove or move them together. Dragging one that is ticked moves all that are ticked.

</details>

<details>
<summary><b>Can I see the separate files of a download?</b></summary>

Yes. Press Show files under an item in the download manager, or Show all files (F) for all of them. You see the name, size and state of each file. For something that has not started yet they are looked up at its source.

</details>

<details>
<summary><b>Should I pack finished downloads?</b></summary>

It helps for original weights (the ones that are not GGUF), often by about a quarter. GGUF files and Kiwix packs are compressed already and hardly shrink, so the When it saves space setting leaves them alone. A packed model must be unpacked before use.

</details>

<details>
<summary><b>Can I download something that is not in the list?</b></summary>

Yes. Press Add by link (N) and paste the link of a model or dataset on Hugging Face, a project on GitHub, or a direct link to a file. The PC looks up what is there and you choose the files. It then joins the queue and stays in the list under Added by link.

</details>

## Speed and schedule

<details>
<summary><b>How do I download only at night?</b></summary>

Open Options (S), Schedule. Switch the timetable on and add the hours you want, or press Nights. Outside those hours downloads wait, or run slowly if you prefer that. Keep the app open. Download now anyway ignores the timetable until its next change.

</details>

<details>
<summary><b>My internet is slow for everyone while this runs. What can I do?</b></summary>

Open Options (S), Speed. The speed limit counts for all downloads together and works at once. Or switch on the network watch: it measures how quickly your router and the internet answer, slows down when that takes longer than your threshold, and speeds up again when it is calm. A threshold of 20 ms reacts early, 100 ms late.

</details>

<details>
<summary><b>How are the speeds in the queue estimated?</b></summary>

Press Estimate speeds in the download manager (V). For each waiting download it fetches a few megabytes of its largest file, measures, and throws them away. That takes a few seconds and at most about 16 MB each. The estimate is never higher than your drive or your own speed limit allows. It is one moment over one connection, so the real speed can differ, and it comes out lower while something else is downloading. After that, Fastest first puts the quickest ones on top.

</details>

<details>
<summary><b>What happens to a download that is very slow?</b></summary>

After a minute below 1 MB/s it moves to the bottom of the queue, and the next one starts. What it has is kept, and it goes on from there when its turn comes again. You can change the speed and the time, or switch this off, in Options, Speed. When three in a row are slow, the cause is your line or drive, so it stops moving things for half an hour.

</details>

<details>
<summary><b>Why is a download so slow?</b></summary>

Press Find out why it is slow in Options, Speed. It measures Hugging Face, GitHub and your drive, looks at your limits, and says which of them holds it back. The answer is saved as Speed report.txt next to the program.

</details>

<details>
<summary><b>How do I make downloads faster?</b></summary>

Press Test My Speed. Two or more downloads at once help when single files are slow. A Wi-Fi link or a slow hard drive is often the real limit.

</details>

## Folders and drives

<details>
<summary><b>Where do my downloads go?</b></summary>

You choose that each time the app opens: one folder for completed downloads, and if you like another one for unfinished files. With a separate folder, a download moves to its final place when it is complete and checked. Take away the tick at Ask me every time to stop the question; Change Folder brings it back.

</details>

<details>
<summary><b>What can I do with a right click?</b></summary>

Right click anywhere, or hold your finger there on a phone. In the list you can select everything in the open categories, deselect all and download what is selected. On an item you can also select or download just that one, take its whole category, or see its details. In the download manager you can pause, resume, remove or move what is selected: up, down, to the front or to the back.

</details>

<details>
<summary><b>Can one download go somewhere else?</b></summary>

Yes. Right click it in the download manager and choose a destination. That works while it waits, runs or is paused, and moves it if it is finished. Nothing is downloaded twice. A new folder is remembered under Drives and second copies.

</details>

<details>
<summary><b>How do I know whether it all fits on my disk?</b></summary>

Under the ticked items, and at the top of the download manager, you see for every drive how much is needed and how much is free. It turns red when there is not enough, and says how much is short. Waiting downloads that will not fit any more say so in their row. Half-finished ones count only for what is left, and what you have already does not count.

</details>

<details>
<summary><b>How do I organize my downloads into folders?</b></summary>

Press Organize into folders (B). You see the plan first: Models, Software and Knowledge, and in each the sections of this list. Press Organize to do it. Folders are only moved on their own drive, so it takes seconds and needs no extra space. What is still downloading, waiting or unfinished is never moved, and neither is anything in the folder for unfinished downloads. The same goes for a folder you added files to, unless you tick the box for it. Put everything back undoes it.

</details>

<details>
<summary><b>Do my programs still find a model after organizing?</b></summary>

What you sent to LM Studio or Ollama keeps working. If you pointed another program, a shortcut or a script at a file in the download folder, give it the new place, or press Put everything back.

</details>

<details>
<summary><b>How do I use several drives?</b></summary>

Under Archive tools, Drives and second copies, add a folder on each drive. A drive for downloads holds other items than the main folder. A drive for second copies holds the same ones again. When a drive is unplugged, the list still shows what is on it.

</details>

## Running your models

<details>
<summary><b>How do I use my models in llama.cpp?</b></summary>

Press llama.cpp (J), then Start llama.cpp. Its chat page opens in your browser with every GGUF model you have finished; choose one next to the message box. The app writes a list with the place of each model and keeps it up to date by itself, so nothing is moved or copied. Without the app open, run Send Models to llama.cpp.cmd or Start llama.cpp.cmd.

</details>

<details>
<summary><b>Why is a model not in the llama.cpp list?</b></summary>

llama.cpp opens GGUF files only. Original weights, picture and video models, add-ons, packed downloads and models with missing parts are left out. The llama.cpp screen names each one with the reason.

</details>

<details>
<summary><b>Why does llama.cpp not find my models by itself?</b></summary>

It only looks in one folder and one level below it. Your downloads are sorted deeper than that, so it needs the list that this app makes. With your own start command, add --models-preset and the path that the llama.cpp screen shows.

</details>

<details>
<summary><b>What do the marks in the second box mean?</b></summary>

The second box beside an item says what it is and what it needs. A green check mark means that the program or part is installed or downloaded. A yellow exclamation mark means that you still have to get it.

</details>

## Building an archive

<details>
<summary><b>How do I plan a big archive?</b></summary>

Press Archive tools (K) and pick a ready-made setup, or set the planner yourself. Make a plan only shows a list. Tick these in the list lets you look through it first; Download the whole plan starts it. The plan never goes over the size you give it. Without a size it uses the free room on your drives.

</details>

<details>
<summary><b>What does a health check do?</b></summary>

It reads every file again and compares it with its checksum. Damage is repaired from repair data, then from the second copy, and if you allow it by downloading the file again. A file that is fetched again leaves the damaged one next to it with .damaged behind its name.

</details>

<details>
<summary><b>Can it download by itself?</b></summary>

Only if you switch it on under Download by itself. The rules run after each list refresh while the app is open, and keep to your limits for size, month and number. What the closed-app refresh finds is handled the next time you open the app.

</details>

<details>
<summary><b>What does Disappearing show?</b></summary>

Every refresh compares each entry with its source. Gone means deleted or made private. Locked means it now asks for a sign-in, or was switched off. Changed means the model files themselves were replaced or removed; that note stays for 30 days. Moved means it has a new address and still works. The ones you have no copy of come first. A model that is already gone cannot be downloaded any more, so fetch locked and changed ones you care about soon. It cannot warn you before a maker deletes something.

</details>

<details>
<summary><b>What is the _about folder in each download?</b></summary>

Its papers: ABOUT.txt (what it is, the exact version, where every file came from), DESCRIPTION.md (its page), LICENSE.txt, SHA256SUMS.txt for checking the files years from now, and source.json. Every new download gets one, and each refresh adds it to older downloads. Save description and licence makes them again.

</details>

<details>
<summary><b>How do I update charts and packs?</b></summary>

Tick them again and press Download. NOAA charts, maps and Kiwix packs are fetched only when there is a newer version. The old file is kept with .old behind its name. For navigation, always use current official charts.

</details>

<details>
<summary><b>How do I open the knowledge packs?</b></summary>

Kiwix reader opens the .zim packs, Zeal shows programming manuals, OpenCPN shows the NOAA charts, and QGIS opens the map files.

</details>

<details>
<summary><b>How does the list stay up to date?</b></summary>

It refreshes by itself every 12 hours: it looks through every category for popular models that are not in the list yet, and fetches the trending list, likes, downloads and scores again. While the app is closed a Windows task named AI Model Downloader - refresh list does it, as you and without administrator rights. New entries are under Just added on the web page for two weeks. Choose another time or Never under Refresh by itself; Never also removes the task. Hugging Face has no written reviews, so the score comes from likes and downloads.

</details>

<details>
<summary><b>How do phone alerts work?</b></summary>

The simplest is ntfy: install its app, subscribe to a long topic name you make up, and enter that name under Alerts. Anybody who knows the name can read the messages, so choose Only numbers if that matters. Discord, Telegram and your own web address work too. On Windows your topic, token or address is kept encrypted for your account.

</details>

## Phone remote

<details>
<summary><b>How do I control the downloads from my phone?</b></summary>

Press Phone remote (W) and switch it on. It uses Tailscale, a free private network between your own devices: install it on the PC and on the phone, and sign in with the same account. Then point the camera of the phone at the code on the PC. On an iPhone, tap Share and Add to Home Screen, and open it from there from then on. The phone shows the same page and can do what the PC page can. It works from anywhere, as long as the PC is awake and this program is open.

</details>

<details>
<summary><b>Is the phone remote safe?</b></summary>

The page is not put on the internet. Tailscale encrypts everything between your devices. A request gets in only when it comes from your own Tailscale account and from a phone that was paired with a code shown on the PC. The code works once, for ten minutes and five tries. A paired phone can do everything the page can, so remove it on the PC when you lose it. Phones cannot let in other phones.

</details>

<details>
<summary><b>How do notifications on my phone work?</b></summary>

Open the remote from the Home Screen of the phone, go to Tools, Phone remote, and switch notifications on. You then get one when a download needs an answer, and for the other things you ticked under Archive tools, Alerts. Tap it to answer. While a question waits, the next download starts after ten minutes; you can change that in Options. The text is encrypted for your phone, so Apple or Google cannot read it.

</details>

<details>
<summary><b>Why can my phone not reach the PC?</b></summary>

Check that Tailscale is switched on on the phone, that the PC is awake and that this program is open. After Windows restarts, it asks for permission on the PC before the program opens again; nobody can answer that from the phone. If the PC falls asleep when nothing is downloading, tick Keep this PC awake in Options, Phone remote.

</details>

## Checksums and safety

<details>
<summary><b>How do I verify a file after a download?</b></summary>

Press Verify a file (M). Pick the downloaded file, or any other file on this PC. The checksums its publisher lists appear; pick one, or paste one from a website. Press Verify this file and compare: yours and the listed one are shown one above the other, with a clear match or no match.

</details>

<details>
<summary><b>What does a matching checksum prove?</b></summary>

That your file is exactly the one its publisher lists: complete, not damaged and not swapped on the way to you. It does not prove that the publisher is honest. SHA-256 is the strong one. MD5 is fine for finding damage, but somebody skilled can make a different file with the same MD5, so trust SHA-256 when both are listed. Hugging Face and GitHub list SHA-256 only, Kiwix lists both, the map servers list MD5, the NOAA server gives an MD5 for the Coast Pilots, and OpenStax and the NOAA chart packs have none.

</details>

<details>
<summary><b>How does the proxy option work?</b></summary>

Enter the address of a proxy you have, from a paid service or your own server, as http://address:port or socks5://address:port. Sites then see that address instead of yours. If the proxy stops, downloads wait; they never switch to your own connection. A proxy is usually slower. It does not make you anonymous: whoever runs the proxy sees which sites you use, a Hugging Face token still shows who you are, and pages opened in your browser do not go through it. A VPN covers the whole PC and needs no setting here. Its password is not saved, so after a restart you enter it again.

</details>

<details>
<summary><b>Can other people reach the web page?</b></summary>

No. It answers only this PC, and only the browser tab that was opened with the right key. With the phone remote on, your own paired phones get in as well, and nobody else.

</details>

<details>
<summary><b>Can I turn the animations off?</b></summary>

Yes. On the web page press Motion at the top. The choice is remembered. They also start switched off if Windows is set to show no animation effects. The streaks behind the list run faster when your downloads do.

</details>

## Your question is not here?

Open an issue in this repository. Say what you did, what you expected and what happened, and copy the last lines of the status log (<kbd>L</kbd>). Leave out tokens and passwords.
