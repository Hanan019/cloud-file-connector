/**
 * Largest file one Apex transaction can move in this org (ADR-0003).
 *
 * Winter '27 raised the Apex heap (async 12 → 25 MB, sync 6 → 10 MB), but an org can still enforce the old limits.
 * The heap limit of the running transaction shows which ones apply, so nobody has to configure it.
 */
public with sharing class FileSizeLimit {
    /** One callout request may hold 25,000,000 bytes, so 20 MB (20,971,520 bytes) leaves room to spare. */
    public static final Integer MAX_MB = 20;
    /** Ceiling with the older heap limits. */
    public static final Integer OLD_LIMITS_MAX_MB = 10;

    private static final Integer OLD_ASYNC_HEAP = 12000000;
    private static final Integer NEW_ASYNC_HEAP = 25000000;
    private static final Integer NEW_SYNC_HEAP = 10000000;

    /** Highest value the size setting can have in this org. */
    public static Integer maxMb() {
        return maxMbForHeap(Limits.getLimitHeapSize());
    }

    /** The cap to use: the saved setting, but never more than this org can move. Null means the ceiling. */
    public static Decimal effectiveMb(Decimal settingMb) {
        return effectiveMb(settingMb, maxMb());
    }

    @TestVisible
    private static Decimal effectiveMb(Decimal settingMb, Integer ceilingMb) {
        return settingMb == null ? ceilingMb : Math.min(settingMb, ceilingMb);
    }

    /** The four possible limits don't overlap, so the value also tells whether the transaction is async. */
    @TestVisible
    private static Integer maxMbForHeap(Integer heapLimit) {
        Integer needed = heapLimit >= OLD_ASYNC_HEAP ? NEW_ASYNC_HEAP : NEW_SYNC_HEAP;
        return heapLimit >= needed ? MAX_MB : OLD_LIMITS_MAX_MB;
    }
}
