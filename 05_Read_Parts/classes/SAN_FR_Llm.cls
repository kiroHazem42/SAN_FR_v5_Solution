/**
 * Full Read Alliance Summary: the only code that calls an AI model (Einstein Models API, through the Einstein Trust Layer).
 * Tests replace the client (callouts cannot run in tests).
 */
public inherited sharing class SAN_FR_Llm {

    public interface Client { String generate(String model, String prompt); }
    @TestVisible private static Client client = new ModelsApiClient();

    public static String generate(String model, String prompt) { return client.generate(model, prompt); }

    @TestVisible
    private class ModelsApiClient implements Client {
        public String generate(String model, String prompt) {
            return textOf(new aiplatform.ModelsAPI().createGenerations(request(model, prompt)));
        }
    }

    @TestVisible
    private static aiplatform.ModelsAPI.createGenerations_Request request(String model, String prompt) {
        aiplatform.ModelsAPI.createGenerations_Request req = new aiplatform.ModelsAPI.createGenerations_Request();
        req.modelName = model;
        aiplatform.ModelsAPI_GenerationRequest body = new aiplatform.ModelsAPI_GenerationRequest();
        body.prompt = prompt;
        req.body = body;
        return req;
    }

    @TestVisible
    private static String textOf(aiplatform.ModelsAPI.createGenerations_Response resp) {
        Boolean empty = resp == null || resp.Code200 == null || resp.Code200.generation == null
            || String.isBlank(resp.Code200.generation.generatedText);
        if (empty) { throw new LlmException('The model returned no text'); }
        return resp.Code200.generation.generatedText;
    }

    public class LlmException extends Exception {}
}
