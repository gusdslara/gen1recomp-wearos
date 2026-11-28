package com.wearports.firered;

import android.app.Activity;
import android.content.Context;
import android.util.Log;

import com.google.android.gms.tasks.Tasks;
import com.google.android.gms.wearable.ChannelClient;
import com.google.android.gms.wearable.MessageClient;
import com.google.android.gms.wearable.MessageEvent;
import com.google.android.gms.wearable.Wearable;

import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.TimeUnit;

/**
 * Bluetooth side of {@link RomInbox}: the companion phone app
 * (mobile/android/companion, same applicationId, same signing key) talks to the
 * watch through the Wear OS Data Layer, which runs over the Bluetooth link the
 * watch already has with the phone.  No internet and no Wi-Fi needed.
 *
 * Same protocol as the other Wear OS ports' RomLink, so the shared companion
 * app works unchanged:
 *   phone -> watch  message /rominbox/hello                  (empty)
 *   watch -> phone  message /rominbox/state                  {"game","url","busy","multi","accept","hint"}
 *   phone -> watch  channel /rominbox/file?name=&size=&pos=&batch=&last=&offset=&total=   (bytes from pos)
 *   watch -> phone  message /rominbox/result                 {"ok","msg"[,"retry","have"]}
 * A cut transfer keeps its bytes on the watch: the phone resends from "have" (pos=have).
 * When /state carries a url the phone first tries plain HTTP to it (same
 * Wi-Fi or the watch's own network: much faster), then falls back to the
 * channel.
 *
 * Unlike the batch-staging ports, this one places every file on its own (the
 * base ROM and each language ROM are independent), so every channel gets a
 * final {"ok","msg"} right after its file is checked; batch/last/offset/total
 * are ignored.  Only alive while Lua wants a ROM (RomInbox starts/stops it).
 */
final class RomLink {

    private static final String TAG = "RomLink";
    static final String HELLO = "/rominbox/hello";
    static final String STATE = "/rominbox/state";
    static final String FILE = "/rominbox/file";
    static final String RESULT = "/rominbox/result";

    static final String GAME = "Pokémon FireRed";
    static final String ACCEPT = ".gba";

    /** Application context: Data Layer listeners must outlive the activity (screen off/locked). */
    private final Context activity;
    private final RomInbox inbox;
    private volatile String peer; // last phone that said hello
    private MessageClient.OnMessageReceivedListener msgListener;
    private ChannelClient.ChannelCallback channelCallback;
    private volatile boolean started;

    RomLink(Activity activity, RomInbox inbox) {
        this.activity = activity.getApplicationContext();
        this.inbox = inbox;
    }

    void start() {
        try {
            msgListener = this::onMessage;
            Wearable.getMessageClient(activity).addListener(msgListener);
            channelCallback = new ChannelClient.ChannelCallback() {
                @Override
                public void onChannelOpened(ChannelClient.Channel channel) {
                    if (started && channel.getPath().startsWith(FILE)) {
                        Thread t = new Thread(() -> receive(channel), "rom-link-receive");
                        t.setDaemon(true);
                        t.start();
                    }
                }
            };
            Wearable.getChannelClient(activity).registerChannelCallback(channelCallback);
            started = true;
        } catch (Throwable t) {
            // No Google Play services (or no Data Layer): Wi-Fi still works.
            Log.w(TAG, "Data Layer unavailable", t);
        }
    }

    void stop() {
        if (!started) return;
        started = false;
        try { Wearable.getMessageClient(activity).removeListener(msgListener); } catch (Throwable ignored) { }
        try { Wearable.getChannelClient(activity).unregisterChannelCallback(channelCallback); } catch (Throwable ignored) { }
    }

    private void onMessage(MessageEvent e) {
        if (HELLO.equals(e.getPath())) {
            peer = e.getSourceNodeId();
            send(peer, STATE, stateJson());
        }
    }

    /** The page address changed: tell the phone so it can switch to the faster route. */
    void announce() {
        String p = peer;
        if (p != null) send(p, STATE, stateJson());
    }

    static String hint(String lang) {
        if ("pt".equals(lang)) {
            return "Pokémon FireRed (USA) v1.0, arquivo .gba. ROM traduzida (PT-BR, ES, FR, IT) também:"
                    + " deixe o idioma no nome do arquivo (ex.: firered_ptbr.gba).";
        }
        if ("es".equals(lang)) {
            return "Pokémon FireRed (USA) v1.0, archivo .gba. También una ROM traducida (PT-BR, ES, FR, IT):"
                    + " pon el idioma en el nombre del archivo (ej.: firered_es.gba).";
        }
        return "Pokémon FireRed (USA) v1.0 .gba file. A translated ROM (PT-BR, ES, FR, IT) works too:"
                + " keep the language in the file name (e.g. firered_ptbr.gba).";
    }

    private String stateJson() {
        String url = inbox.url();
        return "{\"game\":\"" + RomInbox.jesc(GAME) + "\""
                + ",\"url\":" + (url == null ? "null" : "\"" + RomInbox.jesc(url) + "\"")
                + ",\"busy\":" + inbox.isBusy()
                + ",\"multi\":true"
                + ",\"accept\":\"" + ACCEPT + "\""
                + ",\"hint\":\"" + RomInbox.jesc(hint(inbox.lang)) + "\"}";
    }

    private void send(String node, String path, String body) {
        try {
            Wearable.getMessageClient(activity).sendMessage(node, path, body.getBytes(StandardCharsets.UTF_8));
        } catch (Throwable t) {
            Log.w(TAG, "sendMessage " + path, t);
        }
    }

    private void receive(ChannelClient.Channel channel) {
        ChannelClient cc = Wearable.getChannelClient(activity);
        String node = channel.getNodeId();
        peer = node;
        String p = channel.getPath();
        try (InputStream in = Tasks.await(cc.getInputStream(channel), 20, TimeUnit.SECONDS)) {
            long size = parse(RomInbox.queryParam(p, "size"));
            long pos = parse(RomInbox.queryParam(p, "pos"));
            // the same path as a Wi-Fi upload: checks, places, reports to Lua
            RomInbox.Verdict v = inbox.accept(in, size - pos, size, pos,
                    RomInbox.queryParam(p, "name"), null, true, false);
            send(node, RESULT, v.jsonText());
        } catch (Throwable t) {
            Log.w(TAG, "channel receive", t);
            // the bytes that arrived are kept: the phone continues from "have"
            String name = RomInbox.queryParam(p, "name");
            send(node, RESULT, RomInbox.Verdict.retry(Page.t(inbox.lang, "resume"),
                    inbox.have(name, parse(RomInbox.queryParam(p, "size")))).jsonText());
        } finally {
            try { cc.close(channel); } catch (Throwable ignored) { }
        }
    }

    private static long parse(String s) {
        try { return Long.parseLong(s); } catch (Exception e) { return 0; }
    }
}
