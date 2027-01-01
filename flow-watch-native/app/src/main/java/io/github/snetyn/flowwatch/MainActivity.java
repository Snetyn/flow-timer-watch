package io.github.snetyn.flowwatch;

import android.app.Activity;
import android.content.Context;
import android.content.SharedPreferences;
import android.net.http.SslError;
import android.os.Bundle;
import android.text.InputType;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowManager;
import android.view.inputmethod.InputMethodManager;
import android.webkit.CookieManager;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.SslErrorHandler;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

/** Dedicated Wear OS container: the Flow page handles its own list/dial gestures. */
public final class MainActivity extends Activity {
    private static final int BG = 0xff071013, INK = 0xffe6f4f1, MINT = 0xff71e9c2;
    private LockedWebView web;
    private FrameLayout root;
    private LinearLayout overlay;
    private SharedPreferences prefs;
    private boolean failed, retryingCache, backPending, destroying;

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
        // Preserve WebView DOM storage across launches. Never copy or clear browser/phone data.
        if (createViewer()) {
            if (prefs.getBoolean("paired_once", false)) latest(null);
            else showWelcome();
        }
    }

    private boolean createViewer() {
        try {
            if (WebView.getCurrentWebViewPackage() == null) {
                showProblem("WebView unavailable", "Your watch firmware has no Android WebView provider.");
                return false;
            }
            web = new LockedWebView(this);
            web.setBackgroundColor(BG);
            web.setHorizontalScrollBarEnabled(false);
            web.setVerticalScrollBarEnabled(false);
            web.setOverScrollMode(View.OVER_SCROLL_NEVER);
            WebSettings s = web.getSettings();
            s.setJavaScriptEnabled(true);
            s.setDomStorageEnabled(true);
            s.setUseWideViewPort(true);
            s.setLoadWithOverviewMode(false);
            s.setSupportZoom(false);
            s.setBuiltInZoomControls(false);
            s.setDisplayZoomControls(false);
            s.setTextZoom(100);
            s.setAllowFileAccess(false);
            s.setAllowContentAccess(false);
            s.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
            s.setJavaScriptCanOpenWindowsAutomatically(false);
            s.setSupportMultipleWindows(false);
            s.setCacheMode(WebSettings.LOAD_DEFAULT);
            CookieManager.getInstance().setAcceptThirdPartyCookies(web, false);
            web.setWebViewClient(new FlowClient());
            web.setWebChromeClient(new WebChromeClient());
            root.addView(web, 0, new FrameLayout.LayoutParams(-1, -1));
            return true;
        } catch (RuntimeException | LinkageError e) {
            destroyViewer();
            showProblem("WebView unavailable", "The embedded browser could not start on this firmware.");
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
        super.onWindowFocusChanged(focus);
        if (focus) fullscreen();
    }

    private void latest(String key) {
        if (web == null) return;
        removeOverlay();
        failed = false;
        retryingCache = false;
        web.getSettings().setCacheMode(WebSettings.LOAD_DEFAULT);
        web.loadUrl(FlowPolicy.latest(System.currentTimeMillis(), key));
    }

    private final class FlowClient extends WebViewClient {
        @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
            if (!request.isForMainFrame()) return false;
            return reject(request.getUrl().toString());
        }
        @Override public boolean shouldOverrideUrlLoading(WebView view, String url) { return reject(url); }
        private boolean reject(String url) {
            if (FlowPolicy.allowed(url)) return false;
            Toast.makeText(MainActivity.this, "External link — open it on your phone.", Toast.LENGTH_SHORT).show();
            return true;
        }
        @Override public void onPageFinished(WebView view, String url) {
            if (view != web || failed || !FlowPolicy.allowed(url)) return;
            String saved = FlowPolicy.lastGood(url);
            if (saved != null) prefs.edit().putString("last_good", saved).apply();
            web.scrollTo(0, 0);
            fullscreen();
        }
        @Override public void onReceivedError(WebView view, WebResourceRequest req, WebResourceError error) {
            if (req.isForMainFrame() && view == web) offline();
        }
        @Override public void onReceivedHttpError(WebView view, WebResourceRequest req, WebResourceResponse error) {
            if (req.isForMainFrame() && view == web) offline();
        }
        @Override public void onReceivedSslError(WebView view, SslErrorHandler handler, SslError error) {
            handler.cancel();
            if (view == web && FlowPolicy.allowed(error.getUrl())) {
                failed = true;
                showProblem("Secure connection failed", "Check the watch time and network. No certificate bypass.");
            }
        }
        @Override public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
            if (view == web) {
                destroyViewer();
                showProblem("Flow viewer stopped", "Restart the viewer to reconnect.");
            }
            return true;
        }
    }

    private void offline() {
        if (web == null || failed) return;
        failed = true;
        String last = prefs.getString("last_good", null);
        // Only try the previous public pinned build once, never a saved token or arbitrary URL.
        if (!retryingCache && last != null && FlowPolicy.allowed(last)) {
            retryingCache = true;
            web.post(() -> {
                if (web == null || destroying) return;
                failed = false;
                web.getSettings().setCacheMode(WebSettings.LOAD_CACHE_ELSE_NETWORK);
                web.loadUrl(last);
            });
            return;
        }
        showProblem("Flow is offline", "Connect your watch or try again.");
    }

    /** Hardware Back first closes Flow's own panel; otherwise open the shell menu. */
    @Override public void onBackPressed() {
        if (overlay != null) { showShellMenu(); return; }
        if (web == null) { showShellMenu(); return; }
        if (backPending) return;
        backPending = true;
        final LockedWebView current = web;
        String script = "(function(){try{return typeof closeTopMenu==='function' && !!closeTopMenu();}catch(e){return false;}})()";
        if (!FlowPolicy.allowed(current.getUrl())) {
            backPending = false; showShellMenu(); return;
        }
        current.evaluateJavascript(script, result -> {
            backPending = false;
            if (destroying || web != current) return;
            if (!"true".equals(result)) showShellMenu();
        });
        // Recover even if a renderer is stalled.
        current.postDelayed(() -> { if (backPending && !destroying) { backPending = false; showShellMenu(); } }, 900);
    }

    private void showWelcome() {
        panel("Flow Watch", "Use your existing Flow pairing link or key.");
        addButton("Pair Flow", this::showPairing);
        addButton("Open without pairing", () -> {
            prefs.edit().putBoolean("paired_once", true).apply();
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
            prefs.edit().putBoolean("paired_once", true).apply();
            if (web != null || createViewer()) latest(key);
        });
        addButton("Back", this::showShellMenu);
        field.requestFocus();
    }

    private void showShellMenu() {
        panel("Flow Watch", "Native shell 0.1.0");
        addButton("Return to Flow", () -> {
            if (web == null) { if (createViewer()) latest(null); }
            else if (failed || !FlowPolicy.allowed(web.getUrl())) latest(null);
            else removeOverlay();
        });
        addButton("Reload latest", () -> { if (web != null || createViewer()) latest(null); });
        addButton("Pair / change key", this::showPairing);
        addButton("Close", this::finish);
    }

    private void showProblem(String title, String note) {
        panel(title, note);
        addButton("Retry", () -> {
            if (web != null || createViewer()) {
                if (prefs.getBoolean("paired_once", false)) latest(null); else showWelcome();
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
    }

    @Override protected void onResume() { super.onResume(); if (web != null) web.onResume(); fullscreen(); }
    @Override protected void onPause() { if (web != null) web.onPause(); super.onPause(); }
    private void destroyViewer() {
        if (web == null) return;
        LockedWebView w = web; web = null;
        root.removeView(w);
        try { w.destroy(); } catch (RuntimeException ignored) {}
    }
    @Override protected void onDestroy() { destroying = true; destroyViewer(); super.onDestroy(); }

    /**
     * No Samsung Internet gesture layer, no native zoom or overscroll.
     * Do NOT consume touch input here: the actual Flow DOM must get its drags.
     */
    static final class LockedWebView extends WebView {
        LockedWebView(Context context) { super(context); }
        @Override public boolean onTouchEvent(MotionEvent event) {
            if (getParent() != null) getParent().requestDisallowInterceptTouchEvent(true);
            return super.onTouchEvent(event);
        }
        @Override public void scrollTo(int x, int y) { super.scrollTo(0, 0); }
        @Override protected void onOverScrolled(int x, int y, boolean clampedX, boolean clampedY) {
            super.onOverScrolled(0, 0, true, true);
        }
        @Override protected void onScrollChanged(int x, int y, int oldX, int oldY) {
            super.onScrollChanged(x, y, oldX, oldY);
            if (x != 0 || y != 0) post(() -> scrollTo(0, 0));
        }
    }
}
