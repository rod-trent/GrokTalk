import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.System;

class GrokService extends System.ServiceDelegate {

    function initialize() {
        ServiceDelegate.initialize();
    }

    function onActivityCompleted(activity) {
        var key = GrokKeys.current();
        if (key.length() <= 10) {
            Application.Storage.setValue("lastAnswer", "Add an API key for workout debriefs.");
            GrokFace.publish("Add an API key");
            return;
        }
        var sport = "workout";
        if (activity instanceof Dictionary && activity[:sport] != null) {
            sport = GrokToday.sportName(activity[:sport]);
        }
        var prompt = "The user just finished a " + sport + ". " + GrokToday.line();
        prompt += " Give a two-sentence watch debrief.";
        var body = "{\"model\":\"" + JsonUtil.escape(GrokKeys.modelName()) + "\"";
        body += ",\"max_tokens\":80";
        body += ",\"messages\":[{\"role\":\"system\",\"content\":\"Be brief and plain.\"}";
        body += ",{\"role\":\"user\",\"content\":\"" + JsonUtil.escape(JsonUtil.clip(prompt, 500)) + "\"}]}";
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => {
                "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON,
                "Authorization" => "Bearer " + key
            },
            :body => body,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };
        try {
            Communications.makeWebRequest("https://api.x.ai/v1/chat/completions", null, options, method(:onDebrief));
        } catch (ex) {
            Application.Storage.setValue("lastAnswer", "Workout saved. Debrief needs the phone or Wi-Fi.");
            GrokFace.publish("Debrief pending");
        }
    }

    function onDebrief(code, data) {
        if (code < 200 || code >= 300 || !(data instanceof Dictionary)) {
            Application.Storage.setValue("lastAnswer", "Workout saved. The debrief did not come back.");
            GrokFace.publish("Debrief failed");
            return;
        }
        var reply = null;
        if (data.hasKey("choices") && data["choices"] instanceof Array && data["choices"].size() > 0) {
            var choice = data["choices"][0];
            if (choice instanceof Dictionary && choice.hasKey("message")) {
                var message = choice["message"];
                if (message instanceof Dictionary && message["content"] instanceof String) {
                    reply = JsonUtil.trim(message["content"]);
                }
            }
        }
        if (reply == null || reply.length() == 0) {
            reply = "Workout saved.";
        }
        Application.Storage.setValue("lastAnswer", JsonUtil.clip(reply, 500));
        GrokFace.publish(reply);
    }

}
