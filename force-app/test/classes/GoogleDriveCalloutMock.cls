/**
 * Returns queued responses in order for calls to the test Named Credential and records them.
 * Calls to any other endpoint (other apps' automation in the org, e.g. on file insert) get an
 * empty 200 and don't use up the queue, so tests stay stable in any subscriber org.
 */
@IsTest
public class GoogleDriveCalloutMock implements HttpCalloutMock {
    private static final String DRIVE_PREFIX = 'callout:' + TestDataFactory.TEST_NAMED_CREDENTIAL;

    public List<HttpRequest> requests = new List<HttpRequest>();
    public List<HttpRequest> otherRequests = new List<HttpRequest>();
    private List<HttpResponse> responses = new List<HttpResponse>();

    public GoogleDriveCalloutMock add(Integer status, String body) {
        responses.add(response(status, body));
        return this;
    }

    public HttpResponse respond(HttpRequest req) {
        if (!req.getEndpoint().startsWith(DRIVE_PREFIX)) {
            otherRequests.add(req);
            return response(200, '{}');
        }
        requests.add(req);
        Assert.isFalse(responses.isEmpty(), 'Unexpected callout: ' + req.getMethod() + ' ' + req.getEndpoint());
        return responses.remove(0);
    }

    private static HttpResponse response(Integer status, String body) {
        HttpResponse res = new HttpResponse();
        res.setStatusCode(status);
        res.setStatus(status >= 200 && status < 300 ? 'OK' : 'Error');
        if (body != null) {
            res.setBody(body);
        }
        return res;
    }
}
