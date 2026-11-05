/**
 * Port for a cloud storage provider (ADR-0001). Core code talks only to this interface.
 * Implementations throw StorageProviderException on any provider error.
 */
public interface IStorageProvider {
    /** Finds a folder by name under the parent, or creates it. Blank parent = provider root. */
    StorageFolder ensureFolder(String parentFolderId, String name);

    /** Uploads a file into the folder and returns its stored metadata (incl. size and MD5). */
    StorageFile upload(String folderId, String fileName, String mimeType, Blob body);

    /** Returns stored metadata for a file, used to verify size and MD5. */
    StorageFile getFile(String externalFileId);

    /** Deletes a file. Succeeds if the file is already gone. */
    void deleteFile(String externalFileId);

    /** Lets anyone who has the link view the file, so every Salesforce user can open the preview (ADR-0008). */
    void shareWithLink(String externalFileId);

    /** The connected account and its storage, used by "Test connection" in the Cloud Connector app. */
    StorageAccount getAccount();

    /** URL that shows the file in an embeddable preview. */
    String getPreviewUrl(String externalFileId);
}
