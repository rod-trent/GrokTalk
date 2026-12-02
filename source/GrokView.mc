import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

class GrokView extends WatchUi.View {

    var session;
    var status;
    var tone;
    var answer;
    var promptText;
    var listening;
    var scroll;
    var lines;
    var lineSource;
    var lineWidth;
    var pendingAction;
    var actionTimer;
    var restored;
    var pickerOpen;
    var speaking;
    var hearLevel;
    var hearPhase;
    var hearTimer;

    function initialize() {
        View.initialize();
        speaking = false;
        hearLevel = 0;
        hearPhase = 0;
        hearTimer = null;
        session = new GrokSession(self);
        status = "Ready";
        tone = 0;
        if (session.hasKey()) {
            status = "Key ready";
            answer = "Key ready.\n\nPress START to ask.\nReplies play on the speaker.";
        } else {
            answer = "Connect IQ has no settings for a sideloaded app.\n\nPut the key in api_key.txt on the PC and reinstall.";
        }
        promptText = "";
        listening = false;
        scroll = 0;
        lines = [];
        lineSource = null;
        lineWidth = 0;
        pendingAction = null;
        actionTimer = null;
        restored = false;
        pickerOpen = false;
    }

    function onShow() {
        if (!restored) {
            restored = true;
            if (!session.restoreLast() && !session.hasKey()) {
                showAnswer("Connect IQ has no settings for a sideloaded app.\n\nPut the key in api_key.txt on the PC and reinstall.");
            }
        }
        if (pendingAction != null && actionTimer == null) {
            actionTimer = new Timer.Timer();
            actionTimer.start(method(:runPending), 100, false);
        }
        WatchUi.requestUpdate();
    }

    function runPending() {
        var action = pendingAction;
        pendingAction = null;
        actionTimer = null;
        if (action == null) {
            return;
        }
        if (action == :type) {
            openPromptPicker();
        } else if (action == :speak) {
            session.startVoice();
        } else if (action == :key) {
            openKeyPicker();
        } else if (action == :model) {
            openModelPicker();
        } else if (action == :recovery) {
            session.askToday("How recovered am I right now, and what should I do next?");
        } else if (action == :last) {
            session.askToday("Summarize my most recent activity and what it says about my training.");
        } else if (action == :eat) {
            session.askToday("What should I eat after my latest workout?");
        } else if (action == :effort) {
            session.askToday("Explain my pace and effort today in plain language.");
        } else if (action == :today) {
            openTodayPicker();
        }
    }

    function openPromptPicker() {
        if (pickerOpen) {
            return;
        }
        pickerOpen = true;
        var seed = promptText;
        if (seed == null) {
            seed = "";
        }
        if (seed.length() > 80) {
            seed = seed.substring(0, 80);
        }
        WatchUi.pushView(
            new WatchUi.TextPicker(seed),
            new GrokTextDelegate(self, 0),
            WatchUi.SLIDE_IMMEDIATE
        );
    }

    function openTodayPicker() {
        if (pickerOpen) {
            return;
        }
        pickerOpen = true;
        WatchUi.pushView(
            new WatchUi.TextPicker(""),
            new GrokTextDelegate(self, 3),
            WatchUi.SLIDE_IMMEDIATE
        );
    }

    function openKeyPicker() {
        if (pickerOpen) {
            return;
        }
        pickerOpen = true;
        setStatus("Enter API key", 0);
        WatchUi.pushView(
            new WatchUi.TextPicker(""),
            new GrokTextDelegate(self, 1),
            WatchUi.SLIDE_IMMEDIATE
        );
    }

    function openModelPicker() {
        if (pickerOpen) {
            return;
        }
        pickerOpen = true;
        WatchUi.pushView(
            new WatchUi.TextPicker(session.model()),
            new GrokTextDelegate(self, 2),
            WatchUi.SLIDE_IMMEDIATE
        );
    }

    function onPhoneSettings() {
        if (session.hasKey()) {
            setStatus("Key ready", 0);
            showAnswer("Key ready.\n\nPress START to ask.\nReplies play on the speaker.");
            return;
        }
        WatchUi.requestUpdate();
    }

    function onPickerCancel() {
        pickerOpen = false;
    }

    function onText(mode, text, changed) {
        pickerOpen = false;
        if (mode == 1) {
            session.saveApiKey(text);
            WatchUi.requestUpdate();
            return;
        }
        if (mode == 2) {
            session.saveModel(text);
            WatchUi.requestUpdate();
            return;
        }
        if (mode == 3) {
            if (text instanceof String && text.length() > 0) {
                session.askToday(text);
            }
            return;
        }
        if (changed || (text instanceof String && text.length() > 0)) {
            session.ask(text);
        }
    }

