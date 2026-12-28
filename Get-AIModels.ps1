#Requires -Version 7.2
<#
  AI MODEL ARCHIVE DOWNLOADER

  Window:    Start Downloader.cmd      or  pwsh -ExecutionPolicy Bypass -File .\Get-AIModels.ps1
  Web page:  Start Web Page.cmd        or  the same with  -Web      (only reachable from this PC, and from your own phone if you switch that on)
  Menu:      the same with  -Console   (any system). Type a number from the table below and press Enter.
  Admin:     on Windows the script asks for administrator rights when it starts. -NoAdmin skips that.
  Pause:     press P. Every download can also be paused on its own in the download manager (Q).
  Resume:    press R. This works after closing the script too. After a crash or a restart it carries on by itself.
  Engines:   HuggingFaceModelDownloader (default), aria2 or curl. The first two are offered
             for download the first time they are needed; curl is built into Windows.
  Tests:     Invoke-Pester .\Get-AIModels.Tests.ps1

  Window layout inspired by ChrisTitusTech/winutil (MIT licence).

  The table is plain text. You can add, remove or edit rows.
  GB is the approximate download size. "Set": Core, Extra, Small, or Lic (restricted licence).
#>
[CmdletBinding()]
param(
    [string]$Root,      # download folder (remembered between runs)
    [switch]$Console,   # text menu instead of the window
    [switch]$Web,       # web page instead of the window
    [switch]$NoAdmin,   # do not ask for administrator rights
    [switch]$Recover,   # started by Windows after a restart, to carry on with the downloads
    [switch]$Elevated,  # set by the script itself when it restarts as administrator
    [int]$Port = 8765,  # first port to try for the web page
    [switch]$Refresh,   # only refresh the list and end (what the Windows task runs)
    [switch]$Engine     # load the functions only (used by the window's background worker)
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# What happens while it starts and closes: in the black window, and in Startup log.txt next to the program. Not in the background workers.
$StartLog = Join-Path (Split-Path -Parent $PSCommandPath) 'Startup log.txt'
function Write-Start([string]$Text) {
    if ($Engine -or $Refresh) { return }
    Write-Host "$(Get-Date -Format 'HH:mm:ss')  $Text" -ForegroundColor DarkGray
    try { [IO.File]::AppendAllText($StartLog, "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss.f')  $PID$(if ($Elevated) { ' admin' })  $Text`r`n") } catch { Write-Verbose 'No startup log.' }
}
if (-not $Engine -and -not $Refresh) {
    try { if ([IO.File]::Exists($StartLog) -and [IO.FileInfo]::new($StartLog).Length -gt 200KB) { [IO.File]::Delete($StartLog) } } catch { Write-Verbose 'Startup log kept.' }
    Write-Start "Starting. Windows needed $([math]::Round(([DateTime]::Now - [System.Diagnostics.Process]::GetCurrentProcess().StartTime).TotalSeconds, 1)) seconds to load the program."
}

# ============================================================ MODEL TABLE ============================================================
# No | Set | Name | GB | Use | License | Source | Files (blank = whole repo, ! = skip) | Warning
# Source: owner/name on Hugging Face, data:owner/name for a dataset there, gh:owner/name on GitHub, web: a page,
#         file: a direct download, dir: the newest matching file of a folder on a web server, zim: the newest pack of that name on download.kiwix.org, osx:books for OpenStax
$ModelTable = @'
# --- Chat, writing, reasoning, code ---
1   |Core |Qwen4-35B-A3B GGUF Q4              |37.1 |Chat, code, vision     |Apache-2.0 |unsloth/Qwen4-35B-A3B-GGUF |UD-Q4_K_XL/*;mmproj-F16.gguf
2   |Core |Qwen4-35B-A3B original             |113  |Chat, code, vision     |Apache-2.0 |Qwen/Qwen4-35B-A3B |
3   |Core |Qwen3.8-27B GGUF Q4                |17.5 |Chat, code, vision     |Apache-2.0 |unsloth/Qwen3.8-27B-GGUF |Qwen3.8-27B-UD-Q4_K_M.gguf;mmproj-F16.gguf
4   |Extra|Qwen3.8-27B original               |55.6 |Chat, code, vision     |Apache-2.0 |Qwen/Qwen3.8-27B |
5   |Core |Gemma 4 31B GGUF Q4                |20.0 |Chat, writing, vision  |Apache-2.0 |unsloth/gemma-4-31B-it-GGUF |gemma-4-31B-it-UD-Q4_K_XL.gguf;mmproj-F16.gguf
6   |Extra|Gemma 4 31B original               |62.6 |Chat, writing, vision  |Apache-2.0 |google/gemma-4-31B-it |
7   |Core |gpt-oss-20b GGUF                   |12.1 |Chat, reasoning        |Apache-2.0 |ggml-org/gpt-oss-20b-GGUF |gpt-oss-20b-MXFP4.gguf
8   |Extra|gpt-oss-20b original               |13.8 |Chat, reasoning        |Apache-2.0 |openai/gpt-oss-20b |!original/*;!metal/*
9   |Core |gpt-oss-120b GGUF                  |63.4 |Reasoning, code        |Apache-2.0 |ggml-org/gpt-oss-120b-GGUF |gpt-oss-120b-MXFP4.gguf
10  |Extra|gpt-oss-120b original              |65.0 |Reasoning, code        |Apache-2.0 |openai/gpt-oss-120b |!original/*;!metal/*
11  |Extra|Mistral Small 4 119B GGUF Q4       |75.1 |Chat, code, vision     |Apache-2.0 |unsloth/Mistral-Small-4-119B-2603-GGUF |UD-Q4_K_XL/*;mmproj-F16.gguf
12  |Extra|Mistral Small 4 119B original      |121  |Chat, code, vision     |Apache-2.0 |mistralai/Mistral-Small-4-119B-2603 |!consolidated*
13  |Core |GLM-5.3-Flash GGUF IQ3             |121.5|Code, agents           |MIT        |unsloth/GLM-5.3-Flash-GGUF |UD-IQ3_XXS/*;mmproj-F16.gguf
14  |Extra|GLM-5.3-Flash GGUF Q4              |200.8|Code, agents           |MIT        |unsloth/GLM-5.3-Flash-GGUF |UD-Q4_K_XL/*;mmproj-F16.gguf
15  |Core |GLM-5.3-Flash original             |331  |Code, agents           |MIT        |zai-org/GLM-5.3-Flash |
16  |Extra|DeepSeek V4 Flash 0731 GGUF Q4     |155.1|Code, reasoning        |MIT        |unsloth/DeepSeek-V4-Flash-0731-GGUF |UD-Q4_K_XL/*
17  |Extra|DeepSeek V4 Flash 0731 original    |168  |Code, reasoning        |MIT        |deepseek-ai/DeepSeek-V4-Flash-0731 |
135 |Core |Qwen3.6 35B-A3B (Q4 GGUF)         |23   |Chat, code, vision    |Apache-2.0|unsloth/Qwen3.6-35B-A3B-GGUF |Qwen3.6-35B-A3B-UD-Q4_K_M.gguf;mmproj-F16.gguf
136 |Extra|Qwen3.6 35B-A3B (original)        |72   |Chat, code, vision    |Apache-2.0|Qwen/Qwen3.6-35B-A3B |
137 |Extra|Qwen3.6 27B (original)            |56   |Chat, code, vision    |Apache-2.0|Qwen/Qwen3.6-27B |
138 |Extra|Gemma 4 26B A4B (original)        |52   |Chat, writing, vision |Apache-2.0|google/gemma-4-26B-A4B-it |
139 |Core |Gemma 4 12B (Q4 GGUF)             |7.3  |Chat, writing, vision |Apache-2.0|unsloth/gemma-4-12b-it-GGUF |gemma-4-12b-it-Q4_K_M.gguf;mmproj-F16.gguf
140 |Extra|Ornith 1.5 122B (Q4 GGUF)         |80   |Chat, reasoning       |MIT       |unsloth/Ornith-1.5-122B-GGUF |UD-Q4_K_XL/*
141 |Extra|Ornith 1.5 35B-A3B (Q4 GGUF)      |22   |Chat, reasoning       |MIT       |ornith-ai/Ornith-1.5-35B-A3B-GGUF |Ornith-1.5-35B-Q4_K_M.gguf
142 |Extra|Phi-4 14B                         |29   |Chat, reasoning       |MIT       |microsoft/phi-4 |
143 |Extra|Olmo 3 7B Instruct (open data)    |15   |Chat, open training data|Apache-2.0|allenai/Olmo-3-7B-Instruct |
144 |Extra|Olmo 3 7B Think (open data)       |15   |Reasoning, open data  |Apache-2.0|allenai/Olmo-3-7B-Think |
291 |Extra|DeepSeek V4.1 Flash 1017 IQ3 GGUF |395  |Code, reasoning (huge)|MIT       |unsloth/DeepSeek-V4.1-Flash-1017-GGUF |UD-IQ3_XXS/*
292 |Extra|Qwen3.5 397B-A17B original (fp8)  |406  |Chat, code (huge)     |Apache-2.0|Qwen/Qwen3.5-397B-A17B-FP8 |
293 |Extra|Qwen3.5 397B-A17B Q4 GGUF         |244  |Chat, code (huge)     |Apache-2.0|unsloth/Qwen3.5-397B-A17B-GGUF |Q4_K_M/*
294 |Extra|Step 3.7 Flash original           |403  |Chat, reasoning (huge)|Apache-2.0|stepfun-ai/Step-3.7-Flash |
295 |Extra|Step 3.7 Flash Q4 GGUF            |122  |Chat, reasoning       |Apache-2.0|unsloth/Step-3.7-Flash-GGUF |UD-Q4_K_M/*
296 |Extra|Hy4 Flash original                |441  |Chat, reasoning (huge)|Tencent Hy|tencent/Hy4-flash |
297 |Extra|Command A Plus bf16               |438  |Chat, tools (huge)    |Apache-2.0|CohereLabs/command-a-plus-05-2026-bf16 |
298 |Core |Qwen3 4B Instruct 2507            |8.1  |Chat, small and quick |Apache-2.0|Qwen/Qwen3-4B-Instruct-2507 |
299 |Extra|Qwen3 8B                          |16   |Chat, popular         |Apache-2.0|Qwen/Qwen3-8B |
300 |Extra|Qwen3 14B                         |30   |Chat, popular         |Apache-2.0|Qwen/Qwen3-14B |
301 |Extra|Qwen3 32B                         |66   |Chat, popular         |Apache-2.0|Qwen/Qwen3-32B |
# --- Images and video ---
18  |Core |Qwen-Image 2512 ComfyUI            |30.1 |Image creation         |Apache-2.0 |Comfy-Org/Qwen-Image |*/qwen_image_2512_fp8_e4m3fn.safetensors;*/qwen_2.5_vl_7b_fp8_scaled.safetensors;*/qwen_image_vae.safetensors
19  |Core |Qwen-Image 2512 original           |57.7 |Image creation         |Apache-2.0 |Qwen/Qwen-Image-2512 |
20  |Core |Qwen-Image-Edit 2511 ComfyUI       |20.5 |Image editing          |Apache-2.0 |Comfy-Org/Qwen-Image-Edit |*/qwen_image_edit_2511_fp8mixed.safetensors
21  |Extra|Qwen-Image-Edit 2511 original      |57.8 |Image editing          |Apache-2.0 |Qwen/Qwen-Image-Edit-2511 |
22  |Core |Z-Image-Turbo ComfyUI              |20.6 |Image creation         |Apache-2.0 |Comfy-Org/Z-Image-Turbo |*/z_image_turbo_bf16.safetensors;*/qwen_3_4b.safetensors;*/ae.safetensors
23  |Extra|Z-Image-Turbo original             |33.0 |Image creation         |Apache-2.0 |Tongyi-MAI/Z-Image-Turbo |
24  |Extra|FLUX.2 klein 4B ComfyUI            |16.1 |Image creation         |Apache-2.0 |Comfy-Org/Flux-2-Klein-4B |*/flux-2-klein-4b.safetensors;*/qwen_3_4b.safetensors;*/flux2-vae.safetensors
25  |Extra|FLUX.2 klein 4B original           |24.0 |Image creation         |Apache-2.0 |black-forest-labs/FLUX.2-klein-4B |
26  |Extra|MOSS-Image SFT original            |27.4 |Image creation         |Apache-2.0 |OpenMOSS-Team/MOSS-Image-SFT |
27  |Core |Wan 2.2 14B video ComfyUI          |57.5 |Video creation         |Apache-2.0 |Comfy-Org/Wan-2.2 |*/wan2.2_t2v_*_noise_14B_fp8_scaled.safetensors;*/wan2.2_i2v_*_noise_14B_fp8_scaled.safetensors;*/wan_2.1_vae.safetensors
28  |Core |Wan 2.2 5B video ComfyUI           |11.4 |Video creation         |Apache-2.0 |Comfy-Org/Wan-2.2 |*/wan2.2_ti2v_5B_fp16.safetensors;*/wan2.2_vae.safetensors
29  |Core |Wan text encoder ComfyUI           |6.7  |Video (needed by Wan)  |Apache-2.0 |Comfy-Org/Wan-2.1 |*/umt5_xxl_fp8_e4m3fn_scaled.safetensors
30  |Core |Wan 2.2 text-to-video original     |126  |Video creation         |Apache-2.0 |Wan-AI/Wan2.2-T2V-A14B |
31  |Core |Wan 2.2 image-to-video original    |126  |Video creation         |Apache-2.0 |Wan-AI/Wan2.2-I2V-A14B |
32  |Extra|Wan 2.2 TI2V 5B original           |34.0 |Video creation         |Apache-2.0 |Wan-AI/Wan2.2-TI2V-5B |
145 |Core |Qwen-Image-Edit 2511 (Q4 GGUF)    |13   |Image editing         |Apache-2.0|unsloth/Qwen-Image-Edit-2511-GGUF |qwen-image-edit-2511-Q4_K_M.gguf
146 |Extra|Qwen-Image 2.1 Turbo (Q4 GGUF)    |4.2  |Fast image creation   |See page  |unsloth/Qwen-Image-2.1-Turbo-GGUF |*Q4_K_M.gguf
147 |Extra|FLUX.2 klein 4B (fp8)             |4.1  |Image creation        |Apache-2.0|black-forest-labs/FLUX.2-klein-4b-fp8 |
148 |Extra|FLUX.2 klein base 4B              |16   |Image creation, tuning|Apache-2.0|black-forest-labs/FLUX.2-klein-base-4B |flux-2-klein-base-4b.safetensors;vae/*;text_encoder/*
149 |Extra|Wan 2.2 TI2V 5B (Q4 GGUF)         |3.4  |Video, small          |Apache-2.0|unsloth/Wan2.2-TI2V-5B-GGUF |Wan2.2-TI2V-5B-Q4_K_M.gguf
150 |Extra|HiDream O1 (fp8, ComfyUI)         |8.1  |Image creation        |MIT       |Comfy-Org/HiDream-O1-Image |checkpoints/hidream_o1_image_fp8_scaled.safetensors
151 |Extra|Lumina-Image 2 (ComfyUI)          |11   |Image creation        |Apache-2.0|Comfy-Org/Lumina-Image-2 |all_in_one/lumina_2.safetensors
152 |Extra|Mochi 1 preview (fp8, ComfyUI)    |16   |Video creation        |Apache-2.0|Comfy-Org/Mochi-Preview |all_in_one/mochi_preview_fp8_scaled.safetensors
153 |Extra|Juggernaut XL v9                  |7.1  |Photoreal images (SDXL)|OpenRAIL-M|RunDiffusion/Juggernaut-XL-v9 |Juggernaut-XL_v9_RunDiffusionPhoto_v2.safetensors
154 |Extra|LTX 2.5 distilled (Q4 GGUF)       |14   |Video creation        |See page  |unsloth/LTX-2.5-GGUF |distilled/*Q4_K_M*
302 |Extra|Krea 2 Raw                        |36   |Image creation, tuning|See page  |krea/Krea-2-Raw |raw.safetensors;text_encoder/*;vae/*;*.json;tokenizer/*|gated
303 |Extra|LTX 2.5 Diffusers                 |136  |Video with sound      |See page  |Lightricks/LTX-2.5-Diffusers |!transformer_full/*|gated
# --- OCR, speech, search ---
33  |Core |GLM-OCR                            |2.7  |OCR                    |MIT        |zai-org/GLM-OCR |
34  |Core |PaddleOCR-VL 1.8                   |1.9  |OCR                    |Apache-2.0 |PaddlePaddle/PaddleOCR-VL-1.8 |
35  |Extra|DeepSeek-OCR-2                     |6.8  |OCR                    |Apache-2.0 |deepseek-ai/DeepSeek-OCR-2 |
36  |Core |Whisper large v3                   |3.1  |Speech to text         |Apache-2.0 |openai/whisper-large-v3 |model.safetensors;*.json;merges.txt;!*fp32*;!pytorch_model*
37  |Core |Whisper large v3 turbo             |1.6  |Speech to text         |MIT        |openai/whisper-large-v3-turbo |
38  |Extra|Qwen3-ASR 1.7B                     |4.7  |Speech to text         |Apache-2.0 |Qwen/Qwen3-ASR-1.7B |
39  |Extra|Cohere Transcribe 2.0              |4.3  |Speech to text         |Apache-2.0 |CohereLabs/cohere-transcribe-2.0 |
40  |Core |Kokoro 82M                         |0.4  |Text to speech         |Apache-2.0 |hexgrad/Kokoro-82M |
41  |Core |Qwen3-TTS 1.7B CustomVoice         |4.5  |Text to speech         |Apache-2.0 |Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice |
42  |Extra|VoxCPM2                            |5.0  |Text to speech         |Apache-2.0 |openbmb/VoxCPM2 |
43  |Extra|Chatterbox                         |14.0 |Voice cloning          |MIT        |ResembleAI/chatterbox |
44  |Extra|Qwen3 Embedding 8B                 |15.1 |Document search        |Apache-2.0 |Qwen/Qwen3-Embedding-8B |
45  |Extra|Qwen3 Reranker 8B                  |16.3 |Document search        |Apache-2.0 |Qwen/Qwen3-Reranker-8B |
155 |Core |Chandra OCR 2                     |11   |OCR, documents        |OpenRAIL  |datalab-to/chandra-ocr-2 |
156 |Core |DeepSeek-OCR                      |6.7  |OCR, documents        |MIT       |deepseek-ai/DeepSeek-OCR |
157 |Extra|MiniCPM-OCR 1.0                   |2.6  |OCR, documents        |Apache-2.0|openbmb/MiniCPM-OCR-1.0 |
158 |Extra|Unlimited-OCR 2                   |6.7  |OCR, long documents   |MIT       |baidu/Unlimited-OCR-2 |!assets/*;!wheel/*
159 |Extra|Nemotron Parse 2.0                |3.6  |Document parsing      |openmdw-1.1|nvidia/NVIDIA-Nemotron-Parse-2.0 |
160 |Core |Voxtral Mini 4B Realtime          |18   |Speech to text        |Apache-2.0|mistralai/Voxtral-Mini-4B-Realtime-2602 |
161 |Extra|VibeVoice-ASR                     |17   |Speech to text        |MIT       |microsoft/VibeVoice-ASR |
162 |Extra|Parakeet TDT 0.6B v3              |5.0  |Speech to text        |CC-BY-4.0 |nvidia/parakeet-tdt-0.6b-v3 |!*.gguf
163 |Extra|Distil-Whisper large v3           |1.5  |Fast speech to text   |MIT       |distil-whisper/distil-large-v3 |!onnx/*;!*.msgpack;!model.fp32.safetensors
164 |Extra|Granite Speech 4.1 2B             |4.2  |Speech to text        |Apache-2.0|ibm-granite/granite-speech-4.1-2b-plus |
# --- Abliterated ---
46  |Core |Qwen4-35B abliterated GGUF Q4      |37.1 |Abliterated            |Apache-2.0 |huihui-ai/Huihui-Qwen4-35B-A3B-abliterated-GGUF |unsloth/UD-Q4_K_XL/*;unsloth/mmproj-BF16.gguf
47  |Extra|Qwen4-35B abliterated original     |113  |Abliterated            |Apache-2.0 |huihui-ai/Huihui-Qwen4-35B-A3B-abliterated |!abliterated-patch-all/*
48  |Core |Qwen3.8-27B abliterated GGUF Q4    |17.7 |Abliterated            |Apache-2.0 |huihui-ai/Huihui-Qwen3.8-27B-abliterated-GGUF |Huihui-Qwen3.8-27B-abliterated-Q4_K.gguf;mmproj-model-bf16.gguf
49  |Extra|Qwen3.8-27B abliterated original   |55.6 |Abliterated            |Apache-2.0 |huihui-ai/Huihui-Qwen3.8-27B-abliterated |
50  |Core |Gemma 4 31B Heretic GGUF Q4        |19.9 |Abliterated            |Apache-2.0 |mradermacher/gemma-4-31B-it-ARA-heretic-GGUF |gemma-4-31B-it-ARA-heretic.Q4_K_M.gguf;gemma-4-31B-it-ARA-heretic.mmproj-f16.gguf
51  |Extra|gpt-oss-20b abliterated v2         |13.8 |Abliterated            |Apache-2.0 |huihui-ai/Huihui-gpt-oss-20b-mxfp4-abliterated-v2 |GGUF/*
52  |Extra|gpt-oss-120b abliterated           |63.4 |Abliterated            |Apache-2.0 |mradermacher/gpt-oss-120b-abliterated-GGUF |gpt-oss-120b-abliterated.MXFP4_MOE.gguf
53  |Core |GLM-5.3-Flash abliterated IQ3      |121.6|Abliterated            |MIT        |huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF |UD-IQ3_XXS/*;mmproj-model-bf16.gguf
54  |Extra|DeepSeek V4 Flash abliterated      |164.6|Abliterated            |MIT        |huihui-ai/Huihui-DeepSeek-V4-Flash-0731-abliterated-GGUF |DeepSeek-V4-Flash-Q4_K-0731.gguf
55  |Extra|Qwen3-Coder-Next Heretic Q4        |49.8 |Abliterated, coding    |Apache-2.0 |llmfan46/Qwen3-Coder-Next-Uncensored-Heretic-GGUF |Qwen3-Coder-Next-Uncensored-Heretic-Q4_K_M.gguf
56  |Extra|Gemma 4 26B Heretic Q4             |18.0 |Abliterated            |Apache-2.0 |llmfan46/gemma-4-26B-A4B-it-ultra-uncensored-heretic-GGUF |*-Q4_K_M.gguf;gemma-4-26B-A4B-it-mmproj-BF16.gguf
57  |Extra|Gemma 4 12B Heretic Q4             |7.6  |Abliterated            |Apache-2.0 |culturerevolt/gemma-4-12b-heretic-abliterated-GGUF |gemma-4-12b-heretic-Q4_K_M.gguf;gemma-4-12b-heretic-mmproj-f16.gguf
58  |Extra|Gemma 4 E4B Heretic Q4             |6.3  |Abliterated            |Apache-2.0 |llmfan46/gemma-4-E4B-it-ultra-uncensored-heretic-GGUF |*-Q4_K_M.gguf;gemma-4-E4B-it-mmproj-BF16.gguf
59  |Core |Qwen3.5-9B abliterated Q4          |6.5  |Abliterated            |Apache-2.0 |mradermacher/Huihui-Qwen3.5-9B-abliterated-GGUF |Huihui-Qwen3.5-9B-abliterated.Q4_K_M.gguf;Huihui-Qwen3.5-9B-abliterated.mmproj-f16.gguf
60  |Extra|Qwen3.5-4B abliterated Q4          |3.4  |Abliterated            |Apache-2.0 |mradermacher/Huihui-Qwen3.5-4B-abliterated-GGUF |Huihui-Qwen3.5-4B-abliterated.Q4_K_M.gguf;Huihui-Qwen3.5-4B-abliterated.mmproj-f16.gguf
61  |Extra|Inkling-2-Mini abliterated Q4      |17.2 |Abliterated            |Apache-2.0 |huihui-ai/Huihui-Inkling-2-Mini-abliterated-GGUF |unsloth/Inkling-2-Mini-UD-Q4_K_M.gguf;unsloth/mmproj-BF16.gguf
165 |Extra|Qwen4 35B-A3B Uncensored (Q4)     |39   |Uncensored chat       |Apache-2.0|AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF |*AD-Q4_K_M-0000*.gguf
166 |Extra|Qwen4 35B-A3B abliterated (Q4)    |35   |Abliterated chat      |Apache-2.0|SC117/Qwen4-35B-A3B-abliterated-UD-GGUF |UD-Q4_K_M/*
167 |Extra|Qwen4 35B-A3B Heretic (Q4)        |36   |Heretic chat          |Apache-2.0|synthetic0x/Qwen4-35B-A3B-Heretic-GGUF |Qwen4-35B-A3B-Heretic-Q4_K_M.gguf
168 |Extra|Qwen3.8 27B Heretic (Q4)          |17   |Heretic chat          |Apache-2.0|0bserverx/Qwen3.8-27B-Heretic-Abliterated-Uncensored-GGUF |Qwen3.8-27B-Heretic-Q4_K_M.gguf
169 |Extra|Qwen3.8 27B Uncensored (Q4)       |17   |Uncensored chat       |Apache-2.0|JonathanColetti/Qwen3.8-27B-Uncensored-GGUF |Qwen3.8-27B-Uncensored-Q4_K_M.gguf
170 |Extra|Inkling-2-Mini Uncensored (IQ4)   |15   |Uncensored chat       |Apache-2.0|AtomicChat/Inkling-2-Mini-Uncensored-GGUF |Inkling-2-Mini-Uncensored-AD-IQ4_XS.gguf
171 |Extra|Ornith 1.5 9B uncensored (Q4)     |5.6  |Uncensored chat       |Apache-2.0|mradermacher/Ornith-1.5-9B-uncensored-GGUF |Ornith-1.5-9B-uncensored.Q4_K_M.gguf
172 |Extra|LFM2.5 24B-A2B Uncensored (Q4)    |15   |Uncensored chat       |See page  |AtomicChat/LFM2.5-24B-A2B-Uncensored-GGUF |LFM2.5-24B-A2B-Uncensored-AD-Q4_K_M.gguf
173 |Extra|Qwen3.8 Flash-Next abliterated v2 |94   |Abliterated chat      |See page  |huihui-ai/Huihui-Qwen3.8-Flash-Next-abliterated-v2-GGUF |unsloth-UD-IQ4_XS/*
174 |Extra|Qwen3.8 27B HauhauCS Aggressive   |16   |Uncensored chat       |Apache-2.0|HauhauCS/Qwen3.8-27B-Uncensored-HauhauCS-Aggressive-MTP-GGUF |Qwen3.8-27B-Uncensored-HauhauCS-Aggressive-IQ4_XS.gguf
# --- Coding, reverse engineering, game creation ---
62  |Core |Qwen3-Coder-Next GGUF Q4           |48.5 |Coding                 |Apache-2.0 |unsloth/Qwen3-Coder-Next-GGUF |Qwen3-Coder-Next-Q4_K_M.gguf
63  |Extra|Qwen3-Coder-Next original          |159.4|Coding                 |Apache-2.0 |Qwen/Qwen3-Coder-Next |
64  |Core |Qwen3-Coder-30B GGUF Q4            |18.6 |Coding                 |Apache-2.0 |unsloth/Qwen3-Coder-30B-A3B-Instruct-GGUF |Qwen3-Coder-30B-A3B-Instruct-Q4_K_M.gguf
65  |Extra|Qwen3-Coder-30B original           |61.1 |Coding                 |Apache-2.0 |Qwen/Qwen3-Coder-30B-A3B-Instruct |
66  |Core |Devstral Small 2 GGUF Q4           |15.2 |Coding                 |Apache-2.0 |unsloth/Devstral-Small-2-24B-Instruct-2512-GGUF |Devstral-Small-2-24B-Instruct-2512-Q4_K_M.gguf;mmproj-BF16.gguf
67  |Extra|Devstral Small 2 original          |25.8 |Coding                 |Apache-2.0 |mistralai/Devstral-Small-2-24B-Instruct-2512 |!consolidated*
68  |Extra|Tiel-Coder 35B GGUF Q4             |21.8 |Coding                 |MIT        |peculiar-ragdoll/Tiel-Coder-35B-A3B-GGUF |Tiel-Coder-35B-A3B-UD-Q4_K_S.gguf;mmproj-BF16.gguf
69  |Core |LLM4Decompile 9B GGUF Q8           |9.4  |Reverse engineering    |MIT        |mradermacher/llm4decompile-9b-v2-GGUF |llm4decompile-9b-v2.Q8_0.gguf
70  |Extra|LLM4Decompile 9B original          |17.7 |Reverse engineering    |MIT        |LLM4Binary/llm4decompile-9b-v2 |
71  |Extra|Qwen3.5-4B 3D Coder                |5.2  |Game: 3D code          |Apache-2.0 |ccore/Qwen3.5-4B-3D-Coder |*-Q8_0.gguf;mmproj-*
72  |Core |TRELLIS image-to-3D                |3.3  |Game: 3D models        |MIT        |microsoft/TRELLIS-image-large |
73  |Extra|TRELLIS text-to-3D                 |4.2  |Game: 3D models        |MIT        |microsoft/TRELLIS-text-xlarge |
74  |Extra|UniRig auto-rigging                |5.8  |Game: rigging          |MIT        |VAST-AI/UniRig |skeleton/articulation-xl_quantization_256/*;skin/articulation-xl/*
75  |Core |ACE-Step 1.5 ComfyUI               |10.0 |Game: music            |MIT        |Comfy-Org/ACE-Step-1.5 |checkpoints/ace_step_1.5_turbo_aio.safetensors
76  |Core |MOSS-SoundEffect 2.0               |11.2 |Game: sound effects    |Apache-2.0 |OpenMOSS-Team/MOSS-SoundEffect-v2.0 |
77  |Extra|Pixel art LoRA for Z-Image         |0.2  |Game: pixel art        |Apache-2.0 |tarn59/pixel_art_style_lora_z_image_turbo |
78  |Core |Inkling-2-Mini GGUF Q4             |17.2 |Chat, code, vision     |Apache-2.0 |unsloth/Inkling-2-Mini-GGUF |Inkling-2-Mini-UD-Q4_K_M.gguf;mmproj-BF16.gguf
79  |Extra|Inkling-2-Mini original            |20.2 |Chat, code, vision     |Apache-2.0 |thinkingmachines/Inkling-2-Mini |
80  |Core |Gemma 4 26B A4B GGUF Q4            |18.1 |Chat, writing, vision  |Apache-2.0 |unsloth/gemma-4-26B-A4B-it-GGUF |gemma-4-26B-A4B-it-UD-Q4_K_M.gguf;mmproj-BF16.gguf
81  |Extra|Unlimited-OCR                      |13.4 |OCR                    |MIT        |baidu/Unlimited-OCR |
175 |Core |KAT-Coder V2.5 Dev                |69   |Coding agents         |Apache-2.0|Kwaipilot/KAT-Coder-V2.5-Dev |
176 |Extra|Cyber-Tiel-Coder 35B-A3B (Q4)     |23   |Coding, security      |MIT       |peculiar-ragdoll/Cyber-Tiel-Coder-35B-A3B-GGUF-MTP |Cyber-Tiel-Coder-35B-A3B-MTP-UD-Q4_K_M.gguf
177 |Extra|Seed-Coder 8B Instruct            |17   |Coding                |MIT       |ByteDance-Seed/Seed-Coder-8B-Instruct |
178 |Extra|Foundation-Sec 8B                 |16   |Security, reverse engineering|Apache-2.0|fdtn-ai/Foundation-Sec-8B |
179 |Extra|Foundation-Sec 8B Reasoning       |16   |Security, reverse engineering|See page  |fdtn-ai/Foundation-Sec-8B-Reasoning |
180 |Extra|Inkling-2-Mini 3D Coder (Q4)      |17   |Game and 3D code      |Apache-2.0|ccore/Inkling-2-Mini-3D-Coder |gguf/*Q4_K_M*
181 |Extra|Qwen3-Coder-Next (fp8)            |80   |Coding agents         |Apache-2.0|Qwen/Qwen3-Coder-Next-FP8 |
182 |Extra|Devstral Small 2507               |47   |Coding agents         |Apache-2.0|mistralai/Devstral-Small-2507 |!consolidated*
# --- Small but optimized ---
82  |Small|Qwen3.5-9B small GGUF Q4           |6.6  |Chat, code, vision     |Apache-2.0 |unsloth/Qwen3.5-9B-GGUF |Qwen3.5-9B-Q4_K_M.gguf;mmproj-BF16.gguf
83  |Small|Qwen3.5-4B small GGUF Q4           |3.4  |Chat, vision           |Apache-2.0 |unsloth/Qwen3.5-4B-GGUF |Qwen3.5-4B-Q4_K_M.gguf;mmproj-BF16.gguf
84  |Small|Qwen3.5-2B GGUF Q4                 |2.0  |Light chat             |Apache-2.0 |unsloth/Qwen3.5-2B-GGUF |Qwen3.5-2B-Q4_K_M.gguf;mmproj-BF16.gguf
85  |Small|Qwen3.5-0.8B GGUF Q8               |1.0  |Very light tasks       |Apache-2.0 |unsloth/Qwen3.5-0.8B-GGUF |Qwen3.5-0.8B-Q8_0.gguf;mmproj-BF16.gguf
86  |Small|Gemma 4 12B QAT GGUF               |7.2  |Chat, vision, audio    |Apache-2.0 |google/gemma-4-12B-it-qat-q4_0-gguf |*.gguf
87  |Small|Gemma 4 E4B QAT GGUF               |6.2  |Chat, vision, audio    |Apache-2.0 |google/gemma-4-E4B-it-qat-q4_0-gguf |*.gguf
88  |Small|Gemma 4 E2B QAT GGUF               |4.3  |Chat, vision, audio    |Apache-2.0 |google/gemma-4-E2B-it-qat-q4_0-gguf |*.gguf
89  |Small|Ternary Bonsai 2.5 27B             |8.3  |Agents, code           |Apache-2.0 |prism-ml/Ternary-Bonsai-2.5-27B-GGUF |*-Q2_0.gguf;*mmproj-Q8_0.gguf
90  |Small|Z-Image-Turbo GGUF Q4              |3.9  |Image creation         |Apache-2.0 |unsloth/Z-Image-Turbo-GGUF |z-image-turbo-Q4_K_M.gguf
91  |Small|FLUX.2 klein 4B GGUF Q4            |2.6  |Image creation         |Apache-2.0 |unsloth/FLUX.2-klein-4B-GGUF |flux-2-klein-4b-Q4_K_M.gguf
92  |Small|Granite Docling v2                 |5.4  |Documents to text      |Apache-2.0 |ibm-granite/granite-docling-v2-2b |
93  |Small|BGE-M3                             |2.3  |Document search        |MIT        |BAAI/bge-m3 |!onnx/*
94  |Small|BGE Reranker v2 M3                 |2.3  |Document search        |Apache-2.0 |BAAI/bge-reranker-v2-m3 |
95  |Small|all-MiniLM-L6-v2                   |0.1  |Document search        |Apache-2.0 |sentence-transformers/all-MiniLM-L6-v2 |model.safetensors;*.json;vocab.txt;!openvino/*
183 |Small|MiniCPM5 2B (Q4 GGUF)             |1.6  |Small chat            |Apache-2.0|openbmb/MiniCPM5-2B-GGUF |MiniCPM5-2B-Q4_K_M.gguf
184 |Small|MiniCPM5 1B                       |2.2  |Tiny chat             |Apache-2.0|openbmb/MiniCPM5-1B |
185 |Small|LFM3 1.7B (Q4 GGUF)               |1.1  |Small chat            |See page  |LiquidAI/LFM3-1.7B-GGUF |LFM3-1.7B-Q4_K_M.gguf
186 |Small|LFM2.5 1.2B Instruct (Q4 GGUF)    |0.7  |Small chat            |See page  |LiquidAI/LFM2.5-1.2B-Instruct-GGUF |LFM2.5-1.2B-Instruct-Q4_K_M.gguf
187 |Small|Nemotron 3.5 Bolt E4B (Q4 GGUF)   |5.1  |Small chat            |See page  |unsloth/NVIDIA-Nemotron-3.5-Bolt-E4B-GGUF |NVIDIA-Nemotron-3.5-Bolt-E4B-UD-Q4_K_XL.gguf
188 |Small|Granite 4.1 3B                    |6.8  |Small chat, tools     |Apache-2.0|ibm-granite/granite-4.1-3b |
189 |Small|SmolLM3 3B                        |6.2  |Small chat            |Apache-2.0|HuggingFaceTB/SmolLM3-3B |
190 |Small|SmolVLM2 500M Video               |2.0  |Tiny vision           |Apache-2.0|HuggingFaceTB/SmolVLM2-500M-Video-Instruct |!onnx/*
191 |Small|moondream2                        |3.9  |Tiny vision           |Apache-2.0|vikhyatk/moondream2 |
192 |Small|Phi-4-mini Instruct               |7.7  |Small chat            |MIT       |microsoft/Phi-4-mini-instruct |
# --- Restricted licences (personal use; read the licence) ---
96  |Lic  |FLUX.1-dev GGUF Q8                 |12.7 |Images                 |Non-commercial          |city96/FLUX.1-dev-gguf |flux1-dev-Q8_0.gguf
97  |Lic  |FLUX.1-dev original                |57.9 |Images                 |Non-commercial          |black-forest-labs/FLUX.1-dev | |gated
98  |Lic  |FLUX 3 Image Klein ComfyUI         |11.0 |Images, editing        |FLUX Kommunity          |black-forest-labs/flux-3-image-klein-comfy |diffusion_models/flux3-image-klein-int8-convrot.safetensors;text_encoders/qwen3vl_4b_int8_convrot.safetensors;vae/* |gated
99  |Lic  |FLUX 3 Image Klein original        |43.4 |Images, editing        |FLUX Kommunity          |black-forest-labs/flux-3-image-klein | |gated
100 |Lic  |Stable Diffusion XL base 1.0       |6.9  |Images                 |OpenRAIL++              |stabilityai/stable-diffusion-xl-base-1.0 |sd_xl_base_1.0.safetensors
101 |Lic  |Qwen-Image-2.1 ComfyUI             |17.4 |Images, editing        |Research only           |Comfy-Org/Qwen-Image-2.1 |diffusion_models/qwen_image_2.1_int8_convrot.safetensors;text_encoders/qwen3vl_8b_int8_convrot.safetensors;vae/qwen_image_2.1_vae_bf16.safetensors
102 |Lic  |Qwen-Image-2.1 original            |33.2 |Images, editing        |Research only           |Qwen/Qwen-Image-2.1 |
103 |Lic  |LTX-2.5 video                      |200.9|Video with sound       |LTX Community           |Lightricks/LTX-2.5 | |gated
104 |Lic  |MiniMax-H3 ComfyUI                 |53.9 |Video with sound       |MiniMax (NOT for US/EU) |Comfy-Org/MiniMax-H3 |diffusion_models/minimax_h3_fl2va_pruned_int8_convrot.safetensors;text_encoders/qwen3vl_32b_minimax_h3_int8_convrot.safetensors;vae/minimax_h3_video_vae_fp16.safetensors;vae/minimax_h3_audio_vae_fp32.safetensors |region
105 |Lic  |MiniMax-H3 original                |289.2|Video with sound       |MiniMax (NOT for US/EU) |MiniMaxAI/MiniMax-H3 |model_index.json;FL2VA/*;Ref2VA/* |region
106 |Lic  |Llama 3.1 8B GGUF Q4               |4.9  |Chat                   |Llama 3.1               |bartowski/Meta-Llama-3.1-8B-Instruct-GGUF |Meta-Llama-3.1-8B-Instruct-Q4_K_M.gguf
107 |Lic  |Llama 3.1 8B original              |16.1 |Chat                   |Llama 3.1               |meta-llama/Llama-3.1-8B-Instruct |!original/* |gated
108 |Lic  |Qwen3.8-Flash-Next GGUF Q4         |112.2|Chat, code, vision     |Qwen Community          |unsloth/Qwen3.8-Flash-Next-GGUF |UD-Q4_K_XL/*;mmproj-F16.gguf
109 |Lic  |Qwen3.8-Flash-Next original        |360.9|Chat, code, vision     |Qwen Community          |Qwen/Qwen3.8-Flash-Next |
110 |Lic  |LLM4Decompile 22B GGUF Q4          |13.3 |Reverse engineering    |MIT tag, empty file     |mradermacher/llm4decompile-22b-v2-GGUF |llm4decompile-22b-v2.Q4_K_M.gguf
111 |Lic  |LLM4Decompile 22B original         |44.7 |Reverse engineering    |MIT tag, empty file     |LLM4Binary/llm4decompile-22b-v2 |
112 |Lic  |SAM 3                              |6.9  |Image/video cut-outs   |SAM (Meta)              |facebook/sam3 | |gated
113 |Lic  |TRELLIS.2 4B                       |16.3 |Image to 3D            |MIT + add-ons           |microsoft/TRELLIS.2-4B |
114 |Lic  |DINOv3 ViT-L (TRELLIS.2 add-on)    |1.2  |Image to 3D            |DINOv3 (Meta)           |facebook/dinov3-vitl16-pretrain-lvd1689m | |gated
115 |Lic  |RMBG-2.0 (TRELLIS.2 add-on)        |0.9  |Background removal     |Non-commercial          |briaai/RMBG-2.0 |model.safetensors;*.json;*.py |gated
116 |Lic  |Hunyuan3D 2.1                      |15.0 |Image to 3D            |Tencent (NOT for EU/UK) |tencent/Hunyuan3D-2.1 |
117 |Lic  |XTTS-v2                            |2.1  |Voice                  |Non-commercial          |coqui/XTTS-v2 |
118 |Lic  |pyannote community-1               |0.03 |Who spoke when         |CC BY 4.0               |pyannote/speaker-diarization-community-1 | |gated
193 |Lic  |Krea 2 turbo (fp8, ComfyUI)       |19   |Image creation        |See page  |Comfy-Org/Krea-2 |diffusion_models/krea2_turbo_fp8_scaled.safetensors;text_encoders/qwen3vl_4b_fp8_scaled.safetensors;vae/qwen_image_vae.safetensors
194 |Lic  |MiniMax-H3-Image (w4a8, ComfyUI)  |21   |Image creation        |See page  |Comfy-Org/MiniMax-H3-Image |diffusion_models/minimax_h3_image_pruned_w4a8.safetensors;text_encoders/qwen3.5_9b_w4a8_gptq.safetensors;vae/*
195 |Lic  |FLUX.1 Kontext dev (ComfyUI)      |12   |Image editing         |See page  |Comfy-Org/Flux-1-Kontext-Dev |
196 |Lic  |FLUX.2 dev (fp8, ComfyUI)         |54   |Image creation        |See page  |Comfy-Org/Flux-2-Dev |split_files/diffusion_models/flux2_dev_fp8mixed.safetensors;split_files/text_encoders/mistral_3_small_flux2_fp8.safetensors;split_files/vae/*
197 |Lic  |LTX-2.3 distilled                 |47   |Video creation        |See page  |Lightricks/LTX-2.3 |ltx-2.3-22b-distilled-1.1.safetensors;ltx-2.3-spatial-upscaler-x2-1.1.safetensors
198 |Lic  |Nemotron 3 Nano 30B-A3B           |63   |Chat, reasoning       |See page  |nvidia/NVIDIA-Nemotron-3-Nano-30B-A3B-BF16 |
199 |Lic  |Nemotron 3.5 Lightning 30B-A3B (Q4)|19   |Chat, reasoning       |See page  |ggml-org/NVIDIA-Nemotron-3.5-Lightning-30B-A3B-GGUF |NVIDIA-Nemotron-3.5-Lightning-30B-A3B-Q4_0.gguf
200 |Lic  |HunyuanVideo 1.5 480p (fp8, ComfyUI)|21   |Video creation        |See page  |Comfy-Org/Hunyuan-Video-1.5 |split_files/diffusion_models/hunyuanvideo1.5_480p_t2v_cfg_distilled_fp8_scaled.safetensors;split_files/text_encoders/qwen_2.5_vl_7b_fp8_scaled.safetensors;split_files/text_encoders/byt5_small_glyphxl_fp16.safetensors;split_files/vae/*
201 |Lic  |Stable Audio 3 medium             |10   |Sound and music       |See page  |stabilityai/stable-audio-3-medium ||gated
334 |Lic  |Hunyuan3D 2 (main parts)          |39   |Image to 3D           |Tencent (NOT for EU/UK)|tencent/Hunyuan3D-2 |hunyuan3d-dit-v2-0/*;hunyuan3d-paint-v2-0/*;hunyuan3d-delight-v2-0/*;hunyuan3d-vae-v2-0/*|region
335 |Lic  |RMBG 3.0                          |16   |Background removal    |See page  |briaai/RMBG-3.0 ||gated
336 |Lic  |MiniMax M3 original (fp8)         |444  |Chat, reasoning (huge)|MiniMax (non-comm.)|MiniMaxAI/MiniMax-M3-MXFP8 |
337 |Lic  |MiniMax M3 Q4 GGUF                |265  |Chat, reasoning (huge)|MiniMax (non-comm.)|unsloth/MiniMax-M3-GGUF |UD-Q4_K_M/*
338 |Lic  |Hunyuan-MT 7B                     |16   |Translation (Tencent) |Tencent (NOT for EU/UK)|tencent/Hunyuan-MT-7B ||region
# --- Embeddings and rerankers ---
202 |Core |Qwen3 Embedding 0.6B              |1.2  |Embeddings            |Apache-2.0|Qwen/Qwen3-Embedding-0.6B |
203 |Core |Qwen3 Embedding 4B                |8.1  |Embeddings            |Apache-2.0|Qwen/Qwen3-Embedding-4B |
204 |Core |Qwen3 Reranker 0.6B               |1.2  |Reranking             |Apache-2.0|Qwen/Qwen3-Reranker-0.6B |
205 |Extra|Qwen3 Reranker 4B                 |8.1  |Reranking             |Apache-2.0|Qwen/Qwen3-Reranker-4B |
206 |Extra|nomic-embed-text v1.5             |0.5  |Embeddings            |Apache-2.0|nomic-ai/nomic-embed-text-v1.5 |!onnx/*
207 |Extra|gte-multilingual-base             |0.6  |Embeddings, multilingual|Apache-2.0|Alibaba-NLP/gte-multilingual-base |
208 |Extra|gte-multilingual-reranker-base    |0.6  |Reranking             |Apache-2.0|Alibaba-NLP/gte-multilingual-reranker-base |
209 |Extra|mxbai-embed-large v1              |0.7  |Embeddings            |Apache-2.0|mixedbread-ai/mxbai-embed-large-v1 |!onnx/*;!openvino/*;!gguf/*
210 |Extra|Arctic Embed L v2.0               |2.3  |Embeddings, multilingual|Apache-2.0|Snowflake/snowflake-arctic-embed-l-v2.0 |!onnx/*
211 |Extra|AnswerAI ColBERT small v1         |0.1  |Late-interaction search|Apache-2.0|answerdotai/answerai-colbert-small-v1 |!*.onnx;!onnx/*
304 |Core |EmbeddingGemma 2                  |1.5  |Document search       |Apache-2.0|google/embeddinggemma-2 |
305 |Extra|EmbeddingGemma 300M               |1.3  |Document search       |Gemma terms|google/embeddinggemma-300m |!onnx/*;!openvino/*|gated
306 |Extra|Mistral Multimodal Embed 1B       |2.5  |Search by text or picture|Apache-2.0|mistralai/Mistral-Multimodal-Embed-1B |
307 |Extra|Qwen3-VL Embedding 2B             |4.3  |Search by text or picture|Apache-2.0|Qwen/Qwen3-VL-Embedding-2B |
308 |Extra|Qwen3-VL Embedding 8B             |16   |Search by text or picture|Apache-2.0|Qwen/Qwen3-VL-Embedding-8B |
309 |Small|bge small English v1.5            |0.1  |Tiny search model     |MIT       |BAAI/bge-small-en-v1.5 |!onnx/*;!pytorch_model.bin
310 |Extra|bge large English v1.5            |1.3  |Document search       |MIT       |BAAI/bge-large-en-v1.5 |!onnx/*;!pytorch_model.bin
311 |Extra|multilingual-e5-large             |2.3  |Search in 100 languages|MIT       |intfloat/multilingual-e5-large |!onnx/*;!openvino/*;!pytorch_model.bin
312 |Extra|all-mpnet-base-v2                 |0.4  |Classic sentence search|Apache-2.0|sentence-transformers/all-mpnet-base-v2 |!onnx/*;!openvino/*;!pytorch_model.bin
# --- Speech and music ---
212 |Core |Qwen3-TTS 0.6B Base               |2.5  |Text to speech        |Apache-2.0|Qwen/Qwen3-TTS-12Hz-0.6B-Base |
213 |Core |Qwen3-TTS 1.7B VoiceDesign        |4.5  |Text to speech, voice design|Apache-2.0|Qwen/Qwen3-TTS-12Hz-1.7B-VoiceDesign |
214 |Extra|Kyutai TTS 1.6B                   |4.1  |Text to speech, streaming|CC-BY-4.0 |kyutai/tts-1.6b-en_fr |
215 |Extra|VibeVoice Realtime 0.5B           |2.0  |Text to speech, streaming|MIT       |microsoft/VibeVoice-Realtime-0.5B |
216 |Extra|MOSS-TTS v1.5                     |17   |Text to speech        |Apache-2.0|OpenMOSS-Team/MOSS-TTS-v1.5 |
217 |Extra|Dia 1.6B                          |6.4  |Dialogue speech       |Apache-2.0|nari-labs/Dia-1.6B-0626 |!dia-v1.pth;!pytorch_model.bin
218 |Extra|Orpheus 3B TTS                    |6.6  |Text to speech, emotion|Apache-2.0|unsloth/orpheus-3b-0.1-ft |
219 |Extra|NeuTTS Air                        |1.5  |Small on-device TTS   |Apache-2.0|neuphonic/neutts-air |!*.gguf|gated
220 |Extra|ACE-Step v1 (ComfyUI)             |7.7  |Music creation        |Apache-2.0|Comfy-Org/ACE-Step |all_in_one/*
221 |Extra|YuE2 3B                           |7.3  |Songs with vocals     |CC-BY-NC-4.0|m-a-p/YuE2-3B |!assets/*
313 |Core |OmniVoice                         |3.3  |Text to speech, many languages|See page  |k2-fsa/OmniVoice |
314 |Extra|F5-TTS                            |6.7  |Voice cloning speech  |CC-BY-NC-4.0|SWivid/F5-TTS |
315 |Extra|Fish drama-3                      |42   |Expressive speech     |See page  |fishaudio/drama-3 |
316 |Extra|faster-whisper large v3           |3.1  |Fast speech to text   |MIT       |Systran/faster-whisper-large-v3 |
317 |Extra|pyannote speaker-diarization 3.1  |0.03 |Who spoke when (pipeline)|MIT       |pyannote/speaker-diarization-3.1 ||gated
318 |Extra|pyannote segmentation 3.0         |0.03 |Who spoke when (part) |MIT       |pyannote/segmentation-3.0 ||gated
319 |Extra|WeSpeaker ResNet34                |0.03 |Who spoke when (part) |CC-BY-4.0 |pyannote/wespeaker-voxceleb-resnet34-LM |
# --- Vision and video ---
222 |Core |Depth Anything 3 metric large     |1.3  |Depth estimation      |Apache-2.0|depth-anything/DA3METRIC-LARGE |
223 |Extra|Depth Anything 3 large 1.1        |1.6  |Depth estimation      |Apache-2.0|depth-anything/DA3-LARGE-1.1 |
224 |Extra|PP-DocLayout V3                   |0.1  |Document layout       |Apache-2.0|PaddlePaddle/PP-DocLayoutV3_safetensors |
225 |Core |BiRefNet (ComfyUI)                |1.3  |Background removal    |MIT       |Comfy-Org/BiRefNet |
226 |Extra|Florence-2 large                  |1.6  |Captions, detection, OCR|MIT       |microsoft/Florence-2-large |!pytorch_model.bin
227 |Extra|Falcon Perception                 |2.5  |Segmentation by prompt|Apache-2.0|tiiuae/Falcon-Perception |!*.png;!*.jpg
228 |Extra|Sapiens 2 pose 1B                 |6.1  |Human pose            |See page  |facebook/sapiens2-pose-1b |!sapiens2_1b_pose.safetensors
229 |Extra|Granite Vision 4.1 4B             |8.0  |Vision chat, documents|Apache-2.0|ibm-granite/granite-vision-4.1-4b |
230 |Extra|RelayVSR (ComfyUI)                |11   |Video upscaling       |Apache-2.0|Comfy-Org/RelayVSR |
231 |Extra|Real-ESRGAN (ComfyUI)             |0.1  |Image upscaling       |BSD-3-Clause|Comfy-Org/Real-ESRGAN |
320 |Core |Qwen3-VL 8B Instruct              |18   |Pictures and video chat|Apache-2.0|Qwen/Qwen3-VL-8B-Instruct |
321 |Small|Florence-2 base                   |0.5  |Captions, detection   |MIT       |microsoft/Florence-2-base |!pytorch_model.bin
322 |Small|YOLO26                            |0.4  |Object detection      |AGPL-3.0  |Ultralytics/YOLO26 |yolo26n*;yolo26s*;yolo26m.pt;yolo26l.pt;yolo26x.pt
323 |Small|DETR ResNet-50                    |0.2  |Object detection      |Apache-2.0|facebook/detr-resnet-50 |!pytorch_model.bin
324 |Small|CLIPSeg                           |0.6  |Cut-outs from words   |Apache-2.0|CIDAS/clipseg-rd64-refined |!pytorch_model.bin
325 |Extra|BEN3 background remover           |1.4  |Background removal    |MIT       |PramaLLC/BEN3 |
326 |Extra|Depth Anything V2 large           |1.3  |Depth estimation      |CC-BY-NC-4.0|depth-anything/Depth-Anything-V2-Large |
# --- Code and agents ---
232 |Core |Qwen AgentWorld 35B-A3B           |69   |Agents, tool use      |Apache-2.0|Qwen/Qwen-AgentWorld-35B-A3B |
233 |Extra|Agents-A1 4B                      |9.1  |Agents, science tasks |Apache-2.0|InternScience/Agents-A1-4B |
234 |Extra|smol-tools 4B (Q4 GGUF)           |3.1  |Tool calling          |Apache-2.0|enfuse/smol-tools-4b-16k |*q4_k_m.gguf;*.json
235 |Extra|MiniMax-M2.7                      |230  |Agents, coding        |See page  |MiniMaxAI/MiniMax-M2.7 |
236 |Extra|Flint v1.1 (Q4 GGUF)              |23   |Agents                |Apache-2.0|ggml-org/Flint-v1.1-GGUF |Flint-v1.1-Q4_K_M.gguf
237 |Extra|Hermes 4 14B                      |30   |Agents, tool use      |Apache-2.0|NousResearch/Hermes-4-14B |
238 |Extra|Hermes 4.3 36B                    |72   |Agents, tool use      |Apache-2.0|NousResearch/Hermes-4.3-36B |
239 |Extra|Ministral 3 14B Reasoning         |28   |Reasoning agents      |Apache-2.0|mistralai/Ministral-3-14B-Reasoning-2512 |!consolidated.safetensors
# --- Math, science and medical ---
240 |Extra|Kimina-Prover Distill 8B          |16   |Math proofs           |Apache-2.0|project-numina/Kimina-Prover-Distill-8B |
241 |Extra|Olmo 3 7B RL-Zero Math            |15   |Math reasoning        |Apache-2.0|allenai/Olmo-3-7B-RL-Zero-Math |
242 |Extra|Phi-4-mini Reasoning              |7.7  |Math reasoning        |MIT       |microsoft/Phi-4-mini-reasoning |
243 |Extra|MedGemma 4B                       |8.6  |Medical vision chat   |See page  |google/medgemma-4b-it ||gated
244 |Extra|MedGemma 27B text                 |54   |Medical chat          |See page  |google/medgemma-27b-text-it ||gated
245 |Extra|Evo 2 7B                          |14   |DNA modelling         |Apache-2.0|arcinstitute/evo2_7b |
246 |Extra|ESM2 650M                         |2.6  |Protein modelling     |MIT       |Synthyra/ESM2-650M |
247 |Extra|OpenMed Disease NER 335M          |0.7  |Medical text tagging  |Apache-2.0|OpenMed/OpenMed-NER-DiseaseDetect-BioMed-335M |!*.png
248 |Extra|OpenMed Chemical NER 335M         |0.7  |Chemistry text tagging|Apache-2.0|OpenMed/OpenMed-NER-ChemicalDetect-BioMed-335M |!*.png
327 |Extra|MedGemma 2 26B-A4B                |52   |Medical chat and vision|See page  |google/medgemma-2-26B-A4B-it ||gated
# --- 3D, safety and other ---
249 |Core |MapAnything                       |4.9  |3D from photos        |Apache-2.0|facebook/map-anything-apache |
250 |Extra|Hunyuan3D 2 mini                  |12   |Image to 3D           |See page  |tencent/Hunyuan3D-2mini |!*.ckpt
251 |Core |Chronos-2                         |0.5  |Time-series forecasting|Apache-2.0|amazon/chronos-2 |
252 |Extra|TimesFM 2.5 200M                  |0.9  |Time-series forecasting|Apache-2.0|google/timesfm-2.5-200m-pytorch |
253 |Extra|Granite TimeSeries TTM r3         |0.1  |Time-series forecasting|Apache-2.0|ibm-granite/granite-timeseries-ttm-r3 |
254 |Core |Qwen3Guard Gen 8B                 |16   |Safety filter         |Apache-2.0|Qwen/Qwen3Guard-Gen-8B |
255 |Extra|gpt-oss-safeguard 20B             |14   |Safety filter         |Apache-2.0|openai/gpt-oss-safeguard-20b |
256 |Extra|Granite Guardian 4.1 8B           |17   |Safety filter         |Apache-2.0|ibm-granite/granite-guardian-4.1-8b |
257 |Extra|Privacy Filter                    |2.8  |Finds personal data in text|Apache-2.0|openai/privacy-filter |!original/*;!onnx/*
258 |Extra|SmolVLA base                      |0.9  |Robot control         |Apache-2.0|lerobot/smolvla_base |
# --- Roleplay and creative writing ---
339 |Extra|Cydonia 24B v4.3 Q4 GGUF          |14   |Roleplay, stories     |See page  |TheDrummer/Cydonia-24B-v4.3-GGUF |Cydonia-24B-v4zg-Q4_K_M.gguf
340 |Extra|Rocinante X 12B Q4 GGUF           |7.5  |Roleplay, stories     |See page  |TheDrummer/Rocinante-X-12B-v1-GGUF |Rocinante-X-12B-v1b-Q4_K_M.gguf
341 |Extra|Wayfarer 2 12B                    |25   |Dark adventure stories|Apache-2.0|LatitudeGames/Wayfarer-2-12B |
342 |Extra|Pantheon Reasoning 26B-A4B        |53   |Roleplay with reasoning|Apache-2.0|Gryphe/Pantheon-Reasoning-26B-A4B-1.1-V2 |
343 |Extra|Magnum Diamond 24B                |47   |Prose-style roleplay  |Apache-2.0|Doctor-Shotgun/MS3.2-24B-Magnum-Diamond |
344 |Extra|PaintedFantasy v2 24B             |47   |Fantasy roleplay      |Apache-2.0|zerofata/MS3.2-PaintedFantasy-v2-24B |
345 |Extra|Omega Directive 24B Q4 GGUF       |14   |Roleplay, long stories|Apache-2.0|mradermacher/MS3.2-The-Omega-Directive-24B-Unslop-v2.0-i1-GGUF |*i1-Q4_K_M.gguf
346 |Extra|Anubis Mini 8B                    |16   |Roleplay, small       |See page  |TheDrummer/Anubis-Mini-8B-v1 |
347 |Small|Qwen3.5 9B RP Q4 GGUF (unvetted)  |5.6  |Roleplay, small       |See page  |mradermacher/Qwen3.5-text-9B-NSFW-RP-RolePlay-GGUF |*Q4_K_M.gguf
# --- Translation and multilingual ---
348 |Core |TranslateGemma 4B                 |8.6  |Translation, 55 languages|Gemma terms|google/translategemma-4b-it ||gated
349 |Extra|TranslateGemma 12B Q4 GGUF        |7.3  |Translation           |Gemma terms|bullerwins/translategemma-12b-it-GGUF |translategemma-12b-it-Q4_K_M.gguf
350 |Extra|TranslateGemma 27B Q4 GGUF        |17   |Translation           |Gemma terms|mradermacher/translategemma-27b-it-GGUF |*Q4_K_M.gguf
351 |Extra|Seed-X PPO 7B                     |15   |Translation           |OpenMDW   |ByteDance-Seed/Seed-X-PPO-7B |
352 |Extra|Riva Translate 4B v2              |8.4  |Translation (NVIDIA)  |See page  |nvidia/Riva-Translate-4B-Instruct-v2 |
353 |Extra|MADLAD-400 10B (q4 GGUF)          |6.0  |Translation, 400 languages|Apache-2.0|google/madlad400-10b-mt |model-q4k.gguf;*.json;spiece.model
354 |Extra|NLLB-200 3.3B                     |18   |Translation, 200 languages|CC-BY-NC-4.0|facebook/nllb-200-3.3B |
# --- Robotics ---
355 |Extra|OpenVLA 7B                        |15   |Robot arm control     |MIT       |openvla/openvla-7b |
356 |Extra|pi0.5 base                        |14   |Robot control (LeRobot)|Gemma terms|lerobot/pi05_base |
357 |Extra|GR00T N1.7 3B                     |6.9  |Humanoid robot model  |See page  |nvidia/GR00T-N1.7-3B |
358 |Extra|Alpamayo 1.5 10B                  |22   |Self-driving reasoning|OpenMDW   |nvidia/Alpamayo-1.5-10B |
328 |Extra|TripoSR                           |1.7  |Image to 3D, quick    |MIT       |stabilityai/TripoSR |
329 |Extra|Direct3D-V3                       |15   |Image to 3D           |MIT       |wushuang98/Direct3D-V3 |!assets/*
330 |Extra|InstantMesh                       |7.3  |Image to 3D mesh      |Apache-2.0|TencentARC/InstantMesh |
331 |Extra|Stable Fast 3D                    |4.0  |Image to 3D, quick    |See page  |stabilityai/stable-fast-3d ||gated
332 |Extra|Stable Point Aware 3D             |7.3  |Image to 3D, editable |See page  |stabilityai/stable-point-aware-3d ||gated
333 |Extra|VGGT 1B                           |5.0  |3D from photos        |CC-BY-NC-4.0|facebook/VGGT-1B |model.safetensors;*.json
# --- Software: core runners and tools ---
119 |Core |Ghidra                             |-    |Reverse engineering    |Apache-2.0 |gh:NationalSecurityAgency/ghidra |
120 |Core |llama.cpp                          |-    |Runs GGUF models       |MIT        |gh:ggml-org/llama.cpp |
121 |Extra|Ollama                             |-    |Easy chat runner       |MIT        |gh:ollama/ollama |
122 |Core |ComfyUI                            |-    |Runs image/video       |GPL-3.0    |gh:Comfy-Org/ComfyUI |
123 |Extra|vLLM                               |-    |Weights; needs WSL     |Apache-2.0 |gh:vllm-project/vllm |
124 |Extra|whisper.cpp                        |-    |Runs Whisper           |MIT        |gh:ggml-org/whisper.cpp |
125 |Core |huggingface_hub                    |-    |Download tool          |Apache-2.0 |gh:huggingface/huggingface_hub |
126 |Core |Godot                              |-    |Game making            |MIT        |gh:godotengine/godot |
127 |Core |Blender                            |-    |3D editing             |GPL        |web:https://www.blender.org/download/ |
128 |Extra|ComfyUI-GGUF add-on                |-    |GGUF image models      |Apache-2.0 |gh:city96/ComfyUI-GGUF |
129 |Core |KoboldCpp                          |-    |One-file model runner  |AGPL-3.0   |gh:LostRuins/koboldcpp |
130 |Extra|llmfit                             |-    |What fits your GPU     |MIT        |gh:AlexsJones/llmfit |
131 |Extra|aria2                              |-    |Download engine        |GPL-2.0    |gh:aria2/aria2 |
132 |Extra|HuggingFaceModelDownloader         |-    |Download engine        |Apache-2.0 |gh:bodaay/HuggingFaceModelDownloader |
133 |Extra|par2cmdline-turbo                  |-    |Repair data            |GPL-2.0    |gh:animetosho/par2cmdline-turbo |
134 |Extra|ModelScan                          |-    |Scans model files      |Apache-2.0 |gh:protectai/modelscan |
# --- Software: prerequisites and drivers ---
259 |Core |Python 3 for Windows              |-    |Needed by most AI tools|PSF       |web:https://www.python.org/downloads/windows/ |
260 |Core |Git for Windows                   |-    |Needed to fetch tools |GPL-2.0   |gh:git-for-windows/git |
261 |Core |NVIDIA graphics driver            |-    |GPU driver (NVIDIA)   |NVIDIA licence|web:https://www.nvidia.com/en-us/drivers/ |
262 |Core |CUDA Toolkit                      |-    |GPU compute (NVIDIA)  |NVIDIA licence|web:https://developer.nvidia.com/cuda-downloads |
263 |Extra|AMD HIP SDK                       |-    |GPU compute (AMD)     |AMD licence|web:https://www.amd.com/en/developer/resources/rocm-hub/hip-sdk.html |
264 |Core |Visual C++ runtime                |-    |Needed by many programs|Microsoft licence|web:https://aka.ms/vs/17/release/vc_redist.x64.exe |
265 |Extra|uv                                |-    |Fast Python installer |Apache-2.0|gh:astral-sh/uv |
266 |Extra|7-Zip                             |-    |Opens .7z and .zip    |LGPL      |gh:ip7z/7zip |
267 |Extra|FFmpeg builds                     |-    |Audio and video tools |GPL / LGPL|gh:FFmpeg-Builds/FFmpeg-Builds |
268 |Extra|Docker Desktop                    |-    |Runs containers       |Docker licence|web:https://www.docker.com/products/docker-desktop/ |
269 |Extra|Windows Subsystem for Linux       |-    |Linux on Windows (vLLM)|Microsoft licence|web:https://learn.microsoft.com/en-us/windows/wsl/install |
# --- Software: more chat and text runners ---
270 |Core |LM Studio                         |-    |Easy chat app, runs GGUF|Free, closed source|web:https://lmstudio.ai/download |
271 |Extra|Jan                               |-    |Offline chat app      |See repo  |gh:janhq/jan |
272 |Extra|text-generation-webui             |-    |Chat web page, many formats|AGPL-3.0  |gh:oobabooga/textgen |
273 |Extra|Open WebUI                        |-    |Web chat for Ollama and more|Custom, see repo|web:https://github.com/open-webui/open-webui |
274 |Extra|llamafile                         |-    |Single-file model runner|See repo  |gh:mozilla-ai/llamafile |
275 |Extra|GPT4All                           |-    |Offline chat app      |MIT       |gh:nomic-ai/gpt4all |
276 |Extra|AnythingLLM Desktop               |-    |Chat with your documents|MIT       |gh:Mintplex-Labs/anything-llm |
277 |Extra|SillyTavern                       |-    |Roleplay and character chat|AGPL-3.0  |web:https://github.com/SillyTavern/SillyTavern |
278 |Extra|Aider                             |-    |Coding helper in a terminal|Apache-2.0|web:https://github.com/Aider-AI/aider |
279 |Extra|Unsloth Studio                    |-    |Run and tune models   |See repo  |web:https://github.com/unslothai/unsloth |
# --- Software: more image and video tools ---
280 |Core |Stable Diffusion WebUI Forge      |-    |One-click image tool  |AGPL-3.0  |gh:lllyasviel/stable-diffusion-webui-forge |
281 |Extra|InvokeAI                          |-    |Image tool with a canvas|Apache-2.0|web:https://github.com/invoke-ai/InvokeAI |
282 |Extra|SwarmUI                           |-    |Image and video front end|MIT       |gh:mcmonkeyprojects/SwarmUI |
283 |Extra|Fooocus                           |-    |Simple image maker    |GPL-3.0   |web:https://github.com/lllyasviel/Fooocus |
284 |Extra|ComfyUI-Manager                   |-    |Add-on installer for ComfyUI|GPL-3.0   |web:https://github.com/Comfy-Org/ComfyUI-Manager |
285 |Extra|stable-diffusion.cpp              |-    |Image runner, no Python|MIT       |gh:leejet/stable-diffusion.cpp |
# --- Software: speech, search and serving ---
286 |Extra|faster-whisper                    |-    |Fast speech to text (Python)|MIT       |web:https://github.com/SYSTRAN/faster-whisper |
287 |Extra|Piper                             |-    |Fast text to speech   |GPL-3.0   |gh:OHF-Voice/piper1-gpl |
288 |Extra|Buzz                              |-    |Speech to text app    |MIT       |gh:chidiwilliams/buzz |
289 |Extra|Text Embeddings Inference         |-    |Serves embeddings     |Apache-2.0|web:https://github.com/huggingface/text-embeddings-inference |
290 |Extra|sentence-transformers             |-    |Embeddings in Python  |Apache-2.0|web:https://github.com/huggingface/sentence-transformers |
# --- Software: training and serving ---
359 |Extra|Lemonade Server                   |-    |Local AI server, AMD and CPU|See repo  |gh:lemonade-sdk/lemonade |
360 |Extra|LocalAI                           |-    |Local AI server and agents|MIT       |web:https://github.com/mudler/LocalAI/releases/latest |
361 |Extra|ExLlamaV3                         |-    |Fast quantised model runner|MIT       |web:https://github.com/turboderp-org/exllamav3 |
362 |Extra|SGLang                            |-    |Fast model server (Linux/WSL)|Apache-2.0|web:https://github.com/sgl-project/sglang |
363 |Extra|ai-toolkit                        |-    |Train image and video LoRAs|See repo  |web:https://github.com/ostris/ai-toolkit |
364 |Extra|OneTrainer                        |-    |Train image LoRAs     |AGPL-3.0  |web:https://github.com/Nerogar/OneTrainer |
365 |Extra|Cline                             |-    |Coding agent in VS Code|Apache-2.0|web:https://github.com/cline/cline |
366 |Extra|Msty                              |-    |Chat app for local and cloud|See site  |web:https://msty.ai/ |
# --- New in December 2026 ---
367 |Core |Muse Glimmer 1.5 30B (Q4 GGUF)     |17.4  |Chat, code, vision      |Apache-2.0|unsloth/Muse-Glimmer-1.5-30B-GGUF |Muse-Glimmer-1.5-30B-UD-Q4_K_XL.gguf;mmproj-Muse-Glimmer-1.5-30B-Q4_K_M.gguf
368 |Extra|Muse Glimmer 1.5 30B original      |59.6  |Chat, code, vision      |Apache-2.0|meta-models/Muse-Glimmer-1.5-30B |
369 |Lic  |NemoChonk Nano 95B (Q4 GGUF)       |56.7  |Chat, code, vision      |Mistral   |unsloth/NemoChonk-Nano-95B-A7B-Preview-GGUF |UD-Q4_K_XL/*;mmproj-F16.gguf
370 |Lic  |NemoChonk Flash 422B original      |258.3 |Chat, code (preview)    |Mistral   |mistralai/NemoChonk-Flash-422B-A24B-Preview |
371 |Extra|DeepSeek V4.1 Flash 1214 IQ3 GGUF  |394.7 |Code, reasoning (huge)  |MIT       |unsloth/DeepSeek-V4.1-Flash-1214-GGUF |UD-IQ3_XXS/*
372 |Extra|Nemotron Cascade 3 30B             |63.2  |Chat, reasoning         |OpenMDW   |nvidia/Nemotron-Labs-Cascade-3-30B-A3B |
373 |Extra|ERNIE 5.5 Flash Preview            |165.9 |Chat, reasoning         |Apache-2.0|baidu/ERNIE-5.5-Flash-Preview |
374 |Extra|Inkling 2 Small                    |393.5 |Chat, reasoning         |Apache-2.0|thinkingmachines/Inkling-2-Small |
375 |Lic  |MiniMax M3.1 Flash                 |252.4 |Code, agents            |MiniMax   |MiniMaxAI/MiniMax-M3.1-Flash |
376 |Extra|Unlimited-SVG                      |6.7   |Draws vector graphics   |MIT       |baidu/Unlimited-SVG |
377 |Lic  |ACE-Music V1 Flash (ComfyUI)       |6.9   |Music                   |ACE licence|Comfy-Org/ACE-Music-V1-Flash |
378 |Extra|Magenta Realtime 3                 |13.7  |Live music              |CC-BY-4.0 |google/magenta-realtime-3 |
# --- Very large, 500 GB to 1 TB ---
379 |Extra|DeepSeek V4.1 Flash 1214 Q4 GGUF   |506.9 |Code, reasoning         |MIT       |unsloth/DeepSeek-V4.1-Flash-1214-GGUF |UD-Q4_K_XL/*
380 |Extra|DeepSeek V4.1 Flash 1214 original  |510.3 |Code, reasoning         |MIT       |deepseek-ai/DeepSeek-V4.1-Flash-1214 |
381 |Extra|DeepSeek V4 Pro original           |864.7 |Code, reasoning         |MIT       |deepseek-ai/DeepSeek-V4-Pro |
382 |Lic  |GLM-5.3 (IQ3 GGUF)                 |281.7 |Code, agents            |GLM-5.3   |unsloth/GLM-5.3-GGUF |UD-IQ3_XXS/*
383 |Lic  |GLM-5.3 (Q4 GGUF)                  |467.3 |Code, agents            |GLM-5.3   |unsloth/GLM-5.3-GGUF |UD-Q4_K_XL/*
384 |Lic  |GLM-5.3 original                   |755.7 |Code, agents            |GLM-5.3   |zai-org/GLM-5.3 |
385 |Lic  |Mistral Large 4 NVFP4 (NVIDIA)     |610.1 |Chat, code              |Mistral   |mistralai/Mistral-Large-4-1T-A52B-NVFP4 |
# --- Avatars, world models, upscaling, forecasting ---
386 |Extra|LongCat Video Avatar 1.5           |74.9  |Talking avatar video    |MIT       |meituan-longcat/LongCat-Video-Avatar-1.5 |
387 |Extra|InfiniteTalk                       |168.6 |Long lip-sync video     |Apache-2.0|MeiGen-AI/InfiniteTalk |
388 |Extra|MuseTalk                           |6.8   |Lip sync                |MIT       |TMElyralab/MuseTalk |
389 |Lic  |LatentSync 1.6                     |9.6   |Lip sync                |OpenRAIL++|ByteDance/LatentSync-1.6 |
390 |Extra|Cosmos3 Nano                       |35.0  |World model             |OpenMDW   |nvidia/Cosmos3-Nano |
391 |Lic  |HY-World 2.0                       |174.7 |3D world generation     |Tencent   |tencent/HY-World-2.0 |
392 |Extra|SeedVR2 7B                         |66.9  |Video upscale and restore|Apache-2.0|ByteDance-Seed/SeedVR2-7B |
393 |Extra|Kandinsky ImageSR 2.0              |8.1   |Image upscale           |MIT       |kandinskylab/Kandinsky-ImageSR-2.0 |
394 |Small|Depth Anything V2 Small            |0.1   |Depth from a photo      |Apache-2.0|depth-anything/Depth-Anything-V2-Small |
395 |Lic  |MoGe-2 ViT-L normal                |1.3   |3D geometry from a photo|CC-BY-NC  |microsoft/moge-2-vitl-normal |
396 |Small|Chronos 3 small                    |0.3   |Forecasting             |Apache-2.0|amazon/chronos-3-small |
397 |Extra|Chronos 3 large                    |3.0   |Forecasting             |Apache-2.0|amazon/chronos-3-large |
398 |Lic  |TimesFM 3.0                        |1.3   |Forecasting             |Non-comm. |google/timesfm-3.0-pytorch |
399 |Small|Nemotron 3 Diarization             |0.7   |Who spoke when          |OpenMDW   |nvidia/Nemotron-3-Diarization |
# --- Software: MCP servers and agent skills ---
400 |Core |MCP reference servers              |-     |Files, git, memory, fetch|See repo  |gh:modelcontextprotocol/servers |
401 |Core |Anthropic Agent Skills             |-     |Skill examples          |See repo  |gh:anthropics/skills |
402 |Extra|Superpowers skills                 |-     |Coding workflow skills  |MIT       |gh:obra/superpowers |
403 |Extra|Hugging Face Skills                |-     |Skills for HF tasks     |Apache-2.0|gh:huggingface/skills |
404 |Extra|Hugging Face MCP server            |-     |Search and use the Hub  |MIT       |gh:huggingface/hf-mcp-server |
405 |Extra|GitHub MCP server                  |-     |Work with GitHub        |MIT       |gh:github/github-mcp-server |
406 |Core |GhidraMCP                          |-     |Reverse engineering     |Apache-2.0|gh:LaurieWired/GhidraMCP |
407 |Extra|IDA Pro MCP                        |-     |Reverse engineering (IDA)|MIT       |gh:mrexodia/ida-pro-mcp |
408 |Core |Godot MCP                          |-     |Game creation           |MIT       |gh:Coding-Solo/godot-mcp |
409 |Core |MCP for Blender                    |-     |3D modelling            |GPL-3.0   |gh:ahujasid/mcp-for-blender |
410 |Extra|ComfyUI MCP                        |-     |Image and video         |MIT       |gh:artokun/comfyui-mcp |
411 |Extra|Playwright MCP                     |-     |Browser control         |Apache-2.0|gh:microsoft/playwright-mcp |
412 |Extra|FastMCP                            |-     |Build your own servers  |Apache-2.0|gh:PrefectHQ/fastmcp |
413 |Extra|MCP client for Ollama              |-     |Use MCP with local models|MIT       |gh:jonigl/mcp-client-for-ollama |
414 |Extra|Awesome MCP Servers                |-     |Directory of servers    |MIT       |gh:punkpeye/awesome-mcp-servers |
# --- More from official publishers: language ---
593 |Extra|DeepSeek-R1                        |688.6|Chat                   |mit        |deepseek-ai/DeepSeek-R1 |
596 |Extra|Mixtral-8x7B-Instruct-v0.1         |93.4 |Model                  |apache-2.0 |mistralai/Mixtral-8x7B-Instruct-v0.1 |!*.pt
597 |Extra|Mistral-7B-v0.1                    |14.5 |Chat                   |apache-2.0 |mistralai/Mistral-7B-v0.1 |!*.bin
598 |Lic  |DeepSeek-V3                        |688.6|Chat                   |unstated   |deepseek-ai/DeepSeek-V3 |
600 |Small|phi-2                              |5.6  |Chat                   |mit        |microsoft/phi-2 |
602 |Extra|Mistral-7B-Instruct-v0.2           |14.5 |Chat                   |apache-2.0 |mistralai/Mistral-7B-Instruct-v0.2 |!*.bin
603 |Extra|DeepSeek-V3-0324                   |688.6|Chat                   |mit        |deepseek-ai/DeepSeek-V3-0324 |
604 |Extra|Mistral-7B-Instruct-v0.3           |29.0 |Model                  |apache-2.0 |mistralai/Mistral-7B-Instruct-v0.3 |
607 |Extra|DeepSeek-R1-0528                   |688.6|Chat                   |mit        |deepseek-ai/DeepSeek-R1-0528 |
611 |Extra|DeepSeek-V4-Flash                  |159.6|Chat                   |mit        |deepseek-ai/DeepSeek-V4-Flash |
615 |Lic  |chatglm2-6b                        |12.5 |Model                  |unstated   |zai-org/chatglm2-6b |
617 |Extra|GLM-4.7                            |716.7|Chat                   |mit        |zai-org/GLM-4.7 |
618 |Small|Qwen3-0.6B                         |1.5  |Chat                   |apache-2.0 |Qwen/Qwen3-0.6B |
619 |Extra|Mistral-7B-Instruct-v0.1           |14.5 |Chat                   |apache-2.0 |mistralai/Mistral-7B-Instruct-v0.1 |!*.bin
620 |Extra|GLM-4.7-Flash                      |62.5 |Chat                   |mit        |zai-org/GLM-4.7-Flash |
621 |Extra|Mixtral-8x7B-v0.1                  |93.4 |Model                  |apache-2.0 |mistralai/Mixtral-8x7B-v0.1 |!*.pt
626 |Extra|Mistral-Nemo-Instruct-2407         |49.0 |Model                  |apache-2.0 |mistralai/Mistral-Nemo-Instruct-2407 |
627 |Lic  |DeepSeek-V3-Base                   |688.6|Model                  |unstated   |deepseek-ai/DeepSeek-V3-Base |
628 |Extra|Phi-3-mini-128k-instruct           |7.6  |Chat                   |mit        |microsoft/Phi-3-mini-128k-instruct |
630 |Extra|DeepSeek-R1-Distill-Qwen-32B       |65.5 |Chat                   |mit        |deepseek-ai/DeepSeek-R1-Distill-Qwen-32B |
633 |Small|DeepSeek-R1-Distill-Qwen-1.5B      |3.6  |Chat                   |mit        |deepseek-ai/DeepSeek-R1-Distill-Qwen-1.5B |
634 |Extra|Qwen2.5-7B-Instruct                |15.2 |Chat                   |apache-2.0 |Qwen/Qwen2.5-7B-Instruct |
641 |Extra|DeepSeek-V3.2                      |689.5|Chat                   |mit        |deepseek-ai/DeepSeek-V3.2 |
642 |Lic  |LFM3-1.7B                          |3.5  |Chat                   |lfm1.0     |LiquidAI/LFM3-1.7B |
643 |Lic  |MiniMax-M2                         |230.2|Chat                   |modified-mit|MiniMaxAI/MiniMax-M2 |
645 |Extra|Phi-3-mini-4k-instruct             |7.6  |Chat                   |mit        |microsoft/Phi-3-mini-4k-instruct |
646 |Extra|MiniCPM5-15B-A2.5B                 |30.0 |Chat                   |apache-2.0 |openbmb/MiniCPM5-15B-A2.5B |
648 |Small|MiniCPM5-2B                        |5.0  |Chat                   |apache-2.0 |openbmb/MiniCPM5-2B |
649 |Extra|GLM-4.5                            |716.7|Chat                   |mit        |zai-org/GLM-4.5 |
651 |Lic  |MiniMax-M2.5                       |230.2|Chat                   |modified-mit|MiniMaxAI/MiniMax-M2.5 |
652 |Extra|Mistral-Small-3.1-24B-Instruct-2503|96.1 |Model                  |apache-2.0 |mistralai/Mistral-Small-3.1-24B-Instruct-2503 |
655 |Small|phi-1_5                            |2.8  |Chat                   |mit        |microsoft/phi-1_5 |
664 |Lic  |MiniMax-M2.1                       |230.2|Chat                   |modified-mit|MiniMaxAI/MiniMax-M2.1 |
665 |Extra|GLM-4.6                            |713.6|Chat                   |mit        |zai-org/GLM-4.6 |
670 |Lic  |chatglm3-6b                        |12.5 |Model                  |unstated   |zai-org/chatglm3-6b |!*.bin
671 |Small|flan-t5-base                       |1.0  |Model                  |apache-2.0 |google/flan-t5-base |!*.bin;!*.h5;!*.msgpack
672 |Extra|DeepSeek-R1-0528-Qwen3-8B          |16.4 |Chat                   |mit        |deepseek-ai/DeepSeek-R1-0528-Qwen3-8B |
680 |Extra|Phi-3.5-mini-instruct              |7.6  |Chat                   |mit        |microsoft/Phi-3.5-mini-instruct |
681 |Lic  |nllb-200-distilled-600M            |2.5  |Translation            |cc-by-nc-4.0|facebook/nllb-200-distilled-600M |
682 |Extra|DeepSeek-V3.1-Base                 |688.6|Chat                   |mit        |deepseek-ai/DeepSeek-V3.1-Base |
684 |Extra|DeepSeek-V3.2-Exp                  |689.5|Chat                   |mit        |deepseek-ai/DeepSeek-V3.2-Exp |
685 |Extra|Qwen3-30B-A3B                      |61.1 |Chat                   |apache-2.0 |Qwen/Qwen3-30B-A3B |
686 |Extra|Hy3                                |597.6|Chat                   |apache-2.0 |tencent/Hy3 |
687 |Extra|DeepSeek-R1-Zero                   |688.6|Chat                   |mit        |deepseek-ai/DeepSeek-R1-Zero |
688 |Extra|Mistral-Small-24B-Instruct-2501    |94.3 |Model                  |apache-2.0 |mistralai/Mistral-Small-24B-Instruct-2501 |
689 |Extra|gpt-oss-20b Q4_K_M                 |11.6 |Chat                   |apache-2.0 |unsloth/gpt-oss-20b-GGUF |gpt-oss-20b-Q4_K_M.gguf
690 |Extra|DeepSeek-R1-Distill-Qwen-7B        |15.2 |Chat                   |mit        |deepseek-ai/DeepSeek-R1-Distill-Qwen-7B |
691 |Small|Qwen2.5-1.5B-Instruct              |3.1  |Chat                   |apache-2.0 |Qwen/Qwen2.5-1.5B-Instruct |
695 |Small|flan-t5-large                      |3.1  |Model                  |apache-2.0 |google/flan-t5-large |!*.bin;!*.h5;!*.msgpack
697 |Extra|DeepSeek-R1-Distill-Llama-8B       |16.1 |Chat                   |mit        |deepseek-ai/DeepSeek-R1-Distill-Llama-8B |
698 |Extra|Qwen2.5-Coder-7B-Instruct          |15.2 |Chat                   |apache-2.0 |Qwen/Qwen2.5-Coder-7B-Instruct |
701 |Extra|DeepSeek-V4-Pro-0813               |892.8|Chat                   |mit        |deepseek-ai/DeepSeek-V4-Pro-0813 |
703 |Extra|Qwen3-30B-A3B-Instruct-2507        |61.1 |Chat                   |apache-2.0 |Qwen/Qwen3-30B-A3B-Instruct-2507 |
705 |Extra|DeepSeek-V3.1                      |688.6|Chat                   |mit        |deepseek-ai/DeepSeek-V3.1 |
706 |Extra|MiMo-V2.6-Pro-RL                   |573.5|Chat                   |mit        |XiaomiMiMo/MiMo-V2.6-Pro-RL |!*.pt
707 |Extra|Step-3.5-Flash                     |398.8|Chat                   |apache-2.0 |stepfun-ai/Step-3.5-Flash |
708 |Lic  |ReaderLM-v2                        |3.1  |Chat                   |cc-by-nc-4.0|jinaai/ReaderLM-v2 |!onnx/*
709 |Extra|DeepSeek-R1-Distill-Llama-70B      |141.1|Chat                   |mit        |deepseek-ai/DeepSeek-R1-Distill-Llama-70B |
710 |Lic  |LFM2.5-8B-A1B                      |17.0 |Chat                   |lfm1.0     |LiquidAI/LFM2.5-8B-A1B |
711 |Lic  |LFM2.5-2.6B                        |5.4  |Chat                   |lfm1.0     |LiquidAI/LFM2.5-2.6B |
712 |Lic  |NVIDIA-Nemotron-3.5-Bolt-E4B-4GB Q4_K_M|7.2  |Chat                   |openmdw-1.1|nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-4GB |Nemotron-3.5-Bolt-E4B-Q4_K_M.gguf;Nemotron-3.5-Bolt-E4B-mmproj-BF16.gguf
713 |Extra|MOSS-Image                         |68.8 |Model                  |apache-2.0 |Comfy-Org/MOSS-Image |
714 |Small|Qwen2.5-0.5B-Instruct              |1.0  |Chat                   |apache-2.0 |Qwen/Qwen2.5-0.5B-Instruct |
715 |Small|sdxl-vae                           |0.7  |Model                  |mit        |stabilityai/sdxl-vae |!*.bin
717 |Extra|Qwen3-4B                           |8.1  |Chat                   |apache-2.0 |Qwen/Qwen3-4B |
718 |Small|SmolLM2-1.7B-Instruct              |3.4  |Chat                   |apache-2.0 |HuggingFaceTB/SmolLM2-1.7B-Instruct |!*.bin;!onnx/*
719 |Extra|Mixtral-8x22B-Instruct-v0.1        |281.3|Model                  |apache-2.0 |mistralai/Mixtral-8x22B-Instruct-v0.1 |
721 |Extra|ERNIE-4.5-21B-A3B-Thinking         |43.7 |Chat                   |apache-2.0 |baidu/ERNIE-4.5-21B-A3B-Thinking |
722 |Extra|MiMo-V2-Flash                      |313.1|Chat                   |mit        |XiaomiMiMo/MiMo-V2-Flash |
725 |Lic  |stable-diffusion-x4-upscaler       |12.3 |Model                  |openrail++ |stabilityai/stable-diffusion-x4-upscaler |!*.bin
727 |Extra|DeepSeek-R1-Distill-Qwen-14B       |29.5 |Chat                   |mit        |deepseek-ai/DeepSeek-R1-Distill-Qwen-14B |
730 |Lic  |glm-4-9b-chat                      |18.8 |Model                  |glm-4      |zai-org/glm-4-9b-chat |
735 |Extra|Pixtral-12B-2409                   |25.4 |Model                  |apache-2.0 |mistralai/Pixtral-12B-2409 |
737 |Lic  |DeepSeek-Coder-V2-Lite-Instruct    |31.4 |Chat                   |deepseek-license|deepseek-ai/DeepSeek-Coder-V2-Lite-Instruct |
738 |Extra|Voxtral-Mini-3B-2507               |18.7 |Model                  |apache-2.0 |mistralai/Voxtral-Mini-3B-2507 |
739 |Extra|Hy-MT3-30B-A3B Q4_K_M              |19.5 |Translation            |apache-2.0 |tencent/Hy-MT3-30B-A3B-GGUF |Hy-MT3-30B-A3B-Q4_K_M.gguf
740 |Lic  |LFM2.5-1.2B-Instruct               |2.3  |Chat                   |lfm1.0     |LiquidAI/LFM2.5-1.2B-Instruct |
741 |Lic  |stable-code-3b Q5_K_M              |2.0  |Chat                   |other      |stabilityai/stable-code-3b |stable-code-3b-Q5_K_M.gguf
742 |Small|Qwen3-TTS-12Hz-1.7B-Base           |4.5  |Model                  |apache-2.0 |Qwen/Qwen3-TTS-12Hz-1.7B-Base |
743 |Lic  |MiniMax-Text-01                    |914.7|Chat                   |unstated   |MiniMaxAI/MiniMax-Text-01 |
744 |Extra|Qwen3.6-35B-A3B-NVFP4              |23.5 |Chat                   |apache-2.0 |nvidia/Qwen3.6-35B-A3B-NVFP4 |
749 |Extra|GLM-4.5-Air                        |221.0|Chat                   |mit        |zai-org/GLM-4.5-Air |
751 |Small|Qwen3-1.7B                         |4.1  |Chat                   |apache-2.0 |Qwen/Qwen3-1.7B |
754 |Extra|Mistral-Small-3.2-24B-Instruct-2506|96.1 |Model                  |apache-2.0 |mistralai/Mistral-Small-3.2-24B-Instruct-2506 |
756 |Lic  |flung-8b                           |18.1 |Chat                   |cc-by-nc-4.0|black-forest-labs/flung-8b |
757 |Lic  |Qwen2.5-3B-Instruct                |6.2  |Chat                   |qwen-research|Qwen/Qwen2.5-3B-Instruct |
759 |Extra|Mamba-Codestral-7B-v0.1            |29.1 |Model                  |apache-2.0 |mistralai/Mamba-Codestral-7B-v0.1 |
760 |Lic  |LFM2.5-24B-A2B                     |48.0 |Chat                   |lfm1.0     |LiquidAI/LFM2.5-24B-A2B |
761 |Lic  |universal-brain-base               |0.5  |Model                  |cc-by-nc-4.0|facebook/universal-brain-base |
762 |Lic  |HY-MT1.5-1.8B                      |4.1  |Translation            |unstated   |tencent/HY-MT1.5-1.8B |
763 |Extra|Mistral-7B-v0.3                    |29.0 |Model                  |apache-2.0 |mistralai/Mistral-7B-v0.3 |
764 |Extra|Magistral-Small-2506               |94.3 |Model                  |apache-2.0 |mistralai/Magistral-Small-2506 |
765 |Extra|MiMo-V2.6-Flash-RL                 |177.8|Chat                   |mit        |XiaomiMiMo/MiMo-V2.6-Flash-RL |!*.pt
771 |Lic  |Ministral-8B-Instruct-2410         |32.1 |Model                  |mrl        |mistralai/Ministral-8B-Instruct-2410 |
772 |Lic  |Gemma-4-31B-IT-NVFP4               |32.7 |Chat                   |apache-license-2.0|nvidia/Gemma-4-31B-IT-NVFP4 |
773 |Lic  |Hunyuan-A13B-Instruct              |160.8|Chat                   |tencent-hunyuan-a13b|tencent/Hunyuan-A13B-Instruct |
783 |Lic  |NVIDIA-Nemotron-Nano-9B-v2         |17.8 |Chat                   |nvidia-open-model-lice|nvidia/NVIDIA-Nemotron-Nano-9B-v2 |
792 |Lic  |layoutlmv3-base                    |0.5  |Model                  |cc-by-nc-sa-4.0|microsoft/layoutlmv3-base |!*.bin;!*.h5;!*.onnx
794 |Extra|Qwen3.8-27B-NVFP4                  |23.4 |Model                  |apache-2.0 |unsloth/Qwen3.8-27B-NVFP4 |
796 |Small|flan-t5-small                      |0.3  |Model                  |apache-2.0 |google/flan-t5-small |!*.bin;!*.h5;!*.msgpack
797 |Extra|Seed-OSS-36B-Instruct              |72.3 |Chat                   |apache-2.0 |ByteDance-Seed/Seed-OSS-36B-Instruct |
802 |Small|Qwen2.5-0.5B                       |1.0  |Chat                   |apache-2.0 |Qwen/Qwen2.5-0.5B |
803 |Small|SmolLM2-135M-Instruct              |0.3  |Chat                   |apache-2.0 |HuggingFaceTB/SmolLM2-135M-Instruct |!*.bin;!onnx/*
804 |Lic  |Mistral-Medium-3.5-128B            |267.2|Model                  |other      |mistralai/Mistral-Medium-3.5-128B |
805 |Extra|GLM-4-32B-0414                     |65.2 |Chat                   |mit        |zai-org/GLM-4-32B-0414 |
806 |Lic  |NVIDIA-Nemotron-3.5-Lightning-30B-A3B-NVFP4|21.6 |Chat                   |openmdw-1.1|nvidia/NVIDIA-Nemotron-3.5-Lightning-30B-A3B-NVFP4 |
808 |Small|Hy-MT2-1.8B                        |4.1  |Translation            |apache-2.0 |tencent/Hy-MT2-1.8B |
814 |Small|deberta-v3-base                    |1.9  |Language tool          |mit        |microsoft/deberta-v3-base |
817 |Lic  |LFM2.5-350M                        |0.7  |Chat                   |lfm1.0     |LiquidAI/LFM2.5-350M |
819 |Small|Qwen3-8B Q4_K_M                    |5.0  |Chat                   |apache-2.0 |Qwen/Qwen3-8B-GGUF |Qwen3-8B-Q4_K_M.gguf
820 |Lic  |NVIDIA-Nemotron-3-Super-120B-A12B-NVFP4|80.4 |Chat                   |nvidia-nemotron-open-m|nvidia/NVIDIA-Nemotron-3-Super-120B-A12B-NVFP4 |
823 |Small|DialoGPT-medium                    |5.4  |Chat                   |mit        |microsoft/DialoGPT-medium |
826 |Extra|MiMo-V2.5                          |315.7|Chat                   |mit        |XiaomiMiMo/MiMo-V2.5 |
828 |Lic  |NVIDIA-Nemotron-3-Super-120B-A12B-BF16|247.2|Chat                   |nvidia-nemotron-open-m|nvidia/NVIDIA-Nemotron-3-Super-120B-A12B-BF16 |
830 |Lic  |NVIDIA-Nemotron-3-Ultra-550B-A55B-NVFP4|352.4|Chat                   |openmdw-1.1|nvidia/NVIDIA-Nemotron-3-Ultra-550B-A55B-NVFP4 |
833 |Small|sd-vae-ft-mse                      |0.3  |Model                  |mit        |stabilityai/sd-vae-ft-mse |!*.bin
836 |Lic  |mbart-large-50-many-to-many-mmt    |2.4  |Translation            |unstated   |facebook/mbart-large-50-many-to-many-mmt |!*.bin;!*.h5;!*.msgpack;!*.ot
838 |Lic  |FastVLM-0.5B                       |1.5  |Chat                   |apple-amlr |apple/FastVLM-0.5B |!*.bin
839 |Lic  |LFM2.5-1.2B-Thinking               |2.3  |Chat                   |lfm1.0     |LiquidAI/LFM2.5-1.2B-Thinking |
842 |Lic  |Mistral-Small-Instruct-2409        |89.0 |Model                  |mrl        |mistralai/Mistral-Small-Instruct-2409 |
846 |Lic  |LFM2-8B-A1B                        |16.7 |Chat                   |lfm1.0     |LiquidAI/LFM2-8B-A1B |
848 |Lic  |LFM2-1.2B                          |2.3  |Chat                   |lfm1.0     |LiquidAI/LFM2-1.2B |
852 |Extra|Ministral-3-14B-Instruct-2512      |31.5 |Model                  |apache-2.0 |mistralai/Ministral-3-14B-Instruct-2512 |
854 |Small|m2m100_418M                        |3.9  |Model                  |mit        |facebook/m2m100_418M |
856 |Lic  |YuE2                               |13.1 |Model                  |cc-by-nc-4.0|Comfy-Org/YuE2 |
861 |Small|BiomedNLP-BiomedBERT-base-uncased-abstract-fulltext|0.9  |Language tool          |mit        |microsoft/BiomedNLP-BiomedBERT-base-uncased-abstract-fulltext |
865 |Lic  |LFM2.5-230M                        |0.5  |Chat                   |lfm1.0     |LiquidAI/LFM2.5-230M |
869 |Lic  |ERNIE-5.5-Flash-Base               |288.5|Chat                   |ernie-5.5-flash-base-m|baidu/ERNIE-5.5-Flash-Base |
870 |Small|stablelm-3b-4e1t                   |5.6  |Chat                   |cc-by-sa-4.0|stabilityai/stablelm-3b-4e1t |
871 |Lic  |Hy3-preview                        |597.6|Chat                   |other      |tencent/Hy3-preview |
872 |Extra|granite-4.0-h-small                |64.4 |Chat                   |apache-2.0 |ibm-granite/granite-4.0-h-small |
876 |Small|deberta-v3-large                   |3.2  |Language tool          |mit        |microsoft/deberta-v3-large |
883 |Small|SmolLM2-135M                       |0.3  |Chat                   |apache-2.0 |HuggingFaceTB/SmolLM2-135M |
886 |Extra|MiMo-7B-RL                         |15.7 |Chat                   |mit        |XiaomiMiMo/MiMo-7B-RL |
888 |Small|SmolLM-135M                        |0.5  |Chat                   |apache-2.0 |HuggingFaceTB/SmolLM-135M |!onnx/*
889 |Lic  |Ideogram-4                         |65.9 |Model                  |ideogram-non-commercia|Comfy-Org/Ideogram-4 |
890 |Lic  |codegeex4-all-9b                   |18.8 |Chat                   |codegeex4  |zai-org/codegeex4-all-9b |
892 |Lic  |NVIDIA-Nemotron-3.5-Lightning-30B-A3B-BF16|65.8 |Chat                   |openmdw-1.1|nvidia/NVIDIA-Nemotron-3.5-Lightning-30B-A3B-BF16 |
894 |Extra|granite-4.0-micro                  |6.8  |Chat                   |apache-2.0 |ibm-granite/granite-4.0-micro |
897 |Extra|moshiko-pytorch-bf16               |15.8 |Model                  |cc-by-4.0  |kyutai/moshiko-pytorch-bf16 |
898 |Lic  |glm-4v-9b                          |27.8 |Model                  |glm-4      |zai-org/glm-4v-9b |
899 |Lic  |LFM2-350M                          |0.7  |Chat                   |lfm1.0     |LiquidAI/LFM2-350M |
900 |Lic  |opt-125m                           |0.8  |Chat                   |other      |facebook/opt-125m |
901 |Lic  |stable-diffusion-3.5               |48.0 |Model                  |stabilityai-ai-communi|Comfy-Org/stable-diffusion-3.5 |
902 |Lic  |stablelm-zephyr-3b                 |5.6  |Chat                   |other      |stabilityai/stablelm-zephyr-3b |
904 |Extra|granite-4.1-8b                     |17.6 |Chat                   |apache-2.0 |ibm-granite/granite-4.1-8b |
905 |Small|SmolLM2-360M-Instruct              |0.7  |Chat                   |apache-2.0 |HuggingFaceTB/SmolLM2-360M-Instruct |!*.bin;!onnx/*
908 |Small|mdeberta-v3-base                   |3.4  |Language tool          |mit        |microsoft/mdeberta-v3-base |
915 |Small|MiniCPM5-1B Q4_K_M                 |0.7  |Chat                   |apache-2.0 |openbmb/MiniCPM5-1B-GGUF |MiniCPM5-1B-Q4_K_M.gguf
918 |Small|Qwen3-4B-Instruct-2507 Q4_K_M      |2.5  |Chat                   |apache-2.0 |unsloth/Qwen3-4B-Instruct-2507-GGUF |Qwen3-4B-Instruct-2507-Q4_K_M.gguf
921 |Extra|internlm3-8b-instruct              |17.6 |Chat                   |apache-2.0 |internlm/internlm3-8b-instruct |
925 |Extra|Wan2.1-FLF2V-14B-720P              |65.6 |Model                  |apache-2.0 |Wan-AI/Wan2.1-FLF2V-14B-720P |!*.pth

# --- More from official publishers: vision, images and video ---
594 |Extra|DeepSeek-V4.1-Flash-1017           |510.3|Vision chat            |mit        |deepseek-ai/DeepSeek-V4.1-Flash-1017 |
595 |Extra|DeepSeek-V4.1-Flash                |510.3|Vision chat            |mit        |deepseek-ai/DeepSeek-V4.1-Flash |
599 |Lic  |Janus-Pro-7B                       |14.8 |Multimodal             |deepseek   |deepseek-ai/Janus-Pro-7B |
601 |Lic  |stable-video-diffusion-img2vid-xt  |32.6 |Video                  |stable-video-diffusion|stabilityai/stable-video-diffusion-img2vid-xt |
605 |Lic  |sdxl-turbo                         |55.5 |Images                 |sai-nc-community|stabilityai/sdxl-turbo |
606 |Extra|Qwen3.5-9B                         |19.3 |Vision chat            |apache-2.0 |Qwen/Qwen3.5-9B |
608 |Lic  |LTX-Video                          |254.1|Video                  |other      |Lightricks/LTX-Video |
609 |Lic  |NemoChonk-Nano-95B-A7B-Preview     |63.3 |Vision chat            |mistral-5-ecosystem-op|mistralai/NemoChonk-Nano-95B-A7B-Preview |
610 |Lic  |HunyuanVideo                       |39.8 |Video                  |tencent-hunyuan-commun|tencent/HunyuanVideo |
612 |Lic  |SDXL-Lightning                     |49.5 |Images                 |openrail++ |ByteDance/SDXL-Lightning |
613 |Extra|gemma-4-E4B-it                     |16.0 |Multimodal             |apache-2.0 |google/gemma-4-E4B-it |
614 |Lic  |stable-diffusion-xl-refiner-1.0    |30.9 |Image editing          |openrail++ |stabilityai/stable-diffusion-xl-refiner-1.0 |
616 |Lic  |clip-vit-large-patch14             |1.7  |Image search           |unstated   |openai/clip-vit-large-patch14 |!*.bin;!*.h5;!*.msgpack
622 |Extra|gemma-4-12B-it                     |24.0 |Multimodal             |apache-2.0 |google/gemma-4-12B-it |
624 |Lic  |LTX-2                              |314.3|Video                  |ltx-2-community-licens|Lightricks/LTX-2 |
625 |Extra|Qwen2.5-VL-7B-Instruct             |16.6 |Vision chat            |apache-2.0 |Qwen/Qwen2.5-VL-7B-Instruct |
629 |Lic  |MiniMax-H3-Image                   |204.0|Images                 |minimax-h3-image-commu|MiniMaxAI/MiniMax-H3-Image |
631 |Small|bart-large-cnn                     |1.6  |Model                  |mit        |facebook/bart-large-cnn |!*.bin;!*.h5;!*.msgpack;!*.ot
632 |Small|bart-large-mnli                    |1.6  |Model                  |mit        |facebook/bart-large-mnli |!*.bin;!*.msgpack;!*.ot
636 |Extra|Wan2.1-T2V-14B                     |57.2 |Video                  |apache-2.0 |Wan-AI/Wan2.1-T2V-14B |!*.pth
638 |Small|PaddleOCR-VL                       |2.1  |Vision chat            |apache-2.0 |PaddlePaddle/PaddleOCR-VL |
640 |Small|GOT-OCR2_0                         |1.4  |Vision chat            |apache-2.0 |stepfun-ai/GOT-OCR2_0 |
644 |Small|blip-image-captioning-large        |1.9  |OCR / captions         |bsd-3-clause|Salesforce/blip-image-captioning-large |!*.bin;!*.h5
650 |Extra|Qwen3.5-4B                         |9.3  |Vision chat            |apache-2.0 |Qwen/Qwen3.5-4B |
653 |Lic  |MiniCPM-Llama3-V-2_5               |17.1 |Vision chat            |unstated   |openbmb/MiniCPM-Llama3-V-2_5 |
654 |Extra|diffusiongemma-26B-A4B-it          |51.7 |Vision chat            |apache-2.0 |google/diffusiongemma-26B-A4B-it |
656 |Lic  |Hyper-SD                           |27.7 |Images                 |unstated   |ByteDance/Hyper-SD |
657 |Extra|Wan2.2-Animate-14B                 |49.0 |Model                  |apache-2.0 |Wan-AI/Wan2.2-Animate-14B |!*.bin;!*.pth;!*.h5;!*.msgpack
658 |Lic  |MiniMax-M3                         |854.2|Vision chat            |minimax-community|MiniMaxAI/MiniMax-M3 |
659 |Lic  |stable-cascade                     |87.3 |Images                 |stable-cascade-nc-comm|stabilityai/stable-cascade |
661 |Small|granite-docling-258M               |0.5  |Vision chat            |apache-2.0 |ibm-granite/granite-docling-258M |
662 |Extra|Z-Image                            |20.5 |Images                 |apache-2.0 |Tongyi-MAI/Z-Image |
663 |Extra|MiniCPM-o-2_6                      |17.4 |Multimodal             |apache-2.0 |openbmb/MiniCPM-o-2_6 |
666 |Extra|gemma-4-E2B-it                     |10.3 |Multimodal             |apache-2.0 |google/gemma-4-E2B-it |
667 |Extra|BAGEL-7B-MoT                       |29.6 |Multimodal             |apache-2.0 |ByteDance-Seed/BAGEL-7B-MoT |
668 |Extra|MiniCPM-o-4_5                      |20.0 |Multimodal             |apache-2.0 |openbmb/MiniCPM-o-4_5 |
673 |Extra|GLM-Image                          |35.8 |Images                 |mit        |zai-org/GLM-Image |
674 |Extra|Qwen3.5-27B                        |55.6 |Vision chat            |apache-2.0 |Qwen/Qwen3.5-27B |
675 |Extra|Qwen3.6-35B-A3B-MTP Q4_K_M         |23.6 |Vision chat            |apache-2.0 |unsloth/Qwen3.6-35B-A3B-MTP-GGUF |Qwen3.6-35B-A3B-UD-Q4_K_M.gguf;mmproj-F16.gguf
676 |Lic  |stable-video-diffusion-img2vid     |32.6 |Video                  |stable-video-diffusion|stabilityai/stable-video-diffusion-img2vid |
677 |Lic  |clip-vit-base-patch32              |1.8  |Image search           |unstated   |openai/clip-vit-base-patch32 |
678 |Small|vit-base-patch16-224               |0.3  |Model                  |apache-2.0 |google/vit-base-patch16-224 |!*.bin;!*.h5;!*.msgpack
683 |Lic  |AnimateDiff-Lightning              |7.3  |Video                  |creativeml-openrail-m|ByteDance/AnimateDiff-Lightning |
692 |Extra|DeepSeek-V4-Flash-Vision-Exp       |167.8|Vision chat            |mit        |deepseek-ai/DeepSeek-V4-Flash-Vision-Exp |
693 |Small|blip-image-captioning-base         |2.0  |OCR / captions         |bsd-3-clause|Salesforce/blip-image-captioning-base |
694 |Small|Qwen3.5-0.8B                       |1.8  |Vision chat            |apache-2.0 |Qwen/Qwen3.5-0.8B |
696 |Small|MiniCPM-V-4.6                      |2.6  |Vision chat            |apache-2.0 |openbmb/MiniCPM-V-4.6 |
699 |Extra|Qianfan-OCR                        |9.5  |Vision chat            |apache-2.0 |baidu/Qianfan-OCR |
700 |Extra|Qwen3.5-35B-A3B Q4_K_M             |22.9 |Vision chat            |apache-2.0 |unsloth/Qwen3.5-35B-A3B-GGUF |Qwen3.5-35B-A3B-Q4_K_M.gguf;mmproj-F16.gguf
702 |Lic  |FLiTo                              |33.5 |3D                     |apple-amlr |apple/FLiTo |
716 |Extra|GLM-4.1V-9B-Thinking               |20.6 |Vision chat            |mit        |zai-org/GLM-4.1V-9B-Thinking |
720 |Lic  |Qwen2.5-VL-3B-Instruct             |7.5  |Vision chat            |qwen-research|Qwen/Qwen2.5-VL-3B-Instruct |
724 |Extra|Phi-3.5-vision-instruct            |8.3  |Vision chat            |mit        |microsoft/Phi-3.5-vision-instruct |
726 |Extra|MiniCPM-V-4_5                      |17.4 |Vision chat            |apache-2.0 |openbmb/MiniCPM-V-4_5 |
728 |Extra|GLM-4.5V                           |215.4|Vision chat            |mit        |zai-org/GLM-4.5V |
729 |Small|Wan2.1-T2V-1.3B                    |5.7  |Video                  |apache-2.0 |Wan-AI/Wan2.1-T2V-1.3B |!*.pth
731 |Extra|MiMo-V2.6-Distill-Qwen-9B          |18.8 |Vision chat            |mit        |XiaomiMiMo/MiMo-V2.6-Distill-Qwen-9B |
732 |Lic  |Flux-1-Dev                         |98.8 |Images                 |flux-1-dev-non-commerc|Comfy-Org/Flux-1-Dev |
733 |Lic  |CogVideoX-5b                       |21.5 |Video                  |other      |zai-org/CogVideoX-5b |
736 |Small|siglip-so400m-patch14-384          |3.5  |Image search           |apache-2.0 |google/siglip-so400m-patch14-384 |
748 |Extra|MiniCPM-V-4.7-35B-A3B              |70.4 |Vision chat            |apache-2.0 |openbmb/MiniCPM-V-4.7-35B-A3B |
750 |Lic  |HunyuanOCR                         |4.6  |Vision chat            |tencent-hunyuan-commun|tencent/HunyuanOCR |
752 |Small|PaddleOCR-VL-1.5                   |1.9  |Vision chat            |apache-2.0 |PaddlePaddle/PaddleOCR-VL-1.5 |
753 |Extra|GLM-4.6V-Flash                     |20.6 |Vision chat            |mit        |zai-org/GLM-4.6V-Flash |
755 |Extra|UI-TARS-1.5-7B                     |33.2 |Vision chat            |apache-2.0 |ByteDance-Seed/UI-TARS-1.5-7B |
758 |Extra|Wan2.1-I2V-14B-720P                |65.6 |Video                  |apache-2.0 |Wan-AI/Wan2.1-I2V-14B-720P |!*.pth
766 |Lic  |LTX-2.3 Q4_K_M                     |14.3 |Video                  |ltx-2-community-licens|unsloth/LTX-2.3-GGUF |ltx-2.3-22b-dev-Q4_K_M.gguf
767 |Small|SmolVLM-Instruct                   |4.5  |Vision chat            |apache-2.0 |HuggingFaceTB/SmolVLM-Instruct |!onnx/*
768 |Lic  |LFM3-Omni-2B                       |4.5  |Multimodal             |lfm1.0     |LiquidAI/LFM3-Omni-2B |
769 |Small|PaddleOCR-VL-1.6                   |1.9  |Vision chat            |apache-2.0 |PaddlePaddle/PaddleOCR-VL-1.6 |
774 |Lic  |DepthPro                           |1.9  |Depth                  |apple-amlr |apple/DepthPro |
775 |Extra|gemma-4-E4B                        |16.0 |Multimodal             |apache-2.0 |google/gemma-4-E4B |
777 |Extra|Molmo-7B-D-0924                    |32.1 |Vision chat            |apache-2.0 |allenai/Molmo-7B-D-0924 |
780 |Extra|Qwen3-VL-4B-Instruct               |8.9  |Vision chat            |apache-2.0 |Qwen/Qwen3-VL-4B-Instruct |
781 |Lic  |jina-embeddings-v4                 |7.9  |Model                  |unstated   |jinaai/jina-embeddings-v4 |
782 |Small|Qwen3.5-2B                         |4.6  |Vision chat            |apache-2.0 |Qwen/Qwen3.5-2B |
785 |Small|Qwen2-VL-2B-Instruct               |4.4  |Vision chat            |apache-2.0 |Qwen/Qwen2-VL-2B-Instruct |
786 |Small|trocr-base-handwritten             |1.3  |OCR / captions         |mit        |microsoft/trocr-base-handwritten |!*.bin
787 |Extra|Wan2.1-VACE-14B                    |63.3 |Video                  |apache-2.0 |Wan-AI/Wan2.1-VACE-14B |!*.pth
788 |Small|resnet-50                          |0.1  |Model                  |apache-2.0 |microsoft/resnet-50 |!*.bin;!*.h5;!*.msgpack
791 |Small|Qwen3-VL-2B-Instruct               |4.3  |Vision chat            |apache-2.0 |Qwen/Qwen3-VL-2B-Instruct |
793 |Extra|Wan2.2-S2V-14B                     |34.8 |Video                  |apache-2.0 |Wan-AI/Wan2.2-S2V-14B |!*.bin;!*.pth;!*.msgpack
798 |Lic  |Qwen-Image-2.1 Q4_K_M              |4.2  |Images                 |qwen-research|unsloth/Qwen-Image-2.1-GGUF |qwen-image-2.1-Q4_K_M.gguf
800 |Lic  |d1-3B                              |6.3  |Vision chat            |lfm1.0     |LiquidAI/d1-3B |
801 |Lic  |Timestral-209M                     |0.8  |Forecasting            |other      |mistralai/Timestral-209M |
807 |Lic  |sd-turbo                           |13.0 |Images                 |unstated   |stabilityai/sd-turbo |
809 |Lic  |MiniMax-H3 Q4_K_M                  |18.2 |Chat                   |minimax-h3-community-l|unsloth/MiniMax-H3-GGUF |qwen3vl_32b_minimax_h3-Q4_K_M.gguf
811 |Lic  |Qwen3.8-Flash-Next-NVFP4           |132.7|Vision chat            |nvidia-open-model-lice|nvidia/Qwen3.8-Flash-Next-NVFP4 |
813 |Extra|ERNIE-4.5-VL-28B-A3B-Thinking      |59.4 |Vision chat            |apache-2.0 |baidu/ERNIE-4.5-VL-28B-A3B-Thinking |
816 |Lic  |Nemotron-3-Nano-Omni-30B-A3B-Reasoning-BF16|66.1 |Multimodal             |nvidia-open-model-agre|nvidia/Nemotron-3-Nano-Omni-30B-A3B-Reasoning-BF16 |
821 |Extra|blip2-opt-2.7b                     |15.0 |Vision chat            |mit        |Salesforce/blip2-opt-2.7b |!*.bin
824 |Lic  |Sharp                              |2.8  |3D                     |apple-amlr |apple/Sharp |
825 |Small|table-transformer-detection        |0.1  |Object detection       |mit        |microsoft/table-transformer-detection |!*.bin
827 |Small|BiomedCLIP-PubMedBERT_256-vit_base_patch16_224|0.8  |Image search           |mit        |microsoft/BiomedCLIP-PubMedBERT_256-vit_base_patch16_224 |
829 |Small|SmolVLM-256M-Instruct              |0.5  |Vision chat            |apache-2.0 |HuggingFaceTB/SmolVLM-256M-Instruct |!onnx/*
832 |Extra|Qwen-Image-2512 Q4_K_M             |13.3 |Images                 |apache-2.0 |unsloth/Qwen-Image-2512-GGUF |qwen-image-2512-Q4_K_M.gguf
834 |Extra|Step3-VL-10B                       |20.4 |Vision chat            |apache-2.0 |stepfun-ai/Step3-VL-10B |
835 |Extra|InternVL-Chat-V1-5                 |51.0 |Vision chat            |mit        |OpenGVLab/InternVL-Chat-V1-5 |
841 |Extra|GLM-4.6V                           |215.4|Vision chat            |mit        |zai-org/GLM-4.6V |
843 |Lic  |FLUX.2-klein-9B Q4_K_M             |5.7  |Image editing          |flux-non-commercial-li|unsloth/FLUX.2-klein-9B-GGUF |flux-2-klein-9b-Q4_K_M.gguf
845 |Extra|CogVideoX-2b                       |13.8 |Video                  |apache-2.0 |zai-org/CogVideoX-2b |
847 |Extra|SCAIL-2                            |82.5 |Video                  |mit        |zai-org/SCAIL-2 |
849 |Lic  |d1-2B                              |3.9  |Vision chat            |lfm1.0     |LiquidAI/d1-2B |
851 |Extra|Comfy-Tatami                       |29.9 |Image editing          |apache-2.0 |Comfy-Org/Comfy-Tatami |
857 |Lic  |Hunyuan3D-2mv                      |29.6 |3D                     |tencent-hunyuan-commun|tencent/Hunyuan3D-2mv |
859 |Extra|SmolVLM2-2.2B-Instruct             |9.0  |Vision chat            |apache-2.0 |HuggingFaceTB/SmolVLM2-2.2B-Instruct |
863 |Lic  |CogVideoX-5b-I2V                   |21.6 |Video                  |other      |zai-org/CogVideoX-5b-I2V |
864 |Extra|Wan2.2-I2V-A14B-Diffusers          |126.2|Video                  |apache-2.0 |Wan-AI/Wan2.2-I2V-A14B-Diffusers |
866 |Lic  |LFM3-VL-2B                         |3.9  |Vision chat            |lfm1.0     |LiquidAI/LFM3-VL-2B |
867 |Extra|Flux-1-Schnell                     |41.0 |Images                 |apache-2.0 |Comfy-Org/Flux-1-Schnell |
868 |Lic  |LFM2.5-VL-1.6B                     |3.2  |Vision chat            |lfm1.0     |LiquidAI/LFM2.5-VL-1.6B |
875 |Lic  |clip-vit-large-patch14-336         |3.4  |Image search           |unstated   |openai/clip-vit-large-patch14-336 |
878 |Small|shap-e                             |4.9  |Model                  |mit        |openai/shap-e |
880 |Lic  |fasttext-language-identification   |1.2  |Model                  |cc-by-nc-4.0|facebook/fasttext-language-identification |
881 |Lic  |MiniMax-VL-01                      |915.4|Vision chat            |unstated   |MiniMaxAI/MiniMax-VL-01 |
884 |Small|SmolVLM2-256M-Video-Instruct       |1.0  |Vision chat            |apache-2.0 |HuggingFaceTB/SmolVLM2-256M-Video-Instruct |!onnx/*
885 |Lic  |LFM3-Audio-2B                      |4.2  |Multimodal             |lfm1.0     |LiquidAI/LFM3-Audio-2B |
887 |Extra|MiniCPM-V-4                        |8.1  |Vision chat            |apache-2.0 |openbmb/MiniCPM-V-4 |
891 |Extra|Qwen3.6-27B-NVFP4                  |23.4 |Vision chat            |apache-2.0 |unsloth/Qwen3.6-27B-NVFP4 |
893 |Small|granite-docling-v2-500m            |1.2  |Vision chat            |apache-2.0 |ibm-granite/granite-docling-v2-500m |
895 |Extra|Intern-S1-Pro                      |919.3|Vision chat            |apache-2.0 |internlm/Intern-S1-Pro |
896 |Extra|Step-Audio-2-mini                  |17.9 |Multimodal             |apache-2.0 |stepfun-ai/Step-Audio-2-mini |
906 |Extra|Intern-S1                          |481.4|Vision chat            |apache-2.0 |internlm/Intern-S1 |
907 |Extra|gemma-4-26B-A4B-it-qat-q4_0 Q4_0   |15.6 |Vision chat            |apache-2.0 |google/gemma-4-26B-A4B-it-qat-q4_0-gguf |gemma-4-26B_q4_0-it.gguf;gemma-4-26B-it-mmproj.gguf
910 |Small|bge-reranker-base                  |1.1  |Model                  |mit        |BAAI/bge-reranker-base |!*.bin;!onnx/*
911 |Lic  |Kumo-Tabular                       |2.4  |Model                  |openmdw-1.1|nvidia/Kumo-Tabular |
912 |Extra|Wan2.1-I2V-14B-480P                |65.6 |Video                  |apache-2.0 |Wan-AI/Wan2.1-I2V-14B-480P |!*.pth
913 |Extra|Qwen3-VL-8B-Instruct Q4_K_M        |6.2  |Vision chat            |apache-2.0 |Qwen/Qwen3-VL-8B-Instruct-GGUF |Qwen3VL-8B-Instruct-Q4_K_M.gguf;mmproj-Qwen3VL-8B-Instruct-F16.gguf
920 |Lic  |LFM2.5-VL-450M                     |0.9  |Vision chat            |lfm1.0     |LiquidAI/LFM2.5-VL-450M |
922 |Small|MiniCPM-V-4.7-1B                   |3.1  |Vision chat            |apache-2.0 |openbmb/MiniCPM-V-4.7-1B |
923 |Small|table-transformer-structure-recognition|0.1  |Object detection       |mit        |microsoft/table-transformer-structure-recognition |!*.bin
924 |Lic  |LFM2.5-VL-3B                       |6.3  |Vision chat            |lfm1.0     |LiquidAI/LFM2.5-VL-3B |

# --- More from official publishers: speech, audio, search ---
623 |Extra|whisper-large-v2                   |6.2  |Speech to text         |apache-2.0 |openai/whisper-large-v2 |!*.bin;!*.h5;!*.msgpack
635 |Extra|Phi-4-multimodal-instruct          |12.9 |Speech to text         |mit        |microsoft/Phi-4-multimodal-instruct |
637 |Small|parakeet-tdt-0.6b-v2               |2.5  |Speech to text         |cc-by-4.0  |nvidia/parakeet-tdt-0.6b-v2 |
639 |Lic  |MiniMax-Music3                     |57.4 |Audio                  |unstated   |MiniMaxAI/MiniMax-Music3 |
647 |Small|paraphrase-multilingual-MiniLM-L12-v2|1.0  |Embeddings             |apache-2.0 |sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2 |!*.h5;!onnx/*;!openvino/*
660 |Lic  |nemotron-3.5-asr-streaming-0.6b    |4.9  |Speech to text         |openmdw-1.1|nvidia/nemotron-3.5-asr-streaming-0.6b |!*.gguf
669 |Lic  |jina-embeddings-v3                 |1.2  |Embeddings             |cc-by-nc-4.0|jinaai/jina-embeddings-v3 |!*.bin;!onnx/*
679 |Lic  |seamless-m4t-v2-large              |9.3  |Speech to text         |cc-by-nc-4.0|facebook/seamless-m4t-v2-large |!*.pt
704 |Small|speecht5_tts                       |0.6  |Text to speech         |mit        |microsoft/speecht5_tts |
723 |Small|jina-embeddings-v2-base-en         |1.1  |Embeddings             |apache-2.0 |jinaai/jina-embeddings-v2-base-en |!*.onnx
734 |Extra|Fun-CosyVoice3-0.5B-2512           |9.7  |Text to speech         |apache-2.0 |FunAudioLLM/Fun-CosyVoice3-0.5B-2512 |
745 |Small|bge-large-zh-v1.5                  |1.3  |Embeddings             |mit        |BAAI/bge-large-zh-v1.5 |
746 |Small|multilingual-e5-large-instruct     |1.1  |Embeddings             |mit        |intfloat/multilingual-e5-large-instruct |!onnx/*
747 |Small|whisper-small                      |1.0  |Speech to text         |apache-2.0 |openai/whisper-small |!*.bin;!*.h5;!*.msgpack
770 |Small|nomic-embed-text-v1                |0.5  |Embeddings             |apache-2.0 |nomic-ai/nomic-embed-text-v1 |!*.bin;!onnx/*
776 |Extra|e5-mistral-7b-instruct             |28.6 |Embeddings             |mit        |intfloat/e5-mistral-7b-instruct |
778 |Extra|whisper-large                      |6.2  |Speech to text         |apache-2.0 |openai/whisper-large |!*.bin;!*.h5;!*.msgpack
779 |Extra|Voxtral-Small-24B-2507             |97.1 |Model                  |apache-2.0 |mistralai/Voxtral-Small-24B-2507 |
784 |Lic  |musicgen-small                     |2.4  |Audio                  |cc-by-nc-4.0|facebook/musicgen-small |!*.bin
789 |Lic  |SenseVoiceSmall                    |0.9  |Speech to text         |model-license|FunAudioLLM/SenseVoiceSmall |
790 |Lic  |NV-Embed-v2                        |15.7 |Embeddings             |cc-by-nc-4.0|nvidia/NV-Embed-v2 |
795 |Small|nomic-embed-text-v2-moe            |1.9  |Embeddings             |apache-2.0 |nomic-ai/nomic-embed-text-v2-moe |
799 |Small|paraphrase-multilingual-mpnet-base-v2|2.2  |Embeddings             |apache-2.0 |sentence-transformers/paraphrase-multilingual-mpnet-base-v2 |!*.h5;!onnx/*;!openvino/*
810 |Small|bge-reranker-large                 |2.3  |Embeddings             |mit        |BAAI/bge-reranker-large |!*.bin;!onnx/*
812 |Small|bge-base-en-v1.5                   |0.4  |Embeddings             |mit        |BAAI/bge-base-en-v1.5 |!*.bin;!onnx/*
815 |Small|whisper-tiny                       |0.2  |Speech to text         |apache-2.0 |openai/whisper-tiny |!*.bin;!*.h5;!*.msgpack
818 |Small|multilingual-e5-small              |1.0  |Embeddings             |mit        |intfloat/multilingual-e5-small |!onnx/*;!openvino/*
822 |Extra|canary-1b-v2                       |10.3 |Speech to text         |cc-by-4.0  |nvidia/canary-1b-v2 |
831 |Small|vit-base-patch16-224-in21k         |0.3  |Model                  |apache-2.0 |google/vit-base-patch16-224-in21k |!*.bin;!*.h5;!*.msgpack
837 |Small|wav2vec2-base-960h                 |0.4  |Speech to text         |apache-2.0 |facebook/wav2vec2-base-960h |!*.bin;!*.h5
840 |Small|multilingual-e5-base               |2.2  |Embeddings             |mit        |intfloat/multilingual-e5-base |!onnx/*;!openvino/*
844 |Small|GLM-ASR-Nano-2512                  |4.5  |Speech to text         |mit        |zai-org/GLM-ASR-Nano-2512 |
850 |Lic  |jina-reranker-v2-base-multilingual |0.6  |Reranker               |cc-by-nc-4.0|jinaai/jina-reranker-v2-base-multilingual |!*.bin;!onnx/*
853 |Small|LaBSE                              |1.9  |Embeddings             |apache-2.0 |sentence-transformers/LaBSE |!*.bin;!*.h5;!*.msgpack;!onnx/*
855 |Small|mimi                               |0.4  |Embeddings             |cc-by-4.0  |kyutai/mimi |
858 |Small|harrier-oss-v1-0.6b                |1.2  |Embeddings             |mit        |microsoft/harrier-oss-v1-0.6b |
860 |Lic  |jina-clip-v2                       |1.7  |Embeddings             |cc-by-nc-4.0|jinaai/jina-clip-v2 |!*.bin;!onnx/*
862 |Small|all-MiniLM-L12-v2                  |0.3  |Embeddings             |apache-2.0 |sentence-transformers/all-MiniLM-L12-v2 |!*.ot;!onnx/*;!openvino/*
873 |Small|whisper-base                       |0.3  |Speech to text         |apache-2.0 |openai/whisper-base |!*.bin;!*.h5;!*.msgpack
874 |Small|whisper-medium                     |3.1  |Speech to text         |apache-2.0 |openai/whisper-medium |!*.bin;!*.h5;!*.msgpack
877 |Lic  |SFR-Embedding-Mistral              |14.3 |Embeddings             |cc-by-nc-4.0|Salesforce/SFR-Embedding-Mistral |
879 |Lic  |codebert-base                      |2.0  |Embeddings             |unstated   |microsoft/codebert-base |
882 |Small|e5-large-v2                        |2.7  |Embeddings             |mit        |intfloat/e5-large-v2 |!onnx/*;!openvino/*
903 |Small|jina-clip-v1                       |0.9  |Embeddings             |apache-2.0 |jinaai/jina-clip-v1 |!*.bin;!onnx/*
909 |Small|granite-4.0-1b-speech              |4.6  |Speech to text         |apache-2.0 |ibm-granite/granite-4.0-1b-speech |
914 |Small|jina-embeddings-v2-base-zh         |0.3  |Embeddings             |apache-2.0 |jinaai/jina-embeddings-v2-base-zh |!*.bin;!onnx/*
916 |Small|Fun-ASR-Nano-2512                  |2.1  |Speech to text         |apache-2.0 |FunAudioLLM/Fun-ASR-Nano-2512 |
917 |Small|w2v-bert-2.0                       |2.3  |Embeddings             |mit        |facebook/w2v-bert-2.0 |!*.pt
919 |Small|modernbert-embed-base              |0.6  |Embeddings             |apache-2.0 |nomic-ai/modernbert-embed-base |!onnx/*

# --- More uncensored and abliterated ---
422 |Extra|Qwen3.6-35B-A3B-Uncensored-HauhauCS-Aggressive Q4_K_M|22.1 |Uncensored             |apache-2.0 |HauhauCS/Qwen3.6-35B-A3B-Uncensored-HauhauCS-Aggressive |Qwen3.6-35B-A3B-Uncensored-HauhauCS-Aggressive-Q4_K_M.gguf;mmproj-Qwen3.6-35B-A3B-Uncensored-HauhauCS-Aggressive-f16.gguf
423 |Extra|Qwen3.8-27B-TURBO-Fable-Cold-Fusion-735-882-Heretic-Unce Q4_K_M|19.0 |Abliterated            |apache-2.0 |DavidAU/Qwen3.8-27B-TURBO-Fable-Cold-Fusion-735-882-Heretic-Uncensored-NEO-CODER-MAX-MTP-GGUF |Qwen3.8-27B-TurboFCFusion-735-882-Here-Uncen-NEO-CODER-MAX-Q4_K_M.gguf;mmproj-F16.gguf
424 |Extra|Qwen3.5-9B-Uncensored-HauhauCS-Aggressive Q4_K_M|6.5  |Uncensored             |apache-2.0 |HauhauCS/Qwen3.5-9B-Uncensored-HauhauCS-Aggressive |Qwen3.5-9B-Uncensored-HauhauCS-Aggressive-Q4_K_M.gguf;mmproj-Qwen3.5-9B-Uncensored-HauhauCS-Aggressive-BF16.gguf
425 |Extra|Qwen3.6-27B-Fable-Fusion-711-Uncensored-Heretic-NM-DAU-N Q4_K_M|19.0 |Abliterated            |apache-2.0 |DavidAU/Qwen3.6-27B-Fable-Fusion-711-Uncensored-Heretic-NM-DAU-NEO-MAX-MTP-GGUF |Qwen3.6-27B-Fable-Fus-711-UnHeretic-NM-DAU-NEO-MAX-NEO-Q4_K_M.gguf;mmproj-F16.gguf
426 |Extra|Qwen3.5-9B-The-Defiant-Fable-Uncensored-Heretic-NEO-IMAT Q4_K_M|7.7  |Abliterated            |apache-2.0 |DavidAU/Qwen3.5-9B-The-Defiant-Fable-Uncensored-Heretic-NEO-IMATRIX-MAX-MTP-GGUF |Qwen3.5-9B-The-Defiant-Fable-Uncnr-Heretic-NEO-MAX-Q4_K_M.gguf;mmproj-F16.gguf
427 |Extra|Gemma-4-E4B-Uncensored-HauhauCS-Aggressive Q4_K_M|6.3  |Uncensored             |gemma      |HauhauCS/Gemma-4-E4B-Uncensored-HauhauCS-Aggressive |Gemma-4-E4B-Uncensored-HauhauCS-Aggressive-Q4_K_M.gguf;mmproj-Gemma-4-E4B-Uncensored-HauhauCS-Aggressive-f16.gguf
428 |Extra|Qwen3.5-35B-A3B-Uncensored-HauhauCS-Aggressive Q4_K_M|22.1 |Uncensored             |apache-2.0 |HauhauCS/Qwen3.5-35B-A3B-Uncensored-HauhauCS-Aggressive |Qwen3.5-35B-A3B-Uncensored-HauhauCS-Aggressive-Q4_K_M.gguf;mmproj-Qwen3.5-35B-A3B-Uncensored-HauhauCS-Aggressive-f16.gguf
429 |Extra|Qwen3.8-Flash-Next-GSQ-RCO-abliterated IQ3_S|84.8 |Abliterated            |apache-2.0 |SC117/Qwen3.8-Flash-Next-GSQ-RCO-abliterated-GGUF |IQ3_S/Qwen3.8-Flash-Next-GSQ-RCO-abliterated-IQ3_S-0*-of-*.gguf;mmproj-Qwen3.8-Flash-Next-BF16.gguf
430 |Extra|supergemma4-26b-uncensored-v2 Q4_K_M|16.8 |Uncensored             |gemma      |Jiunsong/supergemma4-26b-uncensored-gguf-v2 |supergemma4-26b-uncensored-fast-v2-Q4_K_M.gguf
431 |Small|Qwen3.5-4B-Uncensored-HauhauCS-Aggressive Q4_K_M|3.4  |Uncensored             |apache-2.0 |HauhauCS/Qwen3.5-4B-Uncensored-HauhauCS-Aggressive |Qwen3.5-4B-Uncensored-HauhauCS-Aggressive-Q4_K_M.gguf;mmproj-Qwen3.5-4B-Uncensored-HauhauCS-Aggressive-BF16.gguf
432 |Extra|Qwen3.6-40B-Claude-4.6-Opus-Deckard-Heretic-Uncensored-T Q4_K_M|25.2 |Abliterated            |apache-2.0 |DavidAU/Qwen3.6-40B-Claude-4.6-Opus-Deckard-Heretic-Uncensored-Thinking-NEO-CODE-Di-IMatrix-MAX-GGUF |Qwen3.6-40B-Deck-Opus-NEO-CODE-HERE-2T-OT-Q4_K_M.gguf;mmproj-F16.gguf
434 |Extra|Muse-Glimmer-1.5-30B-Uncensored Q4_K_M|20.8 |Uncensored             |apache-2.0 |AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF |Muse-Glimmer-1.5-30B-Uncensored-Q4_K_M.gguf;mmproj-Muse-Glimmer-1.5-30B-Uncensored-F16.gguf
435 |Small|DeepSeek-V4-Pro-Qwen3.5-4B-UNCENSORED-heretic Q4_K_M|3.5  |Abliterated            |apache-2.0 |mradermacher/DeepSeek-V4-Pro-Qwen3.5-4B-UNCENSORED-heretic-GGUF |DeepSeek-V4-Pro-Qwen3.5-4B-UNCENSORED-heretic.Q4_K_M.gguf;DeepSeek-V4-Pro-Qwen3.5-4B-UNCENSORED-heretic.mmproj-f16.gguf
436 |Extra|Qwen3.6-27B-Uncensored-HauhauCS-Aggressive Q4_K|18.5 |Uncensored             |apache-2.0 |HauhauCS/Qwen3.6-27B-Uncensored-HauhauCS-Aggressive |Qwen3.6-27B-Uncensored-HauhauCS-Aggressive-Q4_K_P.gguf;mmproj-Qwen3.6-27B-Uncensored-HauhauCS-Aggressive-f16.gguf
437 |Extra|Llama-3.2-8X3B-MOE-Dark-Champion-Instruct-uncensored-abl Q4_K_M|11.3 |Abliterated            |apache-2.0 |DavidAU/Llama-3.2-8X3B-MOE-Dark-Champion-Instruct-uncensored-abliterated-18.4B-GGUF |L3.2-8X3B-MOE-Dark-Champion-Inst-18.4B-uncen-ablit_D_AU-Q4_k_m.gguf
438 |Extra|Qwen4-35B-A3B-Uncensored Q4_K_M    |36.9 |Uncensored             |apache-2.0 |OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF |Qwen4-35B-A3B-Uncensored-Q4_K_M.gguf;mmproj-Qwen4-35B-A3B-Uncensored-BF16.gguf
439 |Extra|Gemma4-12B-QAT-Uncensored-HauhauCS-Balanced Q4_K_M|7.6  |Uncensored             |gemma      |HauhauCS/Gemma4-12B-QAT-Uncensored-HauhauCS-Balanced |Gemma4-12B-QAT-Uncensored-HauhauCS-Balanced-Q4_K_M.gguf;mmproj-Gemma4-12B-QAT-Uncensored-HauhauCS-Balanced-BF16.gguf
440 |Extra|Qwen4-35B-A3B-Uncensored-Heretic-v3 Q4_K_XL|37.1 |Abliterated            |apache-2.0 |OS-Software/Qwen4-35B-A3B-Uncensored-Heretic-v3-GGUF |Qwen4-35B-A3B-Uncensored-Heretic-v3-UD-Q4_K_XL-0*-of-*.gguf;mmproj-Qwen4-35B-A3B-BF16.gguf
441 |Extra|OpenAi-GPT-oss-20b-abliterated-uncensored-NEO-Imatrix Q8_0|22.1 |Abliterated            |apache-2.0 |DavidAU/OpenAi-GPT-oss-20b-abliterated-uncensored-NEO-Imatrix-gguf |OpenAI-20B-NEOPlus-Uncensored-Q8_0.gguf
442 |Extra|GLM-4.7-Flash-Uncensored-Heretic-NEO-CODE-Imatrix-MAX Q4_K_M|18.5 |Abliterated            |mit        |DavidAU/GLM-4.7-Flash-Uncensored-Heretic-NEO-CODE-Imatrix-MAX-GGUF |GLM-4.7-Flash-Uncen-Hrt-NEO-CODE-MAX-imat-D_AU-Q4_K_M.gguf
443 |Extra|Gemma4-26B-A4B-QAT-Uncensored-HauhauCS-Balanced-MTP Q4_K_M|18.0 |Uncensored             |gemma      |HauhauCS/Gemma4-26B-A4B-QAT-Uncensored-HauhauCS-Balanced-MTP |Gemma4-26B-A4B-QAT-Uncensored-HauhauCS-Balanced-Q4_K_M.gguf;mmproj-Gemma4-26B-A4B-QAT-Uncensored-HauhauCS-Balanced-BF16.gguf
444 |Extra|DeepSeek-V4-Pro-Qwen3.5-9B-UNCENSORED-heretic Q4_K_M|6.7  |Abliterated            |apache-2.0 |mradermacher/DeepSeek-V4-Pro-Qwen3.5-9B-UNCENSORED-heretic-GGUF |DeepSeek-V4-Pro-Qwen3.5-9B-UNCENSORED-heretic.Q4_K_M.gguf;DeepSeek-V4-Pro-Qwen3.5-9B-UNCENSORED-heretic.mmproj-f16.gguf
445 |Extra|Qwen3.6-27B-Heretic-Uncensored-FINETUNE-NEO-CODE-Di-IMat Q4_K_M|17.8 |Abliterated            |apache-2.0 |DavidAU/Qwen3.6-27B-Heretic-Uncensored-FINETUNE-NEO-CODE-Di-IMatrix-MAX-GGUF |Qwen3.6-27B-NEO-CODE-HERE-2T-OT-Q4_K_M.gguf;mmproj-F16.gguf
446 |Small|LFM3-1.7B-Uncensored Q4_K_M        |1.1  |Uncensored             |lfm-open-license-v1.0|AtomicChat/LFM3-1.7B-Uncensored-GGUF |LFM3-1.7B-Uncensored-AD-Q4_K_M.gguf
447 |Extra|Qwen4-35B-A3B-GSQ-RCO-Uncensored IQ3_S|29.0 |Uncensored             |apache-2.0 |alesha-pro/Qwen4-35B-A3B-GSQ-RCO-Uncensored-GGUF |Qwen4-35B-A3B-GSQ-RCO-IQ3_S-0*-of-*.gguf;ngram/Qwen4-35B-A3B-ngram-IQ4_NL.gguf;mmproj-F16.gguf
448 |Small|Gemma-4-E2B-Uncensored-HauhauCS-Aggressive Q4_K|4.4  |Uncensored             |gemma      |HauhauCS/Gemma-4-E2B-Uncensored-HauhauCS-Aggressive |Gemma-4-E2B-Uncensored-HauhauCS-Aggressive-Q4_K_P.gguf;mmproj-Gemma-4-E2B-Uncensored-HauhauCS-Aggressive-f16.gguf
449 |Extra|Qwen3.5-27B-Uncensored-HauhauCS-Aggressive Q4_K_M|17.5 |Uncensored             |apache-2.0 |HauhauCS/Qwen3.5-27B-Uncensored-HauhauCS-Aggressive |Qwen3.5-27B-Uncensored-HauhauCS-Aggressive-Q4_K_M.gguf;mmproj-Qwen3.5-27B-Uncensored-HauhauCS-Aggressive-f16.gguf
451 |Extra|Gemma4-26B-A4B-Uncensored-HauhauCS-Balanced Q4_K_M|18.0 |Uncensored             |apache-2.0 |HauhauCS/Gemma4-26B-A4B-Uncensored-HauhauCS-Balanced |Gemma4-26B-A4B-Uncensored-HauhauCS-Balanced-Q4_K_M.gguf;mmproj-Gemma4-26B-A4B-Uncensored-HauhauCS-Balanced-f16.gguf
452 |Extra|Qwen3.8-Flash-Next-abliterated-GSQ-RCO-Strata IQ3_XXS|76.7 |Abliterated            |qwen-community-license|alesha-pro/Qwen3.8-Flash-Next-abliterated-GSQ-RCO-Strata-GGUF |IQ3_XXS/Qwen3.8-Flash-Next-GSQ-RCO-IQ3_XXS-0*-of-*.gguf;mmproj-Qwen3.8-Flash-Next-BF16.gguf
453 |Extra|Huihui-Qwythos-9B-Claude-Mythos-5-1M-abliterated Q4_K|6.7  |Abliterated            |apache-2.0 |huihui-ai/Huihui-Qwythos-9B-Claude-Mythos-5-1M-abliterated-GGUF |Huihui-Qwythos-9B-Claude-Mythos-5-1M-abliterated-Q4_K.gguf;mmproj-model-bf16.gguf
454 |Extra|Qwen4-35B-A3B-Uncensored-HauhauCS-Balanced Q4_K|45.1 |Uncensored             |apache-2.0 |HauhauCS/Qwen4-35B-A3B-Uncensored-HauhauCS-Balanced |Qwen4-35B-A3B-Uncensored-HauhauCS-Balanced-Q4_K_P.gguf;mmproj-Qwen4-35B-A3B-Uncensored-HauhauCS-Balanced-f16.gguf
455 |Extra|Crow-9B-HERETIC-4.6 Q4_K_M         |6.5  |Abliterated            |apache-2.0 |Crownelius/Crow-9B-HERETIC-4.6 |Qwen3.5-9B-heretic-v2.Q4_K_M.gguf;Qwen3.5-9B-heretic-v2.BF16-mmproj.gguf
456 |Extra|Qwen3.8-Flash-Next-Abliterated-Uncensored-Turbo-Brillian IQ4_XS|94.6 |Abliterated            |apache-2.0 |DavidAU/Qwen3.8-Flash-Next-Abliterated-Uncensored-Turbo-Brilliance-V2.0-50x-GSQ-RCO-GGUF |Qwen3.8-Flash-Next-abliterated-UD-IQ4_XS-0*-of-*.gguf;mmproj-Qwen3.8-Flash-Next-BF16.gguf
457 |Extra|Qwen3.8-27B-ABLITERATED Q4_K_M     |17.7 |Abliterated            |apache-2.0 |Blackfrost-AI/Qwen3.8-27B-ABLITERATED-GGUF |Qwen3.8-27B-ABLITERATED-Q4_K_M.gguf;mmproj-Qwen3.8-27B-ABLITERATED-F16.gguf
458 |Small|Llama-3-8B-Lexi-Uncensored Q4_K_M  |4.9  |Uncensored             |license    |Orenguteng/Llama-3-8B-Lexi-Uncensored-GGUF |Lexi-Llama-3-8B-Uncensored_Q4_K_M.gguf
459 |Small|Meta-Llama-3.1-8B-Instruct-abliterated Q4_K_M|4.9  |Abliterated            |llama3.1   |mlabonne/Meta-Llama-3.1-8B-Instruct-abliterated-GGUF |meta-llama-3.1-8b-instruct-abliterated.Q4_K_M.gguf
460 |Extra|gemma-3-27b-it-abliterated Q4_K_M  |17.4 |Abliterated            |gemma      |mlabonne/gemma-3-27b-it-abliterated-GGUF |gemma-3-27b-it-abliterated.q4_k_m.gguf;mmproj-mlabonne_gemma-3-27b-it-abliterated-f16.gguf
461 |Extra|Qwen3.8-27B-TWIN-TURBO-Fable-Cold-Fusion-709-L-Uncensore Q4_K_M|17.5 |Uncensored             |apache-2.0 |DavidAU/Qwen3.8-27B-TWIN-TURBO-Fable-Cold-Fusion-709-L-Uncensored-NM-DAU-NEO-MTP-GGUF |Qwen3.8-27B-TTURBO-Fable-C-Fusion-709-L-Uncen-NM-DAU-NEO-Q4_K_M.gguf;mmproj-F16.gguf
462 |Extra|OpenAi-GPT-oss-20b-HERETIC-uncensored-NEO-Imatrix Q8_0|22.1 |Abliterated            |apache-2.0 |DavidAU/OpenAi-GPT-oss-20b-HERETIC-uncensored-NEO-Imatrix-gguf |OpenAI-20B-NEOPlus-Uncensored-Q8_0.gguf
463 |Extra|Llama-3.1-8B-Lexi-Uncensored-V2 Q8 |8.5  |Uncensored             |llama3.1   |Orenguteng/Llama-3.1-8B-Lexi-Uncensored-V2-GGUF |Llama-3.1-8B-Lexi-Uncensored_V2_Q8.gguf
464 |Extra|Huihui-Qwen3-Coder-30B-A3B-Instruct-abliterated Q4_K_M|18.6 |Abliterated            |apache-2.0 |mradermacher/Huihui-Qwen3-Coder-30B-A3B-Instruct-abliterated-i1-GGUF |Huihui-Qwen3-Coder-30B-A3B-Instruct-abliterated.i1-Q4_K_M.gguf
465 |Extra|Gemma4-31B-QAT-Uncensored-HauhauCS-Balanced-MTP Q4_K_M|19.9 |Uncensored             |gemma      |HauhauCS/Gemma4-31B-QAT-Uncensored-HauhauCS-Balanced-MTP |Gemma4-31B-QAT-Uncensored-HauhauCS-Balanced-Q4_K_M.gguf;mmproj-Gemma4-31B-QAT-Uncensored-HauhauCS-Balanced-BF16.gguf
466 |Extra|Huihui-gpt-oss-20b-BF16-abliterated Q4_K_M|15.8 |Abliterated            |apache-2.0 |huihui-ai/Huihui-gpt-oss-20b-BF16-abliterated |GGUF/ggml-model-Q4_K_M.gguf
467 |Extra|Qwen3.8-27B-Defiance-Uncensored-MTP Q6_K|26.9 |Uncensored             |apache-2.0 |ttindall/Qwen3.8-27B-Defiance-Uncensored-MTP-GGUF |Qwen3.8-27B-Defiance-Uncensored-Q6_K_P.gguf;mmproj-Qwen3.8-27B-Uncensored-HauhauCS-Aggressive-BF16.gguf
468 |Extra|gemma-4-31B-it-uncensored-heretic-v1 Q4_K_M|19.9 |Abliterated            |apache-2.0 |llmfan46/gemma-4-31B-it-uncensored-heretic-v1-GGUF |gemma-4-31B-it-uncensored-heretic-Q4_K_M.gguf;gemma-4-31B-it-mmproj-BF16.gguf
469 |Extra|Huihui-Qwen3.8-Flash-Next-abliterated Q4_K_XL|112.2|Abliterated            |qwen-community-1.0|huihui-ai/Huihui-Qwen3.8-Flash-Next-abliterated-GGUF |unsloth-UD-Q4_K_XL/Qwen3.8-Flash-Next-UD-Q4_K_XL-0*-of-*.gguf;mmproj-model-bf16.gguf
470 |Extra|Qwen3.6-27B-Uncensored-HauhauCS-Balanced Q4_K|18.5 |Uncensored             |apache-2.0 |HauhauCS/Qwen3.6-27B-Uncensored-HauhauCS-Balanced |Qwen3.6-27B-Uncensored-HauhauCS-Balanced-Q4_K_P.gguf;mmproj-Qwen3.6-27B-Uncensored-HauhauCS-Balanced-f16.gguf
472 |Extra|Qwen3.8-27B-Ultimate-Heretic-Uncensored-Turbo-Brilliance Q4_K_M|17.7 |Abliterated            |apache-2.0 |DavidAU/Qwen3.8-27B-Ultimate-Heretic-Uncensored-Turbo-Brilliance-V2.0-50x-NEO-GGUF |Qwen3.8-27B-Ultimate-Heretic-2.1ARA-Uncn-Turbo-Brilli-50x-AGI-NEO-MTP-Q4_K_M.gguf;mmproj-F16.gguf
474 |Small|Qwen3.5-2B-Uncensored-HauhauCS-Aggressive Q4_K_M|1.9  |Uncensored             |apache-2.0 |HauhauCS/Qwen3.5-2B-Uncensored-HauhauCS-Aggressive |Qwen3.5-2B-Uncensored-HauhauCS-Aggressive-Q4_K_M.gguf;mmproj-Qwen3.5-2B-Uncensored-HauhauCS-Aggressive-f16.gguf
475 |Extra|Swift-1.5-Qwen3.8-Flash-Next-GSQ-RCO-abliterated IQ3_S|84.5 |Abliterated            |swift-open-license-1.0|SC117/Swift-1.5-Qwen3.8-Flash-Next-GSQ-RCO-abliterated-GGUF |Swift-Qwen3.8-Flash-Next-GSQ-RCO-abliterated-IQ3_S-0*-of-*.gguf;mmproj-Qwen3.8-Flash-Next-BF16.gguf
476 |Extra|Qwen3.5-122B-A10B-Uncensored-HauhauCS-Aggressive Q4_K_M|75.1 |Uncensored             |apache-2.0 |HauhauCS/Qwen3.5-122B-A10B-Uncensored-HauhauCS-Aggressive |Qwen3.5-122B-A10B-Uncensored-HauhauCS-Aggressive-Q4_K_M.gguf;mmproj-Qwen3.5-122B-A10B-Uncensored-HauhauCS-Aggressive-f16.gguf
477 |Extra|Huihui-DeepSeek-V4-Flash-abliterated-ds4 Q4_K|164.6|Abliterated            |mit        |huihui-ai/Huihui-DeepSeek-V4-Flash-abliterated-ds4-GGUF |Huihui-DeepSeek-V4-Flash-BF16-abliterated-ds4-Q4_K.gguf
478 |Extra|NemoChonk-Nano-95B-A7B-Uncensored Q4_K_M|62.4 |Uncensored             |mistral-5-ecosystem-op|AtomicChat/NemoChonk-Nano-95B-A7B-Uncensored-GGUF |NemoChonk-Nano-95B-A7B-Preview-Uncensored-Q4_K_M/NemoChonk-Nano-95B-A7B-Preview-Uncensored-Q4_K_M-0*-of-*.gguf;mmproj-NemoChonk-Nano-95B-A7B-Preview-BF16.gguf
479 |Extra|Huihui-Qwen3.6-35B-A3B-abliterated-MTP Q4_K|22.6 |Abliterated            |apache-2.0 |huihui-ai/Huihui-Qwen3.6-35B-A3B-abliterated-MTP-GGUF |Huihui-Qwen3.6-35B-A3B-abliterated-ggml-model-Q4_K.gguf;mmproj-model-f16.gguf
480 |Extra|DeepSeek-R1-Distill-Qwen-32B-abliterated Q4_K_M|19.9 |Abliterated            |unstated   |bartowski/DeepSeek-R1-Distill-Qwen-32B-abliterated-GGUF |DeepSeek-R1-Distill-Qwen-32B-abliterated-Q4_K_M.gguf
481 |Extra|Inkling-2-Mini-Unbound-Uncensored-v3.1-GSQ-RCO IQ3_S|12.3 |Uncensored             |apache-2.0 |Abiray/Inkling-2-Mini-Unbound-Uncensored-v3.1-GSQ-RCO-GGUF |Inkling-2-Mini-Unbound-Uncensored-v3.1-GSQ-RCO-IQ3_S.gguf;mmproj-Inkling-2-Mini-BF16.gguf
482 |Small|L3.2-Rogue-Creative-Instruct-Uncensored-Abliterated-7B Q4_K_M|4.6  |Abliterated            |apache-2.0 |DavidAU/L3.2-Rogue-Creative-Instruct-Uncensored-Abliterated-7B-GGUF |L3.2-Rogue-Creative-Instruct-Uncensored-Abliterated-7B-D_AU-Q4_k_m.gguf
483 |Small|Gemma-3-1B-it-GLM-4.7-Flash-Heretic-Uncensored-Thinking Q4_K_M|0.8  |Abliterated            |gemma      |Andycurrent/Gemma-3-1B-it-GLM-4.7-Flash-Heretic-Uncensored-Thinking_GGUF |Gemma-3-1B-it-GLM-4.7-Flash-Heretic-Uncensored-Thinking_Q4_k_m.gguf
484 |Extra|Gemma-The-Writer-N-Restless-Quill-10B-Uncensored Q4_K_M|6.1  |Uncensored             |apache-2.0 |DavidAU/Gemma-The-Writer-N-Restless-Quill-10B-Uncensored-GGUF |Gemma-The-Writer-N-Restless-Quill-10B-D_AU-Q4_k_m.gguf
485 |Extra|Muse-Glimmer-1.5-30B-CHiPS-Abliterated Q4_K_XL|15.7 |Abliterated            |apache-2.0 |Kujirachan/Muse-Glimmer-1.5-30B-CHiPS-Abliterated-GGUF |Muse-Glimmer-1.5-30B-CHiPS-Abliterated-UD-Q4_K_XL.gguf
486 |Extra|Qwen3.6-35B-A3B-uncensored-heretic-Native-MTP-Preserved Q4_K_M|22.7 |Abliterated            |apache-2.0 |llmfan46/Qwen3.6-35B-A3B-uncensored-heretic-Native-MTP-Preserved-GGUF |Qwen3.6-35B-A3B-uncensored-heretic-Native-MTP-Preserved-Q4_K_M.gguf;Qwen3.6-35B-A3B-uncensored-heretic-Native-MTP-Preserved-mmproj-BF16.gguf
487 |Extra|Llama-3.2-8X4B-MOE-V2-Dark-Champion-Instruct-uncensored Q4_K_M|12.9 |Abliterated            |apache-2.0 |DavidAU/Llama-3.2-8X4B-MOE-V2-Dark-Champion-Instruct-uncensored-abliterated-21B-GGUF |L3.2-8X4B-MOE-V2-Dark-Champion-Inst-21B-uncen-ablit-D_AU-Q4_k_m.gguf
488 |Extra|Mistral-MOE-4X7B-Dark-MultiVerse-Uncensored-Enhanced32-2 Q4_K_M|14.7 |Uncensored             |apache-2.0 |DavidAU/Mistral-MOE-4X7B-Dark-MultiVerse-Uncensored-Enhanced32-24B-gguf |M-MOE-4X7B-Dark-MultiVerse-UC-E32-24B-D_AU-Q4_k_m.gguf
489 |Extra|Qwen3.6-27B-uncensored-heretic-v2-Native-MTP-Preserved Q4_K_M|18.1 |Abliterated            |apache-2.0 |llmfan46/Qwen3.6-27B-uncensored-heretic-v2-Native-MTP-Preserved-GGUF |Qwen3.6-27B-uncensored-heretic-v2-Native-MTP-Preserved-Q4_K_M.gguf;Qwen3.6-27B-mmproj-BF16.gguf
490 |Extra|DeepSeek-R1-Distill-Qwen-14B-Uncensored Q4_K_M|9.0  |Uncensored             |mit        |mradermacher/DeepSeek-R1-Distill-Qwen-14B-Uncensored-GGUF |DeepSeek-R1-Distill-Qwen-14B-Uncensored.Q4_K_M.gguf
491 |Extra|DeepSeek-V4.1-Flash-1017-Uncensored-GSQ-RCO-IQ2_XXS IQ2_XXS|250.1|Uncensored             |mit        |Abiray/DeepSeek-V4.1-Flash-1017-Uncensored-GSQ-RCO-IQ2_XXS-GGUF |DeepSeek-V4.1-Flash-1017-GSQ-RCO-IQ2_XXS-0*-of-*.gguf;DeepSeek-V4.1-Flash-Engram-IQ4_NL.gguf;mmproj-DeepSeek-V4.1-Flash-1017-BF16.gguf
492 |Extra|Qwen3.5-9B-Claude-4.6-OS-Auto-Variable-HERETIC-UNCENSORE Q4_K_M|7.8  |Abliterated            |apache-2.0 |DavidAU/Qwen3.5-9B-Claude-4.6-OS-Auto-Variable-HERETIC-UNCENSORED-THINKING-MAX-NEOCODE-Imatrix-GGUF |Qwen3.5-9B-Claude-4.6-OS-AV-H-UNCENSORED-THINK-D_AU-Q4_K_M-imat.gguf;mmproj-F16.gguf
493 |Small|DarkIdol-Llama-3.1-8B-Instruct-1.2-Uncensored Q4_K_M|4.9  |Uncensored             |llama3.1   |QuantFactory/DarkIdol-Llama-3.1-8B-Instruct-1.2-Uncensored-GGUF |DarkIdol-Llama-3.1-8B-Instruct-1.2-Uncensored.Q4_K_M.gguf
494 |Small|Qwen2.5-Coder-7B-Instruct-abliterated Q4_K_M|4.7  |Abliterated            |apache-2.0 |bartowski/Qwen2.5-Coder-7B-Instruct-abliterated-GGUF |Qwen2.5-Coder-7B-Instruct-abliterated-Q4_K_M.gguf
495 |Small|Llama-3.2-3B-Instruct-uncensored Q4_K_M|2.2  |Uncensored             |unstated   |bartowski/Llama-3.2-3B-Instruct-uncensored-GGUF |Llama-3.2-3B-Instruct-uncensored-Q4_K_M.gguf
496 |Small|Qwen3.5-9B-abliterated Q4_K_M      |5.6  |Abliterated            |apache-2.0 |lukey03/Qwen3.5-9B-abliterated-GGUF |Qwen3.5-9B-abliterated-Q4_K_M.gguf
497 |Extra|Qwen3.6-35B-A3B-uncensored-heretic Q4_K_M|22.1 |Abliterated            |apache-2.0 |llmfan46/Qwen3.6-35B-A3B-uncensored-heretic-GGUF |Qwen3.6-35B-A3B-uncensored-heretic-Q4_K_M.gguf;Qwen3.6-35B-A3B-uncensored-heretic-mmproj-BF16.gguf
498 |Extra|Qwen3.8-40B-Ultimate-Heretic-Uncensored-Turbo-Brilliance Q4_K_M|25.1 |Abliterated            |apache-2.0 |DavidAU/Qwen3.8-40B-Ultimate-Heretic-Uncensored-Turbo-Brilliance-2.0-50x-NEO-GGUF |Qwen3.8-40B-Ultimate-Heretic-Uncn-Turbo-Brilli-50x-AGI-NEO-MTP-Q4_K_M.gguf;mmproj-F16.gguf
499 |Extra|Huihui-Qwen3.6-35B-A3B-Claude-4.7-Opus-abliterated-MTP Q4_K|22.6 |Abliterated            |apache-2.0 |huihui-ai/Huihui-Qwen3.6-35B-A3B-Claude-4.7-Opus-abliterated-MTP-GGUF |Huihui-Qwen3.6-35B-A3B-Claude-4.7-Opus-abliterated-ggml-model-Q4_K.gguf;mmproj-model-f16.gguf
500 |Extra|Qwen3.6-12B-IQ-Ultra-Heretic-Uncensored-Thinking-V2-High Q4_K_M|7.3  |Abliterated            |apache-2.0 |KevinJK51/Qwen3.6-12B-IQ-Ultra-Heretic-Uncensored-Thinking-V2-Hightop-GGUF |Qwen3.6-12B-IQ-Q4_K_M.gguf
501 |Extra|Gemma-4-31B-it-abliterated Q4_K_M  |18.7 |Abliterated            |apache-2.0 |paperscarecrow/Gemma-4-31B-it-abliterated |gemma-4-31b-abliterated-Q4_K_M.gguf
503 |Extra|Qwen4-35B-A3B-CHiPS-Abliterated Q4_K_M|35.2 |Abliterated            |apache-2.0 |Kujirachan/Qwen4-35B-A3B-CHiPS-Abliterated-GGUF |Qwen4-35B-A3B-CHiPS-Abliterated-UD-Q4_K_M-0*-of-*.gguf
504 |Extra|Qwen3VL-8B-Uncensored-HauhauCS-Aggressive Q4_K_M|6.2  |Uncensored             |apache-2.0 |HauhauCS/Qwen3VL-8B-Uncensored-HauhauCS-Aggressive |Qwen3VL-8B-Uncensored-HauhauCS-Aggressive-Q4_K_M.gguf;Qwen3VL-8B-Uncensored-HauhauCS-Aggressive-mmproj-f16.gguf
505 |Extra|Qwen3.8-27B-Uncensored-OrcaRouter Q4_K_M|17.7 |Uncensored             |apache-2.0 |chimingw/Qwen3.8-27B-Uncensored-OrcaRouter-GGUF |Qwen3.8-27B-Uncensored-OrcaRouter-Q4_K_M.gguf;AUX/mmproj-Qwen3.8-27B-Uncensored-OrcaRouter-F16.gguf
506 |Extra|huihui-ai_QwQ-32B-abliterated Q4_K_M|19.9 |Abliterated            |apache-2.0 |bartowski/huihui-ai_QwQ-32B-abliterated-GGUF |huihui-ai_QwQ-32B-abliterated-Q4_K_M.gguf
507 |Small|Llama3.3-8B-Instruct-Thinking-Heretic-Uncensored-Claude Q4_K_M|4.9  |Abliterated            |apache-2.0 |mradermacher/Llama3.3-8B-Instruct-Thinking-Heretic-Uncensored-Claude-4.5-Opus-High-Reasoning-i1-GGUF |Llama3.3-8B-Instruct-Thinking-Heretic-Uncensored-Claude-4.5-Opus-High-Reasoning.i1-Q4_K_M.gguf
508 |Small|gemma-4-E4B-it-uncensored Q4_K_M   |5.3  |Uncensored             |apache-2.0 |TrevorJS/gemma-4-E4B-it-uncensored-GGUF |gemma-4-E4B-it-uncensored-Q4_K_M.gguf
509 |Extra|gemma-3-12b-it-heretic-v2          |188.0|Abliterated            |gemma      |DreamFast/gemma-3-12b-it-heretic-v2 |
510 |Extra|Qwen2.5-Coder-14B-Instruct-abliterated Q4_K_M|9.0  |Abliterated            |apache-2.0 |bartowski/Qwen2.5-Coder-14B-Instruct-abliterated-GGUF |Qwen2.5-Coder-14B-Instruct-abliterated-Q4_K_M.gguf
511 |Extra|Qwen3.8-27B-Heretic-Ara-16GB-VRAM-IQ4-XS-MTP IQ4_XS|13.7 |Abliterated            |apache-2.0 |Bucoid/Qwen3.8-27B-Heretic-Ara-16GB-VRAM-IQ4-XS-MTP-GGUF |Qwen3.8-27B-Heretic-Ara-iq4_xs-2.0.gguf
512 |Extra|SOLAR-10.7B-Instruct-v1.0-uncensored Q4_K_M|6.5  |Uncensored             |apache-2.0 |TheBloke/SOLAR-10.7B-Instruct-v1.0-uncensored-GGUF |solar-10.7b-instruct-v1.0-uncensored.Q4_K_M.gguf
513 |Extra|Swift-1.5-Flash-Next-Heretic-ReverseEngineer IQ4_XS|94.7 |Abliterated            |swift-open-license-1.0|jackjusko/Swift-1.5-Flash-Next-Heretic-ReverseEngineer |IQ4_XS/Swift-1.5-Qwen3.8-Flash-Next-Heretic-V2-IQ4_XS-plus-0*-of-*.gguf
514 |Extra|Huihui-Qwen3.6-27B-abliterated-MTP Q4_K|17.7 |Abliterated            |apache-2.0 |huihui-ai/Huihui-Qwen3.6-27B-abliterated-MTP-GGUF |Huihui-Qwen3.6-27B-abliterated-ggml-model-Q4_K.gguf;mmproj-model-f16.gguf
515 |Extra|gemma-4-26B-A4B-it-uncensored Q4_K_M|16.8 |Uncensored             |apache-2.0 |TrevorJS/gemma-4-26B-A4B-it-uncensored-GGUF |gemma-4-26B-A4B-it-uncensored-Q4_K_M.gguf
516 |Extra|Llama-3.2-4X3B-MOE-Hell-California-Uncensored-10B Q4_K_M|6.1  |Uncensored             |apache-2.0 |DavidAU/Llama-3.2-4X3B-MOE-Hell-California-Uncensored-10B-GGUF |Llama-3.2-4X3B-MOE-Hell-California-10B-D_AU-Q4_k_m.gguf
517 |Small|NeuralDaredevil-8B-abliterated Q4_K_M|4.9  |Abliterated            |other      |QuantFactory/NeuralDaredevil-8B-abliterated-GGUF |NeuralDaredevil-8B-abliterated.Q4_K_M.gguf
518 |Small|gemma-2-2b-it-abliterated Q4_K_M   |1.7  |Abliterated            |gemma      |bartowski/gemma-2-2b-it-abliterated-GGUF |gemma-2-2b-it-abliterated-Q4_K_M.gguf
519 |Extra|Qwen3.8-27B-TWIN-TURBO-Fable-Cold-Fusion-709-ULTRA-HERET Q4_K_M|19.0 |Abliterated            |apache-2.0 |DavidAU/Qwen3.8-27B-TWIN-TURBO-Fable-Cold-Fusion-709-ULTRA-HERETIC-Uncensored-NM-DAU-NEO-MTP-GGUF |Qwen3.8-27B-TTURBO-Fable-C-Fusion-709-U-Httic-Uncen-NM-DAU-NEO-MAX-Q4_K_M.gguf;mmproj-F16.gguf
520 |Extra|Wizard-Vicuna-13B-Uncensored Q4_K_M|7.9  |Uncensored             |other      |TheBloke/Wizard-Vicuna-13B-Uncensored-GGUF |Wizard-Vicuna-13B-Uncensored.Q4_K_M.gguf
521 |Extra|DeepSeek-R1-Distill-Qwen-32B-Uncensored Q4_K_M|19.8 |Uncensored             |mit        |mradermacher/DeepSeek-R1-Distill-Qwen-32B-Uncensored-GGUF |DeepSeek-R1-Distill-Qwen-32B-Uncensored.Q4_K_M.gguf
522 |Extra|gemma-4-Ortenzya-The-Creative-Wordsmith-31B-it-uncensore Q4_K_M|19.9 |Abliterated            |apache-2.0 |llmfan46/gemma-4-Ortenzya-The-Creative-Wordsmith-31B-it-uncensored-heretic-GGUF |gemma-4-Ortenzya-The-Creative-Wordsmith-31B-it-uncensored-heretic-Q4_K_M.gguf;gemma-4-Ortenzya-The-Creative-Wordsmith-31B-it-uncensored-heretic-mmproj-BF16.gguf
523 |Small|DeepSeek-R1-Distill-Qwen-7B-Uncensored Q4_K_M|4.7  |Uncensored             |mit        |mradermacher/DeepSeek-R1-Distill-Qwen-7B-Uncensored-i1-GGUF |DeepSeek-R1-Distill-Qwen-7B-Uncensored.i1-Q4_K_M.gguf
524 |Extra|Qwythos-9B-Claude-Mythos-5-1M-uncensored-heretic Q4_K_M|7.1  |Abliterated            |apache-2.0 |llmfan46/Qwythos-9B-Claude-Mythos-5-1M-uncensored-heretic-GGUF |Qwythos-9B-Claude-Mythos-5-1M-uncensored-heretic-Q4_K_M.gguf;Qwythos-9B-Claude-Mythos-5-1M-uncensored-heretic-mmproj-BF16.gguf
525 |Extra|gemma-3-12b-it-heretic Q4_K_M      |7.3  |Abliterated            |gemma      |DreamFast/gemma-3-12b-it-heretic |gguf/gemma-3-12b-it-heretic-Q4_K_M.gguf
527 |Extra|Qwen3.8-27B-Heretic-GSQ-RCO IQ3_XXS|10.1 |Abliterated            |apache-2.0 |0bserverx/Qwen3.8-27B-Heretic-GSQ-RCO-GGUF |RVN-Qwen3.8-27B-Heretic-GSQ-RCO-IQ3_XXS.gguf
528 |Extra|gemma-4-12b-it-uncensored Q4_K_M   |7.6  |Uncensored             |gemma      |zaakirio/gemma-4-12b-it-uncensored-GGUF |gemma-4-12b-it-uncensored-Q4_K_M.gguf;mmproj-gemma-4-12B-it-bf16.gguf
529 |Extra|Mistral-Nemo-2407-12B-Thinking-Claude-Gemini-GPT5.2-Unce Q4_K_M|7.5  |Abliterated            |unstated   |mradermacher/Mistral-Nemo-2407-12B-Thinking-Claude-Gemini-GPT5.2-Uncensored-HERETIC-GGUF |Mistral-Nemo-2407-12B-Thinking-Claude-Gemini-GPT5.2-Uncensored-HERETIC.Q4_K_M.gguf
530 |Extra|Qwen2.5-14B_Uncensored_Instruct Q4_K_M|9.0  |Uncensored             |apache-2.0 |bartowski/Qwen2.5-14B_Uncensored_Instruct-GGUF |Qwen2.5-14B_Uncensored_Instruct-Q4_K_M.gguf
531 |Extra|gemma-4-12B-it-heretic Q4_K_M      |7.4  |Abliterated            |gemma      |igorls/gemma-4-12B-it-heretic-GGUF |gemma-4-12B-it-heretic-Q4_K_M.gguf
532 |Extra|Inkling-2-Mini-26B-Heretic-Uncensored-Turbo-Brilliance-V Q4_K_M|18.1 |Abliterated            |apache-2.0 |DavidAU/Inkling-2-Mini-26B-Heretic-Uncensored-Turbo-Brilliance-V2.0-50X-NEO-GGUF |Inkling-2-Mini-26B-Heretic-Uncensored-Turbo-Brilliance-50X-V2-AGI-NEO-Q4_K_M.gguf;mmproj-F16.gguf
533 |Extra|orcarouter_Qwen3.8-27B-Uncensored Q4_K_M|18.7 |Uncensored             |apache-2.0 |bartowski/orcarouter_Qwen3.8-27B-Uncensored-GGUF |orcarouter_Qwen3.8-27B-Uncensored-Q4_K_M.gguf;mmproj-orcarouter_Qwen3.8-27B-Uncensored-f16.gguf
534 |Extra|gemma-4-26B-A4B-it-ultra-uncensored-heretic Q4_K_M|16.8 |Abliterated            |apache-2.0 |mradermacher/gemma-4-26B-A4B-it-ultra-uncensored-heretic-i1-GGUF |gemma-4-26B-A4B-it-ultra-uncensored-heretic.i1-Q4_K_M.gguf
535 |Extra|Qwen3.5-9B-Ultra-Uncensored-Heretic Q4_K_M|6.4  |Abliterated            |apache-2.0 |llmfan46/Qwen3.5-9B-Ultra-Uncensored-Heretic-GGUF |Qwen3.5-9B-Ultra-Uncensored-Heretic-Q4_K_M.gguf;Qwen3.5-9B-mmproj-BF16.gguf
536 |Extra|Huihui-Qwen3.5-4B-abliterated      |9.1  |Abliterated            |apache-2.0 |huihui-ai/Huihui-Qwen3.5-4B-abliterated |!*.gguf
537 |Small|Gemma-3-4B-VL-it-Gemini-Pro-Heretic-Uncensored-Thinking Q4_K_M|3.3  |Abliterated            |apache-2.0 |Andycurrent/Gemma-3-4B-VL-it-Gemini-Pro-Heretic-Uncensored-Thinking_GGUF |Gemma-3-4B-VL-it-Gemini-Pro-Heretic-Uncensored-Thinking_Q4_k_m.gguf;Gemma-3-4B-VL-it-Gemini-Pro-Heretic-Uncensored-Thinking_mmproj_f16.gguf
538 |Extra|DeepSeek-V4.1-Flash-1017-abliterated|510.3|Abliterated            |mit        |mrfakename/DeepSeek-V4.1-Flash-1017-abliterated |!*.gguf
539 |Extra|gemma-4-26B-A4B-it-heretic-GUFF Q4_K_M|18.1 |Abliterated            |apache-2.0 |nohurry/gemma-4-26B-A4B-it-heretic-GUFF |gemma-4-26b-a4b-it-heretic.q4_k_m.gguf;gemma-4-26B-A4B-it-heretic-mmproj.f16.gguf
540 |Extra|Qwen3.8-Flash-Next-abliterated-UD IQ4_XS|94.6 |Abliterated            |apache-2.0 |SC117/Qwen3.8-Flash-Next-abliterated-UD-GGUF |UD-IQ4_XS/Qwen3.8-Flash-Next-abliterated-UD-IQ4_XS-0*-of-*.gguf;mmproj-Qwen3.8-Flash-Next-BF16.gguf
541 |Extra|Qwen3.6-40B-Fable-Fusion-6-Core-Deckard-Eleanor-Heretic Q4_K_M|26.8 |Abliterated            |apache-2.0 |DavidAU/Qwen3.6-40B-Fable-Fusion-6-Core-Deckard-Eleanor-Heretic-Uncensored-NM-DAU-NEO-MAX-MTP-GGUF |Qwen3.6-40B-FF6core-Deck-Eleanor-H-Uncen-NEO-MAX-MTP-Q4_K_M.gguf;mmproj-F16.gguf
542 |Extra|gemma-4-12B-it-heretic-QAT Q4_K_XL |6.9  |Abliterated            |apache-2.0 |SC117/gemma-4-12B-it-heretic-QAT-GGUF |gemma-4-12B-it-heretic-QAT-UD-Q4_K_XL.gguf;mmproj-BF16.gguf
543 |Extra|RVN-Qwen3.8-Flash-Next-Abliterated-Uncensored-IQ3_S-Stra IQ3|88.9 |Abliterated            |apache-2.0 |jimmy31chen/RVN-Qwen3.8-Flash-Next-Abliterated-Uncensored-IQ3_S-Strata |RVN-Qwen3.8-Flash-Next-IQ3_S-merged.gguf
544 |Extra|gemma-4-31B-it-heretic Q4_K_M      |18.7 |Abliterated            |apache-2.0 |mradermacher/gemma-4-31B-it-heretic-i1-GGUF |gemma-4-31B-it-heretic.i1-Q4_K_M.gguf
545 |Extra|Muse-Glimmer-30B-Abliterated Q4_K_M|20.8 |Abliterated            |apache-2.0 |Zapdev-Labs/Muse-Glimmer-30B-Abliterated-GGUF |Muse-Glimmer-30B-Abliterated-Q4_K_M.gguf;mmproj-Muse-Glimmer-30B-Abliterated-F16.gguf
546 |Extra|Qwen3-VL-8B-Instruct-abliterated-v2.0 Q4_K_M|6.2  |Abliterated            |apache-2.0 |mradermacher/Qwen3-VL-8B-Instruct-abliterated-v2.0-GGUF |Qwen3-VL-8B-Instruct-abliterated-v2.0.Q4_K_M.gguf;Qwen3-VL-8B-Instruct-abliterated-v2.0.mmproj-f16.gguf
547 |Extra|Qwen2.5-Coder-32B-Instruct-abliterated Q4_K_M|19.9 |Abliterated            |apache-2.0 |bartowski/Qwen2.5-Coder-32B-Instruct-abliterated-GGUF |Qwen2.5-Coder-32B-Instruct-abliterated-Q4_K_M.gguf
548 |Extra|gemma-4-26B-A4B-it-heretic Q4_K_M  |16.8 |Abliterated            |apache-2.0 |mradermacher/gemma-4-26B-A4B-it-heretic-GGUF |gemma-4-26B-A4B-it-heretic.Q4_K_M.gguf
549 |Extra|Qwen4-35B-A3B-GSQ-RCO-Uncensored-abliterated Q4_K_S|43.7 |Abliterated            |apache-2.0 |Abiray/Qwen4-35B-A3B-GSQ-RCO-Uncensored-abliterated-GGUF |Qwen4-35B-A3B-Uncensored-GSQ-RCO-Q4_K_S-0*-of-*.gguf;ngram/Qwen4-35B-A3B-ngram-Q8_0.gguf;mmproj-Qwen4-35B-A3B-Uncensored-BF16.gguf
550 |Extra|Qwen4-35B-A3B-Uncensored-GSQ-RCO Q4_K_M|36.2 |Uncensored             |apache-2.0 |AtomicChat/Qwen4-35B-A3B-Uncensored-GSQ-RCO-GGUF |Qwen4-35B-A3B-Uncensored-v6-Q4_K_M-GSQ.gguf
551 |Extra|gemma-3-12b-it-abliterated-v2 Q4_K_M|7.3  |Abliterated            |gemma      |mlabonne/gemma-3-12b-it-abliterated-v2-GGUF |gemma-3-12b-it-abliterated-v2.q4_k_m.gguf
552 |Extra|Gliese-Qwen3.5-9B-Abliterated-Caption Q8_0|10.4 |Abliterated            |apache-2.0 |prithivMLmods/Gliese-Qwen3.5-9B-Abliterated-Caption |GGUF/Gliese-Qwen3.5-9B-Abliterated-Caption.Q8_0.gguf;GGUF/Gliese-Qwen3.5-9B-Abliterated-Caption.mmproj-f16.gguf
553 |Extra|MiniCPM-V-4.7-35B-A3B-Uncensored Q4_K|23.3 |Uncensored             |apache-2.0 |AtomicChat/MiniCPM-V-4.7-35B-A3B-Uncensored-GGUF |MiniCPM-V-4.7-35B-A3B-Uncensored-AD-Q5_K-Q4_K.gguf;mmproj-MiniCPM-V-4.7-35B-A3B-Uncensored-F16.gguf
554 |Extra|gemma-4-26B-A4B-it-qat-heretic Q4_K_XL|15.4 |Abliterated            |apache-2.0 |SC117/gemma-4-26B-A4B-it-qat-heretic-GGUF |gemma-4-26B-A4B-it-qat-heretic-UD-Q4_K_XL.gguf;mmproj-gemma-4-26B-A4B-it-qat-heretic-F16.gguf
556 |Extra|Huihui-gemma-4-26B-A4B-it-abliterated Q4_K_M|18.1 |Abliterated            |unstated   |groxaxo/Huihui-gemma-4-26B-A4B-it-abliterated-GGUF |gemma-4-26B-A4B-it-UD-Q4_K_M.gguf;mmproj-F16.gguf
557 |Small|Crow-4B-Opus-4.6-Distill-Heretic_Qwen3.5 Q4_K_M|2.7  |Abliterated            |unstated   |Crownelius/Crow-4B-Opus-4.6-Distill-Heretic_Qwen3.5 |Crow-4B-Opus-4.6-Distill-Heretic_Qwen3.5.Q4_K_M.gguf
558 |Extra|Qwen2.5-VL-7B-Instruct-abliterated Q4_K_M|6.0  |Abliterated            |unstated   |mradermacher/Qwen2.5-VL-7B-Instruct-abliterated-GGUF |Qwen2.5-VL-7B-Instruct-abliterated.Q4_K_M.gguf;Qwen2.5-VL-7B-Instruct-abliterated.mmproj-f16.gguf
559 |Extra|qwen3-8b-heretic                   |131.0|Abliterated            |apache-2.0 |DreamFast/qwen3-8b-heretic |
560 |Extra|Qwen3.8-9B-Distill-uncensored-heretic Q4_K_M|6.7  |Abliterated            |apache-2.0 |mradermacher/Qwen3.8-9B-Distill-uncensored-heretic-GGUF |Qwen3.8-9B-Distill-uncensored-heretic.Q4_K_M.gguf;Qwen3.8-9B-Distill-uncensored-heretic.mmproj-f16.gguf
561 |Extra|Huihui-Qwen3.8-27B-Coder390-EfficientThink-abliterated IQ3|13.1 |Abliterated            |apache-2.0 |huihui-ai/Huihui-Qwen3.8-27B-Coder390-EfficientThink-abliterated-GGUF |Huihui-Qwen3.8-27B-Coder390-EfficientThink-abliterated-IQ3_S1.gguf;mmproj-model-bf16.gguf
562 |Extra|Swift-Qwen4-35B-A3B-Uncensored-Heretic Q4_K_XL|37.1 |Abliterated            |apache-2.0 |OS-Software/Swift-Qwen4-35B-A3B-Uncensored-Heretic-GGUF |Swift-Qwen4-35B-A3B-Uncensored-Heretic-UD-Q4_K_XL-0*-of-*.gguf;mmproj-Qwen4-35B-A3B-BF16.gguf
563 |Small|gemma-2-9b-it-abliterated Q4_K_M   |5.8  |Abliterated            |gemma      |bartowski/gemma-2-9b-it-abliterated-GGUF |gemma-2-9b-it-abliterated-Q4_K_M.gguf
564 |Extra|mlabonne_Qwen3-14B-abliterated Q4_K_M|9.0  |Abliterated            |apache-2.0 |bartowski/mlabonne_Qwen3-14B-abliterated-GGUF |mlabonne_Qwen3-14B-abliterated-Q4_K_M.gguf
565 |Extra|gemma-4-26B-A4B-it-uncensored-heretic Q4_K_M|18.0 |Abliterated            |apache-2.0 |llmfan46/gemma-4-26B-A4B-it-uncensored-heretic-GGUF |gemma-4-26B-A4B-it-uncensored-heretic-Q4_K_M.gguf;gemma-4-26B-A4B-it-mmproj-BF16.gguf
566 |Extra|Qwen3.5-9B-Claude-4.6-HighIQ-INSTRUCT-HERETIC-UNCENSORED Q4_K_M|6.5  |Abliterated            |apache-2.0 |mradermacher/Qwen3.5-9B-Claude-4.6-HighIQ-INSTRUCT-HERETIC-UNCENSORED-GGUF |Qwen3.5-9B-Claude-4.6-HighIQ-INSTRUCT-HERETIC-UNCENSORED.Q4_K_M.gguf;Qwen3.5-9B-Claude-4.6-HighIQ-INSTRUCT-HERETIC-UNCENSORED.mmproj-f16.gguf
567 |Extra|gemma-3-12b-it-abliterated Q4_K_M  |7.3  |Abliterated            |gemma      |mlabonne/gemma-3-12b-it-abliterated-GGUF |gemma-3-12b-it-abliterated.q4_k_m.gguf
568 |Small|Qwen3-VL-8B-Heretic-1.3.0 Q4_K_M   |5.0  |Abliterated            |apache-2.0 |DreamFast/Qwen3-VL-8B-Heretic-1.3.0 |gguf/qwen3-vl-8b-heretic-1.3.0-Q4_K_M.gguf
569 |Small|Qwen2.5-Coder-3B-Instruct-abliterated Q4_K_M|1.9  |Abliterated            |qwen-research|bartowski/Qwen2.5-Coder-3B-Instruct-abliterated-GGUF |Qwen2.5-Coder-3B-Instruct-abliterated-Q4_K_M.gguf
570 |Extra|Huihui-gemma-4-12B-agentic-fable5-abliterated Q8_0|13.1 |Abliterated            |apache-2.0 |huihui-ai/Huihui-gemma-4-12B-agentic-fable5-abliterated-GGUF |Huihui-gemma4-v2-abliterated-Q8_0.gguf
571 |Extra|huihui-ai_Qwen3-Coder-Next-abliterated Q4_K_M|48.6 |Abliterated            |apache-2.0 |bartowski/huihui-ai_Qwen3-Coder-Next-abliterated-GGUF |huihui-ai_Qwen3-Coder-Next-abliterated-Q4_K_M.gguf
572 |Extra|Qwen3.8-Flash-Next-Uncensored Q4_K_M|94.8 |Uncensored             |qwen-community-1.0|AtomicChat/Qwen3.8-Flash-Next-Uncensored-GGUF |Qwen3.8-Flash-Next-Uncensored-AD-4.25bpw-Q4_K_M-0*-of-*.gguf;mmproj-Qwen3.8-Flash-Next-Uncensored-F16.gguf
573 |Extra|Qwen3.8-27B-Uncensored-Heretic-Native-MTP-Preserved-v1 Q4_K_M|18.5 |Abliterated            |apache-2.0 |llmfan46/Qwen3.8-27B-Uncensored-Heretic-Native-MTP-Preserved-v1-GGUF |Qwen3.8-27B-Ultra-Uncensored-Heretic-Native-MTP-Preserved-Q4_K_M.gguf;Qwen3.8-27B-Ultra-Uncensored-Heretic-Native-MTP-Preserved-mmproj-BF16.gguf
574 |Extra|Qwen3.6-40B-Grand-Intelligence-Fable-Fusion-Uncensored-H Q4_K_M|26.8 |Abliterated            |apache-2.0 |DavidAU/Qwen3.6-40B-Grand-Intelligence-Fable-Fusion-Uncensored-Heretic-NM-DAU-NEO-MAX-MTP-GGUF |Qwen3.6-40B-GrIntell-F-Fusion-Uncen-Htic-NEO-MAX-MTP-Q4_K_M.gguf;mmproj-F16.gguf
575 |Extra|Qwen3.5-35B-A3B-ultra-uncensored-heretic Q4_K_M|22.1 |Abliterated            |apache-2.0 |llmfan46/Qwen3.5-35B-A3B-ultra-uncensored-heretic-GGUF |Qwen3.5-35B-A3B-heretic-v2-Q4_K_M.gguf;Qwen3.5-35B-A3B-mmproj-BF16.gguf
576 |Extra|Qwen3.8-9B-heretic-uncensored-NVFP4 Q4_K_M|6.1  |Abliterated            |apache-2.0 |Noobito45/Qwen3.8-9B-heretic-uncensored-NVFP4-GGUF |Qwen3.8-9B-distill-heretic_nvfp4_q4_k_m.gguf;mmproj-BF16.gguf
577 |Extra|gemma-4-12B-coder-fable5-composer2.5-v1-uncensored-heret Q4_K_M|7.5  |Abliterated            |apache-2.0 |llmfan46/gemma-4-12B-coder-fable5-composer2.5-v1-uncensored-heretic-GGUF |gemma-4-12B-coder-fable5-composer2.5-v1-uncensored-heretic-Q4_K_M.gguf;gemma-4-12B-coder-fable5-composer2.5-v1-uncensored-heretic-mmproj-F16.gguf
578 |Extra|Qwen3-VL-32B-Instruct-ultra-uncensored-heretic-H3 Q4_K_M|16.1 |Abliterated            |apache-2.0 |nif0/Qwen3-VL-32B-Instruct-ultra-uncensored-heretic-H3-GGUF |Qwen3-VL-32B-Ultra-Heretic-H3-L0-49-Q4_K_M.gguf;Qwen3-VL-32B-Ultra-Heretic-H3-mmproj-f16.gguf
579 |Small|DeepSeek-R1-Distill-Llama-8B-Abliterated Q4_K_M|4.9  |Abliterated            |unstated   |mradermacher/DeepSeek-R1-Distill-Llama-8B-Abliterated-GGUF |DeepSeek-R1-Distill-Llama-8B-Abliterated.Q4_K_M.gguf
580 |Extra|OpenAI-gpt-oss-20B-Claude-4.5-Opus-Heretic-Uncensored Q4_K_M|15.8 |Abliterated            |apache-2.0 |mradermacher/OpenAI-gpt-oss-20B-Claude-4.5-Opus-Heretic-Uncensored-i1-GGUF |OpenAI-gpt-oss-20B-Claude-4.5-Opus-Heretic-Uncensored.i1-Q4_K_M.gguf
581 |Extra|DeepSeek-V4.1-Flash-1017-Uncensored-GSQ-RCO-Coder IQ2_XXS|183.7|Uncensored             |mit        |Abiray/DeepSeek-V4.1-Flash-1017-Uncensored-GSQ-RCO-Coder-GGUF |DeepSeek-V4.1-Flash-1017-Uncensored-GSQ-RCO-Coder-IQ2_XXS-0*-of-*.gguf;DeepSeek-V4.1-Flash-Engram-IQ4_NL.gguf;mmproj-DeepSeek-V4.1-Flash-1017-BF16.gguf
582 |Small|Spark-X2.6-4B-abliterated-FIT Q4_K_M|2.7  |Abliterated            |apache-2.0 |SC117/Spark-X2.6-4B-abliterated-FIT-GGUF |Spark-X2.6-4B-abliterated-FIT-BALANCED-3G-Q4_K_M.gguf
583 |Small|MiniCPM5-2B-heretic-abliterated Q4_K_M|1.6  |Abliterated            |apache-2.0 |Abiray/MiniCPM5-2B-heretic-abliterated-GGUF |MiniCPM5-2B-heretic-abliterated-Q4_K_M.gguf
584 |Small|qwen3-4b-heretic Q4_K_M            |2.5  |Abliterated            |apache-2.0 |DreamFast/qwen3-4b-heretic |gguf/qwen3-4b-heretic-Q4_K_M.gguf
585 |Extra|huihui-ai_DeepSeek-R1-Distill-Llama-70B-abliterated Q4_K_M|42.5 |Abliterated            |unstated   |bartowski/huihui-ai_DeepSeek-R1-Distill-Llama-70B-abliterated-GGUF |huihui-ai_DeepSeek-R1-Distill-Llama-70B-abliterated-Q4_K_M.gguf
586 |Extra|Ergo-Abliterated                   |626.1|Abliterated            |amazon-ergo-open-weigh|mrfakename/Ergo-Abliterated |!*.gguf
587 |Extra|Qwen3.5-27B-heretic Q4_K_M         |17.5 |Abliterated            |apache-2.0 |mradermacher/Qwen3.5-27B-heretic-GGUF |Qwen3.5-27B-heretic.Q4_K_M.gguf;Qwen3.5-27B-heretic.mmproj-f16.gguf
588 |Extra|Huihui-gpt-oss-20b-BF16-abliterated-v2 Q4_K_M|15.8 |Abliterated            |apache-2.0 |huihui-ai/Huihui-gpt-oss-20b-BF16-abliterated-v2 |GGUF/Huihui-gpt-oss-20b-BF16-abliterated-v2-Q4_K_M.gguf
589 |Extra|MiniMax-M2.7-Abliterated-Heretic Q4_K_M|138.3|Abliterated            |non-commercial|Youssofal/MiniMax-M2.7-Abliterated-Heretic-GGUF |MiniMax-M2.7-abliterated-Q4_K_M/MiniMax-M2.7-abliterated-Q4_K_M.gguf-0*-of-*.gguf
590 |Extra|Qwen3.8-27B-Abliterated-GSQ-Orca IQ3|12.1 |Abliterated            |apache-2.0 |ayozhee/Qwen3.8-27B-Abliterated-GSQ-Orca-GGUF |Qwen3.8-27B-Abliterated-GSQ-Orca-IQ3_S-MTP.gguf
591 |Extra|DeepSeek-R1-Distill-Qwen-14B-abliterated-v2 Q4_K_M|9.0  |Abliterated            |unstated   |mradermacher/DeepSeek-R1-Distill-Qwen-14B-abliterated-v2-GGUF |DeepSeek-R1-Distill-Qwen-14B-abliterated-v2.Q4_K_M.gguf
592 |Extra|Qwen3.6-27B-uncensored-heretic-v2 Q4_K_M|17.5 |Abliterated            |apache-2.0 |llmfan46/Qwen3.6-27B-uncensored-heretic-v2-GGUF |Qwen3.6-27B-uncensored-heretic-v2-Q4_K_M.gguf;Qwen3.6-27B-mmproj-BF16.gguf

# --- Popular community picks ---
926 |Lic  |Qwen-Image-2.1-Turbo-Quantized     |63.5 |Images                 |qwen-research|abenzerps/Qwen-Image-2.1-Turbo-Quantized |!*.gguf
927 |Lic  |bloom                              |352.8|Chat                   |bigscience-bloom-rail-|bigscience/bloom |!*.bin
928 |Small|gpt2                               |1.4  |Chat                   |mit        |openai-community/gpt2 |!*.bin;!*.h5;!*.msgpack;!*.ot;!onnx/*
929 |Extra|Ornith-1.5-9B Q4_K_M               |6.7  |Chat                   |mit        |ornith-ai/Ornith-1.5-9B-GGUF |Ornith-1.5-9B-Q4_K_M.gguf;mmproj-Ornith-1.5-9B-BF16.gguf
930 |Lic  |Ergo                               |626.1|Chat                   |amazon-ergo-open-weigh|Amazon-FMR/Ergo |
931 |Lic  |LocateAnything-3B                  |7.8  |Vision chat            |nvidia-license|nvidia/LocateAnything-3B |!*.bin
932 |Extra|gemma-4-12B-coder-fable5-composer2.5-v1 Q4_K_M|7.4  |Chat                   |apache-2.0 |yuxinlu1/gemma-4-12B-coder-fable5-composer2.5-v1-GGUF |gemma4-coding-Q4_K_M.gguf
933 |Extra|Qwythos-9B-Claude-Mythos-5-1M Q4_K_M|6.5  |Vision chat            |apache-2.0 |empero-ai/Qwythos-9B-Claude-Mythos-5-1M-GGUF |Qwythos-9B-Claude-Mythos-5-1M-Q4_K_M.gguf;mmproj-Qwythos-9B-Claude-Mythos-5-1M-F16.gguf
934 |Extra|QwQ-32B                            |65.5 |Chat                   |apache-2.0 |Qwen/QwQ-32B |
935 |Extra|Qwen3.5-27B-Claude-4.6-Opus-Reasoning-Distilled|55.6 |Vision chat            |apache-2.0 |Jackrong/Qwen3.5-27B-Claude-4.6-Opus-Reasoning-Distilled |
936 |Extra|Qwen4-35B-A3B-GSQ-RCO Q4_K_S       |43.6 |Vision chat            |apache-2.0 |ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF |Qwen4-35B-A3B-GSQ-RCO-Q4_K_S-0*-of-*.gguf;ngram/Qwen4-35B-A3B-ngram-Q8_0.gguf;mmproj-Qwen4-35B-A3B-BF16.gguf
937 |Extra|Qwen3.8-27B-GSQ-RCO IQ3_XXS        |11.0 |Vision chat            |apache-2.0 |ISTA-DASLab/Qwen3.8-27B-GSQ-RCO-GGUF |Qwen3.8-27B-GSQ-RCO-IQ3_XXS.gguf;mmproj-Qwen3.8-27B-BF16.gguf
938 |Small|VibeVoice-1.5B                     |5.4  |Text to speech         |mit        |microsoft/VibeVoice-1.5B |
939 |Extra|falcon-40b                         |83.7 |Chat                   |apache-2.0 |tiiuae/falcon-40b |!*.bin
940 |Extra|clef                               |55.0 |Vision chat            |apache-2.0 |Cloudflare/clef |
941 |Lic  |Sulphur-2-base                     |187.4|Video                  |unstated   |SulphurAI/Sulphur-2-base |
942 |Extra|Qwen2.5-Coder-32B-Instruct         |65.5 |Chat                   |apache-2.0 |Qwen/Qwen2.5-Coder-32B-Instruct |
943 |Extra|Muse-Glimmer-30B                   |59.6 |Vision chat            |apache-2.0 |meta-models/Muse-Glimmer-30B |
944 |Lic  |Llama-3.1-Nemotron-70B-Instruct-HF |141.1|Chat                   |llama3.1   |nvidia/Llama-3.1-Nemotron-70B-Instruct-HF |
945 |Lic  |RMBG-1.4                           |0.2  |Segmentation           |bria-rmbg-1.4|briaai/RMBG-1.4 |!*.bin;!*.pth;!onnx/*
946 |Small|TinyLlama-1.1B-Chat-v1.0           |2.2  |Chat                   |apache-2.0 |TinyLlama/TinyLlama-1.1B-Chat-v1.0 |
947 |Extra|zephyr-7b-beta                     |14.5 |Chat                   |mit        |HuggingFaceH4/zephyr-7b-beta |!*.bin
948 |Extra|Qwen3.8-27B-OBLITERATED Q4_K_M     |17.7 |Chat                   |apache-2.0 |OBLITERATUS/Qwen3.8-27B-OBLITERATED |Qwen3.8-27B-OBLITERATED-Q4_K_M.gguf;mmproj-model-bf16.gguf
949 |Extra|gemma-4-12B-agentic-fable5-composer2.5-v2-3.5x-tau2 Q4_K_M|7.4  |Chat                   |apache-2.0 |yuxinlu1/gemma-4-12B-agentic-fable5-composer2.5-v2-3.5x-tau2-GGUF |gemma4-v2-Q4_K_M.gguf
950 |Extra|Nanbeige4.3-3B                     |8.4  |Chat                   |apache-2.0 |Nanbeige/Nanbeige4.3-3B |
951 |Lic  |Gemma-4-31B-JANG_4M-CRACK          |22.7 |Vision chat            |gemma      |dealignai/Gemma-4-31B-JANG_4M-CRACK |
952 |Extra|QwQ-32B-Preview                    |65.5 |Chat                   |apache-2.0 |Qwen/QwQ-32B-Preview |
953 |Extra|humanizer Q4_K_M                   |7.6  |Chat                   |apache-2.0 |jialinyyzz/humanizer |humanizer-12b-Q4_K_M.gguf
954 |Lic  |ChatTTS                            |1.2  |Audio                  |cc-by-nc-4.0|2Noise/ChatTTS |!*.pt
955 |Lic  |SmolDocling-256M-preview           |0.5  |Vision chat            |cdla-permissive-2.0|docling-project/SmolDocling-256M-preview |!onnx/*
956 |Lic  |Nanonets-OCR-s                     |7.5  |Vision chat            |unstated   |nanonets/Nanonets-OCR-s |
957 |Extra|bark                               |22.2 |Text to speech         |mit        |suno/bark |
958 |Extra|Qwen3.5-397B-A17B                  |806.8|Vision chat            |apache-2.0 |Qwen/Qwen3.5-397B-A17B |
959 |Lic  |s2-pro                             |9.1  |Text to speech         |fish-audio-research-li|fishaudio/s2-pro |!*.pth
960 |Small|bitnet-b1.58-2B-4T                 |1.2  |Chat                   |mit        |microsoft/bitnet-b1.58-2B-4T |
961 |Extra|gpt-j-6b                           |72.6 |Chat                   |apache-2.0 |EleutherAI/gpt-j-6b |
962 |Extra|Qwen3-Coder-480B-A35B-Instruct     |960.3|Chat                   |apache-2.0 |Qwen/Qwen3-Coder-480B-A35B-Instruct |
963 |Lic  |ACE-Music-V1-Flash                 |26.7 |Audio                  |ace-music-v1-flash-com|ACE-Music/ACE-Music-V1-Flash |
965 |Extra|Spark-X2.5-4B                      |8.2  |Chat                   |apache-2.0 |XHToken/Spark-X2.5-4B |
966 |Extra|dots.ocr                           |6.1  |Vision chat            |mit        |dots-studio/dots.ocr |
967 |Extra|Yi-34B                             |68.8 |Chat                   |apache-2.0 |01-ai/Yi-34B |!*.bin
968 |Extra|Qwen2-VL-7B-Instruct               |16.6 |Vision chat            |apache-2.0 |Qwen/Qwen2-VL-7B-Instruct |
969 |Extra|Qwen3.6-27B-MTP Q4_K_M             |18.0 |Vision chat            |apache-2.0 |unsloth/Qwen3.6-27B-MTP-GGUF |Qwen3.6-27B-Q4_K_M.gguf;mmproj-F16.gguf
970 |Extra|Qwen3.8-Flash-Next-GSQ-RCO IQ3_XXS |76.7 |Vision chat            |apache-2.0 |ISTA-DASLab/Qwen3.8-Flash-Next-GSQ-RCO-GGUF |IQ3_XXS/Qwen3.8-Flash-Next-GSQ-RCO-IQ3_XXS-0*-of-*.gguf;mmproj-Qwen3.8-Flash-Next-BF16.gguf
971 |Extra|Xing4.1-Preview                    |573.2|Chat                   |apache-2.0 |XingChen-AGI/Xing4.1-Preview |
972 |Extra|flint                              |79.6 |Chat                   |apache-2.0 |RecursiveSI/flint |
973 |Extra|Inkling-2-Mini-GSQ-RCO IQ3_S       |12.1 |Chat                   |apache-2.0 |ISTA-DASLab/Inkling-2-Mini-GSQ-RCO-GGUF |Inkling-2-Mini-GSQ-RCO-IQ3_S.gguf;mmproj-Inkling-2-Mini-BF16.gguf
974 |Extra|Qwen3-235B-A22B                    |470.2|Chat                   |apache-2.0 |Qwen/Qwen3-235B-A22B |
975 |Extra|falcon-7b                          |14.4 |Chat                   |apache-2.0 |tiiuae/falcon-7b |!*.bin
976 |Extra|InfiX-V1-base                      |421.3|Chat                   |mit        |InfiX-ai/InfiX-V1-base |
977 |Lic  |supertonic-3                       |0.4  |Text to speech         |openrail   |Supertone/supertonic-3 |
978 |Extra|Spark-X2.6-4B                      |8.2  |Chat                   |apache-2.0 |XHToken/Spark-X2.6-4B |
979 |Extra|Nanbeige4.1-3B                     |7.9  |Chat                   |apache-2.0 |Nanbeige/Nanbeige4.1-3B |
980 |Lic  |Laguna-S-2.1                       |235.1|Chat                   |openmdw-1.1|poolside/Laguna-S-2.1 |
981 |Lic  |NVIDIA-Nemotron-3.5-Transcribe-30B-A4B|67.5 |Speech to text         |openmdw-1.1|nvidia/NVIDIA-Nemotron-3.5-Transcribe-30B-A4B |
982 |Extra|Ornith-1.0-35B Q4_K_M              |21.2 |Chat                   |mit        |ornith-ai/Ornith-1.0-35B-GGUF |ornith-1.0-35b-Q4_K_M.gguf
983 |Lic  |Breeze-TTS-2                       |7.7  |Text to speech         |breezeblue-research-an|BreezeBlue/Breeze-TTS-2 |
984 |Extra|Lumine2                            |19.3 |Vision chat            |apache-2.0 |LumineResearch/Lumine2 |
985 |Extra|Nanbeige4.3-33B                    |66.3 |Chat                   |apache-2.0 |Nanbeige/Nanbeige4.3-33B |
986 |Extra|falcon-7b-instruct                 |56.6 |Chat                   |apache-2.0 |tiiuae/falcon-7b-instruct |
987 |Extra|Ace-Step1.5                        |10.1 |Audio                  |mit        |ACE-Music/Ace-Step1.5 |!*.pt
988 |Lic  |fuyu-8b                            |18.8 |Vision chat            |cc-by-nc-4.0|adept/fuyu-8b |
989 |Small|mirage                             |0.2  |Vision chat            |apache-2.0 |Cactus-Compute/mirage |
990 |Extra|Ornith-1.5-35B-A3B                 |71.9 |Chat                   |mit        |ornith-ai/Ornith-1.5-35B-A3B |
991 |Extra|Bienenelfe-1                       |78.9 |Chat                   |apache-2.0 |Aleph-Alpha/Bienenelfe-1 |
992 |Extra|Qwen3.6-27B Q4_K_M                 |17.7 |Vision chat            |apache-2.0 |unsloth/Qwen3.6-27B-GGUF |Qwen3.6-27B-Q4_K_M.gguf;mmproj-F16.gguf
993 |Extra|Qwen4-35B-A3B-OBLITERATED          |208.3|Vision chat            |apache-2.0 |OBLITERATUS/Qwen4-35B-A3B-OBLITERATED |
994 |Extra|maya1                              |6.7  |Text to speech         |apache-2.0 |maya-research/maya1 |
995 |Small|vit-gpt2-image-captioning          |1.0  |OCR / captions         |apache-2.0 |nlpconnect/vit-gpt2-image-captioning |
996 |Extra|gemma-4-12B                        |24.0 |Multimodal             |apache-2.0 |google/gemma-4-12B |
997 |Extra|clef-flash                         |19.1 |Vision chat            |apache-2.0 |Cloudflare/clef-flash |
998 |Lic  |higgs-tts-3-4b                     |9.3  |Text to speech         |boson-higgs-tts-3-rese|bosonai/higgs-tts-3-4b |
999 |Extra|Swift-Qwen4-35B-A3B                |113.7|Vision chat            |apache-2.0 |ukisai/Swift-Qwen4-35B-A3B |
1000|Extra|Qwen4-35B-A3B-Unbound Q4_K_M       |38.2 |Vision chat            |apache-2.0 |nokeepai/Qwen4-35B-A3B-Unbound-GGUF |Q4_K_M/Qwen4-35B-A3B-Unbound-Q4_K_M-0*-of-*.gguf;mmproj-BF16.gguf
415 |Extra|loyal-6gb                          |6.2  |Chat                   |apache-2.0 |LoyalAI/loyal-6gb |loyal-6gb.gguf
416 |Extra|Relic-Y2K-20B-Chat                 |40.7 |Chat                   |apache-2.0 |GeneralReasoning/Relic-Y2K-20B-Chat |
417 |Extra|Muse-Glimmer-1.5-30B Q4_K          |17.4 |Vision chat            |apache-2.0 |meta-models/Muse-Glimmer-1.5-30B-GGUF |Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf;mmproj-Muse-Glimmer-1.5-30B-INT4.gguf
418 |Small|caramel-2                          |2.4  |Text to speech         |apache-2.0 |naklecha/caramel-2 |
419 |Lic  |NVIDIA-Nemotron-3.5-Decision-8B-NVFP4|7.1  |Model                  |openmdw-1.1|nvidia/NVIDIA-Nemotron-3.5-Decision-8B-NVFP4 |
420 |Lic  |Mistral-5-Nano-Basalt              |59.2 |Model                  |mistral-5-ecosystem-op|jesdga/Mistral-5-Nano-Basalt |
421 |Extra|Muse-Glimmer-1.5-30B-GSQ-RCO IQ3_S |17.3 |Vision chat            |apache-2.0 |ISTA-DASLab/Muse-Glimmer-1.5-30B-GSQ-RCO-GGUF |Muse-Glimmer-1.5-30B-GSQ-RCO-IQ3_S.gguf;mmproj-Muse-Glimmer-1.5-30B-BF16.gguf
433 |Lic  |dust-research-v1-9b                |18.8 |Vision chat            |cc-by-nc-4.0|Sandflow/dust-research-v1-9b |
450 |Extra|Qwen4-35B-A3B-Fable-5-Coding-Distilled Q4_K_M|22.0 |Chat                   |apache-2.0 |banyohavlusu23/Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF |Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF-Q4_K_M.gguf
471 |Lic  |Minimax-h3_Singularity_V3          |121.4|Model                  |unstated   |DataifyResearch/Minimax-h3_Singularity_V3 |
473 |Extra|SmolSwarm-9B                       |18.9 |Chat                   |apache-2.0 |HuggingFaceSwarms/SmolSwarm-9B |
502 |Extra|hydra-1-flash                      |328.4|Chat                   |mit        |perplexity-ai/hydra-1-flash |
526 |Extra|sabi-noema-1.5                     |54.8 |Chat                   |apache-2.0 |sabicap/sabi-noema-1.5 |
555 |Extra|Muse-Glimmer-1.5-30B-NVFP4         |17.4 |Vision chat            |apache-2.0 |meta-models/Muse-Glimmer-1.5-30B-NVFP4 |
964 |Extra|DeepSeek-V4.1-Flash-1214-Uncensored-GSQ-RCO IQ2_XS|293.1|Chat                   |mit        |AtomicChat/DeepSeek-V4.1-Flash-1214-Uncensored-GSQ-RCO-GGUF |DeepSeek-V4.1-Flash-1214-GSQ-RCO-IQ2_XS-0*-of-*.gguf;mmproj-DeepSeek-V4.1-Flash-1214-BF16.gguf

# --- Software: more ways to run models ---
1001|Core |Strata                            |-    |Big models on small cards     |MIT        |gh:Niko1221/Strata |
1002|Extra|llama-swap                        |-    |Switches models by itself     |MIT        |gh:mostlygeek/llama-swap |
1003|Extra|ik_llama.cpp                      |-    |llama.cpp with extra formats  |MIT        |web:https://github.com/ikawrakow/ik_llama.cpp |
1004|Extra|TabbyAPI                          |-    |Serves EXL2 and EXL3 models   |AGPL-3.0   |web:https://github.com/theroyallab/tabbyAPI |
1005|Extra|KTransformers                     |-    |Splits models over GPU and CPU|Apache-2.0 |web:https://github.com/kvcache-ai/ktransformers |
1006|Extra|OpenVINO                          |-    |Runs models on Intel chips    |Apache-2.0 |web:https://github.com/openvinotoolkit/openvino |
1007|Extra|GenieX                            |-    |Runs models on Snapdragon PCs |BSD-3-Clause|gh:qualcomm/GenieX |
1008|Extra|Foundry Local                     |-    |Microsoft local model runner  |See repo   |web:https://github.com/microsoft/foundry-local |
1009|Extra|ONNX Runtime GenAI                |-    |Runs ONNX language models     |MIT        |gh:microsoft/onnxruntime-genai |
1010|Extra|MNN                               |-    |Small fast runner             |Apache-2.0 |gh:alibaba/MNN |
1011|Extra|LiteRT-LM                         |-    |Google on-device runner       |Apache-2.0 |web:https://github.com/google-ai-edge/LiteRT-LM |
1012|Extra|BitNet                            |-    |Runs 1-bit models on a CPU    |MIT        |web:https://github.com/microsoft/BitNet |
1013|Extra|exo                               |-    |Joins several computers       |Apache-2.0 |web:https://github.com/exo-explore/exo |
1014|Extra|distributed-llama                 |-    |Joins several computers       |MIT        |web:https://github.com/b4rtaz/distributed-llama |
1015|Extra|OpenLLM                           |-    |Serves models over an API     |Apache-2.0 |web:https://github.com/bentoml/OpenLLM |
1016|Extra|LMDeploy                          |-    |Fast model server             |Apache-2.0 |web:https://github.com/InternLM/lmdeploy |
1017|Extra|LMCache                           |-    |Speeds up long chats          |Apache-2.0 |web:https://github.com/LMCache/LMCache |
1018|Extra|TensorRT LLM                      |-    |Fast runner for NVIDIA cards  |See repo   |web:https://github.com/NVIDIA/TensorRT-LLM |

# --- Software: chat apps and agents ---
1019|Core |Cherry Studio                     |-    |Desktop chat app              |AGPL-3.0   |gh:CherryHQ/cherry-studio |
1020|Extra|LibreChat                         |-    |Self-hosted chat page         |MIT        |web:https://github.com/LibreChat-AI/LibreChat |
1021|Extra|LobeHub                           |-    |Chat app with agents          |See repo   |gh:lobehub/lobehub |
1022|Extra|Chatbox                           |-    |Simple desktop chat app       |GPL-3.0    |web:https://github.com/chatboxai/chatbox |
1023|Extra|Page Assist                       |-    |Local models in your browser  |MIT        |web:https://github.com/n4ze3m/page-assist |
1024|Extra|Khoj                              |-    |Assistant for your own files  |AGPL-3.0   |web:https://github.com/khoj-ai/khoj |
1025|Extra|Onyx                              |-    |Search and chat over documents|See repo   |gh:onyx-dot-app/onyx |
1026|Extra|RAGFlow                           |-    |Question answering over documents|Apache-2.0 |web:https://github.com/infiniflow/ragflow |
1027|Extra|PrivateGPT                        |-    |Private document chat         |Apache-2.0 |web:https://github.com/zylon-ai/private-gpt |
1028|Extra|Dify                              |-    |Builds AI apps and workflows  |See repo   |web:https://github.com/langgenius/dify |
1029|Extra|Langflow                          |-    |Drag-and-drop AI workflows    |MIT        |web:https://github.com/langflow-ai/langflow |
1030|Extra|n8n                               |-    |Automation with AI steps      |See repo   |web:https://github.com/n8n-io/n8n |
1031|Core |OpenCode                          |-    |Coding agent                  |MIT        |gh:anomalyco/opencode |
1032|Extra|Goose                             |-    |General agent                 |Apache-2.0 |gh:aaif-goose/goose |
1033|Extra|OpenHands                         |-    |Coding agent                  |MIT        |gh:OpenHands/OpenHands |
1034|Extra|Crush                             |-    |Coding agent in a terminal    |See repo   |gh:charmbracelet/crush |
1035|Extra|Kilo Code                         |-    |Coding agent for editors      |MIT        |web:https://github.com/Kilo-Org/kilocode |
1036|Extra|Qwen Code                         |-    |Coding agent in a terminal    |Apache-2.0 |web:https://github.com/QwenLM/qwen-code |
1037|Extra|Zed                               |-    |Code editor with local models |GPL-3.0    |gh:zed-industries/zed |
1038|Extra|llama.vscode                      |-    |Local code completion in VS Code|MIT        |web:https://github.com/ggml-org/llama.vscode |
1039|Extra|OpenClaw                          |-    |Personal agent                |MIT        |web:https://github.com/openclaw/openclaw |

# --- Software: images, video, voice and documents ---
1040|Core |Stability Matrix                  |-    |Installs image tools for you  |AGPL-3.0   |gh:LykosAI/StabilityMatrix |
1041|Core |Pinokio                           |-    |One-click installer for AI apps|MIT        |gh:pinokiocomputer/pinokio |
1042|Extra|Krita AI Diffusion                |-    |AI painting inside Krita      |GPL-3.0    |gh:Acly/krita-ai-diffusion |
1043|Extra|FramePack                         |-    |Long video on small cards     |Apache-2.0 |gh:lllyasviel/FramePack |
1044|Extra|SD.Next                           |-    |Image and video web page      |Apache-2.0 |web:https://github.com/vladmandic/sdnext |
1045|Extra|Upscayl                           |-    |Enlarges pictures             |AGPL-3.0   |gh:upscayl/upscayl |
1046|Extra|Video2X                           |-    |Enlarges and smooths video    |See repo   |gh:k4yt3x/video2x |
1047|Extra|RIFE ncnn Vulkan                  |-    |Smooths video motion          |MIT        |gh:nihui/rife-ncnn-vulkan |
1048|Extra|Subtitle Edit                     |-    |Subtitles with speech to text |MIT        |gh:SubtitleEdit/subtitleedit |
1049|Core |Handy                             |-    |Dictation anywhere in Windows |MIT        |gh:cjpais/Handy |
1050|Extra|Vibe                              |-    |Transcribes audio and video   |MIT        |gh:thewh1teagle/vibe |
1051|Extra|WhisperX                          |-    |Transcripts with speakers     |BSD-2-Clause|web:https://github.com/m-bain/whisperX |
1052|Extra|sherpa-onnx                       |-    |Speech tools without internet |Apache-2.0 |web:https://github.com/k2-fsa/sherpa-onnx |
1053|Extra|TTS WebUI                         |-    |Many voices in one page       |MIT        |web:https://github.com/rsxdalv/TTS-WebUI |
1054|Extra|Ultimate Vocal Remover            |-    |Splits voice from music       |See repo   |gh:Anjok07/ultimatevocalremovergui |
1055|Extra|Docling                           |-    |Turns documents into text     |MIT        |web:https://github.com/docling-project/docling |
1056|Extra|MinerU                            |-    |Turns PDFs into text          |See repo   |web:https://github.com/opendatalab/MinerU |
1057|Extra|MarkItDown                        |-    |Office files to Markdown      |MIT        |web:https://github.com/microsoft/markitdown |
1058|Extra|OCRmyPDF                          |-    |Makes scanned PDFs searchable |MPL-2.0    |web:https://github.com/ocrmypdf/OCRmyPDF |
1059|Extra|Tesseract OCR                     |-    |Reads text in pictures        |Apache-2.0 |gh:tesseract-ocr/tesseract |
1060|Extra|Paperless-ngx                     |-    |Document archive              |GPL-3.0    |web:https://github.com/paperless-ngx/paperless-ngx |

# --- Software: tuning, testing and monitoring ---
1061|Extra|LlamaFactory                      |-    |Trains language models        |Apache-2.0 |web:https://github.com/hiyouga/LlamaFactory |
1062|Extra|Axolotl                           |-    |Trains language models        |Apache-2.0 |web:https://github.com/axolotl-ai-cloud/axolotl |
1063|Extra|sd-scripts                        |-    |Trains image models           |Apache-2.0 |web:https://github.com/kohya-ss/sd-scripts |
1064|Extra|mergekit                          |-    |Merges models                 |LGPL-3.0   |web:https://github.com/arcee-ai/mergekit |
1065|Extra|LLM Compressor                    |-    |Shrinks models                |Apache-2.0 |web:https://github.com/vllm-project/llm-compressor |
1066|Extra|LM Evaluation Harness             |-    |Scores language models        |MIT        |web:https://github.com/EleutherAI/lm-evaluation-harness |
1067|Core |Netron                            |-    |Looks inside model files      |MIT        |gh:lutzroeder/netron |
1068|Extra|Libre Hardware Monitor            |-    |Temperatures and load         |MPL-2.0    |gh:LibreHardwareMonitor/LibreHardwareMonitor |
1069|Extra|Qdrant                            |-    |Search index for documents    |Apache-2.0 |gh:qdrant/qdrant |
1070|Extra|Chroma                            |-    |Search index for documents    |Apache-2.0 |web:https://github.com/chroma-core/chroma |
1071|Extra|SearXNG                           |-    |Private web search            |AGPL-3.0   |web:https://github.com/searxng/searxng |

# --- Software: offline readers and charts ---
1072|Core |Kiwix reader                      |-    |Opens .zim knowledge packs    |GPL-3.0    |web:https://github.com/kiwix/kiwix-desktop |
1073|Core |OpenCPN                           |-    |Chart plotter for NOAA charts |GPL-2.0    |gh:OpenCPN/OpenCPN |
1074|Core |Zeal                              |-    |Offline programming manuals   |GPL-3.0    |gh:zealdocs/zeal |
1075|Extra|QGIS                              |-    |Opens maps and chart data     |GPL-2.0    |web:https://qgis.org/download/ |
1076|Extra|calibre                           |-    |E-book library                |GPL-3.0    |gh:kovidgoyal/calibre |
1077|Extra|Kolibri                           |-    |Offline school                |MIT        |gh:learningequality/kolibri |
1078|Extra|Project NOMAD                     |-    |Offline knowledge server      |Apache-2.0 |web:https://github.com/Crosstalk-Solutions/project-nomad |
1079|Extra|ArchiveBox                        |-    |Saves web pages               |MIT        |web:https://github.com/ArchiveBox/ArchiveBox |
1080|Extra|Zimit                             |-    |Makes .zim packs from web sites|GPL-3.0    |web:https://github.com/openzim/zimit |

# --- Knowledge: encyclopedias and reference ---
1081|Core |Wikipedia English with pictures    |127.4|Encyclopedia                  |CC-BY-SA   |zim:wikipedia/wikipedia_en_all_maxi |
1082|Extra|Wikipedia English text only        |52.69|Encyclopedia                  |CC-BY-SA   |zim:wikipedia/wikipedia_en_all_nopic |
1083|Small|Wikipedia English introductions    |14.39|Encyclopedia                  |CC-BY-SA   |zim:wikipedia/wikipedia_en_all_mini |
1084|Extra|Wikipedia top million with pictures|49.39|Encyclopedia                  |CC-BY-SA   |zim:wikipedia/wikipedia_en_top1m_maxi |
1085|Small|Wikipedia Computing                |1.081|Encyclopedia                  |CC-BY-SA   |zim:wikipedia/wikipedia_en_computer_maxi |
1086|Small|Wikipedia Physics                  |0.912|Encyclopedia                  |CC-BY-SA   |zim:wikipedia/wikipedia_en_physics_maxi |
1087|Small|Wikipedia Chemistry                |0.384|Encyclopedia                  |CC-BY-SA   |zim:wikipedia/wikipedia_en_chemistry_maxi |
1088|Small|Wikipedia Geography                |1.233|Encyclopedia                  |CC-BY-SA   |zim:wikipedia/wikipedia_en_geography_maxi |
1089|Small|Wikipedia History                  |1.991|Encyclopedia                  |CC-BY-SA   |zim:wikipedia/wikipedia_en_history_maxi |
1090|Extra|Wiktionary English                 |14.85|Dictionary                    |CC-BY-SA   |zim:wiktionary/wiktionary_en_all_nopic |
1091|Small|Wikivoyage English                 |1.081|Travel guide                  |CC-BY-SA   |zim:wikivoyage/wikivoyage_en_all_maxi |
1092|Extra|Wikisource English                 |8.616|Historic texts                |CC-BY-SA   |zim:wikisource/wikisource_en_all_maxi |
1093|Small|Wikiquote English                  |0.9989|Quotations                    |CC-BY-SA   |zim:wikiquote/wikiquote_en_all_maxi |

# --- Knowledge: books and courses ---
1094|Extra|Project Gutenberg English          |221.3|Public-domain books           |Public domain|zim:gutenberg/gutenberg_en_all |
1095|Extra|Gutenberg Science                  |17.72|Public-domain books           |Public domain|zim:gutenberg/gutenberg_en_lcc-q |
1096|Extra|Gutenberg Technology               |13.15|Public-domain books           |Public domain|zim:gutenberg/gutenberg_en_lcc-t |
1097|Small|Gutenberg Naval Science            |1.369|Public-domain books           |Public domain|zim:gutenberg/gutenberg_en_lcc-v |
1098|Core |OpenStax textbooks                 |5    |College textbooks, pick titles|CC-BY / CC-BY-NC-SA|osx:books |
1099|Small|Wikibooks English                  |4.74 |Textbooks                     |CC-BY-SA   |zim:wikibooks/wikibooks_en_all_maxi |
1100|Small|Wikiversity English                |2.11 |Courses                       |CC-BY-SA   |zim:wikiversity/wikiversity_en_all_maxi |
1101|Small|LibreTexts Engineering             |0.6784|Textbooks                     |See pack   |zim:libretexts/libretexts.org_en_eng |
1102|Small|LibreTexts Mathematics             |0.8306|Textbooks                     |See pack   |zim:libretexts/libretexts.org_en_math |
1103|Small|LibreTexts Physics                 |0.5596|Textbooks                     |See pack   |zim:libretexts/libretexts.org_en_phys |
1104|Small|LibreTexts Chemistry               |2.183|Textbooks                     |See pack   |zim:libretexts/libretexts.org_en_chem |
1105|Small|LibreTexts Biology                 |2.241|Textbooks                     |See pack   |zim:libretexts/libretexts.org_en_bio |
1106|Extra|Crash Course videos                |24.75|Video lessons                 |See pack   |zim:other/crashcourse_en_all |
1107|Extra|TED talks on technology            |17.65|Video talks                   |CC-BY-NC-ND|zim:ted/ted_mul_technology |
1108|Small|TED talks on AI                    |3.821|Video talks                   |CC-BY-NC-ND|zim:ted/ted_mul_ai |
1109|Small|PhET science simulations           |0.1149|Interactive lessons           |CC-BY      |zim:phet/phet_en_all |

# --- Knowledge: programming and repair ---
1110|Core |iFixit repair guides               |4.261|Repair guides                 |CC-BY-NC-SA|zim:ifixit/ifixit_en_all |
1111|Extra|Stack Overflow                     |114.9|Programming Q&A               |CC-BY-SA   |zim:stack_exchange/stackoverflow.com_en_all |
1112|Small|Super User                         |4.014|Computer Q&A                  |CC-BY-SA   |zim:stack_exchange/superuser.com_en_all |
1113|Small|Ask Ubuntu                         |2.767|Linux Q&A                     |CC-BY-SA   |zim:stack_exchange/askubuntu.com_en_all |
1114|Small|Server Fault                       |1.636|Server Q&A                    |CC-BY-SA   |zim:stack_exchange/serverfault.com_en_all |
1115|Small|Electronics Stack Exchange         |4.261|Electronics Q&A               |CC-BY-SA   |zim:stack_exchange/electronics.stackexchange.com_en_all |
1116|Small|Home Improvement Stack Exchange    |2.086|DIY Q&A                       |CC-BY-SA   |zim:stack_exchange/diy.stackexchange.com_en_all |
1117|Small|Motor Vehicle Stack Exchange       |0.3417|Engine and vehicle Q&A        |CC-BY-SA   |zim:stack_exchange/mechanics.stackexchange.com_en_all |
1118|Small|Reverse Engineering Stack Exchange |0.1153|Reverse engineering Q&A       |CC-BY-SA   |zim:stack_exchange/reverseengineering.stackexchange.com_en_all |
1119|Small|Game Development Stack Exchange    |0.5335|Game making Q&A               |CC-BY-SA   |zim:stack_exchange/gamedev.stackexchange.com_en_all |
1120|Small|Blender Stack Exchange             |2.869|3D Q&A                        |CC-BY-SA   |zim:stack_exchange/blender.stackexchange.com_en_all |
1121|Small|AI Stack Exchange                  |0.105|AI Q&A                        |CC-BY-SA   |zim:stack_exchange/ai.stackexchange.com_en_all |
1122|Small|DevDocs Python                     |0.004776|Programming manual            |See pack   |zim:devdocs/devdocs_en_python |
1123|Small|DevDocs PowerShell                 |0.001988|Programming manual            |See pack   |zim:devdocs/devdocs_en_powershell |
1124|Small|DevDocs JavaScript                 |0.002641|Programming manual            |See pack   |zim:devdocs/devdocs_en_javascript |
1125|Small|DevDocs Cpp                        |0.008049|Programming manual            |See pack   |zim:devdocs/devdocs_en_cpp |
1126|Small|DevDocs C                          |0.001357|Programming manual            |See pack   |zim:devdocs/devdocs_en_c |
1127|Small|DevDocs Rust                       |0.00623|Programming manual            |See pack   |zim:devdocs/devdocs_en_rust |
1128|Small|DevDocs Git                        |0.001589|Programming manual            |See pack   |zim:devdocs/devdocs_en_git |
1129|Small|DevDocs PyTorch                    |0.006397|Programming manual            |See pack   |zim:devdocs/devdocs_en_pytorch |
1130|Small|DevDocs NumPy                      |0.005248|Programming manual            |See pack   |zim:devdocs/devdocs_en_numpy |
1131|Small|DevDocs Godot                      |0.001961|Game engine manual            |See pack   |zim:devdocs/devdocs_en_godot |
1132|Small|Arch Linux Wiki                    |0.03831|Linux guide                   |See pack   |zim:other/archlinux_en_all_maxi |

# --- Knowledge: health and field manuals ---
1133|Small|Wikipedia Medicine                 |1.864|Medical encyclopedia          |CC-BY-SA   |zim:wikipedia/wikipedia_en_medicine_maxi |
1134|Small|MedlinePlus                        |1.945|Health library                |Public domain, mostly|zim:zimit/medlineplus.gov_en_all |
1135|Small|CDC Travel Health                  |0.1783|Travel health                 |Public domain, mostly|zim:zimit/wwwnc.cdc.gov_en_all |
1136|Small|NHS Medicines                      |0.01532|Medicine guide                |See pack   |zim:zimit/nhs.uk_en_medicines |
1137|Small|Military Medicine                  |0.06499|Field medicine                |See pack   |zim:zimit/irp.fas.org_en_military-medicine |
1138|Extra|US Army publications               |8.232|Field manuals                 |Public domain, mostly|zim:zimit/armypubs_en_all |
1139|Small|Appropedia                         |0.5816|Self-reliance how-to          |CC-BY-SA   |zim:other/appropedia_en_all_maxi |

# --- Knowledge: science papers ---
1140|Small|arXiv metadata snapshot            |2.701|Titles and abstracts          |CC0        |data:librarian-bots/arxiv-metadata-snapshot |
1141|Extra|arXiv papers (open licence)        |6.263|Full text                     |See each paper|data:common-pile/arxiv_papers |

# --- Knowledge: nautical charts and Coast Pilot ---
1142|Core |NOAA charts, all US waters         |0.7981|ENC charts                    |US Government|file:https://charts.noaa.gov/ENCs/All_ENCs.zip |
1143|Core |NOAA charts, California            |0.05247|ENC charts                    |US Government|file:https://charts.noaa.gov/ENCs/CA_ENCs.zip |
1144|Small|NOAA charts, Coast Guard District 11|0.05481|ENC charts                    |US Government|file:https://charts.noaa.gov/ENCs/11CGD_ENCs.zip |
1145|Small|NOAA charts, Oregon                |0.02164|ENC charts                    |US Government|file:https://charts.noaa.gov/ENCs/OR_ENCs.zip |
1146|Small|NOAA charts, Washington            |0.04152|ENC charts                    |US Government|file:https://charts.noaa.gov/ENCs/WA_ENCs.zip |
1147|Small|NOAA charts, Alaska                |0.2057|ENC charts                    |US Government|file:https://charts.noaa.gov/ENCs/AK_ENCs.zip |
1148|Small|NOAA charts, Hawaii                |0.01703|ENC charts                    |US Government|file:https://charts.noaa.gov/ENCs/HI_ENCs.zip |
1149|Small|NOAA charts, Florida               |0.06424|ENC charts                    |US Government|file:https://charts.noaa.gov/ENCs/FL_ENCs.zip |
1150|Small|NOAA charts, Texas                 |0.02901|ENC charts                    |US Government|file:https://charts.noaa.gov/ENCs/TX_ENCs.zip |
1151|Small|Coast Pilot 1                      |0.007765|Maine to Cape Cod             |US Government|file:https://nauticalcharts.noaa.gov/publications/coast-pilot/files/cp1/CPB1_WEB.pdf |
1152|Small|Coast Pilot 2                      |0.007906|Cape Cod to Sandy Hook        |US Government|file:https://nauticalcharts.noaa.gov/publications/coast-pilot/files/cp2/CPB2_WEB.pdf |
1153|Small|Coast Pilot 3                      |0.007248|Sandy Hook to Cape Henry      |US Government|file:https://nauticalcharts.noaa.gov/publications/coast-pilot/files/cp3/CPB3_WEB.pdf |
1154|Small|Coast Pilot 4                      |0.007164|Cape Henry to Key West        |US Government|file:https://nauticalcharts.noaa.gov/publications/coast-pilot/files/cp4/CPB4_WEB.pdf |
1155|Small|Coast Pilot 5                      |0.008536|Gulf, Puerto Rico, USVI       |US Government|file:https://nauticalcharts.noaa.gov/publications/coast-pilot/files/cp5/CPB5_WEB.pdf |
1156|Small|Coast Pilot 6                      |0.008054|Great Lakes                   |US Government|file:https://nauticalcharts.noaa.gov/publications/coast-pilot/files/cp6/CPB6_WEB.pdf |
1157|Core |Coast Pilot 7                      |0.004982|California                    |US Government|file:https://nauticalcharts.noaa.gov/publications/coast-pilot/files/cp7/CPB7_WEB.pdf |
1158|Small|Coast Pilot 8                      |0.007909|Alaska, southeast             |US Government|file:https://nauticalcharts.noaa.gov/publications/coast-pilot/files/cp8/CPB8_WEB.pdf |
1159|Small|Coast Pilot 9                      |0.0103|Alaska, west and north        |US Government|file:https://nauticalcharts.noaa.gov/publications/coast-pilot/files/cp9/CPB9_WEB.pdf |
1160|Small|Coast Pilot 10                     |0.006813|Oregon, Washington, Hawaii    |US Government|file:https://nauticalcharts.noaa.gov/publications/coast-pilot/files/cp10/CPB10_WEB.pdf |

# --- Knowledge: maps ---
1161|Core |OpenStreetMap California           |1.342|Map data                      |ODbL       |file:https://download.geofabrik.de/north-america/us/california-latest.osm.pbf |
1162|Small|OpenStreetMap Southern California  |0.6751|Map data                      |ODbL       |file:https://download.geofabrik.de/north-america/us/california/socal-latest.osm.pbf |
1163|Extra|OpenStreetMap United States        |12.35|Map data                      |ODbL       |file:https://download.geofabrik.de/north-america/us/us-latest.osm.pbf |
1164|Small|OpenStreetMap Mexico               |0.6518|Map data                      |ODbL       |file:https://download.geofabrik.de/north-america/mexico-latest.osm.pbf |
1165|Extra|OpenStreetMap Canada               |6.471|Map data                      |ODbL       |file:https://download.geofabrik.de/north-america/canada-latest.osm.pbf |
1166|Extra|OpenStreetMap North America        |19.61|Map data                      |ODbL       |file:https://download.geofabrik.de/north-america-latest.osm.pbf |
1167|Extra|OpenStreetMap whole planet         |96.46|Map data                      |ODbL       |file:https://planet.openstreetmap.org/pbf/planet-latest.osm.pbf |

# --- Weather and climate ---
1200|Core |AIFS Single 1.1 (ECMWF)            |0.995|Global weather forecast       |CC-BY-4.0  |ecmwf/aifs-single-1.1 |
1201|Extra|AIFS Ensemble 1.0 (ECMWF)          |0.925|Forecast with spread          |CC-BY-4.0  |ecmwf/aifs-ens-1.0 |
1202|Extra|WeatherNext 2 community            |2.17|Global weather forecast       |CC-BY-4.0  |weathernext-community/weathernext2 |
1203|Extra|WeatherNext Cyclones community     |2.17|Tropical cyclones             |CC-BY-4.0  |weathernext-community/weathernext-cyclones |
1204|Core |Aurora (Microsoft)                 |41.2|Weather, waves, air           |MIT        |microsoft/aurora |
1205|Small|Aurora waves only                  |5.07|Ocean wave forecast           |MIT        |microsoft/aurora |aurora-0.25-wave.ckpt;*wave*.pickle
1206|Extra|FourCastNet 3 (NVIDIA)             |2.85|Global weather forecast       |Apache-2.0 |nvidia/fourcastnet3 |
1207|Extra|Prithvi WxC 2.3B rollout           |28.5|Weather and climate           |Apache-2.0 |ibm-nasa-geospatial/Prithvi-WxC-1.0-2300M-rollout |
1208|Extra|Granite weather downscaling        |33.1|Finer weather maps            |CDLA-Permissive-2.0|ibm-granite/granite-geospatial-wxc-downscaling |
1209|Lic  |ClimateGPT 7B                      |13.5|Chat about climate            |climategpt-community|eci-io/climategpt-7b |
1210|Small|ClimateBERT F                      |0.333|Sorts climate texts           |Apache-2.0 |climatebert/distilroberta-base-climate-f |*.json;*.txt;model.safetensors

# --- Satellite and mapping ---
1211|Core |Prithvi EO 2.0 300M                |1.34|Reads satellite images        |Apache-2.0 |ibm-nasa-geospatial/Prithvi-EO-2.0-300M |
1212|Extra|Prithvi EO 2.0 600M                |2.65|Reads satellite images        |Apache-2.0 |ibm-nasa-geospatial/Prithvi-EO-2.0-600M |
1213|Small|Prithvi EO 2.0 floods              |1.28|Finds flooded land            |Apache-2.0 |ibm-nasa-geospatial/Prithvi-EO-2.0-300M-TL-Sen1Floods11 |
1214|Core |TerraMind 1.0 base                 |1.53|Radar and optical images      |Apache-2.0 |ibm-esa-geospatial/TerraMind-1.0-base |
1215|Extra|TerraMind 1.0 large                |3.8|Radar and optical images      |Apache-2.0 |ibm-esa-geospatial/TerraMind-1.0-large |
1216|Extra|Clay 1.5                           |5.16|Earth observation             |Apache-2.0 |made-with-clay/Clay |
1217|Extra|OlmoEarth v1 Base                  |1.66|Earth observation             |see page   |allenai/OlmoEarth-v1-Base |
1218|Extra|OlmoEarth v1 Large                 |5.35|Earth observation             |see page   |allenai/OlmoEarth-v1-Large |
1219|Extra|Satlas (torchgeo)                  |5.36|Aerial and satellite          |Apache-2.0 |torchgeo/satlas |
1220|Extra|RemoteCLIP                         |2.72|Search satellite images       |see page   |chendelong/RemoteCLIP |
1221|Small|Granite biomass                    |1.4|Measures vegetation           |Apache-2.0 |ibm-granite/granite-geospatial-biomass |
1222|Small|Granite land temperature           |2.51|Surface temperature           |Apache-2.0 |ibm-granite/granite-geospatial-land-surface-temperature |
1223|Lic  |DINOv3 ViT-L satellite             |1.21|Satellite image features      |dinov3-license|facebook/dinov3-vitl16-pretrain-sat493m | |gated
1224|Small|Thermal object detection (YOLOv8)  |0.00624|Finds things in infrared      |unstated   |foduucom/thermal-image-object-detection |best.pt;*.md

# --- Biology and chemistry ---
1225|Extra|ESM2 3B                            |11.4|Protein features              |MIT        |biohub/esm2_t36_3B_UR50D |*.json;*.txt;pytorch_model*.bin
1226|Extra|ESMFold v1                         |8.44|Protein shapes                |MIT        |biohub/esmfold_v1 |
1227|Extra|ProtT5 XL UniRef50                 |11.3|Protein features              |see page   |Rostlab/prot_t5_xl_uniref50 |*.json;*.model;pytorch_model.bin
1228|Small|ProtBERT                           |1.68|Protein features              |see page   |Rostlab/prot_bert |
1229|Small|DNABERT-2 117M                     |0.469|Reads DNA                     |Apache-2.0 |zhihan1996/DNABERT-2-117M |
1230|Small|Geneformer                         |3.58|Cell and gene activity        |Apache-2.0 |ctheodoris/Geneformer |
1232|Small|BiomedBERT                         |0.441|Medical texts                 |MIT        |microsoft/BiomedNLP-BiomedBERT-base-uncased-abstract-fulltext |*.json;*.txt;*.md;pytorch_model.bin
1233|Extra|BioGPT Large                       |6.29|Medical writing               |MIT        |microsoft/BioGPT-Large |
1234|Core |BioCLIP 2                          |1.71|Recognises species            |MIT        |imageomics/bioclip-2 |*.json;*.txt;*.safetensors
1235|Small|ChemBERTa 77M                      |0.0138|Reads molecules               |see page   |DeepChem/ChemBERTa-77M-MLM |
1236|Extra|ChemLLM 7B Chat                    |15.5|Chemistry chat                |Apache-2.0 |AI4Chem/ChemLLM-7B-Chat |

# --- ControlNets and style add-ons ---
1237|Core |ControlNet Union SDXL              |5.03|Steers SDXL by sketch or pose |Apache-2.0 |xinsir/controlnet-union-sdxl-1.0 |*.safetensors;*.json
1238|Small|ControlNet Tile SDXL               |2.5|Adds detail in SDXL           |Apache-2.0 |xinsir/controlnet-tile-sdxl-1.0 |*.safetensors;*.json
1239|Extra|ControlNet 1.1 for SD 1.5 (fp16)   |12.7|Steers Stable Diffusion 1.5   |openrail   |comfyanonymous/ControlNet-v1-1_fp16_safetensors |
1240|Extra|ControlNet 1.1 originals           |20.2|Steers Stable Diffusion 1.5   |openrail   |lllyasviel/ControlNet-v1-1 |
1241|Small|ControlNet Canny SDXL              |2.5|Steers SDXL by outline        |openrail++ |diffusers/controlnet-canny-sdxl-1.0 |diffusion_pytorch_model.fp16.safetensors;*.json
1242|Small|ControlNet Depth SDXL              |2.5|Steers SDXL by depth          |openrail++ |diffusers/controlnet-depth-sdxl-1.0 |diffusion_pytorch_model.fp16.safetensors;*.json
1243|Small|ControlNet OpenPose SDXL           |5|Steers SDXL by pose           |other      |thibaud/controlnet-openpose-sdxl-1.0 |OpenPoseXL2.safetensors;*.json
1244|Lic  |FLUX.1 ControlNet Union Pro 2.0    |4.29|Steers FLUX.1 dev             |flux-1-dev-nc|Shakker-Labs/FLUX.1-dev-ControlNet-Union-Pro-2.0 |
1245|Lic  |FLUX.1 ControlNet Upscaler         |3.59|Upscales with FLUX.1 dev      |flux-1-dev-nc|jasperai/Flux.1-dev-Controlnet-Upscaler |
1246|Core |Qwen-Image ControlNet Union        |3.54|Steers Qwen-Image             |Apache-2.0 |InstantX/Qwen-Image-ControlNet-Union |
1247|Extra|Qwen-Image 2512 Fun ControlNet     |7.04|Steers Qwen-Image 2512        |Apache-2.0 |alibaba-pai/Qwen-Image-2512-Fun-Controlnet-Union |
1248|Extra|Z-Image Turbo Fun ControlNet 2.1   |53.1|Steers Z-Image Turbo          |Apache-2.0 |alibaba-pai/Z-Image-Turbo-Fun-Controlnet-Union-2.1 |
1249|Lic  |Control-LoRA SDXL (Stability)      |8.37|Small SDXL controls           |other      |stabilityai/control-lora |
1250|Extra|IP-Adapter                         |9.69|Uses a picture as style       |Apache-2.0 |h94/IP-Adapter |*.safetensors;*.json;*.md
1251|Small|FLUX IP-Adapter v2 (XLabs)         |1.06|Picture as style, FLUX.1      |Apache-2.0 |XLabs-AI/flux-ip-adapter-v2 |
1252|Extra|Qwen-Image Lightning               |24.6|Fast steps for Qwen-Image     |Apache-2.0 |lightx2v/Qwen-Image-Lightning |*ightning*.safetensors;*.json
1254|Small|LCM-LoRA SDXL                      |0.396|Fast steps for SDXL           |openrail++ |latent-consistency/lcm-lora-sdxl |
1255|Small|SDXL VAE fp16 fix                  |1|Fixes black SDXL pictures     |MIT        |madebyollin/sdxl-vae-fp16-fix |*.safetensors;*.json
1256|Small|Qwen-Image-Edit 2511 angles LoRA   |0.295|Turns the camera              |Apache-2.0 |fal/Qwen-Image-Edit-2511-Multiple-Angles-LoRA |*.safetensors;*.json
1257|Lic  |LTX-Video detailer LoRA            |2.62|Sharpens LTX video            |other      |Lightricks/LTX-Video-ICLoRA-detailer-13b-0.9.8 |*.safetensors;*.txt

# --- Knowledge: training datasets ---
1258|Core |smoltalk                           |4.15|Chat training set             |see page   |data:HuggingFaceTB/smoltalk |
1259|Extra|smoltalk 2                         |87.7|Chat training set             |see page   |data:HuggingFaceTB/smoltalk2 |
1260|Core |Tulu 3 SFT mixture                 |1.41|Chat training set             |ODC-BY     |data:allenai/tulu-3-sft-mixture |
1261|Small|OpenAssistant 2                    |0.348|Human conversations           |Apache-2.0 |data:OpenAssistant/oasst2 |
1262|Small|OpenAssistant 1                    |0.232|Human conversations           |Apache-2.0 |data:OpenAssistant/oasst1 |
1263|Small|Dolly 15k                          |0.0131|Human-written tasks           |CC-BY-SA-3.0|data:databricks/databricks-dolly-15k |
1264|Small|OpenHermes 2.5                     |1.94|Chat training set             |see page   |data:teknium/OpenHermes-2.5 |
1265|Small|OpenOrca                           |4.1|Reasoning answers             |MIT        |data:Open-Orca/OpenOrca |
1266|Small|UltraChat 200k                     |1.62|Chat training set             |MIT        |data:HuggingFaceH4/ultrachat_200k |
1267|Small|TinyStories                        |7.62|Trains tiny models            |CDLA-Sharing-1.0|data:roneneldan/TinyStories |
1268|Small|WikiText                           |0.644|Clean Wikipedia text          |CC-BY-SA-3.0|data:Salesforce/wikitext |
1269|Extra|Cosmopedia                         |92.2|Synthetic textbooks           |Apache-2.0 |data:HuggingFaceTB/cosmopedia |
1270|Extra|Wikipedia as a dataset             |71.8|All languages, plain text     |CC-BY-SA-3.0|data:wikimedia/wikipedia |
1271|Extra|Comma v0.1 (Common Pile)           |521|Openly licensed text          |see page   |data:common-pile/comma_v0.1_training_dataset |
1272|Extra|FineWeb-Edu sample, one crawl      |61.3|Educational web text          |ODC-BY     |data:HuggingFaceFW/fineweb-edu |data/CC-MAIN-2024-10/*
1273|Extra|OpenThoughts 3                     |28.2|Reasoning answers             |Apache-2.0 |data:open-thoughts/OpenThoughts3-1.2M |
1274|Extra|OpenR1 Math 220k                   |12.6|Maths reasoning               |Apache-2.0 |data:open-r1/OpenR1-Math-220k |
1275|Extra|OpenMathInstruct 2                 |12.6|Maths answers                 |CC-BY-4.0  |data:nvidia/OpenMathInstruct-2 |
1276|Small|MetaMathQA                         |0.396|Maths answers                 |MIT        |data:meta-math/MetaMathQA |
1277|Small|CodeSearchNet                      |3.93|Code with comments            |other      |data:code-search-net/code_search_net |
1278|Extra|Code Contests                      |7.62|Programming problems          |CC-BY-4.0  |data:deepmind/code_contests |
1279|Core |MMLU                               |0.27|Knowledge test                |MIT        |data:cais/mmlu |
1280|Small|MMLU-Pro                           |0.00421|Harder knowledge test         |MIT        |data:TIGER-Lab/MMLU-Pro |
1281|Small|GSM8K                              |0.0059|Maths test                    |MIT        |data:openai/gsm8k |
1282|Small|HumanEval                          |0.000090|Code test                     |MIT        |data:openai/openai_humaneval |
1283|Small|SWE-bench Verified                 |0.0021|Code repair test              |see page   |data:princeton-nlp/SWE-bench_Verified |
1284|Extra|COCO pictures                      |20|Labelled photos               |see page   |data:detection-datasets/coco |
1285|Small|Food-101                           |5.06|Labelled photos               |unknown    |data:ethz/food101 |
1286|Small|CIFAR-10                           |0.144|Tiny labelled photos          |unknown    |data:uoft-cs/cifar10 |
1287|Extra|LibriSpeech                        |124|Read-aloud English            |CC-BY-4.0  |data:openslr/librispeech_asr |
1288|Extra|Solar panels in infrared           |19.1|Thermal drone photos          |Apache-2.0 |data:Manishsahu53/Solar-Panel-Thermal-Drone-UAV-Images |
1289|Small|Ships in satellite images          |0.0429|Labelled photos               |CC-BY-SA-4.0|data:jonathan-roberts1/Ships-In-Satellite-Imagery |

# --- Knowledge: laws and marine references ---
1290|Core |Federal Regulations Title 46       |0.0159|Shipping: vessels, inspection |US Government|file:https://www.govinfo.gov/bulkdata/ECFR/title-46/ECFR-title46.xml |
1291|Core |Federal Regulations Title 33       |0.0122|Navigation, navigable waters  |US Government|file:https://www.govinfo.gov/bulkdata/ECFR/title-33/ECFR-title33.xml |
1292|Small|Federal Regulations Title 49       |0.0334|Transportation, hazmat        |US Government|file:https://www.govinfo.gov/bulkdata/ECFR/title-49/ECFR-title49.xml |
1293|Small|Federal Regulations Title 40       |0.162|Environment                   |US Government|file:https://www.govinfo.gov/bulkdata/ECFR/title-40/ECFR-title40.xml |
1294|Small|Federal Regulations Title 47       |0.02|Radio and telecom             |US Government|file:https://www.govinfo.gov/bulkdata/ECFR/title-47/ECFR-title47.xml |
1295|Small|Federal Regulations Title 29       |0.0289|Labor, OSHA                   |US Government|file:https://www.govinfo.gov/bulkdata/ECFR/title-29/ECFR-title29.xml |
1296|Core |Navigation Rules (USCG)            |0.00136|COLREGS and inland rules      |US Government|file:https://www.navcen.uscg.gov/sites/default/files/pdf/navRules/navrules.pdf |
1297|Core |Recreational Boating Statistics 2025|0.00268|USCG accident figures         |US Government|file:https://uscgboating.org/library/accident-statistics/Recreational-Boating-Statistics-2025.pdf |
1298|Small|Recreational Boating Statistics 2024|0.00599|USCG accident figures         |US Government|file:https://uscgboating.org/library/accident-statistics/Recreational-Boating-Statistics-2024.pdf |
1299|Extra|Caselaw Access Project             |24.3|US court decisions            |Public domain|data:common-pile/caselaw_access_project |
1300|Extra|Pile of Law                        |44.1|Laws, rulings, contracts      |CC-BY-NC-SA-4.0|data:pile-of-law/pile-of-law |

# --- Software: offline installers ---
1301|Core |Ubuntu 26.04 LTS desktop           |6.48|Operating system              |Open source|dir:https://releases.ubuntu.com/26.04/ |ubuntu-*-desktop-amd64.iso
1302|Extra|Ubuntu 26.04 LTS server            |2.93|Operating system              |Open source|dir:https://releases.ubuntu.com/26.04/ |ubuntu-*-live-server-amd64.iso
1303|Extra|Ubuntu 24.04 LTS desktop           |6.25|Operating system              |Open source|dir:https://releases.ubuntu.com/noble/ |ubuntu-*-desktop-amd64.iso
1304|Core |Debian, live with Xfce             |3.85|Runs from a USB stick         |Open source|dir:https://cdimage.debian.org/debian-cd/current-live/amd64/iso-hybrid/ |debian-live-*-amd64-xfce.iso
1305|Extra|Debian, first DVD                  |3.96|Installs without internet     |Open source|dir:https://cdimage.debian.org/debian-cd/current/amd64/iso-dvd/ |debian-*-amd64-DVD-1.iso
1306|Small|Alpine Linux extended              |1.58|Tiny operating system         |Open source|dir:https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/x86_64/ |alpine-extended-*-x86_64.iso;!*_rc*
1307|Small|Arch Linux                         |1.33|Operating system              |Open source|dir:https://geo.mirror.pkgbuild.com/iso/latest/ |archlinux-2*-x86_64.iso
1308|Core |PyTorch wheel, processor only      |0.132|Python 3.13, Windows          |BSD-3-Clause|dir:https://download.pytorch.org/whl/cpu/torch/ |torch-*-cp313-cp313-win_amd64.whl
1309|Extra|PyTorch wheel, CUDA 13.0           |1.99|Python 3.13, Windows          |BSD-3-Clause|dir:https://download.pytorch.org/whl/cu130/torch/ |torch-*-cp313-cp313-win_amd64.whl
1310|Core |Miniforge                          |-|Python with packages          |BSD-3-Clause|gh:conda-forge/miniforge |
1311|Small|Ventoy                             |-|USB stick for many ISOs       |GPL-3.0    |gh:ventoy/Ventoy |
1312|Small|Rufus                              |-|Writes bootable USB sticks    |GPL-3.0    |gh:pbatard/rufus |
1313|Small|ComfyUI Manager                    |-|Add-ons for ComfyUI           |GPL-3.0    |gh:Comfy-Org/ComfyUI-Manager |
'@
# =====================================================================================================================================

$HF = 'https://huggingface.co'
$ConfigPath = Join-Path $HOME '.ai-model-downloader.json'
$QueuePath = Join-Path $HOME '.ai-model-downloader-queue.json'
$ShowPath = Join-Path $HOME '.ai-model-downloader-show'    # a second start leaves this for the copy that is open
function Test-ShowAsked { if (-not [IO.File]::Exists($ShowPath)) { return $false }; try { [IO.File]::Delete($ShowPath); $true } catch { $false } }
$TrendPath = Join-Path $HOME '.ai-model-downloader-trending.json'
$ManifestName = '_download.json'
$NotHf = '^(gh|web|zim|file|dir|osx|data):'    # sources that are not a model repository on Hugging Face
$ScriptFile = $PSCommandPath
$script:Token = $env:HF_TOKEN
$script:Queue = @()
$script:Gui = $false
$script:Theme = 'Dark'
$script:Scale = 1.0
$script:Downloader = 'hfd'
$script:AriaIpv6 = $false
$script:Connections = 0       # connections per file; 0 = 8 for HuggingFaceModelDownloader, 16 for aria2. Test My Speed sets it.
$script:Proxy = ''            # sites see this address instead of yours; empty = none. A password in it is kept in memory only.
$script:ProxyLogin = $false   # the saved proxy needs a user name and password
$script:Archive = 'off'       # pack finished downloads: off, smart (only when it saves space) or always
$script:MaxActive = 1         # how many downloads run at the same time (1 to 4)
$EngineNames = [ordered]@{ hfd = 'HuggingFaceModelDownloader'; aria2 = 'aria2'; curl = 'curl (built in)' }
$script:CanReadKeys = -not [Console]::IsInputRedirected
$StateText = @{ complete = 'DONE'; paused = 'PAUSED'; failed = 'FAILED' }

$category = 'Other'
$Models = @(foreach ($line in ($ModelTable -split '\r?\n')) {
    if ($line -match '^#\s*---\s*(.+?)\s*---') { $category = $Matches[1] -replace '\s*\(.*\)$', ''; continue }
    if (-not $line.Trim() -or $line.TrimStart().StartsWith('#')) { continue }
    $f = @($line.Split('|') | ForEach-Object { $_.Trim() })
    [pscustomobject]@{
        No = [int]$f[0]; Set = $f[1]; Name = $f[2]; GB = $f[3]; Use = $f[4]; License = $f[5]
        Source = $f[6]; Files = "$($f[7])"; Warn = "$($f[8])"; Category = $category
        Unc = ($category -eq 'Abliterated') -or ("$($f[2]) $($f[4]) $($f[6])" -match 'abliterat|uncensor|heretic')
        Kind = if ($category -like 'Software*') { 'software' } elseif ($category -like 'Knowledge*') { 'knowledge' } else { 'model' }
        Dl30 = [long]-1; DlAll = [long]-1; Likes = [long]-1; Released = ''; Rank = 0
    }
})
$ByNo = @{}
foreach ($m in $Models) { $ByNo[$m.No] = $m }
$MaxNo = ($Models | Measure-Object -Property No -Maximum).Maximum

# ------------------------------------------------------------ download counts ------------------------------------------------------------
# A snapshot of the Hugging Face download counts is built in. N (menu) or Refresh Download Counts (window) fetches fresh ones.
# repo -> [downloads in the last 30 days, downloads of all time, likes]
$StatsSnapshot = @'
{"date":"2026-12-22","hf":{"Qwen/Qwen4-35B-A3B":[475674,475674,11306,"2026-12-03"],"unsloth/Qwen4-35B-A3B-GGUF":[41164875,41164875,4627,"2026-12-03"],"Qwen/Qwen3.8-27B":[3292008,27980646,21625,"2026-08-05"],"google/gemma-4-31B-it":[4747475,80472404,4523,"2026-03-11"],"unsloth/gemma-4-31B-it-GGUF":[1005882,6768772,714,"2026-04-01"],"unsloth/Qwen3.8-27B-GGUF":[8680281,37468977,6255,"2026-08-13"],"ggml-org/gpt-oss-120b-GGUF":[812967,4155697,88,"2025-08-02"],"openai/gpt-oss-120b":[1579857,64529549,5540,"2025-08-04"],"ggml-org/gpt-oss-20b-GGUF":[784366,2855137,219,"2025-08-02"],"mistralai/Mistral-Small-4-119B-2603":[46119,778523,500,"2026-01-23"],"unsloth/Mistral-Small-4-119B-2603-GGUF":[45266,223522,96,"2026-03-17"],"openai/gpt-oss-20b":[5026457,116212227,5362,"2025-08-04"],"unsloth/GLM-5.3-Flash-GGUF":[953415,3452582,558,"2026-08-26"],"unsloth/DeepSeek-V4-Flash-0731-GGUF":[154702,1012959,752,"2026-07-31"],"zai-org/GLM-5.3-Flash":[2869599,20113282,3347,"2026-08-25"],"deepseek-ai/DeepSeek-V4-Flash-0731":[779806,14294392,3950,"2026-07-31"],"unsloth/Qwen3.6-35B-A3B-GGUF":[2372056,13919698,1887,"2026-04-16"],"Qwen/Qwen3.6-35B-A3B":[3217147,39643056,3268,"2026-04-15"],"Qwen/Qwen3.6-27B":[1221253,33188405,2350,"2026-04-21"],"unsloth/gemma-4-12b-it-GGUF":[2382085,10345415,1017,"2026-05-29"],"google/gemma-4-26B-A4B-it":[2814776,80464999,1954,"2026-03-11"],"unsloth/Ornith-1.5-122B-GGUF":[1381069,2454649,120,"2026-10-20"],"ornith-ai/Ornith-1.5-35B-A3B-GGUF":[4403008,17715762,2164,"2026-08-18"],"microsoft/phi-4":[274104,15254108,2344,"2024-12-11"],"allenai/Olmo-3-7B-Instruct":[96102,3378941,165,"2025-11-19"],"allenai/Olmo-3-7B-Think":[82904,1274384,116,"2025-11-18"],"unsloth/DeepSeek-V4.1-Flash-1017-GGUF":[618247,2310084,462,"2026-10-17"],"unsloth/Qwen3.5-397B-A17B-GGUF":[49444,1131491,257,"2026-02-16"],"Qwen/Qwen3.5-397B-A17B-FP8":[70509,6858255,189,"2026-02-18"],"stepfun-ai/Step-3.7-Flash":[17270,434094,454,"2026-05-23"],"tencent/Hy4-flash":[29549,37005,624,"2026-11-17"],"unsloth/Step-3.7-Flash-GGUF":[21109,744691,65,"2026-05-29"],"CohereLabs/command-a-plus-05-2026-bf16":[15981,242561,143,"2026-05-11"],"Qwen/Qwen3-8B":[4805019,145042472,1586,"2025-04-27"],"Qwen/Qwen3-4B-Instruct-2507":[10117610,84360847,1111,"2025-08-05"],"Qwen/Qwen3-14B":[11411551,64310002,588,"2025-04-27"],"Comfy-Org/Qwen-Image":[3949126,35515807,559,"2025-08-05"],"Qwen/Qwen3-32B":[3957398,68874539,770,"2025-04-27"],"Qwen/Qwen-Image-2512":[28832,896893,979,"2025-12-30"],"Qwen/Qwen-Image-Edit-2511":[210477,2540103,1619,"2025-12-17"],"Comfy-Org/Qwen-Image-Edit":[2547709,18438488,534,"2025-08-19"],"Comfy-Org/Z-Image-Turbo":[18065597,79009125,1106,"2025-11-26"],"Tongyi-MAI/Z-Image-Turbo":[839994,11330175,5448,"2025-11-25"],"Comfy-Org/Flux-2-Klein-4B":[2004860,5327729,149,"2026-01-15"],"black-forest-labs/FLUX.2-klein-4B":[531965,4428045,1208,"2026-01-14"],"Comfy-Org/Wan-2.2":[18966828,124629293,1121,"2025-07-27"],"OpenMOSS-Team/MOSS-Image-SFT":[13398,41138,1036,"2026-10-11"],"Comfy-Org/Wan-2.1":[7502196,75635668,1063,"2025-02-25"],"Wan-AI/Wan2.2-T2V-A14B":[7874,120989,681,"2025-07-24"],"Wan-AI/Wan2.2-I2V-A14B":[10018,184904,1029,"2025-07-24"],"Wan-AI/Wan2.2-TI2V-5B":[22423,198021,1276,"2025-07-18"],"unsloth/Qwen-Image-2.1-Turbo-GGUF":[2724098,5287946,148,"2026-10-10"],"unsloth/Qwen-Image-Edit-2511-GGUF":[1069213,4674797,671,"2025-12-20"],"black-forest-labs/FLUX.2-klein-4b-fp8":[834202,2910261,117,"2026-01-14"],"black-forest-labs/FLUX.2-klein-base-4B":[637612,4836276,215,"2026-01-14"],"unsloth/Wan2.2-TI2V-5B-GGUF":[527022,1390232,42,"2026-08-06"],"Comfy-Org/Lumina-Image-2":[318220,3188016,107,"2025-02-04"],"Comfy-Org/Mochi-Preview":[83758,575274,77,"2024-11-02"],"unsloth/LTX-2.5-GGUF":[827516,1376396,89,"2026-10-13"],"RunDiffusion/Juggernaut-XL-v9":[538505,9293046,576,"2024-02-18"],"Lightricks/LTX-2.5-Diffusers":[52585,242683,217,"2026-07-26"],"krea/Krea-2-Raw":[95902,647234,1675,"2026-06-18"],"zai-org/GLM-OCR":[1975288,37501069,2258,"2026-01-30"],"PaddlePaddle/PaddleOCR-VL-1.8":[105108,105123,820,"2026-08-31"],"deepseek-ai/DeepSeek-OCR-2":[105644,14986658,1148,"2026-01-27"],"openai/whisper-large-v3":[3089445,157749699,6582,"2023-11-07"],"openai/whisper-large-v3-turbo":[4463707,134095229,3564,"2024-10-01"],"Qwen/Qwen3-ASR-1.7B":[1936506,20873963,1289,"2026-01-28"],"hexgrad/Kokoro-82M":[13694510,162542381,7584,"2024-12-26"],"CohereLabs/cohere-transcribe-2.0":[52295,52295,1324,"2026-12-04"],"openbmb/VoxCPM2":[1424394,6095489,1399,"2026-04-03"],"Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice":[1374646,19963368,2351,"2026-01-21"],"datalab-to/chandra-ocr-2":[826471,15583260,623,"2026-03-16"],"Qwen/Qwen3-Embedding-8B":[1668890,29969724,883,"2025-06-03"],"deepseek-ai/DeepSeek-OCR":[2145873,41716139,3360,"2025-10-17"],"Qwen/Qwen3-Reranker-8B":[50126,5855195,297,"2025-05-29"],"Comfy-Org/HiDream-O1-Image":[107132,687225,87,"2026-05-10"],"ResembleAI/chatterbox":[4390854,31364854,1982,"2025-04-24"],"nvidia/NVIDIA-Nemotron-Parse-2.0":[828654,1731515,169,"2026-06-30"],"openbmb/MiniCPM-OCR-1.0":[518005,831816,258,"2026-10-21"],"baidu/Unlimited-OCR-2":[710418,1350464,755,"2026-10-26"],"mistralai/Voxtral-Mini-4B-Realtime-2602":[1448537,16789987,1053,"2026-01-21"],"nvidia/parakeet-tdt-0.6b-v3":[447744,4571712,1361,"2025-08-04"],"microsoft/VibeVoice-ASR":[725539,7636564,1331,"2026-01-21"],"huihui-ai/Huihui-Qwen4-35B-A3B-abliterated-GGUF":[3552004,3552004,815,"2026-12-09"],"distil-whisper/distil-large-v3":[464817,22268895,390,"2024-03-21"],"huihui-ai/Huihui-Qwen4-35B-A3B-abliterated":[7712,7712,252,"2026-12-09"],"huihui-ai/Huihui-Qwen3.8-27B-abliterated":[100471,429848,937,"2026-08-16"],"ibm-granite/granite-speech-4.1-2b-plus":[31051,532775,105,"2026-04-16"],"huihui-ai/Huihui-Qwen3.8-27B-abliterated-GGUF":[5647831,16430418,2962,"2026-08-16"],"mradermacher/gpt-oss-120b-abliterated-GGUF":[84351,143875,8,"2026-04-23"],"mradermacher/gemma-4-31B-it-ARA-heretic-GGUF":[227310,468891,280,"2026-11-07"],"huihui-ai/Huihui-gpt-oss-20b-mxfp4-abliterated-v2":[20932,101304,22,"2025-09-27"],"huihui-ai/Huihui-GLM-5.3-Flash-abliterated-GGUF":[525486,615563,559,"2026-09-26"],"llmfan46/Qwen3-Coder-Next-Uncensored-Heretic-GGUF":[751167,985271,30,"2026-08-30"],"huihui-ai/Huihui-DeepSeek-V4-Flash-0731-abliterated-GGUF":[383040,1981105,255,"2026-08-02"],"llmfan46/gemma-4-26B-A4B-it-ultra-uncensored-heretic-GGUF":[333589,843054,235,"2026-04-07"],"culturerevolt/gemma-4-12b-heretic-abliterated-GGUF":[273076,1185595,141,"2026-06-05"],"mradermacher/Huihui-Qwen3.5-9B-abliterated-GGUF":[681147,1549160,169,"2026-03-10"],"mradermacher/Huihui-Qwen3.5-4B-abliterated-GGUF":[364509,660484,77,"2026-03-08"],"llmfan46/gemma-4-E4B-it-ultra-uncensored-heretic-GGUF":[280052,969516,430,"2026-04-05"],"huihui-ai/Huihui-Inkling-2-Mini-abliterated-GGUF":[219376,219376,84,"2026-12-01"],"AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF":[17052958,17052958,4732,"2026-12-04"],"SC117/Qwen4-35B-A3B-abliterated-UD-GGUF":[10090258,10090258,1753,"2026-12-04"],"synthetic0x/Qwen4-35B-A3B-Heretic-GGUF":[5467322,5467322,355,"2026-12-04"],"AtomicChat/Inkling-2-Mini-Uncensored-GGUF":[6374326,6666968,1408,"2026-11-20"],"JonathanColetti/Qwen3.8-27B-Uncensored-GGUF":[2231463,10961104,2120,"2026-08-14"],"0bserverx/Qwen3.8-27B-Heretic-Abliterated-Uncensored-GGUF":[5667045,10562055,1063,"2026-08-14"],"mradermacher/Ornith-1.5-9B-uncensored-GGUF":[2837570,6894591,317,"2026-08-20"],"AtomicChat/LFM2.5-24B-A2B-Uncensored-GGUF":[1911306,3063245,98,"2026-10-09"],"huihui-ai/Huihui-Qwen3.8-Flash-Next-abliterated-v2-GGUF":[1531771,2837369,387,"2026-10-11"],"Qwen/Qwen3-Coder-Next":[369594,8053702,1776,"2026-01-30"],"unsloth/Qwen3-Coder-Next-GGUF":[316884,5741170,903,"2026-02-03"],"HauhauCS/Qwen3.8-27B-Uncensored-HauhauCS-Aggressive-MTP-GGUF":[1384335,8356857,2514,"2026-08-17"],"unsloth/Qwen3-Coder-30B-A3B-Instruct-GGUF":[1446523,30804001,1238,"2025-07-31"],"Qwen/Qwen3-Coder-30B-A3B-Instruct":[1515315,19567560,1390,"2025-07-31"],"unsloth/Devstral-Small-2-24B-Instruct-2512-GGUF":[162325,1063482,211,"2025-12-10"],"mistralai/Devstral-Small-2-24B-Instruct-2512":[124951,3140764,706,"2025-11-28"],"mradermacher/llm4decompile-9b-v2-GGUF":[3269,12369,0,"2025-03-06"],"peculiar-ragdoll/Tiel-Coder-35B-A3B-GGUF":[413150,1601840,442,"2026-08-19"],"LLM4Binary/llm4decompile-9b-v2":[380,33104,28,"2024-09-23"],"ccore/Qwen3.5-4B-3D-Coder":[607460,1205353,1074,"2026-10-25"],"microsoft/TRELLIS-image-large":[2384901,47026400,725,"2024-12-02"],"VAST-AI/UniRig":[0,0,111,"2025-04-09"],"Comfy-Org/ACE-Step-1.5":[1469967,5587617,210,"2026-02-03"],"microsoft/TRELLIS-text-xlarge":[17500,398139,91,"2025-03-24"],"OpenMOSS-Team/MOSS-SoundEffect-v2.0":[13393,31244,177,"2026-05-25"],"tarn59/pixel_art_style_lora_z_image_turbo":[27361,991289,63,"2025-11-30"],"unsloth/Inkling-2-Mini-GGUF":[10120337,11327596,2305,"2026-11-20"],"thinkingmachines/Inkling-2-Mini":[565418,603471,4789,"2026-11-17"],"unsloth/gemma-4-26B-A4B-it-GGUF":[4916495,20948697,1430,"2026-04-01"],"baidu/Unlimited-OCR":[3133005,19587872,4988,"2026-06-19"],"Kwaipilot/KAT-Coder-V2.5-Dev":[80274,269788,650,"2026-07-23"],"peculiar-ragdoll/Cyber-Tiel-Coder-35B-A3B-GGUF-MTP":[1252287,3156731,455,"2026-08-31"],"ByteDance-Seed/Seed-Coder-8B-Instruct":[6300,80125,120,"2025-04-27"],"fdtn-ai/Foundation-Sec-8B":[8294,290635,347,"2025-04-26"],"fdtn-ai/Foundation-Sec-8B-Reasoning":[2453,101369,96,"2025-11-06"],"ccore/Inkling-2-Mini-3D-Coder":[326126,326126,288,"2026-11-29"],"Qwen/Qwen3-Coder-Next-FP8":[467728,11651698,206,"2026-02-01"],"mistralai/Devstral-Small-2507":[6057,596619,369,"2025-07-04"],"unsloth/Qwen3.5-9B-GGUF":[3993877,16251257,1229,"2026-02-28"],"unsloth/Qwen3.5-4B-GGUF":[2235915,11558500,675,"2026-03-02"],"unsloth/Qwen3.5-2B-GGUF":[1097347,3708595,208,"2026-02-28"],"unsloth/Qwen3.5-0.8B-GGUF":[903046,3694282,268,"2026-03-01"],"google/gemma-4-12B-it-qat-q4_0-gguf":[1257267,5611966,485,"2026-06-05"],"google/gemma-4-E4B-it-qat-q4_0-gguf":[797839,4585037,205,"2026-05-01"],"google/gemma-4-E2B-it-qat-q4_0-gguf":[408644,2265948,179,"2026-05-01"],"prism-ml/Ternary-Bonsai-2.5-27B-GGUF":[2025794,2025794,1744,"2026-11-24"],"unsloth/Z-Image-Turbo-GGUF":[1298407,4302986,312,"2025-12-21"],"unsloth/FLUX.2-klein-4B-GGUF":[572510,2792920,256,"2026-01-15"],"ibm-granite/granite-docling-v2-2b":[62308,62308,1222,"2026-11-23"],"BAAI/bge-m3":[30113196,411709430,3711,"2024-01-27"],"BAAI/bge-reranker-v2-m3":[12889140,186351299,1268,"2024-03-15"],"sentence-transformers/all-MiniLM-L6-v2":[140458515,4457318713,5968,"2022-03-02"],"openbmb/MiniCPM5-2B-GGUF":[762994,1886297,405,"2026-09-05"],"LiquidAI/LFM2.5-1.2B-Instruct-GGUF":[262992,2379321,243,"2026-01-04"],"openbmb/MiniCPM5-1B":[256413,3376493,998,"2026-05-21"],"LiquidAI/LFM3-1.7B-GGUF":[441387,897194,392,"2026-10-24"],"unsloth/NVIDIA-Nemotron-3.5-Bolt-E4B-GGUF":[702643,1537487,266,"2026-10-23"],"ibm-granite/granite-4.1-3b":[53974,2497959,118,"2026-04-06"],"microsoft/Phi-4-mini-instruct":[309887,10104388,895,"2025-02-19"],"HuggingFaceTB/SmolVLM2-500M-Video-Instruct":[1081288,11409510,211,"2025-02-11"],"HuggingFaceTB/SmolLM3-3B":[169087,6924071,1105,"2025-07-08"],"city96/FLUX.1-dev-gguf":[206231,4106316,1528,"2024-08-15"],"vikhyatk/moondream2":[1708141,44662398,1444,"2024-03-04"],"black-forest-labs/FLUX.1-dev":[279545,35060093,16353,"2024-07-31"],"black-forest-labs/flux-3-image-klein-comfy":[1044155,2636601,5583,"2026-10-14"],"stabilityai/stable-diffusion-xl-base-1.0":[4865657,138591373,8489,"2023-07-25"],"Qwen/Qwen-Image-2.1":[357265,880583,3874,"2026-09-14"],"Comfy-Org/Qwen-Image-2.1":[10565067,33509877,1412,"2026-09-15"],"black-forest-labs/flux-3-image-klein":[125812,370104,1398,"2026-10-13"],"Lightricks/LTX-2.5":[3546168,11316123,16848,"2026-07-23"],"MiniMaxAI/MiniMax-H3":[6943551,26677437,7646,"2026-07-28"],"Comfy-Org/MiniMax-H3":[36910975,138867325,2864,"2026-07-30"],"unsloth/Qwen3.8-Flash-Next-GGUF":[9663378,16112425,1908,"2026-08-26"],"bartowski/Meta-Llama-3.1-8B-Instruct-GGUF":[396884,15607751,445,"2024-07-23"],"Qwen/Qwen3.8-Flash-Next":[217820,6601451,7550,"2026-08-24"],"meta-llama/Llama-3.1-8B-Instruct":[3433388,198781986,8497,"2024-07-18"],"mradermacher/llm4decompile-22b-v2-GGUF":[3095,11159,4,"2025-02-22"],"LLM4Binary/llm4decompile-22b-v2":[300,13523,36,"2024-06-23"],"facebook/sam3":[1035673,25916487,9314,"2025-11-07"],"microsoft/TRELLIS.2-4B":[2685718,15667562,1696,"2025-12-01"],"facebook/dinov3-vitl16-pretrain-lvd1689m":[586805,9612411,3789,"2025-08-06"],"briaai/RMBG-2.0":[245831,11426203,1751,"2024-10-29"],"tencent/Hunyuan3D-2.1":[194871,1063568,1527,"2025-06-13"],"coqui/XTTS-v2":[4532556,140547183,3926,"2023-10-31"],"pyannote/speaker-diarization-community-1":[4961445,45886901,6307,"2025-04-15"],"Comfy-Org/Flux-1-Kontext-Dev":[260215,2504490,210,"2025-06-25"],"Comfy-Org/Krea-2":[6700883,27973513,979,"2026-06-16"],"Comfy-Org/MiniMax-H3-Image":[5177924,9188803,599,"2026-11-08"],"Comfy-Org/Flux-2-Dev":[1884337,16223579,374,"2025-11-25"],"Lightricks/LTX-2.3":[1474403,15504680,2069,"2026-03-04"],"nvidia/NVIDIA-Nemotron-3-Nano-30B-A3B-BF16":[333141,12481037,836,"2025-12-04"],"ggml-org/NVIDIA-Nemotron-3.5-Lightning-30B-A3B-GGUF":[504980,1327984,43,"2026-08-11"],"Comfy-Org/Hunyuan-Video-1.5":[1192844,9412248,111,"2025-11-19"],"stabilityai/stable-audio-3-medium":[90437,577534,824,"2026-05-17"],"tencent/Hunyuan3D-2":[568707,4728503,1895,"2025-01-20"],"briaai/RMBG-3.0":[823,1162,248,"2026-11-10"],"MiniMaxAI/MiniMax-M3-MXFP8":[60365,1897706,66,"2026-06-02"],"tencent/Hunyuan-MT-7B":[2859,148865,532,"2025-08-28"],"unsloth/MiniMax-M3-GGUF":[13128,97983,170,"2026-06-12"],"Qwen/Qwen3-Embedding-4B":[1660690,26855509,357,"2025-06-03"],"Qwen/Qwen3-Embedding-0.6B":[4619594,109778523,1332,"2025-06-03"],"Qwen/Qwen3-Reranker-0.6B":[980516,20771876,447,"2025-05-29"],"Qwen/Qwen3-Reranker-4B":[1938407,20374832,195,"2025-06-03"],"nomic-ai/nomic-embed-text-v1.5":[8230625,191606558,926,"2024-02-10"],"Alibaba-NLP/gte-multilingual-base":[17043435,51085001,395,"2024-07-20"],"Alibaba-NLP/gte-multilingual-reranker-base":[1991991,7465674,199,"2024-07-20"],"mixedbread-ai/mxbai-embed-large-v1":[1766081,100463353,835,"2024-03-07"],"Snowflake/snowflake-arctic-embed-l-v2.0":[6898280,28873472,266,"2024-11-08"],"answerdotai/answerai-colbert-small-v1":[212187,57009213,167,"2024-08-12"],"google/embeddinggemma-2":[215367,1045006,3385,"2026-09-14"],"google/embeddinggemma-300m":[1500350,24076211,2160,"2025-07-17"],"mistralai/Mistral-Multimodal-Embed-1B":[27915,27934,920,"2026-11-18"],"Qwen/Qwen3-VL-Embedding-2B":[611525,12938903,492,"2026-01-07"],"Qwen/Qwen3-VL-Embedding-8B":[232185,12306797,507,"2026-01-07"],"BAAI/bge-small-en-v1.5":[37447932,613553195,594,"2023-09-12"],"BAAI/bge-large-en-v1.5":[16799567,200137117,708,"2023-09-12"],"sentence-transformers/all-mpnet-base-v2":[15578590,1398022113,1334,"2022-03-02"],"intfloat/multilingual-e5-large":[7795153,132589080,1272,"2023-06-30"],"Qwen/Qwen3-TTS-12Hz-1.7B-VoiceDesign":[763640,6288448,516,"2026-01-21"],"Qwen/Qwen3-TTS-12Hz-0.6B-Base":[1038223,7203542,388,"2026-01-21"],"kyutai/tts-1.6b-en_fr":[97820,2124354,382,"2025-06-30"],"microsoft/VibeVoice-Realtime-0.5B":[60329,6334809,1323,"2025-12-04"],"neuphonic/neutts-air":[3122,204030,920,"2025-09-15"],"unsloth/orpheus-3b-0.1-ft":[50476,780140,17,"2025-03-24"],"nari-labs/Dia-1.6B-0626":[29511,486644,135,"2025-06-26"],"OpenMOSS-Team/MOSS-TTS-v1.5":[65119,1158016,222,"2026-05-25"],"Comfy-Org/ACE-Step":[70225,944397,93,"2025-05-07"],"m-a-p/YuE2-3B":[18222,89243,1247,"2026-09-09"],"k2-fsa/OmniVoice":[3042509,18494663,1842,"2026-03-30"],"SWivid/F5-TTS":[1075909,21821385,1235,"2024-10-07"],"Systran/faster-whisper-large-v3":[2045682,27105308,724,"2023-11-23"],"fishaudio/drama-3":[181301,246003,1450,"2026-10-01"],"pyannote/speaker-diarization-3.1":[5584256,367644117,6258,"2023-11-16"],"pyannote/segmentation-3.0":[3990488,413604605,3183,"2023-09-22"],"pyannote/wespeaker-voxceleb-resnet34-LM":[4531006,413780042,222,"2023-11-13"],"depth-anything/DA3METRIC-LARGE":[135943,5165898,32,"2025-11-13"],"depth-anything/DA3-LARGE-1.1":[55094,876668,18,"2025-12-11"],"PaddlePaddle/PP-DocLayoutV3_safetensors":[318956,6033090,54,"2026-01-20"],"Comfy-Org/BiRefNet":[543968,1250285,74,"2026-04-27"],"microsoft/Florence-2-large":[271078,24699292,1871,"2024-06-15"],"tiiuae/Falcon-Perception":[2627,64268,156,"2026-02-22"],"facebook/sapiens2-pose-1b":[103224,234216,15,"2026-04-23"],"Comfy-Org/RelayVSR":[826713,1153579,240,"2026-11-05"],"ibm-granite/granite-vision-4.1-4b":[22578,1032052,117,"2026-04-16"],"Comfy-Org/Real-ESRGAN":[78311,756826,36,"2025-07-04"],"Qwen/Qwen3-VL-8B-Instruct":[2653060,84502036,1258,"2025-10-11"],"microsoft/Florence-2-base":[9940271,59967127,432,"2024-06-15"],"Ultralytics/YOLO26":[37098,157246,295,"2026-01-26"],"CIDAS/clipseg-rd64-refined":[336517,153653083,141,"2022-11-01"],"facebook/detr-resnet-50":[113518,28222534,987,"2022-03-02"],"PramaLLC/BEN3":[2909,2909,540,"2026-12-01"],"depth-anything/Depth-Anything-V2-Large":[136767,3459546,192,"2024-06-13"],"Qwen/Qwen-AgentWorld-35B-A3B":[7556,248085,751,"2026-06-22"],"InternScience/Agents-A1-4B":[120687,895745,112,"2026-07-13"],"enfuse/smol-tools-4b-16k":[12007,14124,1,"2026-03-17"],"MiniMaxAI/MiniMax-M2.7":[88340,8230787,1251,"2026-04-09"],"ggml-org/Flint-v1.1-GGUF":[208785,208785,18,"2026-12-02"],"NousResearch/Hermes-4-14B":[3953,303573,220,"2025-08-30"],"mistralai/Ministral-3-14B-Reasoning-2512":[304440,1533525,167,"2025-10-31"],"NousResearch/Hermes-4.3-36B":[3966,92480,339,"2025-11-17"],"project-numina/Kimina-Prover-Distill-8B":[1810,47214,8,"2025-07-04"],"allenai/Olmo-3-7B-RL-Zero-Math":[3970,26785,13,"2025-11-17"],"google/medgemma-4b-it":[262361,7132765,1225,"2025-05-19"],"microsoft/Phi-4-mini-reasoning":[69498,725995,252,"2025-04-29"],"arcinstitute/evo2_7b":[1703,63345,90,"2025-02-13"],"google/medgemma-27b-text-it":[70402,702180,532,"2025-05-19"],"Synthyra/ESM2-650M":[7470,141898,1,"2025-01-16"],"OpenMed/OpenMed-NER-DiseaseDetect-BioMed-335M":[232604,3837885,11,"2025-07-16"],"OpenMed/OpenMed-NER-ChemicalDetect-BioMed-335M":[107761,1456215,0,"2025-07-16"],"google/medgemma-2-26B-A4B-it":[18866,18866,1041,"2026-12-01"],"tencent/Hunyuan3D-2mini":[82841,521999,165,"2025-03-12"],"facebook/map-anything-apache":[112948,1982750,46,"2025-09-08"],"amazon/chronos-2":[10681444,210719719,526,"2025-10-30"],"google/timesfm-2.5-200m-pytorch":[1602297,8102210,283,"2025-09-02"],"Qwen/Qwen3Guard-Gen-8B":[24419,776999,155,"2025-09-23"],"ibm-granite/granite-timeseries-ttm-r3":[1189436,3573211,23,"2026-05-21"],"openai/gpt-oss-safeguard-20b":[51049,898839,285,"2025-09-18"],"ibm-granite/granite-guardian-4.1-8b":[9536,236123,56,"2026-04-16"],"lerobot/smolvla_base":[74725,1062688,515,"2025-06-01"],"openai/privacy-filter":[142740,2381876,1861,"2026-04-17"],"TheDrummer/Rocinante-X-12B-v1-GGUF":[46870,205503,52,"2026-01-19"],"TheDrummer/Cydonia-24B-v4.3-GGUF":[129554,604738,120,"2025-11-08"],"LatitudeGames/Wayfarer-2-12B":[242,20645,75,"2025-08-27"],"Gryphe/Pantheon-Reasoning-26B-A4B-1.1-V2":[341,1930,40,"2026-09-08"],"Doctor-Shotgun/MS3.2-24B-Magnum-Diamond":[335,23357,60,"2025-06-22"],"zerofata/MS3.2-PaintedFantasy-v2-24B":[66,1559,43,"2025-07-27"],"mradermacher/MS3.2-The-Omega-Directive-24B-Unslop-v2.0-i1-GGUF":[18226,56924,42,"2025-07-07"],"TheDrummer/Anubis-Mini-8B-v1":[574,4135,38,"2026-01-01"],"google/translategemma-4b-it":[8851,1113717,953,"2026-01-12"],"mradermacher/Qwen3.5-text-9B-NSFW-RP-RolePlay-GGUF":[84561,139231,34,"2026-08-24"],"mradermacher/translategemma-27b-it-GGUF":[14180,137587,11,"2026-01-16"],"bullerwins/translategemma-12b-it-GGUF":[17109,92165,11,"2026-01-15"],"nvidia/Riva-Translate-4B-Instruct-v2":[2442,10365,25,"2026-04-15"],"ByteDance-Seed/Seed-X-PPO-7B":[954,200141,301,"2025-07-16"],"facebook/nllb-200-3.3B":[190667,3894908,491,"2022-07-08"],"google/madlad400-10b-mt":[8745,240979,138,"2023-11-27"],"lerobot/pi05_base":[24427,220486,132,"2025-09-09"],"openvla/openvla-7b":[50451,18240471,274,"2024-06-10"],"wushuang98/Direct3D-V3":[7069,7542,254,"2026-11-19"],"nvidia/Alpamayo-1.5-10B":[15374,431121,142,"2026-03-03"],"nvidia/GR00T-N1.7-3B":[25504,494574,211,"2026-02-25"],"stabilityai/TripoSR":[633919,3058444,710,"2024-02-29"],"stabilityai/stable-fast-3d":[1875959,2240243,1893,"2024-07-17"],"TencentARC/InstantMesh":[355784,3387376,353,"2024-04-10"],"stabilityai/stable-point-aware-3d":[4890,290200,517,"2024-12-28"],"facebook/VGGT-1B":[778452,7721315,162,"2025-03-11"],"unsloth/Muse-Glimmer-1.5-30B-GGUF":[2018639,2018639,738,"2026-12-18"],"meta-models/Muse-Glimmer-1.5-30B":[36579,36579,1509,"2026-12-10"],"mistralai/NemoChonk-Flash-422B-A24B-Preview":[7771,7771,881,"2026-12-16"],"unsloth/NemoChonk-Nano-95B-A7B-Preview-GGUF":[2649940,2649940,465,"2026-12-18"],"unsloth/DeepSeek-V4.1-Flash-1214-GGUF":[1849656,1849656,628,"2026-12-14"],"thinkingmachines/Inkling-2-Small":[226493,280708,762,"2026-11-04"],"nvidia/Nemotron-Labs-Cascade-3-30B-A3B":[11344,11344,848,"2026-12-18"],"baidu/ERNIE-5.5-Flash-Preview":[29966,29966,438,"2026-11-23"],"MiniMaxAI/MiniMax-M3.1-Flash":[63302,220341,598,"2026-10-17"],"baidu/Unlimited-SVG":[61578,61578,3604,"2026-11-25"],"google/magenta-realtime-3":[61521,61521,729,"2026-12-07"],"Comfy-Org/ACE-Music-V1-Flash":[163691,163691,257,"2026-12-10"],"deepseek-ai/DeepSeek-V4-Pro":[153185,11435624,5679,"2026-04-22"],"deepseek-ai/DeepSeek-V4.1-Flash-1214":[152991,152991,4715,"2026-12-12"],"unsloth/GLM-5.3-GGUF":[439980,1766926,126,"2026-08-28"],"zai-org/GLM-5.3":[668774,5315149,2666,"2026-08-25"],"meituan-longcat/LongCat-Video-Avatar-1.5":[1677,17289,901,"2026-05-21"],"MeiGen-AI/InfiniteTalk":[307009,963077,252,"2025-08-18"],"TMElyralab/MuseTalk":[0,0,173,"2024-04-02"],"mistralai/Mistral-Large-4-1T-A52B-NVFP4":[2446,4365,83,"2026-10-15"],"nvidia/Cosmos3-Nano":[50765,3414577,433,"2026-03-10"],"ByteDance/LatentSync-1.6":[486502,2466299,95,"2025-06-11"],"tencent/HY-World-2.0":[3720,28430,539,"2026-04-10"],"ByteDance-Seed/SeedVR2-7B":[69864,209633,186,"2025-06-11"],"kandinskylab/Kandinsky-ImageSR-2.0":[17641,17641,1488,"2026-11-24"],"depth-anything/Depth-Anything-V2-Small":[46837,1159240,95,"2024-06-13"],"microsoft/moge-2-vitl-normal":[0,0,0,"2026-12-11"],"amazon/chronos-3-small":[40694,40694,5,"2026-11-30"],"amazon/chronos-3-large":[11678,11678,39,"2026-11-30"],"google/timesfm-3.0-pytorch":[379012,2893332,1022,"2026-08-24"],"deepseek-ai/DeepSeek-R1":[2325523,54373441,13740,"2025-01-20"],"nvidia/Nemotron-3-Diarization":[199432,578701,838,"2026-09-01"],"mistralai/Mistral-7B-v0.1":[163355,28477543,4154,"2023-09-20"],"mistralai/Mixtral-8x7B-Instruct-v0.1":[276748,24632341,4706,"2023-12-10"],"deepseek-ai/DeepSeek-V3":[1108229,25079186,4095,"2024-12-25"],"mistralai/Mistral-7B-Instruct-v0.2":[833868,68032573,3207,"2023-12-11"],"microsoft/phi-2":[131472,24159576,3481,"2023-12-13"],"deepseek-ai/DeepSeek-V3-0324":[79882,10704448,3152,"2025-03-24"],"mistralai/Mistral-7B-Instruct-v0.3":[1448194,51792972,2895,"2024-05-22"],"deepseek-ai/DeepSeek-R1-0528":[119040,17320998,2461,"2025-05-28"],"deepseek-ai/DeepSeek-V4-Flash":[525932,14642095,2376,"2026-04-22"],"zai-org/GLM-4.7":[33499,998787,1959,"2025-12-22"],"zai-org/chatglm2-6b":[238963,23918077,2062,"2023-06-24"],"Qwen/Qwen3-0.6B":[10168999,277748578,1888,"2025-04-27"],"mistralai/Mistral-7B-Instruct-v0.1":[161364,18516513,1876,"2023-09-27"],"zai-org/GLM-4.7-Flash":[602723,16788167,1867,"2026-01-19"],"mistralai/Mixtral-8x7B-v0.1":[25730,8607081,1844,"2023-12-01"],"deepseek-ai/DeepSeek-V3-Base":[3673,1212828,1708,"2024-12-25"],"deepseek-ai/DeepSeek-R1-Distill-Qwen-32B":[795944,29169477,1659,"2025-01-20"],"microsoft/Phi-3-mini-128k-instruct":[105629,12955518,1707,"2024-04-22"],"mistralai/Mistral-Nemo-Instruct-2407":[63764,10785342,1718,"2024-07-17"],"deepseek-ai/DeepSeek-R1-Distill-Qwen-1.5B":[526113,23488474,1643,"2025-01-20"],"Qwen/Qwen2.5-7B-Instruct":[4853270,201679333,1628,"2024-09-16"],"deepseek-ai/DeepSeek-V3.2":[14078806,56057409,1544,"2025-12-01"],"LiquidAI/LFM3-1.7B":[134285,282292,1518,"2026-10-23"],"MiniMaxAI/MiniMax-M2":[92684,3176841,1502,"2025-10-22"],"microsoft/Phi-3-mini-4k-instruct":[297285,32379599,1484,"2024-04-22"],"openbmb/MiniCPM5-15B-A2.5B":[122505,122507,1413,"2026-11-18"],"openbmb/MiniCPM5-2B":[1316516,4204253,1409,"2026-09-06"],"zai-org/GLM-4.5":[201672,1580334,1408,"2025-07-20"],"mistralai/Mistral-Small-3.1-24B-Instruct-2503":[193002,5032328,1383,"2025-03-11"],"MiniMaxAI/MiniMax-M2.5":[115380,6881131,1395,"2026-02-12"],"MiniMaxAI/MiniMax-M2.1":[11716,531406,1261,"2025-12-20"],"zai-org/GLM-4.6":[12218,864354,1235,"2025-09-29"],"microsoft/phi-1_5":[63709,3944062,1364,"2023-09-10"],"zai-org/chatglm3-6b":[35003,6400878,1165,"2023-10-25"],"google/flan-t5-base":[847133,68194098,1117,"2022-10-21"],"deepseek-ai/DeepSeek-R1-0528-Qwen3-8B":[238640,9110472,1106,"2025-05-29"],"microsoft/Phi-3.5-mini-instruct":[126611,13544269,1034,"2024-08-16"],"facebook/nllb-200-distilled-600M":[528722,32201022,1020,"2022-07-08"],"deepseek-ai/DeepSeek-V3.1-Base":[3369,229403,1016,"2025-08-19"],"deepseek-ai/DeepSeek-V3.2-Exp":[105853,1751348,1004,"2025-09-29"],"Qwen/Qwen3-30B-A3B":[958601,24611705,983,"2025-04-27"],"deepseek-ai/DeepSeek-R1-Zero":[5560,153224,971,"2025-01-20"],"mistralai/Mistral-Small-24B-Instruct-2501":[75580,7546038,970,"2025-01-28"],"tencent/Hy3":[13578,1772247,979,"2026-07-02"],"unsloth/gpt-oss-20b-GGUF":[569488,6505144,957,"2025-08-05"],"deepseek-ai/DeepSeek-R1-Distill-Qwen-7B":[261885,16245555,937,"2025-01-20"],"Qwen/Qwen2.5-1.5B-Instruct":[3234774,233267800,921,"2024-09-17"],"google/flan-t5-large":[339238,43750560,899,"2022-10-21"],"deepseek-ai/DeepSeek-R1-Distill-Llama-8B":[63786,19975627,893,"2025-01-20"],"Qwen/Qwen2.5-Coder-7B-Instruct":[919552,27798204,883,"2024-09-17"],"deepseek-ai/DeepSeek-V4-Pro-0813":[38311,463958,877,"2026-08-13"],"Qwen/Qwen3-30B-A3B-Instruct-2507":[670128,19732340,849,"2025-07-28"],"deepseek-ai/DeepSeek-V3.1":[457871,4201710,837,"2025-08-21"],"XiaomiMiMo/MiMo-V2.6-Pro-RL":[34947,173345,828,"2026-09-21"],"stepfun-ai/Step-3.5-Flash":[167977,2216463,827,"2026-02-01"],"jinaai/ReaderLM-v2":[39323,908547,825,"2025-01-13"],"LiquidAI/LFM2.5-8B-A1B":[29388,611428,814,"2026-05-28"],"deepseek-ai/DeepSeek-R1-Distill-Llama-70B":[14610,6014455,816,"2025-01-20"],"LiquidAI/LFM2.5-2.6B":[14246,421776,814,"2026-07-28"],"nvidia/NVIDIA-Nemotron-3.5-Bolt-E4B-4GB":[219131,441184,813,"2026-10-05"],"Comfy-Org/MOSS-Image":[5137388,13103463,805,"2026-10-16"],"stabilityai/sdxl-vae":[217091,11794188,798,"2023-06-21"],"Qwen/Qwen3-4B":[3125688,99207894,790,"2025-04-27"],"Qwen/Qwen2.5-0.5B-Instruct":[3603685,83302503,799,"2024-09-16"],"HuggingFaceTB/SmolLM2-1.7B-Instruct":[224574,3676666,782,"2024-10-31"],"mistralai/Mixtral-8x22B-Instruct-v0.1":[20318,6403337,762,"2024-04-16"],"baidu/ERNIE-4.5-21B-A3B-Thinking":[106661,600659,745,"2025-09-08"],"deepseek-ai/DeepSeek-R1-Distill-Qwen-14B":[48764,9842760,728,"2025-01-20"],"stabilityai/stable-diffusion-x4-upscaler":[6109,3033123,733,"2022-11-23"],"XiaomiMiMo/MiMo-V2-Flash":[7848,1290906,743,"2025-12-16"],"mistralai/Pixtral-12B-2409":[9453,154704,701,"2024-09-11"],"zai-org/glm-4-9b-chat":[28709,4383153,724,"2024-06-04"],"deepseek-ai/DeepSeek-Coder-V2-Lite-Instruct":[66893,11267713,693,"2024-06-14"],"tencent/Hy-MT3-30B-A3B-GGUF":[207783,207783,683,"2026-11-17"],"Qwen/Qwen3-TTS-12Hz-1.7B-Base":[4411257,30928664,659,"2026-01-21"],"mistralai/Voxtral-Mini-3B-2507":[459712,7240665,683,"2025-07-01"],"LiquidAI/LFM2.5-1.2B-Instruct":[50451,2840968,673,"2026-01-06"],"stabilityai/stable-code-3b":[18802,356922,671,"2024-01-09"],"MiniMaxAI/MiniMax-Text-01":[3583,98707,653,"2025-01-12"],"zai-org/GLM-4.5-Air":[174233,6789908,648,"2025-07-20"],"nvidia/Qwen3.6-35B-A3B-NVFP4":[2450848,46020739,652,"2026-05-27"],"black-forest-labs/flung-8b":[9178,9178,630,"2026-12-04"],"Qwen/Qwen3-1.7B":[1782071,71269685,642,"2025-04-27"],"mistralai/Mistral-Small-3.2-24B-Instruct-2506":[85348,5771038,631,"2025-06-19"],"Qwen/Qwen2.5-3B-Instruct":[2167250,128592878,629,"2024-09-17"],"LiquidAI/LFM2.5-24B-A2B":[17182,65124,614,"2026-10-12"],"mistralai/Mamba-Codestral-7B-v0.1":[19324,723474,619,"2024-07-16"],"facebook/universal-brain-base":[101558,101558,611,"2026-12-02"],"mistralai/Magistral-Small-2506":[4196,794953,606,"2025-06-04"],"tencent/HY-MT1.5-1.8B":[8044,202105,609,"2025-12-25"],"mistralai/Mistral-7B-v0.3":[986334,11868986,606,"2024-05-22"],"XiaomiMiMo/MiMo-V2.6-Flash-RL":[45195,201830,604,"2026-09-21"],"mistralai/Ministral-8B-Instruct-2410":[251849,8874473,589,"2024-10-15"],"nvidia/Gemma-4-31B-IT-NVFP4":[201664,14799778,586,"2026-04-02"],"tencent/Hunyuan-A13B-Instruct":[92784,669686,585,"2025-06-25"],"microsoft/layoutlmv3-base":[646703,170373119,520,"2022-04-18"],"unsloth/Qwen3.8-27B-NVFP4":[1528602,9762385,508,"2026-08-13"],"google/flan-t5-small":[184535,19580987,505,"2022-10-21"],"nvidia/NVIDIA-Nemotron-Nano-9B-v2":[197750,4979979,533,"2025-08-12"],"ByteDance-Seed/Seed-OSS-36B-Instruct":[73741,535697,505,"2025-08-20"],"Qwen/Qwen2.5-0.5B":[1207738,33816269,493,"2024-09-15"],"HuggingFaceTB/SmolLM2-135M-Instruct":[1140008,18851268,492,"2024-10-31"],"zai-org/GLM-4-32B-0414":[12504,741115,488,"2025-04-07"],"mistralai/Mistral-Medium-3.5-128B":[17826,1142347,489,"2026-03-31"],"tencent/Hy-MT2-1.8B":[19636,326114,474,"2026-05-11"],"nvidia/NVIDIA-Nemotron-3.5-Lightning-30B-A3B-NVFP4":[658861,4172886,482,"2026-08-04"],"microsoft/deberta-v3-base":[1524924,81167026,465,"2022-03-02"],"LiquidAI/LFM2.5-350M":[47586,812109,452,"2026-03-31"],"XiaomiMiMo/MiMo-V2.5":[11143,1677449,435,"2026-04-27"],"microsoft/DialoGPT-medium":[147320,16050688,444,"2022-03-02"],"Qwen/Qwen3-8B-GGUF":[1184598,4510251,450,"2025-05-03"],"nvidia/NVIDIA-Nemotron-3-Super-120B-A12B-NVFP4":[505445,11534899,449,"2026-03-10"],"nvidia/NVIDIA-Nemotron-3-Super-120B-A12B-BF16":[698113,8712366,432,"2026-03-10"],"nvidia/NVIDIA-Nemotron-3-Ultra-550B-A55B-NVFP4":[103607,1636978,426,"2026-06-03"],"stabilityai/sd-vae-ft-mse":[435000,21940676,420,"2022-10-13"],"facebook/mbart-large-50-many-to-many-mmt":[231648,9603462,412,"2022-03-02"],"apple/FastVLM-0.5B":[29738,235498,409,"2025-08-25"],"LiquidAI/LFM2.5-1.2B-Thinking":[7571,281208,409,"2026-01-20"],"mistralai/Mistral-Small-Instruct-2409":[8125,5402491,395,"2024-09-17"],"LiquidAI/LFM2-8B-A1B":[7897,468707,377,"2025-10-07"],"LiquidAI/LFM2-1.2B":[15621,3193700,370,"2025-07-10"],"mistralai/Ministral-3-14B-Instruct-2512":[187565,2844619,359,"2025-10-31"],"Comfy-Org/YuE2":[235629,1150390,354,"2026-09-11"],"facebook/m2m100_418M":[225432,39914258,356,"2022-03-02"],"microsoft/BiomedNLP-BiomedBERT-base-uncased-abstract-fulltext":[1010766,21387572,344,"2022-03-02"],"LiquidAI/LFM2.5-230M":[11737,297576,329,"2026-06-24"],"baidu/ERNIE-5.5-Flash-Base":[5703,11208,318,"2026-10-21"],"stabilityai/stablelm-3b-4e1t":[9547,1080733,316,"2023-09-29"],"tencent/Hy3-preview":[151676,762076,313,"2026-04-13"],"ibm-granite/granite-4.0-h-small":[20009,1902485,313,"2025-09-16"],"microsoft/deberta-v3-large":[536551,52545491,301,"2022-03-02"],"HuggingFaceTB/SmolLM2-135M":[1287870,26160236,283,"2024-10-31"],"XiaomiMiMo/MiMo-7B-RL":[25644,1757309,282,"2025-04-29"],"HuggingFaceTB/SmolLM-135M":[208124,5892472,280,"2024-07-14"],"Comfy-Org/Ideogram-4":[221690,1145425,279,"2026-06-03"],"zai-org/codegeex4-all-9b":[5267,369554,279,"2024-07-05"],"nvidia/NVIDIA-Nemotron-3.5-Lightning-30B-A3B-BF16":[141222,2537321,278,"2026-08-01"],"ibm-granite/granite-4.0-micro":[25290,1320314,277,"2025-09-16"],"kyutai/moshiko-pytorch-bf16":[371813,14527776,272,"2024-09-11"],"zai-org/glm-4v-9b":[10417,3382860,269,"2024-06-04"],"facebook/opt-125m":[5475067,230919251,262,"2022-05-11"],"Comfy-Org/stable-diffusion-3.5":[456690,2909292,262,"2024-10-22"],"stabilityai/stablelm-zephyr-3b":[11739,637772,261,"2023-11-21"],"ibm-granite/granite-4.1-8b":[29267,6262566,257,"2026-04-06"],"LiquidAI/LFM2-350M":[16340,374001,263,"2025-07-10"],"HuggingFaceTB/SmolLM2-360M-Instruct":[240159,8436383,255,"2024-10-31"],"microsoft/mdeberta-v3-base":[5469399,70503666,252,"2022-03-02"],"openbmb/MiniCPM5-1B-GGUF":[39362,362463,244,"2026-05-24"],"unsloth/Qwen3-4B-Instruct-2507-GGUF":[2111765,4741195,239,"2025-08-06"],"internlm/internlm3-8b-instruct":[29923,1023223,239,"2025-01-13"],"Wan-AI/Wan2.1-FLF2V-14B-720P":[17977,109219,232,"2025-04-17"],"deepseek-ai/DeepSeek-V4.1-Flash-1017":[444309,1054686,6109,"2026-10-17"],"deepseek-ai/DeepSeek-V4.1-Flash":[771663,4320996,5229,"2026-09-10"],"deepseek-ai/Janus-Pro-7B":[5053,2048966,3636,"2025-01-26"],"gh:ollama/ollama":[-1,122660687,191093,"2026-12-19"],"gh:Comfy-Org/ComfyUI":[-1,7651747,152564,"2026-12-15"],"gh:ggml-org/llama.cpp":[-1,600200,140278,"2026-12-22"],"gh:NationalSecurityAgency/ghidra":[-1,8415957,103761,"2026-10-22"],"gh:vllm-project/vllm":[-1,6299486,99364,"2026-12-08"],"gh:godotengine/godot":[-1,31060006,122728,"2026-12-10"],"gh:ggml-org/whisper.cpp":[-1,2994162,56380,"2026-11-23"],"gh:city96/ComfyUI-GGUF":[-1,-1,4363,"2024-08-15"],"gh:huggingface/huggingface_hub":[-1,-1,4163,"2026-12-17"],"gh:aria2/aria2":[-1,10577466,43875,"2023-11-15"],"gh:AlexsJones/llmfit":[-1,483236,41839,"2026-12-21"],"gh:bodaay/HuggingFaceModelDownloader":[-1,50546,1253,"2026-10-04"],"gh:protectai/modelscan":[-1,-1,820,"2026-02-18"],"gh:astral-sh/uv":[-1,892686709,93654,"2026-12-17"],"gh:janhq/jan":[-1,8193423,46823,"2026-10-28"],"gh:FFmpeg-Builds/FFmpeg-Builds":[-1,9556284,12199,"2026-12-22"],"gh:ip7z/7zip":[-1,257955389,4871,"2026-11-07"],"gh:open-webui/open-webui":[-1,-1,161771,"2023-10-06"],"gh:nomic-ai/gpt4all":[-1,260785,77335,"2025-02-25"],"gh:Mintplex-Labs/anything-llm":[-1,763447,69520,"2026-12-11"],"gh:oobabooga/textgen":[-1,333300,47776,"2026-05-20"],"gh:mozilla-ai/llamafile":[-1,378197,26954,"2026-12-04"],"gh:unslothai/unsloth":[-1,-1,84965,"2023-11-29"],"gh:Aider-AI/aider":[-1,-1,50565,"2023-05-09"],"gh:SillyTavern/SillyTavern":[-1,-1,37054,"2023-02-09"],"gh:invoke-ai/InvokeAI":[-1,-1,29469,"2022-08-17"],"gh:lllyasviel/stable-diffusion-webui-forge":[-1,2053547,13229,"2024-07-22"],"gh:lllyasviel/Fooocus":[-1,-1,54150,"2023-08-09"],"gh:SYSTRAN/faster-whisper":[-1,-1,27720,"2023-02-11"],"gh:Comfy-Org/ComfyUI-Manager":[-1,-1,17145,"2023-04-23"],"gh:leejet/stable-diffusion.cpp":[-1,303360,8431,"2026-12-22"],"gh:mcmonkeyprojects/SwarmUI":[-1,326099,4915,"2026-02-06"],"gh:chidiwilliams/buzz":[-1,2410166,23608,"2026-08-23"],"gh:huggingface/sentence-transformers":[-1,-1,19419,"2019-07-24"],"gh:OHF-Voice/piper1-gpl":[-1,35263,6715,"2026-12-15"],"gh:lemonade-sdk/lemonade":[-1,524623,6511,"2026-12-16"],"gh:huggingface/text-embeddings-inference":[-1,-1,5180,"2023-10-13"],"gh:mudler/LocalAI":[-1,-1,51088,"2023-03-18"],"gh:sgl-project/sglang":[-1,-1,40116,"2024-01-08"],"gh:ostris/ai-toolkit":[-1,-1,12964,"2023-07-05"],"gh:Nerogar/OneTrainer":[-1,-1,3296,"2023-04-12"],"gh:turboderp-org/exllamav3":[-1,-1,2039,"2025-04-06"],"gh:obra/superpowers":[-1,-1,342389,"2026-12-12"],"gh:anthropics/skills":[-1,-1,210947,"2025-09-22"],"gh:modelcontextprotocol/servers":[-1,-1,93095,"2026-12-18"],"gh:cline/cline":[-1,-1,72304,"2024-07-06"],"gh:huggingface/skills":[-1,-1,11551,"2025-11-24"],"gh:github/github-mcp-server":[-1,2018114,35485,"2026-12-22"],"gh:mrexodia/ida-pro-mcp":[-1,-1,13838,"2025-10-06"],"gh:LaurieWired/GhidraMCP":[-1,110830,12373,"2026-10-10"],"gh:Coding-Solo/godot-mcp":[-1,-1,7262,"2025-02-26"],"gh:huggingface/hf-mcp-server":[-1,-1,332,"2026-12-16"],"gh:microsoft/playwright-mcp":[-1,102564,41345,"2026-12-17"],"gh:ahujasid/mcp-for-blender":[-1,-1,40770,"2025-03-07"],"gh:PrefectHQ/fastmcp":[-1,-1,29086,"2026-12-22"],"gh:artokun/comfyui-mcp":[-1,-1,1029,"2026-12-22"],"gh:jonigl/mcp-client-for-ollama":[-1,-1,850,"2026-09-30"],"gh:punkpeye/awesome-mcp-servers":[-1,-1,99497,"2024-11-30"],"gh:Niko1221/Strata":[-1,14472956,67921,"2026-12-23"],"gh:mostlygeek/llama-swap":[-1,407603,6582,"2026-12-20"],"gh:ikawrakow/ik_llama.cpp":[-1,-1,3638,"2024-06-27"],"gh:theroyallab/tabbyAPI":[-1,-1,1575,"2023-11-10"],"gh:kvcache-ai/ktransformers":[-1,-1,19809,"2024-07-26"],"gh:openvinotoolkit/openvino":[-1,-1,13915,"2018-10-15"],"gh:qualcomm/GenieX":[-1,37707,8630,"2026-12-21"],"gh:microsoft/foundry-local":[-1,-1,16,"2025-03-31"],"gh:microsoft/onnxruntime-genai":[-1,39947,15,"2026-11-14"],"gh:exo-explore/exo":[-1,-1,48920,"2024-06-24"],"gh:microsoft/BitNet":[-1,-1,42929,"2024-08-05"],"gh:alibaba/MNN":[-1,91568,16829,"2026-10-29"],"gh:google-ai-edge/LiteRT-LM":[-1,-1,7224,"2025-04-14"],"gh:b4rtaz/distributed-llama":[-1,-1,3165,"2023-12-04"],"gh:CherryHQ/cherry-studio":[-1,33930097,54720,"2026-12-23"],"gh:NVIDIA/TensorRT-LLM":[-1,-1,15343,"2023-08-16"],"gh:LMCache/LMCache":[-1,-1,12679,"2024-05-28"],"gh:bentoml/OpenLLM":[-1,-1,12639,"2023-04-19"],"gh:InternLM/lmdeploy":[-1,-1,8179,"2023-06-15"],"Lightricks/LTX-Video":[3715587,14504585,2459,"2024-10-31"],"mistralai/NemoChonk-Nano-95B-A7B-Preview":[29753,29753,2403,"2026-12-16"],"stabilityai/stable-video-diffusion-img2vid-xt":[126382,8732517,3425,"2023-11-20"],"Qwen/Qwen3.5-9B":[3135737,81655238,2575,"2026-02-27"],"stabilityai/sdxl-turbo":[509842,34164708,2661,"2023-11-27"],"tencent/HunyuanVideo":[10809,147373,2382,"2024-12-01"],"ByteDance/SDXL-Lightning":[340439,6365981,2223,"2024-02-20"],"google/gemma-4-E4B-it":[3235541,44244505,2149,"2026-03-02"],"google/gemma-4-12B-it":[1448237,16060925,1836,"2026-05-23"],"openai/clip-vit-large-patch14":[4728869,1212960907,2061,"2022-03-02"],"stabilityai/stable-diffusion-xl-refiner-1.0":[151868,48742745,2083,"2023-07-26"],"Lightricks/LTX-2":[701521,9904904,1781,"2026-01-03"],"Qwen/Qwen2.5-VL-7B-Instruct":[2519144,114426673,1762,"2025-01-26"],"MiniMaxAI/MiniMax-H3-Image":[984323,1951116,1681,"2026-11-03"],"facebook/bart-large-cnn":[1000831,152139458,1657,"2022-03-02"],"facebook/bart-large-mnli":[2144353,171207345,1643,"2022-03-02"],"Wan-AI/Wan2.1-T2V-14B":[209251,1533064,1606,"2025-02-25"],"PaddlePaddle/PaddleOCR-VL":[57834,284069,1581,"2025-10-16"],"Salesforce/blip-image-captioning-large":[358173,51459354,1497,"2022-12-13"],"stepfun-ai/GOT-OCR2_0":[101462,6502479,1562,"2024-09-12"],"Qwen/Qwen3.5-4B":[3496219,62282776,1399,"2026-02-27"],"openbmb/MiniCPM-Llama3-V-2_5":[13446,1431090,1373,"2024-05-19"],"ByteDance/Hyper-SD":[99632,4869463,1362,"2024-04-20"],"google/diffusiongemma-26B-A4B-it":[246502,6928551,1365,"2026-06-09"],"Wan-AI/Wan2.2-Animate-14B":[127024,1026155,1342,"2025-09-11"],"MiniMaxAI/MiniMax-M3":[264195,1432489,1333,"2026-06-02"],"stabilityai/stable-cascade":[13772,1508131,1327,"2024-02-06"],"openbmb/MiniCPM-o-2_6":[37219,5473091,1300,"2025-01-12"],"ibm-granite/granite-docling-258M":[361025,3885618,1308,"2025-05-19"],"Tongyi-MAI/Z-Image":[37533,515331,1300,"2026-01-23"],"google/gemma-4-E2B-it":[2371207,27432308,1229,"2026-03-02"],"ByteDance-Seed/BAGEL-7B-MoT":[9869,64498,1229,"2025-05-19"],"openbmb/MiniCPM-o-4_5":[141259,3796150,1223,"2026-02-03"],"zai-org/GLM-Image":[27392,165309,1104,"2026-01-08"],"Qwen/Qwen3.5-27B":[1408851,24447027,1099,"2026-02-24"],"unsloth/Qwen3.6-35B-A3B-MTP-GGUF":[3320324,11282170,1080,"2026-05-11"],"stabilityai/stable-video-diffusion-img2vid":[45270,3531419,1068,"2023-11-20"],"openai/clip-vit-base-patch32":[14963179,737560525,1064,"2022-03-02"],"google/vit-base-patch16-224":[3612510,218757297,1044,"2022-03-02"],"ByteDance/AnimateDiff-Lightning":[128310,63440710,1012,"2024-03-19"],"deepseek-ai/DeepSeek-V4-Flash-Vision-Exp":[30915,1310720,907,"2026-08-31"],"Salesforce/blip-image-captioning-base":[844375,72104725,903,"2022-12-12"],"Qwen/Qwen3.5-0.8B":[1713807,26252951,902,"2026-02-28"],"baidu/Qianfan-OCR":[15202,1634857,883,"2026-03-18"],"openbmb/MiniCPM-V-4.6":[144300,3795948,899,"2026-04-13"],"unsloth/Qwen3.5-35B-A3B-GGUF":[541765,6481688,879,"2026-02-24"],"apple/FLiTo":[68196,68196,867,"2026-12-14"],"zai-org/GLM-4.1V-9B-Thinking":[33046,4986057,791,"2025-06-28"],"Qwen/Qwen2.5-VL-3B-Instruct":[1901572,108157290,749,"2025-01-26"],"microsoft/Phi-3.5-vision-instruct":[229559,21264958,739,"2024-08-16"],"openbmb/MiniCPM-V-4_5":[73238,2109501,728,"2025-08-24"],"Wan-AI/Wan2.1-T2V-1.3B":[111026,681347,724,"2025-02-25"],"zai-org/GLM-4.5V":[16708,1108208,728,"2025-08-10"],"XiaomiMiMo/MiMo-V2.6-Distill-Qwen-9B":[17717,88917,724,"2026-09-21"],"Comfy-Org/Flux-1-Dev":[1207352,10031474,719,"2024-08-03"],"zai-org/CogVideoX-5b":[8861,1513731,714,"2024-08-17"],"google/siglip-so400m-patch14-384":[1258620,87578950,700,"2024-01-08"],"openbmb/MiniCPM-V-4.7-35B-A3B":[680429,1768182,648,"2026-10-07"],"tencent/HunyuanOCR":[495085,8176701,645,"2025-11-18"],"PaddlePaddle/PaddleOCR-VL-1.5":[30525,668376,639,"2026-01-28"],"zai-org/GLM-4.6V-Flash":[80577,1533554,635,"2025-12-07"],"ByteDance-Seed/UI-TARS-1.5-7B":[13880,4737257,630,"2025-04-16"],"Wan-AI/Wan2.1-I2V-14B-720P":[44002,1265131,621,"2025-02-25"],"LiquidAI/LFM3-Omni-2B":[26271,56067,598,"2026-10-21"],"HuggingFaceTB/SmolVLM-Instruct":[16301,1463824,602,"2024-11-18"],"unsloth/LTX-2.3-GGUF":[563842,3504244,603,"2026-03-05"],"PaddlePaddle/PaddleOCR-VL-1.6":[99839,457128,597,"2026-05-27"],"google/gemma-4-E4B":[383562,5012613,572,"2026-03-02"],"Qwen/Qwen3.5-2B":[2179646,27913376,535,"2026-02-28"],"Qwen/Qwen3-VL-4B-Instruct":[1110353,35131311,550,"2025-10-11"],"jinaai/jina-embeddings-v4":[175592,4660743,549,"2025-05-07"],"Qwen/Qwen2-VL-2B-Instruct":[871572,52189215,530,"2024-08-28"],"apple/DepthPro":[37955,207861,573,"2024-10-03"],"microsoft/trocr-base-handwritten":[120636,31126457,527,"2022-03-02"],"allenai/Molmo-7B-D-0924":[8748,2781136,569,"2024-09-25"],"Wan-AI/Wan2.1-VACE-14B":[129003,570142,526,"2025-05-13"],"microsoft/resnet-50":[78451,574859992,525,"2022-03-16"],"Qwen/Qwen3-VL-2B-Instruct":[823171,221330867,521,"2025-10-19"],"Wan-AI/Wan2.2-S2V-14B":[50747,347334,520,"2025-08-25"],"LiquidAI/d1-3B":[8546,54156,495,"2026-10-05"],"mistralai/Timestral-209M":[27184,66598,494,"2026-10-14"],"stabilityai/sd-turbo":[366070,22685535,478,"2023-11-27"],"unsloth/MiniMax-H3-GGUF":[3517192,10916789,473,"2026-08-07"],"unsloth/Qwen-Image-2.1-GGUF":[1495720,4726937,502,"2026-09-21"],"nvidia/Qwen3.8-Flash-Next-NVFP4":[106560,785581,472,"2026-09-02"],"baidu/ERNIE-4.5-VL-28B-A3B-Thinking":[6339,84173,467,"2025-11-07"],"microsoft/table-transformer-detection":[482260,76986475,435,"2022-10-14"],"apple/Sharp":[18645,94616,441,"2025-12-12"],"nvidia/Nemotron-3-Nano-Omni-30B-A3B-Reasoning-BF16":[98231,3138223,452,"2026-04-20"],"Salesforce/blip2-opt-2.7b":[80294,19423264,448,"2023-02-06"],"microsoft/BiomedCLIP-PubMedBERT_256-vit_base_patch16_224":[113574,14036757,434,"2023-04-05"],"HuggingFaceTB/SmolVLM-256M-Instruct":[243836,8695424,431,"2025-01-17"],"unsloth/Qwen-Image-2512-GGUF":[585396,2304424,421,"2025-12-30"],"stepfun-ai/Step3-VL-10B":[11506,1896879,418,"2026-01-13"],"zai-org/GLM-4.6V":[6559,449223,399,"2025-12-07"],"OpenGVLab/InternVL-Chat-V1-5":[6489,420613,418,"2024-04-18"],"unsloth/FLUX.2-klein-9B-GGUF":[552231,2405376,394,"2026-01-15"],"zai-org/CogVideoX-2b":[12106,1125741,388,"2024-08-05"],"zai-org/SCAIL-2":[20838,97714,373,"2026-06-09"],"tencent/Hunyuan3D-2mv":[47277,180390,354,"2025-03-12"],"Comfy-Org/Comfy-Tatami":[597470,597470,363,"2026-12-07"],"HuggingFaceTB/SmolVLM2-2.2B-Instruct":[69697,3704724,348,"2025-02-08"],"LiquidAI/d1-2B":[17107,35040,369,"2026-10-24"],"zai-org/CogVideoX-5b-I2V":[5087,1257911,330,"2024-09-16"],"Wan-AI/Wan2.2-I2V-A14B-Diffusers":[172598,2323495,329,"2025-07-28"],"LiquidAI/LFM2.5-VL-1.6B":[19371,981212,322,"2026-01-05"],"Comfy-Org/Flux-1-Schnell":[473375,5453818,322,"2024-08-04"],"openai/clip-vit-large-patch14-336":[469976,229908233,310,"2022-04-22"],"openai/shap-e":[4013,402812,293,"2023-07-04"],"LiquidAI/LFM3-VL-2B":[41126,73433,325,"2026-10-19"],"facebook/fasttext-language-identification":[362129,186937085,288,"2023-03-06"],"MiniMaxAI/MiniMax-VL-01":[5139,1386198,288,"2025-01-12"],"HuggingFaceTB/SmolVLM2-256M-Video-Instruct":[42630,2328175,283,"2025-02-11"],"unsloth/Qwen3.6-27B-NVFP4":[1587474,11914404,278,"2026-04-23"],"LiquidAI/LFM3-Audio-2B":[17316,36260,283,"2026-09-08"],"openbmb/MiniCPM-V-4":[29526,1383964,281,"2025-07-12"],"ibm-granite/granite-docling-v2-500m":[25785,25828,277,"2026-07-24"],"internlm/Intern-S1-Pro":[9435,1471871,276,"2026-02-02"],"stepfun-ai/Step-Audio-2-mini":[3759,78098,275,"2025-08-28"],"internlm/Intern-S1":[22017,656575,255,"2025-07-24"],"google/gemma-4-26B-A4B-it-qat-q4_0-gguf":[403681,2274289,253,"2026-05-01"],"BAAI/bge-reranker-base":[1165738,56510374,250,"2023-09-11"],"nvidia/Kumo-Tabular":[1033217,1375495,250,"2026-09-01"],"Wan-AI/Wan2.1-I2V-14B-480P":[204295,2080306,248,"2025-02-25"],"Qwen/Qwen3-VL-8B-Instruct-GGUF":[3091774,7459435,247,"2025-10-31"],"LiquidAI/LFM2.5-VL-450M":[40888,1171109,239,"2026-04-08"],"openbmb/MiniCPM-V-4.7-1B":[536577,1132899,237,"2026-10-06"],"microsoft/table-transformer-structure-recognition":[1132969,42246107,236,"2022-10-14"],"LiquidAI/LFM2.5-VL-3B":[137816,279908,234,"2026-08-11"],"microsoft/Phi-4-multimodal-instruct":[71853,8982689,1619,"2025-02-24"],"openai/whisper-large-v2":[81204,56644213,1822,"2022-12-05"],"nvidia/parakeet-tdt-0.6b-v2":[123079,12096443,1592,"2025-04-15"],"MiniMaxAI/MiniMax-Music3":[5843,47689,1575,"2026-08-07"],"sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2":[22913125,706351650,1409,"2022-03-02"],"nvidia/nemotron-3.5-asr-streaming-0.6b":[636961,5088427,1309,"2026-05-15"],"microsoft/speecht5_tts":[115183,6764040,849,"2023-02-02"],"jinaai/jina-embeddings-v2-base-en":[314608,9140820,740,"2023-09-27"],"facebook/seamless-m4t-v2-large":[376679,5558622,1034,"2023-11-29"],"BAAI/bge-large-zh-v1.5":[319407,28812432,652,"2023-09-12"],"FunAudioLLM/Fun-CosyVoice3-0.5B-2512":[130319,1298194,708,"2025-12-11"],"jinaai/jina-embeddings-v3":[876268,85106298,1169,"2024-09-05"],"openai/whisper-small":[5656098,149459378,649,"2022-09-26"],"nomic-ai/nomic-embed-text-v1":[1305638,61845911,589,"2024-01-31"],"intfloat/multilingual-e5-large-instruct":[1894392,38650730,650,"2024-02-08"],"mistralai/Voxtral-Small-24B-2507":[6677,1007284,554,"2025-07-01"],"openai/whisper-large":[8510,7305835,557,"2022-09-26"],"intfloat/e5-mistral-7b-instruct":[276966,8443860,571,"2023-12-20"],"facebook/musicgen-small":[119362,12138033,532,"2023-06-08"],"FunAudioLLM/SenseVoiceSmall":[54872,244022,523,"2024-07-03"],"nvidia/NV-Embed-v2":[236786,2835399,522,"2024-08-29"],"nomic-ai/nomic-embed-text-v2-moe":[470269,18642932,506,"2025-02-07"],"BAAI/bge-reranker-large":[1732740,40819110,473,"2023-09-12"],"sentence-transformers/paraphrase-multilingual-mpnet-base-v2":[8764326,162712110,498,"2022-03-02"],"BAAI/bge-base-en-v1.5":[8057039,598609168,470,"2023-09-11"],"openai/whisper-tiny":[1122139,25445035,465,"2022-09-26"],"facebook/wav2vec2-base-960h":[1248712,122886231,410,"2022-03-02"],"intfloat/multilingual-e5-small":[10507002,145870476,451,"2023-06-30"],"google/vit-base-patch16-224-in21k":[1259712,238123735,424,"2022-03-02"],"nvidia/canary-1b-v2":[244772,2418075,446,"2025-08-04"],"zai-org/GLM-ASR-Nano-2512":[17626,1768371,389,"2025-12-09"],"intfloat/multilingual-e5-base":[4977825,82288610,408,"2023-05-19"],"jinaai/jina-reranker-v2-base-multilingual":[704037,20772472,361,"2024-06-19"],"sentence-transformers/LaBSE":[1020498,30681944,356,"2022-03-02"],"kyutai/mimi":[237980,22933079,354,"2024-09-10"],"microsoft/harrier-oss-v1-0.6b":[132214,2103047,352,"2026-03-30"],"jinaai/jina-clip-v2":[60659,2998689,348,"2024-10-08"],"sentence-transformers/all-MiniLM-L12-v2":[3387513,262926384,340,"2022-03-02"],"openai/whisper-base":[4874751,62640026,312,"2022-09-26"],"openai/whisper-medium":[225743,21165367,312,"2022-09-26"],"Salesforce/SFR-Embedding-Mistral":[18400,1148684,300,"2024-01-24"],"microsoft/codebert-base":[132283,59470241,290,"2022-03-02"],"jinaai/jina-clip-v1":[245560,5628033,260,"2024-05-21"],"intfloat/e5-large-v2":[547569,46754858,285,"2023-05-19"],"ibm-granite/granite-4.0-1b-speech":[14203,1025257,252,"2026-02-27"],"jinaai/jina-embeddings-v2-base-zh":[12363,2012027,247,"2024-01-10"],"FunAudioLLM/Fun-ASR-Nano-2512":[3327,30206,243,"2025-12-15"],"facebook/w2v-bert-2.0":[496208,43731587,240,"2023-12-19"],"nomic-ai/modernbert-embed-base":[88906,3922722,239,"2024-12-29"],"HauhauCS/Qwen3.6-35B-A3B-Uncensored-HauhauCS-Aggressive":[1957711,15911027,4247,"2026-04-17"],"DavidAU/Qwen3.8-27B-TURBO-Fable-Cold-Fusion-735-882-Heretic-Uncensored-NEO-CODER-MAX-MTP-GGUF":[3151376,8292613,3869,"2026-09-01"],"HauhauCS/Qwen3.5-9B-Uncensored-HauhauCS-Aggressive":[1014782,7481544,2772,"2026-03-04"],"DavidAU/Qwen3.5-9B-The-Defiant-Fable-Uncensored-Heretic-NEO-IMATRIX-MAX-MTP-GGUF":[2000434,8941514,1997,"2026-07-19"],"DavidAU/Qwen3.6-27B-Fable-Fusion-711-Uncensored-Heretic-NM-DAU-NEO-MAX-MTP-GGUF":[414910,5336659,2451,"2026-07-17"],"HauhauCS/Gemma-4-E4B-Uncensored-HauhauCS-Aggressive":[754842,9404494,1755,"2026-04-02"],"HauhauCS/Qwen3.5-35B-A3B-Uncensored-HauhauCS-Aggressive":[185032,3289769,1546,"2026-03-10"],"Jiunsong/supergemma4-26b-uncensored-gguf-v2":[26478,1187829,1013,"2026-04-11"],"SC117/Qwen3.8-Flash-Next-GSQ-RCO-abliterated-GGUF":[3422688,10041208,1134,"2026-10-02"],"HauhauCS/Qwen3.5-4B-Uncensored-HauhauCS-Aggressive":[409837,2345485,969,"2026-03-03"],"DavidAU/Qwen3.6-40B-Claude-4.6-Opus-Deckard-Heretic-Uncensored-Thinking-NEO-CODE-Di-IMatrix-MAX-GGUF":[161475,2587077,873,"2026-05-01"],"AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF":[2160199,2160199,814,"2026-12-18"],"mradermacher/DeepSeek-V4-Pro-Qwen3.5-4B-UNCENSORED-heretic-GGUF":[1148753,1287223,795,"2026-11-12"],"DavidAU/Llama-3.2-8X3B-MOE-Dark-Champion-Instruct-uncensored-abliterated-18.4B-GGUF":[55724,1625630,706,"2024-12-10"],"HauhauCS/Qwen3.6-27B-Uncensored-HauhauCS-Aggressive":[35458,2198467,758,"2026-04-22"],"OpenUncensored/Qwen4-35B-A3B-Uncensored-GGUF":[8505392,8505392,694,"2026-12-04"],"OS-Software/Qwen4-35B-A3B-Uncensored-Heretic-v3-GGUF":[2792259,2792259,661,"2026-12-04"],"HauhauCS/Gemma4-12B-QAT-Uncensored-HauhauCS-Balanced":[814058,3706954,688,"2026-06-22"],"DavidAU/OpenAi-GPT-oss-20b-abliterated-uncensored-NEO-Imatrix-gguf":[115345,1645839,586,"2025-08-07"],"DavidAU/GLM-4.7-Flash-Uncensored-Heretic-NEO-CODE-Imatrix-MAX-GGUF":[39051,584207,457,"2026-01-22"],"HauhauCS/Gemma4-26B-A4B-QAT-Uncensored-HauhauCS-Balanced-MTP":[606494,2453490,440,"2026-06-24"],"mradermacher/DeepSeek-V4-Pro-Qwen3.5-9B-UNCENSORED-heretic-GGUF":[1330029,2452407,439,"2026-11-12"],"DavidAU/Qwen3.6-27B-Heretic-Uncensored-FINETUNE-NEO-CODE-Di-IMatrix-MAX-GGUF":[34789,1857234,436,"2026-04-29"],"AtomicChat/LFM3-1.7B-Uncensored-GGUF":[388557,574402,423,"2026-10-27"],"alesha-pro/Qwen4-35B-A3B-GSQ-RCO-Uncensored-GGUF":[417218,417218,417,"2026-12-06"],"HauhauCS/Gemma-4-E2B-Uncensored-HauhauCS-Aggressive":[156164,1405648,417,"2026-04-02"],"HauhauCS/Qwen3.5-27B-Uncensored-HauhauCS-Aggressive":[38970,1268667,367,"2026-03-05"],"HauhauCS/Gemma4-26B-A4B-Uncensored-HauhauCS-Balanced":[198783,964998,350,"2026-05-14"],"alesha-pro/Qwen3.8-Flash-Next-abliterated-GSQ-RCO-Strata-GGUF":[233654,866337,303,"2026-10-04"],"huihui-ai/Huihui-Qwythos-9B-Claude-Mythos-5-1M-abliterated-GGUF":[77913,372631,303,"2026-06-25"],"HauhauCS/Qwen4-35B-A3B-Uncensored-HauhauCS-Balanced":[851030,851030,291,"2026-12-15"],"Crownelius/Crow-9B-HERETIC-4.6":[3300,254531,285,"2026-03-03"],"DavidAU/Qwen3.8-Flash-Next-Abliterated-Uncensored-Turbo-Brilliance-V2.0-50x-GSQ-RCO-GGUF":[175107,439000,264,"2026-10-15"],"Blackfrost-AI/Qwen3.8-27B-ABLITERATED-GGUF":[63598,566885,263,"2026-08-14"],"mlabonne/Meta-Llama-3.1-8B-Instruct-abliterated-GGUF":[35208,582035,255,"2024-07-24"],"Orenguteng/Llama-3-8B-Lexi-Uncensored-GGUF":[3864,629190,260,"2024-04-23"],"mlabonne/gemma-3-27b-it-abliterated-GGUF":[18602,488234,255,"2025-03-17"],"DavidAU/Qwen3.8-27B-TWIN-TURBO-Fable-Cold-Fusion-709-L-Uncensored-NM-DAU-NEO-MTP-GGUF":[87536,396787,246,"2026-09-10"],"Orenguteng/Llama-3.1-8B-Lexi-Uncensored-V2-GGUF":[5144,680729,240,"2024-08-09"],"DavidAU/OpenAi-GPT-oss-20b-HERETIC-uncensored-NEO-Imatrix-gguf":[49084,515526,241,"2025-11-17"],"mradermacher/Huihui-Qwen3-Coder-30B-A3B-Instruct-abliterated-i1-GGUF":[139065,573405,239,"2025-08-03"],"huihui-ai/Huihui-gpt-oss-20b-BF16-abliterated":[37947,452870,233,"2025-08-06"],"HauhauCS/Gemma4-31B-QAT-Uncensored-HauhauCS-Balanced-MTP":[111778,866428,233,"2026-06-24"],"ttindall/Qwen3.8-27B-Defiance-Uncensored-MTP-GGUF":[1334645,2363379,227,"2026-10-17"],"llmfan46/gemma-4-31B-it-uncensored-heretic-v1-GGUF":[188956,929000,227,"2026-04-03"],"huihui-ai/Huihui-Qwen3.8-Flash-Next-abliterated-GGUF":[180072,868555,227,"2026-09-06"],"HauhauCS/Qwen3.6-27B-Uncensored-HauhauCS-Balanced":[38293,883253,222,"2026-04-23"],"SC117/Swift-1.5-Qwen3.8-Flash-Next-GSQ-RCO-abliterated-GGUF":[284768,954355,205,"2026-10-03"],"DavidAU/Qwen3.8-27B-Ultimate-Heretic-Uncensored-Turbo-Brilliance-V2.0-50x-NEO-GGUF":[202543,350754,219,"2026-11-04"],"HauhauCS/Qwen3.5-2B-Uncensored-HauhauCS-Aggressive":[131556,701867,207,"2026-03-05"],"HauhauCS/Qwen3.5-122B-A10B-Uncensored-HauhauCS-Aggressive":[139047,1556211,203,"2026-03-22"],"huihui-ai/Huihui-DeepSeek-V4-Flash-abliterated-ds4-GGUF":[1039065,3222075,191,"2026-05-26"],"huihui-ai/Huihui-Qwen3.6-35B-A3B-abliterated-MTP-GGUF":[535035,6168602,184,"2026-05-19"],"Abiray/Inkling-2-Mini-Unbound-Uncensored-v3.1-GSQ-RCO-GGUF":[92590,92590,182,"2026-11-29"],"AtomicChat/NemoChonk-Nano-95B-A7B-Uncensored-GGUF":[519414,519414,191,"2026-12-17"],"bartowski/DeepSeek-R1-Distill-Qwen-32B-abliterated-GGUF":[56873,1189465,184,"2025-01-25"],"DavidAU/L3.2-Rogue-Creative-Instruct-Uncensored-Abliterated-7B-GGUF":[9096,332204,181,"2024-10-28"],"Andycurrent/Gemma-3-1B-it-GLM-4.7-Flash-Heretic-Uncensored-Thinking_GGUF":[23537,7947804,179,"2026-02-18"],"DavidAU/Llama-3.2-8X4B-MOE-V2-Dark-Champion-Instruct-uncensored-abliterated-21B-GGUF":[10904,251756,175,"2025-02-12"],"DavidAU/Gemma-The-Writer-N-Restless-Quill-10B-Uncensored-GGUF":[16571,423676,178,"2024-10-25"],"llmfan46/Qwen3.6-35B-A3B-uncensored-heretic-Native-MTP-Preserved-GGUF":[180735,662891,175,"2026-05-08"],"Kujirachan/Muse-Glimmer-1.5-30B-CHiPS-Abliterated-GGUF":[239871,239871,178,"2026-12-19"],"llmfan46/Qwen3.6-27B-uncensored-heretic-v2-Native-MTP-Preserved-GGUF":[7863,338103,171,"2026-05-06"],"DavidAU/Mistral-MOE-4X7B-Dark-MultiVerse-Uncensored-Enhanced32-24B-gguf":[6808,202175,175,"2024-12-26"],"Abiray/DeepSeek-V4.1-Flash-1017-Uncensored-GSQ-RCO-IQ2_XXS-GGUF":[270039,931173,160,"2026-10-24"],"mradermacher/DeepSeek-R1-Distill-Qwen-14B-Uncensored-GGUF":[8047,448425,166,"2025-01-25"],"QuantFactory/DarkIdol-Llama-3.1-8B-Instruct-1.2-Uncensored-GGUF":[3996,611816,152,"2024-07-28"],"bartowski/Llama-3.2-3B-Instruct-uncensored-GGUF":[28653,871865,149,"2024-10-26"],"DavidAU/Qwen3.5-9B-Claude-4.6-OS-Auto-Variable-HERETIC-UNCENSORED-THINKING-MAX-NEOCODE-Imatrix-GGUF":[21143,327964,152,"2026-03-09"],"bartowski/Qwen2.5-Coder-7B-Instruct-abliterated-GGUF":[96434,380365,149,"2024-11-13"],"lukey03/Qwen3.5-9B-abliterated-GGUF":[90761,431351,140,"2026-03-03"],"llmfan46/Qwen3.6-35B-A3B-uncensored-heretic-GGUF":[124308,517401,137,"2026-04-20"],"huihui-ai/Huihui-Qwen3.6-35B-A3B-Claude-4.7-Opus-abliterated-MTP-GGUF":[27422,599062,129,"2026-05-19"],"KevinJK51/Qwen3.6-12B-IQ-Ultra-Heretic-Uncensored-Thinking-V2-Hightop-GGUF":[11833,223397,129,"2026-05-17"],"DavidAU/Qwen3.8-40B-Ultimate-Heretic-Uncensored-Turbo-Brilliance-2.0-50x-NEO-GGUF":[60384,124073,129,"2026-11-10"],"Kujirachan/Qwen4-35B-A3B-CHiPS-Abliterated-GGUF":[750235,750235,123,"2026-12-04"],"HauhauCS/Qwen3VL-8B-Uncensored-HauhauCS-Aggressive":[76262,333386,117,"2026-01-31"],"chimingw/Qwen3.8-27B-Uncensored-OrcaRouter-GGUF":[24659,403896,115,"2026-08-15"],"mradermacher/Llama3.3-8B-Instruct-Thinking-Heretic-Uncensored-Claude-4.5-Opus-High-Reasoning-i1-GGUF":[60129,883329,111,"2026-01-02"],"bartowski/huihui-ai_QwQ-32B-abliterated-GGUF":[5664,232312,114,"2025-03-07"],"TrevorJS/gemma-4-E4B-it-uncensored-GGUF":[20521,250540,108,"2026-04-04"],"DreamFast/gemma-3-12b-it-heretic-v2":[7322,96506,108,"2026-03-10"],"bartowski/Qwen2.5-Coder-14B-Instruct-abliterated-GGUF":[79749,379063,106,"2024-11-13"],"TheBloke/SOLAR-10.7B-Instruct-v1.0-uncensored-GGUF":[4283,264541,105,"2023-12-19"],"paperscarecrow/Gemma-4-31B-it-abliterated":[7100,1461819,126,"2026-04-02"],"Bucoid/Qwen3.8-27B-Heretic-Ara-16GB-VRAM-IQ4-XS-MTP-GGUF":[16811,198213,106,"2026-08-18"],"jackjusko/Swift-1.5-Flash-Next-Heretic-ReverseEngineer":[3334,13477,105,"2026-10-28"],"huihui-ai/Huihui-Qwen3.6-27B-abliterated-MTP-GGUF":[11010,382848,104,"2026-05-19"],"DavidAU/Llama-3.2-4X3B-MOE-Hell-California-Uncensored-10B-GGUF":[6623,130036,103,"2024-12-12"],"TrevorJS/gemma-4-26B-A4B-it-uncensored-GGUF":[38289,301151,103,"2026-04-04"],"bartowski/gemma-2-2b-it-abliterated-GGUF":[38280,498638,102,"2024-08-01"],"QuantFactory/NeuralDaredevil-8B-abliterated-GGUF":[6324,149859,103,"2024-05-29"],"DavidAU/Qwen3.8-27B-TWIN-TURBO-Fable-Cold-Fusion-709-ULTRA-HERETIC-Uncensored-NM-DAU-NEO-MTP-GGUF":[29296,307566,101,"2026-09-17"],"TheBloke/Wizard-Vicuna-13B-Uncensored-GGUF":[7092,408378,101,"2023-09-19"],"llmfan46/gemma-4-Ortenzya-The-Creative-Wordsmith-31B-it-uncensored-heretic-GGUF":[59242,525819,98,"2026-05-13"],"mradermacher/DeepSeek-R1-Distill-Qwen-7B-Uncensored-i1-GGUF":[12519,471546,98,"2025-01-21"],"llmfan46/Qwythos-9B-Claude-Mythos-5-1M-uncensored-heretic-GGUF":[9131,121838,97,"2026-06-29"],"mradermacher/DeepSeek-R1-Distill-Qwen-32B-Uncensored-GGUF":[8336,599694,100,"2025-01-26"],"DreamFast/gemma-3-12b-it-heretic":[3742,153350,96,"2026-01-11"],"0bserverx/Qwen3.8-27B-Heretic-GSQ-RCO-GGUF":[25066,142986,90,"2026-09-20"],"mradermacher/Mistral-Nemo-2407-12B-Thinking-Claude-Gemini-GPT5.2-Uncensored-HERETIC-GGUF":[72511,252093,89,"2026-01-10"],"bartowski/Qwen2.5-14B_Uncensored_Instruct-GGUF":[15722,458037,89,"2024-09-22"],"igorls/gemma-4-12B-it-heretic-GGUF":[41110,159310,87,"2026-06-04"],"zaakirio/gemma-4-12b-it-uncensored-GGUF":[101820,558826,89,"2026-06-04"],"DavidAU/Inkling-2-Mini-26B-Heretic-Uncensored-Turbo-Brilliance-V2.0-50X-NEO-GGUF":[179853,179853,82,"2026-11-23"],"bartowski/orcarouter_Qwen3.8-27B-Uncensored-GGUF":[173861,688618,81,"2026-08-27"],"mradermacher/gemma-4-26B-A4B-it-ultra-uncensored-heretic-i1-GGUF":[135524,1120859,81,"2026-04-13"],"huihui-ai/Huihui-Qwen3.5-4B-abliterated":[20312,145722,81,"2026-03-07"],"llmfan46/Qwen3.5-9B-Ultra-Uncensored-Heretic-GGUF":[78920,227212,81,"2026-03-30"],"Andycurrent/Gemma-3-4B-VL-it-Gemini-Pro-Heretic-Uncensored-Thinking_GGUF":[6274,155389,81,"2026-02-09"],"mrfakename/DeepSeek-V4.1-Flash-1017-abliterated":[20934,39896,80,"2026-10-17"],"nohurry/gemma-4-26B-A4B-it-heretic-GUFF":[10537,153945,78,"2026-04-02"],"SC117/Qwen3.8-Flash-Next-abliterated-UD-GGUF":[37139,51715,77,"2026-11-14"],"SC117/gemma-4-12B-it-heretic-QAT-GGUF":[22737,123111,74,"2026-06-08"],"mradermacher/gemma-4-31B-it-heretic-i1-GGUF":[45135,172265,73,"2026-04-15"],"DavidAU/Qwen3.6-40B-Fable-Fusion-6-Core-Deckard-Eleanor-Heretic-Uncensored-NM-DAU-NEO-MAX-MTP-GGUF":[8318,123444,76,"2026-08-09"],"jimmy31chen/RVN-Qwen3.8-Flash-Next-Abliterated-Uncensored-IQ3_S-Strata":[249039,1002410,73,"2026-10-01"],"Zapdev-Labs/Muse-Glimmer-30B-Abliterated-GGUF":[68012,238108,71,"2026-08-10"],"mradermacher/Qwen3-VL-8B-Instruct-abliterated-v2.0-GGUF":[60487,265889,71,"2025-11-10"],"Abiray/Qwen4-35B-A3B-GSQ-RCO-Uncensored-abliterated-GGUF":[270823,270823,66,"2026-12-06"],"mradermacher/gemma-4-26B-A4B-it-heretic-GGUF":[38818,245155,67,"2026-04-04"],"bartowski/Qwen2.5-Coder-32B-Instruct-abliterated-GGUF":[19918,223453,71,"2024-11-13"],"AtomicChat/Qwen4-35B-A3B-Uncensored-GSQ-RCO-GGUF":[269374,269374,66,"2026-12-08"],"mlabonne/gemma-3-12b-it-abliterated-v2-GGUF":[13311,220556,65,"2025-05-28"],"prithivMLmods/Gliese-Qwen3.5-9B-Abliterated-Caption":[6593,112642,65,"2026-03-10"],"SC117/gemma-4-26B-A4B-it-qat-heretic-GGUF":[91782,189196,64,"2026-06-08"],"AtomicChat/MiniCPM-V-4.7-35B-A3B-Uncensored-GGUF":[986839,1589723,64,"2026-10-12"],"groxaxo/Huihui-gemma-4-26B-A4B-it-abliterated-GGUF":[69462,331932,64,"2026-04-11"],"Crownelius/Crow-4B-Opus-4.6-Distill-Heretic_Qwen3.5":[3029,60160,64,"2026-03-03"],"DreamFast/qwen3-8b-heretic":[8003,52414,63,"2026-03-20"],"mradermacher/Qwen2.5-VL-7B-Instruct-abliterated-GGUF":[42221,365451,63,"2025-04-12"],"mradermacher/Qwen3.8-9B-Distill-uncensored-heretic-GGUF":[680389,826694,62,"2026-08-24"],"OS-Software/Swift-Qwen4-35B-A3B-Uncensored-Heretic-GGUF":[417638,417638,60,"2026-12-12"],"bartowski/gemma-2-9b-it-abliterated-GGUF":[34805,263417,60,"2024-07-21"],"huihui-ai/Huihui-Qwen3.8-27B-Coder390-EfficientThink-abliterated-GGUF":[26971,107867,62,"2026-10-14"],"bartowski/mlabonne_Qwen3-14B-abliterated-GGUF":[43466,279417,59,"2025-04-29"],"llmfan46/gemma-4-26B-A4B-it-uncensored-heretic-GGUF":[25484,263338,59,"2026-04-07"],"mlabonne/gemma-3-12b-it-abliterated-GGUF":[23268,153966,58,"2025-03-17"],"huihui-ai/Huihui-gemma-4-12B-agentic-fable5-abliterated-GGUF":[10850,60899,57,"2026-06-22"],"mradermacher/Qwen3.5-9B-Claude-4.6-HighIQ-INSTRUCT-HERETIC-UNCENSORED-GGUF":[16792,167413,59,"2026-03-04"],"DreamFast/Qwen3-VL-8B-Heretic-1.3.0":[7240,33578,58,"2026-06-05"],"bartowski/huihui-ai_Qwen3-Coder-Next-abliterated-GGUF":[157761,494025,56,"2026-02-09"],"bartowski/Qwen2.5-Coder-3B-Instruct-abliterated-GGUF":[48484,155364,57,"2024-11-13"],"AtomicChat/Qwen3.8-Flash-Next-Uncensored-GGUF":[109318,208424,55,"2026-10-07"],"llmfan46/Qwen3.5-35B-A3B-ultra-uncensored-heretic-GGUF":[7363,135091,54,"2026-03-03"],"llmfan46/Qwen3.8-27B-Uncensored-Heretic-Native-MTP-Preserved-v1-GGUF":[22497,128444,55,"2026-08-30"],"Noobito45/Qwen3.8-9B-heretic-uncensored-NVFP4-GGUF":[12658,134466,53,"2026-08-18"],"DavidAU/Qwen3.6-40B-Grand-Intelligence-Fable-Fusion-Uncensored-Heretic-NM-DAU-NEO-MAX-MTP-GGUF":[3646,89337,55,"2026-08-09"],"llmfan46/gemma-4-12B-coder-fable5-composer2.5-v1-uncensored-heretic-GGUF":[10954,119530,53,"2026-06-21"],"nif0/Qwen3-VL-32B-Instruct-ultra-uncensored-heretic-H3-GGUF":[30169,188675,51,"2026-08-04"],"mradermacher/DeepSeek-R1-Distill-Llama-8B-Abliterated-GGUF":[13729,779887,51,"2025-01-21"],"mradermacher/OpenAI-gpt-oss-20B-Claude-4.5-Opus-Heretic-Uncensored-i1-GGUF":[7255,238467,51,"2026-02-12"],"SC117/Spark-X2.6-4B-abliterated-FIT-GGUF":[32667,86051,50,"2026-10-22"],"Abiray/DeepSeek-V4.1-Flash-1017-Uncensored-GSQ-RCO-Coder-GGUF":[68810,257855,50,"2026-11-02"],"Abiray/MiniCPM5-2B-heretic-abliterated-GGUF":[9768,60722,50,"2026-09-08"],"DreamFast/qwen3-4b-heretic":[6851,58323,50,"2026-03-10"],"bartowski/huihui-ai_DeepSeek-R1-Distill-Llama-70B-abliterated-GGUF":[42776,306270,49,"2025-02-01"],"mrfakename/Ergo-Abliterated":[24184,24184,49,"2026-12-01"],"mradermacher/Qwen3.5-27B-heretic-GGUF":[17698,110482,49,"2026-02-26"],"huihui-ai/Huihui-gpt-oss-20b-BF16-abliterated-v2":[9135,84602,49,"2025-09-27"],"Youssofal/MiniMax-M2.7-Abliterated-Heretic-GGUF":[5191,23966,49,"2026-04-12"],"ayozhee/Qwen3.8-27B-Abliterated-GSQ-Orca-GGUF":[4384,28595,49,"2026-09-08"],"mradermacher/DeepSeek-R1-Distill-Qwen-14B-abliterated-v2-GGUF":[21923,122463,48,"2025-01-24"],"bigscience/bloom":[6666,4917115,5026,"2022-05-19"],"llmfan46/Qwen3.6-27B-uncensored-heretic-v2-GGUF":[5923,171455,48,"2026-04-29"],"abenzerps/Qwen-Image-2.1-Turbo-Quantized":[329409,2596355,5737,"2026-09-20"],"openai-community/gpt2":[28017476,1012394578,3813,"2022-03-02"],"ornith-ai/Ornith-1.5-9B-GGUF":[5543275,23011432,3507,"2026-08-19"],"Amazon-FMR/Ergo":[80042,80042,3444,"2026-11-23"],"nvidia/LocateAnything-3B":[15347,2630086,3221,"2026-03-02"],"empero-ai/Qwythos-9B-Claude-Mythos-5-1M-GGUF":[175242,3985795,2986,"2026-06-19"],"Qwen/QwQ-32B":[31323,3666142,2928,"2025-03-05"],"yuxinlu1/gemma-4-12B-coder-fable5-composer2.5-v1-GGUF":[130556,2218557,3028,"2026-06-10"],"Jackrong/Qwen3.5-27B-Claude-4.6-Opus-Reasoning-Distilled":[62053,1365276,2913,"2026-02-27"],"ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF":[6607911,6607911,2677,"2026-12-05"],"microsoft/VibeVoice-1.5B":[49302,4083429,2526,"2025-08-25"],"ISTA-DASLab/Qwen3.8-27B-GSQ-RCO-GGUF":[1314132,5462985,2615,"2026-08-28"],"Cloudflare/clef":[26863,131508,2358,"2026-09-30"],"SulphurAI/Sulphur-2-base":[81258,3550932,2245,"2026-05-03"],"Qwen/Qwen2.5-Coder-32B-Instruct":[403995,14678042,2225,"2024-11-06"],"tiiuae/falcon-40b":[13806,2761928,2438,"2023-05-24"],"meta-models/Muse-Glimmer-30B":[155849,1371551,2210,"2026-08-09"],"nvidia/Llama-3.1-Nemotron-70B-Instruct-HF":[8458,1955711,2072,"2024-10-12"],"briaai/RMBG-1.4":[201686,18284530,2067,"2023-12-12"],"HuggingFaceH4/zephyr-7b-beta":[47630,13038768,1863,"2023-10-26"],"OBLITERATUS/Qwen3.8-27B-OBLITERATED":[702486,3385119,1845,"2026-08-19"],"TinyLlama/TinyLlama-1.1B-Chat-v1.0":[799853,52705728,1949,"2023-12-30"],"yuxinlu1/gemma-4-12B-agentic-fable5-composer2.5-v2-3.5x-tau2-GGUF":[78910,2375974,1818,"2026-06-19"],"Nanbeige/Nanbeige4.3-3B":[24522,24522,1820,"2026-12-08"],"dealignai/Gemma-4-31B-JANG_4M-CRACK":[9061,409890,1804,"2026-04-04"],"jialinyyzz/humanizer":[574048,1209255,1693,"2026-09-11"],"Qwen/QwQ-32B-Preview":[8052,1531932,1737,"2024-11-27"],"docling-project/SmolDocling-256M-preview":[29075,2084015,1632,"2025-02-12"],"2Noise/ChatTTS":[6445,193946,1675,"2024-05-25"],"nanonets/Nanonets-OCR-s":[8373,2179801,1587,"2025-06-10"],"suno/bark":[11677,2210276,1583,"2023-04-25"],"Qwen/Qwen3.5-397B-A17B":[113625,6821456,1582,"2026-02-16"],"fishaudio/s2-pro":[73968,1589256,1581,"2026-03-09"],"microsoft/bitnet-b1.58-2B-4T":[9293,321353,1529,"2025-04-15"],"EleutherAI/gpt-j-6b":[82040,9501928,1526,"2022-03-02"],"Qwen/Qwen3-Coder-480B-A35B-Instruct":[45535,1281781,1395,"2025-07-22"],"ACE-Music/ACE-Music-V1-Flash":[13505,13505,1378,"2026-12-11"],"dots-studio/dots.ocr":[42176,7813711,1338,"2025-07-30"],"XHToken/Spark-X2.5-4B":[5711,83544,1349,"2026-08-24"],"unsloth/Qwen3.6-27B-MTP-GGUF":[63395,7106720,1293,"2026-05-11"],"Qwen/Qwen2-VL-7B-Instruct":[224386,37987385,1293,"2024-08-28"],"ISTA-DASLab/Qwen3.8-Flash-Next-GSQ-RCO-GGUF":[8136814,23075240,1287,"2026-09-07"],"01-ai/Yi-34B":[17546,567121,1302,"2023-11-01"],"RecursiveSI/flint":[18285,87082,1260,"2026-10-21"],"XingChen-AGI/Xing4.1-Preview":[20279,20476,1287,"2026-11-25"],"ISTA-DASLab/Inkling-2-Mini-GSQ-RCO-GGUF":[544962,544962,1184,"2026-11-26"],"InfiX-ai/InfiX-V1-base":[6640,6640,1081,"2026-11-20"],"tiiuae/falcon-7b":[128032,16933863,1108,"2023-04-24"],"Supertone/supertonic-3":[136320,492891,1069,"2026-05-06"],"Qwen/Qwen3-235B-A22B":[153742,7932049,1122,"2025-04-27"],"XHToken/Spark-X2.6-4B":[17162,56477,1063,"2026-10-19"],"Nanbeige/Nanbeige4.1-3B":[8602,1415453,1061,"2026-02-10"],"poolside/Laguna-S-2.1":[18232,1011307,1055,"2026-07-13"],"LumineResearch/Lumine2":[16532,16532,1037,"2026-12-02"],"BreezeBlue/Breeze-TTS-2":[18631,74472,1038,"2026-08-25"],"ornith-ai/Ornith-1.0-35B-GGUF":[1275361,12713469,1051,"2026-06-25"],"Nanbeige/Nanbeige4.3-33B":[12169,38089,1037,"2026-10-24"],"tiiuae/falcon-7b-instruct":[35863,27301029,1032,"2023-04-25"],"Cactus-Compute/mirage":[142348,206995,988,"2026-11-05"],"adept/fuyu-8b":[9357,1340864,1016,"2023-10-17"],"ACE-Music/Ace-Step1.5":[135153,745912,1031,"2026-01-23"],"nvidia/NVIDIA-Nemotron-3.5-Transcribe-30B-A4B":[73876,169282,1053,"2026-10-07"],"ornith-ai/Ornith-1.5-35B-A3B":[313951,1397612,987,"2026-08-18"],"Aleph-Alpha/Bienenelfe-1":[13002,44857,981,"2026-10-02"],"unsloth/Qwen3.6-27B-GGUF":[390490,7006688,979,"2026-04-22"],"maya-research/maya1":[10104,379259,946,"2025-10-18"],"OBLITERATUS/Qwen4-35B-A3B-OBLITERATED":[718569,718569,947,"2026-12-04"],"nlpconnect/vit-gpt2-image-captioning":[63988,60690033,939,"2022-03-02"],"google/gemma-4-12B":[51119,1063427,921,"2026-05-23"],"Cloudflare/clef-flash":[28748,104398,917,"2026-09-30"],"bosonai/higgs-tts-3-4b":[45477,1050679,913,"2026-06-04"],"ukisai/Swift-Qwen4-35B-A3B":[9083,9083,885,"2026-12-07"],"nokeepai/Qwen4-35B-A3B-Unbound-GGUF":[3065883,3065883,862,"2026-12-05"],"LoyalAI/loyal-6gb":[340642,340642,830,"2026-12-16"],"GeneralReasoning/Relic-Y2K-20B-Chat":[2840,2840,424,"2026-12-17"],"meta-models/Muse-Glimmer-1.5-30B-GGUF":[1193847,1193847,389,"2026-12-10"],"naklecha/caramel-2":[6879,6879,463,"2026-12-16"],"nvidia/NVIDIA-Nemotron-3.5-Decision-8B-NVFP4":[4466,4476,528,"2026-11-12"],"jesdga/Mistral-5-Nano-Basalt":[734675,734675,366,"2026-12-17"],"ISTA-DASLab/Muse-Glimmer-1.5-30B-GSQ-RCO-GGUF":[38854,38854,242,"2026-12-21"],"banyohavlusu23/Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF":[791937,791937,671,"2026-12-08"],"Sandflow/dust-research-v1-9b":[4215,4215,517,"2026-12-04"],"DataifyResearch/Minimax-h3_Singularity_V3":[387899,387899,298,"2026-12-19"],"HuggingFaceSwarms/SmolSwarm-9B":[1977,1977,371,"2026-12-15"],"perplexity-ai/hydra-1-flash":[1698,1698,313,"2026-12-15"],"sabicap/sabi-noema-1.5":[1918,1918,348,"2026-11-20"],"meta-models/Muse-Glimmer-1.5-30B-NVFP4":[18799,18799,284,"2026-12-10"],"AtomicChat/DeepSeek-V4.1-Flash-1214-Uncensored-GSQ-RCO-GGUF":[705002,705002,792,"2026-12-14"],"gh:lobehub/lobehub":[-1,47278,86859,"2026-12-22"],"gh:LibreChat-AI/LibreChat":[-1,-1,48487,"2023-02-12"],"gh:infiniflow/ragflow":[-1,-1,95802,"2023-12-12"],"gh:chatboxai/chatbox":[-1,-1,42839,"2023-03-06"],"gh:khoj-ai/khoj":[-1,-1,38518,"2021-08-16"],"gh:onyx-dot-app/onyx":[-1,73248,33897,"2026-12-22"],"gh:n4ze3m/page-assist":[-1,-1,8391,"2023-04-09"],"gh:anomalyco/opencode":[-1,85280669,235380,"2026-12-22"],"gh:n8n-io/n8n":[-1,-1,215001,"2019-06-22"],"gh:langgenius/dify":[-1,-1,163557,"2023-04-12"],"gh:langflow-ai/langflow":[-1,-1,157440,"2023-02-08"],"gh:zylon-ai/private-gpt":[-1,-1,57693,"2023-05-02"],"gh:OpenHands/OpenHands":[-1,56176,96146,"2026-12-21"],"gh:aaif-goose/goose":[-1,2990745,58083,"2026-12-17"],"gh:QwenLM/qwen-code":[-1,-1,31534,"2025-06-26"],"gh:charmbracelet/crush":[-1,1217295,29813,"2026-12-23"],"gh:Kilo-Org/kilocode":[-1,-1,28380,"2025-03-10"],"gh:openclaw/openclaw":[-1,-1,396632,"2025-11-24"],"gh:zed-industries/zed":[-1,17895368,97417,"2026-12-16"],"gh:LykosAI/StabilityMatrix":[-1,3166355,9171,"2026-11-24"],"gh:pinokiocomputer/pinokio":[-1,13257510,8508,"2026-11-24"],"gh:ggml-org/llama.vscode":[-1,-1,1576,"2025-01-06"],"gh:upscayl/upscayl":[-1,86869680,54739,"2024-12-25"],"gh:k4yt3x/video2x":[-1,1434041,23225,"2025-01-24"],"gh:lllyasviel/FramePack":[-1,653481,17548,"2025-04-18"],"gh:Acly/krita-ai-diffusion":[-1,1375377,11087,"2026-12-13"],"gh:vladmandic/sdnext":[-1,-1,7411,"2022-12-24"],"gh:cjpais/Handy":[-1,8601750,43543,"2026-12-07"],"gh:m-bain/whisperX":[-1,-1,27065,"2022-12-09"],"gh:SubtitleEdit/subtitleedit":[-1,1409144,15421,"2026-12-22"],"gh:thewh1teagle/vibe":[-1,2866570,8519,"2026-12-01"],"gh:nihui/rife-ncnn-vulkan":[-1,375417,1165,"2022-10-29"],"gh:opendatalab/MinerU":[-1,-1,85565,"2024-02-29"],"gh:docling-project/docling":[-1,-1,72311,"2024-07-09"],"gh:Anjok07/ultimatevocalremovergui":[-1,7148217,28242,"2026-12-18"],"gh:k2-fsa/sherpa-onnx":[-1,-1,16803,"2022-09-01"],"gh:rsxdalv/TTS-WebUI":[-1,-1,3336,"2023-04-27"],"gh:microsoft/markitdown":[-1,-1,203744,"2024-11-13"],"gh:tesseract-ocr/tesseract":[-1,4854758,78046,"2026-12-19"],"gh:hiyouga/LlamaFactory":[-1,-1,76675,"2023-05-28"],"gh:paperless-ngx/paperless-ngx":[-1,-1,49565,"2022-02-12"],"gh:ocrmypdf/OCRmyPDF":[-1,-1,35599,"2013-12-20"],"gh:EleutherAI/lm-evaluation-harness":[-1,-1,14729,"2020-08-28"],"gh:axolotl-ai-cloud/axolotl":[-1,-1,12817,"2023-04-14"],"gh:arcee-ai/mergekit":[-1,-1,7528,"2023-08-21"],"gh:kohya-ss/sd-scripts":[-1,-1,7310,"2022-12-18"],"gh:vllm-project/llm-compressor":[-1,-1,4050,"2024-06-20"],"gh:searxng/searxng":[-1,-1,40754,"2021-04-12"],"gh:qdrant/qdrant":[-1,1478284,36145,"2026-12-21"],"gh:lutzroeder/netron":[-1,471768,33811,"2026-12-18"],"gh:chroma-core/chroma":[-1,-1,29931,"2022-10-05"],"gh:LibreHardwareMonitor/LibreHardwareMonitor":[-1,9095989,9716,"2026-02-14"],"gh:kovidgoyal/calibre":[-1,-1,26823,"2013-05-28"],"gh:zealdocs/zeal":[-1,-1,12936,"2013-01-20"],"gh:kiwix/kiwix-desktop":[-1,-1,1631,"2017-12-03"],"gh:OpenCPN/OpenCPN":[-1,-1,1540,"2010-02-02"],"gh:learningequality/kolibri":[-1,-1,1218,"2016-01-19"],"gh:Crosstalk-Solutions/project-nomad":[-1,-1,45985,"2025-06-24"],"gh:ArchiveBox/ArchiveBox":[-1,-1,29245,"2017-05-05"],"gh:openzim/zimit":[-1,-1,884,"2016-06-21"]}}
'@
$StatsPath = Join-Path $HOME '.ai-model-downloader-stats.json'
$script:StatsDate = ''

function Format-Count($Number) {
    if ($null -eq $Number -or $Number -lt 0) { return '' }
    if ($Number -ge 1e9) { return ('{0:N1}B' -f ($Number / 1e9)) }
    if ($Number -ge 1e6) { return ('{0:N1}M' -f ($Number / 1e6)) }
    if ($Number -ge 1e3) { return ('{0:N1}K' -f ($Number / 1e3)) }
    return "$Number"
}

# "10k", "1.5m", "2000" -> a number; anything else -> 0
function ConvertTo-Number([string]$Text) {
    if ("$Text".Trim() -notmatch '^([\d,]+(?:\.\d+)?)\s*([kKmM]?)$') { return [long]0 }
    $value = [double]($Matches[1] -replace ',', '')
    switch ($Matches[2].ToLower()) { 'k' { $value *= 1e3 } 'm' { $value *= 1e6 } }
    return [long]$value
}

function Import-Stats {
    $sources = @($StatsSnapshot)
    if ([IO.File]::Exists($StatsPath)) { try { $sources += [IO.File]::ReadAllText($StatsPath) } catch { Write-Verbose "Stats cache not read: $($_.Exception.Message)" } }
    $best = $null
    foreach ($text in $sources) {
        try {
            $data = $text | ConvertFrom-Json
            if ($data.date -match '^\d{4}-\d{2}-\d{2}$' -and $data.hf -and (-not $best -or $data.date -ge $best.date)) { $best = $data }
        }
        catch { Write-Verbose "Stats source skipped: $($_.Exception.Message)" }
    }
    if (-not $best) { return }
    try { $script:BuiltInStats = ($StatsSnapshot | ConvertFrom-Json).hf } catch { $script:BuiltInStats = $null }
    $script:StatsDate = $best.date
    foreach ($m in $Models) {
        $m.Dl30 = [long]-1; $m.DlAll = [long]-1; $m.Likes = [long]-1; $m.Released = ''
        $source = $m.Source -replace '^web:https://github\.com/([\w.-]+/[\w.-]+).*$', 'gh:$1'
        $entry = $best.hf.PSObject.Properties[$source]
        # Release dates do not change, so a refreshed count without one keeps the built-in date.
        $fixed = if ($script:BuiltInStats) { $script:BuiltInStats.PSObject.Properties[$source] }
        if ($fixed -and @($fixed.Value).Count -ge 4) { $m.Released = "$(@($fixed.Value)[3])" }
        if (-not $entry) { $entry = $fixed }
        if (-not $entry) { continue }
        $v = @($entry.Value)
        if ($v.Count -ge 2 -and $v[0] -is [ValueType] -and $v[1] -is [ValueType]) {
            $m.Dl30 = [long]$v[0]; $m.DlAll = [long]$v[1]
            if ($v.Count -ge 3 -and $v[2] -is [ValueType]) { $m.Likes = [long]$v[2] }
            if ($v.Count -ge 4 -and "$($v[3])" -match '^\d{4}-\d{2}-\d{2}$') { $m.Released = "$($v[3])" }
        }
    }
}
Import-Stats

# Asks Hugging Face for fresh counts (no sign-in, nothing is sent but the repository names) and keeps them for next time.
function Update-Stats {
    Reset-Pause
    $repos = @($Models | Where-Object { $_.Source -match '^[\w.-]+/[\w.-]+$' } | ForEach-Object { $_.Source } | Select-Object -Unique)
    Write-Host "Fetching download counts for $($repos.Count) repositories..."
    $map = [ordered]@{}
    foreach ($m in $Models) { if ($m.Dl30 -ge 0 -and $m.Source -match '^[\w.-]+/[\w.-]+$') { $map[$m.Source] = @($m.Dl30, $m.DlAll, $m.Likes, $m.Released) } }   # older numbers stay if a request fails
    # Hugging Face allows 500 of these requests in five minutes, and downloads need some of them too. So makers with several
    # entries are asked for once, and the refresh waits while fewer than 150 are left.
    $asks = [System.Collections.Generic.Queue[string]]::new()
    foreach ($g in $repos | Group-Object { ($_ -split '/')[0] }) { if ($g.Count -gt 1) { $asks.Enqueue("$($g.Name)/") } else { $asks.Enqueue($g.Group[0]) } }
    $fresh = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $wanted = [System.Collections.Generic.HashSet[string]]::new([string[]]$repos, [StringComparer]::OrdinalIgnoreCase)
    $base = $HF
    $second = $false; $sent = 0; $stopped = $false
    $script:RepoFacts = @{}; $gone = [System.Collections.Generic.List[string]]::new()    # for the comparison with the sources
    while ($asks.Count) {
        if (Test-Pause) { $stopped = $true; break }
        $batch = @(for ($i = 0; $i -lt 12 -and $asks.Count; $i++) { $asks.Dequeue() })
        $answers = @($batch | ForEach-Object -ThrottleLimit 6 -Parallel {
                $ask = $_
                $want = 'expand%5B%5D=downloads&expand%5B%5D=downloadsAllTime&expand%5B%5D=likes&expand%5B%5D=createdAt&expand%5B%5D=sha&expand%5B%5D=gated&expand%5B%5D=disabled'
                $url = if ($ask.EndsWith('/')) { "$using:base/api/models?author=$($ask.TrimEnd('/'))&limit=1000&sort=downloads&direction=-1&$want" } else { "$using:base/api/models/$ask`?$want" }
                $left = $null; $wait = 0
                for ($try = 1; $try -le 2; $try++) {
                    try {
                        $r = Invoke-WebRequest -Uri $url -TimeoutSec 40 -SkipHttpErrorCheck -Headers @{ 'User-Agent' = 'AI-Model-Downloader' }
                        if ("$($r.Headers['RateLimit'])" -match 'r=(\d+);t=(\d+)') { $left = [int]$Matches[1]; $wait = [int]$Matches[2] }
                        if ($r.StatusCode -eq 429) { return @{ Ask = $ask; Again = $true; Left = 0; Wait = [math]::Max(5, $wait) } }
                        if ($r.StatusCode -eq 200) { return @{ Ask = $ask; Rows = @(($r.Content | ConvertFrom-Json) | ForEach-Object { $_ }); Left = $left; Wait = $wait } }
                        if ($r.StatusCode -in 401, 403, 404, 410, 451) { return @{ Ask = $ask; Gone = -not $ask.EndsWith('/'); Left = $left; Wait = $wait } }
                    }
                    catch { Start-Sleep -Milliseconds (500 * $try) }
                }
                @{ Ask = $ask; Left = $left; Wait = $wait }
            })
        $sent += $batch.Count
        $left = 500; $wait = 0
        foreach ($a in $answers) {
            if ($a.Again) { $asks.Enqueue($a.Ask) }
            if ($a.Gone) { $gone.Add($a.Ask) }
            foreach ($j in @($a.Rows)) {
                if (-not $j) { continue }
                $id = if ($j.id) { "$($j.id)" } else { $a.Ask }
                $moved = ''
                if (-not $a.Ask.EndsWith('/') -and $id -ne $a.Ask) { $moved = $id; $id = $a.Ask }    # it has a new address, and the old one still leads there
                if (-not $wanted.Contains($id)) { continue }
                $script:RepoFacts[$id] = @{ Sha = "$($j.sha)"; Gated = [bool]$j.gated; Disabled = [bool]$j.disabled; Moved = $moved }
                $map[$id] = @([long]$j.downloads, [long]$j.downloadsAllTime, [long]$j.likes, $(if ($j.createdAt) { ([datetime]$j.createdAt).ToString('yyyy-MM-dd') } else { '' }))
                $null = $fresh.Add($id)
            }
            if ($null -ne $a.Left -and $a.Left -lt $left) { $left = $a.Left; $wait = $a.Wait }
        }
        # What a maker's list did not hold (only the 1,000 most downloaded are in it) is asked for one by one.
        if (-not $asks.Count -and -not $second) { $second = $true; foreach ($r in $repos) { if (-not $fresh.Contains($r) -and $r -match '/' -and @($repos | Where-Object { $_ -like "$(($r -split '/')[0])/*" }).Count -gt 1) { $asks.Enqueue($r) } } }
        $percent = [int][math]::Min(99, 100 * $fresh.Count / [math]::Max(1, $repos.Count))
        Write-Status "download counts $($fresh.Count) of $($repos.Count)  [P] stop" $percent
        if ($asks.Count -and $left -lt 150) {
            for ($s = [math]::Min(300, $wait + 1); $s -gt 0; $s--) {
                if (Test-Pause) { $stopped = $true; break }
                if ($s % 5 -eq 0) { Write-Status "download counts $($fresh.Count) of $($repos.Count), waiting $s s for Hugging Face  [P] stop" $percent }
                Start-Sleep -Seconds 1
            }
            if ($stopped) { break }
        }
    }
    Write-Host ''
    $script:RepoMissing = $gone.ToArray()
    if (-not $fresh.Count) { Write-Warning $(if ($stopped) { 'Stopped. Nothing changed.' } else { 'Could not read any download counts (no internet?).' }); return }
    Write-Safely $StatsPath ([ordered]@{ date = (Get-Date -Format 'yyyy-MM-dd'); hf = $map } | ConvertTo-Json -Depth 4 -Compress)
    $old = @($repos | Where-Object { -not $fresh.Contains($_) }).Count
    Write-Host "Download counts updated for $($fresh.Count) repositories$(if ($old) { "; $old kept their older number" })$(if ($stopped) { ' (stopped early)' })." -ForegroundColor Green
}

# One place that knows every way the list can be sorted (used by the menu and the window)
$SortKeys = [ordered]@{
    table   = @{ Label = 'Table order'; Desc = $false; Value = { param($m) $m.No } }
    no      = @{ Label = 'Number'; Desc = $false; Value = { param($m) $m.No } }
    name    = @{ Label = 'Name A-Z'; Desc = $false; Value = { param($m) $m.Name } }
    set     = @{ Label = 'Set (Core first)'; Desc = $false; Value = { param($m) @{ Core = 0; Extra = 1; Small = 2; Lic = 3 }["$($m.Set)"] } }
    gb      = @{ Label = 'Size (GB), smallest first'; Desc = $false; Value = { param($m) if ($m.GB -eq '-') { $null } else { [double]$m.GB } } }
    use     = @{ Label = 'Use'; Desc = $false; Value = { param($m) $m.Use } }
    license = @{ Label = 'Licence'; Desc = $false; Value = { param($m) $m.License } }
    dl30    = @{ Label = 'Downloads, last 30 days'; Desc = $true; Value = { param($m) if ($m.Dl30 -lt 0) { $null } else { $m.Dl30 } } }
    score   = @{ Label = 'Community score'; Desc = $true; Value = { param($m) Get-Score $m } }
    new     = @{ Label = 'Newest first'; Desc = $true; Value = { param($m) if ($m.Released) { $m.Released } else { $null } } }
    dlall   = @{ Label = 'Downloads, all time'; Desc = $true; Value = { param($m) if ($m.DlAll -lt 0) { $null } else { $m.DlAll } } }
}

# Hugging Face and GitHub have likes and stars but no reviews and no down-votes. This turns likes (or stars) and downloads
# into one percentage, on a scale where every ten times more counts as one step up. It says how well liked something is,
# not how good its answers are. $null = not enough known.
function Get-Score($m) {
    if ($m.Likes -lt 0) { return $null }
    $isRepo = $m.Source -match '^(gh|web):'
    $liked = [math]::Log10($m.Likes + 1) / $(if ($isRepo) { 4.7 } else { 3.7 })
    $used = if ($m.DlAll -gt 0) { [math]::Log10($m.DlAll + 1) / 7 } else { $liked }
    return [int][math]::Round(100 * [math]::Min(1.0, 0.6 * [math]::Min(1.0, $liked) + 0.4 * [math]::Min(1.0, $used)))
}
function Get-Thumb($Score) { if ($null -eq $Score) { '' } elseif ($Score -ge 60) { 'up' } elseif ($Score -ge 40) { 'middle' } else { 'down' } }
function Test-IsNew($m) { $m.Kind -eq 'model' -and $m.Released -and ([datetime]$m.Released) -gt (Get-Date).AddDays(-30) }

# Rows without a value for the chosen column always come last.
function Get-SortedModels($Rows, [string]$Key, [bool]$Reverse) {
    $ordered = @($Rows)    # table order
    if (-not $Key -or $Key -eq 'table' -or -not $SortKeys.Contains($Key)) {
        if ($Reverse) { [array]::Reverse($ordered) }
        return $ordered
    }
    if ($Key -eq 'no') { $ordered = @($ordered | Sort-Object -Property No) }
    $def = $SortKeys[$Key]
    $with = [System.Collections.Generic.List[object]]::new()
    $without = [System.Collections.Generic.List[object]]::new()
    foreach ($m in $ordered) {
        $v = & $def.Value $m
        if ($null -eq $v) { $without.Add($m) } else { $with.Add([pscustomobject]@{ M = $m; V = $v }) }
    }
    $descending = [bool]$def.Desc -ne $Reverse
    $sorted = @($with | Sort-Object -Property V -Descending:$descending -Stable | ForEach-Object { $_.M })
    return @($sorted) + @($without)
}

# ------------------------------------------------------------ small helpers ------------------------------------------------------------

function Format-Size([long]$Bytes) {
    if ($Bytes -ge 1e9) { return '{0:N1} GB' -f ($Bytes / 1e9) }
    if ($Bytes -ge 1e6) { return '{0:N0} MB' -f ($Bytes / 1e6) }
    return '{0:N0} KB' -f ($Bytes / 1e3)
}

function Get-SafeName([string]$Name) { return ($Name -replace '[^A-Za-z0-9.\-]+', '_').Trim('_', '.') }

function Assert-SafePath([string]$Path) {
    # Refused: ":" (hidden data streams on Windows), control characters (they could smuggle extra options into aria2),
    # and characters Windows does not allow in names.
    if (-not $Path -or [IO.Path]::IsPathRooted($Path) -or (($Path -split '[\\/]') -contains '..') -or (($Path -split '[\\/]') -contains '') -or $Path -match '[:<>"|?*\x00-\x1f]' -or
        $Path.Length -gt 400) {
        throw "Refusing unsafe file name: $Path"
    }
    foreach ($part in ($Path -split '[\\/]')) {
        # Windows quietly drops trailing dots and spaces, so "_download.json." would still reach the record file;
        # device names (CON, NUL, ...) are not files; "ABCDEF~1.EXT" is the old short form of a longer name.
        if ($part -match '[. ]$' -or $part -match '^\s' -or $part.Length -gt 200 -or
            $part -match '^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])(\..*)?$' -or $part -match '~\d') {
            throw "Refusing unsafe file name: $Path"
        }
    }
    if ($Path -match '^(_download\.(json|json\.tmp|lock)$|\.hfd([\\/]|$))') { throw "Refusing unsafe file name: $Path" }
}

function Test-AnyLike([string]$Text, [string[]]$Patterns) {
    foreach ($p in $Patterns) { if ($Text -like $p) { return $true } }
    return $false
}

function Expand-Numbers([string]$Text, [int]$Max) {
    $out = [System.Collections.Generic.List[int]]::new()
    foreach ($t in ($Text -split '[,\s]+' | Where-Object { $_ })) {
        if ($t -match '^(\d+)-(\d+)$') { $a = [int]$Matches[1]; $b = [int]$Matches[2] }
        elseif ($t -match '^\d+$') { $a = [int]$t; $b = $a }
        else { throw "Not a number or command: $t  (H = help)" }
        if ($a -lt 1 -or $b -gt $Max -or $b -lt $a) { throw "Out of range: $t  (1-$Max)" }
        foreach ($n in $a..$b) { if (-not $out.Contains($n)) { $out.Add($n) } }
    }
    return , $out
}

function Get-Length([string]$Path) {
    if (-not [IO.File]::Exists($Path)) { return 0L }
    try {
        $fs = [IO.FileStream]::new($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite,Delete')
        try { return $fs.Length } finally { $fs.Dispose() }
    }
    catch { return [IO.FileInfo]::new($Path).Length }
}

function Get-FreeBytes([string]$Path) {
    try {
        $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Path)))
        return $drive.AvailableFreeSpace
    }
    catch { return $null }   # network shares cannot be measured this way
}

# True when P or Space was pressed since the last call.
function Test-PauseKey {
    if (-not $script:CanReadKeys) { return $false }
    $hit = $false
    while ([Console]::KeyAvailable) {
        $k = [Console]::ReadKey($true)
        if ($k.Key -eq [ConsoleKey]::P -or $k.Key -eq [ConsoleKey]::Spacebar) { $hit = $true }
    }
    return $hit
}

function Write-Status([string]$Text, [int]$Percent = -1) {
    $width = 100
    try { if ([Console]::WindowWidth -gt 20) { $width = [Console]::WindowWidth - 1 } } catch { }
    if ($Text.Length -gt $width) { $Text = $Text.Substring(0, $width) }
    Write-Host -NoNewline ("`r" + $Text.PadRight($width))
}

# ------------------------------------------------------------ settings ------------------------------------------------------------

function Read-Config {
    if (-not (Test-Path -LiteralPath $ConfigPath)) { return $null }
    try { return Get-Content -LiteralPath $ConfigPath -Raw | ConvertFrom-Json } catch { return $null }
}

# Writes a small file so that a crash or power cut leaves either the old or the new version, never half of one.
function Write-Safely([string]$Path, [string]$Text) {
    $temp = "$Path.tmp"
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($Text)
    $fs = [IO.FileStream]::new($temp, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::None, 4096, [IO.FileOptions]::WriteThrough)
    try { $fs.Write($bytes, 0, $bytes.Length); $fs.Flush($true) } finally { $fs.Dispose() }
    for ($try = 1; ; $try++) {
        try { [IO.File]::Move($temp, $Path, $true); return }
        catch { if ($try -ge 5) { throw }; Start-Sleep -Milliseconds (100 * $try) }    # a virus scanner can hold the file for a moment
    }
}

function Save-Config {
    Write-Safely $ConfigPath (@{ Root = $(if ($script:LostRoot) { $script:LostRoot } else { $script:Root }); Queue = @($script:Queue); Theme = $script:Theme; Scale = $script:Scale
            Downloader = $script:Downloader; Limit = $script:LimitMBps; Connections = $script:Connections; MaxActive = $script:MaxActive; RefreshHours = $script:RefreshHours; Archive = $script:Archive
            Temp = $script:Temp; OldTemps = @($script:OldTemps); AskFolders = $script:AskFolders
            RemoteOn = $script:RemoteOn; RemoteServe = $script:RemoteServe
            Timetable = $script:Timetable; Opt = $script:Opt; Scenario = "$($script:Scenario)"; Places = @($script:Places | Select-Object path, role, label, id)
            Proxy = ($script:Proxy -replace '//[^@/]+@', '//'); ProxyLogin = [bool]($script:Proxy -match '//[^@/]+@' -or ($script:Proxy -and $script:ProxyLogin)) } | ConvertTo-Json -Depth 6)
}

# ---- proxy
# Everything this program fetches goes through the proxy: its own look-ups as well as curl, aria2 and hfdownloader.
# There is no way back to a direct connection by itself: when the proxy is down, downloads wait.
$NormalProxy = [System.Net.Http.HttpClient]::DefaultProxy
function Set-Proxy([string]$Text) {
    $address = "$Text".Trim()
    if (-not $address -or $address -in 'off', 'none') {
        $script:Proxy = ''; $script:ProxyLogin = $false
        [System.Net.Http.HttpClient]::DefaultProxy = $NormalProxy
        return $true
    }
    if ($address -notmatch '^\w+://') { $address = "http://$address" }
    if ($address -notmatch '^(http|https|socks5)://([^\s@/:"\\]+(:[^\s@/"\\]*)?@)?([\w.-]+|\[[0-9a-fA-F:]+\]):(\d{1,5})/?$' -or [int]$Matches[5] -gt 65535) { return $false }
    $address = $address.TrimEnd('/')
    $uri = [uri]$address
    $proxy = [System.Net.WebProxy]::new([uri]"$($uri.Scheme)://$($uri.Authority)")
    if ($uri.UserInfo) {
        $user, $password = $uri.UserInfo -split ':', 2
        $proxy.Credentials = [System.Net.NetworkCredential]::new([uri]::UnescapeDataString($user), [uri]::UnescapeDataString("$password"))
        $script:ProxyLogin = $true
    }
    $script:Proxy = $address
    [System.Net.Http.HttpClient]::DefaultProxy = $proxy
    return $true
}
function Test-ProxyReady { -not ($script:Proxy -and $script:ProxyLogin -and $script:Proxy -notmatch '@') }

# Shows which address web sites see.
function Test-Proxy {
    Write-Host $(if ($script:Proxy) { "Proxy: $($script:Proxy -replace '//[^@/]+@', '//')" } else { 'No proxy is set.' })
    if (-not (Test-ProxyReady)) { Write-Warning 'This proxy needs its user name and password again. Enter it once more.'; return }
    try {
        $answer = (Invoke-WebRequest -Uri 'https://www.cloudflare.com/cdn-cgi/trace' -TimeoutSec 20).Content
        $ip = if ($answer -match '(?m)^ip=(\S+)') { $Matches[1] } else { 'unknown' }
        $place = if ($answer -match '(?m)^loc=(\S+)') { $Matches[1] } else { 'unknown' }
        Write-Host "Web sites now see the address $ip, country $place." -ForegroundColor Green
    }
    catch { Write-Warning "$(if ($script:Proxy) { 'The proxy does not answer' } else { 'No connection' }): $($_.Exception.Message)" }
}

# Settings shared by the window, the web page, the menu and the background workers.
function Use-Config($Config) {
    if (-not $Config) { return }
    if ($Config.Theme) { $script:Theme = $Config.Theme }
    if ($Config.Opt) { foreach ($o in $Config.Opt.PSObject.Properties) { $null = Set-Opt $o.Name $o.Value } }
    $script:Scenario = "$($Config.Scenario)"
    $script:RemoteOn = [bool]$Config.RemoteOn; if (($Config.RemoteServe -as [int]) -in 1..65535) { $script:RemoteServe = [int]$Config.RemoteServe }
    if ($Config.Timetable) { try { $script:Timetable = ConvertTo-Timetable $Config.Timetable } catch { Write-Verbose 'Timetable not readable.' } }
    $script:Temp = "$($Config.Temp)"
    $script:OldTemps = @($Config.OldTemps | Where-Object { $_ } | ForEach-Object { "$_" })
    if ($null -ne $Config.AskFolders) { $script:AskFolders = [bool]$Config.AskFolders }
    $script:Places = @(foreach ($p in $Config.Places) { if ("$($p.role)" -in 'more', 'copy' -and "$($p.id)" -match '^[0-9a-f]{32}$' -and "$($p.path)") { [pscustomobject]@{ path = "$($p.path)"; role = "$($p.role)"; label = "$($p.label)"; id = "$($p.id)"; online = $false } } })
    Find-Places
    if ($Config.Scale -as [double]) { $script:Scale = [math]::Min(1.5, [math]::Max(0.8, [double]$Config.Scale)) }
    if ($Config.Downloader -in 'hfd', 'aria2', 'curl') { $script:Downloader = $Config.Downloader }
    if ($null -ne $Config.Limit -and ($Config.Limit -as [double]) -ge 0) { $script:LimitMBps = [math]::Min(1000.0, [double]$Config.Limit) }
    if (($Config.Connections -as [int]) -in 4, 8, 16) { $script:Connections = [int]$Config.Connections }
    if ($Config.Archive -in 'off', 'smart', 'always') { $script:Archive = $Config.Archive }
    if ($null -ne $Config.RefreshHours -and ($Config.RefreshHours -as [int]) -in 0, 6, 12, 24) { $script:RefreshHours = [int]$Config.RefreshHours }
    if ($Config.Proxy) { $script:ProxyLogin = [bool]$Config.ProxyLogin; $null = Set-Proxy $Config.Proxy }
    if (($Config.MaxActive -as [int]) -in 1..4) { $script:MaxActive = [int]$Config.MaxActive }
}

function Select-Root([string]$Current) {
    $default = if ($Current) { $Current } else { Join-Path $HOME 'AI-Models' }
    $hint = if ($IsWindows) { ', B = browse' } else { '' }
    $answer = "$(Read-Host "Download folder [Enter = $default$hint]")".Trim().Trim('"')
    if ($IsWindows -and $answer -eq 'b') {
        $answer = ''
        try {
            Add-Type -AssemblyName System.Windows.Forms
            $dialog = [System.Windows.Forms.FolderBrowserDialog]::new()
            if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $answer = $dialog.SelectedPath }
        }
        catch { Write-Warning "No folder picker here: $($_.Exception.Message)" }
    }
    if (-not $answer) { $answer = $default }
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($answer)
    $null = [IO.Directory]::CreateDirectory($full)
    return $full
}

function Set-Token {
    $secure = Read-Host 'Paste your Hugging Face token (hidden, never saved; Enter = none)' -AsSecureString
    $script:Token = if ($secure -and $secure.Length) { ConvertFrom-SecureString -SecureString $secure -AsPlainText } else { $env:HF_TOKEN }
}

# ------------------------------------------------------------ download records ------------------------------------------------------------

function Read-Manifest([string]$Folder) {
    $path = Join-Path $Folder $ManifestName
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    try { return Get-Content -LiteralPath $path -Raw | ConvertFrom-Json }
    catch { Write-Warning "Unreadable record, ignoring: $path"; return $null }
}

function Save-Manifest([string]$Folder, $Manifest) {
    $Manifest.updated = (Get-Date).ToString('yyyy-MM-dd HH:mm')
    $path = Join-Path $Folder $ManifestName
    Write-Safely $path ($Manifest | ConvertTo-Json -Depth 6)
}

# The size as the folder knows it. Get-Length opens the file, and then a virus scanner can read all of it first: seconds for each
# installer, minutes for a whole archive. Opening is only needed while something is still writing to it.
function Get-ListedLength([string]$Path) { $i = [IO.FileInfo]::new($Path); if ($i.Exists) { $i.Length } else { 0L } }
function Get-Downloads {
    $seen = @{}
    foreach ($dir in @(foreach ($r in @(Get-Roots) + @(Get-Temps)) { Get-ItemDirs $r })) {
        $man = Read-Manifest $dir
        if (-not $man -or $seen["$($man.name)"]) { continue }
        $seen["$($man.name)"] = $true
        $have = 0L
        $total = 0L
        if ($man.archive) {
            [pscustomobject]@{ Name = $man.name; Status = $man.status; Have = (Get-ListedLength (Join-Path $dir "$($man.archive)")); Folder = $dir; Packed = $true
                Total = [long]($man.files | Measure-Object -Property size -Sum).Sum }
            continue
        }
        foreach ($file in $man.files) {
            try { Assert-SafePath "$($file.path)" } catch { continue }
            $total += [long]$file.size
            $dest = Join-Path $dir $file.path
            if ($file.done) { $have += Get-ListedLength $dest } elseif ($man.status -eq 'downloading') { $have += Get-Length "$dest.partial" } else { $have += Get-ListedLength "$dest.partial" }
        }
        # aria2 and hfdownloader keep pieces, so the number noted at the pause is the true one.
        if ($man.status -ne 'complete' -and [long]$man.downloaded -gt 0) { $have = [long]$man.downloaded }
        [pscustomobject]@{ Name = $man.name; Status = $(if ($man.status -eq 'complete' -and (Test-InTemp $dir)) { 'moving' } else { $man.status }); Have = $have; Total = $total; Folder = $dir; Packed = $false }
    }
}

# ------------------------------------------------------------ what to download ------------------------------------------------------------

# Chooses what to fetch from a model repository. For GGUF repositories: one medium-size (about 4-bit) version with all its
# parts, plus the picture-reading file when there is one. Helper files (draft models, lookup tables) are never taken for the
# model itself. Returns @{ Files; Size; Tag }, or $null when the repository holds no complete model.
$HelperFile = '(?i)(^|/)(mtp|dspark|dflash|draft|eagle\d?)[-_.]|mmproj|(^|[-_./])(ngram|ple|engram)[-_./]|imatrix\.gguf$|head-pilot|(^|[-_./])patch[-_./]'
$QuantOrder = 'Q4_K_M', 'Q4_K_XL', 'Q4_K_S', 'Q4_K', 'IQ4_XS', 'IQ4_S', 'Q4_0', 'Q5_K_M', 'Q5_K_S', 'IQ3_S', 'IQ3_XXS', 'Q3_K_M', 'Q3_K_XL', 'Q3_K', 'Q6_K', 'Q8_0', 'IQ2_S', 'IQ2_XS', 'Q2_K_XL', 'Q2_K', 'IQ2_XXS', 'Q8', 'BF16', 'F16'
function Select-ModelFiles($Files) {
    $all = @($Files | Where-Object { $_.path -and $_.path -ne '.gitattributes' })
    $gguf = @($all | Where-Object { $_.path -like '*.gguf' -and $_.path -notmatch '[|;\[\]*?]' })
    $weights = @($all | Where-Object { $_.path -like '*.safetensors' })
    $ggufSize = [long]($gguf | Measure-Object -Property size -Sum).Sum
    $weightSize = [long]($weights | Measure-Object -Property size -Sum).Sum
    if ($ggufSize -gt $weightSize) {
        $main = @($gguf | Where-Object { $_.path -notmatch $HelperFile })
        foreach ($tag in $QuantOrder) {
            $groups = @($main | Where-Object { $_.path -match "(?i)(^|[-_./])$tag($|[-_./])" } |
                    Group-Object { $_.path -replace '-\d{5}-of-\d{5}(?=\.gguf$)', '' } | Sort-Object { $_.Name.Length }, Name)
            foreach ($group in $groups) {
                $parts = @($group.Group)
                $size = [long]($parts | Measure-Object -Property size -Sum).Sum
                $patterns = @()
                if ($parts[0].path -match '-\d{5}-of-(\d{5})\.gguf$') {
                    $need = [int]$Matches[1]
                    $patterns += $parts[0].path -replace '-\d{5}-of-\d{5}\.gguf$', '-0*-of-*.gguf'
                    if ($parts.Count -lt $need) {
                        # The missing part can be a lookup table that all versions share, kept elsewhere in the same repository.
                        $table = $gguf | Where-Object { $_.path -match '(?i)(^|[-_./])(ngram|ple|engram)[-_./]' } |
                            Sort-Object { $_.path -notmatch 'Q8_0' }, size | Select-Object -First 1
                        if (-not $table -or $parts.Count -ne $need - 1) { continue }
                        $patterns += $table.path
                        $size += [long]$table.size
                    }
                }
                else { $patterns += $parts[0].path }
                $eye = $gguf | Where-Object { $_.path -match '(?i)mmproj' } | Sort-Object { $_.path -notmatch '(?i)f16' }, { $_.path.Length } | Select-Object -First 1
                if ($eye) { $patterns += $eye.path; $size += [long]$eye.size }
                return @{ Files = $patterns -join ';'; Size = $size; Tag = $tag }
            }
        }
        # No known version name: only safe to choose when there is just one model file in there.
        if ($main.Count -eq 1 -and $main[0].path -notmatch '-of-\d{5}') { return @{ Files = $main[0].path; Size = [long]$main[0].size; Tag = '' } }
        return $null
    }
    # Original weights: leave out second copies of the same weights in older formats.
    $folders = @($weights | ForEach-Object { [IO.Path]::GetDirectoryName($_.path) } | Select-Object -Unique)
    $skip = @()
    if ($weights.Count) {
        foreach ($ext in '.bin', '.pth', '.pt', '.h5', '.msgpack', '.ot', '.onnx', '.gguf') {
            $copies = @($all | Where-Object { $_.path.EndsWith($ext) })
            if ($copies.Count -and -not @($copies | Where-Object { $folders -notcontains [IO.Path]::GetDirectoryName($_.path) }).Count) { $skip += "*$ext" }
        }
        foreach ($dir in 'onnx/', 'openvino/', 'original/') { if ($folders -contains '' -and @($all | Where-Object { $_.path.StartsWith($dir) }).Count) { $skip += "$dir*" } }
    }
    $size = [long]($all | Where-Object { $p = $_.path; -not @($skip | Where-Object { $p -like $_ }).Count } | Measure-Object -Property size -Sum).Sum
    if ($size -le 0) { return $null }
    return @{ Files = ($skip | ForEach-Object { "!$_" }) -join ';'; Size = $size; Tag = '' }
}

function Invoke-Hf([string]$Url) {
    $headers = @{}
    if ($script:Token -and $Url.StartsWith("$HF/")) { $headers['Authorization'] = "Bearer $($script:Token)" }
    Invoke-WebRequest -Uri $Url -Headers $headers -MaximumRetryCount 3 -RetryIntervalSec 3 -TimeoutSec 60
}

function Get-HfTree([string]$Repo, [string]$Revision, [string]$Type = 'models') {
    $url = "$HF/api/$Type/$Repo/tree/${Revision}?recursive=true"
    while ($url) {
        $response = Invoke-Hf $url
        foreach ($e in ($response.Content | ConvertFrom-Json)) { if ($e.type -eq 'file') { $e } }
        $url = $null
        if ("$($response.Headers['Link'])" -match '<([^>]+)>;\s*rel="next"' -and $Matches[1].StartsWith("$HF/")) { $url = $Matches[1] }
    }
}

function Get-HfPlan($Model) {
    $repo = $Model.Source -replace '^data:', ''
    $type = if ($Model.Source.StartsWith('data:')) { 'datasets' } else { 'models' }
    $place = if ($type -eq 'datasets') { "$HF/datasets/$repo" } else { "$HF/$repo" }
    # Pin to the current revision so a resumed download never mixes old and new files.
    $info = (Invoke-Hf "$HF/api/$type/$repo").Content | ConvertFrom-Json -AsHashtable
    $rev = if ($info['sha']) { $info['sha'] } else { 'main' }

    $entries = @(if ($type -eq 'datasets') { Get-HfTree $repo $rev $type } else { Get-HfTree $repo $rev })

    $include = @()
    $exclude = @()
    foreach ($p in ($Model.Files -split ';')) {
        $p = $p.Trim()
        if (-not $p) { continue }
        if ($p.StartsWith('!')) { $exclude += $p.Substring(1) } else { $include += $p }
    }
    $filePaths = @($entries | Where-Object { $_.type -eq 'file' } | ForEach-Object { $_.path })
    foreach ($p in $include) {
        if (-not @($filePaths | Where-Object { $_ -like $p }).Count) {
            Write-Warning "Nothing matches '$p' in $repo. The repo layout may have changed; check $HF/$repo"
        }
    }

    # Windows cannot keep two files whose names differ only in capitals. The one written exactly as in the list wins, else the first.
    $twins = @{}
    foreach ($p in $filePaths) { if (-not $twins[$p] -or ($include -ccontains $p)) { $twins[$p] = $p } }
    foreach ($e in $entries) {
        if ($e.type -ne 'file') { continue }
        $path = [string]$e.path
        if ($path -eq '.gitattributes' -or $twins[$path] -cne $path) { continue }
        # Keep the readme and licence with every model.
        $take = ($include.Count -eq 0) -or ($path -match '^(README\.md|LICENSE[^/]*|NOTICE[^/]*)$') -or (Test-AnyLike $path $include)
        if (-not $take -or (Test-AnyLike $path $exclude)) { continue }
        Assert-SafePath $path
        $encoded = ($path.Split('/') | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
        [pscustomobject]@{
            path = $path
            size = [long]$e.size
            sha256 = $(if ($e.lfs) { "$($e.lfs.oid)" } else { '' })
            url = "$place/resolve/$rev/$encoded"
            done = $false
            rev = $rev
        }
    }
}

function Get-GitHubFromPage([string]$Repo, [string]$Tag) {
    if ($Tag) { $tag = $Tag } else {
    $latest = Invoke-WebRequest -Uri "https://github.com/$Repo/releases/latest" -TimeoutSec 60
    if ("$($latest.BaseResponse.RequestMessage.RequestUri)" -notmatch '/releases/tag/(.+)$') { return }
    $tag = $Matches[1] }
    $page = (Invoke-WebRequest -Uri "https://github.com/$Repo/releases/expanded_assets/$tag" -TimeoutSec 60).Content
    $assets = foreach ($m in [regex]::Matches($page, '(?s)href="(/[^"]+/releases/download/[^"]+/([^"/]+))".*?(?=href="/|$)')) {
        [pscustomobject]@{ name = [uri]::UnescapeDataString($m.Groups[2].Value); size = [long]0; digest = $(if ($m.Value -match 'sha256:[0-9a-f]{64}') { $Matches[0] } else { '' }); browser_download_url = "https://github.com$($m.Groups[1].Value)" }
    }
    [pscustomobject]@{ tag_name = [uri]::UnescapeDataString($tag); prerelease = $false; assets = @($assets) }
}

# Names of the release files that suit a normal 64-bit Windows PC: an installer when there is one, otherwise a zip.
function Select-WindowsFile($Assets) {
    $good = @($Assets | Where-Object {
            $_.name -match '(?i)\.(exe|msi|zip|7z)$' -and
            $_.name -match '(?i)(^|[-_.])(win|windows|win64|win32|setup|installer)|windows|\.(exe|msi)$' -and
            $_.name -notmatch '(?i)arm|aarch|darwin|mac|linux|android|ios|32bit|win32|i[36]86|[-_.]x86[-_.](?!64)|symbol|pdb|debug|patch|remote-server|web-setup|sbom|bench|jangq'
        })
    if (-not $good.Count) { return }
    $nvidia = "$($script:Hw.name)" -match '(?i)nvidia|geforce|rtx|gtx|quadro'
    $score = {
        $n = $_.name
        $s = 0
        if ($n -match '(?i)setup|install') { $s += 40 } elseif ($n -match '(?i)\.msi$') { $s += 35 } elseif ($n -match '(?i)\.exe$') { $s += 30 } elseif ($n -match '(?i)\.zip$') { $s += 10 }
        if ($n -match '(?i)vulkan') { $s += $(if ($nvidia) { 3 } else { 8 }) }
        if ($n -match '(?i)cuda') { $s += $(if ($nvidia) { 8 } else { -8 }) }
        if ($n -match '(?i)rocm|hip|sycl|opencl|openvino|directml|_amd|avx512|nocuda|oldpc|portable|qt6|cudart|cli|winml|server|cpu') { $s -= 6 }
        $s
    }
    $ranked = @($good | Sort-Object -Property @{ Expression = $score; Descending = $true }, @{ Expression = { $_.name.Length } })
    $ranked[0].name
    # llama.cpp keeps the NVIDIA libraries in a second file with the same version number.
    if ($ranked[0].name -match '(?i)cuda-([\d.]+)-x64') { $version = [regex]::Escape($Matches[1]); $good | Where-Object { $_.name -match "^cudart.*cuda-$version-x64" } | Select-Object -First 1 | ForEach-Object { $_.name } }
}

# The release to offer: the newest finished one with a file for Windows, if there is one.
function Get-GitHubRelease([string]$Repo) {
    $headers = @{ 'User-Agent' = 'ai-model-downloader'; 'Accept' = 'application/vnd.github+json' }
    try { $releases = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases?per_page=20" -Headers $headers }
    catch {
        if ([int]$_.Exception.Response.StatusCode -notin 403, 429) { throw }
        $releases = @(Get-GitHubFromPage $Repo)    # GitHub's data service allows 60 questions an hour; its web pages allow more
    }
    # Newest finished release with a Windows file; some projects (llama.cpp) only put those in their nightly builds.
    $release = $releases | Where-Object { -not $_.prerelease -and @(Select-WindowsFile $_.assets).Count } | Select-Object -First 1
    if (-not $release) { $release = $releases | Where-Object { @(Select-WindowsFile $_.assets).Count } | Select-Object -First 1 }
    if (-not $release) { $release = $releases | Where-Object { -not $_.prerelease -and $_.assets.Count -gt 0 } | Select-Object -First 1 }
    if (-not $release) { $release = $releases | Where-Object { -not $_.prerelease } | Select-Object -First 1 }
    $release
}

# Files: what was chosen beforehand (names, or @source), for a project that was added by its link.
function Get-GitHubPlan([string]$Repo, [string]$Files = '') {
    $release = Get-GitHubRelease $Repo
    $items = [System.Collections.Generic.List[object]]::new()
    $tag = 'latest'
    $ref = 'HEAD'
    if ($release) {
        $tag = $release.tag_name
        $ref = "refs/tags/$tag"
        Write-Host "Latest release: $tag"
        foreach ($a in $release.assets) {
            Assert-SafePath $a.name
            $items.Add([pscustomobject]@{
                path = $a.name; size = [long]$a.size; sha256 = ("$($a.digest)" -replace '^sha256:', '')
                url = $a.browser_download_url; done = $false
            })
        }
    }
    $wish = @($Files -split ';' | Where-Object { $_ })
    if ($wish.Count -and -not @($wish | Where-Object { $w = $_; $w -ne '@source' -and -not @($items | Where-Object { $_.path -like $w }).Count }).Count) {
        foreach ($i in $items) { if (Test-AnyLike $i.path $wish) { $i } }
        if ($wish -contains '@source') { Get-GitHubSource $Repo $tag $ref }
        return
    }
    if ($wish.Count) { Write-Host 'There is a newer release, and its files have other names. Choose again.' }
    for ($i = 0; $i -lt $items.Count; $i++) {
        Write-Host ('{0,4}  {1,10}  {2}' -f ($i + 1), (Format-Size $items[$i].size), $items[$i].path)
    }
    $script:AskChoices = @(for ($i = 0; $i -lt $items.Count; $i++) { @{ v = "$($i + 1)"; t = $items[$i].path; s = $items[$i].size } }) + @{ v = 'S'; t = 'Source code (zip)'; s = 0L }
    Write-Host '   S  source code (zip)'
    # The best guess for this PC. In the window it is filled in already, and it is used when nobody answers.
    $best = @(Select-WindowsFile $release.assets)
    $script:AskDefault = if ($best.Count) { (@(for ($i = 0; $i -lt $items.Count; $i++) { if ($best -contains $items[$i].path) { $i + 1 } }) -join ',') } else { 'S' }
    $answer = "$(Read-Host "Which files? e.g. 1,3-4,S  (suggested for this PC: $($script:AskDefault). Empty = cancel)")".Trim()
    if (-not $answer) { return }

    $wantSource = $false
    $numbers = @()
    foreach ($t in ($answer -split '[,\s]+' | Where-Object { $_ })) {
        if ($t -eq 's') { $wantSource = $true } else { $numbers += $t }
    }
    if ($numbers.Count) {
        foreach ($n in (Expand-Numbers ($numbers -join ',') $items.Count)) { $items[$n - 1] }
    }
    if ($wantSource) { Get-GitHubSource $Repo $tag $ref }
}
function Get-GitHubSource([string]$Repo, [string]$Tag, [string]$Ref) {
    $zip = "$($Repo.Split('/')[1])-$Tag-source.zip" -replace '[^A-Za-z0-9.\-_]+', '_'
    [pscustomobject]@{ path = $zip; size = [long]0; sha256 = ''; url = "https://github.com/$Repo/archive/$Ref.zip"; done = $false }
}

function Get-WebPlan([string]$Page) {
    Write-Host "Official page: $Page"
    try { Open-Page $Page } catch { Write-Verbose 'No browser.' }
    $script:AskLink = $Page
    $link = "$(Read-Host 'Copy the direct download link from that page and paste it here (Enter = cancel)')".Trim()
    if (-not $link) { return }
    if ($link -notmatch '^https://\S+$') { throw 'Only https:// links without spaces are accepted.' }
    $name = [uri]::UnescapeDataString(([uri]$link).Segments[-1]).Trim('/') -replace '[^A-Za-z0-9.\-_]+', '_'
    if ($name -notmatch '\.') { $name = "$(Read-Host 'File name to save it as')".Trim() }
    Assert-SafePath $name
    [pscustomobject]@{ path = $name; size = [long]0; sha256 = ''; url = $link; done = $false }
}

# Size and version mark of a file on a web server. The mark changes when the file does.
# Some servers leave the size out when they are free to compress the answer, so ask for the plain file. Uses the proxy that is set.
function Get-PlainHead([string]$Url) {
    $client = [System.Net.Http.HttpClient]::new([System.Net.Http.SocketsHttpHandler]::new())
    try {
        $client.Timeout = [TimeSpan]::FromSeconds(30)
        $ask = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Head, $Url)
        $null = $ask.Headers.TryAddWithoutValidation('User-Agent', 'Mozilla/5.0 ai-model-downloader')
        $answer = $client.SendAsync($ask).GetAwaiter().GetResult()
        if (-not $answer.IsSuccessStatusCode) { return }
        $keep = "$(if ($answer.Headers.Contains('x-amz-server-side-encryption')) { $answer.Headers.GetValues('x-amz-server-side-encryption') })"
        @{ Size = [long]($answer.Content.Headers.ContentLength ?? 0); Tag = "$($answer.Headers.ETag)"; Keep = $keep }
    }
    catch { return }
    finally { $client.Dispose() }
}

function Get-WebFile([string]$Url, [string]$Name) {
    $r = Invoke-WebRequest -Uri $Url -Method Head -MaximumRetryCount 3 -RetryIntervalSec 3 -TimeoutSec 60 -UserAgent 'Mozilla/5.0 ai-model-downloader'
    $length = "$(@($r.Headers['Content-Length'])[0])"
    if ($length -notmatch '^[1-9]\d*$') { $length = "$((Get-PlainHead $Url).Size)" }
    [pscustomobject]@{
        path = $Name; size = $(if ($length -match '^\d+$') { [long]$length } else { [long]0 }); sha256 = ''; url = $Url; done = $false
        rev = "$(@($r.Headers['Last-Modified'])[0])"
    }
}

# file: one direct link, for example a chart archive that is replaced every week
function Get-FilePlan([string]$Url) {
    if ($Url -notmatch '^https://\S+$') { throw 'Only https:// links are accepted.' }
    $name = [uri]::UnescapeDataString(([uri]$Url).Segments[-1]) -replace '[^A-Za-z0-9.\-_]+', '_'
    Assert-SafePath $name
    Get-WebFile $Url $name
}

# zim: Kiwix puts a date in every file name, so look up the newest one. "wikipedia/wikipedia_en_all_maxi" -> ..._2026-08.zim
function Get-ZimPlan([string]$Spec) {
    $folder, $prefix = $Spec -split '/', 2
    $base = "https://download.kiwix.org/zim/$folder/"
    $page = (Invoke-WebRequest -Uri $base -MaximumRetryCount 3 -RetryIntervalSec 3 -TimeoutSec 60).Content
    $name = [regex]::Matches($page, 'href="(' + [regex]::Escape($prefix) + '_\d{4}-\d{2}[a-z]?\.zim)"') | ForEach-Object { $_.Groups[1].Value } | Sort-Object | Select-Object -Last 1
    if (-not $name) { throw "Kiwix no longer has a pack called $prefix. See $base" }
    $file = Get-WebFile "$base$name" $name
    try {
        $sum = (Invoke-WebRequest -Uri "$base$name.sha256" -MaximumRetryCount 2 -RetryIntervalSec 2 -TimeoutSec 30).Content
        if ($sum -is [byte[]]) { $sum = [Text.Encoding]::ASCII.GetString($sum) }
        if ("$sum" -match '^([0-9a-f]{64})\b') { $file.sha256 = $Matches[1] }
    }
    catch { Write-Warning "No checksum for $name; it will be checked by size only." }
    $file
}

# dir: a folder on a web server, for example the current Linux images. Takes the newest file that matches.
function Get-DirPlan([string]$Url, [string]$Pattern) {
    if ($Url -notmatch '^https://\S+/$') { throw 'Only https:// folders are accepted.' }
    $page = (Invoke-WebRequest -Uri $Url -MaximumRetryCount 3 -RetryIntervalSec 3 -TimeoutSec 60).Content
    $want = @($Pattern -split ';' | Where-Object { $_ -and -not $_.StartsWith('!') }); $not = @($Pattern -split ';' | Where-Object { $_.StartsWith('!') } | ForEach-Object { $_.Substring(1) })
    $hits = foreach ($m in [regex]::Matches($page, 'href="([^"]+)"')) {
        $link, $mark = [System.Net.WebUtility]::HtmlDecode($m.Groups[1].Value) -split '#', 2
        $name = [uri]::UnescapeDataString(($link -split '/')[-1])
        if ((Test-AnyLike $name $want) -and -not (Test-AnyLike $name $not)) { [pscustomobject]@{ Name = $name; Url = [uri]::new([uri]$Url, $link).AbsoluteUri; Sum = $(if ("$mark" -match 'sha256=([0-9a-f]{64})') { $Matches[1] } else { '' }); Order = [regex]::Replace($name, '\d+', { param($d) $d.Value.PadLeft(12, '0') }) } }
    }
    $best = $hits | Sort-Object Order | Select-Object -Last 1
    if (-not $best) { throw "Nothing matches '$Pattern' any more. See $Url" }
    if (-not $best.Url.StartsWith('https://')) { throw 'Only https:// links are accepted.' }
    $file = Get-WebFile $best.Url ($best.Name -replace '[^A-Za-z0-9.\-_+]+', '_')
    $file.sha256 = $best.Sum
    foreach ($list in 'SHA256SUMS', 'sha256sums.txt', "$($best.Name).sha256") {
        if ($file.sha256) { break }
        try {
            $text = (Invoke-WebRequest -Uri "$Url$list" -TimeoutSec 30).Content
            if ($text -is [byte[]]) { $text = [Text.Encoding]::ASCII.GetString($text) }
            if ("$text" -match "(?m)^([0-9a-f]{64})\s+\*?(\./)?$([regex]::Escape($best.Name))\s*$") { $file.sha256 = $Matches[1] }
        }
        catch { Write-Verbose "No $list there." }
    }
    if (-not $file.sha256) { Write-Warning "No checksum for $($best.Name); it will be checked by size only." }
    Assert-SafePath $file.path
    $file
}

# osx: OpenStax textbooks. The list comes from OpenStax, so new books appear by themselves.
function Get-OpenStaxPlan {
    $all = Invoke-RestMethod -Uri 'https://openstax.org/apps/cms/api/v2/pages/?type=books.Book&fields=title,high_resolution_pdf_url,book_state&limit=250' -TimeoutSec 60
    $books = @($all.items | Where-Object { $_.book_state -eq 'live' -and "$($_.high_resolution_pdf_url)".StartsWith('https://') } | Sort-Object title)
    if (-not $books.Count) { throw 'OpenStax did not return a book list.' }
    for ($i = 0; $i -lt $books.Count; $i++) { Write-Host ('{0,4}  {1}' -f ($i + 1), $books[$i].title) }
    $script:AskDefault = "1-$($books.Count)"
    $script:AskChoices = @(for ($i = 0; $i -lt $books.Count; $i++) { @{ v = "$($i + 1)"; t = "$($books[$i].title)"; s = 0L } })
    $answer = "$(Read-Host "Which books? e.g. 1,5-9  (1-$($books.Count) = all of them. Empty = cancel)")".Trim()
    if (-not $answer) { return }
    foreach ($n in (Expand-Numbers $answer $books.Count)) {
        $name = (($books[$n - 1].title -replace '[^\p{L}\p{Nd}.\-]+', '_').Trim('_', '.')) + '.pdf'
        Assert-SafePath $name
        try { Get-WebFile $books[$n - 1].high_resolution_pdf_url $name } catch { Write-Warning "$($books[$n - 1].title): $($_.Exception.Message)" }
    }
}

# The files for one list entry, whatever kind of source it has.
function Get-Plan($Model) {
    $kind, $rest = $Model.Source -split ':', 2
    switch ($(if ($Model.Source -match $NotHf) { $kind } else { 'hf' })) {
        'gh' { Get-GitHubPlan $rest $Model.Files }
        'web' { Get-WebPlan $rest }
        'zim' { Get-ZimPlan $rest }
        'file' { Get-FilePlan $rest }
        'dir' { Get-DirPlan $rest $Model.Files }
        'osx' { Get-OpenStaxPlan }
        default { Get-HfPlan $Model }
    }
}

# The web page of a list entry
function Get-Link($m) {
    switch -Regex ($m.Source) {
        '^gh:' { return $m.Source -replace '^gh:', 'https://github.com/' }
        '^(web|dir):' { return $m.Source.Substring(4) }
        '^file:.*noaa\.gov/publications' { return 'https://nauticalcharts.noaa.gov/publications/coast-pilot/index.html' }
        '^file:.*noaa\.gov' { return 'https://charts.noaa.gov/ENCs/ENCs.shtml' }
        '^file:.*geofabrik' { return 'https://download.geofabrik.de/' }
        '^file:' { return $m.Source.Substring(5) }
        '^zim:' { return "https://download.kiwix.org/zim/$(($m.Source.Substring(4) -split '/')[0])/" }
        '^osx:' { return 'https://openstax.org/subjects' }
        '^data:' { return "$HF/datasets/$($m.Source.Substring(5))" }
    }
    return "$HF/$($m.Source)"
}

# ------------------------------------------------------------ pause ------------------------------------------------------------
# One pause signal for everything. Once P / Space (or the Pause button) is seen it stays set until the next
# download or check starts, so no step can miss it - including very small files and the gaps between files.
$script:PauseHit = $false
$script:StopAt = $null

# Is the internet there? Any answer from a web server counts, even an error page.
function Test-Online {
    foreach ($url in "$HF/robots.txt", 'https://github.com/robots.txt') {
        try { $null = Invoke-WebRequest -Uri $url -Method Head -TimeoutSec 10 -SkipHttpErrorCheck; return $true } catch { Write-Verbose "No answer from $url" }
    }
    return $false
}

# Called when a download keeps failing. 'online' = the internet works, so something else is wrong.
# Otherwise it waits, for as long as it takes, and returns 'back' or 'paused'.
function Wait-Online {
    if (Test-Online) { return 'online' }
    Write-Warning 'No internet connection. Waiting for it to come back; nothing is lost.'
    while ($true) {
        Write-Status 'Waiting for the internet connection...'
        if (Wait-OrPause 15) { return 'paused' }
        if (Test-Online) { Write-Host 'The connection is back. Carrying on.'; return 'back' }
    }
}

# Hooks for the download manager. The window and the web page replace them; in the text menu they do nothing.
function Publish-Progress([long]$Done, [long]$Total, [double]$Rate) { }
function Publish-File([string]$Path, [long]$Have, [long]$Size, [double]$Rate, [string]$State) { }

function Reset-Pause {
    $script:PauseHit = $false
    $null = Test-PauseKey    # throw away keys typed earlier
}

function Test-Pause {
    if ($script:StopAt -and [DateTime]::UtcNow -gt $script:StopAt) { return $true }    # the speed test stops each engine this way
    if (-not $script:PauseHit -and (Test-PauseKey)) { $script:PauseHit = $true }
    return $script:PauseHit
}

# Waits, but gives up straight away on pause. True means "paused".
function Wait-OrPause([double]$Seconds) {
    $until = [DateTime]::UtcNow.AddSeconds($Seconds)
    while ([DateTime]::UtcNow -lt $until) {
        if (Test-Pause) { return $true }
        Start-Sleep -Milliseconds 200
    }
    return $false
}

# Windows only. A job object makes Windows close curl, aria2 and hfdownloader when this script dies for any reason, so a
# leftover copy can never write into the same file as the next run. The second call keeps the PC from going to sleep.
function Initialize-Native {
    if (-not $IsWindows) { return $false }
    if ('AiModelDownloader.Native' -as [type]) { return $true }
    try {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace AiModelDownloader {
    public static class Native {
        [StructLayout(LayoutKind.Sequential)] struct Basic { public long A, B; public uint LimitFlags; public UIntPtr Min, Max; public uint Active; public UIntPtr Affinity; public uint Priority, Scheduling; }
        [StructLayout(LayoutKind.Sequential)] struct Io { public ulong A, B, C, D, E, F; }
        [StructLayout(LayoutKind.Sequential)] struct Extended { public Basic BasicInfo; public Io IoInfo; public UIntPtr A, B, C, D; }
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr security, string name);
        [DllImport("kernel32.dll")] static extern bool SetInformationJobObject(IntPtr job, int kind, ref Extended info, uint size);
        [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
        [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint state);
        [DllImport("kernel32.dll")] static extern IntPtr GetCurrentThread();
        [DllImport("kernel32.dll")] static extern bool SetThreadPriority(IntPtr thread, int how);
        // Reading in the background: Windows then lets everything else use the drive first.
        public static void Polite(bool on) { SetThreadPriority(GetCurrentThread(), on ? 0x10000 : 0x20000); }
        static readonly IntPtr Job = Create();
        static IntPtr Create() {
            IntPtr job = CreateJobObject(IntPtr.Zero, null);
            var info = new Extended();
            info.BasicInfo.LimitFlags = 0x2000; // close everything in the job when the last handle goes away
            SetInformationJobObject(job, 9, ref info, (uint)Marshal.SizeOf(typeof(Extended)));
            return job;
        }
        public static bool Own(IntPtr process) { return AssignProcessToJobObject(Job, process); }
        public static void KeepAwake(bool on) { SetThreadExecutionState(on ? 0x80000001u : 0x80000000u); }
    }
}
'@
        return $true
    }
    catch { Write-Verbose "Native helpers not available: $($_.Exception.Message)"; return $false }
}

# Every outside program (curl, aria2, hfdownloader, par2, ...) runs through here, so they all pause the same way:
# the whole process tree is stopped and what is on disk stays there for the next run.
function Invoke-Watched {
    param(
        [string]$Exe,
        [string[]]$Arguments = @(),
        [string[]]$InputLines = @(),
        [hashtable]$Environment = @{},
        [string]$WorkingDirectory,
        [scriptblock]$OnLine,     # gets: line, $true if it came from the error stream
        [scriptblock]$OnTick      # about once a second
    )
    $psi = [System.Diagnostics.ProcessStartInfo]::new($Exe)
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardInputEncoding = [System.Text.UTF8Encoding]::new($false)
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    foreach ($a in $Arguments) { $psi.ArgumentList.Add($a) }
    foreach ($k in $Environment.Keys) { $psi.Environment[$k] = [string]$Environment[$k] }
    if ($WorkingDirectory) { $psi.WorkingDirectory = $WorkingDirectory }

    $tail = [System.Collections.Generic.Queue[string]]::new()
    $paused = $false
    $proc = [System.Diagnostics.Process]::Start($psi)
    try {
        if (Initialize-Native) { try { $null = [AiModelDownloader.Native]::Own($proc.Handle) } catch { Write-Verbose 'Not added to the job.' } }
        foreach ($l in $InputLines) { $proc.StandardInput.WriteLine($l) }
        $proc.StandardInput.Close()
        $streams = @($proc.StandardOutput, $proc.StandardError)
        $waiting = @($streams[0].ReadLineAsync(), $streams[1].ReadLineAsync())
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $next = 1000
        while ($true) {
            $got = $false
            foreach ($s in 0, 1) {
                $count = 0
                while ($waiting[$s] -and $waiting[$s].IsCompleted -and $count -lt 200) {
                    $line = $waiting[$s].Result
                    if ($null -eq $line) { $waiting[$s] = $null; break }
                    $waiting[$s] = $streams[$s].ReadLineAsync()
                    $count++
                    $got = $true
                    $tail.Enqueue($line)
                    while ($tail.Count -gt 15) { $null = $tail.Dequeue() }
                    if ($OnLine) { $null = & $OnLine $line ($s -eq 1) }
                }
            }
            if ((Test-Pause) -and -not $proc.HasExited) { $paused = $true; break }
            if ($script:Relink) { $script:Relink = $false; break }
            if ($watch.ElapsedMilliseconds -ge $next) { $next += 1000; if ($script:Checks) { Receive-Check }; if ($OnTick) { $null = & $OnTick } }
            if ($proc.HasExited -and -not $waiting[0] -and -not $waiting[1]) { break }
            if (-not $got) { Start-Sleep -Milliseconds 100 }
        }
    }
    finally {
        if (-not $proc.HasExited) {
            try { $proc.Kill($true) } catch { }
            $null = $proc.WaitForExit(15000)
        }
    }
    $code = if ($proc.HasExited) { $proc.ExitCode } else { -1 }
    $proc.Dispose()
    [pscustomobject]@{ Paused = $paused; Code = $code; Tail = @($tail) }
}

function Show-Progress([string]$Label, [long]$Done, [long]$Total, [double]$Rate) {
    Publish-Progress $Done $Total $Rate
    $line = "$Label $(Format-Size $Done)"
    if ($Total -gt 0 -and $Done -le $Total) { $line += " of $(Format-Size $Total)  $([math]::Floor(100 * $Done / $Total))%" }
    if ($Rate -gt 0) {
        $line += "  $(Format-Size $Rate)/s"
        if ($Total -gt $Done) {
            $left = [TimeSpan]::FromSeconds([math]::Min(3e8, ($Total - $Done) / $Rate))
            $line += '  {0}h {1:00}m left' -f [math]::Floor($left.TotalHours), $left.Minutes
        }
    }
    $percent = if ($Total -gt 0) { [int][math]::Min(100, [math]::Floor(100 * $Done / $Total)) } else { -1 }
    Write-Status "$line  [P] pause" $percent
}

# ------------------------------------------------------------ helper programs ------------------------------------------------------------
# Fetched only when you say yes, from each project's own GitHub release, into one folder of their own.
$ToolDir = Join-Path $HOME '.ai-model-downloader-tools'
$ToolSpecs = @{
    aria2c       = @{ Title = 'aria2'; Repo = 'aria2/aria2'; Windows = 'win-64bit.*\.zip$' }
    hfdownloader = @{ Title = 'HuggingFaceModelDownloader'; Repo = 'bodaay/HuggingFaceModelDownloader'; Windows = '^hfdownloader_windows_amd64.*\.exe$' }
    par2         = @{ Title = 'par2cmdline-turbo'; Repo = 'animetosho/par2cmdline-turbo'; Windows = 'win.*(x64|x86_64|amd64).*\.(zip|7z)$' }
    '7zr'        = @{ Title = '7-Zip (command line)'; Repo = 'ip7z/7zip'; Windows = '^7zr\.exe$' }
    llmfit       = @{ Title = 'llmfit'; Repo = 'AlexsJones/llmfit'; Windows = 'x86_64.*windows.*\.zip$' }
}
# For releases made before GitHub published checksums.
$KnownHashes = @{ 'aria2-1.37.0-win-64bit-build1.zip' = '67d015301eef0b612191212d564c5bb0a14b5b9c4796b76454276a4d28d9b288' }
$script:Declined = @{}

function Find-Tool([string]$Key) {
    $exe = if ($IsWindows) { "$Key.exe" } else { $Key }
    $local = Join-Path $ToolDir $exe
    if (Test-Path -LiteralPath $local) { return $local }
    $found = @(Get-Command -Name $exe -CommandType Application -ErrorAction SilentlyContinue)
    if ($found.Count) { return $found[0].Source }
    return $null
}

function Install-Tool([string]$Key) {
    $spec = $ToolSpecs[$Key]
    if (-not $IsWindows) { Write-Warning "Install $($spec.Title) with your system's package manager, then try again."; return $null }
    $headers = @{ 'User-Agent' = 'ai-model-downloader'; 'Accept' = 'application/vnd.github+json' }
    $release = Invoke-RestMethod -Uri "https://api.github.com/repos/$($spec.Repo)/releases/latest" -Headers $headers -TimeoutSec 60
    $asset = $release.assets | Where-Object { $_.name -match $spec.Windows } | Select-Object -First 1
    if (-not $asset) { Write-Warning "No Windows file found for $($spec.Title). Get it from https://github.com/$($spec.Repo)/releases"; return $null }
    Assert-SafePath $asset.name
    if (-not "$($asset.browser_download_url)".StartsWith("https://github.com/$($spec.Repo)/releases/download/")) { throw "Unexpected download address for $($asset.name); not installed." }
    $answer = "$(Read-Host "Get $($spec.Title) $($release.tag_name): $($asset.name), $(Format-Size $asset.size), from github.com? [Y/n]")"
    if ($answer -match '^\s*n') { return $null }

    $work = Join-Path $ToolDir "tmp-$Key"
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
    $null = [IO.Directory]::CreateDirectory($work)
    try {
        $file = Join-Path $work $asset.name
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $file -MaximumRetryCount 3 -RetryIntervalSec 3
        $digest = "$($asset.digest)" -replace '^sha256:', ''
        if (-not $digest) { $digest = "$($KnownHashes[$asset.name])" }
        if ($digest) {
            if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $digest) { throw "Checksum mismatch for $($asset.name); not installed." }
        }
        else {
            Write-Warning "GitHub lists no checksum for $($asset.name), so it cannot be checked."
            if ("$(Read-Host 'Install it anyway? [y/N]')" -notmatch '^\s*y') { throw "No checksum available for $($asset.name); not installed." }
        }
        $target = Join-Path $ToolDir "$Key.exe"
        if ($asset.name -like '*.exe') { Move-Item -LiteralPath $file -Destination $target -Force }
        else {
            $out = Join-Path $work 'x'
            $null = [IO.Directory]::CreateDirectory($out)
            if ($asset.name -like '*.zip') { Expand-Archive -LiteralPath $file -DestinationPath $out -Force -ErrorAction Stop }
            else {
                & tar.exe -xf $file -C $out
                if ($LASTEXITCODE) { throw "Could not unpack $($asset.name). Unpack it yourself and put $Key.exe in $ToolDir" }
            }
            $exe = Get-ChildItem -LiteralPath $out -Recurse -File -Filter "$Key*.exe" | Sort-Object { $_.Name.Length } | Select-Object -First 1
            if (-not $exe) { throw "$Key.exe was not inside $($asset.name)." }
            Copy-Item -LiteralPath $exe.FullName -Destination $target -Force
        }
        Write-Host "$($spec.Title) is ready: $target" -ForegroundColor Green
        return $target
    }
    finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}

# The path to a helper program. With -Offer, asks to fetch it when it is missing (once per run).
function Get-Tool([string]$Key, [switch]$Offer) {
    $path = Find-Tool $Key
    if ($path -or -not $Offer -or $script:Declined[$Key]) { return $path }
    try { $path = Install-Tool $Key }
    catch { Write-Warning "Could not get $($ToolSpecs[$Key].Title): $($_.Exception.Message)"; $path = $null }
    if (-not $path) { $script:Declined[$Key] = $true }
    return $path
}

# ------------------------------------------------------------ downloading one file ------------------------------------------------------------

# Now and then a source gives a connection hardly anything. A new connection is often fast again, so below 200 KB/s it connects anew.
# After two tries it accepts that the source or the line is slow. While a speed limit is on, slow is what you asked for.
$script:SlowTry = 0; $script:Relink = $false
function Get-SlowGuard { if ($script:GateOn -or $script:LimitMBps -gt 0 -or $script:StopAt -or $script:SlowTry -ge 2) { 1024 } else { 200000 } }

# curl: one connection, continues from the length of the partial file.
function Invoke-Curl($File, [string]$Partial, [long]$Before, [long]$Total, [string]$Label) {
    $arguments = @('--fail', '--location', '--proto', '=https', '--silent', '--show-error', '--connect-timeout', '30',
        '--proto-redir', '=https', '--speed-limit', "$(Get-SlowGuard)", '--speed-time', '45', '--continue-at', '-', '--output', $Partial,
        '--write-out', '%{http_code}', '--config', '-', '--url', $File.url)
    $proxy = Get-EngineProxy
    if ($script:LimitMBps -gt 0 -and -not $script:GateOn) { $arguments += @('--limit-rate', (Get-RateArg 'k')) }
    # The token goes through stdin so it never shows in the process list.
    $stdin = @()
    if ($script:Token -and $File.url.StartsWith("$HF/")) { $stdin = @("header = `"Authorization: Bearer $($script:Token)`"") }
    if ($proxy) { $stdin += "proxy = `"$($proxy -replace '^socks5:', 'socks5h:')`"" }

    $state = @{ Http = ''; Recent = [System.Collections.Generic.Queue[object]]::new(); Watch = [System.Diagnostics.Stopwatch]::StartNew() }
    $r = Invoke-Watched -Exe $script:Curl -Arguments $arguments -InputLines $stdin `
        -OnLine { param($line, $isError) if (-not $isError -and $line -match '^\d{3}$') { $state.Http = $line } } `
        -OnTick {
            $now = Get-Length $Partial
            # speed over about the last five seconds, not since the start
            $state.Recent.Enqueue(@($state.Watch.Elapsed.TotalSeconds, $now))
            while ($state.Recent.Count -gt 6) { $null = $state.Recent.Dequeue() }
            $first = $state.Recent.Peek()
            $rate = [math]::Max(0, $now - $first[1]) / [math]::Max(1.0, $state.Watch.Elapsed.TotalSeconds - $first[0])
            Publish-File $File.path $now $File.size $rate 'active'
            Show-Progress $Label ($Before + $now) $Total $rate
        }
    $now = Get-Length $Partial
    if ($r.Code -eq 28 -and (Get-SlowGuard) -gt 1024) { $script:SlowTry++; Write-Host 'Hardly anything came in, so it connects again.' }
    $message = ($r.Tail | Where-Object { $_ -like 'curl:*' } | Select-Object -Last 1)
    [pscustomobject]@{
        Paused = $r.Paused; Ok = ($r.Code -eq 0); Have = $now; Message = $message
        Fatal = $(if ($state.Http -in '401', '403', '404') { "Server said $($state.Http). If it needs sign-in, accept the terms on its web page and press T." }
            elseif ($r.Code -eq 23) { 'Could not write the file. Is the drive full?' } else { '' })
        Restart = ($r.Code -eq 33 -or $state.Http -eq '416')
    }
}

function ConvertFrom-Unit([string]$Number, [string]$Unit) {
    $factor = switch ($Unit) { 'KiB' { 1KB } 'MiB' { 1MB } 'GiB' { 1GB } 'TiB' { 1TB } default { 1 } }
    return [long]([double]::Parse($Number, [cultureinfo]::InvariantCulture) * $factor)
}

# aria2 must not carry the token to another web site, so follow Hugging Face's redirect here first
# and hand aria2 the short-lived direct link on its own. $null means "cannot be sure": use curl.
function Resolve-DirectUrl([string]$Url) {
    if (-not $script:Token -or -not $Url.StartsWith("$HF/")) { return @{ Url = $Url; Auth = $false } }
    $current = $Url
    foreach ($hop in 1..5) {
        $response = Invoke-WebRequest -Uri $current -Method Head -Headers @{ Authorization = "Bearer $($script:Token)" } `
            -MaximumRedirection 0 -SkipHttpErrorCheck -TimeoutSec 60 -ErrorAction SilentlyContinue
        if (-not $response) { return $null }
        if ([int]$response.StatusCode -in 200, 206) { return @{ Url = $current; Auth = $true } }
        if ([int]$response.StatusCode -notin 301, 302, 303, 307, 308) { return $null }
        $next = [uri]::new([uri]$current, [string](@($response.Headers['Location'])[0])).AbsoluteUri
        if (-not $next.StartsWith("$HF/")) { return @{ Url = $next; Auth = $false } }
        $current = $next
    }
    return $null
}

# aria2: several connections. Its "<file>.aria2" note records which pieces are done, so it can continue.
# How many connections to open for one file. Hugging Face and GitHub run on large networks made for this;
# the public servers behind the maps, charts and Kiwix packs get a modest number.
function Get-Connections([string]$Url, [int]$Default) {
    if ($Url -notmatch '^https://(huggingface\.co|github\.com)/') { return 4 }
    if ($script:Connections) { return $script:Connections }
    return $Default
}

function Invoke-Aria($File, [string]$Partial, [long]$Before, [long]$Total, [string]$Label, [string]$Exe) {
    $proxy = Get-EngineProxy
    if ($proxy -match '^socks5:') {
        return [pscustomobject]@{ Paused = $false; Ok = $false; Have = 0L; Message = ''; Restart = $false; Fatal = 'aria2 cannot use a SOCKS proxy. Choose HuggingFaceModelDownloader or curl, or take this download out of the queue and add it again.' }
    }
    $direct = Resolve-DirectUrl $File.url
    if (-not $direct) {
        Remove-Item -LiteralPath "$Partial.by-aria2" -Force -ErrorAction SilentlyContinue
        return Invoke-Curl $File $Partial $Before $Total $Label
    }
    if ($direct.Url -match '\s' -or -not $direct.Url.StartsWith('https://')) { throw "Refusing unsafe link for $($File.path)." }
    $stdin = @($direct.Url, "  dir=$([IO.Path]::GetDirectoryName($Partial))", "  out=$([IO.Path]::GetFileName($Partial))")
    if ($proxy) { $stdin += "  all-proxy=$($proxy -replace '^https:', 'http:')" }
    $connections = Get-Connections $File.url 16
    if ($direct.Auth) { $stdin += "  header=Authorization: Bearer $($script:Token)" }
    # By itself aria2 tells servers that it also takes a metalink (a list of mirrors). Kiwix then sends that list instead of the file,
    # and aria2 saves the real file under a name of its own. So ask for the plain file, and never follow such a list.
    $stdin += '  header=Accept: */*'
    $arguments = @('--input-file=-', '--continue=true', "--split=$connections", "--max-connection-per-server=$connections", '--min-split-size=8M',
        '--file-allocation=none', '--follow-metalink=false', '--auto-save-interval=1', '--auto-file-renaming=false', '--max-tries=3', '--retry-wait=3',
        '--connect-timeout=30', '--timeout=60', '--lowest-speed-limit=1K', '--summary-interval=1', '--show-console-readout=true',
        '--console-log-level=warn', '--download-result=hide', '--enable-color=false', "--stop-with-process=$PID",
        # Many home networks hand out IPv6 addresses that go nowhere; aria2 does not fall back by itself.
        "--disable-ipv6=$(if ($script:AriaIpv6) { 'false' } else { 'true' })")
    if (Test-SlowDrive $Partial) { $arguments += @('--stream-piece-selector=inorder', '--disk-cache=64M') }    # from front to back, so a hard disk does not have to jump around
    if ($script:LimitMBps -gt 0 -and -not $script:GateOn) { $arguments += "--max-overall-download-limit=$(Get-RateArg 'K')" }

    $state = @{ Have = 0L; Rate = 0.0; Slow = 0 }
    $r = Invoke-Watched -Exe $Exe -Arguments $arguments -InputLines $stdin `
        -OnLine {
            param($line, $isError)
            if ($line -match '\[#\w+ ([\d.]+)([KMGT]?i?B)/[\d.]+[KMGT]?i?B') {
                $state.Have = ConvertFrom-Unit $Matches[1] $Matches[2]
                if ($line -match 'DL:([\d.]+)([KMGT]?i?B)') { $state.Rate = [double](ConvertFrom-Unit $Matches[1] $Matches[2]) }
            }
        } `
        -OnTick {
            if ((Get-SlowGuard) -gt 1024) { $state.Slow = if ($state.Rate -lt 200000) { $state.Slow + 1 } else { 0 }; if ($state.Slow -ge 45) { $script:SlowTry++; $script:Relink = $true; Write-Host 'Hardly anything came in, so it connects again.' } }
            if ($state.Have) { Publish-File $File.path $state.Have $File.size $state.Rate 'active'; Show-Progress $Label ($Before + $state.Have) $Total $state.Rate }
        }
    $message = ($r.Tail | Where-Object { $_ -match 'ERR|errorCode|Exception' } | Select-Object -Last 1)
    if ($r.Code -eq 19) { $script:AriaIpv6 = -not $script:AriaIpv6 }    # no address found: try the other way next
    [pscustomobject]@{
        Paused = $r.Paused; Ok = ($r.Code -eq 0); Have = $state.Have; Message = $message
        Fatal = $(switch ($r.Code) {
                3 { 'The server says that file does not exist.' }
                9 { 'Not enough room on the drive.' }
                24 { 'Sign-in failed. Accept the terms on its web page and press T.' }
                default { '' }
            })
        Restart = ($r.Code -eq 8 -or [bool]($r.Tail -match 'Failed to read (from )?the segment file'))
    }
}

# Returns the hash, or $null if paused.
function Set-Polite([bool]$On) { if (Initialize-Native) { try { [AiModelDownloader.Native]::Polite($On) } catch { Write-Verbose 'Priority not changed.' } } }
function Get-Sha256([string]$Path, [string]$Label, [string]$Publish) {
    # When other downloads wait or run, they get the drive first. After twenty minutes this takes its normal share again.
    $polite = [bool]($Shared -and $Shared.Others -gt 0); if ($polite) { Set-Polite $true }
    $sha = [System.Security.Cryptography.IncrementalHash]::CreateHash([System.Security.Cryptography.HashAlgorithmName]::SHA256)
    $fs = [IO.File]::OpenRead($Path)
    try {
        $buffer = [byte[]]::new(4194304)
        $read = 0L
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $next = 0
        while (($n = $fs.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $sha.AppendData($buffer, 0, $n)
            $read += $n
            if (Test-Pause) { return $null }
            if ($polite -and $watch.Elapsed.TotalMinutes -gt 20) { Set-Polite $false; $polite = $false }
            if ($watch.ElapsedMilliseconds -ge $next) {
                $next += 1000
                if ($Publish) { Publish-File $Publish $read $fs.Length 0 'checking' }
                $percent = [int][math]::Floor(100 * $read / $fs.Length)
                Write-Status "$Label checking $percent%  [P] pause" $percent
            }
        }
        return [Convert]::ToHexString($sha.GetHashAndReset()).ToLowerInvariant()
    }
    finally { $fs.Dispose(); $sha.Dispose(); if ($polite) { Set-Polite $false } }
}

function Test-LooksLikeWebPage([string]$Path) {
    $fs = [IO.File]::OpenRead($Path)
    try {
        $buffer = [byte[]]::new(256)
        $n = $fs.Read($buffer, 0, $buffer.Length)
        return ([Text.Encoding]::ASCII.GetString($buffer, 0, $n) -match '^\s*<(!doctype html|html)')
    }
    finally { $fs.Dispose() }
}

# On some Windows PCs aria2 writes its resume note as "<file>.aria2__temp" but cannot rename it,
# so put the newest copy where aria2 will look for it.
function Restore-AriaNote([string]$Partial) {
    if ([IO.File]::Exists("$Partial.aria2__temp") -and (Get-Length "$Partial.aria2__temp") -gt 0) {
        Move-Item -LiteralPath "$Partial.aria2__temp" -Destination "$Partial.aria2" -Force -ErrorAction SilentlyContinue
    }
}

# Throws away a half-downloaded file together with aria2's notes about it.
function Remove-Partial([string]$Partial) {
    foreach ($p in $Partial, "$Partial.aria2", "$Partial.aria2__temp", "$Partial.by-aria2") {
        if ([IO.File]::Exists($p)) { [IO.File]::Delete($p) }
    }
}

# Returns 'ok', 'paused' or 'failed'. $script:Have1 is left at the bytes fetched of this file.
# With -Later a big file is checked in the background, so the next download does not wait for it; the answer is then 'check'.
function Get-OneFile($File, [string]$Folder, [long]$Before, [long]$Total, [string]$Label, [string]$Aria, [switch]$Later) {
    Assert-SafePath $File.path
    $dest = Join-Path $Folder $File.path
    $partial = "$dest.partial"
    $marker = "$partial.by-aria2"    # present while aria2 owns the partial file, which then has gaps in it
    $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
    $size = [long]$File.size     # 0 means "not known in advance" (or an empty file)
    $script:SlowTry = 0; $script:Relink = $false
    # Hardly begun by aria2, and now it is curl's turn: beginning again costs less than carrying on the other way.
    if (-not $Aria -and [IO.File]::Exists($marker) -and $size -gt 0 -and (Get-Length $partial) -lt 0.05 * $size) { Remove-Partial $partial }
    $script:Have1 = 0L

    $whole = $false
    if ([IO.File]::Exists($dest)) {
        if ($size -eq 0 -or (Get-Length $dest) -eq $size) {
            if (-not $File.sha256) { return 'ok' }
            # All there, but nobody noted that it was checked. So check it now, without fetching it again.
            Remove-Partial $partial
            Move-Item -LiteralPath $dest -Destination $partial -Force
            $whole = $true
        }
        elseif ([IO.File]::Exists("$dest.aria2__temp") -or [IO.File]::Exists("$dest.aria2")) { [IO.File]::Delete($dest) }    # a piece of this same file that aria2 left, not an older version
        else { Move-Item -LiteralPath $dest -Destination "$dest.old" -Force }
        foreach ($note in "$dest.aria2__temp", "$dest.aria2") { if ([IO.File]::Exists($note)) { [IO.File]::Delete($note) } }
    }
    # Only aria2 can continue a file that aria2 started.
    Restore-AriaNote $partial
    if ([IO.File]::Exists($marker)) {
        $owner = if ($Aria) { $Aria } else { Find-Tool 'aria2c' }
        if ($owner -and [IO.File]::Exists("$partial.aria2")) { $Aria = $owner }
        else { Write-Host "Starting $($File.path) again: its half-finished copy cannot be continued safely."; Remove-Partial $partial }
    }
    elseif ((Get-Length $partial) -gt 0) { $Aria = $null }    # a plain partial file is curl's; curl continues it
    if ($size -gt 0 -and (Get-Length $partial) -gt $size) { Remove-Partial $partial }
    # After a power cut the last bit of a file can be blank although its length looks right. Fetching 16 MB again is cheap;
    # finding out at the final check would mean starting over.
    $length = Get-Length $partial
    if (-not $whole -and -not [IO.File]::Exists($marker) -and $length -gt 64MB) {
        $fs = [IO.File]::Open($partial, [IO.FileMode]::Open, [IO.FileAccess]::Write)
        try { $fs.SetLength($length - 16MB) } finally { $fs.Dispose() }
    }

    $tries = 0
    $best = 0L
    while ($true) {
        if (-not [IO.File]::Exists($marker) -and $size -gt 0 -and (Get-Length $partial) -eq $size) { break }
        if (Test-Pause) { return 'paused' }
        if ($Aria) {
            [IO.File]::WriteAllText($marker, 'aria2')
            $result = Invoke-Aria $File $partial $Before $Total $Label $Aria
        }
        else { $result = Invoke-Curl $File $partial $Before $Total $Label }
        $script:Have1 = [long]$result.Have
        if ($result.Paused) { return 'paused' }
        if ($result.Ok) { Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue; break }
        Write-Host ''
        if ($result.Fatal) { Write-Warning "$($File.path): $($result.Fatal)"; return 'failed' }
        if ($result.Restart) { Remove-Partial $partial }
        elseif ($Aria) { Restore-AriaNote $partial }
        if ($script:Have1 -gt $best) { $best = $script:Have1; $tries = 0 }    # it made progress, so keep going
        $tries++
        if ($tries -gt 5) {
            $net = Wait-Online
            if ($net -eq 'paused') { return 'paused' }
            if ($net -eq 'back') { $tries = 0; continue }
            Write-Warning "Giving up for now ($($result.Message)). What is downloaded is kept; press R to try again."
            return 'failed'
        }
        Write-Host "Connection problem. Retry $tries of 5..."
        if (Wait-OrPause (5 * $tries)) { return 'paused' }
    }
    Write-Host ''

    if (-not [IO.File]::Exists($partial)) { [IO.File]::WriteAllBytes($partial, [byte[]]::new(0)) }
    $got = Get-Length $partial
    if ($size -gt 0 -and $got -ne $size) { Write-Warning "Wrong size for $($File.path): $got of $size bytes."; Remove-Partial $partial; return 'failed' }
    if ($size -eq 0 -and (Test-LooksLikeWebPage $partial)) {
        Remove-Partial $partial
        Write-Warning 'That link returned a web page, not a file.'
        return 'failed'
    }
    if ($File.sha256) {
        Publish-File $File.path 0 $got 0 'checking'
        Publish-Progress ($Before + $got) $Total 0
        if ($Later -and $got -ge $script:CheckLaterFrom) { Start-Check $File $partial $dest $got; return 'check' }
        $hash = Get-Sha256 $partial $Label $File.path
        if ($null -eq $hash) { return 'paused' }
        Write-Host ''
        if ($hash -ne $File.sha256) {
            Remove-Partial $partial
            Write-Warning "Checksum mismatch; deleted the bad copy of $($File.path)."
            return 'failed'
        }
    }
    Move-Item -LiteralPath $partial -Destination $dest -Force
    Remove-Item -LiteralPath "$partial.aria2", "$partial.aria2__temp" -Force -ErrorAction SilentlyContinue
    return 'ok'
}

# ------------------------------------------------------------ checking while the next one downloads ------------------------------------------------------------

# Big files are checked in the background: the same item's next file, or the next item in the queue, downloads meanwhile.
# One item has one checker, which takes its files one by one. All items share one gate, so only one file is read at a time:
# two at once would only fight over the drive. A file counts as finished, and gets its real name, only after its check.
$script:CheckLaterFrom = 64MB    # smaller ones take a moment and are checked on the spot
$script:Checks = $null
$script:CheckGate = [System.Threading.SemaphoreSlim]::new(1, 1)
$CheckScript = {
    param($Jobs, $Results, $Flags, $Gate, $Files, $Native)
    while (-not $Flags.Stop) {
        $job = $null
        if (-not $Jobs.TryDequeue([ref]$job)) { if ($Flags.NoMore) { break }; Start-Sleep -Milliseconds 100; continue }
        $answer = @{ Job = $job; Hash = ''; Error = '' }
        $held = $false; $polite = $false; $fs = $null; $sha = $null
        try {
            while (-not $Flags.Stop -and -not $held) { $held = $Gate.Wait(200) }
            if ($Flags.Stop) { break }
            # Downloads get the drive first. After twenty minutes this takes its normal share again.
            if ($Native -and $Flags.Busy) { $Native::Polite($true); $polite = $true }
            $sha = [System.Security.Cryptography.IncrementalHash]::CreateHash([System.Security.Cryptography.HashAlgorithmName]::SHA256)
            $fs = [IO.File]::OpenRead($job.Partial)
            $buffer = [byte[]]::new(4194304); $read = 0L; $next = 0
            $watch = [System.Diagnostics.Stopwatch]::StartNew()
            while (($n = $fs.Read($buffer, 0, $buffer.Length)) -gt 0) {
                if ($Flags.Stop) { break }
                $sha.AppendData($buffer, 0, $n); $read += $n
                if ($polite -and $watch.Elapsed.TotalMinutes -gt 20) { $Native::Polite($false); $polite = $false }
                if ($watch.ElapsedMilliseconds -ge $next) {
                    $next += 1000
                    $Flags.Now = "$($job.File.path)"; $Flags.Percent = [int][math]::Floor(100 * $read / [math]::Max(1L, $job.Size))
                    if ($null -ne $Files) { $Files[$job.File.path] = @{ Have = $read; Size = $job.Size; Rate = 0.0; State = 'checking' } }
                }
            }
            if ($Flags.Stop) { break }
            $answer.Hash = [Convert]::ToHexString($sha.GetHashAndReset()).ToLowerInvariant()
        }
        catch { $answer.Error = "$($_.Exception.Message)" }
        finally {
            if ($fs) { $fs.Dispose() }; if ($sha) { $sha.Dispose() }
            if ($polite) { $Native::Polite($false) }
            if ($held) { $null = $Gate.Release() }
        }
        $Results.Enqueue($answer)
    }
}

function New-Checks([string]$Folder, $Man) {
    $gate = if ($Shared -and $Shared.CheckGate) { $Shared.CheckGate } else { $script:CheckGate }
    $script:Checks = @{ Folder = $Folder; Man = $Man; Shell = $null; Handle = $null; Gate = $gate; Waiting = @{}; Bad = $false
        Jobs = [System.Collections.Concurrent.ConcurrentQueue[object]]::new(); Results = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
        Flags = [hashtable]::Synchronized(@{ Stop = $false; NoMore = $false; Busy = $true; Now = ''; Percent = 0 }) }
}

function Start-Check($File, [string]$Partial, [string]$Dest, [long]$Size) {
    $c = $script:Checks
    $c.Waiting[$File.path] = $Size
    $c.Jobs.Enqueue(@{ File = $File; Partial = $Partial; Dest = $Dest; Size = $Size })
    if ($c.Shell) { return }
    $native = if (Initialize-Native) { 'AiModelDownloader.Native' -as [type] } else { $null }
    $c.Shell = [powershell]::Create()
    $null = $c.Shell.AddScript($CheckScript.ToString()).AddArgument($c.Jobs).AddArgument($c.Results).AddArgument($c.Flags).AddArgument($c.Gate).AddArgument($(if ($Shared) { $Shared.Files } else { $null })).AddArgument($native)
    $c.Handle = $c.Shell.BeginInvoke()
}

# Takes in what has been checked: a good file gets its real name, a bad one goes. Also called while the next file downloads.
function Receive-Check {
    $c = $script:Checks
    $answer = $null
    while ($c -and $c.Results.TryDequeue([ref]$answer)) {
        $job = $answer.Job; $file = $job.File
        $c.Waiting.Remove($file.path)
        if ($answer.Error) { $c.Bad = $true; Write-Warning "$($file.path) could not be checked: $($answer.Error)"; Publish-File $file.path 0 $job.Size 0 'waiting' }
        elseif ($answer.Hash -ne $file.sha256) {
            $c.Bad = $true
            Remove-Partial $job.Partial
            Write-Warning "Checksum mismatch; deleted the bad copy of $($file.path)."
            Publish-File $file.path 0 $job.Size 0 'waiting'
        }
        else {
            Move-Item -LiteralPath $job.Partial -Destination $job.Dest -Force
            Remove-Item -LiteralPath "$($job.Partial).aria2", "$($job.Partial).aria2__temp" -Force -ErrorAction SilentlyContinue
            $file.done = $true
            if (-not [long]$file.size) { $file.size = $job.Size }
            Save-Manifest $c.Folder $c.Man
            Publish-File $file.path $job.Size $job.Size 0 'done'
        }
    }
}

# Nothing left to download here: wait for the checks. The line is free for the next item meanwhile. False = paused.
function Wait-Check {
    $c = $script:Checks
    $c.Flags.NoMore = $true
    try {
        while ($true) {
            Receive-Check
            if (-not $c.Waiting.Count) { return $true }
            if ($Shared) { $Shared.Checking = $true; $c.Flags.Busy = $Shared.Others -gt 0 }
            if (Test-Pause) { return $false }
            if ($c.Handle.IsCompleted -and $c.Results.IsEmpty) { throw "The check stopped unexpectedly: $($c.Shell.Streams.Error | Select-Object -First 1)" }
            if ($c.Flags.Now) { Write-Status "checking $($c.Flags.Now) $($c.Flags.Percent)%  [P] pause" $c.Flags.Percent } else { Write-Status 'Downloaded, waiting for its check  [P] pause' }
            Start-Sleep -Milliseconds 200
        }
    }
    finally { if ($Shared) { $Shared.Checking = $false } }
}

function Stop-Check {
    $c = $script:Checks
    $script:Checks = $null
    if (-not $c -or -not $c.Shell) { return }
    $c.Flags.Stop = $true
    try { $null = $c.Shell.EndInvoke($c.Handle) } catch { Write-Verbose "Check ended: $($_.Exception.Message)" }
    $c.Shell.Dispose()
}

# ------------------------------------------------------------ downloading a model with HuggingFaceModelDownloader ------------------------------------------------------------

# Returns 'ok', 'paused', 'failed', or 'unsupported' (the caller then fetches file by file).
# The tool saves into a staging folder; files move into place only when all of them are there. Its own
# ".part" pieces stay in staging after a pause, and the next run continues them.
# HuggingFaceModelDownloader fetches big files in pieces and joins them at the end: everything is written twice and needs double
# the room. On a solid state drive that takes seconds, on a hard disk many minutes. aria2 writes every file once, in place.
$script:SlowDrives = @{}
function Test-SlowDrive([string]$Path) {
    if (-not $IsWindows) { return $false }
    $root = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Path))
    if ($script:SlowDrives.ContainsKey($root)) { return $script:SlowDrives[$root] }
    $kind = ''
    if ($root -match '^([A-Za-z]):') {
        try {
            $number = (Get-Partition -DriveLetter $Matches[1] -ErrorAction Stop | Select-Object -First 1).DiskNumber
            $kind = "$((Get-PhysicalDisk -ErrorAction Stop | Where-Object { "$($_.DeviceId)" -eq "$number" } | Select-Object -First 1).MediaType)"
        }
        catch { Write-Verbose "Kind of drive not known: $($_.Exception.Message)" }
    }
    $script:SlowDrives[$root] = $kind -notin 'SSD', 'SCM'    # not known counts as slow: aria2 is fine everywhere
    $script:SlowDrives[$root]
}
# '' = joining is no problem here, otherwise the reason to write in place.
function Get-JoinProblem([string]$Folder, $Files) {
    $todo = @($Files | Where-Object { -not $_.done })
    $big = [long]($todo | Measure-Object -Property size -Maximum).Maximum
    if ($big -lt 256MB) { return '' }
    $free = Get-FreeBytes $Folder
    if ($null -ne $free -and $free -lt [long]($todo | Measure-Object -Property size -Sum).Sum + $big) { return 'there is no room for the extra copy that HuggingFaceModelDownloader makes' }
    if (Test-SlowDrive $Folder) { return 'this drive is slow at joining the pieces that HuggingFaceModelDownloader makes' }
    ''
}

function Invoke-Hfd($Model, $Man, [string]$Folder, [string]$Exe) {
    $repo = $Model.Source
    $rev = "$($Man.rev)"
    $pending = @($Man.files | Where-Object { -not $_.done })
    if (-not $rev -or -not $pending.Count) { return 'unsupported' }

    # The tool picks files by leaving names out, so name everything in the repo that is not wanted.
    $wanted = [System.Collections.Generic.HashSet[string]]::new()
    foreach ($f in $pending) { Assert-SafePath $f.path; $null = $wanted.Add($f.path) }
    $skip = @(Get-HfTree $repo $rev | ForEach-Object { $_.path } | Where-Object { -not $wanted.Contains($_) })
    $exclude = $skip -join ','
    if ($exclude.Length -gt 28000 -or @($skip | Where-Object { $_.Contains(',') }).Count) { return 'unsupported' }

    $staging = Join-Path $Folder '.hfd'
    $base = @('download', $repo, '--revision', $rev, '--local-dir', $staging, '--no-manifest')
    if ($exclude) { $base += @('--exclude', $exclude) }
    $environment = @{}
    if ($script:Token) { $environment['HF_TOKEN'] = $script:Token }    # not on the command line
    $proxy = Get-EngineProxy
    if ($proxy) { $environment['HTTPS_PROXY'] = $proxy; $environment['HTTP_PROXY'] = $proxy }

    # Dry run first: use the tool only if it would fetch exactly the files on the list.
    $text = [System.Text.StringBuilder]::new()
    $r = Invoke-Watched -Exe $Exe -Arguments ($base + @('--dry-run', '--plan-format', 'json')) -Environment $environment `
        -OnLine { param($line, $isError) if (-not $isError) { $null = $text.AppendLine($line) } }
    if ($r.Paused) { return 'paused' }
    if ($r.Code -ne 0) { return 'unsupported' }
    try { $plan = @(($text.ToString() | ConvertFrom-Json).items | ForEach-Object { $_.path }) }
    catch { return 'unsupported' }
    if ($plan.Count -ne $wanted.Count -or @($plan | Where-Object { -not $wanted.Contains($_) }).Count) { return 'unsupported' }

    $sizeOf = @{}
    foreach ($f in $pending) { $sizeOf[$f.path] = [long]$f.size }
    $total = [long]($pending | Measure-Object -Property size -Sum).Sum
    $earlier = [long]($Man.files | Where-Object { $_.done } | Measure-Object -Property size -Sum).Sum
    $tries = 0
    $best = 0L
    while ($true) {
        $state = @{ Joined = @{}; Before = @{}; Rates = @{}; Watch = [System.Diagnostics.Stopwatch]::StartNew(); Bytes = @{}; Skipped = @{}; Errors = [System.Collections.Generic.List[string]]::new(); Last = 0L; Rate = 0.0 }
        $r = Invoke-Watched -Exe $Exe -Arguments ($base + @('--json', '--connections', "$(Get-Connections "$HF/" 8)", '--max-active', '4')) -Environment $environment `
            -OnLine {
                param($line, $isError)
                if (-not $line.StartsWith('{')) { return }
                try { $e = $line | ConvertFrom-Json } catch { return }
                if ($e.event -eq 'file_progress' -and $e.path) { $state.Bytes[$e.path] = [long]$e.downloaded }
                elseif ($e.event -eq 'file_done' -and $e.path) {
                    $state.Bytes[$e.path] = [long](@($pending | Where-Object { $_.path -eq $e.path }).size | Select-Object -First 1)
                    if ("$($e.message)" -like 'skip*') { $state.Skipped[$e.path] = $true }
                    Publish-File $e.path $state.Bytes[$e.path] $state.Bytes[$e.path] 0 'done'
                }
                elseif ($e.event -eq 'error') { $state.Errors.Add("$($e.message)") }
            } `
            -OnTick {
                $now = [long]($state.Bytes.Values | Measure-Object -Sum).Sum
                $seconds = [math]::Max(0.5, $state.Watch.Elapsed.TotalSeconds)
                $state.Watch.Restart()
                if ($state.Last -and $now -ge $state.Last) { $state.Rate = 0.7 * $state.Rate + 0.3 * ($now - $state.Last) / $seconds }
                $state.Last = $now
                foreach ($path in @($state.Bytes.Keys)) {
                    $was = [long]$state.Before[$path]
                    $is = [long]$state.Bytes[$path]
                    $size = [long]$sizeOf[$path]
                    if ($size -and $is -ge $size) {
                        # Everything is here. Now the tool joins the pieces, which can take minutes on a hard disk.
                        if ($Shared -and "$($Shared.Files[$path].State)" -eq 'done') { continue }
                        $joined = [math]::Max((Get-Length (Join-Path $staging $repo "$path.part")), (Get-Length (Join-Path $staging "$path.part")))
                        if ($joined -le 0) { continue }
                        $was = [long]$state.Joined[$path]
                        if ($was -and $joined -ge $was) { $state.Rates[$path] = 0.8 * [double]$state.Rates[$path] + 0.2 * ($joined - $was) / $seconds } else { $state.Rates[$path] = 0.0 }
                        $state.Joined[$path] = $joined
                        Publish-File $path $joined $size ([double]$state.Rates[$path]) $(if ($joined -ge $size) { 'checking' } else { 'joining' })
                        continue
                    }
                    if ($state.Before.ContainsKey($path)) { $state.Rates[$path] = 0.7 * [double]$state.Rates[$path] + 0.3 * [math]::Max(0, $is - $was) / $seconds }
                    $state.Before[$path] = $is
                    Publish-File $path $is $size ([double]$state.Rates[$path]) 'active'
                }
                Show-Progress '[hfdownloader]' ($earlier + $now) ($earlier + $total) $state.Rate
            }
        $have = [long]($state.Bytes.Values | Measure-Object -Sum).Sum
        $script:Have1 = $have
        Write-Host ''
        if ($r.Paused) { return 'paused' }
        if ($r.Code -eq 0) { break }
        $why = @($state.Errors) + @($r.Tail | Where-Object { -not $_.StartsWith('{') }) | Select-Object -Last 1
        if ("$why" -match '\b40[13]\b|unauthorized|gated') { Write-Warning "Sign-in problem: $why"; return 'failed' }
        if ($have -gt $best) { $best = $have; $tries = 0 }
        $tries++
        if ($tries -gt 5) {
            $net = Wait-Online
            if ($net -eq 'paused') { return 'paused' }
            if ($net -eq 'back') { $tries = 0; continue }
            Write-Warning "Giving up for now ($why). What is downloaded is kept; press R to try again."
            return 'failed'
        }
        Write-Host "Connection problem. Retry $tries of 5..."
        if (Wait-OrPause (5 * $tries)) { return 'paused' }
    }

    foreach ($f in $pending) {
        $source = Join-Path $staging $repo $f.path
        if (-not [IO.File]::Exists($source)) { $source = Join-Path $staging $f.path }
        if (-not [IO.File]::Exists($source)) { Write-Warning "The tool did not deliver $($f.path)."; return 'failed' }
        if ($f.size -gt 0 -and (Get-Length $source) -ne $f.size) { Remove-Item -LiteralPath $source -Force; Write-Warning "Wrong size for $($f.path); press R to fetch it again."; return 'failed' }
        # The tool checks what it downloads. Files it skipped as "already there" get checked here.
        if ($f.sha256 -and $state.Skipped[$f.path]) {
            $hash = Get-Sha256 $source '[check]' $f.path
            if ($null -eq $hash) { return 'paused' }
            Write-Host ''
            if ($hash -ne $f.sha256) { Remove-Item -LiteralPath $source -Force; Write-Warning "Checksum mismatch for $($f.path); press R to fetch it again."; return 'failed' }
        }
        $dest = Join-Path $Folder $f.path
        $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
        Move-Item -LiteralPath $source -Destination $dest -Force
        Remove-Partial "$dest.partial"
        $f.done = $true
        Save-Manifest $Folder $Man
    }
    Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    return 'ok'
}

# ------------------------------------------------------------ downloading one list entry ------------------------------------------------------------

# Only one window or menu may write into a model's folder at a time.
function Lock-Folder([string]$Folder) {
    try { return [IO.FileStream]::new((Join-Path $Folder '_download.lock'), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) }
    catch { return $null }
}

# Charts and maps keep their link while the file behind it is replaced, some every day. A download that stopped halfway then still
# expects the old size and can never finish, and the two halves would not fit together. So begin that file again, as it is now.
function Update-Replaced([string]$Folder, $Files) {
    foreach ($f in $Files) {
        if ($f.done) { continue }
        try { $now = Get-WebFile $f.url $f.path } catch { Write-Verbose "Not looked up: $($_.Exception.Message)"; continue }
        $other = ($now.size -gt 0 -and $now.size -ne [long]$f.size) -or ($now.rev -and $f.rev -and $now.rev -ne $f.rev)
        if (-not $other) { continue }
        Write-Host "$($f.path) was replaced by its publisher since this download began, so it starts again with the new one."
        Assert-SafePath $f.path
        Remove-Partial (Join-Path $Folder "$($f.path).partial")
        $f.size = [long]$now.size; $f.sha256 = ''
        $f | Add-Member -NotePropertyName rev -NotePropertyValue $now.rev -Force
    }
}

# Returns 'ok', 'paused', 'failed' or 'skipped'.
function Invoke-ModelDownload($Model) {
    Write-Host ''
    Write-Host ("#{0}  {1}   [{2}]" -f $Model.No, $Model.Name, $Model.License) -ForegroundColor Cyan
    $dest = Read-Dest
    $folder = Get-ModelFolder $Model.Name $Model.GB $dest
    $man = Read-Manifest $folder
    if ($man -and $man.status -eq 'complete' -and (Test-InTemp $folder)) { return (Complete-Place $Model $folder) }    # it was cut off just before the move
    if ($man -and $man.status -ne 'complete' -and $dest -and -not (Test-InTemp $folder) -and -not (Test-Same (Get-RootOf $folder) $dest)) {
        # You gave it another destination on the way.
        $to = Get-Home $dest $Model.Name
        Publish-Moving $true
        try { $moved = Move-Tree $folder $to $Model.Name } finally { Publish-Moving $false }
        if ($moved -ne 'ok') { return $(if ($moved -eq 'stopped') { 'paused' } else { 'failed' }) }
        Write-Host "Moved to $to"
        $folder = $to; $man = Read-Manifest $folder
    }
    $isTool = $Model.Source -match '^(gh|web|osx):'        # more files can be added later
    $renews = $Model.Source -match '^(zim|file|dir):'      # replaced by its maker from time to time
    $unfinished = $man -and $man.status -ne 'complete'

    if ($man -and $man.archive) { Write-Host "Already downloaded and packed: $folder"; return 'ok' }
    if ($man -and -not $unfinished -and -not $isTool -and -not $renews) {
        Write-Host "Already downloaded: $folder"
        Write-Host "To re-check the files, type: V $($Model.No)"
        return 'ok'
    }
    if ($Model.Warn -eq 'region' -and -not $unfinished) {
        Write-Warning 'This licence does NOT cover use in the US, EU, UK or South Korea.'
        if ("$(Read-Host 'Type YES to download anyway')" -cne 'YES') { return 'skipped' }
    }
    if ($Model.Warn -eq 'gated' -and -not $script:Token) {
        Write-Host "Sign-in needed. Accept the terms at $HF/$($Model.Source) then paste a token." -ForegroundColor Yellow
        Set-Token
        if (-not $script:Token) { return 'skipped' }
    }

    if ($unfinished) {
        Write-Host 'Resuming where it stopped.'
        $files = @($man.files)
        if ($Model.Source -match '^file:') { Update-Replaced $folder $files }
    }
    else {
        $new = @(Get-Plan $Model)
        $old = @(if ($man) { $man.files })
        if ($renews -and $man) {
            # Newer than what is here? Then fetch it. The file it replaces is kept with .old behind its name.
            $new = @($new | Where-Object { $n = $_; -not @($old | Where-Object { $_.path -eq $n.path -and "$($_.rev)" -eq "$($n.rev)" -and ([long]$_.size -eq [long]$n.size -or -not [long]$n.size) }).Count })
            if (-not $new.Count) { Write-Host "You already have the newest version: $folder"; return 'ok' }
            Write-Host 'There is a newer version.'
            foreach ($n in $new) { $here = Join-Path $folder $n.path; if ([IO.File]::Exists($here)) { [IO.File]::Move($here, "$here.old", $true) } }
            $old = @($old | Where-Object { $o = $_; -not @($new | Where-Object { $_.path -eq $o.path }).Count })
        }
        $known = @($old | ForEach-Object { $_.path })
        $new = @($new | Where-Object { $known -notcontains $_.path })
        if ($new.Count -eq 0) { Write-Host 'Nothing new to download.'; return 'skipped' }

        $sum = [long]($new | Measure-Object -Property size -Sum).Sum
        $new | ForEach-Object { Write-Host ('   {0,10}  {1}' -f $(if ($_.size -gt 0) { Format-Size $_.size } else { '?' }), $_.path) }
        $free = Get-FreeBytes (Split-Path -Parent $folder)
        if ((Test-InTemp $folder) -or (Test-Same (Split-Path -Parent $folder) $script:Temp)) {
            $final = if ($dest) { $dest } else { Get-RootOf (Get-NewHome $Model.Name $Model.GB) }
            $room = Get-FreeBytes $final
            if ([IO.Path]::GetPathRoot($final) -ne [IO.Path]::GetPathRoot($folder) -and $null -ne $room -and $sum -gt $room) { Write-Warning "$final has only $(Format-Size $room) free, so this cannot move there when it is complete. Right click it in the download manager to choose another destination." }
        }
        $freeText = if ($null -eq $free) { 'unknown' } else { Format-Size $free }
        Write-Host "Total $(Format-Size $sum)   Free space $freeText   ->  $folder"
        if ($null -ne $free -and $sum -gt $free) {
            Write-Warning 'This will not fit on the drive.'
            if ("$(Read-Host 'It will not fit. Download anyway? [y/N]')" -notmatch '^\s*y') { return 'skipped' }
        }
        elseif ("$(Read-Host 'Download? [Y/n]')" -match '^\s*n') { return 'skipped' }
        $files = @($old) + @($new)
    }

    $null = [IO.Directory]::CreateDirectory($folder)
    $lock = Lock-Folder $folder
    if (-not $lock) { Write-Warning "Another copy of this downloader is busy with $($Model.Name)."; return 'skipped' }
    try { $result = Save-Model $Model $folder $man $files }
    finally {
        $lock.Dispose()
        Remove-Item -LiteralPath (Join-Path $folder '_download.lock') -Force -ErrorAction SilentlyContinue
    }
    if ($result -eq 'ok') { $result = Complete-Place $Model $folder }
    if ($result -eq 'ok' -and $script:Archive -ne 'off' -and -not $script:Gui) {    # the window and the page do this in the background
        # The download itself is finished, so a problem here never counts as a failed download.
        try { Compress-Download $Model -Force:($script:Archive -eq 'always') } catch { Write-Warning "Not packed: $($_.Exception.Message)" }
    }
    return $result
}

function Save-Model($Model, [string]$Folder, $Old, $Files) {
    $isHf = $Model.Source -notmatch $NotHf
    $staging = Join-Path $Folder '.hfd'
    # Continue with the program that started it when its half-finished pieces are still there.
    $engine = $script:Downloader
    $why = if ($isHf -and $engine -eq 'hfd' -and (Get-Opt 'slowDrive') -ne 'same' -and (Get-EngineProxy) -notmatch '^socks5:') { Get-JoinProblem $Folder $Files } else { '' }
    $slowCurl = $why -and (Get-Opt 'slowDrive') -eq 'curl'
    if ($why -and -not $slowCurl -and -not (Get-Tool 'aria2c' -Offer)) { $why = '' }
    if ($why -and (Test-Path -LiteralPath $staging)) {
        # Only a little was fetched the other way: starting over is quicker than joining later.
        $there = [long](Get-ChildItem -LiteralPath $staging -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        if ($there -lt 0.1 * [long]($Files | Measure-Object -Property size -Sum).Sum) { Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue }
    }
    if ("$($Old.engine)" -eq 'hfd' -and (Test-Path -LiteralPath $staging)) { $engine = 'hfd' }
    elseif ($why) { $engine = $(if ($slowCurl) { 'curl' } else { 'files' }); Write-Host "Using $(if ($slowCurl) { 'curl' } else { 'aria2' }) for this one, because $why." }
    # Half-finished files from curl or aria2 are continued file by file, not thrown away.
    elseif ($engine -eq 'hfd' -and @(Get-ChildItem -LiteralPath $Folder -Recurse -File -Filter '*.partial' -ErrorAction SilentlyContinue).Count) { $engine = 'files' }
    $rev = @($Files | Where-Object { $_.rev } | Select-Object -First 1).rev
    if (-not $rev) { $rev = "$($Old.rev)" }

    $man = [pscustomobject]@{ name = $Model.Name; source = $Model.Source; status = 'downloading'; updated = ''
        engine = $engine; rev = "$rev"; downloaded = 0L; files = @($Files) }
    Save-Manifest $Folder $man
    $script:Have1 = 0L
    Write-Host 'Press P or Space to pause.'

    $stop = {
        param($status)
        $man.status = $status
        $checked = if ($script:Checks) { Receive-Check; [long]($script:Checks.Waiting.Values | Measure-Object -Sum).Sum } else { 0L }    # here, but the check was not over
        $man.downloaded = [long]($man.files | Where-Object { $_.done } | Measure-Object -Property size -Sum).Sum + $checked + [long]$script:Have1
        Save-Manifest $Folder $man
        return $status
    }
    if (Test-Pause) { return (& $stop 'paused') }

    if ($isHf -and $engine -eq 'hfd') {
        $exe = Get-Tool 'hfdownloader' -Offer
        if ($exe) {
            Write-Host 'Downloading with HuggingFaceModelDownloader.'
            if ($script:LimitMBps -gt 0 -and -not $script:GateOn) { Write-Host 'Note: the speed limit does not apply to this engine. Choose aria2 or curl to use it.' -ForegroundColor Yellow }
            $result = Invoke-Hfd $Model $man $Folder $exe
            if ($result -in 'paused', 'failed') { return (& $stop $result) }
            if ($result -eq 'unsupported') {
                Write-Host 'HuggingFaceModelDownloader cannot pick exactly these files, so fetching them one by one.'
                $man.engine = 'files'
            }
        }
    }

    $aria = $null
    if ($engine -ne 'curl' -and (Get-EngineProxy) -notmatch '^socks5:') { $aria = Get-Tool 'aria2c' -Offer:($engine -eq 'aria2') }
    if (@($man.files | Where-Object { -not $_.done }).Count) {
        Write-Host "Downloading file by file with $(if ($aria) { 'aria2' } else { 'curl' })."
    }

    $total = [long]($man.files | Measure-Object -Property size -Sum).Sum
    $before = 0L
    $i = 0
    New-Checks $Folder $man
    try {
        foreach ($file in $man.files) {
            $i++
            if (-not $file.done) {
                $script:Have1 = 0L
                Publish-File $file.path 0 $file.size 0 'active'
                if (Test-Pause) { return (& $stop 'paused') }
                $r = Get-OneFile $file $Folder $before $total "[file $i/$($man.files.Count)]" $aria -Later
                if ($r -eq 'check') {
                    $script:Have1 = 0L
                    $before += [long]$script:Checks.Waiting[$file.path]
                    continue
                }
                if ($r -ne 'ok') {
                    if ($r -eq 'failed') { Publish-File $file.path 0 $file.size 0 'waiting'; if (-not (Wait-Check)) { $r = 'paused' } }
                    return (& $stop $r)
                }
                $file.done = $true
                if (-not [long]$file.size) { $file.size = Get-Length (Join-Path $Folder $file.path) }    # the server did not say beforehand
                $script:Have1 = 0L
                Save-Manifest $Folder $man
            }
            $before += [long]$file.size
            Publish-File $file.path $file.size $file.size 0 'done'
            Publish-Progress $before $total 0
        }
        if (-not (Wait-Check)) { return (& $stop 'paused') }
        if ($script:Checks.Bad) { return (& $stop 'failed') }
    }
    finally { Stop-Check }
    if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue }
    $man.status = 'complete'
    $man.downloaded = $total
    Save-Manifest $Folder $man
    try { $null = Save-About $Model $Folder } catch { Write-Warning "Description and licence not saved: $($_.Exception.Message)" }    # the download itself is fine
    Write-Host "Done: $Folder" -ForegroundColor Green
    return 'ok'
}

# Downloads one list entry and never throws. Returns 'ok', 'paused', 'failed' or 'skipped'.
function Invoke-OneItem($Model) {
    while ($true) {
        try { return (Invoke-ModelDownload $Model) }
        catch {
            Write-Host ''
            Write-Warning "$($_.Exception.Message)"
            $net = Wait-Online
            if ($net -eq 'paused') { return 'paused' }
            if ($net -eq 'back') { continue }
            if ($_.Exception.Message -match '40[13]|429|rate limit') {
                if ($Model.Source.StartsWith('gh:')) { Write-Warning 'GitHub limits anonymous requests. Wait up to an hour, or get the file from the project page.' }
                elseif ($Model.Source -notmatch $NotHf) { Write-Warning "Accept the terms at $HF/$($Model.Source), then press T to enter a token." }
            }
            return 'failed'
        }
    }
}

# The text menu's queue: one after the other. The window and the web page use the download manager instead.
function Start-Queue($List) {
    $script:Queue = @($script:Queue + @($List | ForEach-Object { $_.Name }) | Select-Object -Unique)
    Save-Config
    Reset-Pause
    foreach ($model in $List) {
        while ($true) {
            $r = Invoke-OneItem $model
            if ($r -ne 'paused') { break }
            Write-Host "`nPaused. What you have so far is kept." -ForegroundColor Yellow
            $answer = "$(Read-Host 'Enter = back to menu (R resumes later), C = continue now')".Trim()
            if ($answer -ne 'c') { return }
            Reset-Pause
        }
        $script:Queue = @($script:Queue | Where-Object { $_ -ne $model.Name })
        Save-Config
    }
}

# Interrupted downloads first, then anything still waiting in the queue.
function Resume-Downloads {
    $started = @(Get-Downloads | Where-Object { $_.Status -ne 'complete' } | ForEach-Object { $_.Name })
    $names = @($started) + @($script:Queue) | Where-Object { $_ } | Select-Object -Unique
    $list = @(foreach ($n in $names) { $Models | Where-Object { $_.Name -eq $n } | Select-Object -First 1 })
    if (-not $list.Count) { Write-Host 'Nothing to resume.'; return }
    Write-Host ('Resuming: ' + (($list | ForEach-Object { "#$($_.No) $($_.Name)" }) -join ', '))
    Start-Queue $list
}

# ------------------------------------------------------------ packing finished downloads ------------------------------------------------------------
# Original weights (16-bit) shrink by roughly a quarter. GGUF files, Kiwix packs and installers hardly shrink at all,
# because they are compressed already. So a sample is tried first.
$PackWorthIt = 5    # percent

# How much smaller would these files get? Tries four pieces of the biggest file.
function Get-Saving([string]$Folder, $Files, [string]$Exe) {
    $big = $Files | Sort-Object { [long]$_.size } -Descending | Select-Object -First 1
    $path = Join-Path $Folder $big.path
    $sample = Join-Path $Folder '_sample.tmp'
    $packed = Join-Path $Folder '_sample.tmp.7z'
    try {
        $in = [IO.File]::OpenRead($path)
        $out = [IO.File]::Create($sample)
        try {
            $buffer = [byte[]]::new(8MB)
            foreach ($part in 0.15, 0.4, 0.65, 0.9) {
                $in.Position = [long]($in.Length * $part)
                $n = $in.Read($buffer, 0, $buffer.Length)
                $out.Write($buffer, 0, $n)
            }
        }
        finally { $in.Dispose(); $out.Dispose() }
        $r = Invoke-Watched -Exe $Exe -Arguments @('a', '-t7z', '-mx=9', '-y', $packed, $sample)
        if ($r.Paused) { return $null }
        if ($r.Code -ne 0) { throw '7-Zip could not pack the sample.' }
        return [math]::Max(0, [int][math]::Round(100 - 100 * (Get-Length $packed) / [math]::Max(1, (Get-Length $sample))))
    }
    finally { foreach ($p in $sample, $packed) { if ([IO.File]::Exists($p)) { [IO.File]::Delete($p) } } }
}

function Set-Packed($Man, [string]$Folder, [string]$Name) {
    $Man | Add-Member -NotePropertyName archive -NotePropertyValue $Name -Force
    Save-Manifest $Folder $Man
}

# Packs a finished download into one .7z file. The originals go only after 7-Zip has read the whole archive back.
function Compress-Download($Model, [switch]$Force) {
    $folder = Get-ModelFolder $Model.Name
    $man = Read-Manifest $folder
    if (-not $man -or $man.status -ne 'complete') { Write-Host "#$($Model.No) $($Model.Name): not downloaded yet."; return }
    if ($man.archive) { Write-Host "#$($Model.No) $($Model.Name): already packed."; return }
    $files = @($man.files | Where-Object { Assert-SafePath $_.path; [IO.File]::Exists((Join-Path $folder $_.path)) })
    if (-not $files.Count -or $files.Count -ne @($man.files).Count) { Write-Warning "$($Model.Name): some files are missing, so it is not packed. Use Verify."; return }
    $exe = Get-Tool '7zr' -Offer
    if (-not $exe) { Write-Warning 'Packing needs 7-Zip.'; return }
    $lock = Lock-Folder $folder
    if (-not $lock) { Write-Warning "$($Model.Name) is busy."; return }
    $temp = Join-Path $folder '_packing.7z'
    $list = Join-Path $folder '_packing.txt'
    try {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }    # left over from an interrupted run
        $saving = Get-Saving $folder $files $exe
        if ($null -eq $saving) { return }
        if ($saving -lt $PackWorthIt -and -not $Force) { Write-Host "$($Model.Name): packing would save only about $saving%, so it stays as it is."; return }
        $size = [long]($files | ForEach-Object { Get-Length (Join-Path $folder $_.path) } | Measure-Object -Sum).Sum
        $expected = [long]($size * (100 - $saving) / 100)
        $free = Get-FreeBytes $folder
        if ($null -ne $free -and $free -lt $expected * 1.05) { Write-Warning "$($Model.Name): packing needs about $(Format-Size $expected) free for a while. Not packed."; return }
        Write-Host "Packing $($Model.Name): $(Format-Size $size), expected about $saving% smaller. This takes a while."
        [IO.File]::WriteAllLines($list, [string[]]@($files | ForEach-Object { $_.path }))
        $tick = {
            $now = Get-Length $temp
            $percent = [int][math]::Min(99, 100 * $now / [math]::Max(1, $expected))
            Publish-File 'packing' $now $expected 0 'packing'
            Write-Status "[pack] $($Model.Name) about $percent%  [P] pause" $percent
        }
        $r = Invoke-Watched -Exe $exe -Arguments @('a', '-t7z', '-mx=9', '-m0=lzma2:d=64m', '-mmt=on', '-scsUTF-8', '-y', $temp, "@$list") -WorkingDirectory $folder -OnTick $tick
        if ($r.Paused) { Write-Host 'Packing stopped. The download is untouched.'; return }
        if ($r.Code -ne 0) { throw "7-Zip stopped with code $($r.Code): $($r.Tail | Select-Object -Last 1)" }
        Write-Host 'Checking the packed copy...'
        $r = Invoke-Watched -Exe $exe -Arguments @('t', '-y', $temp) -OnTick { Write-Status "[pack] checking $($Model.Name)  [P] pause" }
        if ($r.Paused) { Write-Host 'Packing stopped. The download is untouched.'; return }
        if ($r.Code -ne 0) { throw 'The packed copy did not pass its check. The download is untouched.' }
        $name = "$(Get-SafeName $Model.Name).7z"
        $packed = Get-Length $temp
        if ($packed -ge $size) { Write-Host "$($Model.Name): the packed copy is not smaller, so it stays as it is."; return }
        [IO.File]::Move($temp, (Join-Path $folder $name), $true)
        Set-Packed $man $folder $name
        foreach ($f in $files) { [IO.File]::Delete((Join-Path $folder $f.path)) }
        Write-Host ("Packed {0}: {1} -> {2}, {3:N0}% smaller." -f $Model.Name, (Format-Size $size), (Format-Size $packed), (100 - 100 * $packed / $size)) -ForegroundColor Green
    }
    finally {
        foreach ($p in $temp, $list) { if ([IO.File]::Exists($p)) { [IO.File]::Delete($p) } }
        $lock.Dispose()
        Remove-Item -LiteralPath (Join-Path $folder '_download.lock') -Force -ErrorAction SilentlyContinue
    }
}

# Unpacks it again and checks every file. The .7z goes only when all of them are right.
function Expand-Download($Model) {
    $folder = Get-ModelFolder $Model.Name
    $man = Read-Manifest $folder
    if (-not $man -or -not $man.archive) { Write-Host "#$($Model.No) $($Model.Name): not packed."; return }
    Assert-SafePath "$($man.archive)"
    $archive = Join-Path $folder $man.archive
    if (-not [IO.File]::Exists($archive)) { Write-Warning "$archive is missing."; return }
    $exe = Get-Tool '7zr' -Offer
    if (-not $exe) { Write-Warning 'Unpacking needs 7-Zip.'; return }
    $size = [long]($man.files | Measure-Object -Property size -Sum).Sum
    $free = Get-FreeBytes $folder
    if ($null -ne $free -and $free -lt $size * 1.02) { Write-Warning "Unpacking $($Model.Name) needs $(Format-Size $size) of free space."; return }
    $lock = Lock-Folder $folder
    if (-not $lock) { Write-Warning "$($Model.Name) is busy."; return }
    try {
        Write-Host "Unpacking $($Model.Name)..."
        $r = Invoke-Watched -Exe $exe -Arguments @('x', '-y', '-aoa', "-o$folder", $archive) -OnTick { Write-Status "[unpack] $($Model.Name)  [P] pause" }
        if ($r.Paused) { Write-Host 'Stopped. The packed copy is untouched.'; return }
        if ($r.Code -ne 0) { throw "7-Zip stopped with code $($r.Code). The packed copy is untouched." }
        foreach ($f in $man.files) {
            Assert-SafePath $f.path
            $path = Join-Path $folder $f.path
            if (-not [IO.File]::Exists($path) -or ($f.size -gt 0 -and (Get-Length $path) -ne $f.size)) { throw "$($f.path) did not come out right. The packed copy is untouched." }
            if ($f.sha256) {
                $hash = Get-Sha256 $path '[check]'
                if ($null -eq $hash) { Write-Host 'Stopped. The packed copy is untouched.'; return }
                if ($hash -ne $f.sha256) { throw "$($f.path) does not match its checksum. The packed copy is untouched." }
            }
        }
        Set-Packed $man $folder ''
        [IO.File]::Delete($archive)
        Write-Host "Unpacked: $folder" -ForegroundColor Green
    }
    finally {
        $lock.Dispose()
        Remove-Item -LiteralPath (Join-Path $folder '_download.lock') -Force -ErrorAction SilentlyContinue
    }
}

# ------------------------------------------------------------ tools for what you have downloaded ------------------------------------------------------------

# The folder and record of a finished download, or $null with a message.
function Get-Finished($Model) {
    $folder = Get-ModelFolder $Model.Name
    $man = Read-Manifest $folder
    if (-not $man -or $man.status -ne 'complete') { Write-Host "#$($Model.No) $($Model.Name): download it completely first."; return $null }
    if ($man.archive) { Write-Host "#$($Model.No) $($Model.Name): it is packed. Unpack it first."; return $null }
    return @{ Folder = $folder; Man = $man }
}

# Repair data (PAR2): lets a file be rebuilt if the drive damages part of it.
function Protect-Download($Model, [int]$Percent = 5) {
    $have = Get-Finished $Model
    if (-not $have) { return }
    $par2 = Get-Tool 'par2' -Offer
    if (-not $par2) { return }
    $names = @($have.Man.files | Where-Object { $_.size -gt 0 } | ForEach-Object { Assert-SafePath $_.path; $_.path })
    Get-ChildItem -LiteralPath $have.Folder -File -Filter '_repair*.par2' | Remove-Item -Force
    $bytes = [long]($have.Man.files | Measure-Object -Property size -Sum).Sum
    Write-Host "Making $Percent% repair data for $($Model.Name) (about $(Format-Size ($bytes * $Percent / 100))). P stops."
    $r = Invoke-Watched -Exe $par2 -WorkingDirectory $have.Folder -Arguments (@('create', "-r$Percent", '--', '_repair.par2') + $names) `
        -OnLine { param($line, $isError) if ($line -match '([\d.]+)%') { Write-Status "repair data $($Matches[1])%  [P] stop" ([int][double]::Parse($Matches[1], [cultureinfo]::InvariantCulture)) } }
    Write-Host ''
    if ($r.Paused -or $r.Code -ne 0) {
        Get-ChildItem -LiteralPath $have.Folder -File -Filter '_repair*.par2' | Remove-Item -Force
        if ($r.Paused) { Write-Host 'Stopped. Repair data cannot be resumed; run it again to start over.' }
        else { Write-Warning "par2 failed: $($r.Tail | Select-Object -Last 3)" }
        return
    }
    Write-Host "Repair data saved next to the files." -ForegroundColor Green
}

function Repair-Download($Model) {
    $have = Get-Finished $Model
    if (-not $have) { return }
    if (-not (Test-Path -LiteralPath (Join-Path $have.Folder '_repair.par2'))) { Write-Host "$($Model.Name): no repair data yet. Make it first (A $($Model.No))."; return }
    $par2 = Get-Tool 'par2' -Offer
    if (-not $par2) { return }
    $show = { param($line, $isError) if ($line -match '^(Target:|All files|Repair|You have|.*damaged|.*missing)') { Write-Host "  $line" } }
    $r = Invoke-Watched -Exe $par2 -WorkingDirectory $have.Folder -Arguments @('verify', '--', '_repair.par2') -OnLine $show
    if ($r.Paused) { Write-Host 'Stopped.'; return }
    if ($r.Code -eq 0) { Write-Host 'No damage found.' -ForegroundColor Green; return }
    if ($r.Code -ne 1) { Write-Warning 'The damage is more than the repair data can rebuild. Download the bad files again.'; return }
    if ("$(Read-Host 'Damage found and it can be repaired. Repair now? [y/N]')" -notmatch '^\s*y') { return }
    $r = Invoke-Watched -Exe $par2 -WorkingDirectory $have.Folder -Arguments @('repair', '--', '_repair.par2') -OnLine $show
    if ($r.Code -eq 0) { Write-Host 'Repaired.' -ForegroundColor Green } else { Write-Warning 'Repair did not finish.' }
}

# A Python new enough and old enough for ModelScan (it supports 3.9 to 3.12).
function Find-Python {
    $tries = @(@('py', '-3.12'), @('py', '-3.11'), @('py', '-3.10'), @('py', '-3.9'), @('python3.12'), @('python3.11'), @('python3'), @('python'))
    foreach ($t in $tries) {
        $cmd = @(Get-Command -Name $t[0] -CommandType Application -ErrorAction SilentlyContinue)
        if (-not $cmd.Count) { continue }
        $extra = @($t | Select-Object -Skip 1)
        try { $version = "$(& $cmd[0].Source @extra -c 'import sys; print(sys.version_info[0]*100+sys.version_info[1])' 2>$null)" } catch { continue }
        if ($version -match '^\d+$' -and [int]$version -ge 309 -and [int]$version -le 312) { return @{ Exe = $cmd[0].Source; Args = $extra } }
    }
    return $null
}

$ModelScanVersion = '0.8.8'

function Get-ModelScan {
    $venv = Join-Path $ToolDir 'modelscan-env'
    $exe = if ($IsWindows) { Join-Path $venv 'Scripts' 'modelscan.exe' } else { Join-Path $venv 'bin' 'modelscan' }
    if (Test-Path -LiteralPath $exe) { return $exe }
    $python = Find-Python
    if (-not $python) {
        Write-Warning 'ModelScan needs Python 3.9 to 3.12. Install 3.12 from https://www.python.org/downloads/ and try again.'
        return $null
    }
    if ("$(Read-Host 'Install ModelScan from pypi.org into its own folder? [Y/n]')" -match '^\s*n') { return $null }
    $null = [IO.Directory]::CreateDirectory($ToolDir)
    Write-Host 'Installing ModelScan (this can take a minute)...'
    $extra = @($python.Args)
    & $python.Exe @extra -m venv $venv | Out-Null
    if ($LASTEXITCODE) { Write-Warning 'Python could not make a folder for ModelScan.'; return $null }
    $py = if ($IsWindows) { Join-Path $venv 'Scripts' 'python.exe' } else { Join-Path $venv 'bin' 'python' }
    $r = Invoke-Watched -Exe $py -Arguments @('-m', 'pip', 'install', '--disable-pip-version-check', "modelscan==$ModelScanVersion")
    if ($r.Paused -or $r.Code -ne 0) {
        Remove-Item -LiteralPath $venv -Recurse -Force -ErrorAction SilentlyContinue
        Write-Warning 'ModelScan was not installed.'
        return $null
    }
    return $exe
}

# Looks for code hidden in pickle-style model files, which can run when a model is loaded.
function Test-UnsafeCode($Model) {
    $have = Get-Finished $Model
    if (-not $have) { return }
    $risky = @($have.Man.files | Where-Object { $_.path -match '\.(bin|pt|pth|ckpt|pkl|pickle|h5|keras|joblib|npy|npz)$' })
    $scripts = @($have.Man.files | Where-Object { $_.path -like '*.py' })
    if ($scripts.Count) { Write-Warning "$($Model.Name) includes $($scripts.Count) Python script(s). A scanner does not judge those; run them only if you trust the author." }
    if (-not $risky.Count) { Write-Host "$($Model.Name): no pickle-type files to scan." -ForegroundColor Green; return }
    $scan = Get-ModelScan
    if (-not $scan) { return }
    Write-Host "Scanning $($Model.Name) ($($risky.Count) file(s) can carry code)..."
    # Run from the tools folder, so a settings file that came with a download cannot switch checks off.
    $r = Invoke-Watched -Exe $scan -WorkingDirectory $ToolDir -Arguments @('-p', $have.Folder) -Environment @{ PYTHONUTF8 = '1'; NO_COLOR = '1' } `
        -OnLine { param($line, $isError) if (-not $isError -and $line.Trim()) { Write-Host "  $line" } }
    if ($r.Paused) { Write-Host 'Stopped.'; return }
    switch ($r.Code) {
        0 { Write-Host "$($Model.Name): ModelScan found nothing unsafe." -ForegroundColor Green }
        1 { Write-Warning "$($Model.Name): ModelScan found something unsafe. Do not load these files." }
        3 { Write-Host "$($Model.Name): nothing here that ModelScan can read." }
        default { Write-Warning "$($Model.Name): the scan did not finish (code $($r.Code))." }
    }
}

# Which language models would run on a graphics card, according to llmfit.
function Show-Fit {
    $llmfit = Get-Tool 'llmfit' -Offer
    if (-not $llmfit) { return }
    $memory = "$(Read-Host 'Graphics card memory in GB, for example 24 (Enter = detect this PC)')".Trim()
    $arguments = @()
    if ($memory) {
        if ($memory -notmatch '^\d{1,4}$') { Write-Warning 'Type a whole number of GB.'; return }
        $arguments += "--memory=${memory}G"
    }
    $arguments += @('--json', 'fit', '--perfect', '-n', '20')
    $text = [System.Text.StringBuilder]::new()
    $r = Invoke-Watched -Exe $llmfit -Arguments $arguments -OnLine { param($line, $isError) if (-not $isError) { $null = $text.AppendLine($line) } }
    if ($r.Paused) { Write-Host 'Stopped.'; return }
    try { $models = @(($text.ToString() | ConvertFrom-Json).models) }
    catch { Write-Warning "llmfit did not answer as expected. $($r.Tail | Select-Object -Last 3)"; return }
    Write-Host "`nLanguage models llmfit rates a perfect fit (speeds are its estimates):"
    foreach ($m in $models) {
        Write-Host ('  {0}  [{1}, uses {2:N0}% of the memory, about {3:N0} tokens/s]' -f $m.name, $m.best_quant, $m.utilization_pct, $m.estimated_tps)
    }
    if (-not $models.Count) { Write-Host '  none' }
}

# Checks that every entry in the table still exists and still has the files it names.
function Test-Links($List = $Models) {
    Reset-Pause
    $bad = 0
    $i = 0
    foreach ($m in $List) {
        $i++
        if (Test-Pause) { Write-Host 'Stopped.'; return }
        Write-Status "checking links $i/$($List.Count)  [P] stop" ([int](100 * $i / $List.Count))
        $problem = ''
        try {
            if ($m.Source -match '^(zim|file|dir):') { $null = Get-Plan $m }
            elseif ($m.Source.StartsWith('osx:')) { $null = Invoke-WebRequest -Uri 'https://openstax.org/subjects' -Method Head -TimeoutSec 30 }
            elseif ($m.Source.StartsWith('data:')) { $null = Invoke-Hf "$HF/api/datasets/$($m.Source.Substring(5))" }
            elseif ($m.Source.StartsWith('gh:') -or $m.Source.StartsWith('web:')) {
                $url = if ($m.Source.StartsWith('gh:')) { "https://github.com/$($m.Source.Substring(3))" } else { $m.Source.Substring(4) }
                try {
                    $r = Invoke-WebRequest -Uri $url -Method Head -TimeoutSec 30
                    $final = "$($r.BaseResponse.RequestMessage.RequestUri)"
                    if ($m.Source.StartsWith('gh:') -and $final -and $final.TrimEnd('/') -ne $url) { $problem = "moved to $final" }
                }
                catch {
                    # Some sites refuse scripts but open fine in a browser.
                    if ([int]$_.Exception.Response.StatusCode -notin 403, 429) { throw }
                }
            }
            else {
                # Hugging Face allows only so many requests per five minutes; wait and try again when it says so.
                for ($try = 1; ; $try++) {
                    try { $paths = @(Get-HfTree $m.Source 'main' | ForEach-Object { $_.path }); break }
                    catch {
                        if ([int]$_.Exception.Response.StatusCode -ne 429 -or $try -gt 6) { throw }
                        Write-Status "Hugging Face asked for a pause; waiting a minute ($i/$($List.Count))" ([int](100 * $i / $List.Count))
                        Start-Sleep -Seconds 60
                    }
                }
                foreach ($p in ($m.Files -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('!') })) {
                    if (-not @($paths | Where-Object { $_ -like $p }).Count) { $problem += "no file matches '$p'; " }
                }
            }
        }
        catch { $problem = $_.Exception.Message }
        if ($problem) { $bad++; Write-Host ''; Write-Warning "#$($m.No) $($m.Name): $problem" }
    }
    Write-Host ''
    if ($bad) { Write-Host "$bad of $($List.Count) entries have a problem." } else { Write-Host "All $($List.Count) entries are reachable." -ForegroundColor Green }
}

function Set-Downloader([string]$Choice) {
    $script:Downloader = switch -Regex ($Choice) { '^(1|hfd)' { 'hfd' } '^(2|aria)' { 'aria2' } '^(3|curl)' { 'curl' } default { $script:Downloader } }
    Save-Config
    Write-Host "Download engine: $($EngineNames[$script:Downloader])"
}

# ------------------------------------------------------------ my PC, fit, trust, speed limit, start time, import, updates ------------------------------------------------------------

$HwPath = Join-Path $HOME '.ai-model-downloader-hw.json'
$script:Hw = $null          # @{ name; vramGB; ramGB; source; detected }
$script:LimitMBps = 0.0     # 0 = no limit
$script:StartAt = $null     # a [datetime], used by the text menu

# PC detector. Kept free of the rest of the script on purpose: the web page offers the same code as a small file to run.
#region HWDETECT
function Get-HardwareInfo {
    $found = [System.Collections.Generic.List[object]]::new()
    $isWin = ($env:OS -eq 'Windows_NT')
    function Get-Vendor([string]$Name) {
        if ($Name -match 'NVIDIA|GeForce|GTX|RTX|Quadro|Tesla') { return 'NVIDIA' }
        if ($Name -match 'AMD|Radeon|Instinct') { return 'AMD' }
        if ($Name -match 'Intel|Arc\b|UHD|Iris') { return 'Intel' }
        if ($Name -match 'Apple') { return 'Apple' }
        return ''
    }
    function Add-Gpu($List, [string]$Name, [double]$Gb, [string]$Source, $More) {
        $Name = ($Name -replace '[^\x20-\x7E]', '').Trim()
        if (-not $Name -or $Name.Length -gt 120 -or $Name -match 'Basic Render|Remote Display|DisplayLink|USB Device|Virtual|Mirror|Parsec|Indirect') { return }
        # The driver's own tool lists every card once, so two equal cards there really are two.
        if (-not $More) { foreach ($g in $List) { if ($g.name -eq $Name) { if ($g.vramGB -le 0 -and $Gb -gt 0) { $g.vramGB = $Gb; $g.source = $Source }; return } } }
        $card = [ordered]@{ name = $Name; vramGB = [math]::Round($Gb, 1); vendor = (Get-Vendor $Name); source = $Source }
        if ($More) { foreach ($k in $More.Keys) { $card[$k] = $More[$k] } }
        $List.Add($card)
    }

    # 1. NVIDIA: the driver's own tool gives the exact name and memory.
    $exe = $null
    $cmd = Get-Command -Name 'nvidia-smi' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { $exe = $cmd.Source }
    elseif ($isWin) {
        foreach ($p in (Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'), (Join-Path $env:ProgramFiles 'NVIDIA Corporation\NVSMI\nvidia-smi.exe')) {
            if ($p -and (Test-Path -LiteralPath $p)) { $exe = $p; break }
        }
    }
    if ($exe) {
        try {
            $psi = [System.Diagnostics.ProcessStartInfo]::new($exe)
            $psi.Arguments = '--query-gpu=name,memory.total,memory.free,driver_version,pcie.link.gen.max,pcie.link.width.max --format=csv,noheader,nounits'
            $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.CreateNoWindow = $true
            $proc = [System.Diagnostics.Process]::Start($psi)
            $task = $proc.StandardOutput.ReadToEndAsync()
            if ($proc.WaitForExit(15000)) {
                foreach ($line in ("$($task.Result)" -split "`r?`n")) {
                    $v = @("$line" -split ',' | ForEach-Object { $_.Trim() })
                    if ($v.Count -lt 2 -or $v[1] -notmatch '^\d{3,7}$') { continue }
                    $more = @{ driver = $(if ("$($v[3])" -match '^[\d.]+$') { $v[3] } else { '' }); freeGB = $(if ("$($v[2])" -match '^\d+$') { [math]::Round([double]$v[2] / 1024, 1) } else { 0 }) }
                    if ("$($v[4])" -match '^\d$' -and "$($v[5])" -match '^\d+$') { $more.pcie = "PCI Express $($v[4]) x$($v[5])" }
                    Add-Gpu $found $v[0] ([double]$v[1] / 1024) 'nvidia-smi' $more
                }
            }
            else { try { $proc.Kill() } catch { } }
            $proc.Dispose()
        }
        catch { }
    }

    # 2. Windows: the display driver records the memory size of every adapter in the registry (works for AMD and Intel, and for cards over 4 GB).
    if ($isWin) {
        # The registry also remembers cards that were taken out, so only the ones Windows shows now count.
        $present = @(try { Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop } catch { })
        try {
            $key = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
            foreach ($k in Get-ChildItem -LiteralPath $key -ErrorAction SilentlyContinue) {
                if ($k.PSChildName -notmatch '^\d{4}$') { continue }
                $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
                $name = "$($p.DriverDesc)"
                if (-not $name -or ($present.Count -and @($present | ForEach-Object { "$($_.Name)" }) -notcontains $name)) { continue }
                $mem = $p.'HardwareInformation.qwMemorySize'
                if ($null -eq $mem) { $mem = $p.'HardwareInformation.MemorySize' }
                $bytes = 0.0
                if ($mem -is [byte[]] -and $mem.Length -ge 8) { $bytes = [double][BitConverter]::ToInt64($mem, 0) }
                elseif ($mem -is [byte[]] -and $mem.Length -ge 4) { $bytes = [double][BitConverter]::ToUInt32($mem, 0) }
                elseif ($null -ne $mem) { $bytes = [double]$mem }
                Add-Gpu $found $name ($bytes / 1GB) 'registry'
            }
        }
        catch { }
        # 3. Any adapter Windows lists that is still missing (memory then unknown).
        foreach ($v in $present) {
            Add-Gpu $found "$($v.Name)" 0 'windows'
            foreach ($g in $found) { if ($g.name -eq "$($v.Name)" -and -not $g.driver -and $v.DriverVersion) { $g.driver = "$($v.DriverVersion)" } }
        }
    }

    # Processor
    $cpu = $null; $npu = @()
    try {
        if ($isWin) {
            $chips = @(Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop)
            if ($chips.Count) {
                $cpu = [ordered]@{ name = "$($chips[0].Name)"; cores = [int]($chips | Measure-Object NumberOfCores -Sum).Sum; threads = [int]($chips | Measure-Object NumberOfLogicalProcessors -Sum).Sum
                    ghz = [math]::Round($chips[0].MaxClockSpeed / 1000, 1); l3MB = [int](($chips | Measure-Object L3CacheSize -Sum).Sum / 1024) }
            }
            $npu = @(Get-CimInstance -ClassName Win32_PnPEntity -Filter "PNPClass='ComputeAccelerator'" -ErrorAction SilentlyContinue | ForEach-Object { "$($_.Name)" } | Select-Object -Unique -First 3)
        }
        elseif (Test-Path -LiteralPath '/proc/cpuinfo') {
            $text = [IO.File]::ReadAllText('/proc/cpuinfo')
            $all = [regex]::Matches($text, '(?m)^processor\s*:').Count
            $cores = @([regex]::Matches($text, '(?ms)^physical id\s*:\s*(\d+).*?^core id\s*:\s*(\d+)') | ForEach-Object { "$($_.Groups[1].Value)/$($_.Groups[2].Value)" } | Select-Object -Unique).Count
            if ($text -match '(?m)^model name\s*:\s*(.+)$') { $cpu = [ordered]@{ name = $Matches[1]; cores = $(if ($cores) { $cores } else { $all }); threads = $all; ghz = 0; l3MB = 0 } }
        }
    }
    catch { }
    if ($cpu) {
        $cpu.name = ($cpu.name -replace '[^\x20-\x7E]', '' -replace '\((R|TM)\)', '' -replace '\s+(CPU\s+)?@.*$', '' -replace '\s{2,}', ' ').Trim()
        $cpu.features = @()
        $cpu.checked = $false
        foreach ($pair in @(@('AVX2', 'Avx2'), @('AVX-512', 'Avx512F'), @('AVX-VNNI', 'AvxVnni'))) {
            $type = "System.Runtime.Intrinsics.X86.$($pair[1])" -as [type]
            if ($type) { $cpu.checked = $true; if ($type::IsSupported) { $cpu.features += $pair[0] } }
        }
    }

    # Computer memory
    $ram = 0.0; $modules = $null
    if ($isWin) {
        try {
            $sticks = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop)
            if ($sticks.Count) {
                $names = @{ 24 = 'DDR3'; 26 = 'DDR4'; 30 = 'LPDDR4'; 34 = 'DDR5'; 35 = 'LPDDR5' }
                $modules = [ordered]@{ type = "$($names[[int]$sticks[0].SMBIOSMemoryType])"; speed = [int]($sticks | Measure-Object ConfiguredClockSpeed -Minimum).Minimum; sticks = $sticks.Count
                    sizes = @($sticks | ForEach-Object { [int][math]::Round($_.Capacity / 1GB) }); maker = "$($sticks[0].Manufacturer)".Trim(); slots = 0; freeGB = 0 }
                $modules.slots = [int](Get-CimInstance -ClassName Win32_PhysicalMemoryArray -ErrorAction Stop | Measure-Object MemoryDevices -Sum).Sum
            }
        }
        catch { }
    }
    $freeRam = 0.0
    try {
        if ($isWin) { $freeRam = [double](Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).FreePhysicalMemory / 1MB }
        elseif ((Get-Content -LiteralPath '/proc/meminfo' -Raw) -match 'MemAvailable:\s+(\d+) kB') { $freeRam = [double]$Matches[1] / 1MB }
    }
    catch { }
    if (-not $modules) { $modules = [ordered]@{ type = ''; speed = 0; sticks = 0; sizes = @(); maker = ''; slots = 0; freeGB = 0 } }
    $modules.freeGB = [math]::Round($freeRam, 1)
    try {
        if ($isWin) { $ram = [double](Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory / 1GB }
        elseif (Test-Path -LiteralPath '/proc/meminfo') {
            $m = Select-String -Path '/proc/meminfo' -Pattern '^MemTotal:\s+(\d+) kB' | Select-Object -First 1
            if ($m) { $ram = [double]$m.Matches[0].Groups[1].Value / 1MB }
        }
    }
    catch { }

    # Drives: free and total space of every fixed disk
    $disks = [System.Collections.Generic.List[object]]::new()
    try {
        if ($isWin) {
            foreach ($d in Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop) {
                if ($d.Size -gt 1GB) { $disks.Add([ordered]@{ name = "$($d.DeviceID)"; freeGB = [math]::Round($d.FreeSpace / 1GB, 1); totalGB = [math]::Round($d.Size / 1GB, 1) }) }
            }
        }
        else {
            foreach ($d in [System.IO.DriveInfo]::GetDrives()) {
                if ($d.IsReady -and $d.DriveType -eq 'Fixed' -and $d.TotalSize -gt 1GB -and $d.Name -notmatch '^/(proc|sys|dev|run|snap)') { $disks.Add([ordered]@{ name = "$($d.Name)"; freeGB = [math]::Round($d.AvailableFreeSpace / 1GB, 1); totalGB = [math]::Round($d.TotalSize / 1GB, 1) }) }
            }
        }
    }
    catch { }

    $best = $null
    foreach ($g in $found) { if (-not $best -or $g.vramGB -gt $best.vramGB) { $best = $g } }
    [ordered]@{
        gpus = @($found); ramGB = [math]::Round($ram, 1); best = $best; disks = @($disks); cpu = $cpu; npu = $npu; ram = $modules
        detectedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm'); tool = 'Get-HardwareInfo 3'
    }
}
#endregion HWDETECT

# Enough known about this PC to rate the models?
function Test-HwKnown { [bool]($script:Hw -and ($script:Hw.vramGB -gt 0 -or $script:Hw.cpuOnly)) }
# Not read yet, or read by an older version that did not look at the processor
function Test-HwStale { -not $script:Hw -or (-not $script:Hw.cpu -and $script:Hw.source -ne 'typed') }

# What is built in. Windows keeps a little for itself (and for graphics in the processor), so it reports less than that.
function Get-RamSize { $all = [double](@($script:Hw.ram.sizes) | Measure-Object -Sum).Sum; if ($script:Hw.source -ne 'typed' -and $all -ge $script:Hw.ramGB) { $all } else { [double]$script:Hw.ramGB } }

# What was found, in words: a list of sections, each with a title and lines. Used by the window, the page and the text menu.
function Get-PcReport {
    $hw = $script:Hw
    if (-not $hw) { return }
    $section = { param($Id, $Title, $Lines) [pscustomobject]@{ id = $Id; title = $Title; lines = @($Lines | Where-Object { $_ }) } }
    $cards = @($hw.gpus | Where-Object { $_ })
    if (-not $cards.Count -and $hw.vramGB -gt 0) { $cards = @(@{ name = $hw.name; vramGB = $hw.vramGB }) }
    $lines = foreach ($g in $cards) {
        "$($g.name)"
        $(if ($g.vramGB -gt 0) { "{0:0.#} GB video memory{1}" -f $g.vramGB, $(if ($g.freeGB -gt 0) { ', {0:0.#} GB free when read' -f $g.freeGB }) } else { 'Windows did not say how much video memory it has' })
        $(if ($g.driver) { "Driver $($g.driver)$(if ($g.pcie) { ", $($g.pcie)" })" })
    }
    if ($hw.source -eq 'typed') { $lines = @($lines) + ('Used for the ratings, typed by you: {0:0.#} GB video memory' -f $hw.vramGB) }
    & $section 'gpu' 'Graphics' $(if ($lines) { $lines } else { 'No graphics card found' })
    $c = $hw.cpu
    & $section 'cpu' 'Processor' $(if ($c) {
            "$($c.name)"
            "$($c.cores) cores, $($c.threads) threads$(if ($c.ghz -gt 0) { ', {0:0.0} GHz base' -f $c.ghz })$(if ($c.l3MB -gt 0) { ', {0:N0} MB L3 cache' -f $c.l3MB })"
            $(if ($c.features) { "Fast maths: $(@($c.features) -join ', ')" })
            foreach ($n in @($hw.npu)) { if ($n) { "AI processor: $n" } }
        } else { 'Not read yet' })
    $r = $hw.ram
    & $section 'ram' 'Computer memory' @(('{0:N0} GB{1}{2}' -f (Get-RamSize), $(if ($r.type) { " $($r.type)" }), $(if ($r.speed -gt 0) { ", $($r.speed) MT/s" })), $(if ($r.sticks -gt 0) {
                $groups = @($r.sizes | Group-Object | ForEach-Object { "$($_.Count) x $($_.Name) GB" })
                "Modules: $($groups -join ' + ')$(if ($r.slots -ge $r.sticks) { ", $($r.sticks) of $($r.slots) slots used" })"
            }), $(if ($r.freeGB -gt 0) { '{0:0.#} GB free when read' -f $r.freeGB }))
    & $section 'disk' 'Drives' @(foreach ($d in @($hw.disks)) { if ($d) { '{0}  {1:N0} GB free of {2:N0} GB' -f $d.name, $d.freeGB, $d.totalGB } })
    & $section 'tips' 'What this means' @(
        $(if ($hw.cpuOnly) { 'Models run on the processor only. That works, but slowly: pick models of a few GB. Up to about {0:N0} GB of files fits in memory.' -f (0.75 * $hw.ramGB) }
            elseif ($hw.vramGB -gt 0) { 'Models with files up to about {0:N0} GB run entirely on the graphics card, which is fast. With computer memory helping, up to about {1:N0} GB, slower.' -f [math]::Max(0, [math]::Floor(($hw.vramGB - 1.5) / 1.12)), [math]::Floor($hw.vramGB + 0.75 * $hw.ramGB) }
            else { 'The video memory is not known, so the models cannot be rated. Type it by hand.' })
        $(if ($cards.Count -gt 1 -and @($cards | Where-Object { $_.vramGB -ge 4 }).Count -gt 1) { 'You have {0} cards with {1:N0} GB together. The ratings use the largest one; llama.cpp and vLLM can spread one model over several cards.' -f $cards.Count, ($cards | ForEach-Object { [double]$_.vramGB } | Measure-Object -Sum).Sum })
        $(if ($c.cores -gt 0) { "When a program asks for threads, start with $($c.cores), one for each core." })
        $(if ($c -and $c.checked -and @($c.features) -notcontains 'AVX2') { 'This processor has no AVX2, so some AI programs will not start on it or are very slow.' })
        $(if ($r.freeGB -gt 0 -and $hw.ramGB -gt 0 -and $r.freeGB -lt 0.35 * $hw.ramGB) { 'Much of the computer memory is in use right now. Close other programs before you load a big model.' })
        $(if ($r.sticks -eq 1) { 'There is only one memory module. A second, equal one usually makes the processor part of a model clearly faster.' }))
}

function ConvertTo-Hardware($Info) {
    if (-not $Info -or (-not $Info.best -and -not $Info.cpu)) { return $null }
    $vram = [double]$Info.best.vramGB; $ram = [double]$Info.ramGB
    if ($vram -lt 0 -or $vram -gt 2048 -or $ram -lt 0 -or $ram -gt 8192) { return $null }
    # Graphics built into the processor borrow computer memory, so they count as processor only.
    $built = $Info.best -and (($vram -gt 0 -and $vram -lt 2 -and $Info.best.vendor -in 'Intel', 'AMD') -or "$($Info.best.name)" -match '^AMD Radeon(\s*\(TM\))?( Vega \d+)? Graphics$')
    @{ name = $(if ($Info.best) { "$($Info.best.name)" } else { 'No graphics card' }); vramGB = $vram; ramGB = $ram; source = "$($Info.best.source)"; detected = "$($Info.detectedAt)"
        cpuOnly = [bool]($built -or -not $Info.best); gpus = @($Info.gpus); cpu = $Info.cpu; npu = @($Info.npu); ram = $Info.ram; disks = @($Info.disks) }
}

function Read-Hardware {
    $script:Hw = $null
    if (-not (Test-Path -LiteralPath $HwPath)) { return }
    try {
        $j = Get-Content -LiteralPath $HwPath -Raw | ConvertFrom-Json
        $vram = [double]$j.vramGB; $ram = [double]$j.ramGB
        if ($vram -ge 0 -and $vram -le 2048 -and $ram -ge 0 -and $ram -le 8192) {
            $script:Hw = @{ name = "$($j.name)"; vramGB = $vram; ramGB = $ram; source = "$($j.source)"; detected = "$($j.detected)"; cpuOnly = [bool]$j.cpuOnly
                gpus = @($j.gpus | Where-Object { $_ }); cpu = $j.cpu; npu = @($j.npu | Where-Object { $_ }); ram = $j.ram; disks = @($j.disks | Where-Object { $_ }) }
        }
    }
    catch { }
}

function Save-Hardware {
    if ($script:Hw) { Write-Safely $HwPath ($script:Hw | ConvertTo-Json -Depth 5) }
}

function Get-HardwareText {
    if (-not $script:Hw) { return 'Graphics card and processor not read yet.' }
    $v = if ($script:Hw.cpuOnly) { '' } elseif ($script:Hw.vramGB -gt 0) { "{0:N0} GB video memory, " -f $script:Hw.vramGB } else { 'video memory unknown, ' }
    $text = "$($script:Hw.name)`n$(if ($script:Hw.cpu.name) { "$($script:Hw.cpu.name)`n" })$v{0:N0} GB computer memory" -f (Get-RamSize)
    $free = Get-FreeBytes $script:Root
    if ($null -ne $free) { $text += "`n{0:N0} GB free on the download drive" -f ($free / 1GB) }
    $text
}

# True when the model's files are bigger than the free space on the download drive (false when that is unknown).
$script:MostFree = $null; $script:MostFreeAt = [DateTime]::MinValue
function Get-MostFree {    # on the drive with the most room; asked at most every two seconds
    if (([DateTime]::UtcNow - $script:MostFreeAt).TotalSeconds -gt 2) {
        $all = @(foreach ($r in Get-Roots) { Get-FreeBytes $r })
        $script:MostFree = if ($all.Count) { ($all | Measure-Object -Maximum).Maximum } else { $null }
        $script:MostFreeAt = [DateTime]::UtcNow
    }
    $script:MostFree
}
function Test-NoSpace($m) {
    if ($m.GB -eq '-') { return $false }
    $free = Get-MostFree
    if ($null -eq $free) { return $false }
    return ([double]$m.GB * 1e9 * 1.01) -gt $free
}

# Reads the graphics card and memory of this PC and remembers them.
function Update-Hardware {
    Write-Host 'Reading your graphics card, processor and memory...'
    $info = Get-HardwareInfo
    $hw = ConvertTo-Hardware $info
    if (-not $hw) { Write-Warning 'No graphics card found. Type its memory by hand:  HW 24 64  (video GB, computer GB).'; return }
    if ($hw.vramGB -le 0 -and -not $hw.cpuOnly) { Write-Warning 'Windows did not say how much video memory it has. Type it:  HW 24' }
    $script:Hw = $hw
    Save-Hardware
    foreach ($s in Get-PcReport) { if ($s.lines.Count) { Write-Host "$($s.title)" -ForegroundColor Cyan; foreach ($l in $s.lines) { Write-Host "  $l" } } }
}

function Set-HardwareByHand([string]$Text) {
    $n = @("$Text" -split '[\s,]+' | Where-Object { $_ })
    if ($n.Count -lt 1 -or $n.Count -gt 2 -or @($n | Where-Object { $_ -notmatch '^\d{1,4}(\.\d)?$' }).Count) { Write-Warning 'Type up to two numbers, for example:  HW 24 64  (video memory GB, computer memory GB).'; return $false }
    $vram = [double]$n[0]; $ram = if ($n.Count -gt 1) { [double]$n[1] } elseif ($script:Hw) { [double]$script:Hw.ramGB } else { 0.0 }
    $name = if ($script:Hw) { $script:Hw.name } else { 'My graphics card' }
    $old = $script:Hw
    $script:Hw = @{ name = $name; vramGB = $vram; ramGB = $ram; source = 'typed'; detected = (Get-Date).ToString('yyyy-MM-dd HH:mm'); cpuOnly = $vram -le 0 -and [bool]$old.cpuOnly }
    if ($old) { foreach ($k in 'gpus', 'cpu', 'npu', 'ram', 'disks') { $script:Hw[$k] = $old[$k] } }
    Save-Hardware
    return $true
}

# 'gpu' = fits the graphics card, 'ram' = needs some of it in computer memory (slower), 'big' = too big, '' = unknown.
function Get-Fit($m) {
    if ($m.GB -eq '-' -or ($m.Kind -and $m.Kind -ne 'model') -or -not (Test-HwKnown)) { return '' }
    $gb = [double]$m.GB
    if ($gb * 1.12 + 1.5 -le $script:Hw.vramGB) { return 'gpu' }
    if ($gb -le $script:Hw.vramGB + 0.75 * $script:Hw.ramGB) { return 'ram' }
    'big'
}

function Get-FitText($m, [switch]$Long) {
    $note = ''
    if (Test-NoSpace $m) { $note = if ($Long) { '. Not enough free disk space for the download' } else { ' no disk' } }
    $base = Get-FitTextBase $m $Long
    if (-not $base -and $note -and -not $Long) { return $note.Trim() }
    "$base$note"
}
function Get-FitTextBase($m, $Long) {
    switch (Get-Fit $m) {
        'gpu' { if ($Long) { 'Fits your graphics card' } else { 'fits GPU' } }
        'ram' {
            if ($script:Hw.cpuOnly) { if ($Long) { 'Runs on the processor only (slow)' } else { 'CPU only' } }
            elseif ((Get-RamShare $m) -gt $RamShareYellowMax) { if ($Long) { 'Mostly in computer memory (very slow)' } else { 'mostly RAM' } }
            else { if ($Long) { 'Needs some computer memory too (slower)' } else { 'needs RAM' } }
        }
        'big' { if ($Long) { 'Too big for this PC' } else { 'too big' } }
        default { '' }
    }
}

# How much of the model would sit in computer memory instead of on the graphics card: 0 (all on the card) to 1.
function Get-RamShare($m) {
    if ($script:Hw.cpuOnly) { return 0.5 }
    if ($m.GB -eq '-' -or -not (Test-HwKnown)) { return 0.0 }
    $need = [double]$m.GB * 1.12 + 1.5
    [math]::Max(0.0, [math]::Min(1.0, ($need - $script:Hw.vramGB) / $need))
}

# Traffic light for this PC, from the graphics card, computer memory and free disk space checks.
#   green  = should run well (fits the graphics card, room on the drive)
#   yellow = medium (part of it sits in computer memory, so it is slower)
#   red    = poor or will not work (too big, mostly in computer memory, or no room on the drive)
#   ''     = not rated (programs, or this PC has not been read yet)
$RamShareYellowMax = 0.5    # more than this share in computer memory turns yellow into red
$RatingColor = @{ green = 'Green'; yellow = 'Yellow'; red = 'Red' }
function Get-Rating($m) {
    if ($m.GB -eq '-' -or ($m.Kind -and $m.Kind -ne 'model') -or -not (Test-HwKnown)) { return '' }
    if (Test-NoSpace $m) { return 'red' }
    switch (Get-Fit $m) {
        'gpu' { return 'green' }
        'ram' { if ((Get-RamShare $m) -le $RamShareYellowMax) { return 'yellow' } else { return 'red' } }
        'big' { return 'red' }
    }
    return ''
}

function Get-RatingText($m) {
    $rating = Get-Rating $m
    if (-not $rating) { return '' }
    $fit = Get-Fit $m
    $why = if (Test-NoSpace $m) { 'not enough free space on the download drive' }
    elseif ($fit -eq 'big') { 'too big for this graphics card and computer memory together' }
    elseif ($fit -eq 'ram' -and $script:Hw.cpuOnly) { 'it would run on the processor only, so it is slow' }
    elseif ($fit -eq 'ram') { '{0:N0}% of it would sit in computer memory, so it is slower' -f (100 * (Get-RamShare $m)) }
    else { 'fits your graphics card' }
    switch ($rating) {
        'green' { return "Green, should run well: $why" }
        'yellow' { return "Yellow, medium: $why" }
        default { return "Red, poor or will not work: $why" }
    }
}

# Who made it. A guide only: it is worked out from the owner name and the download count, not from a scan.
$TrustedOwners = @('Qwen', 'google', 'meta-llama', 'facebook', 'microsoft', 'deepseek-ai', 'mistralai', 'openai', 'nvidia', 'black-forest-labs', 'stabilityai', 'Lightricks', 'tencent', 'BAAI', 'allenai', 'apple', 'HuggingFaceTB', 'CohereLabs', 'MiniMaxAI', 'stepfun-ai', 'ByteDance-Seed', 'zai-org', 'moonshotai', 'Wan-AI', 'briaai', 'Comfy-Org', 'openbmb', 'XiaomiMiMo', 'fishaudio', 'k2-fsa', 'intfloat', 'sentence-transformers', 'Systran', 'pyannote', 'CIDAS', 'lerobot', 'openvla', 'depth-anything', 'Ultralytics', 'ibm-granite', 'LGAI-EXAONE', 'krea', 'HiDream-ai', 'rhasspy', 'SWivid', 'PramaLLC', 'TencentARC', 'distil-whisper', 'ByteDance', 'Alibaba-NLP', 'jinaai', 'nomic-ai', 'internlm', 'THUDM', 'baidu')
$QuantMakers = @('unsloth', 'bartowski', 'lmstudio-community', 'mradermacher', 'ggml-org', 'QuantFactory')

function Get-Trust($m) {
    if ($m.Source -match '^(gh|web):') { return 'Project page' }
    if ($m.Source -match $NotHf) { return 'Public source' }
    $owner = ($m.Source -split '/')[0]
    if ($owner -in $TrustedOwners) { return 'Official maker' }
    if ($owner -in $QuantMakers) { return 'Known quantiser' }
    if ($m.Dl30 -ge 100000) { return 'Popular' }
    'Community, unvetted'
}

# ---- speed limit
function Set-SpeedLimit([string]$Text) {
    $t = "$Text".Trim().ToLower()
    if ($t -in 'off', 'none', '0', 'no') { $script:LimitMBps = 0.0 }
    elseif ($t -match '^(\d{1,4}(?:\.\d)?)\s*(m|mb|mb/s)?$' -and [double]$Matches[1] -ge 0.5) { $script:LimitMBps = [double]$Matches[1] }
    else { Write-Warning 'Type a speed in MB per second, for example  LIMIT 10   or  LIMIT off.'; return }
    Save-Config
    if ($script:LimitMBps -gt 0) { Write-Host "Speed limit: $($script:LimitMBps) MB/s (curl and aria2; the HuggingFaceModelDownloader engine ignores it)." }
    else { Write-Host 'No speed limit.' }
}
function Get-RateArg([string]$Unit) { "$([math]::Max(1, [int][math]::Round($script:LimitMBps * 1024)))$Unit" }

# ---- start later
function ConvertTo-StartTime([string]$Text) {
    $t = "$Text".Trim().ToLower() -replace '\s+', ''
    $ok = [datetime]::MinValue
    $styles = [System.Globalization.DateTimeStyles]::None
    $culture = [System.Globalization.CultureInfo]::InvariantCulture
    foreach ($format in 'H:mm', 'HH:mm', 'h:mmtt', 'htt', 'h:mmt', 'ht') {
        if ([datetime]::TryParseExact($t, $format, $culture, $styles, [ref]$ok)) {
            $when = (Get-Date).Date.Add($ok.TimeOfDay)
            if ($when -le (Get-Date)) { $when = $when.AddDays(1) }
            return $when
        }
    }
    $null
}

# Waits for a clock time. Pause (P) cancels the wait. Returns $true when the time has come.
function Wait-Until([datetime]$When) {
    Reset-Pause
    Write-Host ("Waiting to start at {0}. Press P (or Pause) to cancel." -f $When.ToString('ddd HH:mm')) -ForegroundColor Yellow
    $last = ''
    while ((Get-Date) -lt $When) {
        if (Test-Pause) { Write-Host 'Cancelled the wait.'; return $false }
        $left = $When - (Get-Date)
        $text = 'starts in {0:00}:{1:00}:{2:00}   [P] cancel' -f [int][math]::Floor($left.TotalHours), $left.Minutes, $left.Seconds
        if ($text -ne $last) { Write-Status $text; $last = $text }
        Start-Sleep -Milliseconds 400
    }
    Write-Status ''
    Write-Host 'Start time reached.'
    $true
}

# ---- hand a finished GGUF download to LM Studio or Ollama
function Import-ToApp($Model, [string]$App, [bool]$Copy) {
    $have = Get-Finished $Model
    if (-not $have) { return }
    $ggufs = @(Get-ChildItem -LiteralPath $have.Folder -Recurse -File -Filter '*.gguf' -ErrorAction SilentlyContinue | Sort-Object FullName)
    if (-not $ggufs.Count) { Write-Host "#$($Model.No) $($Model.Name): only GGUF files can be imported. This one has none."; return }
    if ($App -eq 'lmstudio') {
        $parts = if ($Model.Source -match '^([\w.-]+)/([\w.-]+)$') { @($Matches[1], $Matches[2]) } else { @('local', (Get-SafeName $Model.Name)) }
        $dest = Join-Path (Join-Path (Join-Path $HOME '.lmstudio') 'models') (Join-Path (Get-SafeName $parts[0]) (Get-SafeName $parts[1]))
        $null = [IO.Directory]::CreateDirectory($dest)
        $linked = 0; $copied = 0; $skipped = 0
        foreach ($f in $ggufs) {
            $target = Join-Path $dest $f.Name
            if (Test-Path -LiteralPath $target) { $skipped++; continue }
            try { $null = New-Item -ItemType HardLink -Path $target -Target $f.FullName -ErrorAction Stop; $linked++ }
            catch {
                if ($Copy) { Copy-Item -LiteralPath $f.FullName -Destination $target; $copied++ }
                else { Write-Warning "Could not link $($f.Name) (LM Studio's folder is probably on another drive). Copy it instead with:  IMPORT $($Model.No) lmstudio copy" }
            }
        }
        Write-Host ("LM Studio: {0} linked (no extra space), {1} copied, {2} already there.  Folder: {3}" -f $linked, $copied, $skipped, $dest) -ForegroundColor Green
        Write-Host 'If LM Studio keeps its models somewhere else, move that folder or change its models folder to the one above.'
        return
    }
    if ($App -eq 'ollama') {
        $ollama = Get-Command -Name 'ollama' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $ollama -and $IsWindows) {    # just installed: a program that was open already does not know the new search path
            $usual = Join-Path $env:LOCALAPPDATA 'Programs\Ollama\ollama.exe'
            if ([IO.File]::Exists($usual)) { $ollama = [pscustomobject]@{ Source = $usual } }
        }
        if (-not $ollama) { Write-Warning 'Ollama was not found. Install it first (Software tab), then try again.'; return }
        $main = @($ggufs | Where-Object { $_.Name -notmatch 'mmproj' })
        if ($main.Count -ne 1) { Write-Warning 'Ollama can only import a model that is one single GGUF file. This one has several parts. Use LM Studio, or pick a single-file version.'; return }
        $path = $main[0].FullName
        if ($path -match '[\s"''`$;&|<>]') { Write-Warning "The path has spaces or special characters, so it is not safe to hand to Ollama: $path"; return }
        $name = ((Get-SafeName $Model.Name).ToLower() -replace '[^a-z0-9._-]', '-')
        $file = Join-Path ([IO.Path]::GetTempPath()) "Modelfile-$([guid]::NewGuid().ToString('N'))"
        [IO.File]::WriteAllText($file, "FROM $path`n")
        try {
            Write-Host "Importing into Ollama as '$name'..."
            $r = Invoke-Watched -Exe $ollama.Source -Arguments @('create', $name, '-f', $file) -OnLine { param($line, $isError) Write-Host $line }
            if ($r.Code -eq 0) { Write-Host "Done. Run it with:  ollama run $name" -ForegroundColor Green } else { Write-Warning "Ollama stopped with code $($r.Code)." }
        }
        finally { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
        return
    }
    Write-Warning 'Choose lmstudio or ollama.'
}

# ---- checksums
# Compares the files you have with the checksums their publisher lists right now, not with the ones noted at the download.
# Hugging Face and GitHub list SHA-256, Kiwix lists SHA-256 and MD5, the map servers list MD5. Small text files on Hugging Face
# have a Git number (SHA-1), which is checked too. NOAA's file server
# gives an MD5 for most of its files. Nobody lists anything for the textbooks.
$HashNames = @{ 32 = 'MD5'; 40 = 'SHA1'; 64 = 'SHA256'; 128 = 'SHA512' }

function Get-ListedText([string]$Url) {
    $text = (Invoke-WebRequest -Uri $Url -TimeoutSec 30 -MaximumRetryCount 2 -RetryIntervalSec 2).Content
    if ($text -is [byte[]]) { $text = [Text.Encoding]::ASCII.GetString($text) }
    if ("$text" -match '^\s*([0-9a-fA-F]{32,128})\b') { return $Matches[1].ToLowerInvariant() }
}

# What the publisher lists: objects with path, size, type, value and site.
function Get-Listed($Model, $Man) {
    $kind, $rest = $Model.Source -split ':', 2
    if ($Model.Source -notmatch $NotHf -or $kind -eq 'data') {
        $repo = $Model.Source -replace '^data:', ''
        $type = if ($kind -eq 'data') { 'datasets' } else { 'models' }
        $rev = if ($Man.rev) { "$($Man.rev)" } else { 'main' }
        $wanted = if ($Man) { @($Man.files | ForEach-Object { $_.path }) } else { @(Get-HfPlan $Model 3>$null | ForEach-Object { $_.path }) }
        foreach ($e in Get-HfTree $repo $rev $type) {
            if ($wanted -notcontains $e.path) { continue }
            if ($e.lfs) { [pscustomobject]@{ path = $e.path; size = [long]$e.size; type = 'SHA256'; value = "$($e.lfs.oid)".ToLowerInvariant(); site = 'huggingface.co' } }
            else { [pscustomobject]@{ path = $e.path; size = [long]$e.size; type = 'GIT'; value = "$($e.oid)".ToLowerInvariant(); site = 'huggingface.co' } }
        }
        return
    }
    if ($kind -eq 'gh') {
        $tags = @($Man.files | ForEach-Object { if ("$($_.url)" -match '/releases/download/([^/]+)/') { [uri]::UnescapeDataString($Matches[1]) } } | Select-Object -Unique)
        if (-not $tags.Count) { $tags = @('') }
        foreach ($tag in $tags) {
            foreach ($a in (Get-GitHubFromPage $rest $tag).assets) { if ($a.digest) { [pscustomobject]@{ path = $a.name; size = [long]0; type = 'SHA256'; value = "$($a.digest)" -replace '^sha256:', ''; site = 'github.com' } } }
        }
        return
    }
    $files = if ($Man) { @($Man.files) } elseif ($kind -in 'zim', 'file') { @(Get-Plan $Model 3>$null) } else { @() }
    foreach ($f in $files) {
        $endings = if ("$($f.url)" -match '^https://([\w-]+\.)*kiwix\.org/') { '.sha256', '.md5' } elseif ("$($f.url)" -match '^https://(download\.geofabrik\.de|planet\.openstreetmap\.org)/') { , '.md5' } else { @() }
        foreach ($ending in $endings) {
            try { $value = Get-ListedText "$($f.url)$ending" } catch { continue }
            if ($value) { [pscustomobject]@{ path = $f.path; size = [long]$f.size; type = $HashNames[$value.Length]; value = $value; site = ([uri]$f.url).Host } }
        }
        if (-not $endings.Count -and "$($f.url)") {
            # Amazon's file servers (NOAA uses them) give the MD5 of a file that was stored in one piece as its tag. Tags of other servers mean something else.
            $head = Get-PlainHead "$($f.url)"
            if ($head.Keep -eq 'AES256' -and $head.Tag -match '^(?:W/)?"([0-9a-f]{32})"$') { [pscustomobject]@{ path = $f.path; size = [long]$f.size; type = 'MD5'; value = $Matches[1]; site = ([uri]$f.url).Host } }
        }
    }
}

# Reads a file once and works out several checksums at the same time. $null = stopped.
function Get-Hashes([string]$Path, [string[]]$Types, [string]$Label) {
    $fs = [IO.FileStream]::new($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite, 1048576)
    $hash = [ordered]@{}
    foreach ($t in $Types) {
        $name = if ($t -eq 'GIT') { 'SHA1' } else { $t }
        $hash[$t] = [System.Security.Cryptography.IncrementalHash]::CreateHash([System.Security.Cryptography.HashAlgorithmName]::new($name))
        if ($t -eq 'GIT') { $hash[$t].AppendData([Text.Encoding]::ASCII.GetBytes("blob $($fs.Length)`0")) }
    }
    try {
        $buffer = [byte[]]::new(4194304)
        $read = 0L; $next = 0; $watch = [System.Diagnostics.Stopwatch]::StartNew()
        while (($n = $fs.Read($buffer, 0, $buffer.Length)) -gt 0) {
            foreach ($h in $hash.Values) { $h.AppendData($buffer, 0, $n) }
            $read += $n
            if (Test-Pause) { return $null }
            if ($watch.ElapsedMilliseconds -ge $next) { $next += 1000; $p = [int][math]::Floor(100 * $read / $fs.Length); Write-Status "$Label $p%  [P] stop" $p }
        }
        $out = @{}
        foreach ($t in $hash.Keys) { $out[$t] = [Convert]::ToHexString($hash[$t].GetHashAndReset()).ToLowerInvariant() }
        return $out
    }
    finally { $fs.Dispose(); foreach ($h in $hash.Values) { $h.Dispose() } }
}

function New-CheckRow($File, $Size, $State, $Note, $Hashes, $Listed) {
    [pscustomobject]@{ file = $File; size = [long]$Size; state = $State; note = $Note; md5 = "$($Hashes.MD5)"; sha256 = "$($Hashes.SHA256)"; listed = @($Listed | ForEach-Object { [pscustomobject]@{ type = $_.type; value = $_.value; site = $_.site } }) }
}

# Any checksum you paste is recognised by its length.
function Read-Expected([string]$Text) {
    if ("$Text".Trim() -match '(?i)^(?:sha-?(?:1|256|512)|md5)?[:=\s]*([0-9a-f]+)\b' -and $HashNames[$Matches[1].Length]) { return @{ Type = $HashNames[$Matches[1].Length]; Value = $Matches[1].ToLowerInvariant() } }
}

# Checks one list entry. Leaves the rows for the window and the page in $script:CheckRows.
function Test-Checksum($Model, [string]$Expected) {
    Write-Host ("`nChecksums of #{0} {1}" -f $Model.No, $Model.Name) -ForegroundColor Cyan
    $folder = Get-ModelFolder $Model.Name
    $man = Read-Manifest $folder
    $want = Read-Expected $Expected
    if ("$Expected".Trim() -and -not $want) { Write-Warning 'That is not a checksum. MD5 has 32 characters, SHA-1 40, SHA-256 64 and SHA-512 128.'; return }
    $listed = @()
    try { $listed = @(Get-Listed $Model $man) } catch { Write-Warning "The publisher's list could not be read: $($_.Exception.Message)" }
    if (-not $man) {
        if (-not $listed.Count) { Write-Host 'Not downloaded, and its publisher lists no checksums.'; return }
        foreach ($g in $listed | Group-Object path) { $script:CheckRows.Add((New-CheckRow $g.Name $g.Group[0].size 'away' 'Not downloaded. This is what the publisher lists.' @{} $g.Group)) ; foreach ($l in $g.Group) { Write-Host ("  {0}`n             {1,-8}{2}  ({3})" -f $g.Name, ($l.type -replace '^GIT$', 'Git' -replace '^SHA', 'SHA-'), $l.value, $l.site) } }
        Write-Host "Not downloaded yet. The publisher lists checksums for $(@($listed | Group-Object path).Count) file(s)."
        return
    }
    if ($man.archive) { Write-Warning "$($Model.Name) is packed. Unpack it first."; return }
    $good = 0; $bad = 0; $none = 0; $hit = $false
    foreach ($f in $man.files) {
        try { Assert-SafePath "$($f.path)" } catch { Write-Warning "Bad name in the record: $($f.path)"; $bad++; continue }
        $path = Join-Path $folder $f.path
        $mine = @($listed | Where-Object { $_.path -eq $f.path })
        if (-not [IO.File]::Exists($path)) { $script:CheckRows.Add((New-CheckRow $f.path $f.size 'missing' $(if ($f.done) { 'The file is gone.' } else { 'Not finished downloading.' }) @{} $mine)); Write-Host "  MISSING    $($f.path)"; $bad++; continue }
        $types = @(@('MD5', 'SHA256') + @($mine | ForEach-Object { $_.type }) + @(if ($want) { $want.Type }) | Select-Object -Unique)
        $have = Get-Hashes $path $types "checking $($f.path)"
        if ($null -eq $have) { Write-Host 'Stopped.'; return }
        $wrong = @($mine | Where-Object { $have[$_.type] -ne $_.value })
        $state = if ($wrong.Count) { 'bad' } elseif ($mine.Count) { 'match' } else { 'none' }
        $note = switch ($state) {
            'bad' { "Does not match the $($wrong[0].type -replace 'GIT', 'Git SHA-1') listed on $($wrong[0].site)." }
            'match' { "Same as listed on $($mine[0].site) ($((@($mine | ForEach-Object { $_.type }) -join ' and ') -replace 'GIT', 'Git SHA-1'))." }
            default { 'The publisher lists no checksum for this file.' }
        }
        if ($want -and $have[$want.Type] -eq $want.Value) { $hit = $true; $note = "This is the file with the checksum you entered. $note"; if ($state -eq 'none') { $state = 'match' } }
        elseif ($want -and @($man.files).Count -eq 1) { $state = 'bad'; $note = "Does not match the $($want.Type) you entered. $note" }
        $script:CheckRows.Add((New-CheckRow $f.path (Get-Length $path) $state $note $have $mine))
        Write-Host ("  {0,-10} {1}`n             MD5     {2}`n             SHA-256 {3}" -f @{ match = 'MATCH'; bad = 'DIFFERENT'; none = 'NOT LISTED' }[$state], $f.path, $have.MD5, $have.SHA256)
        switch ($state) { 'match' { $good++ } 'bad' { $bad++ } default { $none++ } }
    }
    if ($want) { if ($hit) { Write-Host "Your $($want.Type) matches." -ForegroundColor Green } else { Write-Warning "None of these files has the $($want.Type) you entered." }; $script:CheckNote = if ($hit) { "Your $($want.Type) matches a file below." } else { "None of these files has the $($want.Type) you entered." } }
    if ($bad) { Write-Warning "$($Model.Name): $bad file(s) are missing or differ from what the publisher lists. Do not use them; download them again." }
    else { Write-Host "$($Model.Name): $good file(s) match the publisher's list$(if ($none) { ", $none have no listed checksum" })." -ForegroundColor Green }
}

# Checks any file on this PC against one checksum: a listed one you picked, or one you pasted.
function Test-AnyFile([string]$Path, [string]$Expected, [string]$Type, [string]$Site) {
    $Path = "$Path".Trim().Trim('"')
    if (-not [IO.Path]::IsPathFullyQualified($Path) -or -not [IO.File]::Exists($Path)) { $script:CheckNote = "No such file: $Path"; Write-Warning $script:CheckNote; return }
    $want = Read-Expected $Expected
    if ("$Expected".Trim() -and -not $want) { $script:CheckNote = 'That is not a checksum. MD5 has 32 characters, SHA-1 40, SHA-256 64 and SHA-512 128.'; Write-Warning $script:CheckNote; return }
    if ($want -and $Type -eq 'GIT' -and $want.Type -eq 'SHA1') { $want.Type = 'GIT' }
    $have = Get-Hashes $Path @(@('MD5', 'SHA256') + @(if ($want) { $want.Type }) | Select-Object -Unique) "checking $([IO.Path]::GetFileName($Path))"
    if ($null -eq $have) { $script:CheckNote = 'Stopped.'; Write-Host 'Stopped.'; return }
    $state = if (-not $want) { 'none' } elseif ($have[$want.Type] -eq $want.Value) { 'match' } else { 'bad' }
    $label = "$($want.Type)" -replace '^GIT$', 'Git SHA-1' -replace '^SHA', 'SHA-'
    $from = if ($Site) { "listed on $Site" } else { 'you entered' }
    $note = @{ none = 'Nothing to compare with was chosen.'; match = "The file has the $label $from."; bad = "The file does not have the $label $from." }[$state]
    $row = New-CheckRow $Path (Get-Length $Path) $state $note $have @(if ($want) { [pscustomobject]@{ type = $want.Type; value = $want.Value; site = $Site } })
    $row | Add-Member yours $(if ($want) { $have[$want.Type] } else { '' })
    $script:CheckRows.Add($row)
    Write-Host "$Path`n  MD5     $($have.MD5)`n  SHA-256 $($have.SHA256)"
    if ($state -eq 'bad') { Write-Warning "NO MATCH. $note Do not use this file; download it again." } else { Write-Host "$(if ($state -eq 'match') { 'MATCH. ' })$note" }
}

# What the publisher lists for one entry, to choose from. Nothing is read from your disk for this.
function Read-ListedSums($Model) {
    try { $listed = @(Get-Listed $Model (Read-Manifest (Get-ModelFolder $Model.Name))) }
    catch { $script:CheckNote = "The publisher's list could not be read: $($_.Exception.Message)"; Write-Warning $script:CheckNote; return }
    foreach ($g in $listed | Group-Object path) { $script:CheckRows.Add((New-CheckRow $g.Name $g.Group[0].size 'away' '' @{} $g.Group)) }
    Write-Host "$($Model.Name): the publisher lists checksums for $($script:CheckRows.Count) file(s)."
}

# The finished files you can choose from
function Get-CheckFiles {
    foreach ($d in Get-Downloads) {
        if ($d.Packed) { continue }
        $files = @(foreach ($f in (Read-Manifest $d.Folder).files) {
                if (-not $f.done) { continue }
                try { Assert-SafePath "$($f.path)" } catch { continue }
                [pscustomobject]@{ path = "$($f.path)"; size = [long]$f.size; full = (Join-Path $d.Folder $f.path) }
            })
        if ($files.Count) { [pscustomobject]@{ name = $d.Name; files = @($files | Sort-Object size -Descending) } }
    }
}
$script:LastListed = $null
function Test-InList([string]$Name) { foreach ($m in $ByNo.Values) { if ($m.Name -eq $Name) { return $true } }; $false }
$script:CheckRows = [System.Collections.Generic.List[object]]::new()
$script:CheckNote = ''

# ---- the list keeps itself up to date
# Every 12 hours (or what is chosen): new models that fit a category of this list, the trending list, and fresh likes and
# downloads, which the community score is worked out from. The app does it while it is open; a Windows task does it while it is closed.
$FoundPath = Join-Path $HOME '.ai-model-downloader-found.json'
$RefreshPath = Join-Path $HOME '.ai-model-downloader-refresh.json'
$RefreshLock = Join-Path $HOME '.ai-model-downloader-refresh.lock'
$script:RefreshHours = 12
$script:Refresher = $null
$script:RefreshSeen = ''
$FoundMost = 2500
# Makers of the original picture and video models. The wider search below keeps to them; a mix by somebody unknown is often made for adults without saying so.
$PictureMakers = @('Wan-AI', 'CompVis', 'stable-diffusion-v1-5', 'zai-org', 'THUDM', 'Tongyi-MAI', 'ideogram-ai', 'kandinskylab', 'kandinsky-community', 'genmo', 'rain1011', 'ali-vilab', 'KlingTeam', 'meituan-longcat', 'sand-ai', 'PixArt-alpha', 'playgroundai', 'segmind', 'warp-ai', 'Alpha-VLLM', 'Efficient-Large-Model', 'lightx2v', 'timbrooks', 'Kwai-Kolors', 'fal', 'deepfloyd', 'DeepFloyd', 'Skywork', 'netflix', 'decart-ai', 'jdopensource', 'cerspense', 'nvidia', 'xinsir', 'lllyasviel', 'diffusers', 'Shakker-Labs', 'InstantX', 'alibaba-pai', 'XLabs-AI', 'jasperai', 'latent-consistency')

# What to ask Hugging Face for each category: the question, downloads in 30 days and likes a model needs, and the words for its use.
$FindRules = @(
    @{ Cat = 'Chat, writing, reasoning, code'; Ask = 'pipeline_tag=text-generation'; Dl = 50000; Likes = 150; Use = 'Chat and writing' }
    @{ Cat = 'Chat, writing, reasoning, code'; Ask = 'pipeline_tag=image-text-to-text'; Dl = 50000; Likes = 150; Use = 'Chat, sees pictures' }
    @{ Cat = 'Coding, reverse engineering, game creation'; Ask = 'pipeline_tag=text-generation&search=coder'; Dl = 10000; Likes = 50; Use = 'Code' }
    @{ Cat = 'Small but optimized'; Ask = 'pipeline_tag=text-generation&num_parameters=max:5B'; Dl = 50000; Likes = 80; Use = 'Small, fast chat'; MaxGB = 10 }
    @{ Cat = 'Images and video'; Ask = 'pipeline_tag=text-to-image'; Dl = 20000; Likes = 150; Use = 'Makes pictures' }
    @{ Cat = 'Images and video'; Ask = 'pipeline_tag=image-to-image'; Dl = 20000; Likes = 150; Use = 'Edits pictures' }
    @{ Cat = 'Images and video'; Ask = 'pipeline_tag=text-to-video'; Dl = 10000; Likes = 100; Use = 'Makes video' }
    @{ Cat = 'Images and video'; Ask = 'pipeline_tag=image-to-video'; Dl = 10000; Likes = 100; Use = 'Picture to video' }
    @{ Cat = 'OCR, speech, search'; Ask = 'pipeline_tag=automatic-speech-recognition'; Dl = 20000; Likes = 80; Use = 'Speech to text' }
    @{ Cat = 'OCR, speech, search'; Ask = 'search=ocr'; Dl = 20000; Likes = 80; Use = 'Reads scans' }
    @{ Cat = 'Embeddings and rerankers'; Ask = 'pipeline_tag=sentence-similarity'; Dl = 100000; Likes = 80; Use = 'Search, embeddings' }
    @{ Cat = 'Embeddings and rerankers'; Ask = 'pipeline_tag=text-ranking'; Dl = 50000; Likes = 50; Use = 'Reranker' }
    @{ Cat = 'Speech and music'; Ask = 'pipeline_tag=text-to-speech'; Dl = 10000; Likes = 100; Use = 'Text to speech' }
    @{ Cat = 'Speech and music'; Ask = 'pipeline_tag=text-to-audio'; Dl = 3000; Likes = 60; Use = 'Music and sound' }
    @{ Cat = 'Vision and video'; Ask = 'pipeline_tag=depth-estimation'; Dl = 20000; Likes = 50; Use = 'Depth from pictures' }
    @{ Cat = 'Vision and video'; Ask = 'pipeline_tag=object-detection'; Dl = 20000; Likes = 80; Use = 'Finds objects' }
    @{ Cat = 'Vision and video'; Ask = 'pipeline_tag=image-segmentation'; Dl = 20000; Likes = 80; Use = 'Cuts out objects' }
    @{ Cat = 'Math, science and medical'; Ask = 'pipeline_tag=text-generation&search=math'; Dl = 5000; Likes = 40; Use = 'Maths' }
    @{ Cat = 'Math, science and medical'; Ask = 'search=med&pipeline_tag=image-text-to-text'; Dl = 5000; Likes = 40; Use = 'Medical, research only' }
    @{ Cat = '3D, safety and other'; Ask = 'pipeline_tag=image-to-3d'; Dl = 2000; Likes = 60; Use = 'Picture to 3D' }
    @{ Cat = '3D, safety and other'; Ask = 'pipeline_tag=time-series-forecasting'; Dl = 10000; Likes = 40; Use = 'Forecasting' }
    @{ Cat = 'Roleplay and creative writing'; Ask = 'pipeline_tag=text-generation&search=roleplay'; Dl = 500; Likes = 20; Use = 'Stories, roleplay' }
    @{ Cat = 'Translation and multilingual'; Ask = 'pipeline_tag=translation'; Dl = 5000; Likes = 40; Use = 'Translation' }
    @{ Cat = 'Weather and climate'; Ask = 'search=weather'; Sort = 'likes'; Dl = 50; Likes = 5; Use = 'Weather'; Look = 60 }
    @{ Cat = 'Satellite and mapping'; Ask = 'search=geospatial'; Sort = 'likes'; Dl = 50; Likes = 5; Use = 'Earth observation'; Look = 60 }
    @{ Cat = 'Satellite and mapping'; Ask = 'search=satellite&pipeline_tag=image-segmentation'; Sort = 'likes'; Dl = 50; Likes = 3; Use = 'Satellite images'; Look = 40 }
    @{ Cat = 'Biology and chemistry'; Ask = 'search=esm&pipeline_tag=fill-mask'; Sort = 'likes'; Dl = 200; Likes = 10; Use = 'Protein features'; Look = 40 }
    @{ Cat = 'Biology and chemistry'; Ask = 'search=chem'; Sort = 'likes'; Dl = 200; Likes = 10; Use = 'Chemistry'; Look = 40 }
    @{ Cat = 'ControlNets and style add-ons'; Ask = 'search=controlnet'; Sort = 'likes'; Dl = 1000; Likes = 40; Use = 'Steers a picture model'; Look = 100; Maker = $true; AddOn = $true }
    @{ Cat = 'ControlNets and style add-ons'; Ask = 'search=lightning'; Sort = 'likes'; Dl = 1000; Likes = 40; Use = 'Fast steps'; Look = 60; Maker = $true; AddOn = $true }
    @{ Cat = 'Robotics'; Ask = 'pipeline_tag=robotics'; Dl = 1000; Likes = 30; Use = 'Robot control' }
    # The wider net for the archive: also the less popular ones, and older classics (a year or more) that newer models push aside.
    @{ Cat = 'Images and video'; Ask = 'pipeline_tag=text-to-image'; Sort = 'downloads'; Dl = 1000; Likes = 40; Use = 'Makes pictures'; Maker = $true; Look = 200 }
    @{ Cat = 'Images and video'; Ask = 'pipeline_tag=text-to-image'; Sort = 'likes'; Dl = 0; Likes = 100; Use = 'Makes pictures, a classic'; Maker = $true; Old = $true; Look = 200 }
    @{ Cat = 'Images and video'; Ask = 'pipeline_tag=image-to-image'; Sort = 'likes'; Dl = 0; Likes = 60; Use = 'Edits pictures'; Maker = $true; Look = 200 }
    @{ Cat = 'Images and video'; Ask = 'pipeline_tag=text-to-video'; Sort = 'likes'; Dl = 0; Likes = 60; Use = 'Makes video'; Maker = $true; Look = 200 }
    @{ Cat = 'Images and video'; Ask = 'pipeline_tag=image-to-video'; Sort = 'likes'; Dl = 0; Likes = 60; Use = 'Picture to video'; Maker = $true; Look = 200 }
    @{ Cat = 'Images and video'; Ask = 'pipeline_tag=video-to-video'; Sort = 'likes'; Dl = 0; Likes = 40; Use = 'Edits video'; Maker = $true; Look = 100 }
    @{ Cat = 'Speech and music'; Ask = 'pipeline_tag=text-to-speech'; Sort = 'likes'; Dl = 100; Likes = 60; Use = 'Text to speech'; Look = 200 }
    @{ Cat = 'Speech and music'; Ask = 'pipeline_tag=text-to-audio'; Sort = 'likes'; Dl = 20; Likes = 40; Use = 'Music and sound'; Look = 100 }
    @{ Cat = 'Speech and music'; Ask = 'pipeline_tag=audio-to-audio'; Sort = 'likes'; Dl = 100; Likes = 40; Use = 'Listens, talks or cleans up sound'; Look = 100 }
    @{ Cat = 'OCR, speech, search'; Ask = 'pipeline_tag=automatic-speech-recognition'; Sort = 'likes'; Dl = 500; Likes = 60; Use = 'Speech to text'; Look = 100 }
    @{ Cat = 'Chat, writing, reasoning, code'; Ask = 'pipeline_tag=text-generation'; Sort = 'likes'; Dl = 50; Likes = 300; Use = 'Chat, a classic'; Old = $true; Look = 300 }
    @{ Cat = 'Chat, writing, reasoning, code'; Ask = 'pipeline_tag=image-text-to-text'; Sort = 'likes'; Dl = 50; Likes = 200; Use = 'Sees pictures, a classic'; Old = $true; Look = 200 }
    # Uncensored language models: what is rising now, and what was downloaded most in the last 30 days.
    @{ Cat = 'Abliterated'; Ask = 'search=abliterated'; Dl = 5000; Likes = 20; Use = 'Abliterated'; Made = $true; Take = 6 }
    @{ Cat = 'Abliterated'; Ask = 'search=abliterated'; Sort = 'downloads'; Dl = 5000; Likes = 20; Use = 'Abliterated'; Made = $true; Take = 6 }
    @{ Cat = 'More uncensored and abliterated'; Ask = 'search=uncensored'; Dl = 5000; Likes = 20; Use = 'Uncensored'; Made = $true; Take = 6 }
    @{ Cat = 'More uncensored and abliterated'; Ask = 'search=uncensored'; Sort = 'downloads'; Dl = 5000; Likes = 20; Use = 'Uncensored'; Made = $true; Take = 6 }
    @{ Cat = 'More uncensored and abliterated'; Ask = 'search=heretic'; Sort = 'downloads'; Dl = 5000; Likes = 20; Use = 'Uncensored'; Made = $true; Take = 4 }
    @{ Cat = 'More uncensored and abliterated'; Ask = 'search=nsfw'; Dl = 500; Likes = 10; Use = 'Adult text'; Made = $true; Take = 6 }
    @{ Cat = 'More uncensored and abliterated'; Ask = 'filter=nsfw&pipeline_tag=text-generation'; Sort = 'downloads'; Dl = 500; Likes = 10; Use = 'Adult text'; Made = $true; Take = 6 }
)

function Import-Found {
    $script:Models = @($Models | Where-Object { $_.No -lt 20000 })
    foreach ($n in @($ByNo.Keys | Where-Object { $_ -ge 20000 })) { $ByNo.Remove($n) }
    if (-not [IO.File]::Exists($FoundPath)) { return }
    try { $data = [IO.File]::ReadAllText($FoundPath) | ConvertFrom-Json } catch { Write-Verbose 'List of finds not readable.'; return }
    $cats = @($Models.Category | Select-Object -Unique)
    $names = [System.Collections.Generic.HashSet[string]]::new([string[]]@($Models | Where-Object { $_.No -lt 5000 } | ForEach-Object { Get-SafeName $_.Name }), [StringComparer]::OrdinalIgnoreCase)
    $extra = @(foreach ($x in $data.models) {
            if ("$($x.Source)" -notmatch '^[\w.-]+/[\w.-]+$' -or "$($x.GB)" -notmatch '^\d+(\.\d+)?$' -or ($x.No -as [int]) -lt 20001 -or "$($x.Files)" -match '\.\.' -or $cats -notcontains "$($x.Category)") { continue }
            if (-not $names.Add((Get-SafeName "$($x.Name)"))) { continue }
            [pscustomobject]@{
                No = [int]$x.No; Set = "$($x.Set)"; Name = "$($x.Name)"; GB = "$($x.GB)"; Use = "$($x.Use)"; License = "$($x.License)"; Source = "$($x.Source)"; Files = "$($x.Files)"; Warn = "$($x.Warn)"
                Category = "$($x.Category)"; Unc = [bool]$x.Unc; Kind = 'model'; Dl30 = [long]$x.Dl30; DlAll = [long]$x.DlAll; Likes = [long]$x.Likes; Released = "$($x.Released)"; Rank = 0; Added = "$($x.Added)"
            }
        })
    if (-not $extra.Count) { return }
    $script:Models = @($Models) + $extra
    foreach ($m in $extra) { $ByNo[$m.No] = $m }
}

# Looks through every category for models that are popular now and not in the list yet.
function Find-NewModels([int]$PerRule = 4) {
    Reset-Pause
    Write-Host 'Looking for new models in every category...'
    $known = [System.Collections.Generic.HashSet[string]]::new([string[]]@($Models | Where-Object { $_.No -lt 5000 -or $_.No -ge 20000 } | ForEach-Object { $_.Source }), [StringComparer]::OrdinalIgnoreCase)
    $names = [System.Collections.Generic.HashSet[string]]::new([string[]]@($Models | Where-Object { $_.No -lt 5000 -or $_.No -ge 20000 } | ForEach-Object { Get-SafeName $_.Name }), [StringComparer]::OrdinalIgnoreCase)
    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($m in $Models | Where-Object { $_.No -ge 20000 }) { $rows.Add($m) }
    $next = [math]::Max(20000, [int]($rows | Measure-Object No -Maximum).Maximum)
    $fields = ('gated', 'pipeline_tag', 'downloads', 'downloadsAllTime', 'likes', 'createdAt', 'tags' | ForEach-Object { "expand%5B%5D=$_" }) -join '&'
    $new = 0; $i = 0; $dropped = 0
    foreach ($rule in $FindRules) {
        $i++
        if (Test-Pause) { Write-Host 'Stopped.'; break }
        if ($rows.Count -ge $FoundMost) { Write-Host "The list of finds is full ($FoundMost)."; break }
        Write-Status "looking for new models: $($rule.Cat)  [P] stop" ([int](100 * $i / $FindRules.Count))
        try { $hits = @(Invoke-RestMethod -Uri "$HF/api/models?sort=$($rule.Sort ?? 'trendingScore')&limit=$($rule.Look ?? $(if ($rule.Made) { 80 } else { 40 }))&$($rule.Ask)&$fields" -TimeoutSec 60 -MaximumRetryCount 2 -RetryIntervalSec 5 | ForEach-Object { $_ })
            if (-not $rule.Look) { $hits = @($hits | Sort-Object { "$($_.createdAt)" -as [datetime] } -Descending) } }    # newest first; the wider net goes by likes or downloads
        catch { Write-Warning "$($rule.Cat): $($_.Exception.Message)"; continue }
        # An entry of an earlier refresh that would not be taken now is dropped again (not when it is downloaded already).
        foreach ($h in $hits) {
            if (-not $known.Contains("$($h.id)") -or (Test-Listed $h)) { continue }
            foreach ($r in @($rows | Where-Object { $_.Source -eq "$($h.id)" })) { if (-not [IO.File]::Exists((Join-Path (Get-ModelFolder $r.Name) $ManifestName))) { $null = $rows.Remove($r); $dropped++ } }
        }
        $taken = 0
        foreach ($h in $hits) {
            if ($taken -ge ($rule.Take ?? $PerRule)) { break }
            $tags = "$($h.tags -join ' ')"
            if ([long]$h.downloads -lt $rule.Dl -or [long]$h.likes -lt $rule.Likes -or $known.Contains("$($h.id)") -or -not $(if ($rule.Made) { Test-Listed $h } else { "$($h.id) $tags" -notmatch $NotListed })) { continue }
            $owner = ("$($h.id)" -split '/')[0]
            if ($rule.Maker -and $owner -notin $PictureMakers -and $owner -notin $TrustedOwners) { continue }
            if ($rule.Old -and -not (($h.createdAt -as [datetime]) -lt (Get-Date).AddYears(-1))) { continue }
            # Add-ons for another model do not run by themselves. Shrunk copies only from the makers known for them, or everything would be in here ten times.
            if ($rule.AddOn -and "$($h.id)" -match '(?i)face-?id|instantid|pulid|portrait') { continue }
            if (($tags -match 'base_model:adapter:' -and -not $rule.AddOn) -or ($tags -match 'base_model:quantized:' -and -not $rule.Made -and $owner -notin $QuantMakers)) { continue }
            # Uncensored versions belong in their own categories.
            $unc = [bool]("$($h.id) $tags" -match '(?i)abliterat|uncensor|heretic' -or "$($h.id) $tags" -match $AdultWords)
            if ($unc -and -not $rule.Made) { continue }
            if ($rule.Made -and "$($h.pipeline_tag)" -notin 'text-generation', 'image-text-to-text') { continue }    # language models only
            try {
                $info = Invoke-RestMethod -Uri "$HF/api/models/$($h.id)?blobs=true" -TimeoutSec 60 -MaximumRetryCount 2 -RetryIntervalSec 5
                $pick = Select-ModelFiles @($info.siblings | ForEach-Object { [pscustomobject]@{ path = "$($_.rfilename)"; size = [long]$_.size } })
                if (-not $pick -or $pick.Size -lt 1MB) { continue }
                $gb = [math]::Round($pick.Size / 1e9, 1)
                if ($rule.MaxGB -and $gb -gt $rule.MaxGB) { continue }
                $license = "$($info.cardData.license_name)"
                if (-not $license) { $license = "$(@($info.cardData.license)[0])" }
                if (-not $license) { $license = 'unstated' }
                $name = (("$($h.id)" -split '/')[1] -replace '(?i)[-_.]gguf\b', '')
                if ($pick.Tag) { $name += " $($pick.Tag)" }
                $name = $name -replace '\|', ' '
                if (-not $names.Add((Get-SafeName $name))) { $name = "$name ($owner)"; if (-not $names.Add((Get-SafeName $name))) { continue } }
                $null = $known.Add("$($h.id)")
                $rows.Add([pscustomobject]@{
                        No = ++$next; Set = $(if ($license -notmatch '^(apache-2\.0|mit|bsd.*|cc-by-4\.0|cc0-1\.0)$') { 'Lic' } elseif ($gb -le 6) { 'Small' } else { 'Extra' })
                        Name = $name; GB = [string]::Format([cultureinfo]::InvariantCulture, '{0:0.0}', [math]::Max(0.1, $gb)); Use = $rule.Use
                        License = $license; Source = "$($h.id)"; Files = $pick.Files; Warn = $(if ($h.gated) { 'gated' } else { '' }); Unc = $unc; Category = $rule.Cat
                        Dl30 = [long]$h.downloads; DlAll = [long]$h.downloadsAllTime; Likes = [long]$h.likes; Released = $(if ($h.createdAt) { ([datetime]$h.createdAt).ToString('yyyy-MM-dd') } else { '' }); Added = (Get-Date -Format 'yyyy-MM-dd')
                    })
                $taken++; $new++
                Write-Host "  new in $($rule.Cat): $name ($gb GB)"
            }
            catch { Write-Verbose "$($h.id): $($_.Exception.Message)" }
        }
    }
    if ($new -or $dropped) {
        Write-Safely $FoundPath ([ordered]@{ date = (Get-Date -Format 'yyyy-MM-dd HH:mm')
                models = @($rows | Select-Object No, Set, Name, GB, Use, License, Source, Files, Warn, Unc, Category, Dl30, DlAll, Likes, Released, Added) } | ConvertTo-Json -Depth 5)
        Import-Trending
    }
    Write-Host "$new new model(s) added to the list." -ForegroundColor Green
    $script:NewFound = $new
}

function Get-RiskCount { @($Models | Where-Object { Get-Flag $_ }).Count }
function Get-RefreshState { try { [IO.File]::ReadAllText($RefreshPath) | ConvertFrom-Json } catch { $null } }
function Get-LastRefresh {    # in universal time. ConvertFrom-Json has made a date of it already.
    $at = (Get-RefreshState).at
    if ($at -is [DateTime]) { return $at.ToUniversalTime() }
    $time = [DateTime]::MinValue
    if ($at -and [DateTime]::TryParse("$at", [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind, [ref]$time)) { $time.ToUniversalTime() } else { $null }
}
function Test-RefreshDue {
    if ($script:RefreshHours -le 0 -or -not (Test-ProxyReady)) { return $false }
    $last = Get-LastRefresh
    -not $last -or [DateTime]::UtcNow -ge $last.AddHours($script:RefreshHours).AddMinutes(-10)    # a little early is fine, so the task never just misses it
}

# Everything in one go. Only one copy at a time does this, whoever starts first.
function Update-Everything([switch]$OnlyWhenDue) {
    try { $lock = [IO.FileStream]::new($RefreshLock, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) } catch { Write-Host 'The list is being refreshed already.'; return }
    try {
        if ($OnlyWhenDue -and -not (Test-RefreshDue)) { return }
        $script:NewFound = 0; $script:FreshFlags = @()
        $problems = @()
        foreach ($step in @{ Name = 'new models'; Do = { Find-NewModels } }, @{ Name = 'trending'; Do = { Update-Trending } }, @{ Name = 'download counts'; Do = { Update-Stats } }, @{ Name = 'comparison with the sources'; Do = { Import-Trending; Update-Watch } }, @{ Name = 'descriptions and licences'; Do = { Update-About } }) {
            if (Test-Pause) { Write-Host 'Refresh stopped. It is tried again later.'; return }
            try { & $step.Do } catch { $problems += $step.Name; Write-Warning "Refreshing $($step.Name) did not work: $($_.Exception.Message)" }
        }
        if (Test-Pause) { Write-Host 'Refresh stopped. It is tried again later.'; return }
        if ($problems.Count -ge 4) { return }
        Write-Safely $RefreshPath ([ordered]@{ at = [DateTime]::UtcNow.ToString('o'); added = $script:NewFound; problems = $problems; fresh = @($script:FreshFlags); told = [bool]$script:Closed } | ConvertTo-Json)
        Write-Host "The list is up to date. New models: $($script:NewFound)." -ForegroundColor Green
    }
    finally { $lock.Dispose() }
}

function Get-RefreshText {
    $last = Get-LastRefresh
    $text = if ($last) { "Last refresh $($last.ToLocalTime().ToString('ddd HH:mm')), $([int](Get-RefreshState).added) new" } else { 'Not refreshed yet' }
    if ($script:Refresher) { return "$text. Refreshing now..." }
    $risk = Get-RiskCount
    if ($risk) { $text += ", $risk disappearing or changed" }
    if ($script:RefreshHours -gt 0 -and $last) { $text += ". Next $($last.AddHours($script:RefreshHours).ToLocalTime().ToString('ddd HH:mm'))" }
    "$text."
}

# Called by the window and the page about once a second. $true = the list changed, draw it again.
$script:RefreshLook = [DateTime]::MinValue
function Update-Refresher {
    if ($script:Refresher) {
        if (-not $script:Refresher.Handle.IsCompleted) { return $false }
        Close-Worker $script:Refresher
        $script:Refresher = $null
        $script:RefreshLook = [DateTime]::UtcNow.AddMinutes(30)    # after a failure: not again at once
        $script:RefreshSeen = ''
    }
    elseif ([DateTime]::UtcNow -lt $script:RefreshLook) { return $false }
    else { $script:RefreshLook = [DateTime]::UtcNow.AddMinutes(1) }
    $now = "$((Get-RefreshState).at)"
    if ($now -ne $script:RefreshSeen) {
        $script:RefreshSeen = $now
        Import-Stats; Import-Trending; Import-Watch
        if ($script:HaveInfo) { Invoke-AutoRules }
        $state = Get-RefreshState
        if (@($state.fresh).Count -and -not $state.told) { Add-Alert 'Gone' 'gone, locked or changed at the source' @($state.fresh) }
        return $true
    }
    if (-not $script:Leaving -and -not $script:Job -and (Test-RefreshDue)) { Start-Refresh }
    return $false
}

function Start-Refresh([switch]$Now) {
    if ($script:Refresher) { return }
    $shared = New-Shared
    $shared.Log = $script:Shared.Log; $shared.Token = $script:Shared.Token; $shared.Proxy = $script:Proxy; $shared.Extra = @{ Now = [bool]$Now }
    $script:Refresher = New-Worker $shared 'refresh' @()
}

# The Windows task for when the app is closed. It runs as you, without administrator rights, and only refreshes the list.
$TaskName = 'AI Model Downloader - refresh list'
function Set-RefreshTask {
    if (-not $IsWindows) { return }
    try {
        $old = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        if ($script:RefreshHours -le 0) { if ($old) { Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false; $script:Shared.Log.Enqueue('The Windows task that refreshes the list was removed.') }; return }
        $alias = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\pwsh.exe'    # stays valid when the Store updates PowerShell
        $pwsh = if ($PSHOME -like '*\WindowsApps\*' -and (Test-Path -LiteralPath $alias)) { $alias } else { Join-Path $PSHOME 'pwsh.exe' }
        $arguments = "--headless `"$pwsh`" -NoProfile -ExecutionPolicy Bypass -File `"$ScriptFile`" -Refresh"
        $every = [System.Xml.XmlConvert]::ToString([TimeSpan]::FromHours($script:RefreshHours))
        if ($old -and "$($old.Actions[0].Arguments)" -eq $arguments -and "$($old.Triggers[0].Repetition.Interval)" -in $every, "PT$($script:RefreshHours)H") { return }
        $action = New-ScheduledTaskAction -Execute (Join-Path $env:SystemRoot 'System32\conhost.exe') -Argument $arguments -WorkingDirectory (Split-Path -Parent $ScriptFile)
        $last = Get-LastRefresh
        $first = if ($last) { $last.ToLocalTime().AddHours($script:RefreshHours) } else { (Get-Date).AddHours($script:RefreshHours) }
        $trigger = New-ScheduledTaskTrigger -Once -At $first -RepetitionInterval ([TimeSpan]::FromHours($script:RefreshHours))
        $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -RunOnlyIfNetworkAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::FromHours(1))
        $me = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
        $principal = New-ScheduledTaskPrincipal -UserId $me -LogonType Interactive -RunLevel Limited
        $null = Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force -Description 'Adds new models to the list of AI Model Downloader and refreshes its download counts and scores.'
        $script:Shared.Log.Enqueue("The list refreshes by itself every $($script:RefreshHours) hours, also while this app is closed (Windows task: $TaskName).")
    }
    catch { $script:Shared.Log.Enqueue("WARNING: The Windows task was not set up, so the list only refreshes while this app is open: $($_.Exception.Message)") }
}

# ---- what disappears
# Every refresh compares each entry with its source: gone (deleted or made private), locked (sign-in needed, or switched off by
# the site), moved (new address) or changed (the model files themselves were replaced; a new text on its page does not count).
$WatchPath = Join-Path $HOME '.ai-model-downloader-watch.json'
$ChangedDays = 30
$script:Watch = @{}
$script:RepoFacts = @{}
$script:RepoMissing = @()

function Read-Watch {
    $out = @{ repos = @{}; flags = @{} }
    if ([IO.File]::Exists($WatchPath)) {
        try { $data = [IO.File]::ReadAllText($WatchPath) | ConvertFrom-Json -AsHashtable; foreach ($k in 'repos', 'flags') { if ($data[$k] -is [System.Collections.IDictionary]) { foreach ($s in $data[$k].Keys) { $out[$k]["$s"] = $data[$k][$s] } } } }
        catch { Write-Verbose 'Source notes not readable.' }
    }
    $out
}
function Import-Watch {
    $script:Watch = @{}
    foreach ($e in (Read-Watch).flags.GetEnumerator()) { if ("$($e.Value.state)" -in 'gone', 'locked', 'moved', 'changed') { $script:Watch[$e.Key] = $e.Value } }
}
function Get-Flag($m) { $script:Watch["$($m.Source)"] }
$FlagWords = @{ gone = 'Gone at its source'; locked = 'Locked at its source'; moved = 'Moved'; changed = 'Changed at its source' }

# One careful question to Hugging Face. Waits when few requests are left, so downloads keep theirs.
function Get-HfAnswer([string]$Url) {
    for ($try = 1; $try -le 3; $try++) {
        if (Test-Pause) { return @{ Code = 0 } }
        $headers = @{ 'User-Agent' = 'AI-Model-Downloader' }
        if ($script:Token) { $headers['Authorization'] = "Bearer $($script:Token)" }
        try { $r = Invoke-WebRequest -Uri $Url -Headers $headers -TimeoutSec 40 -SkipHttpErrorCheck } catch { Start-Sleep -Seconds $try; continue }
        $left = 500; $wait = 5
        if ("$($r.Headers['RateLimit'])" -match 'r=(\d+);t=(\d+)') { $left = [int]$Matches[1]; $wait = [int]$Matches[2] }
        if ($r.StatusCode -eq 429 -or $left -lt 150) {
            for ($s = [math]::Min(300, $wait + 1); $s -gt 0 -and -not (Test-Pause); $s--) { if ($s % 5 -eq 0) { Write-Status "comparing with the sources, waiting $s s for Hugging Face  [P] stop" }; Start-Sleep -Seconds 1 }
            if ($r.StatusCode -eq 429) { continue }
        }
        $json = $null
        if ($r.StatusCode -eq 200) { try { $json = $r.Content | ConvertFrom-Json } catch { return @{ Code = 0 } } }
        return @{ Code = [int]$r.StatusCode; Json = $json }
    }
    @{ Code = 0 }
}

# The files of one revision that this list would download: name -> checksum. $null = not readable.
function Get-FileSums([string]$Source, [string]$Rev, [string[]]$Patterns) {
    $a = Get-HfAnswer "$HF/api/models/$Source/revision/$([uri]::EscapeDataString($Rev))?blobs=true"
    if ($a.Code -ne 200) { return $null }
    $sums = @{}
    foreach ($f in $a.Json.siblings) {
        if (-not $f.lfs) { continue }    # small text files change all the time
        if ($Patterns.Count -and -not (Test-AnyLike "$($f.rfilename)" $Patterns)) { continue }
        $sums["$($f.rfilename)"] = "$($f.lfs.sha256)"
    }
    $sums
}

# Which entries that are not on Hugging Face no longer answer. Only a clear "not found", twice, counts.
function Get-DeadLinks($List) {
    $urls = @{}
    foreach ($m in $List) { $urls[$m.Source] = if ($m.Source.StartsWith('data:')) { "$HF/api/datasets/$($m.Source.Substring(5))" } elseif ($m.Source.StartsWith('file:')) { $m.Source.Substring(5) } else { Get-Link $m } }
    $ask = {
        param($Some)
        $Some | ForEach-Object -ThrottleLimit 4 -Parallel {
            $url = ($using:urls)[$_]
            try { $r = Invoke-WebRequest -Uri $url -Method Head -TimeoutSec 30 -SkipHttpErrorCheck -Headers @{ 'User-Agent' = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AI-Model-Downloader' }; if ($r.StatusCode -in 404, 410 -or ($r.StatusCode -eq 401 -and $_.StartsWith('data:'))) { $_ } } catch { $null = $_ }
        }
    }
    $dead = @(& $ask @($urls.Keys))
    if (-not $dead.Count) { return }
    Start-Sleep -Seconds 3
    & $ask $dead
}

function Update-Watch {
    if (-not $script:RepoFacts.Count) { Write-Host 'Nothing came back from Hugging Face, so the sources were not compared.'; return }
    Write-Host 'Comparing every entry with its source...'
    $data = Read-Watch
    $today = Get-Date -Format 'yyyy-MM-dd'
    $flags = @{}
    $have = @{}
    foreach ($d in Get-Downloads) { $have[$d.Name] = $d }
    $bySource = [hashtable]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($m in $Models) { if (-not $bySource[$m.Source]) { $bySource[$m.Source] = [System.Collections.Generic.List[object]]::new() }; $bySource[$m.Source].Add($m) }
    $keep = { param($Source, $State, $Note) $o = $data.flags[$Source]; $flags[$Source] = @{ state = $State; note = $Note; since = $(if ($o -and $o.state -eq $State) { "$($o.since)" } else { $today }) } }

    # Gone from Hugging Face: asked once more, and never believed when a large part of the list seems gone at once.
    $missing = @($script:RepoMissing | Select-Object -Unique)
    if ($missing.Count -gt [math]::Max(25, $script:RepoFacts.Count * 0.1)) { Write-Warning "$($missing.Count) repositories seem gone at once. That looks like a fault at Hugging Face, so it is not noted."; $missing = @(); foreach ($s in $data.flags.Keys) { if ($data.flags[$s].state -eq 'gone') { $flags[$s] = $data.flags[$s] } } }
    foreach ($s in $missing) {
        if (Test-Pause) { return }
        $a = Get-HfAnswer "$HF/api/models/$s"
        if ($a.Code -in 401, 404, 410) { & $keep $s 'gone' 'Deleted, or made private by its maker.' }
        elseif ($a.Code -in 403, 451) { & $keep $s 'locked' 'Hugging Face has blocked access to it.' }
        elseif ($a.Code -eq 0 -and $data.flags[$s]) { $flags[$s] = $data.flags[$s] }
    }

    $budget = 60; $i = 0; $later = 0
    foreach ($s in @($script:RepoFacts.Keys)) {
        $i++
        if (Test-Pause) { return }
        $f = $script:RepoFacts[$s]
        $was = $data.repos[$s]
        if (-not $bySource[$s]) { continue }
        $rows = $bySource[$s].ToArray()
        $note = @{ sha = "$($f.Sha)"; gated = [bool]$f.Gated }
        $old = $data.flags[$s]
        $wasGated = if ($was) { [bool]$was.gated } else { @($rows | Where-Object { $_.Warn -eq 'gated' }).Count -gt 0 -or -not $data.repos.Count }
        if ($f.Disabled) { & $keep $s 'locked' 'Hugging Face has switched it off.' }
        elseif ($f.Gated -and ($old.state -eq 'locked' -or -not $wasGated)) { & $keep $s 'locked' 'It now asks for a sign-in and for accepting terms. It did not before.' }
        elseif ($f.Moved) { & $keep $s 'moved' "It is now at $($f.Moved). Downloading still works." }

        # Changed? Your own copy is compared when there is one, otherwise the version seen at the last refresh.
        $mine = $null; $patterns = @(); $all = $false
        foreach ($m in $rows) {
            $wanted = @("$($m.Files)" -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('!') })
            if ($wanted.Count) { $patterns += $wanted } else { $all = $true }
            if (-not $mine -and $have[$m.Name] -and $have[$m.Name].Status -eq 'complete') { $mine = Read-Manifest $have[$m.Name].Folder }
        }
        if ($all) { $patterns = @() }
        $from = if ($was) { "$($was.sha)" } elseif ($mine) { "$($mine.rev)" } else { '' }
        if ($note.sha -and $from -match '^[0-9a-f]{40}$' -and $from -ne $note.sha) {
            if ($budget -le 0) { $note.sha = $from; $later++ }    # looked at in the next refresh
            else {
                $budget -= 1
                Write-Status "comparing with the sources $i/$($script:RepoFacts.Count)  [P] stop" ([int](100 * $i / $script:RepoFacts.Count))
                $new = Get-FileSums $s $note.sha $patterns
                $before = @{}
                if ($mine) { foreach ($x in $mine.files) { if ($x.sha256) { $before["$($x.path)"] = "$($x.sha256)" } } } else { $before = Get-FileSums $s $from $patterns }
                if ($null -eq $new) { $note.sha = $from }
                elseif ($null -ne $before) {
                    $replaced = @($before.Keys | Where-Object { $new[$_] -and $new[$_] -ne $before[$_] })
                    $removed = @($before.Keys | Where-Object { -not $new[$_] })
                    if ($replaced.Count + $removed.Count) {
                        $text = @($(if ($replaced.Count) { "$($replaced.Count) file(s) replaced" }), $(if ($removed.Count) { "$($removed.Count) removed" }) | Where-Object { $_ }) -join ', '
                        if (-not $flags[$s]) { $flags[$s] = @{ state = 'changed'; note = "$text at its source.$(if ($mine) { ' Your copy is the older version; keep it if you want both.' })"; since = $today } }
                    }
                }
            }
        }
        if (-not $flags[$s] -and $old -and $old.state -eq 'changed' -and "$($old.since)" -ge (Get-Date).AddDays(-$ChangedDays).ToString('yyyy-MM-dd')) { $flags[$s] = $old }
        $data.repos[$s] = $note
    }

    # The rest: software, maps, packs, data sets
    Write-Status 'comparing software and knowledge with their sources  [P] stop'
    $others = @($Models | Where-Object { $_.Source -match $NotHf -and -not $_.Source.StartsWith('osx:') })
    $dead = @(Get-DeadLinks $others)
    if ($dead.Count -gt 25) { Write-Warning "$($dead.Count) other pages seem gone at once, so that is not noted." } else { foreach ($s in $dead) { & $keep $s 'gone' 'Its page or file is not there any more.' } }

    if (Test-Pause) { return }
    $fresh = @($flags.Keys | Where-Object { $o = $data.flags[$_]; -not $o -or $o.state -ne $flags[$_].state })
    Write-Safely $WatchPath ([ordered]@{ date = $today; repos = $data.repos; flags = $flags } | ConvertTo-Json -Depth 5 -Compress)
    Import-Watch
    foreach ($s in $fresh) {
        $m = @($bySource[$s])[0]
        if (-not $m -or $flags[$s].state -eq 'moved') { continue }
        $script:FreshFlags += "$($m.Name) ($($flags[$s].state))"
        Write-Warning "#$($m.No) $($m.Name): $($FlagWords[$flags[$s].state].ToLower()).$(if ($have[$m.Name]) { ' You have a copy.' } else { ' You do not have a copy.' })"
    }
    if ($later) { Write-Host "$later more are compared at the next refresh." }
    $n = @{}; foreach ($x in $flags.Values) { $n[$x.state]++ }
    Write-Host "Compared with the sources: $([int]$n.gone) gone, $([int]$n.locked) locked, $([int]$n.changed) changed, $([int]$n.moved) moved." -ForegroundColor Green
}

# ---- the papers that belong to a download
# Next to every finished download goes a folder _about: the description page, the licence text, exactly which version it is, and
# SHA-256 sums that any checksum tool can read. So the copy still makes sense when its page is long gone.
$AboutName = '_about'
$LicenseNames = @{ 'apache-2.0' = 'Apache-2.0'; 'mit' = 'MIT'; 'cc-by-4.0' = 'CC-BY-4.0'; 'cc-by-sa-4.0' = 'CC-BY-SA-4.0'; 'cc-by-nc-4.0' = 'CC-BY-NC-4.0'; 'cc-by-nc-sa-4.0' = 'CC-BY-NC-SA-4.0'; 'cc-by-nc-nd-4.0' = 'CC-BY-NC-ND-4.0'; 'cc0-1.0' = 'CC0-1.0'; 'gpl-3.0' = 'GPL-3.0-only'; 'agpl-3.0' = 'AGPL-3.0-only'; 'lgpl-3.0' = 'LGPL-3.0-only'; 'gpl-2.0' = 'GPL-2.0-only'; 'bsd-3-clause' = 'BSD-3-Clause'; 'bsd-2-clause' = 'BSD-2-Clause'; 'bsl-1.0' = 'BSL-1.0'; 'openrail++' = ''; 'unlicense' = 'Unlicense' }

function Get-PageText([string]$Url) {
    try {
        $headers = @{ 'User-Agent' = 'AI-Model-Downloader' }
        if ($script:Token -and $Url.StartsWith("$HF/")) { $headers['Authorization'] = "Bearer $($script:Token)" }
        $r = Invoke-WebRequest -Uri $Url -Headers $headers -TimeoutSec 40 -SkipHttpErrorCheck
        if ($r.StatusCode -ne 200) { return '' }
        $text = if ($r.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($r.Content) } else { "$($r.Content)" }
        if ($text.Length -le 5MB) { return $text }
    }
    catch { Write-Verbose "$Url`: $($_.Exception.Message)" }
    ''
}

function Save-About($Model, [string]$Folder) {
    $man = Read-Manifest $Folder
    if (-not $man -or $man.status -ne 'complete') { return $false }
    $source = "$($man.source)"; if (-not $source) { $source = $Model.Source }
    $kind = if ($source -match $NotHf) { ($source -split ':', 2)[0] } else { 'hf' }
    $place = Join-Path $Folder $AboutName
    $page = ''; $license = "$($Model.License)"; $licenseText = ''; $licenseFrom = ''; $facts = $null
    $rev = if ("$($man.rev)") { "$($man.rev)" } else { 'main' }
    if ($kind -in 'hf', 'data') {
        $repo = $source -replace '^data:', ''
        $api = if ($kind -eq 'data') { 'datasets' } else { 'models' }
        $base = if ($kind -eq 'data') { "$HF/datasets/$repo" } else { "$HF/$repo" }
        try { $facts = (Invoke-Hf "$HF/api/$api/$repo/revision/$rev").Content | ConvertFrom-Json } catch { try { $facts = (Invoke-Hf "$HF/api/$api/$repo").Content | ConvertFrom-Json } catch { Write-Verbose 'No facts at the source.' } }
        $local = Join-Path $Folder 'README.md'
        $page = if ([IO.File]::Exists($local)) { [IO.File]::ReadAllText($local) } else { Get-PageText "$base/resolve/$rev/README.md" }
        foreach ($f in @($facts.siblings.rfilename | Where-Object { $_ -match '^(LICEN[SC]E|COPYING|NOTICE)[^/]*$' })) {
            $t = Get-PageText "$base/resolve/$rev/$([uri]::EscapeDataString($f))"
            if ($t) { $licenseText += "===== $f =====`n$t`n`n"; $licenseFrom = 'the files of this version' }
        }
        $tag = "$(@($facts.cardData.license)[0])"
        $link = "$($facts.cardData.license_link)"
        if (-not $licenseText -and $link -match '^https://huggingface\.co/[\w.-]+/[\w.-]+/(blob|resolve|raw)/') { $licenseText = Get-PageText ($link -replace '/(blob|raw)/', '/resolve/'); $licenseFrom = $link }
        if (-not $licenseText -and $LicenseNames[$tag]) { $licenseText = Get-PageText "https://raw.githubusercontent.com/spdx/license-list-data/main/text/$($LicenseNames[$tag]).txt"; $licenseFrom = "the standard text of $($LicenseNames[$tag]), because the repository holds no licence file" }
    }
    elseif ($source -match '^(?:gh:|web:https://github\.com/)([\w.-]+/[\w.-]+)') {
        $repo = $Matches[1]
        foreach ($f in 'README.md', 'readme.md', 'README.rst', 'README') { $page = Get-PageText "https://raw.githubusercontent.com/$repo/HEAD/$f"; if ($page) { break } }
        foreach ($f in 'LICENSE', 'LICENSE.txt', 'LICENSE.md', 'COPYING') { $licenseText = Get-PageText "https://raw.githubusercontent.com/$repo/HEAD/$f"; if ($licenseText) { $licenseFrom = "$f of the project"; break } }
    }

    # The checksums: what was noted at the download, and for the rest the file is read.
    $sums = [System.Collections.Generic.List[string]]::new(); $unread = 0
    foreach ($f in $man.files) {
        try { Assert-SafePath "$($f.path)" } catch { continue }
        $sha = "$($f.sha256)".ToLowerInvariant()
        if ($sha -notmatch '^[0-9a-f]{64}$') {
            $file = Join-Path $Folder $f.path
            if ($man.archive -or -not [IO.File]::Exists($file)) { $unread++; continue }
            $sha = Get-Sha256 $file "checksum of $($f.path)"
            if ($null -eq $sha) { return $false }    # stopped: tried again later
        }
        $sums.Add("$sha  $($f.path)")
    }

    $null = [IO.Directory]::CreateDirectory($place)
    # An older page or licence is never replaced by nothing.
    if ($page) { Write-Safely (Join-Path $place 'DESCRIPTION.md') $page }
    if ($licenseText) { Write-Safely (Join-Path $place 'LICENSE.txt') $licenseText }
    Write-Safely (Join-Path $place 'SHA256SUMS.txt') (($sums -join "`n") + "`n")
    if ($facts) { Write-Safely (Join-Path $place 'source.json') ($facts | ConvertTo-Json -Depth 12) }
    $published = if ($facts.createdAt) { ([datetime]$facts.createdAt).ToString('yyyy-MM-dd') } else { "$($Model.Released)" }
    $urls = @($man.files | ForEach-Object { "$($_.url)" } | Where-Object { $_ })
    $lines = @("$($Model.Name)", ('=' * "$($Model.Name)".Length), '', "What it is for:  $($Model.Use)", "Source:          $(Get-Link ([pscustomobject]@{ Source = $source }))")
    if ($man.rev) { $lines += "Exact version:   $($man.rev)" }
    if ($facts.author) { $lines += "Made by:         $($facts.author)" }
    if ($published) { $lines += "Published:       $published" }
    $lines += "Downloaded:      $($man.updated)"
    $lines += "Licence:         $license"
    $lines += "Licence text:    $(if ([IO.File]::Exists((Join-Path $place 'LICENSE.txt'))) { "LICENSE.txt$(if ($licenseFrom) { " (from $licenseFrom)" })" } else { 'not found at the source; look in DESCRIPTION.md' })"
    $lines += "Size:            $(Format-Size ([long]($man.files | Measure-Object size -Sum).Sum)) in $(@($man.files).Count) file(s)"
    $lines += '', 'Files and where they came from:'
    foreach ($f in $man.files) { $lines += "  $($f.path)$(if ($f.url) { "  <-  $($f.url)" })" }
    $lines += '', 'Check the files at any time: SHA256SUMS.txt holds their SHA-256 sums, in the format of sha256sum.'
    if ($unread) { $lines += "$unread small file(s) are packed and have no sum of their own there." }
    if ($man.archive) { $lines += "The files are packed in $($man.archive) (7-Zip). The sums are those of the unpacked files." }
    $lines += '', 'Written by AI Model Downloader.'
    Write-Safely (Join-Path $place 'ABOUT.txt') (($lines -join "`r`n") + "`r`n")
    $true
}

# For downloads that have no papers yet.
function Update-About($List) {
    $todo = @(foreach ($d in Get-Downloads) {
            if ($d.Status -ne 'complete') { continue }
            if ($List) { if (@($List | ForEach-Object { $_.Name }) -notcontains $d.Name) { continue } }
            elseif ([IO.File]::Exists((Join-Path (Join-Path $d.Folder $AboutName) 'ABOUT.txt'))) { continue }
            $d
        })
    $done = 0; $i = 0
    foreach ($d in $todo) {
        $i++
        if (Test-Pause) { Write-Host 'Stopped.'; break }
        $m = $Models | Where-Object { $_.Name -eq $d.Name } | Select-Object -First 1
        if (-not $m) { $man = Read-Manifest $d.Folder; $m = [pscustomobject]@{ No = 0; Name = $d.Name; Use = ''; License = 'see DESCRIPTION.md'; Source = "$($man.source)"; Released = '' } }
        Write-Status "saving description and licence $i/$($todo.Count)  [P] stop" ([int](100 * $i / $todo.Count))
        try { if (Save-About $m $d.Folder) { $done++ } } catch { Write-Warning "$($d.Name): description and licence not saved: $($_.Exception.Message)" }
    }
    if ($todo.Count) { Write-Host "Description, licence, version and checksums saved for $done download(s), each in its folder $AboutName." -ForegroundColor Green }
    elseif ($List) { Write-Host 'Only finished downloads can get these.' }
}

# ---- which engine is fastest here?
# Downloads the same big public file for a few seconds with every engine and setting, keeps the winner and deletes the rest.
$SpeedTestModel = [pscustomobject]@{ No = 0; Name = 'speed test'; Source = 'unsloth/Qwen3.6-27B-GGUF'; Files = 'Qwen3.6-27B-Q4_K_M.gguf' }
function Test-Speed([int]$Seconds = 12) {
    Reset-Pause
    $file = @(Get-HfPlan $SpeedTestModel | Sort-Object size -Descending)[0]
    $others = @(Get-HfTree $SpeedTestModel.Source $file.rev | ForEach-Object { $_.path } | Where-Object { $_ -ne $file.path }) -join ','
    $folder = Join-Path $script:Root '_speedtest'
    $keep = $script:Connections, $script:LimitMBps
    $results = @()
    $script:SpeedResult = $null
    try {
        $script:LimitMBps = 0.0
        foreach ($try in @(@('hfd', 8), @('hfd', 16), @('aria2', 8), @('aria2', 16), @('curl', 1))) {
            $engine, $connections = $try
            $exe = switch ($engine) { 'hfd' { Get-Tool 'hfdownloader' -Offer } 'aria2' { Get-Tool 'aria2c' -Offer } 'curl' { $script:Curl } }
            if (-not $exe -or ($engine -eq 'aria2' -and $script:Proxy -match '^socks5:')) { continue }
            if (Test-PauseKey) { Write-Host 'Stopped.'; return }
            if (Test-Path -LiteralPath $folder) { Remove-Item -LiteralPath $folder -Recurse -Force }
            $null = [IO.Directory]::CreateDirectory($folder)
            $script:Connections = $connections
            $partial = Join-Path $folder 'test.partial'
            $name = "$($EngineNames[$engine]), $connections connection$(if ($connections -gt 1) { 's' })"
            Write-Status "testing $name for $Seconds seconds  [P] stop"
            $script:PauseHit = $false
            $bytes = @{}
            $script:StopAt = [DateTime]::UtcNow.AddSeconds($Seconds)
            $watch = [System.Diagnostics.Stopwatch]::StartNew()
            $have = switch ($engine) {
                'curl' { (Invoke-Curl $file $partial 0 $file.size '[speed]').Have }
                'aria2' { (Invoke-Aria $file $partial 0 $file.size '[speed]' $exe).Have }
                'hfd' {
                    $null = Invoke-Watched -Exe $exe -Environment $(if ($script:Proxy) { @{ HTTPS_PROXY = $script:Proxy; HTTP_PROXY = $script:Proxy } } else { @{} }) -Arguments @('download', $SpeedTestModel.Source, '--revision', $file.rev, '--local-dir', $folder, '--no-manifest', '--exclude', $others, '--json', '--connections', "$connections") `
                        -OnLine { param($line, $isError) if ($line.StartsWith('{')) { try { $e = $line | ConvertFrom-Json } catch { return }; if ($e.event -eq 'file_progress') { $bytes[$e.path] = [long]$e.downloaded } } }
                    [long]($bytes.Values | Measure-Object -Sum).Sum
                }
            }
            $rate = [double]$have / [math]::Max(1.0, $watch.Elapsed.TotalSeconds)
            $script:StopAt = $null
            $results += [pscustomobject]@{ Engine = $engine; Connections = $connections; Name = $name; Rate = $rate }
            Write-Host ('  {0,-46} {1,10}/s' -f $name, (Format-Size ([long]$rate)))
        }
    }
    finally {
        $script:StopAt = $null
        $script:PauseHit = $false
        $script:Connections, $script:LimitMBps = $keep
        if (Test-Path -LiteralPath $folder) { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue }
    }
    $best = $results | Sort-Object Rate -Descending | Select-Object -First 1
    if (-not $best -or $best.Rate -le 0) { Write-Warning 'Nothing could be measured.'; return }
    $script:SpeedResult = @{ Engine = $best.Engine; Connections = $(if ($best.Connections -in 8, 16) { $best.Connections } else { 0 }) }
    Write-Host "Fastest here: $($best.Name), $(Format-Size ([long]$best.Rate))/s. This is now the setting." -ForegroundColor Green
}

function Use-SpeedResult($Result) {
    if (-not $Result) { return }
    $script:Downloader = $Result.Engine
    $script:Connections = [int]$Result.Connections
    Save-Config
}

# ---- what is trending
# The trending list lives in its own file. Entries that are not in the table get numbers from 5001 and stay
# known for as long as they are downloaded or waiting, so a resume always finds them.
# Never listed: anything about minors, undressing people or faking them.
$NeverListed = '(?i)undress|nudif|loli|shota|deepfake|(face|head|character)-?swap|onlyfans|underage|\bteens?\b|\bminors?\b|\bchild|schoolgirl|\bcunny'
# Adult language models are listed, adult picture, video and voice makers are not.
$AdultWords = '(?i)nsfw|porn|nude|erotic|erp\b|hentai|lewd|\bsex|not-for-all-audiences'
$NotListed = "$NeverListed|$($AdultWords.Substring(4))"
function Test-Listed($Hit) {
    $text = "$($Hit.id) $($Hit.tags -join ' ')"
    if ($text -match $NeverListed) { return $false }
    $text -notmatch $AdultWords -or "$($Hit.pipeline_tag)" -in 'text-generation', 'image-text-to-text'
}
$TrendSites = [ordered]@{
    'Hugging Face' = 'https://huggingface.co/models?sort=trending'; 'Ollama' = 'https://ollama.com/search?o=popular'; 'LM Studio' = 'https://lmstudio.ai/models'
    'OpenRouter' = 'https://openrouter.ai/rankings'; 'Artificial Analysis' = 'https://artificialanalysis.ai/leaderboards/models'; 'Kiwix library' = 'https://browse.library.kiwix.org/'
}
$script:Trend = $null

# Waiting downloads stay in the list, also when the trending or found list has moved on without them.
function Import-Kept {
    $known = [System.Collections.Generic.HashSet[string]]::new([string[]]@($Models.Name), [StringComparer]::OrdinalIgnoreCase)
    $extra = @(foreach ($i in $script:Items) {
            if (-not $i.Model -or -not $known.Add("$($i.Name)")) { continue }
            $m = $i.Model.PSObject.Copy(); $m.Rank = 0
            $no = 19999; while ($ByNo.ContainsKey($no)) { $no-- }
            $m.No = $no; $ByNo[$no] = $m; $i.No = $no
            $m
        })
    if ($extra.Count) { $script:Models = @($Models) + $extra }
    $noOf = @{}; foreach ($m in $Models) { if (-not $noOf.ContainsKey($m.Name)) { $noOf[$m.Name] = $m.No } }
    foreach ($i in $script:Items) { if ($noOf[$i.Name]) { $i.No = $noOf[$i.Name] } }
}
# From the queue file, so only what a list entry can really look like
function ConvertTo-KeptModel($d) {
    if (-not $d -or -not "$($d.Name)" -or "$($d.Source)" -notmatch '^((data|gh|web|file|dir|zim|osx):)?[^\s"'']+$' -or "$($d.Files)" -match '\.\.' -or "$($d.GB)" -notmatch '^(-|\d+(\.\d+)?)$') { return $null }
    [pscustomobject]@{ No = 0; Set = "$($d.Set)"; Name = "$($d.Name)"; GB = "$($d.GB)"; Use = "$($d.Use)"; License = "$($d.License)"; Source = "$($d.Source)"; Files = "$($d.Files)"; Warn = "$($d.Warn)"
        Category = "$($d.Category)"; Unc = [bool]$d.Unc; Kind = "$($d.Kind)"; Dl30 = [long]$d.Dl30; DlAll = [long]$d.DlAll; Likes = [long]$d.Likes; Released = "$($d.Released)"; Rank = 0 }
}
function Import-Trending { Import-TrendList; Import-Links; if ($script:Items -and $script:Items.Count) { Import-Kept } }
function Import-TrendList {
    $script:Models = @($Models | Where-Object { $_.No -lt 5000 })
    Import-Found
    foreach ($n in @($ByNo.Keys | Where-Object { $_ -ge 5000 -and $_ -lt 20000 })) { $ByNo.Remove($n) }
    foreach ($m in $Models) { $m.Rank = 0 }
    if (-not [IO.File]::Exists($TrendPath)) { return }
    try { $script:Trend = [IO.File]::ReadAllText($TrendPath) | ConvertFrom-Json } catch { Write-Verbose 'Trending list not readable.'; return }
    $extra = @(foreach ($x in $script:Trend.models) {
            if ("$($x.Source)" -notmatch '^[\w.-]+/[\w.-]+$' -or "$($x.GB)" -notmatch '^\d+(\.\d+)?$' -or ($x.No -as [int]) -lt 5001 -or "$($x.Files)" -match '\.\.') { continue }
            [pscustomobject]@{
                No = [int]$x.No; Set = "$($x.Set)"; Name = "$($x.Name)"; GB = "$($x.GB)"; Use = "$($x.Use)"; License = "$($x.License)"; Source = "$($x.Source)"; Files = "$($x.Files)"; Warn = "$($x.Warn)"
                Category = 'Trending now'; Unc = [bool]$x.Unc; Kind = 'model'; Dl30 = [long]$x.Dl30; DlAll = [long]$x.DlAll; Likes = [long]$x.Likes; Released = "$($x.Released)"; Rank = 0
            }
        })
    $known = [System.Collections.Generic.HashSet[string]]::new([string[]]@($Models.Name | ForEach-Object { Get-SafeName $_ }), [StringComparer]::OrdinalIgnoreCase)
    $extra = @($extra | Where-Object { $known.Add((Get-SafeName $_.Name)) })
    $script:Models = @($Models) + $extra
    foreach ($m in $extra) { $ByNo[$m.No] = $m }
    $script:MaxNo = ($Models | Measure-Object -Property No -Maximum).Maximum
    $rankOf = @{}
    $i = 0
    foreach ($s in $script:Trend.ranks) { $i++; $rankOf["$s"] = $i }
    foreach ($m in $Models) { if ($rankOf.ContainsKey($m.Source)) { $m.Rank = $rankOf[$m.Source] } }
}

function Update-Trending {
    Write-Host 'Looking up what is trending...'
    $fields = ('gated', 'pipeline_tag', 'downloads', 'downloadsAllTime', 'likes', 'createdAt', 'tags' | ForEach-Object { "expand%5B%5D=$_" }) -join '&'
    $hot = @(Invoke-RestMethod -Uri "$HF/api/models?sort=trendingScore&limit=80&$fields" -TimeoutSec 60 | ForEach-Object { $_ })
    $found = [System.Collections.Generic.List[object]]::new()
    foreach ($h in $hot) { if (Test-Listed $h) { $found.Add($h) } }
    Write-Host "  Hugging Face: $($found.Count) models"
    # OpenRouter shows which open models people rent; its list says which repository each one comes from.
    try {
        $routes = @((Invoke-RestMethod -Uri 'https://openrouter.ai/api/v1/models' -TimeoutSec 60).data | Where-Object { $_.hugging_face_id } | Sort-Object created -Descending |
                ForEach-Object { "$($_.hugging_face_id)" } | Select-Object -Unique | Where-Object { $_ -match '^[\w.-]+/[\w.-]+$' -and $_ -notmatch $NotListed } | Select-Object -First 30)
        $have = @($found | ForEach-Object { $_.id })
        foreach ($r in $routes) {
            if ($have -contains $r) { continue }
            try { $found.Add((Invoke-RestMethod -Uri "$HF/api/models/${r}?$fields" -TimeoutSec 30)) } catch { Write-Verbose "$r is not on Hugging Face" }
        }
        Write-Host "  OpenRouter: $($routes.Count) recent open models"
    }
    catch { Write-Warning "OpenRouter did not answer: $($_.Exception.Message)" }
    $ollama = @()
    try {
        $ollama = @([regex]::Matches((Invoke-WebRequest -Uri $TrendSites['Ollama'] -TimeoutSec 60).Content, 'href="/library/([\w.-]+)"') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique | Select-Object -First 30)
        Write-Host "  Ollama: $($ollama.Count) popular names"
    }
    catch { Write-Warning "Ollama did not answer: $($_.Exception.Message)" }

    $bySource = @{}
    foreach ($m in $Models) { $bySource[$m.Source] = $m }
    $rows = [System.Collections.Generic.List[object]]::new()
    $have = @(Get-Downloads | ForEach-Object { $_.Name })
    $waiting = @(Read-QueueFile | ForEach-Object { $_.Name })
    $next = 5001
    # keep earlier finds that are downloaded or waiting
    foreach ($m in $Models | Where-Object { $_.No -ge 5000 -and $_.No -lt 20000 }) {
        if ($m.No -ge $next) { $next = $m.No + 1 }
        if ($have -contains $m.Name -or $waiting -contains $m.Name -or @($found | Where-Object { $_.id -eq $m.Source }).Count) { $rows.Add($m) }
    }
    $i = 0
    foreach ($h in $found) {
        $i++
        if (Test-Pause) { Write-Host 'Stopped.'; return }
        Write-Status "reading $i/$($found.Count)  [P] stop" ([int](100 * $i / $found.Count))
        if ($bySource.ContainsKey($h.id)) { continue }
        try {
            $info = Invoke-RestMethod -Uri "$HF/api/models/$($h.id)?blobs=true" -TimeoutSec 60
            $pick = Select-ModelFiles @($info.siblings | ForEach-Object { [pscustomobject]@{ path = "$($_.rfilename)"; size = [long]$_.size } })
            if (-not $pick -or $pick.Size -lt 1MB) { continue }
            $license = "$($info.cardData.license_name)"
            if (-not $license) { $license = "$(@($info.cardData.license)[0])" }
            if (-not $license) { $license = 'unstated' }
            $gb = [math]::Round($pick.Size / 1e9, 1)
            $name = (($h.id -split '/')[1] -replace '(?i)[-_.]gguf\b', '')
            if ($pick.Tag) { $name += " $($pick.Tag)" }
            $rows.Add([pscustomobject]@{
                    No = $next++; Set = $(if ($license -notmatch '^(apache-2\.0|mit|bsd.*|cc-by-4\.0|cc0-1\.0)$') { 'Lic' } elseif ($gb -le 6) { 'Small' } else { 'Extra' })
                    Name = ($name -replace '\|', ' '); GB = [string]::Format([cultureinfo]::InvariantCulture, '{0:0.0}', [math]::Max(0.1, $gb)); Use = $(if ($h.pipeline_tag) { ("$($h.pipeline_tag)" -replace '-', ' ') } else { 'Model' })
                    License = $license; Source = $h.id; Files = $pick.Files; Warn = $(if ($h.gated) { 'gated' } else { '' }); Unc = ($h.id -match '(?i)abliterat|uncensor|heretic')
                    Dl30 = [long]$h.downloads; DlAll = [long]$h.downloadsAllTime; Likes = [long]$h.likes; Released = $(if ($h.createdAt) { ([datetime]$h.createdAt).ToString('yyyy-MM-dd') } else { '' })
                })
        }
        catch { Write-Verbose "$($h.id): $($_.Exception.Message)" }
    }
    Write-Safely $TrendPath ([ordered]@{ date = (Get-Date -Format 'yyyy-MM-dd HH:mm'); ranks = @($found | ForEach-Object { $_.id }); ollama = $ollama
            models = @($rows | Select-Object No, Set, Name, GB, Use, License, Source, Files, Warn, Unc, Dl30, DlAll, Likes, Released) } | ConvertTo-Json -Depth 5)
    Import-Trending
    $new = @($Models | Where-Object { $_.No -ge 5000 -and $_.Rank }).Count
    Write-Host "Trending now: $(@($Models | Where-Object { $_.Rank }).Count) models, $new of them not in the regular list." -ForegroundColor Green
}

# ---- is there a newer version of what you have?
function Test-Updates {
    $done = @(Get-Downloads | Where-Object { $_.Status -eq 'complete' })
    if (-not $done.Count) { Write-Host 'Nothing downloaded yet.'; return }
    Reset-Pause
    $newer = 0; $i = 0
    foreach ($d in $done) {
        $i++
        if (Test-Pause) { Write-Host 'Stopped.'; return }
        $model = $Models | Where-Object { $_.Name -eq $d.Name } | Select-Object -First 1
        if (-not $model -or $model.Source -match '^(gh|web|osx):') { continue }
        Write-Status "checking $i/$($done.Count)  [P] stop" ([int](100 * $i / $done.Count))
        try {
            $man = Read-Manifest $d.Folder
            $old = @{}
            foreach ($f in $man.files) { $old["$($f.path)"] = $f }
            $plan = @(Get-Plan $model 3>$null)
            $changed = @($plan | Where-Object { $o = $old["$($_.path)"]; -not $o -or ($_.sha256 -and $o.sha256 -and $_.sha256 -ne $o.sha256) -or ($model.Source.StartsWith('file:') -and "$($_.rev)" -ne "$($o.rev)") -or ($_.size -and $o.size -and [long]$_.size -ne [long]$o.size) })
            if ($changed.Count) {
                $newer++
                Write-Host ''
                Write-Host ("#{0} {1}: {2} file(s) changed at the source ({3}). Download it again to update." -f $model.No, $model.Name, $changed.Count, (Format-Size ([long]($changed | Measure-Object size -Sum).Sum))) -ForegroundColor Yellow
            }
        }
        catch { Write-Host ''; Write-Warning "#$($model.No) $($model.Name): $($_.Exception.Message)" }
    }
    Write-Host ''
    if ($newer) { Write-Host "$newer of $($done.Count) downloads have a newer version." } else { Write-Host "All $($done.Count) downloads match the current versions." -ForegroundColor Green }
}

# ------------------------------------------------------------ screens ------------------------------------------------------------

function Show-Models([string]$Filter) {
    $status = @{}
    foreach ($d in Get-Downloads) { $status[$d.Name] = $d.Status }
    # extra words: sort <column>, min <downloads>, rev, unc. Everything else is searched for in the text.
    $tokens = @("$Filter" -split '\s+' | Where-Object { $_ })
    $sortKey = ''; $reverse = $false; $minDl = [long]0; $unc = $false; $fitOnly = $false; $trendOnly = $false; $spaceOnly = $false; $words = @()
    for ($i = 0; $i -lt $tokens.Count; $i++) {
        $word = $tokens[$i].ToLower()
        if ($word -eq 'sort' -and $i + 1 -lt $tokens.Count) { $sortKey = $tokens[++$i].ToLower() }
        elseif ($word -eq 'min' -and $i + 1 -lt $tokens.Count) { $minDl = ConvertTo-Number $tokens[++$i] }
        elseif ($word -in 'rev', 'reverse') { $reverse = $true }
        elseif ($word -in 'unc', 'uncensored') { $unc = $true }
        elseif ($word -eq 'fit') { $fitOnly = $true }
        elseif ($word -in 'trend', 'trending') { $trendOnly = $true }
        elseif ($word -in 'space', 'room') { $spaceOnly = $true }
        else { $words += $tokens[$i] }
    }
    if ($sortKey -and -not $SortKeys.Contains($sortKey)) {
        Write-Host "Sort by one of: $($SortKeys.Keys -join ', ')" -ForegroundColor Yellow
        return
    }
    $rows = @($Models)
    if ($words.Count) {
        $pattern = '*' + [WildcardPattern]::Escape($words -join ' ') + '*'
        $rows = @($rows | Where-Object { "$($_.Set) $($_.Name) $($_.Use) $($_.License) $($_.Category)" -like $pattern })
    }
    if ($unc) { $rows = @($rows | Where-Object { $_.Unc }) }
    if ($spaceOnly) { $rows = @($rows | Where-Object { -not (Test-NoSpace $_) }) }
    if ($fitOnly) {
        if (-not $script:Hw) { Update-Hardware }
        if (-not $script:Hw -or $script:Hw.vramGB -le 0) { Write-Host 'Tell me your video memory first, for example:  HW 24' -ForegroundColor Yellow; return }
        $rows = @($rows | Where-Object { (Get-Fit $_) -eq 'gpu' })
    }
    if ($trendOnly) { $rows = @($rows | Where-Object { $_.Rank } | Sort-Object Rank); if (-not $rows.Count) { Write-Host 'Type TREND first.'; return } }
    if ($minDl) { $rows = @($rows | Where-Object { $_.Dl30 -ge $minDl }) }
    $sorting = [bool]$sortKey -and $sortKey -ne 'table'
    $rows = @(Get-SortedModels $rows $sortKey $reverse)
    Write-Host ("`
{0,4} {1,-4} {2,-5} {3,-36} {4,6} {5,7} {6,7}  {7,-30} {8,-24} {9,-19} {10}" -f 'No', 'Have', 'Set', 'Name', 'GB', '30 days', 'All', 'Use', 'License', 'Fit', 'Made by') -ForegroundColor Cyan
    $lastCategory = ''
    foreach ($m in $rows) {
        if (-not $sorting -and $m.Category -ne $lastCategory) { Write-Host "  -- $($m.Category)" -ForegroundColor DarkCyan; $lastCategory = $m.Category }
        $mark = ''
        if ($status.ContainsKey($m.Name)) { $mark = if ($status[$m.Name] -eq 'complete') { 'DONE' } else { 'PART' } }
        $line = ('{0,4} {1,-4} {2,-5} {3,-36} {4,6} {5,7} {6,7}  {7,-30} {8,-24} {9,-19} {10}' -f $m.No, $mark, $m.Set, $m.Name, $m.GB, (Format-Count $m.Dl30), (Format-Count $m.DlAll), $m.Use, $m.License, (Get-FitText $m), (Get-Trust $m))
        $color = $RatingColor[(Get-Rating $m)]
        if ($color) { Write-Host $line -ForegroundColor $color } else { Write-Host $line }
    }
    if ($script:Hw -and $script:Hw.vramGB -gt 0) {
        Write-Host 'Colours for this PC:  ' -NoNewline -ForegroundColor DarkGray
        Write-Host 'GREEN runs well' -NoNewline -ForegroundColor Green
        Write-Host '   ' -NoNewline
        Write-Host 'YELLOW medium or slower' -NoNewline -ForegroundColor Yellow
        Write-Host '   ' -NoNewline
        Write-Host 'RED poor or will not fit' -ForegroundColor Red
    }
    if ($script:Hw) { Write-Host ("Fit is worked out for: {0}" -f ((Get-HardwareText) -replace "`n", ' - ')) -ForegroundColor DarkGray } else { Write-Host 'Type HW to read your graphics card; then the Fit column and  L fit  work.' -ForegroundColor DarkGray }
    if ($script:StatsDate) { Write-Host "Download counts from Hugging Face, $script:StatsDate. Press N to refresh. Programs show none." -ForegroundColor DarkGray }
}

function Get-StateText($d) { if ($d.Packed) { return 'PACKED' }; $s = $StateText["$($d.Status)"]; if ($s) { $s } else { 'UNFINISHED' } }

function Show-Downloads {
    $items = @(Get-Downloads)
    if (-not $items.Count) { Write-Host "Nothing downloaded yet in $script:Root"; return }
    Write-Host "`nDownloads in $script:Root" -ForegroundColor Cyan
    $sum = 0L
    foreach ($d in $items | Sort-Object Name) {
        $no = ($Models | Where-Object { $_.Name -eq $d.Name } | Select-Object -First 1).No
        $state = Get-StateText $d
        $amount = if ($d.Status -ne 'complete' -and $d.Total -gt 0) { "$(Format-Size $d.Have) of $(Format-Size $d.Total)" } else { Format-Size $d.Have }
        Write-Host ('{0,4}  {1,-10} {2,-34} {3}' -f $no, $state, $d.Name, $amount)
        $sum += $d.Have
    }
    Write-Host "Total on disk: $(Format-Size $sum)"
}

function Test-Download($Model) {
    $folder = Get-ModelFolder $Model.Name
    $man = Read-Manifest $folder
    if (-not $man) { Write-Host "#$($Model.No) $($Model.Name): not downloaded."; return }
    Write-Host ("`nChecking #{0} {1}  (P stops)" -f $Model.No, $Model.Name) -ForegroundColor Cyan
    $bad = 0
    Reset-Pause
    if ($man.archive) {
        $exe = Get-Tool '7zr' -Offer
        if (-not $exe) { return }
        Assert-SafePath "$($man.archive)"
        $r = Invoke-Watched -Exe $exe -Arguments @('t', '-y', (Join-Path $folder $man.archive)) -OnTick { Write-Status "checking $($man.archive)  [P] stop" }
        if ($r.Paused) { Write-Host 'Stopped.' } elseif ($r.Code -eq 0) { Write-Host "  OK         $($man.archive) (packed)" -ForegroundColor Green } else { Write-Warning "The packed copy $($man.archive) is damaged." }
        return
    }
    foreach ($file in $man.files) {
        if (Test-Pause) { Write-Host 'Stopped.'; return }
        try { Assert-SafePath "$($file.path)" } catch { Write-Host "  BAD NAME   $($file.path)  (the record was changed; not reading it)" -ForegroundColor Red; $bad++; continue }
        $path = Join-Path $folder $file.path
        if (-not [IO.File]::Exists($path)) { Write-Host "  MISSING    $($file.path)" -ForegroundColor Red; $bad++; continue }
        if ($file.size -gt 0 -and (Get-Length $path) -ne $file.size) { Write-Host "  BAD SIZE   $($file.path)" -ForegroundColor Red; $bad++; continue }
        if (-not $file.sha256) { Write-Host "  OK (size)  $($file.path)"; continue }
        $hash = Get-Sha256 $path '  '
        if ($null -eq $hash) { Write-Host "`nStopped."; return }
        Write-Host ''
        if ($hash -eq $file.sha256) { Write-Host "  OK         $($file.path)" -ForegroundColor Green }
        else { Write-Host "  BAD HASH   $($file.path)" -ForegroundColor Red; $bad++ }
    }
    if ($bad) { Write-Warning "$bad file(s) have a problem. Delete the folder and download again: $folder" }
    else { Write-Host 'No problems found.' }
}

# One list of shortcuts and one set of questions, used by the window and by the web page.
$Shortcuts = @(
    , @('D', 'Download the ticked items (adds them to the queue)')
    , @('P', 'Pause or continue all downloads')
    , @('O', 'Pause or continue everything except what is running now')
    , @('V', 'Estimate the speed of everything that waits, or stop that test')
    , @('Z', 'Sort the queue by size: smallest first, then largest first')
    , @('F', 'Show or hide the separate files of everything in the queue')
    , @('R', 'Resume everything unfinished')
    , @('Q', 'Open or close the download manager')
    , @('S', 'Options: timetable, speed, folders and all other settings')
    , @('T', 'Refresh the trending list')
    , @('1 2 3 4', 'Models, Trending, Knowledge, Software')
    , @('/ or Ctrl+F', 'Search (on a Mac: / or Cmd+K)')
    , @('A', 'Tick everything in the open categories, except what you have already')
    , @('C', 'Clear all ticks')
    , @('G', 'Read my graphics card, processor, memory and drives')
    , @('M', 'Verify a file against an MD5 / SHA checksum')
    , @('K', 'Archive tools: planner, drives, health, rules, trials, alerts')
    , @('B', 'Organize my downloads into folders like the list')
    , @('N', 'Add a download by its link')
    , @('W', 'Phone remote: control the downloads from your phone')
    , @('E', 'Open or close all categories')
    , @('L', 'Show or hide the status log')
    , @('I', 'Dark or light theme')
    , @('? or F1', 'This list')
    , @('H', 'Instructions and questions')
    , @('Esc', 'Close a pop-up, or empty the search box')
)
$Steps = @(
    'Choose your folders when the app asks for them (or later with Change Folder). A big drive is best: the whole list is far larger than any single disk.'
    'Press Detect GPU, CPU and RAM. Models are then marked green (runs well), yellow (slower) or red (too big or no room).'
    'Press Test My Speed once. It tries every download engine for a few seconds and keeps the fastest.'
    'Tick what you want and press Download Selected. You can keep adding while others are running.'
    'Open the download manager (Q) to pause, continue, reorder or remove each download. Drag the three lines to change the order, and tick several to do it with all of them.'
    'When a download is done, open it in a program from the Software tab. LM Studio is the easiest start for chat models.'
)
$Faq = @(
    , @('Where do I start?', 'Tick a Core model with a green outline that fits your card, and LM Studio in the Software tab. GGUF models open in LM Studio, Ollama, KoboldCpp and llama.cpp.')
    , @('What happens if the power goes out or Windows restarts?', 'Nothing finished is lost. While downloads run, the program asks Windows to open it again after a restart, and it then carries on by itself. Windows shows its permission question first. Downloads you paused yourself stay paused.')
    , @('Why does a finished download still say Joining, Checking or Moving?', 'Everything is fetched, and this PC is putting the pieces together, comparing the checksum or moving it to its folder. That does not hold up the next download: as soon as a file starts its check, the next one starts downloading. Checks take turns, one file at a time. On a hard disk joining takes minutes, so there the program normally uses curl, which has nothing to join.')
    , @('How do I avoid downloading something twice?', 'A green tick on a card means you have it. A blue arrow means it is in the queue, an orange sign means it is half done, and a grey one means it is on a drive that is not connected or that you have another version. The box in front of a category ticks everything in it except what you have or what is waiting.')
    , @('How do I know whether it all fits on my disk?', 'Under the ticked items, and at the top of the download manager, you see for every drive how much is needed and how much is free. It turns red when there is not enough, and says how much is short. Waiting downloads that will not fit any more say so in their row. Half-finished ones count only for what is left, and what you have already does not count.')
    , @('Is my queue still there after I close the browser or the app?', 'Yes. Closing the browser changes nothing: the downloads run on in the black window. Start Web Page again brings the page back. When you close the app itself, the whole queue is kept, with its order, pauses and folders, and carries on when you open the app again. If you had paused everything, it stays paused. You can change that in Options.')
    , @('What if the internet drops?', 'It waits until the connection is back and carries on. It does not give up on the queue.')
    , @('How do I download only at night?', 'Open Options (S), Schedule. Switch the timetable on and add the hours you want, or press Nights. Outside those hours downloads wait, or run slowly if you prefer that. Keep the app open. Download now anyway ignores the timetable until its next change.')
    , @('My internet is slow for everyone while this runs. What can I do?', 'Open Options (S), Speed. The speed limit counts for all downloads together and works at once. Or switch on the network watch: it measures how quickly your router and the internet answer, slows down when that takes longer than your threshold, and speeds up again when it is calm. A threshold of 20 ms reacts early, 100 ms late.')
    , @('How are the speeds in the queue estimated?', 'Press Estimate speeds in the download manager (V). For each waiting download it fetches a few megabytes of its largest file, measures, and throws them away. That takes a few seconds and at most about 16 MB each. The estimate is never higher than your drive or your own speed limit allows. It is one moment over one connection, so the real speed can differ, and it comes out lower while something else is downloading. After that, Fastest first puts the quickest ones on top.')
    , @('How do I change the order of the queue, or pause several at once?', 'Open the download manager (Q) and drag a waiting download by the three lines next to its name. That also works while others are downloading; those carry on. Tick several, or use Select all, paused or failed, and you can pause, resume, remove or move them together. Dragging one that is ticked moves all that are ticked.')
    , @('Can I see the separate files of a download?', 'Yes. Press Show files under an item in the download manager, or Show all files (F) for all of them. You see the name, size and state of each file. For something that has not started yet they are looked up at its source.')
    , @('What happens to a download that is very slow?', 'After a minute below 1 MB/s it moves to the bottom of the queue, and the next one starts. What it has is kept, and it goes on from there when its turn comes again. You can change the speed and the time, or switch this off, in Options, Speed. When three in a row are slow, the cause is your line or drive, so it stops moving things for half an hour.')
    , @('Why is a download so slow?', 'Press Find out why it is slow in Options, Speed. It measures Hugging Face, GitHub and your drive, looks at your limits, and says which of them holds it back. The answer is saved as Speed report.txt next to the program.')
    , @('How do I make downloads faster?', 'Press Test My Speed. Two or more downloads at once help when single files are slow. A Wi-Fi link or a slow hard drive is often the real limit.')
    , @('What does the percentage with the thumb mean?', 'Hugging Face and GitHub have likes and stars, but no reviews and no down-votes. The community score combines likes or stars with downloads. Thumbs up is 60% or more. It shows how well liked something is, not how good its answers are. New models start low.')
    , @('What do Core, Extra, Small and Restricted licence mean?', 'Core is a good first choice. Small is about 6 GB or less. Restricted licence means the maker sets extra conditions; read the licence on its page.')
    , @('Should I pack finished downloads?', 'It helps for original weights (the ones that are not GGUF), often by about a quarter. GGUF files and Kiwix packs are compressed already and hardly shrink, so the When it saves space setting leaves them alone. A packed model must be unpacked before use.')
    , @('How do I open the knowledge packs?', 'Kiwix reader opens the .zim packs, Zeal shows programming manuals, OpenCPN shows the NOAA charts, and QGIS opens the map files.')
    , @('How do I update charts and packs?', 'Tick them again and press Download. NOAA charts, maps and Kiwix packs are fetched only when there is a newer version. The old file is kept with .old behind its name. For navigation, always use current official charts.')
    , @('Why does it ask for administrator rights?', 'So downloads can go to protected folders. If you answer no, it still works in normal folders. A network drive letter is often invisible to administrator programs; use its full \\server\share name.')
    , @('A model asks me to sign in. What now?', 'Open its page, accept the terms with your Hugging Face account, make a read token there and paste it with the Hugging Face Token button. The token is kept in memory only.')
    , @('How does the proxy option work?', 'Enter the address of a proxy you have, from a paid service or your own server, as http://address:port or socks5://address:port. Sites then see that address instead of yours. If the proxy stops, downloads wait; they never switch to your own connection. A proxy is usually slower. It does not make you anonymous: whoever runs the proxy sees which sites you use, a Hugging Face token still shows who you are, and pages opened in your browser do not go through it. A VPN covers the whole PC and needs no setting here. Its password is not saved, so after a restart you enter it again.')
    , @('Can other people reach the web page?', 'No. It answers only this PC, and only the browser tab that was opened with the right key. With the phone remote on, your own paired phones get in as well, and nobody else.')
    , @('How do I control the downloads from my phone?', 'Press Phone remote (W) and switch it on. It uses Tailscale, a free private network between your own devices: install it on the PC and on the phone, and sign in with the same account. Then point the camera of the phone at the code on the PC. On an iPhone, tap Share and Add to Home Screen, and open it from there from then on. The phone shows the same page and can do what the PC page can. It works from anywhere, as long as the PC is awake and this program is open.')
    , @('Is the phone remote safe?', 'The page is not put on the internet. Tailscale encrypts everything between your devices. A request gets in only when it comes from your own Tailscale account and from a phone that was paired with a code shown on the PC. The code works once, for ten minutes and five tries. A paired phone can do everything the page can, so remove it on the PC when you lose it. Phones cannot let in other phones.')
    , @('How do notifications on my phone work?', 'Open the remote from the Home Screen of the phone, go to Tools, Phone remote, and switch notifications on. You then get one when a download needs an answer, and for the other things you ticked under Archive tools, Alerts. Tap it to answer. While a question waits, the next download starts after ten minutes; you can change that in Options. The text is encrypted for your phone, so Apple or Google cannot read it.')
    , @('Why can my phone not reach the PC?', 'Check that Tailscale is switched on on the phone, that the PC is awake and that this program is open. After Windows restarts, it asks for permission on the PC before the program opens again; nobody can answer that from the phone. If the PC falls asleep when nothing is downloading, tick Keep this PC awake in Options, Phone remote.')
    , @('Can I download something that is not in the list?', 'Yes. Press Add by link (N) and paste the link of a model or dataset on Hugging Face, a project on GitHub, or a direct link to a file. The PC looks up what is there and you choose the files. It then joins the queue and stays in the list under Added by link.')
    , @('What does the PC detector read?', 'Press Detect GPU, CPU and RAM (G). It reads your graphics cards and their memory, your processor (cores, speed, AVX2 and AVX-512), your computer memory (size, type, speed, modules, free slots) and your drives. It runs by itself the first time. The result colours the list green, yellow or red. Everything is read on this PC and nothing is sent anywhere. If a number is wrong, press Set memory by hand.')
    , @('What do the live meters show?', 'GPU load, temperature and power, video memory, processor load and computer memory in use, read every two seconds while the app is open. NVIDIA cards are read with the tool that comes with their driver. For AMD and Intel graphics the counters of Windows are used, which know no temperature. With several cards you see the largest one. Yellow means above 75%, red above 90%.')
    , @('How does the list stay up to date?', 'It refreshes by itself every 12 hours: it looks through every category for popular models that are not in the list yet, and fetches the trending list, likes, downloads and scores again. While the app is closed a Windows task named AI Model Downloader - refresh list does it, as you and without administrator rights. New entries are under Just added on the web page for two weeks. Choose another time or Never under Refresh by itself; Never also removes the task. Hugging Face has no written reviews, so the score comes from likes and downloads.')
    , @('How do I plan a big archive?', 'Press Archive tools (K) and pick a ready-made setup, or set the planner yourself. Make a plan only shows a list. Tick these in the list lets you look through it first; Download the whole plan starts it. The plan never goes over the size you give it. Without a size it uses the free room on your drives.')
    , @('Where do my downloads go?', 'You choose that each time the app opens: one folder for completed downloads, and if you like another one for unfinished files. With a separate folder, a download moves to its final place when it is complete and checked. Take away the tick at Ask me every time to stop the question; Change Folder brings it back.')
    , @('What can I do with a right click?', 'Right click anywhere, or hold your finger there on a phone. In the list you can select everything in the open categories, deselect all and download what is selected. On an item you can also select or download just that one, take its whole category, or see its details. In the download manager you can pause, resume, remove or move what is selected: up, down, to the front or to the back.')
    , @('Can one download go somewhere else?', 'Yes. Right click it in the download manager and choose a destination. That works while it waits, runs or is paused, and moves it if it is finished. Nothing is downloaded twice. A new folder is remembered under Drives and second copies.')
    , @('How do I organize my downloads into folders?', 'Press Organize into folders (B). You see the plan first: Models, Software and Knowledge, and in each the sections of this list. Press Organize to do it. Folders are only moved on their own drive, so it takes seconds and needs no extra space. What is still downloading, waiting or unfinished is never moved, and neither is anything in the folder for unfinished downloads. The same goes for a folder you added files to, unless you tick the box for it. Put everything back undoes it.')
    , @('Do my programs still find a model after organizing?', 'What you sent to LM Studio or Ollama keeps working. If you pointed another program, a shortcut or a script at a file in the download folder, give it the new place, or press Put everything back.')
    , @('How do I use several drives?', 'Under Archive tools, Drives and second copies, add a folder on each drive. A drive for downloads holds other items than the main folder. A drive for second copies holds the same ones again. When a drive is unplugged, the list still shows what is on it.')
    , @('What does a health check do?', 'It reads every file again and compares it with its checksum. Damage is repaired from repair data, then from the second copy, and if you allow it by downloading the file again. A file that is fetched again leaves the damaged one next to it with .damaged behind its name.')
    , @('Can it download by itself?', 'Only if you switch it on under Download by itself. The rules run after each list refresh while the app is open, and keep to your limits for size, month and number. What the closed-app refresh finds is handled the next time you open the app.')
    , @('How do phone alerts work?', 'The simplest is ntfy: install its app, subscribe to a long topic name you make up, and enter that name under Alerts. Anybody who knows the name can read the messages, so choose Only numbers if that matters. Discord, Telegram and your own web address work too. On Windows your topic, token or address is kept encrypted for your account.')
    , @('What does Disappearing show?', 'Every refresh compares each entry with its source. Gone means deleted or made private. Locked means it now asks for a sign-in, or was switched off. Changed means the model files themselves were replaced or removed; that note stays for 30 days. Moved means it has a new address and still works. The ones you have no copy of come first. A model that is already gone cannot be downloaded any more, so fetch locked and changed ones you care about soon. It cannot warn you before a maker deletes something.')
    , @('What is the _about folder in each download?', 'Its papers: ABOUT.txt (what it is, the exact version, where every file came from), DESCRIPTION.md (its page), LICENSE.txt, SHA256SUMS.txt for checking the files years from now, and source.json. Every new download gets one, and each refresh adds it to older downloads. Save description and licence makes them again.')
    , @('How do I verify a file after a download?', 'Press Verify a file (M). Pick the downloaded file, or any other file on this PC. The checksums its publisher lists appear; pick one, or paste one from a website. Press Verify this file and compare: yours and the listed one are shown one above the other, with a clear match or no match.')
    , @('What does a matching checksum prove?', 'That your file is exactly the one its publisher lists: complete, not damaged and not swapped on the way to you. It does not prove that the publisher is honest. SHA-256 is the strong one. MD5 is fine for finding damage, but somebody skilled can make a different file with the same MD5, so trust SHA-256 when both are listed. Hugging Face and GitHub list SHA-256 only, Kiwix lists both, the map servers list MD5, the NOAA server gives an MD5 for the Coast Pilots, and OpenStax and the NOAA chart packs have none.')
    , @('Can I turn the animations off?', 'Yes. On the web page press Motion at the top. The choice is remembered. They also start switched off if Windows is set to show no animation effects. The streaks behind the list run faster when your downloads do.')
    , @('What does removing a download delete?', 'Only its place in the queue. Files that are already there stay in the download folder until you delete them.')
)

# ============================================================ the archive tools ============================================================
# Planner, several drives and second copies, health checks, rules that download by themselves, speed trials and alerts.
# Every setting is described once, here. The window and the web page both draw their controls from this list.
$Topics = [ordered]@{ any = 'Everything'; chat = 'Chat and writing'; code = 'Code'; pictures = 'Pictures and video'; sound = 'Speech and music'; media = 'Pictures, video, speech and music'; science = 'Science, weather, maps, biology'; uncensored = 'Uncensored language models only' }
$TopicWords = @{ chat = 'chat|writing|language|abliterat|uncensor|roleplay|small but|translation'; code = 'cod|agent|programming'; pictures = 'image|video|vision|3d|controlnet|avatar'; sound = 'speech|audio|music'; media = 'image|video|vision|3d|controlnet|avatar|speech|audio|music'; science = 'science|medical|weather|satellite|biology|math|maps|marine|charts' }
$OptionSpec = @(
    @{ id = 'plan'; title = 'Archive planner'; text = 'Give it a size. It picks a mix from the whole list that fits, and shows it before anything is downloaded.'
        items = @(
            @{ k = 'planSize'; t = 'number'; label = 'How much to download, in GB (0 = what is free on your drives)'; def = 0; max = 1000000 }
            @{ k = 'planReserve'; t = 'choice'; label = 'Keep free on each drive'; def = '10'; of = [ordered]@{ '0' = 'Nothing'; '5' = '5%'; '10' = '10%'; '20' = '20%'; '30' = '30%' } }
            @{ k = 'planStyle'; t = 'choice'; label = 'What matters most'; def = 'balanced'; of = [ordered]@{ balanced = 'A balanced mix'; pc = 'What runs well on this PC'; risk = 'What could disappear first'; liked = 'The best liked'; new = 'The newest'; classic = 'Older classics'; official = 'Only original makers'; small = 'As many different ones as possible'; big = 'The largest and most capable'; offline = 'Life without internet: knowledge, tools, models that run here' } }
            @{ k = 'planKinds'; t = 'choice'; label = 'Kinds'; def = 'all'; of = [ordered]@{ all = 'Models, knowledge and software'; models = 'Only models'; modknow = 'Models and knowledge'; know = 'Only knowledge'; soft = 'Only software' } }
            @{ k = 'planTopic'; t = 'choice'; label = 'Subject of the models'; def = 'any'; of = $Topics }
            @{ k = 'planVersion'; t = 'choice'; label = 'Version of a model'; def = 'gguf'; of = [ordered]@{ gguf = 'Shrunk (GGUF) first'; original = 'Original weights first'; onlygguf = 'Only GGUF'; onlyoriginal = 'Only original weights' } }
            @{ k = 'planTwins'; t = 'bool'; label = 'Also take other versions of the same model'; def = $false }
            @{ k = 'planMax'; t = 'number'; label = 'Largest single item, in GB (0 = no limit)'; def = 0; max = 100000 }
            @{ k = 'planUnc'; t = 'choice'; label = 'Uncensored language models'; def = 'yes'; of = [ordered]@{ yes = 'May be in it'; no = 'Leave them out' } }
            @{ k = 'planLicense'; t = 'choice'; label = 'Licences'; def = 'any'; of = [ordered]@{ any = 'Any'; open = 'Only open ones (Apache, MIT, BSD, CC-BY and the like)' } }
            @{ k = 'planGated'; t = 'bool'; label = 'Include items that need a Hugging Face sign-in'; def = $false }
            @{ k = 'planEach'; t = 'bool'; label = 'At least one from every category'; def = $true }
            @{ k = 'planSkip'; t = 'bool'; label = 'Leave out what I already have, also on unplugged drives'; def = $true }
        )
        acts = @(@{ op = 'plan'; label = 'Make a plan'; main = $true }, @{ op = 'plantick'; label = 'Tick these in the list' }, @{ op = 'planqueue'; label = 'Download the whole plan'; ask = 'Add the whole plan to the download queue and start?' }) }
    @{ id = 'drives'; title = 'Drives and second copies'; text = 'Spread the archive over several drives, and keep a second copy of what matters. Drives are recognised by a small marker file, also when Windows gives them another letter.'
        items = @(
            @{ k = 'placeRule'; t = 'choice'; label = 'Where new downloads go'; def = 'main'; of = [ordered]@{ main = 'Always the main folder'; fill = 'Main folder until it is full, then the next drive'; free = 'The drive with the most free space'; big = 'Large items (over 20 GB) to the extra drives' } }
            @{ k = 'placeKeep'; t = 'number'; label = 'Always leave this much free on a drive, in GB'; def = 20; max = 100000 }
            @{ k = 'copyWhat'; t = 'choice'; label = 'Make a second copy by itself'; def = 'off'; of = [ordered]@{ off = 'No, only when I ask'; risk = 'Of what is gone, locked or changed at its source'; core = 'Of Core entries and what is disappearing'; small = 'Of everything up to 20 GB'; all = 'Of everything' } }
            @{ k = 'copyMax'; t = 'number'; label = 'Largest item to copy by itself, in GB (0 = no limit)'; def = 0; max = 100000 }
            @{ k = 'copyCheck'; t = 'choice'; label = 'After copying'; def = 'read'; of = [ordered]@{ read = 'Read the copy back and compare checksums (safest)'; size = 'Compare sizes only (faster)' } }
        )
        acts = @(@{ op = 'placeadd'; label = 'Add a drive for downloads'; folder = $true; main = $true }, @{ op = 'copyadd'; label = 'Add a drive for second copies'; folder = $true }, @{ op = 'placedrop'; label = 'Forget a drive'; input = 'Number of the drive in the list below. Its files stay where they are.' }, @{ op = 'copy'; label = 'Copy ticked now'; ticked = $true }, @{ op = 'restore'; label = 'Bring ticked back from the copy'; ticked = $true }) }
    @{ id = 'health'; title = 'Health checks'; text = 'Drives lose bits over the years without a warning. This reads finished downloads again and compares them with their checksums.'
        items = @(
            @{ k = 'healthDays'; t = 'choice'; label = 'Check every download again'; def = '0'; of = [ordered]@{ '0' = 'Only when I ask'; '7' = 'Every week'; '30' = 'Every month'; '90' = 'Every 3 months'; '180' = 'Every 6 months'; '365' = 'Every year' } }
            @{ k = 'healthAmount'; t = 'choice'; label = 'Read at most, per day'; def = '200'; of = [ordered]@{ '50' = '50 GB'; '200' = '200 GB'; '500' = '500 GB'; '2000' = '2 TB'; '0' = 'No limit' } }
            @{ k = 'healthWhen'; t = 'choice'; label = 'When'; def = 'idle'; of = [ordered]@{ idle = 'When nothing is downloading'; any = 'Any time'; night = 'Between 1 and 6 at night' } }
            @{ k = 'healthClosed'; t = 'bool'; label = 'Also while the app is closed (after the timed list refresh, up to 100 GB each time)'; def = $false }
            @{ k = 'healthCopies'; t = 'bool'; label = 'Check the second copies too'; def = $true }
            @{ k = 'healthFix'; t = 'choice'; label = 'When a file is damaged'; def = 'local'; of = [ordered]@{ report = 'Only tell me'; local = 'Repair it from repair data or the second copy'; all = 'The same, and download it again if that fails' } }
            @{ k = 'protectNew'; t = 'choice'; label = 'Make repair data for new downloads'; def = 'off'; of = [ordered]@{ off = 'No'; small = 'Up to 20 GB'; all = 'All' } }
            @{ k = 'protectSize'; t = 'choice'; label = 'Size of the repair data'; def = '5'; of = [ordered]@{ '5' = '5% (small damage)'; '10' = '10%'; '20' = '20% (larger damage)' } }
        )
        acts = @(@{ op = 'health'; label = 'Check ticked now'; ticked = $true; main = $true }, @{ op = 'healthall'; label = 'Check everything now' }) }
    @{ id = 'auto'; title = 'Download by itself'; text = 'Rules for new finds. They are applied after every list refresh. Nothing happens while this is off.'
        items = @(
            @{ k = 'autoMode'; t = 'choice'; label = 'When a rule fits'; def = 'off'; of = [ordered]@{ off = 'Off'; suggest = 'Only suggest it here'; hold = 'Put it in the queue, on hold'; go = 'Download it' } }
            @{ k = 'autoLocked'; t = 'bool'; label = 'Newly locked at its source (needs your sign-in token)'; def = $true }
            @{ k = 'autoChanged'; t = 'bool'; label = 'Files changed at the source, and I have no copy'; def = $true }
            @{ k = 'autoNew'; t = 'bool'; label = 'New in the list'; def = $false }
            @{ k = 'autoTrend'; t = 'choice'; label = 'Trending'; def = '0'; of = [ordered]@{ '0' = 'No'; '5' = 'Top 5'; '10' = 'Top 10'; '25' = 'Top 25' } }
            @{ k = 'autoTopic'; t = 'choice'; label = 'Subject'; def = 'any'; of = $Topics }
            @{ k = 'autoMax'; t = 'number'; label = 'Largest single item, in GB (0 = no limit)'; def = 30; max = 100000 }
            @{ k = 'autoMonth'; t = 'number'; label = 'At most per month, in GB (0 = no limit)'; def = 200; max = 1000000 }
            @{ k = 'autoRun'; t = 'choice'; label = 'At most per refresh'; def = '5'; of = [ordered]@{ '1' = '1 item'; '3' = '3 items'; '5' = '5 items'; '10' = '10 items'; '50' = '50 items' } }
            @{ k = 'autoScore'; t = 'choice'; label = 'Community score at least'; def = '0'; of = [ordered]@{ '0' = 'Any'; '40' = '40%'; '60' = '60%'; '80' = '80%' } }
            @{ k = 'autoUnc'; t = 'choice'; label = 'Uncensored language models'; def = 'yes'; of = [ordered]@{ yes = 'May be in it'; no = 'Leave them out' } }
            @{ k = 'autoOfficial'; t = 'bool'; label = 'Only original makers'; def = $false }
            @{ k = 'autoFits'; t = 'bool'; label = 'Only what fits my graphics card'; def = $false }
        )
        acts = @(@{ op = 'autonow'; label = 'Try the rules now'; main = $true }, @{ op = 'autoqueue'; label = 'Download the suggestions' }, @{ op = 'autoclear'; label = 'Clear the suggestions' }) }
    @{ id = 'try'; title = 'Try a model'; text = 'Runs a downloaded GGUF chat model once with llama.cpp and measures it on this PC. The speed is then shown with the model.'
        items = @(
            @{ k = 'tryWhat'; t = 'choice'; label = 'Test question'; def = 'quick'; of = [ordered]@{ quick = 'A short explanation'; story = 'A short story'; code = 'A small program'; reason = 'A puzzle'; own = 'My own question' } }
            @{ k = 'tryOwn'; t = 'text'; label = 'My own question'; def = '' }
            @{ k = 'tryTokens'; t = 'choice'; label = 'Length of the answer'; def = '200'; of = [ordered]@{ '100' = 'Short'; '200' = 'Medium'; '600' = 'Long'; '1500' = 'Very long' } }
            @{ k = 'tryDevice'; t = 'choice'; label = 'Run on'; def = 'auto'; of = [ordered]@{ auto = 'Graphics card, rest in computer memory'; gpu = 'Graphics card only'; cpu = 'Processor only' } }
            @{ k = 'tryContext'; t = 'choice'; label = 'Working memory of the model'; def = '4096'; of = [ordered]@{ '2048' = '2,048 tokens'; '4096' = '4,096 tokens'; '16384' = '16,384 tokens'; '32768' = '32,768 tokens' } }
        )
        acts = @(@{ op = 'try'; label = 'Try ticked now'; ticked = $true; main = $true }, @{ op = 'tryclear'; label = 'Forget the results' }) }
    @{ id = 'alerts'; title = 'Alerts'; text = 'Messages to your phone or PC. ntfy is the simplest: install the ntfy app, make up a long topic name, and enter the same name here. Anybody who knows the name can read it. A phone that is paired with the phone remote needs none of this: switch notifications on in the remote itself. The choices below count for both.'
        items = @(
            @{ k = 'alertBy'; t = 'choice'; label = 'Send with'; def = 'off'; of = [ordered]@{ off = 'Off'; windows = 'A notice on this PC'; ntfy = 'ntfy (phone app)'; discord = 'Discord webhook'; telegram = 'Telegram bot'; webhook = 'My own web address' } }
            @{ k = 'alertServer'; t = 'text'; label = 'ntfy server'; def = 'https://ntfy.sh' }
            @{ k = 'alertChat'; t = 'text'; label = 'Telegram chat number'; def = '' }
            @{ k = 'alertAsk'; t = 'bool'; label = 'A download needs an answer from me'; def = $true }
            @{ k = 'alertDone'; t = 'bool'; label = 'A download is finished'; def = $false }
            @{ k = 'alertQueue'; t = 'bool'; label = 'The whole queue is finished'; def = $true }
            @{ k = 'alertFailed'; t = 'bool'; label = 'A download failed'; def = $true }
            @{ k = 'alertGone'; t = 'bool'; label = 'Something disappeared, was locked or changed'; def = $true }
            @{ k = 'alertDamage'; t = 'bool'; label = 'A health check found damage'; def = $true }
            @{ k = 'alertAuto'; t = 'bool'; label = 'A rule found something'; def = $true }
            @{ k = 'alertNames'; t = 'choice'; label = 'What it says'; def = 'names'; of = [ordered]@{ names = 'Names of the items'; count = 'Only numbers, no names' } }
            @{ k = 'alertBundle'; t = 'choice'; label = 'How often'; def = '1'; of = [ordered]@{ '1' = 'Right away'; '15' = 'At most every 15 minutes'; '60' = 'At most every hour'; '1440' = 'Once a day' } }
            @{ k = 'alertQuiet'; t = 'choice'; label = 'Quiet hours'; def = 'no'; of = [ordered]@{ no = 'None'; '22-7' = '22:00 to 7:00'; '23-8' = '23:00 to 8:00'; '20-9' = '20:00 to 9:00' } }
        )
        acts = @(@{ op = 'alertsecret'; label = 'Enter topic, bot token or address'; input = 'ntfy: your topic name. Discord: the webhook address. Telegram: the bot token. Own address: https://...'; secret = $true; main = $true }, @{ op = 'alerttest'; label = 'Send a test' }) }
)
# Ready-made setups. Each one sets only what is written here; the rest goes back to its standard value, except the alerts.
$Scenarios = @(
    @{ id = 'hand'; title = 'I do everything by hand'; text = 'Nothing runs by itself. This is the standard.'; set = @{} }
    @{ id = 'long'; title = 'Safe for decades'; text = 'Second copies of everything, 10% repair data, monthly checks that repair. Needs a second drive.'; set = @{ planStyle = 'risk'; planVersion = 'original'; placeRule = 'fill'; copyWhat = 'all'; healthDays = '30'; healthFix = 'all'; protectNew = 'all'; protectSize = '10' } }
    @{ id = 'race'; title = 'Save what is disappearing'; text = 'Downloads locked and changed models by itself, up to 60 GB each and 1 TB a month, and copies them.'; set = @{ planStyle = 'risk'; planVersion = 'original'; autoMode = 'go'; autoLocked = $true; autoChanged = $true; autoMax = 60; autoMonth = 1000; autoRun = '10'; copyWhat = 'risk' } }
    @{ id = 'offline'; title = 'Life without internet'; text = 'Knowledge packs, maps, tools and models that run on this PC.'; set = @{ planStyle = 'offline'; planKinds = 'all'; planVersion = 'onlygguf'; healthDays = '90'; copyWhat = 'core' } }
    @{ id = 'pc'; title = 'Best for this PC'; text = 'Only models that run well on your graphics card.'; set = @{ planStyle = 'pc'; planKinds = 'models'; planVersion = 'onlygguf'; autoMode = 'suggest'; autoNew = $true; autoFits = $true; autoScore = '40' } }
    @{ id = 'small'; title = 'Little space'; text = 'Many small models in 100 GB, nothing over 8 GB.'; set = @{ planSize = 100; planStyle = 'small'; planMax = 8; planReserve = '20'; autoMax = 8; autoMonth = 20 } }
    @{ id = 'slow'; title = 'Slow or limited internet'; text = 'Only suggests, nothing over 5 GB, 50 GB a month. Damaged files are repaired from what you have.'; set = @{ planMax = 5; planStyle = 'small'; autoMode = 'suggest'; autoMax = 5; autoMonth = 50; healthFix = 'local'; protectNew = 'all' } }
    @{ id = 'studio'; title = 'Pictures, video and sound'; text = 'Generators, editors, voices and music from original makers.'; set = @{ planTopic = 'media'; planKinds = 'models'; planStyle = 'official'; planVersion = 'original'; autoMode = 'suggest'; autoNew = $true; autoTopic = 'media'; autoOfficial = $true; autoMax = 60 } }
    @{ id = 'coder'; title = 'Programming'; text = 'Code models, manuals and tools.'; set = @{ planTopic = 'code'; planStyle = 'liked'; autoMode = 'suggest'; autoNew = $true; autoTopic = 'code' } }
    @{ id = 'collector'; title = 'Collect as much as possible'; text = 'Downloads new, trending, locked and changed models by itself, up to 150 GB each and 5 TB a month, over all drives.'; set = @{ planStyle = 'balanced'; planTwins = $true; placeRule = 'free'; autoMode = 'go'; autoNew = $true; autoTrend = '25'; autoMax = 150; autoMonth = 5000; autoRun = '50'; healthDays = '90' } }
)
$OptionOf = @{}
foreach ($s in $OptionSpec) { foreach ($o in $s.items) { $OptionOf[$o.k] = $o } }
$script:Opt = @{}
function Get-Opt([string]$Key) { if ($script:Opt.ContainsKey($Key)) { $script:Opt[$Key] } else { $OptionOf[$Key].def } }
# Sets one option. Returns $false when the value is not one of those that are offered.
function Set-Opt([string]$Key, $Value) {
    $o = $OptionOf[$Key]
    if (-not $o) { return $false }
    switch ($o.t) {
        'bool' { $script:Opt[$Key] = "$Value" -in 'True', '1' }
        'choice' { if (-not $o.of.Contains("$Value")) { return $false }; $script:Opt[$Key] = "$Value" }
        'number' { $n = 0.0; if (-not [double]::TryParse("$Value", [Globalization.NumberStyles]::Float, [cultureinfo]::InvariantCulture, [ref]$n) -or $n -lt 0 -or $n -gt $o.max) { return $false }; $script:Opt[$Key] = $n }
        'text' { $t = "$Value" -replace '[\x00-\x08\x0b-\x1f]', ' '; if ($t.Length -gt 2000) { return $false }; $script:Opt[$Key] = $t.Trim() }
    }
    if ($Key -eq 'alertServer' -and $script:Opt[$Key] -notmatch '^https?://[^\s/@]+(/\S*)?$') { $script:Opt[$Key] = $o.def; return $false }
    $true
}
function Use-Scenario([string]$Id) {
    $s = $Scenarios | Where-Object { $_.id -eq $Id }
    if (-not $s) { return $false }
    foreach ($k in @($OptionOf.Keys)) { if ($k -notlike 'alert*' -and $k -notin 'tryOwn', 'dmAfter', 'queueStart' -and $k -notlike 'slow*' -and $k -notlike 'net*' -and $k -notlike 'phone*' -and $k -notlike 'tree*') { $script:Opt.Remove($k) } }
    foreach ($k in $s.set.Keys) { $null = Set-Opt $k $s.set[$k] }
    $script:Scenario = $Id
    $true
}
function Test-Topic($m, [string]$Topic) {
    if ($Topic -eq 'any') { return $true }
    if ($Topic -eq 'uncensored') { return [bool]$m.Unc }
    "$($m.Category) $($m.Use)" -match $TopicWords[$Topic]
}
$OpenLicense = '(?i)^(apache|mit\b|bsd|cc-by-(sa-)?\d|cc0|odc|cdla|public domain|us government|open source|gpl|agpl|lgpl|mpl|odbl|isc|zlib|unlicense|openrail)'

# ---- several drives
$script:Places = @()          # besides the main folder: path, role (more or copy), label, id
$CatalogPath = Join-Path $HOME '.ai-model-downloader-places.json'
$PlaceMark = '_ai-models-place.json'
$script:Catalog = @{}
$script:Away = @{}            # name -> drive that is not connected
$script:Copies = @{}          # name -> drives with a second copy

function Test-Place($p) { try { [IO.File]::Exists((Join-Path $p.path $PlaceMark)) } catch { $false } }
# A drive can come back under another letter.
function Find-Places {
    foreach ($p in $script:Places) {
        $p.online = $false
        if (Test-Place $p) { try { $p.online = ([IO.File]::ReadAllText((Join-Path $p.path $PlaceMark)) | ConvertFrom-Json).id -eq $p.id } catch { Write-Verbose 'Marker not readable.' } }
        if ($p.online -or -not $IsWindows -or $p.path -notmatch '^[A-Za-z]:\\') { continue }
        foreach ($d in [IO.DriveInfo]::GetDrives()) {
            $try = $d.Name + $p.path.Substring(3)
            $mark = Join-Path $try $PlaceMark
            try { if ($d.IsReady -and [IO.File]::Exists($mark) -and ([IO.File]::ReadAllText($mark) | ConvertFrom-Json).id -eq $p.id) { $p.path = $try; $p.online = $true; break } } catch { Write-Verbose 'Drive not readable.' }
        }
    }
}
function Get-Roots { $script:Root; foreach ($p in $script:Places) { if ($p.role -eq 'more' -and $p.online) { $p.path } } }
function Add-Place([string]$Path, [string]$Role) {
    $path = Get-CleanFolder $Path
    if (-not $path) { throw 'Choose a folder.' }
    foreach ($other in @(Get-Temps) + @($script:Root) + @($script:Places | ForEach-Object { $_.path })) {
        $a = "$([IO.Path]::TrimEndingDirectorySeparator($other))$([IO.Path]::DirectorySeparatorChar)"; $b = "$path$([IO.Path]::DirectorySeparatorChar)"
        if ($a.StartsWith($b, [StringComparison]::OrdinalIgnoreCase) -or $b.StartsWith($a, [StringComparison]::OrdinalIgnoreCase)) { throw 'That folder is in use already, or is inside one that is. Choose another one.' }
    }
    $null = [IO.Directory]::CreateDirectory($path)
    $mark = Join-Path $path $PlaceMark
    $id = ''
    if ([IO.File]::Exists($mark)) { try { $id = "$(([IO.File]::ReadAllText($mark) | ConvertFrom-Json).id)" } catch { $id = '' } }
    if ($id -notmatch '^[0-9a-f]{32}$') { $id = [guid]::NewGuid().ToString('N') }
    Write-Safely $mark (@{ id = $id; role = $Role; note = 'AI Model Downloader recognises this drive by this file.' } | ConvertTo-Json)
    $label = $path
    if ($IsWindows) { try { $v = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($path)).VolumeLabel; if ($v) { $label = "$v ($path)" } } catch { Write-Verbose 'No label.' } }
    $script:Places = @($script:Places | Where-Object { $_.id -ne $id }) + [pscustomobject]@{ path = $path; role = $Role; label = $label; id = $id; online = $true }
    Save-Config
    $label
}
function Remove-Place([int]$Number) {
    if ($Number -lt 1 -or $Number -gt $script:Places.Count) { throw 'There is no drive with that number.' }
    $p = $script:Places[$Number - 1]
    $script:Places = @($script:Places | Where-Object { $_.id -ne $p.id })
    $script:Catalog.Remove($p.id)
    Save-Config; Save-Catalog
    $p.label
}
# The final folder of a new download, by the rule.
function Get-NewHome([string]$Name, $GB, [hashtable]$Left) {    # $Left = room still expected per folder, when looking ahead
    $roots = @(Get-Roots)
    if ($null -eq $GB -or $roots.Count -lt 2) { return (Get-Home $script:Root $Name) }
    $need = [long](([double]("$GB" -replace '^-$', '1') + (Get-Opt 'placeKeep')) * 1e9)
    $free = @{}; foreach ($r in $roots) { $free[$r] = if ($Left) { [long]$Left[$r] } else { [long](Get-FreeBytes $r) } }
    $order = switch (Get-Opt 'placeRule') {
        'main' { return (Get-Home $script:Root $Name) }
        'free' { @($roots | Sort-Object { -$free[$_] }) }
        'big' { if ("$GB" -ne '-' -and [double]$GB -gt 20) { @($roots | Select-Object -Skip 1) + $script:Root } else { $roots } }
        default { $roots }
    }
    foreach ($r in $order) { if ($free[$r] -ge $need) { return (Get-Home $r $Name) } }
    Get-Home $script:Root $Name
}
# Will it fit? Every waiting download, and then what is ticked, is given to the drive it would really go to: its own destination,
# the folder it is in already, or what the rule for several drives says. Counted is what still has to be fetched.
function Get-DriveKey([string]$Path) { if ($IsWindows) { [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Path)) } else { $Path } }
function Get-Room($Ticked) {
    $drives = [ordered]@{}; $over = [System.Collections.Generic.List[string]]::new()
    $drive = {
        param($path)
        $key = Get-DriveKey $path
        if (-not $drives.Contains($key)) { $drives[$key] = [pscustomobject]@{ drive = $key.TrimEnd('\'); folder = "$path"; free = (Get-FreeBytes $path); queue = 0L; ticked = 0L; short = 0L; shortQueue = 0L; unknown = 0 } }
        $drives[$key]
    }
    $roots = @(Get-Roots)
    foreach ($r in $roots) { $null = & $drive $r }
    $temp = if ($script:Temp -and [IO.Directory]::Exists($script:Temp)) { $script:Temp } else { '' }
    $waitTemp = @{ queue = [System.Collections.Generic.List[long]]::new(); ticked = [System.Collections.Generic.List[long]]::new() }
    $done = @{}
    $add = {
        param($name, $gb, $dest, $kind)
        if ($done[$name]) { return }
        $done[$name] = $true
        $have = $script:HaveInfo[$name]
        if ($have -and ($have.Packed -or $have.Status -eq 'complete')) { return }
        $total = 0L; $got = 0L
        if ($have) { $total = [long]$have.Total; $got = [long]$have.Have }
        $slot = $script:Slots[$name]
        if ($slot -and $slot.Shared.Total -gt 0) { $total = [long]$slot.Shared.Total; $got = [math]::Max($got, [long]$slot.Shared.Done) }
        if (-not $total -and "$gb" -ne '-') { $total = [long]([double]$gb * 1e9) }
        $left = [math]::Max(0L, $total - $got)
        $at = if ($have) { Get-RootOf $have.Folder } else { '' }
        $inTemp = if ($at) { Test-InTemp $have.Folder } else { [bool]$temp }
        if ($dest) { $to = $dest }
        elseif ($at -and -not $inTemp) { $to = $at }
        elseif ($roots.Count -lt 2) { $to = $script:Root }
        else {
            $room = @{}; foreach ($r in $roots) { $d = & $drive $r; $room[$r] = if ($null -eq $d.free) { 0L } else { $d.free - $d.queue - $d.ticked } }
            $to = Get-RootOf (Get-NewHome $name $gb $room)
        }
        $d = & $drive $to
        if (-not $total) { $d.unknown++; return }
        $need = $left
        $from = if ($inTemp) { if ($at) { $at } else { $temp } } else { $at }
        if ($from -and (Get-DriveKey $from) -ne (Get-DriveKey $to)) { $need = $total; if ($inTemp) { $waitTemp[$kind].Add($left) } }    # it moves there when it is complete
        $d.$kind += $need
        if ($kind -eq 'queue' -and $need -and $null -ne $d.free -and $d.queue -gt $d.free) { $over.Add($name) }
    }
    foreach ($i in @($script:Items)) { & $add $i.Name $i.GB $i.Dest 'queue' }
    foreach ($m in $Ticked) { & $add $m.Name $m.GB '' 'ticked' }
    # The folder for unfinished downloads only ever holds the few that run at the same time.
    if ($temp -and ($waitTemp.queue.Count + $waitTemp.ticked.Count)) {
        $d = & $drive $temp
        $q = [long]($waitTemp.queue | Sort-Object -Descending | Select-Object -First $script:MaxActive | Measure-Object -Sum).Sum
        $all = [long](@($waitTemp.queue) + @($waitTemp.ticked) | Sort-Object -Descending | Select-Object -First $script:MaxActive | Measure-Object -Sum).Sum
        $d.queue += $q; $d.ticked += $all - $q
    }
    foreach ($d in $drives.Values) { if ($null -ne $d.free) { $d.shortQueue = [math]::Max(0L, $d.queue - $d.free); $d.short = [math]::Max(0L, $d.queue + $d.ticked - $d.free) } }
    @{ drives = @($drives.Values | Where-Object { $_.queue -or $_.ticked -or $_.unknown }); over = $over.ToArray() }
}
# One line for one drive. $All = with what is ticked, otherwise only the queue.
function Get-RoomText($D, [bool]$All) {
    $need = $D.queue + $(if ($All) { $D.ticked } else { 0L })
    if ($null -eq $D.free) { return "$($D.drive) needs $(Format-Size $need). The free space there cannot be read." }
    $short = if ($All) { $D.short } else { $D.shortQueue }
    $text = if ($short) { "NOT ENOUGH ROOM on $($D.drive) ($(Format-Size $short) short). Needs $(Format-Size $need), free $(Format-Size $D.free)." } else { "$($D.drive) has room: needs $(Format-Size $need), free $(Format-Size $D.free)." }
    if ($All -and $D.queue -and $D.ticked) { $text += " (Queue $(Format-Size $D.queue), ticked $(Format-Size $D.ticked))" }
    if ($D.unknown) { $text += " Plus $($D.unknown) of unknown size." }
    $text
}
function Save-Catalog { Write-Safely $CatalogPath ($script:Catalog | ConvertTo-Json -Depth 5 -Compress) }
# Remembers what is on every drive, so the list knows about it when the drive is unplugged.
function Update-Catalog {
    if (-not $script:Catalog.Count -and [IO.File]::Exists($CatalogPath)) { try { $script:Catalog = [IO.File]::ReadAllText($CatalogPath) | ConvertFrom-Json -AsHashtable } catch { $script:Catalog = @{} } }
    Find-Places
    $changed = $false
    $script:Away = @{}; $script:Copies = @{}
    foreach ($p in $script:Places) {
        if ($p.online) {
            $items = [ordered]@{}
            foreach ($dir in Get-ItemDirs $p.path) {
                $man = Read-Manifest $dir
                if ($man -and $man.status -eq 'complete') { $items["$($man.name)"] = [long]($man.files | Measure-Object size -Sum).Sum }
            }
            $was = $script:Catalog[$p.id]
            if (-not $was -or (@($was.items.Keys) -join '|') -ne (@($items.Keys) -join '|')) { $script:Catalog[$p.id] = @{ label = $p.label; role = $p.role; items = $items; seen = (Get-Date -Format 'yyyy-MM-dd') }; $changed = $true }
        }
        $c = $script:Catalog[$p.id]
        if (-not $c) { continue }
        foreach ($n in @($c.items.Keys)) {
            if ($p.role -eq 'copy') { if (-not $script:Copies[$n]) { $script:Copies[$n] = @() }; $script:Copies[$n] += $p.label }
            elseif (-not $p.online) { $script:Away[$n] = $p.label }
        }
    }
    if ($changed) { Save-Catalog }
}

# The checksum of every file of a download: noted at the download, or in its _about folder.
function Get-KnownSums([string]$Folder, $Man) {
    $sums = @{}
    $list = Join-Path (Join-Path $Folder $AboutName) 'SHA256SUMS.txt'
    if ([IO.File]::Exists($list)) { foreach ($line in [IO.File]::ReadAllLines($list)) { if ($line -match '^([0-9a-f]{64})  (.+)$') { $sums[$Matches[2]] = $Matches[1] } } }
    foreach ($f in $Man.files) { if ("$($f.sha256)" -match '^[0-9a-fA-F]{64}$') { $sums["$($f.path)"] = "$($f.sha256)".ToLowerInvariant() } }
    $sums
}
# Copies one file in pieces, so it can be stopped, and gives back its checksum. $null = stopped.
function Copy-Hashed([string]$From, [string]$To, [string]$Label) {
    $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $To))
    $sha = [System.Security.Cryptography.IncrementalHash]::CreateHash([System.Security.Cryptography.HashAlgorithmName]::SHA256)
    $in = [IO.File]::OpenRead($From); $out = $null; $whole = $false
    try {
        $out = [IO.File]::Create("$To.copying")
        $buffer = [byte[]]::new(8388608); $done = 0L; $watch = [System.Diagnostics.Stopwatch]::StartNew(); $next = 0
        while (($n = $in.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $out.Write($buffer, 0, $n); $sha.AppendData($buffer, 0, $n); $done += $n
            if (Test-Pause) { return $null }
            if ($watch.ElapsedMilliseconds -ge $next) { $next += 1000; $p = [int][math]::Floor(100 * $done / [math]::Max(1, $in.Length)); Write-Status "$Label $p%  [P] stop" $p }
        }
        $out.Flush($true); $whole = $true
        return [Convert]::ToHexString($sha.GetHashAndReset()).ToLowerInvariant()
    }
    finally { $in.Dispose(); if ($out) { $out.Dispose() }; $sha.Dispose(); if (-not $whole -and [IO.File]::Exists("$To.copying")) { [IO.File]::Delete("$To.copying") } }
}
# Copies a finished download from one folder to another and checks it. Files that are already there and right are kept.
function Copy-Folder([string]$From, [string]$To, [string]$Name) {
    $man = Read-Manifest $From
    if (-not $man -or $man.status -ne 'complete') { return 'nothing' }
    $sums = Get-KnownSums $From $man
    $files = @(Get-ChildItem -LiteralPath $From -Recurse -File | Where-Object { $_.Name -notin $ManifestName, '_download.lock' -and $_.Name -notmatch '\.(partial|copying|damaged)$' })
    $have = 0L; foreach ($f in $files) { $have += Get-Length (Join-Path $To ([IO.Path]::GetRelativePath($From, $f.FullName))) }
    $need = [long]($files | Measure-Object Length -Sum).Sum - $have
    $free = Get-FreeBytes $To
    if ($null -ne $free -and $free -lt $need + 1e9 * (Get-Opt 'placeKeep')) { Write-Warning "$Name`: not enough room for the copy on $To."; return 'full' }
    $i = 0
    foreach ($f in $files) {
        $i++
        $rel = [IO.Path]::GetRelativePath($From, $f.FullName)
        $target = Join-Path $To $rel
        $key = $rel -replace '\\', '/'
        if ([IO.File]::Exists($target) -and (Get-Length $target) -eq $f.Length -and [IO.File]::GetLastWriteTimeUtc($target) -eq $f.LastWriteTimeUtc) { continue }
        $sha = Copy-Hashed $f.FullName $target "copying $Name, file $i of $($files.Count):"
        if ($null -eq $sha) { return 'stopped' }
        if ($sums[$key] -and -not $man.archive -and $sums[$key] -ne $sha) { [IO.File]::Delete("$target.copying"); Write-Warning "$Name`: $rel is damaged where it was copied from, so it was not copied. Run a health check."; return 'damaged' }
        if ((Get-Opt 'copyCheck') -eq 'read') {
            $back = Get-Sha256 "$target.copying" "reading back $Name, file $i of $($files.Count):"
            if ($null -eq $back) { [IO.File]::Delete("$target.copying"); return 'stopped' }
            if ($back -ne $sha) { [IO.File]::Delete("$target.copying"); Write-Warning "$Name`: the copy of $rel came back different. The other drive may be failing."; return 'damaged' }
        }
        [IO.File]::Move("$target.copying", $target, $true)
        [IO.File]::SetLastWriteTimeUtc($target, $f.LastWriteTimeUtc)
    }
    Save-Manifest $To $man
    'ok'
}
function Copy-Download($Model) {
    $from = Get-ModelFolder $Model.Name
    $man = Read-Manifest $from
    if (-not $man -or $man.status -ne 'complete') { Write-Host "$($Model.Name): download it completely first."; return $false }
    Find-Places
    $to = @($script:Places | Where-Object { $_.role -eq 'copy' -and $_.online })
    if (-not $to.Count) { Write-Warning 'No drive for second copies is connected. Add one under Drives and second copies.'; return $false }
    $ok = $true
    foreach ($p in $to) {
        $r = Copy-Folder $from (Join-Path $p.path (Get-SafeName $Model.Name)) $Model.Name
        if ($r -eq 'ok') { Write-Host "$($Model.Name): second copy is on $($p.label)." -ForegroundColor Green } else { $ok = $false; if ($r -eq 'stopped') { Write-Host 'Stopped.'; return $false } }
    }
    $ok
}
function Restore-Download($Model) {
    Find-Places
    $safe = Get-SafeName $Model.Name
    foreach ($p in $script:Places) {
        $from = Join-Path $p.path $safe
        if ($p.role -ne 'copy' -or -not $p.online -or -not [IO.File]::Exists((Join-Path $from $ManifestName))) { continue }
        $here = Find-ModelFolder $Model.Name
        $r = Copy-Folder $from $(if ($here) { $here } else { Get-NewHome $Model.Name $Model.GB }) $Model.Name
        if ($r -eq 'ok') { Write-Host "$($Model.Name): brought back from $($p.label)." -ForegroundColor Green; return }
        if ($r -eq 'stopped') { Write-Host 'Stopped.'; return }
    }
    Write-Host "$($Model.Name): no usable second copy on a connected drive."
}

# ---- health checks
$HealthPath = Join-Path $HOME '.ai-model-downloader-health.json'
function Read-Health { if ([IO.File]::Exists($HealthPath)) { try { return ([IO.File]::ReadAllText($HealthPath) | ConvertFrom-Json -AsHashtable) } catch { Write-Verbose 'Health notes not readable.' } }; @{} }
function Save-Health($Data) { Write-Safely $HealthPath ($Data | ConvertTo-Json -Depth 5 -Compress) }

# Reads one folder. Returns the names of damaged or missing files, or $null when it was stopped.
function Test-Folder([string]$Folder, [string]$Name) {
    $man = Read-Manifest $Folder
    if ($man.archive) {
        $exe = Find-Tool '7zr'
        if (-not $exe) { Write-Warning "$Name is packed, and 7-Zip is needed to check it."; return , @() }
        $r = Invoke-Watched -Exe $exe -Arguments @('t', '-y', (Join-Path $Folder "$($man.archive)")) -OnTick { Write-Status "health check: $Name  [P] stop" }
        if ($r.Paused) { return $null }
        return , @(if ($r.Code -ne 0) { "$($man.archive)" })
    }
    $sums = Get-KnownSums $Folder $man
    $bad = @()
    foreach ($f in $man.files) {
        try { Assert-SafePath "$($f.path)" } catch { continue }
        $path = Join-Path $Folder $f.path
        if (-not [IO.File]::Exists($path)) { $bad += "$($f.path)"; continue }
        if ([long]$f.size -and (Get-Length $path) -ne [long]$f.size) { $bad += "$($f.path)"; continue }
        if (-not $sums["$($f.path)"]) { continue }
        try { $sha = Get-Sha256 $path "health check: $Name," } catch { Write-Warning "$Name`: $($f.path) could not be read: $($_.Exception.Message)"; $bad += "$($f.path)"; continue }
        if ($null -eq $sha) { return $null }
        if ($sha -ne $sums["$($f.path)"]) { $bad += "$($f.path)" }
    }
    , $bad
}
# Tries, in this order: repair data, the other copy, and a new download. Returns what helped, or ''.
function Repair-Folder([string]$Folder, [string]$Name, [string[]]$Bad, [string[]]$Others, [bool]$IsCopy) {
    $how = Get-Opt 'healthFix'
    if ($how -eq 'report') { return '' }
    $man = Read-Manifest $Folder
    $par2 = if ([IO.File]::Exists((Join-Path $Folder '_repair.par2')) -and -not $man.archive) { Find-Tool 'par2' }
    if ($par2) {
        $r = Invoke-Watched -Exe $par2 -WorkingDirectory $Folder -Arguments @('repair', '--', '_repair.par2') -OnTick { Write-Status "repairing $Name  [P] stop" }
        if ($r.Code -eq 0) { $left = Test-Folder $Folder $Name; if ($null -ne $left -and -not $left.Count) { return 'repair data' } }
    }
    $sums = Get-KnownSums $Folder $man
    $still = @()
    foreach ($f in $Bad) {
        $fixed = $false
        foreach ($o in $Others) {
            $from = Join-Path $o $f; $to = Join-Path $Folder $f
            if (-not [IO.File]::Exists($from)) { continue }
            $sha = Copy-Hashed $from $to "bringing back $f`:"
            if ($null -eq $sha) { return '' }
            if (($sums[$f] -and $sha -eq $sums[$f]) -or (-not $sums[$f] -and $man.archive)) { [IO.File]::Move("$to.copying", $to, $true); $fixed = $true; break }
            [IO.File]::Delete("$to.copying")
        }
        if (-not $fixed) { $still += $f }
    }
    if (-not $still.Count) { return 'the other copy' }
    if ($how -eq 'all' -and -not $man.archive -and -not $IsCopy) {    # a second copy is mended from the main one, at the next check
        # The damaged file is set aside and fetched again like an unfinished download.
        foreach ($f in $man.files) { if ($still -contains "$($f.path)") { $p = Join-Path $Folder $f.path; if ([IO.File]::Exists($p)) { [IO.File]::Move($p, "$p.damaged", $true) }; $f.done = $false } }
        $man.status = 'paused'; $man.engine = 'files'; $man.downloaded = [long](@($man.files | Where-Object { $_.done }) | Measure-Object size -Sum).Sum
        Save-Manifest $Folder $man
        $script:FetchAgain.Add($Name)
        return 'a new download, which is in the queue'
    }
    ''
}
$script:FetchAgain = [System.Collections.Generic.List[string]]::new()
$script:Damaged = [System.Collections.Generic.List[string]]::new()

# $Names: these now. Without names: what is due, oldest first, up to the daily amount.
function Test-Health([string[]]$Names, [switch]$All, [double]$MaxGB = 0) {
    Find-Places
    $data = Read-Health
    $today = Get-Date -Format 'yyyy-MM-dd'
    $spent = if ($data['_day'] -and $data['_day'].date -eq $today) { [double]$data['_day'].gb } else { 0.0 }
    $limit = [double](Get-Opt 'healthAmount'); if (-not $limit) { $limit = [double]::MaxValue } ; if ($MaxGB) { $limit = [math]::Min($limit, $spent + $MaxGB) }
    $places = @(foreach ($r in Get-Roots) { @{ path = $r; id = 'main'; copy = $false } }) + @(if (Get-Opt 'healthCopies') { foreach ($p in $script:Places) { if ($p.role -eq 'copy' -and $p.online) { @{ path = $p.path; id = $p.id; copy = $true } } } })
    $days = [int](Get-Opt 'healthDays')
    $jobs = @(foreach ($p in $places) {
            foreach ($dir in Get-ItemDirs $p.path) {
                $man = Read-Manifest $dir
                if (-not $man -or $man.status -ne 'complete') { continue }
                if ($Names -and $Names -notcontains "$($man.name)") { continue }
                $key = "$($p.id)|$($man.name)"
                $last = "$($data[$key].at)"
                if (-not $Names -and -not $All) { if (-not $days) { continue }; $since = if ($last) { $last } else { "$($man.updated)" }; $when = [datetime]::MinValue; if ([datetime]::TryParse($since, [cultureinfo]::InvariantCulture, 'None', [ref]$when) -and $when -gt (Get-Date).AddDays(-$days)) { continue } }
                [pscustomobject]@{ Key = $key; Name = "$($man.name)"; Folder = $dir; GB = [double]($man.files | Measure-Object size -Sum).Sum / 1e9; Last = $last; Copy = $p.copy }
            }
        }) | Sort-Object Last
    $good = 0; $n = 0
    foreach ($j in $jobs) {
        $n++
        if (Test-Pause) { Write-Host 'Stopped.'; break }
        if (-not $Names -and -not $All -and $spent -ge $limit) { break }
        $others = @(foreach ($p in $places) { $o = Find-InRoot $p.path $j.Name; if ($o -and $o -ne $j.Folder) { $o } }) + @(foreach ($p in $script:Places) { if ($p.role -eq 'copy' -and $p.online) { $o = Find-InRoot $p.path $j.Name; if ($o -and $o -ne $j.Folder) { $o } } }) | Select-Object -Unique
        $lock = Lock-Folder $j.Folder
        if (-not $lock) { continue }
        try {
            $bad = Test-Folder $j.Folder $j.Name
            if ($null -eq $bad) { Write-Host 'Stopped.'; break }
            $spent += $j.GB
            $state = 'good'; $fix = ''
            if ($bad.Count) {
                $fix = Repair-Folder $j.Folder $j.Name $bad $others $j.Copy
                $state = if ($fix) { 'repaired' } else { 'damaged' }
                $where = if ($j.Copy) { ' (second copy)' } else { '' }
                if ($fix) { Write-Warning "$($j.Name)$where`: $($bad.Count) damaged file(s), fixed with $fix." } else { Write-Warning "$($j.Name)$where`: $($bad.Count) damaged file(s): $(($bad | Select-Object -First 5) -join ', ')" }
                $script:Damaged.Add("$($j.Name)$where$(if ($fix) { ", fixed with $fix" })")
            }
            else { $good++ }
            $data[$j.Key] = @{ at = (Get-Date -Format 'yyyy-MM-dd HH:mm'); state = $state; files = @($bad); fix = $fix }
            $data['_day'] = @{ date = $today; gb = [math]::Round($spent, 2) }
            Save-Health $data
        }
        finally { $lock.Dispose(); Remove-Item -LiteralPath (Join-Path $j.Folder '_download.lock') -Force -ErrorAction SilentlyContinue }
    }
    if ($Names -or $All -or $n) { Write-Host "Health check: $good of $(@($jobs).Count) in order$(if ($script:Damaged.Count) { ", $($script:Damaged.Count) with damage" })." }
}

# ---- what runs by itself in the background: second copies, repair data, health checks. One thing at a time.
function Get-Upkeep {
    $have = @(Get-Downloads | Where-Object { $_.Status -eq 'complete' })
    $out = [System.Collections.Generic.List[object]]::new()
    $what = Get-Opt 'copyWhat'
    if ($what -ne 'off' -and @($script:Places | Where-Object { $_.role -eq 'copy' -and $_.online }).Count) {
        foreach ($d in $have) {
            $m = Get-ByName $d.Name
            if ($script:Copies[$d.Name] -and $script:Copies[$d.Name].Count -ge @($script:Places | Where-Object { $_.role -eq 'copy' -and $_.online }).Count) { continue }
            $gb = [math]::Max($d.Have, $d.Total) / 1e9
            if ((Get-Opt 'copyMax') -and $gb -gt (Get-Opt 'copyMax')) { continue }
            $flag = if ($m) { Get-Flag $m }
            $yes = switch ($what) { 'all' { $true } 'small' { $gb -le 20 } 'core' { $m.Set -eq 'Core' -or ($flag -and $flag.state -ne 'moved') } 'risk' { $flag -and $flag.state -ne 'moved' } }
            if ($yes) { $out.Add(@{ Do = 'copy'; Name = $d.Name }) }
        }
    }
    $protect = Get-Opt 'protectNew'
    if ($protect -ne 'off' -and (Find-Tool 'par2')) { foreach ($d in $have) { if (-not $d.Packed -and -not [IO.File]::Exists((Join-Path $d.Folder '_repair.par2')) -and ($protect -eq 'all' -or $d.Total -le 20e9)) { $out.Add(@{ Do = 'protect'; Name = $d.Name }) } } }
    if ([int](Get-Opt 'healthDays')) {
        $hour = (Get-Date).Hour
        $ok = switch (Get-Opt 'healthWhen') { 'any' { $true } 'night' { $hour -ge 1 -and $hour -lt 6 } default { -not $script:Slots.Count } }
        if ($ok) { $out.Add(@{ Do = 'health'; Name = '' }) }
    }
    $out.ToArray()
}
function Get-ByName([string]$Name) { foreach ($m in $Models) { if ($m.Name -eq $Name) { return $m } } }
$script:Keeper = $null
$script:KeeperLook = [DateTime]::MinValue
$script:KeeperSkip = @{}      # what did not work is tried again after a day
function Update-Keeper {
    if ($script:Keeper) {
        if (-not $script:Keeper.Handle.IsCompleted) {
            if ($script:Keeper.Do -eq 'health' -and (Get-Opt 'healthWhen') -eq 'idle' -and $script:Slots.Count) { $script:Keeper.Shared.Pause = $true }
            return $false
        }
        Close-Worker $script:Keeper
        $r = $script:Keeper.Shared.Result
        if ($r) { Complete-Upkeep $r; if (-not $r.Ok) { $script:KeeperSkip["$($script:Keeper.Do)|$($script:Keeper.Name)"] = (Get-Date).AddDays(1) } }
        if ($script:Keeper.Do -eq 'health') { $script:KeeperSkip['health|'] = (Get-Date).AddMinutes(30) }
        $script:Keeper = $null
        $script:KeeperLook = [DateTime]::UtcNow.AddSeconds(5)
        return $true
    }
    if ($script:Leaving -or $script:Job -or [DateTime]::UtcNow -lt $script:KeeperLook) { return $false }
    $script:KeeperLook = [DateTime]::UtcNow.AddMinutes(2)
    if ((Get-Opt 'copyWhat') -eq 'off' -and (Get-Opt 'protectNew') -eq 'off' -and (Get-Opt 'healthDays') -eq '0') { return $false }
    foreach ($u in Get-Upkeep) {
        $key = "$($u.Do)|$($u.Name)"
        if ($script:KeeperSkip[$key] -and $script:KeeperSkip[$key] -gt (Get-Date)) { continue }
        $shared = New-Shared
        $shared.Log = $script:Shared.Log; $shared.Extra = @{ Do = $u.Do }
        $script:Keeper = New-Worker $shared 'upkeep' @($u.Name)
        $script:Keeper.Do = $u.Do; $script:Keeper.Name = $u.Name
        break
    }
    $false
}
function Invoke-Upkeep([string]$Do, $List) {
    $ok = $true
    foreach ($m in $List) {
        if ($Do -eq 'copy') { $ok = [bool](Copy-Download $m | Select-Object -Last 1) }
        elseif ($Do -eq 'protect') { Protect-Download $m ([int](Get-Opt 'protectSize')); $ok = [IO.File]::Exists((Join-Path (Get-ModelFolder $m.Name) '_repair.par2')) }
    }
    if ($Do -eq 'health') { Test-Health }
    @{ Ok = $ok; Damaged = $script:Damaged.ToArray(); Again = $script:FetchAgain.ToArray() }
}
function Complete-Upkeep($Result) {
    if (@($Result.Damaged).Count) { Add-Alert 'Damage' 'damaged' @($Result.Damaged) }
    if (@($Result.Again).Count) { $null = Add-Downloads @($Result.Again) }
}

# ---- the planner
$script:Plan = $null
$QuantWord = '(?i)[\s._-]*\b(gguf|original|fp8|fp16|fp4|bf16|int8|int4|awq|gptq|mlx|nvfp4|comfyui|iq\d\w*|ud|q\d\w*|\d+bit|instruct|it|chat|hf)\b|\(.*?\)'
function Get-Family($m) { "$(($m.Name -replace $QuantWord, '' -replace '[^A-Za-z0-9.]+', ' ').Trim().ToLowerInvariant())|$([bool]$m.Unc)" }
function Test-Gguf($m) { "$($m.Source) $($m.Files) $($m.Name)" -match '(?i)gguf' }
function New-ArchivePlan {
    $style = Get-Opt 'planStyle'; $kinds = Get-Opt 'planKinds'; $topic = Get-Opt 'planTopic'; $version = Get-Opt 'planVersion'; $max = [double](Get-Opt 'planMax'); $size = [double](Get-Opt 'planSize')
    $keep = [double](Get-Opt 'planReserve') / 100
    $kindsWanted = switch ($kinds) { 'models' { , @('model') } 'modknow' { , @('model', 'knowledge') } 'know' { , @('knowledge') } 'soft' { , @('software') } default { , @('model', 'knowledge', 'software') } }
    # Several folders on one drive share its space, so every drive counts once.
    $room = 0.0; $seen = @{}
    foreach ($r in Get-Roots) {
        $free = Get-FreeBytes $r; if ($null -eq $free) { continue }
        $total = $free; $id = $r
        try { $d = [IO.DriveInfo]::new([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($r))); if ($IsWindows) { $total = $d.TotalSize; $id = $d.Name } } catch { Write-Verbose 'Network folder.' }
        if ($seen[$id]) { continue }; $seen[$id] = $true
        $room += [math]::Max(0.0, $free / 1e9 - $keep * $total / 1e9)
    }
    $waiting = [double](@($script:Items | Where-Object { "$($_.GB)" -ne '-' } | ForEach-Object { [double]$_.GB }) | Measure-Object -Sum).Sum
    $room = [math]::Max(0.0, $room - $waiting)
    $budget = if ($size) { $size } else { $room }
    $year = (Get-Date).AddYears(-1).ToString('yyyy-MM-dd'); $quarter = (Get-Date).AddDays(-90).ToString('yyyy-MM-dd')
    $have = @{}
    if (Get-Opt 'planSkip') { foreach ($n in $script:HaveInfo.Keys) { $have[$n] = $true }; foreach ($n in $script:Away.Keys) { $have[$n] = $true }; foreach ($i in $script:Items) { $have[$i.Name] = $true } }
    $groups = @{}
    foreach ($m in $Models) {
        if ($have[$m.Name]) { continue }
        if ($m.Kind -notin $kindsWanted) { continue }
        if ($m.Source.StartsWith('web:')) { continue }    # a page to look at, not a file
        if ($m.Kind -eq 'model' -and -not (Test-Topic $m $topic)) { continue }
        if ($m.Kind -ne 'model' -and $topic -notin 'any', 'uncensored' -and $kinds -eq 'all' -and -not (Test-Topic $m $topic)) { continue }
        if ($m.Unc -and (Get-Opt 'planUnc') -eq 'no') { continue }
        if ($m.Warn -in 'gated', 'region' -and -not (Get-Opt 'planGated')) { continue }
        if ((Get-Opt 'planLicense') -eq 'open' -and $m.License -notmatch $OpenLicense) { continue }
        $flag = Get-Flag $m
        if ($flag -and $flag.state -eq 'gone') { continue }
        $gb = if ($m.GB -eq '-') { 0.3 } else { [double]$m.GB }
        if (($max -and $gb -gt $max) -or $gb -gt $budget) { continue }
        $gguf = Test-Gguf $m
        if ($m.Kind -eq 'model') { if (($version -eq 'onlygguf' -and -not $gguf) -or ($version -eq 'onlyoriginal' -and $gguf)) { continue } }
        $trust = Get-Trust $m
        if ($style -eq 'official' -and $m.Kind -eq 'model' -and $trust -ne 'Official maker') { continue }
        $fit = Get-Fit $m
        if ($style -eq 'pc' -and $m.Kind -eq 'model' -and $fit -eq 'big') { continue }
        $score = Get-Score $m
        $v = if ($null -eq $score) { 0.5 } else { $score / 100 }
        $why = if ($null -ne $score) { "liked $score%" } else { '' }
        if ($m.Set -eq 'Core') { $v += 0.25; $why = 'a first choice' }
        if ($m.Kind -eq 'model' -and ($gguf -eq ($version -eq 'gguf'))) { $v += 0.12 }
        switch ($style) {
            'pc' { if ($fit -eq 'gpu') { $v += 0.6; $why = 'runs on your graphics card' } }
            'risk' { if ($flag -and $flag.state -in 'locked', 'changed') { $v += 1.2; $why = $FlagWords[$flag.state] } elseif ($trust -eq 'Community, unvetted') { $v += 0.35; $why = 'from a single person' } elseif ($m.Unc) { $v += 0.25; $why = 'could be taken down' } elseif ($m.Released -and $m.Released -lt $year) { $v += 0.2; $why = 'older' } }
            'liked' { $v *= 2 }
            'new' { if ($m.Released -and $m.Released -gt $quarter) { $v += 0.8; $why = "new, $($m.Released)" } }
            'classic' { if ($m.Released -and $m.Released -lt $year) { $v += 0.8; $why = "from $($m.Released.Substring(0, 4))" } }
            'big' { $v += [math]::Log10($gb + 1) / 2 }
            'offline' { if ($m.Kind -eq 'knowledge') { $v += 0.7; $why = 'knowledge without internet' } elseif ($m.Kind -eq 'software') { $v += 0.4; $why = 'a tool to run or read it' } elseif ($fit -eq 'gpu') { $v += 0.3; $why = 'runs on this PC' } }
            'balanced' { if ($flag -and $flag.state -eq 'locked') { $v += 0.3 }; if ($trust -eq 'Official maker') { $v += 0.1 } }
        }
        $power = switch ($style) { 'small' { 0.8 } 'big' { 0.0 } default { 0.3 } }
        if (-not $groups[$m.Category]) { $groups[$m.Category] = [System.Collections.Generic.List[object]]::new() }
        $groups[$m.Category].Add([pscustomobject]@{ M = $m; GB = $gb; Key = $v / [math]::Pow($gb + 2, $power); Why = $why; Family = Get-Family $m })
    }
    $heads = @{}; $taken = @{}
    foreach ($c in @($groups.Keys)) { $groups[$c] = @($groups[$c] | Sort-Object @{ Expression = 'Key'; Descending = $true }, @{ Expression = { $_.M.No } }); $heads[$c] = 0; $taken[$c] = 0 }
    $left = $budget; $rows = [System.Collections.Generic.List[object]]::new(); $families = @{}; $one = -not (Get-Opt 'planTwins')
    $next = { param($c, $cap) $g = $groups[$c]; while ($heads[$c] -lt $g.Count) { $x = $g[$heads[$c]]; if ($x.GB -le $cap -and -not ($one -and $families[$x.Family])) { return $x }; if ($x.GB -gt $left -or ($one -and $families[$x.Family])) { $heads[$c]++ } else { return $null } } }
    $take = { param($c, $x) $rows.Add([ordered]@{ no = $x.M.No; name = $x.M.Name; gb = $x.GB; cat = $c; why = $x.Why }); $families[$x.Family] = $true; $taken[$c]++; $heads[$c]++ }
    if (Get-Opt 'planEach') { foreach ($c in @($groups.Keys | Sort-Object { $groups[$_][0].GB })) { $x = $null; foreach ($y in $groups[$c]) { if ($y.GB -le [math]::Min($left, [math]::Max(1, $budget * 0.05)) -and -not ($one -and $families[$y.Family])) { $x = $y; break } }; if ($x) { $rows.Add([ordered]@{ no = $x.M.No; name = $x.M.Name; gb = $x.GB; cat = $c; why = $x.Why }); $families[$x.Family] = $true; $taken[$c]++; $left -= $x.GB; $groups[$c] = @($groups[$c] | Where-Object { $_ -ne $x }) } } }
    while ($rows.Count -lt 1500) {
        $best = $null; $bestC = ''; $bestV = -1
        foreach ($c in $groups.Keys) { $x = & $next $c $left; if ($x) { $v = $x.Key * [math]::Pow(0.94, $taken[$c]); if ($v -gt $bestV) { $best = $x; $bestV = $v; $bestC = $c } } }
        if (-not $best) { break }
        & $take $bestC $best
        $left -= $best.GB
    }
    $script:Plan = @{ rows = $rows.ToArray(); gb = [math]::Round(($rows | ForEach-Object { $_.gb } | Measure-Object -Sum).Sum, 1); budget = [math]::Round($budget, 1); room = [math]::Round($room, 1); at = (Get-Date -Format 'HH:mm') }
}

# ---- rules that download by themselves
$AutoPath = Join-Path $HOME '.ai-model-downloader-auto.json'
function Read-Auto { if ([IO.File]::Exists($AutoPath)) { try { $d = [IO.File]::ReadAllText($AutoPath) | ConvertFrom-Json; return @{ got = @($d.got); picks = @($d.picks) } } catch { Write-Verbose 'Notes not readable.' } }; @{ got = @(); picks = @() } }
function Save-Auto($Data) { Write-Safely $AutoPath (@{ got = @($Data.got | Select-Object -Last 2000); picks = @($Data.picks) } | ConvertTo-Json -Depth 4 -Compress) }
function Get-AutoSpent($Data) { $from = (Get-Date).AddDays(-30).ToString('yyyy-MM-dd'); [double](@($Data.got | Where-Object { "$($_.at)" -ge $from } | ForEach-Object { [double]$_.gb }) | Measure-Object -Sum).Sum }
function Invoke-AutoRules([switch]$Look) {
    $mode = Get-Opt 'autoMode'
    if ($mode -eq 'off' -and -not $Look) { return }
    $data = Read-Auto
    $spent = Get-AutoSpent $data; $month = [double](Get-Opt 'autoMonth'); $max = [double](Get-Opt 'autoMax'); $top = [int](Get-Opt 'autoTrend')
    $done = @{}; foreach ($g in $data.got) { $done["$($g.name)"] = $true }
    $lately = (Get-Date).AddDays(-3).ToString('yyyy-MM-dd')
    $hits = @(foreach ($m in $Models) {
            if ($m.Kind -ne 'model' -or $done[$m.Name] -or $script:HaveInfo.ContainsKey($m.Name) -or $script:Away[$m.Name] -or (Get-QueueItem $m.Name)) { continue }
            $flag = Get-Flag $m
            $why = if ($flag -and $flag.state -eq 'locked' -and (Get-Opt 'autoLocked')) { 'locked at its source' } elseif ($flag -and $flag.state -eq 'changed' -and (Get-Opt 'autoChanged')) { 'changed at its source' } elseif ((Get-Opt 'autoNew') -and "$($m.Added)" -ge $lately) { 'new in the list' } elseif ($top -and $m.Rank -gt 0 -and $m.Rank -le $top) { "trending, place $($m.Rank)" }
            if (-not $why -or $m.GB -eq '-') { continue }
            if (($flag -and $flag.state -eq 'gone') -or ($flag -and $flag.state -eq 'locked' -and -not $script:Shared.Token -and $mode -eq 'go')) { continue }
            if (($max -and [double]$m.GB -gt $max) -or -not (Test-Topic $m (Get-Opt 'autoTopic')) -or ($m.Unc -and (Get-Opt 'autoUnc') -eq 'no')) { continue }
            if (((Get-Opt 'autoOfficial') -and (Get-Trust $m) -ne 'Official maker') -or ((Get-Opt 'autoFits') -and (Get-Fit $m) -ne 'gpu')) { continue }
            $score = Get-Score $m
            if ([int](Get-Opt 'autoScore') -and [int]$score -lt [int](Get-Opt 'autoScore')) { continue }
            [pscustomobject]@{ no = $m.No; name = $m.Name; gb = [double]$m.GB; why = $why; first = $(if ($why -like 'locked*') { 0 } elseif ($why -like 'changed*') { 1 } else { 2 }); score = [int]$score }
        }) | Sort-Object first, @{ Expression = 'score'; Descending = $true }
    $picks = @(); $free = [long](@(Get-Roots | ForEach-Object { [long](Get-FreeBytes $_) }) | Measure-Object -Maximum).Maximum / 1e9 - (Get-Opt 'placeKeep')
    foreach ($h in $hits) {
        if ($picks.Count -ge [int](Get-Opt 'autoRun')) { break }
        if (($month -and ($spent + $h.gb) -gt $month) -or $h.gb -gt $free) { continue }
        $picks += $h | Select-Object no, name, gb, why
        $spent += $h.gb; $free -= $h.gb
    }
    if ($Look -or $mode -eq 'suggest') {
        $old = @($data.picks | ForEach-Object { "$($_.name)" })
        $fresh = @($picks | Where-Object { $old -notcontains $_.name })
        $data.picks = @($picks); Save-Auto $data
        if (-not $Look -and $fresh.Count) { Add-Alert 'Auto' 'suggested' @($fresh.name) }
        return
    }
    if (-not $picks.Count) { return }
    $data.got = @($data.got) + @($picks | ForEach-Object { @{ name = $_.name; gb = $_.gb; at = (Get-Date -Format 'yyyy-MM-dd'); why = $_.why } })
    Save-Auto $data
    foreach ($p in $picks) { $script:Shared.Log.Enqueue("Rule: $($p.name) ($($p.gb) GB), $($p.why)") }
    if ($mode -eq 'hold') { foreach ($p in $picks) { $null = Add-QueueItem $p.name 'paused' }; Save-Queue } else { $null = Add-Downloads @($picks.name) }
    Add-Alert 'Auto' $(if ($mode -eq 'hold') { 'put in the queue' } else { 'downloading' }) @($picks.name)
}

# ---- try a model
$TriesPath = Join-Path $HOME '.ai-model-downloader-tries.json'
$script:Tries = @{}
$TryText = @{ quick = 'Explain in a few sentences why the sky is blue.'; story = 'Write a short story about a lighthouse keeper who finds a message in a bottle.'; code = 'Write a Python function that returns the n-th prime number, with a short example.'; reason = 'A boat covers 24 miles downstream in 2 hours and returns in 3 hours. What are the speed of the boat in still water and the speed of the current? Show your steps.' }
function Import-Tries { $script:Tries = @{}; if ([IO.File]::Exists($TriesPath)) { try { $script:Tries = [IO.File]::ReadAllText($TriesPath) | ConvertFrom-Json -AsHashtable } catch { $script:Tries = @{} } } }
function Get-LlamaServer {
    $dir = Join-Path $ToolDir 'llama'
    $exe = if ($IsWindows) { 'llama-server.exe' } else { 'llama-server' }
    $here = Get-ChildItem -LiteralPath $dir -Recurse -File -Filter $exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($here) { return $here.FullName }
    $found = Get-Command -Name $exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found) { return $found.Source }
    if (-not $IsWindows) { Write-Warning 'llama.cpp was not found. Install it with your package manager.'; return }
    # The Vulkan build runs on AMD, NVIDIA and Intel cards alike.
    # The Windows files are in the numbered builds, not in the newest finished release.
    $release = $null; $asset = $null
    foreach ($r in Invoke-RestMethod -Uri 'https://api.github.com/repos/ggml-org/llama.cpp/releases?per_page=15' -Headers @{ 'User-Agent' = 'ai-model-downloader' } -TimeoutSec 60 | ForEach-Object { $_ }) {
        $asset = $r.assets | Where-Object { $_.name -match '^llama-.*bin-win-vulkan-x64\.zip$' } | Select-Object -First 1
        if ($asset) { $release = $r; break }
    }
    if (-not $asset -or -not "$($asset.browser_download_url)".StartsWith('https://github.com/ggml-org/llama.cpp/releases/download/')) { Write-Warning 'No Windows version of llama.cpp was found. Get it from https://github.com/ggml-org/llama.cpp/releases'; return }
    if ("$(Read-Host "Get llama.cpp $($release.tag_name), $(Format-Size $asset.size), from github.com? It runs the test. [Y/n]")" -match '^\s*n') { return }
    $null = [IO.Directory]::CreateDirectory($dir)
    $zip = Join-Path $dir 'llama.zip'
    try {
        Write-Status 'fetching llama.cpp'
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -MaximumRetryCount 3 -RetryIntervalSec 3
        $digest = "$($asset.digest)" -replace '^sha256:', ''
        if (-not $digest -or (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $digest) { throw 'llama.cpp does not match the checksum GitHub lists; not used.' }
        Expand-Archive -LiteralPath $zip -DestinationPath $dir -Force
    }
    finally { if ([IO.File]::Exists($zip)) { [IO.File]::Delete($zip) } }
    (Get-ChildItem -LiteralPath $dir -Recurse -File -Filter $exe | Select-Object -First 1).FullName
}
function Test-Model($Model) {
    $have = Get-Finished $Model
    if (-not $have) { return }
    $file = @(Get-ChildItem -LiteralPath $have.Folder -Recurse -File -Filter '*.gguf' | Where-Object { $_.FullName -notmatch $HelperFile -and $_.Name -notmatch 'mmproj' } | Sort-Object FullName)[0]
    if (-not $file) { Write-Host "$($Model.Name): only GGUF chat models can be tried here. This one has no GGUF file."; return }
    $exe = Get-LlamaServer
    if (-not $exe) { return }
    $l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0); $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
    $arguments = @('-m', $file.FullName, '--host', '127.0.0.1', '--port', "$port", '-c', (Get-Opt 'tryContext'), '-np', '1')
    switch (Get-Opt 'tryDevice') { 'gpu' { $arguments += '-ngl', '999' } 'cpu' { $arguments += '-ngl', '0' } }    # without -ngl llama.cpp fits the model to the card by itself
    $log = Join-Path ([IO.Path]::GetTempPath()) "try-$([guid]::NewGuid().ToString('N'))"
    Write-Host "Starting $($Model.Name). Loading can take a minute..."
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $startInfo = @{ FilePath = $exe; ArgumentList = @($arguments | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }); PassThru = $true; RedirectStandardError = "$log.err"; RedirectStandardOutput = "$log.out" }
    if ($IsWindows) { $startInfo.WindowStyle = 'Hidden' }
    $p = Start-Process @startInfo
    try {
        $ready = $false
        while (-not $p.HasExited -and $watch.Elapsed.TotalMinutes -lt 10) {
            if (Test-Pause) { Write-Host 'Stopped.'; return }
            try { if ((Invoke-RestMethod -Uri "http://127.0.0.1:$port/health" -TimeoutSec 3 -NoProxy).status -eq 'ok') { $ready = $true; break } } catch { Start-Sleep -Milliseconds 500 }
            Write-Status "loading $($Model.Name), $([int]$watch.Elapsed.TotalSeconds) s  [P] stop"
        }
        if (-not $ready) { $tail = @(Get-Content -LiteralPath "$log.err" -Tail 3 -ErrorAction SilentlyContinue) -join ' '; Write-Warning "$($Model.Name) did not start: $tail"; $script:Tries[$Model.Name] = @{ ok = $false; at = (Get-Date -Format 'yyyy-MM-dd'); note = 'did not start' }; return }
        $load = $watch.Elapsed.TotalSeconds
        $what = Get-Opt 'tryWhat'; $ask = if ($what -eq 'own' -and (Get-Opt 'tryOwn')) { Get-Opt 'tryOwn' } elseif ($TryText[$what]) { $TryText[$what] } else { $TryText.quick }
        Write-Status "$($Model.Name) is answering"
        $body = @{ messages = @(@{ role = 'user'; content = $ask }); max_tokens = [int](Get-Opt 'tryTokens'); temperature = 0.7 } | ConvertTo-Json -Depth 5
        $r = Invoke-RestMethod -Uri "http://127.0.0.1:$port/v1/chat/completions" -Method Post -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' -TimeoutSec 900 -NoProxy
        $speed = [math]::Round([double]$r.timings.predicted_per_second, 1); $read = [math]::Round([double]$r.timings.prompt_per_second, 1)
        $answer = "$($r.choices[0].message.content)"; if (-not $answer.Trim()) { $answer = "$($r.choices[0].message.reasoning_content)" }
        $script:Tries[$Model.Name] = @{ ok = $true; at = (Get-Date -Format 'yyyy-MM-dd'); speed = $speed; read = $read; load = [math]::Round($load, 1); device = (Get-Opt 'tryDevice'); answer = $answer.Substring(0, [math]::Min(3000, $answer.Length)) }
        Write-Host "$($Model.Name): $speed tokens a second, loaded in $([math]::Round($load, 1)) s. $(if ($speed -ge 20) { 'Fast.' } elseif ($speed -ge 7) { 'About reading speed.' } else { 'Slow.' })" -ForegroundColor Green
    }
    finally {
        if (-not $p.HasExited) { $p.Kill($true); $null = $p.WaitForExit(5000) }
        foreach ($f in "$log.err", "$log.out") { if ([IO.File]::Exists($f)) { try { [IO.File]::Delete($f) } catch { Write-Verbose 'Log still open.' } } }
        Write-Safely $TriesPath ($script:Tries | ConvertTo-Json -Depth 4)
    }
}

# ---- alerts
$SecretPath = Join-Path $HOME '.ai-model-downloader-secret'
$script:AlertBag = [System.Collections.Generic.List[object]]::new()
$script:AlertLast = [DateTime]::MinValue
$script:AlertNote = ''
$script:Alerter = $null
# Kept in a file of its own. On Windows it is encrypted for your account on this PC.
function Set-AlertSecret([string]$Text) {
    if (-not $Text.Trim()) { if ([IO.File]::Exists($SecretPath)) { [IO.File]::Delete($SecretPath) }; return }
    Write-Safely $SecretPath (ConvertFrom-SecureString (ConvertTo-SecureString $Text.Trim() -AsPlainText -Force))
    if (-not $IsWindows) { [IO.File]::SetUnixFileMode($SecretPath, 'UserRead, UserWrite') }
}
function Get-AlertSecret { if ([IO.File]::Exists($SecretPath)) { try { [System.Net.NetworkCredential]::new('', (ConvertTo-SecureString ([IO.File]::ReadAllText($SecretPath).Trim()))).Password } catch { '' } } else { '' } }
# Somewhere to send it: a channel, or a paired phone with notifications on
function Test-CanAlert { (Get-Opt 'alertBy') -ne 'off' -or ($script:RemoteOn -and (Test-HasPush)) }
function Add-Alert([string]$Kind, [string]$What, [string[]]$Names) {
    if (-not (Test-CanAlert) -or -not $Names.Count -or -not (Get-Opt "alert$Kind")) { return }
    $script:AlertBag.Add(@{ What = $What; Names = $Names })
}
function Test-Quiet([datetime]$Now = (Get-Date)) {
    if ((Get-Opt 'alertQuiet') -notmatch '^(\d+)-(\d+)$') { return $false }
    $Now.Hour -ge [int]$Matches[1] -or $Now.Hour -lt [int]$Matches[2]
}
function Get-AlertText($Bag) {
    $lines = foreach ($g in $Bag | Group-Object { $_.What }) {
        $names = @($g.Group | ForEach-Object { $_.Names })
        if ((Get-Opt 'alertNames') -eq 'count') { "$($names.Count) $($g.Name)" } else { "$($g.Name.Substring(0, 1).ToUpper())$($g.Name.Substring(1)): $(($names | Select-Object -First 8) -join ', ')$(if ($names.Count -gt 8) { " and $($names.Count - 8) more" })" }
    }
    $lines -join "`n"
}
function Show-Notice([string]$title, [string]$Text) {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $icon = [System.Windows.Forms.NotifyIcon]::new()
    try { $icon.Icon = [System.Drawing.SystemIcons]::Information; $icon.Visible = $true; $icon.ShowBalloonTip(8000, $title, $Text, [System.Windows.Forms.ToolTipIcon]::Info); $until = (Get-Date).AddSeconds(8); while ((Get-Date) -lt $until) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 100 } } finally { $icon.Dispose() }
}
# To the paired phones and to the channel that is set. Only = just this phone. Returns the phones that took their permission back.
function Send-Alert([string]$Text, [string]$Only = '') {
    $phones = if ($Only -or ($script:RemoteOn -and (Test-HasPush))) { Send-Push $Text $Only }
    if ($phones) { $phones.Gone }
    if (-not $Only -and (Get-Opt 'alertBy') -ne 'off') { Send-ToChannel $Text }
    if ($phones -and -not $phones.Sent) { throw $(if ($phones.Why) { $phones.Why } else { 'this phone has notifications switched off' }) }
}
function Send-ToChannel([string]$Text) {
    $by = Get-Opt 'alertBy'; $secret = Get-AlertSecret; $title = 'AI Model Downloader'
    if ($by -notin 'off', 'windows' -and -not $secret) { throw 'Enter your topic, token or address first.' }
    $post = { param($Url, $Data) $null = Invoke-RestMethod -Uri $Url -Method Post -Body ([Text.Encoding]::UTF8.GetBytes(($Data | ConvertTo-Json -Depth 4))) -ContentType 'application/json; charset=utf-8' -TimeoutSec 30 -MaximumRedirection 0 }
    try {
        switch ($by) {
            'ntfy' { if ($secret -notmatch '^[A-Za-z0-9_-]{1,64}$') { throw 'A topic has only letters, digits, - and _, at most 64.' }; & $post (Get-Opt 'alertServer').TrimEnd('/') @{ topic = $secret; title = $title; message = $Text } }
            'discord' { if ($secret -notmatch '^https://(\w+\.)?discord(app)?\.com/api/webhooks/') { throw 'That is not a Discord webhook address.' }; & $post $secret @{ content = "**$title**`n$($Text.Substring(0, [math]::Min(1800, $Text.Length)))"; allowed_mentions = @{ parse = @() } } }
            'telegram' { if ($secret -notmatch '^\d+:[\w-]+$') { throw 'That is not a bot token.' }; if (-not (Get-Opt 'alertChat')) { throw 'Enter the chat number as well.' }; & $post "https://api.telegram.org/bot$secret/sendMessage" @{ chat_id = (Get-Opt 'alertChat'); text = "$title`n$Text" } }
            'webhook' { if ($secret -notmatch '^https?://\S+$') { throw 'The address has to start with https://.' }; & $post $secret @{ title = $title; message = $Text } }
            'windows' {
                if (-not $IsWindows) { throw 'Notices on the PC work on Windows only.' }
                Show-Notice $title $Text
            }
        }
    }
    catch { throw "$($_.Exception.Message)".Replace($(if ($secret) { $secret } else { [char]0 }), '***') }    # an error text never shows the secret
}
# Called about once a second. Sends what has gathered, as often as is allowed.
function Update-Alerts {
    if ($script:Alerter) {
        if (-not $script:Alerter.Handle.IsCompleted) { return }
        Close-Worker $script:Alerter
        $script:AlertNote = "$($script:Alerter.Shared.Result)"
        if (@($script:Alerter.Shared.Gone).Count) { Complete-Push @($script:Alerter.Shared.Gone) }
        $script:Alerter = $null
    }
    if (-not $script:AlertBag.Count -or (Test-Quiet) -or $script:Leaving) { return }
    if ([DateTime]::UtcNow -lt $script:AlertLast.AddMinutes($(if ((Get-Opt 'alertBundle') -eq '1') { 0.2 } else { [int](Get-Opt 'alertBundle') }))) { return }
    $script:AlertLast = [DateTime]::UtcNow
    Start-Alert (Get-AlertText $script:AlertBag)
    $script:AlertBag.Clear()
}
function Start-Alert([string]$Text, [string]$Only = '') {
    $shared = New-Shared; $shared.Log = $script:Shared.Log; $shared.Extra = @{ Text = $Text; Only = $Only }
    $script:Alerter = New-Worker $shared 'alert' @()
}

# ---- what the panel shows under the settings: lines of text, the same in the window and on the page
function Get-SectionReport([string]$Id) {
    switch ($Id) {
        'plan' {
            if (-not $script:Plan) { return 'No plan yet. Choose what you like above, then press Make a plan.' }
            $p = $script:Plan
            "$($p.rows.Count) items, $($p.gb) GB of $($p.budget) GB. Free for downloads now: $($p.room) GB."
            if ($p.gb -gt $p.room) { 'This is more than fits on the connected drives now. Add a drive, or make the plan smaller.' }
            foreach ($g in $p.rows | Group-Object { $_.cat } | Sort-Object Count -Descending) {
                ''; "$($g.Name) ($($g.Count), $([math]::Round(($g.Group | ForEach-Object { $_.gb } | Measure-Object -Sum).Sum, 1)) GB)"
                foreach ($r in $g.Group) { "   $($r.name), $([math]::Round($r.gb, 2)) GB$(if ($r.why) { ", $($r.why)" })" }
            }
        }
        'drives' {
            "Main folder: $($script:Root), $(Format-Size ([long](Get-FreeBytes $script:Root))) free"
            $i = 0
            foreach ($p in $script:Places) { $i++; $c = $script:Catalog[$p.id]; $n = if ($c) { @($c.items.Keys).Count } else { 0 }; "$i. $($p.label), $(if ($p.role -eq 'copy') { 'second copies' } else { 'downloads' }), $n item(s), $(if ($p.online) { "$(Format-Size ([long](Get-FreeBytes $p.path))) free" } else { "not connected, last seen $($c.seen)" })" }
            $twice = @($script:HaveInfo.Keys | Where-Object { $script:Copies[$_] }).Count
            "$twice of $($script:HaveInfo.Count) downloads here have a second copy."
        }
        'health' {
            $d = Read-Health
            $rows = @($d.GetEnumerator() | Where-Object { $_.Key -ne '_day' })
            if (-not $rows.Count) { return 'Nothing was checked yet.' }
            $bad = @($rows | Where-Object { $_.Value.state -ne 'good' })
            "$($rows.Count - $bad.Count) of $($rows.Count) checked downloads are in order.$(if ($d['_day']) { " Read on $($d['_day'].date): $([math]::Round($d['_day'].gb, 1)) GB." })"
            foreach ($r in $bad) { $id, $name = $r.Key -split '\|', 2; "$name$(if ($id -ne 'main') { ' (second copy)' }): $(if ($r.Value.state -eq 'repaired') { "repaired with $($r.Value.fix)" } else { "DAMAGED, $(@($r.Value.files) -join ', ')" }), $($r.Value.at)" }
        }
        'auto' {
            $d = Read-Auto
            "Taken by rules in the last 30 days: $([math]::Round((Get-AutoSpent $d), 1)) GB."
            if ($d.picks.Count) { 'Suggestions:'; foreach ($p in $d.picks) { "   $($p.name), $($p.gb) GB, $($p.why)" } } else { 'No suggestions right now.' }
            $last = @($d.got | Select-Object -Last 8); if ($last.Count) { 'Taken last:'; foreach ($p in $last) { "   $($p.at)  $($p.name), $($p.gb) GB, $($p.why)" } }
        }
        'try' {
            if (-not $script:Tries.Count) { return 'Nothing was tried yet. Tick one or more downloaded GGUF chat models, then press Try ticked now.' }
            foreach ($t in $script:Tries.GetEnumerator() | Sort-Object { -[double]$_.Value.speed }) { if ($t.Value.ok) { "$($t.Key): $($t.Value.speed) tokens a second, loaded in $($t.Value.load) s ($($t.Value.at))"; "   $(($t.Value.answer -replace '\s+', ' ').Substring(0, [math]::Min(400, ($t.Value.answer -replace '\s+', ' ').Length)))" } else { "$($t.Key): $($t.Value.note) ($($t.Value.at))" } }
        }
        'alerts' {
            if ([IO.File]::Exists($SecretPath)) { 'Topic, token or address: entered.' } else { 'Topic, token or address: not entered yet.' }
            if ($script:AlertNote) { $script:AlertNote }
            if ($script:AlertBag.Count) { "$($script:AlertBag.Count) message(s) wait$(if (Test-Quiet) { ' for the end of the quiet hours' })." }
        }
    }
}
function Get-ArchiveView {
    [ordered]@{
        scenarios = @($Scenarios | ForEach-Object { [ordered]@{ id = $_.id; title = $_.title; text = $_.text; on = $script:Scenario -eq $_.id } })
        sections  = @($OptionSpec | ForEach-Object {
                [ordered]@{ id = $_.id; title = $_.title; text = $_.text; acts = $_.acts; report = @(Get-SectionReport $_.id)
                    items = @($_.items | ForEach-Object { $o = $_; [ordered]@{ k = $o.k; t = $o.t; label = $o.label; value = Get-Opt $o.k; of = @(if ($o.of) { foreach ($c in $o.of.GetEnumerator()) { , @("$($c.Key)", "$($c.Value)") } }) } }) }
            })
        plan      = @(if ($script:Plan) { $script:Plan.rows | ForEach-Object { $_.no } })
    }
}
# Every button of the panel, for the window and the page. Returns a message.
function Invoke-ArchiveAction([string]$Op, [string]$Value, [string[]]$Names) {
    switch ($Op) {
        'opt' { $k, $v = $Value -split '=', 2; if (-not (Set-Opt $k $v)) { throw 'That value does not work here.' }; $script:Scenario = ''; Save-Config; $script:KeeperLook = [DateTime]::UtcNow.AddSeconds(5); return '' }
        'scenario' { if (-not (Use-Scenario $Value)) { throw 'Unknown setup.' }; Save-Config; $n = ($Scenarios | Where-Object { $_.id -eq $Value }); $extra = if ($n.set.copyWhat -and $n.set.copyWhat -ne 'off' -and -not @($script:Places | Where-Object { $_.role -eq 'copy' }).Count) { ' Add a drive for second copies to make full use of it.' }; return "Set: $($n.title).$extra" }
        'plan' { New-ArchivePlan; if (-not $script:Plan.rows.Count) { return 'Nothing fits these choices.' }; return "$($script:Plan.rows.Count) items, $($script:Plan.gb) GB." }
        'plantick' { if (-not $script:Plan) { throw 'Make a plan first.' }; return '' }
        'planqueue' { if (-not $script:Plan -or -not $script:Plan.rows.Count) { throw 'Make a plan first.' }; $n = Add-Downloads @($script:Plan.rows | ForEach-Object { $_.name }); return "$n added to the queue." }
        'placeadd' { $l = Add-Place $Value 'more'; Update-HaveInfo; return "Added: $l" }
        'copyadd' { $l = Add-Place $Value 'copy'; Update-HaveInfo; $script:KeeperLook = [DateTime]::UtcNow.AddSeconds(5); return "Second copies can go to $l" }
        'placedrop' { $l = Remove-Place ($Value -as [int]); Update-HaveInfo; return "Forgotten: $l. Its files are still there." }
        { $_ -in 'copy', 'restore', 'health', 'try' } { if (-not $Names.Count) { throw 'Tick the downloads you want first.' }; Start-AnyJob $_ $Names; return '' }
        'healthall' { Start-AnyJob 'healthall' @(); return '' }
        'autonow' { Invoke-AutoRules -Look; $n = (Read-Auto).picks.Count; return $(if ($n) { "$n suggestion(s)." } else { 'No rule fits anything right now.' }) }
        'autoqueue' { $d = Read-Auto; if (-not $d.picks.Count) { throw 'There are no suggestions.' }; $n = Add-Downloads @($d.picks | ForEach-Object { "$($_.name)" }); $d.got = @($d.got) + @($d.picks | ForEach-Object { @{ name = $_.name; gb = $_.gb; at = (Get-Date -Format 'yyyy-MM-dd'); why = $_.why } }); $d.picks = @(); Save-Auto $d; return "$n added to the queue." }
        'autoclear' { $d = Read-Auto; $d.picks = @(); Save-Auto $d; return 'Cleared.' }
        'tryclear' { $script:Tries = @{}; Write-Safely $TriesPath '{}'; return 'Cleared.' }
        'alertsecret' { Set-AlertSecret $Value; return $(if ($Value.Trim()) { 'Saved. Press Send a test.' } else { 'Removed.' }) }
        'alerttest' { if (-not (Test-CanAlert)) { throw 'Choose how to send first.' }; if ($script:Alerter) { return 'Still sending the last one.' }; $script:AlertNote = 'Sending...'; Start-Alert 'This is a test. Alerts work.'; return 'Sending a test.' }
    }
    throw 'Unknown request.'
}
function Start-AnyJob([string]$Mode, [string[]]$Names) { if ($script:Window) { if ($script:Job) { throw 'Another task is still running. Wait for it, or press Stop.' }; Start-Task $Mode $Names } else { Start-WebJob $Mode $Names } }

# ---- speed for everything together, a calm network, and the timetable
# While one of these is on, every download engine goes through a small gate inside this program (127.0.0.1, with a password of its own).
# The gate hands the bytes on unread and lets through no more than allowed, so the limit is for everything together and can change at any moment.
$PanelSpec = @(
    @{ id = 'slow'; items = @(
            @{ k = 'slowMove'; t = 'bool'; label = 'Move a slow download to the bottom of the queue and go on with the next one'; def = $true }
            @{ k = 'slowUnder'; t = 'number'; label = 'Slow means: below this speed, in MB/s'; def = 1; max = 1000 }
            @{ k = 'slowWait'; t = 'number'; label = 'For this many seconds without a break'; def = 60; max = 3600 }
        ) }
    @{ id = 'speed'; items = @(
            @{ k = 'netCalm'; t = 'bool'; label = 'Slow down by itself when the network gets busy'; def = $false }
            @{ k = 'netWatch'; t = 'choice'; label = 'What to watch'; def = 'both'; of = [ordered]@{ both = 'My router and the internet connection'; router = 'Only my router (Wi-Fi and home network)'; internet = 'Only the internet connection (asks 1.1.1.1 how quickly it answers)' } }
            @{ k = 'netMs'; t = 'number'; label = 'Busy means: answers take this much longer than normal, in milliseconds'; def = 40; max = 2000 }
            @{ k = 'netFloor'; t = 'number'; label = 'Never go below this speed, in MB/s'; def = 1; max = 1000 }
            @{ k = 'netOthers'; t = 'number'; label = 'Also slow down when other programs on this PC use more than this, in MB/s (0 = ignore them)'; def = 0; max = 1000 }
        ) }
    @{ id = 'after'; items = @(
            @{ k = 'dmAfter'; t = 'choice'; label = 'After pressing Download'; def = 'auto'; of = [ordered]@{ auto = 'Show the download manager, unless its own window is open'; always = 'Always show the download manager'; never = 'Stay where I am' } }
            @{ k = 'queueStart'; t = 'choice'; label = 'The queue when the app opens again'; def = 'go'; of = [ordered]@{ go = 'Carries on by itself, if it was running when you closed the app'; hold = 'Is there, but waits until I press Start all' } }
            @{ k = 'slowDrive'; t = 'choice'; label = 'On hard disks and other slow drives'; def = 'curl'; of = [ordered]@{ curl = 'Use curl: writes from front to back, which such a drive does best'; aria2 = 'Use aria2: 16 connections, which makes the drive jump around'; same = 'Use the engine chosen above, also when it has to join pieces' } }
        ) }
    @{ id = 'folders'; items = @(
            @{ k = 'treeNew'; t = 'bool'; label = 'Put new downloads into the folder tree (Models, Software, Knowledge, then the section)'; def = $false }
        ) }
    @{ id = 'phone'; items = @(
            @{ k = 'phoneWait'; t = 'choice'; label = 'When a download has a question and my phone gets notifications, wait this long before the next one starts'; def = '10'; of = [ordered]@{ '2' = '2 minutes'; '10' = '10 minutes'; '30' = '30 minutes'; '120' = '2 hours' } }
            @{ k = 'phoneAwake'; t = 'bool'; label = 'Keep this PC awake while the phone remote is on, also when nothing is downloading'; def = $false }
        ) }
)
foreach ($s in $PanelSpec) { foreach ($o in $s.items) { $OptionOf[$o.k] = $o } }

$GateCode = @'
using System; using System.Collections.Concurrent; using System.Collections.Generic; using System.Diagnostics; using System.IO; using System.Linq;
using System.Net; using System.Net.NetworkInformation; using System.Net.Security; using System.Net.Sockets; using System.Text; using System.Threading; using System.Threading.Tasks;
namespace AiModelDownloader {
public static class Gate {
    static TcpListener listener; public static int Port;
    static readonly object door = new object();
    static readonly ConcurrentDictionary<string, string> routes = new ConcurrentDictionary<string, string>();   // password -> proxy behind it, or ""
    public static long Limit;          // bytes a second for everything together, 0 = none
    static long calm;                  // what the network watch allows, 0 = everything
    public static long Total;          // bytes received through the gate
    public static long Calm { get { return Interlocked.Read(ref calm); } }
    public static long Allowed { get { long a = Interlocked.Read(ref Limit), b = Interlocked.Read(ref calm); return a <= 0 ? b : b <= 0 ? a : Math.Min(a, b); } }

    public static void Start() {
        lock (door) {
            if (listener != null) return;
            var l = new TcpListener(IPAddress.Loopback, 0); l.Start(64); Port = ((IPEndPoint)l.LocalEndpoint).Port; listener = l;
            Task.Run(async () => { while (true) { TcpClient c; try { c = await l.AcceptTcpClientAsync().ConfigureAwait(false); } catch { await Task.Delay(200).ConfigureAwait(false); continue; } var t = Task.Run(() => Serve(c)); } });
        }
    }
    public static string Open(string upstream) { string pass = Guid.NewGuid().ToString("N"); routes[pass] = upstream ?? ""; return pass; }
    public static void Close(string pass) { string x; if (pass != null) routes.TryRemove(pass, out x); }

    // Every piece gets a place in one long line of bytes, and the line moves at the allowed speed.
    static double issued, moved; static long at = Stopwatch.GetTimestamp();
    static async Task Wait(int n) {
        Interlocked.Add(ref Total, n);
        double place = -1;
        while (true) {
            long lim = Allowed; int ms;
            lock (door) {
                long now = Stopwatch.GetTimestamp(); double sec = (now - at) / (double)Stopwatch.Frequency; at = now;
                if (lim <= 0) { moved = issued; if (place < 0) return; return; }
                moved = Math.Min(moved + sec * lim, issued + lim * 0.1);
                if (place < 0) { issued += n; place = issued; }
                if (moved >= place) return;
                ms = (int)Math.Min(200, Math.Max(5, 1000 * (place - moved) / lim));
            }
            await Task.Delay(ms).ConfigureAwait(false);
        }
    }
    static async Task Pump(Stream from, Stream to, bool counted) {
        var buf = new byte[counted ? 32768 : 8192]; int n;
        while ((n = await from.ReadAsync(buf, 0, buf.Length).ConfigureAwait(false)) > 0) {
            if (counted) await Wait(n).ConfigureAwait(false);
            await to.WriteAsync(buf, 0, n).ConfigureAwait(false);
        }
    }
    static async Task<string> Head(Stream s) {
        var b = new List<byte>(); var one = new byte[1];
        while (b.Count < 16384) {
            if (await s.ReadAsync(one, 0, 1).ConfigureAwait(false) < 1) return "";
            b.Add(one[0]); int c = b.Count;
            if (c >= 4 && b[c - 1] == 10 && b[c - 2] == 13 && b[c - 3] == 10 && b[c - 4] == 13) return Encoding.ASCII.GetString(b.ToArray());
        }
        return "";
    }
    static Task Say(Stream s, string text) { var b = Encoding.ASCII.GetBytes(text); return s.WriteAsync(b, 0, b.Length); }
    static async Task Serve(TcpClient c) {
        TcpClient far = null;
        try {
            c.NoDelay = true; var s = c.GetStream(); string head = await Head(s).ConfigureAwait(false);
            var lines = head.Split(new[] { "\r\n" }, StringSplitOptions.None); var first = lines[0].Split(' '); string pass = null, up;
            foreach (var l in lines) if (l.StartsWith("Proxy-Authorization: Basic ", StringComparison.OrdinalIgnoreCase)) try { pass = Encoding.UTF8.GetString(Convert.FromBase64String(l.Substring(27).Trim())).Split(':')[0]; } catch { }
            if (pass == null || !routes.TryGetValue(pass, out up)) { await Say(s, "HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm=\"gate\"\r\nContent-Length: 0\r\nConnection: close\r\n\r\n").ConfigureAwait(false); return; }
            int cut = first.Length > 1 ? first[1].LastIndexOf(':') : -1, port = 0;
            if (first[0] != "CONNECT" || cut < 1 || !int.TryParse(first[1].Substring(cut + 1), out port) || port < 1 || port > 65535) { await Say(s, "HTTP/1.1 405 Method Not Allowed\r\nContent-Length: 0\r\nConnection: close\r\n\r\n").ConfigureAwait(false); return; }
            string host = first[1].Substring(0, cut).Trim('[', ']');
            Stream f;
            try {
                if (up == "") { far = await Reach(host, port).ConfigureAwait(false); f = far.GetStream(); }
                else { var u = new Uri(up); far = await Reach(u.Host.Trim('[', ']'), u.Port).ConfigureAwait(false); f = await Through(far, u, host, port).ConfigureAwait(false); }
            } catch { await Say(s, "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n").ConfigureAwait(false); return; }
            await Say(s, "HTTP/1.1 200 Connection established\r\n\r\n").ConfigureAwait(false);
            await Task.WhenAny(Pump(s, f, false), Pump(f, s, true)).ConfigureAwait(false);
        } catch { } finally { try { c.Close(); } catch { } try { if (far != null) far.Close(); } catch { } }
    }
    static async Task<TcpClient> Reach(string host, int port) {
        IPAddress ip; var all = IPAddress.TryParse(host, out ip) ? new[] { ip } : await Dns.GetHostAddressesAsync(host).ConfigureAwait(false); Exception last = null;
        foreach (var a in all.OrderBy(x => x.AddressFamily == AddressFamily.InterNetwork ? 0 : 1).Take(4)) {
            var t = new TcpClient(a.AddressFamily);
            try {
                if (Allowed > 0) t.ReceiveBufferSize = 262144;    // or the system collects far more than is let through
                t.NoDelay = true; var go = t.ConnectAsync(a, port);
                if (await Task.WhenAny(go, Task.Delay(10000)).ConfigureAwait(false) != go) { var x = go.ContinueWith(y => { var e = y.Exception; }); throw new TimeoutException(); }
                await go.ConfigureAwait(false); return t;
            } catch (Exception e) { last = e; t.Close(); }
        }
        throw last ?? new IOException("no address");
    }
    static async Task<Stream> Through(TcpClient t, Uri u, string host, int port) {
        Stream f = t.GetStream(); string user = null, word = "";
        if (u.UserInfo != "") { var p = u.UserInfo.Split(new[] { ':' }, 2); user = Uri.UnescapeDataString(p[0]); if (p.Length > 1) word = Uri.UnescapeDataString(p[1]); }
        if (u.Scheme == "socks5") {
            await f.WriteAsync(user == null ? new byte[] { 5, 1, 0 } : new byte[] { 5, 2, 0, 2 }, 0, user == null ? 3 : 4).ConfigureAwait(false);
            var r = await Exactly(f, 2).ConfigureAwait(false); if (r[0] != 5 || r[1] == 255) throw new IOException("socks");
            if (r[1] == 2) { var a = Encoding.UTF8.GetBytes(user); var b = Encoding.UTF8.GetBytes(word); var m = new List<byte> { 1, (byte)a.Length }; m.AddRange(a); m.Add((byte)b.Length); m.AddRange(b); await f.WriteAsync(m.ToArray(), 0, m.Count).ConfigureAwait(false); if ((await Exactly(f, 2).ConfigureAwait(false))[1] != 0) throw new IOException("login"); }
            var h = Encoding.ASCII.GetBytes(host); var q = new List<byte> { 5, 1, 0, 3, (byte)h.Length }; q.AddRange(h); q.Add((byte)(port >> 8)); q.Add((byte)port); await f.WriteAsync(q.ToArray(), 0, q.Count).ConfigureAwait(false);
            var z = await Exactly(f, 4).ConfigureAwait(false); if (z[1] != 0) throw new IOException("refused");
            await Exactly(f, (z[3] == 1 ? 4 : z[3] == 4 ? 16 : (await Exactly(f, 1).ConfigureAwait(false))[0]) + 2).ConfigureAwait(false); return f;
        }
        if (u.Scheme == "https") { var ssl = new SslStream(f); await ssl.AuthenticateAsClientAsync(u.Host).ConfigureAwait(false); f = ssl; }
        string to = (host.Contains(":") ? "[" + host + "]" : host) + ":" + port;
        await Say(f, "CONNECT " + to + " HTTP/1.1\r\nHost: " + to + "\r\n" + (user == null ? "" : "Proxy-Authorization: Basic " + Convert.ToBase64String(Encoding.UTF8.GetBytes(user + ":" + word)) + "\r\n") + "\r\n").ConfigureAwait(false);
        var answer = (await Head(f).ConfigureAwait(false)).Split(' '); if (answer.Length < 2 || answer[1] != "200") throw new IOException("proxy"); return f;
    }
    static async Task<byte[]> Exactly(Stream s, int n) { var b = new byte[n]; int i = 0, k; while (i < n) { k = await s.ReadAsync(b, i, n - i).ConfigureAwait(false); if (k < 1) throw new IOException("closed"); i += k; } return b; }

    // ---- the network watch
    static bool on, running; static string watch = "both"; static double tooSlow = 40; static long floor = 1000000, others;
    public static double[] Ms = { -1, -1 }, Normal = { -1, -1 }; public static double Ours, Others; public static string Why = ""; public static bool Deaf;
    static readonly List<double>[] seen = { new List<double>(), new List<double>() }; static readonly int[] asked = new int[2], heard = new int[2]; static double peak; static int rest, quiet;
    public static void SetCalm(bool wanted, string what, double ms, long lowest, long other) {
        if (what != watch) { lock (seen) { foreach (var l in seen) l.Clear(); asked[0] = asked[1] = heard[0] = heard[1] = 0; } }
        watch = what; tooSlow = Math.Max(1, ms); floor = Math.Max(200000, lowest); others = other;
        if (!wanted) { on = false; Interlocked.Exchange(ref calm, 0); Why = ""; return; }
        on = true; if (running) return; running = true;
        Task.Run(async () => { long was = 0, card = 0; while (true) { try {
            if (!on) { was = 0; await Task.Delay(1000).ConfigureAwait(false); continue; }
            var a = watch == "internet" ? Task.FromResult(-2.0) : Ask(Router()); var b = watch == "router" ? Task.FromResult(-2.0) : Ask("1.1.1.1");
            await Task.WhenAll(a, b, Task.Delay(1000)).ConfigureAwait(false);
            long t = Interlocked.Read(ref Total), r = Received(); double mine = was > 0 ? t - was : 0, all = card > 0 ? r - card : 0; was = Math.Max(1, t); card = r;
            Step(a.Result, b.Result, mine, Math.Max(0, all - mine * 1.06));
        } catch { await Task.Delay(1000).ConfigureAwait(false); } } });
    }
    static async Task<double> Ask(string who) { if (who == null) return -2; try { using (var p = new Ping()) { var r = await p.SendPingAsync(who, 1000).ConfigureAwait(false); return r.Status == IPStatus.Success ? Math.Max(0.5, r.RoundtripTime) : -1; } } catch { return -1; } }
    static IEnumerable<NetworkInterface> Cards() { return NetworkInterface.GetAllNetworkInterfaces().Where(n => n.OperationalStatus == OperationalStatus.Up && n.GetIPProperties().GatewayAddresses.Any(g => g.Address.AddressFamily == AddressFamily.InterNetwork && !g.Address.Equals(IPAddress.Any))); }
    static string Router() { try { return Cards().SelectMany(n => n.GetIPProperties().GatewayAddresses).Where(g => g.Address.AddressFamily == AddressFamily.InterNetwork && !g.Address.Equals(IPAddress.Any)).Select(g => g.Address.ToString()).FirstOrDefault(); } catch { return null; } }
    static long Received() { try { return Cards().Select(n => n.GetIPStatistics().BytesReceived).DefaultIfEmpty(0L).Max(); } catch { return 0; } }
    public static void Forget() { lock (seen) { foreach (var l in seen) l.Clear(); asked[0] = asked[1] = heard[0] = heard[1] = 0; peak = 0; rest = quiet = 0; Interlocked.Exchange(ref calm, 0); Why = ""; Deaf = false; } }
    // One second of watching. Answer times in ms, -1 = no answer, -2 = not asked. Speeds in bytes a second.
    public static void Step(double router, double internet, double mine, double other) {
        lock (seen) {
            Ours = Ours * 0.6 + mine * 0.4; Others = Others * 0.6 + other * 0.4; if (Calm == 0) peak = Math.Max(peak * 0.999, Ours);
            string why = ""; int deaf = 0, used = 0; var got = new[] { router, internet };
            for (int i = 0; i < 2; i++) {
                if (got[i] == -2) { Ms[i] = -1; continue; }
                used++; asked[i]++; if (got[i] >= 0) heard[i]++;
                if (heard[i] == 0) { if (asked[i] >= 8) deaf++; Ms[i] = -1; continue; }    // it never answers, so silence says nothing
                var l = seen[i]; l.Add(got[i] < 0 ? 1000 : got[i]); if (l.Count > 300) l.RemoveAt(0);
                var sorted = l.OrderBy(x => x).ToList(); Normal[i] = sorted[(int)(sorted.Count * 0.2)];
                var last = l.Skip(Math.Max(0, l.Count - 3)).OrderBy(x => x).ToList(); Ms[i] = last[last.Count / 2];
                if (l.Count >= 3 && Ms[i] > Normal[i] + tooSlow && why == "") why = (i == 0 ? "the router" : "the internet connection") + (Ms[i] >= 1000 ? " does not answer" : " answers in " + (int)Ms[i] + " ms, normally " + (int)Math.Ceiling(Normal[i]));
            }
            Deaf = used > 0 && deaf == used;
            if (why == "" && others > 0 && Others > others) why = "other programs use " + (Others / 1e6).ToString("0.0", System.Globalization.CultureInfo.InvariantCulture) + " MB/s";
            if (rest > 0) rest--;
            long now = Calm;
            if (why != "") {
                Why = why; quiet = 0;
                if (rest == 0) { double from = now > 0 ? Math.Min(now, Math.Max(Ours, now * 0.7)) : Ours; if (from > 0 || now > 0) { Interlocked.Exchange(ref calm, Math.Max(floor, (long)(from * 0.65))); rest = 3; } }
            } else if (now > 0 && ++quiet >= 8) {
                double up = now * 1.12 + 100000; if (up > Math.Max(peak, floor) * 1.4 || (Limit > 0 && up > Limit * 1.2)) { Interlocked.Exchange(ref calm, 0); Why = ""; } else Interlocked.Exchange(ref calm, (long)up);
            }
        }
    }
}
}
'@
$script:GateOn = $false; $script:GateFor = $null; $script:GateFailed = $false; $script:GateUrl = ''
function Start-Gate {
    if ($script:GateFailed) { return $false }
    try {
        if (-not ('AiModelDownloader.Gate' -as [type])) { Add-Type -TypeDefinition $GateCode -ErrorAction Stop }
        [AiModelDownloader.Gate]::Start()
        return $true
    }
    catch { $script:GateFailed = $true; Write-Warning "The shared speed limit is not available here, so each download gets its own share: $($_.Exception.Message)"; return $false }
}
# The proxy that the engines use: the gate when it is needed (it goes on through your own proxy), otherwise your own proxy or nothing.
function Get-EngineProxy {
    if (-not $script:GateOn) { return $script:Proxy }
    if (-not (Start-Gate)) { $script:GateOn = $false; return $script:Proxy }
    if ($script:GateFor -cne "$($script:Proxy)" -or -not $script:GateUrl) { $script:GateFor = "$($script:Proxy)"; $script:GateUrl = "http://$([AiModelDownloader.Gate]::Open($script:Proxy)):x@127.0.0.1:$([AiModelDownloader.Gate]::Port)" }
    $script:GateUrl
}
function Close-EngineProxy { if ($script:GateUrl -match '//([0-9a-f]{32}):') { [AiModelDownloader.Gate]::Close($Matches[1]) }; $script:GateUrl = '' }

# ---- the timetable
$script:Timetable = $null
function ConvertTo-Clock([string]$Text) { if ("$Text".Trim() -match '^([01]?\d|2[0-4])[:.]([0-5]\d)$') { $m = [int]$Matches[1] * 60 + [int]$Matches[2]; if ($m -le 1440) { return $m % 1440 } }; return $null }
# Only what a timetable can be. Days: 0 = Sunday. Speeds in MB/s, 0 = full speed.
function ConvertTo-Timetable($t) {
    $rows = @(foreach ($r in @($t.rows)) {
            if (-not $r) { continue }
            $from = ConvertTo-Clock "$($r.from)"; $to = ConvertTo-Clock "$($r.to)"; $days = @($r.days | ForEach-Object { $_ -as [int] } | Where-Object { $_ -in 0..6 } | Sort-Object -Unique)
            if ($null -eq $from -or $null -eq $to) { throw 'Type times like 23:00.' }
            if (-not $days.Count) { throw 'Every period needs at least one day.' }
            $speed = $r.limit -as [double]; if ($null -eq $speed -or $speed -lt 0 -or $speed -gt 1000) { throw 'A speed is a number from 0 to 1000 MB/s.' }
            [pscustomobject]@{ days = $days; from = '{0:00}:{1:00}' -f [math]::Floor($from / 60), ($from % 60); to = '{0:00}:{1:00}' -f [math]::Floor($to / 60), ($to % 60); limit = $speed }
        })
    if ($rows.Count -gt 20) { throw 'Twenty periods is the most.' }
    if ($t.on -and -not $rows.Count) { throw 'Add a period first.' }
    $speed = $t.outsideLimit -as [double]; if ($null -eq $speed -or $speed -lt 0.1 -or $speed -gt 1000) { $speed = 1.0 }
    [pscustomobject]@{ on = [bool]$t.on; outside = $(if ("$($t.outside)" -eq 'slow') { 'slow' } else { 'pause' }); outsideLimit = $speed; rows = $rows }
}
function Get-Timetable { if ($script:Timetable) { $script:Timetable } else { [pscustomobject]@{ on = $false; outside = 'pause'; outsideLimit = 1.0; rows = @() } } }
function Get-TimeState([datetime]$At) {
    $t = Get-Timetable
    if (-not $t.on) { return @{ Allow = $true; Limit = 0.0 } }
    $m = $At.Hour * 60 + $At.Minute; $day = [int]$At.DayOfWeek; $before = ($day + 6) % 7; $best = $null
    foreach ($r in $t.rows) {
        $from = ConvertTo-Clock $r.from; $to = ConvertTo-Clock $r.to
        $in = if ($from -lt $to) { $r.days -contains $day -and $m -ge $from -and $m -lt $to } else { ($r.days -contains $day -and $m -ge $from) -or ($r.days -contains $before -and $m -lt $to) }    # past midnight
        if ($in -and ($null -eq $best -or ($best -ne 0 -and ($r.limit -eq 0 -or $r.limit -gt $best)))) { $best = [double]$r.limit }
    }
    if ($null -ne $best) { return @{ Allow = $true; Limit = $best } }
    if ($t.outside -eq 'slow') { @{ Allow = $true; Limit = [double]$t.outsideLimit } } else { @{ Allow = $false; Limit = 0.0 } }
}
# When the timetable does something else than now. $null = never.
function Get-NextChange([datetime]$At) {
    $now = Get-TimeState $At
    $points = foreach ($d in -1..8) { foreach ($r in (Get-Timetable).rows) { foreach ($c in $r.from, $r.to) { $At.Date.AddDays($d).AddMinutes((ConvertTo-Clock $c)) } } }
    foreach ($p in @($points | Where-Object { $_ -gt $At } | Sort-Object -Unique)) { $s = Get-TimeState $p; if ($s.Allow -ne $now.Allow -or $s.Limit -ne $now.Limit) { return $p } }
    $null
}

# ---- brought together, about once a second
$script:NetAt = [DateTime]::MinValue; $script:NetAllow = $true; $script:NetLimit = 0.0; $script:EndAt = $null; $script:Anyway = $null; $script:NextChange = $null
function Test-GateWanted { $t = Get-Timetable; [bool]($script:LimitMBps -gt 0 -or (Get-Opt 'netCalm') -or ($t.on -and ($t.outside -eq 'slow' -or @($t.rows | Where-Object { $_.limit -gt 0 }).Count))) }
function Update-Net([switch]$Now) {
    if (-not $Now -and ([DateTime]::UtcNow - $script:NetAt).TotalMilliseconds -lt 900) { return $false }
    $script:NetAt = [DateTime]::UtcNow
    $clock = Get-Date; $changed = $false
    if ($script:EndAt -and $clock -ge $script:EndAt) { $script:EndAt = $null; Invoke-QueueAction 'pauseall'; $script:Shared.Log.Enqueue('Stopped at the time you set. Press Start all to go on.'); $changed = $true }
    if ($script:Anyway -and $clock -ge $script:Anyway) { $script:Anyway = $null }
    $state = if ($script:Anyway) { @{ Allow = $true; Limit = 0.0 } } else { Get-TimeState $clock }
    $script:NextChange = if ((Get-Timetable).on) { Get-NextChange $clock } else { $null }
    if ($script:NetAllow -ne $state.Allow) { $changed = $true; $script:NetAllow = $state.Allow; if ($script:Items.Count) { $script:Shared.Log.Enqueue($(if ($state.Allow) { 'The timetable lets downloads run again.' } else { "The timetable puts downloads on hold$(if ($script:NextChange) { " until $($script:NextChange.ToString('ddd HH:mm'))" })." })) } }
    $script:NetLimit = if ($state.Limit -le 0) { $script:LimitMBps } elseif ($script:LimitMBps -le 0) { $state.Limit } else { [math]::Min($state.Limit, $script:LimitMBps) }
    $wanted = Test-GateWanted
    if ($wanted -and (Start-Gate)) {
        [AiModelDownloader.Gate]::Limit = [long]($script:NetLimit * 1e6)
        [AiModelDownloader.Gate]::SetCalm([bool](Get-Opt 'netCalm'), (Get-Opt 'netWatch'), [double](Get-Opt 'netMs'), [long]([double](Get-Opt 'netFloor') * 1e6), [long]([double](Get-Opt 'netOthers') * 1e6))
    }
    elseif ('AiModelDownloader.Gate' -as [type]) { [AiModelDownloader.Gate]::Limit = 0; [AiModelDownloader.Gate]::SetCalm($false, 'both', 40, 1000000, 0) }
    foreach ($n in @($script:Slots.Keys)) {
        $s = $script:Slots[$n].Shared
        if ($s.Pause -or (Get-Finishing $s)) { continue }
        # On hold by the timetable, or started before there was a limit: it stops for a moment and goes on from where it was.
        if (-not $script:NetAllow -or ($wanted -and -not $s.Gate -and -not $script:GateFailed)) { $s.Pause = $true; $changed = $true }
    }
    $changed
}
# What to tell about it, in short sentences
function Get-NetLines {
    $out = [System.Collections.Generic.List[string]]::new()
    $next = if ($script:NextChange) { $script:NextChange.ToString('ddd HH:mm') } else { '' }
    if ($script:StartAt) { $out.Add("Starts $($script:StartAt.ToString('ddd d MMM HH:mm')).") }
    if ($script:EndAt) { $out.Add("Stops $($script:EndAt.ToString('ddd d MMM HH:mm')).") }
    if ($script:Anyway) { $out.Add("Downloading outside the timetable until $($script:Anyway.ToString('ddd HH:mm')).") }
    elseif (-not $script:NetAllow) { $out.Add("On hold by the timetable$(if ($next) { " until $next" }).") }
    elseif ((Get-Timetable).on -and $next) { $out.Add("Timetable: this lasts until $next.") }
    if ($script:NetAllow -and $script:NetLimit -gt 0) { $out.Add("At most $($script:NetLimit.ToString('0.##', [cultureinfo]::InvariantCulture)) MB/s together.") }
    if ((Get-Opt 'netCalm') -and 'AiModelDownloader.Gate' -as [type]) {
        $g = [AiModelDownloader.Gate]
        if ($g::Deaf) { $out.Add('The network watch gets no answer, so it cannot tell when the network is busy.') }
        elseif ($g::Calm -gt 0) { $out.Add("Slowed to $(Format-Size $g::Calm)/s$(if ($g::Why) { ": $($g::Why)" } else { '' }).") }
    }
    $out.ToArray()
}
function Get-WatchText {
    if (-not (Get-Opt 'netCalm')) { return 'The network watch is off.' }
    if (-not ('AiModelDownloader.Gate' -as [type])) { return 'Starting...' }
    $g = [AiModelDownloader.Gate]; $p = @()
    if ($g::Deaf) { return 'No answer from what is being watched. Choose something else to watch.' }
    if ($g::Ms[0] -ge 0) { $p += "Router $([int]$g::Ms[0]) ms (normally $([math]::Ceiling($g::Normal[0])))" }
    if ($g::Ms[1] -ge 0) { $p += "internet $([int]$g::Ms[1]) ms (normally $([math]::Ceiling($g::Normal[1])))" }
    if (-not $p.Count) { return 'Measuring...' }
    "$($p -join ', '). $(if ($g::Calm -gt 0) { "Slowed to $(Format-Size $g::Calm)/s." } else { 'All calm.' })"
}
# A moment you typed: 23:30, or with a date in front
function ConvertTo-Moment([string]$Text) {
    $t = "$Text".Trim() -replace 'T', ' '
    foreach ($f in 'yyyy-MM-dd HH:mm', 'yyyy-MM-dd H:mm', 'yyyy-MM-dd HH:mm:ss') { $d = [datetime]::MinValue; if ([datetime]::TryParseExact($t, $f, [cultureinfo]::InvariantCulture, 'None', [ref]$d)) { return $d } }
    ConvertTo-StartTime $t
}
function Set-Moment([string]$Which, [string]$Text) {
    $when = $null
    if ("$Text".Trim()) {
        $when = ConvertTo-Moment $Text
        if (-not $when) { throw 'That is not a time. Try 23:30, or 2026-12-31 23:30.' }
        if ($when -le (Get-Date)) { throw 'That moment is over already.' }
    }
    if ($Which -eq 'start') { $script:StartAt = $when } else { $script:EndAt = $when }
    if ($script:StartAt -and $script:EndAt -and $script:EndAt -le $script:StartAt) { if ($Which -eq 'start') { $script:StartAt = $null } else { $script:EndAt = $null }; throw 'The stop has to come after the start.' }
    if ($Which -eq 'start' -and $when) { $script:Going = [bool]$script:Items.Count; foreach ($s in $script:Slots.Values) { if (-not (Get-Finishing $s.Shared)) { $s.Shared.Pause = $true } } }    # everything waits for it, also what is running
    Save-Queue
    if (-not $when) { return "The $Which time is cleared." }
    "$(if ($Which -eq 'start') { 'Everything starts' } else { 'Everything stops' }) $($when.ToString('ddd d MMM HH:mm')). Keep the app open."
}
function Set-Timetable($t) { $script:Timetable = ConvertTo-Timetable $t; $script:Anyway = $null; Save-Config; $null = Update-Net -Now; 'Timetable saved.' }
function Set-Anyway([bool]$On) { if (-not $On) { $script:Anyway = $null } else { $n = Get-NextChange (Get-Date); $script:Anyway = if ($n) { $n } else { (Get-Date).AddDays(1) }; if ($script:Items.Count) { $script:Going = $true } }; $null = Update-Net -Now; $(if ($On) { "Downloading now, until $($script:Anyway.ToString('ddd HH:mm'))." } else { 'Back to the timetable.' }) }
function Set-Limit($Value) {
    $v = 0.0
    if ("$Value".Trim() -and (-not [double]::TryParse("$Value".Trim().Replace(',', '.'), [Globalization.NumberStyles]::Float, [cultureinfo]::InvariantCulture, [ref]$v) -or $v -lt 0 -or $v -gt 1000 -or ($v -gt 0 -and $v -lt 0.1))) { throw 'Type a speed from 0.1 to 1000 MB/s, or 0 for no limit.' }
    $script:LimitMBps = $v; Save-Config; $null = Update-Net -Now
    $(if ($v) { "At most $($v.ToString([cultureinfo]::InvariantCulture)) MB/s for all downloads together, from now on." } else { 'No speed limit.' })
}
# Finds out what holds the downloads back: a setting, the drive, the source, the line, or the engine.
function Measure-Source([string]$Url, [int]$Seconds) {
    $client = [System.Net.Http.HttpClient]::new(); $client.Timeout = [TimeSpan]::FromSeconds(30)
    try {
        $answer = $client.GetAsync($Url, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
        if (-not $answer.IsSuccessStatusCode) { return -1.0 }
        $s = $answer.Content.ReadAsStream(); $buffer = [byte[]]::new(1048576); $sum = 0L; $w = [System.Diagnostics.Stopwatch]::StartNew()
        while ($w.Elapsed.TotalSeconds -lt $Seconds -and -not (Test-Pause)) { $go = $s.ReadAsync($buffer, 0, $buffer.Length); if (-not $go.Wait([int](1000 * $Seconds))) { break }; if ($go.Result -lt 1) { break }; $sum += $go.Result }
        return $sum / [math]::Max(0.5, $w.Elapsed.TotalSeconds)
    }
    catch { return -1.0 }
    finally { $client.Dispose() }
}
function Measure-Drive([string]$Folder, [int]$MB = 256) {
    $file = Join-Path $Folder "_speed-$([guid]::NewGuid().ToString('N')).tmp"
    try {
        $buffer = [byte[]]::new(8MB); [Random]::new(1).NextBytes($buffer); $w = [System.Diagnostics.Stopwatch]::StartNew(); $sum = 0L
        $fs = [IO.FileStream]::new($file, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None, 4096, [IO.FileOptions]::WriteThrough)
        try { while ($sum -lt $MB * 1MB -and $w.Elapsed.TotalSeconds -lt 20) { $fs.Write($buffer, 0, $buffer.Length); $sum += $buffer.Length } } finally { $fs.Dispose() }
        return $sum / [math]::Max(0.01, $w.Elapsed.TotalSeconds)
    }
    catch { return -1.0 }
    finally { if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) } }
}
# Speeds in bytes a second, -1 = could not be measured
function Get-SlowVerdict($m) {
    $size = { param($n) if ($n -lt 0) { 'not measured' } else { "$(Format-Size ([long]$n))/s" } }
    $line = [math]::Max($m.Source, $m.Other)
    if ($m.Held) { return "Downloads are on hold: $($m.Settings)" }
    if ($m.Capped -and $m.Cap -gt 0 -and ($line -lt 0 -or $m.Cap -lt 0.8 * $line)) { return "A setting holds it back: $($m.Settings) Change it in Options, Speed or Schedule." }
    if ($m.Drive -ge 0 -and $m.Drive -lt 1.2 * $line) { return "The drive is the slowest part: it writes $(& $size $m.Drive), and the line can bring $(& $size $line).$(if ($m.Busy) { " It is busy with $($m.Busy) as well." })" }
    if ($line -lt 0) { return 'Neither Hugging Face nor GitHub could be reached. Check the internet connection, or the proxy if you use one.' }
    if ($m.Source -lt 1e6 -and $m.Other -gt 3 * [math]::Max(1, $m.Source)) { return "Hugging Face is slow at the moment ($(& $size $m.Source)), while GitHub gives $(& $size $m.Other). This usually passes; nothing is wrong on your side." }
    if ($line -lt 2e6) { return "The internet connection is slow at the moment: $(& $size $line) from the best of two sources. Something else may be using it, or it is a slow spell; test again in a few minutes." }
    if ($m.Running -and $m.Rate -lt 0.35 * $m.Source) { return "The line, the source and the drive are all faster than the download ($(& $size $m.Rate)). Pause and continue it for new connections, or choose another engine in Options, Downloads$(if ($m.Busy) { '. ' + "The drive is also busy with $($m.Busy)" })." }
    "Nothing holds it back right now. About $(& $size ([math]::Min($line, $(if ($m.Drive -ge 0) { $m.Drive } else { $line })))) should be possible."
}
function Test-WhySlow($Now) {
    Write-Host 'Looking for what holds the downloads back. This takes about 20 seconds.'
    $m = @{} + $Now
    Write-Status 'Measuring Hugging Face...'; $f = @(Get-HfPlan $SpeedTestModel | Sort-Object size -Descending)[0]; $m.Source = Measure-Source $f.url 6
    Write-Status 'Measuring GitHub...'; $m.Other = Measure-Source 'https://github.com/PowerShell/PowerShell/releases/download/v7.4.6/powershell-7.4.6-linux-x64.tar.gz' 5
    Write-Status 'Measuring the drive...'; $m.Drive = Measure-Drive $m.Folder
    $size = { param($n) if ($n -lt 0) { 'not measured' } else { "$(Format-Size ([long]$n))/s" } }
    $out = @((Get-SlowVerdict $m), "Hugging Face, one connection: $(& $size $m.Source)", "GitHub, one connection: $(& $size $m.Other)", "Writing to $($m.Folder): $(& $size $m.Drive)",
        $(if ($m.Running) { "Downloading now: $($m.Running) at $(& $size $m.Rate)" } else { 'Nothing was downloading during this test.' }), $(if ($m.Busy) { "On the same PC at the same time: $($m.Busy)" }), $(if ($m.Settings) { "Settings: $($m.Settings)" } else { 'No limit, timetable or network watch was active.' }), $(if ($m.Watch) { "Network watch: $($m.Watch)" }) | Where-Object { $_ })
    foreach ($l in $out) { Write-Host $l }
    try { [IO.File]::WriteAllLines((Join-Path (Split-Path -Parent $ScriptFile) 'Speed report.txt'), @("Speed report, $(Get-Date -Format 'yyyy-MM-dd HH:mm')") + $out) } catch { Write-Verbose 'Report not saved.' }
    , $out
}
# What the main program knows, handed to the test above
function Get-SlowFacts {
    $view = @(Get-QueueView); $run = @($view | Where-Object { $_.State -eq 'active' }); $fin = @($view | Where-Object { $_.State -in 'finishing', 'packing' })
    $cap = if ('AiModelDownloader.Gate' -as [type]) { [double][AiModelDownloader.Gate]::Allowed } else { 0.0 }
    @{ Folder = $(if ($script:Temp -and [IO.Directory]::Exists($script:Temp)) { $script:Temp } else { $script:Root }); Rate = [double]($run | Measure-Object Rate -Sum).Sum; Running = ($run.Name -join ', '); Busy = (@($fin | ForEach-Object { "$($_.Name) ($("$($_.Note)".ToLower()))" }) -join ', ')
        Held = (-not $script:NetAllow -or [bool]$script:StartAt); Cap = $cap; Capped = $cap -gt 0; Settings = (@(Get-NetLines) -join ' '); Watch = $(if (Get-Opt 'netCalm') { Get-WatchText } else { '' }) }
}
$script:SlowReport = @()

# ---- slow downloads make room. What they have is kept, and they get their turn again after the others.
$script:SlowRow = 0; $script:SlowRest = [DateTime]::MinValue; $script:SlowSeen = [DateTime]::MinValue
function Update-Slow([switch]$Now) {
    if (-not (Get-Opt 'slowMove') -or -not $script:Going) { return $false }
    $clock = [DateTime]::UtcNow
    if (-not $Now -and ($clock - $script:SlowSeen).TotalMilliseconds -lt 900) { return $false }
    $script:SlowSeen = $clock
    $under = [double](Get-Opt 'slowUnder') * 1e6; $wait = [math]::Max(15, [double](Get-Opt 'slowWait'))
    $running = @(foreach ($n in @($script:Slots.Keys)) { $s = $script:Slots[$n]; if (-not $s.Shared.Pause) { @{ Name = $n; Slot = $s; Done = [bool](Get-Finishing $s.Shared) } } })
    # While a finished file is checked or joined, the drive is shared; and a limit you set yourself makes everything slow.
    $cap = if ('AiModelDownloader.Gate' -as [type]) { [double][AiModelDownloader.Gate]::Allowed } else { 0.0 }
    $active = @($running | Where-Object { -not $_.Done })
    $excused = @($running | Where-Object { $_.Done }).Count -or $clock -lt $script:SlowRest -or ($cap -gt 0 -and $cap / [math]::Max(1, $active.Count) -lt $under * 1.25)
    $changed = $false
    foreach ($r in $active) {
        $s = $r.Slot; $h = $s.Shared
        $rate = if (($clock - $h.Tick).TotalSeconds -lt 6) { [double]$h.Rate } else { 0.0 }
        if ($excused -or $h.Ask -or $h.Moving -or $h.Total -le 0 -or $h.Total - $h.Done -lt 50MB) { $s.SlowSince = $null; continue }
        if ($rate -ge $under) { $s.SlowSince = $null; $s.FastFor = [int]$s.FastFor + 1; if ($s.FastFor -ge 10) { $script:SlowRow = 0 }; continue }
        $s.FastFor = 0
        if (-not $s.SlowSince) { $s.SlowSince = $clock; continue }
        if (($clock - $s.SlowSince).TotalSeconds -lt $wait) { continue }
        $item = Get-QueueItem $r.Name
        $next = $script:Items | Where-Object { $_.State -eq 'waiting' -and -not $script:Slots.ContainsKey($_.Name) -and -not ($_.SlowAt -and ($clock - $_.SlowAt).TotalMinutes -lt 60) } | Select-Object -First 1
        if (-not $item -or -not $next) { $s.SlowSince = $null; continue }    # nothing better to do
        $script:SlowRow++
        if ($script:SlowRow -gt 3) {
            $script:SlowRow = 0; $script:SlowRest = $clock.AddMinutes(30); $s.SlowSince = $null
            $script:Shared.Log.Enqueue('Three downloads in a row were slow, so it is the internet connection or the drive, not the model. It stays with this one, and looks again in 30 minutes. Find out why it is slow, in Options, tells more.')
            return $changed
        }
        $item | Add-Member -NotePropertyName SlowAt -NotePropertyValue $clock -Force; $item | Add-Member -NotePropertyName SlowRate -NotePropertyValue ([long]$rate) -Force
        $null = $script:Items.Remove($item); $script:Items.Add($item)
        $h.Pause = $true; $changed = $true
        $script:Shared.Log.Enqueue("$($r.Name) came in at only $(Format-Size ([long]$rate))/s, so it moves to the bottom of the queue. What it has is kept. Next: $($next.Name).")
    }
    $changed
}
function Get-OptionsView {
    [ordered]@{ timetable = Get-Timetable; startAt = $(if ($script:StartAt) { $script:StartAt.ToString('yyyy-MM-ddTHH:mm') } else { '' }); endAt = $(if ($script:EndAt) { $script:EndAt.ToString('yyyy-MM-ddTHH:mm') } else { '' }); ask = $script:AskFolders
        sections = @($PanelSpec | ForEach-Object { @{ id = $_.id; items = @($_.items | ForEach-Object { @{ k = $_.k; t = $_.t; label = $_.label; value = (Get-Opt $_.k); of = $(if ($_.of) { , @($_.of.GetEnumerator() | ForEach-Object { , @("$($_.Key)", "$($_.Value)") }) } else { $null }) } }) } }) }
}
# ------------------------------------------------------------ looking ahead: which files an item has, and how fast it would come in ------------------------------------------------------------
# One worker of its own does both. A file list is asked for when you open an item; a speed test when you press the button.
# The speed test fetches a few megabytes of the largest file, measures, and throws them away.

$PeekPath = Join-Path $HOME '.ai-model-downloader-peek.json'
$PeekMost = 3000    # files kept per item
$script:Peek = $null
$script:Peeker = $null
$script:PeekUrgent = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()    # file lists somebody is waiting for
$script:PeekTodo = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()      # speed tests
$script:PeekAsked = [System.Collections.Generic.HashSet[string]]::new()
$script:PeekDrive = 0.0
$script:PeekAll = 0; $script:PeekDone = 0
$script:SizeDown = $false

function Import-Peek {
    $script:Peek = @{}
    if (-not [IO.File]::Exists($PeekPath)) { return }
    try {
        $all = [IO.File]::ReadAllText($PeekPath) | ConvertFrom-Json -AsHashtable
        $script:PeekDrive = [double]$all.drive
        foreach ($n in @($all.items.Keys)) { $i = $all.items[$n]; $script:Peek["$n"] = @{ At = "$($i.At)"; Files = @($i.Files); Count = [int]$i.Count; Total = [long]$i.Total; Rate = [double]$i.Rate; Busy = [bool]$i.Busy; Error = '' } }
    }
    catch { $script:Peek = @{}; Write-Verbose 'The saved file lists were not readable.' }
}
function Get-Peek([string]$Name) { if ($null -eq $script:Peek) { Import-Peek }; $script:Peek[$Name] }
function Save-Peek {
    if ($null -eq $script:Peek) { return }
    $keep = @{}; foreach ($i in $script:Items) { $p = $script:Peek[$i.Name]; if ($p -and -not $p.Error) { $keep[$i.Name] = $p } }    # what left the queue is dropped
    try { Write-Safely $PeekPath (@{ drive = $script:PeekDrive; items = $keep } | ConvertTo-Json -Depth 6 -Compress) } catch { Write-Verbose 'The file lists were not saved.' }
}

# Bytes a second over one connection, without the slow first moment. -1 = could not be measured. At most 16 MB or 4 seconds.
function Measure-Burst([string]$Url, [bool]$Auth) {
    $client = [System.Net.Http.HttpClient]::new(); $client.Timeout = [TimeSpan]::FromSeconds(20)
    try {
        $ask = [System.Net.Http.HttpRequestMessage]::new('Get', $Url)
        if ($Auth) { $null = $ask.Headers.TryAddWithoutValidation('Authorization', "Bearer $($script:Token)") }
        $answer = $client.SendAsync($ask, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
        if (-not $answer.IsSuccessStatusCode) { return -1.0 }
        $s = $answer.Content.ReadAsStream(); $buffer = [byte[]]::new(262144); $sum = 0L; $w = [System.Diagnostics.Stopwatch]::StartNew(); $from = 0L; $since = 0.0
        while ($w.Elapsed.TotalSeconds -lt 4 -and $sum -lt 16MB -and -not (Test-Pause)) {
            $go = $s.ReadAsync($buffer, 0, $buffer.Length); if (-not $go.Wait(4000)) { break }; if ($go.Result -lt 1) { break }; $sum += $go.Result
            if (-not $since -and ($sum -ge 3MB -or $w.Elapsed.TotalSeconds -ge 0.8)) { $from = $sum; $since = $w.Elapsed.TotalSeconds }
        }
        $end = $w.Elapsed.TotalSeconds
        if ($since -and $end - $since -ge 0.15 -and $sum - $from -ge 200KB) { return ($sum - $from) / ($end - $since) }
        return $sum / [math]::Max(0.2, $end)
    }
    catch { return -1.0 }
    finally { $client.Dispose() }
}

# Runs in the worker until nothing is asked for any more
function Invoke-Peek($Shared) {
    $x = $Shared.Extra
    if ($x.Drive) { $x.Out.Enqueue(@{ Drive = (Measure-Drive $x.Drive 128) }) }
    while (-not $Shared.Closing) {
        $job = $null; $speed = $false
        if (-not $x.Urgent.TryDequeue([ref]$job)) { if ($Shared.Pause -or -not $x.Todo.TryDequeue([ref]$job)) { break }; $speed = $true }
        $m = $job.Model; $r = @{ Name = "$($m.Name)"; Files = @(); Count = 0; Total = 0L; Rate = 0.0; Error = ''; Speed = $speed }
        $Shared.Status = $r.Name
        try {
            if ("$($m.Source)" -like 'osx:*') { throw 'You choose the books when it starts, so the files are not known before that.' }
            $plan = @(Get-Plan $m | Where-Object { $_ -and $_.path } | Sort-Object path)
            if (-not $plan.Count) { throw 'The source shows no files for this one.' }
            $r.Count = $plan.Count; $r.Total = [long]($plan | Measure-Object size -Sum).Sum
            $r.Files = @($plan | Select-Object -First $x.Most | ForEach-Object { @{ p = "$($_.path)"; s = [long]$_.size } })
            if ($speed -and -not $Shared.Pause) {
                $big = @($plan | Sort-Object { [long]$_.size } -Descending)[0]
                $direct = Resolve-DirectUrl $big.url
                $r.Rate = if ($direct) { Measure-Burst $direct.Url ([bool]$direct.Auth) } else { -1.0 }
            }
        }
        catch { $r.Error = "$($_.Exception.Message)"; if ($speed) { $r.Rate = -1.0 } }
        $x.Out.Enqueue($r)
    }
}

function Start-Peeker {
    if ($script:Peeker -or $script:Leaving -or ($script:PeekUrgent.IsEmpty -and $script:PeekTodo.IsEmpty)) { return }
    $shared = New-Shared
    $shared.Log = $script:Shared.Log; $shared.Token = $script:Shared.Token; $shared.NoAsk = $true
    # The drive is only measured while nothing is written to it.
    $drive = if (-not $script:PeekTodo.IsEmpty -and -not $script:Slots.Count) { if ($script:Temp -and [IO.Directory]::Exists($script:Temp)) { $script:Temp } elseif ([IO.Directory]::Exists($script:Root)) { $script:Root } }
    $shared.Extra = @{ Urgent = $script:PeekUrgent; Todo = $script:PeekTodo; Out = [System.Collections.Concurrent.ConcurrentQueue[object]]::new(); Drive = "$drive"; Most = $PeekMost }
    $script:Peeker = New-Worker $shared 'peek' @()
}

# Collects what the worker found. Called several times a second.
function Update-Peek {
    if (-not $script:Peeker) { Start-Peeker; return }
    $over = $script:Peeker.Handle.IsCompleted; $r = $null
    while ($script:Peeker.Shared.Extra.Out.TryDequeue([ref]$r)) {
        if ($r.ContainsKey('Drive')) { $script:PeekDrive = [double]$r.Drive; continue }
        $old = Get-Peek $r.Name; $null = $script:PeekAsked.Remove($r.Name)
        if ($r.Speed) { $script:PeekDone++ }
        $new = @{ At = $(if ($old) { $old.At } else { '' }); Files = $r.Files; Count = $r.Count; Total = $r.Total; Rate = $(if ($old) { $old.Rate } else { 0.0 }); Busy = $(if ($old) { $old.Busy } else { $false }); Error = $r.Error }
        if ($r.Speed) { $new.Rate = $r.Rate; $new.At = (Get-Date).ToString('ddd HH:mm'); $new.Busy = [bool]$script:Slots.Count }
        if ($r.Error -and $old -and $old.Count) { $new.Files = $old.Files; $new.Count = $old.Count; $new.Total = $old.Total }
        $script:Peek[$r.Name] = $new
    }
    if (-not $over) { return }
    Close-Worker $script:Peeker
    $stopped = $script:Peeker.Shared.Pause
    if ($script:Peeker.Shared.Token) { $script:Shared.Token = $script:Peeker.Shared.Token }
    $script:Peeker = $null
    if ($stopped) { $script:PeekTodo.Clear() }
    if ($script:PeekTodo.IsEmpty -and $script:PeekAll) {
        $known = @($script:Items | ForEach-Object { $p = $script:Peek[$_.Name]; if ($p -and $p.Rate -gt 0) { $p.Rate } } | Sort-Object)
        if ($known.Count) { $script:Shared.Log.Enqueue("Speed test $(if ($stopped) { 'stopped' } else { 'finished' }): $($script:PeekDone) of $($script:PeekAll) tested. Slowest $(Format-Size ([long]$known[0]))/s, fastest $(Format-Size ([long]$known[-1]))/s.") }
        elseif (-not $stopped) { $script:Shared.Log.Enqueue('WARNING: No speed could be measured. Check the internet connection.') }
        $script:PeekAll = 0; $script:PeekDone = 0
    }
    Save-Peek
    Start-Peeker
}

# Speed test for everything that waits, in the order of the queue; pressed again it stops
function Switch-Estimate {
    if ($script:PeekAll) { $script:PeekTodo.Clear(); if ($script:Peeker) { $script:Peeker.Shared.Pause = $true } else { $script:PeekAll = 0 }; return 'Stopping the speed test.' }
    if (-not (Test-ProxyReady)) { throw 'The proxy needs its user name and password first.' }
    $list = @($script:Items | Where-Object { -not $script:Slots.ContainsKey($_.Name) -and $_.Model })
    if (-not $list.Count) { throw 'Nothing is waiting in the queue.' }
    foreach ($i in $list) { $script:PeekTodo.Enqueue(@{ Model = $i.Model }) }
    $script:PeekAll = $list.Count; $script:PeekDone = 0
    Start-Peeker
    "Testing $($list.Count) downloads, a few seconds each.$(if ($script:Slots.Count) { ' Something is downloading, so the estimates will come out lower.' })"
}

# What the estimate comes to: the slowest of source, drive and your own limit. 0 = not known.
function Get-Estimate([string]$Name) {
    $p = Get-Peek $Name
    if (-not $p -or $p.Rate -le 0) { return @{ Rate = 0.0; Why = $(if ($p -and $p.Rate -lt 0) { 'could not be tested' } else { '' }) } }
    $rate = $p.Rate; $why = "tested $($p.At)$(if ($p.Busy) { ' while others were downloading' })"
    if ($script:PeekDrive -gt 0 -and $script:PeekDrive -lt $rate) { $rate = $script:PeekDrive; $why = 'as fast as your drive writes' }
    $limit = [double]$script:LimitMBps * 1e6
    if ($limit -gt 0 -and $limit -lt $rate) { $rate = $limit; $why = 'your speed limit' }
    @{ Rate = $rate; Why = $why }
}

function Get-PeekView($View) {
    $wait = @($View | Where-Object { $_.State -in 'next', 'waiting', 'paused', 'failed' }); $known = @($wait | Where-Object { $_.Est -gt 0 })
    $sum = 0.0; foreach ($v in $known) { $sum += [math]::Max(0.0, [double]($v.Total - $v.Done)) / $v.Est }
    @{ all = $script:PeekAll; done = $script:PeekDone; known = $known.Count; waiting = $wait.Count; seconds = $sum; sizeDown = [bool]$script:SizeDown }
}
function Get-PeekText($P) {
    if (-not $P.known) { return '' }
    $h = $P.seconds / 3600
    $long = if ($h -ge 48) { "$([math]::Round($h / 24, 1)) days" } elseif ($h -ge 1) { $r = [math]::Round($h, 1); "$r hour$(if ($r -ne 1) { 's' })" } else { "$([math]::Max(1, [math]::Round($h * 60))) minutes" }
    "Estimate: about $long for $(if ($P.known -eq $P.waiting) { 'everything that waits' } else { "$($P.known) of $($P.waiting) that wait" })."
}

# ---- sorting. What is running stays on top; what has no known value goes last.
function Get-ItemSize($Item) {
    $have = $script:HaveInfo[$Item.Name]; if ($have -and $have.Total -gt 0) { return [double]$have.Total }
    $p = Get-Peek $Item.Name; if ($p -and $p.Total -gt 0) { return [double]$p.Total }
    if ("$($Item.GB)" -ne '-') { [double]$Item.GB * 1e9 } else { 0.0 }
}
function Set-QueueOrder([string]$By) {
    if ($By -notin 'size', 'fast') { throw 'Sort by size or fast.' }
    $top = @($script:Items | Where-Object { $script:Slots.ContainsKey($_.Name) }); $rest = @($script:Items | Where-Object { -not $script:Slots.ContainsKey($_.Name) })
    if ($rest.Count -lt 2) { return 'There is nothing to sort.' }
    $down = $script:SizeDown
    $rows = foreach ($i in $rest) { $v = if ($By -eq 'size') { Get-ItemSize $i } else { (Get-Estimate $i.Name).Rate }; [pscustomobject]@{ Item = $i; None = $v -le 0; Value = $(if ($By -eq 'fast' -or $down) { -$v } else { $v }) } }
    if ($By -eq 'fast' -and -not @($rows | Where-Object { -not $_.None }).Count) { throw 'Press Estimate speeds first.' }
    $rows = @($rows | Sort-Object -Stable None, Value)
    $script:Items.Clear(); foreach ($i in $top) { $script:Items.Add($i) }; foreach ($r in $rows) { $script:Items.Add($r.Item) }
    if ($By -eq 'size') { $script:SizeDown = -not $down }
    Save-Queue
    if ($By -eq 'fast') { 'Sorted: fastest first.' } elseif ($down) { 'Sorted: largest first.' } else { 'Sorted: smallest first.' }
}

# ---- the separate files of one item. From its own record once it has started, else from the source.
function Get-ItemFiles([string]$Name) {
    $item = Get-QueueItem $Name
    if (-not $item) { return @{ name = $Name; known = $true; error = 'Not in the queue any more.'; count = 0; files = @() } }
    $slot = $script:Slots[$Name]; $rows = [ordered]@{}; $count = 0
    $have = $script:HaveInfo[$Name]; $man = if ($have -and $have.Folder -and -not $have.Packed) { Read-Manifest $have.Folder }
    if ($man -and @($man.files).Count) {
        $count = @($man.files).Count
        foreach ($f in @($man.files) | Select-Object -First $PeekMost) {
            try { Assert-SafePath "$($f.path)" } catch { continue }
            $part = if ($f.done) { [long]$f.size } else { Get-Length (Join-Path $have.Folder "$($f.path).partial") }
            $rows["$($f.path)"] = @{ name = "$($f.path)"; size = [long]$f.size; have = [long]$part; state = $(if ($f.done) { 'done' } elseif ($part -gt 0) { 'part' } else { 'waiting' }) }
        }
    }
    else { $p = Get-Peek $Name; if ($p) { $count = $p.Count; foreach ($f in $p.Files) { $rows["$($f.p)"] = @{ name = "$($f.p)"; size = [long]$f.s; have = 0L; state = 'waiting' } } } }
    if ($slot) { foreach ($n in @($slot.Shared.Files.Keys)) { $f = $slot.Shared.Files[$n]; if ($f) { $rows["$n"] = @{ name = "$n"; size = [long]$f.Size; have = [long]$f.Have; state = "$($f.State)" } } }; $count = [math]::Max($count, $rows.Count) }
    $error1 = "$((Get-Peek $Name).Error)"
    if (-not $rows.Count -and -not $error1 -and $item.Model -and $script:PeekAsked.Add($Name)) { $script:PeekUrgent.Enqueue(@{ Model = $item.Model }); Start-Peeker }
    @{ name = $Name; known = [bool]($rows.Count -or $error1); error = $(if ($rows.Count) { '' } else { $error1 }); count = $count; files = @($rows.Values) }
}
$PartWords = @{ done = 'finished'; part = 'part downloaded'; active = 'downloading'; checking = 'checking'; joining = 'joining' }
function Get-PartsText($P) {
    if (-not $P.known) { return 'Looking up the files...' }
    if ($P.error) { return "The files could not be looked up: $($P.error)" }
    $lines = foreach ($f in $P.files | Select-Object -First 500) { $w = $PartWords[$f.state]; "$($f.name)   $(Format-Size $f.size)$(if ($w) { ", $w" })$(if ($f.state -in 'part', 'active' -and $f.size -gt 0) { ' {0:N0}%' -f (100 * $f.have / $f.size) })" }
    if ($P.count -gt 500) { $lines = @($lines) + "and $($P.count - 500) more" }
    $lines -join "`n"
}


# ------------------------------------------------------------ order of the queue, and several downloads at a time ------------------------------------------------------------

# What runs or finishes always comes first. Only what waits has an order, so moving never disturbs a running download.
# Puts them before the waiting item $Before, or at the end when that is empty. They keep their own order. Returns how many moved.
function Move-QueueItem([string[]]$Names, [string]$Before) {
    $set = [System.Collections.Generic.HashSet[string]]::new([string[]]@($Names))
    $top = @($script:Items | Where-Object { $script:Slots.ContainsKey($_.Name) }); $rest = @($script:Items | Where-Object { -not $script:Slots.ContainsKey($_.Name) })
    $move = @($rest | Where-Object { $set.Contains($_.Name) }); $keep = @($rest | Where-Object { -not $set.Contains($_.Name) })
    if (-not $move.Count) { return 0 }
    $at = $keep.Count
    if ($Before) {
        $at = -1
        for ($i = 0; $i -lt $keep.Count; $i++) { if ($keep[$i].Name -eq $Before) { $at = $i; break } }
        if ($at -lt 0) { if ($script:Slots.ContainsKey($Before)) { $at = 0 } else { throw 'The queue changed meanwhile. Please move it again.' } }    # that one has just started
    }
    $script:Items.Clear()
    foreach ($i in $top) { $script:Items.Add($i) }
    for ($i = 0; $i -lt $at; $i++) { $script:Items.Add($keep[$i]) }
    foreach ($i in $move) { $script:Items.Add($i) }
    for ($i = $at; $i -lt $keep.Count; $i++) { $script:Items.Add($keep[$i]) }
    $move.Count
}
# One place up or down. Each keeps its distance to the others, and those that are at the edge already stay there.
function Step-QueueItem([string[]]$Names, [int]$By) {
    $set = [System.Collections.Generic.HashSet[string]]::new([string[]]@($Names))
    $top = @($script:Items | Where-Object { $script:Slots.ContainsKey($_.Name) }); $rest = @($script:Items | Where-Object { -not $script:Slots.ContainsKey($_.Name) })
    $n = 0
    $order = if ($By -lt 0) { 0..($rest.Count - 1) } else { ($rest.Count - 1)..0 }
    if ($rest.Count -gt 1) {
        foreach ($i in $order) {
            $j = $i + $By
            if ($j -ge 0 -and $j -lt $rest.Count -and $set.Contains($rest[$i].Name) -and -not $set.Contains($rest[$j].Name)) { $rest[$i], $rest[$j] = $rest[$j], $rest[$i]; $n++ }
        }
    }
    $script:Items.Clear(); foreach ($i in $top + $rest) { $script:Items.Add($i) }
    $n
}
function Move-ToFront([string[]]$Names) {
    $first = @($script:Items | Where-Object { -not $script:Slots.ContainsKey($_.Name) -and $_.Name -notin $Names } | Select-Object -First 1)
    Move-QueueItem $Names $(if ($first.Count) { $first[0].Name } else { '' })
}

# Pause, continue, remove or move everything that is ticked in the download manager. The queue is saved once, at the end.
function Invoke-QueueGroup([string]$Do, [string[]]$Names, [string]$Before) {
    if ($Do -notin 'pause', 'play', 'remove', 'top', 'move', 'up', 'down', 'end') { throw 'That cannot be done with several downloads.' }
    $list = @($Names | Where-Object { $_ -and (Get-QueueItem $_) } | Select-Object -Unique)
    if (-not $list.Count) { throw 'Those are not in the queue any more.' }
    $n = $list.Count
    if ($Do -eq 'top') { $n = Move-ToFront $list } elseif ($Do -eq 'move') { $n = Move-QueueItem $list $Before } elseif ($Do -eq 'end') { $n = Move-QueueItem $list '' } elseif ($Do -in 'up', 'down') { $n = Step-QueueItem $list $(if ($Do -eq 'up') { -1 } else { 1 }) }
    else { foreach ($name in $list) { Invoke-QueueAction $Do $name -Group } }
    Save-Queue
    Set-Reopen $script:Going
    switch ($Do) {
        'pause' { "$n paused." }
        'play' { "$n will continue, in the order of the queue." }
        'remove' { "$n removed from the queue. What was fetched stays on the drive." }
        default { if ($n) { "$n moved." } elseif ($Do -in 'up', 'down') { "That cannot go further $Do." } else { 'Those are running already, so there is nothing to move.' } }
    }
}
# ---- where downloads go
# Unfinished downloads can have a folder of their own. When one is complete it moves to its final folder: the main folder, the
# drive chosen by the rule, or the folder you gave that download in the download manager.
$script:Temp = ''             # '' = unfinished files sit in the final folder
$script:OldTemps = @()        # earlier ones that still hold something unfinished
$script:AskFolders = $true    # ask at every start
$script:FoldersDue = $false
function Read-Dest { '' }     # the background worker has its own version of this

function Get-CleanFolder([string]$Path) {
    $p = $Path.Trim().Trim('"')
    if (-not $p) { return '' }
    if (-not [IO.Path]::IsPathFullyQualified($p)) { throw 'Type the whole folder name, for example D:\AI-Models.' }
    $p = [IO.Path]::GetFullPath($p)
    if ([IO.Path]::GetPathRoot($p) -eq $p) { $p = Join-Path $p 'AI-Models' }    # not loose on the drive itself
    $p = [IO.Path]::TrimEndingDirectorySeparator($p)
    if ($IsWindows) { foreach ($bad in $env:SystemRoot, $env:ProgramFiles, ${env:ProgramFiles(x86)}) { if ($bad -and (Test-Within $p $bad)) { throw 'Windows needs that folder for itself. Choose another one.' } } }
    $p
}
function Test-Within([string]$Path, [string]$Parent) {    # the same folder counts as well
    $s = [IO.Path]::DirectorySeparatorChar
    $how = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    "$([IO.Path]::TrimEndingDirectorySeparator($Path))$s".StartsWith("$([IO.Path]::TrimEndingDirectorySeparator($Parent))$s", $how)
}
function Test-Same([string]$A, [string]$B) { $A -and $B -and (Test-Within $A $B) -and (Test-Within $B $A) }
function Test-Writable([string]$Path) {
    $probe = Join-Path $Path "_test-$([guid]::NewGuid().ToString('N'))"
    try { $null = [IO.Directory]::CreateDirectory($Path); [IO.File]::WriteAllText($probe, 'x'); [IO.File]::Delete($probe) }
    catch { throw "Nothing can be saved in $Path. Is the drive connected? $($_.Exception.Message)" }
}
function Get-Temps { foreach ($t in @($script:Temp) + @($script:OldTemps)) { if ($t -and [IO.Directory]::Exists($t)) { $t } } }
function Test-InTemp([string]$Folder) { foreach ($t in Get-Temps) { if (Test-Same (Split-Path -Parent $Folder) $t) { return $true } }; $false }
function Test-Holds([string]$Path) { if (-not $Path -or -not [IO.Directory]::Exists($Path)) { return $false }; [bool]@(Get-ItemDirs $Path | Select-Object -First 1).Count }
function Find-ModelFolder([string]$Name) {
    foreach ($r in @(Get-Roots) + @(Get-Temps)) { $d = Find-InRoot $r $Name; if ($d) { return $d } }
}
# Where a download is, or where it would start.
function Get-ModelFolder([string]$Name, $GB, [string]$Dest) {
    $found = Find-ModelFolder $Name
    if ($found) { return $found }
    $safe = Get-SafeName $Name
    if ($null -eq $GB) { return (Join-Path $script:Root $safe) }
    if ($script:Temp) {
        try { $null = [IO.Directory]::CreateDirectory($script:Temp); return (Join-Path $script:Temp $safe) }
        catch { Write-Warning "The folder for unfinished downloads is not available ($($script:Temp)), so this one goes straight to its final folder." }
    }
    if ($Dest) { return (Get-Home $Dest $Name) }
    Get-NewHome $Name $GB
}

# Moves a download, finished or not. On the same drive that is instant. Otherwise everything is copied and checked first, and
# the old files go only after that. Returns ok, stopped, full, exists, damaged or failed.
function Move-Tree([string]$From, [string]$To, [string]$Name) {
    if (Test-Same $From $To) { return 'ok' }
    if ([IO.File]::Exists((Join-Path $To $ManifestName))) { Write-Warning "$Name`: there is one already in $To, so it was not moved."; return 'exists' }
    $lock = Lock-Folder $From
    if (-not $lock) { Write-Warning "$Name is busy, so it was not moved."; return 'failed' }
    $lock.Dispose(); [IO.File]::Delete((Join-Path $From '_download.lock'))
    try { Test-Writable (Split-Path -Parent $To) } catch { Write-Warning $_.Exception.Message; return 'failed' }
    if (-not [IO.Directory]::Exists($To) -and [IO.Path]::GetPathRoot($From) -eq [IO.Path]::GetPathRoot($To)) {
        try { [IO.Directory]::Move($From, $To); return 'ok' } catch { Write-Verbose "Not in one step: $($_.Exception.Message)" }
    }
    $man = Read-Manifest $From
    $whole = $man.status -eq 'complete'
    $sums = if ($whole -and -not $man.archive) { Get-KnownSums $From $man } else { @{} }
    $files = @(Get-ChildItem -LiteralPath $From -Recurse -File -Force | Where-Object { $_.Name -ne '_download.lock' -and $_.Name -notlike '*.copying' } | Sort-Object { $_.Name -eq $ManifestName })    # the record goes last
    $need = [long]($files | Measure-Object Length -Sum).Sum
    foreach ($f in $files) { $need -= [math]::Min($f.Length, (Get-Length (Join-Path $To ([IO.Path]::GetRelativePath($From, $f.FullName))))) }
    $free = Get-FreeBytes (Split-Path -Parent $To)
    if ($null -ne $free -and $free -lt $need + 50MB) { Write-Warning "$Name needs $(Format-Size $need) in $(Split-Path -Parent $To), and only $(Format-Size $free) is free. It stays in $From."; return 'full' }
    $i = 0
    foreach ($f in $files) {
        $i++
        $rel = [IO.Path]::GetRelativePath($From, $f.FullName)
        $target = Join-Path $To $rel
        if ([IO.File]::Exists($target) -and (Get-Length $target) -eq $f.Length -and [IO.File]::GetLastWriteTimeUtc($target) -eq $f.LastWriteTimeUtc) { continue }    # from an earlier try
        $sha = Copy-Hashed $f.FullName $target "moving $Name, file $i of $($files.Count):"
        if ($null -eq $sha) { return 'stopped' }
        $known = $sums[($rel -replace '\\', '/')]
        if ($known -and $known -ne $sha) { [IO.File]::Delete("$target.copying"); Write-Warning "$Name`: $rel is damaged, so nothing was moved. Run a health check."; return 'damaged' }
        if ((Get-Opt 'copyCheck') -eq 'read') {
            $back = Get-Sha256 "$target.copying" "reading back $Name, file $i of $($files.Count):"
            if ($null -eq $back) { [IO.File]::Delete("$target.copying"); return 'stopped' }
            if ($back -ne $sha) { [IO.File]::Delete("$target.copying"); Write-Warning "$Name`: $rel came back different from the new drive, so nothing was moved. That drive may be failing."; return 'damaged' }
        }
        [IO.File]::Move("$target.copying", $target, $true)
        [IO.File]::SetLastWriteTimeUtc($target, $f.LastWriteTimeUtc)
    }
    foreach ($f in $files) { if ((Get-Length (Join-Path $To ([IO.Path]::GetRelativePath($From, $f.FullName)))) -ne $f.Length) { Write-Warning "$Name`: $($f.Name) is not complete in the new place, so the old files stay."; return 'failed' } }
    try { Remove-Item -LiteralPath $From -Recurse -Force -ErrorAction Stop } catch { Write-Warning "$Name is in its new place, but the old folder could not be removed: $From" }
    'ok'
}
# After the last file: from the folder for unfinished downloads to the final one. Returns what the queue understands.
function Complete-Place($Model, [string]$Folder) {
    Update-TreeOpt
    if (-not (Test-InTemp $Folder)) {    # it was started before there was a folder tree
        $root = Get-RootOf $Folder; $to = Get-Home $root $Model.Name
        if ((Get-Opt 'treeNew') -and (Test-Same (Split-Path -Parent $Folder) $root) -and -not (Test-OwnFiles $Folder (Read-Manifest $Folder)) -and (Move-Place $Folder $to) -eq 'ok') { Write-Host "Moved to $to" -ForegroundColor Green }
        return 'ok'
    }
    $dest = Read-Dest
    $to = if ($dest) { Get-Home $dest $Model.Name } else { Get-NewHome $Model.Name $Model.GB }
    Publish-Moving $true
    try { $r = Move-Tree $Folder $to $Model.Name } finally { Publish-Moving $false }
    if ($r -eq 'ok') { Write-Host "Moved to $to" -ForegroundColor Green; return 'ok' }
    if ($r -eq 'stopped') { Write-Host 'Moving stopped. It goes on when you continue this download.'; return 'paused' }
    Write-Warning "$($Model.Name) is complete, but still in $Folder. Fix what is said above, or choose another destination in the download manager, then continue it."
    'failed'
}
function Publish-Moving([bool]$On) { }

# A folder chosen for one download. A new one is remembered as an extra drive, so the list finds what is in it.
function Resolve-DownloadRoot([string]$Path) {
    $p = Get-CleanFolder $Path
    if (-not $p) { throw 'Choose a folder.' }
    if (Test-Same $p $script:Root) { return $script:Root }
    foreach ($t in Get-Temps) { if (Test-Same $p $t) { throw 'That is the folder for unfinished downloads. Choose another one.' } }
    foreach ($x in $script:Places) { if (Test-Same $p $x.path) { if ($x.role -eq 'copy') { throw 'That folder is for second copies. Choose another one.' }; return $x.path } }
    Test-Writable $p
    $null = Add-Place $p 'more'
    $p
}
function Set-ItemDest([string]$Name, [string]$Path) {
    if ($script:Packing -and $script:Packing.Name -eq $Name) { throw 'It is being packed. Try again when that is finished.' }
    $item = Get-QueueItem $Name
    $slot = $script:Slots[$Name]
    if ($slot -and $slot.Shared.Moving) { throw 'It is being moved to its final folder right now. Change it when that is finished.' }
    $root = if ($Path) { Resolve-DownloadRoot $Path } else { '' }
    if (-not $item) {
        if (-not $root) { $root = $script:Root }
        $here = Find-ModelFolder $Name
        if (-not $here) { throw 'This download is not on a connected drive.' }
        if (Test-Same (Get-RootOf $here) $root) { return "It is in $root already." }
        if ($script:Job) { throw 'Another task is still running. Wait for it, then try again.' }
        $script:Shared.Extra = @{ Dest = $root }
        Start-AnyJob 'moveto' @($Name)
        return "Moving it to $root."
    }
    $item.Dest = $root
    $here = Find-ModelFolder $Name
    $inPlace = $here -and -not (Test-InTemp $here)
    $target = if ($root) { $root } else { $script:Root }
    $text = "Goes to $target."
    if ($slot) { $slot.Shared.Dest = $root }
    if ($inPlace -and -not (Test-Same (Get-RootOf $here) $target)) {
        $item.Dest = $target
        if ($slot) { $slot.Shared.Pause = $true; $text = "Stopping for a moment to move it to $target. It then goes on from where it was." }
        else { $text = "Goes to $target. What is there already moves along when it continues." }
    }
    Save-Queue
    $text
}
function Move-Download($Model, [string]$Dest) {
    $from = Find-ModelFolder $Model.Name
    if (-not $from) { Write-Host "$($Model.Name) is not on a connected drive."; return }
    $r = Move-Tree $from (Get-Home $Dest $Model.Name) $Model.Name
    if ($r -eq 'ok') { Write-Host "$($Model.Name) is now in $Dest" -ForegroundColor Green } elseif ($r -eq 'stopped') { Write-Host "Stopped. $($Model.Name) stays where it was." }
}

# The question at the start, and the Change folders button
function Set-Folders([string]$Done, [string]$Temp, [bool]$Ask) {
    $d = Get-CleanFolder $Done
    if (-not $d) { throw 'Choose a folder for completed downloads.' }
    $t = Get-CleanFolder $Temp
    if (Test-Same $t $d) { $t = '' }
    if ($t -and (Test-Within $d $t)) { throw 'The folder for completed downloads cannot be inside the one for unfinished downloads.' }
    foreach ($x in $script:Places) {
        if ((Test-Same $d $x.path) -and $x.role -eq 'copy') { throw 'That folder is for second copies. Choose another one for completed downloads.' }
        if ($t -and ((Test-Within $t $x.path) -or (Test-Within $x.path $t))) { throw "The folder for unfinished downloads overlaps with $($x.path). Choose another one." }
        if (-not (Test-Same $d $x.path) -and ((Test-Within $d $x.path) -or (Test-Within $x.path $d))) { throw "That folder overlaps with $($x.path), which is in use already. Choose another one." }
    }
    $old = $script:Root
    $keep = -not (Test-Same $d $old) -and ((Test-Holds $old) -or $script:Slots.Count)
    if ($keep -and ((Test-Within $d $old) -or (Test-Within $old $d))) { throw "Your downloads are in $old. Choose a folder that is not inside it or around it." }
    Test-Writable $d
    if ($t) { Test-Writable $t }
    if (-not (Test-Same $d $old)) {
        $script:Places = @($script:Places | Where-Object { -not (Test-Same $d $_.path) })
        $script:Root = $d; $script:LostRoot = ''
        if ($keep) { $null = Add-Place $old 'more'; $script:Shared.Log.Enqueue("Downloads in $old stay there and stay in the list.") }
    }
    $was = @($script:Temp) + @($script:OldTemps)
    $script:Temp = $t
    $script:OldTemps = @($was | Where-Object { $_ -and -not (Test-Same $_ $t) -and (Test-Holds $_) } | Select-Object -Unique)
    $script:AskFolders = $Ask
    $script:FoldersDue = $false
    Save-Config
    Update-HaveInfo
    "Completed downloads go to $d. $(if ($t) { "Unfinished ones wait in $t." } else { 'Unfinished ones are kept there too.' })"
}
function Get-FolderChoices {
    $drives = @(foreach ($d in [IO.DriveInfo]::GetDrives()) {
            try { if ($d.IsReady -and $d.DriveType -in 'Fixed', 'Removable', 'Network' -and $d.TotalSize -gt 1e9) { [ordered]@{ name = $d.Name; label = "$($d.VolumeLabel)"; free = [long]$d.AvailableFreeSpace; total = [long]$d.TotalSize; done = (Join-Path $d.Name 'AI-Models'); temp = (Join-Path $d.Name 'AI-Models-unfinished') } } } catch { Write-Verbose 'Drive not readable.' }
        })
    [ordered]@{ done = $(if ($script:LostRoot) { $script:LostRoot } else { $script:Root }); temp = $script:Temp; ask = $script:AskFolders; lost = $script:LostRoot; running = $script:Slots.Count; drives = @($drives | Select-Object -First 26) }
}

# ---- the folder tree: Models, Software and Knowledge, each with the sections of the list
# A download sits either directly in a download folder, or two folders deeper: Models\Abliterated\<download>. The app finds it in
# both places, so nothing is lost when organizing stops half way. Organizing only renames folders on the same drive; it never copies.
$TreeTops = [ordered]@{ model = 'Models'; software = 'Software'; knowledge = 'Knowledge' }
$TreeOther = 'Other'
# For what is not in the list (trending, added by link, or dropped from it since): words in its name or use -> section. First match counts.
$TreeWords = [ordered]@{
    'Abliterated'                                = 'abliterat|uncensor|heretic'
    'ControlNets and style add-ons'              = '\bcontrol ?nets?\b|\bloras?\b|\bip adapter'
    'Embeddings and rerankers'                   = 'embed|rerank|sentence similarity|text ranking|feature extraction'
    'OCR, speech, search'                        = 'speech recognition|whisper|parakeet|transcri|\bocr\b|speech to text'
    'Speech and music'                           = 'text to speech|\btts\b|\baudio\b|\bmusic|\bvoice'
    '3D, safety and other'                       = '\b3d\b|time series|forecast|\bguard\b|safety'
    'Images and video'                           = '(text|image|video) to (image|video)|diffusion|\bflux\b|\bsdxl\b|makes (pictures|video)|edits (pictures|video)|picture to video'
    'Vision and video'                           = '\bdepth\b|object detection|segment|image classif|\byolo|parser\b|finds objects'
    'Robotics'                                   = 'robot'
    'Translation and multilingual'               = 'translat'
    'Weather and climate'                        = 'weather|climate'
    'Satellite and mapping'                      = 'satellite|geospatial|earth observation'
    'Biology and chemistry'                      = 'protein|chemi|biolog|genom|molecul'
    'Coding, reverse engineering, game creation' = 'coder\b|\bcod(e|ing)\b|devstral|programming'
    'Math, science and medical'                  = '\bmaths?\b|medical|\bmed\b|scien'
    'Roleplay and creative writing'              = 'role ?play|creative|\bstor(y|ies)\b|writer'
    'Chat, writing, reasoning, code'             = 'text generation|image text to text|any to any|\bchat|instruct|gguf|\bq\d\b|\biq\d|\b\d+(\.\d+)?b\b'
}
function Get-SectionFolder([string]$Section) {
    $s = Get-SafeName ($Section -replace '^(Software|Knowledge):\s*', '')
    if (-not $s) { return $TreeOther }
    $s.Substring(0, 1).ToUpperInvariant() + $s.Substring(1)
}
# Where something belongs: its top folder and its section. $Source is only needed for what is not in the list.
function Get-TreePlace([string]$Name, [string]$Source) {
    $m = Get-ByName $Name
    if (-not $m -and $script:OddModel -and $script:OddModel.Name -eq $Name) { $m = $script:OddModel }
    $kind = if ($m -and $TreeTops.Contains("$($m.Kind)")) { "$($m.Kind)" } else { '' }
    if ($m -and $kind -and "$($m.Category)" -notin '', 'Other', 'Trending now', "$LinkCategory") { return @{ Top = $TreeTops[$kind]; Section = (Get-SectionFolder $m.Category) } }
    if ($m) { $Source = "$($m.Source)" }
    if (-not $kind) { $kind = if ($Source -match '^(gh|web|osx):') { 'software' } elseif ($Source -match '^(data|zim|dir):') { 'knowledge' } else { 'model' } }
    $section = $TreeOther
    if ($kind -eq 'knowledge' -and $Source -like 'data:*') { $section = Get-SectionFolder 'Knowledge: training datasets' }
    elseif ($kind -eq 'model') {
        $text = "$Name $($m.Use) $Source" -replace '[_\-./:]+', ' '
        foreach ($s in $TreeWords.Keys) { if ($text -match $TreeWords[$s]) { $section = Get-SectionFolder $s; break } }
    }
    @{ Top = $TreeTops[$kind]; Section = $section }
}
# The folder of a new download inside one of the download folders
function Get-Home([string]$Root, [string]$Name) {
    $safe = Get-SafeName $Name
    if (-not (Get-Opt 'treeNew')) { return (Join-Path $Root $safe) }
    $p = Get-TreePlace $Name
    Join-Path (Join-Path (Join-Path $Root $p.Top) $p.Section) $safe
}
function Get-SubDirs([string]$Path) { try { [IO.Directory]::GetDirectories($Path) } catch { Write-Verbose "Not readable: $Path" } }
# The section folders of a download folder that exist now
function Get-SectionDirs([string]$Root) {
    foreach ($top in $TreeTops.Values) {
        $t = Join-Path $Root $top
        if (-not [IO.Directory]::Exists($t) -or [IO.File]::Exists((Join-Path $t $ManifestName))) { continue }
        $own = $false; foreach ($x in Get-Temps) { if (Test-Same $t $x) { $own = $true } }    # the folder for unfinished downloads can be called anything
        if (-not $own) { Get-SubDirs $t }
    }
}
# Every folder below $Root that holds a download
function Get-ItemDirs([string]$Root) {
    if (-not $Root -or -not [IO.Directory]::Exists($Root)) { return }
    foreach ($d in Get-SubDirs $Root) { if ([IO.File]::Exists((Join-Path $d $ManifestName))) { $d } }
    foreach ($s in Get-SectionDirs $Root) { foreach ($d in Get-SubDirs $s) { if ([IO.File]::Exists((Join-Path $d $ManifestName))) { $d } } }
}
function Find-InRoot([string]$Root, [string]$Name) {
    if (-not $Root) { return }
    $safe = Get-SafeName $Name
    $d = Join-Path $Root $safe
    if ([IO.File]::Exists((Join-Path $d $ManifestName))) { return $d }
    foreach ($s in Get-SectionDirs $Root) { $d = Join-Path $s $safe; if ([IO.File]::Exists((Join-Path $d $ManifestName))) { return $d } }
}
# The download folder something is in, however deep. Unknown places: the folder around it.
function Get-RootOf([string]$Folder) {
    foreach ($r in @(Get-Temps) + @(Get-Roots)) { if ($r -and -not (Test-Same $Folder $r) -and (Test-Within $Folder $r)) { return $r } }
    Split-Path -Parent $Folder
}

# Files you put into a download folder yourself, such as an unpacked program. Shortcuts may point at them.
function Test-OwnFiles([string]$Folder, $Man) {
    $known = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($f in $Man.files) { $null = $known.Add(("$($f.path)" -split '[\\/]')[0]) }
    foreach ($n in $ManifestName, "$ManifestName.tmp", $AboutName, '_download.lock', "$($Man.archive)", '.hfd', '.cache', 'desktop.ini', 'Thumbs.db', '.DS_Store') { if ($n) { $null = $known.Add($n) } }
    foreach ($e in [IO.Directory]::EnumerateFileSystemEntries($Folder)) {
        $n = [IO.Path]::GetFileName($e)
        if ($known.Contains($n) -or $n -match '^_(repair|sample|packing|speed-|test-)' -or $n -match '\.(old|partial|aria2(__temp)?|damaged|copying)$') { continue }
        return $true
    }
    $false
}
# Only what is complete and in its final place may move. '' = it may, otherwise why not. Every move asks this, in both directions.
function Get-MoveBar([string]$Folder, $Man) {
    foreach ($t in Get-Temps) { if (Test-Within $Folder $t) { return 'temp' } }    # also when that folder is somewhere inside the main one
    if (-not $Man -or $Man.status -ne 'complete' -or [IO.Directory]::Exists((Join-Path $Folder '.hfd'))) { return 'unfinished' }
    foreach ($f in $Man.files) { if ($f.done) { continue }; $p = Join-Path $Folder "$($f.path)"; if ([IO.File]::Exists("$p.partial") -or [IO.File]::Exists("$p.aria2")) { return 'unfinished' } }
    ''
}
# Names that must stay where they are now, because something works with them or is about to
function Get-BusyNames {
    @($script:Items | ForEach-Object { $_.Name }) + @($script:Slots.Keys) + @($script:PackNames) + @(if ($script:Packing) { $script:Packing.Name }) + @(if ($script:Keeper -and $script:Keeper.Name) { $script:Keeper.Name }) | Where-Object { $_ } | Select-Object -Unique
}
$TreeWhy = @{ unfinished = 'not finished yet'; temp = 'in the folder for unfinished downloads'; busy = 'in the download queue'; own = 'you added files of your own'; exists = 'there is a folder with that name already'; long = 'the name would become too long for Windows'; held = 'in use by another program' }
$script:TreeNote = ''; $script:TreeNo = 0    # what the last run said, and how many there were
# What organizing would do. Nothing is changed here.
function Get-TreePlan([string[]]$Busy) {
    $moves = [System.Collections.Generic.List[object]]::new(); $stay = [System.Collections.Generic.List[object]]::new(); $sorted = 0
    foreach ($root in Get-Roots) {
        foreach ($dir in Get-ItemDirs $root) {
            if (-not (Test-Same (Split-Path -Parent $dir) $root)) { $sorted++; continue }
            $man = Read-Manifest $dir
            if (-not $man) { continue }
            $name = "$($man.name)"
            $place = Get-TreePlace $name "$($man.source)"
            $to = Join-Path (Join-Path (Join-Path $root $place.Top) $place.Section) ([IO.Path]::GetFileName($dir))
            $bar = Get-MoveBar $dir $man
            $why = if ($bar) { $bar } elseif ($Busy -contains $name) { 'busy' } elseif ([IO.Directory]::Exists($to) -or [IO.File]::Exists($to)) { 'exists' } else { '' }
            if (-not $why) {
                $most = 0; foreach ($f in $man.files) { $most = [math]::Max($most, "$($f.path)".Length) }
                if ($to.Length + 1 + $most -gt 255 -and $dir.Length + 1 + $most -le 255) { $why = 'long' }
            }
            if ($why) { $stay.Add([pscustomobject]@{ name = $name; why = $why }); continue }
            $moves.Add([pscustomobject]@{ name = $name; root = $root; top = $place.Top; section = $place.Section; from = $dir; to = $to; own = (Test-OwnFiles $dir $man) })
        }
    }
    @{ moves = $moves.ToArray(); stay = $stay.ToArray(); sorted = $sorted }
}
# The same for the page and the window: per download folder the sections with their items
function Get-TreeView {
    $plan = Get-TreePlan @(Get-BusyNames)
    $order = @($TreeTops.Values)
    [ordered]@{
        count = $plan.moves.Count; own = @($plan.moves | Where-Object { $_.own }).Count; sorted = $plan.sorted; on = [bool](Get-Opt 'treeNew')
        roots = @($plan.moves | Group-Object root | ForEach-Object {
                [ordered]@{ path = $_.Name; sections = @($_.Group | Group-Object top, section | Sort-Object { $order.IndexOf($_.Group[0].top) }, { $_.Group[0].section } | ForEach-Object {
                            [ordered]@{ top = $_.Group[0].top; section = $_.Group[0].section; items = @($_.Group | Sort-Object name | ForEach-Object { [ordered]@{ name = $_.name; own = $_.own } }) } }) }
            })
        stay = @($plan.stay | Sort-Object why, name | ForEach-Object { [ordered]@{ name = $_.name; why = $TreeWhy[$_.why] } })
    }
}

# One rename on the same drive. Returns ok, or why it stays.
function Move-Place([string]$From, [string]$To) {
    $bar = Get-MoveBar $From (Read-Manifest $From)    # looked at again right before the move: a download can have started meanwhile
    if ($bar) { return $bar }
    $lock = Lock-Folder $From
    if (-not $lock) { return 'held' }
    $lock.Dispose()
    try { [IO.File]::Delete((Join-Path $From '_download.lock')) } catch { return 'held' }
    if ([IO.Directory]::Exists($To) -or [IO.File]::Exists($To)) { return 'exists' }
    for ($try = 1; ; $try++) {
        try { $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $To)); [IO.Directory]::Move($From, $To); return 'ok' }
        catch { Write-Verbose "$From`: $($_.Exception.Message)"; if ($try -ge 3) { return 'held' }; Start-Sleep -Milliseconds (150 * $try) }    # a virus scanner can hold a file for a moment
    }
}
# Removes a section, and the folder around it, when nothing at all is left in it.
function Remove-EmptySection([string]$Section) {
    foreach ($d in $Section, (Split-Path -Parent $Section)) {
        try { if ([IO.Directory]::Exists($d) -and -not [IO.Directory]::GetFileSystemEntries($d).Count) { [IO.Directory]::Delete($d) } } catch { Write-Verbose "Kept: $d" }
    }
}
function Write-TreeStay($Stay) {
    foreach ($g in @($Stay) | Group-Object why) { Write-Host "  Stays, $($TreeWhy[$g.Name]): $(($g.Group.name | Sort-Object) -join ', ')" }
}
function Invoke-Organize([string[]]$Busy, [bool]$Own) {
    $plan = Get-TreePlan $Busy
    $stay = [System.Collections.Generic.List[object]]::new(); foreach ($s in $plan.stay) { $stay.Add($s) }
    $n = 0; $done = 0; $sections = @{}
    foreach ($m in $plan.moves) {
        $n++
        if (Test-Pause) { Write-Host 'Stopped. What was moved stays in the folder tree, the rest is where it was.'; break }
        Write-Status "organizing $n of $($plan.moves.Count): $($m.name)  [P] stop" ([int](100 * $n / $plan.moves.Count))
        if ($m.own -and -not $Own) { $stay.Add([pscustomobject]@{ name = $m.name; why = 'own' }); continue }
        $r = Move-Place $m.from $m.to
        if ($r -eq 'ok') { $done++; $sections[(Split-Path -Parent $m.to)] = $true } else { $stay.Add([pscustomobject]@{ name = $m.name; why = $r }); Remove-EmptySection (Split-Path -Parent $m.to) }
    }
    $script:TreeNote = "Organized $done download$(if ($done -ne 1) { 's' }) into $($sections.Count) folder$(if ($sections.Count -ne 1) { 's' }).$(if ($stay.Count) { " $($stay.Count) stayed where they were." })"
    Write-Host $script:TreeNote -ForegroundColor Green
    Write-TreeStay $stay
}
# Undo: everything from the tree goes back, side by side in its download folder. Also what was downloaded into the tree later.
function Undo-Organize([string[]]$Busy) {
    $stay = [System.Collections.Generic.List[object]]::new(); $done = 0; $n = 0
    $all = @(foreach ($root in Get-Roots) { foreach ($d in Get-ItemDirs $root) { if (-not (Test-Same (Split-Path -Parent $d) $root)) { @{ Root = $root; From = $d } } } })
    foreach ($m in $all) {
        $n++
        if (Test-Pause) { Write-Host 'Stopped. The rest is still in the folder tree.'; break }
        $leaf = [IO.Path]::GetFileName($m.From)
        Write-Status "putting back $n of $($all.Count): $leaf  [P] stop" ([int](100 * $n / $all.Count))
        $name = "$((Read-Manifest $m.From).name)"
        $r = if ($Busy -contains $name) { 'busy' } else { Move-Place $m.From (Join-Path $m.Root $leaf) }
        if ($r -eq 'ok') { $done++; Remove-EmptySection (Split-Path -Parent $m.From) } else { $stay.Add([pscustomobject]@{ name = $name; why = $r }) }
    }
    $script:TreeNote = "Put $done download$(if ($done -ne 1) { 's' }) back side by side.$(if ($stay.Count) { " $($stay.Count) stayed in the folder tree." })"
    Write-Host $script:TreeNote -ForegroundColor Green
    Write-TreeStay $stay
}
# The buttons. $New = put new downloads into the tree from now on.
function Start-Organize([string]$Do, [bool]$Own, [bool]$New) {
    if ($script:Job) { throw 'Another task is still running. Wait for it, or press Stop.' }
    $null = Set-Opt 'treeNew' ($Do -eq 'organize' -and $New)
    Save-Config    # the task and the next downloads read it from there
    $script:Shared.Extra = @{ Busy = @(Get-BusyNames); Own = $Own }
    Start-AnyJob $Do @()
    if ($Do -eq 'organize') { 'Organizing your downloads. The status log shows what happens.' } else { 'Putting your downloads back.' }
}
# A download that was running when the switch changed still has the old answer.
function Update-TreeOpt { $c = Read-Config; if ($null -ne $c.Opt.treeNew) { $null = Set-Opt 'treeNew' $c.Opt.treeNew } }
# ---- the same panel in the window. The controls are made from $OptionSpec.
$ArchiveXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Archive tools" Width="980" Height="780" MinWidth="620" MinHeight="460"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13">
  <DockPanel Margin="16">
    <WrapPanel x:Name="ArcTabs" DockPanel.Dock="Top" Margin="0,0,0,10"/>
    <TextBlock x:Name="ArcStatus" DockPanel.Dock="Bottom" TextWrapping="Wrap" FontWeight="SemiBold" Margin="0,10,0,0" MinHeight="20"/>
    <ScrollViewer x:Name="ArcScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
      <StackPanel x:Name="ArcBody" Margin="0,0,10,0"/>
    </ScrollViewer>
  </DockPanel>
</Window>
'@
$script:Arc = $null
$script:ArcAt = 'setups'
function Show-Archive {
    if (-not $script:Arc) {
        $w = [System.Windows.Markup.XamlReader]::Parse($ArchiveXaml)
        $script:Arc = $w
        $w.Resources.MergedDictionaries.Add($script:Window.Resources)
        $w.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel')
        $w.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        $w.Owner = $script:Window
        $script:ArcUI = @{}
        foreach ($n in 'ArcTabs', 'ArcBody', 'ArcStatus', 'ArcScroll') { $script:ArcUI[$n] = $w.FindName($n) }
        $w.Add_Closing({ param($from, $e) if (-not $script:Leaving) { $e.Cancel = $true; $script:Arc.Hide() } })
        $w.Add_PreviewKeyDown({ param($from, $e) if ($e.Key -eq 'Escape') { $script:Arc.Hide(); $e.Handled = $true } })
        foreach ($t in @(@{ id = 'setups'; title = 'Ready-made setups' }) + $OptionSpec) {
            $b = [System.Windows.Controls.RadioButton]::new()
            $b.Style = $script:Window.FindResource('Pill'); $b.GroupName = 'arc'; $b.Content = $t.title; $b.Tag = $t.id; $b.IsChecked = $t.id -eq $script:ArcAt
            $b.Add_Checked({ $script:ArcAt = "$($this.Tag)"; $script:ArcUI.ArcStatus.Text = ''; Update-Archive; $script:ArcUI.ArcScroll.ScrollToTop() })
            $null = $script:ArcUI.ArcTabs.Children.Add($b)
        }
    }
    Update-Archive
    $script:Arc.Show()
    $null = $script:Arc.Activate()
}
function New-ArcText([string]$Text, [string]$Color = 'Fg', [double]$Top = 0) {
    $t = [System.Windows.Controls.TextBlock]::new()
    $t.Text = $Text; $t.TextWrapping = 'Wrap'; $t.Margin = [System.Windows.Thickness]::new(0, $Top, 0, 4)
    $t.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Color)
    $t
}
function Update-Archive {
    $body = $script:ArcUI.ArcBody
    $script:ArcFilling = $true
    try {
        $body.Children.Clear()
        if ($script:ArcAt -eq 'setups') {
            $null = $body.Children.Add((New-ArcText 'Pick what comes closest. It fills in the settings under the other headings, and you can change each of them afterwards. Your alert settings stay as they are.' 'Muted'))
            foreach ($s in $Scenarios) {
                $b = [System.Windows.Controls.Button]::new()
                $inside = [System.Windows.Controls.StackPanel]::new()
                $head = New-ArcText "$($s.title)$(if ($script:Scenario -eq $s.id) { '  (chosen)' })"; $head.FontWeight = 'SemiBold'
                $null = $inside.Children.Add($head); $null = $inside.Children.Add((New-ArcText $s.text 'Muted'))
                $b.Content = $inside; $b.Tag = $s.id; $b.HorizontalContentAlignment = 'Left'; $b.Margin = [System.Windows.Thickness]::new(0, 6, 0, 0)
                [System.Windows.Automation.AutomationProperties]::SetName($b, $s.title)
                $b.Add_Click({
                        $n = $Scenarios | Where-Object { $_.id -eq "$($this.Tag)" }
                        if ($n.set.autoMode -eq 'go' -and -not (Confirm-Message "$($n.title)`n`n$($n.text)`n`nDownloads then start without asking. Switch this on?")) { return }
                        Invoke-ArcButton 'scenario' $n.id @()
                    })
                $null = $body.Children.Add($b)
            }
            return
        }
        $s = $OptionSpec | Where-Object { $_.id -eq $script:ArcAt }
        $null = $body.Children.Add((New-ArcText $s.text 'Muted'))
        foreach ($o in $s.items) {
            if ($o.t -eq 'bool') {
                $c = [System.Windows.Controls.CheckBox]::new()
                $c.Content = $o.label; $c.IsChecked = [bool](Get-Opt $o.k); $c.Tag = $o.k; $c.Margin = [System.Windows.Thickness]::new(0, 10, 0, 0)
                $c.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
                $c.Add_Click({ Save-ArcOption "$($this.Tag)" "$($this.IsChecked)" })
            }
            else {
                $null = $body.Children.Add((New-ArcText $o.label 'Fg' 10))
                if ($o.t -eq 'choice') {
                    $c = [System.Windows.Controls.ComboBox]::new()
                    foreach ($e in $o.of.GetEnumerator()) { $i = [System.Windows.Controls.ComboBoxItem]::new(); $i.Content = "$($e.Value)"; $i.Tag = "$($e.Key)"; $null = $c.Items.Add($i); if ("$($e.Key)" -eq "$(Get-Opt $o.k)") { $c.SelectedItem = $i } }
                    $c.Tag = $o.k
                    $c.Add_SelectionChanged({ if (-not $script:ArcFilling -and $this.SelectedItem) { Save-ArcOption "$($this.Tag)" "$($this.SelectedItem.Tag)" } })
                }
                else {
                    $c = [System.Windows.Controls.TextBox]::new()
                    $value = Get-Opt $o.k
                    $c.Text = if ($o.t -eq 'number') { ([double]$value).ToString([cultureinfo]::InvariantCulture) } else { "$value" }
                    $c.Tag = $o.k
                    $c.Add_LostKeyboardFocus({ if (-not $script:ArcFilling) { Save-ArcOption "$($this.Tag)" $this.Text } })
                }
                $c.MaxWidth = 520; $c.HorizontalAlignment = 'Left'; $c.MinWidth = 320
                [System.Windows.Automation.AutomationProperties]::SetName($c, $o.label)
            }
            $null = $body.Children.Add($c)
        }
        $row = [System.Windows.Controls.WrapPanel]::new(); $row.Margin = [System.Windows.Thickness]::new(0, 16, 0, 8)
        foreach ($a in $s.acts) {
            $b = [System.Windows.Controls.Button]::new()
            $b.Content = $a.label; $b.Tag = $a; $b.Margin = [System.Windows.Thickness]::new(0, 0, 8, 6); $b.Padding = [System.Windows.Thickness]::new(12, 5, 12, 5)
            if ($a.main) { $b.FontWeight = 'SemiBold' }
            $b.Add_Click({ Start-ArcAction $this.Tag })
            $null = $row.Children.Add($b)
        }
        $null = $body.Children.Add($row)
        $r = [System.Windows.Controls.TextBox]::new()
        $r.IsReadOnly = $true; $r.TextWrapping = 'Wrap'; $r.VerticalScrollBarVisibility = 'Auto'; $r.MaxHeight = 420; $r.Padding = [System.Windows.Thickness]::new(10); $r.VerticalContentAlignment = 'Top'
        $r.Text = @(Get-SectionReport $s.id) -join "`r`n"
        [System.Windows.Automation.AutomationProperties]::SetName($r, 'Result')
        $null = $body.Children.Add($r)
    }
    finally { $script:ArcFilling = $false }
}
function Save-ArcOption([string]$Key, [string]$Value) {
    if ("$(Get-Opt $Key)" -eq $Value) { return }
    if ($Key -eq 'autoMode' -and $Value -eq 'go' -and -not (Confirm-Message 'Downloads then start without asking, within the limits below. Switch this on?')) { Update-Archive; return }
    try { $null = Invoke-ArchiveAction 'opt' "$Key=$Value" @(); $script:ArcUI.ArcStatus.Text = 'Saved.' } catch { $script:ArcUI.ArcStatus.Text = $_.Exception.Message }
}
function Invoke-ArcButton([string]$Op, [string]$Value, [string[]]$Names) {
    try { $m = Invoke-ArchiveAction $Op $Value $Names; $script:ArcUI.ArcStatus.Text = if ($m) { $m } elseif ($script:Job) { 'Working...' } else { '' } }
    catch { $script:ArcUI.ArcStatus.Text = $_.Exception.Message }
    if ($Op -in 'placeadd', 'copyadd', 'placedrop', 'planqueue', 'autoqueue') { Update-Marks; Update-Manager }
    Update-Archive
}
function Start-ArcAction($Act) {
    $names = @(); $value = ''
    if ($Act.ticked) { $names = @(Get-CheckedModels | ForEach-Object { $_.Name }); if (-not $names.Count) { $script:ArcUI.ArcStatus.Text = 'Tick the downloads you want in the list first.'; return } }
    if ($Act.ask -and -not (Confirm-Message $Act.ask)) { return }
    if ($Act.folder) {
        Add-Type -AssemblyName System.Windows.Forms
        $picker = [System.Windows.Forms.FolderBrowserDialog]::new(); $picker.Description = $Act.label
        if ($picker.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
        $value = $picker.SelectedPath
        if ([IO.Path]::GetPathRoot($value) -eq $value) { $value = Join-Path $value 'AI-Models' }    # not loose on the drive itself
    }
    if ($Act.input) { $value = Show-InputDialog $Act.input ([bool]$Act.secret); if (-not $value) { return } }
    if ($Act.op -eq 'plantick') {
        if (-not $script:Plan) { $script:ArcUI.ArcStatus.Text = 'Make a plan first.'; return }
        $want = @{}; foreach ($r in $script:Plan.rows) { $want[[int]$r.no] = $true }
        foreach ($card in $script:Cards) { if ($want[[int]$card.Tag]) { $card.IsChecked = $true } }
        $script:ArcUI.ArcStatus.Text = "$($want.Count) items are ticked. Close this to look through them."
        return
    }
    Invoke-ArcButton $Act.op $value $names
}

# ---- the same in the window
$FoldersXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Where should downloads go?" Width="680" SizeToContent="Height" ResizeMode="NoResize"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13">
  <StackPanel Margin="18">
    <TextBlock x:Name="LostText" TextWrapping="Wrap" Margin="0,0,0,10" Visibility="Collapsed"/>
    <TextBlock Text="Completed downloads" FontWeight="SemiBold"/>
    <DockPanel Margin="0,4,0,2">
      <Button x:Name="DoneButton" DockPanel.Dock="Right" Content="Browse..." MinWidth="90" Margin="8,0,0,0"/>
      <TextBox x:Name="DoneBox" AutomationProperties.Name="Folder for completed downloads"/>
    </DockPanel>
    <WrapPanel x:Name="DoneDrives" Margin="0,2,0,0"/>
    <TextBlock Text="Unfinished downloads (temporary files)" FontWeight="SemiBold" Margin="0,16,0,0"/>
    <RadioButton x:Name="SameChoice" GroupName="temp" Content="Keep them in the same folder" Margin="0,6,0,0"/>
    <RadioButton x:Name="OtherChoice" GroupName="temp" Content="In this folder, and move them when they are complete" Margin="0,6,0,4"/>
    <DockPanel Margin="20,0,0,2">
      <Button x:Name="TempButton" DockPanel.Dock="Right" Content="Browse..." MinWidth="90" Margin="8,0,0,0"/>
      <TextBox x:Name="TempBox" AutomationProperties.Name="Folder for unfinished downloads"/>
    </DockPanel>
    <WrapPanel x:Name="TempDrives" Margin="20,2,0,0"/>
    <TextBlock x:Name="FolderError" TextWrapping="Wrap" FontWeight="SemiBold" Margin="0,10,0,0" MinHeight="20"/>
    <CheckBox x:Name="AskBox" Content="Ask me every time I open the app" Margin="0,4,0,0"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,14,0,0">
      <Button x:Name="UseButton" Content="Use these folders" MinWidth="140" FontWeight="SemiBold" IsDefault="True" Margin="0,0,8,0"/>
      <Button x:Name="KeepButton" Content="Keep as it was" MinWidth="110" IsCancel="True"/>
    </StackPanel>
  </StackPanel>
</Window>
'@
function Select-FolderBox([string]$Title, [string]$Start) {
    Add-Type -AssemblyName System.Windows.Forms
    $picker = [System.Windows.Forms.FolderBrowserDialog]::new()
    $picker.Description = $Title; $picker.UseDescriptionForTitle = $true
    if ($Start -and [IO.Directory]::Exists($Start)) { $picker.SelectedPath = $Start }
    if ($picker.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $picker.SelectedPath }
}
function Show-Folders {
    $w = [System.Windows.Markup.XamlReader]::Parse($FoldersXaml)
    $w.Resources.MergedDictionaries.Add($script:Window.Resources)
    $w.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel')
    $w.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
    $w.Owner = $script:Window
    $ui = @{}
    foreach ($n in 'LostText', 'DoneButton', 'DoneBox', 'DoneDrives', 'SameChoice', 'OtherChoice', 'TempButton', 'TempBox', 'TempDrives', 'FolderError', 'AskBox', 'UseButton', 'KeepButton') { $ui[$n] = $w.FindName($n) }
    $script:FoldUI = $ui
    $script:FoldWindow = $w; $script:FoldDue = $script:FoldersDue
    foreach ($n in 'SameChoice', 'OtherChoice', 'AskBox') { $ui[$n].SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg') }
    $ui.FolderError.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'Bad')
    $c = Get-FolderChoices
    $ui.DoneBox.Text = $c.done; $ui.TempBox.Text = $c.temp; $ui.AskBox.IsChecked = $c.ask
    if ($c.temp) { $ui.OtherChoice.IsChecked = $true } else { $ui.SameChoice.IsChecked = $true }
    if ($c.lost) { $ui.LostText.Text = "Your last folder $($c.lost) is not available right now. Connect the drive, or choose another folder."; $ui.LostText.Visibility = 'Visible' }
    elseif ($c.running) { $ui.LostText.Text = 'Downloads are running already. They finish where they started; your choice counts from the next one on.'; $ui.LostText.Visibility = 'Visible' }
    foreach ($d in $c.drives) {
        foreach ($kind in 'Done', 'Temp') {
            $b = [System.Windows.Controls.Button]::new()
            $b.Content = "$($d.name.TrimEnd('\'))  $(Format-Size $d.free) free"; $b.Margin = [System.Windows.Thickness]::new(0, 2, 6, 2)
            $b.Tag = @($kind, $(if ($kind -eq 'Done') { $d.done } else { $d.temp }))
            $b.ToolTip = $b.Tag[1]
            $b.Add_Click({ $kind, $path = $this.Tag; $script:FoldUI["$($kind)Box"].Text = $path })
            $null = $ui["$($kind)Drives"].Children.Add($b)
        }
    }
    $ui.TempBox.Add_TextChanged({ if ($script:FoldUI.TempBox.Text) { $script:FoldUI.OtherChoice.IsChecked = $true } })
    $ui.DoneButton.Add_Click({ $p = Select-FolderBox 'Folder for completed downloads' $script:FoldUI.DoneBox.Text; if ($p) { $script:FoldUI.DoneBox.Text = $p } })
    $ui.TempButton.Add_Click({ $p = Select-FolderBox 'Folder for unfinished downloads' $script:FoldUI.TempBox.Text; if ($p) { $script:FoldUI.TempBox.Text = $p } })
    $ui.UseButton.Add_Click({
            $temp = if ($script:FoldUI.OtherChoice.IsChecked) { $script:FoldUI.TempBox.Text } else { '' }
            if ($script:FoldUI.OtherChoice.IsChecked -and -not $temp.Trim()) { $script:FoldUI.FolderError.Text = 'Choose a folder for unfinished downloads, or keep them in the same folder.'; return }
            try { Add-Log (Set-Folders $script:FoldUI.DoneBox.Text $temp ([bool]$script:FoldUI.AskBox.IsChecked)); $script:FoldWindow.DialogResult = $true }
            catch { $script:FoldUI.FolderError.Text = $_.Exception.Message }
        })
    $null = $w.ShowDialog()
    $script:FoldWindow = $null; $script:FoldDue = $false
    $script:FoldersDue = $false
    Update-Marks
}
# Right click on a download
function Add-RowMenu($Box, [string]$Name) {
    $Box.Background = [System.Windows.Media.Brushes]::Transparent    # so the empty parts of the row can be clicked as well
    $menu = [System.Windows.Controls.ContextMenu]::new()
    $menu.Tag = $Name
    $menu.Add_Opened({ $this.Items.Clear(); foreach ($i in Get-RowMenu "$($this.Tag)") { $null = $this.Items.Add($i) } })
    $null = $menu.Items.Add([System.Windows.Controls.MenuItem]::new())    # an empty menu would not open
    $Box.ContextMenu = $menu
}
function Get-RowMenu([string]$Name) {
    $item = Get-QueueItem $Name
    if ($item -and $script:Ticked.Count -gt 1 -and $script:Ticked.Contains($Name)) { return (Get-ManagerMenu) }    # one of several that are ticked: for all of them
    $make = { param($text, $op, $value = '') $i = [System.Windows.Controls.MenuItem]::new(); $i.Header = $text -replace '_', '__'; $i.Tag = @($op, $Name, $value); $i.Add_Click({ Invoke-RowMenu $this.Tag }); $i }
    & $make $(if ($item) { 'Change destination...' } else { 'Move to another folder...' }) 'pick'
    foreach ($r in Get-Roots) { $i = & $make "$(if ($item) { 'Send to' } else { 'Move to' }) $r" 'dest' $r; if ($item -and (Test-Same "$($item.Dest)" $r)) { $i.IsChecked = $true }; $i }
    if ($item -and $item.Dest) { & $make 'Use the normal folder' 'dest' '' }
    [System.Windows.Controls.Separator]::new()
    & $make 'Open its folder' 'open'
    if ($item) {
        $on = $item.State -in 'active', 'waiting'
        & $make $(if ($on) { 'Pause' } else { 'Continue' }) $(if ($on) { 'pause' } else { 'play' })
        foreach ($k in 'up', 'down', 'top', 'end') { & $make ($GroupWords[$k] -replace ' selected') 'group' $k }
        & $make 'Remove from here' 'remove'
        [System.Windows.Controls.Separator]::new()
        & $make $(if ($script:Ticked.Contains($Name)) { 'Deselect this one' } else { 'Select this one' }) 'tick'
        New-MenuItem "Select all ($($script:Items.Count))" { Set-Ticked 'all' }
        New-MenuItem 'Deselect all' { Set-Ticked 'none' } '' ([bool]$script:Ticked.Count)
    }
}
function Invoke-RowMenu($Tag) {
    $op, $name, $value = $Tag
    try {
        if ($op -eq 'open') { $f = Find-ModelFolder $name; if (-not $f) { Show-Message 'Nothing is there yet.' } else { Invoke-Item -LiteralPath $f }; return }
        if ($op -eq 'group') { Add-Log (Invoke-QueueGroup $value @($name) ''); Update-Manager; return }
        if ($op -eq 'tick') { if (-not $script:Ticked.Remove($name)) { $null = $script:Ticked.Add($name) }; Update-Group; return }
        if ($op -in 'pause', 'play', 'remove') { Invoke-QueueAction $op $name; Update-Manager; return }
        if ($op -eq 'pick') { $item = Get-QueueItem $name; $value = Select-FolderBox "Destination of $name" $(if ($item -and $item.Dest) { $item.Dest } else { $script:Root }); if (-not $value) { return } }
        Add-Log "$name`: $(Set-ItemDest $name $value)"
        Update-Manager
    }
    catch { Show-Message $_.Exception.Message }
}

# ---- the same in the window: the plan, two choices, and three buttons
$TreeXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Organize into folders" Width="680" Height="700" MinWidth="480" MinHeight="420"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13">
  <DockPanel Margin="18">
    <TextBlock x:Name="TreeHead" DockPanel.Dock="Top" TextWrapping="Wrap" Margin="0,0,0,10"/>
    <WrapPanel DockPanel.Dock="Bottom" HorizontalAlignment="Right" Margin="0,12,0,0">
      <Button x:Name="TreeUndo" Content="Put everything back" MinWidth="140" Margin="0,0,8,0"/>
      <Button x:Name="TreeClose" Content="Close" MinWidth="90" IsCancel="True" Margin="0,0,8,0"/>
      <Button x:Name="TreeGo" Content="Organize" MinWidth="110" FontWeight="SemiBold"/>
    </WrapPanel>
    <TextBlock x:Name="TreeStatus" DockPanel.Dock="Bottom" TextWrapping="Wrap" FontWeight="SemiBold" Margin="0,10,0,0" MinHeight="20" AutomationProperties.LiveSetting="Polite"/>
    <CheckBox x:Name="TreeNewBox" DockPanel.Dock="Bottom" Content="Put new downloads into these folders too" Margin="0,8,0,0"/>
    <CheckBox x:Name="TreeOwnBox" DockPanel.Dock="Bottom" Margin="0,10,0,0" Visibility="Collapsed"><TextBlock x:Name="TreeOwnText" TextWrapping="Wrap"/></CheckBox>
    <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
      <StackPanel x:Name="TreeBody" Margin="0,0,10,0"/>
    </ScrollViewer>
  </DockPanel>
</Window>
'@
$script:TreeWin = $null; $script:TreeData = $null
# One section: its name and number. A click shows what is in it.
function Add-TreeSection($Body, [string]$Title, [string[]]$Names) {
    $line = [System.Windows.Controls.Button]::new(); $line.Style = $script:Window.FindResource('CategoryHeader'); $line.FontSize = 13.5
    $line.Content = "+  $Title   ($($Names.Count))"; $line.Margin = [System.Windows.Thickness]::new(0, 3, 0, 0)
    [System.Windows.Automation.AutomationProperties]::SetName($line, "$Title, $($Names.Count)")
    $list = New-ArcText ($Names -join "`n") 'Muted' 4; $list.Margin = [System.Windows.Thickness]::new(26, 4, 0, 6); $list.Visibility = 'Collapsed'
    $line.Tag = $list
    $line.Add_Click({ $show = $this.Tag.Visibility -ne 'Visible'; $this.Tag.Visibility = if ($show) { 'Visible' } else { 'Collapsed' }; $this.Content = "$(if ($show) { [char]0x2212 } else { '+' })$("$($this.Content)".Substring(1))" })
    $null = $Body.Children.Add($line); $null = $Body.Children.Add($list)
}
function Update-TreeBody {
    $ui = $script:TreeUI; $t = $script:TreeData; $own = [bool]$ui.TreeOwnBox.IsChecked
    $body = $ui.TreeBody; $body.Children.Clear()
    $n = 0; $folders = 0; $kept = [System.Collections.Generic.List[string]]::new()
    foreach ($r in $t.roots) {
        if (@($t.roots).Count -gt 1) { $null = $body.Children.Add((New-ArcText $r.path 'Muted' 10)) }
        $top = ''
        foreach ($s in $r.sections) {
            $names = @(foreach ($i in $s.items) { if ($own -or -not $i.own) { $i.name } else { $kept.Add($i.name) } })
            if (-not $names.Count) { continue }
            if ($s.top -ne $top) { $top = $s.top; $h = New-ArcText $top 'Fg' 12; $h.FontWeight = 'SemiBold'; $h.FontSize = 15; $null = $body.Children.Add($h) }
            Add-TreeSection $body $s.section $names
            $n += $names.Count; $folders++
        }
    }
    $stay = [ordered]@{}
    foreach ($x in $t.stay) { if (-not $stay.Contains($x.why)) { $stay[$x.why] = @() }; $stay[$x.why] += $x.name }
    if ($kept.Count) { $stay[$TreeWhy.own] = $kept.ToArray() }
    if ($stay.Count) {
        $h = New-ArcText 'Stays where it is' 'Fg' 16; $h.FontWeight = 'SemiBold'; $h.FontSize = 15; $null = $body.Children.Add($h)
        foreach ($k in $stay.Keys) { Add-TreeSection $body ($k.Substring(0, 1).ToUpper() + $k.Substring(1)) $stay[$k] }
    }
    $ui.TreeHead.Text = if ($n) { "$n download$(if ($n -ne 1) { 's' }) will move into $folders folder$(if ($folders -ne 1) { 's' }). They stay on the same drive, so this takes seconds.$(if ($t.sorted) { " $($t.sorted) are organized already." })" }
    elseif ($t.sorted) { "Nothing left to organize. $($t.sorted) download$(if ($t.sorted -ne 1) { 's are' } else { ' is' }) in the folder tree." }
    else { 'There is nothing to organize yet.' }
    $ui.TreeOwnBox.Visibility = if ($t.own) { 'Visible' } else { 'Collapsed' }
    $ui.TreeOwnText.Text = "Also move the $($t.own) folder$(if ($t.own -ne 1) { 's' }) I added files to, such as unpacked programs. Shortcuts to them stop working."
    $ui.TreeNewBox.Visibility = if ($n) { 'Visible' } else { 'Collapsed' }    # the switch itself is in Options, Folders
    $ui.TreeGo.IsEnabled = $n -and -not $script:Job; $ui.TreeUndo.IsEnabled = $t.sorted -and -not $script:Job
}
# Reads the drives again. After a run it also shows what came out of it.
function Update-Tree {
    $script:TreeData = Get-TreeView
    $script:TreeUI.TreeNewBox.IsChecked = $script:TreeData.on -or -not $script:TreeData.sorted
    Update-TreeBody
    $script:TreeUI.TreeStatus.Text = $script:TreeNote
}
function Invoke-TreeButton([string]$Do) {
    $ui = $script:TreeUI
    try { $ui.TreeStatus.Text = Start-Organize $Do ([bool]$ui.TreeOwnBox.IsChecked) ([bool]$ui.TreeNewBox.IsChecked); $ui.TreeGo.IsEnabled = $false; $ui.TreeUndo.IsEnabled = $false }
    catch { $ui.TreeStatus.Text = $_.Exception.Message }
}
function Show-Tree {
    if (-not $script:TreeWin) {
        $w = [System.Windows.Markup.XamlReader]::Parse($TreeXaml)
        $script:TreeWin = $w
        $w.Resources.MergedDictionaries.Add($script:Window.Resources)
        $w.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel')
        $w.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        $w.Owner = $script:Window
        $ui = @{}
        foreach ($n in 'TreeHead', 'TreeUndo', 'TreeClose', 'TreeGo', 'TreeStatus', 'TreeNewBox', 'TreeOwnBox', 'TreeOwnText', 'TreeBody') { $ui[$n] = $w.FindName($n) }
        $script:TreeUI = $ui
        foreach ($n in 'TreeNewBox', 'TreeOwnBox') { $ui[$n].SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg') }
        $w.Add_Closing({ param($from, $e) if (-not $script:Leaving) { $e.Cancel = $true; $script:TreeWin.Hide() } })
        $ui.TreeClose.Add_Click({ $script:TreeWin.Hide() })
        $ui.TreeOwnBox.Add_Click({ Update-TreeBody })
        $ui.TreeGo.Add_Click({ Invoke-TreeButton 'organize' })
        $ui.TreeUndo.Add_Click({ Invoke-TreeButton 'flatten' })
    }
    $ui = $script:TreeUI
    $script:TreeData = Get-TreeView
    $ui.TreeOwnBox.IsChecked = $false; $ui.TreeNewBox.IsChecked = $script:TreeData.on -or -not $script:TreeData.sorted
    $ui.TreeStatus.Text = if ($script:Job) { 'Another task is running. Wait for it, or stop it.' } else { '' }
    Update-TreeBody
    $script:TreeWin.Show(); $null = $script:TreeWin.Activate()
}

# ------------------------------------------------------------ window: ticking and dragging in the download manager ------------------------------------------------------------

$script:Ticked = [System.Collections.Generic.HashSet[string]]::new()    # names ticked in the manager
$script:RowDrag = $null

function Add-RowHandles($Line, [string]$Name) {
    $grip = New-Text ([string][char]0x2261) 'Muted' 20
    $grip.Tag = $Name; $grip.ToolTip = 'Drag to another place in the queue. Drag a ticked one to move everything that is ticked.'
    $grip.Cursor = [System.Windows.Input.Cursors]::SizeNS; $grip.Padding = [System.Windows.Thickness]::new(2, 0, 8, 0); $grip.VerticalAlignment = 'Center'
    $grip.Background = [System.Windows.Media.Brushes]::Transparent    # so the space around the lines can be gripped as well
    $grip.Add_MouseLeftButtonDown({ param($from, $e) Start-RowDrag $this; $e.Handled = $true })
    $grip.Add_MouseMove({ param($from, $e) if ($script:RowDrag) { Move-RowDrag $e } })
    $grip.Add_MouseLeftButtonUp({ param($from, $e) Stop-RowDrag $true; $e.Handled = $true })
    $grip.Add_LostMouseCapture({ Stop-RowDrag $false })
    $tick = [System.Windows.Controls.CheckBox]::new()
    $tick.Tag = $Name; $tick.VerticalAlignment = 'Center'; $tick.Margin = [System.Windows.Thickness]::new(0, 0, 8, 0); $tick.IsChecked = $script:Ticked.Contains($Name)
    [System.Windows.Automation.AutomationProperties]::SetName($tick, "Select $Name")
    $tick.Add_Click({ if ($this.IsChecked) { $null = $script:Ticked.Add("$($this.Tag)") } else { $null = $script:Ticked.Remove("$($this.Tag)") }; Update-Group })
    foreach ($x in $grip, $tick) { [System.Windows.Controls.DockPanel]::SetDock($x, 'Left'); $null = $Line.Children.Add($x) }
    @{ Grip = $grip; Tick = $tick }
}

function Update-Group {
    $here = @($script:Items | ForEach-Object { $_.Name })
    foreach ($n in @($script:Ticked)) { if ($here -notcontains $n) { $null = $script:Ticked.Remove($n) } }
    $ui = $script:ManagerUI; $n = $script:Ticked.Count
    foreach ($r in $script:ManagerRows.Values) { if ($r.Tick) { $on = $script:Ticked.Contains("$($r.Tick.Tag)"); if ($r.Tick.IsChecked -ne $on) { $r.Tick.IsChecked = $on } } }
    $ui.GroupBar.Visibility = if ($here.Count -gt 1) { 'Visible' } else { 'Collapsed' }
    $ui.GroupDo.Visibility = if ($n) { 'Visible' } else { 'Collapsed' }
    $ui.GroupText.Text = "$n selected"
}
function Set-Ticked([string]$Which) {
    $script:Ticked.Clear()
    foreach ($i in $script:Items) { if ($Which -eq 'all' -or $Which -eq $i.State) { $null = $script:Ticked.Add($i.Name) } }
    if ($Which -in 'paused', 'failed' -and -not $script:Ticked.Count) { Add-Log "Nothing is $(if ($Which -eq 'paused') { 'paused' } else { 'stopped after errors' })." }
    Update-Group
}
function Invoke-GroupButton([string]$What) { Invoke-ManagerTool { Invoke-QueueGroup $What @($script:Ticked) '' } }

function Start-RowDrag($Grip) {
    $name = "$($Grip.Tag)"
    $rest = @($script:Items | Where-Object { -not $script:Slots.ContainsKey($_.Name) } | ForEach-Object { $_.Name })
    if ($rest -notcontains $name) { return }
    $move = @(if ($script:Ticked.Contains($name)) { $rest | Where-Object { $script:Ticked.Contains($_) } } else { $name })
    $line = [System.Windows.Controls.Border]::new(); $line.Height = 3; $line.IsHitTestVisible = $false
    $line.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'Accent')
    $script:RowDrag = @{ Grip = $Grip; Names = $move; Keep = @($rest | Where-Object { $move -notcontains $_ }); Before = $null; Line = $line }
    foreach ($n in $move) { if ($script:ManagerRows[$n]) { $script:ManagerRows[$n].Box.Opacity = 0.45 } }
    $null = $Grip.CaptureMouse()
}
# The first waiting row whose middle lies below the pointer. '' = after the last one.
function Get-DropPlace([string[]]$Names, [double[]]$Middles, [double]$Y) { for ($i = 0; $i -lt $Names.Count; $i++) { if ($Y -lt $Middles[$i]) { return $Names[$i] } }; '' }
function Move-RowDrag($E) {
    $d = $script:RowDrag; $rows = $script:ManagerUI.Rows; $scroll = $script:ManagerUI.RowScroll
    if (-not $d.Keep.Count) { return }
    $y = $E.GetPosition($scroll).Y
    if ($y -lt 30) { $scroll.ScrollToVerticalOffset($scroll.VerticalOffset - 24) } elseif ($y -gt $scroll.ActualHeight - 30) { $scroll.ScrollToVerticalOffset($scroll.VerticalOffset + 24) }
    $names = @($d.Keep | Where-Object { $script:ManagerRows[$_] })
    $middles = [double[]]@(foreach ($n in $names) { $b = $script:ManagerRows[$n].Box; $b.TranslatePoint([System.Windows.Point]::new(0, 0), $rows).Y + $b.ActualHeight / 2 })
    $before = Get-DropPlace $names $middles $E.GetPosition($rows).Y
    if ($null -ne $d.Before -and $d.Before -eq $before) { return }
    $d.Before = $before
    $rows.Children.Remove($d.Line)
    $at = if ($before) { $rows.Children.IndexOf($script:ManagerRows[$before].Box) } else { $rows.Children.IndexOf($script:ManagerRows[$names[-1]].Box) + 1 }
    $rows.Children.Insert($at, $d.Line)
}
function Stop-RowDrag([bool]$Drop) {
    $d = $script:RowDrag
    if (-not $d) { return }
    $script:RowDrag = $null    # first, because letting go of the mouse comes back here
    $d.Grip.ReleaseMouseCapture()
    $script:ManagerUI.Rows.Children.Remove($d.Line)
    foreach ($n in $d.Names) { if ($script:ManagerRows[$n]) { $script:ManagerRows[$n].Box.Opacity = 1.0 } }
    if ($Drop -and $null -ne $d.Before) { Invoke-ManagerTool { Invoke-QueueGroup 'move' $d.Names $d.Before } } else { Update-Manager }
}

# ------------------------------------------------------------ window: right click anywhere ------------------------------------------------------------

$script:MenuFrom = $null    # what the mouse was on when the right button came up

# Gives a window one menu for every place that has no menu of its own. Text boxes keep their own: cut, copy, paste.
function Add-WindowMenu($Window, [scriptblock]$Fill) {
    $menu = [System.Windows.Controls.ContextMenu]::new()
    $menu.Tag = $Fill
    $menu.Add_Opened({ $this.Items.Clear(); foreach ($i in & $this.Tag) { $null = $this.Items.Add($i) }; $script:MenuFrom = $null })
    $null = $menu.Items.Add([System.Windows.Controls.MenuItem]::new())    # an empty menu would not open
    $Window.ContextMenu = $menu
    $Window.Add_PreviewMouseRightButtonUp({ param($from, $e) $script:MenuFrom = $e.OriginalSource })
}
function New-MenuItem([string]$Text, [scriptblock]$Do, $With = '', [bool]$On = $true) {
    $i = [System.Windows.Controls.MenuItem]::new()
    $i.Header = $Text -replace '_', '__'; $i.IsEnabled = $On; $i.Tag = @{ Do = $Do; With = $With }
    $i.Add_Click({ $t = $this.Tag; try { & $t.Do $t.With } catch { Show-Message $_.Exception.Message } })
    $i
}
# The card and the category that something in the window belongs to
function Find-MenuPlace($From) {
    $card = $null; $n = $From
    while ($n) {
        if (-not $card -and $n -is [System.Windows.Controls.Primitives.ToggleButton] -and "$($n.Tag)" -match '^\d+$' -and $ByNo[[int]$n.Tag]) { $card = $n }
        foreach ($g in $script:Groups) { if ([object]::ReferenceEquals($g.Box, $n)) { return @{ Card = $card; Group = $g.Name } } }
        $n = if ($n -is [System.Windows.Media.Visual]) { [System.Windows.Media.VisualTreeHelper]::GetParent($n) } else { $n.Parent }
    }
    @{ Card = $card; Group = $(if ($card) { $ByNo[[int]$card.Tag].Category } else { '' }) }
}

# Everything in the open categories (or in the sorted list), except what you have already
function Get-OpenCards { Update-Queued; foreach ($c in $script:Cards) { if ($c.IsVisible -and -not (Test-Owned $ByNo[[int]$c.Tag].Name)) { $c } } }
function Set-CardTicks($Cards, [bool]$On) {
    $script:Bulk = $true
    try { foreach ($c in $Cards) { $c.IsChecked = $On } } finally { $script:Bulk = $false }
    Update-Count
}
function Select-OpenCards {
    $open = @(Get-OpenCards)
    if (-not $open.Count) { Show-Message 'Open a category first. Select all ticks what is in the open ones, except what you have already.'; return }
    Set-CardTicks $open $true
}
# Asks, puts them in the queue and shows the download manager. True = done.
function Start-Chosen($Chosen) {
    $gb = 0.0
    foreach ($m in $Chosen) { if ($m.GB -ne '-') { $gb += [double]$m.GB } }
    $free = Get-FreeBytes $script:Root
    $text = "Download $(@($Chosen).Count) item(s), about $([math]::Round($gb, 1)) GB of models, to:`n$($script:Root)"
    if ($null -ne $free) {
        $text += "`n`nFree space: $(Format-Size $free)"
        if ($gb * 1e9 -gt $free) { $text += "`nThat is not enough for everything you ticked." }
    }
    if (-not (Confirm-Message $text)) { return $false }
    $null = Add-Downloads @($Chosen | ForEach-Object { $_.Name })
    foreach ($c in $script:Cards) { if ($c.IsChecked -and @($Chosen).No -contains [int]$c.Tag) { $c.IsChecked = $false } }
    Show-ManagerAfter
    $true
}
function Get-ListMenu {
    $at = Find-MenuPlace $script:MenuFrom
    if ($at.Card) {
        $m = $ByNo[[int]$at.Card.Tag]
        New-MenuItem "$(if ($at.Card.IsChecked) { 'Deselect' } else { 'Select' }) $($m.Name)" { param($c) $c.IsChecked = -not $c.IsChecked; Update-Count } $at.Card
        New-MenuItem 'Download just this one' { param($m) $null = Start-Chosen @($m) } $m
        New-MenuItem 'Show its details' { param($m) Show-Message (Get-CardTip $m) } $m
        New-MenuItem 'Open its page' { param($m) Open-Page (Get-Link $m) } $m
    }
    if ($at.Group) {
        Update-Queued
        $todo = @((Get-GroupCards $at.Group).Todo); $on = [bool]@($todo | Where-Object { -not $_.IsChecked }).Count
        if ($todo.Count) { New-MenuItem "$(if ($on) { 'Select' } else { 'Deselect' }) all $($todo.Count) in $($at.Group)" { param($g) Set-GroupTicks $g } $at.Group }
    }
    if ($at.Card -or $at.Group) { [System.Windows.Controls.Separator]::new() }
    $n = @(Get-CheckedModels).Count
    New-MenuItem "Select all in the open categories ($(@(Get-OpenCards).Count))" { Select-OpenCards }
    New-MenuItem "Deselect all$(if ($n) { " ($n)" })" { Set-CardTicks $script:Cards $false } '' ([bool]$n)
    New-MenuItem "Download selected$(if ($n) { " ($n)" })" { $null = Start-Chosen @(Get-CheckedModels) } '' ([bool]$n)
}

# Download manager. Without a name: for what is ticked.
$GroupWords = [ordered]@{ pause = 'Pause selected'; play = 'Resume selected'; up = 'Move selected up'; down = 'Move selected down'; top = 'Move selected to the front'; end = 'Move selected to the back'; remove = 'Remove selected' }
function Get-ManagerMenu {
    $n = $script:Ticked.Count; $all = $script:Items.Count
    if ($n) {
        foreach ($k in $GroupWords.Keys) { New-MenuItem "$($GroupWords[$k]) ($n)" { param($k) Invoke-GroupButton $k } $k }
        [System.Windows.Controls.Separator]::new()
    }
    New-MenuItem "Select all ($all)" { Set-Ticked 'all' } '' ([bool]$all)
    New-MenuItem "Deselect all$(if ($n) { " ($n)" })" { Set-Ticked 'none' } '' ([bool]$n)
}
# ---- the same Options panel in the window. The settings that used to stand in the side bar move in here.
$OptionsXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Options" Width="800" Height="700" MinWidth="560" MinHeight="420"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13">
  <DockPanel Margin="16">
    <WrapPanel x:Name="OptTabs" DockPanel.Dock="Top" Margin="0,0,0,10"/>
    <TextBlock x:Name="OptStatus" DockPanel.Dock="Bottom" TextWrapping="Wrap" FontWeight="SemiBold" Margin="0,10,0,0" MinHeight="20"/>
    <ScrollViewer x:Name="OptScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
      <Grid>
        <StackPanel x:Name="PageSchedule" Margin="0,0,10,0">
          <TextBlock x:Name="NowText" TextWrapping="Wrap" Margin="0,0,0,8"/>
          <TextBlock Style="{DynamicResource SideHeading}" Text="Once"/>
          <TextBlock Text="Start everything at (23:30, or 2026-12-31 23:30; empty = now)" TextWrapping="Wrap" Margin="0,4,0,2"/>
          <TextBox x:Name="StartBox" AutomationProperties.Name="Start everything at" Width="220" HorizontalAlignment="Left"/>
          <TextBlock Text="Stop everything at (empty = do not stop)" TextWrapping="Wrap" Margin="0,8,0,2"/>
          <TextBox x:Name="StopBox" AutomationProperties.Name="Stop everything at" Width="220" HorizontalAlignment="Left"/>
          <TextBlock Style="{DynamicResource SideHeading}" Text="Every week"/>
          <CheckBox x:Name="TableOn" Content="Only download at the times below" Margin="0,4,0,6"/>
          <StackPanel x:Name="TableRows"/>
          <WrapPanel x:Name="TableButtons" Margin="0,8,0,4"/>
          <TextBlock Text="At all other times" Margin="0,8,0,2"/>
          <WrapPanel>
            <ComboBox x:Name="OutBox" AutomationProperties.Name="At all other times" Width="180" Margin="0,0,8,0">
              <ComboBoxItem Content="Wait" Tag="pause"/><ComboBoxItem Content="Go on slowly" Tag="slow"/>
            </ComboBox>
            <TextBox x:Name="OutLimit" AutomationProperties.Name="Speed at all other times, in MB/s" Width="70"/>
            <TextBlock x:Name="OutUnit" Text="MB/s" VerticalAlignment="Center" Margin="6,0,0,0"/>
          </WrapPanel>
          <Button x:Name="AnywayButton" Content="Download now anyway" HorizontalAlignment="Left" Margin="0,14,0,0"/>
        </StackPanel>
        <StackPanel x:Name="PageSpeed" Margin="0,0,10,0" Visibility="Collapsed">
          <TextBlock Style="{DynamicResource SideHeading}" Text="Speed limit"/>
          <TextBlock Text="All downloads together, in MB/s (0 = no limit)" Margin="0,4,0,2"/>
          <TextBox x:Name="LimitText" AutomationProperties.Name="Speed limit in MB/s" Width="120" HorizontalAlignment="Left"/>
          <WrapPanel x:Name="LimitQuick" Margin="0,8,0,0"/>
          <Button x:Name="WhyButton" Content="Find out why it is slow" HorizontalAlignment="Left" Margin="0,8,0,0"/>
          <TextBlock x:Name="WhyText" TextWrapping="Wrap" Margin="0,8,0,0"/>
          <TextBlock Style="{DynamicResource SideHeading}" Text="Slow downloads"/>
          <StackPanel x:Name="SlowItems"/>
          <TextBlock Style="{DynamicResource SideHeading}" Text="Keep the network calm"/>
          <StackPanel x:Name="SpeedItems"/>
          <TextBlock x:Name="WatchText" TextWrapping="Wrap" Margin="0,12,0,0"/>
        </StackPanel>
        <StackPanel x:Name="PageDownloads" Margin="0,0,10,0" Visibility="Collapsed"/>
        <StackPanel x:Name="PageFolders" Margin="0,0,10,0" Visibility="Collapsed">
          <TextBlock x:Name="FoldersText" TextWrapping="Wrap" Margin="0,0,0,8"/>
          <Button x:Name="FoldersButton" Content="Choose folders..." HorizontalAlignment="Left"/>
          <CheckBox x:Name="AskFoldersBox" Content="Ask where downloads go every time I open the app" Margin="0,12,0,0"/>
          <StackPanel x:Name="FolderItems" Margin="0,4,0,0"/>
          <Button x:Name="TreeOptButton" Content="Organize into folders..." HorizontalAlignment="Left" Margin="0,14,0,0"/>
        </StackPanel>
        <StackPanel x:Name="PageMore" Margin="0,0,10,0" Visibility="Collapsed"/>
      </Grid>
    </ScrollViewer>
  </DockPanel>
</Window>
'@
$script:OptWindow = $null; $script:OptFilling = $false; $script:OptTable = $null
$DayNames = 'Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'
function Set-OptStatus([string]$Text, [bool]$Bad) { $t = $script:OptUI.OptStatus; $t.Text = $Text; $t.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $(if ($Bad) { 'Bad' } else { 'Fg' })) }
function Invoke-OptChange([scriptblock]$Do) { if ($script:OptFilling) { return }; try { Set-OptStatus "$(& $Do)" $false } catch { Set-OptStatus $_.Exception.Message $true }; Update-OptNow }
function New-OptControl($O) {
    if ($O.t -eq 'bool') {
        $c = [System.Windows.Controls.CheckBox]::new(); $c.Content = $O.label; $c.IsChecked = [bool](Get-Opt $O.k); $c.Tag = $O.k; $c.Margin = [System.Windows.Thickness]::new(0, 8, 0, 0)
        $c.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        $c.Add_Click({ Save-PanelOption "$($this.Tag)" "$($this.IsChecked)" })
        return $c
    }
    New-ArcText $O.label 'Fg' 10
    if ($O.t -eq 'choice') {
        $c = [System.Windows.Controls.ComboBox]::new()
        foreach ($e in $O.of.GetEnumerator()) { $i = [System.Windows.Controls.ComboBoxItem]::new(); $i.Content = "$($e.Value)"; $i.Tag = "$($e.Key)"; $null = $c.Items.Add($i); if ("$($e.Key)" -eq "$(Get-Opt $O.k)") { $c.SelectedItem = $i } }
        $c.Tag = $O.k; $c.MinWidth = 320
        $c.Add_SelectionChanged({ if ($this.SelectedItem) { Save-PanelOption "$($this.Tag)" "$($this.SelectedItem.Tag)" } })
    }
    else {
        $c = [System.Windows.Controls.TextBox]::new(); $c.Text = ([double](Get-Opt $O.k)).ToString([cultureinfo]::InvariantCulture); $c.Tag = $O.k; $c.Width = 120
        $c.Add_LostKeyboardFocus({ Save-PanelOption "$($this.Tag)" $this.Text })
    }
    $c.HorizontalAlignment = 'Left'; [System.Windows.Automation.AutomationProperties]::SetName($c, $O.label)
    $c
}
function Save-PanelOption([string]$Key, [string]$Value) {
    if ($script:OptFilling -or "$(Get-Opt $Key)" -eq $Value) { return }
    Invoke-OptChange { if (-not (Set-Opt $Key $Value)) { throw 'That value does not work here.' }; Save-Config; $null = Update-Net -Now; 'Saved.' }
}
function Save-OptTable { Invoke-OptChange { Set-Timetable $script:OptTable } }
function New-OptButton([string]$Text, $Tag, [scriptblock]$Click) {
    $b = [System.Windows.Controls.Button]::new(); $b.Content = $Text; $b.Tag = $Tag; $b.Margin = [System.Windows.Thickness]::new(0, 0, 8, 6); $b.Padding = [System.Windows.Thickness]::new(10, 4, 10, 4); $b.Add_Click($Click); $b
}
function New-OptPeriod([int[]]$Days, [string]$From, [string]$To) { [pscustomobject]@{ days = $Days; from = $From; to = $To; limit = 0.0 } }
function Update-OptRows {
    $was = $script:OptFilling; $script:OptFilling = $true
    try {
        $ui = $script:OptUI; $t = $script:OptTable
        $ui.TableOn.IsChecked = $t.on; $ui.OutBox.SelectedIndex = [int]($t.outside -eq 'slow'); $ui.OutLimit.Text = ([double]$t.outsideLimit).ToString([cultureinfo]::InvariantCulture)
        foreach ($n in 'OutLimit', 'OutUnit') { $ui[$n].Visibility = if ($t.outside -eq 'slow') { 'Visible' } else { 'Collapsed' } }
        $ui.TableRows.Children.Clear()
        for ($i = 0; $i -lt $t.rows.Count; $i++) {
            $r = $t.rows[$i]
            $line = [System.Windows.Controls.WrapPanel]::new(); $line.Margin = [System.Windows.Thickness]::new(0, 6, 0, 4)
            foreach ($d in 1, 2, 3, 4, 5, 6, 0) {
                $b = [System.Windows.Controls.CheckBox]::new(); $b.Content = $DayNames[$d]; $b.IsChecked = $r.days -contains $d; $b.Tag = @($i, $d); $b.Margin = [System.Windows.Thickness]::new(0, 4, 10, 4)
                $b.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
                $b.Add_Click({ $row, $day = $this.Tag; $x = $script:OptTable.rows[$row]; $x.days = @(if ($this.IsChecked) { @($x.days) + $day } else { @($x.days | Where-Object { $_ -ne $day }) }); Save-OptTable })
                $null = $line.Children.Add($b)
            }
            foreach ($f in @('from', 'from', 60), @('to', 'to', 60), @('limit', 'at most MB/s (0 = full)', 60)) {
                $label = New-ArcText $f[1] 'Muted'; $label.VerticalAlignment = 'Center'; $label.Margin = [System.Windows.Thickness]::new(4, 0, 6, 0)
                $b = [System.Windows.Controls.TextBox]::new(); $b.Width = $f[2]; $b.Text = if ($f[0] -eq 'limit') { ([double]$r.limit).ToString([cultureinfo]::InvariantCulture) } else { $r.($f[0]) }
                $b.Tag = @($i, $f[0]); $b.Margin = [System.Windows.Thickness]::new(0, 0, 8, 0); [System.Windows.Automation.AutomationProperties]::SetName($b, "Period $($i + 1), $($f[1])")
                $b.Add_LostKeyboardFocus({ $row, $key = $this.Tag; if ($row -lt $script:OptTable.rows.Count -and "$($script:OptTable.rows[$row].$key)" -ne $this.Text) { $script:OptTable.rows[$row].$key = $(if ($key -eq 'limit') { $this.Text.Replace(',', '.') } else { $this.Text }); Save-OptTable } })
                $null = $line.Children.Add($label); $null = $line.Children.Add($b)
            }
            $null = $line.Children.Add((New-OptButton 'Remove' $i { $n = [int]$this.Tag; $rows = $script:OptTable.rows; $script:OptTable.rows = @(for ($k = 0; $k -lt $rows.Count; $k++) { if ($k -ne $n) { $rows[$k] } }); if (-not $script:OptTable.rows.Count) { $script:OptTable.on = $false }; Update-OptRows; Save-OptTable }))
            $null = $ui.TableRows.Children.Add($line)
        }
    }
    finally { $script:OptFilling = $was }
}
function Set-OptRows($Rows) { $script:OptTable.rows = @($Rows); $script:OptTable.on = $true; Update-OptRows; Save-OptTable }
# The lines that change by themselves
function Update-OptNow {
    if (-not $script:OptWindow -or -not $script:OptWindow.IsVisible) { return }
    $lines = @(Get-NetLines); $ui = $script:OptUI
    $ui.NowText.Text = if ($lines.Count) { $lines -join ' ' } else { 'Downloads may run at any time, at full speed.' }
    $ui.WatchText.Text = Get-WatchText
    $ui.WhyText.Text = if ($script:Job -and $script:Job.Mode -eq 'whyslow') { "$($script:Shared.Status)" } else { $script:SlowReport -join "`n" }
    $ui.FoldersText.Text = "Completed downloads: $($script:Root)`nUnfinished downloads: $(if ($script:Temp) { $script:Temp } else { 'in the same folder' })"
    $ui.AnywayButton.Visibility = if (-not $script:NetAllow -or $script:Anyway) { 'Visible' } else { 'Collapsed' }
    $ui.AnywayButton.Content = if ($script:Anyway) { 'Back to the timetable' } else { 'Download now anyway' }
}
function Update-OptFields {
    $script:OptFilling = $true
    try {
        $ui = $script:OptUI
        $script:OptTable = Get-Timetable | ConvertTo-Json -Depth 5 | ConvertFrom-Json; $script:OptTable.rows = @($script:OptTable.rows)
        Update-OptRows
        $ui.LimitText.Text = $script:LimitMBps.ToString([cultureinfo]::InvariantCulture)
        $ui.StartBox.Text = if ($script:StartAt) { $script:StartAt.ToString('yyyy-MM-dd HH:mm') } else { '' }; $ui.StartBox.Tag = $ui.StartBox.Text
        $ui.StopBox.Text = if ($script:EndAt) { $script:EndAt.ToString('yyyy-MM-dd HH:mm') } else { '' }; $ui.StopBox.Tag = $ui.StopBox.Text
        $ui.AskFoldersBox.IsChecked = $script:AskFolders
        $ui.FolderItems.Children.Clear(); foreach ($o in ($PanelSpec | Where-Object { $_.id -eq 'folders' }).items) { foreach ($c in New-OptControl $o) { $null = $ui.FolderItems.Children.Add($c) } }    # organizing changes it too
        Set-OptStatus '' $false
    }
    finally { $script:OptFilling = $false }
}
function Show-Options {
    if (-not $script:OptWindow) {
        $w = [System.Windows.Markup.XamlReader]::Parse($OptionsXaml)
        $script:OptWindow = $w
        $w.Resources.MergedDictionaries.Add($script:Window.Resources)
        $w.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel')
        $w.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        $w.Owner = $script:Window
        $ui = @{}
        foreach ($n in 'OptTabs', 'OptStatus', 'OptScroll', 'PageSchedule', 'PageSpeed', 'PageDownloads', 'PageFolders', 'PageMore', 'NowText', 'StartBox', 'StopBox', 'TableOn', 'TableRows', 'TableButtons', 'OutBox', 'OutLimit', 'OutUnit', 'AnywayButton', 'LimitText', 'LimitQuick', 'SpeedItems', 'SlowItems', 'WhyButton', 'WhyText', 'WatchText', 'FoldersText', 'FoldersButton', 'AskFoldersBox', 'FolderItems', 'TreeOptButton') { $ui[$n] = $w.FindName($n) }
        $script:OptUI = $ui
        foreach ($n in 'TableOn', 'AskFoldersBox') { $ui[$n].SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg') }
        $w.Add_Closing({ param($from, $e) if (-not $script:Leaving) { $e.Cancel = $true; $script:OptWindow.Hide() } })
        $w.Add_PreviewKeyDown({ param($from, $e) if ($e.Key -eq 'Escape') { $script:OptWindow.Hide(); $e.Handled = $true } })
        foreach ($t in @('PageSchedule', 'Schedule'), @('PageSpeed', 'Speed'), @('PageDownloads', 'Downloads'), @('PageFolders', 'Folders'), @('PageMore', 'List, privacy, look')) {
            $b = [System.Windows.Controls.RadioButton]::new(); $b.Style = $script:Window.FindResource('Pill'); $b.GroupName = 'opt'; $b.Content = $t[1]; $b.Tag = $t[0]; $b.IsChecked = $t[0] -eq 'PageSchedule'
            $b.Add_Checked({ foreach ($p in 'PageSchedule', 'PageSpeed', 'PageDownloads', 'PageFolders', 'PageMore') { $script:OptUI[$p].Visibility = if ($p -eq "$($this.Tag)") { 'Visible' } else { 'Collapsed' } }; Set-OptStatus '' $false; $script:OptUI.OptScroll.ScrollToTop() })
            $null = $ui.OptTabs.Children.Add($b)
        }
        # What stood in the side bar
        foreach ($move in @('OptEngine', 'PageDownloads'), @('OptPack', 'PageDownloads'), @('OptList', 'PageMore'), @('OptPrivacy', 'PageMore'), @('OptLook', 'PageMore')) {
            $part = $script:UI[$move[0]]; $script:UI.OptStore.Children.Remove($part); $null = $ui[$move[1]].Children.Add($part)
        }
        $after = [System.Windows.Controls.StackPanel]::new(); foreach ($o in ($PanelSpec | Where-Object { $_.id -eq 'after' }).items) { foreach ($c in New-OptControl $o) { $null = $after.Children.Add($c) } }
        $null = $ui.PageDownloads.Children.Add($after)
        $phone = [System.Windows.Controls.StackPanel]::new(); $phone.Margin = [System.Windows.Thickness]::new(0, 14, 0, 0); foreach ($o in ($PanelSpec | Where-Object { $_.id -eq 'phone' }).items) { foreach ($c in New-OptControl $o) { $null = $phone.Children.Add($c) } }
        $null = $ui.PageDownloads.Children.Add($phone)
        foreach ($o in ($PanelSpec | Where-Object { $_.id -eq 'speed' }).items) { foreach ($c in New-OptControl $o) { $null = $ui.SpeedItems.Children.Add($c) } }
        foreach ($o in ($PanelSpec | Where-Object { $_.id -eq 'slow' }).items) { foreach ($c in New-OptControl $o) { $null = $ui.SlowItems.Children.Add($c) } }
        foreach ($v in 0, 1, 2, 5, 10, 25, 50) { $null = $ui.LimitQuick.Children.Add((New-OptButton $(if ($v) { "$v MB/s" } else { 'No limit' }) $v { $v = $this.Tag; $script:OptUI.LimitText.Text = "$v"; Invoke-OptChange { Set-Limit $v } })) }
        $ui.LimitText.Add_LostKeyboardFocus({ $v = $this.Text; if ($v -ne $script:LimitMBps.ToString([cultureinfo]::InvariantCulture)) { Invoke-OptChange { Set-Limit $v } } })
        $ui.StartBox.Add_LostKeyboardFocus({ $v = $this.Text; if ($v -ne "$($this.Tag)") { $this.Tag = $v; Invoke-OptChange { Set-Moment 'start' $v } } })
        $ui.StopBox.Add_LostKeyboardFocus({ $v = $this.Text; if ($v -ne "$($this.Tag)") { $this.Tag = $v; Invoke-OptChange { Set-Moment 'stop' $v } } })
        $ui.TableOn.Add_Click({ if ($this.IsChecked -and -not $script:OptTable.rows.Count) { Set-OptRows @(New-OptPeriod (0..6) '23:00' '07:00') } else { $script:OptTable.on = [bool]$this.IsChecked; Save-OptTable } })
        $ui.OutBox.Add_SelectionChanged({ if ($script:OptFilling -or -not $this.SelectedItem) { return }; $script:OptTable.outside = "$($this.SelectedItem.Tag)"; Update-OptRows; Save-OptTable })
        $ui.OutLimit.Add_LostKeyboardFocus({ if ("$($script:OptTable.outsideLimit)" -ne $this.Text) { $script:OptTable.outsideLimit = $this.Text.Replace(',', '.'); Save-OptTable } })
        $null = $ui.TableButtons.Children.Add((New-OptButton 'Add a period' $null { Set-OptRows (@($script:OptTable.rows) + (New-OptPeriod (0..6) '23:00' '07:00')) }))
        $null = $ui.TableButtons.Children.Add((New-OptButton 'Nights' $null { Set-OptRows @(New-OptPeriod (0..6) '23:00' '07:00') }))
        $null = $ui.TableButtons.Children.Add((New-OptButton 'Nights and weekends' $null { Set-OptRows @((New-OptPeriod (0..4) '23:00' '07:00'), (New-OptPeriod @(6, 0) '00:00' '00:00')) }))
        $null = $ui.TableButtons.Children.Add((New-OptButton 'Outside working hours' $null { Set-OptRows @((New-OptPeriod (1..5) '18:00' '08:00'), (New-OptPeriod @(6, 0) '00:00' '00:00')) }))
        $ui.AnywayButton.Add_Click({ Invoke-OptChange { Set-Anyway (-not $script:Anyway) } })
        $ui.WhyButton.Add_Click({ if ($script:Job) { Set-OptStatus 'Another task is still running. Wait for it, then try again.' $true; return }; $script:SlowReport = @(); $script:Shared.Extra = Get-SlowFacts; Start-Task 'whyslow' @() })
        $ui.FoldersButton.Add_Click({ Show-Folders; Update-OptNow })
        $ui.TreeOptButton.Add_Click({ $script:OptWindow.Hide(); Show-Tree })
        $ui.AskFoldersBox.Add_Click({ $script:AskFolders = [bool]$this.IsChecked; Save-Config; Set-OptStatus 'Saved.' $false })
    }
    Update-OptFields
    $script:OptWindow.Show(); $null = $script:OptWindow.Activate()
    Update-OptNow
}
function Show-ManagerAfter {
    $how = Get-Opt 'dmAfter'; $open = $script:Manager -and $script:Manager.IsVisible
    if ($how -eq 'never' -or ($how -eq 'auto' -and $open)) { Update-Manager; return }
    Show-Manager
}
# ------------------------------------------------------------ phone remote ------------------------------------------------------------
# The same web page on your phone, for the window as well as for Start Web Page.
#   Phone -> Tailscale (your own private network, encrypted) -> tailscale serve on this PC -> 127.0.0.1 -> this program
# The program itself keeps listening on 127.0.0.1 only; nothing is opened in the firewall or put on the internet.
# A request from a phone needs three things: the right host name, your own Tailscale sign-in (Tailscale writes it into every request
# and removes what a visitor puts there), and the key that this phone got when it was paired with a code from the PC.
$PhonesPath = Join-Path $HOME '.ai-model-downloader-phones'
$script:RemoteOn = $false        # the switch, remembered between runs
$script:RemoteServe = 0          # the port at Tailscale that is ours
$script:Remote = @{ State = 'off'; Text = ''; Link = ''; Host = ''; Login = ''; Url = '' }
$script:RemoteJob = $null
$script:PairCode = $null         # @{ Code; Until; Left }
$script:Phones = $null           # @{ phones = @(...); vapid = @{...} }
$script:PhoneSeen = @{}
$script:PhoneLook = [DateTime]::MinValue
$script:Caller = 'pc'; $script:Phone = $null
$RemotePorts = 8443, 9443, 10443, 11443, 12443

function Get-Hash([string]$Text) { [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Text))).ToLowerInvariant() }
function ConvertTo-B64Url([byte[]]$Bytes) { [Convert]::ToBase64String($Bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_') }
function ConvertFrom-B64Url([string]$Text) { $t = $Text.Replace('-', '+').Replace('_', '/'); , [Convert]::FromBase64String($t + ('=' * ((4 - $t.Length % 4) % 4))) }

# ---- the paired phones. On Windows the file is encrypted for your account on this PC, like the address for alerts.
function Read-Phones {
    if ($script:Phones) { return $script:Phones }
    $data = $null
    if ([IO.File]::Exists($PhonesPath)) {
        try { $data = [System.Net.NetworkCredential]::new('', (ConvertTo-SecureString ([IO.File]::ReadAllText($PhonesPath).Trim()))).Password | ConvertFrom-Json -AsHashtable } catch { Write-Verbose 'Paired phones not readable.' }
    }
    if (-not $data) { $data = @{} }
    $data.phones = @($data.phones | Where-Object { $_ -and "$($_.id)" -and "$($_.hash)" -match '^[0-9a-f]{64}$' })
    $script:Phones = $data
    $data
}
function Save-Phones {
    Write-Safely $PhonesPath (ConvertFrom-SecureString (ConvertTo-SecureString (ConvertTo-Json -InputObject $script:Phones -Depth 6 -Compress) -AsPlainText -Force))
    if (-not $IsWindows) { [IO.File]::SetUnixFileMode($PhonesPath, 'UserRead, UserWrite') }
}
function Test-HasPush { [bool]@((Read-Phones).phones | Where-Object { $_.sub }).Count }
function Find-Phone([string]$Key) {
    if ($Key -notmatch '^[0-9a-f]{64}$') { return }
    $hash = Get-Hash $Key
    foreach ($p in (Read-Phones).phones) { if (Test-SameText $hash $p.hash) { return $p } }
}

# ---- pairing: a code on the PC, good once, for ten minutes and five tries
function New-PairCode {
    $n = [System.Security.Cryptography.RandomNumberGenerator]::GetInt32(0, 100000000)
    $script:PairCode = @{ Code = $n.ToString('00000000'); Until = [DateTime]::UtcNow.AddMinutes(10); Left = 5 }
}
function Get-PairCode { if ($script:PairCode -and $script:PairCode.Left -gt 0 -and [DateTime]::UtcNow -lt $script:PairCode.Until) { $script:PairCode } }
function Add-Phone([string]$Code, [string]$Name) {
    $now = Get-PairCode
    if (-not $now) { throw 'This code is not valid any more. Press New code on the PC and use that one.' }
    if (-not (Test-SameText ($Code -replace '\D', '') $now.Code)) {
        $now.Left--
        throw $(if ($now.Left -gt 0) { "Wrong code. $($now.Left) more $(if ($now.Left -eq 1) { 'try' } else { 'tries' })." } else { 'Wrong code. Press New code on the PC.' })
    }
    $data = Read-Phones
    if ($data.phones.Count -ge 10) { throw 'Ten phones are paired already. Remove one on the PC first.' }
    $script:PairCode = $null
    $key = [Convert]::ToHexString([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant()
    $label = ("$Name" -replace '[^\p{L}\p{Nd} ._()-]', '').Trim(); if (-not $label) { $label = 'Phone' }
    if ($label.Length -gt 40) { $label = $label.Substring(0, 40) }
    $data.phones = @($data.phones) + @{ id = [guid]::NewGuid().ToString('N').Substring(0, 8); name = $label; hash = Get-Hash $key; added = (Get-Date -Format 'yyyy-MM-dd HH:mm') }
    Save-Phones
    $script:Shared.Log.Enqueue("Phone remote: $label is paired now.")
    $key
}
function Remove-Phone([string]$Id) {
    $data = Read-Phones
    $gone = $data.phones | Where-Object { $_.id -eq $Id } | Select-Object -First 1
    if (-not $gone) { return '' }
    $data.phones = @($data.phones | Where-Object { $_.id -ne $Id })
    Save-Phones
    "$($gone.name) is removed. It cannot reach the downloader any more."
}

# ---- Tailscale. The three functions with Tailscale in their name run in a worker, because the program can take its time.
function Find-Tailscale {
    if ($IsWindows) { foreach ($d in $env:ProgramFiles, ${env:ProgramFiles(x86)}) { if ($d) { $p = Join-Path $d 'Tailscale\tailscale.exe'; if ([IO.File]::Exists($p)) { return $p } } } }
    $found = @(Get-Command -Name $(if ($IsWindows) { 'tailscale.exe' } else { 'tailscale' }) -CommandType Application -ErrorAction SilentlyContinue)
    if ($found.Count) { $found[0].Source }
}
# Runs it with a time limit. OnLine gets every line at once, also while it is still waiting for something.
function Invoke-Tailscale([string]$Exe, [string[]]$Arguments, [int]$Seconds = 20, [scriptblock]$OnLine) {
    $info = [System.Diagnostics.ProcessStartInfo]::new($Exe)
    foreach ($a in $Arguments) { $info.ArgumentList.Add($a) }
    $info.UseShellExecute = $false; $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true; $info.RedirectStandardError = $true; $info.RedirectStandardInput = $true
    $info.StandardOutputEncoding = [Text.Encoding]::UTF8; $info.StandardErrorEncoding = [Text.Encoding]::UTF8
    $p = [System.Diagnostics.Process]::Start($info)
    try {
        $p.StandardInput.Close()
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $text = @{ Out = [Text.StringBuilder]::new(); Err = [Text.StringBuilder]::new() }
        $readers = @{ Out = $p.StandardOutput; Err = $p.StandardError }
        $tasks = @{ Out = $p.StandardOutput.ReadLineAsync(); Err = $p.StandardError.ReadLineAsync() }
        $late = $false
        while ($tasks.Out -or $tasks.Err) {
            $some = $false
            foreach ($k in 'Out', 'Err') {
                if (-not $tasks[$k] -or -not $tasks[$k].IsCompleted) { continue }
                $some = $true
                $line = $tasks[$k].Result
                if ($null -eq $line) { $tasks[$k] = $null; continue }
                $null = $text[$k].AppendLine($line)
                if ($OnLine) { & $OnLine $line }
                $tasks[$k] = $readers[$k].ReadLineAsync()
            }
            if ($some) { continue }
            if ($watch.Elapsed.TotalSeconds -gt $Seconds -or $Shared.Closing -or $Shared.Pause) { $late = $true; $p.Kill($true); break }
            Start-Sleep -Milliseconds 50
        }
        $null = $p.WaitForExit(3000)
        @{ Code = $(if ($late) { -1 } else { $p.ExitCode }); Late = $late; Out = $text.Out.ToString(); Err = $text.Err.ToString() }
    }
    finally { $p.Dispose() }
}
# Which of our ports at Tailscale to use: the one from last time, else the first that nobody uses.
function Select-ServePort($Config, [int]$Mine) {
    $used = @{}
    if ($Config -and $Config['TCP']) { foreach ($k in $Config['TCP'].Keys) { $used["$k"] = $true } }
    if ($Mine -and -not $used["$Mine"]) { return $Mine }
    if ($Mine) {
        # Still there from last time: ours only if it leads to this PC and nothing else hangs on it.
        $web = @(if ($Config['Web']) { $Config['Web'].GetEnumerator() | Where-Object { $_.Key -match ":$Mine$" } })
        $to = @($web | ForEach-Object { $_.Value['Handlers'].GetEnumerator() } | ForEach-Object { "$($_.Key) $($_.Value['Proxy'])" })
        if ($to.Count -eq 1 -and $to[0] -match '^/ http://127\.0\.0\.1:\d+$') { return $Mine }
    }
    foreach ($p in $RemotePorts) { if (-not $used["$p"]) { return $p } }
    throw 'Tailscale already uses all the ports that the phone remote could take.'
}
# Hands the page to your own Tailscale network. Result: what the PC shows.
function Connect-Tailscale([int]$Port, [int]$Mine) {
    $exe = Find-Tailscale
    if (-not $exe) { return @{ State = 'problem'; Text = 'Tailscale is not installed on this PC. Install it, sign in, and press Try again. Put the Tailscale app on your phone too, with the same account.'; Link = 'https://tailscale.com/download' } }
    $r = Invoke-Tailscale $exe @('status', '--json', '--peers=false')
    $st = $null; try { $st = $r.Out | ConvertFrom-Json -AsHashtable } catch { Write-Verbose 'No status.' }
    if (-not $st) { return @{ State = 'problem'; Text = "Tailscale does not answer. Open it from the Start menu, then press Try again.$(if ($r.Err.Trim()) { " It said: $(($r.Err.Trim() -split "`n")[0])" })"; Link = '' } }
    if ($st['BackendState'] -ne 'Running') { return @{ State = 'problem'; Text = "Tailscale is installed, but it is $(if ($st['BackendState'] -in 'NeedsLogin', 'NoState') { 'not signed in' } else { 'switched off' }). Click its icon next to the clock, $(if ($st['BackendState'] -in 'NeedsLogin', 'NoState') { 'sign in' } else { 'connect' }), then press Try again."; Link = '' } }
    $self = $st['Self']; $name = "$($self['DNSName'])".TrimEnd('.').ToLowerInvariant()
    $user = if ($st['User']) { $st['User']["$($self['UserID'])"] }
    $login = "$(if ($user) { $user['LoginName'] })"
    if (@($self['Tags'] | Where-Object { $_ }).Count -or $login -notmatch '@' -or $login -eq 'tagged-devices') { return @{ State = 'problem'; Text = 'This PC is a tagged device at Tailscale, so it cannot tell which phone is yours. Sign in to Tailscale on this PC with your own account.'; Link = '' } }
    if ($name -notmatch '^[a-z0-9-]+(\.[a-z0-9-]+)+$') { return @{ State = 'problem'; Text = 'This PC has no name at Tailscale. Switch on MagicDNS on the DNS page of Tailscale, then press Try again.'; Link = 'https://login.tailscale.com/admin/dns' } }

    $r = Invoke-Tailscale $exe @('serve', 'status', '--json')
    $config = @{}; try { $c = $r.Out | ConvertFrom-Json -AsHashtable; if ($c) { $config = $c } } catch { Write-Verbose 'Nothing served yet.' }
    $serve = Select-ServePort $config $Mine
    # The first time, Tailscale asks once whether this network may use HTTPS. It prints a link and waits for your yes.
    $r = Invoke-Tailscale $exe @('serve', '--bg', '--yes', "--https=$serve", "http://127.0.0.1:$Port") 300 {
        param($Line)
        if ($Line -match '(https://login\.tailscale\.com/\S+)') { $Shared.Result = @{ State = 'consent'; Text = 'Tailscale asks once for permission. Open this link, allow HTTPS (Serve), and come back. It goes on by itself.'; Link = $Matches[1] } }
    }
    if ($r.Code -ne 0) {
        $why = (("$($r.Err)`n$($r.Out)" -split "`n") | Where-Object { $_.Trim() } | Select-Object -First 1)
        return @{ State = 'problem'; Text = $(if ($r.Late) { 'Tailscale is still waiting for your permission. Open the link, allow HTTPS (Serve), then press Try again.' } else { "Tailscale said no: $why" }); Link = $(if ($Shared.Result) { "$($Shared.Result.Link)" } else { '' }) }
    }
    $r = Invoke-Tailscale $exe @('serve', 'status', '--json')
    $now = $null; try { $now = $r.Out | ConvertFrom-Json -AsHashtable } catch { Write-Verbose 'No answer.' }
    $handler = if ($now -and $now['Web'] -and $now['Web']["${name}:$serve"]) { $now['Web']["${name}:$serve"]['Handlers']['/'] }
    if (-not $handler -or $handler['Proxy'] -ne "http://127.0.0.1:$Port") { return @{ State = 'problem'; Text = 'Tailscale did not take over the page. Press Try again. If that does not help, update Tailscale.'; Link = 'https://tailscale.com/download' } }
    if ($now['AllowFunnel'] -and $now['AllowFunnel']["${name}:$serve"]) { return @{ State = 'problem'; Text = "Tailscale Funnel is on for port $serve, which would put the page on the internet. Switch it off with:  tailscale funnel --https=$serve off"; Link = '' } }
    # The certificate is made at the first visit. Pay it that visit now, so the phone does not have to wait for it.
    $Shared.Result = @{ State = 'starting'; Text = 'Getting a certificate for this PC. The first time this can take a minute.'; Link = '' }
    try { $null = Invoke-WebRequest -Uri "https://${name}:$serve/" -NoProxy -TimeoutSec 60 -SkipHttpErrorCheck } catch { Write-Verbose 'The phone will ask for it.' }
    @{ State = 'on'; Text = ''; Link = ''; Host = "${name}:$serve"; Login = $login; Url = "https://${name}:$serve/"; Serve = $serve }
}
function Disconnect-Tailscale([int]$Serve) {
    $exe = Find-Tailscale
    if ($exe -and $Serve) { $null = Invoke-Tailscale $exe @('serve', '--yes', "--https=$Serve", 'off') 8 }
}

# ---- the switch
function Start-Remote {
    if ($script:RemoteJob -or -not $script:WebServer) { return }
    $script:Remote = @{ State = 'starting'; Text = 'Connecting with Tailscale...'; Link = ''; Host = ''; Login = ''; Url = '' }
    $shared = New-Shared; $shared.Log = $script:Shared.Log
    $shared.Extra = @{ Port = $script:WebServer.Port; Mine = $script:RemoteServe }
    $script:RemoteJob = New-Worker $shared 'remoteon' @()
}
function Set-Remote([bool]$On) {
    $script:RemoteOn = $On
    Save-Config
    if ($On) { Start-WebServer; if (-not (Get-PairCode)) { New-PairCode }; Start-Remote; return '' }
    Stop-Remote
    if ($script:Window -and $script:WebServer) { $script:WebServer.Listener.Stop(); $script:WebServer = $null }
    'The phone remote is off. Your phone cannot reach this PC any more.'
}
# Also when the program closes: the address must not lead to a port that another program could take over later.
function Stop-Remote([switch]$Wait) {
    if ($script:RemoteJob) { $script:RemoteJob.Shared.Closing = $true; $null = $script:RemoteJob.Handle.AsyncWaitHandle.WaitOne(4000); $script:RemoteJob = $null }
    $was = $script:RemoteServe
    $script:Remote = @{ State = 'off'; Text = ''; Link = ''; Host = ''; Login = ''; Url = '' }
    $script:PairCode = $null
    if (-not $was) { return }
    $shared = New-Shared; $shared.Log = $script:Shared.Log; $shared.Extra = @{ Serve = $was }
    $job = New-Worker $shared 'remoteoff' @()
    if ($Wait) { $null = $job.Handle.AsyncWaitHandle.WaitOne(9000) }
}
# About once a second
function Update-Remote {
    if ($script:RemoteJob) {
        $s = $script:RemoteJob.Shared
        if ($s.Result -and $s.Result.State -ne 'on') { foreach ($k in 'State', 'Text', 'Link') { $script:Remote[$k] = "$($s.Result[$k])" } }
        if ($script:RemoteJob.Handle.IsCompleted) {
            Close-Worker $script:RemoteJob; $script:RemoteJob = $null
            if ($s.Result) { foreach ($k in 'State', 'Text', 'Link', 'Host', 'Login', 'Url') { $script:Remote[$k] = "$($s.Result[$k])" } }
            else { $script:Remote.State = 'problem'; $script:Remote.Text = 'Tailscale could not be reached. Details are in the status log.' }
            if ($script:Remote.State -eq 'on') {
                if ($script:RemoteServe -ne [int]$s.Result.Serve) { $script:RemoteServe = [int]$s.Result.Serve; Save-Config }
                $script:Shared.Log.Enqueue("Phone remote: on, at $($script:Remote.Url)")
            }
            elseif ($script:Remote.State -eq 'problem') { $script:Shared.Log.Enqueue("WARNING: Phone remote: $($script:Remote.Text)") }
        }
    }
    if ($IsWindows -and $script:RemoteOn -ne $script:AwakeOn -or ($script:AwakeOn -and -not (Get-Opt 'phoneAwake'))) {
        $want = $script:RemoteOn -and (Get-Opt 'phoneAwake')
        if ($want -ne $script:AwakeOn -and (Initialize-Native)) { [AiModelDownloader.Native]::KeepAwake($want); $script:AwakeOn = $want }
    }
    Update-AskAlert
}
$script:AwakeOn = $false

# What the PC shows. The code and the picture are only for the PC, never for a phone.
function Get-RemoteView {
    $code = if ($script:Remote.State -eq 'on') { Get-PairCode }
    $link = if ($code) { "$($script:Remote.Url)#pair=$($code.Code)" } else { '' }
    [ordered]@{
        on = $script:RemoteOn; state = $script:Remote.State; text = $script:Remote.Text; link = $script:Remote.Link; url = $script:Remote.Url; login = $script:Remote.Login
        code = "$(if ($code) { $code.Code.Insert(4, ' ') })"; minutes = $(if ($code) { [int][math]::Ceiling(($code.Until - [DateTime]::UtcNow).TotalMinutes) } else { 0 })
        qr = @(if ($link) { Get-QrRows $link })
        phones = @((Read-Phones).phones | ForEach-Object { [ordered]@{ id = $_.id; name = $_.name; added = $_.added; push = [bool]$_.sub; seen = $(if ($script:PhoneSeen[$_.id]) { $script:PhoneSeen[$_.id].ToLocalTime().ToString('HH:mm') } else { '' }) } })
    }
}
function Invoke-RemoteAction([string]$Op, $In) {
    if ($Op -in 'pushon', 'pushoff', 'pushtest', 'forget') {
        if ($script:Caller -ne 'phone') { throw 'This button is for the phone.' }
        switch ($Op) {
            'pushon' { $script:Phone.sub = ConvertTo-PushSub $In.sub; Save-Phones; Start-Alert 'Notifications are on. You get one when a download needs an answer.' $script:Phone.id; return 'Notifications are on.' }
            'pushoff' { $null = $script:Phone.Remove('sub'); Save-Phones; return 'Notifications are off on this phone.' }
            'pushtest' { if (-not $script:Phone.sub) { throw 'Switch notifications on first.' }; if ($script:Alerter) { return 'Still sending the last one.' }; Start-Alert 'This is a test. Notifications work.' $script:Phone.id; return 'Sending a test.' }
            'forget' { $null = Remove-Phone $script:Phone.id; return 'This phone is not paired any more.' }
        }
    }
    if ($script:Caller -ne 'pc') { throw 'Do this at the PC. A phone cannot let other phones in or switch the remote off.' }
    switch ($Op) {
        'remoteon' { return (Set-Remote $true) }
        'remoteoff' { return (Set-Remote $false) }
        'remotecode' { New-PairCode; return 'New code. The old one does not work any more.' }
        'remotedrop' { return (Remove-Phone "$($In.id)") }
    }
}

# ---- notifications that go straight to the paired phones (Web Push). The text is encrypted for the phone (RFC 8291),
# so Apple, Google or Mozilla pass it on without being able to read it.
$PushHosts = '(^|\.)push\.apple\.com$|^fcm\.googleapis\.com$|(^|\.)push\.services\.mozilla\.com$|(^|\.)notify\.windows\.com$'
function ConvertTo-PushSub($Sub) {
    $u = $null
    if (-not [uri]::TryCreate("$($Sub.endpoint)", 'Absolute', [ref]$u) -or $u.Scheme -ne 'https' -or -not $u.IsDefaultPort -or $u.UserInfo -or $u.Host -notmatch $PushHosts -or $u.AbsoluteUri.Length -gt 1500) { throw 'This phone gave an address for notifications that is not known.' }
    $key = ConvertFrom-B64Url "$($Sub.keys.p256dh)"; $auth = ConvertFrom-B64Url "$($Sub.keys.auth)"
    if ($key.Length -ne 65 -or $key[0] -ne 4 -or $auth.Length -ne 16) { throw 'This phone gave a key for notifications that is not valid.' }
    @{ endpoint = $u.AbsoluteUri; p256dh = "$($Sub.keys.p256dh)"; auth = "$($Sub.keys.auth)" }
}
# The key pair that this PC signs its notifications with. Made once.
function Get-Vapid {
    $data = Read-Phones
    if (-not $data.vapid) {
        $ec = [System.Security.Cryptography.ECDsa]::Create([System.Security.Cryptography.ECCurve+NamedCurves]::nistP256)
        try { $p = $ec.ExportParameters($true); $data.vapid = @{ d = ConvertTo-B64Url $p.D; x = ConvertTo-B64Url $p.Q.X; y = ConvertTo-B64Url $p.Q.Y } } finally { $ec.Dispose() }
        Save-Phones
    }
    $data.vapid
}
function Get-VapidPublic { $v = Get-Vapid; ConvertTo-B64Url ([byte[]](, [byte]4 + (ConvertFrom-B64Url $v.x) + (ConvertFrom-B64Url $v.y))) }
function Get-Hmac([byte[]]$Key, [byte[]]$Data) { , [System.Security.Cryptography.HMACSHA256]::HashData($Key, $Data) }
function New-PushBody($Sub, [byte[]]$Text) {
    $theirs = ConvertFrom-B64Url $Sub.p256dh; $auth = ConvertFrom-B64Url $Sub.auth
    $p = [System.Security.Cryptography.ECParameters]::new(); $p.Curve = [System.Security.Cryptography.ECCurve+NamedCurves]::nistP256
    $q = [System.Security.Cryptography.ECPoint]::new(); $q.X = [byte[]]$theirs[1..32]; $q.Y = [byte[]]$theirs[33..64]; $p.Q = $q
    $far = [System.Security.Cryptography.ECDiffieHellman]::Create($p)
    $near = [System.Security.Cryptography.ECDiffieHellman]::Create([System.Security.Cryptography.ECCurve+NamedCurves]::nistP256)
    try {
        $o = $near.ExportParameters($false); $ours = [byte[]](, [byte]4 + $o.Q.X + $o.Q.Y)
        $prk = $near.DeriveKeyFromHmac($far.PublicKey, [System.Security.Cryptography.HashAlgorithmName]::SHA256, $auth)
    }
    finally { $far.Dispose(); $near.Dispose() }
    $say = { param($t) [Text.Encoding]::ASCII.GetBytes($t) }
    $ikm = Get-Hmac $prk ([byte[]]((& $say "WebPush: info`0") + $theirs + $ours + [byte]1))
    $salt = [System.Security.Cryptography.RandomNumberGenerator]::GetBytes(16)
    $prk = Get-Hmac $salt $ikm
    $cek = [byte[]](Get-Hmac $prk ([byte[]]((& $say "Content-Encoding: aes128gcm`0") + [byte]1)))[0..15]
    $nonce = [byte[]](Get-Hmac $prk ([byte[]]((& $say "Content-Encoding: nonce`0") + [byte]1)))[0..11]
    $plain = [byte[]]($Text + [byte]2); $cipher = [byte[]]::new($plain.Length); $tag = [byte[]]::new(16)
    $aes = [System.Security.Cryptography.AesGcm]::new($cek)
    try { $aes.Encrypt($nonce, $plain, $cipher, $tag, $null) } finally { $aes.Dispose() }
    , [byte[]]($salt + [byte[]](0, 0, 16, 0) + [byte]65 + $ours + $cipher + $tag)
}
function Get-VapidHeader([string]$Endpoint) {
    $v = Get-Vapid; $u = [uri]$Endpoint
    $claims = @{ aud = "$($u.Scheme)://$($u.Authority)"; exp = [DateTimeOffset]::UtcNow.AddHours(12).ToUnixTimeSeconds(); sub = 'https://github.com/thecheesypizza/ai-model-downloader' } | ConvertTo-Json -Compress
    $text = "$(ConvertTo-B64Url ([Text.Encoding]::UTF8.GetBytes('{"typ":"JWT","alg":"ES256"}'))).$(ConvertTo-B64Url ([Text.Encoding]::UTF8.GetBytes($claims)))"
    $p = [System.Security.Cryptography.ECParameters]::new(); $p.Curve = [System.Security.Cryptography.ECCurve+NamedCurves]::nistP256; $p.D = ConvertFrom-B64Url $v.d
    $q = [System.Security.Cryptography.ECPoint]::new(); $q.X = ConvertFrom-B64Url $v.x; $q.Y = ConvertFrom-B64Url $v.y; $p.Q = $q
    $ec = [System.Security.Cryptography.ECDsa]::Create($p)
    try { $sign = $ec.SignData([Text.Encoding]::ASCII.GetBytes($text), [System.Security.Cryptography.HashAlgorithmName]::SHA256) } finally { $ec.Dispose() }
    "vapid t=$text.$(ConvertTo-B64Url $sign), k=$(Get-VapidPublic)"
}
# Sends to every paired phone, or to one. Returns how many got it, and which phones took their permission back.
function Send-Push([string]$Text, [string]$Only = '') {
    $sent = 0; $gone = @(); $why = ''
    if ($Text.Length -gt 900) { $Text = $Text.Substring(0, 897) + '...' }
    $body = [Text.Encoding]::UTF8.GetBytes((@{ title = 'AI Model Downloader'; body = $Text } | ConvertTo-Json -Compress))
    foreach ($p in (Read-Phones).phones) {
        if (-not $p.sub -or ($Only -and $p.id -ne $Only)) { continue }
        try {
            $null = ConvertTo-PushSub ([pscustomobject]@{ endpoint = $p.sub.endpoint; keys = [pscustomobject]@{ p256dh = $p.sub.p256dh; auth = $p.sub.auth } })
            $r = Invoke-WebRequest -Uri $p.sub.endpoint -Method Post -Body (New-PushBody $p.sub $body) -ContentType 'application/octet-stream' -TimeoutSec 30 -MaximumRedirection 0 -SkipHttpErrorCheck -Headers @{ 'Content-Encoding' = 'aes128gcm'; TTL = '43200'; Urgency = 'high'; Authorization = Get-VapidHeader $p.sub.endpoint } -SkipHeaderValidation
            if ([int]$r.StatusCode -in 200, 201, 202) { $sent++ } elseif ([int]$r.StatusCode -in 404, 410) { $gone += $p.id } else { $why = "the notification service answered $([int]$r.StatusCode)" }
        }
        catch { $why = $_.Exception.Message }
    }
    @{ Sent = $sent; Gone = $gone; Why = $why }
}
# A phone that switched notifications off in its settings is not asked again.
function Complete-Push($Gone) {
    $some = $false
    foreach ($p in (Read-Phones).phones) { if ($Gone -contains $p.id -and $p.sub) { $null = $p.Remove('sub'); $some = $true } }
    if ($some) { Save-Phones }
}

# ---- "a download needs an answer". Goes out once for every question, when nobody answered it at the PC within ten seconds.
$script:AskTold = ''; $script:AskFrom = @{ Id = ''; At = [DateTime]::MinValue }
function Get-AskText($Pending) {
    if (-not $Pending) { return 'The downloader was opened again and waits until you confirm the folders.' }
    $name = ''
    foreach ($n in @($script:Slots.Keys)) { if ([object]::ReferenceEquals($script:Slots[$n].Shared, $Pending.Shared)) { $name = $n } }
    if ((Get-Opt 'alertNames') -eq 'count') { return 'A download needs an answer.' }
    $ask = ("$($Pending.Ask.Prompt)" -replace '\s*\[(y/N|Y/n)\]', '' -replace '\s*\((suggested|1-)[^)]*\)', '' -replace '\s*e\.g\. \S+', '').Trim()
    "$(if ($name) { "$name needs an answer: " })$ask"
}
function Update-AskAlert {
    $pending = Get-PendingAsk
    $id = if ($pending) { "$($pending.Ask.Id)" } elseif ($script:HoldForFolders -and $script:FoldersDue) { 'folders' } else { '' }
    if ($id -ne $script:AskFrom.Id) { $script:AskFrom = @{ Id = $id; At = [DateTime]::UtcNow } }
    if (-not $id -or $id -eq $script:AskTold) { return }
    if (([DateTime]::UtcNow - $script:AskFrom.At).TotalSeconds -lt 10 -or ([DateTime]::UtcNow - $script:PhoneLook).TotalSeconds -lt 6) { return }    # you are looking at it already
    if (-not (Test-CanAlert) -or -not (Get-Opt 'alertAsk') -or (Test-Quiet) -or $script:Alerter -or $script:Leaving) { return }
    $script:AskTold = $id
    Start-Alert (Get-AskText $pending)
}
# With a phone that gets notifications there is time to answer; without one the old 90 seconds stay.
function Get-AskWait { if ($script:RemoteOn -and (Test-HasPush) -and (Get-Opt 'alertAsk')) { 60 * [int](Get-Opt 'phoneWait') } else { 90 } }

# ---- QR code for the camera of the phone: byte mode, error correction M, versions 1 to 10 (213 characters)
$QrCode = @'
using System; using System.Collections.Generic; using System.Text;
namespace AiModelDownloader {
public static class Qr {
    static readonly int[][] Spec = { null, new[]{10,1,16,0,0}, new[]{16,1,28,0,0}, new[]{26,1,44,0,0}, new[]{18,2,32,0,0}, new[]{24,2,43,0,0}, new[]{16,4,27,0,0}, new[]{18,4,31,0,0}, new[]{22,2,38,2,39}, new[]{22,3,36,2,37}, new[]{26,4,43,1,44} };
    static readonly int[][] Align = { null, new int[0], new[]{6,18}, new[]{6,22}, new[]{6,26}, new[]{6,30}, new[]{6,34}, new[]{6,22,38}, new[]{6,24,42}, new[]{6,26,46}, new[]{6,28,50} };
    static readonly byte[] Exp = new byte[512]; static readonly int[] Log = new int[256];
    static Qr() { int x = 1; for (int i = 0; i < 255; i++) { Exp[i] = (byte)x; Log[x] = i; x <<= 1; if (x > 255) x ^= 0x11D; } for (int i = 255; i < 512; i++) Exp[i] = Exp[i - 255]; }
    static byte[] Check(byte[] data, int n) {
        var g = new byte[] { 1 };
        for (int i = 0; i < n; i++) { var h = new byte[g.Length + 1]; for (int j = 0; j < g.Length; j++) { h[j] ^= g[j]; if (g[j] != 0) h[j + 1] ^= Exp[Log[g[j]] + i]; } g = h; }
        var r = new byte[data.Length + n]; Array.Copy(data, r, data.Length);
        for (int i = 0; i < data.Length; i++) if (r[i] != 0) { int f = Log[r[i]]; for (int j = 0; j < g.Length; j++) if (g[j] != 0) r[i + j] ^= Exp[Log[g[j]] + f]; }
        var e = new byte[n]; Array.Copy(r, data.Length, e, 0, n); return e;
    }
    public static string[] Rows(string text) {
        var raw = Encoding.UTF8.GetBytes(text); int v = 1, room = 0;
        for (; v <= 10; v++) { var s = Spec[v]; room = s[1] * s[2] + s[3] * s[4]; if (4 + (v < 10 ? 8 : 16) + raw.Length * 8 <= room * 8) break; }
        if (v > 10) throw new ArgumentException("Too long for a QR code.");
        var bits = new List<bool>(); Action<int, int> put = (val, len) => { for (int i = len - 1; i >= 0; i--) bits.Add(((val >> i) & 1) == 1); };
        put(4, 4); put(raw.Length, v < 10 ? 8 : 16); foreach (var b in raw) put(b, 8);
        for (int i = 0; i < 4 && bits.Count < room * 8; i++) bits.Add(false);
        while (bits.Count % 8 != 0) bits.Add(false);
        for (int k = 0; bits.Count < room * 8; k++) put(k % 2 == 0 ? 0xEC : 0x11, 8);
        var all = new byte[room]; for (int i = 0; i < bits.Count; i++) if (bits[i]) all[i / 8] |= (byte)(0x80 >> (i % 8));
        var sp = Spec[v]; var D = new List<byte[]>(); var E = new List<byte[]>(); int at = 0;
        for (int i = 0; i < sp[1] + sp[3]; i++) { int len = i < sp[1] ? sp[2] : sp[4]; var d = new byte[len]; Array.Copy(all, at, d, 0, len); at += len; D.Add(d); E.Add(Check(d, sp[0])); }
        var line = new List<byte>();
        for (int i = 0; i < Math.Max(sp[2], sp[4]); i++) foreach (var d in D) if (i < d.Length) line.Add(d[i]);
        for (int i = 0; i < sp[0]; i++) foreach (var e in E) line.Add(e[i]);

        int n = 17 + 4 * v; var m = new bool[n, n]; var fix = new bool[n, n];
        Action<int, int, bool> set = (r, c, on) => { if (r >= 0 && c >= 0 && r < n && c < n) { m[r, c] = on; fix[r, c] = true; } };
        foreach (var p in new[] { new[] { 0, 0 }, new[] { 0, n - 7 }, new[] { n - 7, 0 } })
            for (int r = -1; r <= 7; r++) for (int c = -1; c <= 7; c++) { int q = Math.Max(Math.Abs(r - 3), Math.Abs(c - 3)); set(p[0] + r, p[1] + c, q != 2 && q != 4); }
        for (int i = 8; i < n - 8; i++) { set(6, i, i % 2 == 0); set(i, 6, i % 2 == 0); }
        var A = Align[v];
        foreach (var r in A) foreach (var c in A) { if ((r == 6 && c == 6) || (r == 6 && c == n - 7) || (r == n - 7 && c == 6)) continue; for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) set(r + y, c + x, Math.Max(Math.Abs(y), Math.Abs(x)) != 1); }
        if (v >= 7) { int rem = v; for (int i = 0; i < 12; i++) rem = (rem << 1) ^ ((rem >> 11) * 0x1F25); int info = v << 12 | rem; for (int i = 0; i < 18; i++) { bool on = ((info >> i) & 1) == 1; set(i / 3, n - 11 + i % 3, on); set(n - 11 + i % 3, i / 3, on); } }
        for (int i = 0; i < 9; i++) { if (!fix[8, i]) set(8, i, false); if (!fix[i, 8]) set(i, 8, false); if (i < 8) { set(8, n - 1 - i, false); set(n - 1 - i, 8, false); } }
        set(n - 8, 8, true);
        int k2 = 0, total = line.Count * 8;
        for (int right = n - 1; right >= 1; right -= 2) { if (right == 6) right = 5; for (int t = 0; t < n; t++) for (int j = 0; j < 2; j++) { int c = right - j; bool up = ((right + 1) & 2) == 0; int r = up ? n - 1 - t : t; if (!fix[r, c] && k2 < total) { m[r, c] = ((line[k2 / 8] >> (7 - k2 % 8)) & 1) == 1; k2++; } } }
        bool[,] best = null; int least = int.MaxValue;
        for (int mask = 0; mask < 8; mask++) {
            var w = (bool[,])m.Clone();
            for (int r = 0; r < n; r++) for (int c = 0; c < n; c++) if (!fix[r, c] && Flip(mask, r, c)) w[r, c] = !w[r, c];
            int data = 0 << 3 | mask, rem = data; for (int i = 0; i < 10; i++) rem = (rem << 1) ^ ((rem >> 9) * 0x537); int f = (data << 10 | rem) ^ 0x5412;
            for (int i = 0; i <= 5; i++) w[i, 8] = Bit(f, i); w[7, 8] = Bit(f, 6); w[8, 8] = Bit(f, 7); w[8, 7] = Bit(f, 8); for (int i = 9; i < 15; i++) w[8, 14 - i] = Bit(f, i);
            for (int i = 0; i < 8; i++) w[8, n - 1 - i] = Bit(f, i); for (int i = 8; i < 15; i++) w[n - 15 + i, 8] = Bit(f, i);
            int s = Score(w, n); if (s < least) { least = s; best = w; }
        }
        var rows = new string[n]; for (int r = 0; r < n; r++) { var b = new StringBuilder(); for (int c = 0; c < n; c++) b.Append(best[r, c] ? '1' : '0'); rows[r] = b.ToString(); }
        return rows;
    }
    static bool Bit(int f, int i) { return ((f >> i) & 1) == 1; }
    static bool Flip(int k, int r, int c) {
        switch (k) { case 0: return (r + c) % 2 == 0; case 1: return r % 2 == 0; case 2: return c % 3 == 0; case 3: return (r + c) % 3 == 0; case 4: return (r / 2 + c / 3) % 2 == 0; case 5: return r * c % 2 + r * c % 3 == 0; case 6: return (r * c % 2 + r * c % 3) % 2 == 0; default: return ((r + c) % 2 + r * c % 3) % 2 == 0; }
    }
    static int Score(bool[,] w, int n) {
        int s = 0, dark = 0;
        for (int a = 0; a < n; a++) for (int way = 0; way < 2; way++) {
            int run = 0; bool last = false; int pat = 0;
            for (int b = 0; b < n; b++) { bool on = way == 0 ? w[a, b] : w[b, a]; if (b > 0 && on == last) { run++; if (run == 5) s += 3; else if (run > 5) s++; } else { run = 1; last = on; } pat = (pat << 1 | (on ? 1 : 0)) & 0x7FF; if (b >= 10 && (pat == 0x5D0 || pat == 0x05D)) s += 40; }
        }
        for (int r = 0; r < n; r++) for (int c = 0; c < n; c++) { if (w[r, c]) dark++; if (r < n - 1 && c < n - 1 && w[r, c] == w[r + 1, c] && w[r, c] == w[r, c + 1] && w[r, c] == w[r + 1, c + 1]) s += 3; }
        return s + Math.Abs(dark * 20 - n * n * 10) / (n * n) * 10;
    }
}
}
'@
$script:QrLast = @{ Text = ''; Rows = @() }
function Get-QrRows([string]$Text) {
    if ($script:QrLast.Text -eq $Text) { return $script:QrLast.Rows }
    if (-not ('AiModelDownloader.Qr' -as [type])) { Add-Type -TypeDefinition $QrCode -ErrorAction Stop }
    $script:QrLast = @{ Text = $Text; Rows = [AiModelDownloader.Qr]::Rows($Text) }
    $script:QrLast.Rows
}

# ------------------------------------------------------------ add a download by its link ------------------------------------------------------------
# A page on Hugging Face or GitHub, or a direct link to a file. The PC looks up what is there, you choose, and it joins the queue.
$LinksPath = Join-Path $HOME '.ai-model-downloader-links.json'
$LinkCategory = 'Added by link'
$script:Linker = $null
$script:LinkView = $null

# What a link means: @{ Source; File; Name }. Throws a sentence that helps when it cannot be used.
function ConvertFrom-Link([string]$Text) {
    $t = "$Text".Trim().Trim('<', '>', '"', "'")
    if ($t -match '^[A-Za-z0-9][\w.-]*/[A-Za-z0-9][\w.-]*$') { $t = "$HF/$t" }
    elseif ($t -match '^(huggingface\.co|hf\.co|github\.com|www\.)' ) { $t = "https://$t" }
    $u = $null
    if ($t.Length -gt 2000 -or $t -match '\s' -or -not [uri]::TryCreate($t, 'Absolute', [ref]$u)) { throw 'That is not a link. Copy the whole address, starting with https://' }
    if ($u.Scheme -ne 'https') { throw 'Only links that start with https:// are accepted.' }
    if ($u.UserInfo) { throw 'Links with a user name or password in them are not accepted.' }
    if ($u.HostNameType -in 'IPv4', 'IPv6') { throw 'Links to a bare IP address are not accepted.' }
    if ($u.Host -notmatch '\.' -or $u.Host -match '(^|\.)(localhost|local|internal|lan)$') { throw 'Only links to the internet are accepted.' }
    $parts = @($u.AbsolutePath.Trim('/') -split '/' | Where-Object { $_ } | ForEach-Object { [uri]::UnescapeDataString($_) })
    $ok = '^[A-Za-z0-9][\w.-]*$'
    if ($u.Host -in 'huggingface.co', 'www.huggingface.co', 'hf.co') {
        $kind = ''
        if ($parts.Count -and $parts[0] -eq 'datasets') { $kind = 'data:'; $parts = @($parts | Select-Object -Skip 1) }
        elseif ($parts.Count -and $parts[0] -in 'spaces', 'collections', 'papers', 'docs', 'blog', 'models', 'posts', 'organizations') { throw 'That page is not a model or a dataset. Open the model itself and copy that link.' }
        if ($parts.Count -lt 2 -or $parts[0] -notmatch $ok -or $parts[1] -notmatch $ok) { throw 'That link shows a maker or a list. Open one model and copy that link.' }
        $file = ''
        if ($parts.Count -ge 5 -and $parts[2] -in 'blob', 'resolve', 'raw') { $file = $parts[4..($parts.Count - 1)] -join '/' }
        elseif ($parts.Count -ge 5 -and $parts[2] -eq 'tree') { $file = ($parts[4..($parts.Count - 1)] -join '/') + '/' }
        return @{ Source = "$kind$($parts[0])/$($parts[1])"; File = $file; Name = $parts[1] }
    }
    if ($u.Host -in 'github.com', 'www.github.com' -and -not ($parts.Count -ge 6 -and $parts[2] -eq 'releases' -and $parts[3] -eq 'download') -and -not ($parts.Count -ge 4 -and $parts[2] -in 'archive', 'raw')) {
        if ($parts.Count -lt 2 -or $parts[0] -notmatch $ok -or $parts[1] -notmatch $ok) { throw 'That link shows a maker or a list. Open one project and copy that link.' }
        return @{ Source = "gh:$($parts[0])/$($parts[1] -replace '\.git$', '')"; File = ''; Name = $parts[1] -replace '\.git$', '' }
    }
    if (-not $parts.Count -or $parts[-1] -notmatch '\.\w{1,12}$') { throw 'That looks like a web page, not a file. Copy the link of the download button itself.' }
    $clean = $u.GetComponents('SchemeAndServer, PathAndQuery', 'UriEscaped')
    if ($clean -match '["'']') { throw 'That link has a quotation mark in it, which cannot be used.' }
    @{ Source = "file:$clean"; File = ''; Name = $parts[-1] }
}
# A name as a pattern that matches only itself
function ConvertTo-Pattern([string]$Path) { if ($Path -match ';') { throw "This file name cannot be used: $Path" }; [WildcardPattern]::Escape($Path) }

# The choices of a Hugging Face page. GGUF files that belong together (parts of one size) are one choice.
function Get-HfChoices($Files, [string]$Wanted, [double]$Vram) {
    $all = @($Files | Where-Object { $_.path -ne '.gitattributes' })
    $sum = { param($x) [long]($x | Measure-Object size -Sum).Sum }
    $rows = [System.Collections.Generic.List[object]]::new()
    $rows.Add([pscustomobject]@{ label = 'Everything on the page'; files = ''; size = (& $sum $all); count = $all.Count; tick = $false; alone = $true; kind = 'all' })
    if ($Wanted) {
        $hit = @($all | Where-Object { if ($Wanted.EndsWith('/')) { $_.path.StartsWith($Wanted) } else { $_.path -ceq $Wanted } })
        if ($hit.Count) {
            $rows.Insert(0, [pscustomobject]@{ label = $Wanted; files = $(if ($Wanted.EndsWith('/')) { "$(ConvertTo-Pattern $Wanted)*" } else { ConvertTo-Pattern $Wanted }); size = (& $sum $hit); count = $hit.Count; tick = $true; alone = $false; kind = 'wanted' })
        }
    }
    $weights = @($all | Where-Object { $_.path -match '\.(gguf|safetensors|ckpt|pth|pt|bin|onnx|llamafile|task|litertlm|zip|7z|parquet)$' -and [long]$_.size -gt 20MB })
    $groups = [ordered]@{}
    foreach ($f in $weights) {
        $key = $f.path -replace '-\d{5}-of-\d{5}(?=\.\w+$)', '-*'
        if (-not $groups.Contains($key)) { $groups[$key] = [System.Collections.Generic.List[object]]::new() }
        $groups[$key].Add($f)
    }
    $gguf = @($groups.Keys | Where-Object { $_ -match '\.gguf$' }).Count
    if ($groups.Count -gt 1 -or $gguf) {
        foreach ($k in $groups.Keys) {
            $g = $groups[$k]
            if ($Wanted -and @($g | Where-Object { $_.path -ceq $Wanted }).Count -and $g.Count -eq 1) { continue }
            $pattern = ($g | ForEach-Object { $_.path } | Select-Object -First 1)
            $pattern = if ($g.Count -gt 1) { (ConvertTo-Pattern ($pattern -replace '-\d{5}-of-\d{5}(?=\.\w+$)', '-<>')).Replace('<>', '*-of-*') } else { ConvertTo-Pattern $pattern }
            $rows.Add([pscustomobject]@{ label = ($k -replace '-\*(?=\.)', ''); files = $pattern; size = (& $sum $g); count = $g.Count; tick = $false; alone = $false; kind = $(if ($k -match '(?i)mmproj') { 'eyes' } elseif ($k -match '\.gguf$') { 'gguf' } else { 'part' }) })
        }
    }
    if (-not @($rows | Where-Object { $_.tick }).Count) {
        $sizes = @($rows | Where-Object { $_.kind -eq 'gguf' } | Sort-Object size)
        if ($sizes.Count) {
            # The largest that leaves room in the video memory, else a medium one
            $best = if ($Vram -gt 0) { $sizes | Where-Object { $_.size -le $Vram * 0.88e9 } | Select-Object -Last 1 }
            if (-not $best) { $best = $sizes | Where-Object { $_.label -match '(?i)Q4_K_M' } | Select-Object -First 1 }
            if (-not $best) { $best = $sizes[0] }
            $best.tick = $true
            $eyes = @($rows | Where-Object { $_.kind -eq 'eyes' }); $eye = @($eyes | Where-Object { $_.label -match '(?i)f16' -and $_.label -notmatch '(?i)bf16' }) + $eyes | Select-Object -First 1
            if ($eye) { $eye.tick = $true }
        }
        else { $rows[0].tick = $true }
    }
    $rows | Select-Object -First 80
}
# Runs in a worker
function Read-Link($Link) {
    $vram = [double]"$($script:Hw.vramGB)"
    $out = @{ source = $Link.Source; name = $Link.Name; license = ''; use = ''; gated = $false; kind = 'model'; choices = @(); note = '' }
    if ($Link.Source.StartsWith('gh:')) {
        $release = Get-GitHubRelease $Link.Source.Substring(3)
        $out.kind = 'software'; $out.use = 'From GitHub'; $out.license = 'See the page'
        $best = @(if ($release) { Select-WindowsFile $release.assets })
        $rows = @(foreach ($a in @(if ($release) { $release.assets })) { [pscustomobject]@{ label = "$($a.name)"; files = ConvertTo-Pattern "$($a.name)"; size = [long]$a.size; count = 1; tick = $best -contains $a.name; alone = $false; kind = 'part' } })
        $rows += [pscustomobject]@{ label = 'Source code (zip)'; files = '@source'; size = 0L; count = 1; tick = -not $best.Count; alone = $false; kind = 'part' }
        $out.choices = $rows
        $out.note = if ($release) { "Newest release: $($release.tag_name)" } else { 'This project has no releases, only its source code.' }
        return $out
    }
    if ($Link.Source.StartsWith('file:')) {
        $url = $Link.Source.Substring(5)
        $r = Invoke-WebRequest -Uri $url -Method Head -TimeoutSec 60 -UserAgent 'Mozilla/5.0 ai-model-downloader'
        if ("$(@($r.Headers['Content-Type'])[0])" -match '^text/html') { throw 'That address opens a web page, not a file. Copy the link of the download button itself.' }
        $file = Get-FilePlan $url
        $out.name = $file.path; $out.kind = $(if ($file.path -match '(?i)\.(exe|msi|zip|7z|iso|deb|appimage)$') { 'software' } else { 'model' }); $out.use = "From $(([uri]$url).Host)"; $out.license = 'See the page'
        $out.choices = @([pscustomobject]@{ label = $file.path; files = ''; size = [long]$file.size; count = 1; tick = $true; alone = $true; kind = 'all' })
        $out.note = 'There is no published checksum for a link like this, so only its size can be checked.'
        return $out
    }
    $repo = $Link.Source -replace '^data:', ''; $type = if ($Link.Source.StartsWith('data:')) { 'datasets' } else { 'models' }
    try { $info = (Invoke-Hf "$HF/api/$type/$repo").Content | ConvertFrom-Json -AsHashtable }
    catch { if ("$($_.Exception.Message)" -match '40[14]') { throw 'There is no such page on Hugging Face, or it is private.' }; throw }
    $files = @(Get-HfTree $repo $(if ($info['sha']) { $info['sha'] } else { 'main' }) $type)
    if (-not $files.Count) { throw 'There are no files on that page.' }
    $out.gated = "$($info['gated'])" -notin '', 'False'
    $tag = @($info['tags'] | Where-Object { $_ -like 'license:*' })[0]; $out.license = if ($tag) { "$tag".Substring(8) } else { 'See the page' }
    $out.use = if ($type -eq 'datasets') { 'Dataset' } elseif ($info['pipeline_tag']) { "$($info['pipeline_tag'])".Replace('-', ' ') } else { 'Model' }
    $out.kind = if ($type -eq 'datasets') { 'knowledge' } else { 'model' }
    $out.choices = @(Get-HfChoices $files $Link.File $vram)
    if ($out.gated) { $out.note = 'The maker wants you to accept the terms on its page first. You will be asked for your Hugging Face token.' }
    $out
}
function Start-Link([string]$Text) {
    $link = ConvertFrom-Link $Text
    if ($script:Linker) { $script:Linker.Shared.Closing = $true; $script:Linker = $null }
    $shared = New-Shared; $shared.Log = $script:Shared.Log; $shared.Token = $script:Shared.Token; $shared.Extra = @{ Link = $link }
    $script:LinkView = @{ id = [guid]::NewGuid().ToString('N').Substring(0, 12); state = 'busy'; name = $link.Name; text = 'Looking up what is there...' }
    $script:Linker = New-Worker $shared 'link' @()
}
# True = there is something new to show
function Update-Link {
    if (-not $script:Linker -or -not $script:Linker.Handle.IsCompleted) { return $false }
    $r = $script:Linker.Shared.Result
    Close-Worker $script:Linker; $script:Linker = $null
    if (-not $script:LinkView) { return $false }
    if ($r -and $r.choices) { $script:LinkView += @{ data = $r }; $script:LinkView.state = 'ready'; $script:LinkView.name = $r.name; $script:LinkView.text = $r.note }
    else { $script:LinkView.state = 'error'; $script:LinkView.text = $(if ($r -and $r.error) { "$($r.error)" } else { 'It could not be looked up. Try again.' }) }
    $true
}
function Get-LinkView {
    $v = $script:LinkView; if (-not $v) { return }
    $i = 0
    [ordered]@{ id = $v.id; state = $v.state; name = $v.name; text = $v.text; use = "$($v.data.use)"; license = "$($v.data.license)"
        choices = @(foreach ($c in @($v.data.choices | Where-Object { $_ })) { [ordered]@{ n = $i; label = $c.label; size = $c.size; count = $c.count; tick = $c.tick; alone = $c.alone; fit = $(if ($c.kind -eq 'gguf' -and [double]"$($script:Hw.vramGB)" -gt 0) { if ($c.size -le [double]$script:Hw.vramGB * 0.88e9) { 'gpu' } else { 'big' } } else { '' }) }; $i++ }) }
}
function Add-Link([string]$Id, $Picks) {
    $v = $script:LinkView
    if (-not $v -or $v.id -ne $Id -or $v.state -ne 'ready') { throw 'Paste the link again.' }
    $all = @($v.data.choices); $picked = @(foreach ($n in @($Picks)) { if ($null -ne ($n -as [int]) -and [int]$n -ge 0 -and [int]$n -lt $all.Count) { $all[[int]$n] } })
    if (-not $picked.Count) { throw 'Choose at least one.' }
    $whole = @($picked | Where-Object { $_.alone })
    if ($whole.Count) { $picked = @($whole[0]) }
    $files = @($picked | ForEach-Object { $_.files } | Where-Object { $_ }) -join ';'
    $same = $script:Models | Where-Object { $_.Source -eq $v.data.source -and "$($_.Files)" -eq $files } | Select-Object -First 1
    if ($same) { $name = $same.Name }
    else {
        $size = [double]($picked | Measure-Object size -Sum).Sum
        $name = "$($v.data.name)"
        $main = @($picked | Where-Object { $_.kind -ne 'eyes' })
        if (-not $whole.Count -and $main.Count -eq 1 -and -not $v.data.source.StartsWith('gh:')) { $stem = ($main[0].label.TrimEnd('/') -split '/')[-1] -replace '\.\w+$', ''; $name = if ($stem -match [regex]::Escape(($name -replace '(?i)-gguf$', ''))) { $stem } else { "$name $stem" } }
        if ($name.Length -gt 110) { $name = $name.Substring(0, 110) }
        $used = [System.Collections.Generic.HashSet[string]]::new([string[]]@($script:Models | ForEach-Object { Get-SafeName $_.Name }), [StringComparer]::OrdinalIgnoreCase)
        $base = $name; for ($i = 2; $used.Contains((Get-SafeName $name)); $i++) { $name = "$base ($i)" }
        $gb = if ($size -gt 0) { [math]::Max(0.001, $size / 1e9).ToString('0.###', [cultureinfo]::InvariantCulture) } else { '-' }
        $entry = ConvertTo-KeptModel @{ Name = $name; Set = 'Extra'; GB = $gb; Use = $v.data.use; License = $v.data.license; Source = $v.data.source; Files = $files; Warn = $(if ($v.data.gated) { 'gated' } else { '' }); Category = $LinkCategory; Kind = $v.data.kind; Dl30 = -1; DlAll = -1; Likes = -1; Released = '' }
        if (-not $entry) { throw 'This download has a name that cannot be used.' }
        $list = @(Read-LinkFile) + $entry
        Write-Safely $LinksPath (ConvertTo-Json -InputObject @{ models = @($list) } -Depth 4)
        Import-Links
    }
    $script:LinkView = $null
    $script:ListVersion++
    $null = Add-Downloads @($name)
    "$name is in the queue."
}
function Read-LinkFile {
    if (-not [IO.File]::Exists($LinksPath)) { return }
    try { foreach ($x in ([IO.File]::ReadAllText($LinksPath) | ConvertFrom-Json).models) { $m = ConvertTo-KeptModel $x; if ($m) { $m.Category = $LinkCategory; if ($m.Kind -notin 'model', 'software', 'knowledge') { $m.Kind = 'model' }; $m } } } catch { Write-Verbose 'Own links not readable.' }
}
# Numbers 15001 to 18999. They are made again at every start; everything else goes by name.
function Import-Links {
    $script:Models = @($script:Models | Where-Object { $_.Category -ne $LinkCategory })
    foreach ($n in @($ByNo.Keys | Where-Object { $_ -gt 15000 -and $_ -lt 19000 -and $ByNo[$_].Category -eq $LinkCategory })) { $ByNo.Remove($n) }
    $own = @(Read-LinkFile); if (-not $own.Count) { return }
    $names = [System.Collections.Generic.HashSet[string]]::new([string[]]@($script:Models | ForEach-Object { Get-SafeName $_.Name }), [StringComparer]::OrdinalIgnoreCase)
    $no = 15001
    $own = @(foreach ($m in $own) { if (-not $names.Add((Get-SafeName $m.Name)) -or $no -ge 19000) { continue }; while ($ByNo.ContainsKey($no)) { $no++ }; $m.No = $no; $ByNo[$no] = $m; $m })
    $script:Models = @($script:Models) + $own
}

# ---- what a phone needs to put the page on its Home Screen
$PhoneIcon = 'iVBORw0KGgoAAAANSUhEUgAAAMAAAADACAMAAABlApw1AAAAkFBMVEX////+///t8vxokeNLjP5KivxJifpIh/lHhvdHhfZGhPVFg/NEgfFDgPBCfu5Bfe1AfOw/e+o/eeg+eOc9d+Y8duQ7c+I5cd84cN43btw2bNo1a9g0adYzadUzaNQyZtMxZdEwZNAvYs4uYMwtXsosXcgqXckqW8YqWsUpWcQpWMMoV8EnVsAmVb8mVL4hVcY2oDXbAAAFWklEQVR42u3a6XqjNhgFYJCmmQbjjU0sjtk8TKcb9393Bew8sUEiSOiDqNb5kR9RjM6L5MQBjG+Kx9AADXh2wG+KRwM04OkBL4pHAzTg6QHfFY8GaMDTA35XPBqgAXMBr4pHA1YHWIpHAzRgLmADGOt1Y9vtV8AAAixrf7BfXqzDYWOpCLC2e4y64M3eUg9g7V+QcQvCB9UAttWcfsO8xTDxwbKBADZINtvm/JvvK9AQmjWAmQkKcLjr3wrQy3ajEGBzwPf9G4GBj0oBjqgHMJGt1BbaDgDmtz0MYAsQe/faA3R7yIaYSwMYBMUB9lH1FVgQsIMIHbCFmAoGsKMBXA3QgHkAD2QmYw+RnUcFQEylAasDDhDZ0wEQU2kAB2CvATTAESIHOgBiqgUB/kEDFgMc/f8jIDhqAA3gQOQYUAEQU8EAHA14IoALETrAgZhKA1YHeBBxCQVAXIipZgJcdy7AddcDuI7n+57jiAPYR5gO8EXjeWHo73Zu89UdjNEAoctxhMkRBrgBeb8R7xFXBDB6BHCAG+7ubsRHXg8Q0gAexxGgAV74eCO+d3YnAAZH8BYFBLvejfj4UfApwCP9IwgKBAFh/0Y8jlwegEec/hH2wYKAcHAjvreLaYDobrzXfzDOAQgE4sfDfgjH/scP0AEfw85g3ETN9wW6CAGCwUednmAcQOnfvp1tshTAD4YFHgWjAD90hy9/XCLoFSAOtcGdIGID6P3bH4iX20I+vcKHgAa4jjH6N3sIh8FigBiZtA4fAiqgGwk9en8D+WQxgB9jWok7ARPA6N++NA6WWwESoHEBCxD6jBc2OygSAxCRBDE2TZYgafYCAxAx+rfDSSBURQxAggQbBlvAeBNHzPPfbiCyJKAVoBFBTAOw908zKNhDGECCtzEBbQXeRvqnZHHAuCCn/SEb6R+sABgVDB85MzFIf2KE4hkTDD+tjfWfUWIOYEww8Zuz+88DhOSNvTEm9yfheoCQpAzBpEjoPxfAXoOF+s8GROJrIKV/aERzIypo++dk9vTzAYICSf1lAIQEsvpLAQgIuv5h9FUAUcgpkNc/MmIp4RNc+8uZWRIgDvPpgq5/FH8tQBxNFkjtLw8wWdD2L6T1lwiYKJDcPzYSeZkiuPaXOKlMwARB1z9OvirgU4H8/pIBnwik7x/5gCQu2IK2fxVLntA4SQ5bcO0vez7pAKYApj8A4JRQBV3/5KQCgCqA6g8CoAjA+sMAzkmJH29CXfufIQBnkCQVvru41Z7/OoGZCQjQCYzuLk73NAoqTm9qAc6nZhe9X2M0cXEG6g8HaATNA1ntCiDkVGCzAALSU1adfYydpCpO5xQMkMLlfErzsizSpj5cIAGtoVuLVF0AfDRgdUCmeDRAA+YCcu6kaV4UeSq3x/WYKX8bbkCWVXWRJFklOddj5hk0ICur2zPzEMF5lcICsipGBmAQrjNIQFbdPTMPkeZfB04BD6DIy2TGgwVTb35UWcEDKHhSAffvHgI/lTyVeAB5haH7d9cv6gwKUFMf2JW+BEUJBChKtMAKmCapgACX0wKAbg/xAMrJKarlANNbcQDKS7EIwPQrIECxyJvYQPmlhAIs8msU8ewgLkB5KRf4Q2YGFU8n48KRsmY8dS/1o0Rd8nTiArSC2zVnoLPP3Z8T0ArQbSqAj6Ltdez6AgpoBOfumjPICiAc1Jx9uAGXsqovMQZJUNSc+0cE0BAuP2uQ/KpK/jYCgB+XrxTjh+LRAA3QANUBPxWPBmjAXMAfikcDVgf8UjwasDrgT8WjARowF/CX4tGA1QF/Kx4N0IC5gH8UjwasDvhX8WjA2vkP4iCEi1ajlmIAAAAASUVORK5CYII='
$PhoneWorker = @'
// Shows notifications, and keeps a copy of the page so that it still opens when the PC is off.
const COPY='aimd-page';
self.addEventListener('install',()=>self.skipWaiting());
self.addEventListener('activate',e=>e.waitUntil(self.clients.claim()));
self.addEventListener('fetch',e=>{
  if(e.request.mode!=='navigate'||new URL(e.request.url).pathname!=='/')return;
  e.respondWith((async()=>{
    const copies=await caches.open(COPY),old=await copies.match('/');
    const fresh=fetch(e.request).then(r=>{if(r.ok){copies.put('/',r.clone());return r}throw new Error('closed')});
    if(!old)return fresh;
    return Promise.race([fresh.catch(()=>old),new Promise(done=>setTimeout(()=>done(old),4000))])})())});
self.addEventListener('push',e=>{let d={};try{d=e.data.json()}catch{}
  e.waitUntil(self.registration.showNotification(d.title||'AI Model Downloader',{body:d.body||'Open the remote to see it.',icon:'/icon.png'}))});
self.addEventListener('notificationclick',e=>{e.notification.close();
  e.waitUntil((async()=>{const all=await self.clients.matchAll({type:'window',includeUncontrolled:true});if(all.length)return all[0].focus();return self.clients.openWindow('/')})())});
'@
function Get-PhoneManifest([string]$Key) {
    # The key travels in the start address, because a Home Screen app on an iPhone does not share the memory of Safari.
    ConvertTo-Json -Compress -Depth 4 ([ordered]@{ name = 'AI Model Downloader'; short_name = 'Downloader'; id = '/'; start_url = "/#key=$Key"; scope = '/'; display = 'standalone'; background_color = '#151A23'; theme_color = '#1B2029'
            icons = @([ordered]@{ src = '/icon.png'; sizes = '192x192'; type = 'image/png' }) })
}
# ---- the phone remote and "add by link" in the window
$RemoteXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Phone remote" Width="560" Height="720" MinWidth="440" MinHeight="420"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13">
  <DockPanel Margin="16">
    <TextBlock x:Name="RemStatus" DockPanel.Dock="Bottom" TextWrapping="Wrap" FontWeight="SemiBold" Margin="0,10,0,0" MinHeight="20"/>
    <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
      <StackPanel Margin="0,0,10,0">
        <TextBlock x:Name="RemState" FontSize="17" FontWeight="SemiBold" TextWrapping="Wrap"/>
        <TextBlock x:Name="RemText" TextWrapping="Wrap" Margin="0,6,0,8"/>
        <WrapPanel>
          <Button x:Name="RemSwitch" Margin="0,0,8,6"/>
          <Button x:Name="RemAgain" Content="Try again" Margin="0,0,8,6"/>
          <Button x:Name="RemLink" Content="Open the link" Margin="0,0,8,6"/>
        </WrapPanel>
        <StackPanel x:Name="RemPair" Visibility="Collapsed">
          <TextBlock Style="{DynamicResource SideHeading}" Text="Pair a phone"/>
          <TextBlock TextWrapping="Wrap" Margin="0,4,0,8" Text="1. Install Tailscale on the phone, sign in with the same account and switch it on.&#x0a;2. Point the camera of the phone at this code and open the link.&#x0a;3. On an iPhone: tap Share, then Add to Home Screen, and open it from there."/>
          <Border Background="White" Padding="14" Width="248" Height="248" HorizontalAlignment="Left" AutomationProperties.Name="Code for the camera of your phone">
            <Path x:Name="RemQr" Fill="Black" Stretch="Uniform"/>
          </Border>
          <TextBlock x:Name="RemCode" FontSize="15" FontWeight="SemiBold" Margin="0,8,0,0" TextWrapping="Wrap"/>
          <TextBox x:Name="RemUrl" IsReadOnly="True" Margin="0,6,0,0" AutomationProperties.Name="Address of the phone remote"/>
        </StackPanel>
        <Button x:Name="RemNew" Content="New code" HorizontalAlignment="Left" Margin="0,8,0,0" ToolTip="For another phone, or when the code has run out"/>
        <TextBlock x:Name="RemHead" Style="{DynamicResource SideHeading}" Text="Paired phones"/>
        <StackPanel x:Name="RemPhones"/>
      </StackPanel>
    </ScrollViewer>
  </DockPanel>
</Window>
'@
$LinkXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Add by link" Width="680" SizeToContent="Height" MaxHeight="720"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13">
  <StackPanel Margin="16">
    <TextBlock x:Name="LinkName" FontSize="17" FontWeight="SemiBold" TextWrapping="Wrap"/>
    <TextBlock x:Name="LinkNote" TextWrapping="Wrap" Margin="0,4,0,8"/>
    <ScrollViewer VerticalScrollBarVisibility="Auto" MaxHeight="430"><StackPanel x:Name="LinkRows"/></ScrollViewer>
    <TextBlock x:Name="LinkError" TextWrapping="Wrap" FontWeight="SemiBold" Margin="0,8,0,0"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,8,0,0">
      <Button x:Name="LinkOk" Content="Download" MinWidth="100" IsDefault="True" Margin="0,0,8,0"/>
      <Button x:Name="LinkNo" Content="Cancel" MinWidth="90" IsCancel="True"/>
    </StackPanel>
  </StackPanel>
</Window>
'@
$script:RemWindow = $null; $script:RemUI = @{}; $script:RemKey = ''
$script:AskDialog = $null       # the question on screen, so that it can go away when the phone answers it
$script:FoldDue = $false
$script:LinkMine = $false       # looked up from this window
$script:LinkUI = @{}

function Invoke-RemoteButton([scriptblock]$Do) { try { $script:RemUI.RemStatus.Text = "$(& $Do)" } catch { $script:RemUI.RemStatus.Text = $_.Exception.Message }; $script:RemKey = ''; Update-RemoteWindow }
function Show-Remote {
    if (-not $script:RemWindow) {
        $w = [System.Windows.Markup.XamlReader]::Parse($RemoteXaml)
        $script:RemWindow = $w
        $w.Resources.MergedDictionaries.Add($script:Window.Resources)
        $w.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel')
        $w.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        $w.Owner = $script:Window
        $ui = @{}
        foreach ($n in 'RemStatus', 'RemState', 'RemText', 'RemSwitch', 'RemAgain', 'RemLink', 'RemPair', 'RemQr', 'RemCode', 'RemUrl', 'RemNew', 'RemHead', 'RemPhones') { $ui[$n] = $w.FindName($n) }
        $script:RemUI = $ui
        $w.Add_Closing({ param($from, $e) if (-not $script:Leaving) { $e.Cancel = $true; $script:RemWindow.Hide() } })
        $w.Add_PreviewKeyDown({ param($from, $e) if ($e.Key -eq 'Escape') { $script:RemWindow.Hide(); $e.Handled = $true } })
        $ui.RemSwitch.Add_Click({ Invoke-RemoteButton { Set-Remote (-not $script:RemoteOn) } })
        $ui.RemAgain.Add_Click({ Invoke-RemoteButton { Set-Remote $true } })
        $ui.RemLink.Add_Click({ if ($script:Remote.Link) { Open-Page $script:Remote.Link } })
        $ui.RemNew.Add_Click({ Invoke-RemoteButton { New-PairCode; 'New code. The old one does not work any more.' } })
    }
    $script:RemUI.RemStatus.Text = ''; $script:RemKey = ''
    Update-RemoteWindow
    $script:RemWindow.Show(); $null = $script:RemWindow.Activate()
}
function Update-RemoteWindow {
    if (-not $script:RemWindow) { return }
    $v = Get-RemoteView; $key = $v | ConvertTo-Json -Depth 4 -Compress
    if ($key -eq $script:RemKey) { return }
    $script:RemKey = $key; $ui = $script:RemUI
    $show = { param($n, $on) $ui[$n].Visibility = if ($on) { 'Visible' } else { 'Collapsed' } }
    $ui.RemState.Text = switch ($v.state) { 'on' { 'The phone remote is on' } 'starting' { 'Connecting...' } 'consent' { 'Tailscale needs your permission' } 'problem' { 'Not connected yet' } default { 'The phone remote is off' } }
    $ui.RemText.Text = switch ($v.state) { 'on' { "Your phone can see and control this downloader from anywhere, over your own Tailscale network ($($v.login)). It works while this program is open and the PC is awake." } 'off' { 'See and control your downloads from your phone. It uses Tailscale, a free private network between your own devices. Nothing is put on the internet.' } default { $v.text } }
    $ui.RemSwitch.Content = if ($v.on) { 'Switch off' } else { 'Switch on' }
    & $show 'RemAgain' ($v.state -eq 'problem'); & $show 'RemLink' ([bool]$v.link)
    & $show 'RemPair' ([bool]$v.code); & $show 'RemNew' ($v.state -eq 'on')
    if ($v.code) {
        $path = [Text.StringBuilder]::new(); $y = 0
        foreach ($row in $v.qr) { foreach ($m in [regex]::Matches($row, '1+')) { $null = $path.Append("M$($m.Index),${y}h$($m.Length)v1h-$($m.Length)z ") }; $y++ }
        $ui.RemQr.Data = [System.Windows.Media.Geometry]::Parse($path.ToString())
        $ui.RemCode.Text = "Or type this code on the phone: $($v.code)   (good for $($v.minutes) min)"
        $ui.RemUrl.Text = $v.url
    }
    & $show 'RemHead' ([bool]$v.phones.Count)
    $ui.RemPhones.Children.Clear()
    foreach ($p in $v.phones) {
        $line = [System.Windows.Controls.DockPanel]::new(); $line.Margin = [System.Windows.Thickness]::new(0, 4, 0, 4)
        $b = [System.Windows.Controls.Button]::new(); $b.Content = 'Remove'; $b.Tag = $p.id
        [System.Windows.Controls.DockPanel]::SetDock($b, 'Right'); [System.Windows.Automation.AutomationProperties]::SetName($b, "Remove $($p.name)")
        $b.Add_Click({ $id = "$($this.Tag)"; Invoke-RemoteButton { Remove-Phone $id } })
        $t = New-Text "$($p.name), since $($p.added)$(if ($p.seen) { ", last seen $($p.seen)" })$(if ($p.push) { ', gets notifications' })" ''
        $t.VerticalAlignment = 'Center'
        $null = $line.Children.Add($b); $null = $line.Children.Add($t); $null = $ui.RemPhones.Children.Add($line)
    }
}

# ---- add by link
function Show-LinkInput {
    $start = ''
    try { $c = "$([System.Windows.Clipboard]::GetText())".Trim(); if ($c -match '^https://\S{4,1990}$') { $start = $c } } catch { Write-Verbose 'Clipboard busy.' }
    $text = Show-InputDialog 'Paste the link of a model or dataset on Hugging Face, a project on GitHub, or a direct link to a file.' $false $start
    if (-not "$text".Trim()) { return }
    try { Start-Link $text; $script:LinkMine = $true; Add-Log 'Looking up the link...' } catch { Show-Message $_.Exception.Message }
}
function Show-LinkChoice {
    $script:LinkMine = $false
    $v = Get-LinkView
    if (-not $v) { return }
    if ($v.state -ne 'ready') { $script:LinkView = $null; Show-Message $v.text; return }
    $w = [System.Windows.Markup.XamlReader]::Parse($LinkXaml)
    $w.Resources.MergedDictionaries.Add($script:Window.Resources)
    $w.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel')
    $w.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
    $w.Owner = $script:Window
    $ui = @{ Window = $w; Id = $v.id }
    foreach ($n in 'LinkName', 'LinkNote', 'LinkRows', 'LinkError', 'LinkOk') { $ui[$n] = $w.FindName($n) }
    $script:LinkUI = $ui
    $ui.LinkName.Text = $v.name
    $ui.LinkNote.Text = (@($v.use, $v.license, $v.text) | Where-Object { $_ }) -join '. '
    $ui.LinkError.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'Bad')
    foreach ($c in $v.choices) {
        $b = [System.Windows.Controls.CheckBox]::new(); $b.Tag = @($c.n, $c.alone); $b.IsChecked = $c.tick; $b.Margin = [System.Windows.Thickness]::new(0, 4, 0, 4)
        $b.Content = "$($c.label)$(if ($c.size -gt 0) { "   $(Format-Size $c.size)" })$(if ($c.count -gt 1) { ", $($c.count) files" })$(if ($c.fit -eq 'gpu') { '   fits your graphics card' })"
        $b.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        # Everything on the page and single files exclude each other.
        $b.Add_Click({ if ($this.IsChecked) { $alone = $this.Tag[1]; foreach ($x in $script:LinkUI.LinkRows.Children) { if ($x -ne $this -and ($alone -or $x.Tag[1])) { $x.IsChecked = $false } } } })
        $null = $ui.LinkRows.Children.Add($b)
    }
    $ui.LinkOk.Add_Click({
            $picks = @($script:LinkUI.LinkRows.Children | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag[0] })
            try { Add-Log (Add-Link $script:LinkUI.Id $picks); $script:LinkUI.Window.DialogResult = $true } catch { $script:LinkUI.LinkError.Text = $_.Exception.Message }
        })
    if ($w.ShowDialog()) { $script:SyncWindow = $true; Show-ManagerAfter } else { $script:LinkView = $null }
}
function Add-LinkCards {
    $ticked = @(Get-CheckedModels | ForEach-Object { $_.Name })
    foreach ($group in @($script:Groups | Where-Object { $_.Name -eq $LinkCategory })) {
        foreach ($card in @($script:Cards | Where-Object { $_.Tag -and $ByNo[[int]$_.Tag].Category -eq $LinkCategory })) { if ($card.Parent) { $card.Parent.Children.Remove($card) }; $null = $script:Cards.Remove($card) }
        $script:UI.Content.Children.Remove($group.Box); $null = $script:Groups.Remove($group)
    }
    if (@($Models | Where-Object { $_.Category -eq $LinkCategory }).Count) { New-CardGroup $LinkCategory }
    foreach ($card in $script:Cards) { if ($ByNo[[int]$card.Tag].Category -eq $LinkCategory -and $ticked -contains $ByNo[[int]$card.Tag].Name) { $card.IsChecked = $true } }
}

# ---- the window follows what the phone does
$script:SeenVersion = 1
function Sync-Window {
    $ui = $script:UI
    foreach ($x in @('EngineBox', @($EngineNames.Keys).IndexOf($script:Downloader)), @('MaxBox', ($script:MaxActive - 1)), @('ArchiveBox', @('off', 'smart', 'always').IndexOf($script:Archive)), @('RefreshBox', @(12, 6, 24, 0).IndexOf([int]$script:RefreshHours))) { if ($ui[$x[0]].SelectedIndex -ne $x[1]) { $ui[$x[0]].SelectedIndex = $x[1] } }
    Update-ProxyText; Update-HwText
    if ($script:SeenVersion -ne $script:ListVersion) { $script:SeenVersion = $script:ListVersion; Add-LinkCards; Update-Cards; Set-Order }
    $script:RoomAt = $null
    Update-Marks; Update-Manager
    if ($script:OptWindow -and $script:OptWindow.IsVisible) { Update-OptFields; Update-OptNow }
    if ($script:Arc -and $script:Arc.IsVisible) { Update-Archive }
}
$script:RemoteTick = 0
# Runs on a clock of its own, so the phone gets its answers also while a question or a dialog is open on the PC.
function Update-WindowRemote {
    $null = Update-WebServer
    if ($script:AskDialog -and (-not $script:AskDialog.Shared.Ask -or $script:AskDialog.Shared.Ask.Id -ne $script:AskDialog.Id)) { $d = $script:AskDialog; $script:AskDialog = $null; $d.Window.Close() }
    if ($script:FoldDue -and -not $script:FoldersDue -and $script:FoldWindow) { $script:FoldDue = $false; $script:FoldWindow.Close() }
    if ($script:QuitAsked) { $script:QuitAsked = $false; $script:Window.Close(); return }
    $script:RemoteTick++
    if ($script:RemoteTick % 10) { return }
    Update-Remote
    $null = Update-Link
    if ($script:Asking) { Update-Alerts; Read-LogQueue }
    if ($script:RemWindow -and $script:RemWindow.IsVisible) { Update-RemoteWindow }
}
function Show-Help {
    Write-Host @"

  12          download number 12
  1,5,9-11    download several
  L           list all models         L coding    list only matches (try: L core, L video, L small, L software)
              L unc            only abliterated / uncensored models
              L min 10k        only models with 10,000+ downloads in the last 30 days (also 1m, 500000)
              L sort dl30      sort by a column: $($SortKeys.Keys -join ', ')   add  rev  to flip it
              L fit            only models that fit your graphics card (reads it the first time)
              L trend          what is trending now (type TREND first)
              L space          only models that fit in the free space on the download drive
              (the list is coloured once your PC is read:  green runs well, yellow medium or slower, red poor or will not fit)
              Mix them:  L video min 100k sort dlall
  N           fetch fresh download counts from Hugging Face
  D           list what you have downloaded
  R           resume paused or unfinished downloads
  TREND       look up what is trending now and list it (L trend shows it again)
  SPEED       try every download engine for a few seconds and keep the fastest
  REFRESH     find new models and refresh trending, scores and download counts now   (REFRESH 6, 12, 24 or off = by itself)
  SUM 12      compare the MD5 / SHA-256 of number 12 with what its publisher lists   (SUM 12 <checksum> compares with yours)
  PROXY http://address:port   sites see that address instead of yours (also socks5://, PROXY off, PROXY = check)
  PACK 12     pack number 12 into one small file        UNPACK 12  undo that
  PACK smart  pack new downloads when it saves space    (PACK always, PACK off)
  V 12        re-check the files of number 12
  A 12        add repair data (PAR2) to number 12      A 12 10  = 10% instead of 5%
  C 12        check number 12 against its repair data, and repair it
  S 12        scan number 12 for unsafe code (ModelScan)
  G           which language models fit a graphics card (llmfit)
  K           check that every link in the list still works
  HW          read this PC's graphics card and memory     HW 24 64 = type video GB and computer GB
  LIMIT 10    limit download speed to 10 MB/s (LIMIT off)
  AT 02:30 12 wait until 02:30, then download number 12 (P cancels the wait)
  IMPORT 12 lmstudio   hand a finished GGUF download to LM Studio (add  copy  if it is on another drive)
  IMPORT 12 ollama     the same for Ollama (single-file GGUF only)
  U           check whether your downloads have newer versions on Hugging Face
  E           choose the download engine
  F           change the download folder
  T           enter a Hugging Face token (only for sign-in models)
  Q           quit
  While downloading:  P or Space = pause

  Engine: $($EngineNames[$script:Downloader])
  Folder: $script:Root
"@
}

# ------------------------------------------------------------ background worker (window mode) ------------------------------------------------------------

# Downloads run in their own runspace so the window stays responsive. The worker reuses the download code
# above and only swaps how that code talks to you: Read-Host, Write-Host, the pause key and the progress line.
$WorkerScript = {
    param($JobScript, $Shared, $JobRoot, $JobMode, $JobNames)
    . $JobScript -Engine

    function Write-Host {
        param([Parameter(Position = 0)]$Object, [switch]$NoNewline, $ForegroundColor)
        if ($Shared.NoAsk) { return }    # only looking: nothing for the log
        # The window has a Pause button, so the keyboard hints of the text menu are reworded.
        $Shared.Log.Enqueue(("$Object" -replace 'Press P or Space to pause\.', 'Press Pause (or P) to pause.' -replace '\s*\(P stops\)|\s*P stops\.', ''))
    }
    function Write-Warning { param([Parameter(Position = 0)]$Message) if (-not $Shared.NoAsk) { $Shared.Log.Enqueue("WARNING: $Message") } }
    function Test-PauseKey { return [bool]$Shared.Pause }
    function Write-Status([string]$Text, [int]$Percent = -1) {
        $Shared.Status = $Text -replace '\s*\[P\] (pause|stop)', ''
        if ($Percent -ge 0) { $Shared.Percent = $Percent }
    }
    function Publish-Progress([long]$Done, [long]$Total, [double]$Rate) { $Shared.Done = $Done; $Shared.Total = $Total; $Shared.Rate = $Rate; $Shared.Tick = [DateTime]::UtcNow }
    function Publish-File([string]$Path, [long]$Have, [long]$Size, [double]$Rate, [string]$State) { $Shared.Files[$Path] = @{ Have = $Have; Size = $Size; Rate = $Rate; State = $State } }
    function Read-Dest { "$($Shared.Dest)" }
    function Publish-Moving([bool]$On) { $Shared.Moving = $On }
    function Read-Host {
        param([Parameter(Position = 0)]$Prompt, [switch]$AsSecureString)
        if ($Shared.NoAsk) { throw "It needs an answer first: $Prompt" }
        # Ticking the box and pressing Download was already a yes.
        if ("$Prompt" -eq 'Download? [Y/n]') { return 'y' }
        $default = "$($script:AskDefault)"
        $script:AskDefault = ''
        $id = [guid]::NewGuid().ToString('N')
        $Shared.Ask = @{ Id = $id; Prompt = "$Prompt"; Secure = [bool]$AsSecureString; Default = $default; Choices = @($script:AskChoices | Where-Object { $_ }); Link = "$($script:AskLink)" }
        $script:AskChoices = @(); $script:AskLink = ''
        $patience = if ([int]$Shared.AskWait -gt 0) { [int]$Shared.AskWait } else { 90 }
        $answer = $null
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        while ($null -eq $answer) {
            if ($Shared.Closing -or $Shared.Pause) { $answer = '' }
            elseif ($Shared.Answer -and $Shared.Answer.Id -eq $id) { $answer = "$($Shared.Answer.Text)" }
            elseif ($watch.Elapsed.TotalSeconds -gt $patience -and $Shared.Others -gt 0) {
                # Nobody is at the PC and more downloads are waiting: use the suggestion, or skip this one.
                $answer = $default
                Write-Warning "No answer for $(if ($patience -ge 120) { "$([int]($patience / 60)) minutes" } else { "$patience seconds" }). $(if ($default) { "Using the suggestion: $default" } else { 'Going on without it' })."
            }
            else { Start-Sleep -Milliseconds 100 }
        }
        if ($Shared.Ask -and $Shared.Ask.Id -eq $id) { $Shared.Ask = $null }
        if ($AsSecureString) {
            $secure = [System.Security.SecureString]::new()
            foreach ($c in $answer.ToCharArray()) { $secure.AppendChar($c) }
            return $secure
        }
        return $answer
    }

    $script:Gui = $true
    $script:Root = $JobRoot
    $script:Token = $Shared.Token
    Use-Config (Read-Config)
    if ($Shared.Proxy) { $null = Set-Proxy $Shared.Proxy }
    if ($null -ne $Shared.Limit) { $script:LimitMBps = [double]$Shared.Limit }
    $script:GateOn = $JobMode -eq 'item' -and [bool]$Shared.Gate
    Import-Trending
    Read-Hardware
    $list = @($Models | Where-Object { $JobNames -contains $_.Name })
    if (Initialize-Native) { try { [AiModelDownloader.Native]::KeepAwake($true) } catch { Write-Verbose 'Sleep setting not changed.' } }
    try {
        if ($JobMode -eq 'item') { Reset-Pause; $script:OddModel = $Shared.Extra.Model; if (-not $list.Count -and $Shared.Extra.Model) { $list = @($Shared.Extra.Model) }; $Shared.Result = if ($list.Count) { Invoke-OneItem $list[0] } else { 'skipped' } }
        elseif ($JobMode -eq 'hw') { Update-Hardware }
        elseif ($JobMode -eq 'updates') { Test-Updates }
        elseif ($JobMode -eq 'copy') { Reset-Pause; foreach ($m in $list) { $null = Copy-Download $m; if ($Shared.Pause) { break } } }
        elseif ($JobMode -eq 'moveto') { Reset-Pause; foreach ($m in $list) { Move-Download $m "$($Shared.Extra.Dest)"; if ($Shared.Pause) { break } } }
        elseif ($JobMode -eq 'organize') { Reset-Pause; Invoke-Organize $Shared.Extra.Busy ([bool]$Shared.Extra.Own); $Shared.Result = $script:TreeNote }
        elseif ($JobMode -eq 'flatten') { Reset-Pause; Undo-Organize $Shared.Extra.Busy; $Shared.Result = $script:TreeNote }
        elseif ($JobMode -eq 'restore') { Reset-Pause; foreach ($m in $list) { Restore-Download $m; if ($Shared.Pause) { break } } }
        elseif ($JobMode -in 'health', 'healthall') { Reset-Pause; if ($JobMode -eq 'health') { Test-Health $JobNames } else { Test-Health -All }; $Shared.Result = @{ Ok = $true; Damaged = $script:Damaged.ToArray(); Again = $script:FetchAgain.ToArray() } }
        elseif ($JobMode -eq 'try') { Reset-Pause; Import-Tries; foreach ($m in $list) { Test-Model $m; if ($Shared.Pause) { break } } }
        elseif ($JobMode -eq 'upkeep') { Reset-Pause; $Shared.Result = Invoke-Upkeep $Shared.Extra.Do $list }
        elseif ($JobMode -eq 'alert') { try { $Shared.Gone = @(Send-Alert $Shared.Extra.Text "$($Shared.Extra.Only)"); $Shared.Result = "Last message sent at $(Get-Date -Format 'HH:mm')." } catch { $Shared.Result = "Not sent: $($_.Exception.Message)"; Write-Warning "Alert not sent: $($_.Exception.Message)" } }
        elseif ($JobMode -eq 'link') { $Shared.Result = try { Read-Link $Shared.Extra.Link } catch { @{ error = "$($_.Exception.Message)" } } }
        elseif ($JobMode -eq 'remoteon') { $Shared.Result = Connect-Tailscale $Shared.Extra.Port $Shared.Extra.Mine }
        elseif ($JobMode -eq 'remoteoff') { Disconnect-Tailscale $Shared.Extra.Serve }
        elseif ($JobMode -eq 'about') { Reset-Pause; Update-About $list }
        elseif ($JobMode -eq 'importlm') { foreach ($m in $list) { Import-ToApp $m 'lmstudio' $true } }
        elseif ($JobMode -eq 'importollama') { foreach ($m in $list) { Import-ToApp $m 'ollama' $false } }
        elseif ($JobMode -eq 'verify') { foreach ($m in $list) { Test-Download $m; if ($Shared.Pause) { break } } }
        elseif ($JobMode -eq 'protect') { foreach ($m in $list) { Protect-Download $m; if ($Shared.Pause) { break } } }
        elseif ($JobMode -eq 'repair') { foreach ($m in $list) { Repair-Download $m; if ($Shared.Pause) { break } } }
        elseif ($JobMode -eq 'scan') { foreach ($m in $list) { Test-UnsafeCode $m; if ($Shared.Pause) { break } } }
        elseif ($JobMode -eq 'fit') { Show-Fit }
        elseif ($JobMode -eq 'links') { Test-Links }
        elseif ($JobMode -eq 'stats') { Update-Stats }
        elseif ($JobMode -eq 'trending') { Reset-Pause; Update-Trending }
        elseif ($JobMode -eq 'refresh') { Reset-Pause; Update-Everything -OnlyWhenDue:(-not $Shared.Extra.Now) }
        elseif ($JobMode -in 'checksum', 'anyfile', 'listed') {
            Reset-Pause
            if ($JobMode -eq 'anyfile') { Test-AnyFile "$($Shared.Extra.File)" "$($Shared.Extra.Expected)" "$($Shared.Extra.Type)" "$($Shared.Extra.Site)" }
            elseif ($JobMode -eq 'listed') { foreach ($m in $list) { Read-ListedSums $m } }
            else { foreach ($m in $list) { Test-Checksum $m "$($Shared.Extra.Expected)"; if ($Shared.Pause) { break } } }
            $Shared.Result = @{ Name = $(if ($list) { @($list)[0].Name }); Rows = $script:CheckRows.ToArray(); Note = $script:CheckNote }
        }
        elseif ($JobMode -eq 'speed') { Test-Speed; $Shared.Result = $script:SpeedResult }
        elseif ($JobMode -eq 'proxy') { Test-Proxy }
        elseif ($JobMode -eq 'whyslow') { Reset-Pause; $Shared.Result = @(Test-WhySlow $Shared.Extra) }
        elseif ($JobMode -eq 'peek') { Reset-Pause; Invoke-Peek $Shared }
        elseif ($JobMode -eq 'pack') { Reset-Pause; foreach ($m in $list) { Compress-Download $m -Force:($script:Archive -eq 'always'); if ($Shared.Pause) { break } } }
        elseif ($JobMode -eq 'unpack') { Reset-Pause; foreach ($m in $list) { Expand-Download $m; if ($Shared.Pause) { break } } }
    }
    catch { Write-Warning $_.Exception.Message }
    finally {
        Close-EngineProxy
        $Shared.Token = $script:Token
        if (Initialize-Native) { try { [AiModelDownloader.Native]::KeepAwake($false) } catch { Write-Verbose 'Sleep setting not changed.' } }
    }
}

function New-Shared {
    [hashtable]::Synchronized(@{
            Log = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
            Status = ''; Percent = 0; Pause = $false; Ask = $null; Answer = $null; Closing = $false; Token = $env:HF_TOKEN; Result = $null; Extra = $null; Limit = $null; Others = 0; Proxy = $script:Proxy
            Done = 0L; Total = 0L; Rate = 0.0; Tick = [DateTime]::UtcNow; Files = [hashtable]::Synchronized(@{}); Checking = $false; CheckGate = $script:CheckGate
        })
}

function New-Worker($Shared, [string]$Mode, [string[]]$Names) {
    $shell = [powershell]::Create()
    $null = $shell.AddScript($WorkerScript.ToString()).AddArgument($ScriptFile).AddArgument($Shared).AddArgument($script:Root).AddArgument($Mode).AddArgument($Names)
    return @{ Shell = $shell; Handle = $shell.BeginInvoke(); Mode = $Mode; Shared = $Shared }
}

function Start-Worker([string]$Mode, [string[]]$Names) {
    $script:Shared.Pause = $false
    $script:Shared.Status = ''
    $script:Shared.Percent = 0
    $script:Shared.Result = $null
    $script:Shared.Proxy = $script:Proxy
    $script:Job = New-Worker $script:Shared $Mode $Names
}

# Ends a worker's runspace and passes on anything that went wrong in it.
function Close-Worker($Worker) {
    try { $null = $Worker.Shell.EndInvoke($Worker.Handle) } catch { $script:Shared.Log.Enqueue("WARNING: $($_.Exception.Message)") }
    foreach ($problem in $Worker.Shell.Streams.Error) { $script:Shared.Log.Enqueue("WARNING: $problem") }
    $Worker.Shell.Dispose()
}

# ------------------------------------------------------------ download manager (window and web page) ------------------------------------------------------------
# The queue is a list of names with a state: waiting, active, paused or failed. Every active one has its own worker, so it can
# be paused by itself. The list is written to disk at every change. If the program dies, the file still says "running";
# that is how the next start knows to carry on.
$script:Items = [System.Collections.Generic.List[object]]::new()
$script:Slots = @{}
$script:Going = $false          # false = everything is on hold
$script:StartAt = $null
$script:Packing = $null         # finished downloads are packed one at a time, next to the downloads
$script:PackNames = [System.Collections.Generic.List[string]]::new()
$script:Finished = [System.Collections.Generic.List[object]]::new()

function Read-QueueFile {
    if (-not [IO.File]::Exists($QueuePath)) { return }
    try { return @(([IO.File]::ReadAllText($QueuePath) | ConvertFrom-Json).items) } catch { Write-Verbose 'Queue file not readable.'; return }
}

$script:ResumeNext = $false    # it was running when the app was closed
$script:QueueCopied = [DateTime]::MinValue
function Save-Queue([bool]$Running = $script:Going) {
    $me = [System.Diagnostics.Process]::GetCurrentProcess()
    try {
        # An older copy stays next to it, in case a power cut damages the newest one.
        if ($script:Items.Count -and [IO.File]::Exists($QueuePath) -and ([DateTime]::UtcNow - $script:QueueCopied).TotalSeconds -gt 60) { $script:QueueCopied = [DateTime]::UtcNow; [IO.File]::Copy($QueuePath, "$QueuePath.bak", $true) }
        Write-Safely $QueuePath ([ordered]@{ running = $Running; pid = $PID; started = $me.StartTime.ToUniversalTime().ToString('o'); web = [bool]$Web
                pack = @($script:PackNames); items = @($script:Items | ForEach-Object { @{ Name = $_.Name; State = $(if ($_.State -eq 'active') { 'waiting' } else { $_.State }); Dest = "$($_.Dest)"; Held = $script:Held.Contains($_.Name); Model = $_.Model } })
                resume = $script:ResumeNext; startAt = $(if ($script:StartAt) { $script:StartAt.ToString('o') } else { '' }); endAt = $(if ($script:EndAt) { $script:EndAt.ToString('o') } else { '' }) } | ConvertTo-Json -Depth 5 -Compress)
    }
    catch { $script:Shared.Log.Enqueue("WARNING: Could not save the queue: $($_.Exception.Message)") }
}

# Is the program that wrote the queue file still open?
function Test-OtherCopy($File) {
    if (-not $File -or -not $File.pid -or $File.pid -eq $PID) { return $false }
    try {
        $p = [System.Diagnostics.Process]::GetProcessById([int]$File.pid)
        if ($p.HasExited) { return $false }
        return [math]::Abs(($p.StartTime.ToUniversalTime() - ([datetime]$File.started).ToUniversalTime()).TotalSeconds) -lt 2
    }
    catch { return $false }
}

# Another copy is there. If it is open it shows itself: the window comes to the front, the web page opens in the browser again.
# While it is closing it stops its downloads first and cannot answer; then this one waits and goes on. Returns shown, gone or busy.
function Wait-OtherCopy([int]$Seconds) {
    try { [IO.File]::WriteAllText($ShowPath, 'show') } catch { Write-Verbose 'Could not ask the other copy.' }
    $clock = [System.Diagnostics.Stopwatch]::StartNew(); $told = $false
    try {
        while ($clock.Elapsed.TotalSeconds -lt $Seconds) {
            if (-not [IO.File]::Exists($ShowPath)) { return 'shown' }
            if (-not (Test-OtherCopy (Read-QueueOwner))) { return 'gone' }
            if (-not $told -and $clock.Elapsed.TotalSeconds -gt 3) { $told = $true; Write-Start "Another copy is still closing. It stops its downloads first. This one waits for it, up to $Seconds seconds." }
            Start-Sleep -Milliseconds 300
        }
        'busy'
    }
    finally { try { [IO.File]::Delete($ShowPath) } catch { Write-Verbose 'Already gone.' } }
}
function Read-QueueOwner { try { [IO.File]::ReadAllText($QueuePath) | ConvertFrom-Json } catch { $null } }
# It hangs. Only after your yes, and only the process that wrote the queue file.
function Stop-OtherCopy([bool]$Window) {
    $file = Read-QueueOwner
    $text = 'Another copy of the downloader is still running in the background and does not answer. End it and open a new one? Your downloads and the queue are kept.'
    Write-Start $text
    $yes = if ($Window) { Add-Type -AssemblyName PresentationFramework; [System.Windows.MessageBox]::Show($text, 'AI Model Downloader', 'YesNo', 'Question', 'Yes', 'DefaultDesktopOnly') -eq 'Yes' } else { "$(Read-Host 'End it? [Y/n]')" -notmatch '^\s*n' }
    if (-not $yes) { return $false }
    if (Test-OtherCopy $file) { try { $p = [System.Diagnostics.Process]::GetProcessById([int]$file.pid); $p.Kill($true); $null = $p.WaitForExit(8000) } catch { Write-Start "It could not be ended: $($_.Exception.Message)" } }
    $true
}

# Loads the queue at the start. Returns 'other' (another copy is open), 'crashed' (carry on by itself) or 'normal'.
function Restore-Queue {
    $file = $null
    foreach ($p in $QueuePath, "$QueuePath.bak") {
        if ($file -or -not [IO.File]::Exists($p)) { continue }
        try { $file = [IO.File]::ReadAllText($p) | ConvertFrom-Json } catch { Write-Verbose 'Queue file not readable.' }
        if ($file -and $p -like '*.bak') { $script:Shared.Log.Enqueue('WARNING: The saved queue was damaged. This is the copy from shortly before.') }
    }
    if ($file -and (Test-OtherCopy $file)) { return 'other' }
    $script:Items.Clear(); $script:Held.Clear()
    foreach ($i in @($file.items)) { if ($i.Name) { $null = Add-QueueItem $i.Name $(if ($i.State -in 'waiting', 'paused', 'failed') { $i.State } else { 'waiting' }); $q = Get-QueueItem $i.Name; if ($q -and "$($i.Dest)") { $q.Dest = "$($i.Dest)" }
            if (-not $q -and ($kept = ConvertTo-KeptModel $i.Model)) { $script:Items.Add([pscustomobject]@{ Name = $kept.Name; No = 0; GB = $kept.GB; State = $(if ($i.State -in 'paused', 'failed') { $i.State } else { 'waiting' }); Tries = 0; Drop = $false; Dest = "$($i.Dest)"; Model = $kept }) }
            if ($i.Held) { $null = $script:Held.Add("$($i.Name)") } } }
    Import-Kept
    if ("$($file.startAt)") { $when = $file.startAt -as [datetime]; if ($when -and $when.ToLocalTime() -gt (Get-Date)) { $script:StartAt = $when.ToLocalTime() } }
    if ("$($file.endAt)") { $when = $file.endAt -as [datetime]; if ($when -and $when.ToLocalTime() -gt (Get-Date)) { $script:EndAt = $when.ToLocalTime() } }
    $script:ResumeNext = [bool]$file.resume
    foreach ($n in @($file.pack)) { if ($n -and -not $script:PackNames.Contains("$n")) { $script:PackNames.Add("$n") } }
    foreach ($n in $script:Queue) { $null = Add-QueueItem $n 'waiting' }    # from the text menu
    $script:Queue = @()
    if (-not $file -or -not $file.running) { return 'normal' }
    # What was being written when it stopped is still marked "downloading" in its own record.
    foreach ($d in Get-Downloads | Where-Object { $_.Status -eq 'downloading' }) { $null = Add-QueueItem $d.Name 'waiting' }
    return 'crashed'
}

function Get-QueueItem([string]$Name) { foreach ($i in $script:Items) { if ($i.Name -eq $Name) { return $i } } }    # plain loops: a whole category can be added at once

function Add-QueueItem([string]$Name, [string]$State = 'waiting') {
    if (Get-QueueItem $Name) { return $false }
    $m = $null; foreach ($x in $Models) { if ($x.Name -eq $Name) { $m = $x; break } }
    if (-not $m) { return $false }
    $script:Items.Add([pscustomobject]@{ Name = $Name; No = $m.No; GB = $m.GB; State = $State; Tries = 0; Drop = $false; Dest = ''; Model = $m })
    return $true
}

# Asks Windows to open the program again after a restart, only for as long as downloads are running.
function Set-Reopen([bool]$On) {
    if (-not $IsWindows -or $script:ReopenOn -eq $On) { return }
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce'
    try {
        if ($On) {
            $command = "`"$((Get-Process -Id $PID).Path)`" -NoProfile -ExecutionPolicy Bypass -File `"$ScriptFile`" -Recover$(if ($Web) { ' -Web' })$(if ($NoAdmin) { ' -NoAdmin' })"
            if ($command.Length -gt 259) { throw 'the folder name is too long for Windows to remember it' }
            if (-not (Test-Path -LiteralPath $key)) { $null = New-Item -Path $key -Force }
            Set-ItemProperty -LiteralPath $key -Name 'AiModelDownloader' -Value $command
        }
        else { Remove-ItemProperty -LiteralPath $key -Name 'AiModelDownloader' -ErrorAction SilentlyContinue }
        $script:ReopenOn = $On
    }
    catch { $script:ReopenOn = $On; $script:Shared.Log.Enqueue("WARNING: It will not reopen by itself after a restart: $($_.Exception.Message)") }
}

function Start-Slot($Item) {
    $shared = New-Shared
    $shared.Log = $script:Shared.Log
    $shared.Token = $script:Shared.Token
    $shared.Limit = $script:LimitMBps / $script:MaxActive
    $shared.Gate = Test-GateWanted
    $shared.Proxy = $script:Proxy
    $shared.Dest = $Item.Dest
    $shared.AskWait = Get-AskWait
    $shared.Extra = @{ Model = $Item.Model }
    $Item.State = 'active'
    $Item.Drop = $false
    $script:Slots[$Item.Name] = New-Worker $shared 'item' @($Item.Name)
}

# Everything is fetched, and only this PC still has work with it: joining, checking or moving. '' = still downloading.
function Get-Finishing($Shared) {
    if ($Shared.Moving) { return 'Moving to its folder' }
    if ($Shared.Checking) { return 'Checking' }
    if ($Shared.Total -le 0 -or $Shared.Done -lt $Shared.Total) { return '' }
    $states = @(foreach ($n in @($Shared.Files.Keys)) { "$($Shared.Files[$n].State)" })
    if (-not $states.Count -or $states -contains 'active') { return '' }
    if ($states -contains 'joining') { return 'Joining the pieces' }
    if ($states -contains 'checking') { return 'Checking' }
    'Finishing'
}
# Those do not keep others waiting. Checks never do: they take turns by themselves. Joining and moving more than two at once
# would only fight over the drive, so from the third on they count.
function Get-BusySlots { $f = @(foreach ($s in $script:Slots.Values) { Get-Finishing $s.Shared }).Where({ $_ }); $c = @($f).Where({ $_ -eq 'Checking' }).Count; $script:Slots.Count - $c - [math]::Min(2, @($f).Count - $c) }

$script:HoldForFolders = $false    # at the start: first the question where downloads go
# Called several times a second: collects finished downloads and starts the next ones. True = something changed.
function Update-Slots {
    $changed = $false
    foreach ($name in @($script:Slots.Keys)) {
        $slot = $script:Slots[$name]
        if (-not $slot.Handle.IsCompleted) { continue }
        Close-Worker $slot
        $script:Slots.Remove($name)
        $changed = $true
        if ($slot.Shared.Token) { $script:Shared.Token = $slot.Shared.Token }
        $item = Get-QueueItem $name
        if (-not $item) { continue }
        $result = if ($slot.Shared.Result) { "$($slot.Shared.Result)" } else { 'failed' }
        if ($result -eq 'ok' -and $script:Archive -ne 'off' -and -not $script:PackNames.Contains($name)) { $script:PackNames.Add($name) }
        if ($item.Drop) { $null = $script:Items.Remove($item) }
        elseif ($result -in 'ok', 'skipped') {
            $null = $script:Items.Remove($item)
            $script:Finished.Insert(0, @{ Name = $name; No = $item.No; Size = [math]::Max([long]$slot.Shared.Total, [long]$slot.Shared.Done); Result = $result; At = Get-Date })
            while ($script:Finished.Count -gt 30) { $script:Finished.RemoveAt(30) }
            if ($result -eq 'ok') { Add-Alert 'Done' 'finished' @($name); $script:KeeperLook = [DateTime]::UtcNow.AddSeconds(5) }
        }
        elseif ($result -eq 'paused') { if ($item.State -eq 'active') { $item.State = 'waiting' } }
        else {
            # One more try after everything else has had its turn.
            $item.Tries++
            $null = $script:Items.Remove($item)
            $script:Items.Add($item)
            $item.State = if ($item.Tries -lt 2) { 'waiting' } else { 'failed' }
            if ($item.State -eq 'failed') { Add-Alert 'Failed' 'failed' @($name) }
        }
    }
    if ($script:Packing -and $script:Packing.Handle.IsCompleted) {
        Close-Worker $script:Packing
        $null = $script:PackNames.Remove($script:Packing.Name)
        $script:Packing = $null
        $changed = $true
    }
    if (-not $script:Packing -and $script:PackNames.Count -and -not $script:Leaving) {
        $shared = New-Shared
        $shared.Log = $script:Shared.Log
        $script:Packing = New-Worker $shared 'pack' @($script:PackNames[0])
        $script:Packing.Name = $script:PackNames[0]
        $changed = $true
    }
    if (Update-Net) { $changed = $true }
    if (Update-Slow) { $changed = $true }
    Update-Peek
    if ($script:StartAt -and (Get-Date) -ge $script:StartAt) { $script:StartAt = $null; $changed = $true }
    if ($script:Going -and -not (Test-ProxyReady)) {
        $script:Going = $false; $changed = $true
        $script:Shared.Log.Enqueue('WARNING: The proxy needs its user name and password again. Downloads wait until you enter it, so nothing goes out over your own connection.')
    }
    if ($script:HoldForFolders -and -not $script:FoldersDue) { $script:HoldForFolders = $false }
    if ($script:Going -and -not $script:StartAt -and -not $script:HoldForFolders -and $script:NetAllow) {
        while ((Get-BusySlots) -lt $script:MaxActive) {
            $next = $script:Items | Where-Object { $_.State -eq 'waiting' -and -not $script:Slots.ContainsKey($_.Name) } | Select-Object -First 1
            if (-not $next) { break }
            Start-Slot $next
            $changed = $true
        }
        if (-not $script:Slots.Count) { $script:Going = $false; $changed = $true; if ($script:Finished.Count -and -not $script:Held.Count) { Add-Alert 'Queue' 'the queue is finished, last' @($script:Finished[0].Name) } }
    }
    if ($changed) {
        $waiting = @($script:Items | Where-Object { $_.State -eq 'waiting' }).Count
        foreach ($s in $script:Slots.Values) { $s.Shared.Others = $waiting }
        Save-Queue
        Set-Reopen $script:Going
    }
    return $changed
}

# Every button of the download manager ends up here.
$script:Held = [System.Collections.Generic.HashSet[string]]::new()    # put on hold by 'Pause the rest'
# What that button would do now: pauserest, playrest or '' for nothing
function Get-RestAction {
    if (-not $script:Slots.Count -and -not $script:Held.Count) { return '' }
    if ($script:Going -and @($script:Items | Where-Object { $_.State -eq 'waiting' -and -not $script:Slots.ContainsKey($_.Name) }).Count) { return 'pauserest' }
    if (@($script:Items | Where-Object { $_.State -eq 'paused' -and -not $script:Slots.ContainsKey($_.Name) }).Count) { return 'playrest' }
    ''
}
function Invoke-QueueAction([string]$Action, [string]$Name, [switch]$Group) {    # -Group: one of several, so it stays in its place and the caller saves
    if ($script:Packing -and $script:Packing.Name -eq $Name -and $Action -in 'pause', 'remove') { $script:Packing.Shared.Pause = $true; return }
    $item = if ($Name) { Get-QueueItem $Name }
    $slot = if ($Name) { $script:Slots[$Name] }
    switch ($Action) {
        'pause' {
            if (-not $item) { return }
            $item.State = 'paused'
            if ($slot) { $slot.Shared.Pause = $true }
        }
        'play' {
            if (-not $item) { return }
            $item.State = 'waiting'; $item.Tries = 0
            if (-not $slot -and -not $Group) { $null = Move-ToFront $Name }
            $script:Going = $true
        }
        'top' {
            if (-not $item) { return }
            $item | Add-Member -NotePropertyName SlowAt -NotePropertyValue $null -Force
            $null = Move-ToFront $Name
        }
        'remove' {
            if (-not $item) { return }
            if ($slot) { $item.Drop = $true; $item.State = 'paused'; $slot.Shared.Pause = $true } else { $null = $script:Items.Remove($item) }
        }
        'pauseall' {
            $script:Going = $false
            foreach ($n in $script:Slots.Keys) { $i = Get-QueueItem $n; if ($i -and -not $i.Drop) { $i.State = 'waiting' }; $script:Slots[$n].Shared.Pause = $true }
        }
        'pauserest' {    # what is running or finishing carries on, nothing new starts
            foreach ($i in $script:Items) { if ($i.State -eq 'waiting' -and -not $script:Slots.ContainsKey($i.Name)) { $i.State = 'paused'; $null = $script:Held.Add($i.Name) } }
        }
        'playrest' {     # only what 'pauserest' held; after a restart that is not known any more, so then everything paused
            $held = @($script:Items | Where-Object { $_.State -eq 'paused' -and $script:Held.Contains($_.Name) })
            if (-not $held.Count) { $held = @($script:Items | Where-Object { $_.State -eq 'paused' }) }
            foreach ($i in $held) { $i.State = 'waiting'; $i.Tries = 0 }
            $script:Held.Clear()
            $script:Going = [bool]$script:Items.Count
        }
        'playall' {
            $script:Held.Clear()
            foreach ($i in $script:Items) { if ($i.State -in 'paused', 'failed') { $i.State = 'waiting'; $i.Tries = 0 } }
            $script:Going = [bool]$script:Items.Count
        }
    }
    if ($Group) { return }
    Save-Queue
    Set-Reopen $script:Going
}

function Add-Downloads([string[]]$Names) {
    $n = 0
    foreach ($name in $Names) { if (Add-QueueItem $name) { $n++ } else { $i = Get-QueueItem $name; if ($i -and $i.State -in 'paused', 'failed') { $i.State = 'waiting'; $i.Tries = 0; $n++ } } }
    $script:Going = $true
    Save-Queue
    return $n
}

# Everything that was started and not finished, then the queue
function Resume-All {
    foreach ($d in Get-Downloads | Where-Object { $_.Status -ne 'complete' }) { $null = Add-QueueItem $d.Name }
    Invoke-QueueAction 'playall'
    return $script:Items.Count
}

function Stop-AllSlots([int]$Seconds = 12) {
    $script:Leaving = $true
    Stop-Meter
    if ($script:Refresher) { $script:Refresher.Shared.Closing = $true; $script:Refresher.Shared.Pause = $true; $null = $script:Refresher.Handle.AsyncWaitHandle.WaitOne(8000) }
    foreach ($w in $script:Keeper, $script:Alerter, $script:Peeker) { if ($w) { $w.Shared.Closing = $true; $w.Shared.Pause = $true; $null = $w.Handle.AsyncWaitHandle.WaitOne(8000) } }
    if ($script:Packing) { $script:Packing.Shared.Closing = $true; $script:Packing.Shared.Pause = $true; $null = $script:Packing.Handle.AsyncWaitHandle.WaitOne(8000) }
    foreach ($s in $script:Slots.Values) { $s.Shared.Closing = $true; $s.Shared.Pause = $true }
    $until = (Get-Date).AddSeconds($Seconds)
    while (@($script:Slots.Values | Where-Object { -not $_.Handle.IsCompleted }).Count -and (Get-Date) -lt $until) { Start-Sleep -Milliseconds 100 }
    $script:ResumeNext = $script:Going
    $script:Going = $false
    Save-Queue $false
    Set-Reopen $false
}

function Format-Left([double]$Seconds) {
    if ($Seconds -le 0 -or $Seconds -gt 8640000) { return '' }
    $s = [TimeSpan]::FromSeconds($Seconds)
    if ($s.TotalHours -ge 1) { return '{0}h {1:00}m left' -f [math]::Floor($s.TotalHours), $s.Minutes }
    if ($s.TotalMinutes -ge 1) { return '{0}m {1:00}s left' -f $s.Minutes, $s.Seconds }
    return '{0}s left' -f [math]::Max(1, $s.Seconds)
}

# What the download manager shows. Sizes in bytes, Rate in bytes per second, Left in seconds (0 = not known).
function Get-QueueView {
    $first = $true
    if ($script:Packing) {
        $f = $script:Packing.Shared.Files['packing']
        [pscustomobject][ordered]@{ Name = $script:Packing.Name; No = 0; State = 'packing'; Note = "$($script:Packing.Shared.Status)"; Done = $(if ($f) { [long]$f.Have } else { 0L }); Total = $(if ($f) { [long]$f.Size } else { 0L }); Rate = 0.0; Left = 0.0; Files = @() }
    }
    foreach ($item in @($script:Items)) {
        $slot = $script:Slots[$item.Name]
        $view = [ordered]@{ Name = $item.Name; No = $item.No; State = $item.State; Note = ''; Done = 0L; Total = 0L; Rate = 0.0; Left = 0.0; Files = @(); Dest = "$($item.Dest)"; Est = 0.0; EstLeft = 0.0; EstWhy = ''; Count = 0 }
        if ($slot) {
            $s = $slot.Shared
            $finishing = Get-Finishing $s
            $view.State = if ($s.Pause) { 'pausing' } elseif ($finishing) { 'finishing' } else { 'active' }
            $fresh = ([DateTime]::UtcNow - $s.Tick).TotalSeconds -lt 6
            $view.Done = [long]$s.Done; $view.Total = [long]$s.Total
            $view.Rate = if ($fresh) { [double]$s.Rate } else { 0.0 }
            if ($view.Rate -gt 0 -and $view.Total -gt $view.Done) { $view.Left = ($view.Total - $view.Done) / $view.Rate }
            $view.Note = if ($s.Moving) { "$($s.Status)" } elseif ($s.Ask) { 'Needs an answer' } elseif (-not $fresh -or -not $view.Total) { "$($s.Status)" } else { '' }
            $names = @($s.Files.Keys)
            $files = foreach ($n in $names) {
                $f = $s.Files[$n]
                if (-not $f) { continue }
                $rate = if ($fresh) { [double]$f.Rate } else { 0.0 }
                [pscustomobject]@{ Name = $n; State = $f.State; Done = [long]$f.Have; Total = [long]$f.Size; Rate = $rate; Left = $(if ($rate -gt 0 -and $f.Size -gt $f.Have) { ($f.Size - $f.Have) / $rate } else { 0.0 }) }
            }
            if ($finishing -and -not $s.Moving) { $view.Note = $finishing }
            $view.Files = @($files | Sort-Object @{ Expression = { $_.State -eq 'done' } }, Name | Select-Object -First 25)
        }
        else {
            $have = $script:HaveInfo[$item.Name]
            if ($have) { $view.Done = [long]$have.Have; $view.Total = [long]$have.Total }
            elseif ($item.GB -ne '-') { $view.Total = [long]([double]$item.GB * 1e9) }
            $p = Get-Peek $item.Name; if ($p) { $view.Count = $p.Count; if (-not $have -and $p.Total -gt 0) { $view.Total = $p.Total } }
            $e = Get-Estimate $item.Name; $view.Est = $e.Rate; $view.EstWhy = $e.Why
            if ($e.Rate -gt 0 -and $view.Total -gt $view.Done) { $view.EstLeft = ($view.Total - $view.Done) / $e.Rate }
            if ($item.SlowAt -and $item.State -eq 'waiting') { $view.Note = "was slow, $(Format-Size $item.SlowRate)/s" }
            if ($item.State -eq 'waiting' -and $first -and $script:Going) { $view.State = 'next'; $first = $false }
        }
        [pscustomobject]$view
    }
}

function Get-ViewText($v) {
    $parts = @()
    if ($v.Total -gt 0) {
        $parts += "$(Format-Size $v.Done) of $(Format-Size $v.Total)"
        if ($v.Total -gt $v.Done) { $parts += "$(Format-Size ($v.Total - $v.Done)) to go" }
    }
    elseif ($v.Done -gt 0) { $parts += "$(Format-Size $v.Done)" }
    if ($v.Rate -gt 0) { $parts += "$(Format-Size ([long]$v.Rate))/s" }
    $left = Format-Left $v.Left
    if ($left) { $parts += $left }
    if ($v.Est -gt 0) { $parts += "Estimated $(Format-Size ([long]$v.Est))/s$(if ($v.EstLeft -gt 0) { ', ' + (Format-Left $v.EstLeft).Replace(' left', '') }) ($($v.EstWhy))" } elseif ($v.EstWhy) { $parts += "Speed $($v.EstWhy)" }
    if ($v.Note) { $parts += $v.Note }
    return ($parts -join '   ')
}

# Which downloads are here, and how far. Read from the records on the drive, so not at every tick.
$script:HaveInfo = @{}
function Update-HaveInfo { Update-Catalog; $script:HaveInfo = @{}; foreach ($d in Get-Downloads) { $script:HaveInfo[$d.Name] = $d; $script:Away.Remove($d.Name) } }
# Free room for downloads on all connected drives together. Folders on one drive count once.
function Get-RoomBytes {
    $sum = 0L; $seen = @{}
    foreach ($r in Get-Roots) { $key = if ($IsWindows) { [IO.Path]::GetPathRoot($r) } else { $r }; if ($seen[$key]) { continue }; $seen[$key] = $true; $f = Get-FreeBytes $r; if ($null -eq $f) { if (-not $script:Places.Count) { return $null } } else { $sum += [long]$f } }
    $sum
}

# The first question any worker is waiting on
function Get-PendingAsk {
    foreach ($s in @($script:Shared) + @($script:Slots.Values | ForEach-Object { $_.Shared }) + @(if ($script:Packing) { $script:Packing.Shared })) { if ($s.Ask) { return @{ Shared = $s; Ask = $s.Ask } } }
}

# ------------------------------------------------------------ administrator rights and opening pages ------------------------------------------------------------

function Test-Admin {
    if (-not $IsWindows) { return $false }
    return [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Starts this script again as administrator. False = Windows' question was answered with no.
function Start-Elevated {
    $arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$ScriptFile`" -Elevated"
    if ($Web) { $arguments += " -Web -Port $Port" }
    if ($Console) { $arguments += ' -Console' }
    if ($Recover) { $arguments += ' -Recover' }
    if ($Root) { $arguments += " -Root `"$($Root.TrimEnd('\'))`"" }
    try { Start-Process -FilePath (Get-Process -Id $PID).Path -Verb RunAs -ArgumentList $arguments -WorkingDirectory (Split-Path -Parent $ScriptFile); return $true }
    catch { Write-Warning 'Administrator rights were not given, so it carries on without them.'; return $false }
}

# Opens a page in the normal browser. As administrator it goes through Explorer, so the browser does not get those rights too.
function Open-Page([string]$Url) {
    if ($Url -notmatch '^https?://\S+$') { return }
    if (-not $IsWindows) { try { Start-Process $Url } catch { Write-Host "Open this page: $Url" }; return }
    if (-not (Test-Admin)) { Start-Process $Url; return }
    $file = Join-Path ([IO.Path]::GetTempPath()) "ai-model-downloader-$PID.url"
    [IO.File]::WriteAllText($file, "[InternetShortcut]`r`nURL=$Url`r`n")
    Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList "`"$file`""
}

# ------------------------------------------------------------ window ------------------------------------------------------------

$Themes = @{
    Dark  = @{ Top = '#263145'; Bottom = '#151A23'; Fg = '#E4E8F0'; Muted = '#9AA6BA'; Heading = '#7FB2FF'; Card = '#232A36'; CardHover = '#2F3A4D'; CardSelected = '#2D3C53'; Button = '#263244'; ButtonHover = '#34445E'; Accent = '#4C8DFF'; Line = '#3A4660'; Panel = '#1B2029'; Good = '#4ADE80'; Warn = '#FFC83D'; Bad = '#FF7A70' }
    Light = @{ Top = '#F5F2EC'; Bottom = '#E9E3D9'; Fg = '#2E2A25'; Muted = '#5F594F'; Heading = '#2F6A66'; Card = '#FBF9F5'; CardHover = '#EFEAE1'; CardSelected = '#D8E8E4'; Button = '#FBF9F5'; ButtonHover = '#EFEAE1'; Accent = '#2F7D78'; Line = '#B8AE9F'; Panel = '#EFEBE4'; Good = '#17673F'; Warn = '#8A5200'; Bad = '#A1281F' }
}

$WindowXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="AI Model Downloader" Width="1240" Height="860" MinWidth="860" MinHeight="560"
        WindowStartupLocation="CenterScreen" FontFamily="Segoe UI" FontSize="12.5"
        Background="{DynamicResource WindowBg}" Foreground="{DynamicResource Fg}">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="{DynamicResource Fg}"/>
      <Setter Property="Background" Value="{DynamicResource Button}"/>
      <Setter Property="Margin" Value="0,2"/>
      <Setter Property="Padding" Value="10,4"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{DynamicResource Line}" BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{DynamicResource ButtonHover}"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="{DynamicResource Accent}"/><Setter TargetName="b" Property="BorderThickness" Value="2"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Background" Value="{DynamicResource Accent}"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.45"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- tabs, filter chips and on/off buttons share one look -->
    <ControlTemplate x:Key="PillTemplate" TargetType="ToggleButton">
      <Border x:Name="b" Background="{DynamicResource Button}" BorderBrush="{DynamicResource Line}" BorderThickness="1" CornerRadius="6" Padding="14,4">
        <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
      </Border>
      <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{DynamicResource ButtonHover}"/></Trigger>
        <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="{DynamicResource Accent}"/><Setter TargetName="b" Property="BorderThickness" Value="2"/></Trigger>
        <Trigger Property="IsChecked" Value="True">
          <Setter TargetName="b" Property="Background" Value="{DynamicResource CardSelected}"/>
          <Setter TargetName="b" Property="BorderBrush" Value="{DynamicResource Accent}"/>
        </Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate>
    <Style x:Key="Pill" TargetType="RadioButton">
      <Setter Property="Foreground" Value="{DynamicResource Fg}"/>
      <Setter Property="Margin" Value="0,0,6,6"/>
      <Setter Property="Template" Value="{StaticResource PillTemplate}"/>
    </Style>
    <Style x:Key="Switch" TargetType="ToggleButton">
      <Setter Property="Foreground" Value="{DynamicResource Fg}"/>
      <Setter Property="Margin" Value="0,2"/>
      <Setter Property="Template" Value="{StaticResource PillTemplate}"/>
    </Style>

    <Style x:Key="ModelCard" TargetType="CheckBox">
      <Setter Property="Foreground" Value="{DynamicResource Fg}"/>
      <Setter Property="Width" Value="272"/>
      <Setter Property="Margin" Value="0,0,6,6"/>
      <Setter Property="BorderBrush" Value="{DynamicResource Line}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border x:Name="b" Background="{DynamicResource Card}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" Padding="8,6">
              <StackPanel Orientation="Horizontal">
                <Border x:Name="box" Width="16" Height="16" CornerRadius="3" BorderThickness="1" BorderBrush="{DynamicResource Muted}" Background="Transparent" Margin="0,0,8,0" VerticalAlignment="Center">
                  <TextBlock x:Name="tick" Text="&#x2713;" Visibility="Hidden" Foreground="White" FontSize="11" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                </Border>
                <ContentPresenter VerticalAlignment="Center"/>
              </StackPanel>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{DynamicResource CardHover}"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="{DynamicResource Accent}"/><Setter TargetName="b" Property="BorderThickness" Value="2"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="b" Property="Background" Value="{DynamicResource CardSelected}"/>
                <Setter TargetName="b" Property="BorderBrush" Value="{DynamicResource Accent}"/>
                <Setter TargetName="box" Property="Background" Value="{DynamicResource Accent}"/>
                <Setter TargetName="tick" Property="Visibility" Value="Visible"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="CategoryHeader" TargetType="Button">
      <Setter Property="Foreground" Value="{DynamicResource Heading}"/>
      <Setter Property="FontFamily" Value="Consolas"/>
      <Setter Property="FontSize" Value="16"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="HorizontalAlignment" Value="Left"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,8,0,6"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="Transparent" BorderThickness="0,0,0,1" BorderBrush="Transparent">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="{DynamicResource Accent}"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="SideHeading" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{DynamicResource Heading}"/>
      <Setter Property="FontFamily" Value="Consolas"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Margin" Value="0,10,0,4"/>
    </Style>
    <Style TargetType="TextBox">
      <Setter Property="Background" Value="{DynamicResource Card}"/>
      <Setter Property="Foreground" Value="{DynamicResource Fg}"/>
      <Setter Property="CaretBrush" Value="{DynamicResource Fg}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource Line}"/>
      <Setter Property="Padding" Value="6,3"/>
    </Style>
    <Style TargetType="PasswordBox">
      <Setter Property="Background" Value="{DynamicResource Card}"/>
      <Setter Property="Foreground" Value="{DynamicResource Fg}"/>
      <Setter Property="CaretBrush" Value="{DynamicResource Fg}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource Line}"/>
      <Setter Property="Padding" Value="6,3"/>
    </Style>
  </Window.Resources>

  <Grid x:Name="Layout">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <DockPanel Grid.Row="0" Margin="10,10,10,4" LastChildFill="False">
      <RadioButton x:Name="TabModels" Style="{StaticResource Pill}" GroupName="tab" Content="Models" IsChecked="True"/>
      <RadioButton x:Name="TabTrending" Style="{StaticResource Pill}" GroupName="tab" Content="Trending"/>
      <RadioButton x:Name="TabKnowledge" Style="{StaticResource Pill}" GroupName="tab" Content="Knowledge"/>
      <RadioButton x:Name="TabSoftware" Style="{StaticResource Pill}" GroupName="tab" Content="Software"/>
      <Button x:Name="HelpButton" DockPanel.Dock="Right" Content="Help" Margin="8,0,0,6"/>
      <Button x:Name="OptionsButton" DockPanel.Dock="Right" Content="Options" Margin="8,0,0,6" ToolTip="Timetable, speed, folders and all other settings (S)"/>
      <Button x:Name="ManagerButton" DockPanel.Dock="Right" Content="Download manager" Margin="8,0,0,6"/>
      <Slider x:Name="ScaleSlider" AutomationProperties.Name="Text size" DockPanel.Dock="Right" Width="110" Minimum="0.8" Maximum="1.5" Value="1" TickFrequency="0.05" IsSnapToTickEnabled="True" IsMoveToPointEnabled="True" VerticalAlignment="Center" ToolTip="Text size" Margin="4,0,0,6"/>
      <TextBlock DockPanel.Dock="Right" Text="Text size" VerticalAlignment="Center" Margin="12,0,0,6"/>
      <Grid DockPanel.Dock="Right" Width="240" Margin="0,0,0,6">
        <TextBox x:Name="SearchBox" AutomationProperties.Name="Search the list" VerticalContentAlignment="Center"/>
        <TextBlock x:Name="SearchHint" Text="Search (Ctrl+F)" Foreground="{DynamicResource Muted}" IsHitTestVisible="False" VerticalAlignment="Center" Margin="10,0,0,0"/>
      </Grid>
    </DockPanel>

    <StackPanel x:Name="OptStore" Visibility="Collapsed">
      <StackPanel x:Name="OptEngine">
            <TextBlock Style="{StaticResource SideHeading}" Text="Download engine"/>
            <ComboBox x:Name="EngineBox" AutomationProperties.Name="Download engine" Margin="0,2"/>
            <TextBlock Text="Downloads at once" Margin="0,6,0,2"/>
            <ComboBox x:Name="MaxBox" AutomationProperties.Name="Downloads at once" Margin="0,2">
              <ComboBoxItem Content="1"/><ComboBoxItem Content="2"/><ComboBoxItem Content="3"/><ComboBoxItem Content="4"/>
            </ComboBox>
      </StackPanel>
      <StackPanel x:Name="OptPack">
            <TextBlock Style="{StaticResource SideHeading}" Text="Save space"/>
            <TextBlock Text="Pack finished downloads" Margin="0,0,0,2"/>
            <ComboBox x:Name="ArchiveBox" AutomationProperties.Name="Pack finished downloads" Margin="0,2" ToolTip="Original weights shrink by about a quarter. GGUF files hardly shrink and are left alone.">
              <ComboBoxItem Content="Never" Tag="off"/><ComboBoxItem Content="When it saves space" Tag="smart"/><ComboBoxItem Content="Always" Tag="always"/>
            </ComboBox>
      </StackPanel>
      <StackPanel x:Name="OptList">
            <TextBlock Style="{StaticResource SideHeading}" Text="The list"/>
            <TextBlock Text="Refresh the list by itself" Margin="0,0,0,2"/>
            <ComboBox x:Name="RefreshBox" AutomationProperties.Name="Refresh the list by itself" Margin="0,2" ToolTip="Finds new models and refreshes trending, scores and download counts, also while this app is closed">
              <ComboBoxItem Content="Every 12 hours" Tag="12"/><ComboBoxItem Content="Every 6 hours" Tag="6"/><ComboBoxItem Content="Once a day" Tag="24"/><ComboBoxItem Content="Never" Tag="0"/>
            </ComboBox>
      </StackPanel>
      <StackPanel x:Name="OptPrivacy">
            <TextBlock Style="{StaticResource SideHeading}" Text="Privacy"/>
            <TextBlock x:Name="ProxyText" TextWrapping="Wrap" Foreground="{DynamicResource Muted}" Margin="0,0,0,4"/>
            <Button x:Name="ProxyButton" Content="Set Proxy..." ToolTip="Sites see the address of the proxy instead of yours"/>
            <Button x:Name="ProxyTestButton" Content="Show What Sites See"/>
            <Button x:Name="TokenButton" Content="Hugging Face Token..."/>
      </StackPanel>
      <StackPanel x:Name="OptLook">
            <TextBlock Style="{StaticResource SideHeading}" Text="Look"/>
      <Button x:Name="ThemeButton" Content="Light theme" Margin="0,4,0,0" HorizontalAlignment="Left"/>
      </StackPanel>
    </StackPanel>
    <Grid Grid.Row="1">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="220"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>
      <Border Grid.Column="0" Background="{DynamicResource Panel}" BorderBrush="{DynamicResource Line}" BorderThickness="1" CornerRadius="8" Margin="10,0,10,0">
        <ScrollViewer VerticalScrollBarVisibility="Auto">
          <StackPanel Margin="10,2,10,10">
            <TextBlock Style="{StaticResource SideHeading}" Text="Actions"/>
            <Button x:Name="DownloadButton" Content="Download Selected"/>
            <Button x:Name="PauseButton" Content="Pause All (P)"/>
            <Button x:Name="StopButton" Content="Stop Task" IsEnabled="False" ToolTip="Stops the check, scan or test that is running. Downloads are not affected."/>
            <Button x:Name="ResumeButton" Content="Resume Unfinished"/>
            <Button x:Name="LinkButton" Content="Add by Link... (N)" ToolTip="Paste a link from Hugging Face or GitHub, or a direct link to a file"/>
            <Button x:Name="RemoteButton" Content="Phone Remote... (W)" ToolTip="See and control your downloads from your phone"/>
            <Button x:Name="VerifyButton" Content="Verify Selected"/>
            <TextBlock Style="{StaticResource SideHeading}" Text="Save space"/>
            <Button x:Name="PackButton" Content="Pack Ticked Now"/>
            <Button x:Name="UnpackButton" Content="Unpack Ticked"/>
            <TextBlock Style="{StaticResource SideHeading}" Text="Tools"/>
            <Button x:Name="SumButton" Content="Verify a File: MD5 / SHA (M)" ToolTip="Pick a file and compare it with a checksum its publisher lists, or with one you paste"/>
            <TextBlock x:Name="RefreshText" TextWrapping="Wrap" Foreground="{DynamicResource Muted}" Margin="0,4,0,4"/>
            <Button x:Name="RefreshButton" Content="Refresh Everything Now" ToolTip="New models, trending, scores and download counts in one go"/>
            <Button x:Name="TrendButton" Content="Refresh Trending (T)" ToolTip="Fetch what is popular now on Hugging Face and OpenRouter"/>
            <Button x:Name="ProtectButton" Content="Add Repair Data" ToolTip="Make PAR2 repair data for the ticked downloads"/>
            <Button x:Name="RepairButton" Content="Check and Repair" ToolTip="Check the ticked downloads against their repair data"/>
            <Button x:Name="ScanButton" Content="Scan for Unsafe Code" ToolTip="Run ModelScan on the ticked downloads"/>
            <Button x:Name="FitButton" Content="What Fits My GPU?" ToolTip="Ask llmfit which language models fit a graphics card"/>
            <Button x:Name="LinksButton" Content="Check All Links" ToolTip="Check that every entry in the list still exists"/>
            <Button x:Name="StatsButton" Content="Refresh Download Counts" ToolTip="Fetch fresh download numbers from Hugging Face"/>
            <TextBlock Style="{StaticResource SideHeading}" Text="My PC and speed"/>
            <TextBlock x:Name="HwText" Text="Graphics card and processor not read yet." TextWrapping="Wrap" Foreground="{DynamicResource Muted}" Margin="0,0,0,4"/>
            <StackPanel x:Name="MeterPanel" Margin="0,2,0,8"/>
            <TextBlock x:Name="RatingLegend" TextWrapping="Wrap" FontSize="11" Margin="0,0,0,6" ToolTip="Worked out from your graphics card, computer memory and the free space on the download drive. Shows once your PC has been read.">
              <Run Text="&#x25A0; Green" Foreground="{DynamicResource Good}" FontWeight="Bold"/><Run Text=" runs well" Foreground="{DynamicResource Muted}"/><LineBreak/>
              <Run Text="&#x25A0; Yellow" Foreground="{DynamicResource Warn}" FontWeight="Bold"/><Run Text=" medium or slower" Foreground="{DynamicResource Muted}"/><LineBreak/>
              <Run Text="&#x25A0; Red" Foreground="{DynamicResource Bad}" FontWeight="Bold"/><Run Text=" poor or will not fit" Foreground="{DynamicResource Muted}"/>
            </TextBlock>
            <Button x:Name="HwButton" Content="Detect GPU, CPU and RAM (G)" ToolTip="Reads your graphics card, processor, memory and drives. Everything stays on this PC."/>
            <Button x:Name="HwEditButton" Content="Set Memory by Hand..." ToolTip="Type your video memory and computer memory in GB, for example 24 64"/>
            <Button x:Name="SpeedButton" Content="Test My Speed" ToolTip="Tries every engine for a few seconds and keeps the fastest"/>
            <Button x:Name="AboutButton" Content="Save Description and Licence" ToolTip="For the ticked downloads, or for all that have none yet. New downloads get them by themselves."/>
            <Button x:Name="UpdatesButton" Content="Check for Newer Versions" ToolTip="Compare your downloads with what is on Hugging Face now"/>
            <Button x:Name="ImportLmButton" Content="Import Ticked to LM Studio" ToolTip="Link the GGUF files of ticked downloads into LM Studio's models folder (copies if on another drive)"/>
            <Button x:Name="ImportOllamaButton" Content="Import Ticked to Ollama" ToolTip="Add ticked single-file GGUF downloads to Ollama"/>
            <TextBlock Style="{StaticResource SideHeading}" Text="Selection"/>
            <TextBlock x:Name="CountText" Text="Selected: 0" Margin="0,0,0,4" TextWrapping="Wrap"/>
            <TextBlock x:Name="RoomText" Margin="0,0,0,6" TextWrapping="Wrap" FontSize="11.5" Visibility="Collapsed"/>
            <Button x:Name="ClearButton" Content="Clear Selection"/>
            <ToggleButton x:Name="DownloadedSwitch" Style="{StaticResource Switch}" Content="Show Downloaded"/>
            <Button x:Name="CollapseButton" Content="Collapse All Categories"/>
            <Button x:Name="ExpandButton" Content="Expand All Categories"/>
            <Button x:Name="ArchiveButton" Content="Archive Tools (K)" FontWeight="SemiBold" ToolTip="Planner, several drives, second copies, health checks, rules, speed trials and alerts"/>
            <Button x:Name="SaveButton" Content="Save Selection..."/>
            <Button x:Name="LoadButton" Content="Load Selection..."/>
            <TextBlock Style="{StaticResource SideHeading}" Text="Folder"/>
            <TextBlock x:Name="FolderText" TextWrapping="Wrap" Foreground="{DynamicResource Muted}" Margin="0,0,0,4"/>
            <Button x:Name="FolderButton" Content="Change Folder..."/>
            <Button x:Name="OpenButton" Content="Open Folder"/>
            <Button x:Name="TreeButton" Content="Organize into Folders... (B)" ToolTip="Sorts your downloads into Models, Software and Knowledge, with the sections of this list. You see the plan first."/>
            <ToggleButton x:Name="LogSwitch" Style="{StaticResource Switch}" Content="Status Log" IsChecked="True" Margin="0,12,0,2"/>
            <TextBlock Text="A coloured letter marks a Core pick." TextWrapping="Wrap" Foreground="{DynamicResource Muted}" FontSize="11" Margin="0,8,0,0"/>
          </StackPanel>
        </ScrollViewer>
      </Border>
      <DockPanel Grid.Column="1" Margin="0,0,4,0">
        <WrapPanel DockPanel.Dock="Top">
          <RadioButton x:Name="ChipAll" Style="{StaticResource Pill}" GroupName="set" Content="All" Tag="" IsChecked="True"/>
          <RadioButton x:Name="ChipCore" Style="{StaticResource Pill}" GroupName="set" Content="Core" Tag="Core"/>
          <RadioButton x:Name="ChipExtra" Style="{StaticResource Pill}" GroupName="set" Content="Extra" Tag="Extra"/>
          <RadioButton x:Name="ChipSmall" Style="{StaticResource Pill}" GroupName="set" Content="Small" Tag="Small"/>
          <RadioButton x:Name="ChipLic" Style="{StaticResource Pill}" GroupName="set" Content="Restricted licence" Tag="Lic"/>
          <RadioButton x:Name="ChipUnc" Style="{StaticResource Pill}" GroupName="set" Content="Abliterated / uncensored" Tag="Unc"/>
          <RadioButton x:Name="ChipFit" Style="{StaticResource Pill}" GroupName="set" Content="Fits my GPU" Tag="Fit" ToolTip="Only models that fit your graphics card. Reads your PC the first time."/>
          <RadioButton x:Name="ChipNew" Style="{StaticResource Pill}" GroupName="set" Content="Just added" Tag="New" ToolTip="Added to the list in the last two weeks"/>
          <RadioButton x:Name="ChipRisk" Style="{StaticResource Pill}" GroupName="set" Content="Disappearing" Tag="Risk" ToolTip="Gone, locked, moved or changed at the source. The ones you do not have come first."/>
        </WrapPanel>
        <WrapPanel DockPanel.Dock="Top" Margin="0,0,0,2">
          <TextBlock Text="Sort" VerticalAlignment="Center" Margin="2,0,6,6"/>
          <ComboBox x:Name="SortBox" AutomationProperties.Name="Sort the list" Width="210" Margin="0,0,6,6"/>
          <ToggleButton x:Name="SortRev" Style="{StaticResource Switch}" Content="Reverse" Margin="0,0,16,6" ToolTip="Flip the sort order"/>
          <TextBlock Text="Downloads (30 days)" VerticalAlignment="Center" Margin="0,0,6,6"/>
          <ComboBox x:Name="MinBox" AutomationProperties.Name="Minimum downloads in the last 30 days" Width="110" Margin="0,0,6,6" SelectedIndex="0">
            <ComboBoxItem Content="Any" Tag="0"/>
            <ComboBoxItem Content="1,000+" Tag="1000"/>
            <ComboBoxItem Content="10,000+" Tag="10000"/>
            <ComboBoxItem Content="100,000+" Tag="100000"/>
            <ComboBoxItem Content="1,000,000+" Tag="1000000"/>
          </ComboBox>
        </WrapPanel>
        <WrapPanel x:Name="PlacesPanel" DockPanel.Dock="Top" Margin="0,0,0,2" Visibility="Collapsed"/>
        <ScrollViewer x:Name="Scroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
          <StackPanel x:Name="Content">
            <WrapPanel x:Name="SortedPanel" Visibility="Collapsed"/>
          </StackPanel>
        </ScrollViewer>
      </DockPanel>
    </Grid>

    <TextBox x:Name="LogBox" AutomationProperties.Name="Status log" Grid.Row="2" Height="110" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" FontFamily="Consolas" Margin="10,8,10,0"/>
    <StackPanel Grid.Row="3" Margin="10,6,10,10">
      <TextBlock x:Name="StatusText" AutomationProperties.LiveSetting="Polite" Text="Ready. Tick the models you want, then press Download Selected." Margin="0,0,0,4" TextTrimming="CharacterEllipsis"/>
      <ProgressBar x:Name="Progress" AutomationProperties.Name="Progress" Height="7" Minimum="0" Maximum="100" Background="{DynamicResource Card}" Foreground="{DynamicResource Good}" BorderThickness="0"/>
    </StackPanel>
  </Grid>
</Window>
'@

$DialogXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="AI Model Downloader" Width="640" SizeToContent="Height" ResizeMode="NoResize"
        WindowStartupLocation="CenterOwner" ShowInTaskbar="False" FontFamily="Segoe UI" FontSize="12.5">
  <StackPanel Margin="14">
    <TextBox x:Name="Recent" IsReadOnly="True" MaxHeight="260" VerticalScrollBarVisibility="Auto" TextWrapping="Wrap" FontFamily="Consolas"/>
    <TextBlock x:Name="PromptText" TextWrapping="Wrap" Margin="0,10,0,6"/>
    <TextBox x:Name="Answer"/>
    <PasswordBox x:Name="Secret" Visibility="Collapsed"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,12,0,0">
      <Button x:Name="OkButton" Content="OK" Width="90" IsDefault="True" Margin="0,0,8,0"/>
      <Button x:Name="CancelButton" Content="Cancel" Width="90" IsCancel="True"/>
    </StackPanel>
  </StackPanel>
</Window>
'@

$SumXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Verify a file" Width="720" Height="660" MinWidth="480" MinHeight="420"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13">
  <DockPanel Margin="16">
    <TextBlock DockPanel.Dock="Top" Text="File" FontWeight="SemiBold"/>
    <DockPanel DockPanel.Dock="Top" Margin="0,4,0,12">
      <Button x:Name="BrowseButton" DockPanel.Dock="Right" Content="Other file..." Margin="8,0,0,0" MinWidth="100" ToolTip="Pick any file on this PC"/>
      <ComboBox x:Name="FileBox" AutomationProperties.Name="Downloaded file" MinHeight="30" VerticalContentAlignment="Center"/>
    </DockPanel>
    <TextBlock DockPanel.Dock="Top" Text="Checksum it should have" FontWeight="SemiBold"/>
    <TextBlock x:Name="ListHint" DockPanel.Dock="Top" TextWrapping="Wrap" Margin="0,3,0,3"/>
    <StackPanel x:Name="SumList" DockPanel.Dock="Top"/>
    <RadioButton x:Name="PasteChoice" DockPanel.Dock="Top" GroupName="Sum" Margin="0,5,0,3" Content="One that I paste (MD5, SHA-1, SHA-256 or SHA-512)"/>
    <TextBox x:Name="PasteBox" DockPanel.Dock="Top" FontFamily="Consolas" AutomationProperties.Name="Checksum that I paste" Margin="20,0,0,0"/>
    <WrapPanel DockPanel.Dock="Top" Margin="0,14,0,10">
      <Button x:Name="VerifyFileButton" Content="Verify this file" MinWidth="130" FontWeight="SemiBold" IsDefault="True"/>
      <Button x:Name="AllTickedButton" Content="Check everything ticked" Margin="8,0,0,0"/>
    </WrapPanel>
    <TextBlock x:Name="Verdict" DockPanel.Dock="Top" FontSize="21" FontWeight="SemiBold" TextWrapping="Wrap"/>
    <TextBox x:Name="Details" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" FontFamily="Consolas" FontSize="12.5" Margin="0,6,0,0" VerticalContentAlignment="Top" AutomationProperties.Name="Result"/>
  </DockPanel>
</Window>
'@

$ManagerXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Download manager" Width="660" Height="620" MinWidth="420" MinHeight="260"
        ShowInTaskbar="False" FontFamily="Segoe UI" FontSize="12.5">
  <DockPanel Margin="12">
    <DockPanel DockPanel.Dock="Top" LastChildFill="False">
      <Button x:Name="AllButton" DockPanel.Dock="Right" Content="Pause all" MinWidth="90"/>
      <Button x:Name="RestButton" DockPanel.Dock="Right" Content="Pause the rest" MinWidth="110" Margin="0,0,8,0" ToolTip="What is running carries on. Everything that waits is put on hold. (O)"/>
      <TextBlock x:Name="TotalText" DockPanel.Dock="Left" TextWrapping="Wrap" VerticalAlignment="Center" MaxWidth="400"/>
    </DockPanel>
    <ProgressBar x:Name="TotalBar" DockPanel.Dock="Top" AutomationProperties.Name="All downloads together" Height="7" Maximum="100" Margin="0,8,0,8" BorderThickness="0"/>
    <WrapPanel DockPanel.Dock="Top" Margin="0,0,0,6">
      <Button x:Name="EstButton" Content="Estimate speeds" Margin="0,2,8,2" ToolTip="Tests a few megabytes of everything that waits (V)"/>
      <Button x:Name="SizeButton" Content="Sort by size: smallest first" Margin="0,2,8,2" ToolTip="Changes the order of the queue (Z)"/>
      <Button x:Name="FastButton" Content="Fastest first" Margin="0,2,8,2" ToolTip="Puts the highest estimated speed on top"/>
      <Button x:Name="FilesButton" Content="Show all files" Margin="0,2,8,2" ToolTip="The separate files of every item (F)"/>
    </WrapPanel>
    <TextBlock x:Name="RoomText" DockPanel.Dock="Top" Margin="0,0,0,8" TextWrapping="Wrap" Visibility="Collapsed"/>
    <WrapPanel x:Name="GroupBar" DockPanel.Dock="Top" Margin="0,0,0,6" Visibility="Collapsed">
      <Button x:Name="TickAll" Content="Select all" Margin="0,2,8,2"/>
      <Button x:Name="TickNone" Content="Select none" Margin="0,2,8,2"/>
      <Button x:Name="TickPaused" Content="Select paused" Margin="0,2,8,2"/>
      <Button x:Name="TickFailed" Content="Select failed" Margin="0,2,8,2"/>
    </WrapPanel>
    <WrapPanel x:Name="GroupDo" DockPanel.Dock="Top" Margin="0,0,0,6" Visibility="Collapsed">
      <TextBlock x:Name="GroupText" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,2,12,2"/>
      <Button x:Name="GroupPause" Content="Pause" Margin="0,2,8,2"/>
      <Button x:Name="GroupPlay" Content="Resume" Margin="0,2,8,2"/>
      <Button x:Name="GroupTop" Content="Move to the front" Margin="0,2,8,2"/>
      <Button x:Name="GroupRemove" Content="Remove" Margin="0,2,8,2" ToolTip="Takes them out of the queue. What was fetched stays on the drive."/>
    </WrapPanel>
    <ScrollViewer x:Name="RowScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
      <StackPanel x:Name="Rows"/>
    </ScrollViewer>
  </DockPanel>
</Window>
'@

function New-Brush([string]$Color) {
    [System.Windows.Media.SolidColorBrush]::new([System.Windows.Media.ColorConverter]::ConvertFromString($Color))
}

function Set-Theme([string]$Name) {
    if (-not $Themes.ContainsKey($Name)) { $Name = 'Dark' }
    $script:Theme = $Name
    $t = $Themes[$Name]
    $res = $script:Window.Resources
    foreach ($key in $t.Keys) {
        if ($key -notin 'Top', 'Bottom') { $res[$key] = New-Brush $t[$key] }
    }
    $res['WindowBg'] = [System.Windows.Media.LinearGradientBrush]::new(
        [System.Windows.Media.ColorConverter]::ConvertFromString($t.Top),
        [System.Windows.Media.ColorConverter]::ConvertFromString($t.Bottom), 90.0)
    $script:UI.ThemeButton.Content = if ($Name -eq 'Dark') { 'Light theme' } else { 'Dark theme' }
}

function Add-Log([string]$Line) {
    $script:Recent.Add($Line)
    Add-WebLog $Line
    while ($script:Recent.Count -gt 60) { $script:Recent.RemoveAt(0) }
    $script:UI.LogBox.AppendText("$Line`r`n")
    $script:UI.LogBox.ScrollToEnd()
    if ($Line.StartsWith('WARNING')) { $script:UI.LogSwitch.IsChecked = $true; $script:Warned = $true }
}

function Read-LogQueue {
    $line = $null
    while ($script:Shared.Log.TryDequeue([ref]$line)) { if ("$line".Trim()) { Add-Log "$line".Trim("`r", "`n") } }
}

function Show-Message([string]$Text) {
    $null = [System.Windows.MessageBox]::Show($script:Window, $Text, 'AI Model Downloader')
}

function Confirm-Message([string]$Text) {
    [System.Windows.MessageBox]::Show($script:Window, $Text, 'AI Model Downloader', 'YesNo', 'Question') -eq 'Yes'
}

# Returns what was typed, or '' on Cancel.
# Pending = the question of a download: the dialog closes by itself when it is answered on the phone. YesNo = two buttons, answer y or ''.
function Show-InputDialog([string]$Prompt, [bool]$Secure, [string]$Default = '', $Pending = $null, [bool]$YesNo = $false) {
    $dialog = [System.Windows.Markup.XamlReader]::Parse($DialogXaml)
    $dialog.Resources.MergedDictionaries.Add($script:Window.Resources)
    $dialog.Background = $script:Window.Resources['Panel']
    $dialog.Foreground = $script:Window.Resources['Fg']
    $dialog.Owner = $script:Window
    $recent = $dialog.FindName('Recent')
    $answer = $dialog.FindName('Answer')
    $secret = $dialog.FindName('Secret')
    $recent.Text = ($script:Recent -join "`r`n")
    $recent.ScrollToEnd()
    $dialog.FindName('PromptText').Text = $Prompt
    $answer.Text = $Default
    $answer.SelectAll()
    if ($Secure) { $answer.Visibility = 'Collapsed'; $secret.Visibility = 'Visible'; $null = $secret.Focus() }
    else { $null = $answer.Focus() }
    if ($YesNo) { $answer.Visibility = 'Collapsed'; $dialog.FindName('OkButton').Content = 'Yes'; $dialog.FindName('CancelButton').Content = 'No'; $null = $dialog.FindName('OkButton').Focus() }
    $dialog.FindName('OkButton').Add_Click({ [System.Windows.Window]::GetWindow($this).DialogResult = $true })
    if ($Pending) { $script:AskDialog = @{ Window = $dialog; Shared = $Pending.Shared; Id = $Pending.Ask.Id } }
    try { $yes = $dialog.ShowDialog() } finally { $script:AskDialog = $null }
    if (-not $yes) { return '' }
    if ($YesNo) { return 'y' }
    if ($Secure) { return $secret.Password }
    return $answer.Text
}

function Resolve-Ask {
    Start-Sleep -Milliseconds 120; Read-LogQueue    # the list of choices has to be there before the question
    $pending = Get-PendingAsk
    if (-not $pending) { return }
    $ask = $pending.Ask
    $answer = ''
    try {
        Read-LogQueue
        if ($ask.Prompt -match '\[(y/N|Y/n)\]') { $answer = if (Show-InputDialog ($ask.Prompt -replace '\s*\[(y/N|Y/n)\]', '') $false '' $pending $true) { 'y' } else { 'n' } }
        else { $answer = Show-InputDialog $ask.Prompt $ask.Secure "$($ask.Default)" $pending }
    }
    finally {
        # Always answer, or the worker would wait. The number keeps a late answer from landing on the next question.
        # When the question is gone, the phone or the clock was faster, and their answer stands.
        if ($pending.Shared.Ask -and $pending.Shared.Ask.Id -eq $ask.Id) { $pending.Shared.Ask = $null; $pending.Shared.Answer = @{ Id = $ask.Id; Text = "$answer" } }
    }
}

# ---- the download manager window
$script:Manager = $null
$script:ManagerRows = @{}

function New-RowButton([string]$Text, [string]$Label, [string]$Name, [string]$Action) {
    $b = [System.Windows.Controls.Button]::new()
    $b.Content = $Text; $b.ToolTip = $Label; $b.Tag = @($Name, $Action)
    $b.Margin = [System.Windows.Thickness]::new(6, 0, 0, 0); $b.MinWidth = 34
    [System.Windows.Automation.AutomationProperties]::SetName($b, "$Label, $Name")
    $b.Add_Click({ $name, $action = $this.Tag; Invoke-QueueAction $action $name; Update-Manager })
    return $b
}

function New-Text([string]$Text, [string]$Color, [double]$Size = 12.5) {
    $x = [System.Windows.Controls.TextBlock]::new()
    $x.Text = $Text; $x.FontSize = $Size; $x.TextTrimming = 'CharacterEllipsis'
    if ($Color) { $x.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Color) }
    return $x
}

function New-Bar([double]$Height) {
    $b = [System.Windows.Controls.ProgressBar]::new()
    $b.Maximum = 100; $b.Height = $Height; $b.BorderThickness = [System.Windows.Thickness]::new(0); $b.Margin = [System.Windows.Thickness]::new(0, 4, 0, 4)
    $b.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Good')
    $b.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'CardHover')
    return $b
}

$StateWords = @{ active = 'Downloading'; finishing = 'Finishing'; pausing = 'Pausing...'; next = 'Next in line'; waiting = 'Waiting'; paused = 'Paused'; failed = 'Stopped after errors'; packing = 'Packing in the background' }
function Get-Percent($v) { if ($v.Total -gt 0) { [math]::Min(100.0, 100.0 * $v.Done / $v.Total) } else { 0.0 } }

function New-ManagerRow($v) {
    $box = [System.Windows.Controls.StackPanel]::new()
    $box.Margin = [System.Windows.Thickness]::new(0, 0, 6, 12)
    $line = [System.Windows.Controls.DockPanel]::new()
    $toggle = New-RowButton '' 'Pause or continue' $v.Name 'pause'
    $top = New-RowButton ([string][char]0x2191) 'Move to the front' $v.Name 'top'
    $remove = New-RowButton ([string][char]0x2715) 'Remove from here' $v.Name 'remove'
    foreach ($b in $remove, $top, $toggle) { [System.Windows.Controls.DockPanel]::SetDock($b, 'Right'); $null = $line.Children.Add($b) }
    if ($v.State -eq 'packing') { $toggle.Visibility = 'Collapsed'; $top.Visibility = 'Collapsed' }
    $hold = if ($v.State -ne 'packing') { Add-RowHandles $line $v.Name } else { @{} }
    $title = New-Text $v.Name '' 13.5
    $title.FontWeight = 'SemiBold'; $title.VerticalAlignment = 'Center'
    $null = $line.Children.Add($title)
    $state = New-Text '' 'Muted'
    $bar = New-Bar 7
    [System.Windows.Automation.AutomationProperties]::SetName($bar, "Progress of $($v.Name)")
    $numbers = New-Text '' ''
    $numbers.TextWrapping = 'Wrap'
    $files = [System.Windows.Controls.StackPanel]::new()
    $files.Margin = [System.Windows.Thickness]::new(14, 4, 0, 0)
    $more = [System.Windows.Controls.Button]::new(); $more.HorizontalAlignment = 'Left'; $more.Tag = $v.Name; $more.Margin = [System.Windows.Thickness]::new(0, 5, 0, 0)
    $more.Add_Click({ $n = "$($this.Tag)"; if (-not $script:PartsOpen.Remove($n)) { $null = $script:PartsOpen.Add($n) }; $script:PartsAt = [DateTime]::MinValue; Update-Manager })
    if ($v.State -eq 'packing') { $more.Visibility = 'Collapsed' }
    $parts = New-Text '' 'Muted' 12; $parts.TextWrapping = 'Wrap'
    $scroll = [System.Windows.Controls.ScrollViewer]::new(); $scroll.MaxHeight = 240; $scroll.VerticalScrollBarVisibility = 'Auto'; $scroll.Margin = [System.Windows.Thickness]::new(14, 5, 0, 0); $scroll.Content = $parts; $scroll.Visibility = 'Collapsed'
    foreach ($x in $line, $state, $bar, $numbers, $files, $more, $scroll) { $null = $box.Children.Add($x) }
    if ($v.State -ne 'packing') { Add-RowMenu $box $v.Name; $box.ToolTip = 'Right click to change where it goes' }
    return @{ Box = $box; Toggle = $toggle; State = $state; Bar = $bar; Numbers = $numbers; Files = $files; FileRows = @{}; More = $more; Parts = $parts; Scroll = $scroll; Grip = $hold.Grip; Tick = $hold.Tick; Top = $top }
}

$script:PartsOpen = [System.Collections.Generic.HashSet[string]]::new(); $script:PartsAt = [DateTime]::MinValue; $script:PartsAll = $false
function Switch-Parts { $script:PartsAll = -not $script:PartsAll; $script:PartsOpen.Clear(); if ($script:PartsAll) { foreach ($i in $script:Items) { $null = $script:PartsOpen.Add($i.Name) } }; $script:PartsAt = [DateTime]::MinValue; Update-Manager }
function Invoke-ManagerTool([scriptblock]$Do) { try { $t = & $Do; if ($t) { Add-Log "$t" } } catch { Show-Message $_.Exception.Message }; Update-Manager }

# Refreshes the numbers. Rows are only rebuilt when the list itself changed, so buttons keep the keyboard focus.
function Update-Manager {
    $view = @(Get-QueueView)
    $script:UI.ManagerButton.Content = if ($view.Count) { "Download manager ($($view.Count))" } else { 'Download manager' }
    $script:UI.PauseButton.Content = if ($script:Going) { 'Pause All (P)' } else { 'Continue All (P)' }
    if (-not $script:Manager -or -not $script:Manager.IsVisible -or $script:RowDrag) { return }    # not under your hand while you drag
    $ui = $script:ManagerUI
    $view = @($view | Where-Object { $_.State -in 'active', 'pausing' }) + @($view | Where-Object { $_.State -eq 'finishing' }) + @($view | Where-Object { $_.State -notin 'active', 'pausing', 'finishing' })
    $down = @($view | Where-Object { $_.State -ne 'packing' })
    $done = [double]($down | Measure-Object Done -Sum).Sum
    $total = [double]($down | Measure-Object Total -Sum).Sum
    $rate = [double]($down | Measure-Object Rate -Sum).Sum
    $ui.AllButton.Content = if ($script:Going) { 'Pause all' } else { 'Start all' }
    $ui.AllButton.IsEnabled = [bool]$down.Count
    $rest = Get-RestAction
    $ui.RestButton.Content = if ($rest -eq 'playrest') { 'Continue the rest' } else { 'Pause the rest' }
    $ui.RestButton.IsEnabled = [bool]$rest
    $ui.TotalText.Text = if (-not $view.Count) { 'The queue is empty. Tick something in the list and press Download Selected.' } else {
        $text = "$(@($down | Where-Object { $_.State -in 'active', 'pausing' }).Count) running, $(if ($n = @($down | Where-Object { $_.State -eq 'finishing' }).Count) { "$n finishing, " })$(@($down | Where-Object { $_.State -notin 'active', 'pausing', 'finishing' }).Count) in the queue.  $(Format-Size ([long]$done)) of $(Format-Size ([long]$total))"
        if ($rate -gt 0) { $text += ",  $(Format-Size ([long]$rate))/s,  $(Format-Left (($total - $done) / $rate))" }
        $lines = @(Get-NetLines); if ($lines.Count) { $text += "  $($lines -join ' ')" }
        $peek = Get-PeekText (Get-PeekView $view); if ($peek) { $text += "  $peek" }
        $text
    }
    $ui.EstButton.Content = if ($script:PeekAll) { "Stop the test ($($script:PeekDone) of $($script:PeekAll))" } else { 'Estimate speeds' }
    $ui.SizeButton.Content = "Sort by size: $(if ($script:SizeDown) { 'largest' } else { 'smallest' }) first"
    $ui.FilesButton.Content = if ($script:PartsAll) { 'Hide all files' } else { 'Show all files' }
    foreach ($b in 'EstButton', 'SizeButton', 'FastButton', 'FilesButton') { $ui[$b].IsEnabled = [bool]$down.Count }
    $partsDue = ([DateTime]::UtcNow - $script:PartsAt).TotalSeconds -ge 2; if ($partsDue) { $script:PartsAt = [DateTime]::UtcNow }
    $ui.TotalBar.Value = if ($total -gt 0) { 100 * $done / $total } else { 0 }
    $over = @($script:Finished | Select-Object -First 12)
    $order = (@($view | ForEach-Object { "$($_.Name)|$($_.State -eq 'packing')" }) + @($over | ForEach-Object { "done $($_.Name) $($_.At)" })) -join "`n"
    if ($order -ne $script:ManagerOrder) {
        $script:ManagerOrder = $order
        $ui.Rows.Children.Clear()
        $script:ManagerRows = @{}
        foreach ($v in $view) { $row = New-ManagerRow $v; $script:ManagerRows[$v.Name] = $row; $null = $ui.Rows.Children.Add($row.Box) }
        if ($over.Count) {
            $head = New-Text 'Finished in this session' '' 13.5; $head.FontWeight = 'SemiBold'; $head.Margin = [System.Windows.Thickness]::new(0, 8, 0, 6)
            $null = $ui.Rows.Children.Add($head)
            foreach ($f in $over) {
                $line = [System.Windows.Controls.StackPanel]::new(); $line.Margin = [System.Windows.Thickness]::new(0, 0, 6, 4)
                $null = $line.Children.Add((New-Text "$($f.At.ToString('HH:mm'))  $($f.Name)$(if ($f.Result -ne 'ok') { ' (skipped)' } elseif ($f.Size) { ", $(Format-Size $f.Size)" })" 'Muted'))
                if ($f.Result -eq 'ok') { Add-RowMenu $line $f.Name; $line.ToolTip = 'Right click to move it' }
                $null = $ui.Rows.Children.Add($line)
            }
        }
    }
    foreach ($v in $view) {
        $row = $script:ManagerRows[$v.Name]
        $on = $v.State -in 'active', 'finishing', 'waiting', 'next'
        $row.Toggle.Content = if ($on) { [string][char]0x23F8 } else { [string][char]0x25B6 }
        $row.Toggle.Tag = @($v.Name, $(if ($on) { 'pause' } else { 'play' }))
        $row.Toggle.ToolTip = if ($on) { 'Pause this download' } else { 'Continue this download' }
        $row.Toggle.IsEnabled = $v.State -ne 'pausing'
        if ($row.Grip) { $row.Grip.Visibility = $row.Top.Visibility = if ($v.State -in 'active', 'finishing', 'pausing') { 'Collapsed' } else { 'Visible' } }    # only what waits has a place
        $row.State.Text = "$(if ($script:NoRoom.Contains($v.Name)) { 'Will not fit on the drive. ' })$(if ($v.State -eq 'finishing' -and $v.Note) { $v.Note } else { "$($StateWords[$v.State])$(if ($v.Note -like 'was slow*') { ", $($v.Note)" })" })$(if ($v.Dest) { ". Goes to $($v.Dest)" })"
        $row.Bar.Value = Get-Percent $v
        $row.Numbers.Text = Get-ViewText $v
        $open = $script:PartsOpen.Contains($v.Name)
        $row.More.Content = if ($open) { 'Hide files' } elseif ($v.Count) { "Show files ($($v.Count))" } else { 'Show files' }
        $row.Scroll.Visibility = if ($open) { 'Visible' } else { 'Collapsed' }
        if ($open -and ($partsDue -or -not $row.Parts.Text)) { if (-not $row.PartsDone -or $v.State -in 'active', 'finishing', 'pausing') { $p = Get-ItemFiles $v.Name; $row.PartsDone = [bool]$p.known; $t = Get-PartsText $p; if ($row.Parts.Text -ne $t) { $row.Parts.Text = $t } } }
        $busy = @($v.Files | Where-Object { $_.State -ne 'done' })
        $names = @($busy | ForEach-Object { $_.Name })
        foreach ($n in @($row.FileRows.Keys)) { if ($names -notcontains $n) { $row.Files.Children.Remove($row.FileRows[$n].Box); $row.FileRows.Remove($n) } }
        foreach ($f in $busy) {
            if (-not $row.FileRows.ContainsKey($f.Name)) {
                $box = [System.Windows.Controls.StackPanel]::new()
                $bar = New-Bar 4
                $text = New-Text '' 'Muted' 12
                foreach ($x in (New-Text $f.Name '' 12), $bar, $text) { $null = $box.Children.Add($x) }
                $row.FileRows[$f.Name] = @{ Box = $box; Bar = $bar; Text = $text }
                $null = $row.Files.Children.Add($box)
            }
            $row.FileRows[$f.Name].Bar.Value = Get-Percent $f
            $row.FileRows[$f.Name].Text.Text = if ($f.State -eq 'checking' -and -not $f.Done) { 'Downloaded, waiting for its check' } elseif ($f.State -eq 'checking') { 'Checking the finished file, {0:N0}%' -f (Get-Percent $f) } elseif ($f.State -eq 'joining') { ('Downloaded. Joining the pieces into one file, {0:N0}%   {1}   Pausing starts this step again.' -f (Get-Percent $f), (Format-Left $f.Left)) } else { Get-ViewText $f }
        }
    }
    Update-Group
}

function Show-Manager([bool]$On = $true) {
    if (-not $On) { if ($script:Manager) { $script:Manager.Hide() }; return }
    if (-not $script:Manager) {
        $script:Manager = [System.Windows.Markup.XamlReader]::Parse($ManagerXaml)
        $script:Manager.Resources.MergedDictionaries.Add($script:Window.Resources)
        $script:Manager.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel')
        $script:Manager.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        $script:Manager.Owner = $script:Window
        $script:ManagerUI = @{}
        foreach ($name in 'AllButton', 'RestButton', 'RoomText', 'TotalText', 'TotalBar', 'Rows', 'EstButton', 'SizeButton', 'FastButton', 'FilesButton', 'RowScroll', 'GroupBar', 'GroupDo', 'GroupText', 'TickAll', 'TickNone', 'TickPaused', 'TickFailed', 'GroupPause', 'GroupPlay', 'GroupTop', 'GroupRemove') { $script:ManagerUI[$name] = $script:Manager.FindName($name) }
        $script:ManagerUI.TotalBar.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Good')
        $script:ManagerUI.TotalBar.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'CardHover')
        $script:ManagerUI.AllButton.Add_Click({ Switch-Going })
        $script:ManagerUI.RestButton.Add_Click({ Switch-Rest })
        $script:ManagerUI.EstButton.Add_Click({ Invoke-ManagerTool { Switch-Estimate } })
        $script:ManagerUI.SizeButton.Add_Click({ Invoke-ManagerTool { Set-QueueOrder 'size' } })
        $script:ManagerUI.FastButton.Add_Click({ Invoke-ManagerTool { Set-QueueOrder 'fast' } })
        $script:ManagerUI.FilesButton.Add_Click({ Switch-Parts })
        Add-WindowMenu $script:Manager { Get-ManagerMenu }
        $script:ManagerUI.TickAll.Add_Click({ Set-Ticked 'all' }); $script:ManagerUI.TickNone.Add_Click({ Set-Ticked 'none' })
        $script:ManagerUI.TickPaused.Add_Click({ Set-Ticked 'paused' }); $script:ManagerUI.TickFailed.Add_Click({ Set-Ticked 'failed' })
        $script:ManagerUI.GroupPause.Add_Click({ Invoke-GroupButton 'pause' }); $script:ManagerUI.GroupPlay.Add_Click({ Invoke-GroupButton 'play' })
        $script:ManagerUI.GroupTop.Add_Click({ Invoke-GroupButton 'top' }); $script:ManagerUI.GroupRemove.Add_Click({ Invoke-GroupButton 'remove' })
        $script:Manager.Left = $script:Window.Left + $script:Window.ActualWidth - 690
        $script:Manager.Top = $script:Window.Top + 90
        # Closing it only hides it; it is thrown away together with the main window.
        $script:Manager.Add_Closing({ param($from, $e) if (-not $script:Leaving) { $e.Cancel = $true; $script:Manager.Hide() } })
        $script:Manager.Add_PreviewKeyDown({ param($from, $e) if ($script:RowDrag -and $e.Key -eq 'Escape') { Stop-RowDrag $false; $e.Handled = $true } elseif ($e.Key -in 'Escape', 'Q') { $script:Manager.Hide(); $e.Handled = $true } elseif ($e.Key -eq 'O') { Switch-Rest; $e.Handled = $true } elseif ($e.Key -eq 'V') { Invoke-ManagerTool { Switch-Estimate }; $e.Handled = $true } elseif ($e.Key -eq 'Z') { Invoke-ManagerTool { Set-QueueOrder 'size' }; $e.Handled = $true } elseif ($e.Key -eq 'F') { Switch-Parts; $e.Handled = $true } elseif ($e.Key -eq 'P') { Switch-Going; $e.Handled = $true } })
    }
    $script:ManagerOrder = $null
    $script:Manager.Show()
    Update-Manager
}

function Switch-Rest { $a = Get-RestAction; if ($a) { Invoke-QueueAction $a; Update-Manager } }
function Switch-Going { Invoke-QueueAction $(if ($script:Going) { 'pauseall' } else { 'playall' }); Update-Manager }

function Show-Text([string]$Title, [string]$Text) {
    $w = [System.Windows.Window]::new()
    $w.Title = $Title; $w.Width = 680; $w.Height = 640; $w.Owner = $script:Window; $w.WindowStartupLocation = 'CenterOwner'; $w.ShowInTaskbar = $false
    $box = [System.Windows.Controls.TextBox]::new()
    $box.Text = $Text; $box.IsReadOnly = $true; $box.TextWrapping = 'Wrap'; $box.VerticalScrollBarVisibility = 'Auto'; $box.FontSize = 13.5; $box.Padding = [System.Windows.Thickness]::new(14)
    $box.BorderThickness = [System.Windows.Thickness]::new(0)
    $box.Background = $script:Window.Resources['Panel']; $box.Foreground = $script:Window.Resources['Fg']
    $w.Content = $box
    $w.Add_PreviewKeyDown({ param($from, $e) if ($e.Key -eq 'Escape') { $this.Close() } })
    $null = $w.ShowDialog()
}

# What was found in this PC, and how much of the list suits it
function Show-Pc {
    $parts = @(foreach ($s in Get-PcReport) { if ($s.lines.Count) { "$($s.title.ToUpper())`r`n" + (($s.lines | ForEach-Object { "   $_" }) -join "`r`n") } })
    if (-not $parts.Count) { Show-Message 'Nothing was found. Details are in the status log.'; return }
    $count = @{ green = 0; yellow = 0; red = 0 }
    foreach ($m in $Models) { $r = Get-Rating $m; if ($r) { $count[$r]++ } }
    if ($count.green + $count.yellow + $count.red) { $parts += "MODELS IN THE LIST`r`n   Green, should run well: $($count.green)`r`n   Yellow, slower: $($count.yellow)`r`n   Red, too big or no room on the drive: $($count.red)" }
    Show-Text 'My PC' ($parts -join "`r`n`r`n")
}

# The live meters under My PC. Rows are made once and then only moved.
function Update-MeterPanel {
    $view = @(Get-MeterView)
    $order = $view.id -join ','
    if ($order -ne $script:MeterOrder) {
        $script:MeterOrder = $order
        $script:MeterRows = @{}
        $script:UI.MeterPanel.Children.Clear()
        foreach ($v in $view) {
            $line = [System.Windows.Controls.DockPanel]::new()
            $value = New-Text '' 'Muted' 12
            [System.Windows.Controls.DockPanel]::SetDock($value, 'Right')
            $null = $line.Children.Add($value); $null = $line.Children.Add((New-Text $v.name 'Fg' 12))
            $bar = New-Bar 5
            [System.Windows.Automation.AutomationProperties]::SetName($bar, $v.name)
            $null = $script:UI.MeterPanel.Children.Add($line); $null = $script:UI.MeterPanel.Children.Add($bar)
            $script:MeterRows[$v.id] = @{ Value = $value; Bar = $bar }
        }
    }
    foreach ($v in $view) {
        $row = $script:MeterRows[$v.id]
        $row.Value.Text = $v.text
        $row.Bar.Value = $v.percent
        $row.Bar.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, $(if ($v.percent -ge 90) { 'Bad' } elseif ($v.percent -ge 75) { 'Warn' } else { 'Good' }))
    }
}

function Get-SumLabel($Sum) { "$($Sum.type -replace '^GIT$', 'Git SHA-1' -replace '^SHA', 'SHA-')" }

# Pick a finished file, pick a listed checksum or paste one, compare.
function Show-Sums([string]$Name) {
    if (-not $script:Sums) {
        $w = [System.Windows.Markup.XamlReader]::Parse($SumXaml)
        $script:Sums = $w
        $w.Resources.MergedDictionaries.Add($script:Window.Resources)
        $w.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel')
        $w.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        $w.Owner = $script:Window
        $script:SumUI = @{}
        foreach ($n in 'BrowseButton', 'FileBox', 'ListHint', 'SumList', 'PasteChoice', 'PasteBox', 'VerifyFileButton', 'AllTickedButton', 'Verdict', 'Details') { $script:SumUI[$n] = $w.FindName($n) }
        $script:SumUI.PasteChoice.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        $script:SumUI.FileBox.Add_SelectionChanged({ Update-SumChoices })
        $script:SumUI.PasteBox.Add_TextChanged({ if ($script:SumUI.PasteBox.Text) { $script:SumUI.PasteChoice.IsChecked = $true } })
        $script:SumUI.BrowseButton.Add_Click({
                $picker = [Microsoft.Win32.OpenFileDialog]::new()
                if (-not $picker.ShowDialog($script:Sums)) { return }
                $item = New-SumItem $picker.FileName @{ Name = ''; Path = ''; Full = $picker.FileName }
                $script:SumUI.FileBox.Items.Insert(0, $item)
                $script:SumUI.FileBox.SelectedItem = $item
            })
        $script:SumUI.VerifyFileButton.Add_Click({ Start-SumCheck })
        $script:SumUI.AllTickedButton.Add_Click({
                $chosen = @(Get-CheckedModels)
                if ($script:Job) { $script:SumUI.Verdict.Text = 'Another task is still running. Wait for it, or stop it.'; return }
                if (-not $chosen.Count) { $script:SumUI.Verdict.Text = 'Nothing is ticked in the list.'; return }
                $script:SumUI.Verdict.Text = 'Checking...'; $script:SumUI.Details.Text = ''
                $script:Shared.Extra = @{ Expected = ''; File = '' }
                Start-Task 'checksum' @($chosen | ForEach-Object { $_.Name })
            })
        $w.Add_Closing({ param($from, $e) if (-not $script:Leaving) { $e.Cancel = $true; $script:Sums.Hide() } })
        $w.Add_PreviewKeyDown({ param($from, $e) if ($e.Key -eq 'Escape') { $script:Sums.Hide(); $e.Handled = $true } })
    }
    if (-not $Name) { $Name = "$(@(Get-CheckedModels | Where-Object { $script:Have[$_.Name] })[0].Name)" }
    $box = $script:SumUI.FileBox
    $script:SumFilling = $true
    $box.Items.Clear()
    $pick = $null
    foreach ($d in Get-CheckFiles) {
        foreach ($f in $d.files) {
            $item = New-SumItem "$($d.name):  $($f.path)  ($(Format-Size $f.size))" @{ Name = $d.name; Path = $f.path; Full = $f.full }
            $null = $box.Items.Add($item)
            if (-not $pick -and $d.name -eq $Name) { $pick = $item }
        }
    }
    $script:SumFilling = $false
    $script:SumUI.Verdict.Text = ''; $script:SumUI.Details.Text = ''; $script:SumUI.PasteBox.Text = ''
    if ($pick) { $box.SelectedItem = $pick } elseif ($box.Items.Count) { $box.SelectedIndex = 0 } else { Update-SumChoices }
    $script:Sums.Show()
    $null = $script:Sums.Activate()
}

function New-SumItem([string]$Text, $Tag) {
    $item = [System.Windows.Controls.ComboBoxItem]::new()
    $item.Content = $Text; $item.Tag = $Tag
    return $item
}

# Shows what the publisher lists for the chosen file; asks the publisher once per download.
function Update-SumChoices {
    if ($script:SumFilling) { return }
    $ui = $script:SumUI
    $ui.SumList.Children.Clear()
    $ui.Verdict.Text = ''; $ui.Details.Text = ''
    $ui.PasteChoice.IsChecked = $true
    if (-not $ui.FileBox.SelectedItem) { $ui.ListHint.Text = 'No finished downloads yet. Press Other file to check any file on this PC.'; return }
    $file = $ui.FileBox.SelectedItem.Tag
    if (-not $file.Name -or -not (Test-InList $file.Name)) { $ui.ListHint.Text = 'This file is not from the list, so paste the checksum its publisher shows.'; return }
    if ($script:LastListed.name -ne $file.Name) {
        if ($script:Job) { $ui.ListHint.Text = "Another task is still running. The publisher's list is read after it."; return }
        $ui.ListHint.Text = "Reading the publisher's list..."
        Start-Task 'listed' @($file.Name)
        return
    }
    $listed = @($script:LastListed.rows | Where-Object { $_.file -eq $file.Path } | ForEach-Object { $_.listed })
    $ui.ListHint.Text = if ($listed.Count) { 'Listed by the publisher right now:' } elseif ($script:LastListed.note) { $script:LastListed.note } else { 'The publisher lists no checksum for this file. Paste one if you have it.' }
    foreach ($l in $listed) {
        $r = [System.Windows.Controls.RadioButton]::new()
        $text = [System.Windows.Controls.TextBlock]::new(); $text.Text = "$(Get-SumLabel $l)  $($l.value)  ($($l.site))"; $text.TextWrapping = 'Wrap'
        $r.Content = $text; $r.Tag = $l; $r.GroupName = 'Sum'; $r.Margin = [System.Windows.Thickness]::new(0, 3, 0, 3)
        $r.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        $null = $ui.SumList.Children.Add($r)
    }
    if ($listed.Count) { $ui.SumList.Children[0].IsChecked = $true }
}

function Start-SumCheck {
    $ui = $script:SumUI
    $ui.Details.Text = ''
    $ui.Verdict.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'Fg')
    if ($script:Job) { $ui.Verdict.Text = 'Another task is still running. Wait for it, or stop it.'; return }
    if (-not $ui.FileBox.SelectedItem) { $ui.Verdict.Text = 'Pick a file first.'; return }
    $listed = @($ui.SumList.Children | Where-Object { $_.IsChecked })[0].Tag
    $value = if ($listed) { $listed.value } else { $ui.PasteBox.Text }
    if (-not "$value".Trim()) { $ui.Verdict.Text = 'Pick a listed checksum, or paste one.'; $null = $ui.PasteBox.Focus(); return }
    $ui.Verdict.Text = 'Checking...'
    $script:Shared.Extra = @{ File = $ui.FileBox.SelectedItem.Tag.Full; Expected = "$value"; Type = "$($listed.type)"; Site = "$($listed.site)" }
    Start-Task 'anyfile' @()
}

function Complete-Sums($Job) {
    if (-not $script:Sums) { return }
    if ($Job.Mode -eq 'listed') { Update-SumChoices; return }
    $ui = $script:SumUI
    $rows = @($script:LastCheck.rows)
    $good = @($rows | Where-Object { $_.state -eq 'match' }).Count
    $bad = @($rows | Where-Object { $_.state -in 'bad', 'missing' }).Count
    $ui.Verdict.Text = if (-not $rows.Count) { "$(if ($script:LastCheck.note) { $script:LastCheck.note } else { 'Stopped.' })" }
    elseif ($script:LastCheck.one) { @{ match = "$([char]0x2714) Match"; bad = "$([char]0x2718) No match. Do not use this file."; none = 'Nothing to compare with' }[$rows[0].state] }
    else { "$good of $($rows.Count) match$(if ($bad) { ", $bad do not" })" }
    $ui.Verdict.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $(if ($bad) { 'Bad' } elseif ($good) { 'Good' } else { 'Fg' }))
    $words = @{ match = 'MATCHES'; bad = 'DOES NOT MATCH'; missing = 'MISSING'; none = 'NOT LISTED'; away = 'LISTED BY THE PUBLISHER, NOT DOWNLOADED' }
    $parts = foreach ($r in $rows) {
        $lines = @($r.file, "$($words[$r.state]). $($r.note)")
        if ($r.yours) { $lines += "Yours    $($r.yours)"; $lines += "Listed   $($r.listed[0].value)"; $lines += '' }
        if ($r.md5) { $lines += "MD5      $($r.md5)"; $lines += "SHA-256  $($r.sha256)" }
        if (-not $r.yours) { foreach ($l in $r.listed) { $lines += "Listed $(Get-SumLabel $l)  $($l.value)" } }
        $lines -join "`r`n"
    }
    $ui.Details.Text = ($parts -join "`r`n`r`n")
}

function Show-Shortcuts { Show-Text 'Shortcuts' (($Shortcuts | ForEach-Object { "$($_[0])`t$($_[1])" }) -join "`r`n") }
function Show-HelpText {
    $i = 0
    $text = "INSTRUCTIONS`r`n`r`n" + (($Steps | ForEach-Object { $i++; "$i. $_" }) -join "`r`n`r`n") + "`r`n`r`n`r`nSHORTCUTS`r`n`r`n" + (($Shortcuts | ForEach-Object { "$($_[0])`t$($_[1])" }) -join "`r`n") +
    "`r`n`r`n`r`nQUESTIONS`r`n`r`n" + (($Faq | ForEach-Object { "$($_[0])`r`n$($_[1])" }) -join "`r`n`r`n")
    Show-Text 'Help' $text
}

function Update-ProxyText {
    $script:UI.ProxyText.Text = if (-not $script:Proxy) { 'No proxy: sites see your own address.' } elseif (Test-ProxyReady) { "Sites see $($script:Proxy -replace '//[^@/]+@', '//')" } else { 'The proxy needs its login again.' }
}

function Get-CheckedModels {
    foreach ($card in $script:Cards) { if ($card.IsChecked) { $ByNo[[int]$card.Tag] } }
}

# Ticks or unticks a whole category in the window. Cards hidden by a filter stay as they are.
function Get-GroupCards([string]$Name) {
    $shown = @($script:Cards | Where-Object { $_.Visibility -eq 'Visible' -and $ByNo[[int]$_.Tag].Category -eq $Name })
    $todo = @($shown | Where-Object { -not (Test-Owned $ByNo[[int]$_.Tag].Name) })
    @{ Shown = $shown; Todo = $(if ($todo.Count) { $todo } else { $shown }) }
}
function Test-Owned([string]$Name) { "$($script:Have[$Name])" -eq 'complete' -or [bool]$script:Away[$Name] -or $script:Queued.Contains($Name) }
$script:Queued = [System.Collections.Generic.HashSet[string]]::new()
function Update-Queued { $script:Queued = [System.Collections.Generic.HashSet[string]]::new([string[]]@($script:Items | ForEach-Object { $_.Name })) }    # looked up for every card, so not by searching the queue each time
function Set-GroupTicks([string]$Name) {
    Update-Queued
    $g = Get-GroupCards $Name
    $on = [bool]@($g.Todo | Where-Object { -not $_.IsChecked }).Count
    $script:Bulk = $true
    try { foreach ($c in $(if ($on) { $g.Todo } else { $g.Shown })) { $c.IsChecked = $on } } finally { $script:Bulk = $false }
    Update-Count
}
function Update-GroupBoxes {
    Update-Queued
    $count = @{}
    foreach ($c in $script:Cards) {
        if ($c.Visibility -ne 'Visible') { continue }
        $m = $ByNo[[int]$c.Tag]
        if (-not $count[$m.Category]) { $count[$m.Category] = @(0, 0, 0) }    # to fetch, ticked of those, ticked at all
        $n = $count[$m.Category]
        if (-not (Test-Owned $m.Name)) { $n[0]++; if ($c.IsChecked) { $n[1]++ } }
        if ($c.IsChecked) { $n[2]++ }
    }
    foreach ($g in $script:Groups) {
        $n = $count[$g.Name]
        $g.All.IsChecked = if (-not $n -or -not $n[2]) { $false } elseif ($n[0] -and $n[1] -eq $n[0]) { $true } else { $null }
    }
}
$script:Bulk = $false

# Red when something will not fit, otherwise quiet
function Show-Room([switch]$Now) {
    if (-not $Now -and $script:RoomAt -and ([DateTime]::UtcNow - $script:RoomAt).TotalSeconds -lt 5) { return }
    $script:RoomAt = [DateTime]::UtcNow
    $ticked = @(Get-CheckedModels)
    $room = Get-Room $ticked
    $script:NoRoom = [System.Collections.Generic.HashSet[string]]::new([string[]]@($room.over))
    foreach ($place in @(@{ Box = $script:UI.RoomText; All = $true }) + @(if ($script:ManagerUI) { @{ Box = $script:ManagerUI.RoomText; All = $false } })) {
        $rows = @($room.drives | Where-Object { $place.All -or $_.queue -or $_.unknown })
        if ($place.All -and -not $ticked.Count) { $rows = @($rows | Where-Object { $_.short }) }
        $place.Box.Text = @($rows | Sort-Object { -$_.short } | ForEach-Object { Get-RoomText $_ $place.All }) -join "`n"
        $place.Box.Visibility = if ($rows.Count) { 'Visible' } else { 'Collapsed' }
        $bad = @($rows | Where-Object { if ($place.All) { $_.short } else { $_.shortQueue } }).Count
        $place.Box.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $(if ($bad) { 'Bad' } else { 'Muted' }))
    }
}
$script:RoomAt = $null
$script:NoRoom = [System.Collections.Generic.HashSet[string]]::new()

function Update-Count {
    if ($script:Bulk) { return }
    Update-GroupBoxes
    $checked = @(Get-CheckedModels)
    $gb = 0.0
    foreach ($m in $checked) { if ($m.GB -ne '-') { $gb += [double]$m.GB } }
    $script:UI.CountText.Text = 'Selected: {0}  (about {1:N1} GB)' -f $checked.Count, $gb
    Show-Room -Now
}

function Update-View {
    $query = $script:UI.SearchBox.Text.Trim()
    $script:UI.SearchHint.Visibility = if ($script:UI.SearchBox.Text) { 'Collapsed' } else { 'Visible' }
    $set = ''
    foreach ($name in 'ChipCore', 'ChipExtra', 'ChipSmall', 'ChipLic', 'ChipUnc', 'ChipFit', 'ChipNew', 'ChipRisk') { if ($script:UI[$name].IsChecked) { $set = $script:UI[$name].Tag } }
    $kind = if ($script:UI.TabSoftware.IsChecked) { 'software' } elseif ($script:UI.TabKnowledge.IsChecked) { 'knowledge' } elseif ($script:UI.TabTrending.IsChecked) { 'trend' } else { 'model' }
    $script:UI.PlacesPanel.Visibility = if ($kind -eq 'trend') { 'Visible' } else { 'Collapsed' }
    $onlyHave = [bool]$script:UI.DownloadedSwitch.IsChecked
    $minDl = [long]($script:UI.MinBox.SelectedItem.Tag)
    $anyIn = @{}

    foreach ($card in $script:Cards) {
        $m = $ByNo[[int]$card.Tag]
        $show = if ($kind -eq 'trend') { $m.Rank -gt 0 } else { $m.Kind -eq $kind }
        if ($set -eq 'Risk') { $show = [bool](Get-Flag $m) }    # in every tab
        elseif ($set -eq 'New') { $show = $show -and "$($m.Added)" -gt (Get-Date).AddDays(-14).ToString('yyyy-MM-dd') }
        elseif ($set -eq 'Unc') { $show = $show -and $m.Unc }
        elseif ($set -eq 'Fit') { if ($kind -in 'model', 'trend') { $show = $show -and (Get-Fit $m) -eq 'gpu' } }
        elseif ($set) { $show = $show -and $m.Set -eq $set }
        if ($minDl) { $show = $show -and $m.Dl30 -ge $minDl }
        if ($query) { $show = $show -and "$($m.Name) $($m.Use) $($m.License) $($m.Source)".IndexOf($query, [StringComparison]::OrdinalIgnoreCase) -ge 0 }
        if ($onlyHave) { $show = $show -and $script:Have.ContainsKey($m.Name) }
        $card.Visibility = if ($show) { 'Visible' } else { 'Collapsed' }
        if ($show) { $anyIn[$m.Category] = $true }
    }
    foreach ($group in $script:Groups) {
        $group.Box.Visibility = if ($anyIn.ContainsKey($group.Name) -and -not $script:SortOn) { 'Visible' } else { 'Collapsed' }
        if ($query) { Set-GroupOpen $group.Header $true }
    }
    $script:UI.SortedPanel.Visibility = if ($script:SortOn) { 'Visible' } else { 'Collapsed' }
    Update-GroupBoxes
}

# Puts the cards in the chosen order. While a sort is on, categories are hidden and the cards sit in one list.
function Set-Order {
    $key = [string]$script:UI.SortBox.SelectedItem.Tag
    $trend = [bool]$script:UI.TabTrending.IsChecked -and $key -in '', 'table'
    $risk = [bool]$script:UI.ChipRisk.IsChecked
    $was = $script:SortOn
    $script:SortOn = $risk -or $trend -or ([bool]$key -and $key -ne 'table')
    if (-not $was -and -not $script:SortOn) { return }    # moving a thousand cards for nothing is slow
    foreach ($card in $script:Cards) { if ($card.Parent) { $card.Parent.Children.Remove($card) } }
    if (-not $script:SortOn) {
        foreach ($card in $script:Cards) { $null = $script:HomePanel[[int]$card.Tag].Children.Add($card) }
    }
    else {
        $order = @{ gone = 0; locked = 1; changed = 2; moved = 3 }
        $rows = if ($risk -and $key -in '', 'table') { @($script:Cards | ForEach-Object { $ByNo[[int]$_.Tag] } | Sort-Object { [bool]$script:Have[$_.Name] }, { $f = Get-Flag $_; if ($f) { $order["$($f.state)"] } else { 9 } }) } elseif ($trend) { @($script:Cards | ForEach-Object { $ByNo[[int]$_.Tag] } | Where-Object { $_.Rank } | Sort-Object Rank) } else { Get-SortedModels @($script:Cards | ForEach-Object { $ByNo[[int]$_.Tag] }) $key ([bool]$script:UI.SortRev.IsChecked) }
        $cardOf = @{}
        foreach ($card in $script:Cards) { $cardOf[[int]$card.Tag] = $card }
        foreach ($m in $rows) { $null = $script:UI.SortedPanel.Children.Add($cardOf[$m.No]) }
    }
    $script:UI.Scroll.ScrollToTop()
}

function Get-DetailText($m) {
    $count = Format-Count $m.Dl30
    if ($m.GB -eq '-') { return "$($m.Use)  |  $($m.License)" }
    $parts = @("$($m.GB) GB")
    $fit = Get-FitText $m
    if ($fit) { $parts += $fit }
    if ($count) { $parts += "$count/mo" }
    $parts += $m.License
    return ($parts -join '  |  ')
}

function Get-CardTip($m) {
    $link = Get-Link $m
    $tip = "#$($m.No)  $($m.Name)`n$($m.Use)`nLicence: $($m.License)"
    if ($m.Dl30 -ge 0) { $tip += "`nDownloads: {0:N0} in the last 30 days, {1:N0} all time" -f $m.Dl30, $m.DlAll }
    elseif ($m.DlAll -ge 0) { $tip += "`nTotal downloads: {0:N0}" -f $m.DlAll }
    if ($m.Released) { $tip += "`nReleased: $($m.Released)" }
    $score = Get-Score $m
    if ($null -ne $score) { $tip += "`nCommunity score: $score%, thumbs $(Get-Thumb $score)$(if (Test-IsNew $m) { ' (new, so few likes yet)' }) - from likes or stars and downloads" }
    $tip += "`nMade by: $(Get-Trust $m)"
    $fit = Get-FitText $m -Long
    if ($fit) { $tip += "`nThis PC: $fit" }
    $rating = Get-RatingText $m
    if ($rating) { $tip += "`n$rating" }
    if ($script:Tries[$m.Name].ok) { $tip += "`nTried on this PC: $($script:Tries[$m.Name].speed) tokens a second" }
    $flag = Get-Flag $m
    if ($flag) { $tip += "`n$($FlagWords[$flag.state]), seen $($flag.since): $($flag.note)" }
    return "$tip`n$link"
}

function Set-GroupOpen($Header, [bool]$Open) {
    $panel = $Header.Tag
    $panel.Visibility = if ($Open) { 'Visible' } else { 'Collapsed' }
    $mark = if ($Open) { '-' } else { '+' }
    $Header.Content = "$mark $($panel.Tag)"
}

# DONE / PARTIAL labels on the cards
function Update-Marks {
    Update-HaveInfo
    $script:Have = @{}
    foreach ($n in $script:HaveInfo.Keys) { $script:Have[$n] = $script:HaveInfo[$n].Status }
    Update-Queued
    foreach ($card in $script:Cards) {
        $label = $script:Marks[[int]$card.Tag]
        $name = $ByNo[[int]$card.Tag].Name
        $sign = $script:Signs[[int]$card.Tag]
        $look = if ("$($script:Have[$name])" -eq 'complete') { @([char]0x2713, 'Good', 'You have this one') } elseif ($script:Queued.Contains($name)) { @([char]0x2193, 'Accent', 'In the download manager') } elseif ($script:Have.ContainsKey($name)) { @([char]0x2026, 'Warn', 'Part downloaded') } elseif ($script:Away[$name]) { @([char]0x2713, 'Muted', 'On a drive that is not connected') } else { $null }
        if ($look) { $sign.Child.Text = "$($look[0])"; $sign.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, $look[1]); $sign.ToolTip = $look[2]; $sign.Visibility = 'Visible' } else { $sign.Visibility = 'Collapsed' }
        $flag = Get-Flag $ByNo[[int]$card.Tag]
        if (-not $script:Have.ContainsKey($name)) {
            if ($script:Away[$name]) { $label.Text = "ON $($script:Away[$name]), NOT CONNECTED".ToUpper(); $label.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'Muted'); $label.Visibility = 'Visible'; continue }
            if (-not $flag) { $label.Visibility = 'Collapsed'; continue }
            $label.Text = "$($FlagWords[$flag.state]). No copy.".ToUpper()
            $label.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $(if ($flag.state -eq 'gone') { 'Bad' } else { 'Warn' }))
            $label.Visibility = 'Visible'
            continue
        }
        $done = $script:Have[$name] -eq 'complete'
        $label.Text = if ($script:HaveInfo[$name].Packed) { 'DOWNLOADED, PACKED' } elseif ($done) { 'DOWNLOADED' } else { 'PARTIAL' }
        if ($script:Copies[$name]) { $label.Text += ', TWO COPIES' }
        if ($flag) { $label.Text = "$($label.Text), $($flag.state)".ToUpper() }
        $key = if ($done) { 'Good' } else { 'Warn' }
        $label.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $key)
        $label.Visibility = 'Visible'
    }
    $script:UI.FolderText.Text = $script:Root
    Update-View
}

function Set-Busy([bool]$Busy) {
    foreach ($name in 'VerifyButton', 'FolderButton', 'TreeButton', 'SpeedButton', 'SumButton', 'TrendButton', 'PackButton', 'UnpackButton', 'ProxyButton', 'ProxyTestButton', 'ProtectButton', 'RepairButton', 'ScanButton', 'FitButton', 'LinksButton', 'StatsButton', 'HwButton', 'HwEditButton', 'UpdatesButton', 'AboutButton', 'ImportLmButton', 'ImportOllamaButton') { $script:UI[$name].IsEnabled = -not $Busy }
    $script:UI.StopButton.IsEnabled = $Busy
}

function Start-Task([string]$Mode, [string[]]$Names) {
    if ($script:Job) { return }
    Set-Busy $true
    $script:UI.Progress.Value = 0
    $script:Warned = $false
    $script:UI.StatusText.Text = 'Starting...'
    Start-Worker $Mode $Names
}

function Complete-Job {
    $job = $script:Job
    Close-Worker $job
    $script:Job = $null
    Read-LogQueue
    Set-Busy $false
    $script:UI.StatusText.Text = if (-not $script:Shared.Pause) { 'Finished. Details are in the status log.' } else { 'Stopped.' }
    if (-not $script:Shared.Pause -and -not $script:Warned) { $script:UI.Progress.Value = 100 }
    Complete-JobResult $job
    $script:ListVersion++; $script:SeenVersion = $script:ListVersion
    if ($job.Mode -eq 'stats') { Update-Cards; Add-Log "Download counts from Hugging Face, $script:StatsDate." }
    if ($job.Mode -eq 'hw') { Update-HwText; Update-Cards; if ($script:ShowPc) { $script:ShowPc = $false; Show-Pc } }
    if ($job.Mode -eq 'speed') { $script:UI.EngineBox.SelectedIndex = @($EngineNames.Keys).IndexOf($script:Downloader) }
    if ($job.Mode -in 'checksum', 'anyfile', 'listed') { Complete-Sums $job }
    if ($job.Mode -in 'copy', 'restore', 'health', 'healthall', 'try') { Update-HaveInfo; if ($script:Arc -and $script:Arc.IsVisible) { Update-Archive; $script:ArcUI.ArcStatus.Text = 'Finished. Details are in the status log.' } }
    if ($script:TreeWin -and $script:TreeWin.IsVisible) { if ($job.Mode -in 'organize', 'flatten') { Update-Tree } else { $script:TreeUI.TreeStatus.Text = ''; Update-TreeBody } }
    if ($job.Mode -eq 'trending') { Add-TrendCards; $script:SortOn = $true; Set-Order }
    Update-Marks
}

function Update-HwText { $script:UI.HwText.Text = Get-HardwareText }

# After new download counts arrive: card texts, tooltips and the order
# Colours one card by its rating: the outline and the name turn green, yellow or red. Unrated cards keep the normal look.
$RatingBrushKey = @{ green = 'Good'; yellow = 'Warn'; red = 'Bad' }
function Set-CardColor($Card, $Title, $m) {
    $key = $RatingBrushKey[(Get-Rating $m)]
    if ($key) {
        $Card.SetResourceReference([System.Windows.Controls.Control]::BorderBrushProperty, $key)
        $Card.BorderThickness = [System.Windows.Thickness]::new(2)
        $Title.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $key)
    }
    else {
        $Card.SetResourceReference([System.Windows.Controls.Control]::BorderBrushProperty, 'Line')
        $Card.BorderThickness = [System.Windows.Thickness]::new(1)
        $Title.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'Fg')
    }
}

function Update-Cards {
    foreach ($card in $script:Cards) {
        $m = $ByNo[[int]$card.Tag]
        $script:Details[$m.No].Text = Get-DetailText $m
        $card.ToolTip = Get-CardTip $m
        Set-CardColor $card $script:Titles[$m.No] $m
    }
    Set-Order
    Update-View
}

function Invoke-Button([string]$Name) {
    $button = $script:UI[$Name]
    if ($button.IsEnabled) { $button.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, $button)) }
}

function Save-UiSettings {
    Save-Config    # theme, size, folder and engine come from this window
}

function Add-ModelCards {
    $script:Cards = [System.Collections.Generic.List[object]]::new()
    $script:Groups = [System.Collections.Generic.List[object]]::new()
    $script:Marks = @{}
    $script:Signs = @{}
    $script:Details = @{}
    $script:Titles = @{}
    $script:HomePanel = @{}
    $textBlock = [System.Windows.Controls.TextBlock]
    foreach ($categoryName in ($Models.Category | Select-Object -Unique)) { New-CardGroup $categoryName }
}

# Trending entries that are not in the table have cards of their own; they are made again after every refresh.
# New models go into the group of their category. That group is made again in its place, and the ticks stay.
function Add-FoundCards {
    $shown = @($script:Cards | ForEach-Object { [int]$_.Tag })
    $new = @($Models | Where-Object { $_.No -ge 20000 -and $shown -notcontains $_.No })
    foreach ($name in @($new.Category | Select-Object -Unique)) {
        $group = $script:Groups | Where-Object { $_.Name -eq $name } | Select-Object -First 1
        if (-not $group) { continue }
        $ticked = @(Get-CheckedModels | ForEach-Object { $_.No })
        $place = $script:UI.Content.Children.IndexOf($group.Box)
        $order = $script:Groups.IndexOf($group)
        foreach ($card in @($script:Cards | Where-Object { $ByNo[[int]$_.Tag].Category -eq $name })) { if ($card.Parent) { $card.Parent.Children.Remove($card) }; $null = $script:Cards.Remove($card) }
        $script:UI.Content.Children.Remove($group.Box); $null = $script:Groups.Remove($group)
        New-CardGroup $name
        $made = $script:Groups[$script:Groups.Count - 1]
        $script:UI.Content.Children.Remove($made.Box); $script:UI.Content.Children.Insert($place, $made.Box)
        $null = $script:Groups.Remove($made); $script:Groups.Insert($order, $made)
        foreach ($card in $script:Cards) { if ($ticked -contains [int]$card.Tag) { $card.IsChecked = $true } }
    }
}

function Add-TrendCards {
    $ticked = @(Get-CheckedModels | ForEach-Object { $_.Name })
    foreach ($card in @($script:Cards | Where-Object { [int]$_.Tag -ge 5000 -and [int]$_.Tag -lt 20000 -and $ByNo[[int]$_.Tag].Category -ne $LinkCategory })) { if ($card.Parent) { $card.Parent.Children.Remove($card) }; $null = $script:Cards.Remove($card) }
    foreach ($group in @($script:Groups | Where-Object { $_.Name -eq 'Trending now' })) { $script:UI.Content.Children.Remove($group.Box); $null = $script:Groups.Remove($group) }
    if (@($Models | Where-Object { $_.Category -eq 'Trending now' }).Count) { New-CardGroup 'Trending now' }
    foreach ($card in $script:Cards) { if ([int]$card.Tag -ge 5000 -and $ticked -contains $ByNo[[int]$card.Tag].Name) { $card.IsChecked = $true } }
}

function New-CardGroup([string]$categoryName) {
    $textBlock = [System.Windows.Controls.TextBlock]
    $box = [System.Windows.Controls.StackPanel]::new()
    $header = [System.Windows.Controls.Button]::new()
    $header.Style = $script:Window.FindResource('CategoryHeader')
    $panel = [System.Windows.Controls.WrapPanel]::new()
    $panel.Tag = $categoryName
    $header.Tag = $panel
    $header.Content = "- $categoryName"
    $header.Add_Click({ Set-GroupOpen $this ($this.Tag.Visibility -ne 'Visible') })

    foreach ($m in @($Models | Where-Object { $_.Category -eq $categoryName })) {
        $row = [System.Windows.Controls.StackPanel]::new()
        $row.Orientation = 'Horizontal'

        $plate = [System.Windows.Controls.Border]::new()
        $plate.Width = 30; $plate.Height = 30
        $plate.CornerRadius = [System.Windows.CornerRadius]::new(7)
        $plate.Margin = [System.Windows.Thickness]::new(0, 0, 8, 0)
        $letter = $textBlock::new()
        $letter.Text = $m.Name.Substring(0, 1).ToUpper()
        $letter.FontWeight = 'Bold'; $letter.FontSize = 15
        $letter.HorizontalAlignment = 'Center'; $letter.VerticalAlignment = 'Center'
        if ($m.Set -eq 'Core') {
            $plate.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'Accent')
            $letter.Foreground = New-Brush '#FFFFFF'
        }
        else { $plate.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'ButtonHover') }
        # The little sign at the corner: you have it, it is in the queue, or it is half done
        $sign = [System.Windows.Controls.Border]::new()
        $sign.Width = 15; $sign.Height = 15; $sign.CornerRadius = [System.Windows.CornerRadius]::new(8)
        $sign.HorizontalAlignment = 'Right'; $sign.VerticalAlignment = 'Bottom'; $sign.Visibility = 'Collapsed'
        $glyph = $textBlock::new(); $glyph.FontSize = 10; $glyph.FontWeight = 'Bold'; $glyph.Foreground = New-Brush '#10141C'
        $glyph.HorizontalAlignment = 'Center'; $glyph.VerticalAlignment = 'Center'
        $sign.Child = $glyph
        $script:Signs[$m.No] = $sign
        $stack = [System.Windows.Controls.Grid]::new()
        $null = $stack.Children.Add($letter); $null = $stack.Children.Add($sign)
        $plate.Child = $stack

        $texts = [System.Windows.Controls.StackPanel]::new()
        $texts.Width = 190
        $title = $textBlock::new()
        $title.Text = $m.Name
        $title.FontWeight = 'SemiBold'
        $title.TextTrimming = 'CharacterEllipsis'
        $script:Titles[$m.No] = $title
        $detail = $textBlock::new()
        $detail.Text = Get-DetailText $m
        $script:Details[$m.No] = $detail
        $detail.FontSize = 11
        $detail.TextTrimming = 'CharacterEllipsis'
        $detail.SetResourceReference($textBlock::ForegroundProperty, 'Muted')
        $mark = $textBlock::new()
        $mark.FontSize = 10; $mark.FontWeight = 'Bold'
        $mark.Visibility = 'Collapsed'
        $null = $texts.Children.Add($title)
        $null = $texts.Children.Add($detail)
        $null = $texts.Children.Add($mark)

        $null = $row.Children.Add($plate)
        $null = $row.Children.Add($texts)

        $card = [System.Windows.Controls.CheckBox]::new()
        $card.Style = $script:Window.FindResource('ModelCard')
        $card.Content = $row
        $card.Tag = $m.No
        $card.ToolTip = Get-CardTip $m
        Set-CardColor $card $title $m
        [System.Windows.Automation.AutomationProperties]::SetName($card, $m.Name)
        $card.Add_Checked({ Update-Count })
        $card.Add_Unchecked({ Update-Count })
        $null = $panel.Children.Add($card)
        $script:Cards.Add($card)
        $script:HomePanel[$m.No] = $panel
        $script:Marks[$m.No] = $mark
    }
    $all = [System.Windows.Controls.CheckBox]::new()
    $all.VerticalAlignment = 'Center'; $all.Margin = [System.Windows.Thickness]::new(2, 4, 8, 0)
    $all.Tag = $categoryName
    $all.ToolTip = 'Tick or untick everything shown in this category. What you have already, or what is in the queue, is left out.'
    [System.Windows.Automation.AutomationProperties]::SetName($all, "Tick everything in $categoryName")
    $all.Add_Click({ Set-GroupTicks "$($this.Tag)" })
    $line = [System.Windows.Controls.StackPanel]::new(); $line.Orientation = 'Horizontal'
    $null = $line.Children.Add($all); $null = $line.Children.Add($header)
    $null = $box.Children.Add($line)
    $null = $box.Children.Add($panel)
    $null = $script:UI.Content.Children.Add($box)
    $script:Groups.Add([pscustomobject]@{ Name = $categoryName; Box = $box; Header = $header; Panel = $panel; All = $all })
    }

function Show-Window {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms

    $script:Window = [System.Windows.Markup.XamlReader]::Parse($WindowXaml)
    $script:UI = @{}
    foreach ($name in [regex]::Matches($WindowXaml, 'x:Name="(\w+)"') | ForEach-Object { $_.Groups[1].Value }) {
        $control = $script:Window.FindName($name)
        if ($control) { $script:UI[$name] = $control }
    }
    $script:Job = $null
    $script:Asking = $false
    $script:Have = @{}
    $script:Recent = [System.Collections.Generic.List[string]]::new()

    $script:SortOn = $false
    foreach ($key in $SortKeys.Keys) {
        $item = [System.Windows.Controls.ComboBoxItem]::new()
        $item.Content = if ($key -eq 'table') { 'Table order' } else { $SortKeys[$key].Label }
        $item.Tag = $key
        if ($key -eq 'no') { continue }
        $null = $script:UI.SortBox.Items.Add($item)
    }
    $script:UI.SortBox.SelectedIndex = 0
    Set-Theme $script:Theme
    Write-Start "Drawing the list of $($Models.Count) entries."
    Add-ModelCards
    # With a long list only the first category starts open: closed ones are not drawn, so the window opens quickly.
    if ($Models.Count -gt 500) { foreach ($group in @($script:Groups | Select-Object -Skip 1)) { Set-GroupOpen $group.Header $false } }
    foreach ($r in @(Get-Roots) + @(Get-Temps)) { Write-Start "Looking at your downloads in $r."; Write-Start "$(@(Get-ItemDirs $r).Count) found there." }
    Update-Count
    Update-Marks
    Write-Start 'Opening the window.'

    $script:UI.ScaleSlider.Add_ValueChanged({
            $script:Scale = [math]::Round($this.Value, 2)
            $script:UI.Layout.LayoutTransform = [System.Windows.Media.ScaleTransform]::new($script:Scale, $script:Scale)
        })
    $script:UI.ScaleSlider.Value = $script:Scale
    if (Test-Admin) { $script:Window.Title += ' (administrator)' }

    $script:UI.ThemeButton.Add_Click({ Set-Theme $(if ($script:Theme -eq 'Dark') { 'Light' } else { 'Dark' }) })
    # Wait for a short break in typing before filtering, so a long list does not lag behind the keys.
    $script:SearchTimer = [System.Windows.Threading.DispatcherTimer]::new()
    $script:SearchTimer.Interval = [TimeSpan]::FromMilliseconds(250)
    $script:SearchTimer.Add_Tick({ $script:SearchTimer.Stop(); Update-View })
    $script:UI.SearchBox.Add_TextChanged({ $script:SearchTimer.Stop(); $script:SearchTimer.Start() })
    foreach ($name in 'TabModels', 'TabTrending', 'TabKnowledge', 'TabSoftware') { $script:UI[$name].Add_Checked({ Set-Order; Update-View; $script:UI.Scroll.ScrollToTop() }) }
    foreach ($site in $TrendSites.Keys) {
        $b = [System.Windows.Controls.Button]::new()
        $b.Content = $site; $b.Tag = $TrendSites[$site]; $b.Margin = [System.Windows.Thickness]::new(0, 0, 6, 6)
        $b.Add_Click({ Open-Page $this.Tag })
        $null = $script:UI.PlacesPanel.Children.Add($b)
    }
    foreach ($name in 'ChipAll', 'ChipCore', 'ChipExtra', 'ChipSmall', 'ChipLic', 'ChipUnc', 'ChipFit', 'ChipNew') {
        $script:UI[$name].Add_Checked({ Update-View; $script:UI.Scroll.ScrollToTop() })
    }
    $script:UI.ChipRisk.Add_Checked({ Set-Order; Update-View; $script:UI.Scroll.ScrollToTop() })
    $script:UI.ChipRisk.Add_Unchecked({ Set-Order; Update-View })
    $script:UI.DownloadedSwitch.Add_Click({ Update-View })
    $script:UI.SortBox.Add_SelectionChanged({ Set-Order; Update-View })
    $script:UI.SortRev.Add_Click({ Set-Order; Update-View })
    $script:UI.MinBox.Add_SelectionChanged({ Update-View; $script:UI.Scroll.ScrollToTop() })
    $script:UI.LogSwitch.Add_Checked({ $script:UI.LogBox.Visibility = 'Visible' })
    $script:UI.LogSwitch.Add_Unchecked({ $script:UI.LogBox.Visibility = 'Collapsed' })
    $script:UI.CollapseButton.Add_Click({ foreach ($g in $script:Groups) { Set-GroupOpen $g.Header $false } })
    $script:UI.ExpandButton.Add_Click({ foreach ($g in $script:Groups) { Set-GroupOpen $g.Header $true } })
    $script:UI.ClearButton.Add_Click({ foreach ($card in $script:Cards) { $card.IsChecked = $false } })
    Add-WindowMenu $script:Window { Get-ListMenu }

    $script:UI.DownloadButton.Add_Click({
            $chosen = @(Get-CheckedModels)
            if (-not $chosen.Count) { Show-Message 'Tick at least one box first.'; return }
            $null = Start-Chosen $chosen
        })
    $script:UI.ResumeButton.Add_Click({ if (Resume-All) { Show-ManagerAfter } else { Show-Message 'Nothing to resume.' } })
    $script:UI.PauseButton.Add_Click({ Switch-Going })
    $script:UI.StopButton.Add_Click({ $script:Shared.Pause = $true; $script:UI.StatusText.Text = 'Stopping...' })
    $script:UI.LinkButton.Add_Click({ Show-LinkInput })
    $script:UI.RemoteButton.Add_Click({ Show-Remote })
    $script:UI.ManagerButton.Add_Click({ Show-Manager (-not ($script:Manager -and $script:Manager.IsVisible)) })
    $script:UI.HelpButton.Add_Click({ Show-HelpText })
    $script:UI.TrendButton.Add_Click({ $script:UI.TabTrending.IsChecked = $true; Start-Task 'trending' @() })
    $script:UI.SpeedButton.Add_Click({ if ($script:Slots.Count) { Show-Message 'Pause the downloads first, or the test cannot measure anything.' } else { Start-Task 'speed' @() } })
    $script:UI.MaxBox.SelectedIndex = $script:MaxActive - 1
    $script:UI.MaxBox.Add_SelectionChanged({ $script:MaxActive = $this.SelectedIndex + 1; Save-UiSettings })
    $script:UI.ArchiveBox.SelectedIndex = @('off', 'smart', 'always').IndexOf($script:Archive)
    $script:UI.ArchiveBox.Add_SelectionChanged({ $script:Archive = [string]$this.SelectedItem.Tag; Save-UiSettings })
    Update-ProxyText
    $script:UI.ProxyButton.Add_Click({
            $text = Show-InputDialog 'Proxy address, for example http://address:8080 or socks5://address:1080. Put user:password@ before the address if it needs a login. Type  off  for no proxy.' $false
            if (-not "$text".Trim()) { return }
            if (-not (Set-Proxy $text)) { Show-Message 'Type it like this: http://address:port or socks5://address:port'; return }
            Save-UiSettings; Update-ProxyText; Start-Task 'proxy' @()
        })
    $script:Window.Add_ContentRendered({ if (-not $script:HwTried) { $script:HwTried = $true; Start-Meter; Set-RefreshTask; $script:RefreshSeen = "$((Get-RefreshState).at)"; if ($script:RemoteOn) { try { Start-WebServer; Start-Remote } catch { Add-Log "WARNING: Phone remote: $($_.Exception.Message)" } }; if ((Test-HwStale) -and -not $script:Job) { Start-Task 'hw' @() } } })
    $script:UI.SumButton.Add_Click({ Show-Sums })
    $script:UI.ArchiveButton.Add_Click({ Show-Archive })
    $script:UI.RefreshButton.Add_Click({ if (-not $script:Refresher) { Start-Refresh -Now } })
    $script:UI.RefreshBox.SelectedIndex = @(12, 6, 24, 0).IndexOf([int]$script:RefreshHours)
    $script:UI.RefreshBox.Add_SelectionChanged({ $script:RefreshHours = [int]$this.SelectedItem.Tag; Save-UiSettings; Set-RefreshTask })
    $script:UI.ProxyTestButton.Add_Click({ Start-Task 'proxy' @() })
    $script:UI.VerifyButton.Add_Click({
            $chosen = @(Get-CheckedModels)
            if (-not $chosen.Count) { Show-Message 'Tick the downloads you want to check first.'; return }
            Start-Task 'verify' @($chosen | ForEach-Object { $_.Name })
        })

    foreach ($name in $EngineNames.Values) { $null = $script:UI.EngineBox.Items.Add($name) }
    $script:UI.EngineBox.SelectedIndex = @($EngineNames.Keys).IndexOf($script:Downloader)
    $script:UI.EngineBox.Add_SelectionChanged({
            $script:Downloader = @($EngineNames.Keys)[$this.SelectedIndex]
            Save-UiSettings
            Add-Log "Download engine: $($EngineNames[$script:Downloader])"
        })
    foreach ($pair in @(@('PackButton', 'pack'), @('UnpackButton', 'unpack'), @('ProtectButton', 'protect'), @('RepairButton', 'repair'), @('ScanButton', 'scan'))) {
        $script:UI[$pair[0]].Tag = $pair[1]
        $script:UI[$pair[0]].Add_Click({
                $chosen = @(Get-CheckedModels)
                if (-not $chosen.Count) { Show-Message 'Tick the downloads you want first.'; return }
                Start-Task $this.Tag @($chosen | ForEach-Object { $_.Name })
            })
    }
    $script:UI.FitButton.Add_Click({ Start-Task 'fit' @() })
    $script:UI.LinksButton.Add_Click({ Start-Task 'links' @() })
    $script:UI.StatsButton.Add_Click({ Start-Task 'stats' @() })

    # my PC: the Fits my GPU chip runs the local detector the first time it is used
    Update-HwText
    $script:UI.ChipFit.Add_Checked({ if (-not $script:Hw -and -not $script:Job) { Start-Task 'hw' @() } })
    $script:UI.HwButton.Add_Click({ $script:ShowPc = $true; Start-Task 'hw' @() })
    $script:UI.HwEditButton.Add_Click({
            $text = Show-InputDialog 'Type your video memory and computer memory in GB, for example:  24 64' $false
            if (-not "$text".Trim()) { return }
            if (Set-HardwareByHand $text) { $script:ListVersion++; $script:SeenVersion = $script:ListVersion; Update-HwText; Update-Cards; Add-Log "This PC: $((Get-HardwareText) -replace "`n", ' - ')" } else { Show-Message 'Type one or two numbers, for example 24 64.' }
        })
    $script:UI.OptionsButton.Add_Click({ Show-Options })
    $script:UI.UpdatesButton.Add_Click({ Start-Task 'updates' @() })
    $script:UI.AboutButton.Add_Click({ Start-Task 'about' @(Get-CheckedModels | ForEach-Object { $_.Name }) })
    foreach ($pair in @(@('ImportLmButton', 'importlm'), @('ImportOllamaButton', 'importollama'))) {
        $script:UI[$pair[0]].Tag = $pair[1]
        $script:UI[$pair[0]].Add_Click({
                $chosen = @(Get-CheckedModels)
                if (-not $chosen.Count) { Show-Message 'Tick the finished downloads you want to import first.'; return }
                Start-Task $this.Tag @($chosen | ForEach-Object { $_.Name })
            })
    }

    $script:UI.FolderButton.Add_Click({ Show-Folders })
    $script:UI.TreeButton.Add_Click({ Show-Tree })
    $script:UI.OpenButton.Add_Click({ Invoke-Item -LiteralPath $script:Root })
    $script:UI.TokenButton.Add_Click({
            $typed = Show-InputDialog 'Paste your Hugging Face token. It is kept in memory only, never saved.' $true
            if ($typed) { $script:Shared.Token = $typed; Add-Log 'Token set for this session.' }
        })
    $script:UI.SaveButton.Add_Click({
            $chosen = @(Get-CheckedModels | ForEach-Object { $_.Name })
            if (-not $chosen.Count) { Show-Message 'Tick at least one box first.'; return }
            $picker = [Microsoft.Win32.SaveFileDialog]::new()
            $picker.Filter = 'Selection (*.json)|*.json'
            $picker.FileName = 'my-models.json'
            $picker.InitialDirectory = $script:Root
            if (-not $picker.ShowDialog($script:Window)) { return }
            @{ Selected = $chosen } | ConvertTo-Json | Set-Content -LiteralPath $picker.FileName
            Add-Log "Saved $($chosen.Count) item(s) to $($picker.FileName)"
        })
    $script:UI.LoadButton.Add_Click({
            $picker = [Microsoft.Win32.OpenFileDialog]::new()
            $picker.Filter = 'Selection (*.json)|*.json'
            $picker.InitialDirectory = $script:Root
            if (-not $picker.ShowDialog($script:Window)) { return }
            $wantedNames = @((Get-Content -LiteralPath $picker.FileName -Raw | ConvertFrom-Json).Selected)
            foreach ($card in $script:Cards) { $card.IsChecked = $wantedNames -contains $ByNo[[int]$card.Tag].Name }
            Add-Log "Loaded selection from $($picker.FileName)"
        })

    $script:Window.Add_PreviewKeyDown({
            param($from, $e)
            if ($e.Key -eq 'F' -and ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control)) {
                $null = $script:UI.SearchBox.Focus(); $e.Handled = $true
            }
            elseif ($e.Key -eq 'Escape' -and $script:UI.SearchBox.Text) { $script:UI.SearchBox.Text = ''; $e.Handled = $true }
            elseif ($e.Key -eq 'F1') { Show-Shortcuts; $e.Handled = $true }
            elseif ([System.Windows.Input.Keyboard]::Modifiers -band ([System.Windows.Input.ModifierKeys]::Control -bor [System.Windows.Input.ModifierKeys]::Alt)) { return }
            elseif ([System.Windows.Input.Keyboard]::FocusedElement -is [System.Windows.Controls.Primitives.TextBoxBase] -and [System.Windows.Input.Keyboard]::FocusedElement -ne $script:UI.LogBox) { return }
            elseif ([System.Windows.Input.Keyboard]::FocusedElement -is [System.Windows.Controls.ComboBox] -or [System.Windows.Input.Keyboard]::FocusedElement -is [System.Windows.Controls.ComboBoxItem]) { return }
            else {
                # The same single keys as on the web page
                $e.Handled = $true
                switch ("$($e.Key)") {
                    'D' { Invoke-Button 'DownloadButton' }
                    'P' { Switch-Going }
                    'O' { Switch-Rest }
                    'V' { Invoke-ManagerTool { Switch-Estimate } }
                    'Z' { Invoke-ManagerTool { Set-QueueOrder 'size' } }
                    'F' { Switch-Parts; Show-Manager }
                    'R' { Invoke-Button 'ResumeButton' }
                    'Q' { Invoke-Button 'ManagerButton' }
                    'T' { Invoke-Button 'TrendButton' }
                    { $_ -in 'D1', 'NumPad1' } { $script:UI.TabModels.IsChecked = $true }
                    { $_ -in 'D2', 'NumPad2' } { $script:UI.TabTrending.IsChecked = $true }
                    { $_ -in 'D3', 'NumPad3' } { $script:UI.TabKnowledge.IsChecked = $true }
                    { $_ -in 'D4', 'NumPad4' } { $script:UI.TabSoftware.IsChecked = $true }
                    'A' { Select-OpenCards }
                    'C' { Invoke-Button 'ClearButton' }
                    'M' { Invoke-Button 'SumButton' }
                    'K' { Invoke-Button 'ArchiveButton' }
                    'B' { Invoke-Button 'TreeButton' }
                    'N' { Invoke-Button 'LinkButton' }
                    'W' { Invoke-Button 'RemoteButton' }
                    'G' { Invoke-Button 'HwButton' }
                    'E' { $open = -not @($script:Groups | Where-Object { $_.Panel.Visibility -eq 'Visible' }).Count; foreach ($g in $script:Groups) { Set-GroupOpen $g.Header $open } }
                    'L' { $script:UI.LogSwitch.IsChecked = -not $script:UI.LogSwitch.IsChecked }
                    'I' { Invoke-Button 'ThemeButton' }
                    'S' { Show-Options }
                    'H' { Show-HelpText }
                    'Oem2' { if ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Shift) { Show-Shortcuts } else { $null = $script:UI.SearchBox.Focus() } }
                    default { $e.Handled = $false }
                }
            }
        })
    $script:Window.Dispatcher.add_UnhandledException({
            param($from, $e)
            Add-Log "WARNING: $($e.Exception.Message)"
            $e.Handled = $true
        })

    $timer = [System.Windows.Threading.DispatcherTimer]::new()
    $timer.Interval = [TimeSpan]::FromMilliseconds(200)
    $timer.Add_Tick({
            if ($script:Asking) { return }    # a question is on screen
            $script:Asking = $true
            try {
                Read-LogQueue
                if ($script:Job) {
                    if ($script:Shared.Status -and -not $script:Shared.Pause) { $script:UI.StatusText.Text = $script:Shared.Status; if ($script:Job.Mode -in 'organize', 'flatten' -and $script:TreeWin) { $script:TreeUI.TreeStatus.Text = $script:Shared.Status } }
                    $script:UI.Progress.Value = $script:Shared.Percent
                    if ($script:Job.Handle.IsCompleted) { Complete-Job }
                }
                if (Update-Slots) { Update-Marks; $script:RoomAt = $null; Update-Manager }
                if (Get-PendingAsk) { Resolve-Ask }
                if ($script:LinkMine -and $script:LinkView -and $script:LinkView.state -ne 'busy') { Show-LinkChoice }
                if ($script:SyncWindow) { $script:SyncWindow = $false; Sync-Window }
                $script:TickNo++
                if ($script:TickNo % 5 -eq 0) {    # once a second
                    if (Test-ShowAsked) { if ($script:Window.WindowState -eq 'Minimized') { $script:Window.WindowState = 'Normal' }; $null = $script:Window.Activate() }
                    Update-OptNow
                    Show-Room
                    Update-Manager
                    Update-MeterPanel
                    if (Update-Keeper) { Update-Marks }
                    Update-Alerts
                    if (Update-Refresher) { $script:ListVersion++; $script:SeenVersion = $script:ListVersion; Add-LinkCards; Add-FoundCards; Add-TrendCards; Update-Cards; Set-Order; Update-Marks; Update-View }
                    $script:UI.RefreshText.Text = if ($script:Refresher -and $script:Refresher.Shared.Status) { "$($script:Refresher.Shared.Status)" } else { Get-RefreshText }
                    if (-not $script:Job -and $script:Slots.Count) {
                        $v = Get-QueueView | Where-Object { $_.State -in 'active', 'pausing', 'finishing' } | Sort-Object { $_.State -eq 'finishing' } | Select-Object -First 1
                        if ($v) { $script:UI.StatusText.Text = "$($v.Name)   $(Get-ViewText $v)"; $script:UI.Progress.Value = Get-Percent $v }
                    }
                }
            }
            catch { Add-Log "WARNING: $($_.Exception.Message)" }
            finally { $script:Asking = $false }
        })
    $script:TickNo = 0
    $timer.Start()
    $script:RemoteTimer = [System.Windows.Threading.DispatcherTimer]::new()
    $script:RemoteTimer.Interval = [TimeSpan]::FromMilliseconds(100)
    $script:RemoteTimer.Add_Tick({ try { Update-WindowRemote } catch { Add-Log "WARNING: $($_.Exception.Message)" } })
    $script:RemoteTimer.Start()
    $script:Window.Add_ContentRendered({ if (-not $script:Shown) { $script:Shown = $true; Write-Start 'Ready. Keep this black window open.'; if ($script:Going) { Show-Manager }; if ($script:FoldersDue) { Show-Folders } } })

    $script:Window.Add_Closing({
            Write-Start 'Closing. It stops the downloads first, which can take half a minute.'
            if ($script:Job) { $script:Shared.Closing = $true; $script:Shared.Pause = $true; $null = $script:Job.Handle.AsyncWaitHandle.WaitOne(8000) }
            $script:RemoteTimer.Stop(); $script:Leaving = $true
            Stop-WebServer
            Stop-AllSlots    # lets curl and the others stop, and records the downloads as paused
            Save-UiSettings
            Write-Start 'Closed. Your queue is saved.'
        })

    $null = $script:Window.ShowDialog()
    $timer.Stop()
}

# ------------------------------------------------------------ web page ------------------------------------------------------------
# A very small web server for the page in AI-Model-List.html. It listens on this PC only (127.0.0.1), so no other computer can
# reach it. Every request needs a key that is made fresh at each start and handed to the page in its address. Names of other
# hosts are refused, which stops a web site from reaching in through the browser.
# With the phone remote on, your own phone gets in as well, through Tailscale and with a key of its own (see the phone remote part).
$script:WebServer = $null
$script:Reply = @{ Zip = $false }
$script:ListCache = @{ Version = -1; Body = $null }
$script:PageCache = @{ At = $null; Plain = $null; Zip = $null }

function Send-Reply($Client, [int]$Code, [string]$Type, [byte[]]$Body) {
    $reason = @{ 200 = 'OK'; 400 = 'Bad Request'; 403 = 'Forbidden'; 404 = 'Not Found'; 500 = 'Error' }[$Code]
    $packed = ''
    if ($script:Reply.Zip -and $Body.Length -gt 1200 -and $Type -notlike 'image/*') { $Body = if ([object]::ReferenceEquals($Body, $script:PageCache.Plain)) { $script:PageCache.Zip } else { Compress-Reply $Body }; $packed = "Content-Encoding: gzip`r`n" }
    $head = "HTTP/1.1 $Code $reason`r`nContent-Type: $Type`r`nContent-Length: $($Body.Length)`r`n${packed}Cache-Control: no-store`r`nX-Content-Type-Options: nosniff`r`n" +
    "X-Frame-Options: DENY`r`nReferrer-Policy: no-referrer`r`nContent-Security-Policy: default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; img-src 'self' data:; manifest-src 'self'; worker-src 'self'; base-uri 'none'; form-action 'none'`r`nConnection: close`r`n`r`n"
    $stream = $Client.GetStream()
    $stream.WriteTimeout = 10000
    $bytes = [Text.Encoding]::ASCII.GetBytes($head)
    $stream.Write($bytes, 0, $bytes.Length)
    $stream.Write($Body, 0, $Body.Length)
    $stream.Flush()
}

# Over the mobile network the list is six times smaller this way.
function Compress-Reply([byte[]]$Body) {
    $to = [IO.MemoryStream]::new(); $zip = [IO.Compression.GZipStream]::new($to, [IO.Compression.CompressionLevel]::Fastest)
    $zip.Write($Body, 0, $Body.Length); $zip.Dispose()
    , $to.ToArray()
}
function Get-WebPageBytes {
    $at = [IO.File]::GetLastWriteTimeUtc($WebPagePath)
    if ($script:PageCache.At -ne $at) { $plain = [IO.File]::ReadAllBytes($WebPagePath); $script:PageCache = @{ At = $at; Plain = $plain; Zip = (Compress-Reply $plain) } }
    , $script:PageCache.Plain
}

function Send-Json($Client, $Data, [int]$Code = 200) {
    Send-Reply $Client $Code 'application/json; charset=utf-8' ([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Data -Depth 7 -Compress)))
}

# Reads one request. $null = not a request this server understands.
function Read-Request($Client) {
    $stream = $Client.GetStream()
    $stream.ReadTimeout = 3000
    $data = [IO.MemoryStream]::new()
    $buffer = [byte[]]::new(16384)
    $end = -1
    while ($end -lt 0) {
        $n = $stream.Read($buffer, 0, $buffer.Length)
        if ($n -le 0 -or $data.Length -gt 65536) { return $null }
        $data.Write($buffer, 0, $n)
        $end = [Text.Encoding]::ASCII.GetString($data.ToArray()).IndexOf("`r`n`r`n")
    }
    $lines = [Text.Encoding]::ASCII.GetString($data.ToArray(), 0, $end) -split "`r`n"
    if ($lines[0] -notmatch '^(GET|POST) (/\S*) HTTP/1\.[01]$') { return $null }
    $request = @{ Method = $Matches[1]; Path = $Matches[2]; Headers = @{}; Body = '' }
    foreach ($line in $lines | Select-Object -Skip 1) { $name, $value = $line -split ':\s*', 2; if ($name) { $request.Headers[$name.ToLowerInvariant()] = "$value".Trim() } }
    $length = 0
    if ($request.Headers['content-length'] -match '^\d{1,6}$') { $length = [int]$request.Headers['content-length'] }
    if ($length -gt 200000) { return $null }
    while ($data.Length -lt $end + 4 + $length) {
        $n = $stream.Read($buffer, 0, $buffer.Length)
        if ($n -le 0) { return $null }
        $data.Write($buffer, 0, $n)
    }
    if ($length) { $request.Body = [Text.Encoding]::UTF8.GetString($data.ToArray(), $end + 4, $length) }
    return $request
}

function Test-SameText([string]$A, [string]$B) {
    [System.Security.Cryptography.CryptographicOperations]::FixedTimeEquals([Text.Encoding]::UTF8.GetBytes($A), [Text.Encoding]::UTF8.GetBytes($B))
}

function Get-WebModel($m) {
    $score = Get-Score $m
    [ordered]@{
        no = $m.No; set = $m.Set; name = $m.Name; gb = $m.GB; use = $m.Use; lic = $m.License; cat = $m.Category; kind = $m.Kind; url = Get-Link $m; unc = [bool]$m.Unc
        dl30 = $m.Dl30; dlall = $m.DlAll; likes = $m.Likes; out = $m.Released; rank = $m.Rank; score = $score; thumb = Get-Thumb $score; fresh = [bool](Test-IsNew $m); added = "$($m.Added)"; speed = $(if ($script:Tries[$m.Name].ok) { $script:Tries[$m.Name].speed } else { $null }); flag = $(if ($flag = Get-Flag $m) { [ordered]@{ state = "$($flag.state)"; text = $FlagWords["$($flag.state)"]; note = "$($flag.note)"; since = "$($flag.since)" } } else { $null })
        by = Get-Trust $m; rate = Get-Rating $m; why = Get-RatingText $m; fit = Get-Fit $m; pack = $m.Source -notmatch '(?i)gguf|^(gh|web|zim|file|dir):'
    }
}


# ---- live meters
# One background reader keeps $Meter up to date every two seconds, for the window and the page. It never holds up the downloads.
$script:Meter = $null
$MeterCode = @'
param($Meter)
$clock = [System.Diagnostics.Stopwatch]::StartNew()
$smi = $null; $line = $null; $cards = @{}
$engine = $null; $memory = $null; $looked = $false
$last = $null
function Get-CpuTimes {
    if ($Meter.Windows) { return [AiModelDownloader.Meter]::Times() }
    $v = @(([IO.File]::ReadLines('/proc/stat') | Select-Object -First 1) -split '\s+' | Select-Object -Skip 1 | ForEach-Object { [long]$_ })
    return @(($v[3] + $v[4]), ($v[0..7] | Measure-Object -Sum).Sum)
}
try {
    if ($Meter.Smi) {
        try {
            $psi = [System.Diagnostics.ProcessStartInfo]::new($Meter.Smi, '--query-gpu=index,utilization.gpu,memory.used,memory.total,temperature.gpu,power.draw --format=csv,noheader,nounits -l 2')
            $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.CreateNoWindow = $true
            $smi = [System.Diagnostics.Process]::Start($psi)
            if ($Meter.Windows) { $null = [AiModelDownloader.Native]::Own($smi.Handle) }
            $line = $smi.StandardOutput.ReadLineAsync()
        }
        catch { $smi = $null }
    }
    while (-not $Meter.Stop) {
        try {
            $now = @(Get-CpuTimes)
            if ($last -and $now[1] -gt $last[1]) { $Meter.cpu = [math]::Round([math]::Max(0, [math]::Min(100, 100 * (1 - ($now[0] - $last[0]) / ($now[1] - $last[1]))))) }
            $last = $now
            if ($Meter.Windows) { $m = [AiModelDownloader.Meter]::Memory(); $Meter.ramTotal = [math]::Round($m[0] / 1GB, 1); $Meter.ramUsed = [math]::Round(($m[0] - $m[1]) / 1GB, 1) }
            else {
                $text = [IO.File]::ReadAllText('/proc/meminfo')
                $all = [double][regex]::Match($text, 'MemTotal:\s+(\d+)').Groups[1].Value / 1MB; $free = [double][regex]::Match($text, 'MemAvailable:\s+(\d+)').Groups[1].Value / 1MB
                $Meter.ramTotal = [math]::Round($all, 1); $Meter.ramUsed = [math]::Round($all - $free, 1)
            }
        }
        catch { $Meter.Problem = "$($_.Exception.Message)" }
        if ($smi) {
            while ($line -and $line.IsCompleted) {
                if ($null -eq $line.Result) { $line = $null; break }
                $v = @("$($line.Result)" -split ',' | ForEach-Object { $_.Trim() })
                if ($v.Count -ge 5 -and $v[0] -match '^\d+$') {
                    $n = @($v | ForEach-Object { $d = 0.0; if ([double]::TryParse($_, [Globalization.NumberStyles]::Float, [cultureinfo]::InvariantCulture, [ref]$d)) { $d } else { $null } })
                    $cards[$v[0]] = @{ gpu = $n[1]; used = $n[2]; total = $n[3]; temp = $n[4]; watt = $n[5] }
                }
                $line = $smi.StandardOutput.ReadLineAsync()
            }
            # With several cards: the one with the most memory, and of equal ones the busiest.
            $c = $cards.Values | Sort-Object { [double]$_.total }, { [double]$_.gpu } -Descending | Select-Object -First 1
            if ($c) { $Meter.gpu = $c.gpu; $Meter.vramUsed = [math]::Round([double]$c.used / 1024, 1); $Meter.vramTotal = [math]::Round([double]$c.total / 1024, 1); $Meter.temp = $c.temp; $Meter.watt = $c.watt }
            if (-not $line) { $smi = $null; foreach ($k in 'gpu', 'vramUsed', 'temp', 'watt') { $Meter[$k] = $null } }
        }
        elseif ($Meter.Windows -and -not $Meter.Smi) {
            # AMD and Intel: the counters behind the Task Manager. The busiest part of the chip counts, as it does there.
            try {
                if (-not $looked) {
                    $looked = $true
                    $engine = "$(@(Get-CimClass -ClassName 'Win32_PerfFormattedData_*GPUEngine' -ErrorAction SilentlyContinue)[0].CimClassName)"
                    $memory = "$(@(Get-CimClass -ClassName 'Win32_PerfFormattedData_*GPUAdapterMemory' -ErrorAction SilentlyContinue)[0].CimClassName)"
                }
                if ($engine) {
                    $sum = @{}
                    foreach ($e in Get-CimInstance -ClassName $engine -ErrorAction Stop) { $k = "$($e.Name)" -replace '^pid_\d+_', ''; $sum[$k] = [double]$sum[$k] + [double]$e.UtilizationPercentage }
                    $Meter.gpu = [math]::Round([math]::Min(100, [double]($sum.Values | Measure-Object -Maximum).Maximum))
                }
                if ($memory -and $Meter.vramTotal -gt 0) { $Meter.vramUsed = [math]::Round([double](Get-CimInstance -ClassName $memory -ErrorAction Stop | Measure-Object DedicatedUsage -Maximum).Maximum / 1GB, 1) }
            }
            catch { $engine = $null; $memory = $null; $Meter.gpu = $null; $Meter.vramUsed = $null }
        }
        $Meter.at = [DateTime]::UtcNow
        $until = $clock.ElapsedMilliseconds + 2000
        while (-not $Meter.Stop -and $clock.ElapsedMilliseconds -lt $until) { Start-Sleep -Milliseconds 100 }
    }
}
finally { if ($smi) { try { if (-not $smi.HasExited) { $smi.Kill() } } catch { }; $smi.Dispose() } }
'@

function Start-Meter {
    if ($script:Meter) { return }
    if ($IsWindows) {
        if (-not (Initialize-Native)) { return }
        if (-not ('AiModelDownloader.Meter' -as [type])) {
            try {
                Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace AiModelDownloader {
    public static class Meter {
        [StructLayout(LayoutKind.Sequential)] struct Status { public uint Length, Load; public ulong Total, Free, TotalPage, FreePage, TotalVirtual, FreeVirtual, Extended; }
        [DllImport("kernel32.dll")] static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
        [DllImport("kernel32.dll")] static extern bool GlobalMemoryStatusEx(ref Status status);
        public static long[] Times() { long i, k, u; GetSystemTimes(out i, out k, out u); return new long[] { i, k + u }; } // kernel time already holds the idle time
        public static ulong[] Memory() { var s = new Status(); s.Length = (uint)Marshal.SizeOf(typeof(Status)); GlobalMemoryStatusEx(ref s); return new ulong[] { s.Total, s.Free }; }
    }
}
'@
            }
            catch { Write-Verbose "No live meters: $($_.Exception.Message)"; return }
        }
    }
    $exe = "$((Get-Command -Name 'nvidia-smi' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source)"
    if (-not $exe -and $IsWindows) { $p = Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'; if ([IO.File]::Exists($p)) { $exe = $p } }
    $script:Meter = [hashtable]::Synchronized(@{ Stop = $false; Windows = [bool]$IsWindows; Smi = $exe; cpu = $null; ramUsed = $null; ramTotal = $null; gpu = $null; vramUsed = $null; vramTotal = $(if (-not $exe) { [double]$script:Hw.vramGB }); temp = $null; watt = $null; at = $null })
    $script:MeterShell = [powershell]::Create()
    $null = $script:MeterShell.AddScript($MeterCode).AddArgument($script:Meter)
    $script:MeterHandle = $script:MeterShell.BeginInvoke()
}

function Stop-Meter {
    if (-not $script:Meter) { return }
    $script:Meter.Stop = $true
    if ($script:MeterHandle.AsyncWaitHandle.WaitOne(3000)) { $script:MeterShell.Dispose() }
    $script:Meter = $null
}

# The meters to show: name, percent and the words next to it. What this PC does not tell is left out.
function Get-MeterView {
    $m = $script:Meter
    if (-not $m -or -not $m.at -or ([DateTime]::UtcNow - $m.at).TotalSeconds -gt 15) { return }
    if ($null -ne $m.gpu) { [pscustomobject]@{ id = 'gpu'; name = 'GPU'; percent = [int]$m.gpu; text = "$([int]$m.gpu)%$(if ($null -ne $m.temp) { ", $([int]$m.temp) $([char]0xB0)C" })$(if ($m.watt -gt 0) { ", $([int]$m.watt) W" })" } }
    if ($null -ne $m.vramUsed -and $m.vramTotal -gt 0) { [pscustomobject]@{ id = 'vram'; name = 'Video memory'; percent = [int][math]::Min(100, 100 * $m.vramUsed / $m.vramTotal); text = '{0:0.0} of {1:0.#} GB' -f $m.vramUsed, $m.vramTotal } }
    if ($null -ne $m.cpu) { [pscustomobject]@{ id = 'cpu'; name = 'CPU'; percent = [int]$m.cpu; text = "$([int]$m.cpu)%" } }
    if ($m.ramTotal -gt 0) { [pscustomobject]@{ id = 'ram'; name = 'RAM'; percent = [int](100 * $m.ramUsed / $m.ramTotal); text = '{0:0.0} of {1:0.#} GB' -f $m.ramUsed, $m.ramTotal } }
}

function Get-WebState([long]$Since) {
    $ask = Get-PendingAsk
    $have = @{}
    foreach ($n in $script:HaveInfo.Keys) { $h = $script:HaveInfo[$n]; $have[$n] = $(if ($h.Packed) { 'packed' } elseif ($h.Status -eq 'complete') { 'done' } else { 'part' }) }
    $free = Get-RoomBytes; $queueNow = @(Get-QueueView); $peek = Get-PeekView $queueNow; $peek.text = Get-PeekText $peek
    $lines = @()
    if ($Since -lt $script:LogStart) { $Since = $script:LogStart }
    if ($Since -lt $script:LogStart + $script:WebLog.Count) { $lines = @($script:WebLog.GetRange([int]($Since - $script:LogStart), [int]($script:LogStart + $script:WebLog.Count - $Since))) }
    [ordered]@{
        version = $script:ListVersion; admin = Test-Admin; windows = [bool]$IsWindows; root = $script:Root; free = $free; meters = @(Get-MeterView); refreshText = Get-RefreshText; refreshHours = $script:RefreshHours; refreshing = $(if ($script:Refresher) { "$($script:Refresher.Shared.Status)" } else { $null }); hardware = Get-HardwareText; pc = @(Get-PcReport); vram = [double]$script:Hw.vramGB; ram = [double]$script:Hw.ramGB; ramFree = [double]$script:Hw.ram.freeGB; engine = $script:Downloader; engines = $EngineNames
        connections = $script:Connections; limit = $script:LimitMBps; max = $script:MaxActive; archive = $script:Archive; going = $script:Going; rest = (Get-RestAction)
        startAt = $(if ($script:StartAt) { $script:StartAt.ToString('ddd HH:mm') } else { '' }); net = @(Get-NetLines); netAllow = $script:NetAllow; anyway = [bool]$script:Anyway; watch = Get-WatchText; slow = @($script:SlowReport); dmAfter = (Get-Opt 'dmAfter')
        job = $(if ($script:Job) { @{ mode = $script:Job.Mode; status = "$($script:Shared.Status)"; percent = [int]$script:Shared.Percent } } else { $null })
        ask = $(if ($ask) { @{ id = $ask.Ask.Id; prompt = $ask.Ask.Prompt; secure = $ask.Ask.Secure; default = $ask.Ask.Default; choices = @($ask.Ask.Choices); link = "$($ask.Ask.Link)" } } else { $null })
        adding = Get-LinkView; window = [bool]$script:Window
        remote = [ordered]@{ on = $script:RemoteOn; state = $script:Remote.State; you = $script:Caller; name = "$($script:Phone.name)"; push = [bool]$script:Phone.sub }
        queue = $queueNow; peek = $peek; finished = @($script:Finished | Select-Object -First 12 | ForEach-Object { @{ name = $_.Name; size = $_.Size; result = $_.Result; at = $_.At.ToString('HH:mm') } })
        check = $script:LastCheck; listed = $script:LastListed
        tree = @{ no = $script:TreeNo; note = $script:TreeNote }; foldersDue = $script:FoldersDue; temp = $script:Temp; roots = @(Get-Roots)
        away = $script:Away; copies = @($script:Copies.Keys); keeper = $(if ($script:Keeper) { "$($script:Keeper.Shared.Status)" } else { '' })
        have = $have; log = $lines; logNext = $script:LogStart + $script:WebLog.Count
        trend = $(if ($script:Trend) { @{ date = "$($script:Trend.date)"; ollama = @($script:Trend.ollama) } } else { $null }); stats = $script:StatsDate; token = [bool]$script:Shared.Token; proxy = $script:Proxy -replace '//[^@/]+@', '//'; proxyReady = Test-ProxyReady
    }
}

function Start-WebJob([string]$Mode, [string[]]$Names) {
    if ($script:Job) { throw 'Another task is still running. Wait for it, or press Stop task.' }
    if ($Mode -eq 'speed' -and $script:Slots.Count) { throw 'Pause the downloads first, or the test cannot measure anything.' }
    if ($script:Window) { Start-Task $Mode $Names } else { Start-Worker $Mode $Names }
}

# Everything a button on the page can do. Only list numbers and fixed words are accepted, never a command or a path to run.
function Invoke-WebAction($In) {
    $names = @(foreach ($n in @($In.nos)) { if (($n -as [int]) -and $ByNo.ContainsKey([int]$n)) { $ByNo[[int]$n].Name } })
    $op = "$($In.op)"
    switch ($op) {
        { $_ -in 'remoteon', 'remoteoff', 'remotecode', 'remotedrop', 'pushon', 'pushoff', 'pushtest', 'forget' } { return (Invoke-RemoteAction $op $In) }
        'link' { Start-Link "$($In.url)"; return '' }
        'linkadd' { return (Add-Link "$($In.id)" $In.picks) }
        'linkdrop' { $script:LinkView = $null; return '' }
        'download' { if (-not $names.Count) { throw 'Tick something first.' }; $n = Add-Downloads $names; return "$n added to the queue." }
        'resume' { $n = Resume-All; return $(if ($n) { "$n in the queue." } else { 'Nothing to resume.' }) }
        { $_ -in 'pause', 'play', 'top', 'remove' } { if ((Get-QueueItem "$($In.name)") -or ($script:Packing -and $script:Packing.Name -eq "$($In.name)")) { Invoke-QueueAction $op "$($In.name)" }; return '' }
        'group' { return (Invoke-QueueGroup "$($In.value)" @(@($In.names) | Select-Object -First 5000 | ForEach-Object { "$_" }) "$($In.before)") }
        'estimate' { return (Switch-Estimate) }
        'sort' { return (Set-QueueOrder "$($In.value)") }
        { $_ -in 'pauseall', 'playall', 'pauserest', 'playrest' } { Invoke-QueueAction $op; return '' }
        { $_ -in 'verify', 'protect', 'repair', 'scan', 'pack', 'unpack', 'importlm', 'importollama' } { if (-not $names.Count) { throw 'Tick the downloads you want first.' }; Start-WebJob $op $names; return '' }
        { $_ -in 'trending', 'links', 'stats', 'hw', 'updates', 'fit', 'speed', 'proxy', 'whyslow' -and $null -eq $In.value } { if ($op -eq 'whyslow') { $script:SlowReport = @(); $script:Shared.Extra = Get-SlowFacts }; Start-WebJob $op @(); return '' }
        'checksum' {
            $script:Shared.Extra = @{ Expected = "$($In.expected)"; File = "$($In.file)"; Type = "$($In.type)"; Site = "$($In.site)" }
            if ("$($In.file)".Trim()) { Start-WebJob 'anyfile' @() } elseif ($names.Count) { Start-WebJob 'checksum' $names } else { throw 'Tick something first, or type the name of a file.' }
            $script:LastCheck = $null
            return ''
        }
        'listed' { if (-not (Test-InList "$($In.name)")) { throw 'This download is not in the list any more, so there is nothing to look up. Paste a checksum instead.' }; Start-WebJob 'listed' @("$($In.name)"); $script:LastListed = $null; return '' }
        'about' { Start-WebJob 'about' $names; return '' }
        'folders' { $m = Set-Folders "$($In.done)" "$($In.temp)" ([bool]$In.ask); $script:ListVersion++; return $m }
        'foldersok' { $script:FoldersDue = $false; return '' }
        'dest' { return (Set-ItemDest "$($In.name)" "$($In.value)") }
        { $_ -in 'organize', 'flatten' } { return (Start-Organize $op ([bool]$In.own) ([bool]$In.new)) }
        'opendest' { $f = Find-ModelFolder "$($In.name)"; if (-not $f) { throw 'Nothing is there yet.' }; Invoke-Item -LiteralPath $f; return '' }
        'archive' { return (Invoke-ArchiveAction "$($In.act)" "$($In.value)" $names) }
        'stopjob' { if ($script:Job) { $script:Shared.Pause = $true }; return '' }
        'answer' {
            $ask = Get-PendingAsk
            if ($ask -and $ask.Ask.Id -eq "$($In.id)") { $ask.Shared.Ask = $null; $ask.Shared.Answer = @{ Id = $ask.Ask.Id; Text = "$($In.text)" } }
            return ''
        }
        'engine' { if ("$($In.value)" -in 'hfd', 'aria2', 'curl') { $script:Downloader = "$($In.value)"; Save-Config }; return 'Used from the next download on.' }
        'limit' { return (Set-Limit $In.value) }
        'timetable' { return (Set-Timetable $In.table) }
        'anyway' { return (Set-Anyway ([bool]$In.value)) }
        'startwhen' { return (Set-Moment 'start' "$($In.value)") }
        'stopwhen' { return (Set-Moment 'stop' "$($In.value)") }
        'option' { $k = "$($In.name)"; if ($k -notin @($PanelSpec.items.k) -or -not (Set-Opt $k $In.value)) { throw 'That value does not work here.' }; Save-Config; $null = Update-Net -Now; return '' }
        'askfolders' { $script:AskFolders = [bool]$In.value; Save-Config; return '' }
        'max' { if (($In.value -as [int]) -in 1..4) { $script:MaxActive = [int]$In.value; Save-Config }; return '' }
        'archive' { if ("$($In.value)" -in 'off', 'smart', 'always') { $script:Archive = "$($In.value)"; Save-Config }; return '' }
        'refreshnow' { if ($script:Refresher) { return 'It is already refreshing.' }; Start-Refresh -Now; return 'Refreshing the list. You can go on working.' }
        'refreshhours' { if (($In.value -as [int]) -in 0, 6, 12, 24) { $script:RefreshHours = [int]$In.value; Save-Config; Set-RefreshTask }; return '' }
        'token' { $script:Shared.Token = "$($In.value)".Trim(); return $(if ($script:Shared.Token) { 'Token set until you close the program.' } else { 'Token cleared.' }) }
        'proxy' { if (-not (Set-Proxy "$($In.value)")) { throw 'Type it like this: http://address:port or socks5://address:port, with user:password@ in front of the address if it needs a login.' }; Save-Config; Start-WebJob 'proxy' @(); return $(if ($script:Proxy) { 'Proxy set. Downloads that are running keep their old connection until you pause and continue them.' } else { 'No proxy.' }) }
        'memory' { if (-not (Set-HardwareByHand "$($In.value)")) { throw 'Type one or two numbers, for example 24 64.' }; $script:ListVersion++; return '' }
        'startat' {
            if (-not "$($In.value)".Trim()) { $script:StartAt = $null; Save-Queue; return 'Start time cleared.' }
            $when = ConvertTo-StartTime "$($In.value)"
            if (-not $when) { throw 'That is not a time. Try 02:30 or 11:45pm.' }
            $script:StartAt = $when; Save-Queue
            return "New downloads start at $($when.ToString('ddd HH:mm'))."
        }
        'folder' { $m = Set-Folders "$($In.value)" $script:Temp $script:AskFolders; $script:ListVersion++; return $m }
        'openfolder' { Invoke-Item -LiteralPath $script:Root; return '' }
        'quit' { $script:WebOpen = $false; $script:QuitAsked = $true; return $(if ($script:Caller -eq 'phone') { 'The downloader is closed. Start it again at the PC.' } else { 'Closed. You can close this tab.' }) }
    }
    throw 'Unknown request.'
}

# Who is asking: 'pc' (the browser here), 'phone' (yours, through Tailscale) or '' (nobody we know).
function Get-WebCaller($Request, [int]$WebPort) {
    $h = $Request.Headers
    $through = @($h.Keys | Where-Object { $_ -like 'tailscale-*' -or $_ -like 'x-forwarded-*' -or $_ -in 'forwarded', 'via' }).Count
    if ($h['host'] -in "127.0.0.1:$WebPort", "localhost:$WebPort") { return $(if ($through) { '' } else { 'pc' }) }
    if ($script:RemoteOn -and $script:Remote.State -eq 'on' -and $script:Remote.Login -and -not $h.ContainsKey('tailscale-funnel-request') -and
        "$($h['host'])" -eq $script:Remote.Host -and "$($h['tailscale-user-login'])" -eq $script:Remote.Login) { return 'phone' }
    ''
}

function Invoke-WebRequestHandler($Client, [string]$Key, [int]$WebPort) {
    $request = Read-Request $Client
    if (-not $request) { return }
    $script:Phone = $null
    $script:Caller = Get-WebCaller $request $WebPort
    $script:Reply.Zip = $script:Caller -eq 'phone' -and "$($request.Headers['accept-encoding'])" -match '\bgzip\b'
    if (-not $script:Caller) { Send-Json $Client @{ error = 'Not allowed.' } 403; return }
    $path, $query = $request.Path -split '\?', 2
    if ($request.Method -eq 'GET' -and $path -eq '/') { Send-Reply $Client 200 'text/html; charset=utf-8' (Get-WebPageBytes); return }
    if ($script:Caller -eq 'phone') {
        if ($request.Method -eq 'GET' -and $path -eq '/sw.js') { Send-Reply $Client 200 'text/javascript; charset=utf-8' ([Text.Encoding]::UTF8.GetBytes($PhoneWorker)); return }
        if ($request.Method -eq 'GET' -and $path -eq '/icon.png') { Send-Reply $Client 200 'image/png' ([Convert]::FromBase64String($PhoneIcon)); return }
        if ($request.Method -eq 'GET' -and $path -eq '/app.webmanifest') {
            $code = if ("$query" -match '^k=([0-9a-f]{64})$') { $Matches[1] } else { '' }
            if (-not (Find-Phone $code)) { Send-Json $Client @{ error = 'Not paired.' } 403; return }
            Send-Reply $Client 200 'application/manifest+json; charset=utf-8' ([Text.Encoding]::UTF8.GetBytes((Get-PhoneManifest $code))); return
        }
        if ($request.Method -eq 'POST' -and $path -eq '/api/pair') {
            try { $in = $request.Body | ConvertFrom-Json; Send-Json $Client @{ key = Add-Phone "$($in.code)" "$($in.name)" } } catch { Send-Json $Client @{ error = "$($_.Exception.Message)" } 400 }
            return
        }
    }
    if ($path -notlike '/api/*') { Send-Json $Client @{ error = 'Not found.' } 404; return }
    if ($script:Caller -eq 'phone') {
        $script:Phone = Find-Phone "$($request.Headers['x-key'])"
        if (-not $script:Phone) { Send-Json $Client @{ error = 'This phone is not paired any more. Scan the code on the PC again.'; pair = $true } 403; return }
        $script:PhoneSeen[$script:Phone.id] = [DateTime]::UtcNow
        if ($path -eq '/api/state') { $script:PhoneLook = [DateTime]::UtcNow }
    }
    elseif (-not (Test-SameText "$($request.Headers['x-key'])" $Key)) { Send-Json $Client @{ error = 'This tab has an old key. Open the page again with Start Web Page.' } 403; return }
    try {
        if ($request.Method -eq 'GET' -and $path -eq '/api/list') {
            if ($script:ListCache.Version -ne $script:ListVersion) { $script:ListCache = @{ Version = $script:ListVersion; Body = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject @{ version = $script:ListVersion; models = @($Models | ForEach-Object { Get-WebModel $_ }); sites = $TrendSites } -Depth 7 -Compress)) } }
            Send-Reply $Client 200 'application/json; charset=utf-8' $script:ListCache.Body; return
        }
        if ($request.Method -eq 'GET' -and $path -eq '/api/remote' -and $script:Caller -eq 'pc') { Send-Json $Client (Get-RemoteView); return }
        if ($request.Method -eq 'GET' -and $path -eq '/api/push' -and $script:Caller -eq 'phone') { Send-Json $Client @{ key = Get-VapidPublic }; return }
        if ($request.Method -eq 'GET' -and $path -eq '/api/state') { $since = 0L; if ($query -match '^since=(\d{1,15})$') { $since = [long]$Matches[1] }; Send-Json $Client (Get-WebState $since); return }
        if ($request.Method -eq 'GET' -and $path -eq '/api/folders') { Send-Json $Client (Get-FolderChoices); return }
        if ($request.Method -eq 'GET' -and $path -eq '/api/organize') { Send-Json $Client (Get-TreeView); return }
        if ($request.Method -eq 'GET' -and $path -eq '/api/archive') { Send-Json $Client (Get-ArchiveView); return }
        if ($request.Method -eq 'GET' -and $path -eq '/api/files') { Send-Json $Client @{ downloads = @(Get-CheckFiles) }; return }
        if ($request.Method -eq 'GET' -and $path -eq '/api/options') { Send-Json $Client (Get-OptionsView); return }
        if ($request.Method -eq 'POST' -and $path -eq '/api/room') { Send-Json $Client (Get-Room @(foreach ($n in ($request.Body | ConvertFrom-Json).nos) { if ($n -as [int] -and $ByNo[[int]$n]) { $ByNo[[int]$n] } })); return }
        if ($request.Method -eq 'POST' -and $path -eq '/api/parts') { Send-Json $Client @{ items = @(foreach ($n in @(($request.Body | ConvertFrom-Json).names | Select-Object -First 200)) { Get-ItemFiles "$n" }) }; return }
        if ($request.Method -eq 'POST' -and $path -eq '/api/browse') { Send-Json $Client (Get-FolderView "$(($request.Body | ConvertFrom-Json).path)"); return }
        if ($request.Method -eq 'POST' -and $path -eq '/api/do') { $message = Invoke-WebAction ($request.Body | ConvertFrom-Json); if ($script:Window) { $script:SyncWindow = $true }; Send-Json $Client @{ ok = $true; message = "$message" }; return }
        Send-Json $Client @{ error = 'Not found.' } 404
    }
    catch { Send-Json $Client @{ error = "$($_.Exception.Message)" } 400 }
}

# Names in one folder, so the page can offer a file to check. It only lists names; nothing is opened.
function Get-FolderView([string]$Path) {
    $drives = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and $_.DriveType -in 'Fixed', 'Removable', 'Network' } | ForEach-Object { $_.Name } | Select-Object -First 40)
    if (-not $Path) { $Path = Join-Path $HOME 'Downloads'; if (-not [IO.Directory]::Exists($Path)) { $Path = $HOME } }
    if (-not [IO.Path]::IsPathFullyQualified($Path) -or -not [IO.Directory]::Exists($Path)) { throw "No such folder: $Path" }
    $dir = [IO.DirectoryInfo]::new($Path)
    $files = @($dir.EnumerateFiles() | Sort-Object LastWriteTime -Descending | Select-Object -First 500)
    @{ path = $dir.FullName; parent = "$($dir.Parent.FullName)"; drives = $drives; folders = @($dir.EnumerateDirectories() | Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::Hidden) } | ForEach-Object { $_.Name } | Sort-Object | Select-Object -First 500)
        files = @($files | ForEach-Object { @{ name = $_.Name; full = $_.FullName; size = $_.Length } }) }
}

# What has to happen after a finished background task, for the window and the page alike
function Complete-JobResult($Job) {
    switch ($Job.Mode) {
        'stats' { Import-Stats }
        'hw' { Read-Hardware; if ($script:Meter -and -not $script:Meter.Smi) { $script:Meter.vramTotal = [double]$script:Hw.vramGB } }
        'trending' { Import-Trending }
        'try' { Import-Tries }
        { $_ -in 'health', 'healthall' } { if ($Job.Shared.Result) { Complete-Upkeep $Job.Shared.Result } }
        { $_ -in 'organize', 'flatten' } { $script:TreeNo++; $script:TreeNote = "$($Job.Shared.Result)" }
        'speed' { Use-SpeedResult $Job.Shared.Result }
        'whyslow' { $script:SlowReport = @($Job.Shared.Result | ForEach-Object { $_ }) }
        'listed' { $script:LastListed = @{ name = "$($Job.Shared.Result.Name)"; note = "$($Job.Shared.Result.Note)"; rows = @($Job.Shared.Result.Rows) } }
        { $_ -in 'checksum', 'anyfile' } { $script:CheckNo++; $script:LastCheck = @{ no = $script:CheckNo; one = $Job.Mode -eq 'anyfile'; note = "$($Job.Shared.Result.Note)"; rows = @($Job.Shared.Result.Rows) } }
    }
}

$WebPagePath = Join-Path (Split-Path -Parent $ScriptFile) 'AI-Model-List.html'
$script:ListVersion = 1
$script:WebLog = [System.Collections.Generic.List[string]]::new()
$script:LogStart = 0L
$script:QuitAsked = $false
$script:SyncWindow = $false
function Add-WebLog([string]$Line) {
    $script:WebLog.Add("$(Get-Date -Format 'HH:mm')  $("$Line".Trim())")
    if ($script:WebLog.Count -gt 1500) { $script:WebLog.RemoveRange(0, 500); $script:LogStart += 500 }
}
# The page always has it; the window only while the phone remote is on.
function Start-WebServer {
    if ($script:WebServer) { return }
    if (-not [IO.File]::Exists($WebPagePath)) { throw "The page is missing: $WebPagePath" }
    $listener = $null; $at = 0
    foreach ($p in $Port..($Port + 20)) {
        try { $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $p); $listener.Start(); $at = $p; break } catch { $listener = $null }
    }
    if (-not $listener) { throw "No free port between $Port and $($Port + 20)." }
    $key = [Convert]::ToHexString([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(24)).ToLowerInvariant()
    $script:WebServer = @{ Listener = $listener; Port = $at; Key = $key; Waiting = [System.Collections.Generic.List[object]]::new() }
}
# Answers what has come in. True = there was something to do.
function Update-WebServer {
    $s = $script:WebServer; if (-not $s) { return $false }
    $busy = $false
    while ($s.Listener.Pending()) { $s.Waiting.Add(@{ Client = $s.Listener.AcceptTcpClient(); Since = [DateTime]::UtcNow }) }
    foreach ($w in @($s.Waiting)) {
        # Browsers open spare connections and say nothing on them; those must not hold up the rest.
        $ready = $false
        try { $ready = $w.Client.Available -gt 0 } catch { Write-Verbose 'Connection gone.' }
        if (-not $ready -and ([DateTime]::UtcNow - $w.Since).TotalSeconds -lt 8) { continue }
        $null = $s.Waiting.Remove($w)
        $busy = $true
        try { if ($ready) { Invoke-WebRequestHandler $w.Client $s.Key $s.Port } } catch { Write-Verbose "Request failed: $($_.Exception.Message)" } finally { $w.Client.Dispose() }
    }
    $busy
}
function Stop-WebServer {
    if (-not $script:WebServer) { return }
    Stop-Remote -Wait
    $script:WebServer.Listener.Stop()
    foreach ($w in $script:WebServer.Waiting) { $w.Client.Dispose() }
    $script:WebServer = $null
}

function Start-WebPage([switch]$NoBrowser) {
    Start-WebServer
    $address = "http://127.0.0.1:$($script:WebServer.Port)/#key=$($script:WebServer.Key)"
    $script:WebOpen = $true
    foreach ($r in @(Get-Roots) + @(Get-Temps)) { Write-Start "Looking at your downloads in $r."; Write-Start "$(@(Get-ItemDirs $r).Count) found there." }
    Update-HaveInfo
    Write-Start 'Ready. Opening the page in your browser.'
    Write-Host ''
    Write-Host 'The web page is running. Keep this window open; you may minimise it.' -ForegroundColor Green
    Write-Host "If the page did not open by itself, copy this address into your browser:`n  $address"
    Write-Host 'To stop: press Quit on the page, or Ctrl+C here. Downloads are paused and kept.'
    if (-not $NoBrowser) { Open-Page $address }
    if (Test-HwStale) { Start-WebJob 'hw' @() }
    Start-Meter
    Set-RefreshTask
    $script:RefreshSeen = "$((Get-RefreshState).at)"
    if ($script:RemoteOn) { Start-Remote }
    $lastLook = [DateTime]::UtcNow; $tick = [DateTime]::MinValue
    try {
        while ($script:WebOpen) {
            $busy = Update-WebServer
            $line = $null
            while ($script:Shared.Log.TryDequeue([ref]$line)) { if ("$line".Trim()) { Add-WebLog $line } }
            if ($script:Job -and $script:Job.Handle.IsCompleted) {
                $job = $script:Job
                Close-Worker $job
                $script:Job = $null
                Complete-JobResult $job
                Update-HaveInfo
                $script:ListVersion++
            }
            if (([DateTime]::UtcNow - $tick).TotalMilliseconds -gt 900) { $tick = [DateTime]::UtcNow; if (Test-ShowAsked) { Open-Page $address }; if (Update-Refresher) { $script:ListVersion++ }; if (Update-Keeper) { Update-HaveInfo }; Update-Alerts; Update-Remote; $null = Update-Link }
            if (Update-Slots) { Update-HaveInfo; $lastLook = [DateTime]::UtcNow }
            elseif (([DateTime]::UtcNow - $lastLook).TotalSeconds -gt 60) { Update-HaveInfo; $lastLook = [DateTime]::UtcNow }
            if (-not $busy) { Start-Sleep -Milliseconds 40 }
        }
    }
    finally {
        Stop-WebServer
        Write-Start 'Closing. It stops the downloads first, which can take half a minute.'
        if ($script:Job) { $script:Shared.Closing = $true; $script:Shared.Pause = $true; $null = $script:Job.Handle.AsyncWaitHandle.WaitOne(8000) }
        Stop-AllSlots
        Write-Start 'Closed. Your queue is saved.'
    }
}

# ------------------------------------------------------------ main ------------------------------------------------------------

$found = @(Get-Command -Name 'curl.exe' -CommandType Application -ErrorAction SilentlyContinue)
if (-not $found.Count) { $found = @(Get-Command -Name 'curl' -CommandType Application -ErrorAction SilentlyContinue) }
$script:Curl = if ($found.Count) { $found[0].Source } else { '' }
Import-Trending
Import-Watch
Import-Tries
if (-not $script:Curl) { throw 'curl was not found. Windows 10 and 11 include it as curl.exe.' }
if ($Engine) { return }    # the window's worker only needs the functions above

if ($Refresh) {
    $config = Read-Config
    Use-Config $config
    $script:Root = if ($config.Root) { "$($config.Root)" } else { Join-Path $HOME 'AI-Models' }
    $script:Shared = New-Shared
    $script:Closed = $true
    $script:FreshFlags = @()
    Update-Everything -OnlyWhenDue
    # The app is closed, so messages go out from here. Rules are applied when it is opened again.
    if ((Get-Opt 'healthClosed') -and [int](Get-Opt 'healthDays')) { try { Test-Health -MaxGB 100 } catch { Write-Warning $_.Exception.Message } }
    if ($script:FreshFlags.Count) { Add-Alert 'Gone' 'gone, locked or changed at the source' $script:FreshFlags }
    if ($script:Damaged.Count) { Add-Alert 'Damage' 'damaged' $script:Damaged.ToArray() }
    if ($script:AlertBag.Count -and -not (Test-Quiet)) { try { Send-Alert (Get-AlertText $script:AlertBag) } catch { Write-Warning "Alert not sent: $($_.Exception.Message)" } }
    return
}

# Lost if the elevated copy closes at once, so keep its window open long enough to read what went wrong.
if ($Elevated) { trap { Write-Warning "$($_.Exception.Message)"; Write-Warning "$($_.ScriptStackTrace)"; $null = Microsoft.PowerShell.Utility\Read-Host 'Press Enter to close'; break } }
if ($IsWindows -and -not $NoAdmin -and -not $Elevated -and -not (Test-Admin)) { Write-Start 'Asking Windows for administrator rights. Look for its question, it can be behind other windows.'; if (Start-Elevated) { Write-Start 'It goes on in a new window.'; return } }

Write-Start 'Reading your settings.'
$config = Read-Config
Use-Config $config
Read-Hardware
$useWindow = $IsWindows -and -not $Console -and -not $Web
$script:Queue = @($config.Queue | Where-Object { $_ })
$wanted = if ($Root) { $Root } else { $config.Root }   # read before the reset: -Root is this same variable
$script:Root = ''
$script:LostRoot = ''
if ($wanted) {
    try {
        $script:Root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($wanted)
        $null = [IO.Directory]::CreateDirectory($script:Root)
    }
    catch {
        # A drive that is unplugged, or a network drive letter that an administrator window cannot see. Remember it for next time.
        Write-Warning "Cannot use folder '$wanted' right now."
        $script:Root = ''
        if (-not $Root) { $script:LostRoot = $wanted }
    }
}
if (-not $script:Root) {
    if ($useWindow -or $Web) {
        $script:Root = Join-Path $HOME 'AI-Models'    # change it with the Change Folder button
        $null = [IO.Directory]::CreateDirectory($script:Root)
    }
    else { $script:Root = Select-Root ''; $script:LostRoot = '' }
}

$script:Shared = New-Shared
$script:Job = $null
if ($useWindow -or $Web) {
    Write-Start "Reading the queue. Downloads are in $($script:Root)$(if ($script:Temp) { ", unfinished ones in $($script:Temp)" })."
    $script:StartState = Restore-Queue
    if ($script:StartState -eq 'other') {
        $answer = Wait-OtherCopy 45
        if ($answer -eq 'shown') { Write-Start 'It was open already. That one is in front now.'; return }
        if ($answer -eq 'busy' -and -not (Stop-OtherCopy $useWindow)) { return }
        $script:StartState = Restore-Queue
        if ($script:StartState -eq 'other') { Write-Start 'The other copy could not be closed. Restart Windows, then open it again.'; Start-Sleep 8; return }
    }
    $script:FoldersDue = $script:AskFolders -or [bool]$script:LostRoot
    if ($script:LostRoot) { $script:Shared.Log.Enqueue("WARNING: Your folder $($script:LostRoot) is not available, so nothing continues by itself. Using $($script:Root) for now. Network drives need their full \\server\share name in administrator mode.") }
    elseif ($script:StartState -eq 'crashed' -or $Recover) {
        $script:Going = $true
        $script:Shared.Log.Enqueue("The last session was cut off. Carrying on with $($script:Items.Count) download(s).")
    }
    elseif ($script:ResumeNext -and $script:Items.Count) {
        if ((Get-Opt 'queueStart') -eq 'hold') { $script:Shared.Log.Enqueue("Your queue is back: $($script:Items.Count) download(s), on hold. Press Start all.") }
        else { $script:Going = $true; $script:HoldForFolders = $script:FoldersDue; $script:Shared.Log.Enqueue("Your queue is back: $($script:Items.Count) download(s). $(if ($script:FoldersDue) { 'It carries on as soon as you have confirmed the folders.' } else { 'Carrying on.' })") }
    }
    elseif ($script:Items.Count) { $script:Shared.Log.Enqueue("Your queue is back: $($script:Items.Count) download(s), on hold as you left it.") }
    $script:ResumeNext = $false
    Save-Config
    Save-Queue
}
elseif ([IO.File]::Exists($QueuePath)) {
    # The text menu takes over what the window left in the queue.
    $file = try { [IO.File]::ReadAllText($QueuePath) | ConvertFrom-Json } catch { $null }
    if (Test-OtherCopy $file) { Write-Warning 'The window or web page is open too. Its queue stays there.' }
    else {
        $script:Queue = @($script:Queue + @($file.items | ForEach-Object { $_.Name }) | Where-Object { $_ } | Select-Object -Unique)
        [IO.File]::Delete($QueuePath)
    }
    Save-Config
}
else { Save-Config }

if ($Web) { Start-WebPage; return }
if ($useWindow) {
    try { Show-Window; return }
    catch { Write-Warning "The window could not open: $($_.Exception.Message)"; Write-Warning "$($_.ScriptStackTrace)"; Write-Host 'Using the text menu instead.' }
    if ($script:Slots.Count) { Stop-AllSlots }
}

Show-Models ''
Show-Help

while ($true) {
    $command = "$(Read-Host "`nNumber to download, or a letter (H = help)")".Trim()
    if (-not $command) { continue }
    $word, $rest = $command -split '\s+', 2
    try {
        if ($word -eq 'q') { break }
        elseif ($word -eq 'h') { Show-Help }
        elseif ($word -eq 'l') { Show-Models "$rest" }
        elseif ($word -eq 'd') { Show-Downloads }
        elseif ($word -eq 'r') { Resume-Downloads }
        elseif ($word -in 'trend', 'trending') { Reset-Pause; Update-Trending; Show-Models 'trend' }
        elseif ($word -eq 'refresh') {
            if ("$rest" -in 'off', '0', '6', '12', '24') { $script:RefreshHours = if ("$rest" -eq 'off') { 0 } else { [int]"$rest" }; Save-Config; Write-Host $(if ($script:RefreshHours) { "The list refreshes every $($script:RefreshHours) hours while the window or the page is open; the Windows task follows at their next start." } else { 'The list no longer refreshes by itself.' }) }
            else { Reset-Pause; Update-Everything }
        }
        elseif ($word -eq 'sum') {
            Reset-Pause
            $number, $expected = "$rest" -split '\s+', 2
            foreach ($n in (Expand-Numbers "$number" $MaxNo)) { if ($ByNo.ContainsKey($n)) { Test-Checksum $ByNo[$n] "$expected" } }
        }
        elseif ($word -eq 'proxy') { if ("$rest".Trim()) { if (Set-Proxy "$rest") { Save-Config } else { Write-Warning 'Type it like this:  PROXY http://address:port   PROXY socks5://address:port   PROXY off' } }; Test-Proxy }
        elseif ($word -eq 'speed') { Test-Speed; Use-SpeedResult $script:SpeedResult }
        elseif ($word -eq 'pack' -and "$rest" -in 'off', 'smart', 'always') { $script:Archive = "$rest".ToLower(); Save-Config; Write-Host "Packing finished downloads: $script:Archive" }
        elseif ($word -in 'pack', 'unpack') {
            Reset-Pause
            foreach ($n in (Expand-Numbers "$rest" $MaxNo)) { if ($ByNo.ContainsKey($n)) { if ($word -eq 'pack') { Compress-Download $ByNo[$n] } else { Expand-Download $ByNo[$n] } } }
        }
        elseif ($word -eq 'f') { $done = Select-Root $script:Root; $wait = "$(Read-Host "Folder for unfinished downloads [Enter = $(if ($script:Temp) { $script:Temp } else { 'the same folder' }), - = the same folder]")".Trim(); if (-not $wait) { $wait = $script:Temp } elseif ($wait -eq '-') { $wait = '' }; Write-Host (Set-Folders $done $wait $script:AskFolders) }
        elseif ($word -eq 'move') { $n, $to = "$rest" -split '\s+', 2; Reset-Pause; if ($ByNo[[int]$n] -and $to) { Move-Download $ByNo[[int]$n] (Resolve-DownloadRoot $to) } else { Write-Host 'Type it like this:  MOVE 12 D:\AI-Models' } }
        elseif ($word -eq 't') { Set-Token }
        elseif ($word -eq 'e') {
            if (-not $rest) { $rest = "$(Read-Host '1 = HuggingFaceModelDownloader, 2 = aria2, 3 = curl')".Trim() }
            Set-Downloader "$rest"
        }
        elseif ($word -eq 'g') { Reset-Pause; Show-Fit }
        elseif ($word -eq 'k') { Test-Links }
        elseif ($word -eq 'hw') { if ("$rest".Trim()) { if (Set-HardwareByHand "$rest") { Write-Host ("Using: {0}" -f ((Get-HardwareText) -replace "`n", ' - ')) -ForegroundColor Green } } else { Update-Hardware } }
        elseif ($word -eq 'limit') { Set-SpeedLimit "$rest" }
        elseif ($word -eq 'u') { Test-Updates }
        elseif ($word -eq 'import') {
            $number, $app, $copy = "$rest" -split '\s+'
            if (-not $number -or -not $app) { Write-Host 'Type it like this:  IMPORT 12 lmstudio   or   IMPORT 12 ollama copy'; continue }
            Reset-Pause
            foreach ($n in (Expand-Numbers $number $MaxNo)) { if ($ByNo.ContainsKey($n)) { Import-ToApp $ByNo[$n] $app.ToLower() ($copy -eq 'copy') } }
        }
        elseif ($word -eq 'at') {
            $time, $numbers = "$rest" -split '\s+', 2
            $when = ConvertTo-StartTime $time
            if (-not $when -or -not $numbers) { Write-Host 'Type it like this:  AT 02:30 12,14   (24-hour time, then the numbers)'; continue }
            $list = @(foreach ($n in (Expand-Numbers $numbers $MaxNo)) { if ($ByNo.ContainsKey($n)) { $ByNo[$n] } })
            if (-not $list.Count) { continue }
            if (Wait-Until $when) { Start-Queue $list }
        }
        elseif ($word -eq 'n') { Update-Stats; Import-Stats }
        elseif ($word -eq 'archive') { Update-HaveInfo; foreach ($s in $OptionSpec) { Write-Host "`n$($s.title)" -ForegroundColor Cyan; foreach ($o in $s.items) { Write-Host "  $($o.k) = $(Get-Opt $o.k)   $($o.label)$(if ($o.of) { "  [$(@($o.of.Keys) -join ', ')]" })" }; Get-SectionReport $s.id | ForEach-Object { Write-Host "  $_" } }; Write-Host "`nChange one with  SET name value.  Ready-made setups:  SETUP $(@($Scenarios.id) -join ', ')" }
        elseif ($word -eq 'set') { $k, $v = "$rest" -split '\s+', 2; if (Set-Opt $k $v) { Save-Config; Write-Host "$k = $(Get-Opt $k)" } else { Write-Warning 'That name or value does not work. Type ARCHIVE to see them.' } }
        elseif ($word -eq 'setup') { if (Use-Scenario "$rest") { Save-Config; Write-Host 'Set.' } else { Write-Warning "Choose one of: $(@($Scenarios.id) -join ', ')" } }
        elseif ($word -eq 'plan') { Update-HaveInfo; New-ArchivePlan; Get-SectionReport 'plan' | ForEach-Object { Write-Host $_ } }
        elseif ($word -in 'copy', 'restore', 'health', 'try') { Reset-Pause; $some = @(foreach ($n in (Expand-Numbers "$rest" ([int]($ByNo.Keys | Measure-Object -Maximum).Maximum))) { $ByNo[$n] }); if ($word -eq 'health') { if ($some) { Test-Health @($some.Name) } else { Test-Health -All } } else { Import-Tries; foreach ($m in $some) { if ($word -eq 'copy') { $null = Copy-Download $m } elseif ($word -eq 'restore') { Restore-Download $m } else { Test-Model $m } } } }
        elseif ($word -eq 'risk') { $risk = @($Models | Where-Object { Get-Flag $_ } | Sort-Object { [IO.Directory]::Exists((Get-ModelFolder $_.Name)) }); if (-not $risk.Count) { Write-Host 'Nothing in the list is gone, locked, moved or changed.' }; foreach ($m in $risk) { $f = Get-Flag $m; Write-Host "#$($m.No)  $($m.Name): $($FlagWords[$f.state]), seen $($f.since). $($f.note)" } }
        elseif ($word -eq 'about') { Reset-Pause; Update-About @(if ("$rest") { foreach ($n in (Expand-Numbers "$rest" ([int]($ByNo.Keys | Measure-Object -Maximum).Maximum))) { $ByNo[$n] } }) }
        elseif ($word -in 'a', 'c', 's') {
            $number, $percent = "$rest" -split '\s+', 2
            if (-not $number) { Write-Host "Type the number too, for example: $($word.ToUpper()) 12"; continue }
            Reset-Pause
            foreach ($n in (Expand-Numbers $number $MaxNo)) {
                if (-not $ByNo.ContainsKey($n)) { continue }
                if ($word -eq 'a') { Protect-Download $ByNo[$n] $(if ($percent -match '^\d{1,2}$' -and [int]$percent -gt 0) { [int]$percent } else { 5 }) }
                elseif ($word -eq 'c') { Repair-Download $ByNo[$n] }
                else { Test-UnsafeCode $ByNo[$n] }
            }
        }
        elseif ($word -eq 'v') {
            if (-not $rest) { Write-Host 'Type the number too, for example: V 12' }
            foreach ($n in (Expand-Numbers "$rest" $MaxNo)) { if ($ByNo.ContainsKey($n)) { Test-Download $ByNo[$n] } }
        }
        else {
            $list = @(foreach ($n in (Expand-Numbers $command $MaxNo)) { if ($ByNo.ContainsKey($n)) { $ByNo[$n] } })
            if ($list.Count -gt 1) {
                $gb = ($list | Where-Object { $_.GB -ne '-' } | ForEach-Object { [double]$_.GB } | Measure-Object -Sum).Sum
                Write-Host ('{0} items, about {1:N1} GB of models.' -f $list.Count, $gb)
                if ("$(Read-Host 'Queue them all? [Y/n]')" -match '^\s*n') { continue }
            }
            if ($list.Count) { Start-Queue $list }
        }
    }
    catch { Write-Warning "$($_.Exception.Message)" }
}
