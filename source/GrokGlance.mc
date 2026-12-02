import Toybox.Application;
import Toybox.Complications;
import Toybox.Graphics;
import Toybox.WatchUi;

(:glance)
class GrokGlance extends WatchUi.GlanceView {

    function initialize() {
        GlanceView.initialize();
    }

    function onUpdate(dc) {
        var text = Application.Storage.getValue("lastAnswer");
        if (!(text instanceof String) || JsonUtil.trim(text).length() == 0) {
            text = "Ask Grok";
        } else {
            text = JsonUtil.trim(text);
        }
        var font = Graphics.FONT_XTINY;
        if (Graphics has :FONT_GLANCE) {
            font = Graphics.FONT_GLANCE;
        }
        var width = dc.getWidth();
        var lineH = dc.getFontHeight(font);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        dc.drawText(0, 0, font, "GrokTalk", Graphics.TEXT_JUSTIFY_LEFT);
        dc.drawText(0, lineH, font, GrokGlance.fit(dc, text, font, width), Graphics.TEXT_JUSTIFY_LEFT);
    }

    static function fit(dc, text, font, maxWidth) {
        if (dc.getTextWidthInPixels(text, font) <= maxWidth) {
            return text;
        }
        var clipped = text;
        while (clipped.length() > 1 && dc.getTextWidthInPixels(clipped + "...", font) > maxWidth) {
            clipped = clipped.substring(0, clipped.length() - 1);
        }
        return clipped + "...";
    }

}

(:background)
class GrokFace {

    static function publish(text) {
        if (!(Toybox has :Complications)) {
            return;
        }
        if (!(text instanceof String)) {
            text = "Ask Grok";
        }
        text = JsonUtil.trim(text);
        if (text.length() == 0) {
            text = "Ask Grok";
        }
        if (text.length() > 22) {
            text = text.substring(0, 22);
        }
        try {
            Complications.updateComplication(0, {
                :shortLabel => "Grok",
                :value => text
            });
        } catch (ex) {
        }
    }

}
