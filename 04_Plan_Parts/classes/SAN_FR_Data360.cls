/**
 * Full Read Alliance Summary: READ-ONLY access to the Data 360 search index chunks (SELECT only).
 * Same index as the existing retriever; nothing in Data 360 is changed.
 */
public inherited sharing class SAN_FR_Data360 {

    // Seam: the only code that calls ConnectApi. Tests replace it (ConnectApi cannot run in tests).
    public interface Gateway { List<List<Object>> query(String sql); }
    @TestVisible private static Gateway gateway = new CdpGateway();

    private class CdpGateway implements Gateway {
        public List<List<Object>> query(String sql) {
            ConnectApi.CdpQueryInput input = new ConnectApi.CdpQueryInput();
            input.sql = sql;
            String space = SAN_FR_Settings.get().DataSpace__c;
            ConnectApi.CdpQueryOutputV2 output = String.isBlank(space)
                ? ConnectApi.CdpQuery.queryAnsiSqlV2(input)
                : ConnectApi.CdpQuery.queryAnsiSqlV2(input, space);
            List<List<Object>> rows = new List<List<Object>>();
            if (output == null || output.data == null) { return rows; }
            for (Object row : output.data) {
                Object parsed = JSON.deserializeUntyped(JSON.serialize(row));
                if (parsed instanceof Map<String, Object>) { parsed = ((Map<String, Object>) parsed).get('rowData'); }
                if (parsed instanceof List<Object>) { rows.add((List<Object>) parsed); }
            }
            return rows;
        }
    }

    public class ChunkSize { public String versionId; public Integer sequence; public Integer length; }
    public class ChunkText { public Integer sequence; public Integer page; public String text; }

    /** Length of every chunk of the given files, ordered by file and sequence. */
    public static Map<String, List<ChunkSize>> chunkSizes(Id contractFileId, Set<String> versionIds) {
        Map<String, List<ChunkSize>> result = new Map<String, List<ChunkSize>>();
        if (versionIds == null || versionIds.isEmpty()) { return result; }
        String sql = 'SELECT SecondarySourceRecordId__c, ChunkSequenceNumber__c, LENGTH(Chunk__c)'
            + ' FROM ' + SAN_FR_Settings.chunkDmo()
            + ' WHERE SourceRecordId__c = ' + quote(contractFileId)
            + ' AND SecondarySourceRecordId__c IN (' + inList(versionIds) + ')'
            + ' ORDER BY SecondarySourceRecordId__c, ChunkSequenceNumber__c LIMIT 50000';
        for (List<Object> row : gateway.query(sql)) {
            if (row == null || row.size() < 3 || row[0] == null || row[1] == null) { continue; }
            ChunkSize c = new ChunkSize();
            c.versionId = String.valueOf(row[0]);
            c.sequence = Decimal.valueOf(String.valueOf(row[1])).intValue();
            c.length = row[2] == null ? 0 : Decimal.valueOf(String.valueOf(row[2])).intValue();
            if (!result.containsKey(c.versionId)) { result.put(c.versionId, new List<ChunkSize>()); }
            result.get(c.versionId).add(c);
        }
        return result;
    }

    /** Text of the chunks seqFrom..seqTo of one file, in reading order, with their page. */
    public static List<ChunkText> chunks(Id contractFileId, String versionId, Integer seqFrom, Integer seqTo) {
        String sql = 'SELECT ChunkSequenceNumber__c, Citations__c, Chunk__c'
            + ' FROM ' + SAN_FR_Settings.chunkDmo()
            + ' WHERE SourceRecordId__c = ' + quote(contractFileId)
            + ' AND SecondarySourceRecordId__c = ' + quote(versionId)
            + ' AND ChunkSequenceNumber__c >= ' + seqFrom + ' AND ChunkSequenceNumber__c <= ' + seqTo
            + ' ORDER BY ChunkSequenceNumber__c LIMIT 50000';
        List<ChunkText> out = new List<ChunkText>();
        for (List<Object> row : gateway.query(sql)) {
            if (row == null || row.size() < 3 || row[2] == null) { continue; }
            ChunkText c = new ChunkText();
            c.sequence = row[0] == null ? null : Decimal.valueOf(String.valueOf(row[0])).intValue();
            c.page = pageOf(row[1]);
            c.text = String.valueOf(row[2]);
            out.add(c);
        }
        return out;
    }

    /** Citations__c looks like {"page_number":"2","type":"pdf"}. */
    @TestVisible private static Integer pageOf(Object citations) {
        try {
            Object p = ((Map<String, Object>) JSON.deserializeUntyped(String.valueOf(citations))).get('page_number');
            return p == null ? null : Integer.valueOf(String.valueOf(p));
        } catch (Exception e) {
            return null;
        }
    }

    private static String quote(String s) { return '\'' + (s == null ? '' : s.replace('\'', '\'\'')) + '\''; }

    private static String inList(Set<String> ids) {
        List<String> quoted = new List<String>();
        for (String s : ids) { quoted.add(quote(s)); }
        return String.join(quoted, ', ');
    }
}
