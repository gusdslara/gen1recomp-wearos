# LOVE / SDL are called from native code by name.
-keep class org.love2d.android.** { *; }
-keep class org.libsdl.app.** { *; }
-keep class com.gusdslara.gen1recomp.** { *; }
-dontwarn org.love2d.android.**
