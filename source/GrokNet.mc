import Toybox.Application;
import Toybox.Audio;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;

// Chat Completions is used on purpose. The Responses API JSON is large
// enough to exceed the watch-to-phone size limit on a short answer.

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
    const STT_URL = "https://api.x.ai/v1/stt";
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

    function initialize(owner) {
        view = owner;
        busy = false;
        requestId = 0;
        pendingUser = "";
        listening = false;
        sendWhenComplete = false;
        audio = null;
        captureReady = false;
        listenTimer = null;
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
        var stored = Application.Storage.getValue("apiKey");
        if (stored instanceof String && JsonUtil.trim(stored).length() > 0) {
            return JsonUtil.trim(stored);
        }
        var prop = Application.Properties.getValue("apiKey");
        if (prop instanceof String) {
            return JsonUtil.trim(prop);
        }
        return "";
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
        prompt += " Reply in under 320 characters of plain text for a watch screen. No markdown.";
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
        Application.Storage.deleteValue("history");
        Application.Storage.deleteValue("lastAnswer");
        Application.Storage.deleteValue("lastPrompt");
        view.promptText = "";
        view.setStatus("Ready", 0);
        view.showAnswer("New chat.\n\nSTART types a prompt.\nMENU speaks or sets the key.");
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
        if (listening) {
            cancelVoice();
        }
        if (!hasKey()) {
            view.showError("Add your Grok API key.\n\nMENU > API key, or Garmin Connect > device > Connect IQ > GrokTalk.");
            return;
        }
        if (busy) {
            view.setStatus("Still working", 1);
            return;
        }
        prompt = JsonUtil.clip(prompt, 300);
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
        view.setStatus("Ready", 0);
        view.showAnswer(reply);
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
            sendWhenComplete = false;
            listening = true;
            view.listening = true;
            view.promptText = "";
            view.setStatus("Listening", 2);
            view.showAnswer("Speak now.\n\nSTART sends.\nBACK cancels.");
            Audio.Capture.start();
            listenTimer = new Timer.Timer();
            listenTimer.start(method(:onListenTimeout), 8000, false);
        } catch (ex) {
            listening = false;
            view.listening = false;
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
        finishVoice();
    }

    // Stop on a timer so onData never calls stop() on the capture that invoked it.
    function finishVoice() {
        if (!listening) {
            return;
        }
        listening = false;
        view.listening = false;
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
        listening = false;
        view.listening = false;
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
        var kb = audio.size() / 1024;
        view.setStatus("Listening " + kb + "KB", 2);
        if (audio.size() >= GrokSession.AUDIO_CAP) {
            finishVoice();
        }
    }

    function onError(error) {
        listening = false;
        view.listening = false;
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

}
