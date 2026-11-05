/**
 * Records what would be deployed instead of enqueueing a metadata deployment (not allowed in tests).
 */
@IsTest
public class FakeSettingsDeployer implements ISettingsDeployer {
    public static final String JOB_ID = '0Af000000000001AAA';

    public Map<SObjectField, Object> lastValues;
    public Integer calls = 0;

    public String deploy(Map<SObjectField, Object> values) {
        calls += 1;
        lastValues = values;
        return JOB_ID;
    }
}
