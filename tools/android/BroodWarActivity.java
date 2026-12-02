package com.wargame.broodwar;

import android.app.Activity;
import android.content.res.AssetManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.webkit.JavascriptInterface;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;

public final class BroodWarActivity extends Activity {
    private static final String HOST = "appassets.androidplatform.net";
    private static final String WEB_ROOT = "/broodwar/";
    private static final String FILES = "/api/broodwar/files/";
    private static final String ASSETS = "broodwar/";
    private static final String MANIFEST = "manifest.json";
    private static final Map<String, String> RESPONSE_HEADERS = new HashMap<>();
    static {
        RESPONSE_HEADERS.put("Cache-Control", "no-store");
        RESPONSE_HEADERS.put("X-Content-Type-Options", "nosniff");
    }
    private WebView webView;

    static boolean hasBundle(AssetManager assets) {
        try (InputStream manifest = assets.open(ASSETS + MANIFEST)) {
            return manifest.read() != -1;
        } catch (IOException missing) {
            return false;
        }
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (!hasBundle(getAssets())) {
            finish();
            return;
        }
        webView = new WebView(this);
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setMediaPlaybackRequiresUserGesture(false);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        webView.setWebViewClient(new WebViewClient() {
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                return serve(request);
            }

            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                return !isBundleOrigin(request.getUrl()) || !WEB_ROOT.equals(request.getUrl().getPath());
            }
        });
        webView.addJavascriptInterface(new HostBridge(), "WargameHost");
        setContentView(webView);
        webView.loadUrl("https://" + HOST + WEB_ROOT);
    }

    private static boolean isBundleOrigin(Uri url) {
        return "https".equals(url.getScheme()) && HOST.equals(url.getEncodedAuthority());
    }

    private WebResourceResponse serve(WebResourceRequest request) {
        Uri url = request.getUrl();
        boolean head = "HEAD".equals(request.getMethod());
        String path = url.getPath();
        String asset = isBundleOrigin(url) && path != null ? assetPath(path) : null;
        if (asset != null && (head || "GET".equals(request.getMethod()))) {
            try {
                InputStream stream = getAssets().open(ASSETS + asset, AssetManager.ACCESS_STREAMING);
                if (head) {
                    stream.close();
                    stream = emptyBody();
                }
                String mime = contentType(asset);
                String encoding = mime.startsWith("text/") || mime.endsWith("json") ? "UTF-8" : null;
                return new WebResourceResponse(mime, encoding, 200, "OK", RESPONSE_HEADERS, stream);
            } catch (IOException missing) {
                // Block missing files here so WebView never falls through to the network.
            }
        }
        return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found", RESPONSE_HEADERS, emptyBody());
    }

    private static InputStream emptyBody() {
        return new ByteArrayInputStream(new byte[0]);
    }

    private static String assetPath(String path) {
        if ("/api/broodwar/manifest".equals(path)) return MANIFEST;
        if (path.startsWith(FILES)) {
            String relative = path.substring(FILES.length());
            String name = relative.startsWith("maps/") ? relative.substring("maps/".length()) : relative;
            if (name.isEmpty() || name.startsWith(".") || name.contains("/") || name.contains("\\")
                    || name.chars().anyMatch(Character::isISOControl)) {
                return null;
            }
            String lower = name.toLowerCase(Locale.ROOT);
            if (lower.endsWith(".scm") || lower.endsWith(".scx") || (name.equals(relative) && lower.endsWith(".mpq"))) {
                return "files/" + relative;
            }
            return null;
        }
        if (!path.startsWith(WEB_ROOT)) return null;
        return switch (path.substring(WEB_ROOT.length())) {
            case "", "index.html" -> "index.html";
            case "broodwar.js", "assets.js", "engine-worker.js", "broodwar.css", "manifest.webmanifest",
                MANIFEST, "wasm/openbw.js", "wasm/openbw.wasm" -> path.substring(WEB_ROOT.length());
            default -> null;
        };
    }

    private static String contentType(String asset) {
        if (asset.endsWith(".html")) return "text/html";
        if (asset.endsWith(".js")) return "text/javascript";
        if (asset.endsWith(".css")) return "text/css";
        if (asset.endsWith(".json")) return "application/json";
        if (asset.endsWith(".webmanifest")) return "application/manifest+json";
        if (asset.endsWith(".wasm")) return "application/wasm";
        return "application/octet-stream";
    }

    @Override
    public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        if (focused) hideSystemBars();
    }

    @SuppressWarnings("deprecation")
    private void hideSystemBars() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            WindowInsetsController controller = getWindow().getInsetsController();
            if (controller != null) {
                controller.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                controller.hide(WindowInsets.Type.systemBars());
            }
        } else {
            getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                | View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION);
        }
    }

    @Override
    @SuppressWarnings("deprecation")
    public void onBackPressed() {
        finish();
    }

    @Override
    protected void onPause() {
        if (webView != null) webView.onPause();
        super.onPause();
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (webView != null) webView.onResume();
    }

    @Override
    protected void onDestroy() {
        if (webView != null) {
            webView.removeJavascriptInterface("WargameHost");
            webView.stopLoading();
            setContentView(new View(this));
            webView.destroy();
            webView = null;
        }
        super.onDestroy();
    }

    private final class HostBridge {
        @JavascriptInterface
        public void close() {
            runOnUiThread(BroodWarActivity.this::finish);
        }
    }
}
