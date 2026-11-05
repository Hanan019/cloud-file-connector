import { formatBytes, formatLabel, errorMessage } from "c/cloudConnectorUtils";

describe("cloudConnectorUtils", () => {
    it("formats bytes", () => {
        expect(formatBytes(undefined)).toBe("c.CFC_Unlimited");
        expect(formatBytes(512)).toBe("512 B");
        expect(formatBytes(2048)).toBe("2.0 KB");
        expect(formatBytes(9043238934)).toBe("8.4 GB");
    });

    it("fills label placeholders and keeps unknown ones", () => {
        expect(formatLabel("{0} of {1} accounts", [2, 3])).toBe("2 of 3 accounts");
        expect(formatLabel("Hi {0} {2}", ["Ada"])).toBe("Hi Ada {2}");
        expect(formatLabel(undefined, [])).toBe("");
    });

    it("reads error messages", () => {
        expect(errorMessage({ body: { message: "No access" } })).toBe("No access");
        expect(errorMessage(new Error("Boom"))).toBe("Boom");
        expect(errorMessage("plain")).toBe("plain");
    });
});
