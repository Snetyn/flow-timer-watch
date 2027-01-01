package io.github.snetyn.flowwatch;

import java.net.URI;
import java.net.URLDecoder;
import java.util.Locale;
import java.util.regex.Pattern;

/** Only the existing HTTPS Flow origin is allowed in the embedded viewer. */
final class FlowPolicy {
    static final String ORIGIN = "https://snetyn.github.io";
    static final String PREFIX = "/flow-timer-watch/";
    static final String LATEST = ORIGIN + PREFIX + "checklist.html?watch=1&latest=1";
    private static final Pattern KEY = Pattern.compile("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$");
    static boolean allowed(String url) {
        try {
            URI u = new URI(url);
            String path = u.getPath();
            return "https".equalsIgnoreCase(u.getScheme()) && "snetyn.github.io".equalsIgnoreCase(u.getHost())
                && u.getUserInfo() == null && (u.getPort() == -1 || u.getPort() == 443)
                && path != null && path.startsWith(PREFIX)
                && !path.contains("/../") && !path.endsWith("/..") && !path.contains("\\");
        } catch (Exception e) { return false; }
    }
    static String pairingKey(String input) {
        if (input == null) return null;
        String s = input.trim();
        if (KEY.matcher(s.toLowerCase(Locale.ROOT)).matches()) return s.toLowerCase(Locale.ROOT);
        if (!allowed(s)) return null;
        try {
            URI link = new URI(s);
            String fragment = link.getRawFragment();
            if (fragment == null) return null;
            for (String p : fragment.split("&")) {
                if (!p.startsWith("token=")) continue;
                String t = URLDecoder.decode(p.substring(6), "UTF-8").toLowerCase(Locale.ROOT);
                if (KEY.matcher(t).matches()) return t;
            }
        } catch (Exception ignored) {}
        return null;
    }
    static String latest(long now, String key) {
        return LATEST + "&_flowFresh=" + now + (key == null ? "" : "#token=" + key);
    }
    static String lastGood(String url) {
        if (!allowed(url)) return null;
        try {
            URI u = new URI(url);
            String path = u.getPath();
            if (!path.matches("/flow-timer-watch/checklist-v[0-9]+\\.html")) return null;
            // Do not save an input token or arbitrary query in native preferences.
            return ORIGIN + path + "?watch=1";
        } catch(Exception e) { return null; }
    }

    /** Blank documents are an inert engine/frame bootstrap, never a Flow page. */
    static boolean internalBlank(String url) {
        return "about:blank".equals(url);
    }
    static String mainUrl(String url) {
        if (!allowed(url)) return null;
        try {
            URI u = new URI(url);
            // Watch Studio's embedded preview is not the main watch document.
            String query = u.getRawQuery();
            if (query != null) for (String part : query.split("&")) {
                if ("preview=1".equals(part)) return null;
            }
            int hash = url.indexOf('#');
            return hash < 0 ? url : url.substring(0, hash);
        } catch (Exception e) { return null; }
    }
    private static boolean sameDocument(String a, String b) {
        if (a == null || b == null) return false;
        try { return new URI(a).getPath().equals(new URI(b).getPath()); }
        catch (Exception e) { return false; }
    }

    /** Track top-level Flow loads; redirect cancellation and blank frames are not outages. */
    static final class LoadState {
        private int epoch;
        private String active;
        private boolean committed, completed;
        int begin(String url) {
            active = mainUrl(url);
            committed = completed = false;
            return ++epoch;
        }
        boolean start(String url) {
            if (mainUrl(url) == null) return false;
            begin(url);
            return true;
        }
        boolean commit(String url) {
            String safe = mainUrl(url);
            if (!sameDocument(active, safe)) return false;
            committed = true;
            return true;
        }
        boolean stop(boolean success) {
            if (!success || !committed) return false;
            completed = true;
            return true;
        }
        boolean mainError(String url) {
            String safe = mainUrl(url);
            return !committed && !completed && safe != null && safe.equals(active);
        }
        int epoch() { return epoch; }
        boolean pendingTimeout(int generation) {
            return epoch == generation && !committed && !completed;
        }
        boolean pendingError(int generation) {
            return epoch == generation && !committed && !completed;
        }
    }
}
