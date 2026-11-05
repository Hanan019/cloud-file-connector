/**
 * Thrown by storage providers. statusCode is the HTTP status when the error came from a callout.
 */
public with sharing class StorageProviderException extends Exception {
    public Integer statusCode;

    public StorageProviderException withStatus(Integer statusCode) {
        this.statusCode = statusCode;
        return this;
    }
}
