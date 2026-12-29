@IsTest
private class FileSizeLimitTest {
    private static final Integer CALLOUT_REQUEST_LIMIT = 25000000;

    @IsTest
    static void newHeapLimitsAllowTheFullSize() {
        Assert.areEqual(FileSizeLimit.MAX_MB, FileSizeLimit.maxMbForHeap(25000000), 'New async limit');
        Assert.areEqual(FileSizeLimit.MAX_MB, FileSizeLimit.maxMbForHeap(10000000), 'New sync limit');
    }

    @IsTest
    static void oldHeapLimitsKeepTheOldSize() {
        Assert.areEqual(FileSizeLimit.OLD_LIMITS_MAX_MB, FileSizeLimit.maxMbForHeap(12000000), 'Old async limit');
        Assert.areEqual(FileSizeLimit.OLD_LIMITS_MAX_MB, FileSizeLimit.maxMbForHeap(6000000), 'Old sync limit');
    }

    @IsTest
    static void settingIsUsedUpToTheCeiling() {
        Assert.areEqual(8, FileSizeLimit.effectiveMb(8, 20), 'A lower setting is kept');
        Assert.areEqual(10, FileSizeLimit.effectiveMb(20, 10), 'An org with the old limits is never overloaded');
        Assert.areEqual(20, FileSizeLimit.effectiveMb(null, 20), 'No setting means the ceiling');
        Assert.areEqual(FileSizeLimit.maxMb(), FileSizeLimit.effectiveMb(1000), 'Uses the limit of this org');
    }

    @IsTest
    static void largestFileFitsInOneCallout() {
        Assert.isTrue(FileSizeLimit.MAX_MB * 1024 * 1024 < CALLOUT_REQUEST_LIMIT);
    }
}
