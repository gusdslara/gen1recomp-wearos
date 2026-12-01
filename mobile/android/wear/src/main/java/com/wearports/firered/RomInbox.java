package com.wearports.firered;

import android.Manifest;
import android.app.Activity;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.content.pm.PackageManager;
import android.net.ConnectivityManager;
import android.net.LinkAddress;
import android.net.LinkProperties;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.NetworkRequest;
import android.net.Uri;
import android.net.wifi.SoftApConfiguration;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.Environment;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import android.provider.Settings;
import android.util.Log;

import com.google.zxing.BarcodeFormat;
import com.google.zxing.EncodeHintType;
import com.google.zxing.common.BitMatrix;
import com.google.zxing.qrcode.QRCodeWriter;
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.RandomAccessFile;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.NetworkInterface;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URLDecoder;
import java.security.MessageDigest;
import java.util.ArrayDeque;
import java.util.Collections;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * Gets the FireRed ROM onto the watch while the game waits for it
 * (src/shell/WatchInbox.lua shows the round "send a game" screen).
 *
 *  - Wi-Fi: brings Wi-Fi up (a watch paired to a phone keeps it off), runs a
 *    tiny HTTP server and publishes its URL plus a QR code of it.  A phone or
 *    PC on the same network (or a phone sharing its hotspot with the watch)
 *    opens the page, picks the .gba and sends it.
 *  - Watch network (no router): on request (long press on the watch screen)
 *    the watch opens its own local Wi-Fi (LocalOnlyHotspot).  The watch shows
 *    a join QR (step 1) and then the page QR (step 2).  It also opens by
 *    itself when there is no Wi-Fi address after {@link #AUTO_HOTSPOT_MS}.
 *  - Bluetooth: the companion phone app (mobile/android/companion, same
 *    applicationId and signing key) sends the file through the Wear OS Data
 *    Layer ({@link RomLink}); it switches to plain HTTP by itself when it can
 *    reach the watch's address.
 *  - Storage: looks for .gba files anywhere in the watch's shared storage
 *    (Download/, Documents/, ...).  On Wear OS 4+ other apps' files are only
 *    visible with "All files access", which the watch screen offers to open.
 *
 * Whatever arrives is checked (size, cartridge header, SHA-1): a Game Boy,
 * Game Boy Color or Game Boy Advance Pokémon ROM goes to the game's save
 * folder, where the launcher shell (src/shell/Inbox.lua) imports it and Lua
 * verifies its SHA-1; a translated FireRed goes to idioma/ for
 * src/core/WatchTranslate.lua.  Every file is placed on its own (an upload
 * of several files is just several uploads).
 *
 * Talks to Lua through two small files in getExternalFilesDir() (path in
 * POKEPORT_ROM_INBOX): rom_inbox_ctl.txt (Lua -> here: want, save folder,
 * permission requests, watch network on/off) and rom_inbox_status.txt (here
 * -> Lua: Wi-Fi, URL, QR, watch network, progress, messages).  Does nothing
 * unless Lua asks; the thread stays parked (one small file read every few
 * seconds) so the launcher can ask again for another game later.
 *
 * While uploads are taken a small foreground service ({@link KeepAlive})
 * holds a partial wake lock and a Wi-Fi lock, so a dark or locked watch keeps
 * receiving.
 */
final class RomInbox implements Runnable {

    private static final String TAG = "RomInbox";
    static final String USA_SHA1 = "41cb23d8dccc8ebd7c649cd8fbb58eeace6e2fdc";
    static final long ROM_SIZE = 16L * 1024 * 1024;
    static final long GB_SIZE = 1024L * 1024;
    static final long GBC_SIZE = 2L * 1024 * 1024;
    static final long MAX_UPLOAD = 64L * 1024 * 1024;
    /** Runtime permission request code for the watch network (see WearGameActivity). */
    static final int PERMISSION_REQUEST = 0x5A1;
    /**
     * After a file is placed Lua starts importing and stops asking, but the
     * same send may still carry more files (the language ROMs): keep serving
     * this long after the last one (or until the game has booted).
     */
    private static final long GRACE_MS = 180000;
    private volatile long lastPlacedAt;
    private volatile boolean done;

    private final Activity activity;
    private final File ctlFile;
    private final File statusFile;
    final String lang;
    private final long bornAt = System.currentTimeMillis();
    private final Handler mainHandler = new Handler(Looper.getMainLooper());

    // from Lua
    private volatile boolean want;
    private volatile boolean everWanted;
    private volatile File saveDir;
    private int permAsked;

    // Wi-Fi
    private ConnectivityManager cm;
    private ConnectivityManager.NetworkCallback wifiCallback;
    private volatile String wifi = "off";   // off | starting | on | none
    /** IPv4 of the Wi-Fi network the watch is on (its LinkProperties), else wlan0's. */
    private volatile String ip;
    private long wifiRetryAt;
    /** No Wi-Fi address for this long while Lua asks: open the watch network by itself. */
    static final long AUTO_HOTSPOT_MS = 10000;
    /** Since when Lua has asked with no Wi-Fi address (0 = has one, or not asked). */
    private long noIpSince;
    private boolean autoHotspotTried;

    // keep alive (screen off / locked): null = not running, else the Wi-Fi lock wanted
    private Boolean keepAlive;

    // HTTP
    private volatile ServerSocket server;
    private volatile int port;
    private String qrUrl;
    private String qrRows;
    private int qrSize;

    // Bluetooth (companion phone app)
    private RomLink link;
    private String announcedUrl;

    // Watch network (LocalOnlyHotspot)
    private boolean hotspotCtl;                  // last value Lua asked for
    private volatile boolean hotspotWanted;
    private volatile WifiManager.LocalOnlyHotspotReservation reservation;
    private volatile String hotspot = "off";     // off | starting | on
    private volatile int hotspotFails;           // Lua shows a note when this grows
    private volatile String hotspotSsid;
    private volatile String hotspotIp;
    private volatile String joinRows;
    private volatile int joinSize;

    // what Lua shows
    private volatile String state = "idle"; // idle | waiting | receiving | checking | accepted | error
    private volatile int progress = -1;
    private volatile String msg = "";
    private volatile String via = "";       // wifi | bt while a file comes in
    private String lastStatus;
    /** One upload at a time, whichever way it comes (the temp file is shared). */
    private final AtomicBoolean busy = new AtomicBoolean();

    // Resume: a cut upload keeps its bytes in .inbox/upload.tmp; the sender
    // asks how much arrived (GET /have, or "have" in a Bluetooth result) and
    // sends the rest.  Dropped after PART_MS without a new piece.
    private static final long PART_MS = 180000;
    private volatile String partName;
    private volatile long partSize;
    private volatile long partAt;
    // the last file placed, so a resend whose answer was lost is not placed twice
    private volatile String doneName;
    private volatile long doneSize;
    private volatile Verdict doneVerdict;

    // storage scan
    private final Map<String, Long> seen = new HashMap<>();
    private long nextScan;

    RomInbox(Activity activity, File dir) {
        this.activity = activity;
        this.ctlFile = new File(dir, "rom_inbox_ctl.txt");
        this.statusFile = new File(dir, "rom_inbox_status.txt");
        this.lang = Locale.getDefault().getLanguage();
        // a request left by an earlier run must not start anything
        ctlFile.delete();
        statusFile.delete();
    }

    void start() {
        Thread t = new Thread(this, "rom-inbox");
        t.setDaemon(true);
        t.start();
    }

    @Override
    public void run() {
        while (true) {
            try {
                tick();
            } catch (Throwable e) {
                Log.w(TAG, "tick", e);
            }
            try {
                // nothing asked for (the game is running, or a ROM imports):
                // look in less often; the launcher may ask again any time
                Thread.sleep(serving() ? 600 : 3000);
            } catch (InterruptedException e) {
                stopAll();
                return;
            }
        }
    }

    /**
     * Uploads are taken: Lua wants a ROM, a file is coming in, or one was
     * just placed and more of the same send may follow.
     */
    private boolean serving() {
        if (done) return false;
        return want || busy.get()
                || (lastPlacedAt > 0 && System.currentTimeMillis() - lastPlacedAt < GRACE_MS);
    }

    private void tick() {
        readCtl();
        if (!serving()) {
            stopAll();
        } else if (saveDir != null) {
            long now0 = System.currentTimeMillis();
            if (want) {
                everWanted = true;
                if (state.equals("idle")) state = "waiting";
            }
            ensureServer();
            // Most watches have one Wi-Fi radio: a station request or a Wi-Fi
            // lock makes Wear OS turn the station back on, which tears the
            // watch network down right after it starts.  Let go of both
            // while the watch network is wanted or on.
            boolean watchNet = hotspotWanted || reservation != null;
            if (watchNet) releaseWifi(); else ensureWifi();
            keepAlive(!watchNet);
            // Counted from when the address went away, so a short Wi-Fi drop
            // (the screen going off, a roam) does not open the watch network.
            if (!want || watchNet || ip != null) noIpSince = 0;
            else if (noIpSince == 0) noIpSince = now0;
            if (noIpSince > 0 && !autoHotspotTried && !busy.get()
                    && now0 - noIpSince >= AUTO_HOTSPOT_MS) {
                // nowhere to connect (no known Wi-Fi in range)
                autoHotspotTried = true;
                Log.i(TAG, "No Wi-Fi address: starting the watch network");
                mainHandler.post(this::startHotspot);
            }
            ensureLink();
            if (reservation != null) hotspotIp = apIp(ip);
            String url = url();
            if (link != null && !Objects.equals(url, announcedUrl)) {
                // the phone app switches to the faster Wi-Fi route by itself
                announcedUrl = url;
                link.announce();
            }
            long now = System.currentTimeMillis();
            if (want && now >= nextScan) {
                nextScan = now + 4000;
                scanStorage();
            }
        }
        dropStalePart();
        writeStatus();
    }

    /** A cut upload nobody resumed: forget it (Lua stops showing it as receiving). */
    private void dropStalePart() {
        if (partName == null || busy.get() || System.currentTimeMillis() - partAt < PART_MS) return;
        if (!busy.compareAndSet(false, true)) return;
        try {
            clearPart();
            if (state.equals("receiving")) {
                state = "error";
                msg = Page.t(lang, "cut");
            }
        } finally {
            busy.set(false);
        }
    }

    private void clearPart() {
        partName = null;
        partSize = 0;
        if (saveDir != null) new File(new File(saveDir, ".inbox"), "upload.tmp").delete();
    }

    /** Bytes of this file already here (resume point), its size when it was placed, else 0. */
    long have(String name, long size) {
        String n = name == null ? "" : name;
        if (n.equals(partName) && (size <= 0 || size == partSize) && saveDir != null) {
            return new File(new File(saveDir, ".inbox"), "upload.tmp").length();
        }
        if (n.equals(doneName) && (size <= 0 || size == doneSize)) return doneSize;
        return 0;
    }

    // ------------------------------------------------------------ Lua link

    private void readCtl() {
        String text = readSmall(ctlFile);
        if (text == null) return;
        boolean w = false;
        boolean h = false;
        File save = null;
        int perm = 0;
        for (String line : text.split("\n")) {
            int eq = line.indexOf('=');
            if (eq < 0) continue;
            String k = line.substring(0, eq).trim();
            String v = line.substring(eq + 1).trim();
            if (k.equals("want")) w = v.equals("1");
            else if (k.equals("done")) done = v.equals("1");
            else if (k.equals("hotspot")) h = v.equals("1");
            else if (k.equals("save") && !v.isEmpty()) save = new File(v);
            else if (k.equals("perm")) {
                try { perm = Integer.parseInt(v); } catch (NumberFormatException e) { perm = 0; }
            }
        }
        want = w;
        if (save != null) saveDir = save;
        if (perm > permAsked) {
            permAsked = perm;
            askAllFilesAccess();
        }
        // Watch network: acts on changes only, so a failure is not retried
        // until Lua asks again (it drops its request when hsfails grows).
        if (h != hotspotCtl) {
            hotspotCtl = h;
            if (h && w) mainHandler.post(this::startHotspot);
            else stopHotspot();
        }
    }

    /** The page address the phone/PC should open, or null while there is none. */
    String url() {
        String a = (reservation != null && hotspotIp != null) ? hotspotIp : ip;
        return (a != null && server != null) ? "http://" + a + ":" + port : null;
    }

    boolean isBusy() { return busy.get(); }

    private synchronized void writeStatus() {
        StringBuilder sb = new StringBuilder();
        sb.append("state=").append(want ? state : "idle").append('\n');
        sb.append("wifi=").append(wifi).append('\n');
        sb.append("perm=").append(hasAllFiles() ? "1" : "0").append('\n');
        sb.append("hotspot=").append(hotspot).append('\n');
        sb.append("hsfails=").append(hotspotFails).append('\n');
        if (progress >= 0) sb.append("progress=").append(progress).append('\n');
        if (!via.isEmpty()) sb.append("via=").append(via).append('\n');
        if (!msg.isEmpty()) sb.append("msg=").append(msg.replace('\n', ' ')).append('\n');
        String url = serving() ? url() : null;
        if (url != null) {
            if (!url.equals(qrUrl)) {
                qrUrl = url;
                String[] q = qrRows(url);
                qrRows = q == null ? null : q[1];
                qrSize = q == null ? 0 : Integer.parseInt(q[0]);
            }
            sb.append("url=").append(url).append('\n');
            if (qrRows != null) {
                sb.append("qrsize=").append(qrSize).append('\n');
                sb.append("qr=").append(qrRows).append('\n');
            }
        }
        if ("on".equals(hotspot) && joinRows != null) {
            sb.append("ssid=").append(hotspotSsid == null ? "" : hotspotSsid.replace('\n', ' ')).append('\n');
            sb.append("jqrsize=").append(joinSize).append('\n');
            sb.append("jqr=").append(joinRows).append('\n');
        }
        String text = sb.toString();
        if (text.equals(lastStatus)) return;
        lastStatus = text;
        writeAtomically(statusFile, text.getBytes(java.nio.charset.StandardCharsets.UTF_8));
    }

    /** {size, rows as '0'/'1' text} of a QR code, or null. */
    private static String[] qrRows(String content) {
        try {
            Map<EncodeHintType, Object> hints = new EnumMap<>(EncodeHintType.class);
            hints.put(EncodeHintType.MARGIN, 0);
            hints.put(EncodeHintType.ERROR_CORRECTION, ErrorCorrectionLevel.L);
            hints.put(EncodeHintType.CHARACTER_SET, "UTF-8");
            BitMatrix m = new QRCodeWriter().encode(content, BarcodeFormat.QR_CODE, 1, 1, hints);
            int n = m.getWidth();
            StringBuilder sb = new StringBuilder(n * n);
            for (int y = 0; y < n; y++) {
                for (int x = 0; x < n; x++) sb.append(m.get(x, y) ? '1' : '0');
            }
            return new String[] { Integer.toString(n), sb.toString() };
        } catch (Exception e) {
            Log.w(TAG, "qr", e);
            return null;
        }
    }

    // ------------------------------------------------- Bluetooth (phone app)

    private void ensureLink() {
        if (link != null) return;
        link = new RomLink(activity, this);
        link.start();
        announcedUrl = null;
    }

    // ------------------------------------------- watch network (no router)

    private static String hotspotPermission() {
        return Build.VERSION.SDK_INT >= 33 ? Manifest.permission.NEARBY_WIFI_DEVICES
                : Manifest.permission.ACCESS_FINE_LOCATION;
    }

    /** Main thread: opens the watch's own Wi-Fi (asks for the permission first). */
    private void startHotspot() {
        if (!serving() || reservation != null || hotspotWanted) return;
        hotspotWanted = true;
        hotspot = "starting";
        String perm = hotspotPermission();
        if (activity.checkSelfPermission(perm) != PackageManager.PERMISSION_GRANTED) {
            activity.requestPermissions(new String[] { perm }, PERMISSION_REQUEST);
            return; // continues in onRequestPermissionsResult
        }
        WifiManager wm = (WifiManager) activity.getApplicationContext().getSystemService(Context.WIFI_SERVICE);
        if (wm == null) { hotspotFailed(); return; }
        try {
            wm.startLocalOnlyHotspot(new WifiManager.LocalOnlyHotspotCallback() {
                @Override
                public void onStarted(WifiManager.LocalOnlyHotspotReservation r) {
                    if (!hotspotWanted || !serving()) { r.close(); hotspot = "off"; return; }
                    String[] cred = credentials(r);
                    String[] q = cred == null ? null
                            : qrRows("WIFI:T:WPA;S:" + wifiEsc(cred[0]) + ";P:" + wifiEsc(cred[1]) + ";;");
                    if (q == null) { r.close(); hotspotFailed(); return; }
                    reservation = r;
                    hotspotSsid = cred[0];
                    joinSize = Integer.parseInt(q[0]);
                    joinRows = q[1];
                    hotspotIp = apIp(ip);
                    hotspot = "on";
                    writeStatus();
                }

                @Override
                public void onStopped() {
                    // the tick asks for Wi-Fi again (back to its address, if any)
                    Log.w(TAG, "LocalOnlyHotspot stopped by the system");
                    reservation = null;
                    hotspotWanted = false;
                    hotspotIp = null;
                    joinRows = null;
                    hotspot = "off";
                    writeStatus();
                }

                @Override
                public void onFailed(int reason) {
                    Log.w(TAG, "LocalOnlyHotspot failed: " + reason);
                    reservation = null;
                    hotspotFailed();
                }
            }, mainHandler);
        } catch (Throwable t) {
            Log.w(TAG, "startLocalOnlyHotspot", t);
            hotspotFailed();
        }
    }

    private void hotspotFailed() {
        hotspotWanted = false;
        hotspot = "off";
        hotspotFails++;
        writeStatus();
    }

    private void stopHotspot() {
        hotspotWanted = false;
        WifiManager.LocalOnlyHotspotReservation r = reservation;
        reservation = null;
        hotspotIp = null;
        joinRows = null;
        if (r != null) {
            try { r.close(); } catch (Exception e) { /* already gone */ }
        }
        hotspot = "off";
    }

    /** Forwarded from WearGameActivity.onRequestPermissionsResult. */
    void onRequestPermissionsResult(int requestCode, int[] results) {
        if (requestCode != PERMISSION_REQUEST || !hotspotWanted) return;
        if (results != null && results.length > 0 && results[0] == PackageManager.PERMISSION_GRANTED) {
            hotspotWanted = false; // startHotspot sets it again
            startHotspot();
        } else {
            hotspotFailed();
        }
    }

    private static String[] credentials(WifiManager.LocalOnlyHotspotReservation r) {
        try {
            SoftApConfiguration c = r.getSoftApConfiguration();
            String ssid = null;
            if (Build.VERSION.SDK_INT >= 33 && c.getWifiSsid() != null) ssid = c.getWifiSsid().toString();
            if (ssid == null) ssid = legacySsid(c);
            if (ssid != null && ssid.length() > 1 && ssid.startsWith("\"") && ssid.endsWith("\"")) {
                ssid = ssid.substring(1, ssid.length() - 1);
            }
            return ssid == null ? null : new String[] { ssid, c.getPassphrase() == null ? "" : c.getPassphrase() };
        } catch (Exception e) {
            return null;
        }
    }

    @SuppressWarnings("deprecation")
    private static String legacySsid(SoftApConfiguration c) {
        return c.getSsid();
    }

    private static String wifiEsc(String s) {
        StringBuilder b = new StringBuilder();
        for (char ch : s.toCharArray()) {
            if (ch == '\\' || ch == ';' || ch == ',' || ch == ':' || ch == '"') b.append('\\');
            b.append(ch);
        }
        return b.toString();
    }

    /** IPv4 of the watch's own network: an ap/softap interface, else a wlan other than the client one. */
    private static String apIp(String clientIp) {
        String other = null;
        try {
            for (NetworkInterface nif : Collections.list(NetworkInterface.getNetworkInterfaces())) {
                if (!nif.isUp() || nif.isLoopback()) continue;
                String n = nif.getName();
                boolean ap = n.startsWith("ap") || n.startsWith("swlan") || n.startsWith("softap");
                if (!ap && !n.startsWith("wlan")) continue;
                for (InetAddress a : Collections.list(nif.getInetAddresses())) {
                    if (!(a instanceof Inet4Address) || a.isLoopbackAddress()) continue;
                    String s = a.getHostAddress();
                    if (ap) return s;
                    if (other == null && !s.equals(clientIp)) other = s;
                }
            }
        } catch (Exception e) {
            // none
        }
        return other;
    }

    // -------------------------------------------------------------- Wi-Fi

    private void ensureWifi() {
        if (wifiCallback != null || System.currentTimeMillis() < wifiRetryAt) return;
        if (cm == null) cm = (ConnectivityManager) activity.getSystemService(Activity.CONNECTIVITY_SERVICE);
        if (cm == null) return;
        wifi = "starting";
        // Any Wi-Fi, with or without internet (a phone hotspot or a plain router).
        NetworkRequest req = new NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                .build();
        // The address comes from the Wi-Fi network's own LinkProperties; an
        // interface guess only for wlan0.  A wrong QR is worse than a spinner.
        wifiCallback = new ConnectivityManager.NetworkCallback() {
            @Override
            public void onAvailable(Network network) {
                String a = ipv4(cm.getLinkProperties(network));
                if (a == null) a = wlanIp();
                ip = a;
                wifi = a != null ? "on" : "starting";
            }

            @Override
            public void onLinkPropertiesChanged(Network network, LinkProperties lp) {
                String a = ipv4(lp);
                ip = a;
                wifi = a != null ? "on" : "starting";
            }

            @Override
            public void onLost(Network network) {
                ip = null;  // the QR goes away with it (url() is null)
                wifi = "starting";
            }

            @Override
            public void onUnavailable() {
                // no known Wi-Fi in range: try again in a while
                ip = null;
                wifi = "none";
                wifiCallback = null;
                wifiRetryAt = System.currentTimeMillis() + 20000;
            }
        };
        // Already on Wi-Fi: take its address right away instead of waiting for the callback.
        String now = currentWifiIp(cm);
        if (now != null) {
            ip = now;
            wifi = "on";
        }
        try {
            cm.requestNetwork(req, wifiCallback, 30000);
        } catch (Exception e) {
            Log.w(TAG, "requestNetwork", e);
            wifiCallback = null;
            wifi = "none";
            wifiRetryAt = System.currentTimeMillis() + 20000;
        }
    }

    /** IPv4 of a Wi-Fi network the watch is already on, from its LinkProperties. */
    private static String currentWifiIp(ConnectivityManager cm) {
        try {
            for (Network n : cm.getAllNetworks()) {
                NetworkCapabilities caps = cm.getNetworkCapabilities(n);
                if (caps == null || !caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) continue;
                String a = ipv4(cm.getLinkProperties(n));
                if (a != null) return a;
            }
        } catch (Exception e) {
            Log.w(TAG, "getAllNetworks", e);
        }
        return null;
    }

    private static String ipv4(LinkProperties lp) {
        if (lp == null) return null;
        for (LinkAddress la : lp.getLinkAddresses()) {
            InetAddress a = la.getAddress();
            if (a instanceof Inet4Address && !a.isLoopbackAddress() && !a.isLinkLocalAddress()) {
                return a.getHostAddress();
            }
        }
        return null;
    }

    /** IPv4 of the Wi-Fi station interface (wlan0) only: never a cellular, Bluetooth or other one. */
    private static String wlanIp() {
        try {
            NetworkInterface nif = NetworkInterface.getByName("wlan0");
            if (nif == null || !nif.isUp()) return null;
            for (InetAddress a : Collections.list(nif.getInetAddresses())) {
                if (a instanceof Inet4Address && !a.isLoopbackAddress() && !a.isLinkLocalAddress()) {
                    return a.getHostAddress();
                }
            }
        } catch (Exception e) {
            // none
        }
        return null;
    }

    /** Drops the Wi-Fi request (and its address); ensureWifi asks again later. */
    private void releaseWifi() {
        if (wifiCallback != null && cm != null) {
            try { cm.unregisterNetworkCallback(wifiCallback); } catch (Exception e) { /* gone */ }
        }
        wifiCallback = null;
        wifiRetryAt = 0;
        ip = null;
        wifi = "off";
    }

    /** Starts the keep-alive service, or updates whether it holds the Wi-Fi lock. */
    private void keepAlive(boolean wifiLock) {
        if (keepAlive != null && keepAlive == wifiLock) return;
        keepAlive = wifiLock;
        KeepAlive.start(activity, wifiLock);
    }

    private void stopAll() {
        releaseWifi();
        noIpSince = 0;
        autoHotspotTried = false;
        if (keepAlive != null) {
            keepAlive = null;
            KeepAlive.stop(activity);
        }
        if (server != null) {
            try { server.close(); } catch (IOException e) { /* closed */ }
        }
        server = null;
        if (link != null) {
            link.stop();
            link = null;
        }
        stopHotspot();
        if (partName != null && busy.compareAndSet(false, true)) {
            try { clearPart(); } finally { busy.set(false); }
        }
        doneName = null;
        doneVerdict = null;
        state = "idle";
    }

    // --------------------------------------------------------------- HTTP

    private void ensureServer() {
        if (server != null) return;
        for (int p = 8080; p <= 8090 && server == null; p++) {
            try {
                ServerSocket s = new ServerSocket();
                s.setReuseAddress(true);
                s.bind(new InetSocketAddress(p));
                server = s;
                port = p;
            } catch (IOException e) {
                // port taken, next
            }
        }
        if (server == null) return;
        final ServerSocket s = server;
        Thread t = new Thread(new Runnable() {
            @Override
            public void run() {
                while (!s.isClosed()) {
                    try {
                        final Socket c = s.accept();
                        c.setSoTimeout(20000);
                        // one thread per request: /status stays answerable
                        // while an upload streams in
                        Thread w = new Thread(new Runnable() {
                            @Override
                            public void run() {
                                try {
                                    handle(c);
                                } catch (Exception e) {
                                    Log.w(TAG, "request", e);
                                } finally {
                                    try { c.close(); } catch (IOException e) { /* closed */ }
                                }
                            }
                        }, "rom-inbox-request");
                        w.setDaemon(true);
                        w.start();
                    } catch (IOException e) {
                        // server closed
                    }
                }
            }
        }, "rom-inbox-http");
        t.setDaemon(true);
        t.start();
        Log.d(TAG, "listening on " + port);
    }

    private void handle(Socket c) throws Exception {
        InputStream in = new BufferedInputStream(c.getInputStream(), 65536);
        OutputStream out = c.getOutputStream();
        String head = readHead(in);
        if (head == null) return;
        String[] lines = head.split("\r\n");
        String[] first = lines[0].split(" ");
        if (first.length < 2) return;
        String method = first[0];
        String target = first[1];
        long length = -1;
        for (int i = 1; i < lines.length; i++) {
            int colon = lines[i].indexOf(':');
            if (colon > 0 && lines[i].substring(0, colon).trim().equalsIgnoreCase("content-length")) {
                try { length = Long.parseLong(lines[i].substring(colon + 1).trim()); } catch (NumberFormatException e) { length = -1; }
            }
        }
        String path = target;
        Map<String, String> query = new HashMap<>();
        int q = target.indexOf('?');
        if (q >= 0) {
            path = target.substring(0, q);
            for (String kv : target.substring(q + 1).split("&")) {
                int eq = kv.indexOf('=');
                if (eq > 0) query.put(kv.substring(0, eq), URLDecoder.decode(kv.substring(eq + 1), "UTF-8"));
            }
        }
        if (method.equals("GET") && (path.equals("/") || path.equals("/index.html"))) {
            send(out, 200, "text/html; charset=utf-8", Page.html(lang).getBytes("UTF-8"));
        } else if (method.equals("GET") && path.equals("/status")) {
            send(out, 200, "application/json", statusJson());
        } else if (method.equals("GET") && path.equals("/have")) {
            long h = have(query.get("name"), parseLong(query.get("size")));
            send(out, 200, "application/json", ("{\"have\":" + h + "}").getBytes("UTF-8"));
        } else if (method.equals("POST") && path.equals("/upload")) {
            // size/pos: the whole file's size and where this body starts (a
            // resumed upload).  batch/last/offset/total (phone app) are
            // ignored: every file is placed on its own, so the answer is
            // always final (no "pending").
            long size = parseLong(query.get("size"));
            long pos = parseLong(query.get("pos"));
            if (size <= 0) { size = length; pos = 0; }
            if (!serving()) {
                send(out, 409, "application/json", json(false, Page.t(lang, "notNeeded")));
            } else if (length < 0 || size <= 0 || size > MAX_UPLOAD || pos < 0 || pos + length != size) {
                send(out, 413, "application/json", json(false, Page.t(lang, "notRom")));
            } else {
                // the phone app has no language picker: only the page sends lang
                boolean picker = !query.containsKey("batch");
                Verdict v = accept(in, length, size, pos, query.get("name"), query.get("lang"), false, picker);
                send(out, v.busy && !v.retry ? 409 : 200, "application/json", v.json());
            }
        } else if (method.equals("GET") && path.equals("/favicon.ico")) {
            send(out, 204, "text/plain", new byte[0]);
        } else {
            send(out, 404, "text/plain", "not found".getBytes("UTF-8"));
        }
    }

    private static String readHead(InputStream in) throws IOException {
        ByteArrayOutputStream b = new ByteArrayOutputStream();
        int state = 0;
        while (b.size() < 16384) {
            int c = in.read();
            if (c < 0) return null;
            b.write(c);
            if ((state == 0 || state == 2) && c == '\r') state++;
            else if ((state == 1 || state == 3) && c == '\n') state++;
            else state = (c == '\r') ? 1 : 0;
            if (state == 4) return b.toString("ISO-8859-1");
        }
        return null;
    }

    private static void send(OutputStream out, int code, String type, byte[] body) throws IOException {
        String head = "HTTP/1.1 " + code + (code == 200 ? " OK" : " Error") + "\r\n"
                + "Content-Type: " + type + "\r\n"
                + "Content-Length: " + body.length + "\r\n"
                + "Cache-Control: no-store\r\n"
                + "Connection: close\r\n\r\n";
        out.write(head.getBytes("ISO-8859-1"));
        out.write(body);
        out.flush();
    }

    /** GET /status, for the phone app: {"state":"done|error|idle|receiving","pct":..,"msg":..}. */
    private byte[] statusJson() {
        String s = state;
        String st = s.equals("accepted") ? "done" : s.equals("error") ? "error"
                : (s.equals("receiving") || s.equals("checking")) ? "receiving" : "idle";
        int pct = progress >= 0 ? progress : (st.equals("done") ? 100 : 0);
        String text = "{\"state\":\"" + st + "\",\"pct\":" + pct + ",\"msg\":\"" + jesc(msg) + "\"}";
        return text.getBytes(java.nio.charset.StandardCharsets.UTF_8);
    }

    /**
     * One file from Wi-Fi (page or phone app) or Bluetooth (phone app):
     * streamed in, checked and placed exactly like any other upload.
     * {@code picker}: the sender can choose a language (only the page can).
     */
    Verdict accept(InputStream in, long length, long size, long pos, String name, String langHint,
                   boolean bluetooth, boolean picker) {
        if (!serving() || saveDir == null) return new Verdict(false, Page.t(lang, "notNeeded"));
        if (size <= 0 || size > MAX_UPLOAD || pos < 0 || pos + length != size) {
            return new Verdict(false, Page.t(lang, "notRom"));
        }
        String n = name == null ? "" : name;
        if (!busy.compareAndSet(false, true)) {
            // Usually the cut request of this same file, still timing out:
            // the sender asks again shortly.
            Verdict v = n.equals(partName) ? Verdict.retry(Page.t(lang, "resume"), have(n, size))
                    : new Verdict(false, Page.t(lang, "busy"));
            v.busy = true;
            return v;
        }
        try {
            // A resend of the file just placed (its answer was lost): same answer, not placed twice.
            Verdict last = doneVerdict;
            if (last != null && n.equals(doneName) && size == doneSize && pos >= size) return last;
            via = bluetooth ? "bt" : "wifi";
            Verdict v = receive(in, length, size, pos, n, langHint);
            if (v.retry) return v;
            if (v.ok) {
                doneName = n;
                doneSize = size;
                doneVerdict = v;
            }
            if (!v.ok && !picker && v.text.equals(Page.t(lang, "whichLang"))) {
                v = new Verdict(false, Page.t(lang, "whichLangName"));
                msg = v.text;
            }
            return v;
        } catch (Exception e) {
            Log.w(TAG, "receive", e);
            progress = -1;
            state = "error";
            msg = Page.t(lang, "cut");
            return new Verdict(false, msg);
        } finally {
            via = "";
            busy.set(false);
            writeStatus();
        }
    }

    /**
     * Writes bytes [pos, size) of the file into .inbox/upload.tmp.  A cut
     * keeps what arrived and answers retry + have, so the sender continues
     * from there; a complete file is checked and placed.
     */
    private Verdict receive(InputStream in, long length, long size, long pos, String name, String langHint)
            throws Exception {
        File inbox = new File(saveDir, ".inbox");
        inbox.mkdirs();
        File tmp = new File(inbox, "upload.tmp");
        if (pos > 0 && (!name.equals(partName) || size != partSize || tmp.length() < pos)) {
            // nothing of this file to continue from: start over
            return Verdict.retry(Page.t(lang, "resume"), have(name, size));
        }
        if (pos == 0) clearPart();
        partName = name;
        partSize = size;
        partAt = System.currentTimeMillis();
        state = "receiving";
        progress = (int) (pos * 100 / size);
        msg = "";
        writeStatus();
        long got = pos;
        try (RandomAccessFile f = new RandomAccessFile(tmp, "rw")) {
            f.setLength(pos);
            f.seek(pos);
            byte[] buf = new byte[65536];
            long lastShown = 0;
            while (got < size) {
                int n = in.read(buf, 0, (int) Math.min(buf.length, size - got));
                if (n < 0) break;
                f.write(buf, 0, n);
                got += n;
                partAt = System.currentTimeMillis();
                progress = (int) (got * 100 / size);
                if (partAt - lastShown > 300) {
                    lastShown = partAt;
                    writeStatus();
                }
            }
        } catch (IOException e) {
            // cut off mid-way (socket timeout, channel closed): keep what arrived
        }
        if (got < size) {
            // stays "receiving" while the sender resumes (dropStalePart gives up)
            msg = "";
            return Verdict.retry(Page.t(lang, "resume"), got);
        }
        progress = -1;
        partName = null;
        partSize = 0;
        return place(tmp, sha1Of(tmp), name, langHint, true);
    }

    private static long parseLong(String s) {
        try { return s == null ? 0 : Long.parseLong(s.trim()); } catch (NumberFormatException e) { return 0; }
    }

    /** Decoded value of {@code key} in a "path?k=v&..." string, "" when absent. */
    static String queryParam(String path, String key) {
        int q = path.indexOf('?');
        if (q < 0) return "";
        for (String kv : path.substring(q + 1).split("&")) {
            int eq = kv.indexOf('=');
            if (eq > 0 && kv.substring(0, eq).equals(key)) {
                try { return URLDecoder.decode(kv.substring(eq + 1), "UTF-8"); } catch (Exception e) { return ""; }
            }
        }
        return "";
    }

    static String jesc(String text) {
        return text == null ? "" : text.replace("\\", "\\\\").replace("\"", "\\\"");
    }

    private static byte[] json(boolean ok, String text) {
        try {
            return ("{\"ok\":" + ok + ",\"msg\":\"" + jesc(text) + "\"}").getBytes("UTF-8");
        } catch (Exception e) {
            return new byte[0];
        }
    }

    // ----------------------------------------------------------- checking

    static final class Verdict {
        final boolean ok;
        final String text;
        boolean busy;
        /** Cut or not ready: send again from {@link #have}. */
        boolean retry;
        long have;
        Verdict(boolean ok, String text) { this.ok = ok; this.text = text; }

        static Verdict retry(String text, long have) {
            Verdict v = new Verdict(false, text);
            v.retry = true;
            v.have = have;
            return v;
        }

        String jsonText() {
            return "{\"ok\":" + ok + ",\"msg\":\"" + jesc(text) + "\""
                    + (retry ? ",\"retry\":true,\"have\":" + have : "") + "}";
        }

        byte[] json() { return jsonText().getBytes(java.nio.charset.StandardCharsets.UTF_8); }
    }

    /**
     * Checks a candidate ROM and moves (upload) or copies (found in storage)
     * it where the game picks it up.
     */
    private synchronized Verdict place(File src, String sha1, String name, String langHint, boolean move) {
        String before = state;
        if (move) {
            state = "checking";
            writeStatus();
        }
        Verdict v;
        try {
            v = placeUnchecked(src, sha1, name, langHint, move);
        } catch (Exception e) {
            Log.w(TAG, "place", e);
            v = new Verdict(false, Page.t(lang, "notRom"));
        }
        if (move && src.exists()) src.delete();
        if (v.ok && move) lastPlacedAt = System.currentTimeMillis();
        if (v.ok || move) {
            state = v.ok ? "accepted" : "error";
            msg = v.text;
        } else {
            // a file found in storage that is not for us: say nothing
            state = before;
        }
        writeStatus();
        return v;
    }

    /** A Game Boy / Game Boy Color Pokémon cartridge title (header at 0x134). */
    private static boolean isPokemonGb(File src) throws IOException {
        byte[] h = new byte[16];
        try (RandomAccessFile r = new RandomAccessFile(src, "r")) {
            r.seek(0x134);
            r.readFully(h);
        }
        String title = new String(h, 0, 16, "ISO-8859-1");
        return title.startsWith("POKEMON") || title.startsWith("PM_CRYSTAL");
    }

    /**
     * Any other supported game: copied to the save folder under a name of its
     * own, where Lua verifies the exact dump by SHA-1 and imports it.
     */
    private Verdict placeOther(File src, String sha1, String ext, boolean move) throws IOException {
        File dest = new File(saveDir, "inbox_" + sha1.substring(0, 12) + "." + ext);
        return moveInto(src, dest, move, Page.t(lang, "okGame"));
    }

    private Verdict placeUnchecked(File src, String sha1, String name, String langHint, boolean move) throws IOException {
        long size = src.length();
        if (size == GB_SIZE || size == GBC_SIZE) {
            if (!isPokemonGb(src)) return new Verdict(false, Page.t(lang, "notRom"));
            return placeOther(src, sha1, size == GB_SIZE ? "gb" : "gbc", move);
        }
        if (size != ROM_SIZE) return new Verdict(false, Page.t(lang, "notRom"));
        byte[] h = new byte[16];
        try (RandomAccessFile r = new RandomAccessFile(src, "r")) {
            r.seek(0xA0);
            r.readFully(h);
        }
        String title = new String(h, 0, 12, "ISO-8859-1");
        String code = new String(h, 12, 4, "ISO-8859-1");
        if (!title.startsWith("POKEMON")) return new Verdict(false, Page.t(lang, "notRom"));
        if (!title.equals("POKEMON FIRE")) return placeOther(src, sha1, "gba", move);
        File dest;
        String okText;
        String l = languageOf(code, name, langHint);

        // Se for a ROM USA pura ou se o jogo base ainda não foi importado.
        // A ROM base (firered.gba) é apagada pelo importador (RomImport.lua)
        // assim que o cache fica pronto, então "já importado" é o marcador do
        // cache (firered/rom-cache.complete, src/import/CacheContract.lua), não
        // a existência do .gba.
        File baseGba = new File(saveDir, "firered.gba");
        boolean baseImported = new File(saveDir, "firered/rom-cache.complete").exists();
        if (USA_SHA1.equals(sha1) || (!baseImported && !baseGba.exists())) {
            dest = baseGba;
            okText = Page.t(lang, "okGame");

            // Se o usuário brasileiro enviou a ROM PT-BR direto no primeiro uso como ROM base,
            // também guardamos uma cópia em idioma/firered_ptbr.gba para o WatchTranslate ativar os textos em português!
            if (l != null && !USA_SHA1.equals(sha1)) {
                File dir = new File(saveDir, "idioma");
                dir.mkdirs();
                File langFile = new File(dir, l.equals("pt") ? "firered_ptbr.gba" : "firered_" + l + ".gba");
                try {
                    copy(src, langFile);
                } catch (Exception ignored) {}
            }
        } else {
            if (l == null) {
                return new Verdict(false, code.equals("BPRS") ? Page.t(lang, "esOfficial") : Page.t(lang, "whichLang"));
            }
            File dir = new File(saveDir, "idioma");
            dir.mkdirs();
            dest = new File(dir, l.equals("pt") ? "firered_ptbr.gba" : "firered_" + l + ".gba");
            okText = Page.t(lang, "okLang") + " (" + l.toUpperCase(Locale.ROOT) + ")";
        }
        return moveInto(src, dest, move, okText);
    }

    private Verdict moveInto(File src, File dest, boolean move, String okText) throws IOException {
        File tmp = new File(dest.getPath() + ".part");
        if (move) {
            if (!src.renameTo(tmp)) copy(src, tmp);
        } else {
            copy(src, tmp);
        }
        dest.delete();
        if (!tmp.renameTo(dest)) {
            tmp.delete();
            return new Verdict(false, Page.t(lang, "noSpace"));
        }
        Log.d(TAG, "placed " + dest);
        return new Verdict(true, okText);
    }

    /** pt / es / fr / it for a translated FireRed, or null when unsure. */
    private static String languageOf(String code, String name, String hint) {
        if (hint != null && (hint.equals("pt") || hint.equals("es") || hint.equals("fr") || hint.equals("it"))) return hint;
        if (code.equals("BPRF")) return "fr";
        if (code.equals("BPRI")) return "it";
        if (!code.equals("BPRE")) return null;  // the recipes cover fan patches of the US ROM
        String n = name == null ? "" : name.toLowerCase(Locale.ROOT);
        if (n.matches(".*(pt[-_ ]?br|ptbr|portug|brasil|brazil|_pt\\b|\\bpt\\b|-pt\\.).*")) return "pt";
        if (n.matches(".*(espa|spanish|\\bes\\b|_es\\b|-es\\.|castell).*")) return "es";
        return null;
    }

    private static void copy(File a, File b) throws IOException {
        try (FileInputStream in = new FileInputStream(a); FileOutputStream out = new FileOutputStream(b)) {
            byte[] buf = new byte[65536];
            int n;
            while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
        }
    }

    private static String sha1Of(File f) throws Exception {
        MessageDigest sha = MessageDigest.getInstance("SHA-1");
        try (FileInputStream in = new FileInputStream(f)) {
            byte[] buf = new byte[65536];
            int n;
            while ((n = in.read(buf)) > 0) sha.update(buf, 0, n);
        }
        return hex(sha.digest());
    }

    private static String hex(byte[] d) {
        StringBuilder sb = new StringBuilder();
        for (byte b : d) sb.append(String.format(Locale.ROOT, "%02x", b & 0xff));
        return sb.toString();
    }

    // ------------------------------------------------------- storage scan

    static boolean isRomCandidate(String name, long size) {
        String n = name.toLowerCase(Locale.ROOT);
        if (n.endsWith(".gba")) return size == ROM_SIZE;
        if (n.endsWith(".gbc")) return size == GBC_SIZE || size == GB_SIZE;
        if (n.endsWith(".gb")) return size == GB_SIZE || size == GBC_SIZE;
        return false;
    }

    private boolean hasAllFiles() {
        if (Build.VERSION.SDK_INT >= 30) return Environment.isExternalStorageManager();
        return true;
    }

    private void askAllFilesAccess() {
        final String pkg = activity.getPackageName();
        activity.runOnUiThread(new Runnable() {
            @Override
            public void run() {
                try {
                    activity.startActivity(new Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                            Uri.parse("package:" + pkg)));
                    return;
                } catch (Exception e) {
                    // not on this watch
                }
                try {
                    activity.startActivity(new Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION));
                    return;
                } catch (Exception e) {
                    // not on this watch either
                }
                msg = "adb shell appops set " + pkg + " MANAGE_EXTERNAL_STORAGE allow";
            }
        });
    }

    /** Every .gb / .gbc / .gba of ROM size in shared storage not looked at yet. */
    private void scanStorage() {
        File root = Environment.getExternalStorageDirectory();
        if (root == null || saveDir == null) return;
        ArrayDeque<Object[]> todo = new ArrayDeque<>();
        todo.add(new Object[] { root, 0 });
        int visited = 0;
        while (!todo.isEmpty() && visited < 20000 && want) {
            Object[] item = todo.poll();
            File dir = (File) item[0];
            int depth = (Integer) item[1];
            File[] list = dir.listFiles();
            if (list == null) continue;
            for (File f : list) {
                visited++;
                String n = f.getName();
                if (f.isDirectory()) {
                    // Android/ holds app data (ours included); dot-folders are caches
                    if (depth < 6 && !n.startsWith(".") && !(depth == 0 && n.equals("Android"))) {
                        todo.add(new Object[] { f, depth + 1 });
                    }
                } else if (isRomCandidate(n, f.length())) {
                    String key = f.getAbsolutePath();
                    Long when = seen.get(key);
                    if (when != null && when == f.lastModified()) continue;
                    seen.put(key, f.lastModified());
                    try {
                        Verdict v = place(f, sha1Of(f), n, null, false);
                        if (v.ok) msg = v.text + ": " + key.replace(root.getAbsolutePath(), "");
                    } catch (Exception e) {
                        Log.w(TAG, "scan " + key, e);
                    }
                }
            }
        }
    }

    // -------------------------------------------------------------- files

    private static String readSmall(File f) {
        if (!f.exists()) return null;
        try (FileInputStream in = new FileInputStream(f)) {
            byte[] buf = new byte[(int) Math.min(f.length(), 8192)];
            int n = in.read(buf);
            return n <= 0 ? "" : new String(buf, 0, n, "UTF-8");
        } catch (IOException e) {
            return null;
        }
    }

    private static void writeAtomically(File f, byte[] data) {
        File tmp = new File(f.getPath() + ".tmp");
        try (FileOutputStream out = new FileOutputStream(tmp, false)) {
            out.write(data);
        } catch (IOException e) {
            return;
        }
        if (!tmp.renameTo(f)) {
            f.delete();
            tmp.renameTo(f);
        }
    }

    // ---------------------------------------------------------- keep alive

    /**
     * Foreground service that only holds a partial wake lock and (unless the
     * watch network is on) a Wi-Fi lock while uploads are taken, so a locked
     * or dark watch keeps its Wi-Fi, its watch network and the upload going.
     * Declared in the manifest as ".RomInbox$KeepAlive" (dataSync).
     */
    public static final class KeepAlive extends Service {
        private static final String CHANNEL = "rom_transfer";
        private static final int NOTIFICATION_ID = 0x5A2;
        private PowerManager.WakeLock wake;
        private WifiManager.WifiLock wifiLock;

        /** wifiLock=false while the watch network is on (see RomInbox.tick). */
        static void start(Context c, boolean wifiLock) {
            try {
                Intent i = new Intent(c, KeepAlive.class).putExtra("wifiLock", wifiLock);
                c.startForegroundService(i);
            } catch (Exception e) {
                Log.w(TAG, "KeepAlive start", e);
            }
        }

        static void stop(Context c) {
            try { c.stopService(new Intent(c, KeepAlive.class)); } catch (Exception e) { /* not running */ }
        }

        private static String text(String lang, boolean title) {
            switch (lang) {
                case "pt": return title ? "Envio do jogo" : "Aguardando o jogo";
                case "es": return title ? "Envío del juego" : "Esperando el juego";
                case "fr": return title ? "Envoi du jeu" : "En attente du jeu";
                case "de": return title ? "Spiel senden" : "Warte auf das Spiel";
                case "it": return title ? "Invio del gioco" : "In attesa del gioco";
                case "ru": return title ? "Отправка игры" : "Ожидание игры";
                default:   return title ? "Game transfer" : "Waiting for a game";
            }
        }

        @Override
        public int onStartCommand(Intent intent, int flags, int startId) {
            String lang = Locale.getDefault().getLanguage();
            NotificationManager nm = getSystemService(NotificationManager.class);
            if (nm != null) {
                nm.createNotificationChannel(new NotificationChannel(CHANNEL, text(lang, true),
                        NotificationManager.IMPORTANCE_LOW));
            }
            Notification n = new Notification.Builder(this, CHANNEL)
                    .setSmallIcon(getApplicationInfo().icon)
                    .setContentTitle(text(lang, true))
                    .setContentText(text(lang, false))
                    .setOngoing(true)
                    .build();
            try {
                if (Build.VERSION.SDK_INT >= 29) {
                    startForeground(NOTIFICATION_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC);
                } else {
                    startForeground(NOTIFICATION_ID, n);
                }
            } catch (Exception e) {
                Log.w(TAG, "startForeground", e);
            }
            if (wake == null) {
                PowerManager pm = (PowerManager) getSystemService(Context.POWER_SERVICE);
                if (pm != null) {
                    wake = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "firered:rom-transfer");
                    wake.setReferenceCounted(false);
                    wake.acquire(2 * 60 * 60 * 1000L);
                }
            }
            boolean want = intent == null || intent.getBooleanExtra("wifiLock", true);
            if (!want && wifiLock != null) {
                if (wifiLock.isHeld()) wifiLock.release();
                wifiLock = null;
            }
            if (want && wifiLock == null) {
                WifiManager wm = (WifiManager) getApplicationContext().getSystemService(Context.WIFI_SERVICE);
                if (wm != null) {
                    wifiLock = newWifiLock(wm);
                    wifiLock.setReferenceCounted(false);
                    wifiLock.acquire();
                }
            }
            return START_NOT_STICKY;
        }

        /** HIGH_PERF, not LOW_LATENCY: a low-latency lock does nothing with the screen off. */
        @SuppressWarnings("deprecation")
        private static WifiManager.WifiLock newWifiLock(WifiManager wm) {
            return wm.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "firered:rom-transfer");
        }

        @Override
        public void onDestroy() {
            if (wake != null && wake.isHeld()) wake.release();
            if (wifiLock != null && wifiLock.isHeld()) wifiLock.release();
            wake = null;
            wifiLock = null;
            super.onDestroy();
        }

        @Override
        public IBinder onBind(Intent intent) { return null; }
    }
}
