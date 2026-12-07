/**
 * Full Read Alliance Summary: decides WHAT must be read.
 * - The files come from CRM in the user's permissions (WITH USER_MODE): a user never gets text of a file they cannot see.
 * - Each file with text in the search index is cut into parts of at most PartChars characters (whole chunks).
 * - One SAN_FR_Doc_Extract__c per part; existing parts (same file version, same cut, same reading instructions) are reused.
 * The extract store is written and read only by SAN_FR_* code, always filtered by the files the user can see.
 */
public without sharing class SAN_FR_Planner {

    public static final String CONTRACTUAL = 'Contractual';
    public static final String OTHER = 'Other';

    public class Doc {
        public String versionId;
        public String title;
        public String extension;
        public String docType;
        public String category;
        public Boolean original = false;
        public Date docDate;
        public Integer sourceChars = 0;
        public List<SAN_FR_Doc_Extract__c> parts = new List<SAN_FR_Doc_Extract__c>();
        public Boolean hasText() { return !parts.isEmpty(); }
    }

    public class Plan {
        public Contract__c contractFile;
        public List<Doc> docs = new List<Doc>();
    }

    /** Null when the Contract File does not exist or the user cannot open it. */
    public static Plan plan(Id contractFileId) {
        List<Contract__c> cfs = [SELECT Id, Name, Alliance_Name__c FROM Contract__c WHERE Id = :contractFileId WITH USER_MODE LIMIT 1];
        if (cfs.isEmpty()) { return null; }
        Plan p = new Plan();
        p.contractFile = cfs[0];

        String category = SAN_FR_Settings.get().ContractualCategory__c;
        Set<String> originalTypes = SAN_FR_Settings.originalTypes();
        Map<String, Doc> byVersion = new Map<String, Doc>();
        for (ContentDocumentLink link : [
            SELECT ContentDocument.Title, ContentDocument.FileExtension, ContentDocument.LatestPublishedVersionId,
                   ContentDocument.LatestPublishedVersion.File_Type__c, ContentDocument.LatestPublishedVersion.Document_Type__c,
                   ContentDocument.LatestPublishedVersion.Effective_Date__c, ContentDocument.LatestPublishedVersion.Document_Date__c
            FROM ContentDocumentLink
            WHERE LinkedEntityId = :contractFileId
            WITH USER_MODE
        ]) {
            ContentVersion cv = link.ContentDocument.LatestPublishedVersion;
            if (cv == null || link.ContentDocument.LatestPublishedVersionId == null) { continue; }
            Doc d = new Doc();
            d.versionId = String.valueOf(link.ContentDocument.LatestPublishedVersionId);
            d.title = link.ContentDocument.Title;
            d.extension = link.ContentDocument.FileExtension;
            d.docType = cv.Document_Type__c;
            d.category = String.isNotBlank(category) && cv.File_Type__c == category ? CONTRACTUAL : OTHER;
            d.original = d.category == CONTRACTUAL && cv.Document_Type__c != null && originalTypes.contains(cv.Document_Type__c.toLowerCase());
            d.docDate = cv.Effective_Date__c != null ? cv.Effective_Date__c : cv.Document_Date__c;
            byVersion.put(d.versionId, d);
        }
        p.docs.addAll(byVersion.values());
        if (byVersion.isEmpty()) { return p; }

        // Cut every file into parts from its real chunks (read only, Data 360).
        Map<String, List<SAN_FR_Data360.ChunkSize>> sizes = SAN_FR_Data360.chunkSizes(contractFileId, byVersion.keySet());
        Integer maxPart = SAN_FR_Settings.partChars();
        Map<String, SAN_FR_Doc_Extract__c> planned = new Map<String, SAN_FR_Doc_Extract__c>();
        for (Doc d : p.docs) {
            List<SAN_FR_Data360.ChunkSize> cs = sizes.get(d.versionId);
            if (cs == null || cs.isEmpty()) { continue; }
            List<List<SAN_FR_Data360.ChunkSize>> groups = new List<List<SAN_FR_Data360.ChunkSize>>();
            List<SAN_FR_Data360.ChunkSize> current = new List<SAN_FR_Data360.ChunkSize>();
            Integer used = 0;
            for (SAN_FR_Data360.ChunkSize c : cs) {
                if (!current.isEmpty() && used + c.length > maxPart) { groups.add(current); current = new List<SAN_FR_Data360.ChunkSize>(); used = 0; }
                current.add(c); used += c.length; d.sourceChars += c.length;
            }
            if (!current.isEmpty()) { groups.add(current); }
            for (Integer i = 0; i < groups.size(); i++) {
                List<SAN_FR_Data360.ChunkSize> g = groups[i];
                Integer chars = 0; for (SAN_FR_Data360.ChunkSize c : g) { chars += c.length; }
                Integer seqFrom = g[0].sequence, seqTo = g[g.size() - 1].sequence;
                SAN_FR_Doc_Extract__c x = new SAN_FR_Doc_Extract__c(
                    Contract_File_Id__c = contractFileId, Content_Version_Id__c = d.versionId,
                    Part_Key__c = (d.versionId + '|' + (i + 1) + '|' + groups.size() + '|' + seqFrom + '-' + seqTo + '|' + chars
                        + '|p' + SAN_FR_ExtractJob.PROMPT_VERSION).left(120),
                    Part_No__c = i + 1, Part_Count__c = groups.size(), Seq_From__c = seqFrom, Seq_To__c = seqTo,
                    Title__c = d.title == null ? null : d.title.left(255), Document_Type__c = d.docType == null ? null : d.docType.left(255),
                    Category__c = d.category, Doc_Date__c = d.docDate, Source_Chars__c = chars, Status__c = 'PENDING', Attempts__c = 0);
                planned.put(x.Part_Key__c, x);
                d.parts.add(x);
            }
        }

        // Reuse what was already read for the same file version and the same cut.
        if (!planned.isEmpty()) {
            Map<String, SAN_FR_Doc_Extract__c> existing = new Map<String, SAN_FR_Doc_Extract__c>();
            for (SAN_FR_Doc_Extract__c x : [
                SELECT Id, Part_Key__c, Status__c, Extract__c, Error__c, Attempts__c, Queued_At__c, Read_Ms__c, Part_No__c, Part_Count__c,
                       Seq_From__c, Seq_To__c, Source_Chars__c, Content_Version_Id__c, Contract_File_Id__c, Title__c, Document_Type__c,
                       Category__c, Doc_Date__c
                FROM SAN_FR_Doc_Extract__c WHERE Part_Key__c IN :planned.keySet()
            ]) { existing.put(x.Part_Key__c, x); }
            List<SAN_FR_Doc_Extract__c> toInsert = new List<SAN_FR_Doc_Extract__c>();
            for (Doc d : p.docs) {
                for (Integer i = 0; i < d.parts.size(); i++) {
                    SAN_FR_Doc_Extract__c x = d.parts[i];
                    if (existing.containsKey(x.Part_Key__c)) { d.parts[i] = existing.get(x.Part_Key__c); }
                    else { toInsert.add(x); }
                }
            }
            if (!toInsert.isEmpty()) { insert toInsert; }
        }
        return p;
    }
}
