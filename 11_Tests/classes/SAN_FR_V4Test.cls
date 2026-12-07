@IsTest
private class SAN_FR_V4Test {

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

    /** Reader (prompt with the CHECKLIST) and section writer (JSON), with sections that fail. */
    private class FakeModel implements SAN_FR_Llm.Client {
        Set<Integer> failSections = new Set<Integer>();
        Integer writerCalls = 0;
        public String generate(String model, String prompt) {
            if (prompt.contains('CHECKLIST')) { return C01_TEXT; }
            writerCalls++;
            Matcher m = Pattern.compile('SECTION (\\d+)\\. ').matcher(prompt);
            System.assert(m.find(), 'One section per call');
            Integer n = Integer.valueOf(m.group(1));
            System.assert(prompt.contains('Answer with JSON only'), prompt.left(200));
            System.assert(prompt.contains('Never round'), 'Exact values rule');
            if (failSections.contains(n)) { throw new SAN_FR_Llm.LlmException('model unavailable'); }
            if (n == 9) { return SECTION_9; }
            if (n == 3) { return SECTION_3; }
            return '{"items":[]}';
        }
    }

    private static final String C01_TEXT = '### 9 Term, Renewal & Termination\n'
        + '- [9.4] Either party may terminate if the other becomes insolvent [cl. 14.3]\n'
        + '- [9.1] The Agreement starts on 10 August 2022 and lasts five (5) years [cl. 14.1]\n'
        + '- [3.4] Sanofi files and prosecutes the patent applications on the Results [cl. 8.2]\n'
        + '- [10.2] The Licensee shall not assign this Agreement without the prior written consent of the Licensor [cl. 20.1]\n'
        + '- [11.1] Disputes are first referred to the Steering Committee, then to the CEOs [cl. 21.1]';
    private static final String N01_TEXT = '- [S] The JSC met on 3 May 2024 [p. 1]';

    // Fenced JSON, a negative sentence, an unknown source, a conflict for an item of another section.
    private static final String SECTION_9 = '```json\n{"items":['
        + '{"code":"9.1","found":true,"facts":['
        + '{"text":"The Agreement lasts five (5) years from 10 August 2022.","sources":[{"doc":"C01","ref":"cl. 14.1"},{"doc":"C01","ref":"cl. 14.2"}],"amended":""},'
        + '{"text":"The renewal is not specified.","sources":[{"doc":"C01","ref":""}],"amended":""},'
        + '{"text":"A fact from an unknown document.","sources":[{"doc":"C99","ref":"cl. 1"}],"amended":""}]},'
        + '{"code":"9.2","found":false,"facts":[]}],'
        + '"conflicts":[{"code":"9.1","text":"C01 gives five (5) years while MyAlliance gives an end date of 11 Jul 2026."},'
        + '{"code":"1.1","text":"Not an item of this section."}]}\n```';
    private static final String SECTION_3 = 'Here is the JSON: {"items":[{"code":"3.4","found":true,"facts":['
        + '{"text":"Sanofi files and prosecutes the patent applications on the Results.","sources":[{"doc":"c01","ref":"cl. 8.2"},{"doc":"MA","ref":"Details"}],'
        + '"amended":"C01 replaced the joint filing of the Letter of Agreement."}]}],"conflicts":[]}';

    private static SAN_FR_Setting__mdt settings(Integer maxAttempts, Integer parallelJobs) {
        return (SAN_FR_Setting__mdt) JSON.deserialize(JSON.serialize(new Map<String, Object>{
            'ChunkDmo__c' => 'Test_chunk__dlm', 'DataSpace__c' => 'default', 'ContractualCategory__c' => 'Contractual Documents',
            'OriginalTypes__c' => 'Original Contract', 'Model__c' => 'test_model', 'PartChars__c' => 100000,
            'ParallelJobs__c' => parallelJobs, 'MaxDigestChars__c' => 3000000, 'MaxAttempts__c' => maxAttempts }), SAN_FR_Setting__mdt.class);
    }

