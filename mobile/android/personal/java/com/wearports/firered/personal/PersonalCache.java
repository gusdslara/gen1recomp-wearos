package com.wearports.firered.personal;

import android.content.Context;
import android.content.res.AssetManager;
import android.util.Log;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;

/**
 * Personal builds only (build-with-rom.sh): hands the game cache packed in the APK to the Lua side
 * (src/import/PersonalCache.lua), as one file in the save folder. Runs before the native side
 * starts. A public APK has no such asset, and this returns at once.
 */
public final class PersonalCache {
    private PersonalCache() {}

    private static final String ID = "personal_cache.id";
    private static final String ZIP = "personal_cache.zip";
    private static final String DONE = "personal_cache.done";

    public static void prepare(Context context) {
        AssetManager assets = context.getAssets();
        String id;
        try {
            id = text(assets.open(ID));
        } catch (IOException e) {
            return; // public build
        }
        File files = context.getExternalFilesDir(null);
        if (files == null) return;
        // the folder LOVE uses (conf.lua's t.identity)
        File save = new File(files, "save/pokemon-love2d");
        try {
            File done = new File(save, DONE);
            if (done.isFile() && id.equals(text(new FileInputStream(done)))) return;
            if (!save.isDirectory() && !save.mkdirs()) throw new IOException("no save folder");
            File zip = new File(save, ZIP);
            File part = new File(save, ZIP + ".part");
            try (InputStream in = assets.open(ZIP); FileOutputStream out = new FileOutputStream(part)) {
                copy(in, out);
                out.getFD().sync();
            }
            if (!part.renameTo(zip)) throw new IOException("could not rename " + part);
        } catch (IOException e) {
            // the game then asks for the ROM, like a public build
            Log.e("PersonalCache", "could not copy the game cache", e);
        }
    }

    private static String text(InputStream in) throws IOException {
        try (InputStream i = in) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            copy(i, out);
            return out.toString("UTF-8");
        }
    }

    private static void copy(InputStream in, java.io.OutputStream out) throws IOException {
        byte[] buf = new byte[1 << 18];
        int n;
        while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
    }
}
