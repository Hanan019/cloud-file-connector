@IsTest
private class GoogleDriveProviderTest {
    private static final String NC_PREFIX = 'callout:' + TestDataFactory.TEST_NAMED_CREDENTIAL;

    private static GoogleDriveProvider provider() {
        return new GoogleDriveProvider(TestDataFactory.TEST_NAMED_CREDENTIAL);
    }

    private static GoogleDriveCalloutMock mock() {
        GoogleDriveCalloutMock m = new GoogleDriveCalloutMock();
        Test.setMock(HttpCalloutMock.class, m);
        return m;
    }

    @IsTest
    static void ensureFolderReturnsExistingFolder() {
        GoogleDriveCalloutMock m = mock()
            .add(200, '{"files":[{"id":"F1","name":"Lead","webViewLink":"https://drive.example/F1"}]}');

        Test.startTest();
        StorageFolder folder = provider().ensureFolder(null, 'O\'Brien');
        Test.stopTest();

        Assert.areEqual('F1', folder.id);
        Assert.areEqual('https://drive.example/F1', folder.webUrl);
        Assert.areEqual(1, m.requests.size(), 'Existing folder must not be created again');
        HttpRequest req = m.requests[0];
        Assert.areEqual('GET', req.getMethod());
        Assert.isTrue(req.getEndpoint().startsWith(NC_PREFIX + '/drive/v3/files?q='));
        String query = EncodingUtil.urlDecode(req.getEndpoint().substringBetween('q=', '&'), 'UTF-8');
        Assert.isTrue(query.contains('name = \'O\\\'Brien\''), 'Quote must be escaped: ' + query);
        Assert.isTrue(query.contains('\'root\' in parents'), 'Blank parent means root: ' + query);
        Assert.isTrue(query.contains('trashed = false'));
    }

    @IsTest
    static void ensureFolderCreatesMissingFolder() {
        GoogleDriveCalloutMock m = mock()
            .add(200, '{"files":[]}')
            .add(200, '{"id":"F2","name":"Lead","webViewLink":"https://drive.example/F2"}');

        Test.startTest();
        StorageFolder folder = provider().ensureFolder('PARENT', 'Lead');
        Test.stopTest();

        Assert.areEqual('F2', folder.id);
        Assert.areEqual('Lead', folder.name);
        Assert.areEqual(2, m.requests.size());
        HttpRequest create = m.requests[1];
        Assert.areEqual('POST', create.getMethod());
        Assert.areEqual(NC_PREFIX + '/drive/v3/files?fields=id%2Cname%2CwebViewLink', create.getEndpoint());
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(create.getBody());
        Assert.areEqual(GoogleDriveProvider.FOLDER_MIME, body.get('mimeType'));
        Assert.areEqual('Lead', body.get('name'));
        Assert.areEqual('PARENT', ((List<Object>) body.get('parents'))[0]);
    }

    @IsTest
    static void ensureFolderRequiresName() {
        try {
            provider().ensureFolder(null, ' ');
            Assert.fail('Expected StorageProviderException');
        } catch (StorageProviderException e) {
            Assert.isTrue(e.getMessage().contains('Folder name'));
        }
    }

    @IsTest
    static void uploadCreatesMetadataThenSendsRawBytes() {
        Blob content = Blob.valueOf('hello drive');
        String md5 = EncodingUtil.convertToHex(Crypto.generateDigest('MD5', content));
        GoogleDriveCalloutMock m = mock()
            .add(200, '{"id":"FILE1"}')
            .add(200, TestDataFactory.driveFileJson('FILE1', 'a.txt', content.size(), md5, 'FOLDER1'));

        Test.startTest();
        StorageFile f = provider().upload('FOLDER1', 'a.txt', 'text/plain', content);
        Test.stopTest();

        Assert.areEqual('FILE1', f.id);
        Assert.areEqual('a.txt', f.name);
        Assert.areEqual('FOLDER1', f.folderId);
        Assert.areEqual((Long) content.size(), f.sizeBytes);
        Assert.areEqual(md5, f.md5);
        Assert.isTrue(f.matches(content.size(), md5.toUpperCase()), 'Uploaded file should verify');

        HttpRequest meta = m.requests[0];
        Assert.areEqual('POST', meta.getMethod());
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(meta.getBody());
        Assert.areEqual('a.txt', body.get('name'));
        Assert.areEqual('FOLDER1', ((List<Object>) body.get('parents'))[0]);

        HttpRequest media = m.requests[1];
        Assert.areEqual('PATCH', media.getMethod());
        Assert.isTrue(media.getEndpoint().startsWith(NC_PREFIX + '/upload/drive/v3/files/FILE1?uploadType=media'));
        Assert.areEqual('text/plain', media.getHeader('Content-Type'));
        Assert.areEqual(content.toString(), media.getBodyAsBlob().toString(), 'Body must be raw bytes');
    }

