/**
 * Full Read Alliance Summary: the reading progress shown to the user.
 * - In the agent chat: output "readingCard" of Get Alliance Digest, rendered by the LWC sanFrReadingCard
 *   (custom Lightning type c__sanFrReadingCard), which refreshes itself until every document is read.
 * - In the pop-up and the notification: same data.
 */
public class SAN_FR_ReadingCard {
    public static final String READING = 'READING';
    public static final String READY = 'READY';

    @InvocableVariable(label='Contract File ID') @AuraEnabled public String contractFileId;
    @InvocableVariable(label='Contract File code') @AuraEnabled public String contractFileCode;
    @InvocableVariable(label='Alliance name') @AuraEnabled public String allianceName;
    @InvocableVariable(label='State' description='READING or READY') @AuraEnabled public String state;
    @InvocableVariable(label='Parts read') @AuraEnabled public Integer partsDone;
    @InvocableVariable(label='Parts total') @AuraEnabled public Integer partsTotal;
    @InvocableVariable(label='Documents total') @AuraEnabled public Integer documentsTotal;
    @InvocableVariable(label='Percent read') @AuraEnabled public Integer percent;
    @InvocableVariable(label='Minutes left (estimate)') @AuraEnabled public Integer minutesLeft;
    @InvocableVariable(label='Message') @AuraEnabled public String message;
    @InvocableVariable(label='Request to type again') @AuraEnabled public String askAgain;

    private static final Integer DEFAULT_PART_MS = 12000;

    public static SAN_FR_ReadingCard build(String contractFileId, String code, String allianceName, Integer documentsTotal,
                                           Integer partsDone, Integer partsTotal, Decimal avgPartMs) {
        SAN_FR_ReadingCard c = new SAN_FR_ReadingCard();
        c.contractFileId = contractFileId;
        c.contractFileCode = code;
        c.allianceName = allianceName;
        c.documentsTotal = documentsTotal;
        c.partsDone = partsDone == null ? 0 : partsDone;
        c.partsTotal = partsTotal == null ? 0 : partsTotal;
        c.percent = c.partsTotal == 0 ? 0 : Math.min(100, Math.floor(100.0 * c.partsDone / c.partsTotal).intValue());
        c.state = c.partsTotal > 0 && c.partsDone >= c.partsTotal ? READY : READING;
        Integer remaining = Math.max(0, c.partsTotal - c.partsDone);
        Integer chains = Math.max(1, Math.min(SAN_FR_Settings.parallelJobs(), remaining));
        Decimal perPart = avgPartMs == null || avgPartMs <= 0 ? DEFAULT_PART_MS : avgPartMs;
        c.minutesLeft = remaining == 0 ? 0 : Math.ceil(Math.ceil(remaining / (Decimal) chains) * perPart / 60000).intValue() + 1;
        c.askAgain = 'Alliance summary for ' + code;
        c.message = c.state == READY
            ? 'Every document of ' + code + ' is read. Ask the agent again: "' + c.askAgain + '".'
            : 'Reading all ' + documentsTotal + ' documents of ' + code + ' in full: ' + c.partsDone + ' of ' + c.partsTotal
              + ' parts read (about ' + c.minutesLeft + (c.minutesLeft == 1 ? ' minute' : ' minutes') + ' left).';
        return c;
    }
}
