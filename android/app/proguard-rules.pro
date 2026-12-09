# Flutter engine & plugins keep rules
-keepattributes *Annotation*
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-dontwarn com.google.android.play.core.**

# Keep ONLY AndroidManifest entry-point components; allow R8 to obfuscate all internal Kotlin classes
-keep class com.network.tools.MainActivity { *; }
-keep class com.network.tools.NetworkTileService { *; }
-keep class com.network.tools.vpn.NetworkVpnService { *; }
-keep class com.network.tools.network.SpeedNotificationService { *; }

# Harden release builds: hide source file names and strip debug logs
-renamesourcefileattribute SourceFile
-assumenosideeffects class android.util.Log {
    public static boolean isLoggable(java.lang.String, int);
    public static int v(...);
    public static int d(...);
    public static int i(...);
}
