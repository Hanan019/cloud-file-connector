/**
 * Provider-neutral folder returned by IStorageProvider.
 */
public with sharing class StorageFolder {
    public String id;
    public String name;
    public String webUrl;

    public StorageFolder(String id, String name, String webUrl) {
        this.id = id;
        this.name = name;
        this.webUrl = webUrl;
    }
}
