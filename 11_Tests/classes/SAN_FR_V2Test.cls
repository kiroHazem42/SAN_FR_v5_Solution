@IsTest
private class SAN_FR_V2Test {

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

    private class TaggedModel implements SAN_FR_Llm.Client {
        Boolean fail = false;
        public String generate(String model, String prompt) {
            if (fail) { throw new SAN_FR_Llm.LlmException('model unavailable'); }
            System.assert(prompt.contains('CHECKLIST'), 'The checklist is given to the reader');
            System.assert(prompt.contains('9.4 Mutual termination rights - bankruptcy or insolvency'), 'Items have codes');
            System.assert(prompt.contains('Never round'), 'Exact values rule');
            return '### 9 Term, Renewal & Termination\n'
                + '- [9.4] Either party may terminate if the other becomes insolvent [cl. 14.3]\n'
                + '- [9.3][9.7] Material breach not cured within sixty (60) days [cl. 14.2]\n'
                + '### Other facts\n'
                + '- [0] Signed in Paris [p. 9]\n'
                + '- The Licensee shall not assign this Agreement without the prior written consent of the Licensor [cl. 20.1]';
        }
    }

    private static SAN_FR_Setting__mdt settings(Integer maxAttempts) {
        return (SAN_FR_Setting__mdt) JSON.deserialize(JSON.serialize(new Map<String, Object>{
            'ChunkDmo__c' => 'Test_chunk__dlm', 'DataSpace__c' => 'default', 'ContractualCategory__c' => 'Contractual Documents',
            'OriginalTypes__c' => 'Original Contract', 'Model__c' => 'test_model', 'PartChars__c' => 100000,
            'ParallelJobs__c' => 6, 'MaxDigestChars__c' => 3000000, 'MaxAttempts__c' => maxAttempts }), SAN_FR_Setting__mdt.class);
    }

    private static Id contractFile() {
        Team__c team = new Team__c(); insert team;
        Id rt = Schema.SObjectType.Contract__c.getRecordTypeInfosByDeveloperName().get('Commercial_R_D').getRecordTypeId();
        Contract__c c = new Contract__c(Alliance_Name__c = 'SAN FR V2 Alliance', RecordTypeId = rt, Contract_Title__c = 'SAN FR v2 test', Team_In_Charge__c = team.Id);
        insert c;
        return c.Id;
    }

    private static Id file(Id cf, String title, String fileType, String docType, Date d) {
        ContentVersion v = new ContentVersion(Title = title, PathOnClient = title, VersionData = Blob.valueOf('x'), FirstPublishLocationId = cf,
            File_Type__c = fileType, Document_Type__c = docType, Effective_Date__c = d);
        insert v;
        return v.Id;
    }

    private static SAN_FR_GetAllianceDigest.Response call(Id cf) {
        SAN_FR_GetAllianceDigest.Request r = new SAN_FR_GetAllianceDigest.Request();
        r.contractFileId = cf;
        return SAN_FR_GetAllianceDigest.getDigest(new List<SAN_FR_GetAllianceDigest.Request>{ r })[0];
    }

