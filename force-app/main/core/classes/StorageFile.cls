/**
 * Provider-neutral file metadata returned by IStorageProvider.
 */
public with sharing class StorageFile {
    public String id;
    public String name;
    public String folderId;
    public String mimeType;
    public Long sizeBytes;
    /** Lower-case hex MD5 of the stored content, as reported by the provider. */
    public String md5;
    public String webUrl;

    /**
     * True when the stored file has the expected size and MD5 (ARCHITECTURE §2, step 3).
     * MD5 compare ignores case. Missing values never match.
     */
    public Boolean matches(Long expectedSize, String expectedMd5) {
        return sizeBytes != null &&
            sizeBytes == expectedSize &&
            String.isNotBlank(md5) &&
            String.isNotBlank(expectedMd5) &&
            md5.equalsIgnoreCase(expectedMd5);
    }
}