    private static Contract__c contractFile() {
        Team__c team = new Team__c(); insert team;
        Id rt = Schema.SObjectType.Contract__c.getRecordTypeInfosByDeveloperName().get('Commercial_R_D').getRecordTypeId();
        Contract__c c = new Contract__c(Alliance_Name__c = 'SAN FR V4 Alliance', RecordTypeId = rt, Contract_Title__c = 'SAN FR v4 test', Team_In_Charge__c = team.Id);
        insert c;
        return [SELECT Id, Name, Alliance_Name__c FROM Contract__c WHERE Id = :c.Id];
    }

    private static void file(Id cf, String title, String fileType, String docType, Date d) {
        insert new ContentVersion(Title = title, PathOnClient = title, VersionData = Blob.valueOf('x'), FirstPublishLocationId = cf,
            File_Type__c = fileType, Document_Type__c = docType, Effective_Date__c = d);
    }

    /** One contractual and one other document, each one part, with the index stub in place. */
    private static Contract__c alliance() {
        Contract__c cf = contractFile();
        file(cf.Id, 'Main Agreement.pdf', 'Contractual Documents', 'Original Contract', Date.newInstance(2022, 8, 10));
        file(cf.Id, 'JSC minutes.pdf', 'Other Documents', 'Minutes', Date.newInstance(2024, 5, 3));
        FakeIndex idx = new FakeIndex();
        for (ContentVersion v : [SELECT Id FROM ContentVersion]) { idx.lengthsByVersion.put(String.valueOf(v.Id), new List<Integer>{ 1000 }); }
        SAN_FR_Data360.gateway = idx;
        return cf;
    }

    /** Every part read (as the reader would leave it). */
    private static void allRead(Contract__c cf) {
        SAN_FR_Planner.Plan plan = SAN_FR_Planner.plan(cf.Id);
        List<SAN_FR_Doc_Extract__c> upd = new List<SAN_FR_Doc_Extract__c>();
        for (SAN_FR_Planner.Doc d : plan.docs) {
            for (SAN_FR_Doc_Extract__c x : d.parts) {
                upd.add(new SAN_FR_Doc_Extract__c(Id = x.Id, Status__c = 'DONE', Attempts__c = 1, Read_Ms__c = 1000,
                    Extract__c = d.category == SAN_FR_Planner.CONTRACTUAL ? C01_TEXT : N01_TEXT));
            }
        }
        update upd;
    }

    private static SAN_FR_GetAllianceDigest.Response call(Id cf, String presentation, Boolean fullSummary) {
        SAN_FR_GetAllianceDigest.Request r = new SAN_FR_GetAllianceDigest.Request();
        r.contractFileId = cf;
        r.presentation = presentation;
        r.fullSummary = fullSummary;
        return SAN_FR_GetAllianceDigest.getDigest(new List<SAN_FR_GetAllianceDigest.Request>{ r })[0];
    }

    private static Integer count(String text, String part) {
        return text.split(Pattern.quote(part), -1).size() - 1;
    }

    // ---------------- tests ----------------