    @IsTest
    static void uploadDefaultsMimeTypeAndRoot() {
        GoogleDriveCalloutMock m = mock()
            .add(200, '{"id":"FILE2"}')
            .add(200, '{"id":"FILE2","name":"b.bin","size":"3"}');

        Test.startTest();
        StorageFile f = provider().upload(null, 'b.bin', null, Blob.valueOf('abc'));
        Test.stopTest();

        Assert.areEqual(3, f.sizeBytes);
        Assert.isNull(f.folderId);
        Assert.isNull(f.md5);
        Assert.isFalse(f.matches(3, 'abc'), 'Missing MD5 must never verify');
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(m.requests[0].getBody());
        Assert.isFalse(body.containsKey('parents'));
        Assert.areEqual(GoogleDriveProvider.DEFAULT_MIME, body.get('mimeType'));
        Assert.areEqual(GoogleDriveProvider.DEFAULT_MIME, m.requests[1].getHeader('Content-Type'));
    }

    @IsTest
    static void uploadFailureDeletesEmptyFile() {
        GoogleDriveCalloutMock m = mock()
            .add(200, '{"id":"FILE3"}')
            .add(500, TestDataFactory.driveErrorJson(500, 'Backend Error'))
            .add(204, null);

        Test.startTest();
        try {
            provider().upload('FOLDER1', 'c.txt', 'text/plain', Blob.valueOf('x'));
            Assert.fail('Expected StorageProviderException');
        } catch (StorageProviderException e) {
            Assert.areEqual(500, e.statusCode);
            Assert.isTrue(e.getMessage().contains('Backend Error'), e.getMessage());
        }
        Test.stopTest();

        Assert.areEqual(3, m.requests.size());
        Assert.areEqual('DELETE', m.requests[2].getMethod());
        Assert.areEqual(NC_PREFIX + '/drive/v3/files/FILE3', m.requests[2].getEndpoint());
    }

    @IsTest
    static void uploadFailureReportsUploadErrorWhenCleanupFails() {
        mock()
            .add(200, '{"id":"FILE4"}')
            .add(503, TestDataFactory.driveErrorJson(503, 'Unavailable'))
            .add(403, TestDataFactory.driveErrorJson(403, 'Forbidden'));

        Test.startTest();
        try {
            provider().upload('FOLDER1', 'd.txt', 'text/plain', Blob.valueOf('x'));
            Assert.fail('Expected StorageProviderException');
        } catch (StorageProviderException e) {
            Assert.areEqual(503, e.statusCode, 'Upload error wins over cleanup error');
        }
        Test.stopTest();
    }

    @IsTest
    static void uploadRequiresNameAndBody() {
        try {
            provider().upload('FOLDER1', 'e.txt', 'text/plain', null);
            Assert.fail('Expected StorageProviderException');
        } catch (StorageProviderException e) {
            Assert.isTrue(e.getMessage().contains('required'));
        }
    }

    @IsTest
    static void getFileReturnsMetadata() {
        GoogleDriveCalloutMock m = mock()
            .add(200, TestDataFactory.driveFileJson('FILE5', 'f.txt', 42, 'abc123', 'FOLDER9'));

        Test.startTest();
        StorageFile f = provider().getFile('FILE5');
        Test.stopTest();

        Assert.areEqual(42, f.sizeBytes);
        Assert.areEqual('abc123', f.md5);
        Assert.areEqual('FOLDER9', f.folderId);
        Assert.areEqual('text/plain', f.mimeType);
        Assert.areEqual('https://drive.example/FILE5', f.webUrl);
        Assert.areEqual('GET', m.requests[0].getMethod());
        Assert.isTrue(m.requests[0].getEndpoint().startsWith(NC_PREFIX + '/drive/v3/files/FILE5?fields='));
    }

