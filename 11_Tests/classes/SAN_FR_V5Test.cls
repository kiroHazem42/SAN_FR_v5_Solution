@IsTest
private class SAN_FR_V5Test {

    // ---------------- stubs (Data 360 and the model cannot run in tests) ----------------
    private class FakeIndex implements SAN_FR_Data360.Gateway {
        Map<String, List<Integer>> lengthsByVersion = new Map<String, List<Integer>>();
        public List<List<Object>> query(String sql) {
            List<List<Object>> rows = new List<List<Object>>();
            if (sql.contains('LENGTH(')) {
                for (String v : lengthsByVersion.keySet()) {
                    if (!sql.contains(v)) { continue; }
                    List<Integer> ls = lengthsByVersion.get(v);
                    for (Integer i = 0; i < ls.size(); i++) { rows.add(new List<Object>{ v, i + 1, ls[i] }); }
                }
            } else {
                rows.add(new List<Object>{ 1, '{"page_number":"9","type":"pdf"}', 'Either party may terminate if the other becomes insolvent.' });
            }
            return rows;
        }
    }

    private class FakeModel implements SAN_FR_Llm.Client {
        public String generate(String model, String prompt) {
            if (prompt.contains('CHECKLIST')) { return '- [9.4] Either party may terminate if the other becomes insolvent [cl. 14.3]'; }
            return '{"items":[]}';
        }
    }

    private static final String AGENT_ID = '0Xx000000000001AAA';

    private static void settings() {
        SAN_FR_Settings.config = (SAN_FR_Setting__mdt) JSON.deserialize(JSON.serialize(new Map<String, Object>{
            'ChunkDmo__c' => 'Test_chunk__dlm', 'DataSpace__c' => 'default', 'ContractualCategory__c' => 'Contractual Documents',
            'OriginalTypes__c' => 'Original Contract', 'Model__c' => 'test_model', 'PartChars__c' => 100000,
            'ParallelJobs__c' => 6, 'MaxDigestChars__c' => 3000000, 'MaxAttempts__c' => 3 }), SAN_FR_Setting__mdt.class);
        SAN_FR_WaitController.agentIdOverride = AGENT_ID;
        SAN_FR_Llm.client = new FakeModel();
    }

    private static Contract__c contractFile() {
        Team__c team = new Team__c(); insert team;
        Id rt = Schema.SObjectType.Contract__c.getRecordTypeInfosByDeveloperName().get('Commercial_R_D').getRecordTypeId();
        Contract__c c = new Contract__c(Alliance_Name__c = 'SAN FR V5 Alliance', RecordTypeId = rt, Contract_Title__c = 'SAN FR v5 test', Team_In_Charge__c = team.Id);
        insert c;
        return [SELECT Id, Name, Alliance_Name__c FROM Contract__c WHERE Id = :c.Id];
    }

    /** One contractual and one other document, each one part, with the index stub in place. */
    private static Contract__c alliance() {
        Contract__c cf = contractFile();
        insert new List<ContentVersion>{
            new ContentVersion(Title = 'Main Agreement.pdf', PathOnClient = 'Main Agreement.pdf', VersionData = Blob.valueOf('x'),
                FirstPublishLocationId = cf.Id, File_Type__c = 'Contractual Documents', Document_Type__c = 'Original Contract',
                Effective_Date__c = Date.newInstance(2022, 8, 10)),
            new ContentVersion(Title = 'JSC minutes.pdf', PathOnClient = 'JSC minutes.pdf', VersionData = Blob.valueOf('x'),
                FirstPublishLocationId = cf.Id, File_Type__c = 'Other Documents', Document_Type__c = 'Minutes',
                Effective_Date__c = Date.newInstance(2024, 5, 3))
        };
        FakeIndex idx = new FakeIndex();
        for (ContentVersion v : [SELECT Id FROM ContentVersion]) { idx.lengthsByVersion.put(String.valueOf(v.Id), new List<Integer>{ 1000 }); }
        SAN_FR_Data360.gateway = idx;
        return cf;
    }

    private static SAN_FR_GetAllianceDigest.Response call(Id cf, String presentation, Boolean fullSummary) {
        SAN_FR_GetAllianceDigest.Request r = new SAN_FR_GetAllianceDigest.Request();
        r.contractFileId = cf;
        r.presentation = presentation;
        r.fullSummary = fullSummary;
        return SAN_FR_GetAllianceDigest.getDigest(new List<SAN_FR_GetAllianceDigest.Request>{ r })[0];
    }

    private static SAN_FR_Read_Request__c request() {
        return [SELECT Id, Status__c, Auto_Summary__c, Auto_Asked_At__c, Chat_Watch_At__c FROM SAN_FR_Read_Request__c LIMIT 1];
    }

    // ---------------- tests ----------------