    @IsTest static void fullSummary_isWrittenByCode_andShownInTheCard() {
        SAN_FR_Settings.config = settings(1, 12);   // one chain per section: every section runs in the test
        Contract__c cf = alliance();
        allRead(cf);
        FakeModel model = new FakeModel();
        model.failSections.add(11);
        SAN_FR_Llm.client = model;

        Test.startTest();
        SAN_FR_GetAllianceDigest.Response first = call(cf.Id, SAN_FR_GetAllianceDigest.CARD, true);
        System.assertEquals(SAN_FR_GetAllianceDigest.SUMMARY_CARD, first.status, first.message);
        System.assertEquals('WRITING', first.summaryCard.state);
        System.assertEquals(0, first.summaryCard.sectionsDone);
        System.assertEquals(null, first.contractualDigest, 'No digest for the agent: the card shows the summary');
        System.assert(first.message.contains('card below'), first.message);
        System.assertEquals(13, [SELECT COUNT() FROM SAN_FR_Summary_Part__c]);
        call(cf.Id, SAN_FR_GetAllianceDigest.CARD, true);   // asked again while writing: the build is not started twice
        System.assertEquals(13, [SELECT COUNT() FROM SAN_FR_Summary_Part__c]);
        Test.stopTest();   // the 12 sections are written; the last one writes the summary

        System.assertEquals(12, model.writerCalls);
        SAN_FR_Summary_Part__c whole = [SELECT Status__c, Markdown__c, Html__c FROM SAN_FR_Summary_Part__c WHERE Section__c = 0];
        System.assertEquals('READY', whole.Status__c);
        String md = whole.Markdown__c;
        System.assert(md.contains('### 📄 Alliance Summary · ' + cf.Name), md.left(300));
        System.assert(md.contains('**Documents:** 2 read in full'), md.left(600));
        System.assert(md.contains('- **C01 Main Agreement.pdf** · Original Contract · 10 Aug 2022'), md);
        // The model's facts, checked by code.
        System.assert(md.contains('- **Contract term or duration:** The Agreement lasts five (5) years from 10 August 2022.\n  Source: C01 Main Agreement, cl. 14.1, cl. 14.2'), md);
        System.assert(!md.contains('not specified'), 'A sentence that says something is missing is never a fact');
        System.assert(!md.contains('unknown document'), 'A fact without a known source is never shown');
        System.assert(md.contains('⚠️ **Conflict · Contract term or duration:** C01 gives five (5) years'), md);
        System.assert(!md.contains('Not an item of this section'), md);
        System.assert(md.contains('Source: C01 Main Agreement, cl. 8.2 · MyAlliance, Details'), md);
        System.assert(md.contains('🔶 **Amended:** C01 replaced the joint filing'), md);
        // Items the model left out but the reader filed a line under are found ("when in doubt, it is found").
        System.assert(md.contains('- **Mutual termination rights - bankruptcy or insolvency:** Either party may terminate if the other becomes insolvent\n  Source: C01 Main Agreement, cl. 14.3'), md);
        System.assert(md.contains('- **Consent requirements for assignment:** The Licensee shall not assign'), md);
        // Section 11 failed after every attempt: written from the reader's lines only.
        System.assert(md.contains('This section was written from the reader\'s lines only'), md);
        System.assert(md.contains('- **Dispute escalation procedure:** Disputes are first referred to the Steering Committee'), md);
        // Shared item written once.
        System.assert(md.contains('- **Patent and trademark management:** see section 3.'), md);
        // Exactly one block per section, with exact counts.
        System.assertEquals(12, count(md, '🔍 **Not found in the documents (') + count(md, '✅ _All '));
        System.assert(md.contains('🔍 **Not found in the documents (8 of 10 items)**'), 'Section 9: 9.1 and 9.4 found, 8 missing: ' + md);
        System.assert(md.contains('- ❌ Renewal or extension provisions: _not in the documents_'), md);
        // Also read = documents not cited (computed).
        String also = md.substringAfter('📎 Also read');
        System.assert(also.substringBefore('🚫').contains('N01 JSC minutes.pdf'), also);
        System.assert(!also.substringBefore('🚫').contains('C01'), also);
        System.assert(md.contains('**Items found in the documents:** 6 of 85'), md.left(800));
        System.assert(whole.Html__c.contains('<h4>'), whole.Html__c.left(300));
        System.assert(!whole.Html__c.contains('<script'), 'Escaped');

        // The card loads the summary; the agent action returns the READY card without a second build.
        SAN_FR_SummaryController.View v = SAN_FR_SummaryController.poll(cf.Id);
        System.assertEquals('READY', v.card.state);
        System.assertEquals(12, v.card.sectionsDone);
        System.assertEquals(md, v.markdown);
        System.assert(v.html.startsWith('<h3>'), v.html.left(100));
        SAN_FR_GetAllianceDigest.Response again = call(cf.Id, SAN_FR_GetAllianceDigest.CARD, true);
        System.assertEquals('READY', again.summaryCard.state);
        System.assertEquals(13, [SELECT COUNT() FROM SAN_FR_Summary_Part__c]);
        // A question (not the full summary) gets the digest, as in version 2.
        SAN_FR_GetAllianceDigest.Response q = call(cf.Id, SAN_FR_GetAllianceDigest.CARD, false);
        System.assertEquals('COMPLETE', q.status);
        System.assert(q.itemIndex.contains('9.4 Mutual termination rights - bankruptcy or insolvency: C01 (tag)'), q.itemIndex);
    }

