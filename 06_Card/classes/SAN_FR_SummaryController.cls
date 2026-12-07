/**
 * Full Read Alliance Summary, version 4: server side of the summary card sanFrSummaryCard (in the agent chat).
 * poll(): reading progress; when every document is read, starts (or resumes) the writing of the summary by code and
 * returns its progress; when it is written, returns the summary (HTML for the card, Markdown for copy).
 * While the card is on screen the user's request is marked as watched (the pop-up stays quiet); once the summary is
 * shown, the request is closed (SEEN). Only the current user's requests and builds; the Contract File in USER_MODE.
 */
public without sharing class SAN_FR_SummaryController {

    public class View {
        @AuraEnabled public SAN_FR_SummaryCard card;
        @AuraEnabled public String html;
        @AuraEnabled public String markdown;
    }

    @AuraEnabled
    public static View poll(String contractFileId) {
        SAN_FR_ReadingCard progress = SAN_FR_ReadyController.getProgress(contractFileId);   // checks the id and the user's access
        View v = new View();
        if (progress.state != SAN_FR_ReadingCard.READY) {
            v.card = SAN_FR_SummaryCard.reading(progress);
            watch(progress.contractFileId);
            return v;
        }
        Contract__c cf = [SELECT Id, Name, Alliance_Name__c FROM Contract__c WHERE Id = :progress.contractFileId WITH USER_MODE LIMIT 1];
        SAN_FR_SummaryService.View sv = SAN_FR_SummaryService.view(cf, progress.documentsTotal, true, true);
        v.card = sv.card;
        v.html = sv.html;
        v.markdown = sv.markdown;
        if (sv.card.state == SAN_FR_SummaryCard.READY) { SAN_FR_Notifier.markSeen(cf.Id); }
        else { watch(cf.Id); }
        return v;
    }

    /** The card is on screen: the pop-up leaves the user's open request to it (see SAN_FR_WaitController.watchedInChat). */
    private static void watch(String contractFileId) {
        List<String> open = new List<String>{ SAN_FR_Notifier.WAITING, SAN_FR_Notifier.NOTIFIED };
        List<SAN_FR_Read_Request__c> rows = [SELECT Id FROM SAN_FR_Read_Request__c
            WHERE Contract_File_Id__c = :contractFileId AND Requested_By__c = :UserInfo.getUserId() AND Status__c IN :open];
        for (SAN_FR_Read_Request__c r : rows) { r.Chat_Watch_At__c = Datetime.now(); }
        if (!rows.isEmpty()) { update rows; }
    }
}
