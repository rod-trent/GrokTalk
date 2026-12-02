import Toybox.Application;
import Toybox.Audio;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;

// Chat Completions is used on purpose. The Responses API JSON is large
// enough to exceed the watch-to-phone size limit on a short answer.

(:glance :background)
class JsonUtil {

    static function trim(text) {
        if (!(text instanceof String)) {
            return "";
        }
        var start = 0;
        var finish = text.length();
        while (start < finish && JsonUtil.isSpace(text.substring(start, start + 1))) {
            start += 1;
        }
        while (finish > start && JsonUtil.isSpace(text.substring(finish - 1, finish))) {
            finish -= 1;
        }
        if (start == 0 && finish == text.length()) {
            return text;
        }
        return text.substring(start, finish);
    }

    static function isSpace(c) {
        return c.equals(" ") || c.equals("\n") || c.equals("\r") || c.equals("\t");
    }

    static function clip(text, max) {
        if (!(text instanceof String)) {
            return "";
        }
        if (text.length() <= max) {
            return text;
        }
        return text.substring(0, max);
    }

    static function escape(text) {
        if (!(text instanceof String) || text.length() == 0) {
            return "";
        }
        var out = "";
        var count = text.length();
        for (var i = 0; i < count; i += 1) {
            var c = text.substring(i, i + 1);
            if (c.equals("\\")) {
                out += "\\\\";
            } else if (c.equals("\"")) {
                out += "\\\"";
            } else if (c.equals("\n")) {
                out += "\\n";
            } else if (c.equals("\r")) {
                out += "\\r";
            } else if (c.equals("\t")) {
                out += "\\t";
            } else {
                var bytes = c.toUtf8Array();
                if (bytes.size() == 1 && bytes[0] < 32) {
                    out += " ";
                } else {
                    out += c;
                }
            }
        }
        return out;
    }

    static function hasChar(text, ch) {
        if (!(text instanceof String)) {
            return false;
        }
        var count = text.length();
        for (var i = 0; i < count; i += 1) {
            if (text.substring(i, i + 1).equals(ch)) {
                return true;
            }
        }
        return false;
    }

    static function asNumber(prop, fallback) {
        if (prop == null || prop instanceof String || prop instanceof Dictionary || prop instanceof Array) {
            return fallback;
        }
        try {
            return prop.toNumber();
        } catch (ex) {
            return fallback;
        }
    }

}

class GrokSession {

    const CHAT_URL = "https://api.x.ai/v1/chat/completions";
    const TTS_URL = "https://api.x.ai/v1/tts";
    const STT_URL = "https://api.x.ai/v1/stt";
    const B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    const STT_MODEL = "grok-voice-transcribe-2.0";
    const AUDIO_CAP = 18000;
    const MULTIPART_BOUNDARY = "GrokBnd7c4e8a1d2";

    var view;
    var busy;
    var requestId;
    var pendingUser;
    var listening;
    var sendWhenComplete;
    var audio;
    var captureReady;
    var listenTimer;
    var speechId;
    var speechLimit;
    var speechText;
    var speechJson;
    var speechAudio;
    var speechHeard;
    var speechHooked;
    var lastSamples;
    var includeToday;
    var followListen;

    function initialize(owner) {
        view = owner;
        busy = false;
        requestId = 0;
        speechId = 0;
        speechLimit = 80;
        speechText = "";
        speechJson = false;
        speechAudio = null;
        speechHeard = false;
        speechHooked = false;
        lastSamples = null;
        includeToday = false;
        followListen = false;
        pendingUser = "";
        listening = false;
        sendWhenComplete = false;
        audio = null;
        captureReady = false;
        listenTimer = null;
        applyBundledKey();
    }

    function applyBundledKey() {
        var bundled = (new LocalKey()).value();
        if (!(bundled instanceof String)) {
            return;
        }
        bundled = JsonUtil.trim(bundled);
        if (bundled.length() <= 10) {
            return;
        }
        Application.Storage.setValue("apiKey", bundled);
    }

    function hasKey() {
        return apiKey().length() > 10;
    }

    function keyHint() {
        var key = apiKey();
        if (key.length() < 8) {
            return "Missing";
        }
        return "Ends " + key.substring(key.length() - 4, key.length());
    }

    function apiKey() {
        return GrokKeys.current();
    }

