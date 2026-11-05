/**
 * Writes Cloud_Connector_Setting__mdt values. Behind an interface because Apex tests can't
 * enqueue metadata deployments (ADR-0009).
 */
public interface ISettingsDeployer {
    /** Updates the Default record with these field values. Returns the deployment job id. */
    String deploy(Map<SObjectField, Object> values);
}
