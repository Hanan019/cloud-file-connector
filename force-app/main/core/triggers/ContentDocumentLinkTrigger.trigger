/**
 * Only trigger on ContentDocumentLink for this package. Logic lives in the handler (CLAUDE.md rule 4).
 */
trigger ContentDocumentLinkTrigger on ContentDocumentLink(after insert) {
    ContentDocumentLinkTriggerHandler.afterInsert(Trigger.new);
}
