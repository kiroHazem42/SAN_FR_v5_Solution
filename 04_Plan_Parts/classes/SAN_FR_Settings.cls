/**
 * Full Read Alliance Summary (SAN_FR_*): settings from SAN_FR_Setting__mdt.Default.
 * Separate from SAN_Data360_Setting__mdt so the existing retriever and agents are never affected.
 */
public inherited sharing class SAN_FR_Settings {

    @TestVisible private static SAN_FR_Setting__mdt config;
    private static final Pattern API_NAME = Pattern.compile('^[A-Za-z0-9_]+$');

    public static SAN_FR_Setting__mdt get() {
        if (config == null) { config = SAN_FR_Setting__mdt.getInstance('Default'); }
        if (config == null) { throw new SettingsException('Missing SAN_FR_Setting__mdt record "Default"'); }
        return config;
    }

    public static Integer intValue(Decimal value, Integer fallback) {
        return value == null || value <= 0 ? fallback : value.intValue();
    }

    public static Integer partChars()     { return intValue(get().PartChars__c, 100000); }
    public static Integer parallelJobs()  { return Math.min(intValue(get().ParallelJobs__c, 6), 40); }
    public static Integer maxDigest()     { return intValue(get().MaxDigestChars__c, 3000000); }
    public static Integer maxAttempts()   { return intValue(get().MaxAttempts__c, 3); }
    public static String model()          { return String.isBlank(get().Model__c) ? 'sfdc_ai__DefaultGPT41' : get().Model__c.trim(); }

    /** Object names come from metadata: only API-name characters (no SQL injection through settings). */
    public static String chunkDmo() {
        String s = get().ChunkDmo__c;
        if (String.isBlank(s) || !API_NAME.matcher(s).matches()) { throw new SettingsException('Invalid Chunk DMO in SAN_FR_Setting__mdt'); }
        return s;
    }

    public static Set<String> originalTypes() {
        Set<String> s = new Set<String>();
        String csv = get().OriginalTypes__c;
        if (String.isNotBlank(csv)) { for (String v : csv.split(';')) { if (String.isNotBlank(v)) { s.add(v.trim().toLowerCase()); } } }
        return s;
    }

    public class SettingsException extends Exception {}
}
