/**
 * SAN_GetAllianceSummaryData - one agent action for the UC1 Alliance Summary (FS-03).
 *
 * 1. RESOLVE: finds the Contract File (alliance) the user means, by name words, by Contract File code (MAC00000),
 *    or from the Contract File the user has open. Same search rules as SAN_ResolveAlliance (FR-08 to FR-13).
 * 2. READ: when exactly ONE file matches, reads its data (Details, Stakeholders, Executive Summary, Inflection Point,
 *    KRI, Key Events, Assets, Provisions, Activities) and returns it as one labelled text block with sources.
 *
 * Rules followed:
 *  - with sharing + WITH USER_MODE on every query (record access AND field-level security of the running user).
 *  - Parent first: the Contract File is read in user mode before any child, because Activity__c, Key_Events__c and
 *    Asset are Public in this org. No parent row = nothing else is read (FR-02).
 *  - No user text in SOQL: the search query contains constants and bind names only.
 *  - Bulk-safe: no SOQL in loops, 10 queries per call, every query has a LIMIT, output is capped (heap/token safe).
 *  - No DML. Every path returns a response. Exceptions never reach the agent (only a generic message).
 */
public with sharing class SAN_GetAllianceSummaryData {

    public static final String SUCCESS             = 'SUCCESS';
    public static final String VALIDATION_REQUIRED = 'VALIDATION_REQUIRED';
    public static final String NO_RESULT           = 'NO_RESULT';
    public static final String TECHNICAL_ERROR     = 'TECHNICAL_ERROR';

    @TestVisible private static final String  MVP_RECORD_TYPE = 'Commercial_R_D';
    @TestVisible private static final Integer MAX_LISTED      = 10;     // candidates shown to the user
    @TestVisible private static final Integer MAX_TOKENS      = 5;      // words used in the name search
    @TestVisible private static final Integer MAX_ROWS        = 50;     // rows per child tab
    @TestVisible private static final Integer FIELD_CAP       = 1500;   // characters per long text value
    @TestVisible private static final Integer DATA_CAP        = 40000;  // characters in the whole output
    private static final Integer KEY_EVENT_DAYS    = 30;                // "last month" (rolling), FS-03 s.4
    private static final Integer ACTIVITY_MONTHS   = 6;                 // pending activities due in the next 6 months

    // ---------------------------------------------------------------------------------------------
    public class Request {
        @InvocableVariable(label='Alliance Search Term'
            description='Alliance name or part of it (e.g. Northwind), or a Contract File code (e.g. MAC32803). When the user picks one of several alliances, send its Contract File code. Leave empty only when a current Contract File ID is given.'
            required=false)
        public String searchTerm;

        @InvocableVariable(label='Current Contract File ID'
            description='ID of the Contract File the user has open. Used only when no search term is given.'
            required=false)
        public Id currentContractFileId;

        // Text version of the open record, used by agent version 6+. The agent model sometimes fills the record input with
        // "", "null" or a Contract File code; an Id-typed input then fails before Apex runs (HTTP 500, UAT 2 Dec 2026).
        // A text input accepts any value; anything that is not a Contract File Id is ignored.
        @InvocableVariable(label='Current Record ID (text)'
            description='ID of the record the user has open, as text. Used only when no search term is given. Any value that is not a Contract File ID is ignored.'
            required=false)
        public String currentRecordId;
    }

    /** Returns the Contract File Id from the request (Id input first, then the text input), or null if none is valid. */
    @TestVisible
    private static Id currentContractFile(Request req) {
        if (req == null) { return null; }
        if (req.currentContractFileId != null) { return req.currentContractFileId; }
        String raw = req.currentRecordId == null ? '' : req.currentRecordId.trim();
        if (!(raw.length() == 15 || raw.length() == 18) || !raw.isAlphanumeric()) { return null; }
        try {
            Id candidate = Id.valueOf(raw);
            return candidate.getSobjectType() == Contract__c.SObjectType ? candidate : null;
        } catch (Exception e) {
            return null;
        }
    }

    public class Response {
        @InvocableVariable(label='Outcome Status'
            description='SUCCESS, VALIDATION_REQUIRED, NO_RESULT or TECHNICAL_ERROR')
        public String outcome;

        @InvocableVariable(label='Message'
            description='Plain-words explanation of the outcome.')
        public String message;

        @InvocableVariable(label='Contract File ID'
            description='Filled only on SUCCESS.')
        public String contractFileId;

        @InvocableVariable(label='Contract File Code'
            description='Filled only on SUCCESS.')
        public String contractFileNumber;

        @InvocableVariable(label='Alliance Name'
            description='Filled only on SUCCESS.')
        public String allianceName;

        @InvocableVariable(label='Matches (display text)'
            description='Numbered list to show the user when several alliances match (code, name, record type, status). Show it exactly as returned, then ask the user to choose.')
        public String matchesDisplay;

        @InvocableVariable(label='Alliance Data'
            description='All the Contract File data, one block per tab, each starting with "## TAB (source: ...)". Filled only on SUCCESS. Use only this text to write the summary.')
        public String allianceData;
    }

    // ---------------------------------------------------------------------------------------------
    @InvocableMethod(
        label='Get Alliance Summary Data'
        description='Finds the alliance (Contract File) the user means and, when exactly one matches, returns its data (details, stakeholders, executive summary, inflection point, KRI, key events, assets, provisions, activities) for the alliance summary.'
        category='Sano Agentforce'
    )
    public static List<Response> getData(List<Request> requests) {
        List<Response> responses = new List<Response>();
        for (Request req : requests) {
            responses.add(handle(req));
        }
        return responses;
    }

    // ---------------------------------------------------------------------------------------------
    // 1. RESOLVE
    // ---------------------------------------------------------------------------------------------
    private static Response handle(Request req) {
        Response res = new Response();
        res.contractFileId = '';
        res.contractFileNumber = '';
        res.allianceName = '';
        try {
            List<Contract__c> hits;
            if (req != null && String.isNotBlank(req.searchTerm)) {
                hits = search(req.searchTerm);
            } else if (currentContractFile(req) != null) {
                Id openId = currentContractFile(req);
                hits = [
                    SELECT Id, Name, Alliance_Name__c, RecordType.Name, Status__c
                    FROM Contract__c
                    WHERE Id = :openId AND RecordType.DeveloperName = :MVP_RECORD_TYPE
                    WITH USER_MODE
                    LIMIT 1
                ];
            } else {
                res.outcome = NO_RESULT;
                res.message = 'No alliance name or Contract File code was provided.';
                return res;
            }

            Integer n = hits.size();
            if (n == 0) {
                // FR-11: same wording whether it does not exist or the user cannot open it.
                res.outcome = NO_RESULT;
                res.message = 'No alliance found with that name among those you can access.';
            } else if (n > MAX_LISTED) {
                res.outcome = VALIDATION_REQUIRED;
                res.message = 'More than ' + MAX_LISTED + ' alliances match. Ask the user for a more specific name or the Contract File code.';
            } else if (n > 1) {
                res.outcome = VALIDATION_REQUIRED;
                res.message = 'Found ' + n + ' alliances. Show the list and ask the user to choose one (then call again with the chosen Contract File code).';
                List<String> lines = new List<String>();
                Integer pos = 1;
                for (Contract__c c : hits) {
                    lines.add(pos + '. ' + nvl(c.Name) + ' | ' + nvl(c.Alliance_Name__c) + ' | ' + nvl(c.RecordType.Name) + ' | ' + nvl(c.Status__c));
                    pos++;
                }
                res.matchesDisplay = String.join(lines, '\n');
            } else {
                readContext(res, hits[0].Id);   // 2. READ
            }
        } catch (Exception e) {
            // Type only: the message can expose field names, and data must never reach the logs (NFR-04).
            System.debug(LoggingLevel.ERROR, 'SAN_GetAllianceSummaryData ' + e.getTypeName());
            res.outcome = TECHNICAL_ERROR;
            res.message = 'A technical error occurred while reading the alliance. Nothing was changed.';
        }
        return res;
    }

    /** Alliances whose name contains ALL the words typed (any order), or whose code equals the term. */
    @TestVisible
    private static List<Contract__c> search(String rawTerm) {
        String term = rawTerm.trim();
        Map<String, Object> binds = new Map<String, Object>{ 'exactTerm' => term, 'rt' => MVP_RECORD_TYPE };

        List<String> conditions = new List<String>();
        Integer i = 0;
        for (String token : tokenize(term)) {
            binds.put('w' + i, '%' + escapeLike(token) + '%');
            conditions.add('Alliance_Name__c LIKE :w' + i);
            i++;
        }
        String nameClause = conditions.isEmpty() ? 'Alliance_Name__c = :exactTerm' : String.join(conditions, ' AND ');

        String soql = 'SELECT Id, Name, Alliance_Name__c, RecordType.Name, Status__c FROM Contract__c '
                    + 'WHERE RecordType.DeveloperName = :rt AND ((' + nameClause + ') OR Name = :exactTerm) '
                    + 'ORDER BY Name ASC LIMIT ' + (MAX_LISTED + 1);
        return (List<Contract__c>) Database.queryWithBinds(soql, binds, AccessLevel.USER_MODE);
    }

    // ---------------------------------------------------------------------------------------------
    // 2. READ (parent first, then children by the verified Id)
    // ---------------------------------------------------------------------------------------------
    private static void readContext(Response res, Id fileId) {
        List<Contract__c> rows = [
            SELECT Id, Name, Alliance_Name__c, RecordType.Name, Status__c, Sub_Status__c, Relation_Type__c,
                   Contract_Types__c, Primary_External_Entity__c, List_of_External_Entities__c,
                   List_of_Internal_Entities__c, List_of_Territories__c, Scope__c, Currency__c,
                   Effective_Date__c, Effective_Signature_Date__c, End_Date__c, Expiration_Date__c,
                   Termination_Date__c, Termination_Reason__c, Notice_Period__c, Period_In__c,
                   Renewal__c, Renewal_Comment__c, Executive_Summary__c, Executive_Summary_Date__c,
                   Commercial_Assessment_Status__c, Commercial_Risk_Information__c,
                   Contract_Assessment_Status__c, Contract_Risk_Information__c,
                   Manufacturing_Assessment_Status__c, Manufacturing_Risk_Information__c,
                   Relationship_Assessment_Status__c, Relationship_Risk_Information__c,
                   Technical_Assessment_Status__c, Technical_Risk_Information__c,
                   KRI_Comment__c, KRI_Last_Updated_On__c
            FROM Contract__c
            WHERE Id = :fileId
            WITH USER_MODE
            LIMIT 1
        ];
        if (rows.isEmpty()) {   // parent not readable: stop, read nothing else (FR-02)
            res.outcome = NO_RESULT;
            res.message = 'No alliance found with that name among those you can access.';
            return;
        }
        Contract__c c = rows[0];

        List<String> out = new List<String>();
        for (String tab : new List<String>{ 'Details', 'Stakeholders', 'Executive Summary', 'Inflection Point',
                                            'KRI', 'Key Events', 'Assets', 'Provisions', 'Activities' }) {
            List<String> lines;
            try {
                lines = section(tab, c);
            } catch (Exception e) {   // e.g. no field-level access on this tab: only this tab is lost
                System.debug(LoggingLevel.ERROR, 'SAN_GetAllianceSummaryData tab ' + tab + ' ' + e.getTypeName());
                lines = new List<String>{ 'NO ACCESS to this tab' };
            }
            out.add('## ' + tab.toUpperCase() + ' (source: MyAlliance > ' + tab + ')');
            out.add(lines.isEmpty() ? 'Not found' : String.join(lines, '\n'));
        }

        String data = String.join(out, '\n');
        if (data.length() > DATA_CAP) {
            data = data.left(DATA_CAP) + '\n[TRUNCATED: output size limit reached. Say the summary is partial.]';
        }
        res.outcome = SUCCESS;
        res.message = 'Found 1 alliance: ' + nvl(c.Name) + ' | ' + nvl(c.Alliance_Name__c) + '.';
        res.contractFileId = c.Id;
        res.contractFileNumber = c.Name;
        res.allianceName = c.Alliance_Name__c;
        res.allianceData = data;
    }

    private static List<String> section(String tab, Contract__c c) {
        List<String> l = new List<String>();
        switch on tab {
            when 'Details' {
                add(l, 'Contract File code', c.Name);
                add(l, 'Alliance name', c.Alliance_Name__c);
                add(l, 'Record type', c.RecordType.Name);
                add(l, 'Status', c.Status__c);
                add(l, 'Sub status', c.Sub_Status__c);
                add(l, 'Relation type', c.Relation_Type__c);
                add(l, 'Contract types', c.Contract_Types__c);
                add(l, 'Primary external entity', c.Primary_External_Entity__c);
                add(l, 'External entities', c.List_of_External_Entities__c);
                add(l, 'Internal entities', c.List_of_Internal_Entities__c);
                add(l, 'Territories', c.List_of_Territories__c);
                add(l, 'Scope', c.Scope__c);
                add(l, 'Currency', c.Currency__c);
                add(l, 'Effective date', c.Effective_Date__c);
                add(l, 'Signature date', c.Effective_Signature_Date__c);
                add(l, 'End date', c.End_Date__c);
                add(l, 'Expiration date', c.Expiration_Date__c);
                add(l, 'Termination date', c.Termination_Date__c);
                add(l, 'Termination reason', c.Termination_Reason__c);
                add(l, 'Notice period', c.Notice_Period__c == null ? null : c.Notice_Period__c + ' ' + nvl(c.Period_In__c));
                add(l, 'Renewal', c.Renewal__c);
                add(l, 'Renewal comment', c.Renewal_Comment__c);
            }
            when 'Stakeholders' {
                for (Stakeholder__c s : [
                        SELECT User_Name__c, Title__c, is_Primary__c FROM Stakeholder__c
                        WHERE Contract_File__c = :c.Id WITH USER_MODE
                        ORDER BY is_Primary__c DESC, User_Name__c LIMIT :MAX_ROWS]) {
                    l.add('- ' + nvl(s.User_Name__c) + ' | Title: ' + nvl(s.Title__c) + (s.is_Primary__c ? ' | Primary' : ''));
                }
            }
            when 'Executive Summary' {   // most recent only (FS-03 s.4); falls back to the Contract File field
                List<Executive_Summary__c> es = [
                    SELECT Executive_Summary_Date__c, Executive_Summary__c FROM Executive_Summary__c
                    WHERE Contract_File__c = :c.Id WITH USER_MODE
                    ORDER BY Executive_Summary_Date__c DESC NULLS LAST LIMIT 1];
                if (!es.isEmpty()) {
                    add(l, 'Date', es[0].Executive_Summary_Date__c);
                    add(l, 'Executive summary', es[0].Executive_Summary__c);
                } else {
                    add(l, 'Date', c.Executive_Summary_Date__c);
                    add(l, 'Executive summary', c.Executive_Summary__c);
                }
            }
            when 'Inflection Point' {    // most recent only
                for (Inflection_Point__c ip : [
                        SELECT Inflection_Point_Date__c, Inflection_Point__c FROM Inflection_Point__c
                        WHERE Contract_File__c = :c.Id WITH USER_MODE
                        ORDER BY Inflection_Point_Date__c DESC NULLS LAST LIMIT 1]) {
                    add(l, 'Date', ip.Inflection_Point_Date__c);
                    add(l, 'Inflection point', ip.Inflection_Point__c);
                }
            }
            when 'KRI' {                 // current values = most recent update
                add(l, 'Last updated on', c.KRI_Last_Updated_On__c);
                add(l, 'Commercial status', c.Commercial_Assessment_Status__c);
                add(l, 'Commercial risk', c.Commercial_Risk_Information__c);
                add(l, 'Contract status', c.Contract_Assessment_Status__c);
                add(l, 'Contract risk', c.Contract_Risk_Information__c);
                add(l, 'Manufacturing status', c.Manufacturing_Assessment_Status__c);
                add(l, 'Manufacturing risk', c.Manufacturing_Risk_Information__c);
                add(l, 'Relationship status', c.Relationship_Assessment_Status__c);
                add(l, 'Relationship risk', c.Relationship_Risk_Information__c);
                add(l, 'Technical status', c.Technical_Assessment_Status__c);
                add(l, 'Technical risk', c.Technical_Risk_Information__c);
                add(l, 'KRI comment', c.KRI_Comment__c);
            }
            when 'Key Events' {          // last month, rolling window
                Date fromDate = Date.today().addDays(-KEY_EVENT_DAYS);
                for (Key_Events__c k : [
                        SELECT Date_of_Event__c, Topic__c, Partner_s_Position__c, Sanofi_s_Ideal_Outcome__c, Next_Steps__c
                        FROM Key_Events__c
                        WHERE Contract_File__c = :c.Id AND Date_of_Event__c >= :fromDate WITH USER_MODE
                        ORDER BY Date_of_Event__c DESC LIMIT :MAX_ROWS]) {
                    l.add('- ' + nvl(String.valueOf(k.Date_of_Event__c)) + ' | Topic: ' + clip(k.Topic__c)
                        + ' | Partner position: ' + clip(k.Partner_s_Position__c)
                        + ' | Sanofi ideal outcome: ' + clip(k.Sanofi_s_Ideal_Outcome__c)
                        + ' | Next steps: ' + clip(k.Next_Steps__c));
                }
            }
            when 'Assets' {              // active only, with active asset details
                Map<Id, Asset> assets = new Map<Id, Asset>([
                    SELECT Id, Name, Status, Trademark__c, Pharmaceutical_Form__c FROM Asset
                    WHERE Contract_File__c = :c.Id AND Active__c = true WITH USER_MODE LIMIT :MAX_ROWS]);
                Map<Id, List<String>> details = new Map<Id, List<String>>();
                if (!assets.isEmpty()) {
                    Set<Id> ids = assets.keySet();
                    for (AssetDetail__c d : [
                            SELECT Asset__c, Lifecycle__c, GBU_TA__c, Anticipated_End_of_Phase__c, Original_Plan_End_Date__c
                            FROM AssetDetail__c WHERE Asset__c IN :ids AND Active__c = true WITH USER_MODE LIMIT :MAX_ROWS]) {
                        if (!details.containsKey(d.Asset__c)) { details.put(d.Asset__c, new List<String>()); }
                        details.get(d.Asset__c).add('    - Lifecycle: ' + nvl(d.Lifecycle__c) + ' | GBU/TA: ' + nvl(d.GBU_TA__c)
                            + ' | Anticipated end of phase: ' + nvl(String.valueOf(d.Anticipated_End_of_Phase__c))
                            + ' | Original plan end: ' + nvl(String.valueOf(d.Original_Plan_End_Date__c)));
                    }
                }
                for (Asset a : assets.values()) {
                    l.add('- ' + nvl(a.Name) + ' | Status: ' + nvl(a.Status) + ' | Trademark: ' + nvl(a.Trademark__c)
                        + ' | Form: ' + nvl(a.Pharmaceutical_Form__c));
                    if (details.containsKey(a.Id)) { l.addAll(details.get(a.Id)); }
                }
            }
            when 'Provisions' {          // status Standby (FS-03 s.4)
                for (Provision__c p : [
                        SELECT Name, Provision_Type__c, ProvisionSubtype__c, ProvisionNature__c, ProvisionContents__c
                        FROM Provision__c
                        WHERE Contract_File__c = :c.Id AND ProvisionStatus__c = 'Standby' WITH USER_MODE
                        ORDER BY Provision_Type__c, Name LIMIT :MAX_ROWS]) {
                    l.add('- ' + nvl(p.Name) + ' | Type: ' + nvl(p.Provision_Type__c) + ' | Subtype: ' + nvl(p.ProvisionSubtype__c)
                        + ' | Nature: ' + nvl(p.ProvisionNature__c) + ' | Content: ' + clip(p.ProvisionContents__c));
                }
            }
            when 'Activities' {          // pending, due within the next 6 months
                Date today = Date.today();
                Date toDate = today.addMonths(ACTIVITY_MONTHS);
                for (Activity__c a : [
                        SELECT Activity_Type__c, Activity_Sub_Type__c, Description__c, Due_On__c FROM Activity__c
                        WHERE Contract_File__c = :c.Id AND Status__c = 'Pending'
                          AND Due_On__c >= :today AND Due_On__c <= :toDate WITH USER_MODE
                        ORDER BY Due_On__c ASC LIMIT :MAX_ROWS]) {
                    l.add('- Due ' + nvl(String.valueOf(a.Due_On__c)) + ' | ' + nvl(a.Activity_Type__c) + ' / '
                        + nvl(a.Activity_Sub_Type__c) + ' | ' + clip(a.Description__c));
                }
            }
        }
        return l;
    }

    // ---------------------------------------------------------------------------------------------
    // Helpers
    // ---------------------------------------------------------------------------------------------
    private static void add(List<String> l, String label, Object value) {
        if (value != null && String.isNotBlank(String.valueOf(value))) {
            l.add('- ' + label + ': ' + clip(String.valueOf(value)));
        }
    }

    private static String clip(String s) {
        if (String.isBlank(s)) { return '-'; }
        return s.length() > FIELD_CAP ? s.left(FIELD_CAP) + '...' : s;
    }

    private static String nvl(String s) {
        return String.isBlank(s) ? '-' : s;
    }

    @TestVisible
    private static List<String> tokenize(String term) {
        List<String> tokens = new List<String>();
        for (String t : term.split('\\s+')) {
            if (String.isNotBlank(t)) {
                tokens.add(t);
                if (tokens.size() == MAX_TOKENS) { break; }
            }
        }
        return tokens;
    }

    // Escape LIKE wildcards so "%" or "_" typed by the user cannot match everything.
    @TestVisible
    private static String escapeLike(String s) {
        return s.replace('\\', '\\\\').replace('%', '\\%').replace('_', '\\_');
    }
}