    @IsTest static void whileReading_theCardShowsProgress_thenStartsTheWriting() {
        SAN_FR_Settings.config = settings(3, 6);
        Contract__c cf = alliance();
        SAN_FR_Llm.client = new FakeModel();

        Test.startTest();
        SAN_FR_GetAllianceDigest.Response first = call(cf.Id, SAN_FR_GetAllianceDigest.CARD, true);
        System.assertEquals('PREPARING', first.status);
        System.assertEquals('READING', first.summaryCard.state);
        System.assertEquals(2, first.summaryCard.partsTotal);
        System.assert(first.message.contains('Please stay in this chat'), first.message);
        System.assert(!first.message.contains('pop-up'), first.message);
        System.assertEquals(null, first.readingCard, 'One card only');
        SAN_FR_GetAllianceDigest.Response question = call(cf.Id, SAN_FR_GetAllianceDigest.CARD, false);
        System.assertEquals('PREPARING', question.status);
        System.assertEquals(null, question.summaryCard, 'A question while reading: the reading card and the pop-up, as in version 2');
        System.assertEquals('READING', question.readingCard.state);
        System.assert(question.message.contains('pop-up'), question.message);

        SAN_FR_SummaryController.View reading = SAN_FR_SummaryController.poll(cf.Id);
        System.assertEquals('READING', reading.card.state);
        System.assertEquals(null, reading.html);
        System.assertNotEquals(null, [SELECT Chat_Watch_At__c FROM SAN_FR_Read_Request__c LIMIT 1].Chat_Watch_At__c, 'The card is watched');
        System.assertEquals(1, SAN_FR_ReadyController.getInbox().waiting);
        Test.stopTest();   // the reader runs

        System.assertEquals('NOTIFIED', [SELECT Status__c FROM SAN_FR_Read_Request__c LIMIT 1].Status__c);
        System.assertEquals(0, SAN_FR_ReadyController.getInbox().ready.size(), 'The card on screen shows it: no pop-up');
        SAN_FR_SummaryController.View writing = SAN_FR_SummaryController.poll(cf.Id);
        System.assertEquals('WRITING', writing.card.state);
        System.assertEquals(null, writing.html);
        System.assertEquals(13, [SELECT COUNT() FROM SAN_FR_Summary_Part__c]);
        System.assertEquals(1, [SELECT COUNT() FROM SAN_FR_Summary_Part__c WHERE Status__c = 'WRITING' AND Section__c = 0]);
    }

    @IsTest static void stalledBuild_resumes_andNewDocuments_makeItStale() {
        SAN_FR_Settings.config = settings(3, 6);
        Contract__c cf = alliance();
        allRead(cf);
        SAN_FR_Llm.client = new FakeModel();
        String key = SAN_FR_SummaryService.buildKey(cf.Id);
        SAN_FR_SummaryService.start(cf.Id, key);
        SAN_FR_SummaryService.start(cf.Id, key);   // started twice at once: each record is created once
        System.assertEquals(13, [SELECT COUNT() FROM SAN_FR_Summary_Part__c WHERE Build_Key__c = :key]);

        // Nothing moved for 20 minutes: the build is started again where it stopped.
        Datetime old = Datetime.now().addMinutes(-20);
        List<SAN_FR_Summary_Part__c> parts = [SELECT Id FROM SAN_FR_Summary_Part__c WHERE Build_Key__c = :key];
        for (SAN_FR_Summary_Part__c p : parts) { p.Queued_At__c = old; }
        update parts;
        SAN_FR_SummaryCard c = SAN_FR_SummaryService.cardFor(cf, 2, true);
        System.assertEquals('WRITING', c.state);
        System.assert(c.message.contains('0 of 12 sections'), c.message);
        System.assertEquals(0, [SELECT COUNT() FROM SAN_FR_Summary_Part__c WHERE Build_Key__c = :key AND Section__c > 0 AND Queued_At__c < :Datetime.now().addMinutes(-10)]);

        // A new document is filed and not read yet: no model call, the build is dropped.
        SAN_FR_Doc_Extract__c x = [SELECT Id FROM SAN_FR_Doc_Extract__c LIMIT 1];
        x.Status__c = 'QUEUED';
        update x;
        Id section1 = [SELECT Id FROM SAN_FR_Summary_Part__c WHERE Build_Key__c = :key AND Section__c = 1].Id;
        System.assertEquals(false, SAN_FR_SummaryJob.writeSection(cf.Id, key, section1));
        System.assertEquals('STALE', [SELECT Status__c FROM SAN_FR_Summary_Part__c WHERE Part_Key__c = :key + '|0'].Status__c);
        SAN_FR_SummaryService.View v = SAN_FR_SummaryService.view(cf, 2, true, true);
        System.assertEquals('STALE', v.card.state);
        System.assert(v.card.message.contains('Ask the agent again'), v.card.message);
        System.assertEquals(null, v.html);
    }