    @IsTest
    static void getFileNotFoundThrowsWithStatus() {
        mock().add(404, TestDataFactory.driveErrorJson(404, 'File not found: X.'));

        Test.startTest();
        try {
            provider().getFile('X');
            Assert.fail('Expected StorageProviderException');
        } catch (StorageProviderException e) {
            Assert.areEqual(404, e.statusCode);
            Assert.areEqual('Google Drive error 404: File not found: X.', e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void deleteFileSucceedsAndIgnoresMissing() {
        GoogleDriveCalloutMock m = mock().add(204, null).add(404, TestDataFactory.driveErrorJson(404, 'gone'));

        Test.startTest();
        provider().deleteFile('FILE6');
        provider().deleteFile('FILE6');
        Test.stopTest();

        Assert.areEqual(2, m.requests.size());
        Assert.areEqual('DELETE', m.requests[0].getMethod());
    }

    @IsTest
    static void deleteFileThrowsOnOtherErrors() {
        mock().add(403, 'not json');

        Test.startTest();
        try {
            provider().deleteFile('FILE7');
            Assert.fail('Expected StorageProviderException');
        } catch (StorageProviderException e) {
            Assert.areEqual(403, e.statusCode);
            Assert.areEqual('Google Drive error 403: Error', e.getMessage(), 'Falls back to HTTP status text');
        }
        Test.stopTest();
    }

    @IsTest
    static void previewUrlAndIdValidation() {
        Assert.areEqual('https://drive.google.com/file/d/ABC/preview', provider().getPreviewUrl('ABC'));
        try {
            provider().getFile(null);
            Assert.fail('Expected StorageProviderException');
        } catch (StorageProviderException e) {
            Assert.isTrue(e.getMessage().contains('External file id'));
        }
    }

    @IsTest
    static void shareWithLinkAddsAnyoneReaderPermission() {
        GoogleDriveCalloutMock m = mock().add(200, '{"id":"anyoneWithLink"}');

        Test.startTest();
        provider().shareWithLink('FILE8');
        Test.stopTest();

        HttpRequest req = m.requests[0];
        Assert.areEqual('POST', req.getMethod());
        Assert.areEqual(NC_PREFIX + '/drive/v3/files/FILE8/permissions?fields=id', req.getEndpoint());
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(req.getBody());
        Assert.areEqual('anyone', body.get('type'));
        Assert.areEqual('reader', body.get('role'), 'View only');
    }

    @IsTest
    static void getAccountReadsUserAndQuota() {
        GoogleDriveCalloutMock m = mock()
            .add(
                200,
                '{"user":{"displayName":"Ada","emailAddress":"ada@example.com"},' +
                '"storageQuota":{"limit":"16106127360","usage":"9043238934"}}'
            )
            .add(200, '{"user":{"emailAddress":"team@example.com"},"storageQuota":{"usage":"5"}}')
            .add(200, '{}');

        Test.startTest();
        StorageAccount full = provider().getAccount();
        StorageAccount unlimited = provider().getAccount();
        StorageAccount empty = provider().getAccount();
        Test.stopTest();

        Assert.areEqual('ada@example.com', full.email);
        Assert.areEqual('Ada', full.displayName);
        Assert.areEqual(9043238934L, full.usageBytes);
        Assert.areEqual(16106127360L, full.limitBytes);
        Assert.isNull(unlimited.limitBytes, 'No limit means unlimited');
        Assert.areEqual(5L, unlimited.usageBytes);
        Assert.isNull(empty.email);
        Assert.isTrue(m.requests[0].getEndpoint().startsWith(NC_PREFIX + '/drive/v3/about?fields='));
    }

    @IsTest
    static void escapeQueryHandlesBackslashAndQuote() {
        Assert.areEqual('a\\\\b\\\'c', GoogleDriveProvider.escapeQuery('a\\b\'c'));
    }

    @IsTest
    static void clientHandlesEmptySuccessBody() {
        mock().add(200, '');
        Test.startTest();
        Map<String, Object> result = new GoogleDriveClient(TestDataFactory.TEST_NAMED_CREDENTIAL).getJson('/x');
        Test.stopTest();
        Assert.isTrue(result.isEmpty());
        Assert.areEqual(120000, GoogleDriveClient.TIMEOUT_MS);
    }
}
