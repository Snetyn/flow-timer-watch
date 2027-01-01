package io.github.snetyn.flowwatch;
public final class FlowPolicyTest {
  private static void check(boolean value, String name) { if (!value) throw new AssertionError(name); }
  public static void main(String[] args) {
    final String key = "12345678-9abc-4def-8abc-1234567890ab";
    check(FlowPolicy.allowed(FlowPolicy.LATEST), "latest allowed");
    check(FlowPolicy.allowed(FlowPolicy.ORIGIN + FlowPolicy.PREFIX + "timeslice/"), "TimeSlice allowed");
    check(!FlowPolicy.allowed("http://snetyn.github.io/flow-timer-watch/checklist.html"), "no cleartext");
    check(!FlowPolicy.allowed("https://snetyn.github.io.evil.test/flow-timer-watch/checklist.html"), "no spoof host");
    check(!FlowPolicy.allowed("https://snetyn.github.io@evil.test/flow-timer-watch/checklist.html"), "no userinfo redirect");
    check(!FlowPolicy.allowed("https://snetyn.github.io/other-app"), "only Flow path");
    check(!FlowPolicy.allowed("https://snetyn.github.io/flow-timer-watch/%2e%2e/other"), "no traversal");
    check(!FlowPolicy.allowed("file:///data/local/tmp/x.html"), "no file URLs");
    check(!FlowPolicy.allowed(null), "null rejected");
    check(key.equals(FlowPolicy.pairingKey(" " + key.toUpperCase(java.util.Locale.ROOT) + " ")), "key normalization");
    check(key.equals(FlowPolicy.pairingKey(FlowPolicy.LATEST + "#token=" + key)), "pairing link");
    check(FlowPolicy.pairingKey("https://example.com/#token=" + key) == null, "wrong origin");
    check(FlowPolicy.pairingKey("not-a-key") == null, "invalid key rejected");
    check(FlowPolicy.latest(123, key).endsWith("&_flowFresh=123#token=" + key), "fragment passed");
    check(FlowPolicy.latest(123, null).endsWith("&_flowFresh=123"), "no stale token");
    check((FlowPolicy.ORIGIN+FlowPolicy.PREFIX+"checklist-v108.html?watch=1").equals(FlowPolicy.lastGood(FlowPolicy.ORIGIN+FlowPolicy.PREFIX+"checklist-v108.html?watch=1&_flowFresh=23#token="+key)), "retain only pinned safe URL");
    check(FlowPolicy.lastGood(FlowPolicy.LATEST) == null, "unversioned launcher not cached as last-good");
    System.out.println("PASS: URL allowlist, pairing, latest and previous-build sanitization.");
  }
}
