/**
 * Thin HTTP client for the Google Drive v3 REST API. All calls go through the Named Credential
 * given in the constructor (no hard-coded hosts or tokens). Non-2xx responses throw
 * StorageProviderException with the HTTP status and Google's error message.
 */
public with sharing class GoogleDriveClient {
    @TestVisible
    private static final Integer TIMEOUT_MS = 120000;

    private final String baseUrl;

    public GoogleDriveClient(String namedCredential) {
        this.baseUrl = 'callout:' + namedCredential;
    }

    public Map<String, Object> getJson(String path) {
        return parse(send(newRequest('GET', path)));
    }

    public Map<String, Object> postJson(String path, Map<String, Object> body) {
        HttpRequest req = newRequest('POST', path);
        req.setHeader('Content-Type', 'application/json; charset=UTF-8');
        req.setBody(JSON.serialize(body));
        return parse(send(req));
    }

    /** Sends raw bytes (no base64), so a file uses its own size in heap only once. */
    public Map<String, Object> patchMedia(String path, String contentType, Blob body) {
        HttpRequest req = newRequest('PATCH', path);
        req.setHeader('Content-Type', contentType);
        req.setBodyAsBlob(body);
        return parse(send(req));
    }

    /** Returns the HTTP status. 404 is returned instead of thrown so callers can treat it as "already gone". */
    public Integer deleteResource(String path) {
        HttpResponse res = new Http().send(newRequest('DELETE', path));
        Integer status = res.getStatusCode();
        if (status == 404 || isSuccess(status)) {
            return status;
        }
        throw toException(res);
    }

    private HttpRequest newRequest(String method, String path) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(baseUrl + path);
        req.setMethod(method);
        req.setTimeout(TIMEOUT_MS);
        return req;
    }

    private HttpResponse send(HttpRequest req) {
        HttpResponse res = new Http().send(req);
        if (!isSuccess(res.getStatusCode())) {
            throw toException(res);
        }
        return res;
    }

    private static Boolean isSuccess(Integer status) {
        return status >= 200 && status < 300;
    }

    private static Map<String, Object> parse(HttpResponse res) {
        String body = res.getBody();
        if (String.isBlank(body)) {
            return new Map<String, Object>();
        }
        return (Map<String, Object>) JSON.deserializeUntyped(body);
    }

    @TestVisible
    private static StorageProviderException toException(HttpResponse res) {
        String message = res.getStatus();
        try {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            Map<String, Object> error = (Map<String, Object>) body.get('error');
            if (error != null && error.get('message') != null) {
                message = String.valueOf(error.get('message'));
            }
        } catch (Exception e) {
            // Body is not Google's JSON error format; keep the HTTP status text.
            message = String.isBlank(message) ? res.getBody() : message;
        }
        return new StorageProviderException('Google Drive error ' + res.getStatusCode() + ': ' + message)
            .withStatus(res.getStatusCode());
    }
}
