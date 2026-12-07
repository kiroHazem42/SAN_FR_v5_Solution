/**
 * Full Read Alliance Summary: tells the user when every document is read, so they can ask the agent again.
 * - register(): the digest action answered PREPARING -> one WAITING request per user and Contract File (SAN_FR_Read_Request__c).
 * - partFinished(): called by the reader after each finished part. When no part of the Contract File is still open, every
 *   WAITING request is answered: Salesforce notification (bell, desktop and mobile; type SAN_FR_Summary_Ready) and platform
 *   event SAN_FR_Summary_Ready__e (pop-up of the utility bar component sanFrReadyNotifier). The request becomes NOTIFIED and
 *   stays so until the user closes the pop-up or gets the summary (SEEN): a user who was away still gets the pop-up later.
 * - Version 5 (Auto_Summary__c): the notification says the summary appears in the agent chat by itself (no "ask again").
 * - Two chains that finish together are serialised by the row lock on the WAITING requests (FOR UPDATE): the second one
 *   sees the first one's work, so the user is told exactly once.
 */
public without sharing class SAN_FR_Notifier {

    public static final String WAITING = 'WAITING';
    public static final String NOTIFIED = 'NOTIFIED';
    public static final String SEEN = 'SEEN';
    public static final String NOTIFICATION_TYPE = 'SAN_FR_Summary_Ready';

    public static void register(Contract__c cf, Integer documentsTotal, Integer partsTotal) {
        register(cf, documentsTotal, partsTotal, false);
    }

    /**
     * Version 5 (autoSummary true): the user asked once for the whole Alliance Summary; it appears in the chat by itself
     * (summary card, or the utility bar sends the request for the user). An open request of an earlier version is flagged.
     */
    public static void register(Contract__c cf, Integer documentsTotal, Integer partsTotal, Boolean autoSummary) {
        Id me = UserInfo.getUserId();
        String cfId = String.valueOf(cf.Id);
        Boolean auto = autoSummary == true;
        List<SAN_FR_Read_Request__c> open = [
            SELECT Id, Auto_Summary__c FROM SAN_FR_Read_Request__c
            WHERE Contract_File_Id__c = :cfId AND Requested_By__c = :me AND Status__c = :WAITING LIMIT 1];
        if (!open.isEmpty()) {
            if (auto && !open[0].Auto_Summary__c) { open[0].Auto_Summary__c = true; update open; }
            return;
        }
        insert new SAN_FR_Read_Request__c(
            Contract_File_Id__c = cfId, Contract_File_Code__c = cf.Name,
            Alliance_Name__c = cf.Alliance_Name__c == null ? null : cf.Alliance_Name__c.left(255),
            Requested_By__c = me, OwnerId = me, Status__c = WAITING, Requested_At__c = Datetime.now(),
            Documents_Total__c = documentsTotal, Parts_Total__c = partsTotal, Auto_Summary__c = auto);
    }

    /** The user got the summary: their requests for this Contract File need no pop-up any more. */
    public static void markSeen(Id contractFileId) {
        Id me = UserInfo.getUserId();
        String cfId = String.valueOf(contractFileId);
        List<String> openStates = new List<String>{ WAITING, NOTIFIED };
        List<SAN_FR_Read_Request__c> rows = [
            SELECT Id FROM SAN_FR_Read_Request__c
            WHERE Contract_File_Id__c = :cfId AND Requested_By__c = :me AND Status__c IN :openStates];
        for (SAN_FR_Read_Request__c r : rows) { r.Status__c = SEEN; r.Seen_At__c = Datetime.now(); }
        if (!rows.isEmpty()) { update rows; }
    }

    public static void partFinished(Id contractFileId) {
        if (contractFileId == null) { return; }
        String cfId = String.valueOf(contractFileId);
        List<SAN_FR_Read_Request__c> waiting = [
            SELECT Id, Requested_By__c, Contract_File_Id__c, Contract_File_Code__c, Alliance_Name__c, Documents_Total__c, Auto_Summary__c
            FROM SAN_FR_Read_Request__c
            WHERE Contract_File_Id__c = :cfId AND Status__c = :WAITING
            FOR UPDATE];
        if (waiting.isEmpty()) { return; }
        if (openParts(cfId) > 0) { return; }

        Integer docsRead = documentsRead(cfId);
        Integer docsTotal = 0;
        for (SAN_FR_Read_Request__c r : waiting) {
            docsTotal = Math.max(docsTotal, r.Documents_Total__c == null ? 0 : r.Documents_Total__c.intValue());
        }
        SAN_FR_Read_Request__c first = waiting[0];
        String code = first.Contract_File_Code__c;
        String title = 'Alliance Summary ready · ' + code;
        String read = 'Every document of ' + code + (String.isBlank(first.Alliance_Name__c) ? '' : ' (' + first.Alliance_Name__c + ')')
            + ' is read: ' + docsRead + ' of ' + docsTotal + ' read in full'
            + (docsTotal > docsRead ? ', ' + (docsTotal - docsRead) + ' could not be read' : '');
        String body = read + '. Open the Alliance Summary (Full Read) agent and ask again: "Alliance summary for ' + code + '".';
        // Version 5: the user asked once; the summary is written now and appears in the agent chat by itself.
        String autoBody = read + '. The Alliance Summary is being written and appears in the agent chat by itself.';

        Set<String> users = new Set<String>(), autoUsers = new Set<String>();
        List<SAN_FR_Summary_Ready__e> events = new List<SAN_FR_Summary_Ready__e>();
        for (SAN_FR_Read_Request__c r : waiting) {
            r.Status__c = NOTIFIED; r.Notified_At__c = Datetime.now(); r.Documents_Read__c = docsRead;
            (r.Auto_Summary__c ? autoUsers : users).add(String.valueOf(r.Requested_By__c));
            events.add(new SAN_FR_Summary_Ready__e(User_Id__c = String.valueOf(r.Requested_By__c), Request_Id__c = r.Id,
                Contract_File_Id__c = cfId, Contract_File_Code__c = code, Alliance_Name__c = r.Alliance_Name__c,
                Message__c = (r.Auto_Summary__c ? autoBody : body).left(255)));
        }
        update waiting;
        users.removeAll(autoUsers);   // a user with both kinds of request gets the version 5 text
        sendNotification(users, cfId, title, body);
        sendNotification(autoUsers, cfId, title, autoBody);
        for (Database.SaveResult sr : EventBus.publish(events)) {
            if (!sr.isSuccess()) { System.debug(LoggingLevel.ERROR, 'SAN_FR_Notifier event: ' + sr.getErrors()); }
        }
    }

    /** Parts of the current reading that are still queued or will be retried. */
    @TestVisible
    private static Integer openParts(String cfId) {
        String suffix = '%|p' + SAN_FR_ExtractJob.PROMPT_VERSION;
        Integer maxAttempts = SAN_FR_Settings.maxAttempts();
        return [SELECT COUNT() FROM SAN_FR_Doc_Extract__c
                WHERE Contract_File_Id__c = :cfId AND Part_Key__c LIKE :suffix
                  AND (Status__c = 'QUEUED' OR (Status__c = 'ERROR' AND Attempts__c < :maxAttempts))];
    }

    /** Documents (file versions) whose parts of the current reading are all DONE. */
    @TestVisible
    private static Integer documentsRead(String cfId) {
        String suffix = '%|p' + SAN_FR_ExtractJob.PROMPT_VERSION;
        Map<String, Boolean> allDone = new Map<String, Boolean>();
        for (AggregateResult ar : [
            SELECT Content_Version_Id__c v, Status__c s, COUNT(Id) n FROM SAN_FR_Doc_Extract__c
            WHERE Contract_File_Id__c = :cfId AND Part_Key__c LIKE :suffix AND Status__c != 'PENDING'
            GROUP BY Content_Version_Id__c, Status__c
        ]) {
            String v = (String) ar.get('v');
            Boolean done = (String) ar.get('s') == 'DONE';
            allDone.put(v, (allDone.containsKey(v) ? allDone.get(v) : true) && done);
        }
        Integer n = 0;
        for (Boolean b : allDone.values()) { if (b) { n++; } }
        return n;
    }

    private static void sendNotification(Set<String> users, String targetId, String title, String body) {
        List<CustomNotificationType> types = [SELECT Id FROM CustomNotificationType WHERE DeveloperName = :NOTIFICATION_TYPE LIMIT 1];
        if (types.isEmpty() || users.isEmpty()) { return; }
        try {
            Messaging.CustomNotification n = new Messaging.CustomNotification();
            n.setNotificationTypeId(types[0].Id);
            n.setTitle(title.left(250));
            n.setBody(body.left(750));
            n.setTargetId(targetId);
            n.send(users);
        } catch (Exception e) {
            // The pop-up (platform event) and the request record still tell the user.
            System.debug(LoggingLevel.ERROR, 'SAN_FR_Notifier notification: ' + e.getMessage());
        }
    }
}
