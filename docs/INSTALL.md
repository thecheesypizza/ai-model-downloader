# 📦 Installation

[← Back to the README](../README.md)

## What you need

| | |
|---|---|
| **System** | Windows 10 or 11. The web page also runs on Linux. |
| **PowerShell** | Version 7.2 or newer. The Windows PowerShell 5.1 that comes with Windows is too old. |
| **Disk space** | About 2 MB for the program. For models, as much as you can spare. |
| **Graphics card** | None needed to download. It matters only when you run a model. |

## Windows, step by step

**1. Install PowerShell 7**

```powershell
winget install --id Microsoft.PowerShell --source winget
```

No `winget`? Follow [Microsoft's guide](https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-windows).

**2. Download this project**

Press the green **Code** button, then **Download ZIP**. Before unpacking, right-click the ZIP, choose **Properties**, tick **Unblock** and press OK. That avoids a Windows warning for every file.

Unpack it to a normal folder such as `C:\Tools\AI-Model-Downloader`. Do not run it from inside the ZIP.

**3. Start it**

- **Start Downloader.cmd** opens the desktop window.
- **Start Web Page.cmd** opens your browser. Keep the black window open: it does the downloading.

Windows asks for administrator rights. That lets downloads go to protected folders. If you answer no, it still works in normal folders.

**4. First five minutes**

1. Choose your download folder when it asks.
2. Press **Detect GPU, CPU and RAM**. The list turns green, yellow and red for your PC.
3. Press **Test my speed** once. It keeps the fastest engine.
4. Tick something small first, for example from **Small**, and press **Download selected**.
5. Press <kbd>Q</kbd> for the download manager.

The first time you use HuggingFaceModelDownloader or aria2, the program offers to download it from its own project page. curl is already part of Windows.

## Linux

Install PowerShell 7 ([Microsoft's guide](https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-linux)), then:

```bash
pwsh -File ./Get-AIModels.ps1 -Web        # web page
pwsh -File ./Get-AIModels.ps1 -Console    # text menu
```

The desktop window needs Windows. macOS should behave like Linux, but nobody has tested it.

## Phone remote

Control the downloads from your phone. You need [Tailscale](https://tailscale.com/download), a private network between your own devices; its Personal plan is free.

1. **On the PC,** install Tailscale and sign in.
2. **On the phone,** install the Tailscale app, sign in with the **same account** and switch it on.
3. In the downloader, press **Phone remote** (<kbd>W</kbd>), then **Switch on**. The first time, Tailscale may ask you to allow HTTPS: open the link it gives you and say yes.
4. Point the camera of the phone at the code on the PC and open the link.
5. **iPhone:** tap **Share**, then **Add to Home Screen**, and open it from there from now on.
6. For notifications, open **Tools**, **Phone remote** on the phone and press **Switch on notifications**.

Good to know:

- The PC has to be awake, with the downloader open. **Options**, **Phone remote** has a box that keeps it awake.
- After Windows restarts, somebody has to answer its permission question at the PC before the downloader opens again.
- HTTPS puts the Tailscale name of your PC (such as `my-pc.tail1234.ts.net`) in a public list of certificates. The page itself stays private.
- To lock a phone out, press **Remove** next to it on the PC. To lock everything, press **Switch off**.

## Start options

| Option | What it does |
|---|---|
| `-Web` | Web page instead of the window |
| `-Console` | Text menu |
| `-Root D:\AI-Models` | Download folder. It is remembered. |
| `-Port 9000` | First port to try for the web page (normally 8765) |
| `-NoAdmin` | Do not ask for administrator rights |

Example: `pwsh -ExecutionPolicy Bypass -File .\Get-AIModels.ps1 -Web -NoAdmin`

## Updating

Close the app, then replace the program files with the new ones, or run `git pull`. Your queue, settings and downloads are stored elsewhere and stay as they are.

## Removing it

1. In the app, open **Options** and set the list refresh to **Never**. That removes its Windows task, *AI Model Downloader - refresh list*.
2. Delete the program folder.
3. In your user folder, delete everything whose name starts with `.ai-model-downloader`. Those are the settings, the queue and the download engines.

Your downloaded models are not touched.

## When something does not work

| What you see | What to do |
|---|---|
| *PowerShell 7 is needed* | Do step 1, then open the file again. |
| *Windows protected your PC* | The files came from the internet. Unblock the ZIP as in step 2, or choose **More info**, then **Run anyway**. |
| *The page is missing* | `AI-Model-List.html` must be in the same folder as `Get-AIModels.ps1`. |
| The browser shows *not running* | The black window was closed. Open **Start Web Page.cmd** again. |
| A network drive is missing | Programs with administrator rights often cannot see drive letters. Use `\\server\share`, or start with `-NoAdmin`. |
| Error 401 or 403 | The maker wants you to accept terms. Do that on the model's page, then paste a read token with the **Hugging Face token** button. |
| Downloads are slow | **Options**, **Speed**, **Find out why it is slow**. |

More answers are in the [FAQ](FAQ.md).