    @IsTest static void itemIndex_tagsKeywordsAndNone() {
        Map<String, String> text = new Map<String, String>{
            'C01' => '### 9 Term, Renewal & Termination\n- [6.1][6.2][6.4] Work packages: WP2 Guide (ethics, regulatory) [p. 2]\n'
                   + '- [9.4] Either party may terminate if the other becomes insolvent [cl. 14.3]\n'
                   + '- The Licensee shall not assign this Agreement without the prior written consent of the Licensor [cl. 20.1]\n'
                   + '- [7.9] Sanofi may deduct fifty percent (50%) of Third-Party license payments from royalties, subject to the Floor [cl. 12.9.5]',
            'N01' => '- [S] The JSC met on 3 May 2024 [p. 1]' };
        SAN_FR_Items.Result r = SAN_FR_Items.index(new List<String>{ 'C01', 'N01' }, text);
        System.assert(r.text.contains('9.4 Mutual termination rights - bankruptcy or insolvency: C01 (tag) «Either party may terminate'), r.text);
        System.assert(r.text.contains('10.2 Consent requirements for assignment: C01 (keyword "assign … consent")'), r.text);
        System.assert(r.text.contains('7.11 Profit sharing: NONE'), r.text);
        System.assert(r.text.contains('7.6 Royalties - anti-stacking provisions: C01 (keyword'), 'Third-party deductions are anti-stacking evidence: ' + r.text);
        System.assert(r.text.contains('6.4 Regulatory activities - preparation and submission of regulatory filings: C01 (broad tag)'), r.text);
        System.assert(r.text.contains('9.2 Renewal or extension provisions: NONE'), 'Headings are not evidence: ' + r.text);
        System.assert(r.text.contains('§9 Term, Renewal & Termination: '), r.text);
        System.assertEquals(85, r.itemsTotal);
        System.assert(r.itemsWithEvidence >= 3);
        System.assert(SAN_FR_Items.checklist().startsWith('1 Contract Overview: 1.1 Title · 1.2 Parties'), SAN_FR_Items.checklist());

        System.assertEquals(2, SAN_FR_Items.parse('- [9.3, 9.7] text').codes.size());
        System.assertEquals('text', SAN_FR_Items.parse('* [0] text').body);
        System.assertEquals('[x] text', SAN_FR_Items.parse('- [x] text').body);
        System.assertEquals(-1, SAN_FR_Items.find('abc\ndef', 'x'));
        System.assertEquals(-1, SAN_FR_Items.find('assign\nconsent', 'assign+consent'));
        System.assertEquals(4, SAN_FR_Items.find('abc\nassign with consent', 'assign+consent'));
    }

    @IsTest static void v2_readsWithTags_notifiesOnce_thenIndexes() {
        SAN_FR_Settings.config = settings(3);
        Id cf = contractFile();
        file(cf, 'Main Agreement.pdf', 'Contractual Documents', 'Original Contract', Date.newInstance(2022, 8, 10));
        FakeIndex idx = new FakeIndex();
        for (ContentVersion v : [SELECT Id FROM ContentVersion]) { idx.lengthsByVersion.put(String.valueOf(v.Id), new List<Integer>{ 1000 }); }
        SAN_FR_Data360.gateway = idx;
        SAN_FR_Llm.client = new TaggedModel();

        Test.startTest();
        SAN_FR_GetAllianceDigest.Response first = call(cf);
        System.assertEquals('PREPARING', first.status);
        System.assertEquals('READING', first.readingCard.state);
        System.assert(first.message.contains('pop-up'), first.message);
        call(cf);   // asked again while reading: still one request
        System.assertEquals(1, [SELECT COUNT() FROM SAN_FR_Read_Request__c WHERE Status__c = 'WAITING']);
        System.assert([SELECT Part_Key__c FROM SAN_FR_Doc_Extract__c LIMIT 1].Part_Key__c.endsWith('|p' + SAN_FR_ExtractJob.PROMPT_VERSION));
        Test.stopTest();   // the reader runs; the last part notifies

        SAN_FR_Read_Request__c req = [SELECT Status__c, Documents_Read__c, Notified_At__c FROM SAN_FR_Read_Request__c LIMIT 1];
        System.assertEquals('NOTIFIED', req.Status__c);
        System.assertEquals(1, req.Documents_Read__c);
        System.assertNotEquals(null, req.Notified_At__c);

        SAN_FR_ReadyController.Inbox box = SAN_FR_ReadyController.getInbox();
        System.assertEquals(1, box.ready.size());
        System.assertEquals(0, box.waiting);
        System.assertEquals('Alliance summary for ' + [SELECT Name FROM Contract__c WHERE Id = :cf].Name, box.ready[0].askAgain);

        SAN_FR_ReadingCard card = SAN_FR_ReadyController.getProgress(cf);
        System.assertEquals('READY', card.state);
        System.assertEquals(100, card.percent);

        SAN_FR_ReadyController.markSeen(new List<String>{ box.ready[0].requestId });
        System.assertEquals('SEEN', [SELECT Status__c FROM SAN_FR_Read_Request__c LIMIT 1].Status__c);
        System.assertEquals(0, SAN_FR_ReadyController.getInbox().ready.size());

        SAN_FR_GetAllianceDigest.Response done = call(cf);
        System.assertEquals('COMPLETE', done.status, done.message);
        System.assertEquals(null, done.readingCard);
        System.assert(done.itemIndex.contains('9.4 Mutual termination rights - bankruptcy or insolvency: C01 (tag)'), done.itemIndex);
        System.assert(done.itemIndex.contains('10.2 Consent requirements for assignment: C01 (keyword'), done.itemIndex);
        System.assert(done.readListDisplay.startsWith('- **C01 Main Agreement.pdf** · Original Contract · 10 Aug 2022'), done.readListDisplay);
    }

