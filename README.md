# GrokTalk

A Connect IQ watch app that sends typed or spoken prompts to Grok with your own xAI API key.

The key stays in the watch app settings. Nothing in this project contains a key.

## What you can do

- Type a prompt with the watch keyboard (`START`, or MENU > Type).
- Speak a prompt on watches that expose the microphone (`MENU` > Speak). The watch records a few seconds of audio, Grok transcribes it, then Grok answers.
- Read the answer on the watch. UP/DOWN or a swipe scrolls it.
- Keep a short conversation. MENU > New chat clears it.

The phone's Garmin Connect app has to be running, or the watch has to be on Wi-Fi. The watch sends the request through that link.

## Limits

- Requires Connect IQ **6.0.3** (SDK **9.3** or newer) because that is the version that can POST a JSON body and record from the microphone.
- Voice works only on watches that actually have a microphone and support the audio capture API. If yours does not, Type still works.
- Recording stops at about 8 seconds or 18 KB so the clip can cross the phone link. Speak one short question.
- Answers are capped (default 120 tokens, hard ceiling 400). A long reply is dropped by the watch link before it can be shown. The screen asks you to shorten the question.
- The app uses the Chat Completions endpoint (`/v1/chat/completions`) because its JSON is small enough for the watch. The newer Responses API returns a payload that is too large.
- The app cannot listen in the background. The microphone runs only while GrokTalk is the open app and you chose Speak.
- Each watch needs its own build. A `.prg` made for one model will not install on another.

## 1. Get an API key

1. Open [console.x.ai](https://console.x.ai) and create an API key.
2. Keys look like `xai-...`. Usage is billed to that xAI account.

## 2. Install the SDK

1. Create a free account at [developer.garmin.com](https://developer.garmin.com/connect-iq/sdk/).
2. Install Connect IQ SDK **9.3** or newer and the device definition for your watch.
3. Confirm the compiler exists under `%APPDATA%\Garmin\ConnectIQ\Sdks\`.

## 3. Build

From this folder, in PowerShell:

```powershell
.\build.ps1 -ListDevices
.\build.ps1 -Device fenix847mm
```

Use the device id that matches your watch. The id is the folder name under `%APPDATA%\Garmin\ConnectIQ\Devices`. If your watch is not in `manifest.xml`, add an `<iq:product id="that-folder-name"/>` line and build again.

The script creates `developer_key.der` with OpenSSL the first time. Keep that file. Sideloaded builds are signed with it. If OpenSSL is missing, generate a key from the Monkey C editor command **Monkey C: Generate Developer Key** and save it here as `developer_key.der`.

Simulator:

```powershell
.\build.ps1 -Device fenix847mm -Simulator
```

The simulator has no real microphone. Type a prompt there. Voice has to be tried on a watch.

## 4. Install on the watch

1. On the watch, enable developer mode if a sideload is rejected. On many models that is Settings > System > About, then tap the software version until developer mode turns on.
2. Plug the watch in so the `GARMIN` drive appears.
3. Copy `bin\<device>\GrokTalk.prg` to `GARMIN\APPS\`.
4. Eject the watch. GrokTalk shows up in the app list.

## 5. Enter the key

The phone keyboard is the comfortable way to paste a long key:

1. Open Garmin Connect on the phone, select the watch, then Connect IQ settings for GrokTalk.
2. Paste the key into **Grok API key**.
3. Sync the watch.

You can also enter it on the watch with MENU > API key. A key saved on the watch wins over the phone setting. Enter an empty key on the watch to clear that override.

If the first answer says `reasoning_effort` is not recognized, set **Reasoning** to **Off** in the phone settings and sync again.

**Model** defaults to `grok-4.7`. Change it from MENU > Model on the watch. That field is not in the phone settings, because the phone editor can strip the dot and the hyphen out of the model name.

**Speech language** defaults to `en`.

## Day to day

| Control | Action |
| --- | --- |
| START | Type a prompt. While listening, START sends the recording. |
| MENU | Type, Speak, New chat, API key, Model. |
| BACK | Leave the app. While listening, BACK cancels. |
| UP / DOWN | Scroll the answer. |

Speak, wait until the watch shows the words it heard, then read the answer. If it misheard you, MENU > Type and correct it.
