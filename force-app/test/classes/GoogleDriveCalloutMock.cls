/**
 * Returns queued responses in order and records every request so tests can assert on them.
 */
@IsTest
public class GoogleDriveCalloutMock implements HttpCalloutMock {
    public List<HttpRequest> requests = new List<HttpRequest>();
    private List<HttpResponse> responses = new List<HttpResponse>();

    public GoogleDriveCalloutMock add(Integer status, String body) {
        HttpResponse res = new HttpResponse();
        res.setStatusCode(status);
        res.setStatus(status >= 200 && status < 300 ? 'OK' : 'Error');
        if (body != null) {
            res.setBody(body);
        }
        responses.add(res);
        return this;
    }

    public HttpResponse respond(HttpRequest req) {
        requests.add(req);
        Assert.isFalse(responses.isEmpty(), 'Unexpected callout: ' + req.getMethod() + ' ' + req.getEndpoint());
        return responses.remove(0);
    }
}