    @IsTest static void askedOnce_theFirstAnswerIsTheSummaryCard_andTheRequestIsSentOnceAtTheEnd() {
        settings();
        Contract__c cf = alliance();

        Test.startTest();
        SAN_FR_GetAllianceDigest.Response first = call(cf.Id, SAN_FR_GetAllianceDigest.CARD_AUTO, true);
        System.assertEquals(SAN_FR_GetAllianceDigest.SUMMARY_CARD, first.status, 'Same answer as when every document is read');
        System.assertEquals(SAN_FR_SummaryCard.READING, first.summaryCard.state);
        System.assertEquals(2, first.summaryCard.partsTotal);
        System.assertEquals(null, first.readingCard, 'One card only');
        System.assert(first.message.contains('you do not need to ask again'), first.message);
        System.assert(!first.message.contains('pop-up'), first.message);
        System.assertEquals(true, request().Auto_Summary__c, 'Version 5 request');
        System.assertEquals(1, [SELECT COUNT() FROM SAN_FR_Read_Request__c]);

        // A question while reading: as in versions 2 to 4.
        SAN_FR_GetAllianceDigest.Response question = call(cf.Id, SAN_FR_GetAllianceDigest.CARD_AUTO, false);
        System.assertEquals(SAN_FR_GetAllianceDigest.PREPARING, question.status);
        System.assertEquals(null, question.summaryCard);
        System.assertEquals(SAN_FR_ReadingCard.READING, question.readingCard.state);
        System.assertEquals(1, [SELECT COUNT() FROM SAN_FR_Read_Request__c], 'Still one request per user and Contract File');
        Test.stopTest();   // the reader runs; the request is NOTIFIED

        System.assertEquals(SAN_FR_Notifier.NOTIFIED, request().Status__c);
        // The card was not on screen: the utility bar gets the request to send, with the agent Id.
        SAN_FR_ReadyController.Inbox box = SAN_FR_ReadyController.getInbox();
        System.assertEquals(1, box.ready.size());
        System.assertEquals(true, box.ready[0].autoSummary);
        System.assertEquals('Alliance summary for ' + cf.Name, box.ready[0].askAgain);
        System.assertEquals(AGENT_ID, box.agentId);

        // Sent once, even with several tabs.
        System.assertEquals(true, SAN_FR_ReadyController.claimAutoAsk(box.ready[0].requestId));
        System.assertEquals(false, SAN_FR_ReadyController.claimAutoAsk(box.ready[0].requestId), 'Never sent twice');
        SAN_FR_ReadyController.Inbox after = SAN_FR_ReadyController.getInbox();
        System.assertEquals(0, after.ready.size(), 'No pop-up while the agent answers');
        System.assertEquals(1, after.waiting);

        // The agent answers the request with the summary card: the writing starts.
        SAN_FR_GetAllianceDigest.Response answer = call(cf.Id, SAN_FR_GetAllianceDigest.CARD_AUTO, true);
        System.assertEquals(SAN_FR_GetAllianceDigest.SUMMARY_CARD, answer.status);
        System.assertEquals(SAN_FR_SummaryCard.WRITING, answer.summaryCard.state);
        System.assertEquals(13, [SELECT COUNT() FROM SAN_FR_Summary_Part__c]);

        // No summary card came for a long time: the pop-up is the last safety net.
        SAN_FR_Read_Request__c r = request();
        r.Auto_Asked_At__c = Datetime.now().addMinutes(-10);
        update r;
        SAN_FR_ReadyController.Inbox late = SAN_FR_ReadyController.getInbox();
        System.assertEquals(1, late.ready.size());
        System.assertEquals(false, late.ready[0].autoSummary, 'Already sent: the pop-up asks the user instead');
    }

    @IsTest static void cardOnScreen_noRequestIsSent() {
        settings();
        Contract__c cf = alliance();
        SAN_FR_GetAllianceDigest.Response first = call(cf.Id, SAN_FR_GetAllianceDigest.CARD_AUTO, true);
        System.assertEquals(SAN_FR_SummaryCard.READING, first.summaryCard.state);

        // The summary card polls while reading: it is watched in the chat.
        SAN_FR_SummaryController.View v = SAN_FR_SummaryController.poll(cf.Id);
        System.assertEquals(SAN_FR_SummaryCard.READING, v.card.state);
        System.assertNotEquals(null, request().Chat_Watch_At__c);

        // The reading ends while the card is on screen: neither the request nor the pop-up; the card goes on.
        SAN_FR_Read_Request__c r = request();
        r.Status__c = SAN_FR_Notifier.NOTIFIED;
        update r;
        SAN_FR_ReadyController.Inbox box = SAN_FR_ReadyController.getInbox();
        System.assertEquals(0, box.ready.size());
        System.assertEquals(1, box.waiting);
        System.assertEquals(null, box.agentId);
    }

    @IsTest static void register_flagsAnOpenRequest_andClaimIsOnlyForVersion5() {
        settings();
        Contract__c cf = contractFile();
        SAN_FR_Notifier.register(cf, 1, 2);
        System.assertEquals(false, request().Auto_Summary__c, 'Versions 2 to 4 are unchanged');
        SAN_FR_Notifier.register(cf, 1, 2, true);
        System.assertEquals(1, [SELECT COUNT() FROM SAN_FR_Read_Request__c]);
        System.assertEquals(true, request().Auto_Summary__c);
        SAN_FR_Notifier.register(cf, 1, 2, false);
        System.assertEquals(true, request().Auto_Summary__c, 'A later version 4 call does not remove the flag');

        SAN_FR_Read_Request__c r = request();
        System.assertEquals(false, SAN_FR_ReadyController.claimAutoAsk(r.Id), 'Still WAITING: nothing to send yet');
        System.assertEquals(false, SAN_FR_ReadyController.claimAutoAsk(''), 'No request');
        r.Auto_Summary__c = false;
        r.Status__c = SAN_FR_Notifier.NOTIFIED;
        update r;
        System.assertEquals(false, SAN_FR_ReadyController.claimAutoAsk(r.Id), 'Not a version 5 request');
        SAN_FR_ReadyController.Inbox box = SAN_FR_ReadyController.getInbox();
        System.assertEquals(1, box.ready.size());
        System.assertEquals(false, box.ready[0].autoSummary, 'Versions 2 to 4: the pop-up as before');
    }
}
