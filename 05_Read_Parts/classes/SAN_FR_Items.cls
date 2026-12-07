/**
 * Full Read Alliance Summary (v2): the checklist of the 12 sections (85 items, FS structure) and the ITEM INDEX.
 * The reader tags every fact with the code of the item it answers ("- [9.4] ..."). This class reads those tags (and, as a
 * safety net, a few keywords for the items most often missed) and lists, for each item, the documents that speak about it.
 * The agent may mark an item "not found" only when this index says NONE: the decision is taken by code, not by the model.
 */
public inherited sharing class SAN_FR_Items {

    public class Item {
        public String code;
        public Integer section;
        public String name;
        public List<String> keywords;   // lower case; "a+b" = a and b on the same line
        Item(String code, String name, List<String> keywords) {
            this.code = code; this.name = name; this.keywords = keywords == null ? new List<String>() : keywords;
            this.section = Integer.valueOf(code.substringBefore('.'));
        }
    }

    public static final List<String> SECTIONS = new List<String>{ '',
        'Contract Overview', 'Grants, Licenses & Rights', 'Intellectual Property & Ownership', 'Restrictions & Key Obligations',
        'Governance & Decision-Making', 'Allocation of Roles & Responsibilities', 'Financial Terms', 'Confidentiality & Publications',
        'Term, Renewal & Termination', 'Assignment & Change of Control', 'Dispute Resolution & Governing Law', 'Key Risks & Unusual Provisions' };

    public static final List<Item> ITEMS = new List<Item>{
        new Item('1.1', 'Title', null),
        new Item('1.2', 'Parties', null),
        new Item('1.3', 'Effective date', null),
        new Item('1.4', 'Contract type', null),
        new Item('1.5', 'Relationship type', new List<String>{ 'joint venture', 'independent contractor', 'partnership+not', 'relationship of the parties', 'agency+not' }),
        new Item('1.6', 'Purpose and scope of the agreement', null),
        new Item('2.1', 'Assigned, transferred or acquired rights', new List<String>{ 'hereby assign', 'shall assign', 'transfer of ownership', 'hereby transfer' }),
        new Item('2.2', 'Licensed rights, including exclusivity level', new List<String>{ 'licen+grant', 'licen+exclusive', 'no licen' }),
        new Item('2.3', 'Upstream licenses and dependencies on third-party rights', new List<String>{ 'third party licen', 'third-party licen', 'in-licen', 'upstream', 'third party right', 'third-party right', 'third party ip', 'third-party ip', 'third party intellectual', 'third-party intellectual' }),
        new Item('2.4', 'Sublicensing rights and restrictions', new List<String>{ 'sublicen', 'sub-licen' }),
        new Item('2.5', 'Retained rights', new List<String>{ 'retain' }),
        new Item('2.6', 'Development rights', new List<String>{ 'right to develop', 'development right', 'develop+right', 'develop+may not' }),
        new Item('2.7', 'Manufacturing rights', new List<String>{ 'right to manufacture', 'manufactur+right' }),
        new Item('2.8', 'Commercialization rights', new List<String>{ 'commerciali+right', 'right to commerciali', 'commerciali+may not', 'exploit+right' }),
        new Item('2.9', 'Rights to data', new List<String>{ 'data+right', 'data+access', 'data+use' }),
        new Item('3.1', 'Background or pre-existing IP and ownership', new List<String>{ 'background', 'pre-existing', 'preexisting' }),
        new Item('3.2', 'New or foreground IP and ownership', new List<String>{ 'foreground', 'arising ip', 'results+own', 'invention+own' }),
        new Item('3.3', 'Improvements and ownership', new List<String>{ 'improvement' }),
        new Item('3.4', 'Patent and trademark management', new List<String>{ 'prosecut', 'patent application', 'patent filing', 'trademark' }),
        new Item('3.5', 'IP rights granted or retained by each party', null),
        new Item('3.6', 'Rights to data and other results generated under the agreement', new List<String>{ 'results+own', 'data+own' }),
        new Item('4.1', 'Exclusivity provisions', new List<String>{ 'exclusivity', ' exclusive licen', 'exclusive basis', ' exclusive right', 'exclusively' }),
        new Item('4.2', 'Non-compete provisions', new List<String>{ 'non-compet', 'not compete', 'competing product', 'competitive product', 'compete with' }),
        new Item('4.3', 'Dependencies on other agreements', new List<String>{ 'subject to the grant agreement', 'master agreement', 'framework agreement', 'depend+agreement' }),
        new Item('4.4', 'Diligence obligations, including CRE and non-shelving', new List<String>{ 'diligen', 'commercially reasonable effort', 'reasonable efforts', 'shelv' }),
        new Item('4.5', 'Other material restrictions or obligations', new List<String>{ 'liabil', 'indemn' }),
        new Item('4.6', 'Important contractual deadlines or time-limited obligations', null),
        new Item('5.1', 'Governance bodies and committees', new List<String>{ 'committee', 'steering', 'general assembly', 'board' }),
        new Item('5.2', 'Composition and responsibilities of governance bodies', null),
        new Item('5.3', 'Decision-making and voting mechanisms', new List<String>{ 'vote', 'voting', 'unanim', 'majority', 'consensus' }),
        new Item('5.4', 'Escalation mechanisms', new List<String>{ 'escalat' }),
        new Item('5.5', 'Alliance Manager provisions', new List<String>{ 'alliance manager', 'project manager', 'point of contact', 'notices+address' }),
        new Item('5.6', 'Reporting obligations (financial, development, commercialization)', new List<String>{ 'report+shall', 'report+within', 'periodic report' }),
        new Item('5.7', 'Audit rights (financial and other)', new List<String>{ 'audit' }),
        new Item('6.1', 'Research', null),
        new Item('6.2', 'Development', null),
        new Item('6.3', 'Regulatory activities - interactions with regulatory authorities', new List<String>{ 'regulatory authorit', 'health authorit' }),
        new Item('6.4', 'Regulatory activities - preparation and submission of regulatory filings', new List<String>{ 'regulatory filing', 'regulatory submission', 'dossier' }),
        new Item('6.5', 'Regulatory activities - ownership or holding of regulatory approvals', new List<String>{ 'regulatory approval', 'marketing authori', 'ind holder', 'sponsor of' }),
        new Item('6.6', 'Patent and trademark management (roles)', new List<String>{ 'prosecut', 'patent application' }),
        new Item('6.7', 'Manufacturing', new List<String>{ 'manufactur', 'supply' }),
        new Item('6.8', 'Commercialization', new List<String>{ 'commerciali' }),
        new Item('6.9', 'Other material responsibilities', null),
        new Item('7.1', 'Upfront payments', new List<String>{ 'upfront', 'up-front', 'signature fee', 'upon execution', 'prefinancing', 'pre-financing' }),
        new Item('7.2', 'Equity investments', new List<String>{ 'equity', 'shares+purchase' }),
        new Item('7.3', 'Milestone payments', new List<String>{ 'milestone' }),
        new Item('7.4', 'Conditional or time-limited milestones', new List<String>{ 'milestone+if', 'milestone+within', 'milestone+condition' }),
        new Item('7.5', 'Royalties - rates and sales tiers', new List<String>{ 'royalt' }),
        new Item('7.6', 'Royalties - anti-stacking provisions', new List<String>{ 'stacking', 'third party royalt', 'third-party royalt', 'third-party+deduct', 'third party+deduct', 'third-party+offset', 'third party+offset', 'royalt+floor', 'royalt+credit+third' }),
        new Item('7.7', 'Royalties - reductions for absence or expiry of patent protection', new List<String>{ 'royalt+valid claim', 'royalt+patent' }),
        new Item('7.8', 'Royalties - reductions following generic or biosimilar entry', new List<String>{ 'generic', 'biosimilar' }),
        new Item('7.9', 'Royalties - other adjustments or reductions', new List<String>{ 'royalt+reduc' }),
        new Item('7.10', 'Cost sharing', new List<String>{ 'cost shar', 'share+cost', 'bear+cost', 'own cost', 'own expense' }),
        new Item('7.11', 'Profit sharing', new List<String>{ 'profit shar', 'share of profit', 'net profit', 'profit split' }),
        new Item('7.12', 'Fees', new List<String>{ ' fee' }),
        new Item('7.13', 'Reimbursements', new List<String>{ 'reimburs', 'refund', 'repay' }),
        new Item('7.14', 'Other payment obligations and payment mechanisms', new List<String>{ 'invoice', 'payment+days', 'payable' }),
        new Item('8.1', 'Confidentiality obligations', new List<String>{ 'confidential' }),
        new Item('8.2', 'Permitted disclosures and exceptions', new List<String>{ 'confidential+except', 'confidential+not apply', 'permitted disclos' }),
        new Item('8.3', 'Duration or survival of confidentiality', new List<String>{ 'confidential+year', 'confidential+surviv' }),
        new Item('8.4', 'Publication rights', new List<String>{ 'publication', 'publish', 'disseminat' }),
        new Item('8.5', 'Publication review, approval or delay mechanisms', new List<String>{ 'publication+days', 'publish+days', 'disseminat+days', 'publication+review', 'publication+delay' }),
        new Item('9.1', 'Contract term or duration', new List<String>{ 'term of this', 'shall remain in force', 'shall expire', 'duration' }),
        new Item('9.2', 'Renewal or extension provisions', new List<String>{ 'renew', 'extension', 'extend the term', 'extended term' }),
        new Item('9.3', 'Mutual termination rights - material breach', new List<String>{ 'material breach', 'breach+terminat', 'cure' }),
        new Item('9.4', 'Mutual termination rights - bankruptcy or insolvency', new List<String>{ 'bankrupt', 'insolven', 'winding', 'receivership', 'arrangement with creditors', 'liquidator' }),
        new Item('9.5', 'Mutual termination rights - other specified events', new List<String>{ 'terminat+event', 'terminat+if' }),
        new Item('9.6', 'Unilateral termination rights, including for convenience', new List<String>{ 'for convenience', 'without cause', 'any reason+terminat', 'unilateral' }),
        new Item('9.7', 'Notice periods and material termination deadlines', new List<String>{ 'terminat+notice', 'terminat+days' }),
        new Item('9.8', 'Termination consequences', new List<String>{ 'effect of terminat', 'consequence+terminat', 'upon terminat', 'upon expir', 'following terminat' }),
        new Item('9.9', 'Survival or termination of licenses and other rights', new List<String>{ 'surviv' }),
        new Item('9.10', 'Continuing obligations after termination', new List<String>{ 'surviv', 'after terminat', 'after expir' }),
        new Item('10.1', 'Assignment rights and restrictions', new List<String>{ 'assign+agreement', 'assign+rights', 'transfer+agreement', 'transfer its rights' }),
        new Item('10.2', 'Consent requirements for assignment', new List<String>{ 'assign+consent', 'transfer+consent' }),
        new Item('10.3', 'Change-of-control provisions', new List<String>{ 'change of control', 'change in control', 'change of ownership', 'change in ownership' }),
        new Item('10.4', 'Rights or consequences triggered by a change of control', new List<String>{ 'change of control', 'change in control' }),
        new Item('11.1', 'Dispute escalation procedure', new List<String>{ 'dispute+escalat', 'dispute+refer', 'amicabl' }),
        new Item('11.2', 'Arbitration provisions', new List<String>{ 'arbitra' }),
        new Item('11.3', 'Court or jurisdiction provisions', new List<String>{ 'jurisdiction', 'courts of' }),
        new Item('11.4', 'Governing law', new List<String>{ 'governed by', 'governing law', 'laws of' }),
        new Item('12.1', 'Provisions that deviate from typical arrangements', null),
        new Item('12.2', 'Significant restrictions or dependencies', null),
        new Item('12.3', 'Unusual rights granted to either party', null),
        new Item('12.4', 'Material obligations with significant consequences', null),
        new Item('12.5', 'Critical deadlines or conditions that could cause loss of rights, payments or termination', new List<String>{ 'suspen', 'forfeit', 'no-go', 'no go', 'shall lapse', 'rights terminate' })
    };

    /** The checklist as given to the reader: "1.1 Title · 1.2 Parties · ...", one line per section. */
    public static String checklist() {
        List<String> lines = new List<String>();
        Integer current = 0; List<String> row = new List<String>();
        for (Item i : ITEMS) {
            if (i.section != current) {
                if (!row.isEmpty()) { lines.add(String.join(row, ' · ')); }
                row = new List<String>{ i.section + ' ' + SECTIONS[i.section] + ':' };
                current = i.section;
            }
            row.add(i.code + ' ' + i.name);
        }
        if (!row.isEmpty()) { lines.add(String.join(row, ' · ')); }
        return String.join(lines, '\n').replace(': · ', ': ');
    }

    public class Hit {
        public String docId;
        public Boolean tagged;      // the reader filed this fact under the item (line with at most BROAD_TAGS - 1 codes)
        public Boolean broad = false; // the line carries BROAD_TAGS codes or more (e.g. a list of work packages): weak evidence
        public String evidence;
        public String keyword;
    }

    /** A fact line tagged with this many items or more is weak evidence for each of them. */
    private static final Integer BROAD_TAGS = 3;

    public class Result {
        public String text;
        public Integer itemsWithEvidence = 0;
        public Integer itemsTotal = ITEMS.size();
        public Map<String, List<Hit>> hitsByCode = new Map<String, List<Hit>>();
    }

    private static final Integer MAX_HITS = 3;
    private static final Integer EVIDENCE_CHARS = 220;

    /**
     * Builds the item index from the extracts. docIds gives the order (C-IDs then N-IDs); textByDoc the extract of each.
     * Tagged lines come first; keyword hits are added only for documents that have no tagged line for the item.
     */
    public static Result index(List<String> docIds, Map<String, String> textByDoc) {
        Result r = new Result();
        Map<String, Item> byCode = new Map<String, Item>();
        for (Item i : ITEMS) { byCode.put(i.code, i); r.hitsByCode.put(i.code, new List<Hit>()); }

        Map<String, Set<String>> taggedDocs = new Map<String, Set<String>>(), broadDocs = new Map<String, Set<String>>();
        for (Item i : ITEMS) { taggedDocs.put(i.code, new Set<String>()); broadDocs.put(i.code, new Set<String>()); }

        for (String docId : docIds) {
            String text = textByDoc.get(docId);
            if (String.isBlank(text)) { continue; }
            List<String> lines = text.split('\n');
            // 1) tags: a precise tag (one or two codes) is strong evidence; a line with many codes is weak ("broad tag").
            //    One strong hit per item and document; a broad hit only when the document has no strong one.
            Map<String, Hit> broadHit = new Map<String, Hit>();
            for (String raw : lines) {
                TagLine t = parse(raw);
                Boolean isBroad = t.codes.size() >= BROAD_TAGS;
                for (String code : t.codes) {
                    if (!byCode.containsKey(code) || taggedDocs.get(code).contains(docId)) { continue; }
                    Hit h = new Hit(); h.docId = docId; h.evidence = t.body.abbreviate(EVIDENCE_CHARS);
                    if (isBroad) {
                        if (!broadHit.containsKey(code)) { h.tagged = false; h.broad = true; broadHit.put(code, h); }
                        continue;
                    }
                    h.tagged = true;
                    taggedDocs.get(code).add(docId);
                    r.hitsByCode.get(code).add(h);
                }
            }
            for (String code : broadHit.keySet()) {
                if (taggedDocs.get(code).contains(docId)) { continue; }
                broadDocs.get(code).add(docId);
                r.hitsByCode.get(code).add(broadHit.get(code));
            }
            // 2) keywords (safety net), only where the reader did not tag the item in this document.
            //    Searched in the whole lower-case text (native indexOf), then the line around the hit is taken: fast on long extracts.
            String low = text.toLowerCase();
            String src = low.length() == text.length() ? text : low;
            for (Item i : ITEMS) {
                if (i.keywords.isEmpty() || taggedDocs.get(i.code).contains(docId) || broadDocs.get(i.code).contains(docId)) { continue; }
                for (String rule : i.keywords) {
                    Integer lineStart = find(low, rule);
                    if (lineStart < 0) { continue; }
                    Integer lineEnd = low.indexOf('\n', lineStart);
                    Hit h = new Hit(); h.docId = docId; h.tagged = false; h.keyword = rule;
                    h.evidence = parse(src.substring(lineStart, lineEnd < 0 ? src.length() : lineEnd)).body.abbreviate(EVIDENCE_CHARS);
                    r.hitsByCode.get(i.code).add(h);
                    break;
                }
            }
        }

        List<String> out = new List<String>{
            'ITEM INDEX (computed by code from the extracts). One line per item of the 12 sections: the documents that speak about it, '
            + 'with the first words of the fact. "tag" = the reader filed this fact under this item (strong evidence); "broad tag" = the fact '
            + 'is filed under many items at once (weak evidence); "keyword" = a word of the item was found in the line. Read "broad tag" and '
            + '"keyword" lines before using them. NONE = no document speaks about the item.' };
        Integer current = 0;
        for (Item i : ITEMS) {
            if (i.section != current) {
                current = i.section;
                Integer withEvidence = 0, total = 0;
                for (Item j : ITEMS) { if (j.section == current) { total++; if (!r.hitsByCode.get(j.code).isEmpty()) { withEvidence++; } } }
                out.add('');
                out.add('§' + current + ' ' + SECTIONS[current] + ': ' + withEvidence + ' of ' + total + ' items have document evidence');
            }
            List<Hit> hits = sortHits(r.hitsByCode.get(i.code));
            if (hits.isEmpty()) { out.add(i.code + ' ' + i.name + ': NONE'); continue; }
            r.itemsWithEvidence++;
            List<String> parts = new List<String>();
            for (Integer k = 0; k < hits.size() && k < MAX_HITS; k++) {
                Hit h = hits[k];
                String kind = h.tagged ? ' (tag)' : (h.broad ? ' (broad tag)' : ' (keyword "' + h.keyword.replace('+', ' … ') + '")');
                parts.add(h.docId + kind + ' «' + h.evidence + '»');
            }
            Set<String> others = new Set<String>();
            for (Integer k = MAX_HITS; k < hits.size(); k++) { others.add(hits[k].docId); }
            out.add(i.code + ' ' + i.name + ': ' + String.join(parts, ' · ')
                + (others.isEmpty() ? '' : ' · also in ' + String.join(new List<String>(others), ', ')));
        }
        r.text = String.join(out, '\n');
        return r;
    }

    // ---------------- version 4: the evidence of one section, for the section writer (SAN_FR_SummaryBuilder) ----------------

    /** One line of an extract that speaks about an item: TAG (filed under the item), WEAK (broad tag or keyword only). */
    public class Evidence {
        public String docId;
        public String kind;
        public String text;
    }

    public static final String TAG = 'TAG';
    public static final String WEAK = 'WEAK';
    private static final Integer EVIDENCE_LINE_CHARS = 1500;
    private static final Integer MAX_TAG_LINES = 30;
    private static final Integer MAX_WEAK_LINES = 6;

    /** The items of one section, in order. */
    public static List<Item> itemsOf(Integer section) {
        List<Item> out = new List<Item>();
        for (Item i : ITEMS) { if (i.section == section) { out.add(i); } }
        return out;
    }

    /**
     * For each item of the section: every line the reader filed under it (TAG, documents in the given order, at most
     * MAX_TAG_LINES), then weak lines (broad tags, keyword hits in documents with no tag for the item, at most MAX_WEAK_LINES).
     */
    public static Map<String, List<Evidence>> evidence(Integer section, List<String> docIds, Map<String, String> textByDoc) {
        Map<String, List<Evidence>> tags = new Map<String, List<Evidence>>(), weakLines = new Map<String, List<Evidence>>();
        List<Item> items = itemsOf(section);
        for (Item i : items) { tags.put(i.code, new List<Evidence>()); weakLines.put(i.code, new List<Evidence>()); }
        for (String docId : docIds) {
            String text = textByDoc.get(docId);
            if (String.isBlank(text)) { continue; }
            Set<String> taggedHere = new Set<String>();
            for (String raw : text.split('\n')) {
                TagLine t = parse(raw);
                if (t.codes.isEmpty() || String.isBlank(t.body)) { continue; }
                Boolean isBroad = t.codes.size() >= BROAD_TAGS;
                for (String code : t.codes) {
                    if (!tags.containsKey(code)) { continue; }
                    List<Evidence> target = isBroad ? weakLines.get(code) : tags.get(code);
                    if (target.size() >= (isBroad ? MAX_WEAK_LINES : MAX_TAG_LINES)) { continue; }
                    target.add(line(docId, isBroad ? WEAK : TAG, t.body));
                    if (!isBroad) { taggedHere.add(code); }
                }
            }
            String low = text.toLowerCase();
            String src = low.length() == text.length() ? text : low;
            for (Item i : items) {
                if (taggedHere.contains(i.code) || weakLines.get(i.code).size() >= MAX_WEAK_LINES) { continue; }
                for (String rule : i.keywords) {
                    Integer lineStart = find(low, rule);
                    if (lineStart < 0) { continue; }
                    Integer lineEnd = low.indexOf('\n', lineStart);
                    weakLines.get(i.code).add(line(docId, WEAK, parse(src.substring(lineStart, lineEnd < 0 ? src.length() : lineEnd)).body));
                    break;
                }
            }
        }
        Map<String, List<Evidence>> out = new Map<String, List<Evidence>>();
        for (Item i : items) {
            List<Evidence> all = new List<Evidence>(tags.get(i.code));
            all.addAll(weakLines.get(i.code));
            out.put(i.code, all);
        }
        return out;
    }

    private static Evidence line(String docId, String kind, String body) {
        Evidence e = new Evidence();
        e.docId = docId; e.kind = kind; e.text = body.abbreviate(EVIDENCE_LINE_CHARS);
        return e;
    }

    /** Tagged first, then broad tags, then keyword hits; inside each group the document order is kept. */
    private static List<Hit> sortHits(List<Hit> hits) {
        List<Hit> out = new List<Hit>();
        for (Hit h : hits) { if (h.tagged) { out.add(h); } }
        for (Hit h : hits) { if (!h.tagged && h.broad) { out.add(h); } }
        for (Hit h : hits) { if (!h.tagged && !h.broad) { out.add(h); } }
        return out;
    }

    @TestVisible
    private class TagLine { public List<String> codes = new List<String>(); public String body = ''; }

    /** "- [9.3][9.7] Either party may terminate ... [cl. 14.2]" -> codes 9.3, 9.7 and the text after the tags. */
    @TestVisible
    private static TagLine parse(String raw) {
        TagLine t = new TagLine();
        String s = raw == null ? '' : raw.trim();
        while (s.startsWith('-') || s.startsWith('*') || s.startsWith('•')) { s = s.substring(1).trim(); }
        while (s.startsWith('[')) {
            Integer close = s.indexOf(']');
            if (close < 0) { break; }
            String inside = s.substring(1, close);
            Boolean found = false;
            for (String c : inside.split('[,;/ ]+')) {
                String code = c.trim();
                if (isCode(code)) { t.codes.add(code); found = true; }
            }
            if (!found && !inside.trim().equalsIgnoreCase('0') && !inside.trim().equalsIgnoreCase('S')) { break; }
            s = s.substring(close + 1).trim();
        }
        t.body = s;
        return t;
    }

    private static Boolean isCode(String s) {
        if (String.isBlank(s) || !s.contains('.')) { return false; }
        String a = s.substringBefore('.'), b = s.substringAfter('.');
        return a.isNumeric() && b.isNumeric() && a.length() <= 2 && b.length() <= 2;
    }

    /**
     * Start of the first line of the lower-case text that contains every part of the rule ("a+b" = a and b on the same line),
     * or -1. At most 60 occurrences of the first part are checked.
     */
    @TestVisible
    private static Integer find(String low, String rule) {
        List<String> parts = rule.split('\\+');
        for (String p : parts) { if (!low.contains(p)) { return -1; } }
        Integer fromIndex = 0, seen = 0;
        while (seen < 60) {
            Integer at = low.indexOf(parts[0], fromIndex);
            if (at < 0) { return -1; }
            Integer s = low.lastIndexOf('\n', at) + 1;
            Integer e = low.indexOf('\n', at);
            if (e < 0) { e = low.length(); }
            String line = low.substring(s, e);
            Boolean all = !line.trim().startsWith('#');   // headings ("### 9 Term, Renewal & Termination") are not facts
            for (Integer k = 1; k < parts.size() && all; k++) { if (!line.contains(parts[k])) { all = false; } }
            if (all) { return s; }
            fromIndex = e + 1; seen++;
            if (fromIndex >= low.length()) { return -1; }
        }
        return -1;
    }
}
