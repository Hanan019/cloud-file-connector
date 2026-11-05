/**
 * Fills {0}, {1} … in Custom Labels. String.format uses Java MessageFormat rules, where a single
 * quote starts a literal block: "can't … {0}" would drop the apostrophe and leave {0} unfilled.
 * Quotes are doubled first so label authors can write normal text.
 */
public with sharing class LabelFormatter {
    public static String format(String label, List<Object> values) {
        return String.format(label == null ? '' : label.replace('\'', '\'\''), values);
    }
}
