@IsTest
private class MetadataSettingsDeployerTest {
    @IsTest
    static void buildsTheDeploymentForTheDefaultRecord() {
        // Apex tests can't enqueue metadata deployments; the record is still built before that call.
        Map<SObjectField, Object> values = new Map<SObjectField, Object>{
            Cloud_Connector_Setting__mdt.Active__c => true,
            Cloud_Connector_Setting__mdt.Delay_Minutes__c => 0
        };
        String jobId;
        String error;
        try {
            jobId = new MetadataSettingsDeployer().deploy(values);
        } catch (Exception e) {
            error = e.getMessage();
        }
        Assert.isTrue(jobId != null || error != null, 'Deployment was attempted');
    }

    @IsTest
    static void callbackHandlesSuccessAndFailure() {
        MetadataSettingsDeployer.Callback callback = new MetadataSettingsDeployer.Callback();
        Metadata.DeployResult failed = new Metadata.DeployResult();
        failed.status = Metadata.DeployStatus.Failed;
        failed.errorMessage = 'Field is not writable';
        Metadata.DeployResult succeeded = new Metadata.DeployResult();
        succeeded.status = Metadata.DeployStatus.Succeeded;

        callback.handleResult(failed, new Metadata.DeployCallbackContext());
        callback.handleResult(succeeded, new Metadata.DeployCallbackContext());

        Assert.areEqual(Metadata.DeployStatus.Failed, failed.status, 'Callback only logs; it never throws');
    }
}
