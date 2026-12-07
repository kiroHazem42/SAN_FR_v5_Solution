/**
 * Full Read Alliance Summary, version 4: background job that writes sections of the summary, one model call per section.
 * A section that fails is tried again later in the same chain (up to MaxAttempts); after the last attempt it is written
 * from the reader's lines only. Order inside one execution: queries, then the model call, then the updates
 * (no database change before a callout).
 */
public without sharing class SAN_FR_SummaryJob implements Queueable, Database.AllowsCallouts {

    private final Id contractFileId;
    private final String buildKey;
    private final List<Id> partIds;

    public SAN_FR_SummaryJob(Id contractFileId, String buildKey, List<Id> partIds) {
        this.contractFileId = contractFileId;
        this.buildKey = buildKey;
        this.partIds = partIds == null ? new List<Id>() : partIds;
    }

    public void execute(QueueableContext ctx) {
        if (partIds.isEmpty()) { return; }
        List<Id> rest = new List<Id>(partIds);
        Id current = rest.remove(0);
        Boolean retry = false;
        try {
            retry = writeSection(contractFileId, buildKey, current);
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'SAN_FR_SummaryJob ' + e.getTypeName() + ' ' + e.getMessage());
        }
        if (retry) { rest.add(current); }
        if (!rest.isEmpty() && !Test.isRunningTest()) {
            if (retry && rest.size() == 1) { System.enqueueJob(new SAN_FR_SummaryJob(contractFileId, buildKey, rest), 1); }
            else { System.enqueueJob(new SAN_FR_SummaryJob(contractFileId, buildKey, rest)); }
        }
    }

    /** Writes one section. Returns true when the model call failed and the section must be tried again. */
    public static Boolean writeSection(Id contractFileId, String key, Id partId) {
        SAN_FR_Summary_Part__c p = [SELECT Id, Section__c, Status__c, Attempts__c FROM SAN_FR_Summary_Part__c WHERE Id = :partId];
        if (p.Status__c == SAN_FR_SummaryService.DONE) { return false; }
        Integer maxAttempts = SAN_FR_Settings.maxAttempts();
        SAN_FR_Planner.Plan plan = SAN_FR_Planner.plan(contractFileId);
        SAN_FR_GetAllianceDigest.Response d = SAN_FR_GetAllianceDigest.completeDigest(plan);
        if (d == null) {
            // A new document is filed and not read yet: no model call; this build is dropped.
            p.Status__c = SAN_FR_SummaryService.ERROR;
            p.Attempts__c = maxAttempts;
            p.Error__c = 'The documents changed while the summary was written.';
            update p;
            SAN_FR_SummaryService.markStale(key);
            return false;
        }
        Integer section = p.Section__c.intValue();
        Map<String, List<SAN_FR_Items.Evidence>> ev = SAN_FR_Items.evidence(section, d.extractIds, d.textById);
        String prompt = SAN_FR_SummaryBuilder.prompt(section, d, ev, allianceData(contractFileId));
        Long t0 = System.currentTimeMillis();
        try {
            String raw = SAN_FR_Llm.generate(SAN_FR_Settings.model(), prompt);
            SAN_FR_SummaryBuilder.SectionResult sr = SAN_FR_SummaryBuilder.check(section, raw, ev, new Set<String>(d.extractIds),
                SAN_FR_SummaryBuilder.changeDocs(d));
            p.Json__c = JSON.serialize(sr);
            p.Status__c = SAN_FR_SummaryService.DONE;
            p.Error__c = null;
        } catch (Exception e) {
            p.Status__c = SAN_FR_SummaryService.ERROR;
            p.Error__c = (e.getTypeName() + ': ' + e.getMessage()).left(255);
        }
        p.Attempts__c = (p.Attempts__c == null ? 0 : p.Attempts__c) + 1;
        p.Ms__c = System.currentTimeMillis() - t0;
        p.Queued_At__c = Datetime.now();
        update p;
        Boolean retry = p.Status__c == SAN_FR_SummaryService.ERROR && p.Attempts__c < maxAttempts;
        if (!retry) { SAN_FR_SummaryService.sectionFinished(plan.contractFile, key, d); }
        return retry;
    }

    /** The MyAlliance data of the Contract File, read in the user's permissions (same action as Find Contract File). */
    private static String allianceData(Id contractFileId) {
        try {
            SAN_GetAllianceSummaryData.Request q = new SAN_GetAllianceSummaryData.Request();
            q.currentContractFileId = contractFileId;
            List<SAN_GetAllianceSummaryData.Response> rs = SAN_GetAllianceSummaryData.getData(new List<SAN_GetAllianceSummaryData.Request>{ q });
            return rs.isEmpty() ? null : rs[0].allianceData;
        } catch (Exception e) {
            return null;   // the summary is still written from the documents
        }
    }
}
