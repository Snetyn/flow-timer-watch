package io.github.snetyn.flowwatch;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.text.InputType;
import android.util.Log;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;
import java.util.List;
import org.mozilla.geckoview.AllowOrDeny;
import org.mozilla.geckoview.GeckoResult;
import org.mozilla.geckoview.GeckoRuntime;
import org.mozilla.geckoview.GeckoRuntimeSettings;
import org.mozilla.geckoview.GeckoSession;
import org.mozilla.geckoview.GeckoSessionSettings;
import org.mozilla.geckoview.GeckoView;
import org.mozilla.geckoview.WebRequestError;

/** Self-contained Firefox GeckoView engine for firmware with no system WebView. */
public final class MainActivity extends Activity {
    private static final int BG = 0xff071013, INK = 0xffe6f4f1, MINT = 0xff71e9c2;
    private static GeckoRuntime runtime;
    private GeckoSession session;
    private GeckoView web;
    private FrameLayout root;
    private LinearLayout overlay;
    private SharedPreferences prefs;
    private String currentUrl;
    private boolean failed, retryingCache, destroying, offlineOverlay;
    private final FlowPolicy.LoadState load = new FlowPolicy.LoadState();

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        prefs = getSharedPreferences("flow_watch_shell", MODE_PRIVATE);
        root = new FrameLayout(this);
        root.setBackgroundColor(BG);
        root.setClipChildren(true);
        root.setClipToPadding(true);
        setContentView(root);
        getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
        fullscreen();
        if (createViewer()) {
            if (prefs.getBoolean("gecko_paired_once", false)) latest(null);
            else showWelcome();
        }
    }

    private boolean createViewer() {
        try {
            if (runtime == null) {
                runtime = GeckoRuntime.create(getApplicationContext(), new GeckoRuntimeSettings.Builder().build());
                runtime.getSettings().setForceUserScalableEnabled(false);
                runtime.getSettings().setInputAutoZoomEnabled(false);
                runtime.getSettings().setFontInflationEnabled(false);
            }
            session = new GeckoSession();
            session.getSettings().setUserAgentMode(GeckoSessionSettings.USER_AGENT_MODE_MOBILE);
            session.getSettings().setViewportMode(GeckoSessionSettings.VIEWPORT_MODE_MOBILE);
            session.setContentDelegate(new GeckoSession.ContentDelegate() {
                @Override public void onCrash(GeckoSession s) {
                    if (s == session && !destroying) {
                        destroyViewer(); showProblem("Flow engine stopped", "Try restarting the viewer.");
                    }
                }
            });
            session.setNavigationDelegate(new GeckoSession.NavigationDelegate() {
                @Override public GeckoResult<AllowOrDeny> onLoadRequest(GeckoSession s, LoadRequest req) {
                    if (FlowPolicy.allowed(req.uri) || FlowPolicy.internalBlank(req.uri))
                        return GeckoResult.fromValue(AllowOrDeny.ALLOW);
                    Toast.makeText(MainActivity.this, "External link — open it on your phone.", Toast.LENGTH_SHORT).show();
                    return GeckoResult.fromValue(AllowOrDeny.DENY);
                }
                @Override public void onLocationChange(GeckoSession s, String url,
                        List<GeckoSession.PermissionDelegate.ContentPermission> perms, Boolean gesture) {
                    if (s != session || destroying || !load.commit(url)) return;
                    currentUrl = url;
                    failed = false;
                    if (offlineOverlay) removeOverlay();
                    Log.d("FlowWatch", "Main Flow document committed");
                }
                @Override public GeckoResult<String> onLoadError(GeckoSession s, String uri, WebRequestError error) {
                    if (s == session && !destroying && load.mainError(uri)) {
                        int generation = load.epoch();
                        Log.d("FlowWatch", "Main document error; waiting for redirects/recovery");
                        root.postDelayed(() -> {
                            if (s == session && !destroying && load.pendingError(generation)) offline();
                        }, 2200);
                    }
                    return GeckoResult.fromValue(null);
                }
            });
            session.setProgressDelegate(new GeckoSession.ProgressDelegate() {
                @Override public void onPageStart(GeckoSession s, String url) {
                    if (s != session || destroying || !load.start(url)) return;
                    watchForTimeout(s);
                }
                @Override public void onPageStop(GeckoSession s, boolean success) {
                    if (s != session || destroying) return;
                    // Gecko reports false stops for normal redirects and replaced loads.
                    // Never cover the visible page just because an intermediate stop failed.
                    if (load.stop(success)) {
                        failed = false;
                        if (offlineOverlay) removeOverlay();
                        String saved = FlowPolicy.lastGood(currentUrl);
                        if (saved != null) prefs.edit().putString("gecko_last_good", saved).apply();
                        Log.d("FlowWatch", "Flow load completed");
                    }
                }
            });
            session.setPromptDelegate(new GeckoSession.PromptDelegate() {
                @Override public GeckoResult<PromptResponse> onAlertPrompt(GeckoSession s, AlertPrompt prompt) {
                    GeckoResult<PromptResponse> result = new GeckoResult<>();
                    new AlertDialog.Builder(MainActivity.this).setMessage(prompt.message)
                        .setPositiveButton("OK", (d,w) -> result.complete(prompt.dismiss()))
                        .setOnCancelListener(d -> result.complete(prompt.dismiss())).show();
                    return result;
                }
                @Override public GeckoResult<PromptResponse> onButtonPrompt(GeckoSession s, ButtonPrompt prompt) {
                    GeckoResult<PromptResponse> result = new GeckoResult<>();
                    new AlertDialog.Builder(MainActivity.this).setMessage(prompt.message)
                        .setPositiveButton("OK", (d,w) -> result.complete(prompt.confirm(ButtonPrompt.Type.POSITIVE)))
                        .setNegativeButton("Cancel", (d,w) -> result.complete(prompt.confirm(ButtonPrompt.Type.NEGATIVE)))
                        .setOnCancelListener(d -> result.complete(prompt.dismiss())).show();
                    return result;
                }
            });
            session.open(runtime);
            web = new GeckoView(this);
            web.setBackgroundColor(BG);
            web.setOverScrollMode(View.OVER_SCROLL_NEVER);
            web.setSession(session);
            root.addView(web, 0, new FrameLayout.LayoutParams(-1, -1));
            return true;
        } catch (RuntimeException | LinkageError e) {
            destroyViewer();
            showProblem("Engine unavailable", "The embedded engine could not initialize on this watch.");
            return false;
        }
    }

    private void fullscreen() {
        getWindow().getDecorView().setSystemUiVisibility(
            View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_FULLSCREEN
              | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_STABLE
              | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
    }
    @Override public void onWindowFocusChanged(boolean focus) {
        super.onWindowFocusChanged(focus); if (focus) fullscreen();
    }

    private void latest(String key) {
        if (session == null) return;
        removeOverlay();
        failed = false;
        retryingCache = false;
        loadFlow(FlowPolicy.latest(System.currentTimeMillis(), key));
    }

    private void loadFlow(String url) {
        GeckoSession s = session;
        if (s == null || destroying) return;
        load.begin(url);
        watchForTimeout(s);
        s.loadUri(url);
    }

    private void watchForTimeout(GeckoSession s) {
        int generation = load.epoch();
        root.postDelayed(() -> {
            if (s == session && !destroying && load.pendingTimeout(generation)) {
                Log.d("FlowWatch", "No Flow document committed within 25 seconds");
                offline();
            }
        }, 25000);
    }

    private void offline() {
        if (session == null || failed || destroying) return;
        failed = true;
        // Don't interrupt the user while they are deliberately using the shell/pairing menu.
        if (overlay != null && !offlineOverlay) return;
        String last = prefs.getString("gecko_last_good", null);
        if (!retryingCache && last != null && FlowPolicy.allowed(last)) {
            retryingCache = true;
            failed = false;
            loadFlow(last);
            return;
        }
        showProblem("Flow is offline", "Connect your watch or try again.");
        offlineOverlay = true;
    }

    // The webpage handles its own panel exits; native Back provides shell controls.
    @Override public void onBackPressed() { showShellMenu(); }

    private void showWelcome() {
        panel("Flow Watch", "Use your existing Flow pairing link or key.");
        addButton("Pair Flow", this::showPairing);
        addButton("Open without pairing", () -> {
            prefs.edit().putBoolean("gecko_paired_once", true).apply();
            latest(null);
        });
    }

    private void showPairing() {
        panel("Pair Flow", "Paste your existing key or watch pairing link.");
        EditText field = new EditText(this);
        field.setTextSize(13);
        field.setSingleLine(true);
        field.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        field.setHint("Pairing key / link");
        field.setTextColor(INK);
        field.setHintTextColor(0xff9aaeb0);
        field.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
        field.setSaveEnabled(false);
        overlay.addView(field, new LinearLayout.LayoutParams(-1, -2));
        addButton("Connect", () -> {
            String key = FlowPolicy.pairingKey(field.getText().toString());
            if (key == null) { field.setError("Invalid Flow key or link"); return; }
            ((InputMethodManager)getSystemService(INPUT_METHOD_SERVICE)).hideSoftInputFromWindow(field.getWindowToken(), 0);
            field.getText().clear();
            prefs.edit().putBoolean("gecko_paired_once", true).apply();
            if (session != null || createViewer()) latest(key);
        });
        addButton("Back", this::showShellMenu);
        field.requestFocus();
    }

    private void showShellMenu() {
        panel("Flow Watch", "Engine 0.2.2 · Home to exit");
        addButton("Return to Flow", () -> {
            if (session == null) { if (createViewer()) latest(null); }
            else if (failed || !FlowPolicy.allowed(currentUrl)) latest(null);
            else removeOverlay();
        });
        addButton("Reload latest", () -> { if (session != null || createViewer()) latest(null); });
        addButton("Pair / change key", this::showPairing);
        addButton("Close", this::finish);
    }

    private void showProblem(String title, String note) {
        panel(title, note);
        addButton("Retry", () -> {
            if (session != null || createViewer()) {
                if (prefs.getBoolean("gecko_paired_once", false)) latest(null); else showWelcome();
            }
        });
        addButton("Close", this::finish);
    }

    /** Compact native screens kept inside a centered round-safe region. */
    private void panel(String title, String note) {
        removeOverlay();
        overlay = new LinearLayout(this);
        overlay.setOrientation(LinearLayout.VERTICAL);
        overlay.setGravity(Gravity.CENTER_HORIZONTAL | Gravity.CENTER_VERTICAL);
        overlay.setBackgroundColor(BG);
        int outer = Math.round(getResources().getDisplayMetrics().widthPixels * 0.16f);
        overlay.setPadding(outer, 0, outer, 0);
        overlay.setClickable(true);
        root.addView(overlay, new FrameLayout.LayoutParams(-1, -1));
        TextView heading = new TextView(this);
        heading.setText(title); heading.setTextColor(MINT); heading.setTextSize(17);
        heading.setGravity(Gravity.CENTER);
        overlay.addView(heading, new LinearLayout.LayoutParams(-1, -2));
        TextView subtitle = new TextView(this);
        subtitle.setText(note); subtitle.setTextSize(11); subtitle.setTextColor(INK);
        subtitle.setGravity(Gravity.CENTER);
        overlay.addView(subtitle, new LinearLayout.LayoutParams(-1, -2));
    }

    private void addButton(String text, Runnable click) {
        Button b = new Button(this);
        b.setText(text); b.setAllCaps(false); b.setTextSize(12); b.setMinHeight(0);
        b.setMinimumHeight(0); b.setPadding(0, 0, 0, 0);
        int dp = Math.round(34 * getResources().getDisplayMetrics().density);
        overlay.addView(b, new LinearLayout.LayoutParams(-1, dp));
        b.setOnClickListener(v -> click.run());
    }
    private void removeOverlay() {
        if (overlay != null) { root.removeView(overlay); overlay = null; }
        offlineOverlay = false;
    }


    @Override protected void onResume() { super.onResume(); if (session != null) session.setActive(true); fullscreen(); }
    @Override protected void onPause() { if (session != null) session.setActive(false); super.onPause(); }
    private void destroyViewer() {
        GeckoSession s = session; session = null;
        if (web != null) {
            GeckoView w = web; web = null; root.removeView(w);
            try { w.releaseSession(); } catch (RuntimeException ignored) {}
        }
        if (s != null) try { s.close(); } catch (RuntimeException ignored) {}
    }
    @Override protected void onDestroy() { destroying = true; destroyViewer(); super.onDestroy(); }
}
