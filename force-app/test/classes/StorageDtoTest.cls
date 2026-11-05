@IsTest
private class StorageDtoTest {
    private static StorageFile file(Long size, String md5) {
        StorageFile f = new StorageFile();
        f.sizeBytes = size;
        f.md5 = md5;
        return f;
    }

    @IsTest
    static void matchesRequiresSizeAndMd5() {
        Assert.isTrue(file(10, 'abc').matches(10, 'ABC'), 'MD5 compare ignores case');
        Assert.isFalse(file(10, 'abc').matches(11, 'abc'), 'Size mismatch');
        Assert.isFalse(file(10, 'abc').matches(10, 'abd'), 'MD5 mismatch');
        Assert.isFalse(file(null, 'abc').matches(10, 'abc'), 'Missing size');
        Assert.isFalse(file(10, 'abc').matches(10, null), 'Missing expected MD5');
    }

    @IsTest
    static void folderHoldsValues() {
        StorageFolder f = new StorageFolder('id1', 'Lead', 'https://x');
        Assert.areEqual('id1', f.id);
        Assert.areEqual('Lead', f.name);
        Assert.areEqual('https://x', f.webUrl);
    }

    @IsTest
    static void exceptionCarriesStatus() {
        StorageProviderException e = new StorageProviderException('boom').withStatus(429);
        Assert.areEqual(429, e.statusCode);
        Assert.areEqual('boom', e.getMessage());
    }
}