    function model() {
        var stored = Application.Storage.getValue("model");
        if (stored instanceof String && JsonUtil.trim(stored).length() > 0) {
            return JsonUtil.trim(stored);
        }
        var prop = Application.Properties.getValue("model");
        if (prop instanceof String && JsonUtil.trim(prop).length() > 0) {
            return JsonUtil.trim(prop);
        }
        return "grok-4.7";
    }

    function language() {
        var prop = Application.Properties.getValue("language");
        if (!(prop instanceof String)) {
            return "en";
        }
        var code = JsonUtil.trim(prop);
        if (code.length() == 0 || code.length() > 8) {
            return "en";
        }
        if (JsonUtil.hasChar(code, " ") || JsonUtil.hasChar(code, "\"") || JsonUtil.hasChar(code, "\n") || JsonUtil.hasChar(code, "\r")) {
            return "en";
        }
        return code;
    }

    function maxTokens() {
        var value = JsonUtil.asNumber(Application.Properties.getValue("maxTokens"), 120);
        if (value < 40) {
            value = 40;
        }
        if (value > 400) {
            value = 400;
        }
        return value;
    }

    function reasoningValue() {
        return JsonUtil.asNumber(Application.Properties.getValue("reasoning"), 1);
    }

    function systemPrompt() {
        var prompt = "You are Grok on a wristwatch. Be direct and useful.";
        var prop = Application.Properties.getValue("systemPrompt");
        if (prop instanceof String && JsonUtil.trim(prop).length() > 0) {
            prompt = JsonUtil.trim(prop);
        }
        prompt = JsonUtil.clip(prompt, 280);
        prompt += " Reply in under 320 characters of plain text for a watch. Put the answer in the first sentence, because that sentence is spoken aloud. No markdown.";
        return prompt;
    }

    function history() {
        var saved = Application.Storage.getValue("history");
        if (saved instanceof Array) {
            return saved;
        }
        return [];
    }

    function saveApiKey(text) {
        var cleaned = JsonUtil.trim(text);
        if (cleaned.length() == 0) {
            Application.Storage.deleteValue("apiKey");
            if (hasKey()) {
                view.setStatus("Using the phone key", 0);
            } else {
                view.setStatus("API key cleared", 3);
            }
            return;
        }
        Application.Storage.setValue("apiKey", cleaned);
        if (cleaned.length() > 4 && cleaned.substring(0, 4).equals("xai-")) {
            view.setStatus("API key saved", 0);
        } else {
            view.setStatus("Saved. Keys usually start with xai-", 3);
        }
    }

    function saveModel(text) {
        var cleaned = JsonUtil.trim(text);
        if (cleaned.length() == 0) {
            Application.Storage.deleteValue("model");
            view.setStatus("Using " + model(), 0);
            return;
        }
        if (cleaned.length() > 48 || JsonUtil.hasChar(cleaned, "\"") || JsonUtil.hasChar(cleaned, " ") || JsonUtil.hasChar(cleaned, "\n")) {
            view.showError("Model names look like grok-4.7");
            return;
        }
        Application.Storage.setValue("model", cleaned);
        view.setStatus("Model " + cleaned, 0);
    }

    function clearChat() {
        haltSpeech();
        Application.Storage.deleteValue("history");
        Application.Storage.deleteValue("lastAnswer");
        Application.Storage.deleteValue("lastPrompt");
        view.promptText = "";
        view.setStatus("Ready", 0);
        view.showAnswer("New chat.\n\nSTART types a prompt.\nHold UP for the menu.");
    }

    function restoreLast() {
        var saved = Application.Storage.getValue("lastAnswer");
        var savedPrompt = Application.Storage.getValue("lastPrompt");
        if (savedPrompt instanceof String) {
            view.promptText = savedPrompt;
        }
        if (saved instanceof String && saved.length() > 0) {
            view.showAnswer(saved);
            view.setStatus("Ready", 0);
            return true;
        }
        return false;
    }

    function ask(text) {
        var prompt = JsonUtil.trim(text);
        if (prompt.length() == 0) {
            view.setStatus("Say or type something", 0);
            return;
        }
        haltSpeech();
        if (listening) {
            cancelVoice();
        }
        if (!hasKey()) {
            view.showError("No API key yet.\n\nPut it in api_key.txt on the PC and reinstall.");
            return;
        }
        if (busy) {
            view.setStatus("Still working", 1);
            return;
        }
        prompt = JsonUtil.clip(prompt, 300);
        if (includeToday) {
            includeToday = false;
            var today = GrokToday.line();
            if (today.length() > 0) {
                prompt = JsonUtil.clip(prompt + " Today on this watch: " + today, 700);
            }
        }
        pendingUser = prompt;
        view.promptText = prompt;
        view.setStatus("Thinking", 1);
        view.showAnswer("Thinking...");
        postChat(history());
    }

