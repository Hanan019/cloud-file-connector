@IsTest
private class FileMoveRulesTest {
    private static ContentVersion fileOn(Id parentId, String title) {
        return TestDataFactory.createFile(parentId, title, 'txt', Blob.valueOf(title));
    }

    private static void addVersion(Id documentId) {
        insert new ContentVersion(
            ContentDocumentId = documentId,
            Title = 'Second',
            PathOnClient = 'Second.txt',
            VersionData = Blob.valueOf('second version')
        );
    }

    /** Dynamic like the class under test. Returns false when public links are off in this org. */
    private static Boolean addPublicLink(Id versionId, Datetime expiry) {
        SObjectType linkType = Schema.getGlobalDescribe().get('ContentDistribution');
        if (linkType == null || !linkType.getDescribe().isCreateable()) {
            return false;
        }
        SObject link = linkType.newSObject();
        link.put('Name', 'Public link');
        link.put('ContentVersionId', versionId);
        link.put('PreferencesExpires', expiry != null);
        link.put('ExpiryDate', expiry);
        insert link;
        return true;
    }

    @IsTest
    static void bulkReturnsOnlyFilesThatMustStay() {
        Lead lead = TestDataFactory.createLead();
        Contact contact = TestDataFactory.createContact();
        Id plain = fileOn(lead.Id, 'plain').ContentDocumentId;
        Id versioned = fileOn(lead.Id, 'versioned').ContentDocumentId;
        Id shared = fileOn(lead.Id, 'shared').ContentDocumentId;
        addVersion(versioned);
        insert new ContentDocumentLink(ContentDocumentId = shared, LinkedEntityId = contact.Id, ShareType = 'V');
        Map<Id, Id> parents = new Map<Id, Id>{ plain => lead.Id, versioned => lead.Id, shared => lead.Id };

        Map<Id, String> reasons = FileMoveRules.reasonsToStay(parents, null);

        Assert.areEqual(new Set<Id>{ versioned, shared }, reasons.keySet());
        Assert.isTrue(reasons.get(versioned).contains('older versions'), reasons.get(versioned));
        Assert.isTrue(reasons.get(shared).contains('other records'), reasons.get(shared));
    }

    @IsTest
    static void sizeCapApplies() {
        Lead lead = TestDataFactory.createLead();
        Id documentId = fileOn(lead.Id, 'large').ContentDocumentId;
        Map<Id, Id> parents = new Map<Id, Id>{ documentId => lead.Id };

        Assert.isTrue(FileMoveRules.reasonsToStay(parents, 0).get(documentId).contains('larger than'));
        Assert.isTrue(FileMoveRules.reasonsToStay(parents, 1).isEmpty());
    }

    @IsTest
    static void publicLinkKeepsFileUnlessExpired() {
        Lead lead = TestDataFactory.createLead();
        ContentVersion live = fileOn(lead.Id, 'live');
        ContentVersion future = fileOn(lead.Id, 'future');
        ContentVersion expired = fileOn(lead.Id, 'expired');
        if (!addPublicLink(live.Id, null)) {
            return; // public links are off in this org
        }
        addPublicLink(future.Id, System.now().addDays(1));
        addPublicLink(expired.Id, System.now().addDays(-1));

        Map<Id, String> reasons = FileMoveRules.reasonsToStay(
            new Map<Id, Id>{
                live.ContentDocumentId => lead.Id,
                future.ContentDocumentId => lead.Id,
                expired.ContentDocumentId => lead.Id
            },
            null
        );

        Assert.areEqual(new Set<Id>{ live.ContentDocumentId, future.ContentDocumentId }, reasons.keySet());
        Assert.isTrue(reasons.get(live.ContentDocumentId).contains('public link'));
    }

    /** The transfer job runs as the uploader, who may not see the owner's versions or public links. */
    @IsTest
    static void countsWhatTheRunningUserCannotSee() {
        User other = TestDataFactory.createUser('cfcrules', null);
        Lead lead = TestDataFactory.createLead();
        ContentVersion versioned = fileOn(lead.Id, 'versioned');
        ContentVersion linked = fileOn(lead.Id, 'linked');
        addVersion(versioned.ContentDocumentId);
        Boolean hasPublicLink = addPublicLink(linked.Id, null);
        Map<Id, Id> parents = new Map<Id, Id>{
            versioned.ContentDocumentId => lead.Id,
            linked.ContentDocumentId => lead.Id
        };

        Map<Id, String> reasons;
        System.runAs(other) {
            reasons = FileMoveRules.reasonsToStay(parents, null);
        }

        Assert.isTrue(reasons.containsKey(versioned.ContentDocumentId), 'Older versions must count');
        Assert.areEqual(hasPublicLink, reasons.containsKey(linked.ContentDocumentId), 'Public link must count');
    }
}
