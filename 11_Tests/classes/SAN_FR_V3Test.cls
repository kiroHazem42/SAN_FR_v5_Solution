@IsTest
private class SAN_FR_V3Test {

    private static void settings() {
        SAN_FR_Settings.config = (SAN_FR_Setting__mdt) JSON.deserialize(JSON.serialize(new Map<String, Object>{
            'ChunkDmo__c' => 'Test_chunk__dlm', 'DataSpace__c' => 'default', 'ContractualCategory__c' => 'Contractual Documents',
            'OriginalTypes__c' => 'Original Contract', 'Model__c' => 'test_model', 'PartChars__c' => 100000,
            'ParallelJobs__c' => 6, 'MaxDigestChars__c' => 3000000, 'MaxAttempts__c' => 3 }), SAN_FR_Setting__mdt.class);
        SAN_FR_WaitController.agentIdOverride = '0Xx000000000001AAA';
    }

    private static Contract__c contractFile() {
        Team__c team = new Team__c(); insert team;
        Id rt = Schema.SObjectType.Contract__c.getRecordTypeInfosByDeveloperName().get('Commercial_R_D').getRecordTypeId();
        Contract__c c = new Contract__c(Alliance_Name__c = 'SAN FR V3 Alliance', RecordTypeId = rt, Contract_Title__c = 'SAN FR v3 test', Team_In_Charge__c = team.Id);
        insert c;
        return [SELECT Id, Name, Alliance_Name__c FROM Contract__c WHERE Id = :c.Id];
    }

    /** Two parts of one document for the current prompt version, in the given states. */
    private static void parts(Id cf, String first, String second) {
        String key = '068000000000001|';
        String p = '|p' + SAN_FR_ExtractJob.PROMPT_VERSION;
        insert new List<SAN_FR_Doc_Extract__c>{
            new SAN_FR_Doc_Extract__c(Contract_File_Id__c = cf, Content_Version_Id__c = '068000000000001', Part_Key__c = key + '1' + p, Status__c = first, Attempts__c = 1),
            new SAN_FR_Doc_Extract__c(Contract_File_Id__c = cf, Content_Version_Id__c = '068000000000001', Part_Key__c = key + '2' + p, Status__c = second, Attempts__c = 1)
        };
    }

    @IsTest static void whileReading_cardIsWatched_andThePopUpWaits() {
        settings();
        Contract__c cf = contractFile();
        SAN_FR_Notifier.register(cf, 1, 2);
        parts(cf.Id, 'DONE', 'QUEUED');

        SAN_FR_WaitController.WaitState w = SAN_FR_WaitController.poll(cf.Id);
        System.assertEquals(SAN_FR_ReadingCard.READING, w.card.state);
        System.assertEquals(50, w.card.percent);
        System.assertEquals(false, w.askNow);
        System.assertEquals('0Xx000000000001AAA', w.agentId);
        SAN_FR_Read_Request__c r = [SELECT Status__c, Chat_Watch_At__c FROM SAN_FR_Read_Request__c LIMIT 1];
        System.assertNotEquals(null, r.Chat_Watch_At__c, 'The card on screen is recorded');

        // The reading ends while the card is on screen: the request is NOTIFIED, but the pop-up leaves it to the card.
        r.Status__c = SAN_FR_Notifier.NOTIFIED;
        update r;
        SAN_FR_ReadyController.Inbox box = SAN_FR_ReadyController.getInbox();
        System.assertEquals(0, box.ready.size(), 'No pop-up while the card handles it');
        System.assertEquals(1, box.waiting, 'Checked again soon, in case the card cannot ask');

        // The card left the screen long ago: the pop-up is the safety net again.
        r.Chat_Watch_At__c = Datetime.now().addMinutes(-10);
        update r;
        System.assertEquals(1, SAN_FR_ReadyController.getInbox().ready.size());
    }

    @IsTest static void whenRead_theRequestIsSentOnce_thenAnswered() {
        settings();
        Contract__c cf = contractFile();
        SAN_FR_Notifier.register(cf, 1, 2);
        parts(cf.Id, 'DONE', 'DONE');
        SAN_FR_Read_Request__c r = [SELECT Id FROM SAN_FR_Read_Request__c LIMIT 1];
        r.Status__c = SAN_FR_Notifier.NOTIFIED;
        update r;

        SAN_FR_WaitController.WaitState first = SAN_FR_WaitController.poll(cf.Id);
        System.assertEquals(SAN_FR_ReadingCard.READY, first.card.state);
        System.assertEquals(true, first.askNow, 'The first card that sees the end sends the request');
        System.assertEquals('Alliance summary for ' + cf.Name, first.card.askAgain);

        SAN_FR_WaitController.WaitState second = SAN_FR_WaitController.poll(cf.Id);
        System.assertEquals(false, second.askNow, 'Never sent twice');
        System.assertEquals(true, second.asked);
        System.assertEquals(false, second.answered);

        SAN_FR_Notifier.markSeen(cf.Id);   // what the digest action does when it returns COMPLETE
        System.assertEquals(true, SAN_FR_WaitController.poll(cf.Id).answered);
    }

    @IsTest static void noRequest_orUnknownFile() {
        settings();
        Contract__c cf = contractFile();
        parts(cf.Id, 'DONE', 'DONE');
        SAN_FR_WaitController.WaitState w = SAN_FR_WaitController.poll(cf.Id);
        System.assertEquals(false, w.askNow, 'Nothing is sent for a reading the user did not ask for');
        System.assertEquals(false, w.asked);
        try { SAN_FR_WaitController.poll('not an id'); System.assert(false, 'Bad id must fail'); }
        catch (AuraHandledException e) { System.assert(true); }
        SAN_FR_WaitController.agentIdOverride = null;
        String realId = SAN_FR_WaitController.poll(cf.Id).agentId;   // the agent may or may not exist in the test org
        System.assert(realId == null || realId.startsWith('0Xx'), realId);
    }
}
