@IsTest
private class MimeTypesTest {
    @IsTest
    static void mapsKnownExtensionsIgnoringCaseAndDot() {
        Assert.areEqual('application/pdf', MimeTypes.forExtension('pdf'));
        Assert.areEqual('image/jpeg', MimeTypes.forExtension('.JPG'));
        Assert.areEqual(
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            MimeTypes.forExtension(' docx ')
        );
    }

    @IsTest
    static void fallsBackToOctetStream() {
        Assert.areEqual(MimeTypes.DEFAULT_TYPE, MimeTypes.forExtension('xyz'));
        Assert.areEqual(MimeTypes.DEFAULT_TYPE, MimeTypes.forExtension(null));
        Assert.areEqual(MimeTypes.DEFAULT_TYPE, MimeTypes.forExtension(''));
    }
}
