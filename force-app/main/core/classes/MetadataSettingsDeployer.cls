/**
 * Saves settings by deploying the Cloud_Connector_Setting__mdt Default record through the Apex
 * Metadata API (ADR-0009). Names come from describe, so the namespace is added automatically
 * once the package has one.
 */
public with sharing class MetadataSettingsDeployer implements ISettingsDeployer {
    public String deploy(Map<SObjectField, Object> values) {
        String typeName = Cloud_Connector_Setting__mdt.SObjectType.getDescribe().getName().removeEnd('__mdt');
        Metadata.CustomMetadata record = new Metadata.CustomMetadata();
        record.fullName = typeName + '.' + CloudConnectorSettings.DEFAULT_RECORD;
        record.label = CloudConnectorSettings.DEFAULT_RECORD;
        for (SObjectField field : values.keySet()) {
            Metadata.CustomMetadataValue value = new Metadata.CustomMetadataValue();
            value.field = field.getDescribe().getName();
            value.value = values.get(field);
            record.values.add(value);
        }
        Metadata.DeployContainer container = new Metadata.DeployContainer();
        container.addMetadata(record);
        return Metadata.Operations.enqueueDeployment(container, new Callback());
    }

    /** Logs failed saves; the settings tab detects success by reading the values back. */
    public class Callback implements Metadata.DeployCallback {
        public void handleResult(Metadata.DeployResult result, Metadata.DeployCallbackContext context) {
            if (result.status != Metadata.DeployStatus.Succeeded) {
                System.debug(
                    LoggingLevel.ERROR,
                    'Cloud Connector settings save failed (' + result.status + '): ' + result.errorMessage
                );
            }
        }
    }
}
