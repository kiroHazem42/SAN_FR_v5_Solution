/**
 * Full Read Alliance Summary: server side of the two LWCs.
 * - sanFrReadyNotifier (utility bar, loaded in the background): getInbox() and markSeen() -> pop-up "your summary is ready".
 *   Version 5 (ask once): claimAutoAsk() -> the utility bar sends the request to the agent for the user, once, instead of the pop-up.
 * - sanFrReadingCard (in the agent chat): getProgress() -> live reading progress (also used by sanFrWaitCard, version 3).
 * Every method works only on the current user's own requests, or on a Contract File the user can open (USER_MODE).
 */
public without sharing class SAN_FR_ReadyController {

    public class ReadyItem {
        @AuraEnabled public String requestId;
        @AuraEnabled public String contractFileId;
        @AuraEnabled public String contractFileCode;
        @AuraEnabled public String allianceName;
        @AuraEnabled public Integer documentsTotal;
        @AuraEnabled public Integer documentsRead;
        @AuraEnabled public Datetime notifiedAt;
        @AuraEnabled public String askAgain;
        /** Version 5: the user asked once; the utility bar sends askAgain to the agent for the user instead of the pop-up. */
        @AuraEnabled public Boolean autoSummary = false;
    }

    public class Inbox {
        @AuraEnabled public List<ReadyItem> ready = new List<ReadyItem>();
        @AuraEnabled public Integer waiting = 0;
        @AuraEnabled public String userId;
        /** Version 5: Id of the Full Read agent (BotDefinition) for lightning/accApi; set only when a version 5 item is ready. */
        @AuraEnabled public String agentId;
    }

    /** Version 5: after the request was sent to the agent for the user, the pop-up waits this long for the summary card. */
    public static final Integer AUTO_ASK_SECONDS = 180;

    /** Summaries of the current user that are ready and not seen yet, and how many readings they still wait for. */
    @AuraEnabled
    public static Inbox getInbox() {
        Id me = UserInfo.getUserId();
        Inbox box = new Inbox();
        box.userId = me;
        List<String> states = new List<String>{ SAN_FR_Notifier.WAITING, SAN_FR_Notifier.NOTIFIED };
        Boolean agentLooked = false;
        for (SAN_FR_Read_Request__c r : [
            SELECT Id, Status__c, Contract_File_Id__c, Contract_File_Code__c, Alliance_Name__c, Documents_Total__c,
                   Documents_Read__c, Notified_At__c, Chat_Watch_At__c, Auto_Summary__c, Auto_Asked_At__c
            FROM SAN_FR_Read_Request__c
            WHERE Requested_By__c = :me AND Status__c IN :states
            ORDER BY Notified_At__c DESC NULLS LAST LIMIT 50
        ]) {
            if (r.Status__c == SAN_FR_Notifier.WAITING) { box.waiting++; continue; }
            // Version 3: the waiting card in the chat was on screen a moment ago and asks the agent itself.
            // Counted as waiting, so the pop-up checks again soon and still opens if the card could not ask.
            if (SAN_FR_WaitController.watchedInChat(r)) { box.waiting++; continue; }
            // Version 5: the request was sent to the agent a moment ago; the summary card it brings closes the request.
            if (r.Auto_Summary__c && autoAskedRecently(r)) { box.waiting++; continue; }
            ReadyItem i = new ReadyItem();
            // Version 5, not sent yet: the utility bar sends it (claimAutoAsk). Sent long ago without an answer: pop-up.
            i.autoSummary = r.Auto_Summary__c && r.Auto_Asked_At__c == null;
            if (i.autoSummary && !agentLooked) { box.agentId = SAN_FR_WaitController.agentId(); agentLooked = true; }
            i.requestId = r.Id;
            i.contractFileId = r.Contract_File_Id__c;
            i.contractFileCode = r.Contract_File_Code__c;
            i.allianceName = r.Alliance_Name__c;
            i.documentsTotal = r.Documents_Total__c == null ? null : r.Documents_Total__c.intValue();
            i.documentsRead = r.Documents_Read__c == null ? null : r.Documents_Read__c.intValue();
            i.notifiedAt = r.Notified_At__c;
            i.askAgain = 'Alliance summary for ' + r.Contract_File_Code__c;
            box.ready.add(i);
        }
        return box;
    }

    /** The user closed the pop-up: those requests are done (only their own). */
    @AuraEnabled
    public static void markSeen(List<String> requestIds) {
        if (requestIds == null || requestIds.isEmpty()) { return; }
        Id me = UserInfo.getUserId();
        List<SAN_FR_Read_Request__c> rows = [
            SELECT Id FROM SAN_FR_Read_Request__c WHERE Id IN :requestIds AND Requested_By__c = :me AND Status__c = :SAN_FR_Notifier.NOTIFIED];
        for (SAN_FR_Read_Request__c r : rows) { r.Status__c = SAN_FR_Notifier.SEEN; r.Seen_At__c = Datetime.now(); }
        if (!rows.isEmpty()) { update rows; }
    }

    /**
     * Version 5: the utility bar is about to send "Alliance summary for <code>" to the agent for the user. True only for
     * the first caller (row lock): with several browser tabs open, the request is sent once. Only the user's own,
     * version 5, NOTIFIED requests that were not sent yet.
     */
    @AuraEnabled
    public static Boolean claimAutoAsk(String requestId) {
        if (String.isBlank(requestId)) { return false; }
        Id me = UserInfo.getUserId();
        List<SAN_FR_Read_Request__c> rows = [
            SELECT Id, Auto_Asked_At__c FROM SAN_FR_Read_Request__c
            WHERE Id = :requestId AND Requested_By__c = :me AND Status__c = :SAN_FR_Notifier.NOTIFIED AND Auto_Summary__c = true
            LIMIT 1 FOR UPDATE];
        if (rows.isEmpty() || rows[0].Auto_Asked_At__c != null) { return false; }
        rows[0].Auto_Asked_At__c = Datetime.now();
        update rows;
        return true;
    }

    private static Boolean autoAskedRecently(SAN_FR_Read_Request__c r) {
        return r.Auto_Asked_At__c != null && r.Auto_Asked_At__c > Datetime.now().addSeconds(-AUTO_ASK_SECONDS);
    }

    /** Live progress of the reading of one Contract File the user can open (for the card in the agent chat). */
    @AuraEnabled
    public static SAN_FR_ReadingCard getProgress(String contractFileId) {
        Id cfId;
        try { cfId = Id.valueOf(contractFileId); } catch (Exception e) { throw new AuraHandledException('Unknown Contract File'); }
        List<Contract__c> cfs = [SELECT Id, Name, Alliance_Name__c FROM Contract__c WHERE Id = :cfId WITH USER_MODE LIMIT 1];
        if (cfs.isEmpty()) { throw new AuraHandledException('Unknown Contract File'); }
        String cf = String.valueOf(cfs[0].Id);
        String suffix = '%|p' + SAN_FR_ExtractJob.PROMPT_VERSION;
        Integer maxAttempts = SAN_FR_Settings.maxAttempts();
        Integer total = 0, done = 0;
        Set<String> versions = new Set<String>();
        for (AggregateResult ar : [
            SELECT Content_Version_Id__c v, Status__c s, MAX(Attempts__c) a, COUNT(Id) n FROM SAN_FR_Doc_Extract__c
            WHERE Contract_File_Id__c = :cf AND Part_Key__c LIKE :suffix AND Status__c != 'PENDING'
            GROUP BY Content_Version_Id__c, Status__c
        ]) {
            Integer n = (Integer) ar.get('n');
            String s = (String) ar.get('s');
            Decimal attempts = (Decimal) ar.get('a');
            total += n;
            versions.add((String) ar.get('v'));
            if (s == 'DONE' || (s == 'ERROR' && attempts != null && attempts >= maxAttempts)) { done += n; }
        }
        Decimal avgMs = (Decimal) [SELECT AVG(Read_Ms__c) m FROM SAN_FR_Doc_Extract__c
                                   WHERE Contract_File_Id__c = :cf AND Status__c = 'DONE'][0].get('m');
        Integer documentsTotal = versions.size();
        List<SAN_FR_Read_Request__c> req = [
            SELECT Documents_Total__c FROM SAN_FR_Read_Request__c
            WHERE Contract_File_Id__c = :cf AND Requested_By__c = :UserInfo.getUserId() ORDER BY CreatedDate DESC LIMIT 1];
        if (!req.isEmpty() && req[0].Documents_Total__c != null) { documentsTotal = req[0].Documents_Total__c.intValue(); }
        return SAN_FR_ReadingCard.build(cf, cfs[0].Name, cfs[0].Alliance_Name__c, documentsTotal, done, total, avgMs);
    }
}