    function openMenu() {
        var menu = new WatchUi.Menu2({:title => "GrokTalk"});
        menu.addItem(new WatchUi.MenuItem("Type", "Keyboard", :type, null));
        menu.addItem(new WatchUi.MenuItem("Speak", "Microphone", :speak, null));
        menu.addItem(new WatchUi.MenuItem("Recovery", "Uses today's stats", :recovery, null));
        menu.addItem(new WatchUi.MenuItem("Last activity", "Uses today's stats", :last, null));
        menu.addItem(new WatchUi.MenuItem("Eat", "After the workout", :eat, null));
        menu.addItem(new WatchUi.MenuItem("Today's effort", "Pace and load", :effort, null));
        menu.addItem(new WatchUi.MenuItem("Ask about today", "Your question plus stats", :today, null));
        menu.addItem(new WatchUi.MenuItem("New chat", "Clear history", :clear, null));
        menu.addItem(new WatchUi.MenuItem("API key", session.keyHint(), :key, null));
        menu.addItem(new WatchUi.MenuItem("Model", session.model(), :model, null));
        WatchUi.pushView(menu, new GrokMenuDelegate(self), WatchUi.SLIDE_IMMEDIATE);
    }

    function noteAudio(level) {
        hearLevel = level;
        if (!listening) {
            return;
        }
        if (level >= 2) {
            setStatus("Hearing you", 2);
        } else {
            setStatus("Listening", 2);
        }
    }

    function startHearPulse() {
        hearLevel = 1;
        hearPhase = 0;
        if (hearTimer == null) {
            hearTimer = new Timer.Timer();
            hearTimer.start(method(:onHearPulse), 300, true);
        }
        noteAudio(1);
    }

    function onHearPulse() {
        if (!listening) {
            stopHearPulse();
            return;
        }
        hearPhase += 1;
        if (hearPhase > 2) {
            hearPhase = 0;
        }
        WatchUi.requestUpdate();
    }

    function stopHearPulse() {
        if (hearTimer != null) {
            hearTimer.stop();
            hearTimer = null;
        }
        hearLevel = 0;
        hearPhase = 0;
    }

    function setStatus(text, nextTone) {
        status = text;
        tone = nextTone;
        WatchUi.requestUpdate();
    }

    function showAnswer(text) {
        if (!(text instanceof String)) {
            text = "";
        }
        answer = text;
        scroll = 0;
        lines = [];
        lineSource = null;
        WatchUi.requestUpdate();
    }

    function showError(text) {
        setStatus("Error", 3);
        showAnswer(text);
    }

    function scrollBy(delta) {
        scroll += delta;
        if (scroll < 0) {
            scroll = 0;
        }
        WatchUi.requestUpdate();
    }

    function onUpdate(dc) {
        var width = dc.getWidth();
        var height = dc.getHeight();
        var device = System.getDeviceSettings();
        var round = device.screenShape == System.SCREEN_SHAPE_ROUND || device.screenShape == System.SCREEN_SHAPE_SEMI_ROUND;
        var font = Graphics.FONT_TINY;
        var lineH = dc.getFontHeight(font);
        // Square inscribed in the circle. Text in this box stays on the glass.
        var box = width - 16;
        if (round) {
            box = (width * 68) / 100;
            if (height < width) {
                box = (height * 68) / 100;
            }
        }
        var left = (width - box) / 2;
        var top = round ? (height - box) / 2 : 6;
        var textWidth = box;
        if (textWidth < 40) {
            textWidth = 40;
        }

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(width / 2, top, font, "GrokTalk", Graphics.TEXT_JUSTIFY_CENTER);

        var statusColor = Graphics.COLOR_LT_GRAY;
        if (tone == 1) {
            statusColor = Graphics.COLOR_BLUE;
        } else if (tone == 2) {
            statusColor = Graphics.COLOR_YELLOW;
        } else if (tone == 3) {
            statusColor = Graphics.COLOR_RED;
        }
        dc.setColor(statusColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(width / 2, top + lineH, font, fitLine(dc, status, font, textWidth), Graphics.TEXT_JUSTIFY_CENTER);

        var contentTop = top + (lineH * 2) + 8;
        var contentBottom = (round ? top + box : height - 4) - lineH;
        var dirty = lineWidth != textWidth;
        if (!(lineSource instanceof String) || !lineSource.equals(answer)) {
            dirty = true;
        }
        if (dirty) {
            lines = wrapText(dc, answer, font, textWidth);
            lineSource = answer;
            lineWidth = textWidth;
        }

        var showPrompt = promptText != null && promptText.length() > 0;
        var textTop = contentTop;
        if (showPrompt) {
            textTop += lineH;
        }
        var visible = (contentBottom - textTop) / lineH;
        if (visible < 1) {
            visible = 1;
        }
        var maxScroll = lines.size() - visible;
        if (maxScroll < 0) {
            maxScroll = 0;
        }
        if (scroll > maxScroll) {
            scroll = maxScroll;
        }

        var y = contentTop;
        if (showPrompt) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(left, y, font, fitLine(dc, "You: " + promptText, font, textWidth), Graphics.TEXT_JUSTIFY_LEFT);
            y += lineH;
        }

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        var index = scroll;
        while (index < lines.size() && (y + lineH) <= contentBottom) {
            dc.drawText(left, y, font, lines[index], Graphics.TEXT_JUSTIFY_LEFT);
            y += lineH;
            index += 1;
        }

        if (listening) {
            var barH = lineH * 2;
            if (barH < 28) {
                barH = 28;
            }
            var barY = y + 8;
            if (barY + barH > contentBottom) {
                barY = contentTop;
            }
            drawLevel(dc, width / 2, barY, barH, hearLevel, hearPhase);
        }

        var hint = round ? "START type   Hold UP" : "START type   MENU";
        if (!session.hasKey()) {
            hint = "Then sync this watch";
        } else if (listening) {
            hint = "START send   BACK cancel";
        } else if (speaking) {
            hint = "BACK stops the voice";
        } else if (index < lines.size()) {
            hint = round ? "UP or DOWN for more" : "UP/DOWN more   MENU";
        }
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(width / 2, contentBottom, font, fitLine(dc, hint, font, textWidth), Graphics.TEXT_JUSTIFY_CENTER);
    }

