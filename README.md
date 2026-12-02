# GrokTalk

A Connect IQ watch app that sends typed or spoken prompts to Grok with your own xAI API key.

The key stays in the watch app settings. Nothing in this project contains a key.

## What you can do

- Type a prompt with the watch keyboard (`START`, or hold UP > Type).
- Speak a prompt (`hold UP` > Speak). The watch shows a meter while it hears you, transcribes the clip, then answers. The opening sentence plays on the speaker, then the watch listens once more for a follow-up.
- Ask about today from the menu: Recovery, Last activity, Eat, Today's effort, or Ask about today. Those prompts include steps, distance, calories, floors, active minutes, stress, respiration, recovery time, heart rate, Body Battery, and your latest activities.
- Read the last answer in the glance loop, or place the GrokTalk complication on a watch face.
- After a workout is saved, the watch requests a two-sentence debrief when it can reach the phone or Wi-Fi.
- Read the answer on the watch. UP/DOWN or a swipe scrolls it.
- Hold UP > New chat clears the conversation.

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

A sideloaded app has no Connect IQ settings page. For a personal install, put the key on one line in `api_key.txt` (this file is gitignored) and rebuild. For a Connect IQ beta or store install, paste it on the phone:

1. Open Garmin Connect, select the watch, then Connect IQ settings for GrokTalk.
2. Paste the key into **Grok API key**.
3. Sync the watch.

A key pasted in Garmin Connect is the one the app uses. Hold UP > API key still works on the watch when the phone setting is empty.

If the first answer says `reasoning_effort` is not recognized, set **Reasoning** to **Off** in the phone settings and sync again.

**Model** defaults to `grok-4.7`. Change it from MENU > Model on the watch. That field is not in the phone settings, because the phone editor can strip the dot and the hyphen out of the model name.

**Speech language** defaults to `en`.

## Day to day

| Control | Action |
| --- | --- |
| START | Type a prompt. While listening, START sends the recording. |
| Hold UP | Type, Speak, today questions, New chat, API key, Model. |
| BACK | Leave the app. While listening or speaking, BACK cancels. |
| UP / DOWN | Scroll the answer. |

After a spoken reply, the watch listens once for a follow-up. Stay quiet and it returns to the answer. Press BACK to stop.

## Connect IQ beta

The package for other people is built with no personal key:

```powershell
.\build.ps1 -Store -Export
```

That writes `bin\GrokTalk.iq`. Upload it as a beta at [apps.garmin.com](https://apps.garmin.com) after signing in with a Connect IQ developer account. The privacy policy for the listing is [PRIVACY.md](PRIVACY.md). Testers install from Connect IQ, then paste their own xAI key in the phone settings.