    function postChat(turns) {
        var body = buildChatBody(turns);
        if (body.length() > 4000 && turns.size() > 0) {
            postChat([]);
            return;
        }
        busy = true;
        requestId += 1;
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => {
                "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON,
                "Authorization" => "Bearer " + apiKey()
            },
            :body => body,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON,
            :context => requestId
        };
        try {
            Communications.makeWebRequest(GrokSession.CHAT_URL, null, options, method(:onChat));
        } catch (ex) {
            busy = false;
            System.println(ex);
            view.showError("Could not start the request. Check that the phone app is open.");
        }
    }

    function buildChatBody(turns) {
        var json = "{\"model\":\"" + JsonUtil.escape(model()) + "\"";
        json += ",\"max_tokens\":" + maxTokens();
        var effort = reasoningValue();
        if (effort == 2) {
            json += ",\"reasoning_effort\":\"medium\"";
        } else if (effort == 1) {
            json += ",\"reasoning_effort\":\"low\"";
        }
        json += ",\"messages\":[";
        json += "{\"role\":\"system\",\"content\":\"" + JsonUtil.escape(systemPrompt()) + "\"}";
        for (var i = 0; i < turns.size(); i += 1) {
            var msg = turns[i];
            if (!(msg instanceof Dictionary)) {
                continue;
            }
            var role = msg["role"];
            var content = msg["content"];
            if (!(role instanceof String) || !(content instanceof String)) {
                continue;
            }
            if (!role.equals("user") && !role.equals("assistant")) {
                continue;
            }
            json += ",{\"role\":\"" + role + "\",\"content\":\"" + JsonUtil.escape(JsonUtil.clip(content, 180)) + "\"}";
        }
        json += ",{\"role\":\"user\",\"content\":\"" + JsonUtil.escape(pendingUser) + "\"}]}";
        return json;
    }

    function onChat(code, data, context) {
        if (context != requestId) {
            return;
        }
        busy = false;
        if (code < 200 || code >= 300) {
            view.showError(errorText(code, data));
            return;
        }
        var reply = extractReply(data);
        if (reply == null) {
            if (hasReasoningOnly(data)) {
                view.showError("Grok spent the reply on reasoning and sent no answer. Set Reasoning to Low, or raise Max tokens a little.");
            } else {
                view.showError("Grok sent nothing back.");
            }
            return;
        }
        remember(pendingUser, reply);
        view.showAnswer(reply);
        beginSpeech(reply);
    }

    function remember(userText, reply) {
        var turns = history();
        turns.add({"role" => "user", "content" => JsonUtil.clip(userText, 180)});
        turns.add({"role" => "assistant", "content" => JsonUtil.clip(reply, 180)});
        while (turns.size() > 4) {
            turns = turns.slice(2, turns.size());
        }
        Application.Storage.setValue("history", turns);
        Application.Storage.setValue("lastPrompt", JsonUtil.clip(userText, 180));
        Application.Storage.setValue("lastAnswer", JsonUtil.clip(reply, 500));
        GrokFace.publish(reply);
    }

    function askToday(text) {
        includeToday = true;
        ask(text);
    }

    function extractReply(data) {
        if (!(data instanceof Dictionary) || !data.hasKey("choices")) {
            return null;
        }
        var choices = data["choices"];
        if (!(choices instanceof Array) || choices.size() == 0) {
            return null;
        }
        var choice = choices[0];
        if (!(choice instanceof Dictionary) || !choice.hasKey("message")) {
            return null;
        }
        var message = choice["message"];
        if (!(message instanceof Dictionary) || !message.hasKey("content")) {
            return null;
        }
        var content = message["content"];
        if (content instanceof String && JsonUtil.trim(content).length() > 0) {
            return JsonUtil.trim(content);
        }
        return null;
    }

    function hasReasoningOnly(data) {
        if (!(data instanceof Dictionary) || !data.hasKey("choices")) {
            return false;
        }
        var choices = data["choices"];
        if (!(choices instanceof Array) || choices.size() == 0) {
            return false;
        }
        var choice = choices[0];
        if (!(choice instanceof Dictionary) || !choice.hasKey("message")) {
            return false;
        }
        var message = choice["message"];
        if (!(message instanceof Dictionary) || !message.hasKey("reasoning_content")) {
            return false;
        }
        var reasoning = message["reasoning_content"];
        return reasoning instanceof String && reasoning.length() > 0;
    }

    function errorText(code, data) {
        if (code == 401) {
            return "API key was rejected. Check it under MENU > API key, or in Garmin Connect.";
        }
        if (code == 402) {
            return "xAI refused the request. Check billing on the API key account.";
        }
        if (code == 404) {
            return "Unknown model. Set it to grok-4.7 under MENU > Model.";
        }
        if (code == 429) {
            return "Rate limited. Wait a moment and try again.";
        }
        var detail = bodyMessage(data);
        if (detail != null && code >= 400) {
            return JsonUtil.clip(detail, 220);
        }
        if (code == Communications.BLE_CONNECTION_UNAVAILABLE) {
            return "No connection. Open Garmin Connect on your phone, or join Wi-Fi on the watch.";
        }
        if (code == Communications.BLE_REQUEST_TOO_LARGE) {
            return "That was too big to send from the watch. Use a shorter prompt.";
        }
        if (code == Communications.NETWORK_RESPONSE_TOO_LARGE || code == Communications.NETWORK_RESPONSE_OUT_OF_MEMORY) {
            return "The reply was too big for the watch. Ask for less, or lower Max tokens.";
        }
        if (code == Communications.BLE_HOST_TIMEOUT || code == Communications.BLE_SERVER_TIMEOUT || code == Communications.NETWORK_REQUEST_TIMED_OUT) {
            return "Timed out. Check the phone connection and try again.";
        }
        if (code == Communications.BLE_QUEUE_FULL) {
            return "The watch is still sending. Try again in a moment.";
        }
        return "Request failed (" + code + ").";
    }

    function bodyMessage(data) {
        if (!(data instanceof Dictionary)) {
            return null;
        }
        if (data.hasKey("error")) {
            var err = data["error"];
            if (err instanceof String) {
                return err;
            }
            if (err instanceof Dictionary && err.hasKey("message") && err["message"] instanceof String) {
                return err["message"];
            }
        }
        if (data.hasKey("message") && data["message"] instanceof String) {
            return data["message"];
        }
        return null;
    }

    function startVoice() {
        var keepFollow = followListen;
        haltSpeech();
        followListen = keepFollow;
        if (busy) {
            view.setStatus("Still working", 1);
            return;
        }
        if (!hasKey()) {
            view.showError("Add your Grok API key before speaking.\n\nMENU > API key.");
            return;
        }
        if (!(Toybox has :Audio)) {
            view.showError("This watch software has no microphone API. Type the prompt instead.");
            return;
        }
        var format = {
            :containerFormat => Audio.CONTAINER_OGG,
            :codec => Audio.CODEC_OPUS,
            :frequency => Audio.FREQ_16_KHZ,
            :channels => Audio.CHANNEL_MONO
        };
        try {
            if (!Audio.Capture.isFormatSupported(format)) {
                format[:frequency] = Audio.FREQ_8_KHZ;
            }
            if (!Audio.Capture.isFormatSupported(format)) {
                view.showError("This watch has no microphone the app can use. Type the prompt instead.");
                return;
            }
            var settings = {
                :format => format,
                :windowSize => 1024,
                :windowFilledBehavior => Audio.Capture.WINDOW_FILLED_CONTINUE
            };
            var filters = Audio.Capture.getSupportedFilters();
            if (filters instanceof Array) {
                for (var i = 0; i < filters.size(); i += 1) {
                    if (filters[i] == Audio.Capture.FILTER_NREC) {
                        settings[:filters] = [Audio.Capture.FILTER_NREC];
                        break;
                    }
                }
            }
            var windows = [1024, 512];
            var started = false;
            for (var w = 0; w < windows.size(); w += 1) {
                settings[:windowSize] = windows[w];
                try {
                    Audio.Capture.initializeAudioCapture(self, settings);
                    started = true;
                    break;
                } catch (windowError) {
                    System.println(windowError);
                }
            }
            if (!started) {
                view.showError("Microphone did not start. Type the prompt instead.");
                return;
            }
            captureReady = true;
            audio = new [0]b;
            lastSamples = null;
            sendWhenComplete = false;
            listening = true;
            view.listening = true;
            if (!followListen) {
                view.promptText = "";
                view.showAnswer("Speak now.");
            } else {
                view.setStatus("Your turn", 2);
            }
            view.noteAudio(1);
            view.startHearPulse();
            Audio.Capture.start();
            listenTimer = new Timer.Timer();
            listenTimer.start(method(:onListenTimeout), 8000, false);
        } catch (ex) {
            listening = false;
            view.listening = false;
            view.stopHearPulse();
            sendWhenComplete = false;
            System.println(ex);
            if (captureReady) {
                try {
                    Audio.Capture.stop();
                } catch (stopError) {
                    System.println(stopError);
                }
            }
            view.showError("Microphone did not start. Type the prompt instead.");
        }
    }

    function onListenTimeout() {
        listenTimer = null;
        if (followListen && (audio == null || audio.size() < 200)) {
            quietListenEnd();
            return;
        }
        finishVoice();
    }

    function quietListenEnd() {
        followListen = false;
        listening = false;
        view.listening = false;
        view.stopHearPulse();
        sendWhenComplete = false;
        stopTimer();
        try {
            if (captureReady) {
                Audio.Capture.stop();
            }
        } catch (ex) {
            System.println(ex);
        }
        audio = null;
        lastSamples = null;
        view.setStatus("Ready", 0);
    }

    // Stop on a timer so onData never calls stop() on the capture that invoked it.
    function finishVoice() {
        if (!listening) {
            return;
        }
        listening = false;
        view.listening = false;
        view.stopHearPulse();
        sendWhenComplete = true;
        stopTimer();
        listenTimer = new Timer.Timer();
        listenTimer.start(method(:stopCapture), 100, false);
    }

    function stopCapture() {
        listenTimer = null;
        try {
            Audio.Capture.stop();
        } catch (ex) {
            System.println(ex);
            sendAudio();
        }
    }

    function cancelVoice() {
        if (!listening && audio == null) {
            return;
        }
        followListen = false;
        listening = false;
        view.listening = false;
        view.stopHearPulse();
        sendWhenComplete = false;
        stopTimer();
        try {
            if (captureReady) {
                Audio.Capture.stop();
            }
        } catch (ex) {
            System.println(ex);
        }
        audio = null;
        lastSamples = null;
        view.setStatus("Ready", 0);
        view.showAnswer("Voice canceled.");
    }

    function stopTimer() {
        if (listenTimer != null) {
            listenTimer.stop();
            listenTimer = null;
        }
    }

    function onData(audioData) {
        if (!listening || audio == null || audioData == null) {
            return;
        }
        var room = GrokSession.AUDIO_CAP - audio.size();
        if (room <= 0 || audioData.size() > room) {
            finishVoice();
            return;
        }
        audio.addAll(audioData);
        view.noteAudio(voiceLevel(audioData));
        if (audio.size() >= GrokSession.AUDIO_CAP) {
            finishVoice();
        }
    }

    function voiceLevel(chunk) {
        if (!(chunk instanceof ByteArray) || chunk.size() == 0) {
            return 1;
        }
        var step = chunk.size() / 48;
        if (step < 1) {
            step = 1;
        }
        var samples = [];
        for (var i = 0; i < chunk.size() && samples.size() < 48; i += step) {
            samples.add(chunk[i]);
        }
        if (!(lastSamples instanceof Array) || lastSamples.size() != samples.size()) {
            lastSamples = samples;
            return 1;
        }
        var diff = 0;
        for (var j = 0; j < samples.size(); j += 1) {
            var delta = samples[j] - lastSamples[j];
            if (delta < 0) {
                delta = 0 - delta;
            }
            diff += delta;
        }
        lastSamples = samples;
        var avg = diff / samples.size();
        if (avg < 4) {
            return 1;
        }
        if (avg < 10) {
            return 2;
        }
        if (avg < 18) {
            return 3;
        }
        if (avg < 30) {
            return 4;
        }
        return 5;
    }

    function onError(error) {
        listening = false;
        view.listening = false;
        view.stopHearPulse();
        sendWhenComplete = false;
        stopTimer();
        System.println("capture " + error);
        view.showError("Microphone error. Type the prompt instead.");
    }

    function onComplete() {
        view.listening = false;
        listening = false;
        if (sendWhenComplete) {
            sendWhenComplete = false;
            sendAudio();
        }
    }

    function sendAudio() {
        followListen = false;
        if (audio == null) {
            return;
        }
        var payload = audio;
        audio = null;
        sendWhenComplete = false;
        if (payload.size() < 200) {
            view.showError("Didn't hear enough. Move closer and try Speak again.");
            return;
        }
        if (busy) {
            view.setStatus("Still working", 1);
            return;
        }
        busy = true;
        requestId += 1;
        view.setStatus("Transcribing", 1);
        try {
            var options = {
                :method => Communications.HTTP_REQUEST_METHOD_POST,
                :headers => {
                    "Content-Type" => "multipart/form-data; boundary=" + GrokSession.MULTIPART_BOUNDARY,
                    "Authorization" => "Bearer " + apiKey()
                },
                :body => multipart(payload),
                :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON,
                :context => requestId
            };
            Communications.makeWebRequest(GrokSession.STT_URL, null, options, method(:onTranscript));
        } catch (ex) {
            busy = false;
            System.println(ex);
            view.showError("Could not send the recording. Type the prompt instead.");
        }
    }

    function multipart(payload) {
        var boundary = GrokSession.MULTIPART_BOUNDARY;
        var head = "--" + boundary + "\r\n";
        head += "Content-Disposition: form-data; name=\"model\"\r\n\r\n";
        head += GrokSession.STT_MODEL + "\r\n";
        head += "--" + boundary + "\r\n";
        head += "Content-Disposition: form-data; name=\"language\"\r\n\r\n";
        head += language() + "\r\n";
        head += "--" + boundary + "\r\n";
        head += "Content-Disposition: form-data; name=\"format\"\r\n\r\n";
        head += "true\r\n";
        head += "--" + boundary + "\r\n";
        head += "Content-Disposition: form-data; name=\"file\"; filename=\"prompt.ogg\"\r\n";
        head += "Content-Type: audio/ogg\r\n\r\n";
        var tail = "\r\n--" + boundary + "--\r\n";
        var body = new [0]b;
        body.addAll(head.toUtf8Array());
        body.addAll(payload);
        body.addAll(tail.toUtf8Array());
        return body;
    }

    function onTranscript(code, data, context) {
        if (context != requestId) {
            return;
        }
        busy = false;
        if (code < 200 || code >= 300) {
            view.showError(errorText(code, data));
            return;
        }
        var heard = null;
        if (data instanceof Dictionary && data.hasKey("text")) {
            heard = data["text"];
        }
        if (!(heard instanceof String) || JsonUtil.trim(heard).length() == 0) {
            view.showError("No words recognized. Try Speak again, or type it.");
            return;
        }
        ask(JsonUtil.trim(heard));
    }

    function beginSpeech(reply) {
        if (!(Toybox has :Audio)) {
            view.speaking = false;
            view.setStatus("Ready", 0);
            return;
        }
        followListen = true;
        speechText = reply;
        speechLimit = 80;
        speechJson = false;
        speechHeard = false;
        speechId += 1;
        view.speaking = true;
        requestSpeech();
    }

    function haltSpeech() {
        followListen = false;
        var wasSpeaking = view.speaking;
        speechId += 1;
        speechHeard = false;
        speechAudio = null;
        view.speaking = false;
        if (wasSpeaking) {
            busy = false;
        }
        if (!(Toybox has :Audio)) {
            return;
        }
        try {
            Audio.Output.stop();
        } catch (ex) {
            System.println(ex);
        }
    }

    function startFollowUp() {
        followListen = true;
        startVoice();
    }

    function requestSpeech() {
        var clip = clipSpoken(speechText, speechLimit);
        if (clip.length() == 0) {
            view.speaking = false;
            view.setStatus("Ready", 0);
            return;
        }
        busy = true;
        view.setStatus("Speaking", 1);
        var responseType = Communications.HTTP_RESPONSE_CONTENT_TYPE_OCTET_STREAM;
        var accept = "application/octet-stream";
        if (speechJson) {
            responseType = Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON;
            accept = "application/json";
        }
        try {
            var options = {
                :method => Communications.HTTP_REQUEST_METHOD_POST,
                :headers => {
                    "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON,
                    "Authorization" => "Bearer " + apiKey(),
                    "Accept" => accept
                },
                :body => speechBody(clip),
                :responseType => responseType,
                :context => speechId
            };
            Communications.makeWebRequest(GrokSession.TTS_URL, null, options, method(:onSpeech));
        } catch (ex) {
            busy = false;
            followListen = false;
            view.speaking = false;
            System.println(ex);
            view.setStatus("Ready", 0);
        }
    }

    function speechBody(clip) {
        var json = "{\"text\":\"" + JsonUtil.escape(clip) + "\"";
        json += ",\"language\":\"" + JsonUtil.escape(language()) + "\"";
        json += ",\"voice_id\":\"eve\"";
        json += ",\"text_normalization\":true";
        if (speechJson) {
            json += ",\"with_timestamps\":true";
        }
        json += ",\"output_format\":{\"codec\":\"wav\",\"sample_rate\":8000}}";
        return json;
    }

    function onSpeech(code, data, context) {
        if (context != speechId) {
            return;
        }
        busy = false;
        if (code == Communications.NETWORK_RESPONSE_TOO_LARGE || code == Communications.NETWORK_RESPONSE_OUT_OF_MEMORY || code == Communications.BLE_REQUEST_TOO_LARGE) {
            if (speechLimit > 40) {
                speechLimit = 40;
                requestSpeech();
                return;
            }
            endSpeech("Too long to speak. The text is on screen.", 0);
            return;
        }
        if (!speechJson && (code == Communications.INVALID_HTTP_BODY_IN_NETWORK_RESPONSE || code == Communications.INVALID_HTTP_HEADER_FIELDS_IN_NETWORK_RESPONSE)) {
            speechJson = true;
            requestSpeech();
            return;
        }
        if (code < 200 || code >= 300) {
            endSpeech("Voice didn't play. The text is on screen.", 3);
            return;
        }
        var bytes = null;
        if (data instanceof ByteArray) {
            bytes = data;
        } else if (data instanceof Dictionary && data.hasKey("audio") && data["audio"] instanceof String) {
            bytes = decodeBase64(data["audio"]);
        }
        if (!(bytes instanceof ByteArray) || bytes.size() < 44) {
            endSpeech("Voice didn't play. The text is on screen.", 3);
            return;
        }
        playWav(bytes);
    }

    function endSpeech(message, tone) {
        followListen = false;
        view.speaking = false;
        speechAudio = null;
        view.setStatus(message, tone);
    }

    function playWav(wav) {
        var rate = wav.decodeNumber(Lang.NUMBER_FORMAT_UINT32, {:offset => 24, :endianness => Lang.ENDIAN_LITTLE});
        var channels = wav.decodeNumber(Lang.NUMBER_FORMAT_UINT16, {:offset => 22, :endianness => Lang.ENDIAN_LITTLE});
        var bits = wav.decodeNumber(Lang.NUMBER_FORMAT_UINT16, {:offset => 34, :endianness => Lang.ENDIAN_LITTLE});
        var frequency = speechFrequency(rate);
        if (frequency == null || bits != 16) {
            endSpeech("Voice format isn't supported. The text is on screen.", 3);
            return;
        }
        var channelMode = Audio.CHANNEL_MONO;
        if (channels == 2) {
            channelMode = Audio.CHANNEL_STEREO;
        }
        try {
            if (!speechHooked) {
                Audio.Output.registerStateChangeHandler(method(:onPlaybackState));
                speechHooked = true;
            }
            var builder = new Audio.Output.DynamicAudioSourceBuilder({
                :format => {
                    :containerFormat => Audio.CONTAINER_WAV,
                    :codec => Audio.CODEC_LPCM,
                    :frequency => frequency,
                    :channels => channelMode
                }
            });
            builder.append(wav);
            speechAudio = builder.complete();
            speechHeard = false;
            Audio.Output.setVolume(100);
            Audio.Output.play(speechAudio, 0);
            view.speaking = true;
            view.setStatus("Speaking", 1);
        } catch (ex) {
            System.println(ex);
            endSpeech("Voice didn't play. The text is on screen.", 3);
        }
    }

    function onPlaybackState(state) {
        if (!view.speaking) {
            return;
        }
        if (state == Audio.Output.PLAYBACK_PLAYING) {
            speechHeard = true;
            return;
        }
        if (!speechHeard) {
            return;
        }
        if (state == Audio.Output.PLAYBACK_ERROR) {
            speechHeard = false;
            endSpeech("Voice didn't play. The text is on screen.", 3);
            return;
        }
        if (state == Audio.Output.PLAYBACK_STOPPED) {
            speechHeard = false;
            speechAudio = null;
            view.speaking = false;
            if (followListen) {
                startFollowUp();
                return;
            }
            view.setStatus("Ready", 0);
        }
    }

    function speechFrequency(rate) {
        if (rate == 8000) {
            return Audio.FREQ_8_KHZ;
        }
        if (rate == 11025) {
            return Audio.FREQ_11_025_KHZ;
        }
        if (rate == 12000) {
            return Audio.FREQ_12_KHZ;
        }
        if (rate == 16000) {
            return Audio.FREQ_16_KHZ;
        }
        if (rate == 22050) {
            return Audio.FREQ_22_05_KHZ;
        }
        if (rate == 24000) {
            return Audio.FREQ_24_KHZ;
        }
        if (rate == 32000) {
            return Audio.FREQ_32_KHZ;
        }
        if (rate == 44100) {
            return Audio.FREQ_44_1_KHZ;
        }
        return null;
    }

    function clipSpoken(text, limit) {
        if (!(text instanceof String)) {
            return "";
        }
        var flat = "";
        var previousSpace = false;
        var count = text.length();
        for (var i = 0; i < count; i += 1) {
            var ch = text.substring(i, i + 1);
            if (JsonUtil.isSpace(ch)) {
                if (!previousSpace && flat.length() > 0) {
                    flat += " ";
                }
                previousSpace = true;
            } else {
                previousSpace = false;
                flat += ch;
            }
        }
        flat = JsonUtil.trim(flat);
        if (flat.length() <= limit) {
            return flat;
        }
        var slice = flat.substring(0, limit);
        var breakAt = -1;
        var index = slice.length() - 1;
        while (index > 20) {
            var mark = slice.substring(index, index + 1);
            if (mark.equals(".") || mark.equals("!") || mark.equals("?")) {
                breakAt = index + 1;
                break;
            }
            index -= 1;
        }
        if (breakAt < 0) {
            index = slice.length() - 1;
            while (index > 20) {
                if (slice.substring(index, index + 1).equals(" ")) {
                    breakAt = index;
                    break;
                }
                index -= 1;
            }
        }
        if (breakAt < 0) {
            breakAt = slice.length();
        }
        return JsonUtil.trim(slice.substring(0, breakAt));
    }

    function decodeBase64(text) {
        if (!(text instanceof String) || text.length() < 4 || text.length() % 4 != 0) {
            return null;
        }
        var groups = text.length() / 4;
        var outLen = groups * 3;
        if (text.substring(text.length() - 2, text.length()).equals("==")) {
            outLen -= 2;
        } else if (text.substring(text.length() - 1, text.length()).equals("=")) {
            outLen -= 1;
        }
        if (outLen <= 0) {
            return null;
        }
        var out = new [outLen]b;
        var at = 0;
        for (var group = 0; group < groups; group += 1) {
            var base = group * 4;
            var c0 = text.substring(base, base + 1);
            var c1 = text.substring(base + 1, base + 2);
            var c2 = text.substring(base + 2, base + 3);
            var c3 = text.substring(base + 3, base + 4);
            var v0 = b64Value(c0);
            var v1 = b64Value(c1);
            var v2 = 0;
            var v3 = 0;
            if (!c2.equals("=")) {
                v2 = b64Value(c2);
            }
            if (!c3.equals("=")) {
                v3 = b64Value(c3);
            }
            if (v0 < 0 || v1 < 0 || v2 < 0 || v3 < 0) {
                return null;
            }
            var packed = (v0 * 262144) + (v1 * 4096) + (v2 * 64) + v3;
            if (at < outLen) {
                out[at] = packed / 65536;
                at += 1;
            }
            if (at < outLen) {
                out[at] = (packed / 256) % 256;
                at += 1;
            }
            if (at < outLen) {
                out[at] = packed % 256;
                at += 1;
            }
        }
        return out;
    }

    function b64Value(ch) {
        if (ch.equals("=")) {
            return 0;
        }
        var at = GrokSession.B64.find(ch);
        if (at == null) {
            return -1;
        }
        return at;
    }

}