    function drawLevel(dc, cx, y, height, level, phase) {
        var count = 5;
        var gap = 8;
        var barW = 12;
        var total = (count * barW) + ((count - 1) * gap);
        var x = cx - (total / 2);
        if (level < 1) {
            level = 1;
        }
        for (var i = 0; i < count; i += 1) {
            var active = i < level;
            var h = 6;
            if (active) {
                h = height * (i + 2) / (count + 1);
            }
            if (level < 2 && i == phase) {
                h = height / 3;
                active = true;
            }
            if (h < 4) {
                h = 4;
            }
            var color = Graphics.COLOR_DK_GRAY;
            if (active) {
                color = level >= 2 ? Graphics.COLOR_GREEN : Graphics.COLOR_BLUE;
            }
            dc.setColor(color, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(x, y + height - h, barW, h);
            x += barW + gap;
        }
    }

    function fitLine(dc, text, font, maxWidth) {
        if (dc.getTextWidthInPixels(text, font) <= maxWidth) {
            return text;
        }
        var clipped = text;
        while (clipped.length() > 1 && dc.getTextWidthInPixels(clipped + "...", font) > maxWidth) {
            clipped = clipped.substring(0, clipped.length() - 1);
        }
        return clipped + "...";
    }

    function wrapText(dc, text, font, maxWidth) {
        var wrapped = [];
        if (!(text instanceof String) || text.length() == 0) {
            wrapped.add("");
            return wrapped;
        }
        var paragraph = "";
        var count = text.length();
        for (var i = 0; i <= count; i += 1) {
            var atEnd = i == count;
            var ch = atEnd ? "\n" : text.substring(i, i + 1);
            if (ch.equals("\r")) {
                continue;
            }
            if (!ch.equals("\n")) {
                paragraph += ch;
                continue;
            }
            if (!(atEnd && paragraph.length() == 0)) {
                wrapParagraph(dc, paragraph, font, maxWidth, wrapped);
            }
            paragraph = "";
        }
        if (wrapped.size() == 0) {
            wrapped.add("");
        }
        return wrapped;
    }

    function wrapParagraph(dc, paragraph, font, maxWidth, wrapped) {
        if (paragraph.length() == 0) {
            wrapped.add("");
            return;
        }
        var line = "";
        var word = "";
        var count = paragraph.length();
        for (var i = 0; i <= count; i += 1) {
            var atEnd = i == count;
            var ch = atEnd ? " " : paragraph.substring(i, i + 1);
            if (!ch.equals(" ")) {
                word += ch;
                continue;
            }
            if (word.length() == 0) {
                continue;
            }
            if (dc.getTextWidthInPixels(word, font) > maxWidth) {
                if (line.length() > 0) {
                    wrapped.add(line);
                    line = "";
                }
                addHardBreak(dc, word, font, maxWidth, wrapped);
                word = "";
                continue;
            }
            var trial = line.length() == 0 ? word : line + " " + word;
            if (dc.getTextWidthInPixels(trial, font) > maxWidth && line.length() > 0) {
                wrapped.add(line);
                line = word;
            } else {
                line = trial;
            }
            word = "";
        }
        if (line.length() > 0) {
            wrapped.add(line);
        }
    }

    function addHardBreak(dc, word, font, maxWidth, wrapped) {
        var chunk = "";
        var count = word.length();
        for (var i = 0; i < count; i += 1) {
            var next = chunk + word.substring(i, i + 1);
            if (chunk.length() > 0 && dc.getTextWidthInPixels(next, font) > maxWidth) {
                wrapped.add(chunk);
                chunk = word.substring(i, i + 1);
            } else {
                chunk = next;
            }
        }
        if (chunk.length() > 0) {
            wrapped.add(chunk);
        }
    }

}
