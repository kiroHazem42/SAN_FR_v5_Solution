@IsTest
private class SAN_FR_Test {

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
                rows.add(new List<Object>{ 1, '{"page_number":"3","type":"pdf"}', 'Upfront payment of US$20,000,000 [text]' });
                rows.add(new List<Object>{ 2, '{"page_number":"4","type":"pdf"}', 'Governed by the laws of New York' });
            }
            return rows;
        }
    }

    private class FakeModel implements SAN_FR_Llm.Client {
        Boolean fail = false;
        Integer calls = 0;
        public String generate(String model, String prompt) {
            calls++;
            if (fail) { throw new SAN_FR_Llm.LlmException('model unavailable'); }
            System.assert(prompt.contains('[page 3]'), 'Page markers are given to the model');
            return '## Financial Terms\n- Upfront US$20,000,000 [p. 3]';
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
        Contract__c c = new Contract__c(Alliance_Name__c = 'SAN FR Test Alliance', RecordTypeId = rt, Contract_Title__c = 'SAN FR test', Team_In_Charge__c = team.Id);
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

    @IsTest static void readsEveryDocument_thenReturnsManifestAndExtracts() {
        SAN_FR_Settings.config = settings(3);
        Id cf = contractFile();
        Id original = file(cf, 'Main Agreement.pdf', 'Contractual Documents', 'Original Contract', Date.newInstance(2022, 8, 10));
        Id amendment = file(cf, 'Amendment 1.pdf', 'Contractual Documents', 'Amendment', Date.newInstance(2025, 1, 27));
        file(cf, 'Accounting memo.doc', 'Non-Contractual Documents', 'Financial Report', Date.newInstance(2023, 2, 28));
        FakeIndex idx = new FakeIndex();
        idx.lengthsByVersion.put(String.valueOf(original), new List<Integer>{ 60000, 60000 });   // 2 parts (100,000 per part)
        idx.lengthsByVersion.put(String.valueOf(amendment), new List<Integer>{ 500 });            // 1 part; the .doc has no chunks
        SAN_FR_Data360.gateway = idx;
        FakeModel model = new FakeModel();
        SAN_FR_Llm.client = model;

        Test.startTest();
        SAN_FR_GetAllianceDigest.Response first = call(cf);
        Test.stopTest();   // runs the background reading chains (first part of each chain)

        System.assertEquals('PREPARING', first.status);
        System.assertEquals(3, first.partsTotal);
        System.assertEquals(0, first.partsDone);
        System.assertEquals(3, [SELECT COUNT() FROM SAN_FR_Doc_Extract__c WHERE Status__c = 'DONE']);

        SAN_FR_GetAllianceDigest.Response second = call(cf);
        System.assertEquals('COMPLETE', second.status, second.message);
        System.assertEquals(3, second.documentsTotal);
        System.assertEquals(2, second.documentsRead);
        System.assertEquals(1, second.documentsNotRead);
        System.assert(second.manifest.contains('C01 | Main Agreement.pdf'), second.manifest);
        System.assert(second.manifest.contains('C02 | Amendment 1.pdf'), 'Contractual documents in Effective Date order');
        System.assert(second.manifest.contains('N01 | Accounting memo.doc') && second.manifest.contains('.doc format'), second.manifest);
        System.assert(second.contractualDigest.contains('--- part 2 of 2 ---'), 'Every part of a long document is returned');
        System.assert(second.notReadList.contains('Accounting memo.doc'));
        System.assertEquals(3, model.calls, 'Each part read once');

        // Already read: nothing is read again.
        call(cf);
        System.assertEquals(3, model.calls);
    }

    @IsTest static void modelError_isRetriedThenReported() {
        SAN_FR_Settings.config = settings(1);
        Id cf = contractFile();
        Id v = file(cf, 'Side Agreement.pdf', 'Contractual Documents', 'Side Agreement', Date.newInstance(2022, 4, 22));
        FakeIndex idx = new FakeIndex();
        idx.lengthsByVersion.put(String.valueOf(v), new List<Integer>{ 1000 });
        SAN_FR_Data360.gateway = idx;
        FakeModel model = new FakeModel(); model.fail = true;
        SAN_FR_Llm.client = model;

        Test.startTest();
        call(cf);
        Test.stopTest();
        SAN_FR_Doc_Extract__c x = [SELECT Status__c, Error__c, Attempts__c FROM SAN_FR_Doc_Extract__c LIMIT 1];
        System.assertEquals('ERROR', x.Status__c);
        System.assert(x.Error__c.contains('model unavailable'));

        SAN_FR_GetAllianceDigest.Response res = call(cf);
        System.assertEquals('COMPLETE', res.status);
        System.assertEquals(1, res.documentsNotRead);
        System.assert(res.notReadList.contains('READ ERROR'), res.notReadList);
    }

    @IsTest static void noAccessNoDocumentsBadInput() {
        SAN_FR_Settings.config = settings(3);
        SAN_FR_Data360.gateway = new FakeIndex();
        SAN_FR_Llm.client = new FakeModel();
        System.assertEquals('NO_RESULT', call(null).status);
        SAN_FR_GetAllianceDigest.Request bad = new SAN_FR_GetAllianceDigest.Request();
        bad.contractFileId = 'MAC30425';
        System.assertEquals('NO_RESULT', SAN_FR_GetAllianceDigest.getDigest(new List<SAN_FR_GetAllianceDigest.Request>{ bad })[0].status);
        Id cf = contractFile();
        SAN_FR_GetAllianceDigest.Response res = call(cf);
        System.assertEquals('NO_RESULT', res.status);
        System.assertEquals(0, res.documentsTotal);
    }

    @IsTest static void modelClient_requestAndEmptyResponse() {
        aiplatform.ModelsAPI.createGenerations_Request req = SAN_FR_Llm.request('sfdc_ai__DefaultGPT41', 'Hello');
        System.assertEquals('sfdc_ai__DefaultGPT41', req.modelName);
        System.assertEquals('Hello', req.body.prompt);
        try { SAN_FR_Llm.textOf(null); System.assert(false, 'Empty response must fail'); }
        catch (SAN_FR_Llm.LlmException e) { System.assert(e.getMessage().contains('no text')); }
        try { SAN_FR_Llm.textOf(new aiplatform.ModelsAPI.createGenerations_Response()); System.assert(false, 'Empty response must fail'); }
        catch (SAN_FR_Llm.LlmException e) { System.assert(e.getMessage().contains('no text')); }
        // The real client cannot call out in a test: it must fail, never hang.
        try { new SAN_FR_Llm.ModelsApiClient().generate('m', 'p'); } catch (Exception e) { System.assertNotEquals(null, e.getMessage()); }
    }

    @IsTest static void settingsAndHelpers() {
        SAN_FR_Settings.config = settings(3);
        System.assertEquals('Test_chunk__dlm', SAN_FR_Settings.chunkDmo());
        System.assertEquals(100000, SAN_FR_Settings.partChars());
        System.assert(SAN_FR_Settings.originalTypes().contains('original contract'));
        System.assertEquals(3, SAN_FR_Data360.pageOf('{"page_number":"3"}'));
        System.assertEquals(null, SAN_FR_Data360.pageOf('not json'));
        SAN_FR_Settings.config = (SAN_FR_Setting__mdt) JSON.deserialize('{"ChunkDmo__c":"bad name; DROP"}', SAN_FR_Setting__mdt.class);
        try { SAN_FR_Settings.chunkDmo(); System.assert(false, 'Unsafe object name must be refused'); }
        catch (SAN_FR_Settings.SettingsException e) { System.assert(e.getMessage().contains('Invalid')); }
    }
}
