/**
 * Full Read Alliance Summary, version 3 ("wait in the chat"): server side of the waiting card sanFrWaitCard
 * (custom Lightning type c__sanFrWaitCard, shown in the agent chat while the documents are read).
 * - While the reading runs, each poll marks the user's request as watched in the chat (Chat_Watch_At__c):
 *   the utility-bar pop-up then stays quiet, because the card itself will ask the agent.
 * - When every document is read, the first poll claims the request (Auto_Asked_At__c, row locked): only that card
 *   sends "Alliance summary for <code>" to the agent for the user. Any other card, or the same card shown again
 *   from the chat history, sees that the request was already sent.
 * Works only on the current user's own requests and on a Contract File the user can open (getProgress, USER_MODE).
 */
public without sharing class SAN_FR_WaitController {

    /** API name of the agent the card sends the request to (the Full Read test agent). Same name in every org. */
    public static final String AGENT_API_NAME = 'SAN_AllianceSummaryFR';
    /** While the card was on screen less than this ago, the pop-up does not open (the card handles it). */
    public static final Integer WATCH_SECONDS = 90;

    public class WaitState {
        @AuraEnabled public SAN_FR_ReadingCard card;
        /** True once: this poll claimed the request; the card sends the request to the agent now. */
        @AuraEnabled public Boolean askNow = false;
        /** The request was already sent for this reading (by this card or another one). */
        @AuraEnabled public Boolean asked = false;
        /** The agent has given the summary (the digest action returned COMPLETE and closed the request). */
        @AuraEnabled public Boolean answered = false;
        /** Id of the agent (BotDefinition) for lightning/accApi execute. */
        @AuraEnabled public String agentId;
    }

    @AuraEnabled
    public static WaitState poll(String contractFileId) {
        WaitState w = new WaitState();
        w.card = SAN_FR_ReadyController.getProgress(contractFileId);   // checks the id and the user's access
        w.agentId = agentId();
        Id me = UserInfo.getUserId();
        SAN_FR_Read_Request__c r;   // the user's latest request for this Contract File (rows locked: one card claims it)
        for (SAN_FR_Read_Request__c x : [
            SELECT Id, Status__c, Auto_Asked_At__c, Chat_Watch_At__c, CreatedDate FROM SAN_FR_Read_Request__c
            WHERE Contract_File_Id__c = :w.card.contractFileId AND Requested_By__c = :me LIMIT 200 FOR UPDATE]) {
            if (r == null || x.CreatedDate > r.CreatedDate || (x.CreatedDate == r.CreatedDate && x.Id > r.Id)) { r = x; }
        }
        if (r == null) { return w; }
        w.asked = r.Auto_Asked_At__c != null;
        w.answered = r.Status__c == SAN_FR_Notifier.SEEN;
        if (w.card.state != SAN_FR_ReadingCard.READY) {
            if (r.Status__c == SAN_FR_Notifier.WAITING) {
                r.Chat_Watch_At__c = Datetime.now();
                update r;
            }
            return w;
        }
        Boolean open = r.Status__c == SAN_FR_Notifier.WAITING || r.Status__c == SAN_FR_Notifier.NOTIFIED;
        if (open && r.Auto_Asked_At__c == null) {
            r.Auto_Asked_At__c = Datetime.now();
            update r;
            w.askNow = true;
            w.asked = true;
        }
        return w;
    }

    /** True when the waiting card was on screen recently: the pop-up leaves this request to the card. */
    public static Boolean watchedInChat(SAN_FR_Read_Request__c r) {
        return r.Chat_Watch_At__c != null && r.Chat_Watch_At__c > Datetime.now().addSeconds(-WATCH_SECONDS);
    }

    @TestVisible private static String agentIdOverride;

    /** Also used by version 5 (SAN_FR_ReadyController.getInbox). */
    public static String agentId() {
        if (agentIdOverride != null) { return agentIdOverride; }
        List<BotDefinition> bots = [SELECT Id FROM BotDefinition WHERE DeveloperName = :AGENT_API_NAME LIMIT 1];
        return bots.isEmpty() ? null : String.valueOf(bots[0].Id);
    }
}
