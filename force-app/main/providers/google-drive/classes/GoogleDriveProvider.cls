/**
 * IStorageProvider adapter for Google Drive (drive.file scope).
 * Upload is two calls (ADR-0005): create metadata, then PATCH the raw bytes. No base64/multipart,
 * so a 10 MB file fits in async heap.
 */
public with sharing class GoogleDriveProvider implements IStorageProvider {
    @TestVisible
    private static final String FOLDER_MIME = 'application/vnd.google-apps.folder';
    @TestVisible
    private static final String DEFAULT_MIME = 'application/octet-stream';
    private static final String ROOT = 'root';
    private static final String FILES_PATH = '/drive/v3/files';
    private static final String UPLOAD = '/upload/drive/v3/files/';
    private static final String FILE_FIELDS = 'id,name,mimeType,size,md5Checksum,webViewLink,parents';
    private static final String FOLDER_FIELDS = 'id,name,webViewLink';

    private final GoogleDriveClient client;

    /** Base URL and least-privilege scope (drive.file: only files this app creates) for new accounts. */
    public static StorageCredentialTemplate credentialTemplate() {
        return new StorageCredentialTemplate(
            'https://www.googleapis.com',
            'openid https://www.googleapis.com/auth/drive.file',
            // OpenID Connect (setup guide) or Salesforce's built-in Google type.
            new Set<String>{ 'OpenIdConnect', 'Google' }
        );
    }

    public GoogleDriveProvider(String namedCredential) {
        this.client = new GoogleDriveClient(namedCredential);
    }

    public StorageFolder ensureFolder(String parentFolderId, String name) {
        if (String.isBlank(name)) {
            throw new StorageProviderException('Folder name is required.');
        }
        String parent = String.isBlank(parentFolderId) ? ROOT : parentFolderId;

        String query =
            'mimeType = \'' +
            FOLDER_MIME +
            '\' and name = \'' +
            escapeQuery(name) +
            '\' and \'' +
            escapeQuery(parent) +
            '\' in parents and trashed = false';
        Map<String, Object> found = client.getJson(
            FILES_PATH +
                '?q=' +
                encode(query) +
                '&spaces=drive&pageSize=1&fields=' +
                encode('files(' + FOLDER_FIELDS + ')')
        );
        List<Object> matches = (List<Object>) found.get('files');
        if (matches != null && !matches.isEmpty()) {
            return toFolder((Map<String, Object>) matches[0]);
        }

        Map<String, Object> created = client.postJson(
            FILES_PATH + '?fields=' + encode(FOLDER_FIELDS),
            new Map<String, Object>{
                'name' => name,
                'mimeType' => FOLDER_MIME,
                'parents' => new List<String>{ parent }
            }
        );
        return toFolder(created);
    }

    public StorageFile upload(String folderId, String fileName, String mimeType, Blob body) {
        if (String.isBlank(fileName) || body == null) {
            throw new StorageProviderException('File name and body are required.');
        }
        String mime = String.isBlank(mimeType) ? DEFAULT_MIME : mimeType;
        Map<String, Object> metadata = new Map<String, Object>{ 'name' => fileName, 'mimeType' => mime };
        if (String.isNotBlank(folderId)) {
            metadata.put('parents', new List<String>{ folderId });
        }

        Map<String, Object> created = client.postJson(FILES_PATH + '?fields=id', metadata);
        String fileId = (String) created.get('id');
        try {
            Map<String, Object> stored = client.patchMedia(
                UPLOAD + encode(fileId) + '?uploadType=media&fields=' + encode(FILE_FIELDS),
                mime,
                body
            );
            return toFile(stored);
        } catch (Exception e) {
            // Don't leave an empty file behind. Cleanup is best effort; report the upload error.
            try {
                deleteFile(fileId);
            } catch (Exception cleanupError) {
                System.debug(LoggingLevel.WARN, 'Cleanup of ' + fileId + ' failed: ' + cleanupError.getMessage());
            }
            throw e;
        }
    }

    public StorageFile getFile(String externalFileId) {
        requireId(externalFileId);
        return toFile(client.getJson(FILES_PATH + '/' + encode(externalFileId) + '?fields=' + encode(FILE_FIELDS)));
    }

    public void deleteFile(String externalFileId) {
        requireId(externalFileId);
        client.deleteResource(FILES_PATH + '/' + encode(externalFileId));
    }

    /** Adds a Drive permission: type "anyone", role "reader" (view only, no sign-in, not searchable). */
    public void shareWithLink(String externalFileId) {
        requireId(externalFileId);
        client.postJson(
            FILES_PATH + '/' + encode(externalFileId) + '/permissions?fields=id',
            new Map<String, Object>{ 'type' => 'anyone', 'role' => 'reader' }
        );
    }

    /** Drive "about": who is signed in and how much storage is used. limit is missing for unlimited plans. */
    public StorageAccount getAccount() {
        Map<String, Object> about = client.getJson(
            '/drive/v3/about?fields=' + encode('user(displayName,emailAddress),storageQuota(limit,usage)')
        );
        StorageAccount account = new StorageAccount();
        Map<String, Object> user = (Map<String, Object>) about.get('user');
        if (user != null) {
            account.email = (String) user.get('emailAddress');
            account.displayName = (String) user.get('displayName');
        }
        Map<String, Object> quota = (Map<String, Object>) about.get('storageQuota');
        if (quota != null) {
            account.usageBytes = toLong(quota.get('usage'));
            account.limitBytes = toLong(quota.get('limit'));
        }
        return account;
    }

    private static Long toLong(Object value) {
        return value == null ? null : Long.valueOf(String.valueOf(value));
    }

    public String getPreviewUrl(String externalFileId) {
        requireId(externalFileId);
        return 'https://drive.google.com/file/d/' + encode(externalFileId) + '/preview';
    }

    private static StorageFolder toFolder(Map<String, Object> m) {
        return new StorageFolder((String) m.get('id'), (String) m.get('name'), (String) m.get('webViewLink'));
    }

    private static StorageFile toFile(Map<String, Object> m) {
        StorageFile f = new StorageFile();
        f.id = (String) m.get('id');
        f.name = (String) m.get('name');
        f.mimeType = (String) m.get('mimeType');
        f.md5 = (String) m.get('md5Checksum');
        f.webUrl = (String) m.get('webViewLink');
        Object size = m.get('size'); // Drive returns size as a string
        f.sizeBytes = size == null ? null : Long.valueOf(String.valueOf(size));
        List<Object> parents = (List<Object>) m.get('parents');
        f.folderId = (parents == null || parents.isEmpty()) ? null : (String) parents[0];
        return f;
    }

    private static void requireId(String externalFileId) {
        if (String.isBlank(externalFileId)) {
            throw new StorageProviderException('External file id is required.');
        }
    }

    /** Escapes a value for a Drive query string literal: backslash and single quote. */
    @TestVisible
    private static String escapeQuery(String value) {
        return value.replace('\\', '\\\\').replace('\'', '\\\'');
    }

    private static String encode(String value) {
        return EncodingUtil.urlEncode(value, 'UTF-8');
    }
}