    @IsTest static void failedPart_isRetriedInTheChain_beforeAnyNotification() {
        SAN_FR_Settings.config = settings(3);
        Id cf = contractFile();
        file(cf, 'Side Letter.pdf', 'Contractual Documents', 'Side Letter', Date.newInstance(2023, 1, 5));
        FakeIndex idx = new FakeIndex();
        for (ContentVersion v : [SELECT Id FROM ContentVersion]) { idx.lengthsByVersion.put(String.valueOf(v.Id), new List<Integer>{ 500 }); }
        SAN_FR_Data360.gateway = idx;
        TaggedModel model = new TaggedModel(); model.fail = true;
        SAN_FR_Llm.client = model;

        Test.startTest();
        call(cf);
        Test.stopTest();

        SAN_FR_Doc_Extract__c x = [SELECT Status__c, Attempts__c FROM SAN_FR_Doc_Extract__c LIMIT 1];
        System.assertEquals('ERROR', x.Status__c);
        System.assertEquals(1, x.Attempts__c);
        System.assertEquals('WAITING', [SELECT Status__c FROM SAN_FR_Read_Request__c LIMIT 1].Status__c, 'Not told before the retries are over');
        // Asked again: the part waits for its retry in the running chain, it is not sent twice.
        SAN_FR_GetAllianceDigest.Response again = call(cf);
        System.assertEquals('PREPARING', again.status);
        System.assertEquals(1, [SELECT Attempts__c FROM SAN_FR_Doc_Extract__c LIMIT 1].Attempts__c);
        System.assertEquals(1, SAN_FR_ReadyController.getInbox().waiting);
    }

    @IsTest static void readingCard_andHelpers() {
        SAN_FR_Settings.config = settings(3);
        SAN_FR_ReadingCard c = SAN_FR_ReadingCard.build('a0A000000000001', 'MAC1', 'Alliance', 10, 5, 10, 12000);
        System.assertEquals(50, c.percent);
        System.assertEquals('READING', c.state);
        System.assertEquals(2, c.minutesLeft);
        System.assertEquals('Alliance summary for MAC1', c.askAgain);
        SAN_FR_ReadingCard r = SAN_FR_ReadingCard.build('a0A000000000001', 'MAC1', 'Alliance', 10, 10, 10, null);
        System.assertEquals('READY', r.state);
        System.assertEquals(0, r.minutesLeft);
        System.assert(r.message.contains('Ask the agent again'));
        System.assertEquals('12 Aug 2021', SAN_FR_GetAllianceDigest.displayDate(Date.newInstance(2021, 8, 12)));
        System.assertEquals('no date', SAN_FR_GetAllianceDigest.displayDate(null));
        SAN_FR_ReadyController.markSeen(null);
        try { SAN_FR_ReadyController.getProgress('not an id'); System.assert(false, 'Bad id must fail'); }
        catch (AuraHandledException e) { System.assert(true); }
        SAN_FR_Notifier.partFinished(null);
    }
}
