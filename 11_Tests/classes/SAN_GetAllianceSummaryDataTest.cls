@IsTest
private class SAN_GetAllianceSummaryDataTest {

    private static Id rtId(String devName) {
        Schema.RecordTypeInfo i = Schema.SObjectType.Contract__c.getRecordTypeInfosByDeveloperName().get(devName);
        return i == null ? null : i.getRecordTypeId();
    }

    private static Team__c team;

    // Contract__c requires Contract_Title__c and Team_In_Charge__c in this org.
    private static Contract__c make(String name) {
        return make(name, 'Commercial_R_D');
    }

    private static Contract__c make(String name, String rtDevName) {
        if (team == null) { team = new Team__c(); insert team; }
        return new Contract__c(Alliance_Name__c = name, RecordTypeId = rtId(rtDevName),
                               Contract_Title__c = 'SAN test title', Team_In_Charge__c = team.Id);
    }

    private static SAN_GetAllianceSummaryData.Response run(String term, Id currentId) {
        SAN_GetAllianceSummaryData.Request r = new SAN_GetAllianceSummaryData.Request();
        r.searchTerm = term;
        r.currentContractFileId = currentId;
        return SAN_GetAllianceSummaryData.getData(new List<SAN_GetAllianceSummaryData.Request>{ r })[0];
    }

    @IsTest static void noInput_noResult() {
        System.assertEquals('NO_RESULT', run(null, null).outcome);
        System.assertEquals('NO_RESULT', run('   ', null).outcome);
    }

    @IsTest static void oneMatch_returnsDataBlocks() {
        Contract__c c = make('Northwind Bio Oncology');
        insert c;
        insert new Key_Events__c(Contract_File__c = c.Id, Date_of_Event__c = Date.today(), Topic__c = 'Topic Alpha');

        SAN_GetAllianceSummaryData.Response res = run('northwind', null);
        System.assertEquals('SUCCESS', res.outcome);
        System.assertEquals(c.Id, (Id) res.contractFileId);
        System.assertEquals('Northwind Bio Oncology', res.allianceName);
        System.assert(res.allianceData.contains('## DETAILS'));
        System.assert(res.allianceData.contains('## ACTIVITIES'));
        System.assert(res.allianceData.contains('Topic Alpha'), 'Key event inside the window is returned');
        System.assert(res.allianceData.contains('Not found'), 'Empty tabs say Not found');
    }

    @IsTest static void allWordsMustMatch_anyOrder() {
        insert make('Northwind Bio Oncology Co-development');
        System.assertEquals('SUCCESS', run('oncology northwind', null).outcome);
        System.assertEquals('NO_RESULT', run('northwind cardiology', null).outcome);
    }

    @IsTest static void codeSearch_andCurrentRecord() {
        Contract__c c = make('Orion Pharma');
        insert c;
        String code = [SELECT Name FROM Contract__c WHERE Id = :c.Id].Name;
        System.assertEquals('SUCCESS', run(code, null).outcome);
        System.assertEquals('SUCCESS', run(null, c.Id).outcome);
    }

    @IsTest static void severalMatches_listAndNoData() {
        insert new List<Contract__c>{ make('Northwind Bio Oncology'), make('Northwind Bio Licensing') };
        SAN_GetAllianceSummaryData.Response res = run('Northwind', null);
        System.assertEquals('VALIDATION_REQUIRED', res.outcome);
        System.assert(res.matchesDisplay.startsWith('1. '));
        System.assertEquals(null, res.allianceData, 'No data until one alliance is chosen');
    }

    // Agent v6 sends the open record as text; bad values ("", "null", a code, another object's Id) must not fail the call.
    @IsTest static void currentRecordText_validUsed_invalidIgnored() {
        Contract__c c = make('Vega Therapeutics');
        insert c;
        for (String bad : new List<String>{ '', 'null', 'MAC31251', '   ', UserInfo.getUserId() }) {
            SAN_GetAllianceSummaryData.Request r = new SAN_GetAllianceSummaryData.Request();
            r.currentRecordId = bad;
            System.assertEquals('NO_RESULT', SAN_GetAllianceSummaryData.getData(new List<SAN_GetAllianceSummaryData.Request>{ r })[0].outcome, 'Ignored: ' + bad);
        }
        SAN_GetAllianceSummaryData.Request ok = new SAN_GetAllianceSummaryData.Request();
        ok.currentRecordId = String.valueOf(c.Id);
        SAN_GetAllianceSummaryData.Response res = SAN_GetAllianceSummaryData.getData(new List<SAN_GetAllianceSummaryData.Request>{ ok })[0];
        System.assertEquals('SUCCESS', res.outcome);
        System.assertEquals(c.Id, (Id) res.contractFileId);
        ok.currentRecordId = String.valueOf(c.Id).substring(0, 15);
        System.assertEquals('SUCCESS', SAN_GetAllianceSummaryData.getData(new List<SAN_GetAllianceSummaryData.Request>{ ok })[0].outcome, '15-char Id works');
    }

    @IsTest static void tooManyMatches_askForMoreSpecific() {
        List<Contract__c> many = new List<Contract__c>();
        for (Integer i = 0; i < SAN_GetAllianceSummaryData.MAX_LISTED + 1; i++) { many.add(make('Bulk Alliance ' + i)); }
        insert many;
        SAN_GetAllianceSummaryData.Response res = run('Bulk', null);
        System.assertEquals('VALIDATION_REQUIRED', res.outcome);
        System.assertEquals(null, res.matchesDisplay);
    }

    @IsTest static void noMatch_wildcardsAndQuotesAreSafe() {
        insert make('Northwind Bio');
        System.assertEquals('NO_RESULT', run('zzz', null).outcome);
        System.assertEquals('NO_RESULT', run('%', null).outcome, '% must not match everything');
        System.assertEquals('NO_RESULT', run('O\'Neil', null).outcome, 'Quote must not break the query');
    }

    @IsTest static void otherRecordType_notReturned() {
        Id other = rtId('Pharmacovigilance');
        if (other == null) { return; }
        insert make('PV Only Alliance', 'Pharmacovigilance');
        System.assertEquals('NO_RESULT', run('PV Only', null).outcome);
    }

    @IsTest static void userWithoutAccess_getsNothing() {
        insert make('Private Alliance');
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(Alias = 'sanx', Email = 'sanx@example.com', EmailEncodingKey = 'UTF-8', LastName = 'NoAccess',
            LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', ProfileId = p.Id, TimeZoneSidKey = 'Europe/Paris',
            UserName = 'sanx' + Datetime.now().getTime() + '@example.com');
        insert u;
        System.runAs(u) {
            SAN_GetAllianceSummaryData.Response res = run('Private', null);
            System.assertNotEquals('SUCCESS', res.outcome);
            System.assertEquals(null, res.allianceData);
        }
    }

    @IsTest static void helpers() {
        System.assertEquals(5, SAN_GetAllianceSummaryData.tokenize('a b c d e f g').size());
        System.assertEquals('100\\%\\_', SAN_GetAllianceSummaryData.escapeLike('100%_'));
    }
}