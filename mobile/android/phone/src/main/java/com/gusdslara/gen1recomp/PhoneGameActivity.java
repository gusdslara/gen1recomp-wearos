package com.gusdslara.gen1recomp;

import android.os.Bundle;

import com.wearports.firered.personal.PersonalCache;

import org.love2d.android.GameActivity;

/**
 * The game on a phone or tablet. Everything visible is Lua: the launcher (src/shell/), the ROM
 * import and the touch controls (src/core/TouchControls.lua). LOVE's own activity does the rest.
 */
public class PhoneGameActivity extends GameActivity {

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        // Device language for the launcher (src/core/WatchText.lua)
        try {
            android.system.Os.setenv("POKEPORT_LOCALE",
                    java.util.Locale.getDefault().toLanguageTag(), true);
        } catch (Exception e) {
            // keep going in English
        }
        PersonalCache.prepare(this);
        super.onCreate(savedInstanceState);
    }

    @Override
    protected void onDestroy() {
        boolean closing = isFinishing();
        super.onDestroy();
        // SDL and LOVE keep native state that does not survive a second start in the same process.
        if (closing) android.os.Process.killProcess(android.os.Process.myPid());
    }
}
