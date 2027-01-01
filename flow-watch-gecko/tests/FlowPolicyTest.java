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
    check(FlowPolicy.internalBlank("about:blank"), "allow inert blank bootstrap");
    check(!FlowPolicy.internalBlank("about:config"), "don't allow other internal pages");
    final String pinned = FlowPolicy.ORIGIN + FlowPolicy.PREFIX + "checklist-v108.html?watch=1";
    final String preview = FlowPolicy.ORIGIN + FlowPolicy.PREFIX + "checklist-v108.html?preview=1";
    FlowPolicy.LoadState loads = new FlowPolicy.LoadState();
    int launcher = loads.begin(FlowPolicy.LATEST + "&_flowFresh=123#token=" + key);
    check(!loads.stop(false), "redirect cancellation is not a completed load");
    check(loads.start(pinned), "redirect starts real watch document");
    check(!loads.pendingTimeout(launcher) && !loads.pendingError(launcher), "stale launcher callbacks ignored");
    int current = loads.epoch();
    check(!loads.start("about:blank") && !loads.commit("about:blank"), "blank frame is ignored");
    check(!loads.start(preview) && !loads.commit(preview) && !loads.mainError(preview), "preview iframe is not main navigation");
    check(!loads.mainError("about:blank") && !loads.mainError("https://example.com/"), "non-main failures ignored");
    check(loads.commit(pinned), "main Flow document committed");
    check(!loads.stop(false), "late redirect stop must not hide committed UI");
    check(!loads.pendingTimeout(current), "visible main document does not time out");
    check(!loads.pendingError(current) && !loads.mainError(pinned), "late errors do not cover a visible document");
    check(loads.stop(true), "successful stop completes committed Flow");
    check(!loads.mainError(pinned) && !loads.pendingError(current), "successful Flow stays visible");
    int retry = loads.begin(pinned);
    check(loads.mainError(pinned) && loads.pendingError(retry), "current main document error can be surfaced");
    check(loads.pendingTimeout(retry), "real no-commit outage times out");
    check(loads.start(pinned + "&_flowFresh=456") && !loads.pendingError(retry), "new refresh cancels old error");
    check(loads.commit(pinned), "same document history cleanup accepted");
    check(loads.stop(true), "successful recovery");
    System.out.println("PASS: URL policy, pairing, cache sanitization, redirects, blank/preview frames, real main failures and recovery.");
  }
}
