/**
 * Full Read Alliance Summary, version 4: data of the summary card shown in the agent chat (custom Lightning type
 * c__sanFrSummaryCard, LWC sanFrSummaryCard). The card shows the reading, then the writing of the 12 sections by code
 * (SAN_FR_SummaryService), then the summary itself, which it loads from SAN_FR_SummaryController.
 */
public class SAN_FR_SummaryCard {
    public static final String READING = 'READING';
    public static final String WRITING = 'WRITING';
    public static final String READY = 'READY';
    public static final Integer SECTIONS = 12;

    @InvocableVariable(label='Contract File ID') @AuraEnabled public String contractFileId;
    @InvocableVariable(label='Contract File code') @AuraEnabled public String contractFileCode;
    @InvocableVariable(label='Alliance name') @AuraEnabled public String allianceName;
    @InvocableVariable(label='State' description='READING, WRITING or READY') @AuraEnabled public String state;
    @InvocableVariable(label='Parts read') @AuraEnabled public Integer partsDone;
    @InvocableVariable(label='Parts total') @AuraEnabled public Integer partsTotal;
    @InvocableVariable(label='Documents total') @AuraEnabled public Integer documentsTotal;
    @InvocableVariable(label='Percent read') @AuraEnabled public Integer percent;
    @InvocableVariable(label='Minutes left (estimate)') @AuraEnabled public Integer minutesLeft;
    @InvocableVariable(label='Sections written') @AuraEnabled public Integer sectionsDone;
    @InvocableVariable(label='Sections total') @AuraEnabled public Integer sectionsTotal;
    @InvocableVariable(label='Message') @AuraEnabled public String message;

    /** While the documents are read. */
    public static SAN_FR_SummaryCard reading(SAN_FR_ReadingCard r) {
        SAN_FR_SummaryCard c = new SAN_FR_SummaryCard();
        c.contractFileId = r.contractFileId;
        c.contractFileCode = r.contractFileCode;
        c.allianceName = r.allianceName;
        c.partsDone = r.partsDone;
        c.partsTotal = r.partsTotal;
        c.documentsTotal = r.documentsTotal;
        c.percent = r.percent;
        c.minutesLeft = r.minutesLeft;
        c.sectionsDone = 0;
        c.sectionsTotal = SECTIONS;
        c.state = r.state == SAN_FR_ReadingCard.READY ? WRITING : READING;
        c.message = 'Reading every document of ' + r.contractFileCode + ': ' + r.partsDone + ' of ' + r.partsTotal + ' parts read.';
        return c;
    }

    /** Every document is read: the sections are written, or the summary is ready. */
    public static SAN_FR_SummaryCard written(String contractFileId, String code, String allianceName, Integer documentsTotal,
                                             Integer sectionsDone, Boolean isReady) {
        SAN_FR_SummaryCard c = new SAN_FR_SummaryCard();
        c.contractFileId = contractFileId;
        c.contractFileCode = code;
        c.allianceName = allianceName;
        c.documentsTotal = documentsTotal;
        c.percent = 100;
        c.minutesLeft = 0;
        c.sectionsDone = isReady ? SECTIONS : Math.min(SECTIONS, sectionsDone == null ? 0 : sectionsDone);
        c.sectionsTotal = SECTIONS;
        c.state = isReady ? READY : WRITING;
        c.message = isReady
            ? 'The Alliance Summary of ' + code + ' is shown in the card below.'
            : 'Every document of ' + code + ' is read. The Alliance Summary is being written (' + c.sectionsDone + ' of ' + SECTIONS
              + ' sections) and will appear in the card below.';
        return c;
    }
}