    @IsTest static void checks_andHelpers() {
        Map<String, List<SAN_FR_Items.Evidence>> ev = SAN_FR_Items.evidence(9, new List<String>{ 'C01' }, new Map<String, String>{ 'C01' => C01_TEXT });
        System.assertEquals(SAN_FR_Items.TAG, ev.get('9.4')[0].kind);
        try { SAN_FR_SummaryBuilder.check(9, 'not json', ev, new Set<String>{ 'C01' }); System.assert(false, 'Invalid JSON is retried'); }
        catch (Exception e) { System.assert(true); }
        try { SAN_FR_SummaryBuilder.check(9, '[1, 2]', ev, new Set<String>{ 'C01' }); System.assert(false, 'Not an object'); }
        catch (SAN_FR_SummaryBuilder.BuilderException e) { System.assert(true); }
        SAN_FR_SummaryBuilder.SectionResult sr = SAN_FR_SummaryBuilder.check(9, SECTION_9, ev, new Set<String>{ 'C01' });
        System.assertEquals(10, sr.items.size(), 'Every item of the section is answered');
        System.assertEquals(1, sr.items[0].facts.size());
        System.assertEquals(1, sr.conflicts.size());
        // Contract wording is a fact; only sentences about the documents ("not specified", "do not mention") are dropped.
        String negJson = '{"items":[{"code":"9.2","found":true,"facts":['
            + '{"text":"The licence does not include the right to sublicense.","sources":[{"doc":"C01","ref":"cl. 3"}]},'
            + '{"text":"The documents do not mention a renewal.","sources":[{"doc":"C01","ref":""}]},'
            + '{"text":"The renewal is not specified.","sources":[{"doc":"C01","ref":""}]}]}]}';
        List<SAN_FR_SummaryBuilder.Fact> kept = SAN_FR_SummaryBuilder.check(9, negJson, ev, new Set<String>{ 'C01' }).items[1].facts;
        System.assertEquals(1, kept.size(), kept);
        System.assertEquals('The licence does not include the right to sublicense.', kept[0].text);
        SAN_FR_SummaryBuilder.SectionResult ro = SAN_FR_SummaryBuilder.readerOnly(9, ev);
        System.assert(ro.readerOnly);
        System.assertEquals('cl. 14.3', ro.items[3].facts[0].sources[0].ref);
        System.assertEquals('{"a":1}', SAN_FR_SummaryBuilder.stripFences('```json\n{"a":1}\n```'));
        System.assertEquals('Main Agreement', SAN_FR_SummaryBuilder.shortTitle('Main Agreement.pdf'));
        System.assertEquals('', SAN_FR_SummaryBuilder.shortTitle(null));
        System.assertEquals('Patent and trademark management', SAN_FR_SummaryBuilder.label('Patent and trademark management (roles)'));

        // Exact numbers: digits put back from the document's own words; a period no fact gives is added word for word.
        SAN_FR_SummaryBuilder.ItemResult ir = new SAN_FR_SummaryBuilder.ItemResult();
        SAN_FR_SummaryBuilder.Fact f = new SAN_FR_SummaryBuilder.Fact();
        f.text = 'The breach must continue for sixty days for non-payment, with ninety days’ notice; two Parties sign.';
        ir.facts.add(f);
        SAN_FR_Items.Evidence cure = new SAN_FR_Items.Evidence();
        cure.docId = 'C02'; cure.kind = SAN_FR_Items.TAG;
        cure.text = 'If such breach has continued for (a) sixty (60) days for non-payment, or (b) ninety (90) days otherwise [cl. 20.2.5]';
        SAN_FR_Items.Evidence review = new SAN_FR_Items.Evidence();
        review.docId = 'C02'; review.kind = SAN_FR_Items.TAG;
        review.text = 'Sanofi provides its comments within thirty (30) Business Days from receipt [cl. 15.6.2]';
        List<SAN_FR_Items.Evidence> lines = new List<SAN_FR_Items.Evidence>{ cure, review };
        SAN_FR_SummaryBuilder.restoreNumbers(ir, lines);
        System.assert(f.text.contains('sixty (60) days for non-payment'), f.text);
        System.assert(f.text.contains('ninety (90) days’ notice'), f.text);
        System.assert(f.text.contains('two Parties'), 'Only before a period or a percentage: ' + f.text);
        SAN_FR_SummaryBuilder.keepPeriods(ir, lines);
        System.assertEquals(2, ir.facts.size(), 'The 30 Business Days line is added, the cure line is not');
        System.assertEquals('Sanofi provides its comments within thirty (30) Business Days from receipt', ir.facts[1].text);
        System.assertEquals('cl. 15.6.2', ir.facts[1].sources[0].ref);

        // A change is never dropped: a termination letter filed under the item is cited there.
        SAN_FR_GetAllianceDigest.Response dd = new SAN_FR_GetAllianceDigest.Response();
        dd.docLines = new List<SAN_FR_GetAllianceDigest.DocLine>();
        for (List<String> pair : new List<List<String>>{ new List<String>{ 'C01', 'Original Contract' },
                new List<String>{ 'C02', 'Termination Agreement / letter' }, new List<String>{ 'N01', 'Notice' } }) {
            SAN_FR_GetAllianceDigest.DocLine dl = new SAN_FR_GetAllianceDigest.DocLine();
            dl.id = pair[0]; dl.docType = pair[1];
            dd.docLines.add(dl);
        }
        Set<String> changes = SAN_FR_SummaryBuilder.changeDocs(dd);
        System.assertEquals(new Set<String>{ 'C02' }, changes);
        SAN_FR_SummaryBuilder.ItemResult term = new SAN_FR_SummaryBuilder.ItemResult();
        SAN_FR_SummaryBuilder.Fact general = new SAN_FR_SummaryBuilder.Fact();
        general.text = 'Sanofi may terminate for convenience on ninety (90) days notice.';
        SAN_FR_SummaryBuilder.Source src = new SAN_FR_SummaryBuilder.Source();
        src.doc = 'C01'; src.ref = 'cl. 20.2.1';
        general.sources.add(src);
        term.facts.add(general);
        SAN_FR_Items.Evidence t1 = new SAN_FR_Items.Evidence();
        t1.docId = 'C01'; t1.kind = SAN_FR_Items.TAG; t1.text = 'Sanofi may terminate for convenience [cl. 20.2.1]';
        SAN_FR_Items.Evidence t2 = new SAN_FR_Items.Evidence();
        t2.docId = 'C02'; t2.kind = SAN_FR_Items.TAG;
        t2.text = 'Sanofi has elected to terminate the Agreement solely with respect to the Collaboration Target cRAF, for convenience. [p. 1]';
        SAN_FR_SummaryBuilder.keepChanges(term, new List<SAN_FR_Items.Evidence>{ t1, t2 }, changes);
        System.assertEquals(2, term.facts.size());
        System.assertEquals('C02', term.facts[1].sources[0].doc);
        System.assertEquals('p. 1', term.facts[1].sources[0].ref);
        SAN_FR_SummaryBuilder.keepChanges(term, new List<SAN_FR_Items.Evidence>{ t1, t2 }, changes);
        System.assertEquals(2, term.facts.size(), 'Already cited: nothing added');

        SAN_FR_ReadingCard ready = SAN_FR_ReadingCard.build('a0A000000000001', 'MAC1', 'Alliance', 3, 4, 4, null);
        System.assertEquals('WRITING', SAN_FR_SummaryCard.reading(ready).state);
        SAN_FR_SummaryCard w = SAN_FR_SummaryCard.written('a0A000000000001', 'MAC1', 'Alliance', 3, 5, false);
        System.assertEquals(5, w.sectionsDone);
        System.assertEquals('READY', SAN_FR_SummaryCard.written('a0A000000000001', 'MAC1', 'Alliance', 3, 5, true).state);
        try { SAN_FR_SummaryController.poll('not an id'); System.assert(false, 'Bad id must fail'); }
        catch (AuraHandledException e) { System.assert(true); }
        new SAN_FR_SummaryJob(null, null, null).execute(null);
    }
}
