/**
 * Maps a file extension to a MIME type so providers can store and preview files correctly.
 * Salesforce ContentVersion has no MIME field, only the extension.
 */
public with sharing class MimeTypes {
    public static final String DEFAULT_TYPE = 'application/octet-stream';

    private static final Map<String, String> BY_EXTENSION = new Map<String, String>{
        'pdf' => 'application/pdf',
        'txt' => 'text/plain',
        'csv' => 'text/csv',
        'htm' => 'text/html',
        'html' => 'text/html',
        'xml' => 'application/xml',
        'json' => 'application/json',
        'rtf' => 'application/rtf',
        'zip' => 'application/zip',
        'png' => 'image/png',
        'jpg' => 'image/jpeg',
        'jpeg' => 'image/jpeg',
        'gif' => 'image/gif',
        'bmp' => 'image/bmp',
        'svg' => 'image/svg+xml',
        'webp' => 'image/webp',
        'tif' => 'image/tiff',
        'tiff' => 'image/tiff',
        'heic' => 'image/heic',
        'mp3' => 'audio/mpeg',
        'wav' => 'audio/wav',
        'mp4' => 'video/mp4',
        'mov' => 'video/quicktime',
        'doc' => 'application/msword',
        'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'xls' => 'application/vnd.ms-excel',
        'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'ppt' => 'application/vnd.ms-powerpoint',
        'pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
        'msg' => 'application/vnd.ms-outlook',
        'eml' => 'message/rfc822'
    };

    public static String forExtension(String extension) {
        if (String.isBlank(extension)) {
            return DEFAULT_TYPE;
        }
        String mime = BY_EXTENSION.get(extension.trim().removeStart('.').toLowerCase());
        return mime == null ? DEFAULT_TYPE : mime;
    }
}
