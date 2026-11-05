@IsTest
private class LabelFormatterTest {
    @IsTest
    static void fillsPlaceholdersAndKeepsApostrophes() {
        Assert.areEqual(
            'Files can\'t be moved for Account.',
            LabelFormatter.format('Files can\'t be moved for {0}.', new List<Object>{ 'Account' })
        );
        Assert.areEqual('a b', LabelFormatter.format('{0} {1}', new List<Object>{ 'a', 'b' }));
        Assert.areEqual('', LabelFormatter.format(null, new List<Object>()));
    }

    @IsTest
    static void realLabelsKeepTheirText() {
        String message = LabelFormatter.format(
            System.Label.CFC_Error_Unsupported_Object,
            new List<Object>{ 'Account' }
        );
        Assert.isTrue(message.contains('Account'), message);
        Assert.isFalse(message.contains('{0}'), message);
    }
}
