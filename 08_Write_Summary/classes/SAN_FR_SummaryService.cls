/**
 * Full Read Alliance Summary, version 4: the build of the summary written by code (SAN_FR_SummaryBuilder).
 * - One build per user, Contract File and set of documents read (Build Key): a user never sees a summary built from
 *   documents or MyAlliance data of another user.
 * - start(): one record per section (1 to 12) and record 0 for the whole summary, then background jobs (SAN_FR_SummaryJob),
 *   one model call per section, retried up to MaxAttempts. The unique Part Key makes sure a build is started once.
 * - sectionFinished(): the job that finishes the last section (row lock on record 0) writes the whole summary.
 * - A build that stopped moving for STALL_MINUTES is started again where it stopped.
 */
public without sharing class SAN_FR_SummaryService {

    public static final String SUMMARY_VERSION = '6';
    public static final String QUEUED = 'QUEUED';
    public static final String DONE = 'DONE';
    public static final String ERROR = 'ERROR';
    public static final String WRITING = 'WRITING';
    public static final String READY = 'READY';
    public static final String STALE = 'STALE';
    private static final Integer STALL_MINUTES = 15;
    private static final Integer FIELD_CHARS = 131072;

    /** Hash of the user, the Contract File and every part read of the files the user can see (current reader version). */
    public static String buildKey(Id contractFileId) {
        List<String> versions = new List<String>();
        for (ContentDocumentLink l : [SELECT ContentDocument.LatestPublishedVersionId FROM ContentDocumentLink
                                      WHERE LinkedEntityId = :contractFileId WITH USER_MODE]) {
            versions.add(String.valueOf(l.ContentDocument.LatestPublishedVersionId));
        }
        String suffix = '%|p' + SAN_FR_ExtractJob.PROMPT_VERSION;
        List<String> keys = new List<String>();
        for (SAN_FR_Doc_Extract__c x : [SELECT Part_Key__c FROM SAN_FR_Doc_Extract__c
                                        WHERE Contract_File_Id__c = :String.valueOf(contractFileId) AND Content_Version_Id__c IN :versions
                                        AND Part_Key__c LIKE :suffix]) {
            keys.add(x.Part_Key__c);
        }
        versions.sort();
        keys.sort();
        String material = UserInfo.getUserId() + '|' + contractFileId + '|s' + SUMMARY_VERSION + '|' + String.join(versions, ',') + '|' + String.join(keys, ',');
        return EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256', Blob.valueOf(material)));
    }

    public class Status {
        public Boolean exists = false;
        public String wholeStatus;
        public Integer sectionsDone = 0;
        public Datetime lastMove;
        public List<SAN_FR_Summary_Part__c> pending = new List<SAN_FR_Summary_Part__c>();
    }

    public static Status status(String key) {
        Status st = new Status();
        Integer maxAttempts = SAN_FR_Settings.maxAttempts();
        for (SAN_FR_Summary_Part__c p : [SELECT Id, Section__c, Status__c, Attempts__c, Queued_At__c FROM SAN_FR_Summary_Part__c
                                         WHERE Build_Key__c = :key]) {
            st.exists = true;
            if (st.lastMove == null || (p.Queued_At__c != null && p.Queued_At__c > st.lastMove)) { st.lastMove = p.Queued_At__c; }
            if (p.Section__c == 0) { st.wholeStatus = p.Status__c; continue; }
            Boolean finished = p.Status__c == DONE || (p.Status__c == ERROR && p.Attempts__c >= maxAttempts);
            if (finished) { st.sectionsDone++; } else { st.pending.add(p); }
        }
        return st;
    }

    public class View {
        public SAN_FR_SummaryCard card;
        public String markdown;
        public String html;
    }

    /** The card of a Contract File whose documents are all read; starts (or resumes) the build when start is true. */
    public static SAN_FR_SummaryCard cardFor(Contract__c cf, Integer documentsTotal, Boolean start) {
        return view(cf, documentsTotal, start, false).card;
    }

    public static View view(Contract__c cf, Integer documentsTotal, Boolean start, Boolean withText) {
        String key = buildKey(cf.Id);
        Status st = status(key);
        if (!st.exists && start) {
            start(cf.Id, key);
        } else if (st.exists && st.wholeStatus != READY && st.wholeStatus != STALE && start) {
            resumeIfStalled(cf.Id, key, st);
        }
        View v = new View();
        Boolean isReady = st.wholeStatus == READY;
        v.card = SAN_FR_SummaryCard.written(String.valueOf(cf.Id), cf.Name, cf.Alliance_Name__c, documentsTotal, st.sectionsDone, isReady);
        if (st.wholeStatus == STALE) {
            v.card.state = STALE;
            v.card.message = 'New documents were filed on ' + cf.Name + ' while the summary was written. Ask the agent again: "Alliance summary for '
                + cf.Name + '".';
        }
        if (isReady && withText) {
            List<SAN_FR_Summary_Part__c> whole = [SELECT Markdown__c, Markdown_More__c, Html__c, Json__c FROM SAN_FR_Summary_Part__c WHERE Part_Key__c = :key + '|0' LIMIT 1];
            if (!whole.isEmpty()) {
                v.markdown = whole[0].Markdown__c + (whole[0].Markdown_More__c == null ? '' : whole[0].Markdown_More__c);
                v.html = whole[0].Html__c + (whole[0].Json__c == null ? '' : whole[0].Json__c);
            }
        }
        return v;
    }

    /** Record 0 (the whole summary) and records 1 to 12 (one per section), then the background jobs. */
    public static void start(Id contractFileId, String key) {
        List<SAN_FR_Summary_Part__c> rows = new List<SAN_FR_Summary_Part__c>();
        for (Integer n = 0; n <= SAN_FR_SummaryCard.SECTIONS; n++) {
            rows.add(new SAN_FR_Summary_Part__c(Contract_File_Id__c = String.valueOf(contractFileId), Build_Key__c = key,
                Part_Key__c = key + '|' + n, Section__c = n, Status__c = n == 0 ? WRITING : QUEUED, Attempts__c = 0,
                Queued_At__c = Datetime.now(), OwnerId = UserInfo.getUserId()));
        }
        // The unique Part Key: when two requests start the same build at once, each section is created (and written) once.
        Database.SaveResult[] saved = Database.insert(rows, false);
        List<Id> sections = new List<Id>();
        for (Integer i = 1; i < rows.size(); i++) { if (saved[i].isSuccess()) { sections.add(rows[i].Id); } }
        enqueue(contractFileId, key, sections);
    }

    private static void resumeIfStalled(Id contractFileId, String key, Status st) {
        if (st.pending.isEmpty() || st.lastMove == null || st.lastMove > Datetime.now().addMinutes(-STALL_MINUTES)) { return; }
        List<Id> ids = new List<Id>();
        for (SAN_FR_Summary_Part__c p : st.pending) { p.Queued_At__c = Datetime.now(); ids.add(p.Id); }
        update st.pending;
        enqueue(contractFileId, key, ids);
    }

    private static void enqueue(Id contractFileId, String key, List<Id> sectionIds) {
        if (sectionIds.isEmpty()) { return; }
        Integer chains = Math.max(1, Math.min(SAN_FR_Settings.parallelJobs(), sectionIds.size()));
        List<List<Id>> lists = new List<List<Id>>();
        for (Integer i = 0; i < chains; i++) { lists.add(new List<Id>()); }
        for (Integer i = 0; i < sectionIds.size(); i++) { lists[Math.mod(i, chains)].add(sectionIds[i]); }
        for (List<Id> l : lists) { System.enqueueJob(new SAN_FR_SummaryJob(contractFileId, key, l)); }
    }

    /**
     * Called after each section. The job that finishes the last one (row lock on record 0) writes the whole summary;
     * a section that failed after every attempt is written from the reader's lines only.
     */
    public static void sectionFinished(Contract__c cf, String key, SAN_FR_GetAllianceDigest.Response d) {
        List<SAN_FR_Summary_Part__c> whole = [SELECT Id, Status__c FROM SAN_FR_Summary_Part__c WHERE Part_Key__c = :key + '|0' FOR UPDATE];
        if (whole.isEmpty() || whole[0].Status__c == READY || whole[0].Status__c == STALE) { return; }
        Integer maxAttempts = SAN_FR_Settings.maxAttempts();
        List<SAN_FR_Summary_Part__c> parts = [SELECT Section__c, Status__c, Attempts__c, Json__c FROM SAN_FR_Summary_Part__c
                                              WHERE Build_Key__c = :key AND Section__c > 0 ORDER BY Section__c];
        if (parts.size() < SAN_FR_SummaryCard.SECTIONS) { return; }
        List<SAN_FR_SummaryBuilder.SectionResult> results = new List<SAN_FR_SummaryBuilder.SectionResult>();
        for (SAN_FR_Summary_Part__c p : parts) {
            Integer n = p.Section__c.intValue();
            if (p.Status__c == DONE && String.isNotBlank(p.Json__c)) {
                results.add((SAN_FR_SummaryBuilder.SectionResult) JSON.deserialize(p.Json__c, SAN_FR_SummaryBuilder.SectionResult.class));
            } else if (p.Status__c == ERROR && p.Attempts__c >= maxAttempts) {
                results.add(SAN_FR_SummaryBuilder.readerOnly(n, SAN_FR_Items.evidence(n, d.extractIds, d.textById)));
            } else {
                return;   // a section is still being written
            }
        }
        SAN_FR_SummaryBuilder.Rendered r = SAN_FR_SummaryBuilder.render(cf, d, results);
        whole[0].Markdown__c = r.markdown.left(FIELD_CHARS);
        whole[0].Markdown_More__c = r.markdown.length() > FIELD_CHARS ? r.markdown.substring(FIELD_CHARS) : null;
        // Record 0 has no section JSON: its JSON field holds the rest of a very long HTML.
        whole[0].Html__c = r.html.left(FIELD_CHARS);
        whole[0].Json__c = r.html.length() > FIELD_CHARS ? r.html.substring(FIELD_CHARS) : null;
        whole[0].Status__c = READY;
        whole[0].Queued_At__c = Datetime.now();
        update whole;
    }

    /** The documents changed while the summary was written: this build is dropped (the user asks again). */
    public static void markStale(String key) {
        List<SAN_FR_Summary_Part__c> whole = [SELECT Id FROM SAN_FR_Summary_Part__c WHERE Part_Key__c = :key + '|0' FOR UPDATE];
        if (whole.isEmpty()) { return; }
        whole[0].Status__c = STALE;
        whole[0].Queued_At__c = Datetime.now();
        update whole;
    }
}